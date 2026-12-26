--!strict
-- Vs Whitty, Overhead (Pico mix): the parts of scripts/songs/overhead-pico.hxc that play during the song,
-- rewritten by hand. Whitty.luau makes one for that song and passes its beats, steps and frames on.
--
--   the rage meter       a bar on the left with a beating pair of hearts; it slides in and out and
--                        fills up as Whitty gets angrier (steps 332 to 1512)
--   the fourth wall      at step 814 Pico turns to the screen ("nah, my turn") over a darkened game
--   the gunfight         steps 962 to 1088: the alley turns into a diagonal stage where Pico wrestles
--                        Whitty for the gun, fires, and calms down
--   the moving arrows    the modchart: the player's arrows jump to the middle and squash and stretch,
--                        the opponent's shrink, then everything goes back (steps 330 to 640)
--   the "funny effect"   the overlay that pulses on beats 240 to 255, and comes back at the end
--
-- Left out: the story mode cutscenes before and after the song, and the colour shader on Pico.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local AnimateSprite = require(Funkin.Engine.AnimateSprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Camera = require(Funkin.Engine.Camera)
local Clock = require(Funkin.Engine.Clock)
local Conductor = require(Funkin.Engine.Conductor)
local Strumline = require(script.Parent.Strumline)

local Ease = Clock.Ease :: any

local GAME_W, GAME_H = 1280, 720
local HEARTS_PATH = "shared/whitty/harder/rageMeter/rageHearts"
local METER_PATH = "shared/whitty/harder/rageMeter/rageMeter"
local RED_PATH = "shared/whitty/harder/rageMeter/redStuff"
local FOURTH_WALL_PATH = "shared/characters/pico-whitty/PicoFourthWall"
local GUNFIGHT_PATH = "shared/characters/pico-whitty/PicoGunfight"
local DIAGONAL_PATH = "shared/whitty/harder/diagonalStage"
local FUNNY_PATH = "shared/whitty/thefunnyeffect"
local METER_SCALE = 0.85
local SOUNDS = { "whitty_whittyTweak", "whitty_picoGunFire", "whitty_whittyStabbed" }

-- FlxEase.elasticOut
local function elasticOut(t: number): number
	local period, amp = 0.4, 1
	return amp * 2 ^ (-10 * t) * math.sin((t - period / 4) * (2 * math.pi) / period) + 1
end

local OverheadPico = {}
OverheadPico.__index = OverheadPico

function OverheadPico.prefetch()
	Assets.prefetch("Animate", HEARTS_PATH)
	Assets.prefetch("Animate", FOURTH_WALL_PATH)
	Assets.prefetch("Animate", GUNFIGHT_PATH)
	Assets.prefetch("Images", METER_PATH)
	Assets.prefetch("Images", RED_PATH)
	Assets.prefetch("Images", DIAGONAL_PATH)
	Assets.prefetch("Atlases", FUNNY_PATH)
	for _, s in SOUNDS do
		Assets.prefetchSound(s)
	end
end

function OverheadPico.new(play: any, funny: any?): any
	local self = setmetatable({}, OverheadPico) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.handles = {}
	self.screenCam = Camera.new()
	local over = play.overlayLayer

	-- the black that darkens the game during the fourth-wall bit (camCutscene)
	local darken = Instance.new("Frame")
	darken.Name = "OverheadDarken"
	darken.BackgroundColor3 = Color3.new(0, 0, 0)
	darken.BorderSizePixel = 0
	darken.Size = UDim2.fromScale(1, 1)
	darken.ZIndex = 2
	darken.Parent = over
	self.darken = darken
	self.darkenAlpha = 0

	-- the white flash of the gunshot (camGame.flash(0x30FFFFFF, 1)): only over the game, not the HUD
	local flash = Instance.new("Frame")
	flash.Name = "OverheadGunFlash"
	flash.BackgroundColor3 = Color3.new(1, 1, 1)
	flash.BorderSizePixel = 0
	flash.Size = UDim2.fromScale(1, 1)
	flash.ZIndex = 1999990
	flash.Parent = play.gameLayer
	self.flash = flash
	self.flashAlpha = 0

	if Assets.hasData("Animate", FOURTH_WALL_PATH) then
		local fw = AnimateSprite.new(over, FOURTH_WALL_PATH)
		fw:addByFrameLabel("nahMyTurn", "nahMyTurn", 24, false)
		fw:screenCenter()
		fw.scaleX, fw.scaleY = 0.7, 0.7
		fw.alpha = 0
		fw.zIndex = 3
		fw.onFinish = function(name: string)
			if name == "nahMyTurn" then
				self:fourthWallDone()
			end
		end
		-- picoShader: the same colour shader as the boy (a tint here, as in Whitty.luau)
		fw.color = Color3.fromRGB(205, 223, 221)
		self.fourthWall = fw
	end

	if Assets.hasData("Images", DIAGONAL_PATH) then
		local d = Sprite.image(play.gameLayer, DIAGONAL_PATH, Color3.new(0.2, 0.2, 0.2))
		d.x, d.y = 110, -20
		d.zIndex = 48
		d.visible = false
		self.diagonal = d
	end
	if Assets.hasData("Animate", GUNFIGHT_PATH) then
		local g = AnimateSprite.new(play.gameLayer, GUNFIGHT_PATH)
		g:addByFrameLabel("picoGunfightWrestle", "picoGunfightWrestle", 24, false)
		g:addByFrameLabel("picoGunfightIdle", "picoGunfightIdle", 24, true)
		g:addByFrameLabel("picoGunfightRecoil", "picoGunfightRecoil", 24, false)
		g:addByFrameLabel("picoGunfightCalm", "picoGunfightCalm", 24, false)
		g.x, g.y = 550, 230
		g.zIndex = 80
		g.visible = false
		g.onFinish = function(name: string)
			if name == "picoGunfightRecoil" then
				g:play("picoGunfightIdle", true)
			end
		end
		g.color = Color3.fromRGB(205, 223, 221)
		self.gunfight = g
	end

	-- the overlay: the stage's own one when it has it, otherwise a new one on the HUD
	if not funny and Assets.hasData("Atlases", FUNNY_PATH) then
		local f = Sprite.atlas(play.hudLayer, FUNNY_PATH, "thefunnyeffect")
		f:addByPrefix("RoaringKnightAhOverlay", "RoaringKnightAhOverlay", 12, true)
		f:play("RoaringKnightAhOverlay", true)
		f:setGraphicSize(GAME_W, GAME_H)
		f:updateHitbox()
		f.x, f.y = 0, 0
		f.scrollX, f.scrollY = 0, 0
		f.zIndex = 200
		-- MULTIPLY in the original; drawn see-through here, as Whitty.luau does
		f.blendAlpha = 0.35
		self.ownFunny = f
		funny = f
	end
	self.funny = funny

	self:makeRageMeter()
	self:reset()
	return self
end

------------------------------------------------------------------------ setupRageMeter

function OverheadPico:makeRageMeter()
	local over = self.play.overlayLayer
	local group = { x = 0 }
	self.rage = group
	if Assets.hasData("Images", METER_PATH) then
		local m = Sprite.image(over, METER_PATH, Color3.new(0.3, 0.3, 0.3))
		m.scaleX, m.scaleY = METER_SCALE, METER_SCALE
		m:updateHitbox()
		m.x = 0
		m.y = (GAME_H - m.height) / 2 + 60
		m.zIndex = 4
		m.scrollX, m.scrollY = 0, 0
		group.meter = m
	end
	local img = Assets.getImage(RED_PATH)
	if img and img.tiles and img.tiles[1] and group.meter then
		-- the red fill, cut from the top by its clip rect: a frame that clips a full-size picture
		local clip = Instance.new("Frame")
		clip.Name = "RageFill"
		clip.BackgroundTransparency = 1
		clip.BorderSizePixel = 0
		clip.ClipsDescendants = true
		clip.ZIndex = 5
		clip.Parent = over
		local pic = Instance.new("ImageLabel")
		pic.Name = "Red"
		pic.BackgroundTransparency = 1
		pic.BorderSizePixel = 0
		pic.Image = Assets.imageId(img.tiles[1].key) :: string
		pic.ImageTransparency = 0
		pic.AnchorPoint = Vector2.new(0, 1)
		pic.Position = UDim2.fromScale(0, 1)
		pic.ZIndex = 5
		pic.Parent = clip
		group.clip, group.pic = clip, pic
		group.redW, group.redH = img.width * METER_SCALE, img.height * METER_SCALE
		group.redY = group.meter.y
	end
	if Assets.hasData("Animate", HEARTS_PATH) then
		local h = AnimateSprite.new(over, HEARTS_PATH)
		for _, l in { "normalBeat", "angryBeat", "evilLoop" } do
			h:addByFrameLabel(l, l, 24, true)
		end
		h:addByFrameLabel("ooooImEVILandKeepingTheBarInThisOne", "ooooImEVILandKeepingTheBarInThisOne", 24, false)
		h.scaleX, h.scaleY = METER_SCALE, METER_SCALE
		h:updateHitbox()
		h.y = (GAME_H - h.height) / 2 - 65
		h.x = -70
		h.zIndex = 6
		h.scrollX, h.scrollY = 0, 0
		h.onFinish = function(name: string)
			if name == "ooooImEVILandKeepingTheBarInThisOne" then
				h:play("evilLoop", true)
			end
		end
		group.hearts = h
	end
	-- the hearts sit at their own x; the group moves everything by group.x
	group.heartsX = if group.hearts then group.hearts.x else 0
	group.meterW = if group.meter then group.meter.width else 300
end

-- setRageMeter(changeValue, newValue, changeTime, meterVisible, easeFill)
function OverheadPico:setRageMeter(change: boolean, value: number, seconds: number, show: boolean, ease: any)
	local g = self.rage
	if change then
		if self.fillTween then
			self.fillTween:cancel()
		end
		-- clipRect.y in the picture's own pixels: the height after scaling, times value / 100
		self.fillTween = self:track(self.clock:tween(seconds, g.cutY, (g.redH or 0) * value / 100, ease, function(v)
			g.cutY = v
		end))
	end
	if show ~= g.shown then
		if self.slideTween then
			self.slideTween:cancel()
		end
		local to = if show then g.meterW - 60 else -g.meterW - 60
		self.slideTween =
			self:track(self.clock:tween(1.5, g.x, to, if show then Ease.expoOut else Ease.expoIn, function(v)
				g.x = v
			end))
	end
	g.shown = show
end

------------------------------------------------------------------------ the fourth wall

function OverheadPico:fourthWallDone()
	local fw = self.fourthWall
	if fw then
		fw.alpha = 0
	end
	local boy = self.stage:getCharacter("boy")
	if boy then
		boy.visible = true
		if boy:hasAnimation("cheese") then
			boy.canPlayOtherAnims = true
			boy:playAnimation("cheese", true)
		end
	end
	self:tweenDarken(0, 0.2)
end

function OverheadPico:tweenDarken(to: number, seconds: number)
	if self.darkenTween then
		self.darkenTween:cancel()
	end
	self.darkenTween = self:track(self.clock:tween(seconds, self.darkenAlpha, to, nil, function(v)
		self.darkenAlpha = v
	end))
end

------------------------------------------------------------------------ the song

function OverheadPico:track(h: any): any
	table.insert(self.handles, h)
	return h
end

function OverheadPico:prop(name: string): any?
	for _, p in self.stage.props do
		if p.propName == name then
			return p
		end
	end
	return nil
end

function OverheadPico:setProps(on: boolean)
	for _, name in { "lampLight", "fastCar", "bottle" } do
		local p = self:prop(name)
		if p then
			p.visible = on
		end
	end
end

-- a character's x moves to `to` (FlxTween on x), cancelling the one before
function OverheadPico:moveX(slot: string, to: number, seconds: number, ease: any)
	local c = self.stage:getCharacter(slot)
	if not c then
		return
	end
	local key = "move_" .. slot
	if self[key] then
		self[key]:cancel()
	end
	self[key] = self:track(self.clock:tween(seconds, c.x, to, ease, function(v)
		c.x = v
	end))
end

function OverheadPico:funnyPulse(from: number, to: number, seconds: number)
	local f = self.funny
	if not f then
		return
	end
	self.clock:cancelTweensOf(f)
	f.alpha = from
	self:track(self.clock:tweenProps(f, { alpha = to }, seconds, Ease.cubeIn))
end

function OverheadPico:beatHit(beat: number)
	if beat % 2 == 0 and beat > 239 and beat < 256 then
		self:funnyPulse(0.6, 0.2, 0.5)
	end
end

function OverheadPico:stepHit(step: number)
	self:modchartStep(step)
	local stage = self.stage
	local dad = stage:getCharacter("dad")
	local boy = stage:getCharacter("boy")
	local girl = stage:getCharacter("girl")
	local stepSec = Conductor.instance:stepLengthMs() / 1000
	if step == 332 then
		self:setRageMeter(true, 80, 1, true, Ease.cubeOut)
	elseif step == 368 then
		self:setRageMeter(true, 90, 1.5, false, Ease.cubeInOut)
	elseif step == 394 then
		self:setRageMeter(true, 60, 1, true, Ease.expoOut)
	elseif step == 432 then
		self:setRageMeter(true, 80, 1.5, false, Ease.cubeInOut)
	elseif step == 470 then
		self:setRageMeter(true, 70, 3, true, Ease.cubeInOut)
	elseif step == 502 or step == 631 then
		self:setRageMeter(false, 70, 3, false, Ease.cubeInOut)
	elseif step == 540 or step == 594 then
		self:setRageMeter(true, 60, 1, true, Ease.cubeInOut)
	elseif step == 567 then
		self:setRageMeter(true, 70, 1.5, false, Ease.cubeInOut)
	elseif step == 814 then
		local fw = self.fourthWall
		if fw then
			fw.alpha = 1
			fw:play("nahMyTurn", true)
		end
		if boy then
			boy.visible = false
		end
		self:tweenDarken(0.3, 0.2)
		self:setRageMeter(true, 40, 1.5, true, Ease.expoOut)
	elseif step == 847 then
		self:setRageMeter(true, 0, 7.8, true, Ease.sineInOut)
	elseif step == 940 then
		Audio.playOnce("whitty_whittyTweak", 0.6)
		self:heartsPlay("angryBeat")
	elseif step == 952 then
		if dad then
			self:moveX("dad", self.startX.dad + 300, stepSec * 8, Ease.cubeOut)
		end
	elseif step == 956 then
		-- (the original cancels Whitty's tween here and moves the girl)
		if self.move_dad then
			self.move_dad:cancel()
		end
		self:moveX("girl", self.startX.girl + 50, 0.5, Ease.expoIn)
	elseif step == 962 then
		if self.diagonal then
			self.diagonal.visible = true
		end
		if self.gunfight then
			self.gunfight.visible = true
			self.gunfight:play("picoGunfightWrestle", true)
		end
		if self.funny then
			self.funny.visible = true
		end
		if dad then
			dad.visible = false
		end
		if boy then
			boy.visible = false
		end
		self:setProps(false)
		if girl then
			girl.color = Color3.fromRGB(0xA3, 0xA3, 0xA3)
		end
	elseif step == 1024 then
		Audio.playOnce("whitty_picoGunFire", 0.3)
		self.flashAlpha = 0x30 / 255
		if self.gunfight then
			self.gunfight:play("picoGunfightRecoil", true)
		end
		if dad then
			dad.visible = true
			if dad:hasAnimation("recoil-gunfight") then
				dad.canPlayOtherAnims = true
				dad:playAnimation("recoil-gunfight", false)
			end
		end
		if self.funny then
			self.clock:cancelTweensOf(self.funny)
			self:track(self.clock:tweenProps(self.funny, { alpha = 0 }, 0.5, Ease.cubeIn))
		end
		self:heartsPlay("normalBeat")
		self:setRageMeter(true, 30, 1.5, true, Ease.expoOut)
	elseif step == 1041 then
		self:setRageMeter(true, 50, 4, true, Ease.sineInOut)
	elseif step == 1078 then
		if self.gunfight then
			self.gunfight:play("picoGunfightCalm", true)
		end
		self:setRageMeter(false, 50, 4, false, Ease.sineInOut)
	elseif step == 1088 then
		self:moveX("dad", self.startX.dad, 1, Ease.expoOut)
		if self.diagonal then
			self.diagonal.visible = false
		end
		if self.gunfight then
			self.gunfight.visible = false
		end
		if boy then
			boy.visible = true
			if boy:hasAnimation("train") then
				boy:playAnimation("train", false)
			end
		end
		self:setProps(true)
		self:moveX("girl", self.startX.girl, 1, Ease.expoOut)
		if girl then
			girl.color = Color3.new(1, 1, 1)
		end
		if self.funny then
			self.funny.visible = false
		end
	elseif step == 1308 then
		self:setRageMeter(true, 0, 12, true, Ease.sineInOut)
	elseif step == 1452 then
		self:heartsPlay("angryBeat")
	elseif step == 1512 then
		self:heartsPlay("ooooImEVILandKeepingTheBarInThisOne")
		self.rage.hideBar = true
		Audio.playOnce("whitty_whittyStabbed", 0.6)
		if self.funny then
			self.funny.visible = true
			self:funnyPulse(0.8, 0.5, 0.5)
		end
	end
end

function OverheadPico:heartsPlay(name: string)
	local h = self.rage.hearts
	if h then
		h:play(name, true)
	end
end

------------------------------------------------------------------------ modChartStepHit

-- the player's arrows' x (FlxTween on the strumline), and both strumlines' strumlineScale
function OverheadPico:tweenLineX(line: any, to: number, seconds: number, ease: any)
	if self.lineXTween then
		self.lineXTween:cancel()
	end
	self.lineXTween = self:track(self.clock:tween(seconds, line.x, to, ease, function(v)
		line:setPosition(v, line.y)
	end))
end

function OverheadPico:tweenScale(
	line: any,
	key: string,
	sx: number,
	sy: number,
	seconds: number,
	ease: any,
	onDone: (() -> ())?
)
	if self[key] then
		self[key]:cancel()
	end
	local fx, fy = line.modScaleX or 1, line.modScaleY or 1
	self[key] = self:track(self.clock:tween(seconds, 0, 1, ease, function(t)
		line.modScaleX = fx + (sx - fx) * t
		line.modScaleY = fy + (sy - fy) * t
	end, onDone))
end

-- the squash: wide and flat, then tall and thin, then a bounce back to normal
function OverheadPico:squash(line: any, stepSec: number)
	self:tweenScale(line, "playerScaleTween", 1.25, 0.75, stepSec * 2, Ease.linear, function()
		self:tweenScale(line, "playerScaleTween", 0.75, 1.25, stepSec, Ease.linear, function()
			self:tweenScale(line, "playerScaleTween", 1, 1, stepSec, Ease.bounceOut)
		end)
	end)
end

function OverheadPico:modchartStep(step: number)
	local play = self.play
	local p, o = play.playerStrumline, play.opponentStrumline
	if not p or not o or play.arrowControls then
		return
	end
	-- where the player's arrows sit before the modchart moves them
	if not self.playerX or step < 330 then
		self.playerX = p.x
	end
	local stepSec = Conductor.instance:stepLengthMs() / 1000
	local width = 4 * Strumline.NOTE_SPACING
	if step == 330 or step == 472 or step == 542 or step == 596 then
		-- into the middle
		self:tweenLineX(p, GAME_W / 2 - width / 2, stepSec * 4, Ease.bounceOut)
		self:squash(p, stepSec)
		self:tweenScale(o, "oppScaleTween", 0.75, 0.75, stepSec * 4, Ease.bounceOut)
	elseif step == 384 or step == 512 or step == 564 or step == 640 then
		-- back to its own place
		self:tweenLineX(p, self.playerX, stepSec * 8, Ease.expoOut)
		self:tweenScale(o, "oppScaleTween", 1, 1, stepSec * 8, Ease.expoOut)
	elseif step == 394 then
		self:tweenScale(p, "playerScaleTween", 1.15, 1.15, stepSec * 2, Ease.expoOut)
		self:tweenScale(o, "oppScaleTween", 0.85, 0.85, stepSec * 2, Ease.expoOut)
	elseif step == 396 then
		self:tweenScale(p, "playerScaleTween", 1.3, 1.3, stepSec * 4, elasticOut)
		self:tweenScale(o, "oppScaleTween", 0.7, 0.7, stepSec * 4, elasticOut)
	elseif step == 400 then
		self:tweenScale(p, "playerScaleTween", 1, 1, stepSec * 8, Ease.expoOut)
		self:tweenScale(o, "oppScaleTween", 1, 1, stepSec * 8, Ease.expoOut)
	end
end

------------------------------------------------------------------------ frames

-- the song starts (again)
function OverheadPico:reset()
	for _, h in self.handles do
		h:cancel()
	end
	table.clear(self.handles)
	local play = self.play
	local stage = self.stage
	self.startX = self.startX or {}
	for _, slot in { "dad", "girl" } do
		local c = stage:getCharacter(slot)
		if c then
			self.startX[slot] = self.startX[slot] or c.x
			c.x = self.startX[slot]
		end
	end
	local g = self.rage
	g.x = -g.meterW - 50
	g.shown = false
	g.cutY = g.redH or 0
	g.hideBar = false
	self:heartsPlay("normalBeat")
	self.darkenAlpha = 0
	self.flashAlpha = 0
	if self.fourthWall then
		self.fourthWall.alpha = 0
	end
	if self.diagonal then
		self.diagonal.visible = false
	end
	if self.gunfight then
		self.gunfight.visible = false
	end
	if self.funny then
		self.clock:cancelTweensOf(self.funny)
		self.funny.alpha = 0
		self.funny.visible = true
	end
	self:setProps(true)
	for _, slot in { "dad", "boy", "girl" } do
		local c = stage:getCharacter(slot)
		if c then
			c.visible = true
			if slot == "girl" then
				c.color = Color3.new(1, 1, 1)
			end
		end
	end
	local p, o = play.playerStrumline, play.opponentStrumline
	if p then
		if self.playerX then
			p:setPosition(self.playerX, p.y)
		end
		p.modScaleX, p.modScaleY = 1, 1
	end
	if o then
		o.modScaleX, o.modScaleY = 1, 1
	end
end

function OverheadPico:update(dt: number)
	for _, s in { self.fourthWall, self.gunfight, self.rage.hearts } do
		if s then
			s:update(dt)
		end
	end
	if self.ownFunny then
		self.ownFunny:update(dt)
	end
	if self.flashAlpha > 0 then
		self.flashAlpha = math.max(0, self.flashAlpha - dt * (0x30 / 255))
	end
end

-- drawn with the stage (camGame)
function OverheadPico:render(camera: any)
	for _, s in { self.diagonal, self.gunfight } do
		if s then
			s:render(camera)
		end
	end
	self.flash.Visible = self.flashAlpha > 0
	self.flash.BackgroundTransparency = 1 - self.flashAlpha
end

-- drawn on top (camCutscene), plus the overlay on the HUD when it is this script's own
function OverheadPico:renderTop(hudCamera: any)
	local cam = self.screenCam
	self.darken.Visible = self.darkenAlpha > 0
	self.darken.BackgroundTransparency = 1 - self.darkenAlpha
	if self.fourthWall then
		self.fourthWall:render(cam)
	end
	local g = self.rage
	local gx = g.x
	if g.meter then
		g.meter.x = gx
		g.meter.visible = not g.hideBar
		g.meter:render(cam)
	end
	if g.hearts then
		g.hearts.x = g.heartsX + gx
		g.hearts:render(cam)
	end
	if g.clip and g.pic then
		local cut = math.clamp(g.cutY or 0, 0, g.redH)
		local h = g.redH - cut
		local shown = h > 0.5 and not g.hideBar
		g.clip.Visible = shown
		if shown then
			Sprite.place(g.clip, cam, gx, g.redY + cut, g.redW, h)
			g.pic.Size = UDim2.fromScale(1, g.redH / h)
		end
	end
	local f = self.ownFunny
	if f then
		local a = f.alpha
		f.alpha = a * (f.blendAlpha or 1)
		f:render(hudCamera)
		f.alpha = a
	end
end

function OverheadPico:setVisible(on: boolean)
	for _, s in { self.fourthWall, self.gunfight, self.diagonal, self.rage.meter, self.rage.hearts, self.ownFunny } do
		if s and s.gui then
			s.gui.Visible = on and s.visible ~= false and s.alpha > 0
		end
	end
	if self.rage.clip then
		self.rage.clip.Visible = false
	end
	self.darken.Visible = on and self.darkenAlpha > 0
	self.flash.Visible = on and self.flashAlpha > 0
end

function OverheadPico:destroy()
	for _, h in self.handles do
		h:cancel()
	end
	for _, s in { self.fourthWall, self.gunfight, self.diagonal, self.rage.meter, self.rage.hearts, self.ownFunny } do
		if s then
			s:destroy()
		end
	end
	if self.rage.clip then
		self.rage.clip:Destroy()
	end
	self.darken:Destroy()
	self.flash:Destroy()
	local p, o = self.play.playerStrumline, self.play.opponentStrumline
	if p then
		p.modScaleX, p.modScaleY = 1, 1
	end
	if o then
		o.modScaleX, o.modScaleY = 1, 1
	end
end

return OverheadPico
