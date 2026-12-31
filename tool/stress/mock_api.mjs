// Mock backend for the LOGSPY stress app: JSON of any size, slow and failing
// routes, SSE and a minimal WebSocket echo. Run: node tool/stress/mock_api.mjs [port]
import http from 'node:http';
import crypto from 'node:crypto';

const port = Number(process.argv[2] || 7001);
let served = 0;
const payload = (n, size) =>
  JSON.stringify({
    items: Array.from({ length: n }, (_, i) => ({
      id: i, name: `item-${i}`, token: 'Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abc',
      blob: 'x'.repeat(size), email: `user${i}@example.com`,
    })),
  });

const server = http.createServer(async (req, res) => {
  served++;
  const u = new URL(req.url, 'http://x');
  const q = (k, d) => Number(u.searchParams.get(k) ?? d);
  res.setHeader('access-control-allow-origin', '*');
  res.setHeader('set-cookie', 'session=secret-cookie-value; HttpOnly');
  if (u.pathname === '/stats') return res.end(JSON.stringify({ served }));
  if (u.pathname === '/items') {
    res.setHeader('content-type', 'application/json');
    return res.end(payload(q('n', 20), q('size', 100)));
  }
  if (u.pathname === '/big') {
    res.setHeader('content-type', 'application/json');
    return res.end(payload(1, q('kb', 512) * 1024));
  }
  if (u.pathname === '/slow') {
    await new Promise((r) => setTimeout(r, q('ms', 800)));
    return res.end('{"slow":true}');
  }
  if (u.pathname.startsWith('/status/')) {
    res.statusCode = Number(u.pathname.split('/')[2]);
    return res.end(JSON.stringify({ error: 'forced', code: res.statusCode }));
  }
  if (u.pathname === '/sse') {
    res.setHeader('content-type', 'text/event-stream');
    let i = 0;
    const t = setInterval(() => {
      res.write(`data: ${JSON.stringify({ tick: i++ })}\n\n`);
      if (i >= q('n', 50)) { clearInterval(t); res.end(); }
    }, 50);
    req.on('close', () => clearInterval(t));
    return;
  }
  if (req.method === 'POST') {
    const chunks = [];
    for await (const c of req) chunks.push(c);
    res.setHeader('content-type', 'application/json');
    return res.end(JSON.stringify({ echo: Buffer.concat(chunks).toString().slice(0, 2000) }));
  }
  res.end('{"ok":true}');
});

server.on('upgrade', (req, socket) => {
  const key = req.headers['sec-websocket-key'];
  const accept = crypto.createHash('sha1').update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
  socket.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
  let pending = Buffer.alloc(0);
  socket.on('data', (chunk) => {
    pending = Buffer.concat([pending, chunk]);
    // Echo every complete masked text frame; keep a partial frame for the next chunk.
    for (;;) {
      if (pending.length < 2) return;
      const op = pending[0] & 0x0f;
      let len = pending[1] & 0x7f, off = 2;
      if (len === 126) { if (pending.length < 4) return; len = pending.readUInt16BE(2); off = 4; }
      else if (len === 127) { if (pending.length < 10) return; len = Number(pending.readBigUInt64BE(2)); off = 10; }
      if (pending.length < off + 4 + len) return;
      const mask = pending.subarray(off, off + 4);
      const data = Buffer.from(pending.subarray(off + 4, off + 4 + len).map((b, i) => b ^ mask[i % 4]));
      pending = pending.subarray(off + 4 + len);
      if (op === 8) return socket.end();
      if (op !== 1) continue;
      const head = len < 126 ? Buffer.from([0x81, len]) : Buffer.from([0x81, 126, len >> 8, len & 255]);
      socket.write(Buffer.concat([head, data]));
    }
  });
  socket.on('error', () => {});
});

server.listen(port, '0.0.0.0', () => console.log(`mock api on :${port}`));

// A client that hangs up mid-request must not stop the mock.
process.on('uncaughtException', (e) => console.error('ignored:', e.code || e.message));
server.on('clientError', (_e, socket) => socket.destroy());
