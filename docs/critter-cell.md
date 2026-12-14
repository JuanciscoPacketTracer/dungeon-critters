# Critter Cell (antes Poké Ball)

Cambio de terminología y arte para que las bolas de captura dejen de parecer
plástico de Pokédex y sean **celdas artesanales de Critter**, hechas a mano con
lino, tela teñida, costuras y remaches de latón.

## Terminología visible

- Se reemplazaron todas las apariciones visibles de `Poké Ball`, `Pokéball`,
  `Poke Ball`, `Pokeball` (singular, plural, mayúsculas y minúsculas) por
  **Critter Cell / Critter Cells** en los 18 catálogos de
  `Data/Text/Dialogs/` que las contenían.
- También se regeneraron los `.dat` compilados de esos catálogos (solo los
  idiomas que ya tenían compilado) y la copia espejo de `resources/`.
- **No se cambiaron identificadores internos**: `db_symbol`, nombres de archivo
  (`ball_1.png`, `ball_normal.png`), variables de código, iconos ni datos de
  guardado. Las partidas y los scripts siguen funcionando.
- Resultado verificable: no quedan cadenas `Poké Ball`/`Pokéball` en los CSV,
  `.dat` ni en los scripts propios del proyecto. Las únicas apariciones que
  quedan están en los scripts internos de PSDK (`scripts/psdk_scripts`), que no
  son catálogos del proyecto.

Herramientas:

- [`tools/rename_critter_cells.py`](../tools/rename_critter_cells.py): reescribe
  los CSV y guarda la lista de archivos cambiados.
- [`tools/rebuild_text_dats.rb`](../tools/rebuild_text_dats.rb): recompila los
  `.dat` afectados con el mismo formato de PSDK (array Marshal + `\nl` → salto
  real).

## Arte artesanal

> La segunda iteración del sistema monocolor, los iconos de 32×32, las hojas de
> animación `critter_cell_*` y las recetas están en
> [`critter-cells-system.md`](critter-cells-system.md).

[`tools/artisanize_balls.py`](../tools/artisanize_balls.py) procesó **96 PNG**
con el mismo tamaño, frames y alpha que los originales:

- `graphics/ball/**` (hojas de animación `ball_1..28`, `battle_balls`,
  `ball_burst`, efectos y variantes).
- `graphics/interface/ball*.png`, `graphics/interface/battle/ball_{dead,normal,
  null,sick}.png`, `hall_of_fame/ball.png`.
- `graphics/characters/fx-pokeball.png`, `pokeballs on left/right.png`,
  `graphics/particles/fx_pokeball.png`, `graphics/pictures/*ball*.png`,
  `graphics/transitions/pokeball_*.png`.

Transformación aplicada por píxel: la mitad roja pasa a tela teñida, la blanca a
lino, los grises a arpillera/madera y los colores de variantes (azul, amarillo,
verde, morado) a tintes desaturados. Se añaden costuras discontinuas en el
borde, cruces de hilo, parches y un remache de latón en los frames completos de
64×64. Las siluetas y animaciones no cambian: la celda sigue rodando, abriéndose
y cerrándose igual que antes.

Vistas de muestra:

- [Frames de animación artisanales](ball-artisan-frames.png)
- [Frames de batalla](ball-artisan-battle-frames.png)
- [Variantes de celda](ball-artisan-variants.png)
- [Icono de estado](ball-artisan-battle-orb.png)

## Verificación

- `bundle exec ruby test/run.rb`: **299 pruebas, 3418 aserciones, 0 fallos,
  0 errores, 0 omisiones**.
- Búsqueda binaria en `.dat`: 0 apariciones de `Poké Ball`/`Pokéball`.
- Tamaño y alpha conservados; las imágenes se guardaron como PNG RGBA.
- Arranque controlado del juego (20 s, APPDATA aislada): proceso vivo, sin
  entradas nuevas en `Error.log`, sin cambios en el caché de plugins.
- **Sin verificación visual en el juego**: las muestras de esta carpeta salen
  del pipeline de imágenes, no de una partida. Toca confirmar en batalla, caja,
  equipo y tienda que las celdas se leen bien a tamaño real.

## Límites

- La transformación es de paleta/textura, no un redibujado manual frame a frame.
  Si alguna variante (p. ej. Master Ball) pierde identidad de color, se puede
  ajustar su tinte en el script.
- Los scripts internos de PSDK conservan la palabra Poké Ball; si el operador
  quiere cambiarlos también, hay que editar `scripts/psdk_scripts` fuera del
  catálogo del proyecto y volver a probar el motor.
