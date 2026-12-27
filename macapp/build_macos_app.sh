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

echo "== x86_64 =="
swiftc "${COMMON[@]}" -target x86_64-apple-macos14.0 -o build/SagitPortWatch-x86_64 SagitPortWatch.swift

if swiftc "${COMMON[@]}" -target arm64-apple-macos14.0 -o build/SagitPortWatch-arm64 SagitPortWatch.swift 2>build/arm64.log; then
  echo "== universal =="
  lipo -create build/SagitPortWatch-x86_64 build/SagitPortWatch-arm64 -output "$APP/Contents/MacOS/SagitPortWatch"
else
  echo "== arm64 cross build failed; using x86_64 =="
  tail -10 build/arm64.log || true
  cp build/SagitPortWatch-x86_64 "$APP/Contents/MacOS/SagitPortWatch"
fi

cp Info.plist "$APP/Contents/Info.plist"
chmod +x "$APP/Contents/MacOS/SagitPortWatch"
codesign --force --deep --sign - "$APP"
echo "== bundle =="
file "$APP/Contents/MacOS/SagitPortWatch"
ditto -c -k --sequesterRsrc --keepParent "$APP" build/SagitPortWatch.app.zip
ls -lh build/SagitPortWatch.app.zip
