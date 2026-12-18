--!strict
-- Canvas: a 1280 x 720 game screen, scaled to fit the player's window with
-- black bars, the same way Funkin letterboxes on desktop.

local Players = game:GetService("Players")

local Canvas = {}
Canvas.WIDTH = 1280
Canvas.HEIGHT = 720

function Canvas.create(): (ScreenGui, Frame)
	local gui = Instance.new("ScreenGui")
	gui.Name = "Funkin"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 10

	-- black behind everything (covers the 3D world and the bars)
	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.new(0, 0, 0)
	backdrop.BorderSizePixel = 0
	backdrop.ZIndex = 0
	backdrop.Parent = gui

	local screen = Instance.new("Frame")
	screen.Name = "Screen"
	screen.AnchorPoint = Vector2.new(0.5, 0.5)
	screen.Position = UDim2.fromScale(0.5, 0.5)
	screen.Size = UDim2.fromOffset(Canvas.WIDTH, Canvas.HEIGHT)
	screen.BackgroundColor3 = Color3.new(0, 0, 0)
	screen.BorderSizePixel = 0
	screen.ClipsDescendants = true
	screen.ZIndex = 1
	screen.Parent = gui

	local scale = Instance.new("UIScale")
	scale.Parent = screen

	local function refit()
		local size = gui.AbsoluteSize
		if size.X > 0 and size.Y > 0 then
			scale.Scale = math.min(size.X / Canvas.WIDTH, size.Y / Canvas.HEIGHT)
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit)

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	refit()
	return gui, screen
end

return Canvas
