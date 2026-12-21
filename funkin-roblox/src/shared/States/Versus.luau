--!strict
-- Versus lobby (1v1 multiplayer): pick a character, a background, a note skin, a note splash
-- and a song, then quick match (or play the CPU). Laid out like Funkin's own menus: the bold
-- letters, the scrolling purple background, the picks with arrows either side.
--
-- The background is only ever shown to the player who picked it; the character, note skin
-- and splash are what the other player sees of you.

local Funkin = script.Parent.Parent
local Engine = Funkin.Engine
local AtlasText = require(Engine.AtlasText)
local Audio = require(Engine.Audio)
local BitmapText = require(Engine.BitmapText)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Controls = require(Engine.Controls)
local MobileControls = require(Engine.MobileControls)
local Sprite = require(Engine.Sprite)
local VersusConfig = require(Funkin.Versus.Config)
local Net = require(Funkin.Versus.Net)
local PlayFolder = script.Parent:FindFirstChild("Play") :: Instance
local Character = require(PlayFolder:FindFirstChild("Character") :: ModuleScript) :: any
local Strumline = require(PlayFolder:FindFirstChild("Strumline") :: ModuleScript) :: any

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local CAMERA = { scrollX = 0, scrollY = 0, zoom = 1 }

-- the picks stay picked while the game is open
local saved: { [string]: string } = table.clone(VersusConfig.DEFAULT_LOADOUT)

local ROWS = {
	{ id = "quick", label = "QUICK MATCH" },
	{ id = "cpu", label = "VS CPU" },
	{ id = "character", label = "CHARACTER", list = VersusConfig.CHARACTERS },
	{ id = "stage", label = "BACKGROUND", list = VersusConfig.STAGES },
	{ id = "noteskin", label = "NOTE SKIN", list = VersusConfig.NOTESKINS },
	{ id = "splash", label = "SPLASH", list = VersusConfig.SPLASHES },
	{ id = "song", label = "SONG", list = VersusConfig.SONGS },
	{ id = "back", label = "BACK" },
}

local Versus = {}
Versus.__index = Versus

function Versus.new(manager, args: any?)
	local self = setmetatable({}, Versus) :: any
	self.manager = manager
	self.args = args or {}
	if self.args.loadout then
		saved = VersusConfig.cleanLoadout(self.args.loadout)
	end
	self.loadout = saved
	self.selected = 1
	self.clock = Clock.new()
	self.mode = "menu" -- "menu", "searching", "found"
	self.handles = {} :: { () -> () }
	self.time = 0
	self.splashTimer = 0
	self.danceTimer = 0
	return self
end

function Versus:create(layer: Frame)
	self.layer = layer
	Audio.playMusic("freakyMenu", { looped = true })
	task.spawn(Net.connect)

	-- the purple menu background, drifting slowly
	local bg = Sprite.image(layer, "menuBGMagenta", Color3.fromRGB(150, 60, 160), Vector2.new(1286, 730))
	bg:setGraphicSize(math.floor(GAME_W * 1.15))
	bg:updateHitbox()
	bg:screenCenter()
	bg.scrollX, bg.scrollY = 0, 0
	bg.zIndex = 1
	self.bg = bg
	self.bgX = bg.x

	-- a dark panel behind the preview
	local panel = Instance.new("Frame")
	panel.Name = "PreviewPanel"
	panel.BackgroundColor3 = Color3.new(0, 0, 0)
	panel.BackgroundTransparency = 0.55
	panel.BorderSizePixel = 0
	panel.Position = UDim2.fromScale(840 / GAME_W, 100 / GAME_H)
	panel.Size = UDim2.fromScale(420 / GAME_W, 600 / GAME_H)
	panel.ZIndex = 2
	panel.Parent = layer
	self.panel = panel

	self.title = AtlasText.new(layer, 40, 20, "MULTIPLAYER", "bold")
	self.title.zIndex = 5

	self.rows = {}
	for i, row in ROWS do
		local y = 120 + (i - 1) * 70
		local t = AtlasText.new(layer, 60, y, row.label, "bold")
		t.zIndex = 5
		local value = nil
		if row.list then
			value = BitmapText.label("vcr-bmp")
			value.Gutter = 0
			value.Outline = 2
			value.TextSize = 28
			value.TextColor3 = Color3.new(1, 1, 1)
			value.TextXAlignment = Enum.TextXAlignment.Left
			value.TextYAlignment = Enum.TextYAlignment.Center
			value.ZIndex = 6
			value.Position = UDim2.fromScale((80 + t:getWidth()) / GAME_W, (y + 34) / GAME_H)
			value.Size = UDim2.fromScale(0, 0)
			value.Parent = layer
		end
		self.rows[i] = { def = row, text = t, value = value }
	end

	-- the status line (searching, found)
	local status = BitmapText.label("vcr-bmp")
	status.Gutter = 0
	status.Outline = 2
	status.TextSize = 32
	status.TextColor3 = Color3.fromRGB(255, 230, 120)
	status.TextXAlignment = Enum.TextXAlignment.Center
	status.TextYAlignment = Enum.TextYAlignment.Center
	status.ZIndex = 20
	status.Position = UDim2.fromScale(0.5, 0.62)
	status.Size = UDim2.fromScale(0, 0)
	status.Text = ""
	status.Parent = layer
	self.status = status

	local dim = Instance.new("Frame")
	dim.Name = "SearchDim"
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 0.35
	dim.BorderSizePixel = 0
	dim.Size = UDim2.fromScale(1, 1)
	dim.ZIndex = 15
	dim.Visible = false
	dim.Parent = layer
	self.dim = dim

	self:refreshValues()
	self:buildPreview()

	table.insert(
		self.handles,
		Net.on("status", function(d: any)
			if self.mode == "searching" and type(d) == "table" and type(d.text) == "string" and d.text ~= "" then
				self.statusText = d.text
			end
		end)
	)
	table.insert(
		self.handles,
		Net.on("match", function(d: any)
			self:onMatch(d)
		end)
	)

	-- came over from another server to play someone there: the server pairs us on arrival
	local arrived = self.args.arrived
	if arrived then
		if type(arrived) == "table" and arrived.loadout then
			saved = VersusConfig.cleanLoadout(arrived.loadout)
			self.loadout = saved
			self:refreshValues()
			self:buildPreview()
		end
		self:startSearching("JOINING YOUR OPPONENT", false)
	end
	self:render()
end

------------------------------------------------------------------------
-- the picks
------------------------------------------------------------------------

function Versus:refreshValues()
	for i, r in self.rows do
		r.text.alpha = if i == self.selected then 1 else 0.6
		if r.value then
			local id = self.loadout[r.def.id]
			r.value.Text = "< " .. VersusConfig.nameOf(r.def.list, id) .. " >"
			r.value.TextColor3 = if i == self.selected then Color3.fromRGB(255, 230, 120) else Color3.new(1, 1, 1)
		end
	end
end

function Versus:change(delta: number)
	local row = self.rows[self.selected].def
	if not row.list then
		return
	end
	local list = row.list
	local index = 1
	for i, e in list do
		if e.id == self.loadout[row.id] then
			index = i
		end
	end
	index = (index - 1 + delta) % #list + 1
	self.loadout[row.id] = list[index].id
	Audio.playOnce("scrollMenu", 0.4)
	self:refreshValues()
	if row.id == "character" or row.id == "noteskin" or row.id == "splash" then
		self:buildPreview()
	end
	Net.send("loadout", self.loadout)
end

-- the character dancing, the note skin's receptors and now and then a splash
function Versus:buildPreview()
	self:clearPreview()
	local ok, c = pcall(Character.new, self.layer, self.loadout.character, "boy")
	if ok and c then
		c:placeOnStage({ position = { 1050, 470 }, scale = 1 })
		local h = c.height or 400
		local w = c.width or 400
		local scale = math.min(1, 330 / math.max(h, 1), 380 / math.max(w, 1))
		if scale < 1 then
			c:setScale(c.scale * scale)
		end
		-- feet on the panel's floor, in the middle
		c.x = 1050 - (c.width or 0) / 2
		c.y = 470 - (c.height or 0)
		c.zIndex = 4
		self.char = c
	end
	local line = Strumline.new(self.layer, true, 1, {}, self.loadout.noteskin)
	line:setSplashStyle(self.loadout.splash)
	line:setPosition(846, 520)
	for _, st in line.strums do
		st.alpha = 1
	end
	self.line = line
	self.splashTimer = 0.3
end

function Versus:clearPreview()
	if self.char then
		self.char:destroy()
		self.char = nil
	end
	if self.line then
		self.line:destroy()
		self.line = nil
	end
end

------------------------------------------------------------------------
-- quick match
------------------------------------------------------------------------

function Versus:startSearching(text: string, send: boolean)
	self.mode = "searching"
	self.statusText = text
	self.dim.Visible = true
	if not self.searchTitle then
		self.searchTitle = AtlasText.new(self.layer, 0, GAME_H * 0.4, "SEARCHING", "bold")
		self.searchTitle.zIndex = 20
		self.searchTitle:screenCenterX()
	end
	if send then
		Net.send("quick", self.loadout)
	end
end

function Versus:stopSearching()
	self.mode = "menu"
	self.dim.Visible = false
	self.status.Text = ""
	if self.searchTitle then
		self.searchTitle:destroy()
		self.searchTitle = nil
	end
end

function Versus:onMatch(d: any)
	if self.mode == "found" or type(d) ~= "table" then
		return
	end
	self.mode = "found"
	local them = type(d.them) == "table" and d.them or {}
	local theirs = VersusConfig.cleanLoadout(them)
	local themName = if type(them.name) == "string" then string.sub(them.name, 1, 20) else "Opponent"
	if self.searchTitle then
		self.searchTitle:destroy()
	end
	self.dim.Visible = true
	self.searchTitle = AtlasText.new(self.layer, 0, GAME_H * 0.4, "VS " .. string.upper(themName), "bold")
	self.searchTitle.zIndex = 20
	self.searchTitle:screenCenterX()
	self.statusText = VersusConfig.nameOf(VersusConfig.SONGS, d.song)
	Audio.playOnce("confirmMenu", 0.7)
	local song = if type(d.song) == "string" then d.song else self.loadout.song
	local args = {
		songId = song,
		difficulty = "hard",
		variation = "default",
		versus = {
			side = if d.side == "opponent" then "opponent" else "player",
			stage = self.loadout.stage,
			startAt = tonumber(d.startAt) or (workspace:GetServerTimeNow() + 5),
			loadout = table.clone(self.loadout),
			me = {
				name = Net.localName(),
				character = self.loadout.character,
				noteskin = self.loadout.noteskin,
				splash = self.loadout.splash,
			},
			them = {
				name = themName,
				character = theirs.character,
				noteskin = theirs.noteskin,
				splash = theirs.splash,
			},
		},
	}
	self.clock:wait(1.5, function()
		local Play = require(PlayFolder :: ModuleScript) :: any
		self.manager:switch(Play, args)
	end)
end

------------------------------------------------------------------------

function Versus:update(dt: number)
	self.clock:update(dt)
	self.time += dt
	MobileControls.setMode("menu")
	-- the background drifts side to side
	self.bg.x = self.bgX + math.sin(self.time * 0.25) * 20

	if self.mode == "menu" then
		if Controls.justPressed("UI_UP") then
			self.selected = (self.selected - 2) % #self.rows + 1
			Audio.playOnce("scrollMenu", 0.4)
			self:refreshValues()
		elseif Controls.justPressed("UI_DOWN") then
			self.selected = self.selected % #self.rows + 1
			Audio.playOnce("scrollMenu", 0.4)
			self:refreshValues()
		elseif Controls.justPressed("UI_LEFT") then
			self:change(-1)
		elseif Controls.justPressed("UI_RIGHT") then
			self:change(1)
		elseif Controls.justPressed("ACCEPT") then
			local id = self.rows[self.selected].def.id
			if id == "quick" then
				Audio.playOnce("confirmMenu", 0.7)
				self:startSearching("LOOKING FOR AN OPPONENT", true)
			elseif id == "cpu" then
				Audio.playOnce("confirmMenu", 0.7)
				self:startSearching("GETTING THE CPU READY", false)
				local cpuChar = VersusConfig.CHARACTERS[math.random(1, #VersusConfig.CHARACTERS)]
				local skin = VersusConfig.NOTESKINS[math.random(1, #VersusConfig.NOTESKINS)]
				Net.bot(self.loadout, {
					name = "CPU",
					character = cpuChar.id,
					noteskin = skin.id,
					splash = skin.id,
				})
			elseif id == "back" then
				self:exit()
			else
				self:change(1)
			end
		elseif Controls.justPressed("BACK") then
			self:exit()
		end
	elseif self.mode == "searching" then
		if Controls.justPressed("BACK") then
			Audio.playOnce("cancelMenu", 0.6)
			Net.send("cancel")
			Net.botMatch = nil
			self:stopSearching()
		end
	end

	if self.mode ~= "menu" then
		local dots = string.rep(".", math.floor(self.time * 2) % 4)
		self.status.Text = (self.statusText or "") .. (if self.mode == "searching" then dots else "")
	end

	-- preview
	self.danceTimer -= dt
	if self.char then
		if self.danceTimer <= 0 then
			self.danceTimer = 0.5
			self.char:dance(true)
		end
		self.char:update(dt, 125)
	end
	if self.line then
		self.splashTimer -= dt
		if self.splashTimer <= 0 then
			self.splashTimer = 1.1
			local d = math.random(0, 3)
			self.line:playConfirm(d)
			self.line:playNoteSplash(d)
			if self.char then
				self.char:playSingAnimation(d, false)
				self.danceTimer = 0.6
			end
		end
		self.line:update(dt, 0)
	end
	self.title:update(dt)
	for _, r in self.rows do
		r.text:update(dt)
	end
	if self.searchTitle then
		self.searchTitle:update(dt)
	end
	self:render()
end

function Versus:render()
	self.bg:render(CAMERA)
	self.title:render(CAMERA)
	for _, r in self.rows do
		r.text:render(CAMERA)
	end
	if self.char then
		self.char:render(CAMERA)
	end
	if self.line then
		self.line:render(CAMERA)
	end
	if self.searchTitle then
		self.searchTitle:render(CAMERA)
	end
end

function Versus:exit()
	if self.exiting then
		return
	end
	self.exiting = true
	Audio.playOnce("cancelMenu", 0.6)
	local MainMenu = require(script.Parent.MainMenu) :: any
	self.manager:switch(MainMenu)
end

function Versus:destroy()
	for _, off in self.handles do
		off()
	end
	self:clearPreview()
	self.title:destroy()
	for _, r in self.rows do
		r.text:destroy()
		if r.value then
			r.value:Destroy()
		end
	end
	if self.searchTitle then
		self.searchTitle:destroy()
	end
	self.status:Destroy()
	self.dim:Destroy()
	self.panel:Destroy()
	self.bg:destroy()
end

return Versus
