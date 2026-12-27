--!strict
-- Versus (1v1 multiplayer): quick match and the match itself.
--
-- Quick match looks for someone in this server first. When nobody here is looking, the player
-- goes into a queue every server can read (MemoryStoreService). A server whose player has been
-- waiting finds an older entry from another server, claims it, and teleports its player to that
-- server (the one who searched later moves to the one who was already waiting). There the two
-- are paired as if they had been in the same server all along.
--
-- During a song the server only passes each player's hits and misses on to the other player.
-- MemoryStoreService and TeleportService only work in a published game; in Studio quick match
-- still pairs two players in the same test server.

local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage:WaitForChild("Funkin"):WaitForChild("Versus"):WaitForChild("Config"))
local Leaderboard = require(script.Parent:WaitForChild("Leaderboard"))

local folder = ReplicatedStorage:FindFirstChild(Config.REMOTE_FOLDER) or Instance.new("Folder")
folder.Name = Config.REMOTE_FOLDER
folder.Parent = ReplicatedStorage
local remote = folder:FindFirstChild(Config.REMOTE_EVENT) :: RemoteEvent?
if not remote then
	local r = Instance.new("RemoteEvent")
	r.Name = Config.REMOTE_EVENT
	r.Parent = folder
	remote = r
end
local event = remote :: RemoteEvent

local queueMap: MemoryStoreSortedMap? = nil
if not RunService:IsStudio() then
	local ok, map = pcall(function()
		return MemoryStoreService:GetSortedMap(Config.QUEUE_MAP)
	end)
	if ok then
		queueMap = map
	end
end

type Waiting = {
	player: Player,
	since: number, -- os.clock() when they pressed quick match
	enteredAt: number, -- os.time() of their queue entry (older entries win)
	refreshedAt: number,
	inQueue: boolean,
	claimedBy: number?, -- someone from another server is on the way
	claimedAt: number?,
}
type Match = {
	players: { Player },
	song: string,
	startAt: number,
	ready: { [Player]: boolean }, -- loaded the song and waiting to count down
	started: boolean,
	finished: { [Player]: any },
	over: boolean,
}

local loadouts: { [Player]: { [string]: string } } = {}
local waiting: { [Player]: Waiting } = {}
local matches: { [Player]: Match } = {}
-- players who arrived by teleport to play someone here: [arriving userId] = waiting userId
local expected: { [number]: number } = {}
local relayBudget: { [Player]: number } = {}

local startCountdown: (m: any) -> ()

local function send(p: Player, action: string, data: any?)
	if p.Parent == Players then
		event:FireClient(p, action, data)
	end
end

local function queueKey(p: Player): string
	return tostring(p.UserId)
end

local function leaveQueue(w: Waiting)
	if w.inQueue and queueMap then
		w.inQueue = false
		local key = queueKey(w.player)
		task.spawn(function()
			pcall(function()
				(queueMap :: MemoryStoreSortedMap):RemoveAsync(key)
			end)
		end)
	end
end

local function stopWaiting(p: Player)
	local w = waiting[p]
	if w then
		waiting[p] = nil
		leaveQueue(w)
	end
end

local function publicInfo(p: Player): any
	local l = loadouts[p] or Config.cleanLoadout(nil)
	return {
		userId = p.UserId,
		name = p.DisplayName,
		character = l.character,
		noteskin = l.noteskin,
		splash = l.splash,
	}
end

-- both players start counting down from the same moment, a little ahead so the message gets there
function startCountdown(m: any)
	if m.started or m.over then
		return
	end
	m.started = true
	m.startAt = workspace:GetServerTimeNow() + Config.READY_LEAD_SECONDS
	for _, q in m.players do
		send(q, "start", { startAt = m.startAt })
	end
end

local function startMatch(a: Player, b: Player, forced: any?)
	stopWaiting(a)
	stopWaiting(b)
	-- the song: one of the two players' picks, at random
	-- (a Random the player's game didn't settle is picked here, so both players see the same picks)
	local la = Config.resolveRandom(loadouts[a] or Config.cleanLoadout(nil))
	local lb = Config.resolveRandom(loadouts[b] or Config.cleanLoadout(nil))
	loadouts[a], loadouts[b] = la, lb
	local pickA = math.random() < 0.5
	local song = if forced then forced.song elseif pickA then la.song else lb.song
	local difficulty = if forced then forced.difficulty elseif pickA then la.difficulty else lb.difficulty
	local m: Match = {
		players = { a, b },
		song = song,
		startAt = workspace:GetServerTimeNow() + Config.START_DELAY_SECONDS,
		ready = {},
		started = false,
		finished = {},
		over = false,
	}
	matches[a] = m
	matches[b] = m
	-- the countdown starts once both have loaded the song (see "ready"); a player whose game never says
	-- so doesn't hold the other one up for ever
	task.delay(Config.READY_TIMEOUT_SECONDS, function()
		startCountdown(m)
	end)
	-- each player's side: the one they picked (Right sings the chart's player notes, Left its
	-- opponent's); when both picked the same side, a coin flip says who gets it
	local aRight = la.side ~= "left"
	if (la.side == "left") == (lb.side == "left") then
		aRight = math.random() < 0.5
	end
	-- (a Freeplay challenge: whoever's song won sings the chart's player part)
	if forced and forced.freeplay then
		aRight = forced.winner == a
	end
	local fp = forced ~= nil and forced.freeplay == true
	send(a, "match", {
		song = song,
		difficulty = difficulty,
		variation = if fp then forced.variation else nil,
		freeplay = fp,
		startAt = m.startAt,
		side = if aRight then "player" else "opponent",
		them = if fp then { name = b.DisplayName, userId = b.UserId } else publicInfo(b),
	})
	send(b, "match", {
		song = song,
		difficulty = difficulty,
		variation = if fp then forced.variation else nil,
		freeplay = fp,
		startAt = m.startAt,
		side = if aRight then "opponent" else "player",
		them = if fp then { name = a.DisplayName, userId = a.UserId } else publicInfo(a),
	})
end

local function otherIn(m: Match, p: Player): Player?
	for _, q in m.players do
		if q ~= p then
			return q
		end
	end
	return nil
end

local function endMatch(m: Match, reason: string)
	if m.over then
		return
	end
	m.over = true
	local results = {}
	for _, q in m.players do
		local f = m.finished[q]
		results[tostring(q.UserId)] = {
			name = q.DisplayName,
			score = if f then f.score else 0,
			misses = if f then f.misses else 0,
			accuracy = if f then f.accuracy else 0,
			finished = f ~= nil,
		}
	end
	for _, q in m.players do
		if matches[q] == m then
			matches[q] = nil
		end
		send(q, "result", { reason = reason, results = results })
	end
	-- the leaderboard: only a match both players played to the end
	local a, b = m.players[1], m.players[2]
	local fa, fb = m.finished[a], m.finished[b]
	if reason == "finished" and fa and fb and a.Parent == Players and b.Parent == Players then
		Leaderboard.record(a, b, fa.score, fb.score)
	end
end

-- someone from another server claimed this player's queue entry and is on the way
local function markClaimed(w: Waiting, by: number)
	w.claimedBy = by
	w.claimedAt = os.clock()
	expected[by] = w.player.UserId
	send(w.player, "status", { text = "OPPONENT FOUND" })
end

-- look for a player waiting in this server
local function findLocal(p: Player): Player?
	for q, w in waiting do
		if q ~= p and not w.claimedBy and not matches[q] then
			return q
		end
	end
	return nil
end

local function quickMatch(p: Player)
	if matches[p] or waiting[p] then
		return
	end
	local q = findLocal(p)
	if q then
		startMatch(q, p)
		return
	end
	waiting[p] = {
		player = p,
		since = os.clock(),
		enteredAt = os.time(),
		refreshedAt = 0,
		inQueue = false,
	}
	send(p, "status", { text = "LOOKING FOR AN OPPONENT" })
end

-- the cross-server part, a few times a second at most
local function writeEntry(w: Waiting)
	if not queueMap then
		return
	end
	local map = queueMap :: MemoryStoreSortedMap
	local key = queueKey(w.player)
	local value = { job = game.JobId, place = game.PlaceId, t = w.enteredAt }
	local ok = pcall(function()
		-- keep a claim that's already on it
		map:UpdateAsync(key, function(old: any)
			if type(old) == "table" and old.claimedBy then
				return nil
			end
			return value
		end, Config.QUEUE_ENTRY_SECONDS)
	end)
	if ok then
		w.inQueue = true
		w.refreshedAt = os.clock()
	end
end

local function checkOwnClaim(w: Waiting)
	if not queueMap or w.claimedBy then
		return
	end
	local ok, value = pcall(function()
		return (queueMap :: MemoryStoreSortedMap):GetAsync(queueKey(w.player))
	end)
	if ok and type(value) == "table" and type(value.claimedBy) == "number" then
		markClaimed(w, value.claimedBy)
	end
end

local function tryClaimOther(w: Waiting): boolean
	if not queueMap then
		return false
	end
	local map = queueMap :: MemoryStoreSortedMap
	local ok, items = pcall(function()
		return map:GetRangeAsync(Enum.SortDirection.Ascending, 50)
	end)
	if not ok or type(items) ~= "table" then
		return false
	end
	local now = os.time()
	for _, item in items do
		local v = item.value
		if type(v) ~= "table" or v.job == game.JobId or v.claimedBy or v.place ~= game.PlaceId then
			continue
		end
		-- only move towards someone who was waiting first (ties: the lower user id waits)
		local theirId = tonumber(item.key) or 0
		local older = (v.t < w.enteredAt) or (v.t == w.enteredAt and theirId < w.player.UserId)
		if not older or now - v.t > Config.QUEUE_ENTRY_SECONDS * 4 then
			continue
		end
		local claimed = false
		local job = v.job
		pcall(function()
			map:UpdateAsync(item.key, function(old: any)
				if type(old) == "table" and not old.claimedBy and old.job == job then
					old.claimedBy = w.player.UserId
					claimed = true
					return old
				end
				claimed = false
				return nil
			end, Config.ARRIVAL_TIMEOUT_SECONDS)
		end)
		if claimed then
			local p = w.player
			stopWaiting(p)
			send(p, "status", { text = "OPPONENT FOUND", teleport = true })
			local options = Instance.new("TeleportOptions")
			options.ServerInstanceId = job
			options:SetTeleportData({ versusWith = theirId, loadout = loadouts[p] })
			local okTp = pcall(function()
				TeleportService:TeleportAsync(game.PlaceId, { p }, options)
			end)
			if not okTp then
				send(p, "status", { text = "COULDN'T JOIN, STILL LOOKING" })
				quickMatch(p)
			end
			return true
		end
	end
	return false
end

task.spawn(function()
	while true do
		task.wait(Config.QUEUE_POLL_SECONDS)
		for p, w in table.clone(waiting) do
			if waiting[p] ~= w or p.Parent ~= Players then
				continue
			end
			if w.claimedBy then
				-- the other player never came: back into the queue
				if os.clock() - (w.claimedAt or 0) > Config.ARRIVAL_TIMEOUT_SECONDS then
					expected[w.claimedBy] = nil
					w.claimedBy = nil
					w.enteredAt = os.time()
					leaveQueue(w)
					send(p, "status", { text = "LOOKING FOR AN OPPONENT" })
				end
				continue
			end
			if os.clock() - w.since < Config.LOCAL_FIRST_SECONDS then
				continue
			end
			checkOwnClaim(w)
			if w.claimedBy then
				continue
			end
			if tryClaimOther(w) then
				continue
			end
			if not w.inQueue or os.clock() - w.refreshedAt > Config.QUEUE_REFRESH_SECONDS then
				writeEntry(w)
			end
		end
		-- relay budgets refill
		for p in relayBudget do
			relayBudget[p] = 0
		end
	end
end)

------------------------------------------------------------------------
-- challenges: pick someone in this server who is on the multiplayer screen too
------------------------------------------------------------------------

local inLobby: { [Player]: boolean } = {}
-- one challenge at a time per player: [challenger] = { target, at }
local pending: { [Player]: { target: Player, at: number } } = {}
-- after a decline, the same player can't be asked again for a little while: [challenger][target] = until
local coolUntil: { [Player]: { [Player]: number } } = {}
local CHALLENGE_SECONDS = 25
local DECLINE_COOLDOWN = 20

local function sendLobby()
	local ids = {}
	for q in inLobby do
		if q.Parent == Players and not matches[q] then
			table.insert(ids, q.UserId)
		end
	end
	for q in inLobby do
		send(q, "lobby", { ids = ids })
	end
end

local function dropChallenge(from: Player, why: string?)
	local c = pending[from]
	if not c then
		return
	end
	pending[from] = nil
	send(c.target, "challengeGone", { from = from.UserId })
	if why then
		send(from, "challengeEnded", { why = why })
	end
end

-- after a challenge is accepted: both pick a song (and the rest of their loadout) against a clock,
-- then one of the two songs wins on a coin flip
type Room = {
	players: { Player },
	deadline: number,
	ready: { [Player]: boolean },
	done: boolean,
}
local rooms: { [Player]: Room } = {}
local PICK_SECONDS = 25
local REVEAL_SECONDS = 3.5

local function busy(p: Player): boolean
	return matches[p] ~= nil or waiting[p] ~= nil or rooms[p] ~= nil or not inLobby[p]
end

local function roomOther(r: Room, p: Player): Player?
	for _, q in r.players do
		if q ~= p then
			return q
		end
	end
	return nil
end

local function finishPick(r: Room)
	if r.done then
		return
	end
	r.done = true
	local a, b = r.players[1], r.players[2]
	if a.Parent ~= Players or b.Parent ~= Players then
		rooms[a], rooms[b] = nil, nil
		return
	end
	-- each Random is picked now, by the server, so both players get the same picks
	local la = Config.resolveRandom(loadouts[a] or Config.cleanLoadout(nil))
	local lb = Config.resolveRandom(loadouts[b] or Config.cleanLoadout(nil))
	loadouts[a], loadouts[b] = la, lb
	local winner = if math.random() < 0.5 then a else b
	local lw = if winner == a then la else lb
	local forced = { song = lw.song, difficulty = lw.difficulty }
	for _, q in r.players do
		send(q, "pickResult", {
			song = forced.song,
			difficulty = forced.difficulty,
			winner = winner.UserId,
			winnerName = winner.DisplayName,
			you = if q == a then la else lb,
			songs = { [tostring(a.UserId)] = la.song, [tostring(b.UserId)] = lb.song },
		})
	end
	-- (they stay in the room through the reveal, so nobody else can challenge them meanwhile)
	task.delay(REVEAL_SECONDS, function()
		rooms[a], rooms[b] = nil, nil
		if a.Parent == Players and b.Parent == Players and not matches[a] and not matches[b] then
			startMatch(a, b, forced)
		else
			for _, q in { a, b } do
				if q.Parent == Players then
					send(q, "pickEnded", { why = "YOUR OPPONENT LEFT" })
				end
			end
		end
	end)
end

local function endPick(p: Player, why: string)
	local r = rooms[p]
	if not r or r.done then
		return
	end
	r.done = true
	for _, q in r.players do
		rooms[q] = nil
		if q ~= p then
			send(q, "pickEnded", { why = why })
		end
	end
end

local function startPick(a: Player, b: Player)
	local r: Room = {
		players = { a, b },
		deadline = workspace:GetServerTimeNow() + PICK_SECONDS,
		ready = {},
		done = false,
	}
	rooms[a], rooms[b] = r, r
	send(a, "pickStart", { deadline = r.deadline, them = b.DisplayName, themId = b.UserId })
	send(b, "pickStart", { deadline = r.deadline, them = a.DisplayName, themId = a.UserId })
	task.delay(PICK_SECONDS + 0.5, function()
		finishPick(r)
	end)
end

local function challenge(p: Player, data: any)
	if type(data) ~= "table" then
		return
	end
	if pending[p] then
		dropChallenge(p)
	end
	local target = Players:GetPlayerByUserId(tonumber(data.userId) or 0)
	if not target or target == p then
		send(p, "challengeEnded", { why = "THEY'RE NOT HERE ANYMORE" })
		return
	end
	if busy(target) or busy(p) then
		send(p, "challengeEnded", { why = string.upper(target.DisplayName) .. " IS BUSY" })
		return
	end
	local cool = coolUntil[p] and coolUntil[p][target]
	if cool and os.clock() < cool then
		send(p, "challengeEnded", { why = "WAIT A BIT BEFORE ASKING " .. string.upper(target.DisplayName) .. " AGAIN" })
		return
	end
	if type(data.loadout) == "table" then
		loadouts[p] = Config.cleanLoadout(data.loadout)
	end
	local c = { target = target, at = os.clock() }
	pending[p] = c
	send(target, "challenged", { from = p.UserId, name = p.DisplayName })
	task.delay(CHALLENGE_SECONDS, function()
		if pending[p] == c then
			dropChallenge(p, "NO ANSWER")
		end
	end)
end

local function answer(p: Player, data: any)
	if type(data) ~= "table" then
		return
	end
	local from = Players:GetPlayerByUserId(tonumber(data.from) or 0)
	local c = from and pending[from]
	if not from or not c or c.target ~= p then
		return
	end
	pending[from] = nil
	if data.accept ~= true then
		coolUntil[from] = coolUntil[from] or {}
		coolUntil[from][p] = os.clock() + DECLINE_COOLDOWN
		send(from, "challengeEnded", { why = string.upper(p.DisplayName) .. " SAID NO" })
		return
	end
	if matches[from] or matches[p] or from.Parent ~= Players then
		send(p, "challengeGone", { from = from.UserId })
		return
	end
	if type(data.loadout) == "table" then
		loadouts[p] = Config.cleanLoadout(data.loadout)
	end
	-- (anyone else who asked either of them: no longer)
	for q, other in table.clone(pending) do
		if other.target == p or other.target == from or q == p then
			dropChallenge(q, "THEY'RE IN ANOTHER MATCH")
		end
	end
	startPick(from, p)
	sendLobby()
end

------------------------------------------------------------------------
-- Freeplay challenges: challenge anyone in this server from Freeplay; both pick a song there
------------------------------------------------------------------------

local fpPending: { [Player]: { target: Player, at: number } } = {}
local fpCool: { [Player]: { [Player]: number } } = {}
type FpRoom = {
	players: { Player },
	deadline: number,
	picks: { [Player]: any },
	done: boolean,
}
local fpRooms: { [Player]: FpRoom } = {}
local FP_PICK_SECONDS = 20

local function fpBusy(p: Player): boolean
	return matches[p] ~= nil or waiting[p] ~= nil or rooms[p] ~= nil or fpRooms[p] ~= nil
end

local function fpDrop(from: Player, why: string?)
	local c = fpPending[from]
	if not c then
		return
	end
	fpPending[from] = nil
	send(c.target, "fpGone", { from = from.UserId })
	if why then
		send(from, "fpEnded", { why = why })
	end
end

local function fpEnd(p: Player, why: string)
	local r = fpRooms[p]
	if not r or r.done then
		return
	end
	r.done = true
	for _, q in r.players do
		fpRooms[q] = nil
		if q ~= p then
			send(q, "fpEnded", { why = why })
		end
	end
end

local function fpFinish(r: FpRoom)
	if r.done then
		return
	end
	r.done = true
	local a, b = r.players[1], r.players[2]
	if a.Parent ~= Players or b.Parent ~= Players then
		fpRooms[a], fpRooms[b] = nil, nil
		return
	end
	-- nobody picked: a coin flip between the two (or the one) picks; none at all: a song at random
	local choices = {}
	for _, q in r.players do
		if r.picks[q] then
			table.insert(choices, { player = q, pick = r.picks[q] })
		end
	end
	local chosen = choices[math.random(1, math.max(#choices, 1))]
	local pick
	local winner
	if chosen then
		pick, winner = chosen.pick, chosen.player
	else
		local e = Config.SONGS[math.random(1, #Config.SONGS)]
		pick = { songId = e.songId, variation = e.variation, difficulty = e.difficulties[1] or "normal", name = e.name }
		winner = if math.random() < 0.5 then a else b
	end
	local result = {
		songId = pick.songId,
		variation = pick.variation,
		difficulty = pick.difficulty,
		songName = pick.name,
		winner = winner.UserId,
		winnerName = winner.DisplayName,
		both = #choices == 2,
	}
	for _, q in r.players do
		send(q, "fpPickResult", result)
	end
	task.delay(REVEAL_SECONDS, function()
		fpRooms[a], fpRooms[b] = nil, nil
		if a.Parent == Players and b.Parent == Players and not matches[a] and not matches[b] then
			startMatch(a, b, {
				freeplay = true,
				song = pick.songId,
				variation = pick.variation,
				difficulty = pick.difficulty,
				winner = winner,
			})
		else
			for _, q in { a, b } do
				if q.Parent == Players then
					send(q, "fpEnded", { why = "YOUR OPPONENT LEFT" })
				end
			end
		end
	end)
end

local function fpStart(a: Player, b: Player)
	local r: FpRoom =
		{ players = { a, b }, deadline = workspace:GetServerTimeNow() + FP_PICK_SECONDS, picks = {}, done = false }
	fpRooms[a], fpRooms[b] = r, r
	send(a, "fpPickStart", { deadline = r.deadline, them = b.DisplayName })
	send(b, "fpPickStart", { deadline = r.deadline, them = a.DisplayName })
	task.delay(FP_PICK_SECONDS + 0.5, function()
		fpFinish(r)
	end)
end

local function cleanPick(d: any): any?
	if type(d) ~= "table" or type(d.songId) ~= "string" or type(d.difficulty) ~= "string" then
		return nil
	end
	return {
		songId = string.sub(d.songId, 1, 80),
		variation = if type(d.variation) == "string" then string.sub(d.variation, 1, 40) else "default",
		difficulty = string.sub(d.difficulty, 1, 40),
		name = if type(d.name) == "string" then string.sub(d.name, 1, 60) else d.songId,
	}
end

local function fpAction(p: Player, action: string, data: any)
	if action == "fpChallenge" then
		if type(data) ~= "table" then
			return
		end
		fpDrop(p)
		local target = Players:GetPlayerByUserId(tonumber(data.userId) or 0)
		if not target or target == p then
			send(p, "fpEnded", { why = "THEY'RE NOT HERE ANYMORE" })
			return
		end
		if fpBusy(target) or fpBusy(p) then
			send(p, "fpEnded", { why = string.upper(target.DisplayName) .. " IS BUSY" })
			return
		end
		local cool = fpCool[p] and fpCool[p][target]
		if cool and os.clock() < cool then
			send(p, "fpEnded", { why = "WAIT A BIT BEFORE ASKING " .. string.upper(target.DisplayName) .. " AGAIN" })
			return
		end
		local c = { target = target, at = os.clock() }
		fpPending[p] = c
		send(target, "fpChallenged", { from = p.UserId, name = p.DisplayName })
		task.delay(CHALLENGE_SECONDS, function()
			if fpPending[p] == c then
				fpDrop(p, "NO ANSWER")
			end
		end)
	elseif action == "fpCancel" then
		fpDrop(p)
	elseif action == "fpAnswer" then
		if type(data) ~= "table" then
			return
		end
		local from = Players:GetPlayerByUserId(tonumber(data.from) or 0)
		local c = from and fpPending[from]
		if not from or not c or c.target ~= p then
			return
		end
		fpPending[from] = nil
		if data.accept ~= true then
			fpCool[from] = fpCool[from] or {}
			fpCool[from][p] = os.clock() + DECLINE_COOLDOWN
			send(
				from,
				"fpEnded",
				{ why = string.upper(p.DisplayName) .. (if data.busy then " IS IN A SONG" else " SAID NO") }
			)
			return
		end
		if fpBusy(from) or fpBusy(p) or from.Parent ~= Players then
			send(p, "fpGone", { from = from.UserId })
			return
		end
		for q, other in table.clone(fpPending) do
			if other.target == p or other.target == from or q == p then
				fpDrop(q, "THEY'RE IN ANOTHER MATCH")
			end
		end
		fpStart(from, p)
	elseif action == "fpPick" then
		local r = fpRooms[p]
		local pick = cleanPick(data)
		if not r or r.done or not pick then
			return
		end
		r.picks[p] = pick
		local other = r.players[1] == p and r.players[2] or r.players[1]
		send(other, "fpPickState", { picked = true })
		if r.picks[r.players[1]] and r.picks[r.players[2]] then
			fpFinish(r)
		end
	elseif action == "fpLeave" then
		fpEnd(p, string.upper(p.DisplayName) .. " LEFT")
	end
end

local RELAY_ACTIONS = { hit = true, miss = true, drop = true, ghost = true, score = true }
local MAX_RELAY_PER_POLL = 40 * Config.QUEUE_POLL_SECONDS

event.OnServerEvent:Connect(function(p: Player, action: any, data: any)
	if type(action) ~= "string" then
		return
	end
	if action == "loadout" then
		loadouts[p] = Config.cleanLoadout(data)
	elseif action == "quick" then
		if type(data) == "table" then
			loadouts[p] = Config.cleanLoadout(data)
		end
		quickMatch(p)
	elseif action == "lobby" then
		inLobby[p] = if type(data) == "table" and data.on == true then true else nil
		if not inLobby[p] then
			endPick(p, string.upper(p.DisplayName) .. " LEFT")
			dropChallenge(p)
			for q, c in table.clone(pending) do
				if c.target == p then
					dropChallenge(q, "THEY LEFT THE MULTIPLAYER SCREEN")
				end
			end
		end
		sendLobby()
	elseif string.sub(action, 1, 2) == "fp" then
		fpAction(p, action, data)
	elseif action == "leaderboard" then
		local key = if type(data) == "table" and (data.key == "streak" or data.key == "score") then data.key else "wins"
		task.spawn(function()
			local rows = Leaderboard.top(key)
			send(p, "leaderboard", { key = key, rows = rows, me = Leaderboard.statsOf(p) })
		end)
	elseif action == "pick" or action == "pickReady" then
		local r = rooms[p]
		if not r or r.done then
			return
		end
		if type(data) == "table" and type(data.loadout) == "table" then
			loadouts[p] = Config.cleanLoadout(data.loadout)
		end
		if action == "pickReady" then
			r.ready[p] = true
		end
		local other = roomOther(r, p)
		if other then
			local l = loadouts[p] or {}
			send(other, "pickState", { song = l.song, ready = r.ready[p] == true })
		end
		if r.ready[r.players[1]] and r.ready[r.players[2]] then
			finishPick(r)
		end
	elseif action == "pickLeave" then
		endPick(p, string.upper(p.DisplayName) .. " LEFT")
	elseif action == "challenge" then
		challenge(p, data)
	elseif action == "challengeAnswer" then
		answer(p, data)
	elseif action == "cancel" then
		dropChallenge(p)
		local w = waiting[p]
		if w and w.claimedBy then
			expected[w.claimedBy] = nil
		end
		stopWaiting(p)
		send(p, "status", { text = "" })
	elseif RELAY_ACTIONS[action] then
		local m = matches[p]
		local other = m and otherIn(m, p)
		if not other or type(data) ~= "table" then
			return
		end
		local used = (relayBudget[p] or 0) + 1
		relayBudget[p] = used
		if used > MAX_RELAY_PER_POLL then
			return
		end
		-- only numbers and a short rating go on
		local out = {
			t = tonumber(data.t),
			d = tonumber(data.d),
			r = if type(data.r) == "string" then string.sub(data.r, 1, 8) else nil,
			score = tonumber(data.score),
			misses = tonumber(data.misses),
			accuracy = tonumber(data.accuracy),
			combo = tonumber(data.combo),
		}
		send(other, "remote", { kind = action, data = out })
	elseif action == "ready" then
		local m = matches[p]
		if not m or m.started then
			return
		end
		m.ready[p] = true
		local all = true
		for _, q in m.players do
			if not m.ready[q] and q.Parent == Players then
				all = false
			end
		end
		if all then
			startCountdown(m)
		end
	elseif action == "finish" then
		local m = matches[p]
		if not m or type(data) ~= "table" then
			return
		end
		m.finished[p] = {
			score = tonumber(data.score) or 0,
			misses = tonumber(data.misses) or 0,
			accuracy = tonumber(data.accuracy) or 0,
		}
		local all = true
		for _, q in m.players do
			if not m.finished[q] and q.Parent == Players then
				all = false
			end
		end
		if all then
			endMatch(m, "finished")
		else
			-- don't wait forever on the other one
			task.delay(15, function()
				endMatch(m, "finished")
			end)
		end
	elseif action == "leave" then
		local m = matches[p]
		if m then
			local other = otherIn(m, p)
			matches[p] = nil
			if other then
				send(other, "opponentLeft")
				endMatch(m, "left")
			end
		end
	end
end)

Players.PlayerAdded:Connect(function(p: Player)
	-- arrived by teleport for a match with someone waiting here
	local data = p:GetJoinData()
	local tp = data and data.TeleportData
	if type(tp) == "table" then
		if tp.loadout then
			loadouts[p] = Config.cleanLoadout(tp.loadout)
		end
		local withId = tonumber(tp.versusWith)
		if withId then
			local deadline = os.clock() + 20
			task.spawn(function()
				-- wait for the client to be listening
				task.wait(2)
				while p.Parent == Players and os.clock() < deadline do
					for q, w in waiting do
						if q.UserId == withId and (w.claimedBy == nil or w.claimedBy == p.UserId) then
							expected[p.UserId] = nil
							startMatch(q, p)
							return
						end
					end
					task.wait(0.5)
				end
				if p.Parent == Players and not matches[p] then
					send(p, "status", { text = "OPPONENT LEFT, LOOKING AGAIN" })
					quickMatch(p)
				end
			end)
		end
	end
end)

Players.PlayerRemoving:Connect(function(p: Player)
	endPick(p, string.upper(p.DisplayName) .. " LEFT THE GAME")
	fpEnd(p, string.upper(p.DisplayName) .. " LEFT THE GAME")
	fpDrop(p)
	for q, c in table.clone(fpPending) do
		if c.target == p then
			fpDrop(q, "THEY LEFT THE GAME")
		end
	end
	fpCool[p] = nil
	dropChallenge(p)
	for q, c in table.clone(pending) do
		if c.target == p then
			dropChallenge(q, "THEY LEFT THE GAME")
		end
	end
	inLobby[p] = nil
	coolUntil[p] = nil
	stopWaiting(p)
	loadouts[p] = nil
	relayBudget[p] = nil
	local m = matches[p]
	if m then
		matches[p] = nil
		local other = otherIn(m, p)
		if other then
			send(other, "opponentLeft")
			endMatch(m, "left")
		end
	end
end)

game:BindToClose(function()
	for _, w in waiting do
		leaveQueue(w)
	end
	task.wait(1)
end)
