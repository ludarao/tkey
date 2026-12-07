#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ "$(uname -s)" != Darwin ]]; then
  echo 'Cần macOS để cài bộ gõ.' >&2
  exit 1
fi

app='build/Tkey IMK.app'
destination="$HOME/Library/Input Methods/Tkey IMK.app"
if [[ "${1:-}" != --check ]]; then
  if [[ -n "${GTV_NOTARY_PROFILE:-}" && -z "${GTV_DEVELOPER_ID:-}" ]]; then
    echo 'Đặt GTV_DEVELOPER_ID để ký Developer ID trước khi gửi notarization.' >&2
    exit 1
  fi
  bash build.sh
  if [[ -n "${GTV_NOTARY_PROFILE:-}" ]]; then
    submission_dir="$(mktemp -d)"
    archive="$submission_dir/Tkey-IMK.zip"
    trap 'rm -f "$archive"; rmdir "$submission_dir"' EXIT
    /usr/bin/ditto -c -k --keepParent "$app" "$archive"
    /usr/bin/xcrun notarytool submit "$archive" --keychain-profile "$GTV_NOTARY_PROFILE" --wait
    /usr/bin/xcrun stapler staple "$app"
    /usr/bin/xcrun stapler validate "$app"
  fi
  mkdir -p "$(dirname "$destination")"
  /usr/bin/ditto "$app" "$destination"
fi

/usr/bin/codesign --verify --strict "$destination"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$destination/Contents/Info.plist")
printf 'Phiên bản .app đã cài: %s\n' "$version"
/usr/bin/codesign -dv "$destination" 2>&1 | /usr/bin/grep -E '^(Signature|Authority|TeamIdentifier)='
/usr/bin/xcrun swift scripts/register.swift "$destination"
