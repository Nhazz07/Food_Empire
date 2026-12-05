--!strict

-- RetentionService:
-- Server-authoritative Playtime Gift Chests (2m/5m/10m/20m/30m) & One-Time Promo Code Redemption
-- with full anti-exploit checks, rate limits, and DataStore persistence!

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RetentionConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("RetentionConfig")
)
local WeaponConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("WeaponConfig")
)
local PlayerDataService = require("./PlayerDataService")
local WarehouseService = require("./WarehouseService")
local BlackMarketService = require("./BlackMarketService")

local RetentionService = {}

local joinedAt: { [Player]: number } = {}
local claimedTiers: { [Player]: { [number]: boolean } } = {}
local lastCodeAttemptAt: { [Player]: number } = {}
local isRunning = false
local conns: { RBXScriptConnection } = {}

local function ensurePlayerSession(player: Player): ()
	if not joinedAt[player] then
		joinedAt[player] = os.clock()
	end
	if not claimedTiers[player] then
		claimedTiers[player] = {}
	end
end

local function grantAmmoToAllCalibers(player: Player, amount: number, fillFull: boolean): ()
	for ammoType, spec in pairs(WeaponConfig.AMMO_TYPES) do
		if fillFull then
			PlayerDataService.SetAmmo(player, ammoType, spec.MaxReserve, spec.MaxReserve)
		else
			PlayerDataService.AddAmmo(player, ammoType, amount, spec.MaxReserve)
		end
	end
	BlackMarketService.SyncPlayerAmmoAndGear(player)
end

function RetentionService.GetSnapshot(player: Player): { [string]: any }
	ensurePlayerSession(player)
	local elapsed = math.max(0, math.floor(os.clock() - (joinedAt[player] or os.clock())))
	local claimedList: { [string]: boolean } = {}
	local cMap = claimedTiers[player]
	if cMap then
		for idx, v in pairs(cMap) do
			if v then
				claimedList[tostring(idx)] = true
			end
		end
	end

	local profile = PlayerDataService.GetProfile(player)
	local redeemedCount = 0
	local redeemedCodes: { [string]: boolean } = {}
	for k, v in pairs(profile.RedeemedCodes) do
		if v == true then
			redeemedCount += 1
			redeemedCodes[tostring(k)] = true
		end
	end

	return {
		SessionSeconds = elapsed,
		ClaimedTiers = claimedList,
		RedeemedCount = redeemedCount,
		RedeemedCodes = redeemedCodes,
	}
end

function RetentionService.ClaimPlaytimeReward(player: Player, tierIndexRaw: any): (boolean, string)
	if typeof(tierIndexRaw) ~= "number" or tierIndexRaw ~= tierIndexRaw then
		return false, "Invalid gift chest tier."
	end
	local tierIdx = math.floor(tierIndexRaw)
	local spec = RetentionConfig.PLAYTIME_GIFTS[tierIdx]
	if not spec then
		return false, "Playtime gift chest not found."
	end

	ensurePlayerSession(player)
	local cMap = claimedTiers[player]
	if cMap[tierIdx] then
		return false, string.format("%s (%s) already claimed this session!", spec.Title, spec.TimeLabel)
	end

	local elapsed = os.clock() - (joinedAt[player] or os.clock())
	if elapsed < (spec.Seconds - 1) then
		local rem = math.ceil(spec.Seconds - elapsed)
		local mins = math.floor(rem / 60)
		local secs = rem % 60
		return false, string.format("Unlocks in %d:%02d! Stay online to claim %s.", mins, secs, spec.Title)
	end

	cMap[tierIdx] = true

	local extraMsg = ""
	if spec.Gold > 0 or spec.Rep > 0 then
		PlayerDataService.AddRewards(player, spec.Gold, math.floor(spec.Rep * 1.4), spec.Rep)
	end
	if spec.Fish and spec.Fish > 0 then
		WarehouseService.AddIngredient(player, "fish", spec.Fish)
	end
	if spec.Shrimp and spec.Shrimp > 0 then
		WarehouseService.AddIngredient(player, "shrimp", spec.Shrimp)
	end
	if spec.GrantArmor then
		local prof = PlayerDataService.GetProfile(player)
		if (prof.Armor or 0) >= 100 then
			PlayerDataService.AddRewards(player, 250, 0, 0)
			extraMsg = " (+250G Bonus since Armor Full!)"
		else
			PlayerDataService.SetArmor(player, 100)
			BlackMarketService.SyncPlayerAmmoAndGear(player)
		end
	end
	if spec.GrantFullAmmo then
		grantAmmoToAllCalibers(player, 0, true)
	end

	PlayerDataService.SaveNow(player)
	return true, string.format("CLAIMED %s! (%s)%s", spec.Title, spec.RewardText, extraMsg)
end

function RetentionService.RedeemPromoCode(player: Player, rawCode: any): (boolean, string)
	if typeof(rawCode) ~= "string" then
		return false, "Enter a promo code first!"
	end

	local now = os.clock()
	if (now - (lastCodeAttemptAt[player] or 0)) < 0.75 then
		return false, "Please wait a moment before entering another code."
	end
	lastCodeAttemptAt[player] = now

	local trimmed = string.gsub(rawCode, "^%s*(.-)%s*$", "%1")
	local normalized = string.upper(trimmed)
	if #normalized == 0 or #normalized > 24 then
		return false, "Invalid promo code format!"
	end

	local spec = RetentionConfig.PROMO_CODES[normalized]
	if not spec then
		return false, string.format("Code '%s' is invalid or expired!", normalized)
	end

	if PlayerDataService.HasRedeemedCode(player, normalized) then
		return false, string.format("You already redeemed code '%s'!", normalized)
	end

	PlayerDataService.MarkCodeRedeemed(player, normalized)

	if spec.Gold > 0 or spec.Rep > 0 then
		PlayerDataService.AddRewards(player, spec.Gold, math.floor(spec.Rep * 1.4), spec.Rep)
	end
	if spec.Fish and spec.Fish > 0 then
		WarehouseService.AddIngredient(player, "fish", spec.Fish)
	end
	if spec.Shrimp and spec.Shrimp > 0 then
		WarehouseService.AddIngredient(player, "shrimp", spec.Shrimp)
	end
	if spec.GrantArmor then
		local prof = PlayerDataService.GetProfile(player)
		if (prof.Armor or 0) < 100 then
			PlayerDataService.SetArmor(player, 100)
			BlackMarketService.SyncPlayerAmmoAndGear(player)
		else
			PlayerDataService.AddRewards(player, 250, 0, 0)
		end
	end
	if spec.GrantAmmoBonus and spec.GrantAmmoBonus > 0 then
		grantAmmoToAllCalibers(player, spec.GrantAmmoBonus, false)
	end

	PlayerDataService.SaveNow(player)
	return true, string.format("CODE '%s' REDEEMED! %s", normalized, spec.RewardText)
end

function RetentionService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	table.insert(
		conns,
		Players.PlayerAdded:Connect(function(player)
			ensurePlayerSession(player)
		end)
	)
	table.insert(
		conns,
		Players.PlayerRemoving:Connect(function(player)
			joinedAt[player] = nil
			claimedTiers[player] = nil
			lastCodeAttemptAt[player] = nil
		end)
	)

	for _, p in ipairs(Players:GetPlayers()) do
		ensurePlayerSession(p)
	end

	print("[Food Empire] RetentionService started (5 Playtime Gift Chests & Promo Codes active)!")
end

function RetentionService.Stop(): ()
	isRunning = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

return RetentionService
