# SPDX-License-Identifier: MIT
# Download the optional CPU runtime and EfficientSAM assets to the per-user plugin data folder.
param([string]$InstallRoot)
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($InstallRoot)) {
    if ([string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        throw 'LOCALAPPDATA is unavailable. Pass -InstallRoot explicitly.'
    }
    $InstallRoot = Join-Path $env:LOCALAPPDATA 'AiBgRemover'
}
$InstallRoot = [System.IO.Path]::GetFullPath($InstallRoot)

Write-Host "Assets will be installed under: $InstallRoot"
Write-Warning 'EfficientSAM model weights are downloaded from the upstream project. Review their licensing and provenance before commercial use or redistribution.'
$answer = Read-Host 'Continue with the downloads? [y/N]'
if ($answer -notin @('y', 'Y', 'yes', 'YES')) {
    Write-Host 'Cancelled; no files were installed.'
    exit 0
}

& (Join-Path $PSScriptRoot 'setup-runtime.ps1') -InstallRoot $InstallRoot
& (Join-Path $PSScriptRoot 'setup-selection.ps1') -InstallRoot $InstallRoot
Write-Host 'AI assets are ready. Restart DaVinci Resolve if it is open.'
