--!strict
-- Save: scores, like Funkin's Save class (only the parts the menus read so far).
--
-- Engine/Persist.luau keeps them between visits: it sends Save.export() to the server, which keeps
-- it in a DataStore (src/server/SaveData.server.luau), and gives it back with Save.import().

local Save = {}

export type ScoreData = { score: number, tallies: { [string]: number }? }

local levelScores: { [string]: ScoreData } = {}
local songScores: { [string]: ScoreData } = {}

function Save.getLevelScore(levelId: string, difficultyId: string): ScoreData?
	return levelScores[levelId .. ":" .. difficultyId]
end

-- Keeps the higher score, like Save.setLevelScore with isLevelHighScore
function Save.setLevelScore(levelId: string, difficultyId: string, data: ScoreData)
	local key = levelId .. ":" .. difficultyId
	local old = levelScores[key]
	if not old or data.score > old.score then
		levelScores[key] = data
	end
end

-- Save.hasBeatenLevel: any score above 0 on Easy, Normal or Hard (or the given list)
function Save.hasBeatenLevel(levelId: string, difficultyList: { string }?): boolean
	for _, difficulty in difficultyList or { "easy", "normal", "hard" } do
		local score = Save.getLevelScore(levelId, difficulty)
		if score and score.score > 0 then
			return true
		end
	end
	return false
end

function Save.getSongScore(songId: string, difficultyId: string, variation: string?): ScoreData?
	return songScores[songId .. ":" .. difficultyId .. ":" .. (variation or "default")]
end

function Save.setSongScore(songId: string, difficultyId: string, variation: string?, data: ScoreData)
	local key = songId .. ":" .. difficultyId .. ":" .. (variation or "default")
	local old = songScores[key]
	if not old or data.score > old.score then
		songScores[key] = data
	end
end

-- Scoring.calculateRank from a saved score's tallies: "PERFECT_GOLD", "PERFECT", "EXCELLENT",
-- "GREAT", "GOOD" or "SHIT" (the results screen's MEH), or nil when there's nothing to rank
function Save.calculateRank(data: ScoreData?): string?
	local t = data and data.tallies
	if not t or (t.totalNotes or 0) == 0 then
		return nil
	end
	if t.sick == t.totalNotes then
		return "PERFECT_GOLD"
	end
	local c = math.clamp(((t.sick or 0) + (t.good or 0) - (t.missed or 0)) / t.totalNotes, 0, 1)
	if c == 1 then
		return "PERFECT"
	elseif c >= 0.9 then
		return "EXCELLENT"
	elseif c >= 0.8 then
		return "GREAT"
	elseif c >= 0.6 then
		return "GOOD"
	end
	return "SHIT"
end

-- ScoringRank's order, for "is this rank better" (nil ranks below every rank)
local RANK_VALUE = { PERFECT_GOLD = 5, PERFECT = 4, EXCELLENT = 3, GREAT = 2, GOOD = 1, SHIT = 0, MEH = 0 }
function Save.rankBetter(a: string?, b: string?): boolean
	if a ~= nil and b == nil then
		return true
	end
	if a == nil or b == nil then
		return false
	end
	return (RANK_VALUE[a] or -1) > (RANK_VALUE[b] or -1)
end

function Save.getSongRank(songId: string, difficultyId: string, variation: string?): string?
	return Save.calculateRank(Save.getSongScore(songId, difficultyId, variation))
end

-- Favourite songs in freeplay, stored as "songId:variation" like Save.isSongFavorited
local favorites: { [string]: boolean } = {}

function Save.isSongFavorited(id: string): boolean
	return favorites[id] == true
end

function Save.favoriteSong(id: string)
	favorites[id] = true
end

function Save.unfavoriteSong(id: string)
	favorites[id] = nil
end

-- Characters the player has seen in character select (Save.charactersSeen; Boy from the start)
local charactersSeen: { [string]: boolean } = { boy = true }
-- Save.oldChar: false until character select has been opened once (its first visit flashes)
Save.oldChar = false

function Save.isCharacterSeen(id: string): boolean
	return charactersSeen[id] == true
end

function Save.addCharacterSeen(id: string)
	charactersSeen[id] = true
end

-- Save.clearData: forget every score and favorite (the options menu's CLEAR SAVE DATA)
function Save.clearData()
	table.clear(levelScores)
	table.clear(songScores)
	table.clear(favorites)
	table.clear(charactersSeen)
	charactersSeen.boy = true
	Save.oldChar = false
end

-- everything above as plain tables, for the server to keep
function Save.export(): any
	local seen = {}
	for id in charactersSeen do
		table.insert(seen, id)
	end
	local favs = {}
	for id in favorites do
		table.insert(favs, id)
	end
	return {
		levelScores = levelScores,
		songScores = songScores,
		favorites = favs,
		charactersSeen = seen,
		oldChar = Save.oldChar,
	}
end

-- a score entry as kept: a number score and, if there, number tallies
local function cleanScore(v: any): ScoreData?
	if type(v) ~= "table" or type(v.score) ~= "number" then
		return nil
	end
	local tallies: { [string]: number }? = nil
	if type(v.tallies) == "table" then
		local t = {}
		for k, n in v.tallies do
			if type(k) == "string" and type(n) == "number" then
				t[k] = n
			end
		end
		tallies = t
	end
	return { score = v.score, tallies = tallies }
end

-- what the server kept: merged in, keeping the higher score where both have one
function Save.import(data: any)
	if type(data) ~= "table" then
		return
	end
	for _, pair in { { data.levelScores, levelScores }, { data.songScores, songScores } } do
		local from, into = pair[1], pair[2]
		if type(from) == "table" then
			for key, v in from do
				local score = cleanScore(v)
				if type(key) == "string" and score then
					local old = into[key]
					if not old or score.score > old.score then
						into[key] = score
					end
				end
			end
		end
	end
	if type(data.favorites) == "table" then
		for _, id in data.favorites do
			if type(id) == "string" then
				favorites[id] = true
			end
		end
	end
	if type(data.charactersSeen) == "table" then
		for _, id in data.charactersSeen do
			if type(id) == "string" then
				charactersSeen[id] = true
			end
		end
	end
	if data.oldChar == true then
		Save.oldChar = true
	end
end

return Save
