# GV Connect — instalación y operación

## Alcance de esta entrega

GV Connect centraliza la atención omnicanal del equipo. Bandejas, contactos, equipos, mensajes,
notas privadas, adjuntos, asignación humana, estados, canales CE, APIs y asistente del operador.
Shell GV con activos oficiales, fuentes locales, temas y preferencias es/en/pt. Cifrado de atributos
y siete secretos WhatsApp, instalador autónomo, diagnóstico y recuperación.

**No necesita bots, CRM inmobiliario ni FlowRunner para instalarse o funcionar.** Los perfiles de
bots del Command Center son un sandbox opcional. Las plantillas sectoriales preparan
equipos/configuración, no crean una dependencia ni prometen un bot sectorial terminado. Auditoría
avanzada, SLA, SSO, voz y RAG no forman parte de este núcleo ni se anuncian como equivalencia
Enterprise.

## Instalación desde el paquete, sin workspace GV

Requisitos: Node 22+, Docker Engine/Compose; en Windows, WSL Ubuntu con Docker. El instalador
mantiene WSL con un helper oculto; Docker debe estar habilitado al iniciar el host para servicio
desatendido. No depende de npm, tsx, Engram, agentes, repositorio ni bots en la máquina del cliente.

1. Extraer el paquete en una carpeta privada de la instalación. Conservar LICENSE.upstream y
   licencias de fuentes incluidas.
2. Crear `cliente.json`: id `vc-cliente`, empresa, email del administrador, URL pública, puerto
   local, template `general` y locale `es`/`en`/`pt_BR`. Usar el ejemplo
   `deploy/general.example.json`.
3. Ejecutar desde la carpeta extraída:

```sh
node scripts/installer.mjs init cliente.json
node scripts/installer.mjs install vc-cliente
node scripts/installer.mjs doctor vc-cliente
```

La identidad se genera una sola vez en `.runtime/instances/vc-cliente/.env`, con permisos privados
(ACL usuario/SYSTEM en Windows), y no se imprime. La aplicación arranca vacía, con propietario
confirmado, equipo inicial y asistentes/transportes externos desactivados. Las instalaciones tienen
redes, volúmenes y puertos independientes. `init` repetido rechaza sobreescritura; `install` puede
reanudar su misma versión/identidad sin borrar datos.

`start` y `stop` usan `node scripts/installer.mjs <acción> vc-cliente`. `doctor` comprueba
servicios, consulta PostgreSQL, ping Redis y HTTP de login; falla con código distinto de cero si no
está sana. Puede integrarse en el monitor del cliente sin desarrollar otro adaptador. Docker
reinicia procesos según la política del compose; consultar `docker compose logs` para diagnóstico y
conectar alertas del entorno al resultado de doctor. No se borran locks ni datos automáticamente.

## Configuración por cliente: parámetros, no desarrollo

| Parámetro                  | Dónde se completa                                                                                              |
| -------------------------- | -------------------------------------------------------------------------------------------------------------- |
| Dominio, DNS y certificado | Proxy existente o `deploy/Caddyfile`; Rails sólo publica loopback                                              |
| Correo                     | Variables MAILER_SENDER_EMAIL/SMTP_* del entorno privado; STARTTLS y verificación TLS del proveedor            |
| WhatsApp                   | Alta de canal en la app: cuenta/número/token/App Secret de Meta; receta `whatsapp-meta-cookbook.md`            |
| Versión Graph              | `GV_META_GRAPH_VERSION`, objetivo de contrato `v24.0`; todas las llamadas cubiertas usan el mismo valor        |
| IA opcional                | `node scripts/configure-ai.mjs <perfil-privado.json> <id>`; API compatible con OpenAI; habilitación por cuenta |
| Integraciones              | OpenAPI `/gv/openapi.json`; token de usuario autorizado y account_id/inbox_id; permisos CE existentes          |
| Respaldo externo           | Directorio NAS/disco montado de destino; exportar sólo el archivo cifrado, clave por separado                  |

La documentación de proveedores conserva los requisitos oficiales de cuenta/permisos. El software se
acepta con simuladores; activar una cuenta real requiere sus datos y permisos, no cambios de código.
No afirmar envío real a Meta cuando se ejecutó una simulación. La versión API es un objetivo
probado, no una afirmación de ser la última versión disponible del proveedor.

### HTTPS

Caddyfile parametrizado y validado con Caddy 2.10
(`caddy@sha256:4c6e91c6ed0e2fa03efd5b44747b625fec79bc9cd06ac5235a779726618e530d`). Configurar
`VC_PUBLIC_HOST` y `VC_UPSTREAM=127.0.0.1:<puerto>`. Caddy administra TLS y WebSocket al servirlo en
el host del proxy. Requiere DNS y puertos públicos del entorno; no publica un dominio ni solicita
certificados durante los ensayos. Usar FRONTEND_URL HTTPS/FORCE_SSL=true para ese despliegue. El
archivo también sirve como referencia para el proxy ya disponible en el stack.

## Respaldo y recuperación completos

```sh
node scripts/instance-ops.mjs backup vc-cliente
node scripts/instance-ops.mjs seal <carpeta-backup>
node scripts/instance-ops.mjs export <archivo.gvbackup> <directorio-montado>
```

Backup reserva la instancia, detiene Rails/Sidekiq, guarda PG/storage/Redis/configuración y las tres
imágenes, calcula hashes y reanuda los escritores previos. `--data-only` omite imágenes: requiere
conservarlas por otra vía. Seal usa AES-256-GCM, clave aleatoria separada y staging privado
conservado. Export comprueba el hash y copia sólo ciphertext/recibo, nunca la clave; rechaza
sobrescribir otro archivo. La retención y custodia se definen en el servicio contratado. No hay
destino externo ni calendario activado por defecto.

```sh
node scripts/instance-ops.mjs open <archivo.gvbackup> <clave.key>
node scripts/instance-ops.mjs restore <backup-autenticado> <perfil-destino-nuevo.json>
node scripts/instance-ops.mjs doctor <id-destino>
node scripts/instance-ops.mjs activate <id-destino>
```

Restore exige destino nuevo, mismo cliente/versión del instalador, manifiesto íntegro y archivo de
storage seguro. Carga imágenes, crea volúmenes nuevos, restaura DB/archivos/RDB y conserva claves y
contraseña originales. No sobreescribe instalaciones existentes. El destino arranca con Rails y
**Sidekiq pausado/IA deshabilitada**; comprobar datos, adjunto, URL y proveedores antes de
`activate`. Activar reanuda colas que podrían contener entregas pendientes; usarlo sólo tras aceptar
esa recuperación. No ejecutar install sobre una copia recuperada; usar activate/start. El marcador
de identidad del cliente original se conserva como procedencia.

Usar únicamente respaldos propios confiables o autenticados. Hashes detectan cambios pero no
sustituyen autenticación criptográfica. Mantener la clave fuera del destino de ciphertext. Un
rollback después de nuevas escrituras cifradas restaura datos, storage, imagen y entorno juntos;
bajar solamente la imagen no recupera credenciales.

## Autoprueba sin datos reales

`node scripts/selftest.mjs` crea una instalación sintética nueva, ejecuta diagnóstico y contratos de
cifrado/WhatsApp/correo/IA con transportes locales, escribe selftest-report.json y detiene sus
contenedores al finalizar. No necesita bots, cuentas Meta ni un proveedor de IA. Conserva recursos y
diagnóstico para inspección; no ejecutarlo sobre una instalación de cliente existente. El entorno
Docker y las imágenes deben estar disponibles para construir la instancia.
