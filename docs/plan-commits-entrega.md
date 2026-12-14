# Plan de commits de entrega

**Estado del repositorio al preparar este plan:** el servidor de nube/ranking ya
está en commits anteriores (`46aaa62`, `c62ff2f`). Los cambios restantes se
separan en tres commits funcionales.

Orden recomendado:

1. funciones de nube;
2. arte y rework de Critter Cells;
3. otros cambios (libro, mapas, datos y herramientas).

No usar `git add -A` sin revisar: hay saves locales, `Error.log` y `.gameopts`
que no deben entrar.

---

## 1. Commit: funciones de la nube

Incluye autenticación, cuenta, nube, ranking, party, textos online, lanzador y
documentación de esos flujos.

```powershell
git add -- `
  "scripts/00001 Online/00000 AuthClient.rb" `
  "scripts/00001 Online/00000 0 ProtectedSessionStore.rb" `
  "scripts/00001 Online/00001 AuthScene.rb" `
  "scripts/00001 Online/00002 CloudSaveClient.rb" `
  "scripts/00001 Online/00003 CloudSaveScene.rb" `
  "scripts/00001 LocalSave/00000 ConfirmedLocalSave.rb" `
  "scripts/00000 Plugins/00013 Ranking/00000 LeaderboardScreen.rb" `
  "scripts/00000 Plugins/00000 OnlineText" `
  "Data/Text/Dialogs/190000.*" `
  "resources/Data/Text/Dialogs/190000.csv" `
  "psdk-online.bat" `
  "tools/verify_online_config.rb" `
  "test/online/auth_client_test.rb" `
  "test/online/auth_scene_test.rb" `
  "test/online/cloud_save_client_test.rb" `
  "test/online/game_auth_runtime_test.rb" `
  "test/online/leaderboard_menu_test.rb" `
  "test/online/leaderboard_screen_test.rb" `
  "test/online/online_title_menu_test.rb" `
  "test/online/online_localization_test.rb" `
  "test/online/online_launcher_test.rb" `
  "test/online/save_provenance_test.rb" `
  "test/online/dpapi_cross_user_proof.rb" `
  "test/online/dpapi_store_proof.rb" `
  "test/server_auth_test.rb" `
  "test/server_recovery_test.rb" `
  "test/server_client_address_test.rb" `
  "test/support/online_ui_stub.rb" `
  "test/support/save_provenance_scenario.rb" `
  "test/test_helper.rb" `
  "docs/nube-en-juego.md" `
  "docs/online-use-cases.md" `
  "docs/plan-arranque-y-slots-unificados.md" `
  "docs/plan-ranking-party-y-orden.md"
```

Revisa:

```powershell
git diff --cached --stat
```

Commit:

```powershell
git commit -m "Add in-game online account, cloud saves and ranking"
```

---

## 2. Commit: arte y rework de Critter Cells

Incluye iconos, hojas de animación, bolas artesanales, textos de renombrado,
materiales, recetas y herramientas de generación.

```powershell
git add -- `
  "Data/configs/critter_cells.json" `
  "Data/Text/Dialogs/190002.*" `
  "Data/Text/Dialogs/9001.*" `
  "Data/Text/Dialogs/1000*" `
  "Data/Text/Dialogs/3.*" `
  "Data/Text/Dialogs/13.*" `
  "Data/Text/Dialogs/15.*" `
  "Data/Text/Dialogs/21.*" `
  "graphics/icons/cell_*" `
  "graphics/icons/res_*" `
  "graphics/icons/menu_critters.png" `
  "graphics/ball" `
  "graphics/characters/*pokeball*" `
  "graphics/interface/ball_*" `
  "graphics/interface/battle/ball_*" `
  "graphics/interface/hall_of_fame/ball.png" `
  "graphics/particles/fx_pokeball.png" `
  "graphics/pictures/pocket-balls.png" `
  "graphics/pictures/welcome-ball*" `
  "graphics/transitions/pokeball*" `
  "scripts/00001 Online/00008 CritterCells.rb" `
  "test/online/critter_cells_test.rb" `
  "tools/generate_critter_cells.py" `
  "tools/artisanize_balls.py" `
  "tools/rename_critter_cells.py" `
  "tools/.renamed_text_files" `
  "tools/rebuild_text_dats.rb" `
  "docs/critter-cell*" `
  "docs/critter-cells-system.md" `
  "docs/critter-resource-icons.png" `
  "docs/critter-cell-frames.png" `
  "docs/ball-artisan*" `
  "docs/icons-sample.png"
```

Revisa y confirma:

```powershell
git diff --cached --stat
git commit -m "Rework Critter Cells items and artisan ball artwork"
```

---

## 3. Commit: otros cambios

Después de los dos commits anteriores, `Data`, `graphics`, `Fonts`, `docs`,
`scripts`, `test` y `tools` ya no contienen cambios cloud/Critter pendientes;
este pathspec recoge el resto sin incluir `Saves/`, `Error.log` ni `.gameopts`.

```powershell
git add -- Data graphics Fonts docs scripts test tools README.md ROADMAP-NUBE-RANKING.md
```

Revisa especialmente:

```powershell
git diff --cached --stat
git diff --cached --name-only
```

Si no quieres incluir algún archivo generado, desestaciónalo:

```powershell
git restore --staged "ruta/al/archivo"
```

Commit:

```powershell
git commit -m "Apply book UI, gameplay and data updates"
```

---

## Archivos que no deben commitearse

- `.gameopts`
- `Error.log`
- `Saves/`
- Archivos temporales de `Data/Tiled/.jobs/` si no son intencionales
- Cualquier archivo de credenciales o configuración local

## Verificación final

```powershell
git status --short
git log --oneline -5
```

Después de los tres commits, `git status` no debería mostrar cambios de código
salvo los archivos excluidos deliberadamente.
