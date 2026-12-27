--!strict
-- VS Sonic.exe Rerun (mods/rerun): the parts of its scripts that gameplay needs, rewritten by hand.
--
--   modules/EXEhud.hxc               the Rerun score panel (score digits and the x1 to x9 multiplier that
--                                    grows every 100 notes in a row), the ring health bar, Twisted's bar,
--                                    Third Party's pixel bar, the dimmed opponent arrows and the health
--                                    the opponent's notes take
--   modules/CamMovementModule*.hxc   the camera leans the way each note points
--   songs/*.hxc                      no countdown; Twisted's black screen, front bar and intro; Fiddle
--                                    Riddle's Sunky bar; Powerjack's emerald bar, black bars and flashes;
--                                    Enterprise's Majin bar, the TV switching between the two sides
--   stages/hide and seek.hxc         the dark stage, the fire rising, the scream and the hand
--   stages/sunky.hxc                 the clouds drifting by
--   stages/smoke.hxc                 the scenery running past, the switch to the mirrors, the transition
--   stages/diablofinal.hxc           the two props swinging back and forth
--   stages/nes.hxc                   the TV border and the static
--   stages/twist2.hxc                the drop at step 1640
--   characters/ct*.hxc, neseggman    Tails' notes take health; Eggman floats
--   events/*.hxc                     HUD zoom pulses, camera flashes and fades, the white and red
--                                    flashes, HUD fades, lyrics, the "camera follow ++" event, stage prop
--                                    fades, character swaps, character fades and tints, the picture on the
--                                    HUD, the black bars, the transition picture, Set Cam Zoom
--   notekinds/PlayAnimationNote.hxc  "play-anim" notes play the note's own animation (and the next sing
--                                    cuts it short, like BaseCharacter's ignoreExclusionPref)
--   modules/ZalgoHUDScript.hxc       Last Chance and Top Loader's Zalgo bar and score line
--   modules/PVE_VideoModule.hxc      the videos, as runs of pictures (Engine/Cutscene.luau), and Stranger
--                                    Danger's opening scene
--   stages/piracy.hxc                Third Party: Boyfriend's cage in Sonic's hand, the intro words, the
--                                    stage swaps, the error screen, the floating words and the particles
--   characters/markiplier.hxc        Markiplier on Fiddle Riddle's HUD sings his notes
--   events/SunkyMechanic.hxc         the tutorial card and the scrambling hand
--   events/ScrollSwitchEvent.hxc     the strumlines flip between upscroll and downscroll
--   events/ChangeColorCharacter.hxc  "White" draws a white copy of the character
--
-- Left out (Roblox has no shaders): black and white, chromatic aberration, pixelation, the VHS and CRT
-- looks (the piracy background is purple static instead), Camera Twist, Powerjack's 5% blue easter egg
-- and the NES glitch picture (its camera shake is in).

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Clock = require(Funkin.Engine.Clock)
local Conductor = require(Funkin.Engine.Conductor)
local Names = require(Funkin.Engine.Names)
local Preferences = require(Funkin.Engine.Preferences)
local BitmapText = require(Funkin.Engine.BitmapText)
local Cutscene = require(Funkin.Engine.Cutscene)
local MobileControls = require(Funkin.Engine.MobileControls)
local Controls = require(Funkin.Engine.Controls)
local Audio = require(Funkin.Engine.Audio)
local ScreenFx = require(Funkin.Engine.ScreenFx)
local Hud = require(script.Parent.Hud)
local Character = require(script.Parent.Character)

local GAME_W, GAME_H = 1280, 720
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local HEALTH_MAX = 2
local DEFAULT_BOP = 1.015

local SONGS = {
	["drop-and-roll"] = true,
	enterprise = true,
	fiddle_riddle = true,
	["hide-and-seek-v5"] = true,
	["last-chance"] = true,
	powerjack = true,
	["smoke-and-mirrors"] = true,
	["stranger-danger"] = true,
	["third-party"] = true,
	["top-loader"] = true,
	twisted = true,
}

-- songs/*.hxc skip the countdown
local NO_COUNTDOWN = {
	["drop-and-roll"] = true,
	["hide-and-seek-v5"] = true,
	["last-chance"] = true,
	["top-loader"] = true,
	["smoke-and-mirrors"] = true,
	twisted = true,
	fiddle_riddle = true,
	enterprise = true,
	powerjack = true,
}

-- EXEhud.hxc's song lists
local RERUN_UI = {
	["hide-and-seek-v5"] = true,
	["smoke-and-mirrors"] = true,
	enterprise = true,
	twisted = true,
	["stranger-danger"] = true,
	powerjack = true,
	fiddle_riddle = true,
	["drop-and-roll"] = true,
	["third-party"] = true,
}
local SPECIAL_HUD = {
	["hide-and-seek-v5"] = true,
	["smoke-and-mirrors"] = true,
	["stranger-danger"] = true,
	["drop-and-roll"] = true,
	twisted = true,
	["third-party"] = true,
}
-- EXEhud.applyNumberColors: a colour shader on the score digits (colour = tint * the picture's red).
-- Each tint is its own picture, made by tools/build_assets.py (build_rerun_number_tints).
local NUMBER_SHEET = {
	powerjack = "Yellow",
	enterprise = "Blue",
	["third-party"] = "Purple",
	fiddle_riddle = "White",
	["fiddle-riddle"] = "White",
}
local MULT_Y = { 30, 30, 30, 20, 20, 30, 30, 30, 30 }
local MULT_SX = { 0.8, 0.7, 0.7, 0.75, 0.7, 0.7, 0.7, 0.7, 0.7 }
local MULT_SY = { 0.8, 0.9, 0.9, 0.9, 1.0, 0.9, 0.9, 0.9, 0.9 }
local DIGIT_NAMES = { "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine" }

-- CamMovementModule.hxc and CamMovementModulePixel.hxc: how far the camera leans on each note
local NOTE_CAMERA =
	{ twisted = 20, ["stranger-danger"] = 20, ["third-party"] = 20, ["last-chance"] = 5, ["top-loader"] = 5 }

-- the colour lists of the extra-events flash, fade and lyrics events
local EVENT_COLORS = {
	[0] = Color3.fromRGB(0, 0, 0),
	Color3.fromRGB(0, 0, 255),
	Color3.fromRGB(165, 42, 42),
	Color3.fromRGB(0, 255, 255),
	Color3.fromRGB(128, 128, 128),
	Color3.fromRGB(0, 128, 0),
	Color3.fromRGB(0, 255, 0),
	Color3.fromRGB(255, 0, 255),
	Color3.fromRGB(255, 165, 0),
	Color3.fromRGB(128, 0, 128),
	Color3.fromRGB(255, 0, 0),
	Color3.fromRGB(0, 0, 0), -- 11: transparent
	Color3.fromRGB(255, 255, 255),
	Color3.fromRGB(255, 255, 0),
	Color3.fromRGB(237, 2, 111),
}
local NAMED_COLORS = {
	white = Color3.new(1, 1, 1),
	black = Color3.new(0, 0, 0),
	red = Color3.fromRGB(255, 0, 0),
	blue = Color3.fromRGB(0, 0, 255),
	green = Color3.fromRGB(0, 128, 0),
	yellow = Color3.fromRGB(255, 255, 0),
	gray = Color3.fromRGB(128, 128, 128),
	purple = Color3.fromRGB(128, 0, 128),
	orange = Color3.fromRGB(255, 165, 0),
}

local function hexColor(s: any): Color3?
	local hex = string.match(string.upper(tostring(s or "")), "(%x%x%x%x%x%x)$")
	if not hex then
		return nil
	end
	return Color3.fromRGB(
		tonumber(string.sub(hex, 1, 2), 16) :: number,
		tonumber(string.sub(hex, 3, 4), 16) :: number,
		tonumber(string.sub(hex, 5, 6), 16) :: number
	)
end

local function ready(path: string): boolean
	return Assets.hasData("Atlases", path) or Assets.hasData("Images", path)
end

-- a stage prop's picture: the stage names it with its library in front, the build may not
local function propPicture(prop: any): string?
	local path = prop.propPath or ""
	if ready(path) then
		return path
	end
	local bare = string.gsub(path, "^[%w_]+/", "", 1)
	return if ready(bare) then bare else nil
end

local function easeOf(name: any): ((number) -> number)?
	if type(name) ~= "string" or name == "" or name == "INSTANT" then
		return nil
	end
	return (Clock.Ease :: any)[name] or Clock.Ease.linear
end

local function stepSeconds(steps: number): number
	return Conductor.instance:stepLengthMs() * steps / 1000
end

local function findProp(stage: any, name: string): any?
	-- (Stage.namedProps keeps the last prop of a name: Powerjack lists "skyp3" twice, and the first
	-- one's picture isn't in the mod)
	local found = nil
	for _, p in stage.props do
		if p.propName == name then
			found = p
		end
	end
	return found
end

local function slotOf(name: any): string?
	local n = Names.clean(string.lower(tostring(name or "")))
	if n == "boy" or n == "player" then
		return "boy"
	elseif n == "girl" then
		return "girl"
	elseif n == "dad" or n == "opponent" then
		return "dad"
	end
	return nil
end

-- a picture pinned to the screen
local function hudImage(layer: Instance, path: string, z: number, label: string?): any?
	if not ready(path) then
		return nil
	end
	local s = Sprite.image(layer, path, WHITE, Vector2.new(16, 16), label or path)
	s.scrollX, s.scrollY = 0, 0
	s.zIndex = z
	return s
end

local function hudAtlas(layer: Instance, path: string, z: number, label: string?): any?
	if not ready(path) then
		return nil
	end
	local s = Sprite.atlas(layer, path, label or path)
	s.scrollX, s.scrollY = 0, 0
	s.zIndex = z
	return s
end

-- FlxSprite.clipRect: a box that cuts off what is drawn outside it. The sprite inside draws on a
-- full-screen frame moved so its coordinates stay the game's.
local function newClip(layer: Instance, z: number): any
	local outer = Instance.new("Frame")
	outer.Name = "Clip"
	outer.BackgroundTransparency = 1
	outer.ClipsDescendants = true
	outer.ZIndex = z
	outer.Parent = layer
	local inner = Instance.new("Frame")
	inner.Name = "Screen"
	inner.BackgroundTransparency = 1
	inner.Parent = outer
	return { outer = outer, inner = inner }
end

local function placeClip(c: any, camera: any, x: number, y: number, w: number, h: number)
	local z = if camera and camera.zoom then camera.zoom else 1
	local left = GAME_W / 2 + (x - GAME_W / 2) * z
	local top = GAME_H / 2 + (y - GAME_H / 2) * z
	local cw, ch = math.max(w * z, 0.001), math.max(h * z, 0.001)
	c.outer.Visible = w > 0.5 and h > 0.5
	c.outer.Position = UDim2.fromScale(left / GAME_W, top / GAME_H)
	c.outer.Size = UDim2.fromScale(cw / GAME_W, ch / GAME_H)
	c.inner.Position = UDim2.fromScale(-left / cw, -top / ch)
	c.inner.Size = UDim2.fromScale(GAME_W / cw, GAME_H / ch)
end

-- FlxText drawn with one of the mod's fonts (tools/build_fonts.py makes them), centered across the screen
local function newText(layer: Instance, z: number, font: string?): any
	local t = BitmapText.label(font or "nisesega")
	t.Name = "Lyrics"
	t.TextColor3 = WHITE
	t.OutlineColor = BLACK
	t.Outline = 2
	t.TextXAlignment = Enum.TextXAlignment.Center
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.WrapWidth = GAME_W -- the mod's texts are FlxTexts as wide as the screen: long lines wrap
	t.ZIndex = z
	t.Visible = false
	t.Parent = layer
	return t
end

local Rerun = {}
Rerun.__index = Rerun

function Rerun.wants(play: any): boolean
	return SONGS[play.songId] == true
end

function Rerun.skipsCountdown(play: any): boolean
	return NO_COUNTDOWN[play.songId] == true
end

function Rerun.new(play: any): any
	local self = setmetatable({}, Rerun) :: any
	self.play = play
	self.clock = play.clock
	self.stage = play.stage
	self.song = play.songId
	self.layer = play.hudLayer
	self.handles = {}
	self.sprites = {} -- HUD sprites drawn with camHUD
	self.gameSprites = {} -- sprites drawn with camGame
	self.overSprites = {} -- sprites over everything (camCutscene)
	self.images = {}
	self.lastStep = -1
	self.lastBeat = -1
	self.propStart = {}

	self.gameFx = ScreenFx.new(play.gameLayer, 1999999)
	self.hudFx = ScreenFx.new(play.hudLayer, 2000000)
	self.topFx = ScreenFx.new(play.overlayLayer, 2000000)
	self.flashFx = ScreenFx.new(play.hudLayer, 1999990)
	-- camGame.alpha, drawn as a black sheet over the game
	local cover = Instance.new("Frame")
	cover.Name = "GameAlpha"
	cover.BorderSizePixel = 0
	cover.BackgroundColor3 = BLACK
	cover.Size = UDim2.fromScale(1, 1)
	cover.ZIndex = 1999998
	cover.Visible = false
	cover.Parent = play.gameLayer
	self.cover = cover
	self.gameAlpha = 1

	-- LyricsEvent.hxc (40px, at y 610) and the extra-events lyrics
	self.lyrics = newText(play.hudLayer, 1500, "nisesega")
	self.lyrics.TextSize = 40
	self.addLyricsFonts = {}
	self.addLyrics = self:lyricFont("vcr")

	-- CinematicBarsEvent.hxc
	self.bars = {}
	for i = 1, 2 do
		local bar = Instance.new("Frame")
		bar.Name = "CinematicBar"
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = BLACK
		bar.ZIndex = 1
		bar.Visible = false
		bar.Parent = play.hudLayer
		self.bars[i] = { gui = bar, size = 0 }
	end

	self.hud = {}
	if RERUN_UI[self.song] then
		self:setupRerunUI()
	end
	if self.song == "third-party" then
		self:setupThirdParty()
	elseif self.song == "twisted" then
		self:setupTwistedHud()
	elseif SPECIAL_HUD[self.song] then
		self:setupSpecialHud()
	elseif self.song == "last-chance" or self.song == "top-loader" then
		self:setupZalgoHud()
	end
	if self.song == "twisted" then
		self:setupTwistedSong()
	elseif self.song == "fiddle_riddle" then
		self:setupFiddle()
	elseif self.song == "powerjack" then
		self:setupPowerjack()
	elseif self.song == "enterprise" then
		self:setupEnterprise()
	end
	self:setupStage()
	return self
end

------------------------------------------------------------------------ EXEhud.hxc

function Rerun:setupRerunUI()
	local L = self.layer
	local ui = hudImage(L, "shared/rerunUI/ui", 5, "RERUN")
	if ui then
		ui:setGraphicSize(GAME_W, GAME_H)
		ui:updateHitbox()
		ui.x, ui.y = 0, 0
		table.insert(self.sprites, ui)
	end
	local path = "shared/rerunUI/Numbers" .. (NUMBER_SHEET[self.song] or "")
	if not ready(path) then
		path = "shared/rerunUI/Numbers"
		if not ready(path) then
			return
		end
	end
	local tint = WHITE
	self.mults = {}
	for i = 1, 9 do
		local m = hudAtlas(L, path, 2000, "x") :: any
		m:addByPrefix("idle", DIGIT_NAMES[i + 1], 24, false)
		m:play("idle", true)
		m.scaleX, m.scaleY = MULT_SX[i], MULT_SY[i]
		m:updateHitbox()
		m.y = MULT_Y[i]
		m.visible = i == 1
		m.color = tint
		self.mults[i] = m
		table.insert(self.sprites, m)
	end
	local x = hudAtlas(L, path, 2000, "x") :: any
	x:addByPrefix("idle", "x", 24, false)
	x:play("idle", true)
	x.scaleX, x.scaleY = 0.8, 0.8
	x:updateHitbox()
	x.color = tint
	self.theX = x
	table.insert(self.sprites, x)
	self.digits = {}
	for i = 1, 12 do
		local d = hudAtlas(L, path, 2000, "0") :: any
		d.scaleX, d.scaleY = 0.5, 0.5
		d:updateHitbox() -- once, on the sheet's first frame, as EXEhud does
		d.color = tint
		d.visible = false
		d.char = ""
		self.digits[i] = d
		table.insert(self.sprites, d)
	end
	self.multiplier = 1
	self.bonus = 0
end

function Rerun:baseScore(): number
	local t = self.play.tallies
	return t.sick * 350 + t.good * 200 + t.bad * 100 + t.meh * 50
end

function Rerun:updateRerunUI()
	if not self.mults then
		return
	end
	-- updateRerunMultiplier: one level per 100 notes in a row, up to 9
	local t = self.play.tallies
	local target = math.clamp(math.floor(t.combo / 100) + 1, 1, 9)
	-- the bonus for the notes hit since last frame (onNoteHit: the base score times the multiplier, less one)
	local last = self.lastTallies or { sick = 0, good = 0, bad = 0, meh = 0 }
	if self.multiplier > 1 then
		local gained = (t.sick - last.sick) * 350
			+ (t.good - last.good) * 200
			+ (t.bad - last.bad) * 100
			+ (t.meh - last.meh) * 50
		local extra = gained * self.multiplier - gained
		if extra > 0 then
			self.bonus += extra
			self.play.songScore += extra
		end
	end
	self.lastTallies = { sick = t.sick, good = t.good, bad = t.bad, meh = t.meh }
	if target ~= self.multiplier then
		self.mults[self.multiplier].visible = false
		self.multiplier = target
		local m = self.mults[target]
		m.visible = true
		local sx, sy = MULT_SX[target], MULT_SY[target]
		self.clock:cancelTweensOf(m)
		m.scaleX, m.scaleY = sx * 1.31, sy * 1.31
		self:track(self.clock:tweenProps(m, { scaleX = sx, scaleY = sy }, 0.35, Clock.Ease.cubeOut))
		local x = self.theX
		self.clock:cancelTweensOf(x)
		x.scaleX, x.scaleY = 1.05, 1.05
		self:track(self.clock:tweenProps(x, { scaleX = 0.8, scaleY = 0.8 }, 0.35, Clock.Ease.cubeOut))
	end
	-- updateRerunMultiplierPosition: the digit and the x, centred at the top
	local m = self.mults[self.multiplier]
	local digitW = m.frameWidth * m.scaleX
	local xW = self.theX.frameWidth * self.theX.scaleX
	local startX = GAME_W * 0.5 - (digitW + 10 + xW) * 0.5
	m.x, m.y = startX, MULT_Y[self.multiplier]
	self.theX.x, self.theX.y = startX + digitW + 10, 60
	-- updateRerunScoreDisplay: right-aligned digits at the bottom right, 55 px apart
	local score = math.max(0, math.floor(self:baseScore() + self.bonus))
	local text = tostring(score)
	local n = math.min(#text, #self.digits)
	local startD = 1170 - (n - 1) * 55
	-- (the phone's arrow buttons fill the bottom of the screen: the digits sit just above them)
	local digitY = if self.play.arrowControls then 490 else 640
	for i, d in self.digits do
		if i <= n then
			local ch = string.sub(text, i, i)
			if d.char ~= ch then
				d.char = ch
				d:addByPrefix("idle", DIGIT_NAMES[(tonumber(ch) or 0) + 1], 24, false)
				d:play("idle", true)
			end
			d.visible = true
			d.x, d.y = startD + (i - 1) * 55, digitY
		else
			d.visible = false
		end
	end
end

-- setupNoHUD: the stock health bar, icons and score go away
-- ScrollSwitchEvent.hxc: both strumlines flip between upscroll and downscroll, sliding there in 0.4 s
-- while each arrow spins once
local STRUM_Y_OFFSET = 24
function Rerun:scrollSwitch()
	local play = self.play
	if play.arrowControls then
		return -- (the phone's arrow buttons stay at the bottom)
	end
	self.scrollSwitched = true
	for _, line in { play.playerStrumline, play.opponentStrumline } do
		if line then
			line.downscroll = not line.downscroll
			local target = if line.downscroll then GAME_H - 110 - STRUM_Y_OFFSET else STRUM_Y_OFFSET
			local from = line.y
			self:track(self.clock:tween(0.4, 0, 1, Clock.Ease.cubeOut, function(t)
				line:setPosition(line.x, from + (target - from) * t)
			end))
			for _, s in line.strums or {} do
				s.angle = 0
				self:track(self.clock:tweenProps(s, { angle = 360 }, 0.4, Clock.Ease.cubeOut, function()
					s.angle = 0
				end))
			end
		end
	end
end

-- one lyric label for each font the extra-events lyrics ask for
function Rerun:lyricFont(font: string): any
	local name = if font == "sectar" then "sectar" else "vcr"
	local t = self.addLyricsFonts[name]
	if not t then
		t = newText(self.play.hudLayer, 1500, name)
		self.addLyricsFonts[name] = t
	end
	return t
end

------------------------------------------------------------------------ ZalgoHUDScript.hxc

-- Last Chance and Top Loader: the stock bar, icons and score give way to the Zalgo bar, a yellow
-- bar under a blue one cut to the health, and one line of score
local ZALGO_RANKS = {
	PERFECT_GOLD = "Perfect! [GOLD]",
	PERFECT = "Perfect!",
	EXCELLENT = "Excellent",
	GREAT = "Great",
	GOOD = "Good",
	MEH = "Meh...",
}

function Rerun:setupZalgoHud()
	self:hideStockHud()
	local L = self.layer
	local h = self.hud
	h.kind = "zalgo"
	local barY = (if Preferences.downscroll or MobileControls.isArrowMode() then GAME_H * 0.1 else GAME_H * 0.9) + 4
	local frame = hudAtlas(L, "shared/stuff/hud/zalgoBarAnimated", 10, "zalgo bar")
	local fy = barY - 100
	local fx = 0
	if frame then
		frame:addByPrefix("static", "static", 12, true)
		frame:addByPrefix("woosh", "woosh", 18, false)
		frame:addByPrefix("idle", "idle", 12, true)
		frame:addByPrefix("omg", "omg", 18, false)
		frame:play("static", true)
		frame.pixelated = true
		frame.flipX = true
		frame.scaleX, frame.scaleY = 5.7, 5.7
		frame:updateHitbox()
		frame.y = fy
		frame.x = (GAME_W - frame.width) / 2
		fx = frame.x
		h.zFrame = frame
	end
	local barW, barH = 660, 18
	local bx = if frame then fx + (frame.width - barW) / 2 else (GAME_W - barW) / 2
	local by = fy + 125
	local one = Sprite.solid(L, Color3.fromRGB(0xEE, 0xF6, 0x00), barW, barH, "ZalgoYellow")
	local two = Sprite.solid(L, Color3.fromRGB(0x08, 0x0C, 0xF0), barW, barH, "ZalgoBlue")
	for i, b in { one, two } do
		b.scrollX, b.scrollY = 0, 0
		b.zIndex = 7 + i
		b.x, b.y = bx, by
	end
	h.zOne, h.zTwo, h.zBarX, h.zBarW = one, two, bx, barW
	local score = newText(L, 11, "nisesega")
	score.TextSize = 24
	score.Outline = 1
	score.Visible = true
	h.zScore, h.zScoreY = score, fy + 160
	h.alpha = 1
	h.zParts = { frame, one, two }
end

function Rerun:zalgoText(): string
	local play = self.play
	local t = play.tallies or {}
	local total = (t.totalNotesHit or 0) + (t.missed or 0)
	local acc = 0
	local rank = "?"
	if total > 0 then
		acc = math.max(math.floor(((t.sick or 0) + (t.good or 0) - (t.missed or 0)) / total * 10000 + 0.5) / 100, 0)
		local c = math.clamp(((t.sick or 0) + (t.good or 0) - (t.missed or 0)) / total, 0, 1)
		local key = if (t.sick or 0) == total
			then "PERFECT_GOLD"
			elseif c == 1 then "PERFECT"
			elseif c >= 0.9 then "EXCELLENT"
			elseif c >= 0.8 then "GREAT"
			elseif c >= 0.6 then "GOOD"
			else "MEH"
		rank = ZALGO_RANKS[key] or "?"
	end
	return string.format(
		"SCORE: %d | MISSES: %d | RATING: %s (%d%%) - GFC",
		math.floor(play.songScore or 0),
		t.missed or 0,
		rank,
		math.floor(acc)
	)
end

-- ZalgoHUDEvent: the bar's animation, and hide or show (faded over a second or at once)
function Rerun:zalgoEvent(v: any)
	local h = self.hud
	if h.kind ~= "zalgo" then
		return
	end
	local anim = tostring(v.animation or "static")
	local frame = h.zFrame
	if frame then
		frame:play(
			if anim == "woosh"
				then "woosh"
				elseif anim == "idle" then "idle"
				elseif anim == "back" then "omg"
				else "static",
			true
		)
	end
	local how = tostring(v.hideshow or "none")
	if how == "hide" or how == "show" then
		local to = if how == "show" then 1 else 0
		if v.fade == true then
			self:track(self.clock:tweenProps(h, { alpha = to }, 1))
		else
			h.alpha = to
		end
	end
end

function Rerun:renderZalgoHud(camera: any, a: number)
	local h = self.hud
	local alpha = (h.alpha or 1) * a
	local p = math.clamp(self.play.health / 2, 0, 1)
	local two = h.zTwo
	two.scaleX = p
	two.x = h.zBarX - (1 - p) * h.zBarW / 2
	for _, s in h.zParts do
		if s then
			local old = s.alpha
			s.alpha = old * alpha
			s.visible = alpha > 0 and (s ~= two or p > 0)
			s:render(camera)
			s.alpha = old
		end
	end
	local score = h.zScore
	score.Text = self:zalgoText()
	score.TextTransparency = 1 - alpha
	score.Visible = alpha > 0
	local z = if camera and camera.zoom then camera.zoom else 1
	score.Size = UDim2.fromScale(1, 30 / GAME_H)
	score.Position = UDim2.fromScale(0, (GAME_H / 2 + (h.zScoreY - GAME_H / 2) * z) / GAME_H)
end

function Rerun:hideStockHud()
	self.hideStock = true
end

-- setupNormalSpecialHUD: the frame, its red fill, the ring and the opponent's icon at the top left
function Rerun:setupSpecialHud()
	self:hideStockHud()
	local L = self.layer
	local h = self.hud
	h.kind = "special"
	h.empty = hudImage(L, "shared/hudnew3", 6, "HP")
	h.fillClip = newClip(L, 7)
	h.fill = hudImage(h.fillClip.inner, "shared/hudnew2", 7, "HP")
	h.main = hudImage(L, "shared/hudnew1", 8, "HP")
	for _, s in { h.empty, h.fill, h.main } do
		s.scaleX, s.scaleY = 1.1, 1.1
		s:updateHitbox()
		s.x, s.y = 10, 23
	end
	local ring = hudAtlas(L, "shared/Healthbar_assets", 9, "RING")
	if ring then
		ring:addByPrefix("idle", "RingNormal", 24, true)
		ring:addByPrefix("down", "RingCracked", 24, true)
		ring:addByPrefix("roto", "RingShattered", 24, true)
		ring:addByPrefix("transitionDown", "CrackTransition", 24, false)
		ring:addByPrefix("transitionroto", "Explode", 24, false)
		ring:play("idle", true)
		ring.scaleX, ring.scaleY = 0.46, 0.46
		h.ring = ring
		h.ringAnim = ""
		h.ringBase = { -60, -35 }
	end
	local dad = self.stage:getCharacter("dad")
	local icon = Hud.newIcon(L, if dad then dad.charId else "face", false)
	icon.scaleX, icon.scaleY = 0.8, 0.8
	icon:updateHitbox()
	icon.x, icon.y = 25, 112
	icon.zIndex = 9
	h.icon = icon
	h.parts = { h.empty, h.main, h.ring, h.icon }
end

function Rerun:placeRing(x: number, y: number)
	local ring = self.hud.ring
	ring:updateHitbox()
	ring.x = x + (ring.frameWidth - ring.width) * 0.5
	ring.y = y + (ring.frameHeight - ring.height) * 0.5
end

function Rerun:updateSpecialHud()
	local h = self.hud
	local hp = self.play.health
	-- updateRingAnimation
	local ring = h.ring
	if ring then
		local target = if hp > 1.45 then "roto" elseif hp > 0.75 then "down" else "idle"
		if h.ringAnim ~= target then
			h.ringAnim = target
			if target == "down" then
				h.transitioning = true
				ring:play("transitionDown", true)
				h.ringBase = { -60, -35 }
			elseif target == "roto" then
				h.transitioning = true
				ring:play("transitionroto", true)
				h.ringBase = { -285, -235 }
			else
				h.transitioning = false
				ring:play(target, true)
				h.ringBase = { -60, -35 }
			end
		end
		if h.transitioning and ring.finished then
			h.transitioning = false
			ring:play(h.ringAnim, true)
			h.ringBase = if h.ringAnim == "roto" then { -240, -235 } else { -60, -35 }
		end
		self:placeRing(h.ringBase[1], h.ringBase[2])
	end
	-- updateIconPosition
	local want = if hp < 1.4 then "idle" else "losing"
	if h.icon:getCurrentAnimation() ~= want then
		h.icon:play(want, true)
	end
end

-- updateHealthFill: the red part shows from the right, 80 to 460 of the frame's 580 px
function Rerun:renderSpecialFill(camera: any)
	local h = self.hud
	local fill = h.fill
	if not fill or not h.fillClip then
		return
	end
	local p = math.clamp(self.play.health, 0, HEALTH_MAX) / HEALTH_MAX
	local scale = fill.frameWidth / 580
	local visible = math.clamp((80 + (460 - 80) * p) * scale, 0, fill.frameWidth)
	local clipX = fill.frameWidth - visible
	placeClip(
		h.fillClip,
		camera,
		fill.x + clipX * fill.scaleX,
		fill.y,
		visible * fill.scaleX,
		fill.frameHeight * fill.scaleY
	)
	h.fillClip.outer.Visible = h.fillClip.outer.Visible and (h.alpha or 1) > 0
	fill.alpha = h.alpha or 1
	fill:render(camera)
end

-- setupTwistedHUD: the long bar along the bottom
function Rerun:setupTwistedHud()
	self:hideStockHud()
	local L = self.layer
	local h = self.hud
	h.kind = "twisted"
	h.empty = hudImage(L, "shared/rerunUI/healthbar/twisted/Black", 6, "HP")
	h.fillClip = newClip(L, 7)
	h.fill = hudImage(h.fillClip.inner, "shared/rerunUI/healthbar/twisted/Red", 7, "HP")
	h.main = hudImage(L, "shared/rerunUI/healthbar/twisted/HealthBar", 8, "HP")
	-- (at the bottom left, under the arrows; with downscroll or the phone's arrow buttons the arrows
	-- are at the bottom, so it goes to the top left, like the stock bar)
	local top = Preferences.downscroll or MobileControls.isArrowMode()
	for _, s in { h.empty, h.fill, h.main } do
		s.scaleX, s.scaleY = 0.45, 0.45
		s:updateHitbox()
		s.x, s.y = 0, if top then -75 else 510
	end
	h.smooth = 1
	h.parts = { h.empty, h.main }
end

function Rerun:renderTwistedFill(camera: any)
	local h = self.hud
	local fill = h.fill
	if not fill then
		return
	end
	local w = math.clamp(math.floor(1150 * math.clamp(h.smooth, 0, 1)), 1, fill.frameWidth)
	placeClip(h.fillClip, camera, fill.x, fill.y, w * fill.scaleX, fill.frameHeight * fill.scaleY)
	h.fillClip.outer.Visible = h.fillClip.outer.Visible and (h.alpha or 1) > 0
	fill.alpha = h.alpha or 1
	fill:render(camera)
end

-- setupThirdPartyHUD: a pixel bar with eight states and the opponent's icon
function Rerun:setupThirdParty()
	self:hideStockHud()
	local L = self.layer
	local h = self.hud
	h.kind = "thirdParty"
	local bar = hudAtlas(L, "shared/hud/piracy", 7, "HP")
	if bar then
		for i = 0, 7 do
			bar:addByIndices(tostring(i), "HealthBar", { i }, "", 24, false)
		end
		bar:play("6", true)
		bar.scaleX, bar.scaleY = 0.35, 0.35
		bar:updateHitbox()
		bar.x, bar.y = 0, 0
		bar.pixelated = true
		h.bar = bar
	end
	local dad = self.stage:getCharacter("dad")
	local icon = Hud.newIcon(L, if dad then dad.charId else "face", false)
	icon.scaleX, icon.scaleY = 0.8, 0.8
	icon:updateHitbox()
	icon.x, icon.y = 70, 25
	icon.zIndex = 8
	h.icon = icon
	h.delay = 0
	h.frame = -1
	h.parts = { h.bar, h.icon }
end

function Rerun:updateThirdParty(dt: number)
	local h = self.hud
	h.delay += dt
	if h.bar and h.delay >= 0.2 then
		local pct = math.clamp(self.play.health / 2 * 100, 0, 100)
		local frame = math.clamp(math.floor(6 - pct / 100 * 6), 0, 6)
		if frame ~= h.frame then
			h.frame = frame
			h.bar:play(tostring(frame), true)
		end
	end
	-- the icon copies the stock opponent icon's face
	local stock = self.play.hud and self.play.hud.iconP2
	local want = if stock then stock:getCurrentAnimation() else "idle"
	if want and h.icon:getCurrentAnimation() ~= want then
		h.icon:play(want, true)
	end
end

-- HideSpecialHP / ShowSpecialHP and the game over: the custom bar fades with this
function Rerun:setSpecialAlpha(a: number)
	local h = self.hud
	h.alpha = a
	for _, s in h.parts or {} do
		if s then
			s.alpha = a
		end
	end
end

------------------------------------------------------------------------ songs/Twisted.hxc

function Rerun:setupTwistedSong()
	local L = self.layer
	local black = Sprite.solid(L, BLACK, GAME_W, GAME_H, "black")
	black.scrollX, black.scrollY = 0, 0
	black.zIndex = 100000
	black.alpha = 1
	self.twBlack = black
	table.insert(self.sprites, black)
	local bar = hudImage(L, "shared/twistedfront", 2, "TWISTED")
	if bar then
		bar.pixelated = true
		bar:updateHitbox()
		bar:screenCenter()
		bar.y += 155
		bar.x += 30
		self.twBar = bar
		table.insert(self.sprites, bar)
	end
	local intro = hudAtlas(L, "shared/intro", 2000, "TWISTED")
	if intro then
		intro:addByPrefix("on", "Enter", 24, false)
		intro:addByPrefix("off", "off", 1, false)
		intro.pixelated = true
		intro:play("off", true)
		intro:updateHitbox()
		intro:screenCenter()
		intro.visible = false
		self.twIntro = intro
		table.insert(self.sprites, intro)
	end
end

local function moveY(self: any, s: any?, dy: number, secs: number, ease: any)
	if s then
		self:track(self.clock:tweenProps(s, { y = s.y + dy }, secs, ease))
	end
end

function Rerun:twistedStep(step: number)
	local qo, qi = Clock.Ease.quartOut, Clock.Ease.quartIn
	local bar, black, intro = self.twBar, self.twBlack, self.twIntro
	local function fade(a: number, secs: number)
		self.clock:cancelTweensOf(black)
		self:track(self.clock:tweenProps(black, { alpha = a }, secs, qo))
	end
	if step == 4 then
		moveY(self, bar, -80, 1, qo)
	elseif step == 23 then
		fade(0, 1)
	elseif step == 30 then
		fade(0, 0.00001)
	elseif step == 32 then
		moveY(self, bar, -20, 0.1, qo)
		fade(0, 0.00001)
	elseif step == 65 then
		moveY(self, bar, -20, 0.1, qo)
	elseif step == 97 then
		moveY(self, bar, 20, 0.1, qo)
		if intro then
			intro:play("on", true)
			intro.visible = true
			self:track(self.clock:tweenProps(intro, { alpha = 1 }, 0.2, qo))
		end
	elseif step == 111 then
		moveY(self, bar, 30, 0.05, qo)
	elseif step == 113 then
		moveY(self, bar, -30, 0.02, qo)
	elseif step == 129 then
		moveY(self, bar, -30, 0.8, qo)
		if intro then
			self:track(self.clock:tweenProps(intro, { alpha = 0 }, 0.2, qo))
		end
	elseif step == 159 then
		moveY(self, bar, -20, 1, qo)
	elseif step == 199 then
		moveY(self, bar, 20, 1, qi)
	elseif step == 234 then
		moveY(self, bar, 30, 0.5, qo)
	elseif step == 253 then
		moveY(self, bar, 40, 0.3, qo)
	elseif step == 283 then
		moveY(self, bar, 60, 0.3, qi)
	elseif step == 799 then
		moveY(self, bar, -120, 1.79, qi)
	elseif step == 831 then
		moveY(self, bar, 20, 1.79, qi)
	elseif step == 1327 then
		moveY(self, bar, 80, 1, qo)
	elseif step == 1328 then
		fade(1, 2)
	elseif step == 1643 then
		fade(0, 0.8)
	elseif step == 2368 then
		fade(1, 1)
	elseif step == 2658 then
		fade(0.2, 0.3)
	elseif step == 3179 then
		fade(1, 0.1)
	elseif step == 3189 then
		fade(0.2, 0.3)
	elseif step == 3459 then
		fade(1, 0.1)
	end
end

------------------------------------------------------------------------ songs/Fiddle-Riddle.hxc

function Rerun:setupFiddle()
	self:hideStockHud()
	local L = self.layer
	local bar = hudAtlas(L, "shared/Healthbar_sunky", 799, "SUNKY")
	if bar then
		for i = 0, 6 do
			bar:addByPrefix("fase" .. (6 - i), "Hud000" .. i, 24, false)
		end
		bar:play("fase6", true)
		bar:updateHitbox()
		bar.x, bar.y = 0, 0
		self.sunkyBar = bar
		table.insert(self.sprites, bar)
	end
	local dad = self.stage:getCharacter("dad")
	local icon = Hud.newIcon(L, if dad then dad.charId else "face", false)
	icon.scaleX, icon.scaleY = 1.3, 1.3
	icon:updateHitbox()
	icon.zIndex = 799
	self.sunkyIcon = icon
	table.insert(self.sprites, icon)
	self.strumFade = 1
	-- characters/markiplier.hxc: Markiplier on the HUD's top left from 100.2 s, singing the
	-- "Markiplier Sing" notes in place of Sunky
	local ok, mark = pcall(Character.new, L, "markiplier", "markiplier")
	if ok and mark then
		mark.scrollX, mark.scrollY = 0, 0
		mark.x, mark.y = 0, 0
		mark.zIndex = 9999
		mark.visible = false
		mark.holdTimer = 0
		self.markiplier = mark
	end
end

local MARKIPLIER_AT = 100200

function Rerun:updateMarkiplier(dt: number)
	local mark = self.markiplier
	if not mark then
		return
	end
	if not mark.visible then
		if Conductor.instance.songPosition >= MARKIPLIER_AT then
			mark.visible = true
			mark:dance(true)
		else
			return
		end
	end
	if mark.curPart then
		mark.curPart:update(dt)
	end
	-- onUpdate: count the sing time down, otherwise dance (forced, every frame)
	if mark.holdTimer > 0 then
		mark.holdTimer -= dt
	else
		mark:dance(true)
	end
end

-- MarkiplierHUDScript.processNotes: once he shows, his notes are his alone (the opponent doesn't sing them)
function Rerun:takesOpponentNote(n: any): boolean
	local mark = self.markiplier
	if not (mark and mark.visible and n.noteData and n.noteData.kind == "Markiplier Sing") then
		return false
	end
	mark:playSingAnimation(n.direction, false)
	mark.holdTimer = 0.15
	return true
end

-- SunkyMechanic.hxc: the tutorial card slides in from the right and back out; the scrambling hand
-- shows for 3 seconds and throws my receptors about (see sunkyLanes)
function Rerun:sunkyMechanic(v: any)
	local L = self.play.overlayLayer
	if v.showtutorial == true then
		local t = self.sunkyTutorial
		if not t then
			t = hudAtlas(L, "shared/tutorial", 60, "tutorial")
			if t then
				t:addByPrefix("enter", "enter", 24, false)
				self.sunkyTutorial = t
				table.insert(self.overSprites, t)
			end
		end
		if t then
			t:play("enter", true)
			t:updateHitbox()
			t.y = (GAME_H - t.height) / 2
			t.x = GAME_W
			t.alpha = 1
			t.visible = true
			self:track(self.clock:tweenProps(t, { x = GAME_W * 0.6 }, 0.5, Clock.Ease.cubeInOut))
			self:track(self.clock:tween(3, 0, 1, nil, function() end, function()
				self:track(self.clock:tweenProps(t, { alpha = 0, x = GAME_W }, 0.5, Clock.Ease.quadOut))
			end))
		end
	end
	if v.sunkyhand == true then
		local h = self.sunkyHand
		if not h then
			h = hudAtlas(L, "shared/scramblesunky", 61, "hand")
			if h then
				h:addByPrefix("enter", "scramble0", 24, false)
				self.sunkyHand = h
				table.insert(self.overSprites, h)
			end
		end
		if h then
			h:play("enter", true)
			h:updateHitbox()
			h.y = (GAME_H - h.height) / 2
			h.x = GAME_W * 0.54
			h.scaleX, h.scaleY = 1.5, 1.5
			h.flipY = Preferences.downscroll
			h.alpha = 1
			h.visible = true
			self:track(self.clock:tween(3, 0, 1, nil, function() end, function()
				h.alpha = 0
			end))
		end
		-- half a second in, the hand throws my receptors about (randomizeNotes)
		self:track(self.clock:tween(0.5, 0, 1, nil, function() end, function()
			self:sunkyScramble()
		end))
	end
end

-- SunkyMechanicModule (Fiddle Riddle): each of my receptors sits on an 80 px box that the mouse
-- or a finger can drag anywhere on the screen; the notes come down their lane moved with it.
local SUNKY_MAX_X, SUNKY_MAX_Y, SUNKY_BOX = 150, 120, 80
function Rerun:sunkyLanes(): any
	local sl = self.sunkyLaneState
	if sl then
		return sl
	end
	local line = self.play.playerStrumline
	sl = { base = {}, off = {}, grabbed = nil, conns = {} }
	for d = 0, 3 do
		local s = line.strums[d + 1]
		sl.base[d] = { s.x, s.y }
		sl.off[d] = { x = 0, y = 0 }
	end
	line.laneOffsets = sl.off
	self.sunkyLaneState = sl

	local UIS = game:GetService("UserInputService")
	local function toGame(pos: Vector3): (number?, number?)
		local screen = self.play.gameLayer:FindFirstAncestor("Screen") :: GuiObject?
		if not screen then
			return nil
		end
		-- Position and AbsolutePosition both leave out Roblox's top bar: compared as they are
		local p = Vector2.new(pos.X, pos.Y)
		local ap, as = screen.AbsolutePosition, screen.AbsoluteSize
		if as.X <= 0 or as.Y <= 0 then
			return nil
		end
		return (p.X - ap.X) / as.X * GAME_W, (p.Y - ap.Y) / as.Y * GAME_H
	end
	local function boxOf(d: number): (number, number)
		return sl.base[d][1] + 20 + sl.off[d].x, sl.base[d][2] + 20 + sl.off[d].y
	end
	local function isPointer(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
	end
	local function moveTo(input: InputObject)
		local d = sl.grabbed
		if d == nil or (self.play.pause ~= nil) then
			return
		end
		local x, y = toGame(input.Position)
		if not x or not y then
			return
		end
		-- the box's middle follows the pointer, kept on the screen
		local bx = math.clamp(x - SUNKY_BOX / 2, 0, GAME_W - SUNKY_BOX)
		local by = math.clamp(y - SUNKY_BOX / 2, 0, GAME_H - SUNKY_BOX)
		self.clock:cancelTweensOf(sl.off[d])
		sl.off[d].x = bx - 20 - sl.base[d][1]
		sl.off[d].y = by - 20 - sl.base[d][2]
	end
	local function hook(signal: any, fn: (InputObject) -> ())
		-- (the test harness's stand-in input service has no InputChanged)
		if signal then
			table.insert(sl.conns, signal:Connect(fn))
		end
	end
	hook(UIS.InputBegan, function(input: InputObject)
		if not isPointer(input) or sl.grabbed ~= nil or self.play.pause ~= nil then
			return
		end
		local x, y = toGame(input.Position)
		if not x or not y then
			return
		end
		for d = 0, 3 do
			local bx, by = boxOf(d)
			if x >= bx and x <= bx + SUNKY_BOX and y >= by and y <= by + SUNKY_BOX then
				sl.grabbed = d
				moveTo(input)
				break
			end
		end
	end)
	hook(UIS.InputChanged, function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch
		then
			moveTo(input)
		end
	end)
	hook(UIS.InputEnded, function(input: InputObject)
		if isPointer(input) then
			sl.grabbed = nil
		end
	end)
	-- FlxG.mouse.visible = true
	UIS.MouseIconEnabled = true
	return sl
end

-- randomizeNotes: every box jumps up to 150 px sideways and 120 px up or down, kept on screen
function Rerun:sunkyScramble()
	local sl = self:sunkyLanes()
	for d = 0, 3 do
		local bx = sl.base[d][1] + 20 + sl.off[d].x
		local by = sl.base[d][2] + 20 + sl.off[d].y
		local nx = math.clamp(bx + math.random(-SUNKY_MAX_X, SUNKY_MAX_X), 0, GAME_W - SUNKY_BOX)
		local ny = math.clamp(by + math.random(-SUNKY_MAX_Y, SUNKY_MAX_Y), 0, GAME_H - SUNKY_BOX)
		self.clock:cancelTweensOf(sl.off[d])
		self:track(self.clock:tweenProps(sl.off[d], {
			x = nx - 20 - sl.base[d][1],
			y = ny - 20 - sl.base[d][2],
		}, 0.3, Clock.Ease.elasticOut))
	end
end

function Rerun:updateFiddle()
	-- the draggable receptors are there from the start (onCountdownStart)
	if not self.sunkyLaneState and self.play.playerStrumline then
		self:sunkyLanes()
	end
	local bar, icon = self.sunkyBar, self.sunkyIcon
	local hp = self.play.health
	if bar then
		local fase = if hp <= 0.28
			then 0
			elseif hp <= 0.56 then 1
			elseif hp <= 0.84 then 2
			elseif hp <= 1.12 then 3
			elseif hp <= 1.40 then 4
			elseif hp <= 1.68 then 5
			else 6
		if bar:getCurrentAnimation() ~= "fase" .. fase then
			bar:play("fase" .. fase, true)
		end
		icon.x = bar.x + bar.frameWidth * 0.135 - icon.width * 0.5 - 100
		icon.y = bar.y + icon.height * 2.03 + 100
	end
	local want = if hp < 1.6 then "idle" else "losing"
	if icon:getCurrentAnimation() ~= want then
		icon:play(want, true)
	end
end

------------------------------------------------------------------------ songs/Powerjack.hxc

function Rerun:setupPowerjack()
	local play = self.play
	self:hideStockHud()
	self.hideOpponent = true -- moved 10000 px off the screen
	self.gameAlpha = 0
	self.startHealth = 2
	local L = self.layer
	-- camBars: two black sheets above the game, under the HUD
	self.pjBars = {}
	for i, y in { -2000, 720 } do
		local f = Instance.new("Frame")
		f.Name = "PowerjackBar"
		f.BorderSizePixel = 0
		f.BackgroundColor3 = BLACK
		f.ZIndex = 0
		f.Parent = L
		self.pjBars[i] = { gui = f, y = y, start = y }
	end
	local bar = hudAtlas(L, "shared/hud/HP_Bar", 797, "HP")
	if bar then
		for i = 1, 6 do
			bar:addByPrefix("state_" .. (6 - i), "HP_Bar_" .. i .. "0000", 24, true)
		end
		for i = 1, 5 do
			bar:addByPrefix("to_" .. (5 - i), "HP_Bar_" .. i .. "-" .. (i + 1) .. "000", 12, false)
		end
		for i = 1, 4 do
			bar:addByPrefix("heal_" .. (6 - i), "HP_Bar_" .. i .. "-" .. (i + 1) .. "000", 24, false)
		end
		bar.scaleX, bar.scaleY = 0.4, 0.4
		bar:play("state_5", true)
		bar.originX, bar.originY, bar.offsetX, bar.offsetY = 0, 0, 0, 0
		bar.x, bar.y = 250, 80
	end
	local gem = hudAtlas(L, "shared/hud/HP_Emerald", 798, "HP")
	if gem then
		gem:addByPrefix("idle_green", "HP_Emerald_Good", 24, true)
		gem:addByPrefix("idle_yellow", "HP_Emerald_Norm", 24, true)
		gem:addByPrefix("idle_red", "HP_Emerald_Bad", 24, true)
		gem:addByPrefix("to_yellow", "HP_Emerald_To_Norm", 24, false)
		gem:addByPrefix("to_red", "HP_Emerald_To_Bad", 24, false)
		gem.scaleX, gem.scaleY = 0.4, 0.4
		gem:play("idle_green", true)
		gem.originX, gem.originY, gem.offsetX, gem.offsetY = 0, 0, 0, 0
	end
	local icon = hudAtlas(L, "shared/hud/HP_Icon", 799, "HP")
	if icon then
		icon:addByPrefix("normal", "HP_Icon_1", 24, true)
		icon:addByPrefix("transition", "HP_Icon_2", 16, false)
		icon:addByPrefix("danger", "HP_Icon_3", 24, true)
		icon.scaleX, icon.scaleY = 0.6, 0.6
		icon:play("normal", true)
		icon.originX, icon.originY, icon.offsetX, icon.offsetY = 0, 0, 0, 0
	end
	self.pj = { bar = bar, gem = gem, icon = icon, segment = 5, gemTarget = "idle_green", fight = 1, hudAlpha = 1 }
	for _, s in { bar, gem, icon } do
		if s then
			table.insert(self.sprites, s)
		end
	end
	-- the smoke behind the fight floor and the aura behind Fleetway, added part way through
	local smoke = ready("shared/stages/powerjack/smoke")
		and Sprite.atlas(play.gameLayer, "shared/stages/powerjack/smoke", "smoke")
	if smoke then
		smoke:addByPrefix("idle", "smoke0", 24, true)
		smoke:play("idle", true)
		smoke.scaleX, smoke.scaleY = 1.3, 1.3
		smoke.x, smoke.y = 290, 350
		smoke.visible = false
		local floor = findProp(self.stage, "perspective2")
		smoke.zIndex = if floor then floor.zIndex - 1 else 10
		self.pjSmoke = smoke
		table.insert(self.gameSprites, smoke)
	end
	-- camComic: the comic transition and the four comic pages, on their own camera under the HUD
	local comicCam = { scrollX = 0, scrollY = 0, zoom = 1, alpha = 1 }
	local comic = {}
	local tr = hudImage(L, "shared/stages/powerjack/comic/transition", 1, "comic")
	if tr then
		tr.scrollX, tr.scrollY = 1, 1
		tr.scaleX, tr.scaleY = 0.5, 0.5
		tr.x = (GAME_W - tr.frameWidth) / 2
		tr.y = (GAME_H - tr.frameHeight) / 2 + 700
		tr.pixelated = false
		comic.transition = tr
	end
	-- added in this order: comic1, comic3, comic2, comic (the last on top)
	for i, name in { "comic1", "comic3", "comic2", "comic" } do
		local c = hudImage(L, "shared/stages/powerjack/comic/" .. name, 1 + i, "comic")
		if c then
			c.scrollX, c.scrollY = 1, 1
			c.visible = false
			comic[name] = c
		end
	end
	comic.start = tr and tr.y or 0
	self.pjComic = comic
	self.pjComicCam = comicCam
	local aura = ready("shared/stages/powerjack/Concordiaaura")
		and Sprite.atlas(play.gameLayer, "shared/stages/powerjack/Concordiaaura", "aura")
	if aura then
		aura:addByPrefix("idle", "Concordia0", 24, true)
		aura:play("idle", true)
		aura.scaleX, aura.scaleY = 2.8, 2.8
		aura.x, aura.y = 432, 243
		aura.visible = false
		local dad = self.stage:getCharacter("dad")
		aura.zIndex = if dad then (dad.zIndex or 100) - 1 else 99
		self.pjAura = aura
		table.insert(self.gameSprites, aura)
	end
end

local PJ_GEM_OFFSETS = {
	idle_green = { 0, 0 },
	idle_yellow = { 2, 0 },
	idle_red = { -40, -80 },
	to_yellow = { 2, 0 },
	to_red = { -90, -80 },
}
local PJ_ICON_OFFSETS = { normal = { 0, 0 }, transition = { -10, -22 }, danger = { -10, -20 } }

function Rerun:updatePowerjackHud()
	local pj = self.pj
	local bar, gem, icon = pj.bar, pj.gem, pj.icon
	if not (bar and gem and icon) then
		return
	end
	local hp = math.clamp(self.play.health, 0, 2)
	local segment = if hp <= 0
		then 0
		elseif hp <= 0.4 then 1
		elseif hp <= 0.8 then 2
		elseif hp <= 1.2 then 3
		elseif hp <= 1.6 then 4
		else 5
	if segment ~= pj.segment then
		local old = pj.segment
		pj.segment = segment
		if segment < old then
			bar:play("to_" .. segment, true)
		elseif segment >= 2 then
			bar:play("heal_" .. segment, true)
		else
			bar:play("state_" .. segment, true)
		end
	end
	local cur = bar:getCurrentAnimation() or ""
	if bar.finished and (string.sub(cur, 1, 3) == "to_" or string.sub(cur, 1, 5) == "heal_") then
		bar:play("state_" .. pj.segment, true)
	end
	local want = if segment >= 4 then "idle_green" elseif segment >= 2 then "idle_yellow" else "idle_red"
	if want ~= pj.gemTarget then
		if want == "idle_yellow" and pj.gemTarget == "idle_green" then
			gem:play("to_yellow", true)
		elseif want == "idle_red" then
			gem:play("to_red", true)
			icon:play("transition", true)
		else
			gem:play(want, true)
		end
		pj.gemTarget = want
	end
	local g = gem:getCurrentAnimation()
	if gem.finished and (g == "to_yellow" or g == "to_red") then
		gem:play(pj.gemTarget, true)
		if g == "to_red" then
			icon:play("danger", true)
		end
	end
	local ic = icon:getCurrentAnimation()
	if ic == "transition" and icon.finished then
		icon:play(if segment <= 1 then "danger" else "normal", true)
	elseif segment <= 1 and ic ~= "danger" and ic ~= "transition" then
		icon:play("danger", true)
	elseif segment > 1 and ic == "danger" then
		icon:play("normal", true)
	end
	local go = PJ_GEM_OFFSETS[gem:getCurrentAnimation() or ""] or { 0, 0 }
	gem.x, gem.y = 70 + go[1], 97 + go[2]
	local io = PJ_ICON_OFFSETS[icon:getCurrentAnimation() or ""] or { 0, 0 }
	icon.x, icon.y = 100 + io[1], 107 + io[2]
end

function Rerun:pjBarsBy(dy: number, secs: number, ease: any)
	for i, b in self.pjBars do
		local d = if i == 1 then dy else -dy
		self:track(self.clock:tween(secs, b.y, b.y + d, ease, function(v)
			b.y = v
		end))
	end
end

function Rerun:zoomTo(z: number, secs: number, ease: any, onDone: (() -> ())?)
	local play = self.play
	if play.zoomTween then
		play.zoomTween:cancel()
		play.zoomTween = nil
	end
	self:track(self.clock:tween(secs, play.currentCameraZoom, z, ease, function(v)
		play.currentCameraZoom = v
	end, onDone))
end

function Rerun:pjHudParts(a: number, secs: number)
	for _, s in { self.pj.bar, self.pj.gem, self.pj.icon } do
		if s then
			self:track(self.clock:tweenProps(s, { alpha = a }, secs))
		end
	end
end

function Rerun:fadeHud(a: number, secs: number, ease: any?)
	local play = self.play
	self:track(self.clock:tween(secs, play.hudAlpha or 1, a, ease, function(v)
		play.hudAlpha = v
	end))
end

local PJ_BG = { "sky", "bg1", "bg2", "bg3", "bg4", "bg5" }

function Rerun:powerjackStep(step: number)
	local cio, qio = Clock.Ease.cubeInOut, Clock.Ease.quadInOut
	local red = Color3.fromRGB(255, 0, 0)
	local stage = self.stage
	if step == 1 or step == 8 then
		self.topFx:flash(red, 0.4)
	elseif step == 4 or step == 12 then
		self.hudFx:flash(red, 0.4)
	elseif step == 16 then
		self:pjBarsBy(50, 2, cio)
		self.gameAlpha = 1
		self.gameFx:flash(WHITE, 1)
		self:fadeHud(0, 1)
		if self.pjSmoke then
			self.pjSmoke.visible = true
		end
	elseif step == 40 then
		self.gameAlpha = 1
	elseif step == 273 then
		self:pjBarsBy(75, 2, cio)
	elseif step == 304 then
		self:fadeHud(1, 5)
		self:pjBarsBy(-125, 4, cio)
	elseif step == 528 then
		self:zoomTo(0.8, 2, cio)
		self:pjBarsBy(125, 2, cio)
	elseif step == 560 then
		self:zoomTo(0.5, 2, cio)
		self:pjBarsBy(-125, 2, cio)
	elseif step == 832 then
		self:pjBarsBy(50, 2, cio)
	elseif step == 880 then
		self:pjBarsBy(-75, 4, cio)
	elseif step == 1036 then
		self:pjHudParts(0, 1)
		self:pjBarsBy(450, 2, cio)
		self.pj.fight = 2
	elseif step == 1056 then
		local tr = self.pjComic and self.pjComic.transition
		self.pjComicCam.alpha = 1
		if tr then
			self:track(self.clock:tweenProps(tr, { y = tr.y - 700 }, 2, Clock.Ease.cubeOut))
		end
	elseif step == 1088 then
		local tr = self.pjComic and self.pjComic.transition
		if tr then
			self:track(self.clock:tweenProps(tr, { y = tr.y - 700 }, 2, Clock.Ease.cubeOut, function()
				self.pjComicCam.alpha = 0
			end))
		end
	elseif step == 1416 then
		local c = self.pjComic
		self.pjComicCam.alpha = 1
		for _, name in { "comic", "comic1", "comic2", "comic3" } do
			if c[name] then
				c[name].visible = true
				c[name].x, c[name].y = 0, 0
				c[name].alpha = 1
			end
		end
		if c.comic2 then
			c.comic2.alpha = 0
			self:track(self.clock:tweenProps(c.comic2, { alpha = 1 }, 2, Clock.Ease.cubeOut))
		end
		self:comicScroll(0, 100)
	elseif step == 1448 or step == 1472 or step == 1480 or step == 1496 then
		local to = ({ [1448] = { 1100, 100 }, [1472] = { 0, 800 }, [1480] = { 800, 800 }, [1496] = { 500, 1750 } })[step]
		self:comicScroll(to[1], to[2])
		if step == 1448 then
			self:fadeHud(1, 2, qio)
			self:pjHudParts(1, 1)
		elseif step == 1496 then
			self:track(self.clock:tweenProps(self.pjComicCam, { zoom = 0.6 }, 0.5, Clock.Ease.cubeOut))
		end
	elseif step == 1096 then
		for _, name in { "perspective2", "bgFight" } do
			local p = findProp(stage, name)
			if p then
				p.alpha = 1
			end
		end
		for _, name in PJ_BG do
			local p = findProp(stage, name)
			if p then
				p.alpha = 0
			end
		end
		self:pjBarsBy(-390, 2, cio)
	elseif step == 1400 then
		self:pjBarsBy(390, 2, qio)
		self:fadeHud(0, 2, qio)
	elseif step == 1424 then
		local boy = stage:getCharacter("boy")
		if boy then
			boy.color = BLACK
		end
		self.pj.fight = 3
		for _, name in { "skyp3", "cloud", "clouds", "stagep3" } do
			local p = findProp(stage, name)
			if p then
				p.alpha = 1
			end
		end
		local floor = findProp(stage, "perspective2")
		if floor then
			floor.alpha = 0
		end
		for _, name in PJ_BG do
			local p = findProp(stage, name)
			if p then
				p.alpha = 0
			end
		end
	elseif step == 1512 then
		self:pjBarsBy(-450, 0.1, qio)
		self:track(self.clock:tweenProps(self.pjComicCam, { zoom = 5 }, 4, Clock.Ease.cubeOut))
		local c = self.pjComic
		for _, name in { "comic1", "comic2", "comic3" } do
			if c[name] then
				self:track(self.clock:tweenProps(c[name], { alpha = 0 }, 0.5, Clock.Ease.cubeOut))
			end
		end
		if self.pjAura then
			self.pjAura.visible = true
		end
	elseif step == 1576 then
		self:pjBarsBy(70, 2, qio)
	elseif step == 1600 then
		local boy = stage:getCharacter("boy")
		if boy then
			self:track(self.clock:tweenColor(boy, 2, BLACK, WHITE, qio))
		end
		local cloud = findProp(stage, "cloud")
		if cloud then
			self:track(self.clock:tweenProps(cloud, { alpha = 0 }, 1))
		end
	elseif step == 1864 then
		self.gameAlpha = 0
		self.play.hudAlpha = 0
		self:pjBarsBy(390, 2, cio)
	elseif step == 1912 or step == 1920 or step == 1944 or step == 1952 or step == 1984 then
		self.topFx:flash(red, 0.4)
	elseif step == 1976 then
		self.topFx:flash(red, 0.4)
		self.gameAlpha = 1
		self:fadeHud(1, 3)
		self:pjBarsBy(-390, 2, cio)
	elseif step == 2248 then
		self.gameAlpha = 0
	end
end

function Rerun:comicScroll(x: number, y: number)
	self:track(self.clock:tweenProps(self.pjComicCam, { scrollX = x, scrollY = y }, 0.5, Clock.Ease.cubeOut))
end

function Rerun:renderComic()
	local cam = self.pjComicCam
	local c = self.pjComic
	for _, name in { "transition", "comic1", "comic3", "comic2", "comic" } do
		local s = c[name]
		if s then
			local old = s.alpha
			s.alpha = old * cam.alpha
			s:render(cam)
			s.alpha = old
		end
	end
end

function Rerun:powerjackBeat(beat: number)
	local red = Color3.fromRGB(255, 0, 0)
	if beat == 256 or beat == 258 then
		self.gameFx:flash(WHITE, 0.4)
	elseif beat == 257 or beat == 259 then
		self.hudFx:flash(WHITE, 0.4)
	elseif beat == 479 or beat == 481 or beat == 487 or beat == 489 or beat == 495 or beat == 497 then
		self.hudFx:flash(red, 0.4)
	end
end

-- the white copies of characters (ChangeColorCharacter.hxc's "White")
function Rerun:setSilhouette(slot: string, on: boolean)
	self.silhouettes = self.silhouettes or {}
	local old = self.silhouettes[slot]
	if not on then
		if old then
			if old.sil then
				old.sil:destroy()
			end
			self.silhouettes[slot] = nil
		end
		return
	end
	local base = self.stage:getCharacter(slot)
	if not base then
		return
	end
	if old and old.charId == base.charId then
		return
	end
	if old and old.sil then
		old.sil:destroy()
	end
	local ok, sil = pcall(Character.new, self.play.gameLayer, base.charId .. "-silhouette", slot)
	self.silhouettes[slot] = { charId = base.charId, sil = if ok then sil else nil }
end

-- Enterprise.hxc, step 1664: three FlxTrails of Majin. Two rows of after-images run off to each side
-- (each one smaller and fainter), and one mirrored copy stands far to the right. onUpdate places them
-- every frame from the opponent's position, size and see-through.
function Rerun:startEntTrails()
	self:clearEntTrails()
	local dad = self.stage:getCharacter("dad")
	if not dad then
		return
	end
	local list = {}
	local function add(kind: number, i: number)
		local ok, c = pcall(Character.new, self.play.gameLayer, dad.charId, "dad")
		if ok and c then
			table.insert(list, { char = c, kind = kind, i = i, charId = dad.charId })
		end
	end
	-- members 5 to 8 of the two long trails get no alpha left ((0.95 - 0.2 * i) is at most 0)
	for i = 0, 4 do
		add(1, i)
		add(2, i)
	end
	add(3, 0)
	self.entTrails = list
end

function Rerun:clearEntTrails()
	for _, t in self.entTrails or {} do
		t.char:destroy()
	end
	self.entTrails = nil
end

function Rerun:renderEntTrails(camera: any)
	local dad = self.stage:getCharacter("dad")
	for _, t in self.entTrails or {} do
		local c = t.char
		if dad and dad.curPart and dad.curName and dad.charId == t.charId then
			if c.curName ~= dad.curName then
				c.canPlayOtherAnims = true
				c:playAnimation(dad.curName, true)
			end
			local part = c.curPart
			if part then
				local frame = if dad.curPart.getCurFrame
					then dad.curPart:getCurFrame()
					else (dad.curPart.animIndex or 1) - 1
				part:play(dad.curName, true, nil, frame)
				part.paused = true
			end
			local i = t.i
			local factor = if t.kind == 3 then 1 else 1 - i * 0.05
			if c.scale ~= dad.scale * factor then
				c:setScale(dad.scale * factor)
			end
			if t.kind == 1 then
				c.x, c.y = dad.x + i * 120 + 600, dad.y + i * 50 + 1100
				c.flipX = dad.flipX
				c.alpha = (0.95 - i * 0.2) * dad.alpha
			elseif t.kind == 2 then
				c.x, c.y = dad.x - i * 150 + 2500, dad.y + i * 50 + 1100
				c.flipX = not dad.flipX
				c.alpha = (0.95 - i * 0.2) * dad.alpha
			else
				c.x, c.y = dad.x + 1800, dad.y + 400
				c.flipX = not dad.flipX
				c.alpha = dad.alpha
			end
			c.scrollX, c.scrollY = dad.scrollX, dad.scrollY
			c.visible = dad.visible
			c.zIndex = 97
			c.animOffsets = dad.animOffsets
			c:render(camera)
		else
			for _, p in c.parts do
				if p then
					p.gui.Visible = false
				end
			end
		end
	end
end

-- characters/scrimbo-run.hxc (Smoke and Mirrors, while Scrimbo runs): three copies of him run beside
-- him, and from step 1057 to 1192 the four swap places four times and the player has to click the
-- real one. Clicking a copy shows which was real and shuffles again; missing him by step 1192 is death.
local SCRIMBO_CLONE_OFFSETS = { { 380, -300 }, { 1360, -30 }, { 1040, -300 } }
local SCRIMBO_CLONE_FLIP = { false, true, true }
local SCRIMBO_MECH_OFFSETS = { { 0, 0 }, { 380, -300 }, { 1360, -30 }, { 1040, -300 } }
local SCRIMBO_START, SCRIMBO_END = 1057, 1192
local SCRIMBO_SWAP, SCRIMBO_COOLDOWN, SCRIMBO_SHUFFLES = 0.3, 0.45, 4
local LIME, RED = Color3.fromRGB(0, 255, 0), Color3.fromRGB(255, 0, 0)

local function shuffled(): { number }
	local r = { 1, 2, 3, 4 }
	for i = #r, 2, -1 do
		local j = math.random(1, i)
		r[i], r[j] = r[j], r[i]
	end
	return r
end

local function sameOrder(a: { number }, b: { number }): boolean
	for i = 1, 4 do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

function Rerun:scrimboRun(): any?
	local dad = self.stage:getCharacter("dad")
	if not dad or dad.charId ~= "scrimbo-run" then
		return nil
	end
	local sr = self.srun
	if not sr then
		sr = { clones = {}, slots = { 1, 2, 3, 4 }, target = { 1, 2, 3, 4 }, phase = "off" }
		for i = 1, 3 do
			local ok, c = pcall(Character.new, self.play.gameLayer, "scrimbo-run", "dad")
			if ok and c then
				sr.clones[i] = c
			end
		end
		local text = Instance.new("TextLabel")
		text.Name = "ClickTheRealOne"
		text.BackgroundTransparency = 1
		text.Size = UDim2.fromScale(1, 0.1)
		text.Position = UDim2.fromScale(0, 150 / GAME_H)
		text.Font = Enum.Font.Arial
		text.TextScaled = false
		text.TextSize = 32
		text.TextColor3 = WHITE
		text.TextStrokeColor3 = BLACK
		text.TextStrokeTransparency = 0
		text.Text = "CLICK THE REAL ONE!"
		text.ZIndex = 1600
		text.Visible = false
		text.Parent = self.play.hudLayer
		sr.text = text
		self.srun = sr
	end
	return sr
end

-- index 1 is the real Scrimbo, 2 to 4 the copies
function Rerun:scrimboAt(index: number): any?
	if index == 1 then
		return self.stage:getCharacter("dad")
	end
	return self.srun and self.srun.clones[index - 1]
end

function Rerun:scrimboShuffle()
	local sr = self.srun
	sr.phase = "shuffle"
	sr.target = shuffled()
	local tries = 0
	while sameOrder(sr.target, sr.slots) and tries < 10 do
		sr.target = shuffled()
		tries += 1
	end
	sr.moveClock = 0
	sr.moving = true
	sr.shuffles += 1
	for i = 1, 4 do
		local c = self:scrimboAt(i)
		if c then
			c.color = WHITE
		end
	end
end

-- a click or tap during the choosing: the character nearest to it (within 300 px of the world)
function Rerun:scrimboClick(screenX: number, screenY: number)
	local sr = self.srun
	if not sr or sr.phase ~= "select" then
		return
	end
	local cam = self.play.camGame
	local z = cam.zoom or 1
	local wx = (screenX - GAME_W / 2) / z + GAME_W / 2 + cam.scrollX
	local wy = (screenY - GAME_H / 2) / z + GAME_H / 2 + cam.scrollY
	local best, bestD = nil, 300
	for i = 1, 4 do
		local c = self:scrimboAt(i)
		if c and c.visible ~= false then
			local cx = c.x + (c.width or 0) / 2
			local cy = c.y + (c.height or 0) / 2
			local d = math.sqrt((cx - wx) ^ 2 + (cy - wy) ^ 2)
			if d < bestD then
				best, bestD = i, d
			end
		end
	end
	if not best then
		return
	end
	sr.phase = "cooldown"
	sr.cooldown = 0
	for i = 1, 4 do
		local c = self:scrimboAt(i)
		if c then
			c.color = if i == 1 then LIME else RED
		end
	end
	if best == 1 then
		sr.clickedReal = true
		sr.text.Visible = false
	else
		sr.shuffles = 0
	end
end

function Rerun:updateScrimboRun(dt: number)
	local sr = self:scrimboRun()
	if not sr then
		if self.srun then
			self:clearScrimboRun()
		end
		return
	end
	local dad = self.stage:getCharacter("dad")
	local step = math.floor(Conductor.instance.currentStep or 0)
	if step >= SCRIMBO_END then
		if sr.started then
			if not sr.clickedReal then
				self.play.health = -5
			end
			sr.started = false
			sr.phase = "off"
			dad.x, dad.y = sr.baseX, sr.baseY
			dad.flipX = sr.savedFlip
			dad.color = WHITE
			sr.text.Visible = false
			for _, c in sr.clones do
				c.color = WHITE
			end
			pcall(function()
				game:GetService("UserInputService").MouseIconEnabled = false
			end)
		end
	elseif step >= SCRIMBO_START and not sr.started and not self.play.startingSong then
		sr.started = true
		sr.clickedReal = false
		sr.baseX, sr.baseY = dad.x, dad.y
		sr.savedFlip = dad.flipX
		sr.slots = { 1, 2, 3, 4 }
		sr.shuffles = 0
		sr.text.Visible = true
		pcall(function()
			game:GetService("UserInputService").MouseIconEnabled = true
		end)
		if not sr.inputConn then
			pcall(function()
				self:connectScrimboClicks(sr)
			end)
		end
		self:scrimboShuffle()
	end
	self:scrimboTick(sr, dad, dt)
end

function Rerun:connectScrimboClicks(sr: any)
	local UIS = game:GetService("UserInputService")
	sr.inputConn = UIS.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch
		then
			return
		end
		local screen = self.play.gameLayer:FindFirstAncestor("Screen") :: GuiObject?
		if not screen then
			return
		end
		-- Position and AbsolutePosition both leave out Roblox's top bar: compared as they are
		local p = Vector2.new(input.Position.X, input.Position.Y)
		local ap, as = screen.AbsolutePosition, screen.AbsoluteSize
		if as.X <= 0 or as.Y <= 0 then
			return
		end
		self:scrimboClick((p.X - ap.X) / as.X * GAME_W, (p.Y - ap.Y) / as.Y * GAME_H)
	end)
end

function Rerun:scrimboTick(sr: any, dad: any, dt: number)
	if not sr.started then
		return
	end
	dad.visible = true
	dad.alpha = 1
	if sr.phase == "shuffle" and sr.moving then
		sr.moveClock += dt
		if sr.moveClock >= SCRIMBO_SWAP then
			sr.moveClock = SCRIMBO_SWAP
			sr.slots = table.clone(sr.target)
			sr.moving = false
			if sr.shuffles >= SCRIMBO_SHUFFLES then
				sr.phase = "select"
			else
				self:scrimboShuffle()
			end
		end
	elseif sr.phase == "cooldown" then
		sr.cooldown += dt
		if sr.cooldown >= SCRIMBO_COOLDOWN and not sr.clickedReal then
			self:scrimboShuffle()
		end
	end
	-- applyMechanicPositions
	local t = if sr.moving then math.clamp(sr.moveClock / SCRIMBO_SWAP, 0, 1) else 1
	t = 1 - (1 - t) ^ 2
	for i = 1, 4 do
		local from = SCRIMBO_MECH_OFFSETS[sr.slots[i]]
		local to = SCRIMBO_MECH_OFFSETS[sr.target[i]]
		local ox = from[1] + (to[1] - from[1]) * t
		local oy = from[2] + (to[2] - from[2]) * t
		local c = self:scrimboAt(i)
		if c then
			c.x, c.y = sr.baseX + ox, sr.baseY + oy
			c.flipX = ox >= 1000
		end
	end
end

function Rerun:renderScrimboRun(camera: any)
	local sr = self.srun
	local dad = self.stage:getCharacter("dad")
	if not sr then
		return
	end
	for i, c in sr.clones do
		if dad and dad.charId == "scrimbo-run" and dad.curPart and dad.curName then
			if c.curName ~= dad.curName then
				c.canPlayOtherAnims = true
				c:playAnimation(dad.curName, true)
			end
			local part = c.curPart
			if part then
				local frame = if dad.curPart.getCurFrame
					then dad.curPart:getCurFrame()
					else (dad.curPart.animIndex or 1) - 1
				part:play(dad.curName, true, nil, frame)
				part.paused = true
			end
			if not sr.started then
				local o = SCRIMBO_CLONE_OFFSETS[i]
				c.x = if dad.flipX then dad.x - o[1] else dad.x + o[1]
				c.y = dad.y + o[2]
				c.flipX = SCRIMBO_CLONE_FLIP[i]
				c.color = dad.color
			end
			if c.scale ~= dad.scale then
				c:setScale(dad.scale)
			end
			c.animOffsets = dad.animOffsets
			c.alpha = dad.alpha
			c.visible = dad.visible
			c.scrollX, c.scrollY = dad.scrollX, dad.scrollY
			c.zIndex = 5000
			c:render(camera)
		else
			for _, p in c.parts do
				if p then
					p.gui.Visible = false
				end
			end
		end
	end
end

function Rerun:clearScrimboRun()
	local sr = self.srun
	if not sr then
		return
	end
	for _, c in sr.clones do
		c:destroy()
	end
	if sr.inputConn then
		sr.inputConn:Disconnect()
	end
	sr.text:Destroy()
	if sr.started then
		pcall(function()
			game:GetService("UserInputService").MouseIconEnabled = false
		end)
	end
	self.srun = nil
end

function Rerun:renderSilhouettes(camera: any)
	for slot, entry in self.silhouettes or {} do
		local base = self.stage:getCharacter(slot)
		local sil = entry.sil
		if base and sil and base.charId == entry.charId and base.curPart and base.curName then
			-- the same animation and frame as the character it stands in for
			if sil.curName ~= base.curName then
				sil.canPlayOtherAnims = true
				sil:playAnimation(base.curName, true)
			end
			local part = sil.curPart
			if part then
				local frame = if base.curPart.getCurFrame
					then base.curPart:getCurFrame()
					else (base.curPart.animIndex or 1) - 1
				part:play(base.curName, true, nil, frame)
				part.paused = true
			end
			sil.x, sil.y = base.x, base.y
			sil.scrollX, sil.scrollY = base.scrollX, base.scrollY
			sil.flipX = base.flipX
			sil.alpha = base.alpha
			sil.angle = base.angle
			sil.visible = base.visible
			sil.zIndex = base.zIndex
			sil.animOffsets = base.animOffsets
			if sil.scale ~= base.scale then
				sil:setScale(base.scale)
				sil.x, sil.y = base.x, base.y
			end
			sil:render(camera)
			base.curPart.gui.Visible = false
		elseif sil then
			for _, p in sil.parts do
				if p then
					p.gui.Visible = false
				end
			end
		end
	end
end

------------------------------------------------------------------------ modules/PVE_VideoModule.hxc

-- PlayVideoEvent: the video plays in step with the song from the event's time. isCutscene 3 puts it over
-- everything and hides the HUD until it ends; 2 fades the HUD out first; anything else plays it over the
-- stage, under the HUD. Each video is a run of pictures (Engine/Cutscene.luau).
function Rerun:playVideo(v: any, time: number)
	local name = tostring(v.path or "")
	local kind = tonumber(v.isCutscene) or 1
	local play = self.play
	local fade = tonumber(v.duration) or 0
	local layer, z = play.gameLayer, 1999980
	if kind == 3 then
		layer, z = play.overlayLayer, 1500000
	end
	local c = self.preparedVideos and self.preparedVideos[v]
	if c ~= nil then
		self.preparedVideos[v] = nil
	else
		c = Cutscene.new(layer, name, z)
	end
	if not c then
		return
	end
	local start = time
	if kind == 2 then
		start += fade * 1000
		self:fadeHud(0, math.max(fade, 0.01), Clock.Ease.quadOut)
	end
	local entry = { cutscene = c, start = start, kind = kind }
	c:setVisible(kind ~= 2 or fade <= 0)
	c:setTime(0)
	self.videos = self.videos or {}
	table.insert(self.videos, entry)
	if kind == 3 then
		self.videoHidesHud = (self.videoHidesHud or 0) + 1
		play.hudLayer.Visible = false
	end
end

-- each video is made, hidden, a few seconds before its event, so its first pictures are ready when it
-- starts instead of the screen going black for a moment while Roblox fetches them
local PREPARE_VIDEO_AHEAD = 4000 -- ms
function Rerun:prepareVideos()
	local list = self.videoEvents
	if not list then
		list = {}
		for _, e in (self.play.chart and self.play.chart.events) or {} do
			if e.kind == "PlayVideo" and type(e.value) == "table" then
				table.insert(list, e)
			end
		end
		self.videoEvents = list
	end
	if #list == 0 then
		return
	end
	local pos = Conductor.instance.songPosition
	self.preparedVideos = self.preparedVideos or {}
	self.videoPrepared = self.videoPrepared or {}
	for _, e in list do
		local v = e.value
		local t = e.time or 0
		if not self.videoPrepared[v] and t > pos and t - pos <= PREPARE_VIDEO_AHEAD then
			self.videoPrepared[v] = true
			local kind = tonumber(v.isCutscene) or 1
			local layer, z = self.play.gameLayer, 1999980
			if kind == 3 then
				layer, z = self.play.overlayLayer, 1500000
			end
			local c = Cutscene.new(layer, tostring(v.path or ""), z)
			if c then
				c:setVisible(false)
				c:setTime(0)
				self.preparedVideos[v] = c
			else
				self.preparedVideos[v] = false
			end
		end
	end
end

function Rerun:updateVideos()
	local play = self.play
	local songPos = Conductor.instance.songPosition
	for i = #(self.videos or {}), 1, -1 do
		local entry = self.videos[i]
		local t = (songPos - entry.start) / 1000
		local c = entry.cutscene
		if t >= 0 then
			c:setVisible(true)
		end
		c:setTime(t)
		if c.finished then
			c:destroy()
			table.remove(self.videos, i)
			if entry.kind == 3 then
				self.videoHidesHud -= 1
				if self.videoHidesHud <= 0 then
					play.hudLayer.Visible = true
				end
			elseif entry.kind == 2 then
				self:fadeHud(1, 0.5, Clock.Ease.quadInOut)
			end
		end
	end
end

function Rerun:clearVideos()
	for _, entry in self.videos or {} do
		entry.cutscene:destroy()
	end
	self.videos = {}
	for _, c in self.preparedVideos or {} do
		if c then
			c:destroy()
		end
	end
	self.preparedVideos = {}
	self.videoPrepared = {}
	if (self.videoHidesHud or 0) > 0 then
		self.play.hudLayer.Visible = true
	end
	self.videoHidesHud = 0
end

-- StrangerDanger.hxc: the opening scene plays before the countdown (the first try only); Enter skips it
function Rerun:startIntroVideo()
	local play = self.play
	local c = Cutscene.new(play.overlayLayer, "SD Scene", 1500000)
	if not c then
		return
	end
	-- made here (frozen on its first picture) so it is ready, but it only runs, with its sound,
	-- from the first frame the song screen updates: after the loading screen and the fade-in
	self.introVideo = { cutscene = c, t = 0, started = false }
	c:setTime(0)
	play.hudLayer.Visible = false
end

-- the opening scene's sound waits while the game is paused (its pictures wait by themselves)
function Rerun:setPaused(on: boolean)
	local v = self.introVideo
	local snd = v and v.sound
	if snd and typeof(snd) == "Instance" then
		pcall(function()
			if on then
				(snd :: any):Pause()
			else
				(snd :: any):Resume()
			end
		end)
	end
end

function Rerun:holdsStart(dt: number): boolean
	local v = self.introVideo
	if not v then
		return false
	end
	if not v.started then
		v.started = true
		dt = 0
		local sound = Cutscene.soundOf("SD Scene")
		if sound then
			local ok, snd = pcall(Audio.playOnce, sound, 1)
			if ok then
				v.sound = snd
			end
		end
	end
	v.t += dt
	v.cutscene:setTime(v.t)
	if v.cutscene.finished or Controls.justPressed("ACCEPT") then
		v.cutscene:destroy()
		if v.sound and typeof(v.sound) == "Instance" then
			pcall(function()
				(v.sound :: any):Stop()
			end)
		end
		self.introVideo = nil
		self.play.hudLayer.Visible = true
		return false
	end
	return true
end

------------------------------------------------------------------------ stages/piracy.hxc (Third Party)

local PIRACY_TEXTS = { "piracy", "is", "a", "crime", "please", "return", "this", "cart", "ridge" }
local PIRACY_LINES = {
	"Unfair",
	"Cheater",
	"illegal",
	"Torrent",
	"No More",
	"your fault",
	"Felony",
	"You shouldn't be here",
	"Return this Cartridge",
	"Forgotten",
	"Illegal Instruction",
	"Piracy",
}
-- where Boyfriend's cage sits in Sonic's hand for each animation frame: x, y, angle
local PIRACY_CAGE = {
	idle = { { 4, 245, 100, 15 }, { 6, 235, 95, 0 }, { 99, 233, 85, 0 } },
	singLEFT = { { 2, 151, 101, 15 }, { 3, 175, 101, 25 }, { 5, 185, 104, 25 }, { 99, 182, 104, 22 } },
	singRIGHT = { { 2, 312, 85, 10 }, { 99, 297, 80, 10 } },
	singDOWN = { { 2, 245, 100, 25 }, { 99, 234, 87, 25 } },
	singUP = { { 2, 240, 77, 25 }, { 99, 257, 95, 35 } },
}

function Rerun:setupPiracy()
	local play = self.play
	local stage = self.stage
	local pr = { textSpawn = 12, waves = {}, particles = {}, particlesOn = false }
	self.piracy = pr
	-- piracy.hxc onCreate / onSongRetry: opponentStrumline.visible = false
	self.hideOpponent = true
	-- the purple static the piracy shader draws behind everything (from step 160 to 428)
	local noise = ready("shared/bgs/neshill/daSTAT")
		and Sprite.atlas(play.gameLayer, "shared/bgs/neshill/daSTAT", "static")
	if noise then
		noise:addByPrefix("idle", "staticFLASH", 24, true)
		noise:play("idle", true)
		noise.scrollX, noise.scrollY = 0, 0
		noise.scaleX, noise.scaleY = 8, 8
		noise:updateHitbox()
		noise.x, noise.y = (GAME_W - noise.width) / 2, (GAME_H - noise.height) / 2
		noise.color = Color3.fromRGB(128, 0, 128)
		noise.zIndex = -1000
		noise.alpha = 0
		pr.noise = noise
		table.insert(self.gameSprites, noise)
	end
	-- blackHUD: a black sheet on the HUD
	local black = Sprite.solid(play.hudLayer, BLACK, GAME_W, GAME_H, "PiracyBlack")
	black.scrollX, black.scrollY = 0, 0
	black.originX, black.originY = 0, 0
	black.x, black.y = 0, 0
	black.alpha = 0
	black.zIndex = 2000
	pr.black = black
	table.insert(self.sprites, black)
	-- the intro words, on the cutscene camera, waiting 1000 px above the screen
	pr.texts = {}
	for i, name in PIRACY_TEXTS do
		local t = hudImage(play.overlayLayer, "shared/stages/Third Party/text/" .. name, 60 + i, name)
		if t then
			t.x = (GAME_W - t.width) / 2
			t.y = (GAME_H - t.height) / 2 - 1000
			t.alpha = 0
			pr.texts[i] = t
			table.insert(self.overSprites, t)
		end
	end
	local err = hudImage(play.overlayLayer, "shared/stages/Third Party/Piracy_Error", 59, "error")
	if err then
		err.x, err.y = (GAME_W - err.width) / 2, (GAME_H - err.height) / 2
		err.visible = false
		pr.error = err
		table.insert(self.overSprites, err)
	end
	local error2 = findProp(stage, "error")
	if error2 then
		error2.alpha = 0
	end
	-- the vignette prop sits on the HUD
	local vig = findProp(stage, "vignete")
	if vig then
		local path = propPicture(vig)
		local copy = path and hudImage(self.layer, path, 1, "vignete")
		if copy then
			copy.scaleX, copy.scaleY = 1.2, 1.2
			copy:updateHitbox()
			copy.x, copy.y = 0, 0
			copy.alpha = 0
			pr.vignette = copy
			table.insert(self.sprites, copy)
		end
		vig.alpha = 0
	end
	self:piracyCage(true)
end

-- setupCageLayers: Boyfriend shrinks to 0.3 and goes behind Sonic
function Rerun:piracyCage(first: boolean)
	local dad, boy = self.stage:getCharacter("dad"), self.stage:getCharacter("boy")
	if not (dad and boy) then
		return
	end
	if first then
		self.piracy.sonicX, self.piracy.sonicY = dad.x, dad.y
		-- BaseCharacter.set_x / set_y: the camera point moves with Boyfriend. The scale change
		-- (scale.set + updateHitbox) leaves x and y alone there, so the point is kept from here.
		local fx, fy = boy:focusPoint()
		self.piracy.boyBase = { x = boy.x, y = boy.y, fx = fx, fy = fy }
	end
	boy:setScale(0.3)
	boy:focusSet() -- (that scale's move is not one the camera point follows, see above)
	boy.zIndex = dad.zIndex - 1
end

function Rerun:piracyUpdate(dt: number)
	local pr = self.piracy
	-- the floating words bob and fade
	for i = #pr.waves, 1, -1 do
		local w = pr.waves[i]
		w.timer += dt
		w.alpha -= dt * 0.15
		if w.alpha <= 0 then
			w.label:Destroy()
			table.remove(pr.waves, i)
		end
	end
	for i = #pr.particles, 1, -1 do
		local p = pr.particles[i]
		p.sprite.y += p.vy * dt
		if p.sprite.alpha <= 0 then
			p.sprite:destroy()
			table.remove(pr.particles, i)
		end
	end
	-- Boyfriend's cage follows Sonic's hand while the first Sonic is on stage
	local dad, boy = self.stage:getCharacter("dad"), self.stage:getCharacter("boy")
	if dad and boy and dad.charId == "piracy-sonic" then
		local name = string.gsub(dad:getCurrentAnimation(), "%-alt$", "")
		local list = PIRACY_CAGE[name]
		local part = dad.curPart
		if list and part then
			local frame = (if part.getCurFrame then part:getCurFrame() else (part.animIndex or 1) - 1)
			for _, row in list do
				if frame < row[1] then
					boy.x = pr.sonicX + row[2]
					boy.y = pr.sonicY + row[3]
					boy.angle = row[4]
					local base = pr.boyBase
					if base then
						boy.cameraFocusX = base.fx + boy.x - base.x
						boy.cameraFocusY = base.fy + boy.y - base.y
						boy:focusSet()
					end
					break
				end
			end
		end
	end
end

local function slideText(self: any, t: any?, inward: boolean, secs: number?)
	if not t then
		return
	end
	local ease = Clock.Ease.elasticInOut
	self:track(self.clock:tweenProps(t, { y = t.y + (if inward then 1000 else -1000) }, secs or 0.5, ease))
	self:track(self.clock:tweenProps(t, { alpha = if inward then 1 else 0 }, if inward then 0.65 else 0.5, ease))
end

local function fadeText(self: any, t: any?)
	if t then
		self:track(self.clock:tweenProps(t, { alpha = 0 }, 0.5, Clock.Ease.elasticInOut))
	end
end

function Rerun:piracyStep(step: number)
	local pr = self.piracy
	local play = self.play
	local stage = self.stage
	local T = pr.texts
	local function setProps(names: { string }, a: number)
		for _, name in names do
			local p = findProp(stage, name)
			if p then
				p.alpha = a
			end
		end
	end
	if step == 3 then
		slideText(self, T[1], true)
	elseif step == 9 then
		slideText(self, T[2], true)
	elseif step == 11 then
		slideText(self, T[3], true)
	elseif step == 13 then
		slideText(self, T[4], true)
	elseif step == 23 then
		for i = 1, 4 do
			slideText(self, T[i], false)
		end
	elseif step == 160 then
		if pr.noise then
			pr.noise.alpha = 0.5
		end
		self.gameFx:flash(Color3.fromRGB(128, 0, 128), 1)
		pr.textSpawn = 4
	elseif step == 288 then
		pr.textSpawn = 12
	elseif step == 395 then
		self:track(self.clock:tweenProps(pr.black, { alpha = 0.5 }, 0.5))
	elseif step == 400 then
		slideText(self, T[5], true)
	elseif step == 404 then
		slideText(self, T[6], true)
	elseif step == 406 then
		slideText(self, T[7], true)
	elseif step == 409 then
		fadeText(self, T[5])
		fadeText(self, T[6])
		fadeText(self, T[7])
		slideText(self, T[8], true)
	elseif step == 410 then
		self:track(self.clock:tweenProps(pr.black, { alpha = 1 }, 0.75))
		self:track(self.clock:tween(0.7, 0, 1, nil, function() end, function()
			play.hudAlpha = 0
			self.gameAlpha = 0
		end))
		pr.textSpawn = 8
	elseif step == 412 then
		slideText(self, T[9], true)
	elseif step == 425 then
		for _, i in { 8, 9 } do
			local t = T[i]
			if t then
				self:track(self.clock:tweenProps(t, { y = t.y - 1000 }, 1, Clock.Ease.elasticInOut))
				fadeText(self, t)
			end
		end
	elseif step == 428 then
		self:track(self.clock:tweenProps(pr.black, { alpha = 0 }, 0.75))
		play.hudAlpha = 1
		self.gameAlpha = 1
		if pr.vignette then
			pr.vignette.alpha = 1
		end
		setProps({ "ground1" }, 0)
		setProps({ "vertbg", "vertbg2", "vertbg3", "1s0s" }, 1)
		if pr.noise then
			pr.noise.alpha = 0
		end
		local boy = stage:getCharacter("boy")
		if boy then
			boy.visible = not boy.visible
		end
		self.piracyHideIcon = true
	elseif step == 683 then
		self.gameFx.fadeAlpha = self.gameFx.fadeAlpha or 0
		self:track(self.clock:tween(0.3, 0, 1, nil, function(v)
			self.piracyBlackExtra = v
		end))
	elseif step == 686 then
		if pr.vignette then
			pr.vignette.alpha = 0
		end
		setProps({ "ground1" }, 1)
		setProps({ "vertbg", "vertbg2", "vertbg3", "1s0s" }, 0)
		pr.textSpawn = 12
	elseif step == 688 then
		self:track(self.clock:tween(0.6, 1, 0, Clock.Ease.linear, function(v)
			self.piracyBlackExtra = v
		end))
		self.piracyHideIcon = false
		local boy = stage:getCharacter("boy")
		if boy then
			boy.visible = not boy.visible
		end
	elseif step == 1072 then
		if pr.error then
			pr.error.visible = true
			pr.error.alpha = 1
		end
	elseif step == 1088 then
		if pr.error then
			pr.error.visible = false
		end
		pr.particlesOn = true
		setProps({ "foreground", "backgroundLayer1", "backgroundLayer2", "backgroundLayer3" }, 1)
		local boy = stage:getCharacter("boy")
		local fg = findProp(stage, "foreground")
		if boy then
			boy.zIndex = if fg then fg.zIndex + 1000 else 10000
		end
	end
end

function Rerun:piracyBeat(beat: number)
	local pr = self.piracy
	local play = self.play
	local dad = self.stage:getCharacter("dad")
	if beat % pr.textSpawn == 0 and dad and (dad.charId == "piracy-sonic" or dad.charId == "piracy-sonic2") then
		local label = BitmapText.label("rocodecoco")
		label.Name = "PiracyWord"
		label.TextSize = 32
		label.Gutter = 0
		label.TextColor3 = WHITE
		label.Text = PIRACY_LINES[math.random(1, #PIRACY_LINES)]
		label.ZIndex = (dad.zIndex or 200) + 1
		label.Parent = play.gameLayer
		local x, y = -240 + math.random() * 1490, -150 + math.random() * 850
		table.insert(pr.waves, { label = label, x = x, y = y, timer = 0, speed = 1 + math.random() * 1.5, alpha = 1 })
	end
	if pr.particlesOn then
		local p = ready("shared/stages/Third Party/particle")
			and Sprite.image(
				play.gameLayer,
				"shared/stages/Third Party/particle",
				WHITE,
				Vector2.new(200, 200),
				"particle"
			)
		if p then
			p.x, p.y = math.random(300, 3000), 900
			local bg3 = findProp(self.stage, "backgroundLayer3")
			p.zIndex = if bg3 then bg3.zIndex + 1 else 13
			local entry = { sprite = p, vy = -math.random(400, 700) }
			table.insert(pr.particles, entry)
			self:track(self.clock:tweenProps(p, { alpha = 0 }, 5))
		end
	end
end

function Rerun:renderPiracy(camera: any)
	local pr = self.piracy
	for _, p in pr.particles do
		p.sprite:render(camera)
	end
	-- the floating words are in the game world (they scroll with the camera)
	local z = if camera and camera.zoom then camera.zoom else 1
	local cx, cy = if camera then camera.scrollX else 0, if camera then camera.scrollY else 0
	for _, w in pr.waves do
		local y = w.y + math.sin(w.timer * w.speed) * 20
		local sx = GAME_W / 2 + (w.x - cx - GAME_W / 2) * z
		local sy = GAME_H / 2 + (y - cy - GAME_H / 2) * z
		w.label.Position = UDim2.fromScale(sx / GAME_W, sy / GAME_H)
		w.label.TextTransparency = 1 - math.clamp(w.alpha, 0, 1)
		w.label.Size = UDim2.fromScale(0, 0)
		w.label.AutomaticSize = Enum.AutomaticSize.XY
		if not w.scale then
			w.scale = Instance.new("UIScale")
			w.scale.Parent = w.label.Instance
		end
		w.scale.Scale = z
	end
end

function Rerun:resetPiracy()
	local pr = self.piracy
	for _, w in pr.waves do
		w.label:Destroy()
	end
	pr.waves = {}
	for _, p in pr.particles do
		p.sprite:destroy()
	end
	pr.particles = {}
	pr.particlesOn = false
	pr.textSpawn = 12
	pr.black.alpha = 0
	if pr.noise then
		pr.noise.alpha = 0
	end
	if pr.vignette then
		pr.vignette.alpha = 0
	end
	if pr.error then
		pr.error.visible = false
	end
	for _, t in pr.texts do
		t.y = (GAME_H - t.height) / 2 - 1000
		t.alpha = 0
	end
	self.piracyBlackExtra = 0
	self.piracyHideIcon = false
	self:piracyCage(false)
end

------------------------------------------------------------------------ songs/Enterprise.hxc

function Rerun:setupEnterprise()
	local play = self.play
	self:hideStockHud()
	self.hideOpponent = true -- moved 10000 px off the screen
	local L = self.layer
	local boy, dad, girl =
		self.stage:getCharacter("boy"), self.stage:getCharacter("dad"), self.stage:getCharacter("girl")
	if boy then
		boy.alpha = 0
	end
	if girl then
		girl.alpha = 0
	end
	if dad then
		dad.alpha = 1
	end
	if boy and boy.focusPoint then
		local fx, fy = boy:focusPoint()
		play.camGame:follow(fx, fy)
		play.camGame:snapToTarget()
	end
	local bg = ready("shared/stages/enterprise/bg")
		and Sprite.image(play.gameLayer, "shared/stages/enterprise/bg", WHITE, Vector2.new(16, 16), "bg")
	if bg then
		bg.x, bg.y = -550, -350
		bg.scaleX, bg.scaleY = 0.88, 0.88
		bg:centerOrigin()
		bg.alpha = 0
		bg.zIndex = -100
		self.entBg = bg
		table.insert(self.gameSprites, bg)
	end
	local bg2 = ready("shared/stages/enterprise/bg2")
		and Sprite.atlas(play.gameLayer, "shared/stages/enterprise/bg2", "bg2")
	if bg2 then
		bg2:addByPrefix("idle", "idle0", 48, true)
		bg2:play("idle", true)
		bg2.scaleX, bg2.scaleY = 3.6, 3.6
		bg2.x, bg2.y = 300, 200
		bg2.visible = false
		bg2.alpha = 0
		bg2.zIndex = -100
		self.entBg2 = bg2
		table.insert(self.gameSprites, bg2)
	end
	-- the Majin bar: the frame, the blue fill and the black part that grows as health drops
	local x, y = (GAME_W / 2 - 300) - 700, (GAME_H * 0.89 - 500) - 350
	local frame = hudImage(L, "shared/stages/enterprise/barra1", 849, "HP")
	local blue = hudImage(L, "shared/stages/enterprise/blue", 849, "HP")
	local clip = newClip(L, 849)
	local black = hudImage(clip.inner, "shared/stages/enterprise/black", 849, "HP")
	for _, s in { frame, blue, black } do
		if s then
			s.x, s.y = x, y
			s.scaleX, s.scaleY = 0.8, 0.8
			s:centerOrigin()
			table.insert(self.sprites, s)
		end
	end
	self.entBlack = black
	self.entClip = clip
	local icon = Hud.newIcon(L, if dad then dad.charId else "face", false)
	icon.scaleX, icon.scaleY = 0.8, 0.8
	icon:updateHitbox()
	icon.x, icon.y = (GAME_W / 2 - 300) - 250, (GAME_H * 0.89 - 600) - 10
	icon.zIndex = 850
	self.entIcon = icon
	table.insert(self.sprites, icon)
	local bubble = hudAtlas(play.overlayLayer, "shared/bubble", 100000, "bubble")
	if bubble then
		bubble:addByPrefix("Idle", "Idle", 15, false)
		bubble.visible = false
		self.entBubble = bubble
		table.insert(self.overSprites, bubble)
	end
	-- mortisShader (vcrsi.frag) on camGame and camHUD: dark edges and moving scan lines over the stage
	-- and the HUD, under the cutscene camera (the intro video, the black fade, the bubble)
	local vig = hudImage(play.overlayLayer, "shared/rerun/vcrVignette", 90000, "vcrVignette")
	if vig then
		vig:setGraphicSize(GAME_W, GAME_H)
		vig:updateHitbox()
		vig.x, vig.y = 0, 0
		table.insert(self.overSprites, vig)
	end
	local lines = hudImage(play.overlayLayer, "shared/rerun/vcrLines", 90001, "vcrLines")
	if lines then
		lines:setGraphicSize(GAME_W, lines.frameHeight)
		lines:updateHitbox()
		lines.x, lines.y = 0, 0
		self.entLines = lines
		self.entLinesTime = 0
		table.insert(self.overSprites, lines)
	end
end

-- vcrsi.frag: col *= 0.9 + 0.1 * sin(10 * iTime + uv.y * 700), so the lines drift down the screen
local VCR_PERIOD = GAME_H * 2 * math.pi / 700
function Rerun:updateEnterpriseLines(dt: number)
	local s = self.entLines
	if not s then
		return
	end
	self.entLinesTime += dt
	local shift = (self.entLinesTime * 10 / 700 * GAME_H) % VCR_PERIOD
	s.y = shift - VCR_PERIOD
end

function Rerun:renderEnterpriseBar(camera: any)
	local s = self.entBlack
	if not s then
		return
	end
	-- the black part (clipped from its left edge) covers the health that is gone
	local p = math.clamp(self.play.health / 2, 0, 1)
	local w = math.floor(s.frameWidth * (1 - p) + 0.5)
	local left = s.x + s.originX - s.originX * s.scaleX
	local top = s.y + s.originY - s.originY * s.scaleY
	placeClip(self.entClip, camera, left, top, w * s.scaleX, s.frameHeight * s.scaleY)
	s:render(camera)
end

function Rerun:entFade(s: any?, a: number, secs: number)
	if s then
		self.clock:cancelTweensOf(s)
		self:track(self.clock:tweenProps(s, { alpha = a }, secs, Clock.Ease.cubeOut))
	end
end

function Rerun:entKick(to: number, back: number, secs: number)
	self:zoomTo(to, 0.01, Clock.Ease.cubeOut, function()
		self:zoomTo(back, secs, Clock.Ease.cubeOut)
	end)
end

-- onTVMajin: 0 and 2 show Majin, 1 the boy
function Rerun:tvMajin(kind: number, step: number)
	local stage = self.stage
	local boy, dad, girl = stage:getCharacter("boy"), stage:getCharacter("dad"), stage:getCharacter("girl")
	local girlOn = step < 1664 and step >= 1070
	if kind == 1 then
		self:entKick(0.8, 0.45, 1.2)
		self:entFade(boy, 1, 0.7)
		self:entFade(dad, 0, 0.7)
		self:entFade(girl, 0, 0.7)
		if self.entBg and self.entBg.visible then
			self:entFade(self.entBg, 1, 0.7)
		end
		if self.entBg2 and self.entBg2.visible then
			self:entFade(self.entBg2, 1, 0.7)
		end
	else
		self:entKick(0.8, if kind == 2 then 0.55 else 0.6, 1.2)
		self:entFade(boy, 0, 0.8)
		self:entFade(dad, 1, 0.8)
		if girlOn then
			self:entFade(girl, 1, 0.8)
		end
		if self.entBg and self.entBg.visible then
			self:entFade(self.entBg, 0, 0.8)
		end
		if self.entBg2 and self.entBg2.visible then
			self:entFade(self.entBg2, 0, 0.8)
		end
	end
end

local ENT_TV_BOY = {
	[192] = true,
	[290] = true,
	[352] = true,
	[450] = true,
	[528] = true,
	[560] = true,
	[592] = true,
	[624] = true,
	[672] = true,
	[736] = true,
	[832] = true,
	[960] = true,
	[1024] = true,
	[1280] = true,
	[1472] = true,
}
local ENT_TV_MAJIN = {
	[256] = true,
	[322] = true,
	[384] = true,
	[512] = true,
	[544] = true,
	[576] = true,
	[607] = true,
	[640] = true,
	[704] = true,
	[767] = true,
	[896] = true,
}
local ENT_ZOOM = {
	[1135] = { 0.6, 0.2 },
	[1140] = { 0.65, 0.2 },
	[1145] = { 0.7, 0.2 },
	[1154] = { 0.55, 1.2 },
	[1784] = { 0.6, 0.2 },
	[1787] = { 0.7, 0.2 },
	[1790] = { 0.8, 0.2 },
	[1912] = { 0.6, 0.2 },
	[1915] = { 0.7, 0.2 },
	[1918] = { 0.8, 0.2 },
}
local MAJIN_BLUE = Color3.fromRGB(14, 5, 173)

function Rerun:enterpriseStep(step: number)
	local stage = self.stage
	local boy, dad, girl = stage:getCharacter("boy"), stage:getCharacter("dad"), stage:getCharacter("girl")
	if step == 128 then
		self:entKick(0.8, 0.6, 1.2)
	elseif ENT_TV_BOY[step] then
		self:tvMajin(1, step)
	elseif ENT_TV_MAJIN[step] then
		self:tvMajin(0, step)
	elseif step == 1408 then
		self:tvMajin(2, step)
	elseif step == 1025 or step == 1536 then
		self:entFade(boy, 0, 2)
		if self.entBg and self.entBg.visible then
			self:entFade(self.entBg, 0, 2)
		end
		if self.entBg2 and self.entBg2.visible then
			self:entFade(self.entBg2, 0, 2)
		end
	elseif step == 1070 then
		self:entFade(dad, 1, 2)
		self:entFade(girl, 1, 2)
		self:zoomTo(0.55, 1, Clock.Ease.cubeOut)
	elseif step == 768 or step == 1152 or step == 1665 then
		self.hudFx:flash(MAJIN_BLUE, 1)
	elseif step == 1664 then
		for _, c in { boy, dad } do
			if c then
				self.clock:cancelTweensOf(c)
				c.alpha = 1
			end
		end
		if girl then
			self.clock:cancelTweensOf(girl)
			girl.alpha = 0
		end
		self:zoomTo(0.5, 0.1, Clock.Ease.cubeOut)
		self.hudFx:flash(MAJIN_BLUE, 1)
		if self.entBg then
			self.entBg.visible = false
		end
		if self.entBg2 then
			self.entBg2.visible = true
			self.entBg2.alpha = 1
		end
		self:startEntTrails()
	elseif step == 1792 then
		self.hudFx:flash(MAJIN_BLUE, 1)
		self:entKick(0.9, 0.5, 0.8)
	elseif step == 1924 then
		self.hudFx:flash(MAJIN_BLUE, 1)
		self:entKick(0.9, 0.5, 1.4)
	elseif step == 2204 then
		self:entKick(0.8, 0.5, 1.2)
		self.hudFx:flash(MAJIN_BLUE, 1)
		for _, c in { boy, dad, girl, self.entBg, self.entBg2 } do
			if c and c.visible ~= false then
				self:entFade(c, 0, 2)
			end
		end
	end
	local z = ENT_ZOOM[step]
	if z then
		self:zoomTo(z[1], z[2], Clock.Ease.cubeOut)
	end
	-- showBubble: the speech bubble rises from the bottom
	if step == 1918 and self.entBubble then
		local b = self.entBubble
		b.visible = true
		b.alpha = 1
		b:play("Idle", true)
		b:updateHitbox()
		b.x = (GAME_W - b.width) / 2
		b.y = GAME_H + b.height
		self:track(self.clock:tweenProps(b, { y = (GAME_H - b.height) / 2 }, 1, Clock.Ease.cubeOut))
	end
end

------------------------------------------------------------------------ the stage scripts

function Rerun:setupStage()
	local play = self.play
	local stageId = play.stage.id
	-- sunky.hxc: four clouds drifting right
	if stageId == "sunky" then
		self.clouds = {}
		local spots = { { 1430, -550 }, { 700, -650 }, { -100, -630 }, { 250, -530 } }
		for i = 1, 4 do
			local path = "shared/stages/sunky/cloud" .. i
			if ready(path) then
				local c = Sprite.image(play.gameLayer, path, WHITE, Vector2.new(16, 16), "cloud")
				c.originX, c.originY = 0, 0
				c.scaleX, c.scaleY = 1.5, 1.5
				c.x, c.y = spots[i][1], spots[i][2]
				c.zIndex = -22
				table.insert(self.clouds, { sprite = c, speed = ({ 50, 30, 30, 50 })[i] })
				table.insert(self.gameSprites, c)
			end
		end
	end
	-- smoke.hxc: each background layer runs right to left in three copies; at step 1885 the smoke
	-- scenery gives way to the mirrors until step 2399
	if stageId == "smoke" then
		self:setupSmoke()
	end
	-- hide and seek.hxc: the darkening sheet, the fire, the scream and the hand
	self.hsFire = {}
	for _, name in { "FireBG", "fire_left", "fire_right" } do
		local p = findProp(play.stage, name)
		if p then
			table.insert(self.hsFire, { prop = p, y = p.y })
		end
	end
	if self.song == "hide-and-seek-v5" then
		local dark = Instance.new("Frame")
		dark.Name = "Darken"
		dark.BorderSizePixel = 0
		dark.BackgroundColor3 = BLACK
		dark.BackgroundTransparency = 1
		dark.Size = UDim2.fromScale(1, 1)
		dark.ZIndex = 1999990
		dark.Parent = play.gameLayer
		self.hsDark = { gui = dark, alpha = 0 }
		local scream = hudAtlas(play.overlayLayer, "shared/H", 50, "H")
		if scream then
			scream:addByPrefix("scream", "scream", 20, false)
			scream.visible = false
			self.hsScream = scream
			table.insert(self.overSprites, scream)
		end
		local hand = hudAtlas(play.overlayLayer, "shared/hand", 50, "hand")
		if hand then
			hand:addByPrefix("idle", "idle", 15, false)
			hand.visible = false
			self.hsHand = hand
			table.insert(self.overSprites, hand)
		end
	end
	if stageId == "piracy" then
		self:setupPiracy()
		local extra = Instance.new("Frame")
		extra.Name = "PiracyBlackExtra"
		extra.BorderSizePixel = 0
		extra.BackgroundColor3 = BLACK
		extra.BackgroundTransparency = 1
		extra.Size = UDim2.fromScale(1, 1)
		extra.ZIndex = 58
		extra.Parent = play.overlayLayer
		self.piracy.extra = extra
	end
	-- nes.hxc: the TV border sits on the HUD, over the whole screen
	local border = findProp(play.stage, "border")
	if border and stageId == "nes" then
		local path = propPicture(border)
		local copy = path and hudImage(self.layer, path, 5, "border")
		if copy then
			copy:setGraphicSize(GAME_W + 4, GAME_H + 4)
			copy:updateHitbox()
			copy.x, copy.y = -2, -2
			border.alpha = 0
			table.insert(self.sprites, copy)
		end
	end
end

local SMOKE_LAYERS = {
	{ "BG5", 250 },
	{ "BG4", 330 },
	{ "BG3", 378 },
	{ "BG2", 490 },
	{ "BG1", 1050 },
	{ "BG", 4000, "ground" },
}
local MIRROR_LAYERS = { { "floor", 3000 }, { "MIRRORS_BG", 3000 }, { "BGFront", 3000 } }

-- cloneRight: a copy of a prop just to the right of it
function Rerun:cloneRight(src: any): any?
	local path = propPicture(src)
	if not path then
		return nil
	end
	local c = Sprite.image(self.play.gameLayer, path, WHITE, Vector2.new(16, 16), src.propName)
	c.scaleX, c.scaleY = src.scaleX, src.scaleY
	c:updateHitbox()
	c.x, c.y = src.x + src.frameWidth * src.scaleX, src.y
	c.scrollX, c.scrollY = src.scrollX, src.scrollY
	c.pixelated = src.pixelated
	c.alpha = src.alpha
	c.zIndex = src.zIndex
	c.propName = src.propName
	c.propPath = src.propPath
	table.insert(self.gameSprites, c)
	return c
end

function Rerun:setupSmoke()
	local stage = self.stage
	self.smoke = { smokeSets = {}, mirrorSets = {}, smokeProps = {}, mirrorProps = {} }
	local sm = self.smoke
	for _, spec in SMOKE_LAYERS do
		local a = findProp(stage, spec[1])
		if a then
			local b = self:cloneRight(a)
			local c = b and self:cloneRight(b)
			if b and c then
				table.insert(sm.smokeSets, { a, b, c, speed = spec[2], ground = spec[3] == "ground" })
				table.insert(sm.smokeProps, b)
				table.insert(sm.smokeProps, c)
			end
			table.insert(sm.smokeProps, a)
		end
	end
	for _, name in { "BACKGROUND", "LIGHT" } do
		local p = findProp(stage, name)
		if p then
			table.insert(sm.smokeProps, p)
		end
	end
	for _, spec in MIRROR_LAYERS do
		local a = findProp(stage, spec[1])
		if a then
			local b = self:cloneRight(a)
			local c = b and self:cloneRight(b)
			if b and c then
				table.insert(sm.mirrorSets, { a, b, c, speed = spec[2] })
				table.insert(sm.mirrorProps, b)
				table.insert(sm.mirrorProps, c)
			end
			table.insert(sm.mirrorProps, a)
		end
	end
	local t = hudAtlas(self.play.overlayLayer, "shared/scrimbo-sm-transition", 50, "transition")
	if t then
		t:addByPrefix("transition", "transition", 20, false)
		t.visible = false
		sm.transition = t
		table.insert(self.overSprites, t)
	end
	self:smokeScenario(true)
end

-- smoke.hxc startCameraTween: the stage camera turns upside down (and back) with a sine ease. The HUD
-- stays upright. Here the stage layer is turned around the middle of the screen.
function Rerun:smokeTurn(target: number, secs: number)
	local layer = self.play.gameLayer
	local from = layer.Rotation
	if self.smokeTurnTween then
		self.smokeTurnTween:cancel()
	end
	self.smokeTurnTween = self:track(self.clock:tween(secs, 0, 1, nil, function(t)
		local eased = -0.5 * (math.cos(math.pi * t) - 1)
		layer.Rotation = from + (target - from) * eased
	end))
end

function Rerun:smokeScenario(useSmoke: boolean)
	local sm = self.smoke
	sm.active = useSmoke
	for _, p in sm.smokeProps do
		p.alpha = if useSmoke then 1 else 0
	end
	for _, p in sm.mirrorProps do
		p.alpha = if useSmoke then 0 else 1
	end
end

-- moveTriple / moveGroundTriple
local function moveTriple(set: any, dt: number, spawn: number, despawn: number)
	local m = set.speed * dt
	local a, b, c = set[1], set[2], set[3]
	local w = a.frameWidth * a.scaleX
	a.x -= m
	b.x -= m
	c.x -= m
	if a.x + w <= despawn then
		a.x = math.max(b.x, c.x) + w + spawn
	end
	if b.x + w <= despawn then
		b.x = math.max(a.x, c.x) + w + spawn
	end
	if c.x + w <= despawn then
		c.x = math.max(a.x, b.x) + w + spawn
	end
end

-- smoke.hxc rainShader (RuntimeRainShader on camGame, colour 0xCC3333): thin streaks falling over the
-- stage while the smoke scenario is on, from intensity 0.2 at the start of the song to 0.4 at the end.
-- A shader can't run here, so the streaks are thin frames over the stage, turned with it.
local RAIN_COLOR = Color3.fromRGB(235, 150, 150)
local RAIN_MAX = 400
function Rerun:updateSmokeRain(dt: number, on: boolean)
	local sm = self.smoke
	if not on then
		if sm.rain then
			sm.rain.Visible = false
		end
		return
	end
	if not sm.rain then
		local box = Instance.new("Frame")
		box.Name = "SmokeRain"
		box.BackgroundTransparency = 1
		box.BorderSizePixel = 0
		box.Size = UDim2.fromScale(1, 1)
		box.ClipsDescendants = true
		box.ZIndex = 1999000
		box.Parent = self.play.gameLayer
		sm.rain = box
		sm.drops = {}
	end
	sm.rain.Visible = true
	local len = self.play.songAudio and self.play.songAudio:length() or 0
	local pos = Conductor.instance.songPosition
	local k = if len > 0 then math.clamp(pos / len, 0, 1) else 0
	local want = math.floor((0.2 + 0.2 * k) * RAIN_MAX)
	local function rnd(a: number, b: number): number
		return a + math.random() * (b - a)
	end
	while #sm.drops < want do
		local f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.BackgroundColor3 = RAIN_COLOR
		local h = rnd(18, 46)
		f.Size = UDim2.fromScale(1.5 / GAME_W, h / GAME_H)
		f.ZIndex = 1999000
		f.Parent = sm.rain
		table.insert(sm.drops, {
			f = f,
			x = rnd(0, GAME_W),
			y = rnd(-GAME_H, GAME_H),
			h = h,
			v = rnd(1300, 1900),
			a = rnd(0.55, 0.85),
		})
	end
	for i, d in sm.drops do
		local show = i <= want
		d.f.Visible = show
		if show then
			d.y += d.v * dt
			if d.y > GAME_H then
				d.y = -d.h - rnd(0, 200)
				d.x = rnd(0, GAME_W)
			end
			d.f.Position = UDim2.fromScale(d.x / GAME_W, d.y / GAME_H)
			d.f.BackgroundTransparency = d.a
		end
	end
end

function Rerun:updateSmoke(dt: number)
	local sm = self.smoke
	-- the copies made for the scrolling belong to the smoke stage: they go when the song swaps to
	-- another stage (SC_StageChanger kills the old stage) and come back when it starts over
	local onSmoke = self.play.stage.id == "smoke"
	if sm.shown ~= onSmoke then
		sm.shown = onSmoke
		for _, sets in { sm.smokeSets, sm.mirrorSets } do
			for _, set in sets do
				set[2].visible = onSmoke
				set[3].visible = onSmoke
			end
		end
	end
	self:updateSmokeRain(dt, onSmoke and sm.active)
	if not onSmoke then
		return
	end
	if sm.active then
		for _, set in sm.smokeSets do
			if set.ground then
				moveTriple(set, dt, 0, -1400)
			else
				moveTriple(set, dt, 500, -1600)
			end
		end
	else
		for _, set in sm.mirrorSets do
			moveTriple(set, dt, 0, -1600)
		end
	end
end

function Rerun:stageStep(step: number)
	local stageId = self.play.stage.id
	local stage = self.stage
	-- nes.hxc
	if stageId == "nes" then
		local static, static2 = findProp(stage, "static"), findProp(stage, "static2")
		local dad, girl = stage:getCharacter("dad"), stage:getCharacter("girl")
		local function set(p: any?, a: number)
			if p then
				p.alpha = a
			end
		end
		if step == 874 or step == 1952 or step == 3399 then
			set(static2, 1)
		elseif step == 1162 then
			set(static2, 0)
		elseif step == 2207 then
			set(static2, 0)
			set(static, 1)
			if dad then
				dad.visible = false
			end
		elseif step == 3811 then
			set(static2, 0)
			set(static, 0)
			if girl then
				girl.visible = false
			end
			if dad then
				dad.visible = true
			end
		end
	end
	-- smoke.hxc (only in its own song: in multiplayer and other songs the stage keeps its first
	-- scenery, with no mirrors, transition or upside-down turns)
	if self.smoke and self.song == "smoke-and-mirrors" and not self.play.customVersus then
		local t = self.smoke.transition
		if step == 1040 and t then
			t.visible = true
			t.alpha = 1
			t:play("transition", true)
			t:setGraphicSize(GAME_W, GAME_H)
			t:updateHitbox()
			t:screenCenter()
		elseif step == 1056 and t then
			t.visible = false
		elseif step == 1885 then
			self:smokeScenario(false)
		elseif step == 2399 then
			self:smokeScenario(true)
		elseif step == 16 or step == 1952 then
			self:smokeTurn(180, if step == 16 then 0.5 else 0.8)
		elseif step == 32 or step == 2007 then
			self:smokeTurn(0, if step == 32 then 0.5 else 0.8)
		end
	end
	-- twist2.hxc
	if stageId == "twist2" and step == 1640 then
		local dad, boy = stage:getCharacter("dad"), stage:getCharacter("boy")
		if dad then
			local y = dad.y
			dad.y = y + 100
			if boy then
				boy.y = y + 100
			end
		end
	end
	-- hide and seek.hxc
	if self.hsDark then
		if step == 129 or step == 130 then
			if (self.hsPhase or 0) < 2 then
				self.hsPhase = 1
				self.hsDark.alpha = 0.65
				self:hideFire()
			end
		elseif step == 258 and self.hsPhase ~= 2 then
			self.hsPhase = 2
			self:track(self.clock:tween(2.5, self.hsDark.alpha, 0, Clock.Ease.cubeInOut, function(v)
				self.hsDark.alpha = v
			end))
			for _, f in self.hsFire do
				f.prop.y = f.y + 900
				f.prop.alpha = 0
				if f.prop.hasAnimation and f.prop:hasAnimation("fire") then
					f.prop:play("fire", true)
				end
				self:track(self.clock:tweenProps(f.prop, { y = f.y, alpha = 1 }, 2.5, Clock.Ease.cubeInOut))
			end
		elseif step == 1536 and self.hsScream then
			local s = self.hsScream
			s.visible = true
			s.alpha = 1
			s:play("scream", true)
			s:setGraphicSize(GAME_W, GAME_H)
			s:updateHitbox()
			s:screenCenter()
		elseif step == 1545 and self.hsScream then
			self.hsScream.visible = false
		elseif step == 1952 and self.hsHand then
			local h = self.hsHand
			h.visible = true
			h.alpha = 1
			h:play("idle", true)
			h:updateHitbox()
			h:screenCenter()
		end
	end
end

function Rerun:hideFire()
	for _, f in self.hsFire do
		self.clock:cancelTweensOf(f.prop)
		f.prop.y = f.y + 900
		f.prop.alpha = 0
	end
end

------------------------------------------------------------------------ events

function Rerun:track(h: any)
	table.insert(self.handles, h)
	return h
end

-- ShowImageEvent.hxc (this mod's own): a picture from images/Showimage on the HUD
function Rerun:showImage(v: any)
	local s = hudImage(self.layer, "shared/Showimage/" .. tostring(v.image or "GGMU"), 1000, "image")
	if not s then
		return
	end
	s.x, s.y = tonumber(v.x) or 0, tonumber(v.y) or 0
	local scale = tonumber(v.scale) or 1
	s.scaleX, s.scaleY = scale, scale
	local entry = { sprite = s }
	table.insert(self.images, entry)
	local fadeIn = v.fadeIn ~= false
	if fadeIn then
		s.alpha = 0
		self:track(self.clock:tweenProps(s, { alpha = 1 }, tonumber(v.fadeInTime) or 0.4))
	end
	if v.shake == true then
		local baseX = s.x
		local strength = tonumber(v.shakeStrength) or 5
		local speed = tonumber(v.shakeSpeed) or 0.05
		self:track(self.clock:tweenProps(s, { x = baseX + strength }, speed, nil, function()
			self:track(self.clock:tweenProps(s, { x = baseX - strength }, speed, nil, function()
				self:track(self.clock:tweenProps(s, { x = baseX }, speed))
			end))
		end))
	end
	local function remove()
		local i = table.find(self.images, entry)
		if i then
			table.remove(self.images, i)
			s:destroy()
		end
	end
	self:track(self.clock:wait(tonumber(v.stay) or 0.6, function()
		if v.fadeOut ~= false then
			self:track(self.clock:tweenProps(s, { alpha = 0 }, tonumber(v.fadeOutTime) or 0.4, nil, remove))
		else
			remove()
		end
	end))
end

-- TransitionEvent.hxc: a picture over the HUD for a moment
function Rerun:transition(v: any)
	if self.transitionPic then
		self.transitionPic.sprite:destroy()
		local i = table.find(self.images, self.transitionPic)
		if i then
			table.remove(self.images, i)
		end
		self.transitionPic = nil
	end
	local s = hudImage(self.layer, "shared/" .. tostring(v.v1 or ""), 1000, "transition")
	if not s then
		return
	end
	s.x, s.y = -600, -300
	s.scaleX, s.scaleY = 3, 3
	s:updateHitbox()
	s.alpha = 0
	s.pixelated = true
	local entry = { sprite = s }
	self.transitionPic = entry
	table.insert(self.images, entry)
	local wait = tonumber(v.v2) or 1
	self:track(self.clock:tweenProps(s, { alpha = 1 }, 0.2, nil, function()
		self:track(self.clock:wait(wait, function()
			if self.transitionPic == entry then
				self.transitionPic = nil
				local i = table.find(self.images, entry)
				if i then
					table.remove(self.images, i)
				end
				s:destroy()
			end
		end))
	end))
end

function Rerun:songEvent(e: any)
	local kind, v = e.kind, e.value
	local play = self.play
	if type(v) ~= "table" then
		v = {}
	end
	if kind == "HUDZoomPulse" then
		-- CameraBepEvent.hxc: the HUD zooms in, then back out
		local ease = ({
			quartin = Clock.Ease.quartIn,
			quartout = Clock.Ease.quartOut,
			bounceout = Clock.Ease.bounceOut,
			sineinout = Clock.Ease.sineInOut,
		})[string.lower(tostring(v.ease or ""))] or Clock.Ease.linear
		local cam = play.camHUD
		if self.hudZoom then
			self.hudZoom:cancel()
		end
		local zoomOut, outSecs = tonumber(v.zoomOut) or 1, tonumber(v.durationOut) or 0.7
		self.hudZoom = self:track(
			self.clock:tween(tonumber(v.durationIn) or 0.5, cam.zoom, tonumber(v.zoomIn) or 1.05, ease, function(z)
				cam.zoom = z
			end, function()
				self.hudZoom = self:track(self.clock:tween(outSecs, cam.zoom, zoomOut, ease, function(z)
					cam.zoom = z
				end))
			end)
		)
	elseif kind == "extra-events-cameraFlashEvent" then
		if not Preferences.flashingLights then
			return
		end
		local code = tonumber(v.color) or 12
		local color = EVENT_COLORS[code] or WHITE
		if code == 11 then
			return
		end
		local fx = if v.applyToHud == true then self.hudFx else self.gameFx
		fx:flash(color, stepSeconds(tonumber(v.duration) or 1))
	elseif kind == "extra-events-cameraFadeEvent" then
		local fx = if v.applyToHud == true then self.hudFx else self.gameFx
		local code = tonumber(v.color) or 0
		if code == 11 then
			fx.fadeAlpha, fx.fadeDuration = 0, 0
		else
			fx:fade(
				EVENT_COLORS[code] or BLACK,
				stepSeconds(tonumber(v.duration) or 4),
				v.shouldFadeIn == true,
				nil,
				true
			)
		end
	elseif kind == "Flash Camera" or kind == "Red Flash Camera" then
		local secs = tonumber(v.v1 or v.value1) or 0.5
		if secs <= 0 then
			secs = 0.5
		end
		self.flashFx:flash(if kind == "Flash Camera" then WHITE else Color3.fromRGB(255, 0, 0), secs, nil, true)
	elseif kind == "HUDFadeEvent" then
		local secs = stepSeconds(tonumber(v.duration) or 4)
		local target = if v.shouldFadeIn == true then 1 else 0
		local hud = tonumber(v.hud) or 0
		if hud == 0 then
			self:fadeHud(target, secs, if target == 0 then Clock.Ease.quadInOut else nil)
		elseif hud == 1 and play.hud then
			local from = play.hud.barAlpha or 1
			if self.hud.kind then
				return -- the stock bar is already hidden here
			end
			self:track(self.clock:tween(secs, from, target, nil, function(a)
				play.hud.barAlpha = a
			end))
		elseif hud == 2 then
			self:track(self.clock:tween(secs, self.strumAlpha or 1, target, nil, function(a)
				self.strumAlpha = a
			end))
		end
	elseif kind == "Lyrics" and self.song == "top-loader" then
		-- the user asked for Top Loader without its subtitles (every other song keeps them)
		self.lyrics.Visible = false
	elseif kind == "Lyrics" then
		-- LyricsEvent.hxc: one line at y 610 until the next, tinted by v2 (a hex colour) when given
		local text = tostring(v.v1 or v.value1 or "")
		self.lyrics.Text = text
		self.lyrics.Visible = text ~= ""
		local hex = string.gsub(string.gsub(tostring(v.v2 or v.value2 or ""), "^#", ""), "^0x", "")
		if text ~= "" and string.match(hex, "^%x%x%x%x%x%x$") then
			self.lyrics.TextColor3 = Color3.fromRGB(
				tonumber(string.sub(hex, 1, 2), 16) or 255,
				tonumber(string.sub(hex, 3, 4), 16) or 255,
				tonumber(string.sub(hex, 5, 6), 16) or 255
			)
		end
	elseif kind == "extra-events-addLyricsEvent" then
		-- addLyricsEvent.hxc: the font, size, colors and border come with each line
		local font = string.lower(tostring(v.font or "vcr"))
		local t = self:lyricFont(font)
		if t ~= self.addLyrics then
			self.addLyrics.Visible = false
			self.addLyrics = t
		end
		local text = tostring(v.text or "")
		-- new FlxText(0, 0, FlxG.width): long lines wrap at the screen's width
		t.Text = text
		t.Visible = text ~= ""
		t.TextSize = tonumber(v.fontSize) or 32
		t.Outline = tonumber(v.borderSize) or 1.25
		t.TextColor3 = EVENT_COLORS[tonumber(v.textColor) or 12] or WHITE
		t.OutlineColor = EVENT_COLORS[tonumber(v.textBorderColor) or 0] or BLACK
		t.TextTransparency = 1 - (tonumber(v.opacity) or 1)
		self.addLyricsCentered = v.isCentered == true
	elseif kind == "PlayVideo" then
		self:playVideo(v, e.time or 0)
	elseif kind == "Camera Twist" then
		self:cameraTwist(tonumber(v["Value 1"]) or 0, tonumber(v["Value 2"]) or 0)
	elseif kind == "Scroll Switch" then
		self:scrollSwitch()
	elseif kind == "SunkyMechanic" then
		self:sunkyMechanic(v)
	elseif kind == "ZalgoHUDEvent" then
		self:zalgoEvent(v)
	elseif kind == "camBetter" then
		-- CameraFollowCharacter.hxc: follow a character (with an offset), and lean with its notes
		play.camGame.targetOffsetX, play.camGame.targetOffsetY = 0, 0
		local char = tostring(v.char or "bf")
		if char == "other" then
			self.camFollow = nil
			play.camGame:follow(tonumber(v.xPos) or 0, tonumber(v.yPos) or 0)
		else
			self.camFollow = {
				slot = if char == "dad" then "dad" elseif char == "gf" then "girl" else "boy",
				side = char,
				keep = v.focused == true,
				notes = v.noteFollow == true,
				noteOffset = tonumber(v.noteOffset) or 30,
				x = tonumber(v.xPos) or 0,
				y = tonumber(v.yPos) or 0,
				once = true,
				timer = 0,
			}
		end
	elseif kind == "cam-movement-offset" then
		local n = tonumber(v.offsetValue)
		if n and NOTE_CAMERA[self.song] == 20 then
			self.noteCamera = n
		end
	elseif kind == "AdjustStageProp" then
		-- AdjustStagePropAction.hxc: a prop fades to a new opacity (a second, quadOut)
		local p = findProp(self.stage, tostring(v.propName or ""))
		if p then
			if self.propStart[p] == nil then
				self.propStart[p] = p.alpha
			end
			self.clock:cancelTweensOf(p)
			self:track(self.clock:tweenProps(p, { alpha = tonumber(v.alpha) or 1 }, 1, Clock.Ease.quadOut))
		end
	elseif kind == "All Character Alpha Changer" then
		local target = string.lower(tostring(v.target or "all"))
		local a = tonumber(v.alpha) or 1
		local secs = tonumber(v.duration) or 4
		local list = if target == "all" then { "boy", "dad", "girl" } else { slotOf(target) }
		for _, slot in list do
			local c = slot and self.stage:getCharacter(slot)
			if c then
				self.clock:cancelTweensOf(c)
				if v.ease == "INSTANT" then
					c.alpha = a
				else
					self:track(self.clock:tweenProps(c, { alpha = a }, secs, easeOf(v.ease or "linear")))
				end
			end
		end
	elseif kind == "PA HIGH EFFORT | ColorCharacter" and (v.color == "White" or v.color == "Normal") then
		-- ChangeColorCharacter.hxc: "White" fills the character with white (a white copy of its sheets is
		-- drawn in its place), "Normal" takes that away
		local slot = slotOf(v.character)
		if slot then
			self:setSilhouette(slot, v.color == "White")
		end
	elseif kind == "PA HIGH EFFORT | ColorCharacter" then
		local slot = slotOf(v.character)
		local c = slot and self.stage:getCharacter(slot)
		local color = NAMED_COLORS[string.lower(tostring(v.color or "white"))] or hexColor(v.color) or WHITE
		if c then
			local secs = stepSeconds(tonumber(v.duration) or 0)
			if secs <= 0 then
				c.color = color
			else
				self:track(self.clock:tweenColor(c, secs, c.color or WHITE, color))
			end
		end
	elseif kind == "ShowImageEvent" then
		self:showImage(v)
	elseif kind == "transition" then
		self:transition(v)
	elseif kind == "CinematicBarsEvent" or kind == "CinematicBarsEvent1" then
		local color = hexColor(v.hexcolor) or BLACK
		local target = (GAME_H / 2) * (tonumber(v.size) or 0)
		for _, bar in self.bars do
			bar.gui.BackgroundColor3 = color
			if bar.tween then
				bar.tween:cancel()
			end
			if v.tweenBars == false then
				bar.size = target
			else
				local secs = Conductor.instance:beatLengthMs() / 4 / 1000 * (tonumber(v.time) or 0)
				bar.tween = self:track(self.clock:tween(secs, bar.size, target, easeOf(v.tweenEase), function(s)
					bar.size = s
				end))
			end
		end
	elseif kind == "Set Cam Zoom" then
		local z = tonumber(v.v1 or v.value1)
		if z then
			play.currentCameraZoom = z
			play.stageZoom = z
		end
	elseif kind == "HideSpecialHP" then
		self:setSpecialAlpha(0)
	elseif kind == "ShowSpecialHP" then
		self:setSpecialAlpha(1)
	elseif kind == "FocusCamera" and self.song == "powerjack" and self.pj then
		-- Powerjack.hxc: each fight frames the two sides its own way
		local char = tonumber(v.char) or (if type(e.value) == "number" then e.value else 0)
		local zooms = ({ { 0.5, 1 }, { 0.95, 0.95 }, { 1, 0.5 } })[self.pj.fight]
		if char == 0 or char == 1 then
			self:zoomTo(zooms[char + 1], 1, Clock.Ease.cubeOut)
		end
	end
end

------------------------------------------------------------------------ hooks

-- the song's videos (PlayVideo events, and Stranger Danger's opening) load with the song
function Rerun:prefetch()
	local chart = self.play.chart
	for _, e in (chart and chart.events) or {} do
		local v = e.value
		if e.kind == "PlayVideo" and type(v) == "table" and type(v.path) == "string" then
			Cutscene.prefetch(v.path)
		end
	end
	if self.song == "stranger-danger" then
		Cutscene.prefetch("SD Scene")
	end
	-- the white copies that ColorCharacter puts in a character's place: made once now and let go, so
	-- their pictures load with the song and stay ready (Engine/Warm) instead of coming in blank
	local whiteSlots = {}
	for _, e in (chart and chart.events) or {} do
		local v = e.value
		if e.kind == "PA HIGH EFFORT | ColorCharacter" and type(v) == "table" and v.color == "White" then
			local slot = slotOf(v.character)
			if slot then
				whiteSlots[slot] = true
			end
		end
	end
	for slot in whiteSlots do
		local ids = {}
		for id in (self.stage.charCache and self.stage.charCache[slot]) or {} do
			ids[id] = true
		end
		local cur = self.stage:getCharacter(slot)
		if cur then
			ids[cur.charId] = true
		end
		for id in ids do
			local ok, c = pcall(Character.new, self.play.gameLayer, id .. "-silhouette", slot)
			if ok and c then
				c:destroy()
			end
		end
	end
end

-- SpacedStrumline.hxc (onCountdownStart): the player's arrows sit against the right edge of the screen,
-- the same gap from it as the opponent's arrows have from the left edge
function Rerun:spaceStrumline()
	-- (not with the touch "Arrows" controls, like the original's mobile version)
	if self.play.arrowControls then
		return
	end
	local line = self.play.playerStrumline
	if not line or not line.strums or #line.strums == 0 then
		return
	end
	local left, right = math.huge, -math.huge
	for _, st in line.strums do
		left = math.min(left, st.relX)
		right = math.max(right, st.relX + (st.width or 0))
	end
	line:setPosition(GAME_W - (right - left) - 48, line.y)
end

function Rerun:reset()
	-- a restart puts Fiddle Riddle's receptors back where they started
	local sl = self.sunkyLaneState
	if sl then
		sl.grabbed = nil
		for d = 0, 3 do
			self.clock:cancelTweensOf(sl.off[d])
			sl.off[d].x, sl.off[d].y = 0, 0
		end
	end
	if self.smokeTurnTween then
		self.smokeTurnTween:cancel()
		self.smokeTurnTween = nil
	end
	self.play.gameLayer.Rotation = 0
	if self.gameShake then
		self.gameShake.left = 0
		self:updateGameShake(0)
	end
	self:clearEntTrails()
	self:clearHsGhosts()
	self:clearScrimboRun()
	for _, h in self.handles do
		h:cancel()
	end
	self.handles = {}
	for _, img in self.images do
		img.sprite:destroy()
	end
	self.images = {}
	self.transitionPic = nil
	self.propStart = self.propStart or {}
	for p, a in self.propStart do
		p.alpha = a
	end
	self.propStart = {}
	self.lyrics.Visible = false
	self.addLyrics.Visible = false
	self.camFollow = nil
	self.noteCamera = NOTE_CAMERA[self.song]
	self:spaceStrumline()
	self.strumAlpha = 1
	for _, bar in self.bars do
		bar.size = 0
	end
	self.gameFx.fadeAlpha, self.gameFx.fadeDuration, self.gameFx.flashAlpha = 0, 0, 0
	self.hudFx.fadeAlpha, self.hudFx.fadeDuration, self.hudFx.flashAlpha = 0, 0, 0
	self.topFx.flashAlpha = 0
	self.flashFx.flashAlpha = 0
	self.lastStep, self.lastBeat = -1, -1
	self.play.hudAlpha = 1
	if self.piracy then
		self:resetPiracy()
	end
	self:clearVideos()
	self:clearTwist()
	if self.song == "stranger-danger" and not self.playedIntroVideo then
		self.playedIntroVideo = true
		self:startIntroVideo()
	end
	for slot in self.silhouettes or {} do
		self:setSilhouette(slot, false)
	end
	if self.scrollSwitched then
		self.scrollSwitched = false
		local y = if Preferences.downscroll then GAME_H - 110 - STRUM_Y_OFFSET else STRUM_Y_OFFSET
		for _, line in { self.play.playerStrumline, self.play.opponentStrumline } do
			if line then
				line.downscroll = Preferences.downscroll
				line:setPosition(line.x, y)
				for _, st in line.strums or {} do
					st.angle = 0
				end
			end
		end
	end
	if self.hud.kind == "zalgo" then
		self.hud.alpha = 1
		if self.hud.zFrame then
			self.hud.zFrame:play("static", true)
		end
	end
	-- nes.hxc resetScene: both statics hidden, everyone on stage
	if self.play.stage.id == "nes" then
		for _, name in { "static", "static2" } do
			local p = findProp(self.stage, name)
			if p then
				p.alpha = 0
			end
		end
		for _, slot in { "dad", "girl" } do
			local c = self.stage:getCharacter(slot)
			if c then
				c.visible = true
			end
		end
	end
	if self.song == "powerjack" then
		self.gameAlpha = 0
		self.play.health = 2
		for _, b in self.pjBars or {} do
			b.y = b.start
		end
		if self.pj then
			self.pj.segment, self.pj.gemTarget, self.pj.fight = 5, "idle_green", 1
		end
		local cam, c = self.pjComicCam, self.pjComic
		if cam then
			cam.scrollX, cam.scrollY, cam.zoom, cam.alpha = 0, 0, 1, 1
			if c.transition then
				c.transition.y = c.start
			end
			for _, name in { "comic", "comic1", "comic2", "comic3" } do
				if c[name] then
					c[name].visible = false
					c[name].alpha = 1
				end
			end
		end
	else
		self.gameAlpha = 1
	end
	if self.twBlack then
		self.twBlack.alpha = 1
	end
	if self.hsDark then
		self.hsDark.alpha = 0
		self.hsPhase = 0
	end
	if self.smoke then
		self:smokeScenario(true)
		if self.smoke.transition then
			self.smoke.transition.visible = false
		end
	end
	self.strumFade = 1
	self.fiddleFaded = false
	self:setSpecialAlpha(1)
end

-- FixAnimHoldNote.hxc (every step once the song has started): while a long note is held, the singer
-- plays its sing animation again, so it keeps moving instead of freezing on the last frame
local function plainKind(k: any): boolean
	return k == nil or k == ""
end
function Rerun:fixAnimHoldNote()
	local play = self.play
	if play.startingSong then
		return
	end
	local stage = self.stage
	local dad, boy, girl = stage:getCharacter("dad"), stage:getCharacter("boy"), stage:getCharacter("girl")
	local function held(h: any): boolean
		return h.alive and h.hitNote and not h.missedNote and (h.sustainLength or 0) > 0
	end
	local function kindOf(h: any): any
		return h.note and (h.note.kind or (h.note.noteData and h.note.noteData.kind))
	end
	local function oppSustain(h: any)
		local k = kindOf(h)
		if dad and (plainKind(k) or k == "Glitch Note") then
			dad:playSingAnimation(h.direction, false)
		end
	end
	local function playerSustain(h: any)
		local k = kindOf(h)
		if plainKind(k) then
			if boy then
				boy:playSingAnimation(h.direction, false)
			end
		elseif (k == "GF Sing" or k == "GIRL Sing") and girl then
			girl:playSingAnimation(h.direction, false)
		end
	end
	for _, h in (play.opponentStrumline and play.opponentStrumline.holdNotes) or {} do
		if held(h) then
			if dad and dad.isSinging and dad:isSinging() then
				dad.holdTimer = 0
				oppSustain(h)
			end
			if girl then
				girl.holdTimer = 0
				oppSustain(h)
			end
		end
	end
	for _, h in (play.playerStrumline and play.playerStrumline.holdNotes) or {} do
		if held(h) then
			if boy and boy.isSinging and boy:isSinging() then
				boy.holdTimer = 0
				playerSustain(h)
			end
			if girl then
				girl.holdTimer = 0
				playerSustain(h)
			end
		end
	end
end

function Rerun:onTime(beat: number, step: number)
	if step > self.lastStep then
		self:fixAnimHoldNote()
		for s = math.max(self.lastStep + 1, step - 8), step do
			if self.song == "twisted" then
				self:twistedStep(s)
			elseif self.song == "powerjack" then
				self:powerjackStep(s)
			elseif self.song == "enterprise" then
				self:enterpriseStep(s)
			end
			self:stageStep(s)
			if self.piracy then
				self:piracyStep(s)
			end
			if self.twist and self.twist.on then
				self:twistStep(s)
			end
		end
		self.lastStep = step
	end
	if beat > self.lastBeat then
		if self.piracy and beat >= 0 then
			self:piracyBeat(beat)
		end
		if self.song == "powerjack" then
			for b = math.max(self.lastBeat + 1, beat - 2), beat do
				self:powerjackBeat(b)
			end
		end
		if self.twist and self.twist.on and beat >= 0 then
			self:twistBeat(beat)
		end
		self.lastBeat = beat
	end
	-- Fiddle-Riddle.hxc: the opponent's arrows fade out over a second once the song starts
	if self.song == "fiddle_riddle" and not self.fiddleFaded and step >= 0 then
		self.fiddleFaded = true
		self:track(self.clock:tween(1, 1, 0, nil, function(a)
			self.strumFade = a
		end))
	end
end

-- "play-anim" notes (PlayAnimationNote.hxc): the singer plays the note's animation instead
local function noteAnim(n: any): (string?, boolean)
	local params = n.noteData and n.noteData.params
	if not (n.noteData and n.noteData.kind == "play-anim") then
		return nil, false
	end
	local anim, force = "idle", false
	for _, p in params or {} do
		local name = p.n or p.name
		local value = if p.v ~= nil then p.v else p.value
		if name == "animation" and value ~= nil then
			anim = tostring(value)
			break -- the script stops at the first parameter it reads
		elseif name == "force" and value ~= nil then
			force = value == true or value == 1
			break
		end
	end
	return anim, force
end

function Rerun:noteHit(n: any, slot: string)
	if self.play.stage.id == "hide and seek" then
		self:hsDoubleNote(n, slot)
	end
	local anim, force = noteAnim(n)
	if anim then
		local c = self.stage:getCharacter(slot)
		if c and c.hasAnimation and c:hasAnimation(anim) then
			-- PlayAnimationNote.charPlayAnim: the name joins ignoreExclusionPref so the next one gets through
			c.canPlayOtherAnims = true
			c.ignoreExclusionPref = c.ignoreExclusionPref or { "sing" }
			if not table.find(c.ignoreExclusionPref, anim) then
				table.insert(c.ignoreExclusionPref, anim)
			end
			c:playAnimation(anim, force, force)
			c.holdTimer = 0
		end
	end
	-- CamMovementModule.hxc: the camera leans the way the note points
	local lean = self.noteCamera
	local cam = self.play.camGame
	if lean then
		cam.targetOffsetX, cam.targetOffsetY = 0, 0
		local d = n.direction
		if d == 0 then
			cam.targetOffsetX = -lean
		elseif d == 1 then
			cam.targetOffsetY = lean
		elseif d == 2 then
			cam.targetOffsetY = -lean
		elseif d == 3 then
			cam.targetOffsetX = lean
		end
	end
	-- camBetter with "follow notes" on: lean for the followed side's notes for a moment
	local f = self.camFollow
	if f and f.notes and ((f.side == "dad" and slot == "dad") or (f.side == "bf" and slot == "boy")) then
		f.timer = 0
		cam.targetOffsetX, cam.targetOffsetY = 0, 0
		local d, o = n.direction, f.noteOffset
		if d == 0 then
			cam.targetOffsetX = -o
		elseif d == 1 then
			cam.targetOffsetY = o
		elseif d == 2 then
			cam.targetOffsetY = -o
		elseif d == 3 then
			cam.targetOffsetX = o
		end
	end
end

-- stages/hide and seek.hxc: a chord (two notes at the same time in different lanes) leaves a ghost of
-- the singer playing the first note's pose, red for the opponent and light blue for the player, that
-- slides 40 px the first note's way and fades out over 0.75 s
local HS_DIRS = { "LEFT", "DOWN", "UP", "RIGHT" }
local HS_GHOST_COLOR = { dad = Color3.fromRGB(255, 40, 40), boy = Color3.fromRGB(90, 225, 255) }

function Rerun:hsDoubleNote(n: any, slot: string)
	local c = self.stage:getCharacter(slot)
	if not c then
		return
	end
	self.hsLast = self.hsLast or {}
	local last = self.hsLast[slot]
	local dir = (n.direction or 0) % 4
	local kind = n.noteData and n.noteData.kind
	if last and last.time == n.strumTime and last.dir ~= dir and last.kind == kind then
		self:hsGhost(slot, c, last.anim, last.dir)
	end
	self.hsLast[slot] = {
		time = n.strumTime,
		dir = dir,
		kind = kind,
		anim = "sing" .. HS_DIRS[dir + 1] .. (c.idleSuffix or ""),
	}
end

function Rerun:hsGhost(slot: string, c: any, anim: string, dir: number)
	self.hsGhosts = self.hsGhosts or {}
	local g = self.hsGhosts[slot]
	if g and g.charId ~= c.charId then
		g.char:destroy()
		g = nil
	end
	if not g then
		local ok, ch = pcall(Character.new, self.play.gameLayer, c.charId, slot)
		if not ok or not ch then
			return
		end
		g = { char = ch, charId = c.charId }
		self.hsGhosts[slot] = g
	end
	local ghost = g.char
	if g.tween then
		g.tween:cancel()
	end
	ghost.canPlayOtherAnims = true
	ghost:playAnimation(anim, true, true)
	if ghost.scale ~= c.scale then
		ghost:setScale(c.scale)
	end
	ghost.x, ghost.y = c.x + 20, c.y + 20
	ghost.flipX = c.flipX
	ghost.scrollX, ghost.scrollY = c.scrollX, c.scrollY
	ghost.zIndex = (c.zIndex or 0) - 1
	ghost.color = HS_GHOST_COLOR[slot]
	ghost.alpha = 1
	ghost.visible = true
	local tx, ty = ghost.x, ghost.y
	if dir == 0 then
		tx -= 40
	elseif dir == 1 then
		ty += 40
	elseif dir == 2 then
		ty -= 40
	else
		tx += 40
	end
	g.tween = self:track(self.clock:tweenProps(ghost, { alpha = 0, x = tx, y = ty }, 0.75, Clock.Ease.quadOut))
end

function Rerun:renderHsGhosts(camera: any, dt: number?)
	for _, g in self.hsGhosts or {} do
		local ch = g.char
		if dt and ch.curPart then
			ch.curPart:update(dt)
		end
		ch:render(camera)
	end
end

function Rerun:clearHsGhosts()
	for _, g in self.hsGhosts or {} do
		g.char:destroy()
	end
	self.hsGhosts = nil
	self.hsLast = nil
end

-- characters/ct.hxc and ct-crazy.hxc: every note hit while Tails is on stage takes a little health
local NOTE_DRAIN = { ct = { 0.3, 0.01 }, ["ct-crazy"] = { 0.2, 0.02 } }

function Rerun:characterDrain()
	local play = self.play
	for _, slot in { "boy", "dad", "girl" } do
		local c = self.stage:getCharacter(slot)
		local d = c and NOTE_DRAIN[c.charId]
		if d and play.health > d[1] then
			play.health -= d[2]
		end
	end
end

function Rerun:playerNoteHit(n: any)
	self:noteHit(n, "boy")
	self:characterDrain()
end

function Rerun:playerNoteMiss(_n: any) end

-- characters/nes.hxc and piracy-sonic-final.hxc: their glitch notes ("Alt Animation" and "alt2") shake
-- the stage camera a little (camGame.shake(0.003, 0.08)); the glitch shader itself is left out
local GLITCH_SHAKERS = { nes = true, ["piracy-sonic-final"] = true }

function Rerun:shakeGame(intensity: number, secs: number)
	self.gameShake = { intensity = intensity, left = secs }
end

------------------------------------------------------------------------ events/CameraTwistEvent.hxc

-- Camera Twist: on every beat the game and the HUD tip over by a degree, one way then the other, and
-- slide a pixel; the HUD also bobs up 6 px on each beat's first step and back down on its third.
-- Value 2 at 0 turns it off and both level out over a second.
function Rerun:cameraTwist(i1: number, i2: number)
	local tw = self.twist or { angle = 0, x = 0, hudY = 0, handles = {} }
	self.twist = tw
	tw.i1, tw.i2 = i1, i2
	tw.on = i2 ~= 0
	if not tw.on then
		self:twistTween("angle", 0, 1, Clock.Ease.sineInOut)
	end
end

function Rerun:twistTween(field: string, to: number, seconds: number, ease: any)
	local tw = self.twist
	local old = tw.handles[field]
	if old then
		old:cancel()
	end
	local from = tw[field]
	tw.handles[field] = self:track(self.clock:tween(math.max(seconds, 0.001), from, to, ease, function(v)
		tw[field] = v
	end))
end

function Rerun:twistBeat(beat: number)
	local tw = self.twist
	local side = if beat % 2 == 0 then 1 else -1
	local stepSec = Conductor.instance:stepLengthMs() * 0.002
	local beatSec = Conductor.instance:beatLengthMs() * 0.001
	tw.angle = side * tw.i2
	self:twistTween("angle", side * tw.i1, stepSec, Clock.Ease.circOut)
	self:twistTween("x", -side * tw.i1, beatSec, Clock.Ease.linear)
end

function Rerun:twistStep(step: number)
	local tw = self.twist
	local stepSec = Conductor.instance:stepLengthMs() * 0.002
	if step % 4 == 0 then
		self:twistTween("hudY", -6 * tw.i2, stepSec, Clock.Ease.circOut)
	elseif step % 4 == 2 then
		self:twistTween("hudY", 0, stepSec, (Clock.Ease :: any).sineIn or Clock.Ease.quadIn)
	end
end

function Rerun:applyTwist()
	local tw = self.twist
	if not tw then
		return
	end
	local play = self.play
	play.gameLayer.Rotation = tw.angle
	play.hudLayer.Rotation = tw.angle
	if not self.gameShake then
		play.gameLayer.Position = UDim2.fromOffset(tw.x, 0)
	end
	play.hudLayer.Position = UDim2.fromOffset(tw.x, tw.hudY)
end

function Rerun:clearTwist()
	local tw = self.twist
	if not tw then
		return
	end
	for _, h in tw.handles do
		h:cancel()
	end
	self.twist = nil
	local play = self.play
	play.gameLayer.Rotation = 0
	play.hudLayer.Rotation = 0
	play.gameLayer.Position = UDim2.new(0, 0, 0, 0)
	play.hudLayer.Position = UDim2.new(0, 0, 0, 0)
end

function Rerun:updateGameShake(dt: number)
	local sh = self.gameShake
	local layer = self.play.gameLayer
	if not sh then
		return
	end
	sh.left -= dt
	if sh.left <= 0 then
		layer.Position = UDim2.new(0, 0, 0, 0)
		self.gameShake = nil
		return
	end
	local zoom = self.play.camGame.zoom or 1
	local dx = (math.random() * 2 - 1) * sh.intensity * GAME_W * zoom
	local dy = (math.random() * 2 - 1) * sh.intensity * GAME_H * zoom
	layer.Position = UDim2.fromOffset(dx, dy)
end

function Rerun:opponentNoteHit(n: any)
	local dad = self.stage:getCharacter("dad")
	local kind = n.noteData and n.noteData.kind
	if dad and GLITCH_SHAKERS[dad.charId] and (kind == "Alt Animation" or kind == "alt2") then
		self:shakeGame(0.003, 0.08)
	end
	self:noteHit(n, "dad")
	self:characterDrain()
	local play = self.play
	-- EXEhud.hxc: on the special HUD songs each opponent note takes a little health
	if SPECIAL_HUD[self.song] and self.song ~= "third-party" and self.song ~= "twisted" then
		if play.health > 0.32 then
			play.health -= 0.024
		end
	elseif self.song == "powerjack" and play.health > 0.1 then
		play.health -= 0.02
	end
end

function Rerun:update(dt: number, _songPos: number)
	self:updateGameShake(dt)
	self:applyTwist()
	for _, g in self.hsGhosts or {} do
		if g.char.curPart then
			g.char.curPart:update(dt)
		end
	end
	if self.song == "smoke-and-mirrors" then
		self:updateScrimboRun(dt)
	elseif self.song == "enterprise" then
		self:updateEnterpriseLines(dt)
	end
	local play = self.play
	self.gameFx:update(dt)
	self.hudFx:update(dt)
	self.topFx:update(dt)
	self.flashFx:update(dt)
	if self.startHealth and play.startingSong then
		play.health = self.startHealth
	end
	if self.hideOpponent and play.opponentStrumline then
		play.opponentStrumline.hidden = true
	end
	-- setupNoHUD (the HUD is made after this script, so it is hidden here)
	local stock = play.hud
	if stock and self.hideStock then
		stock.barAlpha = 0
		stock.scoreTextAlpha = 0
	end
	-- Twisted.hxc and Enterprise.hxc push the rating and combo pictures off the screen
	if stock and (self.song == "twisted" or self.song == "enterprise") then
		for _, p in stock.popups do
			p.sprite.visible = false
		end
	end
	-- the arrows: EXEhud dims the opponent's to 0.2 (Twisted hides them); HUDFadeEvent fades both
	local strum = self.strumAlpha or 1
	play.playerStrumAlpha = strum
	if self.song == "twisted" then
		play.opponentStrumAlpha = 0
	elseif SPECIAL_HUD[self.song] and self.song ~= "third-party" then
		play.opponentStrumAlpha = 0.2
	else
		play.opponentStrumAlpha = strum * (self.strumFade or 1)
	end
	-- the camera follow ++ event
	local f = self.camFollow
	if f then
		local c = play.stage:getCharacter(f.slot)
		if c and c.focusPoint and (f.keep or f.once) then
			local x, y = c:focusPoint()
			play.camGame:follow(x + f.x, y + f.y)
			f.once = false
		end
		if f.notes then
			f.timer += dt
			if f.timer >= 0.12 then
				play.camGame.targetOffsetX, play.camGame.targetOffsetY = 0, 0
			end
		end
	end
	-- the HUD
	if self.mults then
		self:updateRerunUI()
		for _, s in self.sprites do
			s:update(dt)
		end
	else
		for _, s in self.sprites do
			s:update(dt)
		end
	end
	local h = self.hud
	if h.kind == "special" then
		self:updateSpecialHud()
	elseif h.kind == "twisted" then
		h.smooth += (play.health / 2 - h.smooth) * dt * 10
		h.smooth = math.clamp(h.smooth, 0, 1)
	elseif h.kind == "thirdParty" then
		self:updateThirdParty(dt)
	end
	for _, s in { h.ring, h.icon, h.bar, h.zFrame } do
		if s then
			s:update(dt)
		end
	end
	if self.sunkyBar then
		self:updateFiddle()
	end
	if self.markiplier then
		self:updateMarkiplier(dt)
	end
	self:prepareVideos()
	if self.videos and #self.videos > 0 then
		self:updateVideos()
	end
	if self.piracy then
		self:piracyUpdate(dt)
		local extra = self.piracy.extra
		local v = self.piracyBlackExtra or 0
		extra.BackgroundTransparency = 1 - v
		extra.Visible = v > 0
		if self.hud.icon then
			self.hud.icon.visible = not self.piracyHideIcon
		end
	end
	if self.pj then
		self:updatePowerjackHud()
	end
	if self.entIcon then
		local want = if play.health < 1.4 then "idle" else "losing"
		if self.entIcon:getCurrentAnimation() ~= want then
			self.entIcon:play(want, true)
		end
	end
	if self.entBubble and self.entBubble.visible and self.entBubble.finished then
		self.entBubble.visible = false
	end
	for _, s in self.gameSprites do
		s:update(dt)
	end
	for _, s in self.overSprites do
		s:update(dt)
	end
	if self.smoke then
		self:updateSmoke(dt)
	end
	-- characters/neseggman.hxc: Eggman bobs up and down
	for _, slot in { "dad", "boy", "girl" } do
		local c = self.stage:getCharacter(slot)
		if c and c.charId == "neseggman" then
			local fl = self.float
			if not fl or fl.char ~= c then
				fl = { char = c, base = c.y, offset = 0, time = 0 }
				self.float = fl
			elseif math.abs(c.y - (fl.base + fl.offset)) > 1 then
				fl.base += c.y - (fl.base + fl.offset)
			end
			fl.time += dt
			fl.offset = math.sin(fl.time * 2.2) * 5
			c.y = fl.base + fl.offset
		end
	end
	for _, c in self.clouds or {} do
		local s = c.sprite
		s.x += dt * c.speed
		if s.x > GAME_W + 1200 then
			s.x = -s.frameWidth * s.scaleX - 300
		end
	end
	-- camGame.alpha
	self.cover.Visible = self.gameAlpha < 1
	self.cover.BackgroundTransparency = self.gameAlpha
	if self.hsDark then
		self.hsDark.gui.BackgroundTransparency = 1 - self.hsDark.alpha
	end
end

function Rerun:render(camera: any)
	for _, s in self.gameSprites do
		s:render(camera)
	end
	if self.piracy then
		self:renderPiracy(camera)
	end
	if self.silhouettes then
		self:renderSilhouettes(camera)
	end
	if self.entTrails then
		self:renderEntTrails(camera)
	end
	if self.srun then
		self:renderScrimboRun(camera)
	end
	if self.hsGhosts then
		self:renderHsGhosts(camera)
	end
end

function Rerun:renderHud(camera: any)
	local play = self.play
	local a = play.hudAlpha or 1
	local function draw(s: any)
		local old = s.alpha
		s.alpha = old * a
		s:render(camera)
		s.alpha = old
	end
	for _, s in self.sprites do
		draw(s)
	end
	local h = self.hud
	for _, s in { h.empty, h.main, h.ring, h.icon, h.bar } do
		if s then
			draw(s)
		end
	end
	if h.kind == "special" then
		self:renderSpecialFill(camera)
	elseif h.kind == "zalgo" then
		self:renderZalgoHud(camera, a)
	elseif h.kind == "twisted" then
		self:renderTwistedFill(camera)
	end
	if self.entBlack then
		self:renderEnterpriseBar(camera)
	end
	if self.pjComic then
		self:renderComic()
	end
	if self.markiplier and self.markiplier.visible then
		local mark = self.markiplier
		local old = mark.alpha
		mark.alpha = old * a
		mark:render(nil)
		mark.alpha = old
	end
	for _, img in self.images do
		draw(img.sprite)
	end
	for _, s in self.overSprites do
		s:render(nil)
	end
	-- the black bars, the lyrics
	for i, bar in self.bars do
		local size = math.max(bar.size, 0)
		bar.gui.Visible = size > 0.5
		bar.gui.Size = UDim2.fromScale(1, size / GAME_H)
		bar.gui.Position = UDim2.fromScale(0, if i == 1 then 0 else (GAME_H - size) / GAME_H)
	end
	for i, b in self.pjBars or {} do
		b.gui.Position = UDim2.fromScale(0, b.y / GAME_H)
		b.gui.Size = UDim2.fromScale(2000 / GAME_W, 2000 / GAME_H)
		local _ = i
	end
	local z = if camera and camera.zoom then camera.zoom else 1
	local lyr = self.lyrics
	lyr.Size = UDim2.fromScale(1, 60 / GAME_H)
	lyr.Position = UDim2.fromScale(0, (GAME_H / 2 + (610 - GAME_H / 2) * z) / GAME_H)
	lyr.TextTransparency = 1 - a
	local add = self.addLyrics
	add.Size = UDim2.fromScale(1, 60 / GAME_H)
	local ay = if self.addLyricsCentered
		then GAME_H / 2 - 30
		elseif Preferences.downscroll then GAME_H * 0.2
		else GAME_H * 0.7
	add.Position = UDim2.fromScale(0, ay / GAME_H)
end

function Rerun:setVisible(on: boolean)
	if not on then
		self.lyrics.Visible = false
		self.addLyrics.Visible = false
	end
	for _, b in self.pjBars or {} do
		b.gui.Visible = on
	end
end

function Rerun:destroy()
	self:reset()
	local sl = self.sunkyLaneState
	if sl then
		for _, c in sl.conns do
			c:Disconnect()
		end
		if self.play.playerStrumline then
			self.play.playerStrumline.laneOffsets = nil
		end
		self.sunkyLaneState = nil
	end
	if self.introVideo then
		self.introVideo.cutscene:destroy()
		self.introVideo = nil
	end
	for _, s in self.sprites do
		s:destroy()
	end
	for _, s in self.gameSprites do
		s:destroy()
	end
	for _, s in self.overSprites do
		s:destroy()
	end
	local h = self.hud
	for _, s in { h.empty, h.main, h.ring, h.icon, h.bar, h.fill } do
		if s then
			s:destroy()
		end
	end
	if h.fillClip then
		h.fillClip.outer:Destroy()
	end
	if self.entClip then
		self.entClip.outer:Destroy()
	end
	if self.entBlack then
		self.entBlack:destroy()
	end
	for _, bar in self.bars do
		bar.gui:Destroy()
	end
	for _, b in self.pjBars or {} do
		b.gui:Destroy()
	end
	self.gameFx:destroy()
	self.hudFx:destroy()
	self.topFx:destroy()
	self.flashFx:destroy()
	self.cover:Destroy()
	if self.hsDark then
		self.hsDark.gui:Destroy()
	end
	self.lyrics:Destroy()
	for _, t in self.addLyricsFonts do
		t:Destroy()
	end
end

return Rerun
