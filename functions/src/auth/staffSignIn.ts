import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';

import { recordSystemAuditLog } from '../admin/audit';
import { staffEmailAlias } from '../authentication';
import { extractClientIp, validateStaffLoginCaptchaAsync } from './captcha';
import {
  LockoutState,
  SecurityRateLimitStore,
  createFirestoreSecurityRateLimitStore,
} from './rateLimit';

const STAFF_ROLES = ['lecturer', 'admin', 'super_admin'] as const;
type StaffRole = (typeof STAFF_ROLES)[number];

const STAFF_LOGIN_MAX_ATTEMPTS = 5;
const STAFF_LOGIN_WINDOW_MS = 60_000;
const STAFF_LOGIN_LOCKOUT_MS = 60_000;

const defaultStore = createFirestoreSecurityRateLimitStore();

export interface StaffSignInInput {
  identifier: unknown;
  password: unknown;
  challengeToken: unknown;
  captchaAnswer: unknown;
  clientIp: string;
}

export interface StaffSignInResult {
  customToken: string;
  uid: string;
  role: StaffRole;
}

export interface StaffSignInDeps {
  store?: SecurityRateLimitStore;
  captchaSecret?: string;
  nowMs?: number;
  verifyPassword?: (email: string, password: string) => Promise<{ localId: string } | null>;
  getAuthUser?: (uid: string) => Promise<{
    uid: string;
    disabled: boolean;
    customClaims?: Record<string, unknown>;
  } | null>;
  getUserProfile?: (uid: string) => Promise<Record<string, unknown> | null>;
  createCustomToken?: (uid: string, claims: Record<string, unknown>) => Promise<string>;
  recordFailedAudit?: (entry: {
    actorUid: string;
    actorName: string;
    actorRole: string;
    action: string;
    category: 'authentication';
    outcome: 'failure';
    targetType: string;
    targetId: string;
    summary: string;
  }) => Promise<void>;
}

function isStaffRole(value: unknown): value is StaffRole {
  return typeof value === 'string' && (STAFF_ROLES as readonly string[]).includes(value);
}

function normalizeStaffLoginEmail(rawIdentifier: unknown): {
  email: string;
  sanitizedIdentifier: string;
} {
  const raw = typeof rawIdentifier === 'string' ? rawIdentifier.trim() : '';
  const sanitizedIdentifier = raw.slice(0, 120).replace(/[\r\n\t]+/g, ' ').trim();
  if (!sanitizedIdentifier || sanitizedIdentifier.includes(' ')) {
    throw new HttpsError('invalid-argument', 'Enter a valid Staff ID or email.');
  }
  const lower = sanitizedIdentifier.toLowerCase();
  if (lower.includes('@')) {
    return { email: lower, sanitizedIdentifier };
  }
  try {
    return { email: staffEmailAlias(lower), sanitizedIdentifier };
  } catch {
    throw new HttpsError('invalid-argument', 'Enter a valid Staff ID or email.');
  }
}

async function verifyPasswordWithIdentityToolkit(
  email: string,
  password: string,
): Promise<{ localId: string } | null> {
  const emulatorHost = process.env.FIREBASE_AUTH_EMULATOR_HOST?.trim();
  const apiKey = process.env.FIREBASE_WEB_API_KEY?.trim();

  let url: string;
  if (emulatorHost) {
    url = `http://${emulatorHost}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${encodeURIComponent(apiKey || 'fake-api-key')}`;
  } else {
    if (!apiKey) {
      throw new HttpsError(
        'failed-precondition',
        'Staff sign-in is not configured on the server.',
      );
    }
    url = `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${encodeURIComponent(apiKey)}`;
  }

  const response = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      email,
      password,
      returnSecureToken: true,
    }),
  });

  if (response.ok) {
    const body = (await response.json()) as { localId?: unknown };
    if (typeof body.localId === 'string' && body.localId.length > 0) {
      return { localId: body.localId };
    }
    return null;
  }

  const errBody = (await response.json().catch(() => ({}))) as {
    error?: { message?: string };
  };
  const errCode = errBody.error?.message ?? '';
  if (errCode.includes('TOO_MANY_ATTEMPTS_TRY_LATER')) {
    throw new HttpsError(
      'resource-exhausted',
      'Too many failed attempts (5/5). Please wait 60s before trying again.',
      { retryAfterSec: 60 },
    );
  }
  return null;
}

function throwIfLocked(ipLock: LockoutState, idLock: LockoutState): void {
  const retryAfterSec = Math.max(
    ipLock.locked ? ipLock.retryAfterSec : 0,
    idLock.locked ? idLock.retryAfterSec : 0,
  );
  if (retryAfterSec > 0) {
    throw new HttpsError(
      'resource-exhausted',
      `Too many failed attempts (${STAFF_LOGIN_MAX_ATTEMPTS}/${STAFF_LOGIN_MAX_ATTEMPTS}). Please wait ${retryAfterSec}s before trying again.`,
      { retryAfterSec },
    );
  }
}

export async function executeStaffSignIn(
  input: StaffSignInInput,
  deps: StaffSignInDeps = {},
): Promise<StaffSignInResult> {
  const nowMs = deps.nowMs ?? Date.now();
  const store = deps.store ?? defaultStore;
  const { email, sanitizedIdentifier } = normalizeStaffLoginEmail(input.identifier);
  const password = typeof input.password === 'string' ? input.password : '';
  if (!password || password.length > 128) {
    throw new HttpsError('invalid-argument', 'Password is required.');
  }

  const clientIp = (input.clientIp || 'unknown').slice(0, 64);

  // 1. Check persistent lockout BEFORE validating CAPTCHA or password.
  const [ipLock, idLock] = await Promise.all([
    store.getLockoutState({ scope: 'ip', key: clientIp, nowMs }),
    store.getLockoutState({ scope: 'identity', key: email, nowMs }),
  ]);
  throwIfLocked(ipLock, idLock);

  const recordFailureAcrossScopes = async (): Promise<{ ipState: LockoutState; idState: LockoutState }> => {
    const [ipState, idState] = await Promise.all([
      store.recordLoginFailure({
        scope: 'ip',
        key: clientIp,
        maxAttempts: STAFF_LOGIN_MAX_ATTEMPTS,
        windowMs: STAFF_LOGIN_WINDOW_MS,
        lockoutMs: STAFF_LOGIN_LOCKOUT_MS,
        nowMs,
      }),
      store.recordLoginFailure({
        scope: 'identity',
        key: email,
        maxAttempts: STAFF_LOGIN_MAX_ATTEMPTS,
        windowMs: STAFF_LOGIN_WINDOW_MS,
        lockoutMs: STAFF_LOGIN_LOCKOUT_MS,
        nowMs,
      }),
    ]);
    return { ipState, idState };
  };

  // 2. Verify server-signed CAPTCHA and consume single-use nonce in persistent store.
  // Only count CAPTCHA failures against the client IP (never the target identity)
  // to prevent unauthenticated account-level lockout DoS.
  try {
    await validateStaffLoginCaptchaAsync({
      challengeToken: input.challengeToken,
      answer: input.captchaAnswer,
      store,
      nowMs,
      secret: deps.captchaSecret,
    });
  } catch (captchaError) {
    const ipState = await store.recordLoginFailure({
      scope: 'ip',
      key: clientIp,
      maxAttempts: STAFF_LOGIN_MAX_ATTEMPTS,
      windowMs: STAFF_LOGIN_WINDOW_MS,
      lockoutMs: STAFF_LOGIN_LOCKOUT_MS,
      nowMs,
    });
    throwIfLocked(ipState, { locked: false, attempts: 0, retryAfterSec: 0, lockedUntilMs: null });
    throw captchaError;
  }

  const writeFailedAudit =
    deps.recordFailedAudit ??
    (async (entry) => {
      await recordSystemAuditLog(entry);
    });

  const recordFailureAndReject = async (reasonLabel: string): Promise<never> => {
    const { ipState, idState } = await recordFailureAcrossScopes();
    await writeFailedAudit({
      actorUid: 'system',
      actorName: sanitizedIdentifier,
      actorRole: 'unauthenticated',
      action: 'auth_login_failed',
      category: 'authentication',
      outcome: 'failure',
      targetType: 'session',
      targetId: sanitizedIdentifier,
      summary: `Failed staff sign-in attempt for "${sanitizedIdentifier}" (${reasonLabel})`,
    }).catch(() => {});
    throwIfLocked(ipState, idState);
    throw new HttpsError('unauthenticated', 'Invalid staff credentials.');
  };

  // 3. Verify credentials server-side via Firebase Identity Toolkit.
  const verifyPassword = deps.verifyPassword ?? verifyPasswordWithIdentityToolkit;
  const verified = await verifyPassword(email, password);
  if (!verified) {
    return recordFailureAndReject('Invalid credentials');
  }

  // 4. Verify live Auth state, custom claims, and Firestore profile consistency.
  const getAuthUser =
    deps.getAuthUser ??
    (async (uid: string) => {
      try {
        const record = await getAuth().getUser(uid);
        return {
          uid: record.uid,
          disabled: record.disabled,
          customClaims: record.customClaims as Record<string, unknown> | undefined,
        };
      } catch {
        return null;
      }
    });
  const getUserProfile =
    deps.getUserProfile ??
    (async (uid: string) => {
      const snap = await getFirestore().collection('users').doc(uid).get();
      return snap.exists ? ((snap.data() as Record<string, unknown>) ?? null) : null;
    });

  const [authUser, profile] = await Promise.all([
    getAuthUser(verified.localId),
    getUserProfile(verified.localId),
  ]);

  const claimRole = authUser?.customClaims?.role;
  const claimActive = authUser?.customClaims?.active === true;
  if (!authUser || authUser.disabled || !claimActive) {
    return recordFailureAndReject('Account disabled');
  }
  if (
    !isStaffRole(claimRole) ||
    !profile ||
    profile.status !== 'active' ||
    profile.role !== claimRole
  ) {
    return recordFailureAndReject('Unauthorized role');
  }

  // 5. Clear identity failure counter and mint a Firebase Custom Token.
  await store.clearLoginFailures({ scope: 'identity', key: email });

  const createCustomToken =
    deps.createCustomToken ??
    ((uid: string, claims: Record<string, unknown>) => getAuth().createCustomToken(uid, claims));
  const customToken = await createCustomToken(authUser.uid, {
    role: claimRole,
    active: true,
  });

  return {
    customToken,
    uid: authUser.uid,
    role: claimRole,
  };
}

export const staffSignIn = onCall(async (request) => {
  const payload =
    request.data && typeof request.data === 'object' && !Array.isArray(request.data)
      ? (request.data as Record<string, unknown>)
      : {};
  const clientIp = extractClientIp(request.rawRequest);
  return executeStaffSignIn({
    identifier: payload.identifier ?? payload.email,
    password: payload.password,
    challengeToken: payload.challengeToken,
    captchaAnswer: payload.captchaAnswer,
    clientIp,
  });
});
