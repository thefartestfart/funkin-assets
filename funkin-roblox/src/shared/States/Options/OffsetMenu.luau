--!strict
-- OffsetMenu: the LAG ADJUSTMENT page (funkin.ui.options.OffsetMenu).
--
--   Offset (Global)      Left/Right changes the offset in ms (-1500 to 1500)
--   Reset Offset         back to 0
--   Offset Calibration   tap any key to the beat; after 30 taps the average
--                        becomes the new offset
--
--   Test                 notes come down a strumline in time with the music;
--                        each hit says how early or late it was, and the average
--
-- The page slides in from the top over the offsetsLoop music. During
-- calibration the drums fade in, arrows rise toward the receptor in the middle
-- and the offset found so far is shown at the bottom.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local Strumline =
	require((Funkin.States:FindFirstChild("Play") :: Instance):FindFirstChild("Strumline") :: ModuleScript)
local Audio = require(Engine.Audio)
local Camera = require(Engine.Camera)
local Canvas = require(Engine.Canvas)
local Config = require(Funkin.Config)
local Controls = require(Engine.Controls)
local Preferences = require(Engine.Preferences)
local Sprite = require(Engine.Sprite)

local MenuList = require(script.Parent.MenuList)
local Page = require(script.Parent.Page)
local PreferencesMenu = require(script.Parent.PreferencesMenu)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local BPM = 100
local MS_PER_BEAT = 60000 / BPM
local PIXELS_PER_MS = 0.45 -- Constants.PIXELS_PER_MS
local STRUMLINE_Y_OFFSET = 24 -- Constants.STRUMLINE_Y_OFFSET
local STRUM_HEIGHT = 110 -- a receptor's height (157 x 0.7)
-- the strumline group is 4 receptors wide plus its background's padding on each side
local STRUMLINE_WIDTH = 4 * Strumline.NOTE_SPACING + 2 * 16
local NOTE_DIRECTION: { [string]: number } = { NOTE_LEFT = 0, NOTE_DOWN = 1, NOTE_UP = 2, NOTE_RIGHT = 3 }

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- FlxEase.cubeInOut
local function cubeInOut(t: number): number
	if t <= 0.5 then
		return 4 * t * t * t
	end
	t -= 1
	return 1 + 4 * t * t * t
end

local function makeText(parent: Instance, zIndex: number): (TextLabel, UIStroke)
	-- FlxText: VCR font 32, centred, black outline 4
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.AutomaticSize = Enum.AutomaticSize.XY
	t.Size = UDim2.fromScale(0, 0)
	t.AnchorPoint = Vector2.new(0.5, 0)
	t.Font = Config.WATERMARK_FONT
	t.TextSize = 32
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextXAlignment = Enum.TextXAlignment.Center
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.ZIndex = zIndex
	t.Text = ""
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Thickness = 4
	stroke.Parent = t
	t.Parent = parent
	return t, stroke
end

local OffsetMenu = {}
OffsetMenu.__index = OffsetMenu

function OffsetMenu.new(state)
	local self = setmetatable({}, OffsetMenu)
	Page.init(self, state, "OffsetsPage")
	self.camera = Camera.new()
	self.items = MenuList.new(state.clock)
	self.arrows = {} :: { { sprite: any, beat: number } }

	self.calibrating = false
	self.appliedOffsetLerp = 0
	self.savedOffset = 0
	self.tempOffset = 0
	self.lerped = 0
	self.shouldOffset = 0
	self.offsetLerp = 0
	self.scaleModifier = 1
	self.arrowBeat = 0
	self.gotMad = false
	self.differences = {} :: { number }
	self.offsetLerpTime = 0
	self.lastOffset = 0
	self.lastBeat = 0
	self.lastTime = 0
	self.lastDirection = 0
	-- the page's own Conductor at 100 bpm
	self.songPosition = 0

	-- blackRect: 50 px bigger than the screen, centred
	local black = Instance.new("Frame")
	black.Name = "BlackRect"
	black.BorderSizePixel = 0
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BackgroundTransparency = 1
	black.Position = UDim2.fromScale(-25 / GAME_W, -25 / GAME_H)
	black.Size = UDim2.fromScale((GAME_W + 50) / GAME_W, (GAME_H + 50) / GAME_H)
	black.ZIndex = 1
	black.Parent = self.frame
	self.blackRect = black

	-- receptor: grows from nothing in the middle of the screen
	local receptor = Sprite.image(self.frame, "latencyReceptor", Color3.fromRGB(120, 120, 120), Vector2.new(157, 161))
	receptor.alpha = 0
	receptor.scaleX, receptor.scaleY = 0, 0
	receptor:centerOrigin()
	receptor:updateHitbox()
	receptor.zIndex = 2
	self.receptor = receptor

	self.jumpInText, self.jumpInStroke = makeText(self.frame, 3)
	self.jumpInY = 150
	self.countText, self.countStroke = makeText(self.frame, 4)
	self.countY = 600

	-- testStrumline: the player's strumline from gameplay, centred, hidden until Test
	local testStrumline = Strumline.new(self.frame, true, 1, {})
	testStrumline:setPosition(GAME_W / 2 - STRUMLINE_WIDTH / 2, GAME_H / 2)
	testStrumline.alpha = 0
	self.testStrumline = testStrumline

	-- Offset (Global): -1500 to 1500, step 1
	local offsetItem = PreferencesMenu.NumberItem.new(
		self.frame,
		0,
		30,
		"Offset (Global)",
		Preferences.globalOffset,
		-1500,
		1500,
		1,
		2,
		function(value)
			Preferences.globalOffset = math.floor(value)
		end,
		nil
	)
	self.items:addItem(offsetItem)
	self.offsetItem = offsetItem

	self:createButtonItem("Reset Offset", function()
		Preferences.globalOffset = 0
		offsetItem.currentValue = Preferences.globalOffset
	end)
	self:createButtonItem("Offset Calibration", function()
		self.testStrumline.alpha = 0
		self:resetTestStrumline()
		if state:currentPage() ~= self then
			return
		end
		self.jumpInText.Text = "Press any key to the beat!"
		self.jumpInY = 100
		self.countText.Text = "Current Offset: 0ms"
		self.calibrating = true
		MenuList.pauseInput = true
		local drums = state.drumsBG
		drums:pause()
		drums:setTime(Audio.musicTime())
		drums:play()
		drums:fade(1, 0, 1)
		self.canExit = false
		self.differences = {}
		self.offsetLerp = 0
		self.savedOffset = Preferences.globalOffset
		-- the offset is set to 0 so the player can recalibrate
		Preferences.globalOffset = 0
		self.shouldOffset = 1
		self.tempOffset = 0
		self.appliedOffsetLerp = 0
		self.arrowBeat = math.floor(self:currentBeatTime()) + 4
		self.gotMad = false
	end)
	self:createButtonItem("Test", function()
		-- a new test; the offset isn't reset, so you test the one you have
		if state:currentPage() ~= self then
			return
		end
		self.shouldOffset = 1
		self:resetTestStrumline()
		local drums = state.drumsBG
		drums:pause()
		drums:setTime(Audio.musicTime())
		drums:play()
		self:conductorUpdate(Audio.musicTime(), true)

		local floored = math.floor(self:currentBeatTime())
		self.arrowBeat = floored - (floored % 4) + 4
		self.lastDirection = 0
		local diffBeats = math.floor(self.arrowBeat - self:currentBeatTime())
		if diffBeats < 4 then
			self.arrowBeat += (self.arrowBeat % 4) + 4 -- at least 4 beats before the first note
		end

		self.jumpInText.Text = "Hit the notes as they come in!"
		MenuList.pauseInput = true
		drums:fade(1, 0, 1)
		self.canExit = false
		self.differences = {}
		self.jumpInY = 350

		local line = self.testStrumline
		line.downscroll = Preferences.downscroll
		if Preferences.downscroll then
			line:setPosition(line.x, GAME_H - (STRUM_HEIGHT + 45) - STRUMLINE_Y_OFFSET)
			self.jumpInY = GAME_H - 425
		else
			line:setPosition(line.x, STRUM_HEIGHT / 2 - STRUMLINE_Y_OFFSET)
		end
		Controls.clearNoteEvents()
	end)
	return self
end

-- testStrumline.clean(), noteData = [], nextNoteIndex = 0
function OffsetMenu:resetTestStrumline()
	local line = self.testStrumline
	line:clean()
	line.noteData = {}
	line.nextNoteIndex = 1
end

function OffsetMenu:createButtonItem(name: string, callback: () -> ())
	local items = self.items
	return items:createItem(self.frame, 0, 120 * #items.items + 30, name, "bold", callback)
end

-- Conductor.currentBeatTime at BPM 100
function OffsetMenu:currentBeatTime(): number
	return self.songPosition / MS_PER_BEAT
end

-- Conductor.update(songPos, applyOffsets): the global offset counts unless told not to
function OffsetMenu:conductorUpdate(songPos: number, applyOffsets: boolean)
	self.songPosition = songPos + (if applyOffsets then Preferences.globalOffset else 0)
end

function OffsetMenu:createArrow(beat: number)
	local arrow = Sprite.image(self.frame, "latencyArrow", Color3.fromRGB(200, 200, 200), Vector2.new(163, 162))
	arrow.x, arrow.y = GAME_W / 2, GAME_H + arrow.height -- below the screen
	arrow:updateHitbox()
	arrow.zIndex = 20
	table.insert(self.arrows, { sprite = arrow, beat = beat })
end

-- the arrow with the lowest beat (the original's "closest", which always picks the earliest)
function OffsetMenu:getClosestArrowAtBeat(beat: number)
	local closest = nil
	local closestDiff = 1000000
	for _, arrow in self.arrows do
		local diff = arrow.beat - beat
		if diff < closestDiff then
			closestDiff = diff
			closest = arrow
		end
	end
	return closest
end

function OffsetMenu:removeArrow(arrow)
	local i = table.find(self.arrows, arrow)
	if i then
		table.remove(self.arrows, i)
	end
	arrow.sprite:destroy()
end

function OffsetMenu:exitCalibration(cancel: boolean)
	self.shouldOffset = -1
	self.tempOffset = 0
	if cancel then
		if self.calibrating then
			Preferences.globalOffset = self.savedOffset
		end
		Audio.playOnce("cancelMenu")
	else
		Audio.playOnce("confirmMenu")
	end
	self.offsetItem.currentValue = Preferences.globalOffset
	self.state.drumsBG:fade(1, nil, 0)
end

function OffsetMenu:getAverage(): number
	local d = self.differences
	if #d == 0 then
		return 0
	end
	local sum = 0
	for _, v in d do
		sum += v
	end
	return sum / #d
end

function OffsetMenu:getConsistency(): number
	local d = self.differences
	if #d == 0 then
		return 0
	end
	local avg = self:getAverage()
	local variance = 0
	for _, v in d do
		variance += (v - avg) ^ 2
	end
	return math.sqrt(variance / #d)
end

function OffsetMenu:addDifference(ms: number)
	table.insert(self.differences, ms)
	if #self.differences % 4 == 0 and self.calibrating then
		local avg = self:getAverage()
		self.tempOffset = if avg < 0 then math.ceil(avg) else math.floor(avg) -- Std.int
		self.lastOffset = self.appliedOffsetLerp
		self.offsetLerpTime = 0
	end
end

function OffsetMenu:update(dt: number)
	self.items:update(dt)
	if self.enabled then
		Page.updateEnabled(self)
	end
	if self.state:currentPage() ~= self then
		return -- just left the page
	end

	local musicTime = Audio.musicTime()
	self:conductorUpdate(self.songPosition + dt * 1000, false)
	local b = self:currentBeatTime()

	-- the music looped: move the arrows back with it
	if musicTime < self.lastTime then
		self:conductorUpdate(musicTime, not self.calibrating)
		b = self:currentBeatTime()
		local lastArrowBeat = 0
		for _, arrow in self.arrows do
			local beatDiff = arrow.beat - self.lastBeat
			arrow.beat = b + beatDiff
			lastArrowBeat = arrow.beat
		end
		self.arrowBeat = if self.calibrating then lastArrowBeat else 4
		self:resetTestStrumline()
		self.lastTime = musicTime
		return
	end
	self.lastBeat = b

	-- keep the page's clock and the drums in time with the music
	local drums = self.state.drumsBG
	local diff = math.abs((musicTime + Preferences.globalOffset) - self.songPosition)
	local drumsTime = drums:getTime()
	local diffBg = if drumsTime then math.abs(musicTime - drumsTime) else 0
	if diff > 50 or diffBg > 50 then
		self:conductorUpdate(musicTime, true)
		if drumsTime then
			drums:pause()
			drums:setTime(musicTime)
			drums:play()
		end
		b = self:currentBeatTime()
		self.lastBeat = b
	end
	self.lastTime = musicTime

	if Controls.justPressed("BACK") and self.shouldOffset == 1 then
		self:exitCalibration(true)
		return
	end

	if self.shouldOffset == 1 and self.calibrating then
		self:updateCalibration(dt, b)
	elseif self.shouldOffset == 1 then
		-- testing: hit the notes on the strumline
		self:processInputQueue()
		while b >= self.arrowBeat - 2 and b < 124 do
			self.arrowBeat += 1
			local line = self.testStrumline
			table.insert(line.noteData, { time = self.arrowBeat * MS_PER_BEAT, data = self.lastDirection, length = 0 })
			-- a jump (two notes) every 8 beats, to show where the bar starts
			if math.floor(self.arrowBeat % 8) == 0 then
				table.insert(line.noteData, { time = self.arrowBeat * MS_PER_BEAT, data = 2, length = 0 })
			end
			self.lastDirection = (self.lastDirection + 1) % 4
		end
		if b >= 124 and self.lastDirection ~= 0 then
			self.lastDirection = 0 -- start again from left when the music loops
		end
	else
		-- fade out what's left of the arrows
		for i = #self.arrows, 1, -1 do
			local arrow = self.arrows[i]
			arrow.sprite.alpha -= dt * 5
			if arrow.sprite.alpha <= 0 then
				self:removeArrow(arrow)
			end
		end
	end

	self:updateLayout(dt)
end

-- hitNote: how early or late the hit was, and the average so far
function OffsetMenu:hitNote(n: any, eventTime: number)
	-- the time between the key press and this frame is counted back, so the hit is timed when the key went down
	local latencyMs = (os.clock() - eventTime) * 1000
	local raw = n.strumTime - self.songPosition + latencyMs
	local noteDiff = if raw < 0 then math.ceil(raw) else math.floor(raw) -- Std.int
	self:addDifference(noteDiff)
	local text
	if noteDiff == 0 then
		text = "Perfect!\n"
		self.testStrumline:playNoteSplash(n.direction)
	elseif noteDiff > 0 then
		text = "Early!\n" .. noteDiff .. "ms"
	else
		text = "Late!\n" .. noteDiff .. "ms"
	end
	local avg = self:getAverage()
	avg = if avg < 0 then math.ceil(avg) else math.floor(avg)
	self.jumpInText.Text = text .. "\nAvg: " .. avg .. "ms"
	self.testStrumline:hitNote(n, true, self.songPosition)
end

-- processInputQueue: the note keys pressed and let go since the last frame
function OffsetMenu:processInputQueue()
	local events = Controls.takeNoteEvents()
	if #events == 0 or self.shouldOffset ~= 1 then
		return
	end
	local line = self.testStrumline
	local byDirection = { {}, {}, {}, {} }
	for _, n in line:getNotesMayHit() do
		table.insert(byDirection[n.direction + 1], n)
	end
	for _, ev in events do
		local dir = NOTE_DIRECTION[ev.action]
		if dir == nil then
			continue
		end
		if ev.down then
			line:pressKey(dir, ev.key)
			local list = byDirection[dir + 1]
			if #list == 0 then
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
				self:hitNote(target, ev.time)
				table.remove(list, table.find(list, target) :: number)
				line:playConfirm(dir)
			end
		else
			line:playStatic(dir)
			line:releaseKey(dir, ev.key)
		end
	end
end

function OffsetMenu:updateCalibration(dt: number, b: number)
	if self.offsetLerpTime < 1 then
		self.offsetLerpTime += dt * 2
	else
		self.offsetLerpTime = 1
	end
	self.appliedOffsetLerp = lerp(self.lastOffset, self.tempOffset, self.offsetLerpTime)
	local shown = if self.appliedOffsetLerp < 0
		then math.ceil(self.appliedOffsetLerp)
		else math.floor(self.appliedOffsetLerp)
	self.countText.Text = "Current Offset: " .. shown .. "ms"

	local receptor = self.receptor
	local toRemove = {}
	local lastArrowBeat = 0
	for _, arrow in self.arrows do
		local ms = arrow.beat * MS_PER_BEAT
		-- GRhythmUtil.getNoteY(ms - offset, 2, false): below the receptor until it's due
		local offset = PIXELS_PER_MS * (self.songPosition - (ms - self.appliedOffsetLerp)) * 2 * -1
		local s = arrow.sprite
		s.y = receptor.y + offset - s.height / 2
		s.x = receptor.x - s.width / 2
		if (ms - self.appliedOffsetLerp) - self.songPosition < -180 then
			s.alpha -= dt * 5
		end
		if arrow.beat == lastArrowBeat or s.alpha <= 0 or #self.differences < 8 then
			table.insert(toRemove, arrow)
		else
			lastArrowBeat = arrow.beat
		end
	end
	for _, arrow in toRemove do
		self:removeArrow(arrow)
	end

	while b >= self.arrowBeat - 1 do
		self.arrowBeat = (self.arrowBeat - (self.arrowBeat % 2)) + 2
		if #self.differences >= 8 then
			self:createArrow(self.arrowBeat)
		end
	end

	if Controls.anyKeyJustPressed() or Controls.justPressed("TAP") then
		local arrow = self:getClosestArrowAtBeat(b)
		local closestBeat = math.floor(b + 0.5)
		local ms = (closestBeat - b) * MS_PER_BEAT
		if arrow then
			local timeDiff = (arrow.beat - b) * MS_PER_BEAT
			if math.abs(timeDiff - self.tempOffset) <= 80 then
				self:removeArrow(arrow)
			end
		end

		local consistency = self:getConsistency()
		if consistency > 40 and #self.differences > 8 then
			self.jumpInText.Text = "Try to be a little more consistent with your timing!"
			self.differences = {}
			self.tempOffset = 0
			self.appliedOffsetLerp = 0
			self.gotMad = true
			return
		end

		self:addDifference(ms)
		local actualMs = ms - self.tempOffset
		if #self.differences >= 30 then
			self.jumpInText.Text = "Calibration complete!"
			Preferences.globalOffset = self.tempOffset
			self:exitCalibration(false)
			return
		end

		local text = self.jumpInText.Text
		if not self.gotMad then
			text = if math.abs(actualMs) < 45 then "Great job" else "Nice job"
			if #self.differences < 8 then
				text ..= ", keep going!"
			else
				text ..= "!"
			end
		end
		self.jumpInText.Text = text .. "\n" .. #self.differences .. "/30"
		self.gotMad = false
		self.scaleModifier = 0.75
	end
end

function OffsetMenu:updateLayout(dt: number)
	if self.lerped < 1 then
		self.lerped += dt / 2
	elseif self.lerped > 1 then
		self.lerped = 1
	end
	if self.shouldOffset == 1 then
		self.offsetLerp = math.min(1, self.offsetLerp + dt / 2)
	elseif self.shouldOffset == -1 then
		self.offsetLerp -= dt / 3
		if self.offsetLerp <= 0 then
			-- out of the calibration
			self.canExit = true
			self.calibrating = false
			MenuList.pauseInput = false
			self.offsetLerp = 0
			self.shouldOffset = 0
		end
	end

	local slide = cubeInOut(math.min(self.lerped, 1))
	local off = cubeInOut(math.clamp(self.offsetLerp, 0, 1))
	self.blackRect.BackgroundTransparency = 1 - lerp(0, 0.5, slide)
	local yLerp = lerp(-480, 100, slide)
	local xLerp = lerp(0, GAME_W, off)

	local receptor = self.receptor
	-- recW/recH are 0 (the hitbox was set while the scale was 0), so it sits at the middle
	receptor.x = GAME_W / 2 - receptor.width / 2
	receptor.y = GAME_H / 2 - receptor.height / 2
	self.jumpInText.TextTransparency = 1 - lerp(0, 1, off)
	self.jumpInText.Position = UDim2.fromScale(0.5, self.jumpInY / GAME_H)
	self.countText.Position = UDim2.fromScale(0.5, self.countY / GAME_H)
	if self.calibrating then
		receptor.alpha = lerp(0, 1, off)
		self.countText.TextTransparency = 1 - lerp(0, 1, off)
	else
		self.testStrumline.alpha = lerp(0, 1, off)
	end
	self.jumpInStroke.Transparency = self.jumpInText.TextTransparency
	self.countStroke.Transparency = self.countText.TextTransparency

	if self.scaleModifier < 1 then
		self.scaleModifier = math.min(1, self.scaleModifier + dt / 2)
	end
	receptor.scaleX = lerp(0, 1, off) * self.scaleModifier
	receptor.scaleY = receptor.scaleX

	-- the strumline's notes: move them, and mark the ones that went past (GRhythmUtil.processWindow)
	local line = self.testStrumline
	line:update(dt, self.songPosition)
	for _, n in line.notes do
		Strumline.processWindow(n, true, self.songPosition)
		if n.hasMissed then
			n.handledMiss = true -- nothing else happens to a missed note here; it scrolls away
		end
	end

	for ind, item in self.items.items do
		local y = yLerp + (120 * (ind - 1) + 30)
		if item.lefthandText then
			local lw = item.lefthandText:getWidth()
			item.lefthandText.x = xLerp + GAME_W / 2 - (lw + item.label:getWidth() + 20) / 2
			item.lefthandText.y = y
			item.x = item.lefthandText.x + lw + 20
		else
			item.x = xLerp + GAME_W / 2 - item.label:getWidth() / 2
		end
		item.y = y
	end
end

function OffsetMenu:exit()
	Page.exit(self)
end

function OffsetMenu:render()
	local cam = self.camera
	self.receptor:render(cam)
	self.testStrumline:render(cam)
	local lefthand = self.offsetItem.lefthandText
	lefthand.alpha = self.offsetItem.alpha
	lefthand:render(cam)
	self.items:render(cam)
	for _, arrow in self.arrows do
		arrow.sprite:render(cam)
	end
end

function OffsetMenu:destroy()
	MenuList.pauseInput = false
	for i = #self.arrows, 1, -1 do
		self:removeArrow(self.arrows[i])
	end
	self.receptor:destroy()
	self.testStrumline:destroy()
	self.items:destroy()
end

return OffsetMenu
