# SPDX-License-Identifier: MIT
# Install the optional legacy U2NetP model plus the CPU ONNX Runtime. For EfficientSAM box
# selection alone, use setup-runtime.ps1 and setup-selection.ps1 instead.
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'setup-runtime.ps1')

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$modelPath = Join-Path $root 'models\u2netp.onnx'
$modelHash = '309C8469258DDA742793DCE0EBEA8E6DD393174F89934733ECC8B14C76F4DDD8'
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ('aibgr-u2netp-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    if (Test-Path -LiteralPath $modelPath) {
        if ((Get-FileHash -Algorithm SHA256 -LiteralPath $modelPath).Hash -ne $modelHash) {
            throw "Existing $modelPath does not match the expected U2NetP model. It was not modified."
        }
        Write-Host 'Verified existing optional U2NetP model.'
    } else {
        $modelTemp = Join-Path $temp 'u2netp.onnx'
        Write-Host 'Downloading optional legacy U2NetP model (about 5 MB)...'
        Invoke-WebRequest -Uri 'https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx' -OutFile $modelTemp -UseBasicParsing
        if ((Get-FileHash -Algorithm SHA256 -LiteralPath $modelTemp).Hash -ne $modelHash) {
            throw 'Model checksum mismatch; not installing it.'
        }
        New-Item -ItemType Directory -Force -Path (Split-Path $modelPath) | Out-Null
        Copy-Item -LiteralPath $modelTemp -Destination $modelPath
    }
    Write-Host "Optional U2NetP model ready in $root\models"
    Write-Warning 'The exported model weights have unresolved licensing terms; review before redistribution or commercial use.'
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
