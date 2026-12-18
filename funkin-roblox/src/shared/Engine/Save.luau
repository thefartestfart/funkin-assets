--!strict
-- Save: scores, like Funkin's Save class (only the parts the menus read so far).
--
-- For now scores only last while the game is open. Keeping them between visits
-- needs a server script with a DataStore; that comes with gameplay.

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

return Save
