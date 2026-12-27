--!strict
-- Vs Tricky (mods/tricky/scripts), rewritten by hand.
--
--   notekinds/hellNote.hxc            fire notes: hitting one burns (0.45 health, a smoke splash), letting it
--                                     pass costs nothing; drawn 45 px left and 150 px up (hellnotes style)
--   notekinds/deathnotes.hxc          death notes: hitting one kills; letting it pass costs nothing
--                                     (The opponent's notes of these kinds are hit as usual: the note kind
--                                     scripts let a "perfect" hit through, and only the opponent's hits
--                                     are judged "perfect" in V-Slice.)
--   modules/StaticTextHandler.hxc     on the opponent's hits, now and then, the screen goes to static with a
--                                     sound and Tricky shouts a red word near him for three steps; in Madness
--                                     a miss can do it too
--   modules/TrickyVocalVolumeSetter   the opponent's hits bring the player's voice back after a miss
--   characters/trickyH.hxc            the camera shakes while Hellclown Tricky sings
--   characters/exTricky.hxc           floor spikes come up while he sings up
--   stages/auditorHell.hxc            a clone climbs out on one side or the other every eighth beat
--   songs/expurgation.hxc             before the countdown, every try: Tricky bursts out of the ground; the
--                                     wall beside the notes; the health gremlin every 25 seconds
--   modules/ExpurgationSign.hxc       the stop signs swinging over the notes (the song's sign events)
--   modules/ExpurgationGremlin.hxc    the gremlin that drags the health bar down until a bad hit or a miss
--
-- Left out: the story cutscenes and videos (Story Mode cutscenes wait until asked for) and the Story menu's
-- jaws transition (StoryConfirmMouth.hxc changes the Story menu itself).

local Funkin = script.Parent.Parent.Parent
local BitmapText = require(Funkin.Engine.BitmapText)
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Clock = require(Funkin.Engine.Clock)
local Names = require(Funkin.Engine.Names)
local Preferences = require(Funkin.Engine.Preferences)
local Conductor = require(Funkin.Engine.Conductor)
local Strumline = require(script.Parent.Strumline)

local Ease = Clock.Ease :: any

local GAME_W, GAME_H = 1280, 720
local RED = Color3.fromRGB(255, 0, 0)

local STATIC = "shared/bgs/TrickyStatic"
local CLONE = "shared/bgs/expurgation/Clone"
local ENTER = "shared/bgs/expurgation/EXENTER"
local SPIKES = "shared/bgs/expurgation/FloorSpikes"
local WALL = "shared/bgs/expurgation/lolz"
-- the wall's x with the keyboard's arrows: the player's strumline (x 689) + 3 lanes + 200
local KEYBOARD_WALL_X = 689 + 3 * 112 + 200
local SIGN = "shared/mechanics/Sign_Post_Mechanic"
local GREMLIN = "shared/mechanics/HP GREMLIN"

local SONGS = { ["improbable-outset"] = 1, madness = 2, hellclown = 3, expurgation = 4 }
-- StaticTextHandler: the chance in a hundred of a shout on each opponent hit, by song
local LINE_CHANCES = { 2, 20, 45, 60 }
local LINES = {
	{
		"SUFFER",
		"INCORRECT",
		"INCOMPLETE",
		"INSUFFICIENT",
		"INVALID",
		"CORRECTION",
		"MISTAKE",
		"REDUCE",
		"ERROR",
		"ADJUSTING",
		"IMPROBABLE",
		"IMPLAUSIBLE",
		"MISJUDGED",
	},
	{
		"SUFFER",
		"INCORRECT",
		"INCOMPLETE",
		"INSUFFICIENT",
		"INVALID",
		"CORRECTION",
		"MISTAKE",
		"REDUCE",
		"ERROR",
		"ADJUSTING",
		"IMPROBABLE",
		"IMPLAUSIBLE",
		"MISJUDGED",
	},
	{},
	{
		"YOU AREN'T HANK",
		"WHERE IS HANK",
		"HANK???",
		"WHO ARE YOU",
		"WHERE AM I",
		"THIS ISN'T RIGHT",
		"MIDGET",
		"SYSTEM UNRESPONSIVE",
		"WHY CAN'T I KILL?????",
	},
}
local MADNESS_MISS_LINES = {
	"TERRIBLE",
	"WASTE",
	"MISS CALCULTED",
	"PREDICTED",
	"FAILURE",
	"DISGUSTING",
	"ABHORRENT",
	"FORESEEN",
	"CONTEMPTIBLE",
	"PROGNOSTICATE",
	"DISPICABLE",
	"REPREHENSIBLE",
}

local HELL, DEATH = "trickyhell", "trickydeath"

local Tricky = {}
Tricky.__index = Tricky

function Tricky.wants(play: any): boolean
	if play.customVersus then
		return false
	end
	return SONGS[play.songId or ""] ~= nil
end

local function range(a: number, b: number): { number }
	local out = {}
	for i = a, b do
		table.insert(out, i)
	end
	return out
end

function Tricky.new(play: any): any
	local self = setmetatable({}, Tricky) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.song = play.songId
	self.songIndex = SONGS[play.songId]
	self.stageId = Names.clean(play.stage.id or "")
	self.lastBeat = nil :: number?
	self.hud = {} -- sprites drawn on the HUD camera
	self.game = {} -- sprites drawn on the game camera

	-- the static (320x180 frames, 8 times bigger, in the middle), under the rest of the HUD
	if Assets.hasData("Atlases", STATIC) then
		local st = Sprite.atlas(play.hudLayer, STATIC, "TrickyStatic")
		st:addByPrefix("static", "static", 24, true)
		st:play("static", true)
		st.scaleX, st.scaleY = 8, 8
		st:updateHitbox()
		st.x, st.y = (GAME_W - st.width) / 2, (GAME_H - st.height) / 2
		st.scrollX, st.scrollY = 0, 0
		st.zIndex = -10
		st.alpha = 0
		self.static = st
		table.insert(self.hud, st)
	end
	-- the red word, in the game
	-- 128 px Impact (the mod's fonts/impact.ttf), drawn with its own letters (tools/build_fonts.py)
	local text = BitmapText.label("impact")
	text.Name = "TrickyText"
	text.BackgroundTransparency = 1
	text.TextColor3 = RED
	text.TextSize = 128
	text.Gutter = 2
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.ZIndex = 3502
	text.Visible = false
	text.Parent = play.gameLayer
	self.text = text

	local dad = play.stage:getCharacter("dad")
	self.dad = dad

	-- Expurgation's stage: the clones, the wall beside the notes, Tricky's entrance and the floor spikes
	if self.stageId == "auditorHell" then
		self.clones = {}
		for i = 1, 2 do
			if Assets.hasData("Atlases", CLONE) then
				local c = Sprite.atlas(play.gameLayer, CLONE, "Clone" .. i)
				c:addByPrefix("clone", "Clone", 24, false)
				c.zIndex = 201
				c.alpha = 0.0001
				c.onFinish = function()
					c.alpha = 0.0001
				end
				self.clones[i] = c
				table.insert(self.game, c)
			end
		end
	end
	if self.song == "expurgation" then
		self.signs = {}
	end
	if dad and dad.charId == "exTricky" and Assets.hasData("Atlases", SPIKES) then
		local sp = Sprite.atlas(play.gameLayer, SPIKES, "FloorSpikes")
		sp:addByPrefix("spike", "Floor Spikes", 24, false)
		sp.x, sp.y = 550, 470
		sp.zIndex = 400
		sp.alpha = 0.0001
		sp.finished = true
		self.spikes = sp
		table.insert(self.game, sp)
		-- exTricky.playAnimation: the spikes start, or carry on, when he plays an animation
		local orig = dad.playAnimation
		dad.playAnimation = function(c: any, ...)
			orig(c, ...)
			self:spikesOnPlay()
		end
	end
	return self
end

-- The parts that sit on the strumlines, which Play makes after its scripts: set up the first time
-- anything needs them (prefetch, the countdown, the first update)
function Tricky:setupLines()
	if self.linesReady or not self.play.playerStrumline then
		return
	end
	self.linesReady = true
	local play = self.play
	-- the note kinds' styles (both sides draw them; only the player's hits hurt)
	for _, line in { play.playerStrumline, play.opponentStrumline } do
		line:setKindStyle(HELL, {
			style = "hellnotes",
			offsetX = 45,
			offsetY = if Preferences.downscroll then 260 else 150,
			flipY = Preferences.downscroll,
			lowPriority = true,
			swapUpDown = Preferences.downscroll,
		})
		line:setKindStyle(DEATH, { style = "deathnotes", offsetY = 90, lowPriority = true })
	end
	self.hellStyle = play.playerStrumline.kindStyles[HELL].styleData
	if self.song == "expurgation" then
		if Assets.hasData("Images", WALL) then
			local line = play.playerStrumline
			local wall = Sprite.image(play.hudLayer, WALL, Color3.new(0, 0, 0))
			wall.x = line.x + 3 * Strumline.NOTE_SPACING + 200
			if play.arrowControls then
				-- the phone's arrow buttons spread across the screen, so the wall goes where it is
				-- with the keyboard's arrows (right of the buttons) and doesn't cover the fourth one
				wall.x = math.max(wall.x, KEYBOARD_WALL_X)
			end
			wall.y = -200
			wall.scrollX, wall.scrollY = 0, 0
			wall.zIndex = 1700
			self.wall = wall
			table.insert(self.hud, wall)
		end
	end
end

------------------------------------------------------------------------ the static and the shouts

function Tricky:shout(lines: { string }, x: number?, y: number?)
	self.spookySteps = Conductor.instance.currentStep
	self.spookyRendered = true
	if self.static then
		self.static.alpha = 0.5
	end
	Audio.playOnce("tricky_staticSound", 1)
	if #lines > 0 then
		local word = lines[math.random(1, #lines)]
		local dad = self.dad
		self.textX = x or ((dad and dad.x or 0) + 40 + math.random() * 80)
		self.textY = y or ((dad and dad.y or 0) + 200 + math.random() * 100)
		self.text.Text = word
		self.textShown = true
	end
end

function Tricky:clearShout()
	self.spookyRendered = false
	self.textShown = false
	self.text.Visible = false
	if self.static then
		self.static.alpha = 0
	end
end

------------------------------------------------------------------------ note kinds

-- the player hit one of the note kinds: true when it's handled here (the usual hit doesn't happen)
function Tricky:takesPlayerNote(n: any): boolean
	local kind = n.noteData and n.noteData.kind
	local play = self.play
	if kind == HELL then
		play.tallies.totalNotes -= 1
		Audio.playOnce("tricky_burnSound", 1)
		play.health -= 0.45
		play.playerStrumline:killNote(n)
		play.playerStrumline:playNoteSplash(n.direction, self.hellStyle)
		return true
	elseif kind == DEATH then
		play.playerStrumline:killNote(n)
		Audio.playOnce("tricky_death", 1)
		play.health = -1
		return true
	end
	return false
end

-- a note of these kinds went by: nothing happens (onNoteMiss cancelled)
function Tricky:cancelsMiss(n: any): boolean
	local kind = n.noteData and n.noteData.kind
	if kind == HELL or kind == DEATH then
		self.play.tallies.totalNotes -= 1
		return true
	end
	return false
end

function Tricky:playerNoteHit(n: any)
	-- ExpurgationGremlin.onNoteHit: a bad or meh hit adds to the damage and lets go
	local r = n.judgement
	if r == "bad" then
		self.damage = (self.damage or 0) + 60
		self:gremlinLetGo()
	elseif r == "meh" then
		self.damage = (self.damage or 0) + 200
		self:gremlinLetGo()
	end
end

function Tricky:playerNoteMiss(n: any)
	if self.song == "madness" and not self.spookyRendered and math.random() < 0.1 then
		self:shout(MADNESS_MISS_LINES)
	end
	local kind = n.noteData and n.noteData.kind
	if kind ~= HELL and kind ~= DEATH then
		self.damage = (self.damage or 0) + 75
		self:gremlinLetGo()
	end
end

function Tricky:opponentNoteHit(n: any)
	local play = self.play
	-- TrickyVocalVolumeSetter
	play:myVoices(1)
	-- StaticTextHandler.onNoteHit
	if math.random() * 100 < LINE_CHANCES[self.songIndex] and not self.spookyRendered then
		self:shout(LINES[self.songIndex])
	end
	-- exTricky: the "exHank" notes play "Hank"
	local dad = self.dad
	if dad and n.noteData and n.noteData.kind == "exHank" and dad:hasAnimation("Hank") then
		dad.holdTimer = 0
		dad:playAnimation("Hank", true)
	end
end

------------------------------------------------------------------------ Expurgation

-- exTricky.playAnimation and onUpdate: up comes the spikes, held while he sings up
function Tricky:spikesOnPlay()
	local sp, dad = self.spikes, self.dad
	if not sp or not dad then
		return
	end
	local name = dad:getCurrentAnimation()
	if sp.finished then
		if name == "singUP" or name == "singUP-hold" then
			sp.alpha = 1
			sp:play("spike", true)
			sp.onFinish = function()
				sp.alpha = 0.0001
				sp.onFinish = nil
			end
		end
	else
		sp.paused = false
	end
end

function Tricky:doClone(side: number)
	local c = self.clones and self.clones[side + 1]
	if not c or c.alpha == 1 then
		return
	end
	if side == 0 then
		c.x, c.y = 760, 460
	else
		c.x, c.y = 700 + 390, 480
	end
	c.alpha = 1
	c:play("clone", true)
end

-- ExpurgationSign.appear: a stop sign swings over the notes
function Tricky:sign(kind: number, flip: boolean)
	if not Assets.hasData("Atlases", SIGN) then
		return
	end
	local play = self.play
	local s = Sprite.atlas(play.hudLayer, SIGN, "Sign")
	local prefix = if kind == 1
		then "Signature Stop Sign 3"
		elseif kind == 2 then "Signature Stop Sign 4"
		else "Signature Stop Sign 1"
	s:addByPrefix("sign", prefix, 24, false)
	s:play("sign", true)
	s.scaleX, s.scaleY = 0.67, 0.67
	local notesX = play.playerStrumline.x + 3 * Strumline.NOTE_SPACING
	local signX = notesX - 400
	s.angle = -90
	if kind == 1 then
		s.x = signX - 130
		s.y = if Preferences.downscroll then -395 else -980
	elseif kind == 2 then
		s.x = signX - 420
		s.y = -145
	else
		s.x = signX
		s.y = -300
	end
	s.flipX = flip
	s.scrollX, s.scrollY = 0, 0
	s.zIndex = 1500
	s.onFinish = function()
		s.visible = false
		s.dead = true
	end
	table.insert(self.signs, s)
end

-- ExpurgationGremlin.appear(hpPercent, duration, persist)
function Tricky:gremlin(hpPercent: number, duration: number, persist: boolean)
	local play = self.play
	self.persist = persist
	if play.health < 1.5 and not persist then
		return
	end
	if not Assets.hasData("Atlases", GREMLIN) or not play.hud then
		return
	end
	self.damage = 0
	self.mustStop = false
	local hud = play.hud
	local g = Sprite.atlas(play.hudLayer, GREMLIN, "Gremlin")
	g:addByIndices("come", "HP Gremlin ANIMATION", { 0, 1 }, nil, 24, false)
	g:addByIndices("grab", "HP Gremlin ANIMATION", range(2, 24), nil, 24, false)
	g:addByIndices("hold", "HP Gremlin ANIMATION", { 25, 26, 27, 28 }, nil, 24, true)
	g:addByIndices("release", "HP Gremlin ANIMATION", { 29, 30, 31, 32, 33 }, nil, 24, false)
	g.scaleX, g.scaleY = 0.76, 0.76
	g.scrollX, g.scrollY = 0, 0
	g.zIndex = 1500
	g.x = hud.iconP1.x
	g.y = hud.healthBarBG.y - 325
	if Preferences.downscroll then
		g.flipY = true
		g.y -= 150
	end
	table.insert(self.hud, g)
	self.currentGremlin = g
	local startHealth = play.health
	local toHealth = (hpPercent / 100) * startHealth
	local perct = toHealth / 2 * 100
	Audio.playOnce("tricky_GremlinWoosh", 1)
	g:play("come", true)
	local function release()
		g:play("release")
		g.onFinish = function(name: string)
			if name == "release" then
				g.visible = false
				g.dead = true
			end
		end
	end
	self.clock:wait(0.14, function()
		if g.dead then
			return
		end
		g:play("grab", true)
		local x0 = g.x
		local x1 = hud.iconP1.x - 140
		self.clock:tween(1, 0, 1, Ease.elasticIn, function(v)
			g.x = x0 + (x1 - x0) * v
		end, function()
			g:play("hold", true)
			local x2 = g.x
			-- healthBar.x + healthBar.width * (remapToRange(perct, 0, 100, 100, 0) * 0.01) - 26 - 75
			local target = (hud.barX + hud.barW * ((100 - perct) * 0.01) - 26) - 75
			self.clock:tween(duration, 0, 1, nil, function(v)
				if g.dead then
					return
				end
				g.x = x2 + (target - x2) * v
				if self.mustStop and not self.persist then
					release()
				else
					local pp = startHealth + (toHealth - startHealth) * v
					if pp <= 0 then
						pp = 0.1
					end
					play.health = pp
				end
			end, function()
				release()
				if self.persist and (self.damage or 0) >= 700 then
					play.health -= self.damage / 1000
				end
			end)
		end)
	end)
end

function Tricky:gremlinLetGo()
	if self.currentGremlin then
		self.mustStop = true
	end
end

function Tricky:songEvent(e: any)
	local v = type(e.value) == "table" and e.value or {}
	if e.kind == "tricky.ExpurgationSignEvent" and self.signs then
		self:sign(tonumber(v.type) or 0, v.flipX == true)
	elseif e.kind == "tricky.ExpurgationGremlinEvent" then
		self:gremlin(tonumber(v.hpToTake) or 1, tonumber(v.duration) or 1, v.persist == true)
	end
end

-- Expurgation: Tricky bursts out of the ground before every countdown
function Tricky:startEntrance()
	local play = self.play
	local dad = self.dad
	if not Assets.hasData("Atlases", ENTER) then
		self.entranceDone = true
		return
	end
	if dad then
		dad.alpha = 0
		local fx, fy = dad:focusPoint()
		play:tweenCameraTo(fx, fy, 0.7, Ease.sineOut)
	end
	local e = self.enter
	if not e then
		e = Sprite.atlas(play.gameLayer, ENTER, "EXENTER")
		e:addByPrefix("start", "Entrance", 24, false)
		e.x, e.y = 700, 240
		e.zIndex = 250
		self.enter = e
		table.insert(self.game, e)
	end
	e.visible = true
	e.alpha = 1
	e:play("start", true)
	Audio.playOnce("tricky_Trickyspawn", 1)
	self.glitchPlayed = false
	e.onFinish = function()
		if self.glitch then
			self.glitch:Stop()
			self.glitch = nil
		end
		if dad then
			dad.alpha = 1
		end
		e.visible = false
		self.entranceDone = true
		self.gremlinTimer = 25
	end
end

function Tricky:holdsStart(_dt: number): boolean
	self:setupLines()
	if self.song ~= "expurgation" then
		return false
	end
	if not self.entranceStarted then
		self.entranceStarted = true
		self:startEntrance()
	end
	return not self.entranceDone
end

------------------------------------------------------------------------ hooks

function Tricky:prefetch()
	self:setupLines()
	for _, k in { "tricky_staticSound", "tricky_burnSound", "tricky_death" } do
		Assets.prefetch("Sounds", k)
	end
	if self.song == "expurgation" then
		for _, k in { "tricky_Trickyspawn", "tricky_TrickyGlitch", "tricky_GremlinWoosh" } do
			Assets.prefetch("Sounds", k)
		end
		for _, p in { SIGN, GREMLIN, ENTER } do
			Assets.prefetch("Atlases", p)
		end
	end
end

function Tricky:reset()
	self:setupLines()
	self:clearShout()
	self.lastBeat = nil
	self.entranceStarted = false
	self.entranceDone = false
	self.gremlinTimer = nil
	self.persist, self.mustStop, self.damage = false, false, 0
	if self.currentGremlin then
		self.currentGremlin.dead = true
		self.currentGremlin.visible = false
		self.currentGremlin = nil
	end
	-- ExpurgationSign.onSongRetry: the signs drop off the screen
	for _, s in self.signs or {} do
		if not s.dead then
			local y0 = s.y
			self.clock:tween(0.5, 0, 1, Ease.expoOut, function(v)
				s.y = y0 + (1000 - y0) * v
			end, function()
				s.dead = true
				s.visible = false
			end)
		end
	end
	if self.song == "expurgation" and self.dad then
		self.dad.alpha = 0
	end
end

function Tricky:onTime(beat: number, _step: number)
	-- AuditorHellStage.onUpdate: on each new beat that is 4 past a multiple of 8, a clone
	if self.clones and beat % 8 == 4 and beat ~= self.lastBeat then
		self:doClone(math.random(0, 1))
	end
	self.lastBeat = beat
end

function Tricky:update(dt: number, _songPos: number)
	self:setupLines()
	local play = self.play
	for _, s in self.hud do
		s:update(dt)
	end
	for _, s in self.game do
		s:update(dt)
	end
	for _, s in self.signs or {} do
		s:update(dt)
	end
	-- the entrance's glitch sound on its 25th frame
	local e = self.enter
	if e and e.visible and not self.glitchPlayed and (e.animIndex or 1) >= 25 then
		self.glitchPlayed = true
		self.glitch = Audio.playOnce("tricky_TrickyGlitch", 1)
	end
	-- the gremlin every 25 seconds while the health is high (until step 2400)
	if self.gremlinTimer and not play.startingSong then
		self.gremlinTimer -= dt
		if self.gremlinTimer <= 0 then
			self.gremlinTimer = 25
			if Conductor.instance.currentStep < 2400 and play.health >= 1.5 then
				self:gremlin(40, 3, false)
			end
		end
	end
	-- the floor spikes wait while he holds an up note
	local sp, dad = self.spikes, self.dad
	if sp and dad and not sp.finished and (sp.animIndex or 1) - 1 >= 3 then
		local name = dad:getCurrentAnimation()
		if name == "singUP" or name == "singUP-hold" then
			sp.paused = true
		end
	end
	-- trickyH: the camera shakes while he sings
	if dad and dad.charId == "trickyH" and dad:isSinging() and play.camGame and play.camGame.shake then
		play.camGame:shake(0.02, 0.2)
	end
	-- the shout: shaking word and flickering static for three steps
	if self.spookyRendered then
		if self.textShown then
			self.angle = math.random(-5, 5)
		end
		if self.static and self.static.alpha ~= 0 then
			self.static.alpha = 0.1 + math.random() * 0.4
		end
		if (self.spookySteps or 0) + 3 < Conductor.instance.currentStep then
			self:clearShout()
		end
	end
end

function Tricky:render(camera: any)
	for _, s in self.game do
		s:render(camera)
	end
	-- the red word sits in the game (128 px Impact, bold)
	if self.textShown then
		local text = self.text
		local z = if camera and camera.zoom then camera.zoom else 1
		text.TextSize = 128 * z
		local bounds = text.TextBounds
		local w = if typeof(bounds) == "Vector2" and bounds.X > 0 then bounds.X / z else #text.Text * 70
		local h = 160
		local sx = if camera then camera.scrollX or 0 else 0
		local sy = if camera then camera.scrollY or 0 else 0
		Sprite.place(text, camera, self.textX - sx, self.textY - sy, w, h)
		text.Rotation = self.angle or 0
		text.Visible = true
	end
end

function Tricky:renderHud(camera: any)
	for i = #self.hud, 1, -1 do
		local s = self.hud[i]
		if s.dead then
			s:destroy()
			table.remove(self.hud, i)
		else
			s:render(camera)
		end
	end
	for i = #(self.signs or {}), 1, -1 do
		local s = self.signs[i]
		if s.dead then
			s:destroy()
			table.remove(self.signs, i)
		else
			s:render(camera)
		end
	end
end

function Tricky:setVisible(on: boolean)
	for _, list in { self.hud, self.game, self.signs or {} } do
		for _, s in list do
			s.gui.Visible = on and s.visible ~= false
		end
	end
	self.text.Visible = on and self.textShown == true
end

function Tricky:destroy()
	for _, list in { self.hud, self.game, self.signs or {} } do
		for _, s in list do
			s:destroy()
		end
	end
	self.text:Destroy()
end

return Tricky
