--!strict
-- Vs Kapi's song and stage scripts (mods/kapi/scripts), rewritten by hand.
--
--   modules/DpzKapiKapiSong.hxc       every Kapi song counts in with a traffic light: its start sound,
--                                     a short pause, then three, two, one, go, and it fades away
--   stages/dpz_kapiArcade*.hxc        the arcade lights change pattern on every beat; Wocky has no
--                                     little guys; the "really closed" arcade greys the characters out
--   songs/dpz_scratch-post.hxc        the new arcade goes dark between beats 144 and 360
--   songs/dpz_nyaw.hxc                the screen cuts to black near the end (not on Harder)
--   songs/dpz_pyoro.hxc + stages/dpz_kapiPyoroStage.hxc
--                                     Pyoro's city: black at the start, the HUD fades in, buildings pop up
--                                     with a yellow flash, the background changes, and Pyoro dances
--
-- Left out for now: dialogue, the Hairball cutscene, the rim-light shader on the "really closed"
-- stage (its low-detail grey is used instead), Nyaw's Pico subtitles and the death animations.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local AnimateSprite = require(Funkin.Engine.AnimateSprite)
local Camera = require(Funkin.Engine.Camera)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Clock = require(Funkin.Engine.Clock)
local Conductor = require(Funkin.Engine.Conductor)
local Names = require(Funkin.Engine.Names)

local Ease = Clock.Ease :: any

local GAME_W, GAME_H = 1280, 720
local TRAFFIC_PATH = "dpz/kapi/notestyle/kapicountdown"
local START_SOUND = "kapi_startSong"
local PYORO_BG = "dpz/kapi/stage/pyoro/bg"
-- DpzKapiKapiDeathModule.hxc: on these songs the game over is the arcade machine's heart breaking
local DEATH_PATH = "shared/dpz/kapi/stage/deathNew"
local DEATH_SONGS = { dpz_meowgen = true, ["dpz_scratch-post"] = true, dpz_pyoro = true }
local DARK_TINT = Color3.fromRGB(0x87, 0x6a, 0x73)
local GREY_TINT = Color3.fromRGB(128, 128, 128)
local WHITE = Color3.new(1, 1, 1)

local Kapi = {}
Kapi.__index = Kapi

-- DpzKapiKapiSong: the countdown waits this long after the traffic light's start sound
Kapi.COUNTDOWN_DELAY = 0.35

local function findProp(stage: any, name: string): any?
	for _, p in stage.props do
		if p.propName == name then
			return p
		end
	end
	return nil
end

function Kapi.wants(play: any): boolean
	local stageId = Names.clean(play.stage.id or "")
	return string.sub(stageId, 1, 8) == "dpz_kapi" or string.sub(play.songId or "", 1, 4) == "dpz_"
end

function Kapi.new(play: any): any
	local self = setmetatable({}, Kapi) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.stageId = Names.clean(play.stage.id or "")
	self.song = play.songId
	self.variation = Names.clean(play.variation or "default")
	self.isPyoro = self.stageId == "dpz_kapiPyoroStage"
	self.lastBeat, self.lastStep = nil :: number?, nil :: number?
	self.retried = false

	-- the traffic light, middle of the HUD
	if Assets.hasData("Atlases", TRAFFIC_PATH) then
		local t = Sprite.atlas(play.hudLayer, TRAFFIC_PATH, "KAPI")
		t:addByPrefix("start", "start", 20, false)
		t:addByIndices("start-hold", "start", { 2 }, nil, 20, false)
		t:addByPrefix("three", "step1", 20, false)
		t:addByPrefix("two", "step2", 20, false)
		t:addByPrefix("one", "step3", 20, false)
		t:addByPrefix("go", "go", 20, false)
		t.scrollX, t.scrollY = 0, 0
		t.zIndex = 1000
		t.alpha = 0
		self.traffic = t
	end

	-- the arcade's lights: a new pattern every beat
	self.lights = findProp(play.stage, "lights")
	self.lightsCount = if self.stageId == "dpz_kapiArcadeNew" then 5 else 3

	-- Wocky is played without the little guys
	if self.stageId == "dpz_kapiArcade" and self.song == "dpz_wocky" then
		local guys = findProp(play.stage, "lilguys")
		if guys then
			guys.visible = false
		end
	end

	-- the "really closed" arcade: everyone greyed out
	if self.stageId == "dpz_kapiArcadeReallyClosed" then
		for _, slot in { "boy", "girl", "dad" } do
			local c = play.stage:getCharacter(slot)
			if c then
				c.color = GREY_TINT
			end
		end
	end

	if self.isPyoro then
		self:makePyoro()
	end
	return self
end

------------------------------------------------------------------------ the traffic light countdown

function Kapi:placeTraffic()
	local t = self.traffic
	if not t then
		return
	end
	t:screenCenter()
	if self.retried then
		-- (the song's retry puts it here, a little right and up)
		t.x += 120
		t.y -= 50
	end
end

function Kapi:countdownStep(stepNo: number)
	local t = self.traffic
	if not t then
		return
	end
	local anim = ({ "three", "two", "one", "go" })[stepNo + 1]
	if anim then
		t:play(anim, true)
	elseif stepNo == 4 then
		-- onCountdownEnd: fades away over one beat
		self.clock:cancelTweensOf(t)
		self.clock:tweenProps(t, { alpha = 0 }, Conductor.instance:beatLengthMs() / 1000, Ease.cubeInOut)
	end
end

------------------------------------------------------------------------ dpz_kapiArcadeNew: the dark arcade

function Kapi:altBackground(dark: boolean)
	local stage = self.stage
	local bgDark, bg = findProp(stage, "BG-dark"), findProp(stage, "BG")
	if bgDark then
		bgDark.visible = dark
	end
	if bg then
		bg.visible = not dark
	end
	local tint = if dark then DARK_TINT else WHITE
	for _, slot in { "boy", "girl", "dad" } do
		local c = stage:getCharacter(slot)
		if c then
			c.color = tint
		end
	end
	local front = findProp(stage, "front")
	if front then
		front.color = tint
	end
end

------------------------------------------------------------------------ Pyoro

function Kapi:makePyoro()
	local play = self.play
	local stage = self.stage
	-- only Pyoro himself is in this song
	for _, slot in { "girl", "dad" } do
		local c = stage:getCharacter(slot)
		if c then
			c.visible = false
		end
	end
	-- the yellow flash when a building appears (on the HUD)
	local yellow =
		Sprite.solid(play.hudLayer, Color3.fromRGB(0xff, 0xee, 0x00), GAME_W * 1.5, GAME_H * 1.5, "PyoroFlash")
	yellow.x, yellow.y = -GAME_W * 0.25, -GAME_H * 0.25
	yellow.scrollX, yellow.scrollY = 0, 0
	yellow.zIndex = 940
	yellow.alpha = 0
	self.yellow = yellow
	-- the black the song opens on (camCutscene), under the traffic light
	local black = Sprite.solid(play.hudLayer, Color3.new(0, 0, 0), GAME_W, GAME_H, "PyoroBlack")
	black.x, black.y = 0, 0
	black.scrollX, black.scrollY = 0, 0
	black.zIndex = 950
	black.alpha = 1
	self.black = black
	-- the background's other pictures, drawn over the first one
	local bg = findProp(stage, "BG")
	self.pyoroBgs = {}
	for i = 1, 4 do
		if Assets.hasData("Images", PYORO_BG .. i) then
			local s = Sprite.image(play.gameLayer, PYORO_BG .. i, Color3.new(0, 0, 0), nil, "BG " .. i)
			if bg then
				s.x, s.y = bg.x, bg.y
				s.scaleX, s.scaleY = bg.scaleX, bg.scaleY
				s.scrollX, s.scrollY = bg.scrollX, bg.scrollY
				s.zIndex = (bg.zIndex or 10) + 1
				s.originX, s.originY = bg.originX, bg.originY
			end
			s.visible = false
			self.pyoroBgs[i] = s
		end
	end
end

function Kapi:pyoroBg(num: number?)
	for i, s in self.pyoroBgs do
		s.visible = i == num
	end
	if self.yellow then
		self.clock:cancelTweensOf(self.yellow)
		self.yellow.alpha = 0
	end
end

function Kapi:addCityProp(num: number)
	local p = findProp(self.stage, "st" .. num)
	if p then
		p.visible = true
	end
	local y = self.yellow
	if y then
		self.clock:cancelTweensOf(y)
		y.alpha = 0.232
		self.clock:tweenProps(y, { alpha = 0 }, 0.6)
	end
end

function Kapi:resetPyoro()
	local play = self.play
	self:pyoroBg(nil)
	for i = 1, 5 do
		local p = findProp(self.stage, "st" .. i)
		if p then
			p.visible = false
		end
	end
	if self.black then
		self.clock:cancelTweensOf(self.black)
		self.black.alpha = 1
	end
	if self.hudTween then
		self.hudTween:cancel()
		self.hudTween = nil
	end
	play.hudAlpha = 0
	if not play.hud then
		return -- the HUD and strumlines aren't made yet when the script starts; this runs again at the countdown
	end
	play.hud.iconP2.visible = false
	play.opponentStrumline.hidden = true
	local line = play.playerStrumline
	self.strumX, self.strumY = self.strumX or line.x, self.strumY or line.y
	if not line.pinnedX then
		line.x, line.y = self.strumX, self.strumY
	end
end

local PYORO_CITY = { [512] = 1, [768] = 2, [1024] = 3, [1408] = 4, [1792] = 5 }
local PYORO_BGS = { [1292] = 1, [1294] = 2, [1296] = 3, [1298] = 4 }

function Kapi:pyoroStep(step: number)
	local play = self.play
	if step == 12 then
		-- the song's own strumline spot
		if not play.playerStrumline.pinnedX then
			play.playerStrumline.x = self.strumX - 30
			play.playerStrumline.y = self.strumY - 122
		end
	elseif step == 32 then
		if self.black then
			self.clock:tweenProps(self.black, { alpha = 0 }, 1.2)
		end
	elseif step == 128 then
		self.hudTween = self.clock:tween(5.2, play.hudAlpha or 0, 1, nil, function(v)
			play.hudAlpha = v
		end)
	elseif step == 1281 then
		local boy = self.stage:getCharacter("boy")
		if boy then
			boy.canPlayOtherAnims = true
			boy:playAnimation("lilDance", true, true)
		end
	end
	if PYORO_CITY[step] then
		self:addCityProp(PYORO_CITY[step])
	end
	if PYORO_BGS[step] then
		self:pyoroBg(PYORO_BGS[step])
	end
end

------------------------------------------------------------------------ hooks from Scripts

function Kapi:prefetch()
	Assets.prefetch("Atlases", TRAFFIC_PATH)
	Assets.prefetchSound(START_SOUND)
	if DEATH_SONGS[self.play.songId] then
		Assets.prefetch("Animate", DEATH_PATH)
		for _, sound in { "kapi_fnf_loss_sfx", "kapi_gameOver", "kapi_gameOverEnd" } do
			Assets.prefetchSound(sound)
		end
	end
	if self.isPyoro then
		for i = 1, 4 do
			Assets.prefetch("Images", PYORO_BG .. i)
		end
	end
end

-- the song starts (again): onCountdownStart / onSongRetry
function Kapi:reset()
	local play = self.play
	self.lastBeat, self.lastStep = nil, nil
	play.gameLayer.Visible = true
	if self.stageId == "dpz_kapiArcadeNew" then
		self:altBackground(false)
	end
	if self.isPyoro then
		self:resetPyoro()
	end
	local t = self.traffic
	if t then
		self.clock:cancelTweensOf(t)
		t:play("start", true)
		t.alpha = 1
		self:placeTraffic()
	end
	-- played on the first update, so it waits for the loading screen and the fade-in
	self.startSoundPending = true
	self.retried = true
end

function Kapi:beatHit(beat: number)
	local lights = self.lights
	if lights and lights.play then
		lights:play("idle" .. math.random(1, self.lightsCount), true)
	end
	if self.song == "dpz_scratch-post" then
		if beat == 144 then
			self:altBackground(true)
		elseif beat == 360 then
			self:altBackground(false)
		end
	elseif self.song == "dpz_nyaw" and self.variation ~= "harder" then
		local shutBeat = if self.variation == "pico" then 443 else 437
		if beat == shutBeat then
			self.play.gameLayer.Visible = false
		end
	end
end

function Kapi:onTime(beat: number, step: number)
	local last = self.lastStep
	if last == nil or step < last or step - last > 16 then
		last = step - 1
	end
	for s = last + 1, step do
		if self.isPyoro then
			self:pyoroStep(s)
		end
	end
	self.lastStep = step
	local lastBeat = self.lastBeat
	if lastBeat == nil or beat < lastBeat or beat - lastBeat > 4 then
		lastBeat = beat - 1
	end
	for b = lastBeat + 1, beat do
		if b >= 0 then
			self:beatHit(b)
		end
	end
	self.lastBeat = beat
end

function Kapi:playerNoteHit(_n: any) end
function Kapi:playerNoteMiss(_n: any) end
function Kapi:songEvent(_e: any) end

function Kapi:update(dt: number, _songPos: number)
	if self.startSoundPending then
		self.startSoundPending = false
		Audio.playOnce(START_SOUND, 0.8)
	end
	if self.traffic then
		self.traffic:update(dt)
	end
	-- the stage props that stay hidden (the script kills them)
	if self.pyoroBgs then
		for _, s in self.pyoroBgs do
			s:update(dt)
		end
	end
end

function Kapi:render(camera: any)
	if self.pyoroBgs then
		for _, s in self.pyoroBgs do
			s:render(camera)
		end
	end
end

function Kapi:renderHud(camera: any)
	for _, s in { self.yellow, self.black, self.traffic } do
		if s then
			s:render(camera)
		end
	end
end

function Kapi:setVisible(on: boolean)
	for _, s in { self.yellow, self.black, self.traffic } do
		if s and s.gui then
			s.gui.Visible = on and s.visible ~= false and s.alpha > 0
		end
	end
	if self.pyoroBgs then
		for _, s in self.pyoroBgs do
			s.gui.Visible = on and s.visible
		end
	end
end

------------------------------------------------------------------------ modules/DpzKapiKapiDeathModule.hxc

-- The game over on Meowgen and Scratch Post: the boy is hidden, and the arcade machine in the middle of
-- the screen plays its heart breaking, its loop and its last bit in step with the boy's death animations,
-- with the mod's own game over music and sounds.
function Kapi:deathStyle(): any?
	if not DEATH_SONGS[self.play.songId] or not Assets.hasData("Animate", DEATH_PATH) then
		return nil
	end
	local play = self.play
	local style = {
		lossSound = "kapi_fnf_loss_sfx",
		music = "kapi_gameOver",
		endSound = "kapi_gameOverEnd",
	}
	local cam = Camera.new()
	local sprite: any = nil
	local boy: any = nil
	function style.start(b: any)
		boy = b
		b.visible = false
		sprite = AnimateSprite.new(play.overlayLayer, DEATH_PATH)
		sprite:addByFrameLabel("firstDeath", "breakHeart", 48, false)
		sprite:addByFrameLabel("deathLoop", "machineLoop", 48, true)
		sprite:addByFrameLabel("deathConfirm", "machineFinal", 48, false)
		sprite:play("firstDeath", true)
		sprite:updateHitbox()
		sprite:screenCenter()
		sprite.zIndex = 6100
	end
	function style.loop()
		if sprite then
			sprite:play("deathLoop", false)
		end
	end
	function style.confirm()
		if sprite then
			sprite:play("deathConfirm", true)
		end
	end
	function style.update(dt: number)
		if sprite then
			sprite:update(dt)
			sprite:render(cam)
		end
	end
	function style.stop()
		if sprite then
			sprite:destroy()
			sprite = nil
		end
		if boy then
			boy.visible = true
		end
	end
	return style
end

function Kapi:destroy()
	for _, s in { self.yellow, self.black, self.traffic } do
		if s then
			s:destroy()
		end
	end
	if self.pyoroBgs then
		for _, s in self.pyoroBgs do
			s:destroy()
		end
	end
	self.play.gameLayer.Visible = true
end

return Kapi
