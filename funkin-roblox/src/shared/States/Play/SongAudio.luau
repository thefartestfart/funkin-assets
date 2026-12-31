--!strict
-- SongAudio: the song's instrumental and vocals, kept in time (FunkinSound + VoicesGroup).
--
-- Files come from tools/build_assets.py as songs_<song>_Inst[-<instrumental>] and
-- songs_<song>_Voices-<character>[-<variation>]. A track without an asset ID yet
-- plays as a silent clock, so the song can still be played and tested.

local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")

local Funkin = script.Parent.Parent.Parent
local Assets = require(Funkin.Engine.Assets)
local Names = require(Funkin.Engine.Names)
local AssetAccess = require(Funkin.Engine.AssetAccess)
-- songs longer than Roblox takes (7 minutes), cut into parts by tools/split_long_sounds.py
local SoundParts = require(Funkin.Data.SoundParts) :: { [string]: { { key: string, start: number, switch: number } } }
-- one-file song audios that run on past their music (see the module): where the song ends
local MixLengths = require(Funkin.Data.MixLengths) :: { [string]: number }

-- songs whose instrumental now has the vocals mixed in (the user's own censored mix): an old vocals
-- file that an earlier upload left in AssetIds must not play over it
local MIXED_IN: { [string]: boolean } = { twisted = true }
-- (Hellclown: the user asked for its separate music and vocals back, 2026-12-25)
local NEVER_MIX: { [string]: boolean } =
	{ ["dissonance-remake"] = true, twisted = true, hellclown = true, hijinx = true, ["triple-trouble-unofficial"] = true }
-- one-file audios made without a singer (the encore boy's vocals have no variation ending, so the
-- mixing tool missed them): these play from their separate files instead
local BAD_MIX: { [string]: boolean } = {
	["songs_you-cant-run_Mix-harder"] = true,
	["songs_too-slow_Mix-harder"] = true,
	["songs_endless_Mix-harder"] = true,
}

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
local SETTLE_TIME = 2 -- seconds after a start, resume or jump when the vocals jump to any real gap
local SETTLE_THRESHOLD = 0.05 -- the gap that makes them jump then
local SETTLE_COOLDOWN = 0.3 -- seconds between those jumps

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
	-- then the same without the variation ending (Funkin: "Voices-bf-car-erect, Voices-bf-erect, then
	-- Voices-bf-car, then Voices-bf"), like the encore boy's Voices-boy-encore in You Can't Run,
	-- Too Slow and Endless Encore
	if suffix ~= "" then
		id = charId
		while id and id ~= "" do
			local key = "songs_" .. songId .. "_Voices-" .. id
			if Assets.hasSoundKey(key) then
				return key
			end
			id = string.match(id, "^(.*)%-[^%-]*$")
		end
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
-- Reports a song file that won't play, once per file. Roblox gives a turned-down sound no error of
-- its own, so without this the song would just be quiet.
local reported: { [string]: boolean } = {}
local function warnSkipped(songName: string, key: string, part: string, why: string)
	key = Names.clean(key)
	if reported[key] then
		return
	end
	reported[key] = true
	warn(string.format("[Funkin] %s: the %s won't play (%s). File: %s", tostring(songName), part, why, key))
	-- and why: who uploaded it and who owns this game
	AssetAccess.explain(Assets.getSound(key), key)
end
local function reportMissing(songName: string, key: string?, part: string)
	if key and Assets.hasSoundKey(key) and not Assets.hasRealSound(key) then
		warnSkipped(songName, key, part, "Roblox turned it down, or it isn't uploaded yet")
	end
end

function SongAudio.new(songId: string, variation: string, meta: any, fallbackLengthMs: number)
	local self = setmetatable({}, SongAudio)
	self.args = { songId, variation, meta, fallbackLengthMs }
	-- the object these sounds belong to (a rebuild moves them into the one the game holds)
	local ref = { obj = self }
	self.ref = ref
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
	-- Dissonance stays as separate music and vocals (its creator's condition), even if an older
	-- upload left a mixed file in AssetIds
	-- A Mix with no working ID (Roblox rejected it, or it isn't uploaded yet) falls back to the
	-- separate music and vocals when those are there
	local chars0 = (meta and meta.playData and meta.playData.characters) or {}
	local pv = voiceKey(songId, (chars0.playerVocals and chars0.playerVocals[1]) or chars0.player, suffix)
	local ov = voiceKey(songId, (chars0.opponentVocals and chars0.opponentVocals[1]) or chars0.opponent, suffix)
	local hasSeparate = Assets.hasRealSound(instKey)
		or Assets.hasRealSound("songs_" .. songId .. "_Inst" .. suffix)
		or (pv ~= nil and Assets.hasRealSound(pv))
		or (ov ~= nil and Assets.hasRealSound(ov))
	local isMix = Assets.hasSoundKey(mixKey)
		and not NEVER_MIX[songId]
		and not (BAD_MIX[Names.clean(mixKey)] and hasSeparate)
		and (Assets.hasRealSound(mixKey) or not hasSeparate)
	if isMix then
		instKey = mixKey
	end
	self.isMix = isMix
	self.hasSeparate = hasSeparate
	self.instKey = instKey
	self.endAt = if isMix then MixLengths[Names.clean(mixKey)] else nil

	self.inst, self.hasInst = makeSound(folder, if Assets.hasSoundKey(instKey) then instKey else nil)
	-- a song too long for one Roblox sound plays its parts back to back; each part starts a little
	-- before the one before it ends, and the switch happens inside that shared bit
	self.parts = {} :: { { sound: Sound?, start: number, switch: number } }
	self.part = 1
	self.partOffset = 0
	self.partSilent = false
	local partList = self.hasInst and SoundParts[Names.clean(instKey)]
	if partList then
		for i, p in partList do
			if i == 1 then
				table.insert(self.parts, { sound = self.inst, start = 0, switch = 0 })
			else
				local s, ok = makeSound(folder, p.key)
				if not ok then
					s:Destroy()
				end
				table.insert(self.parts, { sound = if ok then s else nil, start = p.start, switch = p.switch })
			end
		end
	end

	local playerChar = (chars.playerVocals and chars.playerVocals[1]) or chars.player
	local opponentChar = (chars.opponentVocals and chars.opponentVocals[1]) or chars.opponent
	local pKey = if isMix then nil else voiceKey(songId, playerChar, suffix)
	local oKey = if isMix then nil else voiceKey(songId, opponentChar, suffix)
	if
		not isMix
		and not pKey
		and not oKey
		and not MIXED_IN[songId]
		and Assets.hasSoundKey("songs_" .. songId .. "_Voices" .. suffix)
	then
		pKey = "songs_" .. songId .. "_Voices" .. suffix -- one vocals file for both
	end
	self.voices = {} :: { Sound }
	self.playerVoice = nil :: Sound?
	self.opponentVoice = nil :: Sound?
	-- a vocal too long for one Roblox sound comes in parts too (SoundParts): its slot holds the
	-- part that plays now, and vOff says where that part starts in the whole song (seconds)
	self.voiceSlots = {} :: { any }
	self.vOff = {} :: { [Sound]: number }
	local function addVoice(key: string, role: string)
		local s, ok = makeSound(folder, key)
		if not ok then
			s:Destroy()
			return
		end
		local slot = { role = role, cur = s, parts = nil :: any }
		local partList = SoundParts[Names.clean(key)]
		if partList then
			slot.parts = {}
			for i, p in partList do
				if i == 1 then
					table.insert(slot.parts, { sound = s, start = 0, switch = 0 })
				else
					local ps, pok = makeSound(folder, p.key)
					if not pok then
						ps:Destroy()
					end
					table.insert(slot.parts, { sound = if pok then ps else nil, start = p.start, switch = p.switch })
				end
			end
		end
		table.insert(self.voiceSlots, slot)
	end
	if pKey then
		addVoice(pKey, "player")
	end
	if oKey then
		addVoice(oKey, "opponent")
	end
	self:_refreshVoices()

	-- one clear line in the output for each part of this song that won't play because its file
	-- has no working ID (Roblox turned it down, or it isn't uploaded yet), so a silent song says why
	local songName = (meta and meta.songName) or songId
	reportMissing(songName, instKey, if isMix then "music and vocals (one file)" else "music")
	if pKey then
		reportMissing(songName, pKey, if oKey then "player's vocals" else "vocals")
	end
	if oKey then
		reportMissing(songName, oKey, "opponent's vocals")
	end

	self.fallbackLength = fallbackLengthMs
	self.silentTime = 0
	self.playing = false
	self.started = false
	self.finished = false
	self.onComplete = nil :: (() -> ())?
	if self.hasInst then
		local function ended(sound: Sound)
			sound.Ended:Connect(function()
				local o = ref.obj
				-- only the last part ending ends the song; an earlier one ends after the switch
				if o.playing and sound == o.inst and o.part >= math.max(#o.parts, 1) then
					o.playing = false
					o.finished = true
				end
			end)
		end
		ended(self.inst)
		for i = 2, #self.parts do
			local sound = self.parts[i].sound
			if sound then
				ended(sound)
			end
		end
	end
	self:_checkInst()
	return self
end

-- Asks Roblox for a song file until it arrives. A player on a slow or busy connection can get a
-- failed or timed-out fetch the first time, which used to leave that song's music or vocals
-- silent for the rest of the session (and a one-file audio fell back to separate files that may
-- not exist). Now a fetch that fails is asked for again, up to FETCH_TRIES times, a little later
-- each time, and only then counts as failed. Returns true once the file is loaded.
local FETCH_TRIES = 6
local function fetchSound(sound: Sound, alive: () -> boolean): boolean
	local id = sound.SoundId
	if id == "" then
		return false
	end
	for attempt = 1, FETCH_TRIES do
		if not alive() then
			return false
		end
		if sound.IsLoaded then
			return true
		end
		local failed = false
		pcall(function()
			ContentProvider:PreloadAsync({ sound }, function(_: string, status: Enum.AssetFetchStatus)
				if status == Enum.AssetFetchStatus.Failure or status == Enum.AssetFetchStatus.TimedOut then
					failed = true
				end
			end)
		end)
		if sound.IsLoaded then
			return true
		end
		if not failed then
			-- (asked and not failed, but not in yet: give it a moment)
			local t0 = os.clock()
			while alive() and not sound.IsLoaded and os.clock() - t0 < 3 do
				task.wait(0.25)
			end
			if sound.IsLoaded then
				return true
			end
		end
		if attempt < FETCH_TRIES then
			task.wait(attempt * 1.5)
			if not alive() then
				return false
			end
			-- setting the same ID again makes Roblox fetch the file again
			sound.SoundId = ""
			sound.SoundId = id
		end
	end
	return sound.IsLoaded
end

-- Asks Roblox for every file of the song right away, and again when a fetch fails (fetchSound).
-- An instrumental (or one-file audio) that never arrives is marked as failed; a one-file audio
-- then gives way to the song's separate music and vocals, but only when those exist. Until a file
-- has loaded, the song runs on its own clock, so the notes keep moving and the music joins in at
-- the right spot once it's there.
function SongAudio:_checkInst()
	local sound, key, folder, ref = self.inst, self.instKey, self.folder, self.ref
	local function alive(): boolean
		local o = ref.obj
		return o.folder == folder and not o.destroyed
	end
	-- vocals and the later parts of a long song are fetched again the same way (nothing else
	-- to fall back to: they just keep being asked for)
	local others = {}
	for _, slot in self.voiceSlots or {} do
		if slot.parts then
			for _, p in slot.parts do
				table.insert(others, p.sound)
			end
		elseif slot.cur then
			table.insert(others, slot.cur)
		end
	end
	for i, p in self.parts or {} do
		if i > 1 and p.sound then
			table.insert(others, p.sound)
		end
	end
	for _, other in others do
		task.spawn(function()
			if not fetchSound(other, alive) and alive() then
				local meta = ref.obj.args and ref.obj.args[3]
				warnSkipped(
					(meta and meta.songName) or "this song",
					other.Name,
					"vocals or part",
					"Roblox wouldn't send it after " .. FETCH_TRIES .. " tries; the next line says why"
				)
			end
		end)
	end
	if not self.hasInst then
		return
	end
	task.spawn(function()
		if fetchSound(sound, alive) or not alive() then
			return
		end
		local o = ref.obj
		local meta = o.args and o.args[3]
		local name = (meta and meta.songName) or (o.args and o.args[1]) or "this song"
		if o.isMix and o.hasSeparate then
			Assets.markSoundFailed(key)
			warnSkipped(
				name,
				key,
				"music and vocals (one file)",
				"Roblox wouldn't send it after " .. FETCH_TRIES .. " tries; the next line says why"
			)
			o:_rebuild()
		else
			warnSkipped(
				name,
				key,
				if o.isMix then "music and vocals (one file)" else "music",
				"Roblox wouldn't send it after " .. FETCH_TRIES .. " tries; the next line says why"
			)
		end
	end)
end

-- builds the song's audio again (now without the files that failed) and carries on where it was
function SongAudio:_rebuild()
	local wasPlaying, started, finished = self.playing, self.started, self.finished
	local t = self:getTime()
	local onComplete = self.onComplete
	local args = self.args
	local fresh = SongAudio.new(args[1], args[2], args[3], args[4])
	fresh.ref.obj = self
	local oldFolder = self.folder
	for k in pairs(self) do
		self[k] = nil
	end
	for k, v in pairs(fresh) do
		self[k] = v
	end
	oldFolder:Destroy()
	self.onComplete = onComplete
	self.started, self.finished = started, finished
	self.silentTime = t
	if wasPlaying then
		self:play(t)
	else
		self:setTime(t)
	end
end

-- true while the instrumental hasn't loaded yet (or won't): the song's own clock runs meanwhile
function SongAudio:_waiting(): boolean
	return self.hasInst and not self.partSilent and not self.inst.IsLoaded
end

-- self.voices, playerVoice and opponentVoice from the parts each vocal slot plays now
function SongAudio:_refreshVoices()
	local list = {}
	self.playerVoice, self.opponentVoice = nil, nil
	for _, slot in self.voiceSlots do
		local v = slot.cur
		if v then
			table.insert(list, v)
			if slot.role == "player" then
				self.playerVoice = v
			else
				self.opponentVoice = v
			end
		end
	end
	self.voices = list
end

-- a parted vocal moves to the part that holds `t` seconds (play: start it if the song is playing)
function SongAudio:_voiceParts(t: number, play: boolean)
	local changed = false
	for _, slot in self.voiceSlots do
		local parts = slot.parts
		if parts then
			local index = 1
			for i = 2, #parts do
				if t >= parts[i].switch then
					index = i
				end
			end
			local p = parts[index]
			if slot.cur ~= p.sound then
				local old = slot.cur
				local vol = if old then old.Volume else 1
				if old and old.IsPlaying then
					old:Stop()
				end
				slot.cur = p.sound
				if p.sound then
					self.vOff[p.sound] = p.start
					p.sound.Volume = vol
					if play then
						p.sound:Play()
					end
					p.sound.TimePosition = math.max(0, t - p.start)
				end
				changed = true
			end
		end
	end
	if changed then
		self:_refreshVoices()
	end
end

-- where a vocal should be at song time `t` (its part may start later in the song)
function SongAudio:_vpos(v: Sound, t: number): number
	return math.max(0, t - (self.vOff[v] or 0))
end

-- the part of a parted song that holds this time (seconds)
function SongAudio:_partAt(t: number): number
	local index = 1
	for i = 2, #self.parts do
		if t >= self.parts[i].switch then
			index = i
		end
	end
	return index
end

-- moves to another part of a parted song. A part with no asset ID yet keeps time as a silent clock.
function SongAudio:_usePart(index: number, t: number, play: boolean)
	local old = self.inst
	local p = self.parts[index]
	self.part = index
	self.partOffset = p.start
	if p.sound then
		self.inst = p.sound
		self.partSilent = false
		if play then
			p.sound:Play()
		end
		p.sound.TimePosition = math.max(0, t - p.start)
	else
		self.partSilent = true
		self.silentTime = t * 1000
	end
	for i, q in self.parts do
		if i ~= index and q.sound and q.sound.IsPlaying then
			q.sound:Stop()
		end
	end
	if old ~= self.inst and old.IsPlaying then
		old:Stop()
	end
end

-- length in ms (the instrumental's, once Roblox knows it)
function SongAudio:length(): number
	if self.endAt then
		return self.endAt * 1000
	end
	local last = self.parts[#self.parts]
	if last then
		if last.sound and last.sound.TimeLength > 0 then
			return (last.start + last.sound.TimeLength) * 1000
		end
		return self.fallbackLength
	end
	if self.hasInst and self.inst.TimeLength > 0 then
		return self.inst.TimeLength * 1000
	end
	return self.fallbackLength
end

-- position in ms
function SongAudio:getTime(): number
	if self.hasInst and not self.partSilent and not self:_waiting() then
		return (self.inst.TimePosition + self.partOffset) * 1000
	end
	return self.silentTime
end

function SongAudio:setTime(ms: number)
	self.silentTime = ms
	self.pausedAt = nil
	self.settleUntil = os.clock() + SETTLE_TIME
	self.drift = {}
	local t = math.max(0, ms) / 1000
	if #self.parts > 0 then
		self:_usePart(self:_partAt(t), t, self.playing and self.started)
	elseif self.hasInst then
		self.inst.TimePosition = t
	end
	self:_voiceParts(t, self.playing and self.started)
	for _, v in self.voices do
		v.TimePosition = self:_vpos(v, t)
	end
end

-- puts every track at `t` seconds (the instrumental part holding it and each vocal) without starting them
function SongAudio:_placeAll(t: number)
	t = math.max(0, t)
	if #self.parts > 0 then
		local index = self:_partAt(t)
		if index ~= self.part then
			self:_usePart(index, t, false)
		end
	end
	if self.hasInst and not self.partSilent then
		self.inst.TimePosition = math.max(0, t - self.partOffset)
	end
	self:_voiceParts(t, false)
	for _, v in self.voices do
		v.PlaybackSpeed = 1
		v.TimePosition = self:_vpos(v, t)
	end
	self.drift = {}
	self.lastSeek = {}
	-- right after a start, a pause or a jump Roblox can let one track begin a moment late, so for
	-- a short while any gap is closed by a jump straight away (see update)
	self.settleUntil = os.clock() + SETTLE_TIME
end

function SongAudio:play(fromMs: number?)
	self.started = true
	self.playing = true
	local t = if fromMs then math.max(0, fromMs) / 1000 else self:getTime() / 1000
	self.silentTime = t * 1000
	self:_placeAll(t)
	if self.hasInst and not self.partSilent then
		self.inst:Play()
	end
	for _, v in self.voices do
		v:Play()
	end
	-- Play can reset a sound's position, so place them again now they run
	self:_placeAll(t)
end

function SongAudio:pause()
	if self.playing then
		-- where the song stopped, so it starts again from exactly there with every track together
		self.pausedAt = self:getTime() / 1000
	end
	self.playing = false
	if self.hasInst and not self.partSilent then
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
	local t = self.pausedAt or self:getTime() / 1000
	self.pausedAt = nil
	self.playing = true
	self:_placeAll(t)
	if self.hasInst and not self.partSilent then
		self.inst:Resume()
	end
	for _, v in self.voices do
		v:Resume()
	end
	self:_placeAll(t)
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
	if self:_waiting() then
		self.wasWaiting = true
		self.silentTime += dt * 1000
		if self.silentTime >= self.fallbackLength then
			self.playing = false
			self.finished = true
			return
		end
		self:_syncVoices(self.silentTime / 1000)
		return
	elseif self.wasWaiting then
		-- the music loaded late: it joins in where the song is now
		self.wasWaiting = false
		self.inst.TimePosition = math.max(0, self.silentTime / 1000 - self.partOffset)
		if not self.inst.IsPlaying then
			self.inst:Play()
			self.inst.TimePosition = math.max(0, self.silentTime / 1000 - self.partOffset)
		end
	end
	if not self.hasInst or self.partSilent then
		self.silentTime += dt * 1000
		if self.partSilent and self.part < #self.parts then
			local nextIndex = self:_partAt(self.silentTime / 1000)
			if nextIndex > self.part then
				self:_usePart(nextIndex, self.silentTime / 1000, true)
			end
		end
		if self.silentTime >= self.fallbackLength then
			self.playing = false
			self.finished = true
			return
		end
		-- no instrumental (no asset ID yet, or Roblox turned it down): the vocals follow the
		-- silent clock so they stay with the notes
		self:_syncVoices(self.silentTime / 1000)
		return
	end
	-- a parted song: switch to the next part inside the bit both parts hold
	local nextPart = self.parts[self.part + 1]
	if nextPart and self.inst.TimePosition + self.partOffset >= nextPart.switch then
		self:_usePart(self.part + 1, self.inst.TimePosition + self.partOffset, true)
		if self.partSilent then
			return
		end
	end
	-- a one-file audio that runs on past its music: the song ends where the music does
	if self.endAt and self.inst.TimePosition + self.partOffset >= self.endAt then
		self.inst:Stop()
		self.playing = false
		self.finished = true
		return
	end
	self:_syncVoices(self.inst.TimePosition + self.partOffset)
end

-- PlayState.resyncVocals, made gentle (see the top of this file). t: where the song is, in seconds.
function SongAudio:_syncVoices(t: number)
	local now = os.clock()
	self.drift = self.drift or {}
	self.lastSeek = self.lastSeek or {}
	self:_voiceParts(t, true)
	local songT = t
	for _, v in self.voices do
		t = self:_vpos(v, songT)
		if not v.IsPlaying then
			-- vocals that stopped on their own while the song plays on (Roblox can drop a sound,
			-- most often one turned down to nothing after a miss) start again where the song is
			if v.TimeLength > 0 and t < v.TimeLength - 0.2 then
				v:Play()
				v.TimePosition = t
				self.drift[v] = 0
				self.lastSeek[v] = now
			end
			continue
		end
		if t >= v.TimeLength then
			continue
		end
		local raw = v.TimePosition - t
		if now < (self.settleUntil or 0) then
			-- just started or resumed: line them up at once instead of drifting back slowly
			if math.abs(raw) > SETTLE_THRESHOLD and now - (self.lastSeek[v] or 0) > SETTLE_COOLDOWN then
				v.TimePosition = t
				v.PlaybackSpeed = 1
				self.lastSeek[v] = now
			end
			self.drift[v] = 0
			continue
		end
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
	self.destroyed = true
	self.folder:Destroy()
end

return SongAudio
