// Run from a disposable copy of OpenChamber's web server sources. The broker,
// host and HTTP test server bind to loopback. No user account or live session.
import { startRelayFixture } from './fixture/server/lib/relay/relay-fixture.test-support.js';
import { encodeCompactPairingConnectionPayload, encodePairingConnectionPayload } from './fixture/ui/connectionPayload.ts';
import { WebSocketServer } from 'ws';

const sockets = new WebSocketServer({ noServer: true });
const tickets = new Set();
let redeems = 0, issued = 0, sessions = 0;
const fixture = await startRelayFixture(async (req, res) => {
  const url = new URL(req.url, 'http://localhost');
  const send = (body, status = 200) => {
    res.writeHead(status, { 'content-type': 'application/json' });
    res.end(JSON.stringify(body));
  };
  const path = url.pathname;
  if (path === '/health') {
    return send({ serverId: 'fixture' }, req.headers.authorization ? 400 : 200);
  }
  if (path === '/api/client-auth/pairing/redeem') {
    let contents = '';
    for await (const chunk of req) contents += chunk;
    const body = JSON.parse(contents || '{}');
    if (++redeems !== 1 || req.method !== 'POST' || body.secret !== 'fixture-secret'
        || body.pairingId !== 'pair' || body.clientKind !== 'mobile'
        || body.dedupeKey !== 'mobile:test-device') return send({}, 401);
    return send({ clientToken: 'fixture-credential', server: { label: 'Studio' } });
  }
  if (req.headers.authorization !== 'Bearer fixture-credential') return send({}, 401);
  if (path === '/auth/session') {
    sessions++;
    return send({ authenticated: true });
  }
  if (path === '/auth/url-token' && req.method === 'POST') {
    const token = `transient-${++issued}`;
    tickets.add(token);
    return send({ token, expiresAt: Date.now() + 60000 });
  }
  if (path === '/api/global/event') {
    res.writeHead(200, { 'content-type': 'text/event-stream' });
    res.write(': heartbeat\n\ndata: 流式\n');
    setTimeout(() => res.end('data: 消息\n\ndata: done\n\n'), 15);
    return;
  }
  if (path === '/api/session') {
    const directory = url.searchParams.get('directory');
    if (req.headers['x-opencode-directory'] !== encodeURIComponent(directory)) return send({}, 400);
    return setTimeout(() => send({ directory }), directory.endsWith('0') ? 80 : 5);
  }
  if (path === '/api/stats') {
    return send({ redeems, issued, sessions, connections: fixture.clientUrls.length });
  }
  send({}, 404);
}, {
  onUpgrade(req, socket, head) {
    const url = new URL(req.url, 'http://localhost');
    if (!tickets.delete(url.searchParams.get('oc_url_token')) || req.headers.authorization
        || url.searchParams.get('id') !== 'test') return socket.destroy();
    sockets.handleUpgrade(req, socket, head, ws => {
      ws.on('message', (data, binary) => ws.send(data, { binary }));
    });
  },
});
const lan = process.argv[1];
const encode = lan ? encodeCompactPairingConnectionPayload : encodePairingConnectionPayload;
console.log(encode({
  v: 2, pairingId: 'pair', secret: 'fixture-secret',
  expiresAt: new Date(Date.now() + 120000).toISOString(),
  candidates: [
    ...(lan ? [{type: 'lan', url: lan, priority: 1}] : []),
    {...fixture.route, type: 'relay', priority: 20},
  ],
}));
process.stdin.resume();
process.stdin.on('end', () => {
  for (const ws of sockets.clients) ws.terminate();
  sockets.close();
  fixture.close();
  process.exit(0);
});
