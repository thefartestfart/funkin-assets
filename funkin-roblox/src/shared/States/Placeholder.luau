--!strict
-- Placeholder: a plain "not built yet" screen for menus that don't exist yet,
-- so every main menu button can be tested end to end.
--
--   as a screen:   manager:switch(Placeholder, { title = "OPTIONS" })
--                  BACK returns to the main menu with the wipe.
--                  With isTitle = true it stands in for the title screen: ACCEPT goes to the main menu.
--   as an overlay: Placeholder.overlay(layer, "FREEPLAY", onClose)  (used for Freeplay)

local Funkin = script.Parent.Parent
local Audio = require(Funkin.Engine.Audio)
local Controls = require(Funkin.Engine.Controls)

local Placeholder = {}
Placeholder.__index = Placeholder
Placeholder.persistentUpdate = true

local function makeText(parent: Instance, title: string, hint: string, dim: boolean): Frame
	local frame = Instance.new("Frame")
	frame.Name = "Placeholder"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.new(0, 0, 0)
	frame.BackgroundTransparency = if dim then 0.35 else 0
	frame.BorderSizePixel = 0
	frame.ZIndex = 50000

	local big = Instance.new("TextLabel")
	big.BackgroundTransparency = 1
	big.Size = UDim2.fromScale(1, 0.2)
	big.Position = UDim2.fromScale(0, 0.32)
	big.Font = Enum.Font.FredokaOne
	big.TextScaled = true
	big.TextColor3 = Color3.new(1, 1, 1)
	big.Text = title
	big.ZIndex = 50001
	big.Parent = frame

	local small = Instance.new("TextLabel")
	small.BackgroundTransparency = 1
	small.Size = UDim2.fromScale(1, 0.06)
	small.Position = UDim2.fromScale(0, 0.56)
	small.Font = Enum.Font.Code
	small.TextScaled = true
	small.TextColor3 = Color3.fromRGB(200, 200, 200)
	small.Text = hint
	small.ZIndex = 50001
	small.Parent = frame

	frame.Parent = parent
	return frame
end

function Placeholder.new(manager, args: any?)
	local self = setmetatable({}, Placeholder)
	self.manager = manager
	self.title = (args and args.title) or "NOT BUILT YET"
	self.isTitle = args and args.isTitle or false
	self.leaving = false
	return self
end

function Placeholder:create(layer: Frame)
	local hint = if self.isTitle
		then "not built yet - press Enter / Z / gamepad A for the main menu"
		else "not built yet - press X / Backspace / gamepad B to go back"
	self.gui = makeText(layer, self.title, hint, false)
end

function Placeholder:update(_dt: number)
	if self.leaving then
		return
	end
	local MainMenu = require(script.Parent.MainMenu) :: any
	if self.isTitle and Controls.justPressed("ACCEPT") then
		self.leaving = true
		Audio.playOnce("confirmMenu")
		self.manager:switch(MainMenu)
	elseif not self.isTitle and Controls.justPressed("BACK") then
		self.leaving = true
		Audio.playOnce("cancelMenu")
		self.manager:switch(MainMenu)
	end
end

function Placeholder:destroy()
	if self.gui then
		self.gui:Destroy()
	end
end

-- Overlay version for Freeplay (opens on top of the menu)
function Placeholder.overlay(layer: Frame, title: string, onClose: () -> ())
	local gui = makeText(layer, title, "not built yet - press X / Backspace / gamepad B to go back", true)
	local overlay = {}
	local closed = false
	function overlay.update(_self, _dt: number)
		if not closed and Controls.justPressed("BACK") then
			closed = true
			Audio.playOnce("cancelMenu")
			onClose()
		end
	end
	function overlay.destroy(_self)
		gui:Destroy()
	end
	return overlay
end

return Placeholder
