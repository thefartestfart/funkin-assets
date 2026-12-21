--!strict
-- Warm: keeps the pictures a song uses drawn all the time, so Roblox never lets go of them.
--
-- Roblox keeps a picture ready only while something on screen draws it. A character's
-- animation moving to another page of its sheet, a prop that comes in on an event or a character
-- swapped in mid-song then showed blank for a moment while Roblox got the picture back, so things
-- blinked out and in. Every picture asked for while warming is on (the song screen) gets a tiny,
-- almost see-through label of its own behind the game, which keeps it ready until the song ends.

local Warm = {}

local SIZE = 4 -- px; small, but drawn, so Roblox keeps the whole picture
local TRANSPARENCY = 0.99 -- too faint to see, but not "invisible" (fully clear labels aren't drawn)

local holder: Frame? = nil
local labels: { [string]: ImageLabel } = {}
local on = false
local owner: any = nil

-- the game screen the labels sit in (under every screen's own layer)
function Warm.attach(screen: Instance)
	local f = Instance.new("Frame")
	f.Name = "Warm"
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Size = UDim2.fromOffset(SIZE, SIZE)
	f.ZIndex = 0
	f.Parent = screen
	holder = f
end

-- warming on for `who` (a screen); whatever was held before is let go
function Warm.start(who: any)
	Warm.clear()
	owner = who
	on = true
end

-- warming off and every picture let go, unless another screen has started warming since
function Warm.stop(who: any)
	if owner ~= who then
		return
	end
	owner = nil
	on = false
	Warm.clear()
end

function Warm.isOn(): boolean
	return on
end

function Warm.add(id: string)
	if not on or not holder or labels[id] then
		return
	end
	local l = Instance.new("ImageLabel")
	l.Name = "W"
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.Size = UDim2.fromOffset(SIZE, SIZE)
	l.Image = id
	l.ImageTransparency = TRANSPARENCY
	l.ZIndex = 0
	l.Parent = holder
	labels[id] = l
end

function Warm.clear()
	for _, l in labels do
		l:Destroy()
	end
	table.clear(labels)
end

function Warm.count(): number
	local n = 0
	for _ in labels do
		n += 1
	end
	return n
end

return Warm
