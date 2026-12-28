// Lists every built file in the service worker and versions the cache by content.
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const root = path.resolve('build/web');
const skip = /(^sw\.js|^flutter_service_worker\.js|\.map|\.symbols|NOTICES|^\.last_build_id)$/;
const assets = readdirSync(root, { recursive: true })
  .filter((name) => statSync(path.join(root, name)).isFile() && !skip.test(name))
  // Only the renderer variants the loader can pick in a dart2js build.
  .filter((name) => !/^canvaskit\/(skwasm|wimp|webparagraph)/.test(name))
  .sort();
const hash = createHash('sha256');
let bytes = 0;
for (const name of assets) {
  const content = readFileSync(path.join(root, name));
  hash.update(name).update(content);
  bytes += content.length;
}
const version = hash.digest('hex').slice(0, 16);
const worker = readFileSync('web/sw.js', 'utf8')
  .replace('__VERSION__', version)
  .replace('__ASSETS__', JSON.stringify(['./', ...assets.filter((a) => a !== 'index.html')], null, 2));
writeFileSync(path.join(root, 'sw.js'), worker);
console.log(`Precache ${version}: ${assets.length} files, ${(bytes / 1048576).toFixed(1)} MiB`);
