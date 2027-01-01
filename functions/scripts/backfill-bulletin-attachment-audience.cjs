/**
 * Safe, idempotent backfill script for `bulletinAttachments` missing `audience`.
 *
 * Usage:
 *   node scripts/backfill-bulletin-attachment-audience.cjs          # dry-run (default)
 *   node scripts/backfill-bulletin-attachment-audience.cjs --apply  # apply updates
 *
 * Never modifies production data unless `--apply` is explicitly passed.
 */
const fs = require('node:fs');
const path = require('node:path');
const { cert, getApps, initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');

const VALID_AUDIENCES = new Set(['all_students', 'lecturers', 'all_users', 'all']);

function findServiceAccountPath(functionsDir) {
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

function initAdmin() {
  if (getApps().length > 0) return;
  const functionsDir = path.resolve(__dirname, '..');
  const inlineJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim();
  if (inlineJson) {
    initializeApp({ credential: cert(JSON.parse(inlineJson)) });
    return;
  }
  const keyPath = findServiceAccountPath(functionsDir);
  if (keyPath) {
    initializeApp({ credential: cert(JSON.parse(fs.readFileSync(keyPath, 'utf8'))) });
    return;
  }
  initializeApp();
}

async function main() {
  const apply = process.argv.includes('--apply');
  initAdmin();
  const db = getFirestore();

  const attachmentsSnap = await db.collection('bulletinAttachments').get();
  let total = 0;
  let missingAudience = 0;
  let updated = 0;
  let unresolved = 0;

  for (const doc of attachmentsSnap.docs) {
    total++;
    const data = doc.data() || {};
    if (typeof data.audience === 'string' && VALID_AUDIENCES.has(data.audience)) {
      continue;
    }

    missingAudience++;
    const bulletinId = typeof data.bulletinId === 'string' && data.bulletinId.trim()
      ? data.bulletinId.trim()
      : doc.id;
    const parentSnap = await db.collection('bulletins').doc(bulletinId).get();
    const parentAudience = parentSnap.exists ? parentSnap.data()?.audience : null;

    if (typeof parentAudience === 'string' && VALID_AUDIENCES.has(parentAudience)) {
      if (apply) {
        await doc.ref.update({ audience: parentAudience });
        updated++;
        console.log(`[APPLIED] bulletinAttachments/${doc.id} -> audience="${parentAudience}"`);
      } else {
        console.log(`[DRY-RUN] bulletinAttachments/${doc.id} would set audience="${parentAudience}"`);
      }
    } else {
      unresolved++;
      console.warn(
        `[UNRESOLVED] bulletinAttachments/${doc.id} has no valid audience and parent bulletins/${bulletinId} was missing or lacked a valid audience.`,
      );
    }
  }

  console.log(
    JSON.stringify(
      {
        mode: apply ? 'apply' : 'dry-run',
        totalAttachments: total,
        missingAudience,
        updated,
        unresolved,
      },
      null,
      2,
    ),
  );
  if (unresolved > 0) {
    process.exitCode = 1;
  }
}

main().catch((err) => {
  console.error('Backfill failed:', err);
  process.exit(1);
});
