--!strict
-- Vs Hijinx v1.9's stage script (mods/hijinx/scripts/stages/hijinx.hxc), rewritten by hand.
--
--   * no countdown: the song starts right away
--   * the cage drops in, then swings harder as the song goes on
--   * the opponent's notes drain your health (never below 5%)
--   * the two backgrounds flash on the beat, the giant hand grabs the cage, and the
--     HA / PU! / YEA! speech bubbles pop up on set steps
--   * at the end the hand drops the player out of the cage

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Clock = require(Funkin.Engine.Clock)
local ScreenFx = require(Funkin.Engine.ScreenFx)
local Conductor = require(Funkin.Engine.Conductor)

local Ease = Clock.Ease :: any

local HEALTH_MAX, HEALTH_MIN = 2, 0
local HEALTH_SICK_BONUS = 1.5 / 100 * HEALTH_MAX
local HEALTH_HOLD_BONUS_PER_SECOND = 6 / 100 * HEALTH_MAX

local BUBBLES = {
	ha = { sheet = "shared/backgrounds/hiStage/txt_HA", prefix = "txt_HA", x = -10, y = -232, angle = -10 },
	pu = { sheet = "shared/backgrounds/hiStage/txt_PU", prefix = "txt_PU", x = 75, y = -100, angle = 10 },
	yea = { sheet = "shared/backgrounds/hiStage/txt_YEA", prefix = "txt_YEA", x = -10, y = -100, angle = -10 },
}

local Hijinx = {}
Hijinx.__index = Hijinx

local function findProp(stage: any, name: string): any?
	for _, p in stage.props do
		if p.propName == name then
			return p
		end
	end
	return nil
end

-- MathUtil.lerp
local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

function Hijinx.new(play: any): any
	local self = setmetatable({}, Hijinx) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.cage = findProp(play.stage, "gabbia")
	self.hand = findProp(play.stage, "mano gigante")
	self.hand2 = findProp(play.stage, "hand2")
	self.bg1 = findProp(play.stage, "bg1")
	self.bg2 = findProp(play.stage, "bg2")
	self.skipCountdown = true
	self.intensity = 0
	self.healthDrainIntensity = 0
	self.hpCap = 0
	self.lastBeat = nil :: number?
	self.lastStep = nil :: number?
	-- FlxG.camera.flash: under the HUD, over the stage
	self.flash = ScreenFx.new(play.gameLayer, 100000)
	self.bubbles = {}
	local player = play.stage:getCharacter("boy")
	local z = (if player then player.zIndex else 300) - 1
	for key, b in BUBBLES do
		if Assets.hasData("Atlases", b.sheet) then
			local s = Sprite.atlas(play.gameLayer, b.sheet, "txt_" .. key)
			s:addByPrefix("anim", b.prefix, 24, false)
			s:play("anim", true)
			s:updateHitbox()
			s.x, s.y = b.x, b.y
			s.angle = b.angle
			s.zIndex = z
			s.visible = false
			self.bubbles[key] = s
		end
	end
	return self
end

function Hijinx:prefetch()
	for _, b in BUBBLES do
		Assets.prefetch("Atlases", b.sheet)
	end
end

-- resetDaStage
function Hijinx:reset()
	local clock = self.clock
	local cage, hand, hand2, bg1, bg2 = self.cage, self.hand, self.hand2, self.bg1, self.bg2
	local player = self.stage:getCharacter("boy")
	local dad = self.stage:getCharacter("dad")
	for _, o in { hand2, cage, hand, player, dad, bg1, bg2 } do
		if o then
			clock:cancelTweensOf(o)
		end
	end
	if self.hand2Tween then
		self.hand2Tween:cancel()
		self.hand2Tween = nil
	end
	self.intensity = 0
	self.healthDrainIntensity = 0.4
	self.hpCap = HEALTH_MIN + 5 / 100 * HEALTH_MAX
	self.lastBeat, self.lastStep = nil, nil
	if cage then
		cage.x, cage.y = -100, -150
		cage.alpha = 0
		cage.angle = 0
	end
	if hand2 then
		hand2.alpha = 0
		hand2.x, hand2.y = 49, -35
	end
	if dad then
		dad.alpha = 0
		dad.danceEvery = if dad.data and dad.data.danceEvery ~= nil then dad.data.danceEvery else 1
	end
	if player then
		player.alpha = 0
		player.y = 431
		player.angle = 0
	end
	if bg2 then
		bg2.alpha = 0
	end
	if bg1 then
		bg1.alpha = 0
	end
	if hand then
		hand.alpha = 0
	end
	for _, s in self.bubbles do
		s.visible = false
	end
	if cage then
		self.play:tweenCameraTo(cage.x + cage.width * 2 / 3, cage.y + cage.height * 5 / 7, 0)
	end
end

function Hijinx:popBubble(key: string, show: boolean?)
	local s = self.bubbles[key]
	if not s then
		return
	end
	if show ~= nil then
		s.visible = show
	end
	if show ~= false then
		s:play("anim", true)
	end
end

function Hijinx:beatHit(beat: number)
	local clock = self.clock
	local cage, hand, hand2, bg1, bg2 = self.cage, self.hand, self.hand2, self.bg1, self.bg2
	local player = self.stage:getCharacter("boy")
	local dad = self.stage:getCharacter("dad")

	if beat == 0 then
		self:reset()
		if cage then
			clock:tweenProps(cage, { y = -480 }, 2.8, Ease.backInOut)
			clock:tweenProps(cage, { alpha = 1 }, 1.2)
		end
		if player then
			clock:tweenProps(player, { alpha = 1 }, 1)
		end
	elseif beat == 3 then
		if hand2 then
			clock:tweenProps(hand2, { alpha = 1 }, 0.2)
			hand2:play("hand2", true, false, 2)
		end
	elseif beat == 4 then
		if cage then
			clock:tweenProps(cage, { x = 443 }, 1, Ease.cubeOut)
		end
		if dad then
			clock:tweenProps(dad, { alpha = 0.5 }, 0.1)
		end
		if hand2 then
			hand2.alpha = 0
		end
		if hand then
			hand.alpha = 1
		end
		if player then
			player.y = 421
		end
		if dad then
			-- cameraFollowPoint.setPosition: the camera keeps easing toward it
			local x, y = dad:focusPoint()
			self.play.camGame:follow(x, y, self.play.camGame.followLerp)
		end
	elseif beat == 6 then
		if cage then
			clock:cancelTweensOf(cage)
		end
		self.intensity = 2
	elseif beat == 36 then
		self.intensity = 5
		self.healthDrainIntensity = 0.8
		if dad then
			clock:cancelTweensOf(dad)
			dad.alpha = 1
		end
		if bg1 then
			clock:cancelTweensOf(bg1)
		end
		if bg2 then
			clock:cancelTweensOf(bg2)
		end
		self.flash:flash(Color3.new(1, 1, 1), 1.2, nil, true)
	elseif beat == 239 then
		if hand2 then
			hand2.alpha = 1
			hand2:play("hand2", true)
			hand2.x, hand2.y = -34 - 735 + 692, 277 - 568 + 321
		end
		if hand then
			hand.alpha = 0
		end
		if dad then
			dad.danceEvery = 80
		end
		if player then
			clock:tweenProps(player, { y = player.y - 465 + 1000, angle = 36 }, 0.5, Ease.sineIn)
		end
	end

	if beat > 35 then
		if bg2 then
			bg2.alpha = if beat % 2 == 0 then 1 else 0
		end
		if bg1 then
			bg1.alpha = if beat % 2 ~= 0 then 1 else 0
		end
	end
	if (beat == 20 or beat == 28 or beat == 34) and bg2 then
		bg2.alpha = 0.5
		clock:tweenProps(bg2, { alpha = 0 }, 0.6)
	end
	if (beat == 24 or beat == 32) and bg1 then
		bg1.alpha = 0.5
		clock:tweenProps(bg1, { alpha = 0 }, 0.6)
	end
end

function Hijinx:stepHit(step: number)
	if step == 9 then
		local hand2 = self.hand2
		if hand2 then
			local seconds = Conductor.instance:beatLengthMs() / 1000 * 6.9 / 4
			self.hand2Tween = self.clock:tweenProps(hand2, { x = -51, y = 0 }, seconds, Ease.circIn, function()
				hand2:play("hand2", true)
			end)
		end
	elseif step == 432 then
		self:popBubble("pu", true)
	elseif step == 434 or step == 436 or step == 438 then
		self:popBubble("pu")
	elseif step == 440 then
		self:popBubble("pu", false)
	elseif step == 496 then
		self:popBubble("yea", true)
	elseif step == 498 or step == 500 or step == 502 then
		self:popBubble("yea")
	elseif step == 504 then
		self:popBubble("yea", false)
	elseif step == 528 then
		self:popBubble("yea", true)
	elseif step == 529 then
		self:popBubble("yea", false)
	elseif step == 532 then
		self:popBubble("yea", true)
	elseif step == 536 then
		self:popBubble("yea", false)
	elseif step == 544 then
		self:popBubble("pu", true)
	elseif step == 546 then
		self:popBubble("pu", false)
		self:popBubble("ha", true)
	elseif step == 548 then
		self:popBubble("ha")
	elseif step == 550 then
		self:popBubble("ha", false)
	elseif step == 560 then
		self:popBubble("yea", true)
	elseif step == 561 or step == 562 then
		self:popBubble("yea")
	elseif step == 563 then
		self:popBubble("yea", false)
	elseif step == 564 then
		self:popBubble("yea", true)
	elseif step == 568 then
		self:popBubble("yea", false)
	end
end

-- called every frame with the conductor's beat and step; a slow frame can skip one,
-- so every beat and step in between gets its turn (the original runs them one by one too)
function Hijinx:onTime(beat: number, step: number)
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

-- an opponent note was hit
function Hijinx:opponentNoteHit()
	local play = self.play
	play.health = math.max(play.health - HEALTH_SICK_BONUS * self.healthDrainIntensity, self.hpCap)
end

function Hijinx:update(dt: number, songPos: number)
	local cage = self.cage
	if cage then
		local wave = math.sin(songPos / 600 * 5)
		if self.intensity ~= 0 then
			cage.x = lerp(cage.x, 463 - wave * self.intensity * 10, math.min(7 * dt * 6, 1))
		end
		cage.angle = lerp(cage.angle or 0, wave * self.intensity, math.min(3 * dt * 6, 1))
	end
	-- the opponent's held notes drain health too
	local play = self.play
	for _, h in play.opponentStrumline.holdNotes do
		if h.alive and h.hitNote and h.sustainLength > 0 then
			play.health =
				math.max(play.health - HEALTH_HOLD_BONUS_PER_SECOND * dt * self.healthDrainIntensity, self.hpCap)
		end
	end
	for _, s in self.bubbles do
		s:update(dt)
	end
	self.flash:update(dt)
end

function Hijinx:render(camera: any)
	for _, s in self.bubbles do
		s:render(camera)
	end
end

function Hijinx:setVisible(on: boolean)
	for _, s in self.bubbles do
		s.gui.Visible = on and s.visible
	end
	self.flash.sheet.Visible = on and self.flash.flashAlpha > 0
end

function Hijinx:destroy()
	for _, s in self.bubbles do
		s:destroy()
	end
	table.clear(self.bubbles)
	self.flash.sheet:Destroy()
end

return Hijinx
