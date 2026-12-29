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
-- where the middle of the stock note skin's receptors sits below the strumline's own line
local STRUM_MID = 82.6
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
	-- (no notes on a side scores nothing: a chart that didn't load is never a perfect game)
	if maxPoints <= 0 then
		return 0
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
	-- (a Freeplay challenge leaves the song's own stage and characters as they are)
	if not v.freeplay then
		self:fitCamera()
	end

	-- their note splashes, and mine, can come from another note style than the notes
	if v.me.splash then
		play.playerStrumline:setSplashStyle(v.me.splash)
	end
	if v.them.splash then
		play.opponentStrumline:setSplashStyle(v.them.splash)
	end

	-- a player on the left: my arrows on the left and theirs on the right, my half of the health bar
	-- on the left
	if v.swapped then
		local p, o = play.playerStrumline, play.opponentStrumline
		local px, ox = p.x, o.x
		p:setPosition(ox, p.y)
		o:setPosition(px, o.y)
		if play.hud then
			play.hud:mirror()
		end
	end

	-- both players' receptors at the same height whatever the note skin (each skin has its own
	-- picture sizes and offsets): the middle of every skin's receptors goes where the stock
	-- skin's middle is, and its notes move with them
	for _, line in { play.playerStrumline, play.opponentStrumline } do
		local st = line and line.strums and line.strums[1]
		if st and (st.height or 0) > 0 then
			local mid = st.y + st.height / 2
			local want = line.y + STRUM_MID
			if math.abs(mid - want) > 1 then
				line:setPosition(line.x, line.y + (want - mid))
			end
		end
	end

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
	-- (both score lines over the health icons, which sit on them when one side is far ahead)
	t.ZIndex = 860
	t.Parent = play.hudLayer
	self.theirScoreText = t
	if play.hud and play.hud.scoreText then
		play.hud.scoreText.ZIndex = 860
	end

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
			-- a real character keeps singing to the hold's end too, the way their own engine does it
			-- (Psych restarts the pose each step, Codename holds it), as in a solo song
			play:keepSinging(h, "dad")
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
			self:showBanner(
				if MobileControls.isTouchDevice() then "TAP PAUSE AGAIN TO LEAVE" else "BACK AGAIN TO LEAVE",
				2
			)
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

-- Each pick stands exactly where the background's own character for that side stands, placed by
-- its own character data the same way as in the background's own songs (Character:placeOnStage):
-- the stage's spot, the character's own scale and offsets, nothing added. The camera is the
-- background's own too (its zoom, and the song's camera moves between the two singers).
-- how tall a character is drawn standing in a slot of a background, and where its feet are
-- (heightOn), measured once
local heights: { [string]: number | false } = {}
local feet: { [string]: { number } } = {}

-- what is drawn of a character right now, without the empty room some pictures have around it
-- (Versus/Trim.luau, measured from each one's standing picture)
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

-- backgrounds whose own character on one side flies: Furnace (Stardust Speedway), Fleetway
-- (Emerald Chamber), Spirit (the evil school), Zalgo Sonic floating (Last Chance's Eggman stage),
-- and Sunshine's player, hidden up in the air
-- (x: where its feet go across, when the floor doesn't reach under the flying spot, as on Stardust
-- Speedway, whose road starts to the right of Furnace, or where something of the background stands
-- right under it, as Sonic does under Fleetway)
local FLYING: { [string]: { slot: string, x: number? } } = {
	stardustSpeedway = { slot = "dad", x = -250 },
	emeraldChamber = { slot = "dad", x = -520 },
	schoolEvil = { slot = "dad" },
	schoolEvilHarder = { slot = "dad" },
	["last-chance-eggman"] = { slot = "dad" },
	["sunshine-last-chance"] = { slot = "boy" },
}

-- the background's own character for a side: the pair of the first song on it (or the pair that
-- comes in mid-song there, for Last Chance's stages); the main stage's pair otherwise
function Versus:refId(slot: string): string
	local stageId = self.v.stage
	local pair = VersusConfig.STAGE_HOME[stageId]
	if pair and pair[slot] then
		return pair[slot]
	end
	for id, h in VersusConfig.CHAR_HOME do
		if h.stage == stageId then
			if h.slot == slot then
				return id
			end
			pair = { [h.slot] = id, [if h.slot == "boy" then "dad" else "boy"] = h.partner }
		end
	end
	if pair and pair[slot] then
		return pair[slot]
	end
	return if slot == "boy" then "boy" else "dad"
end

-- where the feet of the background's own character for a side are (middle, bottom)
function Versus:refFeet(slot: string): { number }?
	local id = self:refId(slot)
	self:heightOn(id, self.v.stage, slot)
	local f = feet[id .. "|" .. self.v.stage .. "|" .. slot]
	-- a spot whose own character flies (or is hidden up in the air): a pick stands on the floor
	-- below it, on the line where the other side's character stands
	local fly = FLYING[self.v.stage]
	if f and fly and fly.slot == slot then
		local other = if slot == "boy" then "dad" else "boy"
		local oid = self:refId(other)
		self:heightOn(oid, self.v.stage, other)
		local of = feet[oid .. "|" .. self.v.stage .. "|" .. other]
		if of then
			return { fly.x or f[1], of[2] }
		end
	end
	return f
end

-- Last Chance's pixel backgrounds (drawn for a camera 3 to 5.5 close)
local PIXEL_ZOOM = 2.5
local PIXEL_GIANT = 1.65
-- (pixel Sonic counts as a little shorter than a Boyfriend)
local PIXEL_REL = 0.8
function Versus:placeCharacter(slot: string)
	local c = self.play.stage:getCharacter(slot)
	if not c or not c.placeOnStage then
		return
	end
	-- (a player who picked the left side stands on the background's opponent spot, and the other
	-- player on its player spot)
	local spot = self:spotOf(slot)
	local sdata = Assets.getData("Stages/" .. self.v.stage)
	local sd = sdata and sdata.characters and sdata.characters[spot]
	if sd then
		c:placeOnStage(sd)
	end
	-- (a background can hide its own player, like Sunshine's black stage: a pick is always seen)
	c.alpha = 1
	-- (a pick on a flying spot stands on the floor, so it's drawn in front of the floor's props as
	-- the other side's character is)
	local fly = FLYING[self.v.stage]
	local other = sdata and sdata.characters and sdata.characters[if spot == "boy" then "dad" else "boy"]
	if fly and fly.slot == spot and other then
		c.zIndex = (other.zIndex or 0) + 1
	end
	c:dance(true)
	-- the one exception to its own size: a pixel pick from Last Chance on a normal background, or
	-- a normal pick on Last Chance's pixel backgrounds (drawn for a camera 5.5 times closer). It is
	-- made as big next to this background's own player as it is next to its own background's
	-- player, still standing with its feet on the same spot.
	local home = VersusConfig.CHAR_HOME[c.charId]
	if home and self:pixelStage(home.stage) ~= self:pixelStage(self.v.stage) then
		self:resize(c, home)
	end
	-- its feet go exactly where the feet of the background's own character for this side are
	-- (pictures differ in how much empty room they have under the feet, so the stage's spot alone
	-- leaves some standing higher or lower than the background's own pair)
	if c.render then
		c:render(nil)
	end
	local ref = self:refFeet(spot)
	local l, _, r, b = drawnBox(c)
	if ref and l then
		local dx, dy = ref[1] - (l + r) / 2, ref[2] - b
		c.x += dx
		c.y += dy
		c.originalX, c.originalY = c.x, c.y
	end
	-- the camera looks at the middle of what is drawn, a little above it (a character's own camera
	-- offsets are made for its own song, where it can fly or stand far off; here both stand on
	-- the floor)
	local fl, ft, fr, fb = drawnBox(c)
	if fl then
		c.cameraFocusX = (fl + fr) / 2
		c.cameraFocusY = ft + (fb - ft) * 0.45
		if c.focusSet then
			c:focusSet()
		end
	end
end

function Versus:resize(c: any, home: any)
	if c.render then
		c:render(nil)
	end
	local l, t, r, b = drawnBox(c)
	local mine = self:heightOn(c.charId, home.stage, home.slot)
	local there = self:playerHeight(home.stage)
	local here = self:playerHeight(self.v.stage)
	if not (l and mine and there and here and there > 0 and b > t) then
		return
	end
	local rel = mine / there
	-- (Beast Zalgo next to tiny Tails still towers, at most PIXEL_GIANT players tall)
	if self:pixelStage(home.stage) and rel > PIXEL_GIANT then
		rel = PIXEL_GIANT
	end
	local k = here * rel / (b - t)
	local footX = (l + r) / 2
	local ox, oy = c.x, c.y
	local fx, fy = c.cameraFocusX, c.cameraFocusY
	c:setScale((c.scale or 1) * k)
	c.x = footX - (footX - ox) * k
	c.y = b - (b - oy) * k
	if c.render then
		c:render(nil)
	end
	-- (scaling can also move the picture inside its frame: the feet go back on the spot)
	local nl, _, nr, nb = drawnBox(c)
	if nl then
		c.x += footX - (nl + nr) / 2
		c.y += b - nb
	end
	c.originalX, c.originalY = c.x, c.y
	if fx then
		c.cameraFocusX = footX + (fx - footX) * k
		c.cameraFocusY = b + (fy - b) * k
		if c.focusSet then
			c:focusSet()
		end
	end
end

function Versus:pixelStage(stageId: string): boolean
	local data = Assets.getData("Stages/" .. stageId)
	return data ~= nil and (data.cameraZoom or 1) >= PIXEL_ZOOM
end

-- how tall a character is drawn standing in a slot of a background, measured once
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
				local l, t, r, b = drawnBox(c)
				if t then
					heights[key] = b - t
					feet[key] = { (l + r) / 2, b }
				end
				c:destroy()
			end
			folder:Destroy()
		end
	end
	return heights[key] or nil
end

-- how tall that background's own player is drawn there
function Versus:playerHeight(stageId: string): number?
	if self:pixelStage(stageId) then
		local id = (VersusConfig.STAGE_HOME[stageId] or {}).boy or "sunshinesonic"
		local h = self:heightOn(id, stageId, "boy") or self:heightOn("sunshinesonic", stageId, "boy")
		return h and h / PIXEL_REL
	end
	return self:heightOn("boy", stageId, "boy")
end

-- the two face each other: the one on the left faces right. A character
-- faces right in the opponent's slot with its data's own flip, unless its art faces the other way
-- (Config.FACE_FIX, such as Last Chance's characters, drawn for a stage with the sides swapped)
function Versus:spotOf(slot: string): string
	if self.v.swapped then
		return if slot == "boy" then "dad" else "boy"
	end
	return slot
end

function Versus:faceEachOther()
	local cb, cd = self.play.stage:getCharacter("boy"), self.play.stage:getCharacter("dad")
	if not (cb and cd) then
		return
	end
	local bl, _, br = drawnBox(cb)
	local dl, _, dr = drawnBox(cd)
	local boyLeft = bl ~= nil and dl ~= nil and (bl + br) < (dl + dr)
	for _, slot in { "boy", "dad" } do
		local c = self.play.stage:getCharacter(slot)
		local wantRight = if slot == "dad" then not boyLeft else boyLeft
		local dataFlip = c.data and c.data.flipX == true
		local art = VersusConfig.FACE_FIX[c.charId] == true
		-- (a character drawn facing right in the opponent's slot keeps its data's own flip there; the
		-- player's slot turns it the other way)
		local base = if slot == "dad" then dataFlip else not dataFlip
		local facesRight = if slot == "dad" then not art else art
		c.flipX = if wantRight == facesRight then base else not base
	end
end

-- after a restart puts the background back: both stand on their spots again, facing each other,
-- with the background's own zoom
function Versus:fitCamera()
	for _, slot in { "boy", "dad" } do
		self:placeCharacter(slot)
	end
	self:faceEachOther()
	-- (turning a character moves what is drawn inside its frame: stand both on their spots again)
	for _, slot in { "boy", "dad" } do
		self:placeCharacter(slot)
	end
	local play = self.play
	local zoom = play.stage.cameraZoom or 1
	play.stageZoom = zoom
	play.currentCameraZoom = zoom
	play.camGame.zoom = zoom
end

function Versus:render()
	local play = self.play
	local cam = play.camGame
	local z = cam.zoom or 1
	-- the names over each character's head (kept on screen when the head is above it)
	for _, pair in { { "boy", self.myTag }, { "dad", self.theirTag } } do
		local c = play.stage:getCharacter(pair[1])
		local tag = pair[2]
		local l, t, r = nil, nil, nil
		if c and c.visualBox then
			l, t, r = c:visualBox()
		end
		if l then
			local x = (l + r) / 2 - (cam.scrollX or 0) * (c.scrollX or 1)
			local y = t - 12 - (cam.scrollY or 0) * (c.scrollY or 1)
			local top = (40 - GAME_H / 2) / z + GAME_H / 2
			Sprite.place(tag, cam, x, math.max(y, top), 0, 0)
			tag.Visible = true
			tag.TextSize = math.max(14, 24 * math.sqrt(z))
		else
			tag.Visible = false
		end
	end
	-- their score line at the left end of the health bar, mine at the right end
	local hud = play.hud
	Sprite.place(
		self.theirScoreText,
		play.camHUD,
		if hud.mirrored then hud.rightScoreX else hud.barX - 4,
		hud.scoreY,
		0,
		0
	)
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
					me = {
						name = mine,
						score = self:fairScore(),
						misses = play.tallies.missed,
						accuracy = accuracyOf(play.tallies) or 1,
					},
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
	table.insert(lines, "")
	table.insert(
		lines,
		if MobileControls.isTouchDevice()
			then "Tap anywhere to go back"
			else "Press " .. Controls.buttonName("ACCEPT") .. " to go back"
	)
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
	if self.v.freeplay then
		self.play:switchTo("MainMenu", { openFreeplay = true })
	else
		self.play:switchTo("Versus", { loadout = self.v.loadout })
	end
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
