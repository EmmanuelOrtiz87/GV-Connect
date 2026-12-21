# GV Connect

Organizá conversaciones, contactos y bandejas de atención en equipo. Podés asignar responsables, compartir notas internas y conectar canales de mensajería.

## Primeros pasos

Prepará Node.js, Docker y Compose. En Windows, usá Ubuntu en WSL. Seguí la [guía de instalación](docs/customer-installation.md) para crear tu perfil e iniciar la primera instancia.

Cada instalación genera sus propias claves. Guardá perfiles, credenciales y respaldos fuera del repositorio.

## Operación

Consultá el [manual de operación y recuperación](INSTALL.md), la [guía de WhatsApp](docs/whatsapp-meta-cookbook.md) y el [historial de cambios](docs/CHANGELOG.md).

Conservá los [avisos de licencia](LICENSE.upstream) y las licencias de los componentes incluidos.

## Desarrollo

Ejecutá `npm test` para validar una instalación sintética sin iniciar servicios. Para regenerar el paquete desde las fuentes, ejecutá `npm ci` y `npm run package`. El archivo se crea dentro de `.runtime/`.
