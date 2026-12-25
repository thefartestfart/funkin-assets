--!strict
-- Config: things you might want to change without touching the menu code.

local Config = {}

-- Shown in the bottom-left corner (Funkin shows "v0.8.7" there).
-- Put your remaster's version text here.
Config.VERSION_TEXT = "v0.8.7"

-- Roblox can't load custom fonts, so the VCR OSD Mono corner text uses this font instead.
Config.WATERMARK_FONT = Enum.Font.Code

-- Funkin's "Flashing Lights" option. When off, the pink background doesn't flash on select.
Config.FLASHING_LIGHTS = true

-- Hide Roblox's chat, leaderboard and backpack while in the game's menus.
Config.HIDE_ROBLOX_UI = true

-- The main menu buttons, top to bottom. Each one needs a spritesheet at
-- images/mainmenu/<name>.png + .xml whose animations are "<name> idle" and "<name> selected".
-- `label` is only used as stand-in text before the spritesheets are uploaded.
--
-- In the original desktop game the list is: storymode, freeplay, merch, options, credits.
-- Roblox games can't open web links, so "merch" does nothing when picked (it just
-- flashes and comes back, like the original after it opens the shop page).
-- Remove it from this list if your remaster doesn't have it.
Config.MENU_ITEMS = {
	{ name = "storymode", label = "STORY MODE" },
	{ name = "freeplay", label = "FREEPLAY" },
	{ name = "multiplayer", label = "MULTIPLAYER" }, -- the 1v1 mode (States/Versus)
	{ name = "options", label = "OPTIONS" },
	{ name = "credits", label = "CREDITS" },
}

-- Where each button goes, by the name of a module in the States folder.
-- A screen left as nil opens a simple "not built yet" screen. When one exists,
-- e.g. States/StoryMenu.luau, write its name here:
--   storymode = "StoryMenu",
-- "title" is where BACK goes from the main menu (the title screen).
Config.SCREENS = {
	storymode = "StoryMenu",
	freeplay = "Freeplay", -- in the original, Freeplay opens on top of the menu with no wipe
	multiplayer = "Versus",
	options = "Options",
	credits = "Credits",
	title = "Title",
	-- Where story mode and Freeplay go when a song is picked (the song itself).
	gameplay = "Play",
} :: { [string]: string? }

-- Character select (Tab in Freeplay). In the original, Pico unlocks once Weekend 1 is beaten
-- (scripts/players/pico.hxc), and Tab does nothing until then. Scores here only last while the
-- game is open, so with this on every character is unlocked from the start; set it to false
-- for the original rule.
Config.UNLOCK_ALL_CHARACTERS = true

-- Warnings in the output for animations a character's or prop's data lists but its pictures don't
-- have. Most come from the mods' own data (leftover entries that never had art), so they stay off;
-- turn this on to see them while porting.
Config.DEBUG_ANIMATION_WARNINGS = false

return Config
