#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

usage() {
  echo "Usage: $0 [--skip-tests | --test-only] [--skip-project-generation]" >&2
  echo "  --skip-tests              Skip XCTest integration tests" >&2
  echo "  --test-only               Stop after the tests, without packaging" >&2
}

SKIP_TESTS=0
TEST_ONLY=0
SKIP_GENERATION=0
for arg in "$@"; do
  case "$arg" in
    --skip-tests) SKIP_TESTS=1 ;;
    --test-only) TEST_ONLY=1 ;;
    --skip-project-generation) SKIP_GENERATION=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; usage; exit 2 ;;
  esac
done

# Xcode registers the Apps it builds, which would show up next to the one in /Applications.
trap 'make -s unregister-apps' EXIT

if [[ "$SKIP_GENERATION" -eq 0 ]]; then
  echo "[1/4] Generating Xcode project via XcodeGen..."
  xcodegen generate
else
  echo "[1/4] Reusing existing Xcode project..."
fi

if [[ "$SKIP_TESTS" -eq 0 ]]; then
  echo "[2/4] Running XCTest integration tests..."
  xcodebuild \
    -project AgeGUI.xcodeproj \
    -scheme AgeGUI \
    -configuration Debug \
    -derivedDataPath .build/DerivedData \
    -destination 'platform=macOS' \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGNING_ALLOWED=NO \
    test
else
  echo "[2/4] Skipping XCTest integration tests (--skip-tests)"
fi
if [[ "$TEST_ONLY" -eq 1 ]]; then exit 0; fi

echo "[3/4] Building AgeGUI.app (Universal Release, ad-hoc signed)..."
xcodebuild \
  -project AgeGUI.xcodeproj \
  -scheme AgeGUI \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath .build/DerivedData \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_ALLOWED=YES \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  build

APP_PATH="$ROOT/.build/DerivedData/Build/Products/Release/AgeGUI.app"
EXECUTABLE="$APP_PATH/Contents/MacOS/AgeGUI"

echo "[4/4] Verifying and packaging AgeGUI.app..."
ARCHITECTURES="$(xcrun lipo -archs "$EXECUTABLE")"
case "$ARCHITECTURES" in
  "arm64 x86_64"|"x86_64 arm64") echo "Verified architectures: $ARCHITECTURES" ;;
  *) echo "Expected arm64 and x86_64, found: $ARCHITECTURES" >&2; exit 1 ;;
esac
codesign --verify --deep --strict "$APP_PATH"
# Xcode adds get-task-allow by default. It lets other processes of the same user attach and read
# private keys and plaintext from memory, so it must never ship.
ENTITLEMENTS="$(codesign -d --entitlements - --xml "$APP_PATH" 2>/dev/null)"
if [[ "$ENTITLEMENTS" == *com.apple.security.get-task-allow* ]]; then
  echo "Debug entitlement get-task-allow found in $APP_PATH" >&2; exit 1
fi

# Read the version from the built App, so the file name always matches what is inside.
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Contents/Info.plist")"
ZIP_PATH="$ROOT/dist/AgeGUI-$VERSION-macos-universal.zip"
# Older versions left in dist/ would otherwise be published together with this one.
rm -rf "$ROOT/dist"
mkdir -p "$ROOT/dist"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"
(cd "$ROOT/dist" && shasum -a 256 -- *.zip > SHA256SUMS)
echo "[✓] Packaged: $ZIP_PATH"
