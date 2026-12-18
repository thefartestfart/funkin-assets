--!strict
-- Song events that mods bring along as scripts (scripts/events/*.hxc), done once here for any
-- song whose chart uses them. Corruption + Extras uses all of them.
--
--   FadeColorScreen                 the game or HUD fades to (or from) a colour
--   extra-events-cameraFadeEvent    the same, with a colour picked from a list and a time in steps
--   extra-events-cameraShakeEvent   the game and HUD shake for a number of steps
--   FlashZoom                       a white flash and a camera kick
--   PA HIGH EFFORT | FadeCharacter  a character fades to a given opacity over a number of steps
--   ChangePosition                  a character slides (or jumps) by x and y
--   healthDrain                     the opponent's notes take health, down to 10%
--   CinematicBarsEvent              black bars slide in from the top and bottom of the HUD
--   Subtitles                       a line of lyrics on the HUD for a number of beats
--   ShowImageEvent                  a picture slides onto the HUD, stays, then leaves
--   extra-events-playSoundEvent     a sound from the mod's sounds folder
--
-- Left out: ChromaticEvent and GlitchEvent (colour shaders), PlayVideo (videos), NoteSwapEvent,
-- StrumsSpinEvent, StrumAnimEvent and movePlayerStrumline (the arrows moving around).

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Clock = require(Funkin.Engine.Clock)
local Conductor = require(Funkin.Engine.Conductor)
local Names = require(Funkin.Engine.Names)
local ScreenFx = require(Funkin.Engine.ScreenFx)

local GAME_W, GAME_H = 1280, 720
local HEALTH_MAX = 2
local DRAIN_LIMIT = 10 / 100 * HEALTH_MAX
local SICK_BONUS = 1.5 / 100 * HEALTH_MAX
local HOLD_BONUS_PER_SECOND = 6 / 100 * HEALTH_MAX
local DEFAULT_BOP_INTENSITY = 1.015
local WHITE = Color3.new(1, 1, 1)

local KINDS = {
	FadeColorScreen = true,
	["extra-events-cameraFadeEvent"] = true,
	["extra-events-cameraShakeEvent"] = true,
	FlashZoom = true,
	["PA HIGH EFFORT | FadeCharacter"] = true,
	ChangePosition = true,
	healthDrain = true,
	CinematicBarsEvent = true,
	Subtitles = true,
	ShowImageEvent = true,
	["extra-events-playSoundEvent"] = true,
}

-- cameraFadeEvent's colour list
local FADE_COLORS = {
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
	Color3.fromRGB(0, 0, 0), -- transparent: nothing to see
	Color3.fromRGB(255, 255, 255),
	Color3.fromRGB(255, 255, 0),
}

-- FlxColor.fromString's colour names, and "#RRGGBB" / "0xAARRGGBB"
local NAMED = {
	BLACK = Color3.fromRGB(0, 0, 0),
	WHITE = Color3.fromRGB(255, 255, 255),
	RED = Color3.fromRGB(255, 0, 0),
	GREEN = Color3.fromRGB(0, 128, 0),
	LIME = Color3.fromRGB(0, 255, 0),
	BLUE = Color3.fromRGB(0, 0, 255),
	CYAN = Color3.fromRGB(0, 255, 255),
	MAGENTA = Color3.fromRGB(255, 0, 255),
	YELLOW = Color3.fromRGB(255, 255, 0),
	PURPLE = Color3.fromRGB(128, 0, 128),
	ORANGE = Color3.fromRGB(255, 165, 0),
	PINK = Color3.fromRGB(255, 192, 203),
	GRAY = Color3.fromRGB(128, 128, 128),
	BROWN = Color3.fromRGB(139, 69, 19),
}

local function parseColor(s: any): Color3
	local str = string.upper(tostring(s or "BLACK"))
	if NAMED[str] then
		return NAMED[str]
	end
	local hex = string.match(str, "^#?(%x%x%x%x%x%x)$") or string.match(str, "^0X%x%x(%x%x%x%x%x%x)$")
	if hex then
		return Color3.fromRGB(
			tonumber(string.sub(hex, 1, 2), 16) :: number,
			tonumber(string.sub(hex, 3, 4), 16) :: number,
			tonumber(string.sub(hex, 5, 6), 16) :: number
		)
	end
	return NAMED.BLACK
end

local function slotOf(name: any): string?
	local n = Names.clean(tostring(name or ""))
	if n == "boy" or n == "girl" or n == "dad" then
		return n
	end
	return nil
end

local function easeOf(name: string?): ((number) -> number)?
	if not name or name == "" or name == "INSTANT" then
		return nil
	end
	return (Clock.Ease :: any)[name] or Clock.Ease.linear
end

local ExtraEvents = {}
ExtraEvents.__index = ExtraEvents

function ExtraEvents.wants(play: any): boolean
	for _, e in play.chart.events or {} do
		if KINDS[e.kind] then
			return true
		end
	end
	return false
end

function ExtraEvents.new(play: any): any
	local self = setmetatable({}, ExtraEvents) :: any
	self.play = play
	self.clock = play.clock
	self.gameFx = ScreenFx.new(play.gameLayer, 2000000)
	self.hudFx = ScreenFx.new(play.hudLayer, 2000000)
	self.images = {}
	self.handles = {}

	-- FlashZoom's white sheet, over the game
	local flash = Sprite.solid(play.gameLayer, WHITE, GAME_W * 3, GAME_H * 3, "FlashZoom")
	flash.scrollX, flash.scrollY = 0, 0
	flash.x, flash.y = -GAME_W, -GAME_H
	flash.zIndex = 1999999
	flash.alpha = 0
	self.flash = flash

	-- the cinematic bars, on the HUD under the arrows
	self.bars = {}
	for i = 1, 2 do
		local bar = Sprite.solid(play.hudLayer, Color3.new(0, 0, 0), GAME_W, 1, "CinematicBar")
		bar.scrollX, bar.scrollY = 0, 0
		bar.zIndex = 0
		bar.scaleY = 0
		self.bars[i] = bar
	end

	-- the subtitles line
	local label = Instance.new("TextLabel")
	label.Name = "Subtitles"
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = WHITE
	label.TextStrokeTransparency = 0
	label.TextSize = 28
	label.TextWrapped = true
	label.Size = UDim2.fromOffset(GAME_W - 200, 80)
	label.Position = UDim2.fromOffset(100, GAME_H - 200)
	label.ZIndex = 1500000
	label.Visible = false
	label.Parent = play.hudLayer
	self.subtitle = label
	return self
end

function ExtraEvents:prefetch()
	local seen = {}
	for _, e in self.play.chart.events or {} do
		local v = e.value
		if e.kind == "ShowImageEvent" and type(v) == "table" and v.image and not seen[v.image] then
			seen[v.image] = true
			Assets.prefetch("Images", "shared/" .. tostring(v.image))
		elseif e.kind == "extra-events-playSoundEvent" and type(v) == "table" and v.audioName then
			Assets.prefetchSound("event_" .. tostring(v.audioName))
		end
	end
end

function ExtraEvents:track(h: any)
	table.insert(self.handles, h)
	return h
end

function ExtraEvents:reset()
	for _, h in self.handles do
		h:cancel()
	end
	self.handles = {}
	for _, img in self.images do
		img.sprite:destroy()
	end
	self.images = {}
	self.drain = 0
	self.gameFx.fadeAlpha, self.gameFx.fadeDuration = 0, 0
	self.hudFx.fadeAlpha, self.hudFx.fadeDuration = 0, 0
	self.clock:cancelTweensOf(self.flash)
	self.flash.alpha = 0
	for _, bar in self.bars do
		bar.scaleY = 0
	end
	self.subtitleEnd = nil
	self.subtitle.Visible = false
	self.shake = nil
	self.play.gameLayer.Position = UDim2.fromOffset(0, 0)
	self.play.hudLayer.Position = UDim2.fromOffset(0, 0)
	for _, slot in { "boy", "dad", "girl" } do
		local c = self.play.stage:getCharacter(slot)
		if c then
			self.clock:cancelTweensOf(c)
			c.alpha = 1
		end
	end
end

local function stepSeconds(steps: number): number
	return Conductor.instance:stepLengthMs() * steps / 1000
end

function ExtraEvents:showImage(v: any)
	local path = "shared/" .. tostring(v.image or "")
	if not Assets.hasData("Images", path) then
		return
	end
	local s = Sprite.image(self.play.hudLayer, path, WHITE, Vector2.new(16, 16), "ShowImage")
	local scale = tonumber(v.scale) or 1
	s.scaleX, s.scaleY = scale, scale
	s.scrollX, s.scrollY = 0, 0
	s.zIndex = tonumber(v.zindex) or 1000
	local w, h = s.frameWidth, s.frameHeight
	local function pos(kind: string?, tx: number, ty: number): (number, number)
		local cx, cy = (GAME_W - w) / 2, (GAME_H - h) / 2
		if kind == "up" then
			return cx, -GAME_H
		elseif kind == "upxy" then
			return cx + tx, -GAME_H + ty
		elseif kind == "down" then
			return cx, GAME_H
		elseif kind == "downxy" then
			return cx + tx, GAME_H + ty
		elseif kind == "left" then
			return -GAME_W, cy
		elseif kind == "leftxy" then
			return -GAME_W + tx, cy + ty
		elseif kind == "right" then
			return GAME_W, cy
		elseif kind == "rightxy" then
			return GAME_W + tx, cy + ty
		elseif kind == "center" then
			return cx, cy
		elseif kind == "centerxy" then
			return cx + tx, cy + ty
		end
		return tx, ty
	end
	local x, y = tonumber(v.x) or 0, tonumber(v.y) or 0
	s.x, s.y = pos(v.from or "center", x, y)
	local entry = { sprite = s }
	table.insert(self.images, entry)
	local fade = v.fade or "none"
	local fadeTime = tonumber(v.fadeTime) or 0.5
	if fade == "in" or fade == "inout" then
		s.alpha = 0
		self:track(self.clock:tweenProps(s, { alpha = 1 }, fadeTime))
	end
	local tx, ty = pos(v.to or "xy", x, y)
	if v.easein == "INSTANT" then
		s.x, s.y = tx, ty
	else
		self:track(
			self.clock:tweenProps(s, { x = tx, y = ty }, stepSeconds(tonumber(v.duration) or 1), easeOf(v.easein))
		)
	end
	local function remove()
		local i = table.find(self.images, entry)
		if i then
			table.remove(self.images, i)
			s:destroy()
		end
	end
	self:track(self.clock:wait(tonumber(v.stay) or 1, function()
		if fade == "out" or fade == "inout" then
			self:track(self.clock:tweenProps(s, { alpha = 0 }, fadeTime, nil, function()
				if v.easeout == "INSTANT" then
					remove()
				end
			end))
		end
		if v.easeout == "INSTANT" then
			if fade == "none" or fade == "in" then
				remove()
			end
		else
			local ex, ey = pos(v["end"] or "xy", tonumber(v.xEnd) or 0, tonumber(v.yEnd) or 0)
			self:track(
				self.clock:tweenProps(
					s,
					{ x = ex, y = ey },
					stepSeconds(tonumber(v.durationEnd) or 1),
					easeOf(v.easeout),
					remove
				)
			)
		end
	end))
end

function ExtraEvents:songEvent(e: any)
	local kind, v = e.kind, e.value
	if not KINDS[kind] or type(v) ~= "table" then
		return
	end
	local play = self.play
	if kind == "FadeColorScreen" then
		local fx = if v.hud then self.hudFx else self.gameFx
		fx:fade(parseColor(v.color), tonumber(v.time) or 1, v.fade_in == true, nil, v.force ~= false)
	elseif kind == "extra-events-cameraFadeEvent" then
		local fx = if v.applyToHud then self.hudFx else self.gameFx
		local code = tonumber(v.color) or 0
		local fadeIn = if v.shouldFadeIn == nil then true else v.shouldFadeIn == true
		if code == 11 then
			fx.fadeAlpha, fx.fadeDuration = 0, 0
		else
			fx:fade(FADE_COLORS[code] or FADE_COLORS[0], stepSeconds(tonumber(v.duration) or 4), fadeIn, nil, true)
		end
	elseif kind == "extra-events-cameraShakeEvent" then
		local dir = tonumber(v.direction) or 2
		self.shake = {
			game = tonumber(v.intensityCamGame) or 0.02,
			hud = tonumber(v.intensityCamHUD) or 0.01,
			x = dir ~= 1,
			y = dir ~= 0,
			left = stepSeconds(tonumber(v.duration) or 4),
		}
	elseif kind == "FlashZoom" then
		local intensity = tonumber(v.intensity) or 1
		play.cameraBopMultiplier = 1 + (DEFAULT_BOP_INTENSITY - 1) * intensity
		play.camHUD.zoom += (DEFAULT_BOP_INTENSITY - 1) * intensity * 2
		self.clock:cancelTweensOf(self.flash)
		self.flash.alpha = tonumber(v.flash) or 0.3
		self:track(self.clock:tweenProps(self.flash, { alpha = 0 }, tonumber(v.duration) or 1))
	elseif kind == "PA HIGH EFFORT | FadeCharacter" then
		local slot = slotOf(v.character)
		local c = if slot then play.stage:getCharacter(slot) else nil
		if c then
			local target = math.clamp(tonumber(v.opacityPercent) or 100, 0, 100) / 100
			local secs = stepSeconds(tonumber(v.duration) or 0)
			self.clock:cancelTweensOf(c)
			if secs <= 0 then
				c.alpha = target
			else
				self:track(self.clock:tweenProps(c, { alpha = target }, secs))
			end
		end
	elseif kind == "ChangePosition" then
		local c = play.stage:getCharacter(slotOf(v.char) or "boy")
		if c then
			local dx, dy = tonumber(v.x) or 0, tonumber(v.y) or 0
			if v.ease == "INSTANT" then
				c.x += dx
				c.y += dy
			else
				local ease = if v.ease == "linear" or not v.ease
					then Clock.Ease.linear
					else easeOf(
						tostring(v.ease)
							.. string.upper(string.sub(tostring(v.easeDir or "in"), 1, 1))
							.. string.sub(tostring(v.easeDir or "in"), 2)
					)
				self:track(
					self.clock:tweenProps(
						c,
						{ x = c.x + dx, y = c.y + dy },
						stepSeconds(tonumber(v.duration) or 1),
						ease
					)
				)
			end
		end
	elseif kind == "healthDrain" then
		self.drain = tonumber(v.mult) or 0
	elseif kind == "CinematicBarsEvent" then
		local color = parseColor("#" .. tostring(v.hexcolor or "000000"))
		local target = (GAME_H / 2) * (tonumber(v.size) or 0)
		for _, bar in self.bars do
			bar.color = color
			self.clock:cancelTweensOf(bar)
			if v.tweenBars == false then
				bar.scaleY = target
			else
				local secs = Conductor.instance:beatLengthMs() / 4 / 1000 * (tonumber(v.time) or 0)
				self:track(self.clock:tweenProps(bar, { scaleY = target }, secs, easeOf(v.tweenEase)))
			end
		end
	elseif kind == "Subtitles" then
		local line1, line2 = tostring(v.lyrics or ""), tostring(v.lyrics2 or "")
		self.subtitle.Text = if line2 ~= "" then line1 .. "\n" .. line2 else line1
		self.subtitle.Visible = self.subtitle.Text ~= ""
		self.subtitleEnd = Conductor.instance.songPosition
			+ Conductor.instance:beatLengthMs() * (tonumber(v.duration) or 4)
	elseif kind == "ShowImageEvent" then
		self:showImage(v)
	elseif kind == "extra-events-playSoundEvent" then
		Audio.playOnce("event_" .. tostring(v.audioName or ""), tonumber(v.vol) or 1)
	end
end

function ExtraEvents:opponentNoteHit(_n: any)
	if (self.drain or 0) > 0 then
		local play = self.play
		play.health = math.max(play.health - SICK_BONUS * self.drain, math.min(play.health, DRAIN_LIMIT))
	end
end

function ExtraEvents:onTime(_beat: number, _step: number) end
function ExtraEvents:playerNoteHit(_n: any) end
function ExtraEvents:playerNoteMiss(_n: any) end

function ExtraEvents:update(dt: number, songPos: number)
	local play = self.play
	self.gameFx:update(dt)
	self.hudFx:update(dt)
	-- the opponent's held notes drain health too
	if (self.drain or 0) > 0 and play.opponentStrumline then
		for _, h in play.opponentStrumline.holdNotes do
			if h.alive and h.hitNote and not h.missedNote and h.sustainLength > 0 then
				play.health =
					math.max(play.health - HOLD_BONUS_PER_SECOND * dt * self.drain, math.min(play.health, DRAIN_LIMIT))
			end
		end
	end
	if self.subtitleEnd and songPos >= self.subtitleEnd then
		self.subtitleEnd = nil
		self.subtitle.Visible = false
	end
	local sh = self.shake
	if sh then
		sh.left -= dt
		if sh.left <= 0 then
			self.shake = nil
			play.gameLayer.Position = UDim2.fromOffset(0, 0)
			play.hudLayer.Position = UDim2.fromOffset(0, 0)
		else
			local function offset(i: number): UDim2
				local dx = if sh.x then (math.random() * 2 - 1) * i * GAME_W else 0
				local dy = if sh.y then (math.random() * 2 - 1) * i * GAME_H else 0
				return UDim2.fromOffset(dx, dy)
			end
			play.gameLayer.Position = offset(sh.game)
			play.hudLayer.Position = offset(sh.hud)
		end
	end
	for _, bar in self.bars do
		bar.scaleY = math.max(bar.scaleY, 0)
	end
end

function ExtraEvents:render(camera: any)
	self.flash:render(nil)
end

function ExtraEvents:renderHud(camera: any)
	local top, bottom = self.bars[1], self.bars[2]
	for i, bar in self.bars do
		local h = bar.scaleY
		bar.gui.Size = UDim2.fromOffset(GAME_W, h)
		bar.gui.Position = UDim2.fromOffset(0, if i == 1 then 0 else GAME_H - h)
		bar.gui.Visible = h > 0.5
		bar.gui.BackgroundColor3 = bar.color or Color3.new(0, 0, 0)
	end
	local _ = top
	local _b = bottom
	for _, img in self.images do
		img.sprite:render(camera)
	end
end

function ExtraEvents:setVisible(on: boolean)
	if not on then
		self.subtitle.Visible = false
	end
end

function ExtraEvents:destroy()
	self:reset()
	self.gameFx:destroy()
	self.hudFx:destroy()
	self.flash:destroy()
	for _, bar in self.bars do
		bar:destroy()
	end
	self.subtitle:Destroy()
end

return ExtraEvents
