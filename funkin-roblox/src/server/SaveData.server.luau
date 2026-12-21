--!strict
-- Keeps each player's save (scores, options, keys) in a DataStore between visits.
-- The game sends the whole save as JSON text (Engine/Persist.luau); this keeps the latest one,
-- writes it every minute while it changes, when the player leaves and when the server shuts down.
--
-- Needs DataStores: on in a published game; in Studio, turn on "Enable Studio Access to API
-- Services" (Game Settings > Security). Without them saves just last while the game is open.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local STORE_NAME = "FunkinSaveV1"
local MAX_BYTES = 200000 -- a save bigger than this is refused (DataStore values can be 4 MB)
local WRITE_EVERY = 60

local folder = ReplicatedStorage:FindFirstChild("FunkinNet") or Instance.new("Folder")
folder.Name = "FunkinNet"
folder.Parent = ReplicatedStorage
local load = Instance.new("RemoteFunction")
load.Name = "SaveLoad"
load.Parent = folder
local storeEvent = Instance.new("RemoteEvent")
storeEvent.Name = "SaveStore"
storeEvent.Parent = folder

local okStore, store = pcall(function()
	return DataStoreService:GetDataStore(STORE_NAME)
end)
if not okStore then
	warn("[Funkin] Save data is off (no DataStore access): " .. tostring(store))
	store = nil
end

local data: { [Player]: string } = {}
local loaded: { [Player]: boolean } = {}
local dirty: { [Player]: boolean } = {}

local function keyOf(p: Player): string
	return "player_" .. p.UserId
end

local function withRetries(f: () -> any): (boolean, any)
	local ok, result = false, nil
	for attempt = 1, 3 do
		ok, result = pcall(f)
		if ok then
			return ok, result
		end
		task.wait(attempt * 2)
	end
	return ok, result
end

local function loadPlayer(p: Player)
	if not store or loaded[p] then
		loaded[p] = true
		return
	end
	local ok, value = withRetries(function()
		return (store :: DataStore):GetAsync(keyOf(p))
	end)
	if ok and type(value) == "string" and data[p] == nil then
		data[p] = value
	elseif not ok then
		warn("[Funkin] Couldn't load " .. p.Name .. "'s save: " .. tostring(value))
	end
	loaded[p] = true
end

local function writePlayer(p: Player)
	local value = data[p]
	if not store or not dirty[p] or not value then
		return
	end
	dirty[p] = false
	local ok, err = withRetries(function()
		return (store :: DataStore):SetAsync(keyOf(p), value, { p.UserId })
	end)
	if not ok then
		dirty[p] = true
		warn("[Funkin] Couldn't save " .. p.Name .. "'s data: " .. tostring(err))
	end
end

load.OnServerInvoke = function(p: Player)
	local waited = 0
	while not loaded[p] and waited < 20 do
		task.wait(0.25)
		waited += 0.25
	end
	return data[p]
end

storeEvent.OnServerEvent:Connect(function(p: Player, text: any)
	if type(text) ~= "string" or #text > MAX_BYTES or not loaded[p] then
		return
	end
	data[p] = text
	dirty[p] = true
end)

Players.PlayerAdded:Connect(loadPlayer)
for _, p in Players:GetPlayers() do
	task.spawn(loadPlayer, p)
end

Players.PlayerRemoving:Connect(function(p: Player)
	writePlayer(p)
	data[p] = nil
	loaded[p] = nil
	dirty[p] = nil
end)

task.spawn(function()
	while true do
		task.wait(WRITE_EVERY)
		for p in dirty do
			task.spawn(writePlayer, p)
		end
	end
end)

game:BindToClose(function()
	local pending = 0
	for p in data do
		pending += 1
		task.spawn(function()
			writePlayer(p)
			pending -= 1
		end)
	end
	local waited = 0
	while pending > 0 and waited < 25 do
		task.wait(0.5)
		waited += 0.5
	end
end)
