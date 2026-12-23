#!/usr/bin/env python3
"""Lists the Roblox asset IDs the uploader saved for some files, so old uploads can be deleted
in the Creator Dashboard. Run it BEFORE the next upload: a new upload replaces the saved ID.

    python list_asset_ids.py characters_SONIC_X_ characters_specialAnims_sonicexe_gotcha_

Reads upload_progress.json and upload_progress_secret.json in the upload folder."""
import json, os, sys

here = os.path.dirname(os.path.abspath(__file__))
folder = os.path.join(here, "..", "upload")
prefixes = sys.argv[1:] or ["characters_SONIC_X_"]
for name in ("upload_progress.json", "upload_progress_secret.json"):
    path = os.path.join(folder, name)
    if not os.path.isfile(path):
        continue
    files = json.load(open(path, encoding="utf-8")).get("files", {})
    hits = sorted((k, r.get("assetId")) for k, r in files.items()
                  if r.get("assetId") and any(os.path.basename(k).startswith(p) for p in prefixes))
    print(f"{name}: {len(hits)} uploaded")
    for k, aid in hits:
        print(f"  {aid}  {k}")

