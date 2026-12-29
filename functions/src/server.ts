/**
 * Standalone SmartUMC Callable HTTP Server for Firebase Spark (free) deployments.
 *
 * Implements the exact Firebase HTTPS Callable wire protocol so Flutter's
 * built-in `FirebaseFunctions.instance.httpsCallableFromUrl(...)` invokes all
 * 28 trusted backend handlers directly against real Firebase Auth & Firestore
 * without requiring Firebase Blaze Cloud Functions hosting.
 */
import { randomBytes } from 'node:crypto';
import * as fs from 'node:fs';
import * as http from 'node:http';
import * as path from 'node:path';
import { cert, getApps, initializeApp, ServiceAccount } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { HttpsError } from 'firebase-functions/v2/https';

const MAX_BODY_BYTES = 1024 * 1024; // 1 MB default payload limit
const MAX_BULLETIN_BODY_BYTES = 5 * 1024 * 1024; // 5 MB for 3 MB base64 PDF/JPEG bulletin attachments

const HTTP_STATUS_BY_CODE: Record<string, { http: number; status: string }> = {
  'invalid-argument': { http: 400, status: 'INVALID_ARGUMENT' },
  'failed-precondition': { http: 400, status: 'FAILED_PRECONDITION' },
  'out-of-range': { http: 400, status: 'OUT_OF_RANGE' },
  unauthenticated: { http: 401, status: 'UNAUTHENTICATED' },
  'permission-denied': { http: 403, status: 'PERMISSION_DENIED' },
  'not-found': { http: 404, status: 'NOT_FOUND' },
  aborted: { http: 409, status: 'ABORTED' },
  'already-exists': { http: 409, status: 'ALREADY_EXISTS' },
  'resource-exhausted': { http: 429, status: 'RESOURCE_EXHAUSTED' },
  cancelled: { http: 499, status: 'CANCELLED' },
  internal: { http: 500, status: 'INTERNAL' },
  unavailable: { http: 503, status: 'UNAVAILABLE' },
  'deadline-exceeded': { http: 504, status: 'DEADLINE_EXCEEDED' },
};

function findServiceAccountPath(functionsDir: string): string | null {
  const explicit = process.env.GOOGLE_APPLICATION_CREDENTIALS?.trim();
  if (explicit && fs.existsSync(explicit)) return explicit;

  const direct = path.join(functionsDir, 'serviceAccountKey.json');
  if (fs.existsSync(direct)) return direct;

  const entries = fs.readdirSync(functionsDir);
  const matched = entries.find(
    (name) =>
      name.endsWith('.json') &&
      (name.includes('firebase-adminsdk') || name.toLowerCase().includes('serviceaccount')),
  );
  return matched ? path.join(functionsDir, matched) : null;
}

function loadServiceAccount(functionsDir: string): ServiceAccount {
  const inlineJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim();
  if (inlineJson) {
    return JSON.parse(inlineJson) as ServiceAccount;
  }
  const keyPath = findServiceAccountPath(functionsDir);
  if (!keyPath) {
    throw new Error(
      'Missing Firebase Service Account JSON. Save it in functions/serviceAccountKey.json ' +
        'or set FIREBASE_SERVICE_ACCOUNT_JSON / GOOGLE_APPLICATION_CREDENTIALS.',
    );
  }
  return JSON.parse(fs.readFileSync(keyPath, 'utf8')) as ServiceAccount;
}

function ensureQrSigningSecret(functionsDir: string): void {
  const existingEnv = process.env.ATTENDANCE_QR_SIGNING_SECRET?.trim();
  if (existingEnv) {
    if (Buffer.byteLength(existingEnv, 'utf8') < 32) {
      throw new Error('ATTENDANCE_QR_SIGNING_SECRET must be at least 32 UTF-8 bytes.');
    }
    return;
  }

  const isProd = process.env.NODE_ENV === 'production';
  const secretFile = path.join(functionsDir, '.secret.local');
  if (!isProd && fs.existsSync(secretFile)) {
    const lines = fs.readFileSync(secretFile, 'utf8').split(/\r?\n/);
    for (const line of lines) {
      const idx = line.indexOf('=');
      if (idx > 0 && line.slice(0, idx).trim() === 'ATTENDANCE_QR_SIGNING_SECRET') {
        const value = line.slice(idx + 1).trim();
        if (Buffer.byteLength(value, 'utf8') >= 32) {
          process.env.ATTENDANCE_QR_SIGNING_SECRET = value;
          return;
        }
      }
    }
  }

  if (isProd) {
    throw new Error(
      'ATTENDANCE_QR_SIGNING_SECRET environment variable (min 32 bytes) is required in production.',
    );
  }

  const generated = randomBytes(32).toString('hex');
  process.env.ATTENDANCE_QR_SIGNING_SECRET = generated;
  try {
    fs.writeFileSync(secretFile, `ATTENDANCE_QR_SIGNING_SECRET=${generated}\n`, {
      encoding: 'utf8',
      mode: 0o600,
    });
  } catch {
    // Non-fatal on read-only containers in local dev; secret remains in process env.
  }
}

const DEFAULT_ALLOWED_ORIGINS = new Set([
  'https://smartumcportal.web.app',
  'https://smartumcportal.firebaseapp.com',
  'https://smartumc-2cdc4.web.app',
  'https://smartumc-2cdc4.firebaseapp.com',
]);

function isAllowedOrigin(origin: string | undefined): string | null {
  if (!origin) return null;
  const trimmed = origin.trim();
  if (DEFAULT_ALLOWED_ORIGINS.has(trimmed)) return trimmed;
  if (/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i.test(trimmed)) {
    return trimmed;
  }
  const extra = (process.env.ALLOWED_ORIGINS ?? '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  if (extra.includes(trimmed)) return trimmed;
  return null;
}

function setSecurityAndCorsHeaders(
  req: http.IncomingMessage,
  res: http.ServerResponse,
): void {
  const matchedOrigin = isAllowedOrigin(req.headers.origin);
  if (matchedOrigin) {
    res.setHeader('Access-Control-Allow-Origin', matchedOrigin);
    res.setHeader('Vary', 'Origin');
  }
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader(
    'Access-Control-Allow-Headers',
    'Authorization, Content-Type, Firebase-Instance-ID-Token, X-Firebase-AppCheck',
  );
  res.setHeader('Access-Control-Max-Age', '3600');
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'");
}

function sendJson(
  req: http.IncomingMessage,
  res: http.ServerResponse,
  statusCode: number,
  body: unknown,
): void {
  setSecurityAndCorsHeaders(req, res);
  res.statusCode = statusCode;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.end(JSON.stringify(body));
}

const MAX_CALLABLE_DEPTH = 20;
const BLOCKED_OBJECT_KEYS = new Set(['__proto__', 'constructor', 'prototype']);

function decodeCallableValue(value: unknown, depth = 0): unknown {
  if (depth > MAX_CALLABLE_DEPTH) {
    throw new HttpsError('invalid-argument', 'Request payload nesting depth exceeded.');
  }
  if (value === null || value === undefined || typeof value !== 'object') {
    return value;
  }
  if (Array.isArray(value)) {
    return value.map((item) => decodeCallableValue(item, depth + 1));
  }
  const obj = value as Record<string, unknown>;
  const protoType = obj['@type'];
  if (
    (protoType === 'type.googleapis.com/google.protobuf.Int64Value' ||
      protoType === 'type.googleapis.com/google.protobuf.UInt64Value') &&
    (typeof obj.value === 'string' || typeof obj.value === 'number')
  ) {
    const parsed = Number(obj.value);
    if (Number.isSafeInteger(parsed)) return parsed;
  }
  const decoded: Record<string, unknown> = Object.create(null);
  for (const [k, v] of Object.entries(obj)) {
    if (BLOCKED_OBJECT_KEYS.has(k)) continue;
    decoded[k] = decodeCallableValue(v, depth + 1);
  }
  return decoded;
}

class PayloadTooLargeError extends Error {
  constructor() {
    super('Request payload is too large.');
    this.name = 'PayloadTooLargeError';
  }
}

function readJsonBody(
  req: http.IncomingMessage,
  maxBytes: number = MAX_BODY_BYTES,
): Promise<Record<string, unknown>> {
  return new Promise((resolve, reject) => {
    let totalBytes = 0;
    let tooLarge = false;
    let settled = false;
    const hardAbortBytes = maxBytes * 2;
    const chunks: Buffer[] = [];

    const declaredLength = Number(req.headers['content-length']);
    if (Number.isFinite(declaredLength) && declaredLength > maxBytes) {
      tooLarge = true;
    }

    req.on('data', (chunk: Buffer) => {
      if (settled) return;
      totalBytes += chunk.length;
      if (tooLarge || totalBytes > maxBytes) {
        tooLarge = true;
        chunks.length = 0;
        // Abort malicious multi-megabyte streams beyond 2x cap; otherwise drain
        // silently without buffering so the client receives a clean HTTP 413 JSON.
        if (totalBytes > hardAbortBytes) {
          settled = true;
          reject(new PayloadTooLargeError());
          req.destroy();
        }
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      if (settled) return;
      settled = true;
      if (tooLarge) {
        reject(new PayloadTooLargeError());
        return;
      }
      if (chunks.length === 0) {
        resolve({});
        return;
      }
      try {
        const parsed = JSON.parse(Buffer.concat(chunks).toString('utf8'));
        if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
          resolve(parsed as Record<string, unknown>);
        } else {
          reject(new HttpsError('invalid-argument', 'Request body must be a JSON object.'));
        }
      } catch {
        reject(new HttpsError('invalid-argument', 'Malformed JSON body.'));
      }
    });
    req.on('error', (err) => {
      if (settled) return;
      settled = true;
      reject(err);
    });
  });
}

export interface CallableLike {
  run: (request: {
    data: unknown;
    auth?: { uid: string; token: Record<string, unknown> };
    rawRequest: http.IncomingMessage;
  }) => Promise<unknown>;
}

export function createSmartUmcServer(options: {
  projectId: string;
  callables: Record<string, CallableLike>;
  verifyIdToken: (token: string) => Promise<{ uid: string; [key: string]: unknown }>;
}): http.Server {
  const { projectId, callables, verifyIdToken } = options;

  const server = http.createServer(async (req, res) => {
    setSecurityAndCorsHeaders(req, res);

    if (req.method === 'OPTIONS') {
      res.statusCode = 204;
      res.end();
      return;
    }

    const rawUrl = req.url ?? '/';
    const pathname = rawUrl.split('?')[0].replace(/\/+$/, '') || '/';

    if (req.method === 'GET' && (pathname === '/' || pathname === '/health')) {
      sendJson(req, res, 200, {
        ok: true,
        projectId,
        functions: Object.keys(callables).length,
      });
      return;
    }

    if (req.method !== 'POST') {
      sendJson(req, res, 405, {
        error: { status: 'INVALID_ARGUMENT', message: 'Only POST callable requests are supported.' },
      });
      return;
    }

    const segments = pathname.split('/').filter(Boolean);
    const fnName = segments[segments.length - 1] ?? '';
    if (!fnName || !Object.prototype.hasOwnProperty.call(callables, fnName)) {
      sendJson(req, res, 404, {
        error: { status: 'NOT_FOUND', message: `Callable "${fnName}" was not found.` },
      });
      return;
    }

    try {
      const bodyLimit =
        fnName === 'upsertBulletin' ? MAX_BULLETIN_BODY_BYTES : MAX_BODY_BYTES;
      const body = await readJsonBody(req, bodyLimit);
      const rawData = Object.prototype.hasOwnProperty.call(body, 'data') ? body.data : body;
      const data = decodeCallableValue(rawData);

      let authContext: { uid: string; token: Record<string, unknown> } | undefined;
      const authHeader = req.headers.authorization;
      if (typeof authHeader === 'string' && authHeader.toLowerCase().startsWith('bearer ')) {
        const idToken = authHeader.slice(7).trim();
        if (idToken.length > 0) {
          try {
            const decoded = await verifyIdToken(idToken);
            authContext = {
              uid: decoded.uid,
              token: decoded as Record<string, unknown>,
            };
          } catch {
            sendJson(req, res, 401, {
              error: { status: 'UNAUTHENTICATED', message: 'Invalid or expired Firebase Auth token.' },
            });
            return;
          }
        }
      }

      const callable = callables[fnName];
      const result = await callable.run({
        data,
        auth: authContext,
        rawRequest: req,
      });
      sendJson(req, res, 200, { result: result ?? null });
    } catch (error) {
      if (error instanceof PayloadTooLargeError) {
        res.setHeader('Connection', 'close');
        sendJson(req, res, 413, {
          error: {
            status: 'INVALID_ARGUMENT',
            message: error.message,
          },
        });
        return;
      }
      if (error instanceof HttpsError) {
        const mapped = HTTP_STATUS_BY_CODE[error.code] ?? { http: 500, status: 'INTERNAL' };
        sendJson(req, res, mapped.http, {
          error: {
            status: mapped.status,
            message: error.message,
            ...(error.details !== undefined ? { details: error.details } : {}),
          },
        });
        return;
      }
      console.error(`[SmartUMC API] Unexpected error in ${fnName}:`, error);
      sendJson(req, res, 500, {
        error: { status: 'INTERNAL', message: 'An unexpected backend error occurred.' },
      });
    }
  });
  // Reverse-proxy safe timeouts (Render edge idle keep-alive is ~60s):
  // keepAliveTimeout < headersTimeout <= requestTimeout prevents 502 races.
  server.keepAliveTimeout = 65_000;
  server.headersTimeout = 66_000;
  server.requestTimeout = 70_000;
  return server;
}

if (require.main === module) {
  const functionsDir = path.resolve(__dirname, '..');
  ensureQrSigningSecret(functionsDir);
  const serviceAccount = loadServiceAccount(functionsDir);
  const projectId =
    (serviceAccount as { project_id?: string }).project_id ??
    serviceAccount.projectId ??
    process.env.GCLOUD_PROJECT ??
    'smartumc-2cdc4';

  if (getApps().length === 0) {
    initializeApp({
      credential: cert(serviceAccount),
      projectId,
    });
  }

  // Load all 28 exported callables AFTER Admin SDK initialization with real credentials.
  // eslint-disable-next-line @typescript-eslint/no-require-imports
  const exported = require('./index') as Record<string, unknown>;
  const callables: Record<string, CallableLike> = {};
  for (const [name, fn] of Object.entries(exported)) {
    if (fn && typeof (fn as CallableLike).run === 'function') {
      callables[name] = fn as CallableLike;
    }
  }

  const auth = getAuth();
  const port = Number(process.env.PORT || 8787);
  const host = process.env.HOST || '0.0.0.0';
  const server = createSmartUmcServer({
    projectId,
    callables,
    verifyIdToken: (token) => auth.verifyIdToken(token, true),
  });

  server.listen(port, host, () => {
    console.log(
      `SmartUMC API server ready on http://127.0.0.1:${port} -> Firebase project "${projectId}" (${Object.keys(callables).length} functions).`,
    );
  });

  // Graceful shutdown for zero-downtime rolling deploys & load-balancer draining.
  let shuttingDown = false;
  const shutdown = (signal: string) => {
    if (shuttingDown) return;
    shuttingDown = true;
    console.log(`[SmartUMC API] Received ${signal}; draining in-flight requests...`);
    server.close(() => {
      console.log('[SmartUMC API] Shutdown complete.');
      process.exit(0);
    });
    setTimeout(() => {
      console.error('[SmartUMC API] Forced exit after 10s drain timeout.');
      process.exit(1);
    }, 10_000).unref();
  };
  process.on('SIGTERM', () => shutdown('SIGTERM'));
  process.on('SIGINT', () => shutdown('SIGINT'));
}
