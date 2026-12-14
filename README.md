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

El script inicia `Game.rb` con el Ruby incluido en PSDK y aplica por defecto la
configuración online de staging (cuentas, nube y ranking). El archivo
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

`.\psdk.bat` inicia el juego con la configuración de staging ya aplicada:
cuentas, partidas en la nube y ranking. Es el mismo comando que usa Pokémon
Studio (`cmd.exe /c psdk.bat debug`), así que no hace falta un lanzador especial
para abrir el proyecto normalmente. El script de proyecto
`scripts/00001 Online/00000 0 0 OnlineEnvironment.rb` aplica estos valores antes
de cargar AuthClient y CloudSaveClient, aunque Studio regenere `Game.rb` o
`psdk.bat`.

```powershell
.\psdk.bat
```

Para forzar el modo local:

```powershell
$env:DUNGEON_CRITTERS_OFFLINE = '1'
.\psdk.bat
Remove-Item Env:DUNGEON_CRITTERS_OFFLINE
```

`psdk-online.bat` se conserva como alias compatible y para ejecutar la
verificación de solo lectura:

```powershell
.\psdk-online.bat --check
```

`--check` ejecuta `tools/verify_online_config.rb`, una verificación de solo
lectura que no se autentica ni modifica datos. Los flujos, límites y evidencia
están en [`docs/nube-en-juego.md`](docs/nube-en-juego.md).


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

## Limitaciones conocidas

- El ranking es casual; las métricas proceden del cliente y no están
	verificadas como progreso legítimo.
- Los archivos nativos de partida usan `Marshal`. No restaures archivos de
	origen no confiable; HTTPS y los hashes no eliminan el riesgo al cargarlos.