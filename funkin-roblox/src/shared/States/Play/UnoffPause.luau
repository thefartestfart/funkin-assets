--!strict
-- Vs Sonic.exe Unofficial's own pause menu (its assets/exe/pause pictures and music/pause.ogg): a black
-- zigzag panel slides in from the right over a dim screen, the red PAUSE sign on top, the choices in the
-- mod's pixel letters, a line under the chosen one and the song's own mini Sonic beside it. The menu's
-- code is built into the game's exe and no video shows it, so it's laid out from its pictures (drawn 3
-- times as big, pixel for pixel, like the rest of the mod's pixel HUD).
-- Same calls as Pause.luau, so Play can use either.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local Assets = require(Engine.Assets)
local Audio = require(Engine.Audio)
local Camera = require(Engine.Camera)
local Clock = require(Engine.Clock)
local Controls = require(Engine.Controls)
local MobileControls = require(Engine.MobileControls)
local Sprite = require(Engine.Sprite)

local PIC = "unoff/script/"
local K = 3 -- pixel scale
local PANEL_W, PANEL_H = 136, 241
local PANEL_X = 1280 - PANEL_W * K
local ITEMS = {
	{ pic = "pause_continue", w = 65, action = "resume" },
	{ pic = "pause_restart", w = 55, action = "restart" },
	{ pic = "pause_options", w = 55, action = "options" },
	-- (the user asked for Botplay in every custom pause menu: the menu's own letters, "BOTPLAY ON" while on)
	{ pic = "pause_botplay", w = 55, action = "botplay", onPic = "pause_botplay_on", onW = 72 },
	{ pic = "pause_exit", w = 30, action = "exit" },
}
local ITEM_H = 11
local ITEM_X = 64 -- from the panel's left edge, in the picture's pixels (past the zigzag)
local ITEM_Y, ITEM_GAP = 78, 26
local MUSIC_FADE_IN_TIME = 5
local MUSIC_FINAL_VOLUME = 0.75

-- the mini Sonic for the song and who the opponent is now (assets/exe/pause/mini-sonics: "-2", "-3"
-- are a song's other opponents)
local MINI_BY_OPPONENT: { [string]: { [string]: string } } = {
	["triple-trouble-unofficial"] = { knux = "triple_trouble_3", eggman = "triple_trouble_5", beast = "triple_trouble_7" },
	["final-escape-unofficial"] = { fegrand = "final_escape_3", fefinale = "final_escape_3", rightfinale = "final_escape_3" },
	["fate-unofficial"] = { p3largo = "fate_3", p3scream = "fate_3", podrido = "fate_5" },
	["hellbent-unofficial"] = { hellbemnt = "hellbent_2" },
	["yourself-unofficial"] = { mirror = "yourself_2", lookalike = "yourself_3" },
	["manual-blast-unofficial"] = { scorched = "manual_blast_2" },
}
local MINI_BASE: { [string]: string } = { ["hollow-unofficial"] = "hollow_1" }

local function miniFor(songId: string?, opponent: string?): string?
	if not songId then
		return nil
	end
	local base = string.gsub(string.gsub(songId, "%-unofficial.*$", ""), "%-", "_")
	local byOpp = MINI_BY_OPPONENT[string.gsub(songId, "%-part%d+$", "")]
	if byOpp and opponent then
		for key, pic in byOpp do
			if string.find(opponent, key, 1, true) then
				return "pausemini_" .. pic
			end
		end
	end
	return "pausemini_" .. (MINI_BASE[songId] or base)
end

local UnoffPause = {}
UnoffPause.__index = UnoffPause

local function pic(parent: Instance, name: string, w: number, h: number, z: number): any
	local s = Sprite.image(parent, PIC .. name, Color3.new(0, 0, 0), Vector2.new(w, h))
	s.scrollX, s.scrollY = 0, 0
	s.pixelated = true
	s.scaleX, s.scaleY = K, K
	s:updateHitbox()
	s.zIndex = z
	return s
end

function UnoffPause.new(parent: Instance, clock: any, info: any)
	local self = setmetatable({}, UnoffPause) :: any
	self.clock = clock
	self.info = info
	self.allowInput = true
	self.camera = Camera.new()

	local root = Instance.new("Frame")
	root.Name = "UnoffPause"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = 3000000
	root.Parent = parent
	self.root = root

	local bg = Instance.new("Frame")
	bg.Name = "Background"
	bg.BackgroundColor3 = Color3.new(0, 0, 0)
	bg.BorderSizePixel = 0
	bg.Size = UDim2.fromScale(1, 1)
	bg.ZIndex = 5000
	bg.Parent = root
	self.bg = { gui = bg, alpha = 0 }
	clock:tweenProps(self.bg, { alpha = 0.6 }, 0.4, Clock.Ease.quartOut)

	self.panel = pic(root, "pause_separator", PANEL_W, PANEL_H, 5001)
	self.slide = { x = 1280 }
	clock:tweenProps(self.slide, { x = PANEL_X }, 0.4, Clock.Ease.quartOut)
	self.sign = pic(root, "pause_pauseText", 53, 33, 5002)
	self.underline = pic(root, "pause_selected", 103, 2, 5003)
	self.items = {}
	for i, it in ITEMS do
		self.items[i] = { sprite = pic(root, it.pic, it.w, ITEM_H, 5004), action = it.action, w = it.w }
		if it.onPic then
			self.items[i].onSprite = pic(root, it.onPic, it.onW, ITEM_H, 5004)
		end
	end
	local mini = miniFor(info and info.songId, info and info.opponent)
	if mini and not Assets.getImage(PIC .. mini) then
		mini = miniFor(info and info.songId, nil)
	end
	if mini then
		self.mini = pic(root, mini, 32, 32, 5005)
	end

	self.music = Audio.loadLoop("unoff_unoffpausemusic", 0)
	self.music:play(true)
	local len = self.music.sound.TimeLength
	if len > 0 then
		self.music:setTime(math.random() * len * 500)
	end
	self.music:fade(MUSIC_FADE_IN_TIME, 0, MUSIC_FINAL_VOLUME)

	self.currentEntry = 1
	self:changeSelection(0, true)
	return self
end

function UnoffPause:setMode(_mode: string)
	-- (Play calls this after Botplay is turned on or off; the chosen entry stays where it is)
	self:changeSelection(0, true)
end

function UnoffPause:changeSelection(change: number, silent: boolean?)
	local prev = self.currentEntry
	local n = #self.items
	self.currentEntry = ((self.currentEntry - 1 + change) % n) + 1
	if self.currentEntry ~= prev and not silent then
		Audio.playOnce("scrollMenu", 0.4)
	end
	for i, e in self.items do
		e.sprite.alpha = if i == self.currentEntry then 1 else 0.55
		if e.onSprite then
			e.onSprite.alpha = e.sprite.alpha
		end
	end
end

local function itemY(i: number): number
	return (ITEM_Y + (i - 1) * ITEM_GAP) * K
end

function UnoffPause:update(dt: number): (string?, any)
	if not self.allowInput then
		MobileControls.setTargets({})
		return nil, nil
	end
	local targets = {}
	for i in self.items do
		table.insert(targets, {
			x = PANEL_X + (ITEM_X - 30) * K,
			y = itemY(i) - 12,
			w = 110 * K,
			h = ITEM_H * K + 24,
			onTap = function()
				self.tapped = i
			end,
		})
	end
	MobileControls.setTargets(targets)
	local tapped = self.tapped
	self.tapped = nil
	local accept = Controls.justPressed("ACCEPT")
	if tapped then
		if tapped == self.currentEntry then
			accept = true
		else
			self:changeSelection(tapped - self.currentEntry)
		end
	end
	if Controls.justPressed("UI_UP") then
		self:changeSelection(-1)
	end
	if Controls.justPressed("UI_DOWN") then
		self:changeSelection(1)
	end
	if accept then
		return self.items[self.currentEntry].action, nil
	end
	if Controls.justPressed("BACK") then
		return "resume", nil
	end
	return nil, nil
end

function UnoffPause:setVisible(on: boolean)
	self.root.Visible = on
end

function UnoffPause:render()
	self.bg.gui.BackgroundTransparency = 1 - self.bg.alpha
	local cam = self.camera
	local x0 = self.slide.x
	self.panel.x, self.panel.y = x0, (720 - PANEL_H * K) / 2
	self.panel:render(cam)
	-- the sign over the middle of the panel's solid part (its zigzag is the first 14 pixels)
	local mid = x0 + (14 + (PANEL_W - 14) / 2) * K
	self.sign.x, self.sign.y = mid - 53 * K / 2, 22 * K
	self.sign:render(cam)
	local botOn = self.info and self.info.botplay == true
	for i, e in self.items do
		local spr = e.sprite
		if e.onSprite then
			-- the other picture is moved off the screen, so only one of the two shows
			local hide = if botOn then e.sprite else e.onSprite
			hide.x, hide.y = -2000, -2000
			hide:render(cam)
			if botOn then
				spr = e.onSprite
			end
		end
		spr.x, spr.y = x0 + ITEM_X * K, itemY(i)
		spr:render(cam)
	end
	local y = itemY(self.currentEntry)
	self.underline.x, self.underline.y = x0 + (ITEM_X - 36) * K, y + (ITEM_H + 3) * K
	self.underline:render(cam)
	if self.mini then
		self.mini.x, self.mini.y = x0 + (ITEM_X - 36) * K, y + (ITEM_H - 32) * K
		self.mini:render(cam)
	end
end

function UnoffPause:destroy()
	self.clock:cancelTweensOf(self.bg)
	self.clock:cancelTweensOf(self.slide)
	for _, e in self.items do
		e.sprite:destroy()
		if e.onSprite then
			e.onSprite:destroy()
		end
	end
	self.panel:destroy()
	self.sign:destroy()
	self.underline:destroy()
	if self.mini then
		self.mini:destroy()
	end
	self.music:destroy()
	self.root:Destroy()
end

return UnoffPause
