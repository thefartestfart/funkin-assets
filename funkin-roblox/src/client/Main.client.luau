--!strict
-- Starts the game's menus on the player's screen.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Funkin = ReplicatedStorage:WaitForChild("Funkin")
local Engine = Funkin:WaitForChild("Engine")
local Canvas = require(Engine:WaitForChild("Canvas"))
local Controls = require(Engine:WaitForChild("Controls"))
local FpsCounter = require(Engine:WaitForChild("FpsCounter"))
local MobileControls = require(Engine:WaitForChild("MobileControls"))
local StateManager = require(Engine:WaitForChild("StateManager"))
local Config = require(Funkin:WaitForChild("Config"))
local Title = require(Funkin:WaitForChild("States"):WaitForChild("Title"))

local player = Players.LocalPlayer

-- Stop the character from walking around while in the menus.
task.spawn(function()
	local ok, playerModule = pcall(function()
		return require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule") :: any) :: any
	end)
	if ok and playerModule then
		playerModule:GetControls():Disable()
	end
end)
pcall(function()
	GuiService.TouchControlsEnabled = false
end)

if Config.HIDE_ROBLOX_UI then
	-- SetCoreGuiEnabled can fail if called too early, so retry for a few seconds
	task.spawn(function()
		for _ = 1, 20 do
			if pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.All, false) then
				-- (Roblox's chat stays: players can talk in the menus and in songs, phones too)
				pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Chat, true)
				-- and so does Roblox's player list, which shows each player's multiplayer Wins and
				-- Streak (the leaderstats Leaderboard.luau keeps)
				pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.PlayerList, true)
				break
			end
			task.wait(0.25)
		end
	end)
end

local _, screen = Canvas.create()
Controls.init()
-- scores, options and keys from earlier visits (the server keeps them in a DataStore)
require(Funkin:WaitForChild("Engine"):WaitForChild("Persist")).start()
MobileControls.init(screen)

local manager = StateManager.new(screen)
local fps = FpsCounter.create(screen)
-- First screen: the title screen, with no wipe (Funkin's InitState skips it too). A player who
-- came over from another server for a multiplayer match goes straight to the match lobby.
local Net = require(Funkin:WaitForChild("Versus"):WaitForChild("Net"))
local arrived = Net.arrivedForMatch()
if arrived then
	local Versus = require(Funkin:WaitForChild("States"):WaitForChild("Versus"))
	manager:switch(Versus, { arrived = arrived }, { skipTransOut = true, skipTransIn = true })
else
	manager:switch(Title, nil, { skipTransOut = true, skipTransIn = true })
end

-- Freeplay challenges and their popups, over every screen
local Challenge = require(Funkin:WaitForChild("Versus"):WaitForChild("Challenge"))
pcall(Challenge.init, manager, screen)

RunService.RenderStepped:Connect(function(dt: number)
	fps.update(dt)
	-- (the challenge popups read the buttons first: while one is up, the screen under it gets none)
	Challenge.update(math.min(dt, 0.1))
	-- flixel caps a frame's step at 0.1 s
	manager:update(math.min(dt, 0.1))
end)
