--!strict
-- Level scripts, hand-ported from your assets/scripts/levels/*.hxc.
-- In Funkin a level script can change what the story menu shows for that level.
-- Each entry here can override:
--   getSongDisplayNames(difficultyId) -> { string }   the track list text
--   isUnlocked() -> boolean                           locked levels can't be picked
-- Add a new entry when you add a level script to your mod.

local Save = require(script.Parent.Parent.Engine.Save)

local Levels = {}

-- scripts/levels/sserafim.hxc
Levels.sserafim = {
	getSongDisplayNames = function(_difficultyId: string): { string }
		return { "SPAGHETTI", "(feat. j-hope of BTS)", "(Clean ver.)" }
	end,
}

-- scripts/levels/weekend1.hxc
Levels.weekend1 = {
	isUnlocked = function(): boolean
		return true
	end,
	getSongDisplayNames = function(_difficultyId: string): { string }
		if Save.hasBeatenLevel("weekend1") then
			-- Blazin' is a secret song ;)
			return { "Darnell", "Lit Up", "2hot", "Blazin'" }
		end
		return { "Darnell", "Lit Up", "2hot" }
	end,
}

return Levels :: { [string]: any }
