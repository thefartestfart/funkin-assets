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
		if v1 == "flashBack" then
			-- tooslow.hx: the flashback's pictures fade in over 2 seconds while the stage's own (but Tails'
			-- eyes) fade out; "fade" brings the stage back over 4. The two are separate stages here (the
			-- ChangeStage just before), so both are drawn together until the fade is over.
			local st = play.stage
			local back = v2 == "fade"
			local newId = if back then "tooSlowUnoff" else "tooSlowFlashbackUnoff"
			local oldId = if back then "tooSlowFlashbackUnoff" else "tooSlowUnoff"
			if st.id ~= newId then
				st:swapStage(newId)
			end
			local newProps, oldProps = st.propSets[newId], st.propSets[oldId]
			if not (newProps and oldProps) then
				return
			end
			local dur = if back then 4 else 2
			local both = {}
			for _, p in newProps do
				table.insert(both, p)
				if p.propName ~= "ojos_tails" then
					p.alpha = 0
					u:tween("fbIn " .. tostring(p.propName), p, { alpha = 1 }, dur)
				end
			end
			for _, p in oldProps do
				if p.propName ~= "ojos_tails" then
					table.insert(both, p)
					p.alpha = 1
					u:tween("fbOut " .. tostring(p.propName), p, { alpha = 0 }, dur)
				end
			end
			st.props = both
			s.fbToken = (s.fbToken or 0) + 1
			local token = s.fbToken
			play.clock:wait(dur, function()
				if s.fbToken ~= token or st.props ~= both then
					return
				end
				st.props = newProps
				for _, p in oldProps do
					if p.gui then
						p.gui.Visible = false
					end
				end
			end)
			return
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

-- data/you-cant-run/sonichud.lua: from beat 132 to 200 (the pixel part) a Sonic game's HUD takes the
-- normal one's place: SCORE, TIME and MISSES in the corner (top with downscroll, bottom without), the
-- pixel Boy's and Sonic.exe's heads in the other corner with their health in percent, all in its pixel
-- letters drawn 3 times as big. The normal bar, icons and score line hide meanwhile.
local YCR_HUD_Z = 1997000
local function ycrAdd(u: any, sp: any, z: number)
	overSprite(u, sp, z)
	sp.visible = true
	sp.alpha = 0
end
local function ycrHudPiece(u: any, frame: string, x: number, y: number): any
	local sp = Sprite.atlas(u.play.overlayLayer, PIC .. "ycrhud", "YCRHud")
	sp:addByPrefix(frame, frame, 0, false)
	sp:play(frame, true)
	sp.pixelated = true
	sp.scaleX, sp.scaleY = 3, 3
	sp:updateHitbox()
	sp.x, sp.y = x, y
	ycrAdd(u, sp, YCR_HUD_Z)
	return sp
end

-- a row of figures ("0" to "9", ":" or "-" as frame 10 or 11, "%" as 12), each its own piece
local function ycrHudFigures(u: any, row: any, text: string, x: number, step: number, y: number, reversed: boolean, a: number)
	local chars = {}
	for c in string.gmatch(text, ".") do
		table.insert(chars, c)
	end
	if reversed then
		local r = {}
		for i = #chars, 1, -1 do
			table.insert(r, chars[i])
		end
		chars = r
	end
	for i = 1, math.max(#chars, #row) do
		local c = chars[i]
		local piece = row[i]
		if c and not piece then
			piece = Sprite.atlas(u.play.overlayLayer, PIC .. "ycrhud", "YCRNum")
			for f = 0, 12 do
				local n = string.format("n%02d", f)
				piece:addByPrefix(n, n, 0, false)
			end
			piece.pixelated = true
			piece.scaleX, piece.scaleY = 3, 3
			ycrAdd(u, piece, YCR_HUD_Z)
			row[i] = piece
		end
		if piece then
			if c then
				local f = tonumber(c) or (if c == ":" then 10 elseif c == "-" or c == ";" then 11 elseif c == "%" then 12 else 0)
				local n = string.format("n%02d", f)
				if piece.ycrFrame ~= n then
					piece.ycrFrame = n
					piece:play(n, true)
					piece:updateHitbox()
				end
				piece.x = x + (if reversed then -1 else 1) * (i - 1) * step
				piece.y = y
				piece.alpha = a
			else
				piece.alpha = 0
			end
		end
	end
end

local function ycrHudBuild(u: any)
	local s = u.s
	local down = Preferences.downscroll
	local iy = 6 * 3
	local h = 11 * 3
	local h2 = {
		score = if down then iy else GAME_H - h - iy - (h * 2 + iy),
		time = if down then iy + (h + iy / 2) else GAME_H - h - iy - (h + iy / 2),
		misses = if down then iy + (h * 2 + iy) else GAME_H - h - iy,
	}
	local hud = { rows = { score = {}, misses = {}, time = {}, health = {}, health2 = {} }, y = h2 }
	hud.score = ycrHudPiece(u, "lscore", 20, h2.score)
	hud.time = ycrHudPiece(u, "ltime", 20, h2.time)
	hud.misses = ycrHudPiece(u, "lmiss", 20, h2.misses)
	hud.missesAlt = ycrHudPiece(u, "lmalt", 20, h2.misses)
	-- the heads (HealthIcon at half size, its corner 37.5 in from where the script puts it)
	local Hud = require(script.Parent.Hud)
	local function head(id: string, top: number): any
		local ic = Hud.newIcon(u.play.overlayLayer, id, false)
		ic.pixelated = true
		ic:setGraphicSize(75)
		ic:updateHitbox()
		ic.x, ic.y = iy, top
		ycrAdd(u, ic, YCR_HUD_Z)
		return ic
	end
	local boyTop = if down then GAME_H - 75 - iy else iy
	local oppTop = if down then -(iy / 2) + (GAME_H - 75) - (75 + iy / 2) else iy + 75
	hud.boyIcon = head("unoffboyp", boyTop)
	hud.oppIcon = head("unoffxenop2p", oppTop)
	hud.boyX = ycrHudPiece(u, "lhealth", iy + 72 + 12, boyTop + 6)
	hud.oppX = ycrHudPiece(u, "lhealth", iy + 72 + 12, oppTop + 6)
	s.ycrHud = hud
end

local function ycrHudUpdate(u: any)
	local s = u.s
	local play = u.play
	local beat = Conductor.instance.currentBeat or 0
	local show = beat >= 132 and beat < 200
	local hud = s.ycrHud
	if show and not hud then
		ycrHudBuild(u)
		hud = s.ycrHud
	end
	if not hud then
		return
	end
	local a = if show then 1 else 0
	if play.hud then
		play.hud.barAlpha = 1 - a
		play.hud.scoreTextAlpha = 1 - a
	end
	local misses = play.tallies and play.tallies.missed or 0
	-- (onBeatHit: with a miss, MISSES blinks between its two pictures every beat)
	local alt = misses >= 1 and math.floor(beat) % 2 == 1
	hud.score.alpha, hud.time.alpha = a, a
	hud.misses.alpha = if alt then 0 else a
	hud.missesAlt.alpha = if alt then a else 0
	local health = play.health or 1
	hud.boyIcon.alpha, hud.oppIcon.alpha, hud.boyX.alpha, hud.oppX.alpha = a, a, a, a
	local bi = if health < 0.4 then "losing" else "idle"
	local oi = if health > 1.6 then "losing" else "idle"
	if hud.boyIcon.ycrAnim ~= bi then
		hud.boyIcon.ycrAnim = bi
		hud.boyIcon:play(bi, true)
	end
	if hud.oppIcon.ycrAnim ~= oi then
		hud.oppIcon.ycrAnim = oi
		hud.oppIcon:play(oi, true)
	end
	local score = math.floor(play.songScore or 0)
	ycrHudFigures(u, hud.rows.score, tostring(score), 308, 24, hud.y.score, true, a)
	ycrHudFigures(u, hud.rows.misses, tostring(misses), 308, 24, hud.y.misses, true, a)
	local t = math.max(Conductor.instance.songPosition or 0, 0) / 1000
	local timeText = string.format("%01d:%02d", math.floor(t / 60) % 60, math.floor(t) % 60)
	ycrHudFigures(u, hud.rows.time, timeText, 164, 24, hud.y.time, false, a)
	local hp = math.floor(math.clamp(health * 50, 0, 100))
	local hp2 = math.floor(math.clamp((2 - health) * 50, 0, 100) + 0.5)
	ycrHudFigures(u, hud.rows.health, tostring(hp) .. "%", 117 + 12, 24, hud.boyX.y + 15, false, a)
	ycrHudFigures(u, hud.rows.health2, tostring(hp2) .. "%", 117 + 12, 24, hud.oppX.y + 15, false, a)
	if not show then
		-- (back to the normal HUD: done until a restart)
		s.ycrHudDone = true
	end
end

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
		if u.play.hud then
			u.play.hud.barAlpha, u.play.hud.scoreTextAlpha = 1, 1
		end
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
			if args[1] == "PixelMode" then
				-- (stageEvents PixelMode: setVignetteMode('none'))
				s.vgMode = "none"
				u:tween("vg", s.vg, { alpha = 0 }, 0)
				s.vg.alpha = 0
			end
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
		ycrHudUpdate(u)
		-- canGFFloat (the pixel part): Girl floats round (580, 60) and her rock (pixelFloorRight) rides
		-- under her at (+150, +100), in Psych's sprite spots (she starts at 677, 205 and the rock at 790, 330)
		local floor = prop(u, "pixelFloorRight")
		local girl = u.play.stage and u.play.stage:getCharacter("girl")
		if floor and girl then
			if s.gfBase ~= girl then
				s.gfBase = girl
				s.gfX0, s.gfY0 = girl.x, girl.y
				s.floorX0, s.floorY0 = floor.x, floor.y
			end
			local t = math.max(Conductor.instance.songPosition or 0, 0) / 1000
			local gx, gy = 580 + math.cos(t * 0.5) * 10, 60 + math.sin(t) * 10
			girl.x, girl.y = s.gfX0 + gx - 677, s.gfY0 + gy - 205
			floor.x, floor.y = s.floorX0 + gx + 150 - 790, s.floorY0 + gy + 100 - 330
		end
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
		-- fogOverlay (overlay/fog on camOther, 0.4 seen) while a flashback is on (its wavy shader isn't in)
		local fog = Sprite.image(u.play.overlayLayer, PIC .. "ttfog", Color3.new(0, 0, 0), Vector2.new(GAME_W, GAME_H))
		fog.alpha = 0.4
		u.s.fog = overSprite(u, fog, 1998450)
		u.s.bg, u.s.flashback = "tails", false
	end,
	beat = function(u: any, beat: number)
		-- onBeatHit: while it shows, the vignette fades to full and back every 2 beats; in the last
		-- part (xeno3) it flashes 0.7 on every beat instead
		local s = u.s
		if beat >= 1284 or not s.vg or not s.vg.visible then
			return
		end
		local crochet = Conductor.instance:beatLengthMs()
		if s.bg ~= "xeno3" then
			if beat % 2 == 0 then
				u:tween("vg", s.vg, { alpha = if beat % 4 == 0 then 1 else 0 }, crochet / 1000 * 2)
			end
		else
			s.vg.alpha = 0.7
			u:tween("vg", s.vg, { alpha = 0 }, crochet / 750)
		end
	end,
	event = function(u: any, name: string, v1: string, _v2: string)
		local s = u.s
		if name == "tripletroublebgchange" then
			s.bg = v1
			if v1 == "knux" or v1 == "egg" then
				-- the stage script's triggerEvent('Knux'): ringstrum.lua swaps the two arrow lines' sides (the
				-- ring with the player's) and flips the health bar; Knuckles' part is played from the left
				local play = u.play
				s.swapped = not s.swapped
				if play.hud and play.hud.toggleMirror then
					play.hud:toggleMirror()
				end
				local p, o = play.playerStrumline, play.opponentStrumline
				if p and o and not play.middlescrolled then
					s.homeP = s.homeP or p.x
					s.homeO = s.homeO or o.x
					p:setPosition(if s.swapped then s.homeO else s.homeP, p.y)
					o:setPosition(if s.swapped then s.homeP else s.homeO, o.y)
					-- (and the 'danote' timer: each of the player's arrows hops up 30 and back down, one after another)
					for i = 0, 4 do
						play.clock:wait(0.15 * (i + 1), function()
							local d = math.min(i, 3)
							local off = strumShift(u, 4 + d)
							u:tween("ttHop" .. d, off, { y = -30 }, 1.1, require(Funkin.Engine.Clock).Ease.cubeInOut)
						end)
						play.clock:wait(0.15 * (i + 6), function()
							local d = math.min(i, 3)
							u:tween("ttHop" .. d, strumShift(u, 4 + d), { y = 0 }, 1.1, require(Funkin.Engine.Clock).Ease.cubeInOut)
						end)
					end
				end
			end
			-- (changeBG: 'egg' takes the red vignette away, 'xeno3' brings it back)
			if v1 == "egg" then
				s.vg.visible = false
			elseif v1 == "xeno3" then
				s.vg.visible = true
			end
			if string.sub(v1, 1, 4) == "xeno" then
				s.flashback = false -- (changeBG("xeno"...) toggles the flashback off)
				s.orange.visible = false
				s.fog.visible = false
			end
		elseif name == "flashbackstt" then
			s.flashback = not s.flashback
			s.orange.visible = s.flashback and s.bg == "tails"
			s.fog.visible = s.flashback
			if s.flashback and s.bg == "egg" and Preferences.flashingLights ~= false then
				u.fx:flash(Color3.new(1, 1, 1), 1, nil, true)
			end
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
local function tintAll(u: any, c: Color3, skip: string?)
	for _, p in u.play.stage.props or {} do
		if not (skip and p.propName == skip) then
			p.color = c
		end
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
		local glow = prop(u, "glow")
		if glow then
			glow.alpha = 0.12
		end
	end,
	update = function(u: any, _dt: number)
		-- a 0xAAAAFF sheet multiplied over the game at half strength (the black behind Boyfriend darkens
		-- the stage too)
		-- with the red glow ADDed in front (0xA81000 at 0.4), the red channel comes back to full: Roblox can't
		-- add light, so the multiply keeps red and the glow itself is drawn as a faint red wash (not grey)
		local k = 1 - u.s.black.a
		tintAll(u, Color3.new(1 * k, 0.833 * k, 0.95 * k), "glow")
		for _, slot in { "boy", "dad", "girl" } do
			local ch = u.play.stage:getCharacter(slot)
			if ch then
				ch.color = Color3.new(1, 0.85, 0.95)
			end
		end
		local glow = prop(u, "glow")
		if glow then
			glow.color = Color3.fromRGB(168, 16, 0)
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
			u:tween("glow", glow, { alpha = if on then 0.02 else 0.12 }, 0.6)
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
		local t = BitmapText.label("voidspeak")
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

-- a character moved to where the script's setPosition puts it (Psych x, y), from the stage spot
-- the character stands on (that spot is the script's first setPosition)
local function hbMove(c: any, baseX: number, baseY: number, x: number, y: number)
	c.hbX0 = c.hbX0 or c.originalX or c.x
	c.hbY0 = c.hbY0 or c.originalY or c.y
	c.x = c.hbX0 + (x - baseX)
	c.y = c.hbY0 + (y - baseY)
end

-- the stage's plataformna pictures (bgHell): the first is Boyfriend's (scale 0.45), the second Lord X's
-- (0.55, flipped). The port keeps a picture's corner, so the script's spot moves in by the shrink.
local function hbPlatforms(u: any): { any }
	local out = {}
	for _, p in u.play.stage.props or {} do
		if p.propPath and string.find(p.propPath, "plataformna", 1, true) then
			table.insert(out, p)
		end
	end
	return out
end

local function hbIconsAlpha(u: any, a: number)
	local hud = u.play.hud
	if hud and hud.iconP1 then
		hud.iconP1.alpha = a
		hud.iconP2.alpha = a
	end
end

Scripts["hellbent-unofficial"] = {
	start = function(u: any)
		local play = u.play
		local s = u.s
		local opp, ply = play.opponentStrumline, play.playerStrumline
		ply.psychX0 = ply.x - 14
		opp.psychX0 = opp.x - 14
		-- onCountdownStarted: the player's arrows spread with the gap; the opponent's go down the road
		-- into the world (not drawn here)
		if not play.middlescrolled then
			laneShift(ply, gapCorners())
		end
		opp.hidden = true
		-- shaders.lua onCreatePost: BlackGraphicOther starts black (it fades on onSongStart)
		u.gameBlack.alpha = 1
		s.started = false
		s.fade = { strums = 1, icons = 1 }
		-- shaders.lua: camGame darkened and greyed (colorAdjust brightness -46, bloom brightness -0.2)
		-- until lessdark (-23, -0.1) and taken off at startwhite. Roblox has no shaders on pictures,
		-- so a black sheet over the stage darkens it by about as much.
		s.tint = gameSheet(u, "HBTint", Color3.new(0, 0, 0), 1999960)
		s.tint.alpha = 0.55
		-- the glowing eyes (characters/ojos on camOther): over Lord X's idle, as bright as the
		-- blackout, on the same frame as his idle
		local eyes = Sprite.atlas(play.overlayLayer, PIC .. "hbeyes", "HBEyes")
		eyes:addByPrefix("idle", "idle", 0, false)
		eyes:play("idle", true)
		overSprite(u, eyes, 1999990)
		eyes.alpha = 0
		s.eyes = eyes
		-- trans (characters/hellbenttrans on camOther, screenCenter): the white face of the jumpscares
		local trans = Sprite.atlas(play.overlayLayer, PIC .. "hbtrans", "HBTrans")
		trans:addByPrefix("idle", "p1", 12, true)
		trans:addByIndices("idle-alt", "p2", { 0, 1, 2, 1 }, "", 12, true)
		trans:play("idle", true)
		trans:updateHitbox()
		trans:screenCenter()
		s.transX, s.transY = trans.x, trans.y
		trans.offsetX, trans.offsetY = 50, -70
		overSprite(u, trans, 1999991)
		trans.alpha = 0
		s.trans = trans
		s.float = nil
	end,
	update = function(u: any, dt: number)
		local play = u.play
		local s = u.s
		if not s.started and Conductor.instance.songPosition >= 0 then
			-- onSongStart: BlackGraphicOther fades away over 2 seconds
			s.started = true
			u:tween("gameBlack", u.gameBlack, { alpha = 0 }, 2)
		end
		play.opponentStrumAlpha = s.fade.strums
		play.playerStrumAlpha = s.fade.strums
		hbIconsAlpha(u, s.fade.icons)
		local dad = play.stage:getCharacter("dad")
		local eyes = s.eyes
		if eyes and not s.float then
			local idle = dad and dad:getCurrentAnimation() == "idle"
			eyes.visible = idle == true
			eyes.alpha = if s.blackout then u.gameBlack.alpha else 0
			if idle and dad then
				local part = dad.animations and dad.animations.idle and dad.animations.idle.part
				local i = if part and part.animIndex then part.animIndex - 1 else 0
				eyes:play("idle", true, nil, i)
				local cam = play.camGame
				local z = require(Funkin.Engine.Camera).zoomOf(cam)
				eyes.scaleX, eyes.scaleY = z * 0.5, z * 0.5
				eyes:centerOrigin()
				-- dad stands at Psych (-31, 78) until changeBG
				eyes.x = (-31 - 5 - cam.scrollX) * z + GAME_W / 2 * (1 - z)
				eyes.y = (78 + 145 - cam.scrollY) * z + GAME_H / 2 * (1 - z)
			end
		end
		if s.float then
			-- onUpdatePost after changeBG: Lord X, Boyfriend and their platforms float
			s.float += dt * 1.5
			local t = s.float
			local boy = play.stage:getCharacter("boy")
			if dad then
				hbMove(dad, -700, 960, -750 + math.cos(t + 0.5) * 25, 850 + math.sin(t + 0.5) * 50)
			end
			if boy then
				hbMove(boy, 650, 1100, 650 + math.cos(t) * 25, 1030 + math.sin(t) * 50)
			end
			-- after changeBG the engine's camera follows the characters as Psych does (getMidpoint less
			-- 100, 100 for Boyfriend, plus 150 and less 100 for Lord X; between them on cameracenter), not
			-- the fixed spots: the user's video shows it on Boyfriend right after the change and on Lord X
			-- in his sections
			local function mid(c: any, key: string): (number?, number?)
				if not s[key] then
					local l, tp, r, b = c:visualBox()
					if l then
						s[key] = { (l + r) / 2 - c.x, (tp + b) / 2 - c.y }
					end
				end
				local m = s[key]
				if m then
					return c.x + m[1], c.y + m[2]
				end
				return nil, nil
			end
			local bx, by
			if boy then
				bx, by = mid(boy, "boyMid")
			end
			local dx, dy
			if dad then
				dx, dy = mid(dad, "dadMid")
			end
			local cx, cy
			if not u.middle and u.focus == "boy" and bx then
				cx, cy = bx - 100, by - 100
			elseif not u.middle and u.focus == "dad" and dx then
				-- (the middle of Lord X's whole drawing sits left of his hitbox's: lined up with the
				-- video, 364 to the right of it)
				cx, cy = dx + 364, dy - 100
			elseif bx and dx then
				cx, cy = (bx - 100 + dx + 364) / 2, (by + dy) / 2 - 100
			end
			if cx then
				play.camGame:follow(cx, cy)
			end
			local plats = hbPlatforms(u)
			-- (plataformna is 1844 x 2000)
			local p0, p1 = plats[1], plats[2]
			if p0 then
				p0.x = -20 + math.cos(t) * 25 + 1844 * (1 - 0.45) / 2
				p0.y = 750 + math.sin(t) * 50 + 2000 * (1 - 0.45) / 2
			end
			if p1 then
				p1.x = -1400 + math.cos(t + 0.5) * 25 + 1844 * (1 - 0.55) / 2
				p1.y = 750 + math.sin(t + 0.5) * 50 + 2000 * (1 - 0.55) / 2
			end
		end
	end,
	event = function(u: any, name: string, v1: string, _v2: string)
		if name ~= "hellbentEvents" then
			return
		end
		local play = u.play
		local s = u.s
		local opp, ply = play.opponentStrumline, play.playerStrumline
		local fourBeats = Conductor.instance:beatLengthMs() * 4 / 1000
		local function flash()
			if Preferences.flashingLights ~= false then
				u.fx:flash(Color3.new(1, 1, 1), 1, nil, true)
			end
		end
		if v1 == "blackout" then
			-- BlackGraphicHUD, the icons and every arrow fade out over four beats
			s.blackout = true
			u:tween("gameBlack", u.gameBlack, { alpha = 1 }, fourBeats)
			u:tween("hbFade", s.fade, { strums = 0, icons = 0 }, fourBeats)
		elseif v1 == "lessdark" or v1 == "startwhite" then
			if s.tint then
				s.tint.alpha = if v1 == "lessdark" then 0.3 else 0
			end
			u:tween("hbFade", s.fade, { strums = 1, icons = 1 }, 0)
			u:tween("gameBlack", u.gameBlack, { alpha = 0 }, 0)
			s.fade.strums, s.fade.icons = 1, 1
			u.gameBlack.alpha = 0
			s.blackout = false
			flash()
		elseif v1 == "scaryyy" then
			if s.eyes then
				s.eyes:destroy()
				table.remove(u.over, table.find(u.over, s.eyes) or 0)
				s.eyes = nil
			end
			u.gameBlack.alpha = 1
			play.hudAlpha = 0
			local trans = s.trans
			if trans then
				trans.alpha = 1
				local token = {}
				s.transToken = token
				play.clock:wait(Conductor.instance:beatLengthMs() * 2 / 1000, function()
					if s.transToken == token and s.trans then
						s.trans.alpha = 0
					end
				end)
			end
		elseif v1 == "fucklol" or v1 == "freaklol" then
			-- the face stays, on its other idle; the player's arrows drop back in
			local trans = s.trans
			if trans then
				s.transToken = nil
				trans.alpha = 1
				trans:play("idle-alt", true)
				trans.offsetX, trans.offsetY = 20, 0
			end
			-- (the blackout's four-beat fade ends on this very beat: stop it first, or its last frame can
			-- land after this one and leave every arrow and note at alpha 0 for the rest of the song,
			-- which is what the user saw in the sun part)
			u:tween("hbFade", s.fade, { strums = 1 }, 0)
			s.fade.strums = 1
			for i = 0, 3 do
				local o = strumShift(u, 4 + i)
				o.y = if Preferences.downscroll then 150 else -162
				u:tween("hbDrop" .. i, o, { y = 0 }, 1.5 + 0.2 * i, require(Funkin.Engine.Clock).Ease.cubeOut)
			end
		elseif v1 == "changeBG" then
			if s.trans then
				s.trans:destroy()
				table.remove(u.over, table.find(u.over, s.trans) or 0)
				s.trans = nil
			end
			play.hudAlpha = 1
			u.gameBlack.alpha = 1
			u:tween("gameBlack", u.gameBlack, { alpha = 0 }, fourBeats)
			s.fade.strums = 1
			u:tween("hbFade", s.fade, { icons = 1, strums = 1 }, fourBeats)
			s.blackout = false
			s.float = 0
			-- the opponent's arrows come back to the HUD, off the screen to the left (x -500)
			laneShift(opp, { -500, -500, -500, -500 })
		elseif v1 == "noteposs" then
			-- every arrow slides to where it belongs
			s.fade.strums = 1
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
	reset = function(u: any)
		local s = u.s
		for _, k in { "eyes", "trans" } do
			if s[k] then
				s[k]:destroy()
				s[k] = nil
			end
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
		-- onCreate: setProperty('plant.flipX', true)
		local plant = prop(u, "plant")
		if plant then
			plant.flipX = true
		end
		-- onCreatePost: the clouds become a FlxBackdrop (repeating sideways) drifting right at 60 px a
		-- second: a second copy follows the first, one picture's width (4122 x 0.95) behind
		local clouds = prop(u, "clouds")
		if clouds then
			local twin = Sprite.image(play.gameLayer, clouds.propPath or "shared/unoff/lordx/cycles/clouds", Color3.new(1, 1, 1), Vector2.new(4122, 685))
			twin.scaleX, twin.scaleY = clouds.scaleX, clouds.scaleY
			twin.originX, twin.originY = clouds.originX, clouds.originY
			twin.offsetX, twin.offsetY = clouds.offsetX, clouds.offsetY
			twin.zIndex = clouds.zIndex
			twin.alpha = clouds.alpha
			table.insert(u.under, twin)
			u.s.clouds = { a = clouds, b = twin, x0 = clouds.x, w = 4122 * clouds.scaleX }
		end
		-- the eyes (characters/ojos cycles, scale 0.9) flash where Lord X's middle is, less 285 and 360,
		-- when hideEverything takes the stage away
		local ais = Sprite.image(play.gameLayer, PIC .. "cyeyes", Color3.new(1, 1, 1), Vector2.new(116, 33))
		ais.scaleX, ais.scaleY = 0.9, 0.9
		ais:updateHitbox()
		ais.zIndex = 1999000
		ais.alpha = 0
		table.insert(u.under, ais)
		u.s.ais = ais
	end,
	update = function(u: any, dt: number)
		local s = u.s
		local play = u.play
		local cl = s.clouds
		if cl then
			cl.t = (cl.t or 0) + dt * 60
			local x = cl.x0 + (cl.t % cl.w)
			cl.a.x, cl.b.x = x, x - cl.w
			cl.b.y = cl.a.y
			cl.b.alpha = cl.a.alpha
		end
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
		if step > 101 and u.s.locked then
			u.s.locked = false
			-- once the camera lets go it goes back to the song's own zoom (camerasettings OGZoom 0.85):
			-- your video at 0:20 is already at 0.85, not the 0.5 the intro ended on
			u:tween("cyclesZoom", u.play, { currentCameraZoom = 0.85 }, 1, require(Funkin.Engine.Clock).Ease.expoOut)
			-- and it follows the section's focus again (the focus moves that came while it was locked)
			local ft = u.play.cameraFollowTarget
			if ft then
				u.play.camGame:follow(ft[1], ft[2], 0.04)
			end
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
			local dad = play.stage:getCharacter("dad")
			local ais = u.s.ais
			if ais and dad then
				local l, t, r, b = dad:visualBox()
				if l then
					ais.x = (l + r) / 2 - 285
					ais.y = (t + b) / 2 - 360
				end
				ais.alpha = 1
				u:tween("aisAlpha", ais, { alpha = 0 }, 0.5)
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
		s.dodgeText = fateText(u, "sonicroco", 40, 1504)
		s.dodge = { start = false, beats = 0, resolved = true }
		-- getoutofmyhead.lua: "give up" written over and over in the world, behind Boyfriend
		s.voices = {}
		local letters = { "g", "i", "v", "e", "", "u", "p" }
		for i = 1, #letters + 2 do
			local base = math.random(-300, 800)
			for k, ch in letters do
				local t = BitmapText.label("sonicroco")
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
				u:tween("fog", s.fog, { alpha = 0.8 }, 2) -- (about where the added-light fog reads on the video at 3:48)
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
		-- shaders.lua's colour shader on camGame and camHUD starts at -15 brightness (a little darker)
		if u.darkSheet then
			u:darkSheet().alpha = 0.13
		end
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
			if u.s.phase ~= "glitch" and n.noteData and n.noteData.kind == "unoffglitchanim" and math.random() < 0.35 then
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
		-- (the phone's arrow buttons keep the opponent's arrows small in the corner: their size stays)
		if not play.arrowControls then
			play.opponentStrumline.modScaleX = if s.oppScale ~= 1 then s.oppScale else nil
			play.opponentStrumline.modScaleY = if s.oppScale ~= 1 then s.oppScale else nil
		end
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
			if not play.arrowControls then
				opp.modScaleX, opp.modScaleY = nil, nil
			end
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
		-- the black vignette over the HUD, at half (three quarters after the black part, full at the end)
		u.s.vg = vignette(u, Color3.new(0, 0, 0), 1997900)
		u.s.vg.alpha = 0.5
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
			s.vg.alpha = 0.75
		elseif v1 == "resumeshit" then
			s.black.visible = false
			u.vxOverride = -2500
		elseif v1 == "lyricslol" then
			s.lyrics.visible = true
			s.lyrics:play("idle", true)
		elseif v1 == "glitchness" then
			u:tween("gottaVg", s.vg, { alpha = 1 }, 10, nil)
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

------------------------------------------------------------------------ Final Escape (stages/final_escape.hx)

local FE_STAGE = { dad = { -442, -410 }, boy = { -89, 299 } }
-- the alpha each hidden picture shows with (bgSecond's clouds are see-through; the lightning waits at 0)
local FE_ALPHA = { second1 = 0.35, second2 = 0.5, intro1 = 0 }
local FE_COUNT = { intro = 10, second = 13, third = 3, carnival = 4 }

local function feExpoInOut(t: number): number
	if t <= 0 then
		return 0
	elseif t >= 1 then
		return 1
	elseif t < 0.5 then
		return 2 ^ (20 * t - 10) / 2
	end
	return (2 - 2 ^ (-20 * t + 10)) / 2
end
local function feExpoIn(t: number): number
	return if t <= 0 then 0 else 2 ^ (10 * t - 10)
end
local function feCubeOut(t: number): number
	local q = t - 1
	return q * q * q + 1
end
local function feBackIn(t: number): number
	return t * t * (2.70158 * t - 1.70158)
end
local function feSineIn(t: number): number
	return 1 - math.cos(t * math.pi / 2)
end

-- the stage's pictures of one name (a backdrop is several copies, name__vx...)
local function feProps(u: any, key: string): { any }
	local s = u.s
	s.propCache = s.propCache or {}
	local list = s.propCache[key]
	if not list then
		list = {}
		for _, p in u.play.stage.props or {} do
			local n = p.propName or ""
			if n == key or string.sub(n, 1, #key + 2) == key .. "__" then
				if p.feBX == nil then
					p.feBX, p.feBY = p.x, p.y
				end
				table.insert(list, p)
			end
		end
		s.propCache[key] = list
	end
	return list
end

local function feShow(u: any, key: string, on: boolean)
	for _, p in feProps(u, key) do
		if not p.feGone then
			p.alpha = if on then (FE_ALPHA[key] or 1) else 0
			p.feShown = on
		end
	end
end

local function feGone(u: any, key: string)
	feShow(u, key, false)
	for _, p in feProps(u, key) do
		p.feGone = true
	end
end

local function feGroup(u: any, group: string, on: boolean, except: { number }?)
	for i = 0, FE_COUNT[group] - 1 do
		if not (except and table.find(except, i)) then
			feShow(u, group .. i, on)
		end
	end
end

local function feShown(u: any, key: string): boolean
	local p = feProps(u, key)[1]
	return p ~= nil and p.feShown == true and not p.feGone
end

local function feMoveProps(u: any, key: string, dx: number, dy: number)
	for _, p in feProps(u, key) do
		p.x += dx
		p.y += dy
		p.feBX += dx
		p.feBY += dy
	end
end

-- a character placed as Psych has it (x, y: Psych's corner)
local function feSet(c: any, slot: string, x: number?, y: number?)
	local st = FE_STAGE[slot] or { 0, 0 }
	if x then
		c.x = x + ((c.originalX or c.x) - st[1])
	end
	if y then
		c.y = y + ((c.originalY or c.y) - st[2])
	end
end

local function feGet(c: any, slot: string): (number, number)
	local st = FE_STAGE[slot] or { 0, 0 }
	return c.x - ((c.originalX or c.x) - st[1]), c.y - ((c.originalY or c.y) - st[2])
end

-- a Character the script makes (legs, the hand's Boyfriend, the laughing Xeno, the drowning one)
local function feCharacter(u: any, id: string, x: number, y: number, z: number): any?
	local Character = require(script.Parent.Character)
	local ok, c = pcall(Character.new, u.play.gameLayer, id, "boy")
	if not ok or not c then
		return nil
	end
	c:placeOnStage({ position = { x, y }, zIndex = z })
	c.feX0, c.feY0 = x, y
	c.alpha = 0
	table.insert(u.s.chars, c)
	return c
end

local function feMoveChar(c: any, x: number?, y: number?)
	if x then
		c.x = c.originalX + (x - c.feX0)
	end
	if y then
		c.y = c.originalY + (y - c.feY0)
	end
end

local function feFlash(u: any, secs: number)
	if Preferences.flashingLights ~= false then
		u.fx:flash(Color3.new(1, 1, 1), secs, nil, true)
	end
end

local function feLaneDefaults(u: any)
	local s = u.s
	for i = 0, 7 do
		local line = if i < 4 then u.play.opponentStrumline else u.play.playerStrumline
		s.lanes[i].x = line.psychX0 + 112 * (i % 4)
		s.lanes[i].y = yourLineY()
	end
end

local function feHudBits(u: any, bar: number?, icons: number?)
	local hud = u.play.hud
	if bar then
		hud.barAlpha = bar
	end
	if icons then
		hud.scoreTextAlpha = icons
		u.s.icons = icons
	end
end

local function feWorldPic(u: any, name: string, w: number, h: number, z: number, atlas: string?, once: boolean?): any
	local play = u.play
	local sp
	if atlas then
		sp = Sprite.atlas(play.gameLayer, PIC .. name, "FE" .. name)
		sp:addByPrefix("idle", atlas, 24, not once)
		sp:play("idle")
	else
		sp = Sprite.image(play.gameLayer, PIC .. name, Color3.new(1, 1, 1), Vector2.new(w, h))
	end
	sp.zIndex = z
	sp.alpha = 0
	table.insert(u.under, sp)
	table.insert(u.s.animated, sp)
	return sp
end

local function feHudPic(u: any, name: string, w: number, h: number, z: number, atlas: string?): any
	local sp
	if atlas then
		sp = Sprite.atlas(u.play.overlayLayer, PIC .. name, "FE" .. name)
		sp:addByPrefix("idle", atlas, 24, false)
	else
		sp = Sprite.image(u.play.overlayLayer, PIC .. name, Color3.new(1, 1, 1), Vector2.new(w, h))
	end
	overSprite(u, sp, z)
	sp.visible = true
	sp.alpha = 0
	return sp
end

-- a world sheet (scroll 0) at a stage depth
local function feSheet(u: any, color: Color3, z: number): any
	local sh = gameSheet(u, "FESheet", color, z)
	return sh
end

local function feCrochet(): number
	return Conductor.instance:beatLengthMs() / 1000
end

-- the player's arrows in the middle with a gap (the script's layout); the opponent's off to the left
local function feGapLayout(u: any)
	local s = u.s
	local corners = gapCorners()
	for i = 0, 3 do
		s.lanes[i].x = -1000
		s.lanes[4 + i].x = corners[i + 1]
	end
end

-- data/final_escape/healthbar.hx: two flags joined by a chain over a coloured bar (Psych's own bar stays hidden)
local function feHealthBar(u: any)
	local play = u.play
	local s = u.s
	-- (the phone's arrow buttons put the health bar at the top, as downscroll does: this one follows it)
	local down = Preferences.downscroll or play.arrowControls == true
	local hb = {}
	hb.color = overSprite(u, Sprite.solid(play.hudLayer, Color3.fromRGB(0x24, 0xCD, 0xF1), 660, 20, "FEHbColor"), 789)
	hb.color.x, hb.color.y = 320, if down then 80 else GAME_H - 80
	local function flag(x: number, flip: boolean): any
		local f = Sprite.atlas(play.hudLayer, PIC .. "fehbflag", "FEHbFlag")
		f:addByPrefix("idle", "Símbolo 3", 24, true)
		f:play("idle")
		f.scaleX, f.scaleY = 0.8, 0.8
		f:updateHitbox()
		f.flipX = flip
		f.x, f.y = x, if down then 32 else GAME_H - 126
		return overSprite(u, f, 791)
	end
	hb.flagL = flag(225, false)
	hb.flagR = flag(960, true)
	hb.chain = Sprite.image(play.hudLayer, PIC .. "fehbchain", Color3.new(0.5, 0.5, 0.5), Vector2.new(30, 30))
	hb.chain.scaleX, hb.chain.scaleY = 21.2, 0.8
	hb.chain:updateHitbox()
	hb.chain.x, hb.chain.y = 225 + hb.flagL.width - 2, hb.flagL.y + 32.9
	overSprite(u, hb.chain, 790)
	hb.drain = 0.0001
	s.hb = hb
	-- the icons sit on the flags: the opponent's on the left one, Boyfriend's on the right one, which the
	-- chain pulls in as health goes
	play.hud.iconHook = function(p1: any, p2: any)
		if hb.on then
			p2.x = 290
			p1.x = 865.5 + 10 - (636 - hb.chain.width)
		end
	end
end

local function feHealthShow(u: any, on: boolean)
	local hb = u.s.hb
	if not hb then
		return
	end
	hb.on = on
	for _, k in { "color", "flagL", "flagR", "chain" } do
		hb[k].visible = on
	end
end

local function feHealthUpdate(u: any, dt: number)
	local hb = u.s.hb
	local play = u.play
	if not hb then
		return
	end
	local ha = play.hudAlpha or 1
	for _, k in { "color", "flagL", "flagR", "chain" } do
		hb[k].alpha = ha
	end
	if not hb.live then
		return
	end
	local h = play.health or 1
	local k = math.min(1, dt * 10)
	local c = hb.chain
	c.scaleX = math.clamp(c.scaleX + (h * (21.2 / 2) - c.scaleX) * k, 0.01, 21)
	c:updateHitbox()
	hb.flagR.x = 960 - (636 - c.width)
	local a = c.width + 35
	local w = math.clamp(a + (660 - (2 - h) * 330 - a) * k, 1, 660)
	hb.color.width, hb.color.frameWidth = w, w
	if hb.drainOn then
		play.health = math.max(h - hb.drain * 60 * dt, 0)
	end
end

Scripts["final-escape-unofficial"] = {
	start = function(u: any)
		local play = u.play
		local s = u.s
		s.animated, s.chars, s.timers = {}, {}, {}
		s.bg = "intro"
		s.fs = 0
		s.floatK = 1
		s.introY = -410
		s.inFront = true
		s.fbc = 0
		s.speed = 1
		-- onCreate: the game hidden (camGame.alpha 0) while the fake intro plays
		u.gameBlack.alpha = 1
		u:startVideo("fake intro", 0, "camOther", false)
		-- onCreatePost: the opponent's arrows off to the left, the player's see-through in the middle with a
		-- gap (10 further off), the bar, icons and score hidden
		local opp, ply = play.opponentStrumline, play.playerStrumline
		opp.psychX0, ply.psychX0 = opp.x - 14, ply.x - 14
		s.lanes = {}
		local lineY = yourLineY()
		for i = 0, 7 do
			s.lanes[i] = { x = 0, y = lineY, a = 1 }
		end
		feLaneDefaults(u)
		feGapLayout(u)
		for i = 4, 7 do
			s.lanes[i].a = 0
			s.lanes[i].y += if Preferences.downscroll then 10 else -10
		end
		feHudBits(u, 0, 0)
		-- blackBG: a black sheet just behind Xeno (who stands behind the intro's floor)
		s.black = feSheet(u, Color3.new(0, 0, 0), 1)
		s.black.alpha = 1
		-- the eyes, Boyfriend's "yeah", the jumpscare, the up and down signs, the drowning ones, Xeno's laugh,
		-- the aura, the shields, the white sheet, the renders and the final picture
		s.eyes = feWorldPic(u, "feeyes", 640, 360, 1)
		s.eyes.scaleX, s.eyes.scaleY = 0.5, 0.5
		s.eyes:updateHitbox()
		s.eyes.alpha = 1
		s.yeah = feHudPic(u, "febfyeah", 0, 0, 1998200, "yeah")
		s.jump = feHudPic(u, "fejumpscare", GAME_W, GAME_H, 1998400)
		s.jump:setGraphicSize(GAME_W * 1.1, GAME_H * 1.1)
		s.jump:updateHitbox()
		s.jump.x, s.jump.y = -GAME_W * 0.05, -GAME_H * 0.05
		s.up = feWorldPic(u, "feup", 600, 600, 1997000)
		s.down = feWorldPic(u, "fedown", 600, 600, 1997000)
		for _, sg in { s.up, s.down } do
			sg.scaleX, sg.scaleY = 0.75, 0.75
			sg:updateHitbox()
		end
		s.up.x, s.up.y = -350, 900
		s.down.x, s.down.y = -350, -200
		s.drown = feWorldPic(u, "fedrowning", 0, 0, 1996000, "bfdrown")
		s.drown.x, s.drown.y = 100, -250
		s.laugh = feWorldPic(u, "felaughxeno", 0, 0, 1996001, "laughxddxd", true)
		s.laugh.x, s.laugh.y = 70, -350
		s.aura = feWorldPic(u, "feaura", 0, 0, 298, "Símbolo 306")
		s.aura.scaleX, s.aura.scaleY = 0.65, 0.65
		s.aura:updateHitbox()
		s.shields = {}
		for k, b in { "water", "electric", "fire" } do
			local sh = feWorldPic(u, "feshield" .. b, 0, 0, 1996100 + k, "idle")
			sh.x, sh.y = -330, -380
			sh.scaleX, sh.scaleY = 0.7, 0.7
			sh:updateHitbox()
			s.shields[b] = sh
		end
		s.white = feSheet(u, Color3.new(1, 1, 1), 1996500)
		s.pals = feWorldPic(u, "fesuperpals", 1280, 720, 1996501)
		s.bfSuper = feWorldPic(u, "febfsuper", 1280, 720, 1996502)
		for _, r in { s.pals, s.bfSuper } do
			r.scaleX, r.scaleY = 0.7, 0.7
			r:updateHitbox()
		end
		s.finale = feHudPic(u, "fefinalebox", GAME_W, GAME_H, 1998300)
		s.finale.visible = false
		s.finale:setGraphicSize(GAME_W * 1.2, GAME_H * 1.2)
		s.finale:updateHitbox()
		s.finale:screenCenter()
		-- the screen borders (custom_events/screenborders.lua): 150 high, 100 of them shown
		s.top = black(u, 1997800)
		s.bot = black(u, 1997800)
		for _, b in { s.top, s.bot } do
			b.visible = true
			b.alpha = 1
			b.height, b.frameHeight = 150, 150
			b.x = -50
			b.width, b.frameWidth = GAME_W + 100, GAME_W + 100
		end
		s.top.y, s.bot.y = -150, GAME_H
		-- the legs, the hand's Boyfriend, the laughing Xeno and the playable drowning Boyfriend
		s.legs2 = feCharacter(u, "boy-fe2legs-unoff", -89 + 435, 299 - 55, 301)
		s.legs2back = feCharacter(u, "boy-fe2legsback-unoff", -89 + 410, 299 - 55, 299)
		s.legs3 = feCharacter(u, "boy-fe3legs-unoff", -89 - 8, 299 + 110, 301)
		s.legs4 = feCharacter(u, "boy-fe4back-unoff", -89 + 330, 299 - 230, 299)
		s.handBoy = feCharacter(u, "boy-fegrand-unoff", 570, 17, 201)
		s.xenoLaugh = feCharacter(u, "xeno-fegrandlaugh-unoff", -442, -410, 199)
		s.drownBoy = feCharacter(u, "boy-water-unoff", 2000, 0, 1996010)
		if s.drownBoy then
			s.drownBoy.scrollX, s.drownBoy.scrollY = 0, 0
		end
		s.particles = {}
		feHealthBar(u)
		local hud = play.hud
		hud.healthBarBG.alpha = 0
		hud.hideRed, hud.hideGreen = true, true
		for _, p in feProps(u, "intro9") do
			p.color = Color3.new(0, 0, 0)
		end
	end,

	opponentHit = function(u: any, _n: any)
		local play = u.play
		local s = u.s
		local g, h = 0.005, 0.0025
		if s.bg == "intro" then
			g, h = 0.0015, 0.001
		elseif (s.bg == "super" or s.bg == "sides" or s.bg == "finale") and s.floatK == 6 then
			g, h = 0.0075, 0.004
		end
		play.camGame:shake(g, 0.1)
		play.camHUD:shake(h, 0.1)
	end,

	playerHit = function(u: any, n: any)
		local s = u.s
		local dirs = { "singLEFT", "singDOWN", "singUP", "singRIGHT" }
		local anim = dirs[(n.direction or 0) % 4 + 1]
		local list = {}
		if s.bg == "second" then
			list = { s.legs2, s.legs2back }
		elseif s.bg == "third" then
			list = { s.legs3 }
		elseif s.bg == "fourth" then
			list = { s.legs4 }
		elseif s.bg == "hand" and s.handBoy and s.handBoy.alpha > 0 then
			list = { s.handBoy }
		end
		if s.drownBoy and s.drownBoy.alpha > 0 then
			table.insert(list, s.drownBoy)
		end
		for _, c in list do
			if c then
				c:playAnimation(anim, true)
				c.holdTimer = 0
			end
		end
	end,

	playerMiss = function(u: any, n: any)
		local s = u.s
		local dirs = { "singLEFT", "singDOWN", "singUP", "singRIGHT" }
		local anim = dirs[(n and n.direction or 0) % 4 + 1] .. "miss"
		local c = if s.bg == "second" then s.legs2 elseif s.bg == "third" then s.legs3 elseif s.bg == "fourth" then s.legs4 else nil
		if c then
			c:playAnimation(anim, true)
		end
	end,

	beat = function(u: any, beat: number)
		local s = u.s
		if s.bg == "hand" then
			for _, c in { s.handBoy, u.play.stage:getCharacter("dad") } do
				if c and beat % 3 == 2 and not c:isSinging() then
					c:dance(true)
				end
			end
		elseif s.bg == "marionette" and beat % 3 == 2 then
			Scripts.feBall(u, beat)
		end
	end,

	update = function(u: any, dt: number)
		local play = u.play
		local s = u.s
		if not s.lanes then
			return
		end
		spreadZ(u)
		feHealthUpdate(u, dt)
		s.fs += dt * s.floatK
		local fs = s.fs
		local dad, boy = play.stage:getCharacter("dad"), play.stage:getCharacter("boy")
		-- the lanes, as Psych places them
		local lineY = yourLineY()
		for i = 0, 7 do
			local line = if i < 4 then play.opponentStrumline else play.playerStrumline
			local o = strumShift(u, i)
			local l = s.lanes[i]
			local wave = 0
			if s.bg == "super" or s.bg == "finale" then
				wave = math.sin(fs * 1.5 + i) * 10
			elseif s.bg == "sides" then
				wave = math.sin(fs + i) * 10
			end
			o.x = l.x - (line.psychX0 + 112 * (i % 4))
			o.y = l.y - lineY + wave
			o.alpha = l.a
		end
		-- the characters' own moves after a change (the script's x += / setPosition after changeCharacter)
		for _, slot in { "dad", "boy" } do
			local c = play.stage:getCharacter(slot)
			local key = slot .. "Id"
			if c and s[key] ~= c.charId then
				s[key] = c.charId
				local mv = s.pendingMove and s.pendingMove[c.charId]
				if mv then
					s.pendingMove[c.charId] = nil
					mv(c)
				end
			end
		end
		-- the props that float (objects in the intro, the escape and the third part)
		local function float(key: string, i: number, k: number, ox: number, oy: number)
			for _, p in feProps(u, key) do
				if p.feShown then
					p.x = p.feBX + ox + math.sin(fs + i * k) * 3
					p.y = p.feBY + oy + math.cos(fs + i * k) * 10
					p.angle = math.cos(fs + (if k == 2 then i * 2 else i * 0.5)) * 2
				end
			end
		end
		local bg = s.bg
		if bg == "intro" then
			for i = 5, 7 do
				float("intro" .. i, i, 1, 0, 0)
			end
			if dad then
				feSet(dad, "dad", -435 + math.sin(fs * 2) * 2, s.introY + math.cos(fs * 2) * 25)
				local floor = feProps(u, "intro9")[1]
				if floor then
					dad.zIndex = (floor.zIndex or 40) - 1
					s.black.zIndex = dad.zIndex - 2
					s.eyes.zIndex = dad.zIndex - 1
				end
				if s.floorBox then
					local k = s.floorBox.k
					for _, p in feProps(u, "intro9") do
						p.color = Color3.new(k, k, k)
					end
				end
				local dx, dy = feGet(dad, "dad")
				s.eyes.x, s.eyes.y = dx + 400, dy + 440
				-- (Psych's camera follows Xeno as he comes down from the sky)
				if s.camOffY then
					u.offset.y = s.camOffY + (s.introY + 410) * 0.45
					if s.introY >= -410.5 and s.camOffY == 0 then
						s.camOffY = nil
						u.offset.y = 0
					end
				end
			end
		elseif bg == "second" or bg == "super" then
			-- (the move after the change to boy-fe2, made here too in case the change came in a way the
			-- waiting move missed: Boy then stood 400 to the left of his legs)
			if bg == "second" and boy and boy.charId == "boy-fe2-unoff" and not boy.feMoved2 then
				boy.feMoved2 = true
				if s.pendingMove then
					s.pendingMove["boy-fe2-unoff"] = nil
				end
				local x, y = feGet(boy, "boy")
				feSet(boy, "boy", x + 400, y - 100)
			end
			for i = 6, 8 do
				float("second" .. i, i, 2, 0, 0)
			end
			if feShown(u, "second9") then
				local fy = math.cos(fs) * 15
				if boy then
					local by = if bg == "second" then 149 + math.cos(fs) * 15 else math.cos(fs * 2) * 15
					feSet(boy, "boy", nil, by)
					if bg == "second" then
						if s.legs2 then
							feMoveChar(s.legs2, nil, by + 115)
						end
						if s.legs2back then
							feMoveChar(s.legs2back, nil, by + 100)
						end
					else
						local bx = feGet(boy, "boy")
						s.aura.x, s.aura.y = bx + 10, by - 10
					end
				end
				for _, p in feProps(u, "second9") do
					p.y = p.feBY + fy
				end
			end
			if dad then
				feSet(dad, "dad", -442 + math.sin(fs * 0.75) * 10, -280 + math.cos(fs * 0.75) * 50)
				local ring = feProps(u, "xenoring")[1]
				local dx, dy = feGet(dad, "dad")
				if ring and ring.feShown then
					ring.x, ring.y = dx - 680, dy - 200
				end
				local left = dad.curName == "singLEFT"
				if ring then
					dad.zIndex = if left then (boy and boy.zIndex or 300) - 1 else (ring.zIndex or 40) + 1
				end
			end
		elseif bg == "third" then
			for i = 1, 2 do
				float("third" .. i, i, 1, 0, 0)
			end
			if dad then
				feSet(dad, "dad", -400 + math.sin(fs * 0.75) * 10, 100 + math.cos(fs * 0.75) * 50)
			end
		elseif bg == "fourth" then
			for i = 6, 8 do
				float("second" .. i, i, 2, -200, -150)
			end
		elseif bg == "fifth" then
			local Controls = require(Funkin.Engine.Controls)
			local slide = Controls.pressed("UI_DOWN") or Controls.pressed("NOTE_DOWN")
			local jump = Controls.pressed("UI_UP") or Controls.pressed("NOTE_UP")
			if boy then
				if slide and s.act == "" and s.press ~= "slide" then
					s.act, s.press = "slide", "slide"
					boy.canPlayOtherAnims = true
					boy:playAnimation("slide", true, true)
				end
				if jump and s.act == "" and s.press ~= "jump" then
					s.act, s.press = "jump", "jump"
					boy.canPlayOtherAnims = true
					boy:playAnimation("jump", true, true)
				end
				if s.press == "jump" and not jump then
					s.press = ""
				end
				if s.press == "slide" and not slide then
					s.press = ""
				end
				-- (the finish callback: back to running once any other animation is done)
				if boy.curName ~= "run" and boy:isAnimationFinished() then
					boy.canPlayOtherAnims = true
					boy:playAnimation("run", true, true)
					s.act = ""
				elseif boy.curName == "run" and boy:isAnimationFinished() then
					boy.canPlayOtherAnims = true
					boy:playAnimation("run", true, true)
				end
			end
			if s.jump.alpha > 0.5 then
				s.jump.x = -GAME_W * 0.05 + math.sin(fs * 10) * 10
				s.jump.y = -GAME_H * 0.05 - math.cos(fs * 10) * 3
			end
		elseif bg == "hand" then
			if s.xenoLaugh and s.xenoLaugh.alpha > 0 and s.handBoy and s.handBoy.alpha > 0 then
				local part = s.xenoLaugh.curPart
				if part and part.getCurFrame and part:getCurFrame() >= 9 then
					s.handBoy.alpha = 0
				end
			end
		elseif bg == "sides" then
			local sp = s.sides
			if sp then
				local z = play.currentCameraZoom or 1
				sp.left.zoom = z + 0.2
				sp.right.zoom = z + 0.2
			end
		elseif bg == "tvfinal" then
			s.finale.scaleY += (0.0001 - s.finale.scaleY) * math.min(1, dt * 10)
		end
		-- the playable drowning Boyfriend slides in on the screen; the drowning ones and the laugh go red
		if s.drownBox and s.drownBoy then
			feMoveChar(s.drownBoy, s.drownBox.x, (GAME_H - (s.drownBoy.height or 0)) / 2 + 60)
		end
		if s.redBox then
			local k = s.redBox.k
			local col = Color3.new(1, 1 - 0.533 * k, 1 - 0.533 * k)
			s.drown.color = col
			if s.drownBoy then
				s.drownBoy.color = col
			end
		end
		if s.laughBox then
			local k = s.laughBox.k
			s.laugh.color = Color3.new(1, 1 - 0.533 * k, 1 - 0.533 * k)
			s.laugh.alpha = k
		end
		-- the lightning goes when its animation ends
		for _, p in feProps(u, "intro1") do
			if p.alpha > 0 and p.finished then
				p.alpha = 0
			end
		end
		-- the obstacles move, the falling Boyfriend falls, the balls fly
		for i = #s.timers, 1, -1 do
			local o = s.timers[i]
			if o.vx then
				o.spr.x += o.vx * dt
				o.spr.y += (o.vy or 0) * dt
				o.vy = (o.vy or 0) + (o.ay or 0) * dt
				o.spr.angle = (o.spr.angle or 0) + (o.av or 0) * dt
			end
			if o.dead then
				table.remove(s.timers, i)
			end
		end
		-- the embers of the super part
		if s.embers then
			for _, e in s.particles do
				e.phase += dt * 3 * s.speed
				e.spr.y -= e.vy * dt * 3 * s.speed
				e.spr.x = e.base + math.sin(e.phase * 0.9) * e.sway
				e.spr.alpha = 0.35 + 0.3 * math.sin(e.phase * 2.3)
				if e.spr.y < -600 then
					e.spr.y = GAME_H + 5 + math.random() * 55
					e.base = -800 + math.random() * 1900
				end
			end
		end
		-- the made characters play on
		local step = Conductor.instance:stepLengthMs()
		for _, c in s.chars do
			if c.alpha > 0 then
				c:update(dt, step)
			end
		end
		for _, a in s.animated do
			if a.update and a.alpha > 0 then
				a:update(dt)
			end
		end
	end,

	render = function(u: any, camera: any)
		for _, c in u.s.chars or {} do
			c:render(camera)
		end
	end,

	event = function(u: any, name: string, v1: string, v2: string)
		Scripts.feEvent(u, name, v1, v2)
	end,

	reset = function(u: any)
		local play = u.play
		for _, c in u.s.chars or {} do
			c:destroy()
		end
		for _, o in u.s.timers or {} do
			if o.spr and o.spr.destroy and not o.inUnder then
				o.spr:destroy()
			end
		end
		for _, q in play.extraPanels or {} do
			if q.clip then
				q.clip:Destroy()
			end
		end
		play.extraPanels = nil
		if play.hud then
			play.hud.iconHook = nil
		end
	end,
}

-- a timer list entry for a moving sprite (velocity, acceleration, spin)
local function feMover(u: any, spr: any, vx: number, vy: number, av: number?): any
	local o = { spr = spr, vx = vx, vy = vy, av = av or 0, ay = 0 }
	table.insert(u.s.timers, o)
	return o
end

function Scripts.feBall(u: any, beat: number)
	local play = u.play
	local s = u.s
	local balls = { "water", "electric", "fire", "rings" }
	local vol = 0.4
	local which = balls[math.random(1, 3)]
	if beat >= 640 then
		vol, which = 0.75, "super"
	end
	local ball = feWorldPic(u, "feball" .. which, 0, 0, 302, "idle")
	ball.animations.idle.fps = 8
	ball.alpha = 1
	local side = math.random(0, 3)
	if side == 0 then
		ball.x, ball.y = -1100, -720 + math.random() * 1270
	elseif side == 1 then
		ball.x, ball.y = 900, -720 + math.random() * 1270
	elseif side == 2 then
		ball.x, ball.y = -1100 + math.random() * 2000, -720
	else
		ball.x, ball.y = -1100 + math.random() * 2000, 550
	end
	local crochet = Conductor.instance:beatLengthMs()
	local o = feMover(u, ball, (-100 - ball.x) * 1000 / (crochet * 1.5), (-85 - ball.y) * 1000 / (crochet * 1.5))
	play.clock:wait(crochet / 750, function()
		if u.s ~= s then
			return
		end
		local sh = s.shields[which]
		if sh then
			for _, other in s.shields do
				other.alpha = 0
			end
			sh.scaleX, sh.scaleY = 0.07, 0.7
			u:tween("feShield", sh, { scaleX = 0.7, scaleY = 0.7 }, crochet / 1000 * 3, require(Funkin.Engine.Clock).Ease.backOut)
			sh.alpha = 1
		end
		if beat >= 640 then
			feFlash(u, crochet / 250)
			s.blackOver.color = Color3.new(1, 1, 1)
			s.blackOver.alpha = 1
		end
		Audio.playOnce("unoff_feball" .. which, vol)
		play.camGame:shake(0.015, 0.15)
		play.camHUD:shake(0.0075, 0.15)
		ball.alpha = 0
		o.dead = true
	end)
end

-- finalescapeEvent attack: an obstacle flies in at the top or the bottom, with three warnings; jump over
-- the bottom one (up), slide under the top one (down), or Boyfriend is hit (0.3 health)
function Scripts.feAttack(u: any, where: string)
	local play = u.play
	local s = u.s
	if Conductor.instance.songPosition >= 133923.077 then
		return
	end
	local bot = where == "bot"
	local crochet = Conductor.instance:beatLengthMs() / 1000
	local k = tostring(math.random(1, 7))
	local ob = feWorldPic(u, "feobstacles", 0, 0, 301, k, true)
	ob:play("idle")
	ob.alpha = 1
	ob.scaleX, ob.scaleY = 1.3, 1.3
	ob:updateHitbox()
	ob.x, ob.y = 1100, if bot then 350 else 50
	ob.angle = math.random() * 720 - 360
	feMover(u, ob, -2000, 0, math.random() * 100 - 50)
	local warn = feWorldPic(u, "fewarning", 300, 300, 302)
	warn.scrollX, warn.scrollY = 0.1, 0.1
	warn.x, warn.y = 900, if bot then 500 else 200
	local Ease = require(Funkin.Engine.Clock).Ease
	local function flashWarn(sign: number, dy: number)
		Audio.playOnce("unoff_fewarnin", 0.9)
		warn.alpha = 1
		warn.scaleX, warn.scaleY = 1.1, 1.1
		warn.angle = 5 * sign
		u:tween("feWarn" .. tostring(warn), warn, { alpha = 0, angle = 0, y = warn.y + dy, scaleX = 1, scaleY = 1 }, crochet, feCubeOut)
	end
	flashWarn(if bot then 1 else -1, 0)
	local loops = 4
	local function tick()
		loops -= 1
		if u.s ~= s then
			return
		end
		if loops == 2 then
			warn.alpha = 0
			play.clock:wait(0.1, function()
				if u.s ~= s or play.isBotPlay then
					return
				end
				if (bot and s.act ~= "jump") or (not bot and s.act ~= "slide") then
					play.camGame:shake(0.01, 0.1)
					play.camHUD:shake(0.005, 0.1)
					play.health = math.max((play.health or 1) - 0.3, 0)
					ob.alpha = 0
					Audio.playOnce("unoff_fehit", 1)
					s.act = "hit"
					local boy = play.stage:getCharacter("boy")
					if boy then
						boy.canPlayOtherAnims = true
						boy:playAnimation("hit", true, true)
					end
				end
			end)
		elseif loops > 2 then
			flashWarn(if bot then -1 else 1, if bot then 10 else -10)
		elseif loops == 0 then
			ob.alpha = 0
			return
		end
		play.clock:wait(crochet, tick)
	end
	play.clock:wait(crochet, tick)
	local _ = Ease
end

-- finalescapeEvent and ScreenBorders
function Scripts.feEvent(u: any, name: string, v1: string, v2: string)
	local play = u.play
	local s = u.s
	local Ease = require(Funkin.Engine.Clock).Ease
	local c = feCrochet()
	local dad, boy = play.stage:getCharacter("dad"), play.stage:getCharacter("boy")
	if name == "ScreenBorders" then
		local secs = tonumber(v2) or 1
		if tonumber(v1) == 1 then
			u:tween("feTop", s.top, { y = -50 }, secs, feCubeOut)
			u:tween("feBot", s.bot, { y = GAME_H - 100 }, secs, feCubeOut)
		else
			u:tween("feTop", s.top, { y = -150 }, secs, feCubeOut)
			u:tween("feBot", s.bot, { y = GAME_H }, secs, feCubeOut)
		end
		if s.bruh then
			u:tween("feTop", s.top, { y = -s.top.height }, 1, feCubeOut)
		end
		return
	end
	if name == "Set Property" and v1 == "camZoomingMult" then
		if tonumber(v2) == 0 then
			s.zoomRate = s.zoomRate or play.cameraZoomRate
			play.cameraZoomRate = 0
		elseif s.zoomRate then
			play.cameraZoomRate = s.zoomRate
			s.zoomRate = nil
		end
		return
	end
	if name ~= "finalescapeEvent" then
		return
	end
	-- what a part's changeCharacter leaves to the script: where the new one stands
	s.pendingMove = s.pendingMove or {}
	local function after(id: string, fn: (any) -> ())
		for _, slot in { "dad", "boy" } do
			local c = play.stage:getCharacter(slot)
			if c and c.charId == id then
				s[slot .. "Id"] = id
				fn(c)
				return
			end
		end
		s.pendingMove[id] = fn
	end
	if v1 == "lightning" then
		for _, p in feProps(u, "intro1") do
			if p.play then
				p:play("variant" .. math.random(1, 3), true)
			end
			p.alpha = 1
		end
	elseif v1 == "freakYouVideo" or v1 == "fuckYouVideo" then
		u:clearVideos()
		u.gameBlack.alpha = 0
		feFlash(u, c * 4)
		play.currentCameraZoom = 1.4
		u:tween("feZoom", play, { currentCameraZoom = 0.8 }, c * 20, feExpoInOut)
		s.camOffY = -100
		u:tween("feCamOffY", s, { camOffY = 0 }, c * 12, feCubeOut)
		if dad then
			dad.alpha = 0
		end
		s.eyes.alpha = 0
		if boy then
			boy.alpha = 0
		end
		s.introY = -1410
		u:tween("feIntroY", s, { introY = -410 }, c * 20, feCubeOut)
	elseif v1 == "fadeEyes" then
		u:tween("feEyes", s.eyes, { alpha = 1 }, c * 4, Ease.cubeInOut)
	elseif v1 == "fadeDad" then
		u:tween("feEyes", s.eyes, { alpha = 0 }, c * 2, Ease.cubeInOut)
		if dad then
			u:tween("feDad", dad, { alpha = 1 }, c * 4, Ease.cubeInOut)
		end
	elseif v1 == "intro" then
		u:tween("feBlack", s.black, { alpha = 0 }, c * 4, Ease.cubeInOut)
		if boy then
			u:tween("feBoy", boy, { alpha = 1 }, c * 4, Ease.cubeInOut)
		end
		-- the floor goes from black to its own colours
		for _, p in feProps(u, "intro9") do
			local box = { k = 0 }
			u:tween("feFloor", box, { k = 1 }, c * 4, Ease.cubeInOut)
			s.floorBox = box
			p.feTint = true
		end
		s.eyes.alpha = 0
		s.eyesGone = true
	elseif v1 == "fadeNotes" then
		for i = 4, 7 do
			local l = s.lanes[i]
			local to = l.y + (if Preferences.downscroll then -10 else 10)
			play.clock:wait((i - 4) / 4, function()
				u:tween("feLaneFade" .. i, l, { a = 1, y = to }, c * 4, Ease.cubeInOut)
			end)
		end
	elseif v1 == "yeahbf" then
		if dad then
			dad.alpha = 0
		end
		s.yeah.alpha = 1
		s.yeah:play("idle", true)
		s.yeah:screenCenter()
		for _, i in { 5, 6, 7, 9 } do
			feShow(u, "intro" .. i, false)
		end
		play.currentCameraZoom = 2
		u:tween("feZoom", play, {}, 0)
	elseif v1 == "secondsection" then
		u:tween("feZoom", play, {}, 0)
		play.currentCameraZoom = 0.8
		s.floatK = 3
		s.yeah.alpha = 0
		feFlash(u, c * 4)
		feGroup(u, "intro", false)
		feShow(u, "intro1", true)
		feGroup(u, "second", true)
		feMoveProps(u, "intro1", 0, -400)
		feHudBits(u, 1, 1)
		feLaneDefaults(u)
		for i = 4, 7 do
			s.lanes[i].a = 1
		end
		feHealthShow(u, true)
		s.hb.live, s.hb.drainOn = true, true
		play.health = 2
		if boy then
			boy.alpha = 1
		end
		if dad then
			u:tween("feDad", dad, {}, 0)
			dad.alpha = 1
		end
		after("boy-fe2-unoff", function(b)
			if b.feMoved2 then
				return
			end
			b.feMoved2 = true
			local x, y = feGet(b, "boy")
			feSet(b, "boy", x + 400, y - 100)
		end)
		for _, l in { s.legs2, s.legs2back } do
			if l then
				l.alpha = 1
			end
		end
		feShow(u, "xenoring", true)
		s.bg = "second"
	elseif v1 == "thirdsection" then
		feFlash(u, c * 4)
		after("boy-fe3-unoff", function(b)
			local x = feGet(b, "boy")
			feSet(b, "boy", x - 10, nil)
		end)
		feMoveProps(u, "intro1", 0, 400)
		feGroup(u, "second", false)
		feShow(u, "second11", true)
		feShow(u, "second12", true)
		feGroup(u, "intro", true, { 5, 6, 7, 9 })
		feGroup(u, "third", true)
		feShow(u, "xenoring", false)
		if s.legs3 then
			s.legs3.alpha = 1
		end
		for _, l in { s.legs2, s.legs2back } do
			if l then
				l.alpha = 0
			end
		end
		s.bg = "third"
	elseif v1 == "fadecam" then
		-- (the black sheet moves over everything, the HUD too)
		s.blackOver = s.blackOver or black(u, 1999500)
		s.blackOver.visible = true
		s.blackOver.alpha = 0
		u:tween("feBlackOver", s.blackOver, { alpha = 1 }, c * 2.5)
	elseif v1 == "backsecondsection" then
		if s.blackOver then
			s.blackOver.alpha = 1
			u:tween("feBlackOver", s.blackOver, { alpha = 0 }, c)
		end
		feGroup(u, "intro", false)
		feShow(u, "intro1", true)
		feGroup(u, "second", true)
		for i = 0, 2 do
			feGone(u, "third" .. i)
		end
		feMoveProps(u, "intro1", 0, -400)
		feShow(u, "xenoring", true)
		-- (Psych takes bf-fe2 back as it was, still 400 right and 100 up of its spot; this game puts a
		-- character back on its spot, so the move is made again, or Boy stands left of his legs)
		after("boy-fe2-unoff", function(b)
			b.feMoved2 = true
			local x, y = feGet(b, "boy")
			feSet(b, "boy", x + 400, y - 100)
		end)
		for _, l in { s.legs2, s.legs2back } do
			if l then
				l.alpha = 1
			end
		end
		if s.legs3 then
			s.legs3.alpha = 0
		end
		s.bg = "second"
	elseif v1 == "cinematicbars" then
		local h = GAME_H / 2 + 50
		for _, b in { s.top, s.bot } do
			b.height, b.frameHeight = h, h
		end
		s.top.y = s.top.y + 150 - h
		u:tween("feTop", s.top, { y = GAME_H / 2 - h }, c * 2, cubeIn)
		u:tween("feBot", s.bot, { y = GAME_H / 2 }, c * 2, cubeIn)
	elseif v1 == "fourthsection" then
		s.bruh = true
		after("xeno-handfe-unoff", function(d)
			feSet(d, "dad", -1000, -600)
			local box = { x = -1000, y = -600 }
			u:tween("feHandDad", box, { x = -350, y = -200 }, 20)
			s.handBox = box
		end)
		after("boy-fe4-unoff", function(b)
			feSet(b, "boy", 250, 150)
		end)
		feShow(u, "floor4", true)
		feShow(u, "second9", false)
		for _, l in { s.legs2, s.legs2back } do
			if l then
				l.alpha = 0
			end
		end
		if s.legs4 then
			s.legs4.alpha = 1
		end
		feShow(u, "xenoring", false)
		for i = 0, 5 do
			feMoveProps(u, "second" .. i, 0, -300)
		end
		s.bg = "fourth"
	elseif v1 == "startingrun" then
		s.blackOver = s.blackOver or black(u, 1999500)
		s.blackOver.visible = true
		u:tween("feBlackOver", s.blackOver, { alpha = 1 }, c * 4)
	elseif v1 == "startfifthsection" then
		s.up.alpha, s.down.alpha = 1, 1
		s.up.x -= s.down.width
		u:tween("feUp", s.up, { y = 400 }, 1, Ease.backOut)
		u:tween("feDown", s.down, { y = 400 }, 1, Ease.backOut)
		play.clock:wait(1, function()
			u:tween("feUp", s.up, { y = 900 }, 1, feBackIn)
			u:tween("feDown", s.down, { y = -200 }, 1, feBackIn)
		end)
		feFlash(u, c * 4)
		if s.blackOver then
			u:tween("feBlackOver", s.blackOver, {}, 0)
			s.blackOver.alpha = 0
		end
		s.act, s.press = "", ""
		s.hb.drainOn = false
		after("boy-ferunning-unoff", function(b)
			local x, y = feGet(b, "boy")
			feSet(b, "boy", x, y + 50)
			b.canPlayOtherAnims = true
			b:playAnimation("intro", true, true)
		end)
		if dad then
			dad.alpha = 0
		end
		if s.legs4 then
			s.legs4.alpha = 0
		end
		feGone(u, "floor4")
		feShow(u, "floor5", true)
		for i = 0, 5 do
			feMoveProps(u, "second" .. i, if i == 3 then 150 else 0, 400)
		end
		for i = 6, 8 do
			feShow(u, "second" .. i, false)
		end
		s.bg = "fifth"
	elseif v1 == "attack" then
		Scripts.feAttack(u, v2)
	elseif v1 == "jumpscarelol" then
		s.jump.alpha = 1
		play.clock:wait(c * 2, function()
			s.jump.alpha = 0
		end)
	elseif v1 == "wontgetaway" then
		if Conductor.instance.songPosition < 125000 then
			s.hudSaved = play.hudAlpha or 1
			play.hudAlpha = 0
			feFlash(u, c * 2)
			u:startVideo("you know", Conductor.instance.songPosition, "camOther", false)
		end
	elseif v1 == "wontgetaway2" then
		if Conductor.instance.currentBeat <= 409 then
			u:clearVideos()
		end
		feFlash(u, c * 4)
		play.hudAlpha = s.hudSaved or 1
		feShow(u, "floor5", true)
	elseif v1 == "waterxd" then
		-- the UP and DOWN signs go for good here (upSign.destroy(); downSign.destroy()): without this the
		-- DOWN sign showed in the drowning part
		u:tween("feUp", s.up, {}, 0)
		u:tween("feDown", s.down, {}, 0)
		s.up.alpha, s.down.alpha = 0, 0
		s.up.visible, s.down.visible = false, false
		if Conductor.instance.songPosition >= 133923.077 then
			return
		end
		play.clock:wait(c * 2, function()
			if u.s ~= s then
				return
			end
			local fade = feWorldPic(u, "fetransition", 100, 100, 350)
			fade.scaleX = 10000
			fade:updateHitbox()
			fade.x, fade.y = -1000, 800
			fade.alpha = 1
			local water = Sprite.solid(play.gameLayer, Color3.new(1, 0, 0), 3000, 1600, "FEWater")
			water.x, water.y = -1000, 2200
			water.zIndex = 353
			table.insert(u.under, water)
			local fall = feWorldPic(u, "fefalling", 300, 300, 356)
			fall.scaleX, fall.scaleY = 0.6, 0.6
			fall:updateHitbox()
			fall.x, fall.y = 250, -1000
			fall.angle = -120
			fall.color = Color3.new(0, 0, 0)
			fall.alpha = 1
			local mover = feMover(u, fall, 0, 2500, 100)
			for _, p in feProps(u, "floor5") do
				u:tween("feFloor5", p, { x = p.x + 200 }, 1, Ease.cubeInOut)
			end
			u:tween("hudAlpha", play, { hudAlpha = 0 }, 1, Ease.cubeInOut)
			s.zoomBefore = play.currentCameraZoom
			u:tween("feZoom", play, { currentCameraZoom = 0.5 }, 3, feCubeOut)
			u:tween("offset", u.offset, { y = 2000 }, 1, Ease.cubeInOut)
			play.clock:wait(c * 4, function()
				if u.s ~= s then
					return
				end
				fall.color = Color3.new(0, 1, 1)
				mover.vy, mover.ay = 100, 1000
				feGone(u, "floor5")
				if boy then
					boy.alpha = 0
				end
				u:tween("feWater", water, { y = water.y - 600 }, 1.5, Ease.sineOut)
				feGroup(u, "second", false)
			end)
			play.clock:wait(c * 10, function()
				if u.s ~= s then
					return
				end
				u:tween("hudAlpha", play, {}, 0)
				u:tween("feZoom", play, {}, 0)
				u:tween("offset", u.offset, {}, 0)
				u.offset.y = 0
				play.currentCameraZoom = s.zoomBefore or play.currentCameraZoom
				play.hudAlpha = 0
				fade.alpha = 0
				fall.alpha = 0
				mover.dead = true
				u:tween("feWater", water, {}, 0)
				water.y -= 2000
				u:tween("feWaterA", water, { alpha = 0 }, 3, Ease.cubeInOut)
			end)
		end)
	elseif v1 == "fadewaterxd" then
		s.bg = "water"
		feHudBits(u, 0, 0)
		feHealthShow(u, false)
		s.hb.live = false
		u:tween("hudAlpha", play, { hudAlpha = 1 }, 2.2)
		u:tween("feDrown", s.drown, { alpha = 1 }, 3)
		local corners = gapCorners()
		for i = 0, 3 do
			s.lanes[i].x = -1000
			local l = s.lanes[4 + i]
			l.x = corners[i + 1]
			l.a = 0
			local to = yourLineY()
			l.y = to + (if Preferences.downscroll then 30 else -30)
			play.clock:wait(i / 4, function()
				u:tween("feLaneFade" .. (4 + i), l, { a = 1, y = to }, c * 4, feCubeOut)
			end)
		end
		feGroup(u, "second", false)
		if boy then
			boy.alpha = 0
		end
		feGone(u, "floor5")
		u.offset.y = 0
	elseif v1 == "showbflol" then
		if s.drownBoy then
			s.drownBoy.alpha = 1
			local box = { x = 2000 }
			s.drownBox = box
			u:tween("feDrownBoy", box, { x = 600 }, 2, feCubeOut)
		end
	elseif v1 == "flackback" then
		s.fbc += 1
		local n = s.fbc
		-- the third flashback (Girl's outline) is left out on purpose: Roblox took the picture down
		if n ~= 3 and n <= 4 then
			local pic = feHudPic(u, "feflash" .. n, 1280, 720, 1998100 + n)
			pic.scaleX, pic.scaleY = 0.6, 0.6
			pic:updateHitbox()
			pic.x = -50
			pic.y = (GAME_H - pic.height) / 2
			u:tween("feFlashback" .. n, pic, { x = 0, alpha = 0.7 }, 1, feCubeOut)
			play.clock:wait(1, function()
				u:tween("feFlashback" .. n, pic, { alpha = 0, y = pic.y - 50 }, 1, cubeIn)
			end)
		end
	elseif v1 == "endwatersection" then
		if s.drownBox then
			u:tween("feDrownBoy", s.drownBox, { x = 2000 }, 6, cubeIn)
		end
		local box = { k = 0 }
		u:tween("feRed", box, { k = 1 }, c * 17, feSineIn)
		s.redBox = box
	elseif v1 == "evillaugh" then
		s.laugh.alpha = 1
		s.laugh:play("idle", true)
		local box = { k = 0 }
		u:tween("feLaughRed", box, { k = 1 }, c * 10, feSineIn)
		s.laughBox = box
	elseif v1 == "grandxenopart" then
		feHudBits(u, 1, 1)
		feHealthShow(u, true)
		s.hb.live = true
		s.laugh.alpha, s.drown.alpha = 0, 0
		if s.drownBoy then
			s.drownBoy.alpha = 0
		end
		s.redBox, s.laughBox = nil, nil
		if boy then
			boy.alpha = 1
		end
		if dad then
			dad.alpha = 1
		end
		-- the intro's pictures twice as big (from their corners), 900 left and 200 up
		for i = 0, 9 do
			for _, p in feProps(u, "intro" .. i) do
				local w, h = (p.frameWidth or 0) * p.scaleX, (p.frameHeight or 0) * p.scaleY
				local cx, cy = p.feBX + (p.frameWidth or 0) * (1 - p.scaleX) / 2, p.feBY + (p.frameHeight or 0) * (1 - p.scaleY) / 2
				p.scaleX *= 2
				p.scaleY *= 2
				local nx = cx - (p.frameWidth or 0) * (1 - p.scaleX) / 2 - 900
				local ny = cy - (p.frameHeight or 0) * (1 - p.scaleY) / 2 - 200
				local _ = w + h
				p.x, p.y = nx, ny
				p.feBX, p.feBY = nx, ny
			end
		end
		feGroup(u, "intro", true, { 5, 6, 7, 9 })
		s.fade = feWorldPic(u, "fefade", 100, 100, 1997500)
		s.fade.scaleX, s.fade.scaleY = 2500, 1
		s.fade:updateHitbox()
		s.fade.x, s.fade.y = -1300, 0
		s.fade.alpha = 1
		after("xeno-fegrand-unoff", function(d)
			local x = feGet(d, "dad")
			feSet(d, "dad", x - 100, nil)
			d.danceEvery = 9999
		end)
		after("boy-marionette-unoff", function(b)
			feSet(b, "boy", -340, -900)
			b.alpha = 0
		end)
		if s.handBoy then
			s.handBoy.alpha = 1
		end
		s.bg = "hand"
	elseif v1 == "laughxenotwo" then
		if s.xenoLaugh and dad then
			local x, y = feGet(dad, "dad")
			feMoveChar(s.xenoLaugh, x, y)
			s.xenoLaugh.alpha = 1
			s.xenoLaugh.canPlayOtherAnims = true
			s.xenoLaugh:playAnimation("risa", true, true)
			-- (the hand's Xeno goes; the laughing one has no hand)
			dad.alpha = 0
		end
	elseif v1 == "marionette" then
		if s.fade then
			s.fade.alpha = 0
		end
		feFlash(u, c * 4)
		s.bg = "marionette"
		if s.xenoLaugh then
			s.xenoLaugh.alpha = 0
		end
		if s.handBoy then
			s.handBoy.alpha = 0
		end
		if boy then
			boy.alpha = 1
		end
		-- (the grand Xeno's body went at the laugh; only his hand, off the top of the screen, is left)
		if dad then
			dad.alpha = 0
		end
		feGroup(u, "intro", false)
		feGroup(u, "carnival", true)
		s.blackOver = s.blackOver or black(u, 1999500)
		s.blackOver.visible = true
	elseif v1 == "aaacinematica" then
		if s.blackOver then
			u:tween("feBlackOver", s.blackOver, { alpha = 0 }, c * 4, feExpoIn)
		end
		s.bg = "none"
		u:tween("hudAlpha", play, { hudAlpha = 0 }, c * 4)
	elseif v1 == "superbf" then
		for _, sh in s.shields do
			sh.alpha = 0
		end
		u:clearVideos()
		feFlash(u, c * 4)
		s.bg = "super"
		u:tween("hudAlpha", play, {}, 0)
		play.hudAlpha = 1
		for i = 0, 3 do
			feGone(u, "carnival" .. i)
		end
		after("boy-superfe-unoff", function(b)
			local x = feGet(b, "boy")
			feSet(b, "boy", x + 300, nil)
		end)
		feGroup(u, "second", true)
		feShow(u, "intro1", true)
		feMoveProps(u, "intro1", 400, 0)
		feShow(u, "xenoring", true)
		u.vxBy = { second0 = -1000, second1 = -200, second2 = -400, second4 = -2000, second5 = -2500 }
		s.floatK = 4
		feHudBits(u, 1, 1)
		feLaneDefaults(u)
		s.aura.alpha = 1
		s.hb.color.color = Color3.fromRGB(0xFE, 0xD2, 0x4D)
		s.hb.live, s.hb.drainOn, s.hb.drain = true, true, 0.00025
		play.health = 2
		feHealthShow(u, true)
	elseif v1 == "sides" then
		feFlash(u, c * 4)
		feGroup(u, "second", false)
		feGroup(u, "intro", true, { 5, 6, 7, 9 })
		s.bg = "sides"
		s.ring = feWorldPic(u, "fering", 600, 600, 20)
		s.ring.scaleX, s.ring.scaleY = 2, 2
		s.ring:updateHitbox()
		s.ring.x, s.ring.y = 6400, -500
		s.ring.alpha = 1
		after("xeno-rightfinale-unoff", function(d)
			feSet(d, "dad", 7550, -100)
		end)
		after("boy-leftfinale-unoff", function(b)
			feSet(b, "boy", 170, -60)
		end)
		-- cameraLeft and cameraRight: half the screen each, the left one at the world's corner, the right
		-- one 8000 to the right, both a little closer than the game camera
		local z = (play.currentCameraZoom or 1) + 0.2
		local left = { x = 0, w = GAME_W / 2, zoom = z, absolute = true, targetX = GAME_W / 4, targetY = GAME_H / 2, zBase = 1999990, zOrder = 1 }
		local right = { x = GAME_W / 2, w = GAME_W / 2, zoom = z, absolute = true, targetX = 8000 + GAME_W / 4, targetY = GAME_H / 2, zBase = 1999990, zOrder = 2 }
		play.extraPanels = { left, right }
		s.sides = { left = left, right = right }
		s.aura.scaleX, s.aura.scaleY = 3, 3
		s.aura:updateHitbox()
		s.aura.x -= 400
		s.aura.y = -400
		s.aura.alpha = 1
		feShow(u, "xenoring", false)
	elseif v1 == "superpals" then
		s.embers = true
		feHealthShow(u, false)
		if #s.particles == 0 then
			for _ = 1, 46 do
				local big = math.random() < 0.3
				local sz = if big then 20 else 10
				local col = if math.random() < 0.7 then Color3.fromRGB(255, 145, 55) else Color3.fromRGB(255, 236, 65)
				local e = Sprite.solid(play.gameLayer, col, sz, sz, "FEEmber")
				e.zIndex = 1996600
				e.x, e.y = -800 + math.random() * 1900, -600 + math.random() * (GAME_H + 600)
				table.insert(u.under, e)
				table.insert(s.particles, { spr = e, vy = (if big then 30 else 12) + math.random() * (if big then 30 else 18), phase = math.random() * math.pi * 2, sway = 6 + math.random() * 16, base = e.x })
			end
		end
		feHudBits(u, nil, 0)
		feGroup(u, "intro", true)
		for _, p in feProps(u, "intro9") do
			p.x, p.y = -948 - 700, 230 + 350
		end
		feFlash(u, c * 2)
		for _, ch in { boy, dad } do
			if ch then
				ch.alpha = 0
			end
		end
		s.aura.alpha = 0
		for _, q in play.extraPanels or {} do
			if q.clip then
				q.clip:Destroy()
			end
		end
		play.extraPanels = nil
		s.bfSuper.y = 250
		s.bfSuper.alpha = 1
		u:tween("feBfSuperS", s.bfSuper, { scaleX = 0.85, scaleY = 0.85, y = 325 }, c * 4, feCubeOut)
		u:tween("feSpeed", s, { speed = 6 }, c * 10 / 3, feExpoIn)
		s.pals.x, s.pals.y = -300, -250
		s.pals.alpha = 0.45
		u:tween("fePals", s.pals, { scaleX = 0.85, scaleY = 0.85, y = -325, alpha = 0.85 }, c * 4, feCubeOut)
		u:tween("feWhite", s.white, { alpha = 1 }, c * 4, feExpoIn)
		if s.blackOver then
			s.blackOver.color = Color3.new(1, 1, 1)
			u:tween("feBlackOver", s.blackOver, { alpha = 1 }, c * 4, feExpoIn)
		end
		u:tween("feZoom", play, { currentCameraZoom = 1 }, c * 4, feExpoIn)
	elseif v1 == "normal" then
		s.speed = 2
		feHealthShow(u, true)
		feHudBits(u, nil, 1)
		s.bfSuper.alpha, s.pals.alpha = 0, 0
		if s.blackOver then
			u:tween("feBlackOver", s.blackOver, {}, 0)
			s.blackOver.alpha = 0
		end
		u:tween("feWhite", s.white, {}, 0)
		s.white.alpha = 0
		for _, ch in { boy, dad } do
			if ch then
				ch.alpha = 1
			end
		end
		if s.ring then
			s.ring.alpha = 0
		end
		feFlash(u, c * 4)
		for i = 0, 9 do
			if i ~= 1 then
				feGone(u, "intro" .. i)
			end
		end
		feGroup(u, "second", true)
		feShow(u, "intro1", true)
		s.bg = "super"
		feShow(u, "xenoring", true)
		u.vxBy = { second0 = -2500, second1 = -600, second2 = -1200, second4 = -3000, second5 = -4500 }
		s.floatK = 6
		s.aura.alpha = 1
		s.aura.scaleX, s.aura.scaleY = 0.65, 0.65
		s.aura:updateHitbox()
	elseif v1 == "finale" then
		feFlash(u, c * 4)
		feGone(u, "xenoring")
		s.bg = "finale"
		after("xeno-fefinale-unoff", function(d)
			feSet(d, "dad", -800, -250)
		end)
		after("boy-superfinale-unoff", function(b)
			feSet(b, "boy", 300, -500)
		end)
		s.aura.scaleX, s.aura.scaleY = 2, 2
		s.aura:updateHitbox()
		s.aura.x, s.aura.y = 300 - 50, -500 - 250
		for i = 6, 9 do
			feGone(u, "second" .. i)
		end
	elseif v1 == "ending" then
		-- (the finale picture is out: Roblox suspended the account over its blood; the user's call)
		s.finale.alpha = 0
		local sx, sy = s.finale.scaleX, s.finale.scaleY
		u:tween("feFinale", s.finale, { scaleX = sx / 1.2, scaleY = sy / 1.2 }, c * 12, feCubeOut)
		feFlash(u, c * 8)
		for _, ch in { boy, dad } do
			if ch then
				ch.alpha = 0
			end
		end
		s.aura.alpha = 0
		feGone(u, "intro1")
		for i = 0, 12 do
			feGone(u, "second" .. i)
		end
		s.bg = "ending"
		s.hb.drainOn = false
		play.health = 2
		feHealthShow(u, false)
		feLaneDefaults(u)
		feHudBits(u, 0, 0)
		u:tween("hudAlpha", play, { hudAlpha = 0 }, c * 8)
	elseif v1 == "tvoff" then
		s.embers = false
		for _, e in s.particles do
			e.spr.alpha = 0
		end
		u:tween("feFinale", s.finale, {}, 0)
		s.finale.color = Color3.new(1, 1, 1)
		s.finale.feWhite = true
		s.bg = "tvfinal"
	end
end


return Scripts
