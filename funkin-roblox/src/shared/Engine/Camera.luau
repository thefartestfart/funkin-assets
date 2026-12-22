--!strict
-- Camera: the scroll part of flixel's FlxCamera with follow(target, LOCKON, lerp),
-- plus a custom deadzone (the options pages set camera.deadzone) and scroll bounds.
-- Sprites read scrollX/scrollY and multiply by their own scroll factor.

local Canvas = require(script.Parent.Canvas)

local Camera = {}
Camera.__index = Camera

function Camera.new()
	local self = setmetatable({}, Camera)
	self.scrollX = 0
	self.scrollY = 0
	self.followX = nil :: number?
	self.followY = nil :: number?
	self.followLerp = 1
	-- size of the followed object (1x1 by default, like camFollow)
	self.followW = 1
	self.followH = 1
	-- custom deadzone {x, y, w, h} in screen space; nil means LOCKON
	self.deadzone = nil :: { x: number, y: number, w: number, h: number }?
	-- scroll bounds, like FlxCamera.minScrollY and friends
	self.minScrollX = nil :: number?
	self.maxScrollX = nil :: number?
	self.minScrollY = nil :: number?
	self.maxScrollY = nil :: number?
	self._targetX = 0
	self._targetY = 0
	-- FlxCamera.targetOffset: added to the followed point (a song script nudges the camera with it)
	self.targetOffsetX = 0
	self.targetOffsetY = 0
	-- FlxCamera.zoom: everything this camera draws is scaled around the middle of the screen
	self.zoom = 1
	-- FlxCamera.shake: how far the view jumps (a fraction of the screen) and for how long
	self.shakeIntensity = 0
	self.shakeTime = 0
	self.shakeX = 0
	self.shakeY = 0
	return self
end

-- FlxCamera.shake(intensity, duration): every frame the view jumps up to intensity * the screen
-- size each way; drawing code adds shakeX / shakeY to the scroll
function Camera:shake(intensity: number, duration: number)
	self.shakeIntensity = intensity
	self.shakeTime = duration
end

function Camera:updateShake(dt: number)
	if self.shakeTime > 0 then
		self.shakeTime -= dt
		local i = self.shakeIntensity
		self.shakeX = (math.random() * 2 - 1) * i * Canvas.WIDTH
		self.shakeY = (math.random() * 2 - 1) * i * Canvas.HEIGHT
	else
		self.shakeX, self.shakeY = 0, 0
	end
end

-- Where a point on this camera's unzoomed screen ends up once zoom is applied,
-- and the size factor (FlxCamera draws its whole view scaled around the centre).
function Camera.zoomOf(camera: any): number
	return if camera and camera.zoom then camera.zoom else 1
end

-- target is a 1x1 point, as Funkin's camFollow FlxObject is
function Camera:follow(x: number, y: number, lerp: number?)
	self.followX = x
	self.followY = y
	if lerp then
		self.followLerp = lerp
	end
end

-- follow an object of a given size with a custom deadzone, like the options pages:
-- the camera only moves once the object leaves the deadzone
function Camera:followBox(
	x: number,
	y: number,
	w: number,
	h: number,
	lerp: number,
	deadzone: { x: number, y: number, w: number, h: number }
)
	if self.followX == nil then
		self._targetX, self._targetY = self.scrollX, self.scrollY
	end
	self.followX, self.followY, self.followW, self.followH = x, y, w, h
	self.followLerp = lerp
	self.deadzone = deadzone
end

function Camera:_bound(x: number, y: number): (number, number)
	if self.minScrollX and x < self.minScrollX then
		x = self.minScrollX
	end
	if self.maxScrollX and x > self.maxScrollX - Canvas.WIDTH then
		x = self.maxScrollX - Canvas.WIDTH
	end
	if self.minScrollY and y < self.minScrollY then
		y = self.minScrollY
	end
	if self.maxScrollY and y > self.maxScrollY - Canvas.HEIGHT then
		y = self.maxScrollY - Canvas.HEIGHT
	end
	return x, y
end

function Camera:_target(): (number, number)
	local dz = self.deadzone
	if dz == nil then
		-- LOCKON deadzone for a 1x1 target: ((W-1)/2, (H-1)/2 - 0.25)
		local tx = (self.followX :: number) + self.targetOffsetX - (Canvas.WIDTH - 1) / 2
		local ty = (self.followY :: number) + self.targetOffsetY - ((Canvas.HEIGHT - 1) / 2 - 0.25)
		return self:_bound(tx, ty)
	end
	-- FlxCamera.updateFollow with a deadzone: push the scroll target only as far as
	-- needed to keep the object inside the deadzone
	local fx, fy = self.followX :: number, self.followY :: number
	local tx, ty = self._targetX, self._targetY
	local edge = fx - dz.x
	if tx > edge then
		tx = edge
	end
	edge = fx + self.followW - dz.x - dz.w
	if tx < edge then
		tx = edge
	end
	edge = fy - dz.y
	if ty > edge then
		ty = edge
	end
	edge = fy + self.followH - dz.y - dz.h
	if ty < edge then
		ty = edge
	end
	tx, ty = self:_bound(tx, ty)
	self._targetX, self._targetY = tx, ty
	return tx, ty
end

function Camera:snapToTarget()
	if self.followX then
		self.scrollX, self.scrollY = self:_target()
	end
end

function Camera:update(dt: number)
	if not self.followX then
		return
	end
	local tx, ty = self:_target()
	local lerp = self.followLerp
	if lerp >= 1 then
		self.scrollX, self.scrollY = tx, ty
	elseif lerp > 0 then
		-- framerate-adjusted, same as FlxCamera.updateLerp
		local adjusted = 1 - (1 - lerp) ^ (dt * 60)
		self.scrollX += (tx - self.scrollX) * adjusted
		self.scrollY += (ty - self.scrollY) * adjusted
	end
end

return Camera
