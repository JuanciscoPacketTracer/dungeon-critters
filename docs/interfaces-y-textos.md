# Interfaces y textos

## Menú de pausa

PSDK registra acciones mediante `GamePlay::Menu.register_button`; la condición
decide si cada opción está disponible. El proyecto extiende el menú en
`scripts/00001 Online/00004 PauseMenu.rb`, sin modificar el motor instalado:
restaura los accesos a misiones y fabricación, coloca esas acciones antes de
las online y mantiene salir al final. Los textos y las filas de iconos se
identifican por acción, no por posición visible. Si se agrega otra acción,
hay que registrar su condición y definir su texto e icono.

Los botones están separados 24 píxeles y el menú desplaza la lista para
mantener visible la selección. Los botones fuera de la ventana se ocultan y
no reciben interacción de ratón. El tamaño lógico y la animación siguen
siendo los de PSDK.

Si hay misiones activas, la tarjeta lateral muestra la última misión principal
activa o, si no hay ninguna principal, la última misión activa. Presenta el
primer objetivo pendiente y se oculta junto al menú durante el guardado.

## Resumen de Critter

La pestaña de concursos se sustituye por una lista de las habilidades
distintas registradas para la especie. Arriba y abajo cambian la descripción;
izquierda y derecha cambian de pestaña. Movimientos sigue disponible; las
pestañas de concursos y cintas no se muestran. La pestaña de estadísticas no muestra la
habilidad individual; las habilidades se consultan en su propia pestaña.
Esta lista no activa varias habilidades en
combate: el motor instalado utiliza una sola habilidad activa.

`graphics/interface/menu_icons.png` usa dos columnas de 23×22 píxeles:
izquierda sin seleccionar y derecha seleccionada. Cada fila mide 46×22.
El tema de libro usa `graphics/interface/menu_icons_book.png` (46×264, doce
filas), que conserva las nueve filas originales y añade ranking, nube y perfil.
El orden de filas es:

1. Pokédex
2. Equipo
3. Mochila
4. Tarjeta de entrenador
5. Opciones
6. Guardar
7. Salir
8. Misiones
9. Fabricación
10. Ranking
11. Partidas en nube
12. Perfil público

La imagen actual contiene las doce filas (46×264) con iconos propios para
ranking, nube y perfil. Las dos variantes de mochila usan la misma fila.

## Pantallas online

Las pantallas de cuenta, perfil e historial usan `UI::Window` y el fondo de
`UI::GenericBase`; el hub de título y el ranking siguen la misma estética
general. Desde el 12-DIC-2026 estas pantallas y el menú de pausa usan el tema
"libro antiguo" descrito en [`interfaces-libro.md`](interfaces-libro.md):
fondo `book/open_book` en pixel art 320×240, ventana `book_page` (builder
`[8, 8, 8, 8, 8, 8]`), tipografías pixel OFL Jacquard 24/12 y Pixelify Sans,
separadores, cintas y sellos generados por
`tools/generate_book_ui_assets.py`. Las pantallas de mochila, opciones, tarjeta
de entrenador, equipo y resumen también reciben el tema mediante
`scripts/00001 Online/00005 BookScreens.rb` y los recursos recoloreados por
`tools/bookify_ui_assets.py` + `scripts/00001 Online/00006 BookAssets.rb`. El
menú de pausa usa `graphics/interface/menu_icons_book.png` (12 filas) en lugar
de `menu_icons.png` y una nota de pergamino dinámica por botón. Los textos
nuevos del tema son `menu_book_title`, `menu_book_contents`, `menu_book_hint` y
`title_credits` (Créditos del título, antes fijo en el código de PSDK). El
catálogo `190000.csv` tiene 165 claves por idioma. Las Critter Cells usan
`190002.csv` (nombres/descripciones EN/ES) y amplían `9001.csv` para los
plurales de tienda; el resumen añade las filas 170/171 de `9000.csv`.

El ranking usa tarjetas, paginación y controles independientes de
las entradas de texto. Cuenta y alias usan `Input.get_text` y Enter para
evitar que las letras usadas como controles del juego impidan escribir.
En Cuenta, F3 abre el reenvío del correo de verificación: pide correo y
contraseña, Enter lo solicita y F3 regresa al inicio de sesión. El reenvío no
inicia sesión; un nuevo enlace invalida los anteriores. La interfaz muestra
errores de credenciales, espera y conexión sin asumir que el correo llegó.
Una sesión con correo sin verificar solo permite gestionar la sesión y el
reenvío: F4 ofrece cerrar sesión y F2 permite volver a iniciar sesión tras
verificar el correo. Las funciones de perfil y nube requieren verificación.
El cliente admite la respuesta anterior sin `email_verified` porque ese
servidor solo emitía sesiones para cuentas verificadas y emite una advertencia.
El flujo aún requiere comprobación gráfica y de entrega real.
Si reanudar una sesión protegida o renovar una sesión activa falla por una
causa transitoria, se reintenta en segundo plano mientras se actualiza el
juego; después de los primeros intentos, se espera 30 segundos entre intentos.
Una sesión inválida exige iniciar sesión de nuevo; cerrar sesión cancela los
reintentos programados. Las subidas pendientes también reintentan fallos
transitorios cada 30 segundos; los errores permanentes y conflictos requieren
atención. Las entradas agotadas por versiones anteriores requieren reintento
manual. La reconexión integral sigue pendiente de validación gráfica.

En una ranura con conflicto, A abre la comparación y B vuelve al historial.
Se muestran la rama local y la cabeza remota consultada, con fecha, padre,
score declarado no verificado y versiones; los identificadores se abrevían.
A confirma el uso de la rama local. Si la cabeza cambia después de la
consulta, el servidor conserva otra rama de conflicto en vez de avanzar
silenciosamente. Los conflictos anteriores sin identificador remoto muestran
los metadatos locales disponibles y fecha desconocida. La comparación no
descarga ni restaura los bytes remotos.

En el menú de pausa, Partidas en nube permanece visible incluso sin sesión.
En ese caso muestra el estado local de la ranura y el motivo por el que no
está disponible el historial, sin consultar la nube; para actualizar la
sesión en segundo plano hay que volver al mapa. Una cuenta sin verificar
sigue sin acceder a las versiones remotas.

Desde el hub del título, Shift+izquierda/derecha selecciona la ranura del
historial. Con restauración habilitada, elegir una versión muestra una
confirmación separada que advierte de la sustitución, la copia de seguridad
y el riesgo de ejecutar código al cargar `Marshal`. El reemplazo no se ofrece
desde el menú de pausa: allí el estado indica que la carga solo está disponible
desde el hub del título. Si la restauración está desactivada por la
configuración de arranque, el mensaje del hub pide iniciar con
`psdk-online.bat`; el aviso histórico sobre #43 ya no se muestra en esos casos.
Tras recuperar, se vuelve al título y se elige Jugar; no es necesario
reiniciar. Este flujo se probó en la copia aislada de staging.

Los textos propios están en `resources/Data/Text/Dialogs/190000.csv`, con
columnas `en,es`. La copia de ejecución está en
`Data/Text/Dialogs/190000.csv`. Cada fila después de la cabecera corresponde,
empezando en cero, a la clave en la misma posición de `Text::KEYS` en
`scripts/00000 Plugins/00000 OnlineText/00000 OnlineText.rb`. Para añadir
texto, agregar la clave y la fila al final, mantener iguales los marcadores
`%{nombre}` en ambos idiomas y actualizar ambas copias. `\nl` representa un
salto de línea.

PSDK carga primero `Data/Text/Dialogs/190000.<idioma>.dat` y solo consulta el
CSV si no existe el compilado. La compilación de PSDK (`Studio::Text.compile`)
genera los `.dat` a partir de los CSV de `Data`; la distribución empaqueta
esos `.dat`. Regenerarlos después de cambiar el catálogo y ejecutar:

```powershell
bundle exec ruby test\online\online_localization_test.rb
```

La prueba comprueba copias, orden, traducciones, marcadores y compilados.
Los detalles técnicos de excepciones o respuestas externas que acompañan a
mensajes traducidos pueden permanecer en su idioma original.
