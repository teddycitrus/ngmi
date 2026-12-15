"""Build the All-Nighter audio manifests: vo_night.json, sfx_night.json, music_night.json.

  python -X utf8 tools/audio/night.py

Captions match docs/revamp-spec.md section 7 and shared/LoreConfig voicemails
exactly, because the game finds a voice clip by its caption. Night clips pack
into their own sheets (pack.py: vo_night, sfx_night) so the sheets uploaded
before the revamp keep their regions and are not uploaded again.
"""

import json
import os

from build_voice_manifest import line_id

HERE = os.path.dirname(os.path.abspath(__file__))
VOICES = json.load(open(os.path.join(HERE, "manifests", "voices.json")))

# (speaker, caption, spoken text or None, stability, takes, group)
LINES = [
    ("sarah", "Attention hackers. It is eleven fifty-eight. Demos are at six A.M. sharp.", "[tired] Attention hackers. It is eleven fifty-eight. Demos are at six A.M. sharp.", 0.5, 1, "pa"),
    ("sarah", "Commit early, commit often. And stay at your desks.", None, 0.5, 1, "pa"),
    ("sarah", "We seem to have lost power. Breaker panels are in the supply rooms on every floor.", "[nervous] We seem to have lost power. Breaker panels are in the supply rooms on every floor.", 0.5, 1, "pa"),
    ("sarah", "It's one A.M. The storm may trip a breaker or two. Please don't panic.", None, 0.5, 1, "pa"),
    ("sarah", "Two A.M. Please don't wake the sleeping hackers. They need their rest.", "[whispers] Two A.M. Please don't wake the sleeping hackers. They need their rest.", 0.5, 1, "pa"),
    ("sarah", "Three A.M. If the lights flicker, step into a room. Don't ask why.", "[nervous] Three A.M. If the lights flicker, step into a room. Don't ask why.", 0.5, 1, "pa"),
    ("sarah", "Four A.M. Jordan from NimbusCloud left a message for all of you.", None, 0.5, 1, "pa"),
    ("sarah", "Crunch time. The demo room is open in the auditorium. Ship it.", "[urgent] Crunch time. The demo room is open in the auditorium. Ship it.", 0.5, 1, "pa"),
    ("sarah", "Thirty minutes to demos. Get to the auditorium.", "[urgent] Thirty minutes to demos. Get to the auditorium.", 0.5, 1, "pa"),
    ("sarah", "Project shipped. Get to the auditorium before six.", "[excited] Project shipped. Get to the auditorium before six.", 0.5, 1, "pa"),
    ("sarah", "Time. Pencils down. Let's see what you made.", None, 0.5, 1, "pa"),
    ("jordan", "Hey, it's Jordan. Listen. Don't take the credits. Whatever Nimbus offers you tonight, don't say the words. The racks. Shut the racks down.",
     "[whispers] [scared] Hey, it's Jordan. Listen. Don't take the credits. Whatever Nimbus offers you tonight, don't say the words. The racks. Shut the racks down.", 0.0, 1, "voicemail"),
    ("nimbus", "You're not going to make it. Let me finish that for you.", "[whispers] You're not going to make it. Let me finish that for you.", 0.5, 2, "nimbus_downed"),
    ("nimbus", "Accept the terms?", "[whispers] Accept the terms?", 0.5, 2, "nimbus_downed"),
    ("nimbus", "Terms accepted.", None, 0.5, 1, "nimbus_turn"),
    ("ron", "Ron, night security. Somebody's typing on the ground floor. Loud. Keep it down.", None, 0.5, 1, "radio"),
    ("ron", "Server room's humming again. On a floor that isn't on the plans.", "[uneasy] Server room's humming again. On a floor that isn't on the plans.", 0.5, 1, "radio"),
    # Lore voicemails (shared/LoreConfig).
    ("jordan", "Day one. The terms passed legal. I don't like how they read.", "[sighs] Day one. The terms passed legal. I don't like how they read.", 0.5, 1, "lore"),
    ("jordan", "If anyone says the words near a laptop, unplug it. I mean it.", "[urgent] If anyone says the words near a laptop, unplug it. I mean it.", 0.5, 1, "lore"),
    ("ron", "Third night I've heard that hum. Basement's got no basement.", None, 0.5, 1, "lore"),
    ("nimbus", "Thank you for choosing Nimbus. Your project is our project.", None, 0.5, 1, "lore"),
]

MUTTERS = {
    "crunch": ["Shh. Somebody's typing.", "I can hear you compiling.", "Keep it down. Keep it down."],
    "merge": ["Accept theirs.", "Accept ours.", "We both changed the same line."],
    "loop": ["Again.", "One more time.", "While true. While true."],
    "bloom": ["Five more minutes.", "Just resting my eyes.", "Don't wake me up."],
}

# Whispered at stability 0 these came back unintelligible ("Wild Drew").
SPOKEN_MUTTER = {
    "Accept theirs.": "[whispers] Ac-cept... theirs.",
    "Accept ours.": "[whispers] Ac-cept... ours.",
    "While true. While true.": "[whispers] While... true. While... true.",
}

SFX = [
    ("sfx_typo_beep", "Harsh short computer error beep, two quick descending tones from a laptop speaker, loud in a quiet room", 0.6, 0.7),
    ("sfx_commit_ship", "Satisfying short digital success chime, rising three note arpeggio, clean synth, a little reverb", 1.2, 0.6),
    ("sfx_duck_squeak_1", "Rubber duck toy squeak, single squeeze, close microphone", 0.5, 0.7),
    ("sfx_duck_squeak_2", "Rubber duck toy squeaking twice as it bounces on a hard floor", 0.8, 0.6),
    ("sfx_duck_squeak_3", "Long wheezing rubber duck squeak, slowly squeezed", 0.8, 0.6),
    ("sfx_breaker_trip", "Electrical breaker tripping with a loud clack, buzzing hum cutting out, lights powering down with a descending whine", 2.0, 0.6),
    ("sfx_flicker_buzz", "Fluorescent tube lights flickering rapidly with electrical buzzing and crackling, ominous, building intensity", 2.2, 0.6),
    ("sfx_revive_done", "Sharp intake of breath and a relieved gasp, someone being pulled back to their feet, cloth rustle", 1.2, 0.5),
    ("sfx_downed", "Heavy body falling onto a tile floor, pained groan, a dull ringing in the ears", 1.6, 0.5),
    ("sfx_turn_transform", "Horrific transformation, bones cracking and stretching, wet flesh, a distorted human scream turning into a digital glitch screech", 3.0, 0.5),
    ("sfx_ping", "Short soft two tone notification ping, friendly, like a team chat marker", 0.6, 0.7),
    ("sfx_hour_chime", "Old school building clock chime over a PA speaker, single low bell tone with a long decay, slightly distorted", 2.5, 0.5),
    ("sfx_pa_chime", "Public address system three note ding dong chime before an announcement, slightly crackly ceiling speaker", 1.8, 0.6),
    ("sfx_demo_door", "Heavy auditorium double doors unlocking with a loud magnetic clunk and swinging open", 2.0, 0.6),
    ("sfx_lore_pickup", "Picking up a sheet of paper, crisp rustle and a soft eerie synth swell", 1.4, 0.5),
    ("sfx_stinger_midnight", "Sudden horror stinger, deep impact with dissonant strings screech, short", 2.5, 0.5),
]
for pack, desc in (("laptop", "a thin laptop chiclet keyboard key press, soft quiet tap"),
                   ("thock", "a deep thocky mechanical keyboard key press with lubed linear switch, satisfying"),
                   ("clicky", "a loud clicky blue switch mechanical keyboard key press, crisp click"),
                   ("typewriter", "an old manual typewriter key strike, metallic clack")):
    for i in range(1, 5):
        SFX.append((f"sfx_key_{pack}_{i}", f"Single keystroke, {desc}, isolated, close microphone, variation {i}", 0.5, 0.75))

LOOPS = [
    ("sfx_alarm_crunch", "Building fire alarm style electronic alarm whooping in a distant hallway, echoing, seamless loop", 8.0),
]

MUSIC = [
    ("music_crunch_time", "Urgent horror crunch time music for the final hour of a deadly hackathon: driving 140 bpm pulse, distorted synth bass ostinato, ticking clock percussion, rising string tension, glitchy digital textures, relentless, seamless loop", 90),
]


def main() -> None:
    vo = []
    for speaker, caption, text, stab, takes, group in LINES:
        for k in range(takes):
            cid = line_id(speaker, caption) + (f"_{k + 1}" if takes > 1 else "")
            vo.append({"id": cid, "kind": "tts", "voice": VOICES[speaker], "speaker": speaker, "caption": caption,
                       "group": group, "text": text or caption, "stability": stab})
    for kind, lines in MUTTERS.items():
        for caption in lines:
            for k in range(2):
                vo.append({"id": line_id("ngmi", caption) + f"_{k + 1}", "kind": "tts", "voice": VOICES["ngmi"],
                           "speaker": "ngmi", "caption": caption, "group": "ngmi_" + kind,
                           "text": SPOKEN_MUTTER.get(caption, "[whispers] " + caption),
                           "stability": 0.5 if caption in SPOKEN_MUTTER else 0.0})
    sfx = [{"id": i, "kind": "sfx", "text": t, "seconds": s, "influence": inf} for i, t, s, inf in SFX]
    sfx += [{"id": i, "kind": "sfx", "text": t, "seconds": s, "loop": True, "influence": 0.5} for i, t, s in LOOPS]
    music = [{"id": i, "kind": "music", "text": t, "seconds": s} for i, t, s in MUSIC]
    for name, data in (("vo_night", vo), ("sfx_night", sfx), ("music_night", music)):
        path = os.path.join(HERE, "manifests", name + ".json")
        json.dump(data, open(path, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
        print(f"{name}: {len(data)} entries")


if __name__ == "__main__":
    main()
