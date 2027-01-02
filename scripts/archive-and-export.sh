#!/usr/bin/env bash
set -euo pipefail

CLOUD_SIGNING=0
UPLOAD_TESTFLIGHT=0
for arg in "$@"; do
  case "$arg" in
    --cloud-signing) CLOUD_SIGNING=1 ;;
    --upload) UPLOAD_TESTFLIGHT=1 ;;
    *)
      echo "Unknown option: $arg (supported: --cloud-signing, --upload)" >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
VERSION="${CHAKA_VERSION:-0.2.0}"
BUILD_NUMBER="${CHAKA_BUILD_NUMBER:-11}"
BUNDLE_ID="${CHAKA_BUNDLE_ID:-xyz.asumi.chaka}"
APP_GROUP="${CHAKA_APP_GROUP:-group.${BUNDLE_ID}}"
TEAM_ID="${APPLE_TEAM_ID:-}"
API_KEY_PATH="${APPLE_API_KEY_PATH:-}"
API_KEY_ID="${APPLE_API_KEY_ID:-}"
API_ISSUER_ID="${APPLE_API_ISSUER_ID:-}"

BUILD_DIR="$REPO_DIR/build/Signed"
ARCHIVE_PATH="$BUILD_DIR/Chaka.xcarchive"
EXPORT_DIR="$BUILD_DIR/Export"
DIST_DIR="$REPO_DIR/dist"
IPA_NAME="Chaka-${VERSION}-ios-arm64.ipa"
TEMP_XCCONFIG=""
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/chaka-ios-export.XXXXXX")"

cleanup() {
  if [[ -n "$TEMP_XCCONFIG" && -f "$TEMP_XCCONFIG" ]]; then
    rm -f "$TEMP_XCCONFIG"
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

cd "$REPO_DIR"

if [[ ! -d "$REPO_DIR/Frameworks/ChakaCore.xcframework" ]]; then
  echo "Missing Frameworks/ChakaCore.xcframework; run ./scripts/build-core.sh first." >&2
  exit 1
fi

if [[ ! -f "$REPO_DIR/Config/Signing.local.xcconfig" && -n "$TEAM_ID" ]]; then
  TEMP_XCCONFIG="$REPO_DIR/Config/Signing.local.xcconfig"
  cat > "$TEMP_XCCONFIG" <<XCCONFIG
DEVELOPMENT_TEAM = ${TEAM_ID}
CHAKA_BUNDLE_ID = ${BUNDLE_ID}
CHAKA_APP_GROUP = ${APP_GROUP}
CODE_SIGN_STYLE = Automatic
XCCONFIG
fi

if [[ -z "$TEAM_ID" && -f "$REPO_DIR/Config/Signing.local.xcconfig" ]]; then
  TEAM_ID="$(awk -F= '/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=/ { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit }' "$REPO_DIR/Config/Signing.local.xcconfig")"
fi
if [[ -f "$REPO_DIR/Config/Signing.local.xcconfig" && -z "${CHAKA_APP_GROUP:-}" ]]; then
  CFG_GROUP="$(awk -F= '/^[[:space:]]*CHAKA_APP_GROUP[[:space:]]*=/ { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit }' "$REPO_DIR/Config/Signing.local.xcconfig")"
  if [[ -n "$CFG_GROUP" ]]; then
    APP_GROUP="$CFG_GROUP"
  fi
fi

if [[ -z "$TEAM_ID" ]]; then
  echo "Missing APPLE_TEAM_ID (set env var or configure Config/Signing.local.xcconfig)." >&2
  exit 1
fi

AUTH_ARGS=()
if [[ -n "$API_KEY_PATH" && -n "$API_KEY_ID" && -n "$API_ISSUER_ID" ]]; then
  AUTH_ARGS=(
    -authenticationKeyPath "$API_KEY_PATH"
    -authenticationKeyID "$API_KEY_ID"
    -authenticationKeyIssuerID "$API_ISSUER_ID"
  )
elif [[ "$CLOUD_SIGNING" -eq 1 ]]; then
  echo "--cloud-signing requires APPLE_API_KEY_PATH, APPLE_API_KEY_ID, and APPLE_API_ISSUER_ID." >&2
  exit 1
fi

echo "==> Generating Xcode project via XcodeGen..."
xcodegen generate

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR" "$DIST_DIR"

if [[ "$CLOUD_SIGNING" -eq 1 ]]; then
  echo "==> Archiving unsigned Chaka.xcarchive for Cloud-Managed signing..."
  xcodebuild \
    -project "$REPO_DIR/Chaka.xcodeproj" \
    -scheme Chaka \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -archivePath "$ARCHIVE_PATH" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    archive

  # Ad-hoc sign inside-out with resolved entitlements so xcodebuild -exportArchive
  # preserves Network Extensions and App Groups entitlements during Cloud Signing.
  ARCHIVE_APP="$ARCHIVE_PATH/Products/Applications/Chaka.app"
  TMP_APP_ENT="$TMP_DIR/ChakaIOS.entitlements"
  TMP_TUNNEL_ENT="$TMP_DIR/ChakaTunnel.entitlements"
  python3 - "$REPO_DIR/Sources/ChakaIOS/ChakaIOS.entitlements" "$TMP_APP_ENT" "$APP_GROUP" <<'PY'
import sys
src, dst, grp = sys.argv[1], sys.argv[2], sys.argv[3]
data = open(src, "r", encoding="utf-8").read().replace("$(CHAKA_APP_GROUP)", grp)
open(dst, "w", encoding="utf-8").write(data)
PY
  python3 - "$REPO_DIR/Sources/ChakaTunnel/ChakaTunnel.entitlements" "$TMP_TUNNEL_ENT" "$APP_GROUP" <<'PY'
import sys
src, dst, grp = sys.argv[1], sys.argv[2], sys.argv[3]
data = open(src, "r", encoding="utf-8").read().replace("$(CHAKA_APP_GROUP)", grp)
open(dst, "w", encoding="utf-8").write(data)
PY
  plutil -lint "$TMP_APP_ENT" >/dev/null
  plutil -lint "$TMP_TUNNEL_ENT" >/dev/null

  echo "==> Embedding resolved entitlements into archive inside-out..."
  codesign --force --sign - "$ARCHIVE_APP/Frameworks/ChakaCoreRuntime.framework"
  codesign --force --sign - --entitlements "$TMP_TUNNEL_ENT" "$ARCHIVE_APP/PlugIns/ChakaTunnel.appex"
  codesign --force --sign - --entitlements "$TMP_APP_ENT" "$ARCHIVE_APP"
else
  echo "==> Archiving automatically signed Chaka.xcarchive..."
  xcodebuild \
    -project "$REPO_DIR/Chaka.xcodeproj" \
    -scheme Chaka \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -archivePath "$ARCHIVE_PATH" \
    CODE_SIGN_STYLE=Automatic \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    -allowProvisioningUpdates \
    "${AUTH_ARGS[@]}" \
    archive
fi

write_export_options() {
  local dest="$1"
  local out_plist="$2"
  cat > "$out_plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>destination</key>
    <string>${dest}</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>teamID</key>
    <string>${TEAM_ID}</string>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
    <key>uploadSymbols</key>
    <true/>
</dict>
</plist>
PLIST
  plutil -lint "$out_plist" >/dev/null
}

EXPORT_OPTS="$TMP_DIR/ExportOptions-export.plist"
write_export_options "export" "$EXPORT_OPTS"

echo "==> Exporting signed IPA..."
xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_DIR" \
  -exportOptionsPlist "$EXPORT_OPTS" \
  -allowProvisioningUpdates \
  "${AUTH_ARGS[@]}"

EXPORTED_IPA="$(find "$EXPORT_DIR" -maxdepth 1 -name '*.ipa' | head -n 1)"
if [[ -z "$EXPORTED_IPA" || ! -f "$EXPORTED_IPA" ]]; then
  echo "No .ipa produced in $EXPORT_DIR" >&2
  exit 1
fi

echo "==> Verifying signed IPA contents, privacy manifests, and entitlements..."
UNZIP_DIR="$TMP_DIR/verify-ipa"
mkdir -p "$UNZIP_DIR"
unzip -q "$EXPORTED_IPA" -d "$UNZIP_DIR"
APP_PATH="$UNZIP_DIR/Payload/Chaka.app"
APPEX_PATH="$APP_PATH/PlugIns/ChakaTunnel.appex"
RUNTIME_PATH="$APP_PATH/Frameworks/ChakaCoreRuntime.framework"
test -d "$APP_PATH"
test -d "$APPEX_PATH"
test -d "$RUNTIME_PATH"
if [[ -e "$APPEX_PATH/Frameworks/ChakaCoreRuntime.framework" ]]; then
  echo "ChakaCoreRuntime.framework must not be duplicated inside ChakaTunnel.appex/Frameworks" >&2
  exit 1
fi

encryption_flag="$(/usr/libexec/PlistBuddy -c 'Print :ITSAppUsesNonExemptEncryption' "$APP_PATH/Info.plist" 2>/dev/null || true)"
if [[ "$encryption_flag" != "false" ]]; then
  echo "Expected ITSAppUsesNonExemptEncryption=false in exported IPA, got '${encryption_flag}'" >&2
  exit 1
fi
for manifest in \
  "$APP_PATH/PrivacyInfo.xcprivacy" \
  "$APPEX_PATH/PrivacyInfo.xcprivacy" \
  "$RUNTIME_PATH/PrivacyInfo.xcprivacy"; do
  test -f "$manifest" || { echo "Missing PrivacyInfo.xcprivacy: $manifest" >&2; exit 1; }
  plutil -lint "$manifest" >/dev/null
done
for bin in \
  "$APP_PATH/Chaka" \
  "$APPEX_PATH/ChakaTunnel" \
  "$RUNTIME_PATH/ChakaCoreRuntime"; do
  archs="$(lipo -archs "$bin")"
  echo "$bin -> $archs"
  if [[ "$archs" != "arm64" ]]; then
    echo "Expected arm64 architecture for $bin, got $archs" >&2
    exit 1
  fi
done

for signed_bundle in "$APP_PATH" "$APPEX_PATH"; do
  ents="$(codesign -d --entitlements :- "$signed_bundle" 2>/dev/null || true)"
  if [[ "$ents" != *"packet-tunnel-provider"* ]]; then
    echo "Missing packet-tunnel-provider entitlement in $(basename "$signed_bundle")" >&2
    exit 1
  fi
  if [[ "$ents" != *"$APP_GROUP"* ]]; then
    echo "Missing App Group entitlement in $(basename "$signed_bundle")" >&2
    exit 1
  fi
done

cp -f "$EXPORTED_IPA" "$DIST_DIR/$IPA_NAME"
(
  cd "$DIST_DIR"
  shasum -a 256 "$IPA_NAME" > SHA256SUMS-signed.txt
  shasum -a 256 -c SHA256SUMS-signed.txt
  ls -lh "$IPA_NAME" SHA256SUMS-signed.txt
)

if [[ "$UPLOAD_TESTFLIGHT" -eq 1 ]]; then
  UPLOAD_OPTS="$TMP_DIR/ExportOptions-upload.plist"
  write_export_options "upload" "$UPLOAD_OPTS"
  echo "==> Uploading archive to App Store Connect / TestFlight..."
  xcodebuild \
    -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$BUILD_DIR/Upload" \
    -exportOptionsPlist "$UPLOAD_OPTS" \
    -allowProvisioningUpdates \
    "${AUTH_ARGS[@]}"
  echo "==> TestFlight upload complete."
fi
