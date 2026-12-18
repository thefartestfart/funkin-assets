--!strict
-- The note styles from data/notestyles (funkin.json and pixel.json), written out by hand.
-- A song picks one with its metadata's playData.noteStyle; anything else uses "funkin".
--
-- Picture names are the game's own names for them: shared pictures go by their path,
-- pictures from another library by "<library>/<path>" (week6/weeb/pixelUI/arrows-pixels).

local DIRS = { "Left", "Down", "Up", "Right" }

export type Style = {
	id: string,
	pixel: boolean,
	note: { atlas: string, scale: number, prefix: (dir: number) -> string },
	strum: {
		atlas: string,
		scale: number,
		offsets: { number },
		static: (dir: number) -> string,
		press: (dir: number) -> string,
		confirm: (dir: number) -> string,
	},
	hold: {
		grid: string,
		scale: number,
		frameW: number,
		frameH: number,
		endOffset: number,
		bottomClip: number,
		offsets: { number },
	},
	splash: {
		atlas: string,
		scale: number,
		alpha: number,
		offsets: { number },
		fps: number,
		fpsVariance: number,
		prefixes: { { string } },
	},
	cover: {
		atlas: (color: string) -> string,
		scale: number,
		offsets: { number },
		start: (color: string) -> string,
		hold: (color: string) -> string,
		finish: (color: string) -> string,
	},
	countdown: { path: string, scale: number, sounds: { string } },
	judgement: { path: string, scale: number },
	combo: { path: string, scale: number },
}

local NoteStyles: { [string]: Style } = {}

NoteStyles.funkin = {
	id = "funkin",
	pixel = false,
	note = {
		atlas = "notes",
		scale = 0.7,
		prefix = function(dir)
			return "note" .. DIRS[dir + 1]
		end,
	},
	strum = {
		atlas = "noteStrumline",
		scale = 0.7,
		offsets = { 0, 0 },
		static = function(dir)
			return "static" .. DIRS[dir + 1] .. "0"
		end,
		press = function(dir)
			return "press" .. DIRS[dir + 1] .. "0"
		end,
		confirm = function(dir)
			return "confirm" .. DIRS[dir + 1] .. "0"
		end,
	},
	hold = {
		grid = "NOTE_hold_assets",
		scale = 0.7,
		frameW = 52,
		frameH = 87,
		endOffset = 0.5,
		bottomClip = 0.9,
		offsets = { 0, 0 },
	},
	splash = {
		atlas = "noteSplashes",
		scale = 1,
		alpha = 0.8,
		offsets = { 25, -5 },
		fps = 24,
		fpsVariance = 2,
		prefixes = {
			{ "note impact 1 purple0", "note impact 2 purple0" },
			{ "note impact 1  blue0", "note impact 2 blue0" },
			{ "note impact 1 green0", "note impact 2 green0" },
			{ "note impact 1 red0", "note impact 2 red0" },
		},
	},
	cover = {
		atlas = function(color)
			return "holdCover" .. color
		end,
		scale = 1,
		offsets = { 0, 0 },
		start = function(color)
			return "holdCoverStart" .. color
		end,
		hold = function(color)
			return "holdCover" .. color .. "0"
		end,
		finish = function(color)
			return "holdCoverEnd" .. color
		end,
	},
	countdown = {
		path = "ui/countdown/funkin/",
		scale = 1,
		sounds = { "introTHREE", "introTWO", "introONE", "introGO" },
	},
	judgement = { path = "ui/popup/funkin/", scale = 0.65 },
	combo = { path = "ui/popup/funkin/num", scale = 0.45 },
}

local PIXEL_ARROWS = "week6/weeb/pixelUI/arrows-pixels"

NoteStyles.pixel = {
	id = "pixel",
	pixel = true,
	note = {
		atlas = PIXEL_ARROWS,
		scale = 6,
		prefix = function(dir)
			return "note" .. DIRS[dir + 1]
		end,
	},
	strum = {
		atlas = PIXEL_ARROWS,
		scale = 6,
		offsets = { 28, 32 },
		static = function(dir)
			return "static" .. DIRS[dir + 1] .. "0"
		end,
		press = function(dir)
			return "pressed" .. DIRS[dir + 1] .. "0"
		end,
		confirm = function(dir)
			return "confirm" .. DIRS[dir + 1] .. "0"
		end,
	},
	hold = {
		grid = "week6/weeb/pixelUI/arrowEndsNew",
		scale = 6,
		frameW = 9,
		frameH = 6,
		endOffset = 1,
		bottomClip = 1,
		offsets = { 2, 1 },
	},
	splash = {
		atlas = "week6/pixelNoteSplash",
		scale = 4,
		alpha = 1,
		offsets = { 27.5, 18.5 },
		fps = 33,
		fpsVariance = 2,
		prefixes = {
			{ "purple1", "purple2", "purple3" },
			{ "blue1", "blue2", "blue3" },
			{ "green1", "green2", "green3" },
			{ "orange1", "orange2", "orange3" },
		},
	},
	cover = {
		atlas = function(_color)
			return "week6/pixelNoteHoldCover"
		end,
		scale = 6,
		offsets = { 29, -4 },
		start = function(_color)
			return "loop0000"
		end,
		hold = function(_color)
			return "loop"
		end,
		finish = function(_color)
			return "explode"
		end,
	},
	countdown = {
		path = "ui/countdown/pixel/",
		scale = 6,
		sounds = { "pixel_introTHREE", "pixel_introTWO", "pixel_introONE", "pixel_introGO" },
	},
	judgement = { path = "ui/popup/pixel/", scale = 4.2 },
	combo = { path = "ui/popup/pixel/num", scale = 4.2 },
}

return {
	get = function(id: string?): Style
		return NoteStyles[id or "funkin"] or NoteStyles.funkin
	end,
}
