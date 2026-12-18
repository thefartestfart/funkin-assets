--!strict
-- Conductor: Funkin's music clock (funkin.Conductor). Turns the music's position
-- into steps, beats and measures, with tempo changes, and says when a new one starts.
--
--   Conductor.instance:mapTimeChanges({ { t = 0, bpm = 102 } })
--   local stepHit, beatHit, measureHit = Conductor.instance:update(songPositionMs)
--
-- Times are in milliseconds, like the original. One shared instance, like
-- Conductor.instance, carries on between screens.

local Preferences = require(script.Parent.Preferences)

local DEFAULT_BPM = 100 -- Constants.DEFAULT_BPM
local STEPS_PER_BEAT = 4 -- Constants.STEPS_PER_BEAT

export type TimeChange = {
	t: number, -- time stamp (ms)
	bpm: number,
	n: number?, -- time signature numerator
	d: number?, -- time signature denominator
	bt: number?, -- beat time (filled in by mapTimeChanges)
}

local Conductor = {}
Conductor.__index = Conductor

local function roundDecimal(v: number, places: number): number
	local m = 10 ^ places
	return math.floor(v * m + 0.5) / m
end

function Conductor.new()
	local self = setmetatable({}, Conductor)
	self.timeChanges = {} :: { TimeChange }
	self.currentTimeChange = nil :: TimeChange?
	self.songPosition = 0
	self.currentStepTime = 0
	self.currentBeatTime = 0
	self.currentMeasureTime = 0
	self.currentStep = 0
	self.currentBeat = 0
	self.currentMeasure = 0
	self.bpmOverride = nil :: number?
	self.instrumentalOffset = 0
	return self
end

function Conductor:getBpm(): number
	if self.bpmOverride then
		return self.bpmOverride
	end
	local tc = self.currentTimeChange or self.timeChanges[1]
	return if tc then tc.bpm else DEFAULT_BPM
end

-- ms per beat
function Conductor:beatLengthMs(): number
	return 60000 / self:getBpm()
end

function Conductor:stepLengthMs(): number
	return self:beatLengthMs() / STEPS_PER_BEAT
end

function Conductor:beatsPerMeasure(): number
	local tc = self.currentTimeChange or self.timeChanges[1]
	local n = tc and tc.n or 4
	local d = tc and tc.d or 4
	return n / d * 4
end

function Conductor:stepsPerMeasure(): number
	return math.floor(self:beatsPerMeasure() * STEPS_PER_BEAT)
end

-- Same maths as Conductor.mapTimeChanges: each change's beat time follows from the one before.
function Conductor:mapTimeChanges(changes: { TimeChange }?)
	self.timeChanges = {}
	if not changes then
		return
	end
	local sorted = table.clone(changes)
	table.sort(sorted, function(a, b)
		return a.t < b.t
	end)
	for _, change in sorted do
		local c = table.clone(change)
		if c.t <= 0 then
			c.t = 0
			c.bt = 0
		elseif c.bt == nil then
			local prev = self.timeChanges[#self.timeChanges]
			if prev then
				c.bt = roundDecimal((prev.bt or 0) + ((c.t - prev.t) * prev.bpm / 60000), 4)
			else
				c.bt = c.t * c.bpm / 60000
			end
		end
		table.insert(self.timeChanges, c)
	end
	self.currentTimeChange = self.timeChanges[1]
end

function Conductor:forceBpm(bpm: number?)
	self.bpmOverride = bpm
end

-- instrumentalOffset + formatOffset + globalOffset, like the original. The global
-- offset is the player's "Offset (Global)" from the lag adjustment page.
function Conductor:combinedOffset(): number
	return self.instrumentalOffset + Preferences.globalOffset
end

-- Returns stepHit, beatHit, measureHit: true when a new one started this update.
function Conductor:update(songPos: number, applyOffsets: boolean?): (boolean, boolean, boolean)
	local pos = songPos + (if applyOffsets == false then 0 else self:combinedOffset())

	local oldMeasure, oldBeat, oldStep = self.currentMeasure, self.currentBeat, self.currentStep
	self.songPosition = pos

	self.currentTimeChange = self.timeChanges[1]
	if pos > 0 then
		for _, tc in self.timeChanges do
			if pos >= tc.t then
				self.currentTimeChange = tc
			else
				break
			end
		end
	end

	local tc = self.currentTimeChange
	local stepLength = self:stepLengthMs()
	if tc and self.bpmOverride == nil and pos > 0 then
		self.currentStepTime = roundDecimal(((tc.bt or 0) * STEPS_PER_BEAT) + (pos - tc.t) / stepLength, 6)
	else
		self.currentStepTime = roundDecimal(pos / stepLength, 4)
	end
	self.currentBeatTime = self.currentStepTime / STEPS_PER_BEAT
	self.currentMeasureTime = self.currentStepTime / self:stepsPerMeasure()
	self.currentStep = math.floor(self.currentStepTime)
	self.currentBeat = math.floor(self.currentBeatTime)
	self.currentMeasure = math.floor(self.currentMeasureTime)

	return self.currentStep ~= oldStep, self.currentBeat ~= oldBeat, self.currentMeasure ~= oldMeasure
end

-- Time (ms) at which a beat starts, using the tempo changes.
function Conductor:getBeatTimeInMs(beat: number): number
	if #self.timeChanges == 0 then
		return beat * self:beatLengthMs()
	end
	local tc = self.timeChanges[1]
	for _, c in self.timeChanges do
		if beat >= (c.bt or 0) then
			tc = c
		else
			break
		end
	end
	return tc.t + (beat - (tc.bt or 0)) * 60000 / tc.bpm
end

function Conductor:getStepTimeInMs(step: number): number
	return self:getBeatTimeInMs(step / STEPS_PER_BEAT)
end

function Conductor:getTimeInSteps(ms: number): number
	if #self.timeChanges == 0 then
		return ms / self:stepLengthMs()
	end
	local tc = self.timeChanges[1]
	for _, c in self.timeChanges do
		if ms >= c.t then
			tc = c
		else
			break
		end
	end
	return (tc.bt or 0) * STEPS_PER_BEAT + (ms - tc.t) / (60000 / tc.bpm / STEPS_PER_BEAT)
end

Conductor.instance = Conductor.new()
Conductor.DEFAULT_BPM = DEFAULT_BPM
Conductor.STEPS_PER_BEAT = STEPS_PER_BEAT

return Conductor
