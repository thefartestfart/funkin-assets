--!strict
-- BitmapText: text drawn with Funkin's own fonts.
--
-- Roblox can't load the game's .ttf fonts, so tools/build_fonts.py draws every letter
-- of each font into a picture (src/shared/Fonts/<name>.luau says where each letter is).
-- This draws a line of text from those pictures, one ImageLabel per letter.
--
-- BitmapText.label(fontName) gives back something that works like a TextLabel:
--   local t = BitmapText.label("vcr")
--   t.TextSize = 32; t.TextColor3 = ...; t.Text = "HIGH SCORE"; t.Parent = layer
-- Text, TextSize, TextColor3, TextTransparency, TextXAlignment, TextYAlignment and
-- AutomaticSize work like a TextLabel's. Any other property (Position, Size, ZIndex,
-- Visible, Name, Parent, AnchorPoint, Rotation...) goes to the label's Frame.
-- Extra settings, like FlxText's:
--   Outline        thickness of a FlxTextBorderStyle.OUTLINE border in game pixels (0 = none)
--   OutlineColor   its color (black)
--   LetterSpacing  extra space between letters (FlxBitmapText.letterSpacing)
--   Gutter         FlxText's 2 px gutter around the text (set 0 for FlxBitmapText)
--   WrapWidth      wrap lines at spaces past this width in game pixels (FlxText fieldWidth; 0 = off)
-- TextBounds reads the text's size in game pixels.
--
-- Until the font's picture has an asset ID, a plain Roblox TextLabel stands in.

local Funkin = script.Parent.Parent
local Assets = require(script.Parent:WaitForChild("Assets")) :: any

local BitmapText = {}

-- the Roblox font the stand-in uses for each of Funkin's fonts
local STAND_IN_FONT: { [string]: Enum.Font } = {
	["vcr"] = Enum.Font.Code,
	["vcr-bmp"] = Enum.Font.Code,
	["5by7"] = Enum.Font.Arcade,
	["5by7_b"] = Enum.Font.Arcade,
	["youregone"] = Enum.Font.GothamBlack,
}

-- the eight directions FlxText draws an OUTLINE border in
local OUTLINE_DIRS = {
	Vector2.new(-1, -1),
	Vector2.new(0, -1),
	Vector2.new(1, -1),
	Vector2.new(-1, 0),
	Vector2.new(1, 0),
	Vector2.new(-1, 1),
	Vector2.new(0, 1),
	Vector2.new(1, 1),
}

local fontCache: { [string]: any } = {}

-- The font's data module, or nil if the tool hasn't made it.
function BitmapText.getFont(name: string): any
	local cached = fontCache[name]
	if cached ~= nil then
		return cached or nil
	end
	local folder = Funkin:FindFirstChild("Fonts")
	local module = folder and folder:FindFirstChild(name)
	local data = if module and module:IsA("ModuleScript") then require(module) :: any else nil
	fontCache[name] = data or false
	return data
end

-- True once every picture of the font has an asset ID.
function BitmapText.isReady(name: string): boolean
	local font = BitmapText.getFont(name)
	if not font then
		return false
	end
	for _, page in font.pages do
		if not Assets.imageId(page.key) then
			return false
		end
	end
	return true
end

local function glyphOf(font: any, code: number): any
	return font.glyphs[code] or font.glyphs[63] -- "?" for a letter the font doesn't have
end

local function splitLines(text: string): { string }
	return string.split(text, "\n")
end

-- Width of one line in game pixels at `size`.
local function lineWidth(font: any, line: string, size: number, letterSpacing: number): number
	local k = size / font.size
	local w = 0
	local count = 0
	local prev: number? = nil
	for _, code in utf8.codes(line) do
		local g = glyphOf(font, code)
		if g then
			w += g.adv * k
			if prev and font.kerning then
				w += (font.kerning[prev .. "," .. code] or 0) * k
			end
		end
		count += 1
		prev = code
	end
	if count > 1 then
		w += letterSpacing * (count - 1)
	end
	return w
end

-- The lines `text` is drawn in: split at "\n", and at spaces past `wrapWidth` (0 = no wrapping).
local function layoutLines(font: any, text: string, size: number, letterSpacing: number, wrapWidth: number): { string }
	local lines = splitLines(text)
	if wrapWidth <= 0 or not font then
		return lines
	end
	local out = {}
	for _, line in lines do
		local current = ""
		for _, word in string.split(line, " ") do
			local try = if current == "" then word else current .. " " .. word
			if current ~= "" and lineWidth(font, try, size, letterSpacing) > wrapWidth then
				table.insert(out, current)
				current = word
			else
				current = try
			end
		end
		table.insert(out, current)
	end
	return out
end

-- Size of `text` (widest line, all lines) in game pixels, with no gutter.
function BitmapText.measure(
	fontName: string,
	text: string,
	size: number,
	letterSpacing: number?,
	wrapWidth: number?
): Vector2
	local font = BitmapText.getFont(fontName)
	local lines = layoutLines(font, text, size, letterSpacing or 0, wrapWidth or 0)
	if not font then
		-- rough guess for the stand-in
		local widest = 0
		for _, line in lines do
			widest = math.max(widest, utf8.len(line) or #line)
		end
		return Vector2.new(widest * size * 0.6, #lines * size * 1.17)
	end
	local widest = 0
	for _, line in lines do
		widest = math.max(widest, lineWidth(font, line, size, letterSpacing or 0))
	end
	return Vector2.new(widest, #lines * font.lineHeight * size / font.size)
end

------------------------------------------------------------------------
-- the TextLabel look-alike
------------------------------------------------------------------------

local TEXT_PROPS = {
	Text = true,
	TextSize = true,
	TextColor3 = true,
	TextTransparency = true,
	TextXAlignment = true,
	TextYAlignment = true,
	AutomaticSize = true,
	Outline = true,
	OutlineColor = true,
	LetterSpacing = true,
	Gutter = true,
	WrapWidth = true,
	-- Deferred: the letters are only made once Shown is true (a long list of names, most off the screen)
	Deferred = true,
	Shown = true,
	-- kept so code written for a TextLabel still runs
	Font = true,
	TextScaled = true,
	TextWrapped = true,
	RichText = true,
}

local function alignFactor(a: Enum.TextXAlignment | Enum.TextYAlignment): number
	if a == Enum.TextXAlignment.Center or a == Enum.TextYAlignment.Center then
		return 0.5
	elseif a == Enum.TextXAlignment.Right or a == Enum.TextYAlignment.Bottom then
		return 1
	end
	return 0
end

function BitmapText.label(fontName: string): any
	local frame = Instance.new("Frame")
	frame.Name = "Text"
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromOffset(0, 0)

	local holder = Instance.new("Frame")
	holder.Name = "Letters"
	holder.BackgroundTransparency = 1
	holder.BorderSizePixel = 0
	holder.Parent = frame

	local state: { [string]: any } = {
		Text = "",
		TextSize = 14,
		TextColor3 = Color3.new(1, 1, 1),
		TextTransparency = 0,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		AutomaticSize = Enum.AutomaticSize.None,
		Outline = 0,
		OutlineColor = Color3.new(0, 0, 0),
		LetterSpacing = 0,
		Gutter = 2,
		WrapWidth = 0,
		Deferred = false,
		Shown = true,
		Font = Enum.Font.Code,
		TextScaled = false,
		TextWrapped = false,
		RichText = false,
	}

	local fills: { ImageLabel } = {}
	local outlines: { ImageLabel } = {}
	local standIn: TextLabel? = nil
	local bounds = Vector2.zero
	local laidOut = false
	local pending = false

	-- every letter label ever made for this text, reused when the text changes (a score that
	-- changes every few frames made and threw away hundreds of labels a second otherwise)
	local pool: { ImageLabel } = {}
	local poolState: { { any } } = {}
	local stateOf: { [ImageLabel]: { any } } = {}
	local used = 0

	local function clearLetters()
		table.clear(fills)
		table.clear(outlines)
		used = 0
	end

	-- the next free label of the pool, set to show one glyph (a property is only set when it changes)
	local function takeLabel(
		image: string,
		rx: number,
		ry: number,
		rw: number,
		rh: number,
		x: number,
		y: number,
		w: number,
		h: number,
		z: number
	): ImageLabel
		used += 1
		local l = pool[used]
		local st = poolState[used]
		if not l then
			l = Instance.new("ImageLabel")
			l.BackgroundTransparency = 1
			l.BorderSizePixel = 0
			l.Parent = holder
			pool[used] = l
			st = {}
			poolState[used] = st
			stateOf[l] = st
		end
		if st[1] ~= image then
			st[1] = image
			l.Image = image
		end
		if st[2] ~= rx or st[3] ~= ry then
			st[2], st[3] = rx, ry
			l.ImageRectOffset = Vector2.new(rx, ry)
		end
		if st[4] ~= rw or st[5] ~= rh then
			st[4], st[5] = rw, rh
			l.ImageRectSize = Vector2.new(rw, rh)
		end
		if st[6] ~= x or st[7] ~= y then
			st[6], st[7] = x, y
			l.Position = UDim2.fromOffset(x, y)
		end
		if st[8] ~= w or st[9] ~= h then
			st[8], st[9] = w, h
			l.Size = UDim2.fromOffset(w, h)
		end
		if st[10] ~= z then
			st[10] = z
			l.ZIndex = z
		end
		if st[11] ~= true then
			st[11] = true
			l.Visible = true
		end
		return l
	end

	-- labels of the pool the new text doesn't need are hidden, not thrown away
	local function hideUnused()
		for i = used + 1, #pool do
			local st = poolState[i]
			if st[11] ~= false then
				st[11] = false
				pool[i].Visible = false
			end
		end
	end

	-- colors and see-through only (no new letters)
	local function paint()
		if standIn then
			standIn.TextColor3 = state.TextColor3
			standIn.TextTransparency = state.TextTransparency
			local stroke = standIn:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Color = state.OutlineColor
				stroke.Transparency = state.TextTransparency
			end
			return
		end
		local tr = state.TextTransparency
		for _, list in { fills, outlines } do
			local color = if list == fills then state.TextColor3 else state.OutlineColor
			for _, l in list do
				local st = stateOf[l]
				if st[12] ~= color then
					st[12] = color
					l.ImageColor3 = color
				end
				if st[13] ~= tr then
					st[13] = tr
					l.ImageTransparency = tr
				end
			end
		end
	end

	-- where the block of letters sits inside the frame
	local function place()
		local ax = alignFactor(state.TextXAlignment)
		local ay = alignFactor(state.TextYAlignment)
		local g = state.Gutter
		holder.AnchorPoint = Vector2.new(ax, ay)
		holder.Position = UDim2.new(ax, g * (1 - 2 * ax), ay, g * (1 - 2 * ay))
		holder.Size = UDim2.fromOffset(bounds.X, bounds.Y)
		if state.AutomaticSize ~= Enum.AutomaticSize.None then
			local cur = frame.Size
			local w = if state.AutomaticSize ~= Enum.AutomaticSize.Y then bounds.X + g * 2 else cur.X.Offset
			local h = if state.AutomaticSize ~= Enum.AutomaticSize.X then bounds.Y + g * 2 else cur.Y.Offset
			frame.Size = UDim2.new(cur.X.Scale, w, cur.Y.Scale, h)
		end
	end

	local function layout()
		laidOut = true
		clearLetters()
		frame:SetAttribute("Text", state.Text)
		local font = BitmapText.getFont(fontName)
		local size = state.TextSize
		bounds = BitmapText.measure(fontName, state.Text, size, state.LetterSpacing, state.WrapWidth)
		if state.Deferred and not state.Shown then
			-- the size is known (for the code that lays things out), the letters wait to be seen
			pending = true
			hideUnused()
			place()
			return
		end
		pending = false

		if not font or not BitmapText.isReady(fontName) then
			-- stand-in until the font's picture is uploaded
			if not standIn then
				local s = Instance.new("TextLabel")
				s.Name = "StandIn"
				s.BackgroundTransparency = 1
				s.Size = UDim2.fromScale(1, 1)
				s.Parent = holder
				local stroke = Instance.new("UIStroke")
				stroke.Parent = s
				standIn = s
			end
			local s = standIn :: TextLabel
			s.Font = STAND_IN_FONT[fontName] or Enum.Font.Code
			s.TextSize = size
			s.Text = state.Text
			s.TextXAlignment = state.TextXAlignment
			s.TextYAlignment = state.TextYAlignment
			s.TextWrapped = state.WrapWidth > 0
			local stroke = s:FindFirstChildOfClass("UIStroke") :: UIStroke
			stroke.Thickness = state.Outline
			stroke.Enabled = state.Outline > 0
			hideUnused()
			place()
			paint()
			return
		end
		if standIn then
			standIn:Destroy()
			standIn = nil
		end

		local k = size / font.size
		local ax = alignFactor(state.TextXAlignment)
		local lineH = font.lineHeight * k
		local pageIds = {}
		for i, page in font.pages do
			pageIds[i] = Assets.imageId(page.key)
		end
		local outline = state.Outline
		for li, line in layoutLines(font, state.Text, size, state.LetterSpacing, state.WrapWidth) do
			local w = lineWidth(font, line, size, state.LetterSpacing)
			local penX = (bounds.X - w) * ax
			local penY = (li - 1) * lineH
			local prev: number? = nil
			for _, code in utf8.codes(line) do
				local g = glyphOf(font, code)
				if not g then
					continue
				end
				if prev and font.kerning then
					penX += (font.kerning[prev .. "," .. code] or 0) * k
				end
				if g.page then
					local function letter(dx: number, dy: number, z: number): ImageLabel
						return takeLabel(
							pageIds[g.page] or "",
							g.x,
							g.y,
							g.w,
							g.h,
							penX + g.ox * k + dx,
							penY + g.oy * k + dy,
							g.w * k,
							g.h * k,
							z
						)
					end
					if outline > 0 then
						-- FlxText draws the border in rings out to its size; two rings look the same
						for _, d in OUTLINE_DIRS do
							table.insert(outlines, letter(d.X * outline, d.Y * outline, 1))
						end
						if outline >= 2 then
							for _, d in OUTLINE_DIRS do
								table.insert(outlines, letter(d.X * outline / 2, d.Y * outline / 2, 1))
							end
						end
					end
					table.insert(fills, letter(0, 0, 2))
				end
				penX += g.adv * k + state.LetterSpacing
				prev = code
			end
		end
		hideUnused()
		place()
		paint()
	end

	local proxy = {}
	local mt = {}
	mt.__index = function(_, key: string): any
		if key == "TextBounds" then
			if not laidOut then
				layout()
			end
			return bounds
		elseif key == "Instance" then
			return frame
		elseif TEXT_PROPS[key] then
			return state[key]
		end
		local value = (frame :: any)[key]
		if type(value) == "function" then
			return function(_self, ...)
				return value(frame, ...)
			end
		end
		return value
	end
	mt.__newindex = function(_, key: string, value: any)
		if TEXT_PROPS[key] then
			if state[key] == value then
				return
			end
			state[key] = value
			if key == "Shown" or key == "Deferred" then
				if pending and (value == true or key == "Deferred") then
					layout()
				end
				return
			end
			if pending then
				-- nothing on the screen to update until the letters are made
				if key ~= "TextColor3" and key ~= "TextTransparency" and key ~= "OutlineColor" then
					layout()
				end
				return
			end
			if key == "TextColor3" or key == "TextTransparency" or key == "OutlineColor" then
				if laidOut then
					paint()
				end
			elseif key == "TextXAlignment" or key == "TextYAlignment" or key == "AutomaticSize" or key == "Gutter" then
				layout()
			elseif key == "Font" or key == "TextScaled" or key == "TextWrapped" or key == "RichText" then
				return
			else
				layout()
			end
			return
		end
		(frame :: any)[key] = value
	end
	setmetatable(proxy, mt)
	layout()
	return proxy
end

return BitmapText
