--!strict
-- Audio: FunkinSound.playOnce / playMusic for Roblox.
--
-- The music keeps playing between screens (persist: true) and drives the
-- Conductor. If a track has no asset ID yet, the game still keeps time with a
-- silent clock, so the title screen's beats and the menus work while testing.

local SoundService = game:GetService("SoundService")
local Assets = require(script.Parent.Assets)
local AssetAccess = require(script.Parent.AssetAccess)
local Conductor = require(script.Parent.Conductor)

local Audio = {}

local folder: Folder? = nil
local function getFolder(): Folder
	if not folder then
		local f = Instance.new("Folder")
		f.Name = "FunkinAudio"
		f.Parent = SoundService
		folder = f
	end
	return folder :: Folder
end

local oneShots: { Sound } = {}

Audio.music = nil :: Sound?
Audio.musicKey = nil :: string?

-- silent clock for tracks that aren't uploaded yet
local silentTime = 0
local silent = false

-- running volume fade on the music (FlxSound.fadeIn / fadeOut)
local fade: { from: number, to: number, time: number, duration: number, onDone: (() -> ())? }? = nil

-- Fire-and-forget sound effect (scroll, confirm, cancel...)
function Audio.playOnce(key: string, volume: number?)
	local id = Assets.getSound(key)
	if not id then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = key
	sound.SoundId = id
	sound.Volume = volume or 1
	sound.Parent = getFolder()
	table.insert(oneShots, sound)
	local function done()
		local i = table.find(oneShots, sound)
		if i then
			table.remove(oneShots, i)
		end
		sound:Destroy()
	end
	sound.Ended:Once(done)
	-- a sound Roblox never manages to play (turned down, or still in review) never ends: it goes
	-- after a while instead of piling up
	task.delay(30, function()
		if sound.Parent and not sound.IsPlaying then
			done()
		end
	end)
	sound:Play()
	return sound
end

-- A looping sound that isn't the music (FunkinSound.load(path, volume, looped)),
-- like the drums under the lag adjustment page. It stops on the next state change.
export type LoopSound = {
	sound: Sound,
	play: (self: LoopSound, fromStart: boolean?) -> (),
	pause: (self: LoopSound) -> (),
	setVolume: (self: LoopSound, volume: number) -> (),
	getVolume: (self: LoopSound) -> number,
	-- FlxSound.fadeIn / fadeOut: from nil keeps the current volume
	fade: (self: LoopSound, duration: number, from: number?, to: number) -> (),
	-- position in ms, or nil when the sound isn't uploaded (so nothing to keep in time)
	getTime: (self: LoopSound) -> number?,
	setTime: (self: LoopSound, ms: number) -> (),
	destroy: (self: LoopSound) -> (),
}

local loopFades: { [Sound]: { from: number, to: number, time: number, duration: number } } = {}

function Audio.loadLoop(key: string, volume: number?): LoopSound
	local id = Assets.getSound(key)
	local sound = Instance.new("Sound")
	sound.Name = "Loop_" .. key
	sound.SoundId = id or ""
	sound.Volume = volume or 1
	sound.Looped = true
	sound.Parent = getFolder()
	table.insert(oneShots, sound)
	local handle = {} :: any
	handle.sound = sound
	function handle.play(_self: LoopSound, fromStart: boolean?)
		if fromStart then
			sound.TimePosition = 0
		end
		if id then
			if sound.IsPaused then
				sound:Resume()
			else
				sound:Play()
			end
		end
	end
	function handle.pause(_self: LoopSound)
		sound:Pause()
	end
	function handle.setVolume(_self: LoopSound, v: number)
		sound.Volume = v
	end
	function handle.getVolume(_self: LoopSound): number
		return sound.Volume
	end
	function handle.fade(_self: LoopSound, duration: number, from: number?, to: number)
		if from then
			sound.Volume = from
		end
		loopFades[sound] = { from = sound.Volume, to = to, time = 0, duration = duration }
	end
	function handle.getTime(_self: LoopSound): number?
		if not id then
			return nil
		end
		return sound.TimePosition * 1000
	end
	function handle.setTime(_self: LoopSound, ms: number)
		sound.TimePosition = ms / 1000
	end
	function handle.destroy(_self: LoopSound)
		loopFades[sound] = nil
		local i = table.find(oneShots, sound)
		if i then
			table.remove(oneShots, i)
		end
		sound:Destroy()
	end
	return handle :: LoopSound
end

-- Background music that keeps playing between menus (persist: true).
-- If the same track is already playing it is left alone (restartTrack: false).
-- Returns true if a track was started.
function Audio.playMusic(
	key: string,
	opts: {
		volume: number?,
		startingVolume: number?,
		looped: boolean?,
		overrideExisting: boolean?,
		restartTrack: boolean?,
	}?
): boolean
	local o = opts or {}
	if Audio.music and Audio.musicKey == key and not o.restartTrack then
		return false
	end
	if Audio.music then
		if o.overrideExisting == false then
			return false
		end
		Audio.music:Destroy()
		Audio.music = nil
	end
	fade = nil
	local id = Assets.getSound(key)
	local sound = Instance.new("Sound")
	sound.Name = "Music_" .. key
	sound.SoundId = id or ""
	sound.Volume = o.startingVolume or o.volume or 1
	sound.Looped = if o.looped ~= nil then o.looped else true
	sound.Parent = getFolder()
	if id then
		sound:Play()
		-- a track Roblox never sends: say why in the console (who uploaded it, who owns the game)
		task.delay(8, function()
			if sound.Parent and not sound.IsLoaded then
				AssetAccess.explain(id, key)
			end
		end)
	end
	silent = id == nil
	silentTime = 0
	Audio.music = sound
	Audio.musicKey = key

	-- FunkinSound.playMusic loads the track's metadata and sets the Conductor's tempo
	local meta = Assets.getMusicMeta(key)
	if meta and meta.timeChanges then
		Conductor.instance:mapTimeChanges(meta.timeChanges)
	else
		Conductor.instance:mapTimeChanges({ { t = 0, bpm = Conductor.DEFAULT_BPM } })
	end
	return true
end

-- Music position in milliseconds (FlxG.sound.music.time)
function Audio.musicTime(): number
	local music = Audio.music
	if not music then
		return 0
	end
	if silent then
		return silentTime * 1000
	end
	return music.TimePosition * 1000
end

function Audio.stopMusic()
	if Audio.music then
		Audio.music:Destroy()
	end
	Audio.music = nil
	Audio.musicKey = nil
	fade = nil
end

-- FlxSound.fadeIn(duration, from, to)
function Audio.fadeIn(duration: number, from: number?, to: number?, onDone: (() -> ())?)
	if not Audio.music then
		return
	end
	local f = from or 0
	Audio.music.Volume = f
	fade = { from = f, to = to or 1, time = 0, duration = duration, onDone = onDone }
end

-- FlxSound.fadeOut(duration, to)
function Audio.fadeOut(duration: number, to: number?, onDone: (() -> ())?)
	if not Audio.music then
		return
	end
	fade = { from = Audio.music.Volume, to = to or 0, time = 0, duration = duration, onDone = onDone }
end

-- Called once a frame by the StateManager.
function Audio.update(dt: number)
	for sound, f in loopFades do
		if sound.Parent == nil then
			loopFades[sound] = nil
		else
			f.time += dt
			local p = math.min(1, f.time / math.max(f.duration, 1e-6))
			sound.Volume = f.from + (f.to - f.from) * p
			if p >= 1 then
				loopFades[sound] = nil
			end
		end
	end
	local music = Audio.music
	if not music then
		return
	end
	if silent then
		silentTime += dt
	end
	local f = fade
	if f then
		f.time += dt
		local p = math.min(1, f.time / math.max(f.duration, 1e-6))
		music.Volume = f.from + (f.to - f.from) * p
		if p >= 1 then
			fade = nil
			if f.onDone then
				f.onDone()
			end
		end
	end
end

-- Like FunkinSound.stopAllAudio() on a state change: stops sound effects, keeps the music.
function Audio.stopAllSounds()
	for _, s in oneShots do
		s:Destroy()
	end
	table.clear(oneShots)
end

return Audio
