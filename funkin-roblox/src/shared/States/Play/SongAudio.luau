--!strict
-- SongAudio: the song's instrumental and vocals, kept in time (FunkinSound + VoicesGroup).
--
-- Files come from tools/build_assets.py as songs_<song>_Inst[-<instrumental>] and
-- songs_<song>_Voices-<character>[-<variation>]. A track without an asset ID yet
-- plays as a silent clock, so the song can still be played and tested.

local SoundService = game:GetService("SoundService")

local Funkin = script.Parent.Parent.Parent
local Assets = require(Funkin.Engine.Assets)

local RESYNC_THRESHOLD = 40 -- ms (PlayState.RESYNC_THRESHOLD)

local SongAudio = {}
SongAudio.__index = SongAudio

-- Funkin tries "-<character><suffix>", then the character id with its last part cut off
-- (pico-playable -> pico), and finally plain "Voices<suffix>".
local function voiceKey(songId: string, charId: string?, suffix: string): string?
	local id = charId
	while id and id ~= "" do
		local key = "songs_" .. songId .. "_Voices-" .. id .. suffix
		if Assets.hasSoundKey(key) then
			return key
		end
		id = string.match(id, "^(.*)%-[^%-]*$")
	end
	return nil
end

local function makeSound(folder: Instance, key: string?): (Sound, boolean)
	local id = if key then Assets.getSound(key) else nil
	local sound = Instance.new("Sound")
	sound.Name = key or "silent"
	sound.SoundId = id or ""
	sound.Volume = 1
	sound.Looped = false
	sound.Parent = folder
	return sound, id ~= nil
end

-- meta: the variation's metadata. fallbackLengthMs: how long the song is when there's no audio.
function SongAudio.new(songId: string, variation: string, meta: any, fallbackLengthMs: number)
	local self = setmetatable({}, SongAudio)
	local folder = Instance.new("Folder")
	folder.Name = "FunkinSong"
	folder.Parent = SoundService
	self.folder = folder

	local chars = (meta and meta.playData and meta.playData.characters) or {}
	local instId = chars.instrumental or ""
	local instKey = "songs_" .. songId .. "_Inst" .. (if instId ~= "" then "-" .. instId else "")
	if not Assets.hasSoundKey(instKey) then
		instKey = "songs_" .. songId .. "_Inst"
	end
	local suffix = if variation ~= "default" then "-" .. variation else ""

	-- Some songs come as one file with the music and every voice mixed in:
	-- songs_<song>_Mix[-<variation>]. That plays alone, with no separate vocals.
	local mixKey = "songs_" .. songId .. "_Mix" .. suffix
	local isMix = Assets.hasSoundKey(mixKey)
	if isMix then
		instKey = mixKey
	end
	self.isMix = isMix

	self.inst, self.hasInst = makeSound(folder, if Assets.hasSoundKey(instKey) then instKey else nil)

	local playerChar = (chars.playerVocals and chars.playerVocals[1]) or chars.player
	local opponentChar = (chars.opponentVocals and chars.opponentVocals[1]) or chars.opponent
	local pKey = if isMix then nil else voiceKey(songId, playerChar, suffix)
	local oKey = if isMix then nil else voiceKey(songId, opponentChar, suffix)
	if not isMix and not pKey and not oKey and Assets.hasSoundKey("songs_" .. songId .. "_Voices" .. suffix) then
		pKey = "songs_" .. songId .. "_Voices" .. suffix -- one vocals file for both
	end
	self.voices = {} :: { Sound }
	self.playerVoice = nil :: Sound?
	self.opponentVoice = nil :: Sound?
	if pKey then
		local s, ok = makeSound(folder, pKey)
		if ok then
			self.playerVoice = s
			table.insert(self.voices, s)
		end
	end
	if oKey then
		local s, ok = makeSound(folder, oKey)
		if ok then
			self.opponentVoice = s
			table.insert(self.voices, s)
		end
	end

	self.fallbackLength = fallbackLengthMs
	self.silentTime = 0
	self.playing = false
	self.started = false
	self.finished = false
	self.onComplete = nil :: (() -> ())?
	if self.hasInst then
		self.inst.Ended:Connect(function()
			if self.playing then
				self.playing = false
				self.finished = true
			end
		end)
	end
	return self
end

-- length in ms (the instrumental's, once Roblox knows it)
function SongAudio:length(): number
	if self.hasInst and self.inst.TimeLength > 0 then
		return self.inst.TimeLength * 1000
	end
	return self.fallbackLength
end

-- position in ms
function SongAudio:getTime(): number
	if self.hasInst then
		return self.inst.TimePosition * 1000
	end
	return self.silentTime
end

function SongAudio:setTime(ms: number)
	self.silentTime = ms
	local t = math.max(0, ms) / 1000
	if self.hasInst then
		self.inst.TimePosition = t
	end
	for _, v in self.voices do
		v.TimePosition = t
	end
end

function SongAudio:play(fromMs: number?)
	self.started = true
	self.playing = true
	if fromMs then
		self:setTime(fromMs)
	end
	if self.hasInst then
		self.inst:Play()
		if fromMs then
			self.inst.TimePosition = math.max(0, fromMs) / 1000
		end
	end
	for _, v in self.voices do
		v:Play()
		v.TimePosition = self:getTime() / 1000
	end
end

function SongAudio:pause()
	self.playing = false
	if self.hasInst then
		self.inst:Pause()
	end
	for _, v in self.voices do
		v:Pause()
	end
end

function SongAudio:resume()
	if not self.started or self.finished then
		return
	end
	self.playing = true
	if self.hasInst then
		self.inst:Resume()
	end
	for _, v in self.voices do
		v:Resume()
		v.TimePosition = self:getTime() / 1000
	end
end

function SongAudio:setPlayerVolume(v: number)
	if self.playerVoice then
		self.playerVoice.Volume = v
	end
end

function SongAudio:setOpponentVolume(v: number)
	if self.opponentVoice then
		self.opponentVoice.Volume = v
	end
end

function SongAudio:update(dt: number)
	if not self.playing then
		return
	end
	if not self.hasInst then
		self.silentTime += dt * 1000
		if self.silentTime >= self.fallbackLength then
			self.playing = false
			self.finished = true
		end
		return
	end
	-- PlayState.resyncVocals: pull the vocals back when they drift
	local t = self.inst.TimePosition
	for _, v in self.voices do
		if v.IsPlaying and math.abs(v.TimePosition - t) * 1000 > RESYNC_THRESHOLD and t < v.TimeLength then
			v.TimePosition = t
		end
	end
end

function SongAudio:destroy()
	self.playing = false
	self.folder:Destroy()
end

return SongAudio
