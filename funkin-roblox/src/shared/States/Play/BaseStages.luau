--!strict
-- The base game's stage and character scripts that the stage files don't hold (assets/scripts):
--   stages/spookyMansion.hxc, spookyMansionErect.hxc   lightning: thunder, the flash, everyone scared;
--       on the Harder mansion the lights come up and the dark characters flash to their normal selves
--   characters/bf-dark, gf-dark, pico-dark, spooky-dark, nene-dark.hxc   each keeps its normal self
--       behind it, shown whenever the dark one isn't fully there (the Harder mansion's lightning)
--   stages/phillyTrain.hxc, phillyTrainErect.hxc   the train rushing past (her hair blows), and the
--       window lights changing colour every 4 beats and fading out (BuildingEffectShader)
--   stages/limoRide.hxc, limoRideErect.hxc   the car speeding past; on the Harder limo, shooting
--       stars and the mist rolling past
--   stages/school.hxc   the bopping girls look scared in Roses
--   stages/tankmanBattlefieldErect.hxc   the sniper takes a sip now and then
--   characters/spirit.hxc   Spirit's trail of after-images (FunkTrail)
-- Left out: the cutscenes (Harder Philly's Pico doppelganger) and the colour shaders (rain, rim lights,
-- the Harder stages' character colour adjustments, the limo's sunset overlay).

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Conductor = require(Funkin.Engine.Conductor)
local Character = require(script.Parent.Character)

local GAME_W = 1280

local BaseStages = {}
BaseStages.__index = BaseStages

local function findProp(stage: any, name: string): any?
	for _, p in stage.props do
		if p.propName == name then
			return p
		end
	end
	return nil
end

local function stageKind(id: string): (string?, boolean)
	local harder = string.find(id, "Harder$") ~= nil or string.find(id, "Erect$") ~= nil
	local base = string.gsub(string.gsub(id, "Harder$", ""), "Erect$", "")
	if
		base == "spookyMansion"
		or base == "phillyTrain"
		or base == "limoRide"
		or base == "school"
		or base == "tankmanBattlefield"
	then
		return base, harder
	end
	return nil, harder
end

-- the dark characters and the normal self each keeps behind it, with where it sits from the dark one
local DARK = {
	["boy-dark"] = { id = "boy", dx = -1, dy = -11, z = 199 },
	["girl-dark"] = { id = "girl", dx = -45.5, dy = 0, z = -1 },
	["pico-dark"] = { id = "pico-playable", dx = 0, dy = 0, z = 199 },
	["spooky-dark"] = { id = "spooky", dx = 0, dy = 0, z = 199 },
	["nene-dark"] = { id = "nene", dx = 0, dy = 0, z = -3 },
}

local TRAIN_LIGHTS = {
	Color3.fromRGB(0x31, 0xA2, 0xFD),
	Color3.fromRGB(0x31, 0xFD, 0x8C),
	Color3.fromRGB(0xFB, 0x33, 0xF5),
	Color3.fromRGB(0xFB, 0xA6, 0x33),
	Color3.fromRGB(0xFD, 0x45, 0x31),
}
local TRAIN_LIGHTS_HARDER = {
	Color3.fromRGB(0xB6, 0x6F, 0x43),
	Color3.fromRGB(0x32, 0x9A, 0x6D),
	Color3.fromRGB(0x93, 0x2C, 0x28),
	Color3.fromRGB(0x26, 0x63, 0xAC),
	Color3.fromRGB(0x50, 0x2D, 0x64),
}

-- limoRideErect.hxc's mist: picture, x, y, scroll, zIndex, colour, alpha, speed, scale, and how it bobs
local MIST = {
	{ "week4/limo/harder/mistMid", -650, -100, 1.1, 400, 0xc6bfde, 0.4, 1700, 1.3, 100, 1, 200 },
	{ "week4/limo/harder/mistBack", -650, -100, 1.2, 401, 0x6a4da1, 1, 2100, 1, 0, 0.8, 100 },
	{ "week4/limo/harder/mistMid", -650, -100, 0.8, 99, 0xa7d9be, 0.5, 900, 1.5, -20, 0.5, 200 },
	{ "week4/limo/harder/mistBack", -650, -380, 0.6, 98, 0x9c77c7, 1, 700, 1.5, -180, 0.4, 300 },
	{ "week4/limo/harder/mistMid", -650, -400, 0.2, 15, 0xE7A480, 1, 100, 1.5, -450, 0.2, 150 },
}
-- the mist is drawn added onto the picture in the original; drawn plainly, it is kept fainter
local MIST_ADD_FADE = 0.55

local function hex(n: number): Color3
	return Color3.fromRGB(bit32.rshift(n, 16) % 256, bit32.rshift(n, 8) % 256, n % 256)
end

function BaseStages.wants(play: any): boolean
	local stage = play.stage
	if not stage then
		return false
	end
	if stageKind(stage.id or "") then
		return true
	end
	for _, slot in { "boy", "dad", "girl" } do
		local c = stage:getCharacter(slot)
		if c and (DARK[c.charId] or c.charId == "spirit" or c.charId == "monster") then
			return true
		end
	end
	return false
end

function BaseStages.new(play: any): any
	local self = setmetatable({}, BaseStages)
	self.play = play
	self.parent = play.gameLayer
	local stage = play.stage
	self.stage = stage
	self.kind, self.harder = stageKind(stage.id or "")
	self.lastBeat = -999
	self.t = 0

	-- the dark characters' normal selves
	self.normals = {}
	for _, slot in { "boy", "dad", "girl" } do
		local c = stage:getCharacter(slot)
		local d = c and DARK[c.charId]
		if d and c.playAnimation then
			local ok, n = pcall(Character.new, self.parent, d.id, slot)
			if ok and n then
				n.flipX = c.flipX
				n.alpha = 0
				local entry = { dark = c, normal = n, info = d }
				table.insert(self.normals, entry)
				local play0 = c.playAnimation
				c.playAnimation = function(ch: any, name: string, restart: boolean?, ignoreOther: boolean?)
					play0(ch, name, restart, ignoreOther)
					if n:hasAnimation(name) or n:correctAnimationName(name) then
						n.canPlayOtherAnims = true
						n:playAnimation(name, restart, ignoreOther)
					end
				end
			end
		end
	end

	-- spirit.hxc: FunkTrail(spirit, null, 4, 0.4, 0.3, 0.069): 4 copies, 0.4 apart in time... drawn
	-- as copies of where he was a few frames ago, fading from 0.3
	local dad = stage:getCharacter("dad")
	if dad and dad.charId == "spirit" and dad.curPart then
		self.spirit = dad
		self.trail = {}
		self.trailHistory = {}
	end

	if self.kind == "spookyMansion" then
		self.strikeBeat, self.strikeOffset = 0, 8
		if self.harder then
			self.bgLight = findProp(stage, "bgLight")
			self.stairsLight = findProp(stage, "stairsLight")
			for _, p in { self.bgLight, self.stairsLight } do
				p.alpha = 0.0001
			end
		end
	elseif self.kind == "phillyTrain" then
		self.train = findProp(stage, "train")
		self.lights = findProp(stage, "lights")
		self.lightColors = if self.harder then TRAIN_LIGHTS_HARDER else TRAIN_LIGHTS
		self.lightFade = 1 -- BuildingEffectShader's alphaShit: 0 is lit, 1 is gone
		self:trainReset(true)
		self.trainCooldown = 0
	elseif self.kind == "limoRide" then
		self.fastCar = findProp(stage, "fastCar")
		self:resetFastCar()
		if self.harder then
			self.star = findProp(stage, "shootingStar")
			self.starBeat, self.starOffset = 0, 2
			if self.star then
				self.star.visible = false
			end
			self.mist = {}
			for _, m in MIST do
				if Assets.hasData("Images", m[1]) then
					local copies = {}
					for i = 1, 3 do
						local s = Sprite.image(self.parent, m[1], Color3.new(0, 0, 0))
						s.scaleX, s.scaleY = m[9], m[9]
						s.scrollX, s.scrollY = m[4], m[4]
						s.zIndex = m[5]
						s.color = hex(m[6])
						s.alpha = m[7] * MIST_ADD_FADE
						s.originX, s.originY = 0, 0
						copies[i] = s
					end
					table.insert(self.mist, { copies = copies, def = m })
				end
			end
		end
	elseif self.kind == "school" then
		-- school.hxc: the bopping girls are scared in Roses
		local freaks = findProp(stage, "freaks")
		if freaks then
			freaks.idleSuffix = if play.songId == "roses" then "-scared" else ""
		end
	elseif self.kind == "tankmanBattlefield" and self.harder then
		self.sniper = findProp(stage, "sniper")
	end
	return self
end

------------------------------------------------------------------------ the mansion's lightning

function BaseStages:lightningStrike(playSound: boolean, beat: number)
	local stage = self.stage
	local boy, dad, girl = stage:getCharacter("boy"), stage:getCharacter("dad"), stage:getCharacter("girl")
	if self.harder and (not boy or not girl or not dad) then
		return
	end
	if playSound then
		Audio.playOnce("thunder_" .. math.random(1, 2), 1)
	end
	if self.harder then
		-- the lights come up, everyone is lit for a moment, then it fades back over 1.5 seconds
		self.flash = { t = 0, stage = 0 }
		self:setLit(1, 0)
	else
		local bg = findProp(stage, "halloweenBG")
		if bg and bg:hasAnimation("lightning") then
			bg:play("lightning", true)
		end
	end
	self.strikeBeat = beat
	self.strikeOffset = math.random(8, 24)
	if boy and boy:hasAnimation("scared") and boy:getCurrentAnimation() ~= "cheer" then
		boy.canPlayOtherAnims = true
		boy:playAnimation("scared", true, true)
	end
	if girl and girl:hasAnimation("scared") then
		girl.canPlayOtherAnims = true
		girl:playAnimation("scared", true, true)
	end
end

-- lights: the stage's light props; chars: the characters' alpha
function BaseStages:setLit(lights: number, chars: number)
	for _, p in { self.bgLight, self.stairsLight } do
		if p then
			p.alpha = lights
		end
	end
	for _, slot in { "boy", "dad", "girl" } do
		local c = self.stage:getCharacter(slot)
		if c then
			c.alpha = chars
		end
	end
end

------------------------------------------------------------------------ the train

function BaseStages:trainReset(silent: boolean?)
	local girl = self.stage:getCharacter("girl")
	if self.startedMoving and not silent and girl then
		girl.canPlayOtherAnims = true
		girl:playAnimation("hairFall")
	end
	if self.train then
		self.train.x = GAME_W + 200
	end
	self.trainMoving = false
	self.trainCars = 8
	self.trainFinishing = false
	self.startedMoving = false
	self.trainTime = 0
	self.trainFrameTiming = 0
end

function BaseStages:trainStart()
	self.trainMoving = true
	self.trainTime = 0
	Audio.playOnce("train_passes", 1)
end

function BaseStages:updateTrainPos()
	if self.trainTime >= 4.7 and not self.startedMoving then
		self.startedMoving = true
	end
	if self.trainTime >= 4.7 then
		local girl = self.stage:getCharacter("girl")
		if girl and girl:hasAnimation("hairBlow") then
			girl.canPlayOtherAnims = true
			girl:playAnimation("hairBlow")
		end
	end
	if self.startedMoving and self.train then
		local train = self.train
		train.x -= 400
		if train.x < -2000 and not self.trainFinishing then
			train.x = -1150
			self.trainCars -= 1
			if self.trainCars <= 0 then
				self.trainFinishing = true
			end
		end
		if train.x < -4000 and self.trainFinishing then
			self:trainReset()
		end
	end
end

------------------------------------------------------------------------ the limo

function BaseStages:resetFastCar()
	local car = self.fastCar
	if not car then
		return
	end
	car.x = -12600
	car.y = math.random(350, 380)
	self.carSpeed = 0
	self.carCanDrive = true
	self.carTimer = nil
end

function BaseStages:fastCarDrive()
	Audio.playOnce("carPass" .. math.random(0, 1), 0.7)
	-- (random(170, 220) / FlxG.elapsed) * 3, at 60 frames a second
	self.carSpeed = math.random(170, 220) * 60 * 3
	self.carCanDrive = false
	self.carTimer = 0
end

function BaseStages:shootingStar(beat: number)
	local star = self.star
	if not star then
		return
	end
	star.x = math.random(50, 900)
	star.y = math.random(-10, 20)
	star.flipX = math.random() < 0.5
	star.visible = true
	if star:hasAnimation("shooting star") then
		star:play("shooting star", true)
	end
	self.starBeat = beat
	self.starOffset = math.random(4, 8)
end

------------------------------------------------------------------------ hooks

-- onBeatHit, once per beat
function BaseStages:beatHit(beat: number)
	if self.kind == "spookyMansion" then
		if beat == 4 and self.play.songId == "spookeez" then
			self:lightningStrike(false, beat)
		end
		if math.random() < 0.1 and beat > self.strikeBeat + self.strikeOffset then
			self:lightningStrike(true, beat)
		end
	elseif self.kind == "phillyTrain" then
		if not self.trainMoving then
			self.trainCooldown += 1
		end
		if beat % 8 == 4 and math.random() < 0.3 and not self.trainMoving and self.trainCooldown > 8 then
			self.trainCooldown = math.random(-4, 0)
			self:trainStart()
		end
		if beat % 4 == 0 and self.lights then
			self.lightFade = 0
			self.lights.color = self.lightColors[math.random(1, #self.lightColors)]
		end
	elseif self.kind == "limoRide" then
		if math.random() < 0.1 and self.carCanDrive then
			self:fastCarDrive()
		end
		if self.harder and math.random() < 0.1 and beat > self.starBeat + self.starOffset then
			self:shootingStar(beat)
		end
	elseif self.sniper then
		if math.random() < 0.02 and self.sniper:hasAnimation("sip") then
			self.sniper:play("sip", false)
			self.sniper.holdAnim = true
		end
	end
end

function BaseStages:onTime(beat: number, _step: number)
	if beat ~= self.lastBeat then
		local from = self.lastBeat
		self.lastBeat = beat
		if beat > from and beat >= 0 then
			self:beatHit(beat)
		end
	end
end

function BaseStages:update(dt: number, _songPos: number)
	self.t += dt
	-- the dark characters' normal selves follow them
	for _, e in self.normals do
		local d, n = e.dark, e.normal
		n.x, n.y = d.x + e.info.dx, d.y + e.info.dy
		n.zIndex = if e.info.z > 100 then e.info.z else (d.zIndex or 100) + e.info.z
		n.alpha = if (d.alpha or 1) < 1 then 1 else 0
		n.visible = d.visible
		n.scrollX, n.scrollY = d.scrollX, d.scrollY
		if n.curPart and n.curPart.update then
			n.curPart:update(dt)
		end
	end

	if self.kind == "spookyMansion" and self.harder and self.flash then
		local f = self.flash
		f.t += dt
		if f.stage == 0 and f.t >= 0.06 then
			f.stage = 1
			self:setLit(0, 1)
		elseif f.stage == 1 and f.t >= 0.12 then
			f.stage = 2
			f.fadeFrom = f.t
			self:setLit(1, 0)
		elseif f.stage == 2 then
			local k = math.clamp((f.t - f.fadeFrom) / 1.5, 0, 1)
			self:setLit(1 - k, k)
			if k >= 1 then
				self.flash = nil
			end
		end
	elseif self.kind == "phillyTrain" then
		if self.lights then
			local beatSec = Conductor.instance:beatLengthMs() / 1000
			self.lightFade += beatSec * dt * 1.5
			self.lights.alpha = math.clamp(1 - self.lightFade, 0, 1)
		end
		if self.trainMoving then
			self.trainTime += dt
			self.trainFrameTiming += dt
			if self.trainFrameTiming >= 1 / 24 then
				self:updateTrainPos()
				self.trainFrameTiming = 0
			end
		end
	elseif self.kind == "limoRide" then
		local car = self.fastCar
		if car and self.carSpeed and self.carSpeed > 0 then
			car.x += self.carSpeed * dt
		end
		if self.carTimer then
			self.carTimer += dt
			if self.carTimer >= 2 then
				self:resetFastCar()
			end
		end
		if self.star and self.star.visible then
			self.star:update(dt)
			if self.star.finished then
				self.star.visible = false
			end
		end
		if self.mist then
			local cam = self.play.camGame
			for _, m in self.mist do
				local def = m.def
				local first = m.copies[1]
				local w = (first.frameWidth or 2048) * def[9]
				local x = def[2] + def[8] * self.t
				local y = def[10] + math.sin(self.t * def[11]) * def[12]
				-- FlxBackdrop: repeated across, starting left of what the camera sees
				local viewLeft = (cam and cam.scrollX or 0) * def[4]
				local start = x - math.ceil((x - viewLeft) / w) * w - w
				for i, s in m.copies do
					s.x = start + (i - 1) * w
					s.y = y
				end
			end
		end
	end
	if self.sniper and self.sniper.holdAnim and self.sniper.finished then
		self.sniper.holdAnim = false
	end

	-- Spirit's trail: where he was 4, 8, 12 and 16 frames ago, at 0.3 alpha and fading
	if self.spirit then
		local sp = self.spirit
		local part = sp.curPart
		table.insert(self.trailHistory, 1, {
			x = sp.x,
			y = sp.y,
			anim = sp:getCurrentAnimation(),
			frame = part and part.animIndex,
		})
		while #self.trailHistory > 17 do
			table.remove(self.trailHistory)
		end
	end
end

function BaseStages:render(camera: any)
	for _, e in self.normals do
		e.normal:render(camera)
	end
	if self.mist then
		for _, m in self.mist do
			for _, s in m.copies do
				s:render(camera)
			end
		end
	end
	if self.star then
		self.star.gui.Visible = self.star.visible
	end
	self:renderTrail(camera)
end

-- FunkTrail(spirit, null, 4, 0.4, 0.3, 0.069): 4 copies, each 4 frames behind the one before,
-- starting at 0.3 alpha and 0.069 less each, under Spirit (zIndex 190)
function BaseStages:renderTrail(camera: any)
	local sp = self.spirit
	if not sp or not self.trailHistory then
		return
	end
	self.trail = self.trail or {}
	for i = 1, 4 do
		local h = self.trailHistory[i * 4 + 1]
		local ghost = self.trail[i]
		if not ghost then
			local ok, g = pcall(Character.new, self.parent, sp.charId, "dad")
			if not ok or not g then
				return
			end
			ghost = g
			self.trail[i] = ghost
		end
		if h then
			ghost.flipX = sp.flipX
			ghost.scale = sp.scale
			if ghost.setScale then
				ghost:setScale(sp.scale)
			end
			ghost.x, ghost.y = h.x, h.y
			ghost.scrollX, ghost.scrollY = sp.scrollX, sp.scrollY
			if h.anim ~= "" and ghost:getCurrentAnimation() ~= h.anim then
				ghost.canPlayOtherAnims = true
				ghost:playAnimation(h.anim, true)
			end
			local part = ghost.curPart
			if part and h.frame and part.curAnim and part.curAnim.frames[h.frame] then
				part.animIndex = h.frame
				if part._setFrame then
					part:_setFrame(part.curAnim.frames[h.frame])
				end
				part.paused = true
			end
			ghost.alpha = (0.3 - 0.069 * (i - 1)) * (sp.alpha or 1)
			ghost.visible = sp.visible
			ghost.zIndex = 190 - i
			ghost:render(camera)
		end
	end
end

function BaseStages:setVisible(on: boolean)
	for _, e in self.normals do
		for _, p in e.normal.parts do
			if p and p.gui then
				p.gui.Visible = on and p.gui.Visible
			end
		end
	end
	if self.mist then
		for _, m in self.mist do
			for _, s in m.copies do
				s.gui.Visible = on
			end
		end
	end
end

-- onCountdownStart / onSongRetry
function BaseStages:reset()
	self.lastBeat = -999
	if self.kind == "spookyMansion" then
		self.strikeBeat, self.strikeOffset = 0, 8
		if self.harder then
			self.flash = nil
			self:setLit(0.0001, 1)
		end
	elseif self.kind == "phillyTrain" then
		self:trainReset(true)
		self.trainCooldown = 0
	elseif self.kind == "limoRide" then
		self:resetFastCar()
	end
end

function BaseStages:destroy()
	for _, e in self.normals do
		e.normal:destroy()
	end
	if self.mist then
		for _, m in self.mist do
			for _, s in m.copies do
				s:destroy()
			end
		end
	end
	if self.trail then
		for _, g in self.trail do
			g:destroy()
		end
	end
end

return BaseStages
