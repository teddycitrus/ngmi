"""Build the plain-language voice manifest: manifests/vo_keynote.json.

  python -X utf8 tools/audio/keynote.py

The keynote and the few lines that teach the goal, written for players who
have never coded. Captions must match the game's text exactly. These clips
pack into their own small sheet (pack.py: vo_keynote) so the opening can load
all of it before the first line.
"""

import json
import os

from build_voice_manifest import line_id

HERE = os.path.dirname(os.path.abspath(__file__))
VOICES = json.load(open(os.path.join(HERE, "manifests", "voices.json")))

# (speaker, caption, spoken text or None, stability, group)
LINES = [
    # Sarah's keynote (server/OpeningSequence ORG_LINES)
    ("sarah", "Welcome to VesperHacks! Tonight you build an app, and at six A.M. you show it off.",
     "[enthusiastic] Welcome to VesperHacks! Tonight you build an app, and at six A.M. you show it off.", 0.5, "opening"),
    ("sarah", "Your desk has a glowing marker over it. Go there and type the code on the screen.", None, 0.5, "opening"),
    ("sarah", "Finish five parts of your app before six A.M., then bring it back to this stage.", None, 0.5, "opening"),
    ("sarah", "Stuck? Ask a mentor. There's one on every floor.", None, 0.5, "opening"),
    ("sarah", "Hold Shift to run. Just watch your energy bar.", None, 0.5, "opening"),
    ("sarah", "And a huge thank you to our sponsor, NimbusCloud. Their AI is helping every team tonight.",
     "[cheerful] And a huge thank you to our sponsor, NimbusCloud. Their AI is helping every team tonight.", 0.5, "opening"),
    ("sarah", "That's it! Demos are at six. Now go build something. Good luck, everyone!",
     "[warm] That's it! Demos are at six. Now go build something. [excited] Good luck, everyone!", 0.5, "opening"),
    # PA lines that teach the goal (client/NightCinematics, client/CodingGameUI)
    ("sarah", "Keep coding, and stay at your desks.", None, 0.5, "pa"),
    ("sarah", "Nice work! That's all you can code for now. The next part unlocks at midnight.", None, 0.5, "pa"),
    ("sarah", "Your app is done! Get to the auditorium before six.",
     "[excited] Your app is done! Get to the auditorium before six.", 0.5, "pa"),
    ("sarah", "We've lost power. Fix the power panels in the supply rooms on every floor.",
     "[nervous] We've lost power. Fix the power panels in the supply rooms on every floor.", 0.5, "pa"),
    # Jordan's pitch (shared/NPCConfig npc_sponsor_jordan)
    ("jordan", "It writes code. It's been at every hackathon this year, reading everyone's code. Tonight it's learning from all of you.",
     "[proud] It writes code. It's been at every hackathon this year, reading everyone's code. [softer] Tonight it's learning from all of you.", 0.45, "dialogue"),
]


def main() -> None:
    vo = []
    for speaker, caption, text, stab, group in LINES:
        vo.append({"id": line_id(speaker, caption), "kind": "tts", "voice": VOICES[speaker], "speaker": speaker,
                   "caption": caption, "group": group, "text": text or caption, "stability": stab})
    path = os.path.join(HERE, "manifests", "vo_keynote.json")
    json.dump(vo, open(path, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    print(f"vo_keynote: {len(vo)} entries")


if __name__ == "__main__":
    main()
