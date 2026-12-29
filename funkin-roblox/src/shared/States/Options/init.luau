--!strict
-- Options: Funkin's options menu (funkin.ui.options.OptionsState), with its pages:
--
--   OPTIONS          the root list (OptionsMenu.luau)
--   PREFERENCES      checkboxes and sliders (PreferencesMenu.luau)
--   CONTROLS         rebinding the keyboard (ControlsMenu.luau)
--   LAG ADJUSTMENT   the global offset and its calibration (OffsetMenu.luau)
--   CLEAR SAVE DATA  a yes/no prompt on the root list
--
-- Like the original's Codex, every page is built when the menu opens and only the
-- current one is updated and shown. BACK on a page goes back to the root list;
-- EXIT (or BACK) on the root list goes back to the main menu with the wipe.
--
-- The pause menu opens it over a song too (args.inGame): then it has no LAG ADJUSTMENT or CLEAR SAVE
-- DATA (both change the music or leave the song), and EXIT / BACK on the root list call args.onClose.

local Funkin = script.Parent.Parent
local Engine = Funkin.Engine
local Audio = require(Engine.Audio)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Controls = require(Engine.Controls)
local Sprite = require(Engine.Sprite)

local MenuList = require(script.MenuList)
local OffsetMenu = require(script.OffsetMenu)
local OptionsMenu = require(script.OptionsMenu)
local PreferencesMenu = require(script.PreferencesMenu)
local ControlsMenu = require(script.ControlsMenu)
local PopupPlacer = require(script.PopupPlacer)

local GAME_W = Canvas.WIDTH

local Options = {}
Options.__index = Options
Options.persistentUpdate = true

-- OptionsState.rememberedSelectedIndex (never changed in the original, so always the first item)
Options.rememberedSelectedIndex = 1

------------------------------------------------------------------------
-- OptionsState
------------------------------------------------------------------------

function Options.new(manager, args: any?)
	local self = setmetatable({}, Options)
	self.manager = manager
	self.inGame = args ~= nil and args.inGame == true
	self.onClose = args and args.onClose
	self.clock = Clock.new()
	self.pages = {} :: { [string]: any }
	self.currentName = "options"
	self.leaving = false
	return self
end

function Options:create(layer: Frame)
	self.layer = layer
	MenuList.pauseInput = false

	-- drumsBG: the drums under the lag adjustment music, silent until calibrating
	self.drumsBG = Audio.loadLoop("drumsLoop", 0)

	-- menuBG with HSVShader(-0.6, 0.9, 3.6); the shader is baked into menuBGOptions
	local bg = Sprite.image(layer, "menuBGOptions", Color3.fromRGB(180, 90, 140), Vector2.new(1286, 730))
	bg:setGraphicSize(math.floor(GAME_W * 1.1))
	bg:updateHitbox()
	bg:screenCenter()
	bg.scrollX, bg.scrollY = 0, 0
	bg.zIndex = 1
	self.menuBG = bg

	local options = OptionsMenu.new(self)
	local preferences = PreferencesMenu.new(self)
	local controls = ControlsMenu.new(self)
	local offsets = OffsetMenu.new(self)
	self.pages.options = options
	self.pages.preferences = preferences
	self.pages.controls = controls
	self.pages.offsets = offsets
	local popup = PopupPlacer.new(self)
	self.pages.popup = popup
	popup.onExit = function()
		self:switchPage("preferences")
	end

	if not self.inGame then
		options:addSaveDataOptionsItem()
	end
	options:addExitItem()

	options.onExit = function()
		self:exitToMainMenu()
	end
	controls.onExit = function()
		self:switchPage("options")
	end
	preferences.onExit = function()
		self:switchPage("options")
	end
	offsets.onExit = function()
		self:exitOffsets()
	end

	self:setPage("options")
	self:render()
end

-- Codex.setPage
function Options:setPage(name: string)
	local current = self.pages[self.currentName]
	if current then
		current.frame.Visible = false
	end
	self.currentName = name
	local page = self.pages[name]
	if page then
		page.frame.Visible = true
		if page.onShown then
			page:onShown()
		end
	end
end

function Options:switchPage(name: string)
	self:setPage(name)
end

function Options:currentPage()
	return self.pages[self.currentName]
end

function Options:exitOffsets()
	local drums = self.drumsBG
	if drums:getVolume() > 0 then
		drums:fade(0.5, nil, 0)
	end
	Audio.fadeOut(0.5, 0, function()
		Audio.playMusic("freakyMenu", {
			startingVolume = 0,
			overrideExisting = true,
			restartTrack = true,
		})
		-- fadeIn(0.5, 1): from 1 to 1, so straight back to full volume
		Audio.fadeIn(0.5, 1, 1)
	end)
	self:switchPage("options")
end

function Options:exitToMainMenu()
	if self.leaving then
		return
	end
	self.leaving = true
	self:currentPage().enabled = false
	if self.inGame then
		if self.onClose then
			self.onClose()
		end
		return
	end
	local MainMenu = require(script.Parent.MainMenu) :: any
	self.manager:switch(MainMenu)
end

function Options:update(dt: number)
	self.clock:update(dt)
	local page = self:currentPage()
	if page then
		page:update(dt)
	end
	self:render()
end

function Options:render()
	self.menuBG:render(nil)
	local page = self:currentPage()
	if page then
		page:render()
	end
end

function Options:destroy()
	self.clock:clear()
	MenuList.pauseInput = false
	for _, page in self.pages do
		page:destroy()
	end
	self.drumsBG:destroy()
end

return Options
