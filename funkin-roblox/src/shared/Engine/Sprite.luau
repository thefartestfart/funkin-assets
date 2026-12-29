--!strict
-- Sprite: a small copy of HaxeFlixel's FlxSprite for Roblox GUIs.
--
-- Coordinates are in Funkin's game pixels (1280 x 720). The Canvas scales the
-- whole thing to the player's screen, so positions here match the original
-- game's numbers exactly. Positions are set with UDim2 *scale* values so they
-- stay smooth (Roblox rounds pixel offsets to whole numbers).
--
-- Two kinds:
--   Sprite.image(parent, "menuBG", fallbackColor)        a plain picture
--   Sprite.atlas(parent, "mainmenu/storymode", label)     a Sparrow spritesheet with animations

local Assets = require(script.Parent.Assets)
local Warm = require(script.Parent.Warm)
local Canvas = require(script.Parent.Canvas)
local Config = require(script.Parent.Parent.Config)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

local Sprite = {}
Sprite.__index = Sprite

local function newBase(parent: Instance)
	local self = setmetatable({}, Sprite) :: any
	self.x = 0
	self.y = 0
	self.width = 0
	self.height = 0
	self.offsetX = 0
	self.offsetY = 0
	self.originX = 0
	self.originY = 0
	self.scaleX = 1
	self.scaleY = 1
	-- scrollFactor: how much the camera's scroll moves this sprite (0 = pinned to screen)
	self.scrollX = 1
	self.scrollY = 1
	self.alpha = 1
	self.visible = true
	self.frameWidth = 0
	self.frameHeight = 0
	self.zIndex = 1
	self.angle = 0 -- degrees, clockwise, around the origin (FlxSprite.angle)
	-- extras used by story menu props (Funkin's Bopper) and other screens
	self.color = Color3.new(1, 1, 1) -- multiplies the picture, like FlxSprite.color
	self.flipX = false
	self.flipY = false
	self.pixelated = false -- antialiasing = false
	self.animOffsetX = 0 -- Bopper animation offsets (subtracted, times scale)
	self.animOffsetY = 0
	self.paused = false -- animation.paused
	self.onFinish = nil :: ((string) -> ())? -- animation.onFinish
	self._parent = parent
	return self
end

local function udim(px: number, py: number): UDim2
	return UDim2.fromScale(px / GAME_W, py / GAME_H)
end

-- Puts a GUI box on screen; with a zoomed camera the box is scaled around the
-- middle of the screen, like FlxCamera.zoom.
-- what each label was last given, so a frame only touches the properties that changed: a song
-- draws hundreds of labels, and setting every property of each one every frame cost real time
local lastSet: { [Instance]: { [string]: any } } = setmetatable({}, { __mode = "k" }) :: any
local function put(gui: Instance, key: string, value: any)
	local c = lastSet[gui]
	if not c then
		c = {}
		lastSet[gui] = c
	end
	if c[key] ~= value then
		c[key] = value;
		(gui :: any)[key] = value
	end
end
Sprite.put = put

local function place(gui: GuiObject, camera: any, left: number, top: number, w: number, h: number, zf: number?)
	local z = if camera and camera.zoom then camera.zoom else 1
	-- Codename's zoomFactor: the sprite gets lerp(1, zoom, zoomFactor) (0 = not zoomed at all)
	if zf and zf ~= 1 then
		z = 1 + (z - 1) * zf
	end
	if z ~= 1 then
		left = GAME_W / 2 + (left - GAME_W / 2) * z
		top = GAME_H / 2 + (top - GAME_H / 2) * z
		w *= z
		h *= z
	end
	local c = lastSet[gui]
	if not c then
		c = {}
		lastSet[gui] = c
	end
	-- compared as plain numbers (cheaper than making a UDim2 to compare)
	if c.l ~= left or c.t ~= top then
		c.l, c.t = left, top
		gui.Position = udim(left, top)
	end
	if c.w ~= w or c.h ~= h then
		c.w, c.h = w, h
		gui.Size = udim(w, h)
	end
end
Sprite.place = place

------------------------------------------------------------------------
-- Plain image sprite
------------------------------------------------------------------------

-- fallbackSize is used for layout when the image hasn't been uploaded yet;
-- label (optional) is written on the stand-in box
function Sprite.image(parent: Instance, path: string, fallbackColor: Color3, fallbackSize: Vector2?, label: string?)
	local self = newBase(parent)
	self.kind = "image"
	local data = Assets.getImage(path)
	self.data = data

	local container = Instance.new("Frame")
	container.Name = path
	container.BorderSizePixel = 0
	container.Parent = parent
	self.gui = container

	if data then
		self.frameWidth, self.frameHeight = data.width, data.height
		container.BackgroundTransparency = 1
		self._tiles = {}
		for _, tile in data.tiles do
			local label = Instance.new("ImageLabel")
			label.Name = tile.key
			label.BackgroundTransparency = 1
			label.BorderSizePixel = 0
			label.Image = Assets.imageId(tile.key) or ""
			label.Position = UDim2.fromScale(tile.x / data.width, tile.y / data.height)
			label.Size = UDim2.fromScale(tile.w / data.width, tile.h / data.height)
			label.Parent = container
			label:SetAttribute("tx", tile.x)
			label:SetAttribute("ty", tile.y)
			label:SetAttribute("tw", tile.w)
			label:SetAttribute("th", tile.h)
			table.insert(self._tiles, label)
		end
	else
		local size = fallbackSize or Vector2.new(GAME_W, GAME_H)
		self.frameWidth, self.frameHeight = size.X, size.Y
		container.BackgroundColor3 = fallbackColor
		container.BackgroundTransparency = 0
		if label then
			local text = Instance.new("TextLabel")
			text.Name = "StandIn"
			text.BackgroundTransparency = 1
			text.Size = UDim2.fromScale(1, 1)
			text.Font = Enum.Font.FredokaOne
			text.TextScaled = true
			text.TextColor3 = Color3.new(1, 1, 1)
			text.Text = label
			local stroke = Instance.new("UIStroke")
			stroke.Thickness = 2
			stroke.Parent = text
			text.Parent = container
			self._standInText = text
		end
	end

	self.width, self.height = self.frameWidth, self.frameHeight
	self:centerOrigin()
	return self
end

-- A plain coloured box (FlxSprite.makeGraphic): no picture to look up
function Sprite.solid(parent: Instance, color: Color3, width: number, height: number, name: string?)
	local self = newBase(parent)
	self.kind = "image"
	local container = Instance.new("Frame")
	container.Name = name or "Solid"
	container.BorderSizePixel = 0
	container.BackgroundColor3 = color
	container.BackgroundTransparency = 0
	container.Parent = parent
	self.gui = container
	self.frameWidth, self.frameHeight = width, height
	self.width, self.height = width, height
	self:centerOrigin()
	return self
end

------------------------------------------------------------------------
-- Sparrow atlas sprite (animated)
------------------------------------------------------------------------

-- label is shown as text when the spritesheet hasn't been uploaded yet;
-- fallbackSize is the stand-in's box size (defaults to a main menu button's)
function Sprite.atlas(parent: Instance, path: string, label: string?, fallbackSize: Vector2?)
	local self = newBase(parent)
	self.kind = "atlas"
	local data = Assets.getAtlas(path)
	self.data = data
	self.animations = {}
	self.curAnim = nil
	self.curFrame = nil
	self.finished = false
	self.fallbackSize = fallbackSize

	if data then
		local img = Instance.new("ImageLabel")
		img.Name = path
		img.BackgroundTransparency = 1
		img.BorderSizePixel = 0
		img.Parent = parent
		self.gui = img
		self._pageIds = {}
		for i, page in data.pages do
			self._pageIds[i] = Assets.imageId(page.key) or ""
		end
		-- A sheet on more than one page gets one ImageLabel per page, all kept, and only the
		-- current one shown. Swapping one label's Image between pages made Roblox drop the
		-- old picture and fetch the new one again, so the sprite blinked out between frames.
		if #data.pages > 1 then
			self._pageGuis = {}
			for i in data.pages do
				local pg = Instance.new("ImageLabel")
				pg.Name = "Page" .. i
				pg.BackgroundTransparency = 1
				pg.BorderSizePixel = 0
				pg.Size = UDim2.fromScale(1, 1)
				-- its picture is set the first time the page is shown: a label with a picture can
				-- keep it in memory, and many pages (an ending animation's) are never shown at all
				pg.Visible = false
				pg.Parent = img
				self._pageGuis[i] = pg
			end
		end
	else
		local text = Instance.new("TextLabel")
		text.Name = path
		text.BackgroundTransparency = 1
		text.Text = label or path
		text.Font = Enum.Font.FredokaOne
		text.TextScaled = true
		text.TextColor3 = Color3.new(1, 1, 1)
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 3
		stroke.Parent = text
		text.Parent = parent
		self.gui = text
		self._stroke = stroke
	end
	-- like flixel, a spritesheet shows its first picture until an animation plays
	if data and data.frames[1] then
		self:_setFrame(data.frames[1])
	elseif not data and fallbackSize then
		self:_setFrame(self:_fakeFrames("", path, 1)[1])
	end
	self.width, self.height = self.frameWidth, self.frameHeight
	self:centerOrigin()
	return self
end

-- Same rule as flixel's animation.addByPrefix: every frame whose name starts
-- with `prefix`, sorted by the number at the end of its name.
function Sprite:addByPrefix(name: string, prefix: string, fps: number?, looped: boolean?)
	local anim = { name = name, fps = fps or 30, looped = if looped == nil then true else looped, frames = {} }
	if self.data then
		local found = {}
		for _, frame in self.data.frames do
			if string.sub(frame.name, 1, #prefix) == prefix then
				table.insert(found, frame)
			end
		end
		local order = {}
		for i, frame in found do
			order[frame] = i
		end
		local function index(frame): number
			local rest = string.sub(frame.name, #prefix + 1)
			return tonumber(string.match(rest, "^%d+") or string.match(rest, "(%d+)$")) or 0
		end
		-- table.sort isn't stable, so equal numbers keep the file's order
		table.sort(found, function(a, b)
			local ia, ib = index(a), index(b)
			if ia ~= ib then
				return ia < ib
			end
			return order[a] < order[b]
		end)
		anim.frames = found
		if #found == 0 then
			if Config.DEBUG_ANIMATION_WARNINGS then
				warn("[Funkin] No frames start with '" .. prefix .. "' in " .. tostring(self.gui.Name))
			end
		end
	else
		anim.frames = self:_fakeFrames(name, prefix, 1)
	end
	self.animations[name] = anim
end

function Sprite:_fakeFrames(name: string, prefix: string, count: number)
	local w, h
	if self.fallbackSize then
		w, h = self.fallbackSize.X, self.fallbackSize.Y
	else
		-- Stand-in sizes, close to the base game's menu buttons
		local isSelected = string.find(name, "selected") ~= nil
		w, h = if isSelected then 796 else 615, if isSelected then 181 else 122
	end
	local frames = {}
	for _ = 1, math.max(1, count) do
		table.insert(frames, { name = prefix, fake = true, fw = w, fh = h })
	end
	return frames
end

-- flixel's animation.add(name, frames): frames by their place in the sheet, counted from 0
-- (packer sheets, whose frames have no useful names)
function Sprite:addByFrameNumbers(name: string, numbers: { number }, fps: number?, looped: boolean?)
	local anim = { name = name, fps = fps or 30, looped = if looped == nil then true else looped, frames = {} }
	if self.data then
		for _, n in numbers do
			local frame = self.data.frames[n + 1]
			if frame then
				table.insert(anim.frames, frame)
			end
		end
	else
		anim.frames = self:_fakeFrames(name, name, 1)
	end
	self.animations[name] = anim
end

-- Same rule as flixel's animation.addByIndices: for each index, the frame named
-- prefix .. <that number> .. postfix (the number may have leading zeros).
function Sprite:addByIndices(
	name: string,
	prefix: string,
	indices: { number },
	postfix: string?,
	fps: number?,
	looped: boolean?
)
	local post = postfix or ""
	local anim = { name = name, fps = fps or 30, looped = if looped == nil then true else looped, frames = {} }
	if self.data then
		local byNumber: { [number]: any } = {}
		for _, frame in self.data.frames do
			local n = frame.name
			if string.sub(n, 1, #prefix) == prefix and (post == "" or string.sub(n, -#post) == post) then
				local middle = string.sub(n, #prefix + 1, #n - #post)
				local num = tonumber(middle)
				if num and byNumber[num] == nil then
					byNumber[num] = frame
				end
			end
		end
		for _, i in indices do
			local frame = byNumber[i]
			if frame then
				table.insert(anim.frames, frame)
			end
		end
		if #anim.frames == 0 then
			if Config.DEBUG_ANIMATION_WARNINGS then
				warn("[Funkin] No frames for '" .. prefix .. "' with those numbers in " .. tostring(self.gui.Name))
			end
		end
	else
		anim.frames = self:_fakeFrames(name, prefix, #indices)
	end
	self.animations[name] = anim
end

function Sprite:_setFrame(frame)
	self.curFrame = frame
	self.frameWidth = frame.fw
	self.frameHeight = frame.fh
end

-- Like animation.play(name, force, reversed (ignored), startFrame = 0)
function Sprite:play(name: string, force: boolean?, _reversed: boolean?, startFrame: number?)
	local anim = self.animations[name]
	if not anim then
		warn("[Funkin] Unknown animation " .. name)
		return
	end
	-- flixel only ignores the call if that animation is still playing
	if self.curAnim == anim and not force and not self.finished then
		return
	end
	self.curAnim = anim
	self.animTime = 0
	self.animIndex = math.clamp((startFrame or 0) + 1, 1, math.max(1, #anim.frames))
	self.paused = false
	self.finished = #anim.frames <= 1 and not anim.looped
	if anim.frames[self.animIndex] then
		self:_setFrame(anim.frames[self.animIndex])
	end
	if self._stroke then
		local selected = string.find(name, "selected") ~= nil
		local text = self.gui :: TextLabel
		text.TextColor3 = if selected then Color3.fromRGB(255, 230, 90) else Color3.new(1, 1, 1)
	end
end

function Sprite:update(dt: number)
	local anim = self.curAnim
	if not anim or #anim.frames <= 1 or self.finished or self.paused then
		return
	end
	self.animTime += dt
	local delay = 1 / anim.fps
	while self.animTime >= delay and not self.finished do
		self.animTime -= delay
		if self.animIndex < #anim.frames then
			self.animIndex += 1
		elseif anim.looped then
			self.animIndex = 1
		else
			self.finished = true
		end
		self:_setFrame(anim.frames[self.animIndex])
	end
	if self.finished and self.onFinish then
		self.onFinish(anim.name)
	end
end

function Sprite:hasAnimation(name: string): boolean
	return self.animations ~= nil and self.animations[name] ~= nil
end

function Sprite:getCurrentAnimation(): string?
	return if self.curAnim then self.curAnim.name else nil
end

------------------------------------------------------------------------
-- Shared helpers (same names and maths as FlxSprite)
------------------------------------------------------------------------

function Sprite:centerOrigin()
	self.originX = self.frameWidth * 0.5
	self.originY = self.frameHeight * 0.5
end

function Sprite:updateHitbox()
	self.width = math.abs(self.scaleX) * self.frameWidth
	self.height = math.abs(self.scaleY) * self.frameHeight
	self.offsetX = -0.5 * (self.width - self.frameWidth)
	self.offsetY = -0.5 * (self.height - self.frameHeight)
	self:centerOrigin()
end

-- setGraphicSize(width) keeps the aspect ratio, like flixel when height is 0
function Sprite:setGraphicSize(width: number, height: number?)
	local h = height or 0
	if width <= 0 and h <= 0 then
		return
	end
	local newX = width / self.frameWidth
	local newY = h / self.frameHeight
	self.scaleX = if width <= 0 then newY else newX
	self.scaleY = if h <= 0 then newX else newY
end

function Sprite:screenCenter()
	self.x = (GAME_W - self.width) / 2
	self.y = (GAME_H - self.height) / 2
end

function Sprite:getGraphicMidpoint(): (number, number)
	local sx = self.originX * self.scaleX
	local sy = self.originY * self.scaleY
	local left = self.x + self.originX - self.offsetX - sx
	local top = self.y + self.originY - self.offsetY - sy
	return left + self.frameWidth * self.scaleX / 2, top + self.frameHeight * self.scaleY / 2
end

-- Draws the sprite for the current frame, using the camera's scroll.
function Sprite:render(camera)
	local gui = self.gui
	local shown = self.visible and self.alpha > 0
	gui.Visible = shown
	put(gui, "ZIndex", self.zIndex)
	if not shown then
		return
	end

	local camX = if camera then camera.scrollX else 0
	local camY = if camera then camera.scrollY else 0
	-- screen position of the untransformed frame box (flixel: getScreenPosition - offset)
	local sx, sy = self.scaleX, self.scaleY
	local px = self.x - camX * self.scrollX - self.offsetX - self.animOffsetX * sx
	local py = self.y - camY * self.scrollY - self.offsetY - self.animOffsetY * sy

	if self.kind == "image" then
		local left = px + self.originX - self.originX * sx
		local top = py + self.originY - self.originY * sy
		local w, h = self.frameWidth * sx, self.frameHeight * sy
		if self.angle ~= 0 then
			-- turned around the origin, as with an atlas frame below
			local ox, oy = px + self.originX, py + self.originY
			local dx, dy = left + w / 2 - ox, top + h / 2 - oy
			local r = math.rad(self.angle)
			local c, sn = math.cos(r), math.sin(r)
			left += (dx * c - dy * sn) - dx
			top += (dx * sn + dy * c) - dy
		end
		put(gui, "Rotation", self.angle)
		place(gui, camera, left, top, w, h, self.zoomFactor)
		if self._tiles then
			local tr, col = 1 - self.alpha, self.color
			local rs = if self.pixelated then Enum.ResamplerMode.Pixelated else Enum.ResamplerMode.Default
			for _, t in self._tiles do
				put(t, "ImageTransparency", tr)
				put(t, "ImageColor3", col)
				put(t, "ResampleMode", rs)
			end
			-- flipX / flipY on a plain picture: mirror each tile and its place
			local flipKey = (if self.flipX then 1 else 0) + (if self.flipY then 2 else 0)
			if flipKey ~= (self._flipKey or 0) then
				self._flipKey = flipKey
				local d = self.data
				for _, t in self._tiles do
					local tx, ty = t:GetAttribute("tx"), t:GetAttribute("ty")
					local tw, th = t:GetAttribute("tw"), t:GetAttribute("th")
					local x = if self.flipX then d.width - tx - tw else tx
					local y = if self.flipY then d.height - ty - th else ty
					t.Position = UDim2.fromScale(x / d.width, y / d.height)
					t.ImageRectOffset = Vector2.new(if self.flipX then tw else 0, if self.flipY then th else 0)
					t.ImageRectSize = if flipKey == 0
						then Vector2.zero
						else Vector2.new(if self.flipX then -tw else tw, if self.flipY then -th else th)
				end
			end
		else
			put(gui, "BackgroundTransparency", 1 - self.alpha)
			if self._standInText then
				self._standInText.TextTransparency = 1 - self.alpha
				self._standInText.TextColor3 = self.color
			end
		end
		return
	end

	local frame = self.curFrame
	if not frame then
		gui.Visible = false
		return
	end

	if frame.fake then
		-- stand-in text box fills the whole frame box
		local left = px + self.originX - self.originX * sx
		local top = py + self.originY - self.originY * sy
		place(gui, camera, left, top, frame.fw * sx, frame.fh * sy, self.zoomFactor)
		gui.TextTransparency = 1 - self.alpha
		self._stroke.Transparency = 1 - self.alpha
		if self.color ~= Color3.new(1, 1, 1) then
			gui.TextColor3 = self.color
		end
		return
	end

	-- trimmed picture sits at (-frameX, -frameY) inside the frame box;
	-- flipping mirrors it inside that box, like flixel
	local fx = if self.flipX then frame.fw - frame.ox - frame.ow else frame.ox
	local fy = if self.flipY then frame.fh - frame.oy - frame.oh else frame.oy
	local left = px + self.originX + (fx - self.originX) * sx
	local top = py + self.originY + (fy - self.originY) * sy
	local w, h = frame.ow * sx, frame.oh * sy
	if self.angle ~= 0 then
		-- Roblox turns a box around its own middle; flixel turns the sprite around its origin
		local ox, oy = px + self.originX, py + self.originY
		local dx, dy = left + w / 2 - ox, top + h / 2 - oy
		local r = math.rad(self.angle)
		local c, sn = math.cos(r), math.sin(r)
		left += (dx * c - dy * sn) - dx
		top += (dx * sn + dy * c) - dy
	end
	put(gui, "Rotation", self.angle)
	place(gui, camera, left, top, w, h, self.zoomFactor)
	local pageGuis = self._pageGuis
	if pageGuis then
		-- the frame's own page label, inside the sprite's label, which draws nothing itself
		local cur = pageGuis[frame.page]
		if self._shownPage ~= cur then
			if self._shownPage then
				self._shownPage.Visible = false
			end
			local id = self._pageIds[frame.page] or ""
			if cur.Image ~= id then
				cur.Image = id
			end
			Warm.add(id)
			cur.Visible = true
			self._shownPage = cur
		end
		put(cur, "ZIndex", self.zIndex)
		put(gui, "ImageTransparency", 1)
		gui = cur
	else
		put(gui, "Image", self._pageIds[frame.page])
	end
	-- a negative rect size makes Roblox draw the picture mirrored
	-- the frame's corner and size only change with the frame or a flip
	local c = lastSet[gui]
	if not c then
		c = {}
		lastSet[gui] = c
	end
	if c.frame ~= frame or c.fx ~= self.flipX or c.fy ~= self.flipY then
		c.frame, c.fx, c.fy = frame, self.flipX, self.flipY
		gui.ImageRectOffset = Vector2.new(
			if self.flipX then frame.x + frame.w else frame.x,
			if self.flipY then frame.y + frame.h else frame.y
		)
		gui.ImageRectSize =
			Vector2.new(if self.flipX then -frame.w else frame.w, if self.flipY then -frame.h else frame.h)
	end
	put(gui, "ImageTransparency", 1 - self.alpha)
	put(gui, "ImageColor3", self.color)
	put(gui, "ResampleMode", if self.pixelated then Enum.ResamplerMode.Pixelated else Enum.ResamplerMode.Default)
end

function Sprite:destroy()
	if self.gui then
		self.gui:Destroy()
	end
end

return Sprite
