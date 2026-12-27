--!strict
-- Leaderboard: multiplayer wins, win streaks and score, kept between visits and across servers.
--
-- Only matches between two real players count (Vs Bot never reaches the server), and only when
-- both played the song to the end: a win against someone who left isn't one. Each player's stats
-- live in a DataStore; the top lists are OrderedDataStores. The Roblox player list shows Wins and
-- Streak (leaderstats).
--
-- Needs DataStores: on in a published game; in Studio, "Enable Studio Access to API Services".
-- Without them the stats still count for the visit, they just aren't kept.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local Leaderboard = {}

local STATS_STORE = "VersusStats_v1"
local ORDERED = {
	wins = "VersusWins_v1",
	streak = "VersusBestStreak_v1",
	score = "VersusScore_v1",
}
local TOP_COUNT = 10
local TOP_CACHE_SECONDS = 60

type Stats = { wins: number, losses: number, streak: number, best: number, score: number, matches: number }

local function newStats(): Stats
	return { wins = 0, losses = 0, streak = 0, best = 0, score = 0, matches = 0 }
end

local statsStore: DataStore? = nil
local orderedStores: { [string]: OrderedDataStore } = {}
do
	local ok, s = pcall(function()
		return DataStoreService:GetDataStore(STATS_STORE)
	end)
	if ok then
		statsStore = s
	end
	for key, name in ORDERED do
		local ok2, o = pcall(function()
			return DataStoreService:GetOrderedDataStore(name)
		end)
		if ok2 then
			orderedStores[key] = o
		end
	end
end

local stats: { [Player]: Stats } = {}

local function clean(v: any): Stats
	local s = newStats()
	if type(v) == "table" then
		for k in s do
			local n = tonumber(v[k])
			if n then
				(s :: any)[k] = math.max(0, math.floor(n))
			end
		end
	end
	return s
end

local function showStats(p: Player)
	local s = stats[p]
	if not s then
		return
	end
	local folder = p:FindFirstChild("leaderstats")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		folder.Parent = p
	end
	for _, pair in { { "Wins", s.wins }, { "Streak", s.streak } } do
		local v = folder:FindFirstChild(pair[1]) :: IntValue?
		if not v then
			local nv = Instance.new("IntValue")
			nv.Name = pair[1]
			nv.Parent = folder
			v = nv
		end
		(v :: IntValue).Value = pair[2]
	end
end

local function load(p: Player)
	local s = newStats()
	if statsStore then
		local ok, v = pcall(function()
			return (statsStore :: DataStore):GetAsync(tostring(p.UserId))
		end)
		if ok then
			s = clean(v)
		end
	end
	if p.Parent == Players then
		stats[p] = s
		showStats(p)
	end
end

local function save(p: Player)
	local s = stats[p]
	if not s then
		return
	end
	local id = p.UserId
	local copy = table.clone(s)
	task.spawn(function()
		if statsStore then
			pcall(function()
				(statsStore :: DataStore):SetAsync(tostring(id), copy, { id })
			end)
		end
		for key, store in orderedStores do
			local value = if key == "wins" then copy.wins elseif key == "streak" then copy.best else copy.score
			pcall(function()
				store:SetAsync(tostring(id), value)
			end)
		end
	end)
end

-- a finished match between two players: the higher score wins (a tie counts for nobody)
function Leaderboard.record(a: Player, b: Player, scoreA: number, scoreB: number)
	for _, pair in { { a, scoreA, scoreB }, { b, scoreB, scoreA } } do
		local p, mine, theirs = pair[1], pair[2], pair[3]
		local s = stats[p]
		if s then
			s.matches += 1
			s.score += math.max(0, math.floor(mine))
			if mine > theirs then
				s.wins += 1
				s.streak += 1
				s.best = math.max(s.best, s.streak)
			elseif mine < theirs then
				s.losses += 1
				s.streak = 0
			end
			showStats(p)
			save(p)
		end
	end
end

function Leaderboard.statsOf(p: Player): Stats
	return table.clone(stats[p] or newStats())
end

-- the top players of one list: { { rank, name, value } }, read again once a minute at most
local topCache: { [string]: { at: number, rows: { any } } } = {}
local names: { [number]: string } = {}
local function nameOf(userId: number): string
	if names[userId] then
		return names[userId]
	end
	local p = Players:GetPlayerByUserId(userId)
	if p then
		names[userId] = p.DisplayName
		return p.DisplayName
	end
	local ok, n = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	names[userId] = if ok and type(n) == "string" then n else "Player"
	return names[userId]
end

function Leaderboard.top(key: string): { any }
	local store = orderedStores[key]
	local cached = topCache[key]
	if cached and os.clock() - cached.at < TOP_CACHE_SECONDS then
		return cached.rows
	end
	local rows = {}
	if store then
		local ok, pages = pcall(function()
			return store:GetSortedAsync(false, TOP_COUNT)
		end)
		if ok and pages then
			local ok2, page = pcall(function()
				return pages:GetCurrentPage()
			end)
			if ok2 and type(page) == "table" then
				for i, entry in page do
					local id = tonumber(entry.key) or 0
					table.insert(rows, { rank = i, name = nameOf(id), value = tonumber(entry.value) or 0 })
				end
			end
		end
	end
	-- (no DataStores, as in Studio without API access: the players in this server)
	if #rows == 0 then
		local list = {}
		for p, s in stats do
			local v = if key == "wins" then s.wins elseif key == "streak" then s.best else s.score
			table.insert(list, { name = p.DisplayName, value = v })
		end
		table.sort(list, function(x, y)
			return x.value > y.value
		end)
		for i, r in list do
			if i > TOP_COUNT then
				break
			end
			table.insert(rows, { rank = i, name = r.name, value = r.value })
		end
	end
	topCache[key] = { at = os.clock(), rows = rows }
	return rows
end

Players.PlayerAdded:Connect(function(p)
	task.spawn(load, p)
end)
for _, p in Players:GetPlayers() do
	task.spawn(load, p)
end
Players.PlayerRemoving:Connect(function(p)
	stats[p] = nil
end)

return Leaderboard
