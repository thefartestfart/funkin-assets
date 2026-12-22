--!strict
-- StoryMenu: a line-by-line port of Funkin's StoryMenuState (funkin.ui.story),
-- with Level, LevelTitle and LevelProp (a Bopper) folded in.
-- Source read: FunkinCrew/Funkin, game version 0.8.7 (commit 94ee0f2, Nov 2026).
--
-- What it does, same as the original:
--  * Levels come from data/levels/*.json (converted by tools/build_assets.py into
--    Data/Levels), base weeks first in their usual order, then the rest A to Z.
--  * Up/Down picks a level: the titles slide (the chosen one sits at y 480), the yellow
--    strip changes colour over 0.9 s (or cross-fades a picture background over 0.6 s),
--    the characters on top swap, the track list and the level name update.
--  * Left/Right picks Easy, Normal or Hard (no Harder in story mode, like the original);
--    the arrows light up while held and the difficulty picture drops in over 0.07 s.
--  * The characters dance on the beat of the menu music.
--  * The score counts down from 12,345,678 when the menu opens (the original does too).
--  * Accept: confirm sound, the title flashes, Boy plays his "hey", and after
--    1 second the screen fades to black and the first song starts.
--  * Back: main menu.
--
-- Level scripts (scripts/levels/*.hxc) are hand-ported in Scripts/Levels.luau.
-- Not included: the sticker
-- screen when coming back from a song, mouse wheel and swipe scrolling, and Home/End.
-- Gameplay isn't built yet, so picking a level opens a "not built yet" screen.

local Funkin = script.Parent.Parent
local Engine = Funkin.Engine
local Assets = require(Engine.Assets)
local Audio = require(Engine.Audio)
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Conductor = require(Engine.Conductor)
local Controls = require(Engine.Controls)
local MobileControls = require(Engine.MobileControls)
local Preferences = require(Engine.Preferences)
local Save = require(Engine.Save)
local ScreenFx = require(Engine.ScreenFx)
local Sprite = require(Engine.Sprite)
local Config = require(Funkin.Config)
local LevelScripts = require(Funkin.Scripts.Levels)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

local DEFAULT_BACKGROUND = "#F9CF51"
local BACKGROUND_HEIGHT = 400
local DEFAULT_DIFFICULTY = "normal"
local DEFAULT_DIFFICULTY_LIST = { "easy", "normal", "hard" }
local DEFAULT_DIFFICULTY_LIST_FULL = { "easy", "normal", "hard", "harder", "nightmare" }
-- LevelRegistry.listBaseGameEntryIds: always first, in this order
local BASE_LEVELS = { "tutorial", "week1", "week2", "week3", "week4", "week5", "week6", "week7", "weekend1" }
local STEPS_PER_BEAT = 4
local TRACKLIST_COLOR = Color3.fromRGB(0xE5, 0x57, 0x77)

-- static var rememberedLevelId / rememberedDifficulty
local rememberedLevelId: string? = nil
local rememberedDifficulty: string? = DEFAULT_DIFFICULTY

------------------------------------------------------------------------
-- small helpers (MathUtil, SortUtil, FlxColor, FlxStringUtil)
------------------------------------------------------------------------

-- MathUtil.smoothLerpPrecision(base, target, deltaTime, duration, precision = 1/100)
local function smoothLerpPrecision(base: number, target: number, dt: number, duration: number): number
	if dt == 0 then
		return base
	end
	if base == target then
		return target
	end
	local ratio = math.pow(1 / 100, dt / duration)
	return target + ratio * (base - target)
end

-- SortUtil.defaultsThenAlphabetically
local function defaultsThenAlphabetically(defaults: { string }): (string, string) -> boolean
	return function(a: string, b: string): boolean
		local ia, ib = table.find(defaults, a), table.find(defaults, b)
		if ia and ib then
			return ia < ib
		end
		if ia then
			return true
		end
		if ib then
			return false
		end
		return string.lower(a) < string.lower(b)
	end
end

-- FlxColor.fromString for "#RRGGBB", "#AARRGGBB", "0xRRGGBB" and a few names
local NAMED_COLORS: { [string]: Color3 } = {
	white = Color3.new(1, 1, 1),
	black = Color3.new(0, 0, 0),
	red = Color3.fromRGB(255, 0, 0),
	green = Color3.fromRGB(0, 128, 0),
	blue = Color3.fromRGB(0, 0, 255),
	yellow = Color3.fromRGB(255, 255, 0),
	pink = Color3.fromRGB(255, 192, 203),
	purple = Color3.fromRGB(128, 0, 128),
	orange = Color3.fromRGB(255, 165, 0),
	gray = Color3.fromRGB(128, 128, 128),
}
local function colorFromString(s: string): Color3
	local hex = string.match(s, "^#(%x+)$") or string.match(s, "^0[xX](%x+)$")
	if hex then
		if #hex == 8 then
			hex = string.sub(hex, 3)
		end
		if #hex == 6 then
			local n = tonumber(hex, 16) :: number
			return Color3.fromRGB(bit32.rshift(n, 16) % 256, bit32.rshift(n, 8) % 256, n % 256)
		end
	end
	return NAMED_COLORS[string.lower(s)] or Color3.fromRGB(0xF9, 0xCF, 0x51)
end

-- FlxStringUtil.formatMoney(value, showDecimal = false, englishStyle = true)
local function formatMoney(value: number): string
	local negative = value < 0
	local digits = tostring(math.floor(math.abs(value)))
	local out = ""
	while #digits > 3 do
		out = "," .. string.sub(digits, -3) .. out
		digits = string.sub(digits, 1, -4)
	end
	return (if negative then "-" else "") .. digits .. out
end

local function deepEqual(a: any, b: any): boolean
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for k, v in a do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function lastPart(path: string): string
	return string.match(path, "([^/]+)$") or path
end

------------------------------------------------------------------------
-- Level (funkin.ui.story.Level)
------------------------------------------------------------------------

local STAND_IN_LEVEL = {
	name = "NO LEVELS YET",
	titleAsset = "storymenu/titles/tutorial",
	props = {},
	songs = {},
	background = DEFAULT_BACKGROUND,
	visible = true,
}

local Level = {}
Level.__index = Level

local function fetchLevel(id: string): any
	local data = Assets.getLevel(id)
	if not data then
		if id ~= "tutorial" then
			return nil
		end
		data = STAND_IN_LEVEL
	end
	return setmetatable({ id = id, data = data }, Level)
end

function Level:getSongs(): { string }
	return table.clone(self.data.songs or {})
end

function Level:getTitle(): string
	return self.data.name or self.id
end

function Level:isVisible(): boolean
	return self.data.visible ~= false
end

function Level:isUnlocked(): boolean
	local hooks = LevelScripts[self.id]
	if hooks and hooks.isUnlocked then
		return hooks.isUnlocked()
	end
	return true
end

function Level:background(): string
	return self.data.background or DEFAULT_BACKGROUND
end

function Level:isBackgroundSimple(): boolean
	return string.sub(self:background(), 1, 1) == "#"
end

function Level:getBackgroundColor(): Color3
	return colorFromString(self:background())
end

local function songMeta(songId: string): any
	local song = Assets.getSong(songId)
	return song and song.default
end

function Level:getSongDisplayNames(difficulty: string): { string }
	local hooks = LevelScripts[self.id]
	if hooks and hooks.getSongDisplayNames then
		return hooks.getSongDisplayNames(difficulty)
	end
	local names = {}
	for _, songId in self:getSongs() do
		local meta = songMeta(songId)
		table.insert(names, if meta and meta.songName then meta.songName else "Unknown")
	end
	return names
end

-- Level.getDifficulties: the first song's difficulties (default + harder variations),
-- kept only if every other song has them too
function Level:getDifficulties(): { string }
	local songs = self:getSongs()
	local difficulties: { string } = {}
	local function songDiffs(songId: string): { string }?
		local song = Assets.getSong(songId)
		if not song then
			return nil
		end
		local list = {}
		for _, variation in { "default", "harder" } do
			local meta = song[variation]
			local diffs = meta and meta.playData and meta.playData.difficulties
			if diffs then
				for _, d in diffs do
					if not table.find(list, d) then
						table.insert(list, d)
					end
				end
			end
		end
		return list
	end

	local first = songs[1] and songDiffs(songs[1])
	if first then
		difficulties = first
	end
	table.sort(difficulties, defaultsThenAlphabetically(DEFAULT_DIFFICULTY_LIST_FULL))
	for i = 2, #songs do
		local other = songDiffs(songs[i])
		if other then
			for j = #difficulties, 1, -1 do
				if not table.find(other, difficulties[j]) then
					table.remove(difficulties, j)
				end
			end
		end
	end
	if #difficulties == 0 then
		difficulties = { "normal" }
	end
	return difficulties
end

------------------------------------------------------------------------
-- LevelTitle (an FlxSpriteGroup with the title picture; the lock is never shown
-- because every level is unlocked without scripts)
------------------------------------------------------------------------

local LevelTitle = {}
LevelTitle.__index = LevelTitle

local FLASH_COLOR = Color3.fromRGB(0x33, 0xFF, 0xFF)
local WHITE = Color3.new(1, 1, 1)

function LevelTitle.new(layer: Instance, x: number, y: number, level: any)
	local self = setmetatable({}, LevelTitle)
	self.level = level
	self.x, self.y = x, y
	self.targetY = y
	self.alpha = 1
	self.isFlashing = false
	self.flashTick = 0
	local path = level.data.titleAsset
	local title = Sprite.image(layer, path, Color3.fromRGB(30, 30, 30), Vector2.new(360, 90), level:getTitle())
	title.zIndex = 15
	self.title = title
	self.width, self.height = title.width, title.height
	return self
end

function LevelTitle:screenCenterX()
	self.x = (GAME_W - self.width) / 2
end

function LevelTitle:update(dt: number)
	self.y = smoothLerpPrecision(self.y, self.targetY, dt, 0.451)
	if self.isFlashing then
		self.flashTick += dt
		if self.flashTick >= 1 / 20 then
			self.flashTick %= 1 / 20
			self.title.color = if self.title.color == WHITE then FLASH_COLOR else WHITE
		end
	end
end

function LevelTitle:render(cam)
	local t = self.title
	t.x, t.y = self.x, self.y
	t.alpha = self.alpha
	t:render(cam)
end

function LevelTitle:destroy()
	self.title:destroy()
end

------------------------------------------------------------------------
-- LevelProp (a Bopper: dances on steps, plays "confirm" when a level is picked)
------------------------------------------------------------------------

local LevelProp = {}
LevelProp.__index = LevelProp

function LevelProp.new(layer: Instance, propData: any)
	local self = setmetatable({}, LevelProp)
	self.layer = layer
	self.hasDanced = false
	self.shouldAlternate = nil :: boolean?
	self.canPlayOtherAnims = true
	self.danceEvery = propData.danceEvery or 1
	self.visible = true
	self.x, self.y = 0, 0
	self.offsets = {} :: { [string]: { number } }
	self:setPropData(propData)
	return self
end

-- set_propData: only rebuilds when the data really changed
function LevelProp:setPropData(value: any)
	if self.propData == nil or not deepEqual(value, self.propData) then
		self.propData = value
		self.visible = value ~= nil
		self.danceEvery = if value and value.danceEvery then value.danceEvery else 1
		self:applyData()
	end
end

function LevelProp:applyData()
	local data = self.propData
	if self.sprite then
		self.sprite:destroy()
		self.sprite = nil
	end
	if data == nil then
		self.visible = false
		return
	end
	self.visible = true
	self.shouldAlternate = nil
	self.canPlayOtherAnims = true
	self.offsets = {}

	local animations = data.animations or {}
	local sprite
	if #animations > 0 then
		sprite = Sprite.atlas(self.layer, data.assetPath, string.upper(lastPart(data.assetPath)), Vector2.new(300, 300))
	else
		sprite = Sprite.image(
			self.layer,
			data.assetPath,
			Color3.fromRGB(80, 80, 80),
			Vector2.new(300, 300),
			string.upper(lastPart(data.assetPath))
		)
	end
	self.sprite = sprite

	local scale = (data.scale or 1) * (if data.isPixel then 6 else 1)
	sprite.scaleX, sprite.scaleY = scale, scale
	sprite.pixelated = data.isPixel == true
	sprite.alpha = data.alpha or 1
	local offsets = data.offsets or { 0, 0 }
	self.x, self.y = offsets[1] or 0, offsets[2] or 0
	sprite.flipX = data.flipX == true
	sprite.flipY = data.flipY == true
	sprite.zIndex = 1000
	sprite.onFinish = function()
		-- Bopper.onAnimationFinished
		self.canPlayOtherAnims = true
	end

	-- FlxAnimationUtil.addAtlasAnimations
	for _, anim in animations do
		if anim.prefix ~= nil and anim.name ~= nil then
			local fps = anim.frameRate or 24
			local looped = anim.looped == true
			if anim.frameIndices and #anim.frameIndices > 0 then
				sprite:addByIndices(anim.name, anim.prefix, anim.frameIndices, "", fps, looped)
			else
				sprite:addByPrefix(anim.name, anim.prefix, fps, looped)
			end
			local o = anim.offsets or { 0, 0 }
			self.offsets[anim.name] = { o[1] or 0, o[2] or 0 }
		end
	end

	if data.startingAnimation and data.startingAnimation ~= "" and sprite:hasAnimation(data.startingAnimation) then
		self:playAnimation(data.startingAnimation, true)
	else
		self:dance()
		sprite.paused = true
	end
end

-- Bopper.correctAnimationName
function LevelProp:correctAnimationName(name: string): string?
	if self.sprite:hasAnimation(name) then
		return name
	end
	local dash = string.find(name, "%-[^%-]*$")
	if dash then
		return self:correctAnimationName(string.sub(name, 1, dash - 1))
	end
	return nil
end

-- Bopper.playAnimation(name, restart, ignoreOther)
function LevelProp:playAnimation(name: string, restart: boolean?, ignoreOther: boolean?)
	local sprite = self.sprite
	if not sprite then
		return
	end
	if not self.canPlayOtherAnims then
		if not (sprite:getCurrentAnimation() == name and restart) then
			return
		end
	end
	local correct = self:correctAnimationName(name)
	if not correct then
		return
	end
	sprite:play(correct, restart)
	if ignoreOther then
		self.canPlayOtherAnims = false
	end
	local o = self.offsets[correct] or { 0, 0 }
	sprite.animOffsetX, sprite.animOffsetY = o[1], o[2]
end

-- Bopper.dance
function LevelProp:dance(forceRestart: boolean?)
	if not self.sprite then
		return
	end
	if self.shouldAlternate == nil then
		self.shouldAlternate = self.sprite:hasAnimation("danceLeft")
	end
	if self.shouldAlternate then
		if self.hasDanced then
			self:playAnimation("danceRight", forceRestart)
		else
			self:playAnimation("danceLeft", forceRestart)
		end
		self.hasDanced = not self.hasDanced
	else
		self:playAnimation("idle", forceRestart)
	end
end

function LevelProp:onStepHit(step: number)
	if self.danceEvery > 0 and (step % (self.danceEvery * STEPS_PER_BEAT)) == 0 then
		self:dance(true)
	end
end

function LevelProp:playConfirm()
	if self.sprite and self.sprite:hasAnimation("confirm") then
		self:playAnimation("confirm", true, true)
	end
end

function LevelProp:update(dt: number)
	if self.sprite then
		self.sprite:update(dt)
	end
end

function LevelProp:render(cam)
	local s = self.sprite
	if s then
		s.x, s.y = self.x, self.y
		s.visible = self.visible
		s:render(cam)
	end
end

function LevelProp:destroy()
	if self.sprite then
		self.sprite:destroy()
	end
end

------------------------------------------------------------------------
-- StoryMenu
------------------------------------------------------------------------

local StoryMenu = {}
StoryMenu.__index = StoryMenu
StoryMenu.persistentUpdate = true

local function makeText(parent: Instance, zIndex: number): any
	-- FlxText with the VCR OSD Mono font at size 32
	local t = BitmapText.label("vcr")
	t.AutomaticSize = Enum.AutomaticSize.XY
	t.Size = UDim2.fromScale(0, 0)
	t.TextSize = 32
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.ZIndex = zIndex
	t.Parent = parent
	return t
end

function StoryMenu.new(manager, _args: any?)
	local self = setmetatable({}, StoryMenu)
	self.manager = manager
	self.clock = Clock.new()
	self.camera = { scrollX = 0, scrollY = 0 }
	self.currentDifficultyId = DEFAULT_DIFFICULTY
	self.currentLevelId = "tutorial"
	self.highScore = 42069420
	self.highScoreLerp = 12345678
	self.exitingMenu = false
	self.selectedLevel = false
	self.levelList = {} :: { string }
	self.levelTitles = {} :: { any }
	self.levelProps = {} :: { any }
	self.difficultySprites = {} :: { [string]: any }
	self.oldBackgrounds = {} :: { any }
	self.connections = {} :: { RBXScriptConnection }
	self.pendingTaps = {} :: { any }
	return self
end

function StoryMenu:create(layer: Frame)
	self.layer = layer
	self.fx = ScreenFx.new(layer, 5000)

	-- LevelRegistry.listSortedLevelIds, visible ones only
	local ids = Assets.listLevelIds()
	table.sort(ids, defaultsThenAlphabetically(BASE_LEVELS))
	local list = {}
	for _, id in ids do
		local level = fetchLevel(id)
		if level and level:isVisible() then
			table.insert(list, id)
		end
	end
	if #list == 0 then
		list = { "tutorial" } -- make sure there's at least one level to display
	end
	self.levelList = list

	self:playMenuMusic()
	self:rememberSelection()
	self:updateData()

	self:updateBackground()

	-- black strip above the background (hides titles that scroll up)
	local black = Instance.new("Frame")
	black.Name = "Black"
	black.BorderSizePixel = 0
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.Position = UDim2.fromScale(self.levelBackground.x / GAME_W, 0)
	black.Size = UDim2.fromScale(1, (BACKGROUND_HEIGHT + self.levelBackground.y) / GAME_H)
	black.ZIndex = 99
	black.Parent = layer

	self:updateProps()

	-- x on tracklistText is set later (centred at 0.17 of the width)
	local tracklist = makeText(layer, 1)
	tracklist.Name = "Tracklist"
	tracklist.AnchorPoint = Vector2.new(0.5, 0)
	tracklist.TextXAlignment = Enum.TextXAlignment.Center
	tracklist.TextColor3 = TRACKLIST_COLOR
	-- the original uses levelBackground.x here (a typo), which is 0, so y = 400 + 100
	self.tracklistY = self.levelBackground.x + self.levelBackground.height + 100
	self.tracklistText = tracklist

	local score = makeText(layer, 1100)
	score.Name = "ScoreText"
	score.Position = UDim2.fromScale(10 / GAME_W, 10 / GAME_H)
	score.Text = "HIGH SCORE: 42069420"
	self.scoreText = score

	local levelTitleText = makeText(layer, 1101)
	levelTitleText.Name = "LevelTitleText"
	levelTitleText.AnchorPoint = Vector2.new(1, 0) -- right aligned, 10 px from the edge
	levelTitleText.TextXAlignment = Enum.TextXAlignment.Right
	levelTitleText.Position = UDim2.fromScale((GAME_W - 10) / GAME_W, 10 / GAME_H)
	levelTitleText.TextTransparency = 0.3
	levelTitleText.Text = "LEVEL 1"
	self.levelTitleText = levelTitleText

	self:buildLevelTitles()

	local left = Sprite.atlas(layer, "storymenu/ui/arrows", "<", Vector2.new(49, 85))
	left.x, left.y = GAME_W - 410, 480
	left:addByPrefix("idle", "leftIdle0")
	left:addByPrefix("press", "leftConfirm0")
	left:play("idle")
	left.zIndex = 2
	self.leftDifficultyArrow = left

	self:buildDifficultySprite(DEFAULT_DIFFICULTY)
	self:buildDifficultySprite()

	local right = Sprite.atlas(layer, "storymenu/ui/arrows", ">", Vector2.new(49, 85))
	right.x, right.y = GAME_W - 35, left.y
	right:addByPrefix("idle", "rightIdle0")
	right:addByPrefix("press", "rightConfirm0")
	right:play("idle")
	right.zIndex = 4
	self.rightDifficultyArrow = right

	-- taps on the arrows (the original's mobile controls)
	self:onTap(left, function()
		self:changeDifficulty(-1)
	end)
	self:onTap(right, function()
		self:changeDifficulty(1)
	end)

	self:updateText()
	self:changeDifficulty()
	self:changeLevel()
end

-- touch: a sprite that does something when tapped (MobileControls checks where the finger lands)
function StoryMenu:onTap(sprite: any, fn: () -> (), group: string?)
	self.tapSprites = self.tapSprites or {}
	table.insert(self.tapSprites, { sprite = sprite, fn = fn, group = group })
end

function StoryMenu:listTapTargets()
	local targets = {}
	for _, t in self.tapSprites or {} do
		local s = t.sprite
		if s.visible ~= false and (s.alpha or 1) > 0 then
			local target = MobileControls.targetFor(s, function()
				table.insert(self.pendingTaps, t.fn)
			end, 10)
			if target then
				table.insert(targets, target)
			end
		end
	end
	MobileControls.setTargets(targets)
end

function StoryMenu:rememberSelection()
	if rememberedLevelId ~= nil then
		self.currentLevelId = rememberedLevelId
	end
	if rememberedDifficulty ~= nil then
		self.currentDifficultyId = rememberedDifficulty
	end
end

function StoryMenu:playMenuMusic()
	Audio.playMusic("freakyMenu", { overrideExisting = true, restartTrack = false })
end

function StoryMenu:updateData()
	local level = fetchLevel(self.currentLevelId)
	if not level then
		-- a remembered level that no longer exists: use the first one
		self.currentLevelId = self.levelList[1]
		level = fetchLevel(self.currentLevelId) or fetchLevel("tutorial")
	end
	self.currentLevel = level
	self.isLevelUnlocked = level:isUnlocked()
end

-- Level.buildBackground: a picture, or a 1280 x 400 strip of colour
function StoryMenu:buildBackground(level): any
	if level:isBackgroundSimple() then
		local f = Instance.new("Frame")
		f.Name = "LevelBackground"
		f.BorderSizePixel = 0
		f.BackgroundColor3 = level:getBackgroundColor()
		f.Parent = self.layer
		return { kind = "color", gui = f, x = 0, y = 0, width = GAME_W, height = BACKGROUND_HEIGHT, alpha = 1 }
	end
	local s = Sprite.image(self.layer, level:background(), Color3.fromRGB(0xF9, 0xCF, 0x51), Vector2.new(GAME_W, 400))
	return { kind = "image", sprite = s, x = 0, y = 0, width = s.width, height = s.height, alpha = 1 }
end

local function renderBackground(bg, cam)
	if bg.kind == "color" then
		local f = bg.gui :: Frame
		f.Position = UDim2.fromScale(bg.x / GAME_W, bg.y / GAME_H)
		f.Size = UDim2.fromScale(bg.width / GAME_W, bg.height / GAME_H)
		f.BackgroundTransparency = 1 - bg.alpha
		f.ZIndex = 100
	else
		local s = bg.sprite
		s.x, s.y = bg.x, bg.y
		s.alpha = bg.alpha
		s.zIndex = 100
		s:render(cam)
	end
end

local function destroyBackground(bg)
	if bg.kind == "color" then
		bg.gui:Destroy()
	else
		bg.sprite:destroy()
	end
end

function StoryMenu:updateBackground(previousLevelId: string?)
	local prev = previousLevelId or ""
	if self.levelBackground == nil or prev == "" then
		local bg = self:buildBackground(self.currentLevel)
		bg.x, bg.y = 0, 56
		bg.alpha = 1
		self.levelBackground = bg
		return
	end
	local previousLevel = fetchLevel(prev)
	if self.currentLevel:isBackgroundSimple() and previousLevel and previousLevel:isBackgroundSimple() then
		local previousColor = previousLevel:getBackgroundColor()
		local currentColor = self.currentLevel:getBackgroundColor()
		if previousColor ~= currentColor then
			-- fade between colours (cancels a fade in progress and starts from where it is)
			local bg = self.levelBackground
			if bg.colorTween then
				bg.colorTween:cancel()
			end
			local from = bg.gui.BackgroundColor3
			bg.colorTween = self.clock:tween(0.9, 0, 1, Clock.Ease.quartOut, function(t)
				bg.gui.BackgroundColor3 = from:Lerp(currentColor, t)
			end)
		end
	else
		-- a picture background is involved: fade the old one out and the new one in
		local old = self.levelBackground
		table.insert(self.oldBackgrounds, old)
		self.clock:tween(0.6, old.alpha, 0, Clock.Ease.linear, function(v)
			old.alpha = v
		end, function()
			local i = table.find(self.oldBackgrounds, old)
			if i then
				table.remove(self.oldBackgrounds, i)
			end
			destroyBackground(old)
		end)
		local bg = self:buildBackground(self.currentLevel)
		bg.x, bg.y = 0, 56
		bg.alpha = 0
		self.levelBackground = bg
		self.clock:tween(0.6, 0, 1, Clock.Ease.linear, function(v)
			bg.alpha = v
		end)
	end
end

-- Level.buildProps, reusing the props already on screen so their animations keep going
function StoryMenu:updateProps()
	local data = self.currentLevel.data.props or {}
	local props = self.levelProps
	if #data == 0 then
		return
	end
	if #data < #props then
		for i = #data + 1, #props do
			props[i].visible = false
		end
	end
	for i, propData in data do
		local existing = props[i]
		local x = ((propData.offsets and propData.offsets[1]) or 0) + GAME_W * 0.25 * (i - 1)
		if existing then
			existing:setPropData(propData)
			existing.visible = true
			existing.x = x
		else
			local prop = LevelProp.new(self.layer, propData)
			prop.x = x
			props[i] = prop
		end
		if props[i].sprite then
			props[i].sprite.zIndex = 1000 + i
		end
	end
end

function StoryMenu:buildDifficultySprite(diff: string?)
	local id = diff or self.currentDifficultyId
	if self.difficultySprite then
		self.difficultySprite.visible = false -- remove(difficultySprite)
	end
	local s = self.difficultySprites[id]
	local left = self.leftDifficultyArrow
	if s == nil then
		local path = "storymenu/difficulties/" .. id
		if Assets.hasData("Atlases", path) then
			s = Sprite.atlas(self.layer, path, string.upper(id), Vector2.new(250, 90))
			s:addByPrefix("idle", "idle0", 24, true)
			if Preferences.flashingLights then
				s:play("idle")
			end
		else
			s = Sprite.image(self.layer, path, Color3.fromRGB(30, 30, 30), Vector2.new(250, 90), string.upper(id))
		end
		s.x = left.x + left.width + 10
		s.y = left.y
		s.zIndex = 3
		self.difficultySprites[id] = s
		local normal = self.difficultySprites[DEFAULT_DIFFICULTY]
		s.x += (normal.width - s.width) / 2
	end
	self.difficultySprite = s
	s.alpha = 0
	s.visible = true
	s.y = left.y - 15
	local normal = self.difficultySprites[DEFAULT_DIFFICULTY]
	local targetY = left.y + 10 - (s.height - normal.height) / 2
	if s.dropTween then
		s.dropTween:cancel()
	end
	local fromY = s.y
	s.dropTween = self.clock:tween(0.07, 0, 1, Clock.Ease.linear, function(t)
		s.y = fromY + (targetY - fromY) * t
		s.alpha = t
	end)
end

function StoryMenu:buildLevelTitles()
	for _, t in self.levelTitles do
		t:destroy()
	end
	table.clear(self.levelTitles)
	-- (the old titles' taps go with them)
	local kept = {}
	for _, t in self.tapSprites or {} do
		if t.group ~= "title" then
			table.insert(kept, t)
		end
	end
	self.tapSprites = kept
	local bg = self.levelBackground
	for index, levelId in self.levelList do
		local level = fetchLevel(levelId)
		if level and level:isVisible() then
			local item = LevelTitle.new(self.layer, 0, bg.y + bg.height + 10, level)
			item.targetY = (item.height + 20) * (index - 1)
			item:screenCenterX()
			table.insert(self.levelTitles, item)
			self:onTap(item.title, function()
				if self.selectedLevel then
					return
				end
				local current = table.find(self.levelList, self.currentLevelId) or 1
				local i = table.find(self.levelTitles, item) or 1
				if i == current then
					self:selectLevel()
				else
					self:changeLevel(i - current)
				end
			end, "title")
		end
	end
end

------------------------------------------------------------------------
-- update
------------------------------------------------------------------------

function StoryMenu:update(dt: number)
	self.clock:update(dt)

	local stepHit = Conductor.instance:update(Audio.musicTime())
	if stepHit then
		for _, prop in self.levelProps do
			prop:onStepHit(Conductor.instance.currentStep)
		end
	end

	local lerped = smoothLerpPrecision(self.highScoreLerp, self.highScore, dt, 0.307)
	if math.abs(lerped - self.highScore) <= 1 then
		lerped = self.highScore
	end
	self.highScoreLerp = if lerped < 0 then math.ceil(lerped) else math.floor(lerped) -- Std.int
	self.scoreText.Text = "LEVEL SCORE: " .. formatMoney(self.highScoreLerp)

	self.levelTitleText.Text = self.currentLevel:getTitle()

	self:handleKeyPresses()

	local music = Audio.music
	if music and music.Volume < 0.8 then
		music.Volume += 0.5 * dt
	end

	-- super.update
	for _, t in self.levelTitles do
		t:update(dt)
	end
	for _, p in self.levelProps do
		p:update(dt)
	end
	self.leftDifficultyArrow:update(dt)
	self.rightDifficultyArrow:update(dt)
	if self.difficultySprite then
		self.difficultySprite:update(dt)
	end
	self.fx:update(dt)
	self:render()
end

function StoryMenu:handleKeyPresses()
	self:listTapTargets()
	local taps = self.pendingTaps
	self.pendingTaps = {}

	if not self.exitingMenu then
		if not self.selectedLevel then
			if Controls.justPressed("UI_UP") then
				self:changeLevel(-1)
				self:changeDifficulty(0)
			end
			if Controls.justPressed("UI_DOWN") then
				self:changeLevel(1)
				self:changeDifficulty(0)
			end
			if Controls.justPressed("UI_RIGHT") then
				self:changeDifficulty(1)
			end
			if Controls.justPressed("UI_LEFT") then
				self:changeDifficulty(-1)
			end

			if Controls.pressed("UI_RIGHT") then
				self.rightDifficultyArrow:play("press")
			else
				self.rightDifficultyArrow:play("idle")
			end
			if Controls.pressed("UI_LEFT") then
				self.leftDifficultyArrow:play("press")
			else
				self.leftDifficultyArrow:play("idle")
			end

			for _, fn in taps do
				fn()
			end
		end

		if Controls.justPressed("ACCEPT") then
			self:selectLevel()
		end
	end

	if Controls.justPressed("BACK") then
		self:goBack()
	end
end

-- changeLevel(change): +1 down, -1 up, wraps around
function StoryMenu:changeLevel(change: number?)
	local list = self.levelList
	local currentIndex = (table.find(list, self.currentLevelId) or 0) - 1 -- 0-based, -1 if missing
	local prevIndex = currentIndex
	currentIndex += change or 0
	if currentIndex < 0 then
		currentIndex = #list - 1
	end
	if currentIndex >= #list then
		currentIndex = 0
	end

	local previousLevelId = self.currentLevelId
	self.currentLevelId = list[currentIndex + 1]
	rememberedLevelId = self.currentLevelId

	self:updateData()

	for index, item in self.levelTitles do
		if index - 1 == currentIndex then
			self.currentLevelTitle = item
			item.alpha = 1
		else
			item.alpha = 0.6
		end
	end

	if currentIndex ~= prevIndex then
		Audio.playOnce("scrollMenu", 0.4)
	end

	self:repositionTitles()
	self:updateText()
	self:updateBackground(previousLevelId)
	self:updateProps()
end

-- changeDifficulty(change): +1 right, -1 left; only Easy, Normal and Hard in story mode
function StoryMenu:changeDifficulty(change: number?)
	local list = {}
	for _, d in self.currentLevel:getDifficulties() do
		if table.find(DEFAULT_DIFFICULTY_LIST, d) then
			table.insert(list, d)
		end
	end
	if #list == 0 then
		list = { DEFAULT_DIFFICULTY } -- (the original would crash here)
	end
	local currentIndex = (table.find(list, self.currentDifficultyId) or 0) - 1
	currentIndex += change or 0
	if currentIndex < 0 then
		currentIndex = #list - 1
	end
	if currentIndex >= #list then
		currentIndex = 0
	end

	local hasChanged = self.currentDifficultyId ~= list[currentIndex + 1]
	self.currentDifficultyId = list[currentIndex + 1]
	rememberedDifficulty = self.currentDifficultyId

	local show = #list > 1
	self.leftDifficultyArrow.visible = show
	self.rightDifficultyArrow.visible = show

	if hasChanged then
		self:buildDifficultySprite()
		Audio.playOnce("scrollMenu", 0.4)
	end

	self:updateText()
end

local function resolveGameplay(): (any, string)
	local moduleName = Config.SCREENS.gameplay
	if moduleName then
		local m = script.Parent:FindFirstChild(moduleName)
		if m then
			return require(m) :: any, moduleName
		end
	end
	return require(script.Parent.Placeholder) :: any, "Placeholder"
end

function StoryMenu:selectLevel()
	if not self.currentLevel:isUnlocked() then
		Audio.playOnce("cancelMenu")
		return
	end
	if self.selectedLevel then
		return
	end
	self.selectedLevel = true

	Audio.playOnce("confirmMenu")

	if self.currentLevelTitle then
		self.currentLevelTitle.isFlashing = true
	end
	for _, prop in self.levelProps do
		prop:playConfirm()
	end

	local level = self.currentLevel
	local playlist = level:getSongs()
	local args = {
		isStoryMode = true,
		playlist = playlist, -- PlayStatePlaylist.playlistSongIds
		campaignId = level.id,
		campaignTitle = level:getTitle(),
		difficulty = self.currentDifficultyId,
		variation = "default",
		title = "GAMEPLAY", -- for the "not built yet" screen
	}

	self.clock:wait(1, function()
		self.fx:fade(Color3.new(0, 0, 0), 0.2, false, function()
			local screen = resolveGameplay()
			self.manager:switch(screen, args)
		end)
	end)
end

function StoryMenu:updateText()
	local lines = { "TRACKS", "" }
	for _, name in self.currentLevel:getSongDisplayNames(self.currentDifficultyId) do
		table.insert(lines, name)
	end
	self.tracklistText.Text = table.concat(lines, "\n")
	-- screenCenter(X), then 33% of the width to the left
	local cx = GAME_W / 2 - GAME_W * 0.33
	self.tracklistText.Position = UDim2.fromScale(cx / GAME_W, self.tracklistY / GAME_H)

	local levelScore = Save.getLevelScore(self.currentLevelId, self.currentDifficultyId)
	self.highScore = if levelScore then levelScore.score else 0
end

function StoryMenu:goBack()
	if self.exitingMenu or self.selectedLevel then
		return
	end
	self.exitingMenu = true
	local MainMenu = require(script.Parent.MainMenu) :: any
	self.manager:switch(MainMenu)
	Audio.playOnce("cancelMenu")
end

-- The chosen title sits at y 480; the others stack above and below it.
function StoryMenu:repositionTitles()
	local titles = self.levelTitles
	local currentIndex = table.find(self.levelList, self.currentLevelId) or 1
	if not titles[currentIndex] then
		return
	end
	titles[currentIndex].targetY = 480
	for i = currentIndex - 1, 1, -1 do
		local nextItem = titles[i + 1]
		titles[i].targetY = nextItem.targetY - math.max(titles[i].height + 20, 125)
	end
	for i = currentIndex + 1, #titles do
		local previousItem = titles[i - 1]
		titles[i].targetY = previousItem.targetY + (previousItem.height + 20)
	end
end

------------------------------------------------------------------------
-- draw
------------------------------------------------------------------------

function StoryMenu:render()
	local cam = self.camera
	for _, bg in self.oldBackgrounds do
		renderBackground(bg, cam)
	end
	renderBackground(self.levelBackground, cam)
	for _, t in self.levelTitles do
		t:render(cam)
	end
	for _, p in self.levelProps do
		p:render(cam)
	end
	self.leftDifficultyArrow:render(cam)
	self.rightDifficultyArrow:render(cam)
	for id, s in self.difficultySprites do
		if s ~= self.difficultySprite then
			s.visible = false
		end
		s:render(cam)
	end
end

function StoryMenu:destroy()
	self.clock:clear()
	for _, c in self.connections do
		c:Disconnect()
	end
	table.clear(self.connections)
end

return StoryMenu
