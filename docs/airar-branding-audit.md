# AIRAR macOS Admin branding audit

The managed build sets the core application name to `AIRAR Remote Admin`. Flutter
translation output then replaces product-name references with `AIRAR`, while the
About page keeps the upstream open-source attribution and license text.

For the Phase 1 macOS Admin UI:

- Account, address-book cloud, network/server/proxy settings, official updater,
  and powered-by links are hidden by managed policy.
- The About page does not render the upstream website or privacy links.
- macOS permission cards still open System Settings, but do not render upstream
  documentation links.
- Remaining `rustdesk.com` strings in desktop Dart sources are either guarded by
  `!bind.isCustomClient()`, apply only to non-macOS platforms, or belong to the
  Windows-only installer.
- Remaining RustDesk names in native code are protocol, plugin, file/IPC,
  source-reference, test-fixture, or legal/open-source attribution identifiers
  and are intentionally unchanged.

Audit commands:

```sh
rg -n 'RustDesk|rustdesk\.com|github\.com/rustdesk' flutter/lib src \
  --glob '*.dart' --glob '*.rs' --glob '*.swift' --glob '*.xib'
strings "AIRAR Remote Admin.app/Contents/MacOS/AIRAR Remote Admin" | \
  rg 'AIRAR|rustdesk\.com|rs-ny\.rustdesk\.com'
```
