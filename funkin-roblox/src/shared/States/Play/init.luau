--!strict
-- Play: the song itself (funkin.play.PlayState).
--
-- args (from Freeplay or the story menu):
--   { isStoryMode, songId?, playlist = { song ids }, campaignId, campaignTitle?, difficulty, variation,
--     campaignScore?, campaignTallies?, deaths? }
--
-- Pieces: Stage (props and character stand-ins), two Strumlines, Hud (health bar, icons,
-- score, rating popups, countdown pictures), Pause, SongAudio and ChartLoader.

local States = script.Parent
local Funkin = States.Parent
local Engine = Funkin.Engine
local Assets = require(Engine.Assets)
local Sprite = require(Engine.Sprite)
local Audio = require(Engine.Audio)
local Camera = require(Engine.Camera)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Conductor = require(Engine.Conductor)
local MobileControls = require(Funkin.Engine.MobileControls)
local BitmapText = require(Funkin.Engine.BitmapText)
local Controls = require(Engine.Controls)
local Preferences = require(Engine.Preferences)
local Names = require(Engine.Names)

-- the character slots that events name ("bf", "gf", "dad", as cleaned names)
local EVENT_SLOTS = { boy = "boy", girl = "girl", dad = "dad", player = "boy", opponent = "dad" }
local Save = require(Engine.Save)
local ScreenFx = require(Engine.ScreenFx)
local Stickers = require(Engine.Stickers)
local Warm = require(Engine.Warm)

local ChartLoader = require(script.ChartLoader)
local Hud = require(script.Hud)
local KeybindHint = require(script.KeybindHint)
local Pause = require(script.Pause)
local SphPause = require(script.SphPause)
local UnoffPause = require(script.UnoffPause)
local SongAudio = require(script.SongAudio)
local Stage = require(script.Stage)
local Scripts = require(script.Scripts)
local NoteStyles = require(script.NoteStyles)
local Strumline = require(script.Strumline)
local Versus = require(script.Versus)
local VersusConfig = require(Funkin.Versus.Config)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

-- Constants
local HEALTH_MAX, HEALTH_MIN, HEALTH_STARTING = 2, 0, 1
local HEALTH_SICK_BONUS = 1.5 / 100 * HEALTH_MAX
local HEALTH_GOOD_BONUS = 0.75 / 100 * HEALTH_MAX
local HEALTH_BAD_BONUS = 0
local HEALTH_MEH_BONUS = -1 / 100 * HEALTH_MAX
local HEALTH_MISS_PENALTY = -4 / 100 * HEALTH_MAX
local HEALTH_GHOST_MISS_PENALTY = -4 / 100 * HEALTH_MAX
local HEALTH_HOLD_BONUS_PER_SECOND = 6 / 100 * HEALTH_MAX
local SCORE_GHOST_MISS_PENALTY = -10
local SCORE_HOLD_BONUS_PER_SECOND = 250
local SCORE_HOLD_DROP_PENALTY_PER_SECOND = -125
local HOLD_DROP_PENALTY_THRESHOLD_MS = 160
local STRUMLINE_X_OFFSET, STRUMLINE_Y_OFFSET = 48, 24
local DEFAULT_BOP_INTENSITY = 1.015
local DEFAULT_ZOOM_RATE = 4
local MAX_RELATIVE_CAM_ZOOM = 1.35
-- PlayAnimationSongEvent's targets
-- (charts use Funkin's own names for the boy and girl; Names.clean turns those into "boy" and "girl")
local PLAY_ANIMATION_TARGETS: { [string]: string } = {
	boy = "boy",
	player = "boy",
	dad = "dad",
	opponent = "dad",
	girl = "girl",
}
local CAMERA_FOLLOW_RATE = 0.04
local COUNTDOWN_VOLUME = 0.6
local CONDUCTOR_DRIFT_THRESHOLD = 65
local MUSIC_EASE_RATIO = 42

-- Scoring (PBOT1)
local function scoreNote(msTiming: number): number
	local t = math.abs(msTiming)
	if t > 160 then
		return -100
	elseif t < 5 then
		return 500
	end
	local factor = 1 - 1 / (1 + math.exp(-0.08 * (t - 54.99)))
	return math.floor(500 * factor + 9)
end

local function judgeNote(msTiming: number): string
	local t = math.abs(msTiming)
	if t <= 45 then
		return "sick"
	elseif t <= 90 then
		return "good"
	elseif t <= 135 then
		return "bad"
	elseif t <= 160 then
		return "meh"
	end
	return "miss"
end

local NOTE_ACTIONS = { "NOTE_LEFT", "NOTE_DOWN", "NOTE_UP", "NOTE_RIGHT" }
local DIRECTION_OF: { [string]: number } = { NOTE_LEFT = 0, NOTE_DOWN = 1, NOTE_UP = 2, NOTE_RIGHT = 3 }

local function newTallies()
	return {
		sick = 0,
		good = 0,
		bad = 0,
		meh = 0,
		missed = 0,
		combo = 0,
		maxCombo = 0,
		totalNotesHit = 0,
		totalNotes = 0,
	}
end

local function easeByName(name: string?): ((number) -> number)?
	if not name or name == "" then
		return nil
	end
	return (Clock.Ease :: any)[name]
end

-- SongEvent: the ease's name and its direction ("quad" + "InOut"). A name that already ends in
-- In, Out or InOut (as older charts write it), or linear, takes no direction.
local function songEventEase(ease: string, easeDir: string?): ((number) -> number)?
	local lower = string.lower(ease)
	if ease == "linear" or string.match(lower, "in$") or string.match(lower, "out$") then
		return easeByName(ease)
	end
	return easeByName(ease .. (easeDir or "In"))
end

local Play = {}
Play.__index = Play

function Play.new(manager, args: any?)
	local self = setmetatable({}, Play) :: any
	local a = args or {}
	-- every picture this song asks for stays drawn until it ends, so nothing blinks (Engine/Warm)
	Warm.start(self)
	self.manager = manager
	self.args = a
	self.isStoryMode = a.isStoryMode == true
	self.playlist = a.playlist or { a.songId }
	self.songId = a.songId or self.playlist[1]
	self.difficulty = a.difficulty or "normal"
	self.variation = a.variation or "default"
	self.campaignId = a.campaignId
	self.campaignScore = a.campaignScore or 0
	self.campaignTallies = a.campaignTallies or newTallies()
	self.deathCounter = a.deaths or 0
	self.isPracticeMode = a.practice == true
	self.isBotPlay = a.botplay == true
	self.usedBotPlay = self.isBotPlay
	-- Versus (1v1 multiplayer): { side, stage, startAt, me = {...}, them = {...}, loadout }
	self.versus = a.versus
	self.clock = Clock.new()
	self.camGame = Camera.new()
	self.camHUD = Camera.new()
	self.leaving = false
	return self
end

------------------------------------------------------------------------
-- setup
------------------------------------------------------------------------

function Play:create(layer: Frame)
	self.layer = layer
	Audio.stopMusic()
	Controls.clearNoteEvents()

	local bg = Instance.new("Frame")
	bg.Name = "Black"
	bg.BackgroundColor3 = Color3.new(0, 0, 0)
	bg.BorderSizePixel = 0
	bg.Size = UDim2.fromScale(1, 1)
	bg.ZIndex = 0
	bg.Parent = layer

	local function sub(name: string, z: number): Frame
		local f = Instance.new("Frame")
		f.Name = name
		f.BackgroundTransparency = 1
		f.Size = UDim2.fromScale(1, 1)
		f.ZIndex = z
		f.Parent = layer
		return f
	end
	self.gameLayer = sub("Game", 1)
	-- the Strumline Background option's dark lanes sit under the HUD on a layer of their own, so a
	-- cutscene played over the stage (on the game layer, near its top) still covers them
	self.laneLayer = sub("LaneBackground", 2)
	self.hudLayer = sub("HUD", 3)
	self.overlayLayer = sub("Overlay", 4)
	self.fx = ScreenFx.new(layer, 10)

	local meta = ChartLoader.metadata(self.songId, self.variation)
	local chart = ChartLoader.load(self.songId, self.variation, self.difficulty)
	if not chart then
		warn("[Funkin] No chart for " .. tostring(self.songId) .. " " .. self.variation .. " " .. self.difficulty)
		chart = { scrollSpeed = 1, notes = {}, events = {}, format = "vslice" }
	end
	-- Options > Scroll Speed: the player's own speed in place of the chart's (0 keeps the chart's); a
	-- song event that changes the speed then changes it by the same share of the player's speed
	self.chartScrollSpeed = chart.scrollSpeed or 1
	if (Preferences.scrollSpeed or 0) > 0 then
		chart.scrollSpeed = Preferences.scrollSpeed
	end
	-- a Psych or Codename chart brings its own characters, stage and tempo
	meta = meta or chart.meta
	self.meta = meta
	self.chart = chart
	local playData = (meta and meta.playData) or {}
	local chars = playData.characters or {}
	-- the sticker pack for leaving this song (fetched now with the rest of the song)
	self.stickerPack = Stickers.packFor(playData, chars.player)
	Stickers.prefetch(self.stickerPack)
	self.characters = {
		boy = chars.player or "boy",
		dad = chars.opponent or "dad",
		-- no girl in the chart means none on stage (tutorial: she is the opponent)
		girl = chars.girl or "",
	}
	self.songName = (meta and meta.songName) or self.songId
	self.difficulties = playData.difficulties or { self.difficulty }
	local stageId = playData.stage or "mainStage"
	local vs = self.versus
	-- (a Freeplay challenge plays the song as Freeplay does: its own stage, characters, notes and events)
	local custom = vs ~= nil and not vs.freeplay
	self.customVersus = custom
	if custom then
		-- each player is on the right of their own screen, on the background they picked
		stageId = vs.stage
		self.characters = {
			boy = vs.me.character,
			dad = vs.them.character,
			-- nobody in the middle in a match: just the two players
			girl = "",
		}
	end

	-- the stage and characters (camGame)
	self.stage = Stage.new(self.gameLayer, stageId, self.characters)
	-- stages and characters the chart's events switch to (ChangeStage / ChangeCharacter events), made up front
	for _, e in (if custom then {} else chart.events or {}) do
		local v = e.value
		if type(v) == "table" then
			if e.kind == "Change Character" and type(v.char) == "string" then
				local slot = EVENT_SLOTS[Names.clean(tostring(v.target or ""))]
				if slot then
					self.stage:preloadCharacter(slot, Names.clean(v.char))
				end
			end
			if e.kind == "ChangeStage" and type(v.stageid) == "string" then
				self.stage:preloadStage(Names.clean(v.stageid))
			elseif
				(e.kind == "ChangeCharacter" or e.kind == "ChangeCharacterCL" or e.kind == "ChangeCharacters")
				and type(v.newchar) == "string"
			then
				local slot = EVENT_SLOTS[Names.clean(tostring(v.character or ""))]
				if slot then
					self.stage:preloadCharacter(slot, Names.clean(v.newchar))
				end
			end
		end
	end
	self.scripts = Scripts.attach(self)
	-- a script can show the game smaller (Sonic Party Hard's 4:3 screen fits 0.75 of it): both cameras
	-- are drawn that much smaller
	self.viewScale = self.viewScale or 1
	self.stageZoom = self.stage.cameraZoom
	self.currentCameraZoom = self.stageZoom
	self.cameraBopMultiplier = 1
	self.cameraBopIntensity = DEFAULT_BOP_INTENSITY
	self.hudCameraZoomIntensity = 0.015 * 2
	self.cameraZoomRate = DEFAULT_ZOOM_RATE
	self.camGame.zoom = self.stageZoom * self.viewScale
	self.camHUD.zoom = self.viewScale

	-- strumlines (camHUD)
	local playerNotes = ChartLoader.notesFor(chart, 0)
	local opponentNotes = ChartLoader.notesFor(chart, 1)
	if vs and vs.side == "opponent" then
		-- the second player sings the chart's opponent part, on their own right side
		playerNotes, opponentNotes = opponentNotes, playerNotes
	end
	self.totalPlayerNotes = #playerNotes
	local speed = chart.scrollSpeed
	-- the note style: "pixel" for week 6, "funkin" otherwise (playData.noteStyle)
	self.noteStyle = NoteStyles.get(if custom then vs.me.noteskin else playData.noteStyle)
	local theirStyle = if custom then NoteStyles.get(vs.them.noteskin).id else self.noteStyle.id
	self.playerStrumline = Strumline.new(self.hudLayer, true, speed, playerNotes, self.noteStyle.id, self.laneLayer)
	self.opponentStrumline = Strumline.new(self.hudLayer, false, speed, opponentNotes, theirStyle, self.laneLayer)
	local strumY = if Preferences.downscroll then GAME_H - 110 - STRUMLINE_Y_OFFSET else STRUMLINE_Y_OFFSET
	self.playerStrumline:setPosition(GAME_W / 2 + STRUMLINE_X_OFFSET, strumY)
	self.opponentStrumline:setPosition(STRUMLINE_X_OFFSET, strumY)
	-- the phone's arrow buttons (Options > Mobile Arrow Controls): the official mobile game's layout,
	-- in a multiplayer match too (both lines are pinned, so Versus's side swap leaves them in place)
	self.arrowControls = MobileControls.isArrowMode()
	if self.arrowControls then
		self:applyArrowControls()
	end

	self.hud =
		Hud.new(self.hudLayer, self.clock, self.characters.boy, self.characters.dad, self.noteStyle, self.arrowControls)
	if vs then
		self.vs = Versus.new(self)
		self.vs:setTheirChart(opponentNotes)
	end
	-- the stage, characters and HUD stay drawn the whole song; what the scripts fetch next comes and goes
	-- the pause menu's lettering stays ready all song, so the first pause shows its choices at once
	-- (it waited for Roblox to fetch the letter pictures before)
	Assets.prefetch("Atlases", "fonts/bold")
	BitmapText.isReady("vcr")
	-- what the song shows only later (note styles it swaps to, special notes, swapped-in characters'
	-- icons, the scripts' event pictures) is fetched by the loading screen and stays ready all song
	-- too, so none of it is blank the first time it comes up
	self:prefetch()
	Warm.endPinning()

	-- the song's length when there's no audio yet: the last note plus two seconds
	local lastMs = 0
	for _, n in chart.notes do
		lastMs = math.max(lastMs, n.time + n.length)
	end
	self.songAudio = SongAudio.new(self.songId, self.variation, meta, lastMs + 2000)

	self:startCountdownFresh()
	self.fx:fade(Color3.new(0, 0, 0), 0.3, true)
	self:render()
end

-- PlayState.initNoteHitbox (the official mobile game, its "Arrows" controls): your arrows big at the
-- bottom of the screen, the notes coming down to them, the two middle ones set further apart; the
-- opponent's arrows small in the top left corner with their notes hidden (Strumline.enterMiniMode);
-- the health bar at the top. At the game's 16:9 the numbers come out as below.
local ARROW_SCALE = (720 / 1280) * 1.95 -- playerStrumlineScale
local ARROW_SPACING = (720 / 1280) * 2.8 -- playerNoteSpacing
local ARROW_NOTE_SCALE = ARROW_SCALE - (720 / 1280) * 0.2 -- a note's trueScale in Arrows mode
local ARROW_POS = 35 -- getXPos's pos: the outer arrows sit 70 further out, the inner ones 35
function Play:applyArrowControls()
	local p, o = self.playerStrumline, self.opponentStrumline
	local step = Strumline.NOTE_SPACING * ARROW_SPACING * ARROW_SCALE
	p.downscroll = true
	p.modScaleX, p.modScaleY = ARROW_SCALE, ARROW_SCALE
	p.modNoteScale = ARROW_NOTE_SCALE
	p.laneX = { -ARROW_POS * 2, -ARROW_POS * 2 + step, ARROW_POS + 2 * step, ARROW_POS + 3 * step }
	p.splashesFollowLanes = true
	local width = 4 * step
	p:setPosition((GAME_W - width) / 2 + STRUMLINE_X_OFFSET, (GAME_H - 110) * 0.95 - STRUMLINE_Y_OFFSET)
	o.downscroll = true
	o.modScaleX, o.modScaleY = 0.4, 0.4
	o.miniMode = true
	o:setPosition(STRUMLINE_X_OFFSET - 30, STRUMLINE_Y_OFFSET * 0.3)
	-- (no song script moves these: the buttons are where the arrows are)
	p.pinnedX, p.pinnedY = p.x, p.y
	o.pinnedX, o.pinnedY = o.x, o.y
	-- nor a song's per-lane shifts (the Lord X songs spread the arrows with a gap, which on top of the
	-- buttons' own layout pushed the right arrow off the screen)
	p.lockLanes, o.lockLanes = true, true
end

-- Options > Middlescroll: your arrows in the middle of the screen. The opponent's arrows either
-- go, or (Show Opponent Notes) stay faded at the two sides, two lanes on each, out of your way.
function Play:applyMiddlescroll()
	local p, o = self.playerStrumline, self.opponentStrumline
	if self.arrowControls then
		return -- (the arrow buttons have their own layout)
	end
	if self.vs then
		return -- (a match keeps each player's arrows on their own side, so both can be seen)
	end
	if not Preferences.middlescroll then
		if self.middlescrolled then
			self.middlescrolled = false
			self.middleOpponentAlpha = nil
			o.laneOffsets = nil
			p.pinnedX = nil
		end
		return
	end
	self.middlescrolled = true
	local spacing = Strumline.NOTE_SPACING
	p.pinnedX = nil
	p:setPosition(GAME_W / 2 - 2 * spacing, p.y)
	-- (a song that moves the arrows across, like Fatality's, keeps yours in the middle)
	p.pinnedX = p.x
	if Preferences.middlescrollOpponentNotes then
		self.middleOpponentAlpha = 0.35
		local offs = {}
		for lane = 0, 3 do
			local base = o.x + lane * spacing
			local target = if lane < 2 then 30 + lane * spacing else GAME_W - 30 - (4 - lane) * spacing
			offs[lane] = { x = target - base, y = 0 }
		end
		o.laneOffsets = offs
	else
		self.middleOpponentAlpha = 0
		o.laneOffsets = nil
	end
end

-- a miss's sound (missnote1-3), unless Options > Miss Sounds is off
function Play:playMissSound(volume: number)
	if Preferences.missSounds == false then
		return
	end
	Audio.playOnce("missnote" .. math.random(1, 3), volume)
end

-- Options > Show Opponent Notes (read each frame, so turning it off from the pause menu works at once)
function Play:opponentNotesShown(): boolean
	return Preferences.middlescrollOpponentNotes ~= false
end

-- (re)start: everything back to the beginning of the song, then the countdown
function Play:startCountdownFresh()
	-- a new run keeps Botplay's score lock only while Botplay is still on
	self.usedBotPlay = self.isBotPlay == true
	if self.botHeld then
		for dir in self.botHeld do
			self.playerStrumline:releaseKey(dir, "bot")
		end
		self.botHeld = {}
	end
	-- back to the stage and characters the song started with
	if self.stage:resetToStart() then
		self.stageZoom = self.stage.cameraZoom
		local boy, dad = self.stage:getCharacter("boy"), self.stage:getCharacter("dad")
		if boy then
			self.hud:setPlayerIcon(boy.charId)
		end
		if dad then
			self.hud:setOpponentIcon(dad.charId)
		end
	end
	if self.vs and self.customVersus then
		-- a match keeps one camera on both players (put back after the background's reset)
		self.vs:fitCamera()
	end
	if self.scripts then
		self.scripts:reset()
	end
	self.health = HEALTH_STARTING
	self.songScore = 0
	self.tallies = newTallies()
	self.tallies.totalNotes = self.totalPlayerNotes
	self.isPlayerDying = false
	self.songEnded = false
	self.eventIndex = 1
	self.playerStrumline:clean()
	self.opponentStrumline:clean()
	self.hud:clearPopups()
	self.hud:setScore(0)
	self.songAudio:pause()
	self.songAudio.started = false
	self.songAudio.finished = false
	self.songAudio:setTime(0)
	self.songAudio:setPlayerVolume(1)
	self.songAudio:setOpponentVolume(1)

	local conductor = Conductor.instance
	conductor:forceBpm(nil)
	conductor:mapTimeChanges(ChartLoader.timeChanges(if self.chart.timeChanges then self.chart else self.meta))
	-- a ScrollSpeed event may have changed the speed on the last try
	self:cancelScrollTweens()
	self.playerStrumline:setScrollSpeed(self.chart.scrollSpeed)
	self.opponentStrumline:setScrollSpeed(self.chart.scrollSpeed)
	conductor.instrumentalOffset = 0
	-- a song script can slow the countdown down (VS Sonic.exe's Sunshine: 70 BPM until the song starts)
	if self.countdownBpm then
		conductor:forceBpm(self.countdownBpm)
	end
	-- Countdown.performCountdown: start five beats before the song
	self.startTimestamp = 0
	conductor:update(self.startTimestamp - conductor:beatLengthMs() * 5, false)
	self.startingSong = true
	self.countdownStep = -1

	-- camera: PlayState.initCharacters starts it on the opponent ("Camera starts at dad"), snapped
	-- (a retry keeps the follow point where the last try left it: PlayState's needsReset only calls
	-- resetCamera, which snaps to cameraFollowPoint without moving it)
	local first = self.stage:getCharacter("dad") or self.stage:getCharacter("girl")
	if self.cameraFollowTarget then
		self.camGame:follow(self.cameraFollowTarget[1], self.cameraFollowTarget[2], CAMERA_FOLLOW_RATE)
	elseif first and first.focusPoint then
		local x, y = first:focusPoint()
		self.camGame:follow(x, y, CAMERA_FOLLOW_RATE)
	else
		self.camGame:follow(GAME_W / 2, GAME_H / 2, CAMERA_FOLLOW_RATE)
	end
	if self.cameraTween then
		self.cameraTween:cancel()
		self.cameraTween = nil
	end
	self.camGame:snapToTarget()
	self.currentCameraZoom = self.stageZoom
	self.cameraBopMultiplier = 1
	self.camHUD.zoom = self.viewScale or 1
	self:resetCameraPanel()

	self.playerStrumline:fadeInArrows(self.clock)
	self.opponentStrumline:fadeInArrows(self.clock)
	self:applyMiddlescroll()
	if self.scripts and self.scripts.countdownStart then
		self.scripts:countdownStart()
	end
	Controls.clearNoteEvents()
	-- Options > Keybind Hint: your keys by your arrows for a few seconds
	if not self.keybindHint then
		self.keybindHint = KeybindHint.new(self.hudLayer)
	end
	self.keybindHint:start(
		self.arrowControls == true or MobileControls.isTouchDevice(),
		self.playerStrumline.extraKeys ~= nil
	)

	-- a stage script can cancel the countdown (Vs Hijinx): the song starts right away,
	-- so the next frame crosses beat 0
	if self.scripts and self.scripts.skipCountdown then
		conductor:update(self.startTimestamp - 1, false)
		self.countdownStep = 4 -- past the last countdown step: no sounds or pictures
	elseif self.scripts and self.scripts.countdownDelay then
		-- or hold it back a moment (Vs Kapi's traffic light gets its start sound first)
		conductor:update(self.startTimestamp - conductor:beatLengthMs() * 5 - self.scripts.countdownDelay * 1000, false)
	end
end

-- Ask for the pictures and sounds that only show up later in the song (splashes, hold
-- covers, rating popups, the countdown, miss sounds, game over), so the loading screen
-- fetches them before the song starts.
-- every picture of one note style: notes, arrows, holds, splashes, hold covers, rating popups
local function prefetchStyle(ns: any)
	for _, part in { ns.note, ns.strum, ns.splash } do
		if part and type(part.atlas) == "string" then
			Assets.prefetch("Atlases", part.atlas)
		end
	end
	if ns.hold and type(ns.hold.grid) == "string" then
		Assets.prefetch("Images", ns.hold.grid)
		Assets.prefetch("Atlases", ns.hold.grid)
	end
	if ns.cover and type(ns.cover.atlas) == "function" then
		for _, color in { "Purple", "Blue", "Green", "Red" } do
			Assets.prefetch("Atlases", ns.cover.atlas(color))
		end
	end
	if ns.judgement then
		for _, rating in { "sick", "good", "bad", "shit" } do
			Assets.prefetch("Images", ns.judgement.path .. rating)
		end
	end
	if ns.combo then
		for digit = 0, 9 do
			Assets.prefetch("Images", ns.combo.path .. digit)
		end
	end
end

function Play:prefetch()
	local ns = self.noteStyle
	prefetchStyle(ns)
	-- note styles the chart switches to (NoteSwapEvent: Final Escape's pixel part and others)
	local seen = { [ns.id] = true }
	for _, e in (self.chart and self.chart.events) or {} do
		local v = e.value
		if e.kind == "NoteSwapEvent" and type(v) == "table" and v.notestyle then
			local id = Names.clean(tostring(v.notestyle))
			if not seen[id] then
				seen[id] = true
				local other = NoteStyles.get(id)
				if other then
					prefetchStyle(other)
				end
			end
		end
	end
	-- the health icons of characters the song swaps in
	for _, cache in (self.stage and self.stage.charCache) or {} do
		for id in cache do
			Hud.prefetchIcon(id)
		end
	end
	if not ns.countdown.hidden then
		for _, name in { "ready", "set", "go" } do
			Assets.prefetch("Images", (ns.countdown.pics and ns.countdown.pics[name]) or (ns.countdown.path .. name))
		end
	end
	for _, sound in ns.countdown.sounds do
		Assets.prefetchSound(sound)
	end
	for _, sound in { "missnote1", "missnote2", "missnote3", "fnf_loss_sfx", "gameOver", "gameOverEnd" } do
		Assets.prefetchSound(sound)
	end
	if self.scripts then
		self.scripts:prefetch()
	end
end

------------------------------------------------------------------------
-- countdown
------------------------------------------------------------------------

local COUNTDOWN_STEPS = {
	{ sound = 1 },
	{ sound = 2, sprite = "ready" },
	{ sound = 3, sprite = "set" },
	{ sound = 4, sprite = "go" },
}

function Play:updateCountdown()
	local conductor = Conductor.instance
	local beatLen = conductor:beatLengthMs()
	local step = math.floor((conductor.songPosition - (self.startTimestamp - beatLen * 5)) / beatLen + 1e-6)
	while self.countdownStep < step and self.countdownStep < 4 do
		self.countdownStep += 1
		self.scripts:countdownStep(self.countdownStep)
		local info = COUNTDOWN_STEPS[self.countdownStep + 1]
		if info then
			Audio.playOnce(self.noteStyle.countdown.sounds[info.sound], self.countdownVolume or COUNTDOWN_VOLUME)
			if info.sprite then
				self.hud:countdownSprite(info.sprite, beatLen)
			end
		end
	end
	if conductor.songPosition >= self.startTimestamp + conductor:combinedOffset() then
		self:startSong()
	end
end

function Play:startSong()
	self.startingSong = false
	if self.countdownBpm then
		Conductor.instance:forceBpm(nil)
	end
	-- in a match that started late here the song is already past its start: the music joins at the
	-- shared time, so it stays with the notes instead of starting over behind them
	local from = self.startTimestamp
	if self.vs then
		local conductor = Conductor.instance
		from = math.max(from, conductor.songPosition - conductor:combinedOffset())
	end
	self.songAudio:play(from)
	-- one line in the output listing the files this song asked for that have no ID yet, and again a
	-- few seconds in (later pictures load as they come up)
	for _, delay in { 0.5, 20 } do
		self.clock:wait(delay, function()
			local line = Assets.missingSummary()
			if line then
				warn("[Funkin] " .. tostring(self.songName) .. ": " .. line)
			end
		end)
	end
end

------------------------------------------------------------------------
-- events (FocusCamera, ZoomCamera, SetCameraBop; others wait for characters)
------------------------------------------------------------------------

function Play:tweenCameraTo(x: number, y: number, duration: number, ease: ((number) -> number)?)
	local cam = self.camGame
	self.cameraFollowTarget = { x, y }
	if self.cameraTween then
		self.cameraTween:cancel()
		self.cameraTween = nil
	end
	if duration <= 0 then
		cam:follow(x, y, CAMERA_FOLLOW_RATE)
		cam:snapToTarget()
		return
	end
	local sx = cam.scrollX + (GAME_W - 1) / 2
	local sy = cam.scrollY + (GAME_H - 1) / 2 - 0.25
	cam.followLerp = 1
	self.cameraTween = self.clock:tween(duration, 0, 1, ease, function(v)
		cam.followX = sx + (x - sx) * v
		cam.followY = sy + (y - sy) * v
	end, function()
		cam:follow(x, y, CAMERA_FOLLOW_RATE)
		self.cameraTween = nil
	end)
end

-- the events a match keeps: the beat's camera bump and the notes' speed. Everything else (camera
-- zooms, swapped characters or backgrounds, special animations) is the song's own show. The camera
-- still moves between the two singers, as in the background's own songs.
local VERSUS_EVENTS = {
	FocusCamera = true,
	SetCameraBop = true,
	AddCameraZoom = true,
	CameraBop = true,
	SetTargetBopSpeed = true,
	ScrollSpeed = true,
}

function Play:handleEvent(e: any)
	local kind = e.kind
	if self.customVersus and not VERSUS_EVENTS[kind] then
		return
	end
	-- (a match keeps the song's camera moves, as in the background's own songs, but not what a
	-- stage script does with them)
	if not (self.customVersus and kind == "FocusCamera") then
		self.scripts:songEvent(e)
	end
	local v = e.value
	local conductor = Conductor.instance
	if kind == "FocusCamera" then
		local char, ox, oy, duration, ease, easeDir = 0, 0, 0, 4, "CLASSIC", "In"
		if type(v) == "number" then
			char = v
		elseif type(v) == "table" then
			if v.char == nil then
				-- FocusCameraSongEvent with no target reads the whole value as the target, which
				-- matches no case, so the camera stays put (Sonic.exe Rerun's charts have these)
				return
			end
			char = tonumber(v.char) or 0
			ox, oy = tonumber(v.x) or 0, tonumber(v.y) or 0
			duration = tonumber(v.duration) or 4
			ease = v.ease or "CLASSIC"
			easeDir = v.easeDir or "In"
		end
		if self.versus and self.versus.side == "opponent" and (char == 0 or char == 1) then
			char = 1 - char -- the chart's player part is the other player here
		end
		local slot = if char == 0 then "boy" elseif char == 1 then "dad" elseif char == 2 then "girl" else nil
		local x, y = ox, oy
		if slot then
			local c = self.stage:getCharacter(slot)
			if not c then
				return
			end
			local fx, fy = c:focusPoint()
			x += fx
			y += fy
		end
		if ease == "CLASSIC" then
			if self.cameraTween then
				self.cameraTween:cancel()
				self.cameraTween = nil
			end
			self.camGame:follow(x, y, CAMERA_FOLLOW_RATE)
			self.cameraFollowTarget = { x, y }
		elseif ease == "INSTANT" then
			self:tweenCameraTo(x, y, 0)
		else
			self:tweenCameraTo(x, y, conductor:stepLengthMs() * duration / 1000, songEventEase(ease, easeDir))
		end
	elseif kind == "ZoomCamera" then
		local zoom, duration, mode, ease, easeDir = 1, 4, "direct", "linear", "In"
		if type(v) == "number" then
			zoom = v
		elseif type(v) == "table" then
			zoom = tonumber(v.zoom) or 1
			duration = tonumber(v.duration) or 4
			mode = v.mode or "direct"
			ease = v.ease or "linear"
			easeDir = v.easeDir or "In"
		end
		local target = if mode == "stage" then zoom * self.stageZoom else zoom
		if self.zoomTween then
			self.zoomTween:cancel()
			self.zoomTween = nil
		end
		if ease == "INSTANT" then
			self.currentCameraZoom = target
		else
			self.zoomTween = self.clock:tween(
				conductor:stepLengthMs() * duration / 1000,
				self.currentCameraZoom,
				target,
				songEventEase(ease, easeDir),
				function(z)
					self.currentCameraZoom = z
				end
			)
		end
	elseif kind == "SetCameraBop" then
		local rate, intensity = DEFAULT_ZOOM_RATE, 1
		if type(v) == "table" then
			rate = tonumber(v.rate) or DEFAULT_ZOOM_RATE
			intensity = tonumber(v.intensity) or 1
		end
		self.cameraBopIntensity = (DEFAULT_BOP_INTENSITY - 1) * intensity + 1
		self.hudCameraZoomIntensity = (DEFAULT_BOP_INTENSITY - 1) * intensity * 2
		self.cameraZoomRate = rate
	elseif kind == "SetTargetBopSpeed" then
		-- SetTargetBopSpeedEvent: how many beats a character (or a named stage prop) waits between bops
		if type(v) ~= "table" then
			return
		end
		local target = string.lower(tostring(v.target or "boyfriend"))
		local rate = tonumber(v.rate) or 1
		local slot = if target == "boyfriend"
				or target == "bf"
				or target == "player"
			then "boy"
			elseif target == "dad" or target == "opponent" then "dad"
			elseif target == "girlfriend" or target == "gf" then "girl"
			else nil
		if slot then
			local c = self.stage:getCharacter(slot)
			if c then
				c.danceEvery = rate
			end
		else
			for _, prop in self.stage.props do
				if prop.propName == v.target then
					prop.danceEvery = rate
				end
			end
		end
	elseif kind == "CameraPanel" then
		self:cameraPanelEvent(v)
	elseif kind == "PlayAnimation" then
		-- PlayAnimationSongEvent: target is a character slot (or "boy"/"dad"/"girl")
		if type(v) ~= "table" or v.anim == nil then
			return
		end
		local target = string.lower(Names.clean(tostring(v.target or "boy")))
		local slot = PLAY_ANIMATION_TARGETS[target]
		local c = if slot then self.stage:getCharacter(slot) else nil
		if c then
			local force = v.force == true
			c:playAnimation(tostring(v.anim), force, force)
		end
	elseif kind == "ScrollSpeed" then
		-- ScrollSpeedEvent: scroll is a multiplier of the chart's speed unless absolute
		if type(v) ~= "table" then
			return
		end
		local scroll = tonumber(v.scroll) or 1
		local target = if v.absolute == true
			then scroll * (self.chart.scrollSpeed / (self.chartScrollSpeed or self.chart.scrollSpeed))
			else scroll * self.chart.scrollSpeed
		local which = string.lower(tostring(v.strumline or "both"))
		local lines = {}
		if which == "both" or which == "player" then
			table.insert(lines, self.playerStrumline)
		end
		if which == "both" or which == "opponent" then
			table.insert(lines, self.opponentStrumline)
		end
		local ease = tostring(v.ease or "linear")
		local seconds = tonumber(v.durationSeconds)
		if seconds == nil then
			seconds = conductor:stepLengthMs() * (tonumber(v.duration) or 4) / 1000
		end
		for _, line in lines do
			local old = self.scrollTweens[line]
			if old then
				old:cancel()
				self.scrollTweens[line] = nil
			end
			if ease == "INSTANT" or seconds <= 0 then
				line:setScrollSpeed(target)
			else
				self.scrollTweens[line] = self.clock:tween(
					seconds,
					line.scrollSpeed,
					target,
					songEventEase(ease, v.easeDir),
					function(s)
						line:setScrollSpeed(s)
					end,
					function()
						self.scrollTweens[line] = nil
					end
				)
			end
		end
	elseif kind == "CameraBop" then
		-- Vs Hijinx's scripts/bopEvent.hxc: one bop of the cameras, intensity times the usual
		local intensity = 1
		if type(v) == "table" then
			intensity = tonumber(v.intensity) or 1
		elseif type(v) == "number" then
			intensity = v
		end
		self.cameraBopMultiplier = 1 + (DEFAULT_BOP_INTENSITY - 1) * intensity
		self.camHUD.zoom += (DEFAULT_BOP_INTENSITY - 1) * intensity * 2 * (self.viewScale or 1)
	elseif kind == "ChangeStage" then
		-- SC_ChangeStageEvent: the same characters on another stage, and that stage's zoom
		if type(v) == "table" and type(v.stageid) == "string" and self.stage:swapStage(Names.clean(v.stageid)) then
			self.stageZoom = self.stage.cameraZoom
			self.currentCameraZoom = self.stageZoom
		end
	elseif kind == "Change Character" then
		-- VS Sonic.exe 2.5's ChangeCharacterHandler: { target = bf / gf / dad, char = id }
		if type(v) == "table" and type(v.char) == "string" then
			local slot = EVENT_SLOTS[Names.clean(tostring(v.target or ""))]
			local c = if slot then self.stage:changeCharacter(slot, Names.clean(v.char)) else nil
			if c and self.hud then
				if slot == "boy" then
					self.hud:setPlayerIcon(c.charId)
				elseif slot == "dad" then
					self.hud:setOpponentIcon(c.charId)
				end
			end
		end
	elseif kind == "ChangeCharacter" or kind == "ChangeCharacterCL" or kind == "ChangeCharacters" then
		-- ChangeCharacterEvent(CL): a new character in the old one's place, with its health icon
		if type(v) == "table" and type(v.newchar) == "string" then
			local slot = EVENT_SLOTS[Names.clean(tostring(v.character or ""))]
			local c = if slot then self.stage:changeCharacter(slot, Names.clean(v.newchar)) else nil
			-- Sonic.exe Rerun's ChangeCharactersModule puts the new character where that slot was on the
			-- song's first stage, moved by the event's x and y
			if c and kind == "ChangeCharacters" and c.characterOrigin then
				local first = self.stage.dataSets and self.stage.dataSets[self.stage.startId]
				local sd = first and first.characters and first.characters[slot]
				if sd then
					local pos = sd.position or { 0, 0 }
					local ox, oy = c:characterOrigin()
					local nx = pos[1] - ox + (tonumber(v.x) or 0)
					local ny = pos[2] - oy + (tonumber(v.y) or 0)
					local dx, dy = nx - c.x, ny - c.y
					c.x, c.y = nx, ny
					c.originalX, c.originalY = nx, ny
					c.cameraFocusX = (c.cameraFocusX or 0) + dx
					c.cameraFocusY = (c.cameraFocusY or 0) + dy
					c:focusSet()
				end
			end
			if c and self.hud then
				if slot == "boy" then
					self.hud:setPlayerIcon(c.charId)
				elseif slot == "dad" then
					self.hud:setOpponentIcon(c.charId)
				end
			end
		end
	elseif kind == "SetHealthIcon" then
		-- SetHealthIconSongEvent: char 0 is the player, 1 the opponent
		if type(v) == "table" and type(v.id) == "string" and self.hud then
			if tonumber(v.char) == 0 then
				self.hud:setPlayerIcon(Names.clean(v.id))
			else
				self.hud:setOpponentIcon(Names.clean(v.id))
			end
		end
	elseif kind == "AddCameraZoom" then
		-- Psych and Codename "Add Camera Zoom": one extra bop of the cameras
		if type(v) ~= "table" or not Preferences.zoomCamera then
			return
		end
		local gameAdd = tonumber(v.game) or 0.015
		local hudAdd = tonumber(v.hud) or 0.03
		local vs = self.viewScale or 1
		if self.camHUD.zoom / vs < MAX_RELATIVE_CAM_ZOOM then
			self.cameraBopMultiplier += gameAdd / math.max(self.currentCameraZoom, 0.01)
			self.camHUD.zoom += hudAdd * vs
		end
	end
end

function Play:cancelScrollTweens()
	for line, t in self.scrollTweens or {} do
		t:cancel()
		self.scrollTweens[line] = nil
	end
	self.scrollTweens = {}
end

function Play:processSongEvents(songPos: number)
	local events = self.chart.events
	while self.eventIndex <= #events and events[self.eventIndex].time <= songPos do
		self:handleEvent(events[self.eventIndex])
		self.eventIndex += 1
	end
end

------------------------------------------------------------------------
-- scoring
------------------------------------------------------------------------

function Play:applyScore(score: number, rating: string, healthChange: number, isComboBreak: boolean)
	local t = self.tallies
	if rating == "sick" or rating == "good" or rating == "bad" or rating == "meh" then
		t[rating] += 1
	elseif rating == "miss" then
		t.missed += 1
	end
	-- (a song script can scale what hits give back: Psych's healthGain, Black Sun's 0)
	if healthChange > 0 and self.healthGain then
		healthChange *= self.healthGain
	end
	self.health += healthChange
	if isComboBreak then
		-- (Psych Engine mods show no "000" when a combo breaks: their scripts set psychCombo)
		if t.combo >= 10 and not self.psychCombo then
			self.hud:displayCombo(0, Conductor.instance:beatLengthMs())
		end
		t.combo = 0
	else
		t.combo += 1
		if t.combo > t.maxCombo then
			t.maxCombo = t.combo
		end
	end
	self.songScore += score
end

-- my voice track and theirs: in Versus the second player sings the opponent's part
-- in a match a miss doesn't mute anyone's voice: the song keeps playing whole for both players
function Play:myVoices(v: number)
	if self.versus and v == 0 then
		return
	end
	if self.versus and self.versus.side == "opponent" then
		self.songAudio:setOpponentVolume(v)
	else
		self.songAudio:setPlayerVolume(v)
	end
end

function Play:theirVoices(v: number)
	if self.versus and v == 0 then
		return
	end
	if self.versus and self.versus.side == "opponent" then
		self.songAudio:setPlayerVolume(v)
	else
		self.songAudio:setOpponentVolume(v)
	end
end

-- how much a rating moves the health bar (Versus: the other player's hits pull it back)
function Play:healthFor(rating: string): number
	if rating == "sick" then
		return HEALTH_SICK_BONUS
	elseif rating == "good" then
		return HEALTH_GOOD_BONUS
	elseif rating == "bad" then
		return HEALTH_BAD_BONUS
	elseif rating == "meh" then
		return HEALTH_MEH_BONUS
	elseif rating == "miss" then
		return HEALTH_MISS_PENALTY
	end
	return 0
end

function Play:popUpScore(rating: string)
	if rating == "miss" then
		return
	end
	local beatLen = Conductor.instance:beatLengthMs()
	self.hud:displayRating(rating, beatLen)
	if self.tallies.combo >= 10 then
		self.hud:displayCombo(self.tallies.combo, beatLen)
	end
	self:myVoices(1)
end

function Play:goodNoteHit(n: any, eventTime: number)
	local conductor = Conductor.instance
	-- a note kind with a hit of its own (Vs Tricky's fire and death notes)
	if self.scripts and self.scripts:takesPlayerNote(n) then
		return
	end
	local latencyMs = (os.clock() - eventTime) * 1000
	local noteDiff = math.floor(conductor.songPosition - n.strumTime - latencyMs)
	local score = scoreNote(noteDiff)
	local rating = judgeNote(noteDiff)
	-- the Vs Sonic.exe Unofficial songs have no "meh": what would be one counts as a bad (the user's ask)
	if rating == "meh" and self.songId and string.find(self.songId, "%-unofficial") then
		rating = "bad"
	end
	-- a script may change the judgement it's shown and counted as (VS Sonic.exe 2.5's rings turn a
	-- bad or meh into a good); the health and combo break stay the first judgement's, as in the mod
	local judgement = if self.scripts then self.scripts:adjustJudgement(n, rating) else rating
	-- a note kind that cancels some hits once judged (VS Sonic.exe's phantom notes)
	if self.scripts and self.scripts:cancelsHit(n, judgement) then
		return
	end
	local healthChange, isComboBreak = 0, false
	if rating == "sick" then
		healthChange = HEALTH_SICK_BONUS
	elseif rating == "good" then
		healthChange = HEALTH_GOOD_BONUS
	elseif rating == "bad" then
		healthChange, isComboBreak = HEALTH_BAD_BONUS, true
	elseif rating == "meh" then
		healthChange, isComboBreak = HEALTH_MEH_BONUS, true
	end
	if self.vs then
		self.vs:localHit(n, rating)
	end
	local line = self.playerStrumline
	line:hitNote(n, not isComboBreak, conductor.songPosition)
	if rating == "sick" then
		line:playNoteSplash(n.direction)
	end
	if n.holdNoteSprite then
		line:playNoteHoldCover(n.holdNoteSprite)
	end
	self:myVoices(1)
	n.judgement = judgement
	local boy = self.stage:getCharacter("boy")
	if not self:girlSings(n) and boy and boy.noteHit then
		-- a match plays only the plain sing poses, never a note kind's special animation
		boy:noteHit(n.direction, if self.customVersus then nil else n.noteData and n.noteData.kind)
	end
	self.scripts:playerNoteHit(n)
	if n.scoreable then
		self.tallies.totalNotesHit += 1
		if self.vs then
			self.vs:fairHit(score)
		end
		self:applyScore(score, judgement, healthChange, isComboBreak)
		self:popUpScore(judgement)
	end
	-- girl cheers at combo milestones and is let down when a big combo breaks
	if rating == "sick" or rating == "good" then
		self:playComboAnimation(self.tallies.combo)
	else
		self:playComboDropAnimation(self.tallies.combo)
	end
	self.lastRating = rating
end

-- SingNotes.hxc: "gf-sing" notes are the girl's alone (true: nobody else sings), "duet" notes are sung
-- by the girl as well
-- Sonic.exe Rerun's GFNote.hxc and GFsing.hxc: "GF" and "GF Sing" notes are the girl's alone, and its
-- "duetplay" notes are sung by the girl as well
-- (the build's name clean-up turned "gf" into "girl" in the charts too, so both spellings count)
local GIRL_ONLY_KINDS =
	{ ["gf-sing"] = true, ["girl-sing"] = true, GF = true, GIRL = true, ["GF Sing"] = true, ["GIRL Sing"] = true }
local GIRL_TOO_KINDS = { duet = true, duetplay = true }

-- NoteSwapEvent: the rating and combo pop-ups take another note style's pictures
function Play:setPopupStyle(styleId: string)
	local style = NoteStyles.get(styleId)
	if style and self.hud then
		self.hud.noteStyle = style
	end
end

function Play:girlSings(n: any, opponent: boolean?): boolean
	if self.customVersus then
		return false -- no girl in a match: the player whose note it is sings it
	end
	-- VS Sonic.exe 2.5 has no girl note kinds; its Slaybells stage has the girl take the opponent's notes
	if self.scripts and self.scripts.exe then
		return self.scripts.exe:girlSings(n, opponent == true)
	end
	local kind = n.noteData and n.noteData.kind
	if not (kind and (GIRL_ONLY_KINDS[kind] or GIRL_TOO_KINDS[kind])) then
		return false
	end
	local girl = self.stage:getCharacter("girl")
	if girl and girl.playSingAnimation then
		girl:playSingAnimation(n.direction, false)
		girl.holdTimer = 0
	end
	return GIRL_ONLY_KINDS[kind] == true
end

-- A long note being held keeps whoever sings it in their sing pose until it ends: the opponent
-- (PlayState.processNotes), the girl for her own notes (GFNote.hxc). The player's character
-- already keeps singing while a note key is held (BaseCharacter.isHoldingNote).
function Play:keepSinging(h: any, slot: string)
	local note = h.note or h.noteData
	local kind = note and (note.kind or (note.noteData and note.noteData.kind))
	if kind and GIRL_ONLY_KINDS[kind] then
		local girl = self.stage:getCharacter("girl")
		if girl and girl.isSinging and girl:isSinging() then
			girl.holdTimer = 0
		end
		return
	end
	if slot == "dad" then
		local dad = self.stage:getCharacter("dad")
		if dad and dad.isSinging and dad:isSinging() then
			dad.holdTimer = 0
			dad.sustainActive = true
		end
	elseif slot == "boy" then
		local boy = self.stage:getCharacter("boy")
		if boy then
			boy.sustainActive = true
		end
	end
end

-- BaseCharacter.playComboAnimation (girl only)
function Play:playComboAnimation(comboCount: number)
	local girl = self.stage:getCharacter("girl")
	local anim = "combo" .. comboCount
	if girl and girl:hasAnimation(anim) then
		girl:playAnimation(anim, true, true)
	end
end

-- BaseCharacter.playComboDropAnimation: the biggest dropN the combo reached
function Play:playComboDropAnimation(comboCount: number)
	local girl = self.stage:getCharacter("girl")
	if not girl or not girl.animations then
		return
	end
	local best = nil
	for name in girl.animations do
		local n = tonumber(string.match(name, "^drop(%d+)$"))
		if n and comboCount >= n and (best == nil or n > best) then
			best = n
		end
	end
	if best then
		girl:playAnimation("drop" .. best, true, true)
	end
end

function Play:onNoteMiss(n: any)
	local comboBefore = self.tallies.combo
	self:applyScore(-100, "miss", HEALTH_MISS_PENALTY, true)
	self:playComboDropAnimation(comboBefore)
	self:myVoices(0)
	self:playMissSound(0.5 + math.random() * 0.1)
	if self.vs then
		self.vs:localMiss(n)
	end
	local boy = self.stage:getCharacter("boy")
	local kind = if self.customVersus then nil else n.noteData and n.noteData.kind
	if boy then
		boy:noteMiss(n.direction, kind)
	end
	self.scripts:playerNoteMiss(n)
end

function Play:ghostNoteMiss(direction: number)
	-- ghost tapping (the options' Ghost Tapping, on by default): a key pressed with no note to hit
	-- costs nothing, in every mode, multiplayer too (the arrow still shows the press)
	-- (a song script can turn it off for its song: the Arby's mod does on Hard)
	if Preferences.ghostTapping and not self.noGhostTapping then
		return
	end
	-- (onNoteGhostMiss cancelled: VS Sonic.exe 2.5's rings take the miss)
	if self.scripts:cancelsGhostMiss(direction) then
		return
	end
	self.health += HEALTH_GHOST_MISS_PENALTY
	self.songScore += SCORE_GHOST_MISS_PENALTY
	if self.vs then
		self.vs:fairGhost()
	end
	self:myVoices(0)
	self:playMissSound(0.1 + math.random() * 0.1)
	if self.vs then
		self.vs:ghost(direction)
	end
	local boy = self.stage:getCharacter("boy")
	if boy then
		boy:playSingAnimation(direction, true)
	end
	self.scripts:ghostMiss(direction)
end

------------------------------------------------------------------------
-- input and notes
------------------------------------------------------------------------

-- PlayState.processInputQueue
function Play:processInputQueue()
	local events = Controls.takeNoteEvents()
	if #events == 0 then
		return
	end
	local line = self.playerStrumline
	local byDirection = { {}, {}, {}, {} }
	local inRange = line:getNotesMayHit()
	table.sort(inRange, function(a, b)
		return a.strumTime < b.strumTime
	end)
	for _, n in inRange do
		table.insert(byDirection[n.direction + 1], n)
	end
	for _, ev in events do
		-- the ring key (VS Sonic.exe 2.5's ring mechanic) belongs to the song script
		if ev.action == "NOTE_RING" then
			self.scripts:ringKey(ev.down, ev.key, ev.time)
			continue
		end
		local dir = DIRECTION_OF[ev.action]
		if dir == nil then
			continue
		end
		if ev.down then
			line:pressKey(dir, ev.key)
			local list = byDirection[dir + 1]
			if #list == 0 then
				self:ghostNoteMiss(dir)
				line:playPress(dir)
			else
				local target
				for _, n in list do
					if not n.lowPriority then
						target = n
						break
					end
				end
				target = target or list[1]
				self:goodNoteHit(target, ev.time)
				table.remove(list, table.find(list, target) :: number)
				line:playConfirm(dir)
			end
		else
			line:playStatic(dir)
			line:releaseKey(dir, ev.key)
		end
	end
end

-- notes a player is meant to leave alone: VS Sonic.exe's phantom notes, Vs Tricky's fire and halo notes
local BOT_AVOIDS = { phantomnote = true, trickyhell = true, trickydeath = true, unoffredring = true, unoffblock = true, unoffglitch = true }

-- Botplay (the pause menu): every note the player should hit is hit right on time, held to its end,
-- the ring notes too; the notes in BOT_AVOIDS are left alone
function Play:botPlay(songPos: number)
	local line = self.playerStrumline
	self.botHeld = self.botHeld or {}
	for _, n in table.clone(line.notes) do
		if not n.alive or n.hasBeenHit or n.hasMissed or n.strumTime > songPos then
			continue
		end
		local kind = n.noteData and n.noteData.kind
		if kind and BOT_AVOIDS[kind] then
			continue
		end
		local now = os.clock()
		if kind == "ringnote" then
			self.scripts:ringKey(true, "bot", now)
			self.scripts:ringKey(false, "bot", now)
			continue
		end
		local dir = n.direction
		line:pressKey(dir, "bot")
		self:goodNoteHit(n, now)
		line:playConfirm(dir)
		local hold = (n.noteData and n.noteData.length) or 0
		self.botHeld[dir] = n.strumTime + math.max(hold, 0) + 90
	end
	for dir, untilMs in self.botHeld do
		if songPos >= untilMs then
			self.botHeld[dir] = nil
			line:releaseKey(dir, "bot")
			line:playStatic(dir)
		end
	end
end

-- PlayState.processNotes
function Play:processNotes(dt: number)
	local songPos = Conductor.instance.songPosition
	local opp = self.opponentStrumline
	if self.vs then
		self.vs:processOpponent(dt, songPos)
	end
	for _, n in (if self.vs then {} else table.clone(opp.notes)) do
		if not n.alive then
			continue
		end
		local botplayHit = Strumline.processWindow(n, false, songPos)
		-- "opponentMiss" notes (Vs Whitty's OpponentMissNoteKindWhitty) are let go by
		if botplayHit and n.noteData and n.noteData.kind == "opponentMiss" then
			n.hasBeenHit = true
			n.handledMiss = true
			continue
		end
		if botplayHit and self.scripts:letsOpponentNoteGo(n) then
			n.hasBeenHit = true
			n.handledMiss = true
			continue
		end
		if botplayHit and self.scripts:takesOpponentNote(n) then
			n.hasBeenHit = true
			n.handledMiss = true
			opp:killNote(n)
			continue
		end
		if botplayHit then
			opp:hitNote(n, true, songPos)
			if n.holdNoteSprite then
				opp:playNoteHoldCover(n.holdNoteSprite)
			end
			self:theirVoices(1)
			local dad = self.stage:getCharacter("dad")
			if not self:girlSings(n, true) and dad and dad.noteHit then
				dad:noteHit(n.direction, n.noteData and n.noteData.kind)
			end
			self.scripts:opponentNoteHit(n)
		end
	end
	for _, h in opp.holdNotes do
		-- PlayState.processNotes: while the opponent holds a long note, keep them singing to its end
		-- (and the girl, for notes that are hers: GFNote.hxc)
		if not self.vs and h.alive and h.hitNote and not h.missedNote and (h.sustainLength or 0) > 0 then
			self:keepSinging(h, "dad")
		end
		if h.alive and h.missedNote and not h.handledMiss then
			h.handledMiss = true
		end
	end

	local line = self.playerStrumline
	for _, n in table.clone(line.notes) do
		if not n.alive then
			continue
		end
		local _, cont = Strumline.processWindow(n, true, songPos)
		if cont and n.hasMissed and not n.handledMiss then
			-- a note kind that may go by (Vs Tricky's fire and death notes) misses nothing
			if not self.scripts:cancelsMiss(n) then
				self:onNoteMiss(n)
			end
			n.handledMiss = true
		end
	end
	for _, h in line.holdNotes do
		if not h.alive then
			continue
		end
		if h.hitNote and not h.missedNote and h.sustainLength > 0 then
			if h.scoreable then
				self.health += HEALTH_HOLD_BONUS_PER_SECOND * dt * (self.healthGain or 1)
				self.songScore += SCORE_HOLD_BONUS_PER_SECOND * dt
				-- (a match counts how long each hold was held, for its fair score)
				h.heldMs = (h.heldMs or 0) + dt * 1000
			end
			-- a stand-in keeps singing while the note is held (real characters check the keys)
			local boy = self.stage:getCharacter("boy")
			if boy and boy.singTimer then
				boy.singTimer = math.max(boy.singTimer, 0.1)
			end
			self:keepSinging(h, "boy")
		end
		if h.missedNote and not h.handledMiss then
			h.handledMiss = true
			if self.vs and h.hitNote then
				self.vs:localDrop(h)
				if h.scoreable then
					self.vs:fairHold(h, false)
				end
			end
			-- (onNoteHoldDrop cancelled: VS Sonic.exe 2.5's rings take the drop)
			if
				h.scoreable
				and h.sustainLength > HOLD_DROP_PENALTY_THRESHOLD_MS
				and not self.scripts:cancelsHoldDrop(h)
			then
				local remainingSec = h.sustainLength / 1000
				local comboBefore = self.tallies.combo
				self:applyScore(SCORE_HOLD_DROP_PENALTY_PER_SECOND * remainingSec, "", 0, true)
				local boy = self.stage:getCharacter("boy")
				if boy then
					boy:playSingAnimation(h.direction, true)
				end
				self:playComboDropAnimation(comboBefore)
				self:myVoices(0)
				self:playMissSound(0.5 + math.random() * 0.1)
			end
		end
	end
end

------------------------------------------------------------------------
-- pause, death, end of song
------------------------------------------------------------------------

function Play:openPause()
	if self.pause or self.isPlayerDying or self.leaving then
		return
	end
	self.songAudio:pause()
	self.playerStrumline:releaseAllKeys()
	for d = 0, 3 do
		self.playerStrumline:playStatic(d)
	end
	self.scripts:setPaused(true)
	-- a mod with its own pause menu (Sonic Party Hard)
	-- (Vs Sonic.exe Unofficial's songs: its own pause menu, not in a match)
	local unoff = not self.vs and self.songId ~= nil and string.find(self.songId, "%-unofficial") ~= nil
	local PauseMenu = if self.scripts and self.scripts.sph then SphPause elseif unoff then UnoffPause else Pause
	local dad = self.stage and self.stage:getCharacter("dad")
	self.pause = PauseMenu.new(self.overlayLayer, self.clock, {
		songId = self.songId,
		opponent = dad and dad.charId,
		songName = self.songName,
		artist = self.meta and self.meta.artist,
		charter = self.meta and self.meta.charter,
		difficulty = self.difficulty,
		difficulties = self.difficulties,
		deaths = self.deathCounter,
		practice = self.isPracticeMode,
		botplay = self.isBotPlay,
	})
end

function Play:closePause()
	if not self.pause then
		return
	end
	self:closePauseOptions()
	self.pause:destroy()
	self.pause = nil
	self.scripts:setPaused(false)
	Controls.clearNoteEvents()
	-- the pause let go of every key; Botplay's held notes are held again
	for dir in self.botHeld or {} do
		self.playerStrumline:pressKey(dir, "bot")
	end
	if not self.startingSong then
		self.songAudio:resume()
		Conductor.instance:update(self.songAudio:getTime() + Conductor.instance:combinedOffset(), false)
	end
end

-- Options from the pause menu: the options menu over the paused song. What the song reads as it goes
-- (ghost tapping, flashing lights, camera zooms, subtitles, the strumline background) takes effect
-- when the song goes on; the arrows' layout (downscroll, middlescroll, the phone's arrow buttons) and
-- the scroll speed are set up when a song starts, so they take effect from the next start or restart.
function Play:openPauseOptions()
	if self.pauseOptions or not self.pause then
		return
	end
	local layer = Instance.new("Frame")
	layer.Name = "PauseOptions"
	layer.BackgroundTransparency = 1
	layer.BorderSizePixel = 0
	layer.Size = UDim2.fromScale(1, 1)
	layer.ZIndex = 6000
	layer.Parent = self.overlayLayer
	self.pauseOptionsLayer = layer
	self.pauseOptionsDone = false
	local Options = require(Funkin.States.Options) :: any
	local o = Options.new(nil, {
		inGame = true,
		onClose = function()
			self.pauseOptionsDone = true
		end,
	})
	o:create(layer)
	self.pauseOptions = o
	self.pause:setVisible(false)
end

function Play:closePauseOptions()
	local o = self.pauseOptions
	if not o then
		return
	end
	self.pauseOptions = nil
	o:destroy()
	if self.pauseOptionsLayer then
		self.pauseOptionsLayer:Destroy()
		self.pauseOptionsLayer = nil
	end
	if self.pause then
		self.pause:setVisible(true)
	end
end

function Play:restartSong()
	self:closePause()
	self:closeGameOver()
	self:startCountdownFresh()
end

function Play:switchTo(stateName: string, args: any?, opts: any?)
	if self.leaving then
		return
	end
	self.leaving = true
	self.songAudio:pause()
	local m = States:FindFirstChild(stateName)
	self.manager:switch(require(m :: ModuleScript) :: any, args, opts)
end

-- PauseSubState.quitToMenu / GameOverSubState: back to the menu under the sticker transition
function Play:exitToMenu()
	self:closePause()
	local opts = { stickers = self.stickerPack }
	if self.isStoryMode then
		self:switchTo("StoryMenu", nil, opts)
	else
		self:switchTo("MainMenu", { openFreeplay = true }, opts)
	end
end

-- Reload Song: the song screen built again, with every picture and sound fetched again (what
-- already arrived comes at once), the deaths and practice mode kept
function Play:reloadSong()
	if self.leaving then
		return
	end
	Assets.forgetAllFetched()
	local args = table.clone(self.args)
	args.deaths = self.deathCounter
	args.practice = self.isPracticeMode
	args.botplay = self.isBotPlay
	self.leaving = true
	self.songAudio:pause()
	self.manager:switch(Play, args, { skipTransOut = true, skipTransIn = true })
end

function Play:changeDifficulty(difficulty: string)
	if self.leaving then
		return
	end
	local args = table.clone(self.args)
	args.difficulty = difficulty
	args.deaths = self.deathCounter
	args.practice = self.isPracticeMode
	if difficulty ~= self.difficulty then
		args.campaignScore = 0
		args.campaignTallies = nil
	end
	self.leaving = true
	self.songAudio:pause()
	self.manager:switch(Play, args, { skipTransOut = true, skipTransIn = true })
end

-- PlayState.endSong: save the score, then the next song, or the results screen
function Play:endSong()
	if self.songEnded then
		return
	end
	self.songEnded = true
	if self.vs then
		self.vs:finish()
		return
	end
	local score = math.floor(self.songScore)
	local t = self.tallies
	-- a run that used Botplay keeps nothing: no score saved, no results, straight back to the menu
	-- (in Story Mode the next song still comes, and the week ends the same way)
	if self.usedBotPlay then
		local index = table.find(self.playlist, self.songId) or #self.playlist
		if self.isStoryMode and index < #self.playlist then
			local args = table.clone(self.args)
			args.songId = self.playlist[index + 1]
			args.deaths = self.deathCounter
			args.practice = self.isPracticeMode
			args.botplay = true
			self.leaving = true
			self.manager:switch(Play, args, { skipTransOut = true, skipTransIn = true })
		else
			self:exitToMenu()
		end
		return
	end
	if not self.isStoryMode then
		-- Save.isSongHighScore is checked before the new score is saved
		local prev = Save.getSongScore(self.songId, self.difficulty, self.variation)
		local isNewHighscore = false
		if not self.isPracticeMode then
			isNewHighscore = prev == nil or score > prev.score
			Save.setSongScore(self.songId, self.difficulty, self.variation, { score = score, tallies = table.clone(t) })
		end
		local artist = self.meta and self.meta.artist
		self:zoomIntoResultsScreen({
			storyMode = false,
			songId = self.songId,
			difficulty = self.difficulty,
			variation = self.variation,
			characterId = self.characters.boy,
			title = if artist and artist ~= "" then self.songName .. " by " .. artist else self.songName,
			score = score,
			tallies = table.clone(t),
			isNewHighscore = isNewHighscore,
			isPracticeMode = self.isPracticeMode,
			prevScoreData = prev,
		})
		return
	end
	if not self.isPracticeMode then
		Save.setSongScore(self.songId, self.difficulty, self.variation, { score = score, tallies = table.clone(t) })
	end
	self.campaignScore += score
	local ct = self.campaignTallies
	for k, v in t do
		if k == "maxCombo" then
			ct.maxCombo = math.max(ct.maxCombo or 0, v)
		elseif k ~= "combo" then
			ct[k] = (ct[k] or 0) + v
		end
	end
	local index = table.find(self.playlist, self.songId) or #self.playlist
	if index < #self.playlist then
		local args = table.clone(self.args)
		args.songId = self.playlist[index + 1]
		args.campaignScore = self.campaignScore
		args.campaignTallies = ct
		args.deaths = self.deathCounter
		args.practice = self.isPracticeMode
		self.leaving = true
		self.manager:switch(Play, args, { skipTransOut = true, skipTransIn = true })
	else
		local isNewHighscore = false
		if not self.isPracticeMode and self.campaignId then
			local prev = Save.getLevelScore(self.campaignId, self.difficulty)
			isNewHighscore = prev == nil or self.campaignScore > prev.score
			Save.setLevelScore(self.campaignId, self.difficulty, { score = self.campaignScore, tallies = ct })
		end
		self:zoomIntoResultsScreen({
			storyMode = true,
			songId = self.songId,
			difficulty = self.difficulty,
			variation = self.variation,
			characterId = self.characters.boy,
			title = self.args.campaignTitle or self.songName,
			score = self.campaignScore,
			tallies = table.clone(ct),
			isNewHighscore = isNewHighscore,
			isPracticeMode = self.isPracticeMode,
		})
	end
end

-- zoomIntoResultsScreen: the screen fades to black over 0.6 s, then the results screen opens
-- (the camera pan onto Girl is left out; it is hidden by the fade)
function Play:zoomIntoResultsScreen(resultsArgs: any)
	resultsArgs.stickerPack = self.stickerPack
	self.songAudio:pause()
	self.fx:fade(Color3.new(0, 0, 0), 0.6, false, function()
		if self.leaving then
			return
		end
		self.leaving = true
		-- switch on the next frame, so the fade finishes its own update before Play is destroyed
		self.clock:timer(0, 1, function()
			local m = States:FindFirstChild("Results")
			self.manager:switch(
				require(m :: ModuleScript) :: any,
				resultsArgs,
				{ skipTransOut = true, skipTransIn = true }
			)
		end)
	end)
end

-- GameOverSubState: everything goes black except the player's character, who plays its death
-- animations. A stand-in box (no pictures uploaded yet) gets the "YOU DIED" card instead.
local GAME_OVER_ZOOM_RATE = 0.5 -- seconds, CAMERA_ZOOM_DURATION in the original

-- the character scripts' GameOverSubState.musicSuffix and blueBallSuffix (bf-pixel, pico-pixel,
-- pico-playable, pico-blazin and pico-holding-nene.hxc)
local DEATH_SUFFIXES = {
	["boy-pixel"] = { "-pixel", "-pixel" },
	["pico-pixel"] = { "-pixel-pico", "-pixel-pico" },
	["pico-playable"] = { "-pico", "-pico" },
	["pico-blazin"] = { "-pico", "-pico-gutpunch" },
	["pico-holding-nene"] = { "-pico", "-pico-and-nene" },
	["pico-whitty"] = { "-pico", "-pico" }, -- Vs Whitty's Pico (pico-whitty.hxc, a pico-playable)
	-- Vs Tricky (bftricky.hxc, bfhell.hxc)
	["bftricky"] = { "Trickster", "-sign" },
	["bfhell"] = { "Trickster", "-sign" },
	-- VS Sonic.exe 2.5 (sonicprey.hxc, starvedtails.hxc)
	["sonicprey"] = { "Prey", "-prey" },
	["sonic-peelout"] = { "Prey", "-prey" },
	["starvedtails"] = { "Starved", "-starved" },
	-- the Miku mod (GameOverSubstate: when Miku plays, her own "-miku" sounds)
	["miku-playable"] = { "-miku", "-miku" },
}

-- GameOverSubState.resolveMusicPath: the sound with the suffix, or with its last parts dropped
local function deathSound(base: string, suffix: string): string
	while suffix ~= "" do
		if Assets.getSound(base .. suffix) then
			return base .. suffix
		end
		suffix = string.match(suffix, "^(.*)%-[^%-]*$") or ""
	end
	return base
end

function Play:openGameOver()
	self.isPlayerDying = true
	self.deathCounter += 1
	self.songAudio:pause()
	self.playerStrumline:releaseAllKeys()
	local boy = self.stage:getCharacter("boy")
	local real = boy ~= nil and boy.placeOnStage ~= nil
	-- a character with no death animations of its own (a stand-in, or a mod character like Hijinx's)
	-- gets the base game's game over: Boyfriend's death, where the player's character stood
	local fallbackFrom: string? = nil
	if not (real and boy:hasAnimation("firstDeath")) then
		local fb = self.stage:changeCharacter("boy", "boy")
		if fb and fb.placeOnStage and fb:hasAnimation("firstDeath") then
			fallbackFrom = if boy then boy.charId else nil
			boy = fb
			real = true
		end
	end
	local hasDeath = real and boy:hasAnimation("firstDeath")

	local root = Instance.new("Frame")
	root.Name = "GameOver"
	root.BackgroundColor3 = Color3.new(0, 0, 0)
	root.BorderSizePixel = 0
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = 6000
	local g = { root = root, confirmed = false, canInput = false, boy = if real then boy else nil }
	g.fallbackFrom = fallbackFrom
	-- a song script's own game over (Kapi's arcade machine), if it has one and its sounds are there;
	-- otherwise the usual one
	g.style = if hasDeath and not fallbackFrom then self.scripts:deathStyle() else nil
	if g.style and not (Assets.getSound(g.style.music) and Assets.getSound(g.style.lossSound)) then
		g.style = nil
	end
	-- the player's own script sets these, or the opponent's (starvedtails.hxc, sonicprey.hxc set them
	-- from wherever they stand)
	local suffixes = if real and not fallbackFrom then DEATH_SUFFIXES[boy.charId] else nil
	if real and not fallbackFrom and not suffixes then
		for _, c in self.stage.characters or {} do
			if c.charId and DEATH_SUFFIXES[c.charId] then
				suffixes = DEATH_SUFFIXES[c.charId]
				break
			end
		end
	end
	-- a song script's own game over for this death (2hot: the can blew up on Pico)
	local over = self.deathOverride
	if over and real and not fallbackFrom then
		suffixes = { over.musicSuffix, over.blueBallSuffix }
		g.animSuffix = over.animationSuffix or ""
		g.override = over
	end
	g.animSuffix = g.animSuffix or ""
	g.musicKey = deathSound("gameOver", if suffixes then suffixes[1] else "")
	g.endKey = deathSound("gameOverEnd", if suffixes then suffixes[1] else "")
	-- GameOverSubState.isStarting: a "gameOverStart" piece plays once before the loop, if there is one
	if
		suffixes
		and Assets.hasRealSound("gameOverStart" .. suffixes[1])
		and Assets.getSound("gameOverStart" .. suffixes[1])
	then
		g.startKey = "gameOverStart" .. suffixes[1]
	end
	g.lossKey = if suffixes and Assets.getSound("fnf_loss_sfx" .. suffixes[2])
		then "fnf_loss_sfx" .. suffixes[2]
		else "fnf_loss_sfx"
	self.gameOver = g

	if real then
		-- the black goes behind the character, on the game layer
		root.ZIndex = -100000
		root.Parent = self.gameLayer
		self.stage:setDeathMode(true)
		self.scripts:setVisible(false)
		self.hudLayer.Visible = false
		boy.canPlayOtherAnims = true
		boy.isDead = true
		boy:resetCharacter()
		-- camera on the character, without the usual camera offsets, plus the death ones
		local fx, fy = boy:focusPoint()
		local data = boy.data
		local camOff = data.cameraOffsets or { 0, 0 }
		local stageCam = boy.stageCameraOffsets or { 0, 0 }
		local death = data.death or {}
		local deathOff = death.cameraOffsets or { 0, 0 }
		if g.override then
			deathOff = { deathOff[1] + (g.override.cameraX or 0), deathOff[2] + (g.override.cameraY or 0) }
		end
		if self.cameraTween then
			self.cameraTween:cancel()
			self.cameraTween = nil
		end
		self.camGame:follow(
			fx - camOff[1] - stageCam[1] + deathOff[1],
			fy - camOff[2] - stageCam[2] + deathOff[2],
			CAMERA_FOLLOW_RATE / 2
		)
		self.camGame.zoom = self.stageZoom
		g.targetZoom = self.stageZoom * (death.cameraZoom or 1)
		local hasSuffixed = g.animSuffix ~= "" and boy:hasAnimation("firstDeath" .. g.animSuffix)
		if not hasSuffixed then
			g.animSuffix = ""
		end
		if not hasDeath then
			Audio.playOnce("fnf_loss_sfx")
			g.musicTimer = self.clock:wait(2.4, function()
				if self.gameOver == g and not g.confirmed then
					self:startDeathMusic()
				end
			end)
		elseif boy:hasAnimation("fakeoutDeath") and math.random() < 1 / 4096 then
			boy:playAnimation("fakeoutDeath", true)
		else
			boy:playAnimation("firstDeath" .. g.animSuffix, true)
			Audio.playOnce(if g.style then g.style.lossSound else g.lossKey)
			-- pico-playable.hxc: Nene throws her knife while Pico falls (not in the explosion death)
			if (boy.charId == "pico-playable" or boy.charId == "pico-whitty") and g.animSuffix == "" then
				self:neneKnifeToss(g, boy)
			end
			-- pico-whitty.hxc: the haymaker death flashes white behind him and the camera jumps in
			if g.override and g.override.haymaker and g.animSuffix == "-haymaker" then
				self:haymakerFlash(g)
			end
			if g.style then
				g.style.start(boy)
			end
			-- pico-blazin.hxc: the music and the loop start 1.25 s in, in time with his fall
			if boy.charId == "pico-blazin" then
				g.musicTimer = self.clock:wait(1.25, function()
					if self.gameOver == g and not g.confirmed then
						self:startDeathMusic()
						boy:playAnimation("deathLoop", true)
					end
				end)
			end
		end
	else
		root.Parent = self.overlayLayer
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 0.2)
		label.Position = UDim2.fromScale(0, 0.4)
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextColor3 = Color3.fromRGB(49, 176, 209)
		label.Text = "YOU DIED"
		label.ZIndex = 6001
		label.Parent = root
		g.label = label
		Audio.playOnce("fnf_loss_sfx")
		g.musicTimer = self.clock:wait(2.4, function()
			if self.gameOver == g and not g.confirmed then
				self:startDeathMusic()
			end
		end)
	end
	-- input waits a second, so a mashed key doesn't skip the game over
	self.clock:wait(1, function()
		g.canInput = true
	end)
end

-- pico-playable.hxc createDeathSprites: Nene's knife toss, where she stood (120 to the right),
-- just behind Pico, gone when it ends
local KNIFE_TOSS = "shared/characters/NeneKnifeToss"
-- pico-whitty.hxc: Vs Whitty's Nene, 190 right and 70 down of where she stood
local KNIFE_TOSS_WHITTY = "shared/characters/nene-whitty/neneStandingKnifeToss"
function Play:neneKnifeToss(g: any, boy: any)
	local girl = self.stage:getCharacter("girl")
	local whitty = boy.charId == "pico-whitty"
	local path = if whitty then KNIFE_TOSS_WHITTY else KNIFE_TOSS
	if not girl or not Assets.hasData("Atlases", path) then
		return
	end
	local k = Sprite.atlas(self.gameLayer, path, "")
	k:addByPrefix("throw", if whitty then "neneStandingKnifeToss" else "knife toss0", 24, false)
	k:play("throw", true)
	k.x = (girl.originalX or girl.x) + (if whitty then 190 else 120)
	k.y = (girl.originalY or girl.y) + (if whitty then 70 else 0)
	k.zIndex = (boy.zIndex or 0) - 5
	k.onFinish = function()
		k.visible = false
	end
	g.knife = k
end

-- pico-whitty.hxc, firstDeath-haymaker: on its second frame a white flash behind Pico fades out in
-- 0.25 s, and the camera zooms 0.2 closer and eases back over a second
function Play:haymakerFlash(g: any)
	local white = Instance.new("Frame")
	white.Name = "HaymakerFlash"
	white.BackgroundColor3 = Color3.new(1, 1, 1)
	white.BorderSizePixel = 0
	white.Size = UDim2.fromScale(3, 3)
	white.Position = UDim2.fromScale(-1, -1)
	white.BackgroundTransparency = 1
	white.ZIndex = -99999 -- over the black, under Pico
	white.Parent = self.gameLayer
	g.flash = white
	g.targetZoom += 0.2
	self.camGame.zoom = g.targetZoom
	local back = g.targetZoom - 0.2
	local t0 = g.targetZoom
	self.clock:tween(1, t0, back, Clock.Ease.expoOut, function(z: number)
		if self.gameOver == g then
			g.targetZoom = z
		end
	end)
	self.clock:wait(1 / 24, function()
		if self.gameOver ~= g or g.confirmed then
			return
		end
		white.BackgroundTransparency = 0
		self.clock:tween(0.25, 0, 1, nil, function(f: number)
			if white.Parent then
				white.BackgroundTransparency = f
			end
		end)
	end)
end

function Play:startDeathMusic()
	local g = self.gameOver
	if g and not g.music then
		if g.startKey and not g.style then
			-- the start piece once, then the loop
			local start = Audio.loadLoop(g.startKey, 1)
			start.sound.Looped = false
			g.music = start
			start.sound.Ended:Once(function()
				if self.gameOver == g and g.music == start and not g.confirmed then
					start:destroy()
					g.music = Audio.loadLoop(g.musicKey or "gameOver", 1)
					g.music:play(true)
				end
			end)
			start:play(true)
			return
		end
		g.music = Audio.loadLoop(if g.style then g.style.music else (g.musicKey or "gameOver"), 1)
		g.music:play(true)
	end
end

function Play:closeGameOver()
	local g = self.gameOver
	if not g then
		return
	end
	if g.musicTimer then
		g.musicTimer:cancel()
	end
	if g.music then
		g.music:destroy()
	end
	g.root:Destroy()
	for child, wasShown in g.hidden or {} do
		if wasShown and child.Parent then
			child.Visible = true
		end
	end
	if g.knife then
		g.knife:destroy()
		g.knife = nil
	end
	if g.fried then
		g.fried:destroy()
		g.fried = nil
	end
	if g.flash then
		g.flash:Destroy()
		g.flash = nil
	end
	if g.style then
		g.style.stop()
	end
	if g.boy then
		g.boy.isDead = false
		g.boy:resetCharacter()
		if g.fallbackFrom then
			-- back to the player's own character after the stand-in game over
			self.stage:changeCharacter("boy", g.fallbackFrom)
		end
		self.stage:setDeathMode(false)
		self.hudLayer.Visible = true
	end
	self.gameOver = nil
	self.isPlayerDying = false
end

-- GameOverSubState: everything but the dead character goes, including what a song script drew
-- itself on the game layer (a mod's own background, its rain); each frame, so nothing a script
-- shows again stays up. What it hides comes back on a retry.
function Play:hideAllButTheDead()
	local g = self.gameOver
	if not g or not g.boy or g.style then
		return
	end
	local keep = g.keep
	if not keep then
		keep = { [g.root] = true }
		for _, part in g.boy.parts or {} do
			if part and part.gui then
				keep[part.gui] = true
			end
		end
		if g.boy.box then
			keep[g.boy.box] = true
		end
		g.keep = keep
		g.hidden = {}
	end
	if g.knife and g.knife.gui then
		keep[g.knife.gui] = true
	end
	for _, child in self.gameLayer:GetChildren() do
		if not keep[child] and not g.hidden[child] and child:IsA("GuiObject") then
			g.hidden[child] = true
			if child.Visible then
				child.Visible = false
			else
				g.hidden[child] = false -- was hidden already: stays hidden after
			end
		elseif g.hidden[child] == true and child:IsA("GuiObject") and child.Visible then
			child.Visible = false
		end
	end
end

function Play:updateGameOver(dt: number)
	local g = self.gameOver
	local boy = g.boy
	if boy then
		self.stage:update(dt, 125, false, false)
		self.camGame.zoom += (g.targetZoom - self.camGame.zoom) * (1 - math.exp(-dt / GAME_OVER_ZOOM_RATE * 3))
		self.camGame:update(dt)
		-- after the first death animation, the loop and the music
		if
			not g.confirmed
			and string.sub(boy:getCurrentAnimation(), 1, 10) == "firstDeath"
			and boy:isAnimationFinished()
		then
			self:startDeathMusic()
			boy:playAnimation("deathLoop" .. (g.animSuffix or ""))
			if g.style then
				g.style.loop()
			end
			-- pico-whitty.hxc: the electricity crackles while he lies there
			if g.animSuffix == "-haymaker" and not g.fried then
				g.fried = Audio.loadLoop("whitty_haymakerFried", 1)
				g.fried:play(true)
			end
		end
		-- pico-playable.hxc onAnimationFrame: the music and the loop start on frame 35 of his fall
		if
			not g.confirmed
			and not g.music
			and (boy.charId == "pico-playable" or boy.charId == "pico-whitty")
			and boy:getCurrentAnimation() == "firstDeath"
			and boy.curPart
			and boy.curPart.getCurFrame
			and boy.curPart:getCurFrame() >= 35
		then
			self:startDeathMusic()
			boy:playAnimation("deathLoop")
		end
		if g.knife then
			g.knife:update(dt)
		end
		if g.style then
			g.style.update(dt)
		end
	end
	if g.confirmed or not g.canInput then
		return
	end
	if Controls.justPressed("ACCEPT") then
		g.confirmed = true
		if g.music then
			g.music:destroy()
			g.music = nil
		end
		Audio.playOnce(if g.style then g.style.endSound else (g.endKey or "gameOverEnd"))
		if g.fried then
			-- pico-whitty.hxc deathConfirm-haymaker: the crackle stops, the retry zap plays, the flash goes
			g.fried:destroy()
			g.fried = nil
			Audio.playOnce("whitty_haymakerFriedRetry")
		end
		if g.flash then
			g.flash.BackgroundTransparency = 1
		end
		if g.style then
			g.style.confirm()
		end
		if boy then
			local confirm = "deathConfirm" .. (g.animSuffix or "")
			if boy:hasAnimation(confirm) then
				boy:playAnimation(confirm, true)
			end
		elseif g.label then
			g.label.TextColor3 = Color3.new(1, 1, 1)
		end
		local delay = if boy and boy.data.death then boy.data.death.preTransitionDelay or 0 else 0
		self.clock:wait(0.7 + delay, function()
			self.fx:fade(Color3.new(0, 0, 0), 2, false, function()
				self:restartSong()
				self.fx:fade(Color3.new(0, 0, 0), 0.3, true)
			end)
		end)
	elseif Controls.justPressed("BACK") then
		g.confirmed = true
		self:closeGameOver()
		self.isPlayerDying = true
		self.deathCounter = 0
		self:exitToMenu()
	end
end

------------------------------------------------------------------------
-- frame
------------------------------------------------------------------------

function Play:update(dt: number)
	self.clock:update(dt)
	if self.keybindHint and not self.pause then
		self.keybindHint:update(dt)
	end
	if self.destroyed then
		return
	end
	self.fx:update(dt)
	if self.destroyed then
		return
	end
	if self.leaving then
		self:render()
		return
	end

	if self.pause or self.gameOver or (self.vs and self.vs.resultsShown) then
		MobileControls.setMode("menu")
		-- (a match's results: a tap anywhere goes back to the lobby)
		if self.gameOver or (self.vs and self.vs.resultsShown) then
			-- a tap anywhere is "retry"
			MobileControls.setTargets(nil)
		end
	else
		MobileControls.setMode("gameplay")
		MobileControls.followStrums(self.playerStrumline)
	end

	if self.gameOver then
		Controls.clearNoteEvents()
		self:updateGameOver(dt)
		self:render()
		return
	end

	if self.pauseOptions then
		Controls.clearNoteEvents()
		self.pauseOptions:update(dt)
		if self.pauseOptionsDone then
			self:closePauseOptions()
		end
		self:render()
		return
	end

	if self.pause then
		Controls.clearNoteEvents()
		local choice, value = self.pause:update(dt)
		if choice == "resume" then
			self:closePause()
		elseif choice == "restart" then
			self:restartSong()
		elseif choice == "reload" then
			self:reloadSong()
		elseif choice == "practice" then
			-- PauseSubState.enablePracticeMode: stays paused, the menu loses that entry
			self.isPracticeMode = true
			self.pause.info.practice = true
			self.pause:setMode("standard")
		elseif choice == "botplay" then
			-- stays paused; a run that used it keeps no score or results, even if it's turned off again
			self.isBotPlay = not self.isBotPlay
			if self.isBotPlay then
				self.usedBotPlay = true
			end
			self.pause.info.botplay = self.isBotPlay
			self.pause:setMode("standard")
		elseif choice == "difficulty" then
			self:changeDifficulty(value)
		elseif choice == "options" then
			self:openPauseOptions()
		elseif choice == "exit" then
			self:exitToMenu()
		end
		self:render()
		return
	end

	local conductor = Conductor.instance
	local stepHit, beatHit
	if self.startingSong then
		-- an opening cutscene holds the countdown back (Stranger Danger)
		if self.vs and self.vs:syncStart() then
			-- both players count down from the same moment
		elseif not (self.scripts and self.scripts:holdsStart(dt)) then
			stepHit, beatHit = conductor:update(conductor.songPosition + dt * 1000, false)
			self:updateCountdown()
		end
	else
		self.songAudio:update(dt)
		local target = self.songAudio:getTime() + conductor:combinedOffset()
		local diff = math.abs(target - conductor.songPosition)
		if self.songAudio.playing and diff <= CONDUCTOR_DRIFT_THRESHOLD then
			local ratio = 1 - math.exp(-MUSIC_EASE_RATIO * dt)
			stepHit, beatHit =
				conductor:update(conductor.songPosition + (target - conductor.songPosition) * ratio, false)
		else
			stepHit, beatHit = conductor:update(target, false)
		end
	end
	local songPos = conductor.songPosition

	if self.vs then
		-- no pausing a match: BACK twice leaves it
		self.vs:update(dt)
	elseif Controls.justPressed("PAUSE") then
		self:openPause()
		self:render()
		return
	end
	if Controls.justPressed("RESET") and not self.isPracticeMode and not self.vs then
		self.health = HEALTH_MIN
	end

	self:processSongEvents(songPos)

	-- camera zoom and bop
	local decay = 0.95 ^ (dt * 60)
	self.cameraBopMultiplier = 1 + (self.cameraBopMultiplier - 1) * decay
	local vs = self.viewScale or 1
	self.camGame.zoom = self.currentCameraZoom * self.cameraBopMultiplier * vs
	self.camHUD.zoom = vs + (self.camHUD.zoom - vs) * decay

	if stepHit then
		local step = conductor.currentStep
		self.hud:stepHit(step, conductor:stepLengthMs())
		self.stage:stepHit(step)
		if
			Preferences.zoomCamera
			and self.camHUD.zoom / vs < MAX_RELATIVE_CAM_ZOOM
			and self.cameraZoomRate > 0
			and step % (self.cameraZoomRate * 4) == 0
		then
			self.cameraBopMultiplier = self.cameraBopIntensity
			self.camHUD.zoom += self.hudCameraZoomIntensity * vs
		end
	end
	if beatHit then
		self.stage:beatHit(conductor.currentBeat)
	end
	self.scripts:onTime(conductor.currentBeat, conductor.currentStep)

	-- notes and input
	self.playerStrumline:update(dt, songPos)
	self.opponentStrumline:update(dt, if self.vs then songPos - VersusConfig.REMOTE_DISPLAY_DELAY_MS else songPos)
	if self.isBotPlay and not self.vs then
		Controls.clearNoteEvents()
		self:botPlay(songPos)
	end
	self:processInputQueue()
	-- PlayState.isInCutscene: a song script's scene stops the notes from being hit (they still scroll)
	if not self.isInCutscene then
		self:processNotes(dt)
	end

	-- health
	self.health = math.clamp(self.health, HEALTH_MIN, HEALTH_MAX)
	if self.health <= HEALTH_MIN and not self.isPracticeMode and not self.isPlayerDying and not self.vs then
		self:openGameOver()
	end

	if not self.vs then
		if self.usedBotPlay then
			self.hud.scoreText.Text = "BOTPLAY"
		else
			self.hud:setScore(math.floor(self.songScore))
		end
	end
	self.hud:update(dt, self.health)
	local holding, pressed = false, false
	for _, action in NOTE_ACTIONS do
		holding = holding or Controls.pressed(action)
		pressed = pressed or Controls.justPressed(action)
	end
	self.stage:update(dt, conductor:stepLengthMs(), holding, pressed)
	self.scripts:update(dt, conductor.songPosition)
	self.camGame:update(dt)
	self.camGame:updateShake(dt)
	self.camHUD:updateShake(dt)

	if not self.startingSong and self.songAudio.finished then
		self:endSong()
	end
	self:render()
end

function Play:render()
	-- a camera shake moves the whole game view for this frame only
	-- (FlxCamera.shake moves the camera's whole picture, the pieces that don't scroll too)
	local cam = self.camGame
	-- (only while it shakes, so a script that slides the game layer itself isn't undone)
	local shaking = (cam.shakeX or 0) ~= 0 or (cam.shakeY or 0) ~= 0
	if shaking or self.wasShaking then
		self.gameLayer.Position = UDim2.fromScale((cam.shakeX or 0) / GAME_W, (cam.shakeY or 0) / GAME_H)
	end
	self.wasShaking = shaking
	-- camHUD's own shake, and a script's sway of camHUD (hudShakeX / hudShakeY / hudAngle)
	local hc = self.camHUD
	local hx = (hc.shakeX or 0) + (self.hudShakeX or 0)
	local hy = (hc.shakeY or 0) + (self.hudShakeY or 0)
	local ha = self.hudAngle or 0
	local hudMoved = hx ~= 0 or hy ~= 0 or ha ~= 0
	if hudMoved or self.hudWasMoved then
		self.hudLayer.Position = UDim2.fromScale(hx / GAME_W, hy / GAME_H)
		self.hudLayer.Rotation = ha
	end
	self.hudWasMoved = hudMoved
	self.stage:render(cam)
	if not self.stage.deathMode then
		self.scripts:render(cam)
	else
		self:hideAllButTheDead()
	end
	if self.gameOver and self.gameOver.knife then
		self.gameOver.knife:render(cam)
	end
	self:renderCameraPanel()
	-- a song script can fade the whole HUD (camHUD.alpha), notes and all
	local hudAlpha = self.hudAlpha or 1
	-- (and a song script can fade one side's arrows on their own)
	-- Options > Show Opponent Notes off: the opponent's arrows, notes, holds and splashes go, in every
	-- layout (middlescroll or not, a match, the phone's arrow buttons); on, middlescroll fades them
	self.opponentStrumline.alpha = if self.opponentStrumline.hidden or not self:opponentNotesShown()
		then 0
		else hudAlpha * (self.opponentStrumAlpha or 1) * (self.middleOpponentAlpha or 1)
	self.playerStrumline.alpha = if self.playerStrumline.hidden then 0 else hudAlpha * (self.playerStrumAlpha or 1)
	-- the lane layer follows the HUD layer (hidden, turned or moved with it by a song script)
	local lane, hudL = self.laneLayer, self.hudLayer
	lane.Visible, lane.Rotation, lane.Position = hudL.Visible, hudL.Rotation, hudL.Position
	self.opponentStrumline:render(self.camHUD)
	self.playerStrumline:render(self.camHUD)
	if self.keybindHint then
		self.keybindHint:render(self.camHUD, self.playerStrumline, hudAlpha)
	end
	self.hud:render(self.camHUD, hudAlpha)
	if not self.stage.deathMode then
		self.scripts:renderHud(self.camHUD)
	end
	if self.pause then
		self.pause:render()
	end
	if self.vs then
		self.vs:render()
	end
end

------------------------------------------------------------------------
-- CameraPanelEvent (V.S. Whitty X-PANSION's scripts/events/CameraPanelEvent.hxc): a second game
-- camera, half the screen wide, that slides in from the left showing a character close up.
-- Roblox draws a picture only once, so the panel holds a copy of the game layer, kept in step with
-- it every frame and placed so it shows what the panel camera would.
------------------------------------------------------------------------

local PANEL_W = GAME_W / 2

function Play:resetCameraPanel()
	local p = self.panel
	if not p then
		return
	end
	if p.slideTween then
		p.slideTween:cancel()
		p.slideTween = nil
	end
	p.x = -PANEL_W
	if p.clip then
		p.clip.Visible = false
	end
end

function Play:cameraPanelEvent(v: any)
	if type(v) ~= "table" then
		return
	end
	local p = self.panel
	if not p then
		p = { x = -PANEL_W, zoom = 1, targetX = 0, targetY = 0 }
		self.panel = p
	end
	local open = v.type ~= false
	local char = tonumber(v.char) or 1
	local ox, oy = tonumber(v.x) or 0, tonumber(v.y) or 0
	local offset = tonumber(v.offset) or 0
	local zoom = tonumber(v.zoom) or 1
	local duration = tonumber(v.duration) or 4
	local ease = tostring(v.ease or "expo")
	local seconds = Conductor.instance:stepLengthMs() * duration / 1000
	local easeFn = if ease == "INSTANT" then nil else songEventEase(ease, v.easeDir)
	if ease ~= "INSTANT" and not easeFn then
		return
	end
	if char == 3 then
		-- "Zoom": the panel camera's own zoom (not times the stage's)
		if p.zoomTween then
			p.zoomTween:cancel()
		end
		p.zoomTween = self.clock:tween(seconds, p.zoom, zoom, easeFn, function(z)
			p.zoom = z
		end)
		return
	end
	if open then
		local slot = if char == 0 then "boy" elseif char == 1 then "dad" elseif char == 2 then "girl" else nil
		local x, y = ox, oy
		if slot then
			local c = self.stage:getCharacter(slot)
			if not c then
				return
			end
			local fx, fy = c:focusPoint()
			x += fx
			y += fy
		end
		p.targetX, p.targetY = x, y
	end
	local to = (if open then 0 else -PANEL_W) + offset
	if p.slideTween then
		p.slideTween:cancel()
		p.slideTween = nil
	end
	if ease == "INSTANT" or seconds <= 0 then
		p.x = to
	else
		p.slideTween = self.clock:tween(seconds, p.x, to, easeFn, function(x)
			p.x = x
		end)
	end
end

local PANEL_GUI_PROPS = {
	"Position",
	"Size",
	"Visible",
	"ZIndex",
	"Rotation",
	"AnchorPoint",
	"BackgroundTransparency",
	"BackgroundColor3",
	"ClipsDescendants",
}
local PANEL_IMAGE_PROPS =
	{ "Image", "ImageRectOffset", "ImageRectSize", "ImageTransparency", "ImageColor3", "ResampleMode", "ScaleType" }

local function panelSources(layer: Instance, skip: { [Instance]: boolean }): { Instance }
	local list = {}
	for _, child in layer:GetChildren() do
		if not skip[child] then
			table.insert(list, child)
			for _, d in child:GetDescendants() do
				table.insert(list, d)
			end
		end
	end
	return list
end

-- extraPanels (a song script's own cameras over the game, Yourself's camLeft and camRight): the same
-- kind of copy, each with its own place (x), width (w), zoom (absolute: the zoom as drawn) and target
function Play:renderCameraPanel()
	local skip = {}
	if self.panel and self.panel.clip then
		skip[self.panel.clip] = true
	end
	for _, q in self.extraPanels or {} do
		if q.clip then
			skip[q.clip] = true
		end
	end
	if self.panel then
		self:renderOnePanel(self.panel, skip)
		if self.panel.clip then
			skip[self.panel.clip] = true
		end
	end
	for _, q in self.extraPanels or {} do
		self:renderOnePanel(q, skip)
		if q.clip then
			skip[q.clip] = true
		end
	end
end

function Play:renderOnePanel(p: any, skip: { [Instance]: boolean })
	local W = p.w or PANEL_W
	local shown = p.x > -W + 0.5
		and p.x < GAME_W - 0.5
		and p.visible ~= false
		and not (self.stage and self.stage.deathMode)
	if not shown then
		if p.clip then
			p.clip.Visible = false
		end
		return
	end
	if not p.clip then
		local clip = Instance.new("Frame")
		clip.Name = "CameraPanel" .. tostring(p.zOrder or "")
		clip.BackgroundColor3 = Color3.new(0, 0, 0)
		clip.BorderSizePixel = 0
		clip.ClipsDescendants = true
		clip.ZIndex = (p.zBase or 100000) + (p.zOrder or 0)
		clip.Parent = self.gameLayer
		local inner = Instance.new("Frame")
		inner.Name = "View" .. tostring(p.zOrder or "")
		inner.BackgroundTransparency = 1
		inner.ZIndex = 100000
		inner.Parent = clip
		p.clip, p.inner = clip, inner
	end
	local clip, inner = p.clip, p.inner
	clip.Visible = true
	clip.Position = UDim2.fromScale(p.x / GAME_W, 0)
	clip.Size = UDim2.fromScale(W / GAME_W, 1)
	-- main camera: s = c + (w - scroll - c) * z; panel: s' = panelCentre + (w - target) * zp
	local cam = self.camGame
	local z = math.max(cam.zoom or 1, 0.001)
	local zp = if p.absolute then p.zoom else p.zoom * (self.cameraBopMultiplier or 1)
	local k = zp / z
	local bx = (cam.scrollX + GAME_W / 2 - GAME_W / 2 / z - p.targetX) * zp + W / 2
	local by = (cam.scrollY + GAME_H / 2 - GAME_H / 2 / z - p.targetY) * zp + GAME_H / 2
	inner.Position = UDim2.fromScale(bx / W, by / GAME_H)
	inner.Size = UDim2.fromScale(k * GAME_W / W, k)
	-- keep the copy in step with the game layer: same pieces, so copy what changed; else copy anew
	local src = panelSources(self.gameLayer, skip)
	local same = p.src ~= nil and #src == #p.src
	if same then
		for i, inst in src do
			if p.src[i] ~= inst then
				same = false
				break
			end
		end
	end
	if not same then
		inner:ClearAllChildren()
		local dst = {}
		for _, child in self.gameLayer:GetChildren() do
			if not skip[child] and child ~= clip then
				local copy = child:Clone()
				copy.Name = "Panel:" .. copy.Name
				copy.Parent = inner
				table.insert(dst, copy)
				for _, d in copy:GetDescendants() do
					d.Name = "Panel:" .. d.Name
					table.insert(dst, d)
				end
			end
		end
		p.src, p.dst = src, dst
		if #dst ~= #src then
			-- a piece that can't be copied (Archivable off): draw nothing rather than the wrong pieces
			p.src = nil
			inner:ClearAllChildren()
			return
		end
	end
	for i, inst in src do
		local copy = p.dst[i]
		if inst:IsA("GuiObject") then
			for _, prop in PANEL_GUI_PROPS do
				local val = (inst :: any)[prop]
				if (copy :: any)[prop] ~= val then
					(copy :: any)[prop] = val
				end
			end
			if inst:IsA("ImageLabel") then
				for _, prop in PANEL_IMAGE_PROPS do
					local val = (inst :: any)[prop]
					if (copy :: any)[prop] ~= val then
						(copy :: any)[prop] = val
					end
				end
			end
		end
	end
end

function Play:destroy()
	self.destroyed = true
	if self.keybindHint then
		self.keybindHint:destroy()
		self.keybindHint = nil
	end
	Warm.stop(self)
	if self.pause then
		self.pause:destroy()
		self.pause = nil
	end
	self:closeGameOver()
	self.clock:clear()
	self.songAudio:destroy()
	self.playerStrumline:destroy()
	self.opponentStrumline:destroy()
	if self.vs then
		self.vs:destroy()
		self.vs = nil
	end
	self.hud:destroy()
	self.scripts:destroy()
	self.stage:destroy()
	self.fx:destroy()
	Controls.clearNoteEvents()
	MobileControls.setMode("menu")
end

return Play
