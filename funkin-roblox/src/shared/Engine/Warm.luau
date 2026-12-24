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

-- the most pictures kept drawn at once. Keeping every picture a song asked for drawn held them all
-- in memory for the whole song (Too Slow's ending animation alone is 269 pictures), so only the
-- pictures used most recently are kept; one not used for a while is let go like any other.
local MAX_WARM = 160
local order: { string } = {} -- oldest first
local function touch(id: string)
	local i = table.find(order, id)
	if i then
		table.remove(order, i)
	end
	table.insert(order, id)
	while #order > MAX_WARM do
		local old = table.remove(order, 1) :: string
		local l = labels[old]
		if l then
			l:Destroy()
			labels[old] = nil
		end
	end
end

-- a picture was asked for or shown: it is kept drawn as one of the most recent ones
function Warm.add(id: string)
	if not on or not holder or id == "" then
		return
	end
	if labels[id] then
		if order[#order] ~= id then
			touch(id)
		end
		return
	end
	touch(id)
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
	table.clear(order)
end

function Warm.count(): number
	local n = 0
	for _ in labels do
		n += 1
	end
	return n
end

return Warm
