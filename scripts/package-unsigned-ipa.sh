#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
VERSION="${CHAKA_VERSION:-0.2.0}"
BUILD_NUMBER="${CHAKA_BUILD_NUMBER:-11}"
BUNDLE_ID="${CHAKA_BUNDLE_ID:-xyz.asumi.chaka}"
APP_GROUP="${CHAKA_APP_GROUP:-group.${BUNDLE_ID}}"
DERIVED="$REPO_DIR/build/DerivedData"
DIST_DIR="$REPO_DIR/dist"
IPA_NAME="Chaka-${VERSION}-ios-arm64-unsigned.ipa"

cd "$REPO_DIR"

if [[ ! -d "$REPO_DIR/Frameworks/ChakaCore.xcframework" ]]; then
  echo "Missing Frameworks/ChakaCore.xcframework; run ./scripts/build-core.sh first." >&2
  exit 1
fi

echo "==> Generating Xcode project via XcodeGen..."
xcodegen generate

rm -rf "$DERIVED" "$DIST_DIR"
mkdir -p "$DIST_DIR"

echo "==> Building unsigned Release Chaka.app (iphoneos/arm64)..."
xcodebuild \
  -project "$REPO_DIR/Chaka.xcodeproj" \
  -scheme Chaka \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  CHAKA_BUNDLE_ID="$BUNDLE_ID" \
  CHAKA_APP_GROUP="$APP_GROUP" \
  build

APP_PATH="$DERIVED/Build/Products/Release-iphoneos/Chaka.app"
test -d "$APP_PATH"

echo "==> Validating bundle metadata, architectures, privacy manifests, and single runtime embedding..."
plutil -lint "$APP_PATH/Info.plist"
actual_ver="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Info.plist")"
if [[ "$actual_ver" != "$VERSION" ]]; then
  echo "CFBundleShortVersionString mismatch: expected ${VERSION}, got ${actual_ver}" >&2
  exit 1
fi
encryption_flag="$(/usr/libexec/PlistBuddy -c 'Print :ITSAppUsesNonExemptEncryption' "$APP_PATH/Info.plist" 2>/dev/null || true)"
if [[ "$encryption_flag" != "false" ]]; then
  echo "Expected ITSAppUsesNonExemptEncryption=false in Chaka.app/Info.plist, got '${encryption_flag}'" >&2
  exit 1
fi

APPEX_PATH="$APP_PATH/PlugIns/ChakaTunnel.appex"
RUNTIME_PATH="$APP_PATH/Frameworks/ChakaCoreRuntime.framework"
test -d "$APPEX_PATH"
test -d "$RUNTIME_PATH"
if [[ -e "$APPEX_PATH/Frameworks/ChakaCoreRuntime.framework" ]]; then
  echo "ChakaCoreRuntime.framework must not be duplicated inside ChakaTunnel.appex/Frameworks" >&2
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

echo "==> Packaging ${IPA_NAME}..."
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
mkdir -p "$STAGE_DIR/Payload"
cp -a "$APP_PATH" "$STAGE_DIR/Payload/Chaka.app"
(
  cd "$STAGE_DIR"
  zip -qry "$DIST_DIR/$IPA_NAME" Payload
)

(
  cd "$DIST_DIR"
  shasum -a 256 "$IPA_NAME" > SHA256SUMS.txt
  if grep -q $'\r' SHA256SUMS.txt; then
    echo "SHA256SUMS.txt must use LF line endings" >&2
    exit 1
  fi
  shasum -a 256 -c SHA256SUMS.txt
  ls -lh
)
