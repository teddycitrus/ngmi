"""Build tools/audio/manifests/vo.json: every spoken line in the game.

  python -I -X utf8 tools/audio/build_voice_manifest.py

Lines are read from the game source where they live (NPCConfig dialogue,
barks and corruption lines, the NGMI banks in NGMIController) plus the
cutscene lines listed below. Each entry's id is vo_<speaker>_<hash of the
caption text>, so the game can find a line's audio from the caption it is
already showing. SPOKEN rewrites code-like captions into something a voice
can say; the caption on screen stays as written.
"""

import hashlib
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
VOICES = json.load(open(os.path.join(HERE, "manifests", "voices.json")))
VOICES.setdefault("hacker", "bIHbv24MWmeRgasZH58o")  # library voice "Will", the night transition hacker

NPC_SPEAKER = {
    "npc_organizer_sarah": "sarah", "npc_mentor_dev": "dev", "npc_hacker_alex": "alex",
    "npc_sponsor_jordan": "jordan", "npc_judge_grace": "grace", "npc_volunteer_max": "max",
    "npc_rival_sam": "sam", "npc_security_ron": "ron",
}
# Staff who can lead the Night 2 encounter (canMutate = false in NPCConfig).
ENCOUNTER_CAST = ["sarah", "jordan", "grace", "max", "ron"]

OPENING = [
    "Welcome to VesperHacks! Forty-eight hours, one demo, no sleep.",
    "Build your project at your assigned desk. Follow the glowing marker to find it.",
    "Code there to make progress, and ship it before the second night is over.",
    "Stuck? Mentors and judges are on every floor. Go talk to them.",
    "To move fast, hold Shift to sprint, just keep an eye on your energy bar.",
    "Raid the supply closets too. Energy bars refill your sprint, and grab the deodorant and a flashlight battery while you are at it.",
    "That is everything. Demos are Sunday. Now go build something. Good luck, hackers!",
]

ENCOUNTER = [
    ("Hey! HEY! Over here!", "[shouting] Hey! HEY! Over here!"),
    ("Oh thank god, you're okay. Something's wrong. Something's really, really wrong.",
     "[breathless] [panicked] Oh thank god, you're okay. Something's wrong. Something's really, really wrong."),
    ("Everyone's changing. Dev's eyes went red and he just... looked at me. Like he didn't know me.",
     "[whispers] [scared] Everyone's changing. Dev's eyes went red and he just... looked at me. Like he didn't know me."),
    ("Listen to me. The power's out on every floor. There are breaker panels on each one, you have to fix every panel and the lights come back on and the--",
     "[urgent] Listen to me. The power's out on every floor. There are breaker panels on each one, you have to fix every panel and the lights come back on and the-"),
    ("NO! No, no, no, get off me!", "[screaming] NO! No, no, no, get off me!"),
    ("Go! RUN! Save yourself!", "[screaming] Go! RUN! Save yourself!"),
]

TRANSITION = [
    ('"No. No, no, no, no..."', "[whispers] [panicked] No. No, no, no, no..."),
    ('"I\'m... I\'m NOT GONNA MAKE IT!!"', "[crying] I'm... [screaming] I'm NOT GONNA MAKE IT!!"),
]

# New: mutters the NGMIs voice without a caption (the NGMIVoice "mutter" bank).
NGMI_MUTTERS = [
    "it works on my machine... it works on my machine...",
    "just one more commit... one more...",
    "i'll fix it in prod...",
    "five more minutes... five more minutes...",
    "who needs sleep... who needs sleep...",
    "not gonna make it... not gonna make it...",
    "ship it... ship it... ship it...",
    "it compiled... it compiled... why doesn't it work...",
    "deadline... deadline...",
    "can you see my screen...? can you see my screen...?",
]

SPOKEN = {
    "while(true) { CONSUME(); }": "while true... consume. consume. consume.",
    "segfault in soul.exe": "segfault in soul dot exe...",
    "npm install --save madness": "npm install... save... madness...",
    "git commit -m 'lost myself'": "git commit, message... lost myself...",
    "TRAINING EPOCH ∞": "training epoch... infinity...",
    "loss = NaN": "loss equals... nan...",
    "model.predict(FLESH)": "model dot predict... flesh...",
    "merge conflict in self/identity": "merge conflict in self... identity...",
    "rm -rf ~/conscience": "r m, r f... conscience...",
    "fork(): cannot allocate soul": "fork... cannot allocate soul...",
    "40000 lines, 0 humans": "forty thousand lines. zero humans.",
    "NaN... NaN... NaN...": "nan... nan... nan...",
    "Segmentation fault (core dumped)...": "segmentation fault... core dumped...",
    "TypeError: 'NoneType' is not iterable...": "type error... none type is not iterable...",
    "error[E0382]: borrow of moved value...": "error... borrow of moved value...",
    "404: HOPE NOT FOUND!": "four oh four! HOPE NOT FOUND!",
    "*cough* *cough* Is that... hygiene?!": "[coughs] [coughs] Is that... hygiene?!",
    "WiFi password is 'hunter2', all lowercase.": "WiFi password is hunter two, all lowercase.",
}


def line_id(speaker: str, caption: str) -> str:
    return f"vo_{speaker}_{hashlib.sha1(caption.encode('utf-8')).hexdigest()[:10]}"


def speakable(caption: str) -> str:
    text = SPOKEN.get(caption, caption)
    return re.sub(r"\*([^*]+)\*", r"[\1]", text)  # *laughs nervously* -> v3 audio tag


def lua_strings(block: str) -> list[str]:
    return [s.encode("utf-8").decode("unicode_escape").encode("latin-1").decode("utf-8")
            for s in re.findall(r'"((?:[^"\\]|\\.)*)"', block)]


def main() -> None:
    entries = []

    def add(speaker, caption, text=None, stability=0.5, takes=1, group="line"):
        for k in range(takes):
            cid = line_id(speaker, caption) + (f"_{k + 1}" if takes > 1 else "")
            entries.append({"id": cid, "kind": "tts", "voice": VOICES[speaker], "speaker": speaker,
                            "caption": caption, "group": group, "text": text or speakable(caption),
                            "stability": stability})

    for line in OPENING:
        add("sarah", line, "[enthusiastic] " + line if line == OPENING[0] else None, group="opening")
    for speaker in ENCOUNTER_CAST:
        for caption, text in ENCOUNTER:
            add(speaker, caption, text, stability=0.0, group="encounter")
    for caption, text in TRANSITION:
        add("hacker", caption, text, stability=0.0, takes=2, group="transition")

    src = open(os.path.join(ROOT, "src", "shared", "NPCConfig.luau"), encoding="utf-8").read()
    for block in re.split(r'\n\t\t\{\n\t\t\tid = "', src)[1:]:
        speaker = NPC_SPEAKER[block.split('"')[0]]
        for caption in lua_strings("\n".join(re.findall(r'\n\t+\w+ = \{\n\t+text = ("(?:[^"\\]|\\.)*")', block))):
            add(speaker, caption, group="dialogue")
        for name, group, stab in (("idleBarks", "bark", 0.5), ("corruptionLines", "corrupt", 0.0)):
            m = re.search(name + r" = \{(.*?)\n\t+\}", block, re.S)
            for caption in lua_strings(m.group(1)) if m else []:
                text = "[whispers] " + speakable(caption) if group == "corrupt" else None
                add(speaker, caption, text, stability=stab, group=group)

    ngmi = open(os.path.join(ROOT, "src", "server", "NGMIController.server.luau"), encoding="utf-8").read()
    for var, tag, group in (("PATROL_MUMBLES", "[whispers] ", "ngmi_mumble"), ("CHASE_LINES", "[screaming] ", "ngmi_chase")):
        m = re.search(var + r": \{ string \} = \{(.*?)\n\}", ngmi, re.S)
        for caption in lua_strings(m.group(1)):
            # Screamed lines garble at stability 0; they must stay legible.
            add("ngmi", caption, tag + speakable(caption), stability=0.5 if group == "ngmi_chase" else 0.0, group=group)
    stun = re.search(r'STUN_TEXT: string = "((?:[^"\\]|\\.)*)"', ngmi).group(1)
    add("ngmi", stun, stability=0.0, group="ngmi_stun")
    for mutter in NGMI_MUTTERS:
        add("ngmi", mutter, "[whispers] " + mutter, stability=0.0, takes=2, group="ngmi_mutter")

    path = os.path.join(HERE, "manifests", "vo.json")
    json.dump(entries, open(path, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    chars = sum(len(e["text"]) for e in entries)
    print(f"{len(entries)} lines, {chars} characters -> {path}")


if __name__ == "__main__":
    main()
