# SmartUMC Agent Instructions

## Project identity and scope

SmartUMC (Smart USAS Mobile Campus) is a Flutter/Dart FYP system using Firebase Authentication, Cloud Firestore, Firebase Hosting, and a trusted Node.js/TypeScript API server hosted on Render. The confirmed scope is Diploma in Information Technology (DIT) at Universiti Sultan Azlan Shah (USAS), academic session 2026/2027, using the lecturer-approved USAS DIT course, lecturer, and class demonstration dataset (with synthetic fixtures retained for automated tests and local emulators).

## Confirmed architecture

- One shared Flutter repository (`lib/`) and trusted Node.js/TypeScript backend (`functions/`), with Cloud Firestore (`smartumc-2cdc4`, 16 flat collections) as the primary database.
- **Student experience:** Untethered Android Release APK (`app-release.apk`) pointing to `https://smartumc-api.onrender.com`.
- **Web Portal (`https://smartumcportal.web.app`):** Unified, role-agnostic Staff ID login (`Staff ID` + `Password` + 5-character server-signed visual CAPTCHA + 5-attempt 60-second cooldown rate limit) that automatically routes authenticated users to their role workspace via Firebase Auth custom claims:
  - **Lecturer Web Portal:** Assigned courses & rosters, attendance session creation/management/early close, 60-second HMAC-SHA256 rotating dynamic QR (or static QR), live attendance tracking with clickable Google Maps GPS links & manual Present/Absent overrides, split **Carry Marks (0–60%)** and **Exam Marks (0–40%)** entry (auto-combining into a read-only **Grading** summary using USAS continuous mark-to-pointer grading `80–100 = 4.00 A`, `35–79` continuous pointer, `≤ 1.99 Fail`, saved as Draft with unlock requests when locked), and support ticket submission.
  - **Admin Web Portal:** Student & lecturer account management, academic courses, class scheduling, course registration, read-only academic results observation, university & club bulletin management (with University/Club filter, custom logos, and strict PDF/JPEG-only attachments up to 3 MB via Firestore chunking), academic calendar, and support ticket management.
  - **Super Admin Exclusive Governance:** Admin account management, Security & System Audit Logs, Daily Motivation Quotes management, and Academic Grading Governance (semester & per-course Carry/Exam mark lock toggles, lecturer unlock request approvals, and explicit push/unpublish of completed grades to the Student App), enforced in both UI navigation and trusted backend callables.
- Student sign-in uses Matric Number and password (internal Firebase Auth alias `<matric>@student.smartumc.invalid`, visible campus email `@student.usas`). Staff sign-in uses Staff ID and password (internal Firebase Auth alias `<staffId>@staff.smartumc.invalid`, visible campus email `@staff.usas`). Clients cannot assign or elevate roles.
- Attendance evidence supports lecturer review and fraud mitigation. Physical-class workflows collect GPS evidence (including mock-GPS detection); unavailable or unreliable GPS maps to the Yellow indicator rather than auto-rejecting. Online sessions may omit precise location.
- Approved attendance display indicators: **Green** = location verified; **Yellow** = scanned without verified/shared location; **Red** = no scan recorded / marked absent. Detailed location verification evidence remains separate from these indicators.

## Implementation status discipline

Inspect relevant source and configuration before making changes. Never infer implementation from plans, comments, UI, generated artifacts, or dependencies alone. Label findings in documentation as **Confirmed requirement**, **Code-verified implementation**, **Proposed design**, or **Pending approval**. Report conflicts and unresolved decisions instead of silently resolving them.

## Coding conventions

- Use readable, idiomatic Dart/TypeScript and existing analyzer/lint conventions.
- Inspect existing architecture and state-management patterns before adding or changing code.
- Prefer reusable widgets (`AdminFormModal`, `PortalDropdownField`, `showPortalDeleteDialog`, `adminStatusBadge`) and clear separation between presentation, application/domain logic, and data access.
- Keep changes scoped; do not replace working code without understanding its purpose.
- Do not add dependencies without explaining their purpose and obtaining project director approval.
- Preserve Android and web compatibility where code is shared; verify both targets when relevant.

## Folder organization principles

- Keep Flutter application code under `lib/`, organized by feature and shared core responsibilities.
- Keep trusted backend TypeScript code and unit tests under `functions/`.
- Keep Flutter tests under `test/` mirroring feature boundaries where practical.
- Keep reusable agent skills under `.agents/skills/<skill-name>/SKILL.md`.
- Keep project documentation, remastered FYP diagrams, and presentation decks under `docs/`.

## Security requirements

- Never expose credentials, service-account keys, private signing material, or QR/CAPTCHA secrets.
- Never store passwords in Firestore.
- Never trust client-provided roles or allow clients to assign privileged roles.
- Enforce authorization in Cloud Firestore Security Rules (`firestore.rules`, zero client writes across all 15 collections) and trusted backend validation (`verifyIdToken(token, true)` + custom claims + token revocation); UI visibility and client routing are not security boundaries.
- Enforce server-signed 5-character visual CAPTCHA, Firestore-backed 5-attempt 60-second lockout (`securityRateLimits`), server-side failed-login audit logging, and custom-token exchange via the `staffSignIn` callable on staff portal sign-in. Minimum password length is 8 characters.
- Restrict bulletin uploads strictly to PDF and JPEG (verified by both MIME type and binary magic bytes, max 3 MB) with no external URL uploads.
- Require explicit confirmation dialogs before every destructive action (Delete, Drop, Deactivate, Sign Out).
- Do not modify Firebase production configuration or deploy Firebase services without explicit project director approval.

## Database design principles

- Cloud Firestore (`smartumc-2cdc4`) uses 16 flat collections: `users`, `semesters`, `courses`, `courseOfferings`, `enrollments`, `attendanceSessions`, `attendanceRecords`, `bulletins`, `bulletinAttachments` (with `chunks` subcollection for >650 KB up to 3 MB PDF/JPEG attachments), `calendarEvents`, `academicResults`, `supportTickets`, `auditLogs`, `dailyQuotes`, `securityRateLimits`, and `gradeUnlockRequests`.
- Attendance, audit logs, daily quotes, security rate limits, and grade unlock requests are strictly denied to direct client Firestore access (`API-only`). All mutations across all collections execute through trusted backend callables.
- Account creation and academic enrollment are separate trusted operations; students cannot modify trusted academic records.

## Testing expectations

- Add appropriate unit, widget, and integration tests for changed behavior.
- Cover authentication, trusted role resolution, CAPTCHA & rate limiting, RBAC, Firestore authorization, attendance, QR expiry/rotation, location outcomes, USAS grading, PDF/JPEG magic-byte validation, and regressions.
- Report tests that could not be run and the reason. Do not claim tests passed unless they were executed and observed.
- Use synthetic fixtures in all automated tests.

## Documentation requirements

- Keep requirements, architecture, database schema, FYP diagrams, and presentation docs in `docs/` aligned with verified code.
- Distinguish requirements from code-verified implementation, proposed design, and pending approval.

## Git and version-control expectations

- Inspect repository status and diffs before and after changes when Git metadata is available.
- Do not discard, overwrite, or reformat unrelated user changes.
- Keep changes focused and reviewable; commit and push to configured remotes (`nadzz` and `origin`) as requested by the project director.

## AI agent restrictions

1. Inspect existing files before changing them.
2. Never replace working code without understanding its purpose.
3. Never introduce dependencies without explaining and obtaining approval.
4. Never change approved architectural decisions independently.
5. Never assume a documented feature is implemented.
6. Never invent database collections or application requirements.
7. Never expose credentials or secrets.
8. Never modify Firebase production configuration or deploy services without explicit approval.
9. Report unresolved decisions instead of making unsupported assumptions.
