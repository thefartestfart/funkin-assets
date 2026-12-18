-- Character: a singing, dancing character on the stage (BaseCharacter and Bopper in the original,
-- with SparrowCharacter, MultiSparrowCharacter, PackerCharacter, AnimateAtlasCharacter and
-- MultiAnimateAtlasCharacter folded into one).
--
-- The tool writes each character's data to Data/CharacterData/<id> and converts its pictures:
-- spritesheets to Atlases, Adobe Animate texture atlases to Animate. A "multi" character draws
-- from several of them; each one becomes its own part here, and only the part that holds the
-- playing animation is shown, like the original's combined frames.
--
-- Character.new returns nil when the character's main pictures have no asset IDs yet, so the
-- stage can show a stand-in instead.

local Funkin = script.Parent.Parent.Parent
local Assets = require(Funkin.Engine.Assets)
local Sprite = require(Funkin.Engine.Sprite)
local AnimateSprite = require(Funkin.Engine.AnimateSprite)

local STEPS_PER_BEAT = 4
local DIRECTIONS = { "LEFT", "DOWN", "UP", "RIGHT" }

local Character = {}
Character.__index = Character

local function startsWith(s: string, prefix: string): boolean
	return string.sub(s, 1, #prefix) == prefix
end

local function endsWith(s: string, suffix: string): boolean
	return suffix == "" or string.sub(s, -#suffix) == suffix
end

local function folderOf(kind: string): string
	return if kind == "animate" then "Animate" else "Atlases"
end

-- slot: "boy", "dad" or "girl" (decides which way the character faces and how it reacts)
function Character.new(parent: Instance, charId: string, slot: string): any?
	local data = Assets.getData("CharacterData/" .. charId)
	if not data then
		return nil
	end
	local render = data.renderType or "sparrow"
	local mainKind = if render == "animateatlas" or render == "multianimateatlas"
		then "animate"
		elseif render == "packer" then "packer"
		else "sparrow"
	local mainPath = data.assetPath or ""
	if not Assets.isReady(folderOf(mainKind), mainPath) then
		return nil
	end

	local self = setmetatable({}, Character) :: any
	self.charId = charId
	self.slot = slot
	self.data = data
	self.name = data.name or charId
	self.parent = parent
	self.parts = {} :: { [string]: any }
	self.animations = {} :: { [string]: { part: any, offsets: { number } } }
	self.x, self.y = 0, 0
	self.scale = 1
	self.scrollX, self.scrollY = 1, 1
	self.alpha = 1
	self.angle = 0 -- degrees (FlxSprite.angle), turned around the frame's middle
	self.visible = true
	self.zIndex = 0
	self.isPixel = data.isPixel == true
	self.danceEvery = if data.danceEvery ~= nil then data.danceEvery else 1
	self.singTimeSteps = data.singTime or 8
	self.globalOffsets = data.offsets or { 0, 0 }
	self.animOffsets = { 0, 0 }
	self.holdTimer = 0
	self.hasDanced = false
	self.shouldAlternate = nil
	self.canPlayOtherAnims = true
	self.isDead = false
	self.curPart = nil
	self.curName = nil

	-- the parts: the main pictures, then any other file an animation draws from
	local function getPart(kind: string, path: string): any?
		local key = kind .. ":" .. path
		if self.parts[key] ~= nil then
			return self.parts[key] or nil
		end
		if not Assets.isReady(folderOf(kind), path) then
			self.parts[key] = false
			return nil
		end
		local part
		if kind == "animate" then
			part = AnimateSprite.new(parent, path, self.name)
		else
			part = Sprite.atlas(parent, path, self.name)
		end
		part.pixelated = self.isPixel
		part.gui.Visible = false
		self.parts[key] = part
		return part
	end

	local main = getPart(mainKind, mainPath)
	for _, a in data.animations or {} do
		local kind, path = mainKind, mainPath
		if a.assetPath then
			path = a.assetPath
			kind = if a.renderType == "sparrow" then "sparrow" else "animate"
		end
		local part = if kind == mainKind and path == mainPath then main else getPart(kind, path)
		if part and a.prefix then
			local fps = a.frameRate or 24
			local looped = a.looped == true
			local indices = a.frameIndices
			if indices and #indices == 0 then
				indices = nil
			end
			local before = part.animations[a.name]
			if kind == "animate" then
				if indices then
					part:addByFrameLabelIndices(a.name, a.prefix, indices, fps, looped, a.animType == "symbol")
				else
					part:addByFrameLabel(a.name, a.prefix, fps, looped, a.animType == "symbol")
				end
			elseif indices then
				part:addByIndices(a.name, a.prefix, indices, "", fps, looped)
			else
				part:addByPrefix(a.name, a.prefix, fps, looped)
			end
			local anim = part.animations[a.name]
			if anim and anim ~= before and #anim.frames > 0 then
				self.animations[a.name] = { part = part, offsets = a.offsets or { 0, 0 } }
			end
		end
	end

	-- Stage.addCharacter: boy faces the other way from the data, the others as the data says
	local dataFlip = data.flipX == true
	self.flipX = if slot == "boy" then not dataFlip else dataFlip

	self.baseScale = data.scale or 1
	self:dance(true)
	self:setScale(self.baseScale)
	return self
end

------------------------------------------------------------------------ animations

function Character:hasAnimation(name: string): boolean
	return self.animations[name] ~= nil
end

function Character:getCurrentAnimation(): string
	return self.curName or ""
end

function Character:isAnimationFinished(): boolean
	local part = self.curPart
	return part == nil or part.finished == true
end

-- Bopper.correctAnimationName: strips "-suffix" parts until the animation exists
function Character:correctAnimationName(name: string): string?
	if self:hasAnimation(name) then
		return name
	end
	local cut = string.match(name, "^(.*)%-[^%-]*$")
	if cut then
		return self:correctAnimationName(cut)
	end
	return nil
end

function Character:playAnimation(name: string, restart: boolean?, ignoreOther: boolean?)
	if not self.canPlayOtherAnims then
		if not (self.curName == name and restart) then
			return
		end
	end
	local correct = self:correctAnimationName(name)
	if not correct then
		return
	end
	local entry = self.animations[correct]
	local part = entry.part
	if self.curPart and self.curPart ~= part then
		self.curPart.gui.Visible = false
	end
	self.curPart = part
	self.curName = correct
	part:play(correct, restart == true)
	if ignoreOther then
		self.canPlayOtherAnims = false
	end
	self.animOffsets = entry.offsets
end

-- Bopper.dance with BaseCharacter's checks
function Character:dance(force: boolean?)
	if self.isDead then
		return
	end
	if not force then
		if self:isSinging() then
			return
		end
		local cur = self:getCurrentAnimation()
		if not startsWith(cur, "dance") and not startsWith(cur, "idle") and not self:isAnimationFinished() then
			return
		end
	end
	if self.shouldAlternate == nil then
		self.shouldAlternate = self:hasAnimation("danceLeft")
	end
	if self.shouldAlternate then
		self:playAnimation(if self.hasDanced then "danceRight" else "danceLeft", force)
		self.hasDanced = not self.hasDanced
	else
		self:playAnimation("idle", force)
	end
end

function Character:isSinging(): boolean
	local cur = self:getCurrentAnimation()
	return startsWith(cur, "sing") and not endsWith(cur, "-end")
end

-- direction 0-3 (left, down, up, right)
function Character:playSingAnimation(direction: number, miss: boolean?, suffix: string?)
	local name = "sing" .. DIRECTIONS[direction + 1] .. (if miss then "miss" else "")
	if suffix and suffix ~= "" then
		name ..= "-" .. suffix
	end
	self:playAnimation(name, true)
	self.holdTimer = 0
end

-- what the stage stand-ins used to be called with
function Character:sing(direction: number, miss: boolean?)
	self:playSingAnimation(direction, miss)
end

-- Bopper.onStepHit: dance every `danceEvery` beats (characters never force it)
function Character:stepHit(step: number)
	if self.danceEvery > 0 and step % (self.danceEvery * STEPS_PER_BEAT) == 0 then
		self:dance(false)
	end
end

------------------------------------------------------------------------ size and place

function Character:updateHitbox()
	local part = self.curPart
	if not part then
		return
	end
	part.scaleX, part.scaleY = self.scale, self.scale
	part:updateHitbox()
	self.width, self.height = part.width, part.height
end

-- the point at the character's feet, relative to its corner
function Character:characterOrigin(): (number, number)
	return self.width / 2, self.height
end

-- BaseCharacter.setScale: keeps the feet where they are
function Character:setScale(scale: number)
	local ox, oy = 0, 0
	if self.width then
		ox, oy = self:characterOrigin()
	end
	local feetX, feetY = self.x + ox, self.y + oy
	self.scale = scale
	for _, part in self.parts do
		if part then
			part.scaleX, part.scaleY = scale, scale
			part:updateHitbox()
		end
	end
	self:updateHitbox()
	local nx, ny = self:characterOrigin()
	self.x = feetX - nx + self.globalOffsets[1]
	self.y = feetY - ny + self.globalOffsets[2]
end

-- Stage.addCharacter: feet on the stage's position, scaled, and the camera point worked out
function Character:placeOnStage(stageData: any)
	self.x, self.y = 0, 0
	self:dance(true)
	self:updateHitbox()
	local pos = stageData.position or { 0, 0 }
	local ox, oy = self:characterOrigin()
	self.x = pos[1] - ox
	self.y = pos[2] - oy
	self:setScale(self.baseScale * (stageData.scale or 1))
	self.originalX, self.originalY = self.x, self.y
	local camOff = self.data.cameraOffsets or { 0, 0 }
	local stageCam = stageData.cameraOffsets or { 0, 0 }
	self.cameraFocusX = self.x + self.width / 2 + camOff[1] + stageCam[1]
	self.cameraFocusY = self.y + self.height / 2 + camOff[2] + stageCam[2]
	self.stageCameraOffsets = stageCam
	self.zIndex = stageData.zIndex or 0
	local scroll = stageData.scroll or { 1, 1 }
	self.scrollX, self.scrollY = scroll[1], scroll[2]
	self.alpha = if stageData.alpha ~= nil then stageData.alpha else 1
end

-- BaseCharacter.resetCharacter: back to where the stage put it, dancing
function Character:resetCharacter()
	self.holdTimer = 0
	self.canPlayOtherAnims = true
	if self.originalX then
		self.x, self.y = self.originalX, self.originalY
	end
	if not self.isDead then
		self:dance(true)
	end
end

function Character:focusPoint(): (number, number)
	return self.cameraFocusX or self.x, self.cameraFocusY or self.y
end

------------------------------------------------------------------------ every frame

-- Character scripts (scripts/characters/*.hxc) that swap the sing animation for some note kinds.
-- tankman.hxc and tankman-bloody.hxc: "ugh" and "hehPrettyGood" notes play those animations instead.
local NOTE_KIND_ANIMS: { [string]: { [string]: string } } = {
	tankman = { ugh = "ugh", hehPrettyGood = "hehPrettyGood" },
	["tankman-bloody"] = { ugh = "ugh", hehPrettyGood = "hehPrettyGood" },
}

-- What the character does when one of its notes is hit (BaseCharacter.onNoteHit with the script's override)
function Character:noteHit(direction: number, kind: string?, isHold: boolean?)
	local special = kind and NOTE_KIND_ANIMS[self.charId] and NOTE_KIND_ANIMS[self.charId][kind]
	if special and self:hasAnimation(special) then
		self.holdTimer = 0
		self:playAnimation(special, true, true)
		return
	end
	self:playSingAnimation(direction, isHold == true)
end

-- holdingNote / pressedNote: the player's note keys (only used for the player's character)
function Character:update(dt: number, stepLengthMs: number, holdingNote: boolean?, pressedNote: boolean?)
	if pressedNote and self.slot == "boy" then
		self.holdTimer = 0
	end
	local part = self.curPart
	if part then
		part:update(dt)
	end
	local cur = self:getCurrentAnimation()
	if self:isAnimationFinished() then
		if not self.canPlayOtherAnims then
			self.canPlayOtherAnims = true
		end
		-- "<name>-end" (not for idle and dance) and combo/drop animations go back to dancing
		if
			(endsWith(cur, "-end") and not startsWith(cur, "idle") and not startsWith(cur, "dance"))
			or startsWith(cur, "combo")
			or startsWith(cur, "drop")
		then
			self:dance(true)
			cur = self:getCurrentAnimation()
		end
	end
	if self.isDead then
		return
	end
	-- "<name>-hold" plays after "<name>" finishes
	if self:isAnimationFinished() and not endsWith(cur, "-hold") and self:hasAnimation(cur .. "-hold") then
		self:playAnimation(cur .. "-hold")
	end
	if self:isSinging() then
		self.holdTimer += dt
		local singTimeSec = self.singTimeSteps * (stepLengthMs / 1000)
		if endsWith(self:getCurrentAnimation(), "miss") then
			singTimeSec *= 2
		end
		local shouldStop = if self.slot == "boy" then not holdingNote else true
		if self.holdTimer > singTimeSec and shouldStop then
			self.holdTimer = 0
			local name = self:getCurrentAnimation()
			if endsWith(name, "-hold") then
				name = string.sub(name, 1, #name - 5)
			end
			if self:hasAnimation(name .. "-end") then
				self:playAnimation(name .. "-end")
			else
				self:dance(true)
			end
		end
	else
		self.holdTimer = 0
	end
end

function Character:render(camera: any)
	local part = self.curPart
	for _, p in self.parts do
		if p and p ~= part then
			p.gui.Visible = false
		end
	end
	if not part then
		return
	end
	-- Bopper.getScreenPosition: the animation's offset (minus the character's own), times the scale
	local dx = (self.animOffsets[1] - self.globalOffsets[1]) * self.scale
	local dy = (self.animOffsets[2] - self.globalOffsets[2]) * self.scale
	part.x = self.x - dx
	part.y = self.y - dy
	part.animOffsetX, part.animOffsetY = 0, 0
	part.scrollX, part.scrollY = self.scrollX, self.scrollY
	part.flipX = self.flipX
	part.alpha = self.alpha
	part.angle = self.angle or 0
	part.visible = self.visible
	part.zIndex = self.zIndex
	part:render(camera)
	part.gui.Visible = self.visible and self.alpha > 0
end

function Character:destroy()
	for _, p in self.parts do
		if p then
			p:destroy()
		end
	end
	self.parts = {}
end

return Character
