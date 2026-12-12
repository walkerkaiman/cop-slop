"""Bake the shared radio host. Requires edge-tts 7.3.1 and ffmpeg. No runtime network."""

from pathlib import Path
import json
import subprocess
import tempfile
import time

BASE = Path(__file__).resolve().parents[1] / "data/commentary"
DEST = BASE / "audio/host"
VOICE = "en-US-GuyNeural"


def lines(city):
    return {
        k: v["lines"]
        for k, v in json.loads((BASE / f"{city}.json").read_text())["events"].items()
        if v["channel"] == "host"
    }


def render(line, target):
    with tempfile.TemporaryDirectory() as tmp:
        raw = Path(tmp) / "host.mp3"
        for retry in range(4):
            try:
                subprocess.run(
                    [
                        "edge-tts",
                        "--voice",
                        VOICE,
                        "--rate=+7%",
                        "--pitch=-8Hz",
                        "--text",
                        line,
                        "--write-media",
                        raw,
                    ],
                    check=True,
                    timeout=22,
                )
                break
            except (subprocess.TimeoutExpired, subprocess.CalledProcessError):
                if retry == 3:
                    raise
                time.sleep(2**retry)
        # Broadcast presence and dynamics without the telephone-band effect.
        subprocess.run(
            [
                "ffmpeg",
                "-loglevel",
                "error",
                "-y",
                "-i",
                raw,
                "-af",
                "highpass=f=85,equalizer=f=3000:t=q:w=1.2:g=2.4,acompressor=threshold=0.13:ratio=3:attack=8:release=100,loudnorm=I=-14:TP=-1.8:LRA=6",
                "-ar",
                "24000",
                "-ac",
                "1",
                "-c:a",
                "libvorbis",
                "-q:a",
                "5",
                target,
            ],
            check=True,
        )


def main():
    scripts = lines("synth")
    if lines("tampa") != scripts:
        raise ValueError("Keep both host catalogs in sync")
    DEST.mkdir(parents=True, exist_ok=True)
    for event, pool in scripts.items():
        for i, line in enumerate(pool):
            path = DEST / f"{event}.{i}.ogg"
            render(line, path)
            print(path.name, flush=True)


if __name__ == "__main__":
    main()
