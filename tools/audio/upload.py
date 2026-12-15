"""Upload packed audio to Roblox and record the asset ids.

  python -I -X utf8 tools/audio/upload.py

Needs ROBLOX_OPEN_CLOUD_KEY in the project root .env: an Open Cloud API key
with the asset:read and asset:write scopes, created by the place owner.
Uploads every sheet and single from manifests/sheets.json that is not already
in manifests/assets.json, waits for each operation, and writes the id back.
Then run gen_luau.py to regenerate the game's audio library.

Without a key, the same uploads can go through Studio's MCP open_cloud_invoke
one file at a time; record each result with:
  python -I -X utf8 tools/audio/upload.py record <name> <assetId>
"""

import json
import os
import sys
import time
import urllib.error
import urllib.request
import uuid

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
ASSETS = os.path.join(HERE, "manifests", "assets.json")
CREATOR_USER_ID = "1332689119"


def env(name: str) -> str | None:
    with open(os.path.join(ROOT, ".env"), encoding="utf-8") as f:
        for line in f:
            if line.startswith(name + "="):
                return line.split("=", 1)[1].strip().strip('"')
    return None


def load_assets() -> dict:
    return json.load(open(ASSETS)) if os.path.exists(ASSETS) else {}


def save_assets(assets: dict) -> None:
    json.dump(assets, open(ASSETS, "w"), indent=1, sort_keys=True)


def call(method: str, url: str, key: str, body: bytes | None = None, ctype: str | None = None) -> dict:
    req = urllib.request.Request(url, data=body, method=method)
    req.add_header("x-api-key", key)
    if ctype:
        req.add_header("Content-Type", ctype)
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                return json.loads(resp.read())
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503) and attempt < 4:
                time.sleep(5 * (attempt + 1))
                continue
            raise RuntimeError(f"{method} {url} -> {e.code}: {e.read().decode(errors='replace')[:300]}") from None
    raise RuntimeError("unreachable")


def upload(name: str, path: str, key: str) -> str:
    request = {"assetType": "Audio", "displayName": f"ngmi_{name}"[:50],
               "description": "Not Gonna Make It game audio",
               "creationContext": {"creator": {"userId": CREATOR_USER_ID}}}
    boundary = uuid.uuid4().hex
    audio = open(path, "rb").read()
    body = b"".join([
        f"--{boundary}\r\nContent-Disposition: form-data; name=\"request\"\r\n\r\n{json.dumps(request)}\r\n".encode(),
        (f"--{boundary}\r\nContent-Disposition: form-data; name=\"fileContent\"; filename=\"{name}.ogg\"\r\n"
         "Content-Type: audio/ogg\r\n\r\n").encode() + audio + b"\r\n",
        f"--{boundary}--\r\n".encode(),
    ])
    op = call("POST", "https://apis.roblox.com/assets/v1/assets", key, body,
              f"multipart/form-data; boundary={boundary}")
    for _ in range(60):
        if op.get("done"):
            return str(op["response"]["assetId"])
        time.sleep(2)
        op = call("GET", f"https://apis.roblox.com/assets/v1/{op['path']}", key)
    raise RuntimeError(f"{name}: upload operation never finished")


def main() -> None:
    assets = load_assets()
    if len(sys.argv) == 4 and sys.argv[1] == "record":
        assets[sys.argv[2]] = sys.argv[3]
        save_assets(assets)
        return
    key = env("ROBLOX_OPEN_CLOUD_KEY")
    if not key:
        sys.exit("ROBLOX_OPEN_CLOUD_KEY missing from .env (see this file's docstring)")
    sheets = json.load(open(os.path.join(HERE, "manifests", "sheets.json")))
    todo = {name: s["file"] for name, s in sheets["sheets"].items()}
    todo.update(sheets["singles"])
    for name, path in sorted(todo.items()):
        if name in assets:
            continue
        assets[name] = upload(name, path, key)
        save_assets(assets)
        print("uploaded", name, assets[name])
    print(f"{len(assets)} assets recorded")


if __name__ == "__main__":
    main()
