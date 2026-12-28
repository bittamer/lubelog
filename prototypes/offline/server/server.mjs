// Minimal endpoint for the offline prototype. Disposable: no auth, loopback only.
import { createHash } from 'node:crypto';
import { createReadStream, existsSync, mkdirSync, readdirSync, renameSync, statSync, writeFileSync } from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';

const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf',
};
const readBody = async (req) => {
  const chunks = [];
  for await (const chunk of req) chunks.push(chunk);
  if (!req.complete) throw new Error('Interrupted request');
  return Buffer.concat(chunks);
};

export async function startServer({ dataDir, webRoot, port = 0, isolated = true, keepAlive = false, workerPrefix = '' }) {
  mkdirSync(path.join(dataDir, 'files'), { recursive: true });
  const db = new DatabaseSync(path.join(dataDir, 'server.sqlite'));
  db.exec(`
    CREATE TABLE IF NOT EXISTS files (id TEXT PRIMARY KEY, sha256 TEXT NOT NULL, bytes INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS records (id TEXT PRIMARY KEY, payload TEXT NOT NULL, odometer_km INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS requests (n INTEGER PRIMARY KEY, kind TEXT, id TEXT, outcome TEXT, response TEXT);
  `);
  // How many upcoming successful commits lose their response, per kind.
  const loseResponse = { files: 0, records: 0 };
  // App files whose requests are cut off.
  const unreachable = new Set();

  // Everything is committed before this runs, so cutting the connection is a
  // genuine lost response, not a rejected request.
  const answer = (req, res, kind, id, status, outcome) => {
    const lost = status < 400 && loseResponse[kind] > 0;
    if (lost) loseResponse[kind]--;
    db.prepare('INSERT INTO requests (kind, id, outcome, response) VALUES (?, ?, ?, ?)')
      .run(kind, id, outcome, lost ? 'lost' : 'sent');
    if (lost) {
      if (keepAlive) return req.socket.destroy(); // No bytes sent, so a browser may resend by itself.
      res.writeHead(status, { ...isolation, ...connection, 'content-type': 'application/json', 'content-length': 500 });
      return res.write('{"id":', () => req.socket.destroy());
    }
    json(res, status, { id, outcome });
  };
  const json = (res, status, body) => {
    res.writeHead(status, { ...isolation, ...connection, 'content-type': 'application/json', 'cache-control': 'no-store' });
    res.end(JSON.stringify(body));
  };
  // Chromium and Firefox resend a request, POST included, when a reused connection
  // drops before the answer. Without keep-alive the app itself sees the loss.
  const connection = keepAlive ? {} : { connection: 'close' };
  const isolation = isolated
    ? { 'cross-origin-opener-policy': 'same-origin', 'cross-origin-embedder-policy': 'require-corp' }
    : {};

  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url, 'http://localhost');
      const file = url.pathname.match(/^\/api\/files\/([\w-]+)$/);
      if (req.method === 'PUT' && file) {
        const [, id] = file;
        const body = await readBody(req);
        const sha256 = createHash('sha256').update(body).digest('hex');
        if (sha256 !== req.headers['x-content-sha256']) return answer(req, res, 'files', id, 422, 'checksum-mismatch');
        const existing = db.prepare('SELECT sha256 FROM files WHERE id = ?').get(id);
        if (existing) {
          return existing.sha256 === sha256
            ? answer(req, res, 'files', id, 200, 'repeated')
            : answer(req, res, 'files', id, 409, 'conflict');
        }
        const target = path.join(dataDir, 'files', id);
        writeFileSync(`${target}.part`, body);
        renameSync(`${target}.part`, target);
        db.prepare('INSERT INTO files VALUES (?, ?, ?)').run(id, sha256, body.length);
        return answer(req, res, 'files', id, 201, 'created');
      }
      if (req.method === 'POST' && url.pathname === '/api/records') {
        const payload = (await readBody(req)).toString();
        const record = JSON.parse(payload);
        const existing = db.prepare('SELECT payload FROM records WHERE id = ?').get(record.id);
        if (existing) {
          return existing.payload === payload
            ? answer(req, res, 'records', record.id, 200, 'repeated')
            : answer(req, res, 'records', record.id, 409, 'conflict');
        }
        const missing = record.files.some((id) => !db.prepare('SELECT 1 FROM files WHERE id = ?').get(id));
        if (missing) return answer(req, res, 'records', record.id, 422, 'missing-file');
        db.prepare('INSERT INTO records VALUES (?, ?, ?)').run(record.id, payload, record.odometer_km);
        return answer(req, res, 'records', record.id, 201, 'created');
      }
      if (url.pathname.startsWith('/api/')) return json(res, 404, { error: 'not-found' });

      const relative = path.normalize(decodeURIComponent(url.pathname)).replace(/^\/+/, '') || 'index.html';
      if (unreachable.has(relative)) return req.socket.destroy();
      const asset = path.join(webRoot, relative);
      if (!asset.startsWith(webRoot + path.sep) || !existsSync(asset) || !statSync(asset).isFile()) {
        return json(res, 404, { error: 'not-found' });
      }
      res.writeHead(200, {
        ...isolation, ...connection, 'content-type': types[path.extname(asset)] ?? 'application/octet-stream', 'cache-control': 'no-cache',
      });
      // Lets a test inject a storage fault into Drift's worker, which page scripts cannot reach.
      if (relative === 'drift_worker.js' && workerPrefix) res.write(workerPrefix);
      createReadStream(asset).pipe(res);
    } catch (error) {
      if (!res.headersSent && !res.destroyed) json(res, 400, { error: String(error) });
    }
  });
  await new Promise((resolve, reject) => server.once('error', reject).listen(port, '127.0.0.1', resolve));

  return {
    port: server.address().port,
    origin: `http://localhost:${server.address().port}`,
    loseResponse,
    unreachable,
    state: () => ({
      records: db.prepare('SELECT id, odometer_km FROM records ORDER BY rowid').all().map((r) => ({ ...r })),
      files: db.prepare('SELECT * FROM files ORDER BY rowid').all().map((r) => ({ ...r })),
      filesOnDisk: readdirSync(path.join(dataDir, 'files')),
      requests: db.prepare('SELECT kind, id, outcome, response FROM requests ORDER BY n').all().map((r) => ({ ...r })),
    }),
    stop: async () => {
      server.closeAllConnections();
      await new Promise((resolve) => server.close(resolve));
      db.close();
    },
  };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
  const server = await startServer({
    dataDir: process.env.DATA_DIR ?? path.join(root, 'build', 'server-data'),
    webRoot: path.join(root, 'build', 'web'),
    port: Number(process.env.PORT ?? 8787),
    isolated: process.env.ISOLATED !== '0',
  });
  server.loseResponse.files = Number(process.env.LOSE_FILES ?? 0);
  server.loseResponse.records = Number(process.env.LOSE_RECORDS ?? 0);
  console.log(`Prototype at ${server.origin}. Ctrl-C prints what the server holds and stops.`);
  process.on('SIGINT', async () => {
    console.log(JSON.stringify(server.state(), null, 2));
    await server.stop();
    process.exit(0);
  });
}
