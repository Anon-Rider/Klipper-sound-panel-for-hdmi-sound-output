#!/usr/bin/env python3
"""Play Mainsail notification sounds through ALSA with persistent volume."""
from __future__ import annotations

import argparse
import json
import math
import os
import struct
import subprocess
import sys
import wave
from pathlib import Path

BASE = Path(__file__).resolve().parent.parent
SETTINGS = BASE / "sound_settings.json"
CONFIG = BASE / "sound-panel.conf"
SOUNDS = {
    "complete": (BASE / "sounds" / "complete_48k.wav", BASE / "complete_48k.wav"),
    "error": (BASE / "sounds" / "error_48k.wav", BASE / "error_48k.wav"),
}
DEFAULT_DEVICE = "hdmi:CARD=vc4hdmi1,DEV=0"


def read_config() -> dict[str, str]:
    values: dict[str, str] = {}
    if CONFIG.exists():
        for line in CONFIG.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                key, value = line.split("=", 1)
                values[key.strip()] = value.strip()
    return values


def device() -> str:
    return os.environ.get("SOUND_PANEL_ALSA_DEVICE") or read_config().get("ALSA_DEVICE", DEFAULT_DEVICE)


def load_settings() -> dict[str, int]:
    try:
        data = json.loads(SETTINGS.read_text(encoding="utf-8"))
        volume = max(0, min(100, int(data.get("volume", 65))))
        previous = max(1, min(100, int(data.get("previous_volume", 65))))
        return {"volume": volume, "previous_volume": previous}
    except (OSError, ValueError, TypeError, json.JSONDecodeError):
        return {"volume": 65, "previous_volume": 65}


def save_settings(data: dict[str, int]) -> None:
    temp = SETTINGS.with_suffix(".json.tmp")
    temp.write_text(json.dumps(data) + "\n", encoding="utf-8")
    temp.replace(SETTINGS)


def set_volume(value: int) -> None:
    if not 0 <= value <= 100:
        raise ValueError("Volume must be between 0 and 100")
    data = load_settings()
    if value > 0:
        data["previous_volume"] = value
    data["volume"] = value
    save_settings(data)


def resolve_sound(name: str) -> Path:
    for path in SOUNDS[name]:
        if path.is_file():
            return path
    raise FileNotFoundError(
        f"Missing {name} sound. Add a 48 kHz, 16-bit PCM WAV named "
        f"{SOUNDS[name][0].name} to {SOUNDS[name][0].parent}."
    )


def play(name: str) -> None:
    volume = load_settings()["volume"]
    if volume == 0:
        return
    path = resolve_sound(name)
    with wave.open(str(path), "rb") as wav:
        if wav.getsampwidth() != 2 or wav.getcomptype() != "NONE":
            raise ValueError(f"{path.name} must be uncompressed 16-bit PCM WAV")
        frames = bytearray(wav.readframes(wav.getnframes()))
        # Smooth logarithmic taper: 0 is mute; 100 is unity gain.
        gain = 10 ** ((-60.0 * (100 - volume) / 100.0) / 20.0)
        samples = struct.iter_unpack("<h", frames)
        scaled = bytearray()
        for (sample,) in samples:
            scaled.extend(struct.pack("<h", max(-32768, min(32767, round(sample * gain)))))
        command = ["aplay", "-q", "-D", device(), "-t", "raw", "-f", "S16_LE",
                   "-c", str(wav.getnchannels()), "-r", str(wav.getframerate())]
        subprocess.run(command, input=scaled, check=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("play"); p.add_argument("name", choices=SOUNDS)
    p = sub.add_parser("set"); p.add_argument("volume", type=int)
    sub.add_parser("mute"); sub.add_parser("unmute"); sub.add_parser("status")
    args = parser.parse_args()
    try:
        if args.command == "play":
            play(args.name)
        elif args.command == "set":
            set_volume(args.volume)
        elif args.command == "mute":
            data = load_settings()
            if data["volume"]:
                data["previous_volume"] = data["volume"]
            data["volume"] = 0
            save_settings(data)
        elif args.command == "unmute":
            data = load_settings()
            data["volume"] = data["previous_volume"] or 65
            save_settings(data)
        elif args.command == "status":
            print(json.dumps(load_settings()))
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"sound-panel: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
