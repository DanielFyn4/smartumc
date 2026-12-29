const test = require('node:test');
const assert = require('node:assert/strict');
const { performance } = require('node:perf_hooks');
const { HttpsError } = require('firebase-functions/v2/https');

const { createSmartUmcServer } = require('../lib/server');
const { createQrToken, validateQrToken } = require('../lib/attendance/domain');
const {
  CAPTCHA_ALPHABET,
  MAX_RATE_TRACKED_IPS,
  checkStaffCaptchaRateLimit,
  extractClientIp,
  issueStaffLoginCaptcha,
  validateStaffLoginCaptcha,
} = require('../lib/auth/captcha');
const {
  calculateUsasGradeFromMark,
  detectScheduleConflicts,
  validateBulletinInput,
} = require('../lib/admin/domain');

function percentile(sorted, p) {
  if (sorted.length === 0) return 0;
  const idx = Math.min(sorted.length - 1, Math.ceil((p / 100) * sorted.length) - 1);
  return sorted[idx];
}

async function withServer(server, fn) {
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  try {
    await fn(`http://127.0.0.1:${port}`);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

test('STRESS 1: 200 concurrent class-wide dynamic QR scans + 25 duplicate burst atomicity over local HTTP server', async () => {
  const secret = 'smartumc-stress-test-qr-signing-secret-32-bytes!';
  const sessionId = 'session-kom4263-stress';
  const now = Date.now();
  const qr = createQrToken(sessionId, 'dynamic', secret, now);

  // Simulated atomic Firestore record store (one record per sessionId_studentUid).
  const submittedRecords = new Set();

  const server = createSmartUmcServer({
    projectId: 'smartumc-stress-local',
    verifyIdToken: async (token) => {
      if (!token.startsWith('student-tok-')) throw new Error('invalid token');
      return { uid: token.replace('student-tok-', ''), role: 'student', active: true };
    },
    callables: {
      submitAttendance: {
        run: async (req) => {
          if (!req.auth) throw new HttpsError('unauthenticated', 'Auth required.');
          const studentUid = req.auth.uid;
          const ok = validateQrToken(req.data.qrToken, req.data.sessionId, 'dynamic', secret, now);
          if (!ok) throw new HttpsError('permission-denied', 'QR token invalid or expired.');
          // Simulate 3ms async Firestore read/write latency
          await new Promise((r) => setTimeout(r, 3));
          const key = `${req.data.sessionId}_${studentUid}`;
          if (submittedRecords.has(key)) {
            throw new HttpsError('already-exists', 'Attendance already submitted.');
          }
          submittedRecords.add(key);
          return { sessionId: req.data.sessionId, submissionStatus: 'submitted' };
        },
      },
    },
  });

  await withServer(server, async (base) => {
    const startAll = performance.now();
    const latencies = [];

    // Wave A: 200 distinct students scanning simultaneously
    const distinctResponses = await Promise.all(
      Array.from({ length: 200 }, (_, i) =>
        (async () => {
          const t0 = performance.now();
          const res = await fetch(`${base}/submitAttendance`, {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              Authorization: `Bearer student-tok-stu-${i}`,
            },
            body: JSON.stringify({
              data: { sessionId, qrToken: qr.token },
            }),
          });
          latencies.push(performance.now() - t0);
          return res.status;
        })(),
      ),
    );
    const totalMs = performance.now() - startAll;
    latencies.sort((a, b) => a - b);

    const okCount = distinctResponses.filter((s) => s === 200).length;
    const throughput = (200 / (totalMs / 1000)).toFixed(1);
    console.log(
      `[STRESS 1A] 200 concurrent distinct QR scans: ${okCount}/200 HTTP 200 | total=${totalMs.toFixed(1)}ms | throughput=${throughput} req/s | p50=${percentile(latencies, 50).toFixed(1)}ms | p95=${percentile(latencies, 95).toFixed(1)}ms | max=${latencies[latencies.length - 1].toFixed(1)}ms`,
    );
    assert.equal(okCount, 200);
    assert.equal(submittedRecords.size, 200);

    // Wave B: Single student firing 25 concurrent duplicate requests
    const dupResponses = await Promise.all(
      Array.from({ length: 25 }, () =>
        fetch(`${base}/submitAttendance`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: 'Bearer student-tok-stu-dup-race',
          },
          body: JSON.stringify({
            data: { sessionId, qrToken: qr.token },
          }),
        }).then((r) => r.status),
      ),
    );
    const dupAccepted = dupResponses.filter((s) => s === 200).length;
    const dupBlocked = dupResponses.filter((s) => s === 409).length;
    console.log(
      `[STRESS 1B] 25 concurrent duplicate scans by 1 student: accepted=${dupAccepted}, blocked(409)=${dupBlocked}`,
    );
    assert.equal(dupAccepted, 1);
    assert.equal(dupBlocked, 24);
  });
});

test('STRESS 2: 100 concurrent CAPTCHA PNG generations + 20-burst rate limit + IP map memory ceiling check', async () => {
  const secret = 'smartumc-stress-captcha-secret-minimum-32-bytes!';
  const memBefore = process.memoryUsage().heapUsed;
  const t0 = performance.now();
  const genTimes = [];
  const tokens = new Set();

  for (let i = 0; i < 100; i++) {
    const gt = performance.now();
    const res = issueStaffLoginCaptcha({ secret });
    genTimes.push(performance.now() - gt);
    assert.ok(res.challengeToken.length > 20);
    assert.ok(res.imageDataUrl.startsWith('data:image/png;base64,'));
    const pngBytes = Buffer.from(res.imageDataUrl.split(',')[1], 'base64');
    // PNG magic header check
    assert.deepEqual([...pngBytes.subarray(0, 8)], [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    tokens.add(res.challengeToken);
  }

  const totalGenMs = performance.now() - t0;
  genTimes.sort((a, b) => a - b);
  const memDeltaMb = ((process.memoryUsage().heapUsed - memBefore) / (1024 * 1024)).toFixed(2);
  console.log(
    `[STRESS 2A] 100 CAPTCHA PNG generations: unique=${tokens.size}/100 | total=${totalGenMs.toFixed(1)}ms | p50=${percentile(genTimes, 50).toFixed(2)}ms | p95=${percentile(genTimes, 95).toFixed(2)}ms | heapDelta=${memDeltaMb}MB`,
  );
  assert.equal(tokens.size, 100);
  assert.equal(CAPTCHA_ALPHABET.length, 31);

  // Verify 5-attempt rate limit holds cleanly under 20 rapid attempts from same IP
  const rateMap = new Map();
  const baseNow = Date.now();
  let allowed = 0;
  let blocked = 0;
  for (let i = 0; i < 20; i++) {
    try {
      checkStaffCaptchaRateLimit(rateMap, '198.51.100.42', 5, baseNow + i);
      allowed++;
    } catch (err) {
      if (err instanceof HttpsError && err.code === 'resource-exhausted') {
        blocked++;
      } else {
        throw err;
      }
    }
  }
  console.log(`[STRESS 2B] 20 rapid CAPTCHA verify attempts from 1 IP: allowed=${allowed}, blocked(429)=${blocked}`);
  assert.equal(allowed, 5);
  assert.equal(blocked, 15);

  // Verify rateMap enforces hard memory ceiling under 6,500 distinct active IPs in 60s
  const ipFloodMap = new Map();
  for (let i = 0; i < 6500; i++) {
    checkStaffCaptchaRateLimit(ipFloodMap, `10.0.${Math.floor(i / 256)}.${i % 256}`, 20, baseNow);
  }
  console.log(
    `[STRESS 2C] Active-window IP flood: 6,500 distinct IPs in 60s -> rateMap.size=${ipFloodMap.size} (cap=${MAX_RATE_TRACKED_IPS})`,
  );
  assert.ok(ipFloodMap.size <= MAX_RATE_TRACKED_IPS, `rateMap exceeded ceiling: ${ipFloodMap.size}`);

  // Verify extractClientIp resists client-spoofed leftmost X-Forwarded-For header
  assert.equal(
    extractClientIp({ headers: { 'x-forwarded-for': '1.2.3.4, 203.0.113.99' } }),
    '203.0.113.99',
  );
  // Also verify single-use nonce replay rejection
  const single = issueStaffLoginCaptcha({ secret, codeOverride: 'KM7P9' });
  assert.deepEqual(validateStaffLoginCaptcha({ challengeToken: single.challengeToken, answer: 'KM7P9', secret }), {
    verified: true,
  });
  assert.throws(
    () => validateStaffLoginCaptcha({ challengeToken: single.challengeToken, answer: 'KM7P9', secret }),
    (err) => err instanceof HttpsError && err.code === 'permission-denied',
  );
});

test('STRESS 3: Oversized HTTP payload (> 1 MB default limit) returns clean HTTP 413 JSON without TCP reset', async () => {
  const server = createSmartUmcServer({
    projectId: 'smartumc-stress-local',
    verifyIdToken: async () => ({ uid: 'u1', role: 'admin', active: true }),
    callables: {
      ping: { run: async () => ({ ok: true }) },
    },
  });

  await withServer(server, async (base) => {
    const bigString = 'A'.repeat(1_200_000); // ~1.2 MB > 1 MB MAX_BODY_BYTES
    const res = await fetch(`${base}/ping`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: 'Bearer tok',
      },
      body: JSON.stringify({ data: { blob: bigString } }),
    });
    const body = await res.json();
    console.log(
      `[STRESS 3] 1.2MB payload to 1MB endpoint: status=${res.status}, error=${body?.error?.status} ("${body?.error?.message}")`,
    );
    assert.equal(res.status, 413);
    assert.equal(body.error.status, 'INVALID_ARGUMENT');
    assert.match(body.error.message, /too large/i);
  });
});

test('STRESS 4: 3 MB PDF/JPEG bulletin attachment boundary stress (2.9MB valid vs 3.1MB rejected)', async () => {
  // Build valid minimal PDF header padded to 2.9 MB
  const validBuf = Buffer.alloc(2_900_000, 0x20);
  Buffer.from('%PDF-1.7\n').copy(validBuf, 0);
  const validB64 = validBuf.toString('base64');

  // Build oversized 3.15 MB PDF
  const oversizedBuf = Buffer.alloc(3_150_000, 0x20);
  Buffer.from('%PDF-1.7\n').copy(oversizedBuf, 0);
  const oversizedB64 = oversizedBuf.toString('base64');

  const t0 = performance.now();
  for (let i = 0; i < 10; i++) {
    const validated = validateBulletinInput({
      title: `Stress Bulletin ${i}`,
      authorLabel: 'USAS Admin',
      body: 'Stress test announcement body.',
      category: 'university',
      audience: 'all_students',
      status: 'published',
      publishDate: '2026-12-29',
      attachment: {
        fileName: 'schedule.pdf',
        mimeType: 'application/pdf',
        dataBase64: validB64,
      },
    });
    assert.equal(Buffer.from(validated.attachment.dataBase64, 'base64').length, 2_900_000);
  }
  const validMs = performance.now() - t0;

  let rejectedOversized = 0;
  for (let i = 0; i < 10; i++) {
    try {
      validateBulletinInput({
        title: `Oversized ${i}`,
        authorLabel: 'USAS Admin',
        body: 'Should fail.',
        category: 'university',
        audience: 'all_students',
        status: 'published',
        publishDate: '2026-12-29',
        attachment: {
          fileName: 'huge.pdf',
          mimeType: 'application/pdf',
          dataBase64: oversizedB64,
        },
      });
    } catch {
      rejectedOversized++;
    }
  }
  console.log(
    `[STRESS 4] 10x 2.9MB PDF validations: ${validMs.toFixed(1)}ms (${(validMs / 10).toFixed(1)}ms/file) | 3.15MB rejections=${rejectedOversized}/10`,
  );
  assert.equal(rejectedOversized, 10);
});

test('STRESS 5: Exhaustive USAS continuous grading (10,001 marks 0.00-100.00) + 200-slot schedule conflict stress', () => {
  const t0 = performance.now();
  let prevPoint = -1;
  for (let m = 0; m <= 10000; m++) {
    const mark = m / 100;
    const res = calculateUsasGradeFromMark(mark);
    assert.ok(Number.isFinite(res.gradePoint), `NaN gradePoint at mark ${mark}`);
    assert.ok(res.gradePoint >= 0 && res.gradePoint <= 4.0, `Out-of-range pointer at ${mark}`);
    assert.ok(res.gradePoint >= prevPoint - 0.0001, `Non-monotonic pointer drop at ${mark}: ${res.gradePoint} < ${prevPoint}`);
    if (mark >= 80) {
      assert.equal(res.gradePoint, 4.0);
      assert.equal(res.grade, 'A');
    }
    if (res.gradePoint <= 1.99) {
      assert.ok(res.grade === 'C-' || res.grade === 'D+' || res.grade === 'D' || res.grade === 'E' || res.grade === 'F');
    }
    prevPoint = res.gradePoint;
  }
  const gradeMs = performance.now() - t0;

  // 200-slot schedule conflict scan
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'];
  const offerings = Array.from({ length: 200 }, (_, i) => ({
    offeringId: `OFF-${i}`,
    lecturerUid: `lec-${i % 20}`,
    schedule: [
      {
        scheduleDay: days[i % 5],
        startTime: `${String(8 + (i % 8)).padStart(2, '0')}:00`,
        endTime: `${String(10 + (i % 8)).padStart(2, '0')}:00`,
        venue: `BK-${i % 15}`,
      },
    ],
  }));

  const t1 = performance.now();
  const conflicts = detectScheduleConflicts(
    {
      offeringId: 'CANDIDATE',
      lecturerUid: 'lec-0',
      schedule: [{ scheduleDay: 'Monday', startTime: '09:00', endTime: '11:00', venue: 'BK-0' }],
    },
    offerings,
  );
  const conflictMs = performance.now() - t1;
  console.log(
    `[STRESS 5] 10,001 USAS grade calculations: ${gradeMs.toFixed(1)}ms | 200-offering conflict scan: ${conflictMs.toFixed(2)}ms (found ${conflicts.length} overlaps)`,
  );
  assert.ok(conflicts.length > 0);
});
