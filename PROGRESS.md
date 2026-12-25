# Changes by version

## 1.1.0

- Added password-only owner enrollment and staff first-login password changes.
- Fixed first-login completion after Supabase Auth revokes password-change sessions.

## Dashboard and kitchen synchronization update (1.1.1)

- Gave expansion panels separate saved state keys. Dashboard scroll offsets and history expansion state no longer share a Flutter storage entry.
- Made repeated Start and Ready transitions idempotent in Supabase. The application clears old kitchen conflicts only when a fresh server read confirms that the same ticket has reached the requested state. Genuine conflicts remain visible.
- Each queued action reports its own outcome. Waiters see Collect payment only after all tickets are served.
- Hid the Flutter DEBUG ribbon and kept the Android IDs and debug signing key for in-place installation.
