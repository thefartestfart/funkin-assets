--!strict
-- Freeplay challenges, on the player's side. Lives above every screen (Main updates it each frame).
--
--   * From Freeplay, the challenge button (C, a controller's Select, or the CHALLENGE tab on a
--     phone) lists the other players in this server; picking one sends them a challenge.
--   * The other player gets a popup over whatever screen they're on (not mid-song: that's a
--     "no" for now): ACCEPT or DECLINE.
--   * Accepted: both go to Freeplay with a 20 second clock. Picking a song there (any song, mix
--     and difficulty) locks it in. When both have picked, or the clock runs out, one of the two
--     songs wins on a coin flip; the reveal shows it, then the song plays as in Freeplay (its own
--     stage, characters and notes), one player on each side of the chart: whoever's song won
--     sings the player's part, the other the opponent's.
--
-- Everything is drawn in the game's own look: the bold FNF letters and the VCR font.

local Players = game:GetService("Players")

local Funkin = script.Parent.Parent
local Engine = Funkin.Engine
local AtlasText = require(Engine.AtlasText)
local Audio = require(Engine.Audio)
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Controls = require(Engine.Controls)
local Net = require(script.Parent.Net)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

local Challenge = {}

local manager: any = nil
local root: Frame? = nil
-- "idle", "picker" (choosing who), "asking" (waiting for their answer), "prompt" (someone asked
-- us), "picking" (both choosing a song), "reveal" (the coin flip's song)
local mode = "idle"
local data: any = {}
local items: { any } = {} -- AtlasText rows on screen
local buttons: { TextButton } = {}
local dim: Frame? = nil
local banner: any = nil -- the line at the top (the clock, messages)
local subtitle: any = nil -- the smaller line under a popup's title
local challengeTab: any = nil -- Freeplay's CHALLENGE tab
local tabButton: TextButton? = nil
local flashUntil = 0
-- which build this is, in a corner of the main menu (so a player can tell an old place file apart)
local BUILD = "BUILD SINCE-AM FIX10B"
local buildLabel: any = nil
local panel: Frame? = nil -- the box behind a popup
local bar: Frame? = nil -- the strip behind the line at the top
local choiceBoxes: { Frame } = {} -- the ACCEPT / DECLINE buttons' boxes

local function MobileTouch(): boolean
	local ok, touch = pcall(function()
		return game:GetService("UserInputService").TouchEnabled
	end)
	return ok and touch == true
end

local function serverNow(): number
	local ok, t = pcall(function()
		return workspace:GetServerTimeNow()
	end)
	return if ok and type(t) == "number" then t else os.clock()
end

local screenModules: { [string]: any } = {}
local function screenModule(name: string): any
	if screenModules[name] == nil then
		local ok, m = pcall(function()
			return require((Funkin.States :: any)[name]) :: any
		end)
		screenModules[name] = if ok then m else false
	end
	return screenModules[name]
end

-- "Freeplay", "Play" or "" for the screen that's up
local function currentScreen(): string
	local cur = manager and manager.current
	if not cur then
		return ""
	end
	-- (Freeplay opens on top of the main menu, as its sub-screen)
	for _, obj in { cur.subState, cur } do
		if type(obj) == "table" then
			local mt = getmetatable(obj)
			for _, name in { "Freeplay", "Play" } do
				local m = screenModule(name)
				if m and mt == m then
					return name
				end
			end
		end
	end
	return ""
end

local function vcrLabel(size: number, color: Color3, y: number, align: Enum.TextXAlignment?): any
	local t = BitmapText.label("vcr-bmp")
	t.Gutter = 0
	t.Outline = 2
	t.TextSize = size
	t.TextColor3 = color
	t.TextXAlignment = align or Enum.TextXAlignment.Center
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.ZIndex = 9000040
	t.Position = UDim2.fromScale(0.5, y / GAME_H)
	t.Size = UDim2.fromScale(0, 0)
	t.Visible = false
	t.Parent = root
	return t
end

-- rounded corners and a thick edge on a box
local function decorate(frame: Frame, radius: number, edge: Color3)
	pcall(function()
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, radius)
		corner.Parent = frame
		local stroke = Instance.new("UIStroke")
		stroke.Color = edge
		stroke.Thickness = 5
		stroke.Parent = frame
	end)
end

local function clearItems()
	for _, it in items do
		it:destroy()
	end
	table.clear(items)
	for _, b in buttons do
		b:Destroy()
	end
	table.clear(buttons)
	for _, b in choiceBoxes do
		b:Destroy()
	end
	table.clear(choiceBoxes)
end

-- a button's box behind a word: rounded, black edge; filled when it's the one picked
local function choiceBox(item: any, color: Color3): Frame
	local b = Instance.new("Frame")
	b.Name = "Choice"
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Position = UDim2.fromScale((item.x - 24) / GAME_W, (item.y - 14) / GAME_H)
	b.Size = UDim2.fromScale((item:getWidth() + 48) / GAME_W, (item:getHeight() + 28) / GAME_H)
	b.ZIndex = 9000028
	decorate(b, 18, Color3.new(0, 0, 0))
	b.Parent = root
	table.insert(choiceBoxes, b)
	return b
end

-- a bold FNF word on the popup, centred at y; tap/click runs onTap
local function addItem(text: string, y: number, onTap: (() -> ())?, x: number?): any
	local t = AtlasText.new(root :: Frame, 0, y, text, "bold")
	t.zIndex = 9000030
	if x then
		t.x = x - t:getWidth() / 2
	else
		t:screenCenterX()
	end
	table.insert(items, t)
	if onTap then
		local b = Instance.new("TextButton")
		b.Text = ""
		b.BackgroundTransparency = 1
		b.ZIndex = 9000045
		b.Position = UDim2.fromScale((t.x - 10) / GAME_W, (y - 6) / GAME_H)
		b.Size = UDim2.fromScale((t:getWidth() + 20) / GAME_W, (t:getHeight() + 12) / GAME_H)
		b.Parent = root
		local activated = (b :: any).Activated
		if activated then
			activated:Connect(onTap)
		end
		table.insert(buttons, b)
	end
	return t
end

local function setModal(on: boolean)
	Controls.modal = on
	if dim then
		dim.Visible = on
	end
	if panel then
		panel.Visible = on
	end
	if subtitle then
		subtitle.Visible = on and subtitle.Text ~= ""
	end
end

local function flash(text: string, seconds: number?)
	if banner then
		banner.Text = text
		banner.Visible = true
	end
	flashUntil = os.clock() + (seconds or 2.5)
end

local function closePopup()
	clearItems()
	if subtitle then
		subtitle.Text = ""
		subtitle.Position = UDim2.fromScale(0.5, 240 / GAME_H)
	end
	setModal(false)
end

------------------------------------------------------------------------
-- the picker: who to challenge
------------------------------------------------------------------------

local function sendChallenge(userId: number, name: string)
	closePopup()
	Audio.playOnce("confirmMenu", 0.7)
	mode = "asking"
	data = { target = userId, name = name }
	Net.send("fpChallenge", { userId = userId })
	flash("CHALLENGE SENT TO " .. string.upper(name) .. "...", 30)
end

local function openPicker()
	local me = Players.LocalPlayer
	local list = {}
	local okList, plist = pcall(function()
		return Players:GetPlayers()
	end)
	for _, p in (if okList then plist else {}) do
		if p ~= me then
			table.insert(list, { id = p.UserId, name = p.DisplayName })
		end
	end
	table.sort(list, function(a, b)
		return a.name < b.name
	end)
	mode = "picker"
	data = { list = list, sel = 1 }
	clearItems()
	setModal(true)
	addItem("CHALLENGE WHO", 92)
	subtitle.Position = UDim2.fromScale(0.5, 192 / GAME_H)
	if #list == 0 then
		subtitle.Text = "NOBODY ELSE IS IN THIS SERVER YET"
		addItem("BACK", 440, function()
			closePopup()
			mode = "idle"
		end)
	else
		subtitle.Text = "PICK A PLAYER TO BATTLE IN FREEPLAY"
		for i, e in list do
			if i > 6 then
				break
			end
			local name = string.sub(e.name, 1, 16)
			addItem(name, 245 + (i - 1) * 60, function()
				sendChallenge(e.id, e.name)
			end)
		end
	end
	subtitle.Visible = true
	Audio.playOnce("scrollMenu", 0.5)
end

------------------------------------------------------------------------
-- the popup: someone challenged us
------------------------------------------------------------------------

local function answer(accept: boolean)
	local from = data.from
	closePopup()
	if accept then
		Audio.playOnce("confirmMenu", 0.7)
		mode = "asking"
		flash("STARTING...", 10)
	else
		Audio.playOnce("cancelMenu", 0.6)
		mode = "idle"
	end
	Net.send("fpAnswer", { from = from, accept = accept })
end

local function openPrompt(from: number, name: string)
	mode = "prompt"
	data = { from = from, name = name, sel = 1 }
	clearItems()
	setModal(true)
	addItem("CHALLENGE", 130)
	subtitle.Text = string.upper(string.sub(name, 1, 20)) .. " WANTS TO BATTLE YOU\nIN FREEPLAY!"
	subtitle.Visible = true
	local yes = addItem("ACCEPT", 440, function()
		answer(true)
	end, GAME_W * 0.33)
	local no = addItem("DECLINE", 440, function()
		answer(false)
	end, GAME_W * 0.67)
	choiceBox(yes, Color3.fromRGB(49, 196, 92))
	choiceBox(no, Color3.fromRGB(214, 58, 78))
	Audio.playOnce("confirmMenu", 0.5)
end

------------------------------------------------------------------------
-- both choose a song in Freeplay
------------------------------------------------------------------------

local function goToFreeplay()
	if currentScreen() ~= "Freeplay" and manager then
		-- (Freeplay opens on top of the main menu)
		local ok, MainMenu = pcall(function()
			return require(Funkin.States.MainMenu) :: any
		end)
		if ok then
			manager:switch(MainMenu, { openFreeplay = true })
		end
	end
end

-- Freeplay asks: is a challenge's song pick on?
function Challenge.isPicking(): boolean
	return mode == "picking"
end

-- Freeplay asks: may the challenge tab show?
function Challenge.canChallenge(): boolean
	return mode == "idle" or mode == "asking"
end

-- Freeplay: the player picked a song for the challenge
function Challenge.choose(pick: { songId: string, variation: string, difficulty: string, name: string })
	if mode ~= "picking" or data.myPick then
		return
	end
	data.myPick = pick
	Net.send("fpPick", pick)
end

-- Freeplay: the player left Freeplay while picking (BACK)
function Challenge.leave()
	if mode == "picking" then
		Net.send("fpLeave")
		mode = "idle"
		data = {}
		flash("YOU LEFT THE CHALLENGE")
	end
end

function Challenge.openPicker()
	if mode == "idle" then
		openPicker()
	elseif mode == "asking" and data.target then
		-- (pressed again while waiting: take the challenge back)
		Net.send("fpCancel")
		mode = "idle"
		flash("CHALLENGE CANCELLED")
	end
end

local function onPickResult(d: any)
	mode = "reveal"
	data = { result = d }
	clearItems()
	setModal(true)
	local me = Players.LocalPlayer
	local mine = me ~= nil and tonumber(d.winner) == me.UserId
	flashUntil = 0
	addItem(if mine then "YOUR PICK" else "THEIR PICK", 130)
	local name = string.upper(string.sub(tostring(d.songName or d.songId), 1, 22))
	addItem(name, 250)
	subtitle.Position = UDim2.fromScale(0.5, 380 / GAME_H)
	subtitle.Text = string.upper(tostring(d.difficulty or ""))
		.. "  -  PICKED BY "
		.. string.upper(tostring(d.winnerName or "?"))
		.. (if mine then "\nYOU SING THE PLAYER'S PART" else "\nYOU SING THE OPPONENT'S PART")
	subtitle.Visible = true
	Audio.playOnce("confirmMenu", 0.8)
end

-- the match message: the song, as Freeplay plays it, one player on each side
local function onMatch(d: any)
	if type(d) ~= "table" or not d.freeplay then
		return
	end
	closePopup()
	mode = "idle"
	data = {}
	local them = if type(d.them) == "table" then d.them else {}
	local args = {
		songId = tostring(d.song),
		variation = if type(d.variation) == "string" then d.variation else "default",
		difficulty = tostring(d.difficulty or "normal"),
		versus = {
			freeplay = true,
			side = if d.side == "opponent" then "opponent" else "player",
			swapped = false,
			startAt = tonumber(d.startAt) or (serverNow() + 5),
			me = { name = Net.localName() },
			them = { name = if type(them.name) == "string" then string.sub(them.name, 1, 20) else "Opponent" },
		},
	}
	local ok, Play = pcall(function()
		return require(Funkin.States.Play) :: any
	end)
	if ok and manager then
		manager:switch(Play, args)
	end
end

------------------------------------------------------------------------

function Challenge.init(m: any, screen: GuiObject)
	manager = m
	local f = Instance.new("Frame")
	f.Name = "Challenge"
	f.BackgroundTransparency = 1
	f.Size = UDim2.fromScale(1, 1)
	f.ZIndex = 50
	f.Parent = screen
	root = f
	local d = Instance.new("Frame")
	d.Name = "Dim"
	d.BackgroundColor3 = Color3.new(0, 0, 0)
	d.BackgroundTransparency = 0.12
	d.BorderSizePixel = 0
	d.Size = UDim2.fromScale(1, 1)
	d.ZIndex = 9000020
	d.Visible = false
	d.Parent = f
	dim = d
	-- the popup's box: dark, with a white edge, like the game's own pop-ups
	local pn = Instance.new("Frame")
	pn.Name = "Panel"
	pn.BackgroundColor3 = Color3.fromRGB(20, 12, 36)
	pn.BackgroundTransparency = 0.05
	pn.BorderSizePixel = 0
	pn.Position = UDim2.fromScale((GAME_W - 980) / 2 / GAME_W, (GAME_H - 560) / 2 / GAME_H)
	pn.Size = UDim2.fromScale(980 / GAME_W, 560 / GAME_H)
	pn.ZIndex = 9000025
	pn.Visible = false
	decorate(pn, 24, Color3.new(1, 1, 1))
	pn.Parent = f
	panel = pn
	-- the strip at the top behind the clock and messages
	local br = Instance.new("Frame")
	br.Name = "Bar"
	br.BackgroundColor3 = Color3.new(0, 0, 0)
	br.BackgroundTransparency = 0.15
	br.BorderSizePixel = 0
	br.Position = UDim2.fromScale(0, 82 / GAME_H)
	br.Size = UDim2.fromScale(1, 74 / GAME_H)
	br.ZIndex = 9000035
	br.Visible = false
	br.Parent = f
	bar = br
	banner = vcrLabel(28, Color3.fromRGB(255, 230, 120), 90)
	buildLabel = vcrLabel(18, Color3.fromRGB(200, 200, 200), GAME_H - 26, Enum.TextXAlignment.Right)
	buildLabel.Position = UDim2.fromScale(0.99, (GAME_H - 26) / GAME_H)
	buildLabel.Text = BUILD
	subtitle = vcrLabel(30, Color3.new(1, 1, 1), 240)

	if bar then
		bar.Visible = banner.Visible and not Controls.modal
	end
	if Controls.modal then
		banner.Visible = false
	end

	-- Freeplay's challenge tab (bottom right, on a black tab of its own; on a phone, left of the
	-- back button)
	local tabRight = if MobileTouch() then GAME_W - 130 else GAME_W - 16
	local tb = Instance.new("TextButton")
	tb.Text = ""
	tb.BackgroundColor3 = Color3.new(0, 0, 0)
	tb.BackgroundTransparency = 0.2
	tb.BorderSizePixel = 0
	tb.ZIndex = 9000044
	tb.Position = UDim2.fromScale((tabRight - 380) / GAME_W, (GAME_H - 66) / GAME_H)
	tb.Size = UDim2.fromScale(380 / GAME_W, 46 / GAME_H)
	decorate(tb :: any, 12, Color3.new(1, 1, 1))
	tb.Visible = false
	tb.Parent = f
	local activated = (tb :: any).Activated
	if activated then
		activated:Connect(function()
			if currentScreen() == "Freeplay" and not Controls.modal then
				Challenge.openPicker()
			end
		end)
	end
	tabButton = tb
	local tab = vcrLabel(22, Color3.new(1, 1, 1), GAME_H - 54)
	tab.Position = UDim2.fromScale((tabRight - 190) / GAME_W, (GAME_H - 54) / GAME_H)
	tab.ZIndex = 9000046
	challengeTab = tab

	task.spawn(Net.connect)
	Net.on("fpChallenged", function(d: any)
		if type(d) ~= "table" or not tonumber(d.from) then
			return
		end
		-- (busy: mid-song, or already in a challenge)
		if currentScreen() == "Play" or mode ~= "idle" then
			Net.send("fpAnswer", { from = d.from, accept = false, busy = currentScreen() == "Play" })
			return
		end
		openPrompt(tonumber(d.from) :: number, if type(d.name) == "string" then d.name else "Someone")
	end)
	Net.on("fpGone", function(d: any)
		if mode == "prompt" and type(d) == "table" and tonumber(d.from) == data.from then
			closePopup()
			mode = "idle"
			flash("THE CHALLENGE WAS TAKEN BACK")
		end
	end)
	Net.on("fpEnded", function(d: any)
		local why = if type(d) == "table" and type(d.why) == "string" then d.why else "THE CHALLENGE ENDED"
		if mode == "asking" or mode == "picking" or mode == "reveal" then
			closePopup()
			mode = "idle"
			data = {}
			flash(why)
		end
	end)
	Net.on("fpPickStart", function(d: any)
		if type(d) ~= "table" then
			return
		end
		closePopup()
		flashUntil = 0
		mode = "picking"
		data = {
			deadline = tonumber(d.deadline) or (serverNow() + 20),
			them = if type(d.them) == "string" then string.sub(d.them, 1, 20) else "them",
			theirPicked = false,
			myPick = nil,
		}
		Audio.playOnce("confirmMenu", 0.6)
		goToFreeplay()
	end)
	Net.on("fpPickState", function(d: any)
		if mode == "picking" and type(d) == "table" then
			data.theirPicked = d.picked == true
		end
	end)
	Net.on("fpPickResult", function(d: any)
		if type(d) == "table" and (mode == "picking" or mode == "asking") then
			onPickResult(d)
		end
	end)
	Net.on("match", function(d: any)
		onMatch(d)
	end)
end

function Challenge.update(_dt: number)
	if not root then
		return
	end
	local wasModal = Controls.modal
	local screen = currentScreen()
	if buildLabel then
		local cur = manager and manager.current
		local menu = screenModule("MainMenu")
		buildLabel.Visible = cur ~= nil and menu and getmetatable(cur) == menu and screen == "" or false
	end
	-- keys for the popups
	if mode == "picker" then
		local list = data.list or {}
		local n = math.min(#list, 6)
		if n > 0 then
			if Controls.justPressedRaw("UI_UP") then
				data.sel = (data.sel - 2) % n + 1
				Audio.playOnce("scrollMenu", 0.4)
			elseif Controls.justPressedRaw("UI_DOWN") then
				data.sel = data.sel % n + 1
				Audio.playOnce("scrollMenu", 0.4)
			end
			for i = 1, n do
				local it = items[i + 1]
				if it then
					it.alpha = if i == data.sel then 1 else 0.6
				end
			end
		end
		if Controls.justPressedRaw("ACCEPT") and Controls.lastDevice() ~= "touch" and n > 0 then
			local e = list[data.sel]
			sendChallenge(e.id, e.name)
		elseif Controls.justPressedRaw("BACK") then
			Audio.playOnce("cancelMenu", 0.6)
			closePopup()
			mode = "idle"
		end
	elseif mode == "prompt" then
		if Controls.justPressedRaw("UI_LEFT") or Controls.justPressedRaw("UI_RIGHT") then
			data.sel = 3 - data.sel
			Audio.playOnce("scrollMenu", 0.4)
		end
		if items[2] then
			items[2].alpha = if data.sel == 1 then 1 else 0.6
		end
		if items[3] then
			items[3].alpha = if data.sel == 2 then 1 else 0.6
		end
		if choiceBoxes[1] then
			choiceBoxes[1].BackgroundTransparency = if data.sel == 1 then 0 else 0.7
		end
		if choiceBoxes[2] then
			choiceBoxes[2].BackgroundTransparency = if data.sel == 2 then 0 else 0.7
		end
		if Controls.justPressedRaw("ACCEPT") and Controls.lastDevice() ~= "touch" then
			answer(data.sel == 1)
		elseif Controls.justPressedRaw("BACK") then
			answer(false)
		end
		-- (a song started under the popup: no)
		if screen == "Play" then
			answer(false)
		end
	end

	-- the line at the top
	if mode == "picking" then
		local secs = math.max(0, math.ceil((data.deadline or 0) - serverNow()))
		local mine = if data.myPick
			then "YOUR PICK: " .. string.upper(tostring(data.myPick.name)) .. " (" .. string.upper(
				data.myPick.difficulty
			) .. ")"
			else "PICK A SONG!"
		banner.Text = string.format(
			"%s   %d\n%s %s",
			mine,
			secs,
			string.upper(data.them),
			if data.theirPicked then "HAS PICKED" else "IS PICKING..."
		)
		banner.Visible = true
		-- (left Freeplay some other way than BACK, like the character select: still picking there)
	elseif os.clock() < flashUntil then
		banner.Visible = true
	elseif mode == "asking" and data.target then
		banner.Visible = true
	else
		banner.Visible = false
	end

	-- Freeplay's challenge tab
	local showTab = screen == "Freeplay" and (mode == "idle" or mode == "asking") and not Controls.modal
	if challengeTab then
		challengeTab.Visible = showTab
		if showTab then
			local key = if Controls.lastDevice() == "touch" then "TAP" else Controls.buttonName("FREEPLAY_CHALLENGE")
			challengeTab.Text = if mode == "asking"
				then "[" .. key .. "] CANCEL CHALLENGE"
				else "[" .. key .. "] CHALLENGE A PLAYER"
		end
	end
	if tabButton then
		tabButton.Visible = showTab
	end
	if showTab and Controls.justPressed("FREEPLAY_CHALLENGE") then
		Challenge.openPicker()
	end

	for _, it in items do
		it:update(_dt)
		it:render(nil)
	end
	-- (a press that answered a popup doesn't also reach the screen under it)
	if wasModal then
		Controls.swallowPresses()
	end
end

return Challenge
