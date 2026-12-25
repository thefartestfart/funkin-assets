--!strict
-- Loading screen: fetches every picture and sound a screen asked for before it starts,
-- with Funkin's own loading look (funkin.ui.transition.LoadingState: the "funkay" picture
-- on a lime background and a pink bar along the bottom).
--
-- The StateManager opens one after a screen is built whenever that screen asked for
-- pictures or sounds that haven't been fetched yet. Anything that fails to load is
-- listed once in the Output window and on the screen for a moment; the game then goes on
-- without it instead of waiting forever.

local ContentProvider = game:GetService("ContentProvider")

local Assets = require(script.Parent.Assets)
local BitmapText = require(script.Parent.BitmapText)
local Canvas = require(script.Parent.Canvas)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local BG_COLOR = Color3.fromRGB(0xca, 0xff, 0x4d)
local BAR_COLOR = Color3.fromRGB(0xff, 0x16, 0xd2)
local BATCH = 12 -- assets per PreloadAsync call, so the bar moves smoothly
local WORKERS = 6 -- batches fetched at the same time
local MIN_TIME = 0.5 -- LoadingState.MIN_TIME: the screen shows for at least this long
-- The screen waits while things keep arriving, however slow the connection is. It only goes on
-- when nothing has answered for STALL_AFTER seconds (what's left is then most likely a file
-- Roblox won't give, like one still in review), or after GIVE_UP_AFTER in all.
local STALL_AFTER = 20
local GIVE_UP_AFTER = 240
local SHOW_FAILURES_FOR = 3

local Loading = {}
Loading.__index = Loading

-- Draw the funkay picture's tiles, scaled to the screen's height and centred
local function drawFunkay(parent: Frame)
	local data = Assets.getImage("funkay")
	if not data then
		return
	end
	local k = GAME_H / data.height
	local left = (GAME_W - data.width * k) / 2
	for _, tile in data.tiles do
		local img = Instance.new("ImageLabel")
		img.Name = "Funkay"
		img.BackgroundTransparency = 1
		img.BorderSizePixel = 0
		img.Image = Assets.imageIdCold(tile.key) or ""
		img.Position = UDim2.fromScale((left + tile.x * k) / GAME_W, (tile.y * k) / GAME_H)
		img.Size = UDim2.fromScale(tile.w * k / GAME_W, tile.h * k / GAME_H)
		img.ZIndex = 2
		img.Parent = parent
	end
end

-- items: { { id, kind } } from Assets.takeWanted(). onDone(failed) runs once everything answered.
function Loading.new(screen: Instance, items: { { id: string, kind: string } }, onDone: (failed: { string }) -> ())
	local self = setmetatable({}, Loading) :: any
	self.total = #items
	self.done = 0
	self.failed = {} :: { string }
	self.elapsed = 0
	self.startedAt = os.clock()
	self.finished = false
	self.closing = -1
	self.onDone = onDone
	self.barWidth = 0

	local root = Instance.new("Frame")
	root.Name = "Loading"
	root.BackgroundColor3 = BG_COLOR
	root.BorderSizePixel = 0
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = 9000
	root.Parent = screen
	self.root = root

	-- the funkay picture first (it may need fetching itself)
	local first = Assets.getImage("funkay")
	if first then
		local ids = {}
		for _, tile in first.tiles do
			local id = Assets.imageIdCold(tile.key)
			if id then
				table.insert(ids, id)
			end
		end
		task.spawn(function()
			pcall(ContentProvider.PreloadAsync, ContentProvider, ids)
		end)
	end
	drawFunkay(root)

	local bar = Instance.new("Frame")
	bar.Name = "LoadBar"
	bar.BackgroundColor3 = BAR_COLOR
	bar.BorderSizePixel = 0
	bar.Position = UDim2.fromScale(0, (GAME_H - 20) / GAME_H)
	bar.Size = UDim2.fromScale(0, 10 / GAME_H)
	bar.ZIndex = 3
	bar.Parent = root
	self.bar = bar

	-- fetch in small batches, several at once (one at a time, a song with many pictures took longer
	-- than the time limit and the rest were counted as never answered). Sounds go in as Sound
	-- objects so they load as sounds.
	-- What fails is tried again, twice, a moment later (a slow or dropped connection often answers
	-- the second time); only what still fails then is listed, and it is forgotten as fetched, so the
	-- next screen that wants it (or Reload Song in the pause menu) tries it again.
	local kindOf: { [string]: string } = {}
	for _, it in items do
		kindOf[it.id] = it.kind
	end
	local failedNow: { [string]: string } = {} -- id -> status name, this round
	local round = 0
	local nextIndex = 1
	local running = 0
	local startRound: () -> ()
	local function worker()
		running += 1
		while not self.finished do
			local i = nextIndex
			if i > #items then
				break
			end
			local last = math.min(i + BATCH - 1, #items)
			nextIndex = last + 1
			local batch = {}
			local temp = {}
			for j = i, last do
				local item = items[j]
				if item.kind == "sound" then
					local snd = Instance.new("Sound")
					snd.SoundId = item.id
					table.insert(batch, snd)
					table.insert(temp, snd)
				else
					-- pictures go in as ImageLabels too: as bare "rbxassetid://" strings, approved
					-- pictures that show fine in the game were answered with Failure
					local img = Instance.new("ImageLabel")
					img.Image = item.id
					table.insert(batch, img)
					table.insert(temp, img)
				end
			end
			local ok, err = pcall(function()
				ContentProvider:PreloadAsync(batch, function(contentId: string, status: Enum.AssetFetchStatus)
					self.lastAnswer = os.clock()
					if status ~= Enum.AssetFetchStatus.Success then
						failedNow[contentId] = status.Name
					end
				end)
			end)
			if not ok then
				warn("[Funkin] Loading: PreloadAsync stopped: " .. tostring(err))
			end
			for _, inst in temp do
				inst:Destroy()
			end
			if round == 0 then
				self.done = math.min(self.total, self.done + (last - i + 1))
			end
			self.lastAnswer = os.clock()
		end
		running -= 1
		if running == 0 and not self.finished then
			local again = {}
			for id in failedNow do
				table.insert(again, { id = id, kind = kindOf[id] or "image" })
			end
			if #again > 0 and round < 2 then
				-- try what failed once more, after a short wait
				round += 1
				items = again
				nextIndex = 1
				failedNow = {}
				task.delay(1, startRound)
				return
			end
			for id, why in failedNow do
				local name = Assets.nameOf(id)
				table.insert(self.failed, (if name then name .. ", " else "") .. id .. " (" .. why .. ")")
				Assets.forgetFetched(id)
			end
			self.done = self.total
			self.settled = true
		end
	end
	startRound = function()
		if self.finished then
			return
		end
		for _ = 1, math.min(WORKERS, math.max(1, math.ceil(#items / BATCH))) do
			task.spawn(worker)
		end
	end
	startRound()
	return self
end

function Loading:update(dt: number)
	if self.closing >= 0 then
		self.closing += dt
		if self.closing >= SHOW_FAILURES_FOR then
			self:_finish()
		end
		return
	end
	self.elapsed += dt
	local target = if self.total > 0 then self.done / self.total else 1
	-- the bar eases toward the target like LoadingState's lerp
	self.barWidth += (GAME_W * target - self.barWidth) * math.min(1, 0.2 * dt * 60)
	self.bar.Size = UDim2.fromScale(self.barWidth / GAME_W, 10 / GAME_H)

	local allDone = self.settled == true
	local quiet = os.clock() - (self.lastAnswer or self.startedAt or os.clock())
	if not allDone and (quiet >= STALL_AFTER or self.elapsed >= GIVE_UP_AFTER) then
		-- nothing failed: Roblox is only slow to answer. Go on, and the rest keeps loading by itself
		-- (each picture and sound shows once it has arrived), so it's not listed as a failure
		print(string.format("[Funkin] Loading: going on while %d more keep loading", self.total - self.done))
		allDone = true
	end
	if allDone and self.elapsed >= MIN_TIME then
		if #self.failed > 0 then
			-- say what failed, on screen and in the Output window, then go on
			for _, f in self.failed do
				warn("[Funkin] Failed to load " .. f)
			end
			local text = BitmapText.label("vcr-bmp")
			text.Name = "Failed"
			text.TextSize = 16
			text.Outline = 1
			text.TextColor3 = Color3.new(1, 1, 1)
			local lines = { #self.failed .. " asset(s) failed to load:" }
			for n = 1, math.min(8, #self.failed) do
				table.insert(lines, self.failed[n])
			end
			if #self.failed > 8 then
				table.insert(lines, "(the rest are in the Output window)")
			end
			text.Text = table.concat(lines, "\n")
			text.Position = UDim2.fromScale(0.02, 0.03)
			text.ZIndex = 5
			text.Parent = self.root
			self.closing = 0
		else
			self:_finish()
		end
	end
end

function Loading:_finish()
	if self.finished then
		return
	end
	self.finished = true
	self.root:Destroy()
	self.onDone(self.failed)
end

function Loading:destroy()
	self.finished = true
	self.root:Destroy()
end

-- Opens a loading screen if anything asked for hasn't been fetched yet; otherwise returns nil.
function Loading.maybe(screen: Instance, onDone: (failed: { string }) -> ()): any
	local items = Assets.takeWanted()
	if #items == 0 then
		return nil
	end
	return Loading.new(screen, items, onDone)
end

return Loading
