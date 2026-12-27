--!strict
-- ControlsMenu: the CONTROLS page (funkin.ui.options.ControlsMenu), keyboard only.
--
-- Every action has a row with two keys. Pick one and press a key to rebind it,
-- Backspace to unbind it, or Tab to cancel (Roblox keeps Escape for its own menu,
-- so Tab stands in for it). The UI keys can't be left with no key at all.
--
-- The CONTROLLER rows at the end set the note buttons on a controller (two each, like the keys),
-- with a row that puts them back to Funkin's defaults; the other controller buttons stay as they are.
-- Left out:
-- CHAR SELECT (there's no character select yet), and the WINDOW, VOLUME and
-- DEBUG keys, which Roblox handles itself.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local AtlasText = require(Engine.AtlasText)
local Camera = require(Engine.Camera)
local Canvas = require(Engine.Canvas)
local Controls = require(Engine.Controls)

local MenuList = require(script.Parent.MenuList)
local Page = require(script.Parent.Page)
local Prompt = require(script.Parent.Prompt)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

local COLUMNS = 2
local CONTROL_BASE_X = 50
local CONTROL_MARGIN_X = 700
local CONTROL_SPACING_X = 300

-- Control.createAll(), in the original's order, without the ones listed above
local CONTROL_LIST = {
	"NOTE_LEFT",
	"NOTE_DOWN",
	"NOTE_UP",
	"NOTE_RIGHT",
	"UI_LEFT",
	"UI_DOWN",
	"UI_UP",
	"UI_RIGHT",
	"ACCEPT",
	"BACK",
	"PAUSE",
	"RESET",
	"CUTSCENE_ADVANCE",
	"FREEPLAY_FAVORITE",
	"FREEPLAY_LEFT",
	"FREEPLAY_RIGHT",
	"FREEPLAY_CHAR_SELECT",
	"FREEPLAY_CHALLENGE",
	"FREEPLAY_JUMP_TO_TOP",
	"FREEPLAY_JUMP_TO_BOTTOM",
}

-- keys swap places inside a group instead of being bound twice
local CONTROL_GROUPS = {
	{ "NOTE_UP", "NOTE_DOWN", "NOTE_LEFT", "NOTE_RIGHT" },
	{ "UI_UP", "UI_DOWN", "UI_LEFT", "UI_RIGHT", "ACCEPT", "BACK" },
	{ "CUTSCENE_ADVANCE" },
	{ "FREEPLAY_FAVORITE", "FREEPLAY_LEFT", "FREEPLAY_RIGHT", "FREEPLAY_CHAR_SELECT", "FREEPLAY_CHALLENGE" },
}

local HEADERS = {
	{ prefix = "UI_", title = "UI" },
	{ prefix = "NOTE_", title = "NOTES" },
	{ prefix = "CUTSCENE_", title = "CUTSCENE" },
	{ prefix = "FREEPLAY_", title = "FREEPLAY" },
}

-- the controller rows: the note buttons and the ring button
local PAD_ROWS = {
	{ "NOTE_LEFT", "LEFT" },
	{ "NOTE_DOWN", "DOWN" },
	{ "NOTE_UP", "UP" },
	{ "NOTE_RIGHT", "RIGHT" },
	{ "NOTE_RING", "RING" },
}

local CANCEL_KEYS = { [Enum.KeyCode.Tab] = true, [Enum.KeyCode.Escape] = true }

-- InputUtil.getKeyName, with Roblox's key names
local KEY_NAMES: { [string]: string } = {
	Zero = "0",
	One = "1",
	Two = "2",
	Three = "3",
	Four = "4",
	Five = "5",
	Six = "6",
	Seven = "7",
	Eight = "8",
	Nine = "9",
	PageUp = "PgUp",
	PageDown = "PgDown",
	Backspace = "BckSpc",
	LeftBracket = "[",
	RightBracket = "]",
	BackSlash = "\\",
	CapsLock = "Caps",
	Semicolon = ";",
	Quote = "'",
	Comma = ",",
	Period = ".",
	Slash = "/",
	Backquote = "`",
	LeftControl = "Ctrl",
	RightControl = "Ctrl",
	LeftAlt = "Alt",
	RightAlt = "Alt",
	Print = "PrtScrn",
	KeypadZero = "#0",
	KeypadOne = "#1",
	KeypadTwo = "#2",
	KeypadThree = "#3",
	KeypadFour = "#4",
	KeypadFive = "#5",
	KeypadSix = "#6",
	KeypadSeven = "#7",
	KeypadEight = "#8",
	KeypadNine = "#9",
	KeypadMinus = "#-",
	KeypadPlus = "#+",
	KeypadPeriod = "#.",
	KeypadMultiply = "#*",
	-- FlxKey's own names for these (the rest are title-cased)
	Return = "Enter",
	KeypadEnter = "Enter",
	LeftShift = "Shift",
	RightShift = "Shift",
	Minus = "Minus",
	Equals = "Plus",
	Delete = "Delete",
	Insert = "Insert",
}

local function titleCase(s: string): string
	return string.upper(string.sub(s, 1, 1)) .. string.lower(string.sub(s, 2))
end

local function getKeyName(key: Enum.KeyCode): string
	return KEY_NAMES[key.Name] or titleCase(key.Name)
end

------------------------------------------------------------------------
-- InputItem
------------------------------------------------------------------------

local InputItem = setmetatable({}, { __index = MenuList.TextItem })
InputItem.__index = InputItem

local function getInput(control: string, index: number): Enum.KeyCode?
	local list = Controls.getKeysFor(control)
	return list[index + 1]
end

function InputItem.getLabel(input: Enum.KeyCode?): string
	return if input == nil then "---" else getKeyName(input)
end

function InputItem.new(parent: Instance, x: number, y: number, control: string, index: number, callback: () -> ())
	local input = getInput(control, index)
	local self = MenuList.TextItem.new(parent, x, y, InputItem.getLabel(input), "default", callback) :: any
	setmetatable(self, InputItem)
	self.control = control
	self.index = index
	self.input = input
	self.fireInstantly = true
	return self
end

function InputItem:setLabel(text: string)
	self:setText(text)
end

------------------------------------------------------------------------
-- ControlsMenu
------------------------------------------------------------------------

local ControlsMenu = {}
ControlsMenu.__index = ControlsMenu
ControlsMenu.getKeyName = getKeyName

function ControlsMenu.new(state)
	local self = setmetatable({}, ControlsMenu)
	Page.init(self, state, "ControlsPage")
	self.labels = {} :: { any }
	self.headers = {} :: { any }
	self.itemGroups = {} :: { { any } }
	for i = 1, #CONTROL_GROUPS do
		self.itemGroups[i] = {}
	end
	self.controlGrid = MenuList.new(state.clock, "columns", "vertical", COLUMNS)
	self.actionPrevented = false
	self.keyUsedToEnterPrompt = nil :: Enum.KeyCode?

	local y = 30
	local spacer = 70
	local currentHeader: string? = nil
	for _, control in CONTROL_LIST do
		local name = control
		for _, h in HEADERS do
			if currentHeader ~= h.prefix and string.sub(name, 1, #h.prefix) == h.prefix then
				currentHeader = h.prefix
				local header = AtlasText.new(self.frame, 0, y, h.title, "bold")
				header:screenCenterX()
				header.zIndex = 10
				table.insert(self.headers, header)
				y += spacer
				break
			end
		end
		if currentHeader and string.sub(name, 1, #currentHeader) == currentHeader then
			name = string.sub(name, #currentHeader + 1)
		end
		local formatName = string.gsub(name, "_", " ")
		local label = AtlasText.new(self.frame, CONTROL_BASE_X, y, formatName, "bold")
		label.alpha = 0.6
		label.zIndex = 10
		table.insert(self.labels, label)
		for i = 0, COLUMNS - 1 do
			self:createItem(label.x + CONTROL_MARGIN_X + i * CONTROL_SPACING_X, y, control, i)
		end
		y += spacer
	end

	-- the controller's note buttons
	local header = AtlasText.new(self.frame, 0, y, "CONTROLLER", "bold")
	header:screenCenterX()
	header.zIndex = 10
	table.insert(self.headers, header)
	y += spacer
	for _, pair in PAD_ROWS do
		local label = AtlasText.new(self.frame, CONTROL_BASE_X, y, pair[2], "bold")
		label.alpha = 0.6
		label.zIndex = 10
		table.insert(self.labels, label)
		for i = 0, COLUMNS - 1 do
			self:createPadItem(label.x + CONTROL_MARGIN_X + i * CONTROL_SPACING_X, y, pair[1], i)
		end
		y += spacer
	end
	local resetLabel = AtlasText.new(self.frame, CONTROL_BASE_X, y, "DEFAULTS", "bold")
	resetLabel.alpha = 0.6
	resetLabel.zIndex = 10
	table.insert(self.labels, resetLabel)
	for i = 0, COLUMNS - 1 do
		local item = MenuList.TextItem.new(
			self.frame,
			resetLabel.x + CONTROL_MARGIN_X + i * CONTROL_SPACING_X,
			y,
			if i == 0 then "RESET" else "",
			"default",
			function()
				self:resetPad()
			end
		) :: any
		item.fireInstantly = true
		item.padReset = true
		self.controlGrid:addItem(item)
	end

	local cam = Camera.new()
	self.camera = cam
	local margin = 100
	self.camFollowY = self.controlGrid:selectedItem().y
	cam:followBox(GAME_W / 2, self.camFollowY, 70, 70, 0.06, { x = 0, y = margin, w = GAME_W, h = GAME_H - margin * 2 })
	cam.minScrollY = 0

	self.controlGrid.onChange = function(selected)
		self.camFollowY = selected.y
		for _, label in self.labels do
			label.alpha = 0.6
		end
		local row = math.floor((self.controlGrid.selectedIndex - 1) / COLUMNS) + 1
		self.labels[row].alpha = 1
	end

	self.prompt = Prompt.new(
		self.frame,
		state.clock,
		"\nPress any key to rebind\n\n\nBackspace to unbind\n    Tab to cancel",
		nil,
		100
	)
	self.popup = Prompt.new(self.frame, state.clock, "\nYou cannot unbind\nthat key!\n\n\nTab to exit", nil, 100)
	self.padPrompt =
		Prompt.new(self.frame, state.clock, "\nPress a controller\nbutton to use it\n\n\nWait to cancel", nil, 100)
	self.padPromptTime = 0
	return self
end

function ControlsMenu:createItem(x: number, y: number, control: string, index: number)
	local item = InputItem.new(self.frame, x, y, control, index, function()
		self:onSelect()
	end)
	for i, group in CONTROL_GROUPS do
		if table.find(group, control) then
			table.insert(self.itemGroups[i], item)
		end
	end
	return self.controlGrid:addItem(item)
end

function ControlsMenu:createPadItem(x: number, y: number, control: string, index: number)
	local input = Controls.getPadButtonsFor(control)[index + 1]
	local item = MenuList.TextItem.new(self.frame, x, y, Controls.padButtonName(input), "default", function()
		self:onSelectPad()
	end) :: any
	item.control = control
	item.index = index
	item.input = input
	item.pad = true
	item.fireInstantly = true
	return self.controlGrid:addItem(item)
end

function ControlsMenu:refreshPadItems()
	for _, item in self.controlGrid.items do
		if item.pad then
			item.input = Controls.getPadButtonsFor(item.control)[item.index + 1]
			item:setText(Controls.padButtonName(item.input))
		end
	end
end

function ControlsMenu:resetPad()
	local actions = {}
	for _, pair in PAD_ROWS do
		table.insert(actions, pair[1])
	end
	Controls.resetPadButtons(actions)
	self:refreshPadItems()
end

function ControlsMenu:onSelectPad()
	self.controlGrid.enabled = false
	self.canExit = false
	self.padPrompt.exists = true
	self.padPromptTime = 0
	self.padPromptArmed = false
end

function ControlsMenu:onSelect()
	self.keyUsedToEnterPrompt = Controls.firstJustPressedKey()
	self.controlGrid.enabled = false
	self.canExit = false
	self.prompt.exists = true
end

function ControlsMenu:createPopup()
	self.canExit = false
	self.popup.exists = true
end

function ControlsMenu:update(dt: number)
	self.controlGrid:update(dt)
	if self.enabled then
		Page.updateEnabled(self)
	end

	if self.prompt.exists and Controls.firstJustPressedPadButton() and self.promptOpenFrames then
		-- (a keyboard key's row picked on a controller: a controller button closes the prompt)
		self:closePrompt()
	end
	if self.prompt.exists then
		self.promptOpenFrames = true
		local key = Controls.firstJustReleasedKey()
		if key ~= nil and key ~= self.keyUsedToEnterPrompt then
			if CANCEL_KEYS[key] then
				self:closePrompt()
			elseif key == Enum.KeyCode.Backspace then
				self:onInputSelect(nil)
				self:closePrompt()
			else
				self:onInputSelect(key)
				self:closePrompt()
			end
		end
	end

	if self.padPrompt.exists then
		-- (the press that opened it doesn't count: the next one does, even the same button)
		self.padPromptTime += dt
		local button = Controls.firstJustPressedPadButton()
		if self.padPromptArmed and button then
			local item = self.controlGrid:selectedItem()
			Controls.replacePadButton(item.control, button, item.input)
			self:refreshPadItems()
			self:closePadPrompt()
		elseif self.padPromptTime > 5 then
			self:closePadPrompt()
		elseif Controls.firstJustReleasedKey() and CANCEL_KEYS[Controls.firstJustReleasedKey() :: Enum.KeyCode] then
			self:closePadPrompt()
		end
		self.padPromptArmed = true
	end

	if self.actionPrevented and not self.popup.exists then
		self:createPopup()
	end
	if self.popup.exists then
		local key = Controls.firstJustReleasedKey()
		if key and CANCEL_KEYS[key] then
			self:closePopup()
		end
	end

	local released = Controls.firstJustReleasedKey()
	if released ~= nil and released == self.keyUsedToEnterPrompt then
		self.keyUsedToEnterPrompt = nil
	end

	self.prompt:update(dt)
	self.popup:update(dt)
	self.padPrompt:update(dt)
	for _, l in self.labels do
		l:update(dt)
	end
	for _, h in self.headers do
		h:update(dt)
	end

	self.camera:followBox(GAME_W / 2, self.camFollowY, 70, 70, 0.06, self.camera.deadzone)
	self.camera:update(dt)
end

-- what happens when a key is picked in the prompt (nil means Backspace: unbind)
function ControlsMenu:onInputSelect(input: Enum.KeyCode?)
	local grid = self.controlGrid
	local index = grid.selectedIndex -- 1-based
	local item = grid.items[index]
	local leftItem = grid.items[index - 1]
	local rightItem = grid.items[index + 1]

	-- the UI keys can't be left with nothing bound
	if input == nil and index - 1 ~= 1 and rightItem and rightItem.input == nil then
		if table.find(self.itemGroups[2], item) then
			self.actionPrevented = true
		end
	end
	if self.actionPrevented then
		return
	end

	-- already one of this row's keys: nothing to do
	if input ~= nil then
		local column0 = math.floor((index - 1) / 2) * 2 + 1
		for i = 0, COLUMNS - 1 do
			local other = grid.items[column0 + i]
			if other and other.input == input then
				return
			end
		end
	end

	-- a key already used in the same group swaps with this one
	for _, group in self.itemGroups do
		if input ~= nil and table.find(group, item) then
			for _, otherItem in group do
				if otherItem ~= item and otherItem.input == input then
					Controls.replaceBinding(otherItem.control, item.input, otherItem.input)
					otherItem.input = item.input
					otherItem:setLabel(item.label.text)
				end
			end
		end
	end

	Controls.replaceBinding(item.control, input, item.input)
	item.input = input
	item:setLabel(InputItem.getLabel(input))

	-- keep the left column filled first
	if (index - 1) % 2 == 1 then
		if leftItem and input ~= nil and leftItem.input == nil then
			local temp = leftItem.input
			leftItem.input = item.input
			item.input = temp
			leftItem:setLabel(InputItem.getLabel(leftItem.input))
			item:setLabel(InputItem.getLabel(item.input))
		end
	else
		if rightItem and input == nil and rightItem.input ~= nil then
			local temp = item.input
			item.input = rightItem.input
			rightItem.input = temp
			item:setLabel(InputItem.getLabel(item.input))
			rightItem:setLabel(InputItem.getLabel(rightItem.input))
		end
	end
end

function ControlsMenu:closePadPrompt()
	self.padPrompt.exists = false
	self.controlGrid.enabled = true
	self.canExit = true
end

function ControlsMenu:closePrompt()
	self.promptOpenFrames = nil
	self.prompt.exists = false
	self.controlGrid.enabled = true
	self.canExit = true
end

function ControlsMenu:closePopup()
	self.popup.exists = false
	self.actionPrevented = false
	self.canExit = true
end

function ControlsMenu:exit()
	Page.exit(self)
end

function ControlsMenu:render()
	local cam = self.camera
	for _, h in self.headers do
		h:render(cam)
	end
	for _, l in self.labels do
		l:render(cam)
	end
	self.controlGrid:render(cam)
	self.prompt:render(nil)
	self.popup:render(nil)
	self.padPrompt:render(nil)
end

function ControlsMenu:destroy()
	self.controlGrid:destroy()
	for _, l in self.labels do
		l:destroy()
	end
	for _, h in self.headers do
		h:destroy()
	end
	self.prompt:destroy()
	self.popup:destroy()
	self.padPrompt:destroy()
end

return ControlsMenu
