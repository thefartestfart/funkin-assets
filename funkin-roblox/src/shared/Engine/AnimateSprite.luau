--!strict
-- AnimateSprite: draws an Adobe Animate texture atlas, like FunkinSprite.createTextureAtlas
-- (flixel-animate's FlxAnimate) does in the original.
--
-- tools/build_assets.py works out in advance which picture pieces are drawn on each
-- frame and where, so here each frame is just a few ImageLabels to move about.
-- Moves, scales, turns and see-through fades all show. Skews, colour offsets and
-- filters (blur, glow) can't be done with Roblox images and are left out.
--
--   local s = AnimateSprite.new(layer, "title-screen-text", "PRESS ENTER TO BEGIN", Vector2.new(1480, 80))
--   s:addByFrameLabel("idle", "Idle", 24)
--   s:play("idle")

local Assets = require(script.Parent.Assets)
local Warm = require(script.Parent.Warm)
local Canvas = require(script.Parent.Canvas)
local Config = require(script.Parent.Parent.Config)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

local AnimateSprite = {}

-- what each piece label was last given, so a frame only sets what changed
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
local function getSet(gui: Instance, key: string): any
	local c = lastSet[gui]
	if c and c[key] ~= nil then
		return c[key]
	end
	return (gui :: any)[key]
end
AnimateSprite.__index = AnimateSprite

function AnimateSprite.new(parent: Instance, path: string, label: string?, fallbackSize: Vector2?)
	local self = setmetatable({}, AnimateSprite) :: any
	self.kind = "animate"
	self.x = 0
	self.y = 0
	self.offsetX = 0
	self.offsetY = 0
	self.scaleX = 1
	self.scaleY = 1
	self.scrollX = 1
	self.scrollY = 1
	self.alpha = 1
	self.visible = true
	self.zIndex = 1
	self.animations = {}
	self.curAnim = nil
	self.finished = false
	self.timelineFrame = 0 -- 0-based frame of the main timeline being shown
	self.color = Color3.new(1, 1, 1) -- multiplies every piece, like FlxSprite.color
	self.flipX = false
	self.paused = false
	self.onFinish = nil :: ((string) -> ())? -- anim.onFinish
	self._replaced = {} :: { [number]: any } -- tile -> { id, w, h } of the picture drawn there instead (replaceSprite)
	-- the colour for pieces the build tool marked as filled by a script (Lock.hx's "color" layer)
	self.layerTint = nil :: Color3?

	local data = Assets.getAnimate(path)
	self.data = data

	local container = Instance.new("Frame")
	container.Name = path
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.Size = UDim2.fromScale(1, 1)
	container.Parent = parent
	self.gui = container

	if data then
		self.frameWidth, self.frameHeight = data.bounds.w, data.bounds.h
		self._pageIds = {}
		for i, page in data.pages do
			self._pageIds[i] = Assets.imageId(page.key) or ""
		end
		self._labels = {} :: { ImageLabel }
		self._slotLabels = {} :: { { [string]: ImageLabel } }
	else
		local size = fallbackSize or Vector2.new(600, 100)
		self.frameWidth, self.frameHeight = size.X, size.Y
		local text = Instance.new("TextLabel")
		text.Name = "StandIn"
		text.BackgroundTransparency = 1
		text.Text = label or path
		text.Font = Enum.Font.FredokaOne
		text.TextScaled = true
		text.TextColor3 = Color3.new(1, 1, 1)
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 3
		stroke.Parent = text
		text.Parent = container
		self._text = text
		self._stroke = stroke
	end
	self.width, self.height = self.frameWidth, self.frameHeight
	self.originX, self.originY = self.frameWidth / 2, self.frameHeight / 2
	return self
end

-- finds a frame label, or with `symbol` a symbol the tool turned into its own group of frames
-- (those come after the main timeline's labels, so they win when a name is used for both)
function AnimateSprite:_findLabel(label: string, symbol: boolean?): any?
	local labels = self.data.labels
	if symbol then
		for i = #labels, 1, -1 do
			if labels[i].name == label then
				return labels[i]
			end
		end
		return nil
	end
	-- flixel-animate trims trailing spaces off the atlas's labels ("up " matches "up")
	for _, l in labels do
		if l.name == label or string.match(l.name, "^(.-)%s*$") == label then
			return l
		end
	end
	return nil
end

-- anim.addByFrameLabel(name, label, fps, looped = true); anim.addBySymbol when `symbol` is true
function AnimateSprite:addByFrameLabel(name: string, label: string, fps: number?, looped: boolean?, symbol: boolean?)
	local anim = { name = name, fps = fps or 24, looped = if looped == nil then true else looped, frames = {} }
	if self.data then
		local l = self:_findLabel(label, symbol)
		if l then
			for i = l.start, l.start + l.length - 1 do
				table.insert(anim.frames, i)
			end
		end
		if #anim.frames == 0 and Config.DEBUG_ANIMATION_WARNINGS then
			warn(
				"[Funkin] No "
					.. (if symbol then "symbol" else "frame label")
					.. " '"
					.. label
					.. "' in "
					.. self.gui.Name
			)
		end
	else
		anim.frames = { 0 }
		anim.standInLabel = label
	end
	self.animations[name] = anim
end

function AnimateSprite:addBySymbol(name: string, symbol: string, fps: number?, looped: boolean?)
	self:addByFrameLabel(name, symbol, fps, looped, true)
end

-- anim.addByFrameLabelIndices / addBySymbolIndices: only the listed frames (0-based) of the label
function AnimateSprite:addByFrameLabelIndices(
	name: string,
	label: string,
	indices: { number },
	fps: number?,
	looped: boolean?,
	symbol: boolean?
)
	local anim = { name = name, fps = fps or 24, looped = if looped == nil then true else looped, frames = {} }
	if self.data then
		local l = self:_findLabel(label, symbol)
		if l then
			for _, i in indices do
				if i >= 0 and i < l.length then
					table.insert(anim.frames, l.start + i)
				end
			end
		end
		if #anim.frames == 0 and Config.DEBUG_ANIMATION_WARNINGS then
			warn("[Funkin] No frames for '" .. label .. "' with those numbers in " .. self.gui.Name)
		end
	else
		anim.frames = { 0 }
		anim.standInLabel = label
	end
	self.animations[name] = anim
end

function AnimateSprite:addBySymbolIndices(
	name: string,
	symbol: string,
	indices: { number },
	fps: number?,
	looped: boolean?
)
	self:addByFrameLabelIndices(name, symbol, indices, fps, looped, true)
end

-- Plays the whole main timeline
function AnimateSprite:addByTimeline(name: string, fps: number?, looped: boolean?)
	local anim = { name = name, fps = fps or 24, looped = if looped == nil then true else looped, frames = {} }
	if self.data then
		for i = 0, #self.data.timeline - 1 do
			table.insert(anim.frames, i)
		end
	else
		anim.frames = { 0 }
	end
	self.animations[name] = anim
end

-- play(name, force, reversed, startFrame = 0); reversed runs the frames from the last one back
-- (pico-blazin.hxc plays its "Hit Spin" that way)
function AnimateSprite:play(name: string, force: boolean?, reversed: boolean?, startFrame: number?)
	local anim = self.animations[name]
	if not anim then
		warn("[Funkin] Unknown animation " .. name)
		return
	end
	if self.curAnim == anim and not force and not self.finished and not self.paused then
		return
	end
	self.curAnim = anim
	self.paused = false
	self.animTime = 0
	self.reversed = reversed == true
	local first = (startFrame or 0) + 1
	if self.reversed then
		first = #anim.frames - (startFrame or 0)
	end
	self.animIndex = math.clamp(first, 1, math.max(1, #anim.frames))
	self.finished = #anim.frames <= 1 and not anim.looped
	self.timelineFrame = anim.frames[self.animIndex] or 0
end

function AnimateSprite:hasAnimation(name: string): boolean
	return self.animations[name] ~= nil
end

function AnimateSprite:getCurrentAnimation(): string?
	return if self.curAnim then self.curAnim.name else nil
end

-- 0-based frame within the playing animation (anim.curAnim.curFrame)
function AnimateSprite:getCurFrame(): number
	return (self.animIndex or 1) - 1
end

function AnimateSprite:setCurFrame(frame: number)
	local anim = self.curAnim
	if not anim then
		return
	end
	self.animIndex = math.clamp(frame + 1, 1, math.max(1, #anim.frames))
	self.timelineFrame = anim.frames[self.animIndex] or 0
end

function AnimateSprite:pause()
	self.paused = true
end

function AnimateSprite:isAnimationFinished(): boolean
	return self.finished
end

-- Draws another uploaded picture wherever the atlas drew the named picture, like
-- flixel-animate's symbol swapping (the album roll puts each album's cover in its frame).
-- The new picture should be the same size as the one it replaces.
function AnimateSprite:replaceSprite(spriteName: string, imageKey: string?)
	if not self.data or not self.data.sprites then
		return
	end
	for _, tileIndex in self.data.sprites[spriteName] or {} do
		if imageKey then
			-- the new picture is one image (one tile, up to 1024 px); its key is the tile's
			local img = Assets.getImage(imageKey)
			local tile = img and img.tiles and img.tiles[1]
			-- the whole new picture is squeezed into the old one's place, whatever its size
			-- (a mod's 500 px album cover in the base game's 262 px slot)
			self._replaced[tileIndex] = {
				id = (tile and Assets.imageId(tile.key)) or "",
				w = if tile then tile.w else nil,
				h = if tile then tile.h else nil,
			}
		else
			self._replaced[tileIndex] = nil
		end
	end
end

function AnimateSprite:update(dt: number)
	local anim = self.curAnim
	if not anim or self.finished or self.paused then
		return
	end
	if #anim.frames <= 1 then
		if not anim.looped then
			self.finished = true
			if self.onFinish then
				self.onFinish(anim.name)
			end
		end
		return
	end
	self.animTime += dt
	local delay = 1 / anim.fps
	while self.animTime >= delay and not self.finished and self.curAnim == anim and not self.paused do
		self.animTime -= delay
		if self.reversed and self.animIndex > 1 then
			self.animIndex -= 1
			self.timelineFrame = anim.frames[self.animIndex]
		elseif self.reversed and anim.looped then
			self.animIndex = #anim.frames
			self.timelineFrame = anim.frames[self.animIndex]
		elseif not self.reversed and self.animIndex < #anim.frames then
			self.animIndex += 1
			self.timelineFrame = anim.frames[self.animIndex]
		elseif anim.looped then
			self.animIndex = 1
			self.timelineFrame = anim.frames[self.animIndex]
		else
			self.finished = true
			if self.onFinish then
				self.onFinish(anim.name)
			end
		end
	end
end

function AnimateSprite:updateHitbox()
	self.width = math.abs(self.scaleX) * self.frameWidth
	self.height = math.abs(self.scaleY) * self.frameHeight
	self.offsetX = -0.5 * (self.width - self.frameWidth)
	self.offsetY = -0.5 * (self.height - self.frameHeight)
	self.originX, self.originY = self.frameWidth / 2, self.frameHeight / 2
end

function AnimateSprite:screenCenter()
	self.x = (GAME_W - self.width) / 2
	self.y = (GAME_H - self.height) / 2
end

-- one piece of a frame, drawn as an ImageLabel centred on its point
local function newPiece(i: number, container: Instance): ImageLabel
	local label = Instance.new("ImageLabel")
	label.Name = "Piece" .. i
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.ZIndex = i
	label.Parent = container
	return label
end

function AnimateSprite:render(camera)
	local container = self.gui
	container.ZIndex = self.zIndex
	container.Visible = self.visible and self.alpha > 0
	if not container.Visible then
		return
	end

	local camX = if camera then camera.scrollX else 0
	local camY = if camera then camera.scrollY else 0
	local px = self.x - camX * self.scrollX - self.offsetX
	local py = self.y - camY * self.scrollY - self.offsetY
	local sx, sy = self.scaleX, self.scaleY
	local ox, oy = self.originX, self.originY

	if not self.data then
		local text = self._text :: TextLabel
		text.Position = UDim2.fromScale((px + ox - ox * sx) / GAME_W, (py + oy - oy * sy) / GAME_H)
		text.Size = UDim2.fromScale(self.frameWidth * sx / GAME_W, self.frameHeight * sy / GAME_H)
		text.TextTransparency = 1 - self.alpha
		self._stroke.Transparency = 1 - self.alpha
		local anim = self.curAnim
		if anim and anim.standInLabel == "Confirm" then
			-- the original flashes between two pictures here
			text.TextColor3 = if math.floor(os.clock() * 24) % 2 == 0
				then Color3.new(1, 1, 1)
				else Color3.fromRGB(0, 255, 255)
		end
		return
	end

	local data = self.data
	local frameIndex = data.timeline[self.timelineFrame + 1] or 1
	local cmds = data.frames[frameIndex] or {}
	local labels = self._labels

	for i, cmd in cmds do
		local label = labels[i]
		if not label then
			label = newPiece(i, container)
			labels[i] = label
		end
		local tile = data.tiles[cmd[1]]
		local a, b, c, d, tx, ty = cmd[2], cmd[3], cmd[4], cmd[5], cmd[6], cmd[7]
		if self.flipX then
			-- mirror inside the atlas box
			a, c, tx = -a, -c, self.frameWidth - tx
		end
		local w, h = tile.w, tile.h
		-- centre of the piece, in the atlas's own box
		local cx = a * w / 2 + c * h / 2 + tx
		local cy = b * w / 2 + d * h / 2 + ty
		local scaleA = math.sqrt(a * a + b * b)
		local scaleB = if scaleA ~= 0 then (a * d - b * c) / scaleA else 0
		local angle = math.deg(math.atan2(b, a))
		-- same as flixel: offset from the origin is scaled, then put on screen
		local screenX = px + ox + (cx - ox) * sx
		local screenY = py + oy + (cy - oy) * sy
		local z = if camera and camera.zoom then camera.zoom else 1
		if z ~= 1 then
			screenX = GAME_W / 2 + (screenX - GAME_W / 2) * z
			screenY = GAME_H / 2 + (screenY - GAME_H / 2) * z
		end
		local replaced = self._replaced[cmd[1]]
		local id = if replaced then replaced.id else self._pageIds[tile.page]
		local shown = getSet(label, "Image")
		if shown ~= id then
			Warm.add(id) -- a page coming into use stays drawn while it's among the recent ones
		end
		if shown == nil or shown == "" then
			put(label, "Image", id)
		elseif shown ~= id then
			-- each piece keeps one label per picture it has shown and swaps which one is visible:
			-- changing a label's Image made Roblox fetch the picture again, so pieces blinked out
			local slot = self._slotLabels[i]
			if not slot then
				slot = { [shown] = label }
				self._slotLabels[i] = slot
			end
			local alt = slot[id]
			if not alt then
				alt = newPiece(i, container)
				put(alt, "Image", id)
				alt.Parent = container
				slot[id] = alt
			end
			put(label, "Visible", false)
			label = alt
			labels[i] = alt
		end
		put(label, "Visible", true)
		-- a mirrored piece (negative determinant, e.g. a flipped character) is drawn turned
		-- by `angle` and upside down, which together make the mirror image
		local mirrored = scaleB < 0
		local rx, ry = tile.x, tile.y
		local rw, rh = w, h
		if replaced then
			rx, ry = 0, 0
			rw, rh = replaced.w or w, replaced.h or h
		end
		local lc = lastSet[label]
		if not lc then
			lc = {}
			lastSet[label] = lc
		end
		if lc.rx ~= rx or lc.ry ~= ry or lc.rw ~= rw or lc.rh ~= rh or lc.m ~= mirrored then
			lc.rx, lc.ry, lc.rw, lc.rh, lc.m = rx, ry, rw, rh, mirrored
			if mirrored then
				label.ImageRectOffset = Vector2.new(rx, ry + rh)
				label.ImageRectSize = Vector2.new(rw, -rh)
			else
				label.ImageRectOffset = Vector2.new(rx, ry)
				label.ImageRectSize = Vector2.new(rw, rh)
			end
		end
		local pxs, pys = screenX / GAME_W, screenY / GAME_H
		if lc.px ~= pxs or lc.py ~= pys then
			lc.px, lc.py = pxs, pys
			label.Position = UDim2.fromScale(pxs, pys)
		end
		local sws = math.abs(scaleA * w * sx) * z / GAME_W
		local shs = math.abs(scaleB * h * sy) * z / GAME_H
		if lc.sw ~= sws or lc.sh ~= shs then
			lc.sw, lc.sh = sws, shs
			label.Size = UDim2.fromScale(sws, shs)
		end
		put(label, "Rotation", angle)
		put(label, "ImageTransparency", 1 - self.alpha * cmd[8])
		local tint = self.color
		if cmd[12] == 1 and self.layerTint then
			-- a piece a script fills with one colour (the build tool gave it a white picture)
			local fill = self.layerTint :: Color3
			put(label, "ImageColor3", Color3.new(fill.R * tint.R, fill.G * tint.G, fill.B * tint.B))
		else
			put(
				label,
				"ImageColor3",
				Color3.new(math.min(1, cmd[9]) * tint.R, math.min(1, cmd[10]) * tint.G, math.min(1, cmd[11]) * tint.B)
			)
		end
	end
	for i = #cmds + 1, #labels do
		put(labels[i], "Visible", false)
	end
end

function AnimateSprite:destroy()
	if self.gui then
		self.gui:Destroy()
	end
end

return AnimateSprite
