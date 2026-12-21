--!strict
-- Versus (1v1 multiplayer) during a song.
--
-- Each player sees themself on the right (their character on the stage's player spot, their
-- notes on the right strumline) and the other player on the left (on the opponent spot). The
-- background is each player's own pick. The other player's notes are shown a little behind the
-- song (Config.REMOTE_DISPLAY_DELAY_MS) and are hit, missed and let go as their messages arrive,
-- with their own note skin and splashes. The health bar is a tug of war: your hits pull it your
-- way, theirs pull it back. Nobody dies; the higher score wins.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Controls = require(Engine.Controls)
local Sprite = require(Engine.Sprite)
local Conductor = require(Engine.Conductor)
local AtlasText = require(Engine.AtlasText)
local VersusConfig = require(Funkin.Versus.Config)
local Net = require(Funkin.Versus.Net)
local Strumline = require(script.Parent.Strumline)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local HIT_WINDOW_MS = 160
local DELAY = VersusConfig.REMOTE_DISPLAY_DELAY_MS
-- how long a note of theirs waits for their message after it reaches the receptors
local GRACE_MS = 900
-- the heights a character is kept between (Boyfriend is about 420 tall, Daddy Dearest about 700)
local MIN_HEIGHT, MAX_HEIGHT = 340, 720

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

function Versus.new(play: any): any
	local self = setmetatable({}, Versus) :: any
	local v = play.versus
	self.play = play
	self.v = v
	self.events = {} :: { [string]: any } -- their messages, by note
	self.sentBot = {} :: { [any]: boolean }
	self.theirScore = 0
	self.theirMisses = 0
	self.lastScoreSent = -1
	self.scoreTimer = 0
	self.leaveTimer = 0
	self.handles = {} :: { () -> () }

	-- every pick stands at the stage's own spot for that side, at a normal size: a character
	-- much taller or shorter than Boyfriend is scaled into the usual range, feet where they were
	for _, slot in { "boy", "dad" } do
		local c = play.stage:getCharacter(slot)
		local h = c and c.height
		if c and h and h > 0 and c.setScale and c.scale then
			local target = math.clamp(h, MIN_HEIGHT, MAX_HEIGHT)
			if math.abs(target - h) > 1 then
				c:setScale(c.scale * target / h)
				c.originalX, c.originalY = c.x, c.y
				-- the camera point moves with the new size
				local camOff = (c.data and c.data.cameraOffsets) or { 0, 0 }
				local stageCam = c.stageCameraOffsets or { 0, 0 }
				c.cameraFocusX = c.x + (c.width or 0) / 2 + camOff[1] + stageCam[1]
				c.cameraFocusY = c.y + (c.height or 0) / 2 + camOff[2] + stageCam[2]
			end
		end
	end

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

	table.insert(
		self.handles,
		Net.on("remote", function(msg: any)
			self:onRemote(msg)
		end)
	)
	table.insert(
		self.handles,
		Net.on("opponentLeft", function()
			self.opponentLeft = true
			self:showBanner(string.upper(v.them.name) .. " LEFT")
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
	local now = workspace:GetServerTimeNow()
	local pos = (now - self.v.startAt) * 1000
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
					dad:noteHit(n.direction, n.noteData and n.noteData.kind)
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
					dad:noteMiss(n.direction, n.noteData and n.noteData.kind)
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
	-- my score, now and then, so their screen can show it
	self.scoreTimer += dt
	local score = math.floor(play.songScore)
	if self.scoreTimer >= 0.5 and score ~= self.lastScoreSent then
		self.scoreTimer = 0
		self.lastScoreSent = score
		Net.send("score", { score = score, misses = play.tallies.missed })
	end
	-- the score line: mine, then theirs under it
	play.hud.scoreText.Text = "You: " .. tostring(score) .. " | Misses: " .. tostring(play.tallies.missed)
	self.theirScoreText.Text = self.v.them.name
		.. ": "
		.. tostring(self.theirScore)
		.. " | Misses: "
		.. tostring(self.theirMisses)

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

function Versus:render()
	local play = self.play
	local cam = play.camGame
	local z = cam.zoom or 1
	for _, pair in { { "boy", self.myTag }, { "dad", self.theirTag } } do
		local c = play.stage:getCharacter(pair[1])
		local tag = pair[2]
		if c and c.x then
			local w = c.width or 0
			local x = c.x + w / 2 - (cam.scrollX or 0) * (c.scrollX or 1)
			local y = c.y - 20 - (cam.scrollY or 0) * (c.scrollY or 1)
			-- keep the tag on screen when the character's head is above it
			local top = (40 - GAME_H / 2) / z + GAME_H / 2
			Sprite.place(tag, cam, x, math.max(y, top), 0, 0)
			tag.Visible = true
			tag.TextSize = math.max(12, 24 * math.sqrt(z))
		else
			tag.Visible = false
		end
	end
	local hud = play.hud
	Sprite.place(self.theirScoreText, play.camHUD, hud.scoreX, hud.scoreY + 20, 0, 0)
	if self.banner then
		self.banner:render(nil)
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

function Versus:finish()
	local play = self.play
	local t = play.tallies
	local hits = t.sick + t.good + t.bad + t.meh
	local total = hits + t.missed
	Net.send("finish", {
		score = math.floor(play.songScore),
		misses = t.missed,
		accuracy = if total > 0 then (t.sick + t.good) / total else 1,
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
	if msg.reason == "left" and not self.play.songEnded then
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
	table.insert(lines, "Press ENTER to go back")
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
	self.myTag:Destroy()
	self.theirTag:Destroy()
	self.theirScoreText:Destroy()
end

-- the other side's notes in the chart (the bot plays them)
function Versus:setTheirChart(notes: { any })
	self.theirChart = notes
end

return Versus
