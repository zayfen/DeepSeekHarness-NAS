#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
node --input-type=module <<'NODE'
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { readFileSync } from 'node:fs';
import http from 'node:http';

const host = '127.0.0.1';
const polyfill = '<script>polyfill()</script>';
const html = '<head></head><body>首页</body>';

async function listen(server) {
  server.listen(0, host);
  await once(server, 'listening');
  return server.address().port;
}

const upstream = http.createServer((request, response) => {
  const stream = request.url === '/stream';
  response.setHeader('Content-Type', stream ? 'text/plain' : 'text/html; charset=utf-8');
  if (request.url === '/fixed') response.setHeader('Content-Length', Buffer.byteLength(html));
  response.write(stream ? 'first' : html);
  response.end(stream ? 'second' : '');
});

try {
  const upstreamPort = await listen(upstream);
  for (const file of ['build/pkgsrc/start.sh.example', 'scripts/dsh-repair.cjs']) {
    const source = readFileSync(file, 'utf8');
    const start = source.indexOf('const isHtmlResp =');
    const end = source.indexOf("\n    });\n    proxyReq.on('error'", start);
    assert.ok(start >= 0 && end > start, file);
    const forward = new Function('proxyRes', 'clientRes', 'polyfill', 'fixSetCookie', source.slice(start, end));
    const proxy = http.createServer((request, response) => {
      http.get({ host, port: upstreamPort, path: request.url }, upstreamResponse => {
        forward(upstreamResponse, response, polyfill, () => {});
      });
    });
    try {
      const port = await listen(proxy);
      for (const path of ['/', '/fixed', '/stream']) {
        const [response] = await once(http.get({ host, port, path }), 'response');
        const chunks = [];
        for await (const chunk of response) chunks.push(chunk);
        const body = Buffer.concat(chunks);
        assert.equal(response.statusCode, 200);
        if (path === '/stream') {
          assert.equal(body.toString(), 'firstsecond');
          assert.equal(response.headers['transfer-encoding'], 'chunked');
          assert.equal(response.headers['content-length'], undefined);
        } else {
          assert.equal(body.toString(), html.replace('<head>', '<head>' + polyfill));
          assert.equal(response.headers['transfer-encoding'], undefined);
          assert.equal(response.headers['content-length'], String(body.length));
        }
      }
      console.log('✓', file, '分块 HTML、定长 HTML、流式透传');
    } finally {
      proxy.close();
    }
  }
} finally {
  upstream.close();
}
NODE
