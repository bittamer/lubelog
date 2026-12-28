// Local server for the prototype. No dependencies.
// node tool/serve.mjs [--port 8080] [--dir build/web] [--log file.jsonl] [--encoding br|gzip] [--no-isolation]
import { createServer } from 'node:http';
import { appendFileSync, readFileSync, readdirSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { brotliCompressSync, constants, gzipSync } from 'node:zlib';
import { extname, join, relative } from 'node:path';
import { parseArgs } from 'node:util';

const { values: opt } = parseArgs({ options: {
  port: { type: 'string', default: '8080' },
  dir: { type: 'string', default: new URL('../build/web', import.meta.url).pathname },
  log: { type: 'string' },
  encoding: { type: 'string', default: 'br' },
  'no-isolation': { type: 'boolean', default: false },
} });

const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.png': 'image/png', '.ttf': 'font/ttf', '.txt': 'text/plain; charset=utf-8', '.bin': 'application/octet-stream' };
const packers = {
  br: b => brotliCompressSync(b, { params: { [constants.BROTLI_PARAM_QUALITY]: 9 } }),
  gzip: b => gzipSync(b, { level: 6 }),
};
const hashed = new Set(JSON.parse(readFileSync(join(opt.dir, 'precache_manifest.json'))).entries.filter(e => e.urlHashed).map(e => e.url));

const files = new Map();
for (const e of readdirSync(opt.dir, { recursive: true, withFileTypes: true })) {
  if (!e.isFile()) continue;
  const path = join(e.parentPath, e.name), url = relative(opt.dir, path);
  files.set(url, { path, type: TYPES[extname(url)] ?? 'application/octet-stream' });
}

function load(url) {
  const f = files.get(url);
  if (f && !f.body) {
    f.body = readFileSync(f.path);
    f.etag = `"${createHash('sha1').update(f.body).digest('hex').slice(0, 16)}"`;
    f.packed = {};
  }
  return f;
}

const server = createServer((req, res) => {
  const url = decodeURIComponent(new URL(req.url, 'http://x').pathname.slice(1)) || 'index.html';
  if (req.method === 'POST' && url === '__metrics') {
    let body = '';
    req.on('data', d => { body += d; if (body.length > 1e6) req.destroy(); });
    req.on('end', () => {
      try {
        const line = JSON.stringify({ at: new Date().toISOString(), port: +opt.port, ...JSON.parse(body) });
        if (opt.log) appendFileSync(opt.log, line + '\n');
        res.writeHead(204).end();
      } catch { res.writeHead(400).end(); }
    });
    return;
  }
  const f = load(url);
  const headers = {
    'x-content-type-options': 'nosniff',
    ...(opt['no-isolation'] ? {} : { 'cross-origin-opener-policy': 'same-origin', 'cross-origin-embedder-policy': 'require-corp' }),
  };
  if (!f) return res.writeHead(404, headers).end();
  Object.assign(headers, { 'content-type': f.type, etag: f.etag, vary: 'accept-encoding',
    'cache-control': hashed.has(url) ? 'public, max-age=31536000, immutable' : 'no-cache' });
  if (req.headers['if-none-match'] === f.etag) return res.writeHead(304, headers).end();
  // Safari only accepts Brotli over HTTPS, so gzip stays available as a fallback.
  const accepted = req.headers['accept-encoding'] ?? '';
  const encoding = f.type === 'image/png' ? undefined : [opt.encoding, 'gzip'].find(e => accepted.includes(e));
  if (encoding) headers['content-encoding'] = encoding;
  const body = encoding ? (f.packed[encoding] ??= packers[encoding](f.body)) : f.body;
  res.writeHead(200, { ...headers, 'content-length': body.length }).end(req.method === 'HEAD' ? undefined : body);
});
for (const url of files.keys()) if (!/\.symbols$|canvaskit\/(experimental|wimp|webparagraph)/.test(url)) {
  const f = load(url);
  if (f.type !== 'image/png') for (const e of new Set([opt.encoding, 'gzip'])) f.packed[e] = packers[e](f.body);
}
server.listen(+opt.port, '127.0.0.1', () => console.log(`http://localhost:${opt.port}/`));
