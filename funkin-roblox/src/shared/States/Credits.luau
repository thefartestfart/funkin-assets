--!strict
-- Credits: a port of Funkin's CreditsState (funkin.ui.credits), opened from the main menu.
-- Source read: FunkinCrew/Funkin, game version 0.8.7, with its credits list
-- (Funkin.assets exclude/data/credits.json), converted to Data/Credits.
--
-- What it does, same as the original:
--  * Black screen; the credits start just below the bottom edge and scroll up at
--    100 px a second. Holding Enter or Space scrolls 4x faster, holding Shift (or the
--    pause key) stops it.
--  * Each section has a bold 32 px header, then its names at 24 px, in white with a
--    black outline, on the left half of the screen, with a gap after each section.
--  * Lines are made just before they scroll into view and removed once they leave the top.
--  * The "freeplayRandom" music fades in over 6 s, up to 80%.
--  * Back, or reaching the end, returns to the main menu.
--
-- The original uses the computer's own monospaced font (Consolas on Windows, Courier New
-- elsewhere); this uses Liberation Mono, which has the same letter widths as Courier New.

local Funkin = script.Parent.Parent
local Engine = Funkin.Engine
local Assets = require(Engine.Assets)
local Audio = require(Engine.Audio)
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Controls = require(Engine.Controls)

local UserInputService = game:GetService("UserInputService")

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local SCREEN_PAD = 24
local FULL_WIDTH = GAME_W - SCREEN_PAD * 2
local FONT_SIZE = 24
local HEADER_FONT_SIZE = 32
local BASE_SPEED = 100
local FAST_SPEED = BASE_SPEED * 4
local FONT = "credits"
local FONT_BOLD = "credits_b"

local Credits = {}
Credits.__index = Credits

function Credits.new(manager, _args: any?)
	local self = setmetatable({}, Credits)
	self.manager = manager
	self.lines = {} :: { { label: any, y: number, height: number } }
	self.creditsLineY = 0
	self.groupY = GAME_H
	self.entries = {} :: { any }
	local data = Assets.getData("Credits") or { entries = {} }
	for _, entry in data.entries or {} do
		table.insert(self.entries, {
			data = entry,
			lineIndex = 1,
			hasBuiltHeader = entry.header == nil,
			hasBuiltBody = entry.body == nil or #entry.body == 0,
		})
	end
	return self
end

function Credits:create(layer: Frame)
	local root = Instance.new("Frame")
	root.Name = "Credits"
	root.BackgroundColor3 = Color3.new(0, 0, 0)
	root.BackgroundTransparency = 0
	root.BorderSizePixel = 0
	root.Size = UDim2.fromScale(1, 1)
	root.ClipsDescendants = true
	root.Parent = layer
	self.root = root

	Audio.playMusic(
		"freeplayRandom",
		{ startingVolume = 0, overrideExisting = true, restartTrack = true, looped = true }
	)
	Audio.fadeIn(6, 0, 0.8)
end

-- how many lines a piece of text takes when wrapped to the column
local function numLines(font: string, text: string, size: number, width: number): number
	local one = BitmapText.measure(font, "A", size).Y
	if one <= 0 then
		return 1
	end
	local h = BitmapText.measure(font, text, size, 0, width).Y
	return math.max(1, math.floor(h / one + 0.5))
end

function Credits:buildLine(text: string, header: boolean): number
	local size = if header then HEADER_FONT_SIZE else FONT_SIZE
	local font = if header then FONT_BOLD else FONT
	local width = FULL_WIDTH / 2
	local label = BitmapText.label(font)
	label.TextSize = size
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Outline = 1
	label.OutlineColor = Color3.new(0, 0, 0)
	label.WrapWidth = width
	label.Text = text
	label.ZIndex = 10
	label.Parent = self.root
	local n = numLines(font, text, size, width)
	table.insert(self.lines, { label = label, y = self.creditsLineY, height = n * size * 1.2, width = width })
	return n
end

function Credits:buildNextLine()
	local entry = self.entries[1]
	if not entry then
		return
	end
	if self.groupY + self.creditsLineY >= GAME_H then
		return
	end
	if not entry.hasBuiltHeader then
		local n = self:buildLine(entry.data.header, true)
		self.creditsLineY += HEADER_FONT_SIZE + n * HEADER_FONT_SIZE
		entry.hasBuiltHeader = true
		return
	end
	if not entry.hasBuiltBody then
		local lineData = entry.data.body[entry.lineIndex]
		local n = self:buildLine(lineData.line or "", false)
		self.creditsLineY += FONT_SIZE * n
		entry.lineIndex += 1
		if entry.lineIndex > #entry.data.body then
			entry.hasBuiltBody = true
		end
		return
	end
	table.remove(self.entries, 1)
	self.creditsLineY += FONT_SIZE * 2.5
end

function Credits:update(dt: number)
	-- killOffScreenLines
	for i = #self.lines, 1, -1 do
		local l = self.lines[i]
		if self.groupY + l.y + l.height <= 0 then
			l.label:Destroy()
			table.remove(self.lines, i)
		end
	end
	self:buildNextLine()

	local fast = UserInputService:IsKeyDown(Enum.KeyCode.Return)
		or UserInputService:IsKeyDown(Enum.KeyCode.Space)
		or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA)
	local paused = Controls.pressed("PAUSE")
		or UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
		or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
	if fast then
		self.groupY -= FAST_SPEED * dt
	elseif not paused then
		self.groupY -= BASE_SPEED * dt
	end

	for _, l in self.lines do
		l.label.Position = UDim2.fromScale(SCREEN_PAD / GAME_W, (self.groupY + l.y) / GAME_H)
		l.label.Size = UDim2.fromScale(l.width / GAME_W, l.height / GAME_H)
	end

	if not self.exiting and (Controls.justPressed("BACK") or (#self.lines == 0 and #self.entries == 0)) then
		self:exit()
	end
end

function Credits:exit()
	self.exiting = true
	local MainMenu = require(script.Parent.MainMenu) :: any
	self.manager:switch(MainMenu)
end

function Credits:destroy()
	for _, l in self.lines do
		l.label:Destroy()
	end
	table.clear(self.lines)
	if self.root then
		self.root:Destroy()
	end
end

return Credits
