# Dungeon Critters API

La API es la única frontera entre el cliente y PostgreSQL/Supabase. El juego no
debe usar credenciales de Supabase ni conectarse directamente a la base de datos.

`GET /health` es público y devuelve solo `{"status":"ok"}` para la comprobación
de vida de Render; no comprueba la conexión a PostgreSQL ni la entrega de correo.

El despliegue requiere `DATABASE_URL` y, para enviar el correo de verificación,
una de estas dos configuraciones: `RESEND_API_KEY` y `RESEND_FROM_EMAIL`, o
`MAILJET_API_KEY`, `MAILJET_API_SECRET` y `MAILJET_FROM_EMAIL`. Si Mailjet está
configurado se usa primero; Resend queda como respaldo. `PUBLIC_API_URL` es
opcional y se usa para construir el enlace de verificación/recuperación. Los
secretos se configuran fuera del repositorio y no se escriben en logs.

### Correo con Mailjet

1. En Mailjet, abrir *Account Settings → Senders & Domains*, añadir la dirección
   remitente y confirmarla desde su buzón. Para staging basta con una dirección
   verificada; para producción conviene un dominio con SPF/DKIM.
2. En *Account Settings → REST API → API Key Management* crear una API Key y su
   Secret Key (o usar la API de envío v3.1). No hace falta configurar SMTP.
3. Configurar en Render: `MAILJET_API_KEY`, `MAILJET_API_SECRET`,
   `MAILJET_FROM_EMAIL`, opcionalmente `MAILJET_FROM_NAME`, y
   `PUBLIC_API_URL` con la URL pública del servicio.
4. Redesplegar y registrar una cuenta con otra dirección. Un remitente no
   verificado devuelve error de Mailjet y la API responde `503`; el alta se
   revierte y no se presenta como éxito. El plan gratuito de Mailjet tiene
   límites de envío diarios/mensuales.

`render.yaml` prepara el servicio Free de staging con Ruby 3.4.4, Puma y
despliegues automáticos desactivados. Requiere el grupo de entorno existente
`dungeon-critters-staging-ca` con el certificado público de Supabase como
archivo `supabase-ca.cer`. El cliente PostgreSQL exige `verify-full` y utiliza
el certificado en `/etc/secrets/supabase-ca.cer`. En Render se configuran el
host del pooler de sesión, el usuario limitado y su contraseña mediante
`PGHOST`, `PGUSER` y `PGPASSWORD`; la URI sin credenciales deja que libpq lea
esas variables. No aplicar las migraciones a `public` existente.
El manifiesto no ejecuta migraciones ni garantiza que los recorridos de cuenta
estén listos. Para correo de prueba restringido al titular de Resend, se puede
usar `onboarding@resend.dev`; otros destinatarios requieren un dominio propio
verificado.

`ruby tools\prepare_isolated_staging_sql.rb` genera SQL transaccional para
crear `dungeon_critters_staging` a partir de las nueve migraciones vigentes;
falla si el esquema ya existe, no modifica `public` y revoca acceso de PUBLIC,
anon, authenticated y service_role al esquema y sus tablas. Antes de ejecutar
el SQL, verificar que el proyecto de Supabase es el destino autorizado. Todavía
hay que preparar un rol de aplicación limitado y conexión TLS; no usar la
cuenta administradora de Supabase en Render.

`ruby tools\prepare_isolated_role_sql.rb` genera SQL para crear el rol
`dungeon_critters_staging_app` sin contraseña, darle permisos CRUD en el esquema
y habilitar RLS en sus tablas. La política concede al backend acceso a todas
las filas; el aislamiento entre cuentas se aplica en la API, no en esa política.
Configurar la contraseña por un canal seguro separado y comprobar el rol y la
conexión TLS antes de usar Render. El SQL rechaza un rol ya existente y no
altera los permisos de las tablas anteriores.

Los tests sustituyen Resend por un doble; no se ha enviado correo real. La
configuración externa de PostgreSQL, Resend y el dominio debe verificarse antes
del despliegue. El enlace de verificación contiene el token en el fragmento de
la URL y abre una página que pide confirmación antes de enviarlo por POST.

Rutas de cuenta: `POST /v1/accounts`, `POST /v1/accounts/verify-email`,
`POST /v1/accounts/resend-verification`,
`POST /v1/accounts/recovery`, `GET /v1/accounts/recover`,
`POST /v1/sessions/recovery`,
`POST /v1/sessions`, `POST /v1/sessions/refresh`,
`DELETE /v1/sessions/current` y `GET /v1/sessions/current`.

La API local también monta `GET/PATCH /v1/me/profile`,
`GET /v1/saves`, `GET /v1/saves/{slot}/versions`,
`GET /v1/saves/{slot}/versions/{version_id}`,
`POST /v1/saves/{slot}/versions` y `GET /v1/leaderboard`.
Las partidas se transportan como Base64 de los bytes nativos; el servidor
valida tamaño/hash y nunca deserializa `Marshal`. El score es declarado por el
cliente. `GET /v1/leaderboard` es público y devuelve `is_self` como booleano;
solo una sesión verificada marca la fila propia y la respuesta nunca expone
`user_id`. El orden es medallas desc, especies desc, tiempo desc y fecha asc.
Aplicar `002_opaque_saves_and_leaderboard.sql` y, en bases existentes,
`010_leaderboard_party.sql` antes de desplegar el servidor que lee
`leaderboard_entries.party`; no aplicar migraciones remotas sin aprobación.

`POST /v1/saves/{slot}/versions` acepta un campo opcional `party` con hasta seis
objetos `{species_id, form, female, shiny, egg}`. El servidor los valida y los
guarda para la fila pública del ranking. `GET /v1/leaderboard?include_party=1`
añade `party` a cada entrada; sin ese parámetro se conserva el contrato de siete
campos. El cliente antiguo sigue funcionando sin enviar party y sin pedirla.

El cliente del juego necesita `DUNGEON_CRITTERS_API_URL`,
`DUNGEON_CRITTERS_CA_FILE` y `DUNGEON_CRITTERS_COMPATIBILITY_ID`. El último
valor debe identificar de forma estable el build y los plugins compatibles;
sin él, la sincronización de partidas permanece desactivada. No incluir
certificados privados, tokens ni credenciales en el repositorio.
La restauración está desactivada por defecto. Solo para pruebas en staging,
el proceso del juego admite `DUNGEON_CRITTERS_STAGING_RESTORE=true` si
`DUNGEON_CRITTERS_API_URL` es exactamente
`https://dungeon-critters-staging.onrender.com` (o esa URL con `/` final).
Esta opción no configura el servidor. Desde el título, Shift y las flechas
seleccionan la ranura; la confirmación advierte del riesgo de `Marshal` y
una partida local existente se guarda con sufijo `.pre-cloud-restore-....bak`;
PSDK excluye estos respaldos del selector de partidas.
Una interrupción durante el reemplazo puede exigir recuperación manual de
esa copia o resolución de conflictos. Se ha probado la restauración y carga
en la copia aislada de staging, incluida la carga sin reiniciar.
El servidor requiere además `DUNGEON_CRITTERS_GAME_VERSION`,
`DUNGEON_CRITTERS_PSDK_VERSION` y `DUNGEON_CRITTERS_COMPATIBILITY_ID`, iguales
exactamente a los valores del cliente compatible. Si falta alguno, las nuevas
subidas devuelven `compatibility_unconfigured`; si alguno difiere, devuelven
`incompatible_build`. El cliente conserva la instantánea, muestra la causa y
no reintenta automáticamente. Las repeticiones idempotentes ya registradas
conservan su respuesta incluso si cambia el build. El ranking y el juego local
siguen disponibles. Antes de desplegar, establecer y distribuir una identidad
reproducible de build y plugins; un ID elegido manualmente no prueba que dos
instalaciones sean compatibles.

Para un paquete de lanzamiento autocontenido y ya terminado, ejecutar
`ruby tools\build_compatibility_id.rb C:\ruta\paquete`. La herramienta calcula
SHA-256 de las rutas y bytes de todos los archivos del paquete, incluidos motor,
plugins y datos; rechaza enlaces y algunas rutas de usuario conocidas. Acepta
tanto el formato sin compilar con `pokemonsdk/scripts/ScriptLoad.rb` como el
formato compilado de PSDK con `Game.exe`, `Game.yarb`, `Data/Scripts.dat` y
los archivos `Data/0.dat` a `Data/5.dat`. El directorio `Saves` de la raíz
solo se admite si está vacío. Estas comprobaciones no pueden demostrar que
el paquete contenga todas sus dependencias. Usar únicamente una copia limpia,
inmutable y sin partidas, sesiones, claves ni datos personales: el filtro de
nombres no detecta todos los posibles secretos. No ejecutar sobre la instalación
de un jugador. Guardar el ID fuera del paquete para no cambiar su contenido
después de calcularlo, y configurarlo en cliente y servidor junto con las
versiones correspondientes. Un cambio en cualquier archivo cambia el ID,
incluso si no afecta la compatibilidad; generar un paquete nuevo requiere
coordinar el servidor. El ID no es una firma ni verifica la instalación al
ejecutarse. Se compiló un paquete experimental en una copia aislada; aún no
se ha validado gráficamente ni preparado para distribuirlo.
En la pantalla de cuenta, `Y` cambia entre inicio de sesión y registro. Tras
registrarse, el correo debe verificarse para acceder al perfil y la nube; el
envío real y el flujo gráfico aún deben comprobarse.

Argon2id usa formato PHC con `m=19456`, `t=2`, `p=1`. Los tokens se almacenan
solamente como SHA-256, la renovación rota el token y cada cuenta mantiene como
máximo cinco sesiones activas.
Una cuenta sin verificar puede iniciar una sesión restringida y reenviar el
correo con sus credenciales, pero no acceder al perfil ni a los saves. El
estado de verificación se consulta en cada solicitud y se incluye en las
respuestas de sesión; el ranking público sigue accesible sin identificarla.

La migración `005_alias_reservations.sql` debe aplicarse antes del backend
que reserva durante 90 días los alias liberados; su dueño puede recuperarlos
tras el plazo de cambio de 30 días. Detener los cambios de alias del backend
anterior hasta iniciar el nuevo, que es el único que registra las reservas.
No se pueden reconstruir los alias liberados anteriormente, porque no se
guardó su historial. En esquemas ya creados también deben actualizarse los
permisos y la política RLS de la tabla nueva antes de iniciar el backend.

La migración `006_password_attempts.sql` debe aplicarse antes del backend con
límites de contraseña, y su tabla necesita los permisos y la política RLS del
backend. Detener las escrituras del backend anterior durante la transición:
una versión antigua no registra estos intentos. El inicio de sesión y el
reenvío comparten límites persistentes por correo normalizado, incluidos
correos desconocidos. Tras tres fallos se espera 30 segundos, aumentando
hasta cinco minutos; tras 24 horas sin intentos se borra el estado en la
siguiente comprobación. El estado guarda un hash del correo, que no garantiza
anonimato frente a ataques de diccionario. Se conservan como máximo 10 000
registros activos: al llenarse, las direcciones sin registro reciben 429 hasta
que caduquen entradas. Un atacante puede retrasar el acceso de una cuenta o
agotar esa capacidad; además, el adaptador carga todos los registros en cada
transacción. La protección por IP descrita abajo aún requiere validación de
infraestructura y pruebas de capacidad; no considerar este conjunto suficiente
para desplegar recuperación ni exponer el reenvío sin esas comprobaciones.

La migración `007_ip_request_limits.sql` y los permisos/RLS de su tabla deben
preceder al backend nuevo. `DUNGEON_CRITTERS_TRUSTED_PROXIES` contiene una lista
de direcciones o redes CIDR separadas por comas. Sin configuración, el backend
de `config.ru` devuelve 503 al iniciar sesión y reenviar verificación; ranking,
juego local y renovación de sesiones no dependen de ese ajuste. Se rechazan
redes que confíen en todas las direcciones. El servidor solo acepta cabeceras
reenviadas desde un peer configurado y recorre `X-Forwarded-For` desde la
derecha hasta el primer salto no confiable.

No usar valores supuestos para Render: antes de autorizar un despliegue hay que
verificar todos los saltos reales, sus redes, que cada proxy añada o sustituya
correctamente la cabecera y que no exista una ruta que evite esos proxies.
Una red de confianza demasiado amplia o un proxy que conserve un valor
falsificado permitirían eludir el límite. También hay que ensayar que clientes
distintos se identifiquen por separado y que cabeceras falsificadas no cambien
su IP. Las pruebas locales no demuestran la topología real.

Inicio de sesión y reenvío comparten un límite persistente de 30 solicitudes
por IP en 60 segundos, con espera progresiva de hasta diez minutos y un máximo
de 10 000 IP activas; al llegar a ese máximo se rechazan IP nuevas hasta que
caduquen entradas. Un atacante puede agotar esa capacidad o afectar a usuarios
que comparten IP. Se almacenan hashes de IP, que no garantizan anonimato. El
adaptador recarga todos los registros por transacción y no se ha probado bajo
carga. La solicitud y el canje de recuperación comparten también este límite.

La recuperación de cuenta está desactivada por defecto. La migración
`008_account_recovery.sql` y los permisos/RLS de sus dos tablas deben preceder
al backend actualizado incluso con recuperación desactivada. No activar ni
desplegar sin verificar los proxies reales, capacidad y entrega de correo.
Para una prueba autorizada, `DUNGEON_CRITTERS_RECOVERY_ENABLED=true` habilita
el flujo; `false` lo desactiva y otros valores impiden iniciar el servidor.
Además se requieren `RESEND_API_KEY`, `RESEND_FROM_EMAIL` y `PUBLIC_API_URL`
explícita con HTTPS (HTTP solo se admite para localhost). La solicitud acepta
el correo sin contraseña; muestra el mismo resultado para cuentas verificadas,
desconocidas y sin verificar, sin confirmar que el correo se haya entregado.
Cada dirección tiene espera progresiva de uno a treinta minutos, con estado
persistente durante 24 horas. Se admiten hasta 10 000 límites y 10 000 códigos
pendientes, incluidos registros ficticios para correos desconocidos. La
capacidad agotada rechaza nuevas solicitudes; una persona maliciosa puede
provocar denegación de servicio. Los hashes de correo no garantizan anonimato.

Los envíos usan como máximo 16 workers por proceso y no constituyen una cola
duradera: un reinicio o fallo del proveedor puede perder el correo aun cuando
la solicitud haya sido aceptada. Los fallos del worker se registran por clase,
sin token ni destinatario; hay que vigilar esos fallos y solicitar otro código
tras la espera. La ejecución asíncrona reduce la diferencia directa entre
respuestas, pero no garantiza tiempos indistinguibles, especialmente bajo
saturación. Falta medir privacidad y capacidad antes de habilitar el servicio.
El enlace contiene un código de un solo uso en el fragmento y la página lo
muestra sin canjearlo automáticamente; requiere JavaScript. Desde Cuenta,
F4 permite solicitarlo y acceder al campo para pegarlo con Ctrl+V. El código
vence a los 30 minutos, concede acceso a la cuenta y no debe compartirse.
Al canjearlo se revocan las sesiones previas y los demás códigos de esa cuenta.
Si se pierde la respuesta del canje, solicitar otro código: no se puede repetir
el anterior. La recuperación no cambia la contraseña ni el correo. Aún faltan
pruebas de entrega real, interfaz gráfica y persistencia de sesión en el juego.

El token de acceso vence a los 15 minutos; el de renovación dura 30 días y
se rota al usarlo. La migración `003_access_token_expiry.sql` debe aplicarse
antes de iniciar el backend actualizado. Limita la vida restante de los
tokens de acceso existentes a un máximo de 15 minutos sin extender la
renovación. La versión actual del cliente usa `access_expires_at` para renovar;
clientes antiguos que solo interpreten `expires_at` pueden perder acceso
online al vencer el token y deben actualizarse o volver a iniciar sesión.
Coordinar migración, backend y cliente antes de un despliegue autorizado.
Los enlaces de verificación nuevos caducan a los 30 minutos. La migración
`004_verification_expiry.sql` ajusta los enlaces pendientes emitidos con el
plazo anterior de 24 horas a 30 minutos desde su emisión; algunos caducarán
inmediatamente. Antes de aplicarla una sola vez, confirmar que todos los
enlaces pendientes se emitieron con ese plazo y detener las escrituras del
backend antiguo. Ejecutarla antes de iniciar el backend nuevo: aplicarla
después acortaría incorrectamente los enlaces nuevos. Si no puede confirmarse
el plazo anterior, no ejecutarla sin una estrategia de migración revisada.
Para una cuenta sin verificar, el reenvío exige correo y contraseña, no crea
una sesión, invalida los enlaces anteriores y limita los envíos a uno por
minuto por cuenta. Las credenciales incorrectas producen el mismo error para
correos existentes e inexistentes. Falta validar visualmente el flujo y el
envío real, y completar la protección contra intentos de contraseñas antes de
desplegarlo. La recuperación de contraseña es un flujo distinto y aún falta.

El adaptador de cuentas PostgreSQL recarga el estado dentro de cada transacción
y usa un advisory lock para serializar operaciones de cuenta, incluidos los
hashes de contraseña. Así, varias instancias observan revocaciones y no pueden
renovar dos veces el mismo token. Las conexiones se cierran al terminar cada
operación. Este adaptador recarga/persiste las colecciones completas: su coste
debe medirse antes de aumentar el volumen; no es una validación de carga.

## Pruebas PostgreSQL locales

La suite normal no conecta a PostgreSQL. Para activar las pruebas de la API
opaca, usar una base local dedicada llamada `dungeon_critters_test`:

```powershell
$env:TEST_DATABASE_URL = 'postgresql://postgres@127.0.0.1:5433/dungeon_critters_test'
bundle exec ruby test\server_opaque_saves_postgres_test.rb
```

La contraseña se configura fuera del repositorio mediante el mecanismo local
de libpq, por ejemplo `pgpass.conf`; no incluirla en el comando ni compartir el
archivo. Cada prueba crea un esquema con nombre aleatorio, ejecuta las cuatro
migraciones y elimina solo ese esquema al terminar. No altera las tablas
existentes de `public`. El usuario de prueba necesita permiso para crear
esquemas. La URL rechaza destinos remotos, otras bases y parámetros de consulta.

Con `TEST_DATABASE_URL` configurada, `bundle exec ruby test/run.rb` incluye
también estas pruebas. Para volver a la suite sin PostgreSQL:

```powershell
Remove-Item Env:TEST_DATABASE_URL
```
