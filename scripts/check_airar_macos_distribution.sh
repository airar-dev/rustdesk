#!/usr/bin/env bash

set -euo pipefail
set +x

application_identity="${AIRAR_APPLICATION_IDENTITY:-}"
installer_identity="${AIRAR_INSTALLER_IDENTITY:-}"
notary_profile="${AIRAR_NOTARY_PROFILE:-}"
require_ready=0

usage() {
    printf '%s\n' \
        'Usage: scripts/check_airar_macos_distribution.sh [options]' \
        '' \
        '  --application-identity NAME  Expected Developer ID Application identity.' \
        '  --installer-identity NAME    Expected Developer ID Installer identity.' \
        '  --notary-profile NAME        notarytool Keychain profile name.' \
        '  --require-ready              Exit nonzero unless every prerequisite is ready.' \
        '' \
        'The same values may be supplied with AIRAR_APPLICATION_IDENTITY,' \
        'AIRAR_INSTALLER_IDENTITY, and AIRAR_NOTARY_PROFILE.'
}

fail() {
    printf 'AIRAR distribution prerequisites error: %s\n' "$*" >&2
    exit 1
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
        --require-ready)
            require_ready=1
            shift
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
for command_name in security xcrun; do
    command -v "$command_name" >/dev/null 2>&1 || fail "required command is missing: ${command_name}"
done

identities="$(security find-identity -v 2>&1 || true)"

identity_exists() {
    local expected="$1"
    /usr/bin/awk -v expected="\"${expected}\"" 'index($0, expected) { found = 1 } END { exit !found }' <<< "$identities"
}

matching_identities() {
    local prefix="$1"
    /usr/bin/sed -n "s/^[[:space:]]*[0-9][0-9]*) [0-9A-F]* \"\(${prefix}[^\"]*\)\"$/\1/p" <<< "$identities"
}

status=0
printf '%s\n' 'AIRAR macOS external-distribution prerequisites:'

if [[ -n "$application_identity" ]]; then
    if identity_exists "$application_identity" && [[ "$application_identity" == Developer\ ID\ Application:* ]]; then
        printf '  [ready] Application identity: %s\n' "$application_identity"
    else
        printf '  [missing] Application identity: %s\n' "$application_identity"
        status=1
    fi
else
    application_matches="$(matching_identities 'Developer ID Application:')"
    application_count="$(/usr/bin/awk 'NF { count++ } END { print count + 0 }' <<< "$application_matches")"
    if [[ "$application_count" == 1 ]]; then
        application_identity="$application_matches"
        printf '  [ready] Application identity: %s\n' "$application_identity"
    elif [[ "$application_count" == 0 ]]; then
        printf '%s\n' '  [missing] Developer ID Application certificate and private key'
        status=1
    else
        printf '%s\n' '  [action] Multiple Developer ID Application identities found; set AIRAR_APPLICATION_IDENTITY'
        status=1
    fi
fi

if [[ -n "$installer_identity" ]]; then
    if identity_exists "$installer_identity" && [[ "$installer_identity" == Developer\ ID\ Installer:* ]]; then
        printf '  [ready] Installer identity: %s\n' "$installer_identity"
    else
        printf '  [missing] Installer identity: %s\n' "$installer_identity"
        status=1
    fi
else
    installer_matches="$(matching_identities 'Developer ID Installer:')"
    installer_count="$(/usr/bin/awk 'NF { count++ } END { print count + 0 }' <<< "$installer_matches")"
    if [[ "$installer_count" == 1 ]]; then
        installer_identity="$installer_matches"
        printf '  [ready] Installer identity: %s\n' "$installer_identity"
    elif [[ "$installer_count" == 0 ]]; then
        printf '%s\n' '  [missing] Developer ID Installer certificate and private key'
        status=1
    else
        printf '%s\n' '  [action] Multiple Developer ID Installer identities found; set AIRAR_INSTALLER_IDENTITY'
        status=1
    fi
fi

if [[ -z "$notary_profile" ]]; then
    printf '%s\n' '  [missing] AIRAR_NOTARY_PROFILE (notarytool Keychain profile name)'
    status=1
else
    notary_check="$(mktemp "${TMPDIR:-/tmp}/airar-notary-check.XXXXXX")"
    if xcrun notarytool history --keychain-profile "$notary_profile" > /dev/null 2> "$notary_check"; then
        printf '  [ready] Notary Keychain profile: %s\n' "$notary_profile"
    elif /usr/bin/grep -Fq 'No Keychain password item found for profile' "$notary_check"; then
        printf '  [missing] Notary Keychain profile: %s\n' "$notary_profile"
        status=1
    else
        printf '  [unavailable] Could not authenticate Notary Keychain profile: %s\n' "$notary_profile"
        status=1
    fi
    /bin/rm -f "$notary_check"
fi

if (( status == 0 )); then
    printf '%s\n' 'AIRAR distribution prerequisites are ready.'
elif (( require_ready )); then
    fail 'external distribution is not ready; see the missing items above'
else
    printf '%s\n' 'AIRAR distribution prerequisites are not ready.'
fi

exit "$status"
