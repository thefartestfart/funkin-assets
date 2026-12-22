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
--   stages/phillyStreets.hxc, phillyStreetsErect.hxc   the scrolling sky, the traffic lights and the cars
--       driving past (or stopping at the red light); on the Harder streets, the mist
--   songs/2hot.hxc, props/SpraycanAtlasSprite.hxc, props/CasingSprite.hxc, characters/pico-playable.hxc
--       Darnell's spray cans flying at Pico, Pico shooting them (the street flashes dark) or getting hit,
--       and the bullet casing that drops when he cocks the gun
-- Left out: the cutscenes (Harder Philly's Pico doppelganger) and the colour shaders (rain, rim lights,
-- the Harder stages' character colour adjustments, the limo's sunset overlay).

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local AnimateSprite = require(Funkin.Engine.AnimateSprite)
local Clock = require(Funkin.Engine.Clock)
local Ease = Clock.Ease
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
		or base == "phillyStreets"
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
local LIMO_TINT = Color3.fromRGB(175, 206, 196)
local STREETS_TINT = Color3.fromRGB(177, 197, 170)
-- the mist is drawn added onto the picture in the original; drawn plainly, it is kept fainter
local MIST_ADD_FADE = 0.55

-- phillyStreetsErect.hxc's mist: picture, x, scroll, zIndex, alpha, speed, scale, y, bob speed, bob size
local STREET_MIST = {
	{ "weekend1/phillyStreets/harder/mistMid", -650, 1.2, 1000, 0.6, 172, 1, 660, 0.35, 70 },
	{ "weekend1/phillyStreets/harder/mistMid", -650, 1.1, 1000, 0.6, 150, 1, 500, 0.3, 80 },
	{ "weekend1/phillyStreets/harder/mistBack", -650, 1.2, 1001, 0.8, -80, 1, 540, 0.4, 60 },
	{ "weekend1/phillyStreets/harder/mistMid", -650, 0.95, 99, 0.5, -50, 0.8, 230, 0.3, 70 },
	{ "weekend1/phillyStreets/harder/mistBack", -650, 0.8, 88, 1, 40, 0.7, 170, 0.35, 50 },
	{ "weekend1/phillyStreets/harder/mistMid", -650, 0.5, 39, 1, 20, 1.1, -80, 0.08, 100 },
}
local STREET_MIST_ADD = 0x5C / 255
local CAR_OFFSET = { 306.6, 168.3 }
local SPRAYCAN = "weekend1/spraycanAtlas"
local CAN_HEALTH_LOSS = 0.25 * 2

-- FlxTween.quadPath with three points: one quadratic curve
local function quad(p: { { number } }, t: number): (number, number)
	local u = 1 - t
	return u * u * p[1][1] + 2 * u * t * p[2][1] + t * t * p[3][1],
		u * u * p[1][2] + 2 * u * t * p[2][2] + t * t * p[3][2]
end

-- a mist picture's glow (made by tools/build_assets.py at a fifth of the size: white where the
-- picture adds light): its path, how much bigger to draw it, and how strong. Without one, the
-- picture itself, faded (the old way)
local function glowOf(path: string): (string, number, number)
	if Assets.getImage(path .. "Glow") then
		return path .. "Glow", 5, 1
	end
	return path, 1, MIST_ADD_FADE
end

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
			-- limoRideErect.hxc: AdjustColorShader (hue -30, saturation -20, brightness -30) on every
			-- character, the dancers and the car; Roblox can only tint, so this is the colour the
			-- shader comes closest to as a tint (fitted on their pictures)
			for _, slot in { "boy", "dad", "girl" } do
				local c = stage:getCharacter(slot)
				if c then
					c.shaderTint = LIMO_TINT
				end
			end
			for i = 1, 5 do
				local d = findProp(stage, "limoDancer" .. i)
				if d then
					d.color = LIMO_TINT
				end
			end
			if self.fastCar then
				self.fastCar.color = LIMO_TINT
			end
			self.star = findProp(stage, "shootingStar")
			self.starBeat, self.starOffset = 0, 2
			if self.star then
				self.star.visible = false
			end
			self.mist = {}
			for _, m in MIST do
				if Assets.hasData("Images", m[1]) then
					local copies = {}
					-- the mist is a dark grey picture added onto the scene; drawn plainly it covered
					-- everything in grey, so it's drawn from its glow (white where it adds light)
					local path, k, fade = glowOf(m[1])
					for i = 1, 3 do
						local s = Sprite.image(self.parent, path, Color3.new(0, 0, 0))
						s.scaleX, s.scaleY = m[9] * k, m[9] * k
						s.scrollX, s.scrollY = m[4], m[4]
						s.zIndex = m[5]
						s.color = hex(m[6])
						s.alpha = m[7] * fade
						s.originX, s.originY = 0, 0
						copies[i] = s
					end
					table.insert(self.mist, { copies = copies, def = m })
				end
			end
		end
	elseif self.kind == "phillyStreets" then
		self:streetsInit()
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

------------------------------------------------------------------------ the streets (Weekend 1)

function BaseStages:streetsInit()
	local stage, parent = self.stage, self.parent
	self.cars = findProp(stage, "phillyCars")
	self.cars2 = findProp(stage, "phillyCars2")
	self.traffic = findProp(stage, "phillyTraffic")
	self.pile = findProp(stage, "spraycanPile")
	-- props ending in "_lightmap" are added at 60% (ADD in the original)
	for _, p in stage.props do
		if p.propName and string.sub(p.propName, -9) == "_lightmap" then
			p.alpha = 0.6
		end
	end
	self.carTweens = {}
	-- phillyStreetsErect.hxc: AdjustColorShader (hue -5, saturation -40, contrast -25, brightness -20)
	-- on every character, as the closest tint (fitted on their pictures)
	if self.harder then
		for _, slot in { "boy", "dad", "girl" } do
			local c = stage:getCharacter(slot)
			if c then
				c.shaderTint = STREETS_TINT
			end
		end
	end
	-- the sky: a 2922x718 strip of the skybox, tiled across and scrolling left, at 0.65 scale
	local skyPath = if self.harder
		then "weekend1/phillyStreets/harder/phillySkybox"
		else "weekend1/phillyStreets/phillySkybox"
	if Assets.hasData("Images", skyPath) then
		local box = Sprite.solid(parent, Color3.new(0, 0, 0), 2922, 718, "SkyBox")
		box.x, box.y = -650, -375
		box.scrollX, box.scrollY = 0.1, 0.1
		box.scaleX, box.scaleY = 0.65, 0.65
		box.zIndex = 10
		box.gui.BackgroundTransparency = 1
		local clip = Instance.new("Frame")
		clip.Name = "SkyClip"
		clip.BackgroundTransparency = 1
		clip.ClipsDescendants = true
		clip.Parent = parent
		local inner = Instance.new("Frame")
		inner.Name = "Sky"
		inner.BackgroundTransparency = 1
		inner.Parent = clip
		local tiles = {}
		for i = 1, 3 do
			local t = Sprite.image(inner, skyPath, Color3.new(0, 0, 0))
			t.scrollX, t.scrollY = 0.1, 0.1
			t.scaleX, t.scaleY = 0.65, 0.65
			tiles[i] = t
		end
		self.sky = { box = box, clip = clip, inner = inner, tiles = tiles, scroll = 0 }
	end
	if self.harder then
		self.streetMist = {}
		for _, m in STREET_MIST do
			if Assets.hasData("Images", m[1]) then
				local copies = {}
				local path, k, glow = glowOf(m[1])
				for i = 1, 3 do
					local spr = Sprite.image(parent, path, Color3.new(0, 0, 0))
					spr.scaleX, spr.scaleY = m[7] * k, m[7] * k
					spr.scrollX, spr.scrollY = m[3], m[3]
					spr.zIndex = m[4]
					-- ADD blend can't be drawn here: from the glow picture, tinted the mist's grey
					spr.color = if glow == 1
						then Color3.new(STREET_MIST_ADD, STREET_MIST_ADD, STREET_MIST_ADD)
						else Color3.new(1, 1, 1)
					spr.alpha = m[5] * (if glow == 1 then 1 else STREET_MIST_ADD)
					spr.originX, spr.originY = 0, 0
					copies[i] = spr
				end
				table.insert(self.streetMist, { copies = copies, def = m })
			end
		end
	end
	self.cans = {}
	self.effects = {}
	self:resetCar(true, true)
	self:resetStreetLights()
end

function BaseStages:resetCar(left: boolean, right: boolean)
	if left then
		self.carWaiting = false
		self.carInterruptable = true
		local cars = self.cars
		if cars then
			self.carTweens[cars] = nil
			cars.x, cars.y, cars.angle = 1200, 818, 0
		end
	end
	if right then
		self.car2Interruptable = true
		local cars2 = self.cars2
		if cars2 then
			self.carTweens[cars2] = nil
			cars2.x, cars2.y, cars2.angle = 1200, 818, 0
		end
	end
end

function BaseStages:resetStreetLights()
	self.lastChange = 0
	self.changeInterval = 8
	if self.traffic and self.traffic:hasAnimation("togreen") then
		self.traffic:play("togreen", true)
	end
	self.lightsStop = false
end

-- a car moving along its path: quadPath and angle tweens with the same timing
function BaseStages:carTween(
	sprite: any,
	path: { { number } },
	duration: number,
	angles: { number },
	ease: ((number) -> number)?,
	delay: number?,
	onDone: (() -> ())?
)
	local p = {}
	for i, pt in path do
		p[i] = { pt[1] - CAR_OFFSET[1], pt[2] - CAR_OFFSET[2] }
	end
	self.carTweens[sprite] = {
		path = p,
		duration = duration,
		t = -(delay or 0),
		from = angles[1],
		to = angles[2],
		ease = ease,
		onDone = onDone,
	}
end

local CAR_VARIANTS = {
	-- extra offset, and how long the drive takes (lights, then free road)
	{ 0, 0, 1, 1.7, 1, 1.7 },
	{ 20, -15, 0.9, 1.5, 0.6, 1.2 },
	{ 30, 50, 1.5, 2.5, 1.5, 2.5 },
	{ 10, 60, 1.5, 2.5, 1.5, 2.5 },
}

local function rand(a: number, b: number): number
	return a + math.random() * (b - a)
end

function BaseStages:pickCar(sprite: any, atLights: boolean): number
	local variant = math.random(1, 4)
	if sprite:hasAnimation("car" .. variant) then
		sprite:play("car" .. variant, true)
	end
	local v = CAR_VARIANTS[variant]
	sprite.offsetX, sprite.offsetY = v[1], v[2]
	return if atLights then rand(v[3], v[4]) else rand(v[5], v[6])
end

-- finishCarLights: the waiting car drives off on green
function BaseStages:finishCarLights(sprite: any)
	self.carWaiting = false
	local duration = rand(1.8, 3)
	local delay = rand(0.2, 1.2)
	self:carTween(
		sprite,
		{ { 1950 - 80, 980 + 15 }, { 2400, 980 - 50 }, { 3102, 1187 + 40 } },
		duration,
		{ -5, 18 },
		Ease.sineIn,
		delay,
		function()
			self.carInterruptable = true
		end
	)
end

-- driveCarLights: drives up to the red light and waits
function BaseStages:driveCarLights(sprite: any)
	self.carInterruptable = false
	local duration = self:pickCar(sprite, true)
	self:carTween(
		sprite,
		{ { 1500 - 20, 1049 - 20 }, { 1770 - 80, 994 + 10 }, { 1950 - 80, 980 + 15 } },
		duration,
		{ -7, -5 },
		Ease.cubeOut,
		0,
		function()
			self.carWaiting = true
			if not self.lightsStop then
				self:finishCarLights(sprite)
			end
		end
	)
end

-- driveCar: straight across on green
function BaseStages:driveCar(sprite: any)
	self.carInterruptable = false
	local duration = self:pickCar(sprite, false)
	self:carTween(
		sprite,
		{ { 1570, 1049 - 30 }, { 2400, 980 - 50 }, { 3102, 1187 + 40 } },
		duration,
		{ -8, 18 },
		nil,
		0,
		function()
			self.carInterruptable = true
		end
	)
end

-- driveCarBack: the other lane, right to left
function BaseStages:driveCarBack(sprite: any)
	self.car2Interruptable = false
	local duration = self:pickCar(sprite, false)
	self:carTween(
		sprite,
		{ { 3102, 1127 + 60 }, { 2400, 980 - 30 }, { 1570, 1049 - 10 } },
		duration,
		{ 18, -8 },
		nil,
		0,
		function()
			self.car2Interruptable = true
		end
	)
end

function BaseStages:changeLights(beat: number)
	self.lastChange = beat
	self.lightsStop = not self.lightsStop
	local t = self.traffic
	if self.lightsStop then
		if t and t:hasAnimation("tored") then
			t:play("tored", true)
		end
		self.changeInterval = 20
	else
		if t and t:hasAnimation("togreen") then
			t:play("togreen", true)
		end
		self.changeInterval = 30
		if self.carWaiting and self.cars then
			self:finishCarLights(self.cars)
		end
	end
end

function BaseStages:streetsBeat(beat: number)
	local due = self.lastChange + self.changeInterval
	if math.random() < 0.1 and beat ~= due and self.carInterruptable and self.cars then
		if not self.lightsStop then
			self:driveCar(self.cars)
		else
			self:driveCarLights(self.cars)
		end
	end
	if math.random() < 0.1 and beat ~= due and self.car2Interruptable and not self.lightsStop and self.cars2 then
		self:driveCarBack(self.cars2)
	end
	if beat == due then
		self:changeLights(beat)
	end
end

function BaseStages:streetsUpdate(dt: number)
	for sprite, tw in self.carTweens do
		tw.t += dt
		if tw.t >= 0 then
			local k = math.clamp(tw.t / tw.duration, 0, 1)
			local e = if tw.ease then tw.ease(k) else k
			sprite.x, sprite.y = quad(tw.path, e)
			sprite.angle = tw.from + (tw.to - tw.from) * e
			if k >= 1 then
				self.carTweens[sprite] = nil
				if tw.onDone then
					tw.onDone()
				end
			end
		end
	end
	if self.sky then
		self.sky.scroll -= dt * 22
	end
	if self.streetMist then
		local cam = self.play.camGame
		for _, m in self.streetMist do
			local def = m.def
			local first = m.copies[1]
			local w = (first.frameWidth or 2048) * first.scaleX
			local x = def[2] + def[6] * self.t
			local y = def[8] + math.sin(self.t * def[9]) * def[10]
			local viewLeft = (cam and cam.scrollX or 0) * def[3]
			local start = x - math.ceil((x - viewLeft) / w) * w - w
			for i, spr in m.copies do
				spr.x = start + (i - 1) * w
				spr.y = y
			end
		end
	end
	self:updateCans(dt)
end

function BaseStages:streetsRender(camera: any)
	local sky = self.sky
	if sky then
		local box = sky.box
		box.zIndex = 10
		box:render(camera)
		local g = box.gui
		local clip = sky.clip
		clip.ZIndex = 10
		clip.Position = g.Position
		clip.Size = g.Size
		clip.Visible = g.Visible
		local sw, sh = g.Size.X.Scale, g.Size.Y.Scale
		if sw > 0 and sh > 0 then
			sky.inner.Size = UDim2.fromScale(1 / sw, 1 / sh)
			sky.inner.Position = UDim2.fromScale(-g.Position.X.Scale / sw, -g.Position.Y.Scale / sh)
		end
		-- the strip's middle stays put while it scales; the tiles slide inside it
		local first = sky.tiles[1]
		local tw = first.frameWidth
		if tw and tw > 0 then
			local cx, cy = box.x + 2922 / 2, box.y + 718 / 2
			local off = sky.scroll % tw
			for i, t in sky.tiles do
				t.x = box.x + off - tw + (i - 1) * tw
				t.y = box.y
				t.originX, t.originY = cx - t.x, cy - t.y
				t:render(camera)
			end
		end
	end
	if self.streetMist then
		for _, m in self.streetMist do
			for _, spr in m.copies do
				spr:render(camera)
			end
		end
	end
	for _, c in self.cans do
		c.sprite:render(camera)
	end
	for _, e in self.effects do
		e.sprite:render(camera)
	end
end

------------------------------------------------------------------------ 2hot's spray cans

local CAN_ARCING, CAN_SHOT, CAN_IMPACTED = 2, 3, 4

function BaseStages:spawnCan()
	local pile = self.pile
	if not pile or not Assets.hasData("Animate", SPRAYCAN) then
		return
	end
	local s = AnimateSprite.new(self.parent, SPRAYCAN)
	s:addByFrameLabel("Can Start", "Can Start", 24, false)
	s:addByFrameLabel("Hit Pico", "Hit Pico", 24, false)
	s:addByFrameLabel("Can Shot", "Can Shot", 24, false)
	s.x, s.y = pile.x - 10, pile.y - 550
	s.zIndex = (pile.zIndex or 690) - 1
	local can = { sprite = s, state = CAN_ARCING }
	s.onFinish = function(name: string)
		if name == "Can Start" then
			s:play("Hit Pico", true)
		elseif name == "Can Shot" then
			can.dead = true
		elseif name == "Hit Pico" then
			self:spawnEffect(
				"weekend1/spraypaintExplosionEZ",
				"explosion round 1 short0",
				s.x + 750,
				s.y - 100,
				s.zIndex
			)
			can.dead = true
		end
	end
	s:play("Can Start", true)
	table.insert(self.cans, can)
end

-- a one-off sparrow animation on the stage that goes away when it ends
function BaseStages:spawnEffect(path: string, prefix: string, x: number, y: number, z: number)
	if not Assets.hasData("Atlases", path) then
		return
	end
	local e = Sprite.atlas(self.parent, path, "")
	e:addByPrefix("idle", prefix, 24, false)
	e:play("idle", true)
	e.x, e.y = x, y
	e.zIndex = z
	local entry = { sprite = e }
	e.onFinish = function()
		entry.dead = true
	end
	table.insert(self.effects, entry)
	return e
end

function BaseStages:nextCan(state: number): any?
	for _, c in self.cans do
		if c.state == state and not c.dead then
			return c
		end
	end
	return nil
end

function BaseStages:shootNextCan()
	local can = self:nextCan(CAN_ARCING)
	if can then
		can.state = CAN_SHOT
		can.sprite:play("Can Shot", true)
		can.shotFrame = false
		self.darkenTimer = 1 / 24
	end
end

-- darkenStageProps: everything but the characters and the cans flashes dark, then fades back
function BaseStages:darkenStage()
	local props = {}
	for _, p in self.stage.props do
		table.insert(props, p)
	end
	self.darken = { props = props, t = 0 }
	for _, p in props do
		p.color = Color3.fromRGB(0x11, 0x11, 0x11)
	end
end

function BaseStages:updateCans(dt: number)
	for i = #self.cans, 1, -1 do
		local c = self.cans[i]
		local s = c.sprite
		s:update(dt)
		-- SpraycanAtlasSprite.onCanFrame: frame 3 of "Can Shot" bursts into paint
		if s:getCurrentAnimation() == "Can Shot" and not c.shotFrame and s:getCurFrame() >= 3 then
			c.shotFrame = true
			self:spawnEffect("weekend1/SpraypaintExplosion", "Explosion 1 movie0", s.x + 150, s.y - 250, s.zIndex + 1)
		end
		if c.dead then
			s:destroy()
			table.remove(self.cans, i)
		end
	end
	for i = #self.effects, 1, -1 do
		local e = self.effects[i]
		e.sprite:update(dt)
		if e.roll then
			-- CasingSprite.startRoll: rolls along with drag
			local r = e.roll
			r.vx = math.max(0, r.vx - r.drag * dt)
			e.sprite.x += r.vx * dt
			r.va = math.max(0, r.va - r.angularDrag * dt)
			e.sprite.angle += r.va * dt
		elseif
			e.casing
			and e.sprite.curAnim
			and e.sprite.curAnim.name == "pop"
			and (e.sprite.animIndex or 1) - 1 >= 40
		then
			-- frame 40 of the pop: the casing lands and rolls
			local frame = e.sprite.curFrame
			if frame then
				e.sprite.x += (frame.ox or 0) - 1
				e.sprite.y += (frame.oy or 0) + 1
			end
			e.sprite.angle = 125.1
			local a, b = rand(3, 10), rand(1, 2)
			local vx = 20 * b
			e.roll = { vx = vx, drag = a * b, va = 100, angularDrag = (a * b / vx) * 100 }
			e.sprite:play("idle", true)
		end
		if e.dead and not e.casing then
			e.sprite:destroy()
			table.remove(self.effects, i)
		end
	end
	if self.darkenTimer then
		self.darkenTimer -= dt
		if self.darkenTimer <= 0 then
			self.darkenTimer = nil
			self:darkenStage()
		end
	end
	local d = self.darken
	if d then
		d.t += dt
		if d.t >= 1 / 24 then
			local k = math.clamp((d.t - 1 / 24) / 1.4, 0, 1)
			local from = Color3.fromRGB(0x22, 0x22, 0x22)
			for _, p in d.props do
				p.color = from:Lerp(Color3.new(1, 1, 1), k)
			end
			if k >= 1 then
				self.darken = nil
			end
		end
	end
	-- pico-playable.hxc: after the can hits him, he flickers (1 s at 1/30, then 0.5 s at 1/60)
	local f = self.picoFlicker
	if f then
		f.t += dt
		local boy = f.boy
		local rate = if f.t < 1 then 1 / 30 else 1 / 60
		if f.t >= 1.5 then
			boy.visible = true
			self.picoFlicker = nil
		else
			boy.visible = math.floor(f.t / rate) % 2 == 1
		end
	end
	local boy = self.stage:getCharacter("boy")
	if self.waitShootMiss and boy and boy:isAnimationFinished() then
		self.waitShootMiss = false
		if self.play.health > 0 then
			self.picoFlicker = { t = 0, boy = boy }
		end
	end
end

-- CasingSprite: the empty shell that pops out when Pico cocks the gun
function BaseStages:spawnCasing()
	local boy = self.stage:getCharacter("boy")
	if not boy or not Assets.hasData("Atlases", "weekend1/PicoBullet") then
		return
	end
	local e = Sprite.atlas(self.parent, "weekend1/PicoBullet", "")
	e:addByPrefix("pop", "Pop0", 24, false)
	e:addByPrefix("idle", "Bullet0", 24, true)
	e:play("pop", true)
	e.x, e.y = boy.x + 250, boy.y + 100
	e.zIndex = 1900
	e:centerOrigin()
	table.insert(self.effects, { sprite = e, casing = true })
end

function BaseStages:clearCans()
	for _, c in self.cans do
		c.sprite:destroy()
	end
	table.clear(self.cans)
	for _, e in self.effects do
		e.sprite:destroy()
	end
	table.clear(self.effects)
	if self.darken then
		for _, p in self.darken.props do
			p.color = Color3.new(1, 1, 1)
		end
		self.darken = nil
	end
	self.darkenTimer = nil
	if self.picoFlicker then
		self.picoFlicker.boy.visible = true
		self.picoFlicker = nil
	end
end

-- 2hot.hxc and pico-playable.hxc on a note being hit or missed
function BaseStages:noteKindHit(n: any)
	if self.kind ~= "phillyStreets" then
		return
	end
	local kind = n.noteData and n.noteData.kind
	if kind == "weekend-1-kickcan" then
		self:spawnCan()
	elseif kind == "weekend-1-cockgun" then
		Audio.playOnce("w1_Gun_Prep", 1)
		self.casingTimer = 3 / 24
		self.gunCocked = true
		self.gunTimer = 1
	elseif kind == "weekend-1-firegun" then
		Audio.playOnce("w1_shot" .. math.random(1, 4), 1)
		self:shootNextCan()
	end
end

function BaseStages:noteKindMiss(n: any)
	if self.kind ~= "phillyStreets" then
		return
	end
	local kind = n.noteData and n.noteData.kind
	local play = self.play
	if kind == "weekend-1-cockgun" then
		-- no health lost for this one
		play.health += 0.04 * 2
	elseif kind == "weekend-1-firegun" or kind == "weekend-1-firegun-hip" or kind == "weekend-1-firegun-far" then
		play.health += 0.04 * 2
		self.gunCocked = false
		local can = self:nextCan(CAN_ARCING)
		if can then
			can.state = CAN_IMPACTED
		end
		Audio.playOnce("w1_Pico_Bonk", 1)
		play.health -= CAN_HEALTH_LOSS
		self.waitShootMiss = true
		-- 2hot.hxc takeCanDamage: dying to the can is the explosion game over
		-- (its music, sounds and animations, and pico-playable.hxc moves the camera 10 left, 40 up)
		if play.health <= 0 then
			play.deathOverride = {
				musicSuffix = "-pico-explode",
				blueBallSuffix = "-pico-explode",
				animationSuffix = "-explosion",
				cameraX = -10,
				cameraY = -40,
			}
		end
	end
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
	elseif self.kind == "phillyStreets" then
		self:streetsBeat(beat)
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
				local w = (first.frameWidth or 2048) * first.scaleX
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
	if self.kind == "phillyStreets" then
		self:streetsUpdate(dt)
		if self.casingTimer then
			self.casingTimer -= dt
			if self.casingTimer <= 0 then
				self.casingTimer = nil
				self:spawnCasing()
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
	if self.kind == "phillyStreets" then
		self:streetsRender(camera)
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
	if self.sky then
		self.sky.clip.Visible = on
	end
	-- the cans and their bursts (an explosion mid-air when the game over starts)
	for _, c in self.cans or {} do
		c.sprite.gui.Visible = on
	end
	for _, e in self.effects or {} do
		e.sprite.gui.Visible = on and e.sprite.visible ~= false
	end
	for _, m in self.streetMist or {} do
		for _, spr in m.copies do
			spr.gui.Visible = on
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
	elseif self.kind == "phillyStreets" then
		self:resetCar(true, true)
		self:resetStreetLights()
		self:clearCans()
		-- pico-playable.hxc onSongRetry: back to the usual game over
		self.play.deathOverride = nil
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
	if self.kind == "phillyStreets" then
		self:clearCans()
		if self.sky then
			self.sky.box:destroy()
			for _, t in self.sky.tiles do
				t:destroy()
			end
			self.sky.clip:Destroy()
		end
		for _, m in self.streetMist or {} do
			for _, spr in m.copies do
				spr:destroy()
			end
		end
	end
end

return BaseStages
