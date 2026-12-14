@@ECHO OFF
CHCP 65001
setlocal EnableExtensions
set "PSDK_BINARY_PATH=C:\Users\JUAN2\AppData\Local\Programs\pokemon-studio\resources\psdk-binaries\"

rem El lanzamiento normal deja las funciones online de staging disponibles.
rem Para forzar el modo local, define DUNGEON_CRITTERS_OFFLINE=1 antes de
rem invocar este archivo (tools/verify_online_config.rb sigue siendo opcional).
if /I "%DUNGEON_CRITTERS_OFFLINE%"=="1" goto launch

set "DUNGEON_CRITTERS_CA_FILE=%PSDK_BINARY_PATH%lib\cert.pem"
if exist "%DUNGEON_CRITTERS_CA_FILE%" (
  set "DUNGEON_CRITTERS_API_URL=https://dungeon-critters-staging.onrender.com"
  set "DUNGEON_CRITTERS_COMPATIBILITY_ID=source-23a04f2ae3ec4a18398d0e4ab4a9dcd26bd3f186"
  rem La carga desde la nube solo se habilita para esta URL exacta de staging.
  set "DUNGEON_CRITTERS_STAGING_RESTORE=true"
) else (
  echo [online] Falta "%DUNGEON_CRITTERS_CA_FILE%"; se iniciara en modo local.
)

:launch
"%PSDK_BINARY_PATH%ruby.exe" --disable=gems,rubyopt,did_you_mean Game.rb %*
