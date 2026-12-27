--!strict
-- Nene's character scripts, which the character files don't hold:
--   characters/nene.hxc (NeneBaseCharacter)   the A-Bot speaker she sits on: its body bops when she
--       dances, its eyes look at whoever the camera turns to, its seven bars move with the music, and
--       the stereo panel and eye whites behind it; Nene raises her knife when the player's health is low
--   characters/nene-christmas.hxc             the same
--   characters/nene-dark.hxc                  the dark A-Bot (its own picture), a blue-grey stereo and
--       eye whites
--   characters/nene-tankmen.hxc               a darker A-Bot, and the flying hearts on her combo cheer
--   characters/nene-pixel.hxc                 the pixel A-Bot (head, body, speaker, back), 6 times bigger
--   stages/props/ABotAtlasSprite.hxc, audio/visualize/ABotVis.hx
--
-- Roblox can't read a song's frequencies, so the bars follow the music's loudness (Sound.PlaybackLoudness),
-- each bar with its own reaction so they don't move as one.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local AnimateSprite = require(Funkin.Engine.AnimateSprite)
local Assets = require(Funkin.Engine.Assets)

local ABOT = "shared/characters/abot/abotSystem"
local ABOT_DARK = "shared/characters/abot/dark/abotSystem"
local EYES = "shared/characters/abot/systemEyes"
local VIZ = "shared/characters/abot/aBotViz"
local STEREO = "shared/characters/abot/stereoBG"
local HEART = "shared/characters/Nene_comboHeart"
local P_HEAD = "shared/characters/abotPixel/abotHead"
local P_BODY = "shared/characters/abotPixel/aBotPixelBody"
local P_SPEAKER = "shared/characters/abotPixel/aBotPixelSpeaker"
local P_BACK = "shared/characters/abotPixel/aBotPixelBack"
local P_VIZ = "shared/characters/abotPixel/aBotVizPixel"

-- NeneBaseCharacter.VULTURE_THRESHOLD (health runs 0 to 2)
local VULTURE_THRESHOLD = 0.25 * 2
local MIN_BLINK_DELAY, MAX_BLINK_DELAY = 3, 7

-- ABotVis: where each of the 7 bars sits, each one added to the one before
local VIZ_X = { 0, 59, 56, 66, 54, 52, 51 }
local VIZ_Y = { 0, -8, -3.5, -0.4, 0.5, 4.7, 7 }
-- the pixel bars: their pictures' widths with a 1 pixel gap, 6 times bigger
local PIXEL_SCALE = 6

-- which script each Nene runs
local KIND = {
	nene = "normal",
	["nene-christmas"] = "normal",
	["nene-dark"] = "dark",
	["nene-tankmen"] = "tankmen",
	["nene-pixel"] = "pixel",
	-- Vs Kapi (mods/kapi/scripts/characters/dpz_kapi_nene.hxc): a NeneBaseCharacter too
	dpz_kapi_nene = "normal",
	-- Sky Reborn's Wife Forever (Pico mix): Nene on her usual A-Bot speaker
	["nene-wifeforever"] = "normal",
	-- otis-speaker.hxc (Stress Pico mix): Otis sits on the same A-Bot, tinted like nene-tankmen, and
	-- shoots in time with the picospeaker chart (Play/Scripts) with a muzzle flash
	["otis-speaker"] = "otis",
}
local FLASH = "shared/characters/otis/muzzle-flashes/otis_flashes"

-- NeneState
local DEFAULT, PRE_RAISE, RAISE, READY, LOWER = 0, 1, 2, 3, 4

local Nene = {}
Nene.__index = Nene

function Nene.wants(play: any): boolean
	local girl = play.stage and play.stage:getCharacter("girl")
	return girl ~= nil and girl.charId ~= nil and KIND[girl.charId] ~= nil
end

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

function Nene.new(play: any): any
	local self = setmetatable({}, Nene)
	self.play = play
	local girl = play.stage:getCharacter("girl")
	self.girl = girl
	self.kind = KIND[girl.charId]
	self.parent = play.gameLayer
	self.state = DEFAULT
	self.blinkCountdown = MIN_BLINK_DELAY
	self.animationFinished = false
	self.setUp = false
	self.levels = { 0, 0, 0, 0, 0, 0, 0 }
	self.vizShown = false

	if self.kind == "pixel" then
		self:makePixel()
	else
		self:makeAbot()
	end

	local nene = self
	if self.kind == "otis" then
		-- OtisSpeakerCharacter.dance: his own dance, and the A-Bot bops from frame 1
		local dance0 = girl.dance
		girl.dance = function(c: any, force: boolean?)
			dance0(c, force)
			if nene.abot then
				nene.abot:play("bop", true, false, 1)
			end
		end
		-- playPicoAnimation: the flash that goes with each of the four shots
		if Assets.hasData("Atlases", FLASH) then
			local f = Sprite.atlas(self.parent, FLASH, "otisFlash")
			f:addByPrefix("shoot1", "shoot back0", 24, false)
			f:addByPrefix("shoot2", "shoot back low0", 24, false)
			f:addByPrefix("shoot3", "shoot forward0", 24, false)
			f:addByPrefix("shoot4", "shoot forward low0", 24, false)
			f.visible = false
			self.flash = f
		end
		local FLASH_AT = { { 950, 0 }, { 950, -50 }, { -350, -50 }, { -350, -100 } }
		local play0 = girl.playAnimation
		girl.playAnimation = function(
			c: any,
			name: string,
			restart: boolean?,
			ignoreOther: boolean?,
			reversed: boolean?
		)
			play0(c, name, restart, ignoreOther, reversed)
			local n = tonumber(string.match(name, "^shoot(%d)$"))
			local fl = nene.flash
			if n and fl and FLASH_AT[n] then
				fl.x, fl.y = c.x + FLASH_AT[n][1], c.y + FLASH_AT[n][2]
				fl.zIndex = (c.zIndex or 100) - 1
				fl.visible = true
				fl:play("shoot" .. n, true)
			end
		end
		return self
	end
	-- NeneBaseCharacter.dance / NenePixelCharacter.dance take the place of the usual dance
	girl.dance = function(c: any, force: boolean?)
		nene:dance(c, force == true)
	end
	-- nene-tankmen.hxc: the hearts fly out with her 50 combo cheer
	if self.heart then
		local play0 = girl.playAnimation
		girl.playAnimation = function(c: any, name: string, restart: boolean?, ignoreOther: boolean?)
			play0(c, name, restart, ignoreOther)
			if name == "combo50" and nene.heart then
				nene.heart.visible = true
				nene.heart:play("idle", true)
			end
		end
	end
	return self
end

------------------------------------------------------------------------ pictures

function Nene:makeAbot()
	local parent = self.parent
	local dark = self.kind == "dark"
	-- stereoBG
	if Assets.hasData("Images", STEREO) then
		self.stereo = Sprite.image(parent, STEREO, rgb(40, 40, 40))
		if dark then
			self.stereo.color = rgb(0x61, 0x67, 0x85)
		end
	end
	-- eyeWhites: a 160x60 white box behind the eyes
	-- (nene-dark.hxc set_alpha: white blended to 0x6F96CE by Nene's alpha, which stays 1 while she's dark)
	local white = if dark then rgb(0x6F, 0x96, 0xCE) else Color3.new(1, 1, 1)
	self.eyeWhites = Sprite.solid(parent, white, 160, 60, "ABotEyeWhites")
	-- the pupils (systemEyes): held still until the camera moves
	if Assets.hasData("Animate", EYES) then
		local p = AnimateSprite.new(parent, EYES)
		p:addByTimeline("eyes", 24, false)
		p:play("eyes", true)
		p:pause()
		self.pupil = p
		self.pupilState = "right"
	end
	-- the A-Bot (ABotAtlasSprite): its whole timeline is one bop
	local abotPath = if dark and Assets.hasData("Animate", ABOT_DARK) then ABOT_DARK else ABOT
	if Assets.hasData("Animate", abotPath) then
		local a = AnimateSprite.new(parent, abotPath)
		a:addByTimeline("bop", 24, false)
		a:play("bop", true)
		a:pause()
		self.abot = a
	end
	-- the music bars (ABotVis), hidden until the song starts
	if Assets.hasData("Atlases", VIZ) then
		self.bars = {}
		for i = 1, 7 do
			local b = Sprite.atlas(parent, VIZ, "viz" .. i)
			b:addByPrefix("VIZ", "viz" .. i .. "0", 0, false)
			b:play("VIZ", true)
			b.paused = true
			self.bars[i] = b
		end
	end
	-- nene-dark.hxc / nene-tankmen.hxc colour shaders, drawn as a tint
	local tint: Color3? = nil
	local vizTint: Color3? = nil
	if dark then
		vizTint = rgb(150, 160, 190) -- AdjustColor brightness -12, hue -26, saturation -45
	elseif self.kind == "tankmen" or self.kind == "otis" then
		tint = rgb(150, 135, 140) -- AdjustColor hue -40, saturation -20, brightness -40, contrast -25
		vizTint = rgb(215, 200, 205) -- brightness -12, hue -30, saturation -10
	end
	if tint then
		for _, s in { self.stereo, self.pupil, self.abot } do
			if s then
				s.color = tint
			end
		end
	end
	if vizTint and self.bars then
		for _, b in self.bars do
			b.color = vizTint
		end
	end
	if self.kind == "tankmen" and Assets.hasData("Atlases", HEART) then
		local h = Sprite.atlas(parent, HEART, "hearts")
		h:addByPrefix("idle", "hearts aflutter", 24, false)
		h.color = tint or Color3.new(1, 1, 1)
		h.visible = false
		h.onFinish = function()
			h.visible = false
		end
		self.heart = h
	end
end

function Nene:makePixel()
	local parent = self.parent
	local function sheet(path: string, label: string): any?
		if not Assets.hasData("Atlases", path) then
			return nil
		end
		local s = Sprite.atlas(parent, path, label)
		s.scaleX, s.scaleY = PIXEL_SCALE, PIXEL_SCALE
		s.pixelated = true
		return s
	end
	local head = sheet(P_HEAD, "abotHead")
	if head then
		head:addByPrefix("toleft", "toleft0", 24, false)
		head:addByPrefix("toright", "toright0", 24, false)
		head:play("toright", true)
		head:_setFrame(head.animations.toright.frames[#head.animations.toright.frames])
		head.finished = true
		local nene = self
		head.onFinish = function(name: string)
			if name == "toleft" then
				nene.pupilState = "left"
			elseif name == "toright" then
				nene.pupilState = "right"
			end
		end
		self.head = head
	end
	self.pupilState = "right"
	local body = sheet(P_BODY, "aBotPixelBody")
	if body then
		body:addByPrefix("danceLeft", "danceLeft", 24, false)
		body:addByPrefix("danceRight", "danceRight", 24, false)
		body:addByPrefix("lowerKnife", "return", 24, false)
		body:play("danceLeft", true)
		self.abot = body
	end
	local speaker = sheet(P_SPEAKER, "aBotPixelSpeaker")
	if speaker then
		speaker:addByPrefix("danceLeft", "danceLeft", 24, false)
		speaker:play("danceLeft", true)
		self.speaker = speaker
	end
	if Assets.hasData("Images", P_BACK) then
		local back = Sprite.image(parent, P_BACK, rgb(40, 40, 40))
		back.scaleX, back.scaleY = 6.1, 6
		back.pixelated = true
		self.back = back
	end
	if Assets.hasData("Atlases", P_VIZ) then
		self.bars = {}
		for i = 1, 7 do
			local b = Sprite.atlas(parent, P_VIZ, "viz" .. i)
			b:addByPrefix("VIZ", "viz" .. i .. "0", 0, false)
			b:play("VIZ", true)
			b.paused = true
			b.scaleX, b.scaleY = PIXEL_SCALE, PIXEL_SCALE
			b.pixelated = true
			self.bars[i] = b
		end
	end
end

-- NeneBaseCharacter.setupAbot / NenePixelCharacter.onUpdate's first pass: placed by Nene, once
function Nene:setup()
	local girl = self.girl
	local gx, gy = girl.x, girl.y
	local sc = girl.scale or 1
	local off = girl.globalOffsets or { 0, 0 }
	local z = girl.zIndex or 100
	if self.kind == "pixel" then
		local ax = gx + 296 + off[1] * sc
		local ay = gy + 430 + off[2] * sc
		if self.abot then
			self.abot.x, self.abot.y, self.abot.zIndex = ax, ay, z - 10
		end
		if self.back then
			self.back.x, self.back.y, self.back.zIndex = ax - 55, ay, z - 12
		end
		if self.speaker then
			self.speaker.x, self.speaker.y, self.speaker.zIndex = ax - 78, ay + 9, z - 13
		end
		if self.head then
			self.head.x, self.head.y, self.head.zIndex = ax - 325, ay + 72, z - 14
		end
		if self.bars then
			local vx, vy = ax - 162, ay + 16
			local x = 0
			for i, b in self.bars do
				b.x, b.y, b.zIndex = vx + x, vy, z - 11
				x += ((b.frameWidth or 8) + 1) * PIXEL_SCALE
			end
		end
	else
		-- otis-speaker.hxc setupAbot: x + 170, y + 455; NeneBaseCharacter: x - 95, y + 384
		local otis = self.kind == "otis"
		local ax = gx + (if otis then 170 else -95) + off[1] * sc
		local ay = gy + (if otis then 455 else 384) + off[2] * sc
		local az = z - 10
		if self.abot then
			self.abot.x, self.abot.y, self.abot.zIndex = ax, ay, az
		end
		if self.bars then
			local vx, vy = ax + 207, ay + 84
			local sx, sy = 0, 0
			for i, b in self.bars do
				sx += VIZ_X[i]
				sy += VIZ_Y[i]
				b.x, b.y, b.zIndex = vx + sx, vy + sy, az - 1
			end
		end
		self.eyeWhites.x, self.eyeWhites.y, self.eyeWhites.zIndex = ax + 40, ay + 250, az - 10
		if self.pupil then
			self.pupil.x, self.pupil.y, self.pupil.zIndex = ax + 50, ay + 238, az - 5
		end
		if self.stereo then
			self.stereo.x, self.stereo.y, self.stereo.zIndex = ax + 150, ay + 30, az - 8
		end
		if self.heart then
			self.heart.x, self.heart.y, self.heart.zIndex = gx + 174.5, gy - 66, z + 1
		end
	end
	self.setUp = true
end

------------------------------------------------------------------------ dancing and the knife

function Nene:dance(girl: any, force: boolean)
	if girl.isDead then
		return
	end
	local pixel = self.kind == "pixel"
	if pixel then
		if self.speaker then
			self.speaker:play("danceLeft", true)
		end
	elseif self.abot then
		self.abot:play("bop", true, false, 1)
	end
	local state = self.state
	if state == DEFAULT then
		local name = if girl.hasDanced then "danceRight" else "danceLeft"
		girl:playAnimation(name, pixel or force)
		if pixel and self.abot then
			self.abot:play(name, true)
		end
		girl.hasDanced = not girl.hasDanced
	elseif state == PRE_RAISE then
		girl:playAnimation("danceLeft", false)
		girl.hasDanced = false
	elseif state == READY then
		if self.blinkCountdown == 0 then
			girl:playAnimation(if pixel then "idleKnifeBlink" else "idleKnife", false)
			self.blinkCountdown = math.random(MIN_BLINK_DELAY, MAX_BLINK_DELAY)
		else
			self.blinkCountdown -= 1
		end
	elseif state == LOWER and not pixel then
		if girl:getCurrentAnimation() ~= "lowerKnife" then
			girl:playAnimation("lowerKnife")
		end
	end
end

-- shouldTransitionState: not while Pico is in his Blazin fight
function Nene:shouldTransition(): boolean
	if self.kind == "otis" then
		return false
	end
	local boy = self.play.stage:getCharacter("boy")
	return not (boy and boy.charId == "pico-blazin")
end

function Nene:transition()
	local girl = self.girl
	local health = self.play.health or 1
	local pixel = self.kind == "pixel"
	local state = self.state
	if state == DEFAULT then
		if health <= VULTURE_THRESHOLD then
			self.state = PRE_RAISE
		end
	elseif state == PRE_RAISE then
		if health > VULTURE_THRESHOLD then
			self.state = DEFAULT
		elseif self.animationFinished then
			self.state = RAISE
			girl:playAnimation("raiseKnife")
			self.animationFinished = false
		end
	elseif state == RAISE then
		if self.animationFinished then
			self.state = READY
			self.animationFinished = false
		end
	elseif state == READY then
		if health > VULTURE_THRESHOLD then
			self.state = LOWER
			if pixel then
				girl:playAnimation("lowerKnife")
			end
		elseif pixel and self.animationFinished then
			girl:playAnimation("idleKnife")
			self.animationFinished = false
		end
	elseif state == LOWER then
		if self.animationFinished then
			self.state = DEFAULT
			self.animationFinished = false
		end
	else
		self.state = DEFAULT
	end
end

------------------------------------------------------------------------ the eyes

function Nene:movePupilsLeft()
	if self.kind == "pixel" then
		if self.pupilState ~= "left" and self.head then
			self.head:play("toleft", true)
		end
		return
	end
	if self.pupil then
		self.pupil:play("eyes", true, false, 0)
		self.pupilStop16 = true
	end
end

function Nene:movePupilsRight()
	if self.kind == "pixel" then
		if self.pupilState ~= "right" and self.head then
			self.head:play("toright", true)
		end
		return
	end
	if self.pupil then
		self.pupil:play("eyes", true, false, 17)
		self.pupilStop16 = false
	end
end

function Nene:songEvent(e: any)
	if e.kind ~= "FocusCamera" then
		return
	end
	local v = e.value
	local char = if type(v) == "number" then v elseif type(v) == "table" then tonumber(v.char) else nil
	if char == 0 then
		self:movePupilsRight()
	elseif char == 1 then
		self:movePupilsLeft()
	end
end

-- moveByNoteKind: Weekend 1's can and gun notes turn her eyes too
function Nene:noteKind(n: any)
	if self.kind == "pixel" then
		return
	end
	local kind = n.noteData and n.noteData.kind
	if kind == "weekend-1-lightcan" then
		self:movePupilsLeft()
	elseif kind == "weekend-1-cockgun" then
		self:movePupilsRight()
	end
end

------------------------------------------------------------------------ every frame

function Nene:update(dt: number, songPos: number)
	local girl = self.girl
	if not self.setUp then
		self:setup()
	end

	-- the knife: animation ends and frames move the state machine on
	local cur = girl:getCurrentAnimation()
	local part = girl.curPart
	if self.state == PRE_RAISE and cur == "danceLeft" and part and part.getCurFrame and part:getCurFrame() >= 13 then
		self.animationFinished = true
		self:transition()
	end
	local finishedNow = girl:isAnimationFinished()
	if finishedNow and not self.wasFinished then
		local s = self.state
		if s == RAISE or s == LOWER or (s == READY and self.kind == "pixel") then
			self.animationFinished = true
			self:transition()
		end
	end
	self.wasFinished = finishedNow
	if self:shouldTransition() then
		self:transition()
	end

	-- the A-Bot's pictures
	for _, s in { self.abot, self.speaker, self.head, self.heart } do
		if s then
			s:update(dt)
		end
	end
	local fl = self.flash
	if fl and fl.visible then
		fl:update(dt)
		-- updateMuzzle: shown until its animation ends (ADD for the first two frames: drawn normally)
		if fl.finished then
			fl.visible = false
		end
	end
	local p = self.pupil
	if p then
		p:update(dt)
		if not p.paused and not p.finished then
			local f = p:getCurFrame()
			if self.pupilStop16 and f >= 16 then
				self.pupilStop16 = false
				p:setCurFrame(16)
				p:pause()
			elseif self.pupilState == "right" and f >= 17 then
				self.pupilState = "left"
				p:pause()
			elseif self.pupilState == "left" and f >= 30 then
				self.pupilState = "right"
				p:pause()
			end
		end
	end

	-- the bars: hidden until the song starts, then up and down with the music
	if not self.vizShown and songPos >= 0 then
		self.vizShown = true
	end
	local bars = self.bars
	if bars then
		local loud = 0
		local audio = self.play.songAudio
		local snd = audio and audio.inst
		if snd and snd.IsPlaying then
			local ok, v = pcall(function()
				return snd.PlaybackLoudness
			end)
			if ok and type(v) == "number" then
				loud = math.clamp(v / 500, 0, 1)
			end
		end
		self.t = (self.t or 0) + dt
		for i, b in bars do
			-- each bar reacts a little differently, low bars slower and higher, high bars quicker
			local wobble = 0.75 + 0.25 * math.sin(self.t * (5 + i * 2.3) + i * 1.7)
			local target = loud * wobble * (1.15 - i * 0.05)
			local rate = if target > self.levels[i] then 30 else 8 + i
			self.levels[i] += (target - self.levels[i]) * math.min(1, dt * rate)
			local anim = b.curAnim
			if anim then
				-- ABotVis: frame 5 is an empty bar, 0 a full one
				local frame = 5 - math.clamp(math.round(self.levels[i] * 5), 0, 5)
				local k = math.clamp(frame + 1, 1, #anim.frames)
				if anim.frames[k] and b.animIndex ~= k then
					b.animIndex = k
					b:_setFrame(anim.frames[k])
				end
			end
		end
	end
end

function Nene:render(camera: any)
	local girl = self.girl
	local shown = girl.visible ~= false
	local alpha = girl.alpha or 1
	for _, s in { self.back, self.speaker, self.head, self.stereo, self.eyeWhites, self.pupil, self.abot } do
		if s then
			s.visible = shown
			local a = s.alpha
			s.alpha = a * alpha
			s:render(camera)
			s.alpha = a
		end
	end
	if self.bars then
		for _, b in self.bars do
			b.visible = shown and self.vizShown
			b:render(camera)
		end
	end
	if self.heart then
		self.heart:render(camera)
	end
	if self.flash then
		self.flash:render(camera)
	end
end

function Nene:setVisible(on: boolean)
	for _, s in
		{
			self.back,
			self.speaker,
			self.head,
			self.stereo,
			self.eyeWhites,
			self.pupil,
			self.abot,
			self.heart,
			self.flash,
		}
	do
		if s and s.gui then
			s.gui.Visible = on and s.visible
		end
	end
	if self.bars then
		for _, b in self.bars do
			if b.gui then
				b.gui.Visible = on and b.visible
			end
		end
	end
end

-- a restart: the knife comes down and the bars hide until the song starts again
function Nene:reset()
	self.state = DEFAULT
	self.animationFinished = false
	self.vizShown = false
	self.levels = { 0, 0, 0, 0, 0, 0, 0 }
end

function Nene:destroy()
	for _, s in
		{
			self.back,
			self.speaker,
			self.head,
			self.stereo,
			self.eyeWhites,
			self.pupil,
			self.abot,
			self.heart,
			self.flash,
		}
	do
		if s then
			s:destroy()
		end
	end
	if self.bars then
		for _, b in self.bars do
			b:destroy()
		end
	end
end

return Nene
