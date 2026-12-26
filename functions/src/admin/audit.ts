import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { ActiveCallerIdentity } from '../authorization/guard';

export type AuditCategory =
  | 'authentication'
  | 'users'
  | 'academics'
  | 'campus'
  | 'support';

export type AuditOutcome = 'success' | 'failure';

export interface AuditLogInput {
  action: string;
  targetType: string;
  targetId: string;
  summary: string;
  category?: AuditCategory;
  outcome?: AuditOutcome;
}

export interface SystemAuditLogInput extends AuditLogInput {
  actorUid: string;
  actorName: string;
  actorRole: string;
}

export function inferAuditCategory(action: string): AuditCategory {
  if (action.startsWith('auth_')) return 'authentication';
  if (action.includes('support_ticket')) return 'support';
  if (action.includes('bulletin') || action.includes('calendar')) return 'campus';
  if (
    action.includes('course') ||
    action.includes('enrollment') ||
    action.includes('result') ||
    action.includes('offering')
  ) {
    return 'academics';
  }
  return 'users';
}

/**
 * Writes an immutable audit log entry for administrative actions.
 * Readable only by `super_admin` via the `listAuditLogs` callable.
 */
export async function recordAuditLog(
  actor: ActiveCallerIdentity,
  entry: AuditLogInput,
): Promise<void> {
  const firestore = getFirestore();
  await firestore.collection('auditLogs').doc().create({
    actorUid: actor.uid,
    actorName:
      typeof actor.profile.displayName === 'string' && actor.profile.displayName.trim() !== ''
        ? actor.profile.displayName.trim()
        : actor.uid,
    actorRole: actor.role,
    action: entry.action,
    category: entry.category ?? inferAuditCategory(entry.action),
    outcome: entry.outcome ?? 'success',
    targetType: entry.targetType,
    targetId: entry.targetId,
    summary: entry.summary,
    createdAt: FieldValue.serverTimestamp(),
  });
}

/**
 * Writes an immutable security audit entry when no authenticated caller exists
 * (for example, failed Admin / Super Admin sign-in attempts).
 */
export async function recordSystemAuditLog(entry: SystemAuditLogInput): Promise<void> {
  const firestore = getFirestore();
  await firestore.collection('auditLogs').doc().create({
    actorUid: entry.actorUid,
    actorName: entry.actorName,
    actorRole: entry.actorRole,
    action: entry.action,
    category: entry.category ?? inferAuditCategory(entry.action),
    outcome: entry.outcome ?? 'failure',
    targetType: entry.targetType,
    targetId: entry.targetId,
    summary: entry.summary,
    createdAt: FieldValue.serverTimestamp(),
  });
}
