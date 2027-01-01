const test = require('node:test');
const assert = require('node:assert/strict');
const {
  AdminDomainError,
  academicResultDocumentId,
  calculateUsasGradeFromMark,
  canResetTargetRole,
  detectScheduleConflicts,
  validateAcademicResultInput,
  validateBulletinInput,
  validateCalendarEventInput,
  validateCourseInput,
  validateCourseOfferingInput,
  validateCreateLecturerInput,
  validateCreateStudentInput,
  validateDeletePortalRecordInput,
  validateLecturerAcademicResultInput,
  validateResetUserPasswordInput,
  validateSupportTicketInput,
  validateUpdateLecturerProfileInput,
  validateUpdateStudentProfileInput,
  validateUpdateSupportTicketInput,
} = require('../lib/admin/domain');

test('validates lecturer profile updates and rejects empty payloads', () => {
  const updated = validateUpdateLecturerProfileInput({
    lecturerUid: 'lec-1',
    displayName: '  Dr. Ummu Salmah  ',
    department: 'Information Technology',
    contactEmail: 'l001@staff.usas',
    employmentStatus: 'on_leave',
  });
  assert.equal(updated.lecturerUid, 'lec-1');
  assert.equal(updated.fields.displayName, 'Dr. Ummu Salmah');
  assert.equal(updated.fields.email, 'l001@staff.usas');
  assert.equal(updated.fields.employmentStatus, 'on_leave');
  assert.equal(updated.fields.status, 'active');

  assert.throws(
    () => validateUpdateLecturerProfileInput({ lecturerUid: 'lec-1' }),
    /at least one lecturer field/i,
  );
});

test('validates student creation input, normalizes matric alias, and rejects short passwords', () => {
  const valid = validateCreateStudentInput({
    displayName: '  Aina Sofea  ',
    matricNumber: ' DIT2026099 ',
    password: 'DemoPassword123!',
    contactEmail: 'aina.sofea@example.com',
    phone: '+60 12-000 0001',
    icNumberMasked: '••••••-••-0001',
    programme: 'Diploma in Information Technology',
    academicStatus: 'enrolled',
    currentSemesterId: 'DIT-2026-2027-S1',
    guardian: {
      name: 'Nadia Sofea',
      relationship: 'Mother',
      phone: '+60 12-000 1001',
      email: 'nadia@example.com',
    },
  });
  assert.equal(valid.displayName, 'Aina Sofea');
  assert.equal(valid.matricNumber, 'dit2026099');
  assert.equal(valid.loginEmail, 'dit2026099@students.smartumc.invalid');
  assert.equal(valid.status, 'active');
  assert.equal(valid.guardian.name, 'Nadia Sofea');

  assert.throws(
    () => validateCreateStudentInput({ displayName: 'Aina', matricNumber: 'DIT2026099', password: '123' }),
    AdminDomainError,
  );
  assert.throws(
    () => validateCreateStudentInput({ displayName: 'Aina', matricNumber: 'DIT2026099', password: '1234567' }),
    AdminDomainError,
  );
  assert.throws(
    () => validateCreateStudentInput({ displayName: '', matricNumber: 'DIT2026099', password: 'DemoPassword123!' }),
    AdminDomainError,
  );
});

test('validates student profile updates without allowing empty display name', () => {
  const update = validateUpdateStudentProfileInput({
    studentUid: 'student-uid-1',
    displayName: 'Aina Updated',
    academicStatus: 'on_leave',
    sponsor: 'PTPTN',
  });
  assert.equal(update.studentUid, 'student-uid-1');
  assert.equal(update.fields.displayName, 'Aina Updated');
  assert.equal(update.fields.academicStatus, 'on_leave');
  assert.equal(update.fields.sponsor, 'PTPTN');

  assert.throws(
    () => validateUpdateStudentProfileInput({ studentUid: 'student-uid-1', academicStatus: 'bogus' }),
    AdminDomainError,
  );
});

test('validates lecturer creation input and derives staff email alias', () => {
  const valid = validateCreateLecturerInput({
    displayName: 'Dr. Amir Hassan',
    staffId: ' UMC-L1021 ',
    password: 'DemoPassword123!',
    department: 'Information Technology',
    contactEmail: 'amir@example.com',
    employmentStatus: 'active',
  });
  assert.equal(valid.staffId, 'UMC-L1021');
  assert.equal(valid.loginEmail, 'umc-l1021@staff.smartumc.invalid');
  assert.equal(valid.accountStatus, 'active');

  assert.throws(
    () => validateCreateLecturerInput({ displayName: 'Dr. Amir', staffId: 'bad/id', password: 'DemoPassword123!' }),
    AdminDomainError,
  );
  assert.throws(
    () => validateCreateLecturerInput({ displayName: 'Dr. Amir', staffId: 'UMC-L1022', password: '1234567' }),
    AdminDomainError,
  );
});

test('validates courses, course offerings, schedule slots, and detects venue/lecturer conflicts', () => {
  const course = validateCourseInput({
    courseCode: 'ITC2013',
    courseName: 'Database Systems',
    creditHours: 3,
    programme: 'DIT',
    faculty: 'Faculty of Computing & IT',
    programmeLevel: 'Diploma',
    status: 'active',
  });
  assert.equal(course.courseCode, 'ITC2013');
  assert.equal(course.creditHours, 3);

  const offering = validateCourseOfferingInput({
    courseId: 'KOM4263',
    semesterId: 'DIT-2026-2027-S1',
    lecturerUid: 'lec-1',
    groupId: 'G01',
    schedule: [
      { scheduleDay: 'Monday', startTime: '09:00', endTime: '11:00', venue: 'Makmal Komputer 2' },
    ],
  });
  assert.equal(offering.schedule.length, 1);

  assert.throws(
    () => validateCourseOfferingInput({
      courseId: 'KOM4263',
      semesterId: 'DIT-2026-2027-S1',
      lecturerUid: 'lec-1',
      groupId: 'G01',
      schedule: [{ scheduleDay: 'Monday', startTime: '11:00', endTime: '09:00', venue: 'BK A1' }],
    }),
    /endTime/,
  );

  const conflicts = detectScheduleConflicts(
    { offeringId: 'new-off', lecturerUid: 'lec-1', schedule: offering.schedule },
    [
      {
        offeringId: 'existing-off',
        lecturerUid: 'lec-2',
        schedule: [{ scheduleDay: 'Monday', startTime: '10:00', endTime: '12:00', venue: 'Makmal Komputer 2' }],
      },
    ],
  );
  assert.equal(conflicts.length, 1);
  assert.equal(conflicts[0].reason, 'venue_conflict');
});

test('validates bulletins, calendar events, academic results, and support tickets', () => {
  const bulletin = validateBulletinInput({
    title: 'Final Exam Timetable',
    body: 'Check your exam venues.',
    category: 'examination',
    audience: 'all_students',
    status: 'published',
    publishDate: '2026-12-10',
  });
  assert.equal(bulletin.status, 'published');

  const event = validateCalendarEventInput({
    title: 'Final Examination Week',
    eventType: 'examination',
    startDate: '2027-01-04',
    endDate: '2027-01-15',
    academicSession: '2026/2027',
    status: 'published',
  });
  assert.equal(event.startDate, '2027-01-04');
  assert.throws(
    () => validateCalendarEventInput({
      title: 'Invalid Range',
      eventType: 'break',
      startDate: '2027-01-20',
      endDate: '2027-01-15',
      academicSession: '2026/2027',
      status: 'draft',
    }),
    /endDate/,
  );

  const result = validateAcademicResultInput({
    studentUid: 'stu-1',
    semesterId: 'DIT-2026-2027-S1',
    courseId: 'KOM4263',
    grade: 'A',
    gradePoint: 4.0,
    status: 'published',
  });
  assert.equal(academicResultDocumentId(result.semesterId, result.courseId, result.studentUid), 'DIT-2026-2027-S1_KOM4263_stu-1');
  assert.throws(
    () => validateAcademicResultInput({
      studentUid: 'stu-1',
      semesterId: 'DIT-2026-2027-S1',
      courseId: 'KOM4263',
      grade: 'A',
      gradePoint: 4.5,
      status: 'published',
    }),
    /gradePoint/,
  );

  const ticket = validateSupportTicketInput({
    category: 'QR Attendance',
    description: 'Camera took long to focus.',
  });
  assert.equal(ticket.priority, 'medium');
  assert.throws(() => validateSupportTicketInput({ category: 'QR Attendance', description: '   ' }), AdminDomainError);

  const ticketUpdate = validateUpdateSupportTicketInput({
    ticketId: 'tck-1',
    status: 'resolved',
    resolutionNote: 'Advised student to enable autofocus.',
  });
  assert.equal(ticketUpdate.status, 'resolved');
});

test('validates student avatarDataUrl and bulletin event details + PDF/image attachments', () => {
  const validAvatar =
    'data:image/jpeg;base64,' +
    Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01]).toString('base64');
  const created = validateCreateStudentInput({
    displayName: 'Aina Sofea',
    matricNumber: 'DIT2026001',
    password: 'DemoPassword123!',
    avatarDataUrl: validAvatar,
  });
  assert.equal(created.avatarDataUrl, validAvatar);

  const updated = validateUpdateStudentProfileInput({
    studentUid: 'stu-1',
    avatarDataUrl: validAvatar,
  });
  assert.equal(updated.fields.avatarDataUrl, validAvatar);

  assert.throws(
    () =>
      validateUpdateStudentProfileInput({
        studentUid: 'stu-1',
        avatarDataUrl: 'data:text/html;base64,PHNjcmlwdD4=',
      }),
    /avatar/i,
  );

  const bulletin = validateBulletinInput({
    title: 'Bengkel Asas Pembangunan Aplikasi',
    body: 'Semua pelajar dijemput hadir.',
    category: 'club',
    audience: 'all_students',
    authorLabel: 'KELAB TEKNOLOGI MAKLUMAT USAS',
    status: 'published',
    publishDate: '2026-12-26',
    eventDate: '19 Oktober 2026',
    eventTime: '9:00 pagi - 1:00 tengah hari',
    eventVenue: 'Makmal Komputer 1, USAS',
    eventDeadline: '16 Oktober 2026',
    attachment: {
      fileName: 'Tentatif Program.pdf',
      mimeType: 'application/pdf',
      dataBase64: 'JVBERi0xLjQK',
    },
  });
  assert.equal(bulletin.eventDate, '19 Oktober 2026');
  assert.equal(bulletin.eventVenue, 'Makmal Komputer 1, USAS');
  assert.equal(bulletin.attachment.fileName, 'Tentatif Program.pdf');
  assert.equal(bulletin.attachment.mimeType, 'application/pdf');
  assert.equal(bulletin.attachment.type, 'pdf');

  // Reject non-PDF/JPEG MIME types (e.g. PNG, EXE) and External URLs.
  assert.throws(
    () =>
      validateBulletinInput({
        title: 'Bad Attachment',
        body: 'Should fail.',
        category: 'university',
        status: 'published',
        attachment: {
          fileName: 'malware.exe',
          mimeType: 'application/x-msdownload',
          dataBase64: 'TVqQ',
        },
      }),
    /attachment|mime/i,
  );

  assert.throws(
    () =>
      validateBulletinInput({
        title: 'PNG Rejected',
        body: 'Only PDF and JPEG allowed.',
        category: 'university',
        status: 'published',
        attachment: {
          fileName: 'poster.png',
          mimeType: 'image/png',
          dataBase64: 'iVBORw0KGgo=',
        },
      }),
    /attachment\.mimeType/i,
  );

  assert.throws(
    () =>
      validateBulletinInput({
        title: 'External URL Rejected',
        body: 'External URLs removed.',
        category: 'university',
        status: 'published',
        attachment: {
          fileName: 'doc.pdf',
          mimeType: 'application/pdf',
          externalUrl: 'https://example.edu.my/doc.pdf',
        },
      }),
    /external url/i,
  );

  assert.throws(
    () =>
      validateBulletinInput({
        title: 'Spoofed PDF Rejected',
        body: 'Magic bytes mismatch.',
        category: 'university',
        status: 'published',
        attachment: {
          fileName: 'fake.pdf',
          mimeType: 'application/pdf',
          dataBase64: Buffer.from('not-a-pdf-file').toString('base64'),
        },
      }),
    /not a valid pdf/i,
  );

  // Accept genuine JPEG magic bytes up to 3 MB.
  const jpegBytes = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(1024)]);
  const jpegBulletin = validateBulletinInput({
    title: 'JPEG Poster',
    body: 'Valid JPEG.',
    category: 'club',
    status: 'published',
    attachment: {
      fileName: 'poster.jpg',
      mimeType: 'image/jpeg',
      dataBase64: jpegBytes.toString('base64'),
    },
  });
  assert.equal(jpegBulletin.attachment.mimeType, 'image/jpeg');
  assert.equal(jpegBulletin.attachment.type, 'image');
  assert.equal(jpegBulletin.attachment.externalUrl, null);
});

test('validates portal record deletion allowlist and role-gated password reset rules', () => {
  const del = validateDeletePortalRecordInput({
    entityType: 'bulletin',
    recordId: 'bul-001',
  });
  assert.equal(del.collectionName, 'bulletins');
  assert.equal(del.recordId, 'bul-001');

  assert.throws(
    () => validateDeletePortalRecordInput({ entityType: 'users', recordId: 'u1' }),
    AdminDomainError,
  );
  assert.throws(
    () => validateDeletePortalRecordInput({ entityType: 'course', recordId: 'bad/id' }),
    AdminDomainError,
  );

  const reset = validateResetUserPasswordInput({
    targetUid: 'stu-001',
    newPassword: 'NewPassword123!',
  });
  assert.equal(reset.targetUid, 'stu-001');
  assert.throws(
    () => validateResetUserPasswordInput({ targetUid: 'stu-001', newPassword: '123' }),
    /newPassword/,
  );
  assert.throws(
    () => validateResetUserPasswordInput({ targetUid: 'stu-001', newPassword: '1234567' }),
    /8 and 128/,
  );

  assert.equal(canResetTargetRole('admin', 'student'), true);
  assert.equal(canResetTargetRole('admin', 'lecturer'), true);
  assert.equal(canResetTargetRole('admin', 'admin'), false);
  assert.equal(canResetTargetRole('admin', 'super_admin'), false);
  assert.equal(canResetTargetRole('super_admin', 'admin'), true);
  assert.equal(canResetTargetRole('super_admin', 'super_admin'), false);
});

test('calculates USAS continuous mark-to-grade pointers with 80-100 = 4.00 and fail <= 1.99', () => {
  assert.deepEqual(calculateUsasGradeFromMark(100), {
    totalMark: 100,
    roundedMark: 100,
    grade: 'A',
    gradePoint: 4.0,
    passed: true,
  });
  assert.deepEqual(calculateUsasGradeFromMark(80), {
    totalMark: 80,
    roundedMark: 80,
    grade: 'A',
    gradePoint: 4.0,
    passed: true,
  });
  // Decimal rounding: 79.5 rounds to 80 -> A (4.00)
  assert.equal(calculateUsasGradeFromMark(79.5).grade, 'A');
  assert.equal(calculateUsasGradeFromMark(79.5).gradePoint, 4.0);

  // Per-mark continuous pointers below 80
  assert.equal(calculateUsasGradeFromMark(79).grade, 'A-');
  assert.equal(calculateUsasGradeFromMark(79).gradePoint, 3.93);
  assert.equal(calculateUsasGradeFromMark(78).gradePoint, 3.87);
  assert.equal(calculateUsasGradeFromMark(75).gradePoint, 3.67);
  assert.equal(calculateUsasGradeFromMark(70).grade, 'B+');
  assert.equal(calculateUsasGradeFromMark(70).gradePoint, 3.33);
  assert.equal(calculateUsasGradeFromMark(65).grade, 'B');
  assert.equal(calculateUsasGradeFromMark(65).gradePoint, 3.0);
  assert.equal(calculateUsasGradeFromMark(60).grade, 'B-');
  assert.equal(calculateUsasGradeFromMark(60).gradePoint, 2.67);
  assert.equal(calculateUsasGradeFromMark(55).grade, 'C+');
  assert.equal(calculateUsasGradeFromMark(55).gradePoint, 2.33);
  assert.equal(calculateUsasGradeFromMark(50).grade, 'C');
  assert.equal(calculateUsasGradeFromMark(50).gradePoint, 2.0);
  assert.equal(calculateUsasGradeFromMark(50).passed, true);

  // Pointer <= 1.99 is Fail
  assert.equal(calculateUsasGradeFromMark(49).grade, 'C-');
  assert.equal(calculateUsasGradeFromMark(49).gradePoint, 1.93);
  assert.equal(calculateUsasGradeFromMark(49).passed, false);
  assert.equal(calculateUsasGradeFromMark(45).gradePoint, 1.67);
  assert.equal(calculateUsasGradeFromMark(40).grade, 'D+');
  assert.equal(calculateUsasGradeFromMark(40).gradePoint, 1.33);
  assert.equal(calculateUsasGradeFromMark(35).grade, 'D');
  assert.equal(calculateUsasGradeFromMark(35).gradePoint, 1.0);
  assert.equal(calculateUsasGradeFromMark(34).grade, 'F');
  assert.equal(calculateUsasGradeFromMark(34).gradePoint, 0.0);
  assert.equal(calculateUsasGradeFromMark(0).gradePoint, 0.0);

  const lecturerInput = validateLecturerAcademicResultInput({
    courseOfferingId: 'off-1',
    studentUid: 'stu-1',
    totalMark: 78,
    status: 'published',
  });
  assert.equal(lecturerInput.totalMark, 78);
  assert.equal(lecturerInput.grade, 'A-');
  assert.equal(lecturerInput.gradePoint, 3.87);

  assert.throws(() => calculateUsasGradeFromMark(-1), /between 0 and 100/);
  assert.throws(() => calculateUsasGradeFromMark(101), /between 0 and 100/);
  assert.throws(() => calculateUsasGradeFromMark('abc'), /totalMark/);
});

test('validates Carry (0-60) & Exam (0-40) mark entry, combination, lock resolution, unlock requests, and publish inputs', () => {
  const {
    combineCarryAndExamMarks,
    resolveEffectiveMarkLock,
    validateGradeLockConfigInput,
    validateGradeUnlockRequestInput,
    validateLecturerMarkEntryInput,
    validatePublishGradesInput,
    validateResolveGradeUnlockRequestInput,
  } = require('../lib/admin/domain');

  // Carry mark bounds (0..60, explicit 0 valid)
  const carryOk = validateLecturerMarkEntryInput({
    courseOfferingId: 'off-1',
    studentUid: 'stu-1',
    markType: 'carry',
    mark: 0,
  });
  assert.equal(carryOk.mark, 0);
  assert.equal(carryOk.markType, 'carry');
  assert.equal(
    validateLecturerMarkEntryInput({
      courseOfferingId: 'off-1',
      studentUid: 'stu-1',
      markType: 'carry',
      mark: 60,
    }).mark,
    60,
  );
  assert.throws(
    () =>
      validateLecturerMarkEntryInput({
        courseOfferingId: 'off-1',
        studentUid: 'stu-1',
        markType: 'carry',
        mark: 60.5,
      }),
    AdminDomainError,
  );

  // Exam mark bounds (0..40, explicit 0 valid)
  assert.equal(
    validateLecturerMarkEntryInput({
      courseOfferingId: 'off-1',
      studentUid: 'stu-1',
      markType: 'exam',
      mark: 40,
    }).mark,
    40,
  );
  assert.throws(
    () =>
      validateLecturerMarkEntryInput({
        courseOfferingId: 'off-1',
        studentUid: 'stu-1',
        markType: 'exam',
        mark: 41,
      }),
    AdminDomainError,
  );

  // Combining Carry + Exam marks
  const incomplete = combineCarryAndExamMarks(48, null);
  assert.equal(incomplete.isComplete, false);
  assert.equal(incomplete.totalMark, null);
  assert.equal(incomplete.grade, '');

  const combined = combineCarryAndExamMarks(48, 32);
  assert.equal(combined.isComplete, true);
  assert.equal(combined.totalMark, 80);
  assert.equal(combined.grade, 'A');
  assert.equal(combined.gradePoint, 4.0);
  assert.equal(combined.passed, true);

  // Explicit 0 + 0 is complete (F / 0.00)
  const zeroBoth = combineCarryAndExamMarks(0, 0);
  assert.equal(zeroBoth.isComplete, true);
  assert.equal(zeroBoth.totalMark, 0);
  assert.equal(zeroBoth.grade, 'F');

  // Lock resolution: offering override beats semester master switch
  assert.equal(resolveEffectiveMarkLock({ semesterLocked: false, offeringOverride: null }), false);
  assert.equal(resolveEffectiveMarkLock({ semesterLocked: true, offeringOverride: null }), true);
  assert.equal(resolveEffectiveMarkLock({ semesterLocked: true, offeringOverride: false }), false);
  assert.equal(resolveEffectiveMarkLock({ semesterLocked: false, offeringOverride: true }), true);

  // Lock config, unlock request, resolve, and publish validation
  const lockCfg = validateGradeLockConfigInput({
    scope: 'semester',
    targetId: 'DIT-2026-2027-S1',
    markType: 'carry',
    locked: true,
  });
  assert.equal(lockCfg.locked, true);
  assert.throws(
    () =>
      validateGradeLockConfigInput({
        scope: 'semester',
        targetId: 'DIT-2026-2027-S1',
        markType: 'carry',
        locked: null,
      }),
    AdminDomainError,
  );
  assert.equal(
    validateGradeLockConfigInput({
      scope: 'offering',
      targetId: 'off-1',
      markType: 'exam',
      locked: null,
    }).locked,
    null,
  );

  const reqInput = validateGradeUnlockRequestInput({
    courseOfferingId: 'off-1',
    markType: 'exam',
    reason: 'Student submitted approved medical appeal re-sit.',
  });
  assert.equal(reqInput.markType, 'exam');
  assert.throws(
    () =>
      validateGradeUnlockRequestInput({
        courseOfferingId: 'off-1',
        markType: 'exam',
        reason: 'fix',
      }),
    AdminDomainError,
  );

  const resolveInput = validateResolveGradeUnlockRequestInput({
    requestId: 'req-1',
    decision: 'approved',
    reviewNote: 'Approved for re-entry',
  });
  assert.equal(resolveInput.decision, 'approved');

  const pubInput = validatePublishGradesInput({
    scope: 'offering',
    targetId: 'off-1',
    action: 'publish',
  });
  assert.equal(pubInput.action, 'publish');
});
