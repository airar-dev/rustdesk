#!/usr/bin/env bash

set -euo pipefail

if (( EUID != 0 )); then
    printf '%s\n' 'Run with sudo: sudo ./scripts/uninstall_airar_macos.sh' >&2
    exit 1
fi

daemon_label='com.airar.remote.admin_service'
agent_label='com.airar.remote.admin_server'
daemon_plist="/Library/LaunchDaemons/${daemon_label}.plist"
agent_plist="/Library/LaunchAgents/${agent_label}.plist"
console_user="$(/usr/bin/stat -f '%Su' /dev/console 2>/dev/null || true)"
console_uid=''
case "$console_user" in
    ''|root|loginwindow|_mbsetupuser) ;;
    *) console_uid="$(/usr/bin/id -u "$console_user" 2>/dev/null || true)" ;;
esac

/bin/launchctl bootout "system/${daemon_label}" >/dev/null 2>&1 || \
    /bin/launchctl unload -w "$daemon_plist" >/dev/null 2>&1 || true
if [[ -n "$console_uid" ]]; then
    /bin/launchctl bootout "gui/${console_uid}/${agent_label}" >/dev/null 2>&1 || \
        /bin/launchctl bootout "user/${console_uid}/${agent_label}" >/dev/null 2>&1 || true
fi
/bin/launchctl unload -w -S LoginWindow "$agent_plist" >/dev/null 2>&1 || true
/bin/launchctl bootout "user/0/${agent_label}" >/dev/null 2>&1 || true
/bin/launchctl bootout "system/${agent_label}" >/dev/null 2>&1 || true
/bin/rm -f "$daemon_plist" "$agent_plist"
/bin/rm -rf '/Applications/AIRAR Remote.app'

printf '%s\n' 'AIRAR Remote app and launchd jobs removed. User settings and any legacy backup were preserved.'
