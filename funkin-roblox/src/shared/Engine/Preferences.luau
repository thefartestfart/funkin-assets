--!strict
-- Preferences: the player's options, like funkin.Preferences (only the ones that mean
-- something in Roblox). The options menu changes them; the game reads them.
--
-- Engine/Persist.luau keeps them between visits (Preferences.export / Preferences.import).

local Config = require(script.Parent.Parent.Config)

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
	mobileControls = "tiles",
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
	mobileControls = "tiles",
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
			if type(v) == "number" then
				v = math.clamp(v, -1500, 1500)
			elseif k == "mobileControls" and v ~= "arrows" then
				v = "tiles"
			end
			(Preferences :: any)[k] = v
		end
	end
end

return Preferences
