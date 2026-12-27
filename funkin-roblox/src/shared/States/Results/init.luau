--!strict
-- Results: a port of Funkin's ResultState (funkin.play.ResultState), with ResultScore,
-- TallyCounter, ClearPercentCounter and the rank maths from Scoring folded in.
-- Source read: FunkinCrew/Funkin, game version 0.8.7.
--
-- args (from Play when a song or a week ends):
--   { storyMode, songId, difficulty, variation, characterId, title,
--     score, tallies = { sick, good, bad, meh, missed, combo, maxCombo, totalNotesHit, totalNotes },
--     isNewHighscore, isPracticeMode }
--
-- What happens, same timings as the original (in 24ths of a second):
--  * yellow gradient; the black top bar slides down (3..10), the speaker falls in (8),
--    "RESULTS" (6), the category list (21) and "SCORE" (36) pop in
--  * the tallies count up one by one from 1.2 s, 0.3 s apart
--  * at 37 the score digits shuffle and land, and the clear % counts up to the real number
--  * the rank decides when the music, the character animation, the flash with the
--    scrolling rank text and the "NEW HIGHSCORE" sign come in
--  * the song name, difficulty and a small clear % drop into the top bar and scroll
--  * Enter or Escape fades the music out and goes back to Freeplay (or the story menu)
--
-- Not done: the rank slam back in Freeplay and the stickers (Freeplay opens with a plain wipe),
-- the white flash on the clear % numbers (Roblox can only tint pictures darker).

local States = script.Parent
local Funkin = States.Parent
local Engine = Funkin.Engine
local AnimateSprite = require(Engine.AnimateSprite)
local Assets = require(Engine.Assets)
local Audio = require(Engine.Audio)
local Save = require(Engine.Save)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Controls = require(Engine.Controls)
local Preferences = require(Engine.Preferences)
local Sprite = require(Engine.Sprite)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local Ease = Clock.Ease
local F = 1 / 24 -- one frame of the original's 24 fps animation timings

-- every zIndex is moved up by this so the scrolling rank rows (cameraScroll) stay under them
local Z = 20

------------------------------------------------------------------------
-- Scoring (funkin.play.scoring.Scoring)
------------------------------------------------------------------------

local Results = {}
Results.__index = Results
Results.persistentUpdate = true

function Results.tallyCompletion(t: any): number
	if not t or (t.totalNotes or 0) == 0 then
		return 0
	end
	return math.clamp(((t.sick or 0) + (t.good or 0) - (t.missed or 0)) / t.totalNotes, 0, 1)
end

-- Scoring.calculateRank (nil means "no notes", which the results screen shows as MEH)
function Results.calculateRank(t: any): string?
	if not t or (t.totalNotes or 0) == 0 then
		return nil
	end
	if t.sick == t.totalNotes then
		return "PERFECT_GOLD"
	end
	local c = Results.tallyCompletion(t)
	if c == 1 then
		return "PERFECT"
	elseif c >= 0.9 then
		return "EXCELLENT"
	elseif c >= 0.8 then
		return "GREAT"
	elseif c >= 0.6 then
		return "GOOD"
	end
	return "MEH"
end

-- music, character, flash, highscore delays (ScoringRank.getMusicDelay and friends), in frames
local RANK_DELAYS = {
	PERFECT_GOLD = { 95, 95, 129, 140 },
	PERFECT = { 95, 95, 129, 140 },
	EXCELLENT = { 0, 97, 122, 140 },
	GREAT = { 5, 95, 109, 129 },
	GOOD = { 3, 95, 107, 127 },
	MEH = { 2, 95, 186, 207 },
}
-- PlayableCharacter.getResultsAnimationDatas
local RANK_ANIMS = {
	PERFECT_GOLD = "perfectGold",
	PERFECT = "perfect",
	EXCELLENT = "excellent",
	GREAT = "great",
	GOOD = "good",
	MEH = "loss",
}
-- getHorTextAsset / getVerTextAsset
local RANK_TEXT = {
	PERFECT_GOLD = "PERFECT",
	PERFECT = "PERFECT",
	EXCELLENT = "EXCELLENT",
	GREAT = "GREAT",
	GOOD = "GOOD",
	MEH = "LOSS",
}

------------------------------------------------------------------------
-- helpers
------------------------------------------------------------------------

-- y goes down, so a positive angle turns clockwise, like flixel's angle and Roblox's Rotation
local function rotatePoint(x: number, y: number, px: number, py: number, deg: number): (number, number)
	local r = math.rad(deg)
	local c, s = math.cos(r), math.sin(r)
	local dx, dy = x - px, y - py
	return px + dx * c - dy * s, py + dx * s + dy * c
end

-- Draws a sprite turned by `deg` around (px, py): the box's middle is moved where the turn
-- puts it and the box itself is turned around its middle, which is the same picture.
local function renderRotated(s: any, px: number, py: number, deg: number)
	local w = s.frameWidth * s.scaleX
	local h = s.frameHeight * s.scaleY
	local cx, cy = s.x + w / 2, s.y + h / 2
	local rx, ry = rotatePoint(cx, cy, px, py, deg)
	local ox, oy = s.x, s.y
	s.x, s.y = ox + rx - cx, oy + ry - cy
	s:render(nil)
	s.x, s.y = ox, oy
	s.gui.Rotation = deg
end

local function frame(parent: Instance, name: string, z: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Size = UDim2.fromScale(1, 1)
	f.ZIndex = z
	f.Parent = parent
	return f
end

-- FlxGradient.createGradientFlxSprite(W, H, [top, bottom], 90)
local function gradient(parent: Instance, name: string, top: Color3, bottom: Color3, z: number): Frame
	local f = frame(parent, name, z)
	f.BackgroundTransparency = 0
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(top, bottom)
	g.Rotation = 90
	g.Parent = f
	return f
end

-- A layer whose children are only drawn right of x = left, like the clipRect the original
-- puts on the song name, difficulty and small clear %. Children use the normal game positions.
local function clipLayer(parent: Instance, name: string, left: number, z: number): Frame
	local clip = frame(parent, name, z)
	clip.Position = UDim2.fromScale(left / GAME_W, 0)
	clip.Size = UDim2.fromScale((GAME_W - left) / GAME_W, 1)
	clip.ClipsDescendants = true
	local inner = frame(clip, name .. "Inner", 1)
	inner.Position = UDim2.fromScale(-left / (GAME_W - left), 0)
	inner.Size = UDim2.fromScale(GAME_W / (GAME_W - left), 1)
	return inner
end

------------------------------------------------------------------------
-- FlxBackdrop: a picture repeated along one axis, moving with a velocity
------------------------------------------------------------------------

local Backdrop = {}
Backdrop.__index = Backdrop

function Backdrop.new(parent: Instance, path: string, axis: string, spacing: number, span: number, z: number)
	local self = setmetatable({}, Backdrop)
	local first = Sprite.image(parent, path, Color3.fromRGB(255, 255, 255), Vector2.new(400, 51))
	self.w, self.h = first.frameWidth, first.frameHeight
	self.axis = axis
	self.period = (if axis == "X" then self.w else self.h) + spacing
	self.tiles = { first }
	for _ = 2, math.ceil(span / self.period) + 2 do
		table.insert(self.tiles, Sprite.image(parent, path, Color3.fromRGB(255, 255, 255), Vector2.new(400, 51)))
	end
	for _, t in self.tiles do
		t.zIndex = z
	end
	self.x, self.y = 0, 0
	self.vx, self.vy = 0, 0
	self.visible = true
	return self
end

function Backdrop:update(dt: number)
	self.x += self.vx * dt
	self.y += self.vy * dt
end

-- minC: the lowest x (or y) that has to be covered; rotation: turn around (px, py)
function Backdrop:render(minC: number, rotation: number?, px: number?, py: number?)
	local start
	if self.axis == "X" then
		start = minC + ((self.x - minC) % self.period) - self.period
	else
		start = minC + ((self.y - minC) % self.period) - self.period
	end
	for i, t in self.tiles do
		t.visible = self.visible
		if self.axis == "X" then
			t.x, t.y = start + (i - 1) * self.period, self.y
		else
			t.x, t.y = self.x, start + (i - 1) * self.period
		end
		if rotation then
			renderRotated(t, px :: number, py :: number, rotation)
		else
			t:render(nil)
		end
	end
end

function Backdrop:destroy()
	for _, t in self.tiles do
		t:destroy()
	end
end

------------------------------------------------------------------------
-- ResultScore / ScoreNum: the ten digital score digits
------------------------------------------------------------------------

local NUM_TO_STRING = { "ZERO", "ONE", "TWO", "THREE", "FOUR", "FIVE", "SIX", "SEVEN", "EIGHT", "NINE", "DISABLED" }

local ScoreNum = {}
ScoreNum.__index = ScoreNum

function ScoreNum.new(parent: Instance, clock: any, x: number, y: number)
	local self = setmetatable({}, ScoreNum)
	self.clock = clock
	local s = Sprite.atlas(parent, "resultScreen/score-digital-numbers", "-", Vector2.new(60, 80))
	for i = 1, 10 do
		s:addByPrefix(NUM_TO_STRING[i], NUM_TO_STRING[i] .. " DIGITAL", 24, false)
	end
	s:addByPrefix("DISABLED", "DISABLED", 24, false)
	s:addByPrefix("GONE", "GONE", 24, false)
	s.x, s.y = x, y
	self.sprite = s
	self.digit = 10
	self.finalDigit = 10
	self.glow = true
	self.finalDelay = 0
	s:play(NUM_TO_STRING[11], true)
	return self
end

-- set_digit
function ScoreNum:setDigit(val: number)
	local s = self.sprite
	if val >= 0 and s.curAnim and s.curAnim.name ~= NUM_TO_STRING[val + 1] then
		if self.glow then
			s:play(NUM_TO_STRING[val + 1], true, false, 0)
			self.glow = false
		else
			s:play(NUM_TO_STRING[val + 1], true, false, 4)
		end
	end
	self.digit = val
end

-- set_finalDigit
function ScoreNum:setFinalDigit(val: number)
	self.sprite:play("GONE", true, false, 0)
	self.finalDigit = val
end

function ScoreNum:playAnim()
	self.sprite:play(NUM_TO_STRING[self.digit + 1], true, false, 0)
end

function ScoreNum:shuffle()
	local loops = 41 -- (41 / 24) / (1 / 24)
	self.clock:timer(F, loops, function(_, loopsLeft)
		local temp = self.digit + 1
		if temp > 9 then
			temp = 0
		end
		self:setDigit(temp)
		if loopsLeft == 0 then
			-- finishShuffleTween
			self.clock:tween(23 / 24, 0, self.finalDigit, Ease.quadOut, function(v)
				self:setDigit(math.floor(v))
			end, function()
				self.clock:wait(self.finalDelay / 24, function()
					local cur = self.sprite.curAnim
					if cur then
						self.sprite:play(cur.name, true, false, 0)
					end
				end)
			end)
		end
	end)
end

local ResultScore = {}
ResultScore.__index = ResultScore

function ResultScore.new(parent: Instance, clock: any, x: number, y: number, digitCount: number, score: number)
	local self = setmetatable({}, ResultScore)
	self.clock = clock
	self.nums = {}
	for i = 0, digitCount - 1 do
		-- FlxSpriteGroup.add moves each member by the group's own x,y again, so the digits land at
		-- twice the group position (70 + 65i, 610), which is where the game draws them
		table.insert(self.nums, ScoreNum.new(parent, clock, x * 2 + 65 * i, y * 2))
	end
	self.scoreStart = 0
	self.visible = false
	-- set_scoreMeh
	local loopNum = #self.nums -- 1-based, the rightmost digit
	local n = math.min(math.floor(score), 10 ^ #self.nums - 1)
	while n > 0 do
		self.scoreStart += 1
		self.nums[loopNum]:setFinalDigit(n % 10)
		n = math.floor(n / 10)
		loopNum -= 1
	end
	while loopNum > 1 do
		self.nums[loopNum]:setDigit(10)
		loopNum -= 1
	end
	return self
end

function ResultScore:animateNumbers()
	local count = #self.nums
	for i = count - self.scoreStart, count - 1 do -- 0-based like the original
		self.clock:wait(math.max(0, (i - 1) / 24), function()
			local num = self.nums[i + 1]
			num.finalDelay = self.scoreStart - (i - 1)
			num:playAnim()
			num:shuffle()
		end)
	end
end

function ResultScore:update(dt: number)
	for _, n in self.nums do
		n.sprite:update(dt)
	end
end

function ResultScore:render(z: number)
	for _, n in self.nums do
		n.sprite.visible = self.visible
		n.sprite.zIndex = z
		n.sprite:render(nil)
	end
end

function ResultScore:destroy()
	for _, n in self.nums do
		n.sprite:destroy()
	end
end

------------------------------------------------------------------------
-- TallyCounter: the small counting numbers next to the categories
------------------------------------------------------------------------

local TallyCounter = {}
TallyCounter.__index = TallyCounter

function TallyCounter.new(parent: Instance, x: number, y: number, neededNumber: number, flavour: Color3?)
	local self = setmetatable({}, TallyCounter)
	self.parent = parent
	self.x, self.y = x, y
	self.curNumber = 0
	self.neededNumber = neededNumber
	self.flavour = flavour or Color3.new(1, 1, 1)
	self.digits = {} :: { any }
	self.visible = true
	if self.curNumber == neededNumber then
		self:drawNumbers()
	end
	return self
end

function TallyCounter:drawNumbers()
	local parts = {}
	local temp = math.floor(self.curNumber + 0.5)
	while temp ~= 0 do
		table.insert(parts, 1, temp % 10)
		temp = math.floor(temp / 10)
	end
	if #parts == 0 then
		parts = { 0 }
	end
	for ind, num in parts do
		local d = self.digits[ind]
		if not d then
			d = Sprite.atlas(self.parent, "resultScreen/tallieNumber", tostring(num), Vector2.new(43, 50))
			for i = 0, 9 do
				d:addByPrefix(tostring(i), i .. " small", 24, false)
			end
			d.relX = (ind - 1) * 43
			self.digits[ind] = d
		end
		d:play(tostring(num))
		d.color = self.flavour
	end
end

function TallyCounter:update()
	if self.curNumber < self.neededNumber then
		self:drawNumbers()
	end
end

function TallyCounter:render(z: number)
	for _, d in self.digits do
		d.x, d.y = self.x + d.relX, self.y
		d.visible = self.visible
		d.zIndex = z
		d:render(nil)
	end
end

function TallyCounter:destroy()
	for _, d in self.digits do
		d:destroy()
	end
end

------------------------------------------------------------------------
-- ClearPercentCounter: "CLEAR 87%", big in the middle or small in the top bar
------------------------------------------------------------------------

local ClearPercentCounter = {}
ClearPercentCounter.__index = ClearPercentCounter

function ClearPercentCounter.new(parent: Instance, x: number, y: number, startingNumber: number, small: boolean)
	local self = setmetatable({}, ClearPercentCounter)
	self.parent = parent
	self.x, self.y = x, y
	self.curNumber = startingNumber
	self.small = small
	self.visible = true
	self.alpha = 1
	local text = Sprite.image(
		parent,
		"resultScreen/clearPercent/clearPercentText" .. (if small then "Small" else ""),
		Color3.new(1, 1, 1),
		if small then Vector2.new(28, 33) else Vector2.new(251, 158)
	)
	self.text = text
	self.textX = if small then 40 else 0
	self.digits = {} :: { any }
	self:drawNumbers()
	return self
end

function ClearPercentCounter:setNumber(n: number)
	if n ~= self.curNumber then
		self.curNumber = n
		self:drawNumbers()
	end
end

function ClearPercentCounter:drawNumbers()
	local parts = {}
	local temp = math.floor(self.curNumber + 0.5)
	while temp > 0 do
		table.insert(parts, 1, temp % 10)
		temp = math.floor(temp / 10)
	end
	if #parts == 0 then
		parts = { 0 }
	end
	local small = self.small
	for ind, num in parts do
		local digitOffset = if #parts == 1 then 1 elseif #parts == 3 then -1 else 0
		local digitSize = if small then 32 else 72
		local heightOffset = if small then -4 else 0
		local xPos = (ind - 1 + digitOffset) * digitSize + (if small then -24 else 0)
		local yPos = (ind - 1 + digitOffset) * heightOffset + (if small then 0 else 72)
		local d = self.digits[ind]
		if not d then
			local variant = if #parts == 3 then ind >= 2 else ind >= 1
			local sheet = if small then "Small" elseif variant then "Right" else "Left"
			d = Sprite.atlas(
				self.parent,
				"resultScreen/clearPercent/clearPercentNumber" .. sheet,
				tostring(num),
				if small then Vector2.new(32, 30) else Vector2.new(72, 90)
			)
			for i = 0, 9 do
				d:addByPrefix(tostring(i), "number " .. i .. " 0", 24, false)
			end
			self.digits[ind] = d
		end
		d:play(tostring(num))
		d.relX, d.relY = xPos, yPos
		d.shown = true
	end
	for ind = #parts + 1, #self.digits do
		self.digits[ind].shown = false
	end
end

function ClearPercentCounter:height(): number
	local top, bottom = 0, self.text.frameHeight
	for _, d in self.digits do
		if d.shown then
			top = math.min(top, d.relY)
			bottom = math.max(bottom, d.relY + d.frameHeight)
		end
	end
	return bottom - top
end

function ClearPercentCounter:update(dt: number)
	for _, d in self.digits do
		d:update(dt)
	end
end

function ClearPercentCounter:render(z: number)
	local t = self.text
	t.x, t.y = self.x + self.textX, self.y
	t.visible = self.visible
	t.alpha = self.alpha
	t.zIndex = z
	t:render(nil)
	for _, d in self.digits do
		d.x, d.y = self.x + d.relX, self.y + d.relY
		d.visible = self.visible and d.shown
		d.alpha = self.alpha
		d.zIndex = z
		d:render(nil)
	end
end

function ClearPercentCounter:destroy()
	self.text:destroy()
	for _, d in self.digits do
		d:destroy()
	end
end

------------------------------------------------------------------------
-- The song name: FlxBitmapText with the tardling font, letterSpacing -15, angle -4.4
------------------------------------------------------------------------

local FONT_LETTERS = "AaBbCcDdEeFfGgHhiIJjKkLlMmNnOoPpQqRrSsTtUuVvWwXxYyZz:1234567890().-"
local CHAR_W, CHAR_H = 49, 61
local LETTER_SPACING = -15

local SongName = {}
SongName.__index = SongName

function SongName.new(parent: Instance, text: string)
	local self = setmetatable({}, SongName)
	self.letters = {} :: { any }
	self.x, self.y = 0, 0
	self.angle = -4.4
	self.visible = false
	local cursor = 0
	for i = 1, #text do
		local ch = string.sub(text, i, i)
		local index = string.find(FONT_LETTERS, ch, 1, true)
		if ch == " " then
			cursor += CHAR_W + LETTER_SPACING
		elseif index then
			local s = Sprite.atlas(parent, "resultScreen/tardlingSpritesheet", ch, Vector2.new(CHAR_W, CHAR_H))
			if s.data then
				for _, fr in s.data.frames do
					if fr.name == tostring(index - 1) then
						s:_setFrame(fr)
						break
					end
				end
			end
			s.relX = cursor
			table.insert(self.letters, s)
			cursor += CHAR_W + LETTER_SPACING
		end
	end
	self.width = math.max(0, cursor - LETTER_SPACING)
	self.height = CHAR_H
	return self
end

function SongName:render(z: number)
	local cx, cy = self.x + self.width / 2, self.y + self.height / 2
	for _, s in self.letters do
		s.x, s.y = self.x + s.relX, self.y
		s.visible = self.visible
		s.zIndex = z
		renderRotated(s, cx, cy, self.angle)
	end
end

function SongName:destroy()
	for _, s in self.letters do
		s:destroy()
	end
end

------------------------------------------------------------------------
-- The playable character's results animations (data/players/<id>.json "results")
------------------------------------------------------------------------

local function playerResultsData(charId: string?): (string, any)
	-- PlayerRegistry.getCharacterOwnerId: whose ownedChars has this character
	local boy = Assets.getData("Players/boy")
	local owner = "boy"
	if boy and boy.allOwnedChars and charId then
		for id, owned in boy.allOwnedChars do
			if table.find(owned, charId) then
				owner = id
				break
			end
		end
	end
	if owner == "boy" then
		return "boy", Assets.getData("Players/boyResults")
	end
	local data = Assets.getData("Players/" .. owner)
	if not data then
		return "boy", Assets.getData("Players/boyResults")
	end
	return owner, data.results
end

-- One texture atlas animation, with the onFinish rules from ResultState.create
local function newAtlasAnimation(parent: Instance, animData: any)
	local path = animData.assetPath
	local s = AnimateSprite.new(parent, path, "RESULTS", Vector2.new(500, 500))
	local offsets = animData.offsets or { 0, 0 }
	s.x, s.y = offsets[1], offsets[2]
	s.scaleX = animData.scale or 1
	s.scaleY = animData.scale or 1
	s.zIndex = (animData.zIndex or 500) + Z
	s.visible = false
	local fps = (s.data and s.data.fps) or 24
	-- anim.play(""): the default symbol, i.e. the whole main timeline, played once
	s:addByTimeline("", fps, false)

	local function playLabel(label: string, frame: number?)
		if not s:hasAnimation(label) then
			-- FunkinSprite.hasAnimation adds a missing frame label on first use
			s:addByFrameLabel(label, label, fps, false)
		end
		s:play(label, true, false, frame)
	end

	local script = animData.scriptClass
	s.onFinish = function(name: string)
		if script == "PicoGoodResults" then
			if name ~= "" then
				playLabel("loop", 0)
				if s.curAnim then
					s.curAnim.looped = true
				end
			end
			return
		end
		if animData.looped == false then
			s:pause()
		elseif animData.loopFrameLabel then
			playLabel(animData.loopFrameLabel)
			if s.curAnim then
				s.curAnim.looped = true
			end
		elseif animData.loopFrame then
			s:play("", true, false, animData.loopFrame)
		end
	end

	local entry = {
		sprite = s,
		delay = animData.delay or 0,
		sound = animData.sound,
	}
	function entry.start()
		s.visible = true
		if script == "PicoGoodResults" then
			-- PicoGoodResults.overrideAnimation: 5% the fat GIRL intro, 20% the Cassandra one
			local roll = math.random() * 100
			if roll < 5 then
				playLabel("intro fat girl", 0)
			elseif math.random() * 100 < 20 then
				playLabel("intro cass", 0)
			else
				playLabel("intro", 0)
			end
		else
			playLabel(animData.startFrameLabel or "")
		end
		if entry.sound and entry.sound ~= "" then
			local snd = string.match(entry.sound, ":(.+)$") or entry.sound
			Audio.playOnce(snd, 1)
		end
	end
	return entry
end

local function newSparrowAnimation(parent: Instance, animData: any)
	local s = Sprite.atlas(parent, animData.assetPath, "RESULTS", Vector2.new(400, 400))
	local offsets = animData.offsets or { 0, 0 }
	s.x, s.y = offsets[1], offsets[2]
	s.zIndex = Z -- createSparrow leaves zIndex at 0 (the data's zIndex isn't read here)
	s.visible = false
	s:addByPrefix("idle", "", 24, false)
	if animData.loopFrame then
		s.onFinish = function()
			s:play("idle", true, false, animData.loopFrame)
		end
	end
	local entry = { sprite = s, delay = animData.delay or 0 }
	function entry.start()
		s.visible = true
		s:play("idle", true)
	end
	return entry
end

------------------------------------------------------------------------
-- the state
------------------------------------------------------------------------

function Results.new(manager, args: any?)
	local self = setmetatable({}, Results)
	self.manager = manager
	local a = args or {}
	self.args = a
	self.tallies = a.tallies or {}
	self.score = a.score or 0
	self.rank = Results.calculateRank(self.tallies) or "MEH"
	self.clock = Clock.new()
	self.busy = false
	self.leaving = false
	self.objects = {} :: { any } -- things with update(dt)
	self.characterAnims = {} :: { any }
	self.movingSongStuff = false
	self.speedX, self.speedY = 0, 0
	self.clearPercentTarget = 100
	self.clearPercentLerp = 0
	return self
end

function Results:create(layer: Frame)
	self.layer = layer
	Audio.stopMusic()
	local clock = self.clock
	local rank = self.rank
	local delays = RANK_DELAYS[rank]

	-- cameraBG: the yellow gradient
	gradient(layer, "Background", Color3.fromRGB(254, 204, 92), Color3.fromRGB(253, 192, 92), 1)
	-- cameraScroll: the rank rows, turned -3.8 degrees (added by displayRankText)
	self.scrollLayer = frame(layer, "RankScroll", 2)
	-- cameraEverything: the rest
	local main = frame(layer, "Everything", 3)
	self.main = main

	local bgFlash = gradient(main, "BgFlash", Color3.fromRGB(255, 241, 166), Color3.fromRGB(255, 241, 190), 20 + Z)
	bgFlash.Visible = false
	self.bgFlash = { gui = bgFlash, alpha = 1, visible = false }

	-- the sound system falls into place behind the score
	local soundSystem = Sprite.atlas(main, "resultScreen/soundSystem", "", Vector2.new(600, 400))
	soundSystem:addByPrefix("idle", "sound system", 24, false)
	soundSystem.x, soundSystem.y = -15, -180
	soundSystem.visible = false
	soundSystem.zIndex = 1100 + Z
	self.soundSystem = soundSystem
	clock:wait(8 * F, function()
		soundSystem:play("idle")
		soundSystem.visible = true
	end)

	-- the playable character's animations for this rank
	local playerId, resultsData = playerResultsData(self.args.characterId)
	self.playerId = playerId
	self.resultsData = resultsData
	-- Boy's perfect scene (Boy and Girl in bed) was taken out on request: his perfect ranks show
	-- his EXCELLENT animation, with the PERFECT text and music. Other characters keep theirs.
	local animKey = RANK_ANIMS[rank]
	if playerId == "boy" and (animKey == "perfect" or animKey == "perfectGold") then
		animKey = "excellent"
	end
	for _, animData in (resultsData and resultsData[animKey]) or {} do
		local filter = animData.filter or "both"
		if filter ~= "both" then
			if Preferences.naughtyness and filter ~= "naughty" or not Preferences.naughtyness and filter ~= "safe" then
				continue
			end
		end
		if not animData.assetPath then
			continue
		end
		if animData.renderType == "sparrow" then
			table.insert(self.characterAnims, newSparrowAnimation(main, animData))
		else
			table.insert(self.characterAnims, newAtlasAnimation(main, animData))
		end
	end

	-- difficulty, song name and the small clear % sit in the top bar, cut off left of x = 520
	local clip = clipLayer(main, "SongInfo", 520, 1000 + Z)
	self.clip = clip
	local difficultyId = self.args.difficulty or "normal"
	local difficulty = Sprite.image(
		clip,
		"resultScreen/diff_" .. difficultyId,
		Color3.fromRGB(255, 255, 255),
		Vector2.new(227, 58),
		string.upper(difficultyId)
	)
	difficulty.zIndex = 1
	self.difficulty = difficulty
	self.songName = SongName.new(clip, self.args.title or "")
	self.clearPercentSmall = ClearPercentCounter.new(clip, GAME_W / 2 + 300, GAME_H / 2 - 100, 100, true)
	self.clearPercentSmall.visible = false

	-- the black bar slides down from the top
	local bar = Sprite.image(main, "resultScreen/topBarBlack", Color3.new(0, 0, 0), Vector2.new(1294, 148))
	bar.y = -bar.frameHeight
	bar.zIndex = 1010 + Z
	self.blackTopBar = bar
	clock:tweenProps(bar, { y = 0 }, 7 * F, Ease.quartOut, function()
		self.songName.visible = true
	end, 3 * F)

	local angleRad = math.rad(self.songName.angle)
	self.baseSpeedX, self.baseSpeedY = -math.cos(angleRad), -math.sin(angleRad)
	self.speedX, self.speedY = self.baseSpeedX, self.baseSpeedY
	self:timerThenSongName(1.0, false)

	-- "RESULTS", the category list and "SCORE"
	local resultsAnim = Sprite.atlas(main, "resultScreen/results", "RESULTS", Vector2.new(600, 200))
	resultsAnim:addByPrefix("result", "results instance 1", 24, false)
	resultsAnim.x, resultsAnim.y = GAME_W - 1480, -10
	resultsAnim.visible = false
	resultsAnim.zIndex = 1200 + Z
	self.resultsAnim = resultsAnim
	clock:wait(6 * F, function()
		resultsAnim.visible = true
		resultsAnim:play("result")
	end)

	local ratingsPopin = Sprite.atlas(main, "resultScreen/ratingsPopin", "TOTAL NOTES", Vector2.new(400, 350))
	ratingsPopin:addByPrefix("idle", "Categories", 24, false)
	ratingsPopin.x, ratingsPopin.y = -135, 135
	ratingsPopin.visible = false
	ratingsPopin.zIndex = 1200 + Z
	self.ratingsPopin = ratingsPopin
	clock:wait(21 * F, function()
		ratingsPopin.visible = true
		ratingsPopin:play("idle")
	end)

	local scorePopin = Sprite.atlas(main, "resultScreen/scorePopin", "SCORE", Vector2.new(300, 100))
	scorePopin:addByPrefix("score", "tally score", 24, false)
	scorePopin.x, scorePopin.y = -180, 515
	scorePopin.visible = false
	scorePopin.zIndex = 1200 + Z
	self.scorePopin = scorePopin
	clock:wait(36 * F, function()
		scorePopin.visible = true
		scorePopin:play("score")
	end)

	self.resultScore = ResultScore.new(main, clock, 35, 305, 10, self.score)
	clock:wait(37 * F, function()
		self.resultScore.visible = true
		self.resultScore:animateNumbers()
		self:startRankTallySequence()
	end)

	clock:wait(delays[2] * F, function()
		self:afterRankTallySequence()
	end)
	clock:wait(delays[3] * F, function()
		self:displayRankText()
	end)

	local highscoreNew = Sprite.atlas(main, "resultScreen/highscoreNew", "NEW HIGHSCORE", Vector2.new(400, 100))
	highscoreNew:addByPrefix("new", "highscoreAnim0", 24, false)
	highscoreNew.x, highscoreNew.y = 44, 557
	highscoreNew.visible = false
	highscoreNew.zIndex = 1200 + Z
	self.highscoreNew = highscoreNew
	clock:wait(delays[4] * F, function()
		if self.args.isNewHighscore then
			highscoreNew.visible = true
			highscoreNew:play("new")
			highscoreNew.onFinish = function()
				highscoreNew:play("new", true, false, 16)
			end
		else
			highscoreNew.visible = false
		end
	end)

	-- the tallies
	local t = self.tallies
	local hStuf = 50
	local tallies = {}
	local totalHit = TallyCounter.new(main, 375, hStuf * 3, t.totalNotesHit or 0)
	local maxCombo = TallyCounter.new(main, 375, hStuf * 4, t.maxCombo or 0)
	if (t.totalNotesHit or 0) >= 1000 then
		totalHit.x -= 30
		maxCombo.x -= 30
	end
	table.insert(tallies, totalHit)
	table.insert(tallies, maxCombo)
	hStuf += 4
	local extraY = 7
	local rows = {
		{ 230, t.sick, Color3.fromRGB(0x89, 0xE5, 0x9E) },
		{ 210, t.good, Color3.fromRGB(0x89, 0xC9, 0xE5) },
		{ 190, t.bad, Color3.fromRGB(0xE6, 0xCF, 0x8A) },
		{ 220, t.meh, Color3.fromRGB(0xE6, 0x8C, 0x8A) },
		{ 260, t.missed, Color3.fromRGB(0xC6, 0x8A, 0xE6) },
	}
	for i, r in rows do
		table.insert(tallies, TallyCounter.new(main, r[1], hStuf * (4 + i) + extraY, r[2] or 0, r[3]))
	end
	self.talliesGroup = tallies
	for ind, rating in tallies do
		rating.visible = false
		clock:wait(0.3 * (ind - 1) + 1.2, function()
			rating.visible = true
			clock:tween(0.5, rating.curNumber, rating.neededNumber, Ease.quartOut, function(v)
				rating.curNumber = v
			end)
		end)
	end

	-- the music, after the rank's music delay
	clock:wait(delays[1] * F, function()
		self:startMusic()
	end)

	-- rankBg: black, for the rank slam (not used here)
end

function Results:startMusic()
	if self.leaving then
		return
	end
	local music = (self.resultsData and self.resultsData.music and self.resultsData.music[self.rank]) or "resultsNORMAL"
	local intro = music .. "-intro"
	if Assets.hasSoundKey(intro) and Assets.getSound(intro) then
		Audio.playMusic(intro, { looped = false, restartTrack = true })
		local sound = Audio.music
		if sound then
			self.introConnection = sound.Ended:Connect(function()
				self.introConnection:Disconnect()
				self.introConnection = nil
				if not self.leaving then
					Audio.playMusic(music, { looped = true, restartTrack = true })
				end
			end)
		end
		self.introPlaying = true
	else
		Audio.playMusic(music, { looped = true, restartTrack = true })
	end
end

function Results:startRankTallySequence()
	local bgFlash = self.bgFlash
	bgFlash.visible = true
	bgFlash.alpha = 1
	self.clock:cancelTweensOf(bgFlash)
	self.clock:tweenProps(bgFlash, { alpha = 0 }, 5 * F)

	local clearPercentFloat = if (self.tallies.totalNotes or 0) == 0
		then 0
		else Results.tallyCompletion(self.tallies) * 100
	self.clearPercentTarget = math.floor(clearPercentFloat)
	self.clearPercentLerp = math.max(0, self.clearPercentTarget - 36)

	local counter = ClearPercentCounter.new(self.main, GAME_W / 2 + 190, GAME_H / 2 - 70, self.clearPercentLerp, false)
	self.clearPercentCounter = counter
	self.clock:tween(58 / 24, self.clearPercentLerp, self.clearPercentTarget, Ease.quartOut, function(v)
		local n = math.floor(v + 0.5)
		if n ~= self.clearPercentLerp then
			self.clearPercentLerp = n
			Audio.playOnce("scrollMenu")
		end
		counter:setNumber(n)
	end, function()
		Audio.playOnce("confirmMenu")
		counter:setNumber(self.clearPercentTarget)
		self.clock:wait(0.25, function()
			self.clock:tweenProps(counter, { alpha = 0 }, 0.5, Ease.quartOut, function()
				counter.visible = false
			end, 0.5)
		end)
	end)
end

function Results:displayRankText()
	local bgFlash = self.bgFlash
	bgFlash.visible = true
	bgFlash.alpha = 1
	self.clock:cancelTweensOf(bgFlash)
	self.clock:tweenProps(bgFlash, { alpha = 0 }, 14 * F)

	local rankName = RANK_TEXT[self.rank]
	local vert = Backdrop.new(self.main, "resultScreen/rankText/rankText" .. rankName, "Y", 30, GAME_H, 990 + Z)
	vert.x, vert.y = GAME_W - 44, 100
	self.rankTextVert = vert
	self.clock:flicker(vert, 2 * F * 3, 2 * F, true, true)
	self.clock:wait(30 * F, function()
		vert.vy = -80
	end)

	self.rankRows = {}
	for i = 0, 11 do
		local row = Backdrop.new(self.scrollLayer, "resultScreen/rankText/rankScroll" .. rankName, "X", 10, 1700, 1)
		row.x = GAME_W / 2 - 320
		row.y = 50 + (135 * i / 2) + 10
		row.vx = if i % 2 == 0 then -7 else 7
		table.insert(self.rankRows, row)
	end
end

function Results:afterRankTallySequence()
	self:showSmallClearPercent()
	for _, entry in self.characterAnims do
		self.clock:wait(entry.delay, function()
			entry.start()
		end)
	end
end

function Results:showSmallClearPercent()
	local small = self.clearPercentSmall
	small.visible = true
	small:setNumber(self.clearPercentTarget)
	self.clock:wait(2.5, function()
		self.movingSongStuff = true
	end)
end

-- timerThenSongName: drop the difficulty, small clear % and song name into the bar
function Results:timerThenSongName(timerLength: number, autoScroll: boolean)
	self.movingSongStuff = false
	local clock = self.clock
	local barOffset = self.blackTopBar.frameHeight - 148
	local difficulty = self.difficulty
	local small = self.clearPercentSmall
	local songName = self.songName
	clock:cancelTweensOf(difficulty)
	clock:cancelTweensOf(small)
	clock:cancelTweensOf(songName)

	difficulty.x = 555
	local diffYTween = 122
	difficulty.y = -difficulty.frameHeight
	clock:tweenProps(difficulty, { y = diffYTween + barOffset }, 0.5, Ease.expoOut, nil, 0.8)

	small.x = difficulty.x + difficulty.frameWidth + 60
	small.y = -small:height()
	clock:tweenProps(small, { y = (122 - 5) + barOffset }, 0.5, Ease.expoOut, nil, 0.85)

	songName.y = -songName.height
	local freakedupnumber = -(songName.width * 0.5) * math.sin(math.rad(songName.angle)) - 10
	clock:tweenProps(songName, { y = (diffYTween - 25 - freakedupnumber) + barOffset }, 0.5, Ease.expoOut, nil, 0.9)
	songName.x = small.x + 94

	clock:wait(timerLength, function()
		local tx, ty = self.baseSpeedX, self.baseSpeedY
		self.speedX, self.speedY = 0, 0
		clock:tween(0.7, 0, 1, Ease.quadIn, function(v)
			self.speedX, self.speedY = tx * v, ty * v
		end)
		self.movingSongStuff = autoScroll
	end)
end

function Results:leave()
	if self.busy or self.leaving then
		return
	end
	self.leaving = true
	-- the music fades out while its pitch jumps up and drops
	local sound = Audio.music
	if sound then
		Audio.fadeOut(0.8, 0)
		self.clock:tween(0.1, 1, 3, nil, function(v)
			if sound.Parent then
				sound.PlaybackSpeed = v
			end
		end, function()
			self.clock:tween(0.4, 3, 0.5, nil, function(v)
				if sound.Parent then
					sound.PlaybackSpeed = v
				end
			end)
		end)
	end
	local States = script.Parent
	-- back to the menu under the sticker transition (ResultState: StickerSubState)
	local opts = { stickers = self.args.stickerPack or "default" }
	if self.args.storyMode then
		self.manager:switch(require(States:FindFirstChild("StoryMenu") :: ModuleScript) :: any, nil, opts)
	else
		-- a better rank than the song had (ResultState: isScoreValid and isPersonalBest) plays the
		-- rank slam on its capsule back in Freeplay
		local menuArgs: any = { openFreeplay = true }
		local newRank = if self.rank == "MEH" then "SHIT" else self.rank
		local oldRank = Save.calculateRank(self.args.prevScoreData)
		if not self.args.isPracticeMode and Save.rankBetter(newRank, oldRank) then
			menuArgs.freeplayArgs = {
				fromResults = {
					oldRank = oldRank,
					newRank = newRank,
					songId = self.args.songId,
					difficultyId = self.args.difficulty,
					playRankAnim = true,
				},
			}
		end
		self.manager:switch(require(States:FindFirstChild("MainMenu") :: ModuleScript) :: any, menuArgs, opts)
	end
end

function Results:update(dt: number)
	self.clock:update(dt)

	if self.movingSongStuff then
		local sx, sy = self.speedX * 60 * dt, self.speedY * 60 * dt
		self.songName.x += sx
		self.difficulty.x += sx
		self.clearPercentSmall.x += sx
		self.songName.y += sy
		self.difficulty.y += sy
		self.clearPercentSmall.y += sy
		if self.songName.x + self.songName.width < 100 then
			self:timerThenSongName(3.0, true)
		end
	end

	for _, s in { self.soundSystem, self.resultsAnim, self.ratingsPopin, self.scorePopin, self.highscoreNew } do
		s:update(dt)
	end
	self.resultScore:update(dt)
	for _, t in self.talliesGroup do
		t:update()
	end
	for _, entry in self.characterAnims do
		entry.sprite:update(dt)
	end
	if self.clearPercentCounter then
		self.clearPercentCounter:update(dt)
	end
	self.clearPercentSmall:update(dt)
	if self.rankTextVert then
		self.rankTextVert:update(dt)
	end
	for _, row in self.rankRows or {} do
		row:update(dt)
	end

	if not self.leaving and (Controls.justPressed("ACCEPT") or Controls.justPressed("PAUSE")) then
		self:leave()
	end

	self:render()
end

function Results:render()
	local flash = self.bgFlash
	flash.gui.Visible = flash.visible and flash.alpha > 0
	flash.gui.BackgroundTransparency = 1 - flash.alpha

	for _, s in
		{ self.soundSystem, self.resultsAnim, self.ratingsPopin, self.scorePopin, self.highscoreNew, self.blackTopBar }
	do
		s:render(nil)
	end
	self.resultScore:render(1200 + Z)
	for _, t in self.talliesGroup do
		t:render(1200 + Z)
	end
	for _, entry in self.characterAnims do
		entry.sprite:render(nil)
	end
	if self.clearPercentCounter then
		self.clearPercentCounter:render(450 + Z)
	end
	self.difficulty:render(nil)
	self.clearPercentSmall:render(1)
	self.songName:render(1)
	if self.rankTextVert then
		self.rankTextVert:render(-self.rankTextVert.period)
	end
	for _, row in self.rankRows or {} do
		-- cameraScroll.canvas.rotation = -3.8: the canvas turns around its top-left corner
		row:render(-300, -3.8, 0, 0)
	end
end

function Results:destroy()
	if self.introConnection then
		self.introConnection:Disconnect()
		self.introConnection = nil
	end
	self.clock:clear()
	if Audio.music then
		Audio.music.PlaybackSpeed = 1
	end
	Audio.stopMusic()
	for _, s in
		{
			self.soundSystem,
			self.resultsAnim,
			self.ratingsPopin,
			self.scorePopin,
			self.highscoreNew,
			self.blackTopBar,
			self.difficulty,
		}
	do
		s:destroy()
	end
	self.resultScore:destroy()
	for _, t in self.talliesGroup do
		t:destroy()
	end
	for _, entry in self.characterAnims do
		entry.sprite:destroy()
	end
	if self.clearPercentCounter then
		self.clearPercentCounter:destroy()
	end
	self.clearPercentSmall:destroy()
	self.songName:destroy()
	if self.rankTextVert then
		self.rankTextVert:destroy()
	end
	for _, row in self.rankRows or {} do
		row:destroy()
	end
end

return Results
