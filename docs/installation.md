# Installation and external services

## Android phones and tablets

Use an ARM64, 32-bit ARMv7 or x86-64 Android device running Android 7.0 or newer. Install the Owner APK on the proprietor's device. Install the Staff APK on the service devices. Both packages may coexist on one device. Android might require permission to install from the file manager or browser used to open a debug APK.


## Account access

Keep Supabase **Phone** enabled because Supabase uses the mobile number as the Owner app's password login ID. Leave phone confirmations enabled for Supabase's separate public signup endpoint. The updated app uses its own account endpoint and never requests a code. No SMS provider is needed by this app flow.

Owner signup creates a fresh Auth identity and assigns no existing restaurant. Password changes require the current password. Forgotten passwords require an administrator-assisted reset. A mobile number used for password registration is an identifier and gives no proof of phone ownership. Only public connection values belong in either app.


## Bluetooth thermal printers

1. Use a Bluetooth Classic ESC/POS printer that exposes the Serial Port Profile. Pair it in Android Bluetooth settings before opening the bill.
2. Open a completed order in the cashier dashboard. Generate the bill and choose **58 mm** or **80 mm**. The PDF preview, save and share actions all use its permanent number and stored snapshot.
3. Select **Choose printer**, grant Nearby devices permission on Android 12 or later and choose the paired printer. Select **Print receipt**. The status reports whether the app wrote the receipt to the socket. Paper-out, unsupported cut commands and mechanical print quality require a physical check.
4. To reprint, open the existing bill from history. The app reuses its number and snapshot. Printer output uses 32 or 48 text columns and “Rs” for the currency. The built-in Bluetooth renderer uses ASCII and substitutes unsupported characters. PDFs embed a Unicode font.

## Windows 11 development

Install Git, VS Code with the Flutter/Dart extensions, Flutter 3.38.5 stable, a JDK 17 installation, and the Android SDK command-line tools. Install Android SDK Platform 36, Platform Tools, Build Tools 35.0.0, CMake 3.22.1 and NDK 28.2.13676358 through SDK Manager. Gradle may also request SDK Platforms 34 and 35 for plugins. Set `JAVA_HOME`, `ANDROID_HOME` and the Flutter `bin` directory in PATH.

First set up the backend and local configuration below. Then run these commands from the repository root in PowerShell:

```powershell
flutter doctor -v
flutter doctor --android-licenses
flutter pub get --enforce-lockfile
flutter analyze
Push-Location apps/owner_app
flutter test
flutter build apk --debug --target-platform android-arm,android-arm64,android-x64 --dart-define-from-file=../../.env.local
Pop-Location
Push-Location apps/staff_app
flutter test
flutter build apk --debug --target-platform android-arm,android-arm64,android-x64 --dart-define-from-file=../../.env.local
Pop-Location
New-Item -ItemType Directory -Force dist | Out-Null
Copy-Item apps/owner_app/build/app/outputs/flutter-apk/app-debug.apk dist/MyRestaurant-Owner.apk
Copy-Item apps/staff_app/build/app/outputs/flutter-apk/app-debug.apk dist/MyRestaurant-Staff.apk
```

USB debugging permits installation with `adb install -r dist/MyRestaurant-Owner.apk` and `adb install -r dist/MyRestaurant-Staff.apk`. Use a matching signature for updates. The APKs also contain the Flutter engine for x86-64 Android emulators.

### Project configuration

Copy `.env.example` to `.env.local` at the repository root. Set `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` from your Supabase project's Connect dialog. From either app directory, run:

```powershell
flutter run --dart-define-from-file=../../.env.local
```

Flutter embeds these public client values in the build. Keep credentials for admin access, database connections and release signing out of client configuration. The local file is ignored by Git. A local Supabase instance serving an Android emulator typically uses `10.0.2.2` as the host address and needs a debug-only HTTP network configuration when using cleartext. Use HTTPS for hosted builds.

### Database deployment

From the repository root, point the Supabase CLI at a project you control, then apply the migrations and deploy the accounts function:

```sh
supabase login
supabase link --project-ref YOUR_PROJECT_REF
supabase db push
supabase functions deploy accounts --no-verify-jwt
```

Enable **Phone** under Supabase authentication providers for password sign-in. The accounts function handles its own authentication and role checks, and Supabase supplies its server-side environment. With Docker and Supabase CLI, you can use `supabase start` to run a separate local stack. An authenticated owner seeds restaurant data when they create a branch.

### Release signing

Configure `RESTAURANT_KEYSTORE` with an absolute keystore path, `RESTAURANT_KEY_ALIAS`, `RESTAURANT_STORE_PASSWORD` and `RESTAURANT_KEY_PASSWORD` in the build user's environment or a CI secret store. Both Gradle modules read these settings for release builds. From the corresponding app directory, run `flutter build apk --release --dart-define-from-file=../../.env.local`, then verify the certificate with Android Build Tools `apksigner verify --print-certs`. Keep the keystore and secrets outside the repository.
