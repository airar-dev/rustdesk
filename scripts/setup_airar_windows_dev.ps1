#Requires -Version 5.1
<#
.SYNOPSIS
    Provision the Windows build toolchain for AIRAR Remote Admin (Phase 2) under <repo>\.build-deps.

.DESCRIPTION
    Idempotent. Pins the same versions as the upstream CI
    (.github/workflows/flutter-build.yml, build-for-windows-flutter x64 job):

      Rust        1.75.0  x86_64-pc-windows-msvc   (via rustup, user profile)
      Flutter     3.24.5  stable                   (.build-deps\flutter)
      LLVM/Clang  15.0.6                            (.build-deps\llvm)
      NASM        2.16.03                           (.build-deps\nasm-2.16.03)
      vcpkg       9e593bb18ea69cc5095e012465dcd675a822ed0d (.build-deps\vcpkg)
      flutter_rust_bridge_codegen 1.80.1            (~\.cargo\bin)

    Prerequisites this script does NOT install:
      * Visual Studio with the "Desktop development with C++" workload
        (VC++ v143 build tools, Windows 10/11 SDK). VS 2022 is the safe choice
        for Flutter 3.24.5's CMake generator.
      * Python 3 on PATH.

.NOTES
    The vcpkg dependency build (aom, libvpx, ffmpeg w/ nvcodec+amf+qsv, ...) takes
    a long time on first run. Re-run this script; completed steps are skipped.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Info($m) { Write-Host "[setup] $m" -ForegroundColor Cyan }
function Fail($m) { Write-Error "setup error: $m"; exit 1 }

$RepoRoot  = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$BuildDeps = Join-Path $RepoRoot '.build-deps'
New-Item -ItemType Directory -Force -Path $BuildDeps | Out-Null

$FLUTTER_VERSION = '3.24.5'
$LLVM_VERSION    = '15.0.6'
$NASM_VERSION    = '2.16.03'
$VCPKG_COMMIT    = '9e593bb18ea69cc5095e012465dcd675a822ed0d'
$RUST_VERSION    = '1.75.0'
$FRB_VERSION     = '1.80.1'

# ---- Visual Studio C++ check -------------------------------------------
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (Test-Path $vswhere) {
    $vc = & $vswhere -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $vc) { Fail 'no Visual Studio install with the C++ x64 toolset was found' }
    Info "Visual Studio C++ toolset: $($vc -join '; ')"
} else {
    Info 'vswhere not found; assuming a C++ build environment is present'
}

# ---- Rust 1.75.0 -------------------------------------------------------
$cargoBin = Join-Path $env:USERPROFILE '.cargo\bin'
if (-not (Get-Command rustup -ErrorAction SilentlyContinue) -and -not (Test-Path "$cargoBin\rustup.exe")) {
    Info 'Installing rustup + Rust 1.75.0 (x86_64-pc-windows-msvc).'
    $ri = Join-Path $env:TEMP 'rustup-init.exe'
    Invoke-WebRequest -Uri 'https://win.rustup.rs/x86_64' -OutFile $ri
    & $ri -y --default-toolchain "$RUST_VERSION-x86_64-pc-windows-msvc" --profile minimal --no-modify-path -c rustfmt
    Remove-Item -Force $ri
}
$env:PATH = "$cargoBin;$env:PATH"
& rustup toolchain install "$RUST_VERSION-x86_64-pc-windows-msvc" --profile minimal -c rustfmt 2>$null
& rustup default "$RUST_VERSION-x86_64-pc-windows-msvc"
Info "rustc: $(& rustc --version)"

# ---- flutter_rust_bridge_codegen 1.80.1 + cargo-expand 1.0.95 --------
# FRB v1 codegen shells out to `cargo expand`; both are required (see the
# macOS build script's command list and .github/workflows/bridge.yml).
$CARGO_EXPAND_VERSION = '1.0.95'
$ce = & cargo expand --version 2>$null
if ($ce -notmatch [regex]::Escape($CARGO_EXPAND_VERSION)) {
    Info "Installing cargo-expand $CARGO_EXPAND_VERSION."
    & cargo install cargo-expand --version $CARGO_EXPAND_VERSION --locked
}
$frb = & flutter_rust_bridge_codegen --version 2>$null
if ($frb -notmatch [regex]::Escape($FRB_VERSION)) {
    Info "Installing flutter_rust_bridge_codegen $FRB_VERSION (cargo build, slow)."
    & cargo install flutter_rust_bridge_codegen --version $FRB_VERSION --features uuid --locked
}
Info "flutter_rust_bridge_codegen: $(& flutter_rust_bridge_codegen --version)"

# ---- Python deps for the libs\portable packer -----------------------
& python -c "import brotli" 2>$null
if ($LASTEXITCODE -ne 0) { Info 'Installing python brotli (libs\portable packer).'; & pip3 install brotli }

# ---- Flutter 3.24.5 ---------------------------------------------------
$flutterDir = Join-Path $BuildDeps 'flutter'
if (-not (Test-Path (Join-Path $flutterDir 'bin\flutter.bat'))) {
    Info "Cloning Flutter $FLUTTER_VERSION."
    & git clone https://github.com/flutter/flutter.git --depth 1 --branch $FLUTTER_VERSION $flutterDir
}
$env:PATH = "$flutterDir\bin;$env:PATH"
& flutter --version
& flutter config --enable-windows-desktop | Out-Null

# ---- NASM 2.16.03 ---------------------------------------------------
$nasmDir = Join-Path $BuildDeps "nasm-$NASM_VERSION"
if (-not (Test-Path (Join-Path $nasmDir 'nasm.exe'))) {
    Info "Downloading NASM $NASM_VERSION."
    $zip = Join-Path $env:TEMP "nasm-$NASM_VERSION.zip"
    Invoke-WebRequest -Uri "https://www.nasm.us/pub/nasm/releasebuilds/$NASM_VERSION/win64/nasm-$NASM_VERSION-win64.zip" -OutFile $zip
    Expand-Archive -Path $zip -DestinationPath $BuildDeps
    Remove-Item -Force $zip
}
Info "nasm: $(& (Join-Path $nasmDir 'nasm.exe') --version)"

# ---- LLVM/Clang 15.0.6 -------------------------------------------------
$llvmDir = Join-Path $BuildDeps 'llvm'
if (-not (Test-Path (Join-Path $llvmDir 'bin\libclang.dll'))) {
    Info "Downloading LLVM $LLVM_VERSION (large)."
    $exe = Join-Path $env:TEMP "LLVM-$LLVM_VERSION-win64.exe"
    Invoke-WebRequest -Uri "https://github.com/llvm/llvm-project/releases/download/llvmorg-$LLVM_VERSION/LLVM-$LLVM_VERSION-win64.exe" -OutFile $exe
    Start-Process -FilePath $exe -ArgumentList '/S', "/D=$llvmDir" -Wait
    Remove-Item -Force $exe
}
Info "clang: $(& (Join-Path $llvmDir 'bin\clang.exe') --version | Select-Object -First 1)"

# ---- vcpkg + x64-windows-static deps ---------------------------------
$vcpkgDir = Join-Path $BuildDeps 'vcpkg'
if (-not (Test-Path (Join-Path $vcpkgDir '.git'))) {
    Info 'Cloning vcpkg.'
    & git clone https://github.com/microsoft/vcpkg.git $vcpkgDir
}
Push-Location $vcpkgDir
& git fetch --depth 1 origin $VCPKG_COMMIT 2>$null
& git checkout $VCPKG_COMMIT
if (-not (Test-Path (Join-Path $vcpkgDir 'vcpkg.exe'))) { & .\bootstrap-vcpkg.bat -disableMetrics }
Pop-Location
$env:VCPKG_ROOT = $vcpkgDir
$env:VCPKG_DEFAULT_HOST_TRIPLET = 'x64-windows-static'
if (-not (Test-Path (Join-Path $vcpkgDir 'installed\x64-windows-static\lib\vpx.lib'))) {
    Info 'Building vcpkg dependencies for x64-windows-static (long).'
    Push-Location $RepoRoot
    & (Join-Path $vcpkgDir 'vcpkg.exe') install --triplet x64-windows-static --x-install-root="$vcpkgDir\installed" --disable-metrics
    Pop-Location
}

Info 'Toolchain ready. Next: scripts\build_airar_windows_admin.ps1 -Unmanaged   (toolchain smoke test)'
