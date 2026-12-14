# 11. Control de versiones y documentación

Documento de apoyo para la revisión del proyecto Dungeon Critters. Describe la evidencia disponible en el repositorio y señala lo que el equipo debe completar o verificar antes de entregar. La URL del repositorio y el historial local no demuestran por sí solos que todos los docentes tengan acceso ni que cada cambio se haya revisado.

## 11.1 Repositorio GitHub

El repositorio remoto configurado es [JuanciscoPacketTracer/dungeon-critters](https://github.com/JuanciscoPacketTracer/dungeon-critters). Se puede revisar el código, los archivos del proyecto, la documentación y el historial publicado.

**Verificación pendiente para la entrega:** confirmar que el repositorio sea accesible para el docente y compartir la URL de la rama o Pull Request que corresponda a la versión entregada. La configuración de un remoto `origin` no confirma permisos de lectura para una persona concreta.

## 11.2 README del proyecto

El `README.md` del repositorio ya reúne la descripción del proyecto, participantes y docente, tecnologías y versiones, requisitos, ejecución, controles, configuración segura de la nube, pruebas, verificación del ranking, limitaciones, créditos y el estado de los puntos 11.1–11.7. Quedan como verificaciones previas a la entrega el acceso del docente, la ampliación efectiva del `.gitignore`, la revisión completa de licencias de recursos y el registro de cambios del build final.

### Descripción y participantes

Dungeon Critters es un juego RPG desarrollado con RPG Maker XP y PSDK, con sistemas de criaturas, exploración y combate. El repositorio también contiene una Dex web estática y una API Ruby para funciones de cuenta, guardado en la nube y clasificación casual.

| Participante | Responsabilidad |
| --- | --- |
| Juan Francisco Hernandez Camacho | Integrante del equipo; responsabilidad específica por confirmar |
| Omar Alexander Campos Gamez | Integrante del equipo; responsabilidad específica por confirmar |
| Sebastin Sanchez Obeso | Integrante del equipo; responsabilidad específica por confirmar |

**Docente:** Jorge Sandoval Leal.

### Tecnologías y requisitos previos

| Área | Tecnología o versión documentada |
| --- | --- |
| Juego | RPG Maker XP, RGSS (`RGSS104E.dll`) y PSDK 3.0.6 |
| Herramientas del proyecto | Pokémon Studio 2.12.0 (`project.studio`) |
| Ruby para servidor y pruebas | Ruby 3.4.4 (`.ruby-version`) |
| Dependencias | Bundler 4.0.20 y las versiones fijadas en `Gemfile.lock` |
| API | Ruby, Roda y Puma; PostgreSQL/Supabase en el despliegue documentado |
| Dex | HTML, CSS y JavaScript; GitHub Pages |

Para desarrollar en Windows se necesita Git, PSDK 3.0.6 para ejecutar el proyecto desde sus scripts, y Ruby 3.4.4 con Bundler 4.0.20 para las pruebas Ruby. El runtime Ruby utilizado por el juego viene con PSDK. PostgreSQL local solo es necesario para la prueba de integración que lo solicita. La versión de PSDK está documentada en los archivos de entrega; no equivale a certificar la compatibilidad del paquete en todos los equipos.

### Descargar, configurar y ejecutar

En PowerShell:

```powershell
git clone https://github.com/JuanciscoPacketTracer/dungeon-critters.git
Set-Location dungeon-critters
bundle install
```

Instala PSDK 3.0.6 y cambia `PSDK_BINARY_PATH` en `psdk.bat` para que apunte al directorio `psdk-binaries` de tu equipo. El archivo incluido contiene una ruta local específica. Después, ejecuta el juego desde el directorio raíz:

```powershell
.\psdk.bat
```

Este script utiliza el Ruby de PSDK para iniciar `Game.rb`. La compilación Windows descrita en la documentación es experimental y no debe presentarse como una distribución final validada.

### Controles

Los controles pueden reasignarse desde las opciones del juego. El mapeo inicial de teclado documentado en el código es:

| Acción | Teclas predeterminadas |
| --- | --- |
| Movimiento y navegación | Flechas, WASD o teclado numérico 8/2/4/6 |
| A: confirmar / acción | C, Espacio, Enter o Enter del teclado numérico |
| B: cancelar / volver | X, Retroceso, Escape o Shift izquierdo |
| X | V, tecla Menú o teclado numérico 3 |
| Y | B, teclado numérico 1 o Shift derecho |

El juego también reconoce mandos; la asignación depende del dispositivo y se puede revisar en las opciones de controles.

### Configurar la nube sin exponer secretos

La nube es opcional: jugar y guardar localmente no depende de la conexión. El cliente necesita estas variables de configuración:

- `DUNGEON_CRITTERS_API_URL`
- `DUNGEON_CRITTERS_CA_FILE`
- `DUNGEON_CRITTERS_COMPATIBILITY_ID`

El servidor requiere configuración adicional para PostgreSQL, correo, versiones compatibles de juego/PSDK y el ID de compatibilidad. Consulta [`server/README.md`](../server/README.md) para el detalle de variables y despliegue.

No se deben guardar en Git contraseñas, tokens, claves privadas, archivos `.env`, credenciales de base de datos, sesiones ni partidas de prueba. Configura los secretos en el gestor de variables del entorno de despliegue. El cliente no debe conectarse directamente a Supabase. La restauración remota tiene restricciones especiales porque los archivos de partida usan `Marshal`; respeta la configuración desactivada por defecto y los límites de staging descritos en el manual del servidor.

### Pruebas y verificación del ranking

Desde la raíz del repositorio, instala dependencias y ejecuta la suite headless:

```powershell
bundle install
bundle exec ruby test/run.rb
```

La suite reúne los archivos `*_test.rb`; no inicia la ventana del juego ni utiliza partidas locales. Las pruebas PostgreSQL son opcionales: requieren una base local dedicada y `TEST_DATABASE_URL`. El procedimiento se describe en [`persistencia-nube-entregable.md`](persistencia-nube-entregable.md). No apuntes esas pruebas a una base de producción.

Para verificar el ranking integrado, configura la API indicada en `server/README.md`, inicia el juego con conexión y abre la pantalla de clasificación. La API ofrece `GET /v1/leaderboard?limit=10`. La pantalla del juego debe probarse visualmente además de ejecutar pruebas automáticas. El ranking es casual: las métricas las declara el cliente y el servidor no puede demostrar que reflejen progreso legítimo.

### Limitaciones y créditos

- El ranking no es competitivo ni autoritativo; las métricas del progreso proceden del cliente.
- El formato de partida usa `Marshal`. Cargar un archivo manipulado puede ejecutar código Ruby; HTTPS y el hash de integridad no eliminan ese riesgo.
- La nube depende de configuración y servicios externos; la partida local sigue disponible sin conexión.
- La documentación de persistencia registra pruebas headless y de staging, pero también indica verificaciones gráficas y operativas pendientes.
- El crédito externo localizado para la animación de curación está en [`credits/zv_healing_animation.md`](../credits/zv_healing_animation.md): atribuye el plugin a zhec y los gráficos y audio al Gen 9 Move Animation Project. Falta revisar que el inventario de créditos y licencias cubra todos los recursos antes de distribuir el juego.

## 11.3 Commits descriptivos

El historial local contiene mensajes que describen el cambio, por ejemplo `Document cloud requirements and identify compiled builds` y `Habilidades multiples y efectos de terreno por mapa`. Para la entrega, cada integrante debe publicar sus commits en la rama entregada y usar mensajes breves que indiquen acción y alcance. Verificarlo en la rama compartida, no solo en el historial local de una persona.

## 11.4 Ramas y flujo colaborativo

El repositorio tiene ramas de trabajo asociadas a funcionalidades e incidencias. Flujo recomendado para el equipo:

1. Crear una rama para una tarea o issue.
2. Hacer cambios y commits acotados, sin incluir partidas ni secretos.
3. Abrir un Pull Request hacia `main` y relacionarlo con el issue.
4. Revisar el diff, ejecutar las pruebas pertinentes y resolver observaciones.
5. Fusionar el Pull Request cuando esté aprobado; etiquetar o identificar la revisión final de entrega.

La existencia de ramas evidencia trabajo paralelo, pero no demuestra que todos los cambios históricos hayan seguido este proceso. Completar con los nombres de revisores y la política real del equipo: [añadir responsables y regla de aprobación].

## 11.5 Seguimiento de tareas e incidencias

El repositorio define GitHub Issues como fuente de seguimiento de requisitos, tareas, dependencias e incidencias. Los tickets se consultan en [GitHub Issues](https://github.com/JuanciscoPacketTracer/dungeon-critters/issues). Para la entrega, enlazar los issues relevantes desde el Pull Request y dejar claro cuáles se completaron, cuáles quedan abiertos y por qué.

## 11.6 Archivo `.gitignore`

El repositorio contiene `.gitignore`, pero su configuración actual no es suficiente para una entrega segura: excluye `audio/` y `lib/`, con una excepción para `server/lib/`; no excluye partidas locales, logs, secretos ni artefactos de compilación.

Antes de la entrega hay que revisar las reglas adecuadas al proyecto, como partidas de `Saves/`, `Error.log` y otros logs locales, `.env` y variantes con secretos, archivos de certificados/llaves privados y salidas generadas de compilación. No ignorar recursos fuente que el juego necesita para construir o ejecutarse.

Hay partidas y logs que ya aparecen versionados en el repositorio. Añadir reglas al `.gitignore` solo evita incorporar ciertos archivos nuevos; no los quita del índice ni del historial. Su retirada o cualquier reescritura histórica requiere una decisión explícita del equipo y revisión de seguridad.

## 11.7 Registro de cambios de la entrega

No se encontró un registro de cambios de entrega completo. Antes de publicar la versión final, completar una entrada con cambios incluidos, pruebas ejecutadas y responsable. No incluir cambios que no estén en el build entregado ni declarar como verificada una prueba que no se ejecutó.

| Versión o fecha | Cambios incluidos | Pruebas / verificación | Responsable |
| --- | --- | --- | --- |
| [Completar] | [Funciones y correcciones incluidas] | [Comandos ejecutados y resultado] | [Nombre] |
