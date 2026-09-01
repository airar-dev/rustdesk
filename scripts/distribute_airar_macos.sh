#!/usr/bin/env bash

set -euo pipefail
set +x

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
application_identity="${AIRAR_APPLICATION_IDENTITY:-}"
installer_identity="${AIRAR_INSTALLER_IDENTITY:-}"
notary_profile="${AIRAR_NOTARY_PROFILE:-}"
output_dir="${AIRAR_PKG_OUTPUT_DIR:-${repo_root}/artifacts/macos}"

fail() {
    printf 'AIRAR macOS distribution error: %s\n' "$*" >&2
    exit 1
}

usage() {
    printf '%s\n' \
        'Usage: scripts/distribute_airar_macos.sh [options]' \
        '' \
        '  --application-identity NAME  Developer ID Application identity.' \
        '  --installer-identity NAME    Developer ID Installer identity.' \
        '  --notary-profile NAME        notarytool Keychain profile name.' \
        '  --output-dir DIR             Final notarized package directory.' \
        '' \
        'The same values may be supplied with AIRAR_APPLICATION_IDENTITY,' \
        'AIRAR_INSTALLER_IDENTITY, AIRAR_NOTARY_PROFILE, and AIRAR_PKG_OUTPUT_DIR.'
}

while (( $# > 0 )); do
    case "$1" in
        --application-identity)
            (( $# >= 2 )) || fail '--application-identity requires a value'
            application_identity="$2"
            shift 2
            ;;
        --installer-identity)
            (( $# >= 2 )) || fail '--installer-identity requires a value'
            installer_identity="$2"
            shift 2
            ;;
        --notary-profile)
            (( $# >= 2 )) || fail '--notary-profile requires a value'
            notary_profile="$2"
            shift 2
            ;;
        --output-dir)
            (( $# >= 2 )) || fail '--output-dir requires a path'
            output_dir="$2"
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
for command_name in codesign openssl pkgutil plutil security spctl xcodebuild xcrun; do
    command -v "$command_name" >/dev/null 2>&1 || fail "required command is missing: ${command_name}"
done

check_args=(--require-ready)
[[ -z "$application_identity" ]] || check_args+=(--application-identity "$application_identity")
[[ -z "$installer_identity" ]] || check_args+=(--installer-identity "$installer_identity")
[[ -z "$notary_profile" ]] || check_args+=(--notary-profile "$notary_profile")
"${repo_root}/scripts/check_airar_macos_distribution.sh" "${check_args[@]}"

identities="$(security find-identity -v)"
unique_identity() {
    local prefix="$1"
    local configured="$2"
    if [[ -n "$configured" ]]; then
        printf '%s\n' "$configured"
        return
    fi
    /usr/bin/sed -n "s/^[[:space:]]*[0-9][0-9]*) [0-9A-F]* \"\(${prefix}[^\"]*\)\"$/\1/p" <<< "$identities"
}

application_identity="$(unique_identity 'Developer ID Application:' "$application_identity")"
installer_identity="$(unique_identity 'Developer ID Installer:' "$installer_identity")"
[[ -n "$notary_profile" ]] || fail 'AIRAR_NOTARY_PROFILE is required'

certificate_pem="$(security find-certificate -c "$application_identity" -p)"
team_id="$(openssl x509 -noout -subject -nameopt RFC2253 <<< "$certificate_pem" | /usr/bin/sed -n 's/.*OU=\([^,]*\).*/\1/p')"
[[ "$team_id" =~ ^[A-Z0-9]{10}$ ]] || fail 'could not determine the 10-character team ID from the Developer ID Application certificate'
installer_certificate_pem="$(security find-certificate -c "$installer_identity" -p)"
installer_team_id="$(openssl x509 -noout -subject -nameopt RFC2253 <<< "$installer_certificate_pem" | /usr/bin/sed -n 's/.*OU=\([^,]*\).*/\1/p')"
[[ "$installer_team_id" == "$team_id" ]] || fail 'Developer ID Application and Developer ID Installer identities belong to different teams'

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/airar-distribution.XXXXXX")"
publish_temp=""
publish_temp_dir=""
cleanup() {
    [[ -z "$publish_temp" ]] || /bin/rm -f "$publish_temp"
    [[ -z "$publish_temp_dir" ]] || /bin/rm -rf "$publish_temp_dir"
    /bin/rm -rf "$work_dir"
}
trap cleanup EXIT INT TERM

derived_data="${work_dir}/DerivedData"
package_stage="${work_dir}/package"
mkdir -p "$package_stage" "$output_dir"

"${repo_root}/scripts/prepare_airar_flutter_macos.sh"

printf '%s\n' 'Building AIRAR Remote with Developer ID Application signing...'
xcodebuild \
    -workspace "${repo_root}/flutter/macos/Runner.xcworkspace" \
    -scheme Runner \
    -configuration Release \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$derived_data" \
    CODE_SIGNING_ALLOWED=YES \
    CODE_SIGN_STYLE=Manual \
    "CODE_SIGN_IDENTITY=${application_identity}" \
    "DEVELOPMENT_TEAM=${team_id}" \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    "OTHER_CODE_SIGN_FLAGS=--timestamp --options runtime" \
    build

app_path="${derived_data}/Build/Products/Release/AIRAR Remote.app"
[[ -d "$app_path" ]] || fail "distribution app was not produced: ${app_path}"

resign_args=(
    --force
    --options runtime
    --timestamp
    --preserve-metadata=identifier,entitlements
    --sign "$application_identity"
)
while IFS= read -r -d '' target; do
    if [[ "$(file -b "$target")" == *Mach-O* ]]; then
        codesign "${resign_args[@]}" "$target"
    fi
done < <(/usr/bin/find "${app_path}/Contents" -type f -print0)
while IFS= read -r -d '' target; do
    codesign "${resign_args[@]}" "$target"
done < <(/usr/bin/find "${app_path}/Contents" -depth -type d \( \
    -name '*.app' -o -name '*.appex' -o -name '*.bundle' -o \
    -name '*.framework' -o -name '*.plugin' -o -name '*.xpc' \
\) -print0)
codesign "${resign_args[@]}" "$app_path"
codesign --verify --deep --strict --verbose=2 "$app_path"

"${repo_root}/scripts/package_airar_macos.sh" \
    --app "$app_path" \
    --output-dir "$package_stage" \
    --installer-identity "$installer_identity"

version="$(plutil -extract CFBundleShortVersionString raw -o - "${app_path}/Contents/Info.plist")"
staged_package="${package_stage}/AIRAR-Remote-${version}-arm64.pkg"
candidate_package="${work_dir}/AIRAR-Remote-${version}-arm64-distribution.pkg"
final_package="${output_dir}/AIRAR-Remote-${version}-arm64-distribution.pkg"
[[ -f "$staged_package" ]] || fail "signed installer was not produced: ${staged_package}"
/bin/cp "$staged_package" "$candidate_package"

printf '%s\n' 'Submitting the signed AIRAR installer to Apple notarization...'
notary_result="${work_dir}/notary-result.json"
xcrun notarytool submit "$candidate_package" \
    --keychain-profile "$notary_profile" \
    --wait \
    --output-format json > "$notary_result"
/bin/cat "$notary_result"
notary_status="$(plutil -extract status raw -o - "$notary_result" 2>/dev/null || true)"
[[ "$notary_status" == Accepted ]] || fail "Apple notarization did not return Accepted (status: ${notary_status:-unknown})"
submission_id="$(plutil -extract id raw -o - "$notary_result" 2>/dev/null || true)"
[[ -n "$submission_id" ]] || fail 'Apple notarization result did not contain a submission ID'
notary_log="${work_dir}/notary-log.json"
xcrun notarytool log "$submission_id" "$notary_log" --keychain-profile "$notary_profile"
/bin/cat "$notary_log"

xcrun stapler staple "$candidate_package"
xcrun stapler validate "$candidate_package"
pkgutil --check-signature "$candidate_package"
spctl --assess --verbose=4 --type install "$candidate_package"
"${repo_root}/scripts/test_airar_macos_package.sh" --distribution "$candidate_package"

publish_temp_dir="$(mktemp -d "${output_dir}/.airar-publish.XXXXXX")"
publish_temp="${publish_temp_dir}/AIRAR-Remote-${version}-arm64-distribution.pkg"
/bin/cp "$candidate_package" "$publish_temp"
xcrun stapler validate "$publish_temp"
pkgutil --check-signature "$publish_temp"
spctl --assess --verbose=4 --type install "$publish_temp"
/bin/mv -f "$publish_temp" "$final_package"
publish_temp=""
/bin/rmdir "$publish_temp_dir"
publish_temp_dir=""

printf 'AIRAR notarized distribution package ready: %s\n' "$final_package"
