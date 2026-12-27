--!strict
-- The Miku mod (a Kade Engine mod; its PlayState and GameOverSubstate read back from the mod's program
-- and rewritten by hand). Its stages are mikuExpo, mikuExpoVoca, mikuConcert, mikuTutorial and mikuStage
-- (tools/miku_convert.py makes them).
--
--   * the song's title card slides in from the right when the countdown starts and away on "go"
--   * the expo starts dark, with a spotlight on the stage and the dancing lights, until "go"
--     (in Voca the dark edges stay on for the whole song)
--   * the camera bumps: every 4 beats, every beat in Loid's last part (beats 432 to 491) and in
--     Voca's two loud parts (116 to 179 and 244 to 307, harder); the bumps only start once the
--     opponent sings, and never in Tutorial. In Endurance's first 67 beats they don't ease back, so
--     the camera creeps in
--   * the zooms and fades at set beats: Loid 494 and 496, Endurance 198, 200, 230, 264 and 266,
--     and the fade to black at the end of Voca (beat 312)
--   * the crowd bops, cheers from set beats on if your accuracy is over 50% (with the cheering
--     sound), and in the expo groans ("Awww") when you miss; the concert fans bop; the dancing
--     lights take turns each beat; the chance-time sign plays on Endless's beat 361
--   * the "Perfect" popup at set beats
--
-- Endless's lyrics are "Lyrics" chart events (LyricsEvent.luau). Miku's game over sounds are picked
-- in Play's DEATH_SUFFIXES.

local Funkin = script.Parent.Parent.Parent
local Sprite = require(Funkin.Engine.Sprite)
local Assets = require(Funkin.Engine.Assets)
local Audio = require(Funkin.Engine.Audio)
local Clock = require(Funkin.Engine.Clock)
local Names = require(Funkin.Engine.Names)
local Preferences = require(Funkin.Engine.Preferences)

local Ease = Clock.Ease :: any

local PERFECT_SHEET = "shared/miku/stage/chance/Perfect"
local CARD_SHEET = "shared/miku/stage/Songs/songstart"
local MAX_RELATIVE_CAM_ZOOM = 1.35

-- the card each song shows (Chug and Infinite are the mod's secret songs)
local CARDS = {
	["tutorial-miku"] = "Tutorial",
	loid = "Loid",
	endurance = "Endurance",
	voca = "Voca",
	["endless-miku"] = "Endless",
	popipo = "PoPiPo",
	aishite = "Aishite",
	siu = "SIU",
	disappearance = "Disappearance",
	chug = "Secret",
	infinite = "Secret",
}
-- the beat each song's "Perfect" pops up on
local PERFECT_BEATS: { [string]: { number } } = {
	["tutorial-miku"] = { 113 },
	loid = { 566 },
	endurance = { 269 },
	voca = { 324 },
	["endless-miku"] = { 361 },
	popipo = { 245 },
	aishite = { 135 },
	siu = { 263 },
	disappearance = { 389 },
}
-- the crowd cheers (and its sound plays) on this beat when your accuracy is over 50%, and keeps
-- cheering after it
local CHEER_FROM = { loid = 566, endurance = 269, voca = 311 }
local CROWD_SOUND_BEAT = { loid = 566, endurance = 269, voca = 312 }

local Miku = {}
Miku.__index = Miku

local function findProp(stage: any, name: string): any?
	local found = nil
	for _, p in stage.props or {} do
		if p.propName == name then
			found = p
		end
	end
	return found
end

function Miku.wants(play: any): boolean
	if play.customVersus then
		return false
	end
	local stageId = Names.clean(play.stage.id or "")
	return string.sub(stageId, 1, 4) == "miku"
end

function Miku.new(play: any): any
	local self = setmetatable({}, Miku) :: any
	self.play = play
	self.stage = play.stage
	self.clock = play.clock
	self.song = play.songId or ""
	self.stageId = Names.clean(play.stage.id or "")
	self.crowd = findProp(play.stage, "crowd")
	self.fans = findProp(play.stage, "fans")
	self.spotlight = findProp(play.stage, "spotlight")
	self.focusLight = findProp(play.stage, "focusLight")
	self.blackSoCool = findProp(play.stage, "blackSoCool")
	self.hell = findProp(play.stage, "hell")
	self.chance = findProp(play.stage, "chance")
	self.tweens = {}
	self.lastBeat = nil :: number?

	if Assets.hasData("Atlases", PERFECT_SHEET) then
		local s = Sprite.atlas(play.hudLayer, PERFECT_SHEET, "PERFECT")
		s:addByPrefix("perfect", "Perfect", 24, false)
		s:play("perfect", true)
		-- the mod calls screenCenter() on it: (1280 - 1162) / 2, (720 - 394) / 2
		s.x, s.y = 59, 163
		s.zIndex = 1400
		s.visible = false
		s.onFinish = function()
			s.visible = false
		end
		self.perfect = s
	end
	local card = CARDS[self.song]
	if card and Assets.hasData("Atlases", CARD_SHEET) then
		local s = Sprite.atlas(play.hudLayer, CARD_SHEET, "SONG")
		s:addByPrefix("card", card, 24, false)
		s:play("card", true)
		s.zIndex = 1400
		self.card = s
	end
	return self
end

function Miku:prefetch()
	Assets.prefetch("Atlases", PERFECT_SHEET)
	Assets.prefetch("Atlases", CARD_SHEET)
end

function Miku:tween(
	object: any,
	props: { [string]: number },
	duration: number,
	ease: any,
	onComplete: any?,
	delay: number?
)
	local h = self.clock:tweenProps(object, props, duration, ease, onComplete, delay)
	table.insert(self.tweens, h)
	return h
end

-- the song starts over (or for the first time): the stage as PlayState.create leaves it
function Miku:reset()
	for _, h in self.tweens do
		h:cancel()
	end
	table.clear(self.tweens)
	local play = self.play
	self.lastBeat = nil
	self.camZooming = false
	self.creepZoom = 0
	-- the mod's own bumps take the place of the usual every-4-beats one
	play.cameraZoomRate = 0
	play.currentCameraZoom = play.stageZoom
	if self.spotlight then
		self.spotlight.visible = true
		self.spotlight.alpha = 1
		self.spotlight:play("light1", true)
	end
	if self.focusLight then
		self.focusLight.visible = true
		self.focusLight.alpha = 1
	end
	if self.hell then
		self.hell.visible = true
		self.hell.alpha = 1
	end
	if self.blackSoCool then
		self.blackSoCool.visible = true
		self.blackSoCool.alpha = 0
	end
	if self.crowd then
		self.crowd:play("dance", true)
	end
	if self.chance and self.chance:hasAnimation("deeznuts") then
		-- the sign shows its first frame until beat 361
		self.chance:play("deeznuts", true)
		self.chance.paused = true
	end
	if self.perfect then
		self.perfect.visible = false
	end
	if self.card then
		-- FlxSprite.new(500, 0): the card slides in from the right
		self.card.x, self.card.y = 500, 0
		self.card.alpha = 0
		self.card.visible = false
	end
end

-- PlayState.startCountdown: the card fades in; on "go" the lights come up and the card slides away
function Miku:countdownStep(stepNo: number)
	local card = self.card
	if stepNo == 0 and card then
		card.visible = true
		card.alpha = 0
		card.x = 500
		self:tween(card, { alpha = 1, x = 0 }, 0.5, Ease.quartInOut, nil, 0.2)
	elseif stepNo == 3 then
		if self.spotlight then
			self.spotlight.visible = false
		end
		if self.focusLight then
			self.focusLight.visible = false
		end
		-- (in Voca the same spot holds the dark edges, and they stay)
		if self.blackSoCool then
			self.blackSoCool.visible = false
		end
		if card then
			self:tween(card, { alpha = 0, x = card.x + 100 }, 0.5, Ease.quartInOut, function()
				card.visible = false
			end)
		end
	end
end

-- Kade's accuracy: each sick counts whole, a good three quarters, a bad half, a meh a quarter, a miss nothing
function Miku:accuracy(): number
	local t = self.play.tallies
	if not t then
		return 0
	end
	local played = t.sick + t.good + t.bad + t.meh + t.missed
	if played <= 0 then
		return 0
	end
	return (t.sick + t.good * 0.75 + t.bad * 0.5 + t.meh * 0.25) / played * 100
end

function Miku:bump(game: number, hud: number)
	local play = self.play
	if not Preferences.zoomCamera or play.camHUD.zoom >= MAX_RELATIVE_CAM_ZOOM then
		return
	end
	if self.song == "endurance" and (self.lastBeat or 0) < 67 then
		-- no easing back yet: the zoom builds up
		self.creepZoom += game
		play.currentCameraZoom += game
	else
		play.cameraBopMultiplier += game / math.max(play.currentCameraZoom, 0.01)
	end
	play.camHUD.zoom += hud
end

function Miku:zoomTo(target: number, duration: number)
	self:tween(self.play, { currentCameraZoom = target }, duration, Ease.quadInOut)
end

function Miku:beatHit(beat: number)
	local play = self.play
	local song = self.song
	local stageZoom = play.stageZoom or 0.8

	-- Endurance: from beat 67 the built-up zoom eases back like any bump
	if song == "endurance" and beat == 67 and self.creepZoom ~= 0 then
		local base = play.currentCameraZoom - self.creepZoom
		play.cameraBopMultiplier = play.cameraBopMultiplier * play.currentCameraZoom / math.max(base, 0.01)
		play.currentCameraZoom = base
		self.creepZoom = 0
	end

	-- the bumps
	if self.camZooming then
		if song == "loid" and beat >= 432 and beat <= 491 then
			self:bump(0.015, 0.03)
		elseif song == "voca" and ((beat >= 116 and beat < 180) or (beat >= 244 and beat < 308)) then
			self:bump(0.02, 0.05)
		elseif beat % 4 == 0 then
			self:bump(0.015, 0.03)
		end
	end

	-- zooms and fades at set beats
	local black, focus = self.blackSoCool, self.focusLight
	if song == "loid" then
		if beat == 494 then
			self:zoomTo(stageZoom + 0.3, 0.2)
		elseif beat == 496 then
			self:zoomTo(0.8, 0.2)
		end
	elseif song == "voca" and beat == 312 and black then
		black.visible = true
		black.alpha = 0
		self:tween(black, { alpha = 1 }, 2.5, Ease.quartInOut)
	elseif song == "endurance" then
		if beat == 198 and black then
			black.visible = true
			black.alpha = 0
			self:tween(black, { alpha = 1 }, 0.3, Ease.quartInOut)
		elseif beat == 200 then
			if focus then
				focus.visible = true
				focus.alpha = 1
			end
			if black then
				self:tween(black, { alpha = 0 }, 7.5, Ease.quartInOut)
			end
			self:zoomTo(stageZoom + 0.3, 7.5)
		elseif beat == 230 then
			self:zoomTo(0.8, 5.9)
		elseif beat == 264 then
			if black then
				black.visible = false
			end
			if focus then
				self:tween(focus, { alpha = 0 }, 0.4, Ease.quartInOut)
			end
		elseif beat == 266 and focus then
			focus.visible = false
		end
	end

	-- the crowd's cheer and the Perfect popup
	local acc = self:accuracy()
	if CROWD_SOUND_BEAT[song] == beat and acc > 50 then
		Audio.playOnce("miku_Crowd")
	end
	-- the mod shows "Perfect" only when you missed no note (PlayState checks misses == 0)
	local t = self.play.tallies
	local noMiss = t ~= nil and (t.missed or 0) == 0
	for _, b in PERFECT_BEATS[song] or {} do
		if b == beat and self.perfect and noMiss then
			self.perfect.visible = true
			self.perfect:play("perfect", true)
		end
	end
	if song == "endless-miku" and beat == 361 and self.chance then
		self.chance.paused = false
		self.chance:play("deeznuts", true)
	end

	-- the stage's beat
	if self.fans then
		self.fans:play("bop2", true)
	end
	if self.crowd then
		local from = CHEER_FROM[song]
		if from and acc > 50 and beat > from and self.crowd:hasAnimation("cheer") then
			self.crowd:play("cheer", true)
		else
			self.crowd:play("dance", true)
		end
	end
	if self.spotlight then
		self.spotlight:play(if beat % 2 == 1 then "light1" else "light2", true)
	end
end

function Miku:stepHit(_step: number) end

function Miku:onTime(beat: number, _step: number)
	local last = self.lastBeat
	if last == nil or beat < last or beat - last > 4 then
		last = beat - 1
	end
	for b = last + 1, beat do
		self.lastBeat = b
		if b >= 0 then
			self:beatHit(b)
		end
	end
	self.lastBeat = beat
end

-- Kade turns the camera bumps on when the opponent first sings (never in Tutorial)
function Miku:opponentNoteHit(_n: any)
	if self.song ~= "tutorial-miku" then
		self.camZooming = true
	end
end

function Miku:playerNoteHit(_n: any) end

-- noteMiss: in the expo the crowd groans
function Miku:playerNoteMiss(_n: any)
	if self.stageId == "mikuExpo" then
		Audio.playOnce("miku_Awww")
		if self.crowd and self.crowd:hasAnimation("miss") then
			self.crowd:play("miss", true)
		end
	end
end

function Miku:songEvent(_e: any) end

function Miku:update(dt: number, _songPos: number)
	if self.perfect and self.perfect.visible then
		self.perfect:update(dt)
	end
	if self.card and self.card.visible then
		self.card:update(dt)
	end
end

function Miku:render(_camera: any) end

function Miku:renderHud(camera: any)
	for _, s in { self.card, self.perfect } do
		if s then
			s:render(camera)
		end
	end
end

function Miku:setVisible(on: boolean)
	for _, s in { self.card, self.perfect } do
		if s and s.gui then
			s.gui.Visible = on and s.visible ~= false and s.alpha > 0
		end
	end
end

function Miku:destroy()
	for _, h in self.tweens do
		h:cancel()
	end
	table.clear(self.tweens)
	for _, s in { self.card, self.perfect } do
		if s then
			s:destroy()
		end
	end
	self.card, self.perfect = nil, nil
end

return Miku
