--!strict
-- CharSelect: a port of Funkin's CharSelectSubState (funkin.ui.charSelect), opened from
-- Freeplay with Tab. Source read: FunkinCrew/Funkin, game version 0.8.7.
--
-- What it does, same as the original:
--  * The stage, crowd, curtains and speakers sit behind a 3x3 grid of pixel icons. Places
--    without a character show a lock, each lock tinted its own blue/green.
--  * The cursor moves with the arrows (holding repeats), wraps around, and the camera leans
--    toward it. The character on the right and the girl on the left follow the cursor:
--    the old one slides out and the new one slides in, and the name tag switches.
--  * A locked place shows the locked character with static noise; Accept there plays
--    "cannot select" and the deny sound.
--  * Accept on a character: the cursor flashes, the music slows down and fades, the
--    character and the girl play their confirm, and after 1.5 s Freeplay opens with that
--    character. Back during that cancels it. Back otherwise returns to Freeplay as before.
--  * A character that's unlocked but not seen yet is unlocked on the grid with the lock
--    breaking open and a white flash.
--
-- Not included: the intro video (IntroSubState), the blend modes (MULTIPLY, ADD and SCREEN
-- pieces draw normally), the mosaic shader on the name tag, the icons' drop shadow, the
-- blue fade shader (a plain fade instead) and Nene's speaker visualizer.

local Funkin = script.Parent.Parent
local Engine = Funkin.Engine
local AnimateSprite = require(Engine.AnimateSprite)
local Assets = require(Engine.Assets)
local Audio = require(Engine.Audio)
local Camera = require(Engine.Camera)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Conductor = require(Engine.Conductor)
local Controls = require(Engine.Controls)
local MobileControls = require(Engine.MobileControls)
local Save = require(Engine.Save)
local ScreenFx = require(Engine.ScreenFx)
local Sprite = require(Engine.Sprite)
local Config = require(Funkin.Config)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local Ease = Clock.Ease
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local LOCK_COLORS = { 0x31F2A5, 0x20ECCD, 0x24D9E8, 0x20ECCD, 0x20C8D4, 0x209BDD, 0x209BDD, 0x2362C9, 0x243FB9 }
local CURSOR_FACTOR = 110
local CURSOR_OFFSET_X, CURSOR_OFFSET_Y = -16, -48
local GRP_X, GRP_Y, X_SPREAD, Y_SPREAD = 450, 120, 107, 127

local function rgb(hex: number): Color3
	return Color3.fromRGB(bit32.rshift(hex, 16) % 256, bit32.rshift(hex, 8) % 256, hex % 256)
end

local function smoothLerpPrecision(base: number, target: number, dt: number, duration: number): number
	if dt == 0 or base == target then
		return target
	end
	return target + math.pow(1 / 100, dt / duration) * (base - target)
end

-- the players that can go on the grid, by their place (0-8)
local CharSelect = {}
CharSelect.__index = CharSelect

-- PlayerRegistry.isCharacterUnlocked: Boy always; Pico once Weekend 1 is beaten
function CharSelect.isUnlocked(id: string): boolean
	if id == "boy" then
		return true
	end
	if Config.UNLOCK_ALL_CHARACTERS then
		return true
	end
	if id == "pico" then
		return Save.hasBeatenLevel("weekend1")
	end
	local p = Assets.getData("Players/" .. id)
	return p ~= nil and p.unlocked == true
end

function CharSelect.countUnlocked(): number
	local data = Assets.getData("CharSelect") or {}
	local n = 0
	for _, id in data.players or { "boy" } do
		if CharSelect.isUnlocked(id) then
			n += 1
		end
	end
	return n
end

-- an Animate sprite placed like flixel-animate does: with the stage matrix the symbol's
-- stage position is added, then the drawn box starts at the bounds' corner
local function placeAnimate(s: any, x: number, y: number, stageMatrix: boolean)
	local d = s.data
	if d then
		local sx, sy = 0, 0
		if stageMatrix and d.stage then
			sx, sy = d.stage.x, d.stage.y
		end
		s.x, s.y = x + sx + d.bounds.x, y + sy + d.bounds.y
	else
		s.x, s.y = x, y
	end
	s.baseX, s.baseY = s.x, s.y
end

function CharSelect.new(manager, args: any?)
	local self = setmetatable({}, CharSelect)
	self.manager = manager
	self.args = args or {}
	self.clock = Clock.new()
	self.camera = Camera.new()
	self.z = 0
	self.rememberedChar = self.args.character or "boy"
	self.curChar = self.rememberedChar
	self.allowInput = false
	self.pressedSelect = false
	self.cursorX, self.cursorY = 0, 0
	self.holdTmrUp, self.holdTmrDown, self.holdTmrLeft, self.holdTmrRight = 0, 0, 0, 0
	self.spamUp, self.spamDown, self.spamLeft, self.spamRight = false, false, false, false
	self.availableChars = {} :: { [number]: string }
	self.nonLocks = {} :: { number }
	self.drawList = {} :: { any }
	return self
end

function CharSelect:nextZ(): number
	self.z += 1
	return self.z
end

function CharSelect:add(obj: any): any
	obj.zIndex = self:nextZ()
	table.insert(self.drawList, obj)
	return obj
end

function CharSelect:image(path: string, x: number, y: number, fallback: Color3?, size: Vector2?): any
	local s = Sprite.image(self.root, path, fallback or Color3.fromRGB(30, 30, 30), size or Vector2.new(100, 100))
	s.x, s.y = x, y
	return self:add(s)
end

function CharSelect:animate(path: string, x: number, y: number, stageMatrix: boolean, label: string?): any
	local s = AnimateSprite.new(self.root, path, label or path, Vector2.new(200, 200))
	placeAnimate(s, x, y, stageMatrix)
	return self:add(s)
end

------------------------------------------------------------------------
-- the character on the right and the girl on the left (one sprite each per character,
-- shown in turn, in place of switchChar loading a new atlas)
------------------------------------------------------------------------

local Slot = {}
Slot.__index = Slot

function Slot.new(cs, kind: string)
	local self = setmetatable({}, Slot)
	self.cs = cs
	self.kind = kind -- "player" or "girl"
	self.sprites = {} :: { [string]: any }
	self.current = nil :: string?
	self.visible = true
	self.onFinish = nil :: ((string) -> ())?
	return self
end

function Slot:addChar(id: string, path: string, labels: { string })
	local s = AnimateSprite.new(self.cs.root, path, id, Vector2.new(300, 400))
	placeAnimate(s, 0, 0, true)
	for _, name in labels do
		-- "unlock" is only drawn for characters that start locked (Boy never does)
		if name ~= "unlock" or not s.data or s:_findLabel(name) then
			s:addByFrameLabel(name, name, 24, false)
		end
	end
	s.visible = false
	s.onFinish = function(name: string)
		if self.sprites[self.current or ""] == s and self.onFinish then
			self.onFinish(name)
		end
	end
	self.sprites[id] = s
end

function Slot:sprite(): any
	return self.current and self.sprites[self.current]
end

function Slot:switchChar(id: string)
	self.current = id
end

function Slot:play(name: string, force: boolean?, loop: boolean?)
	local s = self:sprite()
	if s and s.animations[name] then
		s.animations[name].looped = loop == true
		s:play(name, force ~= false)
	end
end

function Slot:hasAnim(name: string): boolean
	local s = self:sprite()
	return s ~= nil and s.animations[name] ~= nil and #s.animations[name].frames > 0
end

function Slot:curAnimName(): string?
	local s = self:sprite()
	return s and s:getCurrentAnimation()
end

function Slot:finished(): boolean
	local s = self:sprite()
	return s == nil or s.finished
end

function Slot:setZ(z: number)
	for _, s in self.sprites do
		s.zIndex = z
	end
end

function Slot:update(dt: number)
	local s = self:sprite()
	if s then
		s:update(dt)
	end
end

function Slot:render(cam)
	for id, s in self.sprites do
		s.visible = self.visible and id == self.current
		s:render(cam)
	end
end

------------------------------------------------------------------------
-- create()
------------------------------------------------------------------------

function CharSelect:loadAvailableCharacters()
	local data = Assets.getData("CharSelect") or {}
	self.bopScales = data.bopScales or {}
	for _, id in data.players or { "boy" } do
		local p = Assets.getData("Players/" .. id)
		local cs = p and p.charSelect
		if cs and cs.position ~= nil and self.availableChars[cs.position] == nil then
			self.availableChars[cs.position] = id
			if CharSelect.isUnlocked(id) and not Save.isCharacterSeen(id) then
				table.insert(self.nonLocks, cs.position)
			end
		end
	end
end

function CharSelect:create(layer: Frame)
	local root = Instance.new("Frame")
	root.Name = "CharSelect"
	root.BackgroundTransparency = 1
	root.BackgroundColor3 = BLACK
	root.Size = UDim2.fromScale(1, 1)
	root.ClipsDescendants = true
	root.Parent = layer
	self.root = root
	local clock = self.clock

	self:loadAvailableCharacters()

	local bg = self:image("charSelect/charSelectBG", -153, -140, rgb(0x2B2B4B), Vector2.new(1586, 1000))
	bg.scrollX, bg.scrollY = 0.1, 0.1

	local crowd = self:animate("charSelect/crowd", 0, 0, true)
	crowd:addByTimeline("loop", 24, true)
	crowd:play("loop")
	crowd.scrollX, crowd.scrollY = 0.3, 0.3

	local stage = self:animate("charSelect/charSelectStage", -2, 1, true)
	stage:addByTimeline("loop", 24, true)
	stage:play("loop")

	local curtains = self:image("charSelect/curtains", -212, -99, rgb(0x5A1020), Vector2.new(1700, 900))
	curtains.scrollX, curtains.scrollY = 1.4, 1.4

	local barthing = self:animate("charSelect/barThing", 0, 0, true)
	barthing:addByTimeline("loop", 24, true)
	barthing:play("loop")
	barthing.scaleX = 2.5
	barthing.scrollX, barthing.scrollY = 0, 0
	-- drawn with MULTIPLY in the original; Roblox draws it normally, a little see-through
	barthing.alpha = 0.6
	-- the original draws it with MULTIPLY, which darkens what is under it; Roblox has no
	-- multiply, so it is drawn black at the same alpha, which matches the look closely
	barthing.color = Color3.new(0, 0, 0)
	local barY = barthing.y
	barthing.y += 80
	clock:tweenProps(barthing, { y = barY }, 1.3, Ease.expoOut)
	self.barthing = barthing

	self:image("charSelect/charLight", 800, 250, WHITE, Vector2.new(400, 400))
	local charLightGF = self:image("charSelect/charLight", 180, 240, WHITE, Vector2.new(400, 400))
	self.charLightGF = charLightGF

	-- the girl, then the outgoing and incoming character
	local gfChill = Slot.new(self, "girl")
	local playerChillOut = Slot.new(self, "player")
	local playerChill = Slot.new(self, "player")
	for _, id in self.availableChars do
		local p = Assets.getData("Players/" .. id)
		local girl = p and p.charSelect and p.charSelect.girl
		if girl and girl.assetPath and not gfChill.sprites[id] then
			gfChill:addChar(id, girl.assetPath, { "idle", "confirm", "deselect" })
		end
		local labels = {
			"idle",
			"select",
			"deselect",
			"deselect loop start",
			"slideout",
			"slidein",
			"slidein idle point",
			"unlock",
		}
		playerChillOut:addChar(id, "charSelect/" .. id .. "Chill", labels)
		playerChill:addChar(id, "charSelect/" .. id .. "Chill", labels)
	end
	local lockedLabels = { "idle", "slideout", "slidein", "death", "cannot select Label" }
	playerChillOut:addChar("locked", "charSelect/lockedChill", lockedLabels)
	playerChill:addChar("locked", "charSelect/lockedChill", lockedLabels)
	gfChill:setZ(self:nextZ())
	playerChillOut:setZ(self:nextZ())
	playerChill:setZ(self:nextZ())
	table.insert(self.drawList, gfChill)
	table.insert(self.drawList, playerChillOut)
	table.insert(self.drawList, playerChill)
	self.gfChill, self.playerChillOut, self.playerChill = gfChill, playerChillOut, playerChill

	gfChill:switchChar(self.rememberedChar)
	gfChill:play("idle", true, false)
	playerChillOut:switchChar(self.rememberedChar)
	playerChillOut.visible = false
	playerChill:switchChar(self.rememberedChar)
	playerChill:play("idle", true, false)

	playerChill.onFinish = function(name: string)
		self:onPlayerFinish(playerChill, name)
	end
	playerChillOut.onFinish = function(name: string)
		self:onPlayerFinish(playerChillOut, name)
	end
	gfChill.onFinish = function(name: string)
		if name == "deselect" then
			gfChill:play("idle", true, false)
		end
	end

	local speakers = self:animate("charSelect/charSelectSpeakers", -10, 0, true)
	speakers:addByTimeline("loop", 24, true)
	speakers:play("loop")
	speakers.scrollX, speakers.scrollY = 1.8, 1.8
	speakers.scaleX, speakers.scaleY = 1.05, 1.05

	local fgBlur = self:image("charSelect/foregroundBlur", -125, 170, WHITE, Vector2.new(1500, 600))
	fgBlur.alpha = 0.5 -- MULTIPLY in the original

	local function topPiece(s, offsetY: number, dur: number)
		s.scrollX, s.scrollY = 0, 0
		local targetY = s.y
		s.y += offsetY
		clock:tweenProps(s, { y = targetY }, dur, Ease.expoOut)
		s.homeY = targetY
	end

	local dipshitBlur = Sprite.atlas(root, "charSelect/dummyBlur", "", Vector2.new(400, 200))
	dipshitBlur.x, dipshitBlur.y = 419, -65
	dipshitBlur:addByPrefix("idle", "CHOOSE vertical offset instance 1", 24, true)
	dipshitBlur:play("idle")
	self:add(dipshitBlur)
	topPiece(dipshitBlur, 220, 1.2)
	self.dipshitBlur = dipshitBlur

	local dipshitBacking = Sprite.atlas(root, "charSelect/dummyBacking", "", Vector2.new(400, 200))
	dipshitBacking.x, dipshitBacking.y = 423, -17
	dipshitBacking:addByPrefix("idle", "CHOOSE horizontal offset instance 1", 24, true)
	dipshitBacking:play("idle")
	self:add(dipshitBacking)
	topPiece(dipshitBacking, 210, 1.1)
	self.dipshitBacking = dipshitBacking

	local chooseDipshit = self:image("charSelect/chooseDummy", 426, -13, WHITE, Vector2.new(400, 120))
	topPiece(chooseDipshit, 200, 1)
	self.chooseDipshit = chooseDipshit

	-- the name tag
	local nametags = {} :: { [string]: any }
	for _, id in self.availableChars do
		local s = Sprite.image(root, "charSelect/" .. id .. "Nametag", WHITE, Vector2.new(300, 80), string.upper(id))
		nametags[id] = s
	end
	nametags.locked = Sprite.image(root, "charSelect/lockedNametag", WHITE, Vector2.new(300, 80), "LOCKED")
	local nametagZ = self:nextZ()
	for _, s in nametags do
		s.zIndex = nametagZ
		s.scaleX, s.scaleY = 0.77, 0.77
		s.scrollX, s.scrollY = 0, 0
	end
	self.nametags = nametags
	self.nametagMid = { x = 1008, y = 100 + 200 }
	clock:tweenProps(self.nametagMid, { y = 100 }, 1, Ease.expoOut)

	self:buildIcons()
	self:buildCursors()

	-- the black gradient that slides off the top
	local grad = Sprite.image(root, "freeplay/transitionGradient", BLACK, Vector2.new(1, 720))
	grad.width, grad.height = GAME_W, GAME_H
	grad.scaleX = GAME_W / math.max(grad.frameWidth, 1)
	grad.scaleY = GAME_H / math.max(grad.frameHeight, 1)
	grad:updateHitbox()
	grad.x, grad.y = 0, 0
	grad.flipY = true
	grad.scrollX, grad.scrollY = 0, 0
	self:add(grad)
	self.transitionGradient = grad
	clock:tweenProps(grad, { y = -GAME_H }, 1, Ease.expoOut)

	self.fx = ScreenFx.new(root, 900000)

	-- the camera starts 150 px up and settles on the middle, then leans toward the cursor
	self.camFollow = { x = GAME_W / 2, y = GAME_H / 2 - 150 }
	self.camera:follow(self.camFollow.x, self.camFollow.y, 1)
	self.camera:snapToTarget()
	self.autoFollow = false
	clock:tweenProps(self.camFollow, { y = GAME_H / 2 }, 1.5, Ease.expoOut, function()
		self.autoFollow = true
	end)

	-- remembered character: put the cursor on it
	for pos, id in self.availableChars do
		if id == self.rememberedChar then
			self:setCursorPosition(pos)
		end
	end
	self.cursors.main.x, self.cursors.main.y = self:intendedCursor()
	self.cursors.lightBlue.x, self.cursors.lightBlue.y = self.cursors.main.x, self.cursors.main.y
	self.cursors.darkBlue.x, self.cursors.darkBlue.y = self.cursors.main.x, self.cursors.main.y
	self:setCurChar(self.rememberedChar, true)

	-- the intro video isn't ported, so the stage lights come straight on
	if not Save.oldChar then
		self.fx:flash(WHITE, 0.25)
		Audio.playOnce("CS_Lights", 1)
	end
	Save.oldChar = true
	self:checkNewChar()
	self:render()
end

function CharSelect:checkNewChar()
	if #self.nonLocks > 0 then
		self.clock:wait(2, function()
			self:unLock()
		end)
	else
		Audio.playMusic(
			"stayFunky",
			{ startingVolume = 1, overrideExisting = true, restartTrack = true, looped = true }
		)
		self.allowInput = true
	end
end

------------------------------------------------------------------------
-- the icon grid
------------------------------------------------------------------------

function CharSelect:makeIcon(index: number, id: string): any
	local icon = Sprite.atlas(self.root, "freeplay/icons/" .. id .. "pixel", string.upper(id), Vector2.new(64, 64))
	icon:addByPrefix("idle", "idle0", 10, true)
	icon:addByPrefix("confirm", "confirm0", 10, false)
	icon:addByPrefix("confirm-hold", "confirm-hold0", 10, true)
	icon:play("idle")
	icon.pixelated = true
	icon:setGraphicSize(128, 128)
	icon:updateHitbox()
	icon.baseScale = icon.scaleX -- 2 for a 64 px icon
	icon.isIcon = true
	icon.charId = id
	icon.onFinish = function(name: string)
		if name == "confirm" then
			icon:play("confirm-hold")
		end
	end
	return icon
end

function CharSelect:makeLock(index: number): any
	local lock = AnimateSprite.new(self.root, "charSelect/lock", "LOCK", Vector2.new(64, 64))
	lock.layerTint = rgb(LOCK_COLORS[index + 1])
	lock:addByFrameLabel("idle", "idle", 24, true)
	lock:addByFrameLabel("selected", "selected", 24, false)
	lock:addByFrameLabel("clicked", "clicked", 24, false)
	lock:addByFrameLabel("unlock", "unlock", 24, false)
	lock:play("idle")
	lock.isLock = true
	return lock
end

function CharSelect:buildIcons()
	self.grpIcons = {} :: { any }
	local z = self:nextZ()
	for i = 0, 8 do
		local id = self.availableChars[i]
		local member
		if id and CharSelect.isUnlocked(id) and not table.find(self.nonLocks, i) then
			member = self:makeIcon(i, id)
		else
			member = self:makeLock(i)
		end
		member.zIndex = z
		member.scrollX, member.scrollY = 0, 0
		self.grpIcons[i + 1] = member
	end
	self:updateIconPositions(true)
	self.iconZ = z
end

function CharSelect:iconSpot(index: number): (number, number)
	return GRP_X + (index % 3) * X_SPREAD, GRP_Y + math.floor(index / 3) * Y_SPREAD
end

-- where a member's drawn box goes for grid spot (x, y)
local function setMemberPos(member: any, x: number, y: number)
	if member.isLock then
		-- Lock: offset (230, 110), no stage matrix
		local d = member.data
		if d then
			-- the lock is made in swf mode: its own drawing box, no stage offset
			member.x = x + d.bounds.x
			member.y = y + d.bounds.y
		else
			member.x, member.y = x, y
		end
	else
		member.x, member.y = x, y
	end
end

function CharSelect:updateIconPositions(intro: boolean?)
	for i, member in self.grpIcons do
		local x, y = self:iconSpot(i - 1)
		setMemberPos(member, x, y)
		member.homeY = member.y
		if intro then
			-- every icon starts 300 lower and comes up over 1 s
			member.y += 300
			self.clock:tweenProps(member, { y = member.homeY }, 1, Ease.expoOut)
		end
	end
end

------------------------------------------------------------------------
-- the cursor
------------------------------------------------------------------------

function CharSelect:listTapTargets()
	if not self.allowInput then
		MobileControls.setTargets({})
		return
	end
	local cam = self.camera
	local targets = {}
	for i = 0, 8 do
		local x, y = self:iconSpot(i)
		local member = self.grpIcons[i + 1]
		local sf = if member and member.scrollX then member.scrollX else 1
		local sx = x - (if cam then cam.scrollX * sf else 0)
		local sy = y - (if cam then cam.scrollY * sf else 0)
		table.insert(targets, {
			x = sx - 6,
			y = sy - 6,
			w = X_SPREAD,
			h = Y_SPREAD,
			onTap = function()
				if not self.allowInput then
					return
				end
				if i == self:getCurrentSelected() then
					if not self.pressedSelect then
						Controls.tap("ACCEPT")
					end
				elseif not self.pressedSelect then
					self.cursorY = math.floor(i / 3) - 1
					self.cursorX = (i % 3) - 1
					Audio.playOnce("CS_select", 0.7)
					self:resetDeny()
				end
			end,
		})
	end
	MobileControls.setTargets(targets)
end

function CharSelect:buildCursors()
	local root = self.root
	local function cursor(color: Color3): any
		local s = Sprite.image(root, "charSelect/charSelector", color, Vector2.new(100, 100))
		s.color = color
		s.scrollX, s.scrollY = 0, 0
		return self:add(s)
	end
	local darkBlue = cursor(rgb(0x3C74F7))
	local lightBlue = cursor(rgb(0x3EBBFF))
	local main = cursor(rgb(0xFFFF00))
	-- SCREEN blend in the original; drawn half see-through here
	darkBlue.alpha, lightBlue.alpha = 0.5, 0.5

	local confirm = Sprite.atlas(root, "charSelect/charSelectorConfirm", "", Vector2.new(120, 120))
	confirm:addByPrefix("idle", "cursor ACCEPTED instance 1", 24, true)
	confirm.visible = false
	confirm.scrollX, confirm.scrollY = 0, 0
	self:add(confirm)
	local denied = Sprite.atlas(root, "charSelect/charSelectorDenied", "", Vector2.new(120, 120))
	denied:addByPrefix("idle", "cursor DENIED instance 1", 24, false)
	denied.visible = false
	denied.scrollX, denied.scrollY = 0, 0
	self:add(denied)
	denied.onFinish = function()
		denied.visible = false
	end

	self.cursors = { main = main, lightBlue = lightBlue, darkBlue = darkBlue, confirm = confirm, denied = denied }
	-- the cursor's colour flips between two yellows every 0.2 s
	local yellow = true
	self.clock:timer(0.2, 0, function()
		yellow = not yellow
		main.color = if yellow then rgb(0xFFFF00) else rgb(0xFFCC00)
	end)
end

function CharSelect:intendedCursor(): (number, number)
	local main = self.cursors.main
	local x = CURSOR_FACTOR * self.cursorX + GAME_W / 2 - main.width / 2 + CURSOR_OFFSET_X
	local y = CURSOR_FACTOR * self.cursorY + GAME_H / 2 - main.height / 2 + CURSOR_OFFSET_Y
	return x, y
end

function CharSelect:getCurrentSelected(): number
	return (self.cursorX + 1) + (self.cursorY + 1) * 3
end

function CharSelect:setCursorPosition(index: number)
	self.cursorY = math.floor(index / 3) - 1
	self.cursorX = (index % 3) - 1
end

function CharSelect:cursorConfirm()
	local c = self.cursors
	c.confirm.visible = true
	c.confirm:play("idle", true)
	c.main.visible, c.lightBlue.visible, c.darkBlue.visible = false, false, false
end

function CharSelect:cursorUnconfirm()
	local c = self.cursors
	c.confirm.visible = false
	c.main.visible, c.lightBlue.visible, c.darkBlue.visible = true, true, true
end

function CharSelect:cursorDeny()
	local c = self.cursors
	c.denied.visible = true
	c.denied:play("idle", true)
end

function CharSelect:resetDeny()
	self.cursors.denied.visible = false
end

------------------------------------------------------------------------
-- switching characters
------------------------------------------------------------------------

function CharSelect:onPlayerFinish(slot: any, name: string)
	if name == "slidein" then
		if slot:hasAnim("slidein idle point") then
			slot:play("slidein idle point", true)
		else
			slot:play("idle", true, true)
		end
	elseif name == "deselect" then
		slot:play("deselect loop start", true, true)
	elseif name == "slidein idle point" or name == "cannot select Label" or name == "unlock" then
		slot:play("idle", true)
	elseif name == "slideout" and slot == self.playerChillOut then
		slot.visible = false
	end
end

function CharSelect:switchNametag(id: string)
	self.nametagId = if self.nametags[id] then id else "locked"
end

function CharSelect:setCurChar(value: string, instant: boolean?)
	if self.curChar == value and not instant then
		return
	end
	self.curChar = value
	if value == "locked" then
		if not self.staticSound then
			self.staticSound = Audio.loadLoop("CS_staticLoop", 0.6)
		end
		self.staticSound:play(true)
	elseif self.staticSound then
		self.staticSound:pause()
	end
	self:switchNametag(value)

	if instant then
		self.playerChill:switchChar(value)
		self.playerChill:play("idle", true)
		self.gfChill:switchChar(value)
		self.gfChill.visible = self.gfChill.sprites[value] ~= nil
		return
	end

	self.gfChill.visible = false
	self.playerChill.visible = false
	local out = self.playerChillOut
	out:switchChar(self.playerChill.current or value)
	out.visible = true
	out:play("slideout", true)
	-- on the slide-out's first new frame the new character starts sliding in
	self.clock:wait(1 / 24, function()
		if self.curChar ~= value then
			return
		end
		self.playerChill.visible = true
		self.playerChill:switchChar(value)
		self.playerChill:play("slidein", true)
		self.gfChill:switchChar(value)
		self.gfChill.visible = self.gfChill.sprites[value] ~= nil
		if self.gfChill.visible then
			self.gfChill:play("idle", true)
		end
	end)
end

------------------------------------------------------------------------
-- unlocking a character on the grid
------------------------------------------------------------------------

function CharSelect:unLock()
	local index = table.remove(self.nonLocks, 1) :: number
	local clock = self.clock
	self.pressedSelect = true
	self:setCursorPosition(index)
	Audio.playOnce("CS_select", 0.7)
	local char = self.availableChars[index]
	local lock = self.grpIcons[index + 1]
	clock:wait(0.5, function()
		lock:play("unlock", true)
		Audio.playOnce("CS_unlock", 0.7)
		local diedAt40 = false
		self.unlockWatch = function()
			if not diedAt40 and lock:getCurFrame() >= 40 then
				diedAt40 = true
				self.playerChillOut:switchChar("locked")
				self.playerChillOut.visible = true
				self.playerChillOut:play("death", true)
			end
		end
		lock.onFinish = function(name: string)
			if name ~= "unlock" then
				return
			end
			self.unlockWatch = nil
			self.fx:flash(WHITE, 0.1)
			self.playerChill:switchChar(char)
			self.playerChill.visible = true
			self.playerChill:play("unlock", true)
			self:switchNametag(char)
			self.gfChill:switchChar(char)
			self.gfChill.visible = true
			self.gfChill:play("idle", true)

			local icon = self:makeIcon(index, char)
			icon.zIndex = self.iconZ
			icon.scrollX, icon.scrollY = 0, 0
			lock:destroy()
			self.grpIcons[index + 1] = icon
			self:updateIconPositions()
			self.clock:wait(0.5, function()
				self.playerChillOut.visible = false
			end)
			Save.addCharacterSeen(char)
			if #self.nonLocks == 0 then
				self.pressedSelect = false
				self.curChar = char
				if self.staticSound then
					self.staticSound:pause()
				end
				Audio.playMusic(
					"stayFunky",
					{ startingVolume = 1, overrideExisting = true, restartTrack = true, looped = true }
				)
				self.allowInput = true
			else
				self:unLock()
			end
		end
	end)
end

------------------------------------------------------------------------
-- leaving
------------------------------------------------------------------------

function CharSelect:goToFreeplay()
	self.allowInput = false
	local clock = self.clock
	local c = self.cursors
	for _, s in { c.main, c.lightBlue, c.darkBlue, c.confirm, c.denied } do
		clock:tweenProps(s, { alpha = 0 }, 0.8, Ease.expoOut)
	end
	clock:tweenProps(self.barthing, { y = self.barthing.y + 80 }, 0.8, Ease.backIn)
	clock:tweenProps(self.nametagMid, { y = self.nametagMid.y + 80 }, 0.8, Ease.backIn)
	clock:tweenProps(self.dipshitBacking, { y = self.dipshitBacking.y + 210 }, 0.8, Ease.backIn)
	clock:tweenProps(self.chooseDipshit, { y = self.chooseDipshit.y + 200 }, 0.8, Ease.backIn)
	clock:tweenProps(self.dipshitBlur, { y = self.dipshitBlur.y + 220 }, 0.8, Ease.backIn)
	for _, icon in self.grpIcons do
		clock:tweenProps(icon, { y = icon.y + 300 }, 0.8, Ease.backIn)
	end
	local grad = self.transitionGradient
	grad.y = -GAME_H
	clock:tweenProps(grad, { y = -150 }, 0.8, Ease.backIn)
	self.autoFollow = false
	clock:tweenProps(self.camFollow, { y = self.camFollow.y - 150 }, 0.8, Ease.backIn)
	clock:wait(0.8, function()
		self.fx:fade(BLACK, 0.1, false, function()
			if self.staticSound then
				self.staticSound:destroy()
				self.staticSound = nil
			end
			-- switch on the next frame, so the fade finishes its own update first
			clock:wait(0, function()
				local MainMenu = require(script.Parent.MainMenu) :: any
				self.manager:switch(MainMenu, {
					openFreeplay = true,
					overrideMusic = true,
					freeplayArgs = { character = self.curChar, fromCharSelect = true },
				}, { skipTransOut = true, skipTransIn = true })
			end)
		end)
	end)
end

function CharSelect:goBack()
	self.allowInput = false
	Audio.playOnce("cancelMenu")
	Audio.fadeOut(0.7, 0)
	self.curChar = self.rememberedChar
	self:goToFreeplay()
end

------------------------------------------------------------------------
-- update()
------------------------------------------------------------------------

local function tweenMusic(clock: any, dur: number, toPitch: number, toVolume: number, volDur: number)
	local music = Audio.music
	if not music then
		return
	end
	local fromPitch = tonumber(music.PlaybackSpeed) or 1
	clock:tween(dur, fromPitch, toPitch, Ease.quadInOut, function(v)
		if Audio.music == music then
			music.PlaybackSpeed = v
		end
	end)
	Audio.fadeOut(volDur, toVolume)
end

function CharSelect:handleDirection(dir: string, dt: number, pressedNow: boolean, held: boolean): boolean
	local key = "holdTmr" .. dir
	local spam = "spam" .. dir
	local moved = false
	if pressedNow then
		moved = true
		self[key] = 0
		self[spam] = false
	elseif held then
		self[key] += dt
		if self[key] >= 0.5 then
			self[spam] = true
		end
	else
		self[key] = 0
		self[spam] = false
	end
	return moved
end

function CharSelect:update(dt: number)
	self.clock:update(dt)
	if self.destroyed then
		return
	end
	if self.unlockWatch then
		self.unlockWatch()
	end

	-- the music's beat, for the idle loops
	local beatHit = false
	if Audio.music then
		local _, b = Conductor.instance:update(Audio.musicTime())
		beatHit = b
	end

	-- touch: tap a character to move to it, tap it again to pick it
	self:listTapTargets()

	if self.allowInput and not self.pressedSelect then
		local stepped = Conductor.instance.currentStep ~= self.lastStep
		self.lastStep = Conductor.instance.currentStep
		local function dirInput(dir: string, control: string): boolean
			local just = Controls.justPressed(control)
			local held = Controls.pressed(control)
			local moved = self:handleDirection(dir, dt, just, held)
			return moved or (self["spam" .. dir] and stepped and held)
		end
		local moved = false
		if dirInput("Up", "UI_UP") then
			self.cursorY -= 1
			moved = true
		end
		if dirInput("Down", "UI_DOWN") then
			self.cursorY += 1
			moved = true
		end
		if dirInput("Left", "UI_LEFT") then
			self.cursorX -= 1
			moved = true
		end
		if dirInput("Right", "UI_RIGHT") then
			self.cursorX += 1
			moved = true
		end
		if moved then
			Audio.playOnce("CS_select", 0.7)
			self:resetDeny()
		end
		if Controls.justPressed("BACK") then
			self:goBack()
		end
	end

	if self.cursorX < -1 then
		self.cursorX = 1
	elseif self.cursorX > 1 then
		self.cursorX = -1
	end
	if self.cursorY < -1 then
		self.cursorY = 1
	elseif self.cursorY > 1 then
		self.cursorY = -1
	end

	local sel = self:getCurrentSelected()
	local id = self.availableChars[sel]
	if self.allowInput then
		if id and CharSelect.isUnlocked(id) and Save.isCharacterSeen(id) then
			self:setCurChar(id)
			if Controls.justPressed("ACCEPT") and not self.pressedSelect then
				self:cursorConfirm()
				Audio.playOnce("CS_confirm", 1)
				tweenMusic(self.clock, 1, 0.1, 0, 1.5)
				self.playerChill:play("select", true)
				self.gfChill:play("confirm", true, true)
				self.pressedSelect = true
				local icon = self.grpIcons[sel + 1]
				if icon and icon.isIcon then
					icon:play("confirm", true)
				end
				self.selectTimer = self.clock:wait(1.5, function()
					self:goToFreeplay()
				end)
			elseif self.pressedSelect and Controls.justPressed("BACK") then
				self:cursorUnconfirm()
				tweenMusic(self.clock, 1, 1, 1, 1)
				self.playerChill:play("deselect", true)
				self.gfChill:play("deselect", true)
				self.pressedSelect = false
				local icon = self.grpIcons[sel + 1]
				if icon and icon.isIcon then
					icon:play("idle", true)
				end
				if self.selectTimer then
					self.selectTimer:cancel()
					self.selectTimer = nil
				end
			end
		elseif not self.pressedSelect then
			self:setCurChar("locked")
			self.gfChill.visible = false
			if Controls.justPressed("ACCEPT") then
				self.playerChill:play("cannot select Label", true)
				Audio.playOnce("CS_locked", 1)
				self:cursorDeny()
			end
		end
	end

	-- beats: the player's idle restarts once it has played out, the girl bops every 2 beats
	if beatHit then
		local cur = self.playerChill:curAnimName()
		if cur == "idle" and self.playerChill:finished() then
			self.playerChill:play("idle", true)
		end
		if Conductor.instance.currentBeat % 2 == 0 and self.gfChill:curAnimName() == "idle" then
			self.gfChill:play("idle", true)
		end
	end

	-- the cursor follows the selection
	local c = self.cursors
	local tx, ty = self:intendedCursor()
	local main = c.main
	main.x = smoothLerpPrecision(main.x, tx, dt, 0.1)
	main.y = smoothLerpPrecision(main.y, ty, dt, 0.1)
	if math.abs(main.x - tx) < 1 then
		main.x = tx
	end
	if math.abs(main.y - ty) < 1 then
		main.y = ty
	end
	c.lightBlue.x = smoothLerpPrecision(c.lightBlue.x, main.x, dt, 0.202)
	c.lightBlue.y = smoothLerpPrecision(c.lightBlue.y, main.y, dt, 0.202)
	c.darkBlue.x = smoothLerpPrecision(c.darkBlue.x, main.x, dt, 0.404)
	c.darkBlue.y = smoothLerpPrecision(c.darkBlue.y, main.y, dt, 0.404)
	c.confirm.x, c.confirm.y = main.x - 2, main.y - 4
	c.denied.x, c.denied.y = main.x - 2, main.y - 4

	-- the selected icon is bigger; it bops when it's picked
	for i, member in self.grpIcons do
		if member.isIcon then
			local target = if i - 1 == sel then 2.6 else 2
			member.scaleX = smoothLerpPrecision(member.scaleX, target, dt, 0.1)
			member.scaleY = member.scaleX
		elseif member.isLock then
			local name = member:getCurrentAnimation()
			if i - 1 == sel and name == "idle" then
				member:play("selected", true)
			elseif i - 1 ~= sel and name == "selected" and member.finished then
				member:play("idle", true)
			end
		end
	end

	-- the camera leans toward the cursor
	if self.autoFollow then
		self.camFollow.x = GAME_W / 2 + self.cursorX * 10
		self.camFollow.y = GAME_H / 2 + self.cursorY * 10
		self.camera:follow(self.camFollow.x, self.camFollow.y, 0.01)
	else
		self.camera:follow(self.camFollow.x, self.camFollow.y, 1)
	end
	self.camera:update(dt)

	for _, obj in self.drawList do
		if obj.update then
			obj:update(dt)
		end
	end
	for _, member in self.grpIcons do
		member:update(dt)
	end
	-- an animation callback above can switch states; stop if it did
	if self.destroyed then
		return
	end
	self.fx:update(dt)
	self:render()
end

------------------------------------------------------------------------
-- draw
------------------------------------------------------------------------

function CharSelect:render()
	local cam = self.camera
	for _, obj in self.drawList do
		obj:render(cam)
	end
	for _, member in self.grpIcons do
		member:render(cam)
	end
	-- the name tag: scaled 0.77 and centred on its midpoint
	for id, s in self.nametags do
		s.visible = id == self.nametagId
		s.x = self.nametagMid.x - s.frameWidth / 2
		s.y = self.nametagMid.y - s.frameHeight / 2
		s:render(cam)
	end
end

function CharSelect:destroy()
	self.destroyed = true
	self.clock:clear()
	if self.staticSound then
		self.staticSound:destroy()
		self.staticSound = nil
	end
	if Audio.music then
		Audio.music.PlaybackSpeed = 1
	end
	if self.root then
		self.root:Destroy()
	end
end

return CharSelect
