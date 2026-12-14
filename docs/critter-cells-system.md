# Critter Cells: captura, crafting y progresión

Sistema añadido como **plugin/monkey patch de proyecto** sin editar
`Data/Studio/psdk.dat`. Fuente de datos:
[`Data/configs/critter_cells.json`](../Data/configs/critter_cells.json).
Implementación: [`scripts/00001 Online/00008 CritterCells.rb`](../scripts/00001%20Online/00008%20CritterCells.rb).

## Arte detallado

Los iconos se redibujaron a **32×32** con textura de material (vetas, placas,
musgo, olas, raíces, grietas, estrellas...), banda cosida y cierre central. Las
hojas de animación siguen en **64×2048** con el layout de frames de PSDK y una
sola familia de color por celda. Vistas:

- [Iconos de las 9 celdas](critter-cell-icons.png)
- [Iconos de los 23 materiales](critter-resource-icons.png)
- [Frames de animación](critter-cell-frames.png)

## Items

El plugin añade al runtime:

- **23 materiales**: palo, mena de cobre, carbón, mena de hierro, lingote de
  cobre, musgo, espora fúngica, madera, piedra de río, esencia de agua, esencia
  espiritual, cristal embrujado, lingote de hierro, fibra de raíz antigua, savia
  luminosa, fragmento de cristal, fragmento de meteorito, cuarzo, cristal
  luminoso, núcleo de magma, azufre, cristal del inframundo y lingote de oro.
- **9 Critter Cells** con la misma silueta compartida y **una sola familia de
  color** (sin mitad roja/blanca): Rough, Copper, Iron, Moss, River, Spirit,
  Root, Starfall y Nether.

Los IDs de item se asignan desde 1151 y también se añadieron filas al catálogo
`9001.csv` para que la tienda y los mensajes con plural funcionen. Los nombres y
descripciones viven en **`Data/Text/Dialogs/190002.csv`** (EN/ES) y se cargan
con `ext_text`.

## Arte

Generado por [`tools/generate_critter_cells.py`](../tools/generate_critter_cells.py):

- Iconos de 32×32 en `graphics/icons/` (`cell_*`, `res_*`).
- Hojas de animación de 64×2048 en `graphics/ball/critter_cell_*.png`,
  partiendo de la silueta de `ball_1` y recoloreando **todo el cuerpo** a una
  única rampa de color con textura de material.
- Icono del menú de pausa `graphics/icons/menu_critters.png` (cara de Critter).

Los items de bola antiguos mantienen compatibilidad, pero su icono y hoja de
animación se redirigen a la celda más cercana mediante un `prepend` a
`Studio::BallItem`, así que tampoco muestran el diseño plástico de dos colores.

## Crafting

El plugin inyecta una categoría **Critter Cells** y sus recetas en
`CraftSystem::Recipes` en tiempo de ejecución; no modifica
`Data/configs/crafting_config.json` ni su `.rxdata`.

| Celda | Ingredientes (propuesta) | Multiplicador |
| --- | --- | --- |
| Rough | 2 Palo, 3 Guijarro | ×1.0 |
| Copper | 3 Mena de cobre, 2 Guijarro, 1 Carbón | ×1.25 |
| Iron | 3 Mena de hierro, 2 Carbón, 1 Lingote de cobre | ×1.5 |
| Moss | 2 Musgo, 1 Espora fúngica, 1 Madera, 1 Lingote de cobre | ×1.2 (×1.8 Grass/Fungi/Bug) |
| River | 2 Piedra de río, 2 Esencia de agua, 1 Lingote de cobre | ×1.2 (×1.8 Water/Amphibian; ×2.0 aquatic) |
| Spirit | 2 Esencia espiritual, 1 Cristal embrujado, 1 Lingote de hierro | ×1.2 (×1.9 Spirit; ×1.5 haunted) |
| Root | 2 Fibra de raíz, 1 Savia luminosa, 1 Fragmento de cristal, 1 Lingote de hierro | ×1.25 (×1.8 Grass/Fairy/Hearth) |
| Starfall | 2 Meteorito, 2 Cuarzo, 1 Cristal luminoso, 1 Lingote de hierro | ×1.3 (×1.9 Cosmic/Crystal/Light) |
| Nether | 2 Núcleo de magma, 2 Azufre, 1 Cristal del inframundo, 1 Lingote de oro | ×1.4 (×2.0 Demon/Dragon/Magma) |

También hay recetas auxiliares: 1 Raíz de madera → 2 Palos, menas + carbón →
lingotes de cobre/hierro, y lingotes de cobre + azufre → lingote de oro.

Las recetas se desbloquean al tener el material principal (condición `:item`) o
son manuales para las recetas iniciales. El multiplicador general se guarda en
`BallItem#catch_rate`; los bonus condicionales se registran en
`Battle::Logic::CatchHandler.add_ball_rate_calculation`, sin apilar: se usa solo
el mayor.

## Captura

- Multiplicador general aplicado por la fórmula de captura de PSDK.
- Tipos: Grass/Fungi/Bug, Water/Amphibian, Spirit (`ghost`), Grass/Fairy/Hearth,
  Cosmic/Crystal/Light y Demon/Dragon/Magma.
- River también detecta pesca/surf; Spirit usa cueva nocturna como aproximación
  a “zona embrujada”.
- No hay capturas garantizadas: los multiplicadores solo modifican la
  probabilidad.

## Límites y pendientes

- **No hay fuentes de obtención** para los nuevos materiales: el operador debe
  colocarlos en mapas, minería, tiendas o eventos. Actualmente solo están las
  recetas (y palos/lingotes auxiliares).
- Las recetas viven en un parche de runtime; Studio no las verá ni las guardará.
  Si se quiere editar desde Studio, hay que pasar el JSON a
  `crafting_config.json`/`.rxdata`.
- Los nombres de tipo usan los `db_symbol` del proyecto; si algún tipo cambia de
  símbolo, hay que ajustar `critter_cells.json`.
- Los iconos y hojas de animación son pixel art generado; no se ha hecho una
  revisión visual fina frame a frame.
- **Verificación**: pruebas de catálogo/arte/catálogos en
  `test/online/critter_cells_test.rb`; arranque del juego con
  `DUNGEON_CRITTERS_DEBUG=1` escribió
  `tools/.critter_cells_status` = `installed ... items=976 recipes=17`,
  confirmando la inyección. No se ha jugado una captura real con cada celda.
