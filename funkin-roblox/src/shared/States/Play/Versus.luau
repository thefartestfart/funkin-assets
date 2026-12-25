--!strict
-- Versus (1v1 multiplayer) during a song.
--
-- Each player sees themself on the right (their character on the stage's player spot, their
-- notes on the right strumline) and the other player on the left (on the opponent spot). The
-- background is each player's own pick. The other player's notes are shown a little behind the
-- song (Config.REMOTE_DISPLAY_DELAY_MS) and are hit, missed and let go as their messages arrive,
-- with their own note skin and splashes. The health bar is a tug of war: your hits pull it your
-- way, theirs pull it back. Nobody dies; the higher score wins.
--
-- The score is fair between the two sides, whose charts can have very different note counts: each
-- player's score is out of 1,000,000, the share of the best their own side allows (every note hit
-- dead on, every hold held to the end). Two perfect runs tie at 1,000,000 exactly, and the same
-- accuracy on either side gives the same score. Misses, dropped holds and stray presses cost a
-- share of your own side too.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Controls = require(Engine.Controls)
local Sprite = require(Engine.Sprite)
local Preferences = require(Engine.Preferences)
local Conductor = require(Engine.Conductor)
local AtlasText = require(Engine.AtlasText)
local VersusConfig = require(Funkin.Versus.Config)
local Net = require(Funkin.Versus.Net)
local Strumline = require(script.Parent.Strumline)
local Placement = require(Funkin.Versus.Placement)
local Character = require(script.Parent.Character)
local Assets = require(Engine.Assets)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local HIT_WINDOW_MS = 160
local DELAY = VersusConfig.REMOTE_DISPLAY_DELAY_MS
-- how long a note of theirs waits for their message after it reaches the receptors
local GRACE_MS = 900
-- how far past the usual spot's edge a wide pick may reach toward the middle before it leans away
local WIDE_ROOM = 80
-- the biggest a pick is drawn (Boyfriend is 394 tall, Daddy Dearest 768): what fits on screen at
-- the camera's widest view (MIN_FIT_ZOOM), next to another pick
local MAX_TALL, MAX_WIDE = 1300, 1150
local BOY_TALL = 394
local TINY = 250
-- how far apart the background's own two may stand and still share one ground line
local GROUND_SNAP = 80

local Versus = {}
Versus.__index = Versus

local function noteKey(t: number, d: number): string
	return string.format("%d:%d", math.floor(t + 0.5), d)
end

local function nameTag(parent: Instance, text: string, color: Color3): any
	local t = BitmapText.label("vcr-bmp")
	t.Name = "NameTag"
	t.Gutter = 0
	t.Outline = 2
	t.TextSize = 24
	t.TextColor3 = color
	t.TextXAlignment = Enum.TextXAlignment.Center
	t.TextYAlignment = Enum.TextYAlignment.Bottom
	t.ZIndex = 5000
	t.Text = tostring(text or "")
	t.Parent = parent
	return t
end

-- accuracy: the share of judged notes hit Sick or Good (the same sum the results banner shows);
-- nil before the first note is judged
local function accuracyOf(t: any): number?
	local total = t.sick + t.good + t.bad + t.meh + t.missed
	if total <= 0 then
		return nil
	end
	return (t.sick + t.good) / total
end

local function accuracyText(a: number?): string
	if a == nil then
		return "--"
	end
	return string.format("%.2f%%", math.clamp(a, 0, 1) * 100)
end

-- the fair score's parts (Play's own scoring: a note is worth up to 500, a held hold 250 a second,
-- a stray press costs 10)
local FAIR_MAX = 1000000
local NOTE_POINTS = 500
local HOLD_POINTS_PER_SECOND = 250
local GHOST_POINTS = 10

-- notes that score nothing when played right (left alone, or taken by another key)
local NO_POINTS = { phantomnote = true, trickyhell = true, trickydeath = true, ringnote = true }

-- the best a side's chart allows
local function maxPointsOf(notes: { any }?): number
	local total = 0
	for _, n in notes or {} do
		if n.kind and NO_POINTS[n.kind] then
			continue
		end
		total += NOTE_POINTS + HOLD_POINTS_PER_SECOND * math.max(0, n.length or 0) / 1000
	end
	return total
end

local function fairOf(points: number, maxPoints: number): number
	if maxPoints <= 0 then
		return FAIR_MAX
	end
	return math.clamp(math.floor(FAIR_MAX * points / maxPoints + 0.5), 0, FAIR_MAX)
end
Versus.fairOf = fairOf
Versus.maxPointsOf = maxPointsOf

function Versus.new(play: any): any
	local self = setmetatable({}, Versus) :: any
	local v = play.versus
	self.play = play
	self.v = v
	self.events = {} :: { [string]: any } -- their messages, by note
	self.sentBot = {} :: { [any]: boolean }
	self.theirScore = 0
	self.theirMisses = 0
	self.theirAccuracy = nil :: number?
	self.lastScoreSent = -1
	self.scoreTimer = 0
	-- the fair score: my points so far out of the best my own side's chart allows
	self.fairPoints = 0
	self.maxPoints = maxPointsOf(play.playerStrumline and play.playerStrumline.noteData)
	if play.playerStrumline then
		play.playerStrumline.onHoldFinished = function(h: any)
			if h.scoreable then
				self:fairHold(h, true)
			end
		end
	end
	self.leaveTimer = 0
	self.handles = {} :: { () -> () }

	-- every pick stands where the background's own character for that side stands: feet on the
	-- same ground line, centred on the same spot, sized like a Boyfriend-sized character is there
	-- (Versus/Placement.luau has the drawn boxes, measured from the pictures)
	self.tagRel = {} :: { [string]: { number } }
	self.drawn = {} :: { [string]: { number } }
	for _, slot in { "boy", "dad" } do
		self:placeCharacter(slot)
	end
	self:fitCamera()

	-- their note splashes, and mine, can come from another note style than the notes
	play.playerStrumline:setSplashStyle(v.me.splash)
	play.opponentStrumline:setSplashStyle(v.them.splash)

	-- name tags over the two characters
	self.myTag = nameTag(play.gameLayer, v.me.name, Color3.fromRGB(120, 220, 255))
	self.theirTag = nameTag(play.gameLayer, v.them.name, Color3.fromRGB(255, 120, 150))

	-- the other player's score, under mine
	local t = BitmapText.label("vcr-bmp")
	t.Name = "TheirScore"
	t.Gutter = 0
	t.LetterSpacing = -1
	t.Outline = 1
	t.TextSize = 16
	t.TextColor3 = Color3.fromRGB(255, 170, 190)
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.ZIndex = 802
	t.Parent = play.hudLayer
	self.theirScoreText = t

	-- the message over everything: waiting, results
	self.banner = nil :: any
	self.bannerText = nil :: any

	-- the countdown waits for the "start" message, sent once both players have the song loaded
	self.startAt = nil :: number?
	table.insert(
		self.handles,
		Net.on("start", function(msg: any)
			if type(msg) == "table" and tonumber(msg.startAt) then
				self.startAt = tonumber(msg.startAt)
			end
		end)
	)
	table.insert(
		self.handles,
		Net.on("remote", function(msg: any)
			self:onRemote(msg)
		end)
	)
	table.insert(
		self.handles,
		Net.on("opponentLeft", function()
			self:onOpponentLeft()
		end)
	)
	table.insert(
		self.handles,
		Net.on("result", function(msg: any)
			self:showResults(msg)
		end)
	)
	return self
end

------------------------------------------------------------------------
-- start: both players count down from the same moment (the server's clock)
------------------------------------------------------------------------

-- returns true while the countdown should wait; otherwise moves the song to the shared time
function Versus:syncStart(): boolean
	local conductor = Conductor.instance
	-- the song has loaded here (this runs from the first frame after the loading screen): say so once
	if not self.sentReady then
		self.sentReady = true
		self.readySince = os.clock()
		Net.send("ready")
	end
	local startAt = self.startAt
	if not startAt then
		-- (an older server never answers "ready": then the match's own start time counts, plus a wait)
		if os.clock() - (self.readySince or 0) < VersusConfig.READY_TIMEOUT_SECONDS + 5 then
			return true
		end
		startAt = self.v.startAt
		self.startAt = startAt
	end
	local now = workspace:GetServerTimeNow()
	local pos = (now - startAt) * 1000
	local countdownStart = -conductor:beatLengthMs() * 5
	if pos < countdownStart then
		return true
	end
	if not self.synced then
		self.synced = true
		conductor:update(pos, false)
	end
	return false
end

------------------------------------------------------------------------
-- what I send
------------------------------------------------------------------------

function Versus:localHit(n: any, rating: string)
	Net.send("hit", { t = n.strumTime, d = n.direction, r = rating })
end

function Versus:localMiss(n: any)
	Net.send("miss", { t = n.strumTime, d = n.direction })
end

function Versus:localDrop(h: any)
	Net.send("drop", { t = h.strumTime, d = h.direction })
end

-- fair score: a hit's timing points (a late or early hit never takes points away), a hold's held
-- time (all of it once held to the end), a stray press
function Versus:fairHit(score: number)
	self.fairPoints += math.max(0, score)
end

function Versus:fairHold(h: any, finished: boolean)
	if h.fairCounted then
		return
	end
	h.fairCounted = true
	local full = math.max(0, h.fullSustainLength or 0)
	local held = if finished then full else math.clamp(h.heldMs or 0, 0, full)
	self.fairPoints += HOLD_POINTS_PER_SECOND * held / 1000
end

function Versus:fairGhost()
	self.fairPoints -= GHOST_POINTS
end

function Versus:fairScore(): number
	return fairOf(self.fairPoints, self.maxPoints)
end

function Versus:ghost(direction: number)
	Net.send("ghost", { d = direction })
end

------------------------------------------------------------------------
-- what they send
------------------------------------------------------------------------

function Versus:onRemote(msg: any)
	if type(msg) ~= "table" or type(msg.data) ~= "table" then
		return
	end
	local kind, d = msg.kind, msg.data
	if kind == "score" then
		self.theirScore = tonumber(d.score) or self.theirScore
		self.theirMisses = tonumber(d.misses) or self.theirMisses
		self.theirAccuracy = tonumber(d.accuracy) or self.theirAccuracy
		return
	end
	local dir = tonumber(d.d)
	if dir == nil then
		return
	end
	if kind == "ghost" then
		local dad = self.play.stage:getCharacter("dad")
		if dad then
			dad:playSingAnimation(dir, true)
		end
		self.play:theirVoices(0)
		return
	end
	local t = tonumber(d.t)
	if t == nil then
		return
	end
	local key = noteKey(t, dir)
	if kind == "drop" then
		self.events[key .. ":drop"] = true
	else
		self.events[key] = { kind = kind, rating = d.r }
	end
end

-- the other side's notes: hit, missed or let go as their messages say
function Versus:processOpponent(dt: number, songPos: number)
	local play = self.play
	local opp = play.opponentStrumline
	local shown = songPos - DELAY
	if Net.botMatch then
		Net.botMatch:play(self.theirChart, songPos, self.sentBot)
	end
	for _, n in table.clone(opp.notes) do
		if not n.alive or n.hasBeenHit or n.hasMissed then
			continue
		end
		local key = noteKey(n.strumTime, n.direction)
		local ev = self.events[key]
		if ev and shown >= n.strumTime then
			self.events[key] = nil
			if ev.kind == "hit" then
				opp:hitNote(n, true, shown)
				if ev.rating == "sick" then
					opp:playNoteSplash(n.direction)
				end
				if n.holdNoteSprite then
					opp:playNoteHoldCover(n.holdNoteSprite)
				end
				opp:playConfirm(n.direction)
				play:theirVoices(1)
				local dad = play.stage:getCharacter("dad")
				if dad and dad.noteHit then
					dad:noteHit(n.direction, nil)
				end
				play.health -= play:healthFor(ev.rating)
			else
				n.hasMissed = true
				n.handledMiss = true
				if n.holdNoteSprite then
					n.holdNoteSprite.missedNote = true
				end
				local dad = play.stage:getCharacter("dad")
				if dad then
					dad:noteMiss(n.direction, nil)
				end
				play:theirVoices(0)
				play.health -= play:healthFor("miss")
			end
		elseif shown > n.strumTime + HIT_WINDOW_MS + GRACE_MS then
			-- nothing came (they left, or the message was lost): it goes by as a miss
			n.hasMissed = true
			n.handledMiss = true
			if n.holdNoteSprite then
				n.holdNoteSprite.missedNote = true
			end
		end
	end
	-- held notes they let go of early
	for _, h in opp.holdNotes do
		if h.alive and h.hitNote and not h.missedNote and self.events[noteKey(h.strumTime, h.direction) .. ":drop"] then
			self.events[noteKey(h.strumTime, h.direction) .. ":drop"] = nil
			h.missedNote = true
			opp:playStatic(h.direction)
		end
	end
	for _, h in opp.holdNotes do
		if h.alive and h.hitNote and not h.missedNote and h.sustainLength > 0 then
			local dad = play.stage:getCharacter("dad")
			if dad and dad.singTimer then
				dad.singTimer = math.max(dad.singTimer, 0.1)
			end
		end
	end
end

------------------------------------------------------------------------
-- every frame
------------------------------------------------------------------------

function Versus:update(dt: number)
	local play = self.play
	if self.leftText then
		self.leftText:update(dt)
	end
	-- my score, now and then, so their screen can show it
	self.scoreTimer += dt
	local score = self:fairScore()
	local misses = play.tallies.missed
	local acc = accuracyOf(play.tallies)
	if self.scoreTimer >= 0.5 and (score ~= self.lastScoreSent or misses ~= self.lastMissesSent) then
		self.scoreTimer = 0
		self.lastScoreSent = score
		self.lastMissesSent = misses
		Net.send("score", { score = score, misses = misses, accuracy = acc })
	end
	-- the score line: mine, then theirs under it (the text only changes when a number does)
	local mine = "You: " .. tostring(score) .. " | Misses: " .. tostring(misses) .. " | Accuracy: " .. accuracyText(acc)
	if mine ~= self.myLine then
		self.myLine = mine
		play.hud.scoreText.Text = mine
	end
	local theirs = self.v.them.name
		.. ": "
		.. tostring(self.theirScore)
		.. " | Misses: "
		.. tostring(self.theirMisses)
		.. " | Accuracy: "
		.. accuracyText(self.theirAccuracy)
	if theirs ~= self.theirLine then
		self.theirLine = theirs
		self.theirScoreText.Text = theirs
	end

	-- BACK twice (within 2 s) leaves the match
	if self.leaveTimer > 0 then
		self.leaveTimer -= dt
	end
	if self.resultsShown then
		if Controls.justPressed("ACCEPT") or Controls.justPressed("BACK") then
			self:backToLobby()
		end
		return
	end
	if Controls.justPressed("BACK") or Controls.justPressed("PAUSE") then
		if self.leaveTimer > 0 then
			Net.send("leave")
			self:backToLobby()
		else
			self.leaveTimer = 2
			self:showBanner("BACK AGAIN TO LEAVE", 2)
		end
	end
	if self.bannerTimer then
		self.bannerTimer -= dt
		if self.bannerTimer <= 0 then
			self.bannerTimer = nil
			self:hideBanner()
		end
	end
end

-- Stands one pick in its side's place on this background (see Versus.new)
-- How tall Boyfriend is drawn at scale 1 (Placement's unit)
local BF_H = 394
local PIXEL_STAGES = { school = true, schoolEvil = true, schoolHarder = true, schoolEvilHarder = true }

-- what is drawn of a character, at scale 1 and its corner at 0, 0, measured now (for a pick that
-- Placement.luau has no measured box for)
local function measureBox(c: any): any?
	local sx, x, y = c.scale, c.x, c.y
	c:setScale(1)
	c.x, c.y = 0, 0
	local l, t, r, b = c:visualBox()
	c:setScale(sx)
	c.x, c.y = x, y
	if not l then
		return nil
	end
	return { l = l, t = t, r = r, b = b }
end

-- where the background's usual characters stand, measured now (for a background Placement.luau
-- has not measured): Boyfriend (pixel Boyfriend in the school) on the player's side, Daddy Dearest
-- (Senpai in the school) on the opponent's
function Versus:measureStage(stageId: string): any?
	local data = Assets.getData("Stages/" .. stageId)
	if not data or not data.characters then
		return nil
	end
	local pixel = PIXEL_STAGES[stageId] == true
	local out: any = { unit = 1 }
	local folder = Instance.new("Folder")
	local home = VersusConfig.STAGE_HOME[stageId]
	local pair = {
		boy = if home then home.boy elseif pixel then "boy-pixel" else "boy",
		dad = if home then home.dad elseif pixel then "senpai" else "dad",
	}
	for slot, id in pair do
		local sd = data.characters[slot]
		if not sd then
			folder:Destroy()
			return nil
		end
		local ok, c = pcall(Character.new, folder, id, slot)
		if not ok or not c then
			folder:Destroy()
			return nil
		end
		c:placeOnStage(sd)
		c:dance(true)
		c:render(nil)
		local l, t, r, b = c:visualBox()
		local fx, fy = c:focusPoint()
		c:destroy()
		if not l then
			folder:Destroy()
			return nil
		end
		out[slot] = { l = l, t = t, r = r, b = b, fx = fx, fy = fy }
		if slot == "boy" and pixel then
			out.unit = (b - t) / BF_H
		end
	end
	folder:Destroy()
	return out
end

function Versus:placeCharacter(slot: string)
	local play = self.play
	local c = play.stage:getCharacter(slot)
	if not c or not c.setScale then
		return
	end
	-- a pick whose art faces the other way from Boy is turned around (Config.FACE_FIX), and then
	-- measured as it stands, since Placement's boxes were measured unturned
	local turned = VersusConfig.FACE_FIX[c.charId] == true
	if turned and not c.faceFixed then
		c.faceFixed = true
		c.flipX = not c.flipX
	end
	local stageRef = Placement.REF[self.v.stage]
	if not stageRef then
		self.measuredStage = self.measuredStage or self:measureStage(self.v.stage)
		stageRef = self.measuredStage
	end
	local ref = stageRef and stageRef[slot]
	-- a pixel background whose own player is drawn tiny (Last Chance's stages): a Boyfriend-sized
	-- pick there is as tall as that player
	local unit = stageRef and unit or 1
	local refBoy = stageRef and stageRef.boy
	if refBoy and unit == 1 and (refBoy.b - refBoy.t) < TINY then
		unit = (refBoy.b - refBoy.t) / BOY_TALL
	end
	local boxes = if turned then nil else Placement.BOX[c.charId]
	local box = boxes and boxes[slot]
	if not box and ref then
		box = measureBox(c)
	end
	if not (ref and box) then
		return
	end
	local bh = box.b - box.t
	if bh <= 0 then
		return
	end
	-- every pick keeps its own size, as in its own songs (Hellclown towers over Sonic.exe), only
	-- scaled to how big a Boyfriend-sized character is on this background; the camera zooms out
	-- to fit both (fitCamera) instead of shrinking anyone
	local base = c.baseScale or 1
	-- how tall it is drawn in its own song, measured against the character on the other side there
	-- as if that one were Boyfriend-sized (pixel characters drawn small for a zoomed-in pixel stage
	-- come out the size they look there, and a giant stays as much bigger as it is there)
	local tall = bh * base
	local home = VersusConfig.CHAR_HOME[c.charId]
	if home then
		local pslot = if home.slot == "boy" then "dad" else "boy"
		local pboxes = Placement.BOX[home.partner]
		local pbox = pboxes and pboxes[pslot]
		local sdata = Assets.getData("Stages/" .. home.stage)
		local pdata = Assets.getData("CharacterData/" .. home.partner)
		if pbox and sdata and sdata.characters then
			local mine = (sdata.characters[home.slot] or {}).scale or 1
			local theirs = (sdata.characters[pslot] or {}).scale or 1
			local partnerTall = (pbox.b - pbox.t) * ((pdata and pdata.scale) or 1) * theirs
			local native = bh * base * mine
			-- an opponent is measured against the player of its song; a player only when it's drawn
			-- small for a pixel stage (a player's rival can be a giant, and that says nothing)
			if partnerTall > 0 and (home.slot == "dad" or native < TINY) then
				tall = BOY_TALL * native / partnerTall
			else
				tall = native
			end
		end
	end
	-- a pixel character with no song of its own (swapped in mid-song) is drawn Boyfriend-sized
	if tall < TINY then
		tall = BOY_TALL
	end
	local s = tall * unit / bh
	-- only a giant past what the camera can show with the background still filling the screen
	-- (Hellclown is 2500 tall) is brought down to that, and still towers over everyone else
	local bw = box.r - box.l
	if bh * s > MAX_TALL * unit then
		s = MAX_TALL * unit / bh
	end
	if bw > 0 and bw * s > MAX_WIDE * unit then
		s = MAX_WIDE * unit / bw
	end
	c:setScale(s)
	-- feet on the ground line, middle on the same spot
	local refCx = (ref.l + ref.r) / 2
	local myCx = refCx
	-- a much wider pick (a gun held out, a big tail) leans away from the middle of the stage
	-- by half of what would reach past the usual spot, so it covers less of the girl
	local half = s * (box.r - box.l) / 2
	if slot == "boy" then
		myCx += math.max(0, (ref.l - WIDE_ROOM) - (myCx - half)) / 2
	else
		myCx -= math.max(0, (myCx + half) - (ref.r + WIDE_ROOM)) / 2
	end
	-- both players stand on one ground line when the background's own two stand close to it (a small
	-- character a step further back would otherwise leave a bigger pick looking like it floats);
	-- backgrounds where they stand on different things (the limo and the car) keep their own lines
	local other = stageRef[if slot == "boy" then "dad" else "boy"]
	local ground = ref.b
	if other and math.abs(other.b - ref.b) <= GROUND_SNAP then
		ground = math.max(ref.b, other.b)
	end
	c.x = myCx - s * (box.l + box.r) / 2
	c.y = ground - s * box.b
	c.originalX, c.originalY = c.x, c.y
	-- the camera looks at this pick as it looked at the background's own one, moved by the
	-- difference between the two middles
	local myCy = ground - s * bh / 2
	local refCy = (ref.t + ref.b) / 2
	c.cameraFocusX = ref.fx + (myCx - refCx)
	c.cameraFocusY = ref.fy + (myCy - refCy)
	if c.focusSet then
		c:focusSet()
	end
	-- the name tag goes over the middle of what is drawn
	self.tagRel[slot] = { myCx - c.x, (ground - s * bh) - c.y }
	self.drawn[slot] = { myCx - half, ground - s * bh, myCx + half, ground }
end

-- room kept around the two players on screen (sing poses reach a little past the idle pose)
-- (the arrows and the score lines take the top 180 of the screen, or the bottom with downscroll,
-- so both players stay below them, whole)
local FIT_SIDE = 70
local FILL = 0.85
local function fitRoom(): (number, number)
	if Preferences.downscroll then
		return 40, 225
	end
	return 220, 30
end
-- the camera never zooms out past this, so a background still fills the screen
local MIN_FIT_ZOOM = 0.45
local MAX_FIT_ZOOM = 0.85

-- one camera for the whole match: it looks at the middle of both players, zoomed out just enough
-- (never in past the background's own zoom) that both are seen whole from start to end
-- the widest view (lowest zoom, from z0 up to zMax) at which the background's pictures, all but the
-- farthest one (fitCamera makes that one bigger when needed), still cover the whole screen around
-- (cx, cy). A background drawn mostly by that farthest picture gives z0: nothing else to cover.
function Versus:sceneZoom(cx: number, cy: number, z0: number, zMax: number): number
	local props = {}
	local back = nil
	for _, p in self.play.stage.props or {} do
		if p.visible ~= false and (p.alpha or 1) > 0 and (p.width or 0) > 0 and (p.height or 0) > 0 then
			table.insert(props, p)
			if back == nil or (p.zIndex or 0) < (back.zIndex or 0) then
				back = p
			end
		end
	end
	local function covers(z: number): boolean
		local L, T, R, B = math.huge, math.huge, -math.huge, -math.huge
		for _, p in props do
			if p ~= back then
				local fx, fy = p.scrollX or 1, p.scrollY or 1
				local sx = (p.x - (cx - GAME_W / 2) * fx - GAME_W / 2) * z + GAME_W / 2
				local sy = (p.y - (cy - GAME_H / 2) * fy - GAME_H / 2) * z + GAME_H / 2
				L, T = math.min(L, sx), math.min(T, sy)
				R, B = math.max(R, sx + p.width * z), math.max(B, sy + p.height * z)
			end
		end
		return L <= 0 and T <= 0 and R >= GAME_W and B >= GAME_H
	end
	if not covers(zMax) then
		return z0
	end
	local z = z0
	while z < zMax and not covers(z) do
		z += 0.01
	end
	return math.min(z, zMax)
end

function Versus:fitCamera()
	local play = self.play
	local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
	for _, slot in { "boy", "dad" } do
		local box = self.drawn[slot]
		local c = play.stage:getCharacter(slot)
		if not box and c and c.visualBox then
			local cl, ct, cr, cb = c:visualBox()
			if cl then
				box = { cl, ct, cr, cb }
			end
		end
		if box then
			l, t = math.min(l, box[1]), math.min(t, box[2])
			r, b = math.max(r, box[3]), math.max(b, box[4])
		end
	end
	if l == math.huge then
		return
	end
	local w, h = r - l, b - t
	local zoom = play.stage.cameraZoom or 1
	-- (never closer than MAX_FIT_ZOOM, so the two are seen with the background around them)
	local stageZoom = zoom
	zoom = math.min(zoom, math.max(MAX_FIT_ZOOM, stageZoom * MAX_FIT_ZOOM / 1.1))
	local FIT_TOP, FIT_BOTTOM = fitRoom()
	-- (the taller of the two fills at most FILL of the room, so a match never looks crammed in)
	zoom = math.min(zoom, (GAME_W - 2 * FIT_SIDE) / math.max(w, 1), FILL * (GAME_H - FIT_TOP - FIT_BOTTOM) / math.max(h, 1))
	-- the background's own pictures must still fill the screen: when a giant would need the camera
	-- further out than that, both players are made smaller together (they keep their sizes next to
	-- each other) and the camera stops where the background still fills the screen
	local floor = math.max(MIN_FIT_ZOOM, self:sceneZoom((l + r) / 2, (t + b) / 2, zoom, stageZoom))
	if zoom < floor then
		local k = zoom / floor
		-- (around the middle of the two, so the room between them shrinks too)
		local midX = (l + r) / 2
		l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
		for _, slot in { "boy", "dad" } do
			local d = self.drawn[slot]
			local c = play.stage:getCharacter(slot)
			if d and c and c.setScale then
				local fx, ground = (d[1] + d[3]) / 2, d[4]
				local nfx = midX + (fx - midX) * k
				local ox, oy = c.x, c.y -- (setScale can move the character itself)
				c:setScale((c.scale or 1) * k)
				c.x = nfx - (fx - ox) * k
				c.y = ground - (ground - oy) * k
				c.originalX, c.originalY = c.x, c.y
				d = { nfx - (fx - d[1]) * k, ground - (ground - d[2]) * k, nfx + (d[3] - fx) * k, ground }
				self.drawn[slot] = d
				l, t = math.min(l, d[1]), math.min(t, d[2])
				r, b = math.max(r, d[3]), math.max(b, d[4])
			end
		end
		zoom = floor
	end
	zoom = math.max(zoom, MIN_FIT_ZOOM)
	-- the middle of the two, a little low so the bottom room is what's left at the top
	local cx = (l + r) / 2
	local function middleY(z: number): number
		return (t + b) / 2 - (FIT_TOP - FIT_BOTTOM) / 2 / z
	end
	-- a far-off back picture (a slow-scrolling sky) can be too small to fill the screen this far out:
	-- it's made bigger around its middle until it does, so both players stay whole with no black edges
	local back = nil
	for _, p in play.stage.props or {} do
		if p.visible ~= false and (p.alpha or 1) > 0 and (p.width or 0) > 0 and (p.height or 0) > 0 then
			if back == nil or (p.zIndex or 0) < (back.zIndex or 0) then
				back = p
			end
		end
	end
	local function covers(z: number): boolean
		local fx, fy = back.scrollX or 1, back.scrollY or 1
		local sx = (back.x - (cx - GAME_W / 2) * fx - GAME_W / 2) * z + GAME_W / 2
		local sy = (back.y - (middleY(z) - GAME_H / 2) * fy - GAME_H / 2) * z + GAME_H / 2
		return sx <= 0 and sy <= 0 and sx + back.width * z >= GAME_W and sy + back.height * z >= GAME_H
	end
	if back and back.updateHitbox and not covers(zoom) then
		local mx, my = back.x + back.width / 2, back.y + back.height / 2
		local sx0, sy0 = back.scaleX or 1, back.scaleY or 1
		local k = 1
		while k < 4 and not covers(zoom) do
			k += 0.05
			back.scaleX, back.scaleY = sx0 * k, sy0 * k
			back:updateHitbox()
			back.x, back.y = mx - back.width / 2, my - back.height / 2
		end
	end
	-- pictures that span the whole screen at the background's own zoom (curtains, a floor) would
	-- end before the screen's edges this far out: each is made wider around its middle until it
	-- reaches both edges again (a floor keeps its top line, so the players still stand on it)
	local groundY = b
	for _, p in play.stage.props or {} do
		if p ~= back and p.updateHitbox and p.visible ~= false and (p.alpha or 1) > 0
			and (p.width or 0) * stageZoom >= GAME_W * 0.9 then
			local fx = p.scrollX or 1
			local function reaches(): boolean
				local sx = (p.x - (cx - GAME_W / 2) * fx - GAME_W / 2) * zoom + GAME_W / 2
				return sx <= 0 and sx + p.width * zoom >= GAME_W
			end
			if not reaches() then
				local mx = p.x + p.width / 2
				local below = p.y + p.height / 2 > groundY
				local anchorY = if below then p.y else p.y + p.height
				local sx0, sy0 = p.scaleX or 1, p.scaleY or 1
				local k = 1
				while k < 3 and not reaches() do
					k += 0.05
					p.scaleX, p.scaleY = sx0 * k, sy0 * k
					p:updateHitbox()
					p.x = mx - p.width / 2
					p.y = if below then anchorY else anchorY - p.height
				end
			end
		end
	end
	local cy = middleY(zoom)
	play.stageZoom = zoom
	play.currentCameraZoom = zoom
	play.camGame.zoom = zoom
	play.cameraFollowTarget = { cx, cy }
	play.camGame:follow(cx, cy)
	play.camGame:snapToTarget()
end

function Versus:render()
	local play = self.play
	local cam = play.camGame
	local z = cam.zoom or 1
	-- the names go with the score lines (a tag over a big character's head ended up mid-screen)
	self.myTag.Visible = false
	self.theirTag.Visible = false
	-- their line sits by their own arrows (under them, or over them with downscroll), so it never
	-- runs into mine under the health bar or behind the icons
	local o = play.opponentStrumline
	local ty = if Preferences.downscroll then o.y - 30 else o.y + 140
	Sprite.place(self.theirScoreText, play.camHUD, o.x + 6, ty, 0, 0)
	if self.banner then
		self.banner:render(nil)
	end
	if self.leftText then
		self.leftText:render(nil)
	end
end

------------------------------------------------------------------------
-- the end
------------------------------------------------------------------------

function Versus:showBanner(text: string, secs: number?)
	self:hideBanner()
	local b = AtlasText.new(self.play.overlayLayer, 0, GAME_H / 2 - 40, text, "bold")
	b:screenCenterX()
	self.banner = b
	self.bannerTimer = secs
end

function Versus:hideBanner()
	if self.banner then
		self.banner:destroy()
		self.banner = nil
	end
	if self.bannerText then
		self.bannerText:Destroy()
		self.bannerText = nil
	end
end

-- the other player left (quit, or lost their connection): the song stops, a red line in the
-- game's own lettering says so, and the match is mine (the results come from the server, or right
-- here when it doesn't answer); ACCEPT goes back to the lobby
function Versus:onOpponentLeft()
	if self.opponentLeft then
		return
	end
	self.opponentLeft = true
	local play = self.play
	if not play.songEnded then
		play.songEnded = true
		if play.songAudio then
			play.songAudio:pause()
		end
	end
	local t = AtlasText.new(play.overlayLayer, 0, 110, "OPPONENT HAS LEFT THE MATCH", "bold")
	t.color = Color3.fromRGB(255, 40, 40)
	t.zIndex = 9500
	t:screenCenterX()
	self.leftText = t
	task.delay(3, function()
		if not self.resultsShown and not self.leaving then
			local mine = tostring(self.v.me.name)
			self:showResults({
				reason = "left",
				results = {
					me = { name = mine, score = self:fairScore(), misses = play.tallies.missed, accuracy = accuracyOf(play.tallies) or 1 },
				},
			})
		end
	end)
end

function Versus:finish()
	local play = self.play
	local t = play.tallies
	Net.send("finish", {
		score = self:fairScore(),
		misses = t.missed,
		accuracy = accuracyOf(t) or 1,
	})
	if not self.resultsShown then
		self:showBanner("WAITING FOR " .. string.upper(self.v.them.name))
	end
end

function Versus:showResults(msg: any)
	if self.resultsShown or type(msg) ~= "table" or type(msg.results) ~= "table" then
		return
	end
	self.resultsShown = true
	self:hideBanner()
	local list = {}
	for _, r in msg.results do
		table.insert(list, r)
	end
	table.sort(list, function(a, b)
		return (a.score or 0) > (b.score or 0)
	end)
	local top = list[1]
	local tie = #list > 1 and list[1].score == list[2].score
	local title = if tie
		then "TIE"
		elseif top and top.name == self.v.me.name then "YOU WIN"
		else string.upper(top and top.name or "") .. " WINS"
	if msg.reason == "left" and (self.opponentLeft or not self.play.songEnded) then
		title = "YOU WIN"
	end
	local b = AtlasText.new(self.play.overlayLayer, 0, GAME_H / 2 - 120, title, "bold")
	b:screenCenterX()
	self.banner = b
	local lines = {}
	for _, r in list do
		table.insert(
			lines,
			string.format(
				"%s  %d  (%d misses, %d%%)",
				tostring(r.name),
				r.score or 0,
				r.misses or 0,
				math.floor((r.accuracy or 0) * 100 + 0.5)
			)
		)
	end
	table.insert(lines, "Each score is out of 1000000 for that side's own notes")
	table.insert(lines, "")
	table.insert(lines, "Press " .. Controls.buttonName("ACCEPT") .. " to go back")
	local label = Instance.new("TextLabel")
	label.Name = "VersusResults"
	label.BackgroundTransparency = 0.35
	label.BackgroundColor3 = Color3.new(0, 0, 0)
	label.BorderSizePixel = 0
	label.Size = UDim2.fromScale(0.6, 0.3)
	label.Position = UDim2.fromScale(0.2, 0.5)
	label.Font = Enum.Font.Arcade
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = table.concat(lines, "\n")
	label.ZIndex = 9000
	label.Parent = self.play.overlayLayer
	self.bannerText = label
end

function Versus:backToLobby()
	if self.leaving then
		return
	end
	self.leaving = true
	Net.botMatch = nil
	self.play:switchTo("Versus", { loadout = self.v.loadout })
end

function Versus:destroy()
	for _, off in self.handles do
		off()
	end
	self:hideBanner()
	if self.leftText then
		self.leftText:destroy()
		self.leftText = nil
	end
	self.myTag:Destroy()
	self.theirTag:Destroy()
	self.theirScoreText:Destroy()
end

-- the other side's notes in the chart (the bot plays them)
function Versus:setTheirChart(notes: { any })
	self.theirChart = notes
end

return Versus
