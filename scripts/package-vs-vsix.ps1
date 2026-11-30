# Copyright (c) Microsoft Corporation.
# Licensed under the MIT License.

<#
.SYNOPSIS
    Build and package the Visual Studio extension VSIX with bundled NativeAOT server binary.

.DESCRIPTION
    Publishes Midl.Cli as NativeAOT, then builds the VSIX using dotnet build.
    The VSIX project links the published binaries directly.

.PARAMETER SkipBuild
    Skip the CLI publish step (use existing publish/win-x64/Midl.Cli.exe)

.PARAMETER Version
    Override the extension version (default: inferred from latest git tag)

.PARAMETER Configuration
    Build configuration (default: Release)

.PARAMETER OutputPath
    Output path for the VSIX (default: publish/Midl.VsExtension.vsix)
#>

[CmdletBinding()]
param(
    [switch]$SkipBuild,
    [string]$Version,
    [string]$Configuration = "Release",
    [string]$OutputPath
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$vsExtDir = Join-Path $repoRoot "editors" "vs" "Midl.VsExtension"
$publishDir = Join-Path $repoRoot "publish"

# Also check the main repo publish directory (worktrees share it)
$mainRepoPublish = Join-Path (git -C $repoRoot rev-parse --show-toplevel 2>$null ?? $repoRoot) "publish"
if ((Test-Path (Join-Path $mainRepoPublish "win-x64" "Midl.Cli.exe")) -and
    -not (Test-Path (Join-Path $publishDir "win-x64" "Midl.Cli.exe"))) {
    $publishDir = $mainRepoPublish
}

# Resolve the version before building: it is stamped into the server binary as well as
# the manifest, and the two must not disagree.
if (-not $Version) {
    $latestTag = git describe --tags --abbrev=0 2>$null
    if ($latestTag -match '^v?(\d+\.\d+\.\d+)') {
        $Version = $Matches[1]
        Write-Host "Inferred version $Version from git tag $latestTag" -ForegroundColor Cyan
    } else {
        $Version = "0.1.0"
        Write-Host "No git tag found, using default version $Version" -ForegroundColor Yellow
    }
}

# Step 1: Build NativeAOT server binary
if (-not $SkipBuild) {
    Write-Host "Building NativeAOT server binary..." -ForegroundColor Cyan
    & "$PSScriptRoot\publish-optimized.ps1" -SkipTests -Runtime win-x64 -Version $Version
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Server build failed."
        exit 1
    }
}

$serverExe = Join-Path $publishDir "win-x64" "Midl.Cli.exe"
if (-not (Test-Path $serverExe)) {
    Write-Error "Server binary not found at $serverExe. Run without -SkipBuild."
    exit 1
}
$sizeMB = [math]::Round((Get-Item $serverExe).Length / 1MB, 1)
Write-Host "Server binary: $serverExe ($sizeMB MB)" -ForegroundColor Green

# Check optional ARM64 binary; the project includes it when present
$arm64Exe = Join-Path $publishDir "win-arm64" "Midl.Cli.exe"
if (Test-Path $arm64Exe) {
    $arm64Size = [math]::Round((Get-Item $arm64Exe).Length / 1MB, 1)
    Write-Host "ARM64 binary: $arm64Exe ($arm64Size MB)" -ForegroundColor Green
} else {
    Write-Host "ARM64 binary not found — x64 only" -ForegroundColor Yellow
}

# Step 2: Update version in manifest (only the Identity element)
$manifestPath = Join-Path $vsExtDir "source.extension.vsixmanifest"
if (Test-Path $manifestPath) {
    $manifest = Get-Content $manifestPath -Raw
    $manifest = $manifest -replace '(<Identity[^>]*Version=")[^"]*(")', "`${1}$Version`${2}"
    Set-Content $manifestPath $manifest -NoNewline
    Write-Host "  Version set to $Version"
}

# Step 3: Rebuild VSIX to pick up manifest changes
Write-Host ""
Write-Host "Building VS extension ($Configuration)..." -ForegroundColor Cyan
dotnet build (Join-Path $vsExtDir "Midl.VsExtension.csproj") -c $Configuration -t:Rebuild --verbosity minimal 2>&1 |
    ForEach-Object { Write-Host "  $_" }
if ($LASTEXITCODE -ne 0) {
    Write-Error "VS extension build failed."
    exit 1
}

# Step 4: Copy VSIX to output
$builtVsix = Join-Path $vsExtDir "bin" $Configuration "Midl.VsExtension.vsix"
if (-not (Test-Path $builtVsix)) {
    Write-Error "VSIX not found at $builtVsix"
    exit 1
}

if (-not $OutputPath) {
    $OutputPath = Join-Path $publishDir "Midl.VsExtension.vsix"
}
New-Item -ItemType Directory -Force -Path (Split-Path $OutputPath) | Out-Null
Copy-Item $builtVsix -Destination $OutputPath -Force

# Step 5: Report
$vsixSize = [math]::Round((Get-Item $OutputPath).Length / 1MB, 1)
Write-Host ""
Write-Host "=======================================" -ForegroundColor Cyan
Write-Host "  VS Extension packaged!" -ForegroundColor Green
Write-Host "=======================================" -ForegroundColor Cyan
Write-Host "  Output: $OutputPath"
Write-Host "  Size:   $vsixSize MB"
Write-Host "  Server: NativeAOT ($sizeMB MB)"
Write-Host ""
Write-Host "Install:" -ForegroundColor DarkGray
Write-Host "  Double-click the .vsix, or:" -ForegroundColor DarkGray
Write-Host "  VSIXInstaller.exe `"$OutputPath`"" -ForegroundColor DarkGray
