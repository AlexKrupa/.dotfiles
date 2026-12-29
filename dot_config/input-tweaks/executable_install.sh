#!/usr/bin/env bash
# Builds input-tweaks and installs the launchd agent that starts it at login
set -euo pipefail

cd "$(dirname "$0")"
name=input-tweaks
label=local.$name
binary=$HOME/.local/bin/$name
agent=$HOME/Library/LaunchAgents/$label.plist
domain=gui/$(id -u)

# macOS keeps the Accessibility permission across rebuilds only for a certificate signature.
# An ad-hoc signature changes with each build.
certificate="Local Code Signing"
if [[ ! -e $binary || -n $(find . -name "*.swift" -newer "$binary") ]]; then
    mkdir -p "$(dirname "$binary")"
    swiftc -O ./*.swift -o "$binary"
    codesign --force -s "$certificate" -i "$name" "$binary"
    echo "Built $binary. If macOS asks for permission, give it, then run install.sh again."
fi

mkdir -p "$(dirname "$agent")"
sed -e "s|@BINARY@|$binary|" -e "s|@LABEL@|$label|g" launch-agent.plist > "$agent"
launchctl bootout --wait "$domain/$label" 2>/dev/null || true
launchctl bootstrap "$domain" "$agent"
echo "Started $label. Log: /tmp/$label.log"
