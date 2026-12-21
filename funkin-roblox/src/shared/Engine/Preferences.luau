--!strict
-- Preferences: the player's options, like funkin.Preferences (only the ones that mean
-- something in Roblox). The options menu changes them; the game reads them.
--
-- For now they only last while the game is open, like scores (see Save.luau).

local Config = require(script.Parent.Parent.Config)

local DEFAULTS = {
	naughtyness = true,
	downscroll = false,
	strumlineBackgroundOpacity = 0,
	flashingLights = Config.FLASHING_LIGHTS,
	zoomCamera = true,
	subtitles = true,
	autoPause = true,
	globalOffset = 0,
	hqCutscenes = false,
	debugDisplay = true,
}

local Preferences = {
	-- swearing and the like (FEATURE_NAUGHTYNESS)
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
}

-- back to the defaults (CLEAR SAVE DATA)
function Preferences.reset()
	for k, v in DEFAULTS do
		(Preferences :: any)[k] = v
	end
end

return Preferences
