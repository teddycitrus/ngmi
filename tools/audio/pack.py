"""Pack mastered clips into audio sprite sheets for upload.

  python -I -X utf8 tools/audio/pack.py

Roblox caps audio uploads per month, so short one-shots are packed into a few
sheets: one per voice speaker and one per sound-effect family. The game plays a
clip with Sound.PlaybackRegion. Loops and music stay single files (a loop needs
its own seam). Writes out/sheets/<sheet>.ogg and manifests/sheets.json:
  {"sheets": {sheet: {"file": ..., "clips": {clip_id: [start, end]}}},
   "singles": {clip_id: file}}
"""

import json
import os
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
MASTER = os.path.join(HERE, "out", "master")
SHEETS = os.path.join(HERE, "out", "sheets")
GAP = 0.3  # seconds of silence between clips, so a region edge never bleeds

SFX_FAMILIES = {
    "steps": ("sfx_step_", "sfx_run_"),
    "ngmi": ("sfx_ngmi_", "sfx_closet_bang"),
    "power": ("sfx_panel_", "sfx_wire_", "sfx_breaker_", "sfx_power_", "sfx_light_", "sfx_rack_"),
    "items": ("sfx_spray", "sfx_can_", "sfx_wrapper", "sfx_battery_", "sfx_flashlight_", "sfx_pickup"),
    "ui": ("sfx_ui_", "sfx_quest_", "sfx_countdown_", "sfx_key_", "sfx_compile_", "sfx_project_"),
    "building": ("sfx_door_", "sfx_closet_", "sfx_elevator_ding", "sfx_elevator_doors", "sfx_thunder_"),
    "horror": ("sfx_sting_", "sfx_scream_", "sfx_body_", "sfx_player_", "sfx_death_"),
    "crowd": ("sfx_crowd_", "sfx_mic_"),
}
# Clips added with the All-Nighter (manifests/*_night.json) pack into their own
# sheets, so the sheets uploaded before keep their regions and asset ids.
NIGHT = set()
for _name in ("vo_night", "sfx_night"):
    _path = os.path.join(HERE, "manifests", _name + ".json")
    if os.path.exists(_path):
        NIGHT.update(e["id"] for e in json.load(open(_path, encoding="utf-8")))
# The evening act and the story pass pack into their own sheets too.
EVENING = set()
_path = os.path.join(HERE, "manifests", "vo_evening.json")
if os.path.exists(_path):
    EVENING.update(e["id"] for e in json.load(open(_path, encoding="utf-8")))
STORY = set()
_path = os.path.join(HERE, "manifests", "vo_story.json")
if os.path.exists(_path):
    STORY.update(e["id"] for e in json.load(open(_path, encoding="utf-8")))
KEYNOTE = set()
_path = os.path.join(HERE, "manifests", "vo_keynote.json")
if os.path.exists(_path):
    KEYNOTE.update(e["id"] for e in json.load(open(_path, encoding="utf-8")))
LOOPS = ("sfx_amb_", "sfx_typing_", "sfx_heartbeat", "sfx_breath_panic", "sfx_elevator_motor", "music_")


def duration(path: str) -> float:
    """Length of the audio a clip really holds, by decoded sample count.

    The container's reported duration runs up to 0.1 s long on some clips, and
    those errors add up along a sheet until every region lands late."""
    r = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", "44100", "-f", "s16le", "-"],
                       capture_output=True, check=True)
    return len(r.stdout) / 2 / 44100


def sheet_of(clip: str) -> str | None:
    if clip.startswith("walk_"):  # raw walking takes; slice_steps.py cuts the steps out of them
        return "skip"
    if clip.startswith(LOOPS) or clip == "sfx_alarm_crunch":
        return None
    if clip in EVENING:
        return "vo_evening"
    if clip in STORY:
        return "vo_story"
    if clip in KEYNOTE:
        return "vo_keynote"
    if clip in NIGHT:
        return "vo_night" if clip.startswith("vo_") else "sfx_night"
    if clip.startswith("vo_"):
        return "vo_" + clip.split("_")[1]
    for family, prefixes in SFX_FAMILIES.items():
        if clip.startswith(prefixes):
            return "sfx_" + family
    return "sfx_misc"


def build(sheet: str, clips: list[str]) -> dict:
    regions, inputs, labels, t = {}, [], [], 0.0
    for i, clip in enumerate(clips):
        path = os.path.join(MASTER, clip + ".ogg")
        d = duration(path)
        regions[clip] = [round(t, 4), round(t + d, 4)]
        t += d + GAP
        inputs += ["-i", path]
        labels.append(f"[{i}:a]aresample=44100,aformat=channel_layouts=stereo,apad=pad_dur={GAP}[a{i}]")
    graph = ";".join(labels) + ";" + "".join(f"[a{i}]" for i in range(len(clips))) + f"concat=n={len(clips)}:v=0:a=1[out]"
    dest = os.path.join(SHEETS, sheet + ".ogg")
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *inputs, "-filter_complex", graph,
                    "-map", "[out]", "-c:a", "libvorbis", "-q:a", "6", dest], check=True)
    return {"file": dest, "seconds": round(t, 1), "clips": regions}


def main() -> None:
    os.makedirs(SHEETS, exist_ok=True)
    groups: dict[str, list[str]] = {}
    singles = {}
    for name in sorted(os.listdir(MASTER)):
        if not name.endswith(".ogg"):
            continue
        clip = name[:-4]
        sheet = sheet_of(clip)
        if sheet == "skip":
            continue
        if sheet is None:
            singles[clip] = os.path.join(MASTER, name)
        else:
            groups.setdefault(sheet, []).append(clip)
    out = {"sheets": {}, "singles": singles}
    for sheet, clips in sorted(groups.items()):
        out["sheets"][sheet] = build(sheet, clips)
        print(f"{sheet}: {len(clips)} clips, {out['sheets'][sheet]['seconds']} s")
    print(f"{len(singles)} singles; {len(groups) + len(singles)} uploads in total")
    json.dump(out, open(os.path.join(HERE, "manifests", "sheets.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
