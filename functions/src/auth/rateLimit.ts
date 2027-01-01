import { createHash } from 'node:crypto';
import { Firestore, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { HttpsError } from 'firebase-functions/v2/https';

export const SECURITY_RATE_LIMITS_COLLECTION = 'securityRateLimits';

export interface RateLimitConsumeInput {
  bucket: string;
  key: string;
  maxRequests: number;
  windowMs: number;
  nowMs?: number;
}

export interface RateLimitConsumeResult {
  count: number;
  remaining: number;
  resetAtMs: number;
}

export interface LockoutCheckInput {
  scope: 'ip' | 'identity';
  key: string;
  nowMs?: number;
}

export interface LockoutState {
  locked: boolean;
  attempts: number;
  retryAfterSec: number;
  lockedUntilMs: number | null;
}

export interface LoginFailureInput {
  scope: 'ip' | 'identity';
  key: string;
  maxAttempts: number;
  windowMs: number;
  lockoutMs: number;
  nowMs?: number;
}

export interface SecurityRateLimitStore {
  consumeRateLimit(input: RateLimitConsumeInput): Promise<RateLimitConsumeResult>;
  consumeNonce(input: { nonce: string; expiresAtMs: number; nowMs?: number }): Promise<boolean>;
  getLockoutState(input: LockoutCheckInput): Promise<LockoutState>;
  recordLoginFailure(input: LoginFailureInput): Promise<LockoutState>;
  clearLoginFailures(input: { scope: 'ip' | 'identity'; key: string }): Promise<void>;
}

function hashKey(raw: string): string {
  return createHash('sha256').update(raw.trim().toLowerCase()).digest('hex').slice(0, 40);
}

function rateDocId(bucket: string, key: string): string {
  return `rl_${bucket}_${hashKey(key)}`;
}

function nonceDocId(nonce: string): string {
  return `nonce_${hashKey(nonce)}`;
}

function lockoutDocId(scope: 'ip' | 'identity', key: string): string {
  return `lock_${scope}_${hashKey(key)}`;
}

function sanitizeTimestamps(raw: unknown, cutoffMs: number): number[] {
  if (!Array.isArray(raw)) return [];
  return raw.filter((v): v is number => typeof v === 'number' && Number.isFinite(v) && v > cutoffMs);
}

export function createFirestoreSecurityRateLimitStore(db?: Firestore): SecurityRateLimitStore {
  const getDb = () => db ?? getFirestore();

  return {
    async consumeRateLimit(input: RateLimitConsumeInput): Promise<RateLimitConsumeResult> {
      const nowMs = input.nowMs ?? Date.now();
      const cutoff = nowMs - input.windowMs;
      const firestore = getDb();
      const ref = firestore
        .collection(SECURITY_RATE_LIMITS_COLLECTION)
        .doc(rateDocId(input.bucket, input.key));

      return firestore.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        const existing = snap.exists ? snap.data() : undefined;
        const recent = sanitizeTimestamps(existing?.timestamps, cutoff);

        if (recent.length >= input.maxRequests) {
          const oldest = recent[0] ?? nowMs;
          const retryAfterSec = Math.max(1, Math.ceil((oldest + input.windowMs - nowMs) / 1000));
          throw new HttpsError(
            'resource-exhausted',
            `Too many login attempts (${input.maxRequests}/${input.maxRequests}). Please wait ${retryAfterSec}s before trying again.`,
            { retryAfterSec },
          );
        }

        recent.push(nowMs);
        const resetAtMs = (recent[0] ?? nowMs) + input.windowMs;
        tx.set(ref, {
          kind: 'rate_limit',
          bucket: input.bucket,
          timestamps: recent,
          expiresAt: Timestamp.fromMillis(resetAtMs + 60_000),
          updatedAtMs: nowMs,
        });

        return {
          count: recent.length,
          remaining: Math.max(0, input.maxRequests - recent.length),
          resetAtMs,
        };
      });
    },

    async consumeNonce(input: { nonce: string; expiresAtMs: number; nowMs?: number }): Promise<boolean> {
      const nowMs = input.nowMs ?? Date.now();
      const firestore = getDb();
      const ref = firestore
        .collection(SECURITY_RATE_LIMITS_COLLECTION)
        .doc(nonceDocId(input.nonce));

      return firestore.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (snap.exists) {
          const exp = snap.data()?.expiresAtMs;
          if (typeof exp === 'number' && exp > nowMs) {
            return false;
          }
        }
        tx.set(ref, {
          kind: 'captcha_nonce',
          expiresAtMs: input.expiresAtMs,
          expiresAt: Timestamp.fromMillis(Math.max(input.expiresAtMs, nowMs) + 60_000),
          usedAtMs: nowMs,
        });
        return true;
      });
    },

    async getLockoutState(input: LockoutCheckInput): Promise<LockoutState> {
      const nowMs = input.nowMs ?? Date.now();
      const firestore = getDb();
      const ref = firestore
        .collection(SECURITY_RATE_LIMITS_COLLECTION)
        .doc(lockoutDocId(input.scope, input.key));
      const snap = await ref.get();
      if (!snap.exists) {
        return { locked: false, attempts: 0, retryAfterSec: 0, lockedUntilMs: null };
      }
      const data = snap.data() ?? {};
      const lockedUntilMs = typeof data.lockedUntilMs === 'number' ? data.lockedUntilMs : null;
      const attempts = Array.isArray(data.timestamps) ? data.timestamps.length : 0;
      if (lockedUntilMs !== null && lockedUntilMs > nowMs) {
        return {
          locked: true,
          attempts,
          retryAfterSec: Math.max(1, Math.ceil((lockedUntilMs - nowMs) / 1000)),
          lockedUntilMs,
        };
      }
      return { locked: false, attempts: 0, retryAfterSec: 0, lockedUntilMs: null };
    },

    async recordLoginFailure(input: LoginFailureInput): Promise<LockoutState> {
      const nowMs = input.nowMs ?? Date.now();
      const cutoff = nowMs - input.windowMs;
      const firestore = getDb();
      const ref = firestore
        .collection(SECURITY_RATE_LIMITS_COLLECTION)
        .doc(lockoutDocId(input.scope, input.key));

      return firestore.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        const existing = snap.exists ? snap.data() : undefined;
        const prevLockedUntil =
          typeof existing?.lockedUntilMs === 'number' ? existing.lockedUntilMs : null;
        if (prevLockedUntil !== null && prevLockedUntil > nowMs) {
          return {
            locked: true,
            attempts: input.maxAttempts,
            retryAfterSec: Math.max(1, Math.ceil((prevLockedUntil - nowMs) / 1000)),
            lockedUntilMs: prevLockedUntil,
          };
        }

        const recent = sanitizeTimestamps(existing?.timestamps, cutoff);
        recent.push(nowMs);
        const locked = recent.length >= input.maxAttempts;
        const lockedUntilMs = locked ? nowMs + input.lockoutMs : null;
        const ttlMs = Math.max(nowMs + input.windowMs, lockedUntilMs ?? nowMs) + 60_000;

        tx.set(ref, {
          kind: 'login_lockout',
          scope: input.scope,
          timestamps: recent,
          lockedUntilMs,
          expiresAt: Timestamp.fromMillis(ttlMs),
          updatedAtMs: nowMs,
        });

        return {
          locked,
          attempts: recent.length,
          retryAfterSec: lockedUntilMs ? Math.max(1, Math.ceil((lockedUntilMs - nowMs) / 1000)) : 0,
          lockedUntilMs,
        };
      });
    },

    async clearLoginFailures(input: { scope: 'ip' | 'identity'; key: string }): Promise<void> {
      const firestore = getDb();
      const ref = firestore
        .collection(SECURITY_RATE_LIMITS_COLLECTION)
        .doc(lockoutDocId(input.scope, input.key));
      await ref.delete().catch(() => {});
    },
  };
}

export type SharedBackingMap = Map<string, Record<string, unknown>>;

export function createSharedBackingMap(): SharedBackingMap {
  return new Map<string, Record<string, unknown>>();
}

/**
 * Deterministic backing-map store used in automated tests to prove state
 * persists across simulated process restarts (multiple store instances
 * sharing one backing map).
 */
export function createPersistentTestRateLimitStore(
  backing: SharedBackingMap = createSharedBackingMap(),
): SecurityRateLimitStore {
  return {
    async consumeRateLimit(input: RateLimitConsumeInput): Promise<RateLimitConsumeResult> {
      const nowMs = input.nowMs ?? Date.now();
      const cutoff = nowMs - input.windowMs;
      const id = rateDocId(input.bucket, input.key);
      const existing = backing.get(id);
      const recent = sanitizeTimestamps(existing?.timestamps, cutoff);

      if (recent.length >= input.maxRequests) {
        const oldest = recent[0] ?? nowMs;
        const retryAfterSec = Math.max(1, Math.ceil((oldest + input.windowMs - nowMs) / 1000));
        throw new HttpsError(
          'resource-exhausted',
          `Too many login attempts (${input.maxRequests}/${input.maxRequests}). Please wait ${retryAfterSec}s before trying again.`,
          { retryAfterSec },
        );
      }

      recent.push(nowMs);
      const resetAtMs = (recent[0] ?? nowMs) + input.windowMs;
      backing.set(id, { timestamps: recent, updatedAtMs: nowMs });
      return {
        count: recent.length,
        remaining: Math.max(0, input.maxRequests - recent.length),
        resetAtMs,
      };
    },

    async consumeNonce(input: { nonce: string; expiresAtMs: number; nowMs?: number }): Promise<boolean> {
      const nowMs = input.nowMs ?? Date.now();
      const id = nonceDocId(input.nonce);
      const existing = backing.get(id);
      if (existing && typeof existing.expiresAtMs === 'number' && existing.expiresAtMs > nowMs) {
        return false;
      }
      backing.set(id, { expiresAtMs: input.expiresAtMs, usedAtMs: nowMs });
      return true;
    },

    async getLockoutState(input: LockoutCheckInput): Promise<LockoutState> {
      const nowMs = input.nowMs ?? Date.now();
      const id = lockoutDocId(input.scope, input.key);
      const existing = backing.get(id);
      if (!existing) {
        return { locked: false, attempts: 0, retryAfterSec: 0, lockedUntilMs: null };
      }
      const lockedUntilMs =
        typeof existing.lockedUntilMs === 'number' ? existing.lockedUntilMs : null;
      const attempts = Array.isArray(existing.timestamps) ? existing.timestamps.length : 0;
      if (lockedUntilMs !== null && lockedUntilMs > nowMs) {
        return {
          locked: true,
          attempts,
          retryAfterSec: Math.max(1, Math.ceil((lockedUntilMs - nowMs) / 1000)),
          lockedUntilMs,
        };
      }
      return { locked: false, attempts: 0, retryAfterSec: 0, lockedUntilMs: null };
    },

    async recordLoginFailure(input: LoginFailureInput): Promise<LockoutState> {
      const nowMs = input.nowMs ?? Date.now();
      const cutoff = nowMs - input.windowMs;
      const id = lockoutDocId(input.scope, input.key);
      const existing = backing.get(id);
      const prevLockedUntil =
        typeof existing?.lockedUntilMs === 'number' ? existing.lockedUntilMs : null;
      if (prevLockedUntil !== null && prevLockedUntil > nowMs) {
        return {
          locked: true,
          attempts: input.maxAttempts,
          retryAfterSec: Math.max(1, Math.ceil((prevLockedUntil - nowMs) / 1000)),
          lockedUntilMs: prevLockedUntil,
        };
      }
      const recent = sanitizeTimestamps(existing?.timestamps, cutoff);
      recent.push(nowMs);
      const locked = recent.length >= input.maxAttempts;
      const lockedUntilMs = locked ? nowMs + input.lockoutMs : null;
      backing.set(id, { timestamps: recent, lockedUntilMs, updatedAtMs: nowMs });
      return {
        locked,
        attempts: recent.length,
        retryAfterSec: lockedUntilMs ? Math.max(1, Math.ceil((lockedUntilMs - nowMs) / 1000)) : 0,
        lockedUntilMs,
      };
    },

    async clearLoginFailures(input: { scope: 'ip' | 'identity'; key: string }): Promise<void> {
      backing.delete(lockoutDocId(input.scope, input.key));
    },
  };
}
