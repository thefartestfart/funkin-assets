#!/usr/bin/env python3
"""
Funkin Roblox: let your published game use every uploaded picture and sound.

Roblox only plays a sound (and a private picture) in games owned by the same
account or group that uploaded it. If your game is published from another
account or from a group, this gives that game permission to use all of them,
through the Open Cloud Asset Permissions API, 50 at a time.

If the game is owned by the account that uploaded the assets, nothing is needed
and the program says so.

Needs only Python 3.9 or newer. No extra packages.

Your API key is read from the ROBLOX_API_KEY environment variable, or typed in
with hidden input. It is never written to any file or printed. The key must be
made by the account that uploaded the assets, and needs the Asset Permissions
API with Write (scope asset-permissions:write).

Progress is kept in upload/share_progress.json, so running it again only sends
what is new.

Usage (most people just double-click share_assets_with_game.bat):
    python share_assets_with_game.py
    python share_assets_with_game.py --game https://www.roblox.com/games/123456/My-Game
    python share_assets_with_game.py --universe 987654321
    python share_assets_with_game.py --dry-run
"""

from __future__ import annotations

import argparse
import getpass
import json
import os
import random
import re
import sys
import time
import urllib.error
import urllib.request

PERMISSIONS_URL = "https://apis.roblox.com/asset-permissions-api/v1/assets/permissions"
PLACE_TO_UNIVERSE = "https://apis.roblox.com/universes/v1/places/{}/universe"
GAME_INFO = "https://games.roblox.com/v1/games?universeIds={}"
BATCH = 50
MAX_TRIES = 6
# per asset answers that are fine: the asset is already open to everyone, or was already granted
FINE_ERRORS = {"PublicAssetCannotBeGrantedTo", "AlreadyGranted", "PermissionAlreadyExists"}

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


class StopRun(Exception):
    pass


def http(method: str, url: str, key: str | None = None, body: dict | None = None) -> dict:
    data = json.dumps(body).encode("utf-8") if body is not None else None
    delay = 2.0
    last = "no answer"
    for _ in range(MAX_TRIES):
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("User-Agent", "funkin-roblox-share/1.0")
        req.add_header("Accept", "application/json")
        if key:
            req.add_header("x-api-key", key)
        if data is not None:
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                return json.loads(resp.read().decode("utf-8") or "{}")
        except urllib.error.HTTPError as e:
            try:
                text = e.read().decode("utf-8", "replace")[:400]
            except Exception:
                text = ""
            if e.code == 429 or e.code >= 500:
                last = f"Roblox answered {e.code}"
                ra = e.headers.get("Retry-After")
                wait = float(ra) if ra and ra.replace(".", "", 1).isdigit() else delay
                time.sleep(wait + random.uniform(0, 1))
                delay = min(delay * 2, 60)
                continue
            if e.code in (401, 403) and key:
                raise StopRun(
                    f"Roblox refused the API key ({e.code}): {text}\n"
                    "Check that the key is copied whole, was made by the account that uploaded\n"
                    "the assets, and has the Asset Permissions API with Write\n"
                    "(asset-permissions:write). If the game belongs to a group, the key's\n"
                    "account also needs permission to manage that group's games.")
            raise StopRun(f"Roblox answered {e.code}: {text}")
        except (urllib.error.URLError, TimeoutError, ConnectionError, OSError) as e:
            last = f"network problem: {getattr(e, 'reason', e)}"
            time.sleep(delay + random.uniform(0, 1))
            delay = min(delay * 2, 60)
    raise StopRun(f"gave up after {MAX_TRIES} tries ({last})")


def find_luau(given: str | None) -> str:
    # the secret account's IDs (upload_to_secret_account.bat writes them to upload/AssetIds_secret.luau)
    # come first: those are the ones pasted into the game, so they are the ones it needs to use
    for p in [given, os.path.join(ROOT, "upload", "AssetIds_secret.luau"),
              os.path.join(ROOT, "src", "shared", "AssetIds.luau"),
              os.path.join(HERE, "AssetIds.luau")]:
        if p and os.path.isfile(p):
            return p
    raise StopRun("Couldn't find src/shared/AssetIds.luau. Run this from the project's tools folder.")


def read_ids(luau: str) -> list[int]:
    text = open(luau, encoding="utf-8").read()
    ids = sorted({int(m) for m in re.findall(r"rbxassetid://(\d+)", text) if int(m) > 0 and m != "1234567890"})
    return ids


def upload_folder() -> str:
    for p in [os.path.join(ROOT, "upload"), os.path.join(HERE, "upload")]:
        if os.path.isdir(p):
            return p
    return os.path.join(ROOT, "upload")


def uploader_owner() -> dict:
    # the account that used to be "secret" is the main one now: its progress file comes first
    for name in ("upload_progress_secret.json", "upload_progress.json"):
        path = os.path.join(upload_folder(), name)
        try:
            data = json.load(open(path, encoding="utf-8"))
        except Exception:
            continue
        c = data.get("creator")
        if isinstance(c, dict) and c:
            return c
    return {}


def resolve_universe(args) -> int:
    if args.universe:
        return int(args.universe)
    raw = args.game
    while True:
        if not raw:
            raw = input("Paste your game's link (or its place ID, the number in the link): ").strip()
        m = re.search(r"games/(\d+)", raw) or re.fullmatch(r"\s*(\d+)\s*", raw)
        if m:
            place = m.group(1)
            data = http("GET", PLACE_TO_UNIVERSE.format(place))
            uni = data.get("universeId")
            if uni:
                return int(uni)
            print("Roblox didn't find a game with that place ID. Is the game published?")
        else:
            print("That should be a roblox.com/games/... link or a number like 1234567890.")
        raw = ""


def game_owner(universe: int) -> tuple[str, dict]:
    try:
        data = http("GET", GAME_INFO.format(universe))
        g = (data.get("data") or [{}])[0]
        return g.get("name") or "your game", g.get("creator") or {}
    except StopRun:
        return "your game", {}


def get_key() -> str:
    key = os.environ.get("ROBLOX_API_KEY", "").strip()
    while not key:
        key = getpass.getpass("Paste your Roblox API key (it stays hidden, press Enter): ").strip()
    return key


def load_progress(path: str) -> dict:
    try:
        d = json.load(open(path, encoding="utf-8"))
        return d if isinstance(d, dict) else {}
    except Exception:
        return {}


def save_progress(path: str, data: dict):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)
    os.replace(tmp, path)


def main(argv=None) -> int:
    p = argparse.ArgumentParser(description="Let your published game use all the Funkin assets.")
    p.add_argument("--game", help="your game's link or place ID")
    p.add_argument("--universe", help="your game's universe (experience) ID instead")
    p.add_argument("--luau", help="AssetIds.luau to read (found by itself)")
    p.add_argument("--force", action="store_true",
                   help="share even when the game and the assets have the same owner")
    p.add_argument("--dry-run", action="store_true", help="say what would be sent, send nothing")
    args = p.parse_args(argv)

    try:
        luau = find_luau(args.luau)
        print(f"Reading the asset IDs from {luau}")
        ids = read_ids(luau)
        if not ids:
            print("AssetIds.luau has no uploaded IDs yet. Run upload_to_roblox.bat first.")
            return 1
        universe = resolve_universe(args)
        name, owner = game_owner(universe)
        mine = uploader_owner()
        known = bool(owner) and str(owner.get("id", "0")) not in ("0", "", "None")
        if not known:
            owner = {}
            print(f"Game: universe {universe}")
            print("Roblox doesn't show who owns this game (it's private or not public yet), so I'll")
            print("share everything with it to be safe. Sharing with your own game does no harm.")
        else:
            print(f"Game: {name} (universe {universe})")
            print(f"Owned by {owner.get('type', '?')} {owner.get('id', '?')}")
        same = (owner.get("type") == "User" and str(owner.get("id")) == str(mine.get("userId"))) or (
            owner.get("type") == "Group" and str(owner.get("id")) == str(mine.get("groupId")))
        if same and not args.force:
            print("\nThe assets were uploaded by the same owner as this game, so everyone who")
            print("plays it already gets every picture and sound. Nothing to do.")
            print("(If something still doesn't load, it is most likely waiting for Roblox's review:")
            print(" run upload_to_roblox.bat --check to see.)")
            return 0

        prog_path = os.path.join(upload_folder(), "share_progress.json")
        progress = load_progress(prog_path)
        done = set(progress.get(str(universe), []))
        todo = [i for i in ids if i not in done]
        print(f"{len(ids)} assets in {os.path.basename(luau)}, {len(done)} already shared, {len(todo)} to share.")
        if not todo:
            print("Everything is already shared with this game.")
            return 0
        if args.dry_run:
            print("Dry run: nothing sent.")
            return 0

        key = get_key()
        failed: dict[str, list[int]] = {}
        for start in range(0, len(todo), BATCH):
            chunk = todo[start:start + BATCH]
            body = {
                "subjectType": "Universe",
                "subjectId": str(universe),
                "action": "Use",
                "requests": [{"assetId": a, "grantToDependencies": False} for a in chunk],
            }
            res = http("PATCH", PERMISSIONS_URL, key, body)
            ok = set(int(a) for a in res.get("successAssetIds") or [])
            for err in res.get("errors") or []:
                a, code = int(err.get("assetId", 0)), str(err.get("code", "UnknownError"))
                if code in FINE_ERRORS:
                    ok.add(a)
                else:
                    failed.setdefault(code, []).append(a)
            done |= ok
            progress[str(universe)] = sorted(done)
            save_progress(prog_path, progress)
            sent = min(start + BATCH, len(todo))
            if sent == len(todo) or (start // BATCH) % 10 == 9:
                print(f"  {sent}/{len(todo)} sent")
            time.sleep(0.7)  # stays under 100 requests a minute

        print(f"\nShared {len(done)} of {len(ids)} assets with {name}.")
        if failed:
            print("These weren't shared:")
            for code, lst in failed.items():
                hint = ""
                if code == "CannotManageAsset":
                    hint = " (uploaded by another account: run this with that account's key)"
                print(f"  {code}: {len(lst)}{hint}, for example {lst[:5]}")
            print("Run it again later to retry them.")
        return 0
    except StopRun as e:
        print(f"\nStopped: {e}")
        return 2
    except KeyboardInterrupt:
        print("\nStopped. Run it again to carry on where it left off.")
        return 130


if __name__ == "__main__":
    sys.exit(main())
