--!strict
-- Parts: the pieces Freeplay is built from, each a port of one Funkin class.
--   ScrollingText   funkin.ui.freeplay.BGScrollingText
--   BoyCard   scripts/players/backcards/backcard-boy.hxc (on top of BackingCard)
--   DJ              BoyFreeplayDJ (AnimateAtlasFreeplayDJ, scripts/players/djs/boy.hxc)
--   DifficultyDot   funkin.ui.freeplay.DifficultyDot
--   LetterSort      funkin.ui.freeplay.LetterSort (+ FreeplayLetter)
--   FreeplayScore   funkin.ui.freeplay.FreeplayScore (+ ScoreNum)
--   AlbumRoll       funkin.ui.freeplay.AlbumRoll (+ DifficultyStars)
--
-- Every part takes the Freeplay screen (`fp`) for its clock and draw order:
-- fp:nextZ() hands out the next ZIndex, so things draw in the order they're made,
-- like flixel's add() order.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local AnimateSprite = require(Engine.AnimateSprite)
local Assets = require(Engine.Assets)
local Audio = require(Engine.Audio)
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Sprite = require(Engine.Sprite)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local Ease = Clock.Ease

local Parts = {}

local function rgb(hex: number): Color3
	return Color3.fromRGB(bit32.rshift(hex, 16) % 256, bit32.rshift(hex, 8) % 256, hex % 256)
end
Parts.rgb = rgb

-- FlxColor.getDarkened(factor): lower the brightness by `factor`
local function darkened(c: Color3, factor: number): Color3
	local k = 1 - math.clamp(factor, 0, 1)
	return Color3.new(c.R * k, c.G * k, c.B * k)
end

-- Funkin's fonts (drawn from pictures by BitmapText): 5by7 is freeplay's pixel font
Parts.PIXEL_FONT = "5by7"
Parts.PIXEL_FONT_BOLD = "5by7_b"
Parts.VCR_FONT = "vcr"
Parts.WEEK_FONT = "youregone"

-- Width of a line of text in game pixels
function Parts.measureText(text: string, size: number, font: string): number
	return BitmapText.measure(font, text, size).X
end

-- A FlxText in one of Funkin's fonts. It works like a TextLabel (see BitmapText).
function Parts.makeLabel(parent: Instance, font: string, size: number, color: Color3, zIndex: number): any
	local t = BitmapText.label(font)
	t.TextSize = size
	t.TextColor3 = color
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.ZIndex = zIndex
	t.Parent = parent
	return t
end

local function place(gui: GuiObject, x: number, y: number, w: number, h: number)
	gui.Position = UDim2.fromScale(x / GAME_W, y / GAME_H)
	gui.Size = UDim2.fromScale(w / GAME_W, h / GAME_H)
end
Parts.place = place

-- A solid box (makeSolidColor)
function Parts.box(parent: Instance, name: string, w: number, h: number, color: Color3)
	local f = Instance.new("Frame")
	f.Name = name
	f.BorderSizePixel = 0
	f.BackgroundColor3 = color
	f.Parent = parent
	local self = {
		gui = f,
		x = 0,
		y = 0,
		width = w,
		height = h,
		alpha = 1,
		visible = true,
		zIndex = 1,
		color = color,
	}
	function self.render(s, _cam)
		f.Visible = s.visible and s.alpha > 0
		f.ZIndex = s.zIndex
		f.BackgroundTransparency = 1 - s.alpha
		f.BackgroundColor3 = s.color
		place(f, s.x, s.y, s.width, s.height)
	end
	function self.destroy(_s)
		f:Destroy()
	end
	return self
end

------------------------------------------------------------------------
-- ScrollingText (BGScrollingText): a line of text repeated across the screen,
-- sliding left (speed > 0) or right (speed < 0).
------------------------------------------------------------------------

local ScrollingText = {}
ScrollingText.__index = ScrollingText
Parts.ScrollingText = ScrollingText

function ScrollingText.new(fp, x: number, y: number, text: string, widthMeh: number, bold: boolean, size: number)
	local self = setmetatable({}, ScrollingText)
	self.x, self.y = x, y
	self.widthMeh = widthMeh
	self.placementOffset = 20
	self.speed = 1
	self.visible = true
	self.alpha = 1
	self.color = Color3.new(1, 1, 1)
	self.size = size
	self.bold = bold
	local holder = Instance.new("Frame")
	holder.Name = "ScrollingText"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(1, 1)
	holder.ZIndex = fp:nextZ()
	holder.Parent = fp.root
	self.gui = holder
	self.inner = holder
	self.labels = {} :: { any }
	self:updateText(text)
	return self
end

-- cuts the row off at x = right (game pixels), so it stops at a panel's edge. The row's frame
-- becomes a clipping strip as tall as the text, holding a full-screen frame the labels sit in.
function ScrollingText:clipRight(right: number)
	local holder = self.gui
	local top, h = self.y - 4, self.frameHeight + 12
	holder.Position = UDim2.fromScale(0, top / GAME_H)
	holder.Size = UDim2.fromScale(right / GAME_W, h / GAME_H)
	holder.ClipsDescendants = true
	local inner = self.inner
	if inner == holder then
		inner = Instance.new("Frame")
		inner.Name = "Row"
		inner.BackgroundTransparency = 1
		inner.BorderSizePixel = 0
		inner.Parent = holder
		for _, l in self.labels do
			l.Parent = inner
		end
		self.inner = inner
	end
	inner.Position = UDim2.fromScale(0, -top / h)
	inner.Size = UDim2.fromScale(GAME_W / right, GAME_H / h)
end

function ScrollingText:updateText(newText: string)
	self.text = newText
	-- FlxText adds a 2 px gutter on each side
	local font = if self.bold then Parts.PIXEL_FONT_BOLD else Parts.PIXEL_FONT
	self.frameWidth = Parts.measureText(newText, self.size, font) + 4
	self.frameHeight = self.size * 1.2 + 4
	self.width = self.frameWidth
	local needed = math.ceil(self.widthMeh / self.frameWidth) + 1
	-- a short line ("BOY" in place of the original "BOYFRIEND") needs more copies to reach across
	needed = math.max(needed, math.ceil((GAME_W + self.frameWidth) / (self.frameWidth + 20)) + 1)
	self.positions = {}
	for i = 0, needed - 1 do
		table.insert(self.positions, i * self.frameWidth + i * 20)
	end
	for _, l in self.labels do
		l:Destroy()
	end
	self.labels = {}
	for i = 1, needed do
		local l = Parts.makeLabel(self.inner, font, self.size, self.color, i)
		l.Text = newText
		l.TextXAlignment = Enum.TextXAlignment.Left
		table.insert(self.labels, l)
	end
end

function ScrollingText:update(dt: number)
	local fw = self.frameWidth
	local resort = false
	for i, px in self.positions do
		px -= self.speed * (dt / (1 / 60))
		self.positions[i] = px
		if self.speed > 0 then
			if px < -fw then
				self.positions[i] = self.positions[#self.positions] + fw + self.placementOffset
				resort = true
			end
		else
			-- wraps once it has passed the whole row of copies (fw * 2 for the original's long
			-- lines, which only ever had 3 copies), so a short line still reaches across
			if px > math.max(fw * 2, #self.positions * (fw + 20) - fw) then
				self.positions[i] = self.positions[1] - fw - self.placementOffset
				resort = true
			end
		end
		if resort then
			table.sort(self.positions)
			resort = false
		end
	end
end

function ScrollingText:render(_cam)
	self.gui.Visible = self.visible and self.alpha > 0
	if not self.gui.Visible then
		return
	end
	for i, l in self.labels do
		local px = self.positions[i] or 0
		place(l, self.x + px + 2, self.y + 2, self.frameWidth, self.frameHeight)
		l.TextColor3 = self.color
		l.TextTransparency = 1 - self.alpha
	end
end

function ScrollingText:destroy()
	self.gui:Destroy()
end

------------------------------------------------------------------------
-- BoyCard (BackingCard + backcard-boy.hxc): the yellow card on the left
-- with the scrolling "BOY" texts.
------------------------------------------------------------------------

local BoyCard = {}
BoyCard.__index = BoyCard
Parts.BoyCard = BoyCard

function BoyCard.new(fp, player: any)
	local self = setmetatable({}, BoyCard)
	self.fp = fp
	self.player = player
	local dj = player and player.freeplayDJ or {}
	self.text1 = dj.text1 or "BOY"
	self.text2 = dj.text2 or "HOT BLOODED IN MORE WAYS THAN ONE"
	self.text3 = dj.text3 or "PROTECT YO NUTS"
	self.prevLevelId = ""
	return self
end

-- onCreate: adds everything in the card's draw order
function BoyCard:create()
	local fp = self.fp
	local root = fp.root
	local clock = fp.clock
	local function img(path: string, x: number, y: number, fallback: Color3, size: Vector2)
		local s = Sprite.image(root, path, fallback, size)
		s.x, s.y = x, y
		s.zIndex = fp:nextZ()
		return s
	end

	local pinkBack = img("freeplay/pinkBack", 0, 0, Color3.new(1, 1, 1), Vector2.new(524, 720))
	pinkBack.color = rgb(0xFFD4E9) -- sets it to pink!
	pinkBack.x -= pinkBack.width
	self.pinkBack = pinkBack
	clock:tweenProps(pinkBack, { x = 0 }, 0.6, Ease.quartOut)

	-- orangeBackMeh is masked by pinkBack's shape; build_assets.py bakes that mask into a picture
	local orange = img("freeplay/orangeBackMeh", 84, 440, rgb(0xFEDA00), Vector2.new(pinkBack.width, 75))
	if not Assets.getImage("freeplay/orangeBackMeh") then
		orange.width, orange.height = pinkBack.width, 75
	end
	orange.visible = false
	self.orangeBackMeh = orange
	local alsoOrange = Parts.box(root, "alsoOrangeLOL", 100, 75, rgb(0xFFD400))
	alsoOrange.y = 440
	alsoOrange.zIndex = fp:nextZ()
	alsoOrange.visible = false
	self.alsoOrangeLOL = alsoOrange

	self.confirmGlow2 = img("freeplay/confirmGlow2", -30, 240, Color3.new(1, 1, 1), Vector2.new(449, 400))
	self.confirmGlow = img("freeplay/confirmGlow", -30, 240, Color3.new(1, 1, 1), Vector2.new(504, 400))
	self.confirmTextGlow = img("freeplay/glowingText", -8, 115, Color3.new(1, 1, 1), Vector2.new(448, 400))
	self.confirmTextGlow.visible = false
	self.confirmGlow.visible = false
	self.confirmGlow2.visible = false
	-- the glows are drawn with ADD blending in the original; Roblox draws them normally

	local yeah = AnimateSprite.new(root, "freeplay/backing-text-yeah", "", Vector2.new(1, 1))
	yeah.x, yeah.y = -320, 120
	yeah.zIndex = fp:nextZ()
	yeah:addByTimeline("play", 24, false)
	-- the timeline sits on its last frame (empty) until confirm plays it
	self.backingTextYeah = yeah

	local function scroller(y: number, text: string, widthMeh: number, bold: boolean, size: number)
		local t = ScrollingText.new(fp, 0, y, text, widthMeh, bold, size)
		t.visible = false
		return t
	end
	self.moreWays = scroller(160, self.text2, GAME_W, true, 43)
	self.moreWays.color = rgb(0xFFF383)
	self.moreWays.speed = 6.8
	self.funnyScroll = scroller(220, self.text1, GAME_W / 2, false, 60)
	self.funnyScroll.color = rgb(0xFF9963)
	self.funnyScroll.speed = -3.8
	self.txtNuts = scroller(285, self.text3, GAME_W / 2, true, 43)
	self.txtNuts.speed = 3.5
	self.funnyScroll2 = scroller(335, self.text1, GAME_W / 2, false, 60)
	self.funnyScroll2.color = rgb(0xFF9963)
	self.funnyScroll2.speed = -3.8
	self.moreWays2 = scroller(397, self.text2, GAME_W, true, 43)
	self.moreWays2.color = rgb(0xFFF383)
	self.moreWays2.speed = 6.8
	self.funnyScroll3 = scroller(orange.y + 10, self.text1, GAME_W / 2, false, 60)
	self.funnyScroll3.color = rgb(0xFEA400)
	self.funnyScroll3.speed = -3.8
	self.scrollers = {
		self.moreWays,
		self.funnyScroll,
		self.txtNuts,
		self.funnyScroll2,
		self.moreWays2,
		self.funnyScroll3,
	}

	-- glowDark is drawn with MULTIPLY blending, which Roblox can't do, so it's left out;
	-- glow (ADD) is drawn normally. Nothing in freeplay calls beatHit, so both stay still.
	self.glow = img("freeplay/beatglow", -300, 330, Color3.new(1, 1, 1), Vector2.new(1, 1))
	self.glow.visible = false
	if not Assets.getImage("freeplay/beatglow") then
		self.glow.alpha = 0
	end

	self.cardGlow = img("freeplay/cardGlow", -30, -30, Color3.new(1, 1, 1), Vector2.new(538, 780))
	self.cardGlow.visible = false
end

function BoyCard:setScrollersVisible(value: boolean)
	for _, s in self.scrollers do
		s.visible = value
	end
	self.glow.visible = value
end

function BoyCard:introDone()
	self.pinkBack.color = rgb(0xFFD863)
	self.orangeBackMeh.visible = true
	self.alsoOrangeLOL.visible = true
	local glow = self.cardGlow
	glow.visible = true
	self.fp.clock:tweenProps(glow, { alpha = 0, scaleX = 1.2, scaleY = 1.2 }, 0.45, Ease.sineOut)
	self:setScrollersVisible(true)
end

function BoyCard:confirm()
	local fp = self.fp
	local clock = fp.clock
	clock:tweenColor(self.pinkBack, 0.33, rgb(0xFFD0D5), rgb(0x171831), Ease.quadOut)
	self.orangeBackMeh.visible = false
	self.alsoOrangeLOL.visible = false
	self.confirmGlow.visible = true
	self.confirmGlow2.visible = true
	self.backingTextYeah:play("play", true)
	self.confirmGlow2.alpha = 0
	self.confirmGlow.alpha = 0
	clock:tweenColor(fp.backingImage, 0.5, rgb(0xA8A8A8), rgb(0x646464))
	clock:tweenProps(self.confirmGlow2, { alpha = 0.5 }, 0.33, Ease.quadOut, function()
		self.confirmGlow2.alpha = 0.6
		self.confirmGlow.alpha = 1
		self.confirmTextGlow.visible = true
		self.confirmTextGlow.alpha = 1
		clock:tweenProps(self.confirmTextGlow, { alpha = 0.4 }, 0.5)
		clock:tweenProps(self.confirmGlow, { alpha = 0 }, 0.5)
		clock:tweenColor(fp.backingImage, 2, rgb(0xCDCDCD), rgb(0x555555), Ease.expoOut)
	end)
	self:setScrollersVisible(false)
end

function BoyCard:disappear()
	local clock = self.fp.clock
	clock:tweenColor(self.pinkBack, 0.25, rgb(0xFFD863), rgb(0xFFD0D5), Ease.quadOut)
	local glow = self.cardGlow
	glow.visible = true
	glow.alpha = 1
	glow.scaleX, glow.scaleY = 1, 1
	clock:tweenProps(glow, { alpha = 0, scaleX = 1.2, scaleY = 1.2 }, 0.25, Ease.sineOut)
	self.orangeBackMeh.visible = false
	self.alsoOrangeLOL.visible = false
	self:setScrollersVisible(false)
end

-- onCapsuleSelected: the texts say SPECIAL on the sserafim songs
function BoyCard:onCapsuleSelected(levelId: string?)
	local cur = levelId or ""
	if cur == "sserafim" and cur ~= self.prevLevelId then
		self.moreWays:updateText("SPECIAL")
		self.funnyScroll:updateText("SPECIAL SPECIAL")
		self.txtNuts:updateText("SPECIAL")
		self.funnyScroll2:updateText("SPECIAL SPECIAL")
		self.moreWays2:updateText("SPECIAL")
		self.funnyScroll3:updateText("SPECIAL SPECIAL")
	elseif self.prevLevelId == "sserafim" and cur ~= self.prevLevelId then
		self.funnyScroll:updateText(self.text1)
		self.funnyScroll2:updateText(self.text1)
		self.moreWays:updateText(self.text2)
		self.moreWays2:updateText(self.text2)
		self.txtNuts:updateText(self.text3)
		self.funnyScroll3:updateText(self.text1)
	end
	self.prevLevelId = cur
end

-- applyExitMovers: where each piece slides to when leaving
function BoyCard:exitMovers(add: (objects: { any }, data: any) -> ())
	add({ self.pinkBack, self.orangeBackMeh, self.alsoOrangeLOL }, { x = -self.pinkBack.width, speed = 0.4 })
	add({ self.moreWays }, { x = GAME_W * 2, speed = 0.4 })
	add({ self.funnyScroll }, { x = -self.funnyScroll.width * 2, speed = 0.4 })
	add({ self.txtNuts }, { x = GAME_W * 2, speed = 0.4 })
	add({ self.funnyScroll2 }, { x = -self.funnyScroll2.width * 2, speed = 0.5 })
	add({ self.moreWays2 }, { x = GAME_W * 2, speed = 0.4 })
	add({ self.funnyScroll3 }, { x = -self.funnyScroll3.width * 2, speed = 0.3 })
end

-- exitMoversCharSel: Boy's card adds none of its own
function BoyCard:charSelMovers(_add: (objects: { any }, data: any) -> ()) end

-- enterCharSel: the scrolling texts stop
function BoyCard:enterCharSel()
	for _, s in self.scrollers do
		s.speed = 0
	end
end

function BoyCard:beatHit(_beat: number, _bpm: number) end

function BoyCard:update(dt: number)
	self.backingTextYeah:update(dt)
	for _, s in self.scrollers do
		s:update(dt)
	end
end

function BoyCard:render(cam)
	self.pinkBack:render(cam)
	self.orangeBackMeh:render(cam)
	self.alsoOrangeLOL:render(cam)
	self.confirmGlow2:render(cam)
	self.confirmGlow:render(cam)
	self.confirmTextGlow:render(cam)
	local yeah = self.backingTextYeah
	yeah.visible = yeah.curAnim ~= nil
	yeah:render(cam)
	for _, s in self.scrollers do
		s:render(cam)
	end
	self.glow:render(cam)
	self.cardGlow:render(cam)
end

------------------------------------------------------------------------
-- Backdrop: FlxBackdrop repeating on X. Copies of one sprite side by side, `spacing` px
-- apart, moving at `velocityX` px/s and wrapping round forever.
------------------------------------------------------------------------

local Backdrop = {}
Backdrop.__index = Backdrop
Parts.Backdrop = Backdrop

function Backdrop.new(make: () -> any, spacing: number)
	local self = setmetatable({}, Backdrop)
	self.make = make
	self.spacing = spacing
	self.copies = {} :: { any }
	self.x, self.y = 0, 0
	self.velocityX = 0
	self.alpha = 1
	self.visible = true
	self.flipX = false
	self.zIndex = 1
	local first = make()
	table.insert(self.copies, first)
	self.frameWidth = math.max(first.frameWidth, 1)
	local step = self.frameWidth + spacing
	for _ = 2, math.ceil(GAME_W / step) + 2 do
		table.insert(self.copies, make())
	end
	return self
end

function Backdrop:update(dt: number)
	self.x += self.velocityX * dt
	for _, c in self.copies do
		c:update(dt)
	end
end

function Backdrop:render(cam)
	local step = self.frameWidth + self.spacing
	local start = self.x % step
	if start > 0 then
		start -= step
	end
	for i, c in self.copies do
		c.x = start + (i - 1) * step
		c.y = self.y
		c.alpha = self.alpha
		c.visible = self.visible
		c.flipX = self.flipX
		c.zIndex = self.zIndex
		c:render(cam)
	end
end

------------------------------------------------------------------------
-- PicoCard (scripts/players/backcards/backcard-pico.hxc): the blue card with the
-- scrolling weapon strips behind Pico.
------------------------------------------------------------------------

local PicoCard = {}
PicoCard.__index = PicoCard
Parts.PicoCard = PicoCard

local PICO_DIR = "freeplay/backingCards/pico/"

function PicoCard.new(fp, player: any)
	local self = setmetatable({}, PicoCard)
	self.fp = fp
	self.player = player
	self.beatFreq = 1
	return self
end

function PicoCard:create()
	local fp = self.fp
	local root = fp.root
	local clock = fp.clock
	local function img(path: string, x: number, y: number, fallback: Color3, size: Vector2)
		local s = Sprite.image(root, path, fallback, size)
		s.x, s.y = x, y
		s.zIndex = fp:nextZ()
		return s
	end

	local pinkBack = img("freeplay/pinkBack", 0, 0, Color3.new(1, 1, 1), Vector2.new(524, 720))
	pinkBack.color = rgb(0xFFD4E9)
	pinkBack.x -= pinkBack.width
	self.pinkBack = pinkBack
	clock:tweenProps(pinkBack, { x = 0 }, 0.6, Ease.quartOut)

	self.confirmGlow2 = img("freeplay/confirmGlow2", -30, 240, Color3.new(1, 1, 1), Vector2.new(449, 400))
	self.confirmGlow = img("freeplay/confirmGlow", -30, 240, Color3.new(1, 1, 1), Vector2.new(504, 400))
	self.confirmTextGlow = img("freeplay/glowingText", -8, 115, Color3.new(1, 1, 1), Vector2.new(448, 400))
	self.confirmGlow.visible = false
	self.confirmGlow2.visible = false
	self.confirmTextGlow.visible = false

	local function backdrop(path: string, spacing: number, x: number, y: number, z: number)
		local b = Backdrop.new(function()
			local s = Sprite.image(root, path, rgb(0x5A6BD8), Vector2.new(800, 40))
			s.zIndex = z
			return s
		end, spacing)
		b.x, b.y = x, y
		b.zIndex = z
		return b
	end

	local scrollBack = backdrop(PICO_DIR .. "lowerLoop", 20, 0, 200, fp:nextZ())
	scrollBack.flipX = true
	scrollBack.alpha = 0.39
	scrollBack.velocityX = 110
	self.scrollBack = scrollBack

	local scrollLower = backdrop(PICO_DIR .. "lowerLoop", 20, 0, 406, fp:nextZ())
	scrollLower.velocityX = -110
	self.scrollLower = scrollLower

	-- MULTIPLY in the original; drawn normally at the same alpha here
	local blueBar = img(PICO_DIR .. "blueBar", 0, 239, rgb(0x2030A0), Vector2.new(524, 120))
	blueBar.alpha = 0.4
	self.blueBar = blueBar

	local topZ = fp:nextZ()
	local scrollTop = Backdrop.new(function()
		local s = Sprite.atlas(root, PICO_DIR .. "topLoop", "", Vector2.new(800, 60))
		s:addByPrefix("uzi", "uzi info", 24, false)
		s:addByPrefix("sniper", "sniper info", 24, false)
		s:addByPrefix("rocket launcher", "rocket launcher info", 24, false)
		s:addByPrefix("rifle", "rifle info", 24, false)
		s:addByPrefix("base", "base", 24, false)
		s:play("base")
		s.zIndex = topZ
		return s
	end, 20)
	scrollTop.x, scrollTop.y = 0, 80
	scrollTop.velocityX = -220
	scrollTop.zIndex = topZ
	self.scrollTop = scrollTop

	local scrollMiddle = backdrop(PICO_DIR .. "middleLoop", 15, 0, 346, fp:nextZ())
	scrollMiddle.velocityX = 220
	self.scrollMiddle = scrollMiddle

	-- glowDark is MULTIPLY in the original, which Roblox can't draw, so it's left out
	self.glow = img(PICO_DIR .. "glow", -300, 330, Color3.new(1, 1, 1), Vector2.new(1, 1))

	local confirmAtlas = AnimateSprite.new(root, PICO_DIR .. "pico-confirm", "", Vector2.new(1, 1))
	if confirmAtlas.data then
		confirmAtlas.x = -120 + confirmAtlas.data.bounds.x
		confirmAtlas.y = 55 + confirmAtlas.data.bounds.y
	end
	confirmAtlas:addByTimeline("play", 24, false)
	confirmAtlas.visible = false
	confirmAtlas.zIndex = fp:nextZ()
	self.confirmAtlas = confirmAtlas

	self.cardGlow = img("freeplay/cardGlow", -30, -30, Color3.new(1, 1, 1), Vector2.new(538, 780))
	self.cardGlow.visible = false

	self.strips = { scrollBack, scrollLower, scrollTop, scrollMiddle }
	self:setPiecesVisible(false)
end

function PicoCard:setPiecesVisible(value: boolean)
	for _, s in self.strips do
		s.visible = value
	end
	self.blueBar.visible = value
	self.glow.visible = value
end

function PicoCard:introDone()
	self.pinkBack.color = rgb(0x98A2F3)
	self:setPiecesVisible(true)
	local glow = self.cardGlow
	glow.visible = true
	self.fp.clock:tweenProps(glow, { alpha = 0, scaleX = 1.2, scaleY = 1.2 }, 0.45, Ease.sineOut)
	self.fp.picoBeatGlow = true
end

function PicoCard:confirm()
	local fp = self.fp
	local clock = fp.clock
	self.confirmAtlas.visible = true
	self.confirmAtlas:play("play", true)
	local bg = fp.backingImage
	clock:tweenColor(bg, 10 / 24, rgb(0xFFFFFF), rgb(0x8A8A8A), Ease.expoOut)
	for _, step in
		{
			{ 10, 0x343036, 0x696366 },
			{ 14, 0x27292D, 0x686A6F },
			{ 18, 0x2D282D, 0x676164 },
			{ 21, 0x29292F, 0x62626B },
			{ 24, 0x29232C, 0x808080 },
		}
	do
		clock:wait(step[1] / 24, function()
			clock:tweenColor(bg, 3 / 24, rgb(step[2]), rgb(step[3]), Ease.expoOut)
		end)
	end
end

function PicoCard:disappear()
	local clock = self.fp.clock
	clock:tweenColor(self.pinkBack, 0.25, rgb(0x98A2F3), rgb(0xFFD0D5), Ease.quadOut)
	self:setPiecesVisible(false)
	local glow = self.cardGlow
	glow.visible = true
	glow.alpha = 1
	glow.scaleX, glow.scaleY = 1, 1
	clock:tweenProps(glow, { alpha = 0, scaleX = 1.2, scaleY = 1.2 }, 0.25, Ease.sineOut)
end

-- enterCharSel: the strips slow to a stop
function PicoCard:enterCharSel()
	local clock = self.fp.clock
	for _, s in self.strips do
		clock:tweenProps(s, { velocityX = 0 }, 0.8, Ease.sineIn)
	end
end

function PicoCard:onCapsuleSelected(_levelId: string?) end

function PicoCard:exitMovers(add: (objects: { any }, data: any) -> ())
	add({ self.pinkBack }, { x = -self.pinkBack.width, speed = 0.4 })
end

-- exitMoversCharSel: how far each strip moves up when leaving for character select
function PicoCard:charSelMovers(add: (objects: { any }, data: any) -> ())
	add({ self.scrollTop }, { y = -90, speed = 0.8, wait = 0.1 })
	add({ self.scrollMiddle }, { y = -80, speed = 0.8, wait = 0.1 })
	add({ self.blueBar }, { y = -70, speed = 0.8, wait = 0.1 })
	add({ self.scrollLower }, { y = -60, speed = 0.8, wait = 0.1 })
	add({ self.scrollBack }, { y = -50, speed = 0.8, wait = 0.1 })
end

-- beatHit: the glow flashes every 1, 2, 4 or 8 beats depending on the tempo
function PicoCard:beatHit(beat: number, bpm: number)
	local list = { 1, 2, 4, 8 }
	self.beatFreq = list[math.clamp(math.floor(bpm / 140) + 1, 1, 4)]
	if beat % self.beatFreq ~= 0 then
		return
	end
	local glow = self.glow
	glow.alpha = 1
	self.fp.clock:cancelTweensOf(glow)
	self.fp.clock:tweenProps(glow, { alpha = 0 }, 16 / 24, Ease.quartOut)
end

function PicoCard:update(dt: number)
	self.confirmAtlas:update(dt)
	for _, s in self.strips do
		s:update(dt)
	end
	-- each weapon strip plays its animation once, then picks the next by how far it has scrolled
	local top = self.scrollTop
	local first = top.copies[1]
	if first and first.curAnim and first.finished then
		local progress = math.abs(math.fmod(top.x, top.frameWidth + 20))
		local name = first.curAnim.name
		local nextAnim: string? = nil
		if progress >= 500 and progress <= 700 and name ~= "sniper" then
			nextAnim = "sniper"
		end
		if progress >= 700 and progress <= 1300 and name ~= "rifle" then
			nextAnim = "rifle"
		end
		if progress >= 1450 and progress <= 2000 and name ~= "rocket launcher" then
			nextAnim = "rocket launcher"
		end
		if progress >= 0 and progress <= 300 and name ~= "uzi" then
			nextAnim = "uzi"
		end
		if nextAnim then
			for _, c in top.copies do
				c:play(nextAnim, true)
			end
		end
	end
end

function PicoCard:render(cam)
	self.pinkBack:render(cam)
	self.confirmGlow2:render(cam)
	self.confirmGlow:render(cam)
	self.confirmTextGlow:render(cam)
	self.scrollBack:render(cam)
	self.scrollLower:render(cam)
	self.blueBar:render(cam)
	self.scrollTop:render(cam)
	self.scrollMiddle:render(cam)
	self.glow:render(cam)
	local c = self.confirmAtlas
	c:render(cam)
	self.cardGlow:render(cam)
end

------------------------------------------------------------------------
-- DJ (BoyFreeplayDJ): Boy at the decks.
------------------------------------------------------------------------

local DJ = {}
DJ.__index = DJ
Parts.DJ = DJ

local IDLE_EGG_PERIOD = 60
local IDLE_CARTOON_PERIOD = 120

function DJ.new(fp, player: any)
	local self = setmetatable({}, DJ)
	self.fp = fp
	local data = (player and player.freeplayDJ) or {}
	self.data = data
	self.prefixes = {} :: { [string]: string }
	local sprite = AnimateSprite.new(fp.root, data.assetPath or "freeplay/freeplay-boy", "BOY", Vector2.new(400, 500))
	sprite.zIndex = fp:nextZ()
	for _, anim in data.animations or {} do
		self.prefixes[anim.name] = anim.prefix
		sprite:addByFrameLabel(anim.prefix, anim.prefix, 24, false)
	end
	self.sprite = sprite
	-- useAnimatePosition: the atlas's own (0, 0) goes at the screen's (0, 0)
	self:resetPosition()
	self.state = "Intro"
	self.timeIdling = 0
	self.seenIdleEasterEgg = false
	self.onIntroDone = nil :: (() -> ())?
	sprite.onFinish = function(name: string)
		self:onFinishAnim(name)
	end
	return self
end

function DJ:resetPosition()
	local s = self.sprite
	if s.data then
		-- BaseFreeplayDJ.resetPosition with useAnimatePosition: the sprite sits at (0, 0) with
		-- applyStageMatrix on, so the symbol lands where it sat on the Animate stage
		local stage = s.data.stage or { x = 0, y = 0 }
		s.x, s.y = stage.x + s.data.bounds.x, stage.y + s.data.bounds.y
	else
		s.x, s.y = 40, 180
	end
	self.x = s.x
end

function DJ:prefix(name: string): string?
	return self.prefixes[name]
end

function DJ:getCurrentAnimation(): string?
	local a = self.sprite.curAnim
	return a and a.name
end

function DJ:playFlashAnimation(id: string, force: boolean?, loop: boolean?, frame: number?)
	local s = self.sprite
	local anim = s.animations[id]
	if not anim then
		return
	end
	anim.looped = loop == true
	s:play(id, force, false, frame)
end

function DJ:onFinishAnim(name: string)
	if name == self:prefix("intro") then
		self.state = "Idle"
		if self.onIntroDone then
			self.onIntroDone()
		end
	elseif name == self:prefix("idle") then
		if self.timeIdling >= IDLE_EGG_PERIOD and not self.seenIdleEasterEgg then
			self.state = "IdleEasterEgg"
		elseif self.timeIdling >= IDLE_CARTOON_PERIOD then
			self.state = "Cartoon"
		end
	elseif name == self:prefix("idleEasterEgg") or name == self:prefix("fistPump") or name == self:prefix("loss") then
		self.state = "Idle"
	elseif name == self:prefix("charSelect") then
		local done = self.onCharSelectDone
		self.onCharSelectDone = nil
		if done then
			done()
		end
	elseif name == self:prefix("cartoon") then
		-- the original jumps around inside the TV symbol and plays cartoon sounds;
		-- here Boy just keeps watching
		local p = self:prefix("cartoon")
		if p then
			self:playFlashAnimation(p, true, false)
		end
	end
end

-- BaseFreeplayDJ.fistPumpIntro / fistPump / fistPumpLossIntro / fistPumpLoss: the rank slam's
-- cheer (or the sulk for a loss), each part starting on the frame the player's data gives
function DJ:fistPumpIntro()
	self.state = "FistPumpIntro"
	local p = self:prefix("fistPump")
	if p then
		self:playFlashAnimation(p, true, false, self:fistFrame("introStartFrame"))
	end
end

function DJ:fistPump()
	self.state = "FistPump"
	local p = self:prefix("fistPump")
	if p then
		self:playFlashAnimation(p, true, false, self:fistFrame("loopStartFrame"))
	end
end

function DJ:fistPumpLossIntro()
	self.state = "FistPumpIntro"
	local p = self:prefix("loss")
	if p then
		self:playFlashAnimation(p, true, false, self:fistFrame("introBadStartFrame"))
	end
end

function DJ:fistPumpLoss()
	self.state = "FistPump"
	local p = self:prefix("loss")
	if p then
		self:playFlashAnimation(p, true, false, self:fistFrame("loopBadStartFrame"))
	end
end

function DJ:fistFrame(key: string): number
	local f = self.data.fistPump
	return f and f[key] or 0
end

function DJ:onPlayerAction()
	self.timeIdling = 0
	self.seenIdleEasterEgg = false
end

function DJ:onConfirm()
	self.state = "Confirm"
end

-- toCharSelect: plays "To Character Select" once, then calls onDone; with no such
-- animation it calls it straight away
function DJ:toCharSelect(onDone: () -> ())
	local p = self:prefix("charSelect")
	if p and self.sprite.data and #(self.sprite.animations[p] or { frames = {} }).frames > 0 then
		self.state = "CharSelect"
		self.onCharSelectDone = onDone
		self:playFlashAnimation(p, true, false)
	else
		self.state = "CharSelect"
		onDone()
	end
end

function DJ:update(dt: number)
	local state = self.state
	local cur = self:getCurrentAnimation()
	if state == "Intro" then
		local p = self:prefix("intro")
		if p and cur ~= p then
			self:playFlashAnimation(p, true)
		end
		self.timeIdling = 0
	elseif state == "Idle" then
		local p = self:prefix("idle")
		if p and cur ~= p then
			self:playFlashAnimation(p, true, true)
		end
		self.timeIdling += dt
	elseif state == "Confirm" then
		local p = self:prefix("confirm")
		if p and cur ~= p then
			self:playFlashAnimation(p, false)
		end
		self.timeIdling = 0
	elseif state == "IdleEasterEgg" then
		local p = self:prefix("idleEasterEgg")
		if p and cur ~= p then
			self:playFlashAnimation(p, false)
			self.seenIdleEasterEgg = true
		end
		self.timeIdling = 0
	elseif state == "FistPumpIntro" or state == "FistPump" then
		-- AnimateAtlasFreeplayDJ: hold on a stretch of the cheer until the slam (endFrame -1: no hold)
		local good, bad = self:prefix("fistPump"), self:prefix("loss")
		local intro = state == "FistPumpIntro"
		local idx = (self.sprite.animIndex or 1) - 1
		if cur ~= nil and cur == good then
			local endFrame = self:fistFrame(if intro then "introEndFrame" else "loopEndFrame")
			if endFrame > -1 and idx >= endFrame then
				self:playFlashAnimation(
					good,
					true,
					false,
					self:fistFrame(if intro then "introStartFrame" else "loopStartFrame")
				)
			end
		elseif cur ~= nil and cur == bad then
			local endFrame = self:fistFrame(if intro then "introBadEndFrame" else "loopBadEndFrame")
			if endFrame > -1 and idx >= endFrame then
				self:playFlashAnimation(
					bad,
					true,
					false,
					self:fistFrame(if intro then "introBadStartFrame" else "loopBadStartFrame")
				)
			end
		end
	elseif state == "Cartoon" then
		local p = self:prefix("cartoon")
		if p == nil then
			self.state = "IdleEasterEgg"
		else
			if cur ~= p then
				self:playFlashAnimation(p, true)
			end
			self.timeIdling = 0
		end
	end
	-- a looped animation calls onLoop in flixel, which this DJ treats like onFinish
	local s = self.sprite
	local before = s.animIndex
	s:update(dt)
	local anim = s.curAnim
	if anim and anim.looped and s.animIndex ~= nil and before ~= nil and s.animIndex < before then
		self:onFinishAnim(anim.name)
	end
end

function DJ:render(cam)
	self.sprite:render(cam)
end

------------------------------------------------------------------------
-- DifficultyDot: one dot per difficulty under the difficulty name.
------------------------------------------------------------------------

local DifficultyDot = {}
DifficultyDot.__index = DifficultyDot
Parts.DifficultyDot = DifficultyDot

local NORMAL_COLORS = { rgb(0x484848), rgb(0xFAFAFA), rgb(0x919191), rgb(0xC9C9C9) }
local NIGHT_COLORS = { rgb(0x34296A), rgb(0xC28AFF), rgb(0x8A58D0), rgb(0xFFB1DC) }

function DifficultyDot.new(fp, id: string)
	local self = setmetatable({}, DifficultyDot)
	self.fp = fp
	self.difficultyId = id
	self.type = "NORMAL"
	self.state = "DESELECTED"
	self.x, self.y = 0, 0
	self.visible = true
	local dot = Sprite.image(fp.root, "freeplay/seperator", Color3.new(1, 1, 1), Vector2.new(17, 17))
	dot.zIndex = fp:nextZ()
	dot.alpha = 0
	self.dot = dot
	self.color = NORMAL_COLORS[1]
	-- the pulse only shows for difficulties marked new, which never happens yet
	return self
end

function DifficultyDot:updateState(dotType: string, state: string)
	local clock = self.fp.clock
	self.type = dotType
	self.state = state
	if self.colorTween then
		self.colorTween:cancel()
		self.colorTween = nil
	end
	local fadeFinished = self.fadeTween ~= nil and not self.fadeTween.active
	if self.fadeTween then
		self.fadeTween:cancel()
	end
	self.dot.x, self.dot.y = self.x, self.y
	if dotType == "INACTIVE" then
		self.color = rgb(0x121212)
		if fadeFinished then
			self.dot.alpha = 0.33
		end
		return
	end
	if fadeFinished then
		self.dot.alpha = 1
	end
	local colors = if dotType == "HARDER" then NIGHT_COLORS else NORMAL_COLORS
	if state == "SELECTED" then
		self.color = colors[2]
	elseif state == "DESELECTING" then
		self.colorTween = clock:tweenColor(self, 0.5, colors[2], colors[1], Ease.quartOut)
	else
		self.color = colors[1]
	end
end

function DifficultyDot:fadeIn()
	self.dot.alpha = 0
	self.dot.visible = true
	if self.fadeTween then
		self.fadeTween:cancel()
	end
	local target = if self.type == "INACTIVE" then 0.33 else 1
	self.fadeTween = self.fp.clock:tweenProps(self.dot, { alpha = target }, 0.5, Ease.quartOut)
end

function DifficultyDot:fadeOut()
	if self.fadeTween then
		self.fadeTween:cancel()
	end
	self.fadeTween = self.fp.clock:tweenProps(self.dot, { alpha = 0 }, 0.25, Ease.quartOut)
end

function DifficultyDot:render(cam)
	local d = self.dot
	d.x, d.y = self.x, self.y
	d.color = self.color
	local was = d.visible
	d.visible = was and self.visible
	d:render(cam)
	d.visible = was
end

function DifficultyDot:destroy()
	self.dot:destroy()
end

------------------------------------------------------------------------
-- LetterSort: the "# fav ALL A-B ..." filter strip at the top.
------------------------------------------------------------------------

local LetterSort = {}
LetterSort.__index = LetterSort
Parts.LetterSort = LetterSort

local REGEX_LETTERS = { "#", "fav", "ALL", "A-B", "C-D", "E-H", "I-L", "M-N", "O-R", "S", "T", "U-Z" }
local ANIM_LETTERS = {}
for i, l in REGEX_LETTERS do
	ANIM_LETTERS[i] = (string.gsub(l, "%-", ""))
end

function LetterSort.new(fp, x: number, y: number)
	local self = setmetatable({}, LetterSort)
	self.fp = fp
	self.x, self.y = x, y
	self.visible = true
	self.curSelection = 2 -- 0-based, like the original
	self.changeSelectionCallback = nil :: ((string) -> ())?
	local root = fp.root

	self.seperators = {}
	local sepZ = fp:nextZ()
	self.leftArrow = Sprite.image(root, "freeplay/miniArrow", Color3.new(1, 1, 1), Vector2.new(15, 25))
	self.leftArrow.flipX = true
	self.leftArrow.rx, self.leftArrow.ry = -20, 15
	self.leftArrow.zIndex = fp:nextZ()
	self.rightArrow = Sprite.image(root, "freeplay/miniArrow", Color3.new(1, 1, 1), Vector2.new(15, 25))
	self.rightArrow.rx, self.rightArrow.ry = 380, 15
	self.rightArrow.zIndex = fp:nextZ()

	self.letters = {}
	for i = 0, 4 do
		local s = AnimateSprite.new(root, "freeplay/sortedLetters", REGEX_LETTERS[i + 1], Vector2.new(60, 40))
		s.zIndex = fp:nextZ()
		for _, name in ANIM_LETTERS do
			s:addByFrameLabel(name .. " move", name .. " move", 24, false)
		end
		local letter = { sprite = s, rx = i * 80 + 50, ry = 50, curLetter = i, index = i }
		s:play(ANIM_LETTERS[i + 1] .. " move", true)
		if self.curSelection ~= i then
			s:pause()
		end
		s.onFinish = function()
			s:play(ANIM_LETTERS[letter.curLetter + 1] .. " move", true)
		end
		if i ~= 2 then
			s.scaleX, s.scaleY = 0.8, 0.8
		end
		local darkness = math.max(math.abs(i - 2) / 6, 0.01)
		s.color = darkened(Color3.new(1, 1, 1), darkness)
		table.insert(self.letters, letter)
		if i ~= 4 then
			local sep = Sprite.image(root, "freeplay/seperator", Color3.new(1, 1, 1), Vector2.new(17, 17))
			sep.rx, sep.ry = i * 80 + 60, 20
			sep.color = darkened(s.color, darkness)
			sep.zIndex = sepZ
			table.insert(self.seperators, sep)
		end
	end
	return self
end

function LetterSort:changeSelection(diff: number, playSound: boolean?)
	self:doLetterChangeAnims(diff)
	local sign = if diff > 0 then 1 else -1
	local arrow = if diff < 0 then self.leftArrow else self.rightArrow
	arrow.offsetX = 3 * sign
	self.fp.clock:wait(2 / 24, function()
		arrow.offsetX = 0
	end)
	if playSound ~= false and diff ~= 0 then
		Audio.playOnce("scrollMenu", 0.4)
	end
end

function LetterSort:doLetterChangeAnims(diff: number)
	local clock = self.fp.clock
	local positions = { -10, -22, 2, 0 }
	local sign = if diff > 0 then 1 else -1
	local function ezTimer(frameNum: number, spr: any, offsetNum: number)
		clock:wait(frameNum / 24, function()
			spr.offsetX = offsetNum
		end)
	end
	for _, sep in self.seperators do
		sep.offsetX = positions[1] * sign
		ezTimer(1, sep, positions[2] * sign)
		ezTimer(2, sep, positions[3] * sign)
		ezTimer(3, sep, positions[4] * sign)
	end
	for index, letter in self.letters do
		local s = letter.sprite
		s.offsetX = positions[1] * sign
		clock:wait(1 / 24, function()
			s.offsetX = positions[2] * sign
			if index == 1 then
				s.visible = false
			end
		end)
		clock:wait(2 / 24, function()
			s.offsetX = positions[3] * sign
			if index == 1 then
				s.visible = true
			end
		end)
		ezTimer(3, s, if index == 3 then 0 else positions[4] * sign)
	end

	local n = #REGEX_LETTERS
	self.curSelection = (self.curSelection + diff) % n
	for _, letter in self.letters do
		letter.curLetter = (letter.curLetter + diff) % n
		local s = letter.sprite
		s:play(ANIM_LETTERS[letter.curLetter + 1] .. " move", true)
		if self.curSelection ~= letter.curLetter then
			s:pause()
		end
	end
	if self.changeSelectionCallback then
		local centre = self.letters[3]
		self.changeSelectionCallback(REGEX_LETTERS[centre.curLetter + 1])
	end
end

function LetterSort:update(dt: number)
	for _, letter in self.letters do
		letter.sprite:update(dt)
	end
end

function LetterSort:render(cam)
	local function draw(s: any, extraX: number, extraY: number)
		local x, y = s.x, s.y
		s.x = self.x + s.rx + extraX
		s.y = self.y + s.ry + extraY
		local was = s.visible
		s.visible = was and self.visible
		s:render(cam)
		s.visible = was
	end
	for _, sep in self.seperators do
		draw(sep, 0, 0)
	end
	draw(self.leftArrow, 0, 0)
	draw(self.rightArrow, 0, 0)
	for _, letter in self.letters do
		local s = letter.sprite
		s.rx, s.ry = letter.rx, letter.ry
		-- FreeplayLetter draws 50 px left and 60 px up from where it is
		draw(s, -50, -60)
	end
end

------------------------------------------------------------------------
-- FreeplayScore: the seven digital digits top right.
------------------------------------------------------------------------

local FreeplayScore = {}
FreeplayScore.__index = FreeplayScore
Parts.FreeplayScore = FreeplayScore

local NUM_TO_STRING = { "ZERO", "ONE", "TWO", "THREE", "FOUR", "FIVE", "SIX", "SEVEN", "EIGHT", "NINE" }
Parts.NUM_TO_STRING = NUM_TO_STRING

function FreeplayScore.new(fp, x: number, y: number, digitCount: number, numbersAsset: string?)
	local self = setmetatable({}, FreeplayScore)
	self.fp = fp
	self.visible = true
	self.digits = {}
	self.baseX = x
	for i = 0, digitCount - 1 do
		local s = Sprite.atlas(fp.root, numbersAsset or "digital_numbers", "0", Vector2.new(84, 110))
		s.zIndex = fp:nextZ()
		for d = 0, 9 do
			s:addByPrefix(NUM_TO_STRING[d + 1], NUM_TO_STRING[d + 1] .. " DIGITAL", 24, false)
		end
		-- FreeplayScore is a FlxSpriteGroup made at (0, y) whose digits are added at (x + 45i, y),
		-- and adding a child to a group offsets it by the group's own y, so the digits draw at 2y
		s.x, s.y = x + 45 * i, y + y
		s.rx = 45 * i
		s.ry = y
		s.digit = -1
		self:setDigit(s, 0)
		s:play("ZERO", true)
		s:setGraphicSize(s.width * 0.4)
		s:updateHitbox()
		table.insert(self.digits, s)
	end
	self.x = x
	self.y = y
	self:setScore(0)
	return self
end

-- ScoreNum.set_digit
function FreeplayScore:setDigit(s: any, val: number)
	if s.digit == val then
		return
	end
	s.digit = val
	s:play(NUM_TO_STRING[val + 1], true)
	s:updateHitbox()
	if val == 1 then
		s.offsetX -= 15
	elseif val ~= 5 and val ~= 7 and val ~= 4 and val ~= 9 then
		-- centerOffsets(false)
		s.offsetX = (s.frameWidth - s.width) * 0.5
		s.offsetY = (s.frameHeight - s.height) * 0.5
	end
end

function FreeplayScore:setScore(val: number)
	local n = math.floor(math.min(math.max(val, 0), 10 ^ #self.digits - 1))
	local i = #self.digits
	while n > 0 do
		self:setDigit(self.digits[i], n % 10)
		n = math.floor(n / 10)
		i -= 1
	end
	while i >= 1 do
		self:setDigit(self.digits[i], 0)
		i -= 1
	end
end

function FreeplayScore:render(cam)
	for _, s in self.digits do
		s.x = self.x + s.rx
		s.y = self.y + s.ry
		local was = s.visible
		s.visible = was and self.visible
		s:render(cam)
		s.visible = was
	end
end

------------------------------------------------------------------------
-- AlbumRoll + DifficultyStars: the album cover, its title and the stars.
------------------------------------------------------------------------

local AlbumRoll = {}
AlbumRoll.__index = AlbumRoll
Parts.AlbumRoll = AlbumRoll

local BASE_ALBUMS = { "volume1", "volume2", "volume3", "volume4" }
Parts.DEFAULT_OST_NAME = "OFFICIAL OST"

function AlbumRoll.new(fp)
	local self = setmetatable({}, AlbumRoll)
	self.fp = fp
	self.visible = true
	self.albumId = nil :: string?
	self.albumData = nil :: any
	local root = fp.root

	local art = AnimateSprite.new(root, "freeplay/albumRoll/freeplayAlbum", "ALBUM", Vector2.new(260, 260))
	art.zIndex = fp:nextZ()
	art.x, art.y = GAME_W - 360, 220
	art.visible = false
	art:addByFrameLabel("intro", "intro", 24, false)
	art:addByFrameLabel("switch", "switch", 24, false)
	art:addByFrameLabel("idle", "idle", 24, false)
	art.onFinish = function(name: string)
		if name ~= "idle" then
			art.animations.idle.looped = true
			art:play("idle", true)
		end
	end
	self.newAlbumArt = art

	-- DifficultyStars (the flames above 10 stars aren't built yet)
	local stars = AnimateSprite.new(root, "freeplay/freeplayStars", "", Vector2.new(1, 1))
	stars.zIndex = fp:nextZ()
	stars.x, stars.y = GAME_W - 330, 209
	stars:addByTimeline("diff stars", 24, false)
	stars:play("diff stars", true)
	self.stars = stars
	self.starsVisible = false
	self.difficulty = 1
	self.curDifficulty = 0

	self.titleZ = fp:nextZ()
	self:buildAlbumTitle("freeplay/albumRoll/volume1-text")
	self.albumTitle.visible = false
	return self
end

function AlbumRoll:setAlbumId(value: string?)
	if self.albumId ~= value then
		self.albumId = value
		self:updateAlbum()
	end
end

function AlbumRoll:updateAlbum()
	if self.albumId == nil then
		self.visible = false
		self.albumData = nil
		return
	end
	self.visible = true
	local data = Assets.getData("Albums/" .. self.albumId)
	self.albumData = data
	if not data then
		warn("[Funkin] No album data for " .. tostring(self.albumId))
		return
	end
	self.newAlbumArt:replaceSprite("0001", data.albumArtAsset)
	-- an album with no title picture (the Dissonance cover) shows only its cover
	self:buildAlbumTitle(data.albumTitleAsset or "freeplay/albumRoll/no-title", data.albumTitleOffsets)
	if self.exitMover then
		self.exitMover({ self.albumTitle }, { x = GAME_W, speed = 0.4 })
	end
end

function AlbumRoll:buildAlbumTitle(assetKey: string, offsets: { number }?)
	local wasVisible = self.albumTitle ~= nil and self.albumTitle.visible
	if self.albumTitle then
		self.albumTitle:destroy()
	end
	local o = offsets or { 0, 0 }
	if assetKey == "freeplay/albumRoll/no-title" then
		Assets.expectMissing(assetKey)
	end
	local t = Sprite.atlas(self.fp.root, assetKey, "", Vector2.new(1, 1))
	t.zIndex = self.titleZ
	t.x, t.y = GAME_W - 355 + (o[1] or 0), 500 + (o[2] or 0)
	t:addByPrefix("idle", "idle0", 24, true)
	t:addByPrefix("switch", "switch0", 24, false)
	t.onFinish = function(name: string)
		if name == "switch" then
			t:play("idle")
		end
	end
	t:play("idle")
	t.visible = self.visible and self.newAlbumArt.visible and self.starsVisible and t.data ~= nil
	self.albumTitle = t
	local _ = wasVisible
end

function AlbumRoll:playIntro()
	self.visible = true
	self.albumTitle.visible = false
	self.newAlbumArt.visible = true
	self.newAlbumArt.animations.idle.looped = false
	self.newAlbumArt:play("intro", true)
	self.starsVisible = false
	self.fp.clock:wait(0.75, function()
		self:showTitle()
		self:showStars()
		self.albumTitle:play("switch")
	end)
end

function AlbumRoll:skipIntro()
	-- the original leaves the roll hidden when no album is set (the random capsule)
	if self.albumId ~= nil then
		self.visible = true
	end
	self.newAlbumArt.animations.idle.looped = false
	self.newAlbumArt:play("switch", true)
	self.albumTitle:play("switch")
end

function AlbumRoll:showTitle()
	if self.albumTitle.data then
		self.albumTitle.visible = true
	end
end

function AlbumRoll:showStars()
	self.starsVisible = true
end

-- DifficultyStars.set_difficulty: 0 shows no stars, 1 to 15 that many
function AlbumRoll:setDifficultyStars(difficulty: number?)
	if difficulty == nil then
		return
	end
	if difficulty <= 0 then
		self.difficulty = 0
		self.curDifficulty = 15
	elseif difficulty <= 15 then
		self.difficulty = difficulty
		self.curDifficulty = difficulty - 1
	else
		self.difficulty = 15
		self.curDifficulty = 14
	end
	local stars = self.stars
	if self.curDifficulty == 15 then
		stars:play("diff stars", true, false, 1500)
		stars:pause()
	else
		stars:play("diff stars", true, false, self.curDifficulty * 100)
	end
end

function AlbumRoll:getOSTNameOverride(): string?
	local data = self.albumData
	if data and data.albumOSTName then
		return data.albumOSTName
	elseif self.albumId == nil or table.find(BASE_ALBUMS, self.albumId) then
		return Parts.DEFAULT_OST_NAME
	end
	return nil
end

function AlbumRoll:update(dt: number)
	self.newAlbumArt:update(dt)
	self.albumTitle:update(dt)
	local stars = self.stars
	stars:update(dt)
	if self.curDifficulty < 15 and stars:getCurFrame() >= (self.curDifficulty + 1) * 100 then
		stars:play("diff stars", true, false, self.curDifficulty * 100)
	end
	-- the whole timeline is one long animation: keep it from stopping at the end
	if stars.finished and self.curDifficulty < 15 then
		stars:play("diff stars", true, false, self.curDifficulty * 100)
	end
end

function AlbumRoll:render(cam)
	local function draw(s: any, extra: boolean)
		local was = s.visible
		s.visible = was and self.visible and extra
		s:render(cam)
		s.visible = was
	end
	draw(self.newAlbumArt, true)
	draw(self.stars, self.starsVisible)
	draw(self.albumTitle, true)
end

return Parts
