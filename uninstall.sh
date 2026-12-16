#!/usr/bin/env bash
set -Eeuo pipefail
HOME_DIR="$(getent passwd "$(id -u)" | cut -d: -f6)"
HOME_DIR="${HOME_DIR:-$HOME}"
PANEL_DIR="${SOUND_PANEL_DIR:-$HOME_DIR/sound-panel}"
CONFIG_DIR="${KLIPPER_CONFIG_DIR:-$HOME_DIR/printer_data/config}"
PRINTER_CFG="$CONFIG_DIR/printer.cfg"

cat <<EOF
This removes the Mainsail Sound Panel integration, but preserves your sounds
and settings in $PANEL_DIR.
EOF
read -r -p "Continue? [y/N] " answer
[[ "$answer" =~ ^[Yy]$ ]] || exit 0

if [[ -f "$PRINTER_CFG.sound-panel.bak" ]]; then
  cp -a "$PRINTER_CFG.sound-panel.bak" "$PRINTER_CFG"
  echo "Restored printer.cfg backup."
else
  sed -i '\|^\[include sound-panel.cfg\]$|d' "$PRINTER_CFG" 2>/dev/null || true
fi
rm -f "$CONFIG_DIR/sound-panel.cfg" "$CONFIG_DIR/sound-panel-shell.cfg"
if [[ -L "$CONFIG_DIR/sound_settings.json" && "$(readlink -f "$CONFIG_DIR/sound_settings.json")" == "$PANEL_DIR/sound_settings.json" ]]; then
  rm "$CONFIG_DIR/sound_settings.json"
fi

# Remove the injected script and alias only when they still point to this installation.
if command -v nginx >/dev/null 2>&1; then
  sudo python3 - "$PANEL_DIR" <<'PY'
import pathlib, re, subprocess, sys
panel = sys.argv[1]
try:
    dump = subprocess.check_output(["nginx", "-T"], stderr=subprocess.DEVNULL, text=True)
except Exception:
    raise SystemExit(0)
files = re.findall(r"^# configuration file (.+):$", dump, re.M)
for name in files:
    p = pathlib.Path(name)
    if not p.is_file(): continue
    text = p.read_text(errors="replace")
    pattern = r"\s*location /sound-panel/ \{\s*alias " + re.escape(panel) + r"/;\s*default_type application/javascript;\s*\}\s*"
    updated = re.sub(pattern, "\n", text)
    if updated != text: p.write_text(updated)
PY
  sudo nginx -t && sudo systemctl reload nginx || true
fi

# Remove the injected script from the active Mainsail document root, wherever it lives.
if command -v nginx >/dev/null 2>&1; then
  ROOT_PATH="$(sudo nginx -T 2>/dev/null | awk '$1=="root" {gsub(";", "", $2); if ($2 ~ /^\//) {print $2; exit}}')"
  if [[ -n "$ROOT_PATH" && -f "$ROOT_PATH/index.html" ]]; then
    sudo sed -i '\|<script src="/sound-panel/sound-panel.js?v=1"></script>|d' "$ROOT_PATH/index.html"
  fi
fi

echo "Integration removed. Your files remain in $PANEL_DIR."
