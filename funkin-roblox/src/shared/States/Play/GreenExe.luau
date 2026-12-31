--!strict
-- green exe (a Codename Engine modpack; Stephano asked for two of its songs: Green Sun and Green Sun (Luis
-- Mix)). tools/gexe_convert.py turns its charts, characters and stages into the port's; the bits of its
-- engine and scripts the two songs use are rewritten here by hand:
--
--   songs/<song>/scripts/cameraTest.hx   the camera glides (quintInOut, 4 beats) to a character's camera
--                                        spot on "Camera Movement" (at the event's own time, as the mod's
--                                        video shows), and leans 15 toward the way that character sings
--   songs/<song>/scripts/Change Stage.hx greensunretro -> green sun (Green Sun only), its zoom
--   data/events/Bad Apple Event...hx     characters, stage, arrows turn one colour (silhouettes): black is
--                                        the picture tinted black, other colours draw a white copy of the
--                                        character (built as <id>-silhouette) tinted, faded in on top
--   data/events/Hide Strumline and HUD   camHUD's alpha and one strum line's alpha
--   the engine's own events              Camera Zoom (tweens defaultCamZoom), Camera Modulo Change (the
--                                        bop's beat and strength), Camera Flash, Scroll Speed Change,
--                                        Camera Position (the end: the camera goes far away)
--   the girl's hidden strum line         she sings its notes (GirlSing events)
--   Codename's HUD                       "Accuracy:x% - S", "Misses:x", "Score:x" under the bar, in VCR
--                                        16, the bar in the two characters' colours, arrows at a quarter
--                                        and three quarters of the screen
-- Change Character and Play Animation are the port's own events.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local BitmapText = require(Funkin.Engine.BitmapText)
local Camera = require(Funkin.Engine.Camera)
local Clock = require(Funkin.Engine.Clock)
local Preferences = require(Funkin.Engine.Preferences)
local Character = require(script.Parent.Character)

local Ease = Clock.Ease :: any

local GAME_W, GAME_H = 1280, 720
local STAGE_ID = "greenSunGexe"
local SLOT_OF_LINE = { [0] = "dad", [1] = "boy", [2] = "girl" }
local SING = { "singLEFT", "singDOWN", "singUP", "singRIGHT" }
local MOVE_AMOUNT = 15
-- Codename's strum lines: centred at a quarter and three quarters of the screen, 50 down
local OPP_LANE0, PLAYER_LANE0, STRUM_Y = 0.25 * GAME_W - 168, 0.75 * GAME_W - 168, 50
-- Codename's ComboRating list
local RANKS = {
	{ 0, "F", Color3.fromRGB(255, 68, 68) },
	{ 0.5, "E", Color3.fromRGB(255, 136, 68) },
	{ 0.7, "D", Color3.fromRGB(255, 170, 68) },
	{ 0.8, "C", Color3.fromRGB(255, 255, 68) },
	{ 0.85, "B", Color3.fromRGB(170, 255, 68) },
	{ 0.9, "A", Color3.fromRGB(136, 255, 68) },
	{ 0.95, "S", Color3.fromRGB(68, 255, 255) },
	{ 1, "S++", Color3.fromRGB(68, 255, 255) },
}
local WEIGHT = { sick = 1, good = 0.75, bad = 0.45, meh = 0.25, shit = 0.25 }

local GreenExe = {}
GreenExe.__index = GreenExe

function GreenExe.wants(play: any): boolean
	return play.stage ~= nil and play.stage.id == STAGE_ID and not play.customVersus
end

local function argb(n: number): Color3
	n = n % 4294967296
	return Color3.fromRGB(math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
end

local function hex(s: string?): Color3
	local h = string.gsub(s or "#FFFFFF", "#", "")
	local n = tonumber(h, 16) or 0xFFFFFF
	return Color3.fromRGB(math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
end

local function easeOf(name: string?, dir: string?): any
	local n = string.lower(name or "linear")
	if n == "linear" or n == "" then
		return Ease.linear
	end
	if n == "circ" or n == "sine" or n == "quint" or n == "quad" or n == "cube" or n == "quart" or n == "expo" then
		return Ease[n .. (dir or "In")] or Ease.linear
	end
	return Ease[name or ""] or Ease.linear
end

local function charData(id: string): any
	return Assets.getData("CharacterData/" .. id)
end

local function label(name: string, align: Enum.TextXAlignment): any
	local t = BitmapText.label("vcr")
	t.Name = name
	t.TextSize = 16
	t.TextColor3 = Color3.new(1, 1, 1)
	t.OutlineColor = Color3.new(0, 0, 0)
	t.Outline = 1
	t.TextXAlignment = align
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.ZIndex = 803
	local z = Instance.new("UIScale")
	z.Parent = t.Instance
	return { label = t, zoom = z }
end

function GreenExe.new(play: any): any
	local self = setmetatable({}, GreenExe) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.tweens = {}
	self.screen = Camera.new()
	play.psychCombo = true -- (no "000" when a combo breaks, as in Codename)
	self.stageData = Assets.getData("Stages/" .. STAGE_ID) or {}
	-- Camera Flash on camGame: over the characters, under the HUD
	local flash = Sprite.solid(play.gameLayer, Color3.new(0, 0, 0), GAME_W, GAME_H, "GexeFlash")
	flash.scrollX, flash.scrollY = 0, 0
	flash.zIndex = 5000
	flash.alpha = 0
	self.flash = flash
	-- the texts under the health bar
	local hud = play.hudLayer
	self.accText = label("GexeAccuracy", Enum.TextXAlignment.Left)
	self.rankText = label("GexeRank", Enum.TextXAlignment.Left)
	self.missText = label("GexeMisses", Enum.TextXAlignment.Center)
	self.scoreText = label("GexeScore", Enum.TextXAlignment.Right)
	for _, t in { self.accText, self.rankText, self.missText, self.scoreText } do
		t.label.Parent = hud
	end
	self.silhouettes = {}
	self:reset()
	return self
end

function GreenExe:prefetch() end

function GreenExe:tween(object: any, props: { [string]: number }, duration: number, ease: any?)
	local h = self.clock:tweenProps(object, props, math.max(duration, 0.0001), ease or Ease.linear)
	table.insert(self.tweens, h)
	return h
end

local function findProp(stage: any, name: string): any?
	for _, p in stage.props do
		if p.propName == name then
			return p
		end
	end
	return nil
end

-- the stage set (retro or sun) shown, with each picture's own alpha
function GreenExe:showSet(set: string)
	self.set = set
	for _, d in self.stageData.props or {} do
		local p = findProp(self.stage, d.name)
		if p then
			local mine = string.sub(d.name, 1, #set + 1) == set .. "_"
			p.alpha = if mine then (d.gexeAlpha or 1) else 0
			p.visible = mine
			-- the stage file's zoomfactor (the vignette has 0: it never zooms with the camera)
			p.zoomFactor = d.gexeZoomFactor
		end
	end
end

function GreenExe:stepLen(): number
	local Conductor = require(Funkin.Engine.Conductor) :: any
	return if Conductor.instance then Conductor.instance:stepLengthMs() / 1000 else 0.1
end

function GreenExe:reset()
	for _, h in self.tweens do
		h:cancel()
	end
	table.clear(self.tweens)
	local play = self.play
	self:showSet("retro")
	local girl = self.stage:getCharacter("girl")
	if girl then
		girl.visible = true
	end
	self.targetZoom = { z = self.stageData.cameraZoom or 0.6 }
	play.currentCameraZoom = self.targetZoom.z
	-- Codename's camera bop: every 4 beats, 0.015 (the HUD 0.03)
	self.bopEvery, self.bopStrength = 4, 1
	play.cameraZoomRate = 4
	self.camTarget = 0
	self.follow = { x = 0, y = 0 }
	self.lean = { x = 0, y = 0 }
	self.cameraAway = false
	local p = self:cameraSpot(0)
	self.follow.x, self.follow.y = p[1], p[2]
	play.camGame:follow(p[1], p[2], 1)
	if play.camGame.snapToTarget then
		play.camGame:snapToTarget()
	end
	self.scroll = { v = 0 }
	self.flashState = { a = 0 }
	self.flashColor = Color3.new(0, 0, 0)
	self.hudFade = { a = 1 }
	self.strumFade = { [0] = { a = 1 }, [1] = { a = 1 } }
	-- Bad Apple: how far each part has gone to its colour (0 = itself)
	self.tint = {}
	for _, k in { "boy", "dad", "girl", "bg", "playerStatic", "playerNotes", "oppStatic", "oppNotes", "icons" } do
		self.tint[k] = { s = 0, color = Color3.new(0, 0, 0) }
	end
	for slot in self.silhouettes do
		self:setSilhouette(slot, nil)
	end
	self.weighted, self.judged, self.misses = 0, 0, 0
	self.girlHold = 0
	self:applyBarColors()
end

-- a character's camera spot (Codename's getCameraPosition, worked out by the converter)
function GreenExe:cameraSpot(line: number): { number }
	local c = self.stage:getCharacter(SLOT_OF_LINE[line] or "dad")
	local d = c and charData(c.charId)
	local p = d and d.gexeCamera
	if p then
		return { p[1], p[2] }
	end
	return { GAME_W / 2, GAME_H / 2 }
end

function GreenExe:applyBarColors()
	local hud = self.play.hud
	if not hud then
		return
	end
	local dad, boy = self.stage:getCharacter("dad"), self.stage:getCharacter("boy")
	local dd, bd = dad and charData(dad.charId), boy and charData(boy.charId)
	if hud.red then
		hud.red.BackgroundColor3 = hex(dd and dd.gexeColor or "#FF0000")
	end
	if hud.green then
		hud.green.BackgroundColor3 = hex(bd and bd.gexeColor or "#66FF33")
	end
end

-- the white copy of a character for a coloured silhouette (nil: none)
function GreenExe:setSilhouette(slot: string, color: Color3?)
	local old = self.silhouettes[slot]
	local base = self.stage:getCharacter(slot)
	if color == nil or not base then
		if old and old.sil then
			old.sil:destroy()
		end
		self.silhouettes[slot] = nil
		return
	end
	if old and old.charId == base.charId then
		return
	end
	if old and old.sil then
		old.sil:destroy()
	end
	local d = charData(base.charId .. "-silhouette")
	if not d then
		self.silhouettes[slot] = nil
		return
	end
	local ok, sil = pcall(Character.new, self.play.gameLayer, base.charId .. "-silhouette", slot)
	self.silhouettes[slot] = { charId = base.charId, sil = if ok then sil else nil }
end

function GreenExe:badApple(p: { any })
	local time = tonumber(p[1]) or 0
	local revert = p[2] == true
	local ease = easeOf(tostring(p[11] or "linear"), if p[12] == "inout" then "InOut" elseif p[12] == "out" then "Out" else "In")
	local function go(key: string, color: Color3?, s: number)
		local t = self.tint[key]
		if color then
			t.color = color
		end
		self:tween(t, { s = s }, time, ease)
	end
	if revert then
		for k in self.tint do
			go(k, nil, 0)
		end
		return
	end
	local ign = function(i: number): boolean
		return p[i] == true
	end
	if not ign(14) then
		go("boy", argb(p[3]), 1)
	end
	if not ign(13) then
		go("dad", argb(p[4]), 1)
	end
	if not ign(15) then
		go("girl", argb(p[5]), 1)
	end
	if not ign(16) then
		go("icons", Color3.new(0, 0, 0), 1)
	end
	if not ign(17) then
		go("bg", argb(p[6]), 1)
	end
	if not ign(18) then
		go("playerStatic", argb(p[7]), 1)
	end
	if not ign(19) then
		go("playerNotes", argb(p[8]), 1)
	end
	if not ign(20) then
		go("oppStatic", argb(p[9]), 1)
	end
	if not ign(21) then
		go("oppNotes", argb(p[10]), 1)
	end
end

function GreenExe:songEvent(e: any)
	local play = self.play
	if e.kind == "Change Character" then
		self:applyBarColors()
		return
	end
	if e.kind ~= "GexeEvent" then
		return
	end
	local v = e.value or {}
	local name, p = v.name, v.p or {}
	if name == "Camera Movement" then
		local who = tonumber(p[1]) or 0
		local spot = self:cameraSpot(who)
		local Conductor = require(Funkin.Engine.Conductor) :: any
		-- moveSpeed: 4 beats of the first tempo
		local moveSpeed = 4 * 60 / 140
		if self.moveTween then
			self.moveTween:cancel()
		end
		self.moveTween = self:tween(self.follow, { x = spot[1], y = spot[2] }, moveSpeed, Ease.quintInOut)
		if self.targetTimer then
			self.targetTimer:cancel()
		end
		self.targetTimer = self.clock:wait(moveSpeed / 2, function()
			self.camTarget = who
		end)
		local _ = Conductor
	elseif name == "Camera Zoom" then
		if p[3] == "camGame" or p[3] == nil then
			-- Codename: value x (1 for "direct", else the song's first stage's zoom), and with the 8th
			-- parameter on, x the camera's zoom right now
			local z = tonumber(p[2]) or self.targetZoom.z
			if p[7] ~= "direct" then
				z *= self.stageData.cameraZoom or 1
			end
			if p[8] == true then
				z *= self.play.currentCameraZoom
			end
			if p[1] then
				self:tween(self.targetZoom, { z = z }, (tonumber(p[4]) or 4) * self:stepLen(), easeOf(p[5], p[6]))
			else
				self.targetZoom.z = z
			end
		end
	elseif name == "Camera Modulo Change" then
		local every = tonumber(p[1]) or 4
		if p[3] == "MEASURE" then
			every *= 4
		end
		self.bopEvery, self.bopStrength = every, tonumber(p[2]) or 1
		play.cameraZoomRate = every
	elseif name == "Camera Flash" then
		if Preferences.flashingLights ~= false then
			self.flashColor = argb(tonumber(p[2]) or 0)
			local dur = (tonumber(p[3]) or 4) * self:stepLen()
			if p[1] == true then
				self.flashState.a = 0
				self:tween(self.flashState, { a = 1 }, dur)
			else
				self.flashState.a = 1
				self:tween(self.flashState, { a = 0 }, dur)
			end
		end
	elseif name == "Bad Apple Event If It Was Good" then
		self:badApple(p)
	elseif name == "Hide Strumline and HUD" then
		self:tween(self.hudFade, { a = tonumber(p[2]) or 1 }, tonumber(p[1]) or 0, easeOf(tostring(p[3])))
		local line = tonumber(p[4]) or 0
		if self.strumFade[line] then
			self:tween(self.strumFade[line], { a = tonumber(p[6]) or 1 }, tonumber(p[5]) or 0)
		end
	elseif name == "Change Stage" then
		if p[1] == "green sun" then
			self:showSet("sun")
			self.targetZoom.z = self.stageData.gexeSunZoom or self.targetZoom.z
			-- the user asked for Girl to be gone in the sun part
			local girl = self.stage:getCharacter("girl")
			if girl then
				girl.visible = false
			end
		end
	elseif name == "Scroll Speed Change" then
		-- [tween, speed, steps, ease, direction, multiply]
		local speed = tonumber(p[2]) or 1
		if p[1] == true then
			self:tween(self.scroll, { v = speed }, (tonumber(p[3]) or 4) * self:stepLen(), easeOf(p[4], p[5]))
		else
			self.scroll.v = speed
		end
	elseif name == "Camera Bop" then
		-- one bop of the given zoom (the HUD twice as much)
		local amount = tonumber(p[1]) or 0.015
		play.cameraBopMultiplier = (play.cameraBopMultiplier or 1) + amount / math.max(play.currentCameraZoom, 0.01)
		play.camHUD.zoom += amount * 2 * (play.viewScale or 1)
	elseif name == "Camera Position" then
		-- the song's end: the camera flies off to nothing
		self.cameraAway = true
		if self.moveTween then
			self.moveTween:cancel()
		end
		self.follow.x, self.follow.y = tonumber(p[1]) or 0, tonumber(p[2]) or 0
	elseif name == "GirlSing" then
		local girl = self.stage:getCharacter("girl")
		local d = (tonumber(v.d) or 0) + 1
		if girl and girl.hasAnimation and girl:hasAnimation(SING[d]) then
			girl:playAnimation(SING[d], true)
			girl.holdTimer = 0
		end
	end
end

function GreenExe:onTime(_beat: number, _step: number) end

function GreenExe:opponentNoteHit(_n: any) end

function GreenExe:playerNoteHit(n: any)
	local j = n.judgement
	local r = if type(j) == "table" then j.rating else j
	self.weighted += WEIGHT[r or "sick"] or 0
	self.judged += 1
end

function GreenExe:playerNoteMiss(_n: any)
	self.misses += 1
	self.judged += 1
end

function GreenExe:placeArrows()
	local play = self.play
	if play.middlescrolled then
		return
	end
	for _, pair in { { play.opponentStrumline, OPP_LANE0 }, { play.playerStrumline, PLAYER_LANE0 } } do
		local line, x0 = pair[1], pair[2]
		if line then
			local y = if line.downscroll then GAME_H - 150 - STRUM_Y else STRUM_Y
			line:setPosition(line.x + (x0 + 56) - line:laneCenterX(0), y)
		end
	end
end

function GreenExe:update(dt: number, _songPos: number)
	local play = self.play
	if not self.arrowsPlaced and play.playerStrumline and play.opponentStrumline then
		self:placeArrows()
		self.arrowsPlaced = true
	end
	-- cameraTest.hx: the glide plus the lean toward the way the followed character sings
	local c = self.stage:getCharacter(SLOT_OF_LINE[self.camTarget] or "dad")
	local tx, ty = 0, 0
	local anim = c and c.curName or ""
	if anim == "singLEFT" or anim == "singLEFT-alt" then
		tx = -MOVE_AMOUNT
	elseif anim == "singDOWN" or anim == "singDOWN-alt" then
		ty = MOVE_AMOUNT
	elseif anim == "singUP" or anim == "singUP-alt" then
		ty = -MOVE_AMOUNT
	elseif anim == "singRIGHT" or anim == "singRIGHT-alt" then
		tx = MOVE_AMOUNT
	end
	local k = 1 - (1 - 0.04) ^ (dt * 60)
	self.lean.x += (tx - self.lean.x) * k
	self.lean.y += (ty - self.lean.y) * k
	play.camGame:follow(self.follow.x + self.lean.x, self.follow.y + self.lean.y, 1)
	-- the zoom eases to defaultCamZoom (lerp 0.05 a frame), the bop on top
	local kz = 1 - 0.95 ^ (dt * 60)
	play.currentCameraZoom += (self.targetZoom.z - play.currentCameraZoom) * kz
	play.cameraBopIntensity = 1 + 0.015 * self.bopStrength / math.max(play.currentCameraZoom, 0.01)
	play.hudCameraZoomIntensity = 0.03 * self.bopStrength
	-- Scroll Speed Change (starting from the chart's speed)
	if self.scroll.v == 0 and play.playerStrumline and play.playerStrumline.scrollSpeed then
		self.scroll.v = play.playerStrumline.scrollSpeed
		self.scrollApplied = self.scroll.v
	end
	if self.scroll.v > 0 and self.scroll.v ~= self.scrollApplied then
		self.scrollApplied = self.scroll.v
		for _, line in { play.playerStrumline, play.opponentStrumline } do
			if line and line.setScrollSpeed then
				line:setScrollSpeed(self.scroll.v)
			end
		end
	end
	-- the HUD's and strum lines' fades
	play.hudAlpha = self.hudFade.a
	play.opponentStrumAlpha = self.strumFade[0].a
	play.playerStrumAlpha = self.strumFade[1].a
	if play.hud then
		play.hud.scoreTextAlpha = 0
	end
	-- Bad Apple: tints
	local function mix(t: any): Color3?
		if t.s <= 0.001 then
			return nil
		end
		return Color3.new(1, 1, 1):Lerp(t.color, t.s)
	end
	for _, slot in { "boy", "dad", "girl" } do
		local t = self.tint[slot]
		local ch = self.stage:getCharacter(slot)
		local black = t.color.R + t.color.G + t.color.B < 0.01
		local wantSil = t.s > 0.001 and not black
		self:setSilhouette(slot, if wantSil then t.color else nil)
		if ch then
			ch.color = if black then mix(t) else nil
		end
	end
	local bg = mix(self.tint.bg)
	for _, prop in self.stage.props do
		prop.color = bg or Color3.new(1, 1, 1)
	end
	if play.playerStrumline then
		play.playerStrumline.strumTint = mix(self.tint.playerStatic)
		play.playerStrumline.noteTint = mix(self.tint.playerNotes)
	end
	if play.opponentStrumline then
		play.opponentStrumline.strumTint = mix(self.tint.oppStatic)
		play.opponentStrumline.noteTint = mix(self.tint.oppNotes)
	end
	if play.hud then
		local ic = mix(self.tint.icons)
		for _, icon in { play.hud.iconP1, play.hud.iconP2 } do
			if icon then
				icon.color = ic or Color3.new(1, 1, 1)
			end
		end
	end
end

function GreenExe:renderSilhouettes(camera: any)
	for slot, entry in self.silhouettes do
		local base = self.stage:getCharacter(slot)
		local sil = entry.sil
		local t = self.tint[slot]
		if base and sil and base.charId == entry.charId and base.curPart and base.curName then
			if sil.curName ~= base.curName then
				sil.canPlayOtherAnims = true
				sil:playAnimation(base.curName, true)
			end
			local part = sil.curPart
			if part then
				local frame = if base.curPart.getCurFrame then base.curPart:getCurFrame() else (base.curPart.animIndex or 1) - 1
				part:play(base.curName, true, nil, frame)
				part.paused = true
			end
			sil.x, sil.y = base.x, base.y
			sil.scrollX, sil.scrollY = base.scrollX, base.scrollY
			sil.flipX = base.flipX
			sil.alpha = base.alpha * t.s
			sil.visible = base.visible
			sil.zIndex = base.zIndex + 1
			sil.animOffsets = base.animOffsets
			sil.color = t.color
			sil:render(camera)
		elseif sil then
			for _, p in sil.parts do
				p.gui.Visible = false
			end
		end
	end
end

function GreenExe:render(camera: any)
	self:renderSilhouettes(camera)
	local f = self.flash
	f.alpha = self.flashState.a
	if f.gui then
		f.gui.BackgroundColor3 = self.flashColor
	end
	f:render(self.screen)
	f.gui.Visible = f.alpha > 0
end

local function round2(x: number): string
	local v = math.floor(x * 100 + 0.5) / 100
	local s = string.format("%.2f", v)
	s = string.gsub(s, "0+$", "")
	s = string.gsub(s, "%.$", "")
	return s
end

function GreenExe:renderHud(camera: any)
	local play = self.play
	local hud = play.hud
	if not hud or not hud.healthBarBG then
		return
	end
	local bg = hud.healthBarBG
	local x, y, w = bg.x + 50, bg.y + 30, bg.width - 100
	local z = if camera and camera.zoom then camera.zoom else 1
	local a = self.hudFade.a
	local acc = if self.judged > 0 then self.weighted / self.judged else -1
	local rank, rankColor = "N/A", Color3.new(1, 1, 1)
	if acc >= 0 then
		for _, r in RANKS do
			if acc >= r[1] then
				rank, rankColor = r[2], r[3]
			end
		end
	end
	local accStr = "Accuracy:" .. (if acc < 0 then "-%" else round2(acc * 100) .. "%") .. " - "
	self.accText.label.Text = accStr
	self.rankText.label.Text = rank
	self.rankText.label.TextColor3 = rankColor
	self.missText.label.Text = "Misses:" .. tostring(self.misses)
	self.scoreText.label.Text = "Score:" .. tostring(math.floor((play.songScore or 0) + 0.5))
	local accW = #accStr * 16 * 0.5
	for _, item in
		{
			{ self.accText, x, 0 },
			{ self.rankText, x + accW, 0 },
			{ self.missText, x, w },
			{ self.scoreText, x, w },
		}
	do
		local t, px, pw = item[1], item[2], item[3]
		Sprite.place(t.label, camera, px, y, pw, 20)
		t.label.Size = UDim2.fromScale(math.max(pw, 1) / GAME_W, 20 / GAME_H)
		t.zoom.Scale = z
		t.label.TextTransparency = 1 - a
		t.label.Visible = a > 0
	end
end

function GreenExe:setVisible(on: boolean)
	if self.flash and self.flash.gui then
		self.flash.gui.Visible = on and self.flash.alpha > 0
	end
	for _, t in { self.accText, self.rankText, self.missText, self.scoreText } do
		t.label.Visible = on
	end
end

function GreenExe:destroy()
	for _, h in self.tweens do
		h:cancel()
	end
	table.clear(self.tweens)
	for slot in self.silhouettes do
		self:setSilhouette(slot, nil)
	end
	self.flash:destroy()
	for _, t in { self.accText, self.rankText, self.missText, self.scoreText } do
		t.label:Destroy()
	end
end

return GreenExe
