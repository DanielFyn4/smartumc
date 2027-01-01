import { createHmac, randomBytes, randomInt, timingSafeEqual } from 'node:crypto';
import { deflateSync } from 'node:zlib';

import { HttpsError, onCall } from 'firebase-functions/v2/https';

import {
  SecurityRateLimitStore,
  createFirestoreSecurityRateLimitStore,
} from './rateLimit';

// Unambiguous uppercase alphanumeric set (excludes 0/O, 1/I/L).
export const CAPTCHA_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const CAPTCHA_LENGTH = 5;
const CAPTCHA_TTL_MS = 3 * 60 * 1000; // 3 minutes
const MAX_USED_NONCES = 5000;
export const MAX_RATE_TRACKED_IPS = 5000;
const RATE_WINDOW_MS = 60 * 1000;
const MAX_CREATE_PER_MIN = 20;
const MAX_VERIFY_PER_MIN = 5;

// Crisp 5x7 bitmap font for CAPTCHA_ALPHABET characters.
export const FONT_5X7: Record<string, string[]> = {
  A: ['01110', '10001', '10001', '11111', '10001', '10001', '10001'],
  B: ['11110', '10001', '10001', '11110', '10001', '10001', '11110'],
  C: ['01110', '10001', '10000', '10000', '10000', '10001', '01110'],
  D: ['11100', '10010', '10001', '10001', '10001', '10010', '11100'],
  E: ['11111', '10000', '10000', '11110', '10000', '10000', '11111'],
  F: ['11111', '10000', '10000', '11110', '10000', '10000', '10000'],
  G: ['01110', '10001', '10000', '10111', '10001', '10001', '01111'],
  H: ['10001', '10001', '10001', '11111', '10001', '10001', '10001'],
  J: ['00111', '00010', '00010', '00010', '10010', '10010', '01100'],
  K: ['10001', '10010', '10100', '11000', '10100', '10010', '10001'],
  M: ['10001', '11011', '10101', '10101', '10001', '10001', '10001'],
  N: ['10001', '11001', '10101', '10011', '10001', '10001', '10001'],
  P: ['11110', '10001', '10001', '11110', '10000', '10000', '10000'],
  Q: ['01110', '10001', '10001', '10001', '10101', '10010', '01101'],
  R: ['11110', '10001', '10001', '11110', '10100', '10010', '10001'],
  S: ['01111', '10000', '10000', '01110', '00001', '00001', '11110'],
  T: ['11111', '00100', '00100', '00100', '00100', '00100', '00100'],
  U: ['10001', '10001', '10001', '10001', '10001', '10001', '01110'],
  V: ['10001', '10001', '10001', '10001', '10001', '01010', '00100'],
  W: ['10001', '10001', '10001', '10101', '10101', '11011', '10001'],
  X: ['10001', '10001', '01010', '00100', '01010', '10001', '10001'],
  Y: ['10001', '10001', '01010', '00100', '00100', '00100', '00100'],
  Z: ['11111', '00001', '00010', '00100', '01000', '10000', '11111'],
  '2': ['01110', '10001', '00001', '00110', '01000', '10000', '11111'],
  '3': ['11110', '00001', '00001', '01110', '00001', '00001', '11110'],
  '4': ['00010', '00110', '01010', '10010', '11111', '00010', '00010'],
  '5': ['11111', '10000', '11110', '00001', '00001', '10001', '01110'],
  '6': ['01110', '10000', '11110', '10001', '10001', '10001', '01110'],
  '7': ['11111', '00001', '00010', '00100', '01000', '01000', '01000'],
  '8': ['01110', '10001', '10001', '01110', '10001', '10001', '01110'],
  '9': ['01110', '10001', '10001', '01111', '00001', '00010', '01100'],
};

const CRC_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) {
      c = (c & 1) !== 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    }
    table[n] = c >>> 0;
  }
  return table;
})();

function crc32(buf: Buffer): number {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) >>> 0;
}

function pngChunk(type: string, data: Buffer): Buffer {
  const typeBuf = Buffer.from(type, 'ascii');
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const crcBuf = Buffer.alloc(4);
  crcBuf.writeUInt32BE(crc32(Buffer.concat([typeBuf, data])), 0);
  return Buffer.concat([len, typeBuf, data, crcBuf]);
}

function encodeRgbPng(width: number, height: number, rgb: Uint8Array): Buffer {
  const rowSize = width * 3 + 1;
  const raw = Buffer.alloc(rowSize * height);
  for (let y = 0; y < height; y++) {
    raw[y * rowSize] = 0; // filter type None
    raw.set(rgb.subarray(y * width * 3, (y + 1) * width * 3), y * rowSize + 1);
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 2; // RGB
  ihdr[10] = 0;
  ihdr[11] = 0;
  ihdr[12] = 0;

  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    pngChunk('IHDR', ihdr),
    pngChunk('IDAT', deflateSync(raw, { level: 6 })),
    pngChunk('IEND', Buffer.alloc(0)),
  ]);
}

/**
 * Renders a crisp, human-readable but bot-resistant distorted PNG CAPTCHA
 * using pure Node.js (zero native/external dependencies).
 */
export function renderCaptchaPng(code: string): Buffer {
  const width = 184;
  const height = 56;
  const rgb = new Uint8Array(width * height * 3);

  // Subtle light slate-blue gradient background
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const idx = (y * width + x) * 3;
      const wave = Math.sin(x * 0.08 + y * 0.12) * 4;
      rgb[idx] = Math.max(0, Math.min(255, Math.round(241 + wave)));
      rgb[idx + 1] = Math.max(0, Math.min(255, Math.round(246 + wave)));
      rgb[idx + 2] = Math.max(0, Math.min(255, Math.round(252 + wave)));
    }
  }

  function setPixel(x: number, y: number, r: number, g: number, b: number): void {
    const ix = Math.round(x);
    const iy = Math.round(y);
    if (ix < 0 || ix >= width || iy < 0 || iy >= height) return;
    const idx = (iy * width + ix) * 3;
    rgb[idx] = r;
    rgb[idx + 1] = g;
    rgb[idx + 2] = b;
  }

  // Subtle diagonal interference lines
  for (let l = 0; l < 4; l++) {
    const yStart = randomInt(6, height - 6);
    const yEnd = randomInt(6, height - 6);
    const lr = 175 + randomInt(0, 35);
    const lg = 195 + randomInt(0, 30);
    const lb = 218 + randomInt(0, 25);
    for (let x = 0; x < width; x++) {
      const y = yStart + ((yEnd - yStart) * x) / width + Math.sin(x * 0.09 + l) * 2.5;
      setPixel(x, y, lr, lg, lb);
      setPixel(x, y + 1, lr, lg, lb);
    }
  }

  // Draw each character with slight rotation & vertical jitter
  const palette: Array<[number, number, number]> = [
    [15, 41, 74],   // Navy
    [26, 110, 191], // Primary blue
    [15, 118, 110], // Teal
    [30, 58, 138],  // Deep blue
    [51, 65, 85],   // Slate
  ];

  const scale = 4;
  const charStep = 31;
  const startX = 16;

  for (let i = 0; i < code.length; i++) {
    const ch = code[i];
    const glyph = FONT_5X7[ch];
    if (!glyph) {
      throw new Error(`Missing CAPTCHA bitmap glyph for character "${ch}".`);
    }
    const [cr, cg, cb] = palette[(i + randomInt(0, palette.length)) % palette.length];
    const angle = (randomInt(-14, 15) * Math.PI) / 180;
    const cos = Math.cos(angle);
    const sin = Math.sin(angle);
    const baseX = startX + i * charStep + randomInt(-2, 3);
    const baseY = 14 + randomInt(-4, 5);
    const cx = 2.5 * scale;
    const cy = 3.5 * scale;

    for (let gy = 0; gy < 7; gy++) {
      for (let gx = 0; gx < 5; gx++) {
        if (glyph[gy][gx] !== '1') continue;
        for (let sy = 0; sy < scale; sy++) {
          for (let sx = 0; sx < scale; sx++) {
            const px = gx * scale + sx - cx;
            const py = gy * scale + sy - cy;
            const rx = px * cos - py * sin + baseX + cx;
            const ry = px * sin + py * cos + baseY + cy;
            setPixel(rx, ry, cr, cg, cb);
          }
        }
      }
    }
  }

  // Light noise speckles
  for (let d = 0; d < 65; d++) {
    setPixel(
      randomInt(2, width - 2),
      randomInt(2, height - 2),
      150 + randomInt(0, 55),
      170 + randomInt(0, 50),
      195 + randomInt(0, 45),
    );
  }

  return encodeRgbPng(width, height, rgb);
}

function getSigningSecret(): string {
  const secret =
    process.env.CAPTCHA_SIGNING_SECRET?.trim() ||
    process.env.ATTENDANCE_QR_SIGNING_SECRET?.trim() ||
    '';
  if (Buffer.byteLength(secret, 'utf8') >= 32) {
    return secret;
  }
  if (process.env.NODE_ENV === 'production') {
    throw new HttpsError(
      'failed-precondition',
      'CAPTCHA signing secret is not configured on the server.',
    );
  }
  return 'smartumc-local-dev-captcha-secret-minimum-32-bytes!';
}

function signCaptcha(nonce: string, expiresAtMs: number, normalizedCode: string, secret: string): string {
  return createHmac('sha256', secret)
    .update(`smartumc-captcha:v1:${nonce}:${expiresAtMs}:${normalizedCode}`)
    .digest('base64url');
}

const usedNonces = new Map<string, number>();
const defaultRateLimitStore = createFirestoreSecurityRateLimitStore();

function evictExpiredNonces(nowMs: number): void {
  if (usedNonces.size < MAX_USED_NONCES / 2) return;
  for (const [k, exp] of usedNonces) {
    if (exp <= nowMs) usedNonces.delete(k);
  }
  if (usedNonces.size >= MAX_USED_NONCES) {
    const excess = usedNonces.size - Math.floor(MAX_USED_NONCES / 2);
    let removed = 0;
    for (const k of usedNonces.keys()) {
      usedNonces.delete(k);
      removed++;
      if (removed >= excess) break;
    }
  }
}

export function checkStaffCaptchaRateLimit(
  map: Map<string, number[]>,
  ip: string,
  maxPerMin: number,
  nowMs: number,
): void {
  const cutoff = nowMs - RATE_WINDOW_MS;
  const recent = (map.get(ip) ?? []).filter((t) => t > cutoff);
  if (recent.length >= maxPerMin) {
    const oldestActive = recent[0] ?? nowMs;
    const retryAfterSec = Math.max(
      1,
      Math.ceil((oldestActive + RATE_WINDOW_MS - nowMs) / 1000),
    );
    throw new HttpsError(
      'resource-exhausted',
      `Too many login attempts (${maxPerMin}/${maxPerMin}). Please wait ${retryAfterSec}s before trying again.`,
    );
  }
  recent.push(nowMs);
  // Refresh insertion order for FIFO/LRU eviction when enforcing memory ceiling.
  map.delete(ip);
  map.set(ip, recent);
  if (map.size > 1000) {
    for (const [k, list] of map) {
      if (list.every((t) => t <= cutoff)) map.delete(k);
    }
  }
  if (map.size > MAX_RATE_TRACKED_IPS) {
    const excess = map.size - MAX_RATE_TRACKED_IPS;
    let removed = 0;
    for (const k of map.keys()) {
      map.delete(k);
      removed++;
      if (removed >= excess) break;
    }
  }
}

export function extractClientIp(rawRequest: unknown): string {
  if (!rawRequest || typeof rawRequest !== 'object') return 'unknown';
  const req = rawRequest as { headers?: Record<string, string | string[] | undefined>; socket?: { remoteAddress?: string } };
  const rawForwarded = req.headers?.['x-forwarded-for'];
  const forwarded = Array.isArray(rawForwarded) ? rawForwarded.join(',') : rawForwarded;
  if (typeof forwarded === 'string' && forwarded.trim().length > 0) {
    // Behind a trusted single-hop reverse proxy (Render / Cloud Run), the true
    // client IP is appended on the right; taking the rightmost entry prevents
    // client-side X-Forwarded-For spoofing from bypassing per-IP rate limits.
    const parts = forwarded
      .split(',')
      .map((s) => s.trim())
      .filter(Boolean);
    if (parts.length > 0) {
      return parts[parts.length - 1];
    }
  }
  return req.socket?.remoteAddress ?? 'unknown';
}

export interface CaptchaChallengeResult {
  challengeToken: string;
  imageDataUrl: string;
  expiresAtMs: number;
}

export function issueStaffLoginCaptcha(options?: {
  nowMs?: number;
  secret?: string;
  codeOverride?: string;
}): CaptchaChallengeResult {
  const nowMs = options?.nowMs ?? Date.now();
  const secret = options?.secret ?? getSigningSecret();
  let code = options?.codeOverride?.trim().toUpperCase() ?? '';
  if (code.length !== CAPTCHA_LENGTH) {
    code = '';
    for (let i = 0; i < CAPTCHA_LENGTH; i++) {
      code += CAPTCHA_ALPHABET[randomInt(0, CAPTCHA_ALPHABET.length)];
    }
  }
  const nonce = randomBytes(16).toString('base64url');
  const expiresAtMs = nowMs + CAPTCHA_TTL_MS;
  const sig = signCaptcha(nonce, expiresAtMs, code, secret);
  const challengeToken = Buffer.from(
    JSON.stringify({ n: nonce, e: expiresAtMs, s: sig }),
    'utf8',
  ).toString('base64url');
  const pngBuffer = renderCaptchaPng(code);
  return {
    challengeToken,
    imageDataUrl: `data:image/png;base64,${pngBuffer.toString('base64')}`,
    expiresAtMs,
  };
}

export function validateStaffLoginCaptcha(options: {
  challengeToken: unknown;
  answer: unknown;
  nowMs?: number;
  secret?: string;
}): { verified: true } {
  const nowMs = options.nowMs ?? Date.now();
  const secret = options.secret ?? getSigningSecret();
  evictExpiredNonces(nowMs);

  const tokenStr = typeof options.challengeToken === 'string' ? options.challengeToken.trim() : '';
  const answerStr = typeof options.answer === 'string' ? options.answer.trim().toUpperCase() : '';
  if (!tokenStr || tokenStr.length > 512 || answerStr.length !== CAPTCHA_LENGTH) {
    throw new HttpsError('permission-denied', 'Invalid or expired security verification code.');
  }

  let parsed: { n?: unknown; e?: unknown; s?: unknown };
  try {
    parsed = JSON.parse(Buffer.from(tokenStr, 'base64url').toString('utf8')) as {
      n?: unknown;
      e?: unknown;
      s?: unknown;
    };
  } catch {
    throw new HttpsError('permission-denied', 'Invalid or expired security verification code.');
  }

  const nonce = typeof parsed.n === 'string' ? parsed.n : '';
  const expiresAtMs = typeof parsed.e === 'number' ? parsed.e : 0;
  const sig = typeof parsed.s === 'string' ? parsed.s : '';
  if (!nonce || !sig || !Number.isFinite(expiresAtMs) || expiresAtMs <= nowMs) {
    throw new HttpsError('permission-denied', 'Security verification code has expired. Please refresh.');
  }

  if (usedNonces.has(nonce)) {
    throw new HttpsError('permission-denied', 'Security verification code has already been used.');
  }

  const expectedSig = signCaptcha(nonce, expiresAtMs, answerStr, secret);
  const sigBuf = Buffer.from(sig, 'utf8');
  const expectedBuf = Buffer.from(expectedSig, 'utf8');
  if (sigBuf.length !== expectedBuf.length || !timingSafeEqual(sigBuf, expectedBuf)) {
    throw new HttpsError('permission-denied', 'Incorrect security verification code.');
  }

  // Single-use nonce prevents replay attacks.
  usedNonces.set(nonce, expiresAtMs);
  return { verified: true };
}

export async function validateStaffLoginCaptchaAsync(options: {
  challengeToken: unknown;
  answer: unknown;
  store?: SecurityRateLimitStore;
  nowMs?: number;
  secret?: string;
}): Promise<{ verified: true }> {
  const nowMs = options.nowMs ?? Date.now();
  const secret = options.secret ?? getSigningSecret();
  const store = options.store ?? defaultRateLimitStore;

  const tokenStr = typeof options.challengeToken === 'string' ? options.challengeToken.trim() : '';
  const answerStr = typeof options.answer === 'string' ? options.answer.trim().toUpperCase() : '';
  if (!tokenStr || tokenStr.length > 512 || answerStr.length !== CAPTCHA_LENGTH) {
    throw new HttpsError('permission-denied', 'Invalid or expired security verification code.');
  }

  let parsed: { n?: unknown; e?: unknown; s?: unknown };
  try {
    parsed = JSON.parse(Buffer.from(tokenStr, 'base64url').toString('utf8')) as {
      n?: unknown;
      e?: unknown;
      s?: unknown;
    };
  } catch {
    throw new HttpsError('permission-denied', 'Invalid or expired security verification code.');
  }

  const nonce = typeof parsed.n === 'string' ? parsed.n : '';
  const expiresAtMs = typeof parsed.e === 'number' ? parsed.e : 0;
  const sig = typeof parsed.s === 'string' ? parsed.s : '';
  if (!nonce || !sig || !Number.isFinite(expiresAtMs) || expiresAtMs <= nowMs) {
    throw new HttpsError('permission-denied', 'Security verification code has expired. Please refresh.');
  }

  const expectedSig = signCaptcha(nonce, expiresAtMs, answerStr, secret);
  const sigBuf = Buffer.from(sig, 'utf8');
  const expectedBuf = Buffer.from(expectedSig, 'utf8');
  if (sigBuf.length !== expectedBuf.length || !timingSafeEqual(sigBuf, expectedBuf)) {
    throw new HttpsError('permission-denied', 'Incorrect security verification code.');
  }

  const consumed = await store.consumeNonce({ nonce, expiresAtMs, nowMs });
  if (!consumed) {
    throw new HttpsError('permission-denied', 'Security verification code has already been used.');
  }

  return { verified: true };
}

export const createStaffLoginCaptcha = onCall(async (request) => {
  const ip = extractClientIp(request.rawRequest);
  await defaultRateLimitStore.consumeRateLimit({
    bucket: 'captcha_create',
    key: ip,
    maxRequests: MAX_CREATE_PER_MIN,
    windowMs: RATE_WINDOW_MS,
  });
  return issueStaffLoginCaptcha();
});

export const verifyStaffLoginCaptcha = onCall(async (request) => {
  const ip = extractClientIp(request.rawRequest);
  await defaultRateLimitStore.consumeRateLimit({
    bucket: 'captcha_verify',
    key: ip,
    maxRequests: MAX_VERIFY_PER_MIN,
    windowMs: RATE_WINDOW_MS,
  });
  const payload =
    request.data && typeof request.data === 'object'
      ? (request.data as Record<string, unknown>)
      : {};
  return validateStaffLoginCaptchaAsync({
    challengeToken: payload.challengeToken,
    answer: payload.answer,
    store: defaultRateLimitStore,
  });
});
