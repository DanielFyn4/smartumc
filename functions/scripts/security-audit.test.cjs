const test = require('node:test');
const assert = require('node:assert/strict');
const { HttpsError } = require('firebase-functions/v2/https');

const { createSmartUmcServer } = require('../lib/server');
const {
  normalizeMatricNumber,
  normalizeStaffId,
} = require('../lib/authentication');
const {
  buildLocationEvidence,
  createQrToken,
  indicatorForSubmission,
  validateQrToken,
} = require('../lib/attendance/domain');
const {
  checkStaffCaptchaRateLimit,
  extractClientIp,
  issueStaffLoginCaptcha,
  validateStaffLoginCaptcha,
} = require('../lib/auth/captcha');
const {
  canResetTargetRole,
  validateBulletinInput,
  validateCreateStudentInput,
  validateDeletePortalRecordInput,
  validateResetUserPasswordInput,
  validateUpdateStudentProfileInput,
} = require('../lib/admin/domain');

async function withServer(server, fn) {
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  try {
    await fn(`http://127.0.0.1:${port}`);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

test('SEC 1 (Injection, Path Traversal & Prototype Pollution): blocks NoSQL operators, SQLi identifiers, doc path traversal, and __proto__', async () => {
  // 1A. SQL injection & NoSQL operator payloads rejected by strict identifier normalization
  for (const badId of [
    "' OR 1=1 --",
    'admin; DROP TABLE users;--',
    '../users/superadmin',
    'a/b',
    { $ne: '' },
    { $gt: '' },
    ['D24316942'],
  ]) {
    assert.throws(() => normalizeMatricNumber(badId));
    assert.throws(() => normalizeStaffId(badId));
  }

  // 1B. Path traversal rejected on delete & password reset document IDs
  for (const traversal of ['../users/admin', 'courses/ITC1013', '../../auditLogs/1', { $ne: null }]) {
    assert.throws(() =>
      validateDeletePortalRecordInput({ entityType: 'course', recordId: traversal }),
    );
    assert.throws(() =>
      validateResetUserPasswordInput({ targetUid: traversal, newPassword: 'ValidPassword123!' }),
    );
  }

  // 1C. Prototype pollution stripped by createSmartUmcServer (Object.prototype stays clean)
  let capturedData = null;
  const server = createSmartUmcServer({
    projectId: 'smartumc-sec-local',
    verifyIdToken: async () => ({ uid: 'u1', role: 'admin', active: true }),
    callables: {
      inspect: {
        run: async (req) => {
          capturedData = req.data;
          return { ok: true };
        },
      },
    },
  });

  await withServer(server, async (base) => {
    const rawPayload =
      '{"data":{"safe":"ok","__proto__":{"polluted":true},"constructor":{"prototype":{"polluted":true}}}}';
    const res = await fetch(`${base}/inspect`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer tok' },
      body: rawPayload,
    });
    assert.equal(res.status, 200);
    assert.equal(({}).polluted, undefined);
    assert.equal(Object.prototype.polluted, undefined);
    assert.equal(capturedData.safe, 'ok');
    assert.equal(Object.prototype.hasOwnProperty.call(capturedData, '__proto__'), false);
    assert.equal(Object.prototype.hasOwnProperty.call(capturedData, 'constructor'), false);
  });
});

test('SEC 2 (Auth, Brute-Force & CAPTCHA): blocks tampered/expired/replayed CAPTCHA, enforces 5-attempt cap, rejects spoofed X-Forwarded-For', async () => {
  const secret = 'smartumc-security-audit-captcha-secret-32-bytes!';
  const now = Date.now();
  const challenge = issueStaffLoginCaptcha({ secret, nowMs: now, codeOverride: 'R8K2M' });

  // Wrong code
  assert.throws(
    () => validateStaffLoginCaptcha({ challengeToken: challenge.challengeToken, answer: 'ZZZZZ', secret, nowMs: now }),
    (e) => e instanceof HttpsError && e.code === 'permission-denied',
  );

  // Expired token (3m + 1ms)
  assert.throws(
    () => validateStaffLoginCaptcha({
      challengeToken: challenge.challengeToken,
      answer: 'R8K2M',
      secret,
      nowMs: now + 3 * 60 * 1000 + 1,
    }),
    (e) => e instanceof HttpsError && e.code === 'permission-denied',
  );

  // Tampered expiry in token payload
  const decoded = JSON.parse(Buffer.from(challenge.challengeToken, 'base64url').toString('utf8'));
  decoded.e = now + 999_999_999;
  const tamperedToken = Buffer.from(JSON.stringify(decoded), 'utf8').toString('base64url');
  assert.throws(
    () => validateStaffLoginCaptcha({ challengeToken: tamperedToken, answer: 'R8K2M', secret, nowMs: now }),
    (e) => e instanceof HttpsError && e.code === 'permission-denied',
  );

  // Valid once, replayed second time blocked
  assert.deepEqual(
    validateStaffLoginCaptcha({ challengeToken: challenge.challengeToken, answer: 'r8k2m', secret, nowMs: now }),
    { verified: true },
  );
  assert.throws(
    () => validateStaffLoginCaptcha({ challengeToken: challenge.challengeToken, answer: 'R8K2M', secret, nowMs: now }),
    (e) => e instanceof HttpsError && e.code === 'permission-denied',
  );

  // Spoofed leftmost X-Forwarded-For cannot evade rate limit
  assert.equal(
    extractClientIp({ headers: { 'x-forwarded-for': '8.8.8.8, 198.51.100.77' } }),
    '198.51.100.77',
  );

  // Rate limit strictly blocks 6th attempt within 60s
  const rateMap = new Map();
  for (let i = 0; i < 5; i++) {
    checkStaffCaptchaRateLimit(rateMap, '198.51.100.77', 5, now + i * 100);
  }
  assert.throws(
    () => checkStaffCaptchaRateLimit(rateMap, '198.51.100.77', 5, now + 600),
    (e) => e instanceof HttpsError && e.code === 'resource-exhausted',
  );
});

test('SEC 3 (Authorization Bypass & Privilege Escalation): enforces role reset matrix and protected entity delete allowlist', () => {
  // Password reset privilege hierarchy
  assert.equal(canResetTargetRole('super_admin', 'admin'), true);
  assert.equal(canResetTargetRole('super_admin', 'lecturer'), true);
  assert.equal(canResetTargetRole('super_admin', 'student'), true);
  assert.equal(canResetTargetRole('super_admin', 'super_admin'), false);
  assert.equal(canResetTargetRole('admin', 'student'), true);
  assert.equal(canResetTargetRole('admin', 'lecturer'), true);
  assert.equal(canResetTargetRole('admin', 'admin'), false);
  assert.equal(canResetTargetRole('admin', 'super_admin'), false);
  assert.equal(canResetTargetRole('lecturer', 'student'), false);
  assert.equal(canResetTargetRole('student', 'student'), false);

  // Protected collections cannot be deleted via deletePortalRecord
  for (const forbidden of ['users', 'user', 'auditLogs', 'auditLog', 'academicResults', 'enrollments', 'attendanceRecords', 'attendanceSessions']) {
    assert.throws(() =>
      validateDeletePortalRecordInput({ entityType: forbidden, recordId: 'any-id' }),
    );
  }
});

test('SEC 4 (QR Spoofing, Replay & Mock-GPS Tampering): rejects forged/expired/cross-session QR and downgrades mocked GPS to Yellow', () => {
  const secret = 'smartumc-security-audit-qr-signing-secret-32-bytes!';
  const t0 = 1_798_500_000_000;
  const qr = createQrToken('sess-A', 'dynamic', secret, t0);

  // Valid inside current 60s window
  assert.equal(validateQrToken(qr.token, 'sess-A', 'dynamic', secret, t0 + 5_000), true);

  // Replay after 60s expiry rejected
  assert.equal(validateQrToken(qr.token, 'sess-A', 'dynamic', secret, qr.validUntil + 1), false);

  // Cross-session reuse rejected
  assert.equal(validateQrToken(qr.token, 'sess-B', 'dynamic', secret, t0 + 5_000), false);

  // Mode downgrade (dynamic token used against static session) rejected
  assert.equal(validateQrToken(qr.token, 'sess-A', 'static', secret, t0 + 5_000), false);

  // Forged signature rejected
  const [payloadB64] = qr.token.split('.');
  assert.equal(validateQrToken(`${payloadB64}.forgedSignature123`, 'sess-A', 'dynamic', secret, t0 + 5_000), false);

  // Mocked/unreliable GPS never yields Green indicator (always Yellow)
  const mockEvidence = buildLocationEvidence(
    'physical',
    {
      status: 'unreliable',
      latitude: 4.7731,
      longitude: 100.9412,
      accuracyMeters: 12,
      capturedAt: t0,
    },
    t0 + 1000,
  );
  assert.equal(mockEvidence.reliability, 'reported_unreliable');
  assert.equal(indicatorForSubmission('physical', mockEvidence), 'yellow');

  // Out-of-bounds coordinates & forged future timestamps rejected
  assert.throws(() =>
    buildLocationEvidence(
      'physical',
      { status: 'captured', latitude: 95, longitude: 100, accuracyMeters: 5, capturedAt: t0 },
      t0,
    ),
  );
  assert.throws(() =>
    buildLocationEvidence(
      'physical',
      { status: 'captured', latitude: 4.77, longitude: 100.94, accuracyMeters: 5, capturedAt: t0 + 10 * 60 * 1000 },
      t0,
    ),
  );
  // Online mode rejects physical GPS coordinates
  assert.throws(() =>
    buildLocationEvidence(
      'online',
      { status: 'captured', latitude: 4.77, longitude: 100.94, accuracyMeters: 5, capturedAt: t0 },
      t0,
    ),
  );
});

test('SEC 5 (File Upload MIME / Magic-Byte Spoofing & XSS Data URLs): rejects spoofed PDF/JPEG, external URLs, and SVG XSS', () => {
  const htmlAsBase64 = Buffer.from('<script>alert(1)</script>').toString('base64');
  const pngHeaderBase64 = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00]).toString('base64');

  const baseBulletin = {
    title: 'Security Test Bulletin',
    authorLabel: 'USAS',
    body: 'Body text.',
    category: 'university',
    audience: 'all_students',
    status: 'published',
    publishDate: '2026-12-29',
  };

  // HTML disguised as PDF rejected by magic bytes
  assert.throws(() =>
    validateBulletinInput({
      ...baseBulletin,
      attachment: { fileName: 'evil.pdf', mimeType: 'application/pdf', dataBase64: htmlAsBase64 },
    }),
  );

  // PNG disguised as JPEG rejected by magic bytes
  assert.throws(() =>
    validateBulletinInput({
      ...baseBulletin,
      attachment: { fileName: 'fake.jpg', mimeType: 'image/jpeg', dataBase64: pngHeaderBase64 },
    }),
  );

  // External URL attachment rejected
  assert.throws(() =>
    validateBulletinInput({
      ...baseBulletin,
      attachment: { fileName: 'link.pdf', mimeType: 'application/pdf', externalUrl: 'https://evil.example/a.pdf' },
    }),
  );

  // SVG XSS avatar rejected
  assert.throws(() =>
    validateCreateStudentInput({
      displayName: 'Test Student',
      matricNumber: 'D24319999',
      password: 'DemoPassword123!',
      avatarDataUrl: `data:image/svg+xml;base64,${htmlAsBase64}`,
    }),
  );

  // HTML disguised as data:image/png;base64 MUST be rejected by binary magic-byte validation
  assert.throws(() =>
    validateUpdateStudentProfileInput({
      studentUid: 'stu-1',
      avatarDataUrl: `data:image/png;base64,${htmlAsBase64}`,
    }),
  );

  // Valid PNG magic-byte avatar MUST still be accepted
  const validAvatar = validateUpdateStudentProfileInput({
    studentUid: 'stu-1',
    avatarDataUrl: `data:image/png;base64,${pngHeaderBase64}`,
  });
  assert.equal(validAvatar.fields.avatarDataUrl, `data:image/png;base64,${pngHeaderBase64}`);
});

test('SEC 6 (HTTP Headers, CORS & Error Disclosure): enforces strict CORS allowlist, security headers, and suppresses internal stack traces', async () => {
  const server = createSmartUmcServer({
    projectId: 'smartumc-sec-local',
    verifyIdToken: async () => {
      throw new Error('invalid token');
    },
    callables: {
      crasher: {
        run: async () => {
          throw new Error('SENSITIVE_DB_CONNECTION_STRING_LEAK');
        },
      },
    },
  });

  await withServer(server, async (base) => {
    // Disallowed origin gets no CORS header
    const evilCors = await fetch(`${base}/health`, {
      headers: { Origin: 'https://phishing.smartumcportal.web.app.evil.com' },
    });
    assert.equal(evilCors.headers.get('access-control-allow-origin'), null);
    assert.equal(evilCors.headers.get('x-frame-options'), 'DENY');
    assert.equal(evilCors.headers.get('x-content-type-options'), 'nosniff');
    assert.equal(evilCors.headers.get('referrer-policy'), 'no-referrer');
    assert.equal(evilCors.headers.get('cache-control'), 'no-store');

    // Invalid Bearer token gets 401
    const badAuth = await fetch(`${base}/crasher`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer forged.jwt.token' },
      body: JSON.stringify({ data: {} }),
    });
    assert.equal(badAuth.status, 401);

    // Internal unhandled exception hides sensitive message/stack trace
    const crashRes = await fetch(`${base}/crasher`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ data: {} }),
    });
    assert.equal(crashRes.status, 500);
    const crashJson = await crashRes.json();
    assert.equal(crashJson.error.message, 'An unexpected backend error occurred.');
    assert.equal(JSON.stringify(crashJson).includes('SENSITIVE_DB_CONNECTION_STRING_LEAK'), false);
  });
});

test('SEC 7 (Persistent Rate-Limit & Nonce Store — F02): enforces 5-attempt lockout and single-use nonces across process resets', async () => {
  const {
    createSharedBackingMap,
    createPersistentTestRateLimitStore,
  } = require('../lib/auth/rateLimit');
  const { validateStaffLoginCaptchaAsync } = require('../lib/auth/captcha');

  const backing = createSharedBackingMap();
  const instanceA = createPersistentTestRateLimitStore(backing);
  const now = 1_800_000_000_000;

  // 1. Rate-limit window allows 5 requests, blocks 6th across instance restart
  for (let i = 0; i < 5; i++) {
    await instanceA.consumeRateLimit({
      bucket: 'captcha_verify',
      key: '198.51.100.42',
      maxRequests: 5,
      windowMs: 60_000,
      nowMs: now + i * 500,
    });
  }
  const instanceB = createPersistentTestRateLimitStore(backing);
  await assert.rejects(
    () =>
      instanceB.consumeRateLimit({
        bucket: 'captcha_verify',
        key: '198.51.100.42',
        maxRequests: 5,
        windowMs: 60_000,
        nowMs: now + 3_000,
      }),
    (err) => err instanceof HttpsError && err.code === 'resource-exhausted',
  );

  // 2. Lockout counter persists across restart and expires after window
  for (let i = 0; i < 5; i++) {
    await instanceA.recordLoginFailure({
      scope: 'identity',
      key: 'lec001@staff.smartumc.invalid',
      maxAttempts: 5,
      windowMs: 60_000,
      lockoutMs: 60_000,
      nowMs: now + i * 1_000,
    });
  }
  const lockAfterRestart = await instanceB.getLockoutState({
    scope: 'identity',
    key: 'lec001@staff.smartumc.invalid',
    nowMs: now + 10_000,
  });
  assert.equal(lockAfterRestart.locked, true);
  assert.ok(lockAfterRestart.retryAfterSec >= 50);

  const lockAfterExpiry = await instanceB.getLockoutState({
    scope: 'identity',
    key: 'lec001@staff.smartumc.invalid',
    nowMs: now + 70_000,
  });
  assert.equal(lockAfterExpiry.locked, false);

  // 3. Single-use CAPTCHA nonce persists across restart
  const secret = 'smartumc-security-audit-captcha-secret-32-bytes!';
  const challenge = issueStaffLoginCaptcha({ secret, nowMs: now, codeOverride: 'K7M3P' });
  const first = await validateStaffLoginCaptchaAsync({
    challengeToken: challenge.challengeToken,
    answer: 'K7M3P',
    store: instanceA,
    secret,
    nowMs: now + 1_000,
  });
  assert.deepEqual(first, { verified: true });

  await assert.rejects(
    () =>
      validateStaffLoginCaptchaAsync({
        challengeToken: challenge.challengeToken,
        answer: 'K7M3P',
        store: instanceB,
        secret,
        nowMs: now + 2_000,
      }),
    (err) => err instanceof HttpsError && err.code === 'permission-denied',
  );
});

test('SEC 8 (Server-Side staffSignIn — F01 + F02): enforces CAPTCHA, persistent 5-attempt lockout, server-side audit logging, and custom-token minting', async () => {
  const {
    createSharedBackingMap,
    createPersistentTestRateLimitStore,
  } = require('../lib/auth/rateLimit');
  const { executeStaffSignIn } = require('../lib/auth/staffSignIn');

  const backing = createSharedBackingMap();
  const secret = 'smartumc-security-audit-captcha-secret-32-bytes!';
  const now = 1_800_000_000_000;
  const auditEvents = [];
  let verifyPasswordCalls = 0;

  const makeDeps = (store, passwordOk = false, role = 'lecturer', disabled = false) => ({
    store,
    captchaSecret: secret,
    nowMs: now + 1_000,
    verifyPassword: async () => {
      verifyPasswordCalls++;
      return passwordOk ? { localId: 'staff-uid-1' } : null;
    },
    getAuthUser: async () => ({
      uid: 'staff-uid-1',
      disabled,
      customClaims: { role, active: !disabled },
    }),
    getUserProfile: async () => ({
      role,
      status: disabled ? 'inactive' : 'active',
    }),
    createCustomToken: async (uid, claims) => `custom-token:${uid}:${claims.role}`,
    recordFailedAudit: async (entry) => {
      auditEvents.push(entry);
    },
  });

  // 1. Invalid CAPTCHA fails before password check and only counts against IP (never locks out target identity from another IP)
  const storeA = createPersistentTestRateLimitStore(backing);
  for (let i = 0; i < 5; i++) {
    const badChallenge = issueStaffLoginCaptcha({ secret, nowMs: now, codeOverride: 'B4N6Q' });
    await assert.rejects(
      () =>
        executeStaffSignIn(
          {
            identifier: 'LEC001',
            password: 'WrongPassword1!',
            challengeToken: badChallenge.challengeToken,
            captchaAnswer: 'ZZZZZ',
            clientIp: '198.51.100.200',
          },
          makeDeps(storeA, true),
        ),
      (err) =>
        err instanceof HttpsError &&
        (i < 4 ? err.code === 'permission-denied' : err.code === 'resource-exhausted'),
    );
  }
  assert.equal(verifyPasswordCalls, 0);
  const lecIdLockAfterBadCaptcha = await storeA.getLockoutState({
    scope: 'identity',
    key: 'lec001@staff.smartumc.invalid',
    nowMs: now + 1_000,
  });
  assert.equal(lecIdLockAfterBadCaptcha.locked, false);

  // 2. 5 wrong-password attempts from a clean IP trigger 5/5 lockout and log server-side auth_login_failed
  for (let i = 0; i < 5; i++) {
    const ch = issueStaffLoginCaptcha({ secret, nowMs: now, codeOverride: 'C5P7R' });
    await assert.rejects(
      () =>
        executeStaffSignIn(
          {
            identifier: 'LEC001',
            password: 'WrongPassword1!',
            challengeToken: ch.challengeToken,
            captchaAnswer: 'C5P7R',
            clientIp: '198.51.100.10',
          },
          makeDeps(storeA, false),
        ),
      (err) =>
        err instanceof HttpsError &&
        (i < 4 ? err.code === 'unauthenticated' : err.code === 'resource-exhausted'),
    );
  }
  assert.equal(verifyPasswordCalls, 5);
  assert.equal(auditEvents.length, 5);
  assert.equal(auditEvents[0].action, 'auth_login_failed');

  // 3. Simulated process restart (fresh store over same backing) stays locked out BEFORE password check
  const storeB = createPersistentTestRateLimitStore(backing);
  const lockedCh = issueStaffLoginCaptcha({ secret, nowMs: now, codeOverride: 'D6Q8S' });
  await assert.rejects(
    () =>
      executeStaffSignIn(
        {
          identifier: 'LEC001',
          password: 'CorrectPassword1!',
          challengeToken: lockedCh.challengeToken,
          captchaAnswer: 'D6Q8S',
          clientIp: '198.51.100.10',
        },
        makeDeps(storeB, true),
      ),
    (err) =>
      err instanceof HttpsError &&
      err.code === 'resource-exhausted' &&
      typeof err.details?.retryAfterSec === 'number' &&
      err.details.retryAfterSec > 0,
  );
  assert.equal(verifyPasswordCalls, 5);

  // 4. Valid login on clean IP + identity mints custom token and clears identity failures
  const cleanCh = issueStaffLoginCaptcha({ secret, nowMs: now, codeOverride: 'F7R9T' });
  const result = await executeStaffSignIn(
    {
      identifier: 'ADMIN01',
      password: 'ValidPassword123!',
      challengeToken: cleanCh.challengeToken,
      captchaAnswer: 'F7R9T',
      clientIp: '198.51.100.99',
    },
    makeDeps(storeB, true, 'admin', false),
  );
  assert.deepEqual(result, {
    customToken: 'custom-token:staff-uid-1:admin',
    uid: 'staff-uid-1',
    role: 'admin',
  });

  // 5. Student account cannot sign into staff portal
  const studentCh = issueStaffLoginCaptcha({ secret, nowMs: now, codeOverride: 'H8S2W' });
  await assert.rejects(
    () =>
      executeStaffSignIn(
        {
          identifier: 'D24316942@students.smartumc.invalid',
          password: 'ValidPassword123!',
          challengeToken: studentCh.challengeToken,
          captchaAnswer: 'H8S2W',
          clientIp: '198.51.100.88',
        },
        makeDeps(storeB, true, 'student', false),
      ),
    (err) => err instanceof HttpsError && err.code === 'unauthenticated',
  );
});

test('SEC 9 (Authenticated-Only Audit Logging — F03): rejects unauthenticated recordAdminAuthEvent including login_failed', async () => {
  const { recordAdminAuthEvent } = require('../lib/index');
  await assert.rejects(
    () =>
      recordAdminAuthEvent.run({
        data: {
          eventType: 'login_failed',
          identifier: 'FORGED_ADMIN_ID',
          reasonCode: 'invalid_credentials',
        },
        auth: undefined,
        rawRequest: { headers: {} },
      }),
    (err) => err instanceof HttpsError && err.code === 'unauthenticated',
  );
});

test('SEC 10 (Grading Governance RBAC): rejects unauthenticated callers on all new grading lock, unlock, mark-entry, and publish callables', async () => {
  const {
    listGradeUnlockRequests,
    publishAcademicResults,
    requestGradeUnlock,
    resolveGradeUnlockRequest,
    setGradeLockConfig,
    upsertLecturerMarkEntry,
  } = require('../lib/index');

  for (const fn of [
    upsertLecturerMarkEntry,
    requestGradeUnlock,
    setGradeLockConfig,
    listGradeUnlockRequests,
    resolveGradeUnlockRequest,
    publishAcademicResults,
  ]) {
    await assert.rejects(
      () => fn.run({ data: {}, auth: undefined, rawRequest: { headers: {} } }),
      (err) => err instanceof HttpsError && err.code === 'unauthenticated',
    );
  }
});
