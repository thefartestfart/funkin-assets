-- Song tester: plays one song of the port on autoplay, with no window, and saves frame dumps
-- that make_pictures.py turns into pictures. It runs the game's own code under Lune with stand-ins
-- for Roblox, and reads the project's local files, so nothing has to be uploaded first.
--
-- usage (from the funkin-roblox folder):
--   lune run tools/test/song_test.luau . test-output/<song>
-- settings (environment variables):
--   PLAY_SONG  the song id, like bopeebo or dissonance-remake (required)
--   PLAY_VAR   its variation: default, harder, pico, ... (default: default)
--   PLAY_DIFF  the difficulty: easy, normal, hard, ... (default: the game's pick)
--   SHOTS      which moments to save, as name:step pairs (default: start:64,middle:256,late:512)
-- See tools/test/README.md.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local serde = require("@lune/serde")

local ROOT = process.args[1] or "." -- the funkin-roblox folder
local DUMP_DIR = process.args[2] or "test-output" -- where the frame dumps go
if not fs.isDir(DUMP_DIR) then
	fs.writeDir(DUMP_DIR)
end
assert(process.env.PLAY_SONG, "set PLAY_SONG to the song id first (see tools/test/README.md)")

local log = {}
local function out(...)
	print(...)
end

------------------------------------------------------------------ signals
local function Signal()
	local s = { handlers = {} }
	function s:Connect(fn)
		table.insert(self.handlers, fn)
		return {
			Disconnect = function()
				local i = table.find(s.handlers, fn)
				if i then
					table.remove(s.handlers, i)
				end
			end,
		}
	end
	function s:Once(fn)
		local c
		c = self:Connect(function(...)
			c.Disconnect()
			fn(...)
		end)
		return c
	end
	function s:Fire(...)
		for _, h in table.clone(self.handlers) do
			h(...)
		end
	end
	return s
end

------------------------------------------------------------------ datatypes
local UDim2 = {}
function UDim2.fromScale(x, y)
	assert(type(x) == "number" and type(y) == "number", "UDim2.fromScale needs numbers")
	assert(x == x and y == y, "NaN in UDim2")
	return { kind = "UDim2", sx = x, sy = y, ox = 0, oy = 0, X = { Scale = x, Offset = 0 }, Y = { Scale = y, Offset = 0 } }
end
function UDim2.new(sx, ox, sy, oy)
	return { kind = "UDim2", sx = sx or 0, sy = sy or 0, ox = ox or 0, oy = oy or 0, X = { Scale = sx or 0, Offset = ox or 0 }, Y = { Scale = sy or 0, Offset = oy or 0 } }
end
function UDim2.fromOffset(x, y)
	return { kind = "UDim2", sx = 0, sy = 0, ox = x, oy = y, X = { Scale = 0, Offset = x }, Y = { Scale = 0, Offset = y } }
end
local Vector2 = {
	new = function(x, y)
		assert(type(x) == "number" and type(y) == "number", "Vector2 needs numbers")
		return { X = x, Y = y }
	end,
}
local Color3MT = {}
local function makeColor(r, g, b)
	return setmetatable({ r, g, b, R = r, G = g, B = b }, Color3MT)
end
Color3MT.__index = {
	Lerp = function(a, b, t)
		return makeColor(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
	end,
}
Color3MT.__eq = function(a, b)
	return math.abs(a.R - b.R) < 1e-6 and math.abs(a.G - b.G) < 1e-6 and math.abs(a.B - b.B) < 1e-6
end
local Color3 = {
	new = function(r, g, b)
		return makeColor(r or 0, g or 0, b or 0)
	end,
	fromRGB = function(r, g, b)
		return makeColor(r / 255, g / 255, b / 255)
	end,
	fromHex = function(hex)
		hex = string.gsub(hex, "#", "")
		return makeColor(
			tonumber(string.sub(hex, 1, 2), 16) / 255,
			tonumber(string.sub(hex, 3, 4), 16) / 255,
			tonumber(string.sub(hex, 5, 6), 16) / 255
		)
	end,
	fromHSV = function(h, s, v)
		local i = math.floor(h * 6)
		local f = h * 6 - i
		local p, q, t = v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)
		local m = i % 6
		if m == 0 then return makeColor(v, t, p) elseif m == 1 then return makeColor(q, v, p)
		elseif m == 2 then return makeColor(p, v, t) elseif m == 3 then return makeColor(p, q, v)
		elseif m == 4 then return makeColor(t, p, v) else return makeColor(v, p, q) end
	end,
}
local NumberSequence = { new = function(t) return { keypoints = t } end }
local NumberSequenceKeypoint = { new = function(t, v) return { t, v } end }
local ColorSequence = { new = function(a, b) return { a, b or a } end }

local EnumMT
EnumMT = {
	__index = function(t, k)
		local path = rawget(t, "__path") .. "." .. k
		local v = setmetatable({ __path = path, Value = 3000, Name = k }, EnumMT)
		rawset(t, k, v)
		return v
	end,
	__tostring = function(t)
		return rawget(t, "__path")
	end,
}
local Enum = setmetatable({ __path = "Enum" }, EnumMT)

------------------------------------------------------------------ instances
local Instance = {}
local allInstances = {}
local IMAGE_SET_COUNT = 0

local function newInstance(className, name)
	local inst = {}
	local props = { ClassName = className, Name = name or className, Parent = nil, Visible = true }
	if props.Size == nil and (className == "Frame" or className == "ImageLabel" or className == "TextLabel") then
		props.Size = UDim2.fromOffset(0, 0)
	end
	if className == "Sound" then
		props.TimePosition = 0
		props.Volume = 0.5
		props.IsPlaying = false
		props.Playing = false
		props.TimeLength = 0
	end
	local children = {}
	local signals = {}
	local methods = {}

	local attrs = {}
	function methods:SetAttribute(k, v)
		attrs[k] = v
		if k == "Text" then
			props.BText = v
		end
	end
	function methods:GetAttribute(k)
		return attrs[k]
	end
	function methods:FindFirstChild(n)
		for _, c in children do
			if c.Name == n then
				return c
			end
		end
		return nil
	end
	function methods:WaitForChild(n, timeout)
		local c = self:FindFirstChild(n)
		if c == nil and timeout ~= nil then
			return nil -- (Roblox gives up after the timeout too)
		end
		assert(c, "WaitForChild would hang: " .. tostring(n) .. " in " .. props.Name)
		return c
	end
	function methods:GetChildren()
		return table.clone(children)
	end
	function methods:IsA(c)
		return c == className
			or (c == "GuiObject" and (className == "Frame" or className == "ImageLabel" or className == "TextLabel"))
	end
	function methods:Destroy()
		props.Destroyed = true
		inst.Parent = nil
		for _, c in table.clone(children) do
			c:Destroy()
		end
	end
	function methods:GetPropertyChangedSignal(_p)
		return Signal()
	end
	function methods:Stop()
		props.IsPlaying = false
		props.TimePosition = 0
	end
	function methods:Pause()
		props.IsPlaying = false
	end
	function methods:Resume()
		props.IsPlaying = true
	end
	function methods:Play()
		props.IsPlaying = true
		props.TimePosition = 0
		table.insert(log, "PLAY " .. props.Name .. " vol=" .. tostring(props.Volume))
	end
	function methods:_children()
		return children
	end
	function methods:_props()
		return props
	end
	function methods:GetDescendants()
		local out = {}
		for _, c in children do
			table.insert(out, c)
			for _, d in c:GetDescendants() do
				table.insert(out, d)
			end
		end
		return out
	end
	function methods:ClearAllChildren()
		for _, c in table.clone(children) do
			c:Destroy()
		end
	end
	function methods:Clone()
		local copy = newInstance(className, props.Name)
		for k, v in props do
			if k ~= "Parent" and k ~= "Destroyed" then
				copy[k] = v
			end
		end
		for _, c in children do
			c:Clone().Parent = copy
		end
		return copy
	end

	setmetatable(inst, {
		__index = function(_, k)
			if methods[k] then
				-- a child named like a Sound method (e.g. the Pause module) wins on other classes
				if className ~= "Sound" then
					local c = methods.FindFirstChild(inst, k)
					if c then
						return c
					end
				end
				return methods[k]
			end
			if k == "InputBegan" or k == "Ended" or k == "Loaded" or k == "RenderStepped" then
				signals[k] = signals[k] or Signal()
				return signals[k]
			end
			if k == "AbsoluteSize" then
				return Vector2.new(1920, 1080)
			end
			local v = props[k]
			if v == nil then
				local c = methods.FindFirstChild(inst, k)
				if c then
					return c
				end
			end
			return v
		end,
		__newindex = function(_, k, v)
			if props.Destroyed and k ~= "Parent" then
				error("set " .. k .. " on destroyed " .. props.Name)
			end
			if k == "Parent" then
				local old = props.Parent
				if old then
					local oc = old:_children()
					local i = table.find(oc, inst)
					if i then
						table.remove(oc, i)
					end
				end
				props.Parent = v
				if v then
					table.insert(v:_children(), inst)
				end
				return
			end
			if k == "Image" then
				IMAGE_SET_COUNT += 1
			end
			props[k] = v
		end,
		__tostring = function()
			return props.Name
		end,
	})
	table.insert(allInstances, inst)
	return inst
end
Instance.new = function(c)
	return newInstance(c)
end

------------------------------------------------------------------ services
local cas = { bound = {} }
function cas:BindActionAtPriority(name, fn, _touch, _prio, ...)
	self.bound[name] = { fn = fn, keys = { ... } }
end
function cas:UnbindAction(name)
	self.bound[name] = nil
end
local players = { LocalPlayer = newInstance("Player", "LocalPlayer") }
local playerGui = newInstance("PlayerGui", "PlayerGui")
playerGui.Parent = players.LocalPlayer
local playerScripts = newInstance("PlayerScripts", "PlayerScripts")
playerScripts.Parent = players.LocalPlayer
local runService = { RenderStepped = Signal(), Heartbeat = Signal(), Stepped = Signal() }
function runService:IsStudio()
	return false -- (the live game: stand-ins for missing pictures stay hidden)
end
local replicatedStorage = newInstance("ReplicatedStorage", "ReplicatedStorage")
local soundService = newInstance("SoundService", "SoundService")
local services = {
	Players = players,
	ContextActionService = cas,
	RunService = runService,
	ReplicatedStorage = replicatedStorage,
	SoundService = soundService,
	GuiService = {},
	HttpService = {
		JSONDecode = function(_, text)
			return serde.decode("json", text)
		end,
	},
	StarterGui = { SetCoreGuiEnabled = function() end },
	ContentProvider = {
		PreloadAsync = function(_, list, cb)
			for _, item in list do
				local id = if type(item) == "string" then item else (item.SoundId or item.Image)
				if cb then
					cb(id, Enum.AssetFetchStatus.Success)
				end
			end
		end,
	},
	UserInputService = { InputEnded = Signal(), InputBegan = Signal(), InputChanged = Signal() },
	Stats = { GetTotalMemoryUsageMb = function() return 0 end },
}
local game = {
	GetService = function(_, n)
		if services[n] == nil then
			-- a service the game started using after this tester was written: a do-nothing stand-in
			local Stub
			Stub = setmetatable({}, {
				__index = function()
					return Stub
				end,
				__call = function()
					return nil
				end,
			})
			services[n] = Stub
		end
		return services[n]
	end,
}

------------------------------------------------------------------ module loading
local sourceOf = {}
local cache = {}
local env

local function buildTree(dir, parentInst)
	for _, entry in fs.readDir(dir) do
		local path = dir .. "/" .. entry
		if fs.isDir(path) and fs.isFile(path .. "/init.luau") then
			-- Rojo: a folder with init.luau is a ModuleScript holding the other files
			local m = newInstance("ModuleScript", entry)
			m.Parent = parentInst
			sourceOf[m] = path .. "/init.luau"
			buildTree(path, m)
		elseif fs.isDir(path) then
			local f = newInstance("Folder", entry)
			f.Parent = parentInst
			buildTree(path, f)
		elseif string.match(entry, "%.client%.luau$") then
			local m = newInstance("LocalScript", (string.gsub(entry, "%.client%.luau$", "")))
			m.Parent = parentInst
			sourceOf[m] = path
		elseif entry == "init.luau" then
			-- already the parent ModuleScript's source
		elseif string.match(entry, "%.luau$") then
			local m = newInstance("ModuleScript", (string.gsub(entry, "%.luau$", "")))
			m.Parent = parentInst
			sourceOf[m] = path
		end
	end
end

local function run(scriptInst)
	local path = assert(sourceOf[scriptInst], "not a script: " .. tostring(scriptInst))
	local e = { script = scriptInst }
	for k, v in env do
		e[k] = v
	end
	for _, k in { "math", "string", "table", "print", "type", "tostring", "tonumber", "pairs", "ipairs", "setmetatable", "getmetatable", "error", "assert", "pcall", "select", "rawget", "rawset", "next", "os", "typeof", "utf8", "unpack", "bit32" } do
		if e[k] == nil then
			e[k] = (_G :: any)[k] or getfenv()[k]
		end
	end
	local source = fs.readFile(path)
	if string.match(path, "AssetIds%.luau$") then
		-- nothing is uploaded here: give every file a stand-in id, and write down which file it is
		local n, lines = 5000, {}
		-- MISSING=<pattern>: files whose names match keep id 0, as if never uploaded (a live game whose
		-- AssetIds lack them)
		local missing = process.env.MISSING
		source = string.gsub(source, '%["([^"]+)"%] = "rbxassetid://%d+"', function(key)
			if missing and string.find(key, missing) then
				return string.format('["%s"] = "rbxassetid://0"', key)
			end
			n += 1
			table.insert(lines, n .. " " .. key)
			return string.format('["%s"] = "rbxassetid://%d"', key, n)
		end)
		fs.writeFile(DUMP_DIR .. "/idmap.txt", table.concat(lines, "\n") .. "\n")
	end
	local fn = luau.load(source, { debugName = path, environment = e })
	return fn()
end

local function mockRequire(m)
	if type(m) == "table" and sourceOf[m] then
		if cache[m] == nil then
			cache[m] = run(m)
		end
		return cache[m]
	end
	-- PlayerModule
	return {
		GetControls = function()
			return { Disable = function() end }
		end,
	}
end

env = setmetatable({
	game = game,
	Instance = Instance,
	UDim2 = UDim2,
	UDim = { new = function(a, b) return { Scale = a, Offset = b } end },
	Vector2 = Vector2,
	Color3 = Color3,
	NumberSequence = NumberSequence,
	NumberSequenceKeypoint = NumberSequenceKeypoint,
	ColorSequence = ColorSequence,
	Enum = Enum,
	require = mockRequire,
	warn = function(...)
		table.insert(log, "WARN " .. table.concat({ ... }, " "))
	end,
	task = {
		spawn = function(f, ...)
			f(...)
		end,
		wait = function() end,
		-- (timers never fire here: the tester only steps frames)
		delay = function() return {} end,
		defer = function(f, ...)
			f(...)
		end,
		cancel = function() end,
	},
}, { __index = _G })

local funkin = newInstance("Folder", "Funkin")
funkin.Parent = replicatedStorage
buildTree(ROOT .. "/src/shared", funkin)
local client = newInstance("Folder", "FunkinClient")
client.Parent = playerScripts
buildTree(ROOT .. "/src/client", client)
-- PlayerModule stub
local pm = newInstance("ModuleScript", "PlayerModule")
pm.Parent = playerScripts

------------------------------------------------------------------ run
local okRun, errRun = xpcall(run, debug.traceback, client:FindFirstChild("Main"))
if not okRun then
	error(errRun)
end

local Controls = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("Controls"))
-- POPUP_SPOT=x,y,size: the rating pop-ups' spot and size from Options (Rating Position / Size)
if process.env.POPUP_SPOT then
	local px, py, ps = string.match(process.env.POPUP_SPOT, "([%d.]+),([%d.]+),([%d.]+)")
	local Prefs = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("Preferences"))
	Prefs.popupMoved, Prefs.popupX, Prefs.popupY, Prefs.popupScale = true, tonumber(px), tonumber(py), tonumber(ps)
end
local function press(action)
	Controls.simulate(action)
end

local t = 0
local traceHook = nil
local current = nil -- the Play state (set when a song starts)

local function step(seconds)
	local frames = math.floor(seconds * 60 + 0.5)
	for _ = 1, frames do
		t += 1 / 60
		for _, i in allInstances do
			if i.ClassName == "Sound" and i.IsPlaying and not i.Destroyed then
				i.TimePosition += 1 / 60
			end
		end
		runService.RenderStepped:Fire(1 / 60)
		-- GODMODE=1: the health never drops below half, so a long song can be looked at to its end
		-- HIDEPROPS=1: the stage's pictures hidden, to see the characters alone
		if process.env.HIDEPROPS and current and current.stage and current.stage.props then
			for _, pr in current.stage.props do
				pr.visible = false
			end
		end
		if process.env.GODMODE and current and current.health then
			current.health = math.max(current.health, 1)
		end
		if traceHook then
			traceHook()
		end
	end
end

local function findGui(name)
	for _, i in allInstances do
		if i.Name == name and not i.Destroyed and i.Parent and i.ClassName ~= "ModuleScript" then
			return i
		end
	end
end

local function alive(className)
	local n = 0
	for _, i in allInstances do
		if i.ClassName == className and not i.Destroyed and i.Parent then
			n += 1
		end
	end
	return n
end

-- texts of the intro lines on screen (stand-in TextLabels or letter counts)
local function introText()
	local parts = {}
	local letters = 0
	for _, i in allInstances do
		if not i.Destroyed and i.Parent and i.Name == "fonts/bold" and i.Visible ~= false then
			letters += 1
		end
	end
	if letters > 0 then
		table.insert(parts, letters .. " letters")
	end
	for _, i in allInstances do
		if not i.Destroyed and i.Parent and i.Name == "AtlasText" and i.ClassName ~= "ModuleScript" then
			local label = i.Text or ("#" .. tostring(#i:GetChildren()) .. " letters")
			table.insert(parts, string.format("%s@y%.0f", label, (i.Position and i.Position.sy or 0) * 720))
		end
	end
	return table.concat(parts, ", ")
end

local function flashAlpha()
	local f = findGui("ScreenFx")
	if not f then
		return "none"
	end
	return string.format("%.2f", 1 - (f.BackgroundTransparency or 1))
end

local function describeTitle(label)
	local logo = findGui("logoBumpin")
	local gf = findGui("girlDanceTitle")
	local tt = findGui("title-screen-text")
	local ng = findGui("newgrounds_logo") or findGui("newgrounds_logo_animated") or findGui("newgrounds_logo_classic")
	local black = findGui("BlackScreen")
	local mm = findGui("menuBG")
	out(string.format(
		"[t=%.2f] %s | logo=%s gf=%s text=%s ng=%s black=%s | intro: %s | flash=%s | mainmenu=%s",
		t, label,
		logo and tostring(logo.Visible) or "-",
		gf and (tostring(gf.Visible) .. string.format(" x%.0f", gf.Position.sx * 1280)) or "-",
		tt and "yes" or "-",
		ng and tostring(ng.Visible) or "-",
		black and "yes" or "-",
		introText(),
		flashAlpha(),
		mm and "yes" or "no"
	))
end

local function describe(label)
	local items = {}
	for _, n in { "storymode", "freeplay", "merch", "options", "credits" } do
		local g = findGui("mainmenu/" .. n)
		if g then
			table.insert(
				items,
				string.format(
					"%s y=%.1f vis=%s a=%.2f",
					n,
					g.Position.sy * 720,
					tostring(g.Visible),
					1 - (g.ImageTransparency or g.TextTransparency or 0)
				)
			)
		end
	end
	local bg = findGui("menuBG")
	local trans = findGui("Transition_in") or findGui("Transition_out")
	local ph = findGui("Placeholder")
	out(
		string.format(
			"[t=%.2f] %s | bg y=%.1f | %s | trans=%s | placeholder=%s",
			t,
			label,
			bg and bg.Position.sy * 720 or -1,
			table.concat(items, ", "),
			trans and (trans.Name .. string.format(" y=%.0f", trans.Position.sy * 720)) or "none",
			ph and "yes" or "no"
		)
	)
end

-- pieces inside a frame that clips (a camera panel's copy of the game): their names made unique, so
-- the picture maker can tell two copies of one piece apart
local dumpIds = {}
local dumpNext = 0
local function clipAncestor(x)
	local a = x and x.Parent
	while a do
		if a.ClipsDescendants == true and string.sub(tostring(a.Name), 1, 11) == "CameraPanel" then
			return a
		end
		a = a.Parent
	end
	return nil
end
local function dumpName(x)
	if x == nil then
		return "nil"
	end
	if clipAncestor(x) then
		if not dumpIds[x] then
			dumpNext += 1
			dumpIds[x] = dumpNext
		end
		return tostring(x.Name) .. "#" .. dumpIds[x]
	end
	return tostring(x.Name)
end

local function dumpFrame(path)
	if not DUMP_DIR then
		return
	end
	path = DUMP_DIR .. "/" .. path
	local rows = {}
	for _, i in allInstances do
		if (i.ClassName == "ImageLabel" or i.ClassName == "Frame" or i.ClassName == "TextLabel") and not i.Destroyed and i.Parent and i.Visible ~= false then
			-- a sheet's page label fills its sprite's label: draw it where that label is
			local box = i
			if i.ClassName == "ImageLabel" and (string.sub(tostring(i.Name), 1, 4) == "Page" or string.sub(tostring(i.Name), 1, 10) == "Panel:Page") and i.Parent and i.Parent.ClassName == "ImageLabel" then
				box = i.Parent
			end
			if box ~= i and box.Visible == false then
				continue -- its sprite's label is hidden, so Roblox hides the page too
			end
			local p = box.Position or { sx = 0, sy = 0 }
			local sz = box.Size or { sx = 0, sy = 0 }
			local rect = i.ImageRectSize
			local off = i.ImageRectOffset
			local ap = box.AnchorPoint
			table.insert(rows, table.concat({
				i.ClassName, (if i.Name == "Letters" then "Letters@" .. tostring(i.Parent.Name) .. "@" .. tostring(i.Parent.Parent and i.Parent.Parent.Name) else i.Name), tostring(i.Image), tostring(p.sx), tostring(p.sy), tostring(sz.sx), tostring(sz.sy),
				tostring(rect and rect.X), tostring(rect and rect.Y), tostring(off and off.X), tostring(off and off.Y),
				tostring(i.ZIndex), tostring(i.ImageTransparency or i.BackgroundTransparency),
				tostring(box.Rotation or 0), tostring(ap and ap.X or 0), tostring(ap and ap.Y or 0),
				(if box ~= i then tostring(box.Parent and box.Parent.Name) elseif i.Parent.Name == "Letters" then "Letters@" .. tostring(i.Parent.Parent and i.Parent.Parent.Name) .. "@" .. tostring(i.Parent.Parent and i.Parent.Parent.Parent and i.Parent.Parent.Parent.Name) else tostring(i.Parent.Name)), tostring(if box ~= i then (box.Parent and box.Parent.ZIndex or 0) else (i.Parent.ZIndex or 0)),
				(function()
					local c = i.BackgroundColor3 or i.TextColor3
					return c and string.format("%d,%d,%d", c.R * 255, c.G * 255, c.B * 255) or "nil"
				end)(),
				string.gsub(tostring(i.Text or i.BText or ""), "\n", "\\n"),
				tostring(i.TextXAlignment),
				tostring(i.TextTransparency),
				tostring(p.ox or 0), tostring(p.oy or 0), tostring(sz.ox or 0), tostring(sz.oy or 0),
				(function()
					local c = i.ImageColor3
					return c and string.format("%d,%d,%d", c.R * 255, c.G * 255, c.B * 255) or "nil"
				end)(),
				-- the nearest frame above it that clips its children (a camera panel), by name
				(function()
					local a = box.Parent
					while a do
						if a.ClipsDescendants == true and string.sub(tostring(a.Name), 1, 11) == "CameraPanel" then
							return tostring(a.Name)
						end
						a = a.Parent
					end
					return ""
				end)(),
			}, "|"))
			if clipAncestor(i) then
				local cols = string.split(rows[#rows], "|")
				cols[2] = dumpName(i)
				cols[17] = dumpName(box.Parent)
				rows[#rows] = table.concat(cols, "|")
			end
		end
	end
	fs.writeFile(path, table.concat(rows, "\n"))
end

local function describeFreeplay(label)
	local caps = {}
	for _, i in allInstances do
		if not i.Destroyed and i.Parent and i.Name == "Text" and i.Parent.Name == "SongText" and i.Parent.Parent and i.Parent.Parent.Visible ~= false then
			local clip = i.Parent
			table.insert(caps, { y = clip.Position.sy * 720, s = string.format("%s(x=%.0f y=%.0f a=%.1f%s)", tostring(i.Text or i.BText), clip.Position.sx * 1280, clip.Position.sy * 720, 1 - (i.TextTransparency or 0), clip.Visible == false and " hidden" or "") })
		end
	end
	table.sort(caps, function(a, b) return a.y < b.y end)
	local names = {}
	for n, c in caps do
		if n > 7 then break end
		table.insert(names, c.s)
	end
	local diff = {}
	for _, i in allInstances do
		if not i.Destroyed and i.Parent and type(i.Name) == "string" and string.match(i.Name, "^freeplay/freeplay[a-z]+$") and i.Visible ~= false then
			table.insert(diff, string.format("%s x=%.0f", string.sub(i.Name, 18), i.Position.sx * 1280))
		end
	end
	local ost = nil
	for _, i in allInstances do
		if not i.Destroyed and i.Parent and i.ClassName == "TextLabel" and i.TextXAlignment == Enum.TextXAlignment.Right and i.Parent.Name == "Freeplay" then
			ost = i
		end
	end
	local fp = findGui("Freeplay")
	out(string.format("[t=%.2f] %s\n    freeplay=%s caps=%d {%s}\n    diff={%s} ost=%q placeholder=%s",
		t, label, fp and "open" or "closed", #caps, table.concat(names, ", "), table.concat(diff, ", "),
		ost and ost.Visible ~= false and ost.Text or "-", findGui("Placeholder") and "yes" or "no"))
end


------------------------------------------------------------------ gameplay scenario
local States = funkin:FindFirstChild("States")
-- ARROWS=1: the phone's arrow buttons layout (Options > Mobile Controls: Arrows)
if process.env.ARROWS then
	local MC = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("MobileControls"))
	MC.isArrowMode = function()
		return true
	end
end
-- every miss sound played is logged (to check Options > Miss Sounds)
do
	local AudioMod = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("Audio"))
	local orig = AudioMod.playOnce
	AudioMod.playOnce = function(key, ...)
		if string.sub(tostring(key), 1, 8) == "missnote" then
			out("MISS SOUND " .. tostring(key))
		end
		return orig(key, ...)
	end
end
-- PREFS=key=value,...: set options before the song (true/false/numbers), e.g. PREFS=downscroll=true
if process.env.PREFS then
	local Prefs = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("Preferences"))
	for k, v in string.gmatch(process.env.PREFS, "([%w_]+)=([^,]+)") do
		Prefs[k] = if v == "true" then true elseif v == "false" then false else tonumber(v) or v
	end
end
-- MOBILE=1: the phone's arrow buttons (Options > Mobile Controls: arrows), as on a touch screen
if process.env.MOBILE then
	local MC = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("MobileControls"))
	local Prefs = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("Preferences"))
	Prefs.mobileControls = "arrows"
	local sg = newInstance("ScreenGui", "MobileTest")
	sg.Parent = playerGui
	local fr = newInstance("Frame", "Screen")
	fr.Parent = sg
	MC.init(fr, true)
end
do
	local fpMod = mockRequire(States:FindFirstChild("Freeplay"))
	local orig = fpMod.new
	fpMod.new = function(...)
		local f = orig(...)
		fpMod.lastInstance = f
		return f
	end
end
local Play = mockRequire(States:FindFirstChild("Play"))
local Conductor = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("Conductor")).instance
current = nil
local origNew = Play.new
Play.new = function(manager, args)
	-- PLAY_SONG / PLAY_VAR: play another song and variation than the one picked in Freeplay
	if process.env.PLAY_SONG then
		args.songId = process.env.PLAY_SONG
		args.playlist = { process.env.PLAY_SONG }
		args.variation = process.env.PLAY_VAR or "default"
		if process.env.PLAY_DIFF then
			args.difficulty = process.env.PLAY_DIFF
		end
		-- PLAY_STORY=1: play it as Story Mode (story-only things like a song's intro video)
		if process.env.PLAY_STORY then
			args.isStoryMode = true
			args.campaignId = args.campaignId or process.env.PLAY_STORY
		end
	end
	local p = origNew(manager, args)
	local sa = p.songAudio
	if sa then
		local names = {}
		for _, v in sa.voices do
			table.insert(names, v.Name)
		end
		out(string.format("SONG AUDIO inst=%s id=%s mix=%s voices={%s}", sa.inst.Name, tostring(sa.inst.SoundId), tostring(sa.isMix), table.concat(names, ",")))
	end
	current = p
	out(string.format("PLAY START song=%s diff=%s var=%s story=%s", tostring(args.songId or args.playlist[1]), tostring(args.difficulty), tostring(args.variation), tostring(args.isStoryMode)))
	return p
end
local Results = mockRequire(States:FindFirstChild("Results"))
local resultsState = nil
local origResultsNew = Results.new
Results.new = function(manager, args)
	local r = origResultsNew(manager, args)
	resultsState = r
	return r
end

local function chars()
	local parts = {}
	for _, slot in { "boy", "dad", "girl" } do
		local c = current.stage and current.stage:getCharacter(slot)
		if c then
			local kind = if c.placeOnStage then "real" else "box"
			local anim = if c.getCurrentAnimation then c:getCurrentAnimation() else ""
			local part = c.curPart
			local fr = if part and part.animIndex then "#" .. tostring(part.animIndex) .. (if part.paused then "p" else "") else ""
			table.insert(parts, slot .. "=" .. c.charId .. "(" .. kind .. (if anim ~= "" then ":" .. anim .. fr else "") .. ")")
			if process.env.CHARPOS then
				local pt = c.curPart
				local g = pt and pt.gui
				local nvis = 0
				local firstPos = ""
				for _, d in (pt and pt._labels) or {} do
					if d.Visible then
						nvis += 1
						if firstPos == "" then
							local P, S = d.Position, d.Size
							firstPos = string.format("pos=%.3f,%.3f size=%.3f,%.3f", P.X.Scale, P.Y.Scale, S.X.Scale, S.Y.Scale)
						end
					end
				end
				nvis = nvis -- (keep)
				table.insert(parts, firstPos)
				table.insert(parts, string.format("[x=%s y=%s a=%s vis=%s tf=%s pieces=%d gvis=%s gpos=%s gsize=%s data=%s]", tostring(c.x), tostring(c.y), tostring(c.alpha), tostring(c.visible),
					tostring(pt and pt.timelineFrame), nvis, tostring(g and g.Visible), tostring(g and g.Position), tostring(g and g.Size), tostring(pt and pt.data ~= nil)))
			end
		end
	end
	return " chars=" .. table.concat(parts, ",")
end
-- TRACE=from,to: every 4th frame between those steps, the characters' animations and frames
if process.env.TRACE then
	local a, b = string.match(process.env.TRACE, "(%d+),(%d+)")
	local n = 0
	traceHook = function()
		local Cond = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("Conductor"))
		local inst = Cond.instance
		if current and inst and inst.currentStep >= tonumber(a) and inst.currentStep <= tonumber(b) then
			n += 1
			if process.env.TRACE_SHOTS and n % 4 == 0 then
				dumpFrame(string.format("tr%04d.txt", n // 4))
			end
			if n % 4 == 0 then
				out(string.format("TRACE step=%.2f pos=%d%s", inst.currentStepTime or inst.currentStep, inst.songPosition or 0, chars()))
			end
		end
	end
end

local function state()
	if not current then
		return "no play state"
	end
	local p = current
	local t = p.tallies
	return string.format(
		"pos=%.0f beat=%d health=%.3f score=%d sick=%d good=%d bad=%d shit=%d miss=%d combo=%d max=%d notesOnScreen=%d/%d holds=%d/%d camZoom=%.3f hudZoom=%.3f scroll=(%.0f,%.0f) paused=%s dying=%s",
		Conductor.songPosition, Conductor.currentBeat, p.health, math.floor(p.songScore), t.sick, t.good, t.bad, t.meh, t.missed, t.combo, t.maxCombo,
		#p.playerStrumline.notes, #p.opponentStrumline.notes, #p.playerStrumline.holdNotes, #p.opponentStrumline.holdNotes,
		p.camGame.zoom, p.camHUD.zoom, p.camGame.scrollX, p.camGame.scrollY, tostring(p.pause ~= nil), tostring(p.isPlayerDying)
	) .. chars()
end

local ACTIONS = { "NOTE_LEFT", "NOTE_DOWN", "NOTE_UP", "NOTE_RIGHT" }
-- autoplayer: hits notes with a timing error per note (some sick, some good, some bad, every 9th missed)
local held = {}
local noteCount = 0
local errorsCycle = { 0, 10, -20, 60, 5, -100, 30, 0, 999 }
local hitAt = {}
local lastPos = -1e9
local stopOnResults = false
local function autoplay(frames)
	for _ = 1, frames do
		if Conductor.songPosition < lastPos - 1000 then
			table.clear(hitAt) -- the song restarted
			noteCount = 0
		end
		lastPos = Conductor.songPosition
		if current and not current.pause and not current.startingSong and not current.isPlayerDying then
			local pos = Conductor.songPosition
			for _, n in current.playerStrumline.notes do
				if n.alive and not n.hasBeenHit and not n.hasMissed and not hitAt[n.noteData] then
					noteCount += 1
					local err = errorsCycle[(noteCount - 1) % #errorsCycle + 1]
					hitAt[n.noteData] = n.strumTime + err
				end
			end
			for nd, when in hitAt do
				if when ~= true and pos >= when and when - nd.time < 500 then
					local a = ACTIONS[nd.data + 1]
					Controls.simulateNote(a, true)
					held[a] = nd.time + nd.length
					hitAt[nd] = true
				end
			end
		end
		step(1 / 60)
		if stopOnResults and resultsState then
			return
		end
		if current then
			local pos = Conductor.songPosition
			for a, untilMs in held do
				if pos >= untilMs then
					Controls.simulateNote(a, false)
					held[a] = nil
				end
			end
		end
	end
end

step(2.0)
press("ENTER")
step(0.5)
press("ENTER")
step(3.5)
press("UI_DOWN")
step(0.3)
press("ACCEPT")
step(4)
-- FREEPLAY_KEYS=UI_DOWN,UI_LEFT,...: press these in Freeplay one by one and log the picked song
if process.env.FREEPLAY_KEYS then
	local fpMod = mockRequire(States:FindFirstChild("Freeplay"))
	for key in string.gmatch(process.env.FREEPLAY_KEYS, "[^,]+") do
		press(key)
		step(0.4)
		local fp = fpMod.lastInstance
		local cap = fp and fp:currentCapsule()
		out(string.format("FP %s -> sel=%s song=%s diff=%s", key, tostring(fp and fp.curSelected), tostring(cap and cap.freeplayData and cap.freeplayData.data.id), tostring(fp and fp.currentDifficulty)))
	end
	process.exit(0)
end
-- FREEPLAY_SHOT=1: a picture of the Freeplay list before a song is picked
if process.env.FREEPLAY_SHOT then
	dumpFrame("freeplay.txt")
end
press("ACCEPT")
step(3)
out("after picking a song: " .. state())
if process.env.PLAY_STORY then
	dumpFrame("story_start.txt")
end
local function untilBeatStep(stepNo)
	local guard = 0
	while Conductor.currentStep < stepNo and guard < 60 * 200 do
		autoplay(1)
		guard += 1
	end
end
local function shot(name, stepNo)
	untilBeatStep(stepNo)
	out(string.format("%s step=%d %s", name, Conductor.currentStep, state()))
	dumpFrame(name .. ".txt")
end
for item in string.gmatch(process.env.SHOTS or "start:64,middle:256,late:512", "[^,]+") do
	local name, stepNo = string.match(item, "([^:]+):(%d+)")
	if name and stepNo then
		shot(name, tonumber(stepNo))
	end
end
-- PAUSE_OPTIONS=n: pause, go n down the list, open what's there (the options menu), save a picture,
-- open its first page, save another, then BACK twice (back in the pause menu) and a last picture
if process.env.PAUSE_OPTIONS then
	press("PAUSE")
	step(0.5)
	for _ = 1, tonumber(process.env.PAUSE_OPTIONS) or 0 do
		press("UI_DOWN")
		step(0.2)
	end
	step(0.6)
	dumpFrame("pause_menu.txt")
	press("ACCEPT")
	step(1)
	out("options open: pauseOptions=" .. tostring(current and current.pauseOptions ~= nil))
	dumpFrame("pause_options.txt")
	press("ACCEPT")
	step(1)
	dumpFrame("pause_options_prefs.txt")
	-- PLACER=1: down to Rating Position, open it, a picture, hold right a second, another picture
	if process.env.PLACER then
		for _ = 1, 8 do
			press("UI_DOWN")
			step(0.2)
		end
		step(0.4)
		dumpFrame("placer_item.txt")
		press("ACCEPT")
		step(1.5)
		dumpFrame("placer_open.txt")
		-- (as if dragged to the top right, at size 150)
		local Prefs = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("Preferences"))
		Prefs.popupMoved, Prefs.popupX, Prefs.popupY, Prefs.popupScale = true, 1000, 200, 150
		step(0.3)
		dumpFrame("placer_moved.txt")
		press("BACK")
		step(0.5)
	end
	press("BACK")
	step(0.5)
	press("BACK")
	step(1)
	out("options closed: pauseOptions=" .. tostring(current and current.pauseOptions ~= nil) .. " pause=" .. tostring(current and current.pause ~= nil))
	dumpFrame("pause_back.txt")
end
out("---- log (sounds/warnings) ----")
local seen = {}
for _, l in log do
	if not seen[l] then
		seen[l] = true
		out(l)
	end
end
