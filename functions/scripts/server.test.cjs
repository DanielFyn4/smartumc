const test = require('node:test');
const assert = require('node:assert/strict');
const { HttpsError } = require('firebase-functions/v2/https');
const { createSmartUmcServer } = require('../lib/server');

async function withServer(server, fn) {
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  try {
    await fn(`http://127.0.0.1:${port}`);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

test('createSmartUmcServer serves health, verifies Bearer tokens, and formats callable results & errors', async () => {
  const server = createSmartUmcServer({
    projectId: 'smartumc-2cdc4',
    verifyIdToken: async (token) => {
      if (token === 'valid-token') {
        return { uid: 'admin-1', role: 'super_admin', active: true };
      }
      throw new Error('bad token');
    },
    callables: {
      echoPing: {
        run: async (req) => {
          if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
          return { uid: req.auth.uid, received: req.data };
        },
      },
    },
  });

  await withServer(server, async (base) => {
    const health = await fetch(`${base}/health`);
    assert.equal(health.status, 200);
    const healthJson = await health.json();
    assert.equal(healthJson.ok, true);
    assert.equal(healthJson.projectId, 'smartumc-2cdc4');
    assert.equal(healthJson.functions, 1);

    const missing = await fetch(`${base}/nonExistent`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ data: {} }),
    });
    assert.equal(missing.status, 404);

    const unauth = await fetch(`${base}/echoPing`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ data: { hello: 'world' } }),
    });
    assert.equal(unauth.status, 401);
    const unauthJson = await unauth.json();
    assert.equal(unauthJson.error.status, 'UNAUTHENTICATED');

    const ok = await fetch(`${base}/echoPing`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: 'Bearer valid-token',
      },
      body: JSON.stringify({ data: { hello: 'world' } }),
    });
    assert.equal(ok.status, 200);
    const okJson = await ok.json();
    assert.deepEqual(okJson, { result: { uid: 'admin-1', received: { hello: 'world' } } });

    // Android cloud_functions SDK encodes 64-bit ints (such as Unix ms timestamps)
    // using Firebase Callable protobuf Int64Value / UInt64Value wrappers.
    const int64Res = await fetch(`${base}/echoPing`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: 'Bearer valid-token',
      },
      body: JSON.stringify({
        data: {
          qrToken: 'tok.sig',
          locationEvidence: {
            status: 'captured',
            latitude: 4.7731,
            longitude: 100.9412,
            capturedAt: {
              '@type': 'type.googleapis.com/google.protobuf.Int64Value',
              value: '1798314600000',
            },
          },
          extraCount: {
            '@type': 'type.googleapis.com/google.protobuf.UInt64Value',
            value: '42',
          },
        },
      }),
    });
    assert.equal(int64Res.status, 200);
    const int64Json = await int64Res.json();
    assert.equal(typeof int64Json.result.received.locationEvidence.capturedAt, 'number');
    assert.equal(int64Json.result.received.locationEvidence.capturedAt, 1798314600000);
    assert.equal(int64Json.result.received.extraCount, 42);

    // Security headers & CORS allowlist enforcement
    assert.equal(int64Res.headers.get('cache-control'), 'no-store');
    assert.equal(int64Res.headers.get('x-content-type-options'), 'nosniff');
    assert.equal(int64Res.headers.get('x-frame-options'), 'DENY');

    const allowedCors = await fetch(`${base}/health`, {
      headers: { Origin: 'https://smartumc-2cdc4.web.app' },
    });
    assert.equal(
      allowedCors.headers.get('access-control-allow-origin'),
      'https://smartumc-2cdc4.web.app',
    );
    const blockedCors = await fetch(`${base}/health`, {
      headers: { Origin: 'https://evil-attacker.example' },
    });
    assert.equal(blockedCors.headers.get('access-control-allow-origin'), null);

    // Recursion depth limit rejects deeply nested DoS payloads
    let deep = { leaf: true };
    for (let i = 0; i < 25; i++) deep = { nested: deep };
    const deepRes = await fetch(`${base}/echoPing`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: 'Bearer valid-token',
      },
      body: JSON.stringify({ data: deep }),
    });
    assert.equal(deepRes.status, 400);
  });
});
