import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';

// Build evidence only, outside public/. No dependency suppression or source maps.
export default function inventory(name) {
  return {
    name: 'gv-emitted-module-inventory',
    writeBundle(options, bundle) {
      const directory = options.dir ?? dirname(options.file);
      const chunks = Object.values(bundle).filter(item => item.type === 'chunk').map(chunk => ({
        file: chunk.fileName,
        sha256: createHash('sha256').update(readFileSync(resolve(directory, chunk.fileName))).digest('hex'),
        externalImports: [...chunk.imports, ...chunk.dynamicImports],
        dependencies: Object.entries(chunk.modules).filter(([id]) => id.includes('/node_modules/')).map(([id, details]) => ({
          module: id.slice(id.indexOf('/node_modules/') + 1),
          renderedLength: details.renderedLength,
        })),
      }));
      mkdirSync('/audit', { recursive: true });
      writeFileSync(`/audit/${name}-modules.json`, JSON.stringify({ scope: 'Rollup emitted chunks only; excludes remote scripts and server/build execution', chunks }, null, 2));
    },
  };
}
