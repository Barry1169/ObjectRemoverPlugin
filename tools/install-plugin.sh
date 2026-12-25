#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Install the packaged OFX bundle for the current user (no sudo/root required).
set -euo pipefail

case "$(uname -s)" in
    Linux)
        plugin_dir="${HOME:?HOME is not set}/.OFX/Plugins"
        ;;
    Darwin)
        plugin_dir="${HOME:?HOME is not set}/Library/OFX/Plugins"
        ;;
    *)
        echo 'This installer supports Linux and macOS.' >&2
        exit 1
        ;;
esac

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bundle="$script_dir/AiBgRemover.ofx.bundle"
if [[ ! -d "$bundle" ]]; then
    echo "Could not find the plugin bundle beside this script: $bundle" >&2
    exit 1
fi

if [[ -e "$plugin_dir/AiBgRemover.ofx.bundle" ]]; then
    read -r -p "Replace the existing user install at $plugin_dir/AiBgRemover.ofx.bundle? [y/N] " answer
    case "$answer" in
        y|Y|yes|YES) ;;
        *) echo 'Cancelled; the existing plugin was left unchanged.'; exit 0 ;;
    esac
fi

mkdir -p "$plugin_dir"
# The target is a fixed child of the selected OFX Plugins directory, never a user-provided path.
rm -rf "$plugin_dir/AiBgRemover.ofx.bundle"
cp -R "$bundle" "$plugin_dir/"
echo "Installed for the current user in: $plugin_dir/AiBgRemover.ofx.bundle"
echo 'Close and restart DaVinci Resolve before using the plugin.'

read -r -p 'Download the CPU runtime and EfficientSAM models now? [y/N] ' answer
case "$answer" in
    y|Y|yes|YES) "$script_dir/setup-assets.sh" ;;
    *) echo "You can download them later by running: $script_dir/setup-assets.sh" ;;
esac
