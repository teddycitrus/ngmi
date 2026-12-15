"""Transcribe rendered voice lines and flag ones that do not match their text.

  python -I -X utf8 tools/audio/qa_transcribe.py [limit]

Uses ElevenLabs speech-to-text on out/<id>.mp3 for each tts entry in
manifests/vo.json, compares the words with the entry's text (audio tags
stripped) and prints lines whose word overlap is low, or that spoke a tag
aloud. Results are cached in out/qa.json so a re-run only checks new files.
"""

import json
import os
import re
import sys
import urllib.request
import uuid

from eleven import API, OUT, ROOT, api_key


def transcribe(path: str) -> str:
    boundary = uuid.uuid4().hex
    with open(path, "rb") as f:
        audio = f.read()
    parts = [
        f"--{boundary}\r\nContent-Disposition: form-data; name=\"model_id\"\r\n\r\nscribe_v1\r\n".encode(),
        (f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.mp3\"\r\n"
         "Content-Type: audio/mpeg\r\n\r\n").encode() + audio + b"\r\n",
        f"--{boundary}--\r\n".encode(),
    ]
    req = urllib.request.Request(API + "/v1/speech-to-text", data=b"".join(parts), method="POST")
    req.add_header("xi-api-key", api_key())
    req.add_header("Content-Type", f"multipart/form-data; boundary={boundary}")
    with urllib.request.urlopen(req, timeout=120) as resp:
        return json.loads(resp.read())["text"]


def words(text: str) -> list[str]:
    text = re.sub(r"\[[^\]]*\]", " ", text.lower())
    return re.findall(r"[a-z0-9']+", text)


def main() -> None:
    limit = int(sys.argv[1]) if len(sys.argv) > 1 else 10_000
    entries = []
    for name in ("vo.json", "vo_night.json", "vo_evening.json", "vo_story.json", "vo_keynote.json"):
        path = os.path.join(ROOT, "tools", "audio", "manifests", name)
        if os.path.exists(path):
            entries += json.load(open(path, encoding="utf-8"))
    cache_path = os.path.join(OUT, "qa.json")
    cache = json.load(open(cache_path)) if os.path.exists(cache_path) else {}
    checked = 0
    for e in entries:
        path = os.path.join(OUT, e["id"] + ".mp3")
        if e["id"] in cache or not os.path.exists(path) or checked >= limit:
            continue
        cache[e["id"]] = transcribe(path)
        checked += 1
        json.dump(cache, open(cache_path, "w"), indent=1)
    bad = 0
    for e in entries:
        heard = cache.get(e["id"])
        if heard is None:
            continue
        want, got = words(e["text"]), words(heard)
        overlap = len(set(want) & set(got)) / max(1, len(set(want)))
        tags = [t for t in re.findall(r"\[([^\]]+)\]", e["text"]) if t.split()[0].lower() in got]
        if overlap < 0.6 or tags:
            bad += 1
            print(f"CHECK {e['id']} overlap={overlap:.2f} tags_spoken={tags}\n  want: {e['text']}\n  got:  {heard}")
    print(f"transcribed {checked} new, {len(cache)} total, {bad} flagged")


if __name__ == "__main__":
    main()
