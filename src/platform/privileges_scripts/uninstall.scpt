on run {user}
  set agent_label to "__AIRAR_FULL_NAME___server"
  set agent_plist to "/Library/LaunchAgents/__AIRAR_FULL_NAME___server.plist"
  set daemon_plist to "/Library/LaunchDaemons/__AIRAR_FULL_NAME___service.plist"

  set resolve_uid to "uid=$(id -u " & quoted form of user & " 2>/dev/null || true);"
  set stop_agent to "if [ -n \"$uid\" ]; then launchctl bootout gui/$uid/" & agent_label & " 2>/dev/null || launchctl bootout user/$uid/" & agent_label & " 2>/dev/null || true; fi; launchctl unload -w -S LoginWindow " & quoted form of agent_plist & " 2>/dev/null || true; launchctl bootout user/0/" & agent_label & " 2>/dev/null || true; launchctl bootout system/" & agent_label & " 2>/dev/null || true;"
  set stop_daemon to "launchctl bootout system/__AIRAR_FULL_NAME___service 2>/dev/null || launchctl unload -w " & quoted form of daemon_plist & " 2>/dev/null || true;"
  set remove_plists to "/bin/rm -f " & quoted form of daemon_plist & " " & quoted form of agent_plist & ";"

  set sh to resolve_uid & stop_agent & stop_daemon & remove_plists
  do shell script sh with prompt "__AIRAR_APP_NAME__ wants to unload its background service" with administrator privileges
end run
