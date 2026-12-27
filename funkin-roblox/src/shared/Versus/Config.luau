--!strict
-- Versus (1v1 multiplayer): the picks a player can make in the lobby, and the network's names.
-- Shared by the lobby, the song and the server, so all three agree on the ids.

local Config = {}

-- the one RemoteEvent both ways: client:FireServer(action, data), server:FireClient(player, action, data)
Config.REMOTE_FOLDER = "FunkinNet"
Config.REMOTE_EVENT = "Versus"

-- the cross-server quick match queue (MemoryStoreService sorted map)
Config.QUEUE_MAP = "FunkinQuickMatchV1"
Config.QUEUE_ENTRY_SECONDS = 45 -- an entry lives this long unless it's refreshed
Config.QUEUE_REFRESH_SECONDS = 15
Config.QUEUE_POLL_SECONDS = 3
Config.LOCAL_FIRST_SECONDS = 2 -- wait this long for someone in this server before looking at others
Config.ARRIVAL_TIMEOUT_SECONDS = 40 -- how long a claimed player waits for the other to arrive

-- how far ahead the song starts once both are matched (the VS screen plays meanwhile)
Config.START_DELAY_SECONDS = 6
-- the countdown waits until both players have loaded the song, then starts this far ahead
Config.READY_LEAD_SECONDS = 1.5
-- the longest the countdown waits for the other player to finish loading
Config.READY_TIMEOUT_SECONDS = 45
-- the other player's notes are shown this much later than the song, so their hits (sent over
-- the network) arrive before their notes reach the receptors
Config.REMOTE_DISPLAY_DELAY_MS = 300

-- songs both players can be given: every song and mix in the game with a chart, in Freeplay's week
-- order. An entry's id is the song id, with ":<variation>" for another mix ("sky:pico"); each entry
-- carries the difficulties its charts have.
local WEEK_ORDER = {
	"tutorial",
	"week1",
	"week2",
	"week3",
	"week4",
	"week5",
	"week6",
	"week7",
	"weekend1",
	"bonusweek",
	"DpzKapiKapiWeek1",
	"DpzKapiKapiWeek2",
	"DpzKapikapiWeekGNW",
	"weekSky",
	"dissonance",
	"hijinx",
	"Rerun Week",
	"1round1",
	"2final2",
	"3freeplay3",
	"4extras4",
	"2weekg2",
	"clown",
	"expurgation",
	"dpz_unknown",
	"miku1learning",
	"miku2concert",
	"miku3freeplay",
}
-- songs that don't play as a plain 1v1 chart (Blazin is fought with punches, not arrows)
local NOT_FOR_VERSUS = { blazin = true }
-- one mix of a song left out (the original Final Escape: only its MiiniStar Mix is offered, as in Freeplay)
local NOT_FOR_VERSUS_MIX = { ["final-escape:OFFICIAL"] = true }
local DIFF_ORDER = { "easy", "normal", "hard", "harder", "nightmare", "maniac", "extras", "old" }
local VARIATION_NAMES = { pico = "Pico Mix", harder = "Harder", bf = "Boy Mix" }

-- STAGE_HOME[stage]: the player and opponent of the first song that uses that background, so a
-- background the placement table has no measurements for can be measured with its own pair
Config.STAGE_HOME = {} :: { [string]: { boy: string, dad: string } }
-- CHAR_HOME[character]: the first song it sings in: that song's background, its side there and the
-- character on the other side, so a pick can be as big next to its rival as it is in its own song
Config.CHAR_HOME = {
	-- characters that only come in mid-song (Last Chance's Change Character events): where they
	-- first sing and who stands across from them there
	beastzalgosonic = { stage = "last-chance-sonic-mad", slot = "dad", partner = "sunshinetails" },
	zalgosonic = { stage = "last-chance-sonic-mad", slot = "dad", partner = "sunshinetails" },
	sunshinetails = { stage = "last-chance-sonic-mad", slot = "boy", partner = "zalgosonic" },
	zalgotails = { stage = "last-chance-pixel", slot = "dad", partner = "sunshinesonic" },
	beastzalgotails = { stage = "last-chance-pixel-mad", slot = "dad", partner = "sunshinesonic" },
	sunshineeggman = { stage = "last-chance-eggman", slot = "boy", partner = "zalgosonic" },
	beastzalgosonic2 = { stage = "last-chance-final", slot = "dad", partner = "sunshinetails" },
} :: { [string]: { stage: string, slot: string, partner: string } }

-- each week's mod, for the song list's MOD row (a song goes with the first week that has it)
local MOD_OF_WEEK: { [string]: string } = {
	tutorial = "base",
	week1 = "base",
	week2 = "base",
	week3 = "base",
	week4 = "base",
	week5 = "base",
	week6 = "base",
	week7 = "base",
	weekend1 = "weekend",
	bonusweek = "whitty",
	DpzKapiKapiWeek1 = "kapi",
	DpzKapiKapiWeek2 = "kapi",
	DpzKapikapiWeekGNW = "kapi",
	dpz_unknown = "kapi",
	dissonance = "dissonance",
	weekSky = "sky",
	["1round1"] = "exe",
	["2final2"] = "exe",
	["3freeplay3"] = "exe",
	["4extras4"] = "exe",
	["Rerun Week"] = "rerun",
	["2weekg2"] = "garcello",
	clown = "tricky",
	expurgation = "tricky",
	hijinx = "hijinx",
	miku1learning = "miku",
	miku2concert = "miku",
	miku3freeplay = "miku",
}
Config.MODS = {
	{ id = "all", name = "All Mods" },
	{ id = "base", name = "Base Game" },
	{ id = "weekend", name = "Weekend 1" },
	{ id = "whitty", name = "Whitty" },
	{ id = "kapi", name = "Kapi" },
	{ id = "dissonance", name = "Dissonance" },
	{ id = "sky", name = "Sky" },
	{ id = "exe", name = "Vs. Sonic.exe" },
	{ id = "rerun", name = "Secret of Rerun" },
	{ id = "garcello", name = "Garcello" },
	{ id = "tricky", name = "Tricky" },
	{ id = "hijinx", name = "Hijinx" },
	{ id = "miku", name = "Miku" },
	{ id = "other", name = "Other" },
}
-- (songs no week lists: the mod they come from)
local modOfSong: { [string]: string } = { scenecore = "sky" }

local function buildSongs(): { any }
	local Data = script.Parent.Parent:FindFirstChild("Data")
	local charts = Data and Data:FindFirstChild("Charts")
	local songsData = Data and Data:FindFirstChild("Songs")
	local levels = Data and Data:FindFirstChild("Levels")
	if not charts then
		return { { id = "bopeebo", name = "Bopeebo", difficulties = { "easy", "normal", "hard" } } }
	end
	local order: { string } = {}
	local seen: { [string]: boolean } = {}
	local function add(songId: string)
		if not seen[songId] and charts:FindFirstChild(songId) and not NOT_FOR_VERSUS[songId] then
			seen[songId] = true
			table.insert(order, songId)
		end
	end
	for _, weekId in WEEK_ORDER do
		local m = levels and levels:FindFirstChild(weekId)
		if m and m:IsA("ModuleScript") then
			local ok, level = pcall(require, m)
			if ok and type(level) == "table" and type(level.songs) == "table" then
				for _, songId in level.songs do
					add(songId)
					if not modOfSong[songId] then
						modOfSong[songId] = MOD_OF_WEEK[weekId]
					end
				end
			end
		end
	end
	local rest = {}
	for _, f in charts:GetChildren() do
		if not seen[f.Name] then
			table.insert(rest, f.Name)
		end
	end
	table.sort(rest)
	for _, songId in rest do
		add(songId)
	end

	local list = {}
	for _, songId in order do
		local meta: any = nil
		local sm = songsData and songsData:FindFirstChild(songId)
		if sm and sm:IsA("ModuleScript") then
			local ok, d = pcall(require, sm)
			meta = if ok and type(d) == "table" then d else nil
		end
		local folder = charts:FindFirstChild(songId) :: Instance
		local variations = {}
		for _, v in folder:GetChildren() do
			table.insert(variations, v.Name)
		end
		table.sort(variations, function(a, b)
			if a == "default" or b == "default" then
				return a == "default"
			end
			return a < b
		end)
		local baseName = (meta and meta.default and meta.default.songName) or songId
		if meta then
			for _, vm in meta do
				local pd = type(vm) == "table" and vm.playData
				local ch = pd and pd.characters
				if type(pd) == "table" and type(pd.stage) == "string" and type(ch) == "table" then
					if
						not Config.STAGE_HOME[pd.stage]
						and type(ch.player) == "string"
						and type(ch.opponent) == "string"
					then
						Config.STAGE_HOME[pd.stage] = { boy = ch.player, dad = ch.opponent }
					end
					-- (each character's first song: how big it is there next to the other one)
					if type(ch.player) == "string" and type(ch.opponent) == "string" then
						if not Config.CHAR_HOME[ch.opponent] then
							Config.CHAR_HOME[ch.opponent] = { stage = pd.stage, slot = "dad", partner = ch.player }
						end
						if not Config.CHAR_HOME[ch.player] then
							Config.CHAR_HOME[ch.player] = { stage = pd.stage, slot = "boy", partner = ch.opponent }
						end
					end
				end
			end
		end
		for _, variation in variations do
			local diffs = {}
			for _, d in DIFF_ORDER do
				if folder[variation]:FindFirstChild(d) then
					table.insert(diffs, d)
				end
			end
			for _, m in folder[variation]:GetChildren() do
				if not table.find(diffs, m.Name) then
					table.insert(diffs, m.Name)
				end
			end
			if #diffs > 0 and not NOT_FOR_VERSUS_MIX[songId .. ":" .. variation] then
				local name = (meta and meta[variation] and meta[variation].songName) or baseName
				if variation ~= "default" and name == baseName then
					name ..= " (" .. (VARIATION_NAMES[variation] or variation) .. ")"
				end
				table.insert(list, {
					mod = modOfSong[songId] or (if string.sub(songId, 1, 4) == "dpz_" then "kapi" else "other"),
					id = if variation == "default" then songId else songId .. ":" .. variation,
					name = name,
					songId = songId,
					variation = variation,
					difficulties = diffs,
				})
			end
		end
	end
	return list
end
Config.SONGS = buildSongs()

do
	local has: { [string]: boolean } = { all = true }
	for _, e in Config.SONGS do
		has[e.mod or "other"] = true
	end
	local mods = {}
	for _, m in Config.MODS do
		if has[m.id] then
			table.insert(mods, m)
		end
	end
	Config.MODS = mods
end

-- the songs of one mod ("all" for every song)
function Config.songsOfMod(mod: string?): { any }
	if mod == nil or mod == "all" then
		return Config.SONGS
	end
	local out = {}
	for _, e in Config.SONGS do
		if e.mod == mod then
			table.insert(out, e)
		end
	end
	return if #out > 0 then out else Config.SONGS
end

local songById: { [string]: any } = {}
for _, e in Config.SONGS do
	songById[e.id] = e
end

-- the song, mix and difficulties of a song entry's id
function Config.songEntry(id: string): any?
	return songById[id]
end

-- the difficulties of a song entry, as a picker list
function Config.difficultyList(songEntryId: string): { any }
	local e = songById[songEntryId]
	local out = {}
	for _, d in (e and e.difficulties) or { "hard" } do
		table.insert(out, { id = d, name = string.upper(string.sub(d, 1, 1)) .. string.sub(d, 2) })
	end
	return out
end

-- the difficulty to use for a song: the one asked for when it has it, else Hard, else its first
function Config.pickDifficulty(songEntryId: string, wanted: string?): string
	local e = songById[songEntryId]
	local diffs = (e and e.difficulties) or { "hard" }
	if wanted and table.find(diffs, wanted) then
		return wanted
	end
	if table.find(diffs, "hard") then
		return "hard"
	end
	return diffs[1] or "hard"
end

-- characters to play as (each one sings in all four directions)
Config.CHARACTERS = {
	{ id = "boy", name = "Boy" },
	{ id = "pico-playable", name = "Pico" },
	{ id = "dad", name = "Daddy Dearest" },
	{ id = "spooky", name = "Skid and Pump" },
	{ id = "monster", name = "Monster" },
	{ id = "senpai", name = "Senpai" },
	{ id = "spirit", name = "Spirit" },
	{ id = "tankman", name = "Tankman" },
	{ id = "darnell", name = "Darnell" },
	{ id = "whitty", name = "Whitty" },
	{ id = "dpz_kapi", name = "Kapi" },
	{ id = "sky", name = "Sky" },
	{ id = "boy-pixel", name = "Boy (Pixel)" },
	{ id = "boy-christmas", name = "Boy (Christmas)" },
	{ id = "boy-car", name = "Boy (Limo)" },
	{ id = "pico", name = "Pico (Week 3)" },
	{ id = "pico-christmas", name = "Pico (Christmas)" },
	{ id = "pico-pixel", name = "Pico (Pixel)" },
	{ id = "mom-car", name = "Mommy Mearest" },
	{ id = "parents-christmas", name = "Mom and Dad" },
	{ id = "monster-christmas", name = "Monster (Christmas)" },
	{ id = "senpai-angry", name = "Angry Senpai" },
	{ id = "whitty-ballistic", name = "Whitty (Ballistic)" },
	{ id = "dpz_kapi-angry", name = "Kapi (Angry)" },
	{ id = "dpz_kapi-new", name = "Kapi (Week 2)" },
	{ id = "dpz_kapi_gnw", name = "Game & Watch" },
	{ id = "skyanxious", name = "Sky (Anxious)" },
	{ id = "skymanifest", name = "Sky (Manifest)" },
	{ id = "scenecoresky", name = "Sky (Scenecore)" },
	{ id = "skymanifest-wet", name = "Sky (Manifest, Wet)" },
	-- Sonic.exe Rerun
	{ id = "BFrerunEXE", name = "Boy (Rerun)" },
	{ id = "sunky1", name = "Sunky" },
	{ id = "bfsunky", name = "Boy (Sunky)" },
	{ id = "stranger", name = "Stranger" },
	{ id = "pump", name = "Pump" },
	{ id = "ct", name = "Tails (Twisted)" },
	{ id = "sonicexePerspective", name = "Sonic.exe" },
	{ id = "piracy-sonic", name = "Anti-Piracy Sonic" },
	{ id = "danger", name = "Danger" },
	{ id = "markiplier", name = "Markiplier" },
	{ id = "nes", name = "NES Sonic" },
	{ id = "neseggman", name = "Eggman (NES)" },
	{ id = "diablo", name = "Diablo" },
	{ id = "sunshinesonic", name = "Sunshine Sonic" },
	{ id = "sunshinetails", name = "Sunshine Tails" },
	{ id = "sunshineeggman", name = "Sunshine Eggman" },
	{ id = "zalgosonic", name = "Zalgo" },
	{ id = "zalgotails", name = "Zalgo Tails" },
	{ id = "fakerzalgotails", name = "Faker Zalgo Tails" },
	{ id = "beastzalgosonic", name = "Beast Zalgo" },
	{ id = "beastzalgotails", name = "Beast Zalgo Tails" },
	{ id = "bfexe", name = "Boy (EXE)" },
	{ id = "boy-sh", name = "Boy (Twisted)" },
	{ id = "diabloreverse", name = "Diablo (Reverse)" },
	{ id = "sunky2", name = "Sunky (Fiddle Riddle)" },
	{ id = "sunshineExe", name = "Sunshine.exe" },
	{ id = "beastzalgosonic2", name = "Beast Zalgo (Phase 2)" },
	{ id = "garcello", name = "Garcello" },
	{ id = "garcellotired", name = "Garcello (Weak)" },
	{ id = "garcelloghosty", name = "Garcello (Ghosty)" },
	{ id = "tricky", name = "Tricky" },
	{ id = "trickyMask", name = "Tricky (Mask)" },
	{ id = "trickyH", name = "Tricky (Hellclown)" },
	{ id = "exTricky", name = "Tricky (Expurgation)" },
	{ id = "bfhell", name = "Boy (Hellclown)" },
	{ id = "sonicexe", name = "Sonic.exe" },
	{ id = "sonicexep2", name = "Sonic.exe (Act 2)" },
	{ id = "tails", name = "Tails.exe" },
	{ id = "knux", name = "Knuckles.exe" },
	{ id = "eggy", name = "Eggman.exe" },
	{ id = "lordx", name = "Lord X" },
	{ id = "xterion", name = "X-Terion" },
	{ id = "faker", name = "Faker" },
	{ id = "exefaker", name = "Faker (Exe)" },
	{ id = "tailsdoll", name = "Tails Doll" },
	{ id = "fleetway", name = "Fleetway Super Sonic" },
	{ id = "starved", name = "Starved" },
	{ id = "Furnace", name = "Furnace" },
	{ id = "Needlemouse", name = "Needlem0use" },
	{ id = "fatal-sonic", name = "Fatal Error" },
	{ id = "sunky", name = "Sunky.MPEG" },
	{ id = "xenofinal", name = "Xenophanes (Final Escape)" },
	{ id = "exeCHRISTMAS", name = "Exe (Christmas)" },
	{ id = "sonic-beast", name = "Xenophanes (Triple Trouble)" },
	{ id = "sonic_exenew", name = "Sonic.exe (Slaybells)" },
	{ id = "sonicexefake", name = "Sonic.exe (Fake)" },
	{ id = "lordxold", name = "Lord X (OG)" },
	{ id = "p2doll", name = "Tails Doll (Phase 2)" },
	{ id = "needlemouse-corrupted", name = "Needlem0use (Act 3)" },
	{ id = "sunky-og", name = "Sunky.MPEG (OG)" },
	{ id = "garcellodead", name = "Garcello (Dead)" },
	{ id = "bfsaturn", name = "Boy (Sega Saturn)" },
	{ id = "boy-encore", name = "Boy (Encore)" },
	{ id = "boy-endless", name = "Boy (Endless)" },
	{ id = "boy-fatal", name = "Boy (Fatality)" },
	{ id = "boy-needle", name = "Boy (Needlem0use)" },
	{ id = "boy-sunkeh", name = "Boy (Milk)" },
	-- the Miku mod (Carol, who sits on the speakers, is left out at the user's word)
	{ id = "miku", name = "Miku" },
	{ id = "miku-voca", name = "Miku (Voca)" },
	{ id = "boy-voca", name = "Boy (Voca)" },
	{ id = "miku-tricky", name = "Tricky (Miku)" },
}

-- picks whose art faces the other way from Boy once placed (their mods draw or turn them unusually):
-- they're turned around on the card and in a match, so every pick faces the same way as Boy
Config.FACE_FIX = {
	ct = true, -- Tails (Twisted)
	["piracy-sonic"] = true,
	danger = true,
	nes = true,
	sunshinesonic = true,
	sunshinetails = true,
	zalgosonic = true,
	zalgotails = true,
	fakerzalgotails = true,
	beastzalgotails = true,
	beastzalgosonic = true,
	["boy-sh"] = true, -- Boy (Twisted)
	xterion = true,
	starved = true,
	sonicexefake = true,
	["sunky-og"] = true,
}

-- backgrounds (only the player who picked it sees it)
-- (left out at the user's word, in multiplayer only: Powerjack's and Prey's (Stardust Speedway)
-- backgrounds and every Last Chance background; they stay in their own songs)
Config.STAGES = {
	{ id = "mainStage", name = "Stage" },
	{ id = "spookyMansion", name = "Spooky Mansion" },
	{ id = "phillyTrain", name = "Philly" },
	{ id = "limoRide", name = "Limo" },
	{ id = "mallXmas", name = "Mall" },
	{ id = "school", name = "School" },
	{ id = "schoolEvil", name = "Evil School" },
	{ id = "tankmanBattlefield", name = "Battlefield" },
	{ id = "phillyStreets", name = "Philly Streets" },
	{ id = "whittyAlley", name = "Whitty's Alley" },
	{ id = "dpz_kapiArcade", name = "Arcade" },
	{ id = "theShift", name = "The Shift" },
	{ id = "mainStageHarder", name = "Stage (Harder)" },
	{ id = "spookyMansionHarder", name = "Spooky Mansion (Harder)" },
	{ id = "phillyTrainHarder", name = "Philly (Harder)" },
	{ id = "limoRideHarder", name = "Limo (Harder)" },
	{ id = "mallXmasHarder", name = "Mall (Harder)" },
	{ id = "schoolHarder", name = "School (Harder)" },
	{ id = "schoolEvilHarder", name = "Evil School (Harder)" },
	{ id = "tankmanBattlefieldHarder", name = "Battlefield (Harder)" },
	{ id = "phillyStreetsHarder", name = "Philly Streets (Harder)" },
	{ id = "dpz_kapiArcadeNew", name = "Arcade (New)" },
	{ id = "dpz_kapiArcadeSunset", name = "Arcade Sunset" },
	{ id = "dpz_kapiArcadeClosed", name = "Arcade (Closed)" },
	{ id = "theShiftHarder", name = "The Shift (Harder)" },
	{ id = "theShiftDark", name = "The Shift (Dark)" },
	{ id = "theShiftScenecore", name = "Scenecore" },
	{ id = "woods", name = "Woods" },
	{ id = "sunky", name = "Sunky" },
	{ id = "smoke", name = "Smoke" },
	{ id = "strangeAlley", name = "Strange Alley" },
	{ id = "strangeAlleyHarder", name = "Strange Alley (Harder)" },
	{ id = "strangeAlleyHarderRain", name = "Strange Alley (Rain)" },
	{ id = "strangeAlleyHarderStorming", name = "Strange Alley (Storm)" },
	{ id = "strangeAlleyHarderSunset", name = "Strange Alley (Sunset)" },
	{ id = "strangeAlleyMorning", name = "Strange Alley (Morning)" },
	{ id = "strangeAlleySmokey", name = "Strange Alley (Smoke)" },
	{ id = "nevada", name = "Nevada" },
	{ id = "nevadaM", name = "Nevada (Madness)" },
	{ id = "nevadaSpook", name = "Nevada (Hellclown)" },
	{ id = "auditorHell", name = "Auditor Hell" },
	{ id = "hill", name = "Hill" },
	{ id = "hillAct2", name = "Hill (Act 2)" },
	{ id = "hillAct3", name = "Hill (Act 3)" },
	{ id = "hillX", name = "Hill X" },
	{ id = "hillXMAS", name = "Hill (Christmas)" },
	{ id = "zone", name = "Zone" },
	{ id = "zoneAct2", name = "Zone (Act 2)" },
	{ id = "eggLab", name = "Eggman's Lab" },
	{ id = "emeraldChamber", name = "Emerald Chamber" },
	{ id = "majinForest", name = "Majin Forest" },
	{ id = "dancefloor", name = "Dance Floor" },
	{ id = "marbleZone", name = "Marble Zone" },
	{ id = "spotlight", name = "Spotlight" },
	{ id = "spotlightX", name = "Spotlight (X-Terion)" },
	{ id = "darkness", name = "Darkness" },
	{ id = "launchbase", name = "Launch Base Zone" },
	{ id = "finalZoneErect", name = "Final Act" },
	{ id = "whittyAlleyHarder", name = "Whitty's Alley (Harder)" },
	{ id = "whittyAlleyBallistic", name = "Whitty's Alley (Ballistic)" },
	{ id = "dpz_kapiArcadeReallyClosed", name = "Arcade (Really Closed)" },
	{ id = "dpz_kapiGNWZone", name = "Flat Zone" },
	{ id = "theShiftDarkHarder", name = "The Shift (Dark, Harder)" },
	{ id = "theShiftManifest", name = "The Shift (Manifest)" },
	{ id = "theShiftManifestHarder", name = "The Shift (Manifest, Harder)" },
	{ id = "nes", name = "NES" },
	{ id = "piracy", name = "Piracy" },
	{ id = "twisted", name = "Twisted" },
	{ id = "dancefloorOG", name = "Dance Floor (OG)" },
	{ id = "finalZoneHarder", name = "Final Act (Harder)" },
	{ id = "twist2", name = "Twisted (Part 2)" },
	{ id = "diabloforest", name = "Diablo (Forest)" },
	{ id = "diablopraia", name = "Diablo (Beach)" },
	{ id = "diablopraiaburns", name = "Diablo (Burning Beach)" },
	{ id = "diablofinal", name = "Diablo (Final)" },
	{ id = "hide and seek", name = "Hide and Seek" },
	-- the Miku mod
	{ id = "mikuExpo", name = "Miku Expo" },
	{ id = "mikuExpoVoca", name = "Miku Expo (Voca)" },
	{ id = "mikuConcert", name = "Miku Concert" },
}

-- note skins and note splashes (both are note styles)
Config.NOTESKINS = {
	{ id = "funkin", name = "Funkin" },
	{ id = "pixel", name = "Pixel" },
	{ id = "dissonance", name = "Dissonance" },
	{ id = "exe", name = "Sonic.exe" },
	{ id = "rerun", name = "Rerun" },
	{ id = "Twist", name = "Twisted" },
	{ id = "Sunky", name = "Sunky" },
	{ id = "stranger", name = "Stranger" },
	{ id = "seek", name = "Hide and Seek" },
	{ id = "sonicblue", name = "Sonic Blue" },
	{ id = "lastchance", name = "Last Chance" },
	{ id = "miku", name = "Miku" },
}
-- splashes: only the styles that have splash art of their own
Config.SPLASHES = {
	{ id = "funkin", name = "Funkin" },
	{ id = "pixel", name = "Pixel" },
	{ id = "dissonance", name = "Dissonance" },
	{ id = "Twist", name = "Twisted" },
}

Config.DEFAULT_LOADOUT = {
	character = "boy",
	cpuCharacter = "random",
	side = "right",
	stage = "mainStage",
	noteskin = "funkin",
	splash = "funkin",
	mod = "all",
	song = "bopeebo",
	difficulty = "hard",
}

-- who the CPU plays as in Vs CPU: anyone, or a pick at random
Config.CPU_CHARACTERS = { { id = "random", name = "Random" } }
for _, c in Config.CHARACTERS do
	table.insert(Config.CPU_CHARACTERS, c)
end

-- who stands behind the players on each background
local GIRLS: { [string]: string } = {
	school = "girl-pixel",
	schoolEvil = "girl-pixel",
	schoolHarder = "girl-pixel",
	schoolEvilHarder = "girl-pixel",
	mallXmas = "girl-christmas",
	mallXmasHarder = "girl-christmas",
	mallEvil = "girl-christmas",
	tankmanBattlefield = "girl-tankmen",
	tankmanBattlefieldHarder = "girl-tankmen",
	phillyStreets = "nene",
	phillyStreetsHarder = "nene",
	phillyBlazin = "none",
	limoRide = "girl-car",
	limoRideHarder = "girl-car",
	whittyAlleyHarder = "nene-standing",
	whittyAlleyBallistic = "girl-standing",
	dpz_kapiArcade = "dpz_kapi_girl",
	dpz_kapiArcadeNew = "dpz_kapi_girl",
	dpz_kapiArcadeSunset = "dpz_kapi_girl",
	dpz_kapiArcadeClosed = "dpz_kapi_girl",
}
function Config.girlFor(stageId: string): string
	return GIRLS[stageId] or "girl"
end

local function ids(list: { any }): { [string]: boolean }
	local out = {}
	for _, e in list do
		out[e.id] = true
	end
	return out
end
local VALID = {
	character = ids(Config.CHARACTERS),
	cpuCharacter = ids(Config.CPU_CHARACTERS),
	stage = ids(Config.STAGES),
	noteskin = ids(Config.NOTESKINS),
	splash = ids(Config.SPLASHES),
	song = ids(Config.SONGS),
	side = { right = true, left = true },
	mod = ids(Config.MODS),
}
-- every row can be left to chance: "random" is picked for real when the match starts (resolveRandom)
for _, key in { "character", "stage", "noteskin", "splash", "song", "side" } do
	VALID[key].random = true
end

Config.RANDOM = { id = "random", name = "Random" }
-- which side a player plays on: the right (the song's player part) or the left (its opponent part)
Config.SIDES = { { id = "right", name = "Right" }, { id = "left", name = "Left" } }

-- a list with Random first, for the menu's rows
function Config.withRandom(list: { any }): { any }
	local out = { Config.RANDOM }
	for _, e in list do
		if e.id ~= "random" then
			table.insert(out, e)
		end
	end
	return out
end

-- every difficulty any song has, for the difficulty row while the song is Random
local function allDifficulties(): { any }
	local seen, out = {}, {}
	for _, e in Config.SONGS do
		local entry = songById[e.id]
		for _, d in (entry and entry.difficulties) or {} do
			if not seen[d] then
				seen[d] = true
				table.insert(out, { id = d, name = string.upper(string.sub(d, 1, 1)) .. string.sub(d, 2) })
			end
		end
	end
	return out
end

-- the difficulty row: Random, then what the song has (with a Random song, every difficulty; the
-- song that comes up plays the one picked when it has it, else Hard)
function Config.difficultyRow(songEntryId: string): { any }
	return Config.withRandom(if songEntryId == "random" then allDifficulties() else Config.difficultyList(songEntryId))
end

local function pickFrom(list: { any }): string
	local pool = {}
	for _, e in list do
		if e.id ~= "random" then
			table.insert(pool, e.id)
		end
	end
	return pool[math.random(1, math.max(#pool, 1))] or "random"
end

-- the loadout with every Random picked for real (the background, note skin and splash among the
-- ones offered, the song among the songs, then a difficulty that song has)
function Config.resolveRandom(l: { [string]: string }): { [string]: string }
	local out = table.clone(l)
	if out.character == "random" then
		out.character = pickFrom(Config.CHARACTERS)
	end
	if out.stage == "random" then
		out.stage = pickFrom(Config.STAGES)
	end
	if out.noteskin == "random" then
		out.noteskin = pickFrom(Config.NOTESKINS)
	end
	if out.splash == "random" then
		out.splash = pickFrom(Config.SPLASHES)
	end
	if out.song == "random" then
		-- (a Random song comes from the mod picked on the MOD row)
		out.song = pickFrom(Config.songsOfMod(out.mod))
	end
	if out.side == "random" then
		out.side = if math.random() < 0.5 then "left" else "right"
	end
	if out.difficulty == "random" then
		out.difficulty = pickFrom(Config.difficultyList(out.song))
	else
		out.difficulty = Config.pickDifficulty(out.song, out.difficulty)
	end
	return out
end

-- a loadout sent over the network, with anything unknown put back to the default
function Config.cleanLoadout(l: any): { [string]: string }
	local out = {}
	for key, default in Config.DEFAULT_LOADOUT do
		local v = if type(l) == "table" then l[key] else nil
		if key ~= "difficulty" then
			out[key] = if type(v) == "string" and VALID[key][v] then v else default
		end
	end
	local d = if type(l) == "table" then l.difficulty else nil
	if d == "random" or out.song == "random" then
		-- (left to chance, or kept for a Random song: resolveRandom settles it)
		out.difficulty = if type(d) == "string" then d else "hard"
	else
		out.difficulty = Config.pickDifficulty(out.song, if type(d) == "string" then d else nil)
	end
	return out
end

function Config.nameOf(list: { any }, id: string): string
	for _, e in list do
		if e.id == id then
			return e.name
		end
	end
	return id
end

return Config
