--!strict
-- OptionsMenu: the root page of the options menu (OptionsState.hx, class OptionsMenu).
--
--   PREFERENCES, CONTROLS, LAG ADJUSTMENT, CLEAR SAVE DATA, EXIT
--
-- "LOGIN TO NG" is left out: Newgrounds sign-in can't work inside Roblox.
-- The save data page only has CLEAR SAVE DATA there, so (as in the original) it
-- shows up on this list as one item that opens a yes/no prompt.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local Audio = require(Engine.Audio)
local Camera = require(Engine.Camera)
local Canvas = require(Engine.Canvas)
local Preferences = require(Engine.Preferences)
local Save = require(Engine.Save)
local Controls = require(Engine.Controls)

local MenuList = require(script.Parent.MenuList)
local Page = require(script.Parent.Page)
local Prompt = require(script.Parent.Prompt)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local CAMERA_MARGIN = 150

local OptionsMenu = {}
OptionsMenu.__index = OptionsMenu

function OptionsMenu.new(state)
	local self = setmetatable({}, OptionsMenu)
	Page.init(self, state, "OptionsPage")
	self.items = MenuList.new(state.clock)
	self.prompt = nil :: any

	self:createItem("PREFERENCES", function()
		state:switchPage("preferences")
	end)
	self:createItem("CONTROLS", function()
		state:switchPage("controls")
	end)
	-- (over a song the music isn't the menu's to change, so no lag adjustment there)
	if not state.inGame then
		self:createItem("LAG ADJUSTMENT", function()
			local function switchToOffsets()
				Audio.playMusic("offsetsLoop", {
					startingVolume = 0,
					overrideExisting = true,
					restartTrack = true,
					looped = true,
				})
				state.drumsBG:play(true)
				-- fadeIn(1, 1): from 1 to 1
				Audio.fadeIn(1, 1, 1)
				state:switchPage("offsets")
			end
			if Audio.music then
				Audio.fadeOut(0.5, 0, switchToOffsets)
			else
				switchToOffsets()
			end
		end)
	end

	-- the camera follows a 140x70 box at the selected item, with a deadzone
	local cam = Camera.new()
	self.camera = cam
	self.camFocusY = 0
	cam:followBox(0, 0, 140, 70, 0.085, {
		x = 0,
		y = CAMERA_MARGIN / 2,
		w = GAME_W,
		h = GAME_H - CAMERA_MARGIN + 40,
	})
	cam.minScrollY = -CAMERA_MARGIN / 2

	self.items.onChange = function(selected)
		self:onMenuChange(selected)
	end
	self:onMenuChange(self.items.items[1])
	return self
end

-- SaveDataMenu has only CLEAR SAVE DATA (and EXIT) here, so it goes straight on this list
function OptionsMenu:addSaveDataOptionsItem()
	self:createItem("CLEAR SAVE DATA", function()
		self:openSaveDataPrompt()
	end)
end

function OptionsMenu:addExitItem()
	self:createItem("EXIT", function()
		self:exit()
	end)
	-- items.selectItem(OptionsState.rememberedSelectedIndex), once every item is in
	local Options = self.state
	local index = math.clamp(Options.rememberedSelectedIndex or 1, 1, #self.items.items)
	self.items:selectItem(index)
end

function OptionsMenu:onMenuChange(selected)
	self.camFocusY = selected.y
end

function OptionsMenu:createItem(name: string, callback: () -> (), fireInstantly: boolean?)
	local items = self.items
	local item = items:createItem(self.frame, 0, 100 + #items.items * 100, name, "bold", callback, fireInstantly)
	item:screenCenterX()
	return item
end

-- SaveDataMenu.openConfirmPrompt
function OptionsMenu:openSaveDataPrompt()
	if self.prompt then
		return
	end
	local state = self.state
	local prompt = Prompt.new(
		state.layer,
		state.clock,
		"This will delete\n\nALL your save data.\n\nAre you sure?\n",
		{ yes = "Delete", no = "Cancel" },
		1000
	)
	prompt.exists = true
	self.prompt = prompt
	self.enabled = false
	self.items.enabled = false

	local function closePrompt()
		self.enabled = true
		self.items.enabled = true
		prompt:destroy()
		self.prompt = nil
	end
	prompt.onYes = function()
		-- Save.clearData, then back to the start of the game
		Save.clearData()
		Preferences.reset()
		Controls.resetBindings()
		closePrompt()
		local Title = require(script.Parent.Parent.Title) :: any
		state.leaving = true
		state.manager:switch(Title)
	end
	prompt.onNo = closePrompt
end

function OptionsMenu:exit()
	Page.exit(self)
end

function OptionsMenu:update(dt: number)
	local music = Audio.music
	if music and music.Volume < 0.8 then
		music.Volume += 0.5 * dt
	end
	self.items:update(dt)
	if self.prompt then
		self.prompt:update(dt)
	end
	if self.enabled then
		Page.updateEnabled(self)
	end
	self.camera:followBox(0, self.camFocusY, 140, 70, 0.085, self.camera.deadzone)
	self.camera:update(dt)
end

function OptionsMenu:render()
	self.items:render(self.camera)
	if self.prompt then
		self.prompt:render(nil)
	end
end

function OptionsMenu:destroy()
	if self.prompt then
		self.prompt:destroy()
		self.prompt = nil
	end
	self.items:destroy()
end

return OptionsMenu
