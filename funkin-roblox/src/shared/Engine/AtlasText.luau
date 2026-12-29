--!strict
-- AtlasText: Funkin's letter-by-letter text (funkin.ui.AtlasText), drawn from a
-- font spritesheet like images/fonts/bold.png + .xml. Each letter is its own
-- animated sprite, so the letters wiggle like in the original.
--
--   local t = AtlasText.new(layer, 0, 0, "Friday", "bold")
--   t:screenCenterX()
--
-- Before the font is uploaded it shows plain text in its place.

local Assets = require(script.Parent.Assets)
local Canvas = require(script.Parent.Canvas)
local Sprite = require(script.Parent.Sprite)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

-- AtlasChar.getAnimPrefix
local PREFIXES: { [string]: string } = {
	["&"] = "-andpersand-",
	["'"] = "-apostraphie-",
	["\\"] = "-back slash-",
	[","] = "-comma-",
	["-"] = "-dash-",
	["↓"] = "-down arrow-",
	["”"] = "-end quote-",
	["!"] = "-exclamation point-",
	["/"] = "-forward slash-",
	[">"] = "-greater than-",
	["♥"] = "-heart-",
	["♡"] = "-heart-",
	["←"] = "-left arrow-",
	["<"] = "-less than-",
	["*"] = "-multiply x-",
	["."] = "-period-",
	["?"] = "-question mark-",
	["→"] = "-right arrow-",
	["“"] = "-start quote-",
	["↑"] = "-up arrow-",
	["😠"] = "-angry faic-",
}

-- per font: max letter height and which letter case it has
local fontInfo: { [string]: { maxHeight: number, case: string } } = {}

local function getFontInfo(font: string, data: any)
	local info = fontInfo[font]
	if info then
		return info
	end
	local maxHeight = 0
	local hasUpper, hasLower = false, false
	for _, frame in data.frames do
		maxHeight = math.max(maxHeight, frame.oh)
		if string.match(frame.name, "^%u%d+$") then
			hasUpper = true
		end
		if string.match(frame.name, "^%l%d+$") then
			hasLower = true
		end
	end
	local case = "both"
	if hasUpper ~= hasLower then
		case = if hasUpper then "upper" else "lower"
	end
	info = { maxHeight = maxHeight, case = case }
	fontInfo[font] = info
	return info
end

local AtlasText = {}
AtlasText.__index = AtlasText

function AtlasText.new(parent: Instance, x: number, y: number, text: string, font: string?)
	local self = setmetatable({}, AtlasText) :: any
	self.parent = parent
	self.font = font or "default"
	self.x = x
	self.y = y
	self.alpha = 1
	self.visible = true
	self.zIndex = 1
	self.scrollX = 1
	self.scrollY = 1
	self.chars = {} -- { sprite, lx, ly }
	self.data = Assets.getAtlas("fonts/" .. self.font)
	self.text = ""
	self:setText(text)
	return self
end

function AtlasText:_restrictCase(str: string): string
	if not self.data then
		return string.upper(str)
	end
	local info = getFontInfo(self.font, self.data)
	if info.case == "upper" then
		return string.upper(str)
	elseif info.case == "lower" then
		return string.lower(str)
	end
	return str
end

function AtlasText:_clear()
	for _, c in self.chars do
		c.sprite:destroy()
	end
	table.clear(self.chars)
	if self._standIn then
		self._standIn:Destroy()
		self._standIn = nil
	end
end

function AtlasText:setText(value: string)
	self.text = value
	self:_clear()
	self.scale = nil -- (new letters start at full size)
	local str = self:_restrictCase(value)
	if str == "" then
		return
	end

	if not self.data then
		local label = Instance.new("TextLabel")
		label.Name = "AtlasText"
		label.BackgroundTransparency = 1
		label.Text = str
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextColor3 = Color3.new(1, 1, 1)
		label.Parent = self.parent
		self._standIn = label
		-- rough width of the bold font: about 50 px a letter, 40 px a space
		local w = 0
		for _, ch in utf8.codes(str) do
			w += if ch == 32 then 40 else 50
		end
		self._standInSize = Vector2.new(w, 70)
		return
	end

	local info = getFontInfo(self.font, self.data)
	local xPos, yPos = 0, 0
	for _, code in utf8.codes(str) do
		local ch = utf8.char(code)
		if ch == " " then
			xPos += 40
		elseif ch == "\n" then
			xPos = 0
			yPos += info.maxHeight
		else
			local prefix = PREFIXES[ch] or ch
			local sprite = Sprite.atlas(self.parent, "fonts/" .. self.font, ch)
			sprite:addByPrefix("anim", prefix, 24)
			local anim = sprite.animations.anim
			if anim and #anim.frames > 0 then
				sprite:play("anim")
			else
				-- no such letter in the font: flixel shows the sheet's first picture
				sprite:_setFrame(self.data.frames[1])
			end
			sprite:updateHitbox()
			local lx = xPos
			local ly = yPos + info.maxHeight - sprite.frameHeight
			table.insert(self.chars, { sprite = sprite, lx = lx, ly = ly })
			xPos += sprite.frameWidth
		end
	end
end

-- shrinks or grows the letters (FlxSpriteGroup.scale): each letter and its place, from the top left
function AtlasText:setScale(k: number)
	local was = self.scale or 1
	if k == was then
		return
	end
	for _, c in self.chars do
		c.lx = c.lx / was * k
		c.ly = c.ly / was * k
		c.sprite.scaleX, c.sprite.scaleY = k, k
		c.sprite:updateHitbox()
	end
	self.scale = k
end

-- FlxSpriteGroup width: from the left edge of the first letter to the right edge of the last
function AtlasText:getWidth(): number
	if self._standInSize then
		return self._standInSize.X
	end
	if #self.chars == 0 then
		return 0
	end
	local minX, maxX = math.huge, -math.huge
	for _, c in self.chars do
		minX = math.min(minX, c.lx)
		maxX = math.max(maxX, c.lx + c.sprite.frameWidth * (self.scale or 1))
	end
	return maxX - minX
end

function AtlasText:getHeight(): number
	if self._standInSize then
		return self._standInSize.Y
	end
	local minY, maxY = math.huge, -math.huge
	for _, c in self.chars do
		minY = math.min(minY, c.ly)
		maxY = math.max(maxY, c.ly + c.sprite.frameHeight * (self.scale or 1))
	end
	return if #self.chars > 0 then maxY - minY else 0
end

-- FlxSpriteGroup.screenCenter(X)
function AtlasText:screenCenterX()
	self.x = (GAME_W - self:getWidth()) / 2
end

function AtlasText:update(dt: number)
	for _, c in self.chars do
		c.sprite:update(dt)
	end
end

function AtlasText:render(camera)
	local camX = if camera then camera.scrollX else 0
	local camY = if camera then camera.scrollY else 0
	if self._standIn then
		local label = self._standIn :: TextLabel
		label.Visible = self.visible and self.alpha > 0
		label.ZIndex = self.zIndex
		local size = self._standInSize
		label.Position =
			UDim2.fromScale((self.x - camX * self.scrollX) / GAME_W, (self.y - camY * self.scrollY) / GAME_H)
		label.Size = UDim2.fromScale(size.X / GAME_W, size.Y / GAME_H)
		label.TextTransparency = 1 - self.alpha
		if self.color then
			label.TextColor3 = self.color
		end
		return
	end
	for _, c in self.chars do
		local s = c.sprite
		s.x = self.x + c.lx
		s.y = self.y + c.ly
		s.alpha = self.alpha
		s.visible = self.visible
		s.zIndex = self.zIndex
		s.scrollX, s.scrollY = self.scrollX, self.scrollY
		-- color: multiplies the letters, like FlxSprite.color (a white letter takes it, its black
		-- outline stays black)
		if self.color then
			s.color = self.color
		end
		s:render(camera)
	end
end

function AtlasText:destroy()
	self:_clear()
end

return AtlasText
