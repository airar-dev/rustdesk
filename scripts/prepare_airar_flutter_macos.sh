#!/usr/bin/env bash

set -euo pipefail
set +x

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
flutter_dir="${repo_root}/flutter"
flutter_bin="${AIRAR_FLUTTER_BIN:-${repo_root}/.build-deps/flutter/bin/flutter}"
generated_config="${flutter_dir}/macos/Flutter/ephemeral/Flutter-Generated.xcconfig"
podfile_lock="${flutter_dir}/macos/Podfile.lock"
pod_manifest="${flutter_dir}/macos/Pods/Manifest.lock"

fail() {
    printf 'AIRAR Flutter preparation error: %s\n' "$*" >&2
    exit 1
}

[[ "$(uname -s)" == Darwin ]] || fail 'macOS is required'
[[ -x "$flutter_bin" ]] || fail "pinned Flutter executable is missing: ${flutter_bin}"
pod_bin="${AIRAR_POD_BIN:-$(command -v pod || true)}"
[[ -x "$pod_bin" ]] || fail 'CocoaPods executable is missing'

version="$([ -r "${flutter_dir}/pubspec.yaml" ] && /usr/bin/sed -n 's/^version:[[:space:]]*\([^[:space:]#]*\).*$/\1/p' "${flutter_dir}/pubspec.yaml" | /usr/bin/head -n 1)"
[[ "$version" =~ ^([^+]+)\+([0-9]+)$ ]] || fail "flutter/pubspec.yaml must contain version: <name>+<number>; found '${version:-missing}'"
expected_name="${BASH_REMATCH[1]}"
expected_number="${BASH_REMATCH[2]}"

/bin/rm -f "$generated_config"
(cd "$flutter_dir" && "$flutter_bin" pub get)

[[ -r "$generated_config" ]] || fail "Flutter did not generate ${generated_config}"
actual_name="$(/usr/bin/sed -n 's/^FLUTTER_BUILD_NAME=//p' "$generated_config" | /usr/bin/head -n 1)"
actual_number="$(/usr/bin/sed -n 's/^FLUTTER_BUILD_NUMBER=//p' "$generated_config" | /usr/bin/head -n 1)"
[[ "$actual_name" == "$expected_name" ]] || fail "generated build name is '${actual_name:-missing}', expected '${expected_name}'"
[[ "$actual_number" == "$expected_number" ]] || fail "generated build number is '${actual_number:-missing}', expected '${expected_number}'"

if ! /usr/bin/cmp -s "$podfile_lock" "$pod_manifest"; then
    (cd "${flutter_dir}/macos" && "$pod_bin" install)
fi

[[ -r "$pod_manifest" ]] && /usr/bin/cmp -s "$podfile_lock" "$pod_manifest" || fail 'CocoaPods sandbox is not synchronized with Podfile.lock'

printf 'AIRAR Flutter macOS metadata ready: %s (%s)\n' "$actual_name" "$actual_number"
