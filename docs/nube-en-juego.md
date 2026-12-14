# Nube y ranking en el juego

Esta copia del proyecto inicia con las funciones online de staging habilitadas
por defecto. El juego sigue siendo local-first: si no hay red o el jugador
fuerza el modo local, la partida local no depende de la nube.

## Inicio rápido

Desde la raíz del repositorio:

```powershell
.\psdk.bat
```

Ese es el mismo comando que usa Pokémon Studio (`cmd.exe /c psdk.bat debug`), así
que las funciones online ya están disponibles al abrir el proyecto normalmente.
El script de proyecto
`scripts/00001 Online/00000 0 0 OnlineEnvironment.rb` aplica los valores antes de
cargar AuthClient y CloudSaveClient; aunque Studio regenere `psdk.bat` o
`Game.rb`, la configuración online no se pierde. `psdk-online.bat` se conserva
como alias compatible y para el modo de verificación.

Para forzar el modo local:

```powershell
$env:DUNGEON_CRITTERS_OFFLINE = '1'
.\psdk.bat
Remove-Item Env:DUNGEON_CRITTERS_OFFLINE
```

Para comprobar la configuración sin abrir el juego:

```powershell
.\psdk-online.bat --check
.\psdk-online.bat --check --no-network
```

La primera forma valida también HTTPS y el contrato público del ranking contra
staging; la segunda solo revisa la configuración local. El verificador no se
autentica, no descarga partidas, no sube nada y no modifica el APPDATA real del
jugador.

## Variables que aplica el lanzador

| Variable | Valor | Uso |
| --- | --- | --- |
| `DUNGEON_CRITTERS_API_URL` | `https://dungeon-critters-staging.onrender.com` | Origen HTTPS de la API de Render |
| `DUNGEON_CRITTERS_CA_FILE` | `<PSDK_BINARY_PATH>\lib\cert.pem` | Bundle público de CA incluido con PSDK |
| `DUNGEON_CRITTERS_COMPATIBILITY_ID` | `source-23a04f2ae3ec4a18398d0e4ab4a9dcd26bd3f186` | Identidad de compatibilidad acordada para este build |
| `DUNGEON_CRITTERS_STAGING_RESTORE` | `true` | Habilita la restauración desde la nube |

Ninguno de esos valores es un secreto: son una URL pública, un certificado
público y una identidad de build. El lanzador no contiene claves de Resend,
credenciales de Supabase, contraseñas ni tokens. La restauración remota solo se
activa cuando la URL es exactamente la de staging; con otra URL el flag se
ignora aunque esté en `true`.

## Flujos en el juego

1. **Cuenta.** En el título, elige la tercera opción, *Cuenta y nube*. Allí se
   inicia sesión o se registra una cuenta. El correo debe estar verificado para
   acceder al perfil y a la nube. La sesión se conserva entre ejecuciones
   mediante el almacén DPAPI del usuario de Windows.
2. **Guardar en la nube.** Guardar en el juego sigue escribiendo primero el
   archivo local y confirmándolo; después encola la copia exacta de esos bytes
   para subirla por HTTPS. El menú de pausa, *Partidas en nube*, muestra el
   estado de la ranura, el historial de versiones, los conflictos y las
   subidas pendientes. Las subidas pendientes se reintentan cada 30 segundos
   tras los primeros intentos; un conflicto requiere elegir la rama local
   desde la comparación. La subida que ya estaba en cola en esta copia puede
   mostrarse como conflicto si la cabeza remota avanzó: se resuelve con A desde
   la comparación, sin descargar los bytes remotos.
3. **Cargar desde la nube.** Solo se ofrece desde el hub del título. El menú de
   pausa, *Partidas en nube*, muestra el estado y el historial, pero ahí la
   restauración no está disponible; si lo intentas, el juego te lo indica y te
   remite al hub del título. En el hub, selecciona la ranura con Shift y las
   flechas izquierda/derecha, elige una versión aceptada y confirma la
   sustitución. Antes de reemplazar, el juego avisa del riesgo del formato
   `Marshal`, comprueba la cuenta y conserva el archivo anterior con el sufijo
   `.pre-cloud-restore-....bak`. Tras restaurar se vuelve al título y se elige
   Jugar; no hace falta reiniciar. Si la pantalla del hub muestra que la carga
   está desactivada por la configuración de arranque, revisa que
   `DUNGEON_CRITTERS_STAGING_RESTORE` no haya quedado desactivada en tu
   lanzamiento local.
4. **Ranking.** El menú de pausa abre *Ranking*, con paginación de 20 entradas
   por página y filas propias marcadas. También se puede abrir desde el hub.
   El servidor solo admite `GET /v1/leaderboard` público y no expone `user_id`.
   Las métricas son declaradas por el cliente: el ranking es casual y no
   verificado. El orden prioriza medallas y especies; a igualdad de ambas, más
   tiempo de juego queda arriba. Cada fila muestra hasta seis iconos animados
   de la party (`graphics/pokedex/pokeicon`, hojas de 64×32 con dos frames de
   32×32). Las partidas subidas antes de la migración de party no muestran
   iconos hasta que se vuelvan a guardar.


## Verificación ejecutada

El 12 de diciembre de 2026 se ejecutó `.\psdk-online.bat --check` con el Ruby de
32 bits de PSDK 3.0.6 y la configuración anterior. Resultado: 13 comprobaciones
correctas y 0 avisos. El verificador confirmó, entre otras cosas:

- TLS verificado contra staging: `GET /health` respondió HTTP 200
  (`{"status":"ok"}`).
- La API expone las rutas que usa el cliente. Las rutas privadas
  (`/v1/me/profile`, `/v1/saves`, `/v1/saves/1/versions`) y la renovación de
  sesión respondieron HTTP 401 sin autenticación, como se espera, en vez de
  HTTP 400 de ruta inexistente.
- El ranking público respondió HTTP 200 y cumplió el contrato exacto de la
  pantalla del juego (`items`, `next_cursor` y los siete campos por entrada);
  devolvió una entrada con una página.
- El código real del cliente cargó con la configuración del lanzador:
  autenticación configurada, nube configurada, compatibilidad aplicada,
  restauración remota activa y ranking enlazado al menú.
- Existe una sesión persistente guardada para la URL de staging.
- La cola local quedó vacía tras aceptarse una subida: el almacén local registró
  la versión remota y su hash como base de la ranura 1. La sesión guardada se
  renovó en la misma ejecución. El ranking público conservó su mejor resultado
  histórico, como está diseñado.
- Para restaurar, elige la versión aceptada **con esta configuración**. Las
  versiones antiguas subidas con identificadores de compatibilidad
  provisionales no se pueden cargar con este build y el cliente las rechaza.

Esta verificación es de solo lectura y no sustituye la prueba gráfica de iniciar
sesión, guardar, restaurar y ver el ranking con una cuenta real.

## Límites y riesgos

- Es una configuración de **staging**, no de producción. No uses estos valores
  en un paquete que se distribuya a terceros.
- Guardar en la nube envía a staging los bytes reales de la partida. La
  restauración reemplaza la partida local de la ranura elegida; el respaldo
  `.pre-cloud-restore-....bak` es la vía de recuperación manual.
- Un archivo `Marshal` manipulado puede ejecutar código Ruby al cargarse. HTTPS,
  el hash y el respaldo no eliminan ese riesgo; por eso la restauración solo se
  habilita para staging con la URL exacta y permanece desactivada por defecto.
- Las versiones subidas con otra identidad de compatibilidad no se restauran
  con este build; el historial anterior a este cambio quedó con identificadores
  provisionales. Guardar una vez con esta configuración crea una versión
  restaurable.
- El plan gratuito de Render suspende la instancia sin tráfico; la primera
  petición puede tardar alrededor de un minuto y el cliente lo muestra como
  conexión pendiente, no como sincronización completada.
- La sesión persistente está protegida con DPAPI del usuario de Windows; en
  otro perfil hay que iniciar sesión de nuevo.
- No se probó el flujo gráfico completo en esta ejecución: el verificador
  headless no inicia sesión ni abre ventanas. La evidencia disponible de
  staging corresponde a observaciones previas del usuario y a las pruebas
  automatizadas del repositorio.

## Procedimiento relacionado

- [`docs/operacion-prueba-gratuita.md`](operacion-prueba-gratuita.md): operación
  de Render, Supabase y Resend.
- [`docs/persistencia-nube-entregable.md`](persistencia-nube-entregable.md):
  estado del entregable y evidencias.
- [`docs/online-use-cases.md`](online-use-cases.md): casos de uso detallados de
  Play, Créditos y Account and cloud (registro, verificación, inicio de sesión,
  guardado en nube, conflictos, restauración, perfil y ranking).
- [`server/README.md`](../server/README.md): configuración del backend y
  límites de seguridad.
