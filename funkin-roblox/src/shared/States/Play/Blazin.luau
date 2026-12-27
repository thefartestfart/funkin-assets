--!strict
-- Weekend 1's Blazin fight (assets/scripts), rewritten by hand:
--   songs/blazin.hxc                 Darnell's arrows are hidden and Pico's sit in the middle
--   stages/phillyBlazin.hxc          the blurred street: the sky scrolling past, the camera fixed on
--                                    the fight (fading in from black), and the lightning now and then
--                                    (the flash, a bolt, thunder, everyone lit up for a moment)
--   characters/pico-blazin.hxc,      every note is a move in the fight: punches, blocks, dodges, hits,
--   characters/darnell-blazin.hxc    uppercuts and taunts, chosen by the note's kind for both of them,
--                                    whoever hits it, and the one throwing the punch comes to the front
--                                    the rain: rain.frag's four layers of falling streaks, drawn as tiled
--                                    pale streaks (the shader's bending of what's behind each drop can't be
--                                    done here), slowing down and speeding up on each hit as in the original
-- Left out: the ending cutscene (story mode only), and the exact added and multiplied blending of the
-- lightning flash (drawn with plain see-through layers instead).

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Strumline = require(script.Parent.Strumline)

local GAME_W, GAME_H = 1280, 720
local SKY = "weekend1/phillyBlazin/skyBlur"
-- the rain (shaders/rain.frag through RuntimeRainShader): one tile of its streaks, made from the
-- shader's own drop shape at its first layer's size (1 px = 3 stage px; see tools/make_blazin_rain.py)
local RAIN = "weekend1/phillyBlazin/rain"
local RAIN_TILE_W, RAIN_TILE_H = 1152, 2400 -- stage px at layer scale 1
local RAIN_LAYERS = { 1.0, 1.8, 2.6, 4.8 } -- rain.frag's four layer scales
local RAIN_STRENGTH = 0.28 -- how light the nearest layer's streaks are drawn (the shader adds a little light
-- along each drop and bends what's behind it; here a pale streak stands in for both)
local RAIN_COLOR = Color3.fromRGB(0xCC, 0xD6, 0xF2) -- white leaning to the shader's 0x6680cc

local LIGHT = Color3.fromRGB(0xDE, 0xDE, 0xDE)
local GIRL_LIGHT = Color3.fromRGB(0x88, 0x88, 0x88)
local STRUCK = Color3.fromRGB(0x60, 0x60, 0x60)
local LIGHTNING_FULL_DURATION = 1.5
local LIGHTNING_FADE_DURATION = 0.3
-- stage units each character is moved by (see Blazin.new)
local BLAZIN_NUDGE = {
	pico = { 217, -115 },
	darnell = { 0, -27 },
	nene = { 0, 99 },
}

local Blazin = {}
Blazin.__index = Blazin

local function findProp(stage: any, name: string): any?
	for _, p in stage.props do
		if p.propName == name then
			return p
		end
	end
	return nil
end

local function startsWith(s: string, p: string): boolean
	return string.sub(s, 1, #p) == p
end

function Blazin.wants(play: any): boolean
	return play.stage ~= nil and play.stage.id == "phillyBlazin"
end

function Blazin.new(play: any, nene: any?): any
	local self = setmetatable({}, Blazin)
	self.play = play
	self.nene = nene
	local stage = play.stage
	self.stage = stage
	self.parent = play.gameLayer
	self.skyAdditive = findProp(stage, "skyAdditive")
	self.lightning = findProp(stage, "lightning")
	self.foregroundMultiply = findProp(stage, "foregroundMultiply")
	self.additionalLighten = findProp(stage, "additionalLighten")
	-- the multiplied street darkens itself; a mid grey copy of it darkens it about as much
	if self.foregroundMultiply then
		self.foregroundMultiply.color = Color3.fromRGB(0x80, 0x80, 0x80)
	end
	-- the scrolling sky: a 4000 px wide strip of skyBlur tiles at (-700, -120), not scrolling with
	-- the camera, sliding left 35 px a second
	if Assets.hasData("Images", SKY) then
		self.sky = {}
		for i = 1, 4 do
			local t = Sprite.image(self.parent, SKY, Color3.new(0, 0, 0))
			t.scrollX, t.scrollY = 0, 0
			t.zIndex = 10
			t.originX, t.originY = 0, 0
			self.sky[i] = t
		end
		self.skyScroll = 0
	end
	self:makeRain()
	-- the fight itself: only in Blazin, with its own two characters
	local boy, dad = stage:getCharacter("boy"), stage:getCharacter("dad")
	self.fight = not play.customVersus
		and play.songId == "blazin"
		and boy ~= nil
		and boy.charId == "pico-blazin"
		and dad ~= nil
		and dad.charId == "darnell-blazin"
	if self.fight then
		self.pico, self.darnell = boy, dad
		for _, c in { boy, dad } do
			c.danceEvery = 0
			c.scriptedHits = true
		end
		-- the one moved to the front last stays in front of the other when both are at the same depth
		self.depthOrder = { boy, dad }
	end
	-- Where the three stand, matched to the original game's video of this song: the atlas boxes
	-- flixel-animate works out for these characters aren't the boxes of what they draw (Pico's
	-- death animation has a wide blur in it), so the same numbers put them elsewhere here. Moved
	-- without moving the camera, which stays on Nene's point as the stage script sets it.
	local girl = stage:getCharacter("girl")
	for _, nudge in
		{
			{ self.fight and boy or nil, BLAZIN_NUDGE.pico },
			{ self.fight and dad or nil, BLAZIN_NUDGE.darnell },
			{ if girl and girl.charId == "nene" then girl else nil, BLAZIN_NUDGE.nene },
		}
	do
		local c, d = nudge[1], nudge[2]
		if c then
			c.x += d[1]
			c.y += d[2]
			if c.originalX then
				c.originalX += d[1]
				c.originalY += d[2]
			end
			c:focusSet()
		end
	end
	return self
end

-- PhillyBlazinStage's rain: four layers of streaks over everything the stage camera draws (not the
-- HUD), each tiled and sliding down. rain.frag moves its layer i by time * 18000 / scale^2 stage px a
-- second; its clock runs at rainTimeScale, which eases towards 0.02 and gets 0.7 more on every hit
function Blazin:makeRain()
	if not Assets.hasData("Images", RAIN) then
		return
	end
	local data = Assets.getImage(RAIN)
	local tile = data and data.tiles and data.tiles[1]
	local id = tile and Assets.imageId(tile.key)
	if not id then
		Assets.expectMissing(RAIN)
		return
	end
	local frame = Instance.new("Frame")
	frame.Name = "BlazinRain"
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	frame.ClipsDescendants = true
	frame.ZIndex = 99999
	frame.Parent = self.parent
	self.rainFrame = frame
	self.rain = {}
	for i, scale in RAIN_LAYERS do
		local label = Instance.new("ImageLabel")
		label.Name = "Layer" .. i
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.Image = id
		label.ImageColor3 = RAIN_COLOR
		label.ImageTransparency = 1 - math.min(1, RAIN_STRENGTH / scale)
		label.ScaleType = Enum.ScaleType.Tile
		label.ZIndex = 99999 + i
		label.Parent = frame
		-- each layer starts somewhere else in the pattern (the shader adds 500 per layer)
		table.insert(self.rain, { label = label, scale = scale, y = (i - 1) * 977, x = (i - 1) * 613, w = 0, h = 0 })
	end
	self.rainTime = 0
	self.rainTimeScale = 1
end

function Blazin:updateRain(dt: number)
	if not self.rain then
		return
	end
	-- MathUtil.smoothLerpPrecision(rainTimeScale, 0.02, elapsed, 1.535)
	self.rainTimeScale = 0.02 + (self.rainTimeScale - 0.02) * math.pow(0.01, dt / 1.535)
	local t = dt * self.rainTimeScale
	for _, l in self.rain do
		l.y += t * 18000 / (l.scale * l.scale)
	end
end

function Blazin:renderRain(camera: any)
	if not self.rain then
		return
	end
	local zoom = camera and camera.zoom or 1
	local sx, sy = 0, 0
	if camera then
		sx, sy = camera.scrollX or 0, camera.scrollY or 0
	end
	for _, l in self.rain do
		-- the streaks belong to the stage: the tile on screen is the stage-size tile times the zoom
		local tw = RAIN_TILE_W / l.scale * zoom
		local th = RAIN_TILE_H / l.scale * zoom
		-- where the pattern sits on screen: it falls (l.y) and stays put in the stage as the camera moves
		local dx = ((l.x - sx) * zoom) % tw
		local dy = ((l.y - sy) * zoom) % th
		if tw ~= l.w or th ~= l.h then
			l.w, l.h = tw, th
			Sprite.put(l.label, "Size", UDim2.fromScale((GAME_W + tw) / GAME_W, (GAME_H + th) / GAME_H))
			Sprite.put(l.label, "TileSize", UDim2.fromScale(tw / (GAME_W + tw), th / (GAME_H + th)))
		end
		Sprite.put(l.label, "Position", UDim2.fromScale((dx - tw) / GAME_W, (dy - th) / GAME_H))
	end
end

function Blazin:prefetch()
	for i = 1, 3 do
		Assets.prefetch("Sounds", "w1_Lightning" .. i)
	end
end

-- onCreate / onSongRetry
function Blazin:reset()
	self.cameraInitialized = false
	self.lightningTimer = 3
	self.lightningActive = true
	self:cleanupLightning()
	if self.fight then
		self.picoUppercutBlocked = false
		self.darnellUppercutBlocked = false
		-- Darnell's punches swap hands from the other side than the script's starting value gives:
		-- the original game's video of this song has his first punch on "2" (and every one after
		-- it the other way round from a fresh count), so his count starts one ahead here
		self.picoAlternate, self.darnellAlternate = false, true
		self.depthOrder = { self.pico, self.darnell }
		self.pico.logicalZ, self.darnell.logicalZ = 2000, 3000
		self:applyDepth()
		self.pico:playAnimation("idle", true)
		self.darnell:playAnimation("idle", true)
	end
	if self.fade then
		self.fade:destroy()
		self.fade = nil
	end
end

-- PhillyBlazinStage.initializeCamera, the first frame: the camera on Nene (50 right, 90 up),
-- the game fading in from black over 1.5 s, and the rating popups moved over to the right
function Blazin:initializeCamera()
	local play = self.play
	local girl = self.stage:getCharacter("girl")
	if girl and girl.focusPoint then
		local x, y = girl:focusPoint()
		play.camGame:follow(x + 50, y - 90)
		play.camGame:snapToTarget()
	end
	if play.hud and not play.customVersus then
		play.hud.popupOffsetX, play.hud.popupOffsetY = 480, -50
	end
	local boy, dad = self.stage:getCharacter("boy"), self.stage:getCharacter("dad")
	for _, c in { boy, dad } do
		if c then
			c.color = LIGHT
		end
	end
	if girl then
		girl.color = GIRL_LIGHT
	end
	self:tintSpeaker(GIRL_LIGHT)
	local fade = Sprite.solid(self.parent, Color3.new(0, 0, 0), GAME_W * 3, GAME_H * 3, "BlazinFadeIn")
	fade.scrollX, fade.scrollY = 0, 0
	fade.x, fade.y = -GAME_W, -GAME_H
	fade.zIndex = 100000
	self.fade = fade
	self.fadeTime = 0
	-- blazin.hxc: Darnell's arrows go, Pico's go to the middle
	if self.fight then
		play.opponentStrumline.hidden = true
		local p = play.playerStrumline
		p:setPosition(GAME_W / 2 - 2 * Strumline.NOTE_SPACING, p.y)
	end
end

-- ABotSpeaker.color: the whole speaker takes the tint
function Blazin:tintSpeaker(c: Color3)
	local nene = self.nene
	if not nene then
		return
	end
	for _, s in { nene.stereo, nene.pupil, nene.abot } do
		if s then
			s.color = c
		end
	end
	if nene.bars then
		for _, b in nene.bars do
			b.color = c
		end
	end
end

------------------------------------------------------------------------ the lightning

function Blazin:applyLightning()
	local clock = self.play.clock
	local sky, bolt, fg, lighten = self.skyAdditive, self.lightning, self.foregroundMultiply, self.additionalLighten
	-- the sky lit up (an added copy of itself in the original; here a faint copy over it)
	if sky then
		clock:cancelTweensOf(sky)
		sky.visible = true
		sky.alpha = 0.7 * 0.35
		clock:tweenProps(sky, { alpha = 0 }, LIGHTNING_FULL_DURATION, nil, function()
			self:cleanupLightning()
		end)
	end
	if fg then
		clock:cancelTweensOf(fg)
		fg.visible = true
		fg.alpha = 0.64
		clock:tweenProps(fg, { alpha = 0 }, LIGHTNING_FULL_DURATION)
	end
	-- a white flash added over everything: plain white at the same strength is close over the dark
	if lighten then
		clock:cancelTweensOf(lighten)
		lighten.visible = true
		lighten.alpha = 0.3
		clock:tweenProps(lighten, { alpha = 0 }, LIGHTNING_FADE_DURATION)
	end
	if bolt then
		bolt.visible = true
		if bolt.hasAnimation and bolt:hasAnimation("strike") then
			bolt:play("strike", true)
		end
		if math.random() < 0.65 then
			bolt.x = math.random(-250, 280)
		else
			bolt.x = math.random(780, 900)
		end
	end
	local stage = self.stage
	for _, slot in { "boy", "dad" } do
		local c = stage:getCharacter(slot)
		if c then
			clock:cancelTweensOf(c)
			clock:tweenColor(c, LIGHTNING_FADE_DURATION, STRUCK, LIGHT)
		end
	end
	local girl = stage:getCharacter("girl")
	if girl then
		clock:cancelTweensOf(girl)
		clock:tweenColor(girl, LIGHTNING_FADE_DURATION, STRUCK, GIRL_LIGHT)
	end
	Audio.playOnce("w1_Lightning" .. math.random(1, 3), 1)
end

function Blazin:cleanupLightning()
	for _, p in { self.skyAdditive, self.foregroundMultiply, self.additionalLighten, self.lightning } do
		if p then
			p.visible = false
		end
	end
end

------------------------------------------------------------------------ the fight

-- moveToBack / moveToFront: Pico and Darnell trade places in front of each other. Flixel sorts
-- by zIndex keeping the old order for equal ones, so at the same depth whoever was in front stays there.
function Blazin:applyDepth()
	local order = self.depthOrder
	order[1].zIndex = order[1].logicalZ
	order[2].zIndex = math.max(order[2].logicalZ, order[1].zIndex + 1)
end

function Blazin:moveTo(c: any, z: number)
	c.logicalZ = z
	local order = self.depthOrder
	local other = if order[1] == c then order[2] else order[1]
	if other.logicalZ < z then
		self.depthOrder = { other, c }
	elseif other.logicalZ > z then
		self.depthOrder = { c, other }
	end
	self:applyDepth()
end

function Blazin:act(c: any, name: string, restart: boolean, front: boolean, reversed: boolean?)
	c.canPlayOtherAnims = true
	c:playAnimation(name, restart, false, reversed)
	c.holdTimer = 0
	self:moveTo(c, if front then 3000 else 2000)
end

function Blazin:shake(intensity: number, duration: number)
	self.play.camGame:shake(intensity, duration)
end

-- doAlternate: punches swap hands, "1" then "2"
function Blazin:punch(c: any, height: string)
	local key = if c == self.pico then "picoAlternate" else "darnellAlternate"
	self[key] = not self[key]
	self:act(c, "punch" .. height .. (if self[key] then "1" else "2"), true, true)
end

-- the shared animations
function Blazin:hitAnim(c: any, height: string)
	self:act(c, "hit" .. height, true, false, height == "Spin" and c == self.pico)
	self:shake(0.0025, 0.15)
end

function Blazin:block(c: any)
	self:act(c, "block", true, false)
	self:shake(0.002, 0.1)
end

function Blazin:idle(c: any)
	self:act(c, "idle", false, false)
end

function Blazin:uppercutHit(c: any)
	self:act(c, "uppercutHit", true, false)
	if c == self.pico then
		self:shake(0.005, 0.25)
	end
end

local function isPoor(n: any): boolean
	return n.judgement == "bad" or n.judgement == "meh" or n.judgement == "shit"
end

function Blazin:lowHealth(): boolean
	return self.play.health <= 0.30 * 2.0
end

-- darnell-blazin.hxc onNoteHit (the scripts hear about a hit Darnell first, then Pico)
function Blazin:darnellHit(n: any, kind: string)
	local d = self.darnell
	if isPoor(n) and self:lowHealth() and math.random() < 0.3 then
		self:act(d, "uppercutPrep", true, true)
		return
	end
	if self.darnellUppercutBlocked then
		self:punch(d, "High")
		self.darnellUppercutBlocked = false
		return
	end
	if kind == "weekend-1-punchlow" then
		self:hitAnim(d, "Low")
	elseif kind == "weekend-1-punchhigh" then
		self:hitAnim(d, "High")
	elseif kind == "weekend-1-punchlowblocked" or kind == "weekend-1-punchhighblocked" then
		self:block(d)
	elseif kind == "weekend-1-punchlowdodged" or kind == "weekend-1-punchhighdodged" then
		self:act(d, "dodge", true, false)
	elseif kind == "weekend-1-punchlowspin" or kind == "weekend-1-punchhighspin" then
		self:hitAnim(d, "Spin")
	elseif
		kind == "weekend-1-blockhigh"
		or kind == "weekend-1-blockspin"
		or kind == "weekend-1-dodgehigh"
		or kind == "weekend-1-dodgespin"
		or kind == "weekend-1-hithigh"
		or kind == "weekend-1-hitspin"
	then
		self:punch(d, "High")
	elseif kind == "weekend-1-blocklow" or kind == "weekend-1-dodgelow" or kind == "weekend-1-hitlow" then
		self:punch(d, "Low")
	elseif kind == "weekend-1-picouppercut" then
		self:uppercutHit(d)
	elseif kind == "weekend-1-darnelluppercutprep" then
		self:act(d, "uppercutPrep", true, true)
	elseif kind == "weekend-1-darnelluppercut" then
		self:act(d, "uppercut", true, true)
	elseif kind == "weekend-1-idle" then
		self:idle(d)
	elseif kind == "weekend-1-fakeout" then
		self:act(d, "cringe", true, false)
	elseif kind == "weekend-1-taunt" then
		if d:getCurrentAnimation() == "cringe" then
			self:act(d, "pissed", true, false)
		else
			self:idle(d)
		end
	elseif kind == "weekend-1-tauntforce" then
		self:act(d, "pissed", true, false)
	elseif kind == "weekend-1-reversefakeout" then
		self:act(d, "fakeout", true, false)
	end
	self.darnellUppercutBlocked = false
end

-- pico-blazin.hxc onNoteHit
function Blazin:picoHit(n: any, kind: string)
	local p, d = self.pico, self.darnell
	if isPoor(n) and self:lowHealth() and d:getCurrentAnimation() == "uppercutPrep" then
		self:punch(p, "High")
		return
	end
	if self.picoUppercutBlocked then
		self:block(p)
		self.picoUppercutBlocked = false
		return
	end
	if
		kind == "weekend-1-punchlow"
		or kind == "weekend-1-punchlowblocked"
		or kind == "weekend-1-punchlowdodged"
		or kind == "weekend-1-punchlowspin"
	then
		self:punch(p, "Low")
	elseif
		kind == "weekend-1-punchhigh"
		or kind == "weekend-1-punchhighblocked"
		or kind == "weekend-1-punchhighdodged"
		or kind == "weekend-1-punchhighspin"
	then
		self:punch(p, "High")
	elseif kind == "weekend-1-blockhigh" or kind == "weekend-1-blocklow" or kind == "weekend-1-blockspin" then
		self:block(p)
	elseif kind == "weekend-1-dodgehigh" or kind == "weekend-1-dodgelow" or kind == "weekend-1-dodgespin" then
		self:act(p, "dodge", true, false)
	elseif kind == "weekend-1-hithigh" then
		self:hitAnim(p, "High")
	elseif kind == "weekend-1-hitlow" then
		self:hitAnim(p, "Low")
	elseif kind == "weekend-1-hitspin" then
		self:hitAnim(p, "Spin")
	elseif kind == "weekend-1-picouppercutprep" then
		self:act(p, "uppercutPrep", true, true)
	elseif kind == "weekend-1-picouppercut" then
		self:act(p, "uppercut", true, true)
		self:shake(0.005, 0.25)
	elseif kind == "weekend-1-darnelluppercutprep" or kind == "weekend-1-idle" then
		self:idle(p)
	elseif kind == "weekend-1-darnelluppercut" then
		self:uppercutHit(p)
	elseif kind == "weekend-1-fakeout" then
		self:act(p, "fakeout", true, false)
	elseif kind == "weekend-1-taunt" then
		if p:getCurrentAnimation() == "fakeout" then
			self:act(p, "taunt", true, false)
		else
			self:idle(p)
		end
	elseif kind == "weekend-1-tauntforce" then
		self:act(p, "taunt", true, false)
	elseif kind == "weekend-1-reversefakeout" then
		self:idle(p)
	end
end

-- a note hit by either side (onNoteHit reaches every character script)
function Blazin:noteHit(n: any)
	-- PhillyBlazinStage.onNoteHit: rainTimeScale += 0.7
	if self.rain then
		self.rainTimeScale += 0.7
	end
	local kind = n.noteData and n.noteData.kind or ""
	if self.fight and startsWith(kind, "weekend-1-") then
		self:darnellHit(n, kind)
		self:picoHit(n, kind)
	end
end

-- darnell-blazin.hxc and pico-blazin.hxc onNoteMiss (the miss is already taken off the health)
function Blazin:noteMiss(n: any)
	if not self.fight then
		return
	end
	local kind = n.noteData and n.noteData.kind or ""
	local p, d = self.pico, self.darnell
	local lethal = self.play.health <= 0
	-- Darnell
	if startsWith(kind, "weekend-1-") then
		if d:getCurrentAnimation() == "uppercutPrep" then
			self:act(d, "uppercut", true, true)
		elseif lethal then
			self:punch(d, "Low")
		elseif self.darnellUppercutBlocked then
			self:punch(d, "High")
		else
			if
				kind == "weekend-1-punchlow"
				or kind == "weekend-1-punchlowblocked"
				or kind == "weekend-1-punchlowdodged"
				or kind == "weekend-1-punchlowspin"
				or kind == "weekend-1-blocklow"
				or kind == "weekend-1-dodgelow"
				or kind == "weekend-1-hitlow"
			then
				self:punch(d, "Low")
			elseif
				kind == "weekend-1-punchhigh"
				or kind == "weekend-1-punchhighblocked"
				or kind == "weekend-1-punchhighdodged"
				or kind == "weekend-1-punchhighspin"
				or kind == "weekend-1-blockhigh"
				or kind == "weekend-1-blockspin"
				or kind == "weekend-1-dodgehigh"
				or kind == "weekend-1-dodgespin"
				or kind == "weekend-1-hithigh"
				or kind == "weekend-1-hitspin"
			then
				self:punch(d, "High")
			elseif kind == "weekend-1-picouppercutprep" then
				self:hitAnim(d, "High")
				self.darnellUppercutBlocked = true
			elseif kind == "weekend-1-picouppercut" then
				self:act(d, "dodge", true, false)
			elseif kind == "weekend-1-darnelluppercutprep" then
				self:act(d, "uppercutPrep", true, true)
			elseif kind == "weekend-1-darnelluppercut" then
				self:act(d, "uppercut", true, true)
			elseif kind == "weekend-1-idle" then
				self:idle(d)
			elseif kind == "weekend-1-fakeout" then
				self:act(d, "cringe", true, false)
			elseif kind == "weekend-1-taunt" then
				if d:getCurrentAnimation() == "cringe" then
					self:act(d, "pissed", true, false)
				else
					self:idle(d)
				end
			elseif kind == "weekend-1-tauntforce" then
				self:act(d, "pissed", true, false)
			elseif kind == "weekend-1-reversefakeout" then
				self:act(d, "fakeout", true, false)
			end
			-- (darnell-blazin.hxc clears its cantUppercut right after setting it, so it never holds)
			self.darnellUppercutBlocked = false
		end
	end
	-- Pico
	local dCur = d:getCurrentAnimation()
	if dCur == "uppercut" or dCur == "uppercut-hold" then
		self:uppercutHit(p)
		return
	end
	if lethal then
		self:hitAnim(p, "Low")
		return
	end
	if self.picoUppercutBlocked then
		self:hitAnim(p, "High")
		return
	end
	if
		kind == "weekend-1-punchlow"
		or kind == "weekend-1-punchlowblocked"
		or kind == "weekend-1-punchlowdodged"
		or kind == "weekend-1-blocklow"
		or kind == "weekend-1-dodgelow"
		or kind == "weekend-1-hitlow"
	then
		self:hitAnim(p, "Low")
	elseif
		kind == "weekend-1-punchlowspin"
		or kind == "weekend-1-punchhighspin"
		or kind == "weekend-1-blockspin"
		or kind == "weekend-1-dodgespin"
		or kind == "weekend-1-hitspin"
	then
		self:hitAnim(p, "Spin")
	elseif
		kind == "weekend-1-punchhigh"
		or kind == "weekend-1-punchhighblocked"
		or kind == "weekend-1-punchhighdodged"
		or kind == "weekend-1-blockhigh"
		or kind == "weekend-1-dodgehigh"
		or kind == "weekend-1-hithigh"
		or kind == "weekend-1-fakeout"
	then
		self:hitAnim(p, "High")
	elseif kind == "weekend-1-picouppercutprep" then
		self:punch(p, "High")
		self.picoUppercutBlocked = true
	elseif kind == "weekend-1-picouppercut" then
		self:act(p, "uppercut", true, true)
	elseif kind == "weekend-1-darnelluppercutprep" or kind == "weekend-1-idle" then
		self:idle(p)
	elseif kind == "weekend-1-darnelluppercut" then
		self:uppercutHit(p)
	elseif kind == "weekend-1-taunt" then
		if p:getCurrentAnimation() == "fakeout" then
			self:act(p, "taunt", true, false)
		else
			self:idle(p)
		end
	elseif kind == "weekend-1-tauntforce" then
		self:act(p, "taunt", true, false)
	elseif kind == "weekend-1-reversefakeout" then
		self:idle(p)
	end
end

-- onNoteGhostMiss: a key pressed with no note there (the penalty is already taken off)
function Blazin:ghostMiss()
	if not self.fight then
		return
	end
	local p, d = self.pico, self.darnell
	if self.play.health <= 0 then
		-- Darnell lands the last punch
		self:punch(d, "Low")
		self:hitAnim(p, "Low")
	else
		-- Pico throws wild punches and Darnell dodges or blocks them
		if math.random() < 0.5 then
			self:act(d, "dodge", true, false)
		else
			self:block(d)
		end
		self:punch(p, "High")
	end
end

------------------------------------------------------------------------ every frame

function Blazin:update(dt: number)
	self:updateRain(dt)
	if not self.cameraInitialized then
		self.cameraInitialized = true
		self:initializeCamera()
	end
	if self.fade then
		self.fadeTime += dt
		local k = math.clamp(self.fadeTime / 1.5, 0, 1)
		self.fade.alpha = 1 - k
		if k >= 1 then
			self.fade:destroy()
			self.fade = nil
		end
	end
	if self.sky then
		self.skyScroll -= dt * 35
	end
	if self.lightningActive then
		self.lightningTimer -= dt
	else
		self.lightningTimer = 1
	end
	if self.lightningTimer <= 0 then
		self:applyLightning()
		self.lightningTimer = 7 + math.random() * 8
	end
end

function Blazin:render(camera: any)
	self:renderRain(camera)
	local sky = self.sky
	if sky then
		local tw = sky[1].frameWidth
		if tw and tw > 0 then
			local off = self.skyScroll % tw
			for i, t in sky do
				t.x = -700 + off - tw + (i - 1) * tw
				t.y = -120
				t:render(camera)
			end
		end
	end
	if self.fade then
		self.fade:render(camera)
	end
end

function Blazin:setVisible(on: boolean)
	if self.rainFrame then
		self.rainFrame.Visible = on
	end
	for _, t in self.sky or {} do
		t.gui.Visible = on
	end
	if self.fade then
		self.fade.gui.Visible = on
	end
end

-- onSongEnd: no lightning during the ending
function Blazin:songEnded()
	self.lightningActive = false
end

function Blazin:destroy()
	if self.rainFrame then
		self.rainFrame:Destroy()
		self.rainFrame = nil
		self.rain = nil
	end
	for _, t in self.sky or {} do
		t:destroy()
	end
	if self.fade then
		self.fade:destroy()
	end
end

return Blazin
