--!strict
-- Preferences: the player's options, like funkin.Preferences (only the ones that mean
-- something in Roblox). The options menu changes them; the game reads them.
--
-- Engine/Persist.luau keeps them between visits (Preferences.export / Preferences.import).

local Config = require(script.Parent.Parent.Config)
local UserInputService = game:GetService("UserInputService")

-- on a phone or tablet the arrow buttons are the default (the official mobile game's), on a
-- computer the tiles; a choice made in the options wins over either
local function defaultControls(): string
	local ok, touch = pcall(function()
		return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	end)
	return if ok and touch then "arrows" else "tiles"
end

local DEFAULTS = {
	downscroll = false,
	strumlineBackgroundOpacity = 0,
	flashingLights = Config.FLASHING_LIGHTS,
	zoomCamera = true,
	subtitles = true,
	autoPause = true,
	globalOffset = 0,
	hqCutscenes = false,
	debugDisplay = true,
	middlescroll = false,
	middlescrollOpponentNotes = true,
	mobileControls = defaultControls(),
	mobileControlsChosen = false,
	scrollSpeed = 0,
	ghostTapping = true,
	popupScale = 100,
	popupMoved = false,
	popupX = 0,
	popupY = 0,
	keybindHint = true,
	missSounds = true,
}

local Preferences = {
	-- swearing and the like (FEATURE_NAUGHTYNESS): always on, the menu no longer has it (the game's
	-- own pictures and sounds are the censored ones), and an old save can't turn it off
	naughtyness = true,
	-- notes move down toward a strumline at the bottom
	downscroll = false,
	-- 0 to 100: a see-through background behind the strumline
	strumlineBackgroundOpacity = 0,
	-- when off, flashing effects are dampened
	flashingLights = Config.FLASHING_LIGHTS,
	-- the camera bounces during songs
	zoomCamera = true,
	-- subtitles during some songs and cutscenes
	subtitles = true,
	-- pause the song when the Roblox window loses focus
	autoPause = true,
	-- milliseconds, from the lag adjustment page (-1500 to 1500)
	globalOffset = 0,
	-- cutscenes play every frame at full size (the light pictures play otherwise)
	hqCutscenes = false,
	-- the FPS counter in the top-left corner (Debug Display)
	debugDisplay = true,
	-- your arrows in the middle of the screen
	middlescroll = false,
	-- with middlescroll: the opponent's arrows stay on screen, small and faded at the sides
	middlescrollOpponentNotes = true,
	-- on a touch screen: "tiles" (four tall lanes across the screen) or "arrows" (the official mobile
	-- game's default: big arrows at the bottom that you tap, the opponent's small at the top)
	mobileControls = defaultControls(),
	-- the player picked the touch controls in the options (else the default for the device holds)
	mobileControlsChosen = false,
	-- the notes' speed: 0 is each song's own speed, else 0.5 to 4
	scrollSpeed = 0,
	-- a key pressed with no note to hit is no miss (no health or score lost)
	ghostTapping = true,
	-- the rating pop-ups (SICK!!, GOOD, BAD, MEH and the combo under them): their size in percent
	-- (50 to 200) and, once the player has dragged them (popupMoved), where the rating's middle goes on
	-- the 1280 x 720 screen in every song, over each song's own spot
	popupScale = 100,
	popupMoved = false,
	popupX = 0,
	popupY = 0,
	-- the keys of your four lanes shown by your arrows for 3 seconds when a song starts (KeybindHint)
	keybindHint = true,
	-- the sound a missed note makes (missnote1-3); off: misses are quiet
	missSounds = true,
}

-- back to the defaults (CLEAR SAVE DATA)
function Preferences.reset()
	for k, v in DEFAULTS do
		(Preferences :: any)[k] = v
	end
end

-- the options as plain values, for the server to keep
function Preferences.export(): any
	local out = {}
	for k in DEFAULTS do
		out[k] = (Preferences :: any)[k]
	end
	return out
end

-- what the server kept: each option taken back when it is the right kind of value
function Preferences.import(data: any)
	if type(data) ~= "table" then
		return
	end
	for k, default in DEFAULTS do
		local v = data[k]
		if v ~= nil and type(v) == type(default) then
			if k == "scrollSpeed" then
				v = if v >= 0.5 then math.clamp(v, 0.5, 4) else 0
			elseif k == "popupScale" then
				v = math.clamp(v, 50, 200)
			elseif k == "popupX" then
				v = math.clamp(v, 0, 1280)
			elseif k == "popupY" then
				v = math.clamp(v, 0, 720)
			elseif type(v) == "number" then
				v = math.clamp(v, -1500, 1500)
			elseif k == "mobileControls" and v ~= "arrows" then
				v = "tiles"
			end
			-- (a save from before the choice was kept, or with no choice made, keeps the device's
			-- default touch controls)
			if k == "mobileControls" and data.mobileControlsChosen ~= true then
				v = DEFAULTS.mobileControls
			end
			(Preferences :: any)[k] = v
		end
	end
end

return Preferences
