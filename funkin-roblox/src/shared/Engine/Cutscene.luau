--!nonstrict
-- Cutscene: plays one of the mod's videos as a run of pictures (tools/build_cutscenes.py cuts them up).
--
-- Two sets of pictures can exist for each video: the light set (15 frames a second, small) and the
-- high quality set (every frame, as big as Roblox shows a picture). Options > HQ Cutscenes picks the
-- high quality set when all of its pictures are uploaded; otherwise the light set plays. With neither
-- uploaded, Cutscene.new gives back nil and the game carries on without the video.
--
-- The picture fills the screen like PVE_VideoModule's video (scaled to fit, 10 px wider, centered) over a
-- black sheet. The next few pictures are already on screen under that sheet, so Roblox has loaded them
-- by the time they show.
--
--   local c = Cutscene.new(layer, "and roll", zIndex)
--   c:setTime(seconds)   -- every frame, from the song's position or a clock
--   c.finished           -- true once the time is past the last frame
--   c:destroy()

local Funkin = script.Parent.Parent
local AssetIds = require(Funkin.AssetIds)
local Canvas = require(script.Parent.Canvas)
local Preferences = require(script.Parent.Preferences)
local Assets = require(script.Parent.Assets)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local AHEAD_SECONDS = 3 -- how far ahead pictures are kept loading

local okData, Cutscenes = pcall(function()
	return require(Funkin.Data.Cutscenes)
end)
if not okData then
	Cutscenes = {}
end

local ContentProvider = nil
pcall(function()
	ContentProvider = game:GetService("ContentProvider")
end)

local Cutscene = {}
Cutscene.__index = Cutscene

local function idOf(key: string): string?
	local id = AssetIds.Images[key]
	if type(id) == "string" and string.match(id, "%d+") and not string.match(id, "^rbxassetid://0$") then
		return id
	end
	return nil
end

-- the picture IDs of a set, or nil when any picture of it isn't uploaded
local function setIds(set: any): { string }?
	if not set then
		return nil
	end
	local per = set.cols * set.rows
	local ids = {}
	for i = 1, math.ceil(set.frames / per) do
		local id = idOf(set.prefix .. "_" .. i)
		if not id then
			return nil
		end
		ids[i] = id
	end
	return ids
end

-- picks the set Cutscene.new will play: the full quality one when the setting is on and it's all uploaded
local function chooseSet(d: any): (any?, { string }?)
	if Preferences.hqCutscenes then
		local ids = setIds(d.hq)
		if ids then
			return d.hq, ids
		end
	end
	local ids = setIds(d.light)
	if ids then
		return d.light, ids
	end
	return nil, nil
end

-- asks for every picture (and the sound) of a video, so the song's loading screen fetches them all
-- before the song starts, instead of the video showing black while its pictures arrive
function Cutscene.prefetch(name: string)
	local d = Cutscenes[name]
	if not d then
		return
	end
	local set = chooseSet(d)
	if set then
		local per = set.cols * set.rows
		for i = 1, math.ceil(set.frames / per) do
			Assets.imageIdCold(set.prefix .. "_" .. i)
		end
	end
	if d.sound then
		Assets.prefetchSound(d.sound)
	end
end

function Cutscene.exists(name: string): boolean
	return Cutscenes[name] ~= nil
end

-- the video's length in seconds (0 when it isn't known)
function Cutscene.duration(name: string): number
	local d = Cutscenes[name]
	return if d then d.duration else 0
end

-- the video's own sound, when it has one (an AssetIds sound key)
function Cutscene.soundOf(name: string): string?
	local d = Cutscenes[name]
	return d and d.sound
end

function Cutscene.new(layer: Instance, name: string, zIndex: number?): any?
	local d = Cutscenes[name]
	if not d then
		return nil
	end
	local set, ids = nil, nil
	if Preferences.hqCutscenes then
		ids = setIds(d.hq)
		set = if ids then d.hq else nil
	end
	if not set then
		ids = setIds(d.light)
		set = if ids then d.light else nil
	end
	if not set then
		return nil
	end
	local self = setmetatable({}, Cutscene)
	self.name = name
	self.set = set
	self.ids = ids
	self.per = set.cols * set.rows
	self.frame = -1
	self.sheet = 0
	self.finished = false
	self.duration = set.frames / set.fps

	local z = zIndex or 1
	local root = Instance.new("Frame")
	root.Name = "Cutscene_" .. name
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = z
	root.Parent = layer
	self.root = root

	-- where the picture goes: scaled to fit the screen, 10 px wider, in the middle
	local scale = math.min(GAME_W / set.fw, GAME_H / set.fh)
	local w, h = set.fw * scale + 10, set.fh * scale
	local x, y = (GAME_W - w) / 2, (GAME_H - h) / 2
	local function label(name2: string, zi: number): ImageLabel
		local l = Instance.new("ImageLabel")
		l.Name = name2
		l.BackgroundTransparency = 1
		l.BorderSizePixel = 0
		l.ScaleType = Enum.ScaleType.Stretch
		l.Position = UDim2.fromScale(x / GAME_W, y / GAME_H)
		l.Size = UDim2.fromScale(w / GAME_W, h / GAME_H)
		l.ImageRectSize = Vector2.new(set.fw, set.fh)
		l.ImageRectOffset = Vector2.new(0, 0)
		l.ImageTransparency = 0
		l.ZIndex = zi
		l.Parent = root
		return l
	end
	-- pictures that will show soon, under the black sheet
	self.waiting = {}
	local sheets = #ids
	local ahead = math.max(1, math.ceil(AHEAD_SECONDS * set.fps / self.per))
	self.ahead = math.min(ahead, sheets)
	for i = 1, self.ahead do
		-- too faint to see, but drawn, so Roblox has the picture ready when it shows
		self.waiting[i] = label("Next", z)
		self.waiting[i].ImageTransparency = 0.99
	end
	local black = Instance.new("Frame")
	black.Name = "Black"
	black.BorderSizePixel = 0
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.Size = UDim2.fromScale(1, 1)
	black.ZIndex = z + 1
	black.Parent = root
	self.black = black
	self.picture = label("Picture", z + 2)
	self:queue(1)
	return self
end

-- puts the pictures from `first` on in the waiting labels (and asks Roblox for them)
function Cutscene:queue(first: number)
	local list = {}
	for i, l in self.waiting do
		local id = self.ids[first + i - 1]
		l.Image = id or ""
		l.Visible = id ~= nil
		if id then
			table.insert(list, id)
		end
	end
	if ContentProvider and #list > 0 then
		task.spawn(function()
			pcall(ContentProvider.PreloadAsync, ContentProvider, list)
		end)
	end
end

-- shows the frame for `t` seconds into the video
function Cutscene:setTime(t: number)
	local set = self.set
	local frame = math.floor(math.max(t, 0) * set.fps + 1e-6)
	if frame >= set.frames then
		self.finished = true
		frame = set.frames - 1
	end
	if frame == self.frame then
		return
	end
	self.frame = frame
	local sheet = frame // self.per + 1
	local inSheet = frame % self.per
	if sheet ~= self.sheet then
		self.sheet = sheet
		self.picture.Image = self.ids[sheet] or ""
		-- keep the next pictures loading (moved along a few at a time, not every sheet)
		if self.queuedFrom == nil or sheet >= self.queuedFrom + math.max(1, self.ahead // 2) then
			self.queuedFrom = sheet + 1
			self:queue(sheet + 1)
		end
	end
	self.picture.ImageRectOffset = Vector2.new((inSheet % set.cols) * set.fw, (inSheet // set.cols) * set.fh)
end

-- hidden, the waiting pictures still draw (too faint to see), so a video made a few seconds
-- early has its first pictures ready the moment it shows
function Cutscene:setVisible(on: boolean)
	self.picture.Visible = on
	self.black.Visible = on
end

function Cutscene:setAlpha(a: number)
	self.picture.ImageTransparency = 1 - a
	self.black.BackgroundTransparency = 1 - a
end

function Cutscene:destroy()
	if self.root then
		self.root:Destroy()
		self.root = nil
	end
end

return Cutscene
