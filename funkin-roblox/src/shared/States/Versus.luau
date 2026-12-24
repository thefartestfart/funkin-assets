--!strict
-- Versus lobby (1v1 multiplayer), built like Freeplay and out of Freeplay's own pieces: the
-- card on the left with its scrolling words, the backdrop sliding in on the right, the black
-- strip along the top, and one capsule for each choice, curving down the screen as in the
-- song list. Your character dances on the card where the DJ stands; your note skin and splash
-- show on the right. LEFT and RIGHT change the picked capsule's choice, ENTER picks it.
--
-- The background is only ever shown to the player who picked it; the character, note skin
-- and splash are what the other player sees of you.

local Funkin = script.Parent.Parent
local Engine = Funkin.Engine
local AtlasText = require(Engine.AtlasText)
local Assets = require(Engine.Assets)
local Audio = require(Engine.Audio)
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Controls = require(Engine.Controls)
local MobileControls = require(Engine.MobileControls)
local Sprite = require(Engine.Sprite)
local VersusConfig = require(Funkin.Versus.Config)
local Net = require(Funkin.Versus.Net)
local FreeplayFolder = script.Parent:FindFirstChild("Freeplay") :: Instance
local Parts = require(FreeplayFolder:FindFirstChild("Parts") :: ModuleScript) :: any
local SongMenuItem = require(FreeplayFolder:FindFirstChild("SongMenuItem") :: ModuleScript) :: any
local PlayFolder = script.Parent:FindFirstChild("Play") :: Instance
local Character = require(PlayFolder:FindFirstChild("Character") :: ModuleScript) :: any
local Strumline = require(PlayFolder:FindFirstChild("Strumline") :: ModuleScript) :: any
local Stage = require(PlayFolder:FindFirstChild("Stage") :: ModuleScript) :: any
local Camera = require(Engine.Camera)
local Placement = require(Funkin.Versus.Placement)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local Ease = Clock.Ease
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local CAMERA = { scrollX = 0, scrollY = 0, zoom = 1 }

-- where the dancing character stands on the card (feet), and the room it has
local PREVIEW_X, PREVIEW_FEET = 215, 700
-- every pick is drawn this tall (Sky (Anxious)'s size on the card), whatever its own size
-- what each pick's picture actually covers, as a share of its frame box (left, top, right, bottom),
-- measured from the drawn pixels (tools/versus_placement): some frames are mostly empty, which made
-- Senpai, Kapi and others come out small on the card
local PREVIEW_TRIM: { [string]: { number } } = {
	["boy"] = { 0.000, 0.080, 0.980, 1.000 },
	["pico-playable"] = { 0.100, 0.010, 0.880, 1.000 },
	["girl"] = { -0.000, 0.050, 1.000, 1.000 },
	["dad"] = { -0.000, 0.000, 0.880, 1.000 },
	["senpai"] = { 0.250, 0.200, 0.780, 0.900 },
	["spirit"] = { 0.300, 0.090, 0.680, 0.900 },
	["darnell"] = { 0.010, 0.010, 0.910, 1.000 },
	["dpz_kapi"] = { 0.140, 0.290, 0.880, 0.950 },
	["sky"] = { 0.030, 0.020, 0.960, 1.000 },
	["boy-pixel"] = { 0.020, 0.230, 0.830, 1.000 },
	["boy-car"] = { 0.030, 0.070, 1.000, 1.000 },
	["pico"] = { 0.100, 0.010, 0.880, 1.000 },
	["pico-christmas"] = { 0.070, 0.020, 0.990, 1.000 },
	["pico-pixel"] = { 0.180, 0.150, 0.610, 0.940 },
	["senpai-angry"] = { 0.250, 0.210, 0.780, 0.900 },
	["pico-whitty"] = { 0.100, 0.010, 0.880, 1.000 },
	["dpz_kapi-angry"] = { 0.140, 0.290, 0.880, 0.950 },
	["dpz_kapi-new"] = { 0.150, 0.270, 0.870, 0.970 },
	["dpz_kapi_gnw"] = { 0.290, 0.180, 0.670, 0.480 },
	["skyanxious"] = { 0.030, 0.020, 0.960, 1.000 },
	["skymanifest"] = { 0.020, 0.000, 0.950, 1.000 },
	["skymanifest-wet"] = { 0.020, 0.000, 0.950, 1.000 },
	["BFrerunEXE"] = { 0.200, 0.280, 0.790, 0.970 },
	["ct"] = { 0.000, 0.250, 0.780, 0.990 },
	["piracy-sonic"] = { 0.070, 0.030, 0.970, 0.980 },
	["neseggman"] = { 0.140, 0.080, 0.860, 0.730 },
	["sunshinetails"] = { 0.090, 0.000, 0.980, 1.000 },
	["sunshineeggman"] = { 0.230, 0.230, 0.740, 0.990 },
	["zalgosonic"] = { 0.070, 0.000, 0.930, 1.000 },
	["fakerzalgotails"] = { 0.000, 0.000, 0.950, 1.000 },
	["bfexe"] = { 0.020, 0.030, 0.910, 0.960 },
	["boy-sh"] = { 0.000, 0.000, 0.820, 1.000 },
	["sunshineExe"] = { 0.040, 0.010, 0.980, 0.980 },
	["garcello"] = { 0.540, 0.030, 0.960, 0.940 },
	["garcellotired"] = { 0.540, 0.030, 0.960, 0.940 },
	["garcelloghosty"] = { 0.340, 0.060, 0.810, 0.970 },
	["lordx"] = { 0.060, 0.030, 0.970, 0.950 },
	["xterion"] = { 0.050, 0.030, 0.930, 0.970 },
	["tailsdoll"] = { 0.220, 0.120, 0.820, 0.810 },
	["Furnace"] = { 0.360, 0.130, 0.860, 0.850 },
	["Needlemouse"] = { 0.040, 0.010, 0.990, 1.000 },
	["fatal-sonic"] = { 0.260, 0.380, 0.780, 0.920 },
	["xenofinal"] = { 0.020, 0.010, 0.960, 0.930 },
	["sunky-og"] = { 0.260, 0.220, 0.770, 0.800 },
	["garcellodead"] = { 0.330, 0.060, 0.810, 0.970 },
	["bfsaturn"] = { 0.150, 0.040, 0.850, 0.970 },
	["boy-encore"] = { -0.000, 0.030, 0.540, 0.960 },
	["boy-fatal"] = { 0.220, 0.350, 0.830, 0.950 },
	["boy-needle"] = { 0.050, 0.010, 0.980, 0.980 },
	["boy-candy"] = { 0.000, 0.080, 0.980, 1.000 },
}
local PREVIEW_H = 430
-- the room a pick may take: from the left edge to short of the note receptors, and the screen's top
local PREVIEW_LEFT, PREVIEW_RIGHT, PREVIEW_TOP = 8, 690, 12
-- the user's picks that stand bigger than the rest (still fitted inside that room)
local PREVIEW_BIG: { [string]: number } = {
	sonicexe = 1.3, -- exe
	exeCHRISTMAS = 1.3, -- exe (Christmas)
	["sonic-beast"] = 1.35, -- Xenophanes (Triple Trouble)
	xenofinal = 1.35, -- Xenophanes (Final Escape)
	["fatal-sonic"] = 1.15, -- Fatal Error, a bit big
	trickyH = 1.6, -- Tricky (Hellclown), the biggest
	beastzalgosonic2 = 1.35, -- Beast Zalgo (Phase 2)
}
-- where the note skin's receptors go (left end), on the backdrop
local STRUM_X, STRUM_Y = 790, 500
-- the background preview fills the right side, where Freeplay's backdrop goes: its left edge slants
-- like the backdrop's (x 388 at the top to 514 at the bottom), and it fades in over that edge
local BG_LEFT, BG_SLANT = 388, 126
local BG_ZOOM = 0.8 -- a little wider than in a song, so the background reads as a whole (its edges are kept out below)
local STAGE_TINT = Color3.fromRGB(215, 215, 215) -- a touch darker, so the arrows and words on it read well

-- the picks stay picked while the game is open
local saved: { [string]: string } = table.clone(VersusConfig.DEFAULT_LOADOUT)

local ROWS = {
	{ id = "quick", text = "Quick Match", label = "FIND SOMEONE" },
	{ id = "cpu", text = "Vs CPU", label = "PRACTICE" },
	{ id = "character", label = "CHARACTER", list = VersusConfig.CHARACTERS },
	{ id = "cpuCharacter", label = "CPU CHARACTER", list = VersusConfig.CPU_CHARACTERS },
	{ id = "stage", label = "BACKGROUND", list = VersusConfig.STAGES },
	{ id = "noteskin", label = "NOTE SKIN", list = VersusConfig.NOTESKINS },
	{ id = "splash", label = "NOTE SPLASH", list = VersusConfig.SPLASHES },
	{ id = "song", label = "SONG", list = VersusConfig.SONGS },
	{ id = "difficulty", label = "DIFFICULTY", list = VersusConfig.difficultyList(VersusConfig.DEFAULT_LOADOUT.song) },
}

-- the opponent of a song's chart, for the song capsule's little picture
local songIcons: { [string]: string } = {}
local function findOpponent(t: any, depth: number): string?
	if type(t) ~= "table" or depth > 6 then
		return nil
	end
	if type(t.opponent) == "string" then
		return t.opponent
	end
	for _, v in t do
		local found = findOpponent(v, depth + 1)
		if found then
			return found
		end
	end
	return nil
end
local function songIcon(songId: string): string
	if songIcons[songId] == nil then
		local ok, data = pcall(Assets.getData, "Songs/" .. songId)
		songIcons[songId] = (ok and findOpponent(data, 0)) or ""
	end
	return songIcons[songId]
end

local Versus = {}
Versus.__index = Versus

function Versus.new(manager, args: any?)
	local self = setmetatable({}, Versus) :: any
	self.manager = manager
	self.args = args or {}
	if self.args.loadout then
		saved = VersusConfig.cleanLoadout(self.args.loadout)
	end
	self.loadout = saved
	self.curSelected = 0
	self.clock = Clock.new()
	self.mode = "intro" -- "intro", "menu", "confirm", "searching", "found"
	self.handles = {} :: { () -> () }
	self.time = 0
	self.splashTimer = 0
	self.danceTimer = 0
	self.z = 0
	self.capsules = {} :: { any }
	self.camera = CAMERA
	self.styleData = Assets.getData("FreeplayStyles/boy") or {}
	return self
end

-- the pieces borrowed from Freeplay ask for these
function Versus:nextZ(): number
	self.z += 1
	return self.z
end

local function textObject(parent: Instance, name: string, text: string, size: number, font: string, zIndex: number)
	local label = Parts.makeLabel(parent, font, size, WHITE, zIndex)
	label.Name = name
	label.Text = text
	label.AutomaticSize = Enum.AutomaticSize.XY
	local obj = {
		label = label,
		x = 0,
		y = 0,
		visible = true,
		alpha = 1,
		centerWidth = nil :: number?,
		rightAlignWidth = nil :: number?,
	}
	function obj.render(o, _cam)
		label.Visible = o.visible and o.alpha > 0
		label.TextTransparency = 1 - o.alpha
		label.Position = UDim2.fromScale(o.x / GAME_W, o.y / GAME_H)
		local boxW = o.centerWidth or o.rightAlignWidth
		if boxW then
			label.AutomaticSize = Enum.AutomaticSize.None
			label.TextXAlignment = if o.centerWidth then Enum.TextXAlignment.Center else Enum.TextXAlignment.Right
			label.Size = UDim2.fromScale(boxW / GAME_W, (size * 1.2) / GAME_H)
		end
	end
	function obj.destroy(_o)
		label:Destroy()
	end
	return obj
end

local function layerFrame(parent: Instance, name: string, z: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.Size = UDim2.fromScale(1, 1)
	f.ZIndex = z
	f.Parent = parent
	return f
end

function Versus:create(layer: Frame)
	self.layer = layer
	local clock = self.clock
	Audio.playMusic("freakyMenu", { looped = true })
	task.spawn(Net.connect)

	local root = layerFrame(layer, "Versus", 4000)
	self.root = root

	-- the card, with its words scrolling across
	local card = Parts.BoyCard.new(self, {
		freeplayDJ = {
			text1 = "VERSUS",
			text2 = "ONE ON ONE WITH ANYONE IN ANY SERVER",
			text3 = "QUICK MATCH",
		},
	})
	self.backingCard = card
	local style = self.styleData
	local bgPath = style.bgAsset or "freeplay/freeplayBGweek1-boy"
	self.backingImage = Sprite.image(root, bgPath, Color3.fromRGB(0x2A, 0x2A, 0x4A), Vector2.new(821, 720))
	card:create()
	-- the moving words run across the whole card, like Freeplay's; the background preview, drawn over
	-- the card, covers them on the right


	-- the backdrop, and its black copy that slides in first
	local backingImage = self.backingImage
	backingImage.x = card.pinkBack.width * 0.74
	backingImage.visible = false
	backingImage:setGraphicSize(0, GAME_H + 1)
	backingImage:updateHitbox()
	local blackOverlay = Sprite.image(root, bgPath, BLACK, Vector2.new(821, 720))
	blackOverlay.color = BLACK
	blackOverlay.x = GAME_W
	blackOverlay:setGraphicSize(0, GAME_H + 1)
	blackOverlay:updateHitbox()
	blackOverlay.zIndex = self:nextZ()
	self.blackOverlay = blackOverlay
	backingImage.zIndex = self:nextZ()
	-- the background you picked takes the backdrop's place (the backdrop picture stays hidden)
	self:makeStagePanel(backingImage.zIndex)

	-- your character, where Freeplay's DJ stands; over the background preview, so a big or wide pick
	-- can reach into it instead of being cut off at its slanted edge
	self.charLayer = layerFrame(root, "CharacterPreview", self:nextZ())

	-- note skin and splash, on the backdrop
	self.strumLayer = layerFrame(root, "NotePreview", self:nextZ())
	local strumLabel = textObject(root, "NotePreviewLabel", "WHAT THEY SEE", 24, Parts.PIXEL_FONT, self:nextZ())
	strumLabel.label.Outline = 2
	strumLabel.label.OutlineColor = BLACK
	strumLabel.x, strumLabel.y = STRUM_X, STRUM_Y - 60
	strumLabel.centerWidth = 440
	strumLabel.visible = false
	self.strumLabel = strumLabel

	-- the capsules draw here, each above the one before
	self.capsuleZ = self:nextZ()
	self.z += 1000

	-- the arrows either side of the picked capsule's choice
	local function selector(flipped: boolean)
		local s = Sprite.atlas(
			root,
			style.selectorAsset or "freeplay/freeplaySelector",
			if flipped then ">" else "<",
			Vector2.new(40, 60)
		)
		s:addByPrefix("shine", "arrow pointer loop", 24, true)
		s:play("shine")
		s.flipX = flipped
		s.scaleX, s.scaleY = 0.7, 0.7
		s:updateHitbox()
		s.visible = false
		s.zIndex = self:nextZ()
		return s
	end
	self.selLeft = selector(false)
	self.selRight = selector(true)

	-- the black strip along the top, MULTIPLAYER on the left
	local overhang = Parts.box(root, "Overhang", GAME_W, 164, BLACK)
	overhang.y = -164
	overhang.zIndex = self:nextZ()
	self.overhang = overhang
	self.titleBg = Parts.box(root, "TitleBg", 1, 1, BLACK)
	self.titleBg.zIndex = self:nextZ()
	self.titleBg.visible = false
	local title = textObject(root, "TitleText", "MULTIPLAYER", 48, Parts.VCR_FONT, self:nextZ())
	title.x, title.y = 8, 8
	title.visible = false
	title.label.Outline = 2
	title.label.OutlineColor = WHITE
	self.title = title
	local textW = Parts.measureText("MULTIPLAYER", 48, Parts.VCR_FONT)
	self.titleBg.width = math.floor(textW + 16 + 0.5)
	-- only as tall as the top strip (it ends at y = 64), so it doesn't hang over the card below
	self.titleBg.height = 64
	local corner = textObject(root, "CornerText", "1V1", 48, Parts.VCR_FONT, self:nextZ())
	corner.x, corner.y = 8, 8
	corner.rightAlignWidth = GAME_W - 16
	corner.visible = false
	self.corner = corner
	local hint = textObject(root, "HintText", "LEFT or RIGHT to change", 32, Parts.PIXEL_FONT, self:nextZ())
	hint.label.TextColor3 = Parts.rgb(0x5F5F5F)
	hint.label.Outline = 0
	hint.x, hint.y = -40, 18 - 100
	hint.centerWidth = GAME_W - 16
	self.hint = hint

	-- searching and found: a dark cover with the big words
	local dim = Parts.box(root, "SearchDim", GAME_W, GAME_H, BLACK)
	dim.alpha = 0.6
	dim.visible = false
	dim.zIndex = self:nextZ()
	self.dim = dim
	self.overlayZ = self:nextZ()
	local status = BitmapText.label("vcr-bmp")
	status.Name = "SearchStatus"
	status.Gutter = 0
	status.Outline = 2
	status.TextSize = 32
	status.TextColor3 = Color3.fromRGB(255, 230, 120)
	status.TextXAlignment = Enum.TextXAlignment.Center
	status.TextYAlignment = Enum.TextYAlignment.Center
	status.ZIndex = self:nextZ()
	status.Position = UDim2.fromScale(0.5, 0.62)
	status.Size = UDim2.fromScale(0, 0)
	status.Text = ""
	status.Parent = root
	self.status = status

	-- one capsule for each choice
	for i, row in ROWS do
		local item = SongMenuItem.new(self, self.capsuleZ + i)
		item.row = row
		item.index = i
		item:initPosition(GAME_W, 0)
		item.y = item:intendedY(i) + 10
		item.targetX = item.x
		item.capsule.alpha = 0.5
		-- no BPM or difficulty on these
		item.bpmText.visible = false
		item.difficultyText.visible = false
		for _, n in item.difficultyNumbers do
			n.visible = false
		end
		for _, n in item.bpmNumbers do
			n.visible = false
		end
		item.favIcon.visible = false
		item.weekText.Text = row.label
		item.weekVisible = true
		table.insert(self.capsules, item)
	end
	self:refreshValues()
	self:buildPreview()

	-- the intro: the strip drops, the backdrop slides in, then the capsules jump in
	clock:tweenProps(overhang, { y = -100 }, 0.3, Ease.quartOut)
	clock:tweenProps(blackOverlay, { x = backingImage.x }, 0.7, Ease.quintOut)
	clock:tweenProps(hint, { y = 18 }, 0.8, Ease.quartOut)
	for _, c in self.capsules do
		c:initJumpIn(0, false)
	end
	clock:wait(0.75, function()
		self:introDone()
	end)
	self:changeSelection(0, true)

	table.insert(
		self.handles,
		Net.on("status", function(d: any)
			if self.mode == "searching" and type(d) == "table" and type(d.text) == "string" and d.text ~= "" then
				self.statusText = d.text
			end
		end)
	)
	table.insert(
		self.handles,
		Net.on("match", function(d: any)
			self:onMatch(d)
		end)
	)

	-- came over from another server to play someone there: the server pairs us on arrival
	local arrived = self.args.arrived
	if arrived then
		if type(arrived) == "table" and arrived.loadout then
			saved = VersusConfig.cleanLoadout(arrived.loadout)
			self.loadout = saved
			self:refreshValues()
			self:buildPreview()
			self:buildStagePreview()
		end
		self:startSearching("JOINING YOUR OPPONENT", false)
	end
	self:render()
end

function Versus:introDone()
	if self.mode == "intro" then
		self.mode = "menu"
	end
	local clock = self.clock
	-- the background comes up out of the black, as Freeplay's backdrop does
	local panel = self.stagePanel
	panel.Visible = true
	clock:tween(0.6, 0, 1, Ease.expoOut, function(v)
		panel.GroupColor3 = BLACK:Lerp(STAGE_TINT, v)
	end, function()
		self.blackOverlay.visible = false
	end)
	self.backingCard:introDone()
	self.strumLabel.visible = true
	clock:wait(1 / 24, function()
		self.title.visible = true
		self.titleBg.visible = true
		self.corner.visible = true
		clock:wait(1.5 / 24, function()
			self.title.label.Outline = 0
		end)
	end)
	self:changeSelection(0, true)
end

------------------------------------------------------------------------
-- the choices
------------------------------------------------------------------------

function Versus:currentCapsule(): any
	return self.capsules[self.curSelected + 1]
end

-- a character's Freeplay pixel icon, or its health icon when it has none
-- every row's icon stands in the same spot left of its words, as big as ICON_SIZE across its
-- longest side, by the part of the picture that has paint in it (Data/IconBoxes), so pictures
-- with a lot of empty space around them don't sit off to one side or look smaller
local ICON_SIZE = 58
local iconBoxes: any = nil
local function fitIcon(item: any)
	local icon = item.pixelIcon
	if not item.iconValid or not icon then
		return
	end
	iconBoxes = iconBoxes or Assets.getData("IconBoxes") or {}
	local data = icon.data
	local box = data and iconBoxes[data.source]
	local x0, y0, x1, y1
	if box then
		x0, y0, x1, y1 = box[1], box[2], box[3], box[4]
		if icon.flipX then
			x0, x1 = box[5] - box[3], box[5] - box[1]
		end
	else
		local f = icon.curFrame
		local fw = if f then f.fw else (icon.frameWidth or 32)
		local fh = if f then f.fh else (icon.frameHeight or 32)
		x0, y0, x1, y1 = 0, 0, fw, fh
	end
	local k = ICON_SIZE / math.max(x1 - x0, y1 - y0, 1)
	local t = item.songText
	local cx = t.rx - 40 - ICON_SIZE / 2
	local cy = t.ry + t.height / 2
	icon.originX, icon.originY = 0, 0
	icon.scaleX, icon.scaleY = k, k
	icon.offsetX, icon.offsetY = 0, 0
	icon.rx = cx - (x0 + x1) / 2 * k
	icon.ry = cy - (y0 + y1) / 2 * k
end

local function pickIcon(item: any, char: string)
	item:setPixelIcon(char)
	if not item.iconValid then
		item:setHealthIcon(char, true)
	end
	fitIcon(item)
end

function Versus:refreshValues()
	-- the difficulty row offers what the picked song has
	self.loadout.difficulty = VersusConfig.pickDifficulty(self.loadout.song, self.loadout.difficulty)
	for _, item in self.capsules do
		if item.row.id == "difficulty" then
			item.row.list = VersusConfig.difficultyList(self.loadout.song)
		end
	end
	for _, item in self.capsules do
		local row = item.row
		local text = row.text
		if row.list then
			text = VersusConfig.nameOf(row.list, self.loadout[row.id])
		end
		item:setText(text)
		item:checkClip()
		if row.list then
			item:fitText()
		end
		if row.id == "character" then
			pickIcon(item, self.loadout.character)
		elseif row.id == "cpuCharacter" then
			if self.loadout.cpuCharacter ~= "random" then
				pickIcon(item, self.loadout.cpuCharacter)
			else
				item.iconValid = false
				item.pixelIcon.visible = false
			end
		elseif row.id == "song" then
			local entry = VersusConfig.songEntry(self.loadout.song)
			local icon = songIcon(if entry then entry.songId else self.loadout.song)
			if icon ~= "" then
				item:setPixelIcon(icon)
				fitIcon(item)
			else
				item.iconValid = false
				item.pixelIcon.visible = false
			end
		end
		item:updateSelected()
	end
end

-- moves through the capsules like Freeplay.changeSelection
function Versus:changeSelection(delta: number, quiet: boolean?)
	local count = #self.capsules
	local prev = self.curSelected
	self.curSelected = (self.curSelected + delta) % count
	if self.curSelected ~= prev and not quiet then
		Audio.playOnce("scrollMenu", 0.4)
	end
	for i, capsule in self.capsules do
		capsule.forceHighlight = false
		capsule:setSelected(i == self.curSelected + 1)
		capsule.curSelected = self.curSelected
		local capsuleIndex = i - self.curSelected
		local yOffset = 0
		if capsuleIndex < 0 then
			yOffset += 50
		elseif capsuleIndex > 4 then
			yOffset -= 10
		end
		capsule.targetY = capsule:intendedY(capsuleIndex) - yOffset
		capsule.targetX = capsule:intendedX(capsuleIndex)
		if i < self.curSelected then
			capsule.targetY -= 100
		end
	end
end

function Versus:change(delta: number)
	local cur = self:currentCapsule()
	local row = cur and cur.row
	if not row or not row.list then
		return
	end
	local list = row.list
	local index = 1
	for i, e in list do
		if e.id == self.loadout[row.id] then
			index = i
		end
	end
	index = (index - 1 + delta) % #list + 1
	self.loadout[row.id] = list[index].id
	Audio.playOnce("scrollMenu", 0.4)
	self:refreshValues()
	-- the arrow on that side squashes, like Freeplay's difficulty arrows
	local arrow = if delta < 0 then self.selLeft else self.selRight
	arrow.squash = 2 / 24
	if row.id == "character" or row.id == "noteskin" or row.id == "splash" then
		self:buildPreview()
	elseif row.id == "stage" then
		self:buildStagePreview()
	end
	Net.send("loadout", self.loadout)
end

-- the panel the picked background is drawn in. A CanvasGroup, so the whole picture can fade in along
-- the slanted edge; inside it, a full-size game screen moved left so stage pieces land where they would
function Versus:makeStagePanel(z: number)
	local w = GAME_W - BG_LEFT
	local panel = Instance.new("CanvasGroup")
	panel.Name = "BackgroundPreview"
	panel.BackgroundColor3 = BLACK
	panel.BackgroundTransparency = 0
	panel.BorderSizePixel = 0
	panel.Position = UDim2.fromScale(BG_LEFT / GAME_W, 0)
	panel.Size = UDim2.fromScale(w / GAME_W, 1)
	panel.ZIndex = z
	panel.GroupColor3 = BLACK
	panel.Visible = false
	panel.Parent = self.root
	-- the slant: see-through left of the line from (0, top) to (BG_SLANT, bottom), with a short fade
	local fade = Instance.new("UIGradient")
	local edge = BG_SLANT / w
	fade.Rotation = -math.deg(math.atan(edge))
	fade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(edge * 0.45, 1),
		NumberSequenceKeypoint.new(edge * 0.95, 0),
		NumberSequenceKeypoint.new(1, 0),
	})
	fade.Parent = panel
	local world = Instance.new("Frame")
	world.Name = "World"
	world.BackgroundTransparency = 1
	world.BorderSizePixel = 0
	world.Position = UDim2.fromScale(-BG_LEFT / w, 0)
	world.Size = UDim2.fromScale(GAME_W / w, 1)
	world.Parent = panel
	self.stagePanel, self.stageWorld = panel, world
	self.stageCam = Camera.new()
	self.backingImage.visible = false
	self:buildStagePreview()
end

-- the background picked, with no one on it, framed on the middle of the panel between where the two
-- players stand (the same points the camera turns to in a song)
function Versus:buildStagePreview()
	if self.stagePreview then
		self.stagePreview:destroy()
		self.stagePreview = nil
	end
	local id = self.loadout.stage
	local ok, stage = pcall(Stage.new, self.stageWorld, id, {})
	if not ok or not stage then
		warn("[Funkin] Versus: background preview " .. tostring(id) .. " failed: " .. tostring(stage))
		return
	end
	self.stagePreview = stage
	local cam = self.stageCam
	local zoom = (stage.cameraZoom or 1) * BG_ZOOM
	local ref = Placement.REF[id]
	local fx, fy
	if ref and ref.boy and ref.dad then
		fx, fy = (ref.boy.fx + ref.dad.fx) / 2, (ref.boy.fy + ref.dad.fy) / 2
	else
		-- no measurements for this background: stand its own pair (the first song that uses it) on it
		-- for a moment, take their camera points like a song does, and take them off again
		fx, fy = self:stageFocus(id)
	end
	-- the point lands in the middle of what shows of the panel (right of the slant)
	local px = (BG_LEFT + BG_SLANT / 2 + GAME_W) / 2
	local py = GAME_H / 2
	-- the background's own extent: its big pieces that move with the camera (scroll 1). The view is
	-- kept inside it, zoomed in only as far as needed to fill the panel, so no empty space or black
	-- edge shows beside the background (Stardust Speedway's left side)
	-- only the pieces behind the players count (a foreground piece, like the Arcade's front counter,
	-- would pull the view onto itself), and only ones that move about with the camera
	local charZ = math.huge
	for _, slot in (stage.data and stage.data.characters) or {} do
		if type(slot) == "table" and slot.zIndex then
			charZ = math.min(charZ, slot.zIndex)
		end
	end
	if charZ == math.huge then
		charZ = 100
	end
	local l, t, r, btm = math.huge, math.huge, -math.huge, -math.huge
	for _, p in stage.props or {} do
		local sxp, syp = p.scrollX or 1, p.scrollY or 1
		local w, h = p.width or 0, p.height or 0
		if p.visible ~= false and (p.alpha or 1) > 0.05 and (p.zIndex or 0) < charZ
			and math.abs(sxp - 1) < 0.25 and math.abs(syp - 1) < 0.25 and w >= 300 and h >= 200 then
			local x, y = (p.x or 0) - (p.offsetX or 0), (p.y or 0) - (p.offsetY or 0)
			l, t = math.min(l, x), math.min(t, y)
			r, btm = math.max(r, x + w), math.max(btm, y + h)
		end
	end
	local viewW, viewH = GAME_W - BG_LEFT, GAME_H -- what shows of the panel, in screen pixels
	if l < r and t < btm then
		-- zoom in to fill the panel, but never past the song's own zoom by much
		zoom = math.min(math.max(zoom, viewW / (r - l), viewH / (btm - t)), (stage.cameraZoom or 1) * 1.15)
	end
	cam.zoom = zoom
	cam.scrollX = fx - GAME_W / 2 - (px - GAME_W / 2) / zoom
	cam.scrollY = fy - GAME_H / 2 - (py - GAME_H / 2) / zoom
	if l < r and t < btm then
		-- the world spot at the panel's left edge and the screen's right edge, then the top and bottom
		local function worldX(sx: number): number
			return cam.scrollX + GAME_W / 2 + (sx - GAME_W / 2) / zoom
		end
		local function worldY(sy: number): number
			return cam.scrollY + GAME_H / 2 + (sy - GAME_H / 2) / zoom
		end
		local left, right = worldX(BG_LEFT), worldX(GAME_W)
		if left < l then
			cam.scrollX += l - left
		elseif right > r then
			cam.scrollX -= right - r
		end
		local top, bottom = worldY(0), worldY(GAME_H)
		if top < t then
			cam.scrollY += t - top
		elseif bottom > btm then
			cam.scrollY -= bottom - btm
		end
	end
	cam.followX, cam.followY = nil, nil
	stage:render(cam)
end

-- the middle between the two camera points of a background's own player and opponent
local focusCache: { [string]: { number } } = {}
function Versus:stageFocus(id: string): (number, number)
	if focusCache[id] then
		return focusCache[id][1], focusCache[id][2]
	end
	local home = VersusConfig.STAGE_HOME[id] or { boy = "boy", dad = "dad" }
	local scratch = Instance.new("Frame")
	scratch.Name = "FocusScratch"
	scratch.BackgroundTransparency = 1
	scratch.Visible = false
	scratch.Parent = self.root
	local fx, fy = GAME_W / 2, GAME_H / 2
	local ok, st = pcall(Stage.new, scratch, id, { boy = home.boy, dad = home.dad })
	if ok and st then
		local b, d = st.characters.boy, st.characters.dad
		if b and d then
			local bx, by = b:focusPoint()
			local dx, dy = d:focusPoint()
			fx, fy = (bx + dx) / 2, (by + dy) / 2
		elseif b or d then
			fx, fy = (b or d):focusPoint()
		end
		st:destroy()
	end
	scratch:Destroy()
	focusCache[id] = { fx, fy }
	return fx, fy
end

-- the character dancing on the card, the note skin's receptors and now and then a splash
function Versus:buildPreview()
	self:clearPreview()
	local ok, c = pcall(Character.new, self.charLayer, self.loadout.character, "boy")
	if ok and c then
		c:placeOnStage({ position = { 0, 0 }, scale = 1 })
		c:dance(true)
		c:update(0, 125)
		-- sized and stood by what is drawn, not by the frame box, which can be mostly empty
		local function drawnBox()
			local l, t, r, b = c:visualBox()
			local trim = PREVIEW_TRIM[self.loadout.character]
			if l and trim then
				local w, h = r - l, b - t
				return l + trim[1] * w, t + trim[2] * h, l + trim[3] * w, t + trim[4] * h
			end
			return l, t, r, b
		end
		local l, t, r, b = drawnBox()
		if l then
			-- every pick the same height on the card (a few the user picked stand bigger), but never
			-- wider than the room left of the receptors or taller than the screen
			local w, h = r - l, b - t
			local want = PREVIEW_H * (PREVIEW_BIG[self.loadout.character] or 1)
			local k = want / math.max(h, 1)
			k = math.min(k, (PREVIEW_RIGHT - PREVIEW_LEFT) / math.max(w, 1), (PREVIEW_FEET - PREVIEW_TOP) / math.max(h, 1))
			if math.abs(k - 1) > 0.01 then
				c:setScale(c.scale * k)
				l, t, r, b = drawnBox()
			end
			-- centred where Freeplay's DJ stands, moved right only as far as a wide one needs
			local cx = math.max(PREVIEW_X, PREVIEW_LEFT + (r - l) / 2)
			c.x += cx - (l + r) / 2
			c.y += PREVIEW_FEET - b
		end
		c.zIndex = 1
		self.char = c
	end
	local line = Strumline.new(self.strumLayer, true, 1, {}, self.loadout.noteskin)
	line:setSplashStyle(self.loadout.splash)
	line:setPosition(STRUM_X, STRUM_Y)
	for _, st in line.strums do
		st.alpha = 1
	end
	self.line = line
	self.splashTimer = 0.3
end

function Versus:clearPreview()
	if self.char then
		self.char:destroy()
		self.char = nil
	end
	if self.line then
		self.line:destroy()
		self.line = nil
	end
end

------------------------------------------------------------------------
-- quick match
------------------------------------------------------------------------

function Versus:pick()
	local cur = self:currentCapsule()
	local id = cur and cur.row.id
	if id == "quick" or id == "cpu" then
		self.mode = "confirm"
		Audio.playOnce("confirmMenu", 0.7)
		cur:confirm()
		self.backingCard:confirm()
		self.clock:wait(0.6, function()
			if id == "quick" then
				self:startSearching("LOOKING FOR AN OPPONENT", true)
			else
				self:startSearching("GETTING THE CPU READY", false)
				local cpuId = self.loadout.cpuCharacter
				if not cpuId or cpuId == "random" then
					cpuId = VersusConfig.CHARACTERS[math.random(1, #VersusConfig.CHARACTERS)].id
				end
				local cpuChar = { id = cpuId }
				local skin = VersusConfig.NOTESKINS[math.random(1, #VersusConfig.NOTESKINS)]
				Net.bot(self.loadout, {
					name = "CPU",
					character = cpuChar.id,
					noteskin = skin.id,
					splash = VersusConfig.SPLASHES[math.random(1, #VersusConfig.SPLASHES)].id,
				})
			end
		end)
	else
		self:change(1)
	end
end

function Versus:bigWords(text: string)
	if self.searchTitle then
		self.searchTitle:destroy()
	end
	local t = AtlasText.new(self.root, 0, GAME_H * 0.4, text, "bold")
	t.zIndex = self.overlayZ
	t:screenCenterX()
	self.searchTitle = t
end

function Versus:startSearching(text: string, send: boolean)
	if self.mode == "found" then
		return
	end
	self.mode = "searching"
	self.statusText = text
	self.dim.visible = true
	self:bigWords("SEARCHING")
	if send then
		Net.send("quick", self.loadout)
	end
end

function Versus:stopSearching()
	self.mode = "menu"
	self.dim.visible = false
	self.status.Text = ""
	if self.searchTitle then
		self.searchTitle:destroy()
		self.searchTitle = nil
	end
	-- the card and backdrop go back to how they were
	local card = self.backingCard
	self.clock:cancelTweensOf(card.pinkBack)
	self.clock:cancelTweensOf(self.backingImage)
	card.confirmGlow.visible = false
	card.confirmGlow2.visible = false
	card.confirmTextGlow.visible = false
	self.backingImage.color = WHITE
	card:introDone()
	local cur = self:currentCapsule()
	if cur then
		cur:resetText()
		cur:updateSelected()
	end
end

function Versus:onMatch(d: any)
	if self.mode == "found" or type(d) ~= "table" then
		return
	end
	self.mode = "found"
	local them = type(d.them) == "table" and d.them or {}
	local theirs = VersusConfig.cleanLoadout(them)
	local themName = if type(them.name) == "string" then string.sub(them.name, 1, 20) else "Opponent"
	self.dim.visible = true
	self:bigWords("VS " .. string.upper(themName))
	-- the song entry (a song id, or "<song>:<mix>"), and its difficulty
	local songEntryId = if type(d.song) == "string" and VersusConfig.songEntry(d.song)
		then d.song
		else self.loadout.song
	local entry = VersusConfig.songEntry(songEntryId)
	local difficulty =
		VersusConfig.pickDifficulty(songEntryId, if type(d.difficulty) == "string" then d.difficulty else nil)
	self.statusText = VersusConfig.nameOf(VersusConfig.SONGS, songEntryId) .. " (" .. string.upper(difficulty) .. ")"
	Audio.playOnce("confirmMenu", 0.7)
	local args = {
		songId = if entry then entry.songId else songEntryId,
		difficulty = difficulty,
		variation = if entry then entry.variation else "default",
		versus = {
			side = if d.side == "opponent" then "opponent" else "player",
			stage = self.loadout.stage,
			startAt = tonumber(d.startAt) or (workspace:GetServerTimeNow() + 5),
			loadout = table.clone(self.loadout),
			me = {
				name = Net.localName(),
				character = self.loadout.character,
				noteskin = self.loadout.noteskin,
				splash = self.loadout.splash,
			},
			them = {
				name = themName,
				character = theirs.character,
				noteskin = theirs.noteskin,
				splash = theirs.splash,
			},
		},
	}
	self.clock:wait(1.5, function()
		local Play = require(PlayFolder :: ModuleScript) :: any
		self.manager:switch(Play, args)
	end)
end

------------------------------------------------------------------------

function Versus:update(dt: number)
	self.clock:update(dt)
	if self.destroyed then
		return
	end
	self.time += dt
	MobileControls.setMode("menu")

	if self.mode == "menu" then
		if Controls.justPressed("UI_UP") then
			self:changeSelection(-1)
		elseif Controls.justPressed("UI_DOWN") then
			self:changeSelection(1)
		elseif Controls.justPressed("UI_LEFT") then
			self:change(-1)
		elseif Controls.justPressed("UI_RIGHT") then
			self:change(1)
		elseif Controls.justPressed("ACCEPT") then
			self:pick()
		elseif Controls.justPressed("BACK") then
			self:exit()
		end
	elseif self.mode == "searching" then
		if Controls.justPressed("BACK") then
			Audio.playOnce("cancelMenu", 0.6)
			Net.send("cancel")
			Net.botMatch = nil
			self:stopSearching()
		end
	end

	if self.mode == "searching" or self.mode == "found" then
		local dots = string.rep(".", math.floor(self.time * 2) % 4)
		self.status.Text = (self.statusText or "") .. (if self.mode == "searching" then dots else "")
	end

	-- the hint fades between 0.3 and 0.9, like Freeplay's
	self.hint.alpha = 0.3 + 0.6 * (math.sin(self.time * 2) + 1) / 2

	-- preview
	self.danceTimer -= dt
	if self.char then
		if self.danceTimer <= 0 then
			self.danceTimer = 0.5
			self.char:dance(true)
		end
		self.char:update(dt, 125)
	end
	if self.line then
		self.splashTimer -= dt
		if self.splashTimer <= 0 then
			self.splashTimer = 1.1
			local d = math.random(0, 3)
			self.line:playConfirm(d)
			self.line:playNoteSplash(d)
			if self.char then
				self.char:playSingAnimation(d, false)
				self.danceTimer = 0.6
			end
		end
		self.line:update(dt, 0)
	end

	self.backingCard:update(dt)
	if self.stagePreview then
		-- the background's crowd and lights keep a beat (100 BPM, the menu music's pace)
		self.stageBeatTime = (self.stageBeatTime or 0) + dt
		if self.stageBeatTime >= 0.6 then
			self.stageBeatTime -= 0.6
			self.stageBeat = (self.stageBeat or 0) + 1
			self.stagePreview:beatHit(self.stageBeat)
		end
		self.stagePreview:update(dt)
	end
	for _, c in self.capsules do
		c:update(dt)
	end
	for _, s in { self.selLeft, self.selRight } do
		s:update(dt)
		if s.squash then
			s.squash -= dt
			s.scaleX, s.scaleY = 0.7 * 0.9, 0.7 * 0.6
			if s.squash <= 0 then
				s.squash = nil
				s.scaleX, s.scaleY = 0.7, 0.7
			end
		end
	end
	if self.searchTitle then
		self.searchTitle:update(dt)
	end
	self:render()
	self:listTapTargets()
end

-- touch: tap a row to pick it, again to choose it; tap the arrows beside a row's choice to change it.
-- While searching there's nothing to tap (the back button cancels).
function Versus:listTapTargets()
	if self.mode ~= "menu" then
		MobileControls.setTargets({})
		return
	end
	local targets = {}
	for i, c in self.capsules do
		local cap = c.capsule
		if c.visible and cap and cap.x and cap.y > -150 and cap.y < 720 then
			local t = MobileControls.targetFor(cap, function()
				if self.mode ~= "menu" then
					return
				end
				local index = i - 1
				if index ~= self.curSelected then
					self:changeSelection(index - self.curSelected)
				elseif c.row.list then
					self:change(1) -- a row with choices: each tap shows the next one
				else
					self:pick()
				end
			end)
			if t then
				table.insert(targets, t)
			end
		end
	end
	-- the arrows go last, so they win over the row under them
	for _, pair in { { self.selLeft, -1 }, { self.selRight, 1 } } do
		if pair[1].visible then
			local t = MobileControls.targetFor(pair[1], function()
				if self.mode == "menu" then
					self:change(pair[2])
				end
			end, 26)
			if t then
				table.insert(targets, t)
			end
		end
	end
	MobileControls.setTargets(targets)
end

function Versus:render()
	local cam = CAMERA
	self.backingCard:render(cam)
	if self.char then
		self.char:render(cam)
	end
	self.blackOverlay:render(cam)
	self.backingImage:render(cam)
	if self.stagePreview then
		self.stagePreview:render(self.stageCam)
	end
	if self.line then
		self.line:render(cam)
	end
	self.strumLabel:render(cam)
	for _, c in self.capsules do
		c:render(cam)
	end
	-- the arrows sit either side of the picked capsule's words while it has choices
	local cur = self:currentCapsule()
	local showArrows = self.mode == "menu" and cur ~= nil and cur.row.list ~= nil and cur.visible
	self.selLeft.visible = showArrows == true
	self.selRight.visible = showArrows == true
	if showArrows then
		local t = cur.songText
		local w = if t.tooLong then math.min(t.width, t.clipWidth) else t.width
		local midY = cur.y + t.ry + t.height / 2
		self.selLeft.x = cur.x + t.rx - self.selLeft.width - 6
		self.selLeft.y = midY - self.selLeft.height / 2
		self.selRight.x = cur.x + t.rx + w + 8
		self.selRight.y = midY - self.selRight.height / 2
	end
	self.selLeft:render(cam)
	self.selRight:render(cam)
	self.overhang:render(cam)
	self.titleBg:render(cam)
	self.title:render(cam)
	self.corner:render(cam)
	self.hint:render(cam)
	self.dim:render(cam)
	if self.searchTitle then
		self.searchTitle:render(cam)
	end
end

function Versus:exit()
	if self.exiting then
		return
	end
	self.exiting = true
	Audio.playOnce("cancelMenu", 0.6)
	local MainMenu = require(script.Parent.MainMenu) :: any
	self.manager:switch(MainMenu)
end

function Versus:destroy()
	self.destroyed = true
	for _, off in self.handles do
		off()
	end
	self.clock:clear()
	self:clearPreview()
	if self.stagePreview then
		self.stagePreview:destroy()
		self.stagePreview = nil
	end
	for _, c in self.capsules do
		c:destroy()
	end
	if self.searchTitle then
		self.searchTitle:destroy()
	end
	if self.root then
		self.root:Destroy()
	end
end

return Versus
