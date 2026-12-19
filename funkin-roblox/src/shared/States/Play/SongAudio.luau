--!strict
-- SongAudio: the song's instrumental and vocals, kept in time (FunkinSound + VoicesGroup).
--
-- Files come from tools/build_assets.py as songs_<song>_Inst[-<instrumental>] and
-- songs_<song>_Voices-<character>[-<variation>]. A track without an asset ID yet
-- plays as a silent clock, so the song can still be played and tested.

local SoundService = game:GetService("SoundService")

local Funkin = script.Parent.Parent.Parent
local Assets = require(Funkin.Engine.Assets)

-- Keeping the vocals with the instrumental. Funkin seeks the vocals whenever they drift 40 ms
-- (PlayState.RESYNC_THRESHOLD), but Roblox reports a sound's TimePosition only roughly, and
-- every seek makes a short gap in the sound. Seeking that often made the vocals cut in and out.
-- Here a small drift is closed by playing the vocals a little faster or slower, and only a
-- big one, measured over several frames, is fixed by seeking, at most every few seconds.
local SEEK_THRESHOLD = 0.25 -- seconds of (smoothed) drift before the vocals jump back in place
local NUDGE_THRESHOLD = 0.03 -- seconds of drift before the playback speed is nudged
local MAX_NUDGE = 0.04 -- the most the vocals' speed changes (4%), too little to hear
local SEEK_COOLDOWN = 3 -- seconds between two seeks of the same vocals
local DRIFT_SMOOTHING = 0.15 -- how much of each frame's measured drift goes into the average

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
	self.drift = {}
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
	self.drift = {}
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
	-- PlayState.resyncVocals, made gentle (see the top of this file)
	local t = self.inst.TimePosition
	local now = os.clock()
	self.drift = self.drift or {}
	self.lastSeek = self.lastSeek or {}
	for _, v in self.voices do
		if not v.IsPlaying or t >= v.TimeLength then
			continue
		end
		local raw = v.TimePosition - t
		local d = (self.drift[v] or raw) * (1 - DRIFT_SMOOTHING) + raw * DRIFT_SMOOTHING
		self.drift[v] = d
		if math.abs(d) > SEEK_THRESHOLD and now - (self.lastSeek[v] or 0) > SEEK_COOLDOWN then
			v.TimePosition = t
			v.PlaybackSpeed = 1
			self.drift[v] = 0
			self.lastSeek[v] = now
		elseif math.abs(d) > NUDGE_THRESHOLD then
			-- ahead: a little slower; behind: a little faster
			v.PlaybackSpeed = 1 - math.clamp(d * 0.5, -MAX_NUDGE, MAX_NUDGE)
		elseif v.PlaybackSpeed ~= 1 then
			v.PlaybackSpeed = 1
		end
	end
end

function SongAudio:destroy()
	self.playing = false
	self.folder:Destroy()
end

return SongAudio
