#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ "$(uname -s)" != Darwin ]]; then
  echo 'Cần macOS và Xcode Command Line Tools để build bộ gõ.' >&2
  exit 1
fi

source scripts/engine-sources.sh
app='build/Tkey IMK.app'
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp Vendor/UniKey/COPYING.* "$app/Contents/Resources/"
cp Resources/TkeyIcon.icns Resources/TkeyInputIcon.pdf "$app/Contents/Resources/"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/xcrun --sdk macosx clang++ "${unikey_flags[@]}" -Wno-invalid-source-encoding \
  -Wno-deprecated-declarations -fobjc-arc -O2 -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 \
  "${unikey_sources[@]}" Sources/InputMethod.mm Sources/InputPreferences.mm Sources/UpdateController.mm \
  -framework Cocoa -framework Carbon -framework InputMethodKit -framework Security \
  -larchive -o "$app/Contents/MacOS/TkeyIMK"
if [[ -n "${GTV_DEVELOPER_ID:-}" ]]; then
  /usr/bin/codesign --force --options runtime --timestamp --sign "$GTV_DEVELOPER_ID" "$app"
else
  /usr/bin/codesign --force --sign - "$app"
fi
/usr/bin/codesign --verify --strict "$app"
printf '%s\n' "$PWD/$app"
