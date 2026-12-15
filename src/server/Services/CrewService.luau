--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local RecipeConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("RecipeConfig")
)
local MafiaVisualBuilder = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("MafiaVisualBuilder")
)
local BaseService = require("./BaseService")
local PlayerDataService = require("./PlayerDataService")
local MonetizationService = require("./MonetizationService")

export type AutoServeCallback = (player: Player) -> ()
export type AutoCookOnlyCallback = (player: Player) -> ()
export type AutoWaiterCallback = (player: Player) -> ()
export type WaiterChangedCallback = (player: Player) -> ()

local CrewService = {}

CrewService.MAX_WAITERS = 5
CrewService.WAITER_COSTS = { [1] = 1000, [2] = 1800, [3] = 2700, [4] = 3800, [5] = 5250 }

CrewService.CHEF_TIERS = {
	[1] = { Title = "LINE COOK", Cost = 0, SpeedBonus = 0.00, ProfitBonus = 0.00 },
	[2] = { Title = "SOUS CHEF", Cost = 2500, SpeedBonus = 0.15, ProfitBonus = 0.15 },
	[3] = { Title = "HEAD CHEF", Cost = 6500, SpeedBonus = 0.30, ProfitBonus = 0.30 },
	[4] = { Title = "EXECUTIVE CHEF", Cost = 14000, SpeedBonus = 0.48, ProfitBonus = 0.48 },
	[5] = { Title = "MICHELIN MASTER", Cost = 28000, SpeedBonus = 0.68, ProfitBonus = 0.70 },
}

CrewService.WAITER_TIERS = {
	[1] = { Title = "DINING WAITER", Cost = 0, WalkSpeed = 32, TipBonus = 0.00 },
	[2] = { Title = "SENIOR WAITER", Cost = 2200, WalkSpeed = 36, TipBonus = 0.15 },
	[3] = { Title = "MAITRE D'", Cost = 5800, WalkSpeed = 40, TipBonus = 0.30 },
	[4] = { Title = "CHIEF SOMMELIER", Cost = 12500, WalkSpeed = 44, TipBonus = 0.48 },
	[5] = { Title = "GRAND STEWARD", Cost = 25000, WalkSpeed = 50, TipBonus = 0.70 },
}

local CREW_SPEED_BONUS_PER_MEMBER = 0.15
local AUTO_COOK_INTERVAL = 4.2
local AUTO_WAITER_INTERVAL = 2.6

local crewModels: { [BaseService.BaseSlot]: { Model } } = {}
local autoServeHandler: AutoServeCallback? = nil
local autoCookOnlyHandler: AutoCookOnlyCallback? = nil
local autoWaiterHandler: AutoWaiterCallback? = nil
local waiterChangedHandler: WaiterChangedCallback? = nil
local isRunning = false
local loopThread: thread? = nil
local waiterThread: thread? = nil
local chefChoreoThread: thread? = nil
local playerRemovingConn: RBXScriptConnection? = nil
local unsubscribeProfile: (() -> ())? = nil
local unsubscribeBase: (() -> ())? = nil
local unsubscribeBaseReleased: (() -> ())? = nil

-- Unified Pushed-Back Commercial Kitchen & Artisan Bakery Room Stations (X=-37.2..-4.0, Z=-30.5..-13.2)
-- Supports up to 12 Chefs & Bakers cleanly across the Brick Pizza Oven, Dough Island, Dual Stoves, Back Prep & Chef's Pass!
local CREW_STATIONS: { { Pos: Vector3, Action: string, Label: string } } = {
	{ Pos = Vector3.new(-21.0, 0.85, -24.8), Action = "TossingPan", Label = "TOSSING PAN" },
	{ Pos = Vector3.new(-16.5, 0.85, -24.8), Action = "Searing",    Label = "SEARING" },
	{ Pos = Vector3.new(-11.2, 0.85, -24.8), Action = "Searing",    Label = "GRILLING" },
	{ Pos = Vector3.new(-29.2, 0.85, -22.2), Action = "Chopping",   Label = "ARTISAN BAKER" },
	{ Pos = Vector3.new(-7.4,  0.85, -24.8), Action = "TossingPan", Label = "FLAMBE LINE" },
	{ Pos = Vector3.new(-29.2, 0.85, -15.6), Action = "Plating",    Label = "PASTRY & DOUGH" },
	{ Pos = Vector3.new(-19.0, 0.85, -16.4), Action = "Chopping",   Label = "SAUCE & PREP" },
	{ Pos = Vector3.new(-14.2, 0.85, -16.0), Action = "Plating",    Label = "PASS EXPEDITE" },
	{ Pos = Vector3.new(-9.5,  0.85, -16.4), Action = "Plating",    Label = "PLATING DISH" },
	{ Pos = Vector3.new(-30.0, 0.85, -25.8), Action = "Searing",    Label = "WOOD-OVEN PIZZA" },
	{ Pos = Vector3.new(-16.2, 0.85, -25.2), Action = "Chopping",   Label = "BUTCHER PREP" },
	{ Pos = Vector3.new(-24.8, 0.85, -23.0), Action = "Plating",    Label = "GARDE-MANGER" },
}

local CHEF_CYCLE_ACTIONS: { { Action: string, Label: string } } = {
	{ Action = "TossingPan", Label = "TOSSING PAN" },
	{ Action = "Searing",    Label = "SEARING" },
	{ Action = "Chopping",   Label = "CHOPPING PREP" },
	{ Action = "Plating",    Label = "PLATING DISH" },
}

function CrewService.SetAutoServeHandler(handler: AutoServeCallback): ()
	autoServeHandler = handler
end

function CrewService.SetAutoCookOnlyHandler(handler: AutoCookOnlyCallback): ()
	autoCookOnlyHandler = handler
end

function CrewService.SetAutoWaiterHandler(handler: AutoWaiterCallback): ()
	autoWaiterHandler = handler
end

function CrewService.SetWaiterChangedHandler(handler: WaiterChangedCallback): ()
	waiterChangedHandler = handler
end

function CrewService.GetCrewCount(player: Player): number
	return PlayerDataService.GetProfile(player).CrewCount
end

function CrewService.GetWaiterCount(player: Player): number
	return PlayerDataService.GetProfile(player).WaiterCount
end

function CrewService.GetSlotCrewCount(slot: BaseService.BaseSlot): number
	local best = 0
	for _, member in ipairs(BaseService.GetBasePlayers(slot)) do
		local c = PlayerDataService.GetProfile(member).CrewCount or 0
		if c > best then
			best = c
		end
	end
	return best
end

function CrewService.GetSlotWaiterCount(slot: BaseService.BaseSlot): number
	local best = 0
	for _, member in ipairs(BaseService.GetBasePlayers(slot)) do
		local w = PlayerDataService.GetProfile(member).WaiterCount or 0
		if w > best then
			best = w
		end
	end
	return best
end

function CrewService.GetChefTier(player: Player): number
	local slot = BaseService.GetPlayerBaseSlot(player)
	if slot then
		local best = 1
		for _, member in ipairs(BaseService.GetBasePlayers(slot)) do
			local t = PlayerDataService.GetProfile(member).ChefTier or 1
			if t > best then best = t end
		end
		return best
	end
	return math.clamp(PlayerDataService.GetProfile(player).ChefTier or 1, 1, 5)
end

function CrewService.GetWaiterTier(player: Player): number
	local slot = BaseService.GetPlayerBaseSlot(player)
	if slot then
		local best = 1
		for _, member in ipairs(BaseService.GetBasePlayers(slot)) do
			local t = PlayerDataService.GetProfile(member).WaiterTier or 1
			if t > best then best = t end
		end
		return best
	end
	return math.clamp(PlayerDataService.GetProfile(player).WaiterTier or 1, 1, 5)
end

function CrewService.GetChefProfitMultiplier(player: Player): number
	local tier = CrewService.GetChefTier(player)
	local spec = CrewService.CHEF_TIERS[tier] or CrewService.CHEF_TIERS[1]
	return 1 + spec.ProfitBonus
end

function CrewService.GetWaiterWalkSpeed(player: Player): number
	local tier = CrewService.GetWaiterTier(player)
	local spec = CrewService.WAITER_TIERS[tier] or CrewService.WAITER_TIERS[1]
	return spec.WalkSpeed
end

function CrewService.GetNextWaiterCost(player: Player): number?
	local count = CrewService.GetWaiterCount(player)
	if count >= CrewService.MAX_WAITERS then
		return nil
	end
	return CrewService.WAITER_COSTS[count + 1] or 540
end

function CrewService.GetWaiterTipMultiplier(player: Player): number
	local tier = CrewService.GetWaiterTier(player)
	local spec = CrewService.WAITER_TIERS[tier] or CrewService.WAITER_TIERS[1]
	return 1 + CrewService.GetWaiterCount(player) * 0.10 + spec.TipBonus
end

function CrewService.GetNextHireCost(player: Player): number
	local count = CrewService.GetCrewCount(player)
	return RecipeConfig.CrewHireBaseCost + count * RecipeConfig.CrewHireCostStep
end

function CrewService.GetMaxCrew(player: Player): number
	local level = PlayerDataService.GetProfile(player).RestaurantLevel
	local tier = RecipeConfig.RestaurantTiers[level] or RecipeConfig.RestaurantTiers[1]
	return tier.MaxCrew + MonetizationService.GetBonusCrewSlots(player)
end

function CrewService.GetCookSpeedMultiplier(player: Player): number
	local count = CrewService.GetCrewCount(player)
	local tier = CrewService.GetChefTier(player)
	local spec = CrewService.CHEF_TIERS[tier] or CrewService.CHEF_TIERS[1]
	return 1 + count * CREW_SPEED_BONUS_PER_MEMBER + spec.SpeedBonus
end

local function clearCrewVisualsForSlot(slot: BaseService.BaseSlot): ()
	local list = crewModels[slot]
	if not list then
		return
	end
	for _, m in ipairs(list) do
		if m.Parent then
			m:Destroy()
		end
	end
	crewModels[slot] = nil
end

local function spawnCrewChef(parent: Instance, index: number, worldCF: CFrame, accentColor: Color3, initialAction: string, initialLabel: string, chefTier: number): Model
	local rig = MafiaVisualBuilder.BuildChefRig("CrewChef_" .. tostring(index), accentColor, 1.04, worldCF * CFrame.new(0, 3.05, 0), false)
	local npc = rig.Model

	-- Measure exact foot-to-root offset so every R15 Chef stands flush on the kitchen tile floor
	local footOffset = math.clamp(rig.Root.Position.Y - (rig.LeftFoot.Position.Y - rig.LeftFoot.Size.Y * 0.5), 2.5, 3.6)
	rig.Root.CFrame = worldCF * CFrame.new(0, footOffset, 0)

	-- Anchor ONLY HumanoidRootPart; leave all R15 arms, elbows, torso & head unanchored so 60 FPS cooking animations work!
	rig.Root.Anchored = true
	for _, desc in ipairs(npc:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			if desc ~= rig.Root then
				desc.Anchored = false
				desc.Massless = true
			end
		end
	end

	local isBusy = false
	local hqModel = parent
	if hqModel and hqModel.Parent and hqModel.Parent:IsA("Model") then
		isBusy = (hqModel.Parent:GetAttribute("KitchenBusy") == true)
	end
	local startAction = if isBusy then initialAction else "IdleWatch"
	local startLabel = if isBusy then initialLabel else "STANDBY"

	-- Attach realistic rising culinary steam & burner sizzle sparks right on the Chef's sauté pan!
	local panPart = npc:FindFirstChild("SteelPan", true)
	if panPart and panPart:IsA("BasePart") then
		local steam = Instance.new("ParticleEmitter")
		steam.Name = "ChefPanSteam"
		steam.Color = ColorSequence.new(Color3.fromRGB(244, 240, 232))
		steam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.58),
			NumberSequenceKeypoint.new(0.5, 0.74),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		steam.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(1, 1.15),
		})
		steam.Lifetime = NumberRange.new(0.9, 1.5)
		steam.Rate = if isBusy then 8 else 0
		steam.Speed = NumberRange.new(1.2, 2.4)
		steam.SpreadAngle = Vector2.new(18, 18)
		steam.EmissionDirection = Enum.NormalId.Top
		steam.Parent = panPart

		local sizzle = Instance.new("ParticleEmitter")
		sizzle.Name = "ChefSizzleSparks"
		sizzle.Color = ColorSequence.new(Color3.fromRGB(255, 208, 96), Color3.fromRGB(242, 112, 36))
		sizzle.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.14), NumberSequenceKeypoint.new(1, 0) })
		sizzle.Lifetime = NumberRange.new(0.22, 0.45)
		sizzle.Rate = if isBusy then 5 else 0
		sizzle.Speed = NumberRange.new(2.2, 4.8)
		sizzle.SpreadAngle = Vector2.new(55, 55)
		sizzle.EmissionDirection = Enum.NormalId.Top
		sizzle.LightEmission = 0.8
		sizzle.Parent = panPart
	end

	npc:SetAttribute("ChefAction", startAction)
	npc:SetAttribute("ChefIndex", index)
	npc:SetAttribute("ChefTier", chefTier)
	npc:SetAttribute("ChefOffsetX", 0)
	npc:SetAttribute("ChefOffsetZ", 0)
	npc:SetAttribute("ChefTargetYaw", 0)
	npc:SetAttribute("IsFriendlyRestaurantNPC", true)
	npc:SetAttribute("IsCrewChef", true)

	local tierSpec = CrewService.CHEF_TIERS[chefTier] or CrewService.CHEF_TIERS[1]
	-- Visual Staff Mastery upgrades: Tier 4+ gold trim, Tier 5 Golden Michelin Toque + culinary sparkle aura!
	if chefTier >= 5 then
		for _, desc in ipairs(npc:GetDescendants()) do
			if desc:IsA("BasePart") and (string.find(desc.Name, "Hat") or string.find(desc.Name, "Toque")) then
				desc.Color = Color3.fromRGB(246, 204, 72)
				desc.Material = Enum.Material.Metal
			end
		end
		local aura = Instance.new("ParticleEmitter")
		aura.Name = "MichelinAura"
		aura.Color = ColorSequence.new(Color3.fromRGB(255, 224, 102), Color3.fromRGB(255, 186, 56))
		aura.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.16), NumberSequenceKeypoint.new(1, 0) })
		aura.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
		aura.Lifetime = NumberRange.new(0.8, 1.4)
		aura.Rate = 6
		aura.Speed = NumberRange.new(1.0, 2.2)
		aura.SpreadAngle = Vector2.new(35, 35)
		aura.LightEmission = 0.85
		aura.Parent = rig.Head
	end

	local bb = Instance.new("BillboardGui")
	bb.Name = "ChefBadge"
	bb.Size = UDim2.fromOffset(172, 22)
	bb.StudsOffset = Vector3.new(0, 2.6, 0)
	bb.MaxDistance = 42
	bb.Parent = rig.Head

	local lbl = Instance.new("TextLabel")
	lbl.Name = "StatusText"
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
	lbl.BackgroundTransparency = 0.08
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = if chefTier >= 2
		then string.format("★ %s #%d | %s", tierSpec.Title, index, startLabel)
		else string.format("CHEF #%d  |  %s", index, startLabel)
	lbl.TextSize = 9
	lbl.TextColor3 = if chefTier >= 5
		then Color3.fromRGB(255, 224, 96)
		elseif chefTier >= 3 then Color3.fromRGB(244, 212, 132)
		else Color3.fromRGB(234, 231, 224)
	lbl.Parent = bb
	Instance.new("UICorner", lbl).CornerRadius = UDim.new(0, 4)
	local st = Instance.new("UIStroke")
	st.Color = if chefTier >= 5 then Color3.fromRGB(255, 206, 68) else Color3.fromRGB(168, 138, 76)
	st.Thickness = if chefTier >= 4 then 1.5 else 1.1
	st.Parent = lbl

	npc.PrimaryPart = rig.Root
	CollectionService:AddTag(npc, "AnimatedKitchenChef")
	npc.Parent = parent
	return npc
end

local function countAliveChefs(slot: BaseService.BaseSlot, hq: Instance): number
	local existing = crewModels[slot]
	if not existing then
		return 0
	end
	local alive = 0
	for _, m in ipairs(existing) do
		if m and m.Parent == hq and m.PrimaryPart and m.PrimaryPart.Parent then
			alive += 1
		end
	end
	return alive
end

function CrewService.EnsureCrewVisualsForSlot(slot: BaseService.BaseSlot, forceRebuild: boolean?): ()
	local baseModel = BaseService.GetBaseModel(slot)
	if not baseModel then
		return
	end
	local hq = baseModel:FindFirstChild("RestaurantHQ")
	if not hq or not hq:IsA("Model") or not hq.PrimaryPart then
		return
	end

	local targetCount = math.min(CrewService.GetSlotCrewCount(slot), #CREW_STATIONS)
	local leadPlr = BaseService.GetBaseLeadPlayer(slot)
	local chefTier = if leadPlr then CrewService.GetChefTier(leadPlr) else 1
	if not forceRebuild then
		local existing = crewModels[slot]
		local aliveCount = countAliveChefs(slot, hq)
		if targetCount == 0 and (not existing or #existing == 0) then
			return
		end
		local tierMatches = existing and existing[1] and (existing[1]:GetAttribute("ChefTier") == chefTier)
		if existing and #existing == targetCount and aliveCount == targetCount and tierMatches then
			return
		end
	end

	clearCrewVisualsForSlot(slot)
	-- Also clean any orphaned CrewChef_* models inside HQ before spawning fresh
	for _, child in ipairs(hq:GetChildren()) do
		if child:IsA("Model") and string.sub(child.Name, 1, 9) == "CrewChef_" then
			child:Destroy()
		end
	end

	if targetCount <= 0 then
		return
	end

	local accentAttr = baseModel:GetAttribute("AccentColor")
	local accentColor = if typeof(accentAttr) == "Color3" then accentAttr else Color3.fromRGB(74, 188, 86)

	local spawned: { Model } = {}
	for i = 1, targetCount do
		local st = CREW_STATIONS[i]
		-- Face directly toward the sizzling commercial stove range (-Z in HQ local space)!
		local worldCF = hq.PrimaryPart.CFrame * CFrame.new(st.Pos)
		table.insert(spawned, spawnCrewChef(hq, i, worldCF, accentColor, st.Action, st.Label, chefTier))
	end
	crewModels[slot] = spawned
end

function CrewService.SyncCrewVisuals(player: Player): ()
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then
		return
	end
	CrewService.EnsureCrewVisualsForSlot(slot, false)
end

function CrewService.TryHireCrew(player: Player, bypassGold: boolean?): (boolean, string)
	local current = CrewService.GetCrewCount(player)
	local maxCrew = CrewService.GetMaxCrew(player)
	if current >= maxCrew then
		return false, string.format("Max Crew (%d) — Upgrade Restaurant HQ!", maxCrew)
	end

	local cost = CrewService.GetNextHireCost(player)
	if not bypassGold and not PlayerDataService.SpendCoins(player, cost) then
		return false, string.format("Need %d Gold", cost)
	end

	PlayerDataService.SetCrewCount(player, current + 1)
	CrewService.SyncCrewVisuals(player)
	print(string.format("[CrewService] %s hired Crew Chef #%d!", player.Name, current + 1))
	return true, string.format("Hired Kitchen Chef #%d! Fetches from Warehouse & cooks dishes.", current + 1)
end

function CrewService.TryHireWaiter(player: Player, bypassGold: boolean?): (boolean, string)
	if not BaseService.GetPlayerBaseSlot(player) then
		return false, "Claim your Restaurant Plaza first!"
	end
	local current = CrewService.GetWaiterCount(player)
	local cost = CrewService.GetNextWaiterCost(player)
	if not cost then
		return false, string.format("Max Waiters hired (%d / %d)!", CrewService.MAX_WAITERS, CrewService.MAX_WAITERS)
	end
	if not bypassGold and not PlayerDataService.SpendCoins(player, cost) then
		return false, string.format("Need %d Gold to hire Waiter #%d!", cost, current + 1)
	end

	PlayerDataService.SetWaiterCount(player, current + 1)
	if waiterChangedHandler then
		waiterChangedHandler(player)
	end
	print(string.format("[CrewService] %s hired Dining Waiter #%d!", player.Name, current + 1))
	return true, string.format("Hired Dining Waiter #%d! Delivers cooked dishes to customers (+10%% tips).", current + 1)
end

function CrewService.TryUpgradeChefMastery(player: Player): (boolean, string)
	if CrewService.GetCrewCount(player) <= 0 then
		return false, "Hire at least 1 Kitchen Chef before upgrading Chef Mastery!"
	end
	local curTier = math.clamp(PlayerDataService.GetProfile(player).ChefTier or 1, 1, 5)
	if curTier >= 5 then
		return false, "Your Chefs are already MAX Lv.5 MICHELIN MASTERS!"
	end
	local nextTier = curTier + 1
	local spec = CrewService.CHEF_TIERS[nextTier]
	if not PlayerDataService.SpendCoins(player, spec.Cost) then
		return false, string.format("Need %d Gold to promote Chefs to Lv.%d %s!", spec.Cost, nextTier, spec.Title)
	end
	PlayerDataService.SetChefTier(player, nextTier)
	local slot = BaseService.GetPlayerBaseSlot(player)
	if slot then
		CrewService.EnsureCrewVisualsForSlot(slot, true)
	end
	return true, string.format(
		"CHEF MASTERY LV.%d: %s! (+%d%% Cook Speed & +%d%% Dish Profit!)",
		nextTier, spec.Title, math.floor(spec.SpeedBonus * 100), math.floor(spec.ProfitBonus * 100)
	)
end

function CrewService.TryUpgradeWaiterMastery(player: Player): (boolean, string)
	if CrewService.GetWaiterCount(player) <= 0 then
		return false, "Hire at least 1 Dining Waiter before upgrading Waiter Mastery!"
	end
	local curTier = math.clamp(PlayerDataService.GetProfile(player).WaiterTier or 1, 1, 5)
	if curTier >= 5 then
		return false, "Your Waiters are already MAX Lv.5 GRAND STEWARDS!"
	end
	local nextTier = curTier + 1
	local spec = CrewService.WAITER_TIERS[nextTier]
	if not PlayerDataService.SpendCoins(player, spec.Cost) then
		return false, string.format("Need %d Gold to promote Waiters to Lv.%d %s!", spec.Cost, nextTier, spec.Title)
	end
	PlayerDataService.SetWaiterTier(player, nextTier)
	if waiterChangedHandler then
		waiterChangedHandler(player)
	end
	return true, string.format(
		"WAITER MASTERY LV.%d: %s! (%d Walk Speed & +%d%% Tip Bonus!)",
		nextTier, spec.Title, spec.WalkSpeed, math.floor(spec.TipBonus * 100)
	)
end

local function formatChefBadgeText(chefTier: number, idx: number, statusLabel: string): string
	local tierSpec = CrewService.CHEF_TIERS[chefTier] or CrewService.CHEF_TIERS[1]
	if chefTier >= 2 then
		return string.format("★ %s #%d | %s", tierSpec.Title, idx, statusLabel)
	end
	return string.format("CHEF #%d  |  %s", idx, statusLabel)
end

local function setChefPanEmitters(chefModel: Model, steamRate: number, sizzleRate: number): ()
	local steam = chefModel:FindFirstChild("ChefPanSteam", true)
	if steam and steam:IsA("ParticleEmitter") then
		steam.Rate = steamRate
	end
	local sizzle = chefModel:FindFirstChild("ChefSizzleSparks", true)
	if sizzle and sizzle:IsA("ParticleEmitter") then
		sizzle.Rate = sizzleRate
	end
end

local function applyReactiveChefStateForSlot(slot: BaseService.BaseSlot, cyclePhase: number): ()
	local baseModel = BaseService.GetBaseModel(slot)
	if not baseModel then
		return
	end
	local underRaid = (baseModel:GetAttribute("UnderRaid") == true)
	local kitchenBusy = (baseModel:GetAttribute("KitchenBusy") == true)

	local list = crewModels[slot]
	if list then
		for idx, chefModel in ipairs(list) do
			if chefModel.Parent then
				local chefTier = math.clamp(tonumber(chefModel:GetAttribute("ChefTier")) or 1, 1, 5)
				local badge = chefModel:FindFirstChild("ChefBadge", true)
				local lbl = if badge then badge:FindFirstChild("StatusText") else nil

				if underRaid then
					chefModel:SetAttribute("ChefAction", "RaidDuck")
					chefModel:SetAttribute("ChefOffsetX", 0)
					chefModel:SetAttribute("ChefOffsetZ", 0)
					chefModel:SetAttribute("ChefTargetYaw", 0)
					setChefPanEmitters(chefModel, 0, 0)
					if lbl and lbl:IsA("TextLabel") then
						lbl.Text = formatChefBadgeText(chefTier, idx, "COVER! RAID!")
						lbl.TextColor3 = Color3.fromRGB(255, 118, 96)
					end
				elseif not kitchenBusy then
					chefModel:SetAttribute("ChefAction", "IdleWatch")
					chefModel:SetAttribute("ChefOffsetX", 0)
					chefModel:SetAttribute("ChefOffsetZ", 0)
					chefModel:SetAttribute("ChefTargetYaw", 0)
					setChefPanEmitters(chefModel, 0, 0)
					if lbl and lbl:IsA("TextLabel") then
						lbl.Text = formatChefBadgeText(chefTier, idx, "STANDBY")
						lbl.TextColor3 = if chefTier >= 5
							then Color3.fromRGB(255, 224, 96)
							elseif chefTier >= 3 then Color3.fromRGB(244, 212, 132)
							else Color3.fromRGB(210, 214, 220)
					end
				else
					local nextSpec = CHEF_CYCLE_ACTIONS[((cyclePhase + idx - 1) % #CHEF_CYCLE_ACTIONS) + 1]
					local stepSign = if ((cyclePhase + idx) % 2 == 0) then 1 else -1
					local safeOffX = if nextSpec.Action == "Plating" then 0.75 * stepSign else 0.55 * stepSign
					chefModel:SetAttribute("ChefAction", nextSpec.Action)
					chefModel:SetAttribute("ChefOffsetX", safeOffX)
					chefModel:SetAttribute("ChefOffsetZ", 0)
					chefModel:SetAttribute("ChefTargetYaw", 0)
					local hot = (nextSpec.Action == "TossingPan" or nextSpec.Action == "Searing")
					setChefPanEmitters(chefModel, if hot then 8 else 2, if hot then 5 else 0)
					if lbl and lbl:IsA("TextLabel") then
						lbl.Text = formatChefBadgeText(chefTier, idx, nextSpec.Label)
						lbl.TextColor3 = if chefTier >= 5
							then Color3.fromRGB(255, 224, 96)
							elseif chefTier >= 3 then Color3.fromRGB(244, 212, 132)
							else Color3.fromRGB(234, 231, 224)
					end
				end
			end
		end
	end

	-- Keep MasterProChef_NPC reactive to RaidDuck / IdleWatch / active cooking too!
	local hq = baseModel:FindFirstChild("RestaurantHQ")
	local proChef = if hq then hq:FindFirstChild("MasterProChef_NPC") else nil
	if proChef and proChef:IsA("Model") then
		if underRaid then
			proChef:SetAttribute("ChefAction", "RaidDuck")
			proChef:SetAttribute("ChefOffsetX", 0)
		elseif not kitchenBusy then
			proChef:SetAttribute("ChefAction", "IdleWatch")
			proChef:SetAttribute("ChefOffsetX", 0)
		else
			local proAct = if (cyclePhase % 2 == 0) then "TossingPan" else "Plating"
			proChef:SetAttribute("ChefAction", proAct)
			proChef:SetAttribute("ChefOffsetX", if (cyclePhase % 2 == 0) then -0.7 else 0.7)
		end
	end
end

function CrewService.RefreshChefStatesForSlot(slot: BaseService.BaseSlot): ()
	applyReactiveChefStateForSlot(slot, math.floor(os.clock() / 4.5))
end

function CrewService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	unsubscribeBase = BaseService.OnBaseAssigned(function(player)
		CrewService.SyncCrewVisuals(player)
	end)

	unsubscribeBaseReleased = BaseService.OnBaseReleased(function(slot, _, remainingCount)
		if remainingCount == 0 then
			clearCrewVisualsForSlot(slot)
		end
	end)

	unsubscribeProfile = PlayerDataService.OnProfileChanged(function(player)
		local slot = BaseService.GetPlayerBaseSlot(player)
		if not slot then
			return
		end
		CrewService.EnsureCrewVisualsForSlot(slot, false)
	end)

	-- Hired Chefs loop: run ONCE per occupied Co-op Base (never double-cook for 2 teammates!)
	loopThread = task.spawn(function()
		while isRunning do
			task.wait(AUTO_COOK_INTERVAL)
			if not isRunning then
				break
			end
			for _, slot in ipairs(BaseService.GetSlotOrder()) do
				local lead = BaseService.GetBaseLeadPlayer(slot)
				if lead and CrewService.GetSlotCrewCount(slot) > 0 then
					if autoCookOnlyHandler then
						autoCookOnlyHandler(lead)
					elseif autoServeHandler then
						autoServeHandler(lead)
					end
				end
			end
		end
	end)

	-- Hired Waiters loop: run ONCE per occupied Co-op Base!
	waiterThread = task.spawn(function()
		while isRunning do
			task.wait(AUTO_WAITER_INTERVAL)
			if not isRunning then
				break
			end
			if autoWaiterHandler then
				for _, slot in ipairs(BaseService.GetSlotOrder()) do
					local lead = BaseService.GetBaseLeadPlayer(slot)
					if lead and CrewService.GetSlotWaiterCount(slot) > 0 then
						autoWaiterHandler(lead)
					end
				end
			end
		end
	end)

	-- Dynamic reactive kitchen choreography + self-healing Chef watchdog (preserves Mastery titles & reacts to KitchenBusy/UnderRaid)!
	chefChoreoThread = task.spawn(function()
		local tickCount = 0
		while isRunning do
			task.wait(1.6)
			if not isRunning then
				break
			end
			tickCount += 1
			local cyclePhase = math.floor(tickCount / 3)
			local runWatchdog = (tickCount % 3 == 0)
			for _, slot in ipairs(BaseService.GetSlotOrder()) do
				if runWatchdog and BaseService.GetBaseLeadPlayer(slot) then
					CrewService.EnsureCrewVisualsForSlot(slot, false)
				end
				applyReactiveChefStateForSlot(slot, cyclePhase)
			end
		end
	end)

	print("[Food Empire] CrewService started (Hireable Kitchen Chefs & Dining Waiters supply chain active)!")
end

function CrewService.Stop(): ()
	isRunning = false
	if loopThread then
		task.cancel(loopThread)
		loopThread = nil
	end
	if waiterThread then
		task.cancel(waiterThread)
		waiterThread = nil
	end
	if chefChoreoThread then
		task.cancel(chefChoreoThread)
		chefChoreoThread = nil
	end
	if unsubscribeBase then
		unsubscribeBase()
		unsubscribeBase = nil
	end
	if unsubscribeBaseReleased then
		unsubscribeBaseReleased()
		unsubscribeBaseReleased = nil
	end
	if unsubscribeProfile then
		unsubscribeProfile()
		unsubscribeProfile = nil
	end
	if playerRemovingConn then
		playerRemovingConn:Disconnect()
		playerRemovingConn = nil
	end
	for slot in pairs(crewModels) do
		clearCrewVisualsForSlot(slot)
	end
end

return CrewService
