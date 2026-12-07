#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ "$(uname -s)" != Darwin ]]; then
  echo 'Cần macOS và Xcode Command Line Tools để build Tkey.' >&2
  exit 1
fi

source scripts/engine-sources.sh
app='build/Tkey.app'
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp BackgroundInfo.plist "$app/Contents/Info.plist"
cp Vendor/UniKey/COPYING.* Resources/TkeyIcon.icns "$app/Contents/Resources/"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/xcrun --sdk macosx clang++ "${unikey_flags[@]}" -Wno-invalid-source-encoding \
  -Wno-deprecated-declarations -fobjc-arc -O2 \
  -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 \
  "${unikey_sources[@]}" Sources/BackgroundInput.mm Sources/SettingsWindow.mm \
  -framework Cocoa -framework ApplicationServices -framework Carbon -framework ServiceManagement \
  -o "$app/Contents/MacOS/Tkey"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
printf '%s\n' "$PWD/$app"
