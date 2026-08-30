#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
package_path="${1:-}"

fail() {
    printf 'AIRAR macOS package validation error: %s\n' "$*" >&2
    exit 1
}

[[ "$(uname -s)" == Darwin ]] || fail 'macOS is required'

[[ "$(/usr/bin/sed -n 's/^PRODUCT_NAME = //p' "${repo_root}/flutter/macos/Runner/Configs/AppInfo.xcconfig")" == 'AIRAR Remote' ]] || fail 'Xcode product name is inconsistent'
/usr/bin/grep -Fq 'return "com.airar.remote.admin".to_owned();' "${repo_root}/src/common.rs" || fail 'stable launchd full name is missing'
/usr/bin/grep -Fq '"AIRAR Remote Admin".to_owned()' "${repo_root}/libs/hbb_common/src/config.rs" || fail 'legacy managed config location is not preserved'
! /usr/bin/grep -Eq 'com\.carriez\.\{\}|format!\("com\.carriez\.' "${repo_root}/src/platform/macos.rs" || fail 'display-name-derived launchd path remains in macos.rs'
! /usr/bin/grep -Fq 'osascript' "${repo_root}/packaging/macos/scripts/postinstall" || fail 'root postinstall must not invoke osascript'
/bin/sh -n "${repo_root}/packaging/macos/scripts/postinstall"
/bin/bash -n "${repo_root}/scripts/package_airar_macos.sh"
/bin/bash -n "${repo_root}/scripts/test_airar_macos_package.sh"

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
