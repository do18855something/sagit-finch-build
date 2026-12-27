#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

echo "== Xcode =="
xcodebuild -version
swiftc --version

APP="build/SagitPortWatch.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

COMMON=(-parse-as-library -O -swift-version 5 -sdk "$SDK" -framework SwiftUI -framework Foundation)

X86_OK=0
ARM64_OK=0
echo "== x86_64 =="
if swiftc "${COMMON[@]}" -target x86_64-apple-macos14.0 -o build/SagitPortWatch-x86_64 SagitPortWatch.swift; then X86_OK=1; fi
echo "== arm64 =="
if swiftc "${COMMON[@]}" -target arm64-apple-macos14.0 -o build/SagitPortWatch-arm64 SagitPortWatch.swift; then ARM64_OK=1; fi

if [ "$X86_OK" = 1 ] && [ "$ARM64_OK" = 1 ]; then
  echo "== universal =="
  lipo -create build/SagitPortWatch-x86_64 build/SagitPortWatch-arm64 -output "$APP/Contents/MacOS/SagitPortWatch"
elif [ "$X86_OK" = 1 ]; then
  echo "== using x86_64 =="
  cp build/SagitPortWatch-x86_64 "$APP/Contents/MacOS/SagitPortWatch"
elif [ "$ARM64_OK" = 1 ]; then
  echo "== using arm64 =="
  cp build/SagitPortWatch-arm64 "$APP/Contents/MacOS/SagitPortWatch"
else
  echo "no architecture compiled successfully"
  exit 1
fi

cp Info.plist "$APP/Contents/Info.plist"
chmod +x "$APP/Contents/MacOS/SagitPortWatch"
codesign --force --deep --sign - "$APP"
echo "== bundle =="
file "$APP/Contents/MacOS/SagitPortWatch"
ditto -c -k --sequesterRsrc --keepParent "$APP" build/SagitPortWatch.app.zip
ls -lh build/SagitPortWatch.app.zip
