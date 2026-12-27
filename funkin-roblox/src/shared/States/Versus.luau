--!strict
-- Versus lobby (1v1 multiplayer), built like Freeplay and out of Freeplay's own pieces: the
-- card on the left with its scrolling words, the backdrop sliding in on the right, the black
-- strip along the top, and one capsule for each choice, curving down the screen as in the
-- song list. Your character dances on the card where the DJ stands; your note skin and splash
-- show on the right. LEFT and RIGHT change the picked capsule's choice, ENTER picks it.
--
-- The background is only ever shown to the player who picked it; the character, note skin
-- and splash are what the other player sees of you.

local Players = game:GetService("Players")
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
local PreviewFit = require(Funkin.Versus.PreviewFit)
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
local PREVIEW_MAX_H, PREVIEW_MAX_W = 430, 400
local PREVIEW_MIN_H = 360 -- Boy is drawn about 394 tall
-- where the note skin's receptors go (left end), on the backdrop
local STRUM_X, STRUM_Y = 790, 500
-- the background preview fills the right side, where Freeplay's backdrop goes: its left edge slants
-- like the backdrop's (x 388 at the top to 514 at the bottom), and it fades in over that edge
local BG_LEFT, BG_SLANT = 388, 126
local BG_ZOOM = 1 -- the stage's own zoom, as in a song (less showed the stage's edges on some)
local STAGE_TINT = Color3.fromRGB(215, 215, 215) -- a touch darker, so the arrows and words on it read well

-- the picks stay picked while the game is open
local saved: { [string]: string } = table.clone(VersusConfig.DEFAULT_LOADOUT)

local function serverNow(): number
	local ok, t = pcall(function()
		return workspace:GetServerTimeNow()
	end)
	return if ok and type(t) == "number" then t else os.clock()
end

local ROWS = {
	{ id = "quick", text = "Quick Match", label = "FIND SOMEONE" },
	{ id = "challenge", label = "CHALLENGE A PLAYER", list = { { id = "none", name = "Nobody else here" } } },
	{ id = "cpu", text = "Vs Bot", label = "PRACTICE" },
	{ id = "leaderboard", text = "Leaderboard", label = "TOP PLAYERS" },
	{ id = "character", label = "CHARACTER", list = VersusConfig.withRandom(VersusConfig.CHARACTERS) },
	{ id = "cpuCharacter", label = "BOT CHARACTER", list = VersusConfig.CPU_CHARACTERS },
	{ id = "side", label = "SIDE", list = VersusConfig.withRandom(VersusConfig.SIDES) },
	{ id = "stage", label = "BACKGROUND", list = VersusConfig.withRandom(VersusConfig.STAGES) },
	{ id = "noteskin", label = "NOTE SKIN", list = VersusConfig.withRandom(VersusConfig.NOTESKINS) },
	{ id = "splash", label = "NOTE SPLASH", list = VersusConfig.withRandom(VersusConfig.SPLASHES) },
	{ id = "mod", label = "MOD", list = VersusConfig.MODS },
	{ id = "song", label = "SONG", list = VersusConfig.withRandom(VersusConfig.SONGS) },
	{ id = "difficulty", label = "DIFFICULTY", list = VersusConfig.difficultyRow(VersusConfig.DEFAULT_LOADOUT.song) },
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
	-- your character, where Freeplay's DJ stands: over the card and its moving words, under the
	-- background preview
	self.charLayer = layerFrame(root, "CharacterPreview", self:nextZ())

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
	-- (dark enough that the rows under a message don't show through it)
	dim.alpha = 0.92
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

	-- challenges: the players in this server who are on this screen too
	self.lobbyIds = {} :: { number }
	table.insert(
		self.handles,
		Net.on("lobby", function(d: any)
			if type(d) == "table" and type(d.ids) == "table" then
				self.lobbyIds = d.ids
				self:refreshLobby()
			end
		end)
	)
	table.insert(
		self.handles,
		Net.on("challenged", function(d: any)
			self:onChallenged(d)
		end)
	)
	table.insert(
		self.handles,
		Net.on("challengeGone", function(d: any)
			if self.mode == "challenged" and type(d) == "table" and d.from == self.challengeFrom then
				self:closeChallenge()
			end
		end)
	)
	table.insert(
		self.handles,
		Net.on("challengeEnded", function(d: any)
			if self.mode == "searching" and self.challenging then
				self.challenging = nil
				self.statusText = if type(d) == "table" and type(d.why) == "string" then d.why else "NO ANSWER"
				self.mode = "found" -- (just the message, then back to the menu)
				self.clock:wait(2, function()
					if self.mode == "found" and not self.matched then
						self:stopSearching()
					end
				end)
			end
		end)
	)
	table.insert(
		self.handles,
		Net.on("pickStart", function(d: any)
			self:onPickStart(d)
		end)
	)
	table.insert(
		self.handles,
		Net.on("pickState", function(d: any)
			if self.picking and type(d) == "table" then
				self.picking.theirSong = if type(d.song) == "string" then d.song else nil
				self.picking.theirReady = d.ready == true
			end
		end)
	)
	table.insert(
		self.handles,
		Net.on("pickResult", function(d: any)
			self:onPickResult(d)
		end)
	)
	table.insert(
		self.handles,
		Net.on("pickEnded", function(d: any)
			if self.picking or self.mode == "reveal" then
				self.picking = nil
				self:refreshValues()
				self:flashMessage(
					if type(d) == "table" and type(d.why) == "string" then d.why else "YOUR OPPONENT LEFT"
				)
			end
		end)
	)

	-- the clock and the other player's pick while both choose a song
	local timer = BitmapText.label("vcr-bmp")
	timer.Name = "PickTimer"
	timer.Gutter = 0
	timer.Outline = 2
	timer.TextSize = 28
	timer.TextColor3 = Color3.fromRGB(255, 230, 120)
	timer.TextXAlignment = Enum.TextXAlignment.Center
	timer.TextYAlignment = Enum.TextYAlignment.Top
	timer.ZIndex = self:nextZ()
	timer.Position = UDim2.fromScale(0.79, 0.14)
	timer.Size = UDim2.fromScale(0, 0)
	timer.Visible = false
	timer.Parent = self.root
	self.pickTimer = timer
	-- (on a dark strip of its own, over the background preview)
	local strip = Instance.new("Frame")
	strip.Name = "PickTimerBack"
	strip.BackgroundColor3 = Color3.new(0, 0, 0)
	strip.BackgroundTransparency = 0.2
	strip.BorderSizePixel = 0
	strip.Position = UDim2.fromScale(0.585, 0.1)
	strip.Size = UDim2.fromScale(0.415, 0.115)
	strip.ZIndex = timer.ZIndex - 1
	strip.Visible = false
	strip.Parent = self.root
	self.pickTimerBack = strip

	table.insert(
		self.handles,
		Net.on("leaderboard", function(d: any)
			self:onBoard(d)
		end)
	)
	Net.send("lobby", { on = true })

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
	-- the song row offers the songs of the mod picked on the MOD row
	local songs = VersusConfig.withRandom(VersusConfig.songsOfMod(self.loadout.mod))
	local inList = false
	for _, e in songs do
		if e.id == self.loadout.song then
			inList = true
		end
	end
	if not inList then
		self.loadout.song = if songs[2] then songs[2].id else "random"
	end
	for _, item in self.capsules do
		if item.row.id == "song" then
			item.row.list = songs
		end
	end
	-- the difficulty row offers what the picked song has
	local row = VersusConfig.difficultyRow(self.loadout.song)
	local d = self.loadout.difficulty
	local has = false
	for _, e in row do
		if e.id == d then
			has = true
		end
	end
	if not has then
		self.loadout.difficulty = VersusConfig.pickDifficulty(self.loadout.song, d)
	end
	for _, item in self.capsules do
		if item.row.id == "difficulty" then
			item.row.list = row
		end
	end
	for _, item in self.capsules do
		local row = item.row
		local text = row.text
		if row.list then
			text = VersusConfig.nameOf(row.list, self.loadout[row.id]) or (row.list[1] and row.list[1].name) or ""
		end
		if self.picking then
			if row.id == "quick" then
				text = if self.picking.locked then "Locked In" else "Lock In"
			elseif row.id == "challenge" then
				text = "Leave"
			elseif row.id == "cpu" then
				text = "Song Pick"
			end
		end
		item:setText(text)
		item:checkClip()
		if row.list then
			item:fitText()
		end
		if row.id == "character" and self.loadout.character == "random" then
			item.iconValid = false
			item.pixelIcon.visible = false
		elseif row.id == "character" then
			pickIcon(item, self.loadout.character)
		elseif row.id == "cpuCharacter" then
			if self.loadout.cpuCharacter ~= "random" then
				pickIcon(item, self.loadout.cpuCharacter)
			else
				item.iconValid = false
				item.pixelIcon.visible = false
			end
		elseif row.id == "song" and self.loadout.song == "random" then
			item.iconValid = false
			item.pixelIcon.visible = false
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
	if self.picking and (row.id == "challenge" or self.picking.locked or self.picking.result) then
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
	if self.picking then
		Net.send("pick", { loadout = self.loadout })
	end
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
	if id == "random" then
		return -- (nothing to show until the match picks one)
	end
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
	cam.zoom = zoom
	cam.scrollX = fx - GAME_W / 2 - (px - GAME_W / 2) / zoom
	cam.scrollY = fy - GAME_H / 2 - (py - GAME_H / 2) / zoom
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
	-- (a Random pick shows Boy until the match picks one)
	local ok, c = pcall(
		Character.new,
		self.charLayer,
		if self.loadout.character == "random" then "boy" else self.loadout.character,
		"boy"
	)
	if ok and c then
		c:placeOnStage({ position = { 0, 0 }, scale = 1 })
		-- every pick faces the same way as Boy
		local turned = VersusConfig.FACE_FIX[self.loadout.character] == true
		if turned then
			c.flipX = not c.flipX
		end
		c:dance(true)
		c:update(0, 125)
		-- sized and stood by what is drawn, not by the frame box, which can be mostly empty
		local l, t, r, b = c:visualBox()
		if l then
			-- every pick about as tall as Boy on the card: big ones shrink, small ones (Senpai,
			-- the pixel Last Chance cast) grow, and a wide one is fitted to the card's width
			local w, h = r - l, b - t
			local want = math.clamp(h, PREVIEW_MIN_H, PREVIEW_MAX_H)
			local k = math.min(want / math.max(h, 1), PREVIEW_MAX_W / math.max(w, 1))
			if math.abs(k - 1) > 0.01 then
				c:setScale(c.scale * k)
				l, t, r, b = c:visualBox()
			end
			-- PreviewFit: what each pick's drawn body measured (its frame box can be mostly empty space),
			-- so every body comes out the same height on the card
			local fit = PreviewFit[self.loadout.character]
			local dx, db = 0, 0
			if fit then
				c:setScale(c.scale * fit.k)
				l, t, r, b = c:visualBox()
				dx, db = fit.dx * c.scale, fit.db * c.scale
				if turned then
					dx = -dx -- (measured before the pick was turned around)
				end
			end
			c.x += PREVIEW_X - (l + r) / 2 - dx
			c.y += PREVIEW_FEET - b - db
		end
		c.zIndex = 1
		self.char = c
	end
	local line = Strumline.new(
		self.strumLayer,
		true,
		1,
		{},
		if self.loadout.noteskin == "random" then "funkin" else self.loadout.noteskin
	)
	line:setSplashStyle(if self.loadout.splash == "random" then "funkin" else self.loadout.splash)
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
	if self.picking then
		if self.picking.result then
			return
		elseif id == "quick" and not self.picking.locked then
			Audio.playOnce("confirmMenu", 0.7)
			self.picking.locked = true
			Net.send("pickReady", { loadout = self.loadout })
			self:refreshValues()
		elseif id == "challenge" then
			self:leavePick()
		end
		return
	end
	if id == "leaderboard" then
		self:openBoard()
		return
	end
	if id == "challenge" then
		local target = tonumber(self.loadout.challenge)
		if not target then
			Audio.playOnce("cancelMenu", 0.5)
			return
		end
		Audio.playOnce("confirmMenu", 0.7)
		self.resolved = VersusConfig.resolveRandom(self.loadout)
		self.challenging = target
		self:startSearching("WAITING FOR " .. string.upper(self:lobbyName(target)), false)
		self:bigWords("CHALLENGE SENT")
		Net.send("challenge", { userId = target, loadout = self.resolved })
		return
	end
	if id == "quick" or id == "cpu" then
		self.mode = "confirm"
		Audio.playOnce("confirmMenu", 0.7)
		cur:confirm()
		self.backingCard:confirm()
		-- every Random row is picked for real now, once, so the other player gets the same picks
		self.resolved = VersusConfig.resolveRandom(self.loadout)
		self.clock:wait(0.6, function()
			if id == "quick" then
				self:startSearching("LOOKING FOR AN OPPONENT", true)
			else
				self:startSearching("GETTING THE BOT READY", false)
				local cpuId = self.loadout.cpuCharacter
				if not cpuId or cpuId == "random" then
					cpuId = VersusConfig.CHARACTERS[math.random(1, #VersusConfig.CHARACTERS)].id
				end
				local cpuChar = { id = cpuId }
				local skin = VersusConfig.NOTESKINS[math.random(1, #VersusConfig.NOTESKINS)]
				Net.bot(self.resolved, {
					side = if self.resolved.side == "left" then "opponent" else "player",
					name = "Bot",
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
		Net.send("quick", self.resolved or VersusConfig.resolveRandom(self.loadout))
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
	if (self.mode == "found" and self.matched) or type(d) ~= "table" or d.freeplay then
		return
	end
	self.mode = "found"
	self.matched = true
	self.challenging = nil
	if self.challengeFrom then
		self:closeChallenge(true)
	end
	local them = type(d.them) == "table" and d.them or {}
	local theirs = VersusConfig.cleanLoadout(them)
	local themName = if type(them.name) == "string" then string.sub(them.name, 1, 20) else "Opponent"
	self.dim.visible = true
	self:bigWords("VS " .. string.upper(themName))
	-- the song entry (a song id, or "<song>:<mix>"), and its difficulty
	local mine = self.resolved or VersusConfig.resolveRandom(self.loadout)
	local songEntryId = if type(d.song) == "string" and VersusConfig.songEntry(d.song) then d.song else mine.song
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
			-- (on the left: on the background's opponent spot, with the left arrows)
			swapped = d.side == "opponent",
			stage = mine.stage,
			startAt = tonumber(d.startAt) or (workspace:GetServerTimeNow() + 5),
			loadout = table.clone(self.loadout),
			me = {
				name = Net.localName(),
				character = mine.character,
				noteskin = mine.noteskin,
				splash = mine.splash,
			},
			them = {
				name = themName,
				character = theirs.character,
				noteskin = theirs.noteskin,
				splash = theirs.splash,
			},
		},
	}
	-- the song's notes must be there before it starts: a chart Roblox hasn't sent this game yet is
	-- waited for (a few seconds at most), and a match with none at all doesn't start
	local ChartLoader = require(PlayFolder:FindFirstChild("ChartLoader") :: ModuleScript) :: any
	local t0 = os.clock()
	local function hasNotes(): boolean
		local ok, chart = pcall(ChartLoader.load, args.songId, args.variation, args.difficulty)
		return ok and type(chart) == "table" and type(chart.notes) == "table" and #chart.notes > 0
	end
	local function gameLoaded(): boolean
		local ok, loaded = pcall(function()
			return game:IsLoaded()
		end)
		return not ok or loaded
	end
	local function check()
		-- (a player who just joined may still be getting the game's files from Roblox, the charts
		-- among them: those come first)
		local waited = os.clock() - t0
		if (not gameLoaded() or not hasNotes()) and waited < 36 then
			self.clock:wait(0.25, check)
			return
		end
		if not hasNotes() then
			warn(
				string.format(
					"[Funkin] Versus: no notes for %s %s %s; the match can't start",
					tostring(args.songId),
					tostring(args.variation),
					tostring(args.difficulty)
				)
			)
			self.statusText = "THIS SONG'S NOTES DIDN'T LOAD"
			Net.send("leave")
			self.clock:wait(2.5, function()
				self:stopSearching()
			end)
			return
		end
		self.clock:wait(math.max(0, 1.5 - waited), function()
			local Play = require(PlayFolder :: ModuleScript) :: any
			self.manager:switch(Play, args)
		end)
	end
	check()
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
			if self.picking then
				self:leavePick()
			else
				self:exit()
			end
		end
	elseif self.mode == "board" then
		if Controls.justPressed("UI_LEFT") then
			self:boardPage(-1)
		elseif Controls.justPressed("UI_RIGHT") or Controls.justPressed("ACCEPT") then
			self:boardPage(1)
		elseif Controls.justPressed("BACK") then
			self:closeBoard()
		end
	elseif self.mode == "challenged" then
		if Controls.justPressed("ACCEPT") then
			self:answerChallenge(true)
		elseif Controls.justPressed("BACK") then
			self:answerChallenge(false)
		end
	elseif self.mode == "searching" then
		if Controls.justPressed("BACK") then
			self.challenging = nil
			Audio.playOnce("cancelMenu", 0.6)
			Net.send("cancel")
			Net.botMatch = nil
			self:stopSearching()
		end
	end

	if self.pickTimer then
		local pk = self.picking
		self.pickTimer.Visible = pk ~= nil
		if self.pickTimerBack then
			self.pickTimerBack.Visible = pk ~= nil
		end
		if pk then
			local secs = math.max(0, math.ceil(pk.deadline - serverNow()))
			local theirs = if pk.theirSong
				then VersusConfig.nameOf(VersusConfig.withRandom(VersusConfig.SONGS), pk.theirSong)
				else "picking"
			self.pickTimer.Text = string.format(
				"PICK A SONG: %d\n%s: %s%s",
				secs,
				string.upper(pk.them),
				string.upper(theirs),
				if pk.theirReady then " (LOCKED IN)" else ""
			)
		end
	end
	if self.mode == "searching" or self.mode == "found" or self.mode == "challenged" or self.mode == "reveal" then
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
	if self.mode == "board" then
		MobileControls.setTargets(nil) -- (a tap shows the next list; the back button closes it)
		return
	end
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
				elseif c.row.list and c.row.id ~= "challenge" then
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

-- the challenge row: everyone else on this screen in this server, by display name
function Versus:lobbyName(userId: number): string
	local p = Players:GetPlayerByUserId(userId)
	return if p then p.DisplayName else "them"
end

function Versus:refreshLobby()
	local me = Players.LocalPlayer
	local list = {}
	for _, id in self.lobbyIds do
		local p = Players:GetPlayerByUserId(id)
		if p and p ~= me then
			table.insert(list, { id = tostring(id), name = p.DisplayName })
		end
	end
	table.sort(list, function(a, b)
		return a.name < b.name
	end)
	if #list == 0 then
		list = { { id = "none", name = "Nobody else here" } }
	end
	local keep = false
	for _, e in list do
		if e.id == self.loadout.challenge then
			keep = true
		end
	end
	if not keep then
		self.loadout.challenge = list[1].id
	end
	for _, item in self.capsules do
		if item.row.id == "challenge" then
			item.row.list = list
		end
	end
	self:refreshValues()
end

-- the leaderboard: the top players by wins, best win streak and total score (multiplayer only)
local BOARD_PAGES = {
	{ key = "wins", title = "MOST WINS" },
	{ key = "streak", title = "BEST STREAKS" },
	{ key = "score", title = "TOP SCORES" },
}

function Versus:openBoard()
	Audio.playOnce("confirmMenu", 0.6)
	self.mode = "board"
	self.dim.visible = true
	self.boardIndex = self.boardIndex or 1
	if not self.boardText then
		local t = BitmapText.label("vcr-bmp")
		t.Name = "Leaderboard"
		t.Gutter = 0
		t.Outline = 2
		t.TextSize = 26
		t.TextColor3 = Color3.new(1, 1, 1)
		t.TextXAlignment = Enum.TextXAlignment.Center
		t.TextYAlignment = Enum.TextYAlignment.Top
		t.ZIndex = self.overlayZ + 1
		t.Position = UDim2.fromScale(0.5, 0.30)
		t.Size = UDim2.fromScale(0, 0)
		t.Parent = self.root
		self.boardText = t
	end
	self.boardText.Visible = true
	self:boardPage(0)
end

function Versus:boardPage(delta: number)
	if delta ~= 0 then
		Audio.playOnce("scrollMenu", 0.4)
	end
	self.boardIndex = ((self.boardIndex or 1) - 1 + delta) % #BOARD_PAGES + 1
	local page = BOARD_PAGES[self.boardIndex]
	if self.searchTitle then
		self.searchTitle:destroy()
	end
	local t = AtlasText.new(self.root, 0, GAME_H * 0.1, page.title, "bold")
	t.zIndex = self.overlayZ
	t:screenCenterX()
	self.searchTitle = t
	self.boardText.Text = "LOADING..."
	Net.send("leaderboard", { key = page.key })
end

function Versus:onBoard(d: any)
	if self.mode ~= "board" or type(d) ~= "table" then
		return
	end
	local page = BOARD_PAGES[self.boardIndex or 1]
	if d.key ~= page.key then
		return
	end
	local lines = {}
	for _, r in (if type(d.rows) == "table" then d.rows else {}) do
		local name = string.upper(string.sub(tostring(r.name or "?"), 1, 16))
		table.insert(lines, string.format("%2d. %-16s %9d", tonumber(r.rank) or 0, name, tonumber(r.value) or 0))
	end
	if #lines == 0 then
		table.insert(lines, "NOBODY YET: WIN A MATCH TO BE FIRST!")
	end
	local me = if type(d.me) == "table" then d.me else {}
	table.insert(lines, "")
	table.insert(
		lines,
		string.format(
			"YOU: %d WINS   STREAK %d (BEST %d)   SCORE %d",
			tonumber(me.wins) or 0,
			tonumber(me.streak) or 0,
			tonumber(me.best) or 0,
			tonumber(me.score) or 0
		)
	)
	table.insert(
		lines,
		if MobileControls.isTouchDevice() then "TAP FOR THE NEXT LIST" else "LEFT / RIGHT FOR THE OTHER LISTS"
	)
	self.boardText.Text = table.concat(lines, "\n")
end

function Versus:closeBoard()
	Audio.playOnce("cancelMenu", 0.6)
	if self.boardText then
		self.boardText.Visible = false
	end
	self:stopSearching()
end

-- a message on the dimmed screen for a moment, then back to the menu
function Versus:flashMessage(text: string)
	self.mode = "found"
	self.matched = nil
	self.dim.visible = true
	self.statusText = text
	self.clock:wait(2.2, function()
		if self.mode == "found" and not self.matched then
			self:stopSearching()
		end
	end)
end

-- a challenge was accepted: both players pick against the clock
function Versus:onPickStart(d: any)
	if type(d) ~= "table" then
		return
	end
	self.challenging = nil
	self.challengeFrom = nil
	if self.mode ~= "menu" then
		self:stopSearching()
	end
	self.picking = {
		deadline = tonumber(d.deadline) or (serverNow() + 25),
		them = if type(d.them) == "string" then string.sub(d.them, 1, 20) else "them",
		themId = tonumber(d.themId),
		locked = false,
		theirSong = nil,
		theirReady = false,
	}
	Audio.playOnce("confirmMenu", 0.6)
	-- the cursor starts on the song row
	for i, item in self.capsules do
		if item.row.id == "song" then
			self:changeSelection((i - 1) - self.curSelected)
		end
	end
	self:refreshValues()
	Net.send("pick", { loadout = self.loadout })
end

-- one of the two songs won: show it, then the match starts (the server sends "match")
function Versus:onPickResult(d: any)
	if type(d) ~= "table" or not self.picking then
		return
	end
	if type(d.you) == "table" then
		self.resolved = VersusConfig.cleanLoadout(d.you)
	end
	self.picking = nil
	self:refreshValues()
	self.mode = "reveal"
	self.dim.visible = true
	local me = Players.LocalPlayer
	local mine = me ~= nil and tonumber(d.winner) == me.UserId
	self:bigWords(if mine then "YOUR PICK" else "THEIR PICK")
	local name = VersusConfig.nameOf(VersusConfig.SONGS, tostring(d.song))
	self.statusText = string.upper(name)
		.. " ("
		.. string.upper(tostring(d.difficulty or ""))
		.. ")\nPICKED BY "
		.. string.upper(tostring(d.winnerName or "?"))
	Audio.playOnce("confirmMenu", 0.8)
end

function Versus:leavePick()
	Audio.playOnce("cancelMenu", 0.6)
	Net.send("pickLeave")
	self.picking = nil
	self:refreshValues()
end

function Versus:onChallenged(d: any)
	if type(d) ~= "table" or not tonumber(d.from) then
		return
	end
	-- (busy picking a match already: the answer is no)
	if self.mode ~= "menu" or self.picking then
		Net.send("challengeAnswer", { from = d.from, accept = false })
		return
	end
	Audio.playOnce("confirmMenu", 0.5)
	self.challengeFrom = tonumber(d.from)
	self.mode = "challenged"
	self.dim.visible = true
	local name = if type(d.name) == "string" then string.upper(string.sub(d.name, 1, 20)) else "SOMEONE"
	self:bigWords("CHALLENGE!")
	self.statusText = name
		.. " WANTS TO FIGHT YOU\n"
		.. (
			if MobileControls.isTouchDevice()
				then "TAP TO ACCEPT, BACK TO SAY NO"
				else "PRESS "
					.. Controls.buttonName("ACCEPT")
					.. " TO ACCEPT, "
					.. Controls.buttonName("BACK")
					.. " TO SAY NO"
		)
end

function Versus:answerChallenge(accept: boolean)
	local from = self.challengeFrom
	if not from then
		return
	end
	if accept then
		Audio.playOnce("confirmMenu", 0.7)
		self.resolved = VersusConfig.resolveRandom(self.loadout)
		self.challengeFrom = nil
		self.mode = "searching"
		self.statusText = "STARTING"
		Net.send("challengeAnswer", { from = from, accept = true, loadout = self.resolved })
	else
		Audio.playOnce("cancelMenu", 0.6)
		Net.send("challengeAnswer", { from = from, accept = false })
		self:closeChallenge()
	end
end

function Versus:closeChallenge(keepMode: boolean?)
	self.challengeFrom = nil
	if not keepMode then
		self:stopSearching()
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
	if self.challengeFrom then
		Net.send("challengeAnswer", { from = self.challengeFrom, accept = false })
	end
	if self.picking then
		Net.send("pickLeave")
	end
	Net.send("lobby", { on = false })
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
