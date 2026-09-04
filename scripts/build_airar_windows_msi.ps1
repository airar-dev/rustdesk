#Requires -Version 5.1
<#
.SYNOPSIS
    Build the AIRAR Remote Admin Windows MSI installer (WiX v4, from res\msi).

.DESCRIPTION
    Wraps RustDesk's res\msi WiX project. `res\msi\preprocess.py` templates the
    WiX/CustomActions sources for the AIRAR app name + manufacturer *in place*
    (they are git-tracked), so this script snapshots and restores them around the
    build. Produces a real MSI: Add/Remove Programs entry, `msiexec /qn` silent
    install, deterministic UpgradeCode, GPO/Intune deployment.

    Requires the managed app to be built first:
      scripts\build_airar_windows_admin.ps1 -SkipPortablePack
    (or a full run — either leaves flutter\build\windows\x64\runner\Release\AIRAR-Remote.exe)

    Extra tooling (beyond the app build): .NET SDK, NuGet CLI, MSBuild + the VS
    2022 C++ v143 toolset. WiX v4.0.5 itself is pulled via `nuget restore`.

.PARAMETER AppRelease
    The built Release folder. Default: flutter\build\windows\x64\runner\Release.

.PARAMETER Version
    Version string (e.g. 1.4.9). Default: read from AIRAR-Remote.exe --version.

.PARAMETER KeepPreprocessed
    Do NOT restore res\msi sources after building (for debugging the templated WiX).
#>
[CmdletBinding()]
param(
    [string]$AppRelease,
    [string]$Version = '',
    # Add/Remove Programs "support" URLs (preprocess.py's defaults point at rustdesk's repo).
    [string]$SupportUrl = 'https://airar.co',
    [switch]$KeepPreprocessed
)

$ErrorActionPreference = 'Continue'
Set-StrictMode -Version Latest

function Fail($m) { Write-Error "AIRAR MSI build error: $m"; exit 1 }
function Info($m) { Write-Host "[airar-msi] $m" -ForegroundColor Cyan }

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$MsiDir   = Join-Path $RepoRoot 'res\msi'
$AppName  = 'AIRAR-Remote'                     # must match get_app_name() on Windows
$Manufacturer = 'AIRAR'
$OutMsi   = Join-Path $RepoRoot 'AIRAR-Remote-Admin-x64.msi'

if (-not $AppRelease) { $AppRelease = Join-Path $RepoRoot 'flutter\build\windows\x64\runner\Release' }
$AppRelease = (Resolve-Path $AppRelease -ErrorAction SilentlyContinue).Path
if (-not $AppRelease) { Fail 'Release folder not found; build the app first (build_airar_windows_admin.ps1 -SkipPortablePack)' }
$appExe = Join-Path $AppRelease "$AppName.exe"
if (-not (Test-Path $appExe)) { Fail "not a managed Admin build: $AppName.exe missing under $AppRelease" }

# ---- tooling ----------------------------------------------------------
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { Fail 'vswhere.exe not found (Visual Studio Installer)' }
$vs = & $vswhere -version '[17.0,18.0)' -requires Microsoft.Component.MSBuild -property installationPath | Select-Object -First 1
if (-not $vs) { $vs = & $vswhere -latest -requires Microsoft.Component.MSBuild -property installationPath | Select-Object -First 1 }
if (-not $vs) { Fail 'Visual Studio 2022 with MSBuild not found' }
$msbuild = Join-Path $vs 'MSBuild\Current\Bin\MSBuild.exe'
if (-not (Test-Path $msbuild)) { Fail "MSBuild.exe not found under $vs" }

foreach ($c in @('dotnet', 'nuget', 'python')) {
    if (-not (Get-Command $c -ErrorAction SilentlyContinue)) { Fail "required command not found on PATH: $c" }
}
Info "MSBuild: $msbuild"
Info "dotnet $(& dotnet --version) | nuget $((& nuget help | Select-Object -First 1))"

# ---- snapshot res\msi (preprocess.py mutates tracked files) ----------
$dirty = & git -C $RepoRoot status --porcelain -- res/msi
if ($dirty) { Fail "res\msi has uncommitted changes; commit or stash them first:`n$dirty" }

function Restore-MsiSources {
    if ($KeepPreprocessed) { Info 'KeepPreprocessed: leaving templated res\msi sources in place.'; return }
    Info 'Restoring res\msi sources.'
    & git -C $RepoRoot checkout -- res/msi 2>$null
    & git -C $RepoRoot clean -fd -- res/msi/Package/Resources 2>$null | Out-Null
}

try {
    # ---- preprocess -------------------------------------------------
    Push-Location $MsiDir
    $ppArgs = @('preprocess.py', '-d', $AppRelease, '--app-name', $AppName,
                '--manufacturer', $Manufacturer)
    if ($SupportUrl)  { $ppArgs += @('--support-url', ($SupportUrl -replace '"', '')) }
    if ($Version)     { $ppArgs += @('-v', $Version) }
    Info "python $($ppArgs -join ' ')"
    & python @ppArgs
    if ($LASTEXITCODE -ne 0) { Pop-Location; Restore-MsiSources; Fail 'preprocess.py failed' }
    Pop-Location

    # ---- restore + build -----------------------------------------
    Info 'nuget restore msi.sln'
    & nuget restore (Join-Path $MsiDir 'msi.sln')
    if ($LASTEXITCODE -ne 0) { Restore-MsiSources; Fail 'nuget restore failed' }

    Info 'msbuild msi.sln -p:Configuration=Release -p:Platform=x64'
    & $msbuild (Join-Path $MsiDir 'msi.sln') `
        -restore `
        -p:Configuration=Release -p:Platform=x64 -p:TargetVersion=Windows10 `
        -verbosity:minimal -nologo
    if ($LASTEXITCODE -ne 0) { Restore-MsiSources; Fail "msbuild failed ($LASTEXITCODE)" }

    # ---- collect --------------------------------------------------
    $msi = Get-ChildItem (Join-Path $MsiDir 'Package\bin') -Recurse -Filter 'Package.msi' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime | Select-Object -Last 1
    if (-not $msi) { Restore-MsiSources; Fail 'build finished without Package.msi' }
    Copy-Item -Force $msi.FullName $OutMsi
    $sz = [math]::Round((Get-Item $OutMsi).Length / 1MB, 1)
    Info "MSI: $OutMsi ($sz MB)"
}
finally {
    Restore-MsiSources
}

Info 'done.  Install:   msiexec /i "AIRAR-Remote-Admin-x64.msi" /qn'
Info '       Uninstall: msiexec /x "AIRAR-Remote-Admin-x64.msi" /qn'
