--!strict
-- Sonic Party Hard (a Psych Engine 0.7 mod, one song: Ultra Sonic Blast). Its game runs at 1280 x 960, so the
-- port shows it 4:3: both cameras at 0.75 and black bars at the sides. Its Lua scripts and the bits of
-- its engine the song uses, rewritten by hand:
--
--   the engine's HUD   the bar with Sonic's face (healthBG.png) and its white and blue fill (health.png), the
--                      score, "Misses: N | Acc: X%" and the time left, all in its SUPEB font; no icons
--   data/camera.lua    the camera stays on (1000, 900), and on (560, 820) from step 2318
--   data/ultra-sonic-blast/arrow.lua   the player's arrows on their striped panel ("fondo flechas"); the
--                      opponent's arrows go off the screen
--   data/ultra-sonic-blast/fakeout.lua the black screen at beats 584 to 597 and 980 to 984 and from 996,
--                      and the picture at beat 593
--   data/ultra-sonic-blast/hp-drain.lua   each opponent note takes 0.04 health while it's over 0.4
--   data/ultra-sonic-blast/gf.lua      Motobug stands in front of the opponent (the stage file does this)
--   stages/sonic.lua   the floor and the hills blink, the stage goes black at beat 600 and comes back
--                      darker at 664, the moving background from step 3168, black again at 920, and the
--                      "They call me" picture at beats 984 to 993
--   custom_events      Set Cam Zoom (the zoom eases there, as camZooming does), Camera Flash
--   custom_notetypes/podoboo.lua   podoboo notes (black squares) may go by
--   the engine's own events: Jumpscare (the ULTRA SONIC BLAST card over the whole screen), Alt Idle
--                      Animation, Set GF Speed, Play Sound, Screen Shake; and the Hey! note
--   the engine's intro video (introsonic) before the song in Story Mode, the first try only
-- tools/sph_convert.py makes the stage, characters and chart from the mod's files.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local BitmapText = require(Funkin.Engine.BitmapText)
local Camera = require(Funkin.Engine.Camera)
local Clock = require(Funkin.Engine.Clock)
local Controls = require(Funkin.Engine.Controls)
local Cutscene = require(Funkin.Engine.Cutscene)
local Names = require(Funkin.Engine.Names)
local Preferences = require(Funkin.Engine.Preferences)

local Ease = Clock.Ease :: any

local GAME_W, GAME_H = 1280, 720
local STAGE_ID = "sonicPartyHard"
-- the mod's 1280 x 960 screen shown 0.75 as big: its HUD point (x, y) is the port's (x, y - 120)
local VIEW = 0.75
local HUD_DY = -120
-- the 4:3 picture's place on the port's screen
local SIDE = (GAME_W - 960) / 2

local FOLLOW_A, FOLLOW_B, FOLLOW_STEP = { 1000, 900 }, { 560, 820 }, 2318
-- the engine's arrows (measured against the mod's gameplay video): the first receptor's corner at
-- (732, 78) of its screen, 112 apart; the opponent's go off the screen
local ARROW_X, ARROW_Y, ARROW_Y_DOWN = 732, 78, 838
-- the striped panel behind the arrows (arrow.lua: 610, -50; 635 with downscroll)
local PANEL_X, PANEL_Y, PANEL_Y_DOWN = 610, -50, 635
-- the HUD (measured against the video): healthBG.png at 2x with its corner here, the fill over its gap
local BAR_X, BAR_Y, BAR_SCALE = 8.2, 9.1, 2
local FILL_L, FILL_R, FILL_T, FILL_B = 95, 260, 59, 75 -- (health.png's white part, in its pixels)
local OPPONENT_COLOR = Color3.fromRGB(241, 241, 241)
local PLAYER_COLOR = Color3.fromRGB(25, 50, 142)
-- the texts: SUPEB at 28 (the time at 32), white with a black outline; where their letters start
local SCORE_X, SCORE_Y = 203.3, 51.6
local MISSES_X, MISSES_Y = 201.6, 205.2
local TIME_CX, TIME_Y = 632.3, 0.5
local FONT = "supeb"
-- where the rating pop-ups land (the video): their middle at (978, 483) of its screen
local POPUP_DX, POPUP_DY = 411, 99

local SonicPartyHard = {}
SonicPartyHard.__index = SonicPartyHard

function SonicPartyHard.wants(play: any): boolean
	if play.customVersus then
		return false
	end
	return Names.clean(play.stage.id or "") == STAGE_ID
end

local function findProp(stage: any, name: string): any?
	for _, p in stage.props do
		if p.propName == name then
			return p
		end
	end
	return nil
end

local function solid(parent: Instance, color: Color3, w: number, h: number, name: string): any
	local s = Sprite.solid(parent, color, w, h, name)
	s.scrollX, s.scrollY = 0, 0
	return s
end

local function newText(parent: Instance, name: string, size: number, z: number, align: Enum.TextXAlignment): any
	local t = BitmapText.label(FONT)
	t.Name = name
	t.Gutter = 2
	t.TextSize = size
	t.TextColor3 = Color3.new(1, 1, 1)
	t.OutlineColor = Color3.new(0, 0, 0)
	t.Outline = 1
	t.TextXAlignment = align
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.ZIndex = z
	local zoom = Instance.new("UIScale")
	zoom.Parent = t.Instance
	t.Parent = parent
	return { label = t, zoom = zoom }
end

function SonicPartyHard.new(play: any): any
	local self = setmetatable({}, SonicPartyHard) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.tweens = {}
	self.screen = Camera.new() -- Psych's camOther: no zoom, no scroll
	play.viewScale = VIEW
	play.psychCombo = true -- no "000" popup when the combo breaks (Psych shows none)
	local hud = play.hudLayer

	-- fakeout.lua's black square (in front of everything on the game camera) and the picture
	local black = solid(play.gameLayer, Color3.new(0, 0, 0), GAME_W, GAME_H, "SphBlackSquare")
	black.zIndex = 5000
	self.blackSquare = black
	-- fakeout.lua's rip.png (a glitchy "R.I.P" on black): made at beat 593, gone at 600 when the script
	-- makes its tag again. The mod's gameplay video shows it under the black square: the screen stays
	-- black until the square fades out at beat 597, and the picture fades in with it. (scaleObject 2: its hitbox updated, so its corner stays at -650, -50)
	local rip = Sprite.image(play.gameLayer, "shared/sph/sonic/rip", Color3.new(0, 0, 0), Vector2.new(1261, 848))
	rip.scaleX, rip.scaleY = 2, 2
	rip:updateHitbox()
	rip.x, rip.y = -650, -50
	rip.zIndex = 4999
	rip.visible = false
	self.rip = rip

	-- the engine's HUD, on camHUD (drawn in its own coordinates, 120 up)
	local panel = Sprite.image(hud, "shared/sph/sonic/fondo_flechas", Color3.new(0, 0, 0), Vector2.new(668, 302))
	panel.scrollX, panel.scrollY = 0, 0
	panel.zIndex = 0
	self.panel = panel
	local function fill(name: string, color: Color3): Frame
		local f = Instance.new("Frame")
		f.Name = name
		f.BorderSizePixel = 0
		f.BackgroundColor3 = color
		f.ZIndex = 795
		f.Parent = hud
		return f
	end
	local fillL = fill("SphHealthLeft", OPPONENT_COLOR)
	local fillR = fill("SphHealthRight", PLAYER_COLOR)
	self.fillL, self.fillR = fillL, fillR
	local bar = Sprite.image(hud, "shared/sph/hud/healthBG", Color3.new(0, 0, 0), Vector2.new(277, 128))
	bar.scrollX, bar.scrollY = 0, 0
	bar.scaleX, bar.scaleY = BAR_SCALE, BAR_SCALE
	bar:updateHitbox()
	bar.x, bar.y = BAR_X, BAR_Y + HUD_DY
	bar.zIndex = 796
	self.bar = bar
	self.scoreText = newText(hud, "SphScore", 28, 802, Enum.TextXAlignment.Left)
	self.missText = newText(hud, "SphMisses", 28, 802, Enum.TextXAlignment.Left)
	self.timeText = newText(hud, "SphTime", 32, 802, Enum.TextXAlignment.Center)

	-- the ULTRA SONIC BLAST card (Jumpscare) over the whole 4:3 screen, on camOther
	if Assets.hasData("Atlases", "shared/sph/sonic/end") then
		local card = Sprite.atlas(hud, "shared/sph/sonic/end", "")
		card:addByPrefix("end", "end", 24, false)
		card:play("end", true)
		card.scrollX, card.scrollY = 0, 0
		card.zIndex = 3000
		self.card = card
	end
	-- Camera Flash (on camOther)
	self.flash = solid(hud, Color3.new(1, 1, 1), 960, 720, "SphFlash")
	self.flash.x = SIDE
	self.flash.zIndex = 3100

	-- the black bars beside the 4:3 picture
	local bars = {}
	for i = 1, 2 do
		local f = Instance.new("Frame")
		f.Name = "SphSideBar"
		f.BorderSizePixel = 0
		f.BackgroundColor3 = Color3.new(0, 0, 0)
		f.Size = UDim2.fromScale(SIDE / GAME_W, 1)
		f.Position = UDim2.fromScale(if i == 1 then 0 else (GAME_W - SIDE) / GAME_W, 0)
		f.ZIndex = 1400000
		f.Parent = play.overlayLayer
		bars[i] = f
	end
	self.sideBars = bars
	return self
end

function SonicPartyHard:prefetch()
	Assets.prefetch("Atlases", "shared/sph/sonic/end")
	if self.play.isStoryMode then
		Cutscene.prefetch("introsonic")
	end
end

function SonicPartyHard:tween(object: any, props: { [string]: number }, duration: number, ease: any?)
	local h = self.clock:tweenProps(object, props, duration, ease or Ease.linear)
	table.insert(self.tweens, h)
	return h
end

local function showProp(stage: any, name: string, on: boolean)
	local p = findProp(stage, name)
	if p then
		p.visible = on
	end
end

-- the song starts over (or for the first time)
function SonicPartyHard:reset()
	for _, h in self.tweens do
		h:cancel()
	end
	table.clear(self.tweens)
	local play = self.play
	play.viewScale = VIEW
	self.lastStep = nil :: number?
	self.lastBeat = nil :: number?
	self.camZooming = false
	self.targetZoom = play.stageZoom or 0.65
	self.followAt = FOLLOW_A
	self.flashAlpha = { a = 0 }
	self.blackSquare.alpha = 0
	if self.rip then
		self.rip.visible = false
	end
	if self.card then
		self.card.visible = false
	end
	self.weighted, self.played, self.misses = 0, 0, 0
	-- the stage as stages/sonic.lua makes it
	for _, n in { "skybox2", "montana2", "piso3", "skybox", "montana", "pasto", "clouds", "piso" } do
		showProp(self.stage, n, true)
	end
	local gif = findProp(self.stage, "fondogif")
	if gif then
		gif.visible = false
		gif.alpha = 1
	end
	local they = findProp(self.stage, "theycallme")
	if they then
		they.visible = false
		they.alpha = 1
	end
	-- no zooming until the opponent first sings, and then Psych's: +0.015 and +0.03 a section
	play.cameraZoomRate = 0
	play.hudCameraZoomIntensity = 0.03
	if play.hud then
		play.hud.barAlpha = 0
		play.hud.scoreTextAlpha = 0
		play.hud.popupOffsetX, play.hud.popupOffsetY = POPUP_DX, POPUP_DY
	end
	self:placeArrows()
	self.arrowsPlaced = play.playerStrumline ~= nil
	play.camGame:follow(FOLLOW_A[1], FOLLOW_A[2])
	play.camGame:snapToTarget()
	for _, slot in { "boy", "dad", "girl" } do
		local c = self.stage:getCharacter(slot)
		if c then
			c.idleSuffix = ""
		end
	end
	-- the engine's intro video, in Story Mode, the first try only
	if play.isStoryMode and not self.playedIntro then
		self.playedIntro = true
		local c = Cutscene.new(play.overlayLayer, "introsonic", 1500000)
		if c then
			self.introVideo = { cutscene = c, t = 0, started = false }
			c:setTime(0)
			play.hudLayer.Visible = false
		end
	end
end

-- arrow.lua: the player's arrows where the engine puts them, the opponent's off the screen
function SonicPartyHard:placeArrows()
	local play = self.play
	local line = play.playerStrumline
	-- custom_notetypes/podoboo.lua: the podoboo notes are drawn with podoboo.png (black blocks) and may
	-- go by (ignoreNote)
	if line and not line.kindStyles.podoboo then
		line:setKindStyle("podoboo", { style = "sphpodoboo", lowPriority = true })
	end
	if line and line.strums and line.strums[1] then
		local down = Preferences.downscroll
		local y = (if down then ARROW_Y_DOWN else ARROW_Y) + HUD_DY - 28.6
		-- the receptor's middle: its corner + 0.35 of its picture (179 wide)
		if not play.middlescrolled then
			line:setPosition(line.x + ARROW_X + 0.35 * 179 - line:laneCenterX(0), y)
		else
			line:setPosition(line.x, y)
		end
	end
	if play.opponentStrumline and not play.middlescrolled then
		play.opponentStrumline.hidden = true
	end
	self.panel.x = PANEL_X
	self.panel.y = (if Preferences.downscroll then PANEL_Y_DOWN else PANEL_Y) + HUD_DY
end

local function charOf(self: any, who: string?): any?
	local slot = string.lower(who or "")
	if slot == "bf" or slot == "boyfriend" or slot == "1" then
		slot = "boy"
	elseif slot == "gf" or slot == "girlfriend" or slot == "2" then
		slot = "girl"
	elseif slot == "dad" or slot == "0" or slot == "" then
		slot = "dad"
	end
	return self.stage:getCharacter(slot)
end

function SonicPartyHard:songEvent(e: any)
	if e.kind ~= "SphEvent" then
		return
	end
	local play = self.play
	local v = e.value or {}
	local name, v1, v2 = v.name, tostring(v.v1 or ""), tostring(v.v2 or "")
	if name == "Set Cam Zoom" then
		-- defaultCamZoom only (its "set the zoom now" part never runs): the zoom eases there
		self.targetZoom = tonumber(v1) or self.targetZoom
	elseif name == "Camera Flash" then
		if Preferences.flashingLights ~= false then
			self.flashAlpha.a = 1
			self:tween(self.flashAlpha, { a = 0 }, tonumber(v2) or 1)
		end
	elseif name == "Screen Shake" then
		local dur, amount = string.match(v1, "([%d%.]+)%s*,%s*([%d%.]+)")
		if dur and amount and play.camGame.shake then
			play.camGame:shake(tonumber(amount) or 0, tonumber(dur) or 0)
		end
	elseif name == "Alt Idle Animation" then
		local c = charOf(self, v1)
		if c then
			c.idleSuffix = v2
		end
	elseif name == "Set GF Speed" or name == "Set GIRL Speed" then
		local girl = self.stage:getCharacter("girl")
		local speed = math.max(1, math.floor(tonumber(v1) or 1))
		if girl then
			girl.danceEvery = (girl.data and girl.data.danceEvery or 2) * speed
		end
		self.gfSpeed = speed
	elseif name == "Play Sound" then
		local key = "sph_" .. string.lower(v1)
		pcall(Audio.playOnce, key, tonumber(v2) or 1)
	elseif name == "Jumpscare" then
		if self.card then
			local on = string.lower(v1) == "true"
			self.card.visible = on
			if on then
				self.card:play("end", true)
			end
		end
	end
end

function SonicPartyHard:stepHit(step: number)
	local stage = self.stage
	-- stages/sonic.lua
	if step == 1443 or step == 1445 then
		showProp(stage, "piso", false)
	elseif step == 1444 or step == 1446 then
		showProp(stage, "piso", true)
	elseif step == 1518 or step == 1520 then
		showProp(stage, "montana", false)
	elseif step == 1519 or step == 1521 then
		showProp(stage, "montana", true)
	elseif step == 3168 then
		showProp(stage, "fondogif", true)
	end
	if step % 4 ~= 0 then
		return
	end
	local beat = step // 4
	if beat == 600 then
		for _, n in { "piso", "pasto", "montana", "clouds", "skybox", "piso3", "montana2", "skybox2" } do
			showProp(stage, n, false)
		end
		if self.rip then
			self.rip.visible = false
		end
	elseif beat == 664 then
		for _, n in { "piso3", "montana2", "skybox2" } do
			showProp(stage, n, true)
		end
	elseif beat == 920 then
		for _, n in { "piso3", "montana2", "skybox2", "fondogif" } do
			showProp(stage, n, false)
		end
	elseif beat == 984 then
		for _, n in { "piso3", "montana2", "skybox2" } do
			showProp(stage, n, false)
		end
		showProp(stage, "theycallme", true)
	elseif beat == 993 then
		showProp(stage, "theycallme", false)
	end
	-- fakeout.lua
	if beat == 584 then
		self:tween(self.blackSquare, { alpha = 1 }, 0.8)
	elseif beat == 593 and self.rip then
		self.rip.visible = true
	elseif beat == 597 then
		self:tween(self.blackSquare, { alpha = 0 }, 1)
	elseif beat == 980 or beat == 996 then
		self:tween(self.blackSquare, { alpha = 1 }, 0.1)
	elseif beat == 984 then
		self:tween(self.blackSquare, { alpha = 0 }, 1)
	end
end

function SonicPartyHard:onTime(_beat: number, step: number)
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
end

-- Psych turns the camera's zooming on when the opponent first sings; hp-drain.lua
function SonicPartyHard:opponentNoteHit(n: any)
	local play = self.play
	if not self.camZooming then
		self.camZooming = true
		play.cameraZoomRate = 4
	end
	if play.health > 0.4 then
		play.health -= 0.04
	end
end

-- Psych's accuracy: a sick counts whole, a good 0.67, a bad 0.34, a shit and a miss nothing
local WEIGHT = { sick = 1, good = 0.67, bad = 0.34, meh = 0, shit = 0 }
function SonicPartyHard:playerNoteHit(n: any)
	local kind = n.noteData and n.noteData.kind
	if kind == "hey" then
		local boy = self.stage:getCharacter("boy")
		if boy and boy.playAnimation and boy:hasAnimation("hey") then
			boy:playAnimation("hey", true, true)
		end
	end
	local j = n.judgement
	local r = if type(j) == "table" then j.rating else j
	self.weighted += WEIGHT[r or "sick"] or 0
	self.played += 1
end

function SonicPartyHard:playerNoteMiss(n: any)
	local kind = n.noteData and n.noteData.kind
	if kind == "podoboo" then
		return
	end
	self.misses += 1
	self.played += 1
end

-- podoboo notes may go by
function SonicPartyHard:cancelsMiss(n: any): boolean
	local kind = n.noteData and n.noteData.kind
	return kind == "podoboo"
end

function SonicPartyHard:holdsStart(dt: number): boolean
	local v = self.introVideo
	if not v then
		return false
	end
	if not v.started then
		v.started = true
		dt = 0
		local sound = Cutscene.soundOf("introsonic")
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
		self:endIntro()
		return false
	end
	return true
end

function SonicPartyHard:endIntro()
	local v = self.introVideo
	if not v then
		return
	end
	v.cutscene:destroy()
	if v.sound and typeof(v.sound) == "Instance" then
		pcall(function()
			(v.sound :: any):Stop()
		end)
	end
	self.introVideo = nil
	self.play.hudLayer.Visible = true
end

function SonicPartyHard:setPaused(on: boolean)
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

function SonicPartyHard:update(dt: number, _songPos: number)
	local play = self.play
	if not self.arrowsPlaced and play.playerStrumline then
		self:placeArrows()
		self.arrowsPlaced = true
	end
	if play.opponentStrumline and not play.middlescrolled then
		play.opponentStrumline.hidden = true
	end
	-- camera.lua: the camera's spot every frame
	local step = 0
	local Conductor = require(Funkin.Engine.Conductor) :: any
	if Conductor.instance then
		step = Conductor.instance.currentStep or 0
	end
	local at = if step >= FOLLOW_STEP then FOLLOW_B else FOLLOW_A
	play.camGame:follow(at[1], at[2], 0.04) -- Psych eases the camera to camFollow (elapsed * 2.4)
	-- camZooming: the zoom eases to defaultCamZoom, and the bop adds 0.015 to it
	if self.camZooming then
		local k = math.exp(-dt * 3.125)
		play.currentCameraZoom = self.targetZoom + (play.currentCameraZoom - self.targetZoom) * k
		play.cameraBopIntensity = 1 + 0.015 / math.max(play.currentCameraZoom, 0.01)
	end
	if self.card and self.card.visible then
		self.card:update(dt)
	end
	if self.rip and self.rip.visible then
		self.rip:update(dt)
	end
	if play.hud then
		play.hud.barAlpha = 0
		play.hud.scoreTextAlpha = 0
	end
end

function SonicPartyHard:render(camera: any)
	local b = self.blackSquare
	b:render(self.screen)
	b.gui.Visible = b.alpha > 0
	if self.rip then
		self.rip:render(camera)
		self.rip.gui.Visible = self.rip.visible
	end
end

local function fmtTime(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- Highscore.floorDecimal(x, 2), written the way Haxe writes a number
local function percent(x: number): string
	local v = math.floor(x * 100) / 100
	local s = string.format("%.2f", v)
	s = string.gsub(s, "0+$", "")
	s = string.gsub(s, "%.$", "")
	return s
end

local function placeText(t: any, camera: any, x: number, y: number)
	Sprite.place(t.label, camera, x, y, 0, 0)
	t.zoom.Scale = if camera and camera.zoom then camera.zoom else 1
end

function SonicPartyHard:renderHud(camera: any)
	local play = self.play
	-- (with the phone's arrow buttons your arrows sit at the bottom, so the panel would stand empty)
	self.panel.visible = not play.arrowControls
	self.panel:render(camera)
	-- the fill: the opponent's colour left of the split, the player's right of it (the split measured
	-- against the video at full health / 2)
	local p = math.clamp((play.health or 1) / 2, 0, 1)
	local split = math.clamp(10.8 + 271 * (1 - p), FILL_L, FILL_R)
	local function gx(px: number): number
		return BAR_X + px * BAR_SCALE
	end
	local top, h = BAR_Y + HUD_DY + FILL_T * BAR_SCALE, (FILL_B - FILL_T) * BAR_SCALE
	Sprite.place(self.fillL, camera, gx(FILL_L), top, (split - FILL_L) * BAR_SCALE, h)
	Sprite.place(self.fillR, camera, gx(split), top, (FILL_R - split) * BAR_SCALE, h)
	self.fillL.Visible = split > FILL_L
	self.fillR.Visible = split < FILL_R
	self.bar:render(camera)
	-- the texts
	local score = math.floor((play.songScore or 0) + 0.5)
	self.scoreText.label.Text = "Score: " .. tostring(score)
	placeText(self.scoreText, camera, SCORE_X, SCORE_Y + HUD_DY)
	local acc = if self.played > 0 then percent(self.weighted / self.played * 100) .. "%" else "?"
	self.missText.label.Text = "Misses: " .. tostring(self.misses) .. " | Acc: " .. acc
	placeText(self.missText, camera, MISSES_X, MISSES_Y + HUD_DY)
	local Conductor = require(Funkin.Engine.Conductor) :: any
	local songLen = (if play.songAudio then play.songAudio:length() else 0) / 1000
	local pos = math.max(0, (Conductor.instance and Conductor.instance.songPosition or 0) / 1000)
	self.timeText.label.Text = fmtTime(songLen - pos)
	Sprite.place(self.timeText.label, camera, TIME_CX - 200, TIME_Y + HUD_DY, 400, 40)
	self.timeText.label.Size = UDim2.fromScale(400 / GAME_W, 40 / GAME_H)
	self.timeText.zoom.Scale = if camera and camera.zoom then camera.zoom else 1
	-- camOther: the card and the flash
	local screen = self.screen
	if self.card then
		local c = self.card
		if c.visible then
			-- stretched over the whole 4:3 screen
			c.scaleX, c.scaleY = 960 / 459, 720 / 359
			c:updateHitbox()
			c.x, c.y = SIDE, 0
		end
		c:render(screen)
		c.gui.Visible = c.visible == true
	end
	local f = self.flash
	f.alpha = self.flashAlpha.a
	f:render(screen)
	f.gui.Visible = f.alpha > 0
end

function SonicPartyHard:setVisible(on: boolean)
	for _, s in { self.blackSquare, self.rip, self.panel, self.bar, self.card, self.flash } do
		if s and s.gui then
			s.gui.Visible = on and s.visible ~= false and s.alpha > 0
		end
	end
	self.fillL.Visible = on
	self.fillR.Visible = on
	for _, t in { self.scoreText, self.missText, self.timeText } do
		t.label.Visible = on
	end
end

function SonicPartyHard:destroy()
	for _, h in self.tweens do
		h:cancel()
	end
	table.clear(self.tweens)
	if self.introVideo then
		self:endIntro()
	end
	for _, s in { self.blackSquare, self.rip, self.panel, self.bar, self.card, self.flash } do
		if s then
			s:destroy()
		end
	end
	self.fillL:Destroy()
	self.fillR:Destroy()
	for _, t in { self.scoreText, self.missText, self.timeText } do
		t.label:Destroy()
	end
	for _, f in self.sideBars do
		f:Destroy()
	end
end

return SonicPartyHard
