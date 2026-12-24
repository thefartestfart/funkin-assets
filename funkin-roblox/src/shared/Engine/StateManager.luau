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
local Assets = require(script.Parent.Assets)
local Controls = require(script.Parent.Controls)
local Loading = require(script.Parent.Loading)
local MobileControls = require(script.Parent.MobileControls)
local Stickers = require(script.Parent.Stickers)
local Transition = require(script.Parent.Transition)
local Warm = require(script.Parent.Warm)

local StateManager = {}
StateManager.__index = StateManager

function StateManager.new(screen: Frame)
	local self = setmetatable({}, StateManager)
	self.screen = screen
	Warm.attach(screen)
	self.current = nil :: any
	self.layer = nil :: Frame?
	self.transition = nil :: any
	self.switching = false
	self.loading = nil :: any
	self.firstSwitch = true
	self.stickers = nil :: any
	return self
end

-- opts.skipTransOut / opts.skipTransIn: skip the wipe (Freeplay does this in the original)
-- opts.stickers: a sticker pack id; the sticker transition is used instead of the wipe
function StateManager:switch(
	stateModule: any,
	args: any?,
	opts: { skipTransOut: boolean?, skipTransIn: boolean?, stickers: string? }?
)
	if self.switching then
		return
	end
	local o = opts or {}
	local usingStickers = o.stickers ~= nil and Stickers.available(o.stickers)
	if usingStickers then
		-- StickerSubState skips both wipes
		o = { skipTransOut = true, skipTransIn = true, stickers = o.stickers }
	end

	local function doSwitch()
		-- MusicBeatState.startOutro stops sound effects (music keeps going)
		Audio.stopAllSounds()
		-- the new screen lists its own touch targets
		MobileControls.clearTargets()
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

		if self.loading then
			self.loading:destroy()
			self.loading = nil
		end
		-- the loading screen below waits only for what this new screen asks for
		Assets.dropWanted()
		local state = stateModule.new(self, args)
		self.current = state
		state:create(layer)

		if self.transition then
			self.transition:destroy()
			self.transition = nil
		end
		local function startIn()
			-- the stickers come off once the new screen is ready (StickerSubState.degenStickers)
			local stickers = self.stickers
			if stickers then
				stickers:degen(function()
					stickers:destroy()
					if self.stickers == stickers then
						self.stickers = nil
					end
				end)
			end
			if not o.skipTransIn then
				self.transition = Transition.new(self.screen, "in", function()
					self.transition:destroy()
					self.transition = nil
				end)
			end
		end
		-- the first screen also fetches every menu sound, so none plays late
		if self.firstSwitch then
			self.firstSwitch = false
			Assets.prefetchAllEffects()
		end
		-- a loading screen until every picture and sound the new screen asked for has loaded
		self.loading = Loading.maybe(self.screen, function()
			self.loading = nil
			startIn()
		end)
		if not self.loading then
			startIn()
		end
		self.switching = false
	end

	self.switching = true
	if self.transition then
		-- a wipe-in can still be running if the player is quick
		self.transition:destroy()
		self.transition = nil
	end
	if usingStickers then
		if self.stickers then
			self.stickers:destroy()
		end
		self.stickers = Stickers.new(self.screen, o.stickers)
		self.stickers:regen(doSwitch)
	elseif self.current and not o.skipTransOut then
		self.transition = Transition.new(self.screen, "out", doSwitch)
	else
		doSwitch()
	end
end

-- The new screen waits for input until the stickers have gone on (StickerSubState.switchingState)
function StateManager:stickersCovering(): boolean
	return self.stickers ~= nil and self.stickers.mode ~= "degen" and self.stickers.mode ~= "done"
end

-- A screen can call this after asking for more pictures or sounds mid-way (a new song
-- in the same screen); it shows the loading screen again if anything new needs fetching.
function StateManager:loadPending()
	if self.loading then
		return
	end
	self.loading = Loading.maybe(self.screen, function()
		self.loading = nil
	end)
end

function StateManager:update(dt: number)
	if self.stickers then
		self.stickers:update(dt)
	end
	if self.loading then
		-- the screen waits (frozen) until everything has loaded
		self.loading:update(dt)
		Audio.update(dt)
		Controls.endFrame()
		return
	end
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
