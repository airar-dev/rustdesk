#Requires -Version 5.1
<#
.SYNOPSIS
    Build the AIRAR Remote Admin client for Windows x64 (Phase 2).

.DESCRIPTION
    Mirrors scripts/build_airar_macos_admin.sh for Windows. Pins the same
    toolchain the upstream CI (.github/workflows/flutter-build.yml) uses for the
    `build-for-windows-flutter` x64 job and drives build.py with the AIRAR
    managed ID/relay/key baked in as compile-time environment variables.

    Note: flutter/windows/runner/Runner.rc branding is selected from $env:AIRAR_ROLE
    at CMake *configure* time. This script always sets the env before build.py, so
    it is consistent here; a manual `flutter build windows` against a stale CMake
    cache with a different AIRAR_ROLE can silently mismatch the exe version info.

    Toolchain is expected under <repo>\.build-deps (see scripts\setup_airar_windows_dev.ps1):
      .build-deps\flutter            Flutter 3.24.5 SDK
      .build-deps\nasm-2.16.03       NASM 2.16.03
      .build-deps\llvm               LLVM/Clang 15.0.6 (libclang for bindgen)
      .build-deps\vcpkg              vcpkg @ 9e593bb18ea69cc5095e012465dcd675a822ed0d
    Rust 1.75.0 (x86_64-pc-windows-msvc) and flutter_rust_bridge_codegen 1.80.1
    are expected on the user cargo path (~\.cargo\bin).

.PARAMETER Unmanaged
    Build a plain (non-managed) RustDesk-branded client with NO AIRAR_* compile
    variables. Use this once to validate the toolchain end to end before the
    managed build (advisor "Stage 1"). Do NOT --install or register a service
    from an unmanaged build; it uses the upstream "RustDesk" identity.

.PARAMETER PublicKeyFile
    Path to the single-line base64 Ed25519 public key. Defaults to
    config\airar_ed25519_public_key. Overridable with AIRAR_PUBLIC_KEY_FILE.

.PARAMETER SkipPortablePack
    Skip the libs\portable packaging step and stop at the runnable Release\ folder
    (default: off — the full run emits AIRAR-Remote-Admin-Setup-x64.exe at the
    repo root). Pass -SkipPortablePack for a faster app-folder-only build.
#>
[CmdletBinding()]
param(
    [switch]$Unmanaged,
    [string]$PublicKeyFile,
    [switch]$SkipPortablePack
)

# 'Continue', not 'Stop': native tools (git, flutter, cargo) write progress/among warnings
# to stderr, which under 'Stop' + output redirection raises NativeCommandError and aborts
# the build for no reason. Correctness comes from explicit $LASTEXITCODE checks below.
$ErrorActionPreference = 'Continue'
Set-StrictMode -Version Latest

function Fail($msg) { Write-Error "AIRAR Windows Admin build error: $msg"; exit 1 }
function Info($msg) { Write-Host "[airar-win] $msg" -ForegroundColor Cyan }

$RepoRoot  = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$BuildDeps = Join-Path $RepoRoot '.build-deps'
$FlutterBin = Join-Path $BuildDeps 'flutter\bin'
$NasmDir    = Join-Path $BuildDeps 'nasm-2.16.03'
$LlvmDir    = Join-Path $BuildDeps 'llvm'
$VcpkgRoot  = Join-Path $BuildDeps 'vcpkg'
$CargoBin   = Join-Path $env:USERPROFILE '.cargo\bin'

# ---- guardrails -----------------------------------------------------------
if ($env:AIRAR_PRIVATE_KEY) { Fail 'AIRAR_PRIVATE_KEY must never be supplied to a client build' }

if (-not $PublicKeyFile) {
    $PublicKeyFile = if ($env:AIRAR_PUBLIC_KEY_FILE) { $env:AIRAR_PUBLIC_KEY_FILE }
                     else { Join-Path $RepoRoot 'config\airar_ed25519_public_key' }
}

# ---- toolchain presence --------------------------------------------------
foreach ($p in @($FlutterBin, $NasmDir, $LlvmDir, $VcpkgRoot, $CargoBin)) {
    if (-not (Test-Path $p)) { Fail "missing toolchain path: $p (run scripts\setup_airar_windows_dev.ps1)" }
}
$env:PATH = "$FlutterBin;$NasmDir;$LlvmDir\bin;$CargoBin;$env:PATH"
$env:LIBCLANG_PATH = "$LlvmDir\bin"
$env:VCPKG_ROOT = $VcpkgRoot
$env:VCPKG_INSTALLED_ROOT = "$VcpkgRoot\installed"

# ---- import the MSVC developer environment ----------------------------
# cc-rs / ring / flutter's CMake generator need INCLUDE/LIB/PATH from vcvars.
# Prefer VS 2022 (Flutter 3.24's CMake generator predates VS 2026 / v18).
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vsPath = $null
if ($env:AIRAR_VS_PATH) { $vsPath = $env:AIRAR_VS_PATH }
elseif (Test-Path $vswhere) {
    $vsPath = & $vswhere -version '[17.0,18.0)' -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | Select-Object -First 1
    if (-not $vsPath) {
        $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | Select-Object -First 1
    }
}
if (-not $vsPath) { Fail 'no Visual Studio C++ x64 toolset found (set AIRAR_VS_PATH to override)' }
$vcvars = Join-Path $vsPath 'VC\Auxiliary\Build\vcvars64.bat'
if (-not (Test-Path $vcvars)) { Fail "vcvars64.bat not found under $vsPath" }
Info "Importing MSVC environment from: $vsPath"
cmd /c "`"$vcvars`" >nul 2>&1 && set" | ForEach-Object {
    if ($_ -match '^([^=]+)=(.*)$') { Set-Item -Path "env:$($matches[1])" -Value $matches[2] }
}
# vcvars prepends its own PATH and (if the VS vcpkg component is present) sets
# VCPKG_ROOT to <VS>\VC\vcpkg — which has no packages. Re-assert ours.
$env:PATH = "$FlutterBin;$NasmDir;$LlvmDir\bin;$CargoBin;$env:PATH"
$env:VCPKG_ROOT = $VcpkgRoot
$env:VCPKG_INSTALLED_ROOT = "$VcpkgRoot\installed"
$env:VCPKG_DEFAULT_TRIPLET = 'x64-windows-static'
Remove-Item env:VCPKG_INSTALLATION_ROOT -ErrorAction SilentlyContinue

foreach ($cmd in @('rustc', 'cargo', 'rustfmt', 'flutter', 'dart', 'nasm', 'python', 'flutter_rust_bridge_codegen')) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { Fail "required command not found on PATH: $cmd" }
}
if ((& cargo expand --version 2>$null) -notmatch '1\.0\.95') { Fail 'cargo-expand 1.0.95 is required (FRB v1 codegen shells out to `cargo expand`)' }

$rustcVersion = (& rustc --version)
if ($rustcVersion -notmatch '^rustc 1\.75\.0 ') { Fail "Rust 1.75.0 is required (found: $rustcVersion)" }
$nasmVersion = (& nasm --version)
if ($nasmVersion -notmatch '^NASM version 2\.16\.03') { Fail "NASM 2.16.03 is required (found: $nasmVersion)" }
$flutterVersion = (& flutter --version) -join "`n"
if ($flutterVersion -notmatch 'Flutter 3\.24\.5 ') { Fail "Flutter 3.24.5 is required (found: $($flutterVersion.Split("`n")[0]))" }

foreach ($lib in @('vpx.lib','yuv.lib','opus.lib','aom.lib','avcodec.lib')) {
    if (-not (Test-Path "$VcpkgRoot\installed\x64-windows-static\lib\$lib")) {
        Fail "vcpkg x64-windows-static dependency missing: $lib (run scripts\setup_airar_windows_dev.ps1)"
    }
}

# ---- managed compile-time policy ---------------------------------------
if ($Unmanaged) {
    Info 'UNMANAGED build: no AIRAR_* compile variables, upstream RustDesk identity. Toolchain validation only.'
    foreach ($v in @('AIRAR_ROLE','AIRAR_ID_SERVER','AIRAR_RELAY_SERVER','AIRAR_PUBLIC_KEY')) {
        Remove-Item "env:$v" -ErrorAction SilentlyContinue
    }
} else {
    if (-not (Test-Path $PublicKeyFile)) { Fail "public key file is missing: $PublicKeyFile" }
    $publicKey = (Get-Content -Raw $PublicKeyFile).Trim()
    if ($publicKey -notmatch '^[A-Za-z0-9+/]{43}=$') { Fail 'public key must be a single base64-encoded Ed25519 public key' }
    $decoded = [Convert]::FromBase64String($publicKey)
    if ($decoded.Length -ne 32) { Fail 'public key must decode to exactly 32 bytes' }

    $env:AIRAR_ROLE          = 'admin'
    $env:AIRAR_ID_SERVER     = if ($env:AIRAR_HOST) { $env:AIRAR_HOST } else { 'remote.airar.co' }
    $env:AIRAR_RELAY_SERVER  = $env:AIRAR_ID_SERVER
    $env:AIRAR_PUBLIC_KEY    = $publicKey
    Info "MANAGED build: role=admin id/relay=$env:AIRAR_ID_SERVER key=$($publicKey.Substring(0,8))..."
}

Set-Location $RepoRoot

# ---- one-time Flutter SDK prep (idempotent) ---------------------------
$flutterRoot = (Resolve-Path (Join-Path $BuildDeps 'flutter')).Path
& flutter --version *> $null
& flutter config --enable-windows-desktop *> $null
& flutter precache --windows

# x64 custom engine swap: upstream ships a patched 3.24-era x64 engine
# (flutter/flutter#155685). Marker file keeps this idempotent.
$engineDir = Join-Path $flutterRoot 'bin\cache\artifacts\engine\windows-x64-release'
$engineMarker = Join-Path $engineDir '.airar-rustdesk-engine'
if (-not (Test-Path $engineMarker)) {
    Info 'Applying rustdesk custom Flutter engine (windows-x64-release).'
    $zip = Join-Path $env:TEMP 'windows-x64-release.zip'
    Invoke-WebRequest -Uri 'https://github.com/rustdesk/engine/releases/download/main/windows-x64-release.zip' -OutFile $zip
    $tmp = Join-Path $env:TEMP 'airar-engine'
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
    Expand-Archive -Path $zip -DestinationPath $tmp
    Copy-Item -Force -Path (Join-Path $tmp '*') -Destination $engineDir
    New-Item -ItemType File -Path $engineMarker | Out-Null
    Remove-Item -Force $zip; Remove-Item -Recurse -Force $tmp
}

# 3.24.5 SDK patch (dropdown_menu enableFilter) — required by rustdesk sources.
# Native git writes to stderr on a check miss; keep that from tripping -ErrorAction Stop.
$patch = Join-Path $RepoRoot '.github\patches\flutter_3.24.4_dropdown_menu_enableFilter.diff'
Push-Location $flutterRoot
$eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
& git apply --reverse --check $patch 2>$null
if ($LASTEXITCODE -eq 0) {
    Info 'Flutter SDK dropdown_menu patch already applied.'
} else {
    & git apply --check $patch 2>$null
    if ($LASTEXITCODE -eq 0) { & git apply $patch 2>$null; Info 'Applied Flutter SDK dropdown_menu patch.' }
    else { Info 'Flutter SDK dropdown_menu patch not applicable (SDK may already carry the fix).' }
}
$ErrorActionPreference = $eap
Pop-Location

# ---- Flutter/Rust bridge --------------------------------------------------
Info 'flutter pub get'
Push-Location (Join-Path $RepoRoot 'flutter'); & flutter pub get; Pop-Location

Info 'Generating Flutter/Rust bridge files.'
$env:RUST_LOG = 'info'
# ffigen (invoked by FRB) needs libclang; our LLVM is not in a standard location.
& flutter_rust_bridge_codegen `
    --rust-input ./src/flutter_ffi.rs `
    --dart-output ./flutter/lib/generated_bridge.dart `
    --c-output ./flutter/macos/Runner/bridge_generated.h `
    --llvm-path $LlvmDir
if ($LASTEXITCODE -ne 0) { Fail 'flutter_rust_bridge_codegen failed' }

# ---- build --------------------------------------------------------------
$buildArgs = @('--flutter', '--hwcodec', '--vram')
# --skip-portable-pack stops after the app folder; without it build.py runs the
# libs/portable packer to emit the single-file installer. (--portable is a
# no-op on the flutter path.)
if ($SkipPortablePack) { $buildArgs += '--skip-portable-pack' }
Info "python build.py $($buildArgs -join ' ')"
& python .\build.py @buildArgs
if ($LASTEXITCODE -ne 0) { Fail "build.py exited $LASTEXITCODE" }

$outDir = Join-Path $RepoRoot 'flutter\build\windows\x64\runner\Release'
# managed builds ship "AIRAR-Remote.exe"; unmanaged keep "rustdesk.exe"
$exe = @('AIRAR-Remote.exe', 'rustdesk.exe', 'RustDesk.exe') |
    ForEach-Object { Join-Path $outDir $_ } | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $exe) { Fail "build finished without an exe under $outDir" }
Info "app folder: $outDir"
Info "app executable: $exe"
if (-not $SkipPortablePack) {
    # build.py writes the single-file installer to the repo root.
    $installer = if ($Unmanaged) {
        Get-ChildItem "$RepoRoot\rustdesk-*-install.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    } else {
        Join-Path $RepoRoot 'AIRAR-Remote-Admin-Setup-x64.exe'
    }
    if ($installer -and (Test-Path $installer)) {
        $sz = [math]::Round((Get-Item $installer).Length / 1MB, 1)
        Info "installer: $installer ($sz MB)"
    } else {
        Fail "portable pack requested but installer not found at repo root"
    }
}
