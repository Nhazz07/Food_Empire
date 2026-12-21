--!strict

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")

local RecipeConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("RecipeConfig")
)
local WarehouseConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("WarehouseConfig")
)
local MonetizationConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("MonetizationConfig")
)
local RestaurantSecurityConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("RestaurantSecurityConfig")
)
local RestaurantExpansionConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("RestaurantExpansionConfig")
)
local MafiaVisualBuilder = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("MafiaVisualBuilder")
)
local BaseService = require("./BaseService")
local RestaurantExpansionBuilder = require("./RestaurantExpansionBuilder")
local WarehouseService = require("./WarehouseService")
local PlayerDataService = require("./PlayerDataService")
local CrewService = require("./CrewService")
local SectorService = require("./SectorService")
local ScooterService = require("./ScooterService")
local MonetizationService = require("./MonetizationService")
local VIPOrderService = require("./VIPOrderService")
local RaiderChefService = require("./RaiderChefService")
local ShipmentService = require("./ShipmentService")
local ExpressDeliveryService = require("./ExpressDeliveryService")
local DeliveryRunnerService = require("./DeliveryRunnerService")
local BodyguardService = require("./BodyguardService")
local BlackMarketService = require("./BlackMarketService")
local DayNightService = require("./DayNightService")
local TurfService = require("./TurfService")
local CentralParkBranchService = require("./CentralParkBranchService")
local SpinEventService = require("./SpinEventService")
local SyndicateContractService = require("./SyndicateContractService")
local CentralEventService = require("./CentralEventService")
local WeatherService = require("./WeatherService")
local MafiaBusinessService = require("./MafiaBusinessService")
local BountyService = require("./BountyService")
local SyndicateRaidService = require("./SyndicateRaidService")
local MafiaRestaurantService = require("./MafiaRestaurantService")
local MercenaryMafiaService = require("./MercenaryMafiaService")
local SyndicateFamilyService = require("./SyndicateFamilyService")
local PrestigeVaultService = require("./PrestigeVaultService")
local CombatLockService = require("./CombatLockService")
local NightMafiaRaidService = require("./NightMafiaRaidService")
local DefenseCompanionService = require("./DefenseCompanionService")
local RetentionService = require("./RetentionService")
local TaskService = require("./TaskService")

local COLLISION_GROUP_PLAYERS = "FoodEmpirePlayers"
local COLLISION_GROUP_NPCS = "FoodEmpireRestaurantNPCs"
local collisionGroupsReady = false

local function ensureRestaurantCollisionGroups(): ()
	if collisionGroupsReady then
		return
	end
	collisionGroupsReady = true
	pcall(function()
		PhysicsService:RegisterCollisionGroup(COLLISION_GROUP_PLAYERS)
	end)
	pcall(function()
		PhysicsService:RegisterCollisionGroup(COLLISION_GROUP_NPCS)
	end)
	pcall(function()
		PhysicsService:CollisionGroupSetCollidable(COLLISION_GROUP_PLAYERS, COLLISION_GROUP_PLAYERS, false)
		PhysicsService:CollisionGroupSetCollidable(COLLISION_GROUP_PLAYERS, COLLISION_GROUP_NPCS, false)
		PhysicsService:CollisionGroupSetCollidable(COLLISION_GROUP_NPCS, COLLISION_GROUP_NPCS, false)
	end)
end

local function assignModelCollisionGroup(model: Instance, groupName: string): ()
	ensureRestaurantCollisionGroups()
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CollisionGroup = groupName
		end
	end
end

type KitchenState = {
	IsCooking: boolean,
	CurrentRecipeId: string?,
	CookEndsAt: number,
	Boosted1: boolean,
	Token1: number,
	IsCooking2: boolean,
	CurrentRecipeId2: string?,
	CookEndsAt2: number,
	Boosted2: boolean,
	Token2: number,
	MasterworkBonusCount: number,
	ReadyDishes: { [string]: number },
}

type WaitingOrder = {
	OrderId: number,
	CustomerName: string,
	DishName: string,
	RecipeId: string?,
	BaseGold: number,
	BaseRep: number,
	IsBeingCooked: boolean,
	Cancelled: boolean?,
	PatienceTotal: number?,
	PatienceExpiresAt: number?,
}

type ReceiptEntry = {
	OrderNo: number,
	CustomerName: string,
	DishName: string,
	GoldEarned: number,
	RepEarned: number,
	ChefName: string,
}

local RestaurantService = {}

local DEFENSE_UPGRADE_COSTS: { [number]: number } = {
	[2] = 2500,
	[3] = 6000,
}

local CUSTOMER_NAMES = { "Alex", "Mia", "Leo", "Chloe", "Kai", "Zoe", "Noah", "Lily", "Sam", "Nora" }
local VIP_CRITIC_NAMES = { "[VIP] Don Vittore", "[CRITIC] M. Laurent", "[VIP] Capo Sterling", "[CRITIC] Chef Vane" }
local SPECIALTY_RECIPE_IDS: { [string]: boolean } = {
	FreshSushi = true,
	SizzlingSteak = true,
	CrabFeast = true,
	EmperorPlatter = true,
	GoldenTunaSashimi = true,
	KingCrabPlatter = true,
}
local STAR_TITLES: { [number]: string } = {
	[1] = "1-STAR STREET DINER",
	[2] = "2-STAR NEIGHBORHOOD BISTRO",
	[3] = "3-STAR SYNDICATE GRILL",
	[4] = "4-STAR GRAND BRASSERIE",
	[5] = "5-STAR IMPERIAL PALACE",
}
local specialtyCookCounts: { [any]: number } = {}
local HOUSE_SPECIALS: { { Name: string, Gold: number, Rep: number, Color: Color3 } } = {
	{ Name = "Crispy Fish Skewers", Gold = 11, Rep = 3, Color = Color3.fromRGB(78, 192, 234) },
	{ Name = "Chef's Island Soup", Gold = 10, Rep = 3, Color = Color3.fromRGB(246, 178, 62) },
	{ Name = "Garlic Shrimp Bowl", Gold = 12, Rep = 4, Color = Color3.fromRGB(244, 118, 86) },
	{ Name = "Golden Fried Rice", Gold = 10, Rep = 3, Color = Color3.fromRGB(238, 198, 72) },
}

local kitchens: { [any]: KitchenState } = {}
local waitingOrders: { [any]: WaitingOrder } = {}
local orderCounters: { [any]: number } = {}
local receiptHistory: { [any]: { ReceiptEntry } } = {}

local function getBaseKey(player: Player): any
	return BaseService.GetPlayerBaseSlot(player) or player
end

local function isCoopDualStoveUnlocked(player: Player): boolean
	local prof = PlayerDataService.GetProfile(player)
	if prof.HasDualStove == true then
		return true
	end
	local slot = BaseService.GetPlayerBaseSlot(player)
	return slot ~= nil and BaseService.GetBasePlayerCount(slot) >= 2
end

local function resolveActiveBaseMember(player: Player, slot: BaseService.BaseSlot?): Player?
	if player.Parent then
		return player
	end
	if slot then
		return BaseService.GetBaseLeadPlayer(slot)
	end
	return nil
end

local function isBaseSessionActive(player: Player, slot: BaseService.BaseSlot?): boolean
	if slot then
		return BaseService.GetBasePlayerCount(slot) > 0
	end
	return player.Parent ~= nil
end

function RestaurantService.GetRestaurantStarInfo(player: Player): { [string]: any }
	local prof = PlayerDataService.GetProfile(player)
	local bKey = getBaseKey(player)
	local served = orderCounters[bKey] or 0
	local specCount = specialtyCookCounts[bKey] or 0
	local stars = 1
	if prof.RestaurantLevel >= 2 or served >= 2 then
		stars += 1
	end
	if CrewService.GetCrewCount(player) >= 1 and CrewService.GetWaiterCount(player) >= 1 then
		stars += 1
	end
	if prof.OwnsCentralParkBranch or prof.HasDualStove or specCount >= 2 or served >= 5 then
		stars += 1
	end
	if prof.RestaurantLevel >= 3 or prof.HasVIPBooths or prof.Reputation >= 200 or specCount >= 4 then
		stars += 1
	end
	stars = math.clamp(stars, 1, 5)
	local vipBoothMult = if prof.HasVIPBooths then 0.20 else 0.0
	local mult = 1.0 + (stars - 1) * 0.125 + vipBoothMult
	return {
		Stars = stars,
		Title = STAR_TITLES[stars] or "1-STAR STREET DINER",
		BonusPct = math.floor((mult - 1.0) * 100 + 0.5),
		Multiplier = mult,
		DishesServed = served,
		SpecialtyCount = specCount,
		HasVIPBooths = prof.HasVIPBooths == true,
		HasDualStove = prof.HasDualStove == true,
	}
end
local customerModels: { [any]: { Model } } = {}
local platterModels: { [any]: { Model } } = {}
local isRunning = false
local customerOrderThread: thread? = nil
local patienceThread: thread? = nil
local nextOrderId = 0
local promptConnections: { RBXScriptConnection } = {}
local playerRemovingConn: RBXScriptConnection? = nil
local unsubBase: (() -> ())? = nil
local unsubBaseReleased: (() -> ())? = nil
local stateEvent: RemoteEvent? = nil
local actionFunc: RemoteFunction? = nil
local unsubProfile: (() -> ())? = nil
local unsubWarehouse: (() -> ())? = nil
local unsubSector: (() -> ())? = nil
local unsubShipments: (() -> ())? = nil
local unsubTurf: (() -> ())? = nil

local CUSTOMER_COLORS: { Color3 } = {
	Color3.fromRGB(72, 168, 238),
	Color3.fromRGB(244, 134, 62),
	Color3.fromRGB(148, 92, 224),
	Color3.fromRGB(68, 192, 118),
	Color3.fromRGB(238, 86, 128),
	Color3.fromRGB(242, 186, 48),
}

local HAIR_COLORS: { Color3 } = {
	Color3.fromRGB(58, 38, 24),
	Color3.fromRGB(186, 134, 58),
	Color3.fromRGB(36, 36, 44),
	Color3.fromRGB(132, 62, 34),
}

type DiningSpot = RestaurantExpansionConfig.ExpansionDiningSpot

-- Single Source of Truth: ALL dining seats (Lv.1 starter through Lv.15 expansion) come from RestaurantExpansionConfig!
local ALL_DINING_SPOTS: { DiningSpot } = RestaurantExpansionConfig.ALL_DINING_SPOTS

local function resolveSpotWorldPositions(spot: DiningSpot, bCF: CFrame, hqCF: CFrame): (Vector3, Vector3, Vector3, Vector3)
	local refCF = if spot.Space == "Base" then bCF else hqCF
	return (refCF * CFrame.new(spot.TableOffset)).Position,
		(refCF * CFrame.new(spot.PlateOffset)).Position,
		(refCF * CFrame.new(spot.SeatOffset)).Position,
		(refCF * CFrame.new(spot.WaiterOffset)).Position
end

local function getMaxCustomersForHQ(player: Player): number
	local prof = PlayerDataService.GetProfile(player)
	local lv = math.clamp(prof.RestaurantLevel or 1, 1, RestaurantExpansionConfig.MAX_PHYSICAL_TIER)
	local hasVip = prof.HasVIPBooths == true
	local slot = BaseService.GetPlayerBaseSlot(player)
	local isCoop = slot ~= nil and BaseService.GetBasePlayerCount(slot) >= 2
	return RestaurantExpansionConfig.GetSeatingCapacity(lv, hasVip, isCoop)
end

type WalkingCustomer = {
	OrderId: number,
	Order: WaitingOrder?,
	Name: string,
	IsVIPPatron: boolean,
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	BubbleText: TextLabel,
	PatienceBarBg: Frame,
	PatienceBarFill: Frame,
	PatienceTimeLabel: TextLabel,
	PatienceTotal: number,
	PatienceStartedAt: number,
	PatienceExpiresAt: number,
	PatienceActive: boolean,
	IsServed: boolean,
	IsExpired: boolean,
	PenaltyApplied: boolean,
	IsBeingCooked: boolean,
	VipTipPaid: boolean,
	Phase: "Approaching" | "Ordering" | "SeatedWaiting" | "Eating" | "Leaving",
	TableIndex: number,
	IsSeated: boolean,
	SitAnimToken: number?,
	TableMeal: Model?,
	EatingFork: Part?,
	SpawnedAt: number,
	PreRaidPose: string?,
	PreRaidText: string?,
}

type WaiterNPC = {
	Name: string,
	RoleTitle: string,
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	BubbleText: TextLabel,
	HomeOffset: Vector3,
	IsBusy: boolean,
	IdleSeq: number,
	CarriedPlate: Model?,
}

type HostStandRecord = {
	Folder: Folder,
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	BubbleText: TextLabel,
	BusyUntil: number,
}

type QueuedCustomer = {
	Name: string,
	IsVIPPatron: boolean,
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	BubbleText: TextLabel,
	PatienceBarBg: Frame,
	PatienceBarFill: Frame,
	PatienceTimeLabel: TextLabel,
	JoinedAt: number,
	SlotIndex: number,
}

local activeWalkingCustomers: { [any]: { WalkingCustomer } } = {}
local activeWaitStaff: { [any]: { WaiterNPC } } = {}
local occupiedSeatsByBase: { [any]: { [number]: WalkingCustomer } } = {}
local hostStandsByBase: { [any]: HostStandRecord } = {}
local queuedCustomersByBase: { [any]: { QueuedCustomer } } = {}
local activeRaidByBase: { [any]: boolean } = {}

local HOST_PODIUM_LOCAL = Vector3.new(-9.5, 0.85, 16.5)
local HOST_STAND_LOCAL = Vector3.new(-9.5, 3.6, 14.3)
local QUEUE_SLOT_LOCALS: { Vector3 } = {
	Vector3.new(-14.6, 3.6, 18.8),
	Vector3.new(-15.3, 3.6, 22.0),
	Vector3.new(-16.0, 3.6, 25.2),
}
local MAX_HOST_QUEUE = #QUEUE_SLOT_LOCALS

local function isBaseUnderRaid(bKey: any): boolean
	return activeRaidByBase[bKey] == true
end

local function makeNpcInvincible(model: Model, hum: Humanoid): ()
	model:SetAttribute("IsFriendlyRestaurantNPC", true)
	hum.MaxHealth = 100000
	hum.Health = 100000
	pcall(function()
		hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	end)
	hum.HealthChanged:Connect(function(newHp: number)
		if model.Parent and newHp < hum.MaxHealth then
			hum.Health = hum.MaxHealth
		end
	end)
end

local function getEffectiveWaiterCount(player: Player): number
	local slot = BaseService.GetPlayerBaseSlot(player)
	if slot then
		return CrewService.GetSlotWaiterCount(slot)
	end
	return CrewService.GetWaiterCount(player)
end

local function getSeatOccupancyMap(bKey: any): { [number]: WalkingCustomer }
	local map = occupiedSeatsByBase[bKey]
	if not map then
		map = {}
		occupiedSeatsByBase[bKey] = map
	end
	return map
end

local function pruneStaleSeatReservations(bKey: any): ()
	local map = occupiedSeatsByBase[bKey]
	if not map then
		return
	end
	for seatIdx, ownerWc in pairs(map) do
		if not ownerWc or not ownerWc.Model or not ownerWc.Model.Parent or ownerWc.Phase == "Leaving" or ownerWc.TableIndex ~= seatIdx then
			map[seatIdx] = nil
		end
	end
end

local function reserveSeat(bKey: any, seatIdx: number, wc: WalkingCustomer): ()
	local map = getSeatOccupancyMap(bKey)
	map[seatIdx] = wc
	wc.TableIndex = seatIdx
end

local function releaseCustomerSeat(bKey: any, wc: WalkingCustomer): ()
	local seatIdx = wc.TableIndex
	if seatIdx and seatIdx > 0 then
		local map = occupiedSeatsByBase[bKey]
		if map and map[seatIdx] == wc then
			map[seatIdx] = nil
		end
	end
	wc.TableIndex = 0
end

local function cleanupCustomerRecord(bKey: any, wc: WalkingCustomer, destroyModel: boolean): ()
	wc.PatienceActive = false
	wc.IsBeingCooked = false
	if wc.Order and not wc.IsServed then
		wc.Order.Cancelled = true
		wc.Order.IsBeingCooked = false
	end
	releaseCustomerSeat(bKey, wc)
	if wc.TableMeal and wc.TableMeal.Parent then
		wc.TableMeal:Destroy()
		wc.TableMeal = nil
	end
	if wc.EatingFork and wc.EatingFork.Parent then
		wc.EatingFork:Destroy()
		wc.EatingFork = nil
	end
	local curList = activeWalkingCustomers[bKey]
	if curList then
		local idx = table.find(curList, wc)
		if idx then
			table.remove(curList, idx)
		end
	end
	if destroyModel and wc.Model and wc.Model.Parent then
		wc.Model:Destroy()
	end
end

local function buildDistinctFoodOnPlate(
	parent: Instance,
	plateCF: CFrame,
	dishHint: string,
	weldTarget: BasePart?
): Model
	local meal = Instance.new("Model")
	meal.Name = "DistinctPlate_" .. dishHint

	local function mPart(
		name: string,
		sz: Vector3,
		rel: CFrame,
		col: Color3,
		mat: Enum.Material?,
		shape: Enum.PartType?,
		transp: number?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = sz
		p.CFrame = plateCF * rel
		p.Color = col
		p.Material = mat or Enum.Material.SmoothPlastic
		if shape then
			p.Shape = shape
		end
		if transp then
			p.Transparency = transp
		end
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		if weldTarget then
			p.Anchored = false
			p.Massless = true
			p.Parent = meal
			local w = Instance.new("WeldConstraint")
			w.Part0 = weldTarget
			w.Part1 = p
			w.Parent = p
		else
			p.Anchored = true
			p.Parent = meal
		end
		return p
	end

	local hint = string.lower(dishHint)
	local isEmperor = string.find(hint, "emperor") ~= nil
	local isBurger = string.find(hint, "burger") ~= nil
	local isSushi = string.find(hint, "sushi") ~= nil or string.find(hint, "sashimi") ~= nil
	local isCrab = string.find(hint, "crab") ~= nil or string.find(hint, "shrimp") ~= nil
	local isSteak = string.find(hint, "steak") ~= nil
	local isSmoothie = string.find(hint, "smoothie") ~= nil
	local isSoupOrRice = string.find(hint, "soup") ~= nil or string.find(hint, "rice") ~= nil
	local isGoldenTuna = string.find(hint, "tuna") ~= nil or string.find(hint, "golden") ~= nil

	-- Base porcelain/gold plate (or deep ceramic bowl for soup/rice)
	local plateCol = if isEmperor then Color3.fromRGB(246, 206, 78) else Color3.fromRGB(252, 252, 255)
	local plateDiam = if isEmperor then 2.4 else 2.05
	local basePlate = mPart(
		"PlateBase",
		Vector3.new(0.2, plateDiam, plateDiam),
		CFrame.new(0, 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)),
		plateCol,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder,
		nil
	)
	mPart(
		"PlateRim",
		Vector3.new(0.12, plateDiam - 0.35, plateDiam - 0.35),
		CFrame.new(0, 0.21, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(240, 240, 244),
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder,
		nil
	)

	if isBurger then
		-- Sculpted gourmet cheeseburger: bottom bun, beef patty, cheddar cheese, lettuce, tomato, sesame top bun + fries!
		mPart("BottomBun", Vector3.new(0.32, 1.32, 1.32), CFrame.new(0, 0.36, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(224, 158, 72), nil, Enum.PartType.Cylinder, nil)
		mPart("BeefPatty", Vector3.new(0.28, 1.38, 1.38), CFrame.new(0, 0.62, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(96, 48, 28), Enum.Material.Slate, Enum.PartType.Cylinder, nil)
		mPart("CheddarCheese", Vector3.new(1.36, 0.12, 1.36), CFrame.new(0, 0.80, 0) * CFrame.Angles(0, math.rad(22), 0), Color3.fromRGB(255, 202, 42), nil, nil, nil)
		mPart("Lettuce", Vector3.new(0.14, 1.46, 1.46), CFrame.new(0, 0.90, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(78, 194, 72), nil, Enum.PartType.Cylinder, nil)
		mPart("Tomato", Vector3.new(0.14, 1.24, 1.24), CFrame.new(0, 1.02, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(228, 52, 44), nil, Enum.PartType.Cylinder, nil)
		mPart("TopBun", Vector3.new(1.34, 0.72, 1.34), CFrame.new(0, 1.22, 0), Color3.fromRGB(232, 166, 74), nil, Enum.PartType.Ball, nil)
		-- Crispy side fries
		for fi = -1, 1 do
			mPart("Fry" .. tostring(fi), Vector3.new(0.14, 0.7, 0.14), CFrame.new(0.68, 0.48, fi * 0.22) * CFrame.Angles(math.rad(14 * fi), 0, math.rad(-25)), Color3.fromRGB(248, 208, 66), nil, nil, nil)
		end
	elseif isSushi then
		-- 3 distinct Maki/Nigiri sushi rolls + pink salmon topping + green wasabi + soy dish!
		local sushiCol = if isGoldenTuna then Color3.fromRGB(255, 212, 62) else Color3.fromRGB(248, 118, 92)
		for i = -1, 1 do
			local xo = i * 0.56
			mPart("SushiNori" .. tostring(i), Vector3.new(0.42, 0.52, 0.52), CFrame.new(xo, 0.42, -0.15) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(22, 34, 24), nil, Enum.PartType.Cylinder, nil)
			mPart("SushiRice" .. tostring(i), Vector3.new(0.46, 0.44, 0.44), CFrame.new(xo, 0.44, -0.15) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(250, 250, 246), nil, Enum.PartType.Cylinder, nil)
			mPart("SushiFish" .. tostring(i), Vector3.new(0.36, 0.18, 0.52), CFrame.new(xo, 0.72, -0.15), sushiCol, if isGoldenTuna then Enum.Material.Neon else Enum.Material.SmoothPlastic, nil, nil)
		end
		mPart("Wasabi", Vector3.new(0.34, 0.28, 0.34), CFrame.new(-0.45, 0.36, 0.5), Color3.fromRGB(122, 208, 72), nil, Enum.PartType.Ball, nil)
		mPart("SoyDish", Vector3.new(0.16, 0.52, 0.52), CFrame.new(0.45, 0.32, 0.5) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(48, 26, 18), nil, Enum.PartType.Cylinder, nil)
	elseif isCrab then
		-- Crimson King Crab shell & splayed legs on crushed ocean ice!
		mPart("IceBed", Vector3.new(0.14, 1.7, 1.7), CFrame.new(0, 0.28, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(186, 232, 255), Enum.Material.Ice, Enum.PartType.Cylinder, 0.25)
		mPart("CrabShell", Vector3.new(1.15, 0.62, 1.05), CFrame.new(0, 0.58, 0), Color3.fromRGB(228, 54, 42), nil, Enum.PartType.Ball, nil)
		for _, side in ipairs({ -1, 1 }) do
			for leg = -1, 1 do
				mPart("CrabLeg", Vector3.new(0.75, 0.16, 0.16), CFrame.new(side * 0.68, 0.42, leg * 0.34) * CFrame.Angles(0, math.rad(leg * 18 * side), math.rad(side * -18)), Color3.fromRGB(238, 72, 52), nil, nil, nil)
			end
			mPart("CrabClaw", Vector3.new(0.38, 0.32, 0.56), CFrame.new(side * 0.42, 0.48, -0.68) * CFrame.Angles(0, math.rad(side * -24), 0), Color3.fromRGB(246, 86, 56), nil, Enum.PartType.Ball, nil)
		end
	elseif isSteak then
		-- Sizzling T-bone steak with char marks, melting golden butter pat, roasted potatoes & green broccoli!
		mPart("SteakSlab", Vector3.new(1.38, 0.36, 0.96), CFrame.new(-0.1, 0.42, -0.1) * CFrame.Angles(0, math.rad(12), 0), Color3.fromRGB(118, 52, 34), Enum.Material.Slate, nil, nil)
		mPart("GrillMark1", Vector3.new(1.1, 0.06, 0.1), CFrame.new(-0.1, 0.62, -0.25) * CFrame.Angles(0, math.rad(12), 0), Color3.fromRGB(48, 22, 14), nil, nil, nil)
		mPart("GrillMark2", Vector3.new(1.1, 0.06, 0.1), CFrame.new(-0.1, 0.62, 0.05) * CFrame.Angles(0, math.rad(12), 0), Color3.fromRGB(48, 22, 14), nil, nil, nil)
		mPart("HerbButter", Vector3.new(0.38, 0.18, 0.38), CFrame.new(-0.1, 0.68, -0.1) * CFrame.Angles(0, math.rad(35), 0), Color3.fromRGB(255, 228, 102), nil, nil, nil)
		mPart("Potato1", Vector3.new(0.46, 0.36, 0.46), CFrame.new(0.55, 0.42, 0.45), Color3.fromRGB(216, 158, 66), nil, Enum.PartType.Ball, nil)
		mPart("Broccoli", Vector3.new(0.48, 0.48, 0.48), CFrame.new(-0.45, 0.46, 0.52), Color3.fromRGB(58, 162, 58), Enum.Material.Grass, Enum.PartType.Ball, nil)
	elseif isSmoothie then
		-- Tall Tropical Mango Smoothie glass with whipped cream, bright straw & orange wheel!
		mPart("SmoothieCup", Vector3.new(1.45, 0.88, 0.88), CFrame.new(0, 0.95, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(255, 192, 42), Enum.Material.Glass, Enum.PartType.Cylinder, 0.12)
		mPart("WhippedTop", Vector3.new(0.84, 0.45, 0.84), CFrame.new(0, 1.72, 0), Color3.fromRGB(255, 250, 238), nil, Enum.PartType.Ball, nil)
		mPart("Straw", Vector3.new(0.11, 0.95, 0.11), CFrame.new(0.18, 2.02, 0) * CFrame.Angles(0, 0, math.rad(-20)), Color3.fromRGB(246, 78, 118), nil, nil, nil)
		mPart("OrangeSlice", Vector3.new(0.12, 0.56, 0.56), CFrame.new(-0.42, 1.65, 0) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(255, 138, 32), nil, Enum.PartType.Cylinder, nil)
	elseif isSoupOrRice then
		-- Deep ceramic ramen/soup/fried-rice bowl with steaming golden contents & chopsticks!
		mPart("SoupBowl", Vector3.new(0.68, 1.55, 1.55), CFrame.new(0, 0.56, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(186, 52, 44), nil, Enum.PartType.Cylinder, nil)
		mPart("BrothTop", Vector3.new(0.16, 1.36, 1.36), CFrame.new(0, 0.88, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(246, 186, 62), nil, Enum.PartType.Cylinder, nil)
		mPart("EggHalf", Vector3.new(0.4, 0.2, 0.34), CFrame.new(-0.28, 0.98, -0.15), Color3.fromRGB(255, 252, 244), nil, Enum.PartType.Ball, nil)
		mPart("Yolk", Vector3.new(0.22, 0.16, 0.22), CFrame.new(-0.28, 1.04, -0.15), Color3.fromRGB(255, 166, 32), nil, Enum.PartType.Ball, nil)
		mPart("Scallion", Vector3.new(0.32, 0.14, 0.32), CFrame.new(0.25, 0.98, 0.2), Color3.fromRGB(72, 198, 72), nil, Enum.PartType.Ball, nil)
		mPart("Chopstick1", Vector3.new(1.75, 0.08, 0.08), CFrame.new(0, 0.98, 0.55) * CFrame.Angles(0, math.rad(14), 0), Color3.fromRGB(188, 136, 76), Enum.Material.Wood, nil, nil)
	elseif isEmperor then
		-- Grand Emperor's Feast Platter: steak + golden tuna + lobster tail + crown garnish!
		mPart("FeastSteak", Vector3.new(0.95, 0.36, 0.72), CFrame.new(-0.48, 0.44, 0), Color3.fromRGB(132, 56, 36), Enum.Material.Slate, nil, nil)
		mPart("FeastLobster", Vector3.new(0.95, 0.4, 0.65), CFrame.new(0.48, 0.46, 0), Color3.fromRGB(242, 68, 52), nil, Enum.PartType.Ball, nil)
		mPart("FeastGoldCrown", Vector3.new(0.46, 0.56, 0.46), CFrame.new(0, 0.76, -0.35), Color3.fromRGB(255, 218, 64), Enum.Material.Neon, Enum.PartType.Ball, nil)
		mPart("FeastGreens", Vector3.new(0.6, 0.28, 0.5), CFrame.new(0, 0.38, 0.55), Color3.fromRGB(68, 188, 76), Enum.Material.Grass, Enum.PartType.Ball, nil)
	else
		-- Grilled Island Fish / Golden Tuna Fillet with tail fin, lemon slice & herbs!
		local fishCol = if isGoldenTuna then Color3.fromRGB(255, 206, 56) else Color3.fromRGB(92, 178, 218)
		local fishMat = if isGoldenTuna then Enum.Material.Neon else Enum.Material.SmoothPlastic
		mPart("FishFillet", Vector3.new(1.45, 0.46, 0.78), CFrame.new(-0.12, 0.46, 0), fishCol, fishMat, Enum.PartType.Ball, nil)
		mPart("FishTail", Vector3.new(0.52, 0.34, 0.68), CFrame.new(0.65, 0.44, 0) * CFrame.Angles(0, math.rad(25), 0), fishCol, fishMat, nil, nil)
		mPart("LemonSlice", Vector3.new(0.14, 0.52, 0.52), CFrame.new(-0.2, 0.7, 0.28) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(255, 232, 58), nil, Enum.PartType.Cylinder, nil)
		mPart("HerbSprig", Vector3.new(0.45, 0.16, 0.38), CFrame.new(0.15, 0.68, -0.25), Color3.fromRGB(64, 186, 68), Enum.Material.Grass, Enum.PartType.Ball, nil)
	end

	-- Subtle savory steam rising off fresh plated dishes when served on a dining table!
	if not weldTarget and not isSmoothie then
		local steam = Instance.new("ParticleEmitter")
		steam.Name = "DishSteam"
		steam.Color = ColorSequence.new(Color3.fromRGB(242, 238, 230))
		steam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.65),
			NumberSequenceKeypoint.new(0.5, 0.78),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		steam.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.28),
			NumberSequenceKeypoint.new(1, 0.85),
		})
		steam.Lifetime = NumberRange.new(1.0, 1.6)
		steam.Rate = 6
		steam.Speed = NumberRange.new(0.8, 1.6)
		steam.SpreadAngle = Vector2.new(14, 14)
		steam.EmissionDirection = Enum.NormalId.Top
		steam.Parent = basePlate
	end

	meal.PrimaryPart = basePlate
	meal.Parent = parent
	return meal
end

local function clearCustomersForKey(bKey: any): ()
	local list = customerModels[bKey]
	if list then
		for _, m in ipairs(list) do
			if m.Parent then
				m:Destroy()
			end
		end
		customerModels[bKey] = nil
	end
	local wList = activeWalkingCustomers[bKey]
	if wList then
		for _, wc in ipairs(wList) do
			wc.PatienceActive = false
			wc.IsExpired = true
			wc.IsBeingCooked = false
			if wc.Order then
				wc.Order.Cancelled = true
				wc.Order.IsBeingCooked = false
			end
			if wc.TableMeal and wc.TableMeal.Parent then
				wc.TableMeal:Destroy()
			end
			if wc.Model.Parent then
				wc.Model:Destroy()
			end
		end
		activeWalkingCustomers[bKey] = nil
	end
	occupiedSeatsByBase[bKey] = nil
	waitingOrders[bKey] = nil
	local staff = activeWaitStaff[bKey]
	if staff then
		for _, w in ipairs(staff) do
			if w.CarriedPlate and w.CarriedPlate.Parent then
				w.CarriedPlate:Destroy()
			end
			if w.Model.Parent then
				w.Model:Destroy()
			end
		end
		activeWaitStaff[bKey] = nil
	end
	local qList = queuedCustomersByBase[bKey]
	if qList then
		for _, q in ipairs(qList) do
			if q.Model.Parent then
				q.Model:Destroy()
			end
		end
		queuedCustomersByBase[bKey] = nil
	end
	local hostRec = hostStandsByBase[bKey]
	if hostRec then
		if hostRec.Folder.Parent then
			hostRec.Folder:Destroy()
		end
		hostStandsByBase[bKey] = nil
	end
	activeRaidByBase[bKey] = nil
end

local function clearCustomers(player: Player): ()
	clearCustomersForKey(getBaseKey(player))
end

local function buildWalkingCustomerModel(
	parent: Instance,
	custName: string,
	spawnPos: Vector3,
	styleIdx: number
): (Model, Humanoid, BasePart, TextLabel, Frame, Frame, TextLabel)
	local rig = MafiaVisualBuilder.BuildCustomerRig("CityCustomer_" .. custName, styleIdx, 1.0, CFrame.new(spawnPos))
	local cust = rig.Model
	local root = rig.Root
	local head = rig.Head

	local bb = Instance.new("BillboardGui")
	bb.Name = "CustomerBubble"
	bb.Size = UDim2.fromOffset(186, 42)
	bb.StudsOffset = Vector3.new(0, 2.35, 0)
	bb.MaxDistance = 48
	bb.Parent = head

	local lbl = Instance.new("TextLabel")
	lbl.Name = "BubbleText"
	lbl.Position = UDim2.fromOffset(0, 0)
	lbl.Size = UDim2.new(1, 0, 0, 24)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
	lbl.BackgroundTransparency = 0.14
	lbl.Font = Enum.Font.GothamBold
	lbl.Text = custName .. "  |  Arriving"
	lbl.TextSize = 10
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.TextColor3 = Color3.fromRGB(232, 228, 218)
	lbl.Parent = bb
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 5)
	c.Parent = lbl
	local st = Instance.new("UIStroke")
	st.Color = Color3.fromRGB(152, 126, 74)
	st.Thickness = 1
	st.Parent = lbl

	-- Overhead Customer Patience Bar (hidden while walking in; activates when seated!)
	local pBg = Instance.new("Frame")
	pBg.Name = "PatienceBarBg"
	pBg.Position = UDim2.new(0.03, 0, 0, 31)
	pBg.Size = UDim2.new(0.94, 0, 0, 15)
	pBg.BackgroundColor3 = Color3.fromRGB(14, 15, 20)
	pBg.BackgroundTransparency = 0.06
	pBg.ClipsDescendants = true
	pBg.Visible = false
	pBg.Parent = bb
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(0, 4)
	pc.Parent = pBg
	local pst = Instance.new("UIStroke")
	pst.Color = Color3.fromRGB(72, 76, 88)
	pst.Thickness = 1
	pst.Parent = pBg

	local pFill = Instance.new("Frame")
	pFill.Name = "Fill"
	pFill.Size = UDim2.fromScale(1, 1)
	pFill.BackgroundColor3 = Color3.fromRGB(56, 158, 102)
	pFill.BorderSizePixel = 0
	pFill.Parent = pBg
	local pfc = Instance.new("UICorner")
	pfc.CornerRadius = UDim.new(0, 3)
	pfc.Parent = pFill

	local pLbl = Instance.new("TextLabel")
	pLbl.Name = "PatienceText"
	pLbl.Size = UDim2.fromScale(1, 1)
	pLbl.BackgroundTransparency = 1
	pLbl.Font = Enum.Font.GothamBlack
	pLbl.Text = "WAIT 18s"
	pLbl.TextSize = 9
	pLbl.TextColor3 = Color3.fromRGB(246, 246, 248)
	pLbl.ZIndex = 3
	pLbl.Parent = pBg

	local hum = Instance.new("Humanoid")
	hum.WalkSpeed = 18 + math.random() * 2.5
	hum.HipHeight = 2.42
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.Parent = cust
	makeNpcInvincible(cust, hum)

	CollectionService:AddTag(cust, "AnimatedCustomerLimbs")
	assignModelCollisionGroup(cust, COLLISION_GROUP_NPCS)
	cust.Parent = parent
	return cust, hum, root, lbl, pBg, pFill, pLbl
end

local function computeOpenChairFlank(seatPos: Vector3, waiterDropPos: Vector3): Vector3
	-- Step cleanly to the open aisle flank beside the chair (zero chair-backrest or table clipping!)
	return Vector3.new(waiterDropPos.X, seatPos.Y + 0.8, seatPos.Z)
end

local function smoothStep01(u: number): number
	local c = math.clamp(u, 0, 1)
	return c * c * (3 - 2 * c)
end

local function setCustomerSeated(
	wc: WalkingCustomer,
	seated: boolean,
	seatWorldPos: Vector3?,
	lookAtWorldPos: Vector3?,
	standUpFlankPos: Vector3?
): ()
	if not wc.Model.Parent or not wc.Root.Parent then
		return
	end
	local token = (wc.SitAnimToken or 0) + 1
	wc.SitAnimToken = token
	wc.IsSeated = seated

	if seated then
		wc.Humanoid.WalkSpeed = 0
		wc.Humanoid.HipHeight = 1.45
		wc.Root.Anchored = true

		if seatWorldPos and lookAtWorldPos then
			local flatLook = Vector3.new(lookAtWorldPos.X, seatWorldPos.Y, lookAtWorldPos.Z)
			local finalCF = CFrame.lookAt(seatWorldPos, flatLook)
			local curCF = wc.Root.CFrame
			local startOffset = curCF.Position - seatWorldPos
			if startOffset.Magnitude > 4.8 then
				startOffset = startOffset.Unit * 4.8
			end
			-- Start standing cleanly at the approach point, then animate smoothly through the 4-phase Sit-Down!
			local startCF = CFrame.new(seatWorldPos + Vector3.new(startOffset.X, 0.36, startOffset.Z)) * curCF.Rotation
			-- Local -Z on finalCF is forward toward the table; +Z is back toward chair backrest!
			local frontStandCF = finalCF * CFrame.new(0, 0.34, -0.35)
			local cushionBackCF = finalCF * CFrame.new(0, -0.05, 0.18)

			wc.Model:SetAttribute("SitAnimStart", workspace:GetServerTimeNow())
			wc.Model:SetAttribute("DiningPose", "SittingDown")
			wc.Root.CFrame = startCF

			task.spawn(function()
				local SIT_DUR = 1.15
				local elapsed = 0
				while elapsed < SIT_DUR do
					local dt = task.wait()
					if not wc.Model.Parent or not wc.Root.Parent or wc.SitAnimToken ~= token or not wc.IsSeated then
						return
					end
					elapsed += dt
					local u = math.clamp(elapsed / SIT_DUR, 0, 1)
					if u < 0.26 then
						-- Phase 1 (0.00 - 0.30s): Step cleanly in front of chair & pivot to face table
						local k = smoothStep01(u / 0.26)
						local stepCF = startCF:Lerp(frontStandCF, k)
						wc.Root.CFrame = stepCF * CFrame.new(0, math.sin(k * math.pi) * 0.06, 0)
					elseif u < 0.59 then
						-- Phase 2 (0.30 - 0.68s): Lower hips back onto chair cushion
						local k = smoothStep01((u - 0.26) / 0.33)
						wc.Root.CFrame = frontStandCF:Lerp(cushionBackCF, k)
					elseif u < 0.80 then
						-- Phase 3 (0.68 - 0.92s): Soft cushion bounce & subtle scoot-in toward table
						local k = smoothStep01((u - 0.59) / 0.21)
						local bounce = math.sin(k * math.pi) * -0.06
						wc.Root.CFrame = cushionBackCF:Lerp(finalCF, k) * CFrame.new(0, bounce, 0)
					else
						-- Phase 4 (0.92 - 1.15s): Hold final seated CFrame while arms lift above table rim
						wc.Root.CFrame = finalCF
					end
				end

				if wc.Model.Parent and wc.Root.Parent and wc.SitAnimToken == token and wc.IsSeated then
					wc.Root.CFrame = finalCF
					if wc.Model:GetAttribute("DiningPose") == "SittingDown" then
						wc.Model:SetAttribute("DiningPose", "SeatedWaiting")
					end
				end
			end)
		else
			wc.Model:SetAttribute("DiningPose", "SeatedWaiting")
		end
	else
		if wc.EatingFork and wc.EatingFork.Parent then
			wc.EatingFork:Destroy()
			wc.EatingFork = nil
		end
		-- Natural 3-phase Stand-Up animation when exiting cleanly to an open chair flank!
		if standUpFlankPos and wc.Root.Anchored then
			local startCF = wc.Root.CFrame
			local leanCF = startCF * CFrame.new(0, -0.04, -0.14)
			local riseCF = startCF * CFrame.new(0, 0.42, -0.36)
			local dir = Vector3.new(standUpFlankPos.X - startCF.Position.X, 0, standUpFlankPos.Z - startCF.Position.Z)
			local safeY = math.max(startCF.Position.Y + 0.55, standUpFlankPos.Y + 0.45)
			local exitPos = Vector3.new(standUpFlankPos.X, safeY, standUpFlankPos.Z)
			local exitCF = if dir.Magnitude > 0.2
				then CFrame.lookAt(exitPos, exitPos + dir.Unit)
				else CFrame.new(exitPos) * startCF.Rotation

			wc.Model:SetAttribute("SitAnimStart", workspace:GetServerTimeNow())
			wc.Model:SetAttribute("DiningPose", "StandingUp")

			local UP_DUR = 0.65
			local elapsed = 0
			while elapsed < UP_DUR do
				local dt = task.wait()
				if not wc.Model.Parent or not wc.Root.Parent or wc.SitAnimToken ~= token then
					return
				end
				elapsed += dt
				local u = math.clamp(elapsed / UP_DUR, 0, 1)
				if u < 0.30 then
					local k = smoothStep01(u / 0.30)
					wc.Root.CFrame = startCF:Lerp(leanCF, k)
				elseif u < 0.72 then
					local k = smoothStep01((u - 0.30) / 0.42)
					wc.Root.CFrame = leanCF:Lerp(riseCF, k)
				else
					local k = smoothStep01((u - 0.72) / 0.28)
					wc.Root.CFrame = riseCF:Lerp(exitCF, k)
				end
			end
			if not wc.Model.Parent or not wc.Root.Parent or wc.SitAnimToken ~= token then
				return
			end
			wc.Root.CFrame = exitCF
		elseif standUpFlankPos then
			local dir = Vector3.new(standUpFlankPos.X - wc.Root.Position.X, 0, standUpFlankPos.Z - wc.Root.Position.Z)
			local safeY = math.max(wc.Root.Position.Y + 0.55, standUpFlankPos.Y + 0.45)
			local exitPos = Vector3.new(standUpFlankPos.X, safeY, standUpFlankPos.Z)
			if dir.Magnitude > 0.2 then
				wc.Root.CFrame = CFrame.lookAt(exitPos, exitPos + dir.Unit)
			else
				wc.Root.CFrame = CFrame.new(exitPos)
			end
		else
			wc.Root.CFrame = wc.Root.CFrame + Vector3.new(0, 0.65, 0)
		end

		wc.Model:SetAttribute("DiningPose", "Standing")
		wc.Humanoid.HipHeight = 2.42
		wc.Humanoid.WalkSpeed = 19
		wc.Root.Anchored = false
	end
end

local function spawnTableGoldPopup(parent: Instance, worldPos: Vector3, totalGold: number, vipTip: number): ()
	if not parent or not parent.Parent then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "TableGoldBurst"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.CFrame = CFrame.new(worldPos + Vector3.new(0, 1.35, 0))
	anchor.Parent = parent

	-- Crisp shimmering gold sparkle burst over the served plate!
	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Color = ColorSequence.new(Color3.fromRGB(255, 224, 96), Color3.fromRGB(255, 174, 42))
	sparkles.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.26), NumberSequenceKeypoint.new(1, 0) })
	sparkles.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	sparkles.Lifetime = NumberRange.new(0.55, 0.95)
	sparkles.Speed = NumberRange.new(4, 9)
	sparkles.SpreadAngle = Vector2.new(65, 65)
	sparkles.LightEmission = 0.85
	sparkles.Rate = 0
	sparkles.Parent = anchor
	sparkles:Emit(14)

	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(148, 28)
	bb.StudsOffset = Vector3.new(0, 0.4, 0)
	bb.MaxDistance = 64
	bb.AlwaysOnTop = false
	bb.Parent = anchor

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = if vipTip > 0
		then string.format("+%dG  (+%d VIP TIP!)", totalGold, vipTip)
		else string.format("+%d GOLD", totalGold)
	lbl.TextSize = 14
	lbl.TextColor3 = Color3.fromRGB(255, 218, 88)
	lbl.TextStrokeColor3 = Color3.fromRGB(24, 18, 10)
	lbl.TextStrokeTransparency = 0.2
	lbl.Parent = bb

	TweenService:Create(
		anchor,
		TweenInfo.new(1.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CFrame = CFrame.new(worldPos + Vector3.new(0, 4.4, 0)) }
	):Play()
	TweenService:Create(
		lbl,
		TweenInfo.new(1.65, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	):Play()
	Debris:AddItem(anchor, 1.8)
end

local function attachEatingFork(wc: WalkingCustomer): ()
	if wc.EatingFork and wc.EatingFork.Parent then
		return
	end
	local rHand = wc.Model:FindFirstChild("RightHand") or wc.Model:FindFirstChild("RightLowerArm")
	if not rHand or not rHand:IsA("BasePart") then
		return
	end
	local fork = Instance.new("Part")
	fork.Name = "DiningFork"
	fork.Size = Vector3.new(0.08, 0.06, 0.72)
	fork.Color = Color3.fromRGB(204, 210, 222)
	fork.Material = Enum.Material.Metal
	fork.CanCollide = false
	fork.CanTouch = false
	fork.CanQuery = false
	fork.Massless = true
	fork.CFrame = rHand.CFrame * CFrame.new(0, -0.02, -0.40)
	fork.Parent = wc.Model
	local w = Instance.new("WeldConstraint")
	w.Part0 = rHand
	w.Part1 = fork
	w.Parent = fork
	wc.EatingFork = fork
end

local function spawnTableCleanSparkle(parent: Instance, worldPos: Vector3): ()
	if not parent or not parent.Parent then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "TableCleanSparkle"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.CFrame = CFrame.new(worldPos + Vector3.new(0, 0.65, 0))
	anchor.Parent = parent

	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Color = ColorSequence.new(Color3.fromRGB(210, 244, 255), Color3.fromRGB(255, 255, 255))
	sparkles.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.22), NumberSequenceKeypoint.new(1, 0) })
	sparkles.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 1) })
	sparkles.Lifetime = NumberRange.new(0.45, 0.80)
	sparkles.Speed = NumberRange.new(2.5, 5.5)
	sparkles.SpreadAngle = Vector2.new(60, 60)
	sparkles.LightEmission = 0.75
	sparkles.Rate = 0
	sparkles.Parent = anchor
	sparkles:Emit(10)
	Debris:AddItem(anchor, 1.1)
end

local function isPathSegmentObstructed(model: Model, fromPos: Vector3, toPos: Vector3): boolean
	-- Only run flat obstacle rays on same-floor segments so stair climbs stay smooth!
	if math.abs(toPos.Y - fromPos.Y) > 4.2 then
		return false
	end
	local flat = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
	local dist = flat.Magnitude
	if dist < 3.4 then
		return false
	end
	local rayOrigin = Vector3.new(fromPos.X, fromPos.Y + 0.55, fromPos.Z)
	local rayVec = flat.Unit * math.max(1.0, dist - 1.8)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model }
	params.CollisionGroup = COLLISION_GROUP_NPCS
	params.IgnoreWater = true
	local hit = Workspace:Raycast(rayOrigin, rayVec, params)
	if hit and hit.Instance and hit.Instance:IsA("BasePart") and hit.Instance.CanCollide then
		return true
	end
	return false
end

local function pickClearTangentStep(model: Model, fromPos: Vector3, toPos: Vector3): Vector3?
	local flat = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
	if flat.Magnitude < 1.0 then
		return nil
	end
	local fwd = flat.Unit
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model }
	params.CollisionGroup = COLLISION_GROUP_NPCS
	params.IgnoreWater = true
	local origin = Vector3.new(fromPos.X, fromPos.Y + 0.55, fromPos.Z)

	local bestPos: Vector3? = nil
	local bestClear = 0
	for _, deg in ipairs({ 48, -48, 76, -76 }) do
		local rad = math.rad(deg)
		local dir = Vector3.new(
			fwd.X * math.cos(rad) - fwd.Z * math.sin(rad),
			0,
			fwd.X * math.sin(rad) + fwd.Z * math.cos(rad)
		)
		local probeDist = 6.2
		local hit = Workspace:Raycast(origin, dir * probeDist, params)
		local clear = if hit then (hit.Position - origin).Magnitude else probeDist
		if clear > bestClear and clear >= 2.6 then
			bestClear = clear
			bestPos = fromPos + dir * math.min(clear - 1.0, 5.2)
		end
	end
	return bestPos
end

local function moveNpcTo(model: Model, hum: Humanoid, root: BasePart, dest: Vector3, timeoutSec: number, arriveDist: number?): boolean
	local started = os.clock()
	local stopRadius = arriveDist or 4.2
	local waypoints: { Vector3 }? = nil
	local wpIndex = 1
	local lastPathAt = -10
	local lastProgressPos = root.Position
	local lastProgressAt = started

	local function tryBuildDetour(nowT: number): ()
		lastPathAt = nowT
		local path = PathfindingService:CreatePath({
			AgentRadius = 1.85,
			AgentHeight = 5.2,
			AgentCanJump = false,
			WaypointSpacing = 4.5,
		})
		local okCompute = pcall(function()
			path:ComputeAsync(root.Position, dest)
		end)
		if okCompute and path.Status == Enum.PathStatus.Success then
			local rawWps = path:GetWaypoints()
			if #rawWps >= 2 then
				local pts: { Vector3 } = {}
				for i = 2, #rawWps do
					table.insert(pts, rawWps[i].Position)
				end
				waypoints = pts
				wpIndex = 1
				return
			end
		end
		-- Tight-interior fallback: probe +/-48..76 deg tangent rays to glide smoothly around furniture!
		local tangent = pickClearTangentStep(model, root.Position, dest)
		if tangent then
			waypoints = { tangent, dest }
			wpIndex = 1
		end
	end

	-- Proactively route around walls, host podiums, velvet ropes & dining tables right from step 1!
	if not root.Anchored and isPathSegmentObstructed(model, root.Position, dest) then
		tryBuildDetour(started)
	end

	while isRunning and model.Parent and hum.Health > 0 do
		if root.Anchored then
			return true
		end
		local nowT = os.clock()
		local deltaXZ = Vector3.new(dest.X - root.Position.X, 0, dest.Z - root.Position.Z).Magnitude
		local deltaY = math.abs(dest.Y - root.Position.Y)
		if deltaXZ <= stopRadius and deltaY <= 5.5 then
			return true
		end

		-- Track progress & trigger obstacle detour if stalled against a corner/table!
		local movedXZ = Vector3.new(root.Position.X - lastProgressPos.X, 0, root.Position.Z - lastProgressPos.Z).Magnitude
		if movedXZ >= 0.55 then
			lastProgressPos = root.Position
			lastProgressAt = nowT
		elseif (nowT - lastProgressAt) >= 0.65 and (nowT - lastPathAt) >= 1.35 and deltaY <= 4.5 then
			tryBuildDetour(nowT)
			lastProgressPos = root.Position
			lastProgressAt = nowT
		end

		local curTarget = dest
		if waypoints and wpIndex <= #waypoints then
			local wpPos = waypoints[wpIndex]
			local wpDist = Vector3.new(wpPos.X - root.Position.X, 0, wpPos.Z - root.Position.Z).Magnitude
			if wpDist <= 2.8 then
				wpIndex += 1
			end
			if wpIndex <= #waypoints then
				curTarget = waypoints[wpIndex]
			else
				waypoints = nil
			end
		end

		hum:MoveTo(curTarget)
		if (nowT - started) >= timeoutSec then
			-- If multi-floor stair climb timed out on the wrong floor, snap cleanly onto the target landing (never trap inside a ceiling!)
			if deltaY > 4.5 or deltaXZ > stopRadius + 6 then
				model:PivotTo(CFrame.new(dest + Vector3.new(0, 1.2, 0)))
			end
			return true
		end
		task.wait(0.12)
	end
	return false
end

local function moveCustomerTo(wc: WalkingCustomer, dest: Vector3, timeoutSec: number): boolean
	return moveNpcTo(wc.Model, wc.Humanoid, wc.Root, dest, timeoutSec, 4.2)
end

local function getBaseGeometry(player: Player): (Model?, BasePart?, Model?)
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then return nil, nil, nil end
	local baseModel = BaseService.GetBaseModel(slot)
	if not baseModel then return nil, nil, nil end
	local bp = baseModel:FindFirstChild("BasePivot") or baseModel.PrimaryPart
	local hq = baseModel:FindFirstChild("RestaurantHQ")
	if not bp or not bp:IsA("BasePart") or not hq or not hq:IsA("Model") or not hq.PrimaryPart then
		return nil, nil, nil
	end
	return baseModel, bp, hq
end

local function buildWaiterModel(
	parent: Instance,
	staffName: string,
	roleTitle: string,
	isFemale: boolean,
	spawnPos: Vector3
): (Model, Humanoid, BasePart, TextLabel)
	local modelName = if isFemale then "RestaurantWaitress" else "RestaurantWaiter"
	local rig = MafiaVisualBuilder.BuildWaiterRig(modelName, isFemale, 1.02, CFrame.new(spawnPos))
	local npc = rig.Model
	local root = rig.Root
	local head = rig.Head

	local bb = Instance.new("BillboardGui")
	bb.Name = "StaffBadge"
	bb.Size = UDim2.fromOffset(172, 26)
	bb.StudsOffset = Vector3.new(0, 2.25, 0)
	bb.MaxDistance = 40
	bb.Parent = head

	local lbl = Instance.new("TextLabel")
	lbl.Name = "BubbleText"
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
	lbl.BackgroundTransparency = 0.14
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = roleTitle .. " " .. staffName .. "  |  READY"
	lbl.TextSize = 9
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.TextColor3 = Color3.fromRGB(224, 198, 128)
	lbl.Parent = bb
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 5)
	c.Parent = lbl
	local st = Instance.new("UIStroke")
	st.Color = Color3.fromRGB(152, 126, 74)
	st.Thickness = 1
	st.Parent = lbl

	local hum = Instance.new("Humanoid")
	hum.WalkSpeed = 32
	hum.HipHeight = 2.45
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.Parent = npc
	makeNpcInvincible(npc, hum)

	CollectionService:AddTag(npc, "AnimatedCustomerLimbs")
	assignModelCollisionGroup(npc, COLLISION_GROUP_NPCS)
	npc.Parent = parent
	return npc, hum, root, lbl
end

local function isWaiterHealthy(w: WaiterNPC): boolean
	if not w or not w.Model or not w.Model.Parent or not w.Root or not w.Root.Parent or not w.Humanoid then
		return false
	end
	if w.Humanoid.Health <= 0 or w.Root.Position.Y < -20 then
		return false
	end
	return true
end

local function spawnWaitStaffForPlayer(player: Player, forceRebuild: boolean?): ()
	local baseModel, _, hq = getBaseGeometry(player)
	if not baseModel or not hq or not hq.PrimaryPart then
		return
	end
	local bKey = getBaseKey(player)
	-- Players start with 0 waiters and must hire them with Gold (shared across co-op base!)
	local hiredCount = getEffectiveWaiterCount(player)
	local waiterTier = CrewService.GetWaiterTier(player)
	local waiterWalkSpd = CrewService.GetWaiterWalkSpeed(player)
	local waiterTierSpec = CrewService.WAITER_TIERS[waiterTier] or CrewService.WAITER_TIERS[1]
	local existing = activeWaitStaff[bKey]

	-- Non-destructive check: keep healthy active waiters undisturbed if count, tier & health match!
	if not forceRebuild and existing and #existing == hiredCount then
		local allHealthy = true
		for _, w in ipairs(existing) do
			if not isWaiterHealthy(w) or w.Model:GetAttribute("WaiterTier") ~= waiterTier then
				allHealthy = false
				break
			end
		end
		if allHealthy then
			return
		end
	end

	if existing then
		for _, w in ipairs(existing) do
			if w.CarriedPlate and w.CarriedPlate.Parent then w.CarriedPlate:Destroy() end
			if w.Model.Parent then w.Model:Destroy() end
		end
	end

	if hiredCount <= 0 then
		activeWaitStaff[bKey] = {}
		return
	end

	local staffDefs = {
		{ Name = "Marco", Title = "WAITER", IsFemale = false, Home = Vector3.new(-5.5, 3.6, -5.0) },
		{ Name = "Sofia", Title = "WAITRESS", IsFemale = true, Home = Vector3.new(5.5, 3.6, -5.0) },
		{ Name = "Luca", Title = "HEAD WAITER", IsFemale = false, Home = Vector3.new(0.0, 3.6, -1.5) },
		{ Name = "Elena", Title = "EXPRESS WAITRESS", IsFemale = true, Home = Vector3.new(-9.0, 3.6, 2.0) },
		{ Name = "Dante", Title = "VIP STEWARD", IsFemale = false, Home = Vector3.new(9.0, 3.6, 2.0) },
	}
	local list: { WaiterNPC } = {}
	for i = 1, math.min(hiredCount, #staffDefs) do
		local def = staffDefs[i]
		local displayRole = if waiterTier >= 2 then ("★ " .. waiterTierSpec.Title) else def.Title
		local worldHome = (hq.PrimaryPart.CFrame * CFrame.new(def.Home)).Position
		local model, hum, root, lbl = buildWaiterModel(baseModel, def.Name, displayRole, def.IsFemale, worldHome)
		hum.WalkSpeed = waiterWalkSpd
		model:SetAttribute("IsWaiterStaff", true)
		model:SetAttribute("WaiterTier", waiterTier)
		model:SetAttribute("WaiterState", "Idle")
		if waiterTier >= 5 then
			lbl.TextColor3 = Color3.fromRGB(255, 224, 96)
			local head = model:FindFirstChild("Head")
			if head and head:IsA("BasePart") then
				local aura = Instance.new("ParticleEmitter")
				aura.Name = "StewardGoldAura"
				aura.Color = ColorSequence.new(Color3.fromRGB(255, 226, 108), Color3.fromRGB(255, 184, 58))
				aura.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.14), NumberSequenceKeypoint.new(1, 0) })
				aura.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
				aura.Lifetime = NumberRange.new(0.7, 1.3)
				aura.Rate = 5
				aura.Speed = NumberRange.new(0.8, 1.8)
				aura.LightEmission = 0.8
				aura.Parent = head
			end
		end
		table.insert(list, {
			Name = def.Name,
			RoleTitle = displayRole,
			Model = model,
			Humanoid = hum,
			Root = root,
			BubbleText = lbl,
			HomeOffset = def.Home,
			IsBusy = false,
			IdleSeq = 0,
			CarriedPlate = nil,
		})
	end
	activeWaitStaff[bKey] = list
end

local function isKitchenBusyForKey(bKey: any): boolean
	local kitchen = kitchens[bKey]
	if kitchen and (kitchen.IsCooking or kitchen.IsCooking2) then
		return true
	end
	local curList = activeWalkingCustomers[bKey]
	if curList then
		for _, wc in ipairs(curList) do
			if wc.Model.Parent and wc.IsBeingCooked and not wc.IsExpired and not wc.IsServed then
				return true
			end
		end
	end
	return false
end

local function syncBaseKitchenBusyAttr(player: Player): ()
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then
		return
	end
	local baseModel = BaseService.GetBaseModel(slot)
	if not baseModel then
		return
	end
	local busy = isKitchenBusyForKey(slot)
	if baseModel:GetAttribute("KitchenBusy") ~= busy then
		baseModel:SetAttribute("KitchenBusy", busy)
		CrewService.RefreshChefStatesForSlot(slot)
	end
end

local function ensureHostStandForPlayer(player: Player): HostStandRecord?
	local baseModel, _, hq = getBaseGeometry(player)
	if not baseModel or not hq or not hq.PrimaryPart then
		return nil
	end
	local bKey = getBaseKey(player)
	local existing = hostStandsByBase[bKey]
	if existing and existing.Folder.Parent and existing.Model.Parent and existing.Root.Parent then
		return existing
	end
	if existing and existing.Folder.Parent then
		existing.Folder:Destroy()
	end

	local hqCF = hq.PrimaryPart.CFrame
	local folder = Instance.new("Folder")
	folder.Name = "HostPodiumAndQueue"
	folder.Parent = hq

	local function makeStaticProp(name: string, size: Vector3, localCF: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?, collide: boolean): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = hqCF * localCF
		p.Color = col
		p.Material = mat
		if shape then
			p.Shape = shape
		end
		p.Anchored = true
		p.CanCollide = collide
		p.CanTouch = false
		p.CanQuery = collide
		p.Parent = folder
		return p
	end

	-- Sleek Dark Mahogany & Brushed Brass Host Podium (zero Neon, placed clear of entrance & tables!)
	local podX, podY, podZ = HOST_PODIUM_LOCAL.X, HOST_PODIUM_LOCAL.Y, HOST_PODIUM_LOCAL.Z
	makeStaticProp("PodiumPlinth", Vector3.new(2.7, 0.28, 1.9), CFrame.new(podX, podY + 0.14, podZ), Color3.fromRGB(38, 28, 22), Enum.Material.Wood, nil, true)
	makeStaticProp("PodiumBody", Vector3.new(2.2, 3.1, 1.5), CFrame.new(podX, podY + 1.80, podZ), Color3.fromRGB(64, 38, 24), Enum.Material.Wood, nil, true)
	makeStaticProp("PodiumTrim", Vector3.new(2.32, 0.14, 1.62), CFrame.new(podX, podY + 3.36, podZ), Color3.fromRGB(196, 162, 76), Enum.Material.Metal, nil, false)
	makeStaticProp("PodiumSlope", Vector3.new(2.35, 0.16, 1.65), CFrame.new(podX, podY + 3.55, podZ) * CFrame.Angles(math.rad(-14), 0, 0), Color3.fromRGB(52, 32, 20), Enum.Material.Wood, nil, false)
	makeStaticProp("GuestBook", Vector3.new(1.15, 0.08, 0.85), CFrame.new(podX, podY + 3.66, podZ) * CFrame.Angles(math.rad(-14), 0, 0), Color3.fromRGB(244, 238, 224), Enum.Material.SmoothPlastic, nil, false)

	-- Brass stanchions & burgundy velvet queue ropes separating entrance & queue lane
	local stanchionZs = { 17.4, 20.9, 24.4 }
	for idx, sz in ipairs(stanchionZs) do
		makeStaticProp("StanchionBase_" .. tostring(idx), Vector3.new(0.18, 0.85, 0.85), CFrame.new(-12.4, podY + 0.09, sz) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(198, 166, 78), Enum.Material.Metal, Enum.PartType.Cylinder, true)
		makeStaticProp("StanchionPost_" .. tostring(idx), Vector3.new(2.65, 0.16, 0.16), CFrame.new(-12.4, podY + 1.42, sz) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(198, 166, 78), Enum.Material.Metal, Enum.PartType.Cylinder, true)
		makeStaticProp("StanchionBall_" .. tostring(idx), Vector3.new(0.30, 0.30, 0.30), CFrame.new(-12.4, podY + 2.82, sz), Color3.fromRGB(214, 180, 88), Enum.Material.Metal, Enum.PartType.Ball, false)
		if idx < #stanchionZs then
			local midZ = (sz + stanchionZs[idx + 1]) * 0.5
			makeStaticProp("VelvetRope_" .. tostring(idx), Vector3.new(3.35, 0.16, 0.16), CFrame.new(-12.4, podY + 2.22, midZ) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(134, 26, 38), Enum.Material.Fabric, Enum.PartType.Cylinder, false)
		end
	end

	-- Animated R15 Maître d' Host standing behind podium facing the front entrance (+Z)
	local hostPos = (hqCF * CFrame.new(HOST_STAND_LOCAL)).Position
	local lookEntrancePos = (hqCF * CFrame.new(HOST_PODIUM_LOCAL.X, HOST_STAND_LOCAL.Y, HOST_PODIUM_LOCAL.Z + 8.0)).Position
	local hostCF = CFrame.lookAt(hostPos, lookEntrancePos)
	local rig = MafiaVisualBuilder.BuildWaiterRig("HostMaitreD", false, 1.04, hostCF)
	local npc = rig.Model
	local root = rig.Root
	local head = rig.Head
	root.Anchored = true
	for _, d in ipairs(npc:GetDescendants()) do
		if d:IsA("BasePart") and d ~= root then
			d.Anchored = false
			d.Massless = true
			d.CanCollide = false
		end
	end

	local bb = Instance.new("BillboardGui")
	bb.Name = "HostBadge"
	bb.Size = UDim2.fromOffset(186, 26)
	bb.StudsOffset = Vector3.new(0, 2.3, 0)
	bb.MaxDistance = 44
	bb.Parent = head

	local lbl = Instance.new("TextLabel")
	lbl.Name = "BubbleText"
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
	lbl.BackgroundTransparency = 0.12
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = "MAÎTRE D'  |  WELCOME!"
	lbl.TextSize = 9
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.TextColor3 = Color3.fromRGB(242, 212, 128)
	lbl.Parent = bb
	Instance.new("UICorner", lbl).CornerRadius = UDim.new(0, 5)
	local st = Instance.new("UIStroke")
	st.Color = Color3.fromRGB(178, 146, 76)
	st.Thickness = 1.1
	st.Parent = lbl

	local hum = Instance.new("Humanoid")
	hum.WalkSpeed = 0
	hum.HipHeight = 2.45
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.Parent = npc
	makeNpcInvincible(npc, hum)

	npc:SetAttribute("IsHostStaff", true)
	npc:SetAttribute("WaiterState", if isBaseUnderRaid(bKey) then "RaidDuck" else "HostStand")
	CollectionService:AddTag(npc, "AnimatedCustomerLimbs")
	assignModelCollisionGroup(npc, COLLISION_GROUP_NPCS)
	npc.Parent = folder

	local rec: HostStandRecord = {
		Folder = folder,
		Model = npc,
		Humanoid = hum,
		Root = root,
		BubbleText = lbl,
		BusyUntil = 0,
	}
	hostStandsByBase[bKey] = rec
	return rec
end

local function scheduleWaiterIdleReturn(waiter: WaiterNPC, bKey: any, hq: Model): ()
	waiter.IdleSeq += 1
	local mySeq = waiter.IdleSeq
	task.delay(2.8, function()
		if not isRunning or waiter.IsBusy or waiter.IdleSeq ~= mySeq or isBaseUnderRaid(bKey) then
			return
		end
		if not waiter.Model.Parent or not hq.Parent or not hq.PrimaryPart then
			return
		end
		local homePos = (hq.PrimaryPart.CFrame * CFrame.new(waiter.HomeOffset)).Position
		local distXZ = Vector3.new(homePos.X - waiter.Root.Position.X, 0, homePos.Z - waiter.Root.Position.Z).Magnitude
		if distXZ > 3.2 then
			moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, homePos, 5, 3.2)
		end
		if waiter.Model.Parent and not waiter.IsBusy and not isBaseUnderRaid(bKey) then
			waiter.Model:SetAttribute("WaiterState", "Idle")
			waiter.BubbleText.Text = waiter.RoleTitle .. " " .. waiter.Name .. "  |  READY"
		end
	end)
end

local function isExpandedSeatZone(zone: string): boolean
	return zone == "EastWing"
		or zone == "WestWing"
		or zone == "SecondFloor"
		or zone == "ThirdFloor"
		or zone == "FourthFloor"
		or zone == "FifthFloor"
end

local function pickAvailableTableIndex(player: Player): number?
	local prof = PlayerDataService.GetProfile(player)
	local hqLevel = math.clamp(prof.RestaurantLevel or 1, 1, RestaurantExpansionConfig.MAX_PHYSICAL_TIER)
	local hasVIP = prof.HasVIPBooths == true
	local bKey = getBaseKey(player)
	pruneStaleSeatReservations(bKey)

	local occMap = getSeatOccupancyMap(bKey)
	local used: { [number]: boolean } = {}
	local indoorActive = 0
	local patioActive = 0
	local expandedActive = 0
	for seatIdx, ownerWc in pairs(occMap) do
		if ownerWc and ownerWc.Model.Parent and ownerWc.Phase ~= "Leaving" then
			used[seatIdx] = true
			local sp = ALL_DINING_SPOTS[seatIdx]
			if sp then
				if sp.Zone == "Patio" then
					patioActive += 1
				elseif isExpandedSeatZone(sp.Zone) then
					expandedActive += 1
				else
					indoorActive += 1
				end
			end
		end
	end

	local unlockedIndices = RestaurantExpansionConfig.GetUnlockedSeatIndices(hqLevel, hasVIP)
	local expandedFree: { number } = {}
	local preferredFree: { number } = {}
	local anyFree: { number } = {}
	local preferPatio = (patioActive <= math.max(2, math.floor((indoorActive + expandedActive) * 0.85)))
	for _, i in ipairs(unlockedIndices) do
		if not used[i] then
			local spot = ALL_DINING_SPOTS[i]
			if spot then
				table.insert(anyFree, i)
				if isExpandedSeatZone(spot.Zone) then
					table.insert(expandedFree, i)
				end
				if (preferPatio and spot.Zone == "Patio") or ((not preferPatio) and spot.Zone ~= "Patio") then
					table.insert(preferredFree, i)
				end
			end
		end
	end

	-- Balance seating smoothly across unlocked indoor, patio & multi-floor expansion seats!
	if preferPatio and #preferredFree > 0 then
		return preferredFree[math.random(1, #preferredFree)]
	end
	if #expandedFree > 0 and expandedActive <= math.max(2, indoorActive) then
		return expandedFree[math.random(1, #expandedFree)]
	end
	if #preferredFree > 0 then
		return preferredFree[math.random(1, #preferredFree)]
	end
	if #anyFree > 0 then
		return anyFree[math.random(1, #anyFree)]
	end
	-- Strictly NEVER reuse seat 1 when all unlocked seats are occupied!
	return nil
end

local spawnSingleCityCustomer: (player: Player, startDistanceZ: number) -> ()
local pickWaiterForPlayer: (player: Player) -> WaiterNPC?
local promoteQueuedCustomer: (player: Player) -> boolean
local tryEnqueueWaitingCustomer: (player: Player, startDistanceZ: number) -> ()

local function sendCustomerToast(player: Player, message: string): ()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
	if not toastEv or not toastEv:IsA("RemoteEvent") then
		return
	end
	local slot = BaseService.GetPlayerBaseSlot(player)
	if slot then
		for _, member in ipairs(BaseService.GetBasePlayers(slot)) do
			toastEv:FireClient(member, message)
		end
	elseif player.Parent then
		toastEv:FireClient(player, message)
	end
end

local function createOrderForGuest(player: Player, custName: string, isVIPPatron: boolean): WaitingOrder
	nextOrderId += 1
	local vipMult = if isVIPPatron then 1.65 else 1.0
	local bestRecipe = RestaurantService.PickBestAvailableRecipe(player)
	if bestRecipe then
		local spec = RecipeConfig.Recipes[bestRecipe]
		return {
			OrderId = nextOrderId,
			CustomerName = custName,
			DishName = if spec then spec.DisplayName else bestRecipe,
			RecipeId = bestRecipe,
			BaseGold = math.floor((if spec then spec.CoinsReward else 40) * vipMult),
			BaseRep = math.floor((if spec then spec.ReputationReward else 10) * vipMult),
			IsBeingCooked = false,
			Cancelled = false,
		}
	end
	local special = HOUSE_SPECIALS[math.random(1, #HOUSE_SPECIALS)]
	return {
		OrderId = nextOrderId,
		CustomerName = custName,
		DishName = special.Name,
		RecipeId = nil,
		BaseGold = math.floor(special.Gold * vipMult),
		BaseRep = math.floor(special.Rep * vipMult),
		IsBeingCooked = false,
		Cancelled = false,
	}
end

local function findMostUrgentWaitingCustomer(player: Player, allowBeingCooked: boolean?): WalkingCustomer?
	local list = activeWalkingCustomers[getBaseKey(player)]
	if not list then
		return nil
	end
	local best: WalkingCustomer? = nil
	local bestExpires = math.huge
	for _, wc in ipairs(list) do
		if wc.Model.Parent
			and wc.Phase == "SeatedWaiting"
			and wc.PatienceActive
			and not wc.IsServed
			and not wc.IsExpired
			and (allowBeingCooked or not wc.IsBeingCooked)
		then
			if wc.PatienceExpiresAt < bestExpires then
				bestExpires = wc.PatienceExpiresAt
				best = wc
			end
		end
	end
	return best
end

local function syncPrimaryWaitingOrder(player: Player): ()
	local bKey = getBaseKey(player)
	local urgent = findMostUrgentWaitingCustomer(player, true)
	if urgent and urgent.Order and not urgent.Order.Cancelled then
		waitingOrders[bKey] = urgent.Order
	else
		waitingOrders[bKey] = nil
	end
end

local function stopCustomerPatience(wc: WalkingCustomer): ()
	wc.PatienceActive = false
	if wc.PatienceBarBg.Parent then
		wc.PatienceBarBg.Visible = false
	end
end

local function pushStateToBase(player: Player): ()
	local slot = BaseService.GetPlayerBaseSlot(player)
	if slot then
		for _, member in ipairs(BaseService.GetBasePlayers(slot)) do
			RestaurantService.PushStateToClient(member)
		end
	elseif player.Parent then
		RestaurantService.PushStateToClient(player)
	end
end

local function startCustomerPatience(player: Player, wc: WalkingCustomer, zoneTag: string): ()
	if wc.IsServed or wc.IsExpired or not wc.Model.Parent then
		return
	end
	local cfg = RestaurantSecurityConfig.CustomerPatience
	local minSec = math.max(5, math.floor(cfg.MinSeconds))
	local maxSec = math.max(minSec, math.floor(cfg.MaxSeconds))
	local dur = math.random(minSec, maxSec)
	local now = os.clock()

	local order = createOrderForGuest(player, wc.Name, wc.IsVIPPatron)
	order.PatienceTotal = dur
	order.PatienceExpiresAt = now + dur

	wc.OrderId = order.OrderId
	wc.Order = order
	wc.PatienceTotal = dur
	wc.PatienceStartedAt = now
	wc.PatienceExpiresAt = now + dur
	wc.PatienceActive = true
	wc.IsBeingCooked = false

	wc.Model:SetAttribute("CustomerOrderId", wc.OrderId)
	wc.Model:SetAttribute("PatienceTotal", dur)
	wc.Model:SetAttribute("PatienceExpiresAt", wc.PatienceExpiresAt)
	wc.Model:SetAttribute("PatienceExpired", false)

	wc.BubbleText.Text = string.format("%s (%s): 1x %s (+%dG)!", wc.Name, zoneTag, order.DishName, math.floor(order.BaseGold or 0))
	wc.PatienceBarBg.Visible = true
	wc.PatienceBarFill.Size = UDim2.fromScale(1, 1)
	wc.PatienceBarFill.BackgroundColor3 = Color3.fromRGB(56, 158, 102)
	wc.PatienceTimeLabel.Text = string.format("WAIT %ds • [E] SERVE", dur)

	-- Direct interactive [E] prompt right on the ordering NPC so players can take & serve their order right at the table!
	local custRoot = wc.Model:FindFirstChild("HumanoidRootPart") or wc.Model.PrimaryPart
	if custRoot and custRoot:IsA("BasePart") then
		local oldP = custRoot:FindFirstChild("DirectCustomerOrderPrompt")
		if oldP then oldP:Destroy() end
		local orderPrompt = Instance.new("ProximityPrompt")
		orderPrompt.Name = "DirectCustomerOrderPrompt"
		orderPrompt.ActionText = "Take Order & Serve " .. order.DishName
		orderPrompt.ObjectText = string.format("%s (%s)", wc.Name, zoneTag)
		orderPrompt.KeyboardKeyCode = Enum.KeyCode.E
		orderPrompt.HoldDuration = 0.25
		orderPrompt.MaxActivationDistance = 12
		orderPrompt.RequiresLineOfSight = false
		orderPrompt.Parent = custRoot

		local baseSlotForNpc = BaseService.GetPlayerBaseSlot(player)
		orderPrompt.Triggered:Connect(function(triggerPlr: Player)
			if wc.IsServed or wc.IsExpired or wc.IsBeingCooked then
				return
			end
			if baseSlotForNpc and BaseService.GetPlayerBaseSlot(triggerPlr) ~= baseSlotForNpc then
				sendCustomerToast(triggerPlr, "This guest is dining at a rival's restaurant!")
				return
			end
			local okServe, msgServe = RestaurantService.ServeWaitingCustomerOrder(triggerPlr, nil, wc)
			if okServe then
				orderPrompt.Enabled = false
			elseif typeof(msgServe) == "string" and msgServe ~= "" then
				sendCustomerToast(triggerPlr, msgServe)
			end
		end)
	end

	-- Living Waiter Order-Taking Visit: if a free Floor-1 waiter is available (and no raid), walk over & jot order!
	local spot = ALL_DINING_SPOTS[wc.TableIndex]
	local bKey = getBaseKey(player)
	if spot and (spot.Floor or 1) == 1 and spot.Zone == "Indoor" and not isBaseUnderRaid(bKey) then
		local freeWaiter = pickWaiterForPlayer(player)
		local _, bp, hq = getBaseGeometry(player)
		if freeWaiter and bp and hq and hq.PrimaryPart then
			local _, _, _, waiterDropPos = resolveSpotWorldPositions(spot, bp.CFrame, hq.PrimaryPart.CFrame)
			freeWaiter.IsBusy = true
			freeWaiter.IdleSeq += 1
			task.spawn(function()
				if freeWaiter.Model.Parent and not isBaseUnderRaid(bKey) then
					freeWaiter.Model:SetAttribute("WaiterState", "WalkingToTable")
					freeWaiter.BubbleText.Text = string.format("%s  |  GREETING %s", freeWaiter.Name, wc.Name)
					moveNpcTo(freeWaiter.Model, freeWaiter.Humanoid, freeWaiter.Root, waiterDropPos, 5, 3.6)
				end
				if freeWaiter.Model.Parent
					and wc.Model.Parent
					and wc.Phase == "SeatedWaiting"
					and not wc.IsServed
					and not wc.IsExpired
					and not isBaseUnderRaid(bKey)
				then
					freeWaiter.Model:SetAttribute("WaiterState", "TakingOrder")
					freeWaiter.BubbleText.Text = string.format("%s  |  NOTING %s'S ORDER", freeWaiter.Name, wc.Name)
					wc.Model:SetAttribute("DiningPose", "Ordering")
					task.wait(1.05)
					if wc.Model.Parent and wc.Phase == "SeatedWaiting" and not wc.IsServed and not wc.IsExpired and not isBaseUnderRaid(bKey) then
						wc.Model:SetAttribute("DiningPose", "SeatedWaiting")
					end
				end
				if freeWaiter.Model.Parent and not isBaseUnderRaid(bKey) then
					freeWaiter.Model:SetAttribute("WaiterState", "Idle")
					freeWaiter.BubbleText.Text = freeWaiter.RoleTitle .. " " .. freeWaiter.Name .. "  |  READY"
				end
				freeWaiter.IsBusy = false
				if hq.Parent then
					scheduleWaiterIdleReturn(freeWaiter, bKey, hq)
				end
			end)
		end
	end

	syncPrimaryWaitingOrder(player)
	pushStateToBase(player)
end

local function getSpiralFloorWaypoints(targetFloor: number, descending: boolean): { Vector3 }
	local wp = RestaurantExpansionConfig.STAIR_WAYPOINTS
	local seq: { Vector3 } = { wp.RearAtriumDoor }
	if targetFloor >= 2 then
		table.insert(seq, wp.BottomLobby)
		table.insert(seq, wp.Stair1FQ1)
		table.insert(seq, wp.MidStairs)
		table.insert(seq, wp.Stair1FQ3)
		table.insert(seq, wp.TopLanding)
	end
	if targetFloor >= 3 then
		table.insert(seq, wp.Stair2FQ1)
		table.insert(seq, wp.Floor2StairMid)
		table.insert(seq, wp.Stair2FQ3)
		table.insert(seq, wp.Floor3TopLanding)
	end
	if targetFloor >= 4 then
		table.insert(seq, wp.Stair3FQ1)
		table.insert(seq, wp.Floor3StairMid)
		table.insert(seq, wp.Stair3FQ3)
		table.insert(seq, wp.Floor4TopLanding)
	end
	if targetFloor >= 5 then
		table.insert(seq, wp.Stair4FQ1)
		table.insert(seq, wp.Floor4StairMid)
		table.insert(seq, wp.Stair4FQ3)
		table.insert(seq, wp.Floor5TopLanding)
	end
	local entry = if targetFloor == 5 then wp.Floor5Entry
		elseif targetFloor == 4 then wp.Floor4Entry
		elseif targetFloor == 3 then wp.Floor3Entry
		else wp.Floor2Entry
	table.insert(seq, entry)
	if descending then
		local rev: { Vector3 } = {}
		for i = #seq, 1, -1 do
			table.insert(rev, seq[i])
		end
		return rev
	end
	return seq
end

local function handleCustomerPatienceExpired(player: Player, wc: WalkingCustomer): ()
	-- Strict atomic guard: never punish twice, never expire an already-served customer
	if wc.IsExpired or wc.IsServed or wc.PenaltyApplied then
		return
	end
	wc.IsExpired = true
	wc.PenaltyApplied = true
	wc.PatienceActive = false
	wc.IsBeingCooked = false
	wc.Phase = "Leaving"

	local slot = BaseService.GetPlayerBaseSlot(player)
	local bKey = slot or player

	if wc.Order then
		wc.Order.Cancelled = true
		wc.Order.IsBeingCooked = false
	end
	syncPrimaryWaitingOrder(player)

	if wc.Model.Parent then
		wc.Model:SetAttribute("PatienceExpired", true)
		wc.Model:SetAttribute("DiningPose", "Unhappy")
		wc.BubbleText.Text = string.format("%s: Waited too long! Leaving!", wc.Name)
		wc.BubbleText.TextColor3 = Color3.fromRGB(238, 108, 114)
		wc.PatienceBarBg.Visible = true
		wc.PatienceBarFill.Size = UDim2.fromScale(0, 1)
		wc.PatienceBarFill.BackgroundColor3 = Color3.fromRGB(196, 46, 56)
		wc.PatienceTimeLabel.Text = "UNHAPPY - NO PAY"
	end

	local cfg = RestaurantSecurityConfig.CustomerPatience
	local lostRep = 0
	if slot then
		for _, member in ipairs(BaseService.GetBasePlayers(slot)) do
			lostRep = math.max(lostRep, PlayerDataService.DeductReputation(member, cfg.ExpiryReputationLoss))
		end
	else
		lostRep = PlayerDataService.DeductReputation(player, cfg.ExpiryReputationLoss)
	end
	if lostRep > 0 then
		sendCustomerToast(player, string.format("%s left unhappy (unserved)! -%d Reputation.", wc.Name, lostRep))
	else
		sendCustomerToast(player, string.format("%s left unhappy (unserved) without paying!", wc.Name))
	end
	pushStateToBase(player)

	task.spawn(function()
		task.wait(cfg.UnhappyPauseSeconds)
		local activePlr = resolveActiveBaseMember(player, slot)
		local baseModel, bp, hq = if activePlr then getBaseGeometry(activePlr) else nil, nil, nil
		if wc.TableMeal and wc.TableMeal.Parent then
			wc.TableMeal:Destroy()
			wc.TableMeal = nil
		end
		if wc.Model.Parent then
			if wc.PatienceBarBg.Parent then
				wc.PatienceBarBg.Visible = false
			end
			if baseModel and bp and hq and hq.PrimaryPart then
				local bCF = bp.CFrame
				local hqCF = hq.PrimaryPart.CFrame
				local spot = ALL_DINING_SPOTS[wc.TableIndex] or ALL_DINING_SPOTS[1]
				local _, _, seatPosExit, waiterDropExit = resolveSpotWorldPositions(spot, bCF, hqCF)
				local flankExitPos = computeOpenChairFlank(seatPosExit, waiterDropExit)
				setCustomerSeated(wc, false, nil, nil, flankExitPos)
				-- Release seat reservation immediately as soon as the customer stands up to leave, & promote velvet-rope queue!
				releaseCustomerSeat(bKey, wc)
				if activePlr then
					promoteQueuedCustomer(activePlr)
				end
				local doorWaypointPos = (hqCF * CFrame.new(0, 3.6, 22.0)).Position
				local wp = RestaurantExpansionConfig.STAIR_WAYPOINTS
				local spotFloor = spot.Floor or 1
				if spotFloor >= 2 or spot.Zone == "SecondFloor" or spot.Zone == "ThirdFloor" or spot.Zone == "FourthFloor" or spot.Zone == "FifthFloor" then
					local fl = math.max(spotFloor, if spot.Zone == "FifthFloor" then 5 elseif spot.Zone == "FourthFloor" then 4 elseif spot.Zone == "ThirdFloor" then 3 else 2)
					for _, pt in ipairs(getSpiralFloorWaypoints(fl, true)) do
						moveCustomerTo(wc, (hqCF * CFrame.new(pt)).Position, 6)
					end
					moveCustomerTo(wc, doorWaypointPos, 7)
				elseif spot.Zone == "EastWing" then
					moveCustomerTo(wc, (hqCF * CFrame.new(wp.EastWingArchway)).Position, 7)
					moveCustomerTo(wc, doorWaypointPos, 7)
				elseif spot.Zone == "WestWing" then
					moveCustomerTo(wc, (hqCF * CFrame.new(wp.WestWingArchway)).Position, 7)
					moveCustomerTo(wc, doorWaypointPos, 7)
				elseif spot.Zone ~= "Patio" then
					moveCustomerTo(wc, doorWaypointPos, 7)
				end
				local frontGateExit = (bCF * CFrame.new(math.random(-6, 6), 3.6, 108.0)).Position
				local cityRoadExit = (bCF * CFrame.new(math.random(-16, 16), 3.6, 225.0)).Position
				moveCustomerTo(wc, frontGateExit, 14)
				moveCustomerTo(wc, cityRoadExit, 16)
			else
				setCustomerSeated(wc, false, nil, nil)
			end
		end
		releaseCustomerSeat(bKey, wc)
		if wc.Model.Parent then
			wc.Model:Destroy()
		end
		local curList = activeWalkingCustomers[bKey]
		if curList then
			local idx = table.find(curList, wc)
			if idx then
				table.remove(curList, idx)
			end
		end
		task.delay(cfg.ReplacementSpawnDelay, function()
			local nextLead = resolveActiveBaseMember(player, slot)
			if isRunning and nextLead and BaseService.GetPlayerBaseSlot(nextLead) then
				spawnSingleCityCustomer(nextLead, 195)
			end
		end)
	end)
end

local function buildSeatedPatienceSnapshot(player: Player): { { [string]: any } }
	local list = activeWalkingCustomers[getBaseKey(player)]
	if not list then
		return {}
	end
	local now = os.clock()
	local result: { { [string]: any } } = {}
	for _, wc in ipairs(list) do
		if wc.Model.Parent
			and wc.Phase == "SeatedWaiting"
			and wc.PatienceActive
			and not wc.IsServed
			and not wc.IsExpired
			and wc.Order
			and not wc.Order.Cancelled
		then
			table.insert(result, {
				OrderId = wc.OrderId,
				CustomerName = wc.Name,
				DishName = wc.Order.DishName,
				IsVIP = wc.IsVIPPatron,
				IsBeingCooked = wc.IsBeingCooked,
				TotalSeconds = wc.PatienceTotal,
				RemainingSeconds = math.max(0, wc.PatienceExpiresAt - now),
			})
		end
	end
	table.sort(result, function(a, b)
		return (a.RemainingSeconds :: number) < (b.RemainingSeconds :: number)
	end)
	return result
end

local function walkCustomerToAssignedSeat(
	player: Player,
	slot: BaseService.BaseSlot?,
	bKey: any,
	wc: WalkingCustomer,
	spot: DiningSpot,
	bCF: CFrame,
	hqCF: CFrame,
	skipEntranceApproach: boolean
): ()
	local function isWalkInvalid(): boolean
		if not wc.Model.Parent or not isBaseSessionActive(player, slot) then
			cleanupCustomerRecord(bKey, wc, true)
			return true
		end
		if wc.IsServed or wc.IsExpired or wc.Phase == "Eating" or wc.Phase == "Leaving" then
			return true
		end
		return false
	end

	local doorPos = (hqCF * CFrame.new(math.random(-3, 3), 3.6, 18.0)).Position
	local tableLookPos, _, seatPos, waiterDropPos = resolveSpotWorldPositions(spot, bCF, hqCF)
	local flankPos = computeOpenChairFlank(seatPos, waiterDropPos)
	local wp = RestaurantExpansionConfig.STAIR_WAYPOINTS

	if spot.Zone == "Patio" then
		wc.BubbleText.Text = wc.Name .. ": Taking an outdoor pavilion table."
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, flankPos, 11, 2.8)
		if isWalkInvalid() then return end
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, seatPos, 5, 2.4)
		if isWalkInvalid() then return end
	elseif spot.Zone == "EastWing" then
		wc.BubbleText.Text = wc.Name .. ": Heading into the East Wing."
		if not skipEntranceApproach then
			moveCustomerTo(wc, doorPos, 7)
			if isWalkInvalid() then return end
		end
		moveCustomerTo(wc, (hqCF * CFrame.new(wp.EastWingArchway)).Position, 7)
		if isWalkInvalid() then return end
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, flankPos, 8, 2.8)
		if isWalkInvalid() then return end
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, seatPos, 5, 2.4)
		if isWalkInvalid() then return end
	elseif spot.Zone == "WestWing" then
		wc.BubbleText.Text = wc.Name .. ": Heading into the West Wing."
		if not skipEntranceApproach then
			moveCustomerTo(wc, doorPos, 7)
			if isWalkInvalid() then return end
		end
		moveCustomerTo(wc, (hqCF * CFrame.new(wp.WestWingArchway)).Position, 7)
		if isWalkInvalid() then return end
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, flankPos, 8, 2.8)
		if isWalkInvalid() then return end
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, seatPos, 5, 2.4)
		if isWalkInvalid() then return end
	elseif (spot.Floor or 1) >= 2 or spot.Zone == "SecondFloor" or spot.Zone == "ThirdFloor" or spot.Zone == "FourthFloor" or spot.Zone == "FifthFloor" then
		local targetFl = math.max(spot.Floor or 1, if spot.Zone == "FifthFloor" then 5 elseif spot.Zone == "FourthFloor" then 4 elseif spot.Zone == "ThirdFloor" then 3 else 2)
		wc.BubbleText.Text = string.format("%s: Taking the spiral staircase to Floor %d!", wc.Name, targetFl)
		if not skipEntranceApproach then
			moveCustomerTo(wc, doorPos, 7)
			if isWalkInvalid() then return end
		end
		for _, pt in ipairs(getSpiralFloorWaypoints(targetFl, false)) do
			moveCustomerTo(wc, (hqCF * CFrame.new(pt)).Position, 6)
			if isWalkInvalid() then return end
		end
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, flankPos, 7, 2.8)
		if isWalkInvalid() then return end
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, seatPos, 5, 2.4)
		if isWalkInvalid() then return end
	else
		wc.BubbleText.Text = wc.Name .. ": Stepping inside for a table."
		if not skipEntranceApproach then
			moveCustomerTo(wc, doorPos, 7)
			if isWalkInvalid() then return end
		end
		local aisleZ = if spot.TableOffset.X > 0 then math.clamp(spot.TableOffset.Z, -18, 12) else math.clamp(spot.TableOffset.Z, -9.5, 12)
		local aislePos = (hqCF * CFrame.new(if spot.TableOffset.X > 0 then 9.5 else -11.0, 3.6, aisleZ)).Position
		moveCustomerTo(wc, aislePos, 7)
		if isWalkInvalid() then return end
		-- Approach open chair flank first so guests NEVER walk straight through a chair back or table!
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, flankPos, 6, 2.8)
		if isWalkInvalid() then return end
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, seatPos, 4, 2.4)
		if isWalkInvalid() then return end
	end

	setCustomerSeated(wc, true, seatPos, tableLookPos)
	wc.Phase = "SeatedWaiting"
	if isBaseUnderRaid(bKey) then
		wc.PreRaidPose = "SeatedWaiting"
		wc.Model:SetAttribute("DiningPose", "RaidDuck")
		wc.BubbleText.Text = wc.Name .. ": DUCK! MAFIA RAID!"
	end
	local zoneTag = if spot.Zone == "Patio"
		then "Patio"
		elseif spot.Zone == "EastWing" then "East Wing"
		elseif spot.Zone == "WestWing" then "West Wing"
		elseif spot.Zone == "SecondFloor" then "2nd Floor"
		elseif spot.Zone == "ThirdFloor" then "3rd Floor"
		elseif spot.Zone == "FourthFloor" then "4th Floor"
		elseif spot.Zone == "FifthFloor" then "5th Floor"
		else "Indoor"
	local activeMember = resolveActiveBaseMember(player, slot)
	if activeMember then
		startCustomerPatience(activeMember, wc, zoneTag)
	end
end

local function refreshVelvetRopeQueuePositions(bKey: any, hq: Model): ()
	if not hq.Parent or not hq.PrimaryPart then
		return
	end
	local qList = queuedCustomersByBase[bKey]
	if not qList then
		return
	end
	local hqCF = hq.PrimaryPart.CFrame
	local podiumLook = (hqCF * CFrame.new(HOST_PODIUM_LOCAL.X, 3.6, HOST_PODIUM_LOCAL.Z)).Position
	for i, q in ipairs(qList) do
		if q.Model.Parent and q.SlotIndex ~= i then
			q.SlotIndex = i
			local slotLocal = QUEUE_SLOT_LOCALS[math.min(i, #QUEUE_SLOT_LOCALS)]
			local dest = (hqCF * CFrame.new(slotLocal)).Position
			task.spawn(function()
				if not q.Model.Parent or isBaseUnderRaid(bKey) then
					return
				end
				q.Model:SetAttribute("DiningPose", "Standing")
				moveNpcTo(q.Model, q.Humanoid, q.Root, dest, 6, 2.2)
				if q.Model.Parent and table.find(qList, q) then
					local curP = q.Root.Position
					local flatLook = Vector3.new(podiumLook.X, curP.Y, podiumLook.Z)
					if (flatLook - curP).Magnitude > 0.3 then
						q.Model:PivotTo(CFrame.lookAt(curP, flatLook))
					end
					q.Model:SetAttribute("DiningPose", if isBaseUnderRaid(bKey) then "RaidDuck" else "QueueWait")
				end
			end)
		end
	end
end

tryEnqueueWaitingCustomer = function(player: Player, startDistanceZ: number): ()
	local baseModel, bp, hq = getBaseGeometry(player)
	if not baseModel or not bp or not hq or not hq.PrimaryPart then
		return
	end
	local slot = BaseService.GetPlayerBaseSlot(player)
	local bKey = slot or player
	if isBaseUnderRaid(bKey) then
		return
	end
	ensureHostStandForPlayer(player)
	local qList = queuedCustomersByBase[bKey]
	if not qList then
		qList = {}
		queuedCustomersByBase[bKey] = qList
	end
	-- Prune any destroyed models first
	for i = #qList, 1, -1 do
		if not qList[i].Model.Parent then
			table.remove(qList, i)
		end
	end
	if #qList >= MAX_HOST_QUEUE then
		return
	end

	local prof = PlayerDataService.GetProfile(player)
	local hqLevel = prof.RestaurantLevel or 1
	local bCF = bp.CFrame
	local hqCF = hq.PrimaryPart.CFrame
	local custName = CUSTOMER_NAMES[math.random(1, #CUSTOMER_NAMES)]
	local vipChance = math.clamp((hqLevel - 2) * 0.08, 0, 0.45)
	local isVIPPatron = (hqLevel >= 3) and (math.random() < vipChance)
	local displayName = if isVIPPatron then ("[VIP] " .. custName) else custName
	local styleIdx = math.random(1, 8)
	local spawnZ = math.clamp(startDistanceZ, 128, 225)
	local spawnPos = (bCF * CFrame.new(math.random(-14, 14), 3.6, spawnZ)).Position
	local frontGatePos = (bCF * CFrame.new(math.random(-6, 6), 3.6, 108.0)).Position

	local custModel, hum, root, bubble, pBg, pFill, pLbl = buildWalkingCustomerModel(baseModel, displayName, spawnPos, styleIdx)
	if isVIPPatron then
		bubble.TextColor3 = Color3.fromRGB(238, 204, 118)
	end
	custModel:SetAttribute("DiningPose", "Standing")
	local slotIdx = #qList + 1
	local qRec: QueuedCustomer = {
		Name = displayName,
		IsVIPPatron = isVIPPatron,
		Model = custModel,
		Humanoid = hum,
		Root = root,
		BubbleText = bubble,
		PatienceBarBg = pBg,
		PatienceBarFill = pFill,
		PatienceTimeLabel = pLbl,
		JoinedAt = os.clock(),
		SlotIndex = slotIdx,
	}
	table.insert(qList, qRec)

	task.spawn(function()
		bubble.Text = displayName .. ": Walking to the host stand..."
		moveNpcTo(custModel, hum, root, frontGatePos, 15, 4.5)
		if not custModel.Parent or not table.find(qList, qRec) then
			return
		end
		local qSlot = math.clamp(qRec.SlotIndex, 1, #QUEUE_SLOT_LOCALS)
		local queuePos = (hqCF * CFrame.new(QUEUE_SLOT_LOCALS[qSlot])).Position
		local podiumLook = (hqCF * CFrame.new(HOST_PODIUM_LOCAL.X, 3.6, HOST_PODIUM_LOCAL.Z)).Position
		moveNpcTo(custModel, hum, root, queuePos, 14, 2.2)
		if not custModel.Parent or not table.find(qList, qRec) then
			return
		end
		local curP = root.Position
		local flatLook = Vector3.new(podiumLook.X, curP.Y, podiumLook.Z)
		if (flatLook - curP).Magnitude > 0.3 then
			custModel:PivotTo(CFrame.lookAt(curP, flatLook))
		end
		if isBaseUnderRaid(bKey) then
			custModel:SetAttribute("DiningPose", "RaidDuck")
			bubble.Text = displayName .. ": GET DOWN! RAID!"
		else
			custModel:SetAttribute("DiningPose", "QueueWait")
			bubble.Text = displayName .. ": Waiting in queue for a table..."
		end
	end)
end

promoteQueuedCustomer = function(player: Player): boolean
	local baseModel, bp, hq = getBaseGeometry(player)
	if not baseModel or not bp or not hq or not hq.PrimaryPart then
		return false
	end
	local slot = BaseService.GetPlayerBaseSlot(player)
	local bKey = slot or player
	if isBaseUnderRaid(bKey) then
		return false
	end
	local qList = queuedCustomersByBase[bKey]
	if not qList or #qList == 0 then
		return false
	end
	local tableIdx = pickAvailableTableIndex(player)
	if not tableIdx then
		return false
	end
	local spot = ALL_DINING_SPOTS[tableIdx]
	if not spot then
		return false
	end

	local list = activeWalkingCustomers[bKey]
	if not list then
		list = {}
		activeWalkingCustomers[bKey] = list
	end
	local activeDiners = 0
	for _, existingWc in ipairs(list) do
		if existingWc.Model.Parent and existingWc.Phase ~= "Leaving" then
			activeDiners += 1
		end
	end
	if activeDiners >= getMaxCustomersForHQ(player) then
		return false
	end

	local q: QueuedCustomer? = nil
	while #qList > 0 do
		local cand = table.remove(qList, 1)
		if cand and cand.Model.Parent then
			q = cand
			break
		end
	end
	if not q then
		return false
	end

	-- Trigger Host Maître d' welcoming sweeping gesture ("RIGHT THIS WAY!")
	local hostRec = ensureHostStandForPlayer(player)
	if hostRec and hostRec.Model.Parent and not isBaseUnderRaid(bKey) then
		hostRec.BusyUntil = os.clock() + 1.65
		hostRec.Model:SetAttribute("WaiterState", "HostGesture")
		hostRec.BubbleText.Text = string.format("MAÎTRE D'  |  RIGHT THIS WAY, %s!", string.upper(q.Name))
		task.delay(1.65, function()
			if hostRec.Model.Parent and os.clock() >= hostRec.BusyUntil - 0.05 and not isBaseUnderRaid(bKey) then
				hostRec.Model:SetAttribute("WaiterState", "HostStand")
				hostRec.BubbleText.Text = "MAÎTRE D'  |  WELCOME!"
			end
		end)
	end

	-- Advance remaining queued guests smoothly forward behind the velvet rope!
	refreshVelvetRopeQueuePositions(bKey, hq)

	-- Promote queued guest into an active seated customer and route them cleanly to their open table!
	local promoted = q :: QueuedCustomer
	promoted.Model:SetAttribute("DiningPose", "Standing")
	promoted.Model:SetAttribute("DiningZone", spot.Zone)
	promoted.Model:SetAttribute("SeatIndex", tableIdx)
	promoted.Model:SetAttribute("SeatMinLevel", spot.MinLevel or 1)
	local wc: WalkingCustomer = {
		OrderId = 0,
		Order = nil,
		Name = promoted.Name,
		IsVIPPatron = promoted.IsVIPPatron,
		Model = promoted.Model,
		Humanoid = promoted.Humanoid,
		Root = promoted.Root,
		BubbleText = promoted.BubbleText,
		PatienceBarBg = promoted.PatienceBarBg,
		PatienceBarFill = promoted.PatienceBarFill,
		PatienceTimeLabel = promoted.PatienceTimeLabel,
		PatienceTotal = 0,
		PatienceStartedAt = 0,
		PatienceExpiresAt = 0,
		PatienceActive = false,
		IsServed = false,
		IsExpired = false,
		PenaltyApplied = false,
		IsBeingCooked = false,
		VipTipPaid = false,
		Phase = "Approaching",
		TableIndex = tableIdx,
		IsSeated = false,
		TableMeal = nil,
		EatingFork = nil,
		SpawnedAt = os.clock(),
		PreRaidPose = nil,
		PreRaidText = nil,
	}
	reserveSeat(bKey, tableIdx, wc)
	table.insert(list, wc)
	promoted.Model.Destroying:Connect(function()
		cleanupCustomerRecord(bKey, wc, false)
	end)

	local bCF = bp.CFrame
	local hqCF = hq.PrimaryPart.CFrame
	task.spawn(function()
		-- Step cleanly past the velvet-rope opening (X = -8.5, Z = 18.0) before entering the dining room!
		local entranceOpen = (hqCF * CFrame.new(-4.5, 3.6, 18.5)).Position
		wc.BubbleText.Text = wc.Name .. ": Thank you! Heading to our table!"
		moveNpcTo(wc.Model, wc.Humanoid, wc.Root, entranceOpen, 6, 3.0)
		walkCustomerToAssignedSeat(player, slot, bKey, wc, spot, bCF, hqCF, true)
	end)
	return true
end

spawnSingleCityCustomer = function(player: Player, startDistanceZ: number): ()
	local baseModel, bp, hq = getBaseGeometry(player)
	if not baseModel or not bp or not hq or not hq.PrimaryPart then
		return
	end

	local slot = BaseService.GetPlayerBaseSlot(player)
	local bKey = slot or player
	if isBaseUnderRaid(bKey) then
		return
	end
	local list = activeWalkingCustomers[bKey]
	if not list then
		list = {}
		activeWalkingCustomers[bKey] = list
	end
	local hqMax = getMaxCustomersForHQ(player)
	local tableIdx = pickAvailableTableIndex(player)
	if #list >= hqMax or not tableIdx then
		-- All unlocked tables are occupied -> queue up to 3 guests cleanly behind the velvet rope!
		tryEnqueueWaitingCustomer(player, startDistanceZ)
		return
	end
	local spot = ALL_DINING_SPOTS[tableIdx]
	if not spot then
		return
	end

	local prof = PlayerDataService.GetProfile(player)
	local hqLevel = prof.RestaurantLevel or 1
	local bCF = bp.CFrame
	local hqCF = hq.PrimaryPart.CFrame
	local custName = CUSTOMER_NAMES[math.random(1, #CUSTOMER_NAMES)]
	local vipChance = math.clamp((hqLevel - 2) * 0.08, 0, 0.45)
	local isVIPPatron = (hqLevel >= 3) and (math.random() < vipChance)
	local displayName = if isVIPPatron then ("[VIP] " .. custName) else custName
	local styleIdx = math.random(1, 8)

	-- Spawn out on the City Boulevard approaching your Castle Base Front Gate!
	local spawnZ = math.clamp(startDistanceZ, 128, 225)
	local spawnPos = (bCF * CFrame.new(math.random(-14, 14), 3.6, spawnZ)).Position
	local frontGatePos = (bCF * CFrame.new(math.random(-6, 6), 3.6, 108.0)).Position
	local restaurantOrderPos = (hqCF * CFrame.new(math.random(-4, 4), 3.6, 26.0)).Position

	local custModel, hum, root, bubble, pBg, pFill, pLbl = buildWalkingCustomerModel(baseModel, displayName, spawnPos, styleIdx)
	if isVIPPatron then
		bubble.TextColor3 = Color3.fromRGB(238, 204, 118)
	end
	custModel:SetAttribute("DiningPose", "Standing")
	custModel:SetAttribute("DiningZone", spot.Zone)
	custModel:SetAttribute("SeatIndex", tableIdx)
	custModel:SetAttribute("SeatMinLevel", spot.MinLevel or 1)
	local wc: WalkingCustomer = {
		OrderId = 0,
		Order = nil,
		Name = displayName,
		IsVIPPatron = isVIPPatron,
		Model = custModel,
		Humanoid = hum,
		Root = root,
		BubbleText = bubble,
		PatienceBarBg = pBg,
		PatienceBarFill = pFill,
		PatienceTimeLabel = pLbl,
		PatienceTotal = 0,
		PatienceStartedAt = 0,
		PatienceExpiresAt = 0,
		PatienceActive = false,
		IsServed = false,
		IsExpired = false,
		PenaltyApplied = false,
		IsBeingCooked = false,
		VipTipPaid = false,
		Phase = "Approaching",
		TableIndex = tableIdx,
		IsSeated = false,
		TableMeal = nil,
		EatingFork = nil,
		SpawnedAt = os.clock(),
		PreRaidPose = nil,
		PreRaidText = nil,
	}
	reserveSeat(bKey, tableIdx, wc)
	table.insert(list, wc)

	-- Guarantee timer, order, seat & list cleanup if customer model is ever destroyed externally!
	custModel.Destroying:Connect(function()
		cleanupCustomerRecord(bKey, wc, false)
	end)

	-- Full Living Journey: Walk in from the City -> Front Gate -> Restaurant Front -> Open-Flank Seat!
	task.spawn(function()
		wc.BubbleText.Text = displayName .. ": Heading from the city to eat!"
		moveCustomerTo(wc, frontGatePos, 15)
		if not wc.Model.Parent or not isBaseSessionActive(player, slot) or wc.IsServed or wc.IsExpired then
			return
		end
		wc.BubbleText.Text = displayName .. ": Ordering food at the restaurant!"
		moveCustomerTo(wc, restaurantOrderPos, 14)
		if not wc.Model.Parent or not isBaseSessionActive(player, slot) or wc.IsServed or wc.IsExpired then
			return
		end
		walkCustomerToAssignedSeat(player, slot, bKey, wc, spot, bCF, hqCF, false)
	end)
end

pickWaiterForPlayer = function(player: Player): WaiterNPC?
	local hiredCount = getEffectiveWaiterCount(player)
	if hiredCount <= 0 then
		return nil
	end
	local bKey = getBaseKey(player)
	if isBaseUnderRaid(bKey) then
		return nil
	end
	spawnWaitStaffForPlayer(player, false)
	local staff = activeWaitStaff[bKey]
	if not staff or #staff == 0 then
		return nil
	end
	for _, w in ipairs(staff) do
		if not w.IsBusy and isWaiterHealthy(w) then
			return w
		end
	end
	-- Strictly NEVER steal an already-busy waiter (prevents MoveTo tug-of-war & destroyed plates!)
	return nil
end

local function dispatchWaiterToClearTable(
	player: Player,
	bKey: any,
	baseModel: Model,
	hq: Model,
	spot: DiningSpot,
	platePos: Vector3,
	waiterDropPos: Vector3,
	dirtyMeal: Model?
): ()
	if not dirtyMeal or not dirtyMeal.Parent then
		return
	end
	-- Always guarantee plate disappears cleanly even if no waiter is free or raid triggers
	local cleared = false
	task.delay(5.5, function()
		if not cleared and dirtyMeal and dirtyMeal.Parent then
			dirtyMeal:Destroy()
		end
	end)

	if isBaseUnderRaid(bKey) or (spot.Floor or 1) ~= 1 or spot.Zone ~= "Indoor" then
		task.delay(0.4, function()
			if not cleared and dirtyMeal and dirtyMeal.Parent then
				cleared = true
				dirtyMeal:Destroy()
			end
		end)
		return
	end

	local waiter = pickWaiterForPlayer(player)
	if not waiter or not waiter.Model.Parent then
		task.delay(1.2, function()
			if not cleared and dirtyMeal and dirtyMeal.Parent then
				cleared = true
				dirtyMeal:Destroy()
			end
		end)
		return
	end

	waiter.IsBusy = true
	waiter.IdleSeq += 1
	task.spawn(function()
		if waiter.Model.Parent and not isBaseUnderRaid(bKey) then
			waiter.Model:SetAttribute("WaiterState", "WalkingToTable")
			waiter.BubbleText.Text = string.format("%s  |  CLEARING TABLE", waiter.Name)
			moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, waiterDropPos, 5, 3.6)
		end
		if dirtyMeal and dirtyMeal.Parent then
			cleared = true
			dirtyMeal:Destroy()
		end
		if waiter.Model.Parent and not isBaseUnderRaid(bKey) then
			waiter.Model:SetAttribute("WaiterState", "WipingTable")
			waiter.BubbleText.Text = string.format("%s  |  WIPING TABLE", waiter.Name)
			spawnTableCleanSparkle(baseModel, platePos)
			task.wait(0.85)
		end
		if waiter.Model.Parent and not isBaseUnderRaid(bKey) then
			waiter.Model:SetAttribute("WaiterState", "Idle")
			waiter.BubbleText.Text = waiter.RoleTitle .. " " .. waiter.Name .. "  |  READY"
		end
		waiter.IsBusy = false
		if hq.Parent then
			scheduleWaiterIdleReturn(waiter, bKey, hq)
		end
	end)
end

local function dispatchCustomerToEatAndLeave(
	player: Player,
	earnedGold: number,
	dishHint: string?,
	dishDisplayName: string?,
	specificCustomer: WalkingCustomer?
): boolean
	local slot = BaseService.GetPlayerBaseSlot(player)
	local bKey = slot or player
	local list = activeWalkingCustomers[bKey]
	if not list or #list == 0 then
		return false
	end

	-- Strict safety: never serve an expired, leaving, eating, or already-served customer!
	local target: WalkingCustomer? = nil
	if specificCustomer then
		if specificCustomer.Model.Parent
			and not specificCustomer.IsExpired
			and not specificCustomer.IsServed
			and specificCustomer.Phase ~= "Leaving"
			and specificCustomer.Phase ~= "Eating"
		then
			target = specificCustomer
		else
			return false
		end
	else
		-- Prefer the most urgent SeatedWaiting guest first!
		target = findMostUrgentWaitingCustomer(player, true)
		if not target then
			for _, wc in ipairs(list) do
				if wc.Model.Parent
					and not wc.IsExpired
					and not wc.IsServed
					and (wc.Phase == "Ordering" or wc.Phase == "Approaching")
				then
					target = wc
					break
				end
			end
		end
	end
	if not target then
		return false
	end

	local servedCust = target
	local resolvedHint = dishHint or dishDisplayName or "GrilledFish"
	local resolvedLabel = dishDisplayName or resolvedHint
	servedCust.IsServed = true
	servedCust.IsBeingCooked = false
	servedCust.Phase = "Eating"
	stopCustomerPatience(servedCust)
	if servedCust.Order then
		servedCust.Order.IsBeingCooked = false
	end
	syncPrimaryWaitingOrder(player)

	local baseModel, bp, hq = getBaseGeometry(player)
	if not baseModel or not bp or not hq or not hq.PrimaryPart then
		return false
	end

	local bCF = bp.CFrame
	local hqCF = hq.PrimaryPart.CFrame
	local spot = ALL_DINING_SPOTS[servedCust.TableIndex] or ALL_DINING_SPOTS[1]
	local tablePos, platePos, seatPos, waiterDropPos = resolveSpotWorldPositions(spot, bCF, hqCF)
	local kitchenPickupPos = (hqCF * CFrame.new(-14.2, 3.6, -11.2)).Position
	local doorWaypointPos = (hqCF * CFrame.new(0, 3.6, 22.0)).Position

	-- VIP patron bonus tip (strictly paid at most once per customer, shared with co-op teammate!)
	local vipBonusGold = 0
	if servedCust.IsVIPPatron and not servedCust.VipTipPaid then
		servedCust.VipTipPaid = true
		vipBonusGold = math.max(12, math.floor(earnedGold * 0.35))
		PlayerDataService.AddCoins(player, vipBonusGold)
		for _, mate in ipairs(BaseService.GetTeammates(player)) do
			local mateTip = math.max(8, math.floor(vipBonusGold * 0.85))
			PlayerDataService.AddCoins(mate, mateTip)
		end
	end
	local totalDisplayedGold = earnedGold + vipBonusGold

	-- Step 1: Ensure customer walks directly to their indoor dining table and sits down!
	local customerSeatedReady = false
	task.spawn(function()
		if not servedCust.IsSeated and servedCust.Model.Parent then
			servedCust.BubbleText.Text = string.format("%s: Ordered %s! Taking a seat!", servedCust.Name, resolvedLabel)
			moveCustomerTo(servedCust, seatPos, 9)
			if servedCust.Model.Parent then
				setCustomerSeated(servedCust, true, seatPos, tablePos)
			end
		end
		if servedCust.Model.Parent then
			servedCust.BubbleText.Text = string.format("%s: Waiting at table for %s...", servedCust.Name, resolvedLabel)
		end
		customerSeatedReady = true
	end)

	-- Step 2: Dedicated Hired Waiter walks to Kitchen Pass -> picks up real 3D plated dish on silver tray -> delivers DIRECTLY to customer's table!
	local waiter = pickWaiterForPlayer(player)
	task.spawn(function()
		if waiter and waiter.Model.Parent then
			waiter.IsBusy = true
			waiter.Model:SetAttribute("WaiterState", "WalkingToKitchen")
			waiter.BubbleText.Text = string.format("WAITER %s  |  PICKING UP %s", waiter.Name, string.upper(resolvedLabel))
			moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, kitchenPickupPos, 7, 3.8)

			-- Attach the distinct 3D plated dish right onto the Waiter's RightHand silver serving tray!
			if waiter.Model.Parent then
				if waiter.CarriedPlate and waiter.CarriedPlate.Parent then
					waiter.CarriedPlate:Destroy()
				end
				local trayBase = waiter.Model:FindFirstChild("RightHand") or waiter.Root
				if trayBase and trayBase:IsA("BasePart") then
					local trayCF = if trayBase == waiter.Root
						then waiter.Root.CFrame * CFrame.new(0, 0.38, -1.68)
						else trayBase.CFrame * CFrame.new(0, 0.32, -0.68)
					waiter.CarriedPlate = buildDistinctFoodOnPlate(waiter.Model, trayCF, resolvedHint, trayBase)
				end
				waiter.Model:SetAttribute("WaiterState", "CarryingTray")
				waiter.BubbleText.Text = string.format("%s  |  SERVING %s", waiter.Name, servedCust.Name)
			end

			-- Walk swiftly directly to the customer's table (32-speed Express Waiters across 1F, 2F, 3F, East/West Wings & Patio!)
			local wp = RestaurantExpansionConfig.STAIR_WAYPOINTS
			if spot.Zone == "Patio" then
				moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, doorWaypointPos, 4, 4.5)
				moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, waiterDropPos, 8, 4.5)
			elseif spot.Zone == "EastWing" then
				moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, (hqCF * CFrame.new(wp.EastWingArchway)).Position, 5, 4.2)
				moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, waiterDropPos, 6, 4.0)
			elseif spot.Zone == "WestWing" then
				moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, (hqCF * CFrame.new(wp.WestWingArchway)).Position, 5, 4.2)
				moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, waiterDropPos, 6, 4.0)
			elseif (spot.Floor or 1) >= 2 or spot.Zone == "SecondFloor" or spot.Zone == "ThirdFloor" or spot.Zone == "FourthFloor" or spot.Zone == "FifthFloor" then
				local targetFl = math.max(spot.Floor or 1, if spot.Zone == "FifthFloor" then 5 elseif spot.Zone == "FourthFloor" then 4 elseif spot.Zone == "ThirdFloor" then 3 else 2)
				for _, pt in ipairs(getSpiralFloorWaypoints(targetFl, false)) do
					moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, (hqCF * CFrame.new(pt)).Position, 4, 4.2)
				end
				moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, waiterDropPos, 6, 4.0)
			else
				moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, waiterDropPos, 6, 4.0)
			end

			local waitStart = os.clock()
			while not customerSeatedReady and (os.clock() - waitStart) < 3.0 do
				task.wait(0.1)
			end

			-- Polite table-side presentation & set steaming 3D dish directly in front of the seated customer!
			if waiter.Model.Parent then
				waiter.Model:SetAttribute("WaiterState", "ServingTable")
				waiter.BubbleText.Text = string.format("BON APPETIT, %s!", string.upper(servedCust.Name))
				task.wait(0.45)
			end
			if waiter.CarriedPlate and waiter.CarriedPlate.Parent then
				waiter.CarriedPlate:Destroy()
				waiter.CarriedPlate = nil
			end
			if servedCust.Model.Parent and baseModel.Parent then
				local plateCF = CFrame.new(platePos) * CFrame.Angles(0, math.rad(math.random(0, 360)), 0)
				servedCust.TableMeal = buildDistinctFoodOnPlate(baseModel, plateCF, resolvedHint, nil)
				if not isBaseUnderRaid(bKey) then
					servedCust.Model:SetAttribute("DiningPose", "Delighted")
					servedCust.BubbleText.Text = string.format("%s: Amazing %s! (+%dG)", servedCust.Name, resolvedLabel, totalDisplayedGold)
				end
				spawnTableGoldPopup(baseModel, platePos, totalDisplayedGold, vipBonusGold)
				task.delay(0.85, function()
					if servedCust.Model.Parent and servedCust.Phase == "Eating" then
						attachEatingFork(servedCust)
						if not isBaseUnderRaid(bKey) then
							servedCust.Model:SetAttribute("DiningPose", "Eating")
							servedCust.BubbleText.Text = string.format("%s: Eating %s (+%dG)", servedCust.Name, resolvedLabel, totalDisplayedGold)
						else
							servedCust.PreRaidPose = "Eating"
						end
					end
				end)
			end

			if waiter.Model.Parent then
				waiter.Model:SetAttribute("WaiterState", if isBaseUnderRaid(bKey) then "RaidDuck" else "Idle")
				task.delay(0.15, function()
					if waiter.Model.Parent and hq.PrimaryPart and not isBaseUnderRaid(bKey) then
						local wpBack = RestaurantExpansionConfig.STAIR_WAYPOINTS
						if spot.Zone == "Patio" then
							moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, doorWaypointPos, 6, 4.5)
						elseif spot.Zone == "EastWing" then
							moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, (hq.PrimaryPart.CFrame * CFrame.new(wpBack.EastWingArchway)).Position, 5, 4.2)
						elseif spot.Zone == "WestWing" then
							moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, (hq.PrimaryPart.CFrame * CFrame.new(wpBack.WestWingArchway)).Position, 5, 4.2)
						elseif (spot.Floor or 1) >= 2 or spot.Zone == "SecondFloor" or spot.Zone == "ThirdFloor" or spot.Zone == "FourthFloor" or spot.Zone == "FifthFloor" then
							local targetFl = math.max(spot.Floor or 1, if spot.Zone == "FifthFloor" then 5 elseif spot.Zone == "FourthFloor" then 4 elseif spot.Zone == "ThirdFloor" then 3 else 2)
							for _, pt in ipairs(getSpiralFloorWaypoints(targetFl, true)) do
								moveNpcTo(waiter.Model, waiter.Humanoid, waiter.Root, (hq.PrimaryPart.CFrame * CFrame.new(pt)).Position, 4, 4.2)
							end
						end
						if waiter.Model.Parent and not isBaseUnderRaid(bKey) then
							waiter.BubbleText.Text = waiter.RoleTitle .. " " .. waiter.Name .. "  |  READY"
						end
					end
					-- Release waiter immediately so busy service chains directly to next pass/table; drift home only if idle!
					waiter.IsBusy = false
					if hq.Parent then
						scheduleWaiterIdleReturn(waiter, bKey, hq)
					end
				end)
			else
				waiter.IsBusy = false
			end
		else
			-- Served directly by the Owner (before hiring Waiters) -> still places steaming 3D food on the table!
			local waitStart = os.clock()
			while not customerSeatedReady and (os.clock() - waitStart) < 4.5 do
				task.wait(0.15)
			end
			if servedCust.Model.Parent and baseModel.Parent then
				local plateCF = CFrame.new(platePos) * CFrame.Angles(0, math.rad(math.random(0, 360)), 0)
				servedCust.TableMeal = buildDistinctFoodOnPlate(baseModel, plateCF, resolvedHint, nil)
				if not isBaseUnderRaid(bKey) then
					servedCust.Model:SetAttribute("DiningPose", "Delighted")
					servedCust.BubbleText.Text = string.format("%s: Amazing %s! (+%dG)", servedCust.Name, resolvedLabel, totalDisplayedGold)
				end
				spawnTableGoldPopup(baseModel, platePos, totalDisplayedGold, vipBonusGold)
				task.delay(0.85, function()
					if servedCust.Model.Parent and servedCust.Phase == "Eating" then
						attachEatingFork(servedCust)
						if not isBaseUnderRaid(bKey) then
							servedCust.Model:SetAttribute("DiningPose", "Eating")
							servedCust.BubbleText.Text = string.format("%s: Eating %s (+%dG)", servedCust.Name, resolvedLabel, totalDisplayedGold)
						else
							servedCust.PreRaidPose = "Eating"
						end
					end
				end)
			end
		end

		-- Customer sits inside the restaurant visibly eating their steaming 3D meal!
		if servedCust.Model.Parent then
			task.wait(4.6)
			if servedCust.Model.Parent and not isBaseUnderRaid(bKey) then
				servedCust.BubbleText.Text = string.format("%s: Delicious %s!", servedCust.Name, resolvedLabel)
			end
			task.wait(4.0)
		end

		-- Stand up onto open chair flank (zero chair-back clipping!), hand dirty plate to waiter for wiping, and walk back to city!
		local dirtyMeal = servedCust.TableMeal
		servedCust.TableMeal = nil
		if servedCust.Model.Parent then
			local flankExit = computeOpenChairFlank(seatPos, waiterDropPos)
			setCustomerSeated(servedCust, false, nil, nil, flankExit)
			servedCust.Phase = "Leaving"
			-- Immediately release seat, dispatch waiter to clear/wipe table, and call next velvet-rope guest!
			releaseCustomerSeat(bKey, servedCust)
			local activeForClear = resolveActiveBaseMember(player, slot)
			if activeForClear and baseModel.Parent and hq.Parent then
				dispatchWaiterToClearTable(activeForClear, bKey, baseModel, hq, spot, platePos, waiterDropPos, dirtyMeal)
				promoteQueuedCustomer(activeForClear)
			elseif dirtyMeal and dirtyMeal.Parent then
				dirtyMeal:Destroy()
			end
			servedCust.BubbleText.Text = servedCust.Name .. ": Incredible food! Heading back to the city!"
			local wpExit = RestaurantExpansionConfig.STAIR_WAYPOINTS
			if (spot.Floor or 1) >= 2 or spot.Zone == "SecondFloor" or spot.Zone == "ThirdFloor" or spot.Zone == "FourthFloor" or spot.Zone == "FifthFloor" then
				local targetFl = math.max(spot.Floor or 1, if spot.Zone == "FifthFloor" then 5 elseif spot.Zone == "FourthFloor" then 4 elseif spot.Zone == "ThirdFloor" then 3 else 2)
				for _, pt in ipairs(getSpiralFloorWaypoints(targetFl, true)) do
					moveCustomerTo(servedCust, (hqCF * CFrame.new(pt)).Position, 6)
				end
				moveCustomerTo(servedCust, doorWaypointPos, 7)
			elseif spot.Zone == "EastWing" then
				moveCustomerTo(servedCust, (hqCF * CFrame.new(wpExit.EastWingArchway)).Position, 7)
				moveCustomerTo(servedCust, doorWaypointPos, 7)
			elseif spot.Zone == "WestWing" then
				moveCustomerTo(servedCust, (hqCF * CFrame.new(wpExit.WestWingArchway)).Position, 7)
				moveCustomerTo(servedCust, doorWaypointPos, 7)
			elseif spot.Zone ~= "Patio" then
				moveCustomerTo(servedCust, doorWaypointPos, 7)
			end
			local frontGateExit = (bCF * CFrame.new(math.random(-6, 6), 3.6, 108.0)).Position
			local cityRoadExit = (bCF * CFrame.new(math.random(-16, 16), 3.6, 225.0)).Position
			moveCustomerTo(servedCust, frontGateExit, 14)
			moveCustomerTo(servedCust, cityRoadExit, 16)
		elseif dirtyMeal and dirtyMeal.Parent then
			dirtyMeal:Destroy()
		end

		if servedCust.Model.Parent then
			servedCust.Model:Destroy()
		end
		local curList = activeWalkingCustomers[bKey]
		if curList then
			local idx = table.find(curList, servedCust)
			if idx then
				table.remove(curList, idx)
			end
		end
		-- Bring in a fresh walk-in customer from the City Boulevard right away!
		local nextLead = resolveActiveBaseMember(player, slot)
		if isRunning and nextLead then
			spawnSingleCityCustomer(nextLead, 195)
		end
	end)
	return true
end

local function spawnCustomersForPlayer(player: Player): ()
	local slot = BaseService.GetPlayerBaseSlot(player)
	local bKey = slot or player
	-- Do not wipe an already-active co-op base's customers when the 2nd partner joins!
	local existingCusts = activeWalkingCustomers[bKey]
	if existingCusts and #existingCusts > 0 then
		spawnWaitStaffForPlayer(player)
		ensureHostStandForPlayer(player)
		return
	end
	clearCustomersForKey(bKey)
	spawnWaitStaffForPlayer(player)
	ensureHostStandForPlayer(player)
	-- Stagger initial city guests walking in from the City Boulevard to fill BOTH Indoor & Outdoor Pergola Patio tables!
	local initialCount = math.min(getMaxCustomersForHQ(player), 4)
	for i = 1, initialCount do
		task.delay((i - 1) * 1.6, function()
			local activePlr = resolveActiveBaseMember(player, slot)
			if isRunning and activePlr then
				spawnSingleCityCustomer(activePlr, 132 + i * 18)
			end
		end)
	end
end

local function updateCustomerSpeech(player: Player, text: string): ()
	local wList = activeWalkingCustomers[getBaseKey(player)]
	if not wList then
		return
	end
	for _, wc in ipairs(wList) do
		if (wc.Phase == "Ordering" or wc.Phase == "SeatedWaiting") and wc.Model.Parent then
			wc.BubbleText.Text = text
			return
		end
	end
	for _, wc in ipairs(wList) do
		if wc.Phase == "Approaching" and wc.Model.Parent then
			wc.BubbleText.Text = text
			return
		end
	end
end

local DISH_COLORS: { [string]: Color3 } = {
	GrilledFish = Color3.fromRGB(72, 186, 232),
	ClassicBurger = Color3.fromRGB(214, 134, 58),
	FreshSushi = Color3.fromRGB(246, 108, 92),
	TropicalSmoothie = Color3.fromRGB(255, 198, 48),
	SizzlingSteak = Color3.fromRGB(156, 68, 48),
	CrabFeast = Color3.fromRGB(238, 72, 62),
	EmperorPlatter = Color3.fromRGB(255, 214, 68),
}

local function setGrillCookingVisual(player: Player, cooking: boolean, dishColor: Color3?): ()
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then
		return
	end
	local baseModel = BaseService.GetBaseModel(slot)
	local hq = if baseModel then baseModel:FindFirstChild("RestaurantHQ") else nil
	local station = if hq then hq:FindFirstChild("OrderReceiptStation") else nil
	if not station then
		return
	end

	local foodProp = station:FindFirstChild("CookingFoodProp")
	if foodProp and foodProp:IsA("BasePart") then
		foodProp.Transparency = if cooking then 0 else 1
		if dishColor then
			foodProp.Color = dishColor
		end
	end
	local steam = station:FindFirstChild("ChefSizzleSteam", true)
	if steam and steam:IsA("ParticleEmitter") then
		steam.Rate = if cooking then 18 else 0
	end
end

local function getPrimaryCategoryForRecipe(recipeId: string): WarehouseConfig.WarehouseCategory
	local spec = RecipeConfig.Recipes[recipeId]
	if spec then
		for ing in pairs(spec.Ingredients) do
			local cat = WarehouseConfig.IngredientToCategory[ing]
			if cat then
				return cat
			end
		end
	end
	return "Fish"
end

-- Spawns a visible animated Chef Supply Runner who walks from the player's Warehouse to the Restaurant Grill carrying ingredients!
local function spawnWarehouseFetchChef(
	player: Player,
	category: WarehouseConfig.WarehouseCategory,
	dishName: string,
	chefLabel: string
): ()
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then
		return
	end
	local baseModel = BaseService.GetBaseModel(slot)
	local hq = if baseModel then baseModel:FindFirstChild("RestaurantHQ") else nil
	local station = if hq then hq:FindFirstChild("OrderReceiptStation") else nil
	local grill = if station then station:FindFirstChild("SizzleSkillet") else nil
	if not hq or not grill or not grill:IsA("BasePart") then
		return
	end

	local doorPart: BasePart? = nil
	for _, plot in ipairs(CollectionService:GetTagged("WarehousePlot")) do
		if plot:GetAttribute("BaseSlot") == slot and plot:GetAttribute("Category") == category then
			local d = plot:FindFirstChild("CargoDoor", true)
			if d and d:IsA("BasePart") then
				doorPart = d
				break
			end
		end
	end
	if not doorPart then
		return
	end

	local spec = WarehouseConfig.Specs[category]
	local startPos = Vector3.new(doorPart.Position.X, doorPart.Position.Y + 1.0, doorPart.Position.Z)
	local endPos = Vector3.new(grill.Position.X, startPos.Y, grill.Position.Z)
	local dir = endPos - startPos
	if dir.Magnitude < 2 then
		return
	end

	local lookCF = CFrame.lookAt(startPos, endPos)
	local rig = MafiaVisualBuilder.BuildChefRig("WarehouseFetchChef", spec.AccentColor, 1.0, lookCF, false)
	local runner = rig.Model
	runner:SetAttribute("WaiterState", "CarryingCrate")

	-- Carried Ingredient Supply Crate from Warehouse!
	rig.AddPart(rig.Torso, "CarriedCrate", Vector3.new(1.85, 1.25, 1.45), CFrame.new(0, -0.08, -1.55), spec.AccentColor, Enum.Material.WoodPlanks, nil)

	for _, desc in ipairs(runner:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = (desc == rig.Root)
			desc.Massless = (desc ~= rig.Root)
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
		end
	end

	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(224, 30)
	bb.StudsOffset = Vector3.new(0, 2.55, 0)
	bb.MaxDistance = 120
	bb.Parent = rig.Head

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
	lbl.BackgroundTransparency = 0.08
	lbl.Font = Enum.Font.GothamBold
	lbl.Text = string.format("%s  |  %s -> %s", string.upper(chefLabel), string.upper(spec.ShortLabel), dishName)
	lbl.TextSize = 10
	lbl.TextColor3 = Color3.fromRGB(224, 198, 128)
	lbl.Parent = bb
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 5)
	c.Parent = lbl
	local st = Instance.new("UIStroke")
	st.Color = Color3.fromRGB(152, 126, 74)
	st.Thickness = 1
	st.Parent = lbl

	runner.PrimaryPart = rig.Root
	CollectionService:AddTag(runner, "AnimatedCustomerLimbs")
	runner.Parent = hq

	task.spawn(function()
		local steps = 32
		for i = 1, steps do
			if not runner.Parent then
				return
			end
			local alpha = i / steps
			local p = startPos:Lerp(endPos, alpha)
			runner:PivotTo(CFrame.lookAt(p, endPos))
			task.wait(0.038)
		end
		task.wait(0.25)
		if runner.Parent then
			runner:Destroy()
		end
	end)
end

local function printRestaurantReceipt(
	player: Player,
	customerName: string,
	dishName: string,
	goldEarned: number,
	repEarned: number,
	chefName: string
): ReceiptEntry
	local bKey = getBaseKey(player)
	local nextNo = (orderCounters[bKey] or 0) + 1
	orderCounters[bKey] = nextNo

	local entry: ReceiptEntry = {
		OrderNo = nextNo,
		CustomerName = customerName,
		DishName = dishName,
		GoldEarned = goldEarned,
		RepEarned = repEarned,
		ChefName = chefName,
	}

	local hist = receiptHistory[bKey]
	if not hist then
		hist = {}
		receiptHistory[bKey] = hist
	end
	table.insert(hist, 1, entry)
	while #hist > 5 do
		table.remove(hist)
	end

	-- Update the 3D Printed Receipt Board & Cash Register Screen inside the player's Restaurant HQ!
	local slot = BaseService.GetPlayerBaseSlot(player)
	local baseModel = if slot then BaseService.GetBaseModel(slot) else nil
	local hq = if baseModel then baseModel:FindFirstChild("RestaurantHQ") else nil
	local station = if hq then hq:FindFirstChild("OrderReceiptStation") else nil
	if station then
		local priceLbl = station:FindFirstChild("PriceText", true)
		if priceLbl and priceLbl:IsA("TextLabel") then
			priceLbl.Text = string.format("#%d • +%dG", nextNo, goldEarned)
		end

		local receiptText = string.format(
			"ORDER #%d\nCustomer: %s\nChef: %s\n--------------------\n1x %s\n--------------------\nTOTAL:   +%d GOLD\nREP:     +%d REP\n\nTHANK YOU! COME AGAIN!",
			nextNo,
			customerName,
			chefName,
			dishName,
			goldEarned,
			repEarned
		)
		for _, d in ipairs(station:GetDescendants()) do
			if d.Name == "ReceiptBody" and d:IsA("TextLabel") then
				d.Text = receiptText
			end
		end
	end

	return entry
end

local function spawnRandomCustomerOrder(player: Player): WaitingOrder
	local starInfo = RestaurantService.GetRestaurantStarInfo(player)
	local isVipGuest = (starInfo.Stars >= 2 and math.random() < 0.38)
	local cName = if isVipGuest
		then VIP_CRITIC_NAMES[math.random(1, #VIP_CRITIC_NAMES)]
		else CUSTOMER_NAMES[math.random(1, #CUSTOMER_NAMES)]
	local vipMult = if isVipGuest then 1.65 else 1.0
	local bestRecipe = RestaurantService.PickBestAvailableRecipe(player)
	local order: WaitingOrder

	if bestRecipe then
		nextOrderId += 1
		local spec = RecipeConfig.Recipes[bestRecipe]
		order = {
			OrderId = nextOrderId,
			CustomerName = cName,
			DishName = if spec then spec.DisplayName else bestRecipe,
			RecipeId = bestRecipe,
			BaseGold = math.floor((if spec then spec.CoinsReward else 40) * vipMult),
			BaseRep = math.floor((if spec then spec.ReputationReward else 10) * vipMult),
			IsBeingCooked = false,
			Cancelled = false,
		}
	else
		nextOrderId += 1
		local special = HOUSE_SPECIALS[math.random(1, #HOUSE_SPECIALS)]
		order = {
			OrderId = nextOrderId,
			CustomerName = cName,
			DishName = special.Name,
			RecipeId = nil,
			BaseGold = math.floor(special.Gold * vipMult),
			BaseRep = math.floor(special.Rep * vipMult),
			IsBeingCooked = false,
			Cancelled = false,
		}
	end

	waitingOrders[getBaseKey(player)] = order
	updateCustomerSpeech(player, string.format("%s: 1x %s please!", order.CustomerName, order.DishName))
	return order
end

local function clearPlattersForKey(bKey: any): ()
	local list = platterModels[bKey]
	if not list then
		return
	end
	for _, m in ipairs(list) do
		if m.Parent then
			m:Destroy()
		end
	end
	platterModels[bKey] = nil
end

local function clearPlatters(player: Player): ()
	clearPlattersForKey(getBaseKey(player))
end

local function syncCounterPlatters(player: Player): ()
	local bKey = getBaseKey(player)
	clearPlattersForKey(bKey)
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then
		return
	end

	local servePart: BasePart? = nil
	for _, p in ipairs(CollectionService:GetTagged("ServeCounter")) do
		if p:IsA("BasePart") and p:GetAttribute("BaseSlot") == slot then
			servePart = p
			break
		end
	end
	if not servePart then
		return
	end

	local kitchen = kitchens[bKey]
	if not kitchen then
		return
	end

	local spawned: { Model } = {}
	local idx = 0
	for recipeId, qty in pairs(kitchen.ReadyDishes) do
		for _ = 1, qty do
			idx += 1
			if idx > 5 then
				break
			end
			local xOff = -4.8 + (idx - 1) * 2.4
			local cf = servePart.CFrame * CFrame.new(xOff, servePart.Size.Y / 2 + 0.05, 0)
			local platter = buildDistinctFoodOnPlate(servePart, cf, recipeId, nil)
			platter.Name = "Platter_" .. tostring(idx) .. "_" .. recipeId
			table.insert(spawned, platter)
		end
		if idx >= 5 then
			break
		end
	end
	platterModels[bKey] = spawned
end

local function tryReturnHome(player: Player): (boolean, string)
	local canTp, tpReason = CombatLockService.CanTeleport(player)
	if not canTp then
		return false, tpReason
	end
	if player:GetAttribute("CarryingCrate") ~= nil then
		return false, "Deliver your carried crate on foot first!"
	end
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then
		return false, "No base assigned"
	end
	local spawnCF = BaseService.GetSpawnCFrameForPlayer(player)
	local char = player.Character
	if not spawnCF or not char then
		return false, "Base spawn unavailable"
	end
	pcall(function()
		player:RequestStreamAroundAsync(spawnCF.Position)
	end)
	char:PivotTo(spawnCF)
	return true, "Returned to " .. slot .. " Co-op Base!"
end

local function setPlayerSprint(player: Player, enabled: boolean): (boolean, string)
	if ScooterService.IsOnScooter(player) then
		if enabled then
			return ScooterService.TriggerTurbo(player)
		end
		return true, "OK"
	end
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if not hum then
		return false, "OK"
	end
	hum.WalkSpeed = if enabled then 26 else 16
	return true, "OK"
end

local function getFoodEmperor(): { Name: string, Reputation: number }
	local topPlayer: Player? = nil
	local topName = "None Yet"
	local topRep = -1
	for _, p in ipairs(Players:GetPlayers()) do
		local rep = PlayerDataService.GetProfile(p).Reputation
		if rep > topRep then
			topRep = rep
			topName = p.DisplayName
			topPlayer = p
		end
	end

	-- Equip floating 3D Golden Emperor Crown on the #1 Reputation leader (once Rep >= 25)
	for _, p in ipairs(Players:GetPlayers()) do
		local char = p.Character
		if char then
			local existingCrown = char:FindFirstChild("FoodEmperorCrown")
			local shouldWear = (p == topPlayer and topRep >= 25)
			if shouldWear and not existingCrown then
				local head = char:FindFirstChild("Head")
				if head and head:IsA("BasePart") then
					local crown = Instance.new("Part")
					crown.Name = "FoodEmperorCrown"
					crown.Shape = Enum.PartType.Cylinder
					crown.Size = Vector3.new(0.35, 1.25, 1.25)
					crown.Color = Color3.fromRGB(246, 196, 48)
					crown.Material = Enum.Material.Metal
					crown.CanCollide = false
					crown.CanTouch = false
					crown.CanQuery = false
					crown.Massless = true
					crown.CastShadow = false
					crown.CFrame = head.CFrame * CFrame.new(0, 0.65, 0) * CFrame.Angles(0, 0, math.rad(90))
					crown.Parent = char

					local weld = Instance.new("WeldConstraint")
					weld.Part0 = head
					weld.Part1 = crown
					weld.Parent = crown
				end
			elseif not shouldWear and existingCrown then
				existingCrown:Destroy()
			end
		end
	end

	return {
		Name = topName,
		Reputation = math.max(0, topRep),
	}
end

local function getEffectiveRestaurantLevel(player: Player): (number, boolean)
	local slot = BaseService.GetPlayerBaseSlot(player)
	local maxLevel = 1
	local anyVIP = false
	if slot then
		for _, member in ipairs(BaseService.GetBasePlayers(slot)) do
			local mProf = PlayerDataService.GetProfile(member)
			maxLevel = math.max(maxLevel, mProf.RestaurantLevel or 1)
			if mProf.HasVIPBooths == true then
				anyVIP = true
			end
		end
	else
		local prof = PlayerDataService.GetProfile(player)
		maxLevel = prof.RestaurantLevel or 1
		anyVIP = prof.HasVIPBooths == true
	end
	return math.clamp(math.floor(maxLevel), 1, RestaurantExpansionConfig.MAX_PHYSICAL_TIER), anyVIP
end

local function syncRestaurantVisuals(player: Player, forceRebuild: boolean?): ()
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then
		return
	end
	local baseModel = BaseService.GetBaseModel(slot)
	local hq = if baseModel then baseModel:FindFirstChild("RestaurantHQ") else nil
	if not baseModel or not hq or not hq:IsA("Model") or not hq.PrimaryPart then
		return
	end

	local level, hasVIP = getEffectiveRestaurantLevel(player)
	local unlockedSeats = RestaurantExpansionConfig.GetAvailableSeatCount(level, hasVIP)
	local seatCapacity = getMaxCustomersForHQ(player)

	local expFolder = hq:FindFirstChild("HQPhysicalExpansion")
	local builtTier = hq:GetAttribute("PhysicalTier")
	local plaza = baseModel:FindFirstChild("FrontDiningPlaza")
	local roofFolder = if plaza then plaza:FindFirstChild("PergolaPavilionRoofs") else nil
	local builtPavilion = if roofFolder then roofFolder:GetAttribute("PavilionLevel") else nil

	local needsRebuild = (forceRebuild == true)
		or (expFolder == nil)
		or (builtTier ~= level)
		or (builtPavilion ~= level)

	if not needsRebuild then
		if hq:GetAttribute("UnlockedSeatCount") ~= unlockedSeats then
			hq:SetAttribute("UnlockedSeatCount", unlockedSeats)
		end
		if hq:GetAttribute("SeatingCapacity") ~= seatCapacity then
			hq:SetAttribute("SeatingCapacity", seatCapacity)
		end
		return
	end

	local result = RestaurantExpansionBuilder.BuildTierForHQ(baseModel, hq, slot, level)
	RestaurantExpansionBuilder.BuildFrontWoodPavilion(baseModel, slot, level)
	if result.BoundsViolations > 0 then
		warn(string.format("[RestaurantService] %s HQ Tier %d reported %d bounds clamp(s)", slot, result.Tier, result.BoundsViolations))
	end

	-- Recalculate unlocked seating & capacity immediately whenever restaurant level/visuals sync!
	hq:SetAttribute("UnlockedSeatCount", unlockedSeats)
	hq:SetAttribute("SeatingCapacity", seatCapacity)
	pruneStaleSeatReservations(slot)
	local occMap = occupiedSeatsByBase[slot]
	if occMap then
		for seatIdx, ownerWc in pairs(occMap) do
			if not RestaurantExpansionConfig.IsSeatUnlocked(seatIdx, level, hasVIP) then
				releaseCustomerSeat(slot, ownerWc)
			end
		end
	end

	-- Re-verify hired Chefs & Waiters are intact after any HQ upgrade / visual rebuild!
	CrewService.EnsureCrewVisualsForSlot(slot, false)
	spawnWaitStaffForPlayer(player, false)
end

local hqUpgradeLockByBase: { [any]: boolean } = {}

local function formatRequiredIngredients(reqMap: { [string]: number }?): string
	if not reqMap then
		return ""
	end
	local parts: { string } = {}
	for ingId, qty in pairs(reqMap) do
		if qty > 0 then
			local nice = WarehouseConfig.IngredientDisplayNames[ingId] or ingId
			table.insert(parts, string.format("%dx %s", qty, nice))
		end
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

function RestaurantService.CheckHQUpgradeRequirements(player: Player): (boolean, string, number, number, number, number)
	local profile = PlayerDataService.GetProfile(player)
	local curRestLv = profile.RestaurantLevel or 1
	local nextTier = RecipeConfig.RestaurantTiers[curRestLv + 1]
	if not nextTier then
		return false, "Restaurant HQ is already at Max Level 15!", 28, profile.Level or 1, 2600, profile.TotalDishesServed or 0
	end
	if nextTier.PreviousLevel ~= curRestLv then
		return false, string.format("LOCKED: Complete Restaurant Lv.%d before upgrading to Lv.%d!", nextTier.PreviousLevel, nextTier.Level), nextTier.RequiredPlayerLevel or 1, profile.Level or 1, nextTier.RequiredDishesServed or 0, profile.TotalDishesServed or 0
	end

	local curLv = profile.Level or 1
	local reqLv = nextTier.RequiredPlayerLevel or 1
	local curFood = profile.TotalDishesServed or 0
	local reqFood = nextTier.RequiredDishesServed or 0
	local curRep = math.floor(profile.Reputation or 0)
	local reqRep = nextTier.RequiredReputation or 0
	local reqIngs = nextTier.RequiredIngredients

	local missing: { string } = {}
	if curLv < reqLv then
		table.insert(missing, string.format("Player Lv.%d (now %d)", reqLv, curLv))
	end
	if curFood < reqFood then
		table.insert(missing, string.format("%d Food Sold (%d/%d)", reqFood, curFood, reqFood))
	end
	if curRep < reqRep then
		table.insert(missing, string.format("%d Rep (%d/%d)", reqRep, curRep, reqRep))
	end
	local stockPlan = if reqIngs and next(reqIngs) ~= nil then WarehouseService.PlanStockPurchase(player, reqIngs, true) else nil
	if stockPlan and next(stockPlan.Missing) ~= nil then
		if not stockPlan.CanFit then
			table.insert(missing, stockPlan.Reason)
		elseif (profile.Coins or 0) < stockPlan.Cost then
			table.insert(missing, string.format("%d Gold to auto-buy stock: %s", stockPlan.Cost, formatRequiredIngredients(stockPlan.Missing)))
		end
	end

	if #missing > 0 then
		return false, string.format("LOCKED for HQ Lv.%d — Need %s!", nextTier.Level, table.concat(missing, " • ")), reqLv, curLv, reqFood, curFood
	end
	return true, "OK", reqLv, curLv, reqFood, curFood
end

local function ensureKitchen(player: Player): KitchenState
	local bKey = getBaseKey(player)
	local existing = kitchens[bKey]
	if existing then
		return existing
	end
	local created: KitchenState = {
		IsCooking = false,
		CurrentRecipeId = nil,
		CookEndsAt = 0,
		Boosted1 = false,
		Token1 = 0,
		IsCooking2 = false,
		CurrentRecipeId2 = nil,
		CookEndsAt2 = 0,
		Boosted2 = false,
		Token2 = 0,
		MasterworkBonusCount = 0,
		ReadyDishes = {},
	}
	kitchens[bKey] = created
	return created
end

local function countReadyDishes(kitchen: KitchenState): number
	local total = 0
	for _, qty in pairs(kitchen.ReadyDishes) do
		total += qty
	end
	return total
end

local CRAVING_POOL = { "GrilledFish", "ClassicBurger", "FreshSushi", "SizzlingSteak", "CrabFeast", "EmperorPlatter", "TruffleWagyuTartare", "SmokedCartelRibs" }
local cityCravingRecipeId = "GrilledFish"
local cityCravingEndsAt = os.clock() + 180

local function isRecipeCookableByAnyPlayer(recipeId: string): boolean
	local spec = RecipeConfig.Recipes[recipeId]
	if not spec then
		return false
	end
	local reqCats = WarehouseConfig.GetRequiredWarehousesForIngredients(spec.Ingredients)
	local players = Players:GetPlayers()
	if #players == 0 then
		return recipeId == "GrilledFish"
	end
	for _, p in ipairs(players) do
		local okAll = true
		for _, cat in ipairs(reqCats) do
			if not WarehouseService.IsUnlocked(p, cat) then
				okAll = false
				break
			end
		end
		if okAll then
			return true
		end
	end
	return false
end

local function refreshCityCraving(): ()
	local now = os.clock()
	if now >= cityCravingEndsAt or not isRecipeCookableByAnyPlayer(cityCravingRecipeId) then
		local eligible: { string } = {}
		for _, rid in ipairs(CRAVING_POOL) do
			if isRecipeCookableByAnyPlayer(rid) then
				table.insert(eligible, rid)
			end
		end
		if #eligible == 0 then
			cityCravingRecipeId = "GrilledFish"
		else
			cityCravingRecipeId = eligible[math.random(1, #eligible)]
		end
		cityCravingEndsAt = now + 180
	end
end

local function buildClientPayload(player: Player): { [string]: any }
	refreshCityCraving()
	local profile = PlayerDataService.GetProfile(player)
	local inv = WarehouseService.GetInventorySnapshot(player)
	local kitchen = ensureKitchen(player)
	local sectorsSummary: { [string]: any } = {}
	for id, s in pairs(SectorService.GetAllSectors()) do
		sectorsSummary[id] = {
			DisplayName = s.DisplayName,
			Owner = s.Owner,
			Status = s.Status,
			Category = s.Category,
			CaptureProgress = s.CaptureProgress,
		}
	end
	local cravingSpec = RecipeConfig.Recipes[cityCravingRecipeId]
	local expSpec = RestaurantExpansionConfig.GetTierSpec(profile.RestaurantLevel or 1)
	local nextExpSpec = if (profile.RestaurantLevel or 1) < RestaurantExpansionConfig.MAX_PHYSICAL_TIER
		then RestaurantExpansionConfig.GetTierSpec((profile.RestaurantLevel or 1) + 1)
		else nil
	local canUpgHQ, hqLockReason, reqPlrLv, _, reqFoodSold, curFoodSold = RestaurantService.CheckHQUpgradeRequirements(player)

	local slot = BaseService.GetPlayerBaseSlot(player)
	local bKey = slot or player
	local baseMembers = if slot then BaseService.GetBasePlayers(slot) else { player }
	local leadPlayer = if slot then BaseService.GetBaseLeadPlayer(slot) else nil
	local partnerNames: { string } = {}
	local partnerUserId = 0
	for _, m in ipairs(baseMembers) do
		if m ~= player then
			table.insert(partnerNames, m.DisplayName)
			if partnerUserId == 0 then
				partnerUserId = m.UserId
			end
		end
	end
	local coopBonusOrders = if slot and #baseMembers >= 2 then 1 else 0
	local canUseDual = isCoopDualStoveUnlocked(player)

	return {
		BaseSlot = slot,
		BaseSlotDetails = BaseService.GetDetailedSlotAvailability(),
		KickedFromBaseNotice = player:GetAttribute("KickedFromBaseNotice"),
		CoopTeam = {
			Slot = slot,
			FactionId = BaseService.GetPlayerFactionId(player),
			MemberCount = #baseMembers,
			MaxMembers = BaseService.MAX_PLAYERS_PER_BASE,
			IsLeader = leadPlayer ~= nil and leadPlayer == player,
			LeaderName = if leadPlayer then leadPlayer.DisplayName else "",
			PartnerName = partnerNames[1] or "",
			PartnerUserId = partnerUserId,
			PartnerNames = partnerNames,
		},
		Profile = profile,
		Expansion = {
			Tier = expSpec.Tier,
			DisplayName = expSpec.DisplayName,
			Subtitle = expSpec.Subtitle,
			Summary = expSpec.Summary,
			FrontPavilionName = expSpec.FrontPavilionName,
			FrontPavilionSummary = expSpec.FrontPavilionSummary,
			WidthStuds = expSpec.WidthStuds,
			HeightStuds = expSpec.HeightStuds,
			DepthStuds = expSpec.DepthStuds,
			Floors = expSpec.Floors,
			MaxCustomers = getMaxCustomersForHQ(player),
			KitchenReadyCapacity = expSpec.KitchenReadyCapacity,
			MaxConcurrentOrders = expSpec.MaxConcurrentOrders + (if profile.HasDualStove then 1 else 0) + coopBonusOrders,
			NextSummary = if nextExpSpec then nextExpSpec.Summary else "",
			NextFrontPavilionName = if nextExpSpec then nextExpSpec.FrontPavilionName else "",
			NextFrontPavilionSummary = if nextExpSpec then nextExpSpec.FrontPavilionSummary else "",
			NextMaxCustomers = if nextExpSpec then (nextExpSpec.MaxCustomers + (if profile.HasVIPBooths then 2 else 0) + (if #baseMembers >= 2 then 2 else 0)) else getMaxCustomersForHQ(player),
			TotalDishesServed = curFoodSold,
			NextHQReqLevel = reqPlrLv,
			NextHQReqFood = reqFoodSold,
			NextHQReqRep = if RecipeConfig.RestaurantTiers[(profile.RestaurantLevel or 1) + 1] then (RecipeConfig.RestaurantTiers[(profile.RestaurantLevel or 1) + 1].RequiredReputation or 0) else 0,
			NextHQReqIngredientsText = if RecipeConfig.RestaurantTiers[(profile.RestaurantLevel or 1) + 1] then formatRequiredIngredients(RecipeConfig.RestaurantTiers[(profile.RestaurantLevel or 1) + 1].RequiredIngredients) else "",
			CanUpgradeHQRequirements = canUpgHQ,
			NextHQStockCost = (function(): number
				local nt = RecipeConfig.RestaurantTiers[(profile.RestaurantLevel or 1) + 1]
				if nt and nt.RequiredIngredients and next(nt.RequiredIngredients) ~= nil then
					return WarehouseService.PlanStockPurchase(player, nt.RequiredIngredients, true).Cost
				end
				return 0
			end)(),
			HQLockReason = hqLockReason,
		},
		Warehouse = inv,
		Kitchen = {
			IsCooking = kitchen.IsCooking,
			CurrentRecipeId = kitchen.CurrentRecipeId,
			TimeRemaining = if kitchen.IsCooking then math.max(0, kitchen.CookEndsAt - os.clock()) else 0,
			Boosted1 = kitchen.Boosted1,
			IsCooking2 = kitchen.IsCooking2,
			CurrentRecipeId2 = kitchen.CurrentRecipeId2,
			TimeRemaining2 = if kitchen.IsCooking2 then math.max(0, kitchen.CookEndsAt2 - os.clock()) else 0,
			Boosted2 = kitchen.Boosted2,
			HasDualStove = profile.HasDualStove == true,
			CanUseDualStove = canUseDual,
			HasVIPBooths = profile.HasVIPBooths == true,
			MasterworkBonusCount = kitchen.MasterworkBonusCount,
			ReadyDishes = kitchen.ReadyDishes,
			ReadyTotal = countReadyDishes(kitchen),
		},
		Sectors = sectorsSummary,
		NextCrewCost = CrewService.GetNextHireCost(player),
		MaxCrew = CrewService.GetMaxCrew(player),
		ChefTier = CrewService.GetChefTier(player),
		WaiterCount = CrewService.GetWaiterCount(player),
		MaxWaiters = CrewService.MAX_WAITERS,
		NextWaiterCost = CrewService.GetNextWaiterCost(player),
		WaiterTier = CrewService.GetWaiterTier(player),
		CourierCount = DeliveryRunnerService.GetCourierCount(player),
		MaxCouriers = DeliveryRunnerService.MAX_COURIERS,
		NextCourierCost = DeliveryRunnerService.GetNextCourierCost(player),
		CourierSpeedLevel = DeliveryRunnerService.GetSpeedLevel(player),
		MaxCourierSpeedLevel = DeliveryRunnerService.MAX_SPEED_LEVEL,
		CourierSpeed = DeliveryRunnerService.GetCourierSpeed(player),
		NextCourierSpeedCost = DeliveryRunnerService.GetNextSpeedCost(player),
		CourierCargoLevel = DeliveryRunnerService.GetCargoLevel(player),
		MaxCourierCargoLevel = DeliveryRunnerService.MAX_CARGO_LEVEL,
		CourierCargoCrates = DeliveryRunnerService.GetCargoSpec(player).Crates,
		CourierMaxOrders = DeliveryRunnerService.GetCargoSpec(player).MaxOrders,
		CourierHasDualDelivery = DeliveryRunnerService.HasDualDelivery(player),
		NextCourierCargoCost = DeliveryRunnerService.GetNextCargoCost(player),
		CentralParkBranch = CentralParkBranchService.GetSnapshot(player),
		SpinEvent = SpinEventService.GetSnapshot(player),
		StarRating = RestaurantService.GetRestaurantStarInfo(player),
		Syndicate = SyndicateContractService.GetSnapshot(player),
		FoodEmperor = getFoodEmperor(),
		OwnedPasses = MonetizationService.GetOwnedMap(player),
		VIPOrder = VIPOrderService.GetOrderSnapshot(player),
		OwnsMotorbike = ScooterService.OwnsMotorbike(player),
		MotorbikeCoinCost = ScooterService.MOTORBIKE_COIN_COST,
		OwnsMafiaSedan = ScooterService.OwnsMafiaSedan(player),
		MafiaSedanCost = ScooterService.SEDAN_COIN_COST,
		OwnsArmoredVan = ScooterService.OwnsArmoredVan(player),
		ArmoredVanCost = ScooterService.VAN_COIN_COST,
		OwnsGetawayCoupe = ScooterService.OwnsGetawayCoupe(player),
		GetawayCoupeCost = ScooterService.COUPE_COIN_COST,
		HasVehicleArmor = profile.HasVehicleArmor == true,
		VehiclePaint = profile.VehiclePaint or "Obsidian",
		EngineStage = profile.EngineStage or 1,
		UnderglowColor = profile.UnderglowColor or "None",
		DriftSmokeColor = profile.DriftSmokeColor or "Classic",
		GuardStance = BodyguardService.GetSquadStance(player),
		VaultKeycards = tonumber(player:GetAttribute("VaultKeycards")) or 0,
		RaiderCount = RaiderChefService.GetRaiderCount(player),
		MaxRaiders = RaiderChefService.MAX_RAIDERS,
		NextRaiderCost = RaiderChefService.GetNextCost(player),
		BaseSlots = BaseService.GetSlotAvailability(),
		WaitingCustomer = waitingOrders[bKey],
		SeatedPatience = buildSeatedPatienceSnapshot(player),
		NightRaid = NightMafiaRaidService.GetSnapshot(player),
		HiredCompanions = DefenseCompanionService.GetSnapshot(player),
		Receipts = receiptHistory[bKey] or {},
		LatestReceipt = if receiptHistory[bKey] then receiptHistory[bKey][1] else nil,
		Shipments = ShipmentService.GetSnapshot(),
		ExpressDelivery = ExpressDeliveryService.GetSnapshot(player),
		BodyguardCount = BodyguardService.GetGuardCount(player),
		MaxBodyguards = BodyguardService.MAX_BODYGUARDS,
		NextBodyguardCost = BodyguardService.GetNextCost(player),
		Bodyguards = BodyguardService.GetBodyguardPayload(player),
		DeliveryRunnerActive = DeliveryRunnerService.IsActive(player),
		DeliveryRunnerCooldown = DeliveryRunnerService.GetCooldownRemaining(player),
		BlackMarket = BlackMarketService.GetCatalogPayload(player),
		Turf = TurfService.GetSnapshotForPlayer(player),
		CityCraving = {
			RecipeId = cityCravingRecipeId,
			DisplayName = if cravingSpec then cravingSpec.DisplayName else cityCravingRecipeId,
			TimeRemaining = math.max(0, math.ceil(cityCravingEndsAt - os.clock())),
		},
		MenuPricing = profile.MenuPricing or "Standard",
		Weather = WeatherService.GetSnapshot(),
		FrontBusinesses = MafiaBusinessService.GetSnapshot(player),
		Bounties = BountyService.GetSnapshot(player),
		PenthouseHeist = SyndicateRaidService.GetSnapshot(),
		MafiaRestaurants = MafiaRestaurantService.GetSnapshot(player),
		MercenaryMafia = MercenaryMafiaService.GetSnapshot(player),
		SyndicateFamily = SyndicateFamilyService.GetSnapshot(player),
		PrestigeVault = PrestigeVaultService.GetSnapshot(player),
		Retention = RetentionService.GetSnapshot(player),
		TaskBoard = TaskService.GetSnapshot(player),
	}
end

function RestaurantService.PushStateToClient(player: Player): ()
	if stateEvent and player.Parent then
		stateEvent:FireClient(player, buildClientPayload(player))
	end
end

local function getMissingWarehousesForRecipe(player: Player, recipe: RecipeConfig.RecipeSpec): { WarehouseConfig.WarehouseCategory }
	local required = WarehouseConfig.GetRequiredWarehousesForIngredients(recipe.Ingredients)
	local missing: { WarehouseConfig.WarehouseCategory } = {}
	for _, cat in ipairs(required) do
		if not WarehouseService.IsUnlocked(player, cat) then
			table.insert(missing, cat)
		end
	end
	return missing
end

local function formatMissingWarehouseNames(missing: { WarehouseConfig.WarehouseCategory }): string
	local names: { string } = {}
	for _, cat in ipairs(missing) do
		local spec = WarehouseConfig.Specs[cat]
		table.insert(names, if spec then spec.DisplayName else (cat .. " Ingredient Warehouse"))
	end
	return table.concat(names, " & ")
end

function RestaurantService.PickBestAvailableRecipe(player: Player): string?
	local profile = PlayerDataService.GetProfile(player)
	local restLevel = profile.RestaurantLevel
	local rep = profile.Reputation or 0
	for _, recipeId in ipairs(RecipeConfig.Order) do
		local recipe = RecipeConfig.Recipes[recipeId]
		if recipe and restLevel >= recipe.RequiredRestaurantLevel then
			local repOk = (recipe.RequiredRep == nil) or (rep >= recipe.RequiredRep)
			if repOk and #getMissingWarehousesForRecipe(player, recipe) == 0 then
				if WarehouseService.HasIngredients(player, recipe.Ingredients) then
					return recipeId
				end
			end
		end
	end
	return nil
end

local function updateStoveVisual3D(player: Player, slotNum: number, dishName: string?, duration: number?): ()
	local _, _, hq = getBaseGeometry(player)
	if not hq or not hq.PrimaryPart then
		return
	end
	local nodeName = "LivingStoveDisplay_" .. tostring(slotNum)
	local node = hq:FindFirstChild(nodeName)
	if not node or not node:IsA("BasePart") then
		local p = Instance.new("Part")
		p.Name = nodeName
		p.Size = Vector3.new(0.2, 0.2, 0.2)
		p.Transparency = 1
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		local localOff = if slotNum == 1 then Vector3.new(-22.5, 7.6, -24.0) else Vector3.new(-11.5, 7.6, -24.0)
		p.CFrame = hq.PrimaryPart.CFrame * CFrame.new(localOff)
		p.Parent = hq

		local bb = Instance.new("BillboardGui")
		bb.Name = "StoveGui"
		bb.Size = UDim2.fromOffset(172, 38)
		bb.MaxDistance = 54
		bb.AlwaysOnTop = false
		bb.Parent = p

		local bg = Instance.new("Frame")
		bg.Name = "Card"
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(16, 18, 24)
		bg.BackgroundTransparency = 0.14
		bg.Parent = bb
		Instance.new("UICorner", bg).CornerRadius = UDim.new(0, 6)
		local st = Instance.new("UIStroke")
		st.Name = "Border"
		st.Color = Color3.fromRGB(186, 146, 68)
		st.Thickness = 1.2
		st.Parent = bg

		local title = Instance.new("TextLabel")
		title.Name = "DishLabel"
		title.Position = UDim2.fromOffset(6, 2)
		title.Size = UDim2.new(1, -12, 0, 18)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBlack
		title.Text = string.format("STOVE #%d  •  READY", slotNum)
		title.TextSize = 10
		title.TextTruncate = Enum.TextTruncate.AtEnd
		title.TextColor3 = Color3.fromRGB(238, 232, 218)
		title.Parent = bg

		local barBg = Instance.new("Frame")
		barBg.Name = "BarBg"
		barBg.Position = UDim2.fromOffset(6, 23)
		barBg.Size = UDim2.new(1, -12, 0, 9)
		barBg.BackgroundColor3 = Color3.fromRGB(32, 36, 46)
		barBg.ClipsDescendants = true
		barBg.Parent = bg
		Instance.new("UICorner", barBg).CornerRadius = UDim.new(0, 4)

		local fill = Instance.new("Frame")
		fill.Name = "Fill"
		fill.Size = UDim2.fromScale(0, 1)
		fill.BackgroundColor3 = Color3.fromRGB(255, 162, 52)
		fill.BorderSizePixel = 0
		fill.Parent = barBg
		Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 4)

		node = p
	end

	local bb = node:FindFirstChild("StoveGui")
	local card = if bb then bb:FindFirstChild("Card") else nil
	local lbl = if card then card:FindFirstChild("DishLabel") else nil
	local barBg = if card then card:FindFirstChild("BarBg") else nil
	local fill = if barBg then barBg:FindFirstChild("Fill") else nil
	local border = if card then card:FindFirstChild("Border") else nil
	if not (lbl and lbl:IsA("TextLabel") and fill and fill:IsA("Frame")) then
		return
	end

	if dishName and duration and duration > 0 then
		lbl.Text = string.format("🔥 %s", string.upper(dishName))
		lbl.TextColor3 = Color3.fromRGB(255, 220, 112)
		if border and border:IsA("UIStroke") then
			border.Color = Color3.fromRGB(255, 148, 48)
		end
		fill.Size = UDim2.fromScale(0.05, 1)
		fill.BackgroundColor3 = Color3.fromRGB(255, 148, 48)
		TweenService:Create(
			fill,
			TweenInfo.new(math.max(0.2, duration), Enum.EasingStyle.Linear),
			{ Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(96, 232, 132) }
		):Play()
	else
		lbl.Text = string.format("STOVE #%d  •  READY", slotNum)
		lbl.TextColor3 = Color3.fromRGB(192, 214, 198)
		if border and border:IsA("UIStroke") then
			border.Color = Color3.fromRGB(108, 152, 118)
		end
		fill.Size = UDim2.fromScale(0, 1)
	end
end

local function finishCookSlot(player: Player, slot: BaseService.BaseSlot?, slotNum: number, token: number, recipeId: string): ()
	local activePlr = resolveActiveBaseMember(player, slot)
	if not activePlr then
		return
	end
	local bKey = slot or activePlr
	local kitchen = ensureKitchen(activePlr)
	local wasBoosted = false
	if slotNum == 1 then
		if not kitchen.IsCooking or kitchen.Token1 ~= token then
			return
		end
		wasBoosted = kitchen.Boosted1
		kitchen.IsCooking = false
		kitchen.CurrentRecipeId = nil
		kitchen.CookEndsAt = 0
		kitchen.Boosted1 = false
	else
		if not kitchen.IsCooking2 or kitchen.Token2 ~= token then
			return
		end
		wasBoosted = kitchen.Boosted2
		kitchen.IsCooking2 = false
		kitchen.CurrentRecipeId2 = nil
		kitchen.CookEndsAt2 = 0
		kitchen.Boosted2 = false
	end

	kitchen.ReadyDishes[recipeId] = (kitchen.ReadyDishes[recipeId] or 0) + 1
	if wasBoosted then
		kitchen.MasterworkBonusCount += 1
	end
	updateStoveVisual3D(activePlr, slotNum, nil, nil)
	if not isKitchenBusyForKey(bKey) then
		setGrillCookingVisual(activePlr, false, nil)
	end
	syncBaseKitchenBusyAttr(activePlr)
	syncCounterPlatters(activePlr)
	if SPECIALTY_RECIPE_IDS[recipeId] then
		specialtyCookCounts[bKey] = (specialtyCookCounts[bKey] or 0) + 1
		if slot then
			for _, m in ipairs(BaseService.GetBasePlayers(slot)) do
				SyndicateContractService.RecordProgress(m, "SpecialtyFeast", 1)
				TaskService.RecordProgress(m, "CookSpecialty", 1)
			end
		else
			SyndicateContractService.RecordProgress(activePlr, "SpecialtyFeast", 1)
			TaskService.RecordProgress(activePlr, "CookSpecialty", 1)
		end
	end
	local recipe = RecipeConfig.Recipes[recipeId]
	updateCustomerSpeech(activePlr, "Food Ready! Sell Now!")
	print(string.format("[RestaurantService] %s finished cooking %s (Stove #%d)!", activePlr.Name, if recipe then recipe.DisplayName else recipeId, slotNum))
	pushStateToBase(activePlr)
end

function RestaurantService.CookRecipe(player: Player, recipeId: string): (boolean, string)
	local recipe = RecipeConfig.Recipes[recipeId]
	if not recipe then
		return false, "Unknown recipe"
	end

	local missingWh = getMissingWarehousesForRecipe(player, recipe)
	if #missingWh > 0 then
		return false, string.format(
			"LOCKED DISH: Unlock your %s in Storage [B] to unlock %s!",
			formatMissingWarehouseNames(missingWh),
			recipe.DisplayName
		)
	end

	local profile = PlayerDataService.GetProfile(player)
	if profile.RestaurantLevel < recipe.RequiredRestaurantLevel then
		return false, string.format("Requires Restaurant HQ Lv.%d", recipe.RequiredRestaurantLevel)
	end
	if recipe.RequiredRep and profile.Reputation < recipe.RequiredRep then
		return false, string.format("Secret Syndicate Dish requires %d Reputation!", recipe.RequiredRep)
	end

	local slot = BaseService.GetPlayerBaseSlot(player)
	local kitchen = ensureKitchen(player)
	local canUseSecond = isCoopDualStoveUnlocked(player)
	local useSlot = 0
	if not kitchen.IsCooking then
		useSlot = 1
	elseif canUseSecond and not kitchen.IsCooking2 then
		useSlot = 2
	else
		return false, if canUseSecond
			then "Both Stove Lines are busy! Use SEAR BOOST to speed up cooking!"
			else "Stove is busy! Unlock Dual-Stove Line (or partner in Co-op) or press SEAR BOOST!"
	end

	if not WarehouseService.ConsumeIngredients(player, recipe.Ingredients) then
		-- Auto-buy & directly consume any missing Fish / Meat / Vegetable / Fruit stock so cooking never stalls even if warehouse is full!
		local buyOk, buyMsg = WarehouseService.AutoBuyMissing(player, recipe.Ingredients, false, true)
		if not buyOk then
			return false, buyMsg
		end
	end

	local tier = RecipeConfig.RestaurantTiers[profile.RestaurantLevel] or RecipeConfig.RestaurantTiers[1]
	local dualRangeBonus = if profile.HasDualStove == true then 1.15 else 1.0
	local speedMult = tier.CookSpeedMultiplier * CrewService.GetCookSpeedMultiplier(player) * MonetizationService.GetCookSpeedMultiplier(player) * dualRangeBonus
	local duration = math.max(0.6, recipe.CookTime / speedMult)

	local myToken: number
	if useSlot == 1 then
		kitchen.Token1 += 1
		myToken = kitchen.Token1
		kitchen.IsCooking = true
		kitchen.CurrentRecipeId = recipeId
		kitchen.CookEndsAt = os.clock() + duration
		kitchen.Boosted1 = false
	else
		kitchen.Token2 += 1
		myToken = kitchen.Token2
		kitchen.IsCooking2 = true
		kitchen.CurrentRecipeId2 = recipeId
		kitchen.CookEndsAt2 = os.clock() + duration
		kitchen.Boosted2 = false
	end

	setGrillCookingVisual(player, true, DISH_COLORS[recipeId])
	updateStoveVisual3D(player, useSlot, recipe.DisplayName, duration)
	syncBaseKitchenBusyAttr(player)
	local cat = getPrimaryCategoryForRecipe(recipeId)
	local activeChef = if MonetizationService.HasPass(player, "MasterProChef")
		then "Pro Chef"
		elseif CrewService.GetCrewCount(player) > 0 then "Crew Chef"
		else player.DisplayName
	spawnWarehouseFetchChef(player, cat, recipe.DisplayName, activeChef)
	pushStateToBase(player)

	task.delay(duration, function()
		finishCookSlot(player, slot, useSlot, myToken, recipeId)
	end)

	return true, string.format("Stove #%d Cooking %s (%.1fs) — Press SEAR BOOST for Masterwork!", useSlot, recipe.DisplayName, duration)
end

-- Interactive Timing Sear Boost: Cuts remaining cook time by 40% and upgrades the dish to CHEF'S MASTERWORK (+50% Gold)!
function RestaurantService.TrySearBoost(player: Player): (boolean, string)
	local slot = BaseService.GetPlayerBaseSlot(player)
	local kitchen = ensureKitchen(player)
	local now = os.clock()
	if kitchen.IsCooking and not kitchen.Boosted1 then
		local rem = math.max(0.4, (kitchen.CookEndsAt - now) * 0.60)
		kitchen.Boosted1 = true
		kitchen.Token1 += 1
		local tok = kitchen.Token1
		local recId = kitchen.CurrentRecipeId or "GrilledFish"
		kitchen.CookEndsAt = now + rem
		pushStateToBase(player)
		if RecipeConfig.Recipes[recId] then
			task.delay(rem, function()
				finishCookSlot(player, slot, 1, tok, recId)
			end)
		end
		return true, string.format("CHEF'S MASTERWORK SEAR! Stove #1 time cut to %.1fs (+50%% Gold Bonus)!", rem)
	elseif kitchen.IsCooking2 and not kitchen.Boosted2 then
		local rem = math.max(0.4, (kitchen.CookEndsAt2 - now) * 0.60)
		kitchen.Boosted2 = true
		kitchen.Token2 += 1
		local tok = kitchen.Token2
		local recId = kitchen.CurrentRecipeId2 or "GrilledFish"
		kitchen.CookEndsAt2 = now + rem
		pushStateToBase(player)
		if RecipeConfig.Recipes[recId] then
			task.delay(rem, function()
				finishCookSlot(player, slot, 2, tok, recId)
			end)
		end
		return true, string.format("CHEF'S MASTERWORK SEAR! Stove #2 time cut to %.1fs (+50%% Gold Bonus)!", rem)
	elseif kitchen.IsCooking or kitchen.IsCooking2 then
		return false, "Active dish is already Sear-Boosted to Chef's Masterwork!"
	end
	return false, "Start cooking a dish first, then trigger Sear Boost!"
end

function RestaurantService.TryBuyDualStove(player: Player, bypassGold: boolean?): (boolean, string)
	if not BaseService.GetPlayerBaseSlot(player) then
		return false, "Claim your Restaurant Plaza Base first!"
	end
	local prof = PlayerDataService.GetProfile(player)
	if prof.HasDualStove then
		return true, "Dual-Stove Commercial Range is already installed!"
	end
	if not bypassGold and not PlayerDataService.SpendCoins(player, 3250) then
		return false, "Need 3,250 Gold to install the 2nd Commercial Stove Line!"
	end
	PlayerDataService.SetHasDualStove(player, true)
	SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1)
	pushStateToBase(player)
	return true, "Installed 2nd Commercial Stove Line! Cook 2 dishes simultaneously (+15% Cook Speed)!"
end

function RestaurantService.TryBuyVIPBooths(player: Player, bypassGold: boolean?): (boolean, string)
	if not BaseService.GetPlayerBaseSlot(player) then
		return false, "Claim your Restaurant Plaza Base first!"
	end
	local prof = PlayerDataService.GetProfile(player)
	if prof.HasVIPBooths then
		return true, "VIP Private Dining Booths are already installed!"
	end
	if not bypassGold and not PlayerDataService.SpendCoins(player, 4250) then
		return false, "Need 4,250 Gold to install VIP Private Dining Booths!"
	end
	PlayerDataService.SetHasVIPBooths(player, true)
	SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1)
	pushStateToBase(player)
	return true, "Installed Luxury VIP Private Dining Booths (+20% Dish Payout & +1 Star Rating)!"
end

local function awardCoopServeRewards(
	actor: Player,
	totalCoins: number,
	totalExp: number,
	totalRep: number,
	totalDishes: number,
	servedCopy: { [string]: number }?
): (boolean, string?)
	PlayerDataService.AddDishesServed(actor, totalDishes)
	PlayerDataService.AddRewards(actor, totalCoins, totalExp, totalRep)
	SyndicateContractService.RecordProgress(actor, "CookDishes", totalDishes)
	TaskService.RecordProgress(actor, "ServeCustomers", totalDishes)
	local vipCompleted = false
	local vipMsg: string? = nil
	if servedCopy then
		vipCompleted, vipMsg = VIPOrderService.TryFulfillFromServed(actor, servedCopy)
	end

	-- Reward co-op base partner fairly so both teammates prosper working restaurant & warehouses together!
	for _, mate in ipairs(BaseService.GetTeammates(actor)) do
		local mateCoins = math.max(1, math.floor(totalCoins * 0.85))
		local mateExp = math.max(1, math.floor(totalExp * 0.85))
		PlayerDataService.AddRewards(mate, mateCoins, mateExp, totalRep)
		SyndicateContractService.RecordProgress(mate, "CookDishes", totalDishes)
		TaskService.RecordProgress(mate, "ServeCustomers", totalDishes)
		if servedCopy then
			VIPOrderService.TryFulfillFromServed(mate, servedCopy)
		end
	end
	return vipCompleted, vipMsg
end

function RestaurantService.ServeAllReadyDishes(player: Player): (boolean, string)
	local kitchen = ensureKitchen(player)
	local totalDishes = countReadyDishes(kitchen)
	if totalDishes <= 0 then
		return false, "No cooked dishes ready to serve"
	end

	local profile = PlayerDataService.GetProfile(player)
	local tier = RecipeConfig.RestaurantTiers[profile.RestaurantLevel] or RecipeConfig.RestaurantTiers[1]
	local eventCoinsMultAttr = ReplicatedStorage:GetAttribute("ActiveEventCoinsMult")
	local eventRepMultAttr = ReplicatedStorage:GetAttribute("ActiveEventRepMult")
	local eventCoinsMult = (if typeof(eventCoinsMultAttr) == "number" then eventCoinsMultAttr else 1.0) * (if ReplicatedStorage:GetAttribute("IsNight") == true then 1.35 else 1.0)
	local eventRepMult = if typeof(eventRepMultAttr) == "number" then eventRepMultAttr else 1.0
	local passCoinsMult = MonetizationService.GetPayoutMultiplier(player)
	local passRepMult = MonetizationService.GetRepMultiplier(player)
	local waiterTipMult = CrewService.GetWaiterTipMultiplier(player) * CrewService.GetChefProfitMultiplier(player) * (if PlayerDataService.HasBusiness(player, "DowntownLounge") then 1.15 else 1.0)
	local starMult = RestaurantService.GetRestaurantStarInfo(player).Multiplier or 1.0
	local rankMult = SyndicateContractService.GetRankPayoutMultiplier(player) * PlayerDataService.GetPrestigeMultiplier(player)
	local pricing = profile.MenuPricing or "Standard"
	local priceCoinMult = if pricing == "Luxury" then 1.35 elseif pricing == "Budget" then 0.85 else 1.0
	local priceRepMult = if pricing == "Budget" then 1.25 else 1.0
	local weatherHotAttr = ReplicatedStorage:GetAttribute("HotComfortWeatherMult")
	local weatherHotMult = if typeof(weatherHotAttr) == "number" then weatherHotAttr else 1.0
	refreshCityCraving()
	local totalCoins = 0
	local totalExp = 0
	local totalRep = 0
	local servedCopy: { [string]: number } = {}
	local dishNames: { string } = {}

	for recipeId, qty in pairs(kitchen.ReadyDishes) do
		local recipe = RecipeConfig.Recipes[recipeId]
		if recipe and qty > 0 then
			servedCopy[recipeId] = qty
			table.insert(dishNames, recipe.DisplayName)
			local mwCount = math.min(qty, kitchen.MasterworkBonusCount)
			kitchen.MasterworkBonusCount = math.max(0, kitchen.MasterworkBonusCount - mwCount)
			local normalCount = qty - mwCount
			local cravingMult = if recipeId == cityCravingRecipeId then 1.50 else 1.0
			local dishHotMult = if recipe.IsHotComfort then weatherHotMult else 1.0
			-- Additive bonus economy with realistic cap (prevents runaway 30,000G+ single-dish inflation!)
			local bonusSum = (tier.PayoutMultiplier - 1.0)
				+ (eventCoinsMult - 1.0) * 0.50
				+ (waiterTipMult - 1.0)
				+ (starMult - 1.0)
				+ (rankMult - 1.0)
				+ (priceCoinMult - 1.0)
				+ (cravingMult - 1.0)
				+ (dishHotMult - 1.0)
			local cappedFreeMult = math.clamp(1.0 + bonusSum, 0.85, 3.50)
			local finalMult = math.min(cappedFreeMult * passCoinsMult, 6.00)
			local baseCoin = recipe.CoinsReward * finalMult
			totalCoins += math.floor(baseCoin) * normalCount + math.floor(baseCoin * 1.25) * mwCount
			totalExp += recipe.ExpReward * qty
			local baseRep = recipe.ReputationReward * math.min(eventRepMult * passRepMult * starMult * priceRepMult, 4.0)
			totalRep += math.floor(baseRep) * normalCount + math.floor(baseRep * 1.25) * mwCount
		end
	end

	table.clear(kitchen.ReadyDishes)
	clearPlatters(player)
	local slot = BaseService.GetPlayerBaseSlot(player)
	local bKey = slot or player
	local vipCompleted, vipMsg = awardCoopServeRewards(player, totalCoins, totalExp, totalRep, totalDishes, servedCopy)
	local urgentCust = findMostUrgentWaitingCustomer(player, true)
	local custName = if urgentCust
		then urgentCust.Name
		elseif waitingOrders[bKey] then waitingOrders[bKey].CustomerName
		else CUSTOMER_NAMES[math.random(1, #CUSTOMER_NAMES)]
	local chefLabel = if MonetizationService.HasPass(player, "MasterProChef")
		then "Master Pro Chef"
		elseif CrewService.GetCrewCount(player) > 0 then "Crew Chef"
		else player.DisplayName
	local firstRecipeId: string? = nil
	for recipeId in pairs(servedCopy) do
		firstRecipeId = recipeId
		break
	end
	local receipt = printRestaurantReceipt(player, custName, table.concat(dishNames, ", "), totalCoins, totalRep, chefLabel)
	local dishesToDeliver = math.clamp(totalDishes, 1, 3)
	local perDishGold = math.max(1, math.floor(totalCoins / dishesToDeliver))
	for dIdx = 1, dishesToDeliver do
		local dHint = if dIdx == 1 then (firstRecipeId or dishNames[1]) else (dishNames[dIdx] or firstRecipeId or "House Feast")
		local dLabel = dishNames[dIdx] or dishNames[1] or "House Feast"
		if dIdx == 1 then
			dispatchCustomerToEatAndLeave(player, perDishGold, dHint, dLabel, urgentCust)
		else
			task.delay((dIdx - 1) * 0.45, function()
				local activePlr = resolveActiveBaseMember(player, slot)
				if isRunning and activePlr then
					dispatchCustomerToEatAndLeave(activePlr, perDishGold, dHint, dLabel, nil)
				end
			end)
		end
	end
	syncPrimaryWaitingOrder(player)
	pushStateToBase(player)

	local msg = if vipCompleted and vipMsg
		then vipMsg
		else string.format("Receipt #%d: +%d Gold, +%d EXP, +%d Rep!", receipt.OrderNo, totalCoins, totalExp, totalRep)
	print("[RestaurantService]", player.Name, msg)
	return true, msg
end

function RestaurantService.ServeWaitingCustomerOrder(player: Player, chefOverride: string?, specificCust: WalkingCustomer?): (boolean, string)
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then
		return false, "Claim your Castle Base first!"
	end
	local bKey = slot

	-- Respect kitchen capacity (scales with physical HQ expansion Lv.1-15 + Dual Stove + Co-op 2nd Player!) to prevent spam/duplicate cooking!
	local profCheck = PlayerDataService.GetProfile(player)
	local expSpecCheck = RestaurantExpansionConfig.GetTierSpec(profCheck.RestaurantLevel or 1)
	local coopBonusOrders = if BaseService.GetBasePlayerCount(slot) >= 2 then 1 else 0
	local maxConcurrent = expSpecCheck.MaxConcurrentOrders + (if profCheck.HasDualStove == true then 1 else 0) + coopBonusOrders
	local cookingNow = 0
	local curList = activeWalkingCustomers[bKey]
	if curList then
		for _, wc in ipairs(curList) do
			if wc.Model.Parent and wc.IsBeingCooked and not wc.IsExpired and not wc.IsServed then
				cookingNow += 1
			end
		end
	end
	if cookingNow >= maxConcurrent then
		return false, if maxConcurrent >= 2
			then string.format("All %d kitchen stations are already cooking active table orders!", maxConcurrent)
			else "Stove is already cooking an active table order!"
	end

	-- Serve the exact prompted table customer when provided, otherwise bind strictly to the most urgent seated guest!
	local targetCust: WalkingCustomer? = nil
	if specificCust then
		if specificCust.Model.Parent
			and specificCust.Phase == "SeatedWaiting"
			and not specificCust.IsExpired
			and not specificCust.IsServed
			and not specificCust.IsBeingCooked
		then
			targetCust = specificCust
		elseif specificCust.IsBeingCooked then
			return false, "Chef is already cooking for " .. specificCust.Name .. "!"
		else
			return false, "That customer's order is no longer active!"
		end
	else
		targetCust = findMostUrgentWaitingCustomer(player, false)
	end
	if not targetCust then
		local alreadyCooking = findMostUrgentWaitingCustomer(player, true)
		if alreadyCooking and alreadyCooking.IsBeingCooked then
			return false, "Chef is already cooking for " .. alreadyCooking.Name .. "!"
		end
		return false, "No seated customer waiting right now!"
	end

	local order = targetCust.Order
	if not order or order.Cancelled or targetCust.IsExpired or targetCust.IsServed then
		syncPrimaryWaitingOrder(player)
		return false, "That customer's order is no longer active!"
	end
	if order.IsBeingCooked or targetCust.IsBeingCooked then
		return false, "Chef is already cooking for " .. targetCust.Name .. "!"
	end

	local usedRecipeId: string? = nil
	if order.RecipeId then
		local spec = RecipeConfig.Recipes[order.RecipeId]
		if spec then
			if not WarehouseService.ConsumeIngredients(player, spec.Ingredients) then
				-- Strict 0-storage enforcement: cannot cook ANY dish without warehouse ingredients!
				if MonetizationService.HasPass(player, "MasterProChef") then
					MonetizationService.SetProChefStatus(player, "⚠️ OUT OF STOCK (" .. order.DishName .. ") — Steal Turf/Storage!", false)
				end
				return false, string.format("OUT OF STOCK! Storage hit 0 for %s — harvest Warehouses or steal Turf/Central Park Storage!", order.DishName)
			end
			usedRecipeId = order.RecipeId
		end
	end

	local orderId = targetCust.OrderId
	targetCust.IsBeingCooked = true
	order.IsBeingCooked = true
	waitingOrders[bKey] = order

	local chefName = chefOverride or (if MonetizationService.HasPass(player, "MasterProChef")
		then "Master Pro Chef"
		elseif CrewService.GetCrewCount(player) > 0 then "Crew Chef"
		else player.DisplayName)

	local cookColor = if usedRecipeId and DISH_COLORS[usedRecipeId] then DISH_COLORS[usedRecipeId] else Color3.fromRGB(246, 178, 62)
	setGrillCookingVisual(player, true, cookColor)
	if usedRecipeId then
		local cat = getPrimaryCategoryForRecipe(usedRecipeId)
		spawnWarehouseFetchChef(player, cat, order.DishName, chefName)
		if targetCust.Model.Parent and not targetCust.IsExpired then
			targetCust.BubbleText.Text = string.format("%s: Chef preparing %s...", targetCust.Name, order.DishName)
		end
		if MonetizationService.HasPass(player, "MasterProChef") then
			MonetizationService.SetProChefStatus(player, string.format("Fetched %s -> Cooking %s!", cat, order.DishName), true)
		end
	else
		if targetCust.Model.Parent and not targetCust.IsExpired then
			targetCust.BubbleText.Text = string.format("%s: Chef cooking %s...", targetCust.Name, order.DishName)
		end
		if MonetizationService.HasPass(player, "MasterProChef") then
			MonetizationService.SetProChefStatus(player, "Cooking " .. order.DishName .. " for " .. order.CustomerName .. "!", true)
		end
	end

	local profile = PlayerDataService.GetProfile(player)
	local tier = RecipeConfig.RestaurantTiers[profile.RestaurantLevel] or RecipeConfig.RestaurantTiers[1]
	local speedMult = tier.CookSpeedMultiplier * CrewService.GetCookSpeedMultiplier(player) * MonetizationService.GetCookSpeedMultiplier(player)
	local baseCookSec = 5.0
	if order.RecipeId and RecipeConfig.Recipes[order.RecipeId] then
		baseCookSec = RecipeConfig.Recipes[order.RecipeId].CookTime
	end
	local maxQuickSec = RestaurantSecurityConfig.CustomerPatience.MaxQuickServeCookSeconds
	local cookTime = math.clamp(baseCookSec / speedMult, 1.8, maxQuickSec)
	local kitchen = ensureKitchen(player)
	local ownsStoveVisual = not kitchen.IsCooking
	local visualToken = 0
	if ownsStoveVisual then
		kitchen.Token1 += 1
		visualToken = kitchen.Token1
		kitchen.IsCooking = true
		kitchen.CurrentRecipeId = order.RecipeId or order.DishName
		kitchen.CookEndsAt = os.clock() + cookTime
	end
	syncBaseKitchenBusyAttr(player)
	pushStateToBase(player)

	task.delay(cookTime, function()
		local activePlr = resolveActiveBaseMember(player, slot)
		if not activePlr then
			return
		end
		if ownsStoveVisual and kitchen.Token1 == visualToken then
			kitchen.IsCooking = false
			kitchen.CurrentRecipeId = nil
			kitchen.CookEndsAt = 0
		end
		-- Only shut off grill flames/smoke if NO other stove or table order is actively cooking!
		targetCust.IsBeingCooked = false
		order.IsBeingCooked = false
		if not isKitchenBusyForKey(bKey) then
			setGrillCookingVisual(activePlr, false, nil)
		end
		syncBaseKitchenBusyAttr(activePlr)

		-- Strict anti-duplicate & expiry guard: NEVER pay or serve if customer expired, left, or was already served!
		if order.Cancelled
			or targetCust.IsExpired
			or targetCust.IsServed
			or targetCust.Phase ~= "SeatedWaiting"
			or not targetCust.Model.Parent
			or targetCust.OrderId ~= orderId
		then
			targetCust.IsBeingCooked = false
			order.IsBeingCooked = false
			syncPrimaryWaitingOrder(activePlr)
			pushStateToBase(activePlr)
			return
		end

		-- Atomically stop patience timer & lock customer served BEFORE awarding payment!
		stopCustomerPatience(targetCust)
		targetCust.IsBeingCooked = false
		order.IsBeingCooked = false

		local eventCoinsMultAttr = ReplicatedStorage:GetAttribute("ActiveEventCoinsMult")
		local eventRepMultAttr = ReplicatedStorage:GetAttribute("ActiveEventRepMult")
		local eventCoinsMult = (if typeof(eventCoinsMultAttr) == "number" then eventCoinsMultAttr else 1.0) * (if ReplicatedStorage:GetAttribute("IsNight") == true then 1.35 else 1.0)
		local eventRepMult = if typeof(eventRepMultAttr) == "number" then eventRepMultAttr else 1.0
		local passCoinsMult = MonetizationService.GetPayoutMultiplier(activePlr)
		local passRepMult = MonetizationService.GetRepMultiplier(activePlr)
		local waiterTipMult = CrewService.GetWaiterTipMultiplier(activePlr) * CrewService.GetChefProfitMultiplier(activePlr)
		local starMult = RestaurantService.GetRestaurantStarInfo(activePlr).Multiplier or 1.0
		local rankMult = SyndicateContractService.GetRankPayoutMultiplier(activePlr)

		local bonusSum = (tier.PayoutMultiplier - 1.0)
			+ (eventCoinsMult - 1.0) * 0.50
			+ (waiterTipMult - 1.0)
			+ (starMult - 1.0)
			+ (rankMult - 1.0)
		local cappedFreeMult = math.clamp(1.0 + bonusSum, 0.85, 3.25)
		local finalMult = math.min(cappedFreeMult * passCoinsMult, 5.50)
		local earnedGold = math.max(8, math.floor(order.BaseGold * finalMult))
		local earnedRep = math.max(3, math.floor(order.BaseRep * math.min(eventRepMult * passRepMult * starMult, 4.0)))
		local earnedExp = math.max(10, math.floor(order.BaseGold * 0.4))

		local dispatched = dispatchCustomerToEatAndLeave(activePlr, earnedGold, usedRecipeId or order.DishName, order.DishName, targetCust)
		if not dispatched then
			syncPrimaryWaitingOrder(activePlr)
			pushStateToBase(activePlr)
			return
		end

		local servedMap = if usedRecipeId then { [usedRecipeId] = 1 } else nil
		awardCoopServeRewards(activePlr, earnedGold, earnedExp, earnedRep, 1, servedMap)
		if usedRecipeId and SPECIALTY_RECIPE_IDS[usedRecipeId] then
			specialtyCookCounts[bKey] = (specialtyCookCounts[bKey] or 0) + 1
			for _, m in ipairs(BaseService.GetBasePlayers(slot)) do
				SyndicateContractService.RecordProgress(m, "SpecialtyFeast", 1)
				TaskService.RecordProgress(m, "CookSpecialty", 1)
			end
		end

		local receipt = printRestaurantReceipt(activePlr, order.CustomerName, order.DishName, earnedGold, earnedRep, chefName)
		if MonetizationService.HasPass(activePlr, "MasterProChef") then
			MonetizationService.SetProChefStatus(activePlr, string.format("Receipt #%d (+%d Gold)!", receipt.OrderNo, earnedGold), true)
		end

		syncPrimaryWaitingOrder(activePlr)
		pushStateToBase(activePlr)
	end)

	return true, string.format("%s is cooking %s for %s!", chefName, order.DishName, order.CustomerName)
end

function RestaurantService.TryUpgradeRestaurant(player: Player, bypassGold: boolean?): (boolean, string)
	local bKey = getBaseKey(player)
	if hqUpgradeLockByBase[bKey] then
		return false, "Upgrade already in progress — please wait!"
	end
	hqUpgradeLockByBase[bKey] = true

	local profile = PlayerDataService.GetProfile(player)
	local curRestLv = profile.RestaurantLevel or 1
	local nextTier = RecipeConfig.RestaurantTiers[curRestLv + 1]
	if not nextTier then
		hqUpgradeLockByBase[bKey] = nil
		return false, "Restaurant HQ is at Max Level 15!"
	end

	-- Strict sequential progression: prevent skipping levels or re-buying an already-owned tier
	if nextTier.PreviousLevel ~= curRestLv or curRestLv >= nextTier.Level then
		hqUpgradeLockByBase[bKey] = nil
		return false, "Invalid upgrade tier sequence!"
	end

	-- Server-authoritative validation: Player Level, Dishes Sold, Reputation & Warehouse Ingredients!
	local reqOk, reqMsg = RestaurantService.CheckHQUpgradeRequirements(player)
	if not reqOk then
		hqUpgradeLockByBase[bKey] = nil
		return false, reqMsg
	end

	local reqIngs = nextTier.RequiredIngredients
	local stockPlan = if reqIngs and next(reqIngs) ~= nil then WarehouseService.PlanStockPurchase(player, reqIngs, true) else nil
	local stockCost = if stockPlan then stockPlan.Cost else 0

	-- Pre-check Gold BEFORE consuming warehouse ingredients so a failed purchase never eats stock!
	if not bypassGold and (profile.Coins or 0) < nextTier.UpgradeCost + stockCost then
		hqUpgradeLockByBase[bKey] = nil
		return false, string.format("Need %d Gold to upgrade Restaurant HQ%s!", nextTier.UpgradeCost + stockCost, if stockCost > 0 then string.format(" (incl. %d Gold auto-bought stock)", stockCost) else "")
	end

	local consumedIngredients = false
	local autoBoughtMsg = ""
	if reqIngs and next(reqIngs) ~= nil then
		-- Automatically buys & directly consumes any missing Fish / Shrimp / Meat / Vegetable / Fruit stock (never blocked by full warehouse!)
		local buyOk, buyMsg, paid = WarehouseService.AutoBuyMissing(player, reqIngs, bypassGold, true)
		if not buyOk then
			hqUpgradeLockByBase[bKey] = nil
			return false, buyMsg
		end
		if paid > 0 then
			autoBoughtMsg = string.format(" (auto-bought missing stock for %dG)", paid)
		end
		consumedIngredients = true
	end

	if not bypassGold and not PlayerDataService.SpendCoins(player, nextTier.UpgradeCost) then
		if consumedIngredients and reqIngs then
			for ingId, qty in pairs(reqIngs) do
				WarehouseService.AddIngredient(player, ingId, qty)
			end
		end
		hqUpgradeLockByBase[bKey] = nil
		return false, string.format("Need %d Gold to upgrade Restaurant HQ!", nextTier.UpgradeCost)
	end

	PlayerDataService.SetRestaurantLevel(player, nextTier.Level)
	syncRestaurantVisuals(player, true)
	-- Immediately invite a guest into the newly unlocked seating capacity if space opened up!
	task.defer(function()
		if isRunning and player.Parent then
			spawnSingleCityCustomer(player, 188)
		end
	end)
	pushStateToBase(player)
	hqUpgradeLockByBase[bKey] = nil

	local newExp = RestaurantExpansionConfig.GetTierSpec(nextTier.Level)
	return true, string.format(
		"Expanded Restaurant HQ & %s to Lv.%d (%dF • %d Max Customers)%s!",
		newExp.FrontPavilionName,
		nextTier.Level,
		newExp.Floors,
		getMaxCustomersForHQ(player),
		autoBoughtMsg
	)
end

function RestaurantService.TryUpgradeDefenses(player: Player, bypassGold: boolean?): (boolean, string)
	local profile = PlayerDataService.GetProfile(player)
	local nextLevel = profile.DefenseLevel + 1
	local cost = DEFENSE_UPGRADE_COSTS[nextLevel]
	if not cost then
		return false, "Castle Defenses are at Max Tier!"
	end

	if not bypassGold and not PlayerDataService.SpendCoins(player, cost) then
		return false, string.format("Need %d Gold to upgrade Defenses!", cost)
	end

	PlayerDataService.SetDefenseLevel(player, nextLevel)
	pushStateToBase(player)
	return true, string.format("Upgraded Castle Defenses to Tier %d!", nextLevel)
end

local function ensurePrompt(parent: BasePart, name: string, actionText: string, objectText: string): ProximityPrompt
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("ProximityPrompt") then
		existing.ActionText = actionText
		existing.ObjectText = objectText
		existing.MaxActivationDistance = 18
		return existing
	end
	local p = Instance.new("ProximityPrompt")
	p.Name = name
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.HoldDuration = 0.25
	p.MaxActivationDistance = 18
	p.RequiresLineOfSight = false
	p.ActionText = actionText
	p.ObjectText = objectText
	p.Parent = parent
	return p
end

local function wireRestaurantPrompts(): ()
	for _, cookPart in ipairs(CollectionService:GetTagged("CookingStation")) do
		if cookPart:IsA("BasePart") then
			local slotAttr = cookPart:GetAttribute("BaseSlot")
			local prompt = ensurePrompt(cookPart, "CookPrompt", "Cook / Sear Boost [E]", "Commercial Chef's Range")
			table.insert(
				promptConnections,
				prompt.Triggered:Connect(function(player)
					if typeof(slotAttr) == "string" and BaseService.GetPlayerBaseSlot(player) ~= slotAttr then
						return
					end
					local k = ensureKitchen(player)
					if (k.IsCooking and not k.Boosted1) or (k.IsCooking2 and not k.Boosted2) then
						local _, msg = RestaurantService.TrySearBoost(player)
						local remotes = ReplicatedStorage:FindFirstChild("Remotes")
						local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
						if toastEv and toastEv:IsA("RemoteEvent") then
							toastEv:FireClient(player, msg)
						end
						return
					end
					local best = RestaurantService.PickBestAvailableRecipe(player)
					if best then
						RestaurantService.CookRecipe(player, best)
					else
						RestaurantService.PushStateToClient(player)
					end
				end)
			)
		end
	end

	local rivalCounterCooldowns: { [string]: number } = {}
	local function tryRaidRivalFoodCounter(attacker: Player, targetSlot: BaseService.BaseSlot): ()
		local defenders = BaseService.GetBasePlayers(targetSlot)
		if #defenders == 0 then
			sendCustomerToast(attacker, string.format("%s Base has no active rival owner!", targetSlot))
			return
		end
		local atkFam = attacker:GetAttribute("FamilyId")
		for _, def in ipairs(defenders) do
			local defFam = def:GetAttribute("FamilyId")
			if def == attacker or (typeof(atkFam) == "string" and atkFam ~= "" and atkFam == defFam) then
				sendCustomerToast(attacker, "Cannot steal food from your own Syndicate Family ally!")
				return
			end
		end

		local now = os.clock()
		local cdKey = string.format("%d_%s", attacker.UserId, targetSlot)
		local readyAt = rivalCounterCooldowns[cdKey] or 0
		if now < readyAt then
			sendCustomerToast(attacker, string.format("⏳ Rival Restaurant food heist on cooldown (%ds left)!", math.ceil(readyAt - now)))
			return
		end

		local targetLead = defenders[1]
		local bKey = targetSlot
		local readyList = readyDishesByPlayer[bKey]
		local stolenCount = 0
		local stolenGold = 0
		local stolenNames: { string } = {}

		if readyList and #readyList > 0 then
			for _ = 1, math.min(2, #readyList) do
				local dishId = table.remove(readyList, 1)
				if dishId then
					local recipe = RecipeConfig.Recipes[dishId]
					local val = if recipe then math.max(45, math.floor(recipe.SellPrice * 1.15)) else 75
					stolenGold += val
					stolenCount += 1
					table.insert(stolenNames, if recipe then recipe.DisplayName else dishId)
				end
			end
			syncCounterFoodVisuals(targetLead)
		end

		rivalCounterCooldowns[cdKey] = now + 45

		if stolenCount > 0 then
			PlayerDataService.AddRewards(attacker, stolenGold, 65, 35)
			sendCustomerToast(
				attacker,
				string.format("🍽️ RIVAL FOOD HEIST! Stole %dx %s from %s Base (+%dG & +35 Rep)!", stolenCount, table.concat(stolenNames, ", "), targetSlot, stolenGold)
			)
			for _, def in ipairs(defenders) do
				if def.Parent then
					sendCustomerToast(def, string.format("🚨 RIVAL INVASION! %s stole %d cooked dish(es) from your Restaurant Counter!", attacker.DisplayName, stolenCount))
					RestaurantService.PushStateToClient(def)
				end
			end
		else
			-- No cooked plates waiting -> snatch 10-25 random warehouse ingredients + counter cash tip!
			local cashTake = PlayerDataService.DeductCoinsClamped(targetLead, math.random(60, 180))
			local stolenMap, stolenStock = WarehouseService.StealRandomStoredIngredients(targetLead, 20, 0.2, true)
			local given = 0
			for ingId, qty in pairs(stolenMap) do
				given += WarehouseService.AddIngredient(attacker, ingId, qty)
			end
			if cashTake > 0 then
				PlayerDataService.AddRewards(attacker, cashTake, 45, 25)
			elseif given > 0 then
				PlayerDataService.AddRewards(attacker, 40, 35, 20)
			end
			if cashTake > 0 or stolenStock > 0 then
				sendCustomerToast(
					attacker,
					string.format("🏴‍☠️ RIVAL COUNTER RAID! Snatched +%dG & +%d ingredients from %s Base!", cashTake, given, targetSlot)
				)
				for _, def in ipairs(defenders) do
					if def.Parent then
						sendCustomerToast(def, string.format("🚨 RIVAL INVASION! %s raided your Restaurant Counter (-%dG & -%d stock)!", attacker.DisplayName, cashTake, stolenStock))
						RestaurantService.PushStateToClient(def)
					end
				end
			else
				sendCustomerToast(attacker, string.format("🍽️ %s Base has no ready food or stock to steal right now!", targetSlot))
			end
		end
		RestaurantService.PushStateToClient(attacker)
	end

	for _, servePart in ipairs(CollectionService:GetTagged("ServeCounter")) do
		if servePart:IsA("BasePart") then
			local slotAttr = servePart:GetAttribute("BaseSlot")
			local prompt = ensurePrompt(servePart, "ServePrompt", "Sell / Steal Rival Food", "Serve Counter")
			table.insert(
				promptConnections,
				prompt.Triggered:Connect(function(player)
					if typeof(slotAttr) == "string" and BaseService.GetPlayerBaseSlot(player) ~= slotAttr then
						tryRaidRivalFoodCounter(player, slotAttr :: BaseService.BaseSlot)
						return
					end
					RestaurantService.ServeAllReadyDishes(player)
				end)
			)
		end
	end

	for _, upgPart in ipairs(CollectionService:GetTagged("UpgradePad")) do
		if upgPart:IsA("BasePart") then
			local slotAttr = upgPart:GetAttribute("BaseSlot")
			local prompt = ensurePrompt(upgPart, "UpgradeHQPrompt", "Upgrade Restaurant HQ", "Empire Upgrades")
			table.insert(
				promptConnections,
				prompt.Triggered:Connect(function(player)
					if typeof(slotAttr) == "string" and BaseService.GetPlayerBaseSlot(player) ~= slotAttr then
						return
					end
					local okUpg, msgUpg = RestaurantService.TryUpgradeRestaurant(player)
					if okUpg then
						TaskService.RecordProgress(player, "UpgradeEmpire", 1)
					end
					local remotes = ReplicatedStorage:FindFirstChild("Remotes")
					local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
					if toastEv and toastEv:IsA("RemoteEvent") then
						toastEv:FireClient(player, (if okUpg then "🏛️ " else "🔒 ") .. msgUpg)
					end
				end)
			)
		end
	end

	-- Wire Cash Register Order & Receipt Prompts in all 4 Restaurant HQs!
	local map = workspace:FindFirstChild("FoodEmpireMap")
	local bases = if map then map:FindFirstChild("PlayerBases") else nil
	if bases then
		for _, base in ipairs(bases:GetChildren()) do
			local slotAttr = base:GetAttribute("BaseSlot")
			local regPrompt = base:FindFirstChild("TakeCustomerOrderPrompt", true)
			if regPrompt and regPrompt:IsA("ProximityPrompt") then
				regPrompt.MaxActivationDistance = 18
				table.insert(
					promptConnections,
					regPrompt.Triggered:Connect(function(player)
						if typeof(slotAttr) == "string" and BaseService.GetPlayerBaseSlot(player) ~= slotAttr then
							return
						end
						RestaurantService.ServeWaitingCustomerOrder(player, nil)
					end)
				)
			end
			-- Wire Front Staff Hiring Kiosk Prompt in all 4 Restaurant Plazas!
			local staffPrompt = base:FindFirstChild("HireStaffKioskPrompt", true)
			if staffPrompt and staffPrompt:IsA("ProximityPrompt") then
				staffPrompt.MaxActivationDistance = 18
				table.insert(
					promptConnections,
					staffPrompt.Triggered:Connect(function(player)
						if typeof(slotAttr) == "string" and BaseService.GetPlayerBaseSlot(player) ~= slotAttr then
							return
						end
						local ok, msg = CrewService.TryHireCrew(player)
						if ok then
							TaskService.RecordProgress(player, "UpgradeEmpire", 1)
						end
						local remotes = ReplicatedStorage:FindFirstChild("Remotes")
						local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
						if toastEv and toastEv:IsA("RemoteEvent") then
							toastEv:FireClient(player, (if ok then "👨‍🍳 " else "⚠️ ") .. msg)
						end
						pushStateToBase(player)
					end)
				)
			end
		end
	end
end

local function setupRemotes(): ()
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotesFolder then
		local f = Instance.new("Folder")
		f.Name = "Remotes"
		f.Parent = ReplicatedStorage
		remotesFolder = f
	end

	local ev = remotesFolder:FindFirstChild("StateSync")
	if ev and ev:IsA("RemoteEvent") then
		stateEvent = ev
	else
		local created = Instance.new("RemoteEvent")
		created.Name = "StateSync"
		created.Parent = remotesFolder
		stateEvent = created
	end

	local fn = remotesFolder:FindFirstChild("ActionRequest")
	if fn and fn:IsA("RemoteFunction") then
		actionFunc = fn
	else
		local created = Instance.new("RemoteFunction")
		created.Name = "ActionRequest"
		created.Parent = remotesFolder
		actionFunc = created
	end

	if actionFunc then
		actionFunc.OnServerInvoke = function(player: Player, action: string, arg: any): { Success: boolean, Message: string, SpinResult: any?, State: any }
			local ok = false
			local msg = "Invalid action"
			local spinResult: any = nil

			if action == "GetState" then
				ok, msg = true, "OK"
			elseif action == "CookRecipe" and typeof(arg) == "string" then
				ok, msg = RestaurantService.CookRecipe(player, arg)
			elseif action == "ServeFood" then
				local k = ensureKitchen(player)
				if countReadyDishes(k) > 0 then
					ok, msg = RestaurantService.ServeAllReadyDishes(player)
				else
					ok, msg = RestaurantService.ServeWaitingCustomerOrder(player, nil)
				end
			elseif action == "ServeCustomerOrder" then
				ok, msg = RestaurantService.ServeWaitingCustomerOrder(player, nil)
			elseif action == "AcceptExpressDelivery" then
				ok, msg = ExpressDeliveryService.AcceptDelivery(player)
			elseif action == "HireBodyguard" then
				ok, msg = BodyguardService.TryHireBodyguard(player)
			elseif action == "RecruitBodyguard" and typeof(arg) == "table" and typeof(arg.ClassId) == "string" then
				local slotIdx = if typeof(arg.SlotIndex) == "number" then arg.SlotIndex else nil
				local useRobux = arg.UseRobux == true
				local autoDefendHQ = arg.AutoDefendHQ == true
				ok, msg = BodyguardService.TryRecruitClass(player, arg.ClassId, slotIdx, useRobux, autoDefendHQ)
			elseif action == "BuyGuardGear" and typeof(arg) == "string" then
				ok, msg = BodyguardService.TryBuyGear(player, arg)
			elseif action == "EquipGuardGear" and typeof(arg) == "table" and typeof(arg.SlotIndex) == "number" and typeof(arg.GearId) == "string" then
				ok, msg = BodyguardService.TryEquipGear(player, arg.SlotIndex, arg.GearId)
			elseif action == "DispatchDeliveryRunner" then
				ok, msg = DeliveryRunnerService.DispatchRunner(player)
			elseif action == "HireCourier" then
				ok, msg = DeliveryRunnerService.TryHireCourier(player)
				if ok then
					SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1)
					TaskService.RecordProgress(player, "UpgradeEmpire", 1)
				end
			elseif action == "UpgradeCourierSpeed" then
				ok, msg = DeliveryRunnerService.TryUpgradeSpeed(player)
				if ok then
					TaskService.RecordProgress(player, "UpgradeEmpire", 1)
				end
			elseif action == "UpgradeCourierCargo" then
				ok, msg = DeliveryRunnerService.TryUpgradeCargo(player)
				if ok then
					TaskService.RecordProgress(player, "UpgradeEmpire", 1)
				end
			elseif action == "HireWaiter" then
				ok, msg = CrewService.TryHireWaiter(player)
				if ok then
					SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1)
					TaskService.RecordProgress(player, "UpgradeEmpire", 1)
				end
			elseif action == "BuyCentralParkBranch" then
				ok, msg = CentralParkBranchService.TryBuyBranch(player)
			elseif action == "ToggleCentralParkStaff" then
				ok, msg = CentralParkBranchService.TryToggleStaff(player)
			elseif action == "TeleportCentralParkBranch" then
				ok, msg = CentralParkBranchService.TeleportToBranch(player)
			elseif action == "DefendCentralParkBranch" then
				ok, msg = CentralParkBranchService.TryDefendShakedown(player)
			elseif action == "ClaimSyndicateContract" and typeof(arg) == "number" then
				ok, msg = SyndicateContractService.ClaimOrRerollContract(player, math.floor(arg))
			elseif action == "StartSmugglerConvoy" then
				ok, msg = SyndicateContractService.StartSmugglerConvoy(player)
			elseif action == "StartGangWarDrop" then
				ok, msg = SyndicateContractService.StartGangWarDrop(player)
			elseif action == "TriggerBikeTurbo" then
				ok, msg = ScooterService.TriggerTurbo(player)
			elseif action == "BuyDualStove" then
				ok, msg = RestaurantService.TryBuyDualStove(player)
			elseif action == "BuyVIPBooths" then
				ok, msg = RestaurantService.TryBuyVIPBooths(player)
			elseif action == "SearBoostCook" then
				ok, msg = RestaurantService.TrySearBoost(player)
			elseif action == "SetGuardStance" then
				ok, msg = if typeof(arg) == "string" and arg ~= "" then BodyguardService.SetSquadStance(player, arg) else BodyguardService.CycleSquadStance(player)
			elseif action == "CrackTerritoryVault" then
				ok, msg = ShipmentService.TryCrackTerritoryVault(player, if typeof(arg) == "string" then arg else nil)
			elseif action == "BuyMafiaSedan" then
				ok, msg = ScooterService.BuySedanWithCoins(player)
			elseif action == "ToggleMafiaSedan" then
				ok, msg = ScooterService.ToggleMafiaSedan(player)
			elseif action == "BuyWeaponMod" and typeof(arg) == "table" and typeof(arg.WeaponId) == "string" and typeof(arg.ModId) == "string" then
				ok, msg = BlackMarketService.BuyWeaponMod(player, arg.WeaponId, arg.ModId)
			elseif action == "ClaimEmperorTribute" then
				ok, msg = CentralEventService.TryClaimEmperorTribute(player)
			elseif action == "SetMenuPricing" and typeof(arg) == "string" then
				if arg == "Budget" or arg == "Standard" or arg == "Luxury" then
					PlayerDataService.SetMenuPricing(player, arg)
					ok, msg = true, string.format("Restaurant Menu Pricing set to %s!", string.upper(arg))
				else
					ok, msg = false, "Invalid menu pricing tier! Choose Budget, Standard, or Luxury."
				end
			elseif action == "BuySmokeGrenades" then
				ok, msg = BlackMarketService.BuySmokeGrenades(player)
			elseif action == "ThrowSmokeGrenade" then
				ok, msg = BlackMarketService.ThrowSmokeGrenade(player)
			elseif action == "BuyFlashbangs" then
				ok, msg = BlackMarketService.BuyFlashbangs(player)
			elseif action == "ThrowFlashbang" then
				ok, msg = BlackMarketService.ThrowFlashbang(player)
			elseif action == "BuyC4Charges" then
				ok, msg = BlackMarketService.BuyC4Charges(player)
			elseif action == "DeployC4Charge" then
				ok, msg = BlackMarketService.DeployC4Charge(player)
			elseif action == "BuyShadowDash" then
				ok, msg = BlackMarketService.BuyShadowDash(player)
			elseif action == "TriggerShadowDash" then
				ok, msg = BlackMarketService.TriggerShadowDash(player)
			elseif action == "EquipWeaponMasterySkin" and typeof(arg) == "table" and typeof(arg.WeaponId) == "string" and typeof(arg.SkinId) == "string" then
				ok, msg = BlackMarketService.EquipWeaponMasterySkin(player, arg.WeaponId, arg.SkinId)
			elseif action == "HireMercenaryMafia" and typeof(arg) == "string" then
				ok, msg = MercenaryMafiaService.TryHireWithGold(player, arg)
			elseif action == "HireDefenseCompanion" and typeof(arg) == "table" and typeof(arg.CompanionType) == "string" then
				local durMin = if typeof(arg.DurationMinutes) == "number" then arg.DurationMinutes else 5
				ok, msg = DefenseCompanionService.TryHireCompanion(player, arg.CompanionType, durMin, false)
			elseif action == "OrderMercenaryAssault" then
				ok, msg = MercenaryMafiaService.OrderAssault(player, if typeof(arg) == "string" then arg else nil)
			elseif action == "HireMafiaRestaurantChef" and typeof(arg) == "string" then
				ok, msg = MafiaRestaurantService.TryHireChef(player, arg)
			elseif action == "TeleportMafiaRestaurant" and typeof(arg) == "string" then
				ok, msg = MafiaRestaurantService.TeleportToRestaurant(player, arg)
			elseif action == "BuyFrontBusiness" and typeof(arg) == "string" then
				ok, msg = MafiaBusinessService.BuyBusiness(player, arg)
			elseif action == "CollectBusinessSafe" then
				ok, msg = MafiaBusinessService.CollectSafe(player, if typeof(arg) == "string" then arg else nil)
			elseif action == "StartPenthouseHeist" then
				ok, msg = SyndicateRaidService.StartHeist(player)
			elseif action == "AcceptHitContract" then
				ok, msg = BountyService.AcceptHitContract(player)
			elseif action == "PlacePlayerBounty" then
				local targetN = if typeof(arg) == "table" and typeof(arg.Target) == "string" then arg.Target else nil
				local amt = if typeof(arg) == "table" and typeof(arg.Amount) == "number" then arg.Amount else 250
				ok, msg = BountyService.PlacePlayerBounty(player, targetN, amt)
			elseif action == "RaidBlackoutTruck" then
				ok, msg = WeatherService.TryRaidBlackoutTruck(player)
			elseif action == "CycleWeather" then
				ok, msg = WeatherService.CycleWeather(player)
			elseif action == "CommandAllAttack" then
				local bgOk, bgMsg = BodyguardService.CommandAttack(player)
				local mOk, mMsg = MercenaryMafiaService.CommandAttack(player)
				ok = bgOk or mOk
				msg = if mOk then "ALL UNITS (BODYGUARDS & HIRED MAFIA) ORDERED TO ATTACK!" else bgMsg
			elseif action == "CommandAllRecall" then
				local bgOk, bgMsg = BodyguardService.CommandRecall(player)
				local mOk, mMsg = MercenaryMafiaService.CommandRecall(player)
				ok = bgOk or mOk
				msg = if mOk then "ALL UNITS (BODYGUARDS & HIRED MAFIA) CALLED BACK TO YOUR SIDE!" else bgMsg
			elseif action == "CreateFamily" then
				ok, msg = SyndicateFamilyService.CreateFamily(player, if typeof(arg) == "string" then arg else nil)
			elseif action == "JoinFamily" then
				ok, msg = SyndicateFamilyService.JoinFamily(player, if typeof(arg) == "string" then arg else nil)
			elseif action == "LeaveFamily" then
				ok, msg = SyndicateFamilyService.LeaveFamily(player)
			elseif action == "ClaimPlaytimeReward" then
				ok, msg = RetentionService.ClaimPlaytimeReward(player, arg)
			elseif action == "RedeemPromoCode" then
				ok, msg = RetentionService.RedeemPromoCode(player, arg)
			elseif action == "ClaimTask" and typeof(arg) == "table" then
				ok, msg = TaskService.ClaimTask(player, arg.Pool, arg.SlotIndex)
			elseif action == "ClaimDailyTaskBonus" then
				ok, msg = TaskService.ClaimDailyBonus(player)
				if ok then
					BlackMarketService.SyncPlayerAmmoAndGear(player)
				end
			elseif action == "RerollRandomTask" then
				ok, msg = TaskService.RerollRandomTask(player, arg)
			elseif action == "HireTurfGuards" and typeof(arg) == "string" then
				ok, msg = TurfService.HireTurfGuards(player, arg)
			elseif action == "UpgradeSmallTurfGuards" then
				ok, msg = TurfService.UpgradeTurfSizeGuards(player, "Small")
			elseif action == "UpgradeBigTurfGuards" then
				ok, msg = TurfService.UpgradeTurfSizeGuards(player, "Big")
			elseif action == "UpgradeTurfGuards" then
				ok, msg = TurfService.UpgradeTurfGuards(player)
			elseif action == "BuyArmoredVan" then
				ok, msg = ScooterService.BuyArmoredVan(player)
			elseif action == "ToggleArmoredVan" then
				ok, msg = ScooterService.ToggleArmoredVan(player)
			elseif action == "BuyGetawayCoupe" then
				ok, msg = ScooterService.BuyGetawayCoupe(player)
			elseif action == "ToggleGetawayCoupe" then
				ok, msg = ScooterService.ToggleGetawayCoupe(player)
			elseif action == "BuyVehicleArmor" then
				ok, msg = ScooterService.BuyVehicleArmor(player)
			elseif action == "SetVehiclePaint" and typeof(arg) == "string" then
				ok, msg = ScooterService.SetVehiclePaint(player, arg)
			elseif action == "UpgradeEngineStage" then
				ok, msg = ScooterService.UpgradeEngineStage(player)
			elseif action == "SetUnderglowColor" and typeof(arg) == "string" then
				ok, msg = ScooterService.SetUnderglowColor(player, arg)
			elseif action == "SetDriftSmokeColor" and typeof(arg) == "string" then
				ok, msg = ScooterService.SetDriftSmokeColor(player, arg)
			elseif action == "UpgradeChefMastery" then
				ok, msg = CrewService.TryUpgradeChefMastery(player)
			elseif action == "UpgradeWaiterMastery" then
				ok, msg = CrewService.TryUpgradeWaiterMastery(player)
			elseif action == "ClaimDailyVault" then
				ok, msg = PrestigeVaultService.ClaimDailyVault(player)
			elseif action == "TriggerGodfatherPrestige" then
				ok, msg = PrestigeVaultService.TriggerGodfatherPrestige(player)
				if ok then syncRestaurantVisuals(player, true) end
			elseif action == "TeleportSpinWheel" then
				ok, msg = SpinEventService.TeleportToWheel(player)
			elseif action == "SpinMarketWheel" then
				ok, msg, spinResult = SpinEventService.TrySpin(player)
			elseif action == "BuyBlackMarketItem" and typeof(arg) == "string" then
				ok, msg = BlackMarketService.BuyItem(player, arg)
			elseif action == "BuyAmmo" and typeof(arg) == "table" and typeof(arg.AmmoType) == "string" and typeof(arg.PackIndex) == "number" then
				ok, msg = BlackMarketService.BuyAmmo(player, arg.AmmoType, arg.PackIndex)
			elseif action == "TeleportBlackMarket" then
				ok, msg = BlackMarketService.TeleportToBlackMarket(player)
			elseif action == "SkipDayNight" then
				ok, msg = DayNightService.SkipPhase(player)
			elseif action == "UpgradeRestaurant" then
				ok, msg = RestaurantService.TryUpgradeRestaurant(player)
				if ok then
					SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1)
					TaskService.RecordProgress(player, "UpgradeEmpire", 1)
				end
			elseif action == "UpgradeWarehouse" and typeof(arg) == "string" and WarehouseConfig.Specs[arg :: WarehouseConfig.WarehouseCategory] then
				ok, msg = WarehouseService.TryUpgradeWarehouse(player, arg :: WarehouseConfig.WarehouseCategory)
				if ok then
					SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1)
					TaskService.RecordProgress(player, "UpgradeEmpire", 1)
				end
			elseif action == "MoveWarehouse" and typeof(arg) == "string" and WarehouseConfig.Specs[arg :: WarehouseConfig.WarehouseCategory] then
				ok, msg = WarehouseService.MoveWarehouseToNextPlot(player, arg :: WarehouseConfig.WarehouseCategory)
			elseif action == "BuyIngredientStock" and typeof(arg) == "table" and typeof(arg.Ingredient) == "string" then
				ok, msg = WarehouseService.TryBuyIngredient(player, arg.Ingredient, tonumber(arg.Amount) or 10)
			elseif action == "BuyWarehousePack" and typeof(arg) == "table" and typeof(arg.Category) == "string" and WarehouseConfig.Specs[arg.Category :: WarehouseConfig.WarehouseCategory] then
				ok, msg = WarehouseService.TryBuyCategoryPack(player, arg.Category :: WarehouseConfig.WarehouseCategory, tonumber(arg.Amount) or 25)
			elseif action == "HireCrew" then
				ok, msg = CrewService.TryHireCrew(player)
				if ok then
					SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1)
					TaskService.RecordProgress(player, "UpgradeEmpire", 1)
				end
			elseif action == "HireRaider" then
				ok, msg = RaiderChefService.TryHireRaider(player)
			elseif action == "UpgradeDefenses" then
				ok, msg = RestaurantService.TryUpgradeDefenses(player)
				if ok then TaskService.RecordProgress(player, "UpgradeEmpire", 1) end
			elseif action == "ReturnHome" then
				ok, msg = tryReturnHome(player)
			elseif action == "ToggleScooter" then
				ok, msg = ScooterService.ToggleScooter(player)
			elseif action == "BuyMotorbikeCoins" then
				ok, msg = ScooterService.BuyWithCoins(player)
			elseif action == "BuyRobuxItem" and typeof(arg) == "string" then
				ok, msg = MonetizationService.TryPromptPurchase(player, arg)
			elseif action == "BuyWithRobuxOption" and typeof(arg) == "table" and typeof(arg.Kind) == "string" then
				local kind = arg.Kind
				local subArg = arg.Arg
				local dualOpts = MonetizationConfig.DualRobuxOptions
				if kind == "UpgradeRestaurant" then
					local prof = PlayerDataService.GetProfile(player)
					local nextT = RecipeConfig.RestaurantTiers[prof.RestaurantLevel + 1]
					if not nextT then
						ok, msg = false, "Restaurant HQ is already at Max Level 15!"
					else
						local reqOk, reqMsg = RestaurantService.CheckHQUpgradeRequirements(player)
						if not reqOk then
							ok, msg = false, reqMsg
						else
							local rPrice = MonetizationConfig.GetHQUpgradeRobuxPrice(nextT.Level)
							local pKey = if nextT.Level <= 3 then "UpgradeHQ_Low"
								elseif nextT.Level <= 5 then "UpgradeHQ_Mid"
								elseif nextT.Level <= 8 then "UpgradeHQ_High"
								elseif nextT.Level <= 10 then "UpgradeHQ_Max"
								elseif nextT.Level <= 13 then "UpgradeHQ_Imperial"
								else "UpgradeHQ_Supreme"
							ok, msg = MonetizationService.TryPromptDualPurchase(player, pKey, rPrice, "Restaurant HQ Lv." .. tostring(nextT.Level), function()
								local uOk, uMsg = RestaurantService.TryUpgradeRestaurant(player, true)
								if uOk then SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1) end
								return uOk, uMsg
							end)
						end
					end
				elseif kind == "UpgradeWarehouse" and typeof(subArg) == "string" and WarehouseConfig.Specs[subArg :: WarehouseConfig.WarehouseCategory] then
					local cat = subArg :: WarehouseConfig.WarehouseCategory
					local spec = WarehouseConfig.Specs[cat]
					local curLv = WarehouseService.GetWarehouseLevel(player, cat)
					if curLv >= WarehouseConfig.MaxLevel then
						ok, msg = false, spec.DisplayName .. " is already at Max Level!"
					else
						local pKey = if curLv <= 0 then "UnlockWarehouse" else "UpgradeWarehouse"
						local opt = dualOpts[pKey]
						ok, msg = MonetizationService.TryPromptDualPurchase(player, pKey, opt.RobuxPrice, spec.DisplayName, function()
							local uOk, uMsg = WarehouseService.TryUpgradeWarehouse(player, cat, true)
							if uOk then SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1) end
							return uOk, uMsg
						end)
					end
				elseif kind == "BuyDualStove" then
					local opt = dualOpts.BuyDualStove
					ok, msg = MonetizationService.TryPromptDualPurchase(player, "BuyDualStove", opt.RobuxPrice, opt.DisplayName, function()
						return RestaurantService.TryBuyDualStove(player, true)
					end)
				elseif kind == "BuyVIPBooths" then
					local opt = dualOpts.BuyVIPBooths
					ok, msg = MonetizationService.TryPromptDualPurchase(player, "BuyVIPBooths", opt.RobuxPrice, opt.DisplayName, function()
						return RestaurantService.TryBuyVIPBooths(player, true)
					end)
				elseif kind == "HireCrew" then
					local opt = dualOpts.HireCrew
					ok, msg = MonetizationService.TryPromptDualPurchase(player, "HireCrew", opt.RobuxPrice, opt.DisplayName, function()
						local hOk, hMsg = CrewService.TryHireCrew(player, true)
						if hOk then SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1) end
						return hOk, hMsg
					end)
				elseif kind == "HireWaiter" then
					local opt = dualOpts.HireWaiter
					ok, msg = MonetizationService.TryPromptDualPurchase(player, "HireWaiter", opt.RobuxPrice, opt.DisplayName, function()
						local hOk, hMsg = CrewService.TryHireWaiter(player, true)
						if hOk then SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1) end
						return hOk, hMsg
					end)
				elseif kind == "HireCourier" then
					local opt = dualOpts.HireCourier
					ok, msg = MonetizationService.TryPromptDualPurchase(player, "HireCourier", opt.RobuxPrice, opt.DisplayName, function()
						local hOk, hMsg = DeliveryRunnerService.TryHireCourier(player, true)
						if hOk then SyndicateContractService.RecordProgress(player, "EmpireExpansion", 1) end
						return hOk, hMsg
					end)
				elseif kind == "BuyCentralParkBranch" then
					local opt = dualOpts.BuyCentralParkBranch
					ok, msg = MonetizationService.TryPromptDualPurchase(player, "BuyCentralParkBranch", opt.RobuxPrice, opt.DisplayName, function()
						return CentralParkBranchService.TryBuyBranch(player, true)
					end)
				elseif kind == "UpgradeDefenses" then
					local opt = dualOpts.UpgradeDefenses
					ok, msg = MonetizationService.TryPromptDualPurchase(player, "UpgradeDefenses", opt.RobuxPrice, opt.DisplayName, function()
						return RestaurantService.TryUpgradeDefenses(player, true)
					end)
				elseif kind == "BuyBlackMarketItem" and typeof(subArg) == "string" then
					ok, msg = BlackMarketService.BuyItem(player, subArg, true, false)
				elseif kind == "BuyGuardGear" and typeof(subArg) == "string" then
					ok, msg = BodyguardService.TryBuyGear(player, subArg, true)
				elseif kind == "BuySmokeGrenades" then
					local prof = PlayerDataService.GetProfile(player)
					if (prof.SmokeGrenades or 0) >= 12 then
						ok, msg = false, "Smoke Grenades full (12/12)!"
					else
						local opt = dualOpts.BuySmokeGrenades
						ok, msg = MonetizationService.TryPromptDualPurchase(player, "BuySmokeGrenades", opt.RobuxPrice, opt.DisplayName, function()
							return BlackMarketService.BuySmokeGrenades(player, true)
						end)
					end
				elseif kind == "BuyFlashbangs" then
					local prof = PlayerDataService.GetProfile(player)
					if (prof.Flashbangs or 0) >= 12 then
						ok, msg = false, "Flashbangs full (12/12)!"
					else
						local opt = dualOpts.BuyFlashbangs
						ok, msg = MonetizationService.TryPromptDualPurchase(player, "BuyFlashbangs", opt.RobuxPrice, opt.DisplayName, function()
							return BlackMarketService.BuyFlashbangs(player, true)
						end)
					end
				elseif kind == "BuyC4Charges" then
					local prof = PlayerDataService.GetProfile(player)
					if (prof.C4Charges or 0) >= 8 then
						ok, msg = false, "C4 Breach Charges full (8/8)!"
					else
						local opt = dualOpts.BuyC4Charges
						ok, msg = MonetizationService.TryPromptDualPurchase(player, "BuyC4Charges", opt.RobuxPrice, opt.DisplayName, function()
							return BlackMarketService.BuyC4Charges(player, true)
						end)
					end
				elseif kind == "BuyShadowDash" then
					if PlayerDataService.HasShadowDash(player) then
						ok, msg = false, "Shadow Smoke Dash already unlocked!"
					else
						local opt = dualOpts.BuyShadowDash
						ok, msg = MonetizationService.TryPromptDualPurchase(player, "BuyShadowDash", opt.RobuxPrice, opt.DisplayName, function()
							return BlackMarketService.BuyShadowDash(player, true)
						end)
					end
				elseif kind == "HireDefenseCompanion" and typeof(subArg) == "table" and typeof(subArg.CompanionType) == "string" then
					local compType = subArg.CompanionType
					local durMin = if typeof(subArg.DurationMinutes) == "number" and subArg.DurationMinutes == 10 then 10 else 5
					local cSpec = RestaurantSecurityConfig.HiredCompanions.Types[compType :: RestaurantSecurityConfig.CompanionTypeId]
					if not cSpec then
						ok, msg = false, "Unknown defense companion!"
					else
						local canOk, canMsg = DefenseCompanionService.CanHireCompanion(player, compType, durMin)
						if not canOk then
							ok, msg = false, canMsg
						else
							local rPrice = if durMin == 10 then cSpec.Robux10Min else cSpec.Robux5Min
							local pKey = string.format("HireCompanion_%s_%dm", compType, durMin)
							ok, msg = MonetizationService.TryPromptDualPurchase(
								player,
								pKey,
								rPrice,
								string.format("%s (%dm Contract)", cSpec.DisplayName, durMin),
								function()
									return DefenseCompanionService.TryHireCompanion(player, compType, durMin, true)
								end
							)
						end
					end
				end
			elseif action == "ChooseBase" and typeof(arg) == "string" then
				if arg == "Auto" then
					ok, msg = BaseService.AssignRandomAvailableBase(player)
				else
					ok, msg = BaseService.ClaimBaseSlot(player, arg :: any)
				end
				if ok then
					for _, plr in ipairs(Players:GetPlayers()) do
						if plr ~= player then
							RestaurantService.PushStateToClient(plr)
						end
					end
				end
			elseif action == "KickBasePartner" then
				local targetUid = if typeof(arg) == "number" then arg else nil
				local kickedPlayer: Player? = nil
				ok, msg, kickedPlayer = BaseService.KickPartner(player, targetUid)
				if ok then
					if kickedPlayer and kickedPlayer.Parent then
						local remotes = ReplicatedStorage:FindFirstChild("Remotes")
						local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
						if toastEv and toastEv:IsA("RemoteEvent") then
							toastEv:FireClient(kickedPlayer, string.format("You were removed from the Co-op Base by %s. Choose another base!", player.DisplayName))
						end
					end
					for _, plr in ipairs(Players:GetPlayers()) do
						if plr ~= player then
							RestaurantService.PushStateToClient(plr)
						end
					end
				end
			elseif action == "LeaveBase" then
				local canTp, tpReason = CombatLockService.CanTeleport(player)
				if not canTp then
					ok, msg = false, tpReason
				else
					ok, msg = BaseService.LeaveBase(player)
					if ok then
						for _, plr in ipairs(Players:GetPlayers()) do
							if plr ~= player then
								RestaurantService.PushStateToClient(plr)
							end
						end
					end
				end
			elseif action == "SetSprint" and typeof(arg) == "boolean" then
				ok, msg = setPlayerSprint(player, arg)
			end

			if ok then
				for _, mate in ipairs(BaseService.GetTeammates(player)) do
					RestaurantService.PushStateToClient(mate)
				end
			end

			return {
				Success = ok,
				Message = msg,
				SpinResult = spinResult,
				State = buildClientPayload(player),
			}
		end
	end
end

local function handleBaseRaidStarted(slot: BaseService.BaseSlot): ()
	activeRaidByBase[slot] = true
	local baseModel = BaseService.GetBaseModel(slot)
	if baseModel then
		baseModel:SetAttribute("UnderRaid", true)
	end
	CrewService.RefreshChefStatesForSlot(slot)

	-- Duck seated & standing customers into cover (pausing their patience countdown!)
	local cList = activeWalkingCustomers[slot]
	if cList then
		for _, wc in ipairs(cList) do
			if wc.Model.Parent and wc.Phase ~= "Leaving" and not wc.IsExpired then
				local curPose = wc.Model:GetAttribute("DiningPose")
				if typeof(curPose) == "string" and curPose ~= "RaidDuck" then
					wc.PreRaidPose = curPose
				end
				wc.PreRaidText = wc.BubbleText.Text
				wc.Model:SetAttribute("DiningPose", "RaidDuck")
				wc.BubbleText.Text = wc.Name .. ": DUCK! MAFIA RAID!"
				if wc.PatienceTimeLabel.Parent then
					wc.PatienceTimeLabel.Text = "RAID PAUSED"
				end
			end
		end
	end

	-- Duck queued guests behind velvet rope
	local qList = queuedCustomersByBase[slot]
	if qList then
		for _, q in ipairs(qList) do
			if q.Model.Parent then
				q.Model:SetAttribute("DiningPose", "RaidDuck")
				q.BubbleText.Text = q.Name .. ": GET DOWN! RAID!"
			end
		end
	end

	-- Duck Host Maître d' behind podium
	local hostRec = hostStandsByBase[slot]
	if hostRec and hostRec.Model.Parent then
		hostRec.Model:SetAttribute("WaiterState", "RaidDuck")
		hostRec.BubbleText.Text = "MAÎTRE D'  |  COVER! STAY DOWN!"
	end

	-- Hustle Waiters safely behind the kitchen pass cover point!
	local hq = if baseModel then baseModel:FindFirstChild("RestaurantHQ") else nil
	local hqPrim = if hq and hq:IsA("Model") then hq.PrimaryPart else nil
	local staff = activeWaitStaff[slot]
	if staff then
		for idx, w in ipairs(staff) do
			if w.Model.Parent then
				w.IdleSeq += 1
				if w.CarriedPlate and w.CarriedPlate.Parent then
					w.CarriedPlate:Destroy()
					w.CarriedPlate = nil
				end
				w.Model:SetAttribute("WaiterState", "RaidDuck")
				w.BubbleText.Text = string.format("%s  |  STAY DOWN! RAID!", w.Name)
				if hqPrim and not w.IsBusy then
					local coverOffsetX = -14.2 + ((idx - 1) % 3 - 1) * 2.8
					local coverPos = (hqPrim.CFrame * CFrame.new(coverOffsetX, 3.6, -12.4)).Position
					task.spawn(function()
						if w.Model.Parent and isBaseUnderRaid(slot) then
							moveNpcTo(w.Model, w.Humanoid, w.Root, coverPos, 6, 2.8)
						end
					end)
				end
			end
		end
	end
end

local function handleBaseRaidEnded(slot: BaseService.BaseSlot): ()
	activeRaidByBase[slot] = false
	local baseModel = BaseService.GetBaseModel(slot)
	if baseModel then
		baseModel:SetAttribute("UnderRaid", false)
	end
	CrewService.RefreshChefStatesForSlot(slot)

	-- Restore diners out of cover cleanly!
	local cList = activeWalkingCustomers[slot]
	if cList then
		for _, wc in ipairs(cList) do
			if wc.Model.Parent and wc.Phase ~= "Leaving" and not wc.IsExpired then
				local restorePose = if wc.Phase == "Eating"
					then "Eating"
					elseif wc.IsSeated then (wc.PreRaidPose or "SeatedWaiting")
					else "Standing"
				if restorePose == "RaidDuck" then
					restorePose = if wc.IsSeated then "SeatedWaiting" else "Standing"
				end
				wc.Model:SetAttribute("DiningPose", restorePose)
				if wc.PreRaidText and wc.PreRaidText ~= "" then
					wc.BubbleText.Text = wc.PreRaidText
				end
				wc.PreRaidPose = nil
				wc.PreRaidText = nil
			end
		end
	end

	-- Restore queued guests behind velvet rope
	local qList = queuedCustomersByBase[slot]
	if qList then
		for _, q in ipairs(qList) do
			if q.Model.Parent then
				q.Model:SetAttribute("DiningPose", "QueueWait")
				q.BubbleText.Text = q.Name .. ": Waiting in queue for a table..."
			end
		end
	end

	-- Host & Waiters stand up and wave "ALL CLEAR!" before returning to service!
	local hostRec = hostStandsByBase[slot]
	if hostRec and hostRec.Model.Parent then
		hostRec.Model:SetAttribute("WaiterState", "AllClear")
		hostRec.BubbleText.Text = "MAÎTRE D'  |  ALL CLEAR!"
		task.delay(1.35, function()
			if hostRec.Model.Parent and not isBaseUnderRaid(slot) then
				hostRec.Model:SetAttribute("WaiterState", "HostStand")
				hostRec.BubbleText.Text = "MAÎTRE D'  |  WELCOME!"
			end
		end)
	end

	local hq = if baseModel then baseModel:FindFirstChild("RestaurantHQ") else nil
	local staff = activeWaitStaff[slot]
	if staff then
		for _, w in ipairs(staff) do
			if w.Model.Parent then
				w.Model:SetAttribute("WaiterState", "AllClear")
				w.BubbleText.Text = string.format("%s  |  ALL CLEAR!", w.Name)
				task.delay(1.35, function()
					if w.Model.Parent and not isBaseUnderRaid(slot) and not w.IsBusy then
						w.Model:SetAttribute("WaiterState", "Idle")
						w.BubbleText.Text = w.RoleTitle .. " " .. w.Name .. "  |  READY"
						if hq and hq:IsA("Model") and hq.Parent then
							scheduleWaiterIdleReturn(w, slot, hq)
						end
					end
				end)
			end
		end
	end
end

function RestaurantService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	ensureRestaurantCollisionGroups()
	local function hookPlayerCollision(player: Player)
		player.CharacterAdded:Connect(function(char: Model)
			task.defer(function()
				assignModelCollisionGroup(char, COLLISION_GROUP_PLAYERS)
			end)
		end)
		if player.Character then
			assignModelCollisionGroup(player.Character, COLLISION_GROUP_PLAYERS)
		end
	end
	Players.PlayerAdded:Connect(hookPlayerCollision)
	for _, p in ipairs(Players:GetPlayers()) do
		hookPlayerCollision(p)
	end

	setupRemotes()
	wireRestaurantPrompts()

	-- True supply-chain separation:
	-- 1) Hired Chefs ONLY fetch ingredients from Warehouse & cook plated food onto Kitchen Counter!
	CrewService.SetAutoCookOnlyHandler(function(player)
		local kitchen = ensureKitchen(player)
		local prof = PlayerDataService.GetProfile(player)
		local canDual = isCoopDualStoveUnlocked(player)
		local expTier = RestaurantExpansionConfig.GetTierSpec(prof.RestaurantLevel or 1)
		local canCookNow = (not kitchen.IsCooking) or (canDual and not kitchen.IsCooking2)
		if canCookNow and countReadyDishes(kitchen) < expTier.KitchenReadyCapacity then
			local best = RestaurantService.PickBestAvailableRecipe(player)
			if best then
				RestaurantService.CookRecipe(player, best)
			end
		end
	end)

	-- 2) Hired Waiters ONLY pick up ready plated dishes from Kitchen Counter & deliver them to seated Customers!
	CrewService.SetAutoWaiterHandler(function(player)
		local kitchen = ensureKitchen(player)
		if countReadyDishes(kitchen) > 0 then
			RestaurantService.ServeAllReadyDishes(player)
		end
	end)

	CrewService.SetWaiterChangedHandler(function(player)
		spawnWaitStaffForPlayer(player)
		pushStateToBase(player)
	end)

	CentralParkBranchService.SetChangedCallback(function(player)
		RestaurantService.PushStateToClient(player)
	end)

	SyndicateContractService.SetChangedCallback(function(player)
		RestaurantService.PushStateToClient(player)
	end)

	MafiaRestaurantService.SetChangedCallback(function(player)
		if player then
			RestaurantService.PushStateToClient(player)
		else
			for _, p in ipairs(Players:GetPlayers()) do
				RestaurantService.PushStateToClient(p)
			end
		end
	end)

	MercenaryMafiaService.SetChangedCallback(function(player)
		RestaurantService.PushStateToClient(player)
	end)

	DefenseCompanionService.SetChangedCallback(function(player)
		RestaurantService.PushStateToClient(player)
	end)

	TaskService.SetChangedCallback(function(player)
		RestaurantService.PushStateToClient(player)
	end)

	NightMafiaRaidService.OnRaidWarning(function(payload)
		for _, m in ipairs(BaseService.GetBasePlayers(payload.BaseSlot)) do
			RestaurantService.PushStateToClient(m)
		end
	end)
	NightMafiaRaidService.OnRaidStarted(function(payload)
		handleBaseRaidStarted(payload.BaseSlot)
		for _, m in ipairs(BaseService.GetBasePlayers(payload.BaseSlot)) do
			RestaurantService.PushStateToClient(m)
		end
	end)
	NightMafiaRaidService.OnRaidEnded(function(summary)
		handleBaseRaidEnded(summary.BaseSlot)
		for _, m in ipairs(BaseService.GetBasePlayers(summary.BaseSlot)) do
			RestaurantService.PushStateToClient(m)
		end
	end)

	MonetizationService.SetAutoCookHandler(function(player)
		local kitchen = ensureKitchen(player)
		if countReadyDishes(kitchen) > 0 then
			local servedOk, serveMsg = RestaurantService.ServeAllReadyDishes(player)
			if servedOk then
				MonetizationService.SetProChefStatus(player, "💰 Auto-Sold! " .. serveMsg, true)
			end
		end
		if not kitchen.IsCooking then
			local best = RestaurantService.PickBestAvailableRecipe(player)
			if best then
				local spec = RecipeConfig.Recipes[best]
				local cookOk = RestaurantService.CookRecipe(player, best)
				if cookOk then
					MonetizationService.SetProChefStatus(player, "🔥 Cooking " .. (if spec then spec.DisplayName else best) .. "!", true)
				end
			else
				MonetizationService.SetProChefStatus(player, "🐟 Sourcing ingredients soon...", false)
			end
		end
	end)

	MonetizationService.SetPurchaseChangedHandler(function(player, msg)
		RaiderChefService.SyncRaidersForPlayer(player)
		BlackMarketService.SyncPlayerAmmoAndGear(player)
		BodyguardService.RebuildGuardsForPlayer(player)
		RestaurantService.PushStateToClient(player)
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
		if toastEv and toastEv:IsA("RemoteEvent") then
			toastEv:FireClient(player, msg)
		end
	end)

	VIPOrderService.SetOrderUpdatedCallback(function(player, msg)
		RestaurantService.PushStateToClient(player)
		if msg then
			local remotes = ReplicatedStorage:FindFirstChild("Remotes")
			local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
			if toastEv and toastEv:IsA("RemoteEvent") then
				toastEv:FireClient(player, msg)
			end
		end
	end)

	ExpressDeliveryService.SetUpdatedCallback(function(player, msg)
		RestaurantService.PushStateToClient(player)
		if msg then
			local remotes = ReplicatedStorage:FindFirstChild("Remotes")
			local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
			if toastEv and toastEv:IsA("RemoteEvent") then
				toastEv:FireClient(player, msg)
			end
		end
	end)

	unsubProfile = PlayerDataService.OnProfileChanged(function(player)
		if BaseService.GetPlayerBaseSlot(player) then
			syncRestaurantVisuals(player, false)
			spawnWaitStaffForPlayer(player, false)
		end
		RestaurantService.PushStateToClient(player)
	end)

	unsubWarehouse = WarehouseService.OnInventoryChanged(function(player)
		RestaurantService.PushStateToClient(player)
	end)

	unsubSector = SectorService.OnSectorChanged(function()
		for _, p in ipairs(Players:GetPlayers()) do
			RestaurantService.PushStateToClient(p)
		end
	end)

	unsubShipments = ShipmentService.OnShipmentsChanged(function()
		for _, p in ipairs(Players:GetPlayers()) do
			RestaurantService.PushStateToClient(p)
		end
	end)

	unsubTurf = TurfService.OnTurfChanged(function()
		for _, p in ipairs(Players:GetPlayers()) do
			RestaurantService.PushStateToClient(p)
		end
	end)

	unsubBase = BaseService.OnBaseAssigned(function(player)
		syncRestaurantVisuals(player, false)
		spawnCustomersForPlayer(player)
		syncPrimaryWaitingOrder(player)
		for _, p in ipairs(Players:GetPlayers()) do
			RestaurantService.PushStateToClient(p)
		end
	end)

	unsubBaseReleased = BaseService.OnBaseReleased(function(slot, leavingPlayer, remainingCount)
		if remainingCount == 0 then
			kitchens[slot] = nil
			waitingOrders[slot] = nil
			orderCounters[slot] = nil
			receiptHistory[slot] = nil
			specialtyCookCounts[slot] = nil
			clearCustomersForKey(slot)
			clearPlattersForKey(slot)
		else
			for _, m in ipairs(BaseService.GetBasePlayers(slot)) do
				RestaurantService.PushStateToClient(m)
			end
		end
		kitchens[leavingPlayer] = nil
		waitingOrders[leavingPlayer] = nil
		orderCounters[leavingPlayer] = nil
		receiptHistory[leavingPlayer] = nil
		specialtyCookCounts[leavingPlayer] = nil
	end)

	for _, slot in ipairs(BaseService.GetSlotOrder()) do
		local lead = BaseService.GetBaseLeadPlayer(slot)
		if lead then
			syncRestaurantVisuals(lead, false)
			spawnCustomersForPlayer(lead)
			syncPrimaryWaitingOrder(lead)
		end
	end

	-- Dedicated Server-Authoritative Customer Patience Loop (pauses cleanly during Mafia Raids, zero leaks, zero double-punish)
	patienceThread = task.spawn(function()
		local cfg = RestaurantSecurityConfig.CustomerPatience
		local tickDt = math.max(0.1, cfg.TickInterval)
		while isRunning do
			task.wait(tickDt)
			if not isRunning then
				break
			end
			local now = os.clock()
			for bKey, list in pairs(activeWalkingCustomers) do
				local ownerPlr: Player? = if typeof(bKey) == "string"
					then BaseService.GetBaseLeadPlayer(bKey :: BaseService.BaseSlot)
					elseif typeof(bKey) == "Instance" and bKey:IsA("Player") and bKey.Parent then bKey
					else nil
				if not ownerPlr then
					clearCustomersForKey(bKey)
					continue
				end
				local underRaid = isBaseUnderRaid(bKey)
				for i = #list, 1, -1 do
					local wc = list[i]
					local fellVoid = (wc.Root and wc.Root.Parent and wc.Root.Position.Y < -20)
					local stuckApproaching = (wc.Phase == "Approaching" and wc.SpawnedAt > 0 and (now - wc.SpawnedAt) > 48)
					local stuckLeaving = (wc.Phase == "Leaving" and wc.SpawnedAt > 0 and (now - wc.SpawnedAt) > 115)
					if not wc.Model.Parent or wc.Humanoid.Health <= 0 or fellVoid or stuckApproaching or stuckLeaving then
						cleanupCustomerRecord(bKey, wc, true)
					elseif wc.Phase == "SeatedWaiting" and wc.PatienceActive and not wc.IsServed and not wc.IsExpired then
						if underRaid then
							-- Freeze patience timer cleanly while customers duck under tables during a Night Mafia Raid!
							wc.PatienceExpiresAt += tickDt
							wc.PatienceTimeLabel.Text = "RAID PAUSED"
						else
							local rem = wc.PatienceExpiresAt - now
							if rem <= 0 then
								handleCustomerPatienceExpired(ownerPlr, wc)
							else
								local frac = math.clamp(rem / math.max(1, wc.PatienceTotal), 0, 1)
								wc.PatienceBarFill.Size = UDim2.fromScale(frac, 1)
								if rem <= cfg.CriticalThresholdSeconds then
									wc.PatienceBarFill.BackgroundColor3 = Color3.fromRGB(204, 48, 56)
									wc.PatienceTimeLabel.Text = string.format("HURRY! %ds", math.ceil(rem))
								elseif rem <= cfg.WarningThresholdSeconds then
									wc.PatienceBarFill.BackgroundColor3 = Color3.fromRGB(214, 152, 42)
									wc.PatienceTimeLabel.Text = string.format("WAIT %ds", math.ceil(rem))
								else
									wc.PatienceBarFill.BackgroundColor3 = Color3.fromRGB(56, 158, 102)
									wc.PatienceTimeLabel.Text = if wc.IsBeingCooked
										then string.format("COOKING %ds", math.ceil(rem))
										else string.format("WAIT %ds", math.ceil(rem))
								end
							end
						end
					end
				end
			end

			-- Keep velvet-rope waiting queue healthy & prune any stale/expired queued guests
			for bKey, qList in pairs(queuedCustomersByBase) do
				local underRaid = isBaseUnderRaid(bKey)
				for i = #qList, 1, -1 do
					local q = qList[i]
					if not q.Model.Parent or (q.Root and q.Root.Position.Y < -20) then
						table.remove(qList, i)
					elseif not underRaid and (now - q.JoinedAt) > 65 then
						table.remove(qList, i)
						if q.Model.Parent then
							q.Model:Destroy()
						end
					end
				end
			end
		end
	end)

	-- Live Walk-In Customer Loop (runs ONCE per occupied Co-op Base across HQ & Front Wood Pavilion Levels 1-15!)
	customerOrderThread = task.spawn(function()
		while isRunning do
			task.wait(3.2)
			if not isRunning then
				break
			end
			for _, slot in ipairs(BaseService.GetSlotOrder()) do
				local lead = BaseService.GetBaseLeadPlayer(slot)
				if lead then
					-- Self-healing watchdog: keep HQ physical tier, Host Podium, Chefs & Waiters visibly synced and healthy!
					syncRestaurantVisuals(lead, false)
					CrewService.EnsureCrewVisualsForSlot(slot, false)
					spawnWaitStaffForPlayer(lead, false)
					ensureHostStandForPlayer(lead)
					syncBaseKitchenBusyAttr(lead)

					if not isBaseUnderRaid(slot) then
						-- Promote queued velvet-rope guests into any open seats first!
						while promoteQueuedCustomer(lead) do
							-- loops cleanly until either queue is empty or all seats are filled
						end

						local wList = activeWalkingCustomers[slot]
						local curCount = if wList then #wList else 0
						local qList = queuedCustomersByBase[slot]
						local qCount = if qList then #qList else 0
						local maxGuests = getMaxCustomersForHQ(lead)
						if curCount < maxGuests then
							local hqLv = PlayerDataService.GetProfile(lead).RestaurantLevel or 1
							local waveCount = if hqLv >= 11 then 3 elseif hqLv >= 5 then 2 else 1
							local toSpawn = math.min(waveCount, maxGuests - curCount)
							for sIdx = 1, toSpawn do
								if sIdx == 1 then
									spawnSingleCityCustomer(lead, 190)
								else
									task.delay((sIdx - 1) * 0.75, function()
										local activePlr = BaseService.GetBaseLeadPlayer(slot)
										if isRunning and activePlr then
											spawnSingleCityCustomer(activePlr, 198 + sIdx * 10)
										end
									end)
								end
							end
						elseif qCount < MAX_HOST_QUEUE and math.random() < 0.55 then
							-- Restaurant full -> welcome additional guests into the Host Velvet-Rope Queue!
							tryEnqueueWaitingCustomer(lead, 196)
						end
						local urgent = findMostUrgentWaitingCustomer(lead, false)
						if urgent then
							local hasChef = CrewService.GetSlotCrewCount(slot) > 0
							local hasWaiter = CrewService.GetSlotWaiterCount(slot) > 0
							local hasProChef = false
							for _, m in ipairs(BaseService.GetBasePlayers(slot)) do
								if MonetizationService.HasPass(m, "MasterProChef") then
									hasProChef = true
									break
								end
							end
							if (hasChef and hasWaiter) or hasProChef then
								RestaurantService.ServeWaitingCustomerOrder(lead, nil)
							end
						end
					end
				end
			end
		end
	end)

	playerRemovingConn = Players.PlayerRemoving:Connect(function(player)
		-- Base-owned state is cleaned up in BaseService.OnBaseReleased ONLY when the last teammate leaves!
		if not BaseService.GetPlayerBaseSlot(player) then
			kitchens[player] = nil
			waitingOrders[player] = nil
			orderCounters[player] = nil
			receiptHistory[player] = nil
			specialtyCookCounts[player] = nil
			clearCustomersForKey(player)
			clearPlattersForKey(player)
		end
	end)

	SyndicateFamilyService.OnFamilyChanged(function()
		for _, p in ipairs(Players:GetPlayers()) do
			RestaurantService.PushStateToClient(p)
		end
	end)

	print("[Food Empire] RestaurantService started (Co-op Shared Kitchen/Orders, Customer Patience 15-20s, Anti-Blocking & HQ Upgrades ready)!")
end

function RestaurantService.Stop(): ()
	isRunning = false
	if customerOrderThread then
		task.cancel(customerOrderThread)
		customerOrderThread = nil
	end
	if patienceThread then
		task.cancel(patienceThread)
		patienceThread = nil
	end
	for _, conn in ipairs(promptConnections) do
		conn:Disconnect()
	end
	table.clear(promptConnections)
	if playerRemovingConn then
		playerRemovingConn:Disconnect()
		playerRemovingConn = nil
	end
	if unsubBase then unsubBase(); unsubBase = nil end
	if unsubBaseReleased then unsubBaseReleased(); unsubBaseReleased = nil end
	if unsubProfile then unsubProfile(); unsubProfile = nil end
	if unsubWarehouse then unsubWarehouse(); unsubWarehouse = nil end
	if unsubSector then unsubSector(); unsubSector = nil end
	if unsubShipments then unsubShipments(); unsubShipments = nil end
	if unsubTurf then unsubTurf(); unsubTurf = nil end
	for k in pairs(customerModels) do
		clearCustomersForKey(k)
	end
	for k in pairs(activeWalkingCustomers) do
		clearCustomersForKey(k)
	end
	for k in pairs(activeWaitStaff) do
		clearCustomersForKey(k)
	end
end

return RestaurantService
