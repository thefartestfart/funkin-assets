--!strict
-- Vs Whitty (the expansion demo)'s song and stage scripts, rewritten by hand.
--
--   scripts/songs/ballistic.hxc       the Xplode bomb timer on the HUD: its fuse burns down from step 32,
--                                     Whitty panics at step 1312, the screen goes dark from step 1568 to
--                                     1823, and at the end the bomb goes off (white flash, smoke where the
--                                     boy and girl stood, the HUD gone)
--   scripts/songs/overhead*.hxc       the arrows show up two at a time on beats 12 to 15, the idles
--                                     restart on every beat in the loud parts, and Whitty's idle changes
--   scripts/songs/lo-fight*.hxc       in Story Mode the HUD fades out near the end
--   scripts/stages/whittyAlleyBallistic.hxc   the "funny effect" overlay sits on the HUD
--   scripts/stages/whittyAlley(Harder).hxc    the lamp flickers (and goes dark while the camera is on
--                                     the player), the city windows blink every 4 beats, and a car
--                                     sometimes speeds past
--   scripts/characters/whitty.hxc     Whitty grunts when he misses, and punches at "haymaker" notes
--
-- Left out for now: cutscenes and dialogue, the colour shaders, the Pico mix of Overhead's rage
-- meter, fourth-wall bit, gunfight scene and moving arrows are in OverheadPico.luau, apart from its
-- story mode cutscenes.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local AnimateSprite = require(Funkin.Engine.AnimateSprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Clock = require(Funkin.Engine.Clock)
local Conductor = require(Funkin.Engine.Conductor)
local Names = require(Funkin.Engine.Names)
local ScreenFx = require(Funkin.Engine.ScreenFx)
local OverheadPico = require(script.Parent.OverheadPico)
local Preferences = require(Funkin.Engine.Preferences)

local Ease = Clock.Ease :: any

local GAME_W, GAME_H = 1280, 720

local BOMB_PATH = "shared/whitty/xplodeTimer/bombGraphic"
local FUSE_PATH = "shared/whitty/xplodeTimer/fuse"
local FUSE_BURN_PATH = "shared/whitty/xplodeTimer/fuseBurn"
local BOY_SMOKE_PATH = "shared/characters/boyBallisticSmoke"
local GIRL_SMOKE_PATH = "shared/characters/girlBallisticSmoke"
local FUSE_W, FUSE_H = 19, 411

-- the darkness is a MULTIPLY box of 0x231137 at up to 0.9; drawn here as a plain dark box that
-- darkens about as much (Roblox has no multiply)
local DARK_COLOR = Color3.fromRGB(10, 5, 16)
local DARK_STRENGTH = 0.85

local Whitty = {}
Whitty.__index = Whitty

local function findProp(stage: any, name: string): any?
	for _, p in stage.props do
		if p.propName == name then
			return p
		end
	end
	return nil
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Is this one of Vs Whitty's songs or stages? (attach only builds what the song needs)
function Whitty.wants(play: any): boolean
	local stageId = Names.clean(play.stage.id or "")
	if string.sub(stageId, 1, #"whittyAlley") == "whittyAlley" then
		return true
	end
	local song = play.songId
	return song == "ballistic" or song == "overhead" or song == "lo-fight"
end

function Whitty.new(play: any): any
	local self = setmetatable({}, Whitty) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	local stageId = Names.clean(play.stage.id or "")
	local variation = Names.clean(play.variation or "default")
	self.song = play.songId
	self.variation = variation
	self.isStoryMode = play.isStoryMode == true
	self.isAlleyHarder = stageId == "whittyAlleyHarder" or stageId == "whittyAlleyBallisticHarder"
	self.isBallistic = play.songId == "ballistic" and variation == "default"
	self.lastBeat = nil :: number?
	self.lastStep = nil :: number?
	self.hudTween = nil :: any

	-- the "funny effect" overlay: a stage prop that the stage script puts on the HUD, full screen
	local funny = findProp(play.stage, "thefunnyeffect")
	if funny then
		local i = table.find(play.stage.props, funny)
		if i then
			table.remove(play.stage.props, i)
		end
		funny.gui.Parent = play.hudLayer
		funny:setGraphicSize(GAME_W, GAME_H)
		funny:updateHitbox()
		funny.x, funny.y = 0, 0
		funny.scrollX, funny.scrollY = 0, 0
		-- MULTIPLY in the original; drawn see-through here so the notes stay readable
		funny.blendAlpha = 0.35
		self.funny = funny
	end

	-- whittyAlleyErect.hxc's character shaders (on by default in the mod's options), as tints worked
	-- out from AdjustColorShader over each character's own pictures:
	-- boy brightness -12 hue -15 contrast -12 saturation -25, girl -9 -15 -9 -22, dad -6 -10 -6 -20
	if self.isAlleyHarder then
		local tints = {
			boy = Color3.fromRGB(205, 223, 221),
			girl = Color3.fromRGB(215, 230, 238),
			dad = Color3.fromRGB(227, 237, 236),
		}
		for slot, tint in tints do
			local c = play.stage:getCharacter(slot)
			if c then
				c.shaderTint = tint
			end
		end
	end

	-- the alley's lights, city windows and car
	if self.isAlleyHarder then
		self.lampLight = findProp(play.stage, "lampLight")
		self.floorLight = findProp(play.stage, "floorLight")
		self.fastCar = findProp(play.stage, "fastCar")
		self.windows = {}
		for i = 1, 3 do
			local w = findProp(play.stage, "city" .. i .. "windows")
			if w then
				table.insert(self.windows, w)
			end
		end
		self.shouldFlicker = true
	end

	if self.isBallistic then
		self:makeBomb()
	end
	-- overhead-pico.hxc: the rage meter, the fourth wall, the gunfight and the moving arrows
	if play.songId == "overhead" and variation == "pico" then
		self.pico = OverheadPico.new(play, self.funny)
	end

	-- Whitty's miss grunts
	local dad = play.stage:getCharacter("dad")
	self.dadIsWhitty = dad ~= nil and dad.charId == "whitty"
	self.lastDadAnim = ""
	return self
end

------------------------------------------------------------------------ ballistic.hxc

function Whitty:makeBomb()
	local play = self.play
	local hud = play.hudLayer
	-- screenDarkness: over the stage, under the characters' smoke
	local dark = Sprite.solid(play.gameLayer, DARK_COLOR, 3500, 1400, "WhittyDarkness")
	dark.x, dark.y = -870, -130
	dark.zIndex = 67
	dark.alpha = 0
	self.darkness = dark
	self.darkAmount = 0 -- the original's alpha (0 to 0.9)

	-- the smoke left where the boy and the girl stood
	local boy = play.stage:getCharacter("boy")
	local girl = play.stage:getCharacter("girl")
	if Assets.hasData("Animate", BOY_SMOKE_PATH) and boy then
		local s = AnimateSprite.new(play.gameLayer, BOY_SMOKE_PATH)
		s:addByTimeline("wholeTimeline", nil, false)
		s.x, s.y = boy.x + 22, boy.y - 463
		s.zIndex = (boy.zIndex or 70) + 1
		s.visible = false
		self.boySmoke = s
	end
	if Assets.hasData("Animate", GIRL_SMOKE_PATH) and girl then
		local s = AnimateSprite.new(play.gameLayer, GIRL_SMOKE_PATH)
		s:addByTimeline("wholeTimeline", nil, false)
		s.x, s.y = girl.x + 95, girl.y - 456
		s.zIndex = (girl.zIndex or 50) + 1
		s.visible = false
		self.girlSmoke = s
	end

	-- the bomb, bottom right of the HUD
	if Assets.hasData("Animate", BOMB_PATH) then
		local b = AnimateSprite.new(hud, BOMB_PATH)
		for _, l in { "bombIdle", "bombIntro", "bombPanic1", "bombPanic2", "bombExplode" } do
			b:addByFrameLabel(l, l, 24, false)
		end
		b:play("bombIdle", true)
		b.x = GAME_W - 200
		b.y = GAME_H - (b.frameHeight or 0) + 25
		b.zIndex = 900
		b.alpha = 0
		b.scrollX, b.scrollY = 0, 0
		self.bomb = b
	end
	local bx = if self.bomb then self.bomb.x else GAME_W - 200
	local by = if self.bomb then self.bomb.y else GAME_H - 300
	self.fuseX, self.fuseY = bx + 114, by - 333

	-- the fuse: a 19x411 bar that empties from the top down
	local img = Assets.getImage(FUSE_PATH)
	if img and img.tiles and img.tiles[1] then
		local clip = Instance.new("Frame")
		clip.Name = "WhittyFuse"
		clip.BackgroundTransparency = 1
		clip.BorderSizePixel = 0
		clip.ClipsDescendants = true
		clip.AnchorPoint = Vector2.new(0, 0)
		clip.ZIndex = 898
		clip.Visible = false
		clip.Parent = hud
		local pic = Instance.new("ImageLabel")
		pic.Name = "Fuse"
		pic.BackgroundTransparency = 1
		pic.BorderSizePixel = 0
		pic.Image = Assets.imageId(img.tiles[1].key) :: string
		pic.AnchorPoint = Vector2.new(0, 1)
		pic.Position = UDim2.fromScale(0, 1)
		pic.ZIndex = 898
		pic.Parent = clip
		self.fuseClip, self.fusePic = clip, pic
	end
	if Assets.hasData("Atlases", FUSE_BURN_PATH) then
		local f = Sprite.atlas(hud, FUSE_BURN_PATH, "fuseBurn")
		f:addByPrefix("fuseBurn", "fuseBurn", 24, true)
		f:play("fuseBurn", true)
		f.zIndex = 899
		f.alpha = 0
		f.scrollX, f.scrollY = 0, 0
		self.fuseBurn = f
	end

	local conductor = Conductor.instance
	self.bombStart = conductor:getStepTimeInMs(32)
	self.bombEnd = conductor:getStepTimeInMs(2078)
end

function Whitty:resetBomb()
	if self.fuseBurn then
		self.clock:cancelTweensOf(self.fuseBurn)
		self.fuseBurn.alpha = 0
		self.fuseBurn.scaleX, self.fuseBurn.scaleY = 1, 1
	end
	if self.bomb then
		self.bomb.alpha = 0
		self.bomb:play("bombIdle", true)
	end
	if self.darknessTween then
		self.darknessTween:cancel()
		self.darknessTween = nil
	end
	if self.funny then
		self.clock:cancelTweensOf(self.funny)
		self.funny.alpha = 1
	end
	self.darkAmount = 0
	self.fuseValue = 0
	self.fuseLerp = 0
	self.panicMode = false
	self.bombBopDir = 1
	self.bombExploded = false
	local boy = self.stage:getCharacter("boy")
	local girl = self.stage:getCharacter("girl")
	if boy then
		boy.visible = true
	end
	if girl then
		girl.visible = true
		girl.idleSuffix = ""
	end
	if self.boySmoke then
		self.boySmoke.visible = false
	end
	if self.girlSmoke then
		self.girlSmoke.visible = false
	end
end

function Whitty:tweenDarkness(to: number, seconds: number)
	if self.darknessTween then
		self.darknessTween:cancel()
	end
	self.darknessTween = self.clock:tween(seconds, self.darkAmount, to, Ease.expoOut, function(v)
		self.darkAmount = v
	end)
end

function Whitty:ballisticStep(step: number)
	local stage = self.stage
	local dad = stage:getCharacter("dad")
	local girl = stage:getCharacter("girl")
	if step == 32 then
		if self.bomb then
			self.bomb.alpha = 1
			self.bomb:play("bombIntro", true)
		end
		local f = self.fuseBurn
		if f then
			f.alpha = 1
			f.scaleX, f.scaleY = 0.1, 0.1
			self.clock:tweenProps(f, { scaleX = 1, scaleY = 1 }, 1, Ease.elasticOut)
		end
	elseif step == 1312 then
		self.panicMode = true
		if dad then
			dad.idleSuffix = "-alt"
		end
		if girl then
			girl.idleSuffix = "-wind"
		end
	elseif step == 1440 then
		if girl then
			girl.idleSuffix = ""
			girl.canPlayOtherAnims = true
			girl:playAnimation("windTransition", true)
		end
	elseif step == 1568 then
		if self.funny then
			self.clock:cancelTweensOf(self.funny)
			self.clock:tweenProps(self.funny, { alpha = 0 }, 2, Ease.expoOut)
		end
		self:tweenDarkness(0.9, 4)
	elseif step == 1823 then
		if self.funny then
			self.clock:cancelTweensOf(self.funny)
			self.clock:tweenProps(self.funny, { alpha = 1 }, 2, Ease.expoOut)
		end
		self:tweenDarkness(0, 2)
	elseif step == 2016 then
		Audio.playOnce("whitty_bombTicks", 1)
	end
end

function Whitty:ballisticBeat(_beat: number)
	local b = self.bomb
	if not b or self.bombExploded then
		return
	end
	if self.panicMode then
		self.bombBopDir += 1
		if self.bombBopDir == 3 then
			self.bombBopDir = 1
		end
		b:play("bombPanic" .. self.bombBopDir, true)
	else
		b:play("bombIdle", b:getCurrentAnimation() == "bombIdle")
	end
end

function Whitty:explode()
	self.bombExploded = true
	local play = self.play
	if self.bomb then
		self.bomb:play("bombExplode", true)
	end
	self.fuseValue = 0
	if self.fuseBurn then
		self.fuseBurn.alpha = 0
	end
	if self.funny then
		self.clock:cancelTweensOf(self.funny)
		self.funny.alpha = 0
	end
	Audio.playOnce("whitty_whittyBlowsUp", 1)
	if not self.flash then
		-- FlxG.camera.flash: over the stage, under the HUD
		self.flash = ScreenFx.new(play.gameLayer, 100000)
	end
	self.flash:flash(Color3.new(1, 1, 1), 3, nil, true)
	local boy = self.stage:getCharacter("boy")
	local girl = self.stage:getCharacter("girl")
	if boy then
		boy.visible = false
	end
	if girl then
		girl.visible = false
	end
	if self.boySmoke then
		self.boySmoke.visible = true
		self.boySmoke:play("wholeTimeline", true)
	end
	if self.girlSmoke then
		self.girlSmoke.visible = true
		self.girlSmoke:play("wholeTimeline", true)
	end
	play.hudAlpha = 0
end

function Whitty:updateBomb(dt: number, songPos: number)
	-- (read every frame: the song's tempo map is only set up when the countdown starts)
	local conductor = Conductor.instance
	self.bombStart = conductor:getStepTimeInMs(32)
	self.bombEnd = conductor:getStepTimeInMs(2078)
	if not self.bombExploded and songPos >= self.bombEnd then
		self:explode()
	end
	if songPos >= self.bombStart and songPos < self.bombEnd then
		-- (the original divides by the end time, not the length, so the fuse never quite empties)
		local timer = (1 - (songPos - self.bombStart) / self.bombEnd) * 100
		self.fuseLerp = lerp(self.fuseLerp, timer, math.min(0.15 * dt * 60, 1))
		self.fuseValue = self.fuseLerp
	end
	for _, s in { self.bomb, self.fuseBurn, self.boySmoke, self.girlSmoke } do
		if s then
			s:update(dt)
		end
	end
	if self.flash then
		self.flash:update(dt)
	end
end

------------------------------------------------------------------------ overhead*.hxc and lo-fight*.hxc

function Whitty:setStrumVisible(line: any, from: number, to: number, on: boolean)
	if not line then
		return -- reset() also runs before the strumlines exist
	end
	for i = from, to do
		local s = line.strums[i + 1]
		if s then
			s.visible = on
		end
	end
end

function Whitty:overheadBeat(beat: number)
	local play = self.play
	local stage = self.stage
	local dad = stage:getCharacter("dad")
	local boy = stage:getCharacter("boy")
	local harder = self.variation == "harder"
	local loud = if harder
		then (beat > 239 and beat < 304) or (beat > 463 and beat < 592)
		else (beat > 176 and beat < 240) or (beat > 304 and beat < 368)
	if loud then
		for _, c in { dad, boy } do
			if c and c.getCurrentAnimation then
				local idle = "idle" .. (c.idleSuffix or "")
				if c:getCurrentAnimation() == idle then
					c:playAnimation(idle, true)
				end
			end
		end
	end
	if beat == 12 then
		self:setStrumVisible(play.opponentStrumline, 0, 1, true)
	elseif beat == 13 then
		self:setStrumVisible(play.opponentStrumline, 2, 3, true)
	elseif beat == 14 then
		self:setStrumVisible(play.playerStrumline, 0, 1, true)
	elseif beat == 15 then
		self:setStrumVisible(play.playerStrumline, 2, 3, true)
	end
	if harder and dad then
		if beat == 212 or beat == 436 then
			dad.idleSuffix = "-alt"
		elseif beat == 237 or beat == 460 then
			dad.idleSuffix = ""
		elseif beat == 548 then
			dad.idleSuffix = "-embarrassed"
		end
	end
end

-- overhead-pico.hxc's idle changes (the rest of that script is in OverheadPico.luau)
local PICO_DAD_IDLES: { [number]: string } = {
	[342] = "-alt",
	[398] = "-alt",
	[543] = "-alt",
	[598] = "-alt",
	[369] = "",
	[433] = "",
	[569] = "",
	[639] = "",
	[819] = "-concordiaed",
	[1311] = "-concordiaed",
	[966] = "-gunfight",
	[1088] = "-cool",
}
local PICO_BOY_IDLES: { [number]: string } = {
	[335] = "-alt",
	[473] = "-alt",
	[597] = "-alt",
	[1360] = "-alt",
	[408] = "",
	[529] = "",
	[657] = "",
	[1520] = "",
}

function Whitty:overheadStep(step: number)
	if self.variation ~= "pico" then
		return
	end
	local dad = self.stage:getCharacter("dad")
	local boy = self.stage:getCharacter("boy")
	if self.pico then
		self.pico:stepHit(step)
	end
	if dad and PICO_DAD_IDLES[step] then
		dad.idleSuffix = PICO_DAD_IDLES[step]
	end
	if boy and PICO_BOY_IDLES[step] then
		boy.idleSuffix = PICO_BOY_IDLES[step]
	end
end

function Whitty:loFightStep(step: number)
	if not self.isStoryMode then
		return
	end
	if (self.variation == "default" and step == 880) or (self.variation == "pico" and step == 957) then
		local seconds = if self.variation == "pico" then 0.2 else 2
		self.hudTween = self.clock:tween(seconds, self.play.hudAlpha or 1, 0, nil, function(v)
			self.play.hudAlpha = v
		end)
	end
end

------------------------------------------------------------------------ the alley stage (whittyAlleyHarder.hxc)

function Whitty:resetCar()
	local car = self.fastCar
	if not car then
		return
	end
	car.x = -12600
	car.y = math.random(800, 910)
	self.carVelocity = 0
	self.carCanDrive = true
	self.carTimer = nil
end

function Whitty:driveCar(dt: number)
	local car = self.fastCar
	if not car then
		return
	end
	local elapsed = math.max(dt, 1 / 240)
	if math.random() < 0.5 then
		car.flipX = true
		Audio.playOnce("whitty_carPass" .. math.random(2, 3), 0.2)
		self.carVelocity = (-math.random(170, 220) / elapsed) * 3
		car.x = 12600
	else
		car.flipX = false
		Audio.playOnce("whitty_carPass" .. math.random(0, 1), 0.2)
		self.carVelocity = (math.random(170, 220) / elapsed) * 3
	end
	self.carCanDrive = false
	self.carTimer = 0
end

function Whitty:alleyBeat(beat: number)
	if beat % 4 == 0 then
		for _, w in self.windows do
			self.clock:cancelTweensOf(w)
			w.alpha = 0.5
			self.clock:tweenProps(w, { alpha = 0 }, 0.75)
		end
	end
	if math.random() < 0.1 and self.carCanDrive then
		self.wantsCar = true
	end
end

-- FocusCamera: the lamp goes dark while the camera looks at the player
function Whitty:songEvent(e: any)
	if not self.isAlleyHarder or e.kind ~= "FocusCamera" then
		return
	end
	local v = e.value
	local char = if type(v) == "number" then v elseif type(v) == "table" then tonumber(v.char) or 0 else 0
	local lamp, floor = self.lampLight, self.floorLight
	if not lamp or not floor then
		return
	end
	self.clock:cancelTweensOf(lamp)
	self.clock:cancelTweensOf(floor)
	if char ~= 1 then
		self.shouldFlicker = false
		self.clock:tweenProps(lamp, { alpha = 0 }, 0.4, Ease.elasticInOut)
		self.clock:tweenProps(floor, { alpha = 0 }, 0.4, Ease.elasticInOut)
	else
		self.clock:tweenProps(floor, { alpha = 1 }, 0.4, Ease.elasticInOut)
		self.clock:tweenProps(lamp, { alpha = 1 }, 0.4, Ease.elasticInOut, function()
			self.shouldFlicker = true
		end)
	end
end

function Whitty:updateAlley(dt: number)
	if self.shouldFlicker and self.lampLight and self.floorLight then
		local target = 0.2 + math.random() * 0.8
		local t = math.min(dt * 5, 1)
		self.lampLight.alpha = lerp(self.lampLight.alpha, target, t)
		self.floorLight.alpha = lerp(self.floorLight.alpha, target, t)
	end
	if self.wantsCar then
		self.wantsCar = false
		self:driveCar(dt)
	end
	local car = self.fastCar
	if car and self.carTimer then
		car.x += (self.carVelocity or 0) * dt
		self.carTimer += dt
		if self.carTimer >= 2 then
			self:resetCar()
		end
	end
end

------------------------------------------------------------------------ hooks from Scripts

function Whitty:prefetch()
	if self.isBallistic then
		for _, p in { BOMB_PATH, BOY_SMOKE_PATH, GIRL_SMOKE_PATH } do
			Assets.prefetch("Animate", p)
		end
		Assets.prefetch("Atlases", FUSE_BURN_PATH)
		Assets.prefetch("Images", FUSE_PATH)
		for _, k in { "whitty_bombTicks", "whitty_whittyBlowsUp" } do
			Assets.prefetchSound(k)
		end
	end
	if self.isAlleyHarder then
		for i = 0, 3 do
			Assets.prefetchSound("whitty_carPass" .. i)
		end
	end
	if self.pico then
		OverheadPico.prefetch()
	end
	if self.dadIsWhitty then
		for i = 1, 3 do
			Assets.prefetchSound("whitty_Badnoise" .. i)
		end
	end
end

-- the song starts (again): onCountdownStart / onSongRetry
function Whitty:reset()
	-- a retry starts with the usual game over again (GameOverSubState.reset)
	if self.play.deathOverride and self.play.deathOverride.haymaker then
		self.play.deathOverride = nil
	end
	local play = self.play
	self.lastBeat, self.lastStep = nil, nil
	if self.hudTween then
		self.hudTween:cancel()
		self.hudTween = nil
	end
	play.hudAlpha = 1
	if self.song == "overhead" then
		self:setStrumVisible(play.playerStrumline, 0, 3, false)
		self:setStrumVisible(play.opponentStrumline, 0, 3, false)
	end
	if self.isBallistic then
		self:resetBomb()
	end
	if self.isAlleyHarder then
		self:resetCar()
		self.shouldFlicker = true
		for _, w in self.windows do
			self.clock:cancelTweensOf(w)
		end
	end
	for _, slot in { "boy", "girl", "dad" } do
		local c = self.stage:getCharacter(slot)
		if c then
			c.idleSuffix = ""
		end
	end
	-- whittyAlleyErect.hxc and overhead-pico.hxc: where the rating and combo pop-ups go
	if play.hud then
		if self.pico then
			play.hud.popupOffsetX, play.hud.popupOffsetY = -430, 0
		elseif self.isAlleyHarder then
			play.hud.popupOffsetX, play.hud.popupOffsetY = 0, if Preferences.downscroll then 300 else -140
		end
	end
	if self.pico then
		self.pico:reset()
	end
end

function Whitty:beatHit(beat: number)
	if self.isBallistic then
		self:ballisticBeat(beat)
	end
	if self.song == "overhead" then
		self:overheadBeat(beat)
		if self.pico then
			self.pico:beatHit(beat)
		end
	end
	if self.isAlleyHarder then
		self:alleyBeat(beat)
	end
end

function Whitty:stepHit(step: number)
	if self.isBallistic then
		self:ballisticStep(step)
	elseif self.song == "overhead" then
		self:overheadStep(step)
	elseif self.song == "lo-fight" then
		self:loFightStep(step)
	end
end

-- every beat and step in between gets its turn, as in Hijinx.luau
function Whitty:onTime(beat: number, step: number)
	local last = self.lastStep
	if last == nil or step < last or step - last > 16 then
		last = step - 1
	end
	for s = last + 1, step do
		self:stepHit(s)
	end
	self.lastStep = step
	local lastBeat = self.lastBeat
	if lastBeat == nil or beat < lastBeat or beat - lastBeat > 4 then
		lastBeat = beat - 1
	end
	for b = lastBeat + 1, beat do
		self:beatHit(b)
	end
	self.lastBeat = beat
end

-- whitty.hxc: when the player hits a "haymaker" note, Whitty throws a punch
function Whitty:playerNoteHit(n: any)
	local kind = n.noteData and n.noteData.kind
	if kind == "haymaker" and self.dadIsWhitty then
		local dad = self.stage:getCharacter("dad")
		if dad then
			dad.holdTimer = 0
			dad.canPlayOtherAnims = true
			dad:playAnimation("punch", true, true)
		end
	end
end

-- pico-whitty.hxc: missing a "haymaker" note as Pico is the end of the song
function Whitty:playerNoteMiss(n: any)
	local kind = n.noteData and n.noteData.kind
	local boy = self.stage:getCharacter("boy")
	if kind == "haymaker" and boy and boy.charId == "pico-whitty" then
		self.play.health = 0
		-- its own game over: the haymaker death, its blue-balled sound, Pico's music
		self.play.deathOverride = {
			musicSuffix = "-pico",
			blueBallSuffix = "-pico-haymaker",
			animationSuffix = "-haymaker",
			haymaker = true,
		}
	end
end

function Whitty:update(dt: number, songPos: number)
	if self.isBallistic then
		self:updateBomb(dt, songPos)
	end
	if self.isAlleyHarder then
		self:updateAlley(dt)
	end
	if self.funny then
		self.funny:update(dt)
	end
	if self.pico then
		self.pico:update(dt)
	end
	-- whitty.hxc: a miss animation comes with one of his grunts
	if self.dadIsWhitty then
		local dad = self.stage:getCharacter("dad")
		local cur = if dad then dad:getCurrentAnimation() else ""
		if cur ~= self.lastDadAnim and string.sub(cur, -4) == "miss" then
			Audio.playOnce("whitty_Badnoise" .. math.random(1, 3), 1)
		end
		self.lastDadAnim = cur
	end
	if self.darkness then
		self.darkness.alpha = self.darkAmount / 0.9 * DARK_STRENGTH
	end
end

-- drawn with the stage (camGame)
function Whitty:render(camera: any)
	for _, s in { self.darkness, self.boySmoke, self.girlSmoke } do
		if s then
			s:render(camera)
		end
	end
	if self.pico then
		self.pico:render(camera)
	end
end

-- drawn with the HUD (camHUD), see-through as the HUD fades
function Whitty:renderHud(camera: any)
	if self.pico then
		self.pico:renderTop(camera)
	end
	local hudAlpha = self.play.hudAlpha or 1
	local funny = self.funny
	if funny then
		local a = funny.alpha
		funny.alpha = a * (funny.blendAlpha or 1)
		funny:render(camera)
		funny.alpha = a
	end
	for _, s in { self.bomb, self.fuseBurn } do
		if not s then
			continue
		end
		local a = s.alpha
		s.alpha = a * hudAlpha
		s:render(camera)
		s.alpha = a
	end
	local clip, pic = self.fuseClip, self.fusePic
	if clip and pic then
		local v = math.clamp(self.fuseValue or 0, 0, 100) / 100
		local shown = v > 0.001 and hudAlpha > 0 and self.bomb ~= nil and self.bomb.alpha > 0
		clip.Visible = shown
		if shown then
			local h = FUSE_H * v
			Sprite.place(clip, camera, self.fuseX, self.fuseY + FUSE_H - h, FUSE_W, h)
			pic.Size = UDim2.fromScale(1, 1 / v)
			pic.ImageTransparency = 1 - hudAlpha
		end
		-- the burning tip sits on top of what's left of the fuse
		local f = self.fuseBurn
		if f then
			f.x = self.fuseX - 49
			f.y = self.fuseY + FUSE_H * (1 - v) - (f.frameHeight or 0) * f.scaleY / 2
		end
	end
end

function Whitty:setVisible(on: boolean)
	for _, s in { self.darkness, self.boySmoke, self.girlSmoke, self.bomb, self.fuseBurn, self.funny } do
		if s and s.gui then
			s.gui.Visible = on and s.visible ~= false
		end
	end
	if self.fuseClip then
		self.fuseClip.Visible = false
	end
	if self.flash then
		self.flash.sheet.Visible = on and self.flash.flashAlpha > 0
	end
	if self.pico then
		self.pico:setVisible(on)
	end
end

function Whitty:destroy()
	for _, s in { self.darkness, self.boySmoke, self.girlSmoke, self.bomb, self.fuseBurn } do
		if s then
			s:destroy()
		end
	end
	if self.fuseClip then
		self.fuseClip:Destroy()
	end
	if self.funny then
		self.funny:destroy()
	end
	if self.flash then
		self.flash.sheet:Destroy()
	end
	if self.pico then
		self.pico:destroy()
	end
end

return Whitty
