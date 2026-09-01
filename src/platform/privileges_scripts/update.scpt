on run {daemon_file, agent_file, user, cur_pid, source_dir}

  set agent_plist to "/Library/LaunchAgents/__AIRAR_FULL_NAME___server.plist"
  set daemon_plist to "/Library/LaunchDaemons/__AIRAR_FULL_NAME___service.plist"
  set app_bundle to "/Applications/__AIRAR_APP_NAME__.app"
  set agent_label to "__AIRAR_FULL_NAME___server"

  set check_source to "test -d " & quoted form of source_dir & " || exit 1;"
  set resolve_uid to "uid=$(id -u " & quoted form of user & " 2>/dev/null || true);"
  set unload_agent to "if [ -n \"$uid\" ]; then launchctl bootout gui/$uid/" & agent_label & " 2>/dev/null || launchctl bootout user/$uid/" & agent_label & " 2>/dev/null || true; fi; launchctl unload -S LoginWindow " & quoted form of agent_plist & " 2>/dev/null || true; launchctl bootout user/0/" & agent_label & " 2>/dev/null || true; launchctl bootout system/" & agent_label & " 2>/dev/null || true;"
  set unload_service to "launchctl unload -w " & daemon_plist & " || true;"
  set kill_others to "pids=$(pgrep -x '__AIRAR_APP_NAME__' | grep -vx " & cur_pid & " || true); if [ -n \"$pids\" ]; then echo \"$pids\" | xargs kill -9 || true; fi;"

  set copy_files to "(rm -rf " & quoted form of app_bundle & " && ditto " & quoted form of source_dir & " " & quoted form of app_bundle & " && chown -R " & quoted form of user & ":staff " & quoted form of app_bundle & " && (xattr -r -d com.apple.quarantine " & quoted form of app_bundle & " || true)) || exit 1;"

  set write_daemon_plist to "echo " & quoted form of daemon_file & " > " & daemon_plist & " && chown root:wheel " & daemon_plist & ";"
  set write_agent_plist to "echo " & quoted form of agent_file & " > " & agent_plist & " && chown root:wheel " & agent_plist & ";"
  set load_service to "launchctl load -w " & daemon_plist & ";"
  set enable_agent to "if [ -n \"$uid\" ]; then launchctl enable gui/$uid/" & agent_label & " 2>/dev/null || true; launchctl enable user/$uid/" & agent_label & " 2>/dev/null || true; fi;"
  set bootstrap_agent to "if [ -n \"$uid\" ]; then launchctl bootstrap gui/$uid " & quoted form of agent_plist & " 2>/dev/null || launchctl bootstrap user/$uid " & quoted form of agent_plist & " 2>/dev/null || launchctl load -w " & quoted form of agent_plist & " || true; else launchctl load -w " & quoted form of agent_plist & " || true; fi;"
  set kickstart_agent to "if [ -n \"$uid\" ]; then launchctl kickstart -k gui/$uid/" & agent_label & " 2>/dev/null || launchctl kickstart -k user/$uid/" & agent_label & " 2>/dev/null || true; fi;"
  set load_agent to enable_agent & bootstrap_agent & kickstart_agent

  set sh to "set -e;" & check_source & resolve_uid & unload_agent & unload_service & kill_others & copy_files & write_daemon_plist & write_agent_plist & load_service & load_agent

  do shell script sh with prompt "__AIRAR_APP_NAME__ wants to update itself" with administrator privileges
end run
