--!strict
-- Options > Keybind Hint (on by default): when a song starts (and on each restart) the keys of
-- your four lanes show under your arrows (over them on downscroll, where the notes come from
-- below) for 3 seconds, then fade out. On a controller it shows the controller's buttons; on a
-- phone it shows nothing (the lanes are the buttons). It follows your arrows if a song moves them.

local Funkin = script.Parent.Parent.Parent
local Controls = require(Funkin.Engine.Controls)
local Preferences = require(Funkin.Engine.Preferences)
local Sprite = require(Funkin.Engine.Sprite)

local SHOW_FOR, FADE_FOR = 3, 0.5
local BOX_W, BOX_H = 112, 40
local GAP = 12
local ACTIONS = { "NOTE_LEFT", "NOTE_DOWN", "NOTE_UP", "NOTE_RIGHT" }

-- the keyboard's names, short enough to sit under one arrow
local SHORT = {
	Left = "LEFT",
	Right = "RIGHT",
	Up = "UP",
	Down = "DOWN",
	Space = "SPACE",
	Return = "ENTER",
	KeypadEnter = "ENTER",
	LeftShift = "SHIFT",
	RightShift = "SHIFT",
	LeftControl = "CTRL",
	RightControl = "CTRL",
	LeftAlt = "ALT",
	RightAlt = "ALT",
	Semicolon = ";",
	Quote = "'",
	Comma = ",",
	Period = ".",
	Slash = "/",
	BackSlash = "\\",
	LeftBracket = "[",
	RightBracket = "]",
	Minus = "-",
	Equals = "=",
	Backquote = "`",
	Zero = "0",
	One = "1",
	Two = "2",
	Three = "3",
	Four = "4",
	Five = "5",
	Six = "6",
	Seven = "7",
	Eight = "8",
	Nine = "9",
}

local function keyName(key: Enum.KeyCode): string
	local n = SHORT[key.Name]
	if n then
		return n
	end
	local kp = string.match(key.Name, "^Keypad(.+)$")
	if kp then
		return "#" .. (SHORT[kp] or string.upper(kp))
	end
	return string.upper(key.Name)
end

-- what to show for one action: the controller's button on a controller, else the first key
local function label(action: string): string?
	if Controls.lastDevice() == "gamepad" then
		local pads = Controls.getPadButtonsFor(action)
		if pads[1] then
			return Controls.padButtonName(pads[1])
		end
	end
	local keys = Controls.getKeysFor(action)
	if keys[1] then
		return keyName(keys[1])
	end
	return nil
end

local KeybindHint = {}
KeybindHint.__index = KeybindHint

function KeybindHint.new(parent: Instance)
	local self = setmetatable({}, KeybindHint) :: any
	self.parent = parent
	self.labels = {}
	self.time = nil
	return self
end

local strokes: { [TextLabel]: UIStroke } = setmetatable({}, { __mode = "k" }) :: any

local function makeLabel(parent: Instance): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = "KeybindHint"
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = Color3.new(1, 1, 1)
	l.ZIndex = 4000
	l.Visible = false
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2.5
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Parent = l
	strokes[l] = stroke
	local pad = Instance.new("UITextSizeConstraint")
	pad.MaxTextSize = 40
	pad.Parent = l
	l.Parent = parent
	return l
end

-- a song (re)starts: show the keys for SHOW_FOR seconds, unless the option is off or it's a phone
function KeybindHint:start(onPhone: boolean, ring: boolean?)
	self:hide()
	if Preferences.keybindHint == false or onPhone or Controls.lastDevice() == "touch" then
		self.time = nil
		return
	end
	local actions = table.clone(ACTIONS)
	if ring then
		table.insert(actions, "NOTE_RING")
	end
	for i, action in actions do
		local text = label(action)
		local l = self.labels[i] or makeLabel(self.parent)
		self.labels[i] = l
		l.Text = text or ""
	end
	for i = #actions + 1, #self.labels do
		self.labels[i].Text = ""
	end
	self.count = #actions
	self.time = 0
end

function KeybindHint:hide()
	for _, l in self.labels do
		l.Visible = false
	end
end

function KeybindHint:update(dt: number)
	if self.time then
		self.time += dt
		if self.time > SHOW_FOR + FADE_FOR then
			self.time = nil
			self:hide()
		end
	end
end

-- line: your strumline; alpha: the HUD's own (a song that hides the HUD hides this too)
function KeybindHint:render(camera: any, line: any, alpha: number)
	local t = self.time
	if not t or not line or not line.strums or not line.strums[1] then
		self:hide()
		return
	end
	local fade = if t <= SHOW_FOR then 1 else 1 - (t - SHOW_FOR) / FADE_FOR
	local a = math.clamp(fade * alpha * (line.alpha or 1), 0, 1)
	for i = 1, self.count or 0 do
		local l = self.labels[i]
		local cx, top, bottom
		if i <= 4 then
			local st = line.strums[i]
			if not st then
				l.Visible = false
				continue
			end
			cx = line:laneCenterX(i - 1)
			local o = line.laneOffsets and line.laneOffsets[i - 1]
			top = st.y + (if o then o.y else 0)
			bottom = top + (st.height or 112)
		else
			local k = line.extraKeys and line.extraKeys[1]
			if not k then
				l.Visible = false
				continue
			end
			cx = k.x + (k.width or 0) / 2
			top = k.y
			bottom = k.y + (k.height or 0)
		end
		local y = if line.downscroll then top - GAP - BOX_H else bottom + GAP
		l.Visible = a > 0 and l.Text ~= ""
		l.TextTransparency = 1 - a
		local stroke = strokes[l]
		if stroke then
			stroke.Transparency = 1 - a
		end
		Sprite.place(l, camera, cx - BOX_W / 2, y, BOX_W, BOX_H)
	end
end

function KeybindHint:destroy()
	for _, l in self.labels do
		l:Destroy()
	end
	table.clear(self.labels)
end

return KeybindHint
