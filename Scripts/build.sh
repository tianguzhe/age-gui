#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

usage() {
  echo "Usage: $0 [--skip-tests] [--skip-project-generation]" >&2
  echo "  --skip-tests              Skip XCTest integration tests" >&2
}

SKIP_TESTS=0
SKIP_GENERATION=0
for arg in "$@"; do
  case "$arg" in
    --skip-tests) SKIP_TESTS=1 ;;
    --skip-project-generation) SKIP_GENERATION=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; usage; exit 2 ;;
  esac
done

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
  build

APP_PATH="$ROOT/.build/DerivedData/Build/Products/Release/AgeGUI.app"
EXECUTABLE="$APP_PATH/Contents/MacOS/AgeGUI"
ZIP_PATH="$ROOT/dist/AgeGUI-macOS-universal.zip"

echo "[4/4] Verifying and packaging AgeGUI.app..."
ARCHITECTURES="$(xcrun lipo -archs "$EXECUTABLE")"
case "$ARCHITECTURES" in
  "arm64 x86_64"|"x86_64 arm64") echo "Verified architectures: $ARCHITECTURES" ;;
  *) echo "Expected arm64 and x86_64, found: $ARCHITECTURES" >&2; exit 1 ;;
esac
codesign --verify --deep --strict "$APP_PATH"

mkdir -p "$ROOT/dist"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"
echo "[✓] Packaged: $ZIP_PATH"
