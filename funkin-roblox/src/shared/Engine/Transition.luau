--!strict
-- Transition: Funkin's black fade wipe between screens
-- (flixel-addons TransitionFade with the TransitionData set in Funkin's InitState).
--
--   "in"  : screen uncovers, black slides down and away      (1.0 s, direction 0,-1)
--   "out" : black slides down from the top and covers screen (0.7 s, direction 0, 1)
--
-- Both use a black block 1.4x the screen size with a soft gradient edge,
-- moving at a steady speed (no easing), exactly like the original.

local Canvas = require(script.Parent.Canvas)

local W, H = Canvas.WIDTH, Canvas.HEIGHT
local REGION_X = -200
local REGION_W = W * 1.4
local REGION_H = H * 1.4

local Transition = {}
Transition.__index = Transition

Transition.IN_DURATION = 1.0
Transition.OUT_DURATION = 0.7

function Transition.new(parent: Instance, mode: "in" | "out", onDone: (() -> ())?)
	local self = setmetatable({}, Transition)
	self.mode = mode
	self.duration = if mode == "in" then Transition.IN_DURATION else Transition.OUT_DURATION
	self.elapsed = 0
	self.onDone = onDone
	self.finished = false

	local block = Instance.new("Frame")
	block.Name = "Transition_" .. mode
	block.BackgroundColor3 = Color3.new(0, 0, 0)
	block.BorderSizePixel = 0
	block.ZIndex = 10000
	block.Size = UDim2.fromScale(REGION_W / W, REGION_H * 2 / H)

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90 -- top to bottom
	if mode == "in" then
		-- top half: clear -> black, bottom half: solid black
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 0),
		})
		self.fromY, self.toY = -REGION_H, H
	else
		-- top half: solid black, bottom half: black -> clear
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 1),
		})
		self.fromY, self.toY = -REGION_H * 2, 0
	end
	gradient.Parent = block
	block.Parent = parent
	self.gui = block
	self:_place(self.fromY)
	return self
end

function Transition:_place(y: number)
	self.gui.Position = UDim2.fromScale(REGION_X / W, y / H)
end

function Transition:update(dt: number)
	if self.finished then
		return
	end
	self.elapsed += dt
	local p = math.min(self.elapsed / self.duration, 1)
	self:_place(self.fromY + (self.toY - self.fromY) * p)
	if p >= 1 then
		self.finished = true
		if self.onDone then
			self.onDone()
		end
	end
end

function Transition:destroy()
	self.gui:Destroy()
end

return Transition
