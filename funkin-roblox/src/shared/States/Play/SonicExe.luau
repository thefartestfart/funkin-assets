--!strict
-- VS Sonic.exe 2.5 (V-Slice add-on, mods/sonicexe/scripts), rewritten by hand. Only its own songs use it.
--
--   modules/hud/EXEHud.hxc          the Genesis HUD: "MISSES", "TIME" and "SCORE" with pixel numbers in the
--                                   bottom left, the score line hidden, and the light health bar picture
--                                   (Fatality's Sonic 3 one on its stage)
--   modules/hud/EXEHealthbar.hxc    the health bar takes each side's icon's main colour, and its frame the
--                                   opponent's (tools/make_exe_icon_colors.py works the colours out)
--   modules/EXEIntros.hxc           the song's title card sliding in over black before the countdown (Milk:
--                                   a bouncing circle); a silent countdown for those songs; Sunshine's slow one
--   modules/EXEScripts.hxc          static, the glitch, black bars, and the jumpscares the stages call for
--   modules/EXEOverlays.hxc         plain black (or white) covers the stages fade in and out
--   modules/EXEStrumlines.hxc       middlescroll, swapped and reset arrows
--   notekinds/StaticNote.hxc        a missed static note costs 0.3 health with a burst of static (no miss)
--   notekinds/PhantomNote.hxc       a phantom note hit with anything but a "good" drains health for 7
--                                   seconds and stays; letting it pass costs nothing; the opponent lets them go
--   notekinds/RingNote.hxc          ring notes score nothing, play no animation and ring when hit
--   events/ChangeCharacterHandler   "Change Character" events
--   events/NoteSwapEvent.hxc        the arrows' note style changing mid-song
--   events/StageLights*.hxc         the lights going down in Fight or Flight
--   stages/*.hxc, songs/*.hxc       each song's own moments (see stepHit below)
--   characters/*.hxc                Fleetway floats; Sonic.exe's second form shakes the camera when he sings
--   props/FatalPopup, FearBar       Fatality's error windows (click to close) and Fight or Flight's fear bar
--
-- Left out: the video cutscenes (none in Freeplay by default, and Story Mode cutscenes wait until asked
-- for), the shaders, moving the game window, the ring mechanic's fifth lane (ring notes fall in the four
-- lanes, as with the mod's option off), the medals and the mod's own menus. The mod's wiggle and spin
-- modcharts read an option that doesn't exist ("modcharts"), so they never run in the mod either.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Clock = require(Funkin.Engine.Clock)
local Names = require(Funkin.Engine.Names)
local ScreenFx = require(Funkin.Engine.ScreenFx)
local Preferences = require(Funkin.Engine.Preferences)
local Conductor = require(Funkin.Engine.Conductor)
local Strumline = require(script.Parent.Strumline)
local MobileControls = require(Funkin.Engine.MobileControls)
local BitmapText = require(Funkin.Engine.BitmapText)
local Controls = require(Funkin.Engine.Controls)

local GAME_W, GAME_H = 1280, 720
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local RED = Color3.fromRGB(255, 0, 0)

local Ease = Clock.Ease :: any
local function quadInOut(t: number): number
	if t < 0.5 then
		return 2 * t * t
	end
	t -= 1
	return 1 - 2 * t * t
end
local function bounceOut(t: number): number
	local n1, d1 = 7.5625, 2.75
	if t < 1 / d1 then
		return n1 * t * t
	elseif t < 2 / d1 then
		t -= 1.5 / d1
		return n1 * t * t + 0.75
	elseif t < 2.5 / d1 then
		t -= 2.25 / d1
		return n1 * t * t + 0.9375
	end
	t -= 2.625 / d1
	return n1 * t * t + 0.984375
end

-- every song of the mod (Personel is left out)
local SONGS = {}
for _, id in
	{
		"too-slow",
		"you-cant-run",
		"triple-trouble",
		"final-escape",
		"cycles",
		"endless",
		"milk",
		"faker",
		"black-sun",
		"sunshine",
		"soulless",
		"chaos",
		"prey",
		"fight-or-flight",
		"relax",
		"round-a-bout",
		"spike-trap",
		"fatality",
		"substantial",
		"slaybells",
		"execution",
		"endless-og",
		"milk-og",
		-- Vs Sonic.exe Unofficial (Unofficial.luau): its static, phantom and ring notes, static and jumpscares
		"too-slow-unofficial",
		"you-cant-run-unofficial",
		"triple-trouble-unofficial",
		"final-escape-unofficial",
		"yourself-unofficial",
		"cycles-unofficial",
		"hellbent-unofficial",
		"fate-unofficial",
		"gotta-go-unofficial",
		"godspeed-unofficial",
		"faker-unofficial",
		"black-sun-unofficial",
		"hedge-unofficial",
		"manual-blast-unofficial",
		"hollow-unofficial",
	}
do
	SONGS[id] = true
end

-- EXEIntros.supportedSongs: the songs with a title card
-- stages that make the window 960 x 720 on a computer (EXEWindow.resizeWindow; not on phones):
-- the game keeps its 1280 x 720 screen, shows only the middle 960 and puts the HUD's left-placed
-- parts 160 further right
local FOUR_THREE = { launchbase = true, dancefloor = true }
local INSET_43 = (1280 - 960) / 2

local INTRO_SONGS = {}
for _, id in
	{
		"too-slow",
		"you-cant-run",
		"triple-trouble",
		"endless",
		"endless-og",
		"cycles",
		"execution",
		"faker",
		"black-sun",
		"relax",
		"round-a-bout",
		"spike-trap",
		"prey",
		"fight-or-flight",
		"slaybells",
		"substantial",
	}
do
	INTRO_SONGS[id] = true
end

local P = "shared/"
local STAT = P .. "events/daSTAT"
local GLITCH = P .. "events/P3_Stat"
local JUMP_ANIM = P .. "events/jumpscares/sonicJUMPSCARE"
local HIT_STATIC = P .. "notekinds/staticnote/hitStatic"
-- EXERingMechanic.hxc: the ring receptor (the ring notes' own sheet) and the ring counter
local RING_SHEET = "notekinds/ringnote/ring"
local RING_COUNTER = P .. "notekinds/ringnote/Counter"
local RING_SHIFT = 54 -- noteShiftAmount: left and down move this far left, up and right this far right
local RING_X, RING_Y = -3, 24 -- ringXOffset, ringYOffset
local RING_X_MOBILE, RING_Y_MOBILE = -47.5, -22 -- ringXOffsetMobile, ringYOffsetMobile (added on)
local RING_CONFIRM_X, RING_CONFIRM_Y = -15, -20 -- confirmXOffset, confirmYOffset
local RING_WINDOW_MS = 160 -- how close a ring note has to be for the ring key to take it
-- songs whose script calls EXERingMechanic.useRingMechanic() (the mod's Ring Mechanic option is on by default)
local RING_SONGS = { ["triple-trouble"] = true, ["triple-trouble-unofficial"] = true }
-- Vs Sonic.exe Unofficial's own (noteSkins/ring, tt/Counter): a grey ring receptor, its gold ring notes
local UNOFF_RING_SHEET = "unoff/script/ttring"
local UNOFF_RING_COUNTER = "unoff/script/ttcounter"
local JUMPS = {
	sonic = P .. "events/jumpscares/Sonic",
	tails = P .. "events/jumpscares/Tails",
	knuckles = P .. "events/jumpscares/Knuckles",
	eggman = P .. "events/jumpscares/Eggman",
	shadow = P .. "events/jumpscares/SHADOWTHEFREAKINGHEDGEHOG",
}
local JUMP_SOUNDS = {
	tails = { "exe_TailsScreamLOL", 0.5, 1.5 },
	knuckles = { "exe_KnucklesScreamLOL", 0.5, 1.5 },
	eggman = { "exe_EggmanScreamLOL", 0.5, 1.5 },
	shadow = { "exe_vboom", 0.8, 0.0000001 },
}

local SonicExe = {}
SonicExe.__index = SonicExe

function SonicExe.wants(play: any): boolean
	if play.customVersus then
		return false
	end
	return SONGS[play.songId or ""] == true
end

------------------------------------------------------------------------ small helpers

local function ready(path: string): boolean
	return Assets.hasData("Atlases", path) or Assets.hasData("Images", path)
end

local function findProp(stage: any, name: string): any?
	for _, p in stage.props do
		if p.propName == name then
			return p
		end
	end
	return nil
end

local function image(layer: Instance, path: string, z: number, screen: boolean?): any?
	if not ready(path) then
		return nil
	end
	local s = Sprite.image(layer, path, WHITE, Vector2.new(16, 16), path)
	if screen ~= false then
		s.scrollX, s.scrollY = 0, 0
	end
	s.zIndex = z
	return s
end

local function atlas(layer: Instance, path: string, z: number, screen: boolean?): any?
	if not ready(path) then
		return nil
	end
	local s = Sprite.atlas(layer, path, path)
	if screen ~= false then
		s.scrollX, s.scrollY = 0, 0
	end
	s.zIndex = z
	return s
end

-- FlxRandom with a seed (Park-Miller), so Fatality's error windows land where they do in the mod
local function newRandom(seed: number): any
	local r = { seed = math.clamp(seed, 1, 2147483646) }
	function r.int(lo: number, hi: number): number
		r.seed = (r.seed * 48271) % 2147483647
		return math.floor(lo + r.seed / 2147483647 * (hi - lo + 1))
	end
	return r
end

-- a full-screen sheet (FlxSprite.makeGraphic on camCutscene or camHUD)
local function sheet(layer: Instance, color: Color3, z: number, name: string): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundTransparency = 1
	f.ZIndex = z
	f.Visible = false
	f.Parent = layer
	return f
end

local function setSheet(f: Frame, alpha: number)
	f.BackgroundTransparency = 1 - math.clamp(alpha, 0, 1)
	f.Visible = alpha > 0
end

------------------------------------------------------------------------ setting up

function SonicExe.new(play: any): any
	local self = setmetatable({}, SonicExe) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.song = play.songId
	self.variation = Names.clean(play.variation or "default")
	self.stageId = Names.clean(play.stage.id or "")
	self.game = {} -- sprites on the game camera
	self.hud = {} -- on the HUD camera (fade with it)
	self.over = {} -- on camCutscene (over everything)
	self.overlays = {} -- EXEOverlays, by id
	self.handles = {} -- tweens and timers to stop on a retry
	self.bars43 = {}
	self.gameFx = ScreenFx.new(play.gameLayer, 1999999)
	self.overFx = ScreenFx.new(play.overlayLayer, 1999998)
	self.hudShake = 0
	self.hudShakeTime = 0
	self.inset = if FOUR_THREE[self.stageId] and not MobileControls.isTouchDevice() then INSET_43 else 0
	if self.inset > 0 then
		self:fourThreeBars()
	end

	-- (Sunshine's countdown is slower; the title card songs, Chaos and Milk count down in silence)
	if self.song == "sunshine" then
		play.countdownBpm = 70
	end
	play.countdownVolume = if INTRO_SONGS[self.song]
			or self.song == "chaos"
			or self.song == "milk"
			or self.song == "milk-og"
		then 0
		else 1

	self:setupHud()
	self:setupIntro()
	self:setupNoteKinds()
	self:setupStage()
	return self
end

-- black bars over everything outside the middle 960 (under the pause menu)
function SonicExe:fourThreeBars()
	local play = self.play
	for i, x in { 0, GAME_W - self.inset } do
		local f = Instance.new("Frame")
		f.Name = "FourThreeBar" .. i
		f.BackgroundColor3 = BLACK
		f.BorderSizePixel = 0
		f.Position = UDim2.fromScale(x / GAME_W, 0)
		f.Size = UDim2.fromScale(self.inset / GAME_W, 1)
		f.ZIndex = 2900000
		f.Parent = play.overlayLayer
		table.insert(self.bars43, f)
	end
end

function SonicExe:track(h: any): any
	table.insert(self.handles, h)
	return h
end

function SonicExe:tween(
	obj: any,
	props: { [string]: number },
	secs: number,
	ease: any?,
	onDone: (() -> ())?,
	delay: number?
)
	return self:track(self.clock:tweenProps(obj, props, secs, ease, onDone, delay))
end

function SonicExe:wait(secs: number, fn: () -> ())
	return self:track(self.clock:wait(secs, fn))
end

------------------------------------------------------------------------ the Genesis HUD (EXEHud, EXEHealthbar)

local HUD_LABEL_SCALE, HUD_DIGIT_SCALE = 3.5, 3

-- Vs Sonic.exe Unofficial's own HUD: Psych's health bar (0.89 of the screen down, 0.11 with downscroll)
-- inside a frame for the song (contents/<folder>/images/hud/hud_<name>), each side in its character's
-- healthbar_colors, and "Score: 141,809 | Misses: 0" centred under it
local UNOFFICIAL_FRAME = {
	["too-slow-unofficial"] = "too_slow",
	["you-cant-run-unofficial"] = "too_slow",
	["triple-trouble-unofficial"] = "too_slow",
	["final-escape-unofficial"] = "too_slow",
	["yourself-unofficial"] = "lookalike",
	["cycles-unofficial"] = "lord_x",
	["hellbent-unofficial"] = "lord_x",
	["fate-unofficial"] = "lord_x",
	["gotta-go-unofficial"] = "lord_x",
	["godspeed-unofficial"] = "faker",
	["faker-unofficial"] = "faker",
	["black-sun-unofficial"] = "faker",
	["hedge-unofficial"] = "hedge",
	["manual-blast-unofficial"] = "hedge", -- (its Change HealthBG event swaps in hud_manual_blast)
	["hollow-unofficial"] = "hollow",
}

-- FlxStringUtil.formatMoney(score, false): whole number with commas, as the mod's score line shows it
local function withCommas(n: number): string
	local s = tostring(math.floor(math.abs(n)))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then
		out = out:sub(2)
	end
	return (if n < 0 then "-" else "") .. out
end

-- data/<song>/healthProps.json: how far each icon sits from its end of the bar (player x, y, opponent x, y)
local UNOFFICIAL_ICONS = {
	["black-sun-unofficial"] = { 0, 0, 0, -10 },
	["faker-unofficial"] = { 0, 0, 0, -10 },
	["godspeed-unofficial"] = { 40, 0, -3, -1 },
	["hollow-unofficial"] = { 0, 0, 0, -10 },
	["final-escape-unofficial"] = { 0, 0, 0, -10 },
}

-- custom_events Change HealthBG: another frame picture round the same bar
function SonicExe:swapUnofficialFrame(frameName: string)
	local old = self.unoffFrame
	if not old then
		return
	end
	local ok, data = pcall(function()
		return require(script.Parent.UnofficialColors)
	end)
	local info = ok and type(data) == "table" and data.slots[frameName]
	local frame = image(self.play.hudLayer, "unoff/hud/frame_" .. frameName, 805)
	if not frame or not info then
		if frame then
			frame:destroy()
		end
		return
	end
	local bg = self.play.hud.healthBarBG
	frame.x = (GAME_W - info.w) / 2
	frame.y = bg.y + bg.height / 2 - info.slot
	frame.alpha = old.alpha
	for i, h in self.hud do
		if h == old then
			self.hud[i] = frame
		end
	end
	if self.barFrame == old then
		self.barFrame = frame
	end
	self.unoffFrame = frame
	old:destroy()
end

function SonicExe:setupUnofficialHud(frameName: string)
	if self.unoffHudDone then
		return
	end
	self.unoffHudDone = true
	local play = self.play
	local hud = play.hud
	local down = Preferences.downscroll or play.arrowControls == true
	local bg = hud.healthBarBG
	bg.y = GAME_H * (if down then 0.11 else 0.89)
	hud.barX, hud.barY = bg.x + 4, bg.y + 4
	local ok, data = pcall(function()
		return require(script.Parent.UnofficialColors)
	end)
	if not ok or type(data) ~= "table" then
		data = { bars = {}, slots = {} }
	end
	-- scripts/customhealthbar.lua: the icons stay at the bar's two ends (they don't follow the split)
	local io = UNOFFICIAL_ICONS[self.song] or { 0, 0, 0, 0 }
	hud.fixedIcons = { bg = bg, p1x = io[1], p1y = io[2], p2x = io[3], p2y = io[4] }
	self.unoffFrameName = frameName
	local info = data.slots[frameName]
	local frame = image(play.hudLayer, "unoff/hud/frame_" .. frameName, 805)
	if frame and info then
		frame.x = (GAME_W - info.w) / 2
		frame.y = bg.y + bg.height / 2 - info.slot
		self.unoffFrame = frame
		self.barFrame = frame -- (fades with the bar: a script's hidden bar hides it too)
		table.insert(self.hud, frame)
	end
	local boy, dad = self.stage:getCharacter("boy"), self.stage:getCharacter("dad")
	local g = boy and data.bars[boy.charId]
	local r = dad and data.bars[dad.charId]
	if g then
		hud.green.BackgroundColor3 = g
	end
	if r then
		hud.red.BackgroundColor3 = r
	end
	self.unoffBars = data.bars
	-- Psych's arrows: a lane's corner at 42 + 50 across (the player's half a screen over) and 50 down,
	-- or 150 up from the bottom with downscroll; the port's notes land 50 right of a line's x and 28.6
	-- below its y, so the lines go where a note's middle lands in Psych (as Dissonance does)
	local opp, ply = play.opponentStrumline, play.playerStrumline
	if opp and ply then
		local y = if Preferences.downscroll then 720 - 150 - 28.6 else 50 - 28.6
		local x = 92 + 128 / 2 - 50
		opp:setPosition(x, y)
		if play.middlescrolled then
			ply:setPosition(ply.x, y)
		else
			ply:setPosition(x + GAME_W / 2, y)
		end
	end
	-- Psych's scoreTxt: VCR with a black border, centred, 36 below the bar (as big as in the videos)
	local text = hud.scoreText
	text.TextSize = 22
	text.Outline = 1.25
	text.TextXAlignment = Enum.TextXAlignment.Center
	hud.scoreX, hud.scoreY = GAME_W / 2, bg.y + 36
	-- the ratings: centred across, near the arrows (as the mod's gameplay videos show them), the combo's
	-- digits in a row under them
	local ry = if down then 578 else GAME_H - 578
	hud.ratingCentre = Vector2.new(GAME_W / 2, ry)
	hud.comboRow = { x = GAME_W / 2, y = ry + 74, spacing = 46 }
	if self.song == "triple-trouble-unofficial" then
		-- ringstrum.lua moves the ratings to the top left corner (as the video shows, with downscroll;
		-- without it they go to the bottom left)
		-- (where they appear: the video catches them a little higher, on their way up)
		local ty = if down then 85 else GAME_H - 160
		hud.ratingCentre = Vector2.new(136, ty)
		hud.comboRow = { x = 140, y = ty + 55, spacing = 46 }
	end
	hud.scoreFormat = function(score: number): string
		if hud.scoreOverride then
			return hud.scoreOverride -- (a song script's words in its place: Gotta Go's lyrics)
		end
		local misses = play.tallies and play.tallies.missed or 0
		return "Score: " .. withCommas(score) .. " | Misses: " .. tostring(misses)
	end
end

function SonicExe:setupHud()
	local play = self.play
	local hud = play.hud
	if not hud then
		return
	end
	local unoffFrame = UNOFFICIAL_FRAME[self.song]
	if unoffFrame then
		self:setupUnofficialHud(unoffFrame)
		return
	end
	local launch = self.stageId == "launchbase"
	self.fontStyle = if launch then "sonic3" else "sonic1"
	local ui = P .. "sonicHUD/" .. self.fontStyle .. "/"
	-- (with the phone's arrow buttons along the bottom, the HUD goes up top, as the stock one does)
	local arrows = play.arrowControls == true
	local down = Preferences.downscroll or arrows
	local layer = play.hudLayer

	-- the health bar: 0.88 of the screen down (0.12 with downscroll), centred, then 100 px right, a little
	-- bigger; its frame is the light picture 28 px left and 7 px up of it (Fatality: Sonic 3's, set places)
	local frame =
		image(layer, if launch then P .. "sonicHUD/sonic3/healthbar" else P .. "sonicHUD/healthbar-light", 799)
	if frame then
		local bw, bh = 593, 11 -- the bar inside the base game's picture
		local barX, barY, sx, sy
		if launch then
			barX, barY = 310 + self.inset, if down then 90 else 633
			sx, sy = 0.865, 1.1
			frame.x, frame.y = 303 + self.inset, if down then 87 else 630
			frame.scaleX, frame.scaleY = 1.3, 1.3
		else
			barY = GAME_H * (if down then 0.12 else 0.88)
			barX = (GAME_W - bw) / 2 + 100
			sx, sy = 1.010, 1.2
			frame.x, frame.y = barX - 28, barY - 7
		end
		-- (the bar is drawn scaled about its middle)
		hud.barW, hud.barH = bw * sx, bh * sy
		hud.barX = barX + (bw - hud.barW) / 2
		hud.barY = barY + (bh - hud.barH) / 2
		self.barFrame = frame
		hud.healthBarBG.alpha = 0
		table.insert(self.hud, frame)
	end
	hud.scoreTextAlpha = 0
	self:colourBar()

	-- the words and numbers (pixel art, 3.5 and 3 times their size)
	local x = 20 + self.inset
	local y = if arrows then 135 elseif down then 50 else GAME_H - 160
	local spacing = 50
	local function label(name: string, ly: number): any?
		local s = image(layer, ui .. name, 10000)
		if s then
			s.pixelated = true
			s.x, s.y = x, ly
			s.scaleX, s.scaleY = HUD_LABEL_SCALE, HUD_LABEL_SCALE
			s:updateHitbox()
			table.insert(self.hud, s)
		end
		return s
	end
	if self.song == "fight-or-flight" or self.song == "soulless" then
		self.healthLabel = label("health", y - spacing)
	end
	self.missesLabel = label("misses", y)
	self.timeLabel = label("time", y + spacing)
	self.scoreLabel = label("score", y + spacing * 2)
	self.colon = label("colon", 0)
	if self.colon then
		self.colon.scaleX, self.colon.scaleY = 3, 3
		self.colon:updateHitbox()
	end
	self.digitPath = ui .. "numbers"
	self.digits = { misses = {}, score = {}, time = {}, health = {} }
	self.genAlpha = 1
end

-- EXEHud.createNumberSprite: a 7 x 11 digit from the strip, 3 times bigger
function SonicExe:newDigit(): any?
	if not ready(self.digitPath) then
		return nil
	end
	local s = Sprite.atlas(self.play.hudLayer, self.digitPath, "0")
	for d = 0, 9 do
		s:addByFrameNumbers(tostring(d), { d }, 0, false)
	end
	s:play("0", true)
	s.pixelated = true
	s.scaleX, s.scaleY = HUD_DIGIT_SCALE, HUD_DIGIT_SCALE
	s:updateHitbox()
	s.scrollX, s.scrollY = 0, 0
	s.zIndex = 10000
	table.insert(self.hud, s)
	return s
end

function SonicExe:showNumber(list: { any }, text: string, labelSprite: any?)
	for i = 1, #text do
		if not list[i] then
			list[i] = self:newDigit()
		end
	end
	for i, s in list do
		if s then
			s.visible = labelSprite ~= nil and i <= #text and labelSprite.visible ~= false
			if i <= #text and labelSprite then
				local d = string.sub(text, i, i)
				if s:getCurrentAnimation() ~= d then
					s:play(d, true)
				end
				s.x = labelSprite.x + labelSprite.width + 22 + 22 * (i - 1)
				s.y = labelSprite.y + 2
				s.alpha = labelSprite.alpha
			end
		end
	end
end

function SonicExe:updateHud()
	local play = self.play
	if not self.digits then
		return
	end
	local a = self.genAlpha or 1
	for _, s in { self.missesLabel, self.timeLabel, self.scoreLabel, self.colon, self.healthLabel } do
		if s then
			s.alpha = a
		end
	end
	if self.healthLabel then
		local pct = math.clamp(math.round(play.health / 2 * 100), 0, 100)
		self:showNumber(self.digits.health, tostring(pct), self.healthLabel)
	end
	local misses = play.tallies and play.tallies.missed or 0
	self:showNumber(self.digits.misses, tostring(misses), self.missesLabel)
	self:showNumber(self.digits.score, tostring(math.max(0, math.floor(play.songScore or 0))), self.scoreLabel)
	-- the time: m ss with a colon, counting up
	local t = self.timeLabel
	if t then
		local pos = math.max(0, Conductor.instance.songPosition)
		if self.colon then
			self.colon.x, self.colon.y = t.x + t.width + 44, t.y
		end
		local list = self.digits.time
		for i = 1, 4 do
			if not list[i] then
				list[i] = self:newDigit()
			end
		end
		local vals = {
			math.floor(pos / 600000) % 10,
			math.floor(pos / 60000) % 10,
			math.floor(pos / 10000) % 6,
			math.floor(pos / 1000) % 10,
		}
		local offs = { 22, 22, 28, 27 }
		for i = 1, 4 do
			local s = list[i]
			if s then
				local d = tostring(vals[i])
				if s:getCurrentAnimation() ~= d then
					s:play(d, true)
				end
				s.x = t.x + t.width - 26 + offs[i] * i
				s.y = t.y + 2
				s.alpha = t.alpha
				s.visible = t.visible ~= false
			end
		end
	end
end

-- EXEHealthbar: each side's colour from its icon (the frame takes the opponent's, except on Fatality's stage)
function SonicExe:colourBar()
	local hud = self.play.hud
	if not hud then
		return
	end
	if self.unoffBars then
		local boy, dad = self.stage:getCharacter("boy"), self.stage:getCharacter("dad")
		local g = boy and self.unoffBars[boy.charId]
		local r = dad and self.unoffBars[dad.charId]
		if g and hud.green then
			hud.green.BackgroundColor3 = g
		end
		if r and hud.red then
			hud.red.BackgroundColor3 = r
		end
		return
	end
	local ok, colours = pcall(function()
		return require(Funkin.Data.ExeIconColors)
	end)
	if not ok or type(colours) ~= "table" then
		return
	end
	local boy, dad = self.stage:getCharacter("boy"), self.stage:getCharacter("dad")
	local function colourOf(c: any): Color3?
		local hex = c and colours[c.charId]
		return if hex then Color3.fromHex(hex) else nil
	end
	local g, r = colourOf(boy), colourOf(dad)
	if g and hud.green then
		hud.green.BackgroundColor3 = g
	end
	if r and hud.red then
		hud.red.BackgroundColor3 = r
	end
	if self.barFrame then
		self.barFrame.color = if r and self.stageId ~= "launchbase" then r else WHITE
	end
end

------------------------------------------------------------------------ the title card (EXEIntros)

function SonicExe:setupIntro()
	local layer = self.play.overlayLayer
	if INTRO_SONGS[self.song] or self.song == "milk" or self.song == "milk-og" then
		self.introBlack = sheet(layer, BLACK, 1999900, "ExeIntroBlack")
		self.introCircle = image(layer, P .. "songIntros/" .. self.song .. "/circle", 1999901)
		if self.song ~= "milk" and self.song ~= "milk-og" then
			self.introText = image(layer, P .. "songIntros/" .. self.song .. "/text", 1999902)
		end
		if self.variation == "harder" then
			self.introEncore = image(layer, P .. "songIntros/encore", 1999903)
		end
		for _, s in { self.introCircle, self.introText, self.introEncore } do
			s.visible = false
			table.insert(self.over, s)
		end
	end
end

function SonicExe:startIntro()
	local black = self.introBlack
	if not black then
		return
	end
	self.blackAlpha = 1
	setSheet(black, 1)
	local function slide(s: any?, props: { [string]: number }, fadeBlack: boolean?)
		if not s then
			return
		end
		s.alpha = 1
		s.visible = true
		self:tween(s, props, 1.5, Ease.quadOut, function()
			self:tween(s, { alpha = 0 }, 1, Ease.quadOut)
			if fadeBlack then
				self:fadeBlack(0, 1)
			end
		end)
	end
	if self.song == "milk" or self.song == "milk-og" then
		local c = self.introCircle
		if not c then
			return
		end
		c.x = (GAME_W - c.width) / 2 + 40
		c.y = (GAME_H - c.height) / 2
		c.alpha = 0
		c.scaleX, c.scaleY = 0, 0
		c.visible = true
		self:wait(0.5, function()
			c.alpha = 1
			Audio.playOnce("exe_flatBONK", 1)
			self:tween(c, { scaleX = 1, scaleY = 1 }, 0.5, bounceOut, function()
				self:tween(c, { alpha = 0 }, 0.2, Ease.quadOut, function()
					self:fadeBlack(0, 0.3)
				end, 1.5)
			end)
		end)
		return
	end
	if self.introCircle then
		self.introCircle.x = GAME_W
		self.introCircle.y = 0
		slide(self.introCircle, { x = (GAME_W - self.introCircle.width) / 2 })
	end
	if self.introText then
		self.introText.x = -self.introText.width
		self.introText.y = 0
		slide(self.introText, { x = (GAME_W - self.introText.width) / 2 }, true)
	end
	if self.introEncore then
		self.introEncore.x = 0
		self.introEncore.y = GAME_H
		slide(self.introEncore, { y = (GAME_H - self.introEncore.height) / 2 })
	end
end

function SonicExe:fadeBlack(to: number, secs: number)
	local box = { a = self.blackAlpha or 1 }
	self:tween(box, { a = to }, secs, Ease.quadOut)
	self.blackBox = box
end

------------------------------------------------------------------------ note kinds

-- the static, phantom and ring notes' own looks (their NoteKind noteStyleIds). The strumlines are made
-- after the song scripts, so this runs again from prefetch once they exist.
function SonicExe:applyNoteKinds()
	local play = self.play
	local p, o = play.playerStrumline, play.opponentStrumline
	if self.kindsSet or not (p and o) then
		return
	end
	self.kindsSet = true
	for _, line in { p, o } do
		line:setKindStyle("staticnote", { style = "staticnote", offsetX = 40.3, lowPriority = true })
		line:setKindStyle("phantomnote", { style = "phantomnote", lowPriority = true })
		line:setKindStyle("ringnote", { style = "ringnote", lowPriority = true })
	end
end

function SonicExe:setupNoteKinds()
	local play = self.play
	self:applyNoteKinds()
	-- the static that bursts over the screen when a static note is missed
	local s = atlas(play.hudLayer, HIT_STATIC, 10000)
	if s then
		s:addByPrefix("flash", "staticANIMATION000", 30, false)
		s.x, s.y = -100, -100
		s.scaleX, s.scaleY = 1.25, 1.25
		s.alpha = 0
		s.onFinish = function()
			s.alpha = 0
		end
		self.hitStatic = s
		table.insert(self.hud, s)
	end
	self.phantomRate = 0.01
end

-- PhantomNote.onNoteHit: a hit that isn't "good" is no hit; it starts (or speeds up) a 7 second drain
function SonicExe:cancelsHit(n: any, rating: string): boolean
	local kind = n.noteData and n.noteData.kind
	if kind ~= "phantomnote" or rating == "good" then
		return false
	end
	self.phantomRate += 0.06
	if not self.draining then
		self.draining = true
		self.drainTick = 0
		self.drainLeft = 7
	end
	return true
end

-- the opponent lets phantom notes go by
function SonicExe:letsOpponentNoteGo(n: any): boolean
	return n.noteData and n.noteData.kind == "phantomnote" or false
end

-- StaticNote, PhantomNote and RingNote cancel their misses (a static note's costs health instead)
function SonicExe:cancelsMiss(n: any): boolean
	local kind = n.noteData and n.noteData.kind
	-- EXERingMechanic.onNoteMiss: a ring saves any miss but a ring note's or a phantom note's (a static
	-- note still costs its health)
	local saved = false
	local r = self.ring
	if r and kind ~= "ringnote" and kind ~= "phantomnote" and r.count > 0 then
		r.count -= 1
		self:updateRingDisplay()
		saved = true
	end
	if kind == "staticnote" then
		local play = self.play
		play.health -= 0.3
		local s = self.hitStatic
		if s then
			s.alpha = 1
			s:play("flash", true)
		end
		Audio.playOnce("exe_hitStatic1", 1)
		return true
	elseif kind == "phantomnote" then
		local t = self.play.tallies
		if t then
			t.totalNotes -= 1
		end
		return true
	elseif kind == "ringnote" then
		return true
	end
	return saved
end

function SonicExe:playerNoteHit(n: any)
	local kind = n.noteData and n.noteData.kind
	if kind == "ringnote" then
		Audio.playOnce("exe_Ring", 1)
		-- EXERingMechanic.onNoteHit: one more ring
		if self.ring then
			self.ring.count += 1
			self:updateRingDisplay()
		end
	end
	if self.fear then
		self.fear.percent -= 0.0004 * (self.lastDt or 1 / 60) * 60
		self.fear.percent = math.max(self.fear.percent, 0)
	end
end

function SonicExe:playerNoteMiss(_n: any)
	if self.fear and self.fear.percent < 1 then
		self.fear.percent += 0.025
	end
end

function SonicExe:ghostMiss()
	if self.fear and self.fear.percent < 1 then
		self.fear.percent += 0.015
	end
end

-- ring notes play no animation and score nothing
function SonicExe:noteKindSilent(kind: string?): boolean
	return kind == "ringnote"
end

------------------------------------------------------------------------ EXERingMechanic

-- initializeRing: left and down move left and up and right move right to make room in the middle for
-- the ring receptor, which the ring key (space) presses. Ring notes come down onto it; each one taken
-- adds a ring, and a ring is spent to save a miss, a ghost miss or a dropped hold, or to turn a bad or
-- meh into a good.
function SonicExe:setupRing()
	local play = self.play
	local line = play.playerStrumline
	if self.ring or play.customVersus or not RING_SONGS[self.song] or not line or not ready(RING_SHEET) then
		return
	end
	-- (the mod's mobile sizes and offsets go with the phone's arrow buttons, its mobile layout; with
	-- the tiles the arrows stand as on a computer)
	local mobile = play.arrowControls == true
	local r = { count = 0, keys = {}, mobile = mobile, touch = MobileControls.isTouchDevice() }
	self.ring = r
	-- setupRingStrum: the four receptors (and their notes, holds, covers and splashes) move apart
	local offs = {}
	for d = 0, 3 do
		offs[d] = { x = if d < 2 then -RING_SHIFT else RING_SHIFT, y = 0 }
	end
	line.laneOffsets = offs
	line.splashesFollowLanes = true
	-- createRingSprite: 0.7 big (1.0 on a phone), drawn under the player's receptors
	local unoff = self.song == "triple-trouble-unofficial"
	r.unoff = unoff
	local strum = Sprite.atlas(play.hudLayer, if unoff then UNOFF_RING_SHEET else RING_SHEET, "RingStrum")
	if unoff then
		strum:addByPrefix("static", "arrowRING", 24, false)
		strum:addByPrefix("pressed", "note circle", 24, false)
		strum:addByPrefix("confirm", "ring confirm", 18, false)
	else
		strum:addByPrefix("static", "arrowSPACE0000", 24, true)
		strum:addByPrefix("pressed", "space press000", 24, false)
		strum:addByPrefix("confirm", "space confirm000", 24, false)
	end
	strum:play("static", true)
	local sc = if mobile then 1.0 else 0.7
	strum.scaleX, strum.scaleY = sc, sc
	strum:updateHitbox()
	strum.scrollX, strum.scrollY = 0, 0
	strum.zIndex = 5
	r.strum = strum
	-- the Strumline Background takes the ring receptor in too, like a fifth key
	line.extraKeys = { strum }
	-- alignIncomingNotes: the ring notes ride the middle of the ring receptor
	local ks = line.kindStyles and line.kindStyles.ringnote
	if ks then
		ks.centerX = Strumline.NOTE_SPACING * 2 + RING_X + (if mobile then RING_X_MOBILE else 0)
		if line.laneX then
			ks.centerX = (line:laneCenterX(1) + line:laneCenterX(2)) / 2 - line.x + RING_X
		end
		-- (their scale follows the ring receptor's)
		ks.styleData = table.clone(ks.styleData)
		ks.styleData.note = table.clone(ks.styleData.note)
		ks.styleData.note.scale = sc
		if unoff then
			ks.styleData.note.atlas = UNOFF_RING_SHEET
			ks.styleData.note.prefixes = { "purple0000", "blue0000", "green0000", "red0000" }
		end
	end
	-- createRingDisplay: the counter in the bottom right, the number in EurostileTBla, 60 px, gold with
	-- an orange outline
	local counter = image(play.hudLayer, if unoff then UNOFF_RING_COUNTER else RING_COUNTER, 10000)
	if counter and unoff then
		counter.scaleX, counter.scaleY = 0.67, 0.67
		counter:updateHitbox()
	end
	-- (with the phone's arrow buttons it goes up top, left of the pause button)
	local cx, cy = GAME_W - 180, GAME_H - 120
	if play.songId and string.find(play.songId, "%-unofficial") then
		-- (Vs Sonic.exe Unofficial's ringstrum.lua: 40 from the right edge, 10 from the bottom, or from
		-- the top with downscroll; its Counter at 0.67 is 119 by 93)
		cx = GAME_W - 119 - 40
		cy = if Preferences.downscroll then 10 else GAME_H - 93 - 10
	end
	if mobile then
		cx, cy = GAME_W - 320, 24
	end
	if counter then
		counter.x, counter.y = cx, cy
		r.counter = counter
	end
	local text = BitmapText.label("eurostile")
	text.Name = "RingCount"
	text.BackgroundTransparency = 1
	text.TextColor3 = Color3.fromRGB(255, 204, 51)
	text.TextSize = 60
	text.Outline = 3
	text.OutlineColor = Color3.fromRGB(204, 102, 0)
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.ZIndex = 10001
	local zoom = Instance.new("UIScale")
	zoom.Parent = text.Instance
	text.Parent = play.hudLayer
	r.text, r.zoom = text, zoom
	r.textX, r.textY = cx + 74, cy - 6
	self:updateRingDisplay()
	self:updateRingPosition()
end

function SonicExe:updateRingDisplay()
	local r = self.ring
	if r and r.text then
		r.text.Text = tostring(r.count)
	end
end

-- updateRingPosition: the middle of the player's strumline (4 lanes wide), 24 below its top
function SonicExe:updateRingPosition()
	local r = self.ring
	local line = self.play.playerStrumline
	local s = r.strum
	s.x = line.x + Strumline.NOTE_SPACING * 2 - s.width / 2 + RING_X + (if r.mobile then RING_X_MOBILE else 0)
	if line.laneX then
		-- the arrow buttons' lanes stand apart: the ring goes between the middle two
		local mid = (line:laneCenterX(1) + line:laneCenterX(2)) / 2
		s.x = mid - s.width / 2 + RING_X
	end
	s.y = line.y + RING_Y + (if r.mobile then RING_Y_MOBILE else 0)
	if r.touch then
		-- the whole column under the ring receptor, top to bottom, so a thumb finds it as easily as
		-- a lane (the receptor alone is a small target at the edge of a phone screen)
		MobileControls.setRingZone({ x = s.x, y = 0, w = s.width, h = GAME_H })
	end
end

-- updateRingOffsets: centerOffsets, then the confirm animation's own nudge
function SonicExe:playRing(name: string)
	local s = self.ring.strum
	s:play(name, true)
	s.offsetX = (s.frameWidth - s.width) * 0.5
	s.offsetY = (s.frameHeight - s.height) * 0.5
	if self.ring.unoff then
		-- (ringstrum.lua's offsets, 22.5 plus 20 for confirm, come to its glow sitting 11 right and down)
		if name == "confirm" then
			s.offsetX -= 11
			s.offsetY -= 11
		end
	elseif name == "confirm" then
		s.offsetX += RING_CONFIRM_X
		s.offsetY += RING_CONFIRM_Y
	end
end

function SonicExe:ringHeld(): boolean
	local r = self.ring
	return r ~= nil and next(r.keys) ~= nil
end

-- handleInput: the ring key presses the receptor and takes the first ring note within 160 ms
function SonicExe:ringKey(down: boolean, key: any, time: number)
	local r = self.ring
	if not r then
		return
	end
	if down then
		r.keys[key] = true
		self:playRing("pressed")
		local play = self.play
		local line = play.playerStrumline
		local songPos = Conductor.instance.songPosition
		for _, n in table.clone(line.notes) do
			if
				n.alive
				and not n.hasBeenHit
				and n.noteData
				and n.noteData.kind == "ringnote"
				and math.abs(n.strumTime - songPos) <= RING_WINDOW_MS
			then
				play:goodNoteHit(n, time)
				line:playStatic(n.direction)
				self:playRing("confirm")
				break
			end
		end
	else
		r.keys[key] = nil
		-- (any ring key let go shows the receptor at rest, as FlxG.keys.anyJustReleased does)
		self:playRing("static")
	end
end

function SonicExe:updateRing(dt: number)
	local r = self.ring
	if not r then
		return
	end
	-- (a key let go during the pause sends no release here, so the held keys follow the real ones)
	if next(r.keys) ~= nil and not Controls.pressed("NOTE_RING") then
		table.clear(r.keys)
		self:playRing("static")
	end
	r.strum:update(dt)
	self:updateRingPosition()
	if not self:ringHeld() and r.strum:getCurrentAnimation() == "confirm" and r.strum.finished then
		self:playRing("static")
	end
end

function SonicExe:renderRing(camera: any, alpha: number)
	local r = self.ring
	if not r or r.hidden then
		return
	end
	local s = r.strum
	local keep = s.alpha
	s.alpha = keep * alpha
	s:render(camera)
	s.alpha = keep
	if r.counter then
		local k = r.counter.alpha
		r.counter.alpha = k * alpha
		r.counter:render(camera)
		r.counter.alpha = k
	end
	local text = r.text
	Sprite.place(text, camera, r.textX, r.textY, 0, 0)
	r.zoom.Scale = if camera and camera.zoom then camera.zoom else 1
	if r.textAlpha ~= alpha then
		r.textAlpha = alpha
		text.TextTransparency = 1 - alpha
		text.Visible = alpha > 0
	end
end

-- RingNote with the ring mechanic on: a lane key alone doesn't take a ring note (the hit is cancelled)
function SonicExe:takesPlayerNote(n: any): boolean
	if not self.ring then
		return false
	end
	local kind = n.noteData and n.noteData.kind
	return kind == "ringnote" and not self:ringHeld()
end

-- onNoteHit: with a ring to spend, a bad or meh on any other note counts as a good
function SonicExe:adjustJudgement(n: any, rating: string): string
	local r = self.ring
	local kind = n.noteData and n.noteData.kind
	if r and r.count > 0 and kind ~= "ringnote" and (rating == "bad" or rating == "meh") then
		r.count -= 1
		self:updateRingDisplay()
		return "good"
	end
	return rating
end

-- onNoteGhostMiss: a ring takes the ghost miss
function SonicExe:cancelsGhostMiss(_direction: number): boolean
	local r = self.ring
	if r and r.count > 0 then
		r.count -= 1
		self:updateRingDisplay()
		return true
	end
	return false
end

-- onNoteHoldDrop: a ring takes the drop (not a phantom note's)
function SonicExe:cancelsHoldDrop(h: any): boolean
	local r = self.ring
	local note = h.noteData or h.note
	local kind = note and (note.kind or (note.noteData and note.noteData.kind))
	if r and kind ~= "phantomnote" and r.count > 0 then
		r.count -= 1
		self:updateRingDisplay()
		return true
	end
	return false
end

------------------------------------------------------------------------ EXEScripts

function SonicExe:triggerStatic(onTop: boolean?, alpha: number?, randomAlpha: boolean?, looped: boolean?)
	if alpha == nil then
		alpha = 0.3
	end
	if randomAlpha == nil then
		randomAlpha = true
	end
	local s = self.stat
	local layer = if onTop then self.play.overlayLayer else self.play.hudLayer
	if not s or self.statOnTop ~= (onTop == true) then
		if s then
			s:destroy()
			table.remove(self.hud, table.find(self.hud, s) or 0)
			table.remove(self.over, table.find(self.over, s) or 0)
		end
		s = atlas(layer, STAT, if onTop then 1999950 else 5000)
		if not s then
			return
		end
		s:addByPrefix("static", "staticFLASH", 30, false)
		s:addByPrefix("loop", "staticFLASH", 30, true)
		-- setGraphicSize(FlxG.width, FlxG.height), centred
		s:setGraphicSize(GAME_W, GAME_H)
		s:updateHitbox()
		s:screenCenter()
		s.alpha = if randomAlpha then 0.1 + math.random() * 0.4 else alpha :: number
		s.onFinish = function(name: string)
			if name == "static" then
				s.visible = false
			end
		end
		self.stat = s
		self.statOnTop = onTop == true
		table.insert(if onTop then self.over else self.hud, s)
	end
	s.visible = true
	s:play(if looped then "loop" else "static", true)
	local buzz = Audio.playOnce("exe_staticBUZZ", 0.6)
	if looped and buzz then
		buzz.Looped = true
		self.buzz = buzz
	end
end

function SonicExe:stopStatic()
	if self.stat then
		self.stat.visible = false
	end
	if self.buzz then
		self.buzz:Stop()
		self.buzz = nil
	end
end

-- the glitch over the scene (Triple Trouble's changes)
function SonicExe:glitch()
	local g = self.glitchSprite
	if not g then
		-- EXEScripts adds it to PlayState itself, after the stage, so it covers the characters too
		-- (its zIndex 20 only counts among other things added that way)
		g = atlas(self.play.gameLayer, GLITCH, 100000, false)
		if not g then
			return
		end
		g.x, g.y = -600, -200
		g.scaleX, g.scaleY = 5.5, 5.5
		g:addByPrefix("busk", "Phase3Static instance 1", 34, false)
		g.onFinish = function()
			g.visible = false
		end
		self.glitchSprite = g
		table.insert(self.game, g)
	end
	g.visible = true
	g:play("busk", true)
end

-- the black bars (size px), hiding the HUD (or just its bar and numbers, and moving the arrows in)
function SonicExe:cinematics(size: number, secs: number, how: string, hideHud: boolean, keepStrums: boolean)
	local play = self.play
	local bars = self.bars
	if not bars then
		bars = {
			top = sheet(play.overlayLayer, BLACK, 1999800, "ExeBarTop"),
			bottom = sheet(play.overlayLayer, BLACK, 1999800, "ExeBarBottom"),
		}
		self.bars = bars
	end
	bars.size = size
	bars.alpha = bars.alpha or 0
	bars.offset = bars.offset or 0 -- how far the bars are slid out (0: in place)
	if how == "fade" then
		bars.offset = 0
		self:tween(bars, { alpha = 1 }, secs)
	elseif how == "slide" then
		bars.alpha = 1
		bars.offset = size
		self:tween(bars, { offset = 0 }, secs, Ease.quadOut)
	else
		bars.alpha, bars.offset = 1, 0
	end
	if hideHud then
		if how == "instant" then
			play.hudAlpha = 0
		else
			self:tween(play, { hudAlpha = 0 }, secs)
		end
		if self.strumsMoved then
			self:moveStrums(-self.strumsMoved, secs, how)
			self.strumsMoved = nil
		end
	else
		self:hudParts(0, if how == "instant" then 0 else secs)
		if keepStrums then
			local offset = (if Preferences.downscroll then -1 else 1) * (size - 30)
			self:moveStrums(offset - (self.strumsMoved or 0), secs, how)
			self.strumsMoved = offset
		elseif self.strumsMoved then
			self:moveStrums(-self.strumsMoved, secs, how)
			self.strumsMoved = nil
		end
	end
end

function SonicExe:disableCinematics(secs: number, how: string)
	local play = self.play
	local bars = self.bars
	if not bars then
		return
	end
	if how == "fade" then
		self:tween(bars, { alpha = 0 }, secs)
	elseif how == "slide" then
		self:tween(bars, { offset = bars.size }, secs, Ease.quadIn, function()
			bars.alpha = 0
		end)
	else
		bars.alpha = 0
	end
	if how == "instant" then
		play.hudAlpha = 1
	else
		self:tween(play, { hudAlpha = 1 }, secs)
	end
	self:hudParts(1, if how == "instant" then 0 else secs)
	if self.strumsMoved then
		self:moveStrums(-self.strumsMoved, secs, how, Ease.quadIn)
		self.strumsMoved = nil
	end
end

-- tweenHUD: the health bar, icons, score and the Genesis numbers
function SonicExe:hudParts(a: number, secs: number)
	local hud = self.play.hud
	if not hud then
		return
	end
	if secs <= 0 then
		hud.barAlpha = a
		self.genAlpha = a
		return
	end
	hud.barAlpha = hud.barAlpha or 1
	self:tween(hud, { barAlpha = a }, secs)
	self:tween(self, { genAlpha = a }, secs)
end

function SonicExe:moveStrums(dy: number, secs: number, how: string, ease: any?)
	for _, line in { self.play.playerStrumline, self.play.opponentStrumline } do
		if line then
			if how == "instant" or secs <= 0 then
				line:setPosition(line.x, line.y + dy)
			else
				local box = { y = line.y }
				local target = line.y + dy
				self:tween(box, { y = target }, secs, ease or Ease.quadOut)
				self:track(self.clock:tween(secs, 0, 1, nil, function()
					line:setPosition(line.x, box.y)
				end))
			end
		end
	end
end

function SonicExe:jumpscare(kind: string)
	local layer = self.play.overlayLayer
	if not self.jumpBlack then
		self.jumpBlack = sheet(layer, BLACK, 1999960, "ExeJumpBlack")
		self.jumpBlackBox = { a = 0 }
	end
	self.jumps = self.jumps or {}
	local s = self.jumps[kind]
	if not s and JUMPS[kind] then
		s = image(layer, JUMPS[kind], 1999961)
		if s then
			s:screenCenter()
			s.visible = false
			self.jumps[kind] = s
			table.insert(self.over, s)
		end
	end
	local box = self.jumpBlackBox
	if kind == "sonic" then
		if s then
			s.visible = true
			s.alpha = 1
		end
		box.a = 1
		self:wait(0.3, function()
			if s then
				s.visible = false
			end
			box.a = 0
		end)
		Audio.playOnce("exe_sppok", 1)
		return
	end
	local info = JUMP_SOUNDS[kind]
	if not info then
		return
	end
	if s then
		s.visible = true
		s.alpha = 1
		self:tween(s, { alpha = 0 }, 0.7)
	end
	local snd = Audio.playOnce(info[1], info[2])
	if snd then
		self:track(self.clock:tween(2, info[2], 0, nil, function(v)
			snd.Volume = v
		end))
	end
	box.a = 1
	self:tween(box, { a = 0 }, info[3])
end

-- the animated Sonic jumpscare (sonicSPOOK)
function SonicExe:animatedJumpscare()
	local s = self.jumpAnim
	if not s then
		s = atlas(self.play.overlayLayer, JUMP_ANIM, 1999962)
		if not s then
			return
		end
		s.x, s.y = 150, 115
		s:addByPrefix("spook", "sonicSPOOK", 24, false)
		s.onFinish = function()
			s.visible = false
		end
		self.jumpAnim = s
		table.insert(self.over, s)
	end
	s.visible = true
	s:play("spook", true)
	Audio.playOnce("exe_datOneSound", 1)
	local snd = Audio.playOnce("exe_jumpscare25", 0.7)
	if snd then
		self:track(self.clock:tween(2.3, 0.7, 0, nil, function(v)
			snd.Volume = v
		end))
	end
end

------------------------------------------------------------------------ EXEOverlays

-- createOverlay(id, camera, zIndex, alpha, size, colour, fade): on camCutscene it covers the screen; with
-- no camera it sits in the scene (the game camera), size times the screen, at its zIndex there
function SonicExe:overlay(
	id: number,
	onTop: boolean,
	z: number,
	alpha: number,
	size: number,
	color: Color3?,
	fade: number?
)
	local old = self.overlays[id]
	if old then
		old.dead = true
		if old.sprite then
			old.sprite.visible = false
		end
		if old.frame then
			old.frame.Visible = false
		end
	end
	local o: any = { a = 0 }
	if onTop then
		o.frame = sheet(self.play.overlayLayer, color or BLACK, 1999000 + z, "ExeOverlay" .. id)
	else
		local s = Sprite.solid(self.play.gameLayer, color or BLACK, GAME_W, GAME_H, "ExeOverlay" .. id)
		s.scaleX, s.scaleY = size, size
		s.zIndex = z
		o.sprite = s
		table.insert(self.game, s)
	end
	if (fade or 0) > 0.001 then
		self:tween(o, { a = alpha }, fade :: number)
	else
		o.a = alpha
	end
	self.overlays[id] = o
	return o
end

function SonicExe:overlayAlpha(id: number, alpha: number, fade: number?)
	local o = self.overlays[id]
	if not o then
		return
	end
	if (fade or 0) > 0.001 then
		self:tween(o, { a = alpha }, fade :: number)
	else
		o.a = alpha
	end
end

function SonicExe:removeOverlay(id: number, fade: number?)
	local o = self.overlays[id]
	if not o then
		return
	end
	self.overlays[id] = nil
	local function gone()
		o.dead = true
		if o.frame then
			o.frame.Visible = false
		end
		if o.sprite then
			o.sprite.visible = false
		end
	end
	if (fade or 0) > 0.001 then
		self:tween(o, { a = 0 }, fade :: number, nil, gone)
	else
		gone()
	end
end

function SonicExe:clearOverlays()
	for id in self.overlays do
		self:removeOverlay(id)
	end
end

------------------------------------------------------------------------ EXEStrumlines

function SonicExe:strumDefaults()
	local play = self.play
	if not self.defaults then
		local p, o = play.playerStrumline, play.opponentStrumline
		self.defaults = { px = p.x, py = p.y, ox = o.x, oy = o.y }
	end
	return self.defaults
end

function SonicExe:middlescroll()
	local play = self.play
	local p = play.playerStrumline
	self:strumDefaults()
	if not play.middlescrolled then
		p:setPosition(GAME_W / 1.5 - p.x / 1.5, p.y)
	end
	play.opponentStrumline.hidden = true
end

function SonicExe:resetStrums(which: string)
	local play = self.play
	local d = self:strumDefaults()
	local p, o = play.playerStrumline, play.opponentStrumline
	if play.middlescrolled then
		-- Options > Middlescroll: the arrows stay where middlescroll put them; only what the
		-- reset shows again comes back
		if which == "player" or which == "both" or which == "playerX" or which == "bothX" then
			p.hidden = false
			play.playerStrumAlpha = 1
		end
		if which == "opponent" or which == "both" or which == "opponentX" or which == "bothX" then
			o.hidden = false
			play.opponentStrumAlpha = 1
		end
		return
	end
	if which == "player" or which == "both" then
		p:setPosition(d.px, d.py)
		p.hidden = false
		play.playerStrumAlpha = 1
	elseif which == "playerX" or which == "bothX" then
		p:setPosition(d.px, p.y)
		p.hidden = false
		play.playerStrumAlpha = 1
	end
	if which == "opponent" or which == "both" then
		o:setPosition(d.ox, d.oy)
		o.hidden = false
		play.opponentStrumAlpha = 1
	elseif which == "opponentX" or which == "bothX" then
		o:setPosition(d.ox, o.y)
		o.hidden = false
		play.opponentStrumAlpha = 1
	end
end

function SonicExe:swapStrums()
	local d = self:strumDefaults()
	local play = self.play
	if play.middlescrolled then
		-- with Options > Middlescroll on, your arrows stay in the middle when the song swaps sides
		return
	end
	play.playerStrumline:setPosition(d.ox, d.oy)
	play.opponentStrumline:setPosition(d.px, d.py)
end

------------------------------------------------------------------------ NoteSwapEvent

function SonicExe:swapStyle(which: string, styleId: string)
	local play = self.play
	local lines = {}
	if which == "playerStrumline" or which == "both" then
		table.insert(lines, play.playerStrumline)
	end
	if which == "opponentStrumline" or which == "both" then
		table.insert(lines, play.opponentStrumline)
	end
	for _, line in lines do
		if line and line.setNoteStyle then
			line:setNoteStyle(Names.clean(styleId))
		end
	end
	if (which == "playerStrumline" or which == "both") and play.setPopupStyle then
		play:setPopupStyle(Names.clean(styleId))
	end
	self.styleSwapped = true
end

------------------------------------------------------------------------ the stages

local function propOf(self: any, name: string): any?
	return findProp(self.stage, name)
end

function SonicExe:setupStage()
	local play = self.play
	local id = self.stageId
	local layer = play.overlayLayer
	if id == "hillAct2" or id == "finalZoneHarder" then
		-- (finalZoneErect.hxc puts its vignette at zIndex 1000, over the 500 overlay of step 2335)
		local s = image(
			layer,
			P .. (if id == "hillAct2" then "RedVG" else "RedderVG"),
			if id == "hillAct2" then 1999100 else 2000000
		)
		if s then
			s:setGraphicSize(GAME_W, GAME_H)
			s:updateHitbox()
			s.alpha = 0
			self.redVignette = s
			table.insert(self.over, s)
		end
	end
	if id == "majinForest" then
		local s = image(layer, P .. "BlueVG", 1999100)
		if s then
			s:setGraphicSize(GAME_W, GAME_H)
			s:updateHitbox()
			s:screenCenter()
			s.alpha = 0
			self.blueVignette = s
			table.insert(self.over, s)
		end
		self.counts = {}
		for i, n in { "three", "two", "one", "gofun" } do
			local c = image(layer, P .. "events/majin-count/" .. n, 1999101)
			if c then
				c.x = (GAME_W - c.width) / 2
				c.visible = false
				c.alpha = 0
				table.insert(self.over, c)
			end
			self.counts[i] = c
		end
	elseif id == "dancefloor" then
		local hudL = play.hudLayer
		local sunker = atlas(hudL, P .. "events/sunky/sunker", 10000)
		if sunker then
			sunker.x, sunker.y = 420, 250
			sunker:addByPrefix("idle", "sunker", 24, true)
			sunker:play("idle", true)
			sunker.scaleX, sunker.scaleY = 4, 4
			sunker.alpha = 0
			table.insert(self.hud, sunker)
		end
		self.sunker = sunker
		local function pic(name: string, x: number, y: number, z: number): any?
			local s = image(hudL, P .. "events/sunky/" .. name, z)
			if s then
				s.x, s.y = x, y
				s.alpha = 0
				table.insert(self.hud, s)
			end
			return s
		end
		self.cereal = pic("cereal", -700, 0, 10000)
		self.munch1 = pic("sunkyMunch", 350, -700, 10000)
		self.munch2 = pic("sunkyMunch", -500, -700, 10000)
		self.sunkage = pic("sunkage", -190, 0, 2)
	elseif id == "dancefloorOG" then
		local s = image(play.gameLayer, P .. "events/sunky/SpingeBinge", 201, false)
		if s then
			s.x, s.y = 475, -310
			s.alpha = 0
			self.sbob = s
			table.insert(self.game, s)
		end
	elseif id == "emeraldChamber" then
		local q = atlas(layer, P .. "events/spacebar_icon", 1999500)
		if q then
			q.x, q.y = 500, 80
			q:addByPrefix("idle", "spacebar00", 24, false)
			q.scaleX, q.scaleY = 0.45, 0.45
			q.alpha = 0
			q:updateHitbox()
			self.quickTime = q
			table.insert(self.over, q)
		end
		self.cutscenePlayed = false
		-- Chaos's dodge listens for space and for a tap on the button (it never listened before,
		-- so the dodge couldn't be done)
		self:connectClicks()
	elseif id == "stardustSpeedway" then
		self:setupStardust()
	elseif id == "launchbase" then
		local s = atlas(play.hudLayer, P .. "statix", 9000)
		if s then
			s:addByPrefix("static", "statixx", 44, false)
			s.scaleX, s.scaleY = 5.5, 5.5
			s.visible = false
			s.onFinish = function()
				s.visible = false
			end
			self.statix = s
			table.insert(self.hud, s)
		end
		self.popups = {}
		self.random = newRandom(666)
		self:connectClicks()
	elseif id == "eggLab" then
		self:setupFear()
	elseif id == "finalZoneHarder" then
		self:setupFinalZone()
	elseif id == "marbleZone" and self.song == "round-a-bout" then
		self:setupSarah()
	end
	-- the characters' colour shaders (AdjustColorShader), worked out as tints:
	-- spotlightX.hxc brightness -40 on both; finalZoneErect.hxc the player brightness -23 hue 12
	-- contrast 7 (his legs too), the opponent brightness -10 hue -10 contrast 15
	local tints = if id == "spotlightX"
		then { boy = Color3.fromRGB(215, 215, 215), dad = Color3.fromRGB(215, 215, 215) }
		elseif id == "finalZoneHarder" then {
			boy = Color3.fromRGB(228, 230, 220),
			dad = Color3.fromRGB(240, 236, 246),
		}
		else nil
	if tints then
		self.tints = tints
		for slot, t in tints do
			local c = self.stage:getCharacter(slot)
			if c then
				c.shaderTint = t
			end
		end
		for _, l in { self.legs1, self.legs3 } do
			l.color = tints.boy
		end
	end
	-- the stage's props the script hides, moves or lights up later
	if id == "spotlightX" then
		local sky = propOf(self, "sky")
		if sky then
			sky.alpha = 0
		end
	end
end

------------------------------------------------------------------------ Prey: the endless road

function SonicExe:setupStardust()
	local play = self.play
	for _, name in { "Background", "Floor" } do
		local p = propOf(self, name)
		if p then
			p.visible = false
		end
	end
	self.bgSpeed = 2500
	self.backdrops = {}
	local function backdrop(path: string, y: number, z: number, speedMul: number)
		local copies = {}
		for i = 1, 3 do
			local s = image(play.gameLayer, path, z, false)
			if not s then
				return
			end
			s.y = y
			table.insert(copies, s)
			table.insert(self.game, s)
		end
		table.insert(self.backdrops, { copies = copies, x = 0, mul = speedMul })
	end
	backdrop(P .. "stages/stardustSpeedway/stardustBg", -1820, -2, 0.5)
	backdrop(P .. "stages/stardustSpeedway/stardustFloor", -2185, 301, 1)
	local function sheetSprite(path: string, prefix: string, x: number, y: number, z: number): any?
		local s = atlas(play.gameLayer, path, z, false)
		if s then
			s.x, s.y = x, y
			s:addByPrefix("idle", prefix, 24, true)
			s:play("idle", true)
			s.pixelated = true
			s.scaleX, s.scaleY = 6, 6
			table.insert(self.game, s)
		end
		return s
	end
	self.sonicRunning = sheetSprite(P .. "characters/running_sonic_sheet", "sonic idle", 540, -170, 200)
	if self.sonicRunning then
		self.sonicRunning.alpha = 0
	end
	self.furnaceFlying = sheetSprite(P .. "characters/Furnace_sheet", "Furnace idle", -1000, 300, 20)
	local g = image(play.gameLayer, P .. "stages/stardustSpeedway/extra/furnace_gotcha", 20, false)
	if g then
		g.x, g.y = 4000, -140
		g.scaleX, g.scaleY = 6, 6
		g.pixelated = true
		g.flipX = true
		self.furnaceGotcha = g
		table.insert(self.game, g)
	end
end

function SonicExe:updateBackdrops(dt: number)
	for _, b in self.backdrops or {} do
		local copies = b.copies
		local w = copies[1].width
		if w > 0 then
			b.x = (b.x - self.bgSpeed * b.mul * dt) % w
			local cam = self.play.camGame
			local left = cam.scrollX - (cam.scrollX % w) + b.x - w
			for i, s in copies do
				s.x = left + (i - 1) * w
			end
		end
	end
end

------------------------------------------------------------------------ Fight or Flight: the fear bar

function SonicExe:setupFear()
	local hudL = self.play.hudLayer
	local bar = image(hudL, P .. "events/fearbar/fearbar", 1002)
	if not bar then
		return
	end
	bar.x, bar.y = GAME_W - 100, 100
	bar.scaleX, bar.scaleY = 0.82, 1.1
	local bg = image(hudL, P .. "events/fearbar/fearbarBG", 1000)
	if bg then
		bg.x, bg.y = bar.x, bar.y
		bg.scaleX, bg.scaleY = 0.82, 1.1
		table.insert(self.hud, bg)
	end
	table.insert(self.hud, bar)
	local fill = Sprite.solid(hudL, RED, 40, 1, "FearFill")
	fill.scrollX, fill.scrollY = 0, 0
	fill.zIndex = 1001
	fill.offsetY = 10
	fill.scaleX = 0.65
	table.insert(self.hud, fill)
	self.fear = { percent = 0.01, bar = bar, fill = fill }
end

function SonicExe:updateFear(dt: number)
	local f = self.fear
	if not f then
		return
	end
	if f.percent < 1 then
		f.percent += 0.000015 * dt * 60
	end
	f.percent = math.clamp(f.percent, 0, 1)
	if f.percent >= 1 then
		self.play.health = 0
	end
	local maxH = 280
	local h = math.max(1, math.floor(maxH * f.percent))
	local fill = f.fill
	-- (makeGraphic(40, h) every frame, so its scale stays about its own middle)
	fill.frameWidth, fill.frameHeight = 40, h
	fill.width, fill.height = 40, h
	fill:centerOrigin()
	fill.x = f.bar.x + 15
	fill.y = f.bar.y + 20 + (maxH - h)
end

------------------------------------------------------------------------ Round-a-bout: Sarah

function SonicExe:setupSarah()
	local ok, Character = pcall(function()
		return require(script.Parent.Character)
	end)
	if not ok then
		return
	end
	local c = Character.new(self.play.gameLayer, "Sarah", "dad")
	if not c then
		return
	end
	c.x, c.y = -1010, -980
	c.alpha = 0
	c.visible = false
	c:playAnimation("idle", true)
	self.sarah = c
	self.lastDadAnim = ""
end

------------------------------------------------------------------------ Final Escape

function SonicExe:setupFinalZone()
	local play = self.play
	local layer = play.overlayLayer
	local function overPic(path: string, z: number): any?
		local s = image(layer, path, z)
		if s then
			s.visible = false
			table.insert(self.over, s)
		end
		return s
	end
	self.feCircle = overPic(P .. "songIntros/circle-default", 2002002)
	self.feText = overPic(P .. "songIntros/text-default", 2002002)
	local sj = overPic(P .. "events/jumpscares/Sonic", 1999303)
	if sj then
		sj:screenCenter()
		self.feJump = sj
	end
	-- the mod's zIndex 3001 sits over its black overlay at 3000 (overlays are 1999000 + their zIndex)
	local g = atlas(layer, P .. "events/xenoAnims/getaway", 2002001)
	if g then
		g.x, g.y = -150, -300
		g:addByPrefix("go", "no", 24, false)
		g.scaleX, g.scaleY = 0.7, 0.7
		g.alpha = 0
		table.insert(self.over, g)
		self.getaway = g
	end
	local function legs(path: string, prefix: string, scale: number, z: number): any?
		local s = atlas(play.gameLayer, path, z, false)
		if s then
			s.x, s.y = -150, 350
			s:addByPrefix("idle", prefix, 24, true)
			s:play("idle", true)
			s.scaleX, s.scaleY = scale, scale
			s.visible = false
			table.insert(self.game, s)
		end
		return s
	end
	self.legs1 = legs(P .. "characters/hisleg", "leg", 1, 2000)
	self.legs3 = legs(P .. "characters/hisleg3", "run legs000", 1.2, 299)
	self.floatOn = true
	self.noteShake = true
	self.vignetteOn = true
end

------------------------------------------------------------------------ Fatality: error windows

function SonicExe:connectClicks()
	local UIS = game:GetService("UserInputService")
	self.clickConn = UIS.InputBegan:Connect(function(input: InputObject)
		local t = input.UserInputType
		if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then
			return
		end
		local screen = self.play.gameLayer:FindFirstAncestor("Screen") :: GuiObject?
		if not screen then
			return
		end
		-- a click's Position and the screen's AbsolutePosition both leave out Roblox's top bar, so
		-- they are compared as they are (adding the top bar's height put every click that much lower)
		local p = Vector2.new(input.Position.X, input.Position.Y)
		local ap, as = screen.AbsolutePosition, screen.AbsoluteSize
		if as.X <= 0 or as.Y <= 0 then
			return
		end
		local x, y = (p.X - ap.X) / as.X * GAME_W, (p.Y - ap.Y) / as.Y * GAME_H
		self:screenTap(x, y)
	end)
	-- Chaos's quick-time button: space (or the gamepad's Y) as well as a tap
	self.keyConn = UIS.InputBegan:Connect(function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonY then
			self:quickTimePress()
		end
	end)
end

function SonicExe:screenTap(x: number, y: number)
	-- the newest window whose close button is under the tap closes
	local list = self.popups or {}
	for i = #list, 1, -1 do
		local pop = list[i]
		local d = pop.detector
		if not pop.closing and x >= d.x and x <= d.x + d.w and y >= d.y and y <= d.y + d.h then
			self:closePopup(pop)
			return
		end
	end
	-- emeraldChamber.hxc: a tap on the space button counts as pressing space
	local q = self.quickTime
	if q and self.inQT then
		local w = (q.width and q.width > 0) and q.width or 200
		local h = (q.height and q.height > 0) and q.height or 200
		local pad = 30 -- a little room around it, for a finger
		if x >= q.x - pad and x <= q.x + w + pad and y >= q.y - pad and y <= q.y + h + pad then
			self:quickTimePress()
		end
	end
end

function SonicExe:quickTimePress()
	if self.inQT then
		self.inQT = false
		if self.quickTime then
			self.quickTime.alpha = 0
		end
	end
end

function SonicExe:popup(kind: number)
	local scale = 1.75
	local limited = true
	if kind == 2 then
		scale *= 1.2
		limited = false
	elseif kind == 3 then
		scale *= 1.5
		limited = false
	end
	local s = atlas(self.play.overlayLayer, P .. "events/fatalpopups/error_popups", 1999400 + #self.popups)
	if not s then
		return
	end
	s:addByPrefix("a", "idle", 24, false)
	s:play("a", true)
	s.pixelated = true
	s:setGraphicSize(math.floor(s.width * scale))
	s:updateHitbox()
	local pop = { sprite = s, limited = limited }
	-- FlxRandom(666): where it lands
	local x = self.random.int(0, math.floor(GAME_W - 2 * self.inset - s.width)) + self.inset
	local y = self.random.int(0, math.floor(GAME_H - s.height))
	s.x, s.y = x, y
	pop.detector = { x = x + (88 + 34) * scale, y = y + (75 + 46) * scale, w = 32 * scale, h = 16 * scale }
	if limited then
		local count = 0
		for _, p in self.popups do
			if p.limited and not p.closing then
				count += 1
			end
		end
		-- FatalPopup's limit of ten: the oldest closes
		local over = count - 10
		for _, p in self.popups do
			if over < 0 then
				break
			end
			if p.limited and not p.closing then
				self:closePopup(p)
				over -= 1
			end
		end
	end
	table.insert(self.popups, pop)
	table.insert(self.over, s)
end

function SonicExe:closePopup(pop: any)
	if pop.closing then
		return
	end
	pop.closing = true
	local s = pop.sprite
	-- the window's opening, played backwards
	local anim = s.animations and s.animations["a"]
	local frames = anim and anim.frames or {}
	local backwards = {}
	for i = #frames, 1, -1 do
		table.insert(backwards, frames[i])
	end
	if #backwards > 0 then
		s.animations["close"] = { name = "close", fps = 24, looped = false, frames = backwards }
		s.onFinish = function(name: string)
			if name == "close" then
				pop.dead = true
				s.visible = false
			end
		end
		s:play("close", true)
	else
		pop.dead = true
		s.visible = false
	end
	local i = table.find(self.popups, pop)
	if i then
		table.remove(self.popups, i)
	end
end

function SonicExe:clearPopups()
	for _, p in table.clone(self.popups or {}) do
		self:closePopup(p)
	end
end

------------------------------------------------------------------------ hooks

function SonicExe:prefetch()
	-- (the HUD is made after the stage scripts, so the Genesis HUD is set up here, once it exists)
	if not self.digits then
		self:setupHud()
	end
	-- (4:3) the opponent's notes sit 160 further right too; the player's stay centred
	self:applyNoteKinds()
	self:setupRing()
	if self.inset > 0 and not self.shifted43 and self.play.opponentStrumline then
		self.shifted43 = true
		local o = self.play.opponentStrumline
		o:setPosition(o.x + self.inset, o.y)
	end
	for _, k in { STAT, JUMP_ANIM, HIT_STATIC } do
		Assets.prefetch("Atlases", k)
	end
	-- Triple Trouble's glitch over the scene, made the first time it comes
	if self.stageId == "hillAct3" then
		Assets.prefetch("Atlases", GLITCH)
	end
	if self.ring then
		Assets.prefetch("Images", if self.ring.unoff then UNOFF_RING_COUNTER else RING_COUNTER)
	end
	for _, k in JUMPS do
		Assets.prefetch("Images", k)
	end
	for _, k in
		{
			"exe_staticBUZZ",
			"exe_sppok",
			"exe_datOneSound",
			"exe_jumpscare25",
			"exe_TailsScreamLOL",
			"exe_KnucklesScreamLOL",
			"exe_EggmanScreamLOL",
			"exe_vboom",
			"exe_flatBONK",
			"exe_hitStatic1",
			"exe_Ring",
		}
	do
		Assets.prefetch("Sounds", k)
	end
end

function SonicExe:reset()
	local play = self.play
	for _, h in self.handles do
		h:cancel()
	end
	self.handles = {}
	self.lastStep, self.lastBeat = nil, nil
	self:stopStatic()
	-- (onSongRetry: the black bars go, the HUD comes back)
	if self.bars then
		self.bars.alpha = 0
	end
	play.hudAlpha = 1
	self.genAlpha = 1
	if play.hud then
		play.hud.barAlpha = 1
	end
	self.strumsMoved = nil
	self:clearOverlays()
	self.draining = false
	self.phantomRate = 0.01
	-- (onSongRetry: the rings start from none again)
	if self.ring then
		self.ring.count = 0
		table.clear(self.ring.keys)
		self:updateRingDisplay()
		self:playRing("static")
	end
	self.qtWindow = false
	self.inQT = false
	self.startedAt = nil
	self.countdownSkipped = false
	if self.defaults then
		self:resetStrums("both")
	end
	-- the arrows' own note style comes back (NoteSwapEvent's onSongRetry)
	if self.styleSwapped then
		local id = play.noteStyle and play.noteStyle.id
		if id then
			for _, line in { play.playerStrumline, play.opponentStrumline } do
				if line and line.setNoteStyle then
					line:setNoteStyle(id)
				end
			end
			if play.setPopupStyle then
				play:setPopupStyle(id)
			end
		end
		self.styleSwapped = false
	end
	self:colourBar()
	if self.fear then
		self.fear.percent = 0.01
	end
	self:clearPopups()
	-- black for the title card (EXEIntros, onCountdownStart)
	self.blackAlpha = 0
	self.blackBox = nil
	self.introPlayed = false
	self:resetStage()
end

-- the countdown begins (onCountdownStart)
function SonicExe:countdownStart()
	local play = self.play
	local song = self.song
	self:strumDefaults()
	if INTRO_SONGS[song] or song == "milk" or song == "milk-og" then
		self:startIntro()
	end
	if song == "soulless" or song == "fight-or-flight" then
		self:middlescroll()
	end
	if song == "black-sun" then
		play.opponentStrumline.hidden = true
		-- the user asked for exe higher, as in the Black Sun video (the mod's own position left him low)
		local dad = self.stage:getCharacter("dad")
		if dad and dad.charId == "exefaker" then
			-- the camera keeps its point, so he sits higher on the screen too
			dad.y -= 110
			if dad.focusSet then
				dad:focusSet()
			end
		end
	end
	if song == "fatality" then
		self:swapStyle("opponentStrumline", "fatalOpponent")
		self.styleSwapped = true
	end
	local id = self.stageId
	if id == "launchbase" then
		local d = self.defaults
		play.playerStrumline:setPosition(GAME_W / 2 + 24, play.playerStrumline.y)
		play.opponentStrumline:setPosition(24 + self.inset, play.opponentStrumline.y)
		d.px, d.ox = GAME_W / 2 + 24, 24 + self.inset
	elseif id == "dancefloor" then
		play.playerStrumline:setPosition(play.playerStrumline.x - 20, play.playerStrumline.y)
		play.opponentStrumline:setPosition(play.opponentStrumline.x - 35, play.opponentStrumline.y)
	elseif id == "eggLab" then
		if play.hud then
			play.hud.barAlpha = 0
		end
		self.hideBar = true
	elseif id == "darkness" then
		if play.hud then
			play.hud.barAlpha = 0
		end
		play.hudAlpha = 0
		local boy, dad = self.stage:getCharacter("boy"), self.stage:getCharacter("dad")
		if boy then
			boy.alpha = 0
		end
		if dad then
			dad.alpha = 0
		end
	elseif id == "finalZoneHarder" then
		play.hudAlpha = 0
		play.opponentStrumline.hidden = true
	elseif id == "stardustSpeedway" and song == "prey" then
		play.hudAlpha = 0
		local dad = self.stage:getCharacter("dad")
		if dad then
			-- (the camera point moves with him, as Funkin's characters carry it along)
			dad.x = -1200
		end
		self:overlay(0, false, 100, 1, 10, BLACK, 0.01)
		if self.sonicRunning then
			self.sonicRunning.alpha = 0
			self.sonicRunning.visible = true
			self:tween(self.sonicRunning, { alpha = 1 }, 16)
		end
	end
end

-- Chaos's opening (emeraldChamber.hxc): holds the countdown on the first try
function SonicExe:holdsStart(_dt: number): boolean
	if self.stageId ~= "emeraldChamber" then
		return false
	end
	if self.cutsceneDone then
		return false
	end
	if not self.cutsceneStarted then
		self.cutsceneStarted = true
		self:chamberCutscene()
	end
	return true
end

function SonicExe:chamberCutscene()
	local play = self.play
	local chamber = propOf(self, "Chamber")
	local e1, e2 = propOf(self, "ChamberRainEmerald"), propOf(self, "ChamberRainEmerald2")
	local floor = propOf(self, "ChamberFloor")
	local dad = self.stage:getCharacter("dad")
	if dad then
		-- (the camera point moves with him, as Funkin's characters carry it along: when he rises
		-- back to -800 it ends up next to him again)
		dad.x += 30
		dad.y = 1000
		dad.visible = false
	end
	play.hudAlpha = 0
	play:tweenCameraTo(-50, 100, 0)
	Audio.playOnce("exe_robot", 1)
	self:zoomTo(1.1, 1, quadInOut)
	self.gameFx:flash(RED, 1, nil, true)
	self:wait(2, function()
		Audio.playOnce("exe_sonic", 1)
		if chamber then
			chamber:play("wowSonic", true)
		end
		self:wait(3, function()
			self:zoomTo(0.7, 0.3, quadInOut)
			Audio.playOnce("exe_beam", 1)
			play.camGame:shake(0.03, 0.3)
			if e1 then
				e1.zIndex = -4
			end
			if e2 then
				e2.zIndex = -3
			end
			if floor then
				floor:play("yellow", true)
			end
			self:wait(1, function()
				self.cutsceneDone = true
				self:tween(play, { hudAlpha = 1 }, 0.5)
				self:wait(1.85, function()
					if dad then
						dad.visible = true
						self:tween(dad, { y = -800 }, 0.6, Ease.expoOut)
						self:tween(dad, { x = dad.x - 100 }, 1.3)
					end
					play:tweenCameraTo(-100, -300, 0.5, quadInOut)
				end)
			end)
		end)
	end)
end

function SonicExe:zoomTo(z: number, secs: number, ease: any)
	local play = self.play
	local box = { z = play.currentCameraZoom or play.stageZoom or 1 }
	self:tween(box, { z = z }, secs, ease)
	self:track(self.clock:tween(secs, 0, 1, nil, function()
		play.stageZoom = box.z
		play.currentCameraZoom = box.z
	end))
end

-- the stage's props, characters and pieces as the song started (onSongRetry)
function SonicExe:resetStage()
	local play = self.play
	local id = self.stageId
	if id == "hillAct2" then
		local gh = propOf(self, "GreenHill")
		if gh then
			gh.zIndex = gh.baseZ or gh.zIndex
			gh.baseZ = gh.zIndex
		end
		self.redOn = false
	elseif id == "hillAct3" then
		self:p3Area("glitchBG")
	elseif id == "emeraldChamber" then
		if self.cutsceneDone then
			local floor = propOf(self, "ChamberFloor")
			local chamber = propOf(self, "Chamber")
			local e1, e2 = propOf(self, "ChamberRainEmerald"), propOf(self, "ChamberRainEmerald2")
			if floor then
				floor:play("yellow", true)
			end
			if chamber then
				chamber:play("normal", true)
			end
			if e1 then
				e1.zIndex = -4
			end
			if e2 then
				e2.zIndex = -3
			end
		end
		if self.quickTime then
			self.quickTime.alpha = 0
		end
	elseif id == "stardustSpeedway" then
		self.bgSpeed = 2500
		for _, b in self.backdrops or {} do
			b.x = 0
		end
		if self.furnaceFlying then
			self.furnaceFlying.x, self.furnaceFlying.y = -1000, 300
		end
		if self.furnaceGotcha then
			self.furnaceGotcha.x, self.furnaceGotcha.y = 4000, -140
		end
		if self.sonicRunning then
			self.sonicRunning.alpha = 0
		end
		local dad = self.stage:getCharacter("dad")
		if dad then
			dad.angle = 0
		end
	elseif id == "spotlightX" then
		local floor, sky = propOf(self, "floor"), propOf(self, "sky")
		if floor then
			floor.alpha = 1
		end
		if sky then
			sky.alpha = 0
		end
		self.floating = false
	elseif id == "spotlight" then
		local bg = propOf(self, "Background")
		if bg then
			bg.alpha = 1
		end
	elseif id == "launchbase" then
		local z = self.fatalZ
		if z then
			for p, v in z do
				p.zIndex = v
			end
		end
	elseif id == "finalZoneHarder" then
		for _, s in { self.legs1, self.legs3, self.feJump, self.getaway } do
			s.visible = false
		end
		if self.redVignette then
			self.redVignette.alpha = 0
		end
		self.floatOn = true
		self.noteShake = true
		self.floatT = 0
		local z = self.feZ
		if z then
			for p, v in z do
				p.zIndex = v
			end
		end
		for _, s in { self.feCircle, self.feText } do
			s.visible = false
			s.alpha = 1
		end
	elseif id == "marbleZone" and self.sarah then
		self.sarah.alpha = 0
		self.sarah.visible = false
	elseif id == "dancefloorOG" and self.sbob then
		self.sbob.alpha = 0
	end
	if self.counts then
		for _, c in self.counts do
			c.visible = false
		end
	end
	-- the characters back where the stage put them (Stage.resetStage), shown and upright
	self.home = self.home or {}
	for _, c in self.stage.characters do
		local h = self.home[c]
		if not h then
			self.home[c] = { x = c.x, y = c.y, fx = c.cameraFocusX, fy = c.cameraFocusY, z = c.zIndex }
		else
			c.x, c.y = h.x, h.y
			c.cameraFocusX, c.cameraFocusY = h.fx, h.fy
			c.zIndex = h.z
			if c.focusSet then
				c:focusSet()
			end
		end
		self.clock:cancelTweensOf(c)
		c.alpha = 1
		c.angle = 0
		c.visible = true
		c.color = WHITE
	end
	self.lightsOn = false
	for i = 0, 4 do
		local w = propOf(self, "lights" .. i)
		if w then
			w.visible = true
		end
	end
	for _, p in self.stage.props do
		if p.color ~= WHITE and self.stageId == "eggLab" then
			p.color = WHITE
		end
	end
end

-- hillAct3.switchStageArea
function SonicExe:p3Area(area: string)
	local stats, glitchBg = propOf(self, "p3_Stats"), propOf(self, "p3_Glitch")
	if area == "xenoBG" then
		if stats then
			stats.zIndex = 4
		end
		if glitchBg then
			glitchBg.zIndex = 1
		end
	else
		if stats then
			stats.zIndex = 1
		end
		if glitchBg then
			glitchBg.zIndex = 4
		end
	end
end

local function flashFor(self: any, color: Color3, secs: number?, onTop: boolean?, force: boolean?)
	if Preferences.flashingLights == false then
		return
	end
	local fx = if onTop then self.overFx else self.gameFx
	fx:flash(color, secs or 1, nil, force)
end

function SonicExe:vignette(s: any?, a: number)
	if not s then
		return
	end
	self:tween(s, { alpha = a }, 0.75, quadInOut, function()
		self:tween(s, { alpha = 0 }, 0.75, quadInOut)
	end)
end

function SonicExe:stepHit(step: number)
	local play = self.play
	local id = self.stageId
	local song = self.song
	local v = self.variation
	local beat = math.floor(step / 4)
	local dad = self.stage:getCharacter("dad")
	local boy = self.stage:getCharacter("boy")

	if id == "hill" then
		if beat == 10 or beat % 35 == 0 then
			self:triggerStatic()
		end
		if v == "default" then
			if step == 761 then
				flashFor(self, RED)
			elseif step == 1166 then
				self:cinematics(100, 1, "slide", true, false)
			elseif step == 1190 then
				self:jumpscare("sonic")
			elseif step == 1261 then
				self:disableCinematics(1, "slide")
			elseif step == 1472 then
				self:animatedJumpscare()
			elseif step == 1649 then
				play.camGame:shake(0.015, 3.325)
			end
		elseif v == "harder" then
			if step == 385 then
				self:overlayAlpha(0, 1)
				flashFor(self, WHITE, 1, true, true)
			elseif step == 398 then
				self:removeOverlay(0)
				flashFor(self, RED)
			elseif step == 837 then
				self:cinematics(100, 1, "slide", true, false)
			elseif step == 863 then
				self:jumpscare("sonic")
			elseif step == 934 then
				self:disableCinematics(1, "slide")
			elseif step == 1129 or step == 1279 then
				flashFor(self, WHITE, 1, true, true)
			elseif step == 1217 then
				flashFor(self, RED, 1, true, true)
			elseif step == 1303 then
				self:animatedJumpscare()
			end
		end
	elseif id == "hillAct2" then
		if beat == 2 or beat % 35 == 0 then
			self:triggerStatic()
		end
		if step >= 79 and step % 16 == 0 and self.redOn then
			self:vignette(self.redVignette, 0.5)
		end
		local gh = propOf(self, "GreenHill")
		local function area(green: boolean)
			if gh then
				gh.baseZ = gh.baseZ or gh.zIndex
				gh.zIndex = if green then 2 else -50
			end
		end
		if v == "default" then
			if step == 79 then
				self.redOn = true
			elseif step == 128 or step == 328 then
				flashFor(self, RED)
			elseif step == 149 then
				self:jumpscare("sonic")
			elseif step == 527 then
				self:triggerStatic(true, 1, false)
				area(true)
				self.redOn = false
			elseif step == 783 then
				self:triggerStatic(true, 1, false)
				area(false)
				self.redOn = true
			end
		elseif v == "harder" then
			if step == 80 then
				self.redOn = true
			elseif step == 128 or step == 328 or step == 1216 then
				flashFor(self, RED)
			elseif step == 149 then
				self:jumpscare("sonic")
			elseif step == 528 then
				self.redOn = false
				self:triggerStatic(true, 1, false)
				area(true)
			elseif step == 529 and dad then
				-- Funkin's characters carry their camera point along when they move (BaseCharacter
				-- set_x / set_y), so the point follows the move and then shifts by the script's amount
				dad.x += 720
				dad.y += 900
				dad:followFocus()
				dad.cameraFocusX -= 350
				dad.cameraFocusY -= 200
				-- in the original the camera is already on Sonic's new spot when the pixel part
				-- starts (video, 0:56), not on the spot he left
				local fx, fy = dad:focusPoint()
				self.play:tweenCameraTo(fx, fy, 0)
			elseif step == 786 then
				self.redOn = true
				area(false)
				self:triggerStatic(true, 1, false)
			elseif step == 1296 then
				-- (the encore animation video that follows is left out: the screen stays black for it)
				self:overlay(0, true, 5000, 1, 10, BLACK, 1)
			elseif step == 1439 then
				flashFor(self, WHITE, 1, true, true)
				self:removeOverlay(0)
			end
		end
	elseif id == "hillAct3" then
		if
			step == 4
			or step == 1029
			or step == 1094
			or step == 1221
			or step == 1285
			or step == 2308
			or step == 2820
			or step == 3160
			or step == 3384
			or step == 3947
		then
			self:glitch()
		elseif step == 145 then
			self:jumpscare("tails")
			self:shakeHud(0.013, 0.35, true)
		elseif step == 1038 or step == 2320 or step == 3957 then
			self:p3Area("xenoBG")
		elseif step == 1296 then
			self:p3Area("glitchBG")
			self:jumpscare("knuckles")
			self:swapStrums()
		elseif step == 2824 then
			self:p3Area("glitchBG")
			self:resetStrums("both")
			self:jumpscare("eggman")
		end
	elseif id == "zone" and song == "faker" then
		if step == 768 then
			self:tween(play, { hudAlpha = 0 }, 3)
		elseif
			step == 800
			or step == 809
			or step == 815
			or step == 824
			or step == 828
			or step == 832
			or step == 836
			or step == 840
			or step == 844
			or step == 848
		then
			self:triggerStatic(true, 1, false)
		elseif step == 856 then
			self:triggerStatic(true, 1, false, true)
		elseif step == 883 then
			self:stopStatic()
			self:overlay(0, true, 5000, 1, 10, BLACK, 0.0001)
		end
	elseif id == "dancefloorOG" then
		if (step == 537 or step == 2273) and self.sbob and dad then
			dad.alpha = 0
			self.sbob.alpha = 1
			self:wait(0.5, function()
				dad.alpha = 1
				self.sbob.alpha = 0
			end)
		end
	elseif id == "dancefloor" then
		if step == 131 then
			play.camGame:shake(0.06, 1)
			if self.sunker then
				local s = self.sunker
				self:tween(s, { alpha = 1 }, 1, nil, function()
					s.visible = false
				end)
			end
		elseif step == 591 and self.cereal then
			local s = self.cereal
			s.alpha = 1
			self:tween(s, { x = 1100 }, 10, nil, function()
				s.visible = false
			end)
		elseif step == 810 and self.munch1 then
			local s = self.munch1
			s.alpha = 1
			self:tween(s, { y = 1000 }, 11, nil, function()
				s.visible = false
			end)
		elseif step == 938 and self.munch2 then
			local s = self.munch2
			s.alpha = 1
			self:tween(s, { x = 1000, y = 1000 }, 11, nil, function()
				s.visible = false
			end)
		elseif step == 1425 then
			self:overlay(0, false, 1, 1, 5)
		elseif step == 1440 and self.sunkage then
			local s = self.sunkage
			self:tween(s, { alpha = 1 }, 1.4, nil, function()
				s.visible = false
				self:removeOverlay(0)
			end)
		end
	elseif id == "spotlight" and song == "sunshine" then
		local bg = propOf(self, "Background")
		if step == 588 then
			if bg then
				bg.alpha = 0
			end
			if boy then
				boy.alpha = 0
			end
			if dad then
				dad.alpha = 0
			end
			self:middlescroll()
		elseif step == 592 and dad then
			dad.alpha = 1
		elseif step == 860 then
			if bg then
				bg.alpha = 1
			end
			if boy then
				boy.alpha = 1
			end
			self:resetStrums("playerX")
			self:resetStrums("opponentX")
			play.playerStrumAlpha = 1
		end
	elseif id == "darkness" then
		if step == 0 then
			if dad then
				self:tween(dad, { alpha = 1 }, 19)
			end
			self:tween(play, { hudAlpha = 1 }, 19)
		end
	elseif id == "spotlightX" then
		if step == 144 then
			flashFor(self, WHITE)
			local sky = propOf(self, "sky")
			if sky then
				sky.alpha = 1
			end
		elseif step == 1072 then
			flashFor(self, WHITE)
		elseif step == 1968 then
			flashFor(self, WHITE)
			local floor = propOf(self, "floor")
			if floor then
				floor.alpha = 0
			end
			self.floating = true
			for _, c in { dad, boy } do
				if c then
					c.y -= 150
				end
			end
		end
	elseif id == "marbleZone" and song == "round-a-bout" then
		if step == 761 and self.sarah then
			local s = self.sarah
			s.visible = true
			s.zIndex = 100
			self:tween(s, { alpha = 0.7 }, 1)
			if dad then
				dad.zIndex = 201
			end
		end
	elseif id == "emeraldChamber" and song == "chaos" then
		if step == 258 then
			local q = self.quickTime
			if q then
				q.alpha = 1
				q:play("idle", true)
			end
			self.inQT = true
		elseif step == 275 then
			if self.inQT then
				play.health = -500
			end
			self.inQT = false
			if self.quickTime then
				self.quickTime.alpha = 0
			end
		elseif step == 1008 then
			flashFor(self, Color3.fromRGB(255, 221, 0), 1, false, true)
			play.camGame:shake(0.05, 0.5)
			self:shakeHud(0.03, 0.5)
			Audio.playOnce("exe_PowerUp", 1)
		end
	elseif id == "majinForest" and song == "endless" then
		if v == "default" or v == "extra" then
			if step == 884 then
				self:tween(play, { hudAlpha = 0 }, 0.5)
			elseif step == 888 then
				self:majinCount(1)
			elseif step == 892 then
				self:majinCount(2)
			elseif step == 896 then
				self:majinCount(3)
			elseif step == 900 then
				self:majinCount(4)
				self:tween(play, { hudAlpha = 1 }, 0.5)
			end
		elseif v == "harder" then
			if step >= 15 and step % 16 == 0 then
				self:vignette(self.blueVignette, 0.5)
			end
			if step == 528 or step == 1056 then
				flashFor(self, WHITE)
			end
			if step == 786 then
				self:majinCount(1)
			elseif step == 790 then
				self:majinCount(2)
			elseif step == 794 then
				self:majinCount(3)
			elseif step == 798 then
				self:majinCount(4)
			elseif step == 800 or step == 1328 then
				flashFor(self, WHITE, 1, true, true)
				self:cinematics(50, 1, "instant", false, true)
			elseif step == 1056 then
				self:disableCinematics(1, "instant")
			end
			if step == 1056 then
				self:disableCinematics(1, "instant")
			end
		end
	elseif id == "stardustSpeedway" and song == "prey" then
		self:preyStep(step, dad)
	elseif id == "launchbase" then
		self:fatalStep(step)
	elseif id == "finalZoneHarder" then
		self:finalStep(step, dad, boy)
	end
end

function SonicExe:majinCount(n: number)
	local c = self.counts and self.counts[n]
	if not c then
		return
	end
	c.visible = true
	c.alpha = 0.7
	c.y = 0
	self:tween(c, { alpha = 0 }, 0.3, nil, function()
		c.visible = false
		c.alpha = 0
		c.y = 0
	end)
end

function SonicExe:preyStep(step: number, dad: any?)
	local play = self.play
	if step == 127 then
		flashFor(self, WHITE, 1, false, true)
		if self.sonicRunning then
			self.sonicRunning.visible = false
		end
		self:removeOverlay(0)
		self:cinematics(100, 1, "instant", true, false)
	elseif step == 256 then
		self:disableCinematics(1, "slide")
		if dad then
			self:tween(dad, { x = -100 }, 0.2)
		end
		self:tween(play, { hudAlpha = 1 }, 1)
	elseif step == 1539 then
		self:cinematics(100, 1, "slide", true, false)
		if dad then
			self:tween(dad, { x = -4000 }, 8)
			self:tween(dad, { angle = -45 }, 3, quadInOut)
		end
	elseif step == 1584 and dad then
		dad.angle = 0
		self.clock:cancelTweensOf(dad)
		self:tween(dad, { x = 680 }, 2.5)
	elseif step == 1789 then
		self:disableCinematics(1, "slide")
		self.bgSpeed = 5000
	elseif step == 2432 and self.furnaceFlying then
		self:tween(self.furnaceFlying, { x = 2400 }, 12)
	elseif step == 3333 then
		self:cinematics(100, 1, "slide", true, false)
	elseif step == 3335 and dad then
		self:tween(dad, { x = -2000 }, 7)
	elseif step == 3365 and self.furnaceGotcha then
		self:tween(self.furnaceGotcha, { x = -500 }, 0.2)
	elseif step == 3367 then
		flashFor(self, RED, 2, true, true)
		self:overlay(2, true, 500, 1, 10, BLACK, 0.0001)
	end
end

function SonicExe:fatalStep(step: number)
	local play = self.play
	local p2, p2bg, p3bg = propOf(self, "fatalityBg2"), propOf(self, "fatalityBg3"), propOf(self, "fatalityBg4")
	local function statix()
		local s = self.statix
		if s then
			s.visible = true
			s:play("static", true)
			self:wait(0.12, function()
				s.visible = false
			end)
		end
	end
	local function remember(p: any?)
		if p then
			self.fatalZ = self.fatalZ or {}
			if self.fatalZ[p] == nil then
				self.fatalZ[p] = p.zIndex
			end
		end
	end
	if step == 257 then
		statix()
		remember(p2bg)
		remember(p2)
		if p2bg then
			p2bg.zIndex = 11
		end
		if p2 then
			p2.zIndex = 12
		end
	elseif step == 1984 then
		statix()
		self:clearPopups()
		self:middlescroll()
		remember(p3bg)
		if p3bg then
			p3bg.zIndex = 20
		end
	elseif step == 2230 then
		play.camGame:shake(0.02, 0.8)
		self:shakeHud(0.02, 0.8)
	elseif step == 2528 then
		play.camGame:shake(0.02, 2)
		self:shakeHud(0.02, 2)
	end
end

function SonicExe:finalStep(step: number, dad: any?, boy: any?)
	local play = self.play
	local function prop(name: string): any?
		local p = propOf(self, name)
		if p then
			self.feZ = self.feZ or {}
			if self.feZ[p] == nil then
				self.feZ[p] = p.zIndex
			end
		end
		return p
	end
	local function charZ(c: any?, z: number)
		if c then
			self.feZ = self.feZ or {}
			if self.feZ[c] == nil then
				self.feZ[c] = c.zIndex
			end
			c.zIndex = z
		end
	end
	if step >= 287 and step % 20 == 0 and step < 2350 and self.vignetteOn then
		self:vignette(self.redVignette, 0.5)
	end
	if step == 0 then
		self:overlay(0, true, 3000, 1, 5, BLACK, 0.0001)
		self:overlay(1, true, 4000, 1, 5, WHITE, 2.5)
	elseif step == 32 then
		self:removeOverlay(0)
		self:removeOverlay(1)
	elseif step == 156 then
		self:tween(play, { hudAlpha = 1 }, 0.4)
		charZ(dad, 7000)
	elseif step == 286 then
		flashFor(self, WHITE, 1, true, true)
		local intro = prop("IntroBG")
		if intro then
			intro.zIndex = -50
		end
		if self.legs1 then
			self.legs1.visible = true
		end
	elseif
		step == 544
		or step == 551
		or step == 559
		or step == 575
		or step == 1690
		or step == 1824
		or step == 1952
		or step == 1976
		or step == 2081
		or step == 2337
		or step == 3648
		or step == 3917
		or step == 3923
	then
		flashFor(self, RED, 0.5)
	elseif step == 1616 and self.feJump then
		local s = self.feJump
		s.visible = true
		self:wait(1.3, function()
			s.visible = false
			flashFor(self, RED, 0.5)
		end)
	elseif step == 1740 then
		self:overlay(2, true, 3000, 1, 5, BLACK, 0.0001)
		local g = self.getaway
		if g then
			g.alpha = 1
			g.visible = true
			g:play("go", true)
			g.onFinish = function()
				g.visible = false
				self:removeOverlay(2)
			end
		end
	elseif step == 1760 or step == 2464 then
		flashFor(self, WHITE, 0.5)
	elseif step == 2335 then
		self:overlay(3, true, 500, 1, 10, BLACK, 3.5)
	elseif step == 2431 then
		local c, t = self.feCircle, self.feText
		if c and t then
			c.x, c.y = GAME_W, 0
			t.x, t.y = -t.width, 0
			for _, s in { c, t } do
				s.visible = true
				s.alpha = 1
				self:tween(s, { x = GAME_W / 2 - s.width / 2 }, 1.5, Ease.quadOut, function()
					self:tween(s, { alpha = 0 }, 1, Ease.quadOut, function()
						s.visible = false
					end)
				end)
			end
		end
	elseif step == 2350 then
		self.vignetteOn = false
		self.floatOn = false
	elseif step == 2461 then
		local gh = prop("GreenHill")
		if gh then
			gh.zIndex = 100
		end
	elseif step >= 2463 and step <= 2467 then
		if self.legs1 then
			self.legs1.visible = false
		end
		self.noteShake = false
		self:removeOverlay(3)
	elseif step == 3137 then
		flashFor(self, WHITE, 0.5, true, true)
		local gh, endBg, band = prop("GreenHill"), prop("EndBG"), prop("Band")
		if gh then
			gh.zIndex = -100
		end
		if endBg then
			endBg.zIndex = 100
		end
		if band then
			band.zIndex = 101
		end
		if self.legs1 then
			self.legs1.visible = true
		end
		self.vignetteOn = true
		self.noteShake = true
		self.floatOn = true
	elseif step == 3392 or step == 3520 then
		flashFor(self, RED, 0.5)
	end
	if step == 3648 then
		flashFor(self, WHITE, 0.5, false, true)
		charZ(dad, 101)
		local endBg, flat, band = prop("EndBG"), prop("FlatBand"), prop("Band")
		if endBg then
			endBg.zIndex = 100
		end
		if flat then
			flat.zIndex = 102
		end
		if band then
			band.zIndex = -10
		end
		if self.legs1 then
			self.legs1.visible = false
		end
		if self.legs3 then
			self.legs3.visible = true
		end
		charZ(boy, 400)
	end
end

-- camHUD.shake: the HUD layer moves for a while (the strums and bar ride along)
function SonicExe:shakeHud(intensity: number, secs: number, onTop: boolean?)
	self.hudShake = intensity
	self.hudShakeTime = secs
	self.hudShakeTop = onTop == true
end

function SonicExe:onTime(beat: number, step: number)
	local last = self.lastStep
	if last == nil or step < last or step - last > 16 then
		last = step - 1
	end
	for s = last + 1, step do
		if s >= 0 then
			self:stepHit(s)
		end
	end
	self.lastStep = step
	local lastBeat = self.lastBeat
	if lastBeat == nil or beat < lastBeat or beat - lastBeat > 4 then
		lastBeat = beat - 1
	end
	for b = lastBeat + 1, beat do
		if b >= 0 then
			self:beatHit(b)
		end
	end
	self.lastBeat = beat
end

function SonicExe:beatHit(_beat: number)
	-- FearBar.onBeatHit: past half way the fear drains health (until step 2144)
	local f = self.fear
	if f and self.song == "fight-or-flight" then
		local play = self.play
		if f.percent > 0.53 and Conductor.instance.currentStep < 2144 and play.health > 0.08 and f.percent < 1 then
			play.health -= 0.046
		end
	end
	-- Round-a-bout: Sarah goes back to her idle when the opponent does
	local s = self.sarah
	if s and s.visible and self.lastDadAnim == "idle" then
		local cur = s:getCurrentAnimation()
		if cur == nil or cur == "idle" or s:isAnimationFinished() then
			s:playAnimation("idle", false)
		end
	end
end

function SonicExe:opponentNoteHit(n: any)
	local play = self.play
	local dad = self.stage:getCharacter("dad")
	local hold = n.holdNoteSprite
	local secs = if hold and (hold.sustainLength or 0) > 0 then hold.sustainLength / 1000 else 0.2
	-- sonicexep2.hxc and sonicexep2mad.hxc
	if dad and (dad.charId == "sonicexep2" or dad.charId == "sonicexep2mad") then
		play.camGame:shake(0.01, secs)
	end
	-- finalZoneErect: the camera shakes with the opponent's notes
	if self.stageId == "finalZoneHarder" and self.noteShake then
		play.camGame:shake(0.005, secs)
	end
	-- Sunshine: the player's arrows flash up and fade away (between steps 588 and 860)
	if self.song == "sunshine" then
		local step = Conductor.instance.currentStep
		if step > 588 and step < 860 then
			play.playerStrumAlpha = 0.7
			self.sunshineFade = true
		end
	end
end

-- hillXMAS.hxc: in some stretches the girl sings the opponent's notes
local XMAS_RANGES = {
	{ 511, 639 },
	{ 895, 960 },
	{ 1151, 1215 },
	{ 1311, 1375 },
	{ 1631, 1759 },
	{ 1888, 1919 },
	{ 1989, 2015 },
	{ 2047, 2079 },
	{ 2111, 2143 },
	{ 2271, 2399 },
}
-- (Play:girlSings) the girl's notes: none of this mod's note kinds are hers, but in Slaybells' stretches
-- she sings the opponent's notes in his place (the note is still hit and the strum lights up)
function SonicExe:girlSings(n: any, opponent: boolean): boolean
	if not opponent or self.stageId ~= "hillXMAS" then
		return false
	end
	local step = Conductor.instance.currentStep
	for _, r in XMAS_RANGES do
		if step >= r[1] and step <= r[2] then
			local girl = self.stage:getCharacter("girl")
			if girl and girl.playSingAnimation then
				girl:playSingAnimation(n.direction, false)
				girl.holdTimer = 0
			end
			return true
		end
	end
	return false
end

function SonicExe:songEvent(e: any)
	local kind = e.kind
	local v = e.value
	if type(v) ~= "table" then
		v = {}
	end
	if kind == "NoteSwapEvent" then
		self:swapStyle(tostring(v.strumline or "playerStrumline"), tostring(v.notestyle or "funkin"))
	elseif kind == "Fatality Popup" and self.stageId == "launchbase" then
		local count = tonumber(v.value1) or 1
		local typ = tonumber(v.value2) or 1
		if count < 1 then
			count = 1
		end
		if typ < 1 then
			typ = 1
		end
		for _ = 1, count do
			self:popup(typ)
		end
	elseif kind == "Clear Popups" and self.stageId == "launchbase" then
		self:clearPopups()
	elseif kind == "StageLights" then
		self:stageLights(v)
	end
end

-- StageLightsModule: everything but the characters (and the lit windows) goes dark, the characters
-- take the light's colour; turning it off brings the stage back
local LIGHT_COLOURS = {
	Color3.fromHex("31A2FD"),
	Color3.fromHex("31FD8C"),
	Color3.fromHex("F794F7"),
	Color3.fromHex("F96D63"),
	Color3.fromHex("FBA633"),
}
function SonicExe:stageLights(v: any)
	local stage = self.stage
	local windows = {}
	for i = 0, 4 do
		local w = propOf(self, "lights" .. i)
		if w then
			windows[w] = true
		end
	end
	local special = propOf(self, "StarvedSonicDead")
	local function eachChar(fn: (any) -> ())
		for _, c in stage.characters do
			fn(c)
		end
		if special then
			fn(special)
		end
	end
	if v.enabled ~= false then
		local target: Color3
		local index = -1
		if v.usePreset then
			local preset = tonumber(v.presetColor) or 5
			if preset < 5 then
				self.lightColor = preset
			else
				local pick = math.random(0, 4)
				if self.lightsOn then
					while pick == self.lightColor do
						pick = math.random(0, 4)
					end
				end
				self.lightColor = pick
			end
			index = self.lightColor
			target = LIGHT_COLOURS[index + 1]
		else
			local ok, c = pcall(Color3.fromHex, string.gsub(tostring(v.color or "#31A2FD"), "#", ""))
			target = if ok then c else LIGHT_COLOURS[1]
		end
		if not self.lightsOn then
			for _, p in stage.props do
				if not windows[p] and p ~= special then
					self:track(self.clock:tweenColor(p, 1, WHITE, BLACK, quadInOut))
				end
			end
			self.lightsOn = true
		end
		eachChar(function(c)
			self:track(self.clock:tweenColor(c, 1, c.color or WHITE, target, quadInOut))
		end)
		local i = 0
		for _, p in stage.props do
			if windows[p] then
				p.visible = false
			end
		end
		if v.usePreset and index >= 0 then
			local w = propOf(self, "lights" .. index)
			if w then
				w.visible = true
			end
		end
		local _ = i
	elseif self.lightsOn then
		for _, p in stage.props do
			if not windows[p] and p ~= special then
				self:track(self.clock:tweenColor(p, 1, BLACK, WHITE, quadInOut))
			end
		end
		eachChar(function(c)
			self:track(self.clock:tweenColor(c, 1, c.color or WHITE, WHITE, quadInOut))
		end)
		self.lightsOn = false
	end
end

function SonicExe:update(dt: number, _songPos: number)
	local play = self.play
	self.lastDt = dt
	self:updateRing(dt)
	self.gameFx:update(dt)
	self.overFx:update(dt)
	for _, list in { self.game, self.hud, self.over } do
		for _, s in list do
			s:update(dt)
		end
	end
	self:updateHud()
	-- the title card's black
	if self.introBlack then
		local box = self.blackBox
		local a = if box then box.a else (self.blackAlpha or 0)
		setSheet(self.introBlack, a)
	end
	if self.jumpBlack then
		setSheet(self.jumpBlack, self.jumpBlackBox.a)
	end
	for _, o in self.overlays do
		if o.frame then
			setSheet(o.frame, o.a)
		elseif o.sprite then
			-- (scaled about its middle, it stays in front of the camera wherever the camera goes)
			local cam = play.camGame
			o.sprite.alpha = o.a
			o.sprite.x = cam.scrollX or 0
			o.sprite.y = cam.scrollY or 0
		end
	end
	if self.bars then
		local b = self.bars
		local size = b.size or 0
		local top, bottom = b.top, b.bottom
		top.Size = UDim2.fromScale(1, size / GAME_H)
		bottom.Size = UDim2.fromScale(1, size / GAME_H)
		top.Position = UDim2.fromScale(0, -b.offset / GAME_H)
		bottom.Position = UDim2.fromScale(0, (GAME_H - size + b.offset) / GAME_H)
		setSheet(top, b.alpha)
		setSheet(bottom, b.alpha)
	end
	-- the phantom notes' drain: every 0.05 s for 7 s
	if self.draining and not play.paused then
		self.drainTick += dt
		self.drainLeft -= dt
		while self.drainTick >= 0.05 do
			self.drainTick -= 0.05
			play.health -= self.phantomRate * 0.05
		end
		if self.drainLeft <= 0 then
			self.draining = false
			self.phantomRate = 0.01
		end
	end
	-- Chaos: the countdown is cut short after a second
	if self.song == "chaos" and play.startingSong and self.cutsceneDone and not self.countdownSkipped then
		self.countdownAt = (self.countdownAt or 0) + dt
		if self.countdownAt >= 1 then
			self.countdownSkipped = true
			Conductor.instance:update(play.startTimestamp - 1, false)
			play.countdownStep = 4
		end
	end
	-- Sunshine: the player's arrows fade from 0.7 by 0.03 every hundredth of a second
	if self.sunshineFade then
		local a = (play.playerStrumAlpha or 1) - 3 * dt
		if a <= 0 then
			a = 0
			self.sunshineFade = false
		end
		play.playerStrumAlpha = a
	end
	-- Black Sun: once the health is full, the most it can hold goes down 0.03 every 3.5 s (to 0.2)
	if self.song == "black-sun" and self.stageId == "zoneAct2" then
		if not self.maxDrain and play.health >= 2 - 0.01 then
			self.maxDrain = { t = 0, max = 2 }
		end
		local m = self.maxDrain
		if m and not play.paused then
			m.t += dt
			while m.t >= 3.5 do
				m.t -= 3.5
				m.max = math.max(0.2, m.max - 0.03)
			end
			if play.health > m.max then
				play.health = m.max
			end
			play.maxHealth = m.max
		end
	end
	self:updateFear(dt)
	self:updateBackdrops(dt)
	-- a Change Character event: the bar takes the new icon's colour
	local b, d = self.stage:getCharacter("boy"), self.stage:getCharacter("dad")
	local key = (if b then b.charId else "") .. "|" .. (if d then d.charId else "")
	if key ~= self.colouredFor then
		self.colouredFor = key
		self:colourBar()
	end
	-- floating: Fleetway, the last stretch of Substantial, and Final Escape's opponent
	local dad = self.stage:getCharacter("dad")
	local boy = self.stage:getCharacter("boy")
	self.floatT = (self.floatT or 0) + dt * 1.5
	local wave = math.sin(self.floatT) * 0.5
	if dad and dad.charId == "fleetway" then
		dad.y += wave
	end
	if self.floating then
		for _, c in { dad, boy } do
			if c then
				c.y += wave
			end
		end
	end
	if self.stageId == "finalZoneHarder" and self.floatOn and dad then
		dad.y += wave -- (the camera point bobs along, as in Funkin)
	end
	-- Round-a-bout: Sarah sings along with the opponent
	local s = self.sarah
	if s and dad then
		s:update(dt, Conductor.instance:stepLengthMs())
		local name = dad:getCurrentAnimation()
		if name == "singLEFT" or name == "singDOWN" or name == "singUP" or name == "singRIGHT" then
			if self.lastDadAnim ~= name or s:isAnimationFinished() then
				s:playAnimation(name, true)
			end
			self.lastDadAnim = name
		elseif name == "idle" then
			self.lastDadAnim = name
		end
	end
	-- the HUD shaking
	if self.hudShakeTime > 0 then
		self.hudShakeTime -= dt
		local amp = self.hudShake
		local layer = if self.hudShakeTop then play.overlayLayer else play.hudLayer
		if self.hudShakeTime > 0 then
			local dx = (math.random() * 2 - 1) * amp * GAME_W
			local dy = (math.random() * 2 - 1) * amp * GAME_H
			layer.Position = UDim2.fromScale(dx / GAME_W, dy / GAME_H)
		else
			layer.Position = UDim2.fromScale(0, 0)
		end
	end
	-- Chaos's quick-time: the countdown from the button
	if self.stageId == "launchbase" then
		for i = #(self.popups or {}), 1, -1 do
			local p = self.popups[i]
			if p.dead then
				table.remove(self.popups, i)
			end
		end
	end
end

function SonicExe:render(camera: any)
	for _, s in self.game do
		s:render(camera)
	end
	if self.sarah and self.sarah.visible then
		self.sarah:render(camera)
	end
end

function SonicExe:renderHud(camera: any)
	local play = self.play
	local a = play.hudAlpha or 1
	local bar = if play.hud then (play.hud.barAlpha or 1) else 1
	for _, s in self.hud do
		local keep = s.alpha
		local mul = a
		if s == self.barFrame then
			mul = a * bar
		end
		s.alpha = keep * mul
		s:render(camera)
		s.alpha = keep
	end
	self:renderRing(camera, a)
	for _, s in self.over do
		s:render(nil)
	end
end

function SonicExe:setVisible(on: boolean)
	for _, list in { self.game, self.hud, self.over } do
		for _, s in list do
			s.gui.Visible = on and s.visible ~= false
		end
	end
	local r = self.ring
	if r then
		r.hidden = not on
		r.strum.gui.Visible = on
		if r.counter then
			r.counter.gui.Visible = on
		end
		r.text.Visible = on and (r.textAlpha or 1) > 0
	end
end

function SonicExe:destroy()
	if self.ring then
		MobileControls.setRingZone(nil)
		self.ring.strum:destroy()
		if self.ring.counter then
			self.ring.counter:destroy()
		end
		self.ring.text:Destroy()
		self.ring = nil
	end
	if self.clickConn then
		self.clickConn:Disconnect()
	end
	if self.keyConn then
		self.keyConn:Disconnect()
	end
	self:stopStatic()
	for _, h in self.handles do
		h:cancel()
	end
	for _, list in { self.game, self.hud, self.over } do
		for _, s in list do
			s:destroy()
		end
	end
	if self.sarah then
		self.sarah:destroy()
	end
end

return SonicExe
