# AIRAR Remote — Windows Admin (Phase 2) build status

> **2026-09-02: both builds green.** Stage 1 (unmanaged toolchain check) ran first and
> produced a working `rustdesk.exe`; Stage 2 (managed AIRAR) then rebuilt in place
> (same output path — Stage 2's `flutter build windows` reused Stage 1's CMake/plugin
> output, ~14s), so only the managed binary exists now at
> `flutter/build/windows/x64/runner/Release/rustdesk.exe` (PE32+ x64). The Stage 2
> `librustdesk.dll` embeds `airar.synology.me` + the AIRAR public key and contains
> **neither** the upstream `rs-ny.rustdesk.com` nor the upstream RS_PUB_KEY. Fail-closed
> verified: a Windows managed build with a placeholder key panics at `build.rs:49`.
>
> **This managed binary is NOT safe to `--install` or run as a service yet** — the exe is
> still named `rustdesk.exe` with upstream `Runner.rc` metadata, while `config_app_name_for()`
> makes it write config under an AIRAR-named path. Half-branded; finish §35/36 first.

---


Base: `airar/phase1-macos-admin` @ `2fd79b0a1`, submodule `libs/hbb_common` @ `6cae0d1`.
Scope agreed with user: **toolchain + Phase 2 core**. Server values: `airar.synology.me`
for both ID and relay (matches `scripts/build_airar_macos_admin.sh`). Public key:
`config/airar_ed25519_public_key`.

## Why Phase 2 needs a code change (not just a build)

The AIRAR managed core was gated to macOS only:

| Location | Before | After |
| --- | --- | --- |
| `libs/hbb_common/src/config.rs` `from_build_values` | first arg `is_macos`, non-macOS → `Err(UnsupportedPlatform)` | arg renamed `platform_supported` |
| `libs/hbb_common/src/config.rs:304` call site | `cfg!(target_os = "macos")` | `cfg!(target_os = "macos") || cfg!(target_os = "windows")` |
| `libs/hbb_common/build.rs` | any `AIRAR_*` var on non-macOS target → `panic!("… support macOS only")` | allows `macos` **and** `windows`; still hard-fails every other target and still validates role=admin + endpoint + non-placeholder key |
| config.rs tests | `non_admin_or_non_macos_…` | renamed `non_admin_or_unsupported_platform_…`, adds a supported-platform `is_ok()` assertion |

Everything else in the managed path (`src/common.rs`, `src/client.rs`, `src/ipc.rs`,
`src/rendezvous_mediator.rs`, `src/keyboard.rs`) is already platform-neutral — it keys
off `config::is_airar_managed()` with no `cfg!(macos)`. `src/platform/macos.rs` is the
only managed code that is macOS-specific and it is `#[cfg]`-compiled out on Windows.

**Fail-closed preserved:** with the AIRAR vars set, an invalid/missing key still
`panic!`s at build time (build.rs). At runtime `is_airar_managed()` is true and the
policy now resolves `Ok` on Windows, so id/relay/key come from the compile-time values
and there is no public-server fallback.

## Toolchain installed under `.build-deps/` (gitignored)

| Component | Version | Location | State |
| --- | --- | --- | --- |
| Rust (MSVC) | 1.75.0 | `~/.cargo` (rustup) | ✅ |
| flutter_rust_bridge_codegen | 1.80.1 (`--features uuid`) | `~/.cargo/bin` | ⏳ reinstalling w/ uuid |
| cargo-expand | 1.0.95 | `~/.cargo/bin` | ⏳ installing (FRB v1 codegen calls `cargo expand`) |
| Flutter | 3.24.5 | `.build-deps/flutter` | ✅ (needs `precache --windows` on first build) |
| LLVM/Clang | 15.0.6 | `.build-deps/llvm` | ✅ |
| NASM | 2.16.03 | `.build-deps/nasm-2.16.03` | ✅ |
| vcpkg | `9e593bb…` | `.build-deps/vcpkg` | ⏳ deps building (aom/mfx done; libvpx/libyuv/opus/ffmpeg pending) |
| Python | 3.10.9 (system) | — | ✅ |
| Visual Studio C++ x64 | 2019 BuildTools / 2022 Community+BuildTools / 2026 Community | — | ✅ present (2022 is safest for Flutter 3.24's CMake) |

Not yet done (build-time, handled by `build_airar_windows_admin.ps1`):
- rustdesk custom Flutter engine swap (`rustdesk/engine` `windows-x64-release.zip`) — flutter/flutter#155685
- Flutter SDK patch `.github/patches/flutter_3.24.4_dropdown_menu_enableFilter.diff`

## New scripts

- `scripts/setup_airar_windows_dev.ps1` — idempotent toolchain provisioner (documents/repeats the above).
- `scripts/build_airar_windows_admin.ps1` — mirrors the macOS build script.
  - `-Unmanaged` → Stage 1 smoke test (no `AIRAR_*`, upstream "RustDesk" identity; do **not** `--install` from it).
  - default → Stage 2 managed build (`AIRAR_ROLE=admin`, `airar.synology.me`, baked key).
  - drives `python build.py --flutter --hwcodec --vram --portable --skip-portable-pack`.
  - output: `flutter/build/windows/x64/runner/Release/`.

## Build-environment findings (learned the hard way)

- **cc-rs does not self-configure MSVC here.** Running `cargo` from a plain shell →
  `cl.exe ... exit code 2` with no diagnostic on `ring`/`zstd-sys`. Fix: import
  `vcvars64.bat` into the environment first. `build_airar_windows_admin.ps1` now does
  this (prefers VS 2022 via `vswhere -version '[17.0,18.0)'`, `AIRAR_VS_PATH` overrides).
- **Silent `cl.exe` exit 2 on `ring` / `zstd-sys` during dependency setup.** Observed
  while the vcpkg build was running, and once more right after it finished. A `cargo
  build -j 1` succeeded, and a subsequent `cargo clean -p ring -p zstd-sys` + default
  parallelism build also succeeded. Best guess: transient resource/parallelism
  contention (many rapid `cl.exe` children); not fully root-caused. Practical rule: if
  you hit it, retry once the machine is quiet, or `-j 1`. **`hbb_common` lib (with the
  Phase 2 edits) ultimately builds clean on Windows** — 3 pre-existing warnings only —
  and the full `librustdesk.dll` + `flutter build windows` complete at full parallelism.
- **Bridge files are NOT committed** (`src/bridge_generated*.rs`,
  `flutter/lib/generated_bridge*.dart`). They must be generated per build.
  `.github/workflows/bridge.yml` generates them with Flutter **3.22.3** + `cargo-expand
  1.0.95` + FRB `--features uuid`; the AIRAR macOS script instead generates with 3.24.5
  and it works, so the Windows script does the same.
- `webrtc-util 0.12.0` (pulled only by `hbb_common`'s **dev-dependency** `webrtc`) uses
  `usize::is_multiple_of` (Rust 1.87+) and will not compile on 1.75 — but the real build
  is `cargo build --lib` and never touches it. Don't run `cargo test -p hbb_common`.
- **`vcvars64.bat` overwrites `VCPKG_ROOT`** with `<VS>\VC\vcpkg` (the VS-bundled vcpkg,
  which has no packages) when the VS "C++ package manager" component is installed. The
  `vcpkg` Rust crate (`magnum-opus`, `hwcodec` build.rs) then can't find
  `opus/opus_multistream.h` / `libavcodec`. Fix: re-assert `VCPKG_ROOT` (+ `VCPKG_INSTALLED_ROOT`,
  `VCPKG_DEFAULT_TRIPLET=x64-windows-static`) **after** the vcvars import. Done in the build script.

## MSI installer (2026-09-04)

`scripts/build_airar_windows_msi.ps1` wraps RustDesk's `res/msi` (WiX v4). `preprocess.py`
templates the WiX/CustomActions **git-tracked** sources in place for the AIRAR app name
+ manufacturer, so the script snapshots `git status -- res/msi`, builds, then
`git checkout -- res/msi`. `nuget restore` pulls WiX v4.0.5; `msbuild msi.sln` builds the
CustomActions C++ DLL (v143) + the WiX package. Tooling was all already present: .NET SDK
10, NuGet 6.13, MSBuild from VS 2022.

Output: `AIRAR-Remote-Admin-x64.msi` (~23 MB) at repo root. Verified via the Windows
Installer COM API: ProductName `AIRAR-Remote`, Manufacturer `AIRAR`, ARPCONTACT/HELPLINK/
README `https://airar.co` (added `preprocess.py --support-url`; the defaults point at
`github.com/rustdesk/rustdesk`), ARPPRODUCTICON from the branded `res/icon.ico`,
deterministic UpgradeCode `{F4F5AD03-D08C-5BB9-B681-9D8C2C2CC986}` (uuid5 of "AIRAR-Remote.exe").
`msiexec /i AIRAR-Remote-Admin-x64.msi /qn`. **Not** test-installed on a clean box — only
the MSI database was inspected.

Notes: `preprocess.py` regenerates all component GUIDs each run (custom-client path) and
the auto revision-version makes ProductVersion `X.Y.Z.<ts/60>` (ICE61 max==current warning
when re-building the same version — harmless; pass `-Version` for real releases).

## Windows branding (§35/36) — in progress

Most of §11–14 (login/account/cloud/updater/official-link UI) is **already off** in a
managed build: `is_custom_client()` returns `get_app_name() != "RustDesk"`, which is
true when `APP_NAME == "AIRAR Remote"`. `check_software_update()` early-returns on it;
`src/platform/windows.rs` install/service/registry/tray paths are all `get_app_name()`-driven.

Naming model:
- `APP_NAME` = **"AIRAR-Remote"** on Windows (hyphen), **"AIRAR Remote"** on macOS.
  Windows needs `[a-zA-Z0-9-]+` — `validate_install_app_name()` (upstream #15634) bails
  the elevated install/uninstall/update scripts on any space/underscore/dot. Drives the
  window title, `C:\Program Files\AIRAR-Remote\`, the service name, the registry
  uninstall key, Start Menu / shortcut names, and the tray mutex.
- `config_app_name()` = **"AIRAR Remote Admin"** everywhere (config file/dir only, not a
  cmd.exe path — see hbb_common `refactor(airar): preserve config across app rename`).
- build output exe + Runner.rc `OriginalFilename` = **AIRAR-Remote.exe**; installer stays
  `AIRAR-Remote-Admin-Setup-x64.exe`.

**Why the earlier managed build's "수락하고 설치" did nothing:** app name was "AIRAR Remote"
(space) → `run_cmds()` → `validate_install_app_name()` → immediate `bail!`, surfaced only
as a DEBUG line in `%APPDATA%\AIRAR Remote Admin\log\install\`. Fixed by the hyphen.

Changes made:
- `flutter/windows/runner/Runner.rc` — version info gated by `AIRAR_ADMIN_BUILD` (CompanyName
  AIRAR, ProductName/FileDescription "AIRAR Remote Admin", OriginalFilename "AIRAR Remote.exe",
  AGPL-3.0 attribution kept). Define injected from `flutter/windows/runner/CMakeLists.txt`
  when `$ENV{AIRAR_ROLE}==admin`.
- Icons regenerated from `res/mac-icon.png` (AIRAR art) via Pillow:
  `flutter/windows/runner/resources/app_icon.ico`, `flutter/assets/icon.ico` (new),
  `res/icon.ico`, `res/tray-icon.ico`. `flutter_icons: windows: image_path` also points at it.
- exe rename: `flutter build windows` still emits `rustdesk.exe` (CMake target name can't
  contain a space); `build.py` renames it to `AIRAR Remote.exe` for managed builds
  (`WIN_APP_NAME`), matching `get_app_name()` and the `--install` copy target.
- `src/platform/windows.rs` — `"RustDesk Output"` MessageBox caption → `{get_app_name()} Output`.
- `libs/portable/build.rs` — installer exe version info branded when `AIRAR_ROLE==admin`.
- `build.py` — managed installer artifact named `AIRAR-Remote-Admin-Setup-x64.exe`.
- `scripts/build_airar_windows_admin.ps1` — default now builds the installer
  (`-SkipPortablePack` for app-folder only); artifact checks updated for the new names.

Left as internal/intentional (per `docs/airar-branding-audit.md`): `ProgramData\RustDesk`
staging dir, `%TEMP%\rustdesk` extraction prefix, protocol/plugin/IPC identifiers.

The single-file `AIRAR-Remote-Admin-Setup-x64.exe` is RustDesk's **portable self-launcher**,
not an MSI/Inno wizard: double-click → extracts to `%LOCALAPPDATA%\rustdesk\` → runs
`AIRAR Remote.exe`. It auto-enters **install mode** (Program Files, service, Start Menu,
uninstall entry) only when the packer file name matches a setup suffix. Upstream keys on
`install.exe`; `has_setup_exe_suffix()` (in `src/common.rs` + `libs/portable/src/main.rs`,
kept in sync) now also matches `setup.exe` / `setup-x64.exe` / `setup-arm64.exe` so the
`…-Setup-x64.exe` name works. Without an install, the extracted app also offers an
in-app **Install** card (`isDisableInstallation()` is false for managed builds).

**Verified:** the unpacked app folder and the installer *artifact* (its own PE version
resource, icon, launch, window title, endpoint isolation, no service from a plain launch).
**NOT verified:** running `AIRAR-Remote-Admin-Setup-x64.exe` end to end, and `--install` —
which is where §36's install-time names land (`Program Files\AIRAR Remote\`, service name,
Start Menu entry, uninstall display name). Those are all `get_app_name()`-driven so expected
to be correct, but untested; the Windows uninstall path has no AIRAR helper script yet, so
test `--install` in a VM/snapshot.

Note: `Runner.rc` branding is selected by `$ENV{AIRAR_ROLE}` at **CMake configure** time.
A stale CMake cache + a changed `AIRAR_ROLE` would silently mismatch; `build.py`/the build
script always set the env first, so this only bites manual `flutter build windows` runs.

**Setup-mode trigger fixed (2026-09-03):** double-clicking `AIRAR-Remote-Admin-Setup-x64.exe`
now extracts to `%LOCALAPPDATA%\rustdesk\` and runs `AIRAR Remote.exe --install`. Verified
the extraction (branded `librustdesk.dll`, `AIRAR Remote.exe` present); the running
`--install` UI itself was **not** verified end to end — this dev box already has a
separate upstream RustDesk installed (`C:\Program Files\RustDesk`, service Running), so a
real install/uninstall must be tested in a clean VM.

**Latent:** `libs/portable/src/main.rs` `APP_PREFIX = "rustdesk"` → the packer extracts to
`%LOCALAPPDATA%\rustdesk\`, the same dir upstream RustDesk's portable build uses. Running
both portable builds on one machine would clobber that dir. Left unbranded for now (matches
`docs/airar-branding-audit.md`'s "internal identifier" stance) but worth revisiting.

## White screen on the target PC (2026-09-03)

Running the setup on a remote PC showed a blank white window. `flutter_windows.dll`
(the rustdesk custom engine) imports `OPENGL32.dll` + `d3d9.dll`; over RDP those resolve
to Microsoft's software OpenGL 1.1, and on GPU-driver-less VMs there is no GL/D3D9 at
all → Flutter renders nothing. Not a missing dependency; the runner exe static-links the
CRT and imports only kernel32/user32/shell32/ole32. `allow-always-software-render`
(`LIBGL_ALWAYS_SOFTWARE=1`) is Linux-only in `core_main.rs` — no Windows fallback.

Workarounds for a headless/remote target:
- **`AIRAR-Remote-Admin-Setup-x64.exe --silent-install`** (two dashes) — no GUI, one UAC
  prompt (or none from an elevated shell), a toast, installs to `C:\Program Files\AIRAR-Remote\`
  and registers the `AIRAR-Remote` service. (`core_main.rs:266` → `platform::install_me(.., silent=true)`.)
  The AIRAR session captures the desktop, not the app's GL surface, so remote control works
  after install even where the local GUI won't render.
- else: update the GPU driver, or run on the physical console.
Standard prereq regardless: Microsoft Visual C++ Redistributable 2015–2022 x64.

### Windows target: input stops after a password login screen

Connect while the Windows target sits at its (password-protected) login screen → input works
(the SYSTEM service handles the secure desktop). The user logs in → a new `--server` launches
for the user session, but **the existing connection stays bound to the login-screen server**
and its `SendInput` can't reach the now-interactive session-2 desktop. Screen keeps updating,
input is dead. Windows **Session 0 isolation**; RustDesk relaunches the per-session server on
session change (`src/platform/windows.rs:700+`) but does not migrate the live connection.

- Fix: **disconnect + reconnect** after login (fresh connection routes to the user-session server), or
- **auto-login the target** (`netplwiz` / `AutoAdminLogon`) + disable the lock screen so there is
  never a login-screen state to connect through.
- macOS targets don't hit this — no Session 0 isolation, capture + `CGEventPost` survive the
  loginwindow→session transition. That's why Phase 1 (macOS) never surfaced it.

### `--get-id` prints nothing to the console

The Flutter runner is `/SUBSYSTEM:WINDOWS` and `main.cpp` runs `core_main` (which `println!`s
the id) *before* it attaches a console. Redirect to a file instead:
`Start-Process "...\AIRAR-Remote.exe" -ArgumentList "--get-id" -RedirectStandardOutput id.txt -NoNewWindow -Wait`.

Cleanup done: `build.py` now removes any earlier differently-named exe from the Release
dir before packing (the shipped `…-Setup-x64.exe` from 14:31 still bundles a stale
`AIRAR Remote.exe`; a rebuild drops it).

## Open risks / follow-ups

1. **Flutter 3.24.5 + VS 2026 CMake generator** — 3.24 predates VS 18; if `flutter build windows`
   can't find/drive it, force VS 2022 (present).
2. **Windows branding (plan §35/36) NOT done** — `build.py:1032` hardcodes `rustdesk.exe→RustDesk.exe`;
   `APP_NAME` on Windows drives service name, registry, install path, uninstall name, tray, mutex,
   `get_license_from_exe_name`. Installer (`AIRAR-Remote-Admin-Setup-x64.exe`) is a later milestone.
3. **`--vram` feature** pulls the full ffmpeg nvcodec/amf/qsv vcpkg build — the long pole.
4. Validate `cargo test -p hbb_common config::tests` after the toolchain settles.
