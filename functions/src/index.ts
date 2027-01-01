import { getApps, initializeApp } from 'firebase-admin/app';

// Initialize the Admin SDK once for trusted backend modules.
// Supports both Firebase Cloud Functions and standalone Spark-mode server.ts.
if (getApps().length === 0) {
  initializeApp();
}

export {
  createStaffLoginCaptcha,
  verifyStaffLoginCaptcha,
} from './auth/captcha';

export { staffSignIn } from './auth/staffSignIn';

export {
  closeAttendanceSession,
  createAttendanceSession,
  getAttendanceQr,
  getLecturerOfferingStudents,
  getLecturerSessionAttendance,
  getStudentAttendanceHistory,
  listLecturerAttendanceSessions,
  openAttendanceSession,
  setLecturerStudentAttendance,
  submitAttendance,
} from './attendance';

export {
  createSyntheticAdmin,
  createSyntheticLecturer,
  createSyntheticStudent,
  deleteAdminAccount,
  getAdminDashboardOverview,
  getStudentProfile,
  listAuditLogs,
  listUsers,
  recordAdminAuthEvent,
  resetAdminPassword,
  resetUserPassword,
  updateLecturerProfile,
  updateStudentProfile,
  updateUserStatus,
} from './admin/users';

export {
  assignStudentEnrollment,
  deletePortalRecord,
  deleteSupportTickets,
  listDailyQuotes,
  listGradeUnlockRequests,
  listLecturerCourseResults,
  publishAcademicResults,
  requestGradeUnlock,
  resolveGradeUnlockRequest,
  setGradeLockConfig,
  submitSupportTicket,
  updateEnrollmentStatus,
  updateSupportTicket,
  upsertAcademicResult,
  upsertBulletin,
  upsertCalendarEvent,
  upsertCourse,
  upsertCourseOffering,
  upsertDailyQuote,
  upsertLecturerAcademicResult,
  upsertLecturerMarkEntry,
} from './admin/portal';
