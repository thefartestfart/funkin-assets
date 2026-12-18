-- Headless smoke test: runs the title, menu and story mode code under Lune with mock Roblox objects.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

local ROOT = process.args[1] -- project root
local DUMP_DIR = process.args[2] -- optional: folder to write frame dumps for a preview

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
	return { kind = "UDim2", sx = x, sy = y, ox = 0, oy = 0 }
end
function UDim2.fromOffset(x, y)
	return { kind = "UDim2", sx = 0, sy = 0, ox = x, oy = y }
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
}
local NumberSequence = {
	new = function(t)
		return { keypoints = t }
	end,
}
local NumberSequenceKeypoint = {
	new = function(t, v)
		return { t, v }
	end,
}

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
	if className == "Sound" then
		props.TimePosition = 0
		props.Volume = 0.5
		props.IsPlaying = false
		props.Playing = false
	end
	local children = {}
	local signals = {}
	local methods = {}

	function methods:FindFirstChild(n)
		for _, c in children do
			if c.Name == n then
				return c
			end
		end
		return nil
	end
	function methods:WaitForChild(n)
		local c = self:FindFirstChild(n)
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

	setmetatable(inst, {
		__index = function(_, k)
			if methods[k] then
				return methods[k]
			end
			if k == "InputBegan" or k == "Ended" or k == "RenderStepped" then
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
local runService = { RenderStepped = Signal() }
local replicatedStorage = newInstance("ReplicatedStorage", "ReplicatedStorage")
local soundService = newInstance("SoundService", "SoundService")
local services = {
	Players = players,
	ContextActionService = cas,
	RunService = runService,
	ReplicatedStorage = replicatedStorage,
	SoundService = soundService,
	GuiService = {},
	StarterGui = { SetCoreGuiEnabled = function() end },
	UserInputService = { InputEnded = Signal(), InputBegan = Signal() },
}
local game = {
	GetService = function(_, n)
		return assert(services[n], "no service " .. n)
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
	for _, k in
		{
			"math",
			"string",
			"table",
			"print",
			"type",
			"tostring",
			"tonumber",
			"pairs",
			"ipairs",
			"setmetatable",
			"getmetatable",
			"error",
			"assert",
			"pcall",
			"select",
			"rawget",
			"rawset",
			"next",
			"os",
			"typeof",
			"utf8",
			"unpack",
		}
	do
		if e[k] == nil then
			e[k] = (_G :: any)[k] or getfenv()[k]
		end
	end
	local fn = luau.load(fs.readFile(path), { debugName = path, environment = e })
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
	Vector2 = Vector2,
	Color3 = Color3,
	NumberSequence = NumberSequence,
	NumberSequenceKeypoint = NumberSequenceKeypoint,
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
run(client:FindFirstChild("Main"))

local Controls = mockRequire(funkin:FindFirstChild("Engine"):FindFirstChild("Controls"))
local function press(action)
	Controls.simulate(action)
end

local t = 0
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
	local girl = findGui("girlDanceTitle")
	local tt = findGui("title-screen-text")
	local ng = findGui("newgrounds_logo") or findGui("newgrounds_logo_animated") or findGui("newgrounds_logo_classic")
	local black = findGui("BlackScreen")
	local mm = findGui("menuBG")
	out(
		string.format(
			"[t=%.2f] %s | logo=%s girl=%s text=%s ng=%s black=%s | intro: %s | flash=%s | mainmenu=%s",
			t,
			label,
			logo and tostring(logo.Visible) or "-",
			girl and (tostring(girl.Visible) .. string.format(" x%.0f", girl.Position.sx * 1280)) or "-",
			tt and "yes" or "-",
			ng and tostring(ng.Visible) or "-",
			black and "yes" or "-",
			introText(),
			flashAlpha(),
			mm and "yes" or "no"
		)
	)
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

local function dumpFrame(path)
	if not DUMP_DIR then
		return
	end
	path = DUMP_DIR .. "/" .. path
	local rows = {}
	for _, i in allInstances do
		if
			(i.ClassName == "ImageLabel" or i.ClassName == "Frame" or i.ClassName == "TextLabel")
			and not i.Destroyed
			and i.Parent
			and i.Visible ~= false
		then
			local p = i.Position or { sx = 0, sy = 0 }
			local sz = i.Size or { sx = 0, sy = 0 }
			local rect = i.ImageRectSize
			local off = i.ImageRectOffset
			local ap = i.AnchorPoint
			table.insert(
				rows,
				table.concat({
					i.ClassName,
					i.Name,
					tostring(i.Image),
					tostring(p.sx),
					tostring(p.sy),
					tostring(sz.sx),
					tostring(sz.sy),
					tostring(rect and rect.X),
					tostring(rect and rect.Y),
					tostring(off and off.X),
					tostring(off and off.Y),
					tostring(i.ZIndex),
					tostring(i.ImageTransparency or i.BackgroundTransparency),
					tostring(i.Rotation or 0),
					tostring(ap and ap.X or 0),
					tostring(ap and ap.Y or 0),
					tostring(i.Parent.Name),
					tostring(i.Parent.ZIndex or 0),
					(function()
						local c = i.BackgroundColor3 or i.TextColor3
						return c and string.format("%d,%d,%d", c.R * 255, c.G * 255, c.B * 255) or "nil"
					end)(),
					string.gsub(tostring(i.Text or ""), "\n", "\\n"),
					tostring(i.TextXAlignment),
					tostring(i.TextTransparency),
				}, "|")
			)
		end
	end
	fs.writeFile(path, table.concat(rows, "\n"))
end

------------------------------------------------------------------ title scenario
describeTitle("boot")
step(0.5)
describeTitle("waiting 1 s")
step(0.6)
describeTitle("intro started")
-- 102 bpm: one beat = 0.588 s
for beat = 1, 16 do
	step(0.5882)
	describeTitle("beat ~" .. beat)
	if beat == 7 then
		dumpFrame("title_ng.txt")
	end
end
step(1.2)
describeTitle("title shown")
dumpFrame("title.txt")
press("UI_LEFT")
step(0.1)
press("ACCEPT") -- not ENTER: should do nothing on the title
step(0.1)
describeTitle("pressed ACCEPT only")
press("ENTER")
step(0.05)
describeTitle("pressed ENTER")
dumpFrame("title_press.txt")
step(1.0)
describeTitle("1 s after ENTER")
step(1.1)
describeTitle("2.1 s after ENTER")
step(0.6)
step(0.6)
describe("main menu after title")
press("BACK")
step(0.6)
step(0.9)
describeTitle("back to title (intro skipped)")
step(1)
press("ENTER")
step(0.05)
press("ENTER")
step(0.7)
step(0.7)
describe("double ENTER skips the wait")

------------------------------------------------------------------ story scenario
local function textOf(name)
	local g = findGui(name)
	return g and g.Text or "-"
end
local function describeStory(label)
	local titles = {}
	for _, i in allInstances do
		if
			not i.Destroyed
			and i.Parent
			and type(i.Name) == "string"
			and string.match(i.Name, "^storymenu/titles/")
			and i.ClassName ~= "ModuleScript"
		then
			table.insert(
				titles,
				string.format(
					"%s y=%.0f a=%.1f",
					string.sub(i.Name, 18),
					i.Position.sy * 720,
					1 - (i.ImageTransparency or i.BackgroundTransparency or 0)
				)
			)
		end
	end
	local props = {}
	for _, i in allInstances do
		if
			not i.Destroyed
			and i.Parent
			and type(i.Name) == "string"
			and string.match(i.Name, "^storymenu/props/")
			and i.Visible ~= false
		then
			table.insert(props, string.sub(i.Name, 17))
		end
	end
	local diff = {}
	for _, i in allInstances do
		if
			not i.Destroyed
			and i.Parent
			and type(i.Name) == "string"
			and string.match(i.Name, "^storymenu/difficulties/")
			and i.Visible ~= false
		then
			table.insert(diff, string.format("%s y=%.0f", string.sub(i.Name, 24), i.Position.sy * 720))
		end
	end
	local bg = findGui("LevelBackground")
	local c = bg and bg.BackgroundColor3
	out(
		string.format(
			"[t=%.2f] %s\n    level=%q score=%q tracks=%q\n    bg=%s diff={%s} props={%s}\n    titles={%s} placeholder=%s",
			t,
			label,
			textOf("LevelTitleText"),
			textOf("ScoreText"),
			string.gsub(textOf("Tracklist"), "\n", "|"),
			c
					and string.format(
						"#%02X%02X%02X",
						math.floor(c.R * 255 + 0.5),
						math.floor(c.G * 255 + 0.5),
						math.floor(c.B * 255 + 0.5)
					)
				or "-",
			table.concat(diff, ", "),
			table.concat(props, ", "),
			table.concat(titles, "; "),
			findGui("Placeholder") and "yes" or "no"
		)
	)
end

press("ACCEPT") -- story mode is the first menu button
step(1.5)
step(0.8)
describeStory("story menu opened")
step(2)
describeStory("2 s later (score counted down, titles settled)")
dumpFrame("story_tutorial.txt")
press("UI_DOWN")
step(0.05)
describeStory("DOWN pressed")
step(1.2)
describeStory("week 1 settled")
dumpFrame("story_week1.txt")
press("UI_RIGHT")
step(0.2)
describeStory("RIGHT: hard")
press("UI_RIGHT")
step(0.2)
describeStory("RIGHT again: wraps to easy")
for _ = 1, 3 do
	press("UI_UP")
	step(0.05)
end
step(1.2)
describeStory("UP x3 from week 1: wraps to the bottom")
dumpFrame("story_wrap.txt")
press("BACK")
step(1.5)
describe("BACK to main menu")
press("ACCEPT")
step(2.3)
describeStory("story menu again (remembers level and difficulty)")
press("ACCEPT")
step(0.3)
dumpFrame("story_confirm.txt")
describeStory("ACCEPT: confirm")
step(1.5)
describeStory("1.8 s after ACCEPT")
step(1.5)
describeStory("3.3 s after ACCEPT")

out("---- log (sounds/warnings) ----")
for _, l in log do
	out(l)
end
out("images set:", IMAGE_SET_COUNT)
