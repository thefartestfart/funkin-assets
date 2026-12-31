#!/usr/bin/env python3
"""
Funkin Roblox uploader.

Sends every picture in images/ and every sound in audio/ to Roblox through the
Open Cloud Assets API, 50 at a time, then writes the Roblox IDs into
AssetIds.luau so nothing has to be pasted by hand.

Needs only Python 3.9 or newer. No extra packages.

Your API key is read from the ROBLOX_API_KEY environment variable, or typed in
with hidden input. It is never written to any file or printed.

Run it again at any time: files that already have an ID are skipped, and the
progress file (upload_progress.json) keeps every ID it has received.

Usage (most people just double-click upload_to_roblox.bat):
    python upload_to_roblox.py
    python upload_to_roblox.py --user 123456789
    python upload_to_roblox.py --group 987654
    python upload_to_roblox.py --only audio
    python upload_to_roblox.py --dry-run

TEST ONLY: the Vs Sonic.exe Unofficial content on another account (upload_unofficial_exe.bat):
    python upload_to_roblox.py --match unoff --ask-account --progress upload_progress_unofficial.json
        --luau AssetIds_test_account.luau --rejected-out rejected_assets_unofficial.txt
    Its IDs go into their own AssetIds_test_account.luau, which the game never uses. The regular
    upload_to_roblox.bat sends the Unofficial files too; its AssetIds_secret.luau is the one to paste.

A second account with its own IDs, kept apart from the main ones
(upload_to_secret_account.bat does this):
    python upload_to_roblox.py --user 123 --progress upload_progress_secret.json
        --luau AssetIds_secret.luau --rejected-out rejected_assets_secret.txt
        --skip-list rejected_assets.txt --skip-list secret_account_skip.txt
"""

from __future__ import annotations

import argparse
import concurrent.futures as futures
import getpass
import hashlib
import json
import subprocess
import os
import random
import re
import sys
import threading
import time
import urllib.error
import urllib.request
import uuid

DEFAULT_API_BASE = "https://apis.roblox.com/assets/v1"
BATCH_SIZE = 50
MAX_FILE_BYTES = 20 * 1024 * 1024  # Roblox's per-upload limit
MAX_TRIES = 6                      # per request, for rate limits and server errors
POLL_TIMEOUT = 180                 # seconds to wait for Roblox to finish one asset
# Since Dec 28 the account that used to be "secret" (3692890386) is the main one: the plain
# uploader uses its files, the same ones upload_to_secret_account.bat always used.
PROGRESS_NAME = "upload_progress_secret.json"
REJECTED_NAME = "rejected_assets_secret.txt"
LUAU_NAME = "AssetIds_secret.luau"
DEFAULT_SKIP_LISTS = ["rejected_assets.txt", "secret_account_skip.txt"]
# the Roblox account everything is uploaded to, unless --user or --group says otherwise, or the
# last run's account saved in upload_progress_secret.json
DEFAULT_USER_ID = "3692890386"

KINDS = {
    # folder: (assetType, AssetIds.luau section, {extension: content type})
    "images": ("Image", "Images", {
        ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg",
        ".bmp": "image/bmp", ".tga": "image/tga",
    }),
    "audio": ("Audio", "Sounds", {
        ".ogg": "audio/ogg", ".mp3": "audio/mpeg",
        ".wav": "audio/wav", ".flac": "audio/flac",
    }),
    # the high quality cutscene pictures: only sent with --only cutscenes_hq (upload_hq_cutscenes.bat)
    "cutscenes_hq": ("Image", "Images", {".jpg": "image/jpeg", ".png": "image/png"}),
}


class StopRun(Exception):
    """A problem that makes every other upload pointless (bad key, no permission)."""


class Permanent(Exception):
    """This one file can't be uploaded; retrying won't help."""


# --------------------------------------------------------------------------- HTTP

class Client:
    def __init__(self, api_key: str, api_base: str):
        self._key = api_key
        self.base = api_base.rstrip("/")
        self._pause_until = 0.0
        self._lock = threading.Lock()
        self.rate_limited = 0

    def _wait_for_pause(self):
        while True:
            with self._lock:
                wait = self._pause_until - time.time()
            if wait <= 0:
                return
            time.sleep(min(wait, 5))

    def _pause_everyone(self, seconds: float):
        with self._lock:
            self._pause_until = max(self._pause_until, time.time() + seconds)
            self.rate_limited += 1

    def request(self, method: str, url: str, body: bytes | None = None,
                content_type: str | None = None, soft: bool = False) -> dict:
        delay = 2.0
        last = "no answer"
        for attempt in range(1, MAX_TRIES + 1):
            self._wait_for_pause()
            req = urllib.request.Request(url, data=body, method=method)
            req.add_header("x-api-key", self._key)
            req.add_header("User-Agent", "funkin-roblox-uploader/1.0")
            if content_type:
                req.add_header("Content-Type", content_type)
            try:
                with urllib.request.urlopen(req, timeout=120) as resp:
                    raw = resp.read()
                    return json.loads(raw.decode("utf-8") or "{}")
            except urllib.error.HTTPError as e:
                text = _read_error(e)
                if e.code == 429:
                    retry_after = _retry_after(e.headers.get("Retry-After"))
                    wait = retry_after if retry_after is not None else delay
                    self._pause_everyone(wait + random.uniform(0, 1))
                    delay = min(delay * 2, 60)
                    last = "Roblox said too many requests (429)"
                    continue
                if soft and e.code in (403, 404):
                    # (--check) this one asset isn't there or isn't this account's
                    raise Permanent(f"{e.code}: {text}")
                if e.code in (401, 403):
                    raise StopRun(
                        f"Roblox refused the API key ({e.code}): {text}\n"
                        "Check that the key is copied whole, is not expired, and has the "
                        "Assets API with Read and Write.")
                if e.code >= 500:
                    last = f"Roblox server error {e.code}: {text}"
                    time.sleep(delay + random.uniform(0, 1))
                    delay = min(delay * 2, 60)
                    continue
                raise Permanent(f"{e.code}: {text}")
            except (urllib.error.URLError, TimeoutError, ConnectionError, OSError) as e:
                last = f"network problem: {getattr(e, 'reason', e)}"
                time.sleep(delay + random.uniform(0, 1))
                delay = min(delay * 2, 60)
                continue
        raise Permanent(f"gave up after {MAX_TRIES} tries ({last})")


def _read_error(e: urllib.error.HTTPError) -> str:
    try:
        raw = e.read().decode("utf-8", "replace")
    except Exception:
        return e.reason or ""
    try:
        data = json.loads(raw)
        if isinstance(data, dict):
            for k in ("message", "errorMessage", "error"):
                if isinstance(data.get(k), str):
                    return data[k]
            if isinstance(data.get("errors"), list) and data["errors"]:
                first = data["errors"][0]
                if isinstance(first, dict) and "message" in first:
                    return str(first["message"])
    except ValueError:
        pass
    return raw.strip()[:300]


def _retry_after(value):
    if not value:
        return None
    try:
        return max(0.0, float(value))
    except ValueError:
        return None


def multipart(fields: list[tuple[str, str | None, str | None, bytes]]) -> tuple[bytes, str]:
    """fields: (name, filename or None, content type or None, data)."""
    boundary = "----funkin" + uuid.uuid4().hex
    out = bytearray()
    for name, filename, ctype, data in fields:
        out += f"--{boundary}\r\n".encode()
        disp = f'Content-Disposition: form-data; name="{name}"'
        if filename is not None:
            disp += f'; filename="{filename}"'
        out += (disp + "\r\n").encode()
        if ctype:
            out += f"Content-Type: {ctype}\r\n".encode()
        out += b"\r\n" + data + b"\r\n"
    out += f"--{boundary}--\r\n".encode()
    return bytes(out), f"multipart/form-data; boundary={boundary}"


# ------------------------------------------------------------------------ uploads

class Job:
    def __init__(self, folder: str, path: str, name: str, ext: str):
        self.folder = folder            # "images" or "audio"
        self.path = path
        self.name = name                # file name without extension = key in AssetIds
        self.ext = ext
        self.key = f"{folder}/{name}{ext}"
        self.asset_type, self.section, types = KINDS[folder]
        self.content_type = types[ext]
        self.sha1 = ""


def safe_display_name(name: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9 _\-.]", "_", name).strip() or "asset"
    return cleaned[:50]


def create_asset(client: Client, job: Job, creator: dict, display_name: str) -> str:
    with open(job.path, "rb") as f:
        data = f.read()
    meta = {
        "assetType": job.asset_type,
        "displayName": display_name,
        "description": "Funkin port asset",
        "creationContext": {"creator": creator},
    }
    body, ctype = multipart([
        ("request", None, None, json.dumps(meta).encode("utf-8")),
        ("fileContent", os.path.basename(job.path), job.content_type, data),
    ])
    answer = client.request("POST", f"{client.base}/assets", body, ctype)
    if answer.get("done") and answer.get("response"):
        return answer.get("path") or ""  # finished at once; caller reads response
    path = answer.get("path") or answer.get("operationId")
    if not path:
        raise Permanent(f"Roblox gave no operation to wait on: {json.dumps(answer)[:200]}")
    if not path.startswith("operations/"):
        path = "operations/" + path
    return path


def poll(client: Client, op_path: str) -> dict:
    """Waits for one operation. Returns the finished operation, or {} on timeout."""
    deadline = time.time() + POLL_TIMEOUT
    wait = 1.0
    while time.time() < deadline:
        op = client.request("GET", f"{client.base}/{op_path}")
        if op.get("done"):
            return op
        time.sleep(wait)
        wait = min(wait * 1.5, 8)
    return {}


def read_result(op: dict) -> dict:
    if op.get("error"):
        err = op["error"]
        raise Permanent(f"Roblox could not make the asset: {err.get('message', err)}")
    resp = op.get("response") or {}
    asset_id = resp.get("assetId") or ""
    if not asset_id and str(resp.get("path", "")).startswith("assets/"):
        asset_id = resp["path"].split("/", 1)[1]
    if not asset_id:
        raise Permanent(f"finished without an asset ID: {json.dumps(op)[:200]}")
    state = (resp.get("moderationResult") or {}).get("moderationState", "")
    return {"assetId": str(asset_id), "state": state}


NAME_PROBLEM = re.compile(r"display ?name|name .*(moderat|inappropriate|filter)|text.*moderat", re.I)
QUOTA_PROBLEM = re.compile(r"quota|limit|exceed", re.I)


def upload_one(client: Client, job: Job, creator: dict, record: dict, index: int) -> dict:
    """Uploads one file (or finishes a pending one). Returns the progress record."""
    op_path = record.get("operation") if record.get("sha1") == job.sha1 else None
    if not op_path:
        try:
            op_path = create_asset(client, job, creator, safe_display_name(job.name))
        except Permanent as e:
            if NAME_PROBLEM.search(str(e)):
                # Roblox's text filter didn't like the file name; use a plain one.
                op_path = create_asset(client, job, creator, f"Funkin asset {index:04d}")
            else:
                raise
        record = {"sha1": job.sha1, "operation": op_path}
    op = poll(client, op_path)
    if not op:
        record["status"] = "pending"
        return record
    result = read_result(op)
    if result["state"].lower() == "rejected":
        return {"sha1": job.sha1, "status": "rejected", "assetId": result["assetId"]}
    return {"sha1": job.sha1, "status": "done", "assetId": result["assetId"],
            "state": result["state"]}


# --------------------------------------------------------------------- files etc.

def read_luau_ids(path: str) -> dict[str, dict[str, str]]:
    """section -> {name: id} for every non-zero ID in AssetIds.luau."""
    ids = {"Images": {}, "Sounds": {}}
    if not os.path.isfile(path):
        return ids
    section = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            m_open = re.match(r"^\s*(\w+)\s*=\s*\{\s*$", line)
            if m_open and m_open.group(1) in ids:
                section = m_open.group(1)
                continue
            m = re.match(r'^\s*\["((?:[^"\\]|\\.)*)"\]\s*=\s*"rbxassetid://(\d+)"', line)
            if section and m and m.group(2) != "0":
                ids[section][m.group(1).replace('\\"', '"')] = m.group(2)
    return ids


OLD_LUAU = "AssetIds_old.luau"

# Files changed after their ID was made (the ID is for the old picture or sound): a check never
# takes their ID from AssetIds.luau alone, so they are sent again. (known_uploads_main.json covers
# the rest by sha1.)
CHANGED_SINCE_IDS = {
    "images/mainmenu_multiplayer_1.png",
    "images/freeplay_freeplayharder_1.png",
    "images/resultScreen_diff_harder_1.png",
    "images/cs_androll_117.jpg",
    "images/cs_androll_118.jpg",
    "images/cs_androll_119.jpg",
    "audio/songs_dissonance-remake_Inst.ogg",
    "audio/songs_dissonance-remake_Voices.ogg",
    "images/characters_skyManifest_4.png",  # your censored Sky (Manifest) idle page
}


MIX_NAME = re.compile(r"^audio/songs_(.+)_Mix(?:-[^/_]+)?(?:_part\d+)?\.ogg$")


def mix_not_needed(job, files: dict) -> bool:
    """A song's one-file audio (songs_<song>_Mix...) that has never been uploaded is not sent when
    the song's separate music or vocals are already on the account: the game plays those instead
    (Roblox flagged many of the combined files, so no new ones are put in front of its review)."""
    m = MIX_NAME.match(job.key)
    if not m or files.get(job.key, {}).get("status") in ("done", "pending"):
        return False
    song = m.group(1)
    for key, rec in files.items():
        if (key.startswith(f"audio/songs_{song}_Inst") or key.startswith(f"audio/songs_{song}_Voices")) \
                and rec.get("status") == "done":
            return True
    return False


def all_luau_ids(luau_path: str) -> dict[str, dict[str, str]]:
    """The IDs in AssetIds.luau, plus those in AssetIds_old.luau in the same folder or the upload
    folder (an AssetIds.luau kept from an older copy of the project): its IDs win, since a new
    download's AssetIds.luau only has the IDs from the last time it was sent."""
    ids = read_luau_ids(luau_path)
    folder = os.path.dirname(os.path.abspath(luau_path))
    for cand in (os.path.join(folder, OLD_LUAU),
                 os.path.join(folder, "..", "..", "upload", OLD_LUAU)):
        if os.path.isfile(cand):
            old = read_luau_ids(cand)
            for section in ids:
                ids[section].update(old.get(section, {}))
            break
    return ids


def owner_of(asset: dict) -> dict:
    ctx = (asset.get("creationContext") or {}).get("creator") or {}
    if ctx.get("userId"):
        return {"userId": str(ctx["userId"])}
    if ctx.get("groupId"):
        return {"groupId": str(ctx["groupId"])}
    return {}


# IDs that --check found broken or made by another account: never taken back from AssetIds.luau
BAD_IDS: set[str] = set()


def check_all(args, files, jobs, luau_path, creator) -> dict:
    """--check: asks Roblox about every picture and sound that has an ID (in upload_progress.json
    or in AssetIds.luau). An ID that Roblox doesn't know, that belongs to another account (an old
    or banned one), is dropped, so this run uploads that file again. A file that moderation
    rejected is kept as rejected and NOT sent again (sending it again and again can get the account
    in trouble), unless --retry-failed is given.
    Returns {"ok": [...], "review": [...], "broken": [(key, why)], "rejected": [...], "unknown": [(key, why)]}."""
    luau_ids = all_luau_ids(luau_path)
    todo = []
    for job in jobs:
        rec = files.get(job.key, {})
        aid = rec.get("assetId") if rec.get("status") in ("done", "rejected") else None
        aid = aid or luau_ids[job.section].get(job.name)
        if aid:
            todo.append((job, str(aid)))
    report = {"ok": [], "review": [], "broken": [], "rejected": [], "unknown": []}
    if not todo:
        print("No file has an ID yet, so there's nothing to check.")
        return report
    print(f"Asking Roblox about all {len(todo)} pictures and sounds that have an ID "
          "(this can take a while)...")
    client = Client(get_key(), args.api_base)

    def one(item):
        job, aid = item
        try:
            resp = client.request("GET", f"{client.base}/assets/{aid}?readMask=moderationResult,creationContext",
                                  soft=True)
        except Permanent as e:
            return job, aid, None, str(e)
        return job, aid, resp, None

    results = []
    done_count = 0
    with futures.ThreadPoolExecutor(max_workers=8) as pool:
        for r in pool.map(one, todo):
            results.append(r)
            done_count += 1
            if done_count % 500 == 0:
                print(f"  {done_count}/{len(todo)} checked")

    not_found = sum(1 for _, _, resp, err in results if err and err.startswith(("403", "404")))
    if not_found > 0.9 * len(results) and len(results) > 20:
        # every single one "not found": the key can't read assets, not the assets being gone
        raise StopRun("Roblox wouldn't show me almost any of your assets. The API key probably lacks "
                      "the Assets API Read permission, or it was made by another account. Nothing "
                      "was changed.")

    for job, aid, resp, err in results:
        rec = files.get(job.key, {})
        why = None
        if err:
            if err.startswith(("403", "404")):
                why = "Roblox doesn't have it for this account (made on another account, or deleted)"
            else:
                report["unknown"].append((job.key, err))
                continue
        else:
            who = owner_of(resp)
            state = str((resp.get("moderationResult") or {}).get("moderationState", "")).lower()
            if who and creator and who != creator:
                why = f"made by another account ({list(who.values())[0]})"
            elif creator and who != creator and re.search("unoff", job.name, re.I) \
                    and (str(rec.get("assetId") or "") != aid or rec.get("fromLuau")):
                # an Unofficial ID only AssetIds.luau knew, whose owner Roblox didn't say: it may be
                # from the test account (see the luau note below), so it is sent again from this one
                why = "an Unofficial ID whose account Roblox didn't confirm"
            elif state == "rejected" and not args.retry_failed and (
                    (rec.get("sha1") and rec.get("sha1") != job.sha1)
                    or (not rec.get("sha1") and job.key in CHANGED_SINCE_IDS)):
                # the file was changed (censored) after this ID was rejected: the new file is sent
                files.pop(job.key, None)
                continue
            elif state == "rejected" and not args.retry_failed:
                # keep it on the rejected list: never sent again by itself
                report["rejected"].append(job.key)
                files[job.key] = {"sha1": job.sha1, "status": "rejected", "assetId": aid}
                continue
            elif state == "rejected":
                why = "rejected by Roblox moderation (sent again because of --retry-failed)"
            elif state and state != "approved":
                report["review"].append(job.key)
                if rec.get("assetId") == aid:
                    rec["state"] = state
                continue
        if why:
            report["broken"].append((job.key, why))
            BAD_IDS.add(str(aid))
            # forget it: the upload below sends it again, and AssetIds.luau gets the new ID
            files.pop(job.key, None)
        else:
            report["ok"].append(job.key)
            if rec.get("assetId") == aid:
                rec["state"] = "Approved"
            elif job.key in CHANGED_SINCE_IDS:
                # the file changed after this ID was made: send the new one
                files.pop(job.key, None)
            elif rec.get("status") != "done" or rec.get("sha1") != job.sha1:
                # an ID only AssetIds.luau knew, and it works: keep it
                files[job.key] = {"sha1": job.sha1, "status": "done", "assetId": aid, "state": "Approved"}
    if client.rate_limited:
        print(f"Roblox asked me to slow down {client.rate_limited} times; I waited each time.")
    return report


def print_check(report: dict):
    print("\n========== Check ==========")
    print(f"{len(report['ok'])} work.")
    if report["review"]:
        print(f"{len(report['review'])} are still in Roblox's review (they show blank until approved).")
        def key_of(e):
            return e[0] if isinstance(e, (tuple, list)) else e
        sounds = sorted(str(key_of(e)) for e in report["review"] if str(key_of(e)).startswith("audio/"))
        if sounds:
            print(f"!!! {len(sounds)} of them are SOUNDS: players hear nothing there until Roblox approves")
            print("!!! them (Studio plays them for you anyway). Don't publish songs that use these yet:")
            for k in sounds[:80]:
                print(f"  {k}")
    if report["broken"]:
        print(f"{len(report['broken'])} were broken and are being uploaded again:")
        for k, why in sorted(report["broken"])[:60]:
            print(f"  {k}: {why}")
        if len(report["broken"]) > 60:
            print(f"  ...and {len(report['broken']) - 60} more")
    if report["rejected"]:
        print(f"{len(report['rejected'])} were rejected by Roblox moderation. They are NOT sent again "
              "(see the summary below).")
    if report["unknown"]:
        print(f"{len(report['unknown'])} couldn't be checked (run --check again later):")
        for k, why in sorted(report["unknown"])[:10]:
            print(f"  {k}: {why}")


def wait_for_sounds(args, new_sounds, files, jobs) -> list:
    """Asks Roblox every 30 seconds whether the sounds just uploaded are approved, for up to
    --wait-sounds minutes. Returns [(name, state)] of those still not approved."""
    client = Client(get_key(), args.api_base)
    left = dict(new_sounds)
    deadline = time.time() + max(0, args.wait_sounds) * 60
    states = {}
    print(f"\nWaiting for Roblox to approve {len(left)} new sound(s) "
          f"(up to {args.wait_sounds} minutes; Ctrl+C skips the wait)...")
    try:
        while left:
            for name, aid in list(left.items()):
                try:
                    resp = client.request("GET", f"{client.base}/assets/{aid}?readMask=moderationResult",
                                          soft=True)
                except Permanent as e:
                    states[name] = f"couldn't ask Roblox ({e})"
                    continue
                state = str((resp.get("moderationResult") or {}).get("moderationState", "")).lower()
                states[name] = state or "unknown"
                if state == "approved":
                    print(f"  approved: {name}")
                    del left[name]
                elif state == "rejected":
                    print(f"  REJECTED by Roblox: {name} (it will play silent)")
                    del left[name]
            if not left or time.time() >= deadline:
                break
            time.sleep(30)
    except KeyboardInterrupt:
        print("  (stopped waiting)")
    for job in jobs:
        rec = files.get(job.key)
        if rec and job.name in states and states[job.name] in ("approved", "rejected", "reviewing"):
            rec["state"] = states[job.name].capitalize()
    return [(name, states.get(name, "not checked")) for name in left]


def sha1_of(path: str) -> str:
    h = hashlib.sha1()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def find_upload_folder(given: str | None) -> str:
    if given:
        return os.path.abspath(given)
    here = os.path.dirname(os.path.abspath(__file__))
    starts = [os.getcwd(), here, os.path.dirname(here)]
    for start in starts:
        for sub in ("", "upload", "roblox-upload"):
            cand = os.path.join(start, sub)
            if os.path.isdir(os.path.join(cand, "images")) or os.path.isdir(os.path.join(cand, "audio")):
                return os.path.abspath(cand)
    return ""


def find_luau(upload_folder: str, given: str | None) -> str:
    # only this account's own file: the old main account's AssetIds.luau holds IDs this account
    # can't use, so it is never picked up by itself
    if given:
        return os.path.abspath(given)
    return os.path.join(upload_folder, LUAU_NAME)


def collect_jobs(folder: str, only: str | None) -> tuple[list[Job], list[str]]:
    jobs, skipped = [], []
    for kind in ("images", "audio", "cutscenes_hq"):
        if (only and only != kind) or (kind == "cutscenes_hq" and only != kind):
            continue
        d = os.path.join(folder, kind)
        if not os.path.isdir(d):
            continue
        for fname in sorted(os.listdir(d)):
            path = os.path.join(d, fname)
            if not os.path.isfile(path):
                continue
            stem, ext = os.path.splitext(fname)
            if ext.lower() not in KINDS[kind][2]:
                continue
            if os.path.getsize(path) > MAX_FILE_BYTES:
                skipped.append(f"{kind}/{fname}: bigger than Roblox's 20 MB limit")
                continue
            jobs.append(Job(kind, path, stem, ext.lower()))
    return jobs, skipped


def load_progress(path: str) -> dict:
    if os.path.isfile(path):
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, dict) and isinstance(data.get("files"), dict):
                return data
        except (OSError, ValueError):
            print(f"Note: {os.path.basename(path)} could not be read, starting a fresh one.")
    return {"files": {}}


# Files that were renamed after an earlier version of this pack. An ID already saved under the
# old name is kept for the new name (the file check below still re-uploads it if the image changed).
RENAMED = [
    # The old Boyfriend spritesheet was characters_BOY_N, which Windows can't keep next to
    # characters_boy_N (the newer Boyfriend atlas). It is now characters_BOYCLASSIC_N.
    (re.compile(r"^images/characters_BOY_(\d+)\.png$"), r"images/characters_BOYCLASSIC_\1.png"),
]


# Files sent again one time even if they already have an ID (an upload that went wrong on Roblox's
# side). Each one is re-sent once; after it uploads, its tag is kept in upload_progress.json and
# later runs skip it as usual.
FORCE_ONCE = {
    # Sky (Manifest)'s body in her idle animation (2026-12-21)
    "images/characters_skyManifest_4.png": "sky-manifest-idle-body-2026-12-21",
}


# the files already on each account, for when its progress file is missing (picked by account)
KNOWN_UPLOADS = ("known_uploads_main.json", "known_uploads_secret.json")


def seed_from_known(files: dict, creator: dict | None, luau_path: str) -> int:
    """When upload_progress.json is missing: start from known_uploads_main.json (next to this
    script), the files already on the main account with the sha1 of the file each ID was made from.
    Only IDs that AssetIds.luau still has are taken. A file that changed since then has another
    sha1, so it is sent again; the rest are not. Returns how many were taken."""
    if files or not creator:
        return 0
    known = None
    for name in KNOWN_UPLOADS:
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), name)
        if not os.path.isfile(path):
            continue
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
        except (OSError, ValueError):
            continue
        if data.get("creator") == creator:
            known = data
            break
    if known is None:
        return 0
    # (the secret account's IDs live in their own AssetIds_secret.luau, which a new PC doesn't have
    # yet: then every known upload is taken, and this run writes that file again)
    if known.get("noLuauNeeded") and not os.path.isfile(luau_path):
        for key, rec in (known.get("files") or {}).items():
            files[key] = dict(rec)
        return len(known.get("files") or {})
    luau = all_luau_ids(luau_path)
    in_luau = {}
    for section in luau.values():
        in_luau.update(section)
    taken = 0
    for key, rec in (known.get("files") or {}).items():
        name = os.path.splitext(key.split("/", 1)[-1])[0]
        if rec.get("status") == "rejected" or in_luau.get(name) == rec.get("assetId"):
            files[key] = dict(rec)
            taken += 1
    return taken


def load_known_files(creator: dict | None) -> dict:
    """The files known_uploads_*.json (next to this script) lists for this account, with the sha1
    of the exact file each ID was made from."""
    if not creator:
        return {}
    for name in KNOWN_UPLOADS:
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), name)
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
        except (OSError, ValueError):
            continue
        if data.get("creator") == creator:
            return data.get("files") or {}
    return {}


def migrate_renamed(files: dict):
    for old_key in list(files):
        for pattern, repl in RENAMED:
            if pattern.match(old_key):
                new_key = pattern.sub(repl, old_key)
                if new_key not in files:
                    files[new_key] = files[old_key]
                del files[old_key]
                break


def load_skip_lists(paths: list, folder: str) -> set:
    """Files never to send, from text files like rejected_assets.txt: one images/... or audio/...
    name per line. Other lines (the notes at the top of rejected_assets.txt) are ignored."""
    here = os.path.dirname(os.path.abspath(__file__))
    keys = set()
    for given in paths:
        cands = [given] if os.path.dirname(given) else [os.path.join(folder, given), os.path.join(here, given)]
        path = next((c for c in cands if os.path.isfile(c)), None)
        if not path:
            print(f"Note: skip list {given} not found, nothing skipped from it.")
            continue
        n = 0
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip().replace("\\", "/")
                if re.fullmatch(r"(images|audio|cutscenes_hq)/[^/]+\.\w+", line):
                    keys.add(line)
                    n += 1
        print(f"Skip list {os.path.basename(path)}: {n} files.")
    return keys


def save_progress(path: str, data: dict):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1, sort_keys=True)
    os.replace(tmp, path)


# -------------------------------------------------------------------- AssetIds.luau

LINE = re.compile(r'^(\s*)\["((?:[^"\\]|\\.)*)"\]\s*=\s*"rbxassetid://(\d*)"\s*,?\s*$')


def luau_str(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"')


def write_luau(path: str, ids: dict[str, dict[str, str]], all_names: dict[str, list[str]], reset: bool = False,
               keep: str | None = None, drop: str | None = None):
    """ids: section -> {name: asset id}. all_names: section -> every file name found.
    Updates the file in place if it exists (keeps its order and comments), adding any
    names it lacks; otherwise writes a fresh one."""
    if os.path.isfile(path):
        with open(path, encoding="utf-8") as f:
            lines = f.read().split("\n")
    else:
        lines = [
            "-- Roblox asset IDs for every uploaded file. The names match the files in the upload folder.",
            "-- Written by upload_to_roblox.py. \"rbxassetid://0\" means \"not uploaded yet\".",
            "return {",
            "\tImages = {",
            "\t},",
            "\tSounds = {",
            "\t},",
            "}",
        ]

    out, section, seen = [], None, {}
    for line in lines:
        m_open = re.match(r"^\s*(\w+)\s*=\s*\{\s*$", line)
        if m_open and m_open.group(1) in ("Images", "Sounds"):
            section = m_open.group(1)
            seen.setdefault(section, set())
            out.append(line)
            continue
        if section and re.match(r"^\s*\},?\s*$", line):
            # close of the section: add names this file didn't have yet
            for name in all_names.get(section, []):
                if name not in seen[section]:
                    aid = ids.get(section, {}).get(name, "0")
                    out.append(f'\t\t["{luau_str(name)}"] = "rbxassetid://{aid}",')
                    seen[section].add(name)
            section = None
            out.append(line)
            continue
        m = LINE.match(line)
        if section and m:
            raw_name = m.group(2).replace('\\"', '"').replace("\\\\", "\\")
            seen[section].add(raw_name)
            aid = ids.get(section, {}).get(raw_name)
            if reset and not aid:
                aid = "0"  # starting over on another account: its old IDs don't work there
            # (keep: files another uploader sends, like upload_unofficial_exe.bat's "unoff" ones: a full
            # run that has no ID of its own for one leaves that uploader's ID in place)
            if aid == "0" and keep and re.search(keep, raw_name, re.I) and m.group(3) not in ("", "0"):
                aid = None
            # (drop: an ID this account's run doesn't have for these names came from the test-account
            # uploader, and it doesn't load in the game: it goes back to 0 until this account sends it)
            if not aid and drop and re.search(drop, raw_name, re.I):
                aid = "0"

            if aid:
                line = f'{m.group(1)}["{m.group(2)}"] = "rbxassetid://{aid}",'
        out.append(line)

    missing = [s for s in ("Images", "Sounds") if s not in seen and all_names.get(s)]
    if missing:
        # The file has no such section at all: add it before the final closing brace.
        idx = max(i for i, l in enumerate(out) if l.strip().startswith("}"))
        extra = []
        for s in missing:
            extra.append(f"\t{s} = {{")
            for name in all_names[s]:
                aid = ids.get(s, {}).get(name, "0")
                extra.append(f'\t\t["{luau_str(name)}"] = "rbxassetid://{aid}",')
            extra.append("\t},")
        out[idx:idx] = extra

    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    os.replace(tmp, path)


# --------------------------------------------------------------------------- main

def ask_creator(args, progress: dict) -> dict:
    if getattr(args, "ask_account", False) and not (args.group or args.user):
        # any account: asked every run, with last time's one offered
        saved = progress.get("creator")
        last = ""
        if isinstance(saved, dict) and saved:
            last = ("g" if "groupId" in saved else "") + str(list(saved.values())[0])
        while True:
            hint = f" (press Enter for {last}, last time's)" if last else ""
            raw = input(f"Which Roblox account? Its user ID (the number in its profile link), "
                        f"or g123456 for a group{hint}: ").strip()
            if not raw and last:
                return saved
            if re.fullmatch(r"\d+", raw):
                return {"userId": raw}
            if re.fullmatch(r"[gG]\d+", raw):
                return {"groupId": raw[1:]}
            print("That should be only digits, like 123456789.")
    if args.group:
        return {"groupId": str(args.group)}
    if args.user:
        return {"userId": str(args.user)}
    saved = progress.get("creator")
    if isinstance(saved, dict) and saved:
        who = "group" if "groupId" in saved else "user"
        print(f"Uploading as {who} {list(saved.values())[0]} (from last time).")
        return saved
    if DEFAULT_USER_ID:
        return {"userId": DEFAULT_USER_ID}
    while True:
        raw = input("Your Roblox user ID (the number in your profile link), "
                    "or g123456 for a group: ").strip()
        if re.fullmatch(r"\d+", raw):
            return {"userId": raw}
        if re.fullmatch(r"[gG]\d+", raw):
            return {"groupId": raw[1:]}
        print("That should be only digits, like 123456789.")


_KEY_CACHE: list = []


def clean_key(raw: str) -> str:
    """A pasted key can pick up spaces, line breaks or quotes; none of them belong in it."""
    return re.sub(r"\s+", "", raw).strip("\"'")


def get_key() -> str:
    """Asked for once per run: the check and the upload use the same key."""
    if _KEY_CACHE:
        return _KEY_CACHE[0]
    key = clean_key(os.environ.get("ROBLOX_API_KEY", ""))
    while not key:
        key = clean_key(getpass.getpass("Paste your Roblox API key (it stays hidden, press Enter): "))
    _KEY_CACHE.append(key)
    return key


def make_game_able_to_use(args, progress: dict, progress_path: str, luau_path: str, creator: dict | None) -> None:
    """Roblox lets a published game play a sound (and show a private picture) only when the game
    belongs to the same account or group that uploaded it, or that owner has shared the asset with
    the game. Studio always plays them for the uploader, so a song can work there and be silent for
    players with "Requester does not have permission for Asset". This asks for the games once (the
    main game and a test game, say), says who owns each, and, when that's someone else, shares every
    ID in AssetIds.luau with that game (share_assets_with_game.py: only the ones not shared yet)."""
    if args.no_game or args.dry_run:
        return
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import share_assets_with_game as share
    try:
        games = [int(u) for u in progress.get("gameUniverses") or []]
        if not games and progress.get("gameUniverse"):
            games = [int(progress["gameUniverse"])]
        for link in args.game or []:
            u = share.resolve_universe(argparse.Namespace(universe=None, game=link))
            if u not in games:
                games.append(u)
        if not games:
            print("\nWhich games do these go in? Roblox only plays a sound in a game owned by the account")
            print("that uploaded it, unless that account shares it with the game. I'll check each game")
            print("(your main game, your test game...) and share them where needed.")
            while True:
                raw = input("Paste a game's link (or press Enter when done): ").strip()
                if not raw:
                    break
                u = share.resolve_universe(argparse.Namespace(universe=None, game=raw))
                if u not in games:
                    games.append(u)
            if not games:
                print("Skipped: I couldn't check that your games may use them.")
                return
        progress["gameUniverses"] = games
        progress.pop("gameUniverse", None)
        save_progress(progress_path, progress)
        mine = creator or {}
        up = ("group " + str(mine["groupId"])) if mine.get("groupId") else ("user " + str(mine.get("userId", "?")))
        print("\n========== Your games ==========")
        print(f"The pictures and sounds were uploaded by {up}.")
        print("(To add a game later: run with --game and its link.)")
        for universe in games:
            name, owner = share.game_owner(universe)
            same = (owner.get("type") == "User" and str(owner.get("id")) == str(mine.get("userId"))) or (
                owner.get("type") == "Group" and str(owner.get("id")) == str(mine.get("groupId")))
            if str(owner.get("id", "0")) in ("0", "", "None"):
                print(f"\nUniverse {universe}: Roblox doesn't show who owns it (private or not public yet),")
                print("so I share everything with it to be safe.")
                os.environ["ROBLOX_API_KEY"] = get_key()
                try:
                    share.main(["--universe", str(universe), "--luau", luau_path, "--force"])
                except share.StopRun as e:
                    print(f"Couldn't share with universe {universe}: {e}")
                continue
            print(f"\n{name} (universe {universe}) belongs to {str(owner.get('type', '?')).lower()} {owner.get('id', '?')}.")
            if same:
                print("Same owner, so it may use all of them. A sound that's still silent for players is")
                print("waiting for Roblox's review (see the check above).")
                continue
            print("!!! Different owner: players there get \"Requester does not have permission for Asset\"")
            print("!!! until the uploading account shares each file with it. Sharing them now...")
            os.environ["ROBLOX_API_KEY"] = get_key()
            try:
                share.main(["--universe", str(universe), "--luau", luau_path, "--force"])
            except share.StopRun as e:
                print(f"Couldn't share with {name}: {e}")
    except share.StopRun as e:
        print(f"\nCouldn't make sure your games may use them: {e}")
        print("Run share_assets_with_game.bat with each game's link to try again.")
    except (EOFError, KeyboardInterrupt):
        print("\nSkipped the game check.")


RISK_LIST = "risk_list.txt"
RISK_ANSWERS = "risk_answers.json"


def ask_about_risky(todo: list, folder: str) -> tuple[list, list]:
    """Files on risk_list.txt (pictures and sounds that could break Roblox's rules: blood, weapons,
    swearing...) are asked about one by one before they're sent: y sends it, n leaves it out, o opens it
    first. The answer is kept in risk_answers.json in the upload folder (for that exact file: a changed
    file is asked about again). You can also edit that file: "y" or "n" for each name."""
    here = os.path.dirname(os.path.abspath(__file__))
    listed = {}
    for path in (os.path.join(here, RISK_LIST), os.path.join(folder, RISK_LIST)):
        if not os.path.isfile(path):
            continue
        with open(path, encoding="utf-8") as f:
            for line in f:
                name, _, why = line.strip().replace("\\", "/").partition("#")
                name = name.strip()
                if re.fullmatch(r"(images|audio|cutscenes_hq)/[^/]+\.\w+", name):
                    listed[name] = why.strip()
    asking = [job for job in todo if job.key in listed]
    if not asking:
        return todo, []
    answers_path = os.path.join(folder, RISK_ANSWERS)
    answers = {}
    if os.path.isfile(answers_path):
        try:
            answers = json.load(open(answers_path, encoding="utf-8"))
        except ValueError:
            print(f"Note: {RISK_ANSWERS} couldn't be read, so every listed file is asked about again.")
    interactive = sys.stdin is not None and sys.stdin.isatty()
    keep, skipped = [], []
    print()
    print(f"{len(asking)} of the files to send are on the risk list (they could break Roblox's rules).")
    for job in todo:
        if job.key not in listed:
            keep.append(job)
            continue
        a = answers.get(job.key)
        if isinstance(a, str):
            a = {"answer": a}
        if a and a.get("answer") in ("y", "n") and a.get("sha1") in (None, job.sha1):
            (keep if a["answer"] == "y" else skipped).append(job)
            continue
        if not interactive:
            print(f"  left out (no answer yet, run it in a window to answer): {job.key}")
            skipped.append(job)
            continue
        while True:
            print(f"  {job.key}" + (f"  ({listed[job.key]})" if listed[job.key] else ""))
            ans = input("    Send it? y = yes, n = no, o = open it first: ").strip().lower()
            if ans == "o":
                try:
                    if hasattr(os, "startfile"):
                        os.startfile(job.path)  # type: ignore[attr-defined]
                    else:
                        subprocess.run(["xdg-open", job.path], check=False)
                except OSError as e:
                    print(f"    couldn't open it: {e}")
                continue
            if ans in ("y", "n"):
                break
        answers[job.key] = {"answer": ans, "sha1": job.sha1}
        with open(answers_path, "w", encoding="utf-8") as f:
            json.dump(answers, f, indent=1, sort_keys=True)
        (keep if ans == "y" else skipped).append(job)
    if skipped:
        print(f"{len(skipped)} file(s) on the risk list are left out: the game shows a stand-in for them. "
              f"Change the answer in {RISK_ANSWERS} (or delete its line to be asked again).")
    print()
    return keep, skipped


def main(argv=None) -> int:
    p = argparse.ArgumentParser(description="Upload the Funkin images and sounds to Roblox.")
    p.add_argument("--folder", help="folder that holds images/ and audio/ (found by itself)")
    p.add_argument("--luau", help="AssetIds.luau to update (found or made by itself)")
    p.add_argument("--user", help="your Roblox user ID")
    p.add_argument("--group", help="upload to this group ID instead")
    p.add_argument("--only", choices=["images", "audio", "cutscenes_hq"],
                   help="upload only one kind (cutscenes_hq: the high quality cutscene pictures, "
                        "which are only sent when asked for)")
    p.add_argument("--match", help="only files whose name contains this (regex, any case), e.g. unoff")
    p.add_argument("--ask-account", action="store_true",
                   help="ask which account to upload to (last time's offered), instead of the main one")
    p.add_argument("--batch", type=int, default=BATCH_SIZE, help="files at once (default 50)")
    p.add_argument("--retry-failed", action="store_true",
                   help="also send again files Roblox's moderation rejected (off by default: "
                        "sending rejected files again can get the account in trouble)")
    p.add_argument("--dry-run", action="store_true", help="list what would be sent, send nothing")
    p.add_argument("--check", action="store_true",
                   help="ask Roblox about every picture and sound that has an ID, and upload again any "
                        "that are missing or belong to another account (rejected ones stay on "
                        "the rejected list)")
    p.add_argument("--progress", default=PROGRESS_NAME,
                   help=f"progress file name in the upload folder (default {PROGRESS_NAME})")
    p.add_argument("--rejected-out", default=REJECTED_NAME,
                   help=f"where the list of rejected files is written, in the upload folder "
                        f"(default {REJECTED_NAME})")
    p.add_argument("--skip-list", action="append", default=[],
                   help="a text file of files never to send (one per line, like "
                        "images/characters_skyManifest_4.png); can be given more than once. "
                        "A name without a folder is looked for in the upload folder, then next to this script")
    p.add_argument("--wait-sounds", type=int, default=30, metavar="MINUTES",
                   help="after uploading, wait up to this many minutes for Roblox to approve the new "
                        "sounds and say which are ready (default 30; 0 skips the wait)")
    p.add_argument("--game", action="append", default=[],
                   help="a game's link or place ID: the uploader makes sure that game may use every picture "
                        "and sound (asked once, then remembered); give it again for each game, like your "
                        "main game and your test game")
    p.add_argument("--no-game", action="store_true", help="skip the step that checks your game may use them")
    p.add_argument("--api-base", default=os.environ.get("ROBLOX_ASSETS_API", DEFAULT_API_BASE),
                   help=argparse.SUPPRESS)
    args = p.parse_args(argv)
    print("Uploader version: fix7b (re-sends Unofficial files the check finds broken or on another account)")

    folder = find_upload_folder(args.folder)
    if not folder:
        print("I couldn't find the images and audio folders. Put this script in the folder that "
              "holds them, or run it with --folder \"C:\\path\\to\\that\\folder\".")
        return 2
    progress_path = os.path.join(folder, os.path.basename(args.progress))
    if args.luau and not os.path.dirname(args.luau):
        args.luau = os.path.join(folder, args.luau)  # a bare name goes in the upload folder
    luau_path = find_luau(folder, args.luau)
    never_send = load_skip_lists(args.skip_list or DEFAULT_SKIP_LISTS, folder)
    # pictures waiting to be censored are never sent, whatever else says so (pending_censor.txt)
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from pending_censor import prefixes as pending_prefixes, blocked as pending_blocked
    pending = pending_prefixes()
    if pending:
        print(f"Waiting to be censored, never sent: {', '.join(p + '*' for p in pending)}")
    progress = load_progress(progress_path)
    files = progress["files"]
    migrate_renamed(files)

    fresh = False
    # uploads belong to the account (or group) that made them: for another one, start over
    creator = None if args.dry_run and not (args.user or args.group or DEFAULT_USER_ID) else ask_creator(args, progress)
    if not files:
        taken = seed_from_known(files, creator, luau_path)
        if taken:
            progress["creator"] = creator
            print(f"No {os.path.basename(progress_path)} here, so I started from the {taken} files "
                  "already on your account (only files that changed since are sent again).")
    saved = progress.get("creator")
    if creator and isinstance(saved, dict) and saved and saved != creator and files:
        print(f"Last time uploaded to {saved}, now to {creator}: everything gets uploaded again "
              "to the new one.")
        files.clear()
        fresh = True

    jobs, too_big = collect_jobs(folder, args.only)
    if args.match:
        pat = re.compile(args.match, re.I)
        jobs = [j for j in jobs if pat.search(j.name)]
        print(f"Only files matching '{args.match}': {len(jobs)} found.")
    if not jobs and not too_big:
        print(f"No images or sounds found in {folder}.")
        return 2

    print(f"Folder: {folder}")
    check_report = None
    if args.check and not args.dry_run:
        for job in jobs:
            job.sha1 = sha1_of(job.path)
        creator = creator or ask_creator(args, progress)
        check_report = check_all(args, files, jobs, luau_path, creator)
        save_progress(progress_path, progress)
        print_check(check_report)
    print("Checking files...")
    known_files = load_known_files(creator)
    luau_now = all_luau_ids(luau_path)
    reused_luau = []
    refused_luau = 0
    todo = []
    forced_done = progress.setdefault("forcedOnce", [])
    forced_now = []
    skipped_listed = 0
    skipped_mix = []
    for job in jobs:
        job.sha1 = sha1_of(job.path)
        if job.key in never_send or pending_blocked(job.name, pending):
            # on a skip list (rejected on the main account): never sent from this run
            skipped_listed += 1
            continue
        tag = FORCE_ONCE.get(job.key)
        if tag and tag not in forced_done and files.get(job.key, {}).get("status") == "rejected" \
                and not args.retry_failed:
            # the one-time re-send already happened and moderation rejected it: don't send it again
            forced_done.append(tag)
        if tag and tag not in forced_done:
            # a fresh upload, not the old one picked up again
            files[job.key] = {}
            forced_now.append((job.key, tag))
            print(f"Sending {job.name} again (one time only).")
            todo.append(job)
            continue
        rec = files.get(job.key, {})
        if rec.get("fromLuau") and re.search("unoff", job.name, re.I) \
                and str(rec.get("assetId") or "") in BAD_IDS:
            rec = files[job.key] = {}
        if rec.get("sha1") == job.sha1:
            if rec.get("status") == "done":
                continue
            if rec.get("status") == "rejected" and not args.retry_failed:
                continue
        # this exact file is already on the account (known_uploads_*.json): use that ID, even when
        # AssetIds.luau says something else (that also undoes IDs a stopped run wrote for old files)
        known = known_files.get(job.key, {})
        if known.get("sha1") == job.sha1 and known.get("status") in ("done", "rejected") \
                and known.get("assetId"):
            files[job.key] = dict(known)
            if known.get("status") == "done" or not args.retry_failed:
                continue
        # AssetIds.luau has a newer ID than anything recorded here (uploaded on another PC whose
        # progress file is gone): the game already uses it, so it isn't sent again
        lid = luau_now[job.section].get(job.name)
        # (never for an Unofficial file: before fix6 the test-account uploader wrote its IDs into
        # AssetIds_secret.luau, so an Unofficial ID that only the .luau knows is a test-account one,
        # and never one that --check found broken or made by another account)
        if lid and (lid in BAD_IDS or re.search("unoff", job.name, re.I)):
            refused_luau += 1
            lid = None
        if lid and lid != str(rec.get("assetId") or "") and lid != str(known.get("assetId") or ""):
            files[job.key] = {"sha1": job.sha1, "status": "done", "assetId": lid, "fromLuau": True}
            reused_luau.append(job.key)
            continue
        if mix_not_needed(job, files):
            skipped_mix.append(job.key)
            continue
        todo.append(job)

    todo, risky_skipped = ask_about_risky(todo, folder)

    all_names = {"Images": [], "Sounds": []}
    for job in jobs:
        all_names[job.section].append(job.name)

    todo_keys = {job.key for job in todo}
    skipped_rejected = sum(1 for job in jobs if job.key not in todo_keys and job.key not in never_send
                           and not pending_blocked(job.name, pending)
                           and files.get(job.key, {}).get("status") == "rejected" and job.key not in skipped_mix)
    done_before = len(jobs) - len(todo) - skipped_rejected - skipped_listed - len(skipped_mix)
    if skipped_mix:
        print(f"{len(skipped_mix)} one-file song audios are not sent: those songs play their separate "
              "music and vocal files, which already have IDs.")
    if skipped_listed:
        print(f"{skipped_listed} files on the skip list(s) are left out and never sent.")
    if refused_luau:
        print(f"{refused_luau} Unofficial or broken IDs in {os.path.basename(luau_path)} were NOT kept: "
              "those files are sent again from this account.")
    if reused_luau:
        print(f"{len(reused_luau)} files already have an ID in {os.path.basename(luau_path)} from an earlier "
              "upload, so they are not sent again.")
    print(f"{len(jobs)} files: {done_before} already have an ID, {len(todo)} to upload."
          + (f" {skipped_rejected} rejected by moderation are left alone." if skipped_rejected else ""))
    if not args.dry_run:
        save_progress(progress_path, progress)  # keeps a one-time re-send marked as done
    audio_todo = sum(1 for j in todo if j.folder == "audio")
    if audio_todo:
        print(f"Heads up: {audio_todo} of them are sounds. Roblox lets ID-verified accounts upload "
              "2,000 sounds every 30 days, and others 100.")

    if args.dry_run:
        for job in todo[:20]:
            print("  would send", job.key)
        if len(todo) > 20:
            print(f"  ...and {len(todo) - 20} more")
        return 0

    if todo:
        creator = creator or ask_creator(args, progress)
        progress["creator"] = creator
        client = Client(get_key(), args.api_base)
        batch = max(1, min(args.batch, 100))
        audio_quota_hit = False
        stop_reason = None
        started = time.time()
        total_batches = (len(todo) + batch - 1) // batch
        for b in range(total_batches):
            chunk = todo[b * batch:(b + 1) * batch]
            if audio_quota_hit:
                chunk = [j for j in chunk if j.folder != "audio"]
            if not chunk:
                continue
            ok = bad = waiting = 0
            with futures.ThreadPoolExecutor(max_workers=len(chunk)) as pool:
                running = {
                    pool.submit(upload_one, client, job, creator, files.get(job.key, {}),
                                done_before + b * batch + i + 1): job
                    for i, job in enumerate(chunk)
                }
                for fut in futures.as_completed(running):
                    job = running[fut]
                    try:
                        rec = fut.result()
                    except StopRun as e:
                        stop_reason = str(e)
                        continue
                    except Permanent as e:
                        rec = {"sha1": job.sha1, "status": "failed", "error": str(e)}
                        if job.folder == "audio" and QUOTA_PROBLEM.search(str(e)):
                            audio_quota_hit = True
                    except Exception as e:  # keep going no matter what one file does
                        rec = {"sha1": job.sha1, "status": "failed", "error": repr(e)}
                    files[job.key] = rec
                    st = rec.get("status")
                    ok += st == "done"
                    bad += st in ("failed", "rejected")
                    waiting += st == "pending"
            save_progress(progress_path, progress)
            print(f"Batch {b + 1}/{total_batches}: {ok} uploaded, {bad} failed, "
                  f"{waiting} still processing  ({int(time.time() - started)}s so far)")
            if stop_reason:
                break
        if stop_reason:
            print("\nStopped: " + stop_reason)
        if client.rate_limited:
            print(f"Roblox asked me to slow down {client.rate_limited} times; I waited each time.")

    # the one-time re-sends that worked aren't sent again next time
    for key, tag in forced_now:
        if files.get(key, {}).get("status") in ("done", "pending", "rejected") and tag not in forced_done:
            forced_done.append(tag)
    if forced_now:
        save_progress(progress_path, progress)

    # Write every ID we have into AssetIds.luau. A file with no ID of this account's gets 0, so an
    # old ID (from another account, or a deleted upload) never stays behind and fails in the game.
    ids = {"Images": {}, "Sounds": {}}
    for job in jobs:
        rec = files.get(job.key, {})
        if rec.get("status") == "done" and rec.get("assetId"):
            # (a file that changed since keeps its last upload until the new one is in)
            ids[job.section][job.name] = rec["assetId"]
        else:
            ids[job.section][job.name] = "0"
    # a song's separate music and vocals that an earlier run uploaded keep their IDs even when the
    # files aren't in the folder (merged into one file since): the game falls back to them when the
    # one-file audio has no working ID (rejected, or not uploaded yet)
    job_keys = {job.key for job in jobs}
    for key, rec in files.items():
        if (key.startswith("audio/songs_") and key not in job_keys and "_Mix" not in key
                and rec.get("status") == "done" and rec.get("assetId")):
            name = os.path.splitext(key.split("/", 1)[1])[0]
            ids["Sounds"][name] = rec["assetId"]
            if name not in all_names["Sounds"]:
                all_names["Sounds"].append(name)
    # (with --match only the matching files' lines change: the file is shared with the full upload, and
    # its other IDs stay as they are even when this run starts over on another account)
    # (no other uploader's IDs are kept: upload_unofficial_exe.bat was only for trying pictures on another
    # account, and those IDs don't belong in the game)
    write_luau(luau_path, ids, all_names, reset=fresh and not args.match, keep=None,
               drop=None if args.match else "unoff")

    # New sounds: Roblox plays a sound in the published game only once its moderation has
    # approved it. In Studio the uploader hears it right away, so a song can work in Studio and
    # be silent for players ("Requester does not have permission for Asset"). Wait for approval
    # here and say plainly which sounds are ready.
    new_sounds = [(job.name, files[job.key].get("assetId")) for job in todo
                  if job.folder == "audio" and files.get(job.key, {}).get("status") == "done"
                  and files[job.key].get("assetId")] if todo else []
    not_approved = []
    if new_sounds and args.wait_sounds > 0 and not args.dry_run:
        not_approved = wait_for_sounds(args, new_sounds, files, todo)
        save_progress(progress_path, progress)

    # Summary
    got = sum(1 for job in jobs if ids[job.section].get(job.name, "0") != "0")
    failed = [(k, r) for k, r in files.items() if r.get("status") == "failed"]
    rejected = sorted(k for k, r in files.items() if r.get("status") == "rejected")
    rejected_path = os.path.join(folder, os.path.basename(args.rejected_out))
    with open(rejected_path, "w", encoding="utf-8") as f:
        f.write("Files Roblox moderation rejected. The uploader does not send these again by itself.\n"
                "In the game they play silent (sounds) or show blank (pictures).\n"
                "To send them again anyway: run the uploader with --retry-failed\n\n")
        for k in rejected:
            f.write(k + "\n")
    pending = [k for k, r in files.items() if r.get("status") == "pending"]
    review = [k for k, r in files.items() if r.get("status") == "done"
              and str(r.get("state", "")).lower() == "reviewing"]
    print("\n========== Summary ==========")
    print(f"{got} of {len(jobs)} files have a Roblox ID. Written to: {luau_path}")
    if review:
        print(f"{len(review)} are still in Roblox's review. They have IDs but may show blank "
              "until Roblox approves them.")
    if pending:
        print(f"{len(pending)} were still processing. Run the uploader again to collect them "
              "(they won't be sent twice).")
    for line in too_big:
        print("Skipped " + line)
    if rejected:
        print(f"{len(rejected)} were rejected by Roblox moderation and will NOT be sent again by "
              "themselves (sending rejected files again can get the account in trouble):")
        for k in rejected[:40]:
            print(f"  {k}")
        print(f"  (list saved in {rejected_path}; in the game they play silent or show blank. "
              "Only --retry-failed sends them again.)")
    if failed:
        print(f"{len(failed)} failed (network or limit problems, not moderation):")
        for k, r in sorted(failed)[:40]:
            why = r.get("error") or "unknown error"
            print(f"  {k}: {why}")
        if len(failed) > 40:
            print(f"  ...and {len(failed) - 40} more (see {os.path.basename(progress_path)})")
        quota = sum(1 for k, r in failed if k.startswith("audio/")
                    and QUOTA_PROBLEM.search(str(r.get("error", ""))))
        if quota:
            print(f"{quota} sounds hit Roblox's sound upload limit (2,000 every 30 days when ID-verified). "
                  "Run the uploader again later to send them.")
        print("Run the uploader again to try the failed ones once more.")
    if skipped_listed:
        print(f"{skipped_listed} files on the skip list(s) were left out on purpose; "
              "in the game they show blank or play silent.")
    if not_approved:
        print("\n!!! DON'T PUBLISH YET: these new sounds aren't approved by Roblox yet, so players")
        print("!!! would hear nothing (Studio still plays them for you, which is why it looks fine):")
        for name, state in not_approved:
            print(f"  {name}: {state}")
        print("Run  upload_to_roblox.bat --check  later; publish once it shows none still in review.")
    if new_sounds:
        print("\nTesting new sounds on a phone or tablet: close Roblox fully first (swipe it away) and open it")
        print("again. An app that was already open keeps a sound that failed to load silent until it restarts.")
    if not failed and not rejected and not pending and not too_big and got == len(jobs) - skipped_listed:
        print("Everything is uploaded.")
    # last: the published game may use them all (or they get shared with it)
    make_game_able_to_use(args, progress, progress_path, luau_path, creator)
    return 0 if not failed else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print("\nStopped. Your progress is saved; run it again to carry on.")
        sys.exit(130)
