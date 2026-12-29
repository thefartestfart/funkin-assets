--!strict
-- SongMenuItem: one song's capsule in the freeplay list (funkin.ui.freeplay.SongMenuItem),
-- with CapsuleText (the song name) and CapsuleNumber (the rating and BPM digits) folded in.
--
-- Like FlxSpriteGroup, every piece's position is relative to the capsule's x, y.
-- Each capsule draws in its own frame, so a later capsule draws over an earlier one.
-- The rank badge glows through a blur shader and an ADD blend in the original; Roblox has neither,
-- so its blurred copy is drawn see-through on top. Not included: the "new" badge's hue shader,
-- and the blur shader on the glow (an outline stands in for it). The original's grey shader on
-- capsules that aren't picked is made but never put on anything, so those capsules aren't darkened.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local Assets = require(Engine.Assets)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Sprite = require(Engine.Sprite)
local Parts = require(script.Parent.Parts)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local NUM_TO_STRING = Parts.NUM_TO_STRING
local REAL_SCALED = 0.8
local X_FRAMES = { 1.7, 1.8, 0.85, 0.85, 0.97, 0.97, 1 }
local X_POS_LERP = { 0, 0, 0.16, 0.16, 0.22, 0.22, 0.245 }
local X_POS_OUT_LERP = { 0.245, 0.75, 0.98, 0.98, 1.2 }
-- the dark inside of a capsule, behind the song name. An unselected name is drawn at 60% alpha in
-- the original; here it's mixed with this colour instead, because the outline is made of
-- overlapping copies of each letter that would add back up to a solid colour if faded one by one
local CAPSULE_INSIDE = Color3.fromRGB(10, 10, 16)
local WHITE = Color3.new(1, 1, 1)

-- MathUtil.smoothLerpPrecision
local function smoothLerpPrecision(base: number, target: number, dt: number, duration: number): number
	if dt == 0 then
		return base
	end
	if base == target then
		return target
	end
	return target + math.pow(1 / 100, dt / duration) * (base - target)
end

local SongMenuItem = {}
SongMenuItem.__index = SongMenuItem

local iconNames: { string }? = nil
local function hasIcon(name: string): boolean
	if not iconNames then
		iconNames = Assets.getData("FreeplayIcons") or {}
	end
	return table.find(iconNames :: { string }, name) ~= nil
end

-- fp: the freeplay screen (clock, style); zIndex: where this capsule draws in the list
function SongMenuItem.new(fp, zIndex: number)
	local self = setmetatable({}, SongMenuItem)
	self.fp = fp
	self.x, self.y = 0, 0
	self.targetX, self.targetY = 0, 0
	self.visible = true
	self.alpha = 1
	self.doLerp = false
	self.doJumpIn = false
	self.doJumpOut = false
	self.selected = false
	self.forceHighlight = false
	self.index = 0
	self.curSelected = 0
	self.freeplayData = nil :: any
	self.frameInTicker, self.frameInTypeBeat = 0, 0
	self.frameOutTicker, self.frameOutTypeBeat = 0, 0
	self.handles = {} :: { any }

	local frame = Instance.new("Frame")
	frame.Name = "Capsule"
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	frame.ZIndex = zIndex
	frame.Parent = fp.root
	self.gui = frame

	local z = 0
	local function nextZ(): number
		z += 1
		return z
	end
	local style = fp.styleData or {}
	self.parts = {} :: { any }
	local function add(s: any, rx: number, ry: number)
		s.rx, s.ry = rx, ry
		s.zIndex = nextZ()
		table.insert(self.parts, s)
		return s
	end

	local capsule = Sprite.atlas(
		frame,
		style.capsuleAsset or "freeplay/freeplayCapsule/capsule/freeplayCapsule",
		"",
		Vector2.new(612, 132)
	)
	capsule:addByPrefix("selected", "mp3 capsule w backing0", 24, true)
	capsule:addByPrefix("unselected", "mp3 capsule w backing NOT SELECTED", 24, true)
	add(capsule, 0, 0)
	self.capsuleWidth, self.capsuleHeight = capsule.frameWidth, capsule.frameHeight
	if capsule.data == nil then
		-- before the capsule art is uploaded, show a plain bar
		self.capsuleWidth, self.capsuleHeight = 612, 132
	end
	self.capsule = capsule

	local bpmText = Sprite.image(frame, "freeplay/freeplayCapsule/bpmtext", WHITE, Vector2.new(40, 12))
	bpmText:setGraphicSize(bpmText.width * 0.9)
	self.bpmText = add(bpmText, 144, 87)

	local difficultyText = Sprite.image(frame, "freeplay/freeplayCapsule/difficultytext", WHITE, Vector2.new(60, 12))
	difficultyText:setGraphicSize(difficultyText.width * 0.9)
	self.difficultyText = add(difficultyText, 414, 87)

	-- weekText: the level's name ("week 1") drawn in a 20 px font, 0xFF21242E
	local week = Parts.makeLabel(frame, Parts.WEEK_FONT, 20, Color3.fromRGB(0x21, 0x24, 0x2E), nextZ())
	week.Name = "WeekText"
	week.Visible = false
	week.AutomaticSize = Enum.AutomaticSize.XY
	self.weekText = week
	self.weekOffsetX, self.weekOffsetY = 0, 0

	self.difficultyNumbers = {}
	for i = 0, 1 do
		table.insert(self.difficultyNumbers, add(self:newNumber(frame, true), 466 + i * 30, 32))
	end
	self.bpmNumbers = {}
	for i = 0, 2 do
		table.insert(self.bpmNumbers, add(self:newNumber(frame, false), 185 + i * 11, 88.5))
	end

	-- CapsuleText: a clipping box with the white name inside; the glow is an outline
	local clip = Instance.new("Frame")
	clip.Name = "SongText"
	clip.BackgroundTransparency = 1
	clip.ClipsDescendants = true
	clip.ZIndex = nextZ()
	clip.Parent = frame
	local textScale = Instance.new("UIScale")
	textScale.Parent = clip
	local songLabel = Parts.makeLabel(clip, Parts.PIXEL_FONT, math.floor(40 * REAL_SCALED), WHITE, 1)
	songLabel.Name = "Text"
	songLabel.Text = "Random"
	songLabel.Gutter = 0 -- the 2 px gutter is in the position below
	songLabel.Deferred = true -- letters are made the first time the capsule is near the screen
	songLabel.Shown = false
	songLabel.OutlineColor = Parts.rgb(0x00CCFF)
	songLabel.Outline = 2
	self.songText = {
		clip = clip,
		label = songLabel,
		uiScale = textScale,
		rx = self.capsuleWidth * 0.26,
		ry = 45,
		text = "Random",
		width = 0,
		height = math.floor(40 * REAL_SCALED) * 1.2 + 4,
		clipWidth = 255,
		tooLong = false,
		offsetX = 0,
		alpha = 1,
		selAlpha = 1,
		visible = true,
		blurredVisible = true,
		scale = 1,
		color = WHITE,
		glowColor = Parts.rgb(0x00CCFF),
	}
	if style.capsuleTextColors and style.capsuleTextColors[1] then
		local hex = string.match(style.capsuleTextColors[1], "%x%x%x%x%x%x$")
		if hex then
			self.songText.glowColor = Parts.rgb(tonumber(hex, 16) :: number)
		end
	end
	self:setText("Random")

	-- an empty PixelatedIcon until setCharacter loads the real one (boypixel is an atlas)
	local icon = Sprite.atlas(frame, "freeplay/icons/boypixel", "", Vector2.new(32, 32))
	icon.visible = false
	self.pixelIcon = add(icon, 160, 35)
	-- where every icon goes (a health icon a little up and left): from here, not from the icon
	-- before it, so swapping between the two kinds doesn't walk it across the capsule
	self.iconBaseX, self.iconBaseY = 160, 35
	self.iconChar = ""

	-- FreeplayRank: the rank badge (the fake one is the old rank during the rank slam), then the
	-- sparkle that a Perfect (gold) badge gets every few seconds
	local function newRank(): any
		local r = Sprite.atlas(frame, "freeplay/rankbadges", "", Vector2.new(40, 50))
		r:addByPrefix("PERFECT", "PERFECT rank0", 24, false)
		r:addByPrefix("EXCELLENT", "EXCELLENT rank0", 24, false)
		r:addByPrefix("GOOD", "GOOD rank0", 24, false)
		r:addByPrefix("PERFECTSICK", "PERFECT rank GOLD", 24, false)
		r:addByPrefix("GREAT", "GREAT rank0", 24, false)
		r:addByPrefix("LOSS", "LOSS rank0", 24, false)
		r.scaleX, r.scaleY = 0.9, 0.9
		r:updateHitbox()
		r.visible = false
		r.rank = nil
		return add(r, 420, 41)
	end
	self.fakeRanking = newRank()
	self.fakeBlurredRanking = newRank()
	self.ranking = newRank()
	self.blurredRanking = newRank()
	self.fakeBlurredRanking.blurred = true
	self.blurredRanking.blurred = true
	local sparkle = Sprite.atlas(frame, "freeplay/sparkle", "", Vector2.new(40, 40))
	sparkle:addByPrefix("sparkle", "sparkle Export0", 24, false)
	sparkle:play("sparkle", true)
	sparkle.scaleX, sparkle.scaleY = 0.8, 0.8
	sparkle.visible = false
	sparkle.alpha = 0.7
	self.sparkle = add(sparkle, 420, 41)

	local fav = Sprite.atlas(frame, "freeplay/favHeart", "", Vector2.new(50, 50))
	fav:addByPrefix("fav", "favorite heart", 24, false)
	fav:play("fav")
	fav:setGraphicSize(50, 50)
	fav.visible = false
	self.favIcon = add(fav, 380, 40)

	-- newText: the "NEW" badge on the newest update's songs (FreeplaySongData.isNew), at 454, 9,
	-- 0.9 of its size
	local newText = Sprite.atlas(frame, "freeplay/freeplayCapsule/new", "NEW", Vector2.new(68, 32))
	newText:addByPrefix("newAnim", "NEW notif", 24, true)
	newText:play("newAnim", true)
	newText.scaleX, newText.scaleY = 0.9, 0.9
	newText:updateHitbox()
	newText.visible = false
	self.newText = add(newText, 454, 9)

	self:setVisibleGrp(false)
	return self
end

-- CapsuleNumber: one digit, big (difficulty rating) or small (BPM)
function SongMenuItem:newNumber(frame: Frame, big: boolean)
	local path = if big then "freeplay/freeplayCapsule/bignumbers" else "freeplay/freeplayCapsule/smallnumbers"
	local s = Sprite.atlas(frame, path, "0", if big then Vector2.new(30, 40) else Vector2.new(11, 14))
	for i = 0, 9 do
		s:addByPrefix(NUM_TO_STRING[i + 1], NUM_TO_STRING[i + 1], 24, false)
	end
	s.digit = 0
	s:play("ZERO", true)
	s:setGraphicSize(s.width * 0.9)
	s:updateHitbox()
	return s
end

function SongMenuItem:setDigit(s: any, val: number)
	s.digit = val
	s:play(NUM_TO_STRING[val + 1], true)
	-- centerOffsets(false), then the nudges for 1 and 3
	s.offsetX = (s.frameWidth - s.width) * 0.5
	s.offsetY = (s.frameHeight - s.height) * 0.5
	if val == 1 then
		s.offsetX -= 4
	elseif val == 3 then
		s.offsetX -= 1
	end
end

------------------------------------------------------------------------
-- CapsuleText
------------------------------------------------------------------------

function SongMenuItem:setText(value: string)
	local t = self.songText
	t.text = value
	t.label.Text = value
	t.width = Parts.measureText(value, t.label.TextSize, Parts.PIXEL_FONT) + 4
	self:checkClipWidth()
end

-- the multiplayer lobby: a long name is drawn smaller until it fits, rather than scrolling
function SongMenuItem:fitText()
	local t = self.songText
	local full = math.floor(40 * REAL_SCALED)
	local size = full
	local w = Parts.measureText(t.text, size, Parts.PIXEL_FONT) + 4
	while w > t.clipWidth and size > 16 do
		size -= 1
		w = Parts.measureText(t.text, size, Parts.PIXEL_FONT) + 4
	end
	if t.label.TextSize ~= size then
		t.label.TextSize = size
	end
	t.width = w
	self:resetText()
	self:checkClipWidth()
end

function SongMenuItem:checkClipWidth()
	local t = self.songText
	t.tooLong = t.width > t.clipWidth
end

function SongMenuItem:setClipWidth(value: number)
	self:resetText()
	self.songText.clipWidth = value
	self:checkClipWidth()
end

function SongMenuItem:_cancelMove()
	local t = self.songText
	if t.moveHandle then
		t.moveHandle:cancel()
		t.moveHandle = nil
	end
end

function SongMenuItem:resetText()
	local t = self.songText
	t.scale = 1
	self:_cancelMove()
	t.offsetX = 0
end

function SongMenuItem:initMove()
	local t = self.songText
	self:_cancelMove()
	t.moveHandle = self.fp.clock:wait(0.6, function()
		self:moveText(true)
	end)
end

function SongMenuItem:moveText(right: boolean)
	local t = self.songText
	local clock = self.fp.clock
	local target = if right then t.width - t.clipWidth else 0
	t.moveHandle = clock:tween(2, t.offsetX, target, Clock.Ease.sineInOut, function(v)
		t.offsetX = v
	end, function()
		t.moveHandle = clock:wait(0.3, function()
			self:moveText(not right)
		end)
	end)
end

function SongMenuItem:flickerText()
	self:resetText()
	local t = self.songText
	local flickerState = false
	self.fp.clock:timer(1 / 24, 19, function()
		if flickerState then
			t.color = WHITE
			t.flickerGlow = WHITE
		else
			t.color = Color3.fromRGB(0xDD, 0xDD, 0xDD)
			t.flickerGlow = Color3.fromRGB(0xDD, 0xDD, 0xDD)
		end
		flickerState = not flickerState
	end)
end

-- textAppear: the name squashes in over three frames (Roblox can't stretch text one way,
-- so it pops in size instead)
function SongMenuItem:textAppear()
	local t = self.songText
	t.scale = 0.9
	self.fp.clock:wait(1 / 24, function()
		t.scale = 1.1
		self.fp.clock:wait(2 / 24, function()
			t.scale = 1
		end)
	end)
end

------------------------------------------------------------------------
-- capsule
------------------------------------------------------------------------

function SongMenuItem:setVisibleGrp(value: boolean)
	self.songText.visible = value
	self.pixelIcon.visible = value and self.iconValid == true
	self.hiddenGrp = not value
	self:textAppear()
	self:updateSelected()
end

-- FlxSpriteGroup.set_alpha: multiplies every piece's alpha
function SongMenuItem:setAlpha(value: number)
	value = math.clamp(value, 0, 1)
	if self.alpha == value then
		return
	end
	local factor = if self.alpha > 0 then value / self.alpha else 0
	for _, p in self.parts do
		if self.alpha > 0 then
			p.alpha *= factor
		else
			p.alpha = value
		end
	end
	if self.alpha > 0 then
		self.songText.alpha *= factor
	else
		self.songText.alpha = value
	end
	self.alpha = value
end

function SongMenuItem:setPixelIcon(char: string)
	if self.iconChar == char then
		return
	end
	local parts = string.split(char, "-")
	local name, lastValid = "", ""
	for i, p in parts do
		name ..= p
		if hasIcon(name .. "pixel") then
			lastValid = name
		end
		if i < #parts then
			name ..= "-"
		end
	end
	if lastValid == "" or not hasIcon(lastValid .. "pixel") then
		self.iconValid = false
		self.pixelIcon.visible = false
		return
	end
	self.iconChar = char
	self.iconValid = true
	local old = self.pixelIcon
	-- an icon with an .xml is animated (idle, confirm); one without is a single picture
	-- (PixelatedIcon.setCharacter: isAnimated), like most of Sonic.exe Rerun's
	local path = "freeplay/icons/" .. lastValid .. "pixel"
	local animated = Assets.hasData("Atlases", path) or not Assets.hasData("Images", path)
	local icon = if animated
		then Sprite.atlas(self.gui, path, "", Vector2.new(32, 32))
		else Sprite.image(self.gui, path, Color3.new(0, 0, 0), Vector2.new(32, 32))
	icon.pixelated = true
	icon.scaleX, icon.scaleY = 2, 2
	icon.originX = if char == "parents-christmas" then 140 elseif char == "sserafim-kazuha" then 195 else 100
	if animated then
		icon:addByPrefix("idle", "idle0", 10, true)
		icon:addByPrefix("confirm", "confirm0", 10, false)
		icon:addByPrefix("confirm-hold", "confirm-hold0", 10, true)
		icon.onFinish = function(name: string)
			if name == "confirm" then
				icon:play("confirm-hold")
			end
		end
		icon:play("idle")
	end
	icon.rx, icon.ry = self.iconBaseX, self.iconBaseY
	icon.zIndex = old.zIndex
	icon.alpha = old.alpha
	icon.visible = not self.hiddenGrp
	local i = table.find(self.parts, old)
	if i then
		self.parts[i] = icon
	end
	old:destroy()
	self.pixelIcon = icon
end

-- the character's health icon (its normal face) in the pixel icon's place, for a character that has
-- no Freeplay pixel icon of its own (the multiplayer lobby's character rows)
-- allowFace: when the character has no icon of its own, show the plain face icon (what the
-- song's health bar shows for it) instead of none
function SongMenuItem:setHealthIcon(char: string, allowFace: boolean?)
	if self.iconChar == char then
		return
	end
	local chars = Assets.getData("Characters") or {}
	local info = chars[char]
	local id = if info and info.id then info.id else char
	local path: string? = nil
	while id and id ~= "" do
		if Assets.hasData("Atlases", "icons/icon-" .. id) then
			path = "icons/icon-" .. id
			break
		end
		id = string.match(id, "^(.*)%-[^%-]*$")
	end
	if (not path or path == "icons/icon-face") and allowFace and Assets.hasData("Atlases", "icons/icon-face") then
		path = "icons/icon-face"
	elseif not path or path == "icons/icon-face" then
		self.iconValid = false
		self.pixelIcon.visible = false
		return
	end
	self.iconChar = char
	self.iconValid = true
	local old = self.pixelIcon
	local icon = Sprite.atlas(self.gui, path, "", Vector2.new(64, 64))
	icon:addByIndices("idle", "", { 0 }, "", 24, false)
	icon:play("idle", true)
	icon.pixelated = info ~= nil and info.isPixel == true
	-- a health icon is 150 px; about the size of a pixel icon drawn at 2x
	icon.scaleX, icon.scaleY = 0.5, 0.5
	icon.originX = 75
	icon.flipX = info ~= nil and info.flipX == true
	icon.rx, icon.ry = self.iconBaseX - 10, self.iconBaseY - 6
	icon.zIndex = old.zIndex
	icon.alpha = old.alpha
	icon.visible = not self.hiddenGrp
	local i = table.find(self.parts, old)
	if i then
		self.parts[i] = icon
	end
	old:destroy()
	self.pixelIcon = icon
end

function SongMenuItem:checkWeek()
	local week = self.weekText
	local data = self.freeplayData
	if not data or not data.levelId then
		week.Visible = false
		self.weekVisible = false
		return
	end
	self.weekVisible = true
	local levelId: string = data.levelId
	local level = Assets.getLevel(levelId)
	local clean = ""
	if level and level.capsuleTitle then
		clean = level.capsuleTitle
	else
		for i = 1, #levelId do
			local c = string.sub(levelId, i, i)
			if i > 1 then
				local prev = string.sub(levelId, i - 1, i - 1)
				if string.lower(prev) == prev and string.lower(c) ~= c then
					clean ..= " "
				end
				local prevNum, curNum = tonumber(prev) ~= nil, tonumber(c) ~= nil
				if not prevNum and curNum then
					clean ..= " "
				end
				if prevNum and not curNum then
					clean ..= " "
				end
			end
			clean ..= c
		end
	end
	week.Text = clean
	local offsets = level and level.capsuleTitleOffsets or { 0, 0 }
	self.weekOffsetX, self.weekOffsetY = offsets[1] or 0, offsets[2] or 0
end

-- ScoringRank.getFreeplayRankIconAsset
local RANK_ICON = {
	PERFECT_GOLD = "PERFECTSICK",
	PERFECT = "PERFECT",
	EXCELLENT = "EXCELLENT",
	GREAT = "GREAT",
	GOOD = "GOOD",
	SHIT = "LOSS",
}
SongMenuItem.RANK_ICON = RANK_ICON

-- ScoringRank.getRankingFreeplayColor
local RANK_COLOR = {
	SHIT = Color3.fromRGB(0x60, 0x44, 0xFF),
	GOOD = Color3.fromRGB(0xEF, 0x87, 0x64),
	GREAT = Color3.fromRGB(0xEA, 0xF6, 0xFF),
	EXCELLENT = Color3.fromRGB(0xFD, 0xCB, 0x42),
	PERFECT = Color3.fromRGB(0xFF, 0x58, 0xB4),
	PERFECT_GOLD = Color3.fromRGB(0xFF, 0xB6, 0x19),
}
function SongMenuItem.rankColor(rank: string?): Color3
	return RANK_COLOR[rank or ""] or RANK_COLOR.SHIT
end

-- FreeplayRank.set_rank: shown and playing its badge, or hidden for no rank
function SongMenuItem.setRank(r: any, rank: string?)
	r.rank = rank
	local icon = rank and RANK_ICON[rank]
	if not icon then
		r.visible = false
		return
	end
	r.visible = true
	r:play(icon, true)
	r:updateHitbox()
end

-- SongMenuItem.updateScoringRank: the badge, and the sparkle for a Perfect (gold)
function SongMenuItem:updateScoringRank(rank: string?)
	if self.sparkleTimer then
		self.sparkleTimer:cancel()
		self.sparkleTimer = nil
	end
	self.sparkle.visible = false
	SongMenuItem.setRank(self.ranking, rank)
	SongMenuItem.setRank(self.blurredRanking, rank)
	if rank == "PERFECT_GOLD" then
		self.sparkleTimer = self.fp.clock:wait(1, function()
			self:sparkleEffect()
		end)
		self.sparkle.visible = true
	end
end

function SongMenuItem:sparkleEffect()
	local s, r = self.sparkle, self.ranking
	s.rx = r.rx + (math.random() * 23 - 20)
	s.ry = r.ry + (math.random() * 33 - 29)
	s:play("sparkle", true)
	self.sparkleTimer = self.fp.clock:wait(1.2 + math.random() * 3.3, function()
		self:sparkleEffect()
	end)
end

function SongMenuItem:checkClip()
	local clipSize = 290
	local clipType = 0
	if self.ranking.visible or self.fakeRanking.visible then
		self.favIcon.rx = 370
		clipType += 1
	else
		self.favIcon.rx = 405
	end
	if self.favIcon.visible then
		clipType += 1
	end
	if clipType == 2 then
		clipSize = 210
	elseif clipType == 1 then
		clipSize = 245
	end
	self:setClipWidth(clipSize)
end

function SongMenuItem:updateBPM(newBPM: number)
	local shiftX = 191
	local tempShift = 0
	if math.floor(newBPM / 100) == 1 then
		shiftX = 186
	end
	for i, num in self.bpmNumbers do
		num.rx = shiftX + (i - 1) * 11
		if i == 1 then
			self:setDigit(num, if newBPM < 100 then 0 else math.floor(newBPM / 100) % 10)
		elseif i == 2 then
			if newBPM < 10 then
				self:setDigit(num, 0)
			else
				self:setDigit(num, math.floor(newBPM / 10) % 10)
				if math.floor(newBPM / 10) % 10 == 1 then
					tempShift = -4
				end
			end
		else
			self:setDigit(num, newBPM % 10)
			if math.floor(newBPM) % 10 == 1 then
				tempShift -= 4
			end
		end
		num.rx += tempShift
	end
end

function SongMenuItem:updateDifficultyRating(newRating: number)
	local d = self.difficultyNumbers
	self:setDigit(d[1], if newRating < 10 then 0 else math.floor(newRating / 10) % 10)
	self:setDigit(d[2], newRating % 10)
end

function SongMenuItem:refreshDisplay(updateRank: boolean?)
	local data = self.freeplayData
	if data == nil then
		self:setText("Random")
		self.pixelIcon.visible = false
		self.iconValid = false
		self.ranking.visible = false
		self.blurredRanking.visible = false
		self.favIcon.visible = false
		self.newText.visible = false
	else
		self:setText(data:fullSongName())
		local char = data:songCharacter()
		if char ~= "" then
			self:setPixelIcon(char)
		end
		if self.iconChar ~= char then
			self.pixelIcon.visible = false
		end
		self:updateBPM(math.floor(data:songStartingBpm()))
		self:updateDifficultyRating(data:difficultyRating())
		if updateRank ~= false then
			self:updateScoringRank(data:scoringRank())
		end
		self.favIcon.visible = data:isFav()
		self.newText.visible = data:isNew()
		self:checkClip()
	end
	self:updateSelected()
end

function SongMenuItem:initPosition(x: number, y: number)
	self.x, self.y = x, y
end

function SongMenuItem:initData(data: any, index: number?)
	self.freeplayData = data
	if index then
		self.index = index
	end
	-- the heart starts on its last frame (already filled in)
	local fav = self.favIcon
	local anim = fav.curAnim
	if anim and #anim.frames > 0 then
		fav.animIndex = #anim.frames
		fav:_setFrame(anim.frames[#anim.frames])
		fav.finished = true
	end
	self:refreshDisplay()
	self:checkWeek()
end

function SongMenuItem:initRandom()
	self:initPosition(GAME_W, 0)
	self:initData(nil, 1)
	self.y = self:intendedY(0) + 10
	self.targetX = self.x
	self:setAlpha(0)
	self.songText.visible = false
	self.favIcon.visible = false
end

function SongMenuItem:initJumpIn(maxTimer: number, force: boolean?)
	local clock = self.fp.clock
	self.frameInTypeBeat = 0
	clock:wait((1 / 24) * maxTimer, function()
		self.doJumpIn = true
		self.doLerp = true
	end)
	if force then
		self.visible = true
		self.capsule.alpha = 1
		self:setVisibleGrp(true)
	else
		clock:wait((#X_FRAMES / 24) * 2.5, function()
			self.visible = true
			self.capsule.alpha = 1
			self:setVisibleGrp(true)
		end)
	end
end

function SongMenuItem:forcePosition()
	self.visible = true
	self.capsule.alpha = 1
	self:updateSelected()
	self.doLerp = true
	self.doJumpIn = false
	self.doJumpOut = false
	self.frameInTypeBeat = #X_FRAMES
	self.frameOutTypeBeat = 0
	local f = X_FRAMES[#X_FRAMES]
	self.capsule.scaleX = f * REAL_SCALED
	self.capsule.scaleY = (1 / f) * REAL_SCALED
	self.x, self.y = self.targetX, self.targetY
	self:setVisibleGrp(true)
end

function SongMenuItem:intendedX(index: number): number
	return 270 + 60 * math.sin(index)
end

function SongMenuItem:intendedY(index: number): number
	return index * (self.capsuleHeight * REAL_SCALED + 10) + 120
end

function SongMenuItem:setSelected(value: boolean)
	local was = self.selected
	self.selected = value
	if was ~= value then
		self:updateSelected()
	end
end

function SongMenuItem:setForceHighlight(value: boolean)
	self.forceHighlight = value
	self:updateSelected()
end

function SongMenuItem:updateSelected()
	local isSelected = self.selected or self.forceHighlight
	local t = self.songText
	t.alpha = if isSelected then 1 else 0.6
	t.selAlpha = t.alpha
	t.blurredVisible = isSelected
	self.capsule.offsetX = if isSelected then 0 else -5
	self.capsule:play(if isSelected then "selected" else "unselected")
	self.favIcon.alpha = if isSelected then 1 else 0.6
	self.ranking.alpha = if isSelected then 1 else 0.7
	self.ranking.color = if isSelected then WHITE else Color3.fromRGB(0xAA, 0xAA, 0xAA)
	if t.tooLong then
		self:resetText()
	end
	if self.selected and t.tooLong then
		self:initMove()
	end
end

function SongMenuItem:confirm()
	self:textAppear()
	self:flickerText()
	if self.pixelIcon.visible and self.pixelIcon.hasAnimation and self.pixelIcon:hasAnimation("confirm") then
		self.pixelIcon:play("confirm")
	end
end

-- off the screen and staying there: Freeplay has a capsule for every song (over 80), and updating
-- and drawing them all each frame made the menu lag, so one this far out only moves along
local OFF_TOP, OFF_BOTTOM = -350, 1070
function SongMenuItem:isFar(): boolean
	if self.doJumpIn or self.doJumpOut or (self.burst and self.burst.visible) then
		return false
	end
	local y, ty = self.y, self.targetY or self.y
	return (y < OFF_TOP and ty < OFF_TOP) or (y > OFF_BOTTOM and ty > OFF_BOTTOM)
end

function SongMenuItem:update(dt: number)
	if self:isFar() then
		if self.doLerp then
			self.x = smoothLerpPrecision(self.x, self.targetX, dt, 0.256)
			self.y = smoothLerpPrecision(self.y, self.targetY, dt, 0.192)
		end
		return
	end
	local capsule = self.capsule
	if self.doJumpIn then
		self.frameInTicker += dt
		if self.frameInTicker >= 1 / 24 and self.frameInTypeBeat < #X_FRAMES then
			self.frameInTicker = 0
			local f = X_FRAMES[self.frameInTypeBeat + 1]
			capsule.scaleX = f * REAL_SCALED
			capsule.scaleY = (1 / f) * REAL_SCALED
			self.targetX = GAME_W * X_POS_LERP[math.min(self.frameInTypeBeat, #X_POS_LERP - 1) + 1]
			self.frameInTypeBeat += 1
			if self.targetX <= 320 then
				self.targetX = self:intendedX(self.index - self.curSelected)
			end
		elseif self.frameInTypeBeat == #X_FRAMES then
			self.doJumpIn = false
		end
	end
	if self.doJumpOut then
		self.frameOutTicker += dt
		if self.frameOutTicker >= 1 / 24 and self.frameOutTypeBeat < #X_FRAMES then
			self.frameOutTicker = 0
			local f = X_FRAMES[self.frameOutTypeBeat + 1]
			capsule.scaleX = f * REAL_SCALED
			capsule.scaleY = (1 / f) * REAL_SCALED
			self.x = GAME_W * X_POS_OUT_LERP[math.min(self.frameOutTypeBeat, #X_POS_OUT_LERP - 1) + 1]
			self.frameOutTypeBeat += 1
		elseif self.frameOutTypeBeat == #X_FRAMES then
			self.doJumpOut = false
		end
	end
	if self.doLerp then
		self.x = smoothLerpPrecision(self.x, self.targetX, dt, 0.256)
		self.y = smoothLerpPrecision(self.y, self.targetY, dt, 0.192)
	end
	capsule:update(dt)
	self.favIcon:update(dt)
	self.newText:update(dt)
	for _, r in { self.ranking, self.blurredRanking, self.fakeRanking, self.fakeBlurredRanking, self.sparkle } do
		r:update(dt)
	end
	self:updateBurst(dt)
	if self.pixelIcon.update then
		self.pixelIcon:update(dt)
	end
end

function SongMenuItem:render(cam)
	local frame = self.gui
	local show = self.visible and not self:isFar()
	if frame.Visible ~= show then
		frame.Visible = show
	end
	if not show then
		return
	end
	if self.y > -300 and self.y < GAME_H + 300 then
		self.songText.label.Shown = true
	end
	local x, y = self.x, self.y
	local angle = self.angle or 0
	local b = self.burst
	if b then
		b.gui.Visible = b.visible
		if b.visible then
			b:centerOrigin()
			b.x, b.y = x + self.capsule.rx, y + self.capsule.ry
			b.angle = angle
			b:render(cam)
		end
	end
	for _, p in self.parts do
		p.x, p.y = x + p.rx, y + p.ry
		-- FlxSpriteGroup.angle turns every piece around its own middle
		p.angle = angle
		if p.blurred then
			-- the blurred glow copy of the badge, drawn faint
			local a = p.alpha
			p.alpha = a * 0.35
			p:render(cam)
			p.alpha = a
		else
			p:render(cam)
		end
	end

	local week = self.weekText
	week.Visible = self.weekVisible == true
	if week.Visible then
		-- drawn at 0.9 scale around its middle
		local tx, ty = x + 291 - self.weekOffsetX, y + 88 - self.weekOffsetY
		local z = if cam and cam.zoom then cam.zoom else 1
		local wx, wy = tx + 2, ty + 1
		if z ~= 1 then
			wx = GAME_W / 2 + (wx - GAME_W / 2) * z
			wy = GAME_H / 2 + (wy - GAME_H / 2) * z
		end
		week.Position = UDim2.fromScale(wx / GAME_W, wy / GAME_H)
		week.TextSize = math.floor(20 * z + 0.5)
		week.Rotation = angle
		week.TextTransparency = 1 - math.clamp(self.bpmText.alpha, 0, 1)
	end

	local t = self.songText
	local clip = t.clip
	clip.Visible = t.visible and t.alpha > 0
	if clip.Visible then
		local w = math.min(t.width, t.clipWidth)
		if not t.tooLong then
			w = t.width
		end
		clip.AnchorPoint = Vector2.new(0.5, 0.5)
		clip.Position = UDim2.fromScale((x + t.rx + w / 2) / GAME_W, (y + t.ry + t.height / 2) / GAME_H)
		clip.Size = UDim2.fromScale(w / GAME_W, t.height / GAME_H)
		clip.Rotation = angle
		local z = if cam and cam.zoom then cam.zoom else 1
		if z ~= 1 then
			local cx, cy = x + t.rx + w / 2, y + t.ry + t.height / 2
			cx = GAME_W / 2 + (cx - GAME_W / 2) * z
			cy = GAME_H / 2 + (cy - GAME_H / 2) * z
			clip.Position = UDim2.fromScale(cx / GAME_W, cy / GAME_H)
		end
		t.uiScale.Scale = t.scale * (if cam and cam.zoom then cam.zoom else 1)
		local label = t.label
		label.Position = UDim2.fromScale(-t.offsetX / w + 2 / w, 0)
		label.Size = UDim2.fromScale(t.width / w, 1)
		-- the selected-or-not 60% is mixed into the colours; any fade on top of it is a transparency
		local sel = t.selAlpha or 1
		label.TextColor3 = CAPSULE_INSIDE:Lerp(t.color, sel)
		label.TextTransparency = 1 - math.clamp(t.alpha / sel, 0, 1)
		label.OutlineColor = CAPSULE_INSIDE:Lerp(t.flickerGlow or t.glowColor, sel)
		label.Outline = if t.blurredVisible then 2.5 else 1.5
	end
end

-- fadeAnim: after the rank slam, a copy of the capsule in the rank's colour grows out of it and
-- fades (the original draws an ADD-blended trail of it; this is the same burst, drawn once)
function SongMenuItem:fadeAnim(newRank: string?)
	local burst = self.burst
	if not burst then
		local style = self.fp.styleData or {}
		burst = Sprite.atlas(
			self.gui,
			style.capsuleAsset or "freeplay/freeplayCapsule/capsule/freeplayCapsule",
			"",
			Vector2.new(612, 132)
		)
		burst:addByPrefix("selected", "mp3 capsule w backing0", 24, true)
		burst:play("selected")
		burst.zIndex = 0
		self.burst = burst
	end
	self.trailColor = SongMenuItem.rankColor(newRank or self.ranking.rank)
	burst.color = self.trailColor
	burst.visible = true
	burst.t = 0
end

function SongMenuItem:getTrailColor(): Color3
	return self.trailColor or RANK_COLOR.SHIT
end

function SongMenuItem:updateBurst(dt: number)
	local b = self.burst
	if not (b and b.visible) then
		return
	end
	b.t += dt
	local grow = math.min(b.t / 0.5, 1)
	local scale = REAL_SCALED * (1 + 1.5 * grow)
	b.scaleX, b.scaleY = scale, scale
	local fade = math.min(b.t / 0.6, 1)
	b.alpha = 0.6 * (1 - (1 - (1 - fade) * (1 - fade)))
	if b.t >= 0.6 then
		b.visible = false
	end
end

function SongMenuItem:destroy()
	if self.sparkleTimer then
		self.sparkleTimer:cancel()
	end
	self:_cancelMove()
	self.gui:Destroy()
end

return SongMenuItem
