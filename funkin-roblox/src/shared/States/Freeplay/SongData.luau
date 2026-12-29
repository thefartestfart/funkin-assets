--!strict
-- SongData: the parts of Funkin's Song (funkin.play.song.Song) and FreeplaySongData
-- that freeplay reads: variations, difficulties, names, ratings, albums, tempo.
-- Everything comes from the song metadata files converted by tools/build_assets.py.

local Funkin = script.Parent.Parent.Parent
local Assets = require(Funkin.Engine.Assets)
local Save = require(Funkin.Engine.Save)

local SongData = {}

local DEFAULT_VARIATION = "default"
-- Constants.DEFAULT_VARIATION_LIST: the order variations are tried in
local VARIATION_ORDER = { "default", "harder", "pico", "boy" }
SongData.DEFAULT_DIFFICULTY_LIST_FULL = { "easy", "normal", "hard", "harder", "nightmare" }
SongData.DEFAULT_PREVIEW_START = 0
SongData.DEFAULT_PREVIEW_END = 0.2

-- SortUtil.defaultsThenAlphabetically
local function defaultsThenAlphabetically(defaults: { string }): (string, string) -> boolean
	return function(a: string, b: string): boolean
		local ia, ib = table.find(defaults, a), table.find(defaults, b)
		if ia and ib then
			return ia < ib
		end
		if ia then
			return true
		end
		if ib then
			return false
		end
		return string.lower(a) < string.lower(b)
	end
end
SongData.defaultsThenAlphabetically = defaultsThenAlphabetically

------------------------------------------------------------------------
-- Song
------------------------------------------------------------------------

local Song = {}
Song.__index = Song

local cache: { [string]: any } = {}

function SongData.fetchSong(id: string): any
	if cache[id] ~= nil then
		return cache[id] or nil
	end
	local metadata = Assets.getSong(id)
	if not metadata or not metadata[DEFAULT_VARIATION] then
		cache[id] = false
		return nil
	end
	local self = setmetatable({}, Song)
	self.id = id
	self.metadata = metadata
	-- variations: default, then the ones listed in the default metadata that have a file
	local variations = { DEFAULT_VARIATION }
	-- a variation needs its chart too: the mod may ship a metadata file with no chart (Fatality's
	-- Pico Mix), and Funkin leaves such a variation out, as it has no difficulties to play
	local chartsRoot = Funkin:FindFirstChild("Data")
	chartsRoot = chartsRoot and chartsRoot:FindFirstChild("Charts")
	local songCharts = chartsRoot and chartsRoot:FindFirstChild(id)
	for _, v in metadata[DEFAULT_VARIATION].playData.songVariations or {} do
		if metadata[v] and not table.find(variations, v) and (not songCharts or songCharts:FindFirstChild(v)) then
			table.insert(variations, v)
		end
	end
	table.sort(variations, defaultsThenAlphabetically(VARIATION_ORDER))
	self.variations = variations
	self.songName = metadata[DEFAULT_VARIATION].songName or id
	cache[id] = self
	return self
end

-- every playable character's ownedChars (from data/players)
local function allOwnedChars(): { [string]: { string } }
	local player = Assets.getData("Players/boy")
	return (player and player.allOwnedChars) or { boy = { "boy" } }
end

local function isCharacterOwned(charId: string): boolean
	for _, owned in allOwnedChars() do
		if table.find(owned, charId) then
			return true
		end
	end
	return false
end

-- Song.getVariationsByCharacter(playableCharacter)
function Song:getVariationsByCharacter(player: any): { string }
	local owned: { string } = (player and player.ownedChars) or { "boy" }
	local showUnowned = if player then player.showUnownedChars ~= false else true
	local out = {}
	for _, v in self.variations do
		local playerChar = self.metadata[v].playData.characters.player
		if table.find(owned, playerChar) then
			table.insert(out, v)
		elseif showUnowned and not isCharacterOwned(playerChar) then
			table.insert(out, v)
		end
	end
	return out
end

function Song:hasDifficulty(diffId: string, variation: string?): boolean
	local meta = self.metadata[variation or DEFAULT_VARIATION]
	return meta ~= nil and table.find(meta.playData.difficulties, diffId) ~= nil
end

-- Song.listDifficulties(null, variationIds)
function Song:listDifficulties(variationIds: { string }?): { string }
	local out = {}
	for _, v in variationIds or self.variations do
		local meta = self.metadata[v]
		if meta then
			for _, d in meta.playData.difficulties do
				if not table.find(out, d) then
					table.insert(out, d)
				end
			end
		end
	end
	table.sort(out, defaultsThenAlphabetically(SongData.DEFAULT_DIFFICULTY_LIST_FULL))
	return out
end

function Song:getFirstValidVariation(diffId: string, variationIds: { string }?): string?
	for _, v in variationIds or self.variations do
		if self:hasDifficulty(diffId, v) then
			return v
		end
	end
	return nil
end

-- Song.getDifficulty(diffId, variation, variations): the difficulty's info, or nil
function Song:getDifficulty(diffId: string, variation: string?, variationIds: { string }?): any
	local v = variation
	if v == nil then
		v = self:getFirstValidVariation(diffId, variationIds)
	end
	if v == nil or not self:hasDifficulty(diffId, v) then
		return nil
	end
	local meta = self.metadata[v]
	local timeChanges = meta.timeChanges or {}
	return {
		difficulty = diffId,
		variation = v,
		songName = meta.songName or self.songName,
		difficultyRating = (meta.playData.ratings or {})[diffId] or 0,
		album = meta.playData.album,
		characters = meta.playData.characters,
		startingBpm = if timeChanges[1] then timeChanges[1].bpm else 100,
		timeChanges = timeChanges,
		previewStart = meta.playData.previewStart,
		previewEnd = meta.playData.previewEnd,
	}
end

function Song:getAlbumId(diffId: string, variation: string?): string?
	local d = self:getDifficulty(diffId, variation)
	return d and d.album
end

------------------------------------------------------------------------
-- SongRegistry.listAllDifficulties(characterId)
------------------------------------------------------------------------

function SongData.listAllDifficulties(songs: { any }, player: any): { string }
	local out = {}
	for _, song in songs do
		for _, d in song:listDifficulties(song:getVariationsByCharacter(player)) do
			if not table.find(out, d) then
				table.insert(out, d)
			end
		end
	end
	if #out == 0 then
		return table.clone(SongData.DEFAULT_DIFFICULTY_LIST_FULL)
	end
	table.sort(out, defaultsThenAlphabetically(SongData.DEFAULT_DIFFICULTY_LIST_FULL))
	return out
end

------------------------------------------------------------------------
-- FreeplaySongData: one song as freeplay shows it, read through the menu's
-- remembered difficulty (FreeplayState.rememberedDifficulty)
------------------------------------------------------------------------

local FreeplaySongData = {}
FreeplaySongData.__index = FreeplaySongData

-- state: the freeplay screen; read for currentDifficulty and the player
function SongData.newFreeplaySong(song: any, levelId: string, state: any): any
	local self = setmetatable({}, FreeplaySongData)
	self.data = song
	self.levelId = levelId
	self.state = state
	return self
end

function FreeplaySongData:_variations(): { string }
	return self.data:getVariationsByCharacter(self.state.player)
end

function FreeplaySongData:_difficulty(): any
	return self.data:getDifficulty(self.state.rememberedDifficulty, nil, self:_variations())
end

function FreeplaySongData:curVariation(): string
	return self.data:getFirstValidVariation(self.state.rememberedDifficulty, self:_variations()) or DEFAULT_VARIATION
end

function FreeplaySongData:idAndVariation(): string
	return self.data.id .. ":" .. self:curVariation()
end

function FreeplaySongData:isFav(): boolean
	return Save.isSongFavorited(self:idAndVariation())
end

-- returns the new state, like FreeplaySongData.toggleFavorite
function FreeplaySongData:toggleFavorite(): boolean
	if self:isFav() then
		Save.unfavoriteSong(self:idAndVariation())
	else
		Save.favoriteSong(self:idAndVariation())
	end
	return self:isFav()
end

function FreeplaySongData:fullSongName(): string
	local d = self:_difficulty()
	return if d then d.songName else self.data.songName
end

function FreeplaySongData:songCharacter(): string
	local d = self:_difficulty()
	return if d then d.characters.opponent or "" else ""
end

function FreeplaySongData:songStartingBpm(): number
	local d = self:_difficulty()
	return if d then d.startingBpm else 0
end

function FreeplaySongData:difficultyRating(): number
	local d = self:_difficulty()
	return if d then d.difficultyRating else 0
end

-- preview start and end, as parts of the instrumental's length (0 to 1)
function FreeplaySongData:previewTimes(): (number, number)
	local meta = self.data.metadata[self:curVariation()]
	local s = meta and meta.playData.previewStart or SongData.DEFAULT_PREVIEW_START
	local e = meta and meta.playData.previewEnd or SongData.DEFAULT_PREVIEW_END
	local start, finish = s, e
	if s >= e or s > 1 then
		start = SongData.DEFAULT_PREVIEW_START
	end
	if s >= e or e > 1 then
		finish = SongData.DEFAULT_PREVIEW_END
	end
	return start, finish
end

-- the rank of the best saved score on the current difficulty (FreeplaySongData.scoringRank)
function FreeplaySongData:scoringRank(): string?
	return Save.getSongRank(self.data.id, self.state.rememberedDifficulty, self:curVariation())
end

-- the newest update's songs (Data/NewSongs) get the "NEW" badge and the top of the list
local NewSongs = require(script.Parent.Parent.Parent.Data.NewSongs) :: { string }
function FreeplaySongData:isNew(): boolean
	return table.find(NewSongs, self.data.id) ~= nil
end
SongData.NEW_SONGS = NewSongs

function FreeplaySongData:isDifficultyNew(_diff: string): boolean
	return false
end

return SongData
