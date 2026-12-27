--!strict
-- Smoke 'Em Out Struggle (mods/garcello/scripts), rewritten by hand.
--
--   characters/garcello*.hxc          the health bar's opponent side is purple
--   stages/strangeAlleyMorning.hxc    Fading: on beat 60 Garcello waves goodbye and fades away with his icon
--   stages/strangeAlleyErectSunset    Fading (Pico): on step 248 Garcello and his icon fade away and the
--                                     screen fades to black
--   stages/strangeAlleyErectRain      Nerves (Pico): six mist strips drift past (added light). The stage
--                                     script stops before it moves them up and down or starts the rain,
--                                     since the options module it asks has no "modShaders", so they stay
--                                     at their starting height, as in the mod
--   stages/strangeAlleyErectStorming  Release (Pico and Harder): the rain (heavier as the song goes on),
--                                     lightning with thunder that scares the boy and the girl, and on Harder
--                                     the white flashes and the black bars at set steps
--   data/songs/release/subtitles      the song's one subtitle line
--
-- Left out: the story dialogue and cutscenes (Story Mode cutscenes wait until asked for), the colour
-- shaders on the characters and the smoke's added light.

local Funkin = script.Parent.Parent.Parent
local BitmapText = require(Funkin.Engine.BitmapText)
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Names = require(Funkin.Engine.Names)
local ScreenFx = require(Funkin.Engine.ScreenFx)
local Preferences = require(Funkin.Engine.Preferences)

local GAME_W, GAME_H = 1280, 720
local PURPLE = Color3.fromRGB(0x8E, 0x40, 0xA5) -- COLOR_HEALTH_BAR_PURPLE
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local SONGS = { headache = true, nerves = true, release = true, fading = true }

-- strangeAlleyErectRain.hxc's mist: picture, scroll, zIndex, alpha, speed, scale (all start at -650, -100)
local MIST = {
	{ "shared/stages/harder/mistMid", 1.2, 2000, 0.6, 172, 1 },
	{ "shared/stages/harder/mistMid", 1.1, 2000, 0.6, 150, 1 },
	{ "shared/stages/harder/mistBack", 1.2, 2001, 0.8, -80, 1 },
	{ "shared/stages/harder/mistMid", 0.95, 900, 0.5, -50, 0.8 },
	{ "shared/stages/harder/mistBack", 0.8, 800, 1, 40, 0.7 },
	{ "shared/stages/harder/mistMid", 0.5, 700, 1, 20, 1.1 },
}
local MIST_GREY = 0x5c / 255 -- mist.color, added onto the scene

-- the rain picture made for Blazin (tools/make_blazin_rain.py), the same shader's streaks
local RAIN = "weekend1/phillyBlazin/rain"
local RAIN_TILE_W, RAIN_TILE_H = 1152, 2400
local RAIN_LAYERS = { 1.0, 1.8, 2.6, 4.8 }
local RAIN_STRENGTH = 0.28 -- at Blazin's intensity, 0.5
local RAIN_COLOR = Color3.fromRGB(0xCC, 0xD6, 0xF2)

-- release's subtitles (song-lyrics*.srt): variation -> { start s, end s, text }
local SUBTITLES = {
	default = { { 104.6, 106.266, "Tight bars, little man." } },
	pico = { { 104.6, 106.266, "Tight bars, little man." } },
	harder = { { 99.629, 100.629, "Tight bars, little man." } },
}

local Garcello = {}
Garcello.__index = Garcello

function Garcello.wants(play: any): boolean
	if play.customVersus then
		return false
	end
	local stageId = Names.clean(play.stage.id or "")
	return string.sub(stageId, 1, 12) == "strangeAlley" or SONGS[play.songId or ""] == true
end

function Garcello.new(play: any): any
	local self = setmetatable({}, Garcello) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.stageId = Names.clean(play.stage.id or "")
	self.song = play.songId
	self.variation = Names.clean(play.variation or "default")
	self.lastBeat, self.lastStep = nil :: number?, nil :: number?
	self.t = 0
	self.gameFx = ScreenFx.new(play.gameLayer, 1999999)
	self.overFx = ScreenFx.new(play.overlayLayer, 1999999)

	-- the purple health bar
	local dad = play.stage:getCharacter("dad")
	if dad and string.sub(dad.charId or "", 1, 8) == "garcello" and play.hud and play.hud.red then
		play.hud.red.BackgroundColor3 = PURPLE
	end

	if self.stageId == "strangeAlleyHarderRain" then
		self:makeMist()
	elseif self.stageId == "strangeAlleyHarderStorming" then
		self.storm = true
		if self.song == "release" then
			self.rainFrom, self.rainTo = 0.3, 0.5
			self:makeRain()
		end
		-- the black bars (SEOSScripts.triggerCinematics, 50 px)
		self.bars = {}
		for i = 1, 2 do
			local bar = Instance.new("Frame")
			bar.Name = "SEOSBar" .. i
			bar.BackgroundColor3 = BLACK
			bar.BorderSizePixel = 0
			bar.Size = UDim2.fromScale(1, 50 / GAME_H)
			bar.Position = UDim2.fromScale(0, if i == 1 then 0 else (GAME_H - 50) / GAME_H)
			bar.ZIndex = 1999990
			bar.Visible = false
			bar.Parent = play.overlayLayer
			self.bars[i] = bar
		end
	elseif self.stageId == "strangeAlleyHarderSunset" then
		-- blackOverlay ('blackness', scaled over the whole screen, on camCutscene)
		local black = Instance.new("Frame")
		black.Name = "SunsetBlack"
		black.BackgroundColor3 = BLACK
		black.BorderSizePixel = 0
		black.Size = UDim2.fromScale(1, 1)
		black.ZIndex = 1999980
		black.BackgroundTransparency = 1
		black.Parent = play.overlayLayer
		self.black = black
		self.blackAlpha = 0
	end

	-- the subtitle line (Subtitles.hx: VCR 30 px on a half-black box, 139 px up from the bottom)
	local subs = if self.song == "release" then SUBTITLES[self.variation] else nil
	if subs and Preferences.subtitles ~= false then
		self.subs = subs
		-- drawn with VCR OSD Mono's own letters (tools/build_fonts.py), like Subtitles.hx
		local box = BitmapText.label("vcr")
		box.Name = "Subtitles"
		box.BackgroundColor3 = BLACK
		box.BackgroundTransparency = 0.5
		box.BorderSizePixel = 0
		box.TextColor3 = WHITE
		box.TextSize = 30
		box.TextXAlignment = Enum.TextXAlignment.Center
		box.TextYAlignment = Enum.TextYAlignment.Center
		box.ZIndex = 1999970
		box.Visible = false
		box.Parent = play.overlayLayer
		self.subBox = box
	end
	return self
end

------------------------------------------------------------------------ the rain alley's mist

function Garcello:makeMist()
	self.mist = {}
	for _, m in MIST do
		if Assets.hasData("Images", m[1]) then
			-- added light can't be drawn here: the glow picture (white where the mist adds light), tinted
			-- the mist's grey, stands in for it
			local path, k, glowOk = m[1], 1, false
			if Assets.getImage(m[1] .. "Glow") then
				path, k, glowOk = m[1] .. "Glow", 5, true
			end
			local copies = {}
			for i = 1, 3 do
				local spr = Sprite.image(self.play.gameLayer, path, BLACK)
				spr.scaleX, spr.scaleY = m[6] * k, m[6] * k
				spr.scrollX, spr.scrollY = m[2], m[2]
				spr.zIndex = m[3]
				spr.color = if glowOk then Color3.new(MIST_GREY, MIST_GREY, MIST_GREY) else WHITE
				spr.alpha = m[4] * (if glowOk then 1 else MIST_GREY)
				spr.originX, spr.originY = 0, 0
				copies[i] = spr
			end
			table.insert(self.mist, { copies = copies, def = m })
		end
	end
end

function Garcello:updateMist()
	local cam = self.play.camGame
	for _, m in self.mist do
		local def = m.def
		local first = m.copies[1]
		local w = (first.frameWidth or 2048) * first.scaleX
		local x = -650 + def[5] * self.t
		local viewLeft = (cam and cam.scrollX or 0) * def[2]
		local start = x - math.ceil((x - viewLeft) / w) * w - w
		for i, spr in m.copies do
			spr.x = start + (i - 1) * w
			spr.y = -100
		end
	end
end

------------------------------------------------------------------------ the storm

function Garcello:makeRain()
	local data = Assets.getImage(RAIN)
	local tile = data and data.tiles and data.tiles[1]
	local id = tile and Assets.imageId(tile.key)
	if not id then
		return
	end
	local frame = Instance.new("Frame")
	frame.Name = "GarcelloRain"
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	frame.ClipsDescendants = true
	frame.ZIndex = 99999
	frame.Parent = self.play.gameLayer
	self.rainFrame = frame
	self.rain = {}
	for i, scale in RAIN_LAYERS do
		local label = Instance.new("ImageLabel")
		label.Name = "Layer" .. i
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.Image = id
		label.ImageColor3 = RAIN_COLOR
		label.ScaleType = Enum.ScaleType.Tile
		label.ZIndex = 99999 + i
		label.Parent = frame
		table.insert(self.rain, { label = label, scale = scale, y = (i - 1) * 977, x = (i - 1) * 613, w = 0, h = 0 })
	end
end

-- rainShader.intensity: from the start value to the end value over the song
function Garcello:rainIntensity(songPos: number): number
	local len = self.play.songAudio and self.play.songAudio:length() or 0
	local p = if len > 0 then math.clamp(songPos / len, 0, 1) else 0
	return self.rainFrom + (self.rainTo - self.rainFrom) * p
end

function Garcello:renderRain(camera: any)
	local zoom = camera and camera.zoom or 1
	local sx, sy = 0, 0
	if camera then
		sx, sy = camera.scrollX or 0, camera.scrollY or 0
	end
	local strength = RAIN_STRENGTH * (self.intensity or self.rainFrom) / 0.5
	for _, l in self.rain do
		local tw = RAIN_TILE_W / l.scale * zoom
		local th = RAIN_TILE_H / l.scale * zoom
		local dx = ((l.x - sx) * zoom) % tw
		local dy = ((l.y - sy) * zoom) % th
		if tw ~= l.w or th ~= l.h then
			l.w, l.h = tw, th
			Sprite.put(l.label, "Size", UDim2.fromScale((GAME_W + tw) / GAME_W, (GAME_H + th) / GAME_H))
			Sprite.put(l.label, "TileSize", UDim2.fromScale(tw / (GAME_W + tw), th / (GAME_H + th)))
		end
		Sprite.put(l.label, "Position", UDim2.fromScale((dx - tw) / GAME_W, (dy - th) / GAME_H))
		Sprite.put(l.label, "ImageTransparency", 1 - math.min(1, strength / l.scale))
	end
end

local function scare(c: any)
	if c and c.hasAnimation and c:hasAnimation("scared") then
		c:playAnimation("scared", true, true)
	end
end

-- doLightningStrike: thunder, a white flash on the game, and the boy and girl jump
function Garcello:lightning(playSound: boolean, beat: number)
	if playSound then
		Audio.playOnce("gar_thunder_" .. math.random(1, 2), 1)
	end
	if Preferences.flashingLights ~= false then
		self.gameFx:flash(WHITE, 0.5, nil, true)
	end
	self.strikeBeat = beat
	self.strikeOffset = math.random(8, 24)
	scare(self.stage:getCharacter("boy"))
	scare(self.stage:getCharacter("girl"))
end

-- forceLightningStrike: the loudest thunder and a flash over everything
function Garcello:forceLightning()
	Audio.playOnce("gar_thunder_1", 1)
	if Preferences.flashingLights ~= false then
		self.overFx:flash(WHITE, 0.7, nil, true)
	end
	scare(self.stage:getCharacter("boy"))
	scare(self.stage:getCharacter("girl"))
end

-- SEOSScripts.triggerCinematics(50, 1, "instant", false, true) and disableCinematics(1, "instant")
function Garcello:cinematics(on: boolean)
	local play = self.play
	if on == (self.cinematicsOn == true) then
		return
	end
	self.cinematicsOn = on
	for _, bar in self.bars or {} do
		bar.Visible = on
	end
	if play.hud then
		play.hud.barAlpha = if on then 0 else 1
		play.hud.scoreTextAlpha = if on then 0 else 1
	end
	-- the notes move toward the middle by the bar's size less 30
	local offset = (if Preferences.downscroll then -1 else 1) * 20 * (if on then 1 else -1)
	for _, line in { play.playerStrumline, play.opponentStrumline } do
		if line then
			line:setPosition(line.x, line.y + offset)
		end
	end
end

------------------------------------------------------------------------ hooks

function Garcello:prefetch()
	if self.storm then
		Assets.prefetch("Sounds", "gar_thunder_1")
		Assets.prefetch("Sounds", "gar_thunder_2")
	end
end

function Garcello:reset()
	self.t = 0
	self.lastBeat, self.lastStep = nil, nil
	self.strikeBeat, self.strikeOffset = 0, 8
	self.intensity = self.rainFrom
	self:cinematics(false)
	local dad = self.stage:getCharacter("dad")
	if self.faded and dad then
		dad.alpha = 1
	end
	if self.play.hud and self.play.hud.iconP2 then
		self.play.hud.iconP2.alpha = 1
	end
	self.faded = false
	if self.black then
		self.blackAlpha = 0
		self.black.BackgroundTransparency = 1
	end
	if self.fadeHandle then
		self.fadeHandle:cancel()
		self.fadeHandle = nil
	end
end

-- Garcello and his icon fade out over a second (and, at sunset, the black comes in)
function Garcello:fadeAway()
	local dad = self.stage:getCharacter("dad")
	local icon = self.play.hud and self.play.hud.iconP2
	self.faded = true
	self.fadeHandle = self.clock:tween(1, 1, 0, nil, function(v)
		if dad then
			dad.alpha = v
		end
		if icon then
			icon.alpha = v
		end
		if self.black then
			self.blackAlpha = 1 - v
			self.black.BackgroundTransparency = v
		end
	end)
end

function Garcello:beatHit(beat: number)
	if self.stageId == "strangeAlleyMorning" and self.song == "fading" and beat == 60 then
		local dad = self.stage:getCharacter("dad")
		if dad and dad.playAnimation then
			dad:playAnimation("goodbye", false, true)
		end
		self:fadeAway()
	end
	if self.storm then
		if beat == 4 and self.song == "release" then
			self:lightning(false, beat)
		end
		if math.random() < 0.1 and beat > (self.strikeBeat or 0) + (self.strikeOffset or 8) then
			self:lightning(true, beat)
		end
	end
end

function Garcello:stepHit(step: number)
	if self.stageId == "strangeAlleyHarderSunset" and self.song == "fading" and self.variation == "pico" then
		if step == 248 then
			self:fadeAway()
		end
	end
	if self.storm and self.song == "release" and self.variation == "harder" then
		if step == 287 or step == 292 or step == 296 or step == 300 or step == 303 or step == 879 then
			if Preferences.flashingLights ~= false then
				self.gameFx:flash(WHITE, 0.2, nil, true)
			end
		elseif step == 398 or step == 1103 then
			self:forceLightning()
			self:cinematics(true)
		elseif step == 465 or step == 1215 then
			self:forceLightning()
			self:cinematics(false)
		end
	end
end

function Garcello:onTime(beat: number, step: number)
	local last = self.lastStep
	if last == nil or step < last or step - last > 16 then
		last = step - 1
	end
	for s = last + 1, step do
		self:stepHit(s)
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

function Garcello:update(dt: number, songPos: number)
	self.t += dt
	self.gameFx:update(dt)
	self.overFx:update(dt)
	if self.mist then
		self:updateMist()
	end
	if self.rain then
		self.intensity = self:rainIntensity(songPos)
		local t = dt
		for _, l in self.rain do
			l.y += t * 18000 / (l.scale * l.scale)
		end
	end
	if self.subBox then
		local now = songPos / 1000
		local text = nil
		for _, s in self.subs do
			if now >= s[1] and now <= s[2] then
				text = s[3]
			end
		end
		local box = self.subBox
		if text then
			if box.Text ~= text then
				box.Text = text
				-- the box hugs the line (30 px VCR), with a little room around it
				local bounds = box.TextBounds
				local tw = if typeof(bounds) == "Vector2" and bounds.X > 0 then bounds.X else #text * 18
				local w, h = tw + 8, 36
				local y = if Preferences.downscroll then 139 else GAME_H - h - 139
				box.Size = UDim2.fromScale(w / GAME_W, h / GAME_H)
				box.Position = UDim2.fromScale((GAME_W - w) / 2 / GAME_W, y / GAME_H)
			end
			box.Visible = true
		else
			box.Visible = false
		end
	end
end

function Garcello:render(camera: any)
	if self.mist then
		for _, m in self.mist do
			for _, spr in m.copies do
				spr:render(camera)
			end
		end
	end
	if self.rain then
		self:renderRain(camera)
	end
end

function Garcello:renderHud(_camera: any) end
function Garcello:playerNoteHit(_n: any) end
function Garcello:playerNoteMiss(_n: any) end
function Garcello:songEvent(_e: any) end

function Garcello:setVisible(on: boolean)
	for _, m in self.mist or {} do
		for _, spr in m.copies do
			spr.gui.Visible = on
		end
	end
	if self.rainFrame then
		self.rainFrame.Visible = on
	end
	for _, bar in self.bars or {} do
		bar.Visible = on and self.cinematicsOn == true
	end
	if self.black then
		self.black.Visible = on
	end
	if self.subBox and not on then
		self.subBox.Visible = false
	end
end

function Garcello:destroy()
	for _, m in self.mist or {} do
		for _, spr in m.copies do
			spr:destroy()
		end
	end
	if self.rainFrame then
		self.rainFrame:Destroy()
	end
	for _, bar in self.bars or {} do
		bar:Destroy()
	end
	if self.black then
		self.black:Destroy()
	end
	if self.subBox then
		self.subBox:Destroy()
	end
	self.gameFx:destroy()
	self.overFx:destroy()
end

return Garcello
