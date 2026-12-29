--!strict
-- Dissonance (Remake)'s Psych Engine stage script (stages/whiteAcropolis.lua), rewritten by hand.
--
--   The White Acropolis: the sky stays put while five bands of ground and ruins scroll past at
--   different speeds, with four layers of snow in front. The camera never moves on its own; the
--   script points it, zooms it, and changes the opponent twice (angry at section 49, broken after
--   the laughing part). Opponent arrows shake from section 49 on, the player's arrows fade in at
--   section 5, red lines of text show up over the screen, and the "ha" events put laughs on a black
--   screen before the last part.
--
-- Psych's HUD layout is kept too: the arrows sit where Psych puts them, and the health icons stay
-- put at the ends of the bar (small, at 0.4 of their size) instead of riding along it.
--
-- Left out for now: the losing-health restart (the usual game over plays instead), the icons'
-- animation (each shows its first frame), the time bar, the 1 second wait before the song starts,
-- and the ADD and MULTIPLY overlays (not used by the original either).

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local BitmapText = require(Funkin.Engine.BitmapText)
local Camera = require(Funkin.Engine.Camera)
local Clock = require(Funkin.Engine.Clock)
local Conductor = require(Funkin.Engine.Conductor)
local Names = require(Funkin.Engine.Names)
local ScreenFx = require(Funkin.Engine.ScreenFx)
local Character = require(script.Parent.Character)

local Ease = Clock.Ease :: any

local GAME_W, GAME_H = 1280, 720
local DIR = "shared/dissonance/"
local RED = Color3.fromRGB(255, 0, 0)

-- FlxBackdrops that repeat sideways: picture, y, scale, speed (pixels a second, to the left)
local BANDS = {
	{ "stages/whiteAcropolis/background4", -200, 1, 1000 },
	{ "stages/whiteAcropolis/optimized_background3", -200, 1, 2000 },
	{ "stages/whiteAcropolis/optimized_background1-2", -400, 1, 3500 },
	{ "stages/whiteAcropolis/optimized_background1-1", -1000, 1, 4000 },
	{ "stages/whiteAcropolis/optimized_ground", 1400, 2, 5000 },
}
-- the snow repeats both ways: picture, scale, speed x, speed y
local SNOW = {
	{ "snow1", 3, 1500, 500 },
	{ "snow2", 2, 1600, 600 },
	{ "snow3", 1, 1700, 700 },
	{ "snow4", 0.5, 1800, 800 },
}
-- Psych's HUD: an arrow's corner at STRUM_X 42 + 50 (the player's half a screen over) and y 50, or
-- 150 up from the bottom with downscroll; the notes land on it corner to corner. The port's notes
-- land 50 right of the line's x and 28.6 below its y (and this style's receptors sit on them), so the
-- line goes where a note's middle (128 x 131) lands in Psych
local PSYCH_STRUM_X = 92 + 128 / 2 - 50
local PSYCH_STRUM_Y, PSYCH_STRUM_Y_DOWN = 50 - 28.6, 720 - 150 - 28.6
-- the animated icons: top-left (950, 590.8) and (200, 590.8) at scale 0.4 of a 310 x 260 frame,
-- bopping to 0.45 every beat and easing back over 0.75 seconds
local ICON_P1_CENTER = Vector2.new(950 + 62, 590.8 + 52)
local ICON_P2_CENTER = Vector2.new(200 + 62, 590.8 + 52)

-- Psych's health bar colours (each character's healthbar_colors): every opponent here is cream
local DAD_BAR = Color3.fromRGB(254, 248, 215)
local PLAYER_BAR = Color3.fromRGB(168, 2, 9)
-- Psych's score line (under the bar, centred) and its rating names, worst first
local HEALTH_BAR_Y = 720 * 0.89
-- where the game's health bar picture sits without downscroll (Hud: GAME_H * 0.9); the icons and the
-- score line keep their distance to it when it moves up
local BAR_BG_Y_UP = 720 * 0.9
-- Psych's timeTxt.y: 19, or FlxG.height - 44 in downscroll
local TIME_DOWN_DY = (720 - 44) - 19
local RATING_NAMES = {
	{ "You Suck!", 0.2 },
	{ "Meh", 0.4 },
	{ "Bad", 0.5 },
	{ "Bruh", 0.6 },
	{ "Meh", 0.69 },
	{ "Nice", 0.7 },
	{ "Good", 0.8 },
	{ "Great", 0.9 },
	{ "Sick!", 1 },
}
-- Psych's time bar: 400 wide, centred, moved to y 10 by the stage script (its text to y 5)
local TIME_BAR_X, TIME_BAR_Y, TIME_BAR_W, TIME_BAR_H = (GAME_W - 400) / 2, 10, 400, 20

-- the part of the world the camera can show (staticCamera at its widest zoom, 0.2)
local VIEW_L, VIEW_T, VIEW_R, VIEW_B = 2460 - 3300, 1050 - 1900, 3260 + 3300, 1550 + 1900

-- onSectionHit's sections, as song times (ms); one section is 3 beats, so they don't line up with beats
local SECTION = {
	[1] = 1283.4,
	[5] = 6417.1,
	[17] = 21818.2,
	[18] = 23101.6,
	[49] = 62887.7,
	[50] = 64171.1,
	[82] = 105722.2,
	[106] = 142543.1,
	[107] = 144091.5,
	[108] = 145424.9,
	[140] = 188091.5,
	[141] = 189424.9,
	[142] = 190758.2,
}

local Dissonance = {}
Dissonance.__index = Dissonance

function Dissonance.wants(play: any): boolean
	return Names.clean(play.stage.id or "") == "whiteAcropolis"
end

local function tiled(parent: Instance, path: string, scale: number, cols: number, rows: number, z: number): { any }
	local out = {}
	for _ = 1, cols * rows do
		local s = Sprite.image(parent, DIR .. path, Color3.new(1, 1, 1), Vector2.new(16, 16))
		s.scaleX, s.scaleY = scale, scale
		s:updateHitbox()
		s.zIndex = z
		table.insert(out, s)
	end
	return out
end

function Dissonance.new(play: any): any
	local self = setmetatable({}, Dissonance) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.skipCountdown = true
	local layer = play.gameLayer

	-- the sky: scroll factor 0, centred on the screen
	local sky = Sprite.image(layer, DIR .. "stages/whiteAcropolis/sky", Color3.new(1, 1, 1), Vector2.new(16, 16))
	sky.scrollX, sky.scrollY = 0, 0
	sky.x = (GAME_W - sky.width) / 2
	sky.y = (GAME_H - sky.height) / 2
	sky.zIndex = 1
	self.sky = sky

	-- the bands: two copies each are enough, every one is wider than the view
	self.bands = {}
	for i, b in BANDS do
		local copies = tiled(layer, b[1], b[3], 2, 1, 1 + i)
		table.insert(self.bands, { sprites = copies, y = b[2], speed = b[4] })
	end
	-- the snow, in front of everyone
	self.snow = {}
	for i, f in SNOW do
		local probe = tiled(layer, f[1], f[2], 1, 1, 0)[1]
		local w, h = math.max(probe.width, 1), math.max(probe.height, 1)
		probe:destroy()
		local cols = math.ceil((VIEW_R - VIEW_L) / w) + 1
		local rows = math.ceil((VIEW_B - VIEW_T) / h) + 1
		local copies = tiled(layer, f[1], f[2], cols, rows, 400 + i)
		table.insert(self.snow, { sprites = copies, cols = cols, rows = rows, w = w, h = h, vx = f[3], vy = f[4] })
	end

	-- the opponents it changes to (addCharacterToList)
	local slots = play.stage.data.characters or {}
	self.dads = { sonic = play.stage:getCharacter("dad") }
	for _, id in { "sonicMAD", "brokenSonic" } do
		local ok, c = pcall(Character.new, layer, id, "dad")
		if ok and c and slots.dad then
			c:placeOnStage(slots.dad)
			c.visible = false
			self.dads[id] = c
		end
	end

	-- the arrows' glow, behind each strumline
	local hud = play.hudLayer
	self.auras = {}
	for i = 1, 2 do
		local a = Sprite.image(hud, DIR .. "arrowAura", Color3.new(0, 0, 0), Vector2.new(504, 134))
		a.scrollX, a.scrollY = 0, 0
		a.zIndex = 1
		table.insert(self.auras, a)
	end

	-- camOther: the black screen, the black band and the two lines of red text
	local other = Instance.new("Frame")
	other.Name = "DissonanceOther"
	other.BackgroundTransparency = 1
	other.Size = UDim2.fromScale(1, 1)
	other.ZIndex = 1
	other.Parent = play.overlayLayer
	self.other = other
	self.camOther = Camera.new()
	local black = Instance.new("Frame")
	black.Name = "Blackscreen"
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BorderSizePixel = 0
	black.ZIndex = 1
	black.Parent = other
	self.blackscreen = black
	local band = Instance.new("Frame")
	band.Name = "BarrierText"
	band.BackgroundColor3 = Color3.new(0, 0, 0)
	band.BorderSizePixel = 0
	band.ZIndex = 2
	band.Parent = other
	self.band = band
	local function label(size: number, z: number): any
		local t = BitmapText.label("vcr-bmp")
		t.TextSize = size
		t.TextColor3 = RED
		t.TextXAlignment = Enum.TextXAlignment.Center
		t.Outline = 2
		t.Instance.ZIndex = z
		t.Parent = other
		return t
	end
	self.intro = label(40, 3)
	self.laughs = label(80, 4)

	-- Psych's score line and time bar, on the HUD
	local function hudLabel(name: string, size: number, outline: number): any
		local t = BitmapText.label("vcr-bmp")
		t.Name = name
		t.TextSize = size
		t.TextColor3 = Color3.new(1, 1, 1)
		t.TextXAlignment = Enum.TextXAlignment.Center
		t.Outline = outline
		t.Instance.ZIndex = 803
		t.Parent = hud
		return t
	end
	self.scoreLine = hudLabel("PsychScore", 20, 1)
	self.timeText = hudLabel("PsychTime", 32, 2)
	local function box(color: Color3, z: number): Frame
		local f = Instance.new("Frame")
		f.BackgroundColor3 = color
		f.BorderSizePixel = 0
		f.ZIndex = z
		f.Parent = hud
		return f
	end
	self.timeBack = box(Color3.new(0, 0, 0), 801)
	self.timeFill = box(Color3.new(1, 1, 1), 802)
	self.gameFlash = ScreenFx.new(play.gameLayer, 5000)
	self.hudFlash = ScreenFx.new(play.hudLayer, 5000)

	self:resetState()
	return self
end

function Dissonance:prefetch()
	Assets.prefetch("Images", DIR .. "arrowAura")
end

function Dissonance:setDad(id: string)
	local stage = self.stage
	local old = stage:getCharacter("dad")
	local new = self.dads[id]
	if not new or new == old then
		return
	end
	new.visible = true
	new.alpha = if old then old.alpha else 1
	if old then
		old.visible = false
		old:render(self.play.camGame)
	end
	stage.characters.dad = new
	new:dance(true)
	if self.play.hud and self.play.hud.setOpponentIcon then
		self.play.hud:setOpponentIcon(id)
	end
	self.dadId = id
end

-- dad.x as the Psych script sets it (the sprite's left edge before its animation offset)
local function setPsychX(c: any, x: number)
	if c then
		c.x = x - c.globalOffsets[1] * c.scale
	end
end

function Dissonance:resetState()
	local play = self.play
	if self.dadId and self.dadId ~= "sonic" then
		self:setDad("sonic")
	end
	self.dadId = "sonic"
	self.shake = 0
	self.lastSection = -1
	self.lastBeat = nil
	self.blackAlpha = 0
	self.bandAlpha = 0
	self.introAlpha = 0
	self.laughAlpha = 0
	self.laughScale = 1
	self.aura2 = 0
	self.camX, self.camY = 2460, 1450
	self.intro.Text = "HERE WE GO."
	self.laughs.Text = "ha"
	for _, t in { self.blackTween, self.laughTween, self.auraTween, self.hudTween, self.zoomTween, self.dadTween } do
		t:cancel()
	end
	self.blackTween, self.laughTween, self.auraTween, self.hudTween, self.zoomTween, self.dadTween =
		nil, nil, nil, nil, nil, nil
	play.hudAlpha = 0
	play.gameLayer.Visible = true
	self:setZoom(0.3, 0)
	local boy = self.stage:getCharacter("boy")
	local dad = self.stage:getCharacter("dad")
	if boy then
		boy.alpha = 1
	end
	if dad then
		dad.alpha = 1
		setPsychX(dad, -1000)
	end
	self.jitter = {}
end

function Dissonance:reset()
	local boy = self.stage:getCharacter("boy")
	if boy and boy.originalX then
		boy.x, boy.y = boy.originalX, boy.originalY
	end
	self:resetState()
	-- onSongStart: the HUD comes in at half
	self.play.hudAlpha = 0.5
	local opp, ply = self.play.opponentStrumline, self.play.playerStrumline
	if opp and ply then
		local y = if opp.y < 360 then PSYCH_STRUM_Y else PSYCH_STRUM_Y_DOWN
		opp:setPosition(PSYCH_STRUM_X, y)
		ply:setPosition(PSYCH_STRUM_X + GAME_W / 2, y)
	end
	self.iconBeatT = 1
end

function Dissonance:setZoom(z: number, seconds: number)
	local play = self.play
	if self.zoomTween then
		self.zoomTween:cancel()
		self.zoomTween = nil
	end
	play.stageZoom = z
	if seconds <= 0 then
		play.currentCameraZoom = z
		return
	end
	self.zoomTween = self.clock:tween(seconds, play.currentCameraZoom, z, Ease.sineOut, function(v)
		play.currentCameraZoom = v
	end)
end

function Dissonance:tweenHud(to: number, seconds: number)
	if self.hudTween then
		self.hudTween:cancel()
	end
	local play = self.play
	self.hudTween = self.clock:tween(seconds, play.hudAlpha or 1, to, nil, function(v)
		play.hudAlpha = v
	end)
end

function Dissonance:tweenBlack(to: number, seconds: number)
	if self.blackTween then
		self.blackTween:cancel()
	end
	self.blackTween = self.clock:tween(seconds, self.blackAlpha, to, nil, function(v)
		self.blackAlpha = v
	end)
end

function Dissonance:sectionHit(sec: number)
	local play = self.play
	if sec == 1 then
		local dad = self.stage:getCharacter("dad")
		if dad then
			local from = dad.x + dad.globalOffsets[1] * dad.scale
			self.dadTween = self.clock:tween(1, from, 1400, Ease.sineInOut, function(v)
				setPsychX(self.stage:getCharacter("dad"), v)
			end)
		end
		play.hudAlpha = 1
	elseif sec == 5 then
		self.auraTween = self.clock:tween(0.5, self.aura2, 1, nil, function(v)
			self.aura2 = v
		end)
	end
	if sec == 17 or sec == 49 then
		if sec == 49 then
			self.intro.Text = "DON'T TEST MY PATIENCE."
			self:setDad("sonicMAD")
			setPsychX(self.stage:getCharacter("dad"), 1400)
			self.introAlpha, self.bandAlpha = 1, 0.5
		end
		self.shake = 3
	elseif sec <= 48 then
		self.shake = 0
		self.introAlpha, self.bandAlpha = 0, 0
	elseif sec == 50 then
		self.introAlpha, self.bandAlpha = 0, 0
	end
	if sec == 82 then
		self:setZoom(0.4, 0.5)
		self:tweenBlack(1, 0.75)
		self:tweenHud(0, 0.75)
	end
	if sec == 106 then
		self:setZoom(0.8, 0)
		self.camX, self.camY = 3260, 1550
		self.intro.Text = "THIS."
		self.introAlpha, self.bandAlpha = 1, 0.5
	elseif sec == 107 then
		self.intro.Text = "THIS ENDS NOW."
	elseif sec == 108 then
		self.introAlpha, self.bandAlpha = 0, 0
		self:setZoom(0.2, 0)
		self.camX, self.camY = 2460, 1050
		play.gameLayer.Visible = true
		self.gameFlash:flash(RED, 0.5, nil, true)
	end
	if sec == 140 then
		self:setZoom(0.25, 0.5)
	elseif sec == 141 then
		self:setZoom(0.3, 0.5)
	end
	if sec == 142 then
		play.gameLayer.Visible = false
		play.hudAlpha = 0
	end
end

function Dissonance:beatHit(beat: number)
	self.iconBeatT = 0
	if (beat >= 72 and beat <= 199) or (beat >= 264 and beat <= 319) or (beat >= 431 and beat <= 558) then
		self.play:handleEvent({ kind = "AddCameraZoom", value = {} })
	end
	if beat == 425 then
		self.intro.Text = "THIS ENDS."
	elseif beat == 429 then
		self.play.gameLayer.Visible = false
	end
end

-- the chart's "" events: the laughs, and "shakeapor" (the black screen before the broken opponent)
function Dissonance:songEvent(e: any)
	if e.kind ~= "DissonanceText" or type(e.value) ~= "table" then
		return
	end
	local kind, text = e.value.kind, e.value.text or ""
	local stage = self.stage
	if kind == "shakeapor" then
		self:setZoom(0.2, 0)
		self.camY = 1050
		local dad, boy = stage:getCharacter("dad"), stage:getCharacter("boy")
		if dad then
			dad.alpha = 0
		end
		if boy then
			boy.alpha = 0
		end
		self.blackAlpha = 0
		self:tweenBlack(1, 1)
		self:setDad("brokenSonic")
		local broken = stage:getCharacter("dad")
		if broken then
			broken.alpha = 0
		end
	elseif kind == "ha" then
		self.laughs.Text = text
		if text == "he" or text == "hu" or text == "HU" or text == "ha" or text == "HA" then
			if self.laughTween then
				self.laughTween:cancel()
			end
			self.laughAlpha = 1
			self.laughTween = self.clock:tween(0.25, 1, 0, nil, function(v)
				self.laughAlpha = v
			end)
		elseif text == "HA!!!" then
			if self.laughTween then
				self.laughTween:cancel()
				self.laughTween = nil
			end
			self.shake = 6
			self.laughAlpha = 1
			self.laughScale = 1.5
		elseif text == "" then
			if self.blackTween then
				self.blackTween:cancel()
				self.blackTween = nil
			end
			self.blackAlpha = 0
			self.play.gameLayer.Visible = true
			if self.hudTween then
				self.hudTween:cancel()
				self.hudTween = nil
			end
			self.play.hudAlpha = 1
			local boy, dad = stage:getCharacter("boy"), stage:getCharacter("dad")
			if boy then
				boy.alpha = 1
				setPsychX(boy, 2900)
			end
			if dad then
				dad.alpha = 1
			end
			self.hudFlash:flash(RED, 0.25, nil, true)
		end
	end
end

function Dissonance:onTime(beat: number, _step: number)
	local last = self.lastBeat
	if last == nil or beat < last or beat - last > 4 then
		last = beat - 1
	end
	for b = last + 1, beat do
		self:beatHit(b)
	end
	self.lastBeat = beat
end

function Dissonance:update(dt: number, songPos: number)
	local play = self.play
	-- the sections reached since the last frame (a restart starts them over)
	for sec, t in SECTION do
		if songPos >= t and sec > self.lastSection then
			self.pendingSections = self.pendingSections or {}
			table.insert(self.pendingSections, sec)
		end
	end
	if self.pendingSections then
		table.sort(self.pendingSections)
		for _, sec in self.pendingSections do
			if sec > self.lastSection then
				self:sectionHit(sec)
				self.lastSection = sec
			end
		end
		self.pendingSections = nil
	end

	-- onUpdatePost: the camera stays on staticCamera
	local cam = play.camGame
	cam:follow(self.camX, self.camY, 1)
	cam:snapToTarget()

	-- the scrolling bands and snow (FlxBackdrop: x = speed * time, wrapped to one tile)
	local t = math.max(songPos, 0) / 1000
	for _, b in self.bands do
		local w = math.max(b.sprites[1].width, 1)
		local x0 = -((b.speed * t) % w)
		for i, s in b.sprites do
			s.x = x0 + (i - 1) * w
			s.y = b.y
		end
	end
	for _, f in self.snow do
		local ox = VIEW_L - ((f.vx * t) % f.w)
		local oy = VIEW_T + ((f.vy * t) % f.h) - f.h
		for i, s in f.sprites do
			local c = (i - 1) % f.cols
			local r = (i - 1) // f.cols
			s.x = ox + c * f.w
			s.y = oy + r * f.h
		end
	end

	-- the opponent's arrows shake; the player's fade in with their glow
	local shake = self.shake
	for line, isPlayer in { [play.opponentStrumline] = false, [play.playerStrumline] = true } do
		for i, s in line.strums do
			local key = (if isPlayer then 10 else 0) + i
			local old = self.jitter[key] or { 0, 0 }
			s.x -= old[1]
			s.y -= old[2]
			local dx, dy = 0, 0
			if not isPlayer and shake > 0 then
				dx, dy = math.random(-shake, shake), math.random(-shake, shake)
			end
			s.x += dx
			s.y += dy
			self.jitter[key] = { dx, dy }
			if isPlayer then
				s.alpha = self.aura2
			end
		end
	end
	-- Psych draws hold trails at 0.6 alpha (Note.multAlpha for sustains)
	for _, line in { play.opponentStrumline, play.playerStrumline } do
		for _, h in line.holdNotes do
			-- trails are reused, so this goes by the note each one is drawing now
			if h.psychAlphaFor ~= h.strumTime then
				h.psychAlphaFor = h.strumTime
				h.alpha *= 0.6
			end
		end
	end
	for i, a in self.auras do
		local line = if i == 1 then play.opponentStrumline else play.playerStrumline
		local first = line.strums[1]
		if first then
			a.x = first.x - (self.jitter[if i == 1 then 1 else 11] or { 0 })[1] - 25
			a.y = first.y - (self.jitter[if i == 1 then 1 else 11] or { 0, 0 })[2]
		end
		a.alpha = if i == 1 then 1 else self.aura2
		if i == 1 and (play.middlescrolled or not play:opponentNotesShown()) then
			-- Options > Middlescroll splits the opponent's arrows to the two sides, faded, so their
			-- glow (one strip behind four arrows in a row) has nothing to sit behind
			a.alpha = 0
		end
	end

	-- the icons stay at the bar's ends, small, bopping on the beat (sineOut from 0.45 back to 0.4)
	local hud = play.hud
	if hud then
		self.iconBeatT = (self.iconBeatT or 1) + dt
		local k = math.clamp(self.iconBeatT / 0.75, 0, 1)
		local scale = 0.45 - 0.05 * math.sin(k * math.pi / 2)
		-- the icons sit by the bar wherever it is (Psych: up top in downscroll, healthBar.y 0.11 x height)
		local dy = hud.healthBarBG.y - BAR_BG_Y_UP
		for icon, c in { [hud.iconP1] = ICON_P1_CENTER, [hud.iconP2] = ICON_P2_CENTER } do
			local center = Vector2.new(c.X, c.Y + dy)
			if icon.bopTween then
				icon.bopTween:cancel()
				icon.bopTween = nil
			end
			icon:setGraphicSize(math.floor(310 * scale))
			icon:updateHitbox()
			icon.x = center.X - icon.width / 2
			icon.y = center.Y - icon.height / 2
			icon.flipX = false
		end
		hud.red.BackgroundColor3 = DAD_BAR
		hud.green.BackgroundColor3 = PLAYER_BAR
		hud.scoreX = -10000 -- Psych's own score line takes its place
		self.scoreLine.Text = self:psychScoreText()
		local length = if play.songAudio then play.songAudio:length() else 0
		self.songPercent = if length > 0 then math.clamp(songPos / length, 0, 1) else 0
		local left = math.max(0, math.floor((length - math.max(songPos, 0)) / 1000))
		self.timeText.Text = string.format("%d:%02d", left // 60, left % 60)
	end

	self.gameFlash:update(dt)
	self.hudFlash:update(dt)
	for _, c in self.dads do
		if c ~= self.stage:getCharacter("dad") and c.visible then
			c.visible = false
		end
	end
end

-- drawn with the stage (camGame)
function Dissonance:render(camera: any)
	self.sky:render(camera)
	for _, b in self.bands do
		for _, s in b.sprites do
			s:render(camera)
		end
	end
	for _, f in self.snow do
		for _, s in f.sprites do
			s:render(camera)
		end
	end
	for _, c in self.dads do
		if c ~= self.stage:getCharacter("dad") then
			c:render(camera)
		end
	end
end

-- drawn with the HUD (camHUD), and camOther over it
-- PlayState.updateScore: "Score: 0 | Misses: 0 | Rating: Sick! (100%) - SFC"
function Dissonance:psychScoreText(): string
	local play = self.play
	local t = play.tallies or {}
	local score = math.floor(play.songScore or 0)
	local misses = t.missed or 0
	local played = (t.sick or 0) + (t.good or 0) + (t.bad or 0) + (t.meh or 0) + misses
	local rating = "?"
	if played > 0 then
		local hit = (t.sick or 0) + (t.good or 0) * 0.67 + (t.bad or 0) * 0.34
		local pct = hit / played
		local name = "Perfect!!"
		if pct < 1 then
			for _, r in RATING_NAMES do
				if pct < r[2] then
					name = r[1]
					break
				end
			end
		end
		local fc = ""
		if (t.sick or 0) > 0 then
			fc = "SFC"
		end
		if (t.good or 0) > 0 then
			fc = "GFC"
		end
		if (t.bad or 0) > 0 or (t.meh or 0) > 0 then
			fc = "FC"
		end
		if misses > 0 and misses < 10 then
			fc = "SDCB"
		elseif misses >= 10 then
			fc = "Clear"
		end
		local shown = math.floor(pct * 10000) / 100
		rating = string.format("%s (%s%%) - %s", name, tostring(shown), fc)
	end
	return string.format("Score: %d | Misses: %d | Rating: %s", score, misses, rating)
end

function Dissonance:renderHud(camera: any)
	local hudAlpha = self.play.hudAlpha or 1
	-- Psych's score line and time bar
	local score = self.scoreLine
	-- Psych: scoreTxt follows the health bar; the time bar goes to the bottom in downscroll
	local hud = self.play.hud
	local dy = if hud then hud.healthBarBG.y - BAR_BG_Y_UP else 0
	Sprite.place(score.Instance, camera, 0, HEALTH_BAR_Y + 36 + dy, GAME_W, 24)
	local timeDy = if dy < 0 then TIME_DOWN_DY else 0
	score.TextTransparency = 1 - hudAlpha
	score.Instance.Visible = hudAlpha > 0
	Sprite.place(self.timeBack, camera, TIME_BAR_X, TIME_BAR_Y + timeDy, TIME_BAR_W, TIME_BAR_H)
	local fillW = (TIME_BAR_W - 6) * (self.songPercent or 0)
	Sprite.place(self.timeFill, camera, TIME_BAR_X + 3, TIME_BAR_Y + 3 + timeDy, fillW, TIME_BAR_H - 6)
	self.timeBack.BackgroundTransparency = 1 - hudAlpha
	self.timeFill.BackgroundTransparency = 1 - hudAlpha
	self.timeBack.Visible = hudAlpha > 0
	self.timeFill.Visible = hudAlpha > 0 and fillW > 0
	local timeText = self.timeText
	Sprite.place(timeText.Instance, camera, 0, 5 + timeDy, GAME_W, 36)
	timeText.TextTransparency = 1 - hudAlpha
	timeText.Instance.Visible = hudAlpha > 0
	for _, a in self.auras do
		local was = a.alpha
		a.alpha = was * hudAlpha
		a:render(camera)
		a.alpha = was
	end
	local other = self.camOther
	Sprite.place(self.blackscreen, other, 0, 0, GAME_W, GAME_H)
	self.blackscreen.BackgroundTransparency = 1 - self.blackAlpha
	self.blackscreen.Visible = self.blackAlpha > 0
	Sprite.place(self.band, other, 0, 500, GAME_W, 40)
	self.band.BackgroundTransparency = 1 - self.bandAlpha
	self.band.Visible = self.bandAlpha > 0
	local intro = self.intro
	Sprite.place(intro.Instance, other, 0, 500, GAME_W, 40)
	intro.TextTransparency = 1 - self.introAlpha
	intro.Instance.Visible = self.introAlpha > 0
	local laughs = self.laughs
	laughs.TextSize = math.floor(80 * self.laughScale)
	Sprite.place(laughs.Instance, other, 0, (GAME_H - 80 * self.laughScale) / 2, GAME_W, 80 * self.laughScale)
	laughs.TextTransparency = 1 - self.laughAlpha
	laughs.Instance.Visible = self.laughAlpha > 0 and laughs.Text ~= ""
	laughs.Instance.Rotation = if self.shake > 0 then math.random(-self.shake, self.shake) else 0
end

function Dissonance:setVisible(on: boolean)
	self.other.Visible = on
end

function Dissonance:destroy()
	self.sky:destroy()
	for _, b in self.bands do
		for _, s in b.sprites do
			s:destroy()
		end
	end
	for _, f in self.snow do
		for _, s in f.sprites do
			s:destroy()
		end
	end
	for _, a in self.auras do
		a:destroy()
	end
	for id, c in self.dads do
		if id ~= "sonic" and c ~= self.stage:getCharacter("dad") then
			c:destroy()
		end
	end
	self.other:Destroy()
	self.scoreLine:Destroy()
	self.timeText:Destroy()
	self.timeBack:Destroy()
	self.timeFill:Destroy()
	self.gameFlash:destroy()
	self.hudFlash:destroy()
end

-- unused hooks
function Dissonance:stepHit(_step: number) end
function Dissonance:playerNoteHit(_n: any) end
function Dissonance:playerNoteMiss(_n: any) end

return Dissonance
