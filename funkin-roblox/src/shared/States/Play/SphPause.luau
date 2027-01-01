--!strict
-- Sonic Party Hard's own pause menu (its engine's PauseSubState with pause_assets): the zigzag panel slides in
-- from the right over a dim screen, the PAUSE sign on top, the choices in its SUPEB font and the running
-- pixel Sonic beside the chosen one. No gameplay video shows this menu, so it's laid out from its pictures;
-- its choices are the engine's own (Continue, Restart, Exit) with the Options entry every pause menu has.
-- Same calls as Pause.luau, so Play can use either.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local Audio = require(Engine.Audio)
local BitmapText = require(Engine.BitmapText)
local Camera = require(Engine.Camera)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Controls = require(Engine.Controls)
local MobileControls = require(Engine.MobileControls)
local Sprite = require(Engine.Sprite)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
-- the mod's 1280 x 960 screen, shown 0.75 as big between black bars
local VIEW = 0.75
local SIDE = (GAME_W - 960) / 2
local function sx(x: number): number
	return SIDE + x * VIEW
end
local function sy(y: number): number
	return y * VIEW
end

local PANEL_W, PANEL_H = 1562, 2466
local PANEL_SCALE = 960 / PANEL_H
local PANEL_X = 1280 - PANEL_W * PANEL_SCALE
local SIGN_W, SIGN_H, SIGN_SCALE = 682, 358, 0.6
local ITEM_X, ITEM_Y, ITEM_GAP, ITEM_SIZE = 870, 340, 115, 48

local MUSIC_FADE_IN_TIME = 5
local MUSIC_FINAL_VOLUME = 0.75

local SphPause = {}
SphPause.__index = SphPause

function SphPause.new(parent: Instance, clock: any, info: any)
	local self = setmetatable({}, SphPause) :: any
	self.clock = clock
	self.info = info
	self.allowInput = true
	self.camera = Camera.new()

	local root = Instance.new("Frame")
	root.Name = "SphPause"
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

	local panel = Sprite.image(root, "shared/sph/pause/pauseBG", Color3.new(0.1, 0, 0.6), Vector2.new(PANEL_W, PANEL_H))
	panel.scrollX, panel.scrollY = 0, 0
	panel.zIndex = 5001
	self.panel = panel
	self.slide = { x = 1280 }
	clock:tweenProps(self.slide, { x = PANEL_X }, 0.4, Clock.Ease.quartOut)

	local sign = Sprite.image(root, "shared/sph/pause/pauseText", Color3.new(0.1, 0, 0.6), Vector2.new(SIGN_W, SIGN_H))
	sign.scrollX, sign.scrollY = 0, 0
	sign.zIndex = 5002
	self.sign = sign

	local cursor = Sprite.atlas(root, "shared/sph/pause/sonic", "")
	cursor:addByPrefix("run", "sonic", 12, true)
	cursor:play("run", true)
	cursor.scrollX, cursor.scrollY = 0, 0
	cursor.zIndex = 5003
	self.cursor = cursor

	self.music = Audio.loadLoop("breakfast", 0)
	self.music:play(true)
	local len = self.music.sound.TimeLength
	if len > 0 then
		self.music:setTime(math.random() * len * 500)
	end
	self.music:fade(MUSIC_FADE_IN_TIME, 0, MUSIC_FINAL_VOLUME)

	self.entries = {}
	self.currentEntry = 1
	self:setMode("standard")
	return self
end

function SphPause:setMode(_mode: string)
	for _, e in self.entries do
		e.label:Destroy()
	end
	self.entries = {}
	self.mode = "standard"
	local list = {
		{ label = "Continue", action = "resume" },
		{ label = "Restart", action = "restart" },
		{ label = "Options", action = "options" },
		-- (the user asked for Botplay in every custom pause menu)
		{ label = if self.info and self.info.botplay then "Botplay: On" else "Botplay: Off", action = "botplay" },
		{ label = "Exit", action = "exit" },
	}
	local keep = self.currentEntry
	for i, item in list do
		local t = BitmapText.label("supeb")
		t.Name = "SphPauseItem" .. i
		t.TextSize = ITEM_SIZE * VIEW
		t.TextColor3 = Color3.new(1, 1, 1)
		t.OutlineColor = Color3.new(0, 0, 0)
		t.Outline = 2
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.TextYAlignment = Enum.TextYAlignment.Top
		t.ZIndex = 5004
		t.Text = item.label
		t.Parent = self.root
		table.insert(self.entries, { label = t, action = item.action, y = ITEM_Y + (i - 1) * ITEM_GAP })
	end
	self.currentEntry = if keep and keep <= #self.entries then keep else 1
	self:changeSelection(0, true)
end

function SphPause:changeSelection(change: number, silent: boolean?)
	local prev = self.currentEntry
	local n = #self.entries
	self.currentEntry = ((self.currentEntry - 1 + change) % n) + 1
	if self.currentEntry ~= prev and not silent then
		Audio.playOnce("scrollMenu", 0.4)
	end
	for i, e in self.entries do
		e.label.TextTransparency = if i == self.currentEntry then 0 else 0.4
	end
end

function SphPause:update(dt: number): (string?, any)
	self.cursor:update(dt)
	if not self.allowInput then
		MobileControls.setTargets({})
		return nil, nil
	end
	local targets = {}
	for i, e in self.entries do
		table.insert(targets, {
			x = sx(ITEM_X) - 20,
			y = sy(e.y) - 10,
			w = 300,
			h = ITEM_SIZE * VIEW + 20,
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
		return self.entries[self.currentEntry].action, nil
	end
	if Controls.justPressed("BACK") then
		return "resume", nil
	end
	return nil, nil
end

function SphPause:setVisible(on: boolean)
	self.root.Visible = on
end

function SphPause:render()
	self.bg.gui.BackgroundTransparency = 1 - self.bg.alpha
	local cam = self.camera
	local panel = self.panel
	panel.scaleX, panel.scaleY = PANEL_SCALE * VIEW, PANEL_SCALE * VIEW
	panel:updateHitbox()
	panel.x, panel.y = sx(self.slide.x), 0
	panel:render(cam)
	local sign = self.sign
	sign.scaleX, sign.scaleY = SIGN_SCALE * VIEW, SIGN_SCALE * VIEW
	sign:updateHitbox()
	-- over the middle of the panel's coloured part (its zigzag starts 361 pixels in)
	local mid = self.slide.x + (361 + (PANEL_W - 361) / 2) * PANEL_SCALE
	sign.x, sign.y = sx(mid - SIGN_W * SIGN_SCALE / 2), sy(40)
	sign:render(cam)
	local dx = self.slide.x - PANEL_X
	for _, e in self.entries do
		local t = e.label
		t.Position = UDim2.fromScale(sx(ITEM_X + dx) / GAME_W, sy(e.y) / GAME_H)
		t.Size = UDim2.fromScale(400 / GAME_W, ITEM_SIZE / GAME_H)
	end
	local cur = self.entries[self.currentEntry]
	local c = self.cursor
	c.scaleX, c.scaleY = 2.5 * VIEW, 2.5 * VIEW
	c:updateHitbox()
	if cur then
		c.x, c.y = sx(ITEM_X + dx - 75), sy(cur.y - 14)
	end
	c:render(cam)
	-- the black bars beside the 4:3 picture stay
end

function SphPause:destroy()
	self.clock:cancelTweensOf(self.bg)
	self.clock:cancelTweensOf(self.slide)
	for _, e in self.entries do
		e.label:Destroy()
	end
	self.panel:destroy()
	self.sign:destroy()
	self.cursor:destroy()
	self.music:destroy()
	self.root:Destroy()
end

return SphPause
