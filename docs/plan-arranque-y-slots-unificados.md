# Plan de implementación: arranque online, autenticación y slots unificados

**Estado:** propuesta de plan para revisión. No implementado.

**Documento analizado:** `flow_proposal_startup_authentication_and_unified_save_slots.md` (v1).

**Objetivo de esta etapa:** convertir el arranque en un recorrido
`Inicio → Cuenta (login/registro o modo local) → Selección unificada de
partidas`, manteniendo el juego local como fallback seguro y sin bloquear el
inicio por una instancia fría de Render.

---

## 1. Veredicto de la propuesta

La dirección es correcta y compatible con la arquitectura actual, pero la
propuesta subestima tres dependencias:

1. **El backend actual no entrega metadatos suficientes para la vista unificada.**
   `GET /v1/saves` devuelve `slot` y `current_version_id`, no nombre del jugador,
   medallas, especies, tiempo, hash ni party. Sin ampliar el contrato, la pantalla
   unificada no puede pintar una partida “solo en la nube”.
2. **El arranque actual no tiene un estado observable de sesión.** `GameAuthRuntime`
   intenta restaurar la sesión en segundo plano, pero no expone si ya terminó, si
   hay sesión guardada, ni un estado `offline`. Hay que añadir una máquina de
   estados explícita antes de enrutar escenas.
3. **Reworkear `GamePlay::Load` es la parte más delicada.** PSDK ya tiene un
   carrusel de 5 `UI::SaveSign` con lógica de carga, corrupción, nueva partida y
   selección. La vista unificada no debería duplicar esa lógica; conviene reutilizar
   el modelo de carga local y sustituir solo la capa de presentación/decisiones.

La propuesta acierta en:

- no bloquear el inicio;
- mantener “Jugar local” siempre disponible;
- conservar Créditos sin cuenta;
- mostrar estados local/nube en una sola pantalla;
- permitir descargar una partida cloud-only desde su slot y lanzarla.

---

## 2. Estado actual relevante

| Área | Implementación actual | Limitación para la propuesta |
| --- | --- | --- |
| Título | `Scene_Title`; `OnlineTitleSceneEntry` en `scripts/00001 Online/00003 CloudSaveScene.rb` | El título siempre aparece; la cuenta está en un submenú. |
| Sesión | `AuthClient` + `GameAuthRuntime`; restaura desde DPAPI al inicializar | Restauración automática sin deadline ni estado consultable. Sin `offline_state`. |
| Login/registro | `GameAuthScene`; modos login/register/resend/recovery | No tiene modo “arranque”, ni “Jugar local”, ni Créditos. |
| Selección de partida | `GamePlay::Load` con `UI::SaveSign` (5 tarjetas) | Solo archivos locales; no hay slots cloud-only ni estados combinados. |
| Nube | `CloudSaveRuntime`, `CloudSaveClient`, `PendingSnapshotStore` | `GET /v1/saves` no trae metadatos de la versión actual. |
| Restauración | `CloudSaveScene`/`CloudSaveRestorer` solo desde el hub del título | No está integrada al flujo de selección de slot. |
| Ranking | `LeaderboardScreen` + `LeaderboardScene`; contrato estricto de 7 campos | Añadir party rompería clientes antiguos si se cambia el contrato sin versionado. |
| Datos locales | `LocalSave` confirma escritura y captura snapshot para la cola | No captura party ni nombre para metadatos de slot. |

---

## 3. Arquitectura objetivo

### 3.1 Componentes nuevos

| Componente | Tipo | Responsabilidad |
| --- | --- | --- |
| `OnlineBootCoordinator` | Ruby puro, testeable | Máquina de estados de arranque: sesión guardada, restauración, conectividad, timeout y ruta final. |
| `StartupGateScene` o modo startup de `GameAuthScene` | Escena PSDK | Login/registro, “Jugar local”, Créditos y estado de conexión. |
| `SaveSlotSummary` | Struct Ruby puro | Modelo combinado local/nube de un slot. |
| `UnifiedSaveSlotsModel` | Ruby puro, testeable | Fusiona metadatos locales y cloud, calcula estados y acciones permitidas. |
| `UnifiedSaveSlotsScene` | Escena PSDK | Presentación de slots, foco, acciones y descarga/lanzamiento. |
| `CloudSlotSummary` | Cliente | Obtiene y valida el resumen de slots del backend. |
| `PartyMember` | Struct Ruby puro | Metadatos de party para ranking (especie, forma, género, shiny, huevo). |
| `OnlineTopBar` | Componente UI | Accesos a cuenta, ranking, perfil y login/logout. |

### 3.2 Máquina de estados de arranque

```text
INICIO
  │
  ├─ online deshabilitado ───────────────► SLOTS (local)
  │
  ├─ sesión DPAPI guardada
  │     ├─ restaurar OK + verificada ───► SLOTS (online)
  │     ├─ restaurar OK + no verificada ► VERIFICACIÓN + SLOTS (local)
  │     ├─ timeout / red caída ─────────► SLOTS (offline con sesión cacheada)
  │     └─ 401 / sesión inválida ───────► AUTH GATE
  │
  └─ sin sesión
        ├─ sonda /health OK ────────────► AUTH GATE
        └─ sonda falla / timeout ───────► SLOTS (local)
```

Reglas:

- La sonda inicial usa un deadline corto (**3–5 s**) y nunca bloquea el hilo
  principal de PSDK.
- En AUTH GATE siempre existe **Jugar local** y **Créditos**.
- “Offline con sesión cacheada” no permite operaciones cloud; permite jugar y
  mostrar la cola pendiente.
- Una sesión no verificada puede jugar local y ver el aviso de verificación; no
  puede subir partidas ni editar perfil.
- Si Render está despertando, la UI debe mostrar “Conectando…” y permitir
  continuar local; la sonda puede reintentarse en segundo plano.

### 3.3 Estado de un slot unificado

```text
SaveSlotSummary
  slot
  local:
    exists?, filename, player_name, medals, species, play_time, hash
  cloud:
    known?, current_version_id, accepted_at, medals, species, play_time,
    trainer_name, payload_sha256, compatibility_id
  pending:
    queued?, conflict?, exhausted?, upload_id
  binding:
    account_id, matches_current_account?
  state:
    :synced | :local_only | :pending | :cloud_only | :conflict |
    :account_mismatch | :empty | :incompatible
```

La decisión de estado debe vivir en el modelo, no en la escena. Así se puede
probar sin abrir PSDK.

---

## 4. Plan de implementación por fases

### Fase 0 — Decisiones y contratos (2–3 días)

**Objetivo:** fijar el contrato antes de reworkear UI.

Tareas:

1. Confirmar las decisiones de la sección 9.
2. Definir el contrato JSON de:
   - resumen de slot (`GET /v1/saves`);
   - party en ranking;
   - errores de arranque/offline.
3. Añadir modelos Ruby puros con tests:
   - `SaveSlotSummary`
   - `UnifiedSaveSlotsModel`
   - `OnlineBootCoordinator`
   - `PartyMember`
4. Documentar compatibilidad: clientes antiguos deben seguir funcionando.
5. Definir migraciones aditivas.

**Salida:** contratos aprobados y modelos testeables. No hay cambios visuales.

---

### Fase 1 — Backend de metadatos de slot y ranking (3–5 días)

**Objetivo:** que el cliente pueda pintar el estado unificado y la party.

Tareas:

1. Migración aditiva:
   ```sql
   ALTER TABLE leaderboard_entries
     ADD COLUMN party jsonb NOT NULL DEFAULT '[]'::jsonb;

   ALTER TABLE save_versions
     ADD COLUMN trainer_name text;
   ```
2. `POST /v1/saves/{slot}/versions`:
   - aceptar `trainer_name` opcional;
   - aceptar `party` opcional (máx. 6);
   - mantener compatibilidad con clientes que no lo envían.
3. `GET /v1/saves`:
   - añadir `current_version` con metadatos de la versión actual;
   - no romper el contrato antiguo (campos extra que el cliente antiguo ignora).
4. `GET /v1/leaderboard`:
   - devolver `party` solo cuando se solicite (`include_party=1`), para no romper
     el contrato estricto de clientes antiguos;
   - aplicar la nueva regla de orden acordada.
5. Tests de repositorio en memoria y PostgreSQL.
6. Desplegar **primero el servidor**; el cliente nuevo se despliega después.

**Salida:** API compatible, migraciones aplicadas en staging y tests verdes.

---

### Fase 2 — Integración startup/auth (5–7 días)

**Objetivo:** login/registro en el arranque con fallback local.

Tareas:

1. `AuthClient`/`GameAuthRuntime`:
   - exponer `startup_snapshot` (`:checking`, `:authenticated`, `:unverified`,
     `:offline`, `:auth_required`, `:invalid`);
   - exponer `cached_session?` sin hacer red;
   - permitir restaurar con deadline y cancelación;
   - no duplicar la restauración automática.
2. `NetHttpTransport`/sonda:
   - sonda `GET /health` con timeout corto configurable;
   - no reutilizar el timeout largo de una subida.
3. `OnlineBootCoordinator`: implementar la máquina de estados de la sección 3.2.
4. `GameAuthScene`:
   - modo `startup`;
   - botón “Jugar local”;
   - acceso a Créditos;
   - estado de conexión y reintento;
   - no cerrar con `B` a una pantalla vacía en modo startup.
5. `Scene_Title`:
   - conservar splashes, selección de idioma y música;
   - tras la animación del título, enrutar al gate de arranque;
   - `OnlineHubScene` se mantiene para la pantalla de cuenta normal, o se reduce
     a un acceso secundario.
6. Textos EN/ES y pruebas headless de la matriz de arranque.

**Salida:** se cumplen BOOT-01 y BOOT-02 de la propuesta, excepto el detalle
visual final.

---

### Fase 3 — Modelo y API de slots unificados (3–4 días)

**Objetivo:** calcular estados combinados antes de tocar la UI.

Tareas:

1. `CloudSlotSummary`: validar la respuesta ampliada de `GET /v1/saves`.
2. `LocalSaveSummary`: leer nombre, medallas, especies, tiempo y hash sin alterar
   el estado global de PSDK de forma permanente.
3. `UnifiedSaveSlotsModel`:
   - fusionar slots locales y cloud;
   - comparar hash local con `payload_sha256` remoto;
   - detectar `synced`, `local_only`, `pending`, `cloud_only`, `conflict`,
     `account_mismatch`, `empty`, `incompatible`;
   - exponer acciones permitidas.
4. Exponer desde `CloudSaveRuntime`:
   - `account_for(slot)`;
   - estado de cola por slot;
   - restauración desde una versión cloud a un slot local;
   - no duplicar la lógica de `CloudSaveRestorer`.
5. Tests de modelo con todas las combinaciones.

**Salida:** modelo probado; aún se puede seguir usando la UI anterior.

---

### Fase 4 — UI de selección unificada (7–10 días)

**Objetivo:** sustituir el carrusel local por la vista unificada.

Tareas:

1. Crear `UnifiedSaveSlotsScene`:
   - lista vertical paginada (máx. 99 slots) o carrusel ampliado;
   - tarjeta por slot con nombre, medallas, especies, tiempo y badges
     local/nube;
   - barra superior con Cuenta, Ranking, Perfil, Login/Logout.
2. Reutilizar la lógica de `GamePlay::Load`:
   - cargar/crear partida local;
   - no duplicar `should_make_new_game?`, `load_game` ni la validación de
     corrupción.
3. Acciones:
   - **Sincronizado:** cargar local.
   - **Solo local/pendiente:** cargar local y encolar sync.
   - **Solo en nube:** confirmar, descargar, verificar hash/compatibilidad,
     escribir en el slot y lanzar.
   - **Conflicto:** abrir comparación y elegir rama local o nube.
   - **Otra cuenta:** avisar; permitir jugar local; bloquear cloud.
   - **Vacío:** nueva partida.
4. Mantener la seguridad:
   - aviso `Marshal` antes de restaurar;
   - backup `.pre-cloud-restore-*`;
   - no auto-descargar sin confirmación;
   - no restaurar sin `remote_restore_enabled`.
5. Rework visual de `UI::SaveSign` o nuevo `UI::SaveSlotCard`; textos EN/ES.
6. Pruebas de escena headless y prueba manual en PSDK.

**Salida:** se cumple SAVE-01 de la propuesta.

---

### Fase 5 — Offline, caché y pulido (3–5 días)

Tareas:

1. Caché local de **metadatos** de slots cloud para mostrarlos offline; no cachear
   bytes de partidas.
2. Reintento de la cola al volver a estar online.
3. Estados de error/retry coherentes en arranque y slots.
4. Medir tiempos de lectura de saves locales y de la sonda.
5. Actualizar `docs/nube-en-juego.md`, `docs/online-use-cases.md` y
   `server/README.md`.
6. Pruebas en staging: login, offline, cloud-only, conflicto, cuenta distinta.

---

## 5. Interfaces y pantallas a reworkear

| Interfaz / clase | Archivo actual | Rework | Fase |
| --- | --- | --- | --- |
| `Scene_Title` / `OnlineTitleSceneEntry` | `scripts/00001 Online/00003 CloudSaveScene.rb` + `scripts/psdk_scripts/4_Systems_001_Title.rb` | Enrutar al gate de arranque tras el título; conservar splashes/idioma. | 2 |
| `UI::TitleControls` | `scripts/00001 Online/00003 CloudSaveScene.rb` | Puede quedar como decoración del gate; revisar foco y botones. | 2 |
| `GameAuthScene` | `scripts/00001 Online/00001 AuthScene.rb` | Modo startup, “Jugar local”, Créditos, estado de red, cierre seguro. | 2 |
| `LoginForm` | `scripts/00001 Online/00001 AuthScene.rb` | Mantener; añadir estado de “modo startup” solo si hace falta. | 2 |
| `AuthClient` / `GameAuthRuntime` | `scripts/00001 Online/00000 AuthClient.rb` | Estado observable, `cached_session?`, restore con deadline/cancelación, sonda. | 1–2 |
| `NetHttpTransport` | `scripts/00001 Online/00000 AuthClient.rb` | Timeouts cortos para sonda; no reutilizar timeouts largos. | 2 |
| `OnlineHubScene` | `scripts/00001 Online/00003 CloudSaveScene.rb` | Se mantiene como hub secundario; la barra superior asume sus atajos. | 2–4 |
| `GamePlay::Load` | `scripts/psdk_scripts/4_Systems_106_Save_Load.rb` | Reutilizar lógica local; nueva escena/overlay unificado. | 3–4 |
| `UI::SaveSign` | `scripts/psdk_scripts/4_Systems_106_Save_Load.rb` | Nuevo `UI::SaveSlotCard` o variante con badges local/nube. | 4 |
| `CloudSaveClient` | `scripts/00001 Online/00002 CloudSaveClient.rb` | Resumen de slots, `trainer_name`, `party` en upload, validación. | 1–3 |
| `CloudSaveRuntime` | `scripts/00001 Online/00002 CloudSaveClient.rb` | Estado por slot, binding, restauración desde slot, metadatos de party. | 1–4 |
| `PendingSnapshotStore` | `scripts/00001 Online/00002 CloudSaveClient.rb` | Guardar party/nombre junto al snapshot; no perder datos offline. | 1–3 |
| `CloudSaveRestorer` | `scripts/00001 Online/00002 CloudSaveClient.rb` | Restaurar y lanzar desde slot; mantener backup/advertencia. | 4 |
| `CloudSaveScene` / `CloudSaveHistoryScreen` | `scripts/00001 Online/00003 CloudSaveScene.rb` | Reutilizar comparación; evitar duplicar lógica en la nueva pantalla. | 4 |
| `LeaderboardScreen` | `scripts/00000 Plugins/00013 Ranking/00000 LeaderboardScreen.rb` | Party opcional, nuevo orden, selección de fila y layout. | Plan ranking |
| `LeaderboardScene` | `scripts/00000 Plugins/00013 Ranking/00000 LeaderboardScreen.rb` | Panel de party, iconos animados, rework de filas. | Plan ranking |
| `LocalSave` | `scripts/00001 LocalSave/00000 ConfirmedLocalSave.rb` | Capturar `trainer_name` y party del estado guardado. | 1–2 |
| Servidor `/v1/saves` y `/v1/leaderboard` | `server/opaque_save_api.rb` | Metadatos de slot, `include_party`, orden, campos opcionales. | 1 |
| Migraciones Supabase | `server/db/` | `party`, `trainer_name`; aditivas. | 1 |
| Textos | `Data/Text/Dialogs/190000.csv`, `OnlineText.rb` | Claves de arranque, offline, slots, party. | 2–4 |
| Assets UI | `BookUI`, `graphics/interface/book` | Barra superior, badges, tarjetas; sin romper estilo libro. | 4 |

---

## 6. Contrato propuesto para `GET /v1/saves`

Compatibilidad: los campos nuevos son opcionales para el cliente antiguo.

```json
{
  "items": [
    {
      "slot": 1,
      "current_version_id": "uuid",
      "current_version": {
        "version_id": "uuid",
        "accepted_at": "2026-12-14T04:39:07Z",
        "payload_sha256": "64-hex",
        "payload_size": 12345,
        "game_version": "1",
        "psdk_version": "3.0.6",
        "compatibility_id": "source-...",
        "trainer_name": "Juan",
        "medals": 0,
        "species_caught": 1,
        "play_time_seconds": 92
      }
    }
  ],
  "next_cursor": null
}
```

El cliente nuevo compara:

- `payload_sha256` remoto contra el hash del archivo local;
- `current_version_id` con la base local/pending;
- `compatibility_id` con la configuración actual;
- `account_for(slot)` con el `user_id` actual.

---

## 7. Contrato propuesto para party en ranking

Se detalla en `docs/plan-ranking-party-y-orden.md`.

Resumen:

```json
[
  {"species_id": 25, "form": 0, "female": false, "shiny": false, "egg": false}
]
```

- máximo 6;
- el orden del array es el orden de la party;
- solo se muestran iconos, no niveles, stats ni movimientos;
- el cliente resuelve el archivo con `PFM::Pokemon.icon_filename`; nunca recibe
  rutas de archivo del servidor.

---

## 8. Pruebas necesarias

- Modelo `OnlineBootCoordinator`: matriz sesión/red/timeout/verificación.
- Modelo `UnifiedSaveSlotsModel`: todos los estados y acciones.
- Contratos JSON: respuestas antiguas y nuevas; cliente antiguo no se rompe.
- API: `GET /v1/saves`, upload con/sin `party`, leaderboard con/sin
  `include_party`.
- PostgreSQL: migración, orden del ranking, `party` persistida.
- Escenas headless: arranque, login, “Jugar local”, slots, descarga cloud-only.
- Manual staging: login, verificación, guardado, upload, conflicto, restore,
  cuenta distinta, modo offline.
- Prueba de regresión completa: `bundle exec ruby test/run.rb`.

---

## 9. Decisiones pendientes antes de implementar

| # | Decisión | Recomendación |
| --- | --- | --- |
| 1 | ¿Gate de arranque separado o superpuesto al título? | Gate tras splashes/título, conservando marca y música. |
| 2 | ¿Slots verticales o carrusel ampliado? | Lista vertical paginada: cabe mejor en 320×240 y permite estados cloud-only. |
| 3 | ¿Sonda de red con `/health` o solo `restore`? | `restore` si hay sesión; `/health` si no la hay; deadline 4 s. |
| 4 | ¿Caché de metadatos cloud offline? | Sí, solo metadatos; nunca bytes de partida. |
| 5 | ¿Auto-descarga cloud-only? | No: confirmación explícita, hash, compatibilidad y backup. |
| 6 | ¿Settings desde el gate? | Diferir; Créditos sí es obligatorio. |
| 7 | ¿Transferencia de slot a otra cuenta? | Fuera de esta etapa; bloquear con aviso. |
| 8 | ¿Contrato de leaderboard con party? | Campo opcional solo con `include_party=1`. |
| 9 | ¿Regla de orden del ranking? | Ver documento de ranking; requiere decisión de producto. |

---

## 10. Estimación relativa y orden sugerido

| Fase | Estimación |
| --- | --- |
| 0. Decisiones/contratos | 2–3 días |
| 1. Backend de metadatos y migraciones | 3–5 días |
| 2. Arranque/auth | 5–7 días |
| 3. Modelo de slots | 3–4 días |
| 4. UI unificada | 7–10 días |
| 5. Offline/caché/pulido | 3–5 días |
| Pruebas E2E y staging | 3–5 días |

**Total aproximado:** 4–6 semanas de trabajo enfocado, con despliegue del
servidor antes que el cliente.

Dependencias críticas:

1. aprobar las decisiones de producto;
2. desplegar el backend aditivo y verificar compatibilidad;
3. no romper `GamePlay::Load` mientras exista una versión anterior del cliente;
4. probar en staging con datos reales antes de reemplazar el flujo actual.

---

## 11. Criterios de aceptación de la propuesta, ampliados

- [ ] Inicio online sin sesión → gate de autenticación.
- [ ] Inicio online con sesión válida → salta login y muestra slots unificados.
- [ ] Inicio sin red → entra a slots locales dentro del deadline, sin congelar.
- [ ] “Jugar local” → slots locales inmediatamente.
- [ ] Créditos accesibles desde el gate sin cuenta.
- [ ] Slots distinguen synced, pending, cloud-only, conflict, account mismatch y
      empty.
- [ ] Slot cloud-only → confirmación, descarga, hash, compatibilidad, backup y
      lanzamiento sin reiniciar.
- [ ] Guardar online → local primero, luego sync.
- [ ] Guardar offline → pending y sync al recuperar sesión.
- [ ] Cliente antiguo sigue pudiendo consumir `/v1/saves` y `/v1/leaderboard`.
- [ ] Ranking con party y orden corregido.
