#!/usr/bin/env bash
set -euo pipefail

work="$(mktemp -d "${RUNNER_TEMP:?Use a macOS Actions runner}/myhzcu-ios.XXXXXX")"
keychain="$work/release.keychain-db"
installed_profile=
cleanup() {
  security delete-keychain "$keychain" 2>/dev/null || true
  if [[ -n "$installed_profile" ]]; then rm -f "$installed_profile"; fi
  rm -rf "$work"
}
trap cleanup EXIT

printf '%s' "$IOS_CERTIFICATE_BASE64" | base64 -D > "$work/certificate.p12"
printf '%s' "$IOS_PROVISIONING_PROFILE_BASE64" | base64 -D > "$work/release.mobileprovision"
security cms -D -i "$work/release.mobileprovision" > "$work/profile.plist"
python3 - "$work" <<'PY'
from datetime import datetime
from pathlib import Path
import plistlib
import sys

work = Path(sys.argv[1])
profile = plistlib.loads((work / "profile.plist").read_bytes())
team = profile["TeamIdentifier"][0]
bundle = "app.myhzcu.myHzcu"
entitlements = profile["Entitlements"]
if (
    entitlements["application-identifier"] != f"{team}.{bundle}"
    or entitlements.get("get-task-allow")
    or not profile.get("ProvisionedDevices")
    or profile["ExpirationDate"] <= datetime.utcnow()
):
    raise SystemExit("Use a valid Ad Hoc distribution profile for app.myhzcu.myHzcu.")

with (work / "ExportOptions.plist").open("wb") as options:
    plistlib.dump(
        {
            "method": "release-testing",
            "destination": "export",
            "signingStyle": "manual",
            "teamID": team,
            "signingCertificate": "Apple Distribution",
            "provisioningProfiles": {bundle: profile["UUID"]},
        },
        options,
    )
PY

team="$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$work/profile.plist")"
uuid="$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$work/profile.plist")"
password="$(openssl rand -hex 24)"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/certificate.p12" -P "$IOS_CERTIFICATE_PASSWORD" \
  -T /usr/bin/codesign -k "$keychain"
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain"
security list-keychains -d user -s "$keychain"

profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles"
installed_profile="$profiles/$uuid.mobileprovision"
cp "$work/release.mobileprovision" "$installed_profile"

flutter build ios --release --config-only --no-codesign --no-pub
xcodebuild archive -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$work/Runner.xcarchive" \
  "DEVELOPMENT_TEAM=$team" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Apple Distribution' \
  "PROVISIONING_PROFILE_SPECIFIER=$uuid"
xcodebuild -exportArchive -archivePath "$work/Runner.xcarchive" \
  -exportOptionsPlist "$work/ExportOptions.plist" -exportPath "$work/export"

ipa=("$work/export/"*.ipa)
test "${#ipa[@]}" -eq 1
unzip -tq "${ipa[0]}"
ditto -x -k "${ipa[0]}" "$work/verified"
codesign --verify --deep --strict "$work/verified/Payload/Runner.app"
test -s "$work/verified/Payload/Runner.app/embedded.mobileprovision"
mkdir -p build/ios/ipa
mv "${ipa[0]}" build/ios/ipa/myhzcu-ios.ipa
