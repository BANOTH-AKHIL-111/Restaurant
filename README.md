# My Restaurant

My Restaurant is a restaurant management system built with Flutter and Supabase. It has two Android apps that share the same backend. The Owner app manages the restaurant, and the Staff app gives each worker a dashboard based on their assigned role.

## What it does

- **Owner and managers** manage tables, menu items, staff, attendance, settings and sales reports.
- **Waiters and chefs** send orders to the kitchen, track preparation and mark dishes served. Additional items create a separate kitchen ticket.
- **Cashiers and cleaners** handle split payments, permanent bills, PDF and ESC/POS receipts, and table turnover after payment.
- **Shared services** provide in-app notifications, offline queuing, Supabase authentication and database authorization. The UI uses English, Indian rupees and Kolkata time.

## Run locally

Use Flutter 3.38.5, Dart 3.10.4, JDK 17 and Android SDK 36. The apps support Android 7.0 and later.

1. Create your own Supabase project, apply the migrations, deploy the `accounts` Edge Function and enable phone password authentication. [Backend setup](docs/installation.md#database-deployment)
2. Copy `.env.example` to `.env.local` and fill in your project's URL and publishable key. Run `flutter pub get --enforce-lockfile` from the repository root. [Configuration](docs/installation.md#project-configuration)
3. From `apps/owner_app` or `apps/staff_app`, run `flutter run --dart-define-from-file=../../.env.local`. [Android build guide](docs/installation.md)
4. In the Owner app, create an owner account and restaurant. Use **Team** to add your manager or staff and share their assigned login IDs privately.

## Repository layout

| Path | Contents |
| --- | --- |
| `apps/owner_app` | Owner Android application |
| `apps/staff_app` | Staff Android application |
| `packages/` | Shared Flutter services, models, local database and UI |
| `supabase/` | Database migrations, seed checks and accounts Edge Function |
| `tests/` | SQL and HTTP workflow tests |

[Architecture](docs/architecture.md) · [Operations](docs/operations.md) · [Testing](docs/testing.md) · [Changelog](PROGRESS.md)
