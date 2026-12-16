#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="${SOUND_PANEL_REPO_URL:-https://github.com/YOUR_GITHUB_USERNAME/mainsail-sound-panel.git}"
if [[ -z "${BASH_SOURCE[0]:-}" || "${BASH_SOURCE[0]}" == /dev/fd/* || ! -f "${BASH_SOURCE[0]}" ]]; then
  command -v git >/dev/null || { echo "Install git first." >&2; exit 1; }
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  git clone --depth 1 "$REPO_URL" "$tmp/repo"
  exec bash "$tmp/repo/install.sh" --local
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ "${1:-}" != "--local" ]]; then
  exec bash "$SCRIPT_DIR/install.sh" --local
fi

HOME_DIR="$(getent passwd "$(id -u)" | cut -d: -f6)"
HOME_DIR="${HOME_DIR:-$HOME}"
PANEL_DIR="${SOUND_PANEL_DIR:-$HOME_DIR/sound-panel}"
CONFIG_DIR="${KLIPPER_CONFIG_DIR:-$HOME_DIR/printer_data/config}"
PRINTER_CFG="$CONFIG_DIR/printer.cfg"
NGINX_DUMP="$(sudo nginx -T 2>/dev/null)" || { echo "Could not read nginx configuration." >&2; exit 1; }

[[ -d "$CONFIG_DIR" && -f "$PRINTER_CFG" ]] || { echo "Klipper config not found at $CONFIG_DIR. Set KLIPPER_CONFIG_DIR." >&2; exit 1; }
command -v python3 >/dev/null && command -v aplay >/dev/null || { echo "python3 and alsa-utils (aplay) are required." >&2; exit 1; }

# Find the active Nginx config file and document root that contain Mainsail index.html.
readarray -t NGINX_TARGET < <(python3 - "$NGINX_DUMP" <<'PYNGINX'
import pathlib, re, sys
current = None
for line in sys.argv[1].splitlines():
    m = re.match(r"# configuration file (.+):$", line)
    if m:
        current = m.group(1)
    m = re.match(r"\s*root\s+([^;]+);", line)
    if m:
        root = pathlib.Path(m.group(1).strip())
        if (root / "index.html").is_file():
            print(root)
            print(current or "")
            raise SystemExit(0)
raise SystemExit("No Nginx root containing index.html was found")
PYNGINX
) || { echo "Could not identify Mainsail root from nginx -T." >&2; exit 1; }
MAINSAIL_ROOT="${NGINX_TARGET[0]}"
SITE_FILE="${NGINX_TARGET[1]}"
[[ -n "$MAINSAIL_ROOT" && -f "$MAINSAIL_ROOT/index.html" && -n "$SITE_FILE" && -f "$SITE_FILE" ]] || { echo "Could not identify Mainsail Nginx site and index.html." >&2; exit 1; }

if [[ -e "$PANEL_DIR" ]]; then
  if [[ "$SCRIPT_DIR" != "$PANEL_DIR" ]]; then
    echo "Install directory already exists: $PANEL_DIR" >&2
    echo "Move it aside or set SOUND_PANEL_DIR to another location; refusing to overwrite." >&2
    exit 1
  fi
else
  mkdir -p "$PANEL_DIR"
  cp -a "$SCRIPT_DIR/." "$PANEL_DIR/"
fi

# Preserve any existing custom sounds while creating the expected sounds directory.
mkdir -p "$PANEL_DIR/sounds"
for f in complete_48k.wav error_48k.wav; do
  if [[ -f "$PANEL_DIR/$f" && ! -e "$PANEL_DIR/sounds/$f" ]]; then
    cp -n "$PANEL_DIR/$f" "$PANEL_DIR/sounds/$f"
  fi
done
[[ -f "$PANEL_DIR/sound_settings.json" ]] || printf '{"volume":65,"previous_volume":65}\n' > "$PANEL_DIR/sound_settings.json"
[[ -f "$PANEL_DIR/sound-panel.conf" ]] || cp "$PANEL_DIR/sound-panel.conf.example" "$PANEL_DIR/sound-panel.conf"
chmod +x "$PANEL_DIR/scripts/sound_player.py"

# Create Moonraker-readable settings link only if the destination is unused.
SETTINGS_LINK="$CONFIG_DIR/sound_settings.json"
if [[ -L "$SETTINGS_LINK" ]]; then
  [[ "$(readlink -f "$SETTINGS_LINK")" == "$PANEL_DIR/sound_settings.json" ]] || { echo "$SETTINGS_LINK is an unrelated symlink; refusing to replace it." >&2; exit 1; }
elif [[ -e "$SETTINGS_LINK" ]]; then
  echo "$SETTINGS_LINK already exists and is not our symlink; leaving it untouched." >&2
  exit 1
else
  ln -s "$PANEL_DIR/sound_settings.json" "$SETTINGS_LINK"
fi

# Generate the Klipper shell-command include with the detected absolute path.
if [[ -e "$CONFIG_DIR/sound-panel-shell.cfg" || -e "$CONFIG_DIR/sound-panel.cfg" ]]; then
  echo "A sound-panel Klipper include already exists in $CONFIG_DIR; refusing to overwrite it." >&2
  exit 1
fi
python3 - "$PANEL_DIR/klipper/sound-panel-shell.cfg" "$CONFIG_DIR/sound-panel-shell.cfg" "$PANEL_DIR" <<'PYCFG'
from pathlib import Path
import sys
source, destination, panel_dir = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")
text = text.replace("@SOUND_PANEL_DIR@", str(panel_dir))
if "@SOUND_PANEL_DIR@" in text:
    raise SystemExit("Unresolved sound-panel path placeholder")
destination.write_text(text, encoding="utf-8")
PYCFG
cp "$PANEL_DIR/klipper/sound-panel.cfg" "$CONFIG_DIR/sound-panel.cfg"
# Keep the runtime include local to the Klipper config directory.
if ! grep -Fxq '[include sound-panel.cfg]' "$PRINTER_CFG"; then
  if grep -Eq '^\[gcode_macro SOUND_(TEST|COMPLETE|ERROR|VOLUME|MUTE|UNMUTE|STATUS)\]' "$PRINTER_CFG"; then
    echo "A SOUND_* macro already exists in printer.cfg; resolve the conflict before installing." >&2
    exit 1
  fi
  cp -a "$PRINTER_CFG" "$PRINTER_CFG.sound-panel.bak"
  printf '\n[include sound-panel.cfg]\n' >> "$PRINTER_CFG"
fi

# SITE_FILE was resolved together with MAINSAIL_ROOT above.

python3 - "$SITE_FILE" "$MAINSAIL_ROOT/index.html" "$PANEL_DIR" <<'PY'
import pathlib, re, shutil, sys
site, index, panel = map(pathlib.Path, sys.argv[1:])
site_text = site.read_text()
location = f"    location /sound-panel/ {{\n        alias {panel}/;\n        default_type application/javascript;\n    }}\n\n"
if "/sound-panel/" not in site_text:
    # Insert inside the server block before its root location.
    match = re.search(r"(?m)^\s*location\s+/\s*\{", site_text)
    if not match:
        raise SystemExit("Could not find 'location / {' in Nginx site; no Nginx changes made.")
    shutil.copy2(site, str(site) + ".sound-panel.bak")
    site_text = site_text[:match.start()] + location + site_text[match.start():]
    site.write_text(site_text)
html = index.read_text()
script = '<script src="/sound-panel/sound-panel.js?v=1"></script>'
if script not in html:
    if "</body>" not in html:
        raise SystemExit("Mainsail index.html has no </body>; refusing to inject script.")
    shutil.copy2(index, str(index) + ".sound-panel.bak")
    html = html.replace("</body>", "    " + script + "\n</body>", 1)
    index.write_text(html)
PY

if ! sudo nginx -t; then
  echo "Nginx validation failed. Restore the .sound-panel.bak files before retrying." >&2
  exit 1
fi
sudo systemctl reload nginx

echo
echo "Installed Mainsail Sound Panel at: $PANEL_DIR"
echo "Klipper config: $CONFIG_DIR/sound-panel.cfg"
echo "Add sounds to: $PANEL_DIR/sounds/"
echo "Restart Klipper from Mainsail to load the new macros."
