--!strict
-- Versus on the player's side: talks to the server (Versus.server.luau) through one RemoteEvent.
--
--   Net.on("match", function(data) ... end)   -- also "status", "remote", "result", "opponentLeft"
--   Net.send("quick", loadout)
--
-- Net.bot() stands in for a second player when there is no one to play (Studio, or "VS CPU"
-- in the lobby): it answers every note of the other side on time, with now and then a miss.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

local Config = require(script.Parent.Config)

local Net = {}

local listeners: { [string]: { (any) -> () } } = {}
local remote: RemoteEvent? = nil
local connected = false

local function dispatch(action: string, data: any)
	local list = listeners[action]
	if list then
		for _, fn in table.clone(list) do
			task.spawn(fn, data)
		end
	end
end

-- (for tests: a message as if the server had sent it)
Net.deliver = dispatch

function Net.connect(): boolean
	if connected then
		return remote ~= nil
	end
	connected = true
	-- the server makes these as it starts; a few seconds at most
	local ok, r = pcall(function()
		local folder = ReplicatedStorage:FindFirstChild(Config.REMOTE_FOLDER)
			or ReplicatedStorage:WaitForChild(Config.REMOTE_FOLDER, 5)
		return folder and (folder:FindFirstChild(Config.REMOTE_EVENT) or folder:WaitForChild(Config.REMOTE_EVENT, 5))
	end)
	if not ok then
		r = nil
	end
	if r and r:IsA("RemoteEvent") then
		remote = r
		r.OnClientEvent:Connect(function(action: any, data: any)
			if type(action) == "string" then
				dispatch(action, data)
			end
		end)
		return true
	end
	return false
end

-- listen; returns a function that stops listening
function Net.on(action: string, fn: (any) -> ()): () -> ()
	local list = listeners[action]
	if not list then
		list = {}
		listeners[action] = list
	end
	table.insert(list, fn)
	return function()
		local i = table.find(list, fn)
		if i then
			table.remove(list, i)
		end
	end
end

function Net.send(action: string, data: any?)
	if Net.botMatch then
		Net.botMatch:onSend(action, data)
		return
	end
	if remote then
		remote:FireServer(action, data)
	end
end

-- what the teleport brought: set when this player came over from another server for a match
function Net.arrivedForMatch(): any?
	local ok, data = pcall(function()
		return TeleportService:GetLocalPlayerTeleportData()
	end)
	if ok and type(data) == "table" and data.versusWith then
		return data
	end
	return nil
end

function Net.localName(): string
	local p = Players.LocalPlayer
	return if p and type(p.DisplayName) == "string" then p.DisplayName else "You"
end

------------------------------------------------------------------------
-- the stand-in opponent
------------------------------------------------------------------------

local Bot = {}
Bot.__index = Bot

-- starts a match against the CPU: the same messages a real match sends, from here
function Net.bot(loadout: any, them: any)
	local b = setmetatable({}, Bot) :: any
	b.loadout = loadout
	b.them = them
	Net.botMatch = b
	task.delay(0.5, function()
		dispatch("match", {
			song = loadout.song,
			difficulty = loadout.difficulty,
			startAt = workspace:GetServerTimeNow() + Config.START_DELAY_SECONDS,
			side = them.side or "player",
			them = them,
			cpu = true,
		})
	end)
	return b
end

function Bot:onSend(action: string, data: any?)
	if action == "finish" then
		local d = data or {}
		local mine = tostring(Players.LocalPlayer and Players.LocalPlayer.UserId or 0)
		local cpuScore = self.cpuScore or 0
		dispatch("result", {
			reason = "finished",
			results = {
				[mine] = {
					name = Net.localName(),
					score = d.score or 0,
					misses = d.misses or 0,
					accuracy = d.accuracy or 0,
					finished = true,
				},
				cpu = {
					name = self.them.name,
					score = cpuScore,
					misses = self.cpuMisses or 0,
					accuracy = self.cpuAccuracy or 0,
					finished = true,
				},
			},
		})
		Net.botMatch = nil
	elseif action == "ready" then
		-- the CPU is always ready: count down as soon as the song has loaded here
		dispatch("start", { startAt = workspace:GetServerTimeNow() + Config.READY_LEAD_SECONDS })
	elseif action == "leave" or action == "cancel" then
		Net.botMatch = nil
	end
end

-- the song asks the bot for its hits as the other side's notes come up (see Play's versus code)
-- the bot's fair score, out of 1,000,000 like the players' (Play/Versus.luau): points out of the
-- best its side's chart allows
local BOT_NO_POINTS = { phantomnote = true, trickyhell = true, trickydeath = true, ringnote = true, unoffredring = true, unoffglitch = true, unoffoptional = true }
local BOT_POINTS = { sick = 500, good = 300, bad = 100 }
local function botNotePoints(n: any): number
	if n.kind and BOT_NO_POINTS[n.kind] then
		return 0
	end
	return 500 + 250 * math.max(0, n.length or 0) / 1000
end

function Bot:play(notes: { any }, songPos: number, sent: { [any]: boolean })
	if not self.maxPoints then
		self.maxPoints = 0
		for _, n in notes do
			self.maxPoints += botNotePoints(n)
		end
	end
	self.points = self.points or 0
	self.cpuScore = self.cpuScore or 0
	self.cpuMisses = self.cpuMisses or 0
	self.hits = self.hits or 0
	local changed = false
	for _, n in notes do
		if sent[n] then
			continue
		end
		if n.time > songPos + 100 then
			break
		end
		if songPos >= n.time - 30 then
			sent[n] = true
			changed = true
			if math.random() < 0.04 then
				self.cpuMisses += 1
				dispatch("remote", { kind = "miss", data = { t = n.time, d = n.data % 4 } })
			else
				local roll = math.random()
				local r = if roll < 0.8 then "sick" elseif roll < 0.95 then "good" else "bad"
				self.hits += 1
				if r ~= "bad" then
					self.goodHits = (self.goodHits or 0) + 1
				end
				if botNotePoints(n) > 0 then
					-- the note's timing points, and its hold held to the end
					self.points += BOT_POINTS[r] + 250 * math.max(0, n.length or 0) / 1000
				end
				local maxP = self.maxPoints :: number
				self.cpuScore = if maxP > 0
					then math.clamp(math.floor(1000000 * self.points / maxP + 0.5), 0, 1000000)
					else 1000000
				dispatch("remote", { kind = "hit", data = { t = n.time, d = n.data % 4, r = r } })
			end
		end
	end
	if changed then
		local total = self.cpuMisses + self.hits
		-- Sick and Good hits out of every judged note, like the players' own
		self.cpuAccuracy = if total > 0 then (self.goodHits or 0) / total else 1
		dispatch(
			"remote",
			{ kind = "score", data = { score = self.cpuScore, misses = self.cpuMisses, accuracy = self.cpuAccuracy } }
		)
	end
end

return Net
