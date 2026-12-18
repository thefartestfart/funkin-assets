--!strict
-- StateManager: switches between screens ("states") with Funkin's fade wipe,
-- like FlxG.switchState + FlxTransitionableState.
--
-- A state module looks like:
--   local MyState = {}; MyState.__index = MyState
--   function MyState.new(manager, args) ... end
--   function MyState:create(layer: Frame) ... end   -- build the GUI inside `layer`
--   function MyState:update(dt) ... end             -- called every frame
--   function MyState:destroy() ... end
--   MyState.persistentUpdate = true  -- keep updating while a wipe plays (optional)

local Audio = require(script.Parent.Audio)
local Controls = require(script.Parent.Controls)
local Transition = require(script.Parent.Transition)

local StateManager = {}
StateManager.__index = StateManager

function StateManager.new(screen: Frame)
	local self = setmetatable({}, StateManager)
	self.screen = screen
	self.current = nil :: any
	self.layer = nil :: Frame?
	self.transition = nil :: any
	self.switching = false
	return self
end

-- opts.skipTransOut / opts.skipTransIn: skip the wipe (Freeplay does this in the original)
function StateManager:switch(stateModule: any, args: any?, opts: { skipTransOut: boolean?, skipTransIn: boolean? }?)
	if self.switching then
		return
	end
	local o = opts or {}

	local function doSwitch()
		-- MusicBeatState.startOutro stops sound effects (music keeps going)
		Audio.stopAllSounds()
		if self.current then
			self.current:destroy()
			self.current = nil
		end
		if self.layer then
			self.layer:Destroy()
		end
		local layer = Instance.new("Frame")
		layer.Name = "State"
		layer.BackgroundTransparency = 1
		layer.Size = UDim2.fromScale(1, 1)
		layer.ZIndex = 1
		layer.Parent = self.screen
		self.layer = layer

		local state = stateModule.new(self, args)
		self.current = state
		state:create(layer)

		if self.transition then
			self.transition:destroy()
			self.transition = nil
		end
		if not o.skipTransIn then
			self.transition = Transition.new(self.screen, "in", function()
				self.transition:destroy()
				self.transition = nil
			end)
		end
		self.switching = false
	end

	self.switching = true
	if self.transition then
		-- a wipe-in can still be running if the player is quick
		self.transition:destroy()
		self.transition = nil
	end
	if self.current and not o.skipTransOut then
		self.transition = Transition.new(self.screen, "out", doSwitch)
	else
		doSwitch()
	end
end

function StateManager:update(dt: number)
	local state = self.current
	if state and (self.transition == nil or state.persistentUpdate) then
		state:update(dt)
	end
	if self.transition then
		self.transition:update(dt)
	end
	Audio.update(dt)
	Controls.endFrame()
end

return StateManager
