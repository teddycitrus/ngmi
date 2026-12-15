"""Build the evening act's voice manifest: manifests/vo_evening.json.

  python -X utf8 tools/audio/evening.py

The evening runs 9 PM to midnight before the night (docs/revamp-spec.md
section 1): Sarah's keynote, PA lines, Ron's radio, the Nimbus ad, and the
NPC dialogue rewritten for a one-night hackathon. Captions must match the
game's text exactly, because the game finds a voice clip by its caption.
These clips pack into their own sheet (pack.py: vo_evening) so every sheet
uploaded before keeps its regions and asset id.
"""

import json
import os
import re

from build_voice_manifest import line_id

HERE = os.path.dirname(os.path.abspath(__file__))
VOICES = json.load(open(os.path.join(HERE, "manifests", "voices.json")))

# (speaker, caption, spoken text or None, stability, group)
LINES = [
    # Keynote (server/OpeningSequence ORG_LINES). Lines 4 and 5 reuse the
    # clips recorded for the old opening, so they are not here.
    ("sarah", "Welcome to VesperHacks! One night, one demo, no sleep.",
     "[enthusiastic] Welcome to VesperHacks! One night, one demo, no sleep.", 0.5, "opening"),
    ("sarah", "Your team's desk has a glowing marker over it. Find it and start building.", None, 0.5, "opening"),
    ("sarah", "Ship five commits before six A.M., then bring your demo to this stage.", None, 0.5, "opening"),
    ("sarah", "And a huge thank you to our sponsor, NimbusCloud. Free compute for every team, all night long.",
     "[cheerful] And a huge thank you to our sponsor, NimbusCloud. Free compute for every team, all night long.", 0.5, "opening"),
    ("sarah", "That is everything. Demos are at six. Now go build something. Good luck, hackers!",
     "[enthusiastic] That is everything. Demos are at six. Now go build something. Good luck, hackers!", 0.5, "opening"),
    # Evening PA (client/NightCinematics EVENING_BEATS)
    ("sarah", "Welcome back, hackers. Same rules as always. Demos at six. Find your desk.",
     "[tired] Welcome back, hackers. Same rules as always. Demos at six. Find your desk.", 0.5, "pa"),
    ("sarah", "Pizza has arrived on the second floor. One slice each, please.",
     "[cheerful] Pizza has arrived on the second floor. One slice each, please.", 0.5, "pa"),
    ("sarah", "Bit of weather rolling in tonight. Nothing to worry about. Keep building.", None, 0.5, "pa"),
    ("nimbus", "This hackathon is powered by NimbusCloud. Stuck? Just ask. Nimbus can finish it for you.", None, 0.5, "pa"),
    ("ron", "Ron, security. Front doors lock at eleven. Nobody in or out till morning.", None, 0.5, "radio"),
    ("sarah", "Hackers... please stay at your desks. It's getting late.",
     "[tired] [uneasy] Hackers... please stay at your desks. It's getting late.", 0.5, "pa"),
    ("sarah", "Main is frozen for review until midnight. Your next commit can wait.",
     "Main is frozen for review until midnight. Your next commit can wait.", 0.5, "pa"),
    # Sarah's dialogue and barks (shared/NPCConfig), now one night long
    ("sarah", "Welcome to VesperHacks! One night to build something amazing. Find your desk and get started, but maybe talk to the mentors first.",
     None, 0.5, "dialogue"),
    ("sarah", "Pace yourself. Seriously. Everyone thinks they can code straight through to six. Nobody can. Also... stay hydrated. The vending machines have some, uh, interesting options.",
     None, 0.5, "dialogue"),
    ("sarah", "Trust me. By four A.M., it's the most powerful weapon in the building. *laughs nervously* I mean... socially.",
     None, 0.5, "dialogue"),
    ("sarah", "Pace yourselves. It's a long night.", None, 0.5, "bark"),
    ("sarah", "Demos are at six A.M. Don't be late!", None, 0.5, "bark"),
]


def main() -> None:
    vo = []
    for speaker, caption, text, stab, group in LINES:
        spoken = text or re.sub(r"\*([^*]+)\*", r"[\1]", caption)
        vo.append({"id": line_id(speaker, caption), "kind": "tts", "voice": VOICES[speaker], "speaker": speaker,
                   "caption": caption, "group": group, "text": spoken, "stability": stab})
    path = os.path.join(HERE, "manifests", "vo_evening.json")
    json.dump(vo, open(path, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    print(f"vo_evening: {len(vo)} entries")


if __name__ == "__main__":
    main()
