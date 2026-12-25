# Architecture and database

```mermaid
flowchart LR
 O[Owner APK] --> S[Shared Flutter services]
 A[Staff APK] --> S
 S <--> L[(Private SQLite cache and queue)]
 S --> Auth[Supabase Auth]
 S --> Edge[accounts Edge Function]
 Edge --> Auth
 S --> API[PostgREST and RPC]
 Edge --> API
 API --> PG[(PostgreSQL with RLS)]
 PG --> RT[Supabase Realtime]
 RT --> S
 PG --> N[Recipient notification rows]
 A --> PDF[PDF preview, save and share]
 A --> BT[Bluetooth Classic ESC/POS]
```

## Entity relationships

```mermaid
erDiagram
 RESTAURANTS ||--o{ BRANCHES : contains
 BRANCHES ||--o{ PROFILES : assigns
 AUTH_USERS ||--o| PROFILES : identifies
 ROLES ||--o{ PROFILES : authorizes
 PROFILES ||--o| EMPLOYEES : has
 PROFILES ||--o{ ATTENDANCE : records
 BRANCHES ||--|| RESTAURANT_SETTINGS : configures
 BRANCHES ||--o{ RESTAURANT_TABLES : contains
 BRANCHES ||--o{ MENU_CATEGORIES : groups
 MENU_CATEGORIES ||--o{ MENU_ITEMS : contains
 MENU_ITEMS ||--o{ MENU_PRICE_HISTORY : tracks
 RESTAURANT_TABLES o|--o{ ORDERS : hosts
 PROFILES ||--o{ ORDERS : handles
 ORDERS ||--o{ ORDER_ITEMS : snapshots
 MENU_ITEMS ||--o{ ORDER_ITEMS : identifies
 ORDERS ||--o{ KITCHEN_TICKETS : submits
 KITCHEN_TICKETS ||--o{ KITCHEN_TICKET_ITEMS : includes
 ORDER_ITEMS ||--|| KITCHEN_TICKET_ITEMS : routed
 ORDERS ||--o{ ORDER_STATUS_HISTORY : records
 ORDERS ||--o| PAYMENTS : settles
 PAYMENTS ||--|{ PAYMENT_SPLITS : allocates
 ORDERS ||--o| BILLS : invoices
 ORDERS ||--o| TABLE_CLEANING_TASKS : creates
 PROFILES ||--o{ NOTIFICATIONS : receives
 PROFILES ||--o{ ACTIVITY_LOGS : acts
 PROFILES ||--o{ SYNCHRONIZATION_OPERATIONS : originates
 PROFILES ||--o{ DEVICE_TOKENS : reserved
```

The migrations define all keys, constraints, grants, triggers, policies and the Realtime publication. Operational records carry a branch foreign key. The branch identifies the restaurant. The initial deployment gives each profile one branch. Adding more branches uses the same schema. Cross-branch management screens would require additional assignments and policy changes.

## Client and server interface

Use the Supabase Dart client with the publishable key and the signed-in user's session. PostgREST returns rows visible under RLS. Public write privileges are revoked on operational tables. Atomic commands run behind RPCs with live account, branch, role and ownership checks. Counts, charts and reports are computed from authorized paginated reads. Dates are stored as timestamps with timezone and displayed in Asia/Kolkata.

| Interface | Inputs | Result |
| --- | --- | --- |
| Edge `accounts` action `owner_signup` | Owner mobile login ID, password, contact details | New Auth user eligible for password sign-in |
| `open_restaurant` | `full_name, restaurant_name, contact_email` | New restaurant UUID and seeded branch |
| Edge `accounts` action `invite` | Signed-in owner/manager, employee fields, role, temporary password | Unique assigned login ID |
| Edge `accounts` action `login` | Login ID and password | Refresh token exchanged for a client session |
| Edge `accounts` action `change_password` | Authenticated session, current password, new password | Password updated, prior sessions revoked and first-login restriction cleared |
| `session_active` | Current bearer token | Whether the session has operational access |
| `operate` | Operation UUID, action name and JSON payload | Committed operation result, or original result on identical replay |
| `replay_operation` | Expected user UUID plus the same operation arguments | Verifies the local queue owner before replay |
| `manage` | Entity and validated JSON fields, ID and previous row on edits | Updated or created row ID |
| `retire_table` | Table UUID and expected number | Removes an unused table from the floor plan |
| `assign_open_order` | Open order UUID, replacement waiter UUID, expected version | Transfers an inactive waiter's order and logs the change |
| Storage `menu-images` | Branch-prefixed unique filename, JPEG, PNG or WebP | Public menu image URL |

### Service commands

| Action | Relevant payload | Server requirement |
| --- | --- | --- |
| `order` | `kind, table_id, lines[]` | Available table for dine-in and current item price and availability |
| `add` | `order_id, version, lines[]` | Assigned waiter and unchanged open order |
| `start`, `ready` | `order_id, ticket_id` | Chef and permitted ticket transition |
| `serve` | `order_id, ticket_id` | Assigned waiter and unserved ready ticket |
| `cancel` | `order_id, version, reason` | Assigned waiter and unpaid order |
| `pay` | `order_id, version, cash, online` | All tickets served, full coverage and assigned waiter |
| `bill` | `order_id` | Completed order and cashier or management role |
| `clean_start`, `clean_done` | Cleaning task ID | Cleaner or management role |
| `check_in`, `check_out` | Empty object | Active account and valid attendance transition |
| `read` | Notification ID | Recipient's own notification |

Each line contains a menu item UUID, expected unit price in paise, integer quantity and optional instructions. The server locks the table and order rows, checks expected state, copies the current item data and submits only the new lines to a new ticket. Serving changes the financial order to ongoing. Dispatching an additional ticket preserves that status.

Tax settings are captured when opening an order. Discounts apply to the subtotal before GST. Rates are integer basis points. PostgreSQL uses exact numeric arithmetic and rounds to the nearest paisa. Inclusive GST is extracted from the discounted price. Exclusive GST is added. Payment splits record net cash and online revenue. Cash tendered above the balance becomes change. Each paid order has at most one payment and one permanent bill snapshot.
