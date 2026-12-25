#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Download the CPU ONNX Runtime and optional EfficientSAM files for a packaged OFX plugin.
set -euo pipefail

readonly ORT_VERSION="1.23.2"
readonly ENCODER_BLOB="6458f72477ae216a1bd68db41ffa14802c8d54f1"
readonly ENCODER_SHA="84ed466ffcc5c1f8d08409bc34a23bb364ab2c15e402cb12d4335a42be0e0951"
readonly DECODER_BLOB="f9310202c916fe5a4ec9a6897edae855caf023f4"
readonly DECODER_SHA="a62f8fa5ea080447c0689418d69e58f1e83e0b7adf9c142e2bd9bcc8045c0b11"

sha256_file() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print tolower($1)}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | awk '{print tolower($1)}'
    else
        echo "Need sha256sum or shasum to verify downloads." >&2
        return 1
    fi
}

verify_file() {
    local file="$1" expected="$2" actual
    actual="$(sha256_file "$file")"
    if [[ "$actual" != "$expected" ]]; then
        echo "SHA-256 mismatch for $file" >&2
        echo "  expected: $expected" >&2
        echo "  actual:   $actual" >&2
        return 1
    fi
}

if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [asset-directory]" >&2
    exit 2
fi

install_root="${1:-}"
if [[ -z "$install_root" ]]; then
    if [[ "$(uname -s)" == "Darwin" ]]; then
        install_root="$HOME/Library/Application Support/AiBgRemover"
    elif [[ -n "${XDG_DATA_HOME:-}" ]]; then
        install_root="$XDG_DATA_HOME/AiBgRemover"
    else
        install_root="$HOME/.local/share/AiBgRemover"
    fi
fi

os="$(uname -s)"
arch="$(uname -m)"
case "$os:$arch" in
    Linux:x86_64|Linux:amd64)
        ort_asset="onnxruntime-linux-x64-${ORT_VERSION}.tgz"
        ort_sha="1fa4dcaef22f6f7d5cd81b28c2800414350c10116f5fdd46a2160082551c5f9b"
        runtime_library="libonnxruntime.so"
        runtime_glob='libonnxruntime*.so*'
        ;;
    Linux:aarch64|Linux:arm64)
        ort_asset="onnxruntime-linux-aarch64-${ORT_VERSION}.tgz"
        ort_sha="7c63c73560ed76b1fac6cff8204ffe34fe180e70d6582b5332ec094810241e5c"
        runtime_library="libonnxruntime.so"
        runtime_glob='libonnxruntime*.so*'
        ;;
    Darwin:*)
        # The universal2 CPU build supports both Intel and Apple Silicon Resolve processes.
        ort_asset="onnxruntime-osx-universal2-${ORT_VERSION}.tgz"
        ort_sha="49ae8e3a66ccb18d98ad3fe7f5906b6d7887df8a5edd40f49eb2b14e20885809"
        runtime_library="libonnxruntime.dylib"
        runtime_glob='libonnxruntime*.dylib*'
        ;;
    *)
        echo "Unsupported platform/architecture: $os $arch" >&2
        exit 1
        ;;
esac

if [[ "${AIBGR_ACCEPT_MODEL_TERMS:-}" != "1" ]]; then
    cat <<'NOTICE'
This downloads EfficientSAM-Ti model weights from the upstream project, plus Microsoft's
CPU ONNX Runtime. The plugin source license does not grant rights to model weights. Review
the upstream model license/provenance before commercial use or redistribution. The optional
U2NetP weights are not downloaded by this script.
NOTICE
    read -r -p 'Continue with these downloads for local use? [y/N] ' answer
    case "$answer" in y|Y|yes|YES) ;; *) echo 'Cancelled.'; exit 0 ;; esac
fi

command -v curl >/dev/null 2>&1 || { echo 'curl is required.' >&2; exit 1; }
mkdir -p "$install_root/runtime" "$install_root/models"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

runtime_archive="$tmp/$ort_asset"
echo "Downloading CPU ONNX Runtime $ORT_VERSION for $os/$arch..."
curl --fail --location --retry 3 --silent --show-error \
    "https://github.com/microsoft/onnxruntime/releases/download/v${ORT_VERSION}/${ort_asset}" \
    --output "$runtime_archive"
verify_file "$runtime_archive" "$ort_sha"
mkdir "$tmp/ort"
tar -xzf "$runtime_archive" -C "$tmp/ort"
runtime_file="$(find "$tmp/ort" \( -type f -o -type l \) -name "$runtime_library" -print -quit)"
if [[ -z "$runtime_file" ]]; then
    echo "Runtime archive does not contain $runtime_library." >&2
    exit 1
fi
libdir="$(dirname "$runtime_file")"
# Copy the runtime and adjacent provider support libraries portably while preserving symlinks.
for candidate in "$libdir"/$runtime_glob; do
    [[ -e "$candidate" || -L "$candidate" ]] || continue
    cp -pP "$candidate" "$install_root/runtime/"
done
if [[ ! -e "$install_root/runtime/$runtime_library" ]]; then
    echo "Could not install the expected runtime library: $runtime_library" >&2
    exit 1
fi

# Keep the exact upstream license and dependency notices beside the separately installed runtime.
for notice in LICENSE ThirdPartyNotices.txt; do
    source_notice="$(find "$tmp/ort" -type f -name "$notice" -print -quit)"
    if [[ -n "$source_notice" ]]; then
        target_notice="$install_root/runtime/ORT-$notice"
        if [[ ! -e "$target_notice" ]]; then cp "$source_notice" "$target_notice"; fi
    else
        echo "Warning: the runtime archive contained no $notice; review upstream notices." >&2
    fi
done

fetch_model() {
    local filename="$1" blob="$2" expected="$3" output="$tmp/$1" destination="$install_root/models/$1"
    if [[ -e "$destination" ]]; then
        verify_file "$destination" "$expected"
        cp "$destination" "$output"
        echo "Verified existing $filename"
        return
    fi
    curl --fail --location --retry 3 --silent --show-error \
        -H 'Accept: application/vnd.github.raw+json' -H 'User-Agent: AiBgRemover' \
        "https://api.github.com/repos/yformer/EfficientSAM/git/blobs/$blob" \
        --output "$output"
    verify_file "$output" "$expected"
}

fetch_model 'efficientsam_ti_encoder.onnx' "$ENCODER_BLOB" "$ENCODER_SHA"
fetch_model 'efficientsam_ti_decoder.onnx' "$DECODER_BLOB" "$DECODER_SHA"
# Install only after both model downloads have passed checksum validation.
cp "$tmp/efficientsam_ti_encoder.onnx" "$install_root/models/efficientsam_ti_encoder.onnx"
cp "$tmp/efficientsam_ti_decoder.onnx" "$install_root/models/efficientsam_ti_decoder.onnx"

echo "Runtime, upstream notices, and EfficientSAM models are ready in: $install_root"
echo 'Restart DaVinci Resolve before testing the AI box selector.'
