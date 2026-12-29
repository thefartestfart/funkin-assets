--!strict
-- Freeplay: a port of Funkin's FreeplayState (funkin.ui.freeplay), opened on top of the
-- main menu like the original's substate.
-- Source read: FunkinCrew/Funkin, game version 0.8.7 (commit 94ee0f2), plus the
-- remaster's own scripts/players/backcards/backcard-boy.hxc and djs/boy.hxc.
--
-- What it does, same as the original:
--  * The pink card slides in, Boy plays his intro at the decks, and when he's done
--    the song backdrop fades in from black, the difficulty slides in, the score, clear %
--    and letter filter appear, and the song capsules jump in from the right.
--  * Up/Down picks a song (holding scrolls after 0.9 s, one every 0.07 s), Home/End jump
--    to the top or bottom. The first capsule is "Random".
--  * Left/Right changes the difficulty (Easy, Normal, Hard, Harder, Nightmare, and any other
--    the songs have); songs without that difficulty leave the list.
--  * Q/E move the letter filter (#, favourites, ALL, A-B ...). F favourites a song.
--  * The album art, its title and the difficulty stars follow the song.
--  * The score and clear % count up to the song's saved best.
--  * Accept: confirm sound, the capsule flickers, the card flashes, Boy plays
--    "confirm", and after the style's start delay (1 s) the screen fades to black and the song starts.
--  * Back: everything slides out and the main menu comes back with its music.
--
-- Not included yet: ranks and their animations, character select, the instrumental picker,
-- mouse and touch controls, the "new song" badges, and the shaders (blur, grey, blend modes).
-- Song previews play once each song's instrumental is uploaded as songs_<id>_Inst (or its _Mix).

local Funkin = script.Parent.Parent
local Engine = Funkin.Engine

-- Roblox's player list (Wins and Streak) takes the TAB key for itself while it's turned on, so
-- Freeplay's "Press [ TAB ] to change characters" never got it. It's turned off while Freeplay
-- is on screen and back on a moment after Freeplay closes.
local StarterGui = game:GetService("StarterGui")
local RunService = game:GetService("RunService")
local playerListHiddenAt = -1
local playerListShown = true
local playerListWatch: RBXScriptConnection? = nil
local function setPlayerList(on: boolean)
	if playerListShown ~= on and pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.PlayerList, on) then
		playerListShown = on
	end
end
local function hidePlayerListThisFrame()
	playerListHiddenAt = os.clock()
	setPlayerList(false)
	if not playerListWatch then
		playerListWatch = RunService.Heartbeat:Connect(function()
			if not playerListShown and os.clock() - playerListHiddenAt > 0.3 then
				setPlayerList(true)
			end
		end)
	end
end
local AssetIds = require(Funkin.AssetIds)
local Assets = require(Engine.Assets)
local AtlasText = require(Engine.AtlasText)
local Audio = require(Engine.Audio)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Controls = require(Engine.Controls)
local MobileControls = require(Engine.MobileControls)
local Preferences = require(Engine.Preferences)
local Save = require(Engine.Save)
local ScreenFx = require(Engine.ScreenFx)
local Sprite = require(Engine.Sprite)
local Config = require(Funkin.Config)
local Parts = require(script.Parts)
local SongData = require(script.SongData)
local SongMenuItem = require(script.SongMenuItem)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local Ease = Clock.Ease
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)

local DEFAULT_DIFFICULTY = "normal"
local DEFAULT_VARIATION = "default"
local DEFAULT_DIFFICULTY_LIST = { "easy", "normal", "hard" }
local DEFAULT_DOTS_GROUP_POS = { 260, 170 }
local FADE_IN_DELAY = 0.25
local BASE_LEVELS = { "tutorial", "week1", "week2", "week3", "week4", "week5", "week6", "week7", "weekend1" }

-- static vars: where freeplay was left last time
-- (Freeplay first opens on the newest update's first song, so the new songs are easy to find)
local rememberedSongId: string? = (require(script.Parent.Parent.Data.NewSongs) :: { string })[1] or "tutorial"
local rememberedDifficulty = DEFAULT_DIFFICULTY
local rememberedVariation = DEFAULT_VARIATION
local rememberedCharacterId = "boy"

-- MathUtil.smoothLerpPrecision and MathUtil.snap
local function smoothLerpPrecision(base: number, target: number, dt: number, duration: number): number
	if dt == 0 then
		return base
	end
	if base == target then
		return target
	end
	return target + math.pow(1 / 100, dt / duration) * (base - target)
end
local function snap(value: number, target: number, threshold: number): number
	if math.abs(value - target) < threshold then
		return target
	end
	return value
end

-- Scoring.tallyCompletion
local function tallyCompletion(tallies: any): number
	if not tallies then
		return 0
	end
	local total = tallies.totalNotes or 0
	if total <= 0 then
		return 0
	end
	local hit = (tallies.sick or 0) + (tallies.good or 0) - (tallies.missed or 0)
	return math.clamp(hit / total, 0, 1)
end

local function resolveGameplay(): (any, string)
	local moduleName = Config.SCREENS.gameplay
	if moduleName then
		local m = script.Parent:FindFirstChild(moduleName)
		if m then
			return require(m) :: any, moduleName
		end
	end
	return require(script.Parent.Placeholder) :: any, "Placeholder"
end

-- an asset ID that's been filled in (not left at 0)
local function hasSoundId(key: string): boolean
	local id = AssetIds.Sounds[key]
	return type(id) == "string" and string.match(id, "%d+") ~= nil and string.match(id, "^rbxassetid://0$") == nil
end

local Freeplay = {}
Freeplay.__index = Freeplay

function Freeplay.new(manager, args: any?)
	local self = setmetatable({}, Freeplay)
	self.manager = manager
	self.args = args or {}
	self.parentMenu = self.args.parentMenu
	self.clock = Clock.new()
	self.camera = { scrollX = 0, scrollY = 0 }
	self.connections = {} :: { RBXScriptConnection }
	self.z = 0

	-- the character Freeplay is for (character select picks it; it's remembered after)
	local charId = self.args.character or rememberedCharacterId
	if not Assets.getData("Players/" .. charId) then
		charId = "boy"
	end
	rememberedCharacterId = charId
	self.characterId = charId
	self.fromCharSelect = self.args.fromCharSelect == true
	-- back from the results screen with a better rank: the rank slam plays on that song's capsule
	self.fromResultsParams = self.args.fromResults
	self.prepForNewRank = self.fromResultsParams ~= nil and self.fromResultsParams.playRankAnim == true
	if self.fromResultsParams then
		rememberedSongId = self.fromResultsParams.songId
		if self.fromResultsParams.difficultyId then
			rememberedDifficulty = self.fromResultsParams.difficultyId
		end
	end
	self.player = Assets.getData("Players/" .. charId) or {}
	self.styleData = Assets.getData("FreeplayStyles/" .. (self.player.freeplayStyle or charId))
		or Assets.getData("FreeplayStyles/boy")
		or {}
	self.currentDifficulty = rememberedDifficulty
	self.rememberedDifficulty = rememberedDifficulty -- what the song list reads
	self.currentVariation = rememberedVariation
	self.uiState = "EnteringFreeplay"

	self.curSelected = 0
	self.capsules = {} :: { any }
	self.songs = {} :: { any } -- nil-free; the Random capsule is always added first
	self.currentFilter = nil :: any
	self.currentFilteredSongs = {} :: { any }
	self.lerpScore, self.intendedScore = 0, 0
	self.lerpCompletion, self.intendedCompletion = 0, 0
	self.spamming, self.spamTimer = false, 0
	self.previewTimers = {} :: { any }
	self.exitMovers = {} :: { { objects: { any }, data: any } }
	self.charSelMovers = {} :: { { objects: { any }, data: any } }
	return self
end

function Freeplay:nextZ(): number
	self.z += 1
	return self.z
end

function Freeplay:canInteract(): boolean
	return self.uiState == "Idle"
end

function Freeplay:addExitMover(objects: { any }, data: any)
	table.insert(self.exitMovers, { objects = objects, data = data })
end

-- exitMoversCharSel: how far things move up when leaving for character select
function Freeplay:addCharSelMover(objects: { any }, data: any)
	table.insert(self.charSelMovers, { objects = objects, data = data })
end

-- a FlxText stand-in that can be tweened like a sprite
local function textObject(parent: Instance, text: string, size: number, font: string, zIndex: number)
	local label = Parts.makeLabel(parent, font, size, WHITE, zIndex)
	label.Text = text
	label.AutomaticSize = Enum.AutomaticSize.XY
	-- setBorderStyle(OUTLINE, WHITE, 2) flashes it; label.Outline turns that on and off
	label.OutlineColor = WHITE
	local obj = {
		label = label,
		x = 0,
		y = 0,
		visible = true,
		alpha = 1,
		width = 0,
		rightAlignWidth = nil :: number?,
		centerWidth = nil :: number?,
	}
	function obj.render(o, _cam)
		label.Visible = o.visible and o.alpha > 0
		label.TextTransparency = 1 - o.alpha
		if o.centerWidth then
			label.AutomaticSize = Enum.AutomaticSize.None
			label.TextXAlignment = Enum.TextXAlignment.Center
			label.Position = UDim2.fromScale(o.x / GAME_W, o.y / GAME_H)
			label.Size = UDim2.fromScale(o.centerWidth / GAME_W, (size * 1.2) / GAME_H)
		elseif o.rightAlignWidth then
			label.AutomaticSize = Enum.AutomaticSize.None
			label.TextXAlignment = Enum.TextXAlignment.Right
			label.Position = UDim2.fromScale(o.x / GAME_W, o.y / GAME_H)
			label.Size = UDim2.fromScale(o.rightAlignWidth / GAME_W, (size * 1.2) / GAME_H)
		else
			label.Position = UDim2.fromScale(o.x / GAME_W, o.y / GAME_H)
		end
	end
	function obj.destroy(_o)
		label:Destroy()
	end
	return obj
end

------------------------------------------------------------------------
-- create()
------------------------------------------------------------------------

function Freeplay:create(layer: Frame)
	local clock = self.clock
	local root = Instance.new("Frame")
	root.Name = "Freeplay"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = 4000
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Parent = layer
	self.root = root
	-- funnyCam's zoom: the whole screen scales around its middle
	local funnyScale = Instance.new("UIScale")
	funnyScale.Parent = root
	self.funnyCam = { zoom = 1, ui = funnyScale, shakeTime = 0, shakeAmount = 0 }

	-- rankCamera: its own layer on top, with the dark backdrop, the capsule being ranked and the sparks
	local rankLayer = Instance.new("Frame")
	rankLayer.Name = "FreeplayRank"
	rankLayer.BackgroundTransparency = 1
	rankLayer.Size = UDim2.fromScale(1, 1)
	rankLayer.AnchorPoint = Vector2.new(0.5, 0.5)
	rankLayer.Position = UDim2.fromScale(0.5, 0.5)
	rankLayer.ZIndex = 4001
	rankLayer.Parent = layer
	self.rankLayer = rankLayer
	local rankScale = Instance.new("UIScale")
	rankScale.Parent = rankLayer
	self.rankCam = { zoom = 1, ui = rankScale }
	local rankBg = Instance.new("Frame")
	rankBg.Name = "RankBg"
	rankBg.BorderSizePixel = 0
	rankBg.BackgroundColor3 = BLACK
	rankBg.Size = UDim2.fromScale(1, 1)
	rankBg.ZIndex = 1
	rankBg.Parent = rankLayer
	self.rankBg = { gui = rankBg, alpha = 0 }
	-- rankCamera.fade: a black cover over the rank camera that fades in or out
	local rankFade = Instance.new("Frame")
	rankFade.Name = "RankFade"
	rankFade.BorderSizePixel = 0
	rankFade.BackgroundColor3 = BLACK
	rankFade.Size = UDim2.fromScale(1, 1)
	rankFade.ZIndex = 100000
	rankFade.Parent = rankLayer
	self.rankFade = { gui = rankFade, alpha = if self.prepForNewRank then 1 else 0 }

	-- songs.push(null) is the Random capsule; then every level's songs in level order
	local levelIds = Assets.listLevelIds()
	table.sort(levelIds, SongData.defaultsThenAlphabetically(BASE_LEVELS))
	local allSongs = {}
	for _, levelId in levelIds do
		local level = Assets.getLevel(levelId)
		if level then
			for _, songId in level.songs or {} do
				local song = SongData.fetchSong(songId)
				if song then
					table.insert(self.songs, SongData.newFreeplaySong(song, levelId, self))
					table.insert(allSongs, song)
				else
					warn("[Funkin] Freeplay: no metadata for song " .. tostring(songId))
				end
			end
		end
	end
	self.allDifficulties = SongData.listAllDifficulties(allSongs, self.player)

	-- the backing card (pink card, scrolling text, glows)
	local cardClass = if self.characterId == "pico" or self.player.freeplayStyle == "pico"
		then Parts.PicoCard
		else Parts.BoyCard
	local card = cardClass.new(self, self.player)
	self.backingCard = card
	-- confirm() tints the backing image, so it has to exist before the card is made
	local style = self.styleData
	local bgPath = style.bgAsset or "freeplay/freeplayBGweek1-boy"
	self.backingImage = Sprite.image(root, bgPath, Color3.fromRGB(0x2A, 0x2A, 0x4A), Vector2.new(821, 720))
	card:create()
	card:exitMovers(function(objects, data)
		self:addExitMover(objects, data)
	end)
	card:charSelMovers(function(objects, data)
		self:addCharSelMover(objects, data)
	end)

	-- the DJ (createFreeplayDJ at (CUTOUT_WIDTH * DJ_POS_MULTI) + 640, 366; boy uses the atlas's own spot)
	local dj = Parts.DJ.new(self, self.player)
	self.dj = dj
	self:addExitMover({ dj.sprite }, { x = -dj.sprite.width * 1.6, speed = 0.5 })

	-- the backdrop starts hidden; the black copy of it slides in from the right first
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
	self:addExitMover({ blackOverlay, backingImage }, { x = GAME_W * 1.5, speed = 0.4, wait = 0 })

	-- difficulty names and their dots
	self.difficultySprites = {} :: { any }
	for _, diffId in self.allDifficulties do
		local s = self:buildDifficultySprite(diffId)
		s.difficultyId = diffId
		s.visible = diffId == DEFAULT_DIFFICULTY
		s.x, s.y = -300, 80
		table.insert(self.difficultySprites, s)
	end
	self:addExitMover(self.difficultySprites, { x = -300, speed = 0.25, wait = 0 })
	self.dots = {} :: { any }
	for _, diffId in self.allDifficulties do
		table.insert(self.dots, Parts.DifficultyDot.new(self, diffId))
	end

	backingImage.zIndex = self:nextZ()

	-- song capsules draw here, each one above the one before
	self.capsuleZ = self:nextZ()
	self.z += 1000

	-- the album art, its title and the difficulty stars
	local albumRoll = Parts.AlbumRoll.new(self)
	albumRoll.visible = false
	albumRoll.exitMover = function(objects, data)
		self:addExitMover(objects, data)
	end
	self:addExitMover({ albumRoll.newAlbumArt, albumRoll.stars }, { x = GAME_W, speed = 0.4, wait = 0 })
	self.albumRoll = albumRoll

	-- the black strip along the top
	local overhang = Parts.box(root, "Overhang", GAME_W, 164, BLACK)
	overhang.y = -164
	self.overhang = overhang

	local fnfHighscore = Sprite.atlas(root, "freeplay/highscore", "HIGH SCORE", Vector2.new(260, 60))
	fnfHighscore.x, fnfHighscore.y = GAME_W - 420, 70
	fnfHighscore:addByPrefix("highscore", "highscore small instance 1", 24, false)
	fnfHighscore.visible = false
	fnfHighscore:updateHitbox()
	fnfHighscore.zIndex = self:nextZ()
	self.fnfHighscore = fnfHighscore
	local function highscoreTimer(delay: number)
		clock:wait(delay, function()
			fnfHighscore:play("highscore", true)
			highscoreTimer(20 + math.random() * 40)
		end)
	end
	highscoreTimer(12 + math.random() * 38)

	local score = Parts.FreeplayScore.new(self, GAME_W - 353, 60, 7, style.numbersAsset)
	score.visible = false
	self.fpScoreDisplay = score

	local clearBox = Sprite.image(root, "freeplay/clearBox", Color3.fromRGB(30, 30, 30), Vector2.new(103, 54))
	clearBox.x, clearBox.y = GAME_W - 115, 65
	clearBox.visible = false
	clearBox.zIndex = self:nextZ()
	self.clearBox = clearBox

	local txtCompletion = AtlasText.new(root, GAME_W - 95, 87, "69", "freeplay-clear")
	txtCompletion.visible = false
	txtCompletion.zIndex = self:nextZ()
	txtCompletion.offsetX = 0
	txtCompletion.baseX = txtCompletion.x
	self.txtCompletion = txtCompletion

	local letterSort = Parts.LetterSort.new(self, 400, 75)
	letterSort.visible = false
	self.letterSort = letterSort
	self:addExitMover({ letterSort }, { y = -100, speed = 0.3 })
	letterSort.changeSelectionCallback = function(str: string)
		local cur = self:currentCapsule()
		local curSong = cur and cur.freeplayData
		if cur then
			cur:setSelected(false)
		end
		if str == "fav" then
			self:generateSongList({ filterType = "FAVORITE" }, true, false)
		elseif str == "ALL" then
			self:generateSongList(nil, true, false)
		elseif str == "#" then
			self:generateSongList({ filterType = "REGEXP", filterData = "0-9" }, true, false)
		else
			self:generateSongList({ filterType = "REGEXP", filterData = str }, true, false)
		end
		if curSong == nil or table.find(self.currentFilteredSongs, curSong) then
			self:changeSelection()
		elseif #self.capsules > 0 then
			self.curSelected = 1
			self:changeSelection()
		end
	end

	self:addExitMover({ score, fnfHighscore, clearBox }, { x = GAME_W, speed = 0.3 })
	self:addExitMover({ txtCompletion }, { x = GAME_W * 1.05, speed = 0.315 })

	-- the arrows either side of the difficulty
	local function selector(x: number, flipped: boolean)
		local s = Sprite.atlas(
			root,
			style.selectorAsset or "freeplay/freeplaySelector",
			if flipped then ">" else "<",
			Vector2.new(40, 60)
		)
		s.x, s.y = x, 80 - 10
		s:addByPrefix("shine", "arrow pointer loop", 24, true)
		s:play("shine")
		s.flipX = flipped
		s.flipped = flipped
		s.visible = false
		s.zIndex = self:nextZ()
		return s
	end
	self.diffSelLeft = selector(20, false)
	self.diffSelRight = selector(325, true)

	overhang.zIndex = self:nextZ()
	self.freeplayTxtBg = Parts.box(root, "FreeplayTextBg", 1, 1, BLACK)
	self.freeplayTxtBg.zIndex = self:nextZ()
	self.freeplayTxtBg.visible = false
	local topLeft = textObject(root, "FREEPLAY", 48, Parts.VCR_FONT, self:nextZ())
	topLeft.x, topLeft.y = 8, 8
	topLeft.visible = false
	topLeft.label.Outline = 2
	self.topLeftCornerText = topLeft
	local textW = Parts.measureText("FREEPLAY", 48, Parts.VCR_FONT)
	self.freeplayTxtBg.width = math.floor(textW + 16 + 0.5)
	self.freeplayTxtBg.height = math.floor(48 * 1.2 + 16 + 0.5)
	self.freeplayTxtBg.x = topLeft.x - 8

	local ostName = textObject(root, Parts.DEFAULT_OST_NAME, 48, Parts.VCR_FONT, self:nextZ())
	ostName.x, ostName.y = 8, 8
	ostName.rightAlignWidth = GAME_W - 16
	ostName.visible = false
	self.ostName = ostName
	self:addExitMover(
		{ overhang, topLeft, ostName, self.freeplayTxtBg },
		{ y = -overhang.height, x = 0, speed = 0.2, wait = 0 }
	)

	-- "Press [ TAB ] to change characters", pulsing at the top
	local hint = textObject(root, "Press [ TAB ] to change characters", 32, Parts.PIXEL_FONT, self:nextZ())
	hint.label.TextColor3 = Parts.rgb(0x5F5F5F)
	hint.label.Outline = 0
	hint.x, hint.y = -40, 18
	hint.centerWidth = GAME_W - 16
	self.charSelectHint = hint
	self.hintTime = 0
	self:addCharSelMover(
		{ overhang, topLeft, ostName, self.freeplayTxtBg, hint },
		{ y = -300, speed = 0.8, wait = 0.1 }
	)
	self:addExitMover({ hint }, { y = -hint.y - 100, speed = 0.2, wait = 0 })

	self.fx = ScreenFx.new(root, 900000)

	-- the black gradient used when going to or from character select
	local grad = Sprite.image(root, "freeplay/transitionGradient", BLACK, Vector2.new(1, 720))
	grad.scaleX = GAME_W / math.max(grad.frameWidth, 1)
	grad.scaleY = GAME_H / math.max(grad.frameHeight, 1)
	grad:updateHitbox()
	grad.x, grad.y = 0, GAME_H
	grad.visible = false
	grad.zIndex = 800000
	self.transitionGradient = grad

	-- rankVignette: the edges flash in the rank's colour at the slam (ADD in the original)
	local vignette = Sprite.image(root, "freeplay/rankVignette", BLACK, Vector2.new(640, 360))
	vignette.scaleX, vignette.scaleY = 2, 2
	vignette:updateHitbox()
	vignette.alpha = 0
	vignette.zIndex = self:nextZ()
	self.rankVignette = vignette
	-- the sparks that burst off the old badge when it's replaced
	local sparks = Sprite.atlas(self.rankLayer, "freeplay/sparks", "", Vector2.new(400, 400))
	sparks:addByPrefix("sparks", "sparks", 24, false)
	sparks.visible = false
	sparks.zIndex = 50
	sparks.scaleX, sparks.scaleY = 0.5, 0.5
	sparks.x, sparks.y = 517, 134
	self.sparks = sparks
	local sparksADD = Sprite.atlas(self.rankLayer, "freeplay/sparksadd", "", Vector2.new(400, 400))
	sparksADD:addByPrefix("sparks add", "sparks add", 24, false)
	sparksADD.visible = false
	sparksADD.zIndex = 51
	sparksADD.scaleX, sparksADD.scaleY = 0.5, 0.5
	sparksADD.x, sparksADD.y = 498, 116
	self.sparksADD = sparksADD

	-- the intro
	if self.fromCharSelect then
		self:enterFromCharSel()
	else
		clock:tweenProps(overhang, { y = -100 }, 0.3, Ease.quartOut)
		clock:tweenProps(blackOverlay, { x = backingImage.x }, 0.7, Ease.quintOut)
		hint.y -= 100
		clock:tweenProps(hint, { y = 18 }, 0.8, Ease.quartOut)
	end

	self:generateSongList(nil, true)

	if self.fromCharSelect then
		dj.onIntroDone = nil
		self:onDJIntroDone()
		albumRoll:skipIntro()
	elseif dj.sprite.data then
		dj.onIntroDone = function()
			self:onDJIntroDone()
		end
	else
		-- no DJ uploaded yet: same as the original with no DJ
		self:onDJIntroDone()
	end
end

function Freeplay:buildDifficultySprite(diffId: string): any
	-- DifficultySprite: freeplay/freeplay<diff>, dropping "-suffix" parts until one exists
	local assetId = diffId
	while
		not Assets.hasData("Atlases", "freeplay/freeplay" .. assetId)
		and not Assets.hasData("Images", "freeplay/freeplay" .. assetId)
	do
		local parts = string.split(assetId, "-")
		table.remove(parts)
		if #parts == 0 then
			break
		end
		assetId = table.concat(parts, "-")
	end
	local path = "freeplay/freeplay" .. assetId
	-- a mod difficulty with no picture of its own (Maniac) shows its name instead, as intended
	Assets.expectMissing(path)
	local s
	if Assets.hasData("Atlases", path) then
		s = Sprite.atlas(self.root, path, string.upper(diffId), Vector2.new(203, 60))
		s:addByPrefix("idle", "idle0", 24, true)
		if Preferences.flashingLights then
			s:play("idle")
		end
	else
		s = Sprite.image(self.root, path, Color3.fromRGB(30, 30, 30), Vector2.new(203, 60), string.upper(diffId))
	end
	s.zIndex = self:nextZ()
	return s
end

function Freeplay:currentCapsule(): any
	return self.capsules[self.curSelected + 1]
end

function Freeplay:currentDifficultySprite(): any
	for _, s in self.difficultySprites do
		if s.difficultyId == self.currentDifficulty then
			return s
		end
	end
	return nil
end

function Freeplay:setDifficulty(diff: string)
	self.currentDifficulty = diff
	self.rememberedDifficulty = diff
end

------------------------------------------------------------------------
-- onDJIntroDone
------------------------------------------------------------------------

function Freeplay:onDJIntroDone()
	local clock = self.clock
	if self.uiState ~= "Interacting" then
		self.uiState = "Idle"
	end
	local albumRoll = self.albumRoll
	albumRoll:playIntro()
	local cur = self:currentCapsule()
	local data = cur and cur.freeplayData
	albumRoll:setAlbumId(data and data.data:getAlbumId(self.currentDifficulty, self.currentVariation))
	-- no album for the random capsule: keep the roll hidden rather than show the placeholder
	if albumRoll.albumId == nil then
		albumRoll.visible = false
	end

	if self.parentMenu and self.parentMenu.setPersistentDraw then
		self.parentMenu:setPersistentDraw(false)
	end
	clock:tweenColor(self.backingImage, 0.6, BLACK, WHITE, Ease.expoOut, function()
		self.blackOverlay.visible = false
	end)

	local current = self:currentDifficultySprite()
	for _, diff in self.difficultySprites do
		clock:cancelTweensOf(diff)
		clock:tweenProps(diff, { x = 90 }, 0.6, Ease.quartOut)
		diff.y = 80
		diff.visible = diff == current
	end

	self.diffSelLeft.visible = true
	self.diffSelRight.visible = true
	self.letterSort.visible = true
	self:addExitMover({ self.diffSelLeft, self.diffSelRight }, { x = -self.diffSelLeft.width * 2, speed = 0.26 })

	clock:wait(1 / 24, function()
		self.fnfHighscore.visible = true
		self.topLeftCornerText.visible = true
		self.freeplayTxtBg.visible = true
		self.ostName.visible = true
		self:updateOSTName(true)
		self.fpScoreDisplay.visible = true
		self.fpScoreDisplay:setScore(0)
		self.clearBox.visible = true
		self.txtCompletion.visible = true
		self.intendedCompletion = 0
		clock:wait(1.5 / 24, function()
			self.topLeftCornerText.label.Outline = 0
			self:changeSelection()
		end)
	end)

	self.backingImage.visible = true
	self.backingCard:introDone()

	if self.prepForNewRank and self.fromResultsParams then
		self:rankAnimStart(self.fromResultsParams, self:currentCapsule())
		albumRoll:skipIntro()
		albumRoll:showStars()
	end

	local index = table.find(self.allDifficulties, self.currentDifficulty) or 0
	self:refreshDots(5, index - 1, index - 1)
	self:fadeDots(true)
end

------------------------------------------------------------------------
-- the rank slam (FreeplayState.rankAnimStart, rankDisplayNew, rankAnimSlam)
------------------------------------------------------------------------

-- IntervalShake.shake: every interval the object jumps to a random spot around where it was,
-- by up to intensity times its width, the intensity easing from start to end
local function intervalShake(
	clock,
	obj: any,
	width: number,
	duration: number,
	interval: number,
	startI: number,
	endI: number,
	ease: ((number) -> number)?,
	onDone: (() -> ())?
)
	local baseX, baseY = obj.x, obj.y
	local elapsed = 0
	local loops = math.floor(duration / interval)
	clock:timer(interval, loops, function(_, left)
		elapsed += interval
		local scale = elapsed / duration
		if ease then
			scale = 1 - ease(scale)
		end
		local cur = endI + (startI - endI) * scale
		obj.x = baseX + (math.random() * 2 - 1) * cur * width
		obj.y = baseY + (math.random() * 2 - 1) * cur * width
		if left == 0 then
			obj.x, obj.y = baseX, baseY
			if onDone then
				onDone()
			end
		end
	end)
end

-- rankCamera.fade(black, duration, fadeIn): the black cover goes from shown to clear
function Freeplay:rankFadeIn(duration: number)
	self.clock:cancelTweensOf(self.rankFade)
	self.rankFade.alpha = 1
	self.clock:tweenProps(self.rankFade, { alpha = 0 }, duration)
end

function Freeplay:rankAnimStart(fromResults: any, capsuleToRank: any)
	if not capsuleToRank then
		return
	end
	local clock = self.clock
	self.uiState = "Interacting"
	capsuleToRank.sparkle.alpha = 0
	rememberedSongId = fromResults.songId
	rememberedDifficulty = fromResults.difficultyId or rememberedDifficulty
	capsuleToRank.fakeRanking.visible = true
	capsuleToRank.fakeRanking.alpha = 0

	self:changeSelection()
	self:changeDiff()

	if fromResults.newRank == "SHIT" then
		self.dj:fistPumpLossIntro()
	else
		self.dj:fistPumpIntro()
	end

	self:rankFadeIn(0.5)
	Audio.fadeOut(0.01, 0)
	self.rankBg.alpha = 1

	if fromResults.oldRank ~= nil then
		SongMenuItem.setRank(capsuleToRank.fakeRanking, fromResults.oldRank)
		SongMenuItem.setRank(capsuleToRank.fakeBlurredRanking, fromResults.oldRank)
		self.sparksADD.color = SongMenuItem.rankColor(fromResults.oldRank)
		capsuleToRank.fakeRanking.alpha = 1
	end

	capsuleToRank.doLerp = false
	self.originalPosX, self.originalPosY = 320.488, 235.6
	capsuleToRank.ranking.visible = false
	capsuleToRank.blurredRanking.visible = false

	local rc, fc = self.rankCam, self.funnyCam
	rc.zoom = 1.85
	clock:tweenProps(rc, { zoom = 1.8 }, 0.6, Ease.sineIn)
	fc.zoom = 1.15
	clock:tweenProps(fc, { zoom = 1.1 }, 0.6, Ease.sineIn)

	-- capsuleToRank.cameras = [rankCamera]
	capsuleToRank.gui.Parent = self.rankLayer
	capsuleToRank.gui.ZIndex = 10
	self.rankingCapsule = capsuleToRank
	local w = capsuleToRank.capsuleWidth * 0.8
	local h = capsuleToRank.capsuleHeight * 0.8
	capsuleToRank.x, capsuleToRank.y = (GAME_W / 2) - (w / 2), (GAME_H / 2) - (h / 2)

	clock:wait(0.5, function()
		self:rankDisplayNew(fromResults, capsuleToRank)
	end)
end

function Freeplay:rankDisplayNew(fromResults: any, capsuleToRank: any)
	local clock = self.clock
	local ranking, blurred = capsuleToRank.ranking, capsuleToRank.blurredRanking
	ranking.visible = true
	blurred.visible = true
	local icon = fromResults and fromResults.newRank and SongMenuItem.RANK_ICON[fromResults.newRank]
	ranking.rank, blurred.rank = fromResults.newRank, fromResults.newRank
	for _, r in { ranking, blurred } do
		if icon then
			r:play(icon, true)
		end
		r.scaleX, r.scaleY = 20, 20
		clock:tweenProps(r, { scaleX = 0.9, scaleY = 0.9 }, 0.1)
	end

	clock:wait(0.1, function()
		capsuleToRank.fakeRanking.visible = false
		capsuleToRank.fakeBlurredRanking.visible = false
		if fromResults.oldRank ~= nil then
			local sparks, add = self.sparks, self.sparksADD
			sparks.visible = true
			add.visible = true
			sparks:play("sparks", true)
			add:play("sparks add", true)
			sparks:centerOrigin()
			add:centerOrigin()
			sparks.onFinish = function()
				sparks.visible = false
				add.visible = false
			end
		end
		local rank = fromResults.newRank
		if rank == "SHIT" then
			Audio.playOnce("ranks_rankinbad")
		elseif rank == "PERFECT" or rank == "PERFECT_GOLD" then
			Audio.playOnce("ranks_rankinperfect")
		else
			Audio.playOnce("ranks_rankinnormal")
		end
		local rc = self.rankCam
		clock:cancelTweensOf(rc)
		rc.zoom = 1.3
		clock:tweenProps(rc, { zoom = 1.5 }, 0.3, Ease.backInOut)
		capsuleToRank.x -= 10
		capsuleToRank.y -= 20
		clock:cancelTweensOf(self.funnyCam)
		clock:tweenProps(self.funnyCam, { zoom = 1.05 }, 0.3, Ease.elasticOut)
		capsuleToRank.angle = -3
		clock:tweenProps(capsuleToRank, { angle = 0 }, 0.5, Ease.backOut)
		intervalShake(clock, capsuleToRank, capsuleToRank.capsuleWidth * 0.8, 0.3, 1 / 30, 0.1, 0, Ease.quadOut)
	end)

	clock:wait(0.4, function()
		clock:cancelTweensOf(self.funnyCam)
		clock:tweenProps(self.funnyCam, { zoom = 1 }, 0.8, Ease.sineIn)
		clock:tweenProps(self.rankCam, { zoom = 1.2 }, 0.8, Ease.backIn)
		clock:tweenProps(
			capsuleToRank,
			{ x = self.originalPosX - 7, y = self.originalPosY - 80 },
			0.8 + 0.5,
			Ease.quartIn
		)
	end)

	clock:wait(0.6, function()
		self:rankAnimSlam(fromResults, capsuleToRank)
	end)
end

function Freeplay:rankAnimSlam(fromResults: any, capsuleToRank: any)
	local clock = self.clock
	clock:tweenProps(self.rankBg, { alpha = 0 }, 0.5, Ease.expoIn)
	local rank = fromResults and fromResults.newRank
	local slamSound = ({
		SHIT = "ranks_loss",
		GOOD = "ranks_good",
		GREAT = "ranks_great",
		EXCELLENT = "ranks_excellent",
		PERFECT = "ranks_perfect",
		PERFECT_GOLD = "ranks_perfect",
	})[rank or ""] or "ranks_loss"
	Audio.playOnce(slamSound)

	clock:tweenProps(capsuleToRank, { targetX = self.originalPosX, targetY = self.originalPosY }, 0.5, Ease.expoOut)
	clock:wait(0.5, function()
		self.funnyCam.shakeTime, self.funnyCam.shakeAmount = 0.35, 0.0045
		if rank == "SHIT" then
			self.dj:fistPumpLoss()
		else
			self.dj:fistPump()
		end
		local rc, fc = self.rankCam, self.funnyCam
		clock:cancelTweensOf(rc)
		clock:cancelTweensOf(fc)
		rc.zoom = 0.8
		fc.zoom = 0.8
		clock:tweenProps(rc, { zoom = 1 }, 1, Ease.elasticOut)
		clock:tweenProps(fc, { zoom = 1 }, 0.8, Ease.elasticOut)

		for i, capsule in self.capsules do
			local index = i - 1
			local distFromSelected = math.abs(index - self.curSelected) - 1
			if distFromSelected < 5 then
				if index == self.curSelected then
					clock:cancelTweensOf(capsule)
					capsule:fadeAnim(rank)
					local v = self.rankVignette
					v.color = capsule:getTrailColor()
					v.alpha = 1
					clock:tweenProps(v, { alpha = 0 }, 0.6, Ease.expoOut)
					capsule.doLerp = false
					capsule.x, capsule.y = self.originalPosX, self.originalPosY
					intervalShake(
						clock,
						capsule,
						capsule.capsuleWidth * 0.8,
						0.6,
						1 / 24,
						0.12,
						0,
						Ease.quadOut,
						function()
							capsule.doLerp = true
							-- capsule.cameras = [funnyCam]
							capsule.gui.Parent = self.root
							capsule.gui.ZIndex = self.capsuleZ + i
							if self.rankingCapsule == capsule then
								self.rankingCapsule = nil
							end
							-- now the menu can be used
							self.uiState = "Idle"
							capsule.sparkle.alpha = 0.7
							self:playCurSongPreview(capsule)
						end
					)
					clock:tweenProps(capsule, { angle = 0 }, 0.5, Ease.backOut)
				else
					clock:wait(distFromSelected / 20, function()
						capsule.doLerp = false
						capsule.angle = (math.random() * 2 - 1) * (10 - distFromSelected * 2)
						clock:tweenProps(capsule, { angle = 0 }, 0.5, Ease.backOut)
						intervalShake(
							clock,
							capsule,
							capsule.capsuleWidth * 0.8,
							0.6,
							1 / 24,
							0.12 / (distFromSelected + 1),
							0,
							Ease.quadOut,
							function()
								capsule.doLerp = true
							end
						)
					end)
				end
			end
		end
	end)

	clock:wait(2, function()
		self.prepForNewRank = false
	end)
end

------------------------------------------------------------------------
-- the song list
------------------------------------------------------------------------

function Freeplay:sortSongs(songsToFilter: { any }, filter: any): { any }
	local function byName(a, b)
		return string.lower(a.data.songName) < string.lower(b.data.songName)
	end
	local out = {}
	if filter.filterType == "REGEXP" then
		-- new EReg('^[' + filterData + '].*', 'i'): the first letter is in the given range(s)
		local class = "^[" .. string.gsub(filter.filterData, "[%%%]%^]", "%%%0") .. "]"
		for _, s in songsToFilter do
			local name = string.lower(s.data.songName)
			if string.match(name, string.lower(class)) then
				table.insert(out, s)
			end
		end
		table.sort(out, byName)
	elseif filter.filterType == "STARTSWITH" then
		for _, s in songsToFilter do
			local prefix = filter.filterData or ""
			if string.sub(string.lower(s.data.songName), 1, #prefix) == prefix then
				table.insert(out, s)
			end
		end
	elseif filter.filterType == "FAVORITE" then
		for _, s in songsToFilter do
			if s:isFav() then
				table.insert(out, s)
			end
		end
	else
		return songsToFilter
	end
	return out
end

local function sameSongs(a: { any }, b: { any }): boolean
	if #a ~= #b then
		return false
	end
	for _, s in a do
		if not table.find(b, s) then
			return false
		end
	end
	return true
end

function Freeplay:generateSongList(filter: any, force: boolean?, onlyIfChanged: boolean?, noJumpIn: boolean?)
	if onlyIfChanged == nil then
		onlyIfChanged = true
	end
	local tempSongs = self.songs
	if filter ~= nil then
		tempSongs = self:sortSongs(tempSongs, filter)
	end
	-- the newest update's songs (Data/NewSongs) come first, newest first, and stay on every
	-- difficulty; the rest keep their order and need the picked difficulty
	local newOnes, kept = {}, {}
	for _, song in tempSongs do
		local vars = song.data:getVariationsByCharacter(self.player)
		local at = table.find(SongData.NEW_SONGS, song.data.id)
		if at and #song.data:listDifficulties(vars) > 0 then
			table.insert(newOnes, { at = at, song = song })
		elseif table.find(song.data:listDifficulties(vars), self.currentDifficulty) then
			table.insert(kept, song)
		end
	end
	table.sort(newOnes, function(a, b)
		return a.at < b.at
	end)
	for i = #newOnes, 1, -1 do
		table.insert(kept, 1, newOnes[i].song)
	end
	tempSongs = kept

	if onlyIfChanged and sameSongs(tempSongs, self.currentFilteredSongs) then
		for _, capsule in self.capsules do
			if not noJumpIn then
				capsule:initPosition(GAME_W, 0)
				capsule:initJumpIn(0, force)
			end
		end
		return
	end

	self.currentFilter = filter
	self.currentFilteredSongs = tempSongs
	self.curSelected = 0
	for _, c in self.capsules do
		c:destroy()
	end
	table.clear(self.capsules)

	local randomCapsule = SongMenuItem.new(self, self.capsuleZ + 1)
	randomCapsule:initRandom()
	randomCapsule.onConfirm = function()
		self:capsuleOnOpenRandom(randomCapsule)
	end
	if noJumpIn then
		randomCapsule:forcePosition()
	else
		randomCapsule:initJumpIn(0, force)
	end
	table.insert(self.capsules, randomCapsule)

	for i, song in tempSongs do
		local item = SongMenuItem.new(self, self.capsuleZ + 1 + i)
		item:initPosition(GAME_W, 0)
		item:initData(song, i)
		item.onConfirm = function()
			self:capsuleOnOpenDefault(item)
		end
		item.y = item:intendedY(i) + 10
		item.targetX = item.x
		item.capsule.alpha = 0.5
		if noJumpIn then
			item:forcePosition()
		else
			item:initJumpIn(0, force)
		end
		table.insert(self.capsules, item)
	end

	self:rememberSelection()
	self:changeSelection()
	for _, c in self.capsules do
		c:refreshDisplay()
	end
end

function Freeplay:rememberSelection()
	if rememberedSongId ~= nil then
		self.curSelected = 0
		for i, song in self.currentFilteredSongs do
			if song.data.id == rememberedSongId then
				self.curSelected = i
				break
			end
		end
	end
	self:setDifficulty(rememberedDifficulty)
	self.currentVariation = rememberedVariation
end

------------------------------------------------------------------------
-- difficulty dots
------------------------------------------------------------------------

function Freeplay:fadeDots(fadeIn: boolean)
	for _, dot in self.dots do
		if fadeIn then
			dot:fadeIn()
		else
			dot:fadeOut()
		end
	end
end

-- index and prevIndex count from 0, like the original
function Freeplay:refreshDots(amount: number, index: number, prevIndex: number)
	local distance = 30
	local groupOffset = 14.7
	local shiftAmt = (distance * amount) / 2
	local cur = self:currentCapsule()
	local daSong = cur and cur.freeplayData
	local maxDotsPerRow = 8
	local count = #self.dots
	local groupX = DEFAULT_DOTS_GROUP_POS[1] - groupOffset * (math.min(count, maxDotsPerRow) - 1)
	local curRow, curDot = 0, 0
	for i0 = 0, count - 1 do
		local dot = self.dots[i0 + 1]
		local diffId = dot.difficultyId
		local targetState = if i0 == index then "SELECTED" elseif i0 == prevIndex then "DESELECTING" else "DESELECTED"
		local targetType = if diffId == "harder" or diffId == "nightmare" then "HARDER" else "NORMAL"
		dot.visible = true
		dot.x = (groupX + distance * curDot) - shiftAmt
		dot.y = DEFAULT_DOTS_GROUP_POS[2] + distance * curRow
		curDot += 1
		if curDot >= maxDotsPerRow then
			curDot = 0
			curRow += 1
		end
		if daSong then
			local vars = daSong.data:getVariationsByCharacter(self.player)
			if not daSong.data:hasDifficulty(diffId, daSong.data:getFirstValidVariation(diffId, vars)) then
				targetType = "INACTIVE"
			end
		end
		if i0 > amount - 1 and amount ~= 5 then
			dot.visible = false
		end
		dot:updateState(targetType, targetState)
	end
end

function Freeplay:updateOSTName(forceAnimation: boolean?)
	local newName = self.albumRoll:getOSTNameOverride() or ""
	local ost = self.ostName
	if forceAnimation or ost.label.Text ~= newName then
		ost.label.Text = newName
		ost.label.Outline = 2
		self.clock:wait(1.5 / 24, function()
			ost.label.Outline = 0
		end)
	end
end

------------------------------------------------------------------------
-- selection and difficulty
------------------------------------------------------------------------

function Freeplay:changeSelection(change: number?)
	local delta = change or 0
	-- a change of song ends the rank slam's hold on the previews
	if delta ~= 0 and self.prepForNewRank then
		self.prepForNewRank = false
	end
	local prevSelected = self.curSelected
	local count = #self.capsules
	self.curSelected += delta
	if self.curSelected < 0 then
		self.curSelected = count - 1
	end
	if self.curSelected >= count then
		self.curSelected = 0
	end
	if not self.prepForNewRank and self.curSelected ~= prevSelected then
		Audio.playOnce("scrollMenu", 0.4)
	end

	local cur = self:currentCapsule()
	if not cur then
		return
	end
	local songId = if cur.freeplayData then cur.freeplayData.data.id else ""
	local songScore = Save.getSongScore(songId, self.currentDifficulty, self.currentVariation)
	self.intendedScore = if songScore then songScore.score else 0
	self.intendedCompletion = tallyCompletion(songScore and songScore.tallies)
	rememberedSongId = if cur.freeplayData then cur.freeplayData.data.id else nil
	if cur.freeplayData == nil then
		self.albumRoll:setAlbumId(nil)
	end

	self:changeDiff()
	cur = self:currentCapsule()
	cur:refreshDisplay(cur.freeplayData == nil)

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

	if #self.capsules > 0 and not self.prepForNewRank and self:canInteract() then
		if Audio.music then
			Audio.music:Pause()
		end
		self.clock:wait(FADE_IN_DELAY, function()
			self:playCurSongPreview(cur)
		end)
		cur:setSelected(true)
	end

	self.backingCard:onCapsuleSelected(cur.freeplayData and cur.freeplayData.levelId)
end

-- the song nearest the current one that has the difficulty
function Freeplay:findClosestDiff(diff: string): number
	local closestIndex = 0
	for index0 = 0, #self.capsules - 1 do
		local song = self.capsules[index0 + 1].freeplayData
		if song then
			local vars = song.data:getVariationsByCharacter(self.player)
			local d = song.data:getDifficulty(diff, nil, vars)
			local c = self.curSelected - index0
			if
				d
				and d.difficulty == diff
				and (math.abs(c) < math.abs(closestIndex - self.curSelected) or closestIndex == 0)
			then
				closestIndex = index0
			end
		end
	end
	return closestIndex
end

function Freeplay:changeDiff(change: number?, force: boolean?)
	local delta = change or 0
	local clock = self.clock

	for _, diff in self.difficultySprites do
		if diff.difficultyId == self.currentDifficulty and delta ~= 0 then
			diff.visible = true
			local newX = if delta > 0 then -320 else 500
			self.uiState = "Interacting"
			clock:cancelTweensOf(diff)
			clock:tweenProps(diff, { x = newX }, 0.2, Ease.circInOut, function()
				self.uiState = "Idle"
				diff.x = 90
				diff.visible = false
			end)
			break
		end
	end

	if delta ~= 0 then
		Audio.playOnce("scrollMenu", 0.4)
	end

	local previousVariation = self.currentVariation
	local cur = self:currentCapsule()
	local daSong = cur and cur.freeplayData
	if cur then
		cur:setSelected(false)
	end
	local characterVariations = if daSong
		then daSong.data:getVariationsByCharacter(self.player)
		else { DEFAULT_VARIATION }
	local difficultiesAvailable = self.allDifficulties
	local songDifficulties = if daSong
		then daSong.data:listDifficulties(characterVariations)
		else DEFAULT_DIFFICULTY_LIST

	local index = (table.find(difficultiesAvailable, self.currentDifficulty) or 0) - 1
	local prevIndex = index
	if index == -1 then
		index = (table.find(difficultiesAvailable, DEFAULT_DIFFICULTY) or 1) - 1
	end
	index += delta
	if index < 0 then
		index = #difficultiesAvailable - 1
	end
	if index >= #difficultiesAvailable then
		index = 0
	end
	self:setDifficulty(difficultiesAvailable[index + 1])

	-- (the newest update's songs are listed on every difficulty, so the selection stays on them and
	-- the list scrolls past them; picking one plays its own difficulty, see capsuleOnOpenDefault)
	if daSong and not daSong:isNew() and not table.find(songDifficulties, self.currentDifficulty) then
		self.curSelected = self:findClosestDiff(self.currentDifficulty)
		cur = self:currentCapsule()
		daSong = cur and cur.freeplayData
		rememberedSongId = daSong and daSong.data.id
		characterVariations = if daSong
			then daSong.data:getVariationsByCharacter(self.player)
			else { DEFAULT_VARIATION }
	end

	for _, variation in characterVariations do
		if daSong and daSong.data:hasDifficulty(self.currentDifficulty, variation) then
			self.currentVariation = variation
			rememberedVariation = variation
			break
		end
	end

	if daSong then
		local songScore = Save.getSongScore(daSong.data.id, self.currentDifficulty, self.currentVariation)
		self.intendedScore = if songScore then songScore.score else 0
		self.intendedCompletion = math.max(0, tallyCompletion(songScore and songScore.tallies))
		rememberedDifficulty = self.currentDifficulty
		self:generateSongList(self.currentFilter, false, true, true)
		-- the list may have been rebuilt, so look the capsule up again
		local now = self:currentCapsule()
		if delta ~= 0 and now then
			now:refreshDisplay(not self.prepForNewRank)
		end
	else
		self.intendedScore = 0
		self.intendedCompletion = 0
		rememberedDifficulty = self.currentDifficulty
		self:generateSongList(self.currentFilter, false, true, true)
	end
	if self.intendedCompletion ~= self.intendedCompletion then
		self.intendedCompletion = 0
	end

	for _, diffSprite in self.difficultySprites do
		local isCurrent = diffSprite.difficultyId == self.currentDifficulty
		if delta == 0 then
			diffSprite.visible = isCurrent
		end
		if isCurrent and delta ~= 0 then
			clock:cancelTweensOf(diffSprite)
			diffSprite.x = if delta > 0 then 500 else -320
			clock:tweenProps(diffSprite, { x = 90 }, 0.2, Ease.circInOut)
			diffSprite.offsetY += 5
			diffSprite.alpha = 0.5
			clock:wait(1 / 24, function()
				diffSprite.alpha = 1
				diffSprite:updateHitbox()
				diffSprite.visible = true
			end)
		end
	end

	self:refreshDots(5, index, prevIndex)

	if delta ~= 0 or force then
		for _, capsule in self.capsules do
			if capsule.freeplayData then
				capsule:initData(capsule.freeplayData)
				capsule:checkClip()
			end
		end
		if self.currentVariation ~= previousVariation then
			self:playCurSongPreview()
		end
	end

	local newAlbumId = daSong and daSong.data:getAlbumId(self.currentDifficulty, self.currentVariation)
	if self.albumRoll.albumId ~= newAlbumId and (self.currentVariation ~= previousVariation or self:canInteract()) then
		self.albumRoll:setAlbumId(newAlbumId)
		self.albumRoll:skipIntro()
	end
	self:updateOSTName()
	local d = daSong and daSong.data:getDifficulty(self.currentDifficulty, self.currentVariation)
	self.albumRoll:setDifficultyStars(d and d.difficultyRating or 0)
	cur = self:currentCapsule()
	if cur then
		cur:setSelected(true)
	end
end

------------------------------------------------------------------------
-- favourites
------------------------------------------------------------------------

function Freeplay:favoriteSong()
	local cap = self:currentCapsule()
	local target = cap and cap.freeplayData
	if not target then
		return
	end
	local clock = self.clock
	local isFav = target:toggleFavorite()
	self.uiState = "Interacting"
	cap.doLerp = false
	local dir = if isFav then -5 else 5
	if isFav then
		cap.favIcon.visible = true
		cap.favIcon:play("fav", true)
		Audio.playOnce("fav", 1)
		cap:checkClip()
		cap:setSelected(true)
		cap:updateSelected()
	else
		-- play('fav', true, reversed, 9): the heart empties out
		local fav = cap.favIcon
		local anim = fav.curAnim
		if anim and #anim.frames > 1 then
			local frames = anim.frames
			local i = math.min(10, #frames)
			clock:timer(1 / 24, i - 1, function()
				i -= 1
				if frames[i] then
					fav:_setFrame(frames[i])
				end
			end)
		end
		Audio.playOnce("unfav", 1)
		clock:wait(0.2, function()
			cap.favIcon.visible = false
			cap:checkClip()
			cap:setSelected(true)
			cap:updateSelected()
		end)
	end
	local startY = cap.y
	clock:tweenProps(cap, { y = startY + dir }, 0.1, Ease.expoOut)
	clock:wait(0.1, function()
		clock:tweenProps(cap, { y = startY }, 0.1, Ease.expoIn, function()
			cap.doLerp = true
			self.uiState = "Idle"
		end)
	end)
end

------------------------------------------------------------------------
-- previews
------------------------------------------------------------------------

function Freeplay:clearPreviews()
	for _, t in self.previewTimers do
		t:cancel()
	end
	table.clear(self.previewTimers)
end

function Freeplay:playCurSongPreview(capsule: any?)
	local cap = capsule or self:currentCapsule()
	local previewVolume = 0.7
	self:clearPreviews()
	Audio.stopMusic()
	if self.curSelected == 0 then
		Audio.playMusic("freeplayRandom", { startingVolume = 0, overrideExisting = true, restartTrack = false })
		Audio.fadeIn(2, 0, previewVolume)
		return
	end
	if not cap or not cap.selected or not cap.freeplayData then
		return
	end
	local song = cap.freeplayData
	-- the uploaded instrumental is songs_<song>_Inst[-<variation>]; a song that comes as
	-- one mixed file (songs_<song>_Mix[-<variation>]) previews that instead
	local base = "songs_" .. song.data.id .. "_"
	local suffix = if song:curVariation() ~= DEFAULT_VARIATION then "-" .. song:curVariation() else ""
	local key = base .. "Inst"
	-- the separate instrumental comes first: those files are older and already approved
	for _, candidate in { base .. "Inst" .. suffix, base .. "Mix" .. suffix } do
		if hasSoundId(candidate) then
			key = candidate
			break
		end
	end
	if not hasSoundId(key) then
		return -- the instrumental isn't uploaded yet
	end
	Audio.playMusic(key, { startingVolume = 0, overrideExisting = true, restartTrack = true, looped = false })
	local sound = Audio.music
	if not sound then
		return
	end
	local startPart, endPart = song:previewTimes()
	local function begin()
		local length = sound.TimeLength
		if length <= 0 then
			return
		end
		sound.TimePosition = startPart * length
		Audio.fadeIn(2, 0, previewVolume)
		local playFor = (endPart - startPart) * length
		table.insert(
			self.previewTimers,
			self.clock:wait(math.max(playFor - 2, 0), function()
				Audio.fadeOut(2, 0)
			end)
		)
		table.insert(
			self.previewTimers,
			self.clock:wait(playFor, function()
				self:playCurSongPreview()
			end)
		)
	end
	if sound.IsLoaded then
		begin()
	else
		local conn
		conn = sound.Loaded:Connect(function()
			conn:Disconnect()
			if Audio.music == sound then
				begin()
			end
		end)
		table.insert(self.connections, conn)
	end
end

------------------------------------------------------------------------
-- picking a song
------------------------------------------------------------------------

function Freeplay:capsuleOnOpenRandom(_randomCapsule: any)
	local available = {}
	for _, cap in self.capsules do
		if cap.freeplayData then
			table.insert(available, cap)
		end
	end
	if #available == 0 then
		self.uiState = "Idle"
		Audio.playOnce("cancelMenu")
		return
	end
	self.uiState = "Exiting"
	-- the instrumental picker isn't built, so this takes the default instrumental like
	-- the original does before the picker is used
	local target = available[math.random(1, #available)]
	self.curSelected = (table.find(self.capsules, target) or 1) - 1
	self:changeSelection()
	self:capsuleOnConfirmDefault(target)
end

function Freeplay:capsuleOnOpenDefault(cap: any)
	local song = cap.freeplayData
	if not song then
		return
	end
	local d = song.data:getDifficulty(self.currentDifficulty, self.currentVariation)
	if not d and song:isNew() then
		-- a new song shown on a difficulty it doesn't have plays its own first difficulty
		local vars = song.data:getVariationsByCharacter(self.player)
		local diff = song.data:listDifficulties(vars)[1]
		if diff then
			for _, variation in vars do
				if song.data:hasDifficulty(diff, variation) then
					self:setDifficulty(diff)
					self.currentVariation = variation
					d = song.data:getDifficulty(diff, variation)
					break
				end
			end
		end
	end
	if not d then
		warn("[Funkin] Freeplay: no difficulty " .. self.currentDifficulty .. " for " .. song.data.id)
		self.uiState = "Idle"
		return
	end
	self:capsuleOnConfirmDefault(cap)
end

function Freeplay:capsuleOnConfirmDefault(cap: any)
	-- a Freeplay challenge: the pick goes to the challenge instead of starting the song
	local Challenge = require(Funkin.Versus.Challenge) :: any
	if Challenge.isPicking() then
		local song = cap.freeplayData
		if song then
			Audio.playOnce("confirmMenu")
			local cur = self:currentCapsule()
			if cur then
				cur:confirm()
			end
			local name = song.data.songName or song.data.id
			pcall(function()
				name = song:fullSongName() or name
			end)
			Challenge.choose({
				songId = song.data.id,
				variation = self.currentVariation or "default",
				difficulty = self.currentDifficulty,
				name = name,
			})
		end
		self.uiState = "Idle"
		return
	end
	self.uiState = "Exiting"
	local clock = self.clock
	local song = cap.freeplayData
	Audio.playOnce("confirmMenu")
	self.dj:onConfirm()
	local cur = self:currentCapsule()
	cur:forcePosition()
	cur:confirm()
	self.backingCard:confirm()
	self:fadeDots(false)

	local args = {
		isStoryMode = false,
		songId = song.data.id,
		playlist = { song.data.id },
		campaignId = song.levelId,
		difficulty = self.currentDifficulty,
		variation = self.currentVariation,
		title = "GAMEPLAY", -- for the "not built yet" screen
	}
	clock:wait(self.styleData.startDelay or 1, function()
		self.fx:fade(BLACK, 0.2, false, function()
			Audio.stopMusic()
			local screen = resolveGameplay()
			self.manager:switch(screen, args)
		end)
	end)
end

------------------------------------------------------------------------
-- leaving
------------------------------------------------------------------------

function Freeplay:goBack()
	if not self:canInteract() then
		return
	end
	-- (leaving Freeplay leaves a challenge's song pick)
	local Challenge = require(Funkin.Versus.Challenge) :: any
	Challenge.leave()
	self.uiState = "Exiting"
	local clock = self.clock
	clock:clear()
	self.dj.onIntroDone = nil
	Audio.playOnce("cancelMenu")
	self.backingCard:disappear()
	self:fadeDots(false)

	local longest = 0
	for _, mover in self.exitMovers do
		local data = mover.data
		for _, obj in mover.objects do
			local props = {}
			props.x = if data.x ~= nil then data.x else obj.x
			props.y = if data.y ~= nil then data.y else obj.y
			local speed = data.speed or 0.2
			clock:tweenProps(obj, props, speed, Ease.expoIn)
			longest = math.max(longest, speed + (data.wait or 0))
		end
	end
	for _, cap in self.capsules do
		cap.doJumpIn = false
		cap.doLerp = false
		cap.doJumpOut = true
	end
	if self.parentMenu and self.parentMenu.setPersistentDraw then
		self.parentMenu:setPersistentDraw(true)
	end
	clock:wait(longest, function()
		Audio.playMusic("freakyMenu", { overrideExisting = true, restartTrack = false })
		Audio.fadeIn(4, 0, 1)
		if self.args.onClose then
			self.args.onClose()
		end
	end)
end

------------------------------------------------------------------------
-- character select
------------------------------------------------------------------------

-- tryOpenCharSelect: needs at least two characters unlocked
function Freeplay:tryOpenCharSelect()
	local CharSelect = require(script.Parent.CharSelect) :: any
	if CharSelect.countUnlocked() < 2 then
		Audio.playOnce("cancelMenu")
		return
	end
	self.uiState = "Exiting"
	Audio.playOnce("confirmMenu")
	local delay = (self.player.freeplayDJ and self.player.freeplayDJ.charSelect or {}).transitionDelay or 0.25
	local started = false
	local function go()
		if started then
			return
		end
		started = true
		self.clock:wait(delay, function()
			self:transitionToCharSelect()
		end)
	end
	self.dj:toCharSelect(go)
end

function Freeplay:transitionToCharSelect()
	local clock = self.clock
	self:clearPreviews()
	local grad = self.transitionGradient
	grad.visible = true
	grad.y = GAME_H
	clock:tweenProps(grad, { y = 0 }, 0.8, Ease.backIn, nil, 0.1)
	for i, cap in self.capsules do
		if math.abs((i - 1) - self.curSelected) <= 5 then
			cap.doLerp = false
			clock:tweenProps(cap, { y = cap.y - 250 }, 0.8, Ease.backIn, nil, 0.1)
		end
	end
	self:fadeDots(false)
	Audio.fadeOut(0.9, 0)
	for _, mover in self.charSelMovers do
		local data = mover.data
		for _, obj in mover.objects do
			clock:tweenProps(obj, { y = obj.y + (data.y or 0) }, data.speed or 0.8, Ease.backIn, nil, data.wait)
		end
	end
	self.backingCard:enterCharSel()
	clock:wait(0.9, function()
		local CharSelect = require(script.Parent.CharSelect) :: any
		self.manager:switch(CharSelect, { character = self.characterId }, { skipTransOut = true, skipTransIn = true })
	end)
end

-- enterFromCharSel: the black gradient slides away and everything moves back into place
function Freeplay:enterFromCharSel()
	local clock = self.clock
	local grad = self.transitionGradient
	grad.visible = true
	grad.y = 0
	clock:tweenProps(grad, { y = GAME_H }, 1, Ease.expoOut, function()
		grad.visible = false
	end)
	self.overhang.y = -100
	self.blackOverlay.visible = false
	self.blackOverlay.x = self.backingImage.x
	for _, mover in self.charSelMovers do
		local data = mover.data
		for _, obj in mover.objects do
			local homeY = obj.y
			obj.y = homeY + (data.y or 0)
			clock:tweenProps(obj, { y = homeY }, (data.speed or 0.8) * 1.2, Ease.expoOut)
		end
	end
end

------------------------------------------------------------------------
-- update()
------------------------------------------------------------------------

function Freeplay:update(dt: number)
	hidePlayerListThisFrame()
	self.clock:update(dt)
	if self.destroyed then
		return -- closed by a timer this frame
	end
	if self.funnyCam.shakeTime > 0 then
		self.funnyCam.shakeTime -= dt
	end
	self.sparks:update(dt)
	self.sparksADD:update(dt)

	if self:canInteract() then
		if Controls.justPressed("FREEPLAY_FAVORITE") then
			self:favoriteSong()
		end
		if Controls.justPressed("FREEPLAY_JUMP_TO_TOP") then
			self:changeSelection(-self.curSelected)
		end
		if Controls.justPressed("FREEPLAY_JUMP_TO_BOTTOM") then
			self:changeSelection(#self.capsules - self.curSelected - 1)
		end
		if Controls.justPressed("FREEPLAY_CHAR_SELECT") then
			self:tryOpenCharSelect()
		end
	end

	-- the hint fades between 0.3 and 0.9
	self.hintTime += dt
	self.charSelectHint.alpha = 0.3 + 0.6 * (math.sin(self.hintTime * 2) + 1) / 2
	-- names the button of whatever the player is using (TAB, or SQUARE / X on a controller)
	local hintText = if MobileControls.getMode() ~= nil
		then "Tap here to change characters"
		else "Press [ " .. Controls.buttonName("FREEPLAY_CHAR_SELECT") .. " ] to change characters"
	if self.charSelectHint.label.Text ~= hintText then
		self.charSelectHint.label.Text = hintText
	end

	-- the card's beat glow follows the music
	if self.picoBeatGlow and Audio.music and Audio.music.IsPlaying then
		local Conductor = require(Funkin.Engine.Conductor) :: any
		local _, beatHit = Conductor.instance:update(Audio.musicTime())
		if beatHit then
			self.backingCard:beatHit(Conductor.instance.currentBeat, Conductor.instance:getBpm())
		end
	end

	self:lerpScoreDisplays(dt)
	self:handleInputs(dt)

	self.backingCard:update(dt)
	self.dj:update(dt)
	for _, s in self.difficultySprites do
		s:update(dt)
	end
	for _, c in self.capsules do
		c:update(dt)
	end
	self.albumRoll:update(dt)
	self.fnfHighscore:update(dt)
	self.letterSort:update(dt)
	self.txtCompletion:update(dt)
	self:updateSelector(self.diffSelLeft, dt)
	self:updateSelector(self.diffSelRight, dt)
	self.fx:update(dt)

	self:render()
	self:listTapTargets()
end

-- touch (the original's mobile Freeplay): tap a song to pick it and again to play it, tap the
-- arrows by the difficulty to change it, tap the hint to change characters
function Freeplay:listTapTargets()
	if not self:canInteract() then
		MobileControls.setTargets({})
		return
	end
	local targets = {}
	local function add(t)
		if t then
			table.insert(targets, t)
		end
	end
	for i, c in self.capsules do
		local cap = c.capsule
		if c.visible and cap and cap.x and cap.y > -150 and cap.y < 720 then
			add(MobileControls.targetFor(cap, function()
				if not self:canInteract() then
					return
				end
				local index = i - 1
				if index == self.curSelected then
					if c.onConfirm then
						c.onConfirm()
					end
				else
					self.dj:onPlayerAction()
					self:changeSelection(index - self.curSelected)
				end
			end))
		end
	end
	for _, pair in { { self.diffSelLeft, -1 }, { self.diffSelRight, 1 } } do
		add(MobileControls.targetFor(pair[1], function()
			if self:canInteract() then
				self.dj:onPlayerAction()
				self:changeDiff(pair[2])
				self:generateSongList(self.currentFilter, true, false)
			end
		end, 24))
	end
	local hint = self.charSelectHint
	if hint and hint.x then
		-- (the hint is centred along the top of the screen)
		add({
			x = GAME_W / 2 - 320,
			y = hint.y - 10,
			w = 640,
			h = 56,
			onTap = function()
				if self:canInteract() then
					self:tryOpenCharSelect()
				end
			end,
		})
	end
	MobileControls.setTargets(targets)
end

-- DifficultySelector.update: the arrow squashes for two frames when pressed
function Freeplay:updateSelector(s: any, dt: number)
	if not self:canInteract() then
		return
	end
	if (s.flipped and Controls.justPressed("UI_RIGHT")) or (not s.flipped and Controls.justPressed("UI_LEFT")) then
		s.offsetY -= 5
		s.scaleX, s.scaleY = 0.5, 0.5
		s.color = Color3.fromRGB(255, 255, 255)
		self.clock:wait(2 / 24, function()
			s.scaleX, s.scaleY = 1, 1
			s:updateHitbox()
		end)
	end
	s:update(dt)
end

function Freeplay:lerpScoreDisplays(dt: number)
	self.lerpScore = snap(smoothLerpPrecision(self.lerpScore, self.intendedScore, dt, 0.2), self.intendedScore, 1)
	self.lerpCompletion = snap(
		smoothLerpPrecision(self.lerpCompletion, self.intendedCompletion, dt, 0.5),
		self.intendedCompletion,
		1 / 100
	)
	if self.lerpScore ~= self.lerpScore then
		self.lerpScore = self.intendedScore
	end
	if self.lerpCompletion ~= self.lerpCompletion then
		self.lerpCompletion = self.intendedCompletion
	end
	self.fpScoreDisplay:setScore(math.floor(self.lerpScore))
	local text = tostring(math.clamp(math.floor(self.lerpCompletion * 100), 0, 100))
	if self.txtCompletion.text ~= text then
		self.txtCompletion:setText(text)
	end
	local len = #text
	self.txtCompletion.offsetX = if len == 3 then 10 elseif len == 1 then -24 else 0
end

function Freeplay:handleInputs(dt: number)
	if not self:canInteract() then
		return
	end
	self:handleDirectionalInput(dt)

	if Controls.justPressed("FREEPLAY_LEFT") then
		self.dj:onPlayerAction()
		self.letterSort:changeSelection(-1)
	elseif Controls.justPressed("FREEPLAY_RIGHT") then
		self.dj:onPlayerAction()
		self.letterSort:changeSelection(1)
	end

	if Controls.justPressed("UI_LEFT") then
		self.dj:onPlayerAction()
		self:changeDiff(-1)
		self:generateSongList(self.currentFilter, true, false)
	elseif Controls.justPressed("UI_RIGHT") then
		self.dj:onPlayerAction()
		self:changeDiff(1)
		self:generateSongList(self.currentFilter, true, false)
	end

	if Controls.justPressed("BACK") then
		self:goBack()
	end
	if Controls.justPressed("ACCEPT") and self:canInteract() then
		local cur = self:currentCapsule()
		if cur and cur.onConfirm then
			cur.onConfirm()
		end
	end
end

function Freeplay:handleDirectionalInput(dt: number)
	-- a tap shorter than a frame counts as held for that frame
	local upP = Controls.pressed("UI_UP") or Controls.justPressed("UI_UP")
	local downP = Controls.pressed("UI_DOWN") or Controls.justPressed("UI_DOWN")
	if upP or downP then
		if self.spamming then
			if self.spamTimer >= 0.07 then
				self.spamTimer = 0
				self:changeSelection(if upP then -1 else 1)
			end
		elseif self.spamTimer >= 0.9 then
			self.spamming = true
		elseif self.spamTimer <= 0 then
			self:changeSelection(if upP then -1 else 1)
		end
		self.spamTimer += dt
		self.dj:onPlayerAction()
	else
		self.spamming = false
		self.spamTimer = 0
	end
end

------------------------------------------------------------------------
-- draw
------------------------------------------------------------------------

function Freeplay:render()
	local cam = self.camera
	self.backingCard:render(cam)
	self.dj:render(cam)
	self.blackOverlay:render(cam)
	for _, s in self.difficultySprites do
		s:render(cam)
	end
	for _, d in self.dots do
		d:render(cam)
	end
	self.backingImage:render(cam)
	for _, c in self.capsules do
		c:render(cam)
	end
	self.albumRoll:render(cam)
	self.fnfHighscore:render(cam)
	self.fpScoreDisplay:render(cam)
	self.clearBox:render(cam)
	local t = self.txtCompletion
	local baseX = t.x
	t.x = baseX - t.offsetX
	t:render(cam)
	t.x = baseX
	self.letterSort:render(cam)
	self.diffSelLeft:render(cam)
	self.diffSelRight:render(cam)
	self.overhang:render(cam)
	self.freeplayTxtBg:render(cam)
	self.topLeftCornerText:render(cam)
	self.ostName:render(cam)
	self.charSelectHint:render(cam)
	self.transitionGradient:render(cam)
	self.rankVignette:render(cam)
	self:renderRank()
end

-- funnyCam and rankCamera: their zoom (and the slam's shake) on the two layers
function Freeplay:renderRank()
	local fc, rc = self.funnyCam, self.rankCam
	fc.ui.Scale = fc.zoom
	local sx, sy = 0, 0
	if fc.shakeTime > 0 then
		sx = (math.random() * 2 - 1) * fc.shakeAmount * GAME_W
		sy = (math.random() * 2 - 1) * fc.shakeAmount * GAME_H
	end
	self.root.Position = UDim2.fromScale(0.5 + sx / GAME_W, 0.5 + sy / GAME_H)
	rc.ui.Scale = rc.zoom
	self.rankBg.gui.BackgroundTransparency = 1 - 0.827 * self.rankBg.alpha
	self.rankBg.gui.Visible = self.rankBg.alpha > 0
	self.rankFade.gui.BackgroundTransparency = 1 - self.rankFade.alpha
	self.rankFade.gui.Visible = self.rankFade.alpha > 0
	self.sparks:render(nil)
	self.sparksADD:render(nil)
end

function Freeplay:destroy()
	self.destroyed = true
	self:clearPreviews()
	self.clock:clear()
	for _, c in self.connections do
		c:Disconnect()
	end
	table.clear(self.connections)
	if self.root then
		self.root:Destroy()
	end
	if self.rankLayer then
		self.rankLayer:Destroy()
	end
end

return Freeplay
