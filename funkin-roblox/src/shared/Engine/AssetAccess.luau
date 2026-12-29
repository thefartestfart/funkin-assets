--!strict
-- When a sound won't load in the published game ("Requester does not have permission for Asset"),
-- this says why in the developer console, once per sound: it compares who uploaded the sound with
-- who owns this game. Roblox only lets a game play a sound uploaded by another account (or group)
-- once that account shares it with the game (tools\share_assets_with_game.bat, or the uploader,
-- which now does it by itself). When both are the same owner, the sound is most likely still
-- waiting for Roblox's review. In Studio a sound always plays for the account that uploaded it,
-- which is why a song can work there and be silent for players.

local AssetAccess = {}

local told: { [string]: boolean } = {}

local function ownerText(kind: any, id: any): string
	local k = tostring(kind)
	if string.find(k, "Group") then
		return "group " .. tostring(id)
	end
	return "user " .. tostring(id)
end

-- soundId: "rbxassetid://123" (or just the number); name: the file's name, for the message
function AssetAccess.explain(soundId: string?, name: string?)
	local num = soundId and string.match(soundId, "(%d+)")
	if not num or told[num] then
		return
	end
	told[num] = true
	task.spawn(function()
		local okGame, gameOwner, gameKind = pcall(function()
			return game.CreatorId, game.CreatorType
		end)
		local MarketplaceService = game:GetService("MarketplaceService")
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(tonumber(num) :: number, Enum.InfoType.Asset)
		end)
		local label = (name or "a sound") .. " (" .. num .. ")"
		if not okGame or not gameOwner or gameOwner == 0 then
			-- (in Studio before the place is published there is no owner to compare)
			return
		end
		-- the details (account numbers, the tools to run) only for the game's owner or in Studio:
		-- every player can open the console, and these are nobody else's business
		local okMe, isOwner = pcall(function()
			local RunService = game:GetService("RunService")
			if RunService:IsStudio() then
				return true
			end
			local me = game:GetService("Players").LocalPlayer
			return me ~= nil and tostring(gameKind) == "Enum.CreatorType.User" and me.UserId == gameOwner
		end)
		if not (okMe and isOwner) then
			warn("[Funkin] " .. (name or "a sound") .. " won't load right now.")
			return
		end
		local game_ = ownerText(gameKind, gameOwner)
		if not ok or type(info) ~= "table" or type(info.Creator) ~= "table" then
			warn(
				"[Funkin] "
					.. label
					.. " won't load, and Roblox won't say who uploaded it. This game belongs to "
					.. game_
					.. ". If the sounds were uploaded by another account, run tools\\share_assets_with_game.bat with this game's link."
			)
			return
		end
		local c = info.Creator
		local assetOwner = c.CreatorTargetId or c.Id
		local assetKind = c.CreatorType
		local same = tostring(assetOwner) == tostring(gameOwner)
			and (string.find(tostring(assetKind), "Group") ~= nil) == (string.find(tostring(gameKind), "Group") ~= nil)
		if same then
			warn(
				"[Funkin] "
					.. label
					.. " won't load. It was uploaded by "
					.. game_
					.. ", which also owns this game, so it is most likely still waiting for Roblox's review (run tools\\check_and_fix_assets.bat to see)."
			)
		else
			warn(
				"[Funkin] "
					.. label
					.. " won't load: it was uploaded by "
					.. ownerText(assetKind, assetOwner)
					.. ", but this game belongs to "
					.. game_
					.. ". Roblox lets a game use another account's sound only once that account shares it: run tools\\share_assets_with_game.bat with this game's link (with the uploading account's API key)."
			)
		end
	end)
end

return AssetAccess
