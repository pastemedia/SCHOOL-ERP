#!/usr/bin/env bash
set -euo pipefail
umask 077
export OMEGA_ANDROID_STORE="$RUNNER_TEMP/school.jks"
trap 'rm -f "$OMEGA_ANDROID_STORE"' EXIT
printf %s "$KEYSTORE" | base64 -d > "$OMEGA_ANDROID_STORE"
unset KEYSTORE
expected=$(keytool -exportcert -keystore "$OMEGA_ANDROID_STORE" -storepass:env STORE_PASSWORD -alias "$KEY_ALIAS" | sha256sum | cut -d' ' -f1)
# Flutter's release symbol checks need the matching NDK before Gradle starts.
if [[ ! -x "$ANDROID_HOME/ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip" ]]; then
  "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --install 'ndk;28.2.13676358' >/dev/null
fi
echo 'Building Android release'
flutter build apk --release
apk=build/app/outputs/flutter-apk/app-release.apk
signer=$(find "$ANDROID_HOME/build-tools" -name apksigner | sort -V | tail -1)
echo 'Verifying APK signature'
"$signer" verify --print-certs-pem "$apk" > "$RUNNER_TEMP/cert-report"
sed -n '/BEGIN CERTIFICATE/,/END CERTIFICATE/p' "$RUNNER_TEMP/cert-report" > "$RUNNER_TEMP/android-public.pem"
actual=$(openssl x509 -in "$RUNNER_TEMP/android-public.pem" -outform DER | sha256sum | cut -d' ' -f1)
if [[ "$actual" != "$expected" ]]; then
  echo "APK signer mismatch. Expected SHA256 $expected, received $actual" >&2
  exit 1
fi
if openssl x509 -in "$RUNNER_TEMP/android-public.pem" -noout -subject | grep -qi 'Android Debug'; then exit 1; fi
