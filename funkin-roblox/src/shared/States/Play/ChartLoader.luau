--!strict
-- ChartLoader: reads a song's metadata and one difficulty's chart.
--
-- Charts live in Data/Charts/<song>/<variation>/<difficulty>, one ModuleScript each,
-- returning the chart as raw JSON text (tools/build_assets.py writes them):
--   { "scrollSpeed": 1.6, "notes": [ { "t": 600, "d": 7, "l": 525, "k": "" }, ... ], "events": [ ... ] }
-- t = time (ms), d = direction (0-3 the player, 4-7 the opponent), l = hold length (ms), k = kind.
-- A Psych Engine or Codename Engine chart can sit in the same place; ChartConverter reads it.

local HttpService = game:GetService("HttpService")

local Funkin = script.Parent.Parent.Parent
local Assets = require(Funkin.Engine.Assets)
local ChartConverter = require(script.Parent.ChartConverter)
local Names = require(Funkin.Engine.Names)

local ChartLoader = {}

export type Note = ChartConverter.Note
export type Event = ChartConverter.Event
export type Chart = ChartConverter.Chart

-- The song's metadata for one variation (default, harder, pico...), or nil
function ChartLoader.metadata(songId: string, variation: string?): any
	local all = Assets.getSong(songId)
	if not all then
		return nil
	end
	return all[variation or "default"] or all.default
end

-- V-Slice time changes -> the Conductor's { t, bpm, n, d }.
-- (V-Slice's own "bt" is a list of beat tuplets, not a beat time, so it's left out.)
function ChartLoader.timeChanges(meta: any): { any }
	local out = {}
	for _, c in (meta and meta.timeChanges) or {} do
		table.insert(out, { t = c.t or 0, bpm = c.bpm or 100, n = c.n or 4, d = c.d or 4 })
	end
	if #out == 0 then
		table.insert(out, { t = 0, bpm = 100, n = 4, d = 4 })
	end
	return out
end

-- Reads one difficulty's chart. The module's JSON can be in any format ChartConverter knows
-- (V-Slice, Psych Engine, Codename Engine). Psych and Codename charts also bring their own
-- tempo (chart.timeChanges) and characters and stage (chart.meta).
function ChartLoader.load(songId: string, variation: string?, difficulty: string): Chart?
	local raw = Assets.getData("Charts/" .. songId .. "/" .. (variation or "default") .. "/" .. difficulty)
	if type(raw) ~= "string" then
		return nil
	end
	return ChartLoader.fromText(raw, { difficulty = difficulty, songId = songId }, songId .. " (" .. difficulty .. ")")
end

-- Converts chart text. label only names the chart in a warning.
function ChartLoader.fromText(raw: string, opts: ChartConverter.Options?, label: string?): Chart?
	-- a chart from another engine still uses Funkin's own names ("gfVersion", "erect"); the
	-- tool already cleaned the ones it built, so only clean text that still has one
	local low = string.lower(raw)
	if
		string.find(low, "erect", 1, true)
		or string.find(low, "gf", 1, true)
		or string.find(low, "bf", 1, true)
		or string.find(low, "friend", 1, true)
		or string.find(low, "shit", 1, true)
	then
		raw = Names.cleanText(raw)
	end
	local ok, data = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if not ok or type(data) ~= "table" then
		warn("[Funkin] Couldn't read the chart for " .. tostring(label) .. ": " .. tostring(data))
		return nil
	end
	local chart, err = ChartConverter.convert(data, opts)
	if not chart then
		warn("[Funkin] Couldn't read the chart for " .. tostring(label) .. ": " .. tostring(err))
		return nil
	end
	return chart
end

-- Notes for one side: strumline 0 = the player (d 0-3), 1 = the opponent (d 4-7).
-- Each note's direction becomes d % 4.
function ChartLoader.notesFor(chart: Chart, strumlineIndex: number): { Note }
	local out = {}
	for _, n in chart.notes do
		if math.floor(n.data / 4) % 2 == strumlineIndex then
			table.insert(out, { time = n.time, data = n.data % 4, length = n.length, kind = n.kind, params = n.params })
		end
	end
	return out
end

return ChartLoader
