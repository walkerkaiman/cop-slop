# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = ["numpy", "soundfile", "praat-parselmouth==0.4.7"]
# ///
"""Master directed host performances, not plain text reads. See README for direction.

uv run bake/render_host.py <directory-of-event.index.mp3-takes>
"""

import argparse
import json
from pathlib import Path
import subprocess
import tempfile
import numpy as np
import parselmouth as pm
from parselmouth.praat import call
import soundfile as sf

BASE = Path(__file__).resolve().parents[1] / "data/commentary"
DEST = BASE / "audio/host"


def lines(city):
    return {
        k: v["lines"]
        for k, v in json.loads((BASE / f"{city}.json").read_text())["events"].items()
        if v["channel"] == "host"
    }


def master(path, target):
    audio, sr = sf.read(path)
    if audio.ndim != 1 or sr != 24000:
        raise ValueError(f"Expected mono 24 kHz take: {path}")
    # Preserve breaths and consonants, but get the call on air immediately.
    voiced = np.flatnonzero(abs(audio) > 0.006)
    if not voiced.size:
        raise ValueError(f"Empty: {path}")
    audio = audio[max(0, voiced[0] - int(0.055 * sr)) : voiced[-1] + int(0.12 * sr)]
    sound = pm.Sound(audio, sr)
    f0 = sound.to_pitch(
        time_step=0.01, pitch_floor=70, pitch_ceiling=520
    ).selected_array["frequency"]
    lo, centre, hi = np.percentile(f0[f0 > 0], [10, 50, 90])
    # Open up narrow performances around their own inflection, not a uniform
    # speed/pitch shift. Limit the excursion on whoops and creaky endings.
    span = 12 * np.log2(hi / lo)
    extra = np.clip(14.6 / span - 1, 0, 0.5)
    lift = np.clip(165 / centre, 1, 1.11)
    if extra > 0.03 or lift > 1.01:
        m = call(sound, "To Manipulation", 0.01, 70, 520)
        tier = call(m, "Extract pitch tier")
        call(
            tier,
            "Formula",
            f"self * min(1.28, max(0.86, {lift} * (self/{centre})^{extra}))",
        )
        call([tier, m], "Replace pitch tier")
        audio = call(m, "Get resynthesis (overlap-add)").values[0]
    tempo = np.clip(len(audio) / sr / 4.8, 1.08, 1.24)
    chain = (
        f"highpass=f=80,atempo={tempo},equalizer=f=2700:t=q:w=1.3:g=2,"
        "acompressor=threshold=0.14:ratio=2:attack=14:release=80,loudnorm=I=-14:TP=-3:LRA=8,aresample=24000,alimiter=limit=0.76:level=0:latency=1"
    )
    subprocess.run(
        [
            "ffmpeg",
            "-v",
            "error",
            "-y",
            "-f",
            "f32le",
            "-ac",
            "1",
            "-ar",
            str(sr),
            "-i",
            "-",
            "-af",
            chain,
            "-ar",
            str(sr),
            "-c:a",
            "libvorbis",
            "-q:a",
            "5",
            target,
        ],
        input=audio.astype("<f4").tobytes(),
        check=True,
    )
    result, _ = sf.read(target)
    if not (0.6 < len(result) / sr < 6 and 0.2 < max(abs(result)) < 1):
        raise ValueError(f"Check duration or peaks: {target}")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("takes", type=Path)
    args = ap.parse_args()
    scripts = lines("synth")
    if lines("tampa") != scripts:
        raise ValueError("Keep both host catalogs in sync")
    sources = [
        args.takes / f"{event}.{i}.mp3"
        for event, pool in scripts.items()
        for i in range(len(pool))
    ]
    if missing := [str(p) for p in sources if not p.is_file()]:
        raise FileNotFoundError(missing)
    DEST.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DEST.parent) as tmp:
        for p in sources:
            master(p, Path(tmp) / (p.stem + ".ogg"))
        for f in Path(tmp).glob("*.ogg"):
            f.replace(DEST / f.name)
    print(f"{len(sources)} host performances mastered")


if __name__ == "__main__":
    main()
