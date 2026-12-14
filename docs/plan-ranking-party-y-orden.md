# Plan de implementación: party en el ranking y orden de clasificación

**Estado:** implementado en el árbol de trabajo el 2026-12-13 (código y
pruebas); pendiente de aplicar la migración `010_leaderboard_party.sql` en
staging, commit/push y despliegue. No desplegado.

**Relacionado:** `docs/plan-arranque-y-slots-unificados.md`,
`docs/online-use-cases.md`, `ROADMAP-NUBE-RANKING.md`.

---

## 1. Situación actual

El ranking consume `GET /v1/leaderboard` y muestra:

- posición;
- alias público;
- medallas;
- especies capturadas;
- tiempo de juego;
- fecha de aceptación;
- marca de fila propia (`is_self`).

El servidor ordena actualmente así:

```sql
ORDER BY
  entries.medals DESC,
  entries.species_caught DESC,
  entries.play_time_seconds ASC,
  entries.accepted_at ASC,
  entries.user_id ASC
```

En la captura reportada, dos cuentas tenían las mismas medallas y especies:

| Cuenta | Medallas | Especies | Tiempo |
| --- | ---: | ---: | ---: |
| Juaniciowo | 0 | 1 | 01:32 |
| Juanicio | 0 | 1 | 03:57 |

El resultado actual pone **01:32 arriba de 03:57** porque el tiempo ascendente
significa “menos tiempo = mejor”. El usuario lo reportó como problema: espera
que el tiempo mayor quede arriba, o al menos que el tiempo no se use como
criterio de “mejor”.

La decisión de producto debe tomarse antes de cambiar el servidor, porque afecta
el significado del ranking y los tests.

---

## 2. Decisión de orden del ranking

### Opciones

| Opción | Orden propuesto | Ventaja | Riesgo |
| --- | --- | --- | --- |
| **A. Tiempo descendente** | Medallas ↓, especies ↓, tiempo ↓ | Coincide con la expectativa reportada: más tiempo arriba. | Un jugador puede quedarse AFK para subir tiempo. |
| **B. Sin tiempo como criterio** | Medallas ↓, especies ↓, `accepted_at` ↑ | Premia haber logrado el resultado primero; no incentiva AFK. | El tiempo mostrado deja de explicar el orden. |
| **C. Más reciente primero** | Medallas ↓, especies ↓, `accepted_at` ↓ | Refleja actividad reciente. | Inestable: una partida vieja puede bajar sin cambiar. |
| **D. Mantener tiempo ascendente** | Actual | Coherente como “speedrun”. | Es exactamente lo que el usuario reportó como problema. |

### Recomendación

**Opción A** si el objetivo del ranking es “más progreso/tiempo = mejor”, porque
es la lectura directa del reporte del usuario.

**Opción B** si se quiere evitar el AFK y el tiempo solo debe mostrarse como
dato informativo. Esta es la opción más defendible a largo plazo.

No implementar la opción A sin confirmar la decisión de producto.

### Cambios técnicos si se elige A

Servidor:

- `server/opaque_save_api.rb` → `PostgresRepository#leaderboard`:
  ```sql
  ORDER BY entries.medals DESC, entries.species_caught DESC,
           entries.play_time_seconds DESC, entries.accepted_at ASC, entries.user_id ASC
  ```
- `InMemoryStore#leaderboard` (`server/opaque_save_api.rb`):
  - cambiar `entry.fetch('play_time_seconds')` por
    `-entry.fetch('play_time_seconds')` en el `sort_by`.
- `update_leaderboard`:
  - `new_score = [medals, species_caught, play_time_seconds]`
    (hoy usa `-play_time_seconds`).
- `update_best_result` (SQL):
  - cambiar `EXCLUDED.play_time_seconds < leaderboard_entries.play_time_seconds`
    por `>`.
- Tests:
  - orden de dos entradas con mismas medallas/especies y tiempos distintos;
  - actualización del mejor resultado por tiempo;
  - PostgreSQL y memoria deben coincidir.

Cliente:

- `LeaderboardScene` no reordena: muestra el orden del servidor.
- `docs/online-use-cases.md`, `docs/nube-en-juego.md` y etiqueta de ranking
  deben describir la regla elegida.

### Cambios si se elige B

- Eliminar `play_time_seconds` del `ORDER BY` y de la comparación de “mejor”.
- Ordenar por `accepted_at ASC` (primero en lograrlo) o por `user_id` para
  desempate estable.
- Documentar que el tiempo se muestra solo como metadato.

---

## 3. Party en el ranking: contrato de datos

### 3.1 Metadatos

Se propone enviar **solo lo necesario para dibujar el icono**:

```json
{
  "party": [
    {
      "species_id": 25,
      "form": 0,
      "female": false,
      "shiny": false,
      "egg": false
    }
  ]
}
```

Reglas:

- máximo 6 elementos;
- el orden del array es el orden de la party;
- `species_id` entero, `form` entero, `female`/`shiny`/`egg` booleanos;
- no se envían niveles, stats, movimientos, objetos ni apodos;
- el servidor rechaza campos desconocidos y valores fuera de rango;
- si el catálogo de especies está configurado, valida que `species_id` exista;
- el cliente resuelve el archivo con `PFM::Pokemon.icon_filename`, nunca con una
  ruta recibida del servidor.

### 3.2 Captura en el guardado

Importante: la party debe capturarse **en el momento del guardado confirmado**,
no cuando el worker sube la partida (la party puede haber cambiado mientras
tanto).

Flujo:

1. `DungeonCritters::LocalSave.record_confirmed_snapshot` recibe el snapshot.
2. Antes de encolarlo, captura:
   - `trainer_name`;
   - `party` del estado guardado.
3. `CloudSaveRuntime.enqueue_confirmed_snapshot` guarda esos metadatos en
   `cloud-save-pending.json`.
4. El worker incluye `party` y `trainer_name` en el `POST` de subida.
5. Si la entrada pending viene de una versión anterior sin party, se sube
   `party: []` (compatible).

### 3.3 Persistencia

Migración aditiva:

```sql
ALTER TABLE leaderboard_entries
  ADD COLUMN party jsonb NOT NULL DEFAULT '[]'::jsonb;
```

No es necesario guardar party en `save_versions` para el ranking; si en el
futuro el historial de slots quiere mostrar party, se puede añadir después.

`update_best_result` debe actualizar `party` junto con el mejor resultado:

```sql
INSERT INTO leaderboard_entries
  (user_id, best_version_id, medals, species_caught, play_time_seconds, party, accepted_at)
VALUES (...)
ON CONFLICT (user_id) DO UPDATE SET
  ...
  party = EXCLUDED.party,
  ...
```

### 3.4 API

Para no romper clientes antiguos:

- `GET /v1/leaderboard` mantiene los 7 campos actuales.
- El cliente nuevo solicita `GET /v1/leaderboard?include_party=1`.
- Solo con ese parámetro el servidor añade `"party": [...]` a cada entrada.
- `LeaderboardScreen::ENTRY_FIELDS` del cliente nuevo incluye `party`; el cliente
  antiguo no cambia y sigue funcionando.
- El servidor debe aceptar clientes que no envían `party` en el upload.

La alternativa de añadir `party` siempre rompería el contrato estricto actual
del cliente (`require_exact_keys`).

---

## 4. UI: cómo mostrar la party

Restricción nativa: **320×240**, pantalla tipo libro. El ranking actual usa:

- cabecera 304×40;
- 3 filas de 304×50;
- pie 304×34.

Seis iconos de 32×32 ocupan 192 px sin contar separación; no caben en una fila
de texto de 50 px sin rework.

### Opción recomendada: panel de la fila seleccionada

- Mantener la lista de 3 filas visibles.
- Añadir cursor de selección de fila (hoy solo hay scroll).
- En la parte inferior, mostrar la party de la fila seleccionada:
  - hasta 6 iconos de 32×32;
  - animación de 2 frames (64×32 por icono);
  - alias/tiempo ya están en la fila.
- Ventaja: legible, conserva el layout y no obliga a reducir a 2 filas.

### Opción alternativa: iconos mini en cada fila

- 6 iconos de 16×16 por fila (96 px) en una tercera línea.
- Aumentar filas a ~56 px y mostrar 2–3 filas.
- Más información simultánea, menos legible; requiere rework de toda la pantalla.

### Resolución de iconos

- `PFM::Pokemon.icon_filename(species_id, form, female, shiny, egg)` devuelve el
  nombre del recurso en `graphics/pokedex/pokeicon`.
- Cargar con `RPG::Cache.b_icon(filename)`.
- Si falta el archivo o la especie es inválida, usar un fallback (`000`) u ocultar
  el icono.
- Animación: dos frames de 32×32; alternar cada ~0.4–0.6 s; usar `SpriteSheet`
  o una animación propia; no bloquear el hilo.
- Mantener píxeles nítidos; no suavizar.

### Textos

Añadir a `190000.csv`/`OnlineText`:

- “Party” / “Equipo” (si se necesita etiqueta);
- “No party data” / “Sin datos de equipo”;
- “Ver equipo” / “View party”;
- tooltip/control si aplica.

---

## 5. Interfaz a reworkear

| Interfaz / clase | Archivo | Cambio | Fase |
| --- | --- | --- | --- |
| `LeaderboardScreen` | `scripts/00000 Plugins/00013 Ranking/00000 LeaderboardScreen.rb` | Campo `party`, petición `include_party`, validación, fila seleccionada. | 2 |
| `LeaderboardScene` | mismo archivo | Cursor de fila, panel de party, iconos animados, espaciado. | 2 |
| `ENTRY_FIELDS` | mismo archivo | Añadir `party` al contrato nuevo; mantener compatibilidad. | 2 |
| `CloudSaveClient#upload` | `scripts/00001 Online/00002 CloudSaveClient.rb` | Enviar `party` y `trainer_name`. | 1–2 |
| `CloudSaveRuntime` / `PendingSnapshotStore` | `scripts/00001 Online/00002 CloudSaveClient.rb` | Capturar/persistir party del snapshot. | 1–2 |
| `LocalSave` | `scripts/00001 LocalSave/00000 ConfirmedLocalSave.rb` | Pasar party/nombre al snapshot confirmado. | 1–2 |
| Servidor upload | `server/opaque_save_api.rb` | Aceptar/validar `party` y `trainer_name` opcionales. | 1 |
| Servidor leaderboard | `server/opaque_save_api.rb` | `include_party`, `party` en JSON, orden nuevo. | 1–2 |
| Migración DB | `server/db/` | `leaderboard_entries.party`; `save_versions.trainer_name`. | 1 |
| Textos | `Data/Text/Dialogs/190000.csv`, `OnlineText.rb` | Nuevas claves y etiqueta de ranking. | 2 |
| Tests | `test/server_*`, `test/online/leaderboard_screen_test.rb` | Contratos, orden, party, compatibilidad. | 1–2 |

---

## 6. Fases de implementación

### Fase 0 — Decisión de producto (1 día)

- Elegir opción de orden A/B/C/D.
- Decidir si la party se muestra en panel de seleccionada o inline.
- Confirmar que solo se publican iconos (sin stats).

### Fase 1 — Backend aditivo (2–3 días)

- Migración `party` / `trainer_name`.
- Upload acepta campos opcionales.
- Leaderboard devuelve `party` solo con `include_party=1`.
- Orden según decisión.
- Tests de repositorio en memoria y PostgreSQL.
- Desplegar servidor antes del cliente.

**Salida:** clientes antiguos siguen funcionando; backend listo.

### Fase 2 — Captura y envío de party (2–3 días)

- `LocalSave` captura party/nombre en el snapshot.
- `PendingSnapshotStore` conserva campos.
- `CloudSaveClient#upload` los envía.
- Tests de snapshot y reintentos offline.

### Fase 3 — UI de ranking (3–5 días)

- Contrato `party` y request.
- Cursor de fila y panel de party.
- Iconos animados y fallback.
- Layout 320×240 y textos.
- Tests de escena.

### Fase 4 — Verificación y migración de datos (1–2 días)

- Verificar filas antiguas sin party (`party: []`).
- Comprobar ranking con 1 y 2 cuentas.
- Actualizar documentación y etiqueta.
- Prueba manual en staging con datos reales.

---

## 7. Criterios de aceptación

- [ ] El orden del ranking coincide con la opción elegida.
- [ ] Dos cuentas con mismas medallas/especies y tiempos distintos se ordenan
      como se especificó.
- [ ] El ranking muestra la party de la fila seleccionada (o inline, si se elige
      esa variante).
- [ ] Cada icono corresponde a la especie/forma/género/shiny correctos.
- [ ] Los iconos alternan sus dos frames.
- [ ] Una fila antigua sin party muestra un estado vacío, no rompe la pantalla.
- [ ] Cliente antiguo sigue consumiendo `/v1/leaderboard` sin cambios.
- [ ] Upload antiguo sin party sigue siendo aceptado.
- [ ] Tests de memoria y PostgreSQL verdes.
- [ ] Suite completa verde.

---

## 8. Riesgos

1. **Romper clientes antiguos por contrato estricto.** Mitigación:
   `include_party=1` opt-in y campos opcionales en upload.
2. **Ranking AFK si se elige tiempo descendente.** Mitigación: decisión de
   producto o usar `accepted_at`.
3. **Party desactualizada.** Mitigación: capturarla en el guardado, no en el
   worker.
4. **Iconos faltantes o variantes no soportadas.** Mitigación: fallback y
   validación de especie/forma.
5. **Espacio insuficiente en 320×240.** Mitigación: panel de seleccionada o mini
   iconos; prototipo visual antes de implementar.
6. **Datos sensibles.** Mitigación: solo especie/forma/género/shiny/egg; sin
   niveles, stats ni nombres de jugador.
7. **Migración de filas existentes.** Mitigación: `DEFAULT '[]'` y lectura
   tolerante.
8. **Incompatibilidad de despliegue.** Mitigación: servidor primero, cliente
   después; feature flag temporal si hace falta.

---

## 9. Preguntas para cerrar antes de implementar

1. ¿El ranking debe premiar **más tiempo** (opción A), **primero en lograrlo**
   (opción B), o **actividad reciente** (opción C)?
2. ¿La party se muestra solo en la fila seleccionada o en todas las filas?
3. ¿Se acepta publicar especies/forma/género/shiny/huevo sin stats?
4. ¿El ranking conserva la etiqueta “Casual” o pasa a “Global”?
