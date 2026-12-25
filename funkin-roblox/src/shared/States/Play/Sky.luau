--!strict
-- Sky Reborn (mods/sky): the parts of its stage, song and character scripts that gameplay needs.
--
--   stages/theShift.hxc, theShiftErect.hxc   candy rains down from beat 72 to 136, with a coloured
--                                            glow over the HUD; floating hearts on the harder stage
--   stages/theShiftDark.hxc, theShiftDarkErect.hxc
--                                            the darker pink world; the purple sadness from beat 224
--                                            to 352 on the harder mix
--   stages/theShiftManifest*.hxc             the two swaying lasers, the scrolling MANIFEST column,
--                                            the moving smoke behind the harder stage
--   stages/theShiftScenecore.hxc             floating hearts
--   events/AnimationSuffixEvent.hxc          "-alt" / "-sad" idles and sing poses
--   characters/skyanxious.hxc                the scream beam and the red border that grows with
--                                            each angry face
--   characters/sky.hxc                       tomato and caramel poses
--   characters/boy-candy (bf-candy.hxc)      the candy, then the lollipop, then the spat-out stick
--   characters/nene-manifest.hxc             the rocket under her
--   characters/skymanifest.hxc               the harder mix drains health on Sky's notes
--   songs/manifest.hxc                       the harder mix fades in from black
--
-- Left out: the cutscenes and videos, the colour shaders (the pink world's turning colours, the
-- red rim light), ADD / OVERLAY / MULTIPLY blending (drawn with less alpha instead), the cardboard
-- easter egg, the 8% chance of Sky with lyrics, the Pico mix's boiling-water outcome (with gore) and its ending.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Names = require(Funkin.Engine.Names)
local Clock = require(Funkin.Engine.Clock)

local GAME_W, GAME_H = 1280, 720
local DIR = "shared/shift/"
local WHITE = Color3.new(1, 1, 1)
local ADD_ALPHA = 0.7 -- how much of an ADD picture's alpha is kept when it is drawn normally

local STAGES = {
	theShift = "shift",
	theShiftHarder = "shift",
	theShiftDark = "dark",
	theShiftDarkHarder = "dark",
	theShiftManifest = "manifest",
	theShiftManifestHarder = "manifest",
	theShiftScenecore = "scenecore",
}

-- the stages whose script moves the rating pop-ups up 120 px (PopUpStuff.offsets)
local POPUPS_HIGHER = { theShift = true, theShiftHarder = true, theShiftManifestHarder = true }

local CANDY_ALL = { "boyHeart", "jollyRancher", "lollipop", "packofSkittles", "popTart", "xoxoHeart" }
local CANDY_PICO = { "packofSkittles", "popTart", "lollipop", "jollyRancher" }
local ANGRY_FACES = { flabbergasted = true, mad = true, huh = true, bothered = true, scream = true }

-- CardboardEasterEgg.cardboardFell: kept across songs, like the module's static
local cardboardFell = false

local Sky = {}
Sky.__index = Sky

function Sky.wants(play: any): boolean
	return STAGES[Names.clean(play.stage.id or "")] ~= nil
end

local function findProp(stage: any, name: string): any?
	for _, p in stage.props do
		if p.propName == name or Names.clean(p.propName or "") == name then
			return p
		end
	end
	return nil
end

local function ready(path: string): boolean
	return Assets.hasData("Atlases", path) or Assets.hasData("Images", path)
end

-- FlxBackdrop: a picture repeated across the view (and down it), moving at a set speed
local function newBackdrop(layer: Instance, path: string, opts: any): any?
	if not ready(path) then
		return nil
	end
	local function make()
		local s
		if opts.anim then
			s = Sprite.atlas(layer, path, opts.label)
			s:addByPrefix("idle", opts.anim, opts.fps or 12, true)
			s:play("idle", true)
		else
			s = Sprite.image(layer, path, WHITE, Vector2.new(16, 16), opts.label)
		end
		s.scaleX, s.scaleY = opts.scale or 1, opts.scale or 1
		s:updateHitbox()
		s.zIndex = opts.z
		s.alpha = opts.alpha
		s.pixelated = opts.pixelated == true
		return s
	end
	local probe = make()
	local w = math.max(probe.frameWidth * probe.scaleX, 1)
	local h = math.max(probe.frameHeight * probe.scaleY, 1)
	if opts.anim and probe.curFrame then
		w = math.max(probe.curFrame.fw * probe.scaleX, 1)
		h = math.max(probe.curFrame.fh * probe.scaleY, 1)
	end
	-- enough copies to cover the widest view the stage's camera shows (zoomed out to minZoom)
	local viewW, viewH = GAME_W / opts.minZoom, GAME_H / opts.minZoom
	local cols = if opts.repeatX then math.ceil(viewW / w) + 1 else 1
	local rows = if opts.repeatY then math.ceil(viewH / h) + 1 else 1
	local sprites = { probe }
	for _ = 2, cols * rows do
		table.insert(sprites, make())
	end
	return {
		sprites = sprites,
		cols = cols,
		rows = rows,
		w = w,
		h = h,
		x = opts.x or 0,
		y = opts.y or 0,
		vx = opts.vx or 0,
		vy = opts.vy or 0,
		repeatX = opts.repeatX,
		repeatY = opts.repeatY,
	}
end

local function placeBackdrop(b: any, camera: any, t: number)
	local zoom = if camera and camera.zoom then camera.zoom else 1
	local sx = if camera then camera.scrollX else 0
	local sy = if camera then camera.scrollY else 0
	local ox = b.x + b.vx * t
	local oy = b.y + b.vy * t
	local left, top = ox, oy
	if b.repeatX then
		local viewL = sx + GAME_W / 2 - GAME_W / 2 / zoom
		left = viewL - ((viewL - ox) % b.w)
	end
	if b.repeatY then
		local viewT = sy + GAME_H / 2 - GAME_H / 2 / zoom
		top = viewT - ((viewT - oy) % b.h)
	end
	for i, s in b.sprites do
		local c = (i - 1) % b.cols
		local r = (i - 1) // b.cols
		s.x = left + c * b.w
		s.y = top + r * b.h
	end
end

function Sky.new(play: any): any
	local self = setmetatable({}, Sky) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.stageId = Names.clean(play.stage.id or "")
	self.kind = STAGES[self.stageId]
	self.harder = string.find(self.stageId, "Harder$") ~= nil
	self.song = Names.clean(play.songId or "")
	self.variation = Names.clean(play.variation or "default")
	self.difficulty = Names.clean(play.difficulty or "normal")
	self.backdrops = {}
	self.candies = {}
	self.time = 0
	local layer = play.gameLayer
	local minZoom = math.max((play.stage.data and play.stage.data.cameraZoom or 1) * 0.5, 0.25)

	-- the stages' own props, as the scripts set them up
	local world = findProp(play.stage, "pinkWorld")
	if self.kind == "dark" and world then
		-- AdjustColorShader brightness -80 (-100 on the harder stage), less colour
		world.color = if self.harder then Color3.fromRGB(120, 105, 130) else Color3.fromRGB(140, 125, 150)
	end
	if self.kind == "dark" or (self.kind == "shift" and self.harder) then
		for _, name in { "boyCutout", "bsideCutout" } do
			local p = findProp(play.stage, name)
			if p then
				p.color = Color3.fromRGB(200, 196, 196)
			end
		end
		for _, name in { "blurryCutout", "neoCutout" } do
			local p = findProp(play.stage, name)
			if p then
				p.color = Color3.fromRGB(232, 230, 230)
			end
		end
	end
	if self.kind == "manifest" then
		for _, name in { "gradientTop", "gradientBottom" } do
			local p = findProp(play.stage, name)
			if p then
				p.alpha = ADD_ALPHA
			end
		end
		local cross = findProp(play.stage, "crucifixBlock")
		if cross and self.harder then
			cross.alpha = if self.variation == "pico" then 0 else 1
		end
		local rocket = findProp(play.stage, "rocket")
		if rocket then
			rocket.alpha = 0
		end
	end
	-- the lyrics sign only shows in the lyrics version, which is left out
	local sign = findProp(play.stage, "lyricsSign")
	if sign then
		sign.alpha = 0
	end
	local blue = findProp(play.stage, "blueGradient")
	if blue then
		blue.alpha = ADD_ALPHA
	end
	if self.kind == "scenecore" then
		local glow = findProp(play.stage, "scenecoreGradient")
		if glow then
			glow.alpha = ADD_ALPHA
		end
	end

	-- floating hearts (seamlessHearts) and the dark stage's angry pattern (angerManaged)
	if (self.kind == "shift" and self.harder) or self.kind == "scenecore" then
		self:addBackdrop(newBackdrop(layer, DIR .. "harder/seamlessHearts", {
			z = 600,
			alpha = 0.3 * ADD_ALPHA,
			vx = 125,
			vy = 125,
			y = -500,
			repeatX = true,
			repeatY = true,
			minZoom = minZoom,
			pixelated = self.kind == "scenecore",
		}))
	end
	if self.kind == "dark" and self.harder then
		self:addBackdrop(newBackdrop(layer, DIR .. "harder/angerManaged", {
			z = 50,
			alpha = 0.25,
			vx = 75,
			vy = 75,
			y = -500,
			repeatX = true,
			repeatY = true,
			minZoom = minZoom,
			pixelated = true,
		}))
		if ready(DIR .. "harder/purpleSadnessShader") then
			local sad = Sprite.image(layer, DIR .. "harder/purpleSadnessShader", WHITE, Vector2.new(16, 16), "sad")
			sad.x, sad.y = -500, -500
			sad:updateHitbox()
			sad.scaleX, sad.scaleY = 3, 2
			sad.zIndex = 600
			sad.alpha = 0
			self.sad = sad
		end
	end

	-- the Manifest stages: two lasers swaying, a column of MANIFEST text running up the middle
	if self.kind == "manifest" then
		self.lasers = {}
		if ready(DIR .. "manifest/delusionRay") then
			for i, spec in { { 1, 15, 1 }, { 0.4, 500, ADD_ALPHA } } do
				local l = Sprite.atlas(layer, DIR .. "manifest/delusionRay", "laser")
				l:addByPrefix("idle", "gaster laser", 24, true)
				l:play("idle", true)
				l.y = -500
				l:updateHitbox()
				l.scaleX, l.scaleY = spec[1], 4
				l.zIndex = spec[2]
				l.alpha = spec[3]
				self.lasers[i] = l
			end
		end
		local wall = newBackdrop(layer, DIR .. "manifest/manifestWall", {
			anim = "manifestText",
			fps = 12,
			z = 18,
			alpha = 0.5 * ADD_ALPHA,
			vy = -2000,
			repeatY = true,
			minZoom = minZoom,
			pixelated = true,
			label = "MANIFEST",
		})
		if wall then
			wall.x = (GAME_W - wall.w) / 2
			self:addBackdrop(wall)
		end
		if self.harder then
			self:addBackdrop(newBackdrop(layer, DIR .. "manifest/giygas", {
				anim = "giygas_gif",
				fps = 12,
				z = 1,
				scale = 6,
				alpha = 0.3 * ADD_ALPHA,
				vx = 50,
				y = -500,
				repeatX = true,
				repeatY = true,
				minZoom = minZoom,
				pixelated = true,
			}))
		end
	end

	-- nene-manifest.hxc: her rocket, just behind her
	local girl = play.stage:getCharacter("girl")
	if girl and girl.charId == "nene-manifest" and ready(DIR .. "manifest/manifestRocket") then
		local r = Sprite.atlas(layer, DIR .. "manifest/manifestRocket", "rocket")
		r:addByPrefix("idle", "baby rocket0", 24, true)
		r:play("idle", true)
		r.zIndex = (girl.zIndex or 100) - 10
		self.rocket = r
	end

	-- skyanxious.hxc: the scream beam beside Sky, and the red border on the HUD
	local dad = play.stage:getCharacter("dad")
	if dad and dad.charId == "skyanxious" then
		if ready("shared/skyweek/skyScreamingFX") then
			local fx = Sprite.atlas(layer, "shared/skyweek/skyScreamingFX", "scream")
			fx:addByPrefix("scream", "screambeam", 24, true)
			fx.zIndex = (dad.zIndex or 200) + 5
			fx.visible = false
			self.screamFx = fx
		end
		if ready(DIR .. "fx/angryVignette") then
			local v = Sprite.image(play.hudLayer, DIR .. "fx/angryVignette", WHITE, Vector2.new(16, 16), "angry")
			v.flipX = true
			v.scaleX, v.scaleY = 0.7 * 3, 0.7
			v.scrollX, v.scrollY = 0, 0
			v:screenCenter()
			v.y += 20
			v.zIndex = 400
			v.alpha = 0
			self.vignette = v
		end
	end

	-- theShift*.hxc: the candy shower's glow over the HUD
	if self.kind == "shift" then
		local glowName = if self.variation == "harder" then "tacoGradient" else "lollipopGradient"
		if ready(DIR .. glowName) then
			local g = Sprite.image(play.hudLayer, DIR .. glowName, WHITE, Vector2.new(16, 16), "glow")
			g.scrollX, g.scrollY = 0, 0
			g.zIndex = 500
			g.alpha = 0
			self.candyGlow = g
		end
		self.candyKinds = if self.harder
			then (if self.variation == "pico" then CANDY_PICO else { "taco" })
			else CANDY_ALL
		self.glowTo = if self.harder then 0.2 else 0.5
	end

	-- boy-candy (bf-candy.hxc): the stick he spits out
	local boy = play.stage:getCharacter("boy")
	if boy and boy.charId == "boy-candy" and ready(DIR .. "candyStick") then
		local stick = Sprite.image(layer, DIR .. "candyStick", WHITE, Vector2.new(16, 16), "stick")
		stick.x, stick.y = 750, 838.5
		stick.zIndex = 350
		stick.visible = false
		self.stick = stick
	end

	-- manifest.hxc: the harder mix starts in the dark and fades in over twelve seconds
	if self.song == "manifest" and self.variation == "harder" then
		-- camGame.fade: over the stage only, the HUD stays in view
		local black = Sprite.solid(play.gameLayer, Color3.new(0, 0, 0), GAME_W, GAME_H, "SkyBlack")
		black.scrollX, black.scrollY = 0, 0
		black.zIndex = 1999995
		black.alpha = 0
		self.black = black
	end

	-- setupCutsceneObjects: the Pico mix's flying water and the cup that falls, placed from Pico's camera point
	if self.song == "manifest" and self.variation == "pico" then
		local boy = play.stage:getCharacter("boy")
		local px, py = 0, 0
		if boy and boy.focusPoint then
			px, py = boy:focusPoint()
		end
		if ready(DIR .. "manifest/soloCup") then
			local cup = Sprite.atlas(layer, DIR .. "manifest/soloCup", "soloCup")
			cup:addByPrefix("fall", "solo cup falling anim0", 24, false)
			cup.x, cup.y = px, py + 150
			cup.zIndex = 315
			cup.visible = false
			self.soloCup = cup
		end
		if ready(DIR .. "fx/waterFlying") then
			local w = Sprite.atlas(layer, DIR .. "fx/waterFlying", "waterFx")
			w:addByPrefix("splash", "water anim0", 24, false)
			w.x, w.y = px - 1000, py - 50
			w.zIndex = 320
			w.visible = false
			self.waterFx = w
		end
	end
	return self
end

function Sky:addBackdrop(b: any?)
	if b then
		table.insert(self.backdrops, b)
	end
end

------------------------------------------------------------------------ the candy shower

function Sky:spawnCandy()
	if #self.candies >= 100 or not self.candyKinds then
		return
	end
	local name = self.candyKinds[math.random(1, #self.candyKinds)]
	local path = DIR .. "candy/" .. name
	if not ready(path) then
		return
	end
	local c = Sprite.image(self.play.gameLayer, path, WHITE, Vector2.new(16, 16), "candy")
	local pico = self.harder and self.variation == "pico"
	local size = if pico then 0.75 + math.random() * 0.25 else 1 + math.random() * 0.5
	c.x = math.random() * (GAME_W * 2 - c.width) - 500
	c.y = c.height - (if pico then 800 else 600)
	c.scaleX, c.scaleY = size, size
	c.angle = math.random() * 360
	c.zIndex = 350
	table.insert(self.candies, { sprite = c, vy = 400 + math.random() * 300, spin = math.random() * 600 - 300 })
end

function Sky:clearCandy()
	for _, c in self.candies do
		c.sprite:destroy()
	end
	self.candies = {}
end

function Sky:setCandy(on: boolean)
	self.candyOn = on
	local g = self.candyGlow
	if g then
		self.clock:cancelTweensOf(g)
		self.clock:tweenProps(g, { alpha = if on then self.glowTo * ADD_ALPHA else 0 }, 1)
	end
end

------------------------------------------------------------------------ hooks

function Sky:prefetch() end

function Sky:reset()
	self.time = 0
	self.lastBeat = nil
	self.candyOn = false
	self.spawnTimer = 0
	self:clearCandy()
	if self.candyGlow then
		self.clock:cancelTweensOf(self.candyGlow)
		self.candyGlow.alpha = 0
	end
	if self.sad then
		self.clock:cancelTweensOf(self.sad)
		self.sad.alpha = 0
	end
	if self.vignette then
		self.vignette.alpha = 0
	end
	self.candyMode = "default"
	self.waitFor = nil
	if self.stick then
		self.stick.visible = false
	end
	self.tomato = false
	self.dadSuffix, self.boySuffix = nil, nil
	if self.black then
		-- black until the song starts; manifest.hxc's intro then fades it out (see Sky:startIntro)
		self.clock:cancelTweensOf(self.black)
		self.black.alpha = 1
		self.introPending = true
	end
	if self.introWait then
		self.introWait:cancel()
		self.introWait = nil
	end
	local play = self.play
	-- theShift.hxc, theShiftErect.hxc, theShiftManifestErect.hxc: the rating pop-ups sit higher
	if play.hud and POPUPS_HIGHER[self.stageId] then
		play.hud.popupOffsetX, play.hud.popupOffsetY = 0, -120
	end
	-- theShift.hxc: the cardboard boy stays down through Story Mode once he fell, and stands again otherwise
	if self.stageId == "theShift" then
		if not play.isStoryMode then
			cardboardFell = false
		end
		local cut = findProp(self.stage, "boyCutout")
		if cut and cut.play then
			cut:play(if cardboardFell then "fall" else "idle", true)
		end
	end
	-- sky.hxc: the girl (or Nene) bops every other beat on Sky, every beat was too fast
	if self.song == "sky" then
		local girl = self.stage:getCharacter("girl")
		if girl then
			girl.danceEvery = 2
		end
	end
end

-- manifest.hxc (manifestErectIntro): the harder mix opens on the girl, zoomed right in, and over
-- twenty seconds the camera pulls back and drops a little while the black fades out over twelve
function Sky:startIntro()
	local play = self.play
	self.clock:cancelTweensOf(self.black)
	self.clock:tweenProps(self.black, { alpha = 0 }, 12)
	local girl = self.stage:getCharacter("girl")
	if not girl then
		return
	end
	local gx, gy = girl:focusPoint()
	play:tweenCameraTo(gx, gy, 0)
	if play.zoomTween then
		play.zoomTween:cancel()
		play.zoomTween = nil
	end
	play.currentCameraZoom = 2
	self.introWait = self.clock:wait(1, function()
		self.introWait = nil
		if play.zoomTween then
			play.zoomTween:cancel()
		end
		play.zoomTween = self.clock:tween(20, play.currentCameraZoom, 0.4, Clock.Ease.quadInOut, function(z)
			play.currentCameraZoom = z
		end)
		play:tweenCameraTo(gx, gy + 200, 20, (Clock.Ease :: any).cubeInOut)
	end)
end

-- boy-candy: idles and sing poses with the candy, then the lollipop
function Sky:setCandyMode(mode: string)
	self.candyMode = mode
	local boy = self.stage:getCharacter("boy")
	if boy then
		local suffix = if mode == "default" then "" else "-" .. mode
		boy.idleSuffix = suffix
		boy.singSuffix = if suffix == "" then nil else suffix
	end
end

function Sky:beatHit(beat: number)
	-- CardboardEasterEgg: on the first stage, each beat has a 1 in 2000 chance to knock the cardboard boy over
	if self.stageId == "theShift" and not cardboardFell and math.random() < 0.0005 then
		cardboardFell = true
		local cut = findProp(self.stage, "boyCutout")
		if cut and cut.play then
			cut:play("fall", true)
		end
	end
	if self.kind == "shift" then
		if beat == 72 then
			self:setCandy(true)
		elseif beat == 136 then
			self:setCandy(false)
		end
	end
	if self.sad and self.variation == "harder" then
		if beat == 224 then
			self.clock:cancelTweensOf(self.sad)
			self.clock:tweenProps(self.sad, { alpha = 0.35 }, 5)
		elseif beat == 352 then
			self.clock:cancelTweensOf(self.sad)
			self.clock:tweenProps(self.sad, { alpha = 0 }, 5)
		end
	end
	local boy = self.stage:getCharacter("boy")
	if boy and boy.charId == "boy-candy" and self.song == "wife-forever" then
		if beat == 92 and self.variation ~= "harder" then
			self:setCandyMode("candy")
		elseif beat == 200 and self.candyMode == "candy" then
			boy:playAnimation("candyflip", true, true)
			self.waitFor = { anim = "candyflip", mode = "lollipop" }
		elseif beat == 336 and self.candyMode ~= "default" then
			boy:playAnimation("candyspit", true, true)
			Audio.playOnce("sky_boyHawk", 1)
			self.waitFor = { anim = "candyspit", mode = "default", stick = true }
		end
	end
	-- theShiftManifestErect.hxc, the Pico mix: Pico throws his cup of water at Sky
	if self.song == "manifest" and self.variation == "pico" then
		local audio = self.play.songAudio
		if beat == 148 then
			if audio then
				audio:setPlayerVolume(0)
			end
		elseif beat == 160 then
			if audio then
				audio:setOpponentVolume(0)
			end
			self:picoCupScene()
		elseif beat == 168 then
			if audio then
				audio:setPlayerVolume(1)
				audio:setOpponentVolume(1)
			end
			self.play.isInCutscene = false
		elseif beat == 292 then
			Audio.playOnce("sky_picoRaspberry", 1)
		end
	end
end

-- skymanifest-wet.hxc: once drenched, every animation but the special ones plays its "-wet" copy
-- (one that doesn't exist falls back like Bopper.correctAnimationName: "angry-wet" plays "angry")
local WET_IGNORED = { drenched = true, burning = true, falling = true, cooked = true, pressGadget = true }
function Sky:makeWet(dad: any)
	if dad.isWet ~= nil then
		dad.isWet = true
		return
	end
	local base = dad.playAnimation
	dad.isWet = true
	dad.playAnimation = function(c, name, restart, ignoreOther, reversed)
		if c.isWet and not WET_IGNORED[name] then
			return base(c, name .. "-wet", restart, ignoreOther, reversed)
		end
		return base(c, name, restart, ignoreOther, reversed)
	end
end

-- picoCupCutscene, the water outcome (the 10% boiling outcome and its gore are left out)
function Sky:picoCupScene()
	local play = self.play
	local stage = self.stage
	local boy, dad = stage:getCharacter("boy"), stage:getCharacter("dad")
	play.isInCutscene = true
	local function zoomTo(z: number, secs: number, ease: any)
		if play.zoomTween then
			play.zoomTween:cancel()
		end
		play.zoomTween = self.clock:tween(secs, play.currentCameraZoom, z, ease, function(v)
			play.currentCameraZoom = v
		end)
	end
	if boy then
		boy:playAnimation("cupThrow", false, true)
	end
	zoomTo(0.8, 0.7, Clock.Ease.quadOut)
	Audio.playOnce("sky_runYoPockets", 1)
	self.clock:wait(0.7, function()
		Audio.playOnce("sky_waterThrow", 1)
		if dad then
			local sx, sy = dad:focusPoint()
			play:tweenCameraTo(sx, sy + 120, 0.5, Clock.Ease.cubeOut)
		end
		zoomTo(0.7, 0.5, Clock.Ease.cubeOut)
		-- waterFx (ADD, 0.5) and its blurred copy (0.1): drawn normally at less alpha
		local w = self.waterFx
		if w then
			w.visible = true
			w.alpha = 0.5 * ADD_ALPHA
			w:play("splash", true)
		end
		if dad then
			dad:playAnimation("drenched", false, false)
			self:makeWet(dad)
		end
	end)
	self.clock:wait(1, function()
		Audio.playOnce("sky_waterSplat", 1)
		Audio.playOnce("sky_demonAngry", 1)
		Audio.playOnce("sky_skyYell", 1)
		zoomTo(1, 0.5, Clock.Ease.elasticOut)
		if dad then
			dad:playAnimation("angry", false, false)
		end
	end)
	self.clock:wait(1.8, function()
		Audio.playOnce("sky_flexatone", 0.71)
	end)
	self.clock:wait(1.85, function()
		local cup = self.soloCup
		if cup then
			cup.visible = true
			cup:play("fall", true)
		end
		Audio.playOnce("sky_cupHittinTheGround", 1)
	end)
	-- FlxFlicker (3 s, every 0.02 s, gone at the end): the inner call in the script is the one that runs
	self.clock:wait(2.4, function()
		self.cupFlicker = { time = 0 }
	end)
end

function Sky:onTime(beat: number, _step: number)
	if self.lastBeat == nil then
		self.lastBeat = beat
		return
	end
	while self.lastBeat < beat do
		self.lastBeat += 1
		self:beatHit(self.lastBeat)
	end
end

function Sky:playerNoteHit(_n: any) end
function Sky:playerNoteMiss(_n: any) end

-- skymanifest.hxc: on the harder mix every note Sky hits takes a little health
function Sky:opponentNoteHit(_n: any)
	local dad = self.stage:getCharacter("dad")
	if not dad or dad.charId ~= "skymanifest" or self.variation ~= "harder" then
		return
	end
	local play = self.play
	if (play.health or 0) > 0.1 then
		play.health -= if self.difficulty == "nightmare" then 0.03 else 0.02
	end
end

function Sky:songEvent(e: any)
	local v = e.value
	if type(v) ~= "table" then
		return
	end
	if e.kind == "AnimationSuffixEvent" then
		local target = Names.clean(tostring(v.target or ""))
		local slot = if target == "dad" then "dad" elseif target == "boy" then "boy" else nil
		local c = if slot then self.stage:getCharacter(slot) else nil
		if c then
			local suffix = tostring(v.suffix or "")
			if v.onIdle == true then
				c.idleSuffix = suffix
			end
			c.singSuffix = if v.onSing ~= false and suffix ~= "" then suffix else nil
		end
	elseif e.kind == "PlayAnimation" then
		local target = Names.clean(tostring(v.target or ""))
		local dad = self.stage:getCharacter("dad")
		if (target == "dad" or target == "opponent") and dad and dad.charId == "sky" then
			if v.anim == "tomatoHit" then
				-- sky.hxc: from now on every pose is the tomato one
				Audio.playOnce("sky_tomatoSplat", 1)
				self.tomato = true
			elseif v.anim == "caramelTransition" then
				self.waitForDad = "caramelTransition"
			end
		end
	end
end

function Sky:update(dt: number, songPos: number)
	self.time += dt
	for _, s in { self.soloCup, self.waterFx } do
		if s and s.visible then
			s:update(dt)
		end
	end
	local f = self.cupFlicker
	if f and self.soloCup then
		f.time += dt
		if f.time >= 3 then
			self.soloCup.visible = false
			self.cupFlicker = nil
		else
			self.soloCup.visible = math.floor(f.time / 0.02) % 2 == 1
		end
	end
	if self.introPending and not self.play.startingSong then
		self.introPending = false
		self:startIntro()
	end
	local t = math.max(songPos, 0) / 1000
	local play = self.play
	local camera = play.camGame

	for _, b in self.backdrops do
		placeBackdrop(b, camera, t)
		if b.sprites[1].addByPrefix then
			for _, s in b.sprites do
				if s.update then
					s:update(dt)
				end
			end
		end
	end

	-- candy
	if self.candyOn then
		self.spawnTimer = (self.spawnTimer or 0) + dt
		while self.spawnTimer >= 0.2 do
			self.spawnTimer -= 0.2
			self:spawnCandy()
		end
	end
	local keep = {}
	for _, c in self.candies do
		local s = c.sprite
		c.vy += 50 * dt
		s.y += c.vy * dt
		s.angle += c.spin * dt
		if s.y > GAME_H * 2 then
			s:destroy()
		else
			local fadeFrom = GAME_H - 150
			s.alpha = if s.y > fadeFrom then math.max(1 - (s.y - fadeFrom) / 300, 0) else 1
			table.insert(keep, c)
		end
	end
	self.candies = keep

	-- lasers: theShiftManifest(Erect).hxc's sine sway
	if self.lasers and #self.lasers == 2 then
		local ms = math.max(songPos, 0)
		local amp = if self.harder then 200 else 100
		local swing = math.sin(ms / 2500 * 10) * amp
		local tilt = math.sin(ms / 500) * 10
		self.lasers[1].x = 1 + swing
		self.lasers[1].angle = 1 + tilt
		self.lasers[2].x = 1600 + (1 - swing) * 2
		self.lasers[2].angle = (1 - tilt) * 2
		for _, l in self.lasers do
			l:update(dt)
		end
	end

	-- characters
	local dad = self.stage:getCharacter("dad")
	local boy = self.stage:getCharacter("boy")
	local girl = self.stage:getCharacter("girl")
	if self.waitFor and boy and (boy:getCurrentAnimation() ~= self.waitFor.anim or boy:isAnimationFinished()) then
		local w = self.waitFor
		self.waitFor = nil
		self:setCandyMode(w.mode)
		if w.stick and self.stick then
			self.stick.visible = true
		end
	end
	if dad and dad.charId == "sky" then
		if self.waitForDad and (dad:getCurrentAnimation() ~= self.waitForDad or dad:isAnimationFinished()) then
			self.waitForDad = nil
			if not self.tomato then
				dad.idleSuffix = "-caramel"
				dad.shouldAlternate = true
			end
		end
		if self.tomato and dad:getCurrentAnimation() ~= "tomatoHit" then
			dad.idleSuffix = "-tomato"
			dad.singSuffix = "-tomato"
		end
	end
	if dad and dad.charId == "skyanxious" then
		local cur = dad:getCurrentAnimation()
		if cur ~= self.dadAnim then
			self.dadAnim = cur
			if ANGRY_FACES[cur] and self.vignette then
				self.vignette.alpha = math.min(self.vignette.alpha + 0.12 * ADD_ALPHA, 1)
			end
			if self.screamFx then
				self.screamFx.visible = cur == "scream"
				if cur == "scream" then
					self.screamFx:play("scream", true)
				end
			end
		end
		if self.screamFx then
			self.screamFx.x = dad.x + 200
			self.screamFx.y = dad.y + 280
			self.screamFx:update(dt)
		end
	end
	if self.rocket and girl then
		self.rocket.x = girl.x + 24
		self.rocket.y = girl.y + 154
		self.rocket.visible = girl.visible ~= false
		self.rocket:update(dt)
	end
end

function Sky:render(camera: any)
	for _, b in self.backdrops do
		for _, s in b.sprites do
			s:render(camera)
		end
	end
	for _, c in self.candies do
		c.sprite:render(camera)
	end
	for _, l in self.lasers or {} do
		l:render(camera)
	end
	for _, s in { self.sad, self.rocket, self.screamFx, self.stick, self.soloCup, self.waterFx } do
		if s then
			s:render(camera)
		end
	end
end

function Sky:renderHud(camera: any)
	if self.candyGlow then
		self.candyGlow:render(camera)
	end
	if self.vignette then
		self.vignette:render(camera)
	end
	if self.black then
		self.black:render(nil)
	end
end

function Sky:setVisible(on: boolean)
	for _, b in self.backdrops do
		for _, s in b.sprites do
			s.gui.Visible = on and s.gui.Visible
		end
	end
	for _, s in { self.candyGlow, self.vignette, self.black } do
		if s and not on then
			s.gui.Visible = false
		end
	end
end

function Sky:destroy()
	self:clearCandy()
	for _, b in self.backdrops do
		for _, s in b.sprites do
			s:destroy()
		end
	end
	self.backdrops = {}
	for _, l in self.lasers or {} do
		l:destroy()
	end
	for _, s in { self.sad, self.rocket, self.screamFx, self.stick, self.candyGlow, self.vignette, self.black } do
		if s then
			s:destroy()
		end
	end
end

return Sky
