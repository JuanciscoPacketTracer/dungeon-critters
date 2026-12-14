# Investigación: protección de tokens con el usuario de Windows

> **Estado:** prueba local ejecutada el 2026-11-12 con Ruby de PSDK; prueba entre perfiles comunicada por el usuario el 2026-12-07. Las afirmaciones marcadas como **NO VERIFICADO** no se probaron.

## Decisión

Para un token de sesión persistente del cliente de cuenta, usar DPAPI de Windows mediante `CryptProtectData` y `CryptUnprotectData`, invocadas con la biblioteca estándar `Fiddle`. La protección se debe solicitar sin `CRYPTPROTECT_LOCAL_MACHINE`; así se usa el contexto del usuario de Windows que ejecuta el juego. Usar `CRYPTPROTECT_UI_FORBIDDEN` para que un fallo no abra una interfaz inesperada.

La implementación debe tratar todo error de lectura o descifrado como un token no recuperable: eliminar o poner en cuarentena el archivo protegido y solicitar autenticación de nuevo. Nunca almacenar el token en la partida, en `Saves/` ni en texto plano.

## Entorno y evidencia ejecutada

Se ejecutó este comando, sin instalar gemas:

```powershell
& 'C:\Users\JUAN2\AppData\Local\Programs\pokemon-studio\resources\psdk-binaries\ruby.exe' 'C:\Users\JUAN2\Documents\Dungeon Critters\tools\windows\dpapi_token_proof.rb'
```

Salida real:

```text
Ruby: ruby 3.0.6p216 (2023-03-30 revision 23a532679b) [i386-mingw32]
Fiddle pointer bytes: 4
protect/write/read/current-user round trip: PASS
missing file: PASS (MissingProtectedToken)
corrupt file: PASS (DpapiError)
incorrect entropy: PASS (DpapiError)
invalid magic header: PASS (InvalidTokenHeader)
invalid version header: PASS (InvalidTokenHeader)
invalid length header: PASS (InvalidTokenHeader)
different Windows user or computer: NOT VERIFIED (not executed)
```

El script generó un token falso y una entropía aleatoria en tiempo de ejecución. No imprimió ni escribió en el repositorio un token real. Creó sus archivos de datos únicamente bajo el directorio temporal de Windows y los eliminó al terminar.

## Opciones evaluadas

| Opción | Dependencias | Resultado observado | Decisión |
| --- | --- | --- | --- |
| Fiddle + DPAPI | Biblioteca estándar de Ruby; `crypt32.dll` y `kernel32.dll` de Windows | `require 'fiddle'` funcionó; `Fiddle::SIZEOF_VOIDP` devolvió `4`; el flujo DPAPI pasó las cuatro comprobaciones ejecutadas. | Elegida |
| `win32api` | Biblioteca o gema adicional, según distribución | `require 'win32api'` falló con `cannot load such file -- win32api`. | Descartada en este Ruby |
| FFI u otra gema nativa | Gema adicional y binarios compatibles | **NO VERIFICADO:** no se instaló ni ejecutó, por lo que no se recomienda para este ticket. | No necesaria |

En esta distribución de Ruby, las llamadas Fiddle a Win32 necesitaron dos medidas observadas en la prueba:

1. Crear las funciones `CryptProtectData`, `CryptUnprotectData` y `LocalFree` con `Fiddle::Function::STDCALL`.
2. Añadir un accesor de compatibilidad para `Fiddle.win32_last_socket_error=`. Sin él, la primera llamada Fiddle falló con `NoMethodError` antes de invocar DPAPI. Usar `STDCALL` sin el accesor también falló igual.

Esto debe comprobarse al inicializar el adaptador de Windows. Si falta esa capacidad, el cliente debe desactivar el inicio de sesión persistente y pedir autenticación; no debe usar una alternativa de texto plano.

## Formato de almacenamiento propuesto

El script de prueba escribió un archivo binario:

| Bytes | Campo |
| --- | --- |
| 0-3 | Magia ASCII `DCTK` |
| 4-7 | Versión `1`, entero sin signo little-endian de 32 bits |
| 8-11 | Longitud del texto cifrado, entero sin signo little-endian de 32 bits |
| 12-fin | Salida opaca de `CryptProtectData` |

La implementación usa `SHA256("Dungeon Critters DPAPI session v1\0" + origen)`,
donde el origen es `https://`, host en minúsculas y puerto explícito. Es estable
entre reinicios y separa servicios; no es un secreto. La protección real depende
de DPAPI y del perfil de Windows. Cada origen tiene un archivo cuyo nombre es el
SHA-256 del origen en `%APPDATA%\Dungeon Critters\sessions`. Solo contiene el
refresh token cifrado, nunca la contraseña ni el access token. La escritura
usa archivo temporal y reemplazo; un archivo inválido se mueve a cuarentena.

Al arrancar se intenta renovar en segundo plano y se guarda el refresh token
rotado antes de instalar la sesión. Al cerrar sesión se elimina el archivo
antes de revocar en el servidor. Si la red falla al arrancar, se conserva el
archivo y se pide iniciar sesión; al reiniciar se puede volver a intentar.
Un fallo de escritura o eliminación se informa y no se presenta como éxito.
La protección persistente se desactiva sin alternativa en texto plano si
Fiddle/DPAPI no está disponible o el Ruby no es Windows de 32 bits.

`test/online/dpapi_store_proof.rb`, ejecutado con el Ruby PSDK de 32 bits,
prueba con tokens sintéticos la protección real, ausencia, versión inválida,
corrupción, entropía de otro origen, cuarentena, inicio de sesión, reinicio,
rotación y cierre de sesión. El otro origen es una prueba de entropía
incorrecta, **no** una prueba con otro usuario Windows.

`test/online/dpapi_cross_user_proof.rb` realiza la prueba entre perfiles con
un token sintético y el mismo origen: el primer perfil comprueba su propia
lectura y genera una prueba; el segundo debe ser un SID distinto, comprobar
su propio cifrado y rechazar y poner en cuarentena la prueba del primero.
El usuario ejecutó la segunda fase en otro perfil del mismo equipo y comunicó:

```text
Different Windows user rejected; quarantine and own-user round trip: PASS
```

La primera fase pasó en el perfil original. Esta evidencia corresponde al
escenario sintético ejecutado, no a una prueba en otro equipo.

## Recuperación ante fallo

| Condición | Resultado ejecutado | Comportamiento de producto |
| --- | --- | --- |
| Archivo ausente | `MissingProtectedToken` | No hay sesión persistente; pedir inicio de sesión. |
| Último byte del texto cifrado alterado | `DpapiError` | Considerar el token no recuperable; eliminar o poner en cuarentena el archivo y pedir inicio de sesión. |
| Entropía incorrecta | `DpapiError` | Tratar como token no recuperable; no reintentar con datos relajados. |
| Magia, versión o longitud inválidas | `InvalidTokenHeader` | Rechazar el archivo antes de llamar a DPAPI. |
| Otro usuario de Windows en el mismo equipo | Rechazo y cuarentena del token sintético; ida y vuelta propia: PASS, comunicado por el usuario. | Tratar el fallo de descifrado como token no recuperable. |
| Otro equipo | **NO VERIFICADO:** no se ejecutó. | Tratar el fallo de descifrado como token no recuperable. |

## Límites

Las pruebas abarcan ida y vuelta local y rechazo del token sintético por otro
perfil del mismo equipo. No verifican otro equipo, restauraciones de perfil,
cambios de contraseña ni otras versiones de Windows; esas situaciones requieren
pruebas separadas con cuentas y equipos de ensayo.

El script `tools/windows/dpapi_token_proof.rb` solo es válido con el Ruby de 32 bits de PSDK, porque empaqueta los punteros con 4 bytes; no se ha probado con Ruby de 64 bits.

La implementación no coordina varias instancias del juego en el mismo perfil:
la rotación concurrente de un mismo refresh token puede exigir volver a iniciar
sesión. Una interrupción entre la rotación en el servidor y la escritura
local también puede invalidar el token guardado; no hay recuperación de ese
token sin un nuevo inicio de sesión. El usuario confirmó que una sesión real
permaneció iniciada después de cerrar y volver a abrir el juego en su equipo.
Esto no verifica el aislamiento en otro equipo.
