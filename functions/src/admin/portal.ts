import { randomBytes } from 'node:crypto';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { enrollmentDocumentId } from '../academics';
import { requireActiveIdentity } from '../authorization/guard';
import { recordAuditLog } from './audit';
import {
  AdminDomainError,
  academicResultDocumentId,
  combineCarryAndExamMarks,
  detectScheduleConflicts,
  resolveEffectiveMarkLock,
  validateBulletinInput,
  validateCalendarEventInput,
  validateCourseInput,
  validateCourseOfferingInput,
  validateDailyQuoteInput,
  validateDeletePortalRecordInput,
  validateGradeLockConfigInput,
  validateGradeUnlockRequestInput,
  validateLecturerAcademicResultInput,
  validateLecturerMarkEntryInput,
  validatePublishGradesInput,
  validateResolveGradeUnlockRequestInput,
  validateSupportTicketInput,
  validateUpdateSupportTicketInput,
} from './domain';

const firestore = getFirestore();
const ADMIN_ROLES = ['admin', 'super_admin'] as const;
const SUPER_ADMIN_ROLES = ['super_admin'] as const;
const ATTACHMENT_CHUNK_SIZE = 650_000; // safely under Firestore 1 MiB doc limit

async function deleteAttachmentChunks(bulletinId: string): Promise<void> {
  const chunksSnap = await firestore
    .collection('bulletinAttachments')
    .doc(bulletinId)
    .collection('chunks')
    .get();
  if (chunksSnap.empty) return;
  const batch = firestore.batch();
  for (const doc of chunksSnap.docs) {
    batch.delete(doc.ref);
  }
  await batch.commit();
}

function rethrow(error: unknown): never {
  if (error instanceof HttpsError) throw error;
  if (error instanceof AdminDomainError) throw new HttpsError(error.code, error.message);
  throw new HttpsError('internal', 'Portal operation failed.');
}

function requiredId(value: unknown, field: string): string {
  if (typeof value !== 'string' || value.trim() === '' || value.includes('/')) {
    throw new HttpsError('invalid-argument', `${field} is required.`);
  }
  return value.trim();
}

export const upsertCourse = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ADMIN_ROLES);
    const input = validateCourseInput(request.data);
    const ref = firestore.collection('courses').doc(input.courseId);
    const existing = await ref.get();
    const now = FieldValue.serverTimestamp();
    await ref.set(
      {
        courseCode: input.courseCode,
        courseName: input.courseName,
        creditHours: input.creditHours,
        programme: input.programme,
        faculty: input.faculty,
        programmeLevel: input.programmeLevel,
        status: input.status,
        description: input.description,
        confirmationStatus: input.courseCode ? 'confirmed_reference' : 'pending_confirmation',
        dataClassification: 'synthetic_demo',
        ...(existing.exists ? {} : { createdAt: now }),
        updatedAt: now,
      },
      { merge: true },
    );
    await recordAuditLog(caller, {
      action: 'upsert_course',
      targetType: 'course',
      targetId: input.courseId,
      summary: `${existing.exists ? 'Updated' : 'Created'} course ${input.courseCode ?? input.courseId} (${input.courseName})`,
    });
    return { courseId: input.courseId, created: !existing.exists };
  } catch (error) {
    return rethrow(error);
  }
});

export const upsertCourseOffering = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ADMIN_ROLES);
    const input = validateCourseOfferingInput(request.data);

    const [courseDoc, semesterDoc, lecturerDoc, semesterOfferingsSnap] = await Promise.all([
      firestore.collection('courses').doc(input.courseId).get(),
      firestore.collection('semesters').doc(input.semesterId).get(),
      firestore.collection('users').doc(input.lecturerUid).get(),
      firestore.collection('courseOfferings').where('semesterId', '==', input.semesterId).get(),
    ]);

    if (!courseDoc.exists) throw new HttpsError('not-found', 'Course was not found.');
    if (!semesterDoc.exists) throw new HttpsError('not-found', 'Semester was not found.');
    if (
      !lecturerDoc.exists ||
      lecturerDoc.data()?.role !== 'lecturer' ||
      lecturerDoc.data()?.status !== 'active'
    ) {
      throw new HttpsError('failed-precondition', 'Assigned lecturer must be an active lecturer account.');
    }

    const course = courseDoc.data()!;
    const semester = semesterDoc.data()!;
    const lecturerName =
      typeof lecturerDoc.data()?.displayName === 'string'
        ? (lecturerDoc.data()!.displayName as string)
        : null;

    const existingOfferings = semesterOfferingsSnap.docs.map((doc) => ({
      offeringId: doc.id,
      lecturerUid: String(doc.data().lecturerUid ?? ''),
      schedule: Array.isArray(doc.data().schedule) ? doc.data().schedule : [],
    }));
    const conflicts = detectScheduleConflicts(
      {
        offeringId: input.offeringId,
        lecturerUid: input.lecturerUid,
        schedule: input.schedule,
      },
      existingOfferings,
    );

    const scheduleEntries = input.schedule.map((slot) => ({
      scheduleType: 'recurring_weekly',
      classDate: null,
      scheduleDay: slot.scheduleDay,
      courseCode: course.courseCode ?? null,
      courseName: course.courseName ?? input.courseId,
      groupId: input.groupId,
      startTime: slot.startTime,
      endTime: slot.endTime,
      venue: slot.venue,
      lecturerUid: input.lecturerUid,
      lecturerName,
      slotStatus: slot.slotStatus,
      attendanceStatus: null,
      notes: slot.notes ?? null,
    }));

    const ref = firestore.collection('courseOfferings').doc(input.offeringId);
    const existing = await ref.get();
    const now = FieldValue.serverTimestamp();

    await ref.set(
      {
        courseId: input.courseId,
        courseCode: course.courseCode ?? null,
        courseName: course.courseName ?? input.courseId,
        semesterId: input.semesterId,
        academicSession: semester.academicSession ?? '2026/2027',
        semesterNumber: semester.semesterNumber ?? 1,
        lecturerUid: input.lecturerUid,
        lecturerName,
        groupId: input.groupId,
        schedule: scheduleEntries,
        venue: scheduleEntries[0].venue,
        status: 'representative_synthetic',
        confirmationStatus: 'pending_official_offering',
        dataClassification: 'synthetic_demo',
        ...(existing.exists ? {} : { createdAt: now }),
        updatedAt: now,
      },
      { merge: true },
    );

    await recordAuditLog(caller, {
      action: 'upsert_course_offering',
      targetType: 'courseOffering',
      targetId: input.offeringId,
      summary: `${existing.exists ? 'Updated' : 'Created'} offering ${input.offeringId}`,
    });
    return { offeringId: input.offeringId, created: !existing.exists, conflicts };
  } catch (error) {
    return rethrow(error);
  }
});

export const assignStudentEnrollment = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ADMIN_ROLES);
    const studentUid = requiredId(request.data?.studentUid, 'studentUid');
    const courseOfferingId = requiredId(request.data?.courseOfferingId, 'courseOfferingId');
    const status =
      request.data?.status === 'pending' || request.data?.status === 'enrolled'
        ? (request.data.status as 'enrolled' | 'pending')
        : 'enrolled';

    const [studentDoc, offeringDoc] = await Promise.all([
      firestore.collection('users').doc(studentUid).get(),
      firestore.collection('courseOfferings').doc(courseOfferingId).get(),
    ]);
    if (!studentDoc.exists || studentDoc.data()?.role !== 'student') {
      throw new HttpsError('not-found', 'Student account was not found.');
    }
    if (!offeringDoc.exists) {
      throw new HttpsError('not-found', 'Course offering was not found.');
    }
    const offering = offeringDoc.data()!;
    const enrollmentId = enrollmentDocumentId(courseOfferingId, studentUid);
    const ref = firestore.collection('enrollments').doc(enrollmentId);
    const existing = await ref.get();
    const now = FieldValue.serverTimestamp();

    await ref.set(
      {
        studentUid,
        courseOfferingId,
        courseId: offering.courseId,
        semesterId: offering.semesterId,
        academicSession: offering.academicSession ?? '2026/2027',
        groupId: offering.groupId,
        status,
        dataClassification: 'synthetic_demo',
        ...(existing.exists ? {} : { createdAt: now }),
        updatedAt: now,
      },
      { merge: true },
    );

    const studentData = studentDoc.data()!;
    const studentName =
      typeof studentData.displayName === 'string' && studentData.displayName.trim()
        ? studentData.displayName.trim()
        : studentUid;
    const studentMatric =
      typeof studentData.matricNumber === 'string' && studentData.matricNumber.trim()
        ? ` (${studentData.matricNumber.trim().toUpperCase()})`
        : '';

    await recordAuditLog(caller, {
      action: 'assign_enrollment',
      category: 'academics',
      targetType: 'enrollment',
      targetId: enrollmentId,
      summary: `Assigned ${studentName}${studentMatric} to ${offering.courseId} · ${offering.groupId} (${status})`,
    });
    return { enrollmentId, status, created: !existing.exists };
  } catch (error) {
    return rethrow(error);
  }
});

export const updateEnrollmentStatus = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ADMIN_ROLES);
    const enrollmentId = requiredId(request.data?.enrollmentId, 'enrollmentId');
    const status = request.data?.status;
    if (status !== 'enrolled' && status !== 'pending' && status !== 'dropped' && status !== 'rejected') {
      throw new HttpsError('invalid-argument', 'status must be enrolled, pending, dropped, or rejected.');
    }
    const ref = firestore.collection('enrollments').doc(enrollmentId);
    const existing = await ref.get();
    if (!existing.exists) throw new HttpsError('not-found', 'Enrollment record was not found.');
    await ref.update({ status, updatedAt: FieldValue.serverTimestamp() });
    await recordAuditLog(caller, {
      action: 'update_enrollment_status',
      targetType: 'enrollment',
      targetId: enrollmentId,
      summary: `Updated enrollment ${enrollmentId} to ${status}`,
    });
    return { enrollmentId, status };
  } catch (error) {
    return rethrow(error);
  }
});

export const upsertBulletin = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ADMIN_ROLES);
    const input = validateBulletinInput(request.data);
    const ref = input.bulletinId
      ? firestore.collection('bulletins').doc(input.bulletinId)
      : firestore.collection('bulletins').doc();
    const existing = input.bulletinId ? await ref.get() : null;
    const now = FieldValue.serverTimestamp();

    const attachmentRef = firestore.collection('bulletinAttachments').doc(ref.id);
    const existingData = existing?.exists ? existing.data() : null;

    let logoDataUrl = (existingData?.logoDataUrl as string | null) ?? null;
    if (input.removeLogo) {
      logoDataUrl = null;
    } else if (input.logoDataUrl) {
      logoDataUrl = input.logoDataUrl;
    }

    let attachmentName = (existingData?.attachmentName as string | null) ?? null;
    let attachmentType = (existingData?.attachmentType as string | null) ?? null;
    let attachmentMimeType = (existingData?.attachmentMimeType as string | null) ?? null;
    let attachmentUrl = (existingData?.attachmentUrl as string | null) ?? null;
    let hasInlineAttachment = Boolean(existingData?.hasInlineAttachment);

    if (input.removeAttachment) {
      attachmentName = null;
      attachmentType = null;
      attachmentMimeType = null;
      attachmentUrl = null;
      hasInlineAttachment = false;
      await deleteAttachmentChunks(ref.id).catch(() => {});
      await attachmentRef.delete().catch(() => {});
    } else if (input.attachment) {
      attachmentName = input.attachment.fileName;
      attachmentType = input.attachment.type;
      attachmentMimeType = input.attachment.mimeType;
      attachmentUrl = null;
      hasInlineAttachment = Boolean(input.attachment.dataBase64);
      await deleteAttachmentChunks(ref.id).catch(() => {});
      if (input.attachment.dataBase64) {
        const b64 = input.attachment.dataBase64;
        const needsChunking = b64.length > ATTACHMENT_CHUNK_SIZE;
        let chunkCount = 0;
        if (needsChunking) {
          const batch = firestore.batch();
          for (let offset = 0; offset < b64.length; offset += ATTACHMENT_CHUNK_SIZE) {
            const chunkRef = attachmentRef.collection('chunks').doc(String(chunkCount));
            batch.set(chunkRef, {
              index: chunkCount,
              data: b64.slice(offset, offset + ATTACHMENT_CHUNK_SIZE),
            });
            chunkCount++;
          }
          await batch.commit();
        }
        await attachmentRef.set(
          {
            bulletinId: ref.id,
            fileName: input.attachment.fileName,
            mimeType: input.attachment.mimeType,
            dataBase64: needsChunking ? null : b64,
            chunkCount,
            audience: input.audience,
            status: input.status,
            createdByUid: existing?.exists ? existingData?.createdByUid ?? caller.uid : caller.uid,
            dataClassification: 'synthetic_demo',
            ...(existing?.exists ? {} : { createdAt: now }),
            updatedAt: now,
          },
          { merge: true },
        );
      } else {
        await attachmentRef.delete().catch(() => {});
      }
    } else if (hasInlineAttachment) {
      // Keep attachment visibility and audience in sync with parent bulletin.
      await attachmentRef.set(
        { status: input.status, audience: input.audience, updatedAt: now },
        { merge: true },
      );
    }

    await ref.set(
      {
        title: input.title,
        body: input.body,
        category: input.category,
        audience: input.audience,
        authorLabel: input.authorLabel,
        status: input.status,
        publishDate: input.publishDate,
        eventDate: input.eventDate,
        eventTime: input.eventTime,
        eventVenue: input.eventVenue,
        eventDeadline: input.eventDeadline,
        logoDataUrl,
        attachmentName,
        attachmentType,
        attachmentMimeType,
        attachmentUrl,
        hasInlineAttachment,
        createdByUid: existing?.exists ? existingData?.createdByUid ?? caller.uid : caller.uid,
        dataClassification: 'synthetic_demo',
        ...(existing?.exists ? {} : { createdAt: now }),
        updatedAt: now,
      },
      { merge: true },
    );

    await recordAuditLog(caller, {
      action: 'upsert_bulletin',
      targetType: 'bulletin',
      targetId: ref.id,
      summary: `${existing?.exists ? 'Updated' : 'Created'} bulletin "${input.title}" (${input.status})`,
    });
    return { bulletinId: ref.id, status: input.status, created: !existing?.exists };
  } catch (error) {
    return rethrow(error);
  }
});

export const upsertCalendarEvent = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ADMIN_ROLES);
    const input = validateCalendarEventInput(request.data);
    const ref = input.eventId
      ? firestore.collection('calendarEvents').doc(input.eventId)
      : firestore.collection('calendarEvents').doc();
    const existing = input.eventId ? await ref.get() : null;
    const now = FieldValue.serverTimestamp();

    await ref.set(
      {
        title: input.title,
        eventType: input.eventType,
        startDate: input.startDate,
        endDate: input.endDate,
        academicSession: input.academicSession,
        semesterId: input.semesterId,
        description: input.description,
        status: input.status,
        createdByUid: existing?.exists ? existing.data()?.createdByUid ?? caller.uid : caller.uid,
        dataClassification: 'synthetic_demo',
        ...(existing?.exists ? {} : { createdAt: now }),
        updatedAt: now,
      },
      { merge: true },
    );

    await recordAuditLog(caller, {
      action: 'upsert_calendar_event',
      targetType: 'calendarEvent',
      targetId: ref.id,
      summary: `${existing?.exists ? 'Updated' : 'Created'} calendar event "${input.title}" (${input.status})`,
    });
    return { eventId: ref.id, status: input.status, created: !existing?.exists };
  } catch (error) {
    return rethrow(error);
  }
});

export const upsertAcademicResult = onCall(async (request) => {
  try {
    await requireActiveIdentity(request, ADMIN_ROLES);
    throw new HttpsError(
      'permission-denied',
      'Academic grades are managed exclusively by the assigned course lecturer. Administrators have read-only access.',
    );
  } catch (error) {
    return rethrow(error);
  }
});

export const listLecturerCourseResults = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ['lecturer']);
    const raw =
      request.data && typeof request.data === 'object' && !Array.isArray(request.data)
        ? (request.data as Record<string, unknown>)
        : {};
    const courseOfferingId = requiredId(raw.courseOfferingId, 'courseOfferingId');

    const offeringSnap = await firestore.collection('courseOfferings').doc(courseOfferingId).get();
    if (!offeringSnap.exists) {
      throw new HttpsError('not-found', 'Course offering was not found.');
    }
    const offering = offeringSnap.data()!;
    if (offering.lecturerUid !== caller.uid) {
      throw new HttpsError(
        'permission-denied',
        'You can only view grades for courses assigned to you.',
      );
    }

    const [snap, semesterSnap, unlockSnap] = await Promise.all([
      firestore
        .collection('academicResults')
        .where('courseOfferingId', '==', courseOfferingId)
        .get(),
      firestore.collection('semesters').doc(String(offering.semesterId ?? '')).get(),
      firestore
        .collection('gradeUnlockRequests')
        .where('courseOfferingId', '==', courseOfferingId)
        .get(),
    ]);

    const semesterData = semesterSnap.exists ? semesterSnap.data()! : {};
    const semesterCarryLocked = semesterData.carryMarkLocked === true;
    const semesterExamLocked = semesterData.examMarkLocked === true;
    const offeringCarryOverride =
      typeof offering.carryMarkLockedOverride === 'boolean'
        ? offering.carryMarkLockedOverride
        : null;
    const offeringExamOverride =
      typeof offering.examMarkLockedOverride === 'boolean'
        ? offering.examMarkLockedOverride
        : null;

    const lockStatus = {
      carryLocked: resolveEffectiveMarkLock({
        semesterLocked: semesterCarryLocked,
        offeringOverride: offeringCarryOverride,
      }),
      examLocked: resolveEffectiveMarkLock({
        semesterLocked: semesterExamLocked,
        offeringOverride: offeringExamOverride,
      }),
      semesterCarryLocked,
      semesterExamLocked,
      offeringCarryOverride,
      offeringExamOverride,
    };

    const results = snap.docs.map((doc) => {
      const d = doc.data();
      const carryMark = typeof d.carryMark === 'number' ? d.carryMark : null;
      const examMark = typeof d.examMark === 'number' ? d.examMark : null;
      const totalMark = typeof d.totalMark === 'number' ? d.totalMark : null;
      const isComplete =
        typeof d.isComplete === 'boolean'
          ? d.isComplete
          : (carryMark !== null && examMark !== null) ||
            (carryMark === null && examMark === null && totalMark !== null);
      return {
        id: doc.id,
        studentUid: d.studentUid ?? '',
        semesterId: d.semesterId ?? offering.semesterId,
        courseId: d.courseId ?? offering.courseId,
        courseOfferingId: d.courseOfferingId ?? courseOfferingId,
        carryMark,
        examMark,
        isComplete,
        totalMark,
        grade: d.grade ?? '',
        gradePoint: typeof d.gradePoint === 'number' ? d.gradePoint : 0,
        status: d.status ?? 'draft',
        gradedByName: d.gradedByName ?? null,
      };
    });

    const unlockRequests = unlockSnap.docs
      .map((doc) => {
        const d = doc.data();
        const createdAt =
          d.createdAt && typeof d.createdAt.toDate === 'function'
            ? d.createdAt.toDate().toISOString()
            : null;
        return {
          id: doc.id,
          courseOfferingId: d.courseOfferingId ?? courseOfferingId,
          markType: d.markType ?? 'carry',
          reason: d.reason ?? '',
          status: d.status ?? 'pending',
          reviewNote: d.reviewNote ?? null,
          createdAt,
        };
      })
      .sort((a, b) => (b.createdAt ?? '').localeCompare(a.createdAt ?? ''));

    return { courseOfferingId, results, lockStatus, unlockRequests };
  } catch (error) {
    return rethrow(error);
  }
});

export const upsertLecturerMarkEntry = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ['lecturer']);
    const input = validateLecturerMarkEntryInput(request.data);

    const offeringSnap = await firestore
      .collection('courseOfferings')
      .doc(input.courseOfferingId)
      .get();
    if (!offeringSnap.exists) {
      throw new HttpsError('not-found', 'Course offering was not found.');
    }
    const offering = offeringSnap.data()!;
    if (offering.lecturerUid !== caller.uid) {
      throw new HttpsError(
        'permission-denied',
        'You can only enter marks for courses assigned to you.',
      );
    }

    const semesterId = String(offering.semesterId ?? '');
    const courseId = String(offering.courseId ?? '');
    const enrollmentId = `${input.courseOfferingId}_${input.studentUid}`;

    const [enrollmentSnap, studentDoc, semesterDoc, courseDoc] = await Promise.all([
      firestore.collection('enrollments').doc(enrollmentId).get(),
      firestore.collection('users').doc(input.studentUid).get(),
      firestore.collection('semesters').doc(semesterId).get(),
      firestore.collection('courses').doc(courseId).get(),
    ]);

    if (!enrollmentSnap.exists || enrollmentSnap.data()?.status !== 'enrolled') {
      throw new HttpsError(
        'failed-precondition',
        'Student is not actively enrolled in this course offering.',
      );
    }
    if (!studentDoc.exists || studentDoc.data()?.role !== 'student') {
      throw new HttpsError('not-found', 'Student account was not found.');
    }
    if (!semesterDoc.exists) throw new HttpsError('not-found', 'Semester was not found.');
    if (!courseDoc.exists) throw new HttpsError('not-found', 'Course was not found.');

    const semester = semesterDoc.data()!;
    const isLocked = resolveEffectiveMarkLock({
      semesterLocked:
        input.markType === 'carry'
          ? semester.carryMarkLocked
          : semester.examMarkLocked,
      offeringOverride:
        input.markType === 'carry'
          ? offering.carryMarkLockedOverride
          : offering.examMarkLockedOverride,
    });
    if (isLocked) {
      const label = input.markType === 'carry' ? 'Carry Mark (60%)' : 'Exam Mark (40%)';
      throw new HttpsError(
        'failed-precondition',
        `${label} entry is locked by Super Admin. Submit an unlock request to make changes.`,
      );
    }

    const course = courseDoc.data()!;
    const student = studentDoc.data()!;
    const studentName =
      typeof student.displayName === 'string' && student.displayName.trim()
        ? student.displayName.trim()
        : input.studentUid;
    const lecturerName =
      typeof caller.profile.displayName === 'string' && caller.profile.displayName.trim()
        ? caller.profile.displayName.trim()
        : caller.uid;

    const resultId = academicResultDocumentId(semesterId, courseId, input.studentUid);
    const ref = firestore.collection('academicResults').doc(resultId);
    const existing = await ref.get();
    const existingData = existing.exists ? existing.data()! : {};

    const nextCarry =
      input.markType === 'carry'
        ? input.mark
        : typeof existingData.carryMark === 'number'
          ? existingData.carryMark
          : null;
    const nextExam =
      input.markType === 'exam'
        ? input.mark
        : typeof existingData.examMark === 'number'
          ? existingData.examMark
          : null;

    const combined = combineCarryAndExamMarks(nextCarry, nextExam);
    const now = FieldValue.serverTimestamp();

    await ref.set(
      {
        studentUid: input.studentUid,
        semesterId,
        academicSession: semester.academicSession ?? '2026/2027',
        courseId,
        courseOfferingId: input.courseOfferingId,
        courseCode: course.courseCode ?? null,
        courseName: course.courseName ?? courseId,
        creditHours: course.creditHours ?? null,
        carryMark: combined.carryMark,
        examMark: combined.examMark,
        isComplete: combined.isComplete,
        totalMark: combined.totalMark,
        grade: combined.grade,
        gradePoint: combined.gradePoint,
        // Always save as draft; Super Admin controls publishing to Student App.
        status: 'draft',
        gradedByUid: caller.uid,
        gradedByName: lecturerName,
        updatedByUid: caller.uid,
        dataClassification: 'synthetic_demo',
        ...(existing.exists ? {} : { createdAt: now }),
        updatedAt: now,
      },
      { merge: true },
    );

    const markLabel = input.markType === 'carry' ? 'Carry Mark' : 'Exam Mark';
    const maxLabel = input.markType === 'carry' ? '60' : '40';
    await recordAuditLog(caller, {
      action: 'upsert_lecturer_mark',
      category: 'academics',
      targetType: 'academicResult',
      targetId: resultId,
      summary: `Entered ${markLabel} (${input.mark}/${maxLabel}) for ${studentName} in ${course.courseCode ?? courseId}${combined.isComplete ? ` -> Total ${combined.totalMark}% (${combined.grade}, draft)` : ' (Pending other mark)'}`,
    });

    return {
      resultId,
      studentUid: input.studentUid,
      carryMark: combined.carryMark,
      examMark: combined.examMark,
      isComplete: combined.isComplete,
      totalMark: combined.totalMark,
      grade: combined.grade,
      gradePoint: combined.gradePoint,
      status: 'draft',
      gradedByName: lecturerName,
    };
  } catch (error) {
    return rethrow(error);
  }
});

export const requestGradeUnlock = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ['lecturer']);
    const input = validateGradeUnlockRequestInput(request.data);

    const offeringSnap = await firestore
      .collection('courseOfferings')
      .doc(input.courseOfferingId)
      .get();
    if (!offeringSnap.exists) {
      throw new HttpsError('not-found', 'Course offering was not found.');
    }
    const offering = offeringSnap.data()!;
    if (offering.lecturerUid !== caller.uid) {
      throw new HttpsError(
        'permission-denied',
        'You can only request unlocks for courses assigned to you.',
      );
    }

    const semesterId = String(offering.semesterId ?? '');
    const courseId = String(offering.courseId ?? '');
    const [semesterDoc, courseDoc, pendingSnap] = await Promise.all([
      firestore.collection('semesters').doc(semesterId).get(),
      firestore.collection('courses').doc(courseId).get(),
      firestore
        .collection('gradeUnlockRequests')
        .where('courseOfferingId', '==', input.courseOfferingId)
        .where('markType', '==', input.markType)
        .where('status', '==', 'pending')
        .limit(1)
        .get(),
    ]);

    const semester = semesterDoc.exists ? semesterDoc.data()! : {};
    const isLocked = resolveEffectiveMarkLock({
      semesterLocked:
        input.markType === 'carry'
          ? semester.carryMarkLocked
          : semester.examMarkLocked,
      offeringOverride:
        input.markType === 'carry'
          ? offering.carryMarkLockedOverride
          : offering.examMarkLockedOverride,
    });
    if (!isLocked) {
      throw new HttpsError(
        'failed-precondition',
        'This mark entry window is already unlocked.',
      );
    }
    if (!pendingSnap.empty) {
      throw new HttpsError(
        'already-exists',
        'A pending unlock request already exists for this course and mark type.',
      );
    }

    const course = courseDoc.exists ? courseDoc.data()! : {};
    const lecturerName =
      typeof caller.profile.displayName === 'string' && caller.profile.displayName.trim()
        ? caller.profile.displayName.trim()
        : caller.uid;

    const requestId = `gur_${randomBytes(6).toString('hex')}`;
    const now = FieldValue.serverTimestamp();
    await firestore.collection('gradeUnlockRequests').doc(requestId).set({
      courseOfferingId: input.courseOfferingId,
      semesterId,
      courseId,
      courseCode: course.courseCode ?? null,
      courseName: course.courseName ?? courseId,
      groupId: offering.groupId ?? '',
      lecturerUid: caller.uid,
      lecturerName,
      markType: input.markType,
      reason: input.reason,
      status: 'pending',
      reviewNote: null,
      reviewedByUid: null,
      reviewedByName: null,
      createdAt: now,
      updatedAt: now,
    });

    await recordAuditLog(caller, {
      action: 'request_grade_unlock',
      category: 'academics',
      targetType: 'gradeUnlockRequest',
      targetId: requestId,
      summary: `Requested ${input.markType === 'carry' ? 'Carry Mark' : 'Exam Mark'} unlock for ${course.courseCode ?? courseId} (${offering.groupId ?? ''})`,
    });

    return {
      id: requestId,
      courseOfferingId: input.courseOfferingId,
      markType: input.markType,
      reason: input.reason,
      status: 'pending',
    };
  } catch (error) {
    return rethrow(error);
  }
});

export const setGradeLockConfig = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, SUPER_ADMIN_ROLES);
    const input = validateGradeLockConfigInput(request.data);
    const now = FieldValue.serverTimestamp();

    if (input.scope === 'semester') {
      const ref = firestore.collection('semesters').doc(input.targetId);
      const snap = await ref.get();
      if (!snap.exists) {
        throw new HttpsError('not-found', 'Semester was not found.');
      }
      const field = input.markType === 'carry' ? 'carryMarkLocked' : 'examMarkLocked';
      await ref.set({ [field]: input.locked, updatedAt: now }, { merge: true });
      await recordAuditLog(caller, {
        action: 'set_grade_lock',
        category: 'academics',
        targetType: 'semester',
        targetId: input.targetId,
        summary: `${input.locked ? 'Locked' : 'Unlocked'} ${input.markType === 'carry' ? 'Carry Mark' : 'Exam Mark'} entry for semester ${input.targetId}`,
      });
    } else {
      const ref = firestore.collection('courseOfferings').doc(input.targetId);
      const snap = await ref.get();
      if (!snap.exists) {
        throw new HttpsError('not-found', 'Course offering was not found.');
      }
      const field =
        input.markType === 'carry' ? 'carryMarkLockedOverride' : 'examMarkLockedOverride';
      await ref.set(
        {
          [field]: input.locked === null ? FieldValue.delete() : input.locked,
          updatedAt: now,
        },
        { merge: true },
      );
      const stateLabel =
        input.locked === null
          ? 'Reset to inherit semester lock'
          : input.locked
            ? 'Locked'
            : 'Unlocked';
      await recordAuditLog(caller, {
        action: 'set_grade_lock',
        category: 'academics',
        targetType: 'courseOffering',
        targetId: input.targetId,
        summary: `${stateLabel} ${input.markType === 'carry' ? 'Carry Mark' : 'Exam Mark'} entry for offering ${input.targetId}`,
      });
    }

    return {
      scope: input.scope,
      targetId: input.targetId,
      markType: input.markType,
      locked: input.locked,
    };
  } catch (error) {
    return rethrow(error);
  }
});

export const listGradeUnlockRequests = onCall(async (request) => {
  try {
    await requireActiveIdentity(request, SUPER_ADMIN_ROLES);
    const snap = await firestore
      .collection('gradeUnlockRequests')
      .orderBy('createdAt', 'desc')
      .limit(100)
      .get();

    const requests = snap.docs.map((doc) => {
      const d = doc.data();
      return {
        id: doc.id,
        courseOfferingId: d.courseOfferingId ?? '',
        semesterId: d.semesterId ?? '',
        courseId: d.courseId ?? '',
        courseCode: d.courseCode ?? null,
        courseName: d.courseName ?? d.courseId ?? '',
        groupId: d.groupId ?? '',
        lecturerUid: d.lecturerUid ?? '',
        lecturerName: d.lecturerName ?? 'Lecturer',
        markType: d.markType ?? 'carry',
        reason: d.reason ?? '',
        status: d.status ?? 'pending',
        reviewNote: d.reviewNote ?? null,
        reviewedByName: d.reviewedByName ?? null,
        createdAt:
          d.createdAt && typeof d.createdAt.toDate === 'function'
            ? d.createdAt.toDate().toISOString()
            : null,
      };
    });

    return { requests };
  } catch (error) {
    return rethrow(error);
  }
});

export const resolveGradeUnlockRequest = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, SUPER_ADMIN_ROLES);
    const input = validateResolveGradeUnlockRequestInput(request.data);

    const reqRef = firestore.collection('gradeUnlockRequests').doc(input.requestId);
    const reqSnap = await reqRef.get();
    if (!reqSnap.exists) {
      throw new HttpsError('not-found', 'Unlock request was not found.');
    }
    const reqData = reqSnap.data()!;
    if (reqData.status !== 'pending') {
      throw new HttpsError(
        'failed-precondition',
        'This unlock request has already been resolved.',
      );
    }

    const reviewerName =
      typeof caller.profile.displayName === 'string' && caller.profile.displayName.trim()
        ? caller.profile.displayName.trim()
        : 'Super Admin';
    const now = FieldValue.serverTimestamp();

    await reqRef.set(
      {
        status: input.decision,
        reviewNote: input.reviewNote,
        reviewedByUid: caller.uid,
        reviewedByName: reviewerName,
        updatedAt: now,
      },
      { merge: true },
    );

    if (input.decision === 'approved') {
      const offeringId = String(reqData.courseOfferingId ?? '');
      const field =
        reqData.markType === 'exam' ? 'examMarkLockedOverride' : 'carryMarkLockedOverride';
      if (offeringId) {
        await firestore.collection('courseOfferings').doc(offeringId).set(
          { [field]: false, updatedAt: now },
          { merge: true },
        );
      }
    }

    await recordAuditLog(caller, {
      action: 'resolve_grade_unlock_request',
      category: 'academics',
      targetType: 'gradeUnlockRequest',
      targetId: input.requestId,
      summary: `${input.decision === 'approved' ? 'Approved' : 'Rejected'} ${reqData.markType === 'exam' ? 'Exam Mark' : 'Carry Mark'} unlock request from ${reqData.lecturerName ?? 'Lecturer'} for ${reqData.courseCode ?? reqData.courseId ?? ''}`,
    });

    return {
      requestId: input.requestId,
      decision: input.decision,
      courseOfferingId: reqData.courseOfferingId ?? '',
      markType: reqData.markType ?? 'carry',
    };
  } catch (error) {
    return rethrow(error);
  }
});

export const publishAcademicResults = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, SUPER_ADMIN_ROLES);
    const input = validatePublishGradesInput(request.data);

    const field = input.scope === 'offering' ? 'courseOfferingId' : 'semesterId';
    const snap = await firestore
      .collection('academicResults')
      .where(field, '==', input.targetId)
      .get();

    const targetStatus = input.action === 'publish' ? 'published' : 'draft';
    const now = FieldValue.serverTimestamp();
    let updatedCount = 0;
    let skippedIncompleteCount = 0;

    // Commit in chunks of 400 to stay safely below Firestore's 500-op batch limit.
    let batch = firestore.batch();
    let batchOps = 0;
    for (const doc of snap.docs) {
      const d = doc.data();
      if (input.action === 'publish') {
        const hasCarry = typeof d.carryMark === 'number';
        const hasExam = typeof d.examMark === 'number';
        const isLegacyComplete =
          d.carryMark === undefined &&
          d.examMark === undefined &&
          typeof d.totalMark === 'number';
        const isComplete = (hasCarry && hasExam) || isLegacyComplete;
        if (!isComplete) {
          skippedIncompleteCount++;
          continue;
        }
        if (d.status === 'published') continue;
      } else if (d.status !== 'published') {
        continue;
      }

      batch.set(
        doc.ref,
        {
          status: targetStatus,
          updatedByUid: caller.uid,
          ...(targetStatus === 'published' ? { publishedAt: now, publishedByUid: caller.uid } : {}),
          updatedAt: now,
        },
        { merge: true },
      );
      batchOps++;
      updatedCount++;
      if (batchOps >= 400) {
        await batch.commit();
        batch = firestore.batch();
        batchOps = 0;
      }
    }
    if (batchOps > 0) {
      await batch.commit();
    }

    await recordAuditLog(caller, {
      action:
        input.action === 'publish'
          ? 'publish_academic_results'
          : 'unpublish_academic_results',
      category: 'academics',
      targetType: input.scope === 'offering' ? 'courseOffering' : 'semester',
      targetId: input.targetId,
      summary: `${input.action === 'publish' ? 'Published' : 'Unpublished'} ${updatedCount} academic result(s) for ${input.scope} ${input.targetId}${skippedIncompleteCount > 0 ? ` (${skippedIncompleteCount} pending skipped)` : ''}`,
    });

    return {
      scope: input.scope,
      targetId: input.targetId,
      action: input.action,
      updatedCount,
      skippedIncompleteCount,
      totalInScope: snap.size,
    };
  } catch (error) {
    return rethrow(error);
  }
});

export const upsertLecturerAcademicResult = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ['lecturer']);
    const input = validateLecturerAcademicResultInput(request.data);

    const offeringSnap = await firestore
      .collection('courseOfferings')
      .doc(input.courseOfferingId)
      .get();
    if (!offeringSnap.exists) {
      throw new HttpsError('not-found', 'Course offering was not found.');
    }
    const offering = offeringSnap.data()!;
    if (offering.lecturerUid !== caller.uid) {
      throw new HttpsError(
        'permission-denied',
        'You can only grade students in courses assigned to you.',
      );
    }

    const semesterId = String(offering.semesterId ?? '');
    const courseId = String(offering.courseId ?? '');
    const enrollmentId = `${input.courseOfferingId}_${input.studentUid}`;

    const [enrollmentSnap, studentDoc, semesterDoc, courseDoc] = await Promise.all([
      firestore.collection('enrollments').doc(enrollmentId).get(),
      firestore.collection('users').doc(input.studentUid).get(),
      firestore.collection('semesters').doc(semesterId).get(),
      firestore.collection('courses').doc(courseId).get(),
    ]);

    if (!enrollmentSnap.exists || enrollmentSnap.data()?.status !== 'enrolled') {
      throw new HttpsError(
        'failed-precondition',
        'Student is not actively enrolled in this course offering.',
      );
    }
    if (!studentDoc.exists || studentDoc.data()?.role !== 'student') {
      throw new HttpsError('not-found', 'Student account was not found.');
    }
    if (!semesterDoc.exists) throw new HttpsError('not-found', 'Semester was not found.');
    if (!courseDoc.exists) throw new HttpsError('not-found', 'Course was not found.');

    const course = courseDoc.data()!;
    const semester = semesterDoc.data()!;
    const carryLocked = resolveEffectiveMarkLock({
      semesterLocked: semester.carryMarkLocked,
      offeringOverride: offering.carryMarkLockedOverride,
    });
    const examLocked = resolveEffectiveMarkLock({
      semesterLocked: semester.examMarkLocked,
      offeringOverride: offering.examMarkLockedOverride,
    });
    if (carryLocked || examLocked) {
      throw new HttpsError(
        'failed-precondition',
        'Grade entry is locked by Super Admin. Submit an unlock request to make changes.',
      );
    }
    const student = studentDoc.data()!;
    const studentName =
      typeof student.displayName === 'string' && student.displayName.trim()
        ? student.displayName.trim()
        : input.studentUid;
    const lecturerName =
      typeof caller.profile.displayName === 'string' && caller.profile.displayName.trim()
        ? caller.profile.displayName.trim()
        : caller.uid;

    const resultId = academicResultDocumentId(semesterId, courseId, input.studentUid);
    const ref = firestore.collection('academicResults').doc(resultId);
    const existing = await ref.get();
    const now = FieldValue.serverTimestamp();

    await ref.set(
      {
        studentUid: input.studentUid,
        semesterId,
        academicSession: semester.academicSession ?? '2026/2027',
        courseId,
        courseOfferingId: input.courseOfferingId,
        courseCode: course.courseCode ?? null,
        courseName: course.courseName ?? courseId,
        creditHours: course.creditHours ?? null,
        totalMark: input.totalMark,
        grade: input.grade,
        gradePoint: input.gradePoint,
        status: input.status,
        gradedByUid: caller.uid,
        gradedByName: lecturerName,
        updatedByUid: caller.uid,
        dataClassification: 'synthetic_demo',
        ...(existing.exists ? {} : { createdAt: now }),
        updatedAt: now,
      },
      { merge: true },
    );

    await recordAuditLog(caller, {
      action: 'upsert_academic_result',
      category: 'academics',
      targetType: 'academicResult',
      targetId: resultId,
      summary: `Graded ${studentName} in ${course.courseCode ?? courseId}: ${input.totalMark}% -> ${input.grade} (${input.gradePoint.toFixed(2)}, ${input.status})`,
    });

    return {
      resultId,
      studentUid: input.studentUid,
      totalMark: input.totalMark,
      grade: input.grade,
      gradePoint: input.gradePoint,
      status: input.status,
      gradedByName: lecturerName,
    };
  } catch (error) {
    return rethrow(error);
  }
});

export const deletePortalRecord = onCall(async (request) => {
  try {
    // Authenticate before validating input so unauthenticated callers cannot probe entity schemas.
    const caller = await requireActiveIdentity(request, ADMIN_ROLES);
    const { entityType, collectionName, recordId } = validateDeletePortalRecordInput(request.data);
    if (entityType === 'dailyQuote' && caller.role !== 'super_admin') {
      throw new HttpsError(
        'permission-denied',
        'Only Super Admin may delete daily motivation quotes.',
      );
    }
    const ref = firestore.collection(collectionName).doc(recordId);
    const existing = await ref.get();
    if (!existing.exists) {
      throw new HttpsError('not-found', `${entityType} record was not found.`);
    }

    if (entityType === 'course') {
      const [offeringsSnap, enrollmentsSnap] = await Promise.all([
        firestore.collection('courseOfferings').where('courseId', '==', recordId).limit(1).get(),
        firestore.collection('enrollments').where('courseId', '==', recordId).limit(1).get(),
      ]);
      if (!offeringsSnap.empty || !enrollmentsSnap.empty) {
        throw new HttpsError(
          'failed-precondition',
          'Remove scheduled class slots and enrollments for this course before deleting it.',
        );
      }
    } else if (entityType === 'courseOffering') {
      const enrollmentsSnap = await firestore
        .collection('enrollments')
        .where('courseOfferingId', '==', recordId)
        .select('status')
        .get();
      const hasActiveEnrollment = enrollmentsSnap.docs.some((d) => d.data().status === 'enrolled');
      if (hasActiveEnrollment) {
        throw new HttpsError(
          'failed-precondition',
          'Drop active student enrollments for this class slot before deleting it.',
        );
      }
    }

    const existingData = existing.data() ?? {};
    const readableLabel =
      (typeof existingData.title === 'string' && existingData.title.trim()) ||
      (typeof existingData.quoteText === 'string' && existingData.quoteText.trim().slice(0, 60)) ||
      (typeof existingData.courseName === 'string' &&
        (typeof existingData.courseCode === 'string' && existingData.courseCode.trim()
          ? `${existingData.courseCode.trim()} - ${existingData.courseName.trim()}`
          : existingData.courseName.trim())) ||
      (typeof existingData.groupId === 'string' && existingData.groupId.trim()) ||
      recordId;

    await ref.delete();
    if (entityType === 'bulletin') {
      await deleteAttachmentChunks(recordId).catch(() => {});
      await firestore.collection('bulletinAttachments').doc(recordId).delete().catch(() => {});
    }

    await recordAuditLog(caller, {
      action: `delete_${entityType}`,
      targetType: entityType,
      targetId: recordId,
      summary: `Deleted ${entityType} "${readableLabel}"`,
    });

    return { entityType, recordId, deleted: true };
  } catch (error) {
    return rethrow(error);
  }
});

const MAX_OPEN_TICKETS_PER_USER = 10;

export const submitSupportTicket = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ['student', 'lecturer', 'admin', 'super_admin']);
    const input = validateSupportTicketInput(request.data);

    // Prevent support ticket spam / Firestore write flooding by capping active tickets per non-admin user.
    if (caller.role !== 'admin' && caller.role !== 'super_admin') {
      const existingSnap = await firestore
        .collection('supportTickets')
        .where('requesterUid', '==', caller.uid)
        .select('status')
        .get();
      const activeCount = existingSnap.docs.filter((d) => d.data().status !== 'resolved').length;
      if (activeCount >= MAX_OPEN_TICKETS_PER_USER) {
        throw new HttpsError(
          'resource-exhausted',
          `You already have ${MAX_OPEN_TICKETS_PER_USER} active support tickets. Wait for an existing ticket to be resolved before submitting another.`,
        );
      }
    }

    const ref = firestore.collection('supportTickets').doc();
    const suffix = randomBytes(2).toString('hex').toUpperCase();
    const ticketCode = `TCK-${suffix}`;
    const now = FieldValue.serverTimestamp();

    await ref.create({
      ticketCode,
      subject: input.subject,
      description: input.description,
      category: input.category,
      priority: input.priority,
      status: 'open',
      requesterUid: caller.uid,
      requesterName: typeof caller.profile.displayName === 'string' ? caller.profile.displayName : caller.uid,
      requesterRole: caller.role,
      resolutionNote: null,
      dataClassification: 'synthetic_demo',
      createdAt: now,
      updatedAt: now,
    });

    return { ticketId: ref.id, ticketCode, status: 'open' };
  } catch (error) {
    return rethrow(error);
  }
});

export const updateSupportTicket = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ADMIN_ROLES);
    const input = validateUpdateSupportTicketInput(request.data);
    const ref = firestore.collection('supportTickets').doc(input.ticketId);
    const existing = await ref.get();
    if (!existing.exists) throw new HttpsError('not-found', 'Support ticket was not found.');

    const updates: Record<string, unknown> = {
      status: input.status,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (input.priority !== undefined) updates.priority = input.priority;
    if (input.resolutionNote !== undefined) updates.resolutionNote = input.resolutionNote;

    const existingData = existing.data() ?? {};
    const ticketCode =
      typeof existingData.ticketCode === 'string' && existingData.ticketCode.trim()
        ? existingData.ticketCode.trim()
        : input.ticketId;
    const ticketSubject =
      typeof existingData.subject === 'string' && existingData.subject.trim()
        ? existingData.subject.trim()
        : '';

    await ref.update(updates);
    await recordAuditLog(caller, {
      action: 'update_support_ticket',
      category: 'support',
      targetType: 'supportTicket',
      targetId: input.ticketId,
      summary: ticketSubject
        ? `Updated ticket ${ticketCode} ("${ticketSubject}") to ${input.status}`
        : `Updated ticket ${ticketCode} to ${input.status}`,
    });
    return { ticketId: input.ticketId, status: input.status };
  } catch (error) {
    return rethrow(error);
  }
});

export const deleteSupportTickets = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, ADMIN_ROLES);
    const raw =
      request.data && typeof request.data === 'object' && !Array.isArray(request.data)
        ? (request.data as Record<string, unknown>)
        : {};
    const rawIds = raw.ticketIds;
    if (!Array.isArray(rawIds) || rawIds.length === 0 || rawIds.length > 100) {
      throw new HttpsError(
        'invalid-argument',
        'ticketIds must be a non-empty array of up to 100 ticket IDs.',
      );
    }

    const ticketIds = Array.from(
      new Set(
        rawIds
          .filter((id): id is string => typeof id === 'string')
          .map((id) => id.trim())
          .filter((id) => id.length > 0 && !id.includes('/')),
      ),
    );
    if (ticketIds.length === 0) {
      throw new HttpsError('invalid-argument', 'No valid ticket IDs were provided.');
    }

    const refs = ticketIds.map((id) => firestore.collection('supportTickets').doc(id));
    const snaps = await Promise.all(refs.map((ref) => ref.get()));
    const existingRefs = snaps.filter((s) => s.exists).map((s) => s.ref);
    const codes = snaps
      .filter((s) => s.exists)
      .map((s) => {
        const code = s.data()?.ticketCode;
        return typeof code === 'string' && code.trim() ? code.trim() : s.id;
      });

    if (existingRefs.length > 0) {
      const batch = firestore.batch();
      for (const ref of existingRefs) {
        batch.delete(ref);
      }
      await batch.commit();

      const preview = codes.slice(0, 5).join(', ');
      const extra = codes.length > 5 ? ` +${codes.length - 5} more` : '';
      await recordAuditLog(caller, {
        action: 'delete_support_tickets',
        category: 'support',
        targetType: 'supportTicket',
        targetId: existingRefs.length === 1 ? existingRefs[0].id : 'batch',
        summary: `Cleared ${existingRefs.length} support ticket${existingRefs.length === 1 ? '' : 's'} (${preview}${extra})`,
      });
    }

    return { deletedCount: existingRefs.length, ticketIds: existingRefs.map((r) => r.id) };
  } catch (error) {
    return rethrow(error);
  }
});

export const listDailyQuotes = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, [
      'student',
      'lecturer',
      'admin',
      'super_admin',
    ]);
    const isAdmin = caller.role === 'admin' || caller.role === 'super_admin';
    const snap = await firestore.collection('dailyQuotes').get();
    const quotes = snap.docs
      .map((doc) => {
        const d = doc.data();
        return {
          id: doc.id,
          quoteText: typeof d.quoteText === 'string' ? d.quoteText : '',
          author: typeof d.author === 'string' ? d.author : 'SmartUMC',
          category: typeof d.category === 'string' ? d.category : 'Stoicism',
          status: typeof d.status === 'string' ? d.status : 'active',
        };
      })
      .filter((q) => q.quoteText.trim().length > 0 && (isAdmin || q.status === 'active'))
      .sort((a, b) => a.id.localeCompare(b.id));
    return { quotes };
  } catch (error) {
    return rethrow(error);
  }
});

export const upsertDailyQuote = onCall(async (request) => {
  try {
    const caller = await requireActiveIdentity(request, SUPER_ADMIN_ROLES);
    const input = validateDailyQuoteInput(request.data);
    const ref = input.quoteId
      ? firestore.collection('dailyQuotes').doc(input.quoteId)
      : firestore.collection('dailyQuotes').doc();
    const existing = await ref.get();
    const now = FieldValue.serverTimestamp();

    await ref.set(
      {
        quoteText: input.quoteText,
        author: input.author,
        category: input.category,
        status: input.status,
        dataClassification: 'synthetic_demo',
        ...(existing.exists ? {} : { createdAt: now }),
        updatedAt: now,
      },
      { merge: true },
    );

    const preview =
      input.quoteText.length > 56 ? `${input.quoteText.slice(0, 56)}...` : input.quoteText;
    await recordAuditLog(caller, {
      action: 'upsert_daily_quote',
      category: 'campus',
      targetType: 'dailyQuote',
      targetId: ref.id,
      summary: `${existing.exists ? 'Updated' : 'Added'} quote by ${input.author}: "${preview}"`,
    });

    return {
      quoteId: ref.id,
      status: input.status,
      created: !existing.exists,
    };
  } catch (error) {
    return rethrow(error);
  }
});
