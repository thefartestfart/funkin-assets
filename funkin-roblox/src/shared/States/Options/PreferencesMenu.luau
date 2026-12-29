--!strict
-- PreferencesMenu: the PREFERENCES page (funkin.ui.options.PreferencesMenu), with
-- its checkboxes (CheckboxPreferenceItem), the percentage slider
-- (NumberPreferenceItem) and the description box at the bottom.
--
-- Kept: Downscroll, Strumline Background, Flashing Lights,
-- Camera Zooms, Subtitles, Pause on Unfocus.
-- Debug Display shows the FPS counter (Engine/FpsCounter.luau).
-- Left out because Roblox decides them: Launch in Fullscreen,
-- VSync, Unlocked Framerate, FPS, the screenshot options and Discord RPC.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local AtlasText = require(Engine.AtlasText)
local BitmapText = require(Engine.BitmapText)
local Camera = require(Engine.Camera)
local Canvas = require(Engine.Canvas)
local Controls = require(Engine.Controls)
local Preferences = require(Engine.Preferences)
local Sprite = require(Engine.Sprite)

local MenuList = require(script.Parent.MenuList)
local Page = require(script.Parent.Page)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

------------------------------------------------------------------------
-- CheckboxPreferenceItem
------------------------------------------------------------------------

local Checkbox = {}
Checkbox.__index = Checkbox

function Checkbox.new(parent: Instance, x: number, y: number, defaultValue: boolean)
	local self = setmetatable({}, Checkbox)
	local s = Sprite.atlas(parent, "checkboxThingie", "", Vector2.new(144, 154))
	s:addByPrefix("static", "Check Box unselected", 24, false)
	s:addByPrefix("checked", "Check Box selecting animation", 24, false)
	s:play("static")
	s.x, s.y = x, y
	s:setGraphicSize(math.floor(s.frameWidth * 0.7))
	s:updateHitbox()
	s.zIndex = 5
	self.sprite = s
	self:setValue(defaultValue)
	return self
end

function Checkbox:setValue(value: boolean)
	if value then
		self.sprite:play("checked", true)
	else
		self.sprite:play("static")
	end
	self.currentValue = value
	self:_offsets()
end

function Checkbox:_offsets()
	local s = self.sprite
	if s:getCurrentAnimation() == "checked" then
		s.offsetX, s.offsetY = 17, 70
	else
		s.offsetX, s.offsetY = 0, 0
	end
end

function Checkbox:update(dt: number)
	self.sprite:update(dt)
	self:_offsets()
end

------------------------------------------------------------------------
-- NumberPreferenceItem
------------------------------------------------------------------------

local HOLD_DELAY = 0.3
local CHANGE_RATE = 0.08

-- Haxe prints whole floats without ".0"
local function fmtNumber(v: number): string
	if v == math.floor(v) and math.abs(v) < 1e15 then
		return string.format("%d", v)
	end
	return tostring(v)
end

local function roundDecimal(v: number, precision: number): number
	local m = 10 ^ precision
	return math.floor(v * m + 0.5) / m
end

local NumberItem = setmetatable({}, { __index = MenuList.TextItem })
NumberItem.__index = NumberItem

function NumberItem.new(
	parent: Instance,
	x: number,
	y: number,
	name: string,
	defaultValue: number,
	min: number,
	max: number,
	step: number,
	precision: number,
	callback: ((number) -> ())?,
	formatter: ((number) -> string)?
)
	local self = MenuList.TextItem.new(parent, x, y, name, "bold", nil) :: any
	setmetatable(self, NumberItem)
	self.callback = function()
		if callback then
			callback(self.currentValue)
		end
	end
	self.currentValue = defaultValue
	self.min = min
	self.max = max
	self.step = step
	self.precision = precision
	self.onChangeCallback = callback
	self.valueFormatter = formatter
	self.fireInstantly = true
	self.holdDelayTimer = HOLD_DELAY
	self.changeRateTimer = 0
	self.lefthandText = AtlasText.new(parent, x + 15, y, self:formatted(defaultValue), "default")
	self.lefthandText.zIndex = 10
	return self
end

function NumberItem:formatted(value: number): string
	local m = 10 ^ self.precision
	local v = math.floor(value * m + 0.5) / m -- Math.round
	if self.valueFormatter then
		return self.valueFormatter(v)
	end
	return fmtNumber(v)
end

function NumberItem:update(dt: number)
	MenuList.TextItem.update(self, dt)
	self.lefthandText:update(dt)
	local text = self:formatted(self.currentValue)
	if self.lefthandText.text ~= text then
		self.lefthandText:setText(text)
	end
	if not self:isSelected() then
		return
	end
	self.holdDelayTimer -= dt
	if self.holdDelayTimer <= 0 then
		self.changeRateTimer -= dt
	end
	local jpLeft = Controls.justPressed("UI_LEFT")
	local jpRight = Controls.justPressed("UI_RIGHT")
	if jpLeft or jpRight then
		self.holdDelayTimer = HOLD_DELAY
		self.changeRateTimer = 0
	end
	local shouldDecrease = jpLeft
	local shouldIncrease = jpRight
	if self.holdDelayTimer <= 0 and self.changeRateTimer <= 0 then
		if Controls.pressed("UI_LEFT") then
			shouldDecrease = true
			self.changeRateTimer = CHANGE_RATE
		elseif Controls.pressed("UI_RIGHT") then
			shouldIncrease = true
			self.changeRateTimer = CHANGE_RATE
		end
	end
	if shouldDecrease then
		local isBelowMin = self.currentValue - self.step < self.min
		self.currentValue = math.clamp(self.currentValue - self.step, self.min, self.max)
		if self.precision ~= 0 then
			self.currentValue = roundDecimal(self.currentValue, self.precision)
		end
		if self.onChangeCallback and not isBelowMin then
			self.onChangeCallback(self.currentValue)
		end
	elseif shouldIncrease then
		local isAboveMax = self.currentValue + self.step > self.max
		self.currentValue = math.clamp(self.currentValue + self.step, self.min, self.max)
		if self.precision ~= 0 then
			self.currentValue = roundDecimal(self.currentValue, self.precision)
		end
		if self.onChangeCallback and not isAboveMax then
			self.onChangeCallback(self.currentValue)
		end
	end
end

function NumberItem:destroy()
	MenuList.TextItem.destroy(self)
	self.lefthandText:destroy()
end

------------------------------------------------------------------------
-- PreferencesMenu
------------------------------------------------------------------------

local PreferencesMenu = {}
PreferencesMenu.__index = PreferencesMenu
PreferencesMenu.NumberItem = NumberItem
PreferencesMenu.fmtNumber = fmtNumber

function PreferencesMenu.new(state)
	local self = setmetatable({}, PreferencesMenu)
	Page.init(self, state, "PreferencesPage")
	self.items = MenuList.new(state.clock)
	self.checkboxes = {} :: { any }
	self.numberItems = {} :: { any }
	self.preferenceDesc = {} :: { string }

	self:createPrefItems()
	self:createPrefDescription()

	local cam = Camera.new()
	self.camera = cam
	local margin = 160
	cam:followBox(GAME_W / 2, 0, 140, 70, 0.085, { x = 0, y = margin, w = GAME_W, h = GAME_H - margin * 2 })
	cam.minScrollY = 0

	self.items.onChange = function(_selected)
		self:setDescription(self.preferenceDesc[self.items.selectedIndex])
	end
	return self
end

function PreferencesMenu:createPrefItems()
	self:createPrefItemCheckbox(
		"Mobile Arrow Controls",
		"On a phone or tablet: tap the big arrows at the bottom of the screen, like the official mobile game, instead of the four tiles.",
		function(value)
			Preferences.mobileControls = if value then "arrows" else "tiles"
			Preferences.mobileControlsChosen = true
		end,
		Preferences.mobileControls == "arrows"
	)
	self:createPrefItemCheckbox(
		"Downscroll",
		"When enabled, notes move downwards toward the strumline at the bottom of the screen.",
		function(value)
			Preferences.downscroll = value
		end,
		Preferences.downscroll
	)
	self:createPrefItemCheckbox(
		"Ghost Tapping",
		"When enabled, pressing a key with no note to hit doesn't count as a miss.",
		function(value)
			Preferences.ghostTapping = value
		end,
		Preferences.ghostTapping
	)
	self:createPrefItemCheckbox(
		"Middlescroll",
		"When enabled, your arrows sit in the middle of the screen.",
		function(value)
			Preferences.middlescroll = value
		end,
		Preferences.middlescroll
	)
	self:createPrefItemCheckbox(
		"Show Opponent Notes",
		"When off, the opponent's arrows and notes are hidden. With middlescroll, they stay faded at the sides.",
		function(value)
			Preferences.middlescrollOpponentNotes = value
		end,
		Preferences.middlescrollOpponentNotes
	)
	self:createPrefItemCheckbox(
		"Keybind Hint",
		"When a song starts, your keys show by your arrows for 3 seconds.",
		function(value)
			Preferences.keybindHint = value
		end,
		Preferences.keybindHint
	)
	self:createPrefItemCheckbox(
		"Miss Sounds",
		"When off, missing a note makes no sound.",
		function(value)
			Preferences.missSounds = value
		end,
		Preferences.missSounds
	)
	self:createPrefItemPercentage(
		"Strumline Background",
		"Show a semi-transparent background behind the strumline.",
		function(value)
			Preferences.strumlineBackgroundOpacity = value
		end,
		Preferences.strumlineBackgroundOpacity
	)
	do
		-- the notes' speed in tenths: 4 stands for each song's own speed, 5 to 40 for 0.5x to 4x
		local item = NumberItem.new(
			self.frame,
			0,
			120 * #self.items.items + 30,
			"Scroll Speed",
			if (Preferences.scrollSpeed or 0) > 0 then math.floor(Preferences.scrollSpeed * 10 + 0.5) else 4,
			4,
			40,
			1,
			0,
			function(value)
				value = math.floor(value + 0.5)
				Preferences.scrollSpeed = if value <= 4 then 0 else value / 10
			end,
			function(value)
				value = math.floor(value + 0.5)
				return if value <= 4 then "SONG" else string.format("%.1fX", value / 10)
			end
		)
		self.items:addItem(item)
		table.insert(self.numberItems, item)
		table.insert(self.preferenceDesc, "How fast the notes move. Song keeps each song's own speed.")
	end
	self:createPrefItemPercentage(
		"Rating Size",
		"The size of the SICK!!, GOOD, BAD and MEH pop-ups and the combo under them, in every song.",
		function(value)
			Preferences.popupScale = value
		end,
		Preferences.popupScale or 100,
		50,
		200
	)
	do
		local items = self.items
		items:createItem(self.frame, 0, 120 * #items.items + 30, "Rating Position", "bold", function()
			self.state:switchPage("popup")
		end, false)
		table.insert(
			self.preferenceDesc,
			"Drag the SICK!!, GOOD, BAD and MEH pop-ups to where you want them on your screen, for every song."
		)
	end
	self:createPrefItemCheckbox(
		"Flashing Lights",
		"When disabled, flashing effects are dampened. Useful for people with photosensitive epilepsy.",
		function(value)
			Preferences.flashingLights = value
		end,
		Preferences.flashingLights
	)
	self:createPrefItemCheckbox("Camera Zooms", "When enabled, the camera bounces during songs.", function(value)
		Preferences.zoomCamera = value
	end, Preferences.zoomCamera)
	self:createPrefItemCheckbox(
		"Subtitles",
		"When enabled, subtitles appear during some songs and cutscenes.",
		function(value)
			Preferences.subtitles = value
		end,
		Preferences.subtitles
	)
	self:createPrefItemCheckbox(
		"HQ Cutscenes",
		"When enabled, cutscenes play every frame at full quality. Off plays a lighter version.",
		function(value)
			Preferences.hqCutscenes = value
		end,
		Preferences.hqCutscenes
	)
	self:createPrefItemCheckbox(
		"Debug Display",
		"When enabled, the FPS counter shows in the top-left corner.",
		function(value)
			Preferences.debugDisplay = value
		end,
		Preferences.debugDisplay
	)
	self:createPrefItemCheckbox(
		"Pause on Unfocus",
		"When enabled, the game automatically pauses when losing focus.",
		function(value)
			Preferences.autoPause = value
		end,
		Preferences.autoPause
	)
end

function PreferencesMenu:createPrefItemCheckbox(
	name: string,
	desc: string,
	onChange: (boolean) -> (),
	defaultValue: boolean
)
	local items = self.items
	local checkbox = Checkbox.new(self.frame, 0, 120 * #items.items, defaultValue)
	items:createItem(self.frame, 0, 120 * #items.items + 30, name, "bold", function()
		local value = not checkbox.currentValue
		onChange(value)
		checkbox:setValue(value)
	end, false)
	table.insert(self.checkboxes, checkbox)
	table.insert(self.preferenceDesc, desc)
end

function PreferencesMenu:createPrefItemPercentage(
	name: string,
	desc: string,
	onChange: (number) -> (),
	defaultValue: number,
	min: number?,
	max: number?
)
	local items = self.items
	local item = NumberItem.new(
		self.frame,
		0,
		120 * #items.items + 30,
		name,
		defaultValue,
		min or 0,
		max or 100,
		10,
		0,
		function(value)
			onChange(math.floor(value))
		end,
		function(value)
			return fmtNumber(value) .. "%"
		end
	)
	items:addItem(item)
	table.insert(self.numberItems, item)
	table.insert(self.preferenceDesc, desc)
end

-- itemDesc: VCR font 32, white with a black outline, centred in a 1180 px box,
-- 270 px below the middle; the black box behind it is sized from the first description
function PreferencesMenu:createPrefDescription()
	local hud = Instance.new("Frame")
	hud.Name = "Description"
	hud.BackgroundTransparency = 1
	hud.Size = UDim2.fromScale(1, 1)
	hud.ZIndex = 50
	hud.Parent = self.frame

	local lineHeight = 36
	local textY = (GAME_H - lineHeight) / 2 + 270
	local textX = (GAME_W - 1180) / 2

	local box = Instance.new("Frame")
	box.Name = "DescBox"
	box.BorderSizePixel = 0
	box.BackgroundColor3 = Color3.new(0, 0, 0)
	box.BackgroundTransparency = 0.4
	box.Position = UDim2.fromScale((textX - 10) / GAME_W, (textY - 10) / GAME_H)
	box.Size = UDim2.fromScale((1180 + 20) / GAME_W, (lineHeight + 25) / GAME_H)
	box.ZIndex = 1
	box.Parent = hud

	-- FlxText, VCR OSD Mono 32, centred, black outline 3, 1180 wide
	local text = BitmapText.label("vcr")
	text.Name = "DescText"
	text.Position = UDim2.fromScale(textX / GAME_W, textY / GAME_H)
	text.Size = UDim2.fromScale(1180 / GAME_W, lineHeight / GAME_H)
	text.AutomaticSize = Enum.AutomaticSize.Y
	text.WrapWidth = 1180 - 4
	text.TextSize = 32
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextXAlignment = Enum.TextXAlignment.Center
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.ZIndex = 2
	text.Outline = 3
	text.Parent = hud

	self.itemDesc = text
	self.itemDescBox = box
	self:setDescription(self.preferenceDesc[self.items.selectedIndex])
end

function PreferencesMenu:setDescription(desc: string?)
	self.itemDesc.Text = desc or ""
end

function PreferencesMenu:update(dt: number)
	self.items:update(dt)
	for _, c in self.checkboxes do
		c:update(dt)
	end
	if self.enabled then
		Page.updateEnabled(self)
	end
	if not self.state or self.state:currentPage() ~= self then
		return -- just left the page
	end

	local cam = self.camera
	local selected = self.items:selectedItem()
	if selected then
		cam:followBox(GAME_W / 2, selected.y, 140, 70, 0.085, cam.deadzone)
	end
	cam:update(dt)

	-- indent the selected item
	for _, item in self.items.items do
		local offset = 0
		if item.lefthandText then
			offset = item.lefthandText:getWidth() - 75
		end
		if item == selected then
			offset += 150
		else
			offset += 120
		end
		item.x = offset
	end
end

-- PreferencesMenu.exit: the camera jumps back to the top for next time
function PreferencesMenu:exit()
	local cam = self.camera
	cam:followBox(640, 30, 140, 70, 0.085, cam.deadzone)
	cam:snapToTarget()
	Page.exit(self)
end

function PreferencesMenu:render()
	local cam = self.camera
	for _, c in self.checkboxes do
		c.sprite:render(cam)
	end
	for _, item in self.numberItems do
		item.lefthandText:render(cam)
	end
	self.items:render(cam)
end

function PreferencesMenu:destroy()
	self.items:destroy()
	for _, c in self.checkboxes do
		c.sprite:destroy()
	end
end

return PreferencesMenu
