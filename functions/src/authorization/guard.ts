import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { CallableRequest, HttpsError } from 'firebase-functions/v2/https';
import { parseUserRole, UserRole } from './index';

export interface ActiveCallerIdentity {
  uid: string;
  role: UserRole;
  profile: Record<string, unknown>;
}

/**
 * Verifies live Firebase Auth state, custom claims, and matching active
 * Firestore profile (`users/{uid}`) for any callable request.
 */
export async function requireActiveIdentity(
  request: CallableRequest<unknown>,
  allowedRoles: readonly UserRole[],
): Promise<ActiveCallerIdentity> {
  const authContext = request.auth;
  if (!authContext) {
    throw new HttpsError('unauthenticated', 'Sign in is required.');
  }
  const uid = authContext.uid;
  const tokenRole = parseUserRole(authContext.token.role);
  if (authContext.token.active !== true || !tokenRole || !allowedRoles.includes(tokenRole)) {
    throw new HttpsError('permission-denied', 'The account is not authorized for this operation.');
  }

  const firestore = getFirestore();
  const [authUser, profileSnapshot] = await Promise.all([
    getAuth().getUser(uid),
    firestore.collection('users').doc(uid).get(),
  ]);
  const profile = profileSnapshot.data();
  const claimRole = parseUserRole(authUser.customClaims?.role);

  // Reject tokens issued before the user's latest password reset or token revocation.
  const validAfterMs = authUser.tokensValidAfterTime
    ? Date.parse(authUser.tokensValidAfterTime)
    : 0;
  const authTimeSec =
    typeof authContext.token.auth_time === 'number' ? authContext.token.auth_time : null;
  if (validAfterMs > 0 && authTimeSec !== null && authTimeSec * 1000 < validAfterMs - 1000) {
    throw new HttpsError(
      'unauthenticated',
      'Your session has been revoked. Please sign in again.',
    );
  }

  if (
    authUser.disabled ||
    authUser.customClaims?.active !== true ||
    claimRole !== tokenRole ||
    !profileSnapshot.exists ||
    profile?.status !== 'active' ||
    profile.role !== tokenRole
  ) {
    throw new HttpsError(
      'permission-denied',
      'The account is inactive or its trusted role is invalid.',
    );
  }

  return { uid, role: tokenRole, profile };
}
