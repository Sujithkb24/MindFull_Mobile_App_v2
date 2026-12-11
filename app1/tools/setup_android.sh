#!/usr/bin/env bash
# One-time Android setup. Run from the project root with Flutter installed:
#   bash tools/setup_android.sh
set -euo pipefail
cd "$(dirname "$0")/.."

# 1. Generate the Android runner (keeps lib/, pubspec.yaml and assets untouched).
flutter create --org com.mindfull --project-name mindfull_app --platforms=android .

# 2. Copy the manifest, MainActivity and backup rules.
cp android_overlay/AndroidManifest.xml android/app/src/main/AndroidManifest.xml
mkdir -p android/app/src/main/res/xml android/app/src/main/kotlin/com/mindfull/mindfull_app
cp android_overlay/data_extraction_rules.xml android/app/src/main/res/xml/data_extraction_rules.xml
cp android_overlay/MainActivity.kt android/app/src/main/kotlin/com/mindfull/mindfull_app/MainActivity.kt
rm -f android/app/src/main/java/com/mindfull/mindfull_app/MainActivity.java 2>/dev/null || true

# 3. minSdk 26 (Health Connect), desugaring is not required.
for f in android/app/build.gradle.kts android/app/build.gradle; do
  [ -f "$f" ] || continue
  sed -i -E 's/minSdk(Version)? *= *flutter\.minSdkVersion/minSdk = 26/; s/minSdkVersion +flutter\.minSdkVersion/minSdkVersion 26/' "$f"
done

cat <<'EOF'

Done. Remaining manual steps:
  1. Put your Firebase file at android/app/google-services.json
     (or run `flutterfire configure`), and add the google-services Gradle plugin.
  2. bash tools/fetch_fonts.sh        # downloads Fraunces and Noto Serif (OFL)
  3. flutter pub get
  4. flutter run -t lib/main_dev.dart --dart-define=FLAVOR=dev
     Real device against a LAN backend:
       --dart-define=API_BASE_URL=http://<pc-ip>:8000/api/v1 --dart-define=EMULATOR_HOST=<pc-ip>
     Staging/prod: --dart-define=USE_EMULATORS=false and set API_BASE_URL.
EOF
