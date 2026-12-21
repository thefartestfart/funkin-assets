--!strict
-- Persist: keeps each player's scores, options and keys between visits.
--
-- At start the game asks the server for what it kept (SaveData.server.luau, a DataStore) and
-- merges it in. Then every few seconds, when anything changed, it sends the whole save back.
-- The server writes it to the DataStore now and then and when the player leaves.
--
-- In Studio a DataStore only works with "Enable Studio Access to API Services" on (Game Settings >
-- Security). Without it, or offline, saves just last while the game is open.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Save = require(script.Parent.Save)
local Preferences = require(script.Parent.Preferences)
local Controls = require(script.Parent.Controls)

local FOLDER = "FunkinNet"
local LOAD_FUNCTION = "SaveLoad"
local STORE_EVENT = "SaveStore"
local SEND_EVERY = 5 -- seconds between checks for changes
local VERSION = 1

local Persist = {}
Persist.loaded = false

local function snapshot(): string?
	local ok, text = pcall(function()
		return HttpService:JSONEncode({
			version = VERSION,
			save = Save.export(),
			preferences = Preferences.export(),
			bindings = Controls.exportBindings(),
		})
	end)
	return if ok then text else nil
end

local function apply(text: any)
	if type(text) ~= "string" or text == "" then
		return
	end
	local ok, data = pcall(function()
		return HttpService:JSONDecode(text)
	end)
	if not ok or type(data) ~= "table" then
		return
	end
	pcall(Save.import, data.save)
	pcall(Preferences.import, data.preferences)
	pcall(Controls.importBindings, data.bindings)
end

-- starts in the background: load, then keep sending changes
function Persist.start()
	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild(FOLDER, 15)
		local load = folder and folder:WaitForChild(LOAD_FUNCTION, 15)
		local store = folder and folder:WaitForChild(STORE_EVENT, 15)
		if not (load and store and load:IsA("RemoteFunction") and store:IsA("RemoteEvent")) then
			warn("[Funkin] Saving between visits is off: the save server isn't there")
			return
		end
		local ok, text = pcall(function()
			return (load :: RemoteFunction):InvokeServer()
		end)
		if ok then
			apply(text)
		end
		Persist.loaded = true
		local last = snapshot()
		while true do
			task.wait(SEND_EVERY)
			local now = snapshot()
			if now and now ~= last then
				last = now;
				(store :: RemoteEvent):FireServer(now)
			end
		end
	end)
end

return Persist
