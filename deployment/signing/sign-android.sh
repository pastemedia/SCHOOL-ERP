#!/usr/bin/env bash
set -euo pipefail
umask 077
export OMEGA_ANDROID_STORE="$RUNNER_TEMP/school.jks"
trap 'rm -f "$OMEGA_ANDROID_STORE"' EXIT
printf %s "$KEYSTORE" | base64 -d > "$OMEGA_ANDROID_STORE"
unset KEYSTORE
expected=$(keytool -exportcert -keystore "$OMEGA_ANDROID_STORE" -storepass:env STORE_PASSWORD -alias "$KEY_ALIAS" | sha256sum | cut -d' ' -f1)
flutter build apk --release
apk=build/app/outputs/flutter-apk/app-release.apk
signer=$(find "$ANDROID_HOME/build-tools" -name apksigner | sort -V | tail -1)
"$signer" verify --print-certs "$apk" > "$RUNNER_TEMP/cert-report"
grep -Fx "Signer #1 certificate SHA-256 digest: $expected" "$RUNNER_TEMP/cert-report"
if grep -qi 'CN=Android Debug' "$RUNNER_TEMP/cert-report"; then exit 1; fi
