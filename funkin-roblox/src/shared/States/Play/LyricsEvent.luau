--!strict
-- The "Lyrics" chart event in songs from mods other than VS Sonic.exe Rerun (Rerun.luau has its own):
-- Smoke 'Em Out Struggle's Nerves and VS Sonic.exe 2.5's Too Slow, Prey and Final Escape.
-- One line of text until the next event (an empty line hides it). Each event may give the font,
-- size, colour, outline colour and size, the box's width and where it sits:
--   { lyric = "I'm gonna", font = "PressStart2P.ttf", size = 32, color = "#FF0000",
--     outlineColor = "#000000", borderSize = 1.5, width = 1200, x = 0, y = 0,
--     useHealthBarPosition = true }
-- Only the line is given in Nerves; it shows in VCR OSD Mono, white with a black outline, low on
-- the screen. Every font is drawn with the mod's own letters (tools/build_fonts.py).

local Funkin = script.Parent.Parent.Parent
local BitmapText = require(Funkin.Engine.BitmapText)
local Preferences = require(Funkin.Engine.Preferences)

local GAME_W, GAME_H = 1280, 720
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local DEFAULT_Y = 600 -- a line with no place of its own sits here (above the health bar)

-- the event's font names -> the fonts the build tool makes
local FONTS: { [string]: string } = {
	["pressstart2p.ttf"] = "pressstart",
	["pressstart2p"] = "pressstart",
	["vcr"] = "vcr",
	["vcr.ttf"] = "vcr",
	["vcr_osd_mono.ttf"] = "vcr",
	["sectar"] = "sectar",
	["sectar.ttf"] = "sectar",
	["nisesegasonic.ttf"] = "nisesega",
}

local function hexColor(v: any, default: Color3): Color3
	local hex = string.gsub(string.gsub(tostring(v or ""), "^#", ""), "^0x", "")
	if string.match(hex, "^%x%x%x%x%x%x%x%x$") then
		hex = string.sub(hex, 3) -- 0xAARRGGBB
	end
	if string.match(hex, "^%x%x%x%x%x%x$") then
		return Color3.fromRGB(
			tonumber(string.sub(hex, 1, 2), 16) or 255,
			tonumber(string.sub(hex, 3, 4), 16) or 255,
			tonumber(string.sub(hex, 5, 6), 16) or 255
		)
	end
	return default
end

local LyricsEvent = {}
LyricsEvent.__index = LyricsEvent

-- true when the song's chart has a "Lyrics" event and no other script shows them
function LyricsEvent.wants(play: any, rerun: boolean): boolean
	if rerun or play.customVersus then
		return false
	end
	for _, e in (play.chart and play.chart.events) or {} do
		if e.e == "Lyrics" or e.kind == "Lyrics" then
			return true
		end
	end
	return false
end

function LyricsEvent.new(play: any): any
	local self = setmetatable({}, LyricsEvent) :: any
	self.play = play
	self.labels = {} :: { [string]: any }
	self.shown = nil
	return self
end

function LyricsEvent:label(font: string): any
	local t = self.labels[font]
	if not t then
		t = BitmapText.label(font)
		t.Name = "Lyrics"
		t.TextColor3 = WHITE
		t.OutlineColor = BLACK
		t.Outline = 2
		t.TextXAlignment = Enum.TextXAlignment.Center
		t.TextYAlignment = Enum.TextYAlignment.Top
		t.ZIndex = 1500
		t.Visible = false
		t.Parent = self.play.hudLayer
		self.labels[font] = t
	end
	return t
end

function LyricsEvent:songEvent(e: any)
	local kind = e.e or e.kind
	if kind ~= "Lyrics" then
		return
	end
	local v = e.v or e.value or {}
	if type(v) ~= "table" then
		v = { lyric = tostring(v) }
	end
	local text = tostring(v.lyric or v.v1 or v.value1 or "")
	local font = FONTS[string.lower(tostring(v.font or "vcr"))] or "vcr"
	local t = self:label(font)
	if self.shown and self.shown ~= t then
		self.shown.Visible = false
	end
	self.shown = t
	if text == "" or Preferences.subtitles == false then
		t.Visible = false
		return
	end
	local size = tonumber(v.size) or 32
	local width = math.min(tonumber(v.width) or GAME_W, GAME_W)
	t.TextSize = size
	t.TextColor3 = hexColor(v.color, WHITE)
	t.OutlineColor = hexColor(v.outlineColor, BLACK)
	t.Outline = tonumber(v.borderSize) or 2
	t.WrapWidth = width
	t.Text = text
	-- the box is centred across the screen (moved by x); the line sits above the health bar, or at y
	local x = (GAME_W - width) / 2 + (tonumber(v.x) or 0)
	local y
	if v.useHealthBarPosition then
		local bar = Preferences.downscroll and (GAME_H * 0.1) or (GAME_H * 0.9)
		y = bar - size - 24 + (tonumber(v.y) or 0)
	elseif v.y and tonumber(v.y) ~= 0 then
		y = tonumber(v.y) :: number
	else
		y = DEFAULT_Y
	end
	t.Position = UDim2.fromScale(x / GAME_W, y / GAME_H)
	t.Size = UDim2.fromScale(width / GAME_W, (size * 2.5) / GAME_H)
	t.Visible = true
end

-- the other calls every script gets: nothing to do here
function LyricsEvent:prefetch() end
function LyricsEvent:onTime(_beat: number, _step: number) end
function LyricsEvent:playerNoteHit(_n: any) end
function LyricsEvent:playerNoteMiss(_n: any) end
function LyricsEvent:opponentNoteHit(_n: any) end
function LyricsEvent:update(_dt: number, _songPos: number?) end
function LyricsEvent:render(_camera: any) end
function LyricsEvent:renderHud(_camera: any) end
function LyricsEvent:setVisible(on: boolean)
	if self.shown and not on then
		self.shown.Visible = false
	end
end

function LyricsEvent:reset()
	for _, t in self.labels do
		t.Visible = false
	end
	self.shown = nil
end

function LyricsEvent:destroy()
	for _, t in self.labels do
		t:Destroy()
	end
	table.clear(self.labels)
end

return LyricsEvent
