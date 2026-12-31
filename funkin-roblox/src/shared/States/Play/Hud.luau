--!strict
-- Hud: the health bar, the two health icons and the score text (PlayState's HUD on camHUD),
-- plus the combo popups (PopUpStuff) and the countdown pictures.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local Assets = require(Engine.Assets)
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Preferences = require(Engine.Preferences)
local Sprite = require(Engine.Sprite)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

local HEALTH_MAX = 2
local RED = Color3.fromRGB(255, 0, 0) -- Constants.COLOR_HEALTH_BAR_RED
local GREEN = Color3.fromRGB(102, 255, 51) -- Constants.COLOR_HEALTH_BAR_GREEN

local ICON_SIZE = 150 -- HealthIcon.HEALTH_ICON_SIZE
local ICON_POSITION_OFFSET = 26
local ICON_BOP_SCALE = 0.2
local WINNING_THRESHOLD = 0.8 * 2
local LOSING_THRESHOLD = 0.2 * 2

local Hud = {}
Hud.__index = Hud

-- a character id -> the icon picture's name (HealthIcon: falls back by cutting the id, then "face")
local function iconPath(charId: string): string?
	local chars = Assets.getData("Characters") or {}
	local info = chars[charId]
	local id = if info and info.id then info.id else charId
	while id and id ~= "" do
		if Assets.hasData("Atlases", "icons/icon-" .. id) then
			return "icons/icon-" .. id
		end
		id = string.match(id, "^(.*)%-[^%-]*$")
	end
	if Assets.hasData("Atlases", "icons/icon-face") then
		return "icons/icon-face"
	end
	return nil
end

-- asks for a character's health icon ahead of time (a character a song swaps in mid-song)
function Hud.prefetchIcon(charId: string)
	local path = iconPath(charId)
	if path then
		Assets.prefetch("Atlases", path)
	end
end

local function newIcon(parent: Instance, charId: string, isPlayer: boolean)
	local path = iconPath(charId) or ("icons/icon-" .. charId)
	local s = Sprite.atlas(parent, path, string.upper(string.sub(charId, 1, 3)), Vector2.new(ICON_SIZE, ICON_SIZE))
	-- frame 0 is the normal face, 1 losing, 2 winning (when the icon has one)
	local count = if s.data then #s.data.frames else 3
	s:addByIndices("idle", "", { 0 }, "", 24, false)
	for i, name in { "losing", "winning" } do
		if i < count then
			s:addByIndices(name, "", { i }, "", 24, false)
		else
			s.animations[name] = s.animations.idle
		end
	end
	s:play("idle", true)
	local chars = Assets.getData("Characters") or {}
	local info = chars[charId]
	s.pixelated = info ~= nil and info.isPixel == true
	s:setGraphicSize(ICON_SIZE)
	s:updateHitbox()
	s.scrollX, s.scrollY = 0, 0
	s.zIndex = 850
	-- the player's icon faces the other way
	s.flipX = isPlayer ~= (info ~= nil and info.flipX == true)
	if not s.data then
		local label = s.gui :: TextLabel
		label.BackgroundTransparency = 0.2
		label.BackgroundColor3 = if isPlayer then Color3.fromRGB(49, 176, 209) else Color3.fromRGB(175, 102, 206)
	end
	return s
end

Hud.newIcon = newIcon

-- player / opponent: character ids for the icons
function Hud.new(
	parent: Instance,
	clock: any,
	playerChar: string,
	opponentChar: string,
	noteStyle: any,
	arrowControls: boolean?
)
	local self = setmetatable({}, Hud) :: any
	self.noteStyle = noteStyle or require(script.Parent.NoteStyles).get("funkin")
	self.parent = parent
	self.clock = clock
	-- PopUpStuff.offsets: a song or stage script can move the rating and combo pop-ups
	self.popupOffsetX, self.popupOffsetY = 0, 0
	self.health = 1
	self.healthLerp = 1
	self.score = 0

	-- (at the top with the phone's arrow buttons too, like downscroll: initHealthBar's isDownscroll)
	local barY = if Preferences.downscroll or arrowControls then GAME_H * 0.1 else GAME_H * 0.9
	local bg = Sprite.image(parent, "healthBar", Color3.new(0, 0, 0), Vector2.new(601, 19))
	bg.y = barY
	bg.x = (GAME_W - bg.width) / 2
	bg.scrollX, bg.scrollY = 0, 0
	bg.zIndex = 800
	self.healthBarBG = bg

	-- FlxBar(RIGHT_TO_LEFT): red is the empty part (left), green fills from the right
	self.barX, self.barY = bg.x + 4, bg.y + 4
	self.barW, self.barH = bg.width - 8, bg.height - 8
	local red = Instance.new("Frame")
	red.Name = "HealthBarRed"
	red.BackgroundColor3 = RED
	red.BorderSizePixel = 0
	red.ZIndex = 801
	red.Parent = parent
	local green = Instance.new("Frame")
	green.Name = "HealthBarGreen"
	green.BackgroundColor3 = GREEN
	green.BorderSizePixel = 0
	green.ZIndex = 801
	green.Parent = parent
	self.red, self.green = red, green

	self.iconP1 = newIcon(parent, playerChar, true)
	self.iconP2 = newIcon(parent, opponentChar, false)
	self.iconP1.bopTween = nil
	self.iconP2.bopTween = nil

	-- FlxBitmapText with the vcr-bmp font: black outline, letterSpacing -1, no gutter
	local text = BitmapText.label("vcr-bmp")
	text.Name = "ScoreText"
	text.Gutter = 0
	text.LetterSpacing = -1
	text.Outline = 1
	text.TextSize = 16
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.ZIndex = 802
	local zoom = Instance.new("UIScale")
	zoom.Parent = text.Instance
	self.scoreZoom = zoom
	text.Parent = parent
	self.scoreText = text
	self.scoreX, self.scoreY = bg.x + bg.width - 190, bg.y + 30
	self:setScore(0)

	self.popups = {} :: { any }
	return self
end

-- FlxStringUtil.formatMoney(score, false, true): whole number with commas
local function commas(n: number): string
	local neg = n < 0
	local s = tostring(math.floor(math.abs(n)))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then
		out = out:sub(2)
	end
	return (if neg then "-" else "") .. out
end
Hud.commas = commas -- (unused by the score line now; kept for other callers)

-- PlayState's score line. V-Slice 0.8.7 formats it with commas (formatMoney), but the original game's
-- gameplay videos show it without them ("Score: 36535"), so it's written that way here
function Hud:setScore(score: number)
	self.score = score
	if self.scoreFormat then
		-- (a song's own score line, like Vs Sonic.exe Unofficial's "Score: 1,234 | Misses: 0")
		local t = self.scoreFormat(score)
		if self.scoreText.Text ~= t then
			self.scoreText.Text = t
		end
		return
	end
	local n = math.floor(math.abs(score))
	self.scoreText.Text = "Score: " .. (if score < 0 then "-" else "") .. tostring(n)
end

-- PlayState's "Change Character" (scripts swap the opponent): a new icon in the old one's place
function Hud:setOpponentIcon(charId: string)
	local old = self.iconP2
	if old.bopTween then
		old.bopTween:cancel()
	end
	old:destroy()
	self.iconP2 = newIcon(self.parent, charId, false)
	if self.mirrored then
		self.iconP2.flipX = not self.iconP2.flipX
	end
	self.iconP2.bopTween = nil
	self:_placeIcons()
end

-- the SetHealthIcon event's player side
function Hud:setPlayerIcon(charId: string)
	local old = self.iconP1
	if old.bopTween then
		old.bopTween:cancel()
	end
	old:destroy()
	self.iconP1 = newIcon(self.parent, charId, true)
	if self.mirrored then
		self.iconP1.flipX = not self.iconP1.flipX
	end
	self.iconP1.bopTween = nil
	self:_placeIcons()
end

-- a match played on the left side: my half of the bar, my icon and my score go to the left
function Hud:mirror()
	if self.mirrored then
		return
	end
	self.mirrored = true
	self.iconP1.flipX = not self.iconP1.flipX
	self.iconP2.flipX = not self.iconP2.flipX
	self.rightScoreX = self.scoreX
	self.scoreX = self.barX - 4
	self:_placeIcons()
end

-- Psych's "Flip Health Bar" (Vs Sonic.exe Unofficial's Triple Trouble, Knuckles' part): the bar, the
-- icons and their sides swap, and swap back the next time
function Hud:toggleMirror()
	if not self.mirrored then
		self:mirror()
		return
	end
	self.mirrored = false
	self.iconP1.flipX = not self.iconP1.flipX
	self.iconP2.flipX = not self.iconP2.flipX
	self.scoreX = self.rightScoreX or self.scoreX
	self:_placeIcons()
end

-- HealthIcon.updatePosition / updateHealthIcon
function Hud:_placeIcons()
	local value = self.healthLerp
	local p = (100 - value / HEALTH_MAX * 100) * 0.01
	local p1, p2 = self.iconP1, self.iconP2
	if self.mirrored then
		-- (a match played on the left: my side of the bar is the left one)
		local point = self.barX + self.barW * (1 - p)
		p2.x = point - ICON_POSITION_OFFSET
		p1.x = point - (p1.width - ICON_POSITION_OFFSET)
	else
		local point = self.barX + self.barW * p
		p1.x = point - ICON_POSITION_OFFSET
		p2.x = point - (p2.width - ICON_POSITION_OFFSET)
	end
	-- (a song script can move the icons apart from the bar)
	p1.y = self.barY + (self.iconOffsetY or 0) - p1.height / 2
	p2.y = self.barY + (self.iconOffsetY or 0) - p2.height / 2
	-- (or keep them still at the bar's two ends, as the Sonic.exe Unofficial bar does: fixedIcons is
	-- { bg, p1x, p1y, p2x, p2y }, the icons' shifts from the ends)
	local fi = self.fixedIcons
	if fi then
		local bg = fi.bg
		local l, r = bg.x, bg.x + (bg.width or 601)
		local cy = bg.y + (bg.height or 19) / 2
		local left, right = if self.mirrored then p1 else p2, if self.mirrored then p2 else p1
		left.x = l - left.width / 2 + (if left == p2 then fi.p2x else fi.p1x)
		right.x = r - right.width / 2 + (if right == p2 then fi.p2x else fi.p1x)
		p1.y = cy - p1.height / 2 + fi.p1y
		p2.y = cy - p2.height / 2 + fi.p2y
	end
	-- (or place them its own way: Final Escape's flags and chain)
	if self.iconHook then
		self.iconHook(p1, p2)
	end
end

local function iconState(icon: any, health: number)
	local want = if health < LOSING_THRESHOLD then "losing" elseif health > WINNING_THRESHOLD then "winning" else "idle"
	if icon:getCurrentAnimation() ~= want then
		icon:play(want, true)
	end
end

-- HealthIcon.onStepHit: grow a little every beat, then shrink back
function Hud:stepHit(step: number, stepLengthMs: number)
	if step % 4 ~= 0 then
		return
	end
	for _, icon in { self.iconP1, self.iconP2 } do
		if icon.bopTween then
			icon.bopTween:cancel()
		end
		local from = icon.width + ICON_SIZE * ICON_BOP_SCALE
		icon:setGraphicSize(math.floor(from))
		icon:updateHitbox()
		icon.bopTween = self.clock:tween(math.min(stepLengthMs * 0.002, 0.175), from, ICON_SIZE, nil, function(v)
			icon:setGraphicSize(math.floor(v))
			icon:updateHitbox()
		end, function()
			icon.bopTween = nil
		end)
	end
	self:_placeIcons()
end

function Hud:update(dt: number, health: number)
	self.health = health
	-- healthLerp = FlxMath.lerp(healthLerp, health, 0.15) each frame
	self.healthLerp += (health - self.healthLerp) * (1 - 0.85 ^ (dt * 60))
	iconState(self.iconP1, health)
	iconState(self.iconP2, HEALTH_MAX - health)
	self.iconP1:update(dt)
	self.iconP2:update(dt)
	self:_placeIcons()

	for i = #self.popups, 1, -1 do
		local p = self.popups[i]
		p.vy += p.ay * dt
		p.sprite.x += p.vx * dt
		p.sprite.y += p.vy * dt
		if p.dead then
			p.sprite:destroy()
			table.remove(self.popups, i)
		end
	end
end

-- alpha (0 to 1) fades the health bar, icons and score together (camHUD.alpha in a song script)
function Hud:render(camera: any, alpha: number?)
	-- a song script can also fade (or hide) the bar and icons, or the score text, on their own
	local a = (alpha or 1) * (self.barAlpha or 1)
	local scoreA = (alpha or 1) * (self.scoreTextAlpha or 1)
	local bg, p1, p2 = self.healthBarBG, self.iconP1, self.iconP2
	local bgA, p1A, p2A = bg.alpha, p1.alpha, p2.alpha
	bg.alpha, p1.alpha, p2.alpha = bgA * a, p1A * a, p2A * a
	bg:render(camera)
	local filled = math.clamp(self.healthLerp / HEALTH_MAX, 0, 1)
	local redW = self.barW * (1 - filled)
	if self.mirrored then
		Sprite.place(self.green, camera, self.barX, self.barY, self.barW - redW, self.barH)
		Sprite.place(self.red, camera, self.barX + self.barW - redW, self.barY, redW, self.barH)
	else
		Sprite.place(self.red, camera, self.barX, self.barY, redW, self.barH)
		Sprite.place(self.green, camera, self.barX + redW, self.barY, self.barW - redW, self.barH)
	end
	-- (a song script can hide one side of the bar: Manual Blast's ending takes the HUD apart)
	self.red.Visible = redW > 0 and a > 0 and not self.hideRed
	self.green.Visible = self.barW - redW > 0 and a > 0 and not self.hideGreen
	self.red.BackgroundTransparency = 1 - a
	self.green.BackgroundTransparency = 1 - a
	p1:render(camera)
	p2:render(camera)
	bg.alpha, p1.alpha, p2.alpha = bgA, p1A, p2A
	-- score text (16px VCR font in the original), zoomed with the HUD
	local z = if camera and camera.zoom then camera.zoom else 1
	Sprite.place(self.scoreText, camera, self.scoreX, self.scoreY, 0, 0)
	self.scoreZoom.Scale = z
	if self.scoreAlpha ~= scoreA then
		self.scoreAlpha = scoreA
		self.scoreText.TextTransparency = 1 - scoreA
		self.scoreText.Visible = scoreA > 0
	end
	for _, p in self.popups do
		p.sprite:render(camera)
	end
end

------------------------------------------------------------------------
-- PopUpStuff
------------------------------------------------------------------------

-- EaseUtil.stepped: pixel popups fade in a few hard steps
local function stepped(steps: number)
	return function(t: number): number
		return math.floor(t * steps) / steps
	end
end

local function popupSprite(parent: Instance, path: string, fallbackText: string, pixel: boolean?)
	local s = Sprite.image(parent, path, Color3.new(0, 0, 0), Vector2.new(300, 120), fallbackText)
	s.pixelated = pixel == true
	if not s.data then
		s.gui.BackgroundTransparency = 1
	end
	s.scrollX, s.scrollY = 0, 0
	return s
end

-- the rating's middle (its default spot, moved by the song's popupOffset) and the player's size for
-- the pop-ups; the player's own spot (Options > Preferences > Rating Position) wins over the song's
local RATING_CX, RATING_CY = GAME_W * 0.474, GAME_H * 0.45 - 60
function Hud:popupAnchor(): (number, number, number)
	local k = math.clamp((Preferences.popupScale or 100) / 100, 0.5, 2)
	if Preferences.popupMoved then
		return Preferences.popupX, Preferences.popupY, k
	end
	return RATING_CX + self.popupOffsetX, RATING_CY + self.popupOffsetY, k
end

-- puts a pop-up whose default middle is (cx, cy) where the player's spot and size put it
function Hud:placePopup(s: any, cx: number, cy: number)
	local ax, ay, k = self:popupAnchor()
	s.scaleX *= k
	s.scaleY *= k
	s:updateHitbox()
	s.x = ax + (cx - RATING_CX) * k - s.width / 2
	s.y = ay + (cy - RATING_CY) * k - s.height / 2
	return k
end

function Hud:displayRating(rating: string, beatLengthMs: number)
	if self.hideCombo then
		return -- (a song script hid the ratings and combo)
	end
	local style = self.noteStyle
	if style.popupsHidden then
		return -- the style's pop-ups have scale 0 or alpha 0 (Sonic.exe Rerun)
	end
	local s = popupSprite(self.parent, style.judgement.path .. rating, string.upper(rating), style.pixel)
	s.scaleX, s.scaleY = style.judgement.scale, style.judgement.scale
	s:updateHitbox()
	s.zIndex = 1000
	local k = 1
	if self.ratingCentre then
		-- (a song's own spot for it: Vs Sonic.exe Unofficial's, centred near the arrows)
		s.x = self.ratingCentre.X - s.width / 2 + self.popupOffsetX
		s.y = self.ratingCentre.Y - s.height / 2 + self.popupOffsetY
	else
		k = self:placePopup(s, RATING_CX, RATING_CY)
	end
	local p = {
		sprite = s,
		vx = -math.random(0, 10) * k,
		vy = -math.random(140, 175) * k,
		ay = 550 * k,
		dead = false,
	}
	table.insert(self.popups, p)
	self.clock:tweenProps(s, { alpha = 0 }, 0.2, if style.pixel then stepped(2) else nil, function()
		p.dead = true
	end, beatLengthMs * 0.001)
end

function Hud:displayCombo(combo: number, beatLengthMs: number)
	if self.hideCombo then
		return -- (a song script hid the ratings and combo)
	end
	if self.noteStyle.popupsHidden then
		return
	end
	local digits = {}
	local temp = combo
	while temp ~= 0 do
		table.insert(digits, temp % 10)
		temp = math.floor(temp / 10)
	end
	-- (a song's own row of numbers, centred under its rating, shows only the digits there are)
	local row = self.comboRow
	while #digits < (if row then 1 else 3) do
		table.insert(digits, 0)
	end
	for loop, digit in digits do
		local style = self.noteStyle
		local s = popupSprite(self.parent, style.combo.path .. digit, tostring(digit), style.pixel)
		s.scaleX, s.scaleY = style.combo.scale, style.combo.scale
		s:updateHitbox()
		s.zIndex = 1000
		local k = 1
		if row then
			local spacing = row.spacing
			s.x = row.x + spacing * (#digits / 2 - loop) + (spacing - s.width) / 2 + self.popupOffsetX
			s.y = row.y - s.height / 2 + self.popupOffsetY
		else
			-- (its default corner: x 0.507 of the screen - 36 per digit - 65, y 0.44)
			k = self:placePopup(s, GAME_W * 0.507 - 36 * loop - 65 + s.width / 2, GAME_H * 0.44 + s.height / 2)
		end
		local p = {
			sprite = s,
			vx = ((math.random() * 10) - 5) * k,
			vy = -math.random(130, 150) * k,
			ay = math.random(250, 300) * k,
			dead = false,
		}
		table.insert(self.popups, p)
		self.clock:tweenProps(s, { alpha = 0 }, 0.2, if style.pixel then stepped(2) else nil, function()
			p.dead = true
		end, beatLengthMs * 0.002)
	end
end

-- Countdown picture ("ready", "set", "go"): centred, fades out over one beat
function Hud:countdownSprite(name: string, beatLengthMs: number)
	local style = self.noteStyle
	if style.countdown.hidden then
		return
	end
	local s = popupSprite(
		self.parent,
		(style.countdown.pics and style.countdown.pics[name]) or (style.countdown.path .. name),
		string.upper(name),
		style.pixel
	)
	s.scaleX, s.scaleY = style.countdown.scale, style.countdown.scale
	s:updateHitbox()
	s.zIndex = 1000
	s:screenCenter()
	local p = { sprite = s, vx = 0, vy = 0, ay = 0, dead = false }
	table.insert(self.popups, p)
	local ease = if style.pixel then stepped(8) else Clock.Ease.cubeInOut
	self.clock:tweenProps(s, { alpha = 0 }, beatLengthMs / 1000, ease, function()
		p.dead = true
	end)
end

function Hud:clearPopups()
	for _, p in self.popups do
		self.clock:cancelTweensOf(p.sprite)
		p.sprite:destroy()
	end
	table.clear(self.popups)
end

function Hud:destroy()
	self:clearPopups()
	self.healthBarBG:destroy()
	self.red:Destroy()
	self.green:Destroy()
	self.iconP1:destroy()
	self.iconP2:destroy()
	self.scoreText:Destroy()
end

return Hud
