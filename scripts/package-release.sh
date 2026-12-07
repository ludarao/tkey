#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

key="${TKEY_RELEASE_KEY:-$HOME/Library/Application Support/Tkey Release Signing/release-p256.pem}"
expected="$(sed -n 's/^#define TKEY_RELEASE_PUBLIC_KEY "\(.*\)"$/\1/p' Sources/UpdateTrust.h)"
public="$(/usr/bin/openssl ec -in "$key" -pubout -outform DER 2>/dev/null |
  /usr/bin/tail -c 65 | /usr/bin/base64)"
if [[ -z "$expected" || "$public" != "$expected" ]]; then
  echo 'Khóa phát hành không khớp khóa công khai nhúng trong Tkey.' >&2
  exit 1
fi

bash build.sh >&2
app='build/Tkey IMK.app'
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
if [[ ! "$version" =~ ^[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}$ ]]; then
  echo 'Phiên bản phải có dạng N.N.N.' >&2
  exit 1
fi
name="Tkey-IMK-$version-macOS.zip"
stage="$(mktemp -d "build/.release.XXXXXXXX")"
trap '/bin/rm -r "$stage"' EXIT
/usr/bin/ditto -c -k --norsrc --noextattr --noqtn --keepParent "$app" "$stage/$name"
digest="$(/usr/bin/shasum -a 256 "$stage/$name")"
printf 'Tkey IMK update v1\nv%s\n%s\nsha256:%s\n' "$version" "$name" "${digest%% *}" |
  /usr/bin/openssl dgst -sha256 -sign "$key" -out "$stage/$name.sig"
/bin/mv "$stage/$name" "$stage/$name.sig" build/
printf '%s\n' "$PWD/build/$name" "$PWD/build/$name.sig"
