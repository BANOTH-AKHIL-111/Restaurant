# Authentication and offline operation

## Accounts

Owner registration uses the accounts Edge Function to create a fresh Supabase Auth identity with a mobile login ID and password. No message is sent. Supabase’s internal confirmation flag enables password login and does not establish phone ownership. The restaurant setup RPC derives the user from the authenticated session, checks the server-owned staff flag and creates a new tenant. It accepts no existing tenant identifier.

The accounts Edge Function uses Supabase's server-provided service-role credential for Auth administration. It verifies the caller before provisioning and registers the new employee using the caller's own access token. A manager can provision staff roles. An owner can also provision managers. A global sequence gives each staff login ID a unique suffix across restaurants and branches.

The Staff app submits the ID and password to the function over HTTPS. The server resolves the phone and authenticates against Supabase Auth. ID-based attempts are limited to ten per five-minute window per ID. Supabase Auth also enforces its configured platform rate limits. The first session can see the account's status. Operational access starts after the employee proves the current temporary password, chooses a new password and signs in again. Password changes revoke prior sessions. Forgotten passwords require help from the project administrator. Tokens are stored using Android secure storage. Roles come from protected database rows.

Use **Team → Edit team member → Active account → No** to remove operational access while retaining records. If the person was handling a meal, a manager or owner can open that order and assign an active waiter. Historic bills retain the original snapshot. Menu availability and retired tables also preserve prior transactions.

## During an outage

| Action | Device behavior |
| --- | --- |
| Browse menu, tables and orders already loaded | Shows this account's last successful cache |
| Create a dine-in or takeaway order, add lines | Persists a UUID-tagged request in SQLite |
| Start or finish an already cached kitchen ticket | Queues the requested transition |
| Record a payment for an already served order | Saves a pending request; server confirmation is required for completion, billing and cleaning |
| Attendance, serving, cancellation, management, account changes, bill generation and cleaning | Require connectivity |
| Notify another device | Requires connectivity; queued tickets become visible after server acceptance |

The status control in the top bar opens the synchronization queue. Refresh manually or leave the dashboard open. Realtime changes and a 20-second refresh timer trigger updates while running. Android may suspend the process in the background. Queued operations survive an app restart and resume after the same user returns.

Every replay verifies the queue owner, operation UUID, original payload, branch, role, expected prices and applicable order version. A repeated accepted operation returns its original result. Business conflicts remain visible. Refresh the live order, identify what changed, discard the rejected request and enter the corrected operation. For a payment, reconcile the tender with the cashier before re-entering it. A retry after an uncertain network response uses the same operation ID.

There is no local peer-to-peer server. Two offline devices may each draft an order for the same apparent table. Only one can obtain the server's reservation. A newly drafted offline order cannot be served by a different device until the kitchen receives it. A recently revoked account might retain an already displayed offline view until its next server contact. Database authorization prevents subsequent unauthorized server writes and reads.

## Notifications

Open **Inbox** for persistent recipient-specific messages. Tap a notification to mark it read. While connected, Realtime refreshes the dashboards and incoming kitchen notifications request an audible system alert. Android audio settings control the audible result. In-app-only delivery was selected during implementation. Firebase registration, device-token transfer and closed-app push delivery are disabled.
