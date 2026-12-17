#!/usr/bin/env bash
# Runs once when the codespace is created: installs Godot (headless) and
# builds the import cache.
set -euo pipefail
GODOT_VERSION=4.5.1
BIN="$HOME/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64"
if [ ! -x "$BIN" ]; then
  sudo apt-get update -qq && sudo apt-get install -y -qq unzip libfontconfig1 >/dev/null
  mkdir -p "$HOME/godot"
  curl -fsSL -o /tmp/godot.zip "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip"
  unzip -q -o /tmp/godot.zip -d "$HOME/godot" && rm /tmp/godot.zip
fi
sudo ln -sf "$BIN" /usr/local/bin/godot
cd "$(dirname "$0")/../.."
godot --headless --path . --import >/dev/null 2>&1 || true
echo "Godot ready: $(godot --version)"
