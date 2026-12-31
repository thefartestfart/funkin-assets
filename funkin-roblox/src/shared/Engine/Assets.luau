--!strict
-- Assets: finds the uploaded asset IDs and the generated sprite data.
--
-- Paths work like Funkin's Paths class:
--   Assets.getAtlas("mainmenu/storymode")  ->  data from Funkin.Atlases.mainmenu.storymode
--   Assets.getImage("menuBG")              ->  data from Funkin.Images.menuBG
--   Assets.getSound("scrollMenu")          ->  "rbxassetid://..." from AssetIds.Sounds
--
-- Anything that hasn't been converted or uploaded yet returns nil, and the
-- menu draws a simple stand-in instead, so the game still runs while you test.

local Funkin = script.Parent.Parent
local AssetIds = require(Funkin:WaitForChild("AssetIds")) :: any
local Names = require(script.Parent:WaitForChild("Names")) :: any
local Warm = require(script.Parent:WaitForChild("Warm")) :: any

local Assets = {}

local warned: { [string]: boolean } = {}
-- the keys asked for that have no ID yet (for Assets.missingSummary: one line a song can print)
local missingKeys: { string } = {}
local function warnOnce(key: string, message: string)
	if not warned[key] then
		warned[key] = true
		local k = string.match(key, "^imageid:(.+)$") or string.match(key, "^sound:(.+)$")
		if k then
			table.insert(missingKeys, k)
		end
		-- a file with no ID yet (still uploading, or turned down by Roblox) is expected and
		-- harmless, so it goes to the output as a plain line, not a warning
		if string.find(message, "no asset ID", 1, true) then
			print("[Funkin] " .. message)
		else
			warn("[Funkin] " .. message)
		end
	end
end

-- one line for the output: how many of the files asked for so far have no ID yet, and their keys
-- (so an upload or AssetIds paste that's missing shows at a glance); clears the list
function Assets.missingSummary(): string?
	if #missingKeys == 0 then
		return nil
	end
	local n = #missingKeys
	local shown = table.concat(missingKeys, ", ", 1, math.min(n, 60))
	table.clear(missingKeys)
	return string.format("%d file(s) have no asset ID yet (not uploaded, or the AssetIds paste is missing them): %s%s",
		n, shown, if n > 60 then ", ..." else "")
end

-- a picture the game asks for on purpose knowing it may not exist (an album with no title
-- picture, a difficulty with no picture): no warning when it's missing
function Assets.expectMissing(path: string)
	warned["atlas:" .. path] = true
	warned["image:" .. path] = true
end

local function isRealId(id: any): boolean
	return type(id) == "string" and id ~= "" and id ~= "rbxassetid://0"
end

-- Walks a folder path like "mainmenu/storymode" under `root` and requires the ModuleScript.
local function findModule(root: Instance?, path: string): any
	if not root then
		return nil
	end
	-- a picture can sit in a folder named like another picture's module (characters/pico-holding-nene
	-- and characters/pico-holding-nene/picoAndNene-DEAD), so a folder and a module can share a name:
	-- folders are walked through, and the last step takes the module
	-- every name is looked up clean (Names: erect -> harder, bf -> boy and so on), like the tool wrote it
	local parts = string.split(Names.clean(path), "/")
	local node: Instance? = root
	for i, part in parts do
		if not node then
			return nil
		end
		local last = i == #parts
		local found: Instance? = nil
		for _, child in (node :: Instance):GetChildren() do
			if child.Name == part then
				local isModule = child:IsA("ModuleScript")
				if isModule == last then
					found = child
					break
				end
				found = found or child
			end
		end
		node = found
	end
	if node and node:IsA("ModuleScript") then
		return require(node) :: any
	end
	return nil
end

-- Every picture and sound the game has asked for, so the loading screen can fetch the ones
-- it hasn't fetched yet (Loading.luau). kind is "image" or "sound".
local wanted: { [string]: string } = {}
local fetched: { [string]: boolean } = {}

local function want(id: string, kind: string)
	if not fetched[id] then
		wanted[id] = kind
	end
end

-- The pictures and sounds asked for since the last call that haven't been fetched yet,
-- as { id, kind } pairs; they count as fetched from now on.
function Assets.takeWanted(): { { id: string, kind: string } }
	local out = {}
	for id, kind in wanted do
		if not fetched[id] then
			fetched[id] = true
			table.insert(out, { id = id, kind = kind })
		end
	end
	table.clear(wanted)
	return out
end

-- Drop what was asked for but not fetched yet, without counting it as fetched: a screen that is
-- being left asked for it (the multiplayer menu's previews, say), and the next screen's loading
-- screen should wait only for that screen's own pictures and sounds. Anything dropped still loads
-- by itself when it is shown, and a later screen that asks for it again fetches it then.
function Assets.dropWanted()
	table.clear(wanted)
end

-- Forget every fetch (Reload Song): the next loading screen asks Roblox for everything again; what
-- already arrived answers at once, and what failed or never came gets another try
function Assets.forgetAllFetched()
	table.clear(fetched)
end

-- Forget that a picture or sound was fetched (it failed), so a later loading screen tries again
function Assets.forgetFetched(id: string)
	fetched[id] = nil
end

-- The file name an asset ID belongs to, such as "picture characters_boy_1" or "sound freakyMenu",
-- so a failed load can say what it was
local nameOfId: { [string]: string }? = nil
function Assets.nameOf(id: string): string?
	if not nameOfId then
		local map = {}
		for key, v in AssetIds.Images do
			map[v] = "picture " .. key
		end
		for key, v in AssetIds.Sounds do
			map[v] = "sound " .. key
		end
		nameOfId = map
	end
	return (nameOfId :: any)[id]
end

function Assets.imageId(key: string): string?
	local id = AssetIds.Images[Names.clean(key)]
	if isRealId(id) then
		want(id, "image")
		Warm.add(id) -- kept drawn while a song is on (Warm keeps only the most recently used)
		return id
	end
	return nil
end

-- like imageId, but the picture isn't kept warm (Warm.luau): a video's many sheets, which
-- Cutscene keeps ready a few seconds ahead itself
function Assets.imageIdCold(key: string): string?
	local id = AssetIds.Images[Names.clean(key)]
	if isRealId(id) then
		want(id, "image")
		return id
	end
	return nil
end

-- Ask for every page of a picture without showing it yet, so the loading screen fetches it
-- before it's needed (a note splash, a countdown picture). kind is "Atlases", "Images" or "Animate".
function Assets.prefetch(kind: string, path: string)
	local data = findModule(Funkin:FindFirstChild(kind), path)
	if data then
		for _, page in data.pages or data.tiles or {} do
			Assets.imageId(page.key)
		end
	end
end

-- Ask for a sound without playing it yet
function Assets.prefetchSound(key: string)
	local id = AssetIds.Sounds[Names.clean(key)]
	if isRealId(id) then
		want(id, "sound")
	end
end

-- long music that only one screen plays (results, game over, ringtones, loops): fetched by the
-- screen that plays it (Assets.getSound asks the loading screen for it), not at the start
local function isLongMusic(key: string): boolean
	local k = string.lower(key)
	return string.find(k, "^results") ~= nil
		or string.find(k, "gameover") ~= nil
		or string.find(k, "ringtone") ~= nil
		or string.find(k, "loop") ~= nil
		or string.find(k, "freeplayrandom") ~= nil
		or string.find(k, "stayfunky") ~= nil
		or string.find(k, "^cutscene") ~= nil
end

-- The menu sounds and short effects (not songs or long music), for the first loading screen, so
-- none plays late. Long music stayed loaded the whole game when it was all fetched here.
function Assets.prefetchAllEffects()
	for key, id in AssetIds.Sounds do
		if isRealId(id) and string.sub(key, 1, 6) ~= "songs_" and not isLongMusic(key) then
			want(id, "sound")
		end
	end
end

-- Sparrow atlas (PNG + XML converted by tools/build_assets.py)
function Assets.getAtlas(path: string): any
	local data = findModule(Funkin:FindFirstChild("Atlases"), path)
	if not data then
		warnOnce(
			"atlas:" .. path,
			"No sprite data for '" .. path .. "' yet; showing a stand-in. Run tools/build_assets.py."
		)
		return nil
	end
	-- a sheet with some pages missing (no ID yet, or turned down by Roblox) still draws: only the
	-- frames on a missing page come out blank. With no page at all, a stand-in shows instead.
	local have = 0
	for _, page in data.pages do
		if Assets.imageId(page.key) then
			have += 1
		else
			warnOnce(
				"atlasid:" .. page.key,
				"'" .. page.key .. "' has no asset ID in AssetIds.Images yet; its frames of '" .. path .. "' are blank."
			)
		end
	end
	if have == 0 then
		return nil
	end
	return data
end

-- Plain image (may be split into several tiles if bigger than 1024 px)
function Assets.getImage(path: string): any
	local data = findModule(Funkin:FindFirstChild("Images"), path)
	if not data then
		warnOnce(
			"image:" .. path,
			"No image data for '" .. path .. "' yet; showing a stand-in. Run tools/build_assets.py."
		)
		return nil
	end
	-- a picture with some tiles missing still draws the rest; with none at all, a stand-in shows
	local have = 0
	for _, tile in data.tiles do
		if Assets.imageId(tile.key) then
			have += 1
		else
			warnOnce(
				"imageid:" .. tile.key,
				"'" .. tile.key .. "' has no asset ID in AssetIds.Images yet; that part is blank."
			)
		end
	end
	if have == 0 then
		return nil
	end
	return data
end

-- Adobe Animate texture atlas (folder with Animation.json + spritemap, converted by the tool)
function Assets.getAnimate(path: string): any
	local data = findModule(Funkin:FindFirstChild("Animate"), path)
	if not data then
		warnOnce(
			"animate:" .. path,
			"No texture atlas data for '" .. path .. "' yet; showing a stand-in. Run tools/build_assets.py."
		)
		return nil
	end
	local have = 0
	for _, page in data.pages do
		if Assets.imageId(page.key) then
			have += 1
		else
			warnOnce(
				"animateid:" .. page.key,
				"'" .. page.key .. "' has no asset ID in AssetIds.Images yet; its parts of '" .. path .. "' are blank."
			)
		end
	end
	if have == 0 then
		return nil
	end
	return data
end

-- A text file from the build (e.g. "introText"), or nil
function Assets.getText(path: string): string?
	local text = findModule(Funkin:FindFirstChild("Data"), path)
	if type(text) == "string" then
		return text
	end
	warnOnce("text:" .. path, "No text data for '" .. path .. "' yet. Run tools/build_assets.py.")
	return nil
end

-- A music track's tempo info, from <track>-metadata.json (made by the tool), or nil
function Assets.getMusicMeta(key: string): any
	local data = findModule(Funkin:FindFirstChild("Data"), "MusicMeta/" .. key)
	return data
end

-- True if the tool made sprite data for this path (no warning if not).
-- kind is "Atlases", "Images" or "Animate".
function Assets.hasData(kind: string, path: string): boolean
	return findModule(Funkin:FindFirstChild(kind), path) ~= nil
end

-- True if the tool made data for this path and every picture it uses has an asset ID
-- (no warning either way). kind is "Atlases", "Images" or "Animate".
function Assets.isReady(kind: string, path: string): boolean
	local data = findModule(Funkin:FindFirstChild(kind), path)
	if not data then
		return false
	end
	for _, page in data.pages or data.tiles or {} do
		if not Assets.imageId(page.key) then
			return false
		end
	end
	return true
end

-- True if the tool made data for this path and at least one of its pictures has an asset ID (no
-- warning either way). A sheet with some pages missing (Roblox rejected one, or it isn't uploaded
-- yet) still draws: getAtlas and getAnimate leave the missing pages' parts blank.
function Assets.isUsable(kind: string, path: string): boolean
	local data = findModule(Funkin:FindFirstChild(kind), path)
	if not data then
		return false
	end
	local pages = data.pages or data.tiles or {}
	if #pages == 0 then
		return true
	end
	for _, page in pages do
		if Assets.imageId(page.key) then
			return true
		end
	end
	return false
end

-- Story mode level data (data/levels/<id>.json, converted by the tool), or nil
function Assets.getLevel(id: string): any
	return findModule(Funkin:FindFirstChild("Data"), "Levels/" .. id)
end

-- Every level id that has data
function Assets.listLevelIds(): { string }
	local ids = {}
	local data = Funkin:FindFirstChild("Data")
	local folder = data and data:FindFirstChild("Levels")
	if folder then
		for _, child in folder:GetChildren() do
			if child:IsA("ModuleScript") then
				table.insert(ids, child.Name)
			end
		end
	end
	return ids
end

-- Any converted data module under Data, e.g. Assets.getData("Albums/volume1"), or nil
function Assets.getData(path: string): any
	return findModule(Funkin:FindFirstChild("Data"), path)
end

-- A song's metadata, one table per variation ({ default = ..., harder = ... }), or nil
function Assets.getSong(id: string): any
	return findModule(Funkin:FindFirstChild("Data"), "Songs/" .. id)
end

-- true if the build tool made this sound file (it may still be waiting for its ID)
function Assets.hasSoundKey(key: string): boolean
	return AssetIds.Sounds[Names.clean(key)] ~= nil
end

-- sounds Roblox wouldn't give this session (still in review, removed, or not allowed): the song
-- audio then plays from its other files (see SongAudio), and these are treated as having no ID
local failedSounds: { [string]: boolean } = {}
function Assets.markSoundFailed(key: string)
	failedSounds[Names.clean(key)] = true
end

-- true when the sound has a working asset ID (not a missing or 0 one, as a rejected upload gets)
function Assets.hasRealSound(key: string): boolean
	key = Names.clean(key)
	return isRealId(AssetIds.Sounds[key]) and not failedSounds[key]
end

function Assets.getSound(key: string): string?
	key = Names.clean(key)
	local id = AssetIds.Sounds[key]
	if isRealId(id) and not failedSounds[key] then
		want(id, "sound")
		return id
	end
	warnOnce("sound:" .. key, "Sound '" .. key .. "' has no asset ID in AssetIds.Sounds yet; it will be silent.")
	return nil
end

return Assets
