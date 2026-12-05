# Release builds

Run `dart run tool/build_release.dart` for checked, per-architecture APKs. Install only the APK matching the device; do not combine them into a universal APK. ARM64 is used by most current Android phones. The other APKs retain ARMv7 and x86_64 support. Output: `build/app/outputs/flutter-apk/`.

For Google Play, use `dart run tool/build_release.dart --store`. It runs analysis and the full test suite before producing an Android App Bundle; Play delivers only each device's required architecture. Store bundles are blocked without production signing configuration. Local release APKs still allow the existing debug key for testing.

Create private `android/key.properties` using your upload key:

```properties
storeFile=C:/private/paxfox-upload.jks
storePassword=YOUR_PRIVATE_PASSWORD
keyAlias=YOUR_UPLOAD_KEY_ALIAS
keyPassword=YOUR_PRIVATE_PASSWORD
```

Keep the key and passwords outside version control and back them up securely. `key.properties` and keystore files are ignored. Reuse the established signing identity for updates; a differently signed APK cannot update an existing installation. This repository does not contain production keys.

Before submission, increment `version` in `pubspec.yaml`, verify invoice capture/PDF export, ZIP backup/restore and reminder delivery on physical devices, and complete store privacy/data-safety declarations for documents sent to Gemini. Support/legal options currently have deferred actions; supply their intended destinations before presenting them as working support links. iOS requires macOS/Xcode, signing, archive and physical-device verification.

Size analysis: `flutter build apk --release --target-platform android-arm64 --analyze-size`. Keep icon tree shaking enabled. Mobile uses the platform sqflite database; the sqlite3 hook uses system SQLite for desktop/test FFI (`winsqlite3` on Windows), avoiding a redundant bundled engine. Preserve database migration, restore and financial tests when changing this configuration.

Generated reports, captures and logs belong under ignored `build/`, not the repository root. Tests and benchmark tools are development files and are not shipped in the app.
