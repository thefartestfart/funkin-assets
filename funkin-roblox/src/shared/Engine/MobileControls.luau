--!strict
-- MobileControls: playing and getting around by touch, after the original's mobile version
-- (funkin.mobile.ui.FunkinHitbox, "Arrows" scheme, and its back and pause buttons).
--
-- In a song, each of your four arrows has a tall tap zone around it (1.35 times as wide, reaching
-- far down the screen). Touching it holds that lane; it glows in the note's color while held.
-- In the menus, a swipe moves the selection (up, down, left, right), a tap accepts, and the back
-- button in the corner goes back. Only on a touch screen with no keyboard.

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Canvas = require(script.Parent.Canvas)
local Controls = require(script.Parent.Controls)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local NOTE_ACTIONS = { "NOTE_LEFT", "NOTE_DOWN", "NOTE_UP", "NOTE_RIGHT" }
-- FunkinHitbox's hint colors
local HINT_COLORS = {
	Color3.fromRGB(195, 75, 154),
	Color3.fromRGB(0, 255, 255),
	Color3.fromRGB(18, 251, 6),
	Color3.fromRGB(249, 57, 63),
}
local PRESSED_ALPHA = 0.3 -- INVISIBLE_TILL_PRESS
local SWIPE_STEP = 70 -- game pixels of finger travel per menu step
local TAP_MOVE = 18
local TAP_TIME = 0.45

local MobileControls = {}

local state: any = nil

local function isTouchDevice(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end
MobileControls.isTouchDevice = isTouchDevice

-- a touch's place on the 1280 x 720 game screen
local function toGame(input: InputObject): Vector2?
	local screen = state and state.screen
	if not screen then
		return nil
	end
	local inset = GuiService:GetGuiInset()
	local p = Vector2.new(input.Position.X, input.Position.Y) + inset
	local ap, as = screen.AbsolutePosition, screen.AbsoluteSize
	if as.X <= 0 or as.Y <= 0 then
		return nil
	end
	return Vector2.new((p.X - ap.X) / as.X * GAME_W, (p.Y - ap.Y) / as.Y * GAME_H)
end

local function zoneAt(p: Vector2): number?
	for i, z in state.zones do
		if z and p.X >= z.x and p.X <= z.x + z.w and p.Y >= z.y and p.Y <= z.y + z.h then
			return i
		end
	end
	return nil
end

local function refreshGlow()
	local held = { false, false, false, false }
	for _, lane in state.fingers do
		if lane then
			held[lane] = true
		end
	end
	for i, f in state.glows do
		f.BackgroundTransparency = if held[i] then 1 - PRESSED_ALPHA else 1
	end
end

local function setFinger(id: any, lane: number?)
	local old = state.fingers[id]
	if old == lane then
		return
	end
	if old then
		Controls.virtual(NOTE_ACTIONS[old], false, "touch" .. tostring(id))
	end
	state.fingers[id] = lane
	if lane then
		Controls.virtual(NOTE_ACTIONS[lane], true, "touch" .. tostring(id))
	end
	refreshGlow()
end

local function button(name: string, text: string, x: number, y: number, onTap: () -> ())
	local b = Instance.new("TextButton")
	b.Name = name
	b.Size = UDim2.fromOffset(90, 90)
	b.Position = UDim2.fromOffset(x, y)
	b.BackgroundColor3 = Color3.new(0, 0, 0)
	b.BackgroundTransparency = 0.55
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 44
	b.Text = text
	b.ZIndex = 99999999
	b.AutoButtonColor = true
	b.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = b
	b.Parent = state.screen
	b.Activated:Connect(onTap)
	return b
end

function MobileControls.init(screen: GuiObject)
	if state or not isTouchDevice() then
		return
	end
	state = {
		screen = screen,
		mode = "menu",
		zones = {},
		fingers = {},
		glows = {},
		swipes = {},
	}
	-- the four hint glows (FunkinHitbox lanes, drawn on top of the game)
	for i = 1, 4 do
		local f = Instance.new("Frame")
		f.Name = "TouchHint" .. i
		f.BorderSizePixel = 0
		f.BackgroundColor3 = HINT_COLORS[i]
		f.BackgroundTransparency = 1
		f.ZIndex = 99999990
		f.Visible = false
		local g = Instance.new("UIGradient")
		g.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.35, 0.85),
			NumberSequenceKeypoint.new(0.65, 0.85),
			NumberSequenceKeypoint.new(1, 0),
		})
		g.Parent = f
		f.Parent = screen
		state.glows[i] = f
	end
	state.back = button("TouchBack", "<", 14, 14, function()
		Controls.tap("BACK")
	end)
	state.pauseButton = button("TouchPause", "II", GAME_W - 104, 14, function()
		Controls.tap("PAUSE")
	end)

	UserInputService.TouchStarted:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		local p = toGame(input)
		if not p then
			return
		end
		if state.mode == "gameplay" then
			setFinger(input, zoneAt(p))
		elseif state.mode == "menu" then
			state.swipes[input] = { start = p, last = p, t = os.clock(), moved = 0 }
		end
	end)
	UserInputService.TouchMoved:Connect(function(input: InputObject)
		local p = toGame(input)
		if not p then
			return
		end
		if state.mode == "gameplay" then
			if state.fingers[input] ~= nil then
				-- onOut: a finger that slides off its lane lets go; onto another lane holds that one
				setFinger(input, zoneAt(p))
			end
		elseif state.mode == "menu" then
			local sw = state.swipes[input]
			if not sw then
				return
			end
			local d = p - sw.last
			if math.abs(d.Y) >= SWIPE_STEP and math.abs(d.Y) >= math.abs(d.X) then
				Controls.tap(if d.Y < 0 then "UI_DOWN" else "UI_UP")
				sw.last = p
				sw.moved += 1
			elseif math.abs(d.X) >= SWIPE_STEP then
				Controls.tap(if d.X < 0 then "UI_RIGHT" else "UI_LEFT")
				sw.last = p
				sw.moved += 1
			end
		end
	end)
	UserInputService.TouchEnded:Connect(function(input: InputObject)
		if state.fingers[input] ~= nil then
			setFinger(input, nil)
			state.fingers[input] = nil
		end
		local sw = state.swipes[input]
		state.swipes[input] = nil
		if sw and state.mode == "menu" and sw.moved == 0 then
			local p = toGame(input) or sw.start
			if (p - sw.start).Magnitude <= TAP_MOVE and os.clock() - sw.t <= TAP_TIME then
				Controls.tap("ACCEPT")
				Controls.tap("ENTER")
			end
		end
	end)
end

-- "gameplay" (lanes and the pause button), "menu" (swipes, taps, back button) or "none"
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
	state.swipes = {}
	for _, f in state.glows do
		f.Visible = mode == "gameplay"
	end
	state.back.Visible = mode == "menu"
	state.pauseButton.Visible = mode == "gameplay"
end

-- the player's four arrows (game-screen boxes), each frame of a song: FunkinHint.follow
function MobileControls.followStrums(strums: { any })
	if not state or state.mode ~= "gameplay" then
		return
	end
	for i = 1, 4 do
		local s = strums[i]
		if s then
			local w, h = (s.width or 104) * 1.35, (s.height or 104) * 8
			local x = s.x - (s.width or 104) * 0.175
			local y = s.y - 220
			state.zones[i] = { x = x, y = y, w = w, h = h }
			local f = state.glows[i]
			f.Position = UDim2.fromOffset(x, math.max(y, 0))
			f.Size = UDim2.fromOffset(w, math.min(h, GAME_H - math.max(y, 0)))
		end
	end
end

return MobileControls
