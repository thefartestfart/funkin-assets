# Uploading all the art and sounds to Roblox

`upload_to_roblox.py` sends every picture in `images\` and every sound in `audio\` to
Roblox, 50 at a time, and writes each Roblox ID into `upload\AssetIds_secret.luau` for you.
If it stops halfway, run it again: files that already have an ID are skipped.

**Since Dec 28 the account that used to be "secret" (3692890386) is the main account.**
`upload_to_roblox.bat` now uploads to it and uses its files: `upload\AssetIds_secret.luau`,
`upload\upload_progress_secret.json`, `tools\secret_account_skip.txt` and the rejected lists.
It is the only uploader now (`upload_to_secret_account.bat` was removed). The old account
(12253444097) and its `upload_progress.json` / `AssetIds.luau` are no longer used.
After an upload, paste `upload\AssetIds_secret.luau` into ReplicatedStorage > Funkin > AssetIds.

## One-time setup

### 1. Install Python
1. Go to https://www.python.org/downloads/ and download the latest Python for Windows.
2. Run the installer. On the first screen, **tick "Add python.exe to PATH"**, then click
   **Install Now**.

You don't need to install anything else.

### 2. Make a Roblox API key
1. Go to create.roblox.com, sign in, open the **Creator Dashboard** and find the
   **API Keys** page (under Open Cloud).
2. Click **Create API Key** and name it something like `funkin-uploader`.
3. Under **Access Permissions**, open **Select API System** and pick **Assets**.
   In **Select Operations**, tick **Read** and **Write**.
4. Leave **Restrict IP addresses** off (that's fine for a key you only use on your PC).
   You can set an expiration date if you like.
5. Click **Save & Generate key**, then **copy the key**. Roblox only shows it once.
   Keep it to yourself: anyone with it can upload to your account.

The uploader never saves your key. It asks for it each time, and what you paste stays
hidden.

### 3. Your Roblox user ID
The uploader keeps uploading to the account it used last time (saved in
`upload/upload_progress.json`), so you don't type it. On a first run it uses account
**12253444097** (set as `DEFAULT_USER_ID` near the top of `upload_to_roblox.py`). To use another
account, run it with `--user` and that account's ID. If the account changes from the last run,
it starts over: every file is uploaded again to the new account, and the old IDs are cleared
from `AssetIds.luau`.

To find an account's ID, open its Roblox profile in a browser. The number in the address is your user ID:
`roblox.com/users/`**`123456789`**`/profile`.

To upload to a group instead, use the group's ID (the number in the group's address) and
type it as `g` plus the number, for example `g987654`. The key must belong to an account
that's allowed to upload to that group.

**Upload as the same account (or group) that owns your game.** Roblox only lets a sound
play in games owned by whoever uploaded it.

## Running it

1. Put `upload_to_roblox.py` and `upload_to_roblox.bat` in the folder that holds the
   `images` and `audio` folders (the `roblox-upload` folder from the GitHub zip).
2. Double-click `upload_to_roblox.bat`.
3. Paste your API key (right-click pastes in the black window) and press Enter.
4. Wait. Each line shows one batch of 50. The whole set is about 4274 files (3960 pictures and 314 sounds); files that are already uploaded are skipped.

When it ends you get a short summary, and a new `AssetIds.luau` sits next to the
`images` folder (if you run it inside the full `funkin-roblox` folder instead, it updates
`src\shared\AssetIds.luau` in place).

### Putting the IDs in your game
1. Open `AssetIds.luau` in Notepad, press Ctrl+A, then Ctrl+C.
2. In Roblox Studio, open `ReplicatedStorage > Funkin > AssetIds`, select everything in it,
   and paste over it.
3. Save the place and press Play.

## Roblox limits to know about

- **Sounds have a monthly limit.** Roblox's audio page says ID-verified accounts can upload
  2,000 free sounds every 30 days, and accounts without ID verification 100. Your account
  is ID-verified, so all 184 sounds in this set (34 menu and game sounds plus 150 song
  files) fit in one run. If Roblox ever answers with a quota message
  anyway, the pictures still upload; run the uploader again later and it only sends what's
  missing.
- **Sounds can be up to 7 minutes long**, and every file must be under 20 MB.
- **Moderation.** Roblox checks every upload. A file "in review" already has its ID in
  `AssetIds.luau` but may show blank in the game until Roblox approves it. A file Roblox
  rejects is listed in the summary and keeps `rbxassetid://0`.
- **Images, not decals.** The uploader makes *Image* assets, whose IDs work straight from
  scripts. (A *Decal* upload gives a different ID that scripts can't use.)
- **Speed limits.** Roblox doesn't publish an exact upload rate. When Roblox says "too many
  requests", the uploader pauses and tries again by itself, so a run can slow down for a
  bit. That's normal.
- The Assets API is marked **Beta** by Roblox, so its behaviour could change.

## If something goes wrong

- **"Roblox refused the API key"**: the key was cut off when copying, has expired, or
  doesn't have **Assets** with **Read** and **Write**. Make a new one.
- **A few files failed**: run the uploader again. It retries only the files without an ID.
- **"still processing"**: Roblox hadn't finished those yet. Run it again to collect their
  IDs; they won't be uploaded twice.
- **"Failed to load" in the game**: the loading screen names each file that failed, such as
  `picture characters_boy_1` or `sound freakyMenu`. Two things usually cause it:
  - **Old or broken IDs.** Double-click `check_and_fix_assets.bat` (the same as
    `upload_to_roblox.bat --check`). It asks Roblox about every picture and sound that has an ID.
    Any ID that Roblox doesn't know, or that was made on another account (an old or banned one),
    is dropped and that file is uploaded again on your account. Files still in review are listed.
    Files that moderation rejected are kept on a rejected list and are not sent again. Paste the new `AssetIds.luau` into Studio afterwards.
  - **Sounds owned by another account.** Roblox only plays a sound in places owned by the
    account (or group) that uploaded it. Open the place in Studio while signed in to the
    uploading account and publish it from there, or give the place permission to use the
    sounds on each sound's page in the Creator Hub.
- Files that Roblox's moderation rejected are never sent again by themselves, because sending
  rejected files over and over can get the account in trouble. They are listed in
  `upload/rejected_assets.txt`. In the game a rejected sound plays silent (the song still runs in
  time with the notes) and a rejected picture shows blank. A rejected file whose content changes
  counts as a new file and is sent once. To send the same rejected files again anyway, run
  `upload_to_roblox.bat --retry-failed`.

## Extras

These are typed in a command window opened in the same folder, after the file name.

- `upload_to_roblox.bat --dry-run` lists what it would send without sending anything.
- `upload_to_roblox.bat --only images` or `--only audio` sends one kind.
- `upload_to_roblox.bat --user 123456789` skips the user ID question.
- You can also set the key in a `ROBLOX_API_KEY` environment variable instead of pasting it.
- `upload_progress.json` keeps every ID received so far. Don't delete it until everything
  is in your game.
- Lost `upload_progress.json`? Run `check_and_fix_assets.bat` (not the plain uploader first).
  With no progress file, the uploader starts from `tools/known_uploads_main.json` (the files
  already on the main account and which version of each file its ID was made from), so only
  files that changed since, and new ones, are sent. If you have an `AssetIds.luau` from your
  older copy of the project, put it in the `upload` folder as `AssetIds_old.luau` first: IDs
  you made after the last copy you sent are then kept too.

## Letting your published game use the assets (share_assets_with_game.bat)

Roblox plays an uploaded sound only in games owned by the account (or group)
that uploaded it. If your game is published from that same account, everyone
already gets every picture and sound and you don't need this.

If the game is published from another account or a group, double-click
`share_assets_with_game.bat`, paste your game's link, then paste an API key
made by the account that uploaded the assets. The key needs the Asset
Permissions API with Write (asset-permissions:write). It gives your game
permission to use every ID in AssetIds.luau, 50 at a time, and remembers what
it has done in `upload/share_progress.json`. A grant can't be taken back.
