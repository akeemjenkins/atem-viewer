#!/bin/bash
# Builds "ATEM Viewer.app" into ./build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/ATEM Viewer.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset

swiftc -O -swift-version 5 -target arm64-apple-macos14.0 main.swift -o "$APP/Contents/MacOS/ATEMViewer"
cp Info.plist "$APP/Contents/Info.plist"

swiftc -swift-version 5 makeicon.swift -o build/makeicon
build/makeicon build/icon1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon1024.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon1024.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# Sign with a real identity if one exists (set SIGN_ID to override), else ad-hoc.
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application|Apple Development/ {print $2; exit}')}"
codesign --force --sign "${SIGN_ID:--}" --identifier local.atemviewer "$APP"
echo "Built $APP (signed: ${SIGN_ID:-ad-hoc})"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/ATEM Viewer.app"
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/ATEM Viewer.app"
fi
