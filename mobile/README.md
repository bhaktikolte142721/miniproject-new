# sentinel_ward_mobile

Nurse-facing Android/Flutter application for SENTINEL-Ward.

## Android Release Signing Setup

Debug builds continue using the standard Android debug keystore automatically. Release builds require an explicit release keystore configured via either untracked `mobile/android/key.properties` or environment variables (`SENTINEL_KEYSTORE_PATH`, `SENTINEL_KEYSTORE_PASSWORD`, `SENTINEL_KEY_ALIAS`, `SENTINEL_KEY_PASSWORD`) and do **not** fall back to debug keys.

1. Generate a private upload/release keystore outside Git (store it safely, never commit `.jks` or `.keystore` files):
   ```powershell
   keytool -genkey -v -keystore "$HOME\sentinel-ward-release.jks" -keyalg RSA -keysize 2048 -validity 10000 -alias sentinel_ward_release
   ```
2. Copy `mobile/android/key.properties.example` to `mobile/android/key.properties` (excluded by `.gitignore`) and populate `storeFile`, `storePassword`, `keyAlias`, and `keyPassword` (or export the `SENTINEL_KEYSTORE_*` environment variables in CI).
3. Build the signed release APK/AAB:
   ```powershell
   flutter build apk --release
   ```

## Getting Started

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)
