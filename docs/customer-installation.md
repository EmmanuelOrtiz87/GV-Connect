# GV Connect — instalación y operación independiente

Comprobá la entrega instalada en el [historial de cambios](CHANGELOG.md). Las condiciones de implementación, personalización, operación y mantenimiento se acuerdan como servicio con Gentle Vanguard. Conservar `LICENSE.upstream` y las licencias de terceros incluidas.

## 1. Preparar el equipo

Se necesita Node.js 24, Docker Engine y Docker Compose v2. En Windows, el instalador utiliza WSL2 con la distribución Ubuntu y su contexto Docker `default`; en Linux utiliza Docker directamente. Verificar acceso al daemon y espacio para las imágenes, la compilación, PostgreSQL, adjuntos y respaldos. Dimensionar recursos mediante pruebas de la carga del proyecto.

Verificar el SHA256 del archivo recibido por el canal acordado con GV y extraerlo en una carpeta definitiva. Las claves, datos y volúmenes quedarán vinculados a esa instalación. Este paquete contiene fuentes y lockfiles: la primera construcción descarga bases públicas fijadas por digest y dependencias fijadas por versión/integridad. No requiere clonar el repositorio privado ni instalar dependencias npm en el equipo anfitrión.

## 2. Crear el perfil

Guardar `cliente.json` fuera de la carpeta de secretos, por ejemplo:

```json
{
  "id": "vc-cliente",
  "company": "Empresa de ejemplo",
  "adminEmail": "operador@example.invalid",
  "url": "http://127.0.0.1:4307",
  "port": 4307,
  "template": "general",
  "locale": "es"
}
```

Usar el correo real del administrador en la instalación del cliente. Los templates disponibles son `general`, `real-estate` y `food-service`; los idiomas iniciales admitidos son `es`, `en` y `pt_BR`. El identificador debe comenzar por `vc-`, y el puerto debe estar disponible.

Desde la carpeta extraída `gv-connect`:

```sh
node scripts/installer.mjs init cliente.json
node scripts/installer.mjs install vc-cliente
node scripts/instance-ops.mjs doctor vc-cliente
```

El instalador genera claves independientes, prepara PostgreSQL, aplica la marca/template, inicia Rails/Sidekiq/Redis y fija la imagen usada por esa instancia. Conserva los servicios para poder inspeccionar un fallo; devuelve un código distinto de cero si una etapa no termina correctamente. La inicialización rechaza reutilizar un identificador existente y preserva su configuración.

Abrir la URL configurada. El correo de acceso es el del perfil; la contraseña inicial está en `VC_ADMIN_PASSWORD` dentro de `.runtime/instances/vc-cliente/.env`. Ese archivo contiene secretos: entregarlo únicamente al operador autorizado, mediante el canal privado acordado. Mantener su identidad de cifrado en los respaldos.

## 3. Validar una instalación nueva

```sh
node scripts/selftest.mjs
```

La autoprueba crea otra instancia con identidad y datos sintéticos; utiliza HTTP, PostgreSQL y Redis reales. Comprueba instalación, cifrado, contratos de WhatsApp con servidor local, SMTP capturado, IA compatible, autenticación/MFA y expiración de caché. Detiene el laboratorio al terminar y conserva los resultados en su carpeta privada. No requiere bots ni credenciales de Meta o IA.

En hosts con muchas redes Docker, el operador puede seleccionar una subred privada /28 libre:

```sh
node scripts/selftest.mjs --lab-subnet 10.253.241.0/28
```

Revisar rutas y redes existentes antes de elegirla. El ensayo local no sustituye la aceptación del dominio, canales y proveedores del cliente.

## 4. Activar los servicios del proyecto

- **HTTPS:** para una URL pública, definir el dominio definitivo en el perfil y configurar el proxy TLS autorizado que llegue al puerto local de la instancia. El paquete incluye un Caddyfile de referencia. Validar certificado, cabeceras de proxy y acceso desde la red del cliente.
- **WhatsApp:** seguir la [receta de Meta](whatsapp-meta-cookbook.md), el [mapa de APIs](whatsapp-api-map.md) y las [fuentes oficiales verificadas](whatsapp-sources.json). Cada cliente utiliza sus propios activos Business/WABA, número, permisos, token y App Secret. Configurar el callback estable y verificar recepción, entrega y atención humana.
- **Correo:** configurar SMTP autorizado y realizar una recuperación de contraseña hacia un destinatario de prueba acordado. El perfil de autoprueba captura correo localmente; la entrega comercial depende del proveedor del cliente.
- **IA opcional:** utilizar un proveedor con API Chat Completions compatible con OpenAI, mediante el perfil `deploy/ai-provider.example.json`. Referenciar la clave por variable de entorno; ejecutar `node scripts/configure-ai.mjs perfil-ia.json vc-cliente` y recrear los servicios con `node scripts/installer.mjs start vc-cliente`. Probar primero la tarea de ayuda, que no envía el historial de la conversación. Los resultados son borradores para revisión humana.
- **Bots opcionales:** crear sus bandejas y agentes con la API/UI de la aplicación y el endpoint autorizado del bot. Mantener separados bandeja, número, token y reglas de derivación de cada caso. El funcionamiento de conversaciones y atención humana es independiente de registrar un bot.

## 5. Operar y respaldar

```sh
node scripts/installer.mjs stop vc-cliente
node scripts/installer.mjs start vc-cliente
node scripts/instance-ops.mjs doctor vc-cliente
node scripts/instance-ops.mjs backup vc-cliente
```

Un respaldo completo incluye configuración privada, base, adjuntos, Redis e imágenes necesarias para recuperación. Para generar un paquete cifrado:

```sh
node scripts/instance-ops.mjs seal RUTA_DEL_RESPALDO
```

El comando indica las rutas del artefacto y su clave. Guardar la clave por separado y elegir un destino externo al equipo; conservarlos juntos en el mismo disco no acredita recuperación ante pérdida del host. Para restaurar una carpeta de respaldo verificada:

```sh
node scripts/instance-ops.mjs restore RUTA_DEL_RESPALDO perfil-recuperacion.json
```

La restauración utiliza un perfil/identificador nuevo y mantiene los trabajadores pausados. Revisar datos, adjuntos, colas, credenciales del proveedor y rutas antes de activar. La activación se realiza con `node scripts/instance-ops.mjs activate IDENTIFICADOR_RECUPERADO`. La apertura de paquetes cifrados se realiza con `node scripts/instance-ops.mjs open ARTEFACTO_CIFRADO ARCHIVO_DE_CLAVE`.

Para actualizar, acordar la versión, tomar respaldo verificable y ensayar el cambio/rollback antes de aplicar la imagen al cliente. Conservar manifiestos, hashes, resultado de doctor y evidencia del canal. No reutilizar claves ni volúmenes entre clientes.
