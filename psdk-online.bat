@@ECHO OFF
setlocal EnableExtensions
CHCP 65001 >NUL
set "PROJECT_ROOT=%~dp0"
if "%PROJECT_ROOT:~-1%"=="\" set "PROJECT_ROOT=%PROJECT_ROOT:~0,-1%"

rem Inicia el juego con cuentas, partidas en la nube y ranking habilitados.
rem Solo usa staging: la URL, el certificado publico y el identificador de
rem compatibilidad no son secretos. No guarda tokens ni credenciales.

rem La ruta de PSDK se toma de psdk.bat para no duplicar la configuracion local.
set "PSDK_BINARY_PATH="
for /f "usebackq tokens=2 delims==" %%I in (`findstr /b /c:"set PSDK_BINARY_PATH=" "%PROJECT_ROOT%\psdk.bat"`) do set "PSDK_BINARY_PATH=%%I"
if not defined PSDK_BINARY_PATH (
  echo [online] No se pudo leer PSDK_BINARY_PATH desde psdk.bat. Revisa ese archivo.
  exit /b 1
)
if not exist "%PSDK_BINARY_PATH%ruby.exe" (
  echo [online] No existe el runtime de PSDK en "%PSDK_BINARY_PATH%".
  exit /b 1
)
set "ONLINE_CA_FILE=%PSDK_BINARY_PATH%lib\cert.pem"
if not exist "%ONLINE_CA_FILE%" (
  echo [online] Falta el bundle de certificados de PSDK: "%ONLINE_CA_FILE%".
  exit /b 1
)

set "DUNGEON_CRITTERS_API_URL=https://dungeon-critters-staging.onrender.com"
set "DUNGEON_CRITTERS_CA_FILE=%ONLINE_CA_FILE%"
set "DUNGEON_CRITTERS_COMPATIBILITY_ID=source-23a04f2ae3ec4a18398d0e4ab4a9dcd26bd3f186"
rem La carga desde la nube solo se habilita para esta URL exacta de staging.
set "DUNGEON_CRITTERS_STAGING_RESTORE=true"

rem --check: verifica la configuracion y el contrato publico sin autenticarse.
rem Admite un segundo argumento --no-network para validar solo la configuracion.
if /I "%~1"=="--check" (
  "%PSDK_BINARY_PATH%ruby.exe" --disable-gems,rubyopt,did_you_mean "%PROJECT_ROOT%\tools\verify_online_config.rb" %2
  exit /b %ERRORLEVEL%
)

pushd "%PROJECT_ROOT%" >NUL || exit /b 1
call "%PROJECT_ROOT%\psdk.bat" %*
set "EXIT_CODE=%ERRORLEVEL%"
popd
exit /b %EXIT_CODE%
