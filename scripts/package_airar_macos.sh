#!/usr/bin/env bash

set -euo pipefail
set +x

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app_name="AIRAR Remote"
bundle_id="com.airar.remote.admin"
full_name="com.airar.remote.admin"
app_path="${AIRAR_APP_PATH:-}"
output_dir="${AIRAR_PKG_OUTPUT_DIR:-${repo_root}/artifacts/macos}"
installer_identity="${AIRAR_INSTALLER_IDENTITY:-}"
build_app=0

fail() {
    printf 'AIRAR macOS package error: %s\n' "$*" >&2
    exit 1
}

usage() {
    printf '%s\n' \
        'Usage: scripts/package_airar_macos.sh [--build] [--app APP] [--output-dir DIR] [--installer-identity NAME]' \
        '' \
        '  --build                    Build Release from Runner.xcworkspace first.' \
        '  --app APP                  Use an existing signed AIRAR Remote.app.' \
        '  --output-dir DIR           Write the pkg to DIR.' \
        '  --installer-identity NAME  Sign pkg with a Developer ID Installer identity.'
}

while (( $# > 0 )); do
    case "$1" in
        --build)
            build_app=1
            shift
            ;;
        --app)
            (( $# >= 2 )) || fail '--app requires a path'
            app_path="$2"
            shift 2
            ;;
        --output-dir)
            (( $# >= 2 )) || fail '--output-dir requires a path'
            output_dir="$2"
            shift 2
            ;;
        --installer-identity)
            (( $# >= 2 )) || fail '--installer-identity requires an identity'
            installer_identity="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            fail "unknown argument: $1"
            ;;
    esac
done

[[ "$(uname -s)" == Darwin ]] || fail 'macOS is required'
for command_name in codesign ditto file pkgbuild plutil xcodebuild; do
    command -v "$command_name" >/dev/null 2>&1 || fail "required command is missing: ${command_name}"
done

derived_data="${repo_root}/flutter/build/airar-package-derived"
if (( build_app )); then
    "${repo_root}/scripts/prepare_airar_flutter_macos.sh"
    xcodebuild \
        -workspace "${repo_root}/flutter/macos/Runner.xcworkspace" \
        -scheme Runner \
        -configuration Release \
        -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath "$derived_data" \
        build
    app_path="${derived_data}/Build/Products/Release/${app_name}.app"
fi

if [[ -z "$app_path" ]]; then
    conventional_app="${repo_root}/flutter/build/macos/Build/Products/Release/${app_name}.app"
    if [[ -d "$conventional_app" ]]; then
        app_path="$conventional_app"
    else
        fail 'no Release app found; pass --build or --app "/path/to/AIRAR Remote.app"'
    fi
fi

[[ -d "$app_path" ]] || fail "app does not exist: ${app_path}"
app_path="$(cd "$(dirname "$app_path")" && pwd)/$(basename "$app_path")"
main_executable="${app_path}/Contents/MacOS/${app_name}"
service_executable="${app_path}/Contents/MacOS/service"
info_plist="${app_path}/Contents/Info.plist"
[[ -x "$main_executable" ]] || fail "main executable is missing: ${main_executable}"
[[ -x "$service_executable" ]] || fail "embedded service is missing: ${service_executable}"
[[ "$(file -b "$main_executable")" == *arm64* ]] || fail 'main executable is not arm64'
[[ "$(file -b "$service_executable")" == *arm64* ]] || fail 'embedded service is not arm64'
[[ "$(plutil -extract CFBundleIdentifier raw -o - "$info_plist")" == "$bundle_id" ]] || fail 'bundle identifier changed unexpectedly'
[[ "$(plutil -extract CFBundleName raw -o - "$info_plist")" == "$app_name" ]] || fail 'bundle name does not match AIRAR Remote'

pubspec_version="$(/usr/bin/sed -n 's/^version:[[:space:]]*\([^[:space:]#]*\).*$/\1/p' "${repo_root}/flutter/pubspec.yaml" | /usr/bin/head -n 1)"
[[ "$pubspec_version" =~ ^([^+]+)\+([0-9]+)$ ]] || fail "invalid Flutter version: ${pubspec_version:-missing}"
expected_version="${BASH_REMATCH[1]}"
expected_build_number="${BASH_REMATCH[2]}"
actual_version="$(plutil -extract CFBundleShortVersionString raw -o - "$info_plist")"
actual_build_number="$(plutil -extract CFBundleVersion raw -o - "$info_plist")"
[[ "$actual_version" == "$expected_version" ]] || fail "app version ${actual_version} does not match pubspec ${expected_version}; refresh Flutter metadata and rebuild"
[[ "$actual_build_number" == "$expected_build_number" ]] || fail "app build number ${actual_build_number} does not match pubspec ${expected_build_number}; refresh Flutter metadata and rebuild"

codesign --verify --strict --verbose=2 "$service_executable"
codesign --verify --deep --strict --verbose=2 "$app_path"

signature_field() {
    local target="$1"
    local field="$2"
    codesign -d --verbose=4 "$target" 2>&1 | /usr/bin/sed -n "s/^${field}=//p" | /usr/bin/head -n 1
}

app_authority="$(signature_field "$app_path" Authority)"
service_authority="$(signature_field "$service_executable" Authority)"
app_team="$(signature_field "$app_path" TeamIdentifier)"
service_team="$(signature_field "$service_executable" TeamIdentifier)"
[[ -n "$app_authority" && "$app_authority" != '-' ]] || fail 'outer app must have a non-ad-hoc signature'
[[ "$service_authority" == "$app_authority" ]] || fail 'embedded service signing authority differs from the outer app'
[[ -n "$app_team" && "$service_team" == "$app_team" ]] || fail 'embedded service TeamIdentifier differs from the outer app'

if [[ "$app_authority" == Developer\ ID\ Application:* ]]; then
    validate_developer_id_code() {
        local target="$1"
        local signature_details
        local authority
        local team
        local timestamp
        signature_details="$(codesign -d --verbose=4 "$target" 2>&1)"
        authority="$(/usr/bin/sed -n 's/^Authority=//p' <<< "$signature_details" | /usr/bin/head -n 1)"
        team="$(/usr/bin/sed -n 's/^TeamIdentifier=//p' <<< "$signature_details" | /usr/bin/head -n 1)"
        timestamp="$(/usr/bin/sed -n 's/^Timestamp=//p' <<< "$signature_details" | /usr/bin/head -n 1)"
        [[ "$authority" == "$app_authority" ]] || fail "nested code is not signed with the app Developer ID identity: ${target}"
        [[ "$team" == "$app_team" ]] || fail "nested code TeamIdentifier differs from the outer app: ${target}"
        [[ "$signature_details" =~ flags=0x[0-9a-fA-F]+\(runtime\) ]] || \
            fail "Developer ID code lacks hardened runtime: ${target}"
        [[ -n "$timestamp" && "$timestamp" != none ]] || fail "Developer ID code lacks a secure timestamp: ${target}"
    }

    while IFS= read -r -d '' target; do
        if [[ "$(file -b "$target")" == *Mach-O* ]]; then
            validate_developer_id_code "$target"
        fi
    done < <(/usr/bin/find "${app_path}/Contents" -type f -print0)
    validate_developer_id_code "$app_path"
elif [[ "$app_authority" != Apple\ Development:* ]]; then
    fail "unsupported local app signature: ${app_authority}"
fi

version="$actual_version"
[[ "$version" =~ ^[0-9A-Za-z][0-9A-Za-z.+-]*$ ]] || fail "unsafe package version: ${version}"

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/airar-pkg.XXXXXX")"
cleanup() {
    rm -rf "$work_dir"
}
trap cleanup EXIT INT TERM

payload="${work_dir}/payload"
package_scripts="${work_dir}/scripts"
mkdir -p "${payload}/Applications" "${payload}/Library/LaunchDaemons" "${payload}/Library/LaunchAgents" "$package_scripts" "$output_dir"
COPYFILE_DISABLE=1 ditto --noqtn "$app_path" "${payload}/Applications/${app_name}.app"

render_plist() {
    local source="$1"
    local destination="$2"
    /usr/bin/sed \
        -e "s|__AIRAR_APP_NAME__|${app_name}|g" \
        -e "s|__AIRAR_FULL_NAME__|${full_name}|g" \
        -e "s|__AIRAR_BUNDLE_ID__|${bundle_id}|g" \
        "$source" > "$destination"
    plutil -lint "$destination" >/dev/null
    chmod 0644 "$destination"
}

render_plist \
    "${repo_root}/src/platform/privileges_scripts/daemon.plist" \
    "${payload}/Library/LaunchDaemons/${full_name}_service.plist"
render_plist \
    "${repo_root}/src/platform/privileges_scripts/agent.plist" \
    "${payload}/Library/LaunchAgents/${full_name}_server.plist"
install -m 0755 "${repo_root}/packaging/macos/scripts/preinstall" "${package_scripts}/preinstall"
install -m 0755 "${repo_root}/packaging/macos/scripts/postinstall" "${package_scripts}/postinstall"

package_name="AIRAR-Remote-${version}-arm64.pkg"
package_path="${output_dir}/${package_name}"
pkgbuild_args=(
    --root "$payload"
    --scripts "$package_scripts"
    --identifier "${bundle_id}.pkg"
    --version "$version"
    --install-location /
    --ownership recommended
)
if [[ -n "$installer_identity" ]]; then
    [[ "$installer_identity" != -* && "$installer_identity" != *$'\n'* && "$installer_identity" != *$'\r'* ]] || fail 'unsafe installer identity'
    pkgbuild_args+=(--sign "$installer_identity")
else
    printf '%s\n' 'AIRAR macOS package warning: no Developer ID Installer identity supplied; creating an unsigned local-test pkg.' >&2
fi
pkgbuild "${pkgbuild_args[@]}" "$package_path"

pkgutil --check-signature "$package_path" || true
printf 'AIRAR macOS package built: %s\n' "$package_path"
