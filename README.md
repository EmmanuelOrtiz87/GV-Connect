# GV Connect

![GentleVanguard · GV Connect · Bandejas compartidas y atención en equipo](cover.png)

Organizá conversaciones, contactos y bandejas de atención en equipo. Podés asignar responsables,
dejar notas privadas internas, conectar canales de mensajería y habilitar un asistente de redacción
que nunca envía mensajes sin revisión humana.

[Instalación](#instalación) · [Primeros pasos](#primeros-pasos) ·
[Recorrido visual](#recorrido-visual) · [Operación y respaldos](#operación-y-respaldos) ·
[Ayuda](#ayuda)

Node.js 22+ · Docker Engine y Compose · Loopback local en `:4200` ·
[Historial de cambios](docs/CHANGELOG.md) · [Avisos de licencia](LICENSE.upstream)

## Qué podés hacer

| Necesidad                            | Cómo lo resuelve GV Connect                                                                             |
| ------------------------------------ | ------------------------------------------------------------------------------------------------------- |
| Atender consultas en equipo          | Bandejas compartidas, asignación de responsables, estados y notas privadas internas.                    |
| Conectar WhatsApp y canales          | Canales comunitarios, APIs documentadas (`/gv/openapi.json`) y verificación HMAC en webhooks de Meta.   |
| Trabajar con bots sin pisar humanos  | Regla de handoff en Rails: un bot solo responde mientras la conversación permanece en estado `pending`. |
| Preparar respuestas más rápido       | Asistente del operador para resumir hilos o redactar borradores revisables; el envío siempre es humano. |
| Resguardar los datos de cada cliente | Respaldos íntegros cifrados con AES-256-GCM y recuperación verificada en instancia nueva aislada.       |

## Instalación

Requisitos: Node.js 22 o superior, Docker Engine y Docker Compose. En Windows, utilizá Ubuntu en WSL
con Docker Engine habilitado.

Cada instalación genera sus propias claves de cifrado en `.runtime/instances/<id>/.env` y nunca las
imprime en consola. Guardá perfiles, credenciales y respaldos fuera del repositorio.

1. Creá un archivo de perfil (por ejemplo `cliente.json`) tomando como base
   `deploy/general.example.json`.
2. Seguí la [guía de instalación paso a paso](docs/customer-installation.md) y ejecutá:

```sh
node scripts/installer.mjs init cliente.json
node scripts/installer.mjs install vc-cliente
node scripts/installer.mjs doctor vc-cliente
```

La bandeja queda disponible en el puerto local configurado (por defecto
`http://127.0.0.1:4200/app/login`). PostgreSQL y Redis operan en red interna sin publicar puertos al
host.

### Verificar el paquete descargado

Si recibiste un archivo `.tar.gz` acompañado de `receipt.json`, comprobá su suma SHA-256 antes de
extraerlo (en PowerShell):

```powershell
Get-FileHash -LiteralPath (Read-Host 'Ruta del paquete gv-connect-installer.tar.gz') -Algorithm SHA256
```

Compará el hash obtenido con el campo `sha256` de `receipt.json`. Si difieren, detené la
instalación.

## Primeros pasos

1. Ingresá a `http://127.0.0.1:4200/app/login` con la cuenta administradora creada por el
   instalador.
2. Configurá tus equipos, bandejas y canales desde **Configuración**. Para WhatsApp Cloud API seguí
   la [guía de configuración de WhatsApp](docs/whatsapp-meta-cookbook.md).
3. Abrí una conversación de prueba, asignala a un agente y probá dejar una nota privada antes de
   responder al contacto.
4. Ejecutá `node scripts/installer.mjs doctor vc-cliente` para confirmar que Rails, Sidekiq,
   PostgreSQL y Redis respondan sin errores.

## Recorrido visual

### Bandeja compartida y conversaciones

![Bandeja principal de GV Connect en escritorio](docs/screenshots/desktop-inbox.png)

### Asistente del operador (resumen y borradores revisables)

![Panel del asistente del operador en GV Connect](docs/screenshots/assistant-desktop.png)

## Operación y respaldos

Consultá el [manual de operación y recuperación](INSTALL.md) para iniciar, detener, configurar HTTPS
con Caddy (`deploy/Caddyfile`), habilitar un proveedor de IA opcional (`configure-ai.mjs`) y
ejecutar respaldos cifrados:

```sh
node scripts/installer.mjs start vc-cliente
node scripts/installer.mjs stop vc-cliente
node scripts/instance-ops.mjs backup vc-cliente
node scripts/instance-ops.mjs seal <carpeta-backup>
```

La restauración exige siempre una instancia destino nueva y verificada con `doctor` antes de activar
tráfico. Nunca sobrescribe una instalación en curso.

## Ayuda

| Qué pasa                                  | Cómo resolverlo                                                                                              |
| ----------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| `init` rechaza sobrescribir una instancia | La identidad se genera una sola vez; usá un identificador nuevo o continuá con `install` sobre la existente. |
| `doctor` devuelve error en algún servicio | Comprobá Docker en WSL Ubuntu y revisá los registros con `docker compose logs`.                              |
| El webhook de WhatsApp no acepta mensajes | Verificá que `App Secret` y la firma `X-Hub-Signature-256` coincidan con la cuenta de Meta.                  |
| El asistente no redacta borradores        | El asistente arranca desactivado por defecto; habilitalo con `node scripts/configure-ai.mjs`.                |

## Licencias y desarrollo

Conservá los [avisos de licencia](LICENSE.upstream) y las licencias de los componentes incluidos en
cada entrega.

Ejecutá `npm test` para validar una instalación sintética y los contratos de identidad sin iniciar
servicios Docker. Para regenerar el paquete instalable desde las fuentes, ejecutá `npm ci` y
`npm run package`; el archivo y su recibo se crean dentro de `.runtime/`.
