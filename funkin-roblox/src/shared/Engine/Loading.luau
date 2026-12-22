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
local MIN_TIME = 0.5 -- LoadingState.MIN_TIME: the screen shows for at least this long
local GIVE_UP_AFTER = 90 -- seconds; whatever hasn't answered by then counts as failed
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

	-- fetch in small batches; sounds go in as Sound objects so they load as sounds
	task.spawn(function()
		local i = 1
		while i <= #items and not self.finished do
			local batch = {}
			local temp = {}
			for j = i, math.min(i + BATCH - 1, #items) do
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
			local answered = {}
			local ok, err = pcall(function()
				ContentProvider:PreloadAsync(batch, function(contentId: string, status: Enum.AssetFetchStatus)
					answered[contentId] = true
					if status ~= Enum.AssetFetchStatus.Success then
						local name = Assets.nameOf(contentId)
						table.insert(
							self.failed,
							(if name then name .. ", " else "") .. contentId .. " (" .. status.Name .. ")"
						)
					end
				end)
			end)
			if not ok then
				warn("[Funkin] Loading: PreloadAsync stopped: " .. tostring(err))
			end
			for j = i, math.min(i + BATCH - 1, #items) do
				local id = items[j].id
				if not answered[id] and not ok then
					table.insert(
						self.failed,
						(if Assets.nameOf(id) then Assets.nameOf(id) .. ", " else "") .. id .. " (no answer)"
					)
				end
			end
			for _, inst in temp do
				inst:Destroy()
			end
			self.done = math.min(self.total, i + BATCH - 1)
			i += BATCH
		end
		self.done = self.total
	end)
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

	local allDone = self.done >= self.total
	if not allDone and self.elapsed >= GIVE_UP_AFTER then
		table.insert(self.failed, (self.total - self.done) .. " more that never answered")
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
