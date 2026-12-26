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
local Character = require(script.Parent.Character)
local MobileControls = require(Funkin.Engine.MobileControls)
local Trim = require(Funkin.Versus.Trim)
local Assets = require(Engine.Assets)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local HIT_WINDOW_MS = 160
local DELAY = VersusConfig.REMOTE_DISPLAY_DELAY_MS
-- how long a note of theirs waits for their message after it reaches the receptors
local GRACE_MS = 900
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

	-- every pick stands on the background's own spot for its side, as in its own songs
	-- (placeCharacter), and the two face each other
	self.tagRel = {} :: { [string]: { number } }
	self.drawn = {} :: { [string]: { number } }
	for _, slot in { "boy", "dad" } do
		self:placeCharacter(slot)
	end
	self:faceEachOther()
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
			self:showBanner(if MobileControls.isTouchDevice() then "TAP PAUSE AGAIN TO LEAVE" else "BACK AGAIN TO LEAVE", 2)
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

-- Each pick stands on the background's own spot for its side, placed by its own character data
-- exactly as in the background's own songs (Character:placeOnStage). Only two things change:
-- a pick made for a very different camera zoom (Last Chance's tiny pixel characters, drawn for a
-- 5.5 zoom) is drawn as big on screen as in its own song, and a true giant (Hellclown) is brought
-- down so it fits under the arrows. Facing is set once both stand (faceEachOther).
local GIANT_SCREEN = 580
-- a background drawn for a camera this close is a pixel one (Last Chance's stages, at 3 to 5.5)
local PIXEL_ZOOM = 2.5
-- (a pixel rival is at most this many times the player's height, so Beast Zalgo next to tiny
-- Tails doesn't come out a giant)
local PIXEL_BIG = 1.3
local PIXEL_GIANT = 1.65
local PIXEL_REL = 0.8
local PULL_IN = 0.6
local WIDE_APART = 760
local MAX_REACH = 0.3
local PIXEL_SCREEN_TALL = 420
-- the kind of background: Last Chance's pixel stages (drawn for a camera 3 to 5.5 close), the
-- school's (pixel characters drawn 6 times bigger), or a normal one
local SCHOOL = { school = true, schoolEvil = true, schoolHarder = true, schoolEvilHarder = true }
function Versus:family(stageId: string): string
	local data = Assets.getData("Stages/" .. stageId)
	if data and (data.cameraZoom or 1) >= PIXEL_ZOOM then
		return "lastchance"
	end
	return if SCHOOL[stageId] then "school" else "normal"
end

-- how tall that background's usual player is drawn there (Last Chance's pixel Sonic counts as a
-- little shorter than a Boyfriend)
function Versus:playerHeight(stageId: string): number?
	local fam = self:family(stageId)
	if fam == "lastchance" then
		local id = (VersusConfig.STAGE_HOME[stageId] or {}).boy or "sunshinesonic"
		local h = self:heightOn(id, stageId, "boy") or self:heightOn("sunshinesonic", stageId, "boy")
		return h and h / PIXEL_REL
	elseif fam == "school" then
		return self:heightOn("boy-pixel", stageId, "boy")
	end
	return self:heightOn("boy", stageId, "boy")
end

-- what is drawn of a character right now, without the empty room some pictures have around it
local function drawnBox(c: any): (number?, number?, number?, number?)
	local l, t, r, b = c:visualBox()
	if not l then
		return nil
	end
	local trim = Trim[c.charId]
	if trim then
		local w, h = r - l, b - t
		local tl, tb, ll, rr = trim[1], trim[2], trim[3], trim[4]
		if c.flipX then
			ll, rr = rr, ll
		end
		l, t, r, b = l + w * ll, t + h * tl, r - w * rr, b - h * tb
	end
	return l, t, r, b
end

-- how tall a character is drawn standing in a slot of a background, measured once
local heights: { [string]: number | false } = {}
local bottoms: { [string]: number } = {}
function Versus:heightOn(charId: string, stageId: string, slot: string): number?
	local key = charId .. "|" .. stageId .. "|" .. slot
	if heights[key] == nil then
		heights[key] = false
		local data = Assets.getData("Stages/" .. stageId)
		local sd = data and data.characters and data.characters[slot]
		if sd then
			local folder = Instance.new("Folder")
			local ok, c = pcall(Character.new, folder, charId, slot)
			if ok and c then
				c:placeOnStage(sd)
				c:dance(true)
				c:render(nil)
				local _, t, _, b = drawnBox(c)
				if t then
					heights[key] = b - t
					bottoms[key] = b
				end
				c:destroy()
			end
			folder:Destroy()
		end
	end
	return heights[key] or nil
end

-- where the feet of a character standing in a slot of a background are (measured with heightOn)
function Versus:feetOn(charId: string, stageId: string, slot: string): number?
	self:heightOn(charId, stageId, slot)
	return bottoms[charId .. "|" .. stageId .. "|" .. slot]
end

-- the floor line of a background: where the feet of its own player are (Boyfriend, pixel Boyfriend
-- in the school, pixel Sonic on Last Chance's stages). A picture can have empty room under the
-- feet (the pixel ones do), so the line comes from what is drawn, not from the stage's spot.
function Versus:floorLine(): number?
	local stageId = self.v.stage
	local fam = self:family(stageId)
	local id = if fam == "lastchance" then ((VersusConfig.STAGE_HOME[stageId] or {}).boy or "sunshinesonic")
		elseif fam == "school" then "boy-pixel"
		else "boy"
	return self:feetOn(id, stageId, "boy")
end

function Versus:placeCharacter(slot: string)
	local play = self.play
	local c = play.stage:getCharacter(slot)
	if not c or not c.setScale then
		return
	end
	local sdata = Assets.getData("Stages/" .. self.v.stage)
	local sd = sdata and sdata.characters and sdata.characters[slot]
	if sd then
		c:placeOnStage(sd)
	end
	-- (a background can hide its own player, like Sunshine's black stage: a pick is always seen)
	c.alpha = 1
	c:dance(true)
	if c.render then
		c:render(nil)
	end
	local l, t, r, b = drawnBox(c)
	if not l then
		return
	end
	local stageZoom = (sdata and sdata.cameraZoom) or 1
	local home = VersusConfig.CHAR_HOME[c.charId]
	local k = 1
	-- a pick from another kind of background (Last Chance's pixel stages, the school's pixel
	-- stages, the normal ones): as big next to this background's own player as it is next to its
	-- own background's player
	if home and self:family(home.stage) ~= self:family(self.v.stage) then
		local mine = self:heightOn(c.charId, home.stage, home.slot)
		local there = self:playerHeight(home.stage)
		local here = self:playerHeight(self.v.stage)
		if mine and there and here and there > 0 then
			-- (heights count only what is drawn: Senpai's picture has empty room above and below)
			k = (here / there) * (mine / (b - t))
			-- a Last Chance giant (Beast Zalgo next to tiny Tails) still towers, but at most
			-- PIXEL_GIANT players tall; a normal pick on a pixel stage (Whitty next to pixel Sonic)
			-- is kept to PIXEL_BIG players tall, so the pair still reads as fair
			local rel = mine / there
			local cap = if self:family(home.stage) == "lastchance" then PIXEL_GIANT
				elseif self:family(self.v.stage) == "lastchance" then PIXEL_BIG
				else math.huge
			if rel > cap then
				k *= cap / rel
			end
		end
	end
	if (b - t) * k * stageZoom > GIANT_SCREEN then
		k = GIANT_SCREEN / ((b - t) * stageZoom)
	end
	local footX = (l + r) / 2
	if k ~= 1 then
		local ox, oy = c.x, c.y
		local fx, fy = c.cameraFocusX, c.cameraFocusY
		c:setScale((c.scale or 1) * k)
		c.x = footX - (footX - ox) * k
		c.y = b - (b - oy) * k
		c.originalX, c.originalY = c.x, c.y
		if fx then
			c.cameraFocusX = footX + (fx - footX) * k
			c.cameraFocusY = b + (fy - b) * k
		end
		if c.focusSet then
			c:focusSet()
		end
		-- (scaling a picture by a lot also moves it inside its frame: measure again and put its
		-- feet back on the same spot)
		if c.render then
			c:render(nil)
		end
		local nl, _, nr, nb = drawnBox(c)
		if nl then
			local dx, dy = footX - (nl + nr) / 2, b - nb
			c.x += dx
			c.y += dy
			c.originalX, c.originalY = c.x, c.y
		end
		l, t, r, b = drawnBox(c)
		if not l then
			return
		end
	end
	-- Last Chance's pixel stages put their two at the very edges of a close camera: in a match they
	-- step in toward each other, so both are seen bigger
	-- (any background whose two spots are further apart on screen than WIDE_APART, like the Philly
	-- streets, does the same, so the camera doesn't have to go far out to show both)
	local other = sdata and sdata.characters[if slot == "boy" then "dad" else "boy"]
	local pull = 0
	if sd and other and sd.position and other.position then
		local apart = math.abs(sd.position[1] - other.position[1]) * stageZoom
		if self:family(self.v.stage) == "lastchance" then
			pull = PULL_IN
		elseif apart > WIDE_APART then
			pull = 1 - WIDE_APART / apart
		end
	end
	if pull > 0 then
		do
			local mid = (sd.position[1] + other.position[1]) / 2
			local dx = (mid - sd.position[1]) * pull
			c.x += dx
			c.originalX = c.x
			if c.cameraFocusX then
				c.cameraFocusX += dx
			end
			footX += dx
			l += dx
			r += dx
		end
	end
	self.tagRel[slot] = { footX - c.x, t - c.y }
	self.drawn[slot] = { l, t, r, b }
end

-- the one on the left faces right and the one on the right faces left. A character faces right in
-- the opponent's slot with its data's own flip, unless its art faces the other way
-- (Config.FACE_FIX, such as Last Chance's characters, drawn for a stage with the sides swapped)
-- backgrounds whose two spots sit at different heights that still have one floor: the evil
-- school's opponent spot floats for Spirit (a ghost); Stardust Speedway's player spot is set for
-- Prey's scripted run and sinks a standing pick under the road, so both stand where its opponent does
local FLOOR_ALWAYS: { [string]: string } = { schoolEvil = "player", schoolEvilHarder = "player", stardustSpeedway = "opponent",
	-- (Sunshine's black stage hides its player up in the air; Last Chance's last stage puts the
	-- player up on a far-off road)
	["sunshine-last-chance"] = "opponent", ["last-chance-final"] = "opponent" }
function Versus:faceEachOther()
	local a, b = self.drawn.boy, self.drawn.dad
	if not (a and b) then
		return
	end
	local boyLeft = (a[1] + a[3]) / 2 <= (b[1] + b[3]) / 2
	-- the two never stand too close: a background whose two spots are one above the other (Last
	-- Chance's last stage) gets them side by side, with room between
	local small = math.min(a[4] - a[2], b[4] - b[2])
	local leftBox, rightBox = if boyLeft then a else b, if boyLeft then b else a
	-- (the room is about what the main stage leaves between Boyfriend and Daddy Dearest)
	local need = small * 0.6 - (rightBox[1] - leftBox[3])
	if need > 0 then
		for slot, d in { boy = a, dad = b } do
			local c = self.play.stage:getCharacter(slot)
			local dx = if d == leftBox then -need / 2 else need / 2
			if c then
				c.x += dx
				c.originalX = c.x
				if c.cameraFocusX then
					c.cameraFocusX += dx
				end
				d[1] += dx
				d[3] += dx
			end
		end
	end
	for _, slot in { "boy", "dad" } do
		local c = self.play.stage:getCharacter(slot)
		if c then
			local wantRight = if slot == "boy" then boyLeft else not boyLeft
			local dataFlip = c.data and c.data.flipX == true
			local art = VersusConfig.FACE_FIX[c.charId] == true
			c.flipX = if wantRight ~= art then dataFlip else not dataFlip
			-- (turning it can move what is drawn inside its frame)
			if c.render then
				c:render(nil)
			end
			local l, t, r, bb = drawnBox(c)
			if l then
				self.drawn[slot] = { l, t, r, bb }
				self.tagRel[slot] = { (l + r) / 2 - c.x, t - c.y }
			end
		end
	end
	-- both stand on one floor when the background puts its two on one line (a character whose
	-- picture has room under its feet would otherwise float above the other)
	local sdata = Assets.getData("Stages/" .. self.v.stage)
	local pb = sdata and sdata.characters and sdata.characters.boy
	local pd = sdata and sdata.characters and sdata.characters.dad
	local db, dd = self.drawn.boy, self.drawn.dad
	if pb and pd and pb.position and pd.position and db and dd then
		local small = math.min(db[4] - db[2], dd[4] - dd[2])
		-- (the evil school's opponent spot floats for Spirit, a ghost; anyone else stands on the floor)
		local always = FLOOR_ALWAYS[self.v.stage]
		-- (pixel pictures have room under the feet, so their spots can differ a little more)
		if math.abs(pb.position[2] - pd.position[2]) <= math.max(small * 0.35, 40) or always then
			local floor = if always == "opponent" then dd[4] else (self:floorLine() or math.max(db[4], dd[4]))
			for slot, d in { boy = db, dad = dd } do
				local dy = floor - d[4]
				local c = self.play.stage:getCharacter(slot)
				if c and dy ~= 0 then
					c.y += dy
					c.originalY = c.y
					if c.cameraFocusY then
						c.cameraFocusY += dy
					end
					d[2] += dy
					d[4] += dy
				end
			end
		end
	end
	-- how far each one's sing poses reach past its standing pose (a pixel character drawn big
	-- leans far in its poses), so the camera keeps all of them on screen
	self.reach = {}
	for _, slot in { "boy", "dad" } do
		local c = self.play.stage:getCharacter(slot)
		local d = self.drawn[slot]
		if c and d and c.hasAnimation then
			-- (whole frames compared with whole frames: the empty room in a picture is the same in
			-- every pose of it, so only what reaches further than the standing frame counts)
			local il, it, ir, ib = c:visualBox()
			if il then
				local l, t, r, bb = il, it, ir, ib
				for _, anim in { "singLEFT", "singDOWN", "singUP", "singRIGHT" } do
					if c:hasAnimation(anim) then
						c:playAnimation(anim, true)
						if c.render then
							c:render(nil)
						end
						local pl, pt, pr, pb2 = c:visualBox()
						if pl then
							l, t, r, bb = math.min(l, pl), math.min(t, pt), math.max(r, pr), math.max(bb, pb2)
						end
					end
				end
				c:dance(true)
				if c.render then
					c:render(nil)
				end
				-- (a picture whose sing frames carry more empty room than its standing one, like
				-- Spirit's, would claim far more than it draws: no pose counts for more than
				-- MAX_REACH of the height on any side)
				local cap = (d[4] - d[2]) * MAX_REACH
				self.reach[slot] = { math.min(il - l, cap), math.min(it - t, cap), math.min(r - ir, cap), math.min(bb - ib, cap) }
			end
		end
	end
end

-- room kept around the two players on screen (sing poses reach a little past the idle pose)
-- (the arrows and the score lines take the top 180 of the screen, or the bottom with downscroll,
-- so both players stay below them, whole)
local FIT_SIDE = 150
local function fitRoom(): (number, number)
	if Preferences.downscroll then
		return 110, 225
	end
	return 220, 110
end
-- the camera never zooms out past this, so a background still fills the screen
local MIN_FIT_ZOOM = 0.45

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
		local reach = self.reach and self.reach[slot]
		if box and reach then
			box = { box[1] - reach[1], box[2] - reach[2], box[3] + reach[3], box[4] + reach[4] }
		end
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
	local stageZoom = zoom
	local FIT_TOP, FIT_BOTTOM = fitRoom()
	-- Last Chance's pixel stages: the camera comes in close enough that the taller of the two is
	-- about as tall on screen as Boyfriend on a normal stage
	if self:family(self.v.stage) == "lastchance" then
		zoom = math.max(zoom, PIXEL_SCREEN_TALL / math.max(h, 1))
	end
	-- the background's own zoom, only zoomed out when both wouldn't be seen whole there
	zoom = math.min(zoom, (GAME_W - 2 * FIT_SIDE) / math.max(w, 1), (GAME_H - FIT_TOP - FIT_BOTTOM) / math.max(h, 1))
	-- the background's own pictures must still fill the screen: when a giant would need the camera
	-- further out than that, both players are made smaller together (they keep their sizes next to
	-- each other) and the camera stops where the background still fills the screen
	local floor = math.max(MIN_FIT_ZOOM, self:sceneZoom((l + r) / 2, (t + b) / 2, zoom, stageZoom))
	if zoom < floor then
		-- (never by more than a fifth: past that, the far-back picture is made bigger instead, so
		-- an ordinary pair isn't shrunk to dots for a background that ends early)
		local k = math.max(zoom / floor, 0.8)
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
				local reach = self.reach and self.reach[slot]
				if reach then
					reach = { reach[1] * k, reach[2] * k, reach[3] * k, reach[4] * k }
					self.reach[slot] = reach
					d = { d[1] - reach[1], d[2] - reach[2], d[3] + reach[3], d[4] + reach[4] }
				end
				l, t = math.min(l, d[1]), math.min(t, d[2])
				r, b = math.max(r, d[3]), math.max(b, d[4])
			end
		end
		zoom = zoom / k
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
	table.insert(lines, if MobileControls.isTouchDevice() then "Tap anywhere to go back" else "Press " .. Controls.buttonName("ACCEPT") .. " to go back")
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
