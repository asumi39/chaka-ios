#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CORE_DIR="$(cd "${CHAKA_CORE_DIR:-$REPO_DIR/../chaka-core}" && pwd)"
OUT_DIR="$REPO_DIR/Frameworks"
OUT_XCF="$OUT_DIR/ChakaCore.xcframework"
VERSION="${CHAKA_VERSION:-0.1.7}"
X_MOBILE_VER="v0.0.0-20250606033058-a2a15c67f36f"

export GOTOOLCHAIN="${GOTOOLCHAIN:-local}"
export PATH="$(go env GOPATH)/bin:$PATH"

MAJOR_MINOR="${VERSION%.*}"
CORE_VER_RE="${MAJOR_MINOR//./\\.}\\.[0-9]+"
grep -qE "CoreVersion[[:space:]]*=[[:space:]]*\"${CORE_VER_RE}\"" "$CORE_DIR/engine/engine.go" || {
  echo "chaka-core CoreVersion is not compatible with ${MAJOR_MINOR}.x" >&2
  exit 1
}
grep -qE "ClientVersion[[:space:]]*=[[:space:]]*\"${CORE_VER_RE}\"" "$CORE_DIR/sub/client.go" || {
  echo "chaka-core ClientVersion is not compatible with ${MAJOR_MINOR}.x" >&2
  exit 1
}

if ! command -v gomobile >/dev/null 2>&1 || ! command -v gobind >/dev/null 2>&1; then
  echo "==> Installing gomobile & gobind (${X_MOBILE_VER})..."
  go install "golang.org/x/mobile/cmd/gomobile@${X_MOBILE_VER}"
  go install "golang.org/x/mobile/cmd/gobind@${X_MOBILE_VER}"
fi

mkdir -p "$OUT_DIR"
rm -rf "$OUT_XCF"

echo "==> Building ChakaCore.xcframework (with_gvisor,with_low_memory, ios + iossimulator, iOS 16.0+)..."
(
  cd "$CORE_DIR"
  gomobile bind -v \
    -target=ios,iossimulator \
    -iosversion=16.0 \
    -tags with_gvisor,with_low_memory \
    -trimpath \
    -ldflags="-s -w" \
    -o "$OUT_XCF" \
    ./mobile
)

echo "==> Verifying ChakaCore.xcframework slices..."
test -f "$OUT_XCF/Info.plist"
ls -la "$OUT_XCF"
header_path="$(find "$OUT_XCF" -name 'Mobile.objc.h' | head -n 1)"
if [[ -z "$header_path" ]]; then
  echo "Missing Mobile.objc.h in $OUT_XCF" >&2
  exit 1
fi
echo "==> Generated Mobile.objc.h:"
cat "$header_path"
