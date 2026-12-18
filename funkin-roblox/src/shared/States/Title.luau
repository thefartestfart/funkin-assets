--!strict
-- Title: a line-by-line port of Funkin's TitleState (funkin.ui.title).
-- Source read: FunkinCrew/Funkin, game version 0.8.7 (commit 94ee0f2, Nov 2026).
--
-- What it does, same as the original:
--  * First time: waits 1 s, starts freakyMenu from silence (fades up over 4 s),
--    then plays the intro on the beat (102 bpm): "The Funkin Crew Inc / presents",
--    "In association with / newgrounds" with the Newgrounds logo, a random pair of
--    lines from introText.txt, then "Friday / Night / Funkin" and a white flash.
--  * Then the logo bumps on every beat and Girl dances left/right.
--  * Enter (or a tap): the "press enter" text flashes, white flash, confirmMenu,
--    and 2 s later the main menu. Pressing again skips the wait.
--  * Enter during the intro skips straight to the title.
--  * Coming back from the main menu skips the intro.
--  * The secret code (left right left right up down up down) plays Girl's ringtone.
--
-- Left out: the colour-shift shader (Left/Right changes the colours in the original)
-- because Roblox images can't change hue, closing the game with Back, the
-- Newgrounds medal, and the attract-mode video.

local Funkin = script.Parent.Parent
local Engine = Funkin.Engine
local AnimateSprite = require(Engine.AnimateSprite)
local Assets = require(Engine.Assets)
local AtlasText = require(Engine.AtlasText)
local Audio = require(Engine.Audio)
local Canvas = require(Engine.Canvas)
local Clock = require(Engine.Clock)
local Conductor = require(Engine.Conductor)
local Controls = require(Engine.Controls)
local ScreenFx = require(Engine.ScreenFx)
local Sprite = require(Engine.Sprite)

local GAME_W, GAME_H = Canvas.WIDTH, Canvas.HEIGHT
local WHITE = Color3.new(1, 1, 1)

-- static var initialized
local initialized = false

-- FlxDirectionFlags: LEFT, RIGHT, LEFT, RIGHT, UP, DOWN, UP, DOWN
local CHEAT = { "LEFT", "RIGHT", "LEFT", "RIGHT", "UP", "DOWN", "UP", "DOWN" }

local Title = {}
Title.__index = Title
Title.persistentUpdate = true

local function trim(s: string): string
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

-- getIntroTextMeh(): every non-empty line of introText.txt, split on "--"
local function getIntroTextMeh(): { { string } }
	local fullText = Assets.getText("introText")
	local result = {}
	if fullText then
		for line in string.gmatch(fullText, "[^\n]+") do
			local parts = {}
			local rest = line
			while true do
				local i = string.find(rest, "--", 1, true)
				if not i then
					table.insert(parts, rest)
					break
				end
				table.insert(parts, string.sub(rest, 1, i - 1))
				rest = string.sub(rest, i + 2)
			end
			table.insert(result, parts)
		end
	end
	if #result == 0 then
		-- stand-in until introText.txt is converted
		result = { { "intro text", "goes here" } }
	end
	return result
end

function Title.new(manager, _args: any?)
	local self = setmetatable({}, Title)
	self.manager = manager
	self.clock = Clock.new()
	self.camera = { scrollX = 0, scrollY = 0 }
	self.transitioning = false
	self.skippedIntro = false
	self.danceLeft = false
	self.lastBeat = 0
	self.cheatPos = 1
	self.cheatActive = false
	self.started = false
	local lines = getIntroTextMeh()
	self.curWacky = lines[math.random(1, #lines)]
	return self
end

function Title:create(layer: Frame)
	self.layer = layer
	self.fx = ScreenFx.new(layer, 5000)
	if not initialized then
		self.clock:wait(1, function()
			self:startIntro()
		end)
	else
		self:startIntro()
	end
end

function Title:playMenuMusic()
	local shouldFadeIn = Audio.music == nil
	Audio.playMusic("freakyMenu", { startingVolume = 0, overrideExisting = true, restartTrack = false })
	if shouldFadeIn then
		Audio.fadeIn(4, 0, 1)
	end
end

local function solid(parent: Instance, name: string, zIndex: number): Frame
	-- FunkinSprite(-1).makeSolidColor(FlxG.width + 2, FlxG.height, BLACK), screenCenter()
	local f = Instance.new("Frame")
	f.Name = name
	f.BorderSizePixel = 0
	f.BackgroundColor3 = Color3.new(0, 0, 0)
	f.Position = UDim2.fromScale(-1 / GAME_W, 0)
	f.Size = UDim2.fromScale((GAME_W + 2) / GAME_W, 1)
	f.ZIndex = zIndex
	f.Parent = parent
	return f
end

function Title:startIntro()
	local layer = self.layer
	if not initialized or Audio.music == nil then
		self:playMenuMusic()
	end
	self.started = true

	self.bg = solid(layer, "TitleBG", 1)

	local logoBl = Sprite.atlas(layer, "logoBumpin", "FRIDAY NIGHT FUNKIN'", Vector2.new(939, 703))
	logoBl.x, logoBl.y = -150, -100
	logoBl:addByPrefix("bump", "logo bumpin", 24)
	logoBl:play("bump")
	logoBl:updateHitbox()
	logoBl.zIndex = 2
	self.logoBl = logoBl

	local girlDance = Sprite.atlas(layer, "girlDanceTitle", "GIRL", Vector2.new(721, 662))
	girlDance.x, girlDance.y = GAME_W * 0.4, GAME_H * 0.07
	local left = { 30 }
	for i = 0, 14 do
		table.insert(left, i)
	end
	local right = {}
	for i = 15, 29 do
		table.insert(right, i)
	end
	girlDance:addByIndices("danceLeft", "girlDance", left, "", 24, false)
	girlDance:addByIndices("danceRight", "girlDance", right, "", 24, false)
	girlDance.zIndex = 3
	self.girlDance = girlDance

	local titleText = AnimateSprite.new(layer, "title-screen-text", "PRESS ENTER TO BEGIN", Vector2.new(1480.25, 80.45))
	titleText.x, titleText.y = 100, GAME_H * 0.8
	titleText:addByFrameLabel("idle", "Idle", 24)
	titleText:addByFrameLabel("press", "Confirm", 24)
	titleText:play("idle")
	titleText:updateHitbox()
	titleText.zIndex = 4
	self.titleText = titleText

	-- credGroup: black screen, Newgrounds logo, intro text (only the first time)
	if not initialized then
		self.credGroup = true
		self.blackScreen = solid(layer, "BlackScreen", 5)
		self.textGroup = {} :: { any }
	end

	local ngSpr
	local roll = math.random()
	if roll < 0.01 then
		ngSpr = Sprite.image(layer, "newgrounds_logo_classic", Color3.fromRGB(255, 190, 40), Vector2.new(419, 268))
		ngSpr.y = GAME_H * 0.52
	elseif math.random() < 0.3 then
		ngSpr = Sprite.atlas(layer, "newgrounds_logo_animated", "NEWGROUNDS", Vector2.new(600, 591))
		ngSpr:addByIndices("idle", "", { 0, 1 }, "", 4)
		ngSpr:play("idle")
		ngSpr.y = GAME_H * 0.52
		ngSpr:setGraphicSize(math.floor(ngSpr.frameWidth * 0.55))
		ngSpr.y += 25
	else
		ngSpr = Sprite.image(layer, "newgrounds_logo", Color3.fromRGB(255, 190, 40), Vector2.new(362, 350))
		ngSpr.y = GAME_H * 0.52
		ngSpr:setGraphicSize(math.floor(ngSpr.frameWidth * 0.8))
	end
	ngSpr.visible = false
	ngSpr.zIndex = 6
	ngSpr:updateHitbox()
	ngSpr.x = (GAME_W - ngSpr.width) / 2 -- screenCenter(X)
	self.ngSpr = ngSpr

	if initialized then
		self:skipIntro()
	else
		initialized = true
	end
end

------------------------------------------------------------------------
-- intro text
------------------------------------------------------------------------

function Title:createCoolText(lines: { string })
	if not self.credGroup or not self.textGroup then
		return
	end
	for i, line in lines do
		local money = AtlasText.new(self.layer, 0, 0, line, "bold")
		money:screenCenterX()
		money.y += ((i - 1) * 60) + 200
		money.zIndex = 7
		table.insert(self.textGroup, money)
	end
end

function Title:addMoreText(text: string)
	if not self.credGroup or not self.textGroup then
		return
	end
	local coolText = AtlasText.new(self.layer, 0, 0, trim(text), "bold")
	coolText:screenCenterX()
	coolText.y += (#self.textGroup * 60) + 200
	coolText.zIndex = 7
	table.insert(self.textGroup, coolText)
end

function Title:deleteCoolText()
	if not self.credGroup or not self.textGroup then
		return
	end
	for _, t in self.textGroup do
		t:destroy()
	end
	table.clear(self.textGroup)
end

function Title:beatHit()
	local beat = Conductor.instance.currentBeat
	if not self.skippedIntro then
		if beat > self.lastBeat then
			for i = self.lastBeat, beat - 1 do
				local n = i + 1
				if n == 1 then
					self:createCoolText({ "The", "Funkin Crew Inc" })
				elseif n == 3 then
					self:addMoreText("presents")
				elseif n == 4 then
					self:deleteCoolText()
				elseif n == 5 then
					self:createCoolText({ "In association", "with" })
				elseif n == 7 then
					self:addMoreText("newgrounds")
					if self.ngSpr then
						self.ngSpr.visible = true
					end
				elseif n == 8 then
					self:deleteCoolText()
					if self.ngSpr then
						self.ngSpr.visible = false
					end
				elseif n == 9 then
					self:createCoolText({ self.curWacky[1] or "" })
				elseif n == 11 then
					self:addMoreText(self.curWacky[2] or "")
				elseif n == 12 then
					self:deleteCoolText()
				elseif n == 13 then
					self:addMoreText("Friday")
				elseif n == 14 then
					-- easter egg for when the game is trending with the wrong spelling
					if self.curWacky[1] == "trending" then
						self:addMoreText("Nigth")
					else
						self:addMoreText("Night")
					end
				elseif n == 15 then
					self:addMoreText("Funkin")
				elseif n == 16 then
					self:skipIntro()
				end
			end
		end
		self.lastBeat = beat
	end

	if self.skippedIntro then
		if self.logoBl then
			self.logoBl:play("bump", true)
		end
		self.danceLeft = not self.danceLeft
		if self.girlDance then
			if self.danceLeft then
				self.girlDance:play("danceRight")
			else
				self.girlDance:play("danceLeft")
			end
		end
	end
end

function Title:skipIntro()
	if not self.skippedIntro then
		if self.ngSpr then
			self.ngSpr:destroy()
			self.ngSpr = nil
		end
		self.fx:flash(WHITE, if initialized then 1 else 4)
		if self.credGroup then
			self:deleteCoolText()
			if self.blackScreen then
				self.blackScreen:Destroy()
				self.blackScreen = nil
			end
			self.credGroup = nil
			self.textGroup = nil
		end
		self.skippedIntro = true
	end
end

------------------------------------------------------------------------
-- update
------------------------------------------------------------------------

function Title:moveToMainMenu()
	local MainMenu = require(script.Parent.MainMenu) :: any
	self.manager:switch(MainMenu)
end

function Title:codePress(dir: string)
	if dir == CHEAT[self.cheatPos] then
		self.cheatPos += 1
		if self.cheatPos > #CHEAT then
			self:startCheat()
		end
	else
		self.cheatPos = 1
	end
end

function Title:cheatCodeMeh()
	if Controls.justPressed("UI_DOWN") then
		self:codePress("DOWN")
	end
	if Controls.justPressed("UI_UP") then
		self:codePress("UP")
	end
	if Controls.justPressed("UI_LEFT") then
		self:codePress("LEFT")
	end
	if Controls.justPressed("UI_RIGHT") then
		self:codePress("RIGHT")
	end
end

function Title:startCheat()
	self.cheatActive = true
	Audio.playMusic("girlsRingtone", { startingVolume = 0, overrideExisting = true, restartTrack = true })
	Audio.fadeIn(4, 0, 1)
	self.fx:flash(WHITE, 1)
	Audio.playOnce("confirmMenu", 0.7)
end

function Title:update(dt: number)
	self.clock:update(dt)

	local _, beatHit = Conductor.instance:update(Audio.musicTime())
	if beatHit and self.started then
		self:beatHit()
	end

	local pressedEnter = Controls.justPressed("ENTER") or Controls.justPressed("TAP")

	-- If you spam Enter, we should skip the transition.
	if pressedEnter and self.transitioning and self.skippedIntro then
		self:moveToMainMenu()
	end

	if pressedEnter and not self.transitioning and self.skippedIntro then
		self.titleText:play("press")
		self.fx:flash(WHITE, 1)
		Audio.playOnce("confirmMenu", 0.7)
		self.transitioning = true
		self.clock:wait(2, function()
			self:moveToMainMenu()
		end)
	end
	if pressedEnter and not self.skippedIntro and initialized and self.started then
		self:skipIntro()
	end

	local music = Audio.music
	if music and music.Volume < 0.8 and initialized then
		music.Volume += 0.5 * dt
	end

	if not self.cheatActive and self.skippedIntro then
		self:cheatCodeMeh()
	end

	-- super.update: animations (the sprites exist once the intro has started)
	if self.started then
		self.logoBl:update(dt)
		self.girlDance:update(dt)
		self.titleText:update(dt)
		if self.ngSpr then
			self.ngSpr:update(dt)
		end
	end
	if self.textGroup then
		for _, t in self.textGroup do
			t:update(dt)
		end
	end
	self.fx:update(dt)
	self:render()
end

function Title:render()
	if not self.started then
		return
	end
	local cam = self.camera
	self.logoBl:render(cam)
	self.girlDance:render(cam)
	self.titleText:render(cam)
	if self.ngSpr then
		self.ngSpr:render(cam)
	end
	if self.textGroup then
		for _, t in self.textGroup do
			t:render(cam)
		end
	end
end

function Title:destroy()
	self.clock:clear()
end

return Title
