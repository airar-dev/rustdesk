# AIRAR macOS development in Xcode

Use the Xcode workspace, not `Runner.xcodeproj`:

```bash
AIRAR_XCODE_NO_OPEN=1 ./scripts/setup_xcode_macos_dev.sh YOURTEAMID
open flutter/macos/Runner.xcworkspace
```

The setup command validates the local build prerequisites, runs `flutter pub get` and `pod install`, primes the managed Rust Debug/Release artifacts, and creates `flutter/macos/Runner/Configs/LocalSigning.xcconfig`. That file is ignored by Git. It contains only the Apple team ID and the request to use the `Apple Development` identity; the certificate and private key stay in the Apple Keychain/Xcode account.

In Xcode, select the `Runner` scheme and a `My Mac` destination. `Cmd-B` builds Debug and `Cmd-R` builds, signs, and runs Debug. Select the Release configuration from the scheme's Run settings when testing the optimized build. The `Build AIRAR Rust core` build phase refreshes the managed Rust dylib and `service` binary in the configuration-specific Cargo output before Xcode links and embeds `AIRAR Remote.app`. Xcode then embeds and signs:

- `Contents/Frameworks/liblibrustdesk.dylib`
- `Contents/MacOS/service`

Do not use a post-build `codesign --deep`; Xcode signs each nested code object through its normal Copy Files phases. Do not open or build the `.xcodeproj` directly because CocoaPods integration lives in the workspace.

The pinned Flutter 3.24.5 toolchain emits an empty `Contents/Frameworks/native_assets.json`. Xcode 26 treats that plain JSON file in `Frameworks` as a nested code object and rejects the final app signature. The workspace removes only the exact empty manifest after Flutter assembly; it fails the build without touching a non-empty or unexpected manifest, so adding a real Flutter native asset requires an explicit signing/layout update.

The existing command-line release workflow remains available:

```bash
./scripts/build_airar_macos_admin.sh
```

It is independent from the Xcode workflow and continues to use the same managed AIRAR server/public-key validation.

## Build the service installer package

The installer uses the stable bundle and launchd identity `com.airar.remote.admin`, so changing the visible product name from `AIRAR Remote Admin` to `AIRAR Remote` does not intentionally reset macOS privacy permissions. Managed configuration files also remain under `~/Library/Preferences/com.carriez.AIRAR-Remote-Admin` with the existing `AIRAR Remote Admin*.toml` names.

To build Release in Xcode, choose **Product → Scheme → Edit Scheme**, set the Run or Archive build configuration to Release, and build. Find the result by right-clicking the product and choosing **Show in Finder**, then package that exact signed app:

```bash
./scripts/package_airar_macos.sh \
  --app "/absolute/path/to/Build/Products/Release/AIRAR Remote.app"
```

Alternatively, build Release from the workspace and package it in one repeatable command:

```bash
./scripts/package_airar_macos.sh --build
```

The default output is:

```text
artifacts/macos/AIRAR-Remote-<version>-arm64.pkg
```

The script requires the outer app and its embedded `Contents/MacOS/service` to have the same non-ad-hoc Apple Development or Developer ID Application signature. Local Apple Development builds can produce an unsigned installer package for testing. If a Developer ID Installer certificate is installed, sign the installer with:

```bash
AIRAR_INSTALLER_IDENTITY="Developer ID Installer: Company (TEAMID)" \
  ./scripts/package_airar_macos.sh --build
```

Validate the source templates and the final payload with:

```bash
./scripts/test_airar_macos_package.sh \
  "artifacts/macos/AIRAR-Remote-<version>-arm64.pkg"
```

Install a local-test package with an administrator account:

```bash
sudo installer -pkg "artifacts/macos/AIRAR-Remote-<version>-arm64.pkg" -target /
```

Installation places the app at `/Applications/AIRAR Remote.app`, installs root-owned mode `0644` launchd definitions at `/Library/LaunchDaemons/com.airar.remote.admin_service.plist` and `/Library/LaunchAgents/com.airar.remote.admin_server.plist`, starts the system daemon, and activates the agent for the current Aqua console user when available. The LaunchAgent is also eligible at the login window and future user logins. The root postinstall does not use `osascript`.

The installer preserves an existing `/Applications/AIRAR Remote Admin.app` as `/Applications/AIRAR Remote Admin.app.airar-legacy-backup` after the new daemon is registered. Verify the background jobs with the app window closed:

```bash
sudo launchctl print system/com.airar.remote.admin_service
uid="$(id -u)"
launchctl print "gui/${uid}/com.airar.remote.admin_server"
pgrep -alf '/Applications/AIRAR Remote.app/Contents/MacOS/(service|AIRAR Remote)'
```

These checks prove local launchd readiness only; a real remote-control test still requires connecting from another device. To uninstall the app and jobs while preserving user configuration and the legacy backup:

```bash
sudo ./scripts/uninstall_airar_macos.sh
```

For customer distribution, use Developer ID Application signing with hardened runtime and secure timestamps on every nested code object, sign the package with Developer ID Installer, submit the final package to Apple notarization, and staple the accepted ticket. Creating a signed package does not replace notarization. Never commit `LocalSigning.xcconfig`, certificates, private keys, provisioning profiles, or build products.
