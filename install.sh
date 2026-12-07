#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ "$(uname -s)" != Darwin ]]; then
  echo 'Cần macOS để cài bộ gõ.' >&2
  exit 1
fi

app='build/Tkey IMK.app'
destination="$HOME/Library/Input Methods/Tkey IMK.app"
submission_dir=
stage_dir=
cleanup() {
  if [[ -n "$submission_dir" ]]; then rm -rf -- "$submission_dir"; fi
  if [[ -n "$stage_dir" ]]; then rm -rf -- "$stage_dir"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
if [[ "${1:-}" != --check ]]; then
  if [[ -n "${GTV_NOTARY_PROFILE:-}" && -z "${GTV_DEVELOPER_ID:-}" ]]; then
    echo 'Đặt GTV_DEVELOPER_ID để ký Developer ID trước khi gửi notarization.' >&2
    exit 1
  fi
  bash build.sh
  if [[ -n "${GTV_NOTARY_PROFILE:-}" ]]; then
    submission_dir="$(mktemp -d)"
    archive="$submission_dir/Tkey-IMK.zip"
    /usr/bin/ditto -c -k --keepParent "$app" "$archive"
    /usr/bin/xcrun notarytool submit "$archive" --keychain-profile "$GTV_NOTARY_PROFILE" --wait
    /usr/bin/xcrun stapler staple "$app"
    /usr/bin/xcrun stapler validate "$app"
  fi
  install_dir="$(dirname "$destination")"
  mkdir -p "$install_dir"
  stage_dir="$(mktemp -d "$install_dir/.tkey-install.XXXXXXXX")"
  staged="$stage_dir/Tkey IMK.app"
  /usr/bin/ditto "$app" "$staged"
  /usr/bin/codesign --verify --strict "$staged"
  /usr/bin/xcrun swift scripts/install-bundle.swift "$staged" "$destination"
fi

/usr/bin/codesign --verify --strict "$destination"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$destination/Contents/Info.plist")
printf 'Phiên bản .app đã cài: %s\n' "$version"
/usr/bin/codesign -dv "$destination" 2>&1 | /usr/bin/grep -E '^(Signature|Authority|TeamIdentifier)='
/usr/bin/xcrun swift scripts/register.swift "$destination"
