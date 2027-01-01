--!strict
-- Strumline: one side's four receptors and the notes coming at them
-- (funkin.play.notes.Strumline, StrumlineNote, NoteSprite, SustainTrail,
-- NoteSplash and NoteHoldCover, with the "funkin" note style).
--
-- PlayState decides what a hit or a miss is worth; the strumline spawns, moves,
-- clips and draws the notes, and plays the receptor animations.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local Assets = require(Engine.Assets)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Preferences = require(Engine.Preferences)
local Sprite = require(Engine.Sprite)
local NoteStyles = require(script.Parent.NoteStyles)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT

local Strumline = {}
Strumline.__index = Strumline

-- Strumline / Constants values
local NOTE_SPACING = 112
local STRUMLINE_SIZE = 104
local INITIAL_OFFSET = -0.275 * STRUMLINE_SIZE
local NUDGE = 2
local PIXELS_PER_MS = 0.45
local HIT_WINDOW_MS = 160
local CONFIRM_HOLD_TIME = 0.15
local BACKGROUND_PAD = 16

Strumline.NOTE_SPACING = NOTE_SPACING
Strumline.STRUMLINE_SIZE = STRUMLINE_SIZE
Strumline.INITIAL_OFFSET = INITIAL_OFFSET
Strumline.PIXELS_PER_MS = PIXELS_PER_MS
Strumline.HIT_WINDOW_MS = HIT_WINDOW_MS

local DIR_NAMES = { "Left", "Down", "Up", "Right" } -- NoteDirection.nameUpper (title case)
local COLORS = { "Purple", "Blue", "Green", "Red" } -- NoteDirection.colorName
-- The note style (NoteStyles) gives the pictures, scales and offsets. The hold trail
-- picture has 8 columns: body + end cap for each colour.

local Z_BACKGROUND, Z_STRUMS, Z_HOLDS, Z_NOTES, Z_COVERS, Z_SPLASHES = 0, 10, 20, 30, 40, 50

------------------------------------------------------------------------
-- Hold trail (SustainTrail): a body and an end cap, drawn from the trail picture
------------------------------------------------------------------------

local Trail = {}
Trail.__index = Trail

local function newTrail(parent: Instance, zBase: number, style: any)
	local self = setmetatable({}, Trail) :: any
	local data = Assets.getAtlas(style.hold.grid)
	self.data = data
	self.style = style.hold
	self.pixel = style.pixel
	local frame = Instance.new("Frame")
	frame.Name = "Hold"
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ClipsDescendants = false
	frame.Parent = parent
	self.gui = frame
	local function piece(name: string): GuiObject
		if data then
			local img = Instance.new("ImageLabel")
			img.Name = name
			img.BackgroundTransparency = 1
			img.BorderSizePixel = 0
			img.ResampleMode = if style.pixel then Enum.ResamplerMode.Pixelated else Enum.ResamplerMode.Default
			img.Parent = frame
			return img
		end
		local box = Instance.new("Frame")
		box.Name = name
		box.BorderSizePixel = 0
		box.Parent = frame
		return box
	end
	self.body = piece("Body")
	self.cap = piece("Cap")
	self.zBase = zBase
	self.alive = false
	return self
end

-- (re)use for one note
function Trail:setup(note: any, direction: number, scrollSpeed: number)
	self.alive = true
	self.note = note
	self.direction = direction
	self.strumTime = note.time
	self.fullSustainLength = note.length
	self.sustainLength = note.length
	self.scrollSpeed = scrollSpeed
	self.hitNote = false
	self.missedNote = false
	self.handledMiss = false
	-- (a pooled trail starts its hold afresh: a match's held time and fair-score count)
	self.heldMs = 0
	self.fairCounted = false
	self.visible = true
	self.alpha = 1
	self.cover = nil
	self.width = self.style.frameW * self.style.scale -- graphic.width / 8 * zoom
	self.x = 0
	self.y = -9999
end

function Trail:height(): number
	return self.sustainLength * PIXELS_PER_MS * self.scrollSpeed * (self.speedScale or 1)
end

function Trail:kill()
	self.alive = false
	self.visible = false
	self.gui.Visible = false
end

local HOLD_COLORS = {
	Color3.fromRGB(194, 75, 153),
	Color3.fromRGB(0, 255, 255),
	Color3.fromRGB(18, 250, 5),
	Color3.fromRGB(249, 57, 63),
}

-- SustainTrail.updateClipping + draw. Body: column dir*2, stretched; cap: column dir*2+1.
function Trail:render(camera: any, downscroll: boolean)
	local gui = self.gui
	gui.Visible = self.alive and self.visible and self.alpha > 0
	if not gui.Visible then
		return
	end
	local hs = self.style
	local zoom = hs.scale
	local graphicH = hs.frameH -- the trail picture's height
	local HOLD_END_OFFSET, HOLD_BOTTOM_CLIP = hs.endOffset, hs.bottomClip
	local H = self:height()
	if H <= 0.1 then
		gui.Visible = false
		return
	end
	local bottomHeight = graphicH * zoom * HOLD_END_OFFSET
	local partHeight = H - bottomHeight
	local capExtra = graphicH * (HOLD_BOTTOM_CLIP - HOLD_END_OFFSET) * zoom
	local w = self.width

	-- top and bottom of each piece inside the trail (y down from the trail's y)
	local bodyTop, bodyBottom, capTop, capBottom
	if downscroll then
		-- flipY: drawn upside down, the cap at the top
		bodyTop = bottomHeight
		bodyBottom = H
		capTop = -capExtra
		capBottom = if partHeight > 0 then bottomHeight else H
		if partHeight <= 0 then
			bodyBottom = bodyTop
		end
	else
		bodyTop = 0
		bodyBottom = if partHeight > 0 then partHeight else 0
		capTop = bodyBottom
		capBottom = H + capExtra
	end
	local capUvTop = if partHeight > 0 then 0 else (bottomHeight - H) / zoom / graphicH

	-- strumlines are on the HUD camera (no scroll), so only the zoom applies
	-- the style's offsets move the drawing (FlxSprite.offset)
	local left = self.x - hs.offsets[1]
	local top = self.y - hs.offsets[2]
	gui.ZIndex = self.zBase
	Sprite.place(
		gui,
		camera,
		left,
		top + math.min(bodyTop, capTop),
		w,
		math.max(bodyBottom, capBottom) - math.min(bodyTop, capTop)
	)
	local boxTop = math.min(bodyTop, capTop)
	local boxH = math.max(bodyBottom, capBottom) - boxTop

	local body, cap = self.body, self.cap
	body.ZIndex = self.zBase
	cap.ZIndex = self.zBase
	body.Visible = bodyBottom - bodyTop > 0.01
	body.Position = UDim2.fromScale(0, (bodyTop - boxTop) / boxH)
	body.Size = UDim2.fromScale(1, (bodyBottom - bodyTop) / boxH)
	cap.Position = UDim2.fromScale(0, (capTop - boxTop) / boxH)
	cap.Size = UDim2.fromScale(1, (capBottom - capTop) / boxH)

	local dir = self.direction
	local data = self.data
	if data then
		local bodyFrame = data.frames[dir * 2 + 1]
		local capFrame = data.frames[dir * 2 + 2]
		local pageId = Assets.imageId(data.pages[bodyFrame.page].key) or ""
		local b = body :: ImageLabel
		local c = cap :: ImageLabel
		b.Image = pageId
		c.Image = Assets.imageId(data.pages[capFrame.page].key) or ""
		-- body: the whole column (Funkin tiles it; it's a flat bar, so stretching looks the same)
		if downscroll then
			b.ImageRectOffset = Vector2.new(bodyFrame.x, bodyFrame.y + bodyFrame.h)
			b.ImageRectSize = Vector2.new(bodyFrame.w, -bodyFrame.h)
		else
			b.ImageRectOffset = Vector2.new(bodyFrame.x, bodyFrame.y)
			b.ImageRectSize = Vector2.new(bodyFrame.w, bodyFrame.h)
		end
		local v0 = math.clamp(capUvTop, 0, HOLD_BOTTOM_CLIP)
		local y0 = capFrame.y + capFrame.h * v0
		local hh = capFrame.h * (HOLD_BOTTOM_CLIP - v0)
		if downscroll then
			c.ImageRectOffset = Vector2.new(capFrame.x, y0 + hh)
			c.ImageRectSize = Vector2.new(capFrame.w, -hh)
		else
			c.ImageRectOffset = Vector2.new(capFrame.x, y0)
			c.ImageRectSize = Vector2.new(capFrame.w, hh)
		end
		b.ImageTransparency = 1 - self.alpha
		c.ImageTransparency = 1 - self.alpha
	else
		body.BackgroundColor3 = HOLD_COLORS[dir + 1]
		cap.BackgroundColor3 = HOLD_COLORS[dir + 1]
		body.BackgroundTransparency = 1 - self.alpha * 0.8
		cap.BackgroundTransparency = 1 - self.alpha * 0.8
	end
end

function Trail:destroy()
	self.gui:Destroy()
end

------------------------------------------------------------------------
-- Strumline
------------------------------------------------------------------------

-- noteData: this side's notes ({ time, data = direction 0-3, length, kind }), sorted by time
-- renderDistanceMs: how far ahead notes are spawned
local function renderDistanceFor(scrollSpeed: number): number
	local dist = GAME_H / PIXELS_PER_MS
	if scrollSpeed < 1 then
		dist /= math.max(scrollSpeed, 0.05)
	end
	return dist
end

function Strumline.new(
	parent: Instance,
	isPlayer: boolean,
	scrollSpeed: number,
	noteData: { any },
	styleId: string?,
	bgParent: Instance?
)
	local self = setmetatable({}, Strumline) :: any
	local style = NoteStyles.get(styleId)
	self.style = style
	self.parent = parent
	self.isPlayer = isPlayer
	self.scrollSpeed = scrollSpeed
	self.noteData = noteData
	self.nextNoteIndex = 1
	self.downscroll = Preferences.downscroll
	self.x = 0
	self.y = 0
	self.alpha = 1
	self.songStart = 0
	self.notes = {} :: { any } -- alive NoteSprites, in spawn order
	self.holdNotes = {} :: { any }
	self.splashes = {} :: { any }
	self.covers = {} :: { any }
	self.heldKeys = { {}, {}, {}, {} } :: { { [any]: boolean } }
	self._notePool = {} :: { any }
	self._trailPool = {} :: { any }
	self._splashPool = {} :: { any }
	self._coverPool = {} :: { any }
	self.showNotesplash = true
	-- note kinds drawn with a note style of their own (NoteKind's noteStyleId): kind -> options
	self.kindStyles = {} :: { [string]: any }
	self._kindSplashPools = {} :: { [any]: { any } }

	self:setScrollSpeed(scrollSpeed)

	-- black see-through background behind the receptors
	local bg = Instance.new("Frame")
	bg.Name = "StrumlineBackground"
	bg.BackgroundColor3 = Color3.new(0, 0, 0)
	bg.BorderSizePixel = 0
	bg.Parent = bgParent or parent
	self.background = bg

	-- the four receptors (StrumlineNote)
	self.strums = {}
	for i = 1, 4 do
		local name = DIR_NAMES[i]
		local st = style.strum
		local s = Sprite.atlas(parent, st.atlas, name, Vector2.new(157, 154))
		s:addByPrefix("static", st.static(i - 1), 24, false)
		s:addByPrefix("press", st.press(i - 1), 24, false)
		s:addByPrefix("confirm", st.confirm(i - 1), 24, false)
		s:addByPrefix("confirm-hold", st.confirm(i - 1), 24, true)
		s.scaleX, s.scaleY = st.scale, st.scale
		s.pixelated = style.pixel
		s:play("static", true)
		s:updateHitbox()
		s.scrollX, s.scrollY = 0, 0
		s.zIndex = Z_STRUMS
		s.direction = i - 1
		-- NoteStyle.applyStrumlineOffsets
		s.relX = (i - 1) * NOTE_SPACING + INITIAL_OFFSET + st.offsets[1]
		s.relY = st.offsets[2]
		s.confirmHoldTimer = -1
		s.onFinish = function(animName: string)
			if isPlayer and animName == "confirm" then
				s.confirmHoldTimer = 0
			end
		end
		self.strums[i] = s
	end
	return self
end

-- NoteSwapEvent (VS Sonic.exe 2.5): the receptors, and the notes already on the way, take another note style
function Strumline:setNoteStyle(styleId: string)
	local style = NoteStyles.get(styleId)
	if not style or style == self.style then
		return
	end
	self.style = style
	-- new receptors where the old ones were
	for i, old in self.strums do
		local st = style.strum
		local s = Sprite.atlas(self.parent, st.atlas, DIR_NAMES[i], Vector2.new(157, 154))
		s:addByPrefix("static", st.static(i - 1), 24, false)
		s:addByPrefix("press", st.press(i - 1), 24, false)
		s:addByPrefix("confirm", st.confirm(i - 1), 24, false)
		s:addByPrefix("confirm-hold", st.confirm(i - 1), 24, true)
		s.scaleX, s.scaleY = st.scale, st.scale
		s.pixelated = style.pixel
		s:play("static", true)
		s:updateHitbox()
		s.scrollX, s.scrollY = 0, 0
		s.zIndex = Z_STRUMS
		s.direction = i - 1
		s.relX = (i - 1) * NOTE_SPACING + INITIAL_OFFSET + st.offsets[1]
		s.relY = st.offsets[2]
		s.x, s.y = self.x + s.relX, self.y + s.relY
		s.confirmHoldTimer = -1
		local isPlayer = self.isPlayer
		s.onFinish = function(animName: string)
			if isPlayer and animName == "confirm" then
				s.confirmHoldTimer = 0
			end
		end
		old:destroy()
		self.strums[i] = s
	end
	-- the pools were made with the old style
	for _, list in { self._notePool, self._splashPool } do
		for _, sp in list do
			sp:destroy()
		end
	end
	self._notePool, self._splashPool = {}, {}
	for _, t in self._trailPool do
		t:destroy()
	end
	self._trailPool = {}
	for _, c in self._coverPool do
		c.sprite:destroy()
	end
	self._coverPool = {}
	-- the notes on the way get the new look
	for i, n in self.notes do
		if n.alive and not n.kindStyle then
			local s = self:_newNoteSprite()
			for _, k in
				{
					"noteData",
					"strumTime",
					"direction",
					"hasBeenHit",
					"hasMissed",
					"handledMiss",
					"mayHit",
					"tooEarly",
					"lowPriority",
					"scoreable",
					"holdNoteSprite",
					"alive",
					"judgement",
				}
			do
				s[k] = n[k]
			end
			s:play(DIR_NAMES[n.direction + 1], true)
			s.paused = style.note.animated ~= true
			s.visible = n.visible
			s.alpha = n.alpha
			s.x = self.x + n.direction * NOTE_SPACING - (s.width - STRUMLINE_SIZE) / 2 - NUDGE
			s.y = n.y
			n:destroy()
			self.notes[i] = s
		end
	end
end

-- The ScrollSpeed song event changes this mid-song; hold trails already on screen follow it
-- (in V-Slice they read their strumline's speed every frame).
function Strumline:setScrollSpeed(scrollSpeed: number)
	self.scrollSpeed = scrollSpeed
	self.renderDistanceMs = renderDistanceFor(scrollSpeed)
	for _, t in self.holdNotes do
		t.scrollSpeed = scrollSpeed
	end
end

-- every note's speed times k (holds already on screen follow it)
function Strumline:setSpeedScale(k: number?)
	self.speedScale = k
	for _, t in self.holdNotes do
		t.speedScale = k
	end
end

-- StrumlineNote.playAnimation: centerOffsets() and centerOrigin() for every animation
local function playStrumAnim(s: any, name: string, force: boolean)
	s:play(name, force)
	s.offsetX = (s.frameWidth - s.width) * 0.5
	s.offsetY = (s.frameHeight - s.height) * 0.5
	s:centerOrigin()
end

function Strumline:getStrum(direction: number)
	return self.strums[direction + 1]
end

function Strumline:playStatic(direction: number)
	local s = self.strums[direction + 1]
	playStrumAnim(s, "static", true)
end

function Strumline:playPress(direction: number)
	local s = self.strums[direction + 1]
	playStrumAnim(s, "press", true)
end

function Strumline:playConfirm(direction: number)
	local s = self.strums[direction + 1]
	playStrumAnim(s, "confirm", true)
	s.confirmHoldTimer = if self.isPlayer then -1 else 0
end

function Strumline:holdConfirm(direction: number)
	local s = self.strums[direction + 1]
	local cur = s:getCurrentAnimation()
	if cur == "confirm-hold" then
		return
	elseif cur == "confirm" then
		if s.finished then
			s.confirmHoldTimer = -1
			playStrumAnim(s, "confirm-hold", false)
		end
	else
		playStrumAnim(s, "confirm", false)
	end
end

function Strumline:isKeyHeld(direction: number): boolean
	return next(self.heldKeys[direction + 1]) ~= nil
end

function Strumline:pressKey(direction: number, key: any)
	self.heldKeys[direction + 1][key] = true
end

function Strumline:releaseKey(direction: number, key: any)
	self.heldKeys[direction + 1][key] = nil
end

function Strumline:releaseAllKeys()
	for i = 1, 4 do
		table.clear(self.heldKeys[i])
	end
end

-- Position of the whole strumline (the receptors follow; the background stays at the top)
function Strumline:setPosition(x: number, y: number)
	-- a pinned line stays where the game's own layout put it (the phone's arrow buttons pin both
	-- ways, Options > Middlescroll pins the player's line across): a song script can't move it
	if self.pinnedX then
		x = self.pinnedX
	end
	if self.pinnedY then
		y = self.pinnedY
	end
	-- notes, holds and covers already on screen keep their lane, so they move with it
	local dx = x - (self.x or 0)
	if dx ~= 0 then
		for _, n in self.notes or {} do
			n.x += dx
		end
		for _, h in self.holdNotes or {} do
			h.x += dx
		end
		for _, c in self.covers or {} do
			c.sprite.x += dx
		end
	end
	self.x, self.y = x, y
	for _, s in self.strums do
		s.x = x + s.relX
		s.y = y + s.relY
	end
end

-- the middle of lane d's receptor on the screen, with every shift a song or the phone layout gives it
function Strumline:laneCenterX(d: number): number
	local st = self.strums[d + 1]
	local x = st.x + st.width / 2
	if self.laneX then
		x += self.laneX[d + 1] - d * NOTE_SPACING
	elseif (self.modScaleX or 1) ~= 1 then
		x += d * NOTE_SPACING * ((self.modScaleX or 1) - 1)
	end
	local o = not self.lockLanes and self.laneOffsets and self.laneOffsets[d]
	if o then
		x += o.x
	end
	return x
end

-- Strumline.fadeInArrows (start of a song): each receptor drops in, one after another
function Strumline:fadeInArrows(clock: any)
	for i, s in self.strums do
		s.y -= 10
		s.alpha = 0
		clock:tweenProps(s, { y = s.y + 10, alpha = 1 }, 1, Clock.Ease.circOut, nil, 0.5 + 0.2 * (i - 1))
	end
end

-- y of a note's time relative to the receptors (GRhythmUtil.getNoteY)
function Strumline:noteY(strumTime: number, songPos: number): number
	-- speedScale: a song script's speed for every note at once (Psych's note.multSpeed on all notes:
	-- Manual Blast's red rings)
	local y = PIXELS_PER_MS * (strumTime - songPos) * self.scrollSpeed * (self.speedScale or 1)
	return if self.downscroll then -y else y
end

------------------------------------------------------------------------
-- spawning and pools
------------------------------------------------------------------------

function Strumline:_newNoteSprite()
	local n = table.remove(self._notePool)
	if n then
		return n
	end
	local ns = self.style.note
	local s = Sprite.atlas(self.parent, ns.atlas, "", Vector2.new(157, 154))
	for i = 1, 4 do
		s:addByPrefix(DIR_NAMES[i], ns.prefix(i - 1), 24, true)
	end
	s.scaleX, s.scaleY = ns.scale, ns.scale
	s.pixelated = self.style.pixel
	s:play("Left", true)
	s:updateHitbox()
	s.scrollX, s.scrollY = 0, 0
	s.zIndex = Z_NOTES
	-- stand-in arrows before upload: a coloured box
	if not s.data then
		local box = s.gui :: TextLabel
		box.Text = ""
		box.BackgroundTransparency = 0
	end
	return s
end

-- A note kind with a note style of its own (NoteKind's noteStyleId), as a mod's note kind script
-- sets it up: opts = { style = note style id, offsetX, offsetY (the note's offset, set by
-- onNoteIncoming), flipY, lowPriority, swapUpDown (the style shows up and down the other way round) }
function Strumline:setKindStyle(kind: string, opts: any)
	opts.styleData = NoteStyles.get(opts.style)
	opts.pool = {}
	-- its pictures are fetched with the song, not the first time one of these notes comes
	local atlas = opts.styleData and opts.styleData.note and opts.styleData.note.atlas
	if type(atlas) == "string" then
		Assets.prefetch("Atlases", atlas)
	end
	self.kindStyles[kind] = opts
end

function Strumline:_newKindSprite(ks: any)
	local n = table.remove(ks.pool)
	if n then
		return n
	end
	local style = ks.styleData
	local ns = style.note
	local s = Sprite.atlas(self.parent, ns.atlas, "", Vector2.new(157, 154))
	for i = 1, 4 do
		local d = i - 1
		if ks.swapUpDown and (d == 1 or d == 2) then
			d = 3 - d
		end
		s:addByPrefix(DIR_NAMES[i], ns.prefix(d), 24, true)
	end
	s.scaleX, s.scaleY = ns.scale, ns.scale
	s.pixelated = style.pixel
	s:play("Left", true)
	s:updateHitbox()
	s.scrollX, s.scrollY = 0, 0
	s.zIndex = Z_NOTES
	s.kindStyle = ks
	if not s.data then
		local box = s.gui :: TextLabel
		box.Text = ""
		box.BackgroundTransparency = 0
	end
	return s
end

function Strumline:buildNote(note: any)
	local ks = note.kind and self.kindStyles[note.kind]
	-- when: a kind that only shows its own look some of the time (Manual Blast's yellow ring, yellow only
	-- while the notes are sped up); otherwise it is drawn as a plain note
	if ks and ks.when and not ks.when() then
		ks = nil
	end
	local s = if ks then self:_newKindSprite(ks) else self:_newNoteSprite()
	local dir = note.data
	s:play(DIR_NAMES[dir + 1], true)
	-- NoteSprite only runs its animation when the style says the note is animated. Otherwise it
	-- stays on the first frame: in most mod sheets the prefix "purple" also catches "purple hold
	-- piece" and "purple hold end", so playing through would flash the hold pieces in place.
	s.paused = (if ks then ks.styleData else self.style).note.animated ~= true
	if not s.data then
		(s.gui :: TextLabel).BackgroundColor3 = HOLD_COLORS[dir + 1]
	end
	s.visible = true
	s.alpha = 1
	s.alive = true
	s.noteData = note
	s.strumTime = note.time
	s.direction = dir
	s.hasBeenHit = false
	s.hasMissed = false
	s.handledMiss = false
	s.mayHit = false
	s.tooEarly = true
	s.lowPriority = false
	s.scoreable = true
	s.holdNoteSprite = nil
	s.multSpeed = nil
	s.hitMult = nil
	if s.optionalFaded then
		-- (a pooled note a song greyed out when it was let pass)
		s.optionalFaded = nil
		s.color = Color3.new(1, 1, 1)
	end
	s.x = self.x + dir * NOTE_SPACING - (s.width - STRUMLINE_SIZE) / 2 - NUDGE
	s.y = -9999
	if ks then
		-- hidden: there but not drawn (Hedge's "Fake Note": the receptor still lights when it's hit)
		if ks.hidden then
			s.alpha = 0
		end
		s.lowPriority = ks.lowPriority == true
		s.scoreable = ks.scoreable ~= false
		-- hitMult: the hit window this many times as wide (Psych's earlyHitMult / lateHitMult)
		s.hitMult = ks.hitMult
		s.offsetX, s.offsetY = ks.offsetX or s.offsetX, ks.offsetY or s.offsetY
		s.flipY = ks.flipY == true
		-- centerX: the note comes down its own lane, centred this far right of the strumline's x
		-- (EXERingMechanic.alignIncomingNotes: ring notes ride the ring receptor in the middle)
		if ks.centerX then
			s.x = self.x + ks.centerX - s.width / 2
		end
	end
	return s
end

function Strumline:buildHoldNote(note: any)
	local t = table.remove(self._trailPool) or newTrail(self.parent, Z_HOLDS, self.style)
	t:setup(note, note.data, self.scrollSpeed)
	t.speedScale = self.speedScale
	t.x = self.x + note.data * NOTE_SPACING + STRUMLINE_SIZE / 2 - t.width / 2
	t.scoreable = true
	return t
end

function Strumline:killNote(n: any)
	if not n.alive then
		return
	end
	n.alive = false
	n.visible = false
	n.gui.Visible = false
	if n.holdNoteSprite then
		n.holdNoteSprite.missedNote = true
		n.holdNoteSprite.visible = false
	end
	local i = table.find(self.notes, n)
	if i then
		table.remove(self.notes, i)
	end
	table.insert(if n.kindStyle then n.kindStyle.pool else self._notePool, n)
end

function Strumline:killHold(t: any)
	t:kill()
	local i = table.find(self.holdNotes, t)
	if i then
		table.remove(self.holdNotes, i)
	end
	table.insert(self._trailPool, t)
end

-- Strumline.hitNote(note, removeNote)
function Strumline:hitNote(n: any, removeNote: boolean?, songPos: number)
	self:playConfirm(n.direction)
	n.hasBeenHit = true
	if removeNote ~= false then
		self:killNote(n)
	else
		n.alpha = 0.5 -- (and desaturated in the original)
	end
	local hold = n.holdNoteSprite
	if hold then
		hold.hitNote = true
		hold.missedNote = false
		hold.sustainLength = math.min(hold.fullSustainLength, (hold.strumTime + hold.fullSustainLength) - songPos)
	end
end

-- notes inside the hit window that haven't been hit
function Strumline:getNotesMayHit(): { any }
	local out = {}
	local blocked = self.blockedLanes
	for _, n in self.notes do
		if n.alive and not n.hasBeenHit and n.mayHit then
			-- blockedLanes[d]: a song script stops a lane's notes being hit (Manual Blast's glitch notes
			-- block the other notes of their lane for a while); notes of the kind it names still can be
			local b = blocked and blocked[n.direction]
			local kind = n.noteData and n.noteData.kind
			-- (Gotta Go's "FakeNote": blockHit, it can never be hit)
			if not (b and kind ~= b) and kind ~= "unoffblock" then
				table.insert(out, n)
			end
		end
	end
	return out
end

------------------------------------------------------------------------
-- splashes and hold covers
------------------------------------------------------------------------

-- Versus: the splashes can come from another note style than the notes
function Strumline:setSplashStyle(styleId: string?)
	if not styleId then
		return
	end
	local style = NoteStyles.get(styleId)
	self.splashStyle = style
	for _, sp in self._splashPool do
		sp:destroy()
	end
	self._splashPool = {}
end

-- styleOverride: a note kind's own splash (HellNote.playNoteSplash builds one from its note style)
function Strumline:playNoteSplash(direction: number, styleOverride: any?)
	local sourceStyle = styleOverride or self.splashStyle or self.style
	if not self.showNotesplash or (sourceStyle.splash :: any).enabled == false then
		return
	end
	local ss = sourceStyle.splash
	local pool = self._splashPool
	if styleOverride then
		pool = self._kindSplashPools[styleOverride] or {}
		self._kindSplashPools[styleOverride] = pool
	end
	local sp = table.remove(pool)
	if not sp then
		sp = Sprite.atlas(self.parent, ss.atlas, "", Vector2.new(1, 1))
		for d = 1, 4 do
			for v, prefix in ss.prefixes[d] do
				sp:addByPrefix("splash" .. DIR_NAMES[d] .. (v - 1), prefix, ss.fps, false)
			end
		end
		sp.scrollX, sp.scrollY = 0, 0
		sp.zIndex = Z_SPLASHES
		sp.alpha = ss.alpha
		sp.scaleX, sp.scaleY = ss.scale, ss.scale
		sp.pixelated = sourceStyle.pixel
		if not sp.data then
			(sp.gui :: TextLabel).Text = ""
		end
		sp.pool = pool
	end
	local variant = math.random(0, #ss.prefixes[direction + 1] - 1)
	local name = "splash" .. DIR_NAMES[direction + 1] .. variant
	sp:play(name, true)
	-- vary the speed a little
	if sp.curAnim then
		sp.curAnim.fps = ss.fps + math.random(-ss.fpsVariance, ss.fpsVariance)
	end
	sp.visible = true
	sp.alive = true
	-- width/height are the first frame's (FlxSprite hitbox); offset centres the animation
	if not sp.sized then
		sp.sized = true
		sp:updateHitbox()
	end
	sp.offsetX, sp.offsetY = sp.width * 0.3, sp.height * 0.3
	sp.x = self.x + direction * NOTE_SPACING + INITIAL_OFFSET + ss.offsets[1] * ss.scale
	sp.y = self.y - INITIAL_OFFSET + ss.offsets[2] * ss.scale
	sp.direction = direction
	sp.onFinish = function()
		sp.alive = false
		sp.visible = false
	end
	table.insert(self.splashes, sp)
end

function Strumline:playNoteHoldCover(hold: any)
	if not self.showNotesplash or (self.style.cover :: any).enabled == false then
		return
	end
	local dir = hold.direction
	local color = COLORS[dir + 1]
	local pool = self._coverPool
	local cover
	for i, c in pool do
		if c.color == color then
			cover = table.remove(pool, i)
			break
		end
	end
	if not cover then
		local cs = self.style.cover
		local s = Sprite.atlas(self.parent, cs.atlas(color), "", Vector2.new(1, 1))
		s:addByPrefix("start", cs.start(color), 24, false)
		s:addByPrefix("hold", cs.hold(color), 24, true)
		s:addByPrefix("end", cs.finish(color), 24, false)
		s.scaleX, s.scaleY = cs.scale, cs.scale
		s.pixelated = self.style.pixel
		s.scrollX, s.scrollY = 0, 0
		s.zIndex = Z_COVERS
		if not s.data then
			(s.gui :: TextLabel).Text = ""
		end
		cover = { sprite = s, color = color }
	end
	local s = cover.sprite
	cover.holdNote = hold
	cover.direction = dir
	cover.alive = true
	hold.cover = cover
	s.visible = true
	s.alpha = 1
	s:play("start", true)
	s.onFinish = function(name: string)
		if name == "start" then
			s:play("hold", true)
		elseif name == "end" then
			self:killCover(cover)
		end
	end
	local cs = self.style.cover
	local w = s.frameWidth * cs.scale -- the hitbox after updateHitbox
	s.x = self.x + dir * NOTE_SPACING + STRUMLINE_SIZE / 2 - w / 2 + cs.offsets[1] * cs.scale - 12
	s.y = self.y + INITIAL_OFFSET + STRUMLINE_SIZE / 2 + cs.offsets[2] * cs.scale - 96
	table.insert(self.covers, cover)
end

function Strumline:killCover(cover: any)
	if not cover.alive then
		return
	end
	cover.alive = false
	cover.sprite.visible = false
	if cover.holdNote and cover.holdNote.cover == cover then
		cover.holdNote.cover = nil
	end
	local i = table.find(self.covers, cover)
	if i then
		table.remove(self.covers, i)
	end
	table.insert(self._coverPool, cover)
end

------------------------------------------------------------------------
-- update
------------------------------------------------------------------------

-- Strumline.updateNotes plus the receptors' own update
function Strumline:update(dt: number, songPos: number)
	-- receptors
	for _, s in self.strums do
		s:update(dt)
		if s.confirmHoldTimer >= 0 then
			s.confirmHoldTimer += dt
			if s.confirmHoldTimer >= CONFIRM_HOLD_TIME then
				s.confirmHoldTimer = -1
				playStrumAnim(s, "static", true)
			end
		end
	end

	-- spawn notes coming into view
	local hitWindowStart = songPos - HIT_WINDOW_MS
	local renderWindowStart = songPos + self.renderDistanceMs
	local data = self.noteData
	local i = self.nextNoteIndex
	while i <= #data do
		local note = data[i]
		if note.time < self.songStart or note.time < hitWindowStart then
			self.nextNoteIndex = i + 1
		elseif note.time > renderWindowStart then
			break
		else
			local n = self:buildNote(note)
			if note.length > 0 then
				n.holdNoteSprite = self:buildHoldNote(note)
				table.insert(self.holdNotes, n.holdNoteSprite)
			end
			table.insert(self.notes, n)
			self.nextNoteIndex = i + 1
		end
		i += 1
	end

	-- move the notes
	for idx = #self.notes, 1, -1 do
		local n = self.notes[idx]
		n:update(dt)
		-- (a song script's own speed for one note: Hedge's glitch, Psych's note.multSpeed)
		n.y = self.y - INITIAL_OFFSET + self:noteY(n.strumTime, songPos) * (n.multSpeed or 1)
		local offscreen = if self.downscroll then n.y > GAME_H else n.y < -n.height
		-- missed notes, and bad/meh hits left on screen, go once they scroll away
		if (n.handledMiss or n.hasBeenHit) and offscreen then
			self:killNote(n)
		end
	end

	-- hold notes
	for idx = #self.holdNotes, 1, -1 do
		local h = self.holdNotes[idx]
		if not h.alive then
			continue
		end
		local dir = h.direction
		if songPos > h.strumTime and h.hitNote and not h.missedNote then
			if self.isPlayer and not self:isKeyHeld(dir) then
				-- let go of the hold early
				self:playStatic(dir)
				h.missedNote = true
				h.visible = true
				h.alpha = 0
			end
		end

		local renderWindowEnd = h.strumTime + h.fullSustainLength + HIT_WINDOW_MS + self.renderDistanceMs / 8
		if h.missedNote and songPos >= renderWindowEnd then
			self:killHold(h)
		elseif h.hitNote and h.sustainLength <= 0 then
			-- finished
			if self.onHoldFinished and not h.missedNote then
				self.onHoldFinished(h)
			end
			if self:isKeyHeld(dir) then
				self:playPress(dir)
			else
				self:playStatic(dir)
			end
			if h.cover and self.isPlayer then
				h.cover.sprite:play("end", true)
			elseif h.cover then
				self:killCover(h.cover)
			end
			self:killHold(h)
		elseif h.missedNote and h.fullSustainLength > h.sustainLength then
			-- dropped before the end: stays clipped where it was let go
			h.visible = true
			local yOffset = (h.fullSustainLength - h.sustainLength) * PIXELS_PER_MS
			if self.downscroll then
				h.y = self.y - INITIAL_OFFSET + self:noteY(h.strumTime, songPos) - h:height() + STRUMLINE_SIZE / 2
			else
				h.y = self.y - INITIAL_OFFSET + self:noteY(h.strumTime, songPos) + yOffset + STRUMLINE_SIZE / 2
			end
			if h.cover then
				self:killCover(h.cover)
			end
		elseif songPos > h.strumTime and h.hitNote then
			-- being held: clip it at the receptor
			self:holdConfirm(dir)
			h.visible = true
			h.sustainLength = math.max(0, (h.strumTime + h.fullSustainLength) - songPos)
			if h.sustainLength <= 10 then
				h.visible = false
			end
			if self.downscroll then
				h.y = self.y - INITIAL_OFFSET - h:height() + STRUMLINE_SIZE / 2
			else
				h.y = self.y - INITIAL_OFFSET + STRUMLINE_SIZE / 2
			end
		else
			h.visible = true
			if self.downscroll then
				h.y = self.y - INITIAL_OFFSET + self:noteY(h.strumTime, songPos) - h:height() + STRUMLINE_SIZE / 2
			else
				h.y = self.y - INITIAL_OFFSET + self:noteY(h.strumTime, songPos) + STRUMLINE_SIZE / 2
			end
		end
	end

	-- a held key shows the pressed receptor
	for d = 0, 3 do
		if self:isKeyHeld(d) and self.strums[d + 1]:getCurrentAnimation() == "static" then
			self:playPress(d)
		end
	end

	for idx = #self.splashes, 1, -1 do
		local sp = self.splashes[idx]
		sp:update(dt)
		if not sp.alive then
			sp.gui.Visible = false
			table.remove(self.splashes, idx)
			table.insert(sp.pool or self._splashPool, sp)
		end
	end
	for idx = #self.covers, 1, -1 do
		local c = self.covers[idx]
		if c then
			c.sprite:update(dt)
		end
	end
end

-- GRhythmUtil.processWindow for one note. Returns (botplayHit, cont).
function Strumline.processWindow(n: any, isControlled: boolean, songPos: number): (boolean, boolean)
	if n.hasMissed or n.hasBeenHit then
		return false, false
	end
	local windowStart = n.strumTime - HIT_WINDOW_MS * (n.hitMult or 1)
	local windowEnd = n.strumTime + HIT_WINDOW_MS * (n.hitMult or 1)
	if songPos > windowEnd then
		n.tooEarly = false
		n.hasMissed = true
		n.mayHit = false
		if n.holdNoteSprite then
			n.holdNoteSprite.missedNote = true
		end
		return false, true
	end
	if not isControlled and songPos >= n.strumTime then
		return true, true
	end
	if n.holdNoteSprite then
		n.holdNoteSprite.missedNote = false
	end
	if songPos >= windowStart then
		n.tooEarly = false
		n.hasMissed = false
		n.mayHit = true
		return false, true
	end
	n.tooEarly = true
	n.mayHit = false
	n.hasMissed = false
	return false, true
end

------------------------------------------------------------------------
-- drawing
------------------------------------------------------------------------

function Strumline:render(camera: any)
	-- laneOffsets (a song script's per-lane shift, e.g. Fiddle Riddle's scrambled receptors):
	-- the receptor, its notes, holds and hold covers move with it; splashes stay put
	-- (lockLanes: the phone's arrow buttons, whose places no song moves)
	local offs = if self.lockLanes then nil else self.laneOffsets
	-- modScaleX / modScaleY (a song script's strumlineScale, e.g. Overhead's Pico mix): receptors and
	-- notes grow or shrink around their middles, and the lanes spread with the width
	local msx, msy = self.modScaleX or 1, self.modScaleY or 1
	local modScaled = msx ~= 1 or msy ~= 1
	-- background (Options > Strumline Background): only behind your own receptors, never the
	-- opponent's; as wide as your lanes really are (4 as usual, wider when a song adds a key, like
	-- Triple Trouble's ring in the middle, or spreads the lanes) plus the same padding either side,
	-- the full screen tall, pinned to the top
	local laneX = self.laneX
	local bgAlpha = if self.isPlayer then Preferences.strumlineBackgroundOpacity / 100 * self.alpha else 0
	local bg = self.background
	bg.Visible = bgAlpha > 0
	if bg.Visible then
		local left, right = math.huge, -math.huge
		for d = 0, #self.strums - 1 do
			local o = offs and offs[d]
			local lx = self.x + (if laneX then laneX[d + 1] else d * NOTE_SPACING * msx) + (if o then o.x else 0)
			left = math.min(left, lx)
			right = math.max(right, lx + NOTE_SPACING * msx)
		end
		-- keys a song adds outside the four lanes (extraKeys: sprites with x and width)
		for _, k in self.extraKeys or {} do
			if k.x and k.width and k.visible ~= false then
				left = math.min(left, k.x)
				right = math.max(right, k.x + k.width)
			end
		end
		bg.BackgroundTransparency = 1 - bgAlpha
		bg.ZIndex = Z_BACKGROUND
		Sprite.place(bg, camera, left - BACKGROUND_PAD, 0, right - left + BACKGROUND_PAD * 2, GAME_H)
	end
	local function shifted(obj: any, dir: number?, draw: () -> (), scaleIt: boolean?)
		local o = offs and dir and offs[dir]
		local ox, oy = 0, 0
		if o then
			ox, oy = o.x, o.y
		end
		if laneX and dir then
			-- laneX (the phone's arrow buttons): each lane stands at its own place
			ox += laneX[dir + 1] - dir * NOTE_SPACING
		elseif modScaled and dir then
			ox += dir * NOTE_SPACING * (msx - 1)
		end
		local sx0, sy0 = obj.scaleX, obj.scaleY
		-- a note can be drawn at another size than the receptors (modNoteScale)
		local kx, ky = msx, msy
		if scaleIt == "note" and self.modNoteScale then
			kx, ky = self.modNoteScale, self.modNoteScale
		end
		local doScale = (modScaled or (scaleIt == "note" and self.modNoteScale ~= nil)) and scaleIt and sx0 ~= nil
		if doScale then
			obj.scaleX, obj.scaleY = sx0 * kx, sy0 * ky
		end
		-- a lane's own alpha and angle (Psych's strum.alpha / strum.angle, which its notes copy)
		local a0, ang0 = obj.alpha, obj.angle
		if o and o.alpha then
			obj.alpha = (a0 or 1) * o.alpha
		end
		if o and o.angle and scaleIt then
			obj.angle = (ang0 or 0) + o.angle
		end
		obj.x += ox
		obj.y += oy
		draw()
		obj.x -= ox
		obj.y -= oy
		obj.alpha, obj.angle = a0, ang0
		if doScale then
			obj.scaleX, obj.scaleY = sx0, sy0
		end
	end
	-- strumTint / noteTint: a song script's colour over the receptors / the notes (FlxSprite.color;
	-- green exe's "Bad Apple" event turns them black)
	local strumTint, noteTint = self.strumTint, self.noteTint
	for i, s in self.strums do
		local a, col = s.alpha, s.color
		s.alpha = a * self.alpha
		if strumTint then
			s.color = strumTint
		end
		shifted(s, i - 1, function()
			s:render(camera)
		end, true)
		s.alpha, s.color = a, col
	end
	-- miniMode (the opponent's small receptors with the phone's arrow buttons, Strumline.enterMiniMode):
	-- only the receptors show, not the notes, holds, splashes or covers
	local mini = self.miniMode == true
	for _, h in self.holdNotes do
		if mini then
			h.gui.Visible = false
			continue
		end
		local a = h.alpha
		-- (a Psych mod's style draws its holds 60% see-through)
		h.alpha = a * self.alpha * ((h.style and h.style.alpha) or 1) * (self.notesAlpha or 1)
		shifted(h, h.direction, function()
			h:render(camera, self.downscroll)
		end)
		h.alpha = a
	end
	local partsAlpha = if mini then 0 else self.alpha
	-- notesAlpha: a song script's alpha on the notes and holds alone (Yourself hides the opponent's notes
	-- while its receptors show)
	for _, n in self.notes do
		local a = n.alpha
		n.alpha = a * partsAlpha * (self.notesAlpha or 1)
		if noteTint or n.gexeTinted then
			n.color = noteTint or Color3.new(1, 1, 1)
			n.gexeTinted = noteTint ~= nil
		end
		n.visible = n.alive and n.y > -GAME_H and n.y < GAME_H * 2
		local own = n.kindStyle and n.kindStyle.centerX
		shifted(n, if own then nil else n.direction, function()
			n:render(camera)
		end, "note")
		n.alpha = a
	end
	-- FlxSpriteGroup.alpha: the strumline's alpha reaches its splashes and hold covers too
	for _, sp in self.splashes do
		local a = sp.alpha
		sp.alpha = a * partsAlpha
		-- splashesFollowLanes: the splash moves with its lane's shift too (EXERingMechanic tracks them)
		shifted(sp, if self.splashesFollowLanes then sp.direction else nil, function()
			sp:render(camera)
		end)
		sp.alpha = a
	end
	for _, c in self.covers do
		local a = c.sprite.alpha
		c.sprite.alpha = a * partsAlpha
		shifted(c.sprite, c.direction, function()
			c.sprite:render(camera)
		end)
		c.sprite.alpha = a
	end
	-- pooled pieces stay hidden
	for _, n in self._notePool do
		n.gui.Visible = false
	end
	for _, sp in self._splashPool do
		sp.gui.Visible = false
	end
	for _, pool in self._kindSplashPools do
		for _, sp in pool do
			sp.gui.Visible = false
		end
	end
	for _, ks in self.kindStyles do
		for _, n in ks.pool do
			n.gui.Visible = false
		end
	end
	for _, c in self._coverPool do
		c.sprite.gui.Visible = false
	end
end

-- Clears every note on screen (restarting the song)
function Strumline:clean()
	for idx = #self.notes, 1, -1 do
		self:killNote(self.notes[idx])
	end
	for idx = #self.holdNotes, 1, -1 do
		self:killHold(self.holdNotes[idx])
	end
	for idx = #self.covers, 1, -1 do
		self:killCover(self.covers[idx])
	end
	for _, sp in self.splashes do
		sp.alive = false
	end
	self.nextNoteIndex = 1
	self:releaseAllKeys()
	for d = 0, 3 do
		self:playStatic(d)
	end
end

function Strumline:destroy()
	self.background:Destroy()
	for _, s in self.strums do
		s:destroy()
	end
	for _, list in { self.notes, self._notePool, self.splashes, self._splashPool } do
		for _, s in list do
			s:destroy()
		end
	end
	for _, ks in self.kindStyles do
		for _, s in ks.pool do
			s:destroy()
		end
	end
	for _, pool in self._kindSplashPools do
		for _, s in pool do
			s:destroy()
		end
	end
	for _, list in { self.holdNotes, self._trailPool } do
		for _, t in list do
			t:destroy()
		end
	end
	for _, list in { self.covers, self._coverPool } do
		for _, c in list do
			c.sprite:destroy()
		end
	end
end

return Strumline
