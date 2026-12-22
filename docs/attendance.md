# Staff attendance

Staff can open **Attendance** from Work & Tasks or the main menu. Technicians also have a time clock shortcut on their dashboard. The staff permission is `attendance.view`. Customer accounts have no access.

## Before rollout

1. Test on a staging copy with the current profiles and user access control migrations. Check for earlier attendance installations. This module keeps its own records in the private `staff_attendance` schema. It does not automatically import the prototype's public tables. Reconcile any earlier attendance records before switching.
2. Review `supabase/migrations/20261221000001_staff_attendance.sql` with the database owner. Take a verified backup before the production change. Use the single reviewed migration, not the old branch's 044 migration or a bulk reset. It installs eight authenticated database functions, without sample offices or automatic enrollment. Keep the private schema out of the Supabase exposed schemas list.
3. From a staff admin or super admin account, open **Attendance → Attendance setup**. Enter a verified office address, latitude, longitude and radius. Add a daytime shift with start and end times in IST, required hours and grace period. Assign each employee to an office and shift, and select a reporting manager. Managers only review employees assigned to them. Admins can view all attendance and review other staff. A separate approver is required for their own corrections.
4. On a physical test device, verify location permission, check-in inside and outside the office, break start and end, checkout, the monthly PDF, and a correction approval. Browser location requires a secure context. Verify the app and database are both running the intended version before enabling general use.

## Current rules

- The server supplies the employee identity, date and timestamps. The business day is India time. The form supports same-day shifts. One check-in is allowed per day. An unfinished shift can be closed for up to 24 hours.
- On a flexible shift, check-in opens at the shift start. The start time plus the grace period is the last on-time check-in. The target checkout moves with the actual check-in and any logged breaks. Checking out before the required working time is allowed and flagged Early. For example, a 09:45 check-in with eight required hours and a 15-minute break gives an 18:00 target. A fixed shift still uses the configured end time.
- With Sunday off enabled, Sunday check-ins and corrections are unavailable. Staff can still finish a Saturday shift on Sunday within the 24-hour limit. No Sunday attendance entries are generated.
- An optional assignment allows the employee to use the clock voluntarily. The employee can leave the manager field empty. An admin cannot approve their own correction. The app checks current profile access without adding foreign keys to the existing public profile tables.
- Each shift and break action requires an online location reading. The record must be within the assigned office radius. Maximum accepted accuracy in metres is the smaller of 150 and the office radius. The app does not collect background location. Device readings are not proof of physical presence.
- Only logged break time is deducted. Overtime is counted after the shift's required hours. Less than half the required hours is a half day. An unmarked day is not automatically recorded as absent.
- A correction requires times and a reason. Approval recalculates hours, retains original events and logs the previous state. An outdated request cannot silently replace a changed record.
- To pause access, disable Attendance for the relevant staff in user access control. Avoid dropping tables or restoring over newer records.

## Editing offices and shifts

For an existing attendance installation, apply only `supabase/migrations/20261221000002_staff_attendance_edits.sql` after the base attendance migration is in place. No staff setup needs to be repeated. Deploy the updated client after the migration.

Active admins and super admins can edit offices and shifts from Attendance setup. The database checks the role again at save time. A successful edit creates a new active version and moves the affected assignments together. Prior records retain the original version. Resolve open shifts and pending corrections for missing records first. Reopen setup if another admin has already changed the selected version.

## Local verification

Run the following from the Flutter project root. The first command uses the normal Flutter test suite. The database checks also require Node and `@electric-sql/pglite` (tested with 0.6.3) available to the scripts in `tools/attendance`.

```sh
flutter test test/admin_access_control_test.dart test/attendance_module_test.dart test/attendance_flow_test.dart
node tools/attendance/verify.mjs
node tools/attendance/edit_setup.mjs
node tools/attendance/flexible_shift.mjs
flutter test tools/attendance/setup_flow_test.dart
```

Each database check creates a new in-memory PostgreSQL database with synthetic staff profiles. It applies the access control and attendance migrations locally. It does not use live credentials, copy customer records or create a persistent office.

- The Admin Panel test opens **Access Control** from the header and **Access** from the staff list. It checks permission loading, retry, saving and reopening the selected employee using an in-memory service.
- The SQL test checks the access control RPC, its audit history, staff and manager visibility, duplicate entries, assignment conflicts, clock events, corrections and migration replay. A simulated 9 h 30 min shift with a 30 min break should produce 540 worked minutes and 60 overtime minutes.
- The flexible shift test uses a controlled clock in memory. It covers the 09:30–10:00 check-in window, a 100 m office radius, optional attendance, Early and Late flags, a correction and the Saturday-to-Sunday boundary.
- The combined test drives the Flutter screens and uses the app's repository to submit the actual form values through a local test transport. It creates a 150 m office, assigns a 09:00–18:00 shift with 8 required hours and 15 minutes of grace, and assigns a reporting manager. It checks both sides of the office radius, break and checkout buttons, and employee and manager reports. GPS readings and user identities are simulated. The test does not exercise a physical GPS sensor or a hosted Supabase endpoint.
