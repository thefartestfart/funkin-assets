--!strict
-- ScreenFx: FlxCamera.flash and FlxCamera.fade, as a coloured sheet over a state.
--
--   local fx = ScreenFx.new(layer)
--   fx:flash(Color3.new(1, 1, 1), 1)          -- white, fading away over 1 s
--   fx:fade(Color3.new(0, 0, 0), 2, false, cb) -- fade to black over 2 s
--   fx:update(dt)  -- every frame

local ScreenFx = {}
ScreenFx.__index = ScreenFx

function ScreenFx.new(parent: Instance, zIndex: number?)
	local self = setmetatable({}, ScreenFx)
	local sheet = Instance.new("Frame")
	sheet.Name = "ScreenFx"
	sheet.BorderSizePixel = 0
	sheet.Size = UDim2.fromScale(1, 1)
	sheet.BackgroundTransparency = 1
	sheet.ZIndex = zIndex or 5000
	sheet.Visible = false
	sheet.Parent = parent
	self.sheet = sheet
	self.flashAlpha = 0
	self.flashDuration = 1
	self.flashColor = Color3.new(1, 1, 1)
	self.flashDone = nil :: (() -> ())?
	self.fadeAlpha = 0
	self.fadeDuration = 0
	self.fadeIn = false
	self.fadeColor = Color3.new(0, 0, 0)
	self.fadeDone = nil :: (() -> ())?
	return self
end

function ScreenFx:flash(color: Color3?, duration: number?, onDone: (() -> ())?, force: boolean?)
	if not force and self.flashAlpha > 0 then
		return
	end
	self.flashColor = color or Color3.new(1, 1, 1)
	self.flashDuration = math.max(duration or 1, 1e-6)
	self.flashDone = onDone
	self.flashAlpha = 1
end

function ScreenFx:fade(color: Color3?, duration: number?, fadeIn: boolean?, onDone: (() -> ())?, force: boolean?)
	if self.fadeDuration > 0 and not force then
		return
	end
	self.fadeColor = color or Color3.new(0, 0, 0)
	self.fadeDuration = math.max(duration or 1, 1e-6)
	self.fadeIn = fadeIn == true
	self.fadeAlpha = if fadeIn then 0.999999 else 0.000001
	self.fadeDone = onDone
end

function ScreenFx:update(dt: number)
	if self.flashAlpha > 0 then
		self.flashAlpha -= dt / self.flashDuration
		if self.flashAlpha <= 0 then
			self.flashAlpha = 0
			local cb = self.flashDone
			self.flashDone = nil
			if cb then
				cb()
			end
		end
	end
	if self.fadeDuration > 0 then
		if self.fadeIn then
			self.fadeAlpha -= dt / self.fadeDuration
			if self.fadeAlpha <= 0 then
				self.fadeAlpha = 0
				self.fadeDuration = 0
				local cb = self.fadeDone
				self.fadeDone = nil
				if cb then
					cb()
				end
			end
		else
			self.fadeAlpha += dt / self.fadeDuration
			if self.fadeAlpha >= 1 then
				self.fadeAlpha = 1
				self.fadeDuration = 0
				local cb = self.fadeDone
				self.fadeDone = nil
				if cb then
					cb()
				end
			end
		end
	end

	-- flixel draws the fade, then the flash on top; one sheet shows whichever is stronger
	local sheet = self.sheet
	if self.flashAlpha > 0 and self.flashAlpha >= self.fadeAlpha then
		sheet.Visible = true
		sheet.BackgroundColor3 = self.flashColor
		sheet.BackgroundTransparency = 1 - self.flashAlpha
	elseif self.fadeAlpha > 0 then
		sheet.Visible = true
		sheet.BackgroundColor3 = self.fadeColor
		sheet.BackgroundTransparency = 1 - self.fadeAlpha
	else
		sheet.Visible = false
	end
end

function ScreenFx:destroy()
	self.sheet:Destroy()
end

return ScreenFx
