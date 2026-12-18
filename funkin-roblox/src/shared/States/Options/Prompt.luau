--!strict
-- Prompt: Funkin's yes/no box (funkin.ui.Prompt): a dimmed screen, a yellow box
-- 100 px in from each edge, a message in the bold font and optional buttons.
--
--   local p = Prompt.new(parent, clock, text, { yes = "Delete", no = "Cancel" }, zIndex)
--   p.onYes = ...; p.onNo = ...; p.exists = true
--
-- Pass nil for buttons to get the "None" style (the controls page's prompts).

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local AtlasText = require(Engine.AtlasText)
local Canvas = require(Engine.Canvas)
local MenuList = require(script.Parent.MenuList)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local MARGIN = 100
local BACK_COLOR = Color3.fromRGB(0xFA, 0xFD, 0x6D)

local Prompt = {}
Prompt.__index = Prompt

local function rect(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	color: Color3,
	alpha: number,
	z: number
): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BorderSizePixel = 0
	f.BackgroundColor3 = color
	f.BackgroundTransparency = 1 - alpha
	f.Position = UDim2.fromScale(x / GAME_W, y / GAME_H)
	f.Size = UDim2.fromScale(w / GAME_W, h / GAME_H)
	f.ZIndex = z
	f.Parent = parent
	return f
end

function Prompt.new(parent: Instance, clock, text: string, buttons: { yes: string, no: string? }?, zIndex: number?)
	local self = setmetatable({}, Prompt)
	local z = zIndex or 1000
	self.exists = false
	self.onYes = nil :: (() -> ())?
	self.onNo = nil :: (() -> ())?
	self.zIndex = z

	-- FlxSubState(0x80000000): black at 50%
	self.dim = rect(parent, "PromptDim", 0, 0, GAME_W, GAME_H, Color3.new(0, 0, 0), 0.5, z)
	-- createBgFromMargin(100, 0xFFFAFD6D)
	self.back =
		rect(parent, "PromptBack", MARGIN, MARGIN, GAME_W - MARGIN * 2, GAME_H - MARGIN * 2, BACK_COLOR, 1, z + 1)

	self.field = AtlasText.new(parent, 0, MARGIN, text, "bold")
	self.field.scrollX, self.field.scrollY = 0, 0
	self.field.zIndex = z + 2
	self.field:screenCenterX()

	-- TextMenuList(Horizontal)
	self.buttons = MenuList.new(clock, "horizontal")
	if buttons then
		local list = self.buttons
		local yesButton
		yesButton = list:createItem(parent, 0, 0, buttons.yes, "bold", function()
			if self.onYes then
				self.onYes()
			end
		end)
		yesButton:screenCenterX()
		yesButton.y = GAME_H - yesButton.height - MARGIN
		if buttons.no then
			yesButton.x = GAME_W - yesButton.width - MARGIN
			local noButton = list:createItem(parent, MARGIN, 0, buttons.no, "bold", function()
				if self.onNo then
					self.onNo()
				end
			end)
			noButton.y = GAME_H - noButton.height - MARGIN
		end
		for _, b in list.items do
			b.scrollX, b.scrollY = 0, 0
			b.zIndex = z + 2
		end
	end
	return self
end

function Prompt:setText(text: string)
	self.field:setText(text)
	self.field:screenCenterX()
end

function Prompt:update(dt: number)
	if not self.exists then
		return
	end
	self.field:update(dt)
	self.buttons:update(dt)
end

function Prompt:render(camera)
	local shown = self.exists
	self.dim.Visible = shown
	self.back.Visible = shown
	self.field.visible = shown
	self.field:render(camera)
	for _, b in self.buttons.items do
		local wasVisible = b.visible
		if not shown then
			b.visible = false
		end
		b:render(camera)
		b.visible = wasVisible
	end
end

function Prompt:destroy()
	self.buttons:destroy()
	self.field:destroy()
	self.dim:Destroy()
	self.back:Destroy()
end

return Prompt
