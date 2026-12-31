--!strict
-- The bits of Funkin's stage, song and character scripts (assets/scripts/*.hxc) that gameplay needs.
-- Cutscenes are left out on purpose for now.
--
--   stages/tankmanBattlefield.hxc   the tank rolling across the back of the battlefield
--   characters/pico-speaker.hxc     Pico on the speaker shoots in time with the "picospeaker" chart
--   songs/stress.hxc + props/TankmanSpriteGroup.hxc + props/TankmanSprite.hxc
--                                   tankmen run in from the sides and get shot (Stress)
--   Vs Hijinx: mods/hijinx/scripts/stages/hijinx.hxc, in Hijinx.luau
--   Vs Whitty: its song, stage and character scripts, in Whitty.luau
--   Vs Kapi: its song and stage scripts, in Kapi.luau
--   VS Sonic.exe Rerun: its HUD, song, stage and event scripts, in Rerun.luau
--   characters/nene*.hxc: Nene's A-Bot speaker and her knife, in Nene.luau
--   the Arby's mod (Psych Engine): its stage, intro and HUD scripts, in Arbys.luau
--   Sonic Party Hard (Psych Engine): its 4:3 screen, HUD, stage, song scripts and intro video, in SonicPartyHard.luau
--   green exe (Codename Engine): Green Sun and its Luis mix, camera, silhouettes and HUD, in GreenExe.luau
--   Vs Sonic.exe Unofficial (Psych Engine): its camera, stage changes and events, in Unofficial.luau
--   the base game's other stage and character scripts (lightning, train, limo, dark characters), in BaseStages.luau

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local ChartLoader = require(script.Parent.ChartLoader)
local Hijinx = require(script.Parent.Hijinx)
local Whitty = require(script.Parent.Whitty)
local Kapi = require(script.Parent.Kapi)
local Dissonance = require(script.Parent.Dissonance)
local Miku = require(script.Parent.Miku)
local Arbys = require(script.Parent.Arbys)
local SonicPartyHard = require(script.Parent.SonicPartyHard)
local GreenExe = require(script.Parent.GreenExe)
local Unofficial = require(script.Parent.Unofficial)
local Sky = require(script.Parent.Sky)
local Rerun = require(script.Parent.Rerun)
local Nene = require(script.Parent.Nene)
local Blazin = require(script.Parent.Blazin)
local Garcello = require(script.Parent.Garcello)
local Tricky = require(script.Parent.Tricky)
local SonicExe = require(script.Parent.SonicExe)
local LyricsEvent = require(script.Parent.LyricsEvent)
local BaseStages = require(script.Parent.BaseStages)

local GAME_W = 1280

local Scripts = {}
Scripts.__index = Scripts

local function findProp(stage: any, name: string): any?
	for _, p in stage.props do
		if p.propName == name then
			return p
		end
	end
	return nil
end

local function randFloat(a: number, b: number): number
	return a + math.random() * (b - a)
end

-- picospeaker chart notes (time, direction), sorted by time
local function picoNotes(play: any): { { time: number, data: number } }
	local chart = ChartLoader.load(play.songId, play.variation, "picospeaker")
	local out = {}
	if chart then
		for _, n in chart.notes do
			table.insert(out, { time = n.time, data = n.data % 4 })
		end
		table.sort(out, function(a, b)
			return a.time < b.time
		end)
	end
	return out
end

------------------------------------------------------------------------ TankmanSprite.hxc

local TANKMAN_SHEET = "week7/tankmanKilled1"

local function newTankman(parent: Instance, strumTime: number, goingRight: boolean, y: number, scale: number): any
	local s = Sprite.atlas(parent, TANKMAN_SHEET, "TANKMAN")
	s:addByPrefix("run", "tankman running", 24, true)
	s:addByPrefix("shot", "John Shot " .. math.random(1, 2), 24, false)
	s:play("run", true)
	-- start the run on a random frame
	local anim = s.animations and s.animations.run
	if anim and #anim.frames > 0 then
		s:play("run", true, false, math.random(1, #anim.frames) - 1)
	end
	-- the sprite sizes itself to 0.4 and sets its hitbox, then the group sets the scale back
	-- to 1 (1.1 on the harder stage), so it draws full size with the 0.4 hitbox's offsets
	s:setGraphicSize(s.frameWidth * 0.4)
	s:updateHitbox()
	s.scaleX, s.scaleY = scale, scale
	s.x, s.y = 9999, y
	s.flipX = not goingRight
	s.zIndex = 30
	return {
		sprite = s,
		strumTime = strumTime,
		goingRight = goingRight,
		endingOffset = randFloat(50, 200),
		runSpeed = randFloat(0.6, 1),
		flicker = nil :: number?, -- seconds into the death flicker
		dead = false,
	}
end

local function updateTankman(t: any, dt: number, songPos: number)
	local s = t.sprite
	s:update(dt)
	local cur = s:getCurrentAnimation()
	if cur == "shot" and t.flicker == nil and (s.animIndex or 1) - 1 >= 10 then
		t.flicker = 0
	end
	if t.flicker then
		-- FlxFlicker: 0.3 s blinking every 1/10 s, then 0.3 s every 1/20 s, then gone
		t.flicker += dt
		local f = t.flicker
		if f >= 0.6 then
			t.dead = true
			s.visible = false
			return
		end
		local interval = if f < 0.3 then 1 / 10 else 1 / 20
		local start = if f < 0.3 then 0 else 0.3
		s.visible = math.floor((f - start) / interval) % 2 == 1
	end
	if songPos >= t.strumTime and cur == "run" then
		s:play("shot", true)
		s.offsetX, s.offsetY = 300, 200
		cur = "shot"
	end
	if cur == "run" then
		local runFactor = (songPos - t.strumTime) * t.runSpeed
		if not t.goingRight then
			s.x = (GAME_W * 0.02 - t.endingOffset) + runFactor
		else
			s.x = (GAME_W * 0.74 + t.endingOffset) - runFactor
		end
	end
end

------------------------------------------------------------------------

function Scripts.attach(play: any): any
	local self = setmetatable({}, Scripts) :: any
	self.play = play
	self.stage = play.stage
	self.parent = play.gameLayer
	local stageId = string.gsub(play.stage.id or "", "Harder$", "")

	-- tankmanBattlefield.hxc
	if stageId == "tankmanBattlefield" then
		self.tankRolling = findProp(play.stage, "tankRolling")
		self.tankAngle = math.random(-90, 45)
		self.tankSpeed = randFloat(5, 7)
		self.tankX = 400
		self:moveTank(0)
	end

	-- Vs Hijinx's stage script
	if stageId == "hijinx" then
		self.hijinx = Hijinx.new(play)
		self.skipCountdown = true
	end

	-- Vs Whitty's song and stage scripts
	if not play.customVersus and Whitty.wants(play) then
		self.whitty = Whitty.new(play)
	end

	-- Vs Kapi's song and stage scripts (its traffic light holds the countdown back a moment)
	if not play.customVersus and Kapi.wants(play) then
		self.kapi = Kapi.new(play)
		self.countdownDelay = Kapi.COUNTDOWN_DELAY
	end

	-- Dissonance (Remake)'s stage script (it starts the song with no countdown)
	if not play.customVersus and Dissonance.wants(play) then
		self.dissonance = Dissonance.new(play)
		self.skipCountdown = true
	end

	-- Sky Reborn's stage, song and character scripts
	if not play.customVersus and Sky.wants(play) then
		self.sky = Sky.new(play)
	end

	-- VS Sonic.exe Rerun's HUD, song, stage and event scripts (most of its songs skip the countdown)
	if not play.customVersus and Rerun.wants(play) then
		self.rerun = Rerun.new(play)
		if Rerun.skipsCountdown(play) then
			self.skipCountdown = true
		end
	end

	-- the base game's stage scripts and the dark characters' normal selves
	if BaseStages.wants(play) then
		self.base = BaseStages.new(play)
	end

	-- nene.hxc and the Nenes made from it (multiplayer too: she sits on her speaker there as well)
	if Nene.wants(play) then
		self.nene = Nene.new(play)
	end

	-- Weekend 1's Blazin: the blurred street, its lightning and the fight
	if Blazin.wants(play) then
		self.blazin = Blazin.new(play, self.nene)
	end

	-- Smoke 'Em Out Struggle and Vs Tricky: their stage, song, character and note kind scripts
	-- (each answers the same calls; see each file)
	self.extra = {}
	if Garcello.wants(play) then
		self.garcello = Garcello.new(play)
		table.insert(self.extra, self.garcello)
	end
	if Tricky.wants(play) then
		self.tricky = Tricky.new(play)
		table.insert(self.extra, self.tricky)
	end
	-- VS Sonic.exe 2.5 (Soulless and Final Escape start with no countdown)
	if SonicExe.wants(play) then
		self.exe = SonicExe.new(play)
		table.insert(self.extra, self.exe)
		if play.songId == "soulless" or play.songId == "final-escape" then
			self.skipCountdown = true
		end
	end

	-- the Miku mod (Kade Engine): its PlayState's crowd, lights, zooms, title cards and Perfect popups
	if Miku.wants(play) then
		self.miku = Miku.new(play)
		table.insert(self.extra, self.miku)
	end
	-- the Arby's mod (Psych Engine): its stage, intro and HUD scripts (it starts with no countdown)
	if Arbys.wants(play) then
		self.arbys = Arbys.new(play)
		table.insert(self.extra, self.arbys)
		self.skipCountdown = true
	end
	-- Sonic Party Hard (Psych Engine): its 4:3 screen, HUD, stage and song scripts, and its intro video
	if SonicPartyHard.wants(play) then
		self.sph = SonicPartyHard.new(play)
		table.insert(self.extra, self.sph)
	end
	if GreenExe.wants(play) then
		self.gexe = GreenExe.new(play)
		table.insert(self.extra, self.gexe)
	end
	-- Vs Sonic.exe Unofficial (Psych Engine): its camera, stage changes and events (the Rerun port's
	-- SonicExe.luau does its note kinds, static and jumpscares)
	if Unofficial.wants(play) then
		self.unofficial = Unofficial.new(play, self.exe)
		table.insert(self.extra, self.unofficial)
	end

	-- the "Lyrics" event of songs from other mods (Nerves, Too Slow, Prey, Final Escape)
	if LyricsEvent.wants(play, self.rerun ~= nil) then
		table.insert(self.extra, LyricsEvent.new(play))
	end

	-- pico-speaker.hxc
	local girl = play.stage:getCharacter("girl")
	if girl and girl.charId == "pico-speaker" and girl.playAnimation then
		self.pico = girl
		self.picoNotes = picoNotes(play)
		girl:playAnimation("idle", true, true)
	end
	-- otis-speaker.hxc: the same picospeaker chart, each note's own direction (no random step)
	if girl and girl.charId == "otis-speaker" and girl.playAnimation then
		self.pico = girl
		self.picoExact = true
		self.picoNotes = picoNotes(play)
		girl.ignoreExclusionPref = girl.ignoreExclusionPref or {}
		for i = 1, 4 do
			table.insert(girl.ignoreExclusionPref, "shoot" .. i)
		end
		girl:playAnimation("idle", true, true)
	end

	-- stress.hxc: the running tankmen (not in "minimal mode"; this port has none)
	if play.songId == "stress" and stageId == "tankmanBattlefield" and Assets.isReady("Atlases", TANKMAN_SHEET) then
		self.tankmenEnabled = true
		self.isHarder = string.find(play.stage.id or "", "Harder$") ~= nil
	end
	self:reset()
	return self
end

-- the song starts over (onCountdownStart / onSongRetry)
-- the running tankmen only appear mid-song, so ask for their pictures up front
-- a song's own game over (a different picture, music and sounds), or nil for the usual one
function Scripts:deathStyle(): any?
	if self.kapi then
		return self.kapi:deathStyle()
	end
	return nil
end

function Scripts:prefetch()
	if self.tankmenEnabled then
		Assets.prefetch("Atlases", TANKMAN_SHEET)
	end
	if self.hijinx then
		self.hijinx:prefetch()
	end
	if self.whitty then
		self.whitty:prefetch()
	end
	if self.kapi then
		self.kapi:prefetch()
	end
	if self.dissonance then
		self.dissonance:prefetch()
	end
	if self.sky then
		self.sky:prefetch()
	end
	if self.rerun then
		self.rerun:prefetch()
	end
	if self.blazin then
		self.blazin:prefetch()
	end
	for _, m in self.extra do
		m:prefetch()
	end
end

-- the conductor's beat and step, every frame (stage scripts' onBeatHit / onStepHit)
function Scripts:onTime(beat: number, step: number)
	if self.base then
		self.base:onTime(beat, step)
	end
	if self.hijinx then
		self.hijinx:onTime(beat, step)
	end
	if self.whitty then
		self.whitty:onTime(beat, step)
	end
	if self.kapi then
		self.kapi:onTime(beat, step)
	end
	if self.dissonance then
		self.dissonance:onTime(beat, step)
	end
	if self.sky then
		self.sky:onTime(beat, step)
	end
	if self.rerun then
		self.rerun:onTime(beat, step)
	end
	for _, m in self.extra do
		m:onTime(beat, step)
	end
end

-- the player hit or missed a note (onNoteHit / onNoteMiss)
function Scripts:playerNoteHit(n: any)
	if self.blazin then
		self.blazin:noteHit(n)
	end
	if self.base then
		self.base:noteKindHit(n)
	end
	if self.nene then
		self.nene:noteKind(n)
	end
	if self.whitty then
		self.whitty:playerNoteHit(n)
	end
	if self.kapi then
		self.kapi:playerNoteHit(n)
	end
	if self.dissonance then
		self.dissonance:playerNoteHit(n)
	end
	if self.sky then
		self.sky:playerNoteHit(n)
	end
	if self.rerun then
		self.rerun:playerNoteHit(n)
	end
	for _, m in self.extra do
		m:playerNoteHit(n)
	end
end

function Scripts:playerNoteMiss(n: any)
	if self.blazin then
		self.blazin:noteMiss(n)
	end
	if self.base then
		self.base:noteKindMiss(n)
	end
	if self.nene then
		self.nene:noteKind(n)
	end
	if self.whitty then
		self.whitty:playerNoteMiss(n)
	end
	if self.kapi then
		self.kapi:playerNoteMiss(n)
	end
	if self.dissonance then
		self.dissonance:playerNoteMiss(n)
	end
	if self.sky then
		self.sky:playerNoteMiss(n)
	end
	if self.rerun then
		self.rerun:playerNoteMiss(n)
	end
	for _, m in self.extra do
		m:playerNoteMiss(n)
	end
end

-- a key pressed with no note to hit (onNoteGhostMiss)
function Scripts:ghostMiss(direction: number)
	if self.blazin then
		self.blazin:ghostMiss()
	end
	if self.exe then
		self.exe:ghostMiss()
	end
end

-- the countdown begins (onCountdownStart), after the arrows are in place
function Scripts:countdownStart()
	if self.exe then
		self.exe:countdownStart()
	end
end

-- the ring key (VS Sonic.exe 2.5's EXERingMechanic) went down or up
function Scripts:ringKey(down: boolean, key: any, time: number)
	if self.exe then
		self.exe:ringKey(down, key, time)
	end
end

-- the judgement a hit is shown and counted as (VS Sonic.exe 2.5's rings turn a bad or meh into a good)
function Scripts:adjustJudgement(n: any, rating: string): string
	if self.exe then
		return self.exe:adjustJudgement(n, rating)
	end
	return rating
end

-- true when a script takes a ghost miss for itself (onNoteGhostMiss cancelled)
function Scripts:cancelsGhostMiss(direction: number): boolean
	if self.exe then
		return self.exe:cancelsGhostMiss(direction)
	end
	return false
end

-- true when a script takes a dropped hold note's penalty for itself (onNoteHoldDrop cancelled)
function Scripts:cancelsHoldDrop(h: any): boolean
	if self.exe then
		return self.exe:cancelsHoldDrop(h)
	end
	return false
end

-- true when a script cancels this player's hit once it is judged (Sonic.exe's phantom notes)
function Scripts:cancelsHit(n: any, rating: string): boolean
	if self.exe then
		return self.exe:cancelsHit(n, rating)
	end
	return false
end

-- true when the opponent lets this note go by unhit (Sonic.exe's phantom notes)
function Scripts:letsOpponentNoteGo(n: any): boolean
	if self.exe then
		return self.exe:letsOpponentNoteGo(n)
	end
	return false
end

-- the countdown moved on a step (onCountdownStep): 0 to 3 are three, two, one, go; 4 is its end
function Scripts:countdownStep(stepNo: number)
	if self.kapi then
		self.kapi:countdownStep(stepNo)
	end
	for _, m in self.extra or {} do
		if m.countdownStep then
			m:countdownStep(stepNo)
		end
	end
end

-- a chart event (onSongEvent)
function Scripts:songEvent(e: any)
	if self.nene then
		self.nene:songEvent(e)
	end
	if self.whitty then
		self.whitty:songEvent(e)
	end
	if self.kapi then
		self.kapi:songEvent(e)
	end
	if self.dissonance then
		self.dissonance:songEvent(e)
	end
	if self.sky then
		self.sky:songEvent(e)
	end
	if self.rerun then
		self.rerun:songEvent(e)
	end
	for _, m in self.extra do
		m:songEvent(e)
	end
end

-- true while a script holds the countdown back (an opening cutscene is playing)
function Scripts:holdsStart(dt: number): boolean
	if self.tricky and self.tricky:holdsStart(dt) then
		return true
	end
	if self.exe and self.exe:holdsStart(dt) then
		return true
	end
	if self.sph and self.sph:holdsStart(dt) then
		return true
	end
	if self.rerun and self.rerun.holdsStart then
		return self.rerun:holdsStart(dt)
	end
	return false
end

-- true when a script takes this player's note hit for itself (a note kind with its own hit: the usual
-- judging, score and animation don't happen)
function Scripts:takesPlayerNote(n: any): boolean
	if self.tricky then
		return self.tricky:takesPlayerNote(n)
	end
	if self.exe then
		return self.exe:takesPlayerNote(n)
	end
	return false
end

-- true when a script cancels this note's miss (a note kind that may go by)
function Scripts:cancelsMiss(n: any): boolean
	if self.sph and self.sph:cancelsMiss(n) then
		return true
	end
	if self.unofficial and self.unofficial:cancelsMiss(n) then
		return true
	end
	if self.tricky then
		return self.tricky:cancelsMiss(n)
	end
	if self.exe then
		return self.exe:cancelsMiss(n)
	end
	return false
end

-- true when a script takes this opponent note for itself (no strum glow, nobody else sings it)
function Scripts:takesOpponentNote(n: any): boolean
	if self.rerun and self.rerun.takesOpponentNote then
		return self.rerun:takesOpponentNote(n)
	end
	return false
end

-- the opponent hit a note (onNoteHit for a note that isn't the player's)
function Scripts:opponentNoteHit(n: any)
	if self.unofficial then
		self.unofficial:opponentNoteHit(n)
	end
	if self.blazin then
		self.blazin:noteHit(n)
	end
	if self.base then
		self.base:noteKindHit(n)
	end
	if self.hijinx then
		self.hijinx:opponentNoteHit(n)
	end
	if self.sky then
		self.sky:opponentNoteHit(n)
	end
	if self.rerun then
		self.rerun:opponentNoteHit(n)
	end
	for _, m in self.extra do
		if m.opponentNoteHit then
			m:opponentNoteHit(n)
		end
	end
end

function Scripts:reset()
	if self.base then
		self.base:reset()
	end
	if self.nene then
		self.nene:reset()
	end
	if self.hijinx then
		self.hijinx:reset()
	end
	if self.whitty then
		self.whitty:reset()
	end
	if self.kapi then
		self.kapi:reset()
	end
	if self.dissonance then
		self.dissonance:reset()
	end
	if self.sky then
		self.sky:reset()
	end
	if self.rerun then
		self.rerun:reset()
	end
	if self.blazin then
		self.blazin:reset()
	end
	if self.pico then
		self.picoQueue = table.clone(self.picoNotes)
		self.picoIndex = 1
	end
	if self.tankmen then
		for _, t in self.tankmen do
			t.sprite:destroy()
		end
	end
	self.tankmen = {}
	self.tankmanQueue = {}
	self.tankmanIndex = 1
	if self.tankmenEnabled then
		-- TankmanSpriteGroup.initTimemap: one picospeaker note in 16, on average, is a tankman
		for _, n in picoNotes(self.play) do
			if math.random() < 1 / 16 then
				table.insert(self.tankmanQueue, { time = n.time, goingRight = not (n.data == 2 or n.data == 3) })
			end
		end
	end
	self:moveTank(0)
	for _, m in self.extra or {} do
		m:reset()
	end
end

function Scripts:moveTank(dt: number)
	local tank = self.tankRolling
	if not tank then
		return
	end
	self.tankAngle += dt * self.tankSpeed
	local a = self.tankAngle
	tank.angle = a - 90 + 15
	tank.x = self.tankX + math.cos(math.rad(a + 180)) * 1500
	tank.y = 1300 + math.sin(math.rad(a + 180)) * 1100
end

function Scripts:update(dt: number, songPos: number)
	if self.base then
		self.base:update(dt, songPos)
	end
	if self.nene then
		self.nene:update(dt, songPos)
	end
	if self.blazin then
		self.blazin:update(dt)
	end
	self:moveTank(dt)
	if self.hijinx then
		self.hijinx:update(dt, songPos)
	end
	if self.whitty then
		self.whitty:update(dt, songPos)
	end
	if self.kapi then
		self.kapi:update(dt, songPos)
	end
	if self.dissonance then
		self.dissonance:update(dt, songPos)
	end
	if self.sky then
		self.sky:update(dt, songPos)
	end
	if self.rerun then
		self.rerun:update(dt, songPos)
	end

	local pico = self.pico
	if pico and self.picoQueue then
		while self.picoIndex <= #self.picoQueue and self.picoQueue[self.picoIndex].time <= songPos do
			local n = self.picoQueue[self.picoIndex]
			self.picoIndex += 1
			local dir = n.data
			if self.picoExact then
				dir = math.clamp(dir, 0, 3)
			elseif dir == 3 then
				dir -= math.random(0, 1)
			else
				dir += math.random(0, 1)
			end
			pico:playAnimation("shoot" .. (dir + 1), true, true)
		end
	end

	if self.tankmenEnabled then
		-- TankmanSpriteGroup.update: make each tankman 3 seconds before it's shot
		while self.tankmanIndex <= #self.tankmanQueue and self.tankmanQueue[self.tankmanIndex].time <= songPos + 3000 do
			local q = self.tankmanQueue[self.tankmanIndex]
			self.tankmanIndex += 1
			local y = if self.isHarder then 350 else 200 + math.random(50, 100)
			local scale = if self.isHarder then 1.1 else 1
			table.insert(self.tankmen, newTankman(self.parent, q.time, q.goingRight, y, scale))
		end
		for i = #self.tankmen, 1, -1 do
			local t = self.tankmen[i]
			updateTankman(t, dt, songPos)
			if t.dead then
				t.sprite:destroy()
				table.remove(self.tankmen, i)
			end
		end
	end
	for _, m in self.extra do
		m:update(dt, songPos)
	end
end

function Scripts:render(camera: any)
	if self.base then
		self.base:render(camera)
	end
	if self.nene then
		self.nene:render(camera)
	end
	if self.blazin then
		self.blazin:render(camera)
	end
	if self.hijinx then
		self.hijinx:render(camera)
	end
	if self.whitty then
		self.whitty:render(camera)
	end
	if self.kapi then
		self.kapi:render(camera)
	end
	if self.dissonance then
		self.dissonance:render(camera)
	end
	if self.sky then
		self.sky:render(camera)
	end
	if self.rerun then
		self.rerun:render(camera)
	end
	for _, t in self.tankmen do
		t.sprite:render(camera)
	end
	for _, m in self.extra do
		m:render(camera)
	end
end

-- drawn on the HUD camera, after the HUD
function Scripts:renderHud(camera: any)
	if self.whitty then
		self.whitty:renderHud(camera)
	end
	if self.kapi then
		self.kapi:renderHud(camera)
	end
	if self.dissonance then
		self.dissonance:renderHud(camera)
	end
	if self.sky then
		self.sky:renderHud(camera)
	end
	if self.rerun then
		self.rerun:renderHud(camera)
	end
	for _, m in self.extra do
		m:renderHud(camera)
	end
end

-- the pause menu opened (true) or closed: a script's own sounds (a cutscene's) stop with the song
function Scripts:setPaused(on: boolean)
	if self.sph then
		self.sph:setPaused(on)
	end
	if self.rerun and self.rerun.setPaused then
		self.rerun:setPaused(on)
	end
end

function Scripts:setVisible(on: boolean)
	if self.base then
		self.base:setVisible(on)
	end
	if self.nene then
		self.nene:setVisible(on)
	end
	if self.blazin then
		self.blazin:setVisible(on)
	end
	if self.hijinx then
		self.hijinx:setVisible(on)
	end
	if self.whitty then
		self.whitty:setVisible(on)
	end
	if self.kapi then
		self.kapi:setVisible(on)
	end
	if self.dissonance then
		self.dissonance:setVisible(on)
	end
	if self.sky then
		self.sky:setVisible(on)
	end
	if self.rerun then
		self.rerun:setVisible(on)
	end
	for _, t in self.tankmen do
		t.sprite.gui.Visible = on and t.sprite.visible
	end
	for _, m in self.extra do
		m:setVisible(on)
	end
end

function Scripts:destroy()
	for _, m in self.extra or {} do
		m:destroy()
	end
	self.extra = {}
	if self.base then
		self.base:destroy()
		self.base = nil
	end
	if self.blazin then
		self.blazin:destroy()
		self.blazin = nil
	end
	if self.nene then
		self.nene:destroy()
		self.nene = nil
	end
	if self.hijinx then
		self.hijinx:destroy()
		self.hijinx = nil
	end
	if self.whitty then
		self.whitty:destroy()
		self.whitty = nil
	end
	if self.kapi then
		self.kapi:destroy()
		self.kapi = nil
	end
	if self.dissonance then
		self.dissonance:destroy()
		self.dissonance = nil
	end
	if self.sky then
		self.sky:destroy()
		self.sky = nil
	end
	if self.rerun then
		self.rerun:destroy()
		self.rerun = nil
	end
	for _, t in self.tankmen do
		t.sprite:destroy()
	end
	table.clear(self.tankmen)
end

return Scripts
