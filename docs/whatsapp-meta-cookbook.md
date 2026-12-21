# GV Connect + WhatsApp — receta Meta Business / Developer

Consulta de documentación oficial: 2026-10-15, fecha local. Meta modifica nombres de pantallas, permisos, requisitos y precios: confirmar el estado de la cuenta en su consola antes de cada alta. Las URLs oficiales verificadas y hashes están en `whatsapp-sources.json`. No se ejecutó una conexión real con Meta en esta entrega.

## 0. Elegir modalidad y responsable de cada activo

| Modalidad | Cuándo usarla | Qué cambia |
|---|---|---|
| Directa, activos del cliente | Una instalación para una empresa, administrada con autorización | Portfolio, WABA, número y app/token del cliente. Es la primera receta recomendada |
| Plataforma GV / Embedded Signup | Incorporar negocios clientes a través de nuestra integración | App GV, flujo de Facebook Login for Business/Embedded Signup, acceso avanzado/revisión según permisos, elegibilidad y obligaciones de proveedor. Validar condiciones antes de ofertar alta autoservicio |
| BSP / Twilio u otro proveedor | El proyecto ya utiliza un proveedor autorizado y conviene conservarlo | Consola, credenciales, callbacks y costos del proveedor. No mezclar sus webhooks con Cloud API directa |

Meta Business Suite/Business Settings administra activos comerciales. Meta for Developers administra la app, permisos y webhooks. WhatsApp Manager administra WABA, números y plantillas. Son superficies relacionadas; una app creada en Developer no demuestra que el número esté registrado o listo para enviar.

## 1. Reunir los ingredientes

1. Responsable del cliente con acceso autorizado al portfolio comercial. Usar cuentas nominadas, MFA y recuperación; conservar titularidad del cliente según contrato.
2. Portfolio comercial y cuenta de WhatsApp Business (WABA). No confundir su identificador con Business ID, App ID o Phone Number ID.
3. Cuenta Meta Developer y app con caso de uso de WhatsApp vinculada al negocio. Registrar requisitos de publicación que muestre el panel; verificación comercial y revisión dependen del caso/cuenta, no son intercambiables.
4. Número elegible con control de SMS/llamada de verificación, nombre de negocio, estado y registro. Para desarrollo empezar con el número y destinatarios de prueba que ofrece Meta.
5. Si el número ya está en WhatsApp/WhatsApp Business móvil u otro proveedor: decidir migración o coexistencia solo si está soportada por Meta **y por nuestra versión/adaptador**. No eliminar una cuenta ni desregistrar un número como prueba.
6. Método de pago/facturación cuando corresponda, términos y políticas vigentes, consentimiento/opt-in y procedimiento de baja. No asumir gratuidad permanente ni tarifario basado en conversaciones de una guía antigua.
7. Instalación GV Connect aislada, dominio HTTPS estable, proxy configurado, Rails/Sidekiq/DB/Redis saludables, backup y responsable de operación.
8. Datos privados: Business ID, WABA ID, App ID, Phone Number ID, número E.164, dueño, entorno, callback, versión API seleccionada, fecha de revisión y referencias de secretos. Tokens, App Secret, verify token y PIN/OTP se guardan en un gestor seguro.

## 2. Crear la app y probar el producto de Meta

En Meta for Developers: crear una app con el caso de uso de conexión con clientes mediante WhatsApp, elegir el portfolio y abrir Configuración de API/Inicio rápido según el panel. Conectar o crear WABA. Guardar Phone Number ID y WABA ID por separado.

Usar inicialmente token temporal, número de prueba y destinatario autorizado para el ejemplo de Meta. Responder desde el teléfono receptor para abrir el intervalo de atención. Este ensayo demuestra la API de Meta, **no la integración con GV Connect**. Detener cualquier script emisor de pruebas antes de dar a GV Connect el control del mismo canal.

## 3. Preparar un token para operación

En Configuración del negocio → Usuarios del sistema, crear/seleccionar la identidad técnica adecuada, asignarle los activos necesarios y generar el token de la app con permisos requeridos. Meta denomina permanente al token de usuario del sistema de su guía; verificar expiración, revocación y accesos efectivos. Ningún token está garantizado contra revocación por políticas, retiro de activos o cambios de seguridad.

Permisos habituales según la operación:

- `whatsapp_business_messaging`: mensajería y operaciones asociadas autorizadas.
- `whatsapp_business_management`: administración/consulta de WABA, plantillas y suscripciones según endpoint.
- `business_management`: acceso a activos del negocio cuando la operación/flujo lo requiera; aparece en el tutorial actual. No concederlo por costumbre si no es necesario.

El alcance del token y la asignación efectiva de activos son cosas distintas. Un token con el nombre del permiso pero sin acceso al WABA/número correcto no sirve. Para terceros/Embedded Signup, los permisos que el negocio debe otorgar requieren el acceso avanzado/aprobaciones que establezca Meta para ese flujo. Un éxito con roles de prueba de la app no prueba que el alta de clientes externos esté aprobada.

Inventariar propietario, propósito, alcance, vencimiento si existe, última validación y referencia de secreto. No enviar token ni App Secret por chat, capturas, URL o documentación. Rotar de forma controlada y probar antes de revocar la credencial anterior cuando el proveedor permita solapamiento.

## 4. Revisar versión Graph y compatibilidad

El módulo `gv_whatsapp_graph.rb` centraliza `GV_META_GRAPH_VERSION`, con objetivo de contrato probado `v24.0`, incluyendo validación, mensajes y CSAT. Esto corrige el diagnóstico histórico de `whatsapp-api-map.md`; no acredita que Meta acepte una cuenta real ni que sea la última versión disponible. Seleccionar una versión soportada en la cuenta/app y verificar cada operación antes de producción.

Comparar WABA/número/token con consultas autorizadas: listar números de ese WABA, consultar el número concreto y revisar plantillas/suscripción. Paginación y campos dependen de la versión. Registrar resultados sanitizados y errores; no lanzar envíos comerciales para comprobar permisos.

## 5. Crear el canal en GV Connect

En el administrador de la cuenta: Ajustes → Bandejas/Entradas → nueva bandeja → WhatsApp → Cloud API manual, según la UI de la versión. Configurar nombre del canal, número E.164, Phone Number ID, WABA ID y token. Asignar equipos/agentes. No usar un inbox API de laboratorio como si ya fuera un canal WhatsApp.

Configurar también el **App Secret de la app que firma esos eventos**, preferentemente en `provider_config.app_secret` del canal. La API de administración permite actualizar `channel.provider_config` mediante `PATCH /api/v1/accounts/{account_id}/inboxes/{inbox_id}` con un administrador. Conservar todos los campos existentes: no enviar un hash incompleto que borre el token/IDs o el verify token. La actualización valida credenciales y puede iniciar operaciones de proveedor; se ejecuta con un operador autorizado y checkpoint, no como lectura inocua. Si la UI ofrece un campo de secreto, usarlo; no asumir que existe en todas las versiones.

GV Connect añade un guard: Cloud API manual también exige firma. Si falta un secreto válido, el webhook debe rechazarse, no entrar sin autenticación. El secreto global de instalación puede ser apropiado para una app GV de plataforma; no confundirlo con el token del canal o con un secreto de otra app/cliente. Verificar el origen efectivo en el ensayo firmado.

## 6. Configurar webhook y suscripción

1. Copiar la callback URL **exacta** que presenta el canal: en esta base corresponde a `https://<dominio>/webhooks/whatsapp/<phone_number>`. No inventar otra ruta ni modificar `+`, espacios o codificación manualmente. Configurar proxy/DNS/TLS para que llegue a esa instalación.
2. Copiar el verify token generado por el canal en la configuración webhook de la app de Meta. Es un secreto de verificación inicial, distinto del token Bearer y del App Secret.
3. Meta realiza GET con `hub.mode`, `hub.verify_token` y `hub.challenge`. El receptor verifica el token y devuelve el challenge. Validar con Meta; la implementación del receptor serializa su respuesta y la prueba local no certifica por sí sola que Meta la acepte.
4. Suscribirse al objeto WhatsApp Business Account/campos necesarios. `messages` transporta entradas y notificaciones de estado; habilitar otros campos solo si el flujo/versión los requiere.
5. Suscribir la app al WABA mediante el proceso autorizado/API de `subscribed_apps`. Configurar la URL de la app y suscribir el WABA son pasos distintos: uno no demuestra el otro.
6. El POST incluye `X-Hub-Signature-256: sha256=<HMAC>` calculado sobre **los bytes crudos** con App Secret. Un proxy no debe reserializar o alterar el body antes de validar. Rechazar firma incorrecta antes de encolar.
7. Verificar que entrante y estados llegan al número/inbox correctos. El endpoint confirma y encola; Sidekiq debe procesar. Evitar trabajo pesado antes del ACK, medir reintentos y deduplicar por identidad del mensaje/evento. No interpretar cada notificación de estado como una nueva consulta del usuario.

Para coexistencia/Embedded Signup comprobar las suscripciones adicionales descritas por Meta y el soporte del adaptador. No habilitar llamadas/grupos solo porque aparezcan en la consola.

## 7. Ventana de servicio, plantillas y costos

La guía actual de Meta describe un intervalo de 24 horas después del mensaje del usuario para mensajes sin plantilla, sujeto a las reglas vigentes. Fuera del intervalo, el envío requiere la modalidad/plantilla aprobada que corresponda; no reabrir la ventana modificando el estado interno de una conversación.

Crear y aprobar plantillas con categoría, idioma y parámetros correctos; conservar versiones y estado. Sincronizarlas con el canal. Probar texto y luego los tipos multimedia que se van a ofrecer. No enviar datos sensibles en una plantilla genérica ni campañas sin opt-in/procedimiento de baja. Costos dependen de las tarifas vigentes, categoría/mercado y proveedor; no fijar importes en esta receta.

Un `wamid` en la respuesta indica aceptación de la petición; consultar los webhooks de `sent`/`delivered`/`read`/`failed` disponibles. No prometer lectura ni ausencia de cobro por un HTTP200. La calidad del número, límites y restricciones afectan la operación.

## 8. Agregar bot y atención humana

Conectar AgentBot al inbox real, limitar sus credenciales y seguir la receta del bridge. GV Connect conserva la entrega a Meta. El bot procesa intención/datos y publica a través del canal de GV Connect. Solicitud de humano → respuesta de traspaso → `open` → silencio del bot; conservar contexto y asignación.

Validar casos de adjuntos, falta de identidad, varias entradas, timeout, caída del worker, entrega incierta, reintentos y reapertura. El puente actual deriva por seguridad ante incertidumbre; no promete exactamente una entrega entre dos bases distintas. Para viandas se debe validar quién consulta saldos/dietas, además de validar que el webhook venga de Meta.

## 9. Aceptación con un número autorizado

| Prueba | Evidencia necesaria |
|---|---|
| GET de verificación | Meta acepta callback/token y la instalación queda identificada |
| POST válido / inválido | Firma válida llega; firma ausente/falsa/cuerpo alterado no genera efectos |
| Entrada real | Texto del teléfono autorizado aparece una vez en el inbox correcto |
| Respuesta y estados | Respuesta llega al teléfono; fallo/entrega se correlacionan con ID sin revelar secretos |
| Evento repetido | No duplica respuesta, lead o cobro de negocio |
| Traspaso humano | Una persona continúa; no hay respuesta pública tardía del bot |
| Plantilla | Idioma/parámetros/estado correctos y envío en la condición permitida |
| Multimedia | Descargar/validar/mostrar el tipo prometido; permisos y retención correctos |
| Rotación y caída | Recuperación sin perder historial; credencial retirada no sigue funcionando |
| Reinicio/restore | Contexto, adjuntos y dedupe conservados; sin responder historia antigua accidentalmente |

Conservar fecha, versión de imagen/API, IDs de prueba, resultado, responsable y checkpoint. No declarar WhatsApp productivo hasta cerrar estas pruebas y las brechas de versión.

## 10. Operar, evolucionar y dar de baja

Monitorear errores Meta, salud/calidad del número, límites, plantillas rechazadas, latencia de cola, webhooks fallidos, dedupe y escalamiento humano. Mantener tokens y claves fuera de logs; revisar también URLs de llamadas al proveedor que usan query strings con tokens. Fijar versiones, seguir deprecaciones y repetir contratos al actualizar.

Si falla el bot: derivar y conservar conversación. Si falla Meta: mostrar estado y cola, no cambiar silenciosamente de emisor ni reenviar todo el historial. Antes de una migración/exportación: respaldo, titularidad, ventana acordada y ensayo. Desregistrar número, retirar app/suscripción o borrar una bandeja puede afectar el servicio y callbacks; ejecutar solo como cambio autorizado con plan de retorno, nunca como diagnóstico.

Fuentes: guías Meta de plataforma, primeros pasos, Embedded Signup, webhooks, registro de número y precios; mapa de fuente CE y límites en `whatsapp-api-map.md`. La presencia de funciones nuevas en la documentación de Meta no acredita compatibilidad automática de este release de GV Connect.

## Referencias oficiales para ejecutar la receta

- [Plataforma WhatsApp Business](https://developers.facebook.com/documentation/business-messaging/whatsapp/about-the-platform).
- [Primeros pasos de Cloud API](https://developers.facebook.com/documentation/business-messaging/whatsapp/get-started).
- [Embedded Signup](https://developers.facebook.com/documentation/business-messaging/whatsapp/embedded-signup/overview).
- [Webhooks](https://developers.facebook.com/documentation/business-messaging/whatsapp/webhooks/overview).
- [Registro de número](https://developers.facebook.com/documentation/business-messaging/whatsapp/business-phone-numbers/registration).
- [Precios vigentes](https://developers.facebook.com/documentation/business-messaging/whatsapp/pricing).

Portales operativos: [Meta Business](https://business.facebook.com/) y [apps de Meta Developer](https://developers.facebook.com/apps/). Los portales requieren la cuenta y los permisos autorizados del proyecto. Utilizar los activos del cliente; los registros de aceptación del piloto GV se conservan por separado y no aportan credenciales al instalador.
