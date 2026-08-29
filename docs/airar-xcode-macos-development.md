# AIRAR macOS development in Xcode

Use the Xcode workspace, not `Runner.xcodeproj`:

```bash
AIRAR_XCODE_NO_OPEN=1 ./scripts/setup_xcode_macos_dev.sh 3F89Q9UTBB
open flutter/macos/Runner.xcworkspace
```

The setup command validates the local build prerequisites, runs `flutter pub get` and `pod install`, primes the managed Rust Debug/Release artifacts, and creates `flutter/macos/Runner/Configs/LocalSigning.xcconfig`. That file is ignored by Git. It contains only the Apple team ID and the request to use the `Apple Development` identity; the certificate and private key stay in the Apple Keychain/Xcode account.

In Xcode, select the `Runner` scheme and a `My Mac` destination. `Cmd-B` builds Debug and `Cmd-R` builds, signs, and runs Debug. Select the Release configuration from the scheme's Run settings when testing the optimized build. The `Build AIRAR Rust core` build phase refreshes the managed Rust dylib and `service` binary in the configuration-specific Cargo output before Xcode links and embeds the app. Xcode then embeds and signs:

- `Contents/Frameworks/liblibrustdesk.dylib`
- `Contents/MacOS/service`

Do not use a post-build `codesign --deep`; Xcode signs each nested code object through its normal Copy Files phases. Do not open or build the `.xcodeproj` directly because CocoaPods integration lives in the workspace.

The pinned Flutter 3.24.5 toolchain emits an empty `Contents/Frameworks/native_assets.json`. Xcode 26 treats that plain JSON file in `Frameworks` as a nested code object and rejects the final app signature. The workspace removes only the exact empty manifest after Flutter assembly; it fails the build without touching a non-empty or unexpected manifest, so adding a real Flutter native asset requires an explicit signing/layout update.

The existing command-line release workflow remains available:

```bash
./scripts/build_airar_macos_admin.sh
```

It is independent from the Xcode workflow and continues to use the same managed AIRAR server/public-key validation.

For a customer release, change only the local signing configuration/Xcode Signing & Capabilities to a Developer ID Application identity, archive from the workspace, then notarize and staple the resulting app or DMG. Never commit `LocalSigning.xcconfig`, certificates, private keys, provisioning profiles, or build products.
