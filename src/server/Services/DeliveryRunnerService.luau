--!strict

-- DeliveryRunnerService:
--  1. Hireable Autonomous Motorbike Couriers (up to 4 per player, upgradable in Empire Menu):
--     * Dedicated parked bikes on kickstands under the Wall-Hugging Rear Kitchen Alcove (headlights OFF).
--     * Riders dismount to chill on the covered porch bench / espresso table when idle!
--     * Hot Food Delivery Loop: A Waiter walks out the Rear Kitchen Service Door carrying 1 bag (or 2 stacked
--       bags once Cargo Lv.3+ Dual Delivery is unlocked) and hands them directly to a chilling Rider -> Rider
--       walks to their parked bike, mounts up, exits strictly via Rear Warehouse Blvd -> Left Moto Gate ->
--       Exterior Merge Driveway -> City Road -> dismounts curbside at Customer Drop #1 (and Drop #2 for Dual
--       Delivery!) -> returns via Left Moto Gate to park & chill!
--     * Warehouse Supply Loop: When no food order is waiting and any unlocked Warehouse drops below 90%, an
--       idle Rider hops on their bike, exits via the Left Moto Gate to Central Market, loads 5..16 crates,
--       returns via Left Moto Gate to the Warehouse Loading Apron, dismounts on foot to carry the crate to
--       CargoDoor, and parks back in the Rear Kitchen Alcove!
--  2. Manual Central Park Stealth Courier Dispatch (also exits cleanly via Left Moto Gate).

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SectorConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("SectorConfig")
)
local WarehouseConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("WarehouseConfig")
)
local MafiaVisualBuilder = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("MafiaVisualBuilder")
)
local BaseService = require("./BaseService")
local CourierAlcoveBuilder = require("./CourierAlcoveBuilder")
local WarehouseService = require("./WarehouseService")
local PlayerDataService = require("./PlayerDataService")
local MonetizationService = require("./MonetizationService")
local SyndicateContractService = require("./SyndicateContractService")
local TaskService = require("./TaskService")

type DeliveryTarget = {
	Name: string,
	Pos: Vector3,
}

type RunnerSession = {
	Owner: Player,
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	StatusLabel: TextLabel,
	Target: DeliveryTarget,
	ExitWaypoints: { Vector3 },
	ExitIdx: number,
	SpottedWarned: boolean,
}

type CourierJob = "None" | "Food" | "Supply"

type CourierPhase =
	"IdleChilling"
	| "WaiterHandoff"
	| "WalkingToBike"
	| "RidingOut"
	| "ToFoodDrop"
	| "FoodDropDismount"
	| "ToMarket"
	| "MarketLoading"
	| "ReturningToBase"
	| "ToWarehouseApron"
	| "WarehouseUnload"
	| "ReturningToBay"
	| "WalkingToChill"

type WaiterHandoffActor = {
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	Bag1: BasePart,
	Bag2: BasePart,
	DoorInsidePos: Vector3,
	HandoffPos: Vector3,
	Returning: boolean,
	SpawnedAt: number,
}

type SupplyCourier = {
	Owner: Player,
	SlotIndex: number,
	TeamColor: Color3,
	-- Separate Parked Bike + Walking Rider + Mounted Riding Rig
	ParkedBike: Model,
	WalkerModel: Model,
	WalkerHum: Humanoid,
	WalkerRoot: BasePart,
	WalkerBadge: TextLabel,
	HandCrate: BasePart,
	HandBag1: BasePart,
	HandBag2: BasePart,
	MountedModel: Model,
	MountedHum: Humanoid,
	MountedRoot: BasePart,
	MountedBadge: TextLabel,
	MountedCrate: BasePart,
	MountedDualBox: BasePart?,
	MountedDualTrim: BasePart?,
	MountedBag1: BasePart?,
	MountedBag2: BasePart?,
	IsMounted: boolean,
	-- State machine
	Job: CourierJob,
	Phase: CourierPhase,
	SubStep: number,
	PhaseUntil: number,
	Category: WarehouseConfig.WarehouseCategory,
	FoodStops: { DeliveryTarget },
	FoodStopIdx: number,
	Waypoints: { Vector3 },
	WaypointIdx: number,
	CurbParkCF: CFrame?,
	NextFoodOrderAt: number,
	ActiveWaiter: WaiterHandoffActor?,
	StuckTicks: number,
	LastPos: Vector3,
}

local DeliveryRunnerService = {}

-- Pricier Fleet & Upgrade Economy (upgraded inside Empire Menu)
DeliveryRunnerService.MAX_COURIERS = 4
DeliveryRunnerService.COURIER_COSTS = {
	[1] = 1500,
	[2] = 2700,
	[3] = 8500,
	[4] = 18000,
}

DeliveryRunnerService.MAX_SPEED_LEVEL = 5
DeliveryRunnerService.SPEED_TIERS = {
	[1] = { Speed = 29, Cost = nil :: number? },
	[2] = { Speed = 34, Cost = 3800 },
	[3] = { Speed = 39, Cost = 8500 },
	[4] = { Speed = 44, Cost = 18000 },
	[5] = { Speed = 50, Cost = 35000 },
}

DeliveryRunnerService.MAX_CARGO_LEVEL = 4
DeliveryRunnerService.CARGO_TIERS = {
	[1] = { Crates = 5,  MaxOrders = 1, TipMult = 1.00, Cost = nil :: number?, DualDelivery = false },
	[2] = { Crates = 8,  MaxOrders = 1, TipMult = 1.20, Cost = 4500,           DualDelivery = false },
	[3] = { Crates = 12, MaxOrders = 2, TipMult = 1.30, Cost = 12500,          DualDelivery = true  },
	[4] = { Crates = 16, MaxOrders = 2, TipMult = 1.45, Cost = 28000,          DualDelivery = true  },
}

local COOLDOWN_SECONDS = 15
local RUNNER_MAX_HP = 180
local WALKER_SPEED = 16.5
local BASE_PAYOUT_GOLD = 95
local BASE_PAYOUT_REP = 24
local BASE_PAYOUT_EXP = 45
local FOOD_ORDER_GOLD = 115
local FOOD_ORDER_REP = 18
local FOOD_ORDER_EXP = 38
local RESTOCK_THRESHOLD = 0.90 -- Idle & chill once all unlocked warehouses reach 90%+!

local CENTRAL_MARKET_BAYS: { [WarehouseConfig.WarehouseCategory]: Vector3 } = {
	Fish = Vector3.new(66, 4.5, 66),
	Meat = Vector3.new(66, 4.5, -66),
	Vegetable = Vector3.new(-66, 4.5, -66),
	Fruit = Vector3.new(-66, 4.5, 66),
}

local CITY_FOOD_DROPS: { DeliveryTarget } = {
	{ Name = "Plaza Fountain",      Pos = Vector3.new(0, 3.0, 26) },
	{ Name = "Royal Hall Steps",    Pos = Vector3.new(0, 3.0, -96) },
	{ Name = "Little Italy Row",    Pos = Vector3.new(-158, 3.0, -266) },
	{ Name = "Jade Tea Arcade",     Pos = Vector3.new(158, 3.0, -266) },
	{ Name = "Sunset Cafe Strip",   Pos = Vector3.new(-158, 3.0, 266) },
	{ Name = "Harborview Bistro",   Pos = Vector3.new(158, 3.0, 266) },
	{ Name = "Black Market Row",    Pos = Vector3.new(-288, 3.0, 216) },
	{ Name = "Spice Bazaar Square", Pos = Vector3.new(282, 3.0, -130) },
}

local CENTRAL_PARK_TARGETS: { DeliveryTarget } = {
	{ Name = "Central Park Fountain",     Pos = Vector3.new(0, 4.5, 24) },
	{ Name = "Central Park North Lawn",   Pos = Vector3.new(0, 4.5, -52) },
	{ Name = "Central Park Cherry Bench", Pos = Vector3.new(-78, 4.5, 78) },
	{ Name = "Central Park East Garden",  Pos = Vector3.new(78, 4.5, -78) },
	{ Name = "Central Park West Plaza",   Pos = Vector3.new(-78, 4.5, -22) },
}

local isRunning = false
local runnerFolder: Folder? = nil
local stashFolder: Folder? = nil
local activeRunners: { [Player]: RunnerSession } = {}
local supplyCouriers: { [Player]: { SupplyCourier } } = {}
local courierRespawnUntil: { [Player]: { [number]: number } } = {}
local lastDispatchAt: { [Player]: number } = {}
local aiThread: thread? = nil
local playerRemovingConn: RBXScriptConnection? = nil
local unsubBase: (() -> ())? = nil

local function sendToast(player: Player, msg: string): ()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local ev = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
	if ev and ev:IsA("RemoteEvent") then
		ev:FireClient(player, msg)
	end
end

local function getBaseModelForPlayer(player: Player): Model?
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then
		return nil
	end
	return BaseService.GetBaseModel(slot)
end

local function getFrontGateSpawn(player: Player, sideOffset: number?): Vector3
	local base = getBaseModelForPlayer(player)
	local bp = if base then (base:FindFirstChild("BasePivot") or base.PrimaryPart) else nil
	if bp and bp:IsA("BasePart") then
		return (bp.CFrame * CFrame.new(sideOffset or 0, 4.5, 118)).Position
	end
	return Vector3.new(sideOffset or 0, 4.5, 220)
end

-- Returns (ApronParkCFrame on Rear Warehouse Blvd, CargoDoorPos on foot)
local function getWarehouseApronAndDoor(player: Player, category: WarehouseConfig.WarehouseCategory): (CFrame, Vector3)
	local slot = BaseService.GetPlayerBaseSlot(player)
	local base = getBaseModelForPlayer(player)
	local bp = if base then base:FindFirstChild("BasePivot") else nil
	if slot and base and bp and bp:IsA("BasePart") then
		for _, plot in ipairs(CollectionService:GetTagged("WarehousePlot")) do
			if plot:GetAttribute("BaseSlot") == slot and plot:GetAttribute("Category") == category then
				local door = plot:FindFirstChild("CargoDoor", true)
				local piv = plot:FindFirstChild("PlotPivot")
				local refPart = if door and door:IsA("BasePart") then door elseif piv and piv:IsA("BasePart") then piv else nil
				if refPart then
					local rel = bp.CFrame:PointToObjectSpace(refPart.Position)
					local groundY = bp.Size.Y * 0.5
					local apronPos = (bp.CFrame * CFrame.new(rel.X, groundY + 0.5, -108.5)).Position
					local doorPos = (bp.CFrame * CFrame.new(rel.X, groundY + 0.5, rel.Z + 4.5)).Position
					-- Face toward CargoDoor so the parked bike sits neatly perpendicular to the warehouse!
					return CFrame.lookAt(apronPos, Vector3.new(doorPos.X, apronPos.Y, doorPos.Z)), doorPos
				end
			end
		end
	end
	local fb = getFrontGateSpawn(player, 0)
	return CFrame.new(fb), fb
end

-- ============================================================================
-- UPGRADE GETTERS & EMPIRE MENU ACTIONS
-- ============================================================================
function DeliveryRunnerService.GetCourierCount(player: Player): number
	return PlayerDataService.GetProfile(player).CourierCount or 0
end

function DeliveryRunnerService.GetNextCourierCost(player: Player): number?
	local count = DeliveryRunnerService.GetCourierCount(player)
	if count >= DeliveryRunnerService.MAX_COURIERS then
		return nil
	end
	return DeliveryRunnerService.COURIER_COSTS[count + 1]
end

function DeliveryRunnerService.GetSpeedLevel(player: Player): number
	return math.clamp(PlayerDataService.GetProfile(player).CourierSpeedLevel or 1, 1, DeliveryRunnerService.MAX_SPEED_LEVEL)
end

function DeliveryRunnerService.GetNextSpeedCost(player: Player): number?
	local lv = DeliveryRunnerService.GetSpeedLevel(player)
	if lv >= DeliveryRunnerService.MAX_SPEED_LEVEL then
		return nil
	end
	local nextSpec = DeliveryRunnerService.SPEED_TIERS[lv + 1]
	return if nextSpec then nextSpec.Cost else nil
end

function DeliveryRunnerService.GetCourierSpeed(player: Player): number
	local lv = DeliveryRunnerService.GetSpeedLevel(player)
	local spec = DeliveryRunnerService.SPEED_TIERS[lv] or DeliveryRunnerService.SPEED_TIERS[1]
	return spec.Speed
end

function DeliveryRunnerService.GetCargoLevel(player: Player): number
	return math.clamp(PlayerDataService.GetProfile(player).CourierCargoLevel or 1, 1, DeliveryRunnerService.MAX_CARGO_LEVEL)
end

function DeliveryRunnerService.GetNextCargoCost(player: Player): number?
	local lv = DeliveryRunnerService.GetCargoLevel(player)
	if lv >= DeliveryRunnerService.MAX_CARGO_LEVEL then
		return nil
	end
	local nextSpec = DeliveryRunnerService.CARGO_TIERS[lv + 1]
	return if nextSpec then nextSpec.Cost else nil
end

function DeliveryRunnerService.GetCargoSpec(player: Player)
	local lv = DeliveryRunnerService.GetCargoLevel(player)
	return DeliveryRunnerService.CARGO_TIERS[lv] or DeliveryRunnerService.CARGO_TIERS[1]
end

function DeliveryRunnerService.HasDualDelivery(player: Player): boolean
	return DeliveryRunnerService.GetCargoSpec(player).DualDelivery == true
end

local function refreshDualBoxVisuals(c: SupplyCourier): ()
	local dual = DeliveryRunnerService.HasDualDelivery(c.Owner)
	local pBox = c.ParkedBike:FindFirstChild("DualThermalBox")
	local pTrim = c.ParkedBike:FindFirstChild("DualThermalTrim")
	if pBox and pBox:IsA("BasePart") then pBox.Transparency = if dual then 0 else 1 end
	if pTrim and pTrim:IsA("BasePart") then pTrim.Transparency = if dual then 0 else 1 end
	if c.MountedDualBox then c.MountedDualBox.Transparency = if dual then 0 else 1 end
	if c.MountedDualTrim then c.MountedDualTrim.Transparency = if dual then 0 else 1 end
end

function DeliveryRunnerService.TryUpgradeSpeed(player: Player): (boolean, string)
	if not BaseService.GetPlayerBaseSlot(player) then
		return false, "Claim your Restaurant Plaza first!"
	end
	local lv = DeliveryRunnerService.GetSpeedLevel(player)
	local cost = DeliveryRunnerService.GetNextSpeedCost(player)
	if not cost then
		return false, string.format("Courier Engine already MAX (Lv.%d • %d Speed)!", DeliveryRunnerService.MAX_SPEED_LEVEL, DeliveryRunnerService.GetCourierSpeed(player))
	end
	if not PlayerDataService.SpendCoins(player, cost) then
		return false, string.format("Need %d Gold to upgrade Courier Engine to Lv.%d!", cost, lv + 1)
	end

	local nextLv = lv + 1
	PlayerDataService.SetCourierSpeedLevel(player, nextLv)
	local newSpd = DeliveryRunnerService.GetCourierSpeed(player)
	local list = supplyCouriers[player]
	if list then
		for _, c in ipairs(list) do
			c.MountedHum.WalkSpeed = newSpd
		end
	end
	return true, string.format("Courier Engine upgraded to Lv.%d (%d Cruise Speed)!", nextLv, newSpd)
end

function DeliveryRunnerService.TryUpgradeCargo(player: Player): (boolean, string)
	if not BaseService.GetPlayerBaseSlot(player) then
		return false, "Claim your Restaurant Plaza first!"
	end
	local lv = DeliveryRunnerService.GetCargoLevel(player)
	local cost = DeliveryRunnerService.GetNextCargoCost(player)
	if not cost then
		return false, "Cargo & Dual Delivery already MAXED!"
	end
	if not PlayerDataService.SpendCoins(player, cost) then
		return false, string.format("Need %d Gold to upgrade Courier Cargo to Lv.%d!", cost, lv + 1)
	end

	local nextLv = lv + 1
	PlayerDataService.SetCourierCargoLevel(player, nextLv)
	local spec = DeliveryRunnerService.GetCargoSpec(player)
	local list = supplyCouriers[player]
	if list then
		for _, c in ipairs(list) do
			refreshDualBoxVisuals(c)
		end
	end
	if nextLv == 3 then
		return true, string.format("Cargo Lv.3 UNLOCKED DUAL DELIVERY! Waiters now hand off 2 hot orders per run + %d crates/supply trip!", spec.Crates)
	end
	return true, string.format("Courier Cargo upgraded to Lv.%d (%d crates/trip • %d hot order%s)!", nextLv, spec.Crates, spec.MaxOrders, if spec.MaxOrders > 1 then "s" else "")
end

-- ============================================================================
-- CLEANUP & BADGE HELPERS
-- ============================================================================
local function destroyWaiterActor(c: SupplyCourier): ()
	if c.ActiveWaiter then
		if c.ActiveWaiter.Model.Parent then
			c.ActiveWaiter.Model:Destroy()
		end
		c.ActiveWaiter = nil
	end
end

local function destroyCourierModels(c: SupplyCourier): ()
	destroyWaiterActor(c)
	if c.ParkedBike.Parent then c.ParkedBike:Destroy() end
	if c.WalkerModel.Parent then c.WalkerModel:Destroy() end
	if c.MountedModel.Parent then c.MountedModel:Destroy() end
end

local function clearRunner(player: Player): ()
	local s = activeRunners[player]
	if s then
		if s.Model.Parent then
			s.Model:Destroy()
		end
		activeRunners[player] = nil
	end
end

local function clearSupplyCouriers(player: Player): ()
	local list = supplyCouriers[player]
	if list then
		for _, c in ipairs(list) do
			destroyCourierModels(c)
		end
		supplyCouriers[player] = nil
	end
	courierRespawnUntil[player] = nil
end

local function attachCourierBadge(head: BasePart, hum: Humanoid, titleText: string): TextLabel
	local bb = Instance.new("BillboardGui")
	bb.Name = "CourierBadge"
	bb.Size = UDim2.fromOffset(236, 40)
	bb.StudsOffset = Vector3.new(0, 3.1, 0)
	bb.MaxDistance = 190
	bb.Parent = head

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 0, 22)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
	lbl.BackgroundTransparency = 0.08
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = titleText
	lbl.TextSize = 10
	lbl.TextColor3 = Color3.fromRGB(224, 198, 134)
	lbl.Parent = bb
	Instance.new("UICorner", lbl).CornerRadius = UDim.new(0, 4)
	local st = Instance.new("UIStroke")
	st.Color = Color3.fromRGB(64, 68, 78)
	st.Thickness = 1.1
	st.Parent = lbl

	local hpBg = Instance.new("Frame")
	hpBg.Position = UDim2.new(0.06, 0, 0, 25)
	hpBg.Size = UDim2.new(0.88, 0, 0, 9)
	hpBg.BackgroundColor3 = Color3.fromRGB(14, 15, 19)
	hpBg.Parent = bb
	Instance.new("UICorner", hpBg).CornerRadius = UDim.new(0, 3)

	local hpFill = Instance.new("Frame")
	hpFill.Size = UDim2.fromScale(1, 1)
	hpFill.BackgroundColor3 = Color3.fromRGB(72, 134, 92)
	hpFill.Parent = hpBg
	Instance.new("UICorner", hpFill).CornerRadius = UDim.new(0, 3)

	hum.HealthChanged:Connect(function(hp: number)
		local frac = math.clamp(hp / math.max(1, hum.MaxHealth), 0, 1)
		hpFill.Size = UDim2.fromScale(frac, 1)
		hpFill.BackgroundColor3 = if frac > 0.5
			then Color3.fromRGB(72, 134, 92)
			elseif frac > 0.25 then Color3.fromRGB(178, 140, 58)
			else Color3.fromRGB(154, 34, 42)
	end)

	return lbl
end

local function setCourierStatus(c: SupplyCourier, text: string, color: Color3?): ()
	local col = color or Color3.fromRGB(224, 198, 134)
	c.WalkerBadge.Text = text
	c.WalkerBadge.TextColor3 = col
	c.MountedBadge.Text = text
	c.MountedBadge.TextColor3 = col
end

local function setWalkerCarryVisuals(c: SupplyCourier, crateCol: Color3?, bagCount: number): ()
	if crateCol then
		c.HandCrate.Color = crateCol
		c.HandCrate.Transparency = 0
	else
		c.HandCrate.Transparency = 1
	end
	c.HandBag1.Transparency = if bagCount >= 1 then 0 else 1
	c.HandBag2.Transparency = if bagCount >= 2 then 0 else 1
end

local function setMountedCargoVisuals(c: SupplyCourier, crateCol: Color3?, bagCount: number): ()
	if crateCol then
		c.MountedCrate.Color = crateCol
		c.MountedCrate.Transparency = 0
	else
		c.MountedCrate.Transparency = 1
	end
	local hasDual = DeliveryRunnerService.HasDualDelivery(c.Owner)
	-- When Dual Thermal Box is unlocked, show bags tucked neatly unless crate is loaded
	if c.MountedBag1 then
		c.MountedBag1.Transparency = if (bagCount >= 1 and not hasDual) then 0 else 1
	end
	if c.MountedBag2 then
		c.MountedBag2.Transparency = if (bagCount >= 2 and not hasDual) then 0 else 1
	end
end

-- Place ParkedBike cleanly on the ground tilted 7 deg on its kickstand!
local function parkBikeAt(c: SupplyCourier, groundCF: CFrame): ()
	-- Ground surface -> BikeRoot sits +3.48 studs up so tires rest flush on the slate!
	local tiltCF = groundCF * CFrame.new(0, 3.48, 0) * CFrame.Angles(0, 0, math.rad(7))
	c.ParkedBike:PivotTo(tiltCF)
	c.ParkedBike.Parent = runnerFolder or Workspace
end

-- Seamlessly switch courier between Dismounted (Parked Bike + Walking Rider) and Mounted (Riding Bike)
local function setCourierMounted(c: SupplyCourier, mounted: boolean, referenceCF: CFrame): ()
	local stash = stashFolder
	local activeParent = runnerFolder or Workspace

	if mounted then
		-- Sync HP from Walker -> Mounted
		c.MountedHum.Health = math.clamp(c.WalkerHum.Health, 1, c.MountedHum.MaxHealth)
		c.MountedHum.WalkSpeed = DeliveryRunnerService.GetCourierSpeed(c.Owner)
		c.WalkerHum.Sit = false
		c.WalkerModel.Parent = stash
		c.ParkedBike.Parent = stash

		local rideCF = referenceCF * CFrame.new(0, 3.6, 0)
		c.MountedModel:PivotTo(rideCF)
		c.MountedModel.Parent = activeParent
		CourierAlcoveBuilder.MarkCourierAllowed(c.MountedModel)
		c.IsMounted = true
		c.LastPos = c.MountedRoot.Position
		c.StuckTicks = 0
	else
		-- Sync HP from Mounted -> Walker
		c.WalkerHum.Health = math.clamp(c.MountedHum.Health, 1, c.WalkerHum.MaxHealth)
		c.WalkerHum.WalkSpeed = WALKER_SPEED
		c.WalkerHum.Sit = false
		c.MountedModel.Parent = stash

		parkBikeAt(c, referenceCF)
		-- Place rider neatly beside the left side of the parked bike!
		local dismountCF = referenceCF * CFrame.new(-3.0, 2.8, 0.2)
		c.WalkerModel:PivotTo(dismountCF)
		c.WalkerModel.Parent = activeParent
		CourierAlcoveBuilder.MarkCourierAllowed(c.WalkerModel)
		c.IsMounted = false
		c.LastPos = c.WalkerRoot.Position
		c.StuckTicks = 0
	end
end

-- Pick an unlocked warehouse strictly BELOW 90% stock; returns nil if all warehouses are stocked (so rider idles & chills!)
local function pickNeedyWarehouseCategory(player: Player, slotIndex: number): WarehouseConfig.WarehouseCategory?
	local snap = WarehouseService.GetInventorySnapshot(player)
	local candidates: { { Cat: WarehouseConfig.WarehouseCategory, Ratio: number } } = {}

	for _, cat in ipairs(WarehouseConfig.Categories) do
		if (snap.Levels[cat] or 0) >= 1 then
			local cap = math.max(1, snap.Capacities[cat] or 25)
			local ratio = (snap.CategoryTotals[cat] or 0) / cap
			if ratio < RESTOCK_THRESHOLD then
				table.insert(candidates, { Cat = cat, Ratio = ratio })
			end
		end
	end

	if #candidates == 0 then
		return nil
	end

	table.sort(candidates, function(a, b)
		return a.Ratio < b.Ratio
	end)

	-- Stagger across multiple couriers so they don't all hit the exact same warehouse simultaneously
	local pickIdx = ((slotIndex - 1) % #candidates) + 1
	return candidates[pickIdx].Cat
end

local function pickFoodDeliveryStops(player: Player, count: number): { DeliveryTarget }
	local pool = table.clone(CITY_FOOD_DROPS)
	local base = getBaseModelForPlayer(player)
	local bp = if base then base:FindFirstChild("BasePivot") else nil
	local origin = if bp and bp:IsA("BasePart") then bp.Position else Vector3.zero

	-- Prefer the 5 closest city drop points to the player's base so deliveries feel responsive & visible!
	table.sort(pool, function(a, b)
		return (a.Pos - origin).Magnitude < (b.Pos - origin).Magnitude
	end)

	local topCount = math.min(5, #pool)
	local chosen: { DeliveryTarget } = {}
	local used: { [number]: boolean } = {}
	for _ = 1, math.min(count, topCount) do
		local tries = 0
		while tries < 12 do
			tries += 1
			local idx = math.random(1, topCount)
			if not used[idx] then
				used[idx] = true
				table.insert(chosen, pool[idx])
				break
			end
		end
	end
	if #chosen == 0 then
		table.insert(chosen, CITY_FOOD_DROPS[1])
	end
	return chosen
end

-- Spawn a temporary Waiter NPC stepping out of the Rear Kitchen Service Door with 1 or 2 stacked hot takeout bags!
local function spawnWaiterForHandoff(c: SupplyCourier, bagCount: number): WaiterHandoffActor?
	destroyWaiterActor(c)
	local base = getBaseModelForPlayer(c.Owner)
	if not base then
		return nil
	end
	local doorInside, handoffPos = CourierAlcoveBuilder.GetWaiterHandoffPoints(base)
	if not doorInside or not handoffPos then
		return nil
	end

	local isFemale = (c.SlotIndex % 2 == 0)
	local rig = MafiaVisualBuilder.BuildWaiterRig(
		string.format("KitchenDispatchWaiter_%d_%d", c.Owner.UserId, c.SlotIndex),
		isFemale,
		1.0,
		CFrame.lookAt(doorInside + Vector3.new(0, 2.8, 0), Vector3.new(handoffPos.X, doorInside.Y + 2.8, handoffPos.Z))
	)
	local hum = Instance.new("Humanoid")
	hum.MaxHealth = 100
	hum.Health = 100
	hum.WalkSpeed = 16.0
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.Parent = rig.Model

	local bag1 = rig.AddPart(rig.Torso, "OrderBag1", Vector3.new(1.18, 1.05, 0.96), CFrame.new(0, 0.05, -1.15), Color3.fromRGB(216, 152, 68), Enum.Material.Fabric, nil)
	local bag2 = rig.AddPart(rig.Torso, "OrderBag2", Vector3.new(1.10, 0.96, 0.90), CFrame.new(0, 1.05, -1.15), Color3.fromRGB(168, 48, 52), Enum.Material.Fabric, nil)
	bag2.Transparency = if bagCount >= 2 then 0 else 1

	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(180, 22)
	bb.StudsOffset = Vector3.new(0, 3.0, 0)
	bb.MaxDistance = 120
	bb.Parent = rig.Head
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(18, 20, 26)
	lbl.BackgroundTransparency = 0.12
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 10
	lbl.TextColor3 = Color3.fromRGB(246, 208, 118)
	lbl.Text = if bagCount >= 2 then "WAITER  |  DUAL ORDER READY!" else "WAITER  |  HOT ORDER READY!"
	lbl.Parent = bb
	Instance.new("UICorner", lbl).CornerRadius = UDim.new(0, 4)

	rig.Model.PrimaryPart = rig.Root
	CourierAlcoveBuilder.MarkCourierAllowed(rig.Model)
	rig.Model.Parent = runnerFolder or Workspace

	return {
		Model = rig.Model,
		Humanoid = hum,
		Root = rig.Root,
		Bag1 = bag1,
		Bag2 = bag2,
		DoorInsidePos = doorInside,
		HandoffPos = handoffPos,
		Returning = false,
		SpawnedAt = os.clock(),
	}
end

-- ============================================================================
-- BUILD FULL COURIER TRIO (PARKED BIKE + WALKING RIDER + MOUNTED RIG)
-- ============================================================================
local function buildAutonomousCourier(owner: Player, slotIndex: number): SupplyCourier?
	local slot = BaseService.GetPlayerBaseSlot(owner)
	local base = getBaseModelForPlayer(owner)
	if not slot or not base then
		return nil
	end

	local teamCol = if SectorConfig.FactionColors[slot]
		then SectorConfig.FactionColors[slot]
		else Color3.fromRGB(168, 138, 76)
	local hasDual = DeliveryRunnerService.HasDualDelivery(owner)
	local bayCF = CourierAlcoveBuilder.GetBayCFrame(base, slotIndex) or CFrame.new(getFrontGateSpawn(owner, slotIndex * 6))
	local chillPos = CourierAlcoveBuilder.GetChillTarget(base, slotIndex)
	local startWalkPos = chillPos or (bayCF * CFrame.new(-3.2, 2.8, 0)).Position

	-- 1. Parked Motorbike Model (kickstand down, headlight OFF)
	local parkedBike = MafiaVisualBuilder.BuildParkedMotorbikeModel(
		string.format("ParkedMoto_%d_%d", owner.UserId, slotIndex),
		teamCol,
		1.0,
		bayCF * CFrame.new(0, 3.48, 0) * CFrame.Angles(0, 0, math.rad(7)),
		hasDual
	)
	parkedBike:SetAttribute("OwnerUserId", owner.UserId)
	parkedBike:SetAttribute("BaseSlot", slot)
	parkedBike.Parent = runnerFolder or Workspace

	-- 2. Standalone Walking Rider Rig
	local walkerRig, handCrate, handBag1, handBag2 = MafiaVisualBuilder.BuildCourierWalkerRig(
		string.format("MotoWalker_%d_%d", owner.UserId, slotIndex),
		teamCol,
		1.0,
		CFrame.new(startWalkPos + Vector3.new(0, 2.5, 0))
	)
	local walkerHum = Instance.new("Humanoid")
	walkerHum.MaxHealth = RUNNER_MAX_HP
	walkerHum.Health = RUNNER_MAX_HP
	walkerHum.WalkSpeed = WALKER_SPEED
	walkerHum.BreakJointsOnDeath = false
	walkerHum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	walkerHum.Parent = walkerRig.Model
	local walkerBadge = attachCourierBadge(walkerRig.Head, walkerHum, string.format("MOTO #%d  |  CHILLING AT PORCH", slotIndex))
	walkerRig.Model.PrimaryPart = walkerRig.Root
	walkerRig.Model:SetAttribute("OwnerUserId", owner.UserId)
	walkerRig.Model:SetAttribute("Faction", BaseService.GetPlayerFactionId(owner))
	walkerRig.Model:SetAttribute("BaseSlot", slot)
	CollectionService:AddTag(walkerRig.Model, "PlayerDeliveryRunner")
	CourierAlcoveBuilder.MarkCourierAllowed(walkerRig.Model)
	walkerRig.Model.Parent = runnerFolder or Workspace

	-- 3. Mounted Riding Rig (stashed cleanly in ServerStorage until Rider mounts up!)
	local mountedRig, mountedCrate = MafiaVisualBuilder.BuildMotorbikeCourierRig(
		string.format("MotorbikeCourier_%d_%d", owner.UserId, slotIndex),
		teamCol,
		1.0,
		bayCF * CFrame.new(0, 3.6, 0)
	)
	local mountedHum = Instance.new("Humanoid")
	mountedHum.MaxHealth = RUNNER_MAX_HP
	mountedHum.Health = RUNNER_MAX_HP
	mountedHum.WalkSpeed = DeliveryRunnerService.GetCourierSpeed(owner)
	mountedHum.HipHeight = 3.45
	mountedHum.BreakJointsOnDeath = false
	mountedHum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	mountedHum.Parent = mountedRig.Model
	local mountedBadge = attachCourierBadge(mountedRig.Head, mountedHum, string.format("MOTO #%d  |  ON THE ROAD", slotIndex))
	mountedRig.Model.PrimaryPart = mountedRig.Root
	mountedRig.Model:SetAttribute("OwnerUserId", owner.UserId)
	mountedRig.Model:SetAttribute("Faction", BaseService.GetPlayerFactionId(owner))
	mountedRig.Model:SetAttribute("BaseSlot", slot)
	CollectionService:AddTag(mountedRig.Model, "PlayerDeliveryRunner")
	CourierAlcoveBuilder.MarkCourierAllowed(mountedRig.Model)
	mountedRig.Model.Parent = stashFolder

	local dualBox = mountedRig.Model:FindFirstChild("DualThermalBox", true)
	local dualTrim = mountedRig.Model:FindFirstChild("DualThermalTrim", true)
	local mBag1 = mountedRig.Model:FindFirstChild("CarriedFoodBag1", true)
	local mBag2 = mountedRig.Model:FindFirstChild("CarriedFoodBag2", true)

	local courier: SupplyCourier = {
		Owner = owner,
		SlotIndex = slotIndex,
		TeamColor = teamCol,
		ParkedBike = parkedBike,
		WalkerModel = walkerRig.Model,
		WalkerHum = walkerHum,
		WalkerRoot = walkerRig.Root,
		WalkerBadge = walkerBadge,
		HandCrate = handCrate,
		HandBag1 = handBag1,
		HandBag2 = handBag2,
		MountedModel = mountedRig.Model,
		MountedHum = mountedHum,
		MountedRoot = mountedRig.Root,
		MountedBadge = mountedBadge,
		MountedCrate = mountedCrate,
		MountedDualBox = if dualBox and dualBox:IsA("BasePart") then dualBox else nil,
		MountedDualTrim = if dualTrim and dualTrim:IsA("BasePart") then dualTrim else nil,
		MountedBag1 = if mBag1 and mBag1:IsA("BasePart") then mBag1 else nil,
		MountedBag2 = if mBag2 and mBag2:IsA("BasePart") then mBag2 else nil,
		IsMounted = false,
		Job = "None",
		Phase = "IdleChilling",
		SubStep = 0,
		PhaseUntil = os.clock() + 2.5 + slotIndex * 1.4, -- Brief chill right on spawn so player sees parked bikes & chilling riders!
		Category = "Fish",
		FoodStops = {},
		FoodStopIdx = 1,
		Waypoints = {},
		WaypointIdx = 1,
		CurbParkCF = nil,
		NextFoodOrderAt = os.clock() + 8 + slotIndex * 7,
		ActiveWaiter = nil,
		StuckTicks = 0,
		LastPos = startWalkPos,
	}

	refreshDualBoxVisuals(courier)

	local function onCourierDied(diedModel: Model): ()
		local map = courierRespawnUntil[owner]
		if not map then
			map = {}
			courierRespawnUntil[owner] = map
		end
		map[slotIndex] = os.clock() + 12
		destroyWaiterActor(courier)
		if courier.ParkedBike.Parent then courier.ParkedBike:Destroy() end
		if diedModel == courier.MountedModel and courier.WalkerModel.Parent then
			courier.WalkerModel:Destroy()
		elseif diedModel == courier.WalkerModel and courier.MountedModel.Parent then
			courier.MountedModel:Destroy()
		end
		MafiaVisualBuilder.PlayDeathSequence(diedModel, false, nil)
		sendToast(owner, string.format("Motorbike Courier #%d was ambushed! Returning to Alcove in 12s.", slotIndex))
	end

	mountedHum.Died:Connect(function() onCourierDied(mountedRig.Model) end)
	walkerHum.Died:Connect(function() onCourierDied(walkerRig.Model) end)

	return courier
end

function DeliveryRunnerService.SyncCouriersForPlayer(player: Player): ()
	local base = getBaseModelForPlayer(player)
	if not base then
		return
	end
	local count = DeliveryRunnerService.GetCourierCount(player)
	CourierAlcoveBuilder.UpdateUnlockedBayVisuals(base, math.max(2, count))
	if count <= 0 then
		clearSupplyCouriers(player)
		return
	end

	local list = supplyCouriers[player]
	if not list then
		list = {}
		supplyCouriers[player] = list
	end

	for i = #list, 1, -1 do
		local c = list[i]
		local alive = c.MountedHum.Health > 0 and c.WalkerHum.Health > 0
			and (c.MountedModel.Parent ~= nil or c.WalkerModel.Parent ~= nil)
		if not alive then
			destroyCourierModels(c)
			table.remove(list, i)
		end
	end

	local now = os.clock()
	local cdMap = courierRespawnUntil[player]
	for slotIdx = 1, math.min(count, DeliveryRunnerService.MAX_COURIERS) do
		local exists = false
		for _, c in ipairs(list) do
			if c.SlotIndex == slotIdx then
				exists = true
				break
			end
		end
		if not exists then
			if cdMap and (cdMap[slotIdx] or 0) > now then
				continue
			end
			local created = buildAutonomousCourier(player, slotIdx)
			if created then
				table.insert(list, created)
			end
		end
	end
end

function DeliveryRunnerService.TryHireCourier(player: Player, bypassGold: boolean?): (boolean, string)
	if not BaseService.GetPlayerBaseSlot(player) then
		return false, "Claim your Restaurant Plaza first!"
	end
	local current = DeliveryRunnerService.GetCourierCount(player)
	local cost = DeliveryRunnerService.GetNextCourierCost(player)
	if not cost then
		return false, string.format("Max Motorbike Couriers hired (%d / %d)!", DeliveryRunnerService.MAX_COURIERS, DeliveryRunnerService.MAX_COURIERS)
	end
	if not bypassGold and not PlayerDataService.SpendCoins(player, cost) then
		return false, string.format("Need %d Gold to hire Motorbike Courier #%d!", cost, current + 1)
	end

	PlayerDataService.SetCourierCount(player, current + 1)
	DeliveryRunnerService.SyncCouriersForPlayer(player)
	return true, string.format("Hired Motorbike Courier #%d! Parked & ready in Bay M%d of your Rear Kitchen Alcove.", current + 1, current + 1)
end

function DeliveryRunnerService.GetActiveRunnerPosition(player: Player): Vector3?
	local s = activeRunners[player]
	if s and s.Model.Parent and s.Humanoid.Health > 0 then
		return s.Root.Position
	end
	local list = supplyCouriers[player]
	if list then
		for _, c in ipairs(list) do
			if c.IsMounted and c.MountedModel.Parent and c.MountedHum.Health > 0 then
				return c.MountedRoot.Position
			elseif not c.IsMounted and c.WalkerModel.Parent and c.WalkerHum.Health > 0 then
				return c.WalkerRoot.Position
			end
		end
	end
	return nil
end

function DeliveryRunnerService.IsActive(player: Player): boolean
	local s = activeRunners[player]
	return s ~= nil and s.Model.Parent ~= nil and s.Humanoid.Health > 0
end

function DeliveryRunnerService.GetCooldownRemaining(player: Player): number
	local last = lastDispatchAt[player] or 0
	return math.max(0, math.ceil((last + COOLDOWN_SECONDS) - os.clock()))
end

-- Manual Central Park Express Dispatch (exits cleanly via Left Moto Gate & Exterior Merge Driveway!)
function DeliveryRunnerService.DispatchRunner(player: Player): (boolean, string)
	local slot = BaseService.GetPlayerBaseSlot(player)
	local base = getBaseModelForPlayer(player)
	if not slot or not base then
		return false, "Claim your Restaurant Plaza first!"
	end
	if DeliveryRunnerService.IsActive(player) then
		return false, "Your Motorbike Express Courier is already en route to Central Park!"
	end
	local cd = DeliveryRunnerService.GetCooldownRemaining(player)
	if cd > 0 then
		return false, string.format("Next Express Dispatch ready in %ds!", cd)
	end

	lastDispatchAt[player] = os.clock()
	local target = CENTRAL_PARK_TARGETS[math.random(1, #CENTRAL_PARK_TARGETS)]
	local exitWps = CourierAlcoveBuilder.GetMotoExitWaypoints(base)
	local spawnPos = if #exitWps >= 1 then exitWps[1] + Vector3.new(0, 3.6, 0) else getFrontGateSpawn(player, 0)

	local teamCol = if SectorConfig.FactionColors[slot]
		then SectorConfig.FactionColors[slot]
		else Color3.fromRGB(168, 138, 76)
	local rig, cratePart = MafiaVisualBuilder.BuildMotorbikeCourierRig("ExpressMoto_" .. tostring(player.UserId), teamCol, 1.0, CFrame.new(spawnPos))
	local hum = Instance.new("Humanoid")
	hum.MaxHealth = RUNNER_MAX_HP
	hum.Health = RUNNER_MAX_HP
	hum.WalkSpeed = DeliveryRunnerService.GetCourierSpeed(player)
	hum.HipHeight = 3.45
	hum.BreakJointsOnDeath = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.Parent = rig.Model
	local lbl = attachCourierBadge(rig.Head, hum, "EXPRESS BIKE -> CENTRAL PARK")
	cratePart.Color = Color3.fromRGB(168, 138, 76)
	cratePart.Transparency = 0

	rig.Model.PrimaryPart = rig.Root
	rig.Model:SetAttribute("OwnerUserId", player.UserId)
	rig.Model:SetAttribute("Faction", BaseService.GetPlayerFactionId(player))
	rig.Model:SetAttribute("BaseSlot", slot)
	CollectionService:AddTag(rig.Model, "PlayerDeliveryRunner")
	CourierAlcoveBuilder.MarkCourierAllowed(rig.Model)
	rig.Model.Parent = runnerFolder or Workspace

	local session: RunnerSession = {
		Owner = player,
		Model = rig.Model,
		Humanoid = hum,
		Root = rig.Root,
		StatusLabel = lbl,
		Target = target,
		ExitWaypoints = exitWps,
		ExitIdx = 1,
		SpottedWarned = false,
	}
	activeRunners[player] = session

	hum.Died:Connect(function()
		if activeRunners[player] == session then
			activeRunners[player] = nil
			sendToast(player, "Rivals ambushed your Motorbike Express Courier! Escort with Bodyguards.")
			MafiaVisualBuilder.PlayDeathSequence(rig.Model, false, nil)
		end
	end)

	return true, string.format("Motorbike Courier dispatched via Left Gate to %s (+%dG on delivery).", target.Name, BASE_PAYOUT_GOLD)
end

-- ============================================================================
-- ROAD-ONLY MOVEMENT & ANTI-STUCK HELPERS (ZERO WALL CLIPPING!)
-- ============================================================================
local function flatDist(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function findThreatNear(pos: Vector3, radius: number): Vector3?
	local closest: Vector3? = nil
	local bestDist = radius
	for _, tagName in ipairs({ "RivalAIUnit", "MafiaUnit" }) do
		for _, unit in ipairs(CollectionService:GetTagged(tagName)) do
			if unit:IsA("Model") then
				local r = unit:FindFirstChild("HumanoidRootPart")
				local h = unit:FindFirstChildOfClass("Humanoid")
				if r and r:IsA("BasePart") and h and h.Health > 0 then
					local d = (r.Position - pos).Magnitude
					if d < bestDist then
						bestDist = d
						closest = r.Position
					end
				end
			end
		end
	end
	return closest
end

-- City road navigation (outside base walls only — never runs inside the restaurant!)
local function driveCityPathTowards(hum: Humanoid, root: BasePart, dest: Vector3): ()
	local pos = root.Position
	if flatDist(pos, dest) <= 6 then
		return
	end
	local path = PathfindingService:CreatePath({ AgentRadius = 3.2, AgentHeight = 6, AgentCanJump = false })
	local ok = pcall(function()
		path:ComputeAsync(pos, dest)
	end)
	if ok and path.Status == Enum.PathStatus.Success then
		local wps = path:GetWaypoints()
		local step = wps[math.min(6, #wps)]
		if step then
			hum:MoveTo(step.Position)
			return
		end
	end
	hum:MoveTo(dest)
end

-- Builds deterministic road-only waypoint chain out of the Base: Bay -> Rear Blvd -> Left Moto Gate -> Exterior Driveway -> Front Merge!
local function buildExitChain(base: Model, bayCF: CFrame): { Vector3 }
	local chain: { Vector3 } = {}
	table.insert(chain, CourierAlcoveBuilder.GetBlvdPointForX(base, bayCF.Position))
	for _, wp in ipairs(CourierAlcoveBuilder.GetMotoExitWaypoints(base)) do
		table.insert(chain, wp)
	end
	return chain
end

-- Reverse road-only chain back into Base: Front Merge -> Exterior Driveway -> Left Moto Gate -> Rear Warehouse Blvd!
local function buildReturnChain(base: Model): { Vector3 }
	local exitWps = CourierAlcoveBuilder.GetMotoExitWaypoints(base)
	local rev: { Vector3 } = {}
	for i = #exitWps, 1, -1 do
		table.insert(rev, exitWps[i])
	end
	return rev
end

-- ============================================================================
-- AUTONOMOUS COURIER STATE MACHINE
-- ============================================================================
local function stepSupplyCourier(c: SupplyCourier, now: number): ()
	if not c.Owner.Parent then
		return
	end
	local base = getBaseModelForPlayer(c.Owner)
	if not base then
		return
	end
	local bayCF = CourierAlcoveBuilder.GetBayCFrame(base, c.SlotIndex)
	if not bayCF then
		return
	end

	-- Keep parked bike anchored neatly to the Wall-Hugging Alcove even if the player just upgraded Restaurant Lv.1 -> Lv.3+!
	if not c.IsMounted and (c.Phase == "IdleChilling" or c.Phase == "WaiterHandoff" or c.Phase == "WalkingToBike" or c.Phase == "WalkingToChill") then
		if c.ParkedBike.PrimaryPart and flatDist(c.ParkedBike.PrimaryPart.Position, bayCF.Position) > 5.0 then
			parkBikeAt(c, bayCF)
		end
	end

	-- ------------------------------------------------------------------------
	-- PHASE 1: IDLE & CHILLING ON COVERED PORCH
	-- ------------------------------------------------------------------------
	if c.Phase == "IdleChilling" then
		setWalkerCarryVisuals(c, nil, 0)
		setCourierStatus(c, string.format("MOTO #%d  |  CHILLING AT PORCH", c.SlotIndex), Color3.fromRGB(224, 198, 134))

		local chillPos, benchSeat = CourierAlcoveBuilder.GetChillTarget(base, c.SlotIndex)
		if chillPos and not c.WalkerHum.Sit then
			if flatDist(c.WalkerRoot.Position, chillPos) > 3.5 then
				c.WalkerHum:MoveTo(chillPos)
			elseif benchSeat and benchSeat.Occupant == nil then
				benchSeat:Sit(c.WalkerHum)
			end
		end

		if now < c.PhaseUntil then
			return
		end

		-- Priority 1: Hot Food Delivery (Waiter walks out Rear Kitchen Door to hand off order!)
		if now >= c.NextFoodOrderAt then
			local cargoSpec = DeliveryRunnerService.GetCargoSpec(c.Owner)
			local stops = pickFoodDeliveryStops(c.Owner, cargoSpec.MaxOrders)
			c.Job = "Food"
			c.FoodStops = stops
			c.FoodStopIdx = 1
			c.SubStep = 0
			c.Phase = "WaiterHandoff"
			c.PhaseUntil = now + 10.0 -- Safety timeout if waiter path gets interrupted
			c.WalkerHum.Sit = false
			c.ActiveWaiter = spawnWaiterForHandoff(c, #stops)
			setCourierStatus(
				c,
				if #stops >= 2
					then string.format("MOTO #%d  |  WAITING FOR DUAL ORDER", c.SlotIndex)
					else string.format("MOTO #%d  |  WAITING FOR WAITER", c.SlotIndex),
				Color3.fromRGB(246, 208, 118)
			)
			return
		end

		-- Priority 2: Warehouse Auto-Restock (ONLY when an unlocked warehouse is below 90%!)
		local needyCat = pickNeedyWarehouseCategory(c.Owner, c.SlotIndex)
		if needyCat then
			c.Job = "Supply"
			c.Category = needyCat
			c.WalkerHum.Sit = false
			c.Phase = "WalkingToBike"
			c.PhaseUntil = now + 8.0
			local spec = WarehouseConfig.Specs[needyCat] or WarehouseConfig.Specs.Fish
			setCourierStatus(c, string.format("MOTO #%d  |  HEADING TO BIKE (%s)", c.SlotIndex, spec.Tag), Color3.fromRGB(142, 212, 162))
			return
		end

	-- ------------------------------------------------------------------------
	-- PHASE 2: WAITER STEPS OUT REAR DOOR -> HANDS OFF 1 OR 2 BAGS TO RIDER!
	-- ------------------------------------------------------------------------
	elseif c.Phase == "WaiterHandoff" then
		c.WalkerHum.Sit = false
		local w = c.ActiveWaiter
		if not w or not w.Model.Parent then
			-- Fallback cleanly to walking to bike with the food bags
			setWalkerCarryVisuals(c, nil, #c.FoodStops)
			c.Phase = "WalkingToBike"
			c.PhaseUntil = now + 8.0
			return
		end

		if c.SubStep == 0 then
			-- Both Waiter (from Kitchen Door) & Rider (from Porch) walk to WaiterHandoffAnchor
			w.Humanoid:MoveTo(w.HandoffPos)
			local meetPos = w.HandoffPos + (c.WalkerRoot.Position - w.HandoffPos).Unit * 3.0
			if flatDist(c.WalkerRoot.Position, w.HandoffPos) > 4.2 then
				c.WalkerHum:MoveTo(meetPos)
			else
				c.WalkerHum:MoveTo(c.WalkerRoot.Position)
			end
			if (flatDist(w.Root.Position, w.HandoffPos) <= 4.0 and flatDist(c.WalkerRoot.Position, w.HandoffPos) <= 5.5) or (now - w.SpawnedAt > 5.0) then
				c.SubStep = 1
				c.PhaseUntil = now + 1.0
				w.Humanoid:MoveTo(w.Root.Position)
				c.WalkerHum:MoveTo(c.WalkerRoot.Position)
				setCourierStatus(
					c,
					if #c.FoodStops >= 2
						then string.format("MOTO #%d  |  TAKING DUAL ORDER!", c.SlotIndex)
						else string.format("MOTO #%d  |  TAKING ORDER", c.SlotIndex),
					Color3.fromRGB(246, 208, 118)
				)
			end
		elseif c.SubStep == 1 then
			-- Handoff complete! Transfer bags from Waiter -> Rider, send Waiter back inside Kitchen Door!
			if now >= c.PhaseUntil then
				w.Bag1.Transparency = 1
				w.Bag2.Transparency = 1
				setWalkerCarryVisuals(c, nil, #c.FoodStops)
				w.Returning = true
				w.Humanoid:MoveTo(w.DoorInsidePos)
				-- Let waiter walk back inside kitchen cleanly & despawn asynchronously
				local wRef = w
				c.ActiveWaiter = nil
				task.delay(2.4, function()
					if wRef.Model.Parent then
						wRef.Model:Destroy()
					end
				end)
				c.Phase = "WalkingToBike"
				c.PhaseUntil = now + 8.0
				setCourierStatus(c, string.format("MOTO #%d  |  LOADING BIKE", c.SlotIndex), Color3.fromRGB(246, 208, 118))
			end
		end

	-- ------------------------------------------------------------------------
	-- PHASE 3: RIDER WALKS TO PARKED BIKE IN BAY -> MOUNTS UP!
	-- ------------------------------------------------------------------------
	elseif c.Phase == "WalkingToBike" then
		c.WalkerHum.Sit = false
		local mountSide = (bayCF * CFrame.new(-2.8, 0, 0)).Position
		c.WalkerHum:MoveTo(mountSide)

		if flatDist(c.WalkerRoot.Position, bayCF.Position) <= 5.5 or now >= c.PhaseUntil then
			setWalkerCarryVisuals(c, nil, 0)
			setCourierMounted(c, true, bayCF)
			if c.Job == "Food" then
				setMountedCargoVisuals(c, nil, #c.FoodStops)
			else
				setMountedCargoVisuals(c, nil, 0)
			end
			c.Waypoints = buildExitChain(base, bayCF)
			c.WaypointIdx = 1
			c.Phase = "RidingOut"
			setCourierStatus(c, string.format("MOTO #%d  |  EXITING VIA LEFT GATE", c.SlotIndex), Color3.fromRGB(162, 208, 246))
		end

	-- ------------------------------------------------------------------------
	-- PHASE 4: ROAD-ONLY EXIT (REAR BLVD -> LEFT MOTO GATE -> EXTERIOR MERGE)
	-- ------------------------------------------------------------------------
	elseif c.Phase == "RidingOut" then
		local wp = c.Waypoints[c.WaypointIdx]
		if not wp then
			if c.Job == "Food" then
				c.Phase = "ToFoodDrop"
			else
				c.Phase = "ToMarket"
			end
			c.StuckTicks = 0
			return
		end
		c.MountedHum:MoveTo(wp)
		if flatDist(c.MountedRoot.Position, wp) <= 10.0 then
			c.WaypointIdx += 1
			c.StuckTicks = 0
		end

	-- ------------------------------------------------------------------------
	-- PHASE 5A: HOT FOOD DELIVERY (SINGLE OR DUAL DELIVERY!)
	-- ------------------------------------------------------------------------
	elseif c.Phase == "ToFoodDrop" then
		local stop = c.FoodStops[c.FoodStopIdx]
		if not stop then
			c.Waypoints = buildReturnChain(base)
			c.WaypointIdx = 1
			c.Phase = "ReturningToBase"
			return
		end
		local label = if #c.FoodStops >= 2
			then string.format("MOTO #%d  |  DUAL DROP (%d/2) -> %s", c.SlotIndex, c.FoodStopIdx, stop.Name)
			else string.format("MOTO #%d  |  DELIVERING -> %s", c.SlotIndex, stop.Name)
		setCourierStatus(c, label, Color3.fromRGB(246, 208, 118))

		if flatDist(c.MountedRoot.Position, stop.Pos) <= 16.0 then
			-- Pull up curbside & dismount on foot to hand off the hot order!
			local curbPos = Vector3.new(c.MountedRoot.Position.X, stop.Pos.Y, c.MountedRoot.Position.Z)
			local curbCF = CFrame.lookAt(curbPos, Vector3.new(stop.Pos.X, curbPos.Y, stop.Pos.Z))
			c.CurbParkCF = curbCF
			setCourierMounted(c, false, curbCF)
			setWalkerCarryVisuals(c, nil, (#c.FoodStops - c.FoodStopIdx) + 1)
			c.SubStep = 0
			c.Phase = "FoodDropDismount"
			c.PhaseUntil = now + 4.5
			setCourierStatus(c, string.format("MOTO #%d  |  DROPPING OFF ORDER", c.SlotIndex), Color3.fromRGB(142, 212, 162))
		else
			driveCityPathTowards(c.MountedHum, c.MountedRoot, stop.Pos)
		end

	elseif c.Phase == "FoodDropDismount" then
		local stop = c.FoodStops[c.FoodStopIdx]
		local curbCF = c.CurbParkCF or CFrame.new(c.WalkerRoot.Position)
		if not stop then
			setCourierMounted(c, true, curbCF)
			c.Waypoints = buildReturnChain(base)
			c.WaypointIdx = 1
			c.Phase = "ReturningToBase"
			return
		end

		if c.SubStep == 0 then
			c.WalkerHum:MoveTo(stop.Pos)
			if flatDist(c.WalkerRoot.Position, stop.Pos) <= 5.5 or now >= c.PhaseUntil then
				-- Pay out hot delivery Gold, EXP & Rep (scaled by Cargo Tip Multiplier!)
				local cargoSpec = DeliveryRunnerService.GetCargoSpec(c.Owner)
				local passMult = MonetizationService.GetPayoutMultiplier(c.Owner)
				local repMult = MonetizationService.GetRepMultiplier(c.Owner)
				local dualExtra = if (#c.FoodStops >= 2 and c.FoodStopIdx == 2) then 1.25 else 1.0
				local gold = math.floor(FOOD_ORDER_GOLD * cargoSpec.TipMult * dualExtra * passMult)
				local rep = math.floor(FOOD_ORDER_REP * repMult)
				PlayerDataService.AddRewards(c.Owner, gold, FOOD_ORDER_EXP, rep)
				TaskService.RecordProgress(c.Owner, "ExpressRun", 1)
				setWalkerCarryVisuals(c, nil, 0)
				setCourierStatus(c, string.format("MOTO #%d  |  DELIVERED +%dG!", c.SlotIndex, gold), Color3.fromRGB(118, 226, 152))
				c.SubStep = 1
				c.PhaseUntil = now + 3.5
			end
		else
			-- Walk back to curbside ParkedBike & mount up!
			c.WalkerHum:MoveTo(curbCF.Position)
			if flatDist(c.WalkerRoot.Position, curbCF.Position) <= 5.5 or now >= c.PhaseUntil then
				setCourierMounted(c, true, curbCF)
				local remainingBags = #c.FoodStops - c.FoodStopIdx
				setMountedCargoVisuals(c, nil, remainingBags)
				if c.FoodStopIdx < #c.FoodStops then
					-- DUAL DELIVERY: Head straight to Customer Drop #2!
					c.FoodStopIdx += 1
					c.Phase = "ToFoodDrop"
				else
					c.Waypoints = buildReturnChain(base)
					c.WaypointIdx = 1
					c.Phase = "ReturningToBase"
					setCourierStatus(c, string.format("MOTO #%d  |  RETURNING TO ALCOVE", c.SlotIndex), Color3.fromRGB(162, 208, 246))
				end
			end
		end

	-- ------------------------------------------------------------------------
	-- PHASE 5B: WAREHOUSE SUPPLY RUN (MARKET -> LEFT MOTO GATE -> WAREHOUSE APRON)
	-- ------------------------------------------------------------------------
	elseif c.Phase == "ToMarket" then
		local spec = WarehouseConfig.Specs[c.Category] or WarehouseConfig.Specs.Fish
		local bayPos = CENTRAL_MARKET_BAYS[c.Category] or CENTRAL_MARKET_BAYS.Fish
		setCourierStatus(c, string.format("MOTO #%d  |  TO MARKET (%s)", c.SlotIndex, spec.Tag), Color3.fromRGB(224, 198, 134))

		if flatDist(c.MountedRoot.Position, bayPos) <= 15.0 then
			c.MountedHum:MoveTo(c.MountedRoot.Position)
			setMountedCargoVisuals(c, spec.AccentColor, 0)
			c.Phase = "MarketLoading"
			c.PhaseUntil = now + 1.6
			setCourierStatus(c, string.format("MOTO #%d  |  LOADING %s CRATES", c.SlotIndex, spec.Tag), Color3.fromRGB(142, 212, 162))
		else
			driveCityPathTowards(c.MountedHum, c.MountedRoot, bayPos)
		end

	elseif c.Phase == "MarketLoading" then
		c.MountedHum:MoveTo(c.MountedRoot.Position)
		if now >= c.PhaseUntil then
			c.Waypoints = buildReturnChain(base)
			c.WaypointIdx = 1
			c.Phase = "ReturningToBase"
			local spec = WarehouseConfig.Specs[c.Category] or WarehouseConfig.Specs.Fish
			setCourierStatus(c, string.format("MOTO #%d  |  %s -> LEFT GATE", c.SlotIndex, spec.Tag), Color3.fromRGB(142, 212, 162))
		end

	-- ------------------------------------------------------------------------
	-- PHASE 6: ROAD-ONLY RETURN (FRONT MERGE -> EXTERIOR DRIVEWAY -> LEFT MOTO GATE)
	-- ------------------------------------------------------------------------
	elseif c.Phase == "ReturningToBase" then
		local wp = c.Waypoints[c.WaypointIdx]
		if not wp then
			if c.Job == "Supply" then
				c.Phase = "ToWarehouseApron"
			else
				c.Waypoints = { CourierAlcoveBuilder.GetBlvdPointForX(base, bayCF.Position), bayCF.Position }
				c.WaypointIdx = 1
				c.Phase = "ReturningToBay"
			end
			c.StuckTicks = 0
			return
		end
		-- Use City Pathfinding only to reach WP_FrontMerge (index 1); then straight paved driveway waypoints!
		if c.WaypointIdx == 1 and flatDist(c.MountedRoot.Position, wp) > 28.0 then
			driveCityPathTowards(c.MountedHum, c.MountedRoot, wp)
		else
			c.MountedHum:MoveTo(wp)
		end
		if flatDist(c.MountedRoot.Position, wp) <= 12.0 then
			c.WaypointIdx += 1
			c.StuckTicks = 0
		end

	-- ------------------------------------------------------------------------
	-- PHASE 7: WAREHOUSE APRON -> DISMOUNT ON FOOT -> CARRY CRATE TO CARGODOOR!
	-- ------------------------------------------------------------------------
	elseif c.Phase == "ToWarehouseApron" then
		local apronCF, _ = getWarehouseApronAndDoor(c.Owner, c.Category)
		local spec = WarehouseConfig.Specs[c.Category] or WarehouseConfig.Specs.Fish
		setCourierStatus(c, string.format("MOTO #%d  |  TO %s WAREHOUSE", c.SlotIndex, spec.Tag), Color3.fromRGB(142, 212, 162))
		c.MountedHum:MoveTo(apronCF.Position)

		if flatDist(c.MountedRoot.Position, apronCF.Position) <= 9.0 then
			c.CurbParkCF = apronCF
			setMountedCargoVisuals(c, nil, 0)
			setCourierMounted(c, false, apronCF)
			setWalkerCarryVisuals(c, spec.AccentColor, 0)
			c.SubStep = 0
			c.Phase = "WarehouseUnload"
			c.PhaseUntil = now + 5.5
			setCourierStatus(c, string.format("MOTO #%d  |  UNLOADING %s", c.SlotIndex, spec.Tag), Color3.fromRGB(142, 212, 162))
		end

	elseif c.Phase == "WarehouseUnload" then
		local apronCF, doorPos = getWarehouseApronAndDoor(c.Owner, c.Category)
		local parkCF = c.CurbParkCF or apronCF
		local spec = WarehouseConfig.Specs[c.Category] or WarehouseConfig.Specs.Fish

		if c.SubStep == 0 then
			c.WalkerHum:MoveTo(doorPos)
			if flatDist(c.WalkerRoot.Position, doorPos) <= 6.5 or now >= c.PhaseUntil then
				local cargoSpec = DeliveryRunnerService.GetCargoSpec(c.Owner)
				local mult = MonetizationService.GetDeliveryMultiplier(c.Owner)
				local totalToAdd = cargoSpec.Crates * mult
				local addedCount = 0
				local ings = spec.Ingredients
				for i = 1, totalToAdd do
					local pickIng = ings[((i - 1) % #ings) + 1]
					if pickIng ~= "golden_tuna" and pickIng ~= "king_crab" then
						if WarehouseService.AddIngredient(c.Owner, pickIng, 1) > 0 then
							addedCount += 1
						end
					end
				end

				setWalkerCarryVisuals(c, nil, 0)
				if addedCount > 0 then
					setCourierStatus(c, string.format("MOTO #%d  |  STORED +%d %s", c.SlotIndex, addedCount, spec.Tag), Color3.fromRGB(118, 226, 152))
					SyndicateContractService.RecordProgress(c.Owner, "StockWarehouse", addedCount)
				else
					PlayerDataService.AddCoins(c.Owner, 65)
					setCourierStatus(c, string.format("MOTO #%d  |  WH FULL (+65G)", c.SlotIndex), Color3.fromRGB(224, 198, 134))
				end
				c.SubStep = 1
				c.PhaseUntil = now + 4.5
			end
		else
			c.WalkerHum:MoveTo(parkCF.Position)
			if flatDist(c.WalkerRoot.Position, parkCF.Position) <= 5.5 or now >= c.PhaseUntil then
				setCourierMounted(c, true, parkCF)
				c.Waypoints = { CourierAlcoveBuilder.GetBlvdPointForX(base, bayCF.Position), bayCF.Position }
				c.WaypointIdx = 1
				c.Phase = "ReturningToBay"
				setCourierStatus(c, string.format("MOTO #%d  |  PARKING AT ALCOVE", c.SlotIndex), Color3.fromRGB(162, 208, 246))
			end
		end

	-- ------------------------------------------------------------------------
	-- PHASE 8: PULL INTO BAY M1..M4 -> PARK BIKE ON KICKSTAND -> WALK TO CHILL PORCH!
	-- ------------------------------------------------------------------------
	elseif c.Phase == "ReturningToBay" then
		local wp = c.Waypoints[c.WaypointIdx]
		if not wp then
			setMountedCargoVisuals(c, nil, 0)
			setCourierMounted(c, false, bayCF)
			c.Job = "None"
			c.Phase = "WalkingToChill"
			c.PhaseUntil = now + 6.0
			setCourierStatus(c, string.format("MOTO #%d  |  HEADING TO PORCH", c.SlotIndex), Color3.fromRGB(224, 198, 134))
			return
		end
		c.MountedHum:MoveTo(wp)
		local tol = if c.WaypointIdx == #c.Waypoints then 6.5 else 9.0
		if flatDist(c.MountedRoot.Position, wp) <= tol then
			c.WaypointIdx += 1
			c.StuckTicks = 0
		end

	elseif c.Phase == "WalkingToChill" then
		local chillPos, benchSeat = CourierAlcoveBuilder.GetChillTarget(base, c.SlotIndex)
		if not chillPos then
			c.Phase = "IdleChilling"
			c.PhaseUntil = now + 3.0
			return
		end
		c.WalkerHum:MoveTo(chillPos)
		if flatDist(c.WalkerRoot.Position, chillPos) <= 4.0 or now >= c.PhaseUntil then
			if benchSeat and benchSeat.Occupant == nil then
				benchSeat:Sit(c.WalkerHum)
			end
			c.Phase = "IdleChilling"
			c.PhaseUntil = now + 4.0
			-- Stagger next autonomous food order nicely so riders spend real time chilling on the porch!
			c.NextFoodOrderAt = now + math.random(18, 28)
			setCourierStatus(c, string.format("MOTO #%d  |  CHILLING AT PORCH", c.SlotIndex), Color3.fromRGB(224, 198, 134))
		end
	end

	-- ------------------------------------------------------------------------
	-- SAFE ROAD-WAYPOINT ANTI-STUCK (NEVER TELEPORTS THROUGH RESTAURANT WALLS!)
	-- ------------------------------------------------------------------------
	if c.IsMounted then
		local pos = c.MountedRoot.Position
		if (pos - c.LastPos).Magnitude < 1.2 then
			c.StuckTicks += 1
			if c.StuckTicks >= 8 then
				c.StuckTicks = 0
				-- Snap cleanly onto the current road waypoint (strictly on paved roads!)
				local snapTarget: Vector3? = nil
				if (c.Phase == "RidingOut" or c.Phase == "ReturningToBase" or c.Phase == "ReturningToBay") and c.Waypoints[c.WaypointIdx] then
					snapTarget = c.Waypoints[c.WaypointIdx]
				elseif c.Phase == "ToWarehouseApron" then
					local apronCF, _ = getWarehouseApronAndDoor(c.Owner, c.Category)
					snapTarget = apronCF.Position
				elseif c.Phase == "ToMarket" then
					local bayPos = CENTRAL_MARKET_BAYS[c.Category] or CENTRAL_MARKET_BAYS.Fish
					local dir = Vector3.new(bayPos.X - pos.X, 0, bayPos.Z - pos.Z)
					if dir.Magnitude > 10 then
						snapTarget = pos + dir.Unit * 18
					end
				elseif c.Phase == "ToFoodDrop" and c.FoodStops[c.FoodStopIdx] then
					local dst = c.FoodStops[c.FoodStopIdx].Pos
					local dir = Vector3.new(dst.X - pos.X, 0, dst.Z - pos.Z)
					if dir.Magnitude > 10 then
						snapTarget = pos + dir.Unit * 18
					end
				end
				if snapTarget then
					c.MountedModel:PivotTo(CFrame.new(snapTarget.X, math.max(4.5, snapTarget.Y + 3.4), snapTarget.Z))
				end
			end
		else
			c.StuckTicks = 0
		end
		c.LastPos = pos
	end
end

-- ============================================================================
-- SERVICE LIFECYCLE
-- ============================================================================
function DeliveryRunnerService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	local existing = Workspace:FindFirstChild("PlayerDeliveryRunners")
	if existing and existing:IsA("Folder") then
		existing:ClearAllChildren()
		runnerFolder = existing
	else
		local f = Instance.new("Folder")
		f.Name = "PlayerDeliveryRunners"
		f.Parent = Workspace
		runnerFolder = f
	end

	local oldStash = ServerStorage:FindFirstChild("CourierRigStash")
	if oldStash and oldStash:IsA("Folder") then
		oldStash:ClearAllChildren()
		stashFolder = oldStash
	else
		local sf = Instance.new("Folder")
		sf.Name = "CourierRigStash"
		sf.Parent = ServerStorage
		stashFolder = sf
	end

	unsubBase = BaseService.OnBaseAssigned(function(player)
		DeliveryRunnerService.SyncCouriersForPlayer(player)
	end)

	playerRemovingConn = Players.PlayerRemoving:Connect(function(player)
		clearRunner(player)
		clearSupplyCouriers(player)
		lastDispatchAt[player] = nil
	end)

	aiThread = task.spawn(function()
		while isRunning do
			task.wait(0.45)
			if not isRunning then
				break
			end
			local now = os.clock()

			-- 1. Step Autonomous Motorbike Alcove Couriers (Waiter Handoff + Dual Food Delivery + Warehouse Supply + Porch Chilling!)
			for _, player in ipairs(Players:GetPlayers()) do
				if DeliveryRunnerService.GetCourierCount(player) > 0 then
					DeliveryRunnerService.SyncCouriersForPlayer(player)
					local list = supplyCouriers[player]
					if list then
						for _, c in ipairs(list) do
							stepSupplyCourier(c, now)
						end
					end
				end
			end

			-- 2. Step Manual Express Central Park Motorbike Dispatches (follows Left Moto Gate exit chain first!)
			for owner, session in pairs(activeRunners) do
				if not owner.Parent or not session.Model.Parent or session.Humanoid.Health <= 0 then
					clearRunner(owner)
					continue
				end

				local pos = session.Root.Position
				if session.ExitIdx <= #session.ExitWaypoints then
					local wp = session.ExitWaypoints[session.ExitIdx]
					session.Humanoid:MoveTo(wp)
					if flatDist(pos, wp) <= 11.0 then
						session.ExitIdx += 1
					end
					continue
				end

				local dest = session.Target.Pos
				if flatDist(pos, dest) <= 14 then
					local passMult = MonetizationService.GetPayoutMultiplier(owner)
					local repMult = MonetizationService.GetRepMultiplier(owner)
					local gold = math.floor(BASE_PAYOUT_GOLD * passMult)
					local rep = math.floor(BASE_PAYOUT_REP * repMult)
					PlayerDataService.AddRewards(owner, gold, BASE_PAYOUT_EXP, rep)
					SyndicateContractService.RecordProgress(owner, "ConvoyOrRunner", 1)
					sendToast(owner, string.format("Motorbike Courier reached %s! +%d Gold & +%d Rep.", session.Target.Name, gold, rep))
					clearRunner(owner)
					continue
				end

				local threatPos = findThreatNear(pos, 42)
				local moveTarget = dest
				if threatPos then
					session.StatusLabel.Text = "EVADING RIVALS ON BIKE"
					session.StatusLabel.TextColor3 = Color3.fromRGB(228, 96, 102)
					if not session.SpottedWarned then
						session.SpottedWarned = true
						sendToast(owner, "Rivals spotted your Motorbike Courier near Central Park!")
					end
					local toGoal = dest - pos
					local away = pos - threatPos
					local evadeDir = Vector3.new(toGoal.X + away.X * 1.4, 0, toGoal.Z + away.Z * 1.4)
					if evadeDir.Magnitude > 0.1 then
						moveTarget = pos + evadeDir.Unit * 32
					end
				else
					session.StatusLabel.Text = "EXPRESS BIKE -> CENTRAL PARK"
					session.StatusLabel.TextColor3 = Color3.fromRGB(142, 212, 162)
				end

				driveCityPathTowards(session.Humanoid, session.Root, moveTarget)
			end
		end
	end)

	print("[Food Empire] DeliveryRunnerService started (Rear Alcove Parking, Waiter Handoff, Dual Delivery & Left Gate Road Pathing active)!")
end

function DeliveryRunnerService.Stop(): ()
	isRunning = false
	if aiThread then
		task.cancel(aiThread)
		aiThread = nil
	end
	if unsubBase then
		unsubBase()
		unsubBase = nil
	end
	if playerRemovingConn then
		playerRemovingConn:Disconnect()
		playerRemovingConn = nil
	end
	for p in pairs(activeRunners) do
		clearRunner(p)
	end
	for p in pairs(supplyCouriers) do
		clearSupplyCouriers(p)
	end
	table.clear(lastDispatchAt)
end

return DeliveryRunnerService
