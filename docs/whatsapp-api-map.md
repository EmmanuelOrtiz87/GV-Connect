# GV Connect — mapa de APIs de WhatsApp y compatibilidad

Esta tabla describe contratos para desarrollo y operación. Usar `https://graph.facebook.com/{GRAPH_VERSION}` con una versión que esté soportada y validada para el endpoint/cuenta. `{…}` son placeholders; no son URLs listas para ejecutar. En Meta autenticar con `Authorization: Bearer <token>` y JSON cuando corresponda; nunca pegar tokens en ejemplos versionados.

## APIs de Meta

| Etapa | Método / ruta conceptual | Propósito y límite |
|---|---|---|
| Inventario | GET `/{WABA_ID}/phone_numbers` | Obtener números/IDs de la cuenta y paginar; comparar con el canal |
| Número | GET `/{PHONE_NUMBER_ID}?fields=<campos>` | Estado, nombre/calidad y campos soportados por versión/permisos |
| Registro | POST `/{PHONE_NUMBER_ID}/register` | Registrar según flujo con `messaging_product` y PIN requerido. Es mutación; no usar para probar salud |
| Suscripción | GET / POST `/{WABA_ID}/subscribed_apps` | Consultar o suscribir la app al WABA. POST cambia recepción de eventos; corroborar referencia de la versión |
| Texto / plantilla / multimedia | POST `/{PHONE_NUMBER_ID}/messages` | Enviar tipo permitido, destino, plantilla y parámetros si aplica; devuelve ID o error, no prueba entrega |
| Plantillas | GET / POST `/{WABA_ID}/message_templates` | Listar/paginar o gestionar aprobación conforme al rol; sincronizar idioma/estado |
| Subir multimedia | POST `/{PHONE_NUMBER_ID}/media` | Upload multipart con tipo/producto; límites por formato y proveedor |
| Recuperar multimedia | GET `/{MEDIA_ID}` y descarga de URL temporal autorizada | Tratar URLs como temporales; proteger adjuntos y no asumir URL pública permanente |
| Perfil | GET / POST `/{PHONE_NUMBER_ID}/whatsapp_business_profile` | Leer/modificar perfil con campos/versiones correctos |
| OAuth de plataforma | GET `/oauth/access_token` según flujo | Intercambiar código Embedded Signup del backend. Nunca exponer App Secret en frontend |
| Inspección de credencial | `/debug_token`, `/me/permissions` cuando sean aplicables al tipo de token | Validar acceso/expiración/activos con credencial de inspección adecuada; no asumir que todas las clases de token responden igual |
| Baja/migración | `/deregister` y eliminación/cambio de suscripción según referencia | Mutaciones de servicio, requieren autorización y plan de migración. No ejecutadas aquí |

Fuente del inventario: guías oficiales consultadas y cliente comunitario fijado (`Whatsapp::FacebookApiClient`, `WhatsappCloudService`, `MediaUploadService`, `BusinessProfileService`). La referencia genérica `subscribed-apps` consultada devolvió una página200 con título genérico; **no se usa como prueba de su esquema completo**. Verificar parámetros en la referencia efectiva de la versión antes de ejecutar mutaciones. No es una lista exhaustiva de todas las APIs de Meta.

## Entrada de eventos a GV Connect

```http
GET https://{CONNECT_HOST}/webhooks/whatsapp/{PHONE_NUMBER}?hub.mode=subscribe&hub.verify_token={VERIFY_TOKEN}&hub.challenge={CHALLENGE}
```

El token debe coincidir con el de ese canal. Ejemplo de POST de Meta:

```http
POST https://{CONNECT_HOST}/webhooks/whatsapp/{PHONE_NUMBER}
Content-Type: application/json
X-Hub-Signature-256: sha256={HMAC_SHA256_APP_SECRET_RAW_BODY}

{"object":"whatsapp_business_account","entry":[{"id":"{WABA_ID}","changes":[{"field":"messages","value":{"messaging_product":"whatsapp","metadata":{"phone_number_id":"{PHONE_NUMBER_ID}"},"messages":[{"from":"{SENDER}","id":"{WAMID}","timestamp":"{UNIX_SECONDS}","type":"text","text":{"body":"Consulta de prueba autorizada"}}]}}]}]}
```

La firma se calcula sobre los bytes exactos, incluidos espacios; el JSON anterior es solo una estructura didáctica. El guard GV exige verificación para `whatsapp_cloud` manual y Embedded Signup; el concern original realiza comparación de HMAC. Ni el token GET ni el Bearer de Graph sustituyen la firma POST. Un proxy que transforme el body invalida la firma.

## APIs internas de atención

Base `https://{CONNECT_HOST}/api/v1/accounts/{ACCOUNT_ID}`. Header `api_access_token: <token>`; no es un token de Meta.

| Método / ruta | Uso |
|---|---|
| GET `/inboxes` | Inventario de bandejas permitido para el usuario |
| PATCH `/inboxes/{INBOX_ID}` | Configuración autorizada del canal; preservar `provider_config` y no registrar secretos |
| GET `/conversations?status=pending&inbox_id=…&page=…` | Polling acotado del bridge; paginación |
| GET `/conversations/{ID}` | Revalidar cuenta/bandeja/estado/asignación antes de actuar |
| GET `/conversations/{ID}/messages?after=…` | Leer entradas nuevas; cursor y dedupe durables |
| POST `/conversations/{ID}/messages` | Respuesta del bot o humano con credencial/autoría correspondientes; notas privadas explícitas |
| POST `/conversations/{ID}/toggle_status` | Handoff a `open`; no abre la ventana de24h de Meta |

El AgentBot de esta versión no tiene acceso a todas las lecturas: el bridge usa un User agente dedicado para GET y un token AgentBot para POST. La credencial User no es técnicamente de solo lectura. No cambiar la autorización upstream para evitar crear el usuario adecuado. Cada cuenta/inbox/perfil debe validarse.

## Brecha de compatibilidad detectada en v4.18.0

Se inspeccionó **fuente comunitaria** del commit fijado, sin copiar Enterprise. Es evidencia estática; no se afirma que esos endpoints hayan sido aceptados o rechazados por Meta en una cuenta real.

| Componente fuente | Versión observada | Implicación |
|---|---|---|
| `config/installation_config.yml` / `Whatsapp::FacebookApiClient` | `WHATSAPP_API_VERSION` default `v22.0` | Valor configurable, no garantiza que todas las llamadas lo usen |
| `WhatsappCloudService#phone_id_path` | default fijo `v13.0` | Envíos por este camino pueden ignorar la variable global |
| `WhatsappCloudService#business_account_path` | fija `v14.0` | Plantillas/validación de credenciales tienen otra ruta |
| `WhatsappCloudService#media_url` | fija `v13.0` | Recuperación multimedia debe verificarse también |
| `Whatsapp::CsatTemplateService` | constante `v14.0` | No dar CSAT/plantillas por cubiertas solo por validar texto |
| `Whatsapp::MediaUploadService` | configuración global, fallback `v22.0` | Otro camino de multimedia; contrastar con el anterior |
| `Whatsapp::HealthService` | mínimo `v24.0` | La pantalla de salud puede consultar una versión distinta del envío |
| Tutorial público Meta de primeros pasos consultado | ejemplo `v23.0` | Un ejemplo no acredita la versión actual recomendada para todos los endpoints |

**Gate antes de producción:** inventariar llamadas y parámetros, contrastar vigencia en Meta, consolidar versión en un cambio MIT/GV acotado con pruebas de contratos y validar texto/plantilla/media/estado/registro con número autorizado. El funcionamiento local de la bandeja o una respuesta de salud correcta no cierra este gate. Este documento no aplica todavía ese cambio de versiones ni utiliza un número de cliente para ensayarlo.

## Contrato mínimo de pruebas

Para cada ruta: versión/credencial/activos correctos, caso exitoso, permiso insuficiente, expiración/revocación, error de red, límite, paginación y reintento seguro. Para eventos: firma, duplicados, orden de estados, número equivocado y caída del consumidor. Conservar IDs/correlación y versiones; no guardar cuerpos con datos reales o tokens en documentación pública. Seguir las políticas vigentes del proveedor, incluyendo las aplicables a IA y mensajería comercial del caso concreto.
