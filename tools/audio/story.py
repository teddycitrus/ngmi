"""Build the story pass voice manifest: manifests/vo_story.json.

  python -X utf8 tools/audio/story.py

Lines that tie the evening to the NimbusCloud plot (Jordan is the Nimbus
rep). Captions must match the game's text exactly. These clips pack into
their own sheet (pack.py: vo_story) so earlier sheets keep their asset ids.
"""

import json
import os
import re

from build_voice_manifest import line_id

HERE = os.path.dirname(os.path.abspath(__file__))
VOICES = json.load(open(os.path.join(HERE, "manifests", "voices.json")))

# (speaker, caption, spoken text or None, stability, group)
LINES = [
    # Jordan, the NimbusCloud rep (shared/NPCConfig npc_sponsor_jordan)
    ("jordan", "Hey there! Jordan, NimbusCloud. We're powering tonight. Stuck on anything? Nimbus can finish it for you.",
     "[upbeat] Hey there! Jordan, NimbusCloud. We're powering tonight. Stuck on anything? Nimbus can finish it for you.", 0.45, "dialogue"),
    ("jordan", "It writes code. It's been at every hackathon this year, reading every commit. Tonight it's learning from all of you.",
     "[proud] It writes code. It's been at every hackathon this year, reading every commit. [softer] Tonight it's learning from all of you.", 0.45, "dialogue"),
    ("jordan", "You agreed to it when you joined the Wi-Fi. *corporate smile* Totally standard.",
     "You agreed to it when you joined the Wi-Fi. [forced laugh] Totally standard.", 0.45, "dialogue"),
    ("jordan", "Ask me about Nimbus!", "[cheerful] Ask me about Nimbus!", 0.5, "bark"),
    ("jordan", "Nimbus never sleeps. Lucky thing.", None, 0.5, "bark"),
    ("jordan", "Free compute all night. Just say yes.", None, 0.5, "bark"),
]


def main() -> None:
    vo = []
    for speaker, caption, text, stab, group in LINES:
        spoken = text or re.sub(r"\*([^*]+)\*", r"[\1]", caption)
        vo.append({"id": line_id(speaker, caption), "kind": "tts", "voice": VOICES[speaker], "speaker": speaker,
                   "caption": caption, "group": group, "text": spoken, "stability": stab})
    path = os.path.join(HERE, "manifests", "vo_story.json")
    json.dump(vo, open(path, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    print(f"vo_story: {len(vo)} entries")


if __name__ == "__main__":
    main()
