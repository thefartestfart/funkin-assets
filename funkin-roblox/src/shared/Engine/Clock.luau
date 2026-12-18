--!strict
-- Clock: timers, tweens and flicker, driven by one update(dt) per frame.
-- Mirrors how HaxeFlixel's FlxTimer, FlxTween and FlxFlicker behave in Funkin,
-- so the menu's timings come out the same as the original game.

local Clock = {}
Clock.__index = Clock

export type Handle = {
	cancel: (self: Handle) -> (),
	active: boolean,
}

-- Easing functions (same formulas as flixel.tweens.FlxEase)
local BACK_OVERSHOOT = 1.70158
Clock.Ease = {
	linear = function(t: number): number
		return t
	end,
	quadOut = function(t: number): number
		return -t * (t - 2)
	end,
	quadIn = function(t: number): number
		return t * t
	end,
	quartOut = function(t: number): number
		t -= 1
		return 1 - t * t * t * t
	end,
	backOut = function(t: number): number
		t -= 1
		return t * t * ((BACK_OVERSHOOT + 1) * t + BACK_OVERSHOOT) + 1
	end,
	sineOut = function(t: number): number
		return math.sin(t * math.pi / 2)
	end,
	sineInOut = function(t: number): number
		return -math.cos(math.pi * t) / 2 + 0.5
	end,
	expoIn = function(t: number): number
		return if t == 0 then 0 else math.pow(2, 10 * (t - 1))
	end,
	expoOut = function(t: number): number
		return if t == 1 then 1 else 1 - math.pow(2, -10 * t)
	end,
	quintOut = function(t: number): number
		t -= 1
		return t * t * t * t * t + 1
	end,
	circOut = function(t: number): number
		t -= 1
		return math.sqrt(1 - t * t)
	end,
	circIn = function(t: number): number
		return -(math.sqrt(1 - t * t) - 1)
	end,
	cubeInOut = function(t: number): number
		if t <= 0.5 then
			return t * t * t * 4
		end
		t -= 1
		return 1 + t * t * t * 4
	end,
	circInOut = function(t: number): number
		if t <= 0.5 then
			return (math.sqrt(1 - t * t * 4) - 1) / -2
		end
		local u = t * 2 - 2
		return (math.sqrt(1 - u * u) + 1) / 2
	end,
}

-- The rest of FlxEase, so song events (camera, zoom, scroll speed) can name any of them
do
	local E = Clock.Ease :: any
	local ELASTIC_AMPLITUDE, ELASTIC_PERIOD = 1, 0.4
	local B1, B2, B3, B4, B5, B6 = 1 / 2.75, 2 / 2.75, 1.5 / 2.75, 2.5 / 2.75, 2.25 / 2.75, 2.625 / 2.75
	local more: { [string]: (number) -> number } = {
		quadInOut = function(t)
			return if t <= 0.5 then t * t * 2 else 1 - (t - 1) * (t - 1) * 2
		end,
		cubeIn = function(t)
			return t * t * t
		end,
		cubeOut = function(t)
			t -= 1
			return 1 + t * t * t
		end,
		quartIn = function(t)
			return t * t * t * t
		end,
		quartInOut = function(t)
			if t <= 0.5 then
				return t * t * t * t * 8
			end
			t = t * 2 - 2
			return (1 - t * t * t * t) / 2 + 0.5
		end,
		quintIn = function(t)
			return t * t * t * t * t
		end,
		quintInOut = function(t)
			t *= 2
			if t < 1 then
				return (t * t * t * t * t) / 2
			end
			t -= 2
			return (t * t * t * t * t + 2) / 2
		end,
		sineIn = function(t)
			return -math.cos(math.pi / 2 * t) + 1
		end,
		expoInOut = function(t)
			if t == 0 or t == 1 then
				return t
			end
			if t < 0.5 then
				return math.pow(2, 10 * (t * 2 - 1)) / 2
			end
			return (-math.pow(2, -10 * (t * 2 - 1)) + 2) / 2
		end,
		backIn = function(t)
			return t * t * ((BACK_OVERSHOOT + 1) * t - BACK_OVERSHOOT)
		end,
		backInOut = function(t)
			t *= 2
			if t < 1 then
				return t * t * (2.70158 * t - 1.70158) / 2
			end
			t -= 2
			return (1 + t * t * (2.70158 * t + 1.70158)) / 2 + 0.5
		end,
		bounceOut = function(t)
			if t < B1 then
				return 7.5625 * t * t
			elseif t < B2 then
				return 7.5625 * (t - B3) * (t - B3) + 0.75
			elseif t < B4 then
				return 7.5625 * (t - B5) * (t - B5) + 0.9375
			end
			return 7.5625 * (t - B6) * (t - B6) + 0.984375
		end,
		smoothStepIn = function(t)
			return 2 * (t / 2) * (t / 2) * (3 - 2 * (t / 2))
		end,
		smoothStepOut = function(t)
			return 2 * ((t / 2 + 0.5) * (t / 2 + 0.5) * (3 - 2 * (t / 2 + 0.5))) - 1
		end,
		smoothStepInOut = function(t)
			return t * t * (t * -2 + 3)
		end,
		smootherStepInOut = function(t)
			return t * t * t * (t * (t * 6 - 15) + 10)
		end,
		elasticIn = function(t)
			if t == 0 or t == 1 then
				return t
			end
			t -= 1
			return -(
				ELASTIC_AMPLITUDE
				* math.pow(2, 10 * t)
				* math.sin(
					(t - (ELASTIC_PERIOD / (2 * math.pi) * math.asin(1 / ELASTIC_AMPLITUDE)))
						* (2 * math.pi)
						/ ELASTIC_PERIOD
				)
			)
		end,
		elasticOut = function(t)
			if t == 0 or t == 1 then
				return t
			end
			return ELASTIC_AMPLITUDE
					* math.pow(2, -10 * t)
					* math.sin(
						(t - (ELASTIC_PERIOD / (2 * math.pi) * math.asin(1 / ELASTIC_AMPLITUDE)))
							* (2 * math.pi)
							/ ELASTIC_PERIOD
					)
				+ 1
		end,
		elasticInOut = function(t)
			if t < 0.5 then
				local u = t * 2 - 1
				return -0.5
					* (math.pow(2, 10 * u) * math.sin((u - (ELASTIC_PERIOD / 4)) * (2 * math.pi) / ELASTIC_PERIOD))
			end
			local u = t * 2 - 1
			return math.pow(2, -10 * u) * math.sin((u - (ELASTIC_PERIOD / 4)) * (2 * math.pi) / ELASTIC_PERIOD) * 0.5
				+ 1
		end,
	}
	more.bounceIn = function(t)
		return 1 - more.bounceOut(1 - t)
	end
	more.bounceInOut = function(t)
		return if t < 0.5 then (1 - more.bounceOut(1 - 2 * t)) / 2 else (1 + more.bounceOut(2 * t - 1)) / 2
	end
	for name, fn in more do
		if E[name] == nil then
			E[name] = fn
		end
	end
end

function Clock.new()
	local self = setmetatable({}, Clock)
	self._timers = {} :: { any }
	self._tweens = {} :: { any }
	self._flickers = {} :: { [any]: any }
	self._propTweens = {} :: { any }
	return self
end

local function makeHandle(list: { any }, entry: any)
	entry.active = true
	function entry.cancel(h)
		h.active = false
	end
	table.insert(list, entry)
	return entry
end

-- Like FlxTimer.start(time, onLoop, loops). loops = 0 means forever.
-- onLoop(handle, loopsLeft) is called every time `time` seconds pass.
function Clock:timer(time: number, loops: number, onLoop: (any, number) -> ()): Handle
	return makeHandle(self._timers, {
		time = time,
		loops = loops,
		count = 0,
		elapsed = 0,
		onLoop = onLoop,
	})
end

-- Like FlxTimer.wait(time, callback)
function Clock:wait(time: number, callback: () -> ()): Handle
	return self:timer(time, 1, function()
		callback()
	end)
end

-- Like FlxTween.num: calls onUpdate(value) each frame from `from` to `to`.
function Clock:tween(
	duration: number,
	from: number,
	to: number,
	ease: ((number) -> number)?,
	onUpdate: (number) -> (),
	onComplete: (() -> ())?
): Handle
	return makeHandle(self._tweens, {
		duration = duration,
		from = from,
		to = to,
		ease = ease or Clock.Ease.linear,
		onUpdate = onUpdate,
		onComplete = onComplete,
		elapsed = 0,
	})
end

-- Like FlxTween.tween(object, { x = 10, alpha = 0 }, duration, { ease, onComplete, startDelay }):
-- moves each named number field of `object` from where it is now to the new value.
-- The starting values are read when the tween starts (after startDelay), like flixel.
function Clock:tweenProps(
	object: any,
	props: { [string]: number },
	duration: number,
	ease: ((number) -> number)?,
	onComplete: (() -> ())?,
	startDelay: number?
): Handle
	local handle: any
	local starts: { [string]: number } = {}
	local function begin()
		for k in props do
			starts[k] = object[k]
		end
		local inner = self:tween(duration, 0, 1, ease, function(v)
			for k, target in props do
				object[k] = starts[k] + (target - starts[k]) * v
			end
		end, function()
			handle.active = false
			if onComplete then
				onComplete()
			end
		end)
		handle.inner = inner
	end
	handle = { active = true, object = object }
	function handle.cancel(h)
		h.active = false
		if h.inner then
			h.inner:cancel()
		end
		if h.delay then
			h.delay:cancel()
		end
	end
	if startDelay and startDelay > 0 then
		handle.delay = self:wait(startDelay, begin)
	else
		begin()
	end
	table.insert(self._propTweens, handle)
	return handle
end

-- Like FlxTween.color(object, duration, from, to): sets object.color each frame
function Clock:tweenColor(
	object: any,
	duration: number,
	from: Color3,
	to: Color3,
	ease: ((number) -> number)?,
	onComplete: (() -> ())?
): Handle
	object.color = from
	local handle = self:tween(duration, 0, 1, ease, function(v)
		object.color = from:Lerp(to, v)
	end, onComplete);
	(handle :: any).object = object
	table.insert(self._propTweens, handle)
	return handle
end

-- Like FlxTween.cancelTweensOf(object): stops tweenProps / tweenColor tweens on it
function Clock:cancelTweensOf(object: any)
	local list = self._propTweens
	if not list then
		return
	end
	for i = #list, 1, -1 do
		local h = list[i]
		if h.object == object then
			h:cancel()
		end
		if not h.active or h.object == object then
			table.remove(list, i)
		end
	end
end

-- Like FlxFlicker.flicker(object, duration, interval, endVisibility, forceRestart, onComplete).
-- `object` is anything with a `visible` field.
function Clock:flicker(
	object: any,
	duration: number,
	interval: number,
	endVisibility: boolean,
	forceRestart: boolean,
	onComplete: (() -> ())?
)
	local existing = self._flickers[object]
	if existing and existing.active then
		if forceRestart then
			self:stopFlickering(object)
		else
			return existing
		end
	end
	local loops = math.floor(duration / interval)
	local handle
	handle = self:timer(interval, loops, function(_, loopsLeft)
		object.visible = not object.visible
		if loops > 0 and loopsLeft == 0 then
			object.visible = endVisibility
			if self._flickers[object] == handle then
				self._flickers[object] = nil
			end
			if onComplete then
				onComplete()
			end
		end
	end)
	self._flickers[object] = handle
	return handle
end

function Clock:stopFlickering(object: any)
	local handle = self._flickers[object]
	if handle then
		handle:cancel()
		object.visible = true
		self._flickers[object] = nil
	end
end

function Clock:isFlickering(object: any): boolean
	local handle = self._flickers[object]
	return handle ~= nil and handle.active
end

function Clock:update(dt: number)
	local props = self._propTweens
	for i = #props, 1, -1 do
		if not props[i].active then
			table.remove(props, i)
		end
	end
	-- Timers (same accumulation rule as FlxTimer.update)
	local timers = self._timers
	local i = 1
	while i <= #timers do
		local t = timers[i]
		if t.active then
			t.elapsed += dt
			while t.active and t.elapsed >= t.time do
				t.elapsed -= t.time
				t.count += 1
				local loopsLeft = if t.loops > 0 then t.loops - t.count else 1
				if t.loops > 0 and loopsLeft <= 0 then
					t.active = false
				end
				t.onLoop(t, math.max(loopsLeft, 0))
			end
		end
		if t.active then
			i += 1
		else
			table.remove(timers, i)
		end
	end

	-- Tweens
	local tweens = self._tweens
	i = 1
	while i <= #tweens do
		local tw = tweens[i]
		if tw.active then
			tw.elapsed += dt
			local p = if tw.duration > 0 then math.min(tw.elapsed / tw.duration, 1) else 1
			tw.onUpdate(tw.from + (tw.to - tw.from) * tw.ease(p))
			if p >= 1 then
				tw.active = false
				if tw.onComplete then
					tw.onComplete()
				end
			end
		end
		if tw.active then
			i += 1
		else
			table.remove(tweens, i)
		end
	end
end

function Clock:clear()
	for _, t in self._timers do
		t.active = false
	end
	for _, t in self._tweens do
		t.active = false
	end
	table.clear(self._timers)
	table.clear(self._tweens)
	table.clear(self._flickers)
	if self._propTweens then
		for _, h in self._propTweens do
			h:cancel()
		end
		table.clear(self._propTweens)
	end
end

return Clock
