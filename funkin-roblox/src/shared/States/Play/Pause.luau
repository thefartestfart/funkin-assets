--!strict
-- Pause: Funkin's PauseSubState (the standard and difficulty menus).
--
--   local pause = Pause.new(parent, clock, info)
--   info = { songName, artist, charter, difficulty, difficulties = {...}, deaths, practice, botplay }
--   each frame: local choice, value = pause:update(dt)
--   choice is nil, "resume", "restart", "reload", "difficulty" (value = the difficulty), "practice",
--   "botplay" (turns it on or off) or "exit".

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local AtlasText = require(Engine.AtlasText)
local Audio = require(Engine.Audio)
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local MobileControls = require(Engine.MobileControls)
local Controls = require(Engine.Controls)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

local MUSIC_FADE_IN_TIME = 5
local MUSIC_FINAL_VOLUME = 0.75
local CHARTER_FADE_DELAY = 15
local CHARTER_FADE_DURATION = 0.75

local Pause = {}
Pause.__index = Pause

local function titleCase(s: string): string
	s = string.gsub(s, "-", " ")
	return (string.gsub(s, "(%a)([%w]*)", function(a, b)
		return string.upper(a) .. b
	end))
end

local function metaText(parent: Instance, text: string, y: number)
	-- FlxText, VCR OSD Mono 32, right aligned
	local t = BitmapText.label("vcr")
	t.TextSize = 32
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextXAlignment = Enum.TextXAlignment.Right
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.Text = text
	t.ZIndex = 5002
	t.Parent = parent
	return { gui = t, y = y, alpha = 0 }
end

function Pause.new(parent: Instance, clock: any, info: any)
	local self = setmetatable({}, Pause) :: any
	self.clock = clock
	self.info = info
	self.allowInput = true

	local root = Instance.new("Frame")
	root.Name = "Pause"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = 3000000 -- above any cutscene or video (those sit at 1500000)
	root.Parent = parent
	self.root = root

	local bg = Instance.new("Frame")
	bg.Name = "Background"
	bg.BackgroundColor3 = Color3.new(0, 0, 0)
	bg.BorderSizePixel = 0
	bg.Size = UDim2.fromScale(1, 1)
	bg.ZIndex = 5000
	bg.Parent = root
	self.bg = { gui = bg, alpha = 0 }
	clock:tweenProps(self.bg, { alpha = 0.6 }, 0.8, Clock.Ease.quartOut)

	-- the song's details in the top right
	self.metadata = {}
	local lines = {
		info.songName or "",
		"Artist: " .. (info.artist or "Unknown"),
		"Difficulty: " .. titleCase(info.difficulty or ""),
		tostring(info.deaths or 0) .. (if (info.deaths or 0) == 1 then " Death" else " Deaths"),
	}
	if info.practice then
		table.insert(lines, "PRACTICE MODE")
	end
	if info.botplay then
		table.insert(lines, "BOTPLAY")
	end
	local y = 15
	for _, line in lines do
		table.insert(self.metadata, metaText(root, line, y))
		y += 32
	end
	self.artistLine = self.metadata[2]
	local delay = 0.1
	for _, m in self.metadata do
		clock:tweenProps(m, { alpha = 1, y = m.y + 5 }, 1.8, Clock.Ease.quartOut, nil, delay)
		delay += 0.1
	end
	-- the artist line swaps with the charter every 15 seconds
	self.showingCharter = false
	self.charterTimer = clock:timer(CHARTER_FADE_DELAY, 0, function()
		local line = self.artistLine
		clock:tweenProps(line, { alpha = 0 }, CHARTER_FADE_DURATION, nil, function()
			self.showingCharter = not self.showingCharter
			line.gui.Text = if self.showingCharter
				then "Charter: " .. (info.charter or "Unknown")
				else "Artist: " .. (info.artist or "Unknown")
			clock:tweenProps(line, { alpha = 1 }, CHARTER_FADE_DURATION)
		end)
	end)

	-- the pause music, from a random point, fading in
	self.music = Audio.loadLoop("breakfast", 0)
	self.music:play(true)
	local len = self.music.sound.TimeLength
	if len > 0 then
		self.music:setTime(math.random() * len * 500)
	end
	self.music:fade(MUSIC_FADE_IN_TIME, 0, MUSIC_FINAL_VOLUME)

	self.entries = {}
	self.currentEntry = 1
	self:setMode("standard")
	return self
end

function Pause:setMode(mode: string)
	for _, e in self.entries do
		self.clock:cancelTweensOf(e.text)
		e.text:destroy()
	end
	self.entries = {}
	self.mode = mode
	local list = {}
	if mode == "standard" then
		table.insert(list, { label = "Resume", action = "resume" })
		table.insert(list, { label = "Restart Song", action = "restart" })
		-- loads the song again from scratch: for a song that came in with something missing (no
		-- music, blank pictures) on a bad connection, without leaving the game
		table.insert(list, { label = "Reload Song", action = "reload" })
		if #(self.info.difficulties or {}) > 1 then
			table.insert(list, { label = "Change Difficulty", action = "mode:difficulty" })
		end
		if not self.info.practice then
			table.insert(list, { label = "Enable Practice Mode", action = "practice" })
		end
		-- the game plays the song by itself, as a showcase: no score, rank or results while it's used
		table.insert(
			list,
			{ label = if self.info.botplay then "Disable Botplay" else "Enable Botplay", action = "botplay" }
		)
		-- the options menu over the song; back in this menu once it's closed
		table.insert(list, { label = "Options", action = "options" })
		table.insert(list, { label = "Exit to Menu", action = "exit" })
	else
		for _, d in self.info.difficulties or {} do
			table.insert(list, { label = titleCase(d), action = "difficulty", value = d })
		end
		table.insert(list, { label = "Back", action = "mode:standard" })
	end
	for i, item in list do
		local t = AtlasText.new(self.root, 0, 70 * (i - 1) + 30, item.label, "bold")
		t.scrollX, t.scrollY = 0, 0
		t.zIndex = 5001
		table.insert(self.entries, { text = t, action = item.action, value = item.value })
	end
	self.currentEntry = 1
	self:changeSelection(0, true)
end

-- PauseSubState.changeSelection
function Pause:changeSelection(change: number, silent: boolean?)
	local prev = self.currentEntry
	local n = #self.entries
	self.currentEntry = ((self.currentEntry - 1 + change) % n) + 1
	if self.currentEntry ~= prev and not silent then
		Audio.playOnce("scrollMenu", 0.4)
	end
	for i, e in self.entries do
		local t = e.text
		t.alpha = if i == self.currentEntry then 1 else 0.6
		local rel = (i - self.currentEntry) * 1.3
		self.clock:cancelTweensOf(t)
		self.clock:tweenProps(t, { x = rel * 20 + 90, y = rel * 120 + GAME_H * 0.48 }, 0.33, Clock.Ease.quartOut)
	end
end

-- returns an action when one is picked
function Pause:update(dt: number): (string?, any)
	for _, e in self.entries do
		e.text:update(dt)
	end
	if not self.allowInput then
		MobileControls.setTargets({})
		return nil, nil
	end
	-- touch: tap an item to pick it, again to choose it (the official mobile pause menu)
	local tapped: number? = nil
	local targets = {}
	for i, e in self.entries do
		local t = e.text
		table.insert(targets, {
			x = t.x - 20,
			y = t.y - 10,
			w = math.max(t.width or 0, 300) + 40,
			h = math.max(t.height or 0, 70) + 20,
			onTap = function()
				self.tapped = i
			end,
		})
	end
	MobileControls.setTargets(targets)
	tapped, self.tapped = self.tapped, nil
	local accept = Controls.justPressed("ACCEPT")
	if tapped then
		if tapped == self.currentEntry then
			accept = true
		else
			self:changeSelection(tapped - self.currentEntry)
		end
	end
	if Controls.justPressed("UI_UP") then
		self:changeSelection(-1)
	end
	if Controls.justPressed("UI_DOWN") then
		self:changeSelection(1)
	end
	if accept then
		local e = self.entries[self.currentEntry]
		if e.action == "mode:difficulty" then
			self:setMode("difficulty")
			return nil, nil
		elseif e.action == "mode:standard" then
			self:setMode("standard")
			return nil, nil
		end
		return e.action, e.value
	end
	if Controls.justPressed("BACK") then
		if self.mode ~= "standard" then
			self:setMode("standard")
			return nil, nil
		end
		return "resume", nil
	end
	return nil, nil
end

-- hidden while the options menu is open over it
function Pause:setVisible(on: boolean)
	self.root.Visible = on
end

function Pause:render()
	self.bg.gui.BackgroundTransparency = 1 - self.bg.alpha
	for _, m in self.metadata do
		local t = m.gui
		t.Position = UDim2.fromScale(20 / GAME_W, m.y / GAME_H)
		t.Size = UDim2.fromScale((GAME_W - 40) / GAME_W, 32 / GAME_H)
		t.TextTransparency = 1 - m.alpha
	end
	for _, e in self.entries do
		e.text:render(nil)
	end
end

function Pause:destroy()
	if self.charterTimer then
		self.charterTimer:cancel()
	end
	for _, m in self.metadata do
		self.clock:cancelTweensOf(m)
	end
	self.clock:cancelTweensOf(self.bg)
	for _, e in self.entries do
		self.clock:cancelTweensOf(e.text)
		e.text:destroy()
	end
	self.music:destroy()
	self.root:Destroy()
end

return Pause
