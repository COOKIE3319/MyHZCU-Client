#!/usr/bin/env bash
set -euo pipefail

work="$(mktemp -d "${RUNNER_TEMP:-/tmp}/myhzcu-android.XXXXXX")"
trap 'rm -rf "$work"' EXIT
printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 --decode > "$work/release.keystore"
apk=build/app/outputs/flutter-apk/app-release.apk
apksigner="$ANDROID_HOME/build-tools/36.0.0/apksigner"
"$apksigner" sign --ks "$work/release.keystore" --ks-key-alias "$ANDROID_KEY_ALIAS" \
  --ks-pass env:ANDROID_KEYSTORE_PASSWORD --key-pass env:ANDROID_KEY_PASSWORD \
  --out "$work/app-release.apk" "$apk"
"$apksigner" verify --print-certs "$work/app-release.apk" > "$work/verify.txt"
if grep -Fq 'CN=Android Debug' "$work/verify.txt"; then
  echo "::error::Stable APK requires a distribution key."
  exit 1
fi
mv "$work/app-release.apk" "$apk"
