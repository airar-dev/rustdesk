on run {daemon_file, agent_file, user}

  set prefs_dir to "/Users/" & user & "/Library/Preferences/__AIRAR_CONFIG_DIR__/"
  set prefs_toml to quoted form of (prefs_dir & "__AIRAR_CONFIG_NAME__.toml")
  set prefs2_toml to quoted form of (prefs_dir & "__AIRAR_CONFIG_NAME__2.toml")

  set sh1 to "echo " & quoted form of daemon_file & " > /Library/LaunchDaemons/__AIRAR_FULL_NAME___service.plist && chown root:wheel /Library/LaunchDaemons/__AIRAR_FULL_NAME___service.plist && chmod 0644 /Library/LaunchDaemons/__AIRAR_FULL_NAME___service.plist;"

  set sh2 to "echo " & quoted form of agent_file & " > /Library/LaunchAgents/__AIRAR_FULL_NAME___server.plist && chown root:wheel /Library/LaunchAgents/__AIRAR_FULL_NAME___server.plist && chmod 0644 /Library/LaunchAgents/__AIRAR_FULL_NAME___server.plist;"

  set sh3 to "mkdir -p /var/root/Library/Preferences/__AIRAR_CONFIG_DIR__/; test ! -f " & prefs_toml & " || cp -f " & prefs_toml & " /var/root/Library/Preferences/__AIRAR_CONFIG_DIR__/;"

  set sh4 to "test ! -f " & prefs2_toml & " || cp -f " & prefs2_toml & " /var/root/Library/Preferences/__AIRAR_CONFIG_DIR__/;"

  set sh5 to "launchctl bootout system/__AIRAR_FULL_NAME___service 2>/dev/null || launchctl unload -w /Library/LaunchDaemons/__AIRAR_FULL_NAME___service.plist 2>/dev/null || true; launchctl bootstrap system /Library/LaunchDaemons/__AIRAR_FULL_NAME___service.plist 2>/dev/null || launchctl load -w /Library/LaunchDaemons/__AIRAR_FULL_NAME___service.plist; launchctl kickstart -k system/__AIRAR_FULL_NAME___service;"

  set sh to sh1 & sh2 & sh3 & sh4 & sh5

  do shell script sh with prompt "__AIRAR_APP_NAME__ wants to install daemon and agent" with administrator privileges
end run
