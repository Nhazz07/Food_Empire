--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("WeaponConfig")
)
local WarehouseConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("WarehouseConfig")
)
local RetentionConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("RetentionConfig")
)
local PlayerDataService = require("./PlayerDataService")
local WarehouseService = require("./WarehouseService")
local MercenaryMafiaService = require("./MercenaryMafiaService")
local BlackMarketService = require("./BlackMarketService")

local PrestigeVaultService = {}

local function getCurrentUtcDay(): number
	return math.floor(os.time() / 86400)
end

local function getSecondsUntilNextUtcDay(): number
	return math.max(1, 86400 - (os.time() % 86400))
end

function PrestigeVaultService.ClaimDailyVault(player: Player): (boolean, string)
	local prof = PlayerDataService.GetProfile(player)
	local today = getCurrentUtcDay()
	if (prof.LastDailyClaimDay or 0) == today then
		return false, "Today's Weekly Login Gift is already claimed! Return tomorrow for your next streak reward."
	end

	local prevDay = prof.LastDailyClaimDay or 0
	local nextStreak = if prevDay == (today - 1) then ((prof.DailyStreak or 0) % 7) + 1 else 1
	local reward = RetentionConfig.WEEKLY_GIFTS[nextStreak] or RetentionConfig.WEEKLY_GIFTS[1]

	PlayerDataService.SetDailyVaultProgress(player, nextStreak, today)
	PlayerDataService.AddRewards(player, reward.Gold, math.floor(reward.Gold * 0.25), reward.Rep)

	local needsGearSync = false
	if reward.AllIng then
		for _, cat in ipairs(WarehouseConfig.Categories) do
			if WarehouseService.IsUnlocked(player, cat) then
				local spec = WarehouseConfig.Specs[cat]
				for _, ing in ipairs(spec.Ingredients) do
					if ing ~= "golden_tuna" and ing ~= "king_crab" then
						WarehouseService.AddIngredient(player, ing, reward.AllIng)
					end
				end
			end
		end
	end
	if reward.Smoke then
		PlayerDataService.AddSmokeGrenades(player, reward.Smoke)
	end
	if reward.FullAmmo then
		for _, aid in ipairs(WeaponConfig.AMMO_ORDER) do
			local aSpec = WeaponConfig.AMMO_TYPES[aid]
			if aSpec then
				PlayerDataService.SetAmmo(player, aid, aSpec.MaxReserve, aSpec.MaxReserve)
			end
		end
		needsGearSync = true
	end
	if reward.GrantArmor then
		if (prof.Armor or 0) < 100 then
			PlayerDataService.SetArmor(player, 100)
			needsGearSync = true
		else
			PlayerDataService.AddRewards(player, 250, 0, 0)
		end
	end
	if needsGearSync then
		BlackMarketService.SyncPlayerAmmoAndGear(player)
	end
	if reward.RareCatch and WarehouseService.IsUnlocked(player, "Fish") then
		WarehouseService.AddIngredient(player, "golden_tuna", 1)
		WarehouseService.AddIngredient(player, "king_crab", 1)
	end
	if reward.FreeSamurai then
		MercenaryMafiaService.ActivateContract(player, "Samurai")
	end

	PlayerDataService.SaveNow(player)
	return true, string.format("WEEKLY LOGIN GIFT CLAIMED (%s)!", reward.Label)
end

local MAX_PRESTIGE_LEVEL = 10

local function getRequiredRepForNextPrestige(currentPrestige: number): number
	return 2000 * (currentPrestige + 1)
end

local function canTriggerPrestige(prof: { [string]: any }): (boolean, number, number)
	local pLv = math.max(0, math.floor(tonumber(prof.PrestigeLevel) or 0))
	local reqRep = getRequiredRepForNextPrestige(pLv)
	if pLv >= MAX_PRESTIGE_LEVEL then
		return false, reqRep, pLv
	end
	if pLv == 0 then
		return (prof.RestaurantLevel >= 10) or (prof.Reputation >= reqRep), reqRep, pLv
	end
	return (prof.RestaurantLevel >= 10) and (prof.Reputation >= reqRep), reqRep, pLv
end

function PrestigeVaultService.TriggerGodfatherPrestige(player: Player): (boolean, string)
	local prof = PlayerDataService.GetProfile(player)
	local eligible, reqRep, pLv = canTriggerPrestige(prof)
	if pLv >= MAX_PRESTIGE_LEVEL then
		return false, string.format("You have reached MAX Godfather Prestige (P%d, +%d%% Gold & Rep)!", MAX_PRESTIGE_LEVEL, MAX_PRESTIGE_LEVEL * 25)
	end
	if not eligible then
		if pLv == 0 then
			return false, string.format("Requires Restaurant HQ Lv.10 OR %d Reputation for Godfather Prestige (Current: HQ Lv.%d, %d Rep)!", reqRep, prof.RestaurantLevel, prof.Reputation)
		end
		return false, string.format("Prestige P%d requires Restaurant HQ Lv.10 AND %d Reputation (Current: HQ Lv.%d, %d Rep)!", pLv + 1, reqRep, prof.RestaurantLevel, prof.Reputation)
	end
	local newPrestige = PlayerDataService.IncrementPrestige(player)
	return true, string.format("REBORN AS GODFATHER PRESTIGE P%d! Permanent +%d%% Lifetime Gold & Rep Boost unlocked (all weapons, vehicles & bodyguards kept)!", newPrestige, newPrestige * 25)
end

function PrestigeVaultService.GetSnapshot(player: Player): { [string]: any }
	local prof = PlayerDataService.GetProfile(player)
	local today = getCurrentUtcDay()
	local prevDay = prof.LastDailyClaimDay or 0
	local canClaim = prevDay ~= today
	local activeStreak = if prevDay == today or prevDay == (today - 1) then (prof.DailyStreak or 0) else 0
	local previewDay = if canClaim
		then (if prevDay == (today - 1) then ((prof.DailyStreak or 0) % 7) + 1 else 1)
		else math.max(1, prof.DailyStreak or 1)
	local rew = RetentionConfig.WEEKLY_GIFTS[previewDay] or RetentionConfig.WEEKLY_GIFTS[1]
	local eligible, reqRep, pLv = canTriggerPrestige(prof)

	return {
		Streak = activeStreak,
		CanClaimToday = canClaim,
		NextDayNum = previewDay,
		NextRewardLabel = rew.Label,
		SecondsUntilReset = getSecondsUntilNextUtcDay(),
		PrestigeLevel = pLv,
		MaxPrestigeLevel = MAX_PRESTIGE_LEVEL,
		IsMaxPrestige = pLv >= MAX_PRESTIGE_LEVEL,
		RequiredRep = reqRep,
		PrestigeBonusPct = pLv * 25,
		CanPrestige = eligible,
	}
end

return PrestigeVaultService
