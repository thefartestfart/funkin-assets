--!strict
-- ChartConverter: reads a chart in any of the common Friday Night Funkin' formats and turns
-- it into the one shape the game plays (V-Slice's, the format Funkin 0.8 uses):
--
--   { scrollSpeed, notes = { { time, data, length, kind } }, events = { { time, kind, value } },
--     format, timeChanges?, meta? }
--
-- data is 0-3 for the player's notes and 4-7 for the opponent's (direction = data % 4).
--
-- Formats it understands:
--   "vslice"      Funkin 0.3 and later: { version, scrollSpeed, notes, events }. Both the full
--                 chart file (notes and scrollSpeed keyed by difficulty) and the one-difficulty
--                 files tools/build_assets.py writes.
--   "psych"       Psych Engine 0.4 to 0.7 (and the original game before 0.3): { song = { bpm,
--                 speed, player1, player2, girlVersion, stage, notes = sections, events } }.
--                 In each section, notes 0-3 belong to whoever mustHitSection names. Old files
--                 that keep notes and speed per difficulty ({ normal = sections }) work too.
--   "psych_v1"    Psych Engine 1.0: the same, but notes 0-3 are always the player's.
--   "codename"    Codename Engine: { strumLines = { { type, characters, notes } }, events,
--                 scrollSpeed, noteTypes, stage }. Its BPM lives in the song's meta.json, so
--                 pass it as options.bpm if the chart doesn't carry one.
--
-- Psych and Codename charts carry their own tempo, characters and stage; those come back as
-- timeChanges and meta (shaped like a V-Slice metadata file), so a song can be played from
-- the chart alone.
--
-- Events are turned into the V-Slice events the game plays (FocusCamera, ZoomCamera,
-- SetCameraBop, PlayAnimation, ScrollSpeed) where there is one, plus AddCameraZoom for the
-- Psych and Codename "Add Camera Zoom". Anything else is kept under its own name with its
-- values, so a stage script could still use it.

local ChartConverter = {}

export type Note = { time: number, data: number, length: number, kind: string?, params: any? }
export type Event = { time: number, kind: string, value: any }
export type TimeChange = { t: number, bpm: number, n: number, d: number }
export type Chart = {
	scrollSpeed: number,
	notes: { Note },
	events: { Event },
	format: string,
	timeChanges: { TimeChange }?,
	meta: any?,
}
export type Options = { difficulty: string?, bpm: number?, songId: string? }

-- Psych and Codename stage names that have a different name in Funkin 0.8
local STAGE_NAMES: { [string]: string } = {
	stage = "mainStage",
	spooky = "spookyMansion",
	philly = "phillyTrain",
	limo = "limoRide",
	mall = "mallXmas",
	mallEvil = "mallEvil",
	school = "school",
	schoolEvil = "schoolEvil",
	tank = "tankmanBattlefield",
}

-- Psych note types with a V-Slice note kind of the same meaning
local PSYCH_KINDS: { [string]: string } = {
	["Alt Animation"] = "alt",
	["No Animation"] = "noanim",
	["GIRL Sing"] = "girl",
	["Hurt Note"] = "hurt",
}

local function num(v: any, default: number): number
	local n = tonumber(v)
	if n == nil or n ~= n then
		return default
	end
	return n
end

local function str(v: any): string
	if v == nil then
		return ""
	end
	return tostring(v)
end

local function stageName(id: any): string?
	if type(id) ~= "string" or id == "" then
		return nil
	end
	return STAGE_NAMES[id] or id
end

------------------------------------------------------------------------
-- detecting the format
------------------------------------------------------------------------

function ChartConverter.detect(data: any): string?
	if type(data) ~= "table" then
		return nil
	end
	if data.codenameChart == true or type(data.strumLines) == "table" then
		return "codename"
	end
	local song = if type(data.song) == "table" then data.song else data
	if type(song.notes) == "table" and (song.notes[1] == nil or type(song.notes[1]) == "table") then
		local first = song.notes[1]
		if first == nil and type(data.song) == "table" then
			-- the old multi-difficulty layout: song.notes = { normal = sections, hard = sections }
			local _, sections = next(song.notes)
			if type(sections) == "table" then
				first = sections[1]
			end
		end
		if first ~= nil and (first.sectionNotes ~= nil or first.mustHitSection ~= nil) then
			if type(song.format) == "string" and string.sub(song.format, 1, 8) == "psych_v1" then
				return "psych_v1"
			end
			return "psych"
		end
	end
	if data.version ~= nil or data.scrollSpeed ~= nil then
		if type(data.notes) == "table" then
			return "vslice"
		end
	end
	-- a Psych chart with no sections at all
	if type(song.bpm) == "number" and (song.player1 ~= nil or song.speed ~= nil) then
		if type(song.format) == "string" and string.sub(song.format, 1, 8) == "psych_v1" then
			return "psych_v1"
		end
		return "psych"
	end
	if type(data.notes) == "table" then
		return "vslice"
	end
	return nil
end

------------------------------------------------------------------------
-- V-Slice
------------------------------------------------------------------------

local function fromVSlice(data: any, opts: Options): Chart
	local notesList = data.notes
	local speed = data.scrollSpeed
	local diff = opts.difficulty or "normal"
	-- the full chart file keeps notes and speed per difficulty
	if type(notesList) == "table" and notesList[1] == nil and next(notesList) ~= nil then
		local picked = notesList[diff]
		if picked == nil then
			-- the difficulty isn't in this file: take normal, then any
			picked = notesList.normal
			if picked == nil then
				local _, any = next(notesList)
				picked = any
			end
		end
		notesList = picked
	end
	if type(speed) == "table" then
		speed = speed[diff] or speed.default or speed.normal
		if speed == nil then
			local _, any = next(data.scrollSpeed)
			speed = any
		end
	end
	local notes: { Note } = {}
	for _, n in notesList or {} do
		local k = n.k
		table.insert(notes, {
			time = num(n.t, 0),
			data = math.floor(num(n.d, 0)),
			length = math.max(0, num(n.l, 0)),
			kind = if type(k) == "string" and k ~= "" then k else nil,
			params = if type(n.p) == "table" then n.p else nil,
		})
	end
	local events: { Event } = {}
	for _, e in data.events or {} do
		table.insert(events, { time = num(e.t, 0), kind = str(e.e), value = e.v })
	end
	return { scrollSpeed = num(speed, 1), notes = notes, events = events, format = "vslice" }
end

------------------------------------------------------------------------
-- Psych Engine
------------------------------------------------------------------------

-- Psych's "Hey!" / "Play Animation" targets
local function psychTarget(v: string, default: string): string
	local s = string.lower(v)
	if s == "boy" or s == "boy" then
		return "boy"
	elseif s == "girl" or s == "girl" then
		return "girl"
	elseif s == "dad" or s == "opponent" then
		return "dad"
	end
	return default
end

local function psychEvent(time: number, name: string, v1: string, v2: string, out: { Event })
	if name == "Hey!" then
		-- value 1: who ("boy"/"0", "girl"/"1", anything else both), value 2: how long (seconds)
		local who = string.lower(v1)
		local boy = who ~= "girl" and who ~= "girl" and who ~= "1"
		local girl = who ~= "boy" and who ~= "boy" and who ~= "0"
		if boy then
			table.insert(
				out,
				{ time = time, kind = "PlayAnimation", value = { target = "boy", anim = "hey", force = true } }
			)
		end
		if girl then
			table.insert(
				out,
				{ time = time, kind = "PlayAnimation", value = { target = "girl", anim = "cheer", force = true } }
			)
		end
	elseif name == "Play Animation" then
		-- value 1: the animation, value 2: who ("boy"/"1", "girl"/"2", anything else the opponent)
		local who = string.lower(v2)
		local target = "dad"
		if who == "boy" or who == "boy" or who == "1" then
			target = "boy"
		elseif who == "girl" or who == "girl" or who == "2" then
			target = "girl"
		else
			target = psychTarget(v2, "dad")
		end
		table.insert(out, { time = time, kind = "PlayAnimation", value = { target = target, anim = v1, force = true } })
	elseif name == "Change Scroll Speed" then
		-- value 1: multiplier of the chart's speed, value 2: seconds to get there
		local secs = num(v2, 0)
		table.insert(out, {
			time = time,
			kind = "ScrollSpeed",
			value = {
				scroll = num(v1, 1),
				absolute = false,
				durationSeconds = secs,
				ease = if secs <= 0 then "INSTANT" else "linear",
				strumline = "both",
			},
		})
	elseif name == "Add Camera Zoom" then
		table.insert(out, {
			time = time,
			kind = "AddCameraZoom",
			value = { game = num(v1, 0.015), hud = num(v2, 0.03) },
		})
	elseif name == "Camera Follow Pos" then
		local x, y = tonumber(v1), tonumber(v2)
		if x ~= nil or y ~= nil then
			table.insert(out, { time = time, kind = "FocusCamera", value = { char = -1, x = x or 0, y = y or 0 } })
		end
	else
		table.insert(out, { time = time, kind = name, value = { v1, v2 } })
	end
end

-- a value kept per difficulty in old charts ({ normal = ..., hard = ... }), or the value itself
local function perDifficulty(v: any, diff: string): any
	if type(v) ~= "table" or v[1] ~= nil or next(v) == nil then
		return v
	end
	local picked = v[diff]
	if picked == nil then
		picked = v.normal
	end
	if picked == nil then
		local _, any = next(v)
		picked = any
	end
	return picked
end

local function fromPsych(data: any, format: string, opts: Options): Chart
	local song = if type(data.song) == "table" then data.song else data
	local isV1 = format == "psych_v1"
	local diff = opts.difficulty or "normal"
	local sections = song.notes or {}
	if sections[1] == nil and next(sections) ~= nil then
		local picked = perDifficulty(sections, diff)
		sections = if type(picked) == "table" then picked else {}
	end
	local bpm = num(song.bpm, 100)
	local notes: { Note } = {}
	local events: { Event } = {}
	local timeChanges: { TimeChange } = { { t = 0, bpm = bpm, n = 4, d = 4 } }

	local t = 0
	local lastFocus: number? = nil
	for _, section in sections do
		if section.changeBPM and num(section.bpm, 0) > 0 and num(section.bpm, 0) ~= bpm then
			bpm = num(section.bpm, bpm)
			if t == 0 then
				timeChanges[1].bpm = bpm
			else
				table.insert(timeChanges, { t = t, bpm = bpm, n = 4, d = 4 })
			end
		end
		-- the camera looks at whoever the section belongs to
		local focus = if section.girlSection then 2 elseif section.mustHitSection then 0 else 1
		if focus ~= lastFocus then
			table.insert(events, { time = t, kind = "FocusCamera", value = { char = focus } })
			lastFocus = focus
		end

		for _, n in section.sectionNotes or {} do
			if type(n) ~= "table" then
				continue
			end
			local time = num(n[1], 0)
			local d = num(n[2], 0)
			if d < 0 then
				-- an event kept in the notes (Psych 0.5 and older): [time, -1, name, v1, v2]
				psychEvent(time, str(n[3]), str(n[4]), str(n[5]), events)
				continue
			end
			d = math.floor(d) % 8
			local isPlayer
			if isV1 then
				isPlayer = d < 4
			else
				isPlayer = if section.mustHitSection then d < 4 else d >= 4
			end
			local kindRaw = n[4]
			local kind: string? = nil
			if type(kindRaw) == "string" and kindRaw ~= "" then
				kind = PSYCH_KINDS[kindRaw] or kindRaw
			elseif kindRaw == true then
				kind = "alt" -- very old charts marked alt notes with true
			end
			if kind == nil and not isPlayer then
				if section.altAnim then
					kind = "alt"
				elseif section.girlSection then
					kind = "girl"
				end
			end
			table.insert(notes, {
				time = time,
				data = (d % 4) + (if isPlayer then 0 else 4),
				length = math.max(0, num(n[3], 0)),
				kind = kind,
			})
		end

		local beats = num(section.sectionBeats, 0)
		if beats <= 0 then
			beats = num(section.lengthInSteps, 16) / 4
		end
		t += beats * 60000 / bpm
	end

	-- the events list: [time, [[name, v1, v2], ...]]
	for _, group in song.events or {} do
		if type(group) ~= "table" then
			continue
		end
		local time = num(group[1], 0)
		local list = group[2]
		if type(list) == "table" then
			for _, e in list do
				if type(e) == "table" then
					psychEvent(time, str(e[1]), str(e[2]), str(e[3]), events)
				end
			end
		end
	end

	local girl = song.girlVersion or song.player3
	local meta = {
		songName = if type(song.song) == "string" then song.song else nil,
		timeChanges = timeChanges,
		playData = {
			characters = {
				player = str(song.player1 or "boy"),
				opponent = str(song.player2 or "dad"),
				girl = if girl == nil then "girl" else str(girl),
			},
			stage = stageName(song.stage or song.stageDefault) or "mainStage",
		},
		needsVoices = song.needsVoices,
		format = format,
	}
	return {
		scrollSpeed = num(perDifficulty(song.speed, diff), 1),
		notes = notes,
		events = events,
		format = format,
		timeChanges = timeChanges,
		meta = meta,
	}
end

------------------------------------------------------------------------
-- Codename Engine
------------------------------------------------------------------------

-- strumLine type: 0 the opponent, 1 the player, 2 an extra one (usually Girl)
local function codenameChar(lineType: number): number
	if lineType == 1 then
		return 0
	elseif lineType == 0 then
		return 1
	end
	return 2
end

local CODENAME_TARGET = { [0] = "dad", [1] = "boy", [2] = "girl" }

local function fromCodename(data: any, opts: Options): Chart
	local lines = data.strumLines or {}
	local noteTypes = data.noteTypes or {}
	local metaBlock = if type(data.meta) == "table" then data.meta else {}
	local bpm = num(data.bpm or metaBlock.bpm or opts.bpm, 100)
	local notes: { Note } = {}
	local events: { Event } = {}
	local timeChanges: { TimeChange } = { { t = 0, bpm = bpm, n = 4, d = 4 } }
	local chars = { player = "boy", opponent = "dad", girl = "" }
	local foundPlayer, foundOpponent, foundGirl = false, false, false

	for _, line in lines do
		local lineType = math.floor(num(line.type, 0))
		local first = if type(line.characters) == "table" then line.characters[1] else nil
		if lineType == 1 and not foundPlayer then
			foundPlayer = true
			chars.player = str(first or "boy")
		elseif lineType == 0 and not foundOpponent then
			foundOpponent = true
			chars.opponent = str(first or "dad")
		elseif lineType == 2 and not foundGirl then
			foundGirl = true
			chars.girl = str(first or "girl")
		end
		-- only the player's and the opponent's lines are played; an extra line's notes are left out
		if lineType ~= 0 and lineType ~= 1 then
			continue
		end
		for _, n in line.notes or {} do
			local typeIndex = math.floor(num(n.type, 0))
			local kind: string? = nil
			if typeIndex > 0 then
				local name = noteTypes[typeIndex]
				if type(name) == "string" and name ~= "" then
					kind = PSYCH_KINDS[name] or name
				end
			end
			table.insert(notes, {
				time = num(n.time, 0),
				data = (math.floor(num(n.id, 0)) % 4) + (if lineType == 1 then 0 else 4),
				length = math.max(0, num(n.sLen, 0)),
				kind = kind,
			})
		end
	end

	local function lineChar(index: any): number
		local line = lines[math.floor(num(index, 0)) + 1]
		return codenameChar(if line then math.floor(num(line.type, 0)) else 0)
	end

	local evs = table.clone(data.events or {})
	table.sort(evs, function(a, b)
		return num(a.time, 0) < num(b.time, 0)
	end)
	for _, e in evs do
		local time = num(e.time, 0)
		local name = str(e.name)
		local p = if type(e.params) == "table" then e.params else {}
		if name == "Camera Movement" then
			table.insert(events, { time = time, kind = "FocusCamera", value = { char = lineChar(p[1]) } })
		elseif name == "BPM Change" then
			local newBpm = num(p[1], bpm)
			if time <= 0 then
				timeChanges[1].bpm = newBpm
			else
				table.insert(timeChanges, { t = time, bpm = newBpm, n = 4, d = 4 })
			end
		elseif name == "Add Camera Zoom" then
			local amount = num(p[1], 0.015)
			local isHud = p[2] == "camHUD"
			table.insert(events, {
				time = time,
				kind = "AddCameraZoom",
				value = { game = if isHud then 0 else amount, hud = if isHud then amount else 0 },
			})
		elseif name == "Camera Modulo Change" then
			table.insert(events, {
				time = time,
				kind = "SetCameraBop",
				value = { rate = num(p[1], 4), intensity = num(p[2], 1) },
			})
		elseif name == "Camera Zoom" then
			-- [tween, zoom, camera, steps, ease, easeDir, mode]
			if p[3] == nil or p[3] == "camGame" then
				local tween = p[1] ~= false
				table.insert(events, {
					time = time,
					kind = "ZoomCamera",
					value = {
						zoom = num(p[2], 1),
						duration = num(p[4], 4),
						ease = if tween then str(p[5] or "linear") else "INSTANT",
						easeDir = str(p[6] or "InOut"),
						mode = if p[7] == "stage" then "stage" else "direct",
					},
				})
			end
		elseif name == "Play Animation" then
			-- [strumLine, animation, force]
			local line = lines[math.floor(num(p[1], 0)) + 1]
			local lineType = if line then math.floor(num(line.type, 0)) else 0
			table.insert(events, {
				time = time,
				kind = "PlayAnimation",
				value = { target = CODENAME_TARGET[lineType] or "dad", anim = str(p[2]), force = p[3] ~= false },
			})
		elseif name == "Scroll Speed Change" then
			-- [tween, speed, steps, ease, easeDir]
			local tween = p[1] == true
			table.insert(events, {
				time = time,
				kind = "ScrollSpeed",
				value = {
					scroll = num(p[2], 1),
					absolute = true,
					duration = num(p[3], 4),
					ease = if tween then str(p[4] or "linear") else "INSTANT",
					easeDir = str(p[5] or "InOut"),
					strumline = "both",
				},
			})
		else
			table.insert(events, { time = time, kind = name, value = p })
		end
	end

	local meta = {
		songName = metaBlock.displayName or metaBlock.name,
		timeChanges = timeChanges,
		playData = {
			characters = chars,
			stage = stageName(data.stage) or "mainStage",
		},
		format = "codename",
	}
	return {
		scrollSpeed = num(data.scrollSpeed, 1),
		notes = notes,
		events = events,
		format = "codename",
		timeChanges = timeChanges,
		meta = meta,
	}
end

------------------------------------------------------------------------

-- data: the decoded chart. Returns the converted chart, or nil and why.
function ChartConverter.convert(data: any, opts: Options?): (Chart?, string?)
	local options: Options = opts or {}
	local format = ChartConverter.detect(data)
	local chart: Chart
	if format == "vslice" then
		chart = fromVSlice(data, options)
	elseif format == "psych" or format == "psych_v1" then
		chart = fromPsych(data, format, options)
	elseif format == "codename" then
		chart = fromCodename(data, options)
	else
		return nil, "not a chart format this game knows (V-Slice, Psych Engine or Codename Engine)"
	end
	-- SongDifficulty sorts notes by time, and events too
	table.sort(chart.notes, function(a, b)
		if a.time == b.time then
			return a.data < b.data
		end
		return a.time < b.time
	end)
	-- (Haxe's sort keeps events at the same time in the chart's order, and some charts count on it,
	-- like a ChangeStage just before the ChangeCharacters that move the new characters; Lua's
	-- sort doesn't keep it by itself)
	local order = {}
	for i, e in chart.events do
		order[e] = i
	end
	table.sort(chart.events, function(a, b)
		if a.time == b.time then
			return order[a] < order[b]
		end
		return a.time < b.time
	end)
	return chart, nil
end

return ChartConverter
