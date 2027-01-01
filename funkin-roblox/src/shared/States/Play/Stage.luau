--!strict
-- Stage: builds a stage from Data/Stages/<id> (Funkin's data/stages/<id>.json) and puts the
-- three characters on it. A character whose pictures have no asset IDs yet is shown as a
-- labelled box instead, so a song can still be played before everything is uploaded.
--
-- Props are named <library>/<asset> by the build tool, like the game's "week1:stageback".

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local AnimateSprite = require(Engine.AnimateSprite)
local Assets = require(Engine.Assets)
local Sprite = require(Engine.Sprite)
local Character = require(script.Parent.Character)

local Stage = {}
Stage.__index = Stage

-- stand-in box sizes, close to each character's real size in game pixels
local STANDIN_SIZE = {
	boy = Vector2.new(330, 420),
	dad = Vector2.new(360, 640),
	girl = Vector2.new(560, 620),
}
local STANDIN_COLOR = {
	boy = Color3.fromRGB(49, 176, 209),
	dad = Color3.fromRGB(175, 102, 206),
	girl = Color3.fromRGB(165, 0, 77),
}
local DIRECTIONS = { "LEFT", "DOWN", "UP", "RIGHT" }

local function parseColor(hex: string): Color3
	local h = string.gsub(hex, "^#", "")
	if #h == 8 then
		h = string.sub(h, 3)
	end
	local n = tonumber(h, 16) or 0
	return Color3.fromRGB(bit32.rshift(n, 16) % 256, bit32.rshift(n, 8) % 256, n % 256)
end

local function makeProp(parent: Instance, lib: string, prop: any)
	local asset: string = prop.assetPath or ""
	local plib = lib
	local colon = string.find(asset, ":", 1, true)
	if colon then
		plib = string.sub(asset, 1, colon - 1)
		asset = string.sub(asset, colon + 1)
	end
	local scale = prop.scale or { 1, 1 }
	if type(scale) == "number" then
		scale = { scale, scale }
	end
	local s: any
	if string.sub(asset, 1, 1) == "#" then
		-- a plain coloured box; its "scale" is its size
		s = Sprite.solid(parent, parseColor(asset), 1, 1, prop.name)
		s.scaleX, s.scaleY = scale[1], scale[2]
	else
		local path = plib .. "/" .. asset
		local anims = prop.animations or {}
		if prop.animType == "animateatlas" then
			-- an Adobe Animate texture atlas (FlxAnimationUtil.addTextureAtlasAnimations)
			s = AnimateSprite.new(parent, path, prop.name)
			s.animOffsets = {}
			for _, a in anims do
				local fps = a.frameRate or 24
				local looped = a.looped == true
				local symbol = a.animType == "symbol"
				if a.frameIndices and #a.frameIndices > 0 then
					s:addByFrameLabelIndices(a.name, a.prefix or "", a.frameIndices, fps, looped, symbol)
				else
					s:addByFrameLabel(a.name, a.prefix or "", fps, looped, symbol)
				end
				local o = a.offsets or { 0, 0 }
				s.animOffsets[a.name] = { o[1] or 0, o[2] or 0 }
			end
		elseif prop.animType == "packer" then
			-- a packer sheet: animations are lists of frame numbers
			s = Sprite.atlas(parent, path, prop.name)
			s.animOffsets = {}
			for _, a in anims do
				s:addByFrameNumbers(a.name, a.frameIndices or {}, a.frameRate or 24, a.looped == true)
				local o = a.offsets or { 0, 0 }
				s.animOffsets[a.name] = { o[1] or 0, o[2] or 0 }
			end
		elseif #anims > 0 and Assets.hasData("Atlases", path) then
			s = Sprite.atlas(parent, path, prop.name)
			s.animOffsets = {}
			for _, a in anims do
				local fps = a.frameRate or 24
				local looped = if a.looped == nil then false else a.looped
				if a.frameIndices and #a.frameIndices > 0 then
					s:addByIndices(a.name, a.prefix or "", a.frameIndices, "", fps, looped)
				else
					s:addByPrefix(a.name, a.prefix or "", fps, looped)
				end
				local o = a.offsets or { 0, 0 }
				s.animOffsets[a.name] = { o[1] or 0, o[2] or 0 }
			end
		elseif (prop.blend == "overlay" or prop.blend == "multiply" or prop.blend == "addGlow") and #anims == 0 then
			-- Roblox can't blend these; tools/build_assets.py made a black/white shade at a fifth of the size that
			-- darkens (and lightens) the way the blend does (an ADD a stage script sets lightens only: a white glow)
			local shade = path .. (if prop.blend == "addGlow" then "Glow" else "Shade")
			if Assets.getImage(shade) then
				s = Sprite.image(parent, shade, Color3.fromRGB(40, 40, 50), Vector2.new(1280, 720), prop.name)
				scale = { scale[1] * 5, scale[2] * 5 }
			else
				-- not uploaded yet: draw nothing rather than a grey stand-in over the whole stage
				s = Sprite.solid(parent, Color3.new(0, 0, 0), 1, 1, prop.name)
				scale = { 0, 0 }
			end
		elseif #anims == 0 and not Assets.hasData("Images", path) and Assets.hasData("Atlases", path) then
			-- a spritesheet listed with no animations (the Manifest stage's rocket, which a script
			-- draws animated instead): nothing to show as a still picture
			s = Sprite.solid(parent, Color3.new(0, 0, 0), 1, 1, prop.name)
			scale = { 0, 0 }
		elseif
			not Assets.hasData("Images", path)
			and not Assets.hasData("Atlases", path)
			and not string.find(asset, "/", 1, true)
		then
			-- a picture the mod itself doesn't have (Powerjack's first "skyp3" and "fog" name files called
			-- image6 and image7 that were never shipped): it draws nothing there either
			s = Sprite.solid(parent, Color3.new(0, 0, 0), 1, 1, prop.name)
			scale = { 0, 0 }
		else
			s = Sprite.image(parent, path, Color3.fromRGB(40, 40, 50), Vector2.new(1280, 720), prop.name)
		end
		s.scaleX, s.scaleY = scale[1], scale[2]
	end
	s:updateHitbox()
	local pos = prop.position or { 0, 0 }
	s.x, s.y = pos[1], pos[2]
	-- atlasSettings.applyStageMatrix: the atlas is drawn where its stage instance sits in the FLA, so its
	-- placement on the Animate stage moves it (the Harder mall's crowd is 308 px lower than its position)
	local settings = prop.atlasSettings
	local stageMx = s.data and s.data.stage
	if prop.animType == "animateatlas" and settings and settings.applyStageMatrix and stageMx then
		s.x += (stageMx.x or 0) * (s.scaleX or 1)
		s.y += (stageMx.y or 0) * (s.scaleY or 1)
	end
	local scroll = prop.scroll or { 1, 1 }
	s.scrollX, s.scrollY = scroll[1], scroll[2]
	s.alpha = prop.alpha or 1
	-- (a stage script's sprite.color, as "RRGGBB")
	if type(prop.color) == "string" then
		local ok, c = pcall(Color3.fromHex, prop.color)
		if ok then
			s.color = c
		end
	end
	s.zIndex = prop.zIndex or 0
	s.pixelated = prop.isPixel == true
	s.flipX = prop.flipX == true
	s.flipY = prop.flipY == true
	s.danceEvery = prop.danceEvery or 0
	s.propName = prop.name
	s.propPath = if string.sub(asset, 1, 1) == "#" then nil else plib .. "/" .. asset
	return s
end

local function playPropAnim(s: any, name: string, force: boolean?)
	if not s:hasAnimation(name) then
		return false
	end
	s:play(name, force)
	local o = s.animOffsets and s.animOffsets[name]
	if o then
		s.animOffsetX, s.animOffsetY = o[1], o[2]
	end
	return true
end

------------------------------------------------------------------------
-- Character stand-ins (a coloured box that bops and shows the note it sings)
------------------------------------------------------------------------

local StandIn = {}
StandIn.__index = StandIn

local function newStandIn(parent: Instance, slot: string, charId: string, data: any)
	local self = setmetatable({}, StandIn) :: any
	local size = STANDIN_SIZE[slot] or Vector2.new(300, 400)
	local chars = Assets.getData("Characters") or {}
	local info = chars[charId]
	self.slot = slot
	self.charId = charId
	self.name = if info and info.name then info.name else charId
	self.w, self.h = size.X, size.Y
	local pos = data.position or { 0, 0 }
	-- Funkin puts a character's feet (bottom middle) on its stage position
	self.x = pos[1] - self.w / 2
	self.y = pos[2] - self.h
	self.zIndex = data.zIndex or 0
	self.stageCamOffset = data.cameraOffsets or { 0, 0 }
	self.scale = 1
	self.singTimer = 0
	self.singText = ""
	self.missed = false
	self.danced = false

	local box = Instance.new("Frame")
	box.Name = "Character_" .. slot
	box.BackgroundColor3 = STANDIN_COLOR[slot] or Color3.new(0.5, 0.5, 0.5)
	box.BackgroundTransparency = 0.35
	box.BorderSizePixel = 0
	box.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.08, 0)
	corner.Parent = box
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = self.name
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Parent = label
	label.Parent = box
	-- in the published game a character whose pictures have no ID yet (not uploaded, or refused) shows
	-- nothing rather than a coloured box with its name; Studio keeps the box, to spot it
	if not game:GetService("RunService"):IsStudio() then
		box.BackgroundTransparency = 1
		label.Visible = false
	end
	self.box, self.label = box, label
	return self
end

-- where the camera looks when it focuses on this character
function StandIn:focusPoint(): (number, number)
	return self.x + self.w / 2 + self.stageCamOffset[1], self.y + self.h / 2 + self.stageCamOffset[2]
end

-- dance on the beat (girl every beat, others every other beat), unless singing
function StandIn:dance(beat: number)
	if self.singTimer > 0 then
		return
	end
	local every = if self.slot == "girl" then 1 else 2
	if beat % every == 0 then
		self.scale = 1.04
		self.danced = not self.danced
	end
end

function StandIn:playSingAnimation(direction: number, miss: boolean?)
	self:sing(direction, miss)
end

-- the real characters' extra animations (girl's combo and drop) have nothing to show here
function StandIn:playAnimation(_name: string, _restart: boolean?) end

function StandIn:hasAnimation(_name: string): boolean
	return false
end

function StandIn:sing(direction: number, miss: boolean?)
	self.singText = DIRECTIONS[direction + 1] .. (if miss then " MISS" else "")
	self.missed = miss == true
	self.singTimer = 0.4
	self.scale = 1.06
end

function StandIn:update(dt: number)
	self.scale += (1 - self.scale) * (1 - 0.8 ^ (dt * 60))
	if self.singTimer > 0 then
		self.singTimer -= dt
		self.label.Text = self.name .. "\n" .. self.singText
		self.label.TextColor3 = if self.missed then Color3.fromRGB(120, 120, 255) else Color3.new(1, 1, 1)
	else
		self.label.Text = self.name
		self.label.TextColor3 = Color3.new(1, 1, 1)
	end
end

function StandIn:render(camera: any)
	local camX = if camera then camera.scrollX else 0
	local camY = if camera then camera.scrollY else 0
	local w, h = self.w * self.scale, self.h * (2 - self.scale)
	local left = self.x + (self.w - w) / 2 - camX
	local top = self.y + (self.h - h) - camY
	Sprite.place(self.box, camera, left, top, w, h)
	self.box.ZIndex = self.zIndex
end

function StandIn:destroy()
	self.box:Destroy()
end

------------------------------------------------------------------------

local function loadStageData(stageId: string): any
	return Assets.getData("Stages/" .. stageId)
end

-- the stage's props, in the order its JSON lists them
local function buildProps(parent: Instance, data: any): { any }
	local props = {}
	local lib = data.directory or "shared"
	for _, prop in data.props or {} do
		local ok, s = pcall(makeProp, parent, lib, prop)
		if ok then
			table.insert(props, s)
			if s.kind == "atlas" or s.kind == "animate" then
				-- Bopper.playAnimation(startingAnimation), else its idle
				local start = prop.startingAnimation
				if not (start and playPropAnim(s, start, true)) and not playPropAnim(s, "idle", true) then
					playPropAnim(s, "danceLeft", true)
				end
			end
		else
			warn("[Funkin] Stage prop " .. tostring(prop.name) .. " failed: " .. tostring(s))
		end
	end
	return props
end

local function hideProps(props: { any })
	for _, s in props do
		if s.gui then
			s.gui.Visible = false
		end
	end
end

local function hideCharacter(c: any)
	if c.box then
		c.box.Visible = false
	end
	for _, part in c.parts or {} do
		if part and part.gui then
			part.gui.Visible = false
		end
	end
end

local function newCharacter(parent: Instance, id: string, slot: string, slotData: any): any
	local ok, c = pcall(Character.new, parent, id, slot)
	if ok and c then
		c:placeOnStage(slotData)
		return c
	end
	if not ok then
		warn("[Funkin] Character " .. id .. " failed: " .. tostring(c))
	end
	return newStandIn(parent, slot, id, slotData)
end

-- characters: { boy = id, dad = id, girl = id } from the song's metadata
-- smoke.hxc: the hall of mirrors (with Scrimbo in them) only comes on at step 1885 of Smoke and Mirrors
local LATER_PROPS: { [string]: { [string]: boolean } } = {
	smoke = { floor = true, MIRRORS_BG = true, BGFront = true },
}

function Stage.new(parent: Instance, stageId: string, characters: { [string]: string })
	local self = setmetatable({}, Stage) :: any
	local data = loadStageData(stageId) or loadStageData("mainStage")
	if not data then
		data = { props = {}, characters = {}, cameraZoom = 1, directory = "shared" }
	end
	self.parent = parent
	self.id = stageId
	self.startId = stageId
	self.data = data
	self.cameraZoom = data.cameraZoom or 1
	self.props = buildProps(parent, data)
	-- props a stage's script only shows later in its own song; until then (and in every other
	-- song and in multiplayer, where that script doesn't run) the stage shows its first scenery
	local later = LATER_PROPS[stageId]
	if later then
		for _, p in self.props do
			if later[p.propName] then
				p.alpha = 0
			end
		end
	end
	-- stages and characters a song swaps to mid-song (ChangeStage / ChangeCharacter events), made up front
	self.propSets = { [stageId] = self.props }
	self.dataSets = { [stageId] = data }
	self.charCache = { boy = {}, dad = {}, girl = {} }
	self.startCharacters = table.clone(characters)

	self.characters = {}
	local slots = data.characters or {}
	for _, slot in { "girl", "dad", "boy" } do
		local id = characters[slot]
		if id and id ~= "" and id ~= "none" and slots[slot] then
			local c = newCharacter(parent, id, slot, slots[slot])
			self.characters[slot] = c
			self.charCache[slot][id] = c
		end
	end
	return self
end

-- SC_StageChanger.onSongLoaded: build a stage that a ChangeStage event will switch to
function Stage:preloadStage(stageId: string)
	if self.propSets[stageId] then
		return
	end
	local data = loadStageData(stageId)
	if not data then
		warn("[Funkin] ChangeStage: no stage " .. stageId)
		return
	end
	local props = buildProps(self.parent, data)
	hideProps(props)
	self.propSets[stageId] = props
	self.dataSets[stageId] = data
end

-- ChangeCharacter / ChangeCharacterCL: make the character up front, hidden
function Stage:preloadCharacter(slot: string, id: string)
	if not self.charCache[slot] or self.charCache[slot][id] or id == "" or id == "none" then
		return
	end
	local slotData = (self.data.characters or {})[slot] or { position = { 0, 0 } }
	local c = newCharacter(self.parent, id, slot, slotData)
	hideCharacter(c)
	self.charCache[slot][id] = c
end

-- SC_StageChanger.swapStage: the new stage's props, and every character moved to its place there
function Stage:swapStage(stageId: string): boolean
	if stageId == self.id then
		return false
	end
	self:preloadStage(stageId)
	local props = self.propSets[stageId]
	if not props then
		return false
	end
	hideProps(self.props)
	self.props = props
	self.id = stageId
	self.data = self.dataSets[stageId]
	self.cameraZoom = self.data.cameraZoom or 1
	local slots = self.data.characters or {}
	for slot, c in self.characters do
		if slots[slot] and c.placeOnStage then
			c:placeOnStage(slots[slot])
		end
	end
	return true
end

-- ChangeCharacter: the new character takes the old one's place on the stage
function Stage:changeCharacter(slot: string, id: string): any
	local old = self.characters[slot]
	if old and old.charId == id then
		return old
	end
	self:preloadCharacter(slot, id)
	local c = self.charCache[slot] and self.charCache[slot][id]
	if not c then
		return nil
	end
	if old then
		hideCharacter(old)
	end
	local slotData = (self.data.characters or {})[slot]
	if slotData and c.placeOnStage then
		c:placeOnStage(slotData)
	end
	if c.resetCharacter then
		c:resetCharacter()
	end
	self.characters[slot] = c
	return c
end

-- the song starts over: the stage and characters it started with
function Stage:resetToStart(): boolean
	local changed = self:swapStage(self.startId)
	for slot, id in self.startCharacters do
		local cur = self.characters[slot]
		if cur and cur.charId ~= id and self.charCache[slot] and self.charCache[slot][id] then
			self:changeCharacter(slot, id)
			changed = true
		end
	end
	return changed
end

function Stage:getCharacter(slot: string): any
	return self.characters[slot]
end

function Stage:beatHit(beat: number)
	for _, s in self.props do
		-- holdAnim: a script's animation that a bop doesn't cut (playAnimation's ignoreOther)
		if s.holdAnim and not s.finished then
			continue
		end
		if (s.kind == "atlas" or s.kind == "animate") and s.danceEvery > 0 and beat % s.danceEvery == 0 then
			-- idleSuffix: a script's "-scared" and the like (school.hxc)
			local suffix = s.idleSuffix or ""
			if s:hasAnimation("danceLeft") then
				s.danceDir = not s.danceDir
				local name = if s.danceDir then "danceRight" else "danceLeft"
				if not playPropAnim(s, name .. suffix, true) then
					playPropAnim(s, name, true)
				end
			elseif not playPropAnim(s, "idle" .. suffix, true) then
				playPropAnim(s, "idle", true)
			end
		end
	end
	for _, c in self.characters do
		if not c.stepHit then
			c:dance(beat)
		end
	end
end

-- real characters dance on steps (Bopper.onStepHit)
function Stage:stepHit(step: number)
	for _, c in self.characters do
		if c.stepHit then
			c:stepHit(step)
		end
	end
end

-- holdingNote / pressedNote: whether the player holds or just pressed a note key
function Stage:update(dt: number, stepLengthMs: number?, holdingNote: boolean?, pressedNote: boolean?)
	for _, s in self.props do
		if s.kind == "atlas" or s.kind == "animate" then
			s:update(dt)
		end
	end
	for _, c in self.characters do
		c:update(dt, stepLengthMs or 125, holdingNote, pressedNote)
	end
end

-- game over: only the player's character is drawn
function Stage:setDeathMode(on: boolean)
	self.deathMode = on
	for _, s in self.props do
		if s.gui then
			s.gui.Visible = not on
		end
	end
	for slot, c in self.characters do
		if slot ~= "boy" then
			c.visible = not on
			if c.box then
				c.box.Visible = not on
			end
			for _, part in c.parts or {} do
				if part and on then
					part.gui.Visible = false
				end
			end
		end
	end
end

function Stage:render(camera: any)
	if not self.deathMode then
		for _, s in self.props do
			s:render(camera)
		end
	end
	for slot, c in self.characters do
		if not self.deathMode or slot == "boy" then
			c:render(camera)
		end
	end
end

function Stage:destroy()
	for _, props in self.propSets do
		for _, s in props do
			s:destroy()
		end
	end
	for _, cache in self.charCache do
		for _, c in cache do
			c:destroy()
		end
	end
	for _, c in self.characters do
		c:destroy()
	end
	table.clear(self.props)
	table.clear(self.characters)
end

return Stage
