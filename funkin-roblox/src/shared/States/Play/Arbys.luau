--!strict
-- The Arby's mod (a Psych Engine mod, one song: Execution, Lord X). Its Lua scripts rewritten by hand:
--
--   stages/LORDX.lua    (its Boy darkening shader shows no change in the video); "idea" fades the world to
--                       black and the characters with it; "changeshit" swaps in the dark Mr Poop and
--                       the dark Boy and fades them back to their colours; "BlackOut" blacks the
--                       screen out; "persChange" puts the dark Lord X face in the middle of the HUD,
--                       hides the Boy, the health bar, the icons, the score and the opponent's arrows,
--                       moves the player's arrows to the middle and bops the HUD every beat from then
--                       on; "blackbg" blacks everything out; "persEnd" brings the stage, the HUD (not
--                       the opponent's arrows) and the normal Mr Poop and Boy back; "boom" drops the
--                       health to 0.1
--   data/execution/Cut.lua   the intro over a black screen: the drawn hand, the feet, the face with
--                       the eye and the EXECUTION logo, which flicker (flashing lights only)
--   data/execution/toggles for cams.lua   the zoom follows the camera: 0.7 on the Boy, 0.62 on
--                       Mr Poop, 0.52 on the girl's spot
--   custom_events/InstantFocus.lua and InstantZoom.lua   (the chart's ArbysZoom, FocusCamera INSTANT)
--   scripts/hud.lua     no countdown; the score reads "Score:" and the number
--   scripts/ghostTap.Lua   on Hard, ghost tapping is off
--   stages/LORDX.json   the camera moves 2.5 times as fast as usual
-- tools/arbys_convert.py makes the stage, characters and chart from the mod's files.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Camera = require(Funkin.Engine.Camera)
local Clock = require(Funkin.Engine.Clock)
local Names = require(Funkin.Engine.Names)
local Preferences = require(Funkin.Engine.Preferences)

local Ease = Clock.Ease :: any

local GAME_W, GAME_H = 1280, 720
local STAGE_ID = "arbysLordX"
local CUT = "shared/arbys/stage/cut/"
local LORDX_SHEET = "arbys/characters/lordxDark"
-- Psych's camera follows at 0.04 x cameraSpeed (2.5 on this stage) a frame at 60 fps
local FOLLOW_LERP = 0.04 * 2.5
-- toggles for cams.lua
local SECTION_ZOOM = { [0] = 0.7, [1] = 0.62, [2] = 0.52 }
-- the dark Lord X face's animations (characters/LordXdark.json: scale 0.6)
local LORDX_SCALE = 0.6
local LORDX_ANIMS = {
	idle = { prefix = "idle", offsets = { 85, 239 }, indices = { 0 } },
	singLEFT = { prefix = "left", offsets = { 65, 209 } },
	singDOWN = { prefix = "down", offsets = { 76, 267 } },
	singUP = { prefix = "up", offsets = { 106, 189 } },
	singRIGHT = { prefix = "right", offsets = { 135, 189 } },
}
local SING = { "singLEFT", "singDOWN", "singUP", "singRIGHT" }
-- where Psych puts the first arrow's middle (its arrows sit 42 + 50 + 112 per lane in, the
-- player's half a screen further, and an arrow is about 110 wide): scripts/hud.lua moves the
-- player's 13 and the opponent's 40 to the left, and removeHud puts the player's arrows on the
-- opponent's third spot + 100 for the Lord X part
local PLAYER_LANE0 = 732 - 13 + 55
local OPPONENT_LANE0 = 92 - 40 + 55
local PERS_LANE0 = 316 + 100 + 55
-- hud.lua sets these after every character change
local BAR_RED, BAR_GREEN = Color3.fromRGB(255, 0, 0), Color3.fromRGB(102, 255, 51)

-- Psych's arrows sit at y 50, or 150 up from the bottom with downscroll (the style's receptors are
-- 28.6 below their line, where the notes land)
local PSYCH_LINE_Y, PSYCH_LINE_Y_DOWN = 50 - 28.6, 720 - 150 - 28.6
local function placeLanes(line: any, lane0: number)
	if line and line.strums and line.strums[1] then
		local y = if Preferences.downscroll then PSYCH_LINE_Y_DOWN else PSYCH_LINE_Y
		line:setPosition(line.x + lane0 - line:laneCenterX(0), y)
	end
end

local Arbys = {}
Arbys.__index = Arbys

function Arbys.wants(play: any): boolean
	if play.customVersus then
		return false
	end
	return Names.clean(play.stage.id or "") == STAGE_ID
end

local function solid(parent: Instance, w: number, h: number, name: string): any
	local s = Sprite.solid(parent, Color3.new(0, 0, 0), w, h, name)
	s.scrollX, s.scrollY = 0, 0
	return s
end

function Arbys.new(play: any): any
	local self = setmetatable({}, Arbys) :: any
	self.play = play
	play.psychCombo = true -- no "000" popup when the combo breaks (Psych shows none)
	self.stage = play.stage
	self.clock = play.clock
	self.tweens = {}
	self.screen = Camera.new() -- Psych's camOther: no zoom, no scroll
	local hud = play.hudLayer

	-- the world goes black behind the characters ("confused", on the game camera)
	local confused = Sprite.solid(play.gameLayer, Color3.new(0, 0, 0), 4000, 2000, "ArbysConfused")
	confused.x, confused.y = -800, -600
	-- (it is a Lua text object made into a black box: those don't move with the camera, so it
	-- covers the whole screen wherever the camera looks, as the mod's video shows)
	confused.scrollX, confused.scrollY = 0, 0
	confused.zIndex = 150
	self.confused = confused

	-- Cut.lua's intro, over its own black screen ("ok")
	self.ok = solid(hud, GAME_W, GAME_H, "ArbysCutBlack")
	self.ok.zIndex = 3000
	local function cutSprite(name: string, x: number, y: number, fps: number, looped: boolean, prefix: string): any?
		if not Assets.hasData("Atlases", CUT .. name) then
			return nil
		end
		local s = Sprite.atlas(hud, CUT .. name, "")
		s:addByPrefix("thing", prefix, fps, looped)
		s:play("thing", true)
		s.x, s.y = x, y
		s.scrollX, s.scrollY = 0, 0
		s.zIndex = 3001
		return s
	end
	self.first = cutSprite("first", 100, 0, 10, false, "anim")
	self.second = cutSprite("second", -350, 0, 10, false, "anim")
	self.third = cutSprite("third", -950, -175, 4, true, "f")
	if self.third then
		-- scaleObject('third', 1.6, 1.6): its hitbox updated, so its corner stays put
		self.third.scaleX, self.third.scaleY = 1.6, 1.6
		self.third:updateHitbox()
	end
	local eye = Sprite.image(hud, CUT .. "eye", Color3.new(0, 0, 0), Vector2.new(155, 135))
	eye.x, eye.y = 25, 255
	eye.scaleX, eye.scaleY = 1.05, 1.05
	eye:updateHitbox()
	eye.scrollX, eye.scrollY = 0, 0
	eye.zIndex = 3002
	self.eye = eye
	local logo = Sprite.image(hud, "shared/arbys/logo", Color3.new(0, 0, 0), Vector2.new(955, 298))
	-- screenCenter, then 125 to the right
	logo.x, logo.y = (GAME_W - logo.width) / 2 + 125, (GAME_H - logo.height) / 2
	logo.scrollX, logo.scrollY = 0, 0
	logo.zIndex = 3003
	self.logo = logo

	-- the black screens on camOther: "shitcam" (BlackOut) and "bgBlack" (blackbg)
	self.shitcam = solid(hud, GAME_W, GAME_H, "ArbysBlackOut")
	self.shitcam.zIndex = 3100
	self.bgBlack = solid(hud, GAME_W, GAME_H, "ArbysBgBlack")
	self.bgBlack.zIndex = 3101

	-- the dark Lord X face, drawn on the HUD in the middle of the screen during his part
	if Assets.hasData("Atlases", LORDX_SHEET) then
		local s = Sprite.atlas(hud, LORDX_SHEET, "")
		for name, a in LORDX_ANIMS do
			if a.indices then
				s:addByIndices(name, a.prefix, a.indices, "", 24, false)
			else
				s:addByPrefix(name, a.prefix, 24, false)
			end
		end
		s.scaleX, s.scaleY = LORDX_SCALE, LORDX_SCALE
		s:play("idle", true)
		s:updateHitbox()
		self.lordXW, self.lordXH = s.width, s.height
		s.scrollX, s.scrollY = 0, 0
		-- under the arrows, like the dad group on camHUD
		s.zIndex = 1
		self.lordX = s
	end
	return self
end

function Arbys:prefetch()
	for _, n in { "first", "second", "third" } do
		Assets.prefetch("Atlases", CUT .. n)
	end
	Assets.prefetch("Atlases", LORDX_SHEET)
end

function Arbys:tween(object: any, props: { [string]: number }, duration: number, ease: any?, onComplete: any?)
	local h = self.clock:tweenProps(object, props, duration, ease or Ease.linear, onComplete)
	table.insert(self.tweens, h)
	return h
end

-- a character group's colour from black to white or back, as doTweenColor on boyfriendGroup or
-- dadGroup: it goes to whoever stands in the slot while it runs, and stops once it is done
function Arbys:tweenGrey(slot: string, from: number, to: number, duration: number)
	local g = { box = { v = from }, done = false }
	self.greys[slot] = g
	self:tween(g.box, { v = to }, duration, Ease.linear, function()
		g.done = true
	end)
end

-- a character the script brings back: Psych makes a new one, white and shown
function Arbys:freshCharacter(slot: string)
	local c = self.stage:getCharacter(slot)
	if c then
		c.color = Color3.new(1, 1, 1)
		c.visible = true
	end
	self.greys[slot] = nil
end

function Arbys:darkenBoy()
	local boy = self.stage:getCharacter("boy")
	if boy then
		-- (the stage asks for an adjustColor shader at brightness -75, but in the mod's gameplay
		-- video the Boy keeps his full colours, so he isn't darkened here)
		boy.shaderTint = nil
	end
end

-- the song starts over (or for the first time)
function Arbys:reset()
	for _, h in self.tweens do
		h:cancel()
	end
	table.clear(self.tweens)
	self.greys = {}
	local play = self.play
	self.lastBeat = nil :: number?
	self.toggle = false
	self.pers = false
	self.camZooming = false
	self.targetZoom = play.stageZoom or 0.52
	self.lordXHold = 0
	self.lordXSinging = false
	self.confused.alpha = 0
	self.confused.visible = true
	self.ok.visible, self.ok.alpha = true, 1
	for _, s in { self.first, self.second, self.third } do
		if s then
			s.visible = false
		end
	end
	-- thirdremove(): the face, the eye and the logo start hidden
	self.eye.visible, self.eye.alpha = false, 0
	self.logo.visible, self.logo.alpha = false, 0
	self.shitcam.visible = false
	self.bgBlack.visible, self.bgBlack.alpha = true, 0
	if self.lordX then
		self.lordX.visible = false
	end
	if play.hud then
		play.hud.barAlpha = 1
		play.hud.scoreTextAlpha = 1
	end
	-- (the arrows aren't made yet the first time: placeArrows runs again once they are)
	self:placeArrows()
	self.arrowsPlaced = play.playerStrumline ~= nil
	if play.opponentStrumline then
		play.opponentStrumline.hidden = false
	end
	self:setBarColors(BAR_RED, BAR_GREEN)
	-- scripts/ghostTap.Lua: no ghost tapping on Hard
	play.noGhostTapping = (play.difficulty or "hard") == "hard"
	self:darkenBoy()
end

-- Psych's dance: Lord X's face goes back to idle a moment after singing, and bops every 2 beats
function Arbys:lordXSing(direction: number)
	local s = self.lordX
	if not s or not self.pers then
		return
	end
	s:play(SING[direction % 4 + 1], true)
	self.lordXSinging = true
	self.lordXHold = 0
end

function Arbys:songEvent(e: any)
	local play = self.play
	local kind = e.kind
	local v = e.value
	if kind == "ArbysZoom" then
		-- InstantZoom.lua: the zoom jumps there and becomes the default
		local z = tonumber(type(v) == "table" and v.zoom or v) or 0.52
		self.targetZoom = z
		play.currentCameraZoom = z
		return
	elseif kind == "ArbysSectionZoom" then
		local focus = tonumber(type(v) == "table" and v.focus or v) or 1
		self.targetZoom = SECTION_ZOOM[focus] or self.targetZoom
		return
	elseif kind ~= "ArbysEvent" then
		return
	end
	local what = if type(v) == "table" then v.kind else v
	local flashing = Preferences.flashingLights ~= false
	-- Cut.lua
	if what == "first" and self.first then
		self.first.visible = true
		self.first:play("thing", true)
	elseif what == "firstremove" and self.first then
		self.first.visible = false
	elseif what == "second" and self.second then
		self.second.visible = true
		self.second:play("thing", true)
	elseif what == "secondremove" and self.second then
		self.second.visible = false
	elseif what == "third" then
		if self.third then
			self.third.visible = true
			self.third:play("thing", true)
		end
		self.eye.visible = true
	elseif what == "startTween" then
		self.logo.visible = false -- (thirdremove hid it; the tween fades its alpha only)
		self:tween(self.eye, { alpha = 1 }, 1.8)
		self:tween(self.logo, { alpha = 1 }, 1.8)
	elseif what == "eye0" then
		if flashing then
			if self.third then
				self.third.visible = false
			end
			self.eye.visible = false
			self.logo.visible = false
		end
	elseif what == "eye1" then
		if flashing then
			self.logo.visible = true
			self.eye.visible = true
		end
	elseif what == "endcut" then
		for _, s in { self.first, self.third, self.eye, self.ok, self.logo } do
			if s then
				s.visible = false
			end
		end
	-- stages/LORDX.lua
	elseif what == "blackbg" then
		self.bgBlack.alpha = 1
	elseif what == "boom" then
		play.health = 0.1
	elseif what == "idea" then
		self:tween(self.confused, { alpha = 1 }, 0.15 * 4)
		self:tweenGrey("boy", 1, 0, 0.15 * 4)
		self:tweenGrey("dad", 1, 0, 0.15 * 4)
	elseif what == "changeshit" then
		self:changeCharacter("dad", "mrpoop-dark-arbys")
		self:changeCharacter("boy", "boy-dark-arbys")
		-- the new ones were black too (they sat in the groups the colour tween went over)
		self:tweenGrey("boy", 0, 1, 0.15 * 2)
		self:tweenGrey("dad", 0, 1, 0.15)
	elseif what == "BlackOut" then
		self.shitcam.visible = true
	elseif what == "persChange" then
		self.toggle = true
		self.pers = true
		self:changeCharacter("dad", "lordx-dark-arbys")
		local dad = self.stage:getCharacter("dad")
		if dad then
			-- (the face is drawn on the HUD instead)
			dad.visible = false
			-- Psych's camera still looks at him: his middle on the HUD (140 + 360, -7 + 360), 150
			-- right and 100 up, with the stage's opponent camera and his camera_position added
			dad.cameraFocusX, dad.cameraFocusY = 750, 73
			dad:focusSet()
		end
		if self.lordX then
			self.lordX.visible = true
			self.lordX:play("idle", true)
			self.lordXSinging = false
		end
		self.shitcam.visible = false
		play.camHUD.zoom = 0.9
		-- removeHud()
		if play.hud then
			play.hud.barAlpha = 0
			play.hud.scoreTextAlpha = 0
		end
		play.opponentStrumline.hidden = true
		if not play.middlescrolled then
			placeLanes(play.playerStrumline, PERS_LANE0)
		end
		local boy = self.stage:getCharacter("boy")
		if boy then
			boy.visible = false
		end
	elseif what == "persEnd" then
		self.pers = false
		self.bgBlack.alpha = 0
		self.confused.visible = false
		if self.lordX then
			self.lordX.visible = false
		end
		-- addHud(): the bar, the icons and the score come back (the opponent's arrows stay where
		-- removeHud moved them: off the screen)
		if play.hud then
			play.hud.barAlpha = 1
			play.hud.scoreTextAlpha = 1
		end
		self:changeCharacter("dad", "mrpoop-arbys")
		self:changeCharacter("boy", "boy-arbys")
		self:freshCharacter("dad")
		self:freshCharacter("boy")
		-- InstantFocus 1 and InstantZoom 0.62, and half a second later the camera goes back to normal
		play:handleEvent({ kind = "FocusCamera", value = { char = 1, ease = "INSTANT" } })
		self.targetZoom = 0.62
		play.currentCameraZoom = 0.62
	end
	self:darkenBoy()
end

function Arbys:changeCharacter(slot: string, charId: string)
	self.play:handleEvent({
		kind = "Change Character",
		value = { target = slot, char = charId },
	})
	self:setBarColors(BAR_RED, BAR_GREEN)
end

-- hud.lua: the arrows' spots at the start (not with middlescroll, which keeps the game's own)
function Arbys:placeArrows()
	local play = self.play
	-- hud.lua moves the rating and combo group to (80, -200), or (500, 0) with middlescroll: these
	-- put the port's pop-ups where Psych draws them (its rating's corner at 448 - 40 and 360 - its
	-- height / 2 - 60, then moved by the group)
	-- hud.lua: the health bar 15 lower (the icons stay where they were) and the score a little
	-- lower and to the right (measured against the mod's gameplay video)
	local hud = play.hud
	-- (with downscroll hud.lua takes the 15 back off, so only the score moves, 10 up)
	if hud and not hud.arbysMoved and hud.barY < 360 then
		hud.arbysMoved = true
		hud.scoreY -= 10
	elseif hud and not hud.arbysMoved then
		hud.arbysMoved = true
		hud.healthBarBG.y += 15
		hud.barY += 15
		hud.iconOffsetY = -15
		hud.scoreX += 5
		hud.scoreY += 14
	end
	if play.hud then
		if play.middlescrolled then
			play.hud.popupOffsetX, play.hud.popupOffsetY = 442, 36
		else
			play.hud.popupOffsetX, play.hud.popupOffsetY = 22, -164
		end
	end
	if play.middlescrolled then
		return
	end
	placeLanes(play.playerStrumline, PLAYER_LANE0)
	placeLanes(play.opponentStrumline, OPPONENT_LANE0)
end

function Arbys:setBarColors(left: Color3, right: Color3)
	local hud = self.play.hud
	if hud and hud.red and hud.green then
		hud.red.BackgroundColor3 = left
		hud.green.BackgroundColor3 = right
	end
end

function Arbys:beatHit(beat: number)
	local play = self.play
	-- onBeatHit: Add Camera Zoom 0 / 0.023 every beat once the Lord X part has started
	if self.toggle and Preferences.zoomCamera then
		play.camHUD.zoom += 0.023
	end
	local s = self.lordX
	if s and self.pers and not self.lordXSinging and beat % 2 == 0 then
		s:play("idle", true)
	end
end

function Arbys:onTime(beat: number, _step: number)
	local last = self.lastBeat
	if last == nil or beat < last or beat - last > 4 then
		last = beat - 1
	end
	for b = last + 1, beat do
		self.lastBeat = b
		if b >= 0 then
			self:beatHit(b)
		end
	end
	self.lastBeat = beat
end

-- Psych turns the camera's zooming on when the opponent first sings
function Arbys:opponentNoteHit(n: any)
	self.camZooming = true
	local kind = n.noteData and n.noteData.kind
	if kind ~= "noanim" then
		self:lordXSing(n.direction or 0)
	end
end

function Arbys:playerNoteHit(_n: any) end
function Arbys:playerNoteMiss(_n: any) end

function Arbys:update(dt: number, _songPos: number)
	local play = self.play
	if not self.arrowsPlaced and play.playerStrumline then
		self:placeArrows()
		self.arrowsPlaced = true
	end
	-- the camera's speed (stage camera_speed 2.5)
	if play.camGame.followLerp > 0 and play.camGame.followLerp < 0.05 then
		play.camGame.followLerp = FOLLOW_LERP
	end
	-- the zoom eases to the camera's zoom (toggles for cams.lua) once zooming is on
	if self.camZooming then
		local k = math.exp(-dt * 3.125)
		play.currentCameraZoom = self.targetZoom + (play.currentCameraZoom - self.targetZoom) * k
	end
	for slot, g in self.greys do
		local c = self.stage:getCharacter(slot)
		local v = g.box.v
		if c then
			c.color = Color3.new(v, v, v)
		end
		if g.done then
			self.greys[slot] = nil
		end
	end
	for _, s in { self.first, self.second, self.third } do
		if s and s.visible then
			s:update(dt)
		end
	end
	local s = self.lordX
	if s and self.pers then
		s:update(dt)
		if self.lordXSinging then
			self.lordXHold += dt
			local stepMs = 60000 / 145 / 4
			local Conductor = require(Funkin.Engine.Conductor) :: any
			if Conductor.instance and Conductor.instance.stepLengthMs then
				stepMs = Conductor.instance:stepLengthMs()
			end
			if self.lordXHold >= stepMs * 0.0011 * 4 then
				self.lordXSinging = false
				self.lordXHold = 0
				s:play("idle", true)
			end
		end
	end
end

-- the face's spot: Psych centres the whole dad group on the HUD, and that group still holds every
-- dad the song loaded (Mr Poop and his dark version too, see-through). Mr Poop is the widest
-- and tallest (846 x 888 at 1.3, from -150, 20 in the group), so the group's corner lands at
-- (1280 - 1099.8) / 2, (720 - 1154.4) / 2 (the group's own corner, not its widest member's), and
-- Lord X (at 50, 210 in it) at 140.1, -7.2: a little
-- left and up of the middle, as the mod's video shows. Each animation's offset replaces the
-- hitbox's own, as Psych's playAnim does
local LORDX_X, LORDX_Y = (1280 - 846 * 1.3) / 2 + 50, (720 - 888 * 1.3) / 2 + 210
function Arbys:placeLordX()
	local s = self.lordX
	if not s then
		return
	end
	local a = LORDX_ANIMS[s:getCurrentAnimation() or "idle"] or LORDX_ANIMS.idle
	s.x, s.y = LORDX_X, LORDX_Y
	s.offsetX, s.offsetY = a.offsets[1], a.offsets[2]
end

function Arbys:render(camera: any)
	self.confused:render(camera)
	self.confused.gui.Visible = self.confused.visible and self.confused.alpha > 0
end

function Arbys:renderHud(camera: any)
	local play = self.play
	if self.lordX then
		if self.pers then
			self:placeLordX()
		end
		self.lordX:render(camera)
		self.lordX.gui.Visible = self.lordX.visible == true and self.pers
	end
	local screen = self.screen
	for _, s in { self.ok, self.first, self.second, self.third, self.eye, self.logo, self.shitcam, self.bgBlack } do
		if s then
			s:render(screen)
			s.gui.Visible = s.visible ~= false and s.alpha > 0
		end
	end
	-- hud.lua: the score reads "Score:" and the number once a note is hit or missed
	if play.hud and play.hud.scoreText and (play.songScore or 0) ~= 0 then
		play.hud.scoreText.Text = "Score:" .. tostring(math.floor((play.songScore or 0) + 0.5))
	end
end

function Arbys:setVisible(on: boolean)
	for _, s in { self.confused, self.ok, self.first, self.second, self.third, self.eye, self.logo, self.shitcam, self.bgBlack, self.lordX } do
		if s and s.gui then
			s.gui.Visible = on and s.visible ~= false and s.alpha > 0
		end
	end
end

function Arbys:destroy()
	for _, h in self.tweens do
		h:cancel()
	end
	table.clear(self.tweens)
	for _, s in { self.confused, self.ok, self.first, self.second, self.third, self.eye, self.logo, self.shitcam, self.bgBlack, self.lordX } do
		if s then
			s:destroy()
		end
	end
end

return Arbys
