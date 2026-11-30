import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { connect } from 'node:net';
import { hostFixture, finishReply } from './fixture-host.mjs';

test('Studio proxy handles remote requests while local providers stay reachable', async () => {
  const upstream = createServer((_, response) => {
    response.setHeader('Content-Type', 'text/event-stream');
    finishReply(response, 'local model');
  });
  const proxy = createServer();
  const sockets = new Set();
  const targets = [];
  proxy.on('connection', socket => {
    sockets.add(socket);
    socket.on('error', () => socket.destroy());
    socket.on('close', () => sockets.delete(socket));
  });
  proxy.on('connect', (request, socket, head) => {
    targets.push(request.url);
    const remote = connect(upstream.address().port, '127.0.0.1', () => {
      socket.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      if (head.length) remote.write(head);
      socket.pipe(remote).pipe(socket);
    });
    socket.on('close', () => remote.destroy());
    remote.on('error', () => socket.destroy());
  });
  const listen = server => new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  await listen(upstream);
  await listen(proxy);
  try {
    for (const hostname of ['models.invalid', '127.0.0.1']) {
      const fixture = await hostFixture({
        init: () => ({ proxyAddress: '127.0.0.1:' + proxy.address().port }),
        config: { baseUrl: 'http://' + hostname + ':' + upstream.address().port, nextSuggestion: false },
      });
      try {
        const result = await fixture.request('prompt', { text: 'proxy fixture' });
        const last = result.messages.at(-1);
        assert.equal(last.stopReason, 'stop', last.errorMessage);
        assert.equal(last.content[0].text, 'local model');
      } finally {
        await fixture.close();
      }
    }
    assert.deepEqual(targets, ['models.invalid:' + upstream.address().port]);
  } finally {
    for (const socket of sockets) socket.destroy();
    upstream.closeAllConnections();
    await Promise.all([upstream, proxy].map(server => new Promise(resolve => server.close(resolve))));
  }
});
