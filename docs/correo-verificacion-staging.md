# Correo de verificación en staging (Mailjet)

El registro de cuentas nuevas en staging fallaba con HTTP 500 desde el
12-DIC-2026 porque Resend rechaza el envío. El backend ya incorpora un proveedor
Mailjet por API HTTPS y mantiene Resend como respaldo.

## Diagnóstico

Prueba directa a staging (sin credenciales, con un correo de dominio inválido):

```text
POST /v1/accounts -> HTTP 500 (cuerpo vacío)
POST /v1/accounts con datos inválidos -> HTTP 400 {"code":"invalid_request"}
```

El 400 demuestra que la API funciona y valida; el 500 vacío era una excepción no
controlada dentro del registro. El backend desplegado (`f874629`) crea la cuenta
y llama a Resend dentro de la transacción de PostgreSQL. Si el envío falla, la
excepción revierte el alta y Rack devuelve 500 sin cuerpo.

La causa del fallo de Resend es la restricción documentada del remitente de
prueba `onboarding@resend.dev`: solo puede entregar al correo asociado a la
cuenta de Resend. Cualquier destinatario distinto produce un `403` que Resend no
registra en la lista de correos, y el backend lo convertía en el 500 observado.

Referencia: [error 403 del dominio resend.dev](https://resend.com/docs/knowledge-base/403-error-resend-dev-domain).

## Cambios ya aplicados en el árbol de trabajo

- `server/lib/dungeon_critters_server.rb`: nuevas clases `MailjetMailer` y
  `VerificationMailer`; Resend conserva `configured?` y su envío. Se usa Mailjet
  si `MAILJET_API_KEY`, `MAILJET_API_SECRET` y `MAILJET_FROM_EMAIL` están
  definidos; si no, Resend. El mismo mailer sirve verificación y recuperación.
- `render.yaml`: variables `MAILJET_API_KEY`, `MAILJET_API_SECRET`,
  `MAILJET_FROM_EMAIL`, `MAILJET_FROM_NAME`.
- `server/README.md`: instrucciones y variables.
- `test/server_mailjet_test.rb`: 5 pruebas / 20 aserciones de autenticación
  básica, payload, enlace público, error HTTP, configuración y selección de
  proveedor.
- No se ha desplegado ni se ha enviado correo real desde este entorno.

## Configuración de Mailjet (lo que necesita el proyecto)

### 1. Cuenta y remitente

1. Entrar en <https://app.mailjet.com/>.
2. Ir a *Account Settings → Senders & Domains → Add a sender*.
3. Añadir la dirección desde la que enviará el juego (por ejemplo, un correo del
   operador). Abrir el mensaje de confirmación de Mailjet y pulsar el enlace.
4. Para producción se recomienda además un dominio propio con SPF/DKIM; para
   staging basta un remitente verificado.

Mailjet no permite enviar desde una dirección no verificada: devolverá un error
de remitente y el alta responderá `503` sin crear la cuenta.

### 2. Claves API

1. Ir a *Account Settings → REST API → API Key Management*.
2. Crear una API Key con permiso de envío. Anotar **API Key** y **Secret Key**.
3. No hace falta configurar SMTP: el backend usa
   `POST https://api.mailjet.com/v3.1/send` con autenticación básica.

### 3. Variables en Render

En el servicio `dungeon-critters-staging` (Environment):

| Variable | Obligatoria | Ejemplo/contenido |
| --- | --- | --- |
| `MAILJET_API_KEY` | Sí | API Key de Mailjet |
| `MAILJET_API_SECRET` | Sí | Secret Key de Mailjet |
| `MAILJET_FROM_EMAIL` | Sí | remitente verificado |
| `MAILJET_FROM_NAME` | No | `Dungeon Critters` |
| `PUBLIC_API_URL` | Sí para enlaces | `https://dungeon-critters-staging.onrender.com` |
| `RESEND_API_KEY` / `RESEND_FROM_EMAIL` | No | respaldo si Mailjet falla/no está |

Guardar las variables y lanzar un **Manual Deploy** del commit que contenga estos
cambios (el servicio tiene auto-deploy desactivado). Esperar a que Render quede
**Live** y comprobar `GET /health`.

### 4. Verificación funcional

1. Registrar una cuenta con un correo distinto al remitente y contraseña de al
   menos 12 caracteres. La API debe responder que revise el correo.
2. En Mailjet (*Statistics → Sent messages*) debe aparecer el envío. Abrir el
   enlace, pulsar *Verify email* y comprobar la confirmación.
3. Iniciar sesión, guardar una partida y verificar la subida/historial.
4. Probar también recuperación de cuenta: debe usar el mismo proveedor.
5. Comprobar que un remitente no verificado o una clave incorrecta devuelven
   `503` y no dejan una cuenta a medias.

## Límites conocidos

- El código está en el árbol de trabajo pero **no desplegado**; el backend
  staging actual sigue en `f874629` hasta que el operador haga commit, push y
  deploy.
- El plan gratuito de Mailjet tiene límites diarios/mensuales y puede revisar la
  reputación. No se ha probado una entrega real con credenciales.
- El enlace de verificación incluye el token en el fragmento de la URL; no se
  escribe en logs.
- Si se usa un dominio propio, hay que configurar SPF/DKIM en el DNS, no solo
  verificar la dirección.

## Alternativas consideradas

| Alternativa | Ventaja | Inconveniente |
| --- | --- | --- |
| Dominio verificado en Resend | Sin cambio de código | Requiere DNS propio |
| Mailjet API (elegida) | Remitente único verificado; sin DNS; sin gemas nuevas | Cuenta y límites de Mailjet |
| SMTP genérico | Varios proveedores | Requiere `net-smtp` y puertos SMTP |
