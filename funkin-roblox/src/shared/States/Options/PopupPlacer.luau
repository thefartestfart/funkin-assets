--!strict
-- PopupPlacer: Options > Preferences > Rating Position. A sample "SICK!!" with its combo under it,
-- drawn at the player's size; drag it (mouse or finger) or move it with the arrow keys to where the
-- rating pop-ups should go in every song. RESET puts them back on each song's own spot; BACK keeps
-- the spot. The game reads Preferences.popupMoved / popupX / popupY / popupScale (States/Play/Hud).

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local Audio = require(Engine.Audio)
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Controls = require(Engine.Controls)
local Preferences = require(Engine.Preferences)
local Sprite = require(Engine.Sprite)
local Page = require(script.Parent.Page)

local UserInputService = game:GetService("UserInputService")

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
-- the default spot of the rating's middle (Hud: 0.474 of the width, 0.45 of the height - 60)
local DEFAULT_X, DEFAULT_Y = GAME_W * 0.474, GAME_H * 0.45 - 60
local KEY_SPEED = 300 -- pixels a second with an arrow key held

local PopupPlacer = {}
PopupPlacer.__index = PopupPlacer

local function label(parent: Instance, text: string, x: number, y: number, w: number, size: number)
	local t = BitmapText.label("vcr")
	t.Position = UDim2.fromScale(x / GAME_W, y / GAME_H)
	t.Size = UDim2.fromScale(w / GAME_W, (size + 4) / GAME_H)
	t.TextSize = size
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextXAlignment = Enum.TextXAlignment.Center
	t.Outline = 3
	t.ZIndex = 20
	t.Text = text
	t.Parent = parent
	return t
end

function PopupPlacer.new(state: any)
	local self = setmetatable({}, PopupPlacer)
	Page.init(self, state, "PopupPlacer")
	local frame = self.frame

	-- a dark screen so the sample stands out, with a cross on the default spot
	local shade = Instance.new("Frame")
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	shade.BackgroundTransparency = 0.45
	shade.BorderSizePixel = 0
	shade.Size = UDim2.fromScale(1, 1)
	shade.ZIndex = 1
	shade.Parent = frame
	for _, v in { { 1, 24 }, { 24, 1 } } do
		local line = Instance.new("Frame")
		line.BackgroundColor3 = Color3.new(1, 1, 1)
		line.BackgroundTransparency = 0.5
		line.BorderSizePixel = 0
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.Position = UDim2.fromOffset(DEFAULT_X, DEFAULT_Y)
		line.Size = UDim2.fromOffset(v[1] * 2, v[2] * 2)
		line.ZIndex = 2
		line.Parent = frame
	end

	label(frame, "DRAG THE RATING WHERE YOU WANT IT", 0, 590, GAME_W, 28)
	label(frame, "ARROW KEYS MOVE IT    R OR RESET: EACH SONG'S OWN SPOT    BACK OR DONE: KEEP IT    SIZE: RATING SIZE", 0, 630, GAME_W, 20)

	-- RESET and DONE buttons (a click or a tap on them is read in pointer)
	local function button(text: string, x: number)
		local b = Instance.new("Frame")
		b.BackgroundColor3 = Color3.new(0, 0, 0)
		b.BackgroundTransparency = 0.3
		b.BorderSizePixel = 0
		b.Position = UDim2.fromOffset(x, 670)
		b.Size = UDim2.fromOffset(180, 40)
		b.ZIndex = 19
		b.Parent = frame
		label(frame, text, x, 678, 180, 24)
	end
	self.resetX, self.doneX = GAME_W / 2 - 200, GAME_W / 2 + 20
	button("RESET", self.resetX)
	button("DONE", self.doneX)

	self.sprites = {}
	self.dragging = nil :: any
	self.conns = {
		UserInputService.InputBegan:Connect(function(input: InputObject)
			self:pointer(input, "began")
		end),
		UserInputService.InputChanged:Connect(function(input: InputObject)
			self:pointer(input, "changed")
		end),
		UserInputService.InputEnded:Connect(function(input: InputObject)
			self:pointer(input, "ended")
		end),
	}
	return self
end

-- the spot the sample is drawn at (the default one until the player moves it)
function PopupPlacer:spot(): (number, number)
	if Preferences.popupMoved then
		return Preferences.popupX, Preferences.popupY
	end
	return DEFAULT_X, DEFAULT_Y
end

function PopupPlacer:resetSpot()
	Preferences.popupMoved = false
	Preferences.popupX, Preferences.popupY = 0, 0
	Audio.playOnce("scrollMenu")
end

function PopupPlacer:moveTo(x: number, y: number)
	Preferences.popupMoved = true
	Preferences.popupX = math.clamp(math.floor(x + 0.5), 0, GAME_W)
	Preferences.popupY = math.clamp(math.floor(y + 0.5), 0, GAME_H)
end

-- a mouse or finger position in game pixels
function PopupPlacer:toGame(input: InputObject): Vector2?
	local screen = self.frame:FindFirstAncestor("Screen") :: GuiObject?
	if not screen then
		return nil
	end
	local ap, as = screen.AbsolutePosition, screen.AbsoluteSize
	if as.X <= 0 or as.Y <= 0 then
		return nil
	end
	return Vector2.new((input.Position.X - ap.X) / as.X * GAME_W, (input.Position.Y - ap.Y) / as.Y * GAME_H)
end

function PopupPlacer:pointer(input: InputObject, phase: string)
	if not self.frame.Visible or not self.enabled then
		self.dragging = nil
		return
	end
	local t = input.UserInputType
	local isMouse = t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.MouseMovement
	if not isMouse and t ~= Enum.UserInputType.Touch then
		return
	end
	if phase == "began" and t ~= Enum.UserInputType.MouseMovement then
		local p = self:toGame(input)
		if not p then
			return
		end
		if p.Y >= 670 and p.Y <= 710 then
			if p.X >= self.resetX and p.X <= self.resetX + 180 then
				self:resetSpot()
			elseif p.X >= self.doneX and p.X <= self.doneX + 180 and self.state:currentPage() == self then
				self:exit()
				Audio.playOnce("cancelMenu")
			end
			return
		end
		if p.Y > 600 then
			return -- (the help text)
		end
		-- grabbed anywhere on the screen: the sample's middle keeps its distance from the finger
		local x, y = self:spot()
		self.dragging = { input = if t == Enum.UserInputType.Touch then input else nil, dx = x - p.X, dy = y - p.Y }
	elseif phase == "changed" and self.dragging then
		local d = self.dragging
		if (d.input and input ~= d.input) or (not d.input and t ~= Enum.UserInputType.MouseMovement) then
			return
		end
		local p = self:toGame(input)
		if p then
			self:moveTo(p.X + d.dx, p.Y + d.dy)
		end
	elseif phase == "ended" and self.dragging then
		local d = self.dragging
		if (d.input and input == d.input) or (not d.input and t == Enum.UserInputType.MouseButton1) then
			self.dragging = nil
		end
	end
end

function PopupPlacer:exit()
	self.dragging = nil
	Page.exit(self)
end

function PopupPlacer:onShown()
	self.dragging = nil
end

-- the sample: the default skin's SICK!! and a 000 combo, laid out like Hud.displayRating/displayCombo
function PopupPlacer:buildSprites()
	if #self.sprites > 0 then
		return
	end
	local function make(path: string, fallback: string, scale: number, cx: number, cy: number, isCorner: boolean)
		local s = Sprite.image(self.frame, path, Color3.new(0, 0, 0), Vector2.new(300, 120), fallback)
		if not s.data then
			s.gui.BackgroundTransparency = 1
		end
		s.scrollX, s.scrollY = 0, 0
		s.zIndex = 10
		s.scaleX, s.scaleY = scale, scale
		s:updateHitbox()
		local mx, my = cx, cy
		if isCorner then
			mx, my = cx + s.width / 2, cy + s.height / 2
		end
		table.insert(self.sprites, { sprite = s, scale = scale, dx = mx - DEFAULT_X, dy = my - DEFAULT_Y })
	end
	make("ui/popup/funkin/sick", "SICK!!", 0.65, DEFAULT_X, DEFAULT_Y, false)
	for loop = 1, 3 do
		make("ui/popup/funkin/num0", "0", 0.45, GAME_W * 0.507 - 36 * loop - 65, GAME_H * 0.44, true)
	end
end

function PopupPlacer:update(dt: number)
	if self.enabled and self.state:currentPage() == self then
		local mx = (if Controls.pressed("UI_RIGHT") then 1 else 0) - (if Controls.pressed("UI_LEFT") then 1 else 0)
		local my = (if Controls.pressed("UI_DOWN") then 1 else 0) - (if Controls.pressed("UI_UP") then 1 else 0)
		if mx ~= 0 or my ~= 0 then
			local x, y = self:spot()
			self:moveTo(x + mx * KEY_SPEED * dt, y + my * KEY_SPEED * dt)
		end
		if Controls.firstJustPressedKey() == Enum.KeyCode.R then
			self:resetSpot()
		end
		Page.updateEnabled(self)
	end
end

function PopupPlacer:render()
	self:buildSprites()
	local x, y = self:spot()
	local k = math.clamp((Preferences.popupScale or 100) / 100, 0.5, 2)
	for _, e in self.sprites do
		local s = e.sprite
		s.scaleX, s.scaleY = e.scale * k, e.scale * k
		s:updateHitbox()
		s.x = x + e.dx * k - s.width / 2
		s.y = y + e.dy * k - s.height / 2
		s:render(nil)
	end
end

function PopupPlacer:destroy()
	for _, c in self.conns do
		c:Disconnect()
	end
	for _, e in self.sprites do
		e.sprite:destroy()
	end
	self.sprites = {}
	self.frame:Destroy()
end

return PopupPlacer
