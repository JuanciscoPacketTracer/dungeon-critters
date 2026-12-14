# Dungeon Critters

Juego RPG desarrollado con RPG Maker XP y PSDK. El repositorio incluye los
datos y recursos del juego, una Dex web, pruebas automatizadas y una API Ruby
para funciones online como cuentas, guardados en la nube y clasificación.

## Equipo

| Integrante | Responsabilidad |
| --- | --- |
| Juan Francisco Hernandez Camacho | Desarrollo del proyecto |
| Omar Alexander Campos Gamez | Desarrollo del proyecto |
| Sebastin Sanchez Obeso | Desarrollo del proyecto |

**Docente:** Jorge Sandoval Leal

## Tecnologías y requisitos

| Área | Tecnología o versión documentada |
| --- | --- |
| Juego | RPG Maker XP, RGSS (`RGSS104E.dll`) y PSDK 3.0.6 |
| Herramientas de proyecto | Pokémon Studio 2.12.0 (`project.studio`) |
| API y pruebas Ruby | Ruby 3.4.4 (`.ruby-version`) y Bundler 4.0.20 (`Gemfile.lock`) |
| Servidor | Ruby, Roda, Puma y PostgreSQL/Supabase en el despliegue documentado |
| Dex web | HTML, CSS y JavaScript; publicación mediante GitHub Pages |

Para desarrollo en Windows se requiere Git y una instalación compatible de
Pokémon Studio/PSDK. Ruby 3.4.4 y Bundler 4.0.20 son necesarios para instalar
las gemas y ejecutar las pruebas Ruby. El runtime Ruby del juego lo proporciona
PSDK. PostgreSQL local solo es necesario para la prueba de integración que lo
requiere; la suite normal no necesita una base remota.

### Instalar Pokémon Studio y PSDK

- [Descargar Pokémon Studio desde sus releases oficiales](https://github.com/PokemonWorkshop/PokemonStudio/releases).
- Consultar la [guía oficial para instalar Studio y crear un proyecto](https://pokemonworkshop.com/en/documentation/get-started).
- Consultar la página oficial de [Pokémon SDK (PSDK)](https://pokemonworkshop.com/en/sdk).

Según la documentación oficial, PSDK se instala al crear un proyecto nuevo con
Pokémon Studio; no se distribuye como un instalador independiente. La guía
indica crear el proyecto nuevo en una carpeta vacía. Para este juego se ha
documentado PSDK 3.0.6; usa una versión compatible con el proyecto y no crees
un proyecto nuevo encima de esta carpeta.

## Descargar, configurar y ejecutar

En PowerShell, clona el repositorio y entra en su carpeta:

```powershell
git clone https://github.com/JuanciscoPacketTracer/dungeon-critters.git
Set-Location dungeon-critters
```

Instala Pokémon Studio siguiendo los enlaces anteriores. Crea un proyecto
temporal nuevo en una carpeta vacía para que Studio instale PSDK, o utiliza la
instalación compatible que ya tenga el equipo. El archivo `psdk.bat` contiene
una ruta local específica; edita su variable `PSDK_BINARY_PATH` para que
apunte al directorio `psdk-binaries` de la instalación local. Después ejecuta
desde la raíz del repositorio:

```powershell
.\psdk.bat
```

El script inicia `Game.rb` con el Ruby incluido en PSDK. El archivo
`cmd.bat` abre una consola; `debug_fast.bat` inicia el modo debug configurado
por el proyecto. La compilación Windows descrita en la documentación es
experimental y no equivale a un paquete final validado para distribuir.

Para instalar las dependencias Ruby de las pruebas, desde la raíz ejecuta:

```powershell
bundle install
```

## Controles

Los controles se pueden reasignar desde las opciones del juego. Mapeo inicial
de teclado documentado en el código:

| Acción | Teclas predeterminadas |
| --- | --- |
| Movimiento y navegación | Flechas, WASD o teclado numérico 8/2/4/6 |
| A: confirmar / acción | C, Espacio, Enter o Enter del teclado numérico |
| B: cancelar / volver | X, Retroceso, Escape o Shift izquierdo |
| X | V, tecla Menú o teclado numérico 3 |
| Y | B, teclado numérico 1 o Shift derecho |

También hay compatibilidad con mando; su asignación depende del dispositivo y
puede revisarse en las opciones de controles.

## Nube y protección de secretos

El juego es local-first: jugar y guardar localmente no depende de la conexión.
La sincronización requiere una API compatible y una identidad de build
coincidente entre cliente y servidor. El cliente utiliza estas variables:

- `DUNGEON_CRITTERS_API_URL`
- `DUNGEON_CRITTERS_CA_FILE`
- `DUNGEON_CRITTERS_COMPATIBILITY_ID`

El servidor requiere configuración adicional para la base de datos, el correo,
las versiones compatibles de juego/PSDK y el ID de compatibilidad. Consulta
[`server/README.md`](server/README.md) para el procedimiento y las variables
completas. Configura los secretos en el gestor de variables del entorno donde
se ejecuta el servidor; nunca los escribas en el código, el README, Git, logs
ni capturas. No conectes el cliente directamente a Supabase.

La restauración de saves está restringida por el riesgo del formato nativo
`Marshal`: un archivo manipulado puede ejecutar código Ruby al cargarse. El
hash y HTTPS no eliminan ese riesgo. Sigue las restricciones de staging y no
habilites restauración fuera del entorno autorizado.

### Funciones online en esta copia

Esta copia incluye `psdk-online.bat`, que inicia el juego con la configuración
de staging ya aplicada: cuentas, partidas en la nube y ranking. El lanzador
toma la ruta de PSDK de `psdk.bat` y no guarda secretos; la restauración desde
la nube solo se habilita con la URL exacta de staging. Uso:

```powershell
.\psdk-online.bat
.\psdk-online.bat --check
```

`--check` ejecuta `tools/verify_online_config.rb`, una verificación de solo
lectura que no se autentica ni modifica datos. Los flujos, límites y evidencia
están en [`docs/nube-en-juego.md`](docs/nube-en-juego.md). Para volver al modo
local, inicia con `.\psdk.bat`.

## Pruebas y ranking

Ejecuta la suite headless desde la raíz del repositorio:

```powershell
bundle exec ruby test/run.rb
```

La suite carga las pruebas `*_test.rb`; no inicia la ventana gráfica ni accede
a partidas locales. Las pruebas PostgreSQL son opcionales: requieren una base
local dedicada y `TEST_DATABASE_URL`. Sigue el procedimiento de
[`docs/persistencia-nube-entregable.md`](docs/persistencia-nube-entregable.md);
no apuntes las pruebas a una base de producción.

Para probar el ranking integrado, configura la API indicada en
[`server/README.md`](server/README.md), inicia el juego con conexión y abre la
pantalla de clasificación. La API ofrece `GET /v1/leaderboard?limit=10`. La
verificación académica del top 10 debe incluir una prueba visual en el juego;
las pruebas headless no la sustituyen. El ranking es casual: las métricas las
declara el cliente y el servidor no puede demostrar que reflejen progreso
legítimo.

## Dex web

La Dex está publicada en [GitHub Pages](https://juanciscopackettracer.github.io/dungeon-critters/).
Para configurarla en GitHub: abre **Settings → Pages**, elige **Deploy from a
branch**, selecciona `main` y la carpeta `/ (root)`, y guarda.

La página lee los datos existentes del repositorio, sin duplicarlos:

- Criaturas: `Data/Studio/pokemon/*.json`.
- Tipos e interacciones: `Data/Studio/types/*.json`.
- Configuración de triple tipo: `scripts/00000 Plugins/00002 DMC_TripleTypes/00000 Config.rb`.
- Sprites: `graphics/pokedex/pokefront/*.(gif|png)`.

Para actualizar la Dex, modifica los archivos de datos existentes y publica
los cambios en la rama configurada para Pages.

## Limitaciones conocidas y créditos

- El ranking es casual; las métricas proceden del cliente y no están
	verificadas como progreso legítimo.
- Los archivos nativos de partida usan `Marshal`. No restaures archivos de
	origen no confiable; HTTPS y los hashes no eliminan el riesgo al cargarlos.
- La nube depende de configuración y servicios externos. La partida local
	sigue disponible sin conexión.
- La documentación de persistencia describe pruebas headless y de staging,
	pero también enumera verificaciones gráficas y operativas pendientes.
- Hay una atribución documentada en [`credits/zv_healing_animation.md`](credits/zv_healing_animation.md): el plugin se atribuye a zhec y los gráficos y audio al Gen 9 Move Animation Project. Falta revisar que las licencias y créditos cubran todos los recursos externos antes de distribuir el juego.

## Control de versiones y trabajo colaborativo

### Repositorio y revisión docente

El remoto configurado es [JuanciscoPacketTracer/dungeon-critters](https://github.com/JuanciscoPacketTracer/dungeon-critters). Confirma que el docente pueda acceder a la rama o Pull Request de entrega; tener una URL de GitHub no demuestra permisos de lectura para una persona concreta.

### Commits y ramas

El historial contiene commits con mensajes descriptivos, por ejemplo `Document cloud requirements and identify compiled builds` y `Habilidades multiples y efectos de terreno por mapa`. Hay ramas de trabajo por funcionalidades e incidencias.

Flujo recomendado para la entrega: crear una rama por tarea, relacionarla con un issue, hacer commits pequeños que describan la acción y el alcance, abrir un Pull Request hacia `main`, revisar el diff y ejecutar las pruebas pertinentes antes de aprobar y fusionar. No se debe afirmar que todos los cambios históricos pasaron por Pull Request sin comprobarlo.

### Seguimiento de incidencias

El proyecto utiliza [GitHub Issues](https://github.com/JuanciscoPacketTracer/dungeon-critters/issues) para requisitos, tareas, dependencias e incidencias. Enlaza los issues relevantes desde el Pull Request de entrega y señala cuáles se completaron o siguen abiertos.

### `.gitignore`

El archivo `.gitignore` existe, pero requiere revisión: actualmente excluye `audio/` y `lib/`, con una excepción para `server/lib/`; no excluye partidas locales, logs, secretos ni artefactos generados de compilación. Antes de entregar, añade reglas apropiadas para archivos locales como `Saves/`, `Error.log`, `.env` y variantes con secretos, llaves privadas y salidas generadas, sin ignorar recursos fuente que el juego necesita.

Hay partidas y logs que ya aparecen versionados. Añadir reglas al `.gitignore` no los quita del índice ni del historial. Cualquier limpieza o reescritura histórica debe planificarse explícitamente y no elimina copias que ya existan.

### Registro de cambios de la entrega

Completa esta tabla al identificar el build final. Registra solo cambios incluidos y pruebas ejecutadas; no marques como verificado algo que no se comprobó.

| Versión o fecha | Cambios incluidos | Pruebas / verificación | Responsable |
| --- | --- | --- | --- |
| [Completar] | [Funciones y correcciones incluidas] | [Comandos ejecutados y resultado] | [Nombre] |

## Documentación relacionada

- [`docs/critter-cell.md`](docs/critter-cell.md): cambio de terminología de Poké Ball a Critter Cell, regeneración de catálogos y arte artesanal de las bolas.
- [`docs/critter-cells-system.md`](docs/critter-cells-system.md): items, crafting, multiplicadores de captura y animaciones de las nuevas Critter Cells.
- [`docs/interfaces-libro.md`](docs/interfaces-libro.md): tema visual de "libro antiguo" en pixel art para las interfaces online, el menú de pausa y las pantallas de carga/guardado, mochila, opciones, tarjeta de entrenador, equipo, resumen, misiones y crafting; recursos generados y verificación.
- [`docs/nube-en-juego.md`](docs/nube-en-juego.md): cómo iniciar el juego con las funciones online de staging y qué verifica el lanzador.
- [`docs/correo-verificacion-staging.md`](docs/correo-verificacion-staging.md): diagnóstico del fallo de correo de verificación y parche Mailjet preparado para staging.
- [`docs/control-versiones-documentacion.md`](docs/control-versiones-documentacion.md): evidencia y estado detallado de los requisitos 11.1–11.7.
- [`docs/persistencia-nube-entregable.md`](docs/persistencia-nube-entregable.md): estado, arquitectura, pruebas y limitaciones de nube y ranking.
- [`ROADMAP-NUBE-RANKING.md`](ROADMAP-NUBE-RANKING.md): decisiones y trabajo operativo vigente de nube y ranking.
