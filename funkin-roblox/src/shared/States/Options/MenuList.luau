--!strict
-- MenuList: Funkin's TextMenuList / MenuTypedList (funkin.ui.MenuList), the list
-- behind every options page. Up/Down (or Left/Right) moves, ACCEPT picks.
--
--   local list = MenuList.new(clock)                   -- vertical, wraps
--   local item = list:createItem(parent, 0, 100, "PREFERENCES", "bold", callback)
--   list:update(dt)   list:render(camera)
--
-- An item is selected at alpha 1 and idle at 0.6. Picking an item plays
-- confirmMenu and flickers it for a second before its callback runs, unless the
-- item has fireInstantly set.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local AtlasText = require(Engine.AtlasText)
local Audio = require(Engine.Audio)
local MobileControls = require(Engine.MobileControls)
local Controls = require(Engine.Controls)

------------------------------------------------------------------------
-- TextMenuItem
------------------------------------------------------------------------

local TextItem = {}
TextItem.__index = TextItem

function TextItem.new(parent: Instance, x: number, y: number, name: string, font: string?, callback: (() -> ())?)
	local self = setmetatable({}, TextItem)
	self.x = x
	self.y = y
	self.alpha = 0.6
	self.visible = true
	self.zIndex = 10
	self.scrollX = 1
	self.scrollY = 1
	self.name = name
	self.callback = callback or function() end
	self.available = true
	self.fireInstantly = false
	self.label = AtlasText.new(parent, x, y, name, font or "bold")
	self.width = self.label:getWidth()
	self.height = self.label:getHeight()
	return self
end

function TextItem:select()
	self.alpha = 1
end

function TextItem:idle()
	self.alpha = 0.6
end

function TextItem:isSelected(): boolean
	return self.alpha == 1
end

-- TextTypedMenuItem.setItem: new text (keeps the callback)
function TextItem:setText(name: string)
	self.name = name
	self.label:setText(name)
	self.width = self.label:getWidth()
	self.height = self.label:getHeight()
end

-- FlxObject.screenCenter(X)
function TextItem:screenCenterX()
	self.x = (1280 - self.width) / 2
end

function TextItem:update(dt: number)
	self.label:update(dt)
end

function TextItem:render(camera)
	local label = self.label
	label.x, label.y = self.x, self.y
	label.alpha = self.alpha
	label.visible = self.visible
	label.zIndex = self.zIndex
	label.scrollX, label.scrollY = self.scrollX, self.scrollY
	label:render(camera)
end

function TextItem:destroy()
	self.label:destroy()
end

------------------------------------------------------------------------
-- MenuList
------------------------------------------------------------------------

local MenuList = {}
MenuList.__index = MenuList
MenuList.TextItem = TextItem

-- MenuTypedList.pauseInput: stops every list at once (the lag calibration uses it)
MenuList.pauseInput = false

export type Nav = "vertical" | "horizontal" | "columns"

-- nav: "vertical" (default), "horizontal" or "columns" (a grid `columns` wide)
-- wrap: "vertical", "horizontal", "both" or "none" (defaults to the nav direction)
function MenuList.new(clock, nav: Nav?, wrap: string?, columns: number?)
	local self = setmetatable({}, MenuList)
	self.clock = clock
	self.nav = nav or "vertical"
	self.columns = columns or 1
	self.wrap = wrap or (if self.nav == "horizontal" then "horizontal" else "vertical")
	self.items = {} :: { any }
	self.selectedIndex = 1
	self.enabled = true
	self.busy = false
	self.onChange = nil :: ((any) -> ())?
	return self
end

function MenuList:addItem(item)
	table.insert(self.items, item)
	if #self.items == self.selectedIndex then
		item:select()
	else
		item:idle()
	end
	return item
end

function MenuList:createItem(
	parent: Instance,
	x: number,
	y: number,
	name: string,
	font: string?,
	callback: (() -> ())?,
	fireInstantly: boolean?
)
	local item = TextItem.new(parent, x, y, name, font, callback)
	item.fireInstantly = fireInstantly == true
	return self:addItem(item)
end

function MenuList:selectedItem()
	return self.items[self.selectedIndex]
end

local function navAxis(index: number, size: number, prev: boolean, nxt: boolean, allowWrap: boolean): number
	-- 0-based, like the original
	if prev == nxt then
		return index
	end
	if prev then
		if index > 0 then
			index -= 1
		elseif allowWrap then
			index = size - 1
		end
	else
		if index < size - 1 then
			index += 1
		elseif allowWrap then
			index = 0
		end
	end
	return index
end

function MenuList:update(dt: number)
	for _, item in self.items do
		item:update(dt)
	end
	if self.enabled and not self.busy and not MenuList.pauseInput then
		self:listTapTargets()
		self:updateControls()
	end
end

-- touch (the official mobile menus): tap an item to pick it, again to choose it
function MenuList:listTapTargets()
	local cam = self.lastCamera
	local sx = if cam then cam.scrollX or 0 else 0
	local sy = if cam then cam.scrollY or 0 else 0
	local targets = {}
	for i, item in self.items do
		if item.visible ~= false and item.width then
			local x = item.x - sx * (item.scrollX or 1)
			local y = item.y - sy * (item.scrollY or 1)
			if y > -200 and y < 920 then
				table.insert(targets, {
					x = x - 16,
					y = y - 8,
					w = math.max(item.width, 120) + 32,
					h = math.max(item.height or 0, 50) + 16,
					onTap = function()
						self.tapped = i
					end,
				})
			end
		end
	end
	MobileControls.setTargets(targets)
end

function MenuList:updateControls()
	local up = Controls.justPressed("UI_UP")
	local down = Controls.justPressed("UI_DOWN")
	local left = Controls.justPressed("UI_LEFT")
	local right = Controls.justPressed("UI_RIGHT")
	local wrapX = self.wrap == "horizontal" or self.wrap == "both"
	local wrapY = self.wrap == "vertical" or self.wrap == "both"
	local count = #self.items
	local index = self.selectedIndex - 1
	local newIndex
	if self.nav == "vertical" then
		newIndex = navAxis(index, count, up, down, wrapY)
	elseif self.nav == "horizontal" then
		newIndex = navAxis(index, count, left, right, wrapX)
	else
		-- navGrid(columns, left, right, wrapX, up, down, wrapY)
		local lat = self.columns
		local size = math.ceil(count / lat)
		local row = math.floor(index / lat)
		local col = index % lat
		col = navAxis(col, lat, left, right, wrapX)
		row = navAxis(row, size, up, down, wrapY)
		newIndex = math.min(count - 1, row * lat + col)
	end
	if newIndex + 1 ~= self.selectedIndex then
		Audio.playOnce("scrollMenu", 0.4)
		self:selectItem(newIndex + 1)
	end
	local tapped = self.tapped
	self.tapped = nil
	if tapped and self.items[tapped] then
		if tapped == self.selectedIndex then
			self:accept()
		else
			Audio.playOnce("scrollMenu", 0.4)
			self:selectItem(tapped)
		end
		return
	end
	if Controls.justPressed("ACCEPT") then
		self:accept()
	end
end

function MenuList:accept()
	local item = self.items[self.selectedIndex]
	if not item or not item.available then
		return
	end
	if item.fireInstantly then
		item.callback()
	else
		self.busy = true
		Audio.playOnce("confirmMenu")
		self.clock:flicker(item, 1, 0.06, true, false, function()
			self.busy = false
			item.callback()
		end)
	end
end

function MenuList:cancelAccept()
	self.clock:stopFlickering(self.items[self.selectedIndex])
	self.busy = false
end

function MenuList:selectItem(index: number)
	local current = self.items[self.selectedIndex]
	if current then
		current:idle()
	end
	self.selectedIndex = index
	local item = self.items[index]
	item:select()
	if self.onChange then
		self.onChange(item)
	end
end

function MenuList:render(camera)
	self.lastCamera = camera
	for _, item in self.items do
		item:render(camera)
	end
end

function MenuList:destroy()
	for _, item in self.items do
		self.clock:stopFlickering(item)
		item:destroy()
	end
	table.clear(self.items)
end

return MenuList
