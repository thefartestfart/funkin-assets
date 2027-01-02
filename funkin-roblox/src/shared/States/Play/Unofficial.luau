--!strict
-- Vs Sonic.exe Unofficial (a Psych Engine 1.0 build with its own engine changes; Stephano asked for all
-- its songs). tools/unoff_convert.py turns its charts, characters and stages into the port's, and
-- writes the camera spots, stage changes and character swaps as the port's own events. The rest of
-- the engine and scripts the songs use goes through the chart's UnoffEvent events, handled here:
--
--   Tweening Camera          camGame.targetOffset tweened to x, y (seconds, ease)
--   Set Character Offset     the engine's camera lean: the camera moves this far toward the way the
--                            character it looks at sings
--   charAlpha                a character hidden or shown by a script (held every frame)
--   singSuffix               the sing poses' suffix (Faker's transformation)
--   idleSuffix               Psych's boyfriend.idleSuffix (Triple Trouble's -knux idle)
--   FlashCamera, Flash       a flash of a colour over the game
--   Screen Shake             the game and HUD cameras shake (duration, intensity)
--   TooSlowStatic,           a burst of static over the screen (the Rerun port's own static)
--   TripleTStatic
--   Jumpscare, EXEJumpscare  the jumpscares (the Rerun port's own pictures)
--   (Yourself)               the opponent copies Boyfriend's poses until beat 191
--   Video Player             a video over the game (tools/unoff_cutscenes.py cut it into pictures; on
--                            camOther it goes over everything, else over the game under the HUD)
--   videoLoop                Hellbent's looping background video, behind the stage
--
-- The static, phantom and ring notes and the HUD come from the Rerun port (SonicExe.luau), which takes
-- these songs too. Anything else is left for the songs' own scripts, still to be rewritten.

local Funkin = script.Parent.Parent.Parent
local Clock = require(Funkin.Engine.Clock)
local Conductor = require(Funkin.Engine.Conductor)
local Preferences = require(Funkin.Engine.Preferences)
local ScreenFx = require(Funkin.Engine.ScreenFx)
local Cutscene = require(Funkin.Engine.Cutscene)
local SongScripts = require(script.Parent.UnofficialScripts)

-- a song script's call, caught: an error in one of them (a picture that didn't load, a missing
-- part) is written once to the console and the song goes on, instead of stopping the whole game
local reported: { [string]: boolean } = {}
local function safe(u: any, what: string, fn: any, ...: any)
	local ok, err = pcall(fn, u, ...)
	if not ok then
		local key = tostring(u.play and u.play.songId) .. ":" .. what
		if not reported[key] then
			reported[key] = true
			warn("[Funkin] " .. tostring(u.play and u.play.songId) .. ": its script stopped in " .. what
				.. " (the song goes on): " .. tostring(err))
		end
	end
end

local Ease = Clock.Ease :: any

local SONGS = {
	["too-slow-unofficial"] = true,
	["you-cant-run-unofficial"] = true,
	["triple-trouble-unofficial"] = true,
	["final-escape-unofficial"] = true,
	["yourself-unofficial"] = true,
	["cycles-unofficial"] = true,
	["hellbent-unofficial"] = true,
	["fate-unofficial"] = true,
	["gotta-go-unofficial"] = true,
	["godspeed-unofficial"] = true,
	["faker-unofficial"] = true,
	["black-sun-unofficial"] = true,
	["hedge-unofficial"] = true,
	["manual-blast-unofficial"] = true,
	["hollow-unofficial"] = true,
}
local SLOTS = { bf = "boy", boyfriend = "boy", dad = "dad", gf = "girl", girlfriend = "girl" }
local JUMP_KINDS = { [""] = "sonic", sonic = "sonic", tails = "tails", knuckles = "knuckles", eggman = "eggman" }

-- the songs whose bloomFlash is custom_events/bloomFlash.lua (brightness doubled), not their own shaders.lua
local STRONG_BLOOM = { ["final-escape-unofficial"] = true, ["yourself-unofficial"] = true }

local Unofficial = {}
Unofficial.__index = Unofficial

function Unofficial.wants(play: any): boolean
	return SONGS[play.songId or ""] == true and not play.customVersus
end

function Unofficial.new(play: any, exe: any?): any
	local self = setmetatable({}, Unofficial) :: any
	self.play = play
	self.exe = exe
	self.fx = ScreenFx.new(play.gameLayer, 1999990)
	self.tweens = {}
	self:reset()
	return self
end

function Unofficial:clearVideos()
	for _, v in self.videos or {} do
		v.cutscene:destroy()
	end
	self.videos = {}
end

function Unofficial:startVideo(name: string, time: number, where: string, loop: boolean)
	local play = self.play
	local layer, z = play.hudLayer, 1
	if where == "camHUD" then
		-- added to camHUD after the arrows, bar and score, so Psych draws it over them (Yourself's intro
		-- covers the whole screen)
		z = 900000
	elseif where == "camOther" then
		layer, z = play.overlayLayer, 1500000
	elseif where == "behind" then
		layer, z = play.gameLayer, 1
	end
	local c = Cutscene.new(layer, "unoff " .. name, z)
	if not c then
		return
	end
	c:setVisible(false)
	c:setTime(0)
	table.insert(self.videos, { cutscene = c, start = time, loop = loop, duration = Cutscene.duration("unoff " .. name) })
end

function Unofficial:updateVideos()
	local pos = Conductor.instance.songPosition
	for i = #self.videos, 1, -1 do
		local v = self.videos[i]
		local t = (pos - v.start) / 1000
		if v.loop and v.duration > 0 and t > 0 then
			t %= v.duration
		end
		v.cutscene:setVisible(t >= 0)
		v.cutscene:setTime(math.max(t, 0))
		if v.cutscene.finished and not v.loop then
			v.cutscene:destroy()
			table.remove(self.videos, i)
		end
	end
end

function Unofficial:reset()
	self:clearVideos()
	for _, h in self.tweens do
		if h and h.cancel then
			h:cancel()
		end
	end
	self.tweens = {}
	if self.split then
		self.split.left.visible, self.split.right.visible = false, false
		self.split = nil
	end
	self.blackScreen = nil
	self.darkOver = nil
	self.beatZoom, self.yayfun = false, false
	self.healthDamage = nil
	-- the hog note kinds (custom_notetypes/red ring.lua, glitch note.lua): the notes' speed, and each of
	-- the four lanes' glitch (seconds left and where the receptor jumped to)
	self.ringTarget, self.ringSpeed = 1, 1
	self.glitchLanes = { { hold = 0, ox = 0, oy = 0 }, { hold = 0, ox = 0, oy = 0 }, { hold = 0, ox = 0, oy = 0 }, { hold = 0, ox = 0, oy = 0 } }
	-- (only what the glitch notes moved goes back: the ring receptor's lane shift in Triple Trouble
	-- and the other scripts' lane offsets stay)
	for _, line in { self.play.playerStrumline, self.play.opponentStrumline } do
		if line then
			line:setSpeedScale(nil)
			line.blockedLanes = nil
			if self.glitchMoved then
				line.laneOffsets = nil
			end
		end
	end
	self.glitchMoved = false
	self.offset = { x = 0, y = 0 }
	self.lean = { x = 0, y = 0 }
	self.leanBy = { boy = 25, dad = 25, girl = 25 }
	self.focus = "dad"
	self.middle = false
	self.backdrops = {}
	self.alphaHold = {}
	-- the song's own script (UnofficialScripts.luau): its sprites over everything and its state
	if self.script and self.script.reset and self.over then
		safe(self, "reset", self.script.reset)
	end
	if SongScripts.common.reset and self.over then
		safe(self, "common reset", SongScripts.common.reset)
	end
	for _, sp in self.over or {} do
		sp:destroy()
	end
	for _, sp in self.under or {} do
		sp:destroy()
	end
	self.over = {}
	self.ttStatic = nil
	self.under = {}
	self.behind, self.behindBox = nil, nil
	-- the scripts' BlackGraphicGame (and camGame.alpha) and their added red sheet, over the game
	self.gameBlack = SongScripts.gameSheet(self, "UnoffGameBlack", Color3.new(0, 0, 0), 1999970)
	self.redSheet = SongScripts.gameSheet(self, "UnoffRed", Color3.new(1, 0, 0), 1999969)
	-- the shaders' brightness (bloomFlash, brightnessFlash) drawn as a white or black sheet over the game
	self.shineWhite = SongScripts.gameSheet(self, "UnoffShineWhite", Color3.new(1, 1, 1), 1999968)
	self.shineDark = SongScripts.gameSheet(self, "UnoffShineDark", Color3.new(0, 0, 0), 1999967)
	self.s = {}
	self.vxOverride = nil
	self.vxBy = nil
	self.tintBase = nil
	if self.play.hud then
		self.play.hud.scoreOverride = nil
	end
	self.play.healthGain = nil
	self.script = SongScripts[self.play.songId or ""]
	self.scriptStarted = false
	self.lastStep, self.lastBeat = nil, nil
end

function Unofficial:tween(name: string, box: any, props: { [string]: number }, secs: number, ease: any?)
	if self.tweens[name] then
		self.tweens[name]:cancel()
	end
	local from = {}
	for k in props do
		from[k] = box[k]
	end
	self.tweens[name] = self.play.clock:tween(math.max(secs, 0), 0, 1, ease, function(k)
		for key, to in props do
			box[key] = from[key] + (to - from[key]) * k
		end
	end)
end

local function nums(s: string): { number }
	local out = {}
	for n in string.gmatch(s or "", "-?%d+%.?%d*") do
		table.insert(out, tonumber(n) :: number)
	end
	return out
end

local function words(s: string): { string }
	local out = {}
	for w in string.gmatch(s or "", "[^,]+") do
		table.insert(out, (string.gsub(w, "^%s*(.-)%s*$", "%1")))
	end
	return out
end

local function hex(s: string): Color3
	s = string.gsub(s or "", "^0x", "")
	s = string.gsub(s, "^#", "")
	if #s == 8 then
		s = string.sub(s, 3)
	end
	local n = tonumber(s, 16) or 0xFFFFFF
	return Color3.fromRGB(bit32.rshift(n, 16) % 256, bit32.rshift(n, 8) % 256, n % 256)
end

function Unofficial:songEvent(e: any)
	if e.kind ~= "UnoffEvent" then
		return
	end
	local play = self.play
	local v = e.value or {}
	local name, v1, v2 = tostring(v.name or ""), tostring(v.v1 or ""), tostring(v.v2 or "")
	if self.scriptStarted then
		safe(self, "common event", SongScripts.common.event, name, v1, v2)
		if self.script and self.script.event then
			safe(self, "event", self.script.event, name, v1, v2)
		end
	end
	if name == "section" then
		self.focus = SLOTS[v1] or "dad"
		self.middle = v2 == "middle"
	elseif name == "Video Player" then
		local w = words(v1)
		if w[1] then
			self:startVideo(w[1], e.time or Conductor.instance.songPosition, w[2] or "camHUD", false)
		end
	elseif name == "videoLoop" then
		self:startVideo(v1, e.time or Conductor.instance.songPosition, "behind", true)
	elseif name == "beatZoom" then
		-- (exe/custom_events/beatZoom.lua: while on, Add Camera Zoom on every beat but the bar's first)
		self.beatZoom = not self.beatZoom
	elseif name == "bright zoom" then
		-- (the songs' shaders.lua: a short bloom flash; Roblox has no bloom on the GUI, so a faint white one)
		if Preferences.flashingLights ~= false then
			self.fx:flash(Color3.new(1, 1, 1), Conductor.instance:beatLengthMs() / 350, nil, true)
			self.fx.flashAlpha = 0.2
		end
	elseif name == "Tweening Camera" then
		local xy, how = nums(v1), words(v2)
		local secs = tonumber(how[1]) or 0
		self:tween("offset", self.offset, { x = xy[1] or 0, y = xy[2] or 0 }, secs, Ease[how[2] or "linear"])
	elseif name == "Set Character Offset" then
		local slot = SLOTS[string.lower(v1)]
		if slot then
			self.leanBy[slot] = tonumber(v2) or 0
		end
	elseif name == "charAlpha" then
		-- a script hiding or showing a character (Hellbent's and Gotta Go's player): kept every frame
		self.alphaHold[SLOTS[v1] or "boy"] = tonumber(v2) or 1
	elseif name == "singSuffix" then
		-- the sing poses get a suffix from here on (Faker's -final after he transforms)
		local c = play.stage:getCharacter(SLOTS[v1] or "dad")
		if c then
			c.singSuffix = if v2 == "" then nil else v2
		end
	elseif name == "idleSuffix" then
		local c = play.stage:getCharacter(SLOTS[v1] or "boy")
		if c then
			c.idleSuffix = v2
		end
	elseif name == "bloomFlash" or name == "brightnessFlash" then
		-- (fix10: these went through unread.) The shaders add the value to every colour: bloomFlash's
		-- brightness (the story songs' custom_events/bloomFlash.lua doubles it and raises the contrast),
		-- brightnessFlash's DropShadowShader brightness in 255ths. Here a white sheet for light, a black
		-- one for dark, tweened the same way.
		if Preferences.flashingLights == false or not self.shineWhite then
			return
		end
		local a, how = nums(v1), words(v2)
		local scale = if name == "brightnessFlash"
			then 1 / 255
			elseif STRONG_BLOOM[self.play.songId or ""] then 1
			else 0.45 -- a bloom only lifts the bright parts, so a flat white sheet stays well under it
		local from, to = (a[1] or 0) * scale, (a[2] or 0) * scale
		local white, dark = self.shineWhite, self.shineDark
		local function apply(v: number)
			white.alpha = math.clamp(v, 0, 1)
			dark.alpha = math.clamp(-v, 0, 1)
		end
		apply(from)
		if self.tweens.shine then
			self.tweens.shine:cancel()
		end
		local secs = tonumber(how[1]) or 0
		local ease = Ease[how[2] or "linear"]
		self.tweens.shine = self.play.clock:tween(math.max(secs, 0), 0, 1, ease, function(k)
			apply(from + (to - from) * k)
		end)
	elseif name == "FlashCamera" or name == "Flash" then
		if Preferences.flashingLights ~= false then
			local w = words(v1)
			self.fx:flash(hex(w[1] or "FFFFFF"), tonumber(v2) or tonumber(w[2]) or 1, nil, true)
		end
	elseif name == "Screen Shake" then
		local a, b = nums(v1), nums(v2)
		if a[1] and a[2] then
			play.camGame:shake(a[2], a[1])
		end
		if b[1] and b[2] and play.camHUD and play.camHUD.shake then
			play.camHUD:shake(b[2], b[1])
		end
	elseif name == "static" then
		-- custom_events/static.lua (the Lord X songs): daSTAT at 0.45 over everything, kept up while
		-- the events keep coming and gone 0.15 seconds after the last, its sound very quiet
		if Preferences.flashingLights ~= false and self.exe and self.exe.triggerStatic then
			if not self.lxStatic then
				self.exe:triggerStatic(true, 0.45, false, true)
				if self.exe.buzz then
					self.exe.buzz.Volume = 0.05
				end
				self.lxStatic = true
			end
			self.lxStaticEnd = Conductor.instance.songPosition + 150
		end
	elseif name == "TripleTStatic" then
		-- custom_events/TripleTStatic.lua: tt/Phase3Static, 4 times bigger on the HUD at 0.6, played once
		-- (24 fps, sped up with the song's bpm) and hidden when it ends; only with flashing lights on
		if Preferences.flashingLights == false then
			return
		end
		local s = self:ttStaticSprite()
		if not s then
			return
		end
		local anim = s.animations and s.animations.static
		local c = Conductor.instance
		local first = c.timeChanges and c.timeChanges[1]
		if anim and first and first.bpm and first.bpm > 0 then
			anim.fps = math.max(1, math.floor(24 * (c:getBpm() / first.bpm)))
		end
		s.visible = true
		s:play("static", true)
	elseif name == "TooSlowStatic" then
		if self.exe and self.exe.triggerStatic then
			self.exe:triggerStatic()
		end
	elseif name == "Jumpscare" or name == "EXEJumpscare" or name == "EXEJumscareBIG" then
		local kind = JUMP_KINDS[string.lower(v1)]
		if kind and self.exe and self.exe.jumpscare then
			self.exe:jumpscare(kind)
		end
	elseif name == "blackscreen" then
		-- (exe/custom_events/blackscreen.lua: a black sheet on camOther, over everything, for good)
		if not self.blackScreen then
			local Sprite = require(Funkin.Engine.Sprite)
			local b = Sprite.solid(play.overlayLayer, Color3.new(0, 0, 0), 1280, 720, "UnoffBlackScreen")
			b.scrollX, b.scrollY = 0, 0
			b.zIndex = 1999999
			table.insert(self.over, b)
			self.blackScreen = b
		end
		self.blackScreen.visible = true
		self.blackScreen.alpha = 1
	elseif name == "colorFlash" then
		-- (Hollow's shaders.lua: the colour shader's brightness on camGame and camHUD tweened from the
		-- first number to the second, -100 being black; Roblox has no shader, so a black sheet over the
		-- whole screen as dark as that)
		local a, how = nums(v1), words(v2)
		local sheet = self:darkSheet()
		-- (the user's video at 1:00 still shows the HUD faintly at -100: about 0.85 dark)
		sheet.alpha = math.clamp(-(a[1] or 0) * 0.0085, 0, 0.85)
		self:tween("colorFlash", sheet, { alpha = math.clamp(-(a[2] or 0) * 0.0085, 0, 0.85) }, tonumber(how[1]) or 0,
			Ease[how[2] or "linear"])
	elseif name == "Change Health Damage" then
		self.healthDamage = tonumber(v1) or self.healthDamage
	elseif name == "Change HealthBG" then
		local f = string.match(v1, "^hud_(.+)$")
		if f and self.exe and self.exe.swapUnofficialFrame then
			self.exe:swapUnofficialFrame((string.gsub(string.lower(f), "[^a-z0-9]", "_")))
		end
	elseif name == "camfade" then
		-- (exe/custom_events/camfade.lua: camHUD fades out over 1.6 s)
		self:tween("hudAlpha", play, { hudAlpha = 0 }, 1.6)
	elseif name == "camSnapToTarget" then
		if play.camGame and play.camGame.snapToTarget then
			play.camGame:snapToTarget()
		end
	elseif name == "yayfun" then
		-- (custom_events/yayfun.lua: camHUD sways with the beat while on)
		self.yayfun = not self.yayfun
		if not self.yayfun then
			play.hudShakeX, play.hudShakeY, play.hudAngle = nil, nil, nil
		end
	elseif name == "Split Screen" then
		self:splitScreen(v1, v2)
	end
end

-- a black sheet over the whole screen, the HUD too (a shader's darkening)
function Unofficial:darkSheet(): any
	if not self.darkOver then
		local Sprite = require(Funkin.Engine.Sprite)
		local b = Sprite.solid(self.play.overlayLayer, Color3.new(0, 0, 0), 1280, 720, "UnoffDark")
		b.scrollX, b.scrollY = 0, 0
		b.zIndex = 1999000
		b.alpha = 0
		b.visible = true
		table.insert(self.over, b)
		self.darkOver = b
	end
	return self.darkOver
end

-- custom_events/Split Screen.hx: camLeft (the opponent) and camRight (Boyfriend), half the screen
-- each, slid in from the sides; the second call slides them back out
function Unofficial:splitScreen(v1: string, v2: string)
	local play = self.play
	local W = 1280
	local a, b = {}, {}
	for p in string.gmatch(v1 .. ",", "([^,]*),") do
		table.insert(a, (string.gsub(p, "^%s*(.-)%s*$", "%1")))
	end
	for p in string.gmatch(v2 .. ",", "([^,]*),") do
		table.insert(b, tonumber(p) or 0)
	end
	local sp = self.split
	if not sp then
		local left = { x = -W / 2, w = W / 2, zoom = 1, absolute = true, targetX = 0, targetY = 0, zBase = 1999980, zOrder = 1, visible = false }
		local right = { x = W, w = W / 2, zoom = 1, absolute = true, targetX = 0, targetY = 0, zBase = 1999980, zOrder = 2, visible = false }
		play.extraPanels = play.extraPanels or {}
		table.insert(play.extraPanels, left)
		table.insert(play.extraPanels, right)
		sp = { left = left, right = right, dual = false, offs = { 0, 0, 0, 0 }, zl = 1, zr = 1 }
		self.split = sp
	end
	local secs = tonumber(a[1]) or 0.001
	if secs <= 0 then
		secs = 0.001
	end
	local ease = Ease[a[2] ~= "" and a[2] or "linear"]
	sp.dual = not sp.dual
	sp.left.visible, sp.right.visible = true, true
	if sp.dual then
		local dz = play.stage and play.stage.cameraZoom or 1
		sp.zl = tonumber(a[3]) or dz
		sp.zr = tonumber(a[4]) or dz
		sp.offs = { b[1] or 0, b[2] or 0, b[3] or 0, b[4] or 0 }
		self:tween("splitL", sp.left, { x = 0 }, secs, ease)
		self:tween("splitR", sp.right, { x = W / 2 }, secs, ease)
	else
		self:tween("splitL", sp.left, { x = -W / 2 }, secs, ease)
		self:tween("splitR", sp.right, { x = W }, secs, ease)
	end
	self:splitStep()
end

function Unofficial:splitStep()
	local sp = self.split
	if not sp then
		return
	end
	local play = self.play
	if not sp.dual and sp.left.x <= -640 + 0.5 then
		sp.left.visible, sp.right.visible = false, false
		return
	end
	local function mid(c: any): (number?, number?)
		if not c then
			return nil, nil
		end
		if not c.splitMid or c.splitMidId ~= c.charId then
			local l, t, r, bt = c:visualBox()
			if l then
				c.splitMid = { (l + r) / 2, (t + bt) / 2 }
				c.splitMidId = c.charId
			end
		end
		local m = c.splitMid or { c.x, c.y }
		return m[1], m[2]
	end
	local dx, dy = mid(play.stage:getCharacter("dad"))
	local bx, by = mid(play.stage:getCharacter("boy"))
	local vs = play.viewScale or 1
	local bop = play.cameraBopMultiplier or 1
	if dx then
		sp.left.targetX, sp.left.targetY = dx + 150 + sp.offs[1], dy - 100 + sp.offs[2]
	end
	if bx then
		sp.right.targetX, sp.right.targetY = bx - 100 + sp.offs[3], by - 100 + sp.offs[4]
	end
	sp.left.zoom = sp.zl * vs * bop
	sp.right.zoom = sp.zr * vs * bop
end

-- red ring.lua's onUpdatePost: every note's speed eases to the rings' (lerp, e * 5); glitch note.lua's: a
-- glitched lane's receptor shakes about where it jumped, faded, and the lane's other notes can't be hit
function Unofficial:hogNotes(dt: number)
	local play = self.play
	local p, o = play.playerStrumline, play.opponentStrumline
	if not (p and o) or not self.glitchLanes then
		return
	end
	local k = math.min(dt * 5, 1)
	self.ringSpeed += (self.ringTarget - self.ringSpeed) * k
	if math.abs(self.ringSpeed - 1) < 0.001 and self.ringTarget == 1 then
		self.ringSpeed = 1
	end
	local sc = if self.ringSpeed ~= 1 then self.ringSpeed else nil
	if p.speedScale ~= sc then
		p:setSpeedScale(sc)
		o:setSpeedScale(sc)
	end
	local any = false
	for l, g in self.glitchLanes do
		if g.hold > 0 then
			any = true
			g.hold -= dt
			p.laneOffsets = p.laneOffsets or {}
			self.glitchMoved = true
			p.laneOffsets[l - 1] = {
				x = g.ox + (math.random() * 8 - 4),
				y = g.oy + (math.random() * 8 - 4),
				angle = math.random() * 4 - 2,
				alpha = 0.5 + math.random() * 0.4,
			}
			p.blockedLanes = p.blockedLanes or {}
			p.blockedLanes[l - 1] = "unoffglitch"
		elseif g.hold < 0 or (p.blockedLanes and p.blockedLanes[l - 1]) then
			g.hold = 0
			if p.laneOffsets and self.glitchMoved then
				p.laneOffsets[l - 1] = nil
			end
			if p.blockedLanes then
				p.blockedLanes[l - 1] = nil
			end
		end
	end
	if not any and self.glitchMoved and p.laneOffsets and next(p.laneOffsets) == nil then
		p.laneOffsets = nil
	end
	-- miss note.hx: a miss note let pass fades to 0.7 and greys, and is never counted
	for _, n in p.notes do
		if n.noteData and n.noteData.kind == "unoffoptional" and n.hasMissed and not n.optionalFaded then
			n.optionalFaded = true
			n.alpha = 0.7
			n.color = Color3.fromRGB(150, 150, 150)
			if n.holdNoteSprite then
				n.holdNoteSprite.alpha = 0.7
			end
		end
	end
end

function Unofficial:update(dt: number, _songPos: number)
	self:applyNoteKinds()
	self:hogNotes(dt)
	self:splitStep()
	if self.yayfun then
		local b = Conductor.instance.currentBeatTime or 0
		self.play.hudShakeY = -math.abs(math.sin(b * math.pi)) * 5
		self.play.hudShakeX = math.cos(b * math.pi + math.pi / 4) * 10
		self.play.hudAngle = math.cos(b * math.pi + math.pi / 4) / 2
	end
	if not self.scriptStarted and self.play.hud and self.play.playerStrumline then
		self.scriptStarted = true
		if self.script and self.script.start then
			safe(self, "start", self.script.start)
		end
	end
	if self.scriptStarted then
		safe(self, "common update", SongScripts.common.update, dt)
		if self.script and self.script.update then
			safe(self, "update", self.script.update, dt)
		end
	end
	for _, sp in self.over do
		if sp.visible ~= false and sp.update then
			sp:update(dt)
		end
	end
	self.fx:update(dt)
	if self.lxStatic and Conductor.instance.songPosition >= (self.lxStaticEnd or 0) then
		self.lxStatic = false
		if self.exe and self.exe.stopStatic then
			self.exe:stopStatic()
		end
	end
	self:updateVideos()
	-- Yourself (stages/yourself.lua): until beat 191 the opponent is Boyfriend's reflection, playing
	-- whatever Boyfriend plays
	local play = self.play
	if play.songId == "yourself-unofficial" and Conductor.instance.currentBeat < 191 then
		local boy, dad = play.stage:getCharacter("boy"), play.stage:getCharacter("dad")
		if boy and dad and dad.playAnimation and boy.curName and dad.curName ~= boy.curName then
			if dad:hasAnimation(boy.curName) then
				dad:playAnimation(boy.curName, true, true)
			end
		end
		if dad then
			dad.holdTimer = 0
		end
	end
	-- the camera lean: toward the way the character the camera looks at sings
	local tx, ty = 0, 0
	if not self.middle then
		local c = self.play.stage:getCharacter(self.focus)
		local by = self.leanBy[self.focus] or 0
		local anim = c and c.curName or ""
		if string.find(anim, "^singLEFT") then
			tx = -by
		elseif string.find(anim, "^singDOWN") then
			ty = by
		elseif string.find(anim, "^singUP") then
			ty = -by
		elseif string.find(anim, "^singRIGHT") then
			tx = by
		end
	end
	-- FlxBackdrops (a picture repeated sideways, moving): the converter made copies side by side named
	-- <name>__vx<speed>__<i>of<n>; each moves at its speed and goes round to the end once it is a whole
	-- picture past the first copy's start
	for _, s in play.stage.props or {} do
		local name = s.propName
		local vx, i, n = string.match(name or "", "__vx(%-?%d+)__(%d+)of(%d+)$")
		if vx then
			local base = string.gsub(name, "__%d+of%d+$", "")
			local info = self.backdrops[base]
			if not info then
				info = { x0 = nil, w = nil }
				self.backdrops[base] = info
			end
			if s.unoffX0 == nil then
				s.unoffX0 = s.x
			end
			if tonumber(i) == 0 then
				info.x0 = s.unoffX0
			elseif tonumber(i) == 1 and info.x0 then
				info.w = s.unoffX0 - info.x0
			end
			-- (a script can change how fast the sky moves: Gotta Go's)
			-- (or each layer its own speed: Godspeed's cinematic stops them and speeds them up again)
			local own = self.vxBy and self.vxBy[string.match(name, "^(.-)__vx") or ""]
			s.x += (own or self.vxOverride or tonumber(vx) :: number) * dt
			if info.w and info.w > 0 and info.x0 and s.x < info.x0 - info.w then
				s.x += info.w * (tonumber(n) :: number)
			end
		end
	end
	for slot, a in self.alphaHold do
		local c = play.stage:getCharacter(slot)
		if c then
			c.alpha = a
		end
	end
	local k = 1 - (1 - 0.1) ^ (dt * 60)
	self.lean.x += (tx - self.lean.x) * k
	self.lean.y += (ty - self.lean.y) * k
	local cam = self.play.camGame
	cam.targetOffsetX = self.offset.x + self.lean.x
	cam.targetOffsetY = self.offset.y + self.lean.y
end

-- videos a song's own script starts (not a chart event), fetched with the song like the chart's
-- (unfetched, the live game had nothing to show when Final Escape's intro began)
local SCRIPT_VIDEOS = {
	["final-escape-unofficial"] = { "fake intro", "you know" },
	["godspeed-unofficial"] = { "good speed" },
}

function Unofficial:ttStaticSprite(): any
	local s = self.ttStatic
	if s then
		return s
	end
	local Sprite = require(Funkin.Engine.Sprite)
	s = Sprite.atlas(self.play.overlayLayer, "unoff/script/ttstatic", "UnoffTTStatic")
	if not s then
		return nil
	end
	s:addByPrefix("static", "Phase3Static instance 1", 24, false)
	s.scaleX, s.scaleY = 4, 4
	s.scrollX, s.scrollY = 0, 0
	s.x, s.y = 0, 0
	s.alpha = 0.6
	s.zIndex = 1998000
	s.visible = false
	s.onFinish = function()
		s.visible = false
	end
	table.insert(self.over, s)
	self.ttStatic = s
	return s
end

function Unofficial:prefetch()
	self:applyNoteKinds()
	if self.play.songId == "triple-trouble-unofficial" then
		self:ttStaticSprite() -- (made up front, so the static at 0:00 shows on time)
	end
	for _, name in SCRIPT_VIDEOS[self.play.songId or ""] or {} do
		Cutscene.prefetch("unoff " .. name)
	end
	for _, e in (self.play.chart and self.play.chart.events) or {} do
		local v = type(e.value) == "table" and e.value or {}
		if e.kind == "UnoffEvent" and (v.name == "Video Player" or v.name == "videoLoop") then
			local first = string.match(tostring(v.v1 or ""), "^%s*([^,]+)")
			if first then
				Cutscene.prefetch("unoff " .. (string.gsub(first, "%s+$", "")))
			end
		end
	end
end
-- notes the songs make optional (missing them costs nothing): Manual Blast's glitch notes and red
-- rings, the miss notes
local OPTIONAL = { unoffoptional = true, unoffglitch = true, unoffredring = true, unofffake = true, unoffblock = true }

-- the note kinds' own looks (the strumlines exist only once the song is loaded: from prefetch)
function Unofficial:applyNoteKinds()
	local play = self.play
	local p, o = play.playerStrumline, play.opponentStrumline
	if self.kindsSet or not (p and o) then
		return
	end
	self.kindsSet = true
	for _, line in { p, o } do
		-- (the hit windows: earlyHitMult / lateHitMult 0.3 glitch, 0.6 red ring, 1.35 a yellow ring while fast)
		line:setKindStyle("unoffglitch", { style = "unoffglitch", hitMult = 0.3, scoreable = false })
		line:setKindStyle("unoffredring", { style = "unoffredring", lowPriority = true, hitMult = 0.6, scoreable = false })
		line:setKindStyle("unoffyellowring", {
			style = "unoffyellowring",
			hitMult = 1.35,
			when = function()
				return (self.ringTarget or 1) > 1
			end,
		})
		line:setKindStyle("unofffake", { style = "funkin", hidden = true, lowPriority = true })
	end
end
function Unofficial:cancelsMiss(n: any): boolean
	local kind = n.noteData and n.noteData.kind
	return OPTIONAL[kind or ""] == true
end

function Unofficial:onTime(beat: number, step: number)
	beat, step = math.floor(beat), math.floor(step)
	if beat ~= self.bzBeat then
		self.bzBeat = beat
		if self.beatZoom and beat % 4 > 0 then
			self.play:handleEvent({ kind = "AddCameraZoom", value = {} })
		end
	end
	-- (red ring.lua: from beat 1040 of Manual Blast the notes go back to their speed)
	if self.play.songId == "manual-blast-unofficial" and beat >= 1040 and (self.ringTarget or 1) > 1 then
		self.ringTarget = 1
	end
	-- (a song script's onBeatHit / onStepHit, once each)
	if not (self.script and self.scriptStarted) then
		return
	end
	if self.script.step and step ~= self.lastStep then
		self.lastStep = step
		safe(self, "step", self.script.step, step)
	end
	if self.script.beat and beat ~= self.lastBeat then
		self.lastBeat = beat
		safe(self, "beat", self.script.beat, beat)
	end
end
function Unofficial:playerNoteHit(n: any)
	local kind = n.noteData and n.noteData.kind
	if kind == "unoffredring" then
		self.ringTarget = math.min((self.ringTarget or 1) * 1.2, 1.6)
	elseif kind == "unoffyellowring" then
		self.ringTarget = 1
	elseif kind == "unoffglitch" and self.glitchLanes then
		local g = self.glitchLanes[(n.direction or 0) + 1]
		if g.hold <= 12 then
			g.hold += 4
		end
		g.ox, g.oy = math.random() * 70 - 35, math.random() * 70 - 35
	end
	if self.script and self.scriptStarted and self.script.playerHit then
		safe(self, "playerHit", self.script.playerHit, n)
	end
end
-- scripts/healthstuff.lua: each opponent note (not its sustain) takes a little health, but never
-- the last of it; "Change Health Damage" changes how much (all songs but a few)
local NO_DRAIN = {
	["black-sun-unofficial"] = true,
	["godspeed-unofficial"] = true,
	["soulless-unofficial"] = true,
	["prey-unofficial"] = true,
	["forestall-desire-unofficial"] = true,
	["deception-unofficial"] = true,
}
function Unofficial:opponentNoteHit(n: any)
	local play = self.play
	if not NO_DRAIN[play.songId or ""] then
		local dmg = self.healthDamage or 0.007
		if play.health >= dmg * 2 then
			play.health -= dmg
		end
	end
	if self.script and self.scriptStarted and self.script.opponentHit then
		safe(self, "opponentHit", self.script.opponentHit, n)
	end
end
function Unofficial:playerNoteMiss(n: any)
	if self.script and self.scriptStarted and self.script.playerMiss then
		safe(self, "playerMiss", self.script.playerMiss, n)
	end
end
function Unofficial:render(camera: any)
	for _, sp in self.under do
		if sp.gui then
			sp.gui.Visible = sp.alpha > 0
		end
		if sp.alpha > 0 then
			sp:render(camera)
		elseif sp.kind == "animate" and sp.setVisible then
			sp:setVisible(false)
		end
	end
	if self.script and self.scriptStarted and self.script.render then
		safe(self, "render", self.script.render, camera)
	end
end
function Unofficial:renderHud(_camera: any)
	for _, sp in self.over do
		if sp.visible ~= false then
			sp:render(nil)
		elseif sp.gui then
			sp.gui.Visible = false
		end
	end
end
function Unofficial:setVisible(_on: boolean) end

function Unofficial:destroy()
	self:reset()
	self.fx:destroy()
	local cam = self.play.camGame
	if cam then
		cam.targetOffsetX, cam.targetOffsetY = 0, 0
	end
end

return Unofficial
