--!strict
-- FpsCounter: Funkin's debug display (openfl FPS): the frame rate and the memory in use, small white
-- text in the top-left corner over everything. Debug Display in the options turns it on and off.

local Stats = game:GetService("Stats")

local Preferences = require(script.Parent.Preferences)

local FpsCounter = {}

local UPDATE_EVERY = 0.5 -- seconds between two updates of the text

function FpsCounter.create(screen: Instance): any
	local label = Instance.new("TextLabel")
	label.Name = "FpsCounter"
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromOffset(10, 3)
	label.Size = UDim2.fromOffset(300, 40)
	label.Font = Enum.Font.Arial
	label.TextSize = 12
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.6
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.ZIndex = 100000000
	label.Text = ""
	label.Parent = screen
	local self = { label = label, frames = 0, time = 0 }
	function self.update(dt: number)
		label.Visible = Preferences.debugDisplay == true
		self.frames += 1
		self.time += dt
		if self.time >= UPDATE_EVERY then
			local fps = math.floor(self.frames / self.time + 0.5)
			local mem = 0
			pcall(function()
				mem = Stats:GetTotalMemoryUsageMb()
			end)
			label.Text = string.format("FPS: %d\nRAM: %d mb", fps, math.floor(mem))
			self.frames, self.time = 0, 0
		end
	end
	return self
end

return FpsCounter
