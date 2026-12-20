--!strict
-- Names: the name cleaning from tools/names.py (keep the two in step).
--
-- The build tool writes every file, module and data name clean ("erect" -> "harder",
-- "girlfriend" and "gf" -> "girl", "boyfriend" and "bf" -> "boy", "shit" -> "meh",
-- "dipshit" -> "dummy"). The game cleans anything that comes from outside the build the
-- same way, like a chart from another engine, so everything meets under one name.
--
-- Only whole name parts change: a name is split at capitals, digits, "-", "_", "/" and so
-- on, so "bfAndGF" becomes "boyAndGIRL" but "assets" or "classic" stay as they are. The
-- case of each part is kept (BF -> BOY, Bf -> Boy, bf -> boy).
-- A few swear words are also replaced inside parts (see INSIDE).

local Names = {}

-- whole parts (compared lower case)
local WORDS: { [string]: string } = {
	erect = "harder",
	girlfriend = "girl",
	girlfriends = "girls",
	gf = "girl",
	boyfriend = "boy",
	boyfriends = "boys",
	bf = "boy",
	shit = "meh",
	dipshit = "dummy",
}

-- parts written as one word in Funkin's files (compared lower case)
local JOINED: { [string]: string } = {
	bfpixel = "boypixel",
	gfpixel = "girlpixel",
	freeplayerect = "freeplayharder",
}

-- Exact-case parts that, inside a path or an asset key (right after "/" or "_"), would clean
-- to a name that only differs by case from another file's: Funkin has both
-- characters/BOYFRIEND (a spritesheet) and characters/bf (an Adobe Animate atlas), and both
-- would become characters_BOY / characters_boy, which Windows sees as the same file.
local PATH_CLASHES: { [string]: string } = {
	BOYFRIEND = "BOYCLASSIC",
}

local function isUpper(b: number?): boolean
	return b ~= nil and b >= 65 and b <= 90
end
local function isLower(b: number?): boolean
	return b ~= nil and b >= 97 and b <= 122
end
local function isDigit(b: number?): boolean
	return b ~= nil and b >= 48 and b <= 57
end
local function isWord(b: number?): boolean
	return isUpper(b) or isLower(b) or isDigit(b)
end

-- splits a name into parts the same way names.py does
local function split(name: string): { string }
	local parts = {}
	local i, n = 1, #name
	while i <= n do
		local c = string.byte(name, i)
		local j = i
		if isUpper(c) then
			while j <= n and isUpper(string.byte(name, j)) do
				j += 1
			end
			if j <= n and isLower(string.byte(name, j)) then
				if j - i > 1 then
					j -= 1 -- the last capital starts the next word
				else
					while j <= n and isLower(string.byte(name, j)) do
						j += 1
					end
				end
			end
		elseif isLower(c) then
			while j <= n and isLower(string.byte(name, j)) do
				j += 1
			end
		elseif isDigit(c) then
			while j <= n and isDigit(string.byte(name, j)) do
				j += 1
			end
		else
			while j <= n and not isWord(string.byte(name, j)) do
				j += 1
			end
		end
		table.insert(parts, string.sub(name, i, j - 1))
		i = j
	end
	return parts
end

local function matchCase(word: string, like: string): string
	if #like > 1 and string.upper(like) == like and string.lower(like) ~= like then
		return string.upper(word)
	end
	if isUpper(string.byte(like, 1)) then
		return string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)
	end
	return word
end

-- swear words replaced wherever they appear inside a part (names.py's INSIDE), longest first
local INSIDE: { { string } } = {
	{ "fucking", "freaking" },
	{ "fuck", "freak" },
	{ "piss", "concordia" },
}

local function inside(part: string): string
	local low = string.lower(part)
	local any = false
	for _, pair in INSIDE do
		if string.find(low, pair[1], 1, true) then
			any = true
			break
		end
	end
	if not any then
		return part
	end
	local out = table.create(#part)
	local i, n = 1, #part
	while i <= n do
		local matched = false
		for _, pair in INSIDE do
			local w = pair[1]
			if string.sub(low, i, i + #w - 1) == w then
				table.insert(out, matchCase(pair[2], string.sub(part, i, i + #w - 1)))
				i += #w
				matched = true
				break
			end
		end
		if not matched then
			table.insert(out, string.sub(part, i, i))
			i += 1
		end
	end
	return table.concat(out)
end

-- The clean version of a name (or a path: "/" is kept).
function Names.clean(name: string): string
	local out = table.create(8)
	local prev = ""
	for _, part in split(name) do
		local last = string.sub(prev, -1)
		if PATH_CLASHES[part] and (last == "/" or last == "_") then
			table.insert(out, PATH_CLASHES[part])
		else
			local low = string.lower(part)
			local new = WORDS[low] or JOINED[low]
			table.insert(out, if new then matchCase(new, part) else inside(part))
		end
		prev = part
	end
	return table.concat(out)
end

local function isHexRun(run: string): boolean
	return string.find(run, "^[0-9a-fA-F]+$") ~= nil
end

-- Names.clean on every word of a whole text (a chart, a data file), leaving colours and
-- hex numbers alone: #BF5A3C, 0xBF5A3C and long hex runs like hashes stay as they are.
function Names.cleanText(text: string): string
	local out = {}
	local i, n = 1, #text
	while i <= n do
		local j = i
		if not isWord(string.byte(text, i)) then
			while j <= n and not isWord(string.byte(text, j)) do
				j += 1
			end
			table.insert(out, string.sub(text, i, j - 1))
		else
			while j <= n and isWord(string.byte(text, j)) do
				j += 1
			end
			local run = string.sub(text, i, j - 1)
			local first, second = string.sub(run, 1, 1), string.sub(run, 2, 2)
			local keep = (i > 1 and string.sub(text, i - 1, i - 1) == "#")
				or (#run > 2 and first == "0" and (second == "x" or second == "X"))
				or (#run >= 6 and isHexRun(run) and string.find(run, "%d") ~= nil)
			local before = if i > 1 then string.sub(text, i - 1, i - 1) else ""
			if keep then
				table.insert(out, run)
			elseif before == "/" or before == "_" then
				-- inside a path: PATH_CLASHES applies
				table.insert(out, string.sub(Names.clean(before .. run), 2))
			else
				table.insert(out, Names.clean(run))
			end
		end
		i = j
	end
	return table.concat(out)
end

return Names
