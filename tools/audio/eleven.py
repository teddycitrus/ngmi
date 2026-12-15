"""ElevenLabs client for the game's audio: voices, sound effects, music.

Reads ELEVENLABS_API_KEY from the project root .env. Standard library only.

Usage:
  python -I -X utf8 tools/audio/eleven.py voices                 list account voices
  python -I -X utf8 tools/audio/eleven.py batch manifest.json    render every missing entry

A manifest is a JSON list of entries. Each entry has an "id" (the output file
name, without extension) and a "kind":
  {"id": "...", "kind": "tts", "voice": "<voice_id>", "text": "...",
   "model": "eleven_v3", "stability": 0.5, "style": 0.3}
  {"id": "...", "kind": "sfx", "text": "...", "seconds": 2.5, "loop": false,
   "influence": 0.5}
  {"id": "...", "kind": "music", "text": "...", "seconds": 90}
Files land in tools/audio/out/<id>.mp3 and existing files are skipped, so a
batch can be re-run after edits without paying twice.
"""

import json
import os
import sys
import time
import urllib.error
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "tools", "audio", "out")
API = "https://api.elevenlabs.io"


def api_key() -> str:
    with open(os.path.join(ROOT, ".env"), encoding="utf-8") as f:
        for line in f:
            if line.startswith("ELEVENLABS_API_KEY="):
                return line.split("=", 1)[1].strip().strip('"')
    sys.exit("ELEVENLABS_API_KEY missing from .env")


def request(method: str, path: str, body=None, raw=False):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(API + path, data=data, method=method)
    req.add_header("xi-api-key", api_key())
    if data is not None:
        req.add_header("Content-Type", "application/json")
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=300) as resp:
                payload = resp.read()
                return payload if raw else json.loads(payload)
        except urllib.error.HTTPError as e:
            msg = e.read().decode(errors="replace")[:400]
            if e.code in (429, 500, 502, 503) and attempt < 3:
                time.sleep(4 * (attempt + 1))
                continue
            raise RuntimeError(f"{method} {path} -> {e.code}: {msg}") from None
    raise RuntimeError("unreachable")


def render(entry: dict) -> bytes:
    kind = entry["kind"]
    if kind == "tts":
        body = {
            "text": entry["text"],
            "model_id": entry.get("model", "eleven_v3"),
            "voice_settings": {
                "stability": entry.get("stability", 0.5),
                "similarity_boost": entry.get("similarity", 0.8),
                "style": entry.get("style", 0.0),
                "use_speaker_boost": True,
            },
        }
        path = f"/v1/text-to-speech/{entry['voice']}?output_format=mp3_44100_128"
        return request("POST", path, body, raw=True)
    if kind == "sfx":
        body = {
            "text": entry["text"],
            "prompt_influence": entry.get("influence", 0.5),
            "model_id": "eleven_text_to_sound_v2",
        }
        if "seconds" in entry:
            body["duration_seconds"] = entry["seconds"]
        if entry.get("loop"):
            body["loop"] = True
        return request("POST", "/v1/sound-generation?output_format=mp3_44100_128", body, raw=True)
    if kind == "music":
        body = {"prompt": entry["text"], "music_length_ms": int(entry["seconds"] * 1000)}
        if entry.get("instrumental", True):
            body["force_instrumental"] = True
        return request("POST", "/v1/music?output_format=mp3_44100_128", body, raw=True)
    raise ValueError(f"unknown kind {kind}")


def batch(manifest_path: str) -> None:
    os.makedirs(OUT, exist_ok=True)
    with open(manifest_path, encoding="utf-8") as f:
        entries = json.load(f)
    done = skipped = failed = 0
    for entry in entries:
        dest = os.path.join(OUT, entry["id"] + ".mp3")
        if os.path.exists(dest):
            skipped += 1
            continue
        try:
            audio = render(entry)
        except Exception as e:  # keep going; report at the end
            print(f"FAIL {entry['id']}: {e}")
            failed += 1
            continue
        with open(dest, "wb") as f:
            f.write(audio)
        done += 1
        print(f"ok   {entry['id']} ({len(audio) // 1024} KB)")
    print(f"rendered {done}, skipped {skipped}, failed {failed}")


def voices() -> None:
    for v in request("GET", "/v1/voices")["voices"]:
        labels = v.get("labels") or {}
        print(v["voice_id"], v["name"], labels.get("gender", ""), labels.get("age", ""),
              labels.get("accent", ""), labels.get("descriptive", labels.get("description", "")))


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "voices":
        voices()
    elif cmd == "batch" and len(sys.argv) > 2:
        batch(sys.argv[2])
    else:
        print(__doc__)
