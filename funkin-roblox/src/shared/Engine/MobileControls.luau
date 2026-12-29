--!strict
-- MobileControls: playing and getting around by touch, after the official mobile release
-- (funkin.mobile.ui.FunkinHitbox and the menus' touch handling).
--
-- In a song the whole screen is four tall lanes, left to right: left, down, up, right. A finger
-- anywhere in a lane holds that arrow, several fingers play chords, a finger that slides into the
-- next lane moves to that arrow, and a lane lights up in its note's colour while it's held. The
-- light stays off the arrows themselves. The pause button sits in the corner away from the arrows.
--
-- In the menus you tap the thing you want: a menu item, a song, a week, a character, an option.
-- A screen tells this module where its items are each frame (setTargets); a tap on one runs it.
-- A swipe scrolls the list (up and down) or changes the choice (left and right). A screen with no
-- items to tap (the title, the results, the game over) takes a tap anywhere as "accept". The back
-- button sits in the bottom right corner. Only on a touch screen.

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Canvas = require(script.Parent.Canvas)
local Controls = require(script.Parent.Controls)
local Preferences = require(script.Parent.Preferences)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local NOTE_ACTIONS = { "NOTE_LEFT", "NOTE_DOWN", "NOTE_UP", "NOTE_RIGHT" }
-- FunkinHitbox's hint colours
local HINT_COLORS = {
	Color3.fromRGB(195, 75, 154),
	Color3.fromRGB(0, 255, 255),
	Color3.fromRGB(18, 251, 6),
	Color3.fromRGB(249, 57, 63),
}
local PRESSED_ALPHA = 0.35
local EDGE_ALPHA = 0.12 -- the thin lane edges, always there so you can see where the lanes are
local SWIPE_STEP = 64 -- game pixels of finger travel per menu step
local TAP_MOVE = 24
local TAP_TIME = 0.5
local BUTTON_SIZE = 96

export type Target = {
	x: number,
	y: number,
	w: number,
	h: number,
	onTap: () -> (),
}

local MobileControls = {}

local state: any = nil

-- the top bar's height (the screen's (0, 0) sits below it)
local function guiInset(): Vector2
	local ok, v = pcall(function()
		return GuiService:GetGuiInset()
	end)
	return if ok and typeof(v) == "Vector2" then v else Vector2.new(0, 0)
end

local function isTouchDevice(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end
MobileControls.isTouchDevice = isTouchDevice

-- a touch's place on the 1280 x 720 game screen
local function toGame(pos: Vector2): Vector2?
	local screen = state and state.screen
	if not screen then
		return nil
	end
	-- a touch's Position and the screen's AbsolutePosition both leave out Roblox's top bar, so they
	-- are compared as they are (adding the top bar's height put every touch that much lower)
	local p = Vector2.new(pos.X, pos.Y)
	local ap, as = screen.AbsolutePosition, screen.AbsoluteSize
	if typeof(as) ~= "Vector2" or typeof(ap) ~= "Vector2" or as.X <= 0 or as.Y <= 0 then
		return p -- (no size yet: the screen is taken as the game screen itself)
	end
	return Vector2.new((p.X - ap.X) / as.X * GAME_W, (p.Y - ap.Y) / as.Y * GAME_H)
end

-- the phone's arrow buttons are on (Options > Mobile Arrow Controls, on a touch screen)
local function arrowMode(): boolean
	return state ~= nil and Preferences.mobileControls == "arrows"
end
MobileControls.isArrowMode = arrowMode

-- the lane under a point: the screen split in four from left to right; with the arrow buttons, the
-- nearest arrow (each arrow's button is its whole column, so no tap falls between buttons)
local function laneAt(p: Vector2): number?
	if p.X < 0 or p.X > GAME_W or p.Y < 0 or p.Y > GAME_H then
		return nil
	end
	-- the pause button's corner belongs to the button
	local b = state.pauseRect
	if b and p.X >= b.x and p.X <= b.x + b.w and p.Y >= b.y and p.Y <= b.y + b.h then
		return nil
	end
	if arrowMode() then
		local hints = state.hints
		if not hints then
			return nil
		end
		local best, bestD = nil, math.huge
		for lane, h in hints do
			if p.Y >= h.top and math.abs(p.X - h.cx) <= h.halfW then
				local d = math.abs(p.X - h.cx)
				if d < bestD then
					best, bestD = lane, d
				end
			end
		end
		return best
	end
	return math.clamp(math.floor(p.X / (GAME_W / 4)) + 1, 1, 4)
end

local function refreshGlow()
	local held = { false, false, false, false }
	for _, lane in state.fingers do
		if lane then
			held[lane] = true
		end
	end
	for i, g in state.glows do
		g.fill.BackgroundTransparency = if held[i] then 1 - PRESSED_ALPHA else 1
	end
end

-- every finger gets a number of its own: tostring() of a touch's InputObject is just "InputObject",
-- so with that as its name every finger counted as one, and a second finger was ignored while the
-- first was down
local fingerNames: { [any]: string } = setmetatable({}, { __mode = "k" }) :: any
local nextFinger = 0
local function fingerName(id: any): string
	local n = fingerNames[id]
	if not n then
		nextFinger += 1
		n = "touch" .. nextFinger
		fingerNames[id] = n
	end
	return n
end

-- how many fingers hold each lane, so one finger leaving a lane another still holds doesn't let go
local function holders(lane: number): number
	local n = 0
	for _, l in state.fingers do
		if l == lane then
			n += 1
		end
	end
	return n
end

local function setFinger(id: any, lane: number?)
	local old = state.fingers[id]
	if old == lane then
		return
	end
	local name = fingerName(id)
	state.fingers[id] = lane
	if old then
		-- this finger's own press ends (a key event of its own), and the lane's held state only
		-- when no other finger is still on it
		Controls.virtual(NOTE_ACTIONS[old], false, name, holders(old) > 0)
	end
	if lane then
		Controls.virtual(NOTE_ACTIONS[lane], true, name)
	end
	refreshGlow()
end

-- the back and pause buttons: FNF-style pictures (mobile_back, mobile_pause); until those are
-- uploaded, a plain round button with a sign on it
local function button(name: string, text: string, onTap: () -> (), imageKey: string?)
	local ok, Assets = pcall(function()
		return require(script.Parent.Assets) :: any
	end)
	local image = if ok and imageKey then Assets.imageIdCold(imageKey) else nil
	local b: any
	if image then
		b = Instance.new("ImageButton")
		b.Image = image
		b.BackgroundTransparency = 1
		b.ScaleType = Enum.ScaleType.Fit
		b.ImageTransparency = 0.1
	else
		b = Instance.new("TextButton")
		b.BackgroundColor3 = Color3.new(0, 0, 0)
		b.BackgroundTransparency = 0.45
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Font = Enum.Font.GothamBold
		b.TextSize = 46
		b.Text = text
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = b
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.new(1, 1, 1)
		stroke.Transparency = 0.4
		stroke.Thickness = 3
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = b
	end
	b.Name = name
	b.Size = UDim2.fromOffset(BUTTON_SIZE, BUTTON_SIZE)
	b.ZIndex = 99999999
	b.AutoButtonColor = true
	b.Visible = false
	b.Parent = state.screen
	local activated = (b :: any).Activated
	if activated then
		activated:Connect(onTap)
	end
	return b
end

-- one lane's light: an edge line on each side (always faintly there) and a fill that lights up
-- while held, fading toward the arrows so they stay clear
local function makeLane(i: number)
	local lane = Instance.new("Frame")
	lane.Name = "TouchLane" .. i
	lane.BackgroundTransparency = 1
	lane.BorderSizePixel = 0
	lane.Size = UDim2.fromOffset(GAME_W / 4, GAME_H)
	lane.Position = UDim2.fromOffset((i - 1) * GAME_W / 4, 0)
	lane.ZIndex = 99999990
	lane.Visible = false
	lane.Parent = state.screen
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BorderSizePixel = 0
	fill.BackgroundColor3 = HINT_COLORS[i]
	fill.BackgroundTransparency = 1
	fill.Size = UDim2.fromScale(1, 1)
	fill.ZIndex = 99999990
	fill.Parent = lane
	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Parent = fill
	for side = 0, 1 do
		local edge = Instance.new("Frame")
		edge.Name = "Edge" .. side
		edge.BorderSizePixel = 0
		edge.BackgroundColor3 = HINT_COLORS[i]
		edge.BackgroundTransparency = 1 - EDGE_ALPHA
		edge.Size = UDim2.new(0, 4, 1, 0)
		edge.Position = UDim2.new(side, if side == 1 then -4 else 0, 0, 0)
		edge.ZIndex = 99999991
		edge.Parent = lane
	end
	return { frame = lane, fill = fill, grad = grad }
end

-- the fill fades out toward the arrows (the top in upscroll, the bottom in downscroll)
local function setGlowDirection(down: boolean)
	local k = NumberSequenceKeypoint.new
	local seq = if down
		then NumberSequence.new({ k(0, 0), k(0.55, 0.6), k(0.8, 1), k(1, 1) })
		else NumberSequence.new({ k(0, 1), k(0.2, 1), k(0.45, 0.6), k(1, 0) })
	for _, g in state.glows do
		g.grad.Transparency = seq
	end
end

------------------------------------------------------------------------ touches

-- a finger on the ring receptor (VS Sonic.exe 2.5's ring mechanic) holds the ring key, not a lane
local function inRingZone(p: Vector2): boolean
	local z = state.ringZone
	return z ~= nil and p.X >= z.x and p.X <= z.x + z.w and p.Y >= z.y and p.Y <= z.y + z.h
end

local function touchStarted(id: any, pos: Vector2)
	local p = toGame(pos)
	if not p then
		return
	end
	if state.mode == "gameplay" then
		if inRingZone(p) then
			state.ringFingers[id] = true
			Controls.virtual("NOTE_RING", true, fingerName(id))
			return
		end
		setFinger(id, laneAt(p))
	elseif state.mode == "menu" then
		state.swipes[id] = { start = p, last = p, t = os.clock(), moved = 0 }
	end
end

local function touchMoved(id: any, pos: Vector2)
	local p = toGame(pos)
	if not p then
		return
	end
	if state.mode == "gameplay" then
		if state.ringFingers[id] then
			return -- stays on the ring until it lifts
		end
		if state.fingers[id] ~= nil then
			-- a finger that slides into another lane plays that arrow instead
			setFinger(id, laneAt(p))
		end
	elseif state.mode == "menu" then
		local sw = state.swipes[id]
		if not sw then
			return
		end
		local dx, dy = p.X - sw.last.X, p.Y - sw.last.Y
		if math.abs(dy) >= SWIPE_STEP and math.abs(dy) >= math.abs(dx) then
			-- dragging the list up brings up what's below
			Controls.tap(if dy < 0 then "UI_DOWN" else "UI_UP")
			sw.last = p
			sw.moved += 1
		elseif math.abs(dx) >= SWIPE_STEP then
			Controls.tap(if dx < 0 then "UI_RIGHT" else "UI_LEFT")
			sw.last = p
			sw.moved += 1
		end
	end
end

local function releaseRing(id: any)
	state.ringFingers[id] = nil
	Controls.virtual("NOTE_RING", false, fingerName(id), next(state.ringFingers) ~= nil)
end

local function touchEnded(id: any, pos: Vector2?)
	if state.ringFingers[id] then
		releaseRing(id)
	end
	if state.fingers[id] ~= nil then
		setFinger(id, nil)
		state.fingers[id] = nil
	end
	local sw = state.swipes[id]
	state.swipes[id] = nil
	if not (sw and state.mode == "menu" and sw.moved == 0) then
		return
	end
	local p = (pos and toGame(pos)) or sw.start
	local mx, my = p.X - sw.start.X, p.Y - sw.start.Y
	if math.sqrt(mx * mx + my * my) > TAP_MOVE or os.clock() - sw.t > TAP_TIME then
		return
	end
	MobileControls.tapAt(sw.start)
end

-- a tap at a point on the game screen: the item there, or "accept" on a screen with no items
function MobileControls.tapAt(p: Vector2)
	if not state then
		return
	end
	-- (a popup over the screen has its own buttons)
	if Controls.modal then
		return
	end
	local targets = state.targets
	if targets == nil then
		Controls.tap("ACCEPT")
		Controls.tap("ENTER")
		return
	end
	-- the last one listed is drawn on top, so it wins
	for i = #targets, 1, -1 do
		local t = targets[i]
		if p.X >= t.x and p.X <= t.x + t.w and p.Y >= t.y and p.Y <= t.y + t.h then
			t.onTap()
			return
		end
	end
end

-- force: set up even without a touch screen (tests drive the touches with simulate)
function MobileControls.init(screen: GuiObject, force: boolean?)
	if state or not (force or isTouchDevice()) then
		return
	end
	state = {
		screen = screen,
		mode = "menu",
		fingers = {},
		ringFingers = {},
		ringZone = nil,
		glows = {},
		swipes = {},
		targets = nil,
		pauseRect = nil,
	}
	for i = 1, 4 do
		state.glows[i] = makeLane(i)
	end
	state.back = button("TouchBack", "<", function()
		Controls.tap("BACK")
	end, "mobile_back_1")
	-- (bottom right, where the official mobile release has it: clear of every menu's items)
	state.back.Position = UDim2.fromOffset(GAME_W - BUTTON_SIZE - 16, GAME_H - BUTTON_SIZE - 16)
	state.pauseButton = button("TouchPause", "II", function()
		Controls.tap("PAUSE")
	end, "mobile_pause_1")
	state.back.Visible = true
	if force then
		return
	end
	UserInputService.TouchStarted:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return -- on a button (pause, back)
		end
		touchStarted(input, Vector2.new(input.Position.X, input.Position.Y))
	end)
	UserInputService.TouchMoved:Connect(function(input: InputObject)
		touchMoved(input, Vector2.new(input.Position.X, input.Position.Y))
	end)
	UserInputService.TouchEnded:Connect(function(input: InputObject)
		touchEnded(input, Vector2.new(input.Position.X, input.Position.Y))
	end)
end

-- for tests: a finger touching ("start"), moving ("move") and lifting ("end") at game-screen points
function MobileControls.simulate(phase: string, id: any, x: number, y: number)
	if not state then
		return
	end
	local ap, as = state.screen.AbsolutePosition, state.screen.AbsoluteSize
	local inset = guiInset()
	local pos = Vector2.new(x - inset.X, y - inset.Y)
	if typeof(as) == "Vector2" and typeof(ap) == "Vector2" and as.X > 0 and as.Y > 0 then
		pos = Vector2.new(ap.X + x / GAME_W * as.X - inset.X, ap.Y + y / GAME_H * as.Y - inset.Y)
	end
	if phase == "start" then
		touchStarted(id, pos)
	elseif phase == "move" then
		touchMoved(id, pos)
	else
		touchEnded(id, pos)
	end
end

-- "gameplay" (the lanes and the pause button), "menu" (taps, swipes and the back button) or "none"
function MobileControls.setMode(mode: string)
	if not state or state.mode == mode then
		return
	end
	state.mode = mode
	for input, lane in state.fingers do
		if lane then
			setFinger(input, nil)
		end
	end
	state.fingers = {}
	for input in state.ringFingers do
		releaseRing(input)
	end
	state.swipes = {}
	for _, g in state.glows do
		g.frame.Visible = mode == "gameplay" and not arrowMode()
	end
	state.back.Visible = mode == "menu"
	state.pauseButton.Visible = mode == "gameplay"
end

function MobileControls.getMode(): string?
	return state and state.mode
end

-- where a screen's items are this frame (game-screen boxes and what a tap on each does);
-- nil: the screen has none, so a tap anywhere is "accept"
function MobileControls.setTargets(targets: { Target }?)
	if state then
		state.targets = targets
	end
end

-- a new screen starts with no items until it lists them
function MobileControls.clearTargets()
	if state then
		state.targets = nil
		state.swipes = {}
	end
end

-- a target for a sprite-like thing with x, y, width and height on the game screen
function MobileControls.targetFor(s: any, onTap: () -> (), pad: number?): Target?
	if not s or not s.x or not s.width or s.width <= 0 then
		return nil
	end
	local p = pad or 0
	-- (a sprite is drawn at its x, y minus its offset, like FlxSprite)
	local x, y = s.x - (s.offsetX or 0), s.y - (s.offsetY or 0)
	return { x = x - p, y = y - p, w = s.width + 2 * p, h = (s.height or 0) + 2 * p, onTap = onTap }
end

-- VS Sonic.exe 2.5's ring receptor: a box on the game screen where a finger holds the ring key
-- instead of a lane (nil: no ring)
function MobileControls.setRingZone(zone: { x: number, y: number, w: number, h: number }?)
	if not state then
		return
	end
	state.ringZone = zone
	if zone == nil then
		for input in state.ringFingers do
			releaseRing(input)
		end
	end
end

-- each frame of a song: the pause button goes in the corner away from the arrows; with the arrow
-- buttons, each arrow's button follows it (line: the player's Strumline)
function MobileControls.followStrums(line: any?)
	if not state or state.mode ~= "gameplay" then
		return
	end
	local arrows = arrowMode()
	local down = Preferences.downscroll == true or arrows
	if state.down ~= down or state.arrows ~= arrows then
		state.down = down
		state.arrows = arrows
		setGlowDirection(down)
		for _, g in state.glows do
			g.frame.Visible = not arrows
		end
		local x = GAME_W - BUTTON_SIZE - 16
		local y = if down then 16 else GAME_H - BUTTON_SIZE - 16
		state.pauseButton.Position = UDim2.fromOffset(x, y)
		state.pauseRect = { x = x, y = y, w = BUTTON_SIZE, h = BUTTON_SIZE }
	end
	if arrows and line and line.strums and line.laneCenterX then
		local hints = {}
		for d = 0, 3 do
			local st = line.strums[d + 1]
			if st then
				-- each arrow's button is its whole column, top to bottom: a tap goes to the nearest
				-- arrow wherever it lands, so small note skins (Sonic Party Hard's) and the 4:3 songs
				-- get buttons as big as any other
				hints[d + 1] = {
					cx = line:laneCenterX(d),
					halfW = math.huge,
					top = -math.huge,
				}
			end
		end
		state.hints = hints
	end
end

-- for tests
function MobileControls.debugState(): any
	return state
end

return MobileControls
