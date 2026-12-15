"""Cut single footsteps out of rendered walking clips.

  python -I -X utf8 tools/audio/slice_steps.py

For every out/walk_<surface>.mp3, finds the loud events with ffmpeg's
silencedetect and writes the best four as out/sfx_step_<surface>_<n>.mp3
(and sfx_run_tile_<n> for the running clip), each 0.45 s with a short fade.
"""

import os
import re
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")


def events(path: str, floor_db: float) -> list[tuple[float, float]]:
    r = subprocess.run(["ffmpeg", "-hide_banner", "-i", path, "-af",
                        f"silencedetect=noise={floor_db}dB:d=0.06", "-f", "null", "-"],
                       capture_output=True, text=True)
    starts = [float(x) for x in re.findall(r"silence_start: ([\d.]+)", r.stderr)]
    ends = [float(x) for x in re.findall(r"silence_end: ([\d.]+)", r.stderr)]
    # Sound runs from each silence end to the next silence start.
    spans = []
    for i, end in enumerate(ends):
        nxt = starts[i + 1] if i + 1 < len(starts) else end + 0.4
        spans.append((end, nxt))
    return spans


def peak_db(path: str) -> float:
    r = subprocess.run(["ffmpeg", "-hide_banner", "-i", path, "-af", "volumedetect", "-f", "null", "-"],
                       capture_output=True, text=True)
    m = re.search(r"max_volume: ([-\d.]+)", r.stderr)
    return float(m[1]) if m else -99.0


def main() -> None:
    for name in sorted(os.listdir(OUT)):
        if not (name.startswith("walk_") and name.endswith(".mp3")):
            continue
        surface = name[5:-4]
        src = os.path.join(OUT, name)
        floor = peak_db(src) - 22  # events are anything within 22 dB of the loudest step
        spans = [s for s in events(src, floor) if 0.04 <= s[1] - s[0] <= 0.8]
        prefix = "sfx_run_tile" if surface == "run_tile" else f"sfx_step_{surface}"
        for n, (a, _) in enumerate(spans[1:5] or spans[:4], start=1):
            dest = os.path.join(OUT, f"{prefix}_{n}.mp3")
            subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-ss", f"{max(0, a - 0.02):.3f}",
                            "-t", "0.45", "-i", src, "-af", "afade=t=out:st=0.33:d=0.12", dest], check=True)
        print(f"{surface}: {len(spans)} events, wrote {min(4, len(spans))}")


if __name__ == "__main__":
    main()
