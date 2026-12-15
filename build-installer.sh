#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ "$(uname -s)" != Darwin ]]; then
  echo 'Cần macOS và Xcode Command Line Tools để build trình cài.' >&2
  exit 1
fi
if [[ -n "${GTV_NOTARY_PROFILE:-}" && -z "${GTV_DEVELOPER_ID:-}" ]]; then
  echo 'Cần Developer ID Application để gửi Apple notarize.' >&2
  exit 1
fi

bash build.sh
payload='build/Tkey IMK.app'
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$payload/Contents/Info.plist")"
build_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$payload/Contents/Info.plist")"
stage="$(mktemp -d 'build/.installer.XXXXXXXX')"
trap '/bin/rm -r -- "$stage"' EXIT
candidate="$stage/Tkey Installer.app"
installer='build/Tkey Installer.app'
manager="$candidate/Contents/Helpers/Tkey.app"
binary="$candidate/Contents/MacOS/TkeyInstaller"
mkdir -p "$candidate/Contents/MacOS" "$candidate/Contents/Resources"
mkdir -p "$manager/Contents/MacOS" "$manager/Contents/Helpers" "$manager/Contents/Resources"
/usr/bin/ditto "$payload" "$manager/Contents/Helpers/Tkey IMK.app"
cp Resources/TkeyIcon.icns "$candidate/Contents/Resources/"

cat > "$candidate/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>vi</string>
    <key>CFBundleExecutable</key>
    <string>TkeyInstaller</string>
    <key>CFBundleIdentifier</key>
    <string>org.tkey.installer</string>
    <key>CFBundleName</key>
    <string>Tkey</string>
    <key>CFBundleDisplayName</key>
    <string>Tkey</string>
    <key>CFBundleIconFile</key>
    <string>TkeyIcon.icns</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST
/usr/bin/plutil -insert CFBundleShortVersionString -string "$version" "$candidate/Contents/Info.plist"
/usr/bin/plutil -insert CFBundleVersion -string "$build_version" "$candidate/Contents/Info.plist"
/usr/bin/plutil -lint "$candidate/Contents/Info.plist"

for architecture in arm64 x86_64; do
  /usr/bin/xcrun --sdk macosx clang++ -std=c++11 -arch "$architecture" -mmacosx-version-min=13.0 \
    -O2 -fobjc-arc -Wno-deprecated-declarations -c Sources/UpdateController.mm -o "$stage/update-$architecture.o"
  /usr/bin/xcrun --sdk macosx swiftc -O -target "$architecture-apple-macosx13.0" \
    -import-objc-header Sources/UpdateController.h Sources/InstallerCore.swift Sources/InstallerApp.swift \
    "$stage/update-$architecture.o" -lc++ -larchive -framework Security -o "$stage/installer-$architecture"
done
/usr/bin/xcrun lipo -create "$stage/installer-arm64" "$stage/installer-x86_64" -output "$binary"
cp "$binary" "$manager/Contents/MacOS/"
cp "$candidate/Contents/Info.plist" "$manager/Contents/"
cp Resources/TkeyIcon.icns "$manager/Contents/Resources/"
/usr/bin/plutil -replace CFBundleIdentifier -string org.tkey.setup "$candidate/Contents/Info.plist"
/usr/bin/plutil -replace CFBundleDisplayName -string 'Tkey Installer' "$candidate/Contents/Info.plist"

notarize() {
  local item="$1"
  local submission="$2"
  /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$item" "$submission"
  /usr/bin/xcrun notarytool submit "$submission" --keychain-profile "$GTV_NOTARY_PROFILE" --wait
  /usr/bin/xcrun stapler staple "$item"
  /usr/bin/xcrun stapler validate "$item"
}

sign() {
  if [[ -n "${GTV_DEVELOPER_ID:-}" ]]; then
    /usr/bin/codesign --force --options runtime --timestamp --sign "$GTV_DEVELOPER_ID" "$1"
  else
    /usr/bin/codesign --force --sign - "$1"
  fi
}

if [[ -n "${GTV_NOTARY_PROFILE:-}" ]]; then
  notarize "$manager/Contents/Helpers/Tkey IMK.app" "$stage/payload-notary.zip"
fi
sign "$manager"
if [[ -n "${GTV_NOTARY_PROFILE:-}" ]]; then
  notarize "$manager" "$stage/manager-notary.zip"
fi
sign "$candidate"
if [[ -n "${GTV_NOTARY_PROFILE:-}" ]]; then
  notarize "$candidate" "$stage/installer-notary.zip"
fi
/usr/bin/codesign --verify --deep --strict --all-architectures "$candidate"
zip="Tkey-Installer-$version-macOS.zip"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$candidate" "$stage/$zip"
if [[ -d "$installer" ]]; then
  mv "$installer" "$stage/previous.app"
fi
mv "$candidate" "$installer"
mv "$stage/$zip" "build/$zip"
printf '%s\n' "$PWD/$installer" "$PWD/build/$zip"
