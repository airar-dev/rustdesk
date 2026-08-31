# AIRAR macOS development in Xcode

The managed rendezvous server's Ed25519 **public** key is tracked at
`config/airar_ed25519_public_key`, so a fresh clone can build without copying a
key file manually. It is intentionally public and is embedded in client builds
to verify the server. The corresponding `id_ed25519` private key is never part
of this repository and remains ignored. To use a different server for a local
build, set `AIRAR_PUBLIC_KEY_FILE` to a readable file containing that server's
Base64-encoded public key.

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

## Build a local test service installer package

The installer uses the stable bundle and launchd identity `com.airar.remote.admin`, so changing the visible product name from `AIRAR Remote Admin` to `AIRAR Remote` does not intentionally reset macOS privacy permissions. Managed configuration files also remain under `~/Library/Preferences/com.carriez.AIRAR-Remote-Admin` with the existing `AIRAR Remote Admin*.toml` names.

For a one-button Xcode build, open `Runner.xcworkspace`, select the shared `AIRAR Package` scheme and `My Mac`, then press `Cmd-B`. The scheme builds the `Runner` dependency in Release with the signing team and identity selected in Xcode, packages that exact signed app with its embedded service, and validates the final payload. A validation failure fails the Xcode build. The package is written to:

```text
artifacts/macos/AIRAR-Remote-<version>-arm64.pkg
```

This is a **Local Test Package**, not a customer distribution package. With the normal `Apple Development` Xcode identity it contains a development-signed app and the PKG itself is unsigned. A different Mac can reject it because Apple Development trust is intended for development machines and the installer has neither a Developer ID Installer signature nor an Apple notarization ticket.

The terminal equivalent of the Xcode scheme is:

```bash
xcodebuild \
  -workspace flutter/macos/Runner.xcworkspace \
  -scheme "AIRAR Package" \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  build
```

To package a Release app that was built separately, pass that exact signed app explicitly:

```bash
./scripts/package_airar_macos.sh \
  --app "/absolute/path/to/Build/Products/Release/AIRAR Remote.app"
```

Alternatively, build Release from the workspace and package it in one repeatable command:

```bash
./scripts/package_airar_macos.sh --build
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

## Build a customer distribution package

External distribution requires two certificates, including their private keys, from the Apple Developer account for the same team:

- `Developer ID Application` signs the app, service, frameworks, and other nested executable code.
- `Developer ID Installer` signs the PKG.

Create or request both certificates in Apple Developer **Certificates, Identifiers & Profiles**, then install the certificates and private keys in the login Keychain. An Apple Developer team member without certificate permission must ask the Account Holder or an Admin to create or authorize them. Confirm the machine state without exposing credentials:

```bash
./scripts/check_airar_macos_distribution.sh
```

Store notarization credentials once in the Keychain. This form prompts securely for the app-specific password instead of placing it in the command or repository:

```bash
xcrun notarytool store-credentials "AIRAR_NOTARY_PROFILE" \
  --apple-id "YOUR_APPLE_ID" \
  --team-id "YOUR_TEAM_ID"
```

Then build the real distribution package:

```bash
export AIRAR_NOTARY_PROFILE="AIRAR_NOTARY_PROFILE"
./scripts/distribute_airar_macos.sh
```

If more than one matching identity is installed, also set the exact names reported by `security find-identity -v`:

```bash
export AIRAR_APPLICATION_IDENTITY="Developer ID Application: Company (TEAMID)"
export AIRAR_INSTALLER_IDENTITY="Developer ID Installer: Company (TEAMID)"
```

The distribution command uses a separate temporary DerivedData directory and explicitly requests Developer ID Application signing from Xcode. It never re-signs with `codesign --deep`. It fails before producing a distributable result unless the app and every nested Mach-O have the same Developer ID Application team, hardened runtime, and secure timestamp; the PKG has a Developer ID Installer signature; Apple notarization returns `Accepted`; stapling succeeds and validates; and both `pkgutil --check-signature` and `spctl --type install` accept the final package.

The successful artifact is deliberately named differently from the local package:

```text
artifacts/macos/AIRAR-Remote-<version>-arm64-distribution.pkg
```

Never commit `LocalSigning.xcconfig`, notarization credentials, certificates, private keys, provisioning profiles, or build products.
