import {
  normalizeMatricNumber,
  normalizeStaffId,
  staffEmailAlias,
  studentEmailAlias,
} from '../authentication';

export type AdminErrorCode =
  | 'invalid-argument'
  | 'failed-precondition'
  | 'permission-denied'
  | 'not-found'
  | 'already-exists';

export class AdminDomainError extends Error {
  constructor(
    readonly code: AdminErrorCode,
    message: string,
  ) {
    super(message);
    this.name = 'AdminDomainError';
  }
}

const VALID_DAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'] as const;
const ACADEMIC_STATUSES = ['enrolled', 'on_leave', 'graduated', 'withdrawn'] as const;
const EMPLOYMENT_STATUSES = ['active', 'on_leave', 'inactive'] as const;
const BULLETIN_CATEGORIES = ['university', 'club', 'academic', 'general', 'examination', 'registration', 'system'] as const;
const ALLOWED_ATTACHMENT_MIMES = [
  'application/pdf',
  'image/jpeg',
] as const;
const MAX_AVATAR_DATA_URL_LENGTH = 140_000;
const MAX_ATTACHMENT_BINARY_BYTES = 3 * 1024 * 1024; // 3 MB
const MAX_ATTACHMENT_BASE64_LENGTH = 4_250_000; // ~3 MB binary encoded as base64
const BULLETIN_AUDIENCES = ['all_students', 'lecturers', 'all_users'] as const;
const BULLETIN_STATUSES = ['draft', 'scheduled', 'published', 'archived'] as const;
const CALENDAR_TYPES = ['examination', 'break', 'public_holiday', 'registration', 'academic'] as const;
const CALENDAR_STATUSES = ['draft', 'published', 'archived'] as const;
const RESULT_STATUSES = ['draft', 'published'] as const;
const TICKET_CATEGORIES = [
  'Account Access',
  'QR Attendance',
  'Registration',
  'User Roles',
  'Academic Results',
  'Technical',
  'Other',
] as const;
const TICKET_PRIORITIES = ['low', 'medium', 'high'] as const;
const TICKET_STATUSES = ['open', 'in_progress', 'resolved'] as const;
const QUOTE_CATEGORIES = [
  'Stoicism',
  'Focus',
  'Growth',
  'Discipline',
  'Resilience',
  'General',
] as const;
const QUOTE_STATUSES = ['active', 'inactive'] as const;

function invalid(message: string): never {
  throw new AdminDomainError('invalid-argument', message);
}

function asObject(value: unknown, label: string): Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    return invalid(`${label} must be an object.`);
  }
  return value as Record<string, unknown>;
}

function requiredText(value: unknown, field: string, maxLen = 240): string {
  if (typeof value !== 'string') return invalid(`${field} is required.`);
  const trimmed = value.trim();
  if (!trimmed || trimmed.length > maxLen) {
    return invalid(`${field} must be between 1 and ${maxLen} characters.`);
  }
  return trimmed;
}

function requiredId(value: unknown, field: string): string {
  const trimmed = requiredText(value, field, 128);
  if (trimmed.includes('/')) return invalid(`${field} must not contain '/'.`);
  return trimmed;
}

function optionalText(value: unknown, maxLen = 240): string | null {
  if (value === undefined || value === null) return null;
  if (typeof value !== 'string') return invalid('Expected text value.');
  const trimmed = value.trim();
  if (!trimmed) return null;
  if (trimmed.length > maxLen) return invalid(`Text exceeds maximum length (${maxLen}).`);
  return trimmed;
}

function validDateOnly(value: unknown, field: string): string {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value.trim())) {
    return invalid(`${field} must use YYYY-MM-DD.`);
  }
  const normalized = value.trim();
  const parsed = new Date(`${normalized}T00:00:00.000Z`);
  if (!Number.isFinite(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== normalized) {
    return invalid(`${field} is not a valid calendar date.`);
  }
  return normalized;
}

function validTime24(value: unknown, field: string): string {
  if (typeof value !== 'string' || !/^([01]\d|2[0-3]):[0-5]\d$/.test(value.trim())) {
    return invalid(`${field} must use 24-hour HH:MM format.`);
  }
  return value.trim();
}

function oneOf<T extends string>(value: unknown, allowed: readonly T[], field: string, fallback?: T): T {
  if (value === undefined || value === null || value === '') {
    if (fallback !== undefined) return fallback;
    return invalid(`${field} is required.`);
  }
  if (typeof value !== 'string' || !allowed.includes(value as T)) {
    return invalid(`${field} must be one of: ${allowed.join(', ')}.`);
  }
  return value as T;
}

export interface GuardianInfo {
  name: string | null;
  relationship: string | null;
  phone: string | null;
  email: string | null;
}

function parseGuardian(value: unknown): GuardianInfo | null {
  if (value === undefined || value === null) return null;
  const obj = asObject(value, 'guardian');
  const guardian: GuardianInfo = {
    name: optionalText(obj.name, 120),
    relationship: optionalText(obj.relationship, 60),
    phone: optionalText(obj.phone, 40),
    email: optionalText(obj.email, 160),
  };
  if (!guardian.name && !guardian.relationship && !guardian.phone && !guardian.email) {
    return null;
  }
  return guardian;
}

function parseAvatarDataUrl(value: unknown): string | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string') return invalid('avatarDataUrl must be a string.');
  const trimmed = value.trim();
  if (!trimmed) return null;
  if (trimmed.length > MAX_AVATAR_DATA_URL_LENGTH) {
    return invalid('Student avatar image is too large (max ~100 KB after compression).');
  }

  let kind: 'jpeg' | 'png' | 'webp' | null = null;
  let b64 = '';
  if (trimmed.startsWith('data:image/jpeg;base64,')) {
    kind = 'jpeg';
    b64 = trimmed.slice('data:image/jpeg;base64,'.length);
  } else if (trimmed.startsWith('data:image/png;base64,')) {
    kind = 'png';
    b64 = trimmed.slice('data:image/png;base64,'.length);
  } else if (trimmed.startsWith('data:image/webp;base64,')) {
    kind = 'webp';
    b64 = trimmed.slice('data:image/webp;base64,'.length);
  } else {
    return invalid('Student avatar must be a JPEG, PNG, or WebP image data URL.');
  }

  const cleanB64 = b64.replace(/\s+/g, '');
  if (!cleanB64) return invalid('Avatar image data is empty.');
  const decoded = Buffer.from(cleanB64, 'base64');

  // Verify decoded binary magic bytes to reject spoofed HTML/script polyglot payloads.
  if (kind === 'jpeg') {
    const isJpeg =
      decoded.length >= 3 &&
      decoded[0] === 0xff &&
      decoded[1] === 0xd8 &&
      decoded[2] === 0xff;
    if (!isJpeg) return invalid('Uploaded avatar is not a valid JPEG image.');
  } else if (kind === 'png') {
    const isPng =
      decoded.length >= 8 &&
      decoded[0] === 0x89 &&
      decoded[1] === 0x50 &&
      decoded[2] === 0x4e &&
      decoded[3] === 0x47 &&
      decoded[4] === 0x0d &&
      decoded[5] === 0x0a &&
      decoded[6] === 0x1a &&
      decoded[7] === 0x0a;
    if (!isPng) return invalid('Uploaded avatar is not a valid PNG image.');
  } else if (kind === 'webp') {
    const isWebp =
      decoded.length >= 12 &&
      decoded[0] === 0x52 && // R
      decoded[1] === 0x49 && // I
      decoded[2] === 0x46 && // F
      decoded[3] === 0x46 && // F
      decoded[8] === 0x57 && // W
      decoded[9] === 0x45 && // E
      decoded[10] === 0x42 && // B
      decoded[11] === 0x50;   // P
    if (!isWebp) return invalid('Uploaded avatar is not a valid WebP image.');
  }

  return trimmed;
}

export interface BulletinAttachmentInput {
  fileName: string;
  mimeType: string;
  type: 'pdf' | 'image';
  dataBase64: string | null;
  externalUrl: string | null;
}

function parseBulletinAttachment(value: unknown): BulletinAttachmentInput | null {
  if (value === undefined || value === null) return null;
  const obj = asObject(value, 'attachment');
  const fileName = requiredText(obj.fileName, 'attachment.fileName', 160);
  const mimeType = oneOf(obj.mimeType, ALLOWED_ATTACHMENT_MIMES, 'attachment.mimeType');
  const type: 'pdf' | 'image' = mimeType === 'application/pdf' ? 'pdf' : 'image';
  if (obj.externalUrl !== undefined && obj.externalUrl !== null && String(obj.externalUrl).trim() !== '') {
    return invalid('External URL attachments are not supported. Upload a PDF or JPEG file instead.');
  }
  const rawBase64 = optionalText(obj.dataBase64, MAX_ATTACHMENT_BASE64_LENGTH);
  if (!rawBase64) {
    return invalid('Bulletin attachment requires an uploaded PDF or JPEG file.');
  }
  const cleanBase64 = rawBase64.replace(/\s+/g, '');
  const decoded = Buffer.from(cleanBase64, 'base64');
  if (decoded.length === 0 || decoded.length > MAX_ATTACHMENT_BINARY_BYTES) {
    return invalid('Bulletin attachment must be a valid PDF or JPEG file of 3 MB or less.');
  }
  // Verify binary magic bytes to reject spoofed extensions / non-PDF/JPEG files.
  if (mimeType === 'application/pdf') {
    const isPdf =
      decoded.length >= 5 &&
      decoded[0] === 0x25 && // %
      decoded[1] === 0x50 && // P
      decoded[2] === 0x44 && // D
      decoded[3] === 0x46 && // F
      decoded[4] === 0x2d;   // -
    if (!isPdf) {
      return invalid('Uploaded file is not a valid PDF document.');
    }
  } else if (mimeType === 'image/jpeg') {
    const isJpeg =
      decoded.length >= 3 &&
      decoded[0] === 0xff &&
      decoded[1] === 0xd8 &&
      decoded[2] === 0xff;
    if (!isJpeg) {
      return invalid('Uploaded file is not a valid JPEG image.');
    }
  }
  return { fileName, mimeType, type, dataBase64: cleanBase64, externalUrl: null };
}

export function validateCreateStudentInput(raw: unknown) {
  const data = asObject(raw, 'student');
  const displayName = requiredText(data.displayName, 'displayName', 120);
  let matricNumber: string;
  let loginEmail: string;
  try {
    matricNumber = normalizeMatricNumber(data.matricNumber);
    loginEmail = studentEmailAlias(matricNumber);
  } catch (err) {
    return invalid(err instanceof Error ? err.message : 'Enter a valid matric number.');
  }
  const password = typeof data.password === 'string' ? data.password : '';
  if (password.length < 8 || password.length > 128) {
    return invalid('Password must be between 8 and 128 characters.');
  }
  const status = oneOf(data.status, ['active', 'inactive'] as const, 'status', 'active');
  const academicStatus = oneOf(data.academicStatus, ACADEMIC_STATUSES, 'academicStatus', 'enrolled');

  return {
    displayName,
    matricNumber,
    loginEmail,
    password,
    status,
    contactEmail: optionalText(data.contactEmail, 160),
    phone: optionalText(data.phone, 40),
    icNumberMasked: optionalText(data.icNumberMasked, 32),
    programme: optionalText(data.programme, 120) ?? 'Diploma in Information Technology',
    academicStatus,
    currentSemesterId: optionalText(data.currentSemesterId, 64),
    sponsor: optionalText(data.sponsor, 160),
    guardian: parseGuardian(data.guardian),
    guardian2: parseGuardian(data.guardian2),
    avatarDataUrl: parseAvatarDataUrl(data.avatarDataUrl),
  };
}

export function validateUpdateStudentProfileInput(raw: unknown) {
  const data = asObject(raw, 'studentProfile');
  const studentUid = requiredId(data.studentUid, 'studentUid');
  const fields: Record<string, unknown> = {};

  if (data.displayName !== undefined) {
    fields.displayName = requiredText(data.displayName, 'displayName', 120);
  }
  if (data.contactEmail !== undefined) fields.contactEmail = optionalText(data.contactEmail, 160);
  if (data.phone !== undefined) fields.phone = optionalText(data.phone, 40);
  if (data.icNumberMasked !== undefined) fields.icNumberMasked = optionalText(data.icNumberMasked, 32);
  if (data.programme !== undefined) fields.programme = optionalText(data.programme, 120);
  if (data.academicStatus !== undefined) {
    fields.academicStatus = oneOf(data.academicStatus, ACADEMIC_STATUSES, 'academicStatus');
  }
  if (data.currentSemesterId !== undefined) {
    fields.currentSemesterId = optionalText(data.currentSemesterId, 64);
  }
  if (data.sponsor !== undefined) fields.sponsor = optionalText(data.sponsor, 160);
  if (data.guardian !== undefined) fields.guardian = parseGuardian(data.guardian);
  if (data.guardian2 !== undefined) fields.guardian2 = parseGuardian(data.guardian2);
  if (data.avatarDataUrl !== undefined) {
    fields.avatarDataUrl = parseAvatarDataUrl(data.avatarDataUrl);
  }

  if (Object.keys(fields).length === 0) {
    return invalid('At least one profile field is required to update.');
  }

  return { studentUid, fields };
}

export function validateCreateLecturerInput(raw: unknown) {
  const data = asObject(raw, 'lecturer');
  const displayName = requiredText(data.displayName, 'displayName', 120);
  let normalizedStaffId: string;
  let loginEmail: string;
  try {
    normalizedStaffId = normalizeStaffId(data.staffId);
    loginEmail = staffEmailAlias(normalizedStaffId);
  } catch (err) {
    return invalid(err instanceof Error ? err.message : 'Enter a valid staff ID.');
  }
  const password = typeof data.password === 'string' ? data.password : '';
  if (password.length < 8 || password.length > 128) {
    return invalid('Password must be between 8 and 128 characters.');
  }
  const employmentStatus = oneOf(data.employmentStatus, EMPLOYMENT_STATUSES, 'employmentStatus', 'active');
  const accountStatus: 'active' | 'inactive' = employmentStatus === 'inactive' ? 'inactive' : 'active';
  const dateJoined = data.dateJoined ? validDateOnly(data.dateJoined, 'dateJoined') : null;

  return {
    displayName,
    staffId: normalizedStaffId.toUpperCase(),
    loginEmail,
    password,
    department: optionalText(data.department, 120) ?? 'Information Technology',
    contactEmail: optionalText(data.contactEmail, 160),
    employmentStatus,
    accountStatus,
    dateJoined,
  };
}

export function validateUpdateLecturerProfileInput(raw: unknown) {
  const data = asObject(raw, 'lecturerProfile');
  const lecturerUid = requiredId(data.lecturerUid, 'lecturerUid');
  const fields: Record<string, unknown> = {};

  if (data.displayName !== undefined) {
    fields.displayName = requiredText(data.displayName, 'displayName', 120);
  }
  if (data.department !== undefined) {
    fields.department = optionalText(data.department, 120);
  }
  if (data.contactEmail !== undefined) {
    const email = optionalText(data.contactEmail, 160);
    fields.contactEmail = email;
    if (email) {
      fields.email = email;
    }
  }
  if (data.employmentStatus !== undefined) {
    const emp = oneOf(data.employmentStatus, EMPLOYMENT_STATUSES, 'employmentStatus');
    fields.employmentStatus = emp;
    fields.status = emp === 'inactive' ? 'inactive' : 'active';
  }
  if (data.dateJoined !== undefined) {
    fields.dateJoined = data.dateJoined ? validDateOnly(data.dateJoined, 'dateJoined') : null;
  }

  if (Object.keys(fields).length === 0) {
    return invalid('At least one lecturer field is required to update.');
  }

  return { lecturerUid, fields };
}

export function validateCourseInput(raw: unknown) {
  const data = asObject(raw, 'course');
  const courseName = requiredText(data.courseName, 'courseName', 160);
  const courseCode = optionalText(data.courseCode, 32);
  let creditHours: number | null = null;
  if (data.creditHours !== undefined && data.creditHours !== null && data.creditHours !== '') {
    const num = Number(data.creditHours);
    if (!Number.isFinite(num) || num < 0 || num > 120) {
      return invalid('creditHours must be a valid number between 0 and 120.');
    }
    creditHours = num;
  }
  const courseId = data.courseId
    ? requiredId(data.courseId, 'courseId')
    : courseCode
      ? courseCode.replace(/[^a-zA-Z0-9_-]/g, '')
      : courseName
          .toLowerCase()
          .replace(/[^a-z0-9]+/g, '-')
          .replace(/^-|-$/g, '')
          .slice(0, 64);

  if (!courseId) return invalid('Unable to derive a valid courseId.');

  return {
    courseId,
    courseCode,
    courseName,
    creditHours,
    programme: optionalText(data.programme, 120) ?? 'DIT',
    faculty: optionalText(data.faculty, 160) ?? 'Faculty of Computing & IT',
    programmeLevel: optionalText(data.programmeLevel, 64) ?? 'Diploma',
    status: oneOf(data.status, ['active', 'draft', 'archived'] as const, 'status', 'active'),
    description: optionalText(data.description, 500),
  };
}

export interface ValidatedScheduleSlot {
  scheduleDay: string;
  startTime: string;
  endTime: string;
  venue: string;
  slotStatus: 'confirmed' | 'tentative';
  notes: string | null;
}

export function validateCourseOfferingInput(raw: unknown) {
  const data = asObject(raw, 'courseOffering');
  const courseId = requiredId(data.courseId, 'courseId');
  const semesterId = requiredId(data.semesterId, 'semesterId');
  const lecturerUid = requiredId(data.lecturerUid, 'lecturerUid');
  const groupId = requiredId(data.groupId, 'groupId');
  const offeringId = data.offeringId
    ? requiredId(data.offeringId, 'offeringId')
    : `${semesterId}_${courseId}_${groupId}`;

  if (!Array.isArray(data.schedule) || data.schedule.length === 0) {
    return invalid('At least one schedule slot is required.');
  }

  const schedule: ValidatedScheduleSlot[] = data.schedule.map((slotRaw) => {
    const slot = asObject(slotRaw, 'schedule slot');
    const scheduleDay = oneOf(slot.scheduleDay, VALID_DAYS, 'scheduleDay');
    const startTime = validTime24(slot.startTime, 'startTime');
    const endTime = validTime24(slot.endTime, 'endTime');
    if (endTime <= startTime) {
      return invalid('endTime must be later than startTime.');
    }
    const venue = requiredText(slot.venue, 'venue', 120);
    const slotStatus = oneOf(slot.slotStatus, ['confirmed', 'tentative'] as const, 'slotStatus', 'confirmed');
    const notes = optionalText(slot.notes ?? slot.remark, 160);
    return { scheduleDay, startTime, endTime, venue, slotStatus, notes };
  });

  return { offeringId, courseId, semesterId, lecturerUid, groupId, schedule };
}

export interface ScheduleConflict {
  conflictingOfferingId: string;
  scheduleDay: string;
  startTime: string;
  endTime: string;
  reason: 'venue_conflict' | 'lecturer_conflict';
}

export function detectScheduleConflicts(
  candidate: {
    offeringId: string;
    lecturerUid: string;
    schedule: readonly { scheduleDay: string; startTime: string; endTime: string; venue: string }[];
  },
  existingOfferings: readonly {
    offeringId: string;
    lecturerUid: string;
    schedule: readonly { scheduleDay?: unknown; startTime?: unknown; endTime?: unknown; venue?: unknown }[];
  }[],
): ScheduleConflict[] {
  const conflicts: ScheduleConflict[] = [];
  for (const existing of existingOfferings) {
    if (existing.offeringId === candidate.offeringId) continue;
    for (const a of candidate.schedule) {
      for (const b of existing.schedule) {
        if (b.scheduleDay !== a.scheduleDay) continue;
        if (typeof b.startTime !== 'string' || typeof b.endTime !== 'string') continue;
        const overlaps = a.startTime < b.endTime && b.startTime < a.endTime;
        if (!overlaps) continue;
        if (typeof b.venue === 'string' && b.venue.trim().toLowerCase() === a.venue.trim().toLowerCase()) {
          conflicts.push({
            conflictingOfferingId: existing.offeringId,
            scheduleDay: a.scheduleDay,
            startTime: a.startTime,
            endTime: a.endTime,
            reason: 'venue_conflict',
          });
        } else if (existing.lecturerUid === candidate.lecturerUid) {
          conflicts.push({
            conflictingOfferingId: existing.offeringId,
            scheduleDay: a.scheduleDay,
            startTime: a.startTime,
            endTime: a.endTime,
            reason: 'lecturer_conflict',
          });
        }
      }
    }
  }
  return conflicts;
}

export function validateBulletinInput(raw: unknown) {
  const data = asObject(raw, 'bulletin');
  return {
    bulletinId: data.bulletinId ? requiredId(data.bulletinId, 'bulletinId') : null,
    title: requiredText(data.title, 'title', 180),
    body: requiredText(data.body, 'body', 4000),
    category: oneOf(data.category, BULLETIN_CATEGORIES, 'category', 'university'),
    audience: oneOf(data.audience, BULLETIN_AUDIENCES, 'audience', 'all_students'),
    authorLabel: optionalText(data.authorLabel, 120) ?? 'University Administration',
    status: oneOf(data.status, BULLETIN_STATUSES, 'status', 'draft'),
    publishDate: data.publishDate ? validDateOnly(data.publishDate, 'publishDate') : null,
    eventDate: optionalText(data.eventDate, 80),
    eventTime: optionalText(data.eventTime, 80),
    eventVenue: optionalText(data.eventVenue, 160),
    eventDeadline: optionalText(data.eventDeadline, 80),
    logoDataUrl: parseAvatarDataUrl(data.logoDataUrl),
    removeLogo: data.removeLogo === true,
    attachment: parseBulletinAttachment(data.attachment),
    removeAttachment: data.removeAttachment === true,
  };
}

export function validateCalendarEventInput(raw: unknown) {
  const data = asObject(raw, 'calendarEvent');
  const startDate = validDateOnly(data.startDate, 'startDate');
  const endDate = validDateOnly(data.endDate, 'endDate');
  if (endDate < startDate) {
    return invalid('endDate must be on or after startDate.');
  }
  return {
    eventId: data.eventId ? requiredId(data.eventId, 'eventId') : null,
    title: requiredText(data.title, 'title', 180),
    eventType: oneOf(data.eventType, CALENDAR_TYPES, 'eventType', 'academic'),
    startDate,
    endDate,
    academicSession: requiredText(data.academicSession, 'academicSession', 32),
    semesterId: optionalText(data.semesterId, 64),
    description: optionalText(data.description, 1000),
    status: oneOf(data.status, CALENDAR_STATUSES, 'status', 'draft'),
  };
}

export function academicResultDocumentId(semesterId: string, courseId: string, studentUid: string): string {
  return `${requiredId(semesterId, 'semesterId')}_${requiredId(courseId, 'courseId')}_${requiredId(studentUid, 'studentUid')}`;
}

export const UNIVERSITY_GRADE_POINTS: Record<string, number> = {
  A: 4.0,
  'A-': 3.67,
  'B+': 3.33,
  B: 3.0,
  'B-': 2.67,
  'C+': 2.33,
  C: 2.0,
  'C-': 1.67,
  'D+': 1.33,
  D: 1.0,
  F: 0.0,
};

/**
 * Official USAS continuous mark-to-grade and pointer calculation:
 * - Marks 80-100 => A (4.00)
 * - Marks 35-79  => linear pointer `1.00 + (roundedMark - 35) / 15`
 *   matching every USAS Petunjuk Gred anchor (75=3.67, 70=3.33, 65=3.00,
 *   60=2.67, 55=2.33, 50=2.00, 45=1.67, 40=1.33, 35=1.00) with per-mark steps.
 * - Marks 0-34   => F (0.00)
 * - Pointer <= 1.99 is Fail; >= 2.00 is Pass.
 */
export function calculateUsasGradeFromMark(rawMark: unknown): {
  totalMark: number;
  roundedMark: number;
  grade: string;
  gradePoint: number;
  passed: boolean;
} {
  const numeric = typeof rawMark === 'number' ? rawMark : Number(rawMark);
  if (rawMark === null || rawMark === undefined || rawMark === '' || !Number.isFinite(numeric)) {
    return invalid('totalMark must be a valid number between 0 and 100.');
  }
  if (numeric < 0 || numeric > 100) {
    return invalid('totalMark must be between 0 and 100.');
  }
  const totalMark = Math.round(numeric * 100) / 100;
  const roundedMark = Math.round(totalMark);

  let grade: string;
  if (roundedMark >= 80) grade = 'A';
  else if (roundedMark >= 75) grade = 'A-';
  else if (roundedMark >= 70) grade = 'B+';
  else if (roundedMark >= 65) grade = 'B';
  else if (roundedMark >= 60) grade = 'B-';
  else if (roundedMark >= 55) grade = 'C+';
  else if (roundedMark >= 50) grade = 'C';
  else if (roundedMark >= 45) grade = 'C-';
  else if (roundedMark >= 40) grade = 'D+';
  else if (roundedMark >= 35) grade = 'D';
  else grade = 'F';

  const gradePoint =
    roundedMark >= 80
      ? 4.0
      : roundedMark < 35
        ? 0.0
        : Number((1.0 + (roundedMark - 35) / 15).toFixed(2));

  return {
    totalMark,
    roundedMark,
    grade,
    gradePoint,
    passed: gradePoint >= 2.0,
  };
}

export type MarkComponentType = 'carry' | 'exam';
const MARK_COMPONENT_TYPES = ['carry', 'exam'] as const;
const LOCK_SCOPES = ['semester', 'offering'] as const;
const PUBLISH_SCOPES = ['offering', 'semester'] as const;
const PUBLISH_ACTIONS = ['publish', 'unpublish'] as const;
const UNLOCK_DECISIONS = ['approved', 'rejected'] as const;

export function resolveEffectiveMarkLock(options: {
  semesterLocked?: unknown;
  offeringOverride?: unknown;
}): boolean {
  if (options.offeringOverride === true) return true;
  if (options.offeringOverride === false) return false;
  return options.semesterLocked === true;
}

export function combineCarryAndExamMarks(
  carryMark: number | null,
  examMark: number | null,
): {
  isComplete: boolean;
  carryMark: number | null;
  examMark: number | null;
  totalMark: number | null;
  grade: string;
  gradePoint: number;
  passed: boolean;
} {
  if (carryMark === null || examMark === null) {
    return {
      isComplete: false,
      carryMark,
      examMark,
      totalMark: null,
      grade: '',
      gradePoint: 0,
      passed: false,
    };
  }
  const combined = Math.round((carryMark + examMark) * 100) / 100;
  const computed = calculateUsasGradeFromMark(combined);
  return {
    isComplete: true,
    carryMark,
    examMark,
    totalMark: computed.totalMark,
    grade: computed.grade,
    gradePoint: computed.gradePoint,
    passed: computed.passed,
  };
}

export function validateLecturerMarkEntryInput(raw: unknown): {
  courseOfferingId: string;
  studentUid: string;
  markType: MarkComponentType;
  mark: number;
} {
  const data = asObject(raw, 'lecturerMarkEntry');
  const courseOfferingId = requiredId(data.courseOfferingId, 'courseOfferingId');
  const studentUid = requiredId(data.studentUid, 'studentUid');
  const markType = oneOf(data.markType, MARK_COMPONENT_TYPES, 'markType');
  const maxAllowed = markType === 'carry' ? 60 : 40;
  const rawMark = data.mark;
  const numeric = typeof rawMark === 'number' ? rawMark : Number(rawMark);
  if (rawMark === null || rawMark === undefined || rawMark === '' || !Number.isFinite(numeric)) {
    return invalid(`${markType === 'carry' ? 'Carry' : 'Exam'} mark must be a valid number between 0 and ${maxAllowed}.`);
  }
  if (numeric < 0 || numeric > maxAllowed) {
    return invalid(`${markType === 'carry' ? 'Carry' : 'Exam'} mark must be between 0 and ${maxAllowed}.`);
  }
  const mark = Math.round(numeric * 100) / 100;
  return { courseOfferingId, studentUid, markType, mark };
}

export function validateGradeLockConfigInput(raw: unknown): {
  scope: 'semester' | 'offering';
  targetId: string;
  markType: MarkComponentType;
  locked: boolean | null;
} {
  const data = asObject(raw, 'gradeLockConfig');
  const scope = oneOf(data.scope, LOCK_SCOPES, 'scope');
  const targetId = requiredId(data.targetId, 'targetId');
  const markType = oneOf(data.markType, MARK_COMPONENT_TYPES, 'markType');
  if (data.locked === null) {
    if (scope !== 'offering') {
      return invalid('locked must be a boolean for semester scope.');
    }
    return { scope, targetId, markType, locked: null };
  }
  if (typeof data.locked !== 'boolean') {
    return invalid('locked must be a boolean (or null to clear an offering override).');
  }
  return { scope, targetId, markType, locked: data.locked };
}

export function validateGradeUnlockRequestInput(raw: unknown): {
  courseOfferingId: string;
  markType: MarkComponentType;
  reason: string;
} {
  const data = asObject(raw, 'gradeUnlockRequest');
  const courseOfferingId = requiredId(data.courseOfferingId, 'courseOfferingId');
  const markType = oneOf(data.markType, MARK_COMPONENT_TYPES, 'markType');
  const reason = requiredText(data.reason, 'reason', 500);
  if (reason.length < 5) {
    return invalid('reason must be at least 5 characters.');
  }
  return { courseOfferingId, markType, reason };
}

export function validateResolveGradeUnlockRequestInput(raw: unknown): {
  requestId: string;
  decision: 'approved' | 'rejected';
  reviewNote: string | null;
} {
  const data = asObject(raw, 'resolveGradeUnlockRequest');
  const requestId = requiredId(data.requestId, 'requestId');
  const decision = oneOf(data.decision, UNLOCK_DECISIONS, 'decision');
  const reviewNote = optionalText(data.reviewNote, 500);
  return { requestId, decision, reviewNote };
}

export function validatePublishGradesInput(raw: unknown): {
  scope: 'offering' | 'semester';
  targetId: string;
  action: 'publish' | 'unpublish';
} {
  const data = asObject(raw, 'publishGrades');
  const scope = oneOf(data.scope, PUBLISH_SCOPES, 'scope');
  const targetId = requiredId(data.targetId, 'targetId');
  const action = oneOf(data.action, PUBLISH_ACTIONS, 'action', 'publish');
  return { scope, targetId, action };
}

export function validateLecturerAcademicResultInput(raw: unknown) {
  const data = asObject(raw, 'lecturerAcademicResult');
  const courseOfferingId = requiredId(data.courseOfferingId, 'courseOfferingId');
  const studentUid = requiredId(data.studentUid, 'studentUid');
  const computed = calculateUsasGradeFromMark(data.totalMark);
  // Lecturers always save as draft; only Super Admin may publish to the Student App.
  const status = 'draft' as const;
  return {
    courseOfferingId,
    studentUid,
    totalMark: computed.totalMark,
    grade: computed.grade,
    gradePoint: computed.gradePoint,
    passed: computed.passed,
    status,
  };
}

export function validateAcademicResultInput(raw: unknown) {
  const data = asObject(raw, 'academicResult');
  const studentUid = requiredId(data.studentUid, 'studentUid');
  const semesterId = requiredId(data.semesterId, 'semesterId');
  const courseId = requiredId(data.courseId, 'courseId');
  const grade = requiredText(data.grade, 'grade', 8).toUpperCase();
  const gradePoint = Number(data.gradePoint);
  if (!Number.isFinite(gradePoint) || gradePoint < 0 || gradePoint > 4) {
    return invalid('gradePoint must be between 0.00 and 4.00.');
  }
  const status = oneOf(data.status, RESULT_STATUSES, 'status', 'draft');
  return { studentUid, semesterId, courseId, grade, gradePoint, status };
}

export function validateSupportTicketInput(raw: unknown) {
  const data = asObject(raw, 'supportTicket');
  const category = oneOf(data.category, TICKET_CATEGORIES, 'category', 'Technical');
  const description = requiredText(data.description, 'description', 2000);
  const subject = optionalText(data.subject, 160) ?? `${category} Issue`;
  const priority = oneOf(data.priority, TICKET_PRIORITIES, 'priority', 'medium');
  return { subject, category, description, priority };
}

export function validateUpdateSupportTicketInput(raw: unknown) {
  const data = asObject(raw, 'supportTicketUpdate');
  const ticketId = requiredId(data.ticketId, 'ticketId');
  const status = oneOf(data.status, TICKET_STATUSES, 'status');
  const priority = data.priority !== undefined ? oneOf(data.priority, TICKET_PRIORITIES, 'priority') : undefined;
  const resolutionNote = data.resolutionNote !== undefined ? optionalText(data.resolutionNote, 1000) : undefined;
  return { ticketId, status, priority, resolutionNote };
}

export function validateDailyQuoteInput(raw: unknown) {
  const data = asObject(raw, 'dailyQuote');
  const quoteId = data.quoteId ? requiredId(data.quoteId, 'quoteId') : null;
  const quoteText = requiredText(data.quoteText, 'quoteText', 280);
  if (quoteText.length < 5) {
    return invalid('quoteText must be at least 5 characters.');
  }
  const author = requiredText(data.author, 'author', 80);
  const category = oneOf(data.category, QUOTE_CATEGORIES, 'category', 'Stoicism');
  const status = oneOf(data.status, QUOTE_STATUSES, 'status', 'active');
  return { quoteId, quoteText, author, category, status };
}

const DELETABLE_PORTAL_ENTITIES = [
  'course',
  'courseOffering',
  'bulletin',
  'calendarEvent',
  'dailyQuote',
] as const;

export type DeletablePortalEntity = (typeof DELETABLE_PORTAL_ENTITIES)[number];

export function validateDeletePortalRecordInput(raw: unknown): {
  entityType: DeletablePortalEntity;
  collectionName: string;
  recordId: string;
} {
  const data = asObject(raw, 'deletePortalRecord');
  const entityType = oneOf(data.entityType, DELETABLE_PORTAL_ENTITIES, 'entityType');
  const recordId = requiredId(data.recordId, 'recordId');
  const collectionByEntity: Record<DeletablePortalEntity, string> = {
    course: 'courses',
    courseOffering: 'courseOfferings',
    bulletin: 'bulletins',
    calendarEvent: 'calendarEvents',
    dailyQuote: 'dailyQuotes',
  };
  return {
    entityType,
    collectionName: collectionByEntity[entityType],
    recordId,
  };
}

export function validateResetUserPasswordInput(raw: unknown): {
  targetUid: string;
  newPassword: string;
} {
  const data = asObject(raw, 'resetUserPassword');
  const targetUid = requiredId(data.targetUid, 'targetUid');
  const newPassword = typeof data.newPassword === 'string' ? data.newPassword : '';
  if (newPassword.trim().length < 8 || newPassword.length > 128) {
    return invalid('newPassword must be between 8 and 128 characters.');
  }
  return { targetUid, newPassword };
}

export function canResetTargetRole(callerRole: string, targetRole: unknown): boolean {
  if (targetRole === 'student' || targetRole === 'lecturer') {
    return callerRole === 'admin' || callerRole === 'super_admin';
  }
  if (targetRole === 'admin') {
    return callerRole === 'super_admin';
  }
  return false;
}
