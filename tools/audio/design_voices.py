"""Design and save the cast's ElevenLabs voices.

Run once: python -I -X utf8 tools/audio/design_voices.py
Writes tools/audio/manifests/voices.json (character -> voice_id). Characters
already in that file are skipped, so a re-run only designs what is missing.
"""

import json
import os

from eleven import ROOT, request

CAST = {
    "sarah": "Upbeat, organized woman in her late twenties who runs a university hackathon. American, warm, slightly frazzled, speaks fast and clear like an event host. Natural, not radio polished.",
    "grace": "Composed Korean-American woman in her forties, a strict hackathon judge and software engineering lead. Measured, precise, dry humor, natural General American accent.",
    "sam": "Competitive, sarcastic college woman around twenty, a hackathon rival. Cocky, quick, a little husky, American.",
    "jordan": "Smooth, overly enthusiastic tech sponsor rep in his thirties, deep and confident, salesman energy, American.",
    "dev": "Friendly, nerdy male software mentor in his late twenties, relaxed, encouraging, slightly nasal, American.",
    "max": "Nervous young male college volunteer around nineteen, earnest, a bit breathy and high, American.",
    "alex": "Tired, laid-back male college hacker around twenty, monotone, mumbly, sleep deprived, American.",
    "ron": "Gruff older male night security guard in his fifties, gravelly, slow, unimpressed, American.",
    "nimbus": "Calm, soft, pleasant AI assistant voice, gender neutral, intimate and close to the microphone, customer service warmth that is a little too smooth and patient. Uncanny, never raises its voice.",
    "ngmi": "Inhuman monster voice: a young programmer whose voice has rotted into a wet, hoarse, guttural rasp, whispery and broken, as if speaking through a damaged throat. Creepy, slow, unsettling.",
}

SAMPLE = {
    "nimbus": "Hi there. I'm Nimbus. You look tired. You're not going to make it on your own, are you? That's okay. Let me finish that for you. Just accept the terms.",
    "ngmi": "It works on my machine. It works. On my machine. Just one more commit. One more. Not gonna make it. Not gonna make it.",
}


def main() -> None:
    path = os.path.join(ROOT, "tools", "audio", "manifests", "voices.json")
    voices = json.load(open(path)) if os.path.exists(path) else {}
    for name, desc in CAST.items():
        if name in voices:
            continue
        body = {"voice_description": desc, "model_id": "eleven_ttv_v3"}
        if name in SAMPLE:
            body["text"] = SAMPLE[name]
        else:
            body["auto_generate_text"] = True
        design = request("POST", "/v1/text-to-voice/design", body)
        preview = design["previews"][0]
        saved = request("POST", "/v1/text-to-voice", {
            "voice_name": f"NGMI {name}",
            "voice_description": desc,
            "generated_voice_id": preview["generated_voice_id"],
        })
        voices[name] = saved["voice_id"]
        json.dump(voices, open(path, "w"), indent=1)
        print("saved", name, saved["voice_id"])


if __name__ == "__main__":
    main()
