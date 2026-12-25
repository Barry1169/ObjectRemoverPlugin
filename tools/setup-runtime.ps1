# SPDX-License-Identifier: MIT
# Install the CPU ONNX Runtime needed by EfficientSAM box selection into this checkout.
# The archive is SHA-256 verified; no existing runtime files are overwritten.
param([string]$InstallRoot)
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if ([string]::IsNullOrWhiteSpace($InstallRoot)) { $InstallRoot = $repoRoot }
$InstallRoot = [System.IO.Path]::GetFullPath($InstallRoot)
$runtimeDir = Join-Path $InstallRoot 'runtime'
$runtimePath = Join-Path $runtimeDir 'onnxruntime.dll'
$archiveHash = '0B38DF9AF21834E41E73D602D90DB5CB06DBD1CA618948B8F1D66D607AC9F3CD'
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ('aibgr-runtime-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    if (Test-Path -LiteralPath $runtimePath) {
        $existing = Get-Item -LiteralPath $runtimePath
        if ($existing.Length -le 0) { throw "Existing runtime is empty: $runtimePath" }
        Write-Warning "Existing runtime left unchanged and not checksum-verified: $runtimePath"
        Write-Host 'The plugin requires a compatible x64 CPU ONNX Runtime (API 1.16 or newer).'
        return
    }

    $archive = Join-Path $temp 'onnxruntime.zip'
    Write-Host 'Downloading CPU ONNX Runtime 1.23.2 (about 78 MB)...'
    Invoke-WebRequest -Uri 'https://github.com/microsoft/onnxruntime/releases/download/v1.23.2/onnxruntime-win-x64-1.23.2.zip' -OutFile $archive -UseBasicParsing
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $archive).Hash -ne $archiveHash) {
        throw 'Runtime archive checksum mismatch; not installing it.'
    }

    $extracted = Join-Path $temp 'extract'
    Expand-Archive -LiteralPath $archive -DestinationPath $extracted
    $dll = Get-ChildItem -LiteralPath $extracted -Recurse -File -Filter 'onnxruntime.dll' |
        Select-Object -First 1
    if (-not $dll) { throw 'Runtime archive does not contain onnxruntime.dll.' }

    New-Item -ItemType Directory -Force -Path $runtimeDir | Out-Null
    foreach ($entry in @(@('LICENSE', 'ORT-LICENSE.txt'),
                          @('ThirdPartyNotices.txt', 'ORT-ThirdPartyNotices.txt'))) {
        $notice = Get-ChildItem -LiteralPath $extracted -Recurse -File -Filter $entry[0] |
            Select-Object -First 1
        $destination = Join-Path $runtimeDir $entry[1]
        if ($notice -and -not (Test-Path -LiteralPath $destination)) {
            Copy-Item -LiteralPath $notice.FullName -Destination $destination
        } elseif (-not $notice) {
            Write-Warning "The archive has no $($entry[0]); check its upstream release notices."
        }
    }

    Copy-Item -LiteralPath $dll.FullName -Destination $runtimePath
    $provider = Join-Path $dll.Directory.FullName 'onnxruntime_providers_shared.dll'
    $providerDestination = Join-Path $runtimeDir 'onnxruntime_providers_shared.dll'
    if ((Test-Path -LiteralPath $provider) -and -not (Test-Path -LiteralPath $providerDestination)) {
        Copy-Item -LiteralPath $provider -Destination $providerDestination
    }
    Write-Host "CPU ONNX Runtime ready in $runtimeDir"
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
