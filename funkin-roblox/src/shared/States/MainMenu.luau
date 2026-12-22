--!strict
-- MainMenu: a line-by-line port of Funkin's MainMenuState (funkin.ui.mainmenu),
-- with the MenuTypedList / AtlasMenuItem behaviour it uses folded in.
-- Source read: FunkinCrew/Funkin, game version 0.8.7 (commit 94ee0f2, Nov 2026).
--
-- What it does, same as the original on desktop:
--  * menuBG fills the screen at 1.2x width; it drifts up and down a little as
--    the selection moves (scroll factor 0.17), the buttons drift more (0.4).
--  * Buttons sit 160 px apart, centred, and play "<name> idle" / "<name> selected"
--    at 24 fps. Up/Down moves with wrap-around and plays scrollMenu at 40% volume.
--  * Accept: confirmMenu plays, the button flickers for 1 s (every 0.06 s), the
--    pink menuBGMagenta flashes for 1.1 s (every 0.15 s, only with flashing lights).
--  * Then the other buttons fade out over 0.4 s, the chosen one hides, and the
--    screen wipes to the next menu. Freeplay opens on top with no wipe.
--  * Back: cancelMenu plays and it goes to the title screen.
--  * The camera eases toward the selected button (lerp 0.06).
--  * Version text in the bottom-left corner.
--  * The menu remembers which button was picked when you come back.

local Funkin = script.Parent.Parent
local Engine = Funkin.Engine
local Audio = require(Engine.Audio)
local BitmapText = require(Engine.BitmapText)
local Camera = require(Engine.Camera)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local MobileControls = require(Engine.MobileControls)
local Controls = require(Engine.Controls)
local Preferences = require(Engine.Preferences)
local Sprite = require(Engine.Sprite)
local Config = require(Funkin.Config)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

-- static var rememberedSelectedIndex (1-based here)
local rememberedSelectedIndex = 1

-- UIStateMachine (funkin.ui.UIStateMachine) valid transitions
local VALID_TRANSITIONS: { [string]: { [string]: boolean } } = {
	Idle = { Interacting = true, EnteringMainMenu = true, EnteringFreeplay = true, Exiting = true, Disabled = true },
	EnteringMainMenu = { Idle = true, Exiting = true, Disabled = true, Interacting = true },
	Interacting = { Idle = true, EnteringMainMenu = true, EnteringFreeplay = true, Exiting = true, Disabled = true },
	Exiting = { Idle = true },
	Disabled = { Idle = true },
	EnteringFreeplay = { Idle = true },
}

-- fallback colours if the backgrounds aren't uploaded yet (base game's menu colours)
local BG_FALLBACK = Color3.fromRGB(253, 232, 113)
local MAGENTA_FALLBACK = Color3.fromRGB(253, 113, 155)
local BG_FALLBACK_SIZE = Vector2.new(1286, 730)

local MainMenu = {}
MainMenu.__index = MainMenu
MainMenu.persistentUpdate = true -- keeps animating during the wipes, like the original

function MainMenu.new(manager, args: any?)
	local self = setmetatable({}, MainMenu)
	self.manager = manager
	self.overrideMusic = args and args.overrideMusic or false
	-- after a Freeplay song, the menu opens with Freeplay already on top (FreeplayState.build)
	self.openFreeplayOnStart = args and args.openFreeplay or false
	-- coming back from character select: which character Freeplay opens with
	self.freeplayArgs = args and args.freeplayArgs or nil
	self.uiState = "Idle"
	self:transitionUI("EnteringMainMenu") -- start in Entering state during screen fade in
	self.clock = Clock.new()
	self.camera = Camera.new()
	self.items = {} :: { any }
	self.selectedIndex = 1
	self.listBusy = false
	self.subState = nil :: any
	self.pendingTaps = {} :: { number }
	self.connections = {} :: { RBXScriptConnection }
	return self
end

------------------------------------------------------------------------
-- UI state machine
------------------------------------------------------------------------

function MainMenu:transitionUI(newState: string): boolean
	if self.uiState == newState then
		return true
	end
	local allowed = VALID_TRANSITIONS[self.uiState]
	if not (allowed and allowed[newState]) then
		return false
	end
	self.uiState = newState
	return true
end

function MainMenu:canInteract(): boolean
	return self.uiState == "Idle" or self.uiState == "EnteringMainMenu"
end

------------------------------------------------------------------------
-- create()
------------------------------------------------------------------------

function MainMenu:create(layer: Frame)
	self.layer = layer

	if not self.overrideMusic then
		self:playMenuMusic()
	end

	-- background
	local bg = Sprite.image(layer, "menuBG", BG_FALLBACK, BG_FALLBACK_SIZE)
	bg.scrollX = 0
	bg.scrollY = 0.17
	bg:setGraphicSize(math.floor(GAME_W * 1.2))
	bg:updateHitbox()
	bg:screenCenter()
	bg.zIndex = 1
	self.bg = bg

	-- pink flash background
	local magenta = Sprite.image(layer, "menuBGMagenta", MAGENTA_FALLBACK, BG_FALLBACK_SIZE)
	magenta.scrollX, magenta.scrollY = bg.scrollX, bg.scrollY
	magenta:setGraphicSize(math.floor(bg.width))
	magenta:updateHitbox()
	magenta.x = bg.x
	magenta.y = bg.y
	magenta.visible = false
	magenta.zIndex = 2
	if not Preferences.flashingLights then
		magenta.gui.Parent = nil -- not added to the screen, as in the original
	end
	self.magenta = magenta

	-- menu buttons
	for _, entry in Config.MENU_ITEMS do
		self:createMenuItem(entry.name, entry.label)
	end

	-- Reset position of menu items.
	local spacing = 160
	local count = #self.items
	local top = (GAME_H - (spacing * (count - 1))) / 2
	for index, item in self.items do
		local s = item.sprite
		s.x = GAME_W / 2
		s.y = top + spacing * (index - 1)
		s.scrollX = 0
		s.scrollY = 0.4
		if index == 2 then
			self.camFollowX, self.camFollowY = s:getGraphicMidpoint()
		end
	end
	if not self.camFollowX then
		self.camFollowX, self.camFollowY = GAME_W / 2, GAME_H / 2
	end

	-- the first item added starts selected (MenuTypedList.addItem)
	if self.items[1] then
		self:itemSelect(self.items[1])
	end
	self:selectItem(math.clamp(rememberedSelectedIndex, 1, math.max(count, 1)))

	self:resetCamStuff(true)

	-- version text, bottom left (MusicBeatState.leftWatermarkText)
	-- FlxText, VCR OSD Mono 16, black outline
	local text = BitmapText.label("vcr")
	text.Name = "Watermark"
	text.BackgroundTransparency = 1
	text.Position = UDim2.fromScale(0, (GAME_H - 18) / GAME_H)
	text.Size = UDim2.fromScale(1, 18 / GAME_H)
	text.TextSize = 16
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.Text = Config.VERSION_TEXT
	text.ZIndex = 100000
	text.Outline = 1
	text.Parent = layer
	self.watermark = text

	self:render()

	if self.openFreeplayOnStart then
		self:transitionUI("Idle")
		self:transitionUI("EnteringFreeplay")
		self:openFreeplay()
	end
end

function MainMenu:playMenuMusic()
	Audio.playMusic("freakyMenu", { overrideExisting = true, looped = true })
end

function MainMenu:resetCamStuff(snap: boolean)
	self.camera:follow(self.camFollowX, self.camFollowY, 0.06)
	if snap then
		self.camera:snapToTarget()
	end
end

------------------------------------------------------------------------
-- Menu items (AtlasMenuItem)
------------------------------------------------------------------------

function MainMenu:createMenuItem(name: string, label: string?)
	local sprite = Sprite.atlas(self.layer, "mainmenu/" .. name, label)
	sprite:addByPrefix("idle", name .. " idle", 24)
	sprite:addByPrefix("selected", name .. " selected", 24)
	sprite.scrollX, sprite.scrollY = 0, 0
	sprite.zIndex = 3

	local item = {
		name = name,
		sprite = sprite,
		available = true,
		fireInstantly = false,
		centered = true,
		callback = function() end,
	}
	item.callback = function()
		self:onItemChosen(item)
	end
	self:changeAnim(item, "idle")
	table.insert(self.items, item)

	return item
end

-- AtlasMenuItem.changeAnim: play, updateHitbox, then centre the sprite on (x, y)
function MainMenu:changeAnim(item, animName: string)
	local s = item.sprite
	s:play(animName)
	s:updateHitbox()
	if item.centered then
		s:centerOrigin()
		s.offsetX, s.offsetY = s.originX, s.originY
	end
end

function MainMenu:itemIdle(item)
	self:changeAnim(item, "idle")
end

function MainMenu:itemSelect(item)
	self:changeAnim(item, "selected")
end

-- MenuTypedList.selectItem (skips unavailable items)
function MainMenu:selectItem(index: number)
	local items = self.items
	if #items == 0 then
		return
	end
	self:itemIdle(items[self.selectedIndex])

	if not items[index].available then
		if index < self.selectedIndex then
			self:selectItem(if index - 1 < 1 then index + 1 else index - 1)
			return
		elseif index > self.selectedIndex then
			self:selectItem(if index + 1 > #items then index - 1 else index + 1)
			return
		end
	end

	self.selectedIndex = index
	local selected = items[index]
	self:itemSelect(selected)
	self:onMenuItemChange(selected)
end

function MainMenu:onMenuItemChange(selected)
	self.camFollowX, self.camFollowY = selected.sprite:getGraphicMidpoint()
	self.camera:follow(self.camFollowX, self.camFollowY)
end

-- MenuTypedList.navAxis with wrap (Vertical list wraps)
local function navAxis(index: number, size: number, prev: boolean, nextPressed: boolean): number
	if prev == nextPressed then
		return index
	end
	if prev then
		return if index > 1 then index - 1 else size
	else
		return if index < size then index + 1 else 1
	end
end

-- MenuTypedList.updateControls
function MainMenu:updateControls()
	local newIndex =
		navAxis(self.selectedIndex, #self.items, Controls.justPressed("UI_UP"), Controls.justPressed("UI_DOWN"))
	if newIndex ~= self.selectedIndex then
		Audio.playOnce("scrollMenu", 0.4)
		self:selectItem(newIndex)
	end

	-- taps (mobile)
	local taps = self.pendingTaps
	self.pendingTaps = {}
	for _, i in taps do
		local item = self.items[i]
		if item and item.available and not self.listBusy then
			local prevIndex = self.selectedIndex
			Audio.playOnce("scrollMenu", 0.4)
			self:selectItem(i)
			local s = item.sprite
			if self.scaleTween then
				self.scaleTween:cancel()
			end
			local startScale = if prevIndex == i then 1.1 else 0.94
			s.scaleX, s.scaleY = startScale, startScale
			self.scaleTween = self.clock:tween(0.3, startScale, 1, Clock.Ease.backOut, function(v)
				s.scaleX, s.scaleY = v, v
			end)
			if prevIndex == i then
				self:accept()
			end
			break
		end
	end

	if Controls.justPressed("ACCEPT") and not self.listBusy then
		self:accept()
	end
end

-- MenuTypedList.accept, plus MainMenuState's onAcceptPress handler
function MainMenu:accept()
	local item = self.items[self.selectedIndex]
	if not item or not item.available then
		return
	end

	-- onAcceptPress
	self.clock:flicker(self.magenta, 1.1, 0.15, false, true)
	self:transitionUI("Interacting")

	if item.fireInstantly then
		item.callback()
	else
		self.listBusy = true
		Audio.playOnce("confirmMenu")
		self.clock:flicker(item.sprite, 1, 0.06, true, false, function()
			self.listBusy = false
			item.callback()
		end)
	end
end

------------------------------------------------------------------------
-- What each button does
------------------------------------------------------------------------

local function resolveScreen(key: string): (any, string)
	local moduleName = Config.SCREENS[key]
	if moduleName then
		local m = script.Parent:FindFirstChild(moduleName)
		if m then
			return require(m) :: any, moduleName
		end
		warn(
			"[Funkin] Config.SCREENS."
				.. key
				.. " = '"
				.. moduleName
				.. "' but States/"
				.. moduleName
				.. " doesn't exist"
		)
	end
	return require(script.Parent.Placeholder) :: any, "Placeholder"
end

local TITLES = {
	storymode = "STORY MODE",
	freeplay = "FREEPLAY",
	options = "OPTIONS",
	credits = "CREDITS",
	title = "TITLE SCREEN",
}

function MainMenu:onItemChosen(item)
	local name = item.name
	if name == "freeplay" then
		self:openFreeplay()
	elseif name == "merch" then
		-- selectMerch(): the original opens the shop web page. Roblox can't, so just come back.
		self:transitionUI("Idle")
	else
		local screen, moduleName = resolveScreen(name)
		self:startExitState(
			screen,
			if moduleName == "Placeholder" then { title = TITLES[name] or string.upper(name) } else nil
		)
	end
end

function MainMenu:startExitState(screen: any, args: any?)
	self:transitionUI("Exiting") -- start fade out
	rememberedSelectedIndex = self.selectedIndex

	-- the fadeout duration for the initial alpha tweens, not the screen wipe fadeout!
	local fadeOutDuration = 0.4
	for i, item in self.items do
		local s = item.sprite
		if i ~= rememberedSelectedIndex then
			self.clock:tween(fadeOutDuration, s.alpha, 0, Clock.Ease.quadOut, function(v)
				s.alpha = v
			end)
		else
			s.visible = false
		end
	end

	self.clock:wait(fadeOutDuration, function()
		self.manager:switch(screen, args)
	end)
end

-- Freeplay opens as a layer on top of the menu, with no screen wipe.
function MainMenu:openFreeplay()
	rememberedSelectedIndex = self.selectedIndex
	local screen, moduleName = resolveScreen("freeplay")
	local sub
	if moduleName == "Placeholder" then
		sub = screen.overlay(self.layer, TITLES.freeplay, function()
			self:closeSubState()
		end)
	else
		local fpArgs = {
			parentMenu = self,
			onClose = function()
				self:closeSubState()
			end,
		}
		for k, v in self.freeplayArgs or {} do
			fpArgs[k] = v
		end
		self.freeplayArgs = nil
		sub = screen.new(self.manager, fpArgs)
		sub:create(self.layer)
	end
	self.subState = sub
	-- subStateOpened: hide the pink flash half a second after Freeplay opens
	self.clock:wait(0.5, function()
		self.magenta.visible = false
	end)
end

-- persistentDraw: Freeplay turns it off once it covers the whole screen, so the menu
-- underneath stops drawing, and back on when it starts to slide away
function MainMenu:setPersistentDraw(value: boolean)
	self.persistentDraw = value
	self.bg.gui.Visible = value and self.bg.visible
	if self.magenta.gui.Parent then
		self.magenta.gui.Visible = value and self.magenta.visible
	end
	for _, item in self.items do
		item.sprite.gui.Visible = value and item.sprite.visible
	end
	if self.watermark then
		self.watermark.Visible = value -- part of the state, so it hides with it
	end
	if value then
		self:render()
	end
end

function MainMenu:closeSubState()
	self.persistentDraw = true
	self.magenta.visible = false
	self:transitionUI("Idle")
	if self.subState then
		self.subState:destroy()
		self.subState = nil
	end
	self:resetCamStuff(false)
end

function MainMenu:goBack()
	self:transitionUI("Exiting")
	rememberedSelectedIndex = self.selectedIndex
	Audio.playOnce("cancelMenu")
	local screen, moduleName = resolveScreen("title")
	self.manager:switch(screen, if moduleName == "Placeholder" then { title = TITLES.title, isTitle = true } else nil)
end

------------------------------------------------------------------------
-- update()
------------------------------------------------------------------------

function MainMenu:update(dt: number)
	-- flixel updates timers and tweens before the state
	self.clock:update(dt)

	if self.subState then
		-- persistentUpdate = false while Freeplay is open: only Freeplay updates
		self.subState:update(dt)
		if self.persistentDraw ~= false then
			self:render()
		end
		return
	end

	-- touch: tap an item once to pick it, again to accept (the original's mobile menu)
	local targets = {}
	for i, item in self.items do
		local t = MobileControls.targetFor(item.sprite, function()
			table.insert(self.pendingTaps, i)
		end, 8)
		if t then
			table.insert(targets, t)
		end
	end
	MobileControls.setTargets(targets)

	-- menuItems.update(): input first, then the button animations
	if not self.listBusy then
		self:updateControls()
	end
	for _, item in self.items do
		item.sprite:update(dt)
	end

	-- music volume creeps back up if something lowered it
	local music = Audio.music
	if music and music.Volume < 0.8 then
		music.Volume += 0.5 * dt
	end

	self:handleInputs()

	self.listBusy = not self:canInteract()

	-- cameras update after the state
	self.camera:update(dt)
	self:render()
end

function MainMenu:handleInputs()
	if not self:canInteract() then
		return
	end
	if Controls.justPressed("BACK") then
		self:goBack()
	end
end

function MainMenu:render()
	local cam = self.camera
	self.bg:render(cam)
	if self.magenta.gui.Parent then
		self.magenta:render(cam)
	end
	for _, item in self.items do
		item.sprite:render(cam)
	end
end

function MainMenu:destroy()
	self.clock:clear()
	for _, c in self.connections do
		c:Disconnect()
	end
	if self.subState then
		self.subState:destroy()
		self.subState = nil
	end
	-- the layer itself is destroyed by the StateManager
end

return MainMenu
