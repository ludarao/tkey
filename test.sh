#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source scripts/engine-sources.sh
tmp_dir="$(mktemp -d)"
trap 'rm -rf -- "$tmp_dir"' EXIT
"${CXX:-c++}" "${unikey_flags[@]}" "${unikey_sources[@]}" \
  Tests/CompositionTests.cpp -o "$tmp_dir/composition-tests"
"$tmp_dir/composition-tests"

if [[ "$(uname -s)" == Darwin ]]; then
  "${CXX:-c++}" -std=c++11 -Wno-deprecated-declarations -fobjc-arc \
    -c Sources/UpdateController.mm -o "$tmp_dir/update-controller.o"
  "${CXX:-c++}" "${unikey_flags[@]}" -Wno-invalid-source-encoding -Wno-deprecated-declarations \
    -fobjc-arc "${unikey_sources[@]}" -framework Cocoa -framework Carbon -framework InputMethodKit \
    -framework Security -larchive \
    Tests/InputMethodTests.mm Sources/InputPreferences.mm "$tmp_dir/update-controller.o" -o "$tmp_dir/input-method-tests"
  "$tmp_dir/input-method-tests"
  "${CXX:-c++}" -std=c++11 -Wno-deprecated-declarations -fobjc-arc \
    -I Sources -framework Cocoa -framework Security -larchive Tests/UpdateTests.mm "$tmp_dir/update-controller.o" -o "$tmp_dir/update-tests"
  "$tmp_dir/update-tests"
  "${CXX:-c++}" "${unikey_flags[@]}" -Wno-invalid-source-encoding -Wno-deprecated-declarations \
    -fobjc-arc "${unikey_sources[@]}" Sources/SettingsWindow.mm Tests/BackgroundInputTests.mm \
    -framework Cocoa -framework ApplicationServices -framework Carbon -framework ServiceManagement \
    -o "$tmp_dir/background-input-tests"
  "$tmp_dir/background-input-tests"
fi
