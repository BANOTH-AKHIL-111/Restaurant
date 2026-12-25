# Testing report

## Executed tests

| Test surface | What was verified |
| --- | --- |
| Hosted SQL | The SQL workflow runs inside a rollback-only transaction. The Table 5 fixture produced a ₹620 completed order, ₹300 net cash and ₹320 online. The second ticket contained only Chicken 65. Reissuing the bill returned the same snapshot and number. Cleaning released the table. |
| Fresh PostgreSQL 17.6 | All migrations applied from an empty test schema. Independent authenticated connections competed for one table, replayed one payment simultaneously and requested one bill simultaneously. Exactly one table claim, one payment and one bill succeeded as intended. Another waiter could not edit the order. Overpayment returned the correct change. |
| Roles and accounting | Tests covered cross-tenant reads, direct financial-write denial, immediate deactivation, reassignment during a meal, inclusive and exclusive GST, fixed and percentage discounts, historical prices, manager notifications, cancellation, takeaway and duplicate open attendance. |
| Local HTTP services | A fresh GoTrue v2.200.0 and PostgREST 14.3 instance executed the accounts handler and database RPCs. The test registered an owner with mobile and password, provisioned a manager and four employees, changed temporary passwords, signed in by assigned ID, recorded attendance, and ran the entire Table 5 service sequence. An old temporary-password session lost operational access. The test adapter supplied the Edge Function's environment and HTTP listener. |
| Device persistence | A real SQLite database was closed and reopened. The test recovered the same pending operation ID and payload, isolated it by user, retained its conflict and acknowledged only the matching user's record. |
| Flutter | Both apps' sign-in widget tests check role-specific fields and required-field errors. Unit tests cover integer-paise parsing, formatting and the IST midnight boundary. The receipt test checks the permanent bill, split amounts, timestamp and PDF generation for 58 mm and 80 mm. |

The SQL tests roll back their fixtures. The authenticated HTTP scenario uses an isolated local instance.

## Repeat the tests

Run `flutter analyze` from the repository root and `flutter test` within each of `apps/owner_app`, `apps/staff_app`, `packages/shared_models` and `packages/shared_database`. The SQLite test uses the host SQLite shared library through FFI; on Linux expose `libsqlite3.so` in the dynamic library search path.

Run the PostgreSQL integration suite under a non-root account with Node.js 22 or later:

```sh
cd tests/postgres
npm ci
npm test
```

This suite starts a disposable loopback database, creates narrow platform fixtures for Auth identity and Storage metadata, applies the checked-in migrations, runs the two SQL test files, then exercises independent database sessions. Data is removed when the test server stops.

For the HTTP scenario, use a fresh local Supabase stack with its phone provider enabled for password authentication. Serve the accounts function and use the local anon or publishable key:

```powershell
$env:TEST_SUPABASE_URL = "http://127.0.0.1:54321"
$env:TEST_PUBLIC_KEY = "<local public key>"
node tests/http_workflow.mjs
```

The HTTP script accepts loopback URLs only and requires an empty test restaurant database. Its fixed numbers are for the local test cases. The HTTP workflow does not use test codes or an SMS provider.

## Device acceptance still required

- Verify owner signup and staff first-login password change on a handset.
- Install both debug packages on an Android phone or tablet. Exercise the dashboards on two signed-in devices, including foreground Realtime alerts and a network outage/reconnection. The database, HTTP and SQLite tests cover the underlying operations separately.
- Pair the intended ESC/POS printer, test Nearby devices permission, print both paper widths and reprint the same number. PDF generation and Bluetooth hardware output are separate checks.
- Supply a release keystore for a release APK. Keep release credentials out of the repository.

## Version 1.1.1 checks

Flutter widget tests cover owner and staff sign-in, receipt generation, and kitchen and cleaning history after restoring a saved scroll position. The SQL workflow verifies that repeating kitchen transitions keeps the latest ticket state and does not resend ready notifications. The local HTTP suite exercises provisioning, password changes and the service workflow through billing and cleaning.
