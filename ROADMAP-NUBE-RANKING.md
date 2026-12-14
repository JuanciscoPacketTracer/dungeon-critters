# Roadmap: nube y ranking

Guía de trabajo activa. Los requisitos y dependencias oficiales están en
#9 y sus issues; consultar su estado y comentarios antes de cerrar trabajo.
El diseño anterior de saves estructurados está archivado y no es el contrato
vigente.

## Objetivos y estado

| Objetivo | Estado | Falta para aceptarlo |
| --- | --- | --- |
| Subir partidas privadas | Cliente, API, cola e interfaces implementados y probados localmente. El usuario vio una entrada de ranking tras guardar. | Desplegar la versión actual y comprobar con una partida de prueba los bytes/hash, estados, reinicios, reintentos, cuentas y conflictos en el juego. |
| Restaurar desde nube | Reemplazo probado en la copia aislada de staging, incluida la carga sin reiniciar; el usuario autorizó la activación anticipada solo allí. | Completar pruebas de errores y recuperación; la prueba en otro Windows #43 sigue pendiente. |
| Ranking casual | API y pantalla implementadas; el usuario observó una entrada real. | Validar en el juego paginación, estados vacío/error, visitantes y fila propia; completar la aceptación operativa. |

El juego es local-first: guardar y jugar localmente no dependen de la nube.
No se declara completado un objetivo por tener código o tests headless.

## Decisiones vigentes

- El cliente sube los bytes exactos del save confirmado mediante Base64 y
  SHA-256; el servidor valida el envelope, límites, propiedad y compatibilidad,
  pero nunca deserializa `Marshal`.
- El cliente declara medallas, especies capturadas y tiempo. El ranking es
  casual y manipulable; el servidor no verifica el progreso.
- Cada ranura local está ligada a una cuenta y a un único cloud slot. Las
  versiones son inmutables; `upload_id` y padre permiten reintento idempotente
  y detección de conflictos. Una rama divergente no sustituye la vigente.
- Conservar las últimas diez versiones aceptadas durante 90 días sin borrar
  la vigente; las ramas de conflicto se conservan indefinidamente y pueden
  aumentar el almacenamiento. El ranking conserva el mejor resultado
  histórico de versiones aceptadas.
- El usuario autorizó activar restore anticipadamente solo en staging, antes
  de #43. Una partida `Marshal` manipulada puede ejecutar código Ruby al
  cargarla; hash, TLS y copia local no eliminan ese riesgo. El flag permanece
  desactivado por defecto y solo admite la URL exacta de staging.
- Mantener TLS verificado, autorización por cuenta, protección DPAPI de
  sesiones, límites explícitos y secretos fuera del juego, repo y logs.
  No debilitar estas garantías ni arriesgar partidas para acelerar la entrega.
- #36 está supersedido; #43 continúa abierto y diferido. #38, #44 y #45 se
  alinearon con #9. No cerrar issues sin autorización.

## Siguientes pasos

### 1. Preparar una versión reproducible

- Revisar los cambios locales y sus dependencias sin incluir partidas,
  credenciales ni el trabajo concurrente del otro agente. El usuario autorizó
  commit y push de los cambios revisados y verificados; aún no se han hecho.
- Ejecutar la suite de Ruby, PostgreSQL aislado y Ruby PSDK de 32 bits. #45
  exige también `podman build -f Dockerfile.ruby-3.0 -t dc-ruby30 .` seguido
  de `podman run --rm dc-ruby30`: actualmente el contenedor carece de
  dependencias del proyecto y falla al cargar la suite. PSDK está instalado
  externamente; resolver el contexto sin omitir pruebas ni asumir derechos de
  redistribución.
- Preparar un paquete completo, limpio e inmutable; comprobarlo en dos
  instalaciones y generar su identidad con `tools/build_compatibility_id.rb`.
  Configurar el mismo ID y versiones en cliente y servidor. El ID es una
  declaración, no una firma ni prueba de integridad. El compilador de PSDK
  generó en una copia aislada un paquete experimental de Windows sin partidas
  ni sesiones. La herramienta admite el formato compilado y calculó su ID;
  Ruby del paquete cargó sus dependencias HTTPS y DPAPI desde el propio
  paquete. Esto no demuestra que el juego arranque, que la nube funcione en
  él ni que tenga derechos de redistribución. No está listo para distribuir.

### 2. Coordinar staging

- Render y el esquema `dungeon_critters_staging` están en uso para pruebas;
  el esquema comparte un proyecto Supabase de producción. No modificar
  `public` ni otros datos del proyecto. El usuario autorizó las migraciones y
  el despliegue de staging, pero no cerrar issues ni cambiar decisiones.
- El usuario proporcionó `9fffcecee2e49124f077d0a585ca48dad09f255e` como
  SHA solicitado del despliegue Live. Ese commit usa un TTL de verificación
  de 24 horas; `/health` respondió 200, pero no identifica la versión ni
  comprueba PostgreSQL o correo.
- La inspección de solo lectura encontró las ocho tablas originales en el
  esquema de staging, todas con RLS y una política cada una. La lista de
  migraciones de Supabase está vacía; no demuestra por sí sola el estado de
  migraciones aplicadas fuera de ese registro. La columna `sessions.access_expires_at`
  de la 003 todavía no existe; no se aplicaron cambios.
- Antes de migrar, detener las escrituras del backend antiguo y comprobar el
  esquema real. Aplicar 003–008 en orden con los permisos y políticas RLS
  correspondientes, y coordinar el arranque del nuevo backend y clientes.
  La 004 acorta enlaces pendientes emitidos con el TTL anterior: aplicarla
  **una sola vez**, antes del backend nuevo; algunos enlaces expirarán.
  La 005 no puede recuperar el historial anterior de alias liberados.
- El backend local devuelve 503 en login y reenvío sin proxies confiables
  configurados. Verificar de forma reproducible la frontera de confianza y la
  resistencia a cabeceras falsificadas antes de desplegar; no adivinar redes
  ni usar las redes de salida como si fueran proxies de entrada. El
  [artículo oficial de Render](https://render.com/articles/how-render-handles-ddos-attacks)
  confirma Cloudflare y un balanceador, pero no especifica cómo se tratan
  cabeceras aportadas por el cliente ni las redes confiables del salto final;
  su ejemplo leyendo el primer valor no demuestra resistencia a falsificación.
  Para resolverlo sin esperar a terceros, observar en un servicio de prueba
  aislado el peer y la cadena con y sin una cabecera inventada, sin registrar
  tokens ni datos de jugadores, y contrastar el resultado con una frontera
  verificable; una observación aislada no demuestra todas las rutas posibles. La
  recuperación permanece apagada hasta validar también privacidad, capacidad
  y entrega real.
- Se creó un volcado cifrado y legible fuera del repositorio; el usuario
  guardó la clave EFS fuera del equipo. Un ensayo restauró el volcado completo
  en PostgreSQL Supabase aislado, sin red y en memoria sin intercambio:
  coincidieron los recuentos de ocho tablas de staging, los seis payloads con
  sus hashes almacenados y RLS. Se necesitaron dos roles temporales sin login.
  El volcado no incluye propietarios/ACL, claves de Vault ni configuración
  externa: la recuperación operativa completa del proyecto sigue sin
  verificarse. #16 también exige usar el script de operación documentado.
- Verificar rollback, límites, crecimiento de conflictos, costes y logs
  redactados. No activar servicios ni migraciones solo porque `/health`
  responda. Ver `docs/operacion-prueba-gratuita.md` y `server/README.md`.

### 3. Validar en el juego

- Con cuenta y partida de prueba, verificar subida confirmada y bytes,
  desconexión, respuesta perdida, reinicio, reintentos, cambio de cuenta,
  historial y conflictos por ranura. La partida local debe seguir jugable.
- En staging, una primera partida de prueba se sincronizó; tras reiniciar,
  el siguiente guardado produjo un conflicto inesperado. Se corrigió la
  identificación de los bytes cargados y se probó con casos sintéticos.
  Después se restauró una rama de conflicto y un guardado posterior indicó
  correctamente esa rama como padre, que no era la versión vigente. Hubo un
  nuevo conflicto. Tras resolverlo, un reinicio y guardado desde la versión
  aceptada vigente terminaron sincronizados: el hash local coincidió con la
  base confirmada y no quedaron subidas pendientes.
- En la copia de staging se restauró la versión A sobre una partida local
  distinta: el hash local coincidió con A y el respaldo con la partida
  anterior. El usuario confirmó que A cargó tras reiniciar y que otra versión
  aceptada cargó sin reiniciar tras restaurarla desde el título.
- Localmente, los fallos transitorios de renovación de sesión y de subidas
  pendientes vuelven a intentarse cada 30 segundos tras los primeros intentos;
  las entradas agotadas anteriormente requieren reintento manual. En la copia
  aislada, el usuario confirmó que la base era la cabeza remota, guardó sin
  conexión y observó `synced` tras reconectar; el hash local coincidió con la
  base confirmada y la cola quedó vacía. La prueba no demuestra por sí sola
  que se renovara la sesión ni cubre todos los tiempos o fallos de red.
  Una subida que recibe HTTP 401 se conserva para reintento, incluido su
  identificador idempotente; la cuenta se comprueba de nuevo antes de subir.
  Falta validar en el juego la recuperación al renovar o volver a iniciar sesión.
- Al iniciar sin internet, la sesión no reapareció tras reconectar y quedó una
  subida pendiente. Se reprodujo en pruebas que un error de DNS detenía la
  recuperación y se corrigió localmente; al repetir la prueba en el juego, la
  sesión siguió sin reaparecer. La causa de esa ejecución sigue sin determinarse.
- El atajo de cuenta en el mapa provocó un cierre por un método definido en
  la clase equivocada; se corrigió y se añadió una prueba de su despacho.
  La opción de nube del menú de pausa permanece visible sin sesión y muestra
  el estado local sin consultar el historial remoto. Ambas correcciones están
  probadas automáticamente, pero falta comprobarlas en el juego.
- Verificar cuenta, ranking e historial gráficamente, con sus errores y
  textos en español e inglés. El usuario ya confirmó misión activa, menú
  desplazable, fabricación, misiones, tres tipos en batalla y tres
  habilidades visibles; la página de cintas fue retirada.
- La restauración se ofrece únicamente desde el hub del título: Shift y
  las flechas cambian la ranura. Tras avisar de sustitución, copia y riesgo
  de ejecución, exige confirmación, comprueba la cuenta y bloquea colas o
  sincronizaciones pendientes. Conserva el archivo previo con el sufijo
  `.pre-cloud-restore-....bak`, excluido del selector de partidas de PSDK.
  El temporal se crea en el mismo directorio, fuera del prefijo de partidas,
  para que una interrupción tampoco lo convierta en una ranura.
  Activación temporal en el proceso del juego:
  `DUNGEON_CRITTERS_STAGING_RESTORE=true` junto con la URL exacta
  `https://dungeon-critters-staging.onrender.com`. Faltan pruebas de errores,
  interrupciones y el flujo de producción.
- Una interrupción del proceso entre renombres y registro de procedencia no
  es transaccional: puede requerir recuperar manualmente la copia previa o
  resolver un conflicto posterior. No hay prueba de corte de energía.
- Registro, correo, login persistente, alias y una entrada de ranking fueron
  observados por el usuario. Recuperación está implementada localmente pero
  desactivada y requiere prueba gráfica, correo real y privacidad/capacidad
  bajo carga. Su envío asíncrono puede perder correo en un reinicio.
- La sesión restringida de correo no verificado está implementada y probada
  localmente: permite reenviar con credenciales, renovar y cerrar sesión,
  impide perfil y nube y mantiene público el ranking. Las subidas en cola no
  se consumen hasta verificar. Falta desplegarla y comprobarla en el juego y
  con correo real. El cambio de correo sigue fuera del alcance definido.
- Última suite headless completa: 274 pruebas y 2787 aserciones sin fallos
  en Ruby 3.4 y en Ruby PSDK 3.0.6 de 32 bits. Una ejecución PSDK detectó
  dependencia del orden entre tests por una sesión no limpiada; se corrigió
  y se repitió la misma semilla sin fallos. PostgreSQL 17 aislado: 28 pruebas y 192
  aserciones sin fallos. No sustituyen la prueba gráfica ni el despliegue.
- La prueba DPAPI entre dos perfiles Windows pasó; no equivale a #43. El
  correo real se probó solo para la cuenta del usuario, no para testers
  arbitrarios con dominio y remitente verificados.
- Faltan iconos para ranking, nube y perfil; ver `docs/interfaces-y-textos.md`.
- El 12-DIC-2026 se corrigió el mensaje de la pantalla de historial del menú de
  pausa: ahora indica que la carga solo se ofrece desde el hub del título y, en
  el hub, distingue la restauración desactivada por la configuración de arranque.
  Los textos compilados se regeneraron y la suite pasó con 281 pruebas.
- El registro de cuentas nuevas en staging falla con HTTP 500: Resend rechaza
  destinatarios distintos del titular de la cuenta con el remitente de prueba.
  Se preparó y probó un parche Mailjet sobre el commit desplegado `f874629`
  (152 pruebas, 965 aserciones, 0 fallos, 1 omisión), pero no se ha desplegado.
  Detalle y pasos en `docs/correo-verificacion-staging.md`.
- El 13-DIC-2026 se completó la ronda de arte: botones de control cosidos en todo
  el proyecto (`pokedex/book_buttons.png`), transición de pausa con cortina,
  descripción de opciones legible, fondos de cuaderno (misiones) y banco de
  crafting, tarjeta de entrenador ajustada, y rename/arte de **Critter Cell**
  (Poké Ball → Critter Cell en catálogos EN/ES y 96 PNG artesanales). Se
  integró el mailer Mailjet con pruebas. La suite pasó con 294 pruebas y 2961
  aserciones; el arranque no añadió errores. La verificación visual en juego
  sigue pendiente de las capturas del usuario.
  Ver `docs/interfaces-libro.md` y `docs/critter-cell.md`.
- Esta copia incluye `psdk-online.bat` y `tools/verify_online_config.rb`. El
  lanzador aplica solo a ese proceso la URL de staging, el bundle CA de PSDK, la
  compatibilidad `source-23a04f2...` y la restauración de staging; `--check`
  ejecuta una verificación de solo lectura. El 12-DIC-2026 esa verificación pasó
  13 comprobaciones sin avisos: TLS y `/health`, rutas de sesión, nube y ranking
  presentes, contrato del ranking, carga del cliente, sesión persistente y una
  subida pendiente en cola con la misma compatibilidad. La prueba gráfica de
  cuenta, subida, restauración y ranking sigue pendiente y no se declara
  completada. Ver `docs/nube-en-juego.md`.

## Trabajo paralelo: habilidades y terrenos

Se implementaron habilidades simultáneas y propias, predicados para tipos
personalizados y seis terrenos de mapa. Las pruebas focalizadas pasaron:
33 pruebas y 620 aserciones en Ruby 3.4; cubren, entre otros, acumulación,
supresión, copia, mensajes y cambio de terreno. En Ruby PSDK 3.0 las pruebas
de tipos, Drainfang y terrenos pasaron, pero dos pruebas de habilidades
múltiples fallaron porque invocan `Enumerator#compact`, no disponible en
esa versión; esto no demuestra un fallo de la mecánica. Los mapas 22 y 25
tienen terreno asignado en la configuración actual. Falta validar combates
completos, avisos, balance y presentación en el juego; no hay gráficos
específicos de terreno. Este trabajo no cambia los gates de nube y ranking.

## Límites operativos

- No imprimir ni compartir credenciales, correos, tokens, cabeceras, contenido
  de saves ni respaldos. La copia de base de datos no revierte efectos externos
  de código malicioso.
- El límite por correo/IP y la entrega de recuperación tienen capacidad
  acotada; pueden bloquear usuarios o perder correo. Los tiempos bajo carga y
  la topología real de Render aún no están demostrados.
- Pendientes de #9: lista básica de términos de alias; la selección de términos
  y tratamiento de falsos positivos necesitan una política explícita.
- Antes de modificar servicios o fuentes de despliegue, comprobar el estado
  actual y preservar los cambios concurrentes. Merge, producción, cambios de
  issues y activación de restore fuera de staging requieren autorización específica.
- Las ramas públicas `main` e `issue-23-sessions` ya contienen partidas y
  registros versionados. No incorporar nuevas partidas ni propagar los
  cambios de datos personales en una integración; retirar archivos del árbol
  no elimina los objetos históricos ni copias ya realizadas. La estrategia
  de limpieza y cualquier reescritura de historia requieren autorización.
- La rama aislada `integration/cloud-release` parte de `main` y deja de
  versionar partidas y logs en revisiones futuras, sin borrar archivos locales.
  Aún no incorpora la nube: `main` y el prototipo tienen esquemas distintos
  para sesiones y para la tabla `save_versions`, y `main` exige TLS PostgreSQL
  `verify-full` mientras el prototipo usa una conexión directa. Se requiere
  una integración y migración que preserven los datos de ambos modelos y las
  garantías de `main`, con ensayos aislados antes de cualquier despliegue.
- Existe una integración **local y no publicada** en el worktree aislado:
  mantiene versiones estructuradas y opacas en tablas separadas, reutiliza
  sesiones, perfiles y TLS de `main`, y agrega RLS a las tablas nuevas.
  PostgreSQL aislado probó conservación del registro antiguo, idempotencia,
  conflictos, aislamiento entre cuentas, sesión vencida y bloqueo RLS para
  un rol de lectura sin bypass. No se han migrado los saves existentes de
  staging ni verificado allí los permisos efectivos del backend.
- La integración local se compiló en una copia aislada, sin saves ni sesiones.
  El paquete contiene los scripts de cuenta, nube y ranking, pero carece de
  audio porque la rama limpia no incluye esos recursos. PSDK omitió Fiddle:
  se añadió desde la instalación local y el Ruby empaquetado pudo cargar
  HTTPS y la biblioteca de DPAPI. Aún no se ha probado
  visualmente ni con el backend compatible; no es una versión final.

- Critter Cells: 9 modelos monocolor, 23 materiales, recetas runtime y bonus de captura; iconos/animaciones generados; textos 170/171 corregidos.
