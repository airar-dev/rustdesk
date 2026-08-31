#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
package_path=""
distribution=0

fail() {
    printf 'AIRAR macOS package validation error: %s\n' "$*" >&2
    exit 1
}

[[ "$(uname -s)" == Darwin ]] || fail 'macOS is required'

while (( $# > 0 )); do
    case "$1" in
        --distribution)
            distribution=1
            shift
            ;;
        -h|--help)
            printf '%s\n' 'Usage: scripts/test_airar_macos_package.sh [--distribution] [PACKAGE]'
            exit 0
            ;;
        -* )
            fail "unknown argument: $1"
            ;;
        *)
            [[ -z "$package_path" ]] || fail 'only one package path may be supplied'
            package_path="$1"
            shift
            ;;
    esac
done

(( distribution == 0 )) || [[ -n "$package_path" ]] || fail '--distribution requires a package path'

[[ "$(/usr/bin/sed -n 's/^PRODUCT_NAME = //p' "${repo_root}/flutter/macos/Runner/Configs/AppInfo.xcconfig")" == 'AIRAR Remote' ]] || fail 'Xcode product name is inconsistent'
/usr/bin/grep -Fqx '/id_ed25519' "${repo_root}/.gitignore" || fail 'server private key must remain ignored'
public_key_file="${repo_root}/config/airar_ed25519_public_key"
! git -C "${repo_root}" check-ignore -q -- 'config/airar_ed25519_public_key' || fail 'tracked server public key must not be ignored'
[[ -r "$public_key_file" ]] || fail 'tracked server public key is missing'
public_key="$(/usr/bin/tr -d '\r\n' < "$public_key_file")"
[[ "$public_key" =~ ^[A-Za-z0-9+/]{43}=$ ]] || fail 'tracked server public key is not a Base64 Ed25519 public key'
[[ "$(printf '%s' "$public_key" | /usr/bin/openssl base64 -d -A | /usr/bin/wc -c | /usr/bin/tr -d '[:space:]')" == 32 ]] || fail 'tracked server public key must decode to 32 bytes'
/usr/bin/grep -Fq 'config/airar_ed25519_public_key' "${repo_root}/scripts/xcode_build_airar_macos.sh" || fail 'Xcode build must default to tracked public key'
/usr/bin/grep -Fq 'config/airar_ed25519_public_key' "${repo_root}/scripts/build_airar_macos_admin.sh" || fail 'CLI build must default to tracked public key'
/usr/bin/grep -Fq 'return "com.airar.remote.admin".to_owned();' "${repo_root}/src/common.rs" || fail 'stable launchd full name is missing'
/usr/bin/grep -Fq '"AIRAR Remote Admin".to_owned()' "${repo_root}/libs/hbb_common/src/config.rs" || fail 'legacy managed config location is not preserved'
! /usr/bin/grep -Eq 'com\.carriez\.\{\}|format!\("com\.carriez\.' "${repo_root}/src/platform/macos.rs" || fail 'display-name-derived launchd path remains in macos.rs'
! /usr/bin/grep -Fq 'osascript' "${repo_root}/packaging/macos/scripts/postinstall" || fail 'root postinstall must not invoke osascript'
/bin/sh -n "${repo_root}/packaging/macos/scripts/postinstall"
/bin/bash -n "${repo_root}/scripts/check_airar_macos_distribution.sh"
/bin/bash -n "${repo_root}/scripts/distribute_airar_macos.sh"
/bin/bash -n "${repo_root}/scripts/package_airar_macos.sh"
/bin/bash -n "${repo_root}/scripts/test_airar_macos_package.sh"
/bin/bash -n "${repo_root}/scripts/xcode_build_airar_macos.sh"

for plist in daemon agent; do
    rendered="$(mktemp "${TMPDIR:-/tmp}/airar-${plist}.XXXXXX")"
    /usr/bin/sed \
        -e 's|__AIRAR_APP_NAME__|AIRAR Remote|g' \
        -e 's|__AIRAR_FULL_NAME__|com.airar.remote.admin|g' \
        -e 's|__AIRAR_BUNDLE_ID__|com.airar.remote.admin|g' \
        "${repo_root}/src/platform/privileges_scripts/${plist}.plist" > "$rendered"
    /usr/bin/plutil -lint "$rendered" >/dev/null
    ! /usr/bin/grep -Fq '__AIRAR_' "$rendered" || fail "unresolved token in ${plist}.plist"
    if [[ "$plist" == daemon ]]; then
        rendered_daemon_program="$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "$rendered")"
        [[ "$rendered_daemon_program" == '/Applications/AIRAR Remote.app/Contents/MacOS/service' ]] || fail 'daemon template must execute the embedded service directly'
        ! /usr/bin/grep -Eq '<string>(/bin/)?(ba|z|k)?sh</string>|<string>-c</string>' "$rendered" || fail 'daemon template must not invoke a command shell'
    fi
    /bin/rm -f "$rendered"
done

if [[ -n "$package_path" ]]; then
    [[ -f "$package_path" ]] || fail "package does not exist: ${package_path}"
    expanded="$(mktemp -d "${TMPDIR:-/tmp}/airar-pkg-test.XXXXXX")"
    cleanup() {
        rm -rf "$expanded"
    }
    trap cleanup EXIT INT TERM
    /usr/sbin/pkgutil --expand-full "$package_path" "$expanded/package"
    payload="${expanded}/package/Payload"
    if /usr/bin/find "$payload" -name '._*' -print -quit | /usr/bin/grep -q .; then
        fail 'AppleDouble metadata files found in package payload'
    fi
    [[ -x "${payload}/Applications/AIRAR Remote.app/Contents/MacOS/AIRAR Remote" ]] || fail 'main executable missing from package payload'
    [[ -x "${payload}/Applications/AIRAR Remote.app/Contents/MacOS/service" ]] || fail 'service missing from package payload'
    [[ -f "${payload}/Library/LaunchDaemons/com.airar.remote.admin_service.plist" ]] || fail 'canonical daemon plist missing'
    [[ -f "${payload}/Library/LaunchAgents/com.airar.remote.admin_server.plist" ]] || fail 'canonical agent plist missing'
    [[ -x "${expanded}/package/Scripts/postinstall" ]] || fail 'postinstall is missing or not executable'
    /usr/bin/codesign --verify --strict "${payload}/Applications/AIRAR Remote.app/Contents/MacOS/service"
    /usr/bin/codesign --verify --deep --strict "${payload}/Applications/AIRAR Remote.app"
    if (( distribution )); then
        app_signature="$(/usr/bin/codesign -d --verbose=4 "${payload}/Applications/AIRAR Remote.app" 2>&1)"
        [[ "$app_signature" == *$'\nAuthority=Developer ID Application:'* ]] || fail 'distribution app is not signed with Developer ID Application'
        [[ "$app_signature" =~ flags=0x[0-9a-fA-F]+\(runtime\) ]] || fail 'distribution app lacks hardened runtime'
        app_authority="$(/usr/bin/sed -n 's/^Authority=//p' <<< "$app_signature" | /usr/bin/head -n 1)"
        app_team="$(/usr/bin/sed -n 's/^TeamIdentifier=//p' <<< "$app_signature" | /usr/bin/head -n 1)"
        app_timestamp="$(/usr/bin/sed -n 's/^Timestamp=//p' <<< "$app_signature" | /usr/bin/head -n 1)"
        [[ -n "$app_timestamp" && "$app_timestamp" != none ]] || fail 'distribution app lacks a secure timestamp'
        while IFS= read -r -d '' code_path; do
            if [[ "$(/usr/bin/file -b "$code_path")" == *Mach-O* ]]; then
                code_signature="$(/usr/bin/codesign -d --verbose=4 "$code_path" 2>&1)"
                code_authority="$(/usr/bin/sed -n 's/^Authority=//p' <<< "$code_signature" | /usr/bin/head -n 1)"
                code_team="$(/usr/bin/sed -n 's/^TeamIdentifier=//p' <<< "$code_signature" | /usr/bin/head -n 1)"
                code_timestamp="$(/usr/bin/sed -n 's/^Timestamp=//p' <<< "$code_signature" | /usr/bin/head -n 1)"
                [[ "$code_authority" == "$app_authority" ]] || fail "distribution nested code has a different signing identity: ${code_path}"
                [[ "$code_team" == "$app_team" ]] || fail "distribution nested code has a different team: ${code_path}"
                [[ "$code_signature" =~ flags=0x[0-9a-fA-F]+\(runtime\) ]] || fail "distribution nested code lacks hardened runtime: ${code_path}"
                [[ -n "$code_timestamp" && "$code_timestamp" != none ]] || fail "distribution nested code lacks a secure timestamp: ${code_path}"
            fi
        done < <(/usr/bin/find "${payload}/Applications/AIRAR Remote.app/Contents" -type f -print0)
        package_signature="$(/usr/sbin/pkgutil --check-signature "$package_path" 2>&1)" || fail 'distribution package signature is invalid'
        [[ "$package_signature" == *'Developer ID Installer:'* ]] || fail 'distribution package is not signed with Developer ID Installer'
        /usr/bin/xcrun stapler validate "$package_path"
        /usr/sbin/spctl --assess --verbose=4 --type install "$package_path"
    fi
    daemon_label="$(/usr/libexec/PlistBuddy -c 'Print :Label' "${payload}/Library/LaunchDaemons/com.airar.remote.admin_service.plist")"
    agent_label="$(/usr/libexec/PlistBuddy -c 'Print :Label' "${payload}/Library/LaunchAgents/com.airar.remote.admin_server.plist")"
    daemon_program="$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "${payload}/Library/LaunchDaemons/com.airar.remote.admin_service.plist")"
    daemon_argument_count="$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments' "${payload}/Library/LaunchDaemons/com.airar.remote.admin_service.plist" | /usr/bin/grep -c '^    ' || true)"
    [[ "$daemon_label" == 'com.airar.remote.admin_service' ]] || fail 'daemon label is inconsistent'
    [[ "$agent_label" == 'com.airar.remote.admin_server' ]] || fail 'agent label is inconsistent'
    [[ "$daemon_program" == '/Applications/AIRAR Remote.app/Contents/MacOS/service' ]] || fail 'daemon must execute the embedded service directly'
    [[ "$daemon_argument_count" == 1 ]] || fail 'daemon ProgramArguments must contain only the direct service path'
    ! /usr/bin/grep -Eq '<string>(/bin/)?(ba|z|k)?sh</string>|<string>-c</string>' \
        "${payload}/Library/LaunchDaemons/com.airar.remote.admin_service.plist" || fail 'daemon must not invoke a command shell'
fi

printf '%s\n' 'AIRAR macOS package validation passed.'
