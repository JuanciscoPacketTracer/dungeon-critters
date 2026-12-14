# Interfaz "libro antiguo" (pixel art)

Tema visual para las interfaces online, el menú de pausa y las pantallas de
mochila, opciones, tarjeta de entrenador, equipo y resumen de criatura: una
página de libro antiguo sobre cuero, con filetes dorados, cinta de marcapáginas
y tipografías pixel. Todo el arte es original y se genera por código en
`tools/generate_book_ui_assets.py`; no se copiaron recursos de otros juegos.

## Aspecto

- Fondo: una página de tomo abierto sobre un escritorio de cuero. Se dibuja a la
  resolución nativa **320×240**, con paleta de 12 colores, tramado y píxeles
  duros: sin antialiasing ni supermuestreo.
- Ventanas: `book_page` es un nueve-parches de **24×24** píxeles (builder
  `[8, 8, 8, 8, 8, 8]`), con marco sepia/oro y centro de pergamino tramado
  semitransparente para que se vea la página.
- **Tipografías:** **Jacquard 24** para títulos cortos, **Jacquard 12** para el
  título largo del diario y **Pixelify Sans** para cuerpo/énfasis. Licencias en
  `Fonts/OFL-Jacquard12.txt`, `Fonts/OFL-Jacquard24.txt` y
  `Fonts/OFL-PixelifySans.txt`.
- El menú de pausa usa la página como fondo, una nota de pergamino para la
  misión activa, pestañas de pergamino por botón y la cinta roja como cursor.
  Los iconos del menú son propios (`menu_icons_book.png`, 12 filas).
- Bag, opciones, tarjeta de entrenador, equipo y resumen conservan su lógica,
  textos localizados y distribución; reciben el fondo de libro, sus paneles
  pixel recoloreados a la paleta del libro, el marco de libro y la barra de
  botones recoloreada. La tarjeta de entrenador usa una tarjeta de pergamino
  pixel propia, recolorea sus textos a tinta y recoloca cabecera, dinero, ID,
  medallas y tiempo para que no pisen el borde.
- Pantalla de título: **Jugar**, **Créditos** y **Account and cloud** usan la
  misma tipografía gótica pixel (Jacquard 24) y el mismo color claro. El texto
  de Créditos estaba fijo en el código de PSDK; ahora se lee del catálogo CSV
  (`title_credits`, EN/ES), igual que el resto de etiquetas.
- Los recursos originales del motor (mochila, opciones, carga/guardado, equipo y
  resumen) **no se sobrescriben**: `tools/bookify_ui_assets.py` genera copias
  recoloreadas en `graphics/interface/book/assets/` y
  `scripts/00001 Online/00006 BookAssets.rb` redirige las cargas de PSDK.
  Los paneles de la descripción/opción de opciones se generan en cuero oscuro
  para que el texto blanco del motor siga siendo legible.
- **Botones de control cosidos en todo el proyecto**: se genera
  `graphics/pokedex/book_buttons.png` (lino, cuero y cera) y se redirige la
  textura `buttons` de la caché `:pokedex`. Sustituye los botones azules/rojos
  de pausa, equipo, resumen, mochila, quest y crafting sin editar PSDK.
- **Transición de pausa**: una cortina negra de 320×240 se desvanece al abrir y
  funde a negro antes de cerrar la escena; se eliminó el flash de
  `Graphics.transition` del motor.
- **Descripción de opciones**: el panel es cuero oscuro y sus textos se cargan
  con los colores claros del libro (nombre en oro, descripción en pergamino).
- **Misiones**: fondo de **cuaderno viejo** con renglones, margen rojo, lomo
  cosido y manchas; los marcos `quest/*` se recolorean a la paleta del libro.
- **Crafting**: fondo de **banco de trabajo** de madera con tapete de cuero y
  remaches; `crafting/*` se recolorea y los botones usan la barra cosida.
- **Iconos del menú**: la fila CRITTERS usa una cara de Critter propia
  (`graphics/icons/menu_critters.png`) en vez del icono de bolsa anterior; el
  icono de celda del resumen usa el icono del item capturado o `cell_rough`.
- **Textos del resumen**: se añadieron las filas 170 (`: ribbons`) y 171
  (`: select`) que faltaban en `9000.csv`/`.dat`, causantes de
  `[Studio::Text] Unable to find text 170/171` al abrir la ficha.
- **Tarjeta de entrenador**: retrato del jugador reescalado y centrado en su
  marco; nombre, ID, medallas y tiempo se colocan en sus placas de pergamino.

Vistas previas (320×240 ampliadas ×2 con vecino más cercano):

- [Hub de cuenta y nube](book-ui-preview.png)
- [Menú de pausa](book-ui-pause-preview.png)
- [Cuenta](book-ui-auth-preview.png)
- [Ranking](book-ui-leaderboard-preview.png)

## Correcciones de la primera versión

- **Cierre con error:** se registraban objetos `UI::SpriteStack` como
  descartables, pero el descarte de PSDK exige `disposed?`, que un SpriteStack
  no implementa (`NoMethodError` en `GamePlay::Base#dispose`). Ahora se
  registran los sprites/textos individuales.
- **Animación rota del fondo:** `UI::GenericBase` desplaza su fondo 16 px en
  bucle; con una página única eso dejaba ver el cuero y hacía temblar el libro.
  `BookUI::Base` anula esa animación y usa arte del tamaño exacto de la
  ventana.
- **Texto claro sobre pergamino:** los textos del tema se crean con ids de color
  de PSDK (30–35) definidos en `install_theme!`, con contorno 0 (sin sombra), de
  modo que el renderizador nativo usa tinta oscura en vez del color por defecto.
- **Resumen de criatura:** conserva la base multi-modo original de PSDK (14
  juegos de teclas) y solo oculta su fondo para poner la página del libro;
  reconstruir esa base desde cero producía un error de tamaños texto/teclas.
- **Título largo de pausa:** usa Jacquard 12 a 16 px; Jacquard 24 a 24 px
  desbordaba el ancho de 320 px y se recortaba en el borde derecho.

## Recursos generados

| Archivo | Uso |
| --- | --- |
| `graphics/interface/book/open_book.png` | Fondo de página (320×240) |
| `graphics/interface/book/screen_frame.png` | Marco de libro (reservado) |
| `graphics/interface/book/divider.png` | Separador de tinta (160×10) |
| `graphics/interface/book/ribbon_cursor.png` | Cinta de selección (10×16) |
| `graphics/interface/book/seal.png` | Sello de lacre (16×16) |
| `graphics/interface/book/quest_note.png` | Nota de misión (168×96) |
| `graphics/interface/book/menu_button.png` | Pestaña de cada botón (116×20) |
| `graphics/interface/book/tcard_panel.png` | Tarjeta de entrenador en pergamino (320×240) |
| `graphics/windowskins/book_page.png` | Ventana nueve-parches (24×24) |
| `graphics/interface/menu_icons_book.png` | Iconos del menú (46×264, 12 filas) |
| `graphics/interface/book/assets/**` | 102 recursos del motor recoloreados (filas 9–11 de iconos incluidas) |
| `graphics/interface/book/notebook_page.png` | Fondo de cuaderno para misiones (320×240) |
| `graphics/interface/book/crafting_bench.png` | Fondo de banco de crafting (320×240) |
| `graphics/interface/book/fade.png` | Cortina de transición de pausa (320×240) |
| `graphics/pokedex/book_buttons.png` | Textura de botones de control cosidos (149×39) |
| `Fonts/PixelifySans.ttf`, `Fonts/Jacquard24-Regular.ttf`, `Fonts/Jacquard12-Regular.ttf` | Tipografías OFL |

Vista de comparación de recursos originales y recoloreados:
[book-assets-preview.png](book-assets-preview.png).

Regenerar:

```powershell
python tools\generate_book_ui_assets.py
```

El script es determinista, usa sólo Pillow y regenera también las cuatro vistas
previas.

## Implementación

`scripts/00001 Online/00000 0 0 BookUI.rb`:

- `install_theme!` registra las tipografías pixel en `Graphics.on_start` y define
  los colores 30–35 con `LiteRGSS::Fonts`, sin tocar `texts_config.json` (los
  builds compilados leen `.rxdata`).
- `base`, `multi_base`, `window`, `add_text`, `decorate`, `prepare_window`,
  `roman`, `tint_scene` y `add_frame` degradan a las llamadas originales de
  PSDK cuando el runtime no está disponible (suite headless).
- `BookWindow` usa el skin `book_page` y el builder `[8, 8, 8, 8, 8, 8]`.
- `PauseBackdrop` sustituye la captura desenfocada y conserva `update_snapshot`.
- `tint_scene` aplica un `Tone` pergamino a los paneles pixel grandes y añade el
  marco; no modifica textos ni datos.

`scripts/00001 Online/00005 BookScreens.rb` engancha ese tema a
`GamePlay::Bag`, `GamePlay::Options`, `GamePlay::TCard`, `GamePlay::Party_Menu`
y `GamePlay::Summary` mediante `prepend`; no se edita el motor de PSDK ni se
duplica texto. El resumen conserva la base multi-modo original de PSDK y solo
sustituye su fondo; así se evita el error de tamaños texto/teclas.

`scripts/00001 Online/00007 BookScreensExtra.rb` añade el fondo de cuaderno a
`GamePlay::QuestUI`, el banco a `GamePlay::CraftSystemUI`, la legibilidad de la
descripción de opciones y la cortina de apertura/cierre de pausa.

`scripts/00001 Online/00006 BookAssets.rb`:
- Redirige `RPG::Cache.interface` a `book/assets/...` solo para los recursos
  incluidos en la lista blanca (carga/guardado, mochila, opciones, resumen,
  equipo, misiones, crafting y la barra `tcard/button_background`). Las sombras,
  las barras de PS y `team/Fond` se dejan intactas.
- Redirige `RPG::Cache.pokedex('buttons')` a `book_buttons`.
- Sustituye el fondo de la pantalla de carga/guardado por la página del libro.

`tools/bookify_ui_assets.py` recolorea 102 recursos con una paleta fija de 15
colores, tramado ordenado y bordes de tinta/oro en los paneles; es determinista
y no toca los originales.

Los escenarios online y el menú de pausa eligen el tema sólo si
`DungeonCritters::Online::BookUI` está definido; en las pruebas headless se
mantiene la ruta anterior. Se añadieron textos traducidos al catálogo
`190000.csv` (título del diario, índice y ayuda de pausa) y se regeneraron los
`.dat`.

## Verificación

- `bundle exec ruby test/run.rb`: **299 pruebas, 3418 aserciones, 0 fallos,
  0 errores, 0 omisiones** (incluye las 5 pruebas del mailer Mailjet).
- `test/online/zz_book_ui_test.rb`: registra las fuentes pixel, comprueba las
  dimensiones de todos los recursos, el skin/builder, la paleta de tinta, la
  cinta, el fondo del menú y la construcción del hub.
- Arranque controlado del juego real (22 s, APPDATA aislada): el proceso siguió
  vivo, `Error.log` no cambió y el caché de plugins/`psdk.dat` quedó idéntico.
  Esto valida la carga, no los recorridos gráficos.

## Límites y riesgos

- **Sigue pendiente la comprobación visual en el juego** de todas las pantallas
  (posiciones, recortes, tintes y legibilidad). Las vistas previas son maquetas.
- El tinte pergamino de las pantallas del motor es una aproximación: los paneles
  conservan su arte original recoloreado a la paleta del libro; no se redibujó
  cada pantalla desde cero.
- La comprobación visual de carga/guardado, mochila, opciones, tarjeta, equipo y
  resumen con los recursos recoloreados está pendiente de las capturas del
  usuario; las dimensiones y la carga se validaron por pruebas y arranque.
- El menú de pausa muestra 7 filas con el nuevo espaciado y se desplaza.
- El tema no se aplica a título, batalla, dex, PC ni otras pantallas.
- Las fuentes y el arte deben viajar con el juego; las licencias OFL se incluyen
  en `Fonts/`.
