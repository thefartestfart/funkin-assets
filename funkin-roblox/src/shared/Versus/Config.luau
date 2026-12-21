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
-- the other player's notes are shown this much later than the song, so their hits (sent over
-- the network) arrive before their notes reach the receptors
Config.REMOTE_DISPLAY_DELAY_MS = 300

-- songs both players can be given (Base game and mod songs that play with any stage)
Config.SONGS = {
	{ id = "bopeebo", name = "Bopeebo" },
	{ id = "fresh", name = "Fresh" },
	{ id = "dadbattle", name = "Dadbattle" },
	{ id = "spookeez", name = "Spookeez" },
	{ id = "south", name = "South" },
	{ id = "pico", name = "Pico" },
	{ id = "philly-nice", name = "Philly Nice" },
	{ id = "blammed", name = "Blammed" },
	{ id = "satin-panties", name = "Satin Panties" },
	{ id = "high", name = "High" },
	{ id = "milf", name = "M.I.L.F" },
	{ id = "cocoa", name = "Cocoa" },
	{ id = "eggnog", name = "Eggnog" },
	{ id = "senpai", name = "Senpai" },
	{ id = "roses", name = "Roses" },
	{ id = "thorns", name = "Thorns" },
	{ id = "ugh", name = "Ugh" },
	{ id = "guns", name = "Guns" },
	{ id = "stress", name = "Stress" },
	{ id = "darnell", name = "Darnell" },
	{ id = "lit-up", name = "Lit Up" },
	{ id = "2hot", name = "2hot" },
	{ id = "lo-fight", name = "Lo-Fight" },
	{ id = "overhead", name = "Overhead" },
	{ id = "ballistic", name = "Ballistic" },
	{ id = "dpz_wocky", name = "Wocky" },
	{ id = "dpz_beathoven", name = "Beathoven" },
	{ id = "sky", name = "Sky" },
	{ id = "manifest", name = "Manifest" },
}

-- characters to play as (each one sings in all four directions)
Config.CHARACTERS = {
	{ id = "boy", name = "Boyfriend" },
	{ id = "pico-playable", name = "Pico" },
	{ id = "girl", name = "Girlfriend" },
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
	{ id = "sonic", name = "Sonic" },
	{ id = "shadow", name = "Shadow" },
}

-- backgrounds (only the player who picked it sees it)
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
}

-- note skins and note splashes (both are note styles)
Config.NOTESKINS = {
	{ id = "funkin", name = "Funkin" },
	{ id = "pixel", name = "Pixel" },
	{ id = "dpz_kapi1", name = "Kapi" },
	{ id = "dissonance", name = "Dissonance" },
	{ id = "exe", name = "Sonic.exe" },
	{ id = "rerun", name = "Rerun" },
	{ id = "Twist", name = "Twisted" },
	{ id = "Sunky", name = "Sunky" },
	{ id = "stranger", name = "Stranger" },
	{ id = "seek", name = "Hide and Seek" },
	{ id = "sonicblue", name = "Sonic Blue" },
	{ id = "lastchance", name = "Last Chance" },
}
Config.SPLASHES = Config.NOTESKINS

Config.DEFAULT_LOADOUT = {
	character = "boy",
	stage = "mainStage",
	noteskin = "funkin",
	splash = "funkin",
	song = "bopeebo",
}

-- who stands behind the players on each background
local GIRLS: { [string]: string } = {
	school = "girl-pixel",
	schoolEvil = "girl-pixel",
	mallXmas = "girl-christmas",
	tankmanBattlefield = "girl-tankmen",
	phillyStreets = "nene",
	limoRide = "girl-car",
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
	stage = ids(Config.STAGES),
	noteskin = ids(Config.NOTESKINS),
	splash = ids(Config.SPLASHES),
	song = ids(Config.SONGS),
}

-- a loadout sent over the network, with anything unknown put back to the default
function Config.cleanLoadout(l: any): { [string]: string }
	local out = {}
	for key, default in Config.DEFAULT_LOADOUT do
		local v = if type(l) == "table" then l[key] else nil
		out[key] = if type(v) == "string" and VALID[key][v] then v else default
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
