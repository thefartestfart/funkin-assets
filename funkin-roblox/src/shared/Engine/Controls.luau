--!strict
-- Controls: Funkin's default bindings (funkin.input.Controls, the "Solo" keyboard scheme),
-- as "just pressed this frame" and "held" checks. The options menu can rebind them.
--
--   NOTE_LEFT/DOWN/UP/RIGHT   A / S / W / D and the arrow keys (the four note lanes)
--   NOTE_RING Space, gamepad triggers (VS Sonic.exe 2.5's ring receptor in Triple Trouble)
--   UI_UP     W, Up arrow, gamepad D-pad up, left stick up
--   UI_DOWN   S, Down arrow, gamepad D-pad down, left stick down
--   UI_LEFT   A, Left arrow, D-pad left, left stick left
--   UI_RIGHT  D, Right arrow, D-pad right, left stick right
--   ACCEPT    Z, Space, Enter, gamepad A
--   BACK      X, Backspace, gamepad B   (Escape is kept by Roblox for its own menu)
--   PAUSE     P, Enter, gamepad Start
--   RESET     R, gamepad Select
--   CUTSCENE_ADVANCE   Z, Enter
--   ENTER     Enter, gamepad A          (the title screen only listens to Enter, like the original)
--   TAP       a finger lifted off the screen (mobile)
--   FREEPLAY_LEFT / FREEPLAY_RIGHT   Q / E, shoulder buttons (freeplay's letter filter)
--   FREEPLAY_FAVORITE                F, gamepad Y
--   FREEPLAY_JUMP_TO_TOP / _BOTTOM   Home / End
--
-- The keys are "sunk", so the player's character doesn't walk around while
-- you're in the menus.

local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")

local Controls = {}

-- Controls.getDefaultKeybinds (Solo), with Roblox's key names. Escape isn't here
-- because Roblox keeps it for its own menu.
local function defaults(): { [string]: { Enum.KeyCode } }
	return {
		NOTE_LEFT = { Enum.KeyCode.A, Enum.KeyCode.Left, Enum.KeyCode.DPadLeft, Enum.KeyCode.ButtonX },
		NOTE_DOWN = { Enum.KeyCode.S, Enum.KeyCode.Down, Enum.KeyCode.DPadDown, Enum.KeyCode.ButtonA },
		NOTE_UP = { Enum.KeyCode.W, Enum.KeyCode.Up, Enum.KeyCode.DPadUp, Enum.KeyCode.ButtonY },
		NOTE_RIGHT = { Enum.KeyCode.D, Enum.KeyCode.Right, Enum.KeyCode.DPadRight, Enum.KeyCode.ButtonB },
		-- VS Sonic.exe 2.5's ring key (EXERingMechanic: the mod's "exe-ringKeybind", space by default)
		NOTE_RING = { Enum.KeyCode.Space, Enum.KeyCode.ButtonR2, Enum.KeyCode.ButtonL2 },
		UI_UP = { Enum.KeyCode.W, Enum.KeyCode.Up, Enum.KeyCode.DPadUp },
		UI_DOWN = { Enum.KeyCode.S, Enum.KeyCode.Down, Enum.KeyCode.DPadDown },
		UI_LEFT = { Enum.KeyCode.A, Enum.KeyCode.Left, Enum.KeyCode.DPadLeft },
		UI_RIGHT = { Enum.KeyCode.D, Enum.KeyCode.Right, Enum.KeyCode.DPadRight },
		ACCEPT = {
			Enum.KeyCode.Z,
			Enum.KeyCode.Space,
			Enum.KeyCode.Return,
			Enum.KeyCode.KeypadEnter,
			Enum.KeyCode.ButtonA,
		},
		BACK = { Enum.KeyCode.X, Enum.KeyCode.Backspace, Enum.KeyCode.ButtonB },
		-- Roblox keeps a controller's Start / Options / Menu button for its own menu, so the pause
		-- also sits on Select (View on Xbox, Share or the touchpad on PlayStation); that button
		-- leaves Funkin's reset to the keyboard (Restart Song is in the pause menu)
		PAUSE = { Enum.KeyCode.P, Enum.KeyCode.Return, Enum.KeyCode.ButtonSelect, Enum.KeyCode.ButtonStart },
		RESET = { Enum.KeyCode.R },
		CUTSCENE_ADVANCE = { Enum.KeyCode.Z, Enum.KeyCode.Return, Enum.KeyCode.ButtonA },
		ENTER = { Enum.KeyCode.Return, Enum.KeyCode.KeypadEnter, Enum.KeyCode.ButtonA },
		-- freeplay's own keys (Funkin's defaults)
		FREEPLAY_LEFT = { Enum.KeyCode.Q, Enum.KeyCode.ButtonL1 },
		FREEPLAY_RIGHT = { Enum.KeyCode.E, Enum.KeyCode.ButtonR1 },
		FREEPLAY_FAVORITE = { Enum.KeyCode.F, Enum.KeyCode.ButtonY },
		FREEPLAY_JUMP_TO_TOP = { Enum.KeyCode.Home },
		FREEPLAY_JUMP_TO_BOTTOM = { Enum.KeyCode.End },
		FREEPLAY_CHAR_SELECT = { Enum.KeyCode.Tab, Enum.KeyCode.ButtonX },
		-- challenge another player in this server to a Freeplay battle
		FREEPLAY_CHALLENGE = { Enum.KeyCode.C, Enum.KeyCode.ButtonSelect },
	}
end

local BINDINGS: { [string]: { Enum.KeyCode } } = defaults()

local STICK_THRESHOLD = 0.5

local justPressed: { [string]: boolean } = {}
local held: { [string]: boolean } = {}
local stickState =
	{ UI_UP = false, UI_DOWN = false, UI_LEFT = false, UI_RIGHT = false, JUMP_UP = false, JUMP_DOWN = false }
local initialized = false

-- what the player last pressed something on ("keyboard", "gamepad" or "touch"), so on-screen hints
-- can name the right button
local lastDevice = "keyboard"
local gamepadButtonJustPressed = false
-- the actions whose controller buttons can be changed on the Controls page, and whether they were
local PAD_ACTIONS = { NOTE_LEFT = true, NOTE_DOWN = true, NOTE_UP = true, NOTE_RIGHT = true, NOTE_RING = true }
local padCustom = false
-- controller buttons pressed this frame, for the controller rebinding prompt
local padJustPressed: { Enum.KeyCode } = {}

local function press(action: string)
	if not held[action] then
		justPressed[action] = true
	end
	held[action] = true
end

local function release(action: string)
	held[action] = false
end

-- Note key presses and releases, one per key, with the time they happened, like
-- PreciseInputManager: gameplay reads them with Controls.takeNoteEvents().
export type NoteEvent = { action: string, key: any, down: boolean, time: number }
local NOTE_ACTIONS = { NOTE_LEFT = true, NOTE_DOWN = true, NOTE_UP = true, NOTE_RIGHT = true, NOTE_RING = true }
local noteEvents: { NoteEvent } = {}
local noteKeysDown: { [any]: boolean } = {}

local function noteEvent(action: string, key: Enum.KeyCode, down: boolean, stickId: string?)
	if not NOTE_ACTIONS[action] then
		return
	end
	-- a key only counts once while held (no key repeat)
	local id: any = stickId or key
	if down and noteKeysDown[id] then
		return
	end
	if not down and not noteKeysDown[id] then
		return
	end
	noteKeysDown[id] = if down then true else nil
	table.insert(noteEvents, { action = action, key = id, down = down, time = os.clock() })
end

local function isGamepadKey(key: Enum.KeyCode): boolean
	local name = key.Name
	return string.sub(name, 1, 6) == "Button"
		or string.sub(name, 1, 4) == "DPad"
		or string.sub(name, 1, 10) == "Thumbstick"
end
Controls.isGamepadKey = isGamepadKey

-- One binding for every key: a key can belong to more than one action (Enter is
-- both ACCEPT and ENTER), and two bindings on the same key would steal it from each other.
local keyActions: { [Enum.KeyCode]: { string } } = {}

local function rebind()
	table.clear(keyActions)
	local allKeys: { Enum.KeyCode } = {}
	for action, keys in BINDINGS do
		for _, key in keys do
			if not keyActions[key] then
				keyActions[key] = {}
				table.insert(allKeys, key)
			end
			table.insert(keyActions[key], action)
		end
	end
	ContextActionService:UnbindAction("Funkin_Keys")
	ContextActionService:BindActionAtPriority("Funkin_Keys", function(_, state, input)
		-- (typing in the chat box isn't playing)
		if
			state == Enum.UserInputState.Begin
			and UserInputService.GetFocusedTextBox
			and UserInputService:GetFocusedTextBox()
		then
			return Enum.ContextActionResult.Pass
		end
		local actions = keyActions[input.KeyCode]
		if actions then
			for _, action in actions do
				if state == Enum.UserInputState.Begin then
					press(action)
					noteEvent(action, input.KeyCode, true)
				elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
					release(action)
					noteEvent(action, input.KeyCode, false)
				end
			end
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value, table.unpack(allKeys))
	-- a key that was taken away mid-press shouldn't stay held
	for action in held do
		held[action] = false
	end
end

-- any keyboard key, for the rebinding prompt and "press any key" screens
local keysJustPressed: { Enum.KeyCode } = {}
local keysJustReleased: { Enum.KeyCode } = {}

function Controls.init()
	if initialized then
		return
	end
	initialized = true
	rebind()

	UserInputService.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Keyboard then
			table.insert(keysJustPressed, input.KeyCode)
			lastDevice = "keyboard"
		elseif string.sub(kind.Name, 1, 7) == "Gamepad" then
			lastDevice = "gamepad"
			if string.sub(input.KeyCode.Name, 1, 6) == "Button" or string.sub(input.KeyCode.Name, 1, 4) == "DPad" then
				gamepadButtonJustPressed = true
				table.insert(padJustPressed, input.KeyCode)
			end
		elseif kind == Enum.UserInputType.Touch then
			lastDevice = "touch"
		elseif kind == Enum.UserInputType.MouseButton1 then
			lastDevice = "keyboard"
		end
	end)
	-- the Select button opens Roblox's own on-screen-button picker unless this is off; the game
	-- uses it for the pause instead
	pcall(function()
		game:GetService("GuiService").AutoSelectGuiEnabled = false
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Keyboard then
			table.insert(keysJustReleased, input.KeyCode)
		end
	end)

	-- finger lifted (not sunk, so buttons on screen still get their taps)
	if UserInputService.InputEnded then
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.Touch then
				justPressed.TAP = true
			end
		end)
	end

	-- the sticks as four digital directions (getDefaultGamepadBinds): the left one moves through the
	-- menus, and both play notes (LEFT_STICK_DIGITAL_* and RIGHT_STICK_DIGITAL_*)
	local NOTE_OF = { UP = "NOTE_UP", DOWN = "NOTE_DOWN", LEFT = "NOTE_LEFT", RIGHT = "NOTE_RIGHT" }
	local stickNotes: { [string]: boolean } = {}
	ContextActionService:BindActionAtPriority("Funkin_Stick", function(_, _, input)
		local p = input.Position
		local dirs = {
			UP = p.Y > STICK_THRESHOLD,
			DOWN = p.Y < -STICK_THRESHOLD,
			LEFT = p.X < -STICK_THRESHOLD,
			RIGHT = p.X > STICK_THRESHOLD,
		}
		local stick = input.KeyCode.Name
		if input.KeyCode == Enum.KeyCode.Thumbstick2 then
			-- the right stick jumps to the top or bottom of Freeplay's list (FREEPLAY_JUMP_TO_*)
			if dirs.UP and not stickState.JUMP_UP then
				justPressed.FREEPLAY_JUMP_TO_TOP = true
			end
			if dirs.DOWN and not stickState.JUMP_DOWN then
				justPressed.FREEPLAY_JUMP_TO_BOTTOM = true
			end
			stickState.JUMP_UP, stickState.JUMP_DOWN = dirs.UP, dirs.DOWN
		end
		for dir, isDown in dirs do
			if input.KeyCode == Enum.KeyCode.Thumbstick1 then
				local action = "UI_" .. dir
				if isDown and not stickState[action] then
					justPressed[action] = true
				end
				stickState[action] = isDown
			end
			local id = stick .. dir
			local note = NOTE_OF[dir]
			if isDown and not stickNotes[id] then
				stickNotes[id] = true
				press(note)
				noteEvent(note, input.KeyCode, true, id)
			elseif not isDown and stickNotes[id] then
				stickNotes[id] = nil
				release(note)
				noteEvent(note, input.KeyCode, false, id)
			end
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Thumbstick1, Enum.KeyCode.Thumbstick2)
end

-- on-screen controls (MobileControls): hold or let go of an action as if a key did it. id tells two
-- fingers apart, like two keys on the same lane.
-- stillHeld: this finger let go, but another one still holds the same lane, so the action stays held
function Controls.virtual(action: string, down: boolean, id: string, stillHeld: boolean?)
	if down then
		press(action)
	elseif not stillHeld then
		release(action)
	end
	noteEvent(action, Enum.KeyCode.Unknown, down, id)
end

-- on-screen controls: an action pressed and let go at once (a menu tap or swipe)
function Controls.tap(action: string)
	justPressed[action] = true
end

-- true only on the frame the button went down
-- a popup over every screen (the challenge popup) takes the buttons: the screen under it gets none
Controls.modal = false

function Controls.justPressed(action: string): boolean
	if Controls.modal then
		return false
	end
	return justPressed[action] == true
end

-- the presses so far this frame are used up (a popup took them): the screen under it gets none
function Controls.swallowPresses()
	table.clear(justPressed)
end

-- for the popup itself: the buttons, popup or not
function Controls.justPressedRaw(action: string): boolean
	return justPressed[action] == true
end

-- held down right now
function Controls.pressed(action: string): boolean
	return held[action] == true or (stickState :: any)[action] == true
end

-- For tests: acts as if the action's button was pressed and let go.
function Controls.simulate(action: string)
	press(action)
	release(action)
end

-- For tests: acts as if a keyboard key was pressed and let go this frame.
function Controls.simulateKey(key: Enum.KeyCode)
	table.insert(keysJustPressed, key)
	table.insert(keysJustReleased, key)
	local actions = keyActions[key]
	if actions then
		for _, action in actions do
			press(action)
			release(action)
		end
	end
end

-- Every note key pressed or let go since the last call, oldest first.
function Controls.takeNoteEvents(): { NoteEvent }
	local list = noteEvents
	noteEvents = {}
	return list
end

-- Forget note keys that are held (when gameplay starts or the game pauses).
function Controls.clearNoteEvents()
	table.clear(noteEvents)
end

-- For tests: a note key going down or up, as if the player did it now.
function Controls.simulateNote(action: string, down: boolean, key: Enum.KeyCode?)
	local k = key or (BINDINGS[action] and BINDINGS[action][1]) or Enum.KeyCode.Unknown
	if down then
		press(action)
	else
		release(action)
	end
	noteEvent(action, k, down)
end

-- FlxG.keys.firstJustPressed() / firstJustReleased(): the first keyboard key this frame, or nil
function Controls.firstJustPressedKey(): Enum.KeyCode?
	return keysJustPressed[1]
end

function Controls.firstJustReleasedKey(): Enum.KeyCode?
	return keysJustReleased[1]
end

-- FlxG.keys.justPressed.ANY
function Controls.anyKeyJustPressed(): boolean
	return #keysJustPressed > 0 or gamepadButtonJustPressed
end

-- "keyboard", "gamepad" or "touch": whatever the player pressed last
function Controls.lastDevice(): string
	return lastDevice
end

-- which kind of controller is plugged in, from the button pictures Roblox picks for it
local function padStyle(): string
	local ok, img = pcall(function()
		return UserInputService:GetImageForKeyCode(Enum.KeyCode.ButtonA)
	end)
	local path = if ok and type(img) == "string" then string.lower(img) else ""
	if string.find(path, "ps4") or string.find(path, "ps5") or string.find(path, "playstation") then
		return "ps"
	end
	return "xbox"
end

local PAD_NAMES = {
	ps = {
		ButtonA = "CROSS",
		ButtonB = "CIRCLE",
		ButtonX = "SQUARE",
		ButtonY = "TRIANGLE",
		ButtonL1 = "L1",
		ButtonR1 = "R1",
		ButtonL2 = "L2",
		ButtonR2 = "R2",
		ButtonSelect = "TOUCHPAD",
		ButtonStart = "OPTIONS",
	},
	xbox = {
		ButtonA = "A",
		ButtonB = "B",
		ButtonX = "X",
		ButtonY = "Y",
		ButtonL1 = "LB",
		ButtonR1 = "RB",
		ButtonL2 = "LT",
		ButtonR2 = "RT",
		ButtonSelect = "VIEW",
		ButtonStart = "MENU",
	},
}
local KEY_NAMES = {
	Return = "ENTER",
	KeypadEnter = "ENTER",
	Backspace = "BACKSPACE",
	Space = "SPACE",
	Tab = "TAB",
	Escape = "ESC",
}

-- the name of the button that does an action, for an on-screen hint: the controller's button when
-- the player is on a controller (its PlayStation or Xbox name), otherwise the first keyboard key
function Controls.buttonName(action: string): string
	local keys = BINDINGS[action] or {}
	if lastDevice == "gamepad" then
		local names = PAD_NAMES[padStyle()]
		for _, key in keys do
			local n = names[key.Name]
			if n then
				return n
			end
		end
	end
	for _, key in keys do
		if not isGamepadKey(key) then
			return KEY_NAMES[key.Name] or string.upper(key.Name)
		end
	end
	return "?"
end

-- the first controller button pressed this frame (not the sticks), or nil
function Controls.firstJustPressedPadButton(): Enum.KeyCode?
	return padJustPressed[1]
end

-- a controller button's name on the controller that's plugged in ("CROSS", "A", "LB"...)
function Controls.padButtonName(key: Enum.KeyCode?): string
	if key == nil then
		return "---"
	end
	local n = PAD_NAMES[padStyle()][key.Name]
	if n then
		return n
	end
	local name = key.Name
	if string.sub(name, 1, 4) == "DPad" then
		return "D-" .. string.upper(string.sub(name, 5))
	end
	return string.upper((string.gsub(name, "^Button", "")))
end

-- the controller buttons of an action, in order
function Controls.getPadButtonsFor(action: string): { Enum.KeyCode }
	local list = {}
	for _, key in BINDINGS[action] or {} do
		if isGamepadKey(key) and not table.find(list, key) then
			table.insert(list, key)
		end
	end
	return list
end

-- one of an action's controller buttons swapped for another (nil toRemove adds it); a button that's
-- on another note action already moves over to this one
function Controls.replacePadButton(action: string, toAdd: Enum.KeyCode, toRemove: Enum.KeyCode?)
	if toAdd == toRemove then
		return
	end
	for other in PAD_ACTIONS do
		if other ~= action then
			local list = BINDINGS[other] or {}
			local i = table.find(list, toAdd)
			if i then
				if toRemove then
					list[i] = toRemove
				else
					table.remove(list, i)
				end
			end
		end
	end
	local list = BINDINGS[action] or {}
	BINDINGS[action] = list
	local i = if toRemove then table.find(list, toRemove) else nil
	if table.find(list, toAdd) then
		if i then
			table.remove(list, i)
		end
	elseif i then
		list[i] = toAdd
	else
		table.insert(list, toAdd)
	end
	padCustom = true
	if initialized then
		rebind()
	end
end

-- the controller buttons back to Funkin's defaults (the keyboard keys stay as they are)
function Controls.resetPadButtons(actions: { string })
	local def = defaults()
	for _, action in actions do
		local list = {}
		for _, key in BINDINGS[action] or {} do
			if not isGamepadKey(key) then
				table.insert(list, key)
			end
		end
		for _, key in def[action] or {} do
			if isGamepadKey(key) then
				table.insert(list, key)
			end
		end
		BINDINGS[action] = list
	end
	padCustom = false
	if initialized then
		rebind()
	end
end

-- Controls.getInputsFor(control, Keys): the keyboard keys of an action, in order
function Controls.getKeysFor(action: string): { Enum.KeyCode }
	local list = {}
	for _, key in BINDINGS[action] or {} do
		if not isGamepadKey(key) and not table.find(list, key) then
			table.insert(list, key)
		end
	end
	return list
end

-- Controls.replaceKey: swaps toRemove for toAdd in place (nil toAdd unbinds,
-- nil toRemove adds), like the original so the key keeps its column.
function Controls.replaceBinding(action: string, toAdd: Enum.KeyCode?, toRemove: Enum.KeyCode?)
	if toAdd == toRemove then
		return
	end
	local list = BINDINGS[action]
	if not list then
		list = {}
		BINDINGS[action] = list
	end
	local hasReplaced = false
	local i = 1
	while i <= #list do
		local key = list[i]
		if toRemove ~= nil and key == toRemove then
			if toAdd == nil then
				table.remove(list, i)
				i -= 1
			else
				list[i] = toAdd
			end
			hasReplaced = true
		elseif toAdd ~= nil and key == toAdd then
			if hasReplaced then
				table.remove(list, i)
				i -= 1
			else
				hasReplaced = true
			end
		end
		i += 1
	end
	if not hasReplaced and toAdd ~= nil then
		table.insert(list, toAdd)
	end
	if initialized then
		rebind()
	end
end

-- PlayerSettings.reset: back to the default keys
function Controls.resetBindings()
	BINDINGS = defaults()
	if initialized then
		rebind()
	end
end

-- the key bindings by name, for the server to keep
function Controls.exportBindings(): any
	local out: { [string]: any } = {}
	if padCustom then
		out.PAD_CUSTOM = { "Unknown" }
	end
	for action, list in BINDINGS do
		local names = {}
		for _, key in list do
			table.insert(names, key.Name)
		end
		out[action] = names
	end
	return out
end

-- bindings the server kept; an action it doesn't know, or a key name that isn't a key, is skipped
function Controls.importBindings(data: any)
	if type(data) ~= "table" then
		return
	end
	local changed = false
	for action, names in data do
		if type(action) == "string" and BINDINGS[action] and type(names) == "table" then
			local list = {}
			for _, name in names do
				local ok, key = pcall(function()
					return (Enum.KeyCode :: any)[name]
				end)
				if ok and typeof(key) == "EnumItem" and not table.find(list, key) then
					table.insert(list, key)
				end
			end
			if #list > 0 then
				-- only keyboard keys can be changed in the menu: the controller buttons always come
				-- from the defaults, so a newer default (the pause on Select) reaches old saves too
				local keep = {}
				for _, key in list do
					if not isGamepadKey(key) then
						table.insert(keep, key)
					end
				end
				-- (the note buttons a player set on the Controls page stay as they set them)
				local custom = type(data.PAD_CUSTOM) == "table" and PAD_ACTIONS[action]
				for _, key in (if custom then list else defaults()[action]) or {} do
					if isGamepadKey(key) then
						table.insert(keep, key)
					end
				end
				if custom then
					padCustom = true
				end
				BINDINGS[action] = keep
				changed = true
			end
		end
	end
	if changed and initialized then
		rebind()
	end
end

-- call once at the very end of each frame
function Controls.endFrame()
	table.clear(justPressed)
	table.clear(keysJustPressed)
	table.clear(keysJustReleased)
	gamepadButtonJustPressed = false
	table.clear(padJustPressed)
	-- note keys nobody read this frame (a menu, not gameplay) are dropped
	table.clear(noteEvents)
end

return Controls
