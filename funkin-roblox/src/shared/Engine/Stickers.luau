--!strict
-- Stickers: the sticker transition (funkin.ui.transition.stickers.StickerSubState).
--
-- Leaving a song for Freeplay or Story Mode (pause menu Exit, game over Back, or after the
-- results), stickers from a sticker pack slap down one by one until they cover the screen,
-- each with a key-click sound. Then the menu is built underneath, and the stickers come off
-- again in the same order.
--
-- regen: covers the screen over 0.9 seconds, then calls onCovered (the state switch).
-- degen: takes the stickers off over 0.9 seconds, then calls onDone.

local Assets = require(script.Parent.Assets)
local Audio = require(script.Parent.Audio)
local Sprite = require(script.Parent.Sprite)

local GAME_W, GAME_H = 1280, 720
local SPREAD = 0.9 -- seconds the stickers take to all go on (or come off)
local DEFAULT_PACK = "default" -- Constants.DEFAULT_STICKER_PACK

local Stickers = {}
Stickers.__index = Stickers

local function rand(a: number, b: number): number
	return a + math.random() * (b - a)
end

local function getPack(packId: string?): any
	local id = packId or DEFAULT_PACK
	return Assets.getData("StickerPacks/" .. id) or Assets.getData("StickerPacks/" .. DEFAULT_PACK)
end

-- A sticker picture can be used once its data is built and every tile has an asset ID
local function usable(path: string): boolean
	local data = Assets.getImage(path)
	if not data then
		return false
	end
	for _, tile in data.tiles do
		if not Assets.imageId(tile.key) then
			return false
		end
	end
	return true
end

-- The sticker pack for a song: the song's own (playData.stickerPack), or else the playable
-- character's whose character this is (PlayerRegistry.getCharacterOwnerId), or else "default"
function Stickers.packFor(playData: any?, playerCharId: string?): string
	local own = playData and playData.stickerPack
	if type(own) == "string" and Assets.getData("StickerPacks/" .. own) then
		return own
	end
	local boy = Assets.getData("Players/boy")
	local owner = "boy"
	if boy and boy.allOwnedChars and playerCharId then
		for id, owned in boy.allOwnedChars do
			if table.find(owned, playerCharId) then
				owner = id
				break
			end
		end
	end
	local p = Assets.getData("Players/" .. owner)
	if p and type(p.stickerPack) == "string" and Assets.getData("StickerPacks/" .. p.stickerPack) then
		return p.stickerPack
	end
	return DEFAULT_PACK
end

-- Ask for a pack's pictures and the sticker sounds, so a loading screen fetches them early
function Stickers.prefetch(packId: string?)
	local pack = getPack(packId)
	if not pack then
		return
	end
	for _, path in pack.stickers or {} do
		Assets.prefetch("Images", path)
	end
	if pack.lastSecret then
		Assets.prefetch("Images", pack.lastSecret)
	end
	for _, names in Assets.getData("StickerSounds") or {} do
		for _, key in names do
			Assets.prefetchSound(key)
		end
	end
end

-- Whether a pack has any sticker that can be shown (none uploaded yet: the usual fade is used)
function Stickers.available(packId: string?): boolean
	local pack = getPack(packId)
	if not pack then
		return false
	end
	for _, path in pack.stickers or {} do
		if usable(path) then
			return true
		end
	end
	return false
end

function Stickers.new(screen: Instance, packId: string?)
	local self = setmetatable({}, Stickers) :: any
	local layer = Instance.new("Frame")
	layer.Name = "Stickers"
	layer.BackgroundTransparency = 1
	layer.Size = UDim2.fromScale(1, 1)
	layer.ZIndex = 9500 -- over the loading screen, under the fade wipe
	layer.Parent = screen
	self.layer = layer
	self.stickers = {} :: { any }
	self.time = 0
	self.mode = "none"
	self.covered = false

	local pack = getPack(packId) or {}
	local paths = {}
	for _, path in pack.stickers or {} do
		if usable(path) then
			table.insert(paths, path)
		end
	end
	self.paths = paths
	self.pack = pack

	-- one sound set, picked at random (as of the original only "keys" exists)
	local sets = {}
	for _, names in Assets.getData("StickerSounds") or {} do
		if #names > 0 then
			table.insert(sets, names)
		end
	end
	self.sounds = if #sets > 0 then sets[math.random(1, #sets)] else {}
	return self
end

function Stickers:_playSound()
	if #self.sounds > 0 then
		Audio.playOnce(self.sounds[math.random(1, #self.sounds)])
	end
end

function Stickers:_randomPath(last: boolean): string
	local pack = self.pack
	if last and pack.lastSecret and math.random() < (pack.lastSecretChance or 0) and usable(pack.lastSecret) then
		return pack.lastSecret
	end
	return self.paths[math.random(1, #self.paths)]
end

-- StickerSubState.regenStickers
function Stickers:regen(onCovered: () -> ())
	if #self.paths == 0 then
		onCovered()
		return
	end
	local list = {}
	-- stickers at points all over the screen, then shuffled, so they always cover it
	local xPos, yPos = -100, -100
	while xPos <= GAME_W do
		local s = Sprite.image(self.layer, self:_randomPath(false), Color3.new(1, 1, 1))
		s.visible = false
		s.x, s.y = xPos, yPos
		xPos += s.frameWidth * 0.5
		if xPos >= GAME_W then
			if yPos <= GAME_H then
				xPos = -100
				yPos += rand(70, 120)
			end
		end
		s.angle = math.random(-60, 70)
		table.insert(list, s)
	end
	for i = #list, 2, -1 do
		local j = math.random(1, i)
		list[i], list[j] = list[j], list[i]
	end
	-- one more for the very centre, straight
	local last = Sprite.image(self.layer, self:_randomPath(true), Color3.new(1, 1, 1))
	last.visible = false
	last.angle = 0
	last:screenCenter()
	table.insert(list, last)
	local n = #list
	for i, s in list do
		s.timing = (i - 1) / n * SPREAD
		s.zIndex = i
		-- a beat after showing up it settles to a slightly different size; the last one POPs
		s.popAt = s.timing + (if i == n then 2 else math.random(0, 2)) / 24
		s.shown = false
		s.popped = false
	end
	self.stickers = list
	self.onCovered = onCovered
	self.mode = "regen"
	self.time = 0
end

-- StickerSubState.degenStickers
function Stickers:degen(onDone: () -> ())
	if #self.stickers == 0 then
		onDone()
		return
	end
	for _, s in self.stickers do
		s.gone = false
	end
	self.onDone = onDone
	self.mode = "degen"
	self.time = 0
end

function Stickers:update(dt: number)
	self.time += dt
	local t = self.time
	local list = self.stickers
	local n = #list
	if self.mode == "regen" then
		for i, s in list do
			if not s.shown and t >= s.timing then
				s.shown = true
				s.visible = true
				self:_playSound()
			end
			if s.shown and not s.popped and t >= s.popAt then
				s.popped = true
				local k = rand(0.97, 1.02)
				s.scaleX, s.scaleY = k, k
				if i == n and not self.covered then
					self.covered = true
					self.mode = "covered"
				end
			end
		end
	elseif self.mode == "degen" then
		for i, s in list do
			if not s.gone and t >= s.timing then
				s.gone = true
				s.visible = false
				self:_playSound()
				if i == n then
					self.mode = "done"
				end
			end
		end
	end
	for _, s in list do
		s:render(nil)
	end
	-- the callbacks last, as they switch screens or remove the stickers
	if self.mode == "covered" and self.onCovered then
		local cb = self.onCovered
		self.onCovered = nil
		cb()
	elseif self.mode == "done" and self.onDone then
		local cb = self.onDone
		self.onDone = nil
		cb()
	end
end

function Stickers:destroy()
	for _, s in self.stickers do
		s:destroy()
	end
	self.stickers = {}
	self.layer:Destroy()
end

return Stickers
