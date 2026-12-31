--!strict
-- Vs Sonic.exe Unofficial: each song's own stage script (contents/<folder>/stages/<song>.hx), what of it
-- the port can draw. Unofficial.luau calls a song's handler:
--   start(u)                   once the song is loaded (the strumlines and the HUD exist)
--   event(u, name, v1, v2)     the chart's script events (UnoffEvent)
--   update(u, dt)              every frame
--   reset(u)                   a restart: whatever it made goes
-- Pictures a script shows come as images/unoff/script/<name> (unoff_convert.py's script_pic).
-- Shaders (pixelation, glitches, fisheye, bloom) aren't drawn.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Preferences = require(Funkin.Engine.Preferences)
local Audio = require(Funkin.Engine.Audio)

local GAME_W, GAME_H = 1280, 720
local PIC = "unoff/script/"

local Scripts = {}

-- a sprite drawn over everything (the mod's camOther), kept in u.over so the handler's reset and
-- Unofficial's renderHud know it
local function overSprite(u: any, s: any, z: number): any
	s.scrollX, s.scrollY = 0, 0
	s.zIndex = z
	s.visible = false
	table.insert(u.over, s)
	return s
end

local function black(u: any, z: number): any
	local s = Sprite.solid(u.play.overlayLayer, Color3.new(0, 0, 0), GAME_W, GAME_H, "UnoffBlack")
	return overSprite(u, s, z)
end

-- a lane's corner where Psych's script puts it, as the port's per-lane shift (the port's lanes sit
-- 112 apart from the strumline's x, which stands where Psych's first corner is)
local function laneShift(line: any, corners: { number })
	local offs = {}
	for d = 0, 3 do
		offs[d] = { x = corners[d + 1] - (line.psychX0 + 112 * d), y = 0 }
	end
	line.laneOffsets = offs
end

------------------------------------------------------------------------ shared helpers

local BitmapText = require(Funkin.Engine.BitmapText)
local Conductor = require(Funkin.Engine.Conductor)

-- FlxEase.smootherStepInOut / smootherStepOut
local function smootherStepInOut(t: number): number
	return t * t * t * (t * (t * 6 - 15) + 10)
end
local function smootherStepOut(t: number): number
	return 2 * smootherStepInOut(t / 2 + 0.5) - 1
end
Scripts.smootherStepOut = smootherStepOut

-- a black (or other) sheet over the game, under the HUD (the scripts' BlackGraphicGame), kept in u.under
local function gameSheet(u: any, name: string, color: Color3, z: number): any
	local s = Sprite.solid(u.play.gameLayer, color, GAME_W * 4, GAME_H * 4, name)
	s.scrollX, s.scrollY = 0, 0
	s.x, s.y = -GAME_W * 1.5, -GAME_H * 1.5
	s.zIndex = z
	s.alpha = 0
	table.insert(u.under, s)
	return s
end
Scripts.gameSheet = gameSheet

-- Roblox draws by whole ZIndex numbers: the stage's pictures 4 apart (behind the characters from 10,
-- in front from 400), so a script's own pieces can go between two of them
local function spreadZ(u: any)
	for _, p in u.play.stage.props or {} do
		if not p.zSpread and p.zIndex then
			local z = p.zIndex
			if z < 100 then
				p.zIndex = 10 + (z - 10) * 4
			elseif z >= 400 then
				p.zIndex = 400 + (z - 400) * 4
			end
			p.zSpread = true
		end
	end
end
Scripts.spreadZ = spreadZ

-- a stage picture by the script's name for it
local function prop(u: any, name: string): any?
	for _, p in u.play.stage.props or {} do
		if p.propName == name or (p.propName and string.match(p.propName, "^(.-)__") == name) then
			return p
		end
	end
	return nil
end
Scripts.prop = prop

-- the scripts' BlackGraphicBehind: a black sheet behind the characters (as dark as a), drawn by tinting
-- the stage pictures behind them
local function behindDark(u: any, a: number)
	u.behind = a
	local k = 1 - a
	local lowest = math.huge
	for _, slot in { "boy", "dad", "girl" } do
		local c = u.play.stage:getCharacter(slot)
		if c and c.zIndex then
			lowest = math.min(lowest, c.zIndex)
		end
	end
	-- (over a song's own tint of the stage, Hollow's blue)
	local tb = u.tintBase or Color3.new(1, 1, 1)
	for _, p in u.play.stage.props or {} do
		if (p.zIndex or 0) < lowest then
			p.color = Color3.new(k * tb.R, k * tb.G, k * tb.B)
		end
	end
end

-- Normal Lyrics (custom_events/normal_lyrics.lua): the line's words side by side in 25 px VCR, white
-- with a black border, on a 60% black box 0.73 of the way down; the word at the index is lifted and in
-- the opponent's health bar colour
local function lyricsClear(u: any)
	for _, t in u.lyricWords or {} do
		t:Destroy()
	end
	if u.lyricBox then
		u.lyricBox:Destroy()
	end
	u.lyricWords, u.lyricBox, u.lyricLine, u.lyricX = nil, nil, nil, nil
end

local function lyricsShow(u: any, line: string, v2: string)
	if line == "" or Preferences.subtitles == false then
		lyricsClear(u)
		return
	end
	local layer = u.play.hudLayer
	if u.lyricLine ~= line then
		lyricsClear(u)
		local words = {}
		for w in string.gmatch(line, "[^;]+") do
			table.insert(words, w)
		end
		local widths, total = {}, 0
		for i, w in words do
			widths[i] = BitmapText.measure("vcr", w, 25, 0).X - 2
			total += widths[i]
		end
		local x = GAME_W / 2 - total / 2
		local box = Instance.new("Frame")
		box.BackgroundColor3 = Color3.new(0, 0, 0)
		box.BackgroundTransparency = 0.4
		box.BorderSizePixel = 0
		box.ZIndex = 1490
		box.Position = UDim2.fromScale(x / GAME_W, math.floor(GAME_H * 0.73) / GAME_H)
		box.Size = UDim2.fromScale(total / GAME_W, (25 * 1.17 + 8) / GAME_H)
		box.Parent = layer
		u.lyricBox = box
		u.lyricWords = {}
		u.lyricX = {}
		for i, w in words do
			local t = BitmapText.label("vcr")
			t.Name = "UnoffLyric"
			t.Text = w
			t.TextSize = 25
			t.Outline = 2
			t.OutlineColor = Color3.new(0, 0, 0)
			t.TextXAlignment = Enum.TextXAlignment.Left
			t.TextYAlignment = Enum.TextYAlignment.Top
			t.ZIndex = 1491
			t.Size = UDim2.fromScale((widths[i] + 4) / GAME_W, 40 / GAME_H)
			t.Parent = layer
			u.lyricX[i] = x
			x += widths[i]
			u.lyricWords[i] = t
		end
		u.lyricLine = line
	end
	local parts = {}
	for p in string.gmatch(v2 or "", "[^,]+") do
		table.insert(parts, (string.gsub(p, "^%s*(.-)%s*$", "%1")))
	end
	local at = tonumber(parts[1])
	local dad = u.play.stage:getCharacter("dad")
	local bars = u.exe and u.exe.unoffBars
	local col = if parts[2] then Color3.fromHex(parts[2]) elseif bars and dad and bars[dad.charId] then bars[dad.charId] else Color3.new(1, 0, 0)
	for i, t in u.lyricWords do
		local lifted = i == at
		t.TextColor3 = if lifted then col else Color3.new(1, 1, 1)
		local bright = 0.299 * col.R + 0.587 * col.G + 0.114 * col.B
		t.OutlineColor = if lifted and bright < 0.5 then Color3.new(1, 1, 1) else Color3.new(0, 0, 0)
		local y = math.floor(GAME_H * (if lifted then 0.73 else 0.74))
		t.Position = UDim2.fromScale(u.lyricX[i] / GAME_W, y / GAME_H)
	end
end

-- the events every song's scripts share
Scripts.common = {
	event = function(u: any, name: string, v1: string, v2: string)
		local play = u.play
		if name == "Normal Lyrics" then
			lyricsShow(u, v1, v2)
		elseif name == "Set Property" then
			-- a character's sing or idle suffix (You Can't Run's -alt poses)
			local who, field = string.match(v1, "^(%a+)%.(%a+Suffix)$")
			if who and field then
				local slots = { dad = "dad", boyfriend = "boy", bf = "boy", boy = "boy", gf = "girl", girl = "girl" }
				local c = slots[who] and play.stage:getCharacter(slots[who])
				if c then
					if field == "animSuffix" then
						c.singSuffix = if v2 == "" then nil else v2
					elseif field == "idleSuffix" then
						c.idleSuffix = v2
					end
				end
				return
			end
			local n = tonumber(v2)
			if not n then
				return
			end
			if v1 == "camHUD.alpha" then
				play.hudAlpha = n
			elseif v1 == "camGame.alpha" or v1 == "BlackGraphicGame.alpha" then
				u.gameBlack.alpha = if v1 == "camGame.alpha" then 1 - n else n
			elseif v1 == "BlackGraphicBehind.alpha" then
				behindDark(u, n)
			else
				local pname = string.match(v1, "^(.-)%.alpha$")
				local p = pname and prop(u, pname)
				if p then
					p.alpha = n
				end
			end
		elseif name == "Cinematics (With HUD)" then
			-- black bars slide in from the top and bottom (v1: how long they take, v2: how tall; 0 takes
			-- them away)
			if not u.bars then
				local top = Sprite.solid(play.overlayLayer, Color3.new(0, 0, 0), GAME_W, 1, "UnoffBarTop")
				local bottom = Sprite.solid(play.overlayLayer, Color3.new(0, 0, 0), GAME_W, 1, "UnoffBarBottom")
				u.bars = { top = overSprite(u, top, 1999800), bottom = overSprite(u, bottom, 1999800), h = 0 }
			end
			u:tween("cinematics", u.bars, { h = tonumber(v2) or 0 }, tonumber(v1) or 0, require(Funkin.Engine.Clock).Ease.quadOut)
		end
	end,
	-- a script's "tweenObject": the HUD, the black sheets, or a stage picture faded to alpha
	fade = function(u: any, what: string, a: number, secs: number)
		local play = u.play
		if what == "camHUD" then
			u:tween("hudAlpha", play, { hudAlpha = a }, secs)
		elseif what == "camGame" then
			u:tween("gameBlack", u.gameBlack, { alpha = 1 - a }, secs)
		elseif what == "BlackGraphicGame" then
			u:tween("gameBlack", u.gameBlack, { alpha = a }, secs)
		elseif what == "BlackGraphicBehind" then
			local box = { a = u.behind or 0 }
			u:tween("behind", box, { a = a }, secs)
			u.behindBox = box
		else
			local p = prop(u, what)
			if p then
				u:tween("prop " .. what, p, { alpha = a }, secs)
			end
		end
	end,
	update = function(u: any, _dt: number)
		if u.behindBox then
			behindDark(u, u.behindBox.a)
		end
		local bars = u.bars
		if bars then
			local h = math.max(bars.h, 0)
			for _, b in { bars.top, bars.bottom } do
				b.visible = h > 0.5
				b.height = h
				b.frameHeight = h
				b.x = 0
			end
			bars.top.y = 0
			bars.bottom.y = GAME_H - h
		end
	end,
	reset = function(u: any)
		lyricsClear(u)
		u.bars = nil
		if u.s and u.s.speak then
			u.s.speak:Destroy()
		end
	end,
}

------------------------------------------------------------------------ Too Slow (data/too-slow/songscript.lua, lyrics.lua)

-- the opponent's (0-3) and the player's (4-7) arrows: a script's move as a per-lane shift from where
-- the arrows stand
local function strumShift(u: any, i: number): any
	local play = u.play
	local line = if i < 4 then play.opponentStrumline else play.playerStrumline
	line.laneOffsets = line.laneOffsets or {}
	local d = i % 4
	line.laneOffsets[d] = line.laneOffsets[d] or { x = 0, y = 0 }
	return line.laneOffsets[d]
end
Scripts.strumShift = strumShift

Scripts["too-slow-unofficial"] = {
	start = function(u: any)
		local play = u.play
		-- onCreatePost: the game starts black and the bar, icons and score hidden; onCountdownStarted:
		-- every arrow waits off screen (y 800 with downscroll, -400 without) for revealNotes
		u.gameBlack.alpha = 1
		play.hud.barAlpha = 0
		play.hud.scoreTextAlpha = 0
		local down = Preferences.downscroll
		local off = if down then 800 - (720 - 150) else -400 - 50
		for i = 0, 7 do
			strumShift(u, i).y = off
		end
		u.s.wave = nil
		u.s.intensity, u.s.speed = 0.2, 250
		u.s.started = false
		-- tooslowlyric: "I'm gonna getcha" (pixel, 5 times bigger, a little up and left of the middle),
		-- then I / AM / GOD over the screen (0.6 down with downscroll, 0.2 without)
		local layer = play.overlayLayer
		local getcha = Sprite.atlas(layer, PIC .. "slowdialogue", "Getcha")
		getcha:addByPrefix("idle", "idle", 25, false)
		getcha.scaleX, getcha.scaleY = 5, 5
		getcha:updateHitbox()
		getcha.pixelated = true
		getcha.x = (GAME_W - 764 / 5 * 5) / 2 - 25
		u.s.getcha = overSprite(u, getcha, 1999010)
		local god = Sprite.atlas(layer, PIC .. "lyricgod", "LyricGod")
		for _, n in { "i", "am", "god" } do
			god:addByPrefix(n, n, 0, false)
		end
		god:play("god", true)
		u.s.god = overSprite(u, god, 1999011)
		u.s.godY = GAME_H * (if down then 0.6 else 0.2)
	end,

	update = function(u: any, _dt: number)
		local s = u.s
		if not s.started and Conductor.instance.songPosition >= 0 then
			-- onSongStart: the black fades away over 4 seconds
			s.started = true
			u:tween("gameBlack", u.gameBlack, { alpha = 0 }, 4)
		end
		-- notesMovement: the arrows sway across (x) or up and down (y)
		if s.wave then
			local t = Conductor.instance.songPosition
			for i = 0, 7 do
				local o = strumShift(u, i)
				local v = (if s.wave == "x" then math.cos(t / s.speed + i) else math.sin(t / s.speed + i)) * (s.intensity * 30)
				if s.wave == "x" then
					o.x = v
				else
					o.y = v
				end
			end
		end
		if s.god and s.god.visible then
			s.god:updateHitbox()
			s.god.x = (GAME_W - s.god.width) / 2
			s.god.y = s.godY
		end
	end,

	event = function(u: any, name: string, v1: string, v2: string)
		local play = u.play
		local s = u.s
		if name == "tooslowlyric" then
			if v1 == "xd" then
				s.getcha.visible = true
				s.getcha:updateHitbox()
				s.getcha.x = (GAME_W - s.getcha.width) / 2 - 25
				s.getcha.y = (GAME_H - s.getcha.height) / 2 - 90
				s.getcha:play("idle", true)
			elseif v1 == "i" or v1 == "am" or v1 == "god" then
				s.getcha.visible = false
				s.god.visible = true
				s.god.alpha = 1
				s.god:play(v1, true)
			elseif v1 == "endlyrics" then
				u:tween("god", s.god, { alpha = 0 }, Conductor.instance:beatLengthMs() / 250)
			end
			return
		end
		if name ~= "tooSlowEvents" then
			return
		end
		local args = {}
		for a in string.gmatch(v2 or "", "[^,]+") do
			table.insert(args, (string.gsub(a, "^%s*(.-)%s*$", "%1")))
		end
		if v1 == "tweenObject" then
			Scripts.common.fade(u, args[1] or "", tonumber(args[2]) or 0, tonumber(args[3]) or 0)
		elseif v1 == "darkBG" then
			local on = args[1] == "true"
			for _, n in { "b1_front", "ojos_tails", "eggman" } do
				local p = prop(u, n)
				if p then
					u:tween("prop " .. n, p, { alpha = if on then 0.4 else 1 }, if on then 0.9 else 0.5)
				end
			end
			Scripts.common.fade(u, "BlackGraphicBehind", if on then 0.7 else 0, if on then 0.9 else 0.5)
		elseif v1 == "revealHUD" then
			u:tween("revealBar", play.hud, { barAlpha = 1, scoreTextAlpha = 1 }, 0.5)
		elseif v1 == "redGraphicTween" then
			-- (an added red sheet over the game: drawn as a see-through red)
			if args[1] == "true" then
				u:tween("red", u.redSheet, { alpha = 0.8 * 0.45 }, 5)
			else
				u:tween("red", u.redSheet, { alpha = 0 }, 0.5)
			end
		elseif v1 == "revealNotes" then
			local base = if args[1] == "player" then 4 else 0
			for i = 0, 3 do
				local o = strumShift(u, base + i)
				u:tween("reveal" .. (base + i), o, { y = 0 }, math.random(2, 4) + i * 0.1, smootherStepOut)
			end
		elseif v1 == "notesMovement" then
			s.wave = args[1]
			if args[1] == "x" then
				for i = 0, 7 do
					u:tween("reveal" .. i, strumShift(u, i), { y = 0 }, 0.9, require(Funkin.Engine.Clock).Ease.circOut)
				end
			end
		elseif v1 == "setModchartSettings" then
			s.intensity = tonumber(args[1]) or s.intensity
			s.speed = tonumber(args[2]) or s.speed
		end
	end,
}

------------------------------------------------------------------------ You Can't Run (stages/you_cant_run.hx)

-- the scripts' VG: a white vignette over everything, tinted
local function vignette(u: any, color: Color3, z: number): any
	local v = Sprite.image(u.play.overlayLayer, PIC .. "vg", Color3.new(0, 0, 0), Vector2.new(GAME_W, GAME_H))
	v.color = color
	v.alpha = 0
	overSprite(u, v, z)
	v.visible = true
	return v
end
Scripts.vignette = vignette

Scripts["you-cant-run-unofficial"] = {
	start = function(u: any)
		-- onCreatePost: the HUD starts hidden (tweenCamHUDAlpha brings it in)
		u.play.hudAlpha = 0
		-- (a restart in the pixel part: the normal arrows again)
		for _, line in { u.play.opponentStrumline, u.play.playerStrumline } do
			line:setNoteStyle("unoffexe")
		end
		u.play.hud.noteStyle = require(script.Parent.NoteStyles).get("unoffexe")
		u.s.vg = vignette(u, Color3.new(1, 0, 0), 1998500)
		u.s.vgMode = "none"
		u.s.shake = false
	end,
	event = function(u: any, name: string, v1: string, v2: string)
		if name ~= "ycrEvents" then
			return
		end
		local args = {}
		for a in string.gmatch(v2 or "", "[^,]+") do
			table.insert(args, (string.gsub(a, "^%s*(.-)%s*$", "%1")))
		end
		local s = u.s
		if v1 == "stageMode" then
			-- PixelMode: stageUI "pixel" (the pixel arrows and pixel ratings); CrystalMode: back to normal
			local style = if args[1] == "PixelMode" then "pixel" else "unoffexe"
			local play = u.play
			for _, line in { play.opponentStrumline, play.playerStrumline } do
				line:setNoteStyle(style)
			end
			play.hud.noteStyle = require(script.Parent.NoteStyles).get(style)
		elseif v1 == "tweenCamHUDAlpha" then
			u:tween("hudAlpha", u.play, { hudAlpha = tonumber(args[1]) or 1 }, tonumber(args[2]) or 0)
		elseif v1 == "vignetteMode" then
			s.vgMode = args[1] or "none"
			if s.vgMode == "slow" then
				-- (a ping-pong: up to full in a second, back down in a second, again and again)
				s.vgPing = 0
			elseif s.vgMode == "none" then
				u:tween("vg", s.vg, { alpha = 0 }, 0)
				s.vg.alpha = 0
			end
		end
	end,
	update = function(u: any, dt: number)
		local s = u.s
		if s.vgMode == "slow" then
			s.vgPing += dt
			local t = s.vgPing % 2
			s.vg.alpha = if t < 1 then t else 2 - t
		end
		-- from step 800 the opponent's arrows shake (shakeStrum 5.5, for good)
		if s.shake then
			local line = u.play.opponentStrumline
			line.laneOffsets = line.laneOffsets or {}
			for d = 0, 3 do
				line.laneOffsets[d] = { x = (math.random() * 2 - 1) * 5.5, y = (math.random() * 2 - 1) * 5.5 }
			end
		end
	end,
	beat = function(u: any, beat: number)
		local s = u.s
		if s.vgMode == "1beat" or (s.vgMode == "2beat" and beat % 2 == 0) then
			s.vg.alpha = 0.6
			u:tween("vg", s.vg, { alpha = 0 }, 0.6)
		end
	end,
	step = function(u: any, step: number)
		local play = u.play
		if step == 520 or step == 1176 then
			if play.camHUD and play.camHUD.shake then
				play.camHUD:shake(0.036, 1)
			end
			play.camGame:shake(0.026, 1)
		elseif step == 528 then
			-- the opponent's arrows and notes vanish until step 800
			play.opponentStrumline.hidden = true
		elseif step == 800 then
			play.opponentStrumline.hidden = false
			u.s.shake = true
		end
		local off = (step - 1184) % 32
		if step >= 1192 and step <= 1418 and (off == 8 or off == 12) then
			-- spinStrums: every arrow turns once round in 0.3 seconds
			for _, line in { play.opponentStrumline, play.playerStrumline } do
				for _, st in line.strums do
					st.angle = 0
					u:tween("spin" .. tostring(st), st, { angle = 360 }, 0.3, require(Funkin.Engine.Clock).Ease.circOut)
				end
			end
		end
	end,
}

------------------------------------------------------------------------ Triple Trouble (stages/triple_trouble.hx)

Scripts["triple-trouble-unofficial"] = {
	start = function(u: any)
		u.s.vg = vignette(u, Color3.new(1, 0, 0), 1998500)
		-- (shown whole when the fires start, not faded)
		u.s.vg.alpha = 1
		u.s.vg.visible = false
		-- the Tails flashback's orange sheet over the HUD (added: drawn as a see-through orange)
		local o = Sprite.solid(u.play.overlayLayer, Color3.fromRGB(255, 113, 0), GAME_W, GAME_H, "TTOrange")
		o.alpha = 0.3 * 0.6
		u.s.orange = overSprite(u, o, 1998400)
		u.s.bg, u.s.flashback = "tails", false
	end,
	event = function(u: any, name: string, v1: string, _v2: string)
		local s = u.s
		if name == "tripletroublebgchange" then
			s.bg = v1
			if v1 == "xeno" then
				s.flashback = false -- (changeBG("xeno") toggles the flashback off)
				s.orange.visible = false
			end
		elseif name == "flashbackstt" then
			s.flashback = not s.flashback
			s.orange.visible = s.flashback and s.bg == "tails"
		elseif name == "ttfirestart" then
			if Preferences.flashingLights ~= false then
				u.fx:flash(Color3.fromRGB(206, 43, 255), 1, nil, true)
			end
			s.vg.visible = true
		elseif name == "Dadbattle Spotlight" then
			s.vg.visible = false
		elseif name == "fadeHUD" then
			u:tween("hudAlpha", u.play, { hudAlpha = 0 }, 2.8)
		end
	end,
}

------------------------------------------------------------------------ Faker (stages/faker.hx), Black Sun (data/black-sun/mechanic.lua)

-- a tint over the stage and the characters (a multiplied sheet over the game, drawn as their colour)
local function tintAll(u: any, c: Color3)
	for _, p in u.play.stage.props or {} do
		p.color = c
	end
	for _, slot in { "boy", "dad", "girl" } do
		local ch = u.play.stage:getCharacter(slot)
		if ch then
			ch.color = c
		end
	end
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

Scripts["faker-unofficial"] = {
	start = function(u: any)
		u.s.dark = false
		u.s.black = { a = 0 }
	end,
	update = function(u: any, _dt: number)
		-- a 0xAAAAFF sheet multiplied over the game at half strength (the black behind Boyfriend darkens
		-- the stage too)
		local k = 1 - u.s.black.a
		tintAll(u, Color3.new(0.833 * k, 0.833 * k, 1 * k))
		for _, slot in { "boy", "dad", "girl" } do
			local ch = u.play.stage:getCharacter(slot)
			if ch then
				ch.color = Color3.new(0.833, 0.833, 1)
			end
		end
		-- the moon rises and the sunshine grows over the first 109.71 seconds
		local p = math.min(math.max(Conductor.instance.songPosition, 0) / 109710, 1)
		local moon, shine = prop(u, "moon"), prop(u, "sunshine")
		if moon then
			moon.x = math.min(lerp(-1300, -1008, p), -1008) - 7 + 250
			moon.y = lerp(-300, -450, math.sin(p * math.pi * 0.5)) - 1
		end
		if shine then
			shine.alpha = math.min(lerp(0.5, 1, p), 1)
			local sc = math.min(lerp(1.2, 2, p), 2)
			shine.scaleX, shine.scaleY = sc, sc
			shine.y = math.min(lerp(-450, -65, p), -65) + 100
		end
	end,
	event = function(u: any, name: string, _v1: string, _v2: string)
		if name ~= "blackdbg" then
			return
		end
		-- the black behind Boyfriend comes or goes; the foreground and the glow fade with it
		local on = u.s.black.a == 0
		u:tween("blackdbg", u.s.black, { a = if on then 1 else 0 }, 0.6)
		local fg, glow = prop(u, "foreground"), prop(u, "glow")
		if fg then
			u:tween("fg", fg, { alpha = if on then 0.5 else 1 }, 0.6)
		end
		if glow then
			u:tween("glow", glow, { alpha = if on then 0.06 else 0.4 }, 0.6)
		end
	end,
}

Scripts["black-sun-unofficial"] = {
	start = function(u: any)
		local play = u.play
		-- the tentacles and a black vignette over the HUD grow as health goes down; hits give no health
		-- back and it drains a little all the time
		local t = Sprite.atlas(play.overlayLayer, PIC .. "tentacles", "Tentacles")
		t:addByPrefix("idle", "S", 24, true)
		t.scaleX, t.scaleY = 0.7, 0.7
		t:updateHitbox()
		t:play("idle", true)
		overSprite(u, t, 1998600)
		t.visible = true
		t.x, t.y = (GAME_W - 2126 * 0.7) / 2, (GAME_H - 1361 * 0.7) / 2
		u.s.tentacles = t
		u.s.vg = vignette(u, Color3.new(0, 0, 0), 1998601)
		play.healthGain = 0
		play.health = 2
	end,
	update = function(u: any, dt: number)
		local play = u.play
		local a = math.clamp(0.9 - (play.health or 1) / 2, 0, 1)
		u.s.tentacles.alpha = a
		u.s.vg.alpha = a
		if Conductor.instance.songPosition > 0 then
			play.health -= 0.007 * dt
		end
	end,
}

------------------------------------------------------------------------ Godspeed (stages/god.lua)

-- every copy of a moving picture (a backdrop) by its name in the script
local function propsOf(u: any, base: string): { any }
	local out = {}
	for _, p in u.play.stage.props or {} do
		if p.propName and (p.propName == base or string.match(p.propName, "^(.-)__") == base) then
			table.insert(out, p)
		end
	end
	return out
end
Scripts.propsOf = propsOf

Scripts["godspeed-unofficial"] = {
	start = function(u: any)
		local play = u.play
		for name, hex in { mount00 = "555555", mount0 = "AAAAAA", floor1 = "555555", floor2 = "AAAAAA", totema = "888888", totem2a = "888888" } do
			for _, p in propsOf(u, name) do
				p.color = Color3.fromHex(hex)
			end
		end
		local s = u.s
		s.sine = 0
		s.godX = { x = 0 }
		local boy, dad = play.stage:getCharacter("boy"), play.stage:getCharacter("dad")
		s.boyBase = boy and { boy.x, boy.y }
		s.dadBase = dad and { dad.x, dad.y }
		local metal = prop(u, "metal")
		s.metalBase = metal and { metal.x, metal.y }
		-- the red words over black (exeSpeak: 80 px, centred)
		local t = BitmapText.label("vcr")
		t.Name = "ExeSpeak"
		t.TextSize = 80
		t.TextColor3 = Color3.new(1, 0, 0)
		t.Outline = 0
		t.TextXAlignment = Enum.TextXAlignment.Center
		t.TextYAlignment = Enum.TextYAlignment.Center
		t.Position = UDim2.fromScale(0, 0)
		t.Size = UDim2.fromScale(1, 1)
		t.ZIndex = 2000000
		t.Visible = false
		t.Parent = play.overlayLayer
		s.speak = t
		s.speakBlack = black(u, 1999950)
	end,
	update = function(u: any, dt: number)
		local play = u.play
		local s = u.s
		if s.speakUntil and Conductor.instance.songPosition >= s.speakUntil then
			s.speakUntil = nil
			s.speak.Visible = false
			s.speakBlack.visible = false
			play.hudAlpha = 1
		end
		s.sine += dt * 2
		local sine = s.sine
		local h = (play.health or 1) / 2
		local boy, dad = play.stage:getCharacter("boy"), play.stage:getCharacter("dad")
		-- the HUD sways: turned by sin degrees, moved by (cos/2 * 10, sin * 10)
		local hudL = play.hudLayer
		if hudL then
			s.hudPos0 = s.hudPos0 or hudL.Position
			hudL.Rotation = math.sin(sine)
			if s.hudPos0 then
				hudL.Position = s.hudPos0 + UDim2.fromScale(math.cos(sine / 2) * 10 / GAME_W, math.sin(sine) * 10 / GAME_H)
			end
		end
		-- the cinematic: the three fly in from 5000 to the left at 8000 a second (slowing down once
		-- "goacceleration" comes), while the ground stands still and then speeds up again
		local cine = s.cine
		if cine then
			cine.v += cine.a * dt
			cine.dx += cine.v * dt
			if cine.ending and cine.v < 0 then
				s.cine = nil
			end
		end
		if s.layerV then
			for name, v in s.layerV do
				local a = s.layerA and s.layerA[name] or 0
				s.layerV[name] = math.max(v + a * dt, -10000)
			end
			u.vxBy = s.layerV
		end
		if s.cine and dad and s.dadBase then
			dad.x = s.dadBase[1] + (s.cine.dadX + s.cine.dx) - -210
			if boy and s.boyBase then
				boy.x = s.boyBase[1] + (2200 - 5000 + s.cine.dx) - 3110
			end
			local metal = prop(u, "metal")
			if metal and s.metalBase then
				metal.x = s.metalBase[1] + (2130 - 5000 + s.cine.dx) - 2130
			end
			return
		end
		-- (Psych places them outright; here as the same move from where they start: God from (-210, 50),
		-- Boyfriend from (3110, 0))
		if dad and s.dadBase then
			dad.x = s.dadBase[1] + (100 + s.godX.x + (500 + (0 - 500) * h) + math.cos(sine / 2) * 80) - -210
			dad.y = s.dadBase[2] + (150 + math.sin(sine) * 150) - 50
		end
		if boy and s.boyBase then
			boy.x = s.boyBase[1] + (2200 + math.cos(0.5 + sine / 2) * 50) - 3110
			boy.y = s.boyBase[2] + (20 + math.sin(0.5 + sine) * 75)
		end
		local metal = prop(u, "metal")
		if metal and s.metalBase then
			metal.x = s.metalBase[1] + math.cos(0.5 + sine / 2) * 50
			metal.y = s.metalBase[2] + math.sin(0.5 + sine) * 75
		end
	end,
	reset = function(u: any)
		local s = u.s or {}
		local hudL = u.play.hudLayer
		if hudL and s.hudPos0 then
			hudL.Rotation = 0
			hudL.Position = s.hudPos0
		end
	end,
	event = function(u: any, name: string, v1: string, v2: string)
		if name ~= "godEvents" then
			return
		end
		local play = u.play
		local s = u.s
		local Ease = require(Funkin.Engine.Clock).Ease
		if v1 == "fireappear" then
			u:tween("hudAlpha", play, { hudAlpha = 1 }, 1.3)
			for i = 1, 4 do
				for j, p in propsOf(u, "fire" .. i) do
					u:tween("fire" .. i .. "_" .. j, p, { y = p.y - 1200 }, 4, Ease.quartOut)
				end
			end
		elseif v1 == "godBye" then
			u:tween("hudAlpha", play, { hudAlpha = 0 }, 3)
			u:tween("godX", s.godX, { x = -3000 }, 4, Ease.quadIn)
		elseif v1 == "godAPPEAR" then
			u:tween("godX", s.godX, { x = 0 }, 8, Ease.quartOut)
		elseif v1 == "cinematic" then
			-- (each time again: they start from far left once more)
			local layers = {}
			for _, p in play.stage.props or {} do
				local base = string.match(p.propName or "", "^(.-)__vx")
				if base and not string.match(base, "^fire") then
					layers[base] = 0
				end
			end
			s.layerV, s.layerA = layers, nil
			u.vxBy = layers
			s.cine = { dadX = s.godX.x - 5000, dx = 0, v = 8000, a = 0 }
		elseif v1 == "goacceleration" and s.cine then
			s.cine.a = -8000 / (Conductor.instance:beatLengthMs() / 500)
		elseif v1 == "cinematicend" then
			if s.cine then
				s.cine.ending = true
			end
			local acc = { mount00 = -2000, mount0 = -3000, mount1 = -4000, mount2 = -5000, totema = -6000, totem2a = -6000,
				totem = -8000, totem2 = -8000 }
			for i = 1, 3 do
				acc["floor" .. i] = -6000 - 1500 * (i - 1)
				acc["trees" .. i] = -6000 - 1500 * (i - 1)
			end
			s.layerA = acc
		elseif v1 == "cinematica" then
			-- the "good speed" video, without its sound, over everything
			u:startVideo("good speed", Conductor.instance.songPosition, "camOther", false)
		elseif v1 == "exeSpeak" or v1 == "exeSpeakShort" then
			-- black, and a line in red for four beats (two for the short one)
			local beats = if v1 == "exeSpeak" then 4 else 2
			s.speakUntil = Conductor.instance.songPosition + Conductor.instance:beatLengthMs() * beats
			s.speak.Text = v2
			s.speak.Visible = true
			s.speakBlack.visible = true
			play.hudAlpha = 0
		end
	end,
}

------------------------------------------------------------------------ Hellbent (stages/hellbent.hx, data/hellbent/modchart.lua)

-- the player's four arrows spread with a gap in the middle (the Lord X songs' layout), as lane corners
local function gapCorners(): { number }
	local w, sep = 109.2, 50
	local corners = {}
	for i = 0, 3 do
		corners[i + 1] = GAME_W / 2
			+ sep / 2
			- ((w + sep * 2) * 4) / 2
			+ (w + sep * (if i > 1 then (if i == 3 then 2.33 else 3) else 1)) * i
	end
	return corners
end
Scripts.gapCorners = gapCorners

local function laneTween(u: any, line: any, corners: { number }?, secsOf: (number) -> number, done: (() -> ())?)
	local Ease = require(Funkin.Engine.Clock).Ease
	line.laneOffsets = line.laneOffsets or {}
	for d = 0, 3 do
		local o = line.laneOffsets[d] or { x = 0, y = 0 }
		line.laneOffsets[d] = o
		local to = if corners then corners[d + 1] - (line.psychX0 + 112 * d) else 0
		u:tween(tostring(line) .. d, o, { x = to }, secsOf(d), Ease.cubeInOut)
	end
	if done then
		u.play.clock:wait(secsOf(3), done)
	end
end

Scripts["hellbent-unofficial"] = {
	start = function(u: any)
		local play = u.play
		local opp, ply = play.opponentStrumline, play.playerStrumline
		ply.psychX0 = ply.x - 14
		opp.psychX0 = opp.x - 14
		-- onCountdownStarted: the player's arrows spread with the gap; the opponent's go down the road
		-- into the world (not drawn here)
		if not play.middlescrolled then
			laneShift(ply, gapCorners())
		end
		opp.hidden = true
	end,
	event = function(u: any, name: string, v1: string, _v2: string)
		if name ~= "hellbentEvents" then
			return
		end
		local play = u.play
		local opp, ply = play.opponentStrumline, play.playerStrumline
		if v1 == "scaryyy" then
			u.gameBlack.alpha = 1
			play.hudAlpha = 0
		elseif v1 == "changeBG" then
			u.gameBlack.alpha = 0
			play.hudAlpha = 1
			-- the opponent's arrows come back to the HUD, off the screen to the left (x -500)
			laneShift(opp, { -500, -500, -500, -500 })
		elseif v1 == "noteposs" then
			-- every arrow slides to where it belongs
			opp.hidden = false
			laneTween(u, ply, nil, function(i)
				return 2 - 0.065 * i
			end)
			laneTween(u, opp, nil, function(i)
				return 2 - 0.065 * i
			end)
		elseif v1 == "middlebb" then
			-- the opponent's arrows slide off to the left, the player's spread with the gap again
			laneTween(u, opp, { -1000, -1000, -1000, -1000 }, function(i)
				return 2 + 0.5 * i
			end)
			if not play.middlescrolled then
				laneTween(u, ply, gapCorners(), function(i)
					return 2 + 0.5 * i
				end)
			end
		elseif v1 == "fadeout" then
			u:tween("hudAlpha", play, { hudAlpha = 0 }, 1)
			u:tween("gameBlack", u.gameBlack, { alpha = 1 }, 1)
		end
	end,
}

------------------------------------------------------------------------ Cycles (stages/cycles_hill.lua)

Scripts["cycles-unofficial"] = {
	start = function(u: any)
		local play = u.play
		-- every arrow waits off screen, see-through (y 800 with downscroll, -200 without), and the bar
		-- below the screen, until revealHUD
		local off = if Preferences.downscroll then 800 - (720 - 150) else -200 - 50
		for i = 0, 7 do
			strumShift(u, i).y = off
		end
		play.opponentStrumAlpha, play.playerStrumAlpha = 0, 0
		play.hud.barAlpha = 0
		play.hud.scoreTextAlpha = 0
		-- the camera starts locked on (500, 0) at 1.7 zoom; a second into the song it eases down to
		-- (500, 900) at 0.5 over 6 seconds, and lets go after step 101
		u.s.locked = true
		u.s.camY, u.s.zoom = 0, 1.7
		u.s.t0 = nil
	end,
	update = function(u: any, _dt: number)
		local s = u.s
		local play = u.play
		if not s.locked then
			return
		end
		local pos = Conductor.instance.songPosition / 1000
		if pos >= 1 then
			s.t0 = s.t0 or pos
			local t = math.min((pos - s.t0) / 6, 1)
			local e = 1 - (1 - t) * (1 - t)
			s.camY = 900 * e
			s.zoom = 1.7 + (0.5 - 1.7) * e
		end
		play.camGame:follow(500, s.camY, 1)
		play.currentCameraZoom = s.zoom
	end,
	step = function(u: any, step: number)
		if step > 101 then
			u.s.locked = false
		end
	end,
	event = function(u: any, name: string, v1: string, v2: string)
		if name ~= "cyclesEvents" then
			return
		end
		local play = u.play
		local Ease = require(Funkin.Engine.Clock).Ease
		if v1 == "revealHUD" then
			for i = 0, 7 do
				u:tween("reveal" .. i, strumShift(u, i), { y = 0 }, 2 + i * 0.1, Ease.quartOut)
			end
			u:tween("strumAlpha", play, { opponentStrumAlpha = 1, playerStrumAlpha = 1 }, 2, Ease.quartOut)
			u:tween("revealBar", play.hud, { barAlpha = 1, scoreTextAlpha = 1 }, 0.8, Ease.quartOut)
		elseif v1 == "tweenObject" then
			local args = {}
			for a in string.gmatch(v2 or "", "[^,]+") do
				table.insert(args, (string.gsub(a, "^%s*(.-)%s*$", "%1")))
			end
			Scripts.common.fade(u, args[1] or "", tonumber(args[2]) or 0, tonumber(args[3]) or 0)
		elseif v1 == "hideEverything" then
			for _, p in play.stage.props or {} do
				p.alpha = 0
			end
			for _, slot in { "dad", "boy" } do
				local c = play.stage:getCharacter(slot)
				if c then
					c.alpha = 0
					u.alphaHold[slot] = 0
				end
			end
		end
	end,
}

------------------------------------------------------------------------ Fate (stages/fate.lua, fate.hx, data/fate/getoutofmyhead.lua)

local function backIn(t: number): number
	local s = 1.70158
	return t * t * ((s + 1) * t - s)
end
local function backOut(t: number): number
	local s = 1.70158
	t -= 1
	return t * t * ((s + 1) * t + s) + 1
end
local function backInOut(t: number): number
	if t < 0.5 then
		return backIn(t * 2) / 2
	end
	return 0.5 + backOut(t * 2 - 1) / 2
end
local function circOut(t: number): number
	return math.sqrt(1 - (t - 1) * (t - 1))
end
local function circIn(t: number): number
	return 1 - math.sqrt(1 - t * t)
end

-- a sprite in the game world (the mod's camGame), drawn by Unofficial's render with the camera
local function worldSprite(u: any, s: any, z: number): any
	s.zIndex = z
	s.alpha = 0
	table.insert(u.under, s)
	table.insert(u.s.animated, s)
	return s
end

-- a sprite on the HUD (camHUD) or over everything (camOther), drawn by renderHud
local function hudSprite(u: any, s: any, z: number): any
	overSprite(u, s, z)
	s.visible = true
	s.alpha = 0
	table.insert(u.s.animated, s)
	return s
end

-- the zIndex just behind the lowest character on the stage
local function behindChars(u: any): number
	local lowest = math.huge
	for _, slot in { "boy", "dad", "girl" } do
		local c = u.play.stage:getCharacter(slot)
		if c and c.zIndex then
			lowest = math.min(lowest, c.zIndex)
		end
	end
	return if lowest == math.huge then 50 else lowest - 1
end

-- Psych's "default" strum spot as this lane's shift: x and y back to 0
local function fateLane(u: any, i: number): any
	local o = strumShift(u, i)
	o.alpha = o.alpha or 1
	o.angle = o.angle or 0
	return o
end

local function fateText(u: any, font: string, size: number, z: number): any
	local t = BitmapText.label(font)
	t.TextSize = size
	t.TextColor3 = Color3.new(1, 1, 1)
	t.Outline = 0
	t.ZIndex = z
	t.Visible = false
	t.Parent = u.play.overlayLayer
	table.insert(u.s.labels, t)
	return t
end

local FATE_DODGE_WINDOW = 240

Scripts["fate-unofficial"] = {
	start = function(u: any)
		local play = u.play
		local s = u.s
		s.animated, s.labels = {}, {}
		s.hold = 0
		s.stage = 0
		-- setFateConfig: Boyfriend and the girl hidden, the opponent's arrows off to the left (x -500),
		-- every arrow above the screen (below it with downscroll), the bar and score hidden, the game black
		u.alphaHold.boy, u.alphaHold.girl = 0, 0
		play.hud.barAlpha, play.hud.scoreTextAlpha = 0, 0
		u.gameBlack.alpha = 1
		local opp, ply = play.opponentStrumline, play.playerStrumline
		opp.psychX0, ply.psychX0 = opp.x - 14, ply.x - 14
		local yOff = if Preferences.downscroll then 770 - (720 - 150) else -250 - 50
		for i = 0, 7 do
			local o = fateLane(u, i)
			o.y = yOff
			if i < 4 then
				o.x = -500 - (opp.psychX0 + 112 * i)
			end
		end
		-- the intro's pictures in the world, behind the characters: the exes' rings, Boyfriend falling
		-- through the void, Lord X's mouth
		local z = behindChars(u)
		local exesOk, exes = pcall(require(Funkin.Engine.AnimateSprite).new, play.gameLayer, "unoff/lordx/fate/fate", "FateExes")
		if exesOk and exes then
			exes:addByTimeline("exes", 24, false)
			exes.x, exes.y = -400, -400
			s.exes = worldSprite(u, exes, z - 2)
		end
		local fall = Sprite.atlas(play.gameLayer, PIC .. "bfvoid", "FateBoyFall")
		fall:addByPrefix("idle", "Símbolo 71", 24, true)
		fall:play("idle")
		fall.scaleX, fall.scaleY = 3, 3
		fall:updateHitbox()
		fall.x, fall.y = 600, 1900
		s.fall = worldSprite(u, fall, z - 1)
		s.fall.alpha = 1
		local bite = Sprite.atlas(play.gameLayer, PIC .. "mordida", "FateBite")
		bite:addByIndices("idle", "Símbolo 403", { 0 }, 24, true)
		bite:addByPrefix("bite", "humgry", 24, false)
		bite:play("idle")
		bite.scaleX, bite.scaleY = 0, 0
		bite:updateHitbox()
		bite.x, bite.y = 1367, 1200
		s.bite = worldSprite(u, bite, z - 1)
		s.bite.alpha = 1
		-- the HUD's pieces: the space bar (dodge), "illegal instruction" lines, the black curtains of the
		-- transition, the fog, "let's begin", and fate.hx's static, red, warning and blue screens
		local hud, top = play.overlayLayer, play.overlayLayer
		local bar = Sprite.atlas(hud, PIC .. "spacebar", "FateSpace")
		bar:addByPrefix("idle", "Símbolo 8", 24, true)
		bar:play("idle")
		bar:updateHitbox()
		bar.x, bar.y = 380, 360
		s.space = hudSprite(u, bar, 1500)
		s.illegal = {}
		for i = 1, math.random(4, 5) do
			local ill = Sprite.image(hud, PIC .. "fateillegal", Color3.new(1, 1, 1), Vector2.new(442, 14))
			ill.x, ill.y = math.random(50, 860), math.random(30, 750)
			s.illegal[i] = hudSprite(u, ill, 1501)
		end
		s.curtains = {}
		for i, y in { -1500, -3560 } do
			local c = Sprite.image(hud, PIC .. "fateoverlay", Color3.new(0, 0, 0), Vector2.new(2280, 716))
			c.color = Color3.new(0, 0, 0)
			c.scaleY = 3
			c:updateHitbox()
			c.flipY = i == 2
			c.x, c.y = -550, y
			s.curtains[i] = hudSprite(u, c, 1502)
		end
		local fog = Sprite.image(hud, PIC .. "fatefog", Color3.new(1, 1, 1), Vector2.new(1280, 720))
		s.fog = hudSprite(u, fog, 1503)
		s.lets = {}
		for _, n in { "letspixel", "letsnormal", "beginpixel", "beginnormal" } do
			local l = Sprite.image(top, PIC .. n, Color3.new(1, 1, 1), Vector2.new(930, 360))
			l.scaleX, l.scaleY = 0.4, 0.4
			l:updateHitbox()
			l.x, l.y = 200, -90
			s.lets[n] = hudSprite(u, l, 1999100)
		end
		local stat = Sprite.atlas(top, PIC .. "dastat", "FateStatic")
		stat:addByPrefix("idle", "staticFLASH", 24, true)
		stat:play("idle")
		stat:updateHitbox()
		stat:screenCenter()
		stat.scaleX, stat.scaleY = 3.4, 3.4
		stat.pixelated = true
		s.stat = hudSprite(u, stat, 1999110)
		local eas = Sprite.image(top, PIC .. "fateeas", Color3.new(1, 1, 1), Vector2.new(2558, 1439))
		eas:setGraphicSize(GAME_W, GAME_H)
		eas:updateHitbox()
		eas.x, eas.y = 0, 0
		s.eas = hudSprite(u, eas, 1999111)
		s.white = hudSprite(u, Sprite.solid(top, Color3.new(1, 1, 1), GAME_W, GAME_H, "FateWhite"), 1999112)
		local blue = Sprite.image(top, PIC .. "bluescreen", Color3.new(0, 0, 0.6), Vector2.new(1920, 1080))
		blue:setGraphicSize(GAME_W, GAME_H)
		blue:updateHitbox()
		blue.x, blue.y = 0, 0
		s.blue = hudSprite(u, blue, 1999113)
		local pct = Instance.new("TextLabel")
		pct.BackgroundTransparency = 1
		pct.Font = Enum.Font.Ubuntu
		pct.Text = "0% complete"
		pct.TextColor3 = Color3.new(1, 1, 1)
		pct.TextScaled = true
		pct.TextXAlignment = Enum.TextXAlignment.Left
		pct.Position = UDim2.fromScale(136.67 / GAME_W, 401.67 / GAME_H)
		pct.Size = UDim2.fromScale(400 / GAME_W, 32 / GAME_H)
		pct.ZIndex = 1999114
		pct.Visible = false
		pct.Parent = top
		table.insert(s.labels, pct)
		s.pct = pct
		-- the red behind Lord X when he screams (fate.hx's bgGraphic, behind the opponent)
		s.red = gameSheet(u, "FateRed", Color3.new(1, 0, 0), 0)
		-- the countdown before the last part
		s.count = {}
		-- the dodge's number ("sonic-roco", 40 px at (550, 250))
		s.dodgeText = fateText(u, "rocodecoco", 40, 1504)
		s.dodge = { start = false, beats = 0, resolved = true }
		-- getoutofmyhead.lua: "give up" written over and over in the world, behind Boyfriend
		s.voices = {}
		local letters = { "g", "i", "v", "e", "", "u", "p" }
		for i = 1, #letters + 2 do
			local base = math.random(-300, 800)
			for k, ch in letters do
				local t = BitmapText.label("rocodecoco")
				t.TextSize = 50
				t.TextColor3 = Color3.new(1, 1, 1)
				t.Outline = 0
				t.Text = ch
				t.Visible = false
				t.Parent = play.gameLayer
				table.insert(s.labels, t)
				table.insert(s.voices, { t = t, i = i, k = k, x = base + (k - 1) * 60, y = -550 + i * 230, alpha = 0 })
			end
		end
		s.clones = {}
		-- the space bar (and the gamepad's Y, or a tap on the space bar picture) dodges
		local UIS = game:GetService("UserInputService")
		s.keyConn = UIS.InputBegan:Connect(function(input: InputObject)
			if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonY then
				Scripts.fateSpace(u)
			elseif input.UserInputType == Enum.UserInputType.Touch and s.space.alpha > 0 then
				Scripts.fateSpace(u)
			end
		end)
	end,

	update = function(u: any, dt: number)
		local play = u.play
		local s = u.s
		local cond = Conductor.instance
		local crochet = cond:beatLengthMs()
		s.hold += dt / (crochet / 450)
		local hold = s.hold
		local f = dt * 60 -- (fate.lua moves things a little every frame; at 60 frames a second)
		for _, sp in s.animated do
			if sp.alpha > 0 and sp.update then
				sp:update(dt)
			end
		end
		-- the exes go once their animation is over
		if s.exes and s.exes.alpha > 0 and s.exes:isAnimationFinished() then
			s.exes.alpha = 0
		end
		-- Boyfriend drifts as he falls
		if s.fall and s.fall.alpha > 0 then
			s.fall.x += math.cos(hold + 0.2) * 0.9 * f
			s.fall.y += math.sin(hold + 0.4) * 0.6 * f
			s.fall.angle += math.cos(hold + 0.05) * 0.05 * f
		end
		-- the pictures on the wall float
		for i = 1, 6 do
			local p = prop(u, "cuadro" .. i)
			if p and p.alpha >= 0.1 then
				p.x += math.cos(hold + 0.5) * 0.2 * f
				p.y += math.sin(hold + 0.2 + i * 0.1) * 0.5 * f
				p.angle = (p.angle or 0) + math.cos(hold + 0.05) * 0.05 * f
			end
		end
		-- "wave": every arrow drifts
		if s.wave then
			for i = 0, 7 do
				local o = fateLane(u, i)
				o.x += math.cos(hold + i * 0.4 + 0.5) * 0.1 * f
				o.y += math.cos(hold + i * 0.3 + 0.5) * 0.1 * f
			end
		end
		-- a missed dodge takes 0.7 health over 0.6 seconds
		if s.healthBox then
			play.health = s.healthBox.h
		end
		-- the dodge: space within 240 ms of the last beat
		local d = s.dodge
		if not d.resolved and d.final and cond.songPosition > d.final + FATE_DODGE_WINDOW then
			Scripts.fateResolve(u)
		end
		if not d.resolved and play.botplay and d.final and math.abs(cond.songPosition - d.final) <= FATE_DODGE_WINDOW then
			Scripts.fateSpace(u)
		end
		if s.dodgeText.Visible then
			local p = s.dodgePop or { k = 1, a = 0 }
			s.dodgeText.TextSize = 40 * p.k
			s.dodgeText.Rotation = p.a
			s.dodgeText.Position = UDim2.fromScale(550 / GAME_W, 250 / GAME_H)
			if s.dodgeColor then
				local c = s.dodgeColor.c
				s.dodgeText.TextColor3 = Color3.new(1, c, c)
			end
		end
		-- the voices: rows drift, each letter on its own
		for _, v in s.voices do
			local t = v.t
			t.Visible = v.alpha > 0.001
			if t.Visible then
				if s.voicesMoving then
					v.y += math.sin(hold + v.k) * 0.1 * f
					v.x += math.sin(hold + 0.5) * 0.1 * f
				end
				t.TextTransparency = 1 - v.alpha
				t.ZIndex = behindChars(u) + 1
				Sprite.place(t, play.camGame, v.x + (v.dx or 0), v.y, 0, 0)
			end
		end
		-- the curtains slide down at 1100 a second
		if s.curtainsOn then
			for _, c in s.curtains do
				c.y += 1100 * dt
			end
		end
		-- Boyfriend's copies (cloneBOY): each plays what he plays, growing and fading over a second
		local boy = play.stage:getCharacter("boy")
		for i = #s.clones, 1, -1 do
			local cl = s.clones[i]
			if cl.box.a <= 0.001 then
				cl.char:destroy()
				table.remove(s.clones, i)
			elseif boy then
				local c = cl.char
				if c.curName ~= boy.curName and boy.curName then
					c.canPlayOtherAnims = true
					c:playAnimation(boy.curName, true)
				end
				c:setScale(cl.scale0 + cl.box.k)
				-- (Psych grows it around its middle; here from where it stands, moved back to the middle)
				-- (visualBox gives the left, top, right and bottom)
				local bl, bt, br, bb = boy:visualBox()
				local cl, ct, cr, cb = c:visualBox()
				if bl and cl then
					c.x += (bl + br) / 2 - (cl + cr) / 2
					c.y += (bt + bb) / 2 - (ct + cb) / 2
				end
				c.alpha = cl.box.a
				c.zIndex = (boy.zIndex or 100) + 1
				c:update(dt, cond:stepLengthMs())
			end
		end
		-- Lord X's scream (fate.hx): its frames set off the static, the red, the warning and the shakes
		if s.screamAt then
			local frame = math.floor((cond.songPosition - s.screamAt) / 1000 * 24)
			if frame ~= s.screamFrame then
				for fr = (s.screamFrame or -1) + 1, frame do
					Scripts.fateScream(u, fr)
				end
				s.screamFrame = frame
			end
		end
		-- the last part's zoom: 0.7 on Boyfriend's sections, 0.9 on Lord X's
		if s.stage == 3 and u.focus and not u.middle then
			play.stageZoom = if u.focus == "boy" then 0.7 else 0.9
		end
	end,

	render = function(u: any, camera: any)
		for _, cl in u.s.clones or {} do
			cl.char:render(camera)
		end
	end,

	step = function(u: any, step: number)
		local s = u.s
		if step == 3216 then
			local p = prop(u, "niebliaFinal")
			if p then
				u:tween("niebliaFinal", p, { alpha = 0 }, 3.6, smootherStepOut)
			end
			u:tween("hudAlpha", u.play, { hudAlpha = 0 }, 3.6, smootherStepOut)
		elseif step == 3428 then
			u:tween("white", s.white, { alpha = 0.4 }, 0.4)
		elseif step == 3462 then
			s.blue.alpha = 1
			s.pct.Visible = true
		elseif step == 3488 then
			u:tween("gameBlack", u.gameBlack, { alpha = 1 }, 4.8, smootherStepOut)
		end
	end,

	beat = function(u: any, _beat: number)
		local d = u.s.dodge
		if d.start then
			Scripts.fateDodgeBeat(u)
		end
	end,

	event = function(u: any, name: string, v1: string, v2: string)
		local play = u.play
		local s = u.s
		if name == "fateDodge" then
			local d = s.dodge
			d.start, d.beats, d.final, d.dodged, d.locked, d.resolved = true, tonumber(v1) or 0, nil, false, false, false
			s.dodgeText.Text = tostring(d.beats)
			s.dodgeText.Visible = true
			s.dodgeColor = nil
			s.dodgeText.TextColor3 = Color3.new(1, 1, 1)
			return
		end
		if name ~= "fateEvents" then
			return
		end
		local args = {}
		for a in string.gmatch(v2 or "", "[^,]+") do
			table.insert(args, (string.gsub(a, "^%s*(.-)%s*$", "%1")))
		end
		local what, a1, a2 = args[1] or "", args[2], args[3]
		local opp, ply = play.opponentStrumline, play.playerStrumline
		if v1 == "strums" then
			if what == "boyStrums" and a1 == "return" then
				for i = 4, 7 do
					u:tween("fateLane" .. i, fateLane(u, i), { x = 0, y = 0, angle = 0 }, 1.3 + (i - 4) * 0.1, backOut)
				end
			elseif what == "boyStrums" and a1 == "tweenCenter" then
				local corners = gapCorners()
				for d = 0, 3 do
					local o = fateLane(u, 4 + d)
					u:tween("fateLaneX" .. (4 + d), o, { x = corners[d + 1] - (ply.psychX0 + 112 * d) }, 3, backInOut)
					u:tween("fateLaneA" .. d, fateLane(u, d), { alpha = 0 }, 2, backInOut)
				end
			elseif what == "boyStrums" and a1 == "fall" then
				-- (only the first of the player's arrows falls: the script stops at a bad random range
				-- on its first turn round the loop)
				local o = fateLane(u, 4)
				u:tween("fateLaneX4", o, { x = o.x + math.random(-25, 25) }, 1.3, circOut)
				local downY = if Preferences.downscroll then 850 - 570 else 850 - 50
				u:tween("fateLaneY4", o, { y = downY }, 2, backIn)
			elseif what == "dadStrums" and a1 == "return" then
				for i = 0, 3 do
					u:tween("fateLane" .. i, fateLane(u, i), { x = 0, y = 0, angle = 0 }, 0.9 + i * 0.1, smootherStepOut)
				end
			elseif (what == "general" or what == "generalSmoother") and a1 == "return" then
				local smooth = what == "generalSmoother"
				for i = 0, 3 do
					local secs = (if smooth then 3 else 1) + i * 0.2
					local ease = if smooth then backInOut else backOut
					for _, j in { i, i + 4 } do
						local o = fateLane(u, j)
						o.angle = o.angle % 360
						u:tween("fateLane" .. j, o, { x = 0, y = 0, angle = 360, alpha = 1 }, secs, ease)
						u:tween("fateLaneX" .. j, o, {}, 0)
						u:tween("fateLaneY" .. j, o, {}, 0)
					end
				end
			elseif what == "wave" then
				s.wave = a1 == "true"
			elseif what == "fadeBOYStrums" or what == "fadeDADStrums" then
				local base = if what == "fadeBOYStrums" then 4 else 0
				local a, t = tonumber(a1) or 0, tonumber(a2)
				for i = base, base + 3 do
					u:tween("fateLaneA" .. i, fateLane(u, i), { alpha = a }, t or 0)
				end
			elseif what == "fadeStrum" then
				local i = tonumber(a1)
				if i then
					u:tween("fateLaneA" .. i, fateLane(u, i), { alpha = tonumber(a2) or 1 }, 0)
				end
			end
			-- ("shake" stops at a bad random range in the original, so the arrows never shake)
		elseif v1 == "stageMode" then
			if what == "1" then
				s.stage = 1
				if s.exes then
					s.exes.alpha = 0
				end
				u.gameBlack.alpha = 0
				u:tween("barIn", play.hud, { barAlpha = 1, scoreTextAlpha = 1 }, 3)
				for _, ill in s.illegal do
					ill.alpha = 0
				end
				s.fall.alpha, s.bite.alpha = 0, 0
				u.alphaHold.boy, u.alphaHold.girl, u.alphaHold.dad = 1, 1, 1
				local red = prop(u, "redOverlay")
				if red then
					red.alpha = 0
				end
			elseif what == "2" then
				s.stage = 2
				u.alphaHold.girl, u.alphaHold.dad = 0, 0
				u.alphaHold.boy = 1
			elseif what == "3" then
				s.stage = 3
				s.curtainsOn = false
				for _, c in s.curtains do
					c.alpha = 0
				end
				u.alphaHold.dad, u.alphaHold.boy = 1, 1
			elseif what == "fadeStage" and a1 then
				if a1 == "dad" or a1 == "girl" then
					local box = { a = u.alphaHold[a1] or 1 }
					u.alphaHold[a1] = box.a
					u:tween("fade " .. a1, box, { a = 0 }, 2)
					s.fadeBoxes = s.fadeBoxes or {}
					s.fadeBoxes[a1] = box
				elseif a1 == "iconOpp" then
					u:tween("iconOpp", play.hud.iconP2, { alpha = 0 }, 2)
				else
					Scripts.common.fade(u, a1, 0, 2)
				end
			end
		elseif v1 == "songEvents" then
			if what == "tweenGraphAlpha" then
				u:tween("gameBlack", u.gameBlack, { alpha = tonumber(a1) or 0 }, tonumber(a2) or 0)
			elseif what == "lets-begin" then
				local pixel = a1 == "pixel"
				for n, l in s.lets do
					l.alpha = if a1 == "none" then 0 elseif string.find(n, "pixel") then (if pixel then 1 else 0) else (if pixel then 0 else 1)
				end
			elseif what == "hideDADPart1" then
				if s.exes then
					s.exes.alpha = 1
					s.exes:play("exes", true)
				end
				local box = { a = 1 }
				s.fadeBoxes = s.fadeBoxes or {}
				s.fadeBoxes.dad = box
				u:tween("fade dad", box, { a = 0 }, 1)
				local corners = gapCorners()
				for i = 0, 3 do
					local o = fateLane(u, i)
					u:tween("fateLaneA" .. i, o, { alpha = 0 }, 0.6 + i * 0.2)
					u:tween("fateLaneX" .. i, o, { x = -500 - (opp.psychX0 + 112 * i) }, 0.6 + i * 0.2, backInOut)
					if not play.middlescrolled then
						u:tween("fateLaneX" .. (4 + i), fateLane(u, 4 + i), { x = corners[i + 1] - (ply.psychX0 + 112 * i) }, 2 + i * 0.3, backInOut)
					end
				end
			elseif what == "showFallingBOY" then
				u:tween("fallY", s.fall, { y = 600 }, 0.9, circOut)
				u:tween("fallScale", s.fall, { scaleX = 1, scaleY = 1 }, 1.2, smootherStepOut)
			elseif what == "eatingBOY" then
				u:tween("biteScale", s.bite, { scaleX = 1, scaleY = 1 }, 1, smootherStepOut)
				u:tween("fallScale", s.fall, { scaleX = 0, scaleY = 0 }, 1.3, smootherStepOut)
				u:tween("fallXY", s.fall, { x = 550, y = 570 }, 1.3, smootherStepOut)
			elseif what == "bite" then
				s.bite:play("bite", true)
			elseif what == "illegalinstruction" then
				for _, ill in s.illegal do
					ill.alpha = 1
				end
			elseif what == "transition" then
				s.curtainsOn = true
				for _, c in s.curtains do
					c.alpha = 1
				end
				play.clock:wait(5, function()
					for _, c in s.curtains do
						c.alpha = 0
					end
					s.curtainsOn = false
				end)
			elseif what == "redOverlayTime" or what == "redOverlayEnd" then
				local red = prop(u, "redOverlay")
				if red then
					if what == "redOverlayEnd" then
						s.redPulse = nil
						u:tween("redOverlay", red, { alpha = 0 }, 1.4, smootherStepOut)
					else
						s.redPulse = true
						local function pulse(to: number)
							if not s.redPulse then
								return
							end
							u:tween("redOverlay", red, { alpha = to }, 1.4, smootherStepOut)
							play.clock:wait(1.4, function()
								pulse(1 - to)
							end)
						end
						pulse(1)
					end
				end
			elseif what == "cloneBOY" then
				Scripts.fateClone(u)
			elseif what == "setCountDown" and a1 then
				local c = Sprite.image(play.overlayLayer, "unoff/countdown/" .. a1, Color3.new(1, 1, 1), Vector2.new(500, 200))
				c.scaleX, c.scaleY = 0.8, 0.8
				c:updateHitbox()
				c.x, c.y = 350, 200
				hudSprite(u, c, 1505)
				c.alpha = 1
				u:tween("countScale" .. a1, c, { scaleX = 0.6, scaleY = 0.6 }, 0.6, circOut)
				u:tween("count" .. a1, c, {
					x = c.x + (math.random() * 40 - 20),
					y = c.y + 80,
					alpha = 0,
					angle = math.random() * 10 - 5,
				}, 0.6, smootherStepOut)
			elseif what == "in his world" then
				-- (the fog's wavy shader and its added-light blend aren't drawn: it fades in as it is)
				u:tween("fog", s.fog, { alpha = 0.5 }, 2)
			elseif what == "killing myself" then
				local dad = play.stage:getCharacter("dad")
				if dad then
					dad:playAnimation("jarona", true, true)
				end
				s.screamAt = Conductor.instance.songPosition
				s.screamFrame = -1
			end
		elseif v1 == "HUD" then
			if what == "hideHUD" then
				u:tween("hudAlpha", play, { hudAlpha = if a1 == "true" then 0 else 1 }, 1)
			elseif what == "hideHealth" then
				local a = if a1 == "true" then 0 else 1
				u:tween("barIn", play.hud, { barAlpha = a, scoreTextAlpha = a }, 1.5)
			elseif what == "setHealthAlpha" then
				u:tween("barIn", play.hud, { barAlpha = tonumber(a1) or 0, scoreTextAlpha = tonumber(a1) or 0 }, 0)
			end
		elseif v1 == "theVoices" then
			s.voicesMoving = true
			for _, v in s.voices do
				if v.i <= 7 then
					local tag = "voice" .. v.i .. "_" .. v.k
					if v2 == "remove" then
						u:tween(tag .. "a", v, { alpha = 0 }, 1 + (v.i * v.k) * 0.2)
					else
						u:tween(tag .. "a", v, { alpha = 0.5 }, 1 + (v.i * v.k) * 0.5)
						v.dx = v.dx or 0
						u:tween(tag .. "x", v, { dx = v.dx + 500 }, 20 + v.i * 5)
					end
				end
			end
		end
	end,

	reset = function(u: any)
		local s = u.s or {}
		if s.keyConn then
			s.keyConn:Disconnect()
		end
		for _, t in s.labels or {} do
			t:Destroy()
		end
		for _, cl in s.clones or {} do
			cl.char:destroy()
		end
	end,
}

-- each beat of a dodge: the count goes down with a tick; on the last beat "NOW", the whip, Lord X's
-- swing, and Boyfriend's dodge if space came in time
function Scripts.fateDodgeBeat(u: any)
	local s = u.s
	local d = s.dodge
	local play = u.play
	d.beats -= 1
	if not d.dodged and not d.locked then
		-- popUpSpace
		s.space.alpha = 1
		s.space.scaleX, s.space.scaleY = 0.8, 0.8
		s.space:updateHitbox()
		u:tween("spaceScale", s.space, { scaleX = 0.85, scaleY = 0.85 }, 0.5, circOut)
		s.dodgePop = { k = 1.1, a = math.random() * 10 - 5 }
		u:tween("dodgePop", s.dodgePop, { k = 1, a = 0 }, 0.5, circOut)
	end
	Audio.playOnce("unoff_metronome_tick", 0.5)
	s.dodgeText.Text = tostring(d.beats)
	if d.beats == 1 then
		d.final = Conductor.instance.songPosition + Conductor.instance:beatLengthMs()
	end
	if d.beats <= 0 then
		d.final = d.final or Conductor.instance.songPosition
		Audio.playOnce("unoff_fatewhip", 1)
		play.clock:wait(1, function()
			s.dodgeText.Visible = false
			d.dodged = false
		end)
		local dad = play.stage:getCharacter("dad")
		if dad then
			dad:playAnimation("hey", true, true)
		end
		s.dodgeColor = { c = 0 }
		u:tween("dodgeColor", s.dodgeColor, { c = 1 }, 0.5, circOut)
		s.dodgeText.Text = "NOW"
		if d.dodged then
			local boy = play.stage:getCharacter("boy")
			if boy then
				boy:playAnimation("dodge", true, true)
			end
		end
		d.start = false
	end
end

-- space: a dodge if it is near the last beat, otherwise that dodge is lost
function Scripts.fateSpace(u: any)
	local s = u.s
	local d = s and s.dodge
	if not d or d.resolved or d.dodged or d.locked then
		return
	end
	local pos = Conductor.instance.songPosition
	if d.final and math.abs(pos - d.final) <= FATE_DODGE_WINDOW then
		d.dodged = true
		s.space.alpha = 0
		if d.beats <= 0 then
			local boy = u.play.stage:getCharacter("boy")
			if boy then
				boy:playAnimation("dodge", true, true)
			end
		end
	else
		d.locked = true
		s.space.alpha = 0
	end
end

function Scripts.fateResolve(u: any)
	local s = u.s
	local d = s.dodge
	d.resolved = true
	s.space.alpha = 0
	if d.dodged then
		return
	end
	local box = { h = u.play.health or 1 }
	s.healthBox = box
	u:tween("fateHealth", box, { h = box.h - 0.7 }, 0.6, circOut)
	u.play.clock:wait(0.6, function()
		s.healthBox = nil
	end)
end

-- pumpCloneBF: a copy of Boyfriend that grows by 0.4 and fades from 0.8 over a second
function Scripts.fateClone(u: any)
	local play = u.play
	local boy = play.stage:getCharacter("boy")
	if not boy then
		return
	end
	local Character = require(script.Parent.Character)
	local ok, c = pcall(Character.new, play.gameLayer, boy.charId, "boy")
	if not ok or not c then
		return
	end
	c.x, c.y = boy.x, boy.y
	c.flipX = boy.flipX
	c.scrollX, c.scrollY = boy.scrollX, boy.scrollY
	if boy.curName then
		c:playAnimation(boy.curName, true)
	end
	local cl = { char = c, scale0 = boy.scale or 1, box = { a = 0.8, k = 0 } }
	table.insert(u.s.clones, cl)
	local Clock = require(Funkin.Engine.Clock)
	play.clock:tween(1, 0, 1, nil, function(k)
		cl.box.k = 0.4 * k
	end)
	play.clock:tween(1, 0, 1, Clock.Ease.circOut, function(k)
		cl.box.a = 0.8 * (1 - k)
	end)
end

-- fate.hx's onUpdate: what each frame of the scream sets off
function Scripts.fateScream(u: any, frame: number)
	local s = u.s
	local cam = u.play.camGame
	if frame == 25 then
		s.stat.alpha = 1
	elseif frame == 43 then
		s.stat.alpha = 0
	elseif frame == 92 then
		u:tween("red", s.red, { alpha = 1 }, 0.78)
	elseif frame == 117 or frame == 185 then
		u:tween("red", s.red, {}, 0)
		s.red.alpha = 0
	elseif frame == 161 then
		s.red.alpha = 1
	elseif frame == 230 then
		s.eas.alpha = 1
	elseif frame == 256 then
		s.eas.alpha = 0
	end
	if frame == 0 then
		cam:shake(0.01, 0.3)
	elseif frame == 117 then
		cam:shake(0.015, 0.2)
	elseif frame == 161 then
		cam:shake(0.02, 0.25)
	end
end

------------------------------------------------------------------------ Hollow (data/hollow/script.lua)

Scripts["hollow-unofficial"] = {
	start = function(u: any)
		local play = u.play
		local s = u.s
		-- the game starts black and the HUD hidden; four drawings flash up over the first 32 steps
		u.gameBlack.alpha = 1
		play.hudAlpha = 0
		s.renders = {}
		for i = 1, 4 do
			local r = Sprite.image(play.overlayLayer, PIC .. "hollowintro" .. i, Color3.new(0, 0, 0), Vector2.new(GAME_W, GAME_H))
			r.x, r.y = 0, 0
			s.renders[i] = overSprite(u, r, 1999020 + i)
		end
		s.started = false
		-- hollow.hx: a blue sheet multiplied over the game at 25% (0x060d94), here as the same tint
		local k = 0.75
		s.tint = Color3.new(k + 0.25 * 6 / 255, k + 0.25 * 13 / 255, k + 0.25 * 148 / 255)
		tintAll(u, s.tint)
		u.tintBase = s.tint
		-- the robot, False Sonic and the badniks (Animate atlases in the world, scroll 0.7)
		local AnimateSprite = require(Funkin.Engine.AnimateSprite)
		local cityZ, floorZ = 10, 20
		local city, floor = prop(u, "city"), prop(u, "floor")
		if city and city.zIndex then
			cityZ = city.zIndex
		end
		if floor and floor.zIndex then
			floorZ = floor.zIndex
		end
		local function atlas(path: string, x: number, y: number, sc: number, z: number): any?
			local ok, a = pcall(AnimateSprite.new, play.gameLayer, "unoff/devoid/hollow/" .. path, path)
			if not ok or not a then
				return nil
			end
			a.x, a.y = x, y
			a.scaleX, a.scaleY = sc, sc
			a.scrollX, a.scrollY = 0.7, 0.7
			a.zIndex = z
			a.alpha = 0
			table.insert(u.under, a)
			return a
		end
		s.sonic = atlas("FalseSonicBro", 1952, 50, 0.7, cityZ - 1)
		if s.sonic then
			s.sonic:addByTimeline("go", 24, false)
		end
		s.bot = atlas("falsebot", 1600, 0, 0.5, (cityZ + floorZ) / 2)
		if s.bot then
			s.bot:addBySymbol("falseappear", "falseappear", 24, false)
			s.bot:addBySymbol("idle", "idle", 24, true)
		end
		s.badniks = {}
		for i = 1, 8 do
			local b = atlas("badnick", 500, 0, 0.5, (cityZ + floorZ) / 2 - 0.5)
			if b then
				for _, n in { "visorappear", "idlevisor", "murcielgao", "Símbolo 23", "abejorro" } do
					b:addBySymbol(n, n, 24, n ~= "visorappear")
				end
				table.insert(s.badniks, { spr = b, active = false, vx = 0, ax = 0, bob = { y = 0 }, dx = 0, dy = 0 })
			end
		end
		-- the opponent's after-images (steps 1568 to 1824)
		s.trails = {}
		s.nextTrail = 1
		s.hard = false
		s.spawning = false
	end,
	update = function(u: any, dt: number)
		local s = u.s
		local play = u.play
		if not s.started and Conductor.instance.songPosition >= 0 then
			s.started = true
			Scripts.hollowFlash(u, 1)
		end
		-- (characters that change keep the tint)
		for _, slot in { "boy", "dad", "girl" } do
			local ch = play.stage:getCharacter(slot)
			if ch then
				ch.color = s.tint
			end
		end
		for _, a in { s.sonic, s.bot } do
			if a and a.alpha > 0 then
				a:update(dt)
			end
		end
		if s.sonic and s.sonic.alpha > 0 and s.sonic:isAnimationFinished() then
			s.sonic.alpha = 0
			u:tween("hudAlpha", play, { hudAlpha = 1 }, 1)
		end
		if s.bot and s.bot.alpha > 0 then
			if s.botAppearing and s.bot:isAnimationFinished() then
				s.botAppearing = false
				s.bot:play("idle", true)
				s.botShift = { -25, -199 }
			end
			local sh = s.botShift or { 0, 0 }
			s.bot.x = 1600 - sh[1]
			s.bot.y = 0 - sh[2] + (s.botBob and s.botBob.y or 0)
		end
		for _, b in s.badniks do
			if b.active then
				local spr = b.spr
				spr:update(dt)
				b.vx += b.ax * dt
				b.x += b.vx * dt
				if b.visor and spr:isAnimationFinished() and spr:getCurrentAnimation() == "visorappear" then
					spr:play("idlevisor", true)
					b.ax = math.random(50, 100) * (if spr.flipX then 1 else -1)
					b.dx, b.dy = if spr.flipX then 218 else 25, 63
				end
				spr.x, spr.y = b.x + b.dx, b.y + b.bob.y + b.dy
			end
		end
		-- the after-images fade
		for i = #s.trails, 1, -1 do
			local t = s.trails[i]
			if t.box.a <= 0.001 then
				t.char:destroy()
				table.remove(s.trails, i)
			else
				t.char.alpha = t.box.a
				t.char:update(dt, Conductor.instance:stepLengthMs())
			end
		end
	end,
	render = function(u: any, camera: any)
		for _, t in u.s.trails or {} do
			t.char:render(camera)
		end
	end,
	opponentHit = function(u: any, _n: any)
		local step = Conductor.instance.currentStep
		if step >= 1568 and step < 1824 then
			Scripts.hollowTrail(u)
		end
	end,
	event = function(u: any, name: string, _v1: string, _v2: string)
		local play = u.play
		local s = u.s
		if name == "BG Freaks Expression" then
			-- the opponent's plain notes sing their "-hard" poses (on and off)
			s.hard = not s.hard
			local dad = play.stage:getCharacter("dad")
			if dad then
				dad.singSuffix = if s.hard then "-hard" else nil
			end
		elseif name == "Dadbattle Spotlight" then
			s.spawning = true
			Scripts.hollowBadnik(u)
		elseif name == "Trigger BG Ghouls" and s.bot then
			s.bot.alpha = 1
			s.bot:play("falseappear", true)
			s.botAppearing = true
			s.botShift = { 0, 0 }
			s.botBob = { y = 0 }
			local beat = Conductor.instance:beatLengthMs() / 250
			local function bob(to: number)
				u:tween("botBob", s.botBob, { y = to }, beat, require(Funkin.Engine.Clock).Ease.sineInOut)
				play.clock:wait(beat, function()
					if u.s == s then
						bob(20 - to)
					end
				end)
			end
			bob(20)
		elseif name == "Kill Henchmen" and s.sonic then
			u:tween("hudAlpha", play, { hudAlpha = 0.15 }, 1)
			s.sonic.alpha = 1
			s.sonic:play("go", true)
		elseif name == "section" and s.spawning then
			-- (each section: badniks gone off screen are freed, and one in four times another comes)
			for _, b in s.badniks do
				if b.active and (b.x < -700 or b.x > 3400) then
					b.active = false
					b.spr.alpha = 0
				end
			end
			if math.random() < 0.25 then
				Scripts.hollowBadnik(u)
			end
		end
	end,
	step = function(u: any, step: number)
		local play = u.play
		if step == 8 or step == 16 or step == 24 then
			Scripts.hollowFlash(u, step // 8 + 1)
		elseif step == 32 then
			if Preferences.flashingLights ~= false then
				u.fx:flash(Color3.new(1, 1, 1), 1, nil, true)
			end
			u.gameBlack.alpha = 0
			u:tween("hudAlpha", play, { hudAlpha = 1 }, 1)
		end
		if step == 528 or step == 784 or step == 1296 or step == 1552 then
			Scripts.common.fade(u, "BlackGraphicBehind", 0.6, 0.6)
		elseif step == 544 or step == 1056 or step == 1312 or step == 1824 then
			Scripts.common.fade(u, "BlackGraphicBehind", 0, 0.4)
		end
	end,
	reset = function(u: any)
		for _, t in (u.s and u.s.trails) or {} do
			t.char:destroy()
		end
	end,
}

-- spawnBadnick: one of the free badniks flies in from a side (a bee, a fish, a bat), or a visor robot
-- appears and drifts off
function Scripts.hollowBadnik(u: any)
	local s = u.s
	local free
	for _, b in s.badniks do
		if not b.active then
			free = b
			break
		end
	end
	if not free then
		return
	end
	local t = math.random(0, 3)
	local spr = free.spr
	free.active = true
	spr.alpha = 1
	spr.flipX = math.random() < 0.5
	free.y = math.random(50, 350)
	free.dx, free.dy = 0, 0
	free.ax, free.vx = 0, 0
	local f = spr.flipX
	if t == 0 or t == 3 then
		free.x = if f then (if t == 3 then 100 else -100) else (if t == 3 then 1700 else 2800)
	else
		free.x = if f then 2800 else -150
	end
	free.visor = t == 3
	if t < 3 then
		spr:play(({ "abejorro", "Símbolo 23", "murcielgao" })[t + 1], true)
		free.vx = math.random(100, 200) * (if f then -1 else 1) * (if t == 0 then -1 else 1)
	else
		spr:play("visorappear", true)
	end
	free.bob = { y = 0 }
	local beat = Conductor.instance:beatLengthMs() / 250
	local tag = "badnik" .. tostring(free)
	local function bob(to: number)
		if not free.active then
			return
		end
		u:tween(tag, free.bob, { y = to }, beat, require(Funkin.Engine.Clock).Ease.sineInOut)
		u.play.clock:wait(beat, function()
			if u.s == s then
				bob(20 - to)
			end
		end)
	end
	bob(20)
end

-- spawnTrail: a copy of the opponent where he stands, in his pose, fading from 0.8 over half a second
function Scripts.hollowTrail(u: any)
	local play = u.play
	local s = u.s
	local dad = play.stage:getCharacter("dad")
	if not dad or not dad.curName then
		return
	end
	if #s.trails >= 8 then
		local old = table.remove(s.trails, 1)
		old.char:destroy()
	end
	local Character = require(script.Parent.Character)
	local ok, c = pcall(Character.new, play.gameLayer, dad.charId, "dad")
	if not ok or not c then
		return
	end
	c.x, c.y = dad.x, dad.y
	c.flipX = dad.flipX
	c.scrollX, c.scrollY = dad.scrollX, dad.scrollY
	c.zIndex = (dad.zIndex or 100) - 1
	c.color = dad.color
	c:playAnimation(dad.curName, true)
	local entry = { char = c, box = { a = 0.8 } }
	table.insert(s.trails, entry)
	local Clock = require(Funkin.Engine.Clock)
	play.clock:tween(0.5, 0, 1, Clock.Ease.circOut, function(k)
		entry.box.a = 0.8 * (1 - k)
	end)
end

-- a drawing shows whole and fades out over a second (the one before it goes)
function Scripts.hollowFlash(u: any, i: number)
	for j, r in u.s.renders do
		r.visible = j == i
	end
	local r = u.s.renders[i]
	r.alpha = 1
	u:tween("render", r, { alpha = 0 }, 1, require(Funkin.Engine.Clock).Ease.quartOut)
end

------------------------------------------------------------------------ Hedge and Manual Blast (stages/hog.hx)

local function cubeOut(t: number): number
	t -= 1
	return t * t * t + 1
end

local HOG_DEBUG = {
	worlddying = "[ILLEGAL INSTRUCTION] THE ENVIRONMENT IS CORRUPTED AND IS BEING PREPARED FOR ELIMINATION.",
	delete1 = '[WARNING] ASSET "contents/HOG/images/bg/hedge/sky.webp" MAY BE CORRUPTED. PREPARING FOR ITS REMOVAL.',
	delete2 = '[WARNING] ASSET "contents/HOG/images/bg/hedge/mountains.webp" MAY BE CORRUPTED. PREPARING FOR ITS REMOVAL.',
	delete3 = '[WARNING] ASSET "contents/HOG/images/bg/hedge/prowler.webp" MAY BE CORRUPTED. PREPARING FOR ITS REMOVAL.',
	delete4 = '[WARNING] ASSET "contents/HOG/images/bg/hedge/waterfalls.webp" MAY BE CORRUPTED. PREPARING FOR ITS REMOVAL.',
	delete5 = '[WARNING] ASSET "contents/HOG/images/bg/hedge/hills.webp" MAY BE CORRUPTED. PREPARING FOR ITS REMOVAL.',
	delete6 = '[WARNING] ASSET "contents/HOG/images/bg/hedge/fists.webp" MAY BE CORRUPTED. PREPARING FOR ITS REMOVAL.',
	delete7 = '[WARNING] ASSET "contents/HOG/images/bg/hedge/foreground.webp" MAY BE CORRUPTED. PREPARING FOR ITS REMOVAL.',
	delete8 = '[WARNING] ASSET "assets/shared/images/characters/unofficialGF/spritemap1.webp" MAY BE CORRUPTED. PREPARING FOR ITS REMOVAL.',
	delete9 = '[WARNING] ASSET "contents/HOG/images/bg/hedge/floor.webp" MAY BE CORRUPTED. PREPARING FOR ITS REMOVAL.',
	delete10 = "[WARNING] THE ENVIRONMENT IS COMPLETELY CORRUPTED; THE ELIMINATION OF THE CODE BEGINS.",
}

-- the stage pictures of the scorched stage, by hog.hx's scorchedBG order (sky, mountains, waterfall,
-- mountain2, waterfall, exes, floor, fg)
local SCORCHED = { "sky", "mountains", "hogwaterfall", "mountain2", "hogwaterfall4", "exes", "floor", "fg" }

local function hogStart(u: any, mb: boolean)
	local play = u.play
	local s = u.s
	s.mb = mb
	s.sine = 0
	s.phase = "normal"
	s.tailsSuffix = ""
	s.labels, s.popups, s.dbg = {}, {}, {}
	local AnimateSprite = require(Funkin.Engine.AnimateSprite)
	local function atlas(path: string, x: number, y: number, sc: number, scroll: number): any?
		local ok, a = pcall(AnimateSprite.new, play.gameLayer, "unoff/hog/" .. path, path)
		if not ok or not a then
			return nil
		end
		a.x, a.y = x, y
		a.scaleX, a.scaleY = sc, sc
		a.scrollX, a.scrollY = scroll, scroll
		table.insert(u.under, a)
		return a
	end
	s.hill = atlas("bg/normal/hill", -850, -130, 1, 0.6)
	if s.hill then
		for _, n in { "normal", "creepy" } do
			s.hill:addBySymbol(n, n, 36, true)
		end
		for _, n in { "evil", "needle", "fatal", "starved", "nmi", "devoid" } do
			s.hill:addBySymbol(n, n, 24, false)
		end
		s.hill:play(if mb then "creepy" else "normal", true)
	end
	s.tails = atlas("characters/tailsatlas", -80, -100, 0.8, 0.8)
	if s.tails then
		for _, n in { "normalidle", "normalidle1", "normalidle2", "normalidle3", "normalidle4", "evilidle", "evilidleg1", "evilidleg2", "evilidleg3" } do
			s.tails:addBySymbol(n, n, 24, false)
		end
		s.tails:play("normalidle", true)
	end
	s.knux = atlas("characters/knuxatlas", 1350, 350, 1, 1)
	if s.knux then
		for _, n in { "normalidle", "evilidle", "evilidleg1", "evilidleg2", "evilidleg3" } do
			s.knux:addBySymbol(n, n, 24, false)
		end
		s.knux:play("normalidle", true)
	end
	-- the vignette (black, over everything, stronger as the song goes on)
	local vg = Sprite.image(play.overlayLayer, PIC .. "vg", Color3.new(0, 0, 0), Vector2.new(GAME_W, GAME_H))
	vg:setGraphicSize(GAME_W, GAME_H)
	vg:updateHitbox()
	vg.x, vg.y = 0, 0
	vg.color = Color3.new(0, 0, 0)
	s.vg = overSprite(u, vg, 1999000)
	s.vg.visible = true
	s.vg.alpha = 0
	if not mb then
		-- the glitch stage (ghhcselol)
		for _, g in { { "hedgebgg", -1 }, { "hedgefgg", 1 } } do
			local p = Sprite.image(play.gameLayer, PIC .. g[1], Color3.new(0, 0, 0), Vector2.new(3000, 2000))
			p.x, p.y = -930, -920
			p.zIndex = if g[2] < 0 then -100 else 1500
			p.alpha = 0
			table.insert(u.under, p)
			s[g[1]] = p
		end
	else
		-- the black sheet, the white behind everything once the world dies, the falling logos and
		-- the scrolling "illegal instruction" lines
		s.black = gameSheet(u, "HogBlack", Color3.new(0, 0, 0), 1999960)
		s.white = gameSheet(u, "HogWhite", Color3.new(1, 1, 1), -1000)
		s.logos = {}
		for _ = 1, 75 do
			local big = math.random() < 0.3
			local e = Sprite.image(play.gameLayer, PIC .. "mblogo", Color3.new(1, 1, 1), Vector2.new(30, 30))
			e:setGraphicSize(if big then 30 else 15, if big then 30 else 15)
			e:updateHitbox()
			e.scrollX, e.scrollY = 0.5 + math.random(), 0.5 + math.random()
			e.x, e.y = -1100 + math.random() * 3600, -850 + math.random() * 1650
			e.alpha = 0
			table.insert(u.under, e)
			table.insert(s.logos, {
				spr = e,
				shown = false,
				vy = (if big then 30 else 12) + math.random() * (if big then 30 else 18),
				phase = math.random() * math.pi * 2,
				sway = 6 + math.random() * 16,
				base = e.x,
			})
		end
		s.tiles = {}
		for row = 0, 1 do
			for i = 0, 14 do
				for j = 0, 2 do
					local t = Sprite.image(play.overlayLayer, PIC .. "mbillegal", Color3.new(0, 0, 0), Vector2.new(442, 14))
					t.scaleX, t.scaleY = 2.5, 2.5
					t:updateHitbox()
					t.color = Color3.new(0, 0, 0)
					t.pixelated = true
					overSprite(u, t, 1)
					t.visible = true
					t.alpha = 0
					table.insert(s.tiles, { spr = t, i = i, j = j, row = row })
				end
			end
		end
		s.tileBox = { a = 0 }
		s.tileT = 0
		-- the opponent starts with his -alt idle; his notes sing -alt for the first minute
		local dad = play.stage:getCharacter("dad")
		if dad then
			dad.idleSuffix = "-alt"
		end
	end
	s.modchart = 0
	s.glitch = false
	local opp, ply = play.opponentStrumline, play.playerStrumline
	opp.psychX0, ply.psychX0 = opp.x - 14, ply.x - 14
end

local function hogProp(u: any, name: string): any?
	return prop(u, name)
end

local function hogUpdate(u: any, dt: number)
	local play = u.play
	local s = u.s
	local cond = Conductor.instance
	s.sine += dt
	for _, a in { s.hill, s.tails, s.knux } do
		if a then
			a:update(dt)
		end
	end
	-- where the atlases stand among the stage pictures: the hill behind the floor, Tails just in
	-- front of it, Knuckles in front of the characters, behind the foreground
	spreadZ(u)
	local floor, fg = hogProp(u, "floor"), hogProp(u, "fg")
	if s.hill and floor then
		s.hill.zIndex = (floor.zIndex or 20) - 2
	end
	if s.tails and floor then
		s.tails.zIndex = (floor.zIndex or 20) + 2
		s.tails.x = -80 + math.cos(s.sine) * 30
		s.tails.y = -100 + math.sin(s.sine * 2) * 15
	end
	if s.knux and fg then
		s.knux.zIndex = (fg.zIndex or 400) - 2
	end
	-- the normal part: the sky sinks, the clouds and the warm light fade, the vignette comes in
	if s.phase == "normal" then
		local p = math.clamp(cond.songPosition / (197142.857142857 - cond:beatLengthMs() * 12), 0, 1)
		local sky = hogProp(u, "sky")
		if sky then
			s.skyY0 = s.skyY0 or sky.y
			sky.y = s.skyY0 + (-450 - -1100) * p
		end
		for _, pr in play.stage.props or {} do
			local n = pr.propName or ""
			if string.match(n, "^bd1__") or n == "bigcloud" then
				pr.alpha = 1 - p
			elseif string.find(pr.assetPath or "", "normal/overlay", 1, true) or n == "p0" then
				pr.alpha = 0.5 * (1 - p)
			end
		end
		s.vg.alpha = 0.0001 + (0.6 - 0.0001) * p
	end
	-- the first minute of Manual Blast: the opponent's notes sing -alt; after it Boyfriend's sing -mb
	if s.mb and s.phase ~= "glitch" then
		local early = cond.songPosition <= 60000
		local dad, boy = play.stage:getCharacter("dad"), play.stage:getCharacter("boy")
		if dad then
			dad.singSuffix = if early then "-alt" else dad.singSuffix
			if not early and dad.singSuffix == "-alt" then
				dad.singSuffix = nil
			end
		end
		if boy and not early then
			boy.singSuffix = "-mb"
			boy.altSingSuffix = "-mb-alt"
		end
	end
	if s.mb then
		if s.black then
			-- (Manual Blast's black sheet sits over the game, under the HUD)
			s.black.zIndex = 1999960
		end
		for _, l in s.logos do
			local e = l.spr
			if l.shown then
				l.phase += dt * 6
				e.y -= l.vy * dt * 6
				e.x = l.base + math.sin(l.phase * 0.9) * l.sway
				e.alpha = 0.5 + 0.3 * math.sin(l.phase * 2.3)
				if e.y < -850 then
					e.y = 800 + 5 + math.random() * 55
					l.base = -1100 + math.random() * 3600
				end
			else
				e.alpha = 0
			end
		end
		s.tileT += dt
		for _, t in s.tiles do
			local w, h = 442 * 2.5 + 36, 14 * 2.5 + 14
			local vx = if t.row == 0 then 250 else 200
			local x = ((t.j * w + s.tileT * vx) % (w * 3)) - w
			local y = ((t.i * h + s.tileT * 100 + (if t.row == 1 then 35 else 0)) % (h * 15)) - h
			t.spr.x, t.spr.y = x, y
			t.spr.alpha = s.tileBox.a
		end
	end
	-- the debug lines (Psych's debugPrint): red, at the top left, gone after a few seconds
	for i = #s.dbg, 1, -1 do
		local d = s.dbg[i]
		d.t -= dt
		if d.t <= 0 then
			d.label:Destroy()
			table.remove(s.dbg, i)
		else
			d.label.TextTransparency = if d.t < 1 then 1 - d.t else 0
			d.label.Position = UDim2.fromScale(0, (10 + (#s.dbg - i) * 18) / GAME_H)
		end
	end
	for i = #s.popups, 1, -1 do
		local p = s.popups[i]
		p.t -= dt
		if p.t <= 0 then
			p.spr.alpha = 0
			table.remove(s.popups, i)
		end
	end
end

local function hogDebug(u: any, text: string)
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.Code
	t.Text = text
	t.TextColor3 = Color3.new(1, 0, 0)
	t.TextScaled = true
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.Size = UDim2.fromScale(1, 16 / GAME_H)
	t.ZIndex = 1999990
	t.Parent = u.play.overlayLayer
	table.insert(u.s.labels, t)
	table.insert(u.s.dbg, { label = t, t = 6 })
end

-- a red "illegal instruction" line somewhere on the HUD for two seconds
local function hogIllegal(u: any)
	local play = u.play
	local ill = Sprite.image(play.overlayLayer, PIC .. "mbillegal", Color3.new(1, 1, 1), Vector2.new(442, 14))
	ill.pixelated = true
	ill.x, ill.y = math.random(0, GAME_W - 442), math.random(0, GAME_H - 14)
	overSprite(u, ill, 1500)
	ill.visible = true
	table.insert(u.s.popups, { spr = ill, t = 2 })
end

local function hogLanes(u: any, which: string, xs: { number }?, ys: { number }?, secs: number, angles: { number }?)
	local play = u.play
	for d = 0, 3 do
		local i = if which == "opp" then d else 4 + d
		local o = strumShift(u, i)
		o.angle = o.angle or 0
		local to = {}
		if xs then
			to.x = xs[d + 1]
		end
		if ys then
			to.y = ys[d + 1]
		end
		if angles then
			to.angle = angles[d + 1]
		end
		u:tween("hogLane" .. i, o, to, secs, cubeOut)
	end
	local _ = play
end

-- hog.hx's five strum layouts for Hedge's glitches
local function hogModchart(u: any, k: number)
	local play = u.play
	local opp, ply = play.opponentStrumline, play.playerStrumline
	local down = Preferences.downscroll
	local function oppX(lane: number): number
		return opp.psychX0 + 112 * lane
	end
	local function plyX(lane: number): number
		return ply.psychX0 + 112 * lane
	end
	if k == 0 then
		-- the opponent's arrows flip to the other side, in reverse order, their notes coming the other way
		local xs, ys = {}, {}
		for d = 0, 3 do
			xs[d + 1] = oppX(3 - d) - oppX(d)
			ys[d + 1] = if down then 50 - 570 else 570 - 50
		end
		hogLanes(u, "opp", xs, ys, 0.1)
		opp.downscroll = not down
	elseif k == 1 then
		local xo, xp = {}, {}
		for d = 0, 3 do
			xo[d + 1] = plyX(3 - d) - oppX(d)
			xp[d + 1] = oppX(3 - d) - plyX(d)
		end
		hogLanes(u, "opp", xo, nil, 0.1)
		if not play.middlescrolled then
			hogLanes(u, "ply", xp, nil, 0.1)
		end
	elseif k == 2 then
		local xs = {}
		for d = 0, 3 do
			xs[d + 1] = oppX(3 - d) - oppX(d)
		end
		hogLanes(u, "opp", xs, nil, 0.1)
	elseif k == 3 then
		local xs, ys, as = {}, {}, {}
		for d = 0, 3 do
			xs[d + 1] = math.random() * 400 - 200
			ys[d + 1] = math.random() * 400 - 200
			as[d + 1] = math.random() * 100 - 50
		end
		hogLanes(u, "opp", xs, ys, 3, as)
	else
		hogLanes(u, "opp", { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, 0.1, { 0, 0, 0, 0 })
		hogLanes(u, "ply", { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, 0.1, { 0, 0, 0, 0 })
		opp.downscroll = down
	end
end

local function hogEvent(u: any, name: string, v1: string, v2: string)
	local play = u.play
	local s = u.s
	local beat = Conductor.instance:beatLengthMs() / 1000
	local Ease = require(Funkin.Engine.Clock).Ease
	if name == "ghhcselol" and not s.mb then
		-- the glitch: the stage goes (Tails and Knuckles stay), its glitched copy shows, the arrows move
		s.glitch = not s.glitch
		for _, p in play.stage.props or {} do
			p.visible = not s.glitch
		end
		if s.hill then
			s.hill.visible = not s.glitch
		end
		s.hedgebgg.alpha = if s.glitch then 1 else 0
		s.hedgefgg.alpha = if s.glitch then 1 else 0
		if s.glitch then
			hogModchart(u, s.modchart)
			s.modchart += 1
		else
			hogModchart(u, 4)
		end
		for _, line in { play.playerStrumline, play.opponentStrumline } do
			local ks = line.kindStyles and line.kindStyles.unofffake
			if ks then
				ks.hidden = not s.glitch
			end
			for _, n in line.notes do
				n.multSpeed = if s.glitch then 0.8 + math.random() * 0.6 else nil
				if n.kind == "unofffake" or (n.noteData and n.noteData.kind == "unofffake") then
					n.alpha = if s.glitch then 1 else 0
				end
			end
		end
		return
	end
	if name == "section" then
		if s.phase == "evil" and s.lastSection ~= v1 then
			-- (zoom in on Boyfriend's sections, out on Scorched's)
			play.stageZoom = if v1 == "boy" then 0.7 else 0.47
		end
		s.lastSection = v1
		s.sections = (s.sections or 0) + 1
		local sec = s.sections
		if s.xdd and sec % 2 == 0 and s.hill then
			local list = { "needle", "fatal", "starved", "nmi", "devoid" }
			s.hill:play(list[math.random(1, 5)], true)
		end
		if s.phase == "glitch" then
			local girl, boy, dad = play.stage:getCharacter("girl"), play.stage:getCharacter("boy"), play.stage:getCharacter("dad")
			if girl then
				girl:playAnimation("idle-alt" .. math.random(1, 9), true, true)
			end
			if boy then
				boy.idleSuffix = if sec % 3 == 0 then "-mb-g1" elseif sec % 3 == 1 then "-mb-g2" else "-mb-alt-g"
				boy.singSuffix = if sec % 2 == 0 then "-mb-g1" else "-mb-g2"
				boy.altSingSuffix = "-mb-alt-g"
			end
			if dad then
				dad.idleSuffix = if sec % 3 == 0 then "-g1" elseif sec % 3 == 1 then "-g2" else "-g3"
				dad.singSuffix = dad.idleSuffix
			end
		end
		return
	end
	if name ~= "sexxxxxx" then
		return
	end
	local args = {}
	for a in string.gmatch(v2 or "", "[^,]+") do
		table.insert(args, (string.gsub(a, "^%s*(.-)%s*$", "%1")))
	end
	if v1 == "cinematicbars" then
		local secs = beat * (tonumber(args[2]) or 4)
		Scripts.common.event(u, "Cinematics (With HUD)", tostring(secs), if args[1] == "1" then "50" else "0")
	elseif v1 == "mbstart" then
		s.tailsSuffix = "1"
		s.phase = "transform"
		u:tween("hudAlpha", play, { hudAlpha = 0 }, beat * 4)
	elseif v1 == "tails1" or v1 == "tails2" or v1 == "tails3" then
		s.tailsSuffix = tostring(tonumber(string.sub(v1, 6)) + 1)
	elseif v1 == "fadeinmb" then
		u:tween("hogVg", s.vg, { alpha = 0.8 }, beat * 4)
		u:tween("hogBlack", s.black, { alpha = 1 }, beat * 4)
	elseif v1 == "darkflash" or v1 == "darkflashalt" then
		s.black.alpha = 0
		u:tween("hogBlack", s.black, { alpha = 1 }, beat * (if v1 == "darkflash" then 1 else 4))
	elseif v1 == "updateidles" then
		s.tailsSuffix = ""
		s.phase = "evil"
		local boy, girl = play.stage:getCharacter("boy"), play.stage:getCharacter("girl")
		if boy then
			boy.idleSuffix = "-mb"
		end
		if girl then
			girl.idleSuffix = "-g"
		end
		if s.hill then
			s.hill:play("evil", true)
			s.hill.x, s.hill.y = s.hill.x + 50, s.hill.y - 50
		end
	elseif v1 == "mbscorched" then
		u:tween("hudAlpha", play, { hudAlpha = 1 }, beat * 4)
		u:tween("hogBlack", s.black, { alpha = 0 }, beat * 4)
		local exes = prop(u, "exes")
		if exes then
			exes.alpha = 0
		end
		local over = prop(u, "p0")
		if over then
			over.alpha = 0
		end
	elseif v1 == "newcampositions" then
		play.stageZoom = 0.47
		play.currentCameraZoom = 0.47
	elseif v1 == "g2xd" then
		s.xdd = true
	elseif v1 == "g3xd" then
		for _, l in s.logos or {} do
			if math.random() < 0.15 then
				l.shown = true
			end
		end
	elseif v1 == "preglitch" then
		-- the HUD fades to white
		s.hudWhite = s.hudWhite or Sprite.solid(play.overlayLayer, Color3.new(1, 1, 1), GAME_W, GAME_H, "HogWhiteFade")
		overSprite(u, s.hudWhite, 1999500)
		s.hudWhite.visible = true
		s.hudWhite.alpha = 0
		u:tween("hudWhite", s.hudWhite, { alpha = 0x75 / 255 }, beat * 4)
	elseif v1 == "worlddying" then
		if s.hudWhite then
			u:tween("hudWhite", s.hudWhite, {}, 0)
			s.hudWhite.alpha = 0
		end
		if Preferences.flashingLights ~= false then
			u.fx:flash(Color3.new(1, 1, 1), 2, nil, true)
		end
		hogDebug(u, HOG_DEBUG.worlddying)
		s.phase = "glitch"
		s.white.alpha = 1
		for _, l in s.logos or {} do
			l.shown = true
		end
		local exes = prop(u, "exes")
		if exes then
			exes.alpha = 1
		end
	elseif HOG_DEBUG[v1] then
		hogDebug(u, HOG_DEBUG[v1])
		local secs = beat * 8
		local function fade(name: string)
			local p = prop(u, name)
			if p then
				u:tween("hogDel" .. name, p, { alpha = 0 }, secs)
			end
		end
		local function squash(obj: any, tag: string)
			if obj then
				u:tween("hogSq" .. tag, obj, { alpha = 0, scaleX = (obj.scaleX or 1) * 2, scaleY = 0.0001 }, secs)
			end
		end
		if v1 == "delete1" then
			fade(SCORCHED[1])
			u:tween("hogTiles", s.tileBox, { a = 1 }, 30)
		elseif v1 == "delete2" then
			fade(SCORCHED[2])
			fade(SCORCHED[5])
		elseif v1 == "delete3" then
			squash(s.tails, "tails")
		elseif v1 == "delete4" then
			fade(SCORCHED[3])
			fade(SCORCHED[4])
		elseif v1 == "delete5" then
			if s.hill then
				u:tween("hogHill", s.hill, { alpha = 0 }, secs)
			end
			squash(prop(u, "exes"), "exes")
		elseif v1 == "delete6" then
			squash(s.knux, "knux")
		elseif v1 == "delete7" then
			fade(SCORCHED[8])
		elseif v1 == "delete8" then
			local box = { a = 1 }
			s.girlFade = box
			u:tween("hogGirl", box, { a = 0 }, secs)
		elseif v1 == "delete9" then
			fade(SCORCHED[7])
		elseif v1 == "delete10" then
			for _, l in s.logos or {} do
				l.shown = false
			end
			u:tween("hudAlpha", play, { hudAlpha = 0 }, beat * 12)
			local box = { a = 1 }
			s.charsFade = box
			u:tween("hogChars", box, { a = 0 }, beat * 12)
		end
	elseif v1 == "scoretxt" then
		play.hud.scoreTextAlpha = 0
	elseif v1 == "hbbg" then
		if u.exe and u.exe.barFrame then
			u.exe.barFrame.alpha = 0
		end
	elseif v1 == "leftbar" then
		play.hud.hideRed = true
	elseif v1 == "rightbar" then
		play.hud.hideGreen = true
	elseif v1 == "combo" then
		play.hud.hideCombo = true
	elseif v1 == "scorchedicon" then
		play.hud.iconP2.alpha = 0
	elseif v1 == "bficon" then
		play.hud.iconP1.alpha = 0
	end
	local _ = Ease
end

local function hogBeat(u: any, beat: number)
	local s = u.s
	if beat % 2 ~= 0 then
		return
	end
	for _, pair in { { s.tails, true }, { s.knux, false } } do
		local a, isTails = pair[1], pair[2]
		if a and (a.alpha or 1) > 0 then
			local anim = "normalidle" .. (if isTails then s.tailsSuffix else "")
			if s.phase == "evil" then
				anim = "evilidle"
			elseif s.phase == "glitch" then
				anim = "evilidleg" .. math.random(1, 3)
			end
			if a:hasAnimation(anim) then
				a:play(anim, true)
			end
		end
	end
	if s.phase == "glitch" then
		local exes = prop(u, "exes")
		if exes and exes.play then
			pcall(exes.play, exes, "exes" .. math.random(1, 2), true)
		end
		if math.random() < 0.35 then
			hogIllegal(u)
		end
	end
end

local function hogHolds(u: any)
	-- the faded girl and characters (delete8, delete10)
	local s = u.s
	if s.girlFade then
		u.alphaHold.girl = s.girlFade.a
	end
	if s.charsFade then
		u.alphaHold.dad, u.alphaHold.boy = s.charsFade.a, s.charsFade.a
	end
end

local function hogReset(u: any)
	local s = u.s or {}
	for _, t in s.labels or {} do
		t:Destroy()
	end
	local play = u.play
	if play.hud then
		play.hud.hideRed, play.hud.hideGreen, play.hud.hideCombo = nil, nil, nil
	end
	local opp = play.opponentStrumline
	if opp then
		opp.downscroll = Preferences.downscroll
	end
end

for _, id in { "hedge-unofficial", "manual-blast-unofficial" } do
	local mb = id == "manual-blast-unofficial"
	Scripts[id] = {
		start = function(u: any)
			hogStart(u, mb)
		end,
		update = function(u: any, dt: number)
			hogUpdate(u, dt)
			hogHolds(u)
		end,
		beat = hogBeat,
		event = hogEvent,
		opponentHit = function(u: any, n: any)
			if u.s.phase ~= "glitch" and n.noteData and n.noteData.kind == "Glitch Anim" and math.random() < 0.35 then
				hogIllegal(u)
			end
		end,
		reset = hogReset,
	}
end

------------------------------------------------------------------------ Gotta Go (stages/gottago.hx)

------------------------------------------------------------------------ Yourself (data/yourself/script.lua,
-- modchart.lua, splitscreen.lua; stages/yourself.lua)

local function cubeIn(t: number): number
	return t * t * t
end
local function cubeOutY(t: number): number
	local q = t - 1
	return q * q * q + 1
end
local function smoothStepInOut(t: number): number
	return t * t * (3 - 2 * t)
end

local YOUR_NORMAL = { "back0", "back1", "norm1", "broken4", "norm2", "norm3", "norm4", "norm5", "broken5", "norm6",
	"broken1", "broken2", "broken3", "norm7", "potinas", "cortinas", "luces" }
local YOUR_BG2 = { "oberlai1", "build1", "build2", "piso", "oberlai" }
-- buddies: { picture, x, y, scale, picture size, flipX }
local YOUR_BUDDIES = {
	{ 1, 1650, 850, 0.2, 788, 942 },
	{ 2, 2040, 880, 0.25, 765, 835 },
	{ 3, 1470, 940, 0.26, 976, 708 },
	{ 4, 1780, 960, 0.28, 732, 565 },
	{ 5, 1210, 990, 0.3, 924, 832 },
	{ 6, 2090, 1000, 0.35, 710, 628, true },
	{ 7, 1640, 1050, 0.35, 1000, 634 },
}
-- the glass's reflections: Character copies of the opponent's poses (sillybg1-4)
local YOUR_SILLY = { { "sillybg-unoff", 1640, 610 }, { "sillybg-unoff", 1470, 610 }, { "sillybg-unoff", 1810, 610 },
	{ "mirror-lookbg-unoff", 1040, 720, "-alt" } }

local function yourLineY(): number
	return if Preferences.downscroll then GAME_H - 150 else 50
end

-- every arrow's place as Psych has it (0-3 the opponent's, 4-7 the player's), turned into the port's
-- per-lane shifts each frame
local function yourLane(u: any, i: number): any
	return u.s.lanes[i]
end

local function yourDefaultX(u: any, i: number): number
	local line = if i < 4 then u.play.opponentStrumline else u.play.playerStrumline
	return line.psychX0 + 112 * (i % 4)
end

local function yourTweenLane(u: any, i: number, props: { [string]: number }, secs: number, ease: any, tag: string)
	u:tween("yourLane" .. tag .. i, yourLane(u, i), props, secs, ease)
end

local function yourPanelStep(u: any)
	local s = u.s
	local sp = s.split
	if not sp or not sp.enabled then
		return
	end
	local play = u.play
	local cam = play.camGame
	local dad, boy = play.stage:getCharacter("dad"), play.stage:getCharacter("boy")
	if not dad or not boy then
		return
	end
	local z = cam.zoom or 1
	sp.left.zoom = z + sp.zoomOff * (play.viewScale or 1)
	sp.right.zoom = z
	-- (splitscreen.lua's getCharacterCameraPos: the middle of the character, +150 / -100 for the
	-- opponent, -100 / -100 for Boyfriend, and each one's camera_position: bf.json's 60 / -30, mirror
	-- look2's 160 / -100)
	local function camPos(c: any, player: boolean): (number, number)
		if not c.yourMid or c.yourMidId ~= c.charId then
			local l, t, r, b = c:visualBox()
			if l then
				c.yourMid = { (l + r) / 2, (t + b) / 2 }
				c.yourMidId = c.charId
			end
		end
		local m = c.yourMid or { c.x, c.y }
		if player then
			return m[1] - 100 - 60, m[2] - 100 - 30
		end
		return m[1] + 150 + 160, m[2] - 100 - 100
	end
	local dx, dy = camPos(dad, false)
	local bx, by = camPos(boy, true)
	if sp.followX then
		-- (camFollowYour / camFollowBF move against the game camera's own scroll, as the mod has them; the
		-- left one 250 further left, where the video at 0:20 has the reflection)
		sp.left.targetX = -cam.scrollX + 1350 + dx + sp.offX - 250
		sp.left.targetY = cam.scrollY - 790 + dy + sp.offY
		sp.right.targetX = -cam.scrollX + 1350 + bx + 160
		sp.right.targetY = cam.scrollY - 790 + by + 100
	else
		sp.left.targetX, sp.left.targetY = dx + sp.offX, dy + sp.offY
		sp.right.targetX, sp.right.targetY = bx + 160, by + 100
	end
end

Scripts["yourself-unofficial"] = {
	start = function(u: any)
		local play = u.play
		local s = u.s
		s.copies = {}
		-- script.lua onCreatePost: every arrow off screen (y 800 with downscroll, -500 without), both rows in
		-- the middle with a gap, the bar, icons and score hidden; onSongStart: the opponent's arrows
		-- see-through, the game black
		play.hud.barAlpha, play.hud.scoreTextAlpha = 0, 0
		u.gameBlack.alpha = 1
		local opp, ply = play.opponentStrumline, play.playerStrumline
		opp.psychX0, ply.psychX0 = opp.x - 14, ply.x - 14
		local corners = gapCorners()
		local off = if Preferences.downscroll then 800 else -500
		s.lanes = {}
		for i = 0, 7 do
			s.lanes[i] = { x = corners[i % 4 + 1], y = off, a = if i < 4 then 0 else 1 }
		end
		s.oppScale = 1
		-- (the opponent's notes stay hidden until step 800)
		opp.notesAlpha = 0
		-- the stage: the opponent stands inside the mirror (behind 3-reflection)
		s.dadId = nil
		-- the buddies behind the mirror, hidden until showBuddies (the first, "og", at full alpha then)
		s.buddies = {}
		for _, b in YOUR_BUDDIES do
			local p = Sprite.image(play.gameLayer, PIC .. "yourbuddie" .. b[1], Color3.new(1, 1, 1), Vector2.new(b[5], b[6]))
			p.scaleX, p.scaleY = b[4], b[4]
			p.x, p.y = b[2], b[3]
			p.flipX = b[7] == true
			p.zIndex = 63
			p.alpha = 0
			p.shown = false
			p.full = if b[1] == 1 then 1 else 0
			table.insert(u.under, p)
			s.buddies[b[1]] = p
		end
		-- the spotlight (x at the opponent's x + 450 as the stage was made)
		local spot = Sprite.image(play.gameLayer, PIC .. "yourspotlight", Color3.new(1, 1, 1), Vector2.new(842, 624))
		spot.scaleX, spot.scaleY = 1, 3
		spot.x, spot.y = 520 + 450, 220
		spot.zIndex = 410
		spot.alpha = 0
		table.insert(u.under, spot)
		s.spot = spot
		-- the reflections in the glass (createInstance objects.Character), see-through until tweenInstancesAlpha
		local Character = require(script.Parent.Character)
		for _, c in YOUR_SILLY do
			local ok, ch = pcall(Character.new, play.gameLayer, c[1], "dad")
			if ok and ch then
				ch:placeOnStage({ position = { c[2], c[3] }, zIndex = 45 })
				ch.alpha = 0
				table.insert(s.copies, { char = ch, suffix = c[4] or "" })
			end
		end
		-- splitscreen.lua: camLeft (the reflection) and camRight (Boyfriend), each half the screen,
		-- hidden until revealYourself
		local left = { x = 0, w = GAME_W / 2, zoom = 1, absolute = true, targetX = 0, targetY = 0, zBase = 1999990, zOrder = 1, visible = false }
		local right = { x = GAME_W / 2, w = GAME_W / 2, zoom = 1, absolute = true, targetX = 0, targetY = 0, zBase = 1999990, zOrder = 2, visible = false }
		play.extraPanels = { left, right }
		s.split = { left = left, right = right, zoomOff = 0, followX = true, offX = -160, offY = 110, enabled = true }
		s.waveOn, s.sweepOn = false, false
	end,

	update = function(u: any, dt: number)
		local play = u.play
		local s = u.s
		if not s.lanes then
			return
		end
		local Conductor2 = Conductor.instance
		-- the lanes: Psych's places as the port's shifts (a shrunken row's lanes kept where Psych has them)
		spreadZ(u)
		local lineY = yourLineY()
		for i = 0, 7 do
			local line = if i < 4 then play.opponentStrumline else play.playerStrumline
			local o = strumShift(u, i)
			local l = s.lanes[i]
			local d = i % 4
			local comp = if i < 4 then d * 112 * (1 - s.oppScale) else 0
			o.x = l.x - (line.psychX0 + 112 * d) + comp
			o.y = l.y - lineY
			o.alpha = l.a
		end
		play.opponentStrumline.modScaleX = if s.oppScale ~= 1 then s.oppScale else nil
		play.opponentStrumline.modScaleY = if s.oppScale ~= 1 then s.oppScale else nil
		-- the opponent's notes show from step 800
		if Conductor2.currentStep >= 800 then
			play.opponentStrumline.notesAlpha = nil
		end
		-- the opponent inside the mirror, until the character change puts him beside Boyfriend
		local dad = play.stage:getCharacter("dad")
		if dad then
			if s.dadId == nil then
				s.dadId = dad.charId
			end
			if dad.charId ~= s.dadId then
				dad.zIndex = 299
			else
				dad.zIndex = 29
			end
		end
		-- the reflections copy the opponent's pose (without -mini; the mirror one its -alt)
		local step = Conductor2:stepLengthMs()
		for _, cp in s.copies do
			local c = cp.char
			if c.alpha > 0 and dad and dad.curName then
				local name = string.gsub(dad.curName, "%-mini", "") .. cp.suffix
				if c.curName ~= name and c:hasAnimation(name) then
					c.canPlayOtherAnims = true
					c:playAnimation(name, true, true)
				end
				c:update(dt, step)
			end
		end
		-- the girl (gf.visible false) stays hidden until the second stage
		if not s.girlShown then
			local girl = play.stage:getCharacter("girl")
			if girl then
				girl.alpha = 0
			end
		end
		-- the buddies: all shown once the first is called
		for _, b in s.buddies do
			b.alpha = if b.shown then b.full else 0
		end
		-- camLeft and camRight follow their own points
		yourPanelStep(u)
	end,

	render = function(u: any, camera: any)
		for _, cp in u.s.copies or {} do
			if cp.char.alpha > 0 then
				cp.char:render(camera)
			elseif cp.char.setVisible then
				cp.char:setVisible(false)
			end
		end
	end,

	event = function(u: any, name: string, v1: string, v2: string)
		local play = u.play
		local s = u.s
		local Ease = require(Funkin.Engine.Clock).Ease
		local crochet = Conductor.instance:beatLengthMs()
		local sp = s.split
		if name == "Yourself SplitScreen" and sp then
			local left, right = sp.left, sp.right
			if v1 == "desactivatefirst" then
				u:tween("yourZoomOff", sp, { zoomOff = 0.3 }, crochet * 16 / 1000, cubeIn)
			elseif v1 == "yourselfmirror" then
				u:tween("yourLeftW", left, { w = GAME_W }, crochet * 8 / 1000, cubeOutY)
				u:tween("yourZoomOff", sp, { zoomOff = 0 }, crochet * 10 / 1000, smoothStepInOut)
				u:tween("yourRightX", right, { x = GAME_W + 50 }, crochet * 8 / 1000, cubeOutY)
				local z0 = play.currentCameraZoom
				play.currentCameraZoom = z0 + 0.3
				u:tween("yourCamZoom", play, { currentCameraZoom = z0 }, crochet * 4 / 1000, cubeOutY)
				sp.offX, sp.offY = -100, 150
				sp.followX = false
			elseif v1 == "lolxd" then
				left.visible, right.visible = false, false
			elseif v1 == "yourselfagain" then
				sp.offX = -50
				left.x, left.w = -GAME_W / 2, GAME_W / 2
				left.visible = true
				u:tween("yourLeftX", left, { x = 0 }, crochet * 4 / 1000, cubeOutY)
			elseif v1 == "fuckingyeah" or v1 == "freakingyeah" then
				-- (startTween's ease comes as a word where Psych wants options: no ease)
				u:tween("yourLeftW", left, { w = GAME_W }, crochet * 6 / 1000)
				u:tween("yourZoomOff", sp, { zoomOff = 0.3 }, crochet * 6 / 1000, cubeIn)
			elseif v1 == "byecamera" then
				left.visible = false
				sp.enabled = false
			end
			return
		end
		if name == "Set Property" then
			if v1 == "camVideo.alpha" and tonumber(v2) == 0 then
				u:clearVideos()
			elseif v1 == "camZoomingMult" then
				if tonumber(v2) == 0 then
					s.zoomRate = s.zoomRate or play.cameraZoomRate
					play.cameraZoomRate = 0
				elseif s.zoomRate then
					play.cameraZoomRate = s.zoomRate
					s.zoomRate = nil
				end
			elseif v1 == "spotlight1.scale.x" then
				s.spot.scaleX = tonumber(v2) or 1
			elseif v1 == "spotlight1.scale.y" then
				s.spot.scaleY = tonumber(v2) or 1
			elseif v1 == "spotlight1.alpha" then
				s.spot.alpha = tonumber(v2) or 0
			end
			return
		end
		if name == "Cinematics (With HUD)" then
			-- modchart.lua's shiftForBars: the (shrunken) opponent's arrows go to the bar's edge
			local secs = tonumber(v1) or 1
			local dist = tonumber(v2) or 0
			if dist > 0 and not s.barShift then
				s.barShift = {}
				local inset = dist + 10
				local h, vis = 112, 112 * 0.6
				for i = 0, 3 do
					local l = s.lanes[i]
					s.barShift[i] = l.y
					local to = if l.y + h / 2 > GAME_H / 2 then GAME_H - inset - (h + vis) / 2 else inset - (h - vis) / 2
					yourTweenLane(u, i, { y = to }, secs, Ease.quadOut, "Y")
				end
			elseif dist <= 0 and s.barShift then
				for i = 0, 3 do
					yourTweenLane(u, i, { y = s.barShift[i] }, secs, Ease.quadIn, "Y")
				end
				s.barShift = nil
			end
			return
		end
		if name ~= "yourselfEvents" then
			return
		end
		local lineY = yourLineY()
		local hud = play.hud
		if v1 == "startMiddleScroll" then
			for i = 0, 3 do
				s.lanes[i].a = 0
				yourTweenLane(u, i, { y = lineY }, 5 + i * 0.5, smootherStepOut, "Y")
			end
			for i = 4, 7 do
				yourTweenLane(u, i, { y = lineY }, 3 + i * 0.5, smootherStepOut, "Y")
			end
		elseif v1 == "revealYourself" then
			u:tween("gameBlack", u.gameBlack, { alpha = 0 }, 0.7)
			if sp then
				sp.left.visible, sp.right.visible = true, true
			end
			u:clearVideos()
		elseif v1 == "fadeHUD" then
			if v2 == "appear" then
				u:tween("hudAlpha", play, { hudAlpha = 1 }, 1)
				u:tween("yourBar", hud, { barAlpha = 1, scoreTextAlpha = 1 }, 3)
			else
				u:tween("yourBar", hud, { barAlpha = 0, scoreTextAlpha = 0 }, 1)
			end
		elseif v1 == "fadeNotes" then
			for i = 4, 7 do
				yourTweenLane(u, i, { a = 1 }, 3 + (i - 4) * 0.5, smootherStepOut, "A")
			end
		elseif v1 == "separateNotes" then
			for i = 0, 3 do
				yourTweenLane(u, i, { a = 1 }, 3 + i * 0.5, smootherStepOut, "A")
				yourTweenLane(u, i, { x = yourDefaultX(u, i) }, 6 + i * 0.2, Ease.backOut, "X")
			end
			for i = 4, 7 do
				yourTweenLane(u, i, { x = yourDefaultX(u, i) }, 6 + (i - 4) * 0.2, Ease.backOut, "X")
			end
		elseif v1 == "changeIcon" then
			pcall(function()
				hud:setOpponentIcon("unoffminilook")
			end)
		elseif v1 == "setCamHUDAlpha" then
			play.hudAlpha = tonumber(v2) or 1
		elseif v1 == "tweenCamHUDAlphaDown" then
			u:tween("hudAlpha", play, { hudAlpha = tonumber(v2) or 0 }, 0.65)
		elseif v1 == "fadeGameBro" then
			u:tween("gameBlackOther", u.gameBlack, { alpha = 1 }, 2)
		elseif v1 == "brokenStage" then
			for _, n in { "norm2", "norm3", "norm4", "norm5", "norm6", "luces" } do
				local p = prop(u, n)
				if p then
					p.alpha = 0
					p.removed = true
				end
			end
			for _, n in { "broken1", "broken2", "broken3", "broken4", "broken5" } do
				local p = prop(u, n)
				if p then
					p.alpha = 1
				end
			end
		elseif v1 == "showBuddies" then
			for _, b in s.buddies do
				b.shown = true
			end
			local k = tonumber(string.match(v2 or "", "(%d+)$"))
			if k and s.buddies[k] then
				s.buddies[k].full = 1
			end
		elseif v1 == "tweenInstancesAlpha" then
			if Conductor.instance.currentBeat < 272 then
				play.camGame:shake(0.01, 0.1)
				play.camHUD:shake(0.005, 0.1)
			else
				for k, cp in s.copies do
					u:tween("yourCopy" .. k, cp.char, { alpha = tonumber(v2) or 0 }, 2)
				end
			end
		elseif v1 == "lightsInteraction" then
			local spot = s.spot
			spot.zIndex = 1999975
			if v2 == "dad" then
				u:tween("yourSpotSX", spot, { scaleX = 1 }, 0.6, Ease.circOut)
			elseif v2 == "dadAgain" then
				spot.x -= 1000
				u:tween("yourSpotSX", spot, { scaleX = 1 }, 0.6, Ease.circOut)
			elseif v2 == "fade" then
				u:tween("yourSpotSX", spot, { scaleX = 0 }, 0.6, Ease.circIn)
			elseif v2 == "bf" or v2 == "boy" then
				spot.x += 1000
				u:tween("yourSpotSX", spot, { scaleX = 1 }, 0.6, Ease.circOut)
			elseif v2 == "tweenToBF" or v2 == "tweenToBOY" then
				u:tween("yourSpotX", spot, { x = spot.x + 1000 }, 0.6, Ease.circOut)
			end
		elseif v1 == "showOffNewStage" then
			for _, n in YOUR_NORMAL do
				local p = prop(u, n)
				if p then
					p.alpha = 0
				end
			end
			for _, n in YOUR_BG2 do
				local p = prop(u, n)
				if p then
					p.alpha = if n == "oberlai1" then 0.5 else 1
				end
			end
			local girl = play.stage:getCharacter("girl")
			if girl then
				girl.alpha = 1
			end
			s.girlShown = true
			u.gameBlack.alpha = 0
			s.spot.alpha = 0
		elseif v1 == "fadeBG" then
			for _, n in YOUR_BG2 do
				local p = prop(u, n)
				if p then
					u:tween("prop " .. n, p, { alpha = 0 }, 10)
				end
			end
			local girl = play.stage:getCharacter("girl")
			if girl then
				u:tween("yourGirl", girl, { alpha = 0 }, 10)
			end
			for _, n in YOUR_NORMAL do
				local p = prop(u, n)
				if p and not p.removed then
					u:tween("prop " .. n, p, { alpha = if n == "potinas" then 0 else 1 }, 10)
				end
			end
		elseif v1 == "cortinasBro" then
			local p = prop(u, "potinas")
			if p then
				u:tween("prop potinas", p, {}, 0)
				p.alpha = 1
				if p.play then
					p:play("close", true)
				end
			end
		elseif v1 == "modchart1" then
			local secs = crochet / 250
			for i = 0, 3 do
				if i < 2 then
					yourTweenLane(u, i + 4, { x = yourDefaultX(u, i + 2) }, secs, cubeIn, "X")
				else
					yourTweenLane(u, i + 4, { x = yourDefaultX(u, 4 + i - 2) }, secs, cubeIn, "X")
					yourTweenLane(u, i, { x = yourDefaultX(u, 4 + i) }, secs, cubeIn, "X")
				end
			end
		elseif v1 == "modchart1dot5" then
			local secs = crochet / 250
			for i = 0, 3 do
				if i < 2 then
					yourTweenLane(u, i, { x = yourDefaultX(u, 4 + i + 2) }, secs, cubeIn, "X")
					yourTweenLane(u, i + 4, { x = yourDefaultX(u, 4 + i) }, secs, cubeIn, "X")
				else
					yourTweenLane(u, i, { x = yourDefaultX(u, i) }, secs, cubeIn, "X")
					yourTweenLane(u, i + 4, { x = yourDefaultX(u, i - 2) }, secs, cubeIn, "X")
				end
			end
		elseif v1 == "modchart2" then
			for i = 0, 7 do
				yourTweenLane(u, i, { x = yourDefaultX(u, i), y = lineY }, 0.8, Ease.cubeInOut, "XY")
				u:tween("yourLaneX" .. i, {}, {}, 0)
				u:tween("yourLaneY" .. i, {}, {}, 0)
			end
		elseif v1 == "modchartstart" then
			-- the opponent's row shrinks to 0.6 and goes half see-through; the player's sinks to the
			-- screen's edge (the wave has no room there: its height comes to 0) and sweeps side to side
			u:tween("yourOppScale", s, { oppScale = 0.6 }, 0.8, Ease.cubeInOut)
			for i = 0, 3 do
				yourTweenLane(u, i, { a = 0.5 }, 0.8, Ease.cubeInOut, "A")
			end
			local low = if Preferences.downscroll then GAME_H - 112 else 0
			for i = 4, 7 do
				yourTweenLane(u, i, { y = low }, 0.8, Ease.cubeInOut, "Y")
			end
			s.sweepOn = true
			Scripts.yourSweep(u, true)
		elseif v1 == "endmodchart" then
			s.sweepOn = false
			u:tween("yourOppScale", s, {}, 0)
			s.oppScale = 1
			for i = 0, 3 do
				yourTweenLane(u, i, { a = 1 }, 0.8, Ease.cubeInOut, "A")
			end
			for i = 4, 7 do
				yourTweenLane(u, i, { x = yourDefaultX(u, i), y = lineY }, 0.8, Ease.cubeInOut, "XY")
				u:tween("yourLaneX" .. i, {}, {}, 0)
				u:tween("yourLaneY" .. i, {}, {}, 0)
			end
		end
	end,

	reset = function(u: any)
		local play = u.play
		for _, cp in u.s.copies or {} do
			cp.char:destroy()
		end
		for _, q in play.extraPanels or {} do
			if q.clip then
				q.clip:Destroy()
			end
		end
		play.extraPanels = nil
		local opp = play.opponentStrumline
		if opp then
			opp.notesAlpha = nil
			opp.modScaleX, opp.modScaleY = nil, nil
		end
		if u.s.zoomRate then
			play.cameraZoomRate = u.s.zoomRate
		end
	end,
}

-- modchart.lua's startPlayerSweep: the player's row slides to the screen's right edge or its left in 2
-- seconds (sineInOut), then back the other way, while the sweep is on
function Scripts.yourSweep(u: any, toRight: boolean)
	local s = u.s
	if not s.sweepOn then
		return
	end
	local Ease = require(Funkin.Engine.Clock).Ease
	local width = 112 * 3 + 110
	local left = if toRight then GAME_W - width else 0
	for d = 0, 3 do
		yourTweenLane(u, 4 + d, { x = left + 112 * d }, 2, Ease.sineInOut, "X")
	end
	u.play.clock:wait(2, function()
		if s.sweepOn and u.s == s then
			Scripts.yourSweep(u, not toRight)
		end
	end)
end

Scripts["gotta-go-unofficial"] = {
	start = function(u: any)
		local play = u.play
		-- onCountdownStarted: the opponent's arrows go into the world, far off to the left (and their
		-- notes with them); the player's four spread out with a wide gap in the middle
		play.opponentStrumline.hidden = true
		local ply = play.playerStrumline
		if not play.middlescrolled then
			ply.psychX0 = ply.x - 64 + 50
			laneShift(ply, gapCorners())
		end
		local layer = play.overlayLayer
		-- the lyrics: a 10-frames-a-second animation, 1.8 times bigger, at (-280, 0)
		local lyr = Sprite.atlas(layer, PIC .. "gottagolyrics", "GottaGoLyrics")
		lyr:addByPrefix("idle", "gottagolyrics", 10, false)
		lyr.scaleX, lyr.scaleY = 1.8, 1.8
		lyr:updateHitbox()
		lyr.x, lyr.y = -280, 0
		lyr.pixelated = true
		u.s.lyrics = overSprite(u, lyr, 1999000)
		-- the "illegal instruction" line, 3 times bigger, somewhere in the lower left
		local ill = Sprite.image(layer, PIC .. "illegalinstruction", Color3.new(1, 1, 1), Vector2.new(194, 7))
		ill.scaleX, ill.scaleY = 3, 3
		ill:updateHitbox()
		ill.pixelated = true
		-- (FlxG.random.float(100, 640 - its width): the range runs backwards, from 58 to 100)
		local function between(a: number, b: number): number
			return math.min(a, b) + math.random() * math.abs(b - a)
		end
		ill.x = between(100, GAME_W / 2 - 194 * 3)
		ill.y = between(GAME_H / 2, GAME_H - 21 - 100)
		u.s.illegal = overSprite(u, ill, 1999001)
		u.s.black = black(u, 1998000)
		u.s.saved = nil
	end,

	event = function(u: any, name: string, v1: string, _v2: string)
		if name ~= "gottaEvents" then
			return
		end
		local play = u.play
		local hud = play.hud
		local s = u.s
		local misses = tostring(play.tallies and play.tallies.missed or 0)
		if v1 == "fadeback" then
			-- (a red flash, the sky speeds up)
			if Preferences.flashingLights ~= false then
				u.fx:flash(Color3.fromRGB(255, 0, 0), 1, nil, true)
			end
			u.vxOverride = -2000
		elseif v1 == "pauseshit" then
			s.illegal.visible = true
			u.vxOverride = 0
		elseif v1 == "blackshit" then
			s.illegal.visible = false
			s.black.visible = true
		elseif v1 == "resumeshit" then
			s.black.visible = false
			u.vxOverride = -2500
		elseif v1 == "lyricslol" then
			s.lyrics.visible = true
			s.lyrics:play("idle", true)
		elseif v1 == "end" then
			s.black.visible = true
		elseif v1 == "l1" then
			-- the score line sings along (the window title's words aren't shown)
			s.saved = { tostring(math.floor(play.songScore or 0)), misses }
			if hud then
				hud.scoreOverride = "It's: " .. s.saved[1] .. " | Misses: " .. misses
			end
		elseif hud and s.saved then
			local line = ({
				l2 = "It's: gone | Misses: " .. misses,
				l3 = "It's: gone | to: " .. misses,
				l4 = "It's: gone | to: plan?",
				l8 = "Come | to: plan?",
				l9 = "Come With: plan?",
				l10 = "Come With Me...",
				l11 = "FAS",
				l12 = "FASTER!",
			})[v1]
			if line then
				hud.scoreOverride = line
			end
			if v1 == "l11" then
				s.lyrics.x += 80
			elseif v1 == "l0" then
				hud.scoreOverride = nil
			end
		end
	end,
}

return Scripts
