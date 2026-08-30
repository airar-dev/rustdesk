set sh1 to "launchctl bootout system/__AIRAR_FULL_NAME___service 2>/dev/null || launchctl unload -w /Library/LaunchDaemons/__AIRAR_FULL_NAME___service.plist 2>/dev/null || true;"
set sh2 to "/bin/rm -f /Library/LaunchDaemons/__AIRAR_FULL_NAME___service.plist;"
set sh3 to "/bin/rm -f /Library/LaunchAgents/__AIRAR_FULL_NAME___server.plist;"

set sh to sh1 & sh2 & sh3
do shell script sh with prompt "__AIRAR_APP_NAME__ wants to unload its background service" with administrator privileges
