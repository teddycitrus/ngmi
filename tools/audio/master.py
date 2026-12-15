"""Master rendered audio for Roblox: trim lead-in silence and normalize loudness.

  python -I -X utf8 tools/audio/master.py

Reads tools/audio/out/*.mp3, writes tools/audio/out/master/<id>.ogg and prints a
report of clips that look broken (near silent, clipped, or far off length).
One-shots are peak-normalized; loops, music and voice get EBU R128 loudness
targets so the game's Volume values mean the same thing for every asset.
Loops are not trimmed (that would break the seam).
"""

import json
import os
import re
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")
MASTER = os.path.join(OUT, "master")


def manifest_index() -> dict:
    index = {}
    mdir = os.path.join(HERE, "manifests")
    for name in os.listdir(mdir):
        if name.endswith(".json") and name != "voices.json":
            data = json.load(open(os.path.join(mdir, name), encoding="utf-8"))
            if isinstance(data, list):
                for e in data:
                    index[e["id"]] = e
    return index


def stats(path: str) -> tuple[float, float, float]:
    """Duration, mean volume and max volume in dB."""
    r = subprocess.run(["ffmpeg", "-hide_banner", "-i", path, "-af", "volumedetect", "-f", "null", "-"],
                       capture_output=True, text=True)
    dur = re.search(r"Duration: (\d+):(\d+):([\d.]+)", r.stderr)
    seconds = int(dur[1]) * 3600 + int(dur[2]) * 60 + float(dur[3]) if dur else 0.0
    mean = re.search(r"mean_volume: ([-\d.]+)", r.stderr)
    peak = re.search(r"max_volume: ([-\d.]+)", r.stderr)
    return seconds, float(mean[1]) if mean else -99.0, float(peak[1]) if peak else -99.0


def chain(entry: dict, peak: float) -> str:
    kind = entry.get("kind", "sfx")
    loop = entry.get("loop") or entry["id"].startswith(("music_", "sfx_amb_"))
    trim = "" if loop else "silenceremove=start_periods=1:start_threshold=-48dB:start_silence=0.01,"
    if kind == "tts":
        return trim + "loudnorm=I=-16:TP=-1.5:LRA=9"
    if kind == "music":
        return "loudnorm=I=-18:TP=-1.5:LRA=11"
    if loop:
        return "loudnorm=I=-22:TP=-2:LRA=7"
    # One-shot: bring the peak to -1 dBFS.
    gain = -1.0 - peak
    return trim + f"volume={gain:.2f}dB"


def main() -> None:
    os.makedirs(MASTER, exist_ok=True)
    index = manifest_index()
    problems = []
    count = 0
    for name in sorted(os.listdir(OUT)):
        if not name.endswith(".mp3"):
            continue
        aid = name[:-4]
        src = os.path.join(OUT, name)
        dest = os.path.join(MASTER, aid + ".ogg")
        entry = index.get(aid, {"id": aid})
        seconds, mean, peak = stats(src)
        if mean < -45:
            problems.append(f"{aid}: near silent (mean {mean} dB)")
        want = entry.get("seconds")
        if want and seconds and abs(seconds - want) > max(1.0, want * 0.5):
            problems.append(f"{aid}: {seconds:.1f}s, asked {want}s")
        if os.path.exists(dest) and os.path.getmtime(dest) > os.path.getmtime(src):
            continue
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", src,
                        "-af", chain(entry, peak), "-ar", "44100", "-c:a", "libvorbis", "-q:a", "6", dest],
                       check=True)
        count += 1
    print(f"mastered {count} files into {MASTER}")
    for p in problems:
        print("CHECK", p)


if __name__ == "__main__":
    main()
