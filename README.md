# Mainsail Sound Panel

A small floating volume/mute panel for Mainsail, backed by a Klipper shell
command and ALSA. It is designed for Raspberry Pi / Debian hosts and works
with HDMI audio devices such as the BTT HDMI5's onboard buzzer/audio output.

The frontend is the same `sound-panel.js` used in the original working setup.
No sound recordings are included: supply your own WAV files.

## Features

- Floating Mainsail volume slider and mute toggle.
- Persistent volume setting shared with Moonraker.
- Logarithmic volume attenuation in the ALSA player.
- `SOUND_TEST`, `SOUND_COMPLETE`, `SOUND_ERROR`, `SOUND_VOLUME`,
  `SOUND_MUTE`, `SOUND_UNMUTE`, and `SOUND_STATUS` Klipper macros.
- Nginx serves the panel from `/sound-panel/`; it does not copy frontend files
  into the Mainsail web root.
- Installer detects the Linux home directory and backs up files it edits.

## Requirements

- Mainsail served by Nginx, with a readable `index.html`.
- Klipper config at `~/printer_data/config` (or set `KLIPPER_CONFIG_DIR`).
- Python 3 and ALSA `aplay` (`alsa-utils`).
- Klipper's `gcode_shell_command.py` extension installed and loaded.
- A working ALSA output device.

## Install

After creating this repository on GitHub, replace `YOUR_GITHUB_USERNAME` in
`install.sh` with your GitHub username (or set `SOUND_PANEL_REPO_URL` when
running the installer). Then run this on the printer:

```bash
curl -fsSL https://raw.githubusercontent.com/YOUR_GITHUB_USERNAME/mainsail-sound-panel/main/install.sh | bash
```

The installer:

1. Detects the current Linux user's home directory.
2. Installs the project to `~/sound-panel` (or `SOUND_PANEL_DIR`).
3. Creates a Moonraker-readable symlink for `sound_settings.json` only if that
   destination is unused.
4. Adds separate Klipper include files and adds one include line to
   `printer.cfg` (with a backup).
5. Adds an Nginx alias and a script reference to Mainsail (with backups).
6. Tests and reloads Nginx.

It refuses to overwrite an existing `~/sound-panel` directory, unrelated
settings file, or conflicting sound macros. Review installer output if it
stops part-way through; the `.sound-panel.bak` files are retained for recovery.

For a local checkout, run `./install.sh --local` from the repository directory.
If your paths differ, set `KLIPPER_CONFIG_DIR` and/or `SOUND_PANEL_DIR` first.

## Add sounds

Put your own files in `~/sound-panel/sounds/`:

| Filename | Used for |
|---|---|
| `complete_48k.wav` | `SOUND_COMPLETE` / `SOUND_TEST` |
| `error_48k.wav` | `SOUND_ERROR` |

Use uncompressed, 16-bit PCM WAV. 48 kHz stereo is recommended. The player
accepts other sample rates and channel counts supported by ALSA. Sound files
are intentionally not included in this repository.

## Configure ALSA device

Edit `~/sound-panel/sound-panel.conf`:

```ini
ALSA_DEVICE=hdmi:CARD=vc4hdmi1,DEV=0
```

Find available devices with `aplay -L`. You can override the config setting
for one invocation with `SOUND_PANEL_ALSA_DEVICE`.

## Use

After installation, restart Klipper from Mainsail. Test with:

```text
SOUND_TEST
SOUND_ERROR
SOUND_VOLUME VOLUME=35
SOUND_MUTE
SOUND_UNMUTE
SOUND_STATUS
```

The panel appears as a floating button in Mainsail. It can also be opened from
Android or another browser on the same network.

## Uninstall

Run `./uninstall.sh` from the checkout, or download it from this repository
and run it locally. It removes the integration while preserving your sounds
and settings in `~/sound-panel`. The script offers to restore the saved
`printer.cfg` backup.

## Klipper crash alerts

These macros play while Klipper is running. They cannot play a sound after
Klipper itself has crashed, because Klipper is then unable to execute a macro.
A true crash alert requires a separate host-side systemd monitor; it is not
part of this panel installer yet.

## License

This project is licensed under the **PolyForm Noncommercial License 1.0.0**. You may use, modify, and redistribute it for permitted noncommercial purposes, provided you preserve the required copyright and license notices. Commercial use is not permitted without separate permission. See [LICENSE](LICENSE) for the full terms.

This is source-available software, not an OSI-approved open-source license.
