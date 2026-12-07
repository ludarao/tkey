#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source scripts/engine-sources.sh
tmp_dir="$(mktemp -d)"
trap 'rm -f "$tmp_dir/composition-tests" "$tmp_dir/input-method-tests"; rmdir "$tmp_dir"' EXIT
"${CXX:-c++}" "${unikey_flags[@]}" "${unikey_sources[@]}" \
  Tests/CompositionTests.cpp -o "$tmp_dir/composition-tests"
"$tmp_dir/composition-tests"

if [[ "$(uname -s)" == Darwin ]]; then
  "${CXX:-c++}" "${unikey_flags[@]}" -Wno-invalid-source-encoding -Wno-deprecated-declarations \
    -fobjc-arc "${unikey_sources[@]}" -framework Cocoa -framework Carbon -framework InputMethodKit \
    Tests/InputMethodTests.mm -o "$tmp_dir/input-method-tests"
  "$tmp_dir/input-method-tests"
fi
