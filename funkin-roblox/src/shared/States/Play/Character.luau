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
local WHITE = Color3.new(1, 1, 1) -- a character's colour tint (FlxSprite.color), none by default
local Sprite = require(Funkin.Engine.Sprite)
local AnimateSprite = require(Funkin.Engine.AnimateSprite)

local STEPS_PER_BEAT = 4
local DIRECTIONS = { "LEFT", "DOWN", "UP", "RIGHT" }

local Character = {}
Character.__index = Character

local DEATH_LABELS = { ["Death Intro"] = true, ["Death Loop"] = true, ["Death Confirm"] = true }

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
	-- a sheet with a page Roblox didn't take still stands, with that page's parts blank
	if not Assets.isUsable(folderOf(mainKind), mainPath) then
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
	-- holdStyle: how a character from another engine sings through a long note. "psych": Psych Engine
	-- plays the sing animation again on every step of the hold (each sustain piece is a hit);
	-- "codename": green exe's song script ("very funny script that fixes anims") freezes the animation
	-- on the frame it reached for as long as the note is held. Without one: V-Slice (the pose holds)
	self.holdStyle = data.holdStyle
	self.globalOffsets = data.offsets or { 0, 0 }
	self.animOffsets = { 0, 0 }
	self.holdTimer = 0
	self.hasDanced = false
	self.shouldAlternate = nil
	self.canPlayOtherAnims = true
	-- BaseCharacter: animations starting with these still play while a special holds the character
	self.ignoreExclusionPref = { "sing" }
	self.isDead = false
	self.curPart = nil
	self.curName = nil

	-- the parts: the main pictures, then any other file an animation draws from
	local function getPart(kind: string, path: string): any?
		local key = kind .. ":" .. path
		if self.parts[key] ~= nil then
			return self.parts[key] or nil
		end
		if not Assets.isUsable(folderOf(kind), path) then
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
	-- does a spritesheet (sparrow) part have frames starting with this prefix?
	local function sheetHas(part: any, prefix: string): boolean
		if not part or not part.data or not part.data.frames then
			return false
		end
		for _, f in part.data.frames do
			if string.sub(f.name, 1, #prefix) == prefix then
				return true
			end
		end
		return false
	end
	local lastSheet: { kind: string, path: string }? = nil
	for _, a in data.animations or {} do
		local kind, path = mainKind, mainPath
		if a.assetPath then
			path = a.assetPath
			kind = if a.renderType == "sparrow" then "sparrow" else "animate"
			if kind == "sparrow" then
				lastSheet = { kind = kind, path = path }
			end
		elseif
			a.prefix
			and DEATH_LABELS[a.prefix]
			and mainKind == "animate"
			and mainPath == "characters/boy"
			and main
			and main.data
			and not main:_findLabel(a.prefix, false)
		then
			-- Boy's death lives in its own atlas (characters/boy-death); a costume made for an older
			-- base game (Boy in Wife Forever) still looks for it in the main one, where it no longer is
			kind, path = "animate", "characters/boy-death"
		elseif
			a.prefix
			and lastSheet
			and main
			and mainKind == "animate"
			and main.data
			and not main:_findLabel(a.prefix, a.animType == "symbol")
			and sheetHas(getPart(lastSheet.kind, lastSheet.path), a.prefix)
		then
			-- MultiSparrow puts every sheet's frames together, so an animation that names no file
			-- finds its frames in whichever file has them (Kapi's Boy: his death and meow are on
			-- the death sheet, listed without it)
			kind, path = lastSheet.kind, lastSheet.path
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
	if not self.curPart then
		-- no idle or dance animation (Sonic.exe Rerun's laughing Scrimbo): like a sprite that was never
		-- told to play, it sits on the first frame of its first animation (Scrimbo's is nearly empty:
		-- he isn't there until a PlayAnimation event starts his entrance)
		local first = (data.animations or {})[1]
		if first and self.animations[first.name] then
			self:playAnimation(first.name, true)
			if self.curPart then
				self.curPart.paused = true
			end
		end
	end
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

function Character:playAnimation(name: string, restart: boolean?, ignoreOther: boolean?, reversed: boolean?)
	if not self.canPlayOtherAnims then
		if not (self.curName == name and restart) then
			-- Bopper.playAnimation: names starting with an ignoreExclusionPref entry get through
			local through = false
			for _, pref in self.ignoreExclusionPref or {} do
				if string.sub(name, 1, #pref) == pref then
					through = true
					break
				end
			end
			if not through then
				return
			end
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
	part:play(correct, restart == true, reversed == true)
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
	local suffix = self.idleSuffix or ""
	if self.shouldAlternate then
		self:playAnimation((if self.hasDanced then "danceRight" else "danceLeft") .. suffix, force)
		self.hasDanced = not self.hasDanced
	else
		self:playAnimation("idle" .. suffix, force)
	end
end

function Character:isSinging(): boolean
	local cur = self:getCurrentAnimation()
	return startsWith(cur, "sing") and not endsWith(cur, "-end")
end

-- direction 0-3 (left, down, up, right)
function Character:playSingAnimation(direction: number, miss: boolean?, suffix: string?)
	-- pico-blazin.hxc / darnell-blazin.hxc: notes are moves in the fight, never singing
	if self.scriptedHits then
		return
	end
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
	return (self.width or 0) / 2, self.height or 0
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
	self.cameraFocusX = self.x + (self.width or 0) / 2 + camOff[1] + stageCam[1]
	self.cameraFocusY = self.y + (self.height or 0) / 2 + camOff[2] + stageCam[2]
	self.stageCameraOffsets = stageCam
	self:focusSet()
	self.zIndex = stageData.zIndex or 0
	local scroll = stageData.scroll or { 1, 1 }
	self.scrollX, self.scrollY = scroll[1], scroll[2]
	self.alpha = if stageData.alpha ~= nil then stageData.alpha else 1
end

-- BaseCharacter.resetCharacter: back to where the stage put it, dancing
function Character:resetCharacter()
	self.idleSuffix = ""
	self.singSuffix = nil
	self.altSingSuffix = nil
	self.holdTimer = 0
	self.canPlayOtherAnims = true
	if self.originalX then
		self.x, self.y = self.originalX, self.originalY
	end
	if not self.isDead then
		self:dance(true)
	end
end

-- The box the current frame's picture covers on the stage (camera at 0,0), as left, top,
-- right, bottom: the trimmed picture of a sprite sheet frame, or every piece of an Animate
-- frame. Used to stand a character in another one's place by what is drawn, not by the
-- frame box, which can be mostly empty.
function Character:visualBox(): (number?, number?, number?, number?)
	local part = self.curPart
	if not part then
		return nil
	end
	local dx = (self.animOffsets[1] - self.globalOffsets[1]) * self.scale
	local dy = (self.animOffsets[2] - self.globalOffsets[2]) * self.scale
	local x, y = self.x - dx, self.y - dy
	local sx, sy = part.scaleX, part.scaleY
	local ox, oy = part.originX or 0, part.originY or 0
	local px, py = x - (part.offsetX or 0), y - (part.offsetY or 0)
	local data = part.data
	if data and data.timeline and data.frames then
		-- Animate atlas: the bounds of the pieces, turned ones included
		local frameIndex = data.timeline[(part.timelineFrame or 0) + 1] or 1
		local cmds = data.frames[frameIndex]
		if not cmds or #cmds == 0 then
			return nil
		end
		local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
		for _, cmd in cmds do
			local tile = data.tiles[cmd[1]]
			if tile then
				local a, bb, c, d, tx, ty = cmd[2], cmd[3], cmd[4], cmd[5], cmd[6], cmd[7]
				if self.flipX then
					a, c, tx = -a, -c, (part.frameWidth or 0) - tx
				end
				local w, h = tile.w, tile.h
				local cx = a * w / 2 + c * h / 2 + tx
				local cy = bb * w / 2 + d * h / 2 + ty
				-- half extents of the turned piece
				local hw = (math.abs(a * w) + math.abs(c * h)) / 2 * math.abs(sx)
				local hh = (math.abs(bb * w) + math.abs(d * h)) / 2 * math.abs(sy)
				local scx = px + ox + (cx - ox) * sx
				local scy = py + oy + (cy - oy) * sy
				l, t = math.min(l, scx - hw), math.min(t, scy - hh)
				r, b = math.max(r, scx + hw), math.max(b, scy + hh)
			end
		end
		if l == math.huge then
			return nil
		end
		return l, t, r, b
	end
	local frame = part.curFrame
	if not frame or frame.fake or not frame.ow then
		local w, h = self.width or 0, self.height or 0
		return x, y, x + w, y + h
	end
	local fx = if self.flipX then frame.fw - frame.ox - frame.ow else frame.ox
	local fy = frame.oy
	local left = px + ox + (fx - ox) * sx
	local top = py + oy + (fy - oy) * sy
	return left, top, left + frame.ow * math.abs(sx), top + frame.oh * math.abs(sy)
end

function Character:focusPoint(): (number, number)
	return self.cameraFocusX or self.x, self.cameraFocusY or self.y
end

------------------------------------------------------------------------ every frame

-- Character scripts (scripts/characters/*.hxc) that swap the sing animation for some note kinds.
-- anim: play that animation instead (and let nothing interrupt it); suffix: sing with "-suffix"
--   tankman.hxc, tankman-bloody.hxc: "ugh" and "hehPrettyGood" notes
--   Vs Whitty: whitty.hxc, whitty-ballistic.hxc, bf-whitty.hxc, pico-whitty.hxc
type KindAnim = { anim: string?, suffix: string? }
local TANKMAN_KINDS: { [string]: KindAnim } = { ugh = { anim = "ugh" }, hehPrettyGood = { anim = "hehPrettyGood" } }
local WHITTY_KINDS: { [string]: KindAnim } = {
	hey = { anim = "hey" },
	alt = { suffix = "alt" },
	xplode = { suffix = "xplode" },
	gunfight = { suffix = "gunfight" },
}
local BOY_WHITTY_KINDS: { [string]: KindAnim } =
	{ hey = { anim = "hey" }, cheer = { anim = "cheer" }, alt = { suffix = "alt" } }
local PICO_WHITTY_KINDS: { [string]: KindAnim } = {
	hey = { anim = "hey" },
	cheer = { anim = "cheer" },
	censor = { suffix = "censor" },
	alt = { suffix = "alt" },
	haymaker = { anim = "dodge" },
}
-- parents-christmas.hxc: "mom" notes are Mom's lines (Cocoa, Eggnog); bf-christmas.hxc and
-- pico-playable.hxc: censor bars and cheers; spooky-dark.hxc: cheer
local NOTE_KIND_ANIMS: { [string]: { [string]: KindAnim } } = {
	["parents-christmas"] = { mom = { suffix = "alt" } },
	["boy-christmas"] = { censor = { suffix = "censor" }, hey = { anim = "hey" } },
	["pico-playable"] = {
		hey = { anim = "hey" },
		cheer = { anim = "cheer" },
		censor = { suffix = "censor" },
		["weekend-1-cockgun"] = { anim = "cock" },
		["weekend-1-firegun"] = { anim = "shoot" },
	},
	-- darnell.hxc: lighting the spray can, kicking it up and kneeing it at Pico
	darnell = {
		["weekend-1-lightcan"] = { anim = "lightCan" },
		["weekend-1-kickcan"] = { anim = "kickCan" },
		["weekend-1-kneecan"] = { anim = "kneeCan" },
	},
	["spooky-dark"] = { cheer = { anim = "cheer" } },
	tankman = TANKMAN_KINDS,
	["tankman-bloody"] = TANKMAN_KINDS,
	whitty = WHITTY_KINDS,
	["whitty-ballistic"] = { alt = { suffix = "alt" } },
	["bf-whitty"] = BOY_WHITTY_KINDS,
	["boy-whitty"] = BOY_WHITTY_KINDS,
	["pico-whitty"] = PICO_WHITTY_KINDS,
}

-- note kinds that play no animation at all (NoAnimNoteKind)
-- (VS Sonic.exe 2.5's RingNote.hxc: ring notes too)
-- (Vs Sonic.exe Unofficial's Hedge: its hidden "Fake Note"s)
-- (its Manual Blast: the red rings and glitch notes, noAnimation in their scripts)
local NO_ANIM_KINDS = { noanim = true, ringnote = true, unofffake = true, unoffredring = true, unoffglitch = true }

-- What the character does when one of its notes is hit (BaseCharacter.onNoteHit with the script's override)
function Character:noteHit(direction: number, kind: string?, isHold: boolean?)
	if self.scriptedHits then
		return
	end
	if kind and NO_ANIM_KINDS[kind] then
		return
	end
	-- Vs Sonic.exe Unofficial's "Glitch Anim" notes (custom_notetypes/glitch anim.hx, Manual Blast): a
	-- random glitched pose per note, its hold keeping it: Boyfriend "-mb-alt-g" (1 in 4) or "-mb-g1"/"-mb-g2",
	-- the opponent "-g1" to "-g3"
	if kind == "unoffglitchanim" then
		local dir = DIRECTIONS[direction + 1]
		if not isHold or not self.glitchSuffix then
			if self:hasAnimation("sing" .. dir .. "-mb-g1") then
				self.glitchSuffix = if math.random() < 0.25 then "-mb-alt-g" else "-mb-g" .. math.random(1, 2)
			else
				self.glitchSuffix = "-g" .. math.random(1, 3)
			end
		end
		local name = "sing" .. dir .. self.glitchSuffix
		if self:hasAnimation(name) then
			self:playAnimation(name, true)
			self.holdTimer = 0
			return
		end
	end
	-- a song script's own suffix for alt notes (Manual Blast: "-mb-alt" once Boyfriend changes)
	if (kind == "Alt Animation" or kind == "altAnim") and self.altSingSuffix then
		local name = "sing" .. DIRECTIONS[direction + 1] .. self.altSingSuffix
		if self:hasAnimation(name) then
			self:playAnimation(name, true)
			self.holdTimer = 0
			return
		end
	end
	-- Sonic.exe Rerun's AltAnimationNote.hxc and altAnim.hxc: sing with "-alt" when there is one
	if
		(kind == "Alt Animation" or kind == "altAnim")
		and self:hasAnimation("sing" .. DIRECTIONS[direction + 1] .. "-alt")
	then
		self:playSingAnimation(direction, false, "alt")
		return
	end
	local special = kind and NOTE_KIND_ANIMS[self.charId] and NOTE_KIND_ANIMS[self.charId][kind]
	if special then
		if special.anim and self:hasAnimation(special.anim) then
			self.holdTimer = 0
			self.canPlayOtherAnims = true
			self:playAnimation(special.anim, true, true)
			return
		elseif special.suffix then
			self:playSingAnimation(direction, false, special.suffix)
			return
		end
	end
	-- AnimationSuffixEvent (Sky Reborn): sing with "-suffix" while it is set, when that animation exists
	local extra = self.singSuffix
	if extra and extra ~= "" and self:hasAnimation("sing" .. DIRECTIONS[direction + 1] .. extra) then
		self:playAnimation("sing" .. DIRECTIONS[direction + 1] .. extra, true)
		self.holdTimer = 0
		return
	end
	self:playSingAnimation(direction, isHold == true)
end

-- the miss animation for a note of this kind (pico-whitty.hxc: "alt" notes miss with "-alt-miss")
function Character:noteMiss(direction: number, kind: string?)
	if self.scriptedHits then
		return
	end
	-- pico-playable.hxc: a missed gun note is the can hitting Pico; a missed cock note does nothing
	if self.charId == "pico-playable" and kind == "weekend-1-firegun" then
		self.holdTimer = 0
		self.canPlayOtherAnims = true
		self:playAnimation("shootMISS", true, true)
		return
	elseif self.charId == "pico-playable" and kind == "weekend-1-cockgun" then
		return
	end
	if kind == "alt" and (self.charId == "pico-whitty") then
		self.holdTimer = 0
		self:playSingAnimation(direction, false, "alt-miss")
		return
	end
	self:playSingAnimation(direction, true)
end

-- holdingNote / pressedNote: the player's note keys (only used for the player's character)
-- BaseCharacter.set_x / set_y: whenever a character is moved, its camera point moves with it, so
-- the camera keeps looking at the same part of it (Twisted's drop at step 1640, Sonic running...)
function Character:followFocus()
	local lx, ly = self.focusFromX, self.focusFromY
	if lx and self.cameraFocusX then
		self.cameraFocusX += self.x - lx
		self.cameraFocusY += self.y - ly
	end
	self.focusFromX, self.focusFromY = self.x, self.y
end

-- a script that sets the camera point itself calls this after, so that move isn't counted twice
function Character:focusSet()
	self.focusFromX, self.focusFromY = self.x, self.y
end

function Character:update(dt: number, stepLengthMs: number, holdingNote: boolean?, pressedNote: boolean?)
	self:followFocus()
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
	-- a long note being held (Play:keepSinging marks it each frame)
	local sustained = self.sustainActive == true
	self.sustainActive = false
	if self.holdStyle then
		if sustained and self:isSinging() then
			local stepSec = stepLengthMs / 1000
			self.sustainTime = (self.sustainTime or 0) + dt
			if self.holdStyle == "psych" then
				if self.sustainTime >= stepSec then
					self.sustainTime -= stepSec
					self:playAnimation(cur, true)
					self.holdTimer = 0
				end
			elseif part and self.sustainTime >= stepSec then
				part.paused = true
			end
		elseif self.sustainTime then
			self.sustainTime = nil
			if part and self.holdStyle == "codename" then
				part.paused = false
			end
		end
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
	-- shaderTint: a stage's colour shader (AdjustColorShader) worked out as a tint; FlxSprite.color
	-- multiplies on top of it
	local tint = self.shaderTint
	if tint then
		local c = self.color or WHITE
		part.color = Color3.new(c.R * tint.R, c.G * tint.G, c.B * tint.B)
	else
		part.color = self.color or WHITE
	end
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
