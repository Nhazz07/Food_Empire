--!strict

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RestaurantExpansionBuilder = require("./RestaurantExpansionBuilder")
local CourierAlcoveBuilder = require("./CourierAlcoveBuilder")
local DayNightService = require("./DayNightService")

export type BaseSlot = "North" | "South" | "East" | "West"
export type BaseAssignedCallback = (player: Player, slot: BaseSlot) -> ()
export type BaseReleasedCallback = (slot: BaseSlot, leavingPlayer: Player, remainingCount: number) -> ()

local BaseService = {}

BaseService.MAX_PLAYERS_PER_BASE = 2

local SLOT_ORDER: { BaseSlot } = { "North", "South", "East", "West" }

local slotMembers: { [BaseSlot]: { Player } } = {
	North = {},
	South = {},
	East = {},
	West = {},
}
local playerSlots: { [Player]: BaseSlot } = {}
local baseDefenseTiers: { [BaseSlot]: number } = {
	North = 1,
	South = 1,
	East = 1,
	West = 1,
}
local baseInteriorFlags: { [BaseSlot]: { HasDualStove: boolean, HasVIPBooths: boolean } } = {
	North = { HasDualStove = false, HasVIPBooths = false },
	South = { HasDualStove = false, HasVIPBooths = false },
	East = { HasDualStove = false, HasVIPBooths = false },
	West = { HasDualStove = false, HasVIPBooths = false },
}

local listeners: { BaseAssignedCallback } = {}
local releaseListeners: { BaseReleasedCallback } = {}
local kickedCooldowns: { [string]: number } = {} -- key: userId .. "_" .. slot -> os.clock() expiry
local KICK_REJOIN_COOLDOWN_SEC = 30
local isRunning = false
local playerAddedConn: RBXScriptConnection? = nil
local playerRemovingConn: RBXScriptConnection? = nil
local charConnections: { [Player]: RBXScriptConnection } = {}
local turretThread: thread? = nil

function BaseService.GetSlotOrder(): { BaseSlot }
	return SLOT_ORDER
end

function BaseService.GetBaseModel(slot: BaseSlot): Model?
	if typeof(slot) ~= "string" then
		return nil
	end
	local map = workspace:FindFirstChild("FoodEmpireMap")
	local bases = if map then map:FindFirstChild("PlayerBases") else nil
	local direct = if bases then bases:FindFirstChild(slot .. "Base") else nil
	if direct and direct:IsA("Model") then
		return direct
	end
	for _, base in ipairs(CollectionService:GetTagged("PlayerBase")) do
		if base:IsA("Model") and base:IsDescendantOf(workspace) and base:GetAttribute("BaseSlot") == slot then
			return base
		end
	end
	return nil
end

function BaseService.GetPlayerBaseSlot(player: Player): BaseSlot?
	return playerSlots[player]
end

function BaseService.GetBasePlayers(slot: BaseSlot): { Player }
	local out: { Player } = {}
	local members = slotMembers[slot]
	if members then
		for _, p in ipairs(members) do
			if p.Parent then
				table.insert(out, p)
			end
		end
	end
	return out
end

function BaseService.GetBasePlayerCount(slot: BaseSlot): number
	return #BaseService.GetBasePlayers(slot)
end

function BaseService.GetBaseLeadPlayer(slot: BaseSlot): Player?
	local members = BaseService.GetBasePlayers(slot)
	return members[1]
end

function BaseService.GetTeammates(player: Player): { Player }
	local slot = playerSlots[player]
	if not slot then
		return {}
	end
	local out: { Player } = {}
	for _, p in ipairs(BaseService.GetBasePlayers(slot)) do
		if p ~= player then
			table.insert(out, p)
		end
	end
	return out
end

function BaseService.AreBaseTeammates(a: Player, b: Player): boolean
	if a == b then
		return true
	end
	local slotA = playerSlots[a]
	return slotA ~= nil and slotA == playerSlots[b]
end

function BaseService.GetBaseFactionId(slot: BaseSlot): string
	return "Base_" .. slot
end

function BaseService.GetPlayerFactionId(player: Player): string
	local slot = playerSlots[player]
	if slot then
		return "Base_" .. slot
	end
	local slotAttr = player:GetAttribute("BaseSlot")
	if typeof(slotAttr) == "string" and slotAttr ~= "" then
		return "Base_" .. slotAttr
	end
	return "Player_" .. tostring(player.UserId)
end

function BaseService.GetPlayersForFaction(factionId: string): { Player }
	local slotStr = string.match(factionId, "^Base_(%a+)$")
	if slotStr and slotMembers[slotStr :: BaseSlot] then
		return BaseService.GetBasePlayers(slotStr :: BaseSlot)
	end
	local uidStr = string.match(factionId, "^Player_(%d+)$")
	if uidStr then
		local p = Players:GetPlayerByUserId(tonumber(uidStr) or 0)
		if p then
			return { p }
		end
	end
	return {}
end

function BaseService.GetDefenseTier(slot: BaseSlot): number
	return baseDefenseTiers[slot] or 1
end

-- Builds a realistic 3D Dual-Barrel Automated Wall / Watchtower Defense Turret (matches the Empire UI turret icon!)
local function buildDefenseTurretModel(
	parent: Instance,
	name: string,
	baseCF: CFrame,
	tier: number,
	accentColor: Color3,
	scale: number
): Model
	local turret = Instance.new("Model")
	turret.Name = name

	local isT3 = (tier >= 3)
	local armorCol = if isT3 then Color3.fromRGB(34, 38, 48) else Color3.fromRGB(54, 60, 72)
	local barrelCol = Color3.fromRGB(28, 30, 36)
	local brassCol = if isT3 then Color3.fromRGB(224, 178, 72) else Color3.fromRGB(168, 134, 64)
	local opticCol = if isT3 then Color3.fromRGB(255, 76, 76) else Color3.fromRGB(255, 198, 62)

	local function addPart(pName: string, sz: Vector3, cf: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = pName
		p.Size = sz * scale
		p.CFrame = cf
		p.Color = col
		p.Material = mat
		if shape then p.Shape = shape end
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = turret
		return p
	end

	-- Heavy armored mount base & brass swivel collar
	addPart("MountPlate", Vector3.new(4.6, 0.7, 4.6), baseCF * CFrame.new(0, 0.35 * scale, 0), armorCol, Enum.Material.Metal, nil)
	addPart("Pedestal", Vector3.new(2.2, 3.6, 3.6), baseCF * CFrame.new(0, 1.6 * scale, 0) * CFrame.Angles(0, 0, math.rad(90)), armorCol, Enum.Material.Metal, Enum.PartType.Cylinder)
	addPart("BrassCollar", Vector3.new(0.45, 3.9, 3.9), baseCF * CFrame.new(0, 2.75 * scale, 0) * CFrame.Angles(0, 0, math.rad(90)), brassCol, Enum.Material.Metal, Enum.PartType.Cylinder)

	-- Rotating Turret Head Sub-Model (aims live toward approaching Mafia invaders!)
	local headModel = Instance.new("Model")
	headModel.Name = "TurretHead"
	headModel.Parent = turret

	local headCF = baseCF * CFrame.new(0, 3.95 * scale, 0)
	local function addHeadPart(pName: string, sz: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = pName
		p.Size = sz * scale
		p.CFrame = headCF * relCF
		p.Color = col
		p.Material = mat
		if shape then p.Shape = shape end
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = headModel
		return p
	end

	local housing = addHeadPart("Housing", Vector3.new(3.2, 2.3, 3.8), CFrame.new(0, 0, 0), armorCol, Enum.Material.Metal, nil)
	addHeadPart("TopCap", Vector3.new(2.8, 0.45, 3.2), CFrame.new(0, 1.32 * scale, 0), brassCol, Enum.Material.Metal, nil)

	-- Twin Steel Autocannon Barrels pointing forward along -Z!
	for _, xSide in ipairs({ -0.68, 0.68 }) do
		addHeadPart(
			if xSide < 0 then "BarrelL" else "BarrelR",
			Vector3.new(4.4, 0.56, 0.56),
			CFrame.new(xSide * scale, 0.1 * scale, -3.5 * scale) * CFrame.Angles(0, math.rad(90), 0),
			barrelCol,
			Enum.Material.Metal,
			Enum.PartType.Cylinder
		)
		addHeadPart(
			if xSide < 0 then "MuzzleCollarL" else "MuzzleCollarR",
			Vector3.new(0.45, 0.72, 0.72),
			CFrame.new(xSide * scale, 0.1 * scale, -5.55 * scale) * CFrame.Angles(0, math.rad(90), 0),
			brassCol,
			Enum.Material.Metal,
			Enum.PartType.Cylinder
		)
	end

	-- Muzzle reference node & glowing targeting sensor eye
	local muzzle = addHeadPart("MuzzlePoint", Vector3.new(0.45, 0.45, 0.45), CFrame.new(0, 0.1 * scale, -5.95 * scale), opticCol, Enum.Material.Neon, Enum.PartType.Ball)
	muzzle.Transparency = 1
	muzzle.CastShadow = false
	local flashLight = Instance.new("PointLight")
	flashLight.Name = "MuzzleLight"
	flashLight.Color = opticCol
	flashLight.Brightness = 0
	flashLight.Range = 22
	flashLight.Shadows = false
	flashLight.Parent = muzzle

	local optic = addHeadPart("TargetSensor", Vector3.new(0.9, 0.65, 0.32), CFrame.new(0, 0.68 * scale, -1.96 * scale), opticCol, Enum.Material.Neon, nil)
	optic.CastShadow = false
	local sensorGlow = Instance.new("PointLight")
	sensorGlow.Color = opticCol
	sensorGlow.Brightness = if isT3 then 1.3 else 0.9
	sensorGlow.Range = 16
	sensorGlow.Shadows = false
	sensorGlow.Parent = optic

	-- Tier 3 Armored Cheek Shields & Faction Trim Stripes!
	if isT3 then
		addHeadPart("ShieldL", Vector3.new(0.35, 2.5, 4.1), CFrame.new(-1.82 * scale, 0.05 * scale, -0.35 * scale), armorCol, Enum.Material.Metal, nil)
		addHeadPart("ShieldR", Vector3.new(0.35, 2.5, 4.1), CFrame.new(1.82 * scale, 0.05 * scale, -0.35 * scale), armorCol, Enum.Material.Metal, nil)
		addHeadPart("TrimL", Vector3.new(0.40, 0.32, 3.8), CFrame.new(-1.84 * scale, 0.85 * scale, -0.35 * scale), accentColor, Enum.Material.SmoothPlastic, nil)
		addHeadPart("TrimR", Vector3.new(0.40, 0.32, 3.8), CFrame.new(1.84 * scale, 0.85 * scale, -0.35 * scale), accentColor, Enum.Material.SmoothPlastic, nil)
	end

	headModel.PrimaryPart = housing
	turret.PrimaryPart = housing
	turret:SetAttribute("DefenseTier", tier)
	turret.Parent = parent
	return turret
end

local function syncDefenseVisuals(slot: BaseSlot, tier: number): ()
	local baseModel = BaseService.GetBaseModel(slot)
	if not baseModel then
		return
	end

	local defenses = baseModel:FindFirstChild("Defenses")
	if not defenses then
		return
	end

	local bp = baseModel:FindFirstChild("BasePivot") or baseModel.PrimaryPart
	local bCF = if bp and bp:IsA("BasePart") then bp.CFrame else baseModel:GetPivot()

	local tier2Folder = defenses:FindFirstChild("Tier2")
	if not tier2Folder then
		local f = Instance.new("Folder")
		f.Name = "Tier2"
		f.Parent = defenses
		tier2Folder = f
	end
	local tier3Folder = defenses:FindFirstChild("Tier3")
	if not tier3Folder then
		local f = Instance.new("Folder")
		f.Name = "Tier3"
		f.Parent = defenses
		tier3Folder = f
	end

	local accentAttr = baseModel:GetAttribute("AccentColor")
	local accentColor = if typeof(accentAttr) == "Color3" then accentAttr else Color3.fromRGB(224, 178, 72)

	-- Tier 2+: Mount 4 Corner Watchtower Dual-Barrel Turrets + 4 Perimeter Wall Turrets RIGHT ON YOUR WALLS!
	if tier2Folder then
		tier2Folder:ClearAllChildren()
		if tier >= 2 then
			-- 1. All 4 Corner Watchtower Turrets
			for _, desc in ipairs(defenses:GetDescendants()) do
				if desc.Name == "TurretMount" and desc:IsA("BasePart") then
					local outVec = Vector3.new(desc.Position.X - bCF.Position.X, 0, desc.Position.Z - bCF.Position.Z)
					local lookPt = desc.Position + (if outVec.Magnitude > 1 then outVec.Unit * 20 else bCF.LookVector * 20)
					local mountCF = CFrame.lookAt(desc.Position + Vector3.new(0, 0.4, 0), Vector3.new(lookPt.X, desc.Position.Y + 0.4, lookPt.Z))
					buildDefenseTurretModel(tier2Folder, "WatchtowerTurret", mountCF, tier, accentColor, 1.05)
				end
			end

			-- 2. 4 Perimeter Wall-Mounted Automated Turrets directly visible on your Front & Side Walls!
			local wallMounts: { { Name: string, RelPos: Vector3, LookRel: Vector3 } } = {
				{ Name = "WallTurret_FrontLeft",  RelPos = Vector3.new(-92, 9.8, 108), LookRel = Vector3.new(-92, 9.8, 148) },
				{ Name = "WallTurret_FrontRight", RelPos = Vector3.new(92, 9.8, 108),  LookRel = Vector3.new(92, 9.8, 148) },
				{ Name = "WallTurret_WestMid",    RelPos = Vector3.new(-164, 9.8, -20), LookRel = Vector3.new(-204, 9.8, -20) },
				{ Name = "WallTurret_EastMid",    RelPos = Vector3.new(164, 9.8, -20),  LookRel = Vector3.new(204, 9.8, -20) },
			}
			for _, wm in ipairs(wallMounts) do
				local worldPos = bCF:PointToWorldSpace(wm.RelPos)
				local worldLook = bCF:PointToWorldSpace(wm.LookRel)
				local turretCF = CFrame.lookAt(worldPos, worldLook)
				buildDefenseTurretModel(tier2Folder, wm.Name, turretCF, tier, accentColor, 0.92)
			end
		end
	end

	-- Tier 3: Fortified Perimeter Wall Security Rails + Twin Front-Gate Sentinel Turrets + Brass Gate Defense Crest!
	if tier3Folder then
		tier3Folder:ClearAllChildren()
		if tier >= 3 then
			-- 1. Twin Front-Gate Sentinel Autocannons guarding the main base entrance!
			for _, gx in ipairs({ -24, 24 }) do
				local gPos = bCF:PointToWorldSpace(Vector3.new(gx, 23.6, 108))
				local gLook = bCF:PointToWorldSpace(Vector3.new(gx, 23.6, 150))
				buildDefenseTurretModel(tier3Folder, if gx < 0 then "GateTurret_L" else "GateTurret_R", CFrame.lookAt(gPos, gLook), 3, accentColor, 0.96)
			end

			-- 2. Fortified Armored Steel & Illuminated Brass Security Rails running visibly along EVERY perimeter wall!
			local function addWallRail(rName: string, sz: Vector3, relPos: Vector3, col: Color3, mat: Enum.Material): ()
				local p = Instance.new("Part")
				p.Name = rName
				p.Size = sz
				p.CFrame = bCF * CFrame.new(relPos)
				p.Color = col
				p.Material = mat
				p.Anchored = true
				p.CanCollide = false
				p.CanQuery = false
				p.CastShadow = false
				p.Parent = tier3Folder
			end

			local steelCol = Color3.fromRGB(40, 44, 54)
			local brassCol = Color3.fromRGB(232, 188, 76)
			-- Front Left & Front Right fortified rails
			for _, sx in ipairs({ -94, 94 }) do
				addWallRail("FortifiedBar_Front", Vector3.new(134, 0.55, 0.55), Vector3.new(sx, 12.6, 108), steelCol, Enum.Material.Metal)
				addWallRail("DefenseWire_Front",  Vector3.new(134, 0.24, 0.24), Vector3.new(sx, 13.4, 108), brassCol, Enum.Material.Neon)
			end
			-- West & East side wall fortified rails (West rail splits cleanly around the Left Moto Gate at Z = -111.5..-92.5!)
			addWallRail("FortifiedBar_SideEast", Vector3.new(0.55, 0.55, 270), Vector3.new(164, 12.6, -32), steelCol, Enum.Material.Metal)
			addWallRail("DefenseWire_SideEast",  Vector3.new(0.24, 0.24, 270), Vector3.new(164, 13.4, -32), brassCol, Enum.Material.Neon)
			addWallRail("FortifiedBar_SideWestN", Vector3.new(0.55, 0.55, 58),  Vector3.new(-164, 12.6, -142), steelCol, Enum.Material.Metal)
			addWallRail("DefenseWire_SideWestN",  Vector3.new(0.24, 0.24, 58),  Vector3.new(-164, 13.4, -142), brassCol, Enum.Material.Neon)
			addWallRail("FortifiedBar_SideWestS", Vector3.new(0.55, 0.55, 198), Vector3.new(-164, 12.6, 8),    steelCol, Enum.Material.Metal)
			addWallRail("DefenseWire_SideWestS",  Vector3.new(0.24, 0.24, 198), Vector3.new(-164, 13.4, 8),    brassCol, Enum.Material.Neon)
			-- Back wall fortified rails
			addWallRail("FortifiedBar_Back", Vector3.new(318, 0.55, 0.55), Vector3.new(0, 12.6, -172), steelCol, Enum.Material.Metal)
			addWallRail("DefenseWire_Back",  Vector3.new(318, 0.24, 0.24), Vector3.new(0, 13.4, -172), brassCol, Enum.Material.Neon)

			-- 3. Armored Brass Gate Defense Crest over GrandFrontGate
			local gate = defenses:FindFirstChild("GrandFrontGate", true)
			local archLintel = if gate then gate:FindFirstChild("ArchLintel") else nil
			if archLintel and archLintel:IsA("BasePart") then
				local crest = Instance.new("Part")
				crest.Name = "EmperorShieldCrest"
				crest.Size = Vector3.new(22, 1.4, 1.6)
				crest.CFrame = archLintel.CFrame * CFrame.new(0, 3.0, 0)
				crest.Color = brassCol
				crest.Material = Enum.Material.Neon
				crest.Anchored = true
				crest.CanCollide = false
				crest.CastShadow = false
				crest.Parent = tier3Folder
			end
		end
	end
end

function BaseService.SetDefenseTier(slot: BaseSlot, tier: number): ()
	local clamped = math.clamp(tier, 1, 3)
	baseDefenseTiers[slot] = clamped

	local baseModel = BaseService.GetBaseModel(slot)
	if baseModel then
		baseModel:SetAttribute("DefenseTier", clamped)
	end

	syncDefenseVisuals(slot, clamped)
end

function BaseService.OnBaseAssigned(callback: BaseAssignedCallback): () -> ()
	table.insert(listeners, callback)
	return function()
		local idx = table.find(listeners, callback)
		if idx then
			table.remove(listeners, idx)
		end
	end
end

function BaseService.OnBaseReleased(callback: BaseReleasedCallback): () -> ()
	table.insert(releaseListeners, callback)
	return function()
		local idx = table.find(releaseListeners, callback)
		if idx then
			table.remove(releaseListeners, idx)
		end
	end
end

function BaseService.GetSpawnCFrameForPlayer(player: Player): CFrame?
	local slot = playerSlots[player]
	if not slot then
		return nil
	end

	local baseModel = BaseService.GetBaseModel(slot)
	if not baseModel then
		return nil
	end

	local members = BaseService.GetBasePlayers(slot)
	local memberIndex = table.find(members, player) or 1
	local infra = baseModel:FindFirstChild("BaseCoopInfrastructure")
	local coopPadName = if memberIndex == 1 then "CoopSpawn_1" else "CoopSpawn_2"
	local coopPad = if infra then infra:FindFirstChild(coopPadName) else nil
	if coopPad and coopPad:IsA("BasePart") then
		return coopPad.CFrame + Vector3.new(0, 4.5, 0)
	end

	local spawnPart = baseModel:FindFirstChild("BaseSpawn")
	if not spawnPart or not spawnPart:IsA("BasePart") then
		return nil
	end

	local sideOffset = if memberIndex == 1 then -11 else 11
	return (spawnPart.CFrame * CFrame.new(sideOffset, 0, 0)) + Vector3.new(0, 5.0, 0)
end

local function teleportToBaseSpawn(player: Player, character: Model): ()
	local spawnCF = BaseService.GetSpawnCFrameForPlayer(player)
	if not spawnCF then
		return
	end

	local root = character:WaitForChild("HumanoidRootPart", 5)
	if root and root:IsA("BasePart") then
		task.spawn(function()
			pcall(function()
				player:RequestStreamAroundAsync(spawnCF.Position)
			end)
			if character.Parent then
				character:PivotTo(spawnCF)
			end
		end)
	end
end

local function updateGateOwnerSign(slot: BaseSlot): ()
	local baseModel = BaseService.GetBaseModel(slot)
	if not baseModel then
		return
	end
	local gate = baseModel:FindFirstChild("GrandFrontGate", true)
	local crest = if gate then gate:FindFirstChild("ArchTeamCrest") else nil
	if not crest or not crest:IsA("BasePart") then
		return
	end

	local gui = crest:FindFirstChild("BaseOwnerGui")
	local label: TextLabel
	if gui and gui:IsA("SurfaceGui") then
		local existing = gui:FindFirstChildOfClass("TextLabel")
		if existing then
			label = existing
		else
			label = Instance.new("TextLabel")
			label.Size = UDim2.fromScale(1, 1)
			label.BackgroundTransparency = 1
			label.Font = Enum.Font.GothamBlack
			label.TextScaled = true
			label.TextColor3 = Color3.new(1, 1, 1)
			label.TextStrokeTransparency = 0.25
			label.Parent = gui
		end
	else
		local newGui = Instance.new("SurfaceGui")
		newGui.Name = "BaseOwnerGui"
		newGui.Face = Enum.NormalId.Back
		newGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		newGui.PixelsPerStud = 35
		newGui.Parent = crest

		label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBlack
		label.TextScaled = true
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextStrokeTransparency = 0.25
		label.Parent = newGui
	end

	local members = BaseService.GetBasePlayers(slot)
	if #members >= 2 then
		label.Text = string.format("%s & %s (CO-OP 2/2)", string.upper(members[1].DisplayName), string.upper(members[2].DisplayName))
	elseif #members == 1 then
		label.Text = string.format("%s'S EMPIRE (1/2)", string.upper(members[1].DisplayName))
	else
		label.Text = string.format("%s CO-OP BASE (0/2)", string.upper(slot))
	end
end

local function syncBaseTeamAttributes(slot: BaseSlot): ()
	local members = BaseService.GetBasePlayers(slot)
	local baseModel = BaseService.GetBaseModel(slot)
	if baseModel then
		baseModel:SetAttribute("OwnerUserId", if members[1] then members[1].UserId else nil)
		baseModel:SetAttribute("CoopCount", #members)
		local idParts: { string } = {}
		for _, m in ipairs(members) do
			table.insert(idParts, tostring(m.UserId))
		end
		baseModel:SetAttribute("CoopMemberIds", table.concat(idParts, ","))
	end

	for idx, m in ipairs(members) do
		m:SetAttribute("BaseSlot", slot)
		m:SetAttribute("BaseFactionId", "Base_" .. slot)
		m:SetAttribute("BaseMemberIndex", idx)
		local partner = if idx == 1 then members[2] else members[1]
		m:SetAttribute("CoopPartnerName", if partner then partner.DisplayName else "")
		m:SetAttribute("BaseTeamCount", #members)
	end

	updateGateOwnerSign(slot)
end

type RestaurantThemeSpec = {
	BrandTitle: string,
	BrandSub: string,
	WainscotColor: Color3,
	WainscotMat: Enum.Material,
	UpperWallColor: Color3,
	UpperWallMat: Enum.Material,
	WoodTrimColor: Color3,
	FloorColor: Color3,
	FloorMat: Enum.Material,
	KitchenFloorColor: Color3,
	AwningPrimary: Color3,
	AwningSecondary: Color3,
	SeatColor: Color3,
	TableColor: Color3,
	BrassAccent: Color3,
}

local RESTAURANT_THEMES: { [BaseSlot]: RestaurantThemeSpec } = {
	East = {
		BrandTitle = "KUROSHIO OMAKASE & IZAKAYA",
		BrandSub = "HARBOR SEAFOOD GRILL  |  TEPPANYAKI & SASHIMI",
		WainscotColor = Color3.fromRGB(38, 42, 48),
		WainscotMat = Enum.Material.Slate,
		UpperWallColor = Color3.fromRGB(30, 28, 27),
		UpperWallMat = Enum.Material.WoodPlanks,
		WoodTrimColor = Color3.fromRGB(132, 94, 58),
		FloorColor = Color3.fromRGB(118, 84, 54),
		FloorMat = Enum.Material.WoodPlanks,
		KitchenFloorColor = Color3.fromRGB(44, 48, 54),
		AwningPrimary = Color3.fromRGB(28, 52, 76),
		AwningSecondary = Color3.fromRGB(228, 224, 214),
		SeatColor = Color3.fromRGB(34, 44, 58),
		TableColor = Color3.fromRGB(142, 102, 64),
		BrassAccent = Color3.fromRGB(176, 144, 82),
	},
	West = {
		BrandTitle = "TRATTORIA CORLEONE CHOPHOUSE",
		BrandSub = "WOOD-AGED STEAKS  |  VINTAGE CELLAR & ESPRESSO",
		WainscotColor = Color3.fromRGB(92, 34, 32),
		WainscotMat = Enum.Material.Brick,
		UpperWallColor = Color3.fromRGB(186, 172, 152),
		UpperWallMat = Enum.Material.Slate,
		WoodTrimColor = Color3.fromRGB(58, 34, 24),
		FloorColor = Color3.fromRGB(116, 76, 48),
		FloorMat = Enum.Material.WoodPlanks,
		KitchenFloorColor = Color3.fromRGB(58, 54, 52),
		AwningPrimary = Color3.fromRGB(116, 26, 32),
		AwningSecondary = Color3.fromRGB(234, 226, 212),
		SeatColor = Color3.fromRGB(108, 26, 32),
		TableColor = Color3.fromRGB(68, 42, 28),
		BrassAccent = Color3.fromRGB(172, 138, 74),
	},
	North = {
		BrandTitle = "LE NOIR IMPERIAL BRASSERIE",
		BrandSub = "PARISIENNE FINE DINING  |  RAW BAR & LOUNGE",
		WainscotColor = Color3.fromRGB(22, 24, 30),
		WainscotMat = Enum.Material.Marble,
		UpperWallColor = Color3.fromRGB(24, 44, 38),
		UpperWallMat = Enum.Material.SmoothPlastic,
		WoodTrimColor = Color3.fromRGB(158, 128, 72),
		FloorColor = Color3.fromRGB(118, 86, 58),
		FloorMat = Enum.Material.Wood,
		KitchenFloorColor = Color3.fromRGB(36, 40, 46),
		AwningPrimary = Color3.fromRGB(24, 54, 44),
		AwningSecondary = Color3.fromRGB(226, 220, 206),
		SeatColor = Color3.fromRGB(28, 62, 48),
		TableColor = Color3.fromRGB(218, 214, 206),
		BrassAccent = Color3.fromRGB(184, 152, 86),
	},
	South = {
		BrandTitle = "EL CARTEL ASADOR & SMOKEHOUSE",
		BrandSub = "MESQUITE PARILLA GRILL  |  OPEN HEARTH & CANTINA",
		WainscotColor = Color3.fromRGB(114, 54, 38),
		WainscotMat = Enum.Material.Brick,
		UpperWallColor = Color3.fromRGB(172, 148, 122),
		UpperWallMat = Enum.Material.Cobblestone,
		WoodTrimColor = Color3.fromRGB(64, 42, 28),
		FloorColor = Color3.fromRGB(122, 82, 52),
		FloorMat = Enum.Material.WoodPlanks,
		KitchenFloorColor = Color3.fromRGB(62, 54, 48),
		AwningPrimary = Color3.fromRGB(132, 42, 30),
		AwningSecondary = Color3.fromRGB(228, 218, 202),
		SeatColor = Color3.fromRGB(84, 46, 30),
		TableColor = Color3.fromRGB(96, 62, 38),
		BrassAccent = Color3.fromRGB(164, 126, 68),
	},
}

local function applyDistinctRestaurantTheme(slot: BaseSlot): ()
	local baseModel = BaseService.GetBaseModel(slot)
	local hq = if baseModel then baseModel:FindFirstChild("RestaurantHQ") else nil
	if not hq or not hq:IsA("Model") or not hq.PrimaryPart then
		return
	end

	local theme = RESTAURANT_THEMES[slot] or RESTAURANT_THEMES.East
	local hqCF = hq.PrimaryPart.CFrame

	-- 1. Restyle existing BistroArchitecture & InteriorFurniture parts to match this restaurant's unique vibe!
	local arch = hq:FindFirstChild("BistroArchitecture")
	if arch then
		for _, p in ipairs(arch:GetDescendants()) do
			if p:IsA("BasePart") then
				local n = p.Name
				if string.find(n, "Brick") then
					p.Color = theme.WainscotColor
					p.Material = theme.WainscotMat
				elseif string.find(n, "Stucco") or string.find(n, "MidL") or string.find(n, "MidR") or n == "UpperFrontWall" then
					p.Color = theme.UpperWallColor
					p.Material = theme.UpperWallMat
				elseif n == "DiningFloor" then
					p.Color = theme.FloorColor
					p.Material = theme.FloorMat
				elseif n == "KitchenTileFloor" then
					p.Color = theme.KitchenFloorColor
					p.Material = Enum.Material.Slate
				elseif string.find(n, "Pilaster") or n == "StoryBelt" or string.find(n, "DoorPillar") or n == "DoorTransom" or n == "RoofEaves" or n == "RoofRidgeCap" or n == "SignFacadeBox" then
					p.Color = theme.WoodTrimColor
					p.Material = Enum.Material.Wood
				elseif string.find(n, "Shutter") or n == "RoofFascia" or n == "SignTopTrim" then
					p.Color = theme.AwningPrimary
					p.Material = Enum.Material.Metal
				elseif string.find(n, "AwningStripe_") then
					local idx = tonumber(string.match(n, "_(%d+)$") or "1") or 1
					p.Color = if idx % 2 == 1 then theme.AwningPrimary else theme.AwningSecondary
				elseif string.find(n, "AwningValance_") then
					local idx = tonumber(string.match(n, "_(%d+)$") or "1") or 1
					p.Color = if idx % 2 == 1 then theme.AwningPrimary else theme.AwningSecondary
				elseif n == "RestaurantMarquee" then
					p.Color = Color3.fromRGB(16, 18, 22)
					for _, gui in ipairs(p:GetChildren()) do
						if gui:IsA("SurfaceGui") then
							gui:Destroy()
						end
					end
					for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
						local sgui = Instance.new("SurfaceGui")
						sgui.Name = "BrandMarqueeGui"
						sgui.Face = face
						sgui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
						sgui.PixelsPerStud = 30
						sgui.Parent = p

						local bg = Instance.new("Frame")
						bg.Size = UDim2.fromScale(1, 1)
						bg.BackgroundColor3 = Color3.fromRGB(14, 16, 20)
						bg.BorderSizePixel = 0
						bg.Parent = sgui

						local bar = Instance.new("Frame")
						bar.Size = UDim2.new(1, 0, 0, 5)
						bar.BackgroundColor3 = theme.BrassAccent
						bar.BorderSizePixel = 0
						bar.Parent = bg

						local t1 = Instance.new("TextLabel")
						t1.Position = UDim2.new(0.03, 0, 0.12, 0)
						t1.Size = UDim2.new(0.94, 0, 0.46, 0)
						t1.BackgroundTransparency = 1
						t1.Font = Enum.Font.GothamBlack
						t1.TextScaled = true
						t1.Text = theme.BrandTitle
						t1.TextColor3 = Color3.fromRGB(238, 234, 224)
						t1.Parent = bg

						local t2 = Instance.new("TextLabel")
						t2.Position = UDim2.new(0.04, 0, 0.60, 0)
						t2.Size = UDim2.new(0.92, 0, 0.28, 0)
						t2.BackgroundTransparency = 1
						t2.Font = Enum.Font.GothamBold
						t2.TextScaled = true
						t2.Text = theme.BrandSub
						t2.TextColor3 = theme.BrassAccent
						t2.Parent = bg
					end
				end
			end
		end
	end

	local furn = hq:FindFirstChild("InteriorFurniture")
	if furn then
		for _, p in ipairs(furn:GetDescendants()) do
			if p:IsA("BasePart") then
				if p.Name == "Seat" then
					p.Color = theme.SeatColor
					p.Material = Enum.Material.Leather
				elseif string.find(p.Name, "InTable_") then
					p.Color = theme.TableColor
					p.Material = if slot == "North" then Enum.Material.Marble else Enum.Material.Wood
				elseif p.Name == "KitchenBackCounter" or p.Name == "RangeHood" then
					p.Color = Color3.fromRGB(72, 76, 84)
					p.Material = Enum.Material.Metal
				elseif p.Name == "PendantBulb" then
					p.Color = Color3.fromRGB(255, 224, 152)
					p.Material = Enum.Material.Neon
					p:SetAttribute("KeepAlwaysOn", true)
					local existingPl = p:FindFirstChildOfClass("PointLight")
					if not existingPl then
						local pl = Instance.new("PointLight")
						pl.Color = Color3.fromRGB(255, 218, 154)
						pl.Brightness = 0.68
						pl.Range = 30
						pl.Shadows = false
						pl:SetAttribute("KeepAlwaysOn", true)
						pl.Parent = p
					else
						existingPl.Color = Color3.fromRGB(255, 218, 154)
						existingPl.Brightness = 0.68
						existingPl.Range = 30
						existingPl:SetAttribute("KeepAlwaysOn", true)
					end
				end
			end
		end
	end

	-- 2. Transform the plain orange CookingStation block, ServeCounter & neon UpgradePad into realistic commercial fixtures!
	local anchors = hq:FindFirstChild("Anchors")
	if anchors then
		local cookPart = anchors:FindFirstChild("CookingStation")
		if cookPart and cookPart:IsA("BasePart") then
			cookPart.Color = Color3.fromRGB(46, 50, 58)
			cookPart.Material = Enum.Material.Metal
			cookPart.Size = Vector3.new(10.2, 3.2, 5.6)
			cookPart.CFrame = hqCF * CFrame.new(-18.8, 2.2, -20.8)
		end

		local servePart = anchors:FindFirstChild("ServeCounter")
		if servePart and servePart:IsA("BasePart") then
			servePart.Color = theme.WoodTrimColor
			servePart.Material = Enum.Material.Wood
			servePart.Size = Vector3.new(11.6, 4.5, 4.5)
			servePart.CFrame = hqCF * CFrame.new(22.5, 2.9, 26.8)
		end

		local upgPart = anchors:FindFirstChild("UpgradePad")
		if upgPart and upgPart:IsA("BasePart") then
			upgPart.Color = Color3.fromRGB(32, 35, 42)
			upgPart.Material = Enum.Material.Slate
			upgPart.Size = Vector3.new(7.2, 0.22, 7.2)
			upgPart.CFrame = hqCF * CFrame.new(-21.0, 0.72, 27.2)
		end
	end

	-- 3. Build detailed Custom Interior Architecture & Commercial Kitchen Range inside CustomVibeDecor
	local oldDecor = hq:FindFirstChild("CustomVibeDecor")
	if oldDecor then
		oldDecor:Destroy()
	end
	local decor = Instance.new("Folder")
	decor.Name = "CustomVibeDecor"

	local function dPart(
		name: string,
		sz: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		shape: Enum.PartType?,
		collide: boolean?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = sz
		p.CFrame = hqCF * relCF
		p.Color = col
		p.Material = mat
		if shape then
			p.Shape = shape
		end
		p.Anchored = true
		p.CanCollide = if collide == nil then false else collide
		p.CanTouch = false
		p.CanQuery = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = decor
		return p
	end

	local steel = Color3.fromRGB(148, 154, 164)
	local darkSteel = Color3.fromRGB(36, 40, 46)
	local castIron = Color3.fromRGB(24, 26, 30)
	local copper = Color3.fromRGB(184, 108, 64)
	local marble = Color3.fromRGB(226, 222, 214)
	local ember = Color3.fromRGB(238, 112, 44)

	-- 3A. Gleaming Stainless Steel Commercial Range on top of pushed-back CookingStation (-18.8, 2.2, -20.8)
	local brightSteel = Color3.fromRGB(196, 204, 216)
	local brushedBody = Color3.fromRGB(168, 176, 188)
	local flameOrange = Color3.fromRGB(255, 148, 36)
	local r1X, r1Z = -18.8, -20.8
	dPart("RangeBodyFront", Vector3.new(10.4, 3.2, 5.8), CFrame.new(r1X, 2.25, r1Z), brushedBody, Enum.Material.Metal, nil, false)
	dPart("RangeCounterTop", Vector3.new(10.8, 0.34, 6.2), CFrame.new(r1X, 3.96, r1Z), brightSteel, Enum.Material.Metal, nil, false)
	dPart("RangeBacksplash", Vector3.new(10.8, 2.0, 0.36), CFrame.new(r1X, 5.05, r1Z - 2.9), brightSteel, Enum.Material.Metal, nil, false)
	dPart("RangeControlStrip", Vector3.new(10.5, 0.65, 0.28), CFrame.new(r1X, 3.52, r1Z + 2.95), Color3.fromRGB(48, 54, 66), Enum.Material.Metal, nil, false)
	-- Wide Commercial Oven Doors with Glowing Viewing Windows & Brushed Stainless Tubular Handles
	for _, ox in ipairs({ r1X - 2.5, r1X + 2.5 }) do
		dPart("OvenDoor", Vector3.new(4.3, 2.2, 0.22), CFrame.new(ox, 2.0, r1Z + 2.92), brightSteel, Enum.Material.Metal, nil, false)
		dPart("OvenWindow", Vector3.new(3.1, 1.15, 0.26), CFrame.new(ox, 1.85, r1Z + 2.96), Color3.fromRGB(255, 174, 82), Enum.Material.Neon, nil, false)
		dPart("OvenWindowGlass", Vector3.new(3.2, 1.22, 0.28), CFrame.new(ox, 1.85, r1Z + 2.99), Color3.fromRGB(28, 22, 18), Enum.Material.Glass, nil, false)
		dPart("OvenHandle", Vector3.new(3.6, 0.18, 0.32), CFrame.new(ox, 2.86, r1Z + 3.16), brightSteel, Enum.Material.Metal, nil, false)
	end

	-- 4 Heavy Cast-Iron Gas Burners with Glowing Orange Flame Rings + Copper Sauté Skillets & Stockpot!
	for _, bx in ipairs({ r1X - 3.7, r1X - 0.7 }) do
		for _, bz in ipairs({ r1Z - 1.2, r1Z + 1.2 }) do
			dPart("BurnerGrate", Vector3.new(2.2, 0.22, 2.2), CFrame.new(bx, 4.18, bz), castIron, Enum.Material.Metal, nil, false)
			dPart("BurnerFlame", Vector3.new(0.16, 1.45, 1.45), CFrame.new(bx, 4.18, bz) * CFrame.Angles(0, 0, math.rad(90)), flameOrange, Enum.Material.Neon, Enum.PartType.Cylinder, false)
		end
	end
	dPart("CopperStockPot", Vector3.new(1.45, 1.65, 1.65), CFrame.new(r1X - 3.7, 4.98, r1Z - 1.2) * CFrame.Angles(0, 0, math.rad(90)), copper, Enum.Material.Metal, Enum.PartType.Cylinder, false)
	dPart("StockPotSauce", Vector3.new(0.18, 1.45, 1.45), CFrame.new(r1X - 3.7, 5.66, r1Z - 1.2) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(246, 188, 62), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, false)
	dPart("SauteSkillet", Vector3.new(0.38, 1.75, 1.75), CFrame.new(r1X - 0.7, 4.44, r1Z + 1.2) * CFrame.Angles(0, 0, math.rad(90)), castIron, Enum.Material.Metal, Enum.PartType.Cylinder, false)
	dPart("SkilletHandle", Vector3.new(0.22, 0.22, 1.6), CFrame.new(r1X - 0.7, 4.55, r1Z + 2.65) * CFrame.Angles(math.rad(12), 0, 0), brightSteel, Enum.Material.Metal, nil, false)
	-- Steel Teppanyaki / Plancha Flat Griddle + Sizzling Steaks + Hardwood Prep Board
	dPart("TeppanyakiPlancha", Vector3.new(3.6, 0.22, 3.8), CFrame.new(r1X + 2.9, 4.18, r1Z - 0.5), Color3.fromRGB(82, 88, 98), Enum.Material.Metal, nil, false)
	dPart("GriddleSteak1", Vector3.new(1.1, 0.22, 0.8), CFrame.new(r1X + 2.4, 4.38, r1Z - 1.0), Color3.fromRGB(122, 54, 34), Enum.Material.Slate, nil, false)
	dPart("GriddleButter1", Vector3.new(0.30, 0.14, 0.30), CFrame.new(r1X + 2.4, 4.53, r1Z - 1.0), Color3.fromRGB(246, 224, 118), Enum.Material.SmoothPlastic, nil, false)
	dPart("GriddleSteak2", Vector3.new(1.1, 0.22, 0.8), CFrame.new(r1X + 3.5, 4.38, r1Z + 0.1), Color3.fromRGB(134, 62, 38), Enum.Material.Slate, nil, false)
	dPart("PrepCuttingBoard", Vector3.new(2.6, 0.18, 1.6), CFrame.new(r1X + 2.9, 4.18, r1Z + 2.1), Color3.fromRGB(168, 124, 78), Enum.Material.Wood, nil, false)

	-- 6 Sculpted Chrome Rotary Control Knobs along front strip
	for kx = r1X - 4.0, r1X + 4.0, 1.3 do
		dPart("RangeKnob", Vector3.new(0.26, 0.34, 0.34), CFrame.new(kx, 3.52, r1Z + 3.12) * CFrame.Angles(0, math.rad(90), 0), brightSteel, Enum.Material.Metal, Enum.PartType.Cylinder, false)
	end

	-- Commercial Overhead Island Exhaust Canopy Hood + Twin Flue Ducts (flush to 21.2 ceiling after +5.5 lift!)
	local hood = dPart("IslandExhaustHood", Vector3.new(10.8, 2.2, 6.4), CFrame.new(r1X, 11.2, r1Z), darkSteel, Enum.Material.Metal, nil, false)
	dPart("HoodBrassTrim", Vector3.new(10.8, 0.24, 6.52), CFrame.new(r1X, 10.15, r1Z), theme.BrassAccent, Enum.Material.Metal, nil, false)
	local hoodGlow = dPart("HoodTaskLight", Vector3.new(9.0, 0.16, 1.4), CFrame.new(r1X, 10.02, r1Z), Color3.fromRGB(255, 228, 168), Enum.Material.Neon, nil, false)
	hoodGlow:SetAttribute("KeepAlwaysOn", true)
	dPart("HoodDuctL", Vector3.new(1.6, 3.6, 1.6), CFrame.new(r1X - 2.6, 13.8, r1Z), steel, Enum.Material.Metal, nil, false)
	dPart("HoodDuctR", Vector3.new(1.6, 3.6, 1.6), CFrame.new(r1X + 2.6, 13.8, r1Z), steel, Enum.Material.Metal, nil, false)
	local hoodLight = Instance.new("PointLight")
	hoodLight.Color = Color3.fromRGB(255, 224, 172)
	hoodLight.Brightness = 0.78
	hoodLight.Range = 26
	hoodLight.Shadows = false
	hoodLight:SetAttribute("KeepAlwaysOn", true)
	hoodLight.Parent = hood

	-- Commercial Back-Wall Double-Door Reach-In Fridge (between Bakery & Cooking Line at -24.6) + Tiered Prep Shelves (-16.2)
	dPart("BackFridgeUnit", Vector3.new(5.0, 7.8, 3.0), CFrame.new(-24.6, 4.6, -27.8), steel, Enum.Material.Metal, nil, false)
	dPart("FridgeDoorSplit", Vector3.new(0.14, 6.2, 0.12), CFrame.new(-24.6, 4.2, -26.25), darkSteel, Enum.Material.Metal, nil, false)
	dPart("FridgeTopGrille", Vector3.new(4.7, 1.15, 0.18), CFrame.new(-24.6, 7.8, -26.25), darkSteel, Enum.Material.Metal, nil, false)
	for _, fhx in ipairs({ -25.05, -24.15 }) do
		dPart("FridgeHandle", Vector3.new(0.14, 2.8, 0.24), CFrame.new(fhx, 4.6, -26.12), brightSteel, Enum.Material.Metal, nil, false)
	end
	local fLed = dPart("FridgeTempLED", Vector3.new(0.9, 0.34, 0.08), CFrame.new(-23.0, 7.8, -26.14), Color3.fromRGB(92, 244, 168), Enum.Material.Neon, nil, false)
	fLed:SetAttribute("KeepAlwaysOn", true)

	dPart("PassShelfLower", Vector3.new(11.0, 0.25, 2.2), CFrame.new(-16.2, 5.8, -28.0), steel, Enum.Material.Metal, nil, false)
	dPart("PassShelfUpper", Vector3.new(11.0, 0.25, 2.2), CFrame.new(-16.2, 8.2, -28.0), steel, Enum.Material.Metal, nil, false)
	for px = -20.2, -12.2, 2.65 do
		dPart("StackedPlates", Vector3.new(0.65, 1.30, 1.30), CFrame.new(px, 6.25, -28.0) * CFrame.Angles(0, 0, math.rad(90)), marble, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, false)
		dPart("HangingCopperPan", Vector3.new(0.24, 1.25, 1.25), CFrame.new(px, 9.5, -28.6), copper, Enum.Material.Metal, Enum.PartType.Cylinder, false)
	end

	-- ServeCounter Marble Top Slab & Brass Trim (aligned symmetrically on right patio deck X=+22.5, Z=+26.8 -> clear of Portico Column & Patio Table!)
	dPart("ServeCounterTop", Vector3.new(12.0, 0.32, 4.9), CFrame.new(22.5, 5.22, 26.8), marble, Enum.Material.Marble, nil, false)
	dPart("ServeBrassTrim", Vector3.new(12.1, 0.22, 5.0), CFrame.new(22.5, 3.2, 26.8), theme.BrassAccent, Enum.Material.Metal, nil, false)
	dPart("UpgradePadRim", Vector3.new(7.6, 0.14, 7.6), CFrame.new(-21.0, 0.68, 27.2), theme.BrassAccent, Enum.Material.Metal, nil, false)

	-- 3B. Architectural Ceiling Rafters & Open Brass Crown Collars (lets glowing PendantBulbs shine downward — ZERO black boxes!)
	for rz = -24, 12, 9 do
		dPart("CeilingRafter", Vector3.new(72.0, 0.85, 1.1), CFrame.new(0, 14.8, rz), theme.WoodTrimColor, Enum.Material.Wood, nil, false)
	end
	for _, lx in ipairs({ -22.0, 0.0, 20.0 }) do
		for _, lz in ipairs({ -14.0, 4.0 }) do
			dPart("LanternCollar", Vector3.new(0.45, 2.6, 2.6), CFrame.new(lx, 11.75, lz) * CFrame.Angles(0, 0, math.rad(90)), theme.BrassAccent, Enum.Material.Metal, Enum.PartType.Cylinder, false)
			dPart("LanternRosette", Vector3.new(0.32, 1.35, 1.35), CFrame.new(lx, 15.15, lz) * CFrame.Angles(0, 0, math.rad(90)), theme.BrassAccent, Enum.Material.Metal, Enum.PartType.Cylinder, false)
		end
	end

	-- 3C. Theme-Specific Signature Cocktail/Tasting Bar (Front-East Alcove X=+31.8, Z=+11.8 — 100% clear of Stoves, Tables & Stairs!)
	--     and Theme Back-Wall Feature (stored in ThemeBackWall folder so Lv.1-2 sits at X=+6.5 and Lv.3+ shifts cleanly to X=+26.0, NEVER blocking the Rear Staircase Archway!)
	local backWallFolder = Instance.new("Folder")
	backWallFolder.Name = "ThemeBackWall"
	backWallFolder.Parent = decor
	local function bwPart(
		name: string,
		sz: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		shape: Enum.PartType?
	): Part
		local p = dPart(name, sz, relCF, col, mat, shape, false)
		p.Parent = backWallFolder
		return p
	end

	-- 3 Plush Brass & Leather Barstools facing the Front-East Signature Bar (X = +28.2, Z = +8.8..+14.8)
	for _, sz in ipairs({ 8.8, 11.8, 14.8 }) do
		dPart("BarStoolBase", Vector3.new(0.18, 1.35, 1.35), CFrame.new(28.2, 0.89, sz) * CFrame.Angles(0, 0, math.rad(90)), theme.BrassAccent, Enum.Material.Metal, Enum.PartType.Cylinder, false)
		dPart("BarStoolStem", Vector3.new(1.9, 0.22, 0.22), CFrame.new(28.2, 1.9, sz) * CFrame.Angles(0, 0, math.rad(90)), darkSteel, Enum.Material.Metal, Enum.PartType.Cylinder, false)
		dPart("BarStoolCushion", Vector3.new(0.42, 1.65, 1.65), CFrame.new(28.2, 2.95, sz) * CFrame.Angles(0, 0, math.rad(90)), theme.SeatColor, Enum.Material.Leather, Enum.PartType.Cylinder, false)
	end
	local barUnderGlow = dPart("ThemeBarUnderGlow", Vector3.new(0.18, 0.22, 9.0), CFrame.new(30.08, 3.88, 11.8), Color3.fromRGB(255, 214, 134), Enum.Material.Neon, nil, false)
	barUnderGlow:SetAttribute("KeepAlwaysOn", true)
	local barPl = Instance.new("PointLight")
	barPl.Color = Color3.fromRGB(255, 212, 138)
	barPl.Brightness = 0.62
	barPl.Range = 18
	barPl.Shadows = false
	barPl:SetAttribute("KeepAlwaysOn", true)
	barPl.Parent = barUnderGlow

	local bwX = 6.5 -- Base Lv.1-2 X center on solid rear wall; RestaurantExpansionBuilder shifts ThemeBackWall +19.5 -> X=+26.0 on Lv.3+!
	if slot == "East" then
		-- EAST: KUROSHIO OMAKASE SUSHI BAR (Front-East Alcove) & BACKLIT SAKE BARREL ALCOVE (Rear Feature Wall)
		dPart("OmakaseBarBase", Vector3.new(3.2, 3.6, 9.6), CFrame.new(31.8, 2.4, 11.8), theme.WoodTrimColor, Enum.Material.WoodPlanks, nil, true)
		dPart("OmakaseHinokiTop", Vector3.new(3.8, 0.35, 10.2), CFrame.new(31.8, 4.35, 11.8), Color3.fromRGB(214, 178, 126), Enum.Material.Wood, nil, false)
		dPart("SashimiGlassCase", Vector3.new(1.5, 1.1, 5.6), CFrame.new(31.2, 5.05, 11.8), Color3.fromRGB(182, 218, 232), Enum.Material.Glass, nil, false)
		dPart("ToroDisplaySlab", Vector3.new(0.8, 0.32, 1.8), CFrame.new(31.2, 4.72, 10.6), Color3.fromRGB(212, 62, 68), Enum.Material.SmoothPlastic, nil, false)
		dPart("SalmonDisplaySlab", Vector3.new(0.8, 0.32, 1.8), CFrame.new(31.2, 4.72, 13.0), Color3.fromRGB(238, 118, 76), Enum.Material.SmoothPlastic, nil, false)
		-- Back-wall Sake & Cedar Barrel Display
		bwPart("SakeWallRack", Vector3.new(13.2, 9.6, 1.2), CFrame.new(bwX, 5.8, -29.2), Color3.fromRGB(42, 32, 26), Enum.Material.Wood, nil)
		local sakeGlow = bwPart("SakeBackGlow", Vector3.new(12.2, 0.25, 0.25), CFrame.new(bwX, 9.9, -28.6), Color3.fromRGB(255, 212, 132), Enum.Material.Neon, nil)
		sakeGlow:SetAttribute("KeepAlwaysOn", true)
		for idx = -1.5, 1.5, 1.0 do
			local sx = bwX + idx * 3.1
			bwPart("SakeCask", Vector3.new(1.7, 2.1, 2.1), CFrame.new(sx, 7.2, -28.7) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(224, 214, 192), Enum.Material.Fabric, Enum.PartType.Cylinder)
			bwPart("CaskWrap", Vector3.new(0.7, 2.16, 2.16), CFrame.new(sx, 7.2, -28.7) * CFrame.Angles(0, 0, math.rad(90)), theme.AwningPrimary, Enum.Material.Fabric, Enum.PartType.Cylinder)
		end

	elseif slot == "West" then
		-- WEST: TRATTORIA CORLEONE ESPRESSO & APERITIF BAR (Front-East Alcove) & BACKLIT MAHOGANY WINE CELLAR (Rear Feature Wall)
		dPart("TrattoriaBarBase", Vector3.new(3.2, 3.6, 9.6), CFrame.new(31.8, 2.4, 11.8), theme.WoodTrimColor, Enum.Material.Wood, nil, true)
		dPart("TrattoriaMarbleTop", Vector3.new(3.8, 0.35, 10.2), CFrame.new(31.8, 4.35, 11.8), marble, Enum.Material.Marble, nil, false)
		dPart("BrassEspressoMachine", Vector3.new(1.8, 2.1, 3.0), CFrame.new(31.8, 5.4, 10.2), theme.BrassAccent, Enum.Material.Metal, nil, false)
		dPart("EspressoDome", Vector3.new(0.8, 2.1, 2.1), CFrame.new(31.8, 6.6, 10.2) * CFrame.Angles(0, 0, math.rad(90)), copper, Enum.Material.Metal, Enum.PartType.Cylinder, false)
		dPart("PastryClocheBase", Vector3.new(0.24, 2.0, 2.0), CFrame.new(31.8, 4.65, 13.8) * CFrame.Angles(0, 0, math.rad(90)), theme.BrassAccent, Enum.Material.Metal, Enum.PartType.Cylinder, false)
		dPart("PastryClocheGlass", Vector3.new(1.75, 1.5, 1.75), CFrame.new(31.8, 5.2, 13.8), Color3.fromRGB(224, 236, 246), Enum.Material.Glass, Enum.PartType.Ball, false)
		-- Back-wall Backlit Mahogany Wine Cellar
		bwPart("WineCellarCabinet", Vector3.new(13.6, 10.2, 1.2), CFrame.new(bwX, 6.0, -29.2), Color3.fromRGB(72, 42, 28), Enum.Material.Wood, nil)
		for wy = 3.6, 9.2, 1.8 do
			bwPart("WineShelf", Vector3.new(12.8, 0.22, 1.3), CFrame.new(bwX, wy, -29.0), theme.BrassAccent, Enum.Material.Metal, nil)
			local shelfGlow = bwPart("WineShelfGlow", Vector3.new(12.4, 0.12, 0.14), CFrame.new(bwX, wy + 0.16, -28.6), Color3.fromRGB(255, 206, 122), Enum.Material.Neon, nil)
			shelfGlow:SetAttribute("KeepAlwaysOn", true)
			for wi = -3, 3 do
				local wx = bwX + wi * 1.65
				local bCol = if (wi % 2 == 0) then Color3.fromRGB(36, 108, 56) else Color3.fromRGB(142, 32, 42)
				bwPart("VintageWineBottle", Vector3.new(1.25, 0.42, 0.42), CFrame.new(wx, wy + 0.55, -28.8) * CFrame.Angles(0, 0, math.rad(90)), bCol, Enum.Material.Glass, Enum.PartType.Cylinder)
			end
		end

	elseif slot == "North" then
		-- NORTH: LE NOIR IMPERIAL MARBLE RAW BAR (Front-East Alcove) & GILDED ART-DECO MIRROR TRIPTYCH (Rear Feature Wall)
		dPart("BrasserieBarBase", Vector3.new(3.2, 3.6, 9.6), CFrame.new(31.8, 2.4, 11.8), Color3.fromRGB(28, 32, 40), Enum.Material.Marble, nil, true)
		dPart("BrasserieBrassInlay", Vector3.new(3.35, 0.25, 9.8), CFrame.new(31.8, 2.8, 11.8), theme.BrassAccent, Enum.Material.Metal, nil, false)
		dPart("BrasserieMarbleTop", Vector3.new(3.8, 0.35, 10.2), CFrame.new(31.8, 4.35, 11.8), marble, Enum.Material.Marble, nil, false)
		dPart("TieredSeafoodStand", Vector3.new(1.8, 2.3, 2.3), CFrame.new(31.8, 5.6, 11.8) * CFrame.Angles(0, 0, math.rad(90)), theme.BrassAccent, Enum.Material.Metal, Enum.PartType.Cylinder, false)
		-- Back-wall Gilded Art-Deco Mirror Triptych
		bwPart("ArtDecoFrameBack", Vector3.new(13.8, 10.0, 0.75), CFrame.new(bwX, 6.4, -29.3), theme.BrassAccent, Enum.Material.Metal, nil)
		bwPart("ArtDecoMirrorGlass", Vector3.new(12.6, 8.8, 0.85), CFrame.new(bwX, 6.4, -29.2), Color3.fromRGB(162, 192, 206), Enum.Material.Glass, nil)
		for _, offX in ipairs({ -4.2, 0.0, 4.2 }) do
			bwPart("ArtDecoPillar", Vector3.new(0.45, 9.6, 1.0), CFrame.new(bwX + offX, 6.4, -29.1), theme.BrassAccent, Enum.Material.Metal, nil)
		end
		local mirrorGlow = bwPart("ArtDecoTopGlow", Vector3.new(13.0, 0.22, 0.25), CFrame.new(bwX, 11.55, -28.9), Color3.fromRGB(255, 222, 146), Enum.Material.Neon, nil)
		mirrorGlow:SetAttribute("KeepAlwaysOn", true)

	else
		-- SOUTH: EL CARTEL ASADOR CARVING & MEZCAL BAR (Front-East Alcove) & GLOWING BRICK HEARTH WALL (Rear Feature Wall)
		dPart("AsadorIslandBase", Vector3.new(3.2, 3.6, 9.6), CFrame.new(31.8, 2.4, 11.8), theme.WainscotColor, Enum.Material.Brick, nil, true)
		dPart("AsadorButcherTop", Vector3.new(3.8, 0.42, 10.2), CFrame.new(31.8, 4.35, 11.8), Color3.fromRGB(158, 108, 64), Enum.Material.Wood, nil, false)
		-- Back-wall Slim Brick Parilla Hearth Display
		bwPart("ParillaHearthBody", Vector3.new(13.2, 10.2, 1.5), CFrame.new(bwX, 5.8, -29.0), theme.WainscotColor, Enum.Material.Brick, nil)
		bwPart("HearthFirebox", Vector3.new(7.8, 3.6, 1.2), CFrame.new(bwX, 4.2, -28.6), castIron, Enum.Material.Slate, nil)
		local emberPart = bwPart("HearthEmberBed", Vector3.new(6.8, 0.6, 1.0), CFrame.new(bwX, 2.9, -28.4), ember, Enum.Material.Neon, nil)
		emberPart:SetAttribute("KeepAlwaysOn", true)
		bwPart("HearthIronMantel", Vector3.new(13.8, 0.65, 1.9), CFrame.new(bwX, 6.4, -28.8), castIron, Enum.Material.Metal, nil)
	end

	-- 3D Glowing Table Centerpiece Lamps & Place Runners on all 4 Indoor Dining Tables
	for _, tPos in ipairs({
		Vector3.new(18.0, 4.05, 6.0),
		Vector3.new(18.0, 4.05, -10.0),
		Vector3.new(18.0, 4.05, -22.0),
		Vector3.new(-22.0, 4.05, 6.0),
	}) do
		dPart("TableRunner", Vector3.new(2.2, 0.08, 4.3), CFrame.new(tPos), theme.AwningSecondary, Enum.Material.Fabric, nil, false)
		dPart("TableLampBase", Vector3.new(0.42, 0.52, 0.52), CFrame.new(tPos + Vector3.new(0, 0.24, 0)) * CFrame.Angles(0, 0, math.rad(90)), theme.BrassAccent, Enum.Material.Metal, Enum.PartType.Cylinder, false)
		local lampGlow = dPart("TableLampShade", Vector3.new(0.58, 0.82, 0.82), CFrame.new(tPos + Vector3.new(0, 0.72, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(255, 224, 148), Enum.Material.Neon, Enum.PartType.Cylinder, false)
		lampGlow:SetAttribute("KeepAlwaysOn", true)
		dPart("TableLampCap", Vector3.new(0.14, 0.96, 0.96), CFrame.new(tPos + Vector3.new(0, 1.04, 0)) * CFrame.Angles(0, 0, math.rad(90)), theme.BrassAccent, Enum.Material.Metal, Enum.PartType.Cylinder, false)
	end

	decor.Parent = hq
end

function BaseService.SyncInteriorStations(slot: BaseSlot, hasDualStove: boolean, hasVIPBooths: boolean): ()
	baseInteriorFlags[slot] = {
		HasDualStove = hasDualStove,
		HasVIPBooths = hasVIPBooths,
	}
	local baseModel = BaseService.GetBaseModel(slot)
	local hq = if baseModel then baseModel:FindFirstChild("RestaurantHQ") else nil
	if not hq or not hq:IsA("Model") or not hq.PrimaryPart then
		return
	end
	local hqCF = hq.PrimaryPart.CFrame
	local theme = RESTAURANT_THEMES[slot] or RESTAURANT_THEMES.East
	local showSecondRange = hasDualStove or (BaseService.GetBasePlayerCount(slot) >= 2)

	local oldStove2 = hq:FindFirstChild("DualStoveExpansion")
	if oldStove2 then oldStove2:Destroy() end
	if showSecondRange then
		local stFolder = Instance.new("Model")
		stFolder.Name = "DualStoveExpansion"
		local function sPart(name: string, sz: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
			local p = Instance.new("Part")
			p.Name = name
			p.Size = sz
			p.CFrame = hqCF * relCF
			p.Color = col
			p.Material = mat
			if shape then p.Shape = shape end
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.Parent = stFolder
			return p
		end
		local steel = Color3.fromRGB(196, 204, 216)
		local brushedBody = Color3.fromRGB(168, 176, 188)
		local darkSteel = Color3.fromRGB(46, 52, 64)
		local castIron = Color3.fromRGB(24, 26, 30)
		local copper = Color3.fromRGB(194, 114, 62)
		local flameOrange = Color3.fromRGB(255, 148, 36)

		-- Pushed-back Gleaming Stainless Steel Dual-Stove Commercial Range (-9.5, 2.25, -20.8) inside enclosed Kitchen Room!
		local r2X, r2Z = -9.5, -20.8
		sPart("Stove2Body", Vector3.new(7.6, 3.2, 5.4), CFrame.new(r2X, 2.25, r2Z), brushedBody, Enum.Material.Metal, nil)
		sPart("Stove2Top", Vector3.new(8.0, 0.34, 5.8), CFrame.new(r2X, 3.96, r2Z), steel, Enum.Material.Metal, nil)
		sPart("Stove2Backsplash", Vector3.new(8.0, 2.0, 0.34), CFrame.new(r2X, 5.05, r2Z - 2.75), steel, Enum.Material.Metal, nil)
		sPart("Stove2ControlStrip", Vector3.new(7.7, 0.62, 0.26), CFrame.new(r2X, 3.52, r2Z + 2.76), darkSteel, Enum.Material.Metal, nil)
		for kx = r2X - 2.8, r2X + 2.8, 1.12 do
			sPart("Stove2Knob", Vector3.new(0.24, 0.32, 0.32), CFrame.new(kx, 3.52, r2Z + 2.94) * CFrame.Angles(0, math.rad(90), 0), steel, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		-- Wide Commercial Oven Door + Warm Glowing Oven Window + Stainless Tubular Handle
		sPart("Stove2OvenDoor", Vector3.new(6.6, 2.15, 0.22), CFrame.new(r2X, 1.98, r2Z + 2.74), steel, Enum.Material.Metal, nil)
		sPart("Stove2OvenGlow", Vector3.new(4.8, 1.12, 0.26), CFrame.new(r2X, 1.85, r2Z + 2.78), Color3.fromRGB(255, 174, 82), Enum.Material.Neon, nil)
		sPart("Stove2OvenGlass", Vector3.new(4.95, 1.2, 0.28), CFrame.new(r2X, 1.85, r2Z + 2.81), Color3.fromRGB(28, 22, 18), Enum.Material.Glass, nil)
		sPart("Stove2OvenHandle", Vector3.new(5.6, 0.18, 0.32), CFrame.new(r2X, 2.86, r2Z + 2.98), steel, Enum.Material.Metal, nil)

		-- 4 Heavy Cast-Iron Burners with Glowing Orange Flame Rings + Twin Sauté Skillets!
		for _, bx in ipairs({ r2X - 1.8, r2X + 1.8 }) do
			for _, bz in ipairs({ r2Z - 1.2, r2Z + 1.2 }) do
				sPart("Burner2Grate", Vector3.new(2.05, 0.22, 2.05), CFrame.new(bx, 4.18, bz), castIron, Enum.Material.Metal, nil)
				sPart("Burner2Flame", Vector3.new(0.16, 1.38, 1.38), CFrame.new(bx, 4.18, bz) * CFrame.Angles(0, 0, math.rad(90)), flameOrange, Enum.Material.Neon, Enum.PartType.Cylinder)
			end
		end
		sPart("BraisingPan2", Vector3.new(0.55, 1.75, 1.75), CFrame.new(r2X - 1.8, 4.5, r2Z - 1.2) * CFrame.Angles(0, 0, math.rad(90)), copper, Enum.Material.Metal, Enum.PartType.Cylinder)
		sPart("BraisingPan2Sauce", Vector3.new(0.16, 1.5, 1.5), CFrame.new(r2X - 1.8, 4.78, r2Z - 1.2) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(246, 188, 62), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		sPart("BraisingPan2Handle", Vector3.new(0.2, 0.2, 1.5), CFrame.new(r2X - 1.8, 4.65, r2Z + 0.3) * CFrame.Angles(math.rad(14), 0, 0), steel, Enum.Material.Metal, nil)
		sPart("SautePan2R", Vector3.new(0.45, 1.65, 1.65), CFrame.new(r2X + 1.8, 4.46, r2Z + 1.2) * CFrame.Angles(0, 0, math.rad(90)), castIron, Enum.Material.Metal, Enum.PartType.Cylinder)
		sPart("SautePan2RHandle", Vector3.new(0.2, 0.2, 1.45), CFrame.new(r2X + 1.8, 4.62, r2Z + 2.6) * CFrame.Angles(math.rad(14), 0, 0), steel, Enum.Material.Metal, nil)
		if hasDualStove then
			-- Seamless continuation of IslandExhaustHood (-24.2..-13.4 -> -13.4..-5.2 at Y=16.7, Z=-20.8, zero overlap!)
			local expFolder = hq:FindFirstChild("HQPhysicalExpansion")
			local curTier = if expFolder then expFolder:GetAttribute("PhysicalTier") else 1
			local hoodCol = if typeof(curTier) == "number" and curTier >= 6 then Color3.fromRGB(184, 108, 62) else Color3.fromRGB(36, 40, 46)
			local hood2 = sPart("Hood2", Vector3.new(8.2, 2.2, 6.4), CFrame.new(-9.3, 16.7, r2Z), hoodCol, Enum.Material.Metal, nil)
			sPart("Hood2Brass", Vector3.new(8.2, 0.24, 6.52), CFrame.new(-9.3, 15.65, r2Z), theme.BrassAccent, Enum.Material.Metal, nil)
			sPart("Hood2CrownBeam", Vector3.new(8.2, 0.30, 6.6), CFrame.new(-9.3, 17.85, r2Z), theme.BrassAccent, Enum.Material.Metal, nil)
			sPart("Hood2Plenum", Vector3.new(8.1, 2.6, 4.4), CFrame.new(-9.3, 19.35, r2Z), hoodCol, Enum.Material.Metal, nil)
			for _, bsx in ipairs({ -13.3, -9.3, -5.4 }) do
				sPart("Hood2BrassStrap", Vector3.new(0.22, 2.2, 6.68), CFrame.new(bsx, 16.75, r2Z), theme.BrassAccent, Enum.Material.Metal, nil)
			end
			local hood2Glow = sPart("Hood2TaskLight", Vector3.new(6.8, 0.16, 1.4), CFrame.new(-9.3, 15.52, r2Z), Color3.fromRGB(255, 228, 168), Enum.Material.Neon, nil)
			hood2Glow:SetAttribute("KeepAlwaysOn", true)
			sPart("Hood2Duct", Vector3.new(1.6, 3.6, 1.6), CFrame.new(-9.3, 19.3, r2Z), brushedBody, Enum.Material.Metal, nil)
			local h2Light = Instance.new("PointLight")
			h2Light.Color = Color3.fromRGB(255, 224, 168)
			h2Light.Brightness = 0.72
			h2Light.Range = 24
			h2Light.Shadows = false
			h2Light:SetAttribute("KeepAlwaysOn", true)
			h2Light.Parent = hood2
		end
		stFolder.Parent = hq
	end

	local oldVip = hq:FindFirstChild("VIPPrivateBoothsExpansion")
	if oldVip then oldVip:Destroy() end
	if hasVIPBooths then
		local vipFolder = Instance.new("Model")
		vipFolder.Name = "VIPPrivateBoothsExpansion"
		local function vPart(name: string, sz: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
			local p = Instance.new("Part")
			p.Name = name
			p.Size = sz
			p.CFrame = hqCF * relCF
			p.Color = col
			p.Material = mat
			if shape then p.Shape = shape end
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			p.Parent = vipFolder
			return p
		end

		-- Curved Semicircular Crimson Velvet Tufted VIP Booth positioned cleanly forward at (-25.5, -5.0) — 100% clear of the Bakery Showcase Wall!
		local cx, cz = -25.5, -5.0
		local velvetCrimson = Color3.fromRGB(158, 22, 38)
		local velvetDark = Color3.fromRGB(116, 16, 28)
		local walnutWood = Color3.fromRGB(94, 50, 28)
		local goldBrass = Color3.fromRGB(238, 192, 68)
		local lampGlow = Color3.fromRGB(255, 222, 134)

		-- Plush Circular Crimson & Gold-Trimmed VIP Carpet Rug (sits cleanly above DiningFloor Y=0.80 -> ZERO clipping!)
		vPart("VIPCarpetGold", Vector3.new(0.08, 13.6, 13.6), CFrame.new(cx, 0.83, cz) * CFrame.Angles(0, 0, math.rad(90)), goldBrass, Enum.Material.Metal, Enum.PartType.Cylinder)
		vPart("VIPCarpet", Vector3.new(0.10, 12.8, 12.8), CFrame.new(cx, 0.85, cz) * CFrame.Angles(0, 0, math.rad(90)), velvetDark, Enum.Material.Fabric, Enum.PartType.Cylinder)

		-- Curved 180-degree Semicircular Velvet Tufted Banquette sweeping cleanly around the west/north/south (opening east toward dining hall!)
		local segCount = 7
		local arcRadius = 4.65
		for i = 0, segCount - 1 do
			-- Sweep from North (-90 deg) through West (180 deg) to South (+90 deg)
			local frac = i / (segCount - 1)
			local ang = math.rad(95 + frac * 170) -- X = cos(ang) goes ~0 -> -1 -> ~0, Z = sin(ang) goes +1 -> 0 -> -1
			local sx = cx + math.cos(ang) * arcRadius
			local sz = cz + math.sin(ang) * arcRadius
			local faceCenter = CFrame.lookAt(Vector3.new(sx, 0, sz), Vector3.new(cx, 0, cz))
			local rotOnly = faceCenter - faceCenter.Position

			-- Brass Kick-Plate Base + Walnut Curved Outer Wood Shell
			vPart("VIPKick_" .. i, Vector3.new(2.75, 0.55, 2.35), CFrame.new(sx, 1.0, sz) * rotOnly, goldBrass, Enum.Material.Metal, nil)
			vPart("VIPShell_" .. i, Vector3.new(2.9, 4.4, 0.55), CFrame.new(sx, 2.95, sz) * rotOnly * CFrame.new(0, 0, 1.15), walnutWood, Enum.Material.Wood, nil)
			vPart("VIPShellGoldTop_" .. i, Vector3.new(2.95, 0.28, 0.65), CFrame.new(sx, 5.2, sz) * rotOnly * CFrame.new(0, 0, 1.15), goldBrass, Enum.Material.Metal, nil)
			-- Plush Tufted Velvet Seat Cushion + Curved Backrest + Rolled Bolster Top + Vertical Tufting Ribs
			vPart("VIPSeat_" .. i, Vector3.new(2.65, 1.15, 2.15), CFrame.new(sx, 1.82, sz) * rotOnly * CFrame.new(0, 0, -0.05), velvetCrimson, Enum.Material.Fabric, nil)
			vPart("VIPBack_" .. i, Vector3.new(2.65, 2.85, 0.78), CFrame.new(sx, 3.55, sz) * rotOnly * CFrame.new(0, 0, 0.62), velvetCrimson, Enum.Material.Fabric, nil)
			vPart("VIPTuftRib_" .. i, Vector3.new(0.18, 2.65, 0.84), CFrame.new(sx, 3.55, sz) * rotOnly * CFrame.new(0, 0, 0.60), velvetDark, Enum.Material.Fabric, nil)
			vPart("VIPBolster_" .. i, Vector3.new(2.72, 0.68, 0.85), CFrame.new(sx, 4.95, sz) * rotOnly * CFrame.new(0, 0, 0.64), velvetCrimson, Enum.Material.Fabric, nil)
		end

		-- Round Dark-Mahogany & Brass-Rimmed Luxury VIP Dining Table on Sculpted Brass Pedestal!
		local tx = cx + 0.55
		vPart("VIPTableFoot", Vector3.new(0.32, 3.0, 3.0), CFrame.new(tx, 0.88, cz) * CFrame.Angles(0, 0, math.rad(90)), goldBrass, Enum.Material.Metal, Enum.PartType.Cylinder)
		vPart("VIPTablePedestal", Vector3.new(2.8, 0.9, 0.9), CFrame.new(tx, 2.35, cz) * CFrame.Angles(0, 0, math.rad(90)), goldBrass, Enum.Material.Metal, Enum.PartType.Cylinder)
		vPart("VIPTableBrassRim", Vector3.new(0.42, 5.35, 5.35), CFrame.new(tx, 3.78, cz) * CFrame.Angles(0, 0, math.rad(90)), goldBrass, Enum.Material.Metal, Enum.PartType.Cylinder)
		vPart("VIPTableTop", Vector3.new(0.46, 5.05, 5.05), CFrame.new(tx, 3.81, cz) * CFrame.Angles(0, 0, math.rad(90)), walnutWood, Enum.Material.Wood, Enum.PartType.Cylinder)

		-- Signature Warm Glowing Golden Table Lamp centered on the Round VIP Table (exact icon match!)
		vPart("VIPLampFoot", Vector3.new(0.22, 0.95, 0.95), CFrame.new(tx, 4.14, cz) * CFrame.Angles(0, 0, math.rad(90)), goldBrass, Enum.Material.Metal, Enum.PartType.Cylinder)
		vPart("VIPLampStem", Vector3.new(1.05, 0.24, 0.24), CFrame.new(tx, 4.65, cz) * CFrame.Angles(0, 0, math.rad(90)), goldBrass, Enum.Material.Metal, Enum.PartType.Cylinder)
		local shade = vPart("VIPLampGlowShade", Vector3.new(1.15, 1.35, 1.15), CFrame.new(tx, 5.35, cz), lampGlow, Enum.Material.Neon, Enum.PartType.Ball)
		shade:SetAttribute("KeepAlwaysOn", true)
		vPart("VIPLampBrassCap", Vector3.new(0.28, 1.32, 1.32), CFrame.new(tx, 5.72, cz) * CFrame.Angles(0, 0, math.rad(90)), goldBrass, Enum.Material.Metal, Enum.PartType.Cylinder)
		local vipLight = Instance.new("PointLight")
		vipLight.Color = lampGlow
		vipLight.Brightness = 0.82
		vipLight.Range = 20
		vipLight.Shadows = false
		vipLight:SetAttribute("KeepAlwaysOn", true)
		vipLight.Parent = shade

		-- Matching Brass Entrance Stanchions flanking the VIP Alcove
		for _, pz in ipairs({ -10.1, 0.1 }) do
			vPart("VIPStanchionPost", Vector3.new(0.45, 3.1, 0.45), CFrame.new(-19.2, 2.2, pz), goldBrass, Enum.Material.Metal, nil)
			vPart("VIPStanchionTop", Vector3.new(0.75, 0.75, 0.75), CFrame.new(-19.2, 3.85, pz), goldBrass, Enum.Material.Metal, Enum.PartType.Ball)
		end
		vipFolder.Parent = hq
	end
end

local function setCharacterExploreLobbyMode(character: Model, inExploreLobby: boolean): ()
	local root = character:FindFirstChild("HumanoidRootPart")
	local hum = character:FindFirstChildOfClass("Humanoid")
	-- Keep character 100% free to walk, sprint, jump & explore before clicking PLAY!
	if root and root:IsA("BasePart") then
		root.Anchored = false
	end
	if hum then
		if hum.WalkSpeed <= 0 then
			hum.WalkSpeed = 16
		end
		if hum.JumpPower <= 0 then
			hum.JumpPower = 50
		end
		if hum.JumpHeight <= 0 then
			hum.JumpHeight = 7.2
		end
	end
	local existingShield = character:FindFirstChild("LobbySafeShield")
	if inExploreLobby then
		if not existingShield then
			local ff = Instance.new("ForceField")
			ff.Name = "LobbySafeShield"
			ff.Visible = false
			ff.Parent = character
		end
	elseif existingShield then
		existingShield:Destroy()
	end
end

local function teleportToCentralLobby(character: Model): ()
	local root = character:WaitForChild("HumanoidRootPart", 5)
	if root and root:IsA("BasePart") then
		task.defer(function()
			if character.Parent then
				-- Spawn cleanly on the wide East Central Park promenade looking between Seafood Grill & Fruit Bar (well clear of the Spin Wheel!)
				character:PivotTo(CFrame.lookAt(Vector3.new(38, 4.8, 0), Vector3.new(143, 4.8, 0)))
				setCharacterExploreLobbyMode(character, true)
			end
		end)
	end
end

function BaseService.GetSlotAvailability(): { [string]: any }
	local out: { [string]: any } = {}
	for _, slot in ipairs(SLOT_ORDER) do
		local members = BaseService.GetBasePlayers(slot)
		if #members == 0 then
			out[slot] = nil
		elseif #members == 1 then
			out[slot] = members[1].DisplayName .. " (1/2)"
		else
			out[slot] = string.format("%s & %s (2/2)", members[1].DisplayName, members[2].DisplayName)
		end
	end
	return out
end

function BaseService.GetDetailedSlotAvailability(): { [string]: any }
	local out: { [string]: any } = {}
	for _, slot in ipairs(SLOT_ORDER) do
		local members = BaseService.GetBasePlayers(slot)
		local leader = members[1]
		local partner = members[2]
		out[slot] = {
			Slot = slot,
			Count = #members,
			Max = BaseService.MAX_PLAYERS_PER_BASE,
			IsFull = #members >= BaseService.MAX_PLAYERS_PER_BASE,
			LeaderName = if leader then leader.DisplayName else "",
			LeaderUserId = if leader then leader.UserId else 0,
			PartnerName = if partner then partner.DisplayName else "",
			PartnerUserId = if partner then partner.UserId else 0,
		}
	end
	return out
end

function BaseService.IsBaseLeader(player: Player): boolean
	local slot = playerSlots[player]
	if not slot then
		return false
	end
	return BaseService.GetBaseLeadPlayer(slot) == player
end

function BaseService.ClaimBaseSlot(player: Player, slot: BaseSlot): (boolean, string)
	if playerSlots[player] then
		return false, "You are already on " .. playerSlots[player] .. " Co-op Base!"
	end

	local isValid = false
	for _, s in ipairs(SLOT_ORDER) do
		if s == slot then
			isValid = true
			break
		end
	end
	if not isValid then
		return false, "Invalid Castle Base choice"
	end

	local cdKey = tostring(player.UserId) .. "_" .. slot
	local cdUntil = kickedCooldowns[cdKey]
	if cdUntil and cdUntil > os.clock() then
		local rem = math.max(1, math.ceil(cdUntil - os.clock()))
		return false, string.format("You were kicked from %s Base — wait %ds or pick another base!", slot, rem)
	end

	local members = BaseService.GetBasePlayers(slot)
	slotMembers[slot] = members
	if #members >= BaseService.MAX_PLAYERS_PER_BASE then
		return false, string.format("%s Co-op Base is full (%d/%d) — choose another!", slot, #members, BaseService.MAX_PLAYERS_PER_BASE)
	end

	local partner = members[1]
	table.insert(members, player)
	playerSlots[player] = slot
	player:SetAttribute("InBaseSelectLobby", false)
	player:SetAttribute("KickedFromBaseNotice", nil)
	syncBaseTeamAttributes(slot)

	local flags = baseInteriorFlags[slot]
	if flags then
		BaseService.SyncInteriorStations(slot, flags.HasDualStove, flags.HasVIPBooths)
	end

	print(string.format("[BaseService] %s joined %s Co-op Base (%d/%d)!", player.Name, slot, #members, BaseService.MAX_PLAYERS_PER_BASE))

	for _, cb in ipairs(listeners) do
		task.spawn(cb, player, slot)
	end

	if charConnections[player] then
		charConnections[player]:Disconnect()
	end
	charConnections[player] = player.CharacterAdded:Connect(function(character)
		setCharacterExploreLobbyMode(character, false)
		teleportToBaseSpawn(player, character)
	end)
	if player.Character then
		setCharacterExploreLobbyMode(player.Character, false)
		teleportToBaseSpawn(player, player.Character)
	end

	if partner and partner.Parent then
		return true, string.format("Joined %s Co-op Base with %s! You share Restaurant, Warehouses & Territory!", slot, partner.DisplayName)
	end
	return true, string.format("Welcome to %s Co-op Base (1/2)! A co-op partner can join to run this empire together!", slot)
end

function BaseService.AssignRandomAvailableBase(player: Player): (boolean, string)
	if playerSlots[player] then
		return true, "Already assigned to " .. playerSlots[player] .. " Co-op Base"
	end
	-- Balanced 8-player co-op assignment: fill empty bases first (1 per base), then pair up to 2/2 across all 4 bases!
	local minCount = BaseService.MAX_PLAYERS_PER_BASE
	for _, slot in ipairs(SLOT_ORDER) do
		local c = BaseService.GetBasePlayerCount(slot)
		if c < minCount then
			minCount = c
		end
	end
	if minCount >= BaseService.MAX_PLAYERS_PER_BASE then
		return false, "All 4 Co-op Bases are currently full (8/8 players)!"
	end
	local candidates: { BaseSlot } = {}
	for _, slot in ipairs(SLOT_ORDER) do
		if BaseService.GetBasePlayerCount(slot) == minCount then
			table.insert(candidates, slot)
		end
	end
	local chosen = candidates[math.random(1, #candidates)]
	return BaseService.ClaimBaseSlot(player, chosen)
end

function BaseService.AssignPendingPlayers(): ()
	for _, player in ipairs(Players:GetPlayers()) do
		if not playerSlots[player] then
			BaseService.AssignRandomAvailableBase(player)
		end
	end
end

local function releaseSlot(player: Player): ()
	local slot = playerSlots[player]
	if slot then
		playerSlots[player] = nil
		local members = slotMembers[slot]
		if members then
			for i = #members, 1, -1 do
				if members[i] == player or not members[i].Parent then
					table.remove(members, i)
				end
			end
		end
		local remaining = BaseService.GetBasePlayerCount(slot)
		syncBaseTeamAttributes(slot)

		if remaining == 0 then
			BaseService.SetDefenseTier(slot, 1)
			baseInteriorFlags[slot] = { HasDualStove = false, HasVIPBooths = false }
			BaseService.SyncInteriorStations(slot, false, false)
			local baseModel = BaseService.GetBaseModel(slot)
			if baseModel then
				local hq = baseModel:FindFirstChild("RestaurantHQ")
				if hq and hq:IsA("Model") then
					RestaurantExpansionBuilder.BuildTierForHQ(baseModel, hq, slot, 1)
				end
				RestaurantExpansionBuilder.BuildFrontWoodPavilion(baseModel, slot, 1)
			end
		else
			local flags = baseInteriorFlags[slot]
			if flags then
				BaseService.SyncInteriorStations(slot, flags.HasDualStove, flags.HasVIPBooths)
			end
		end

		for _, cb in ipairs(releaseListeners) do
			task.spawn(cb, slot, player, remaining)
		end
	end

	if charConnections[player] then
		charConnections[player]:Disconnect()
		charConnections[player] = nil
	end
end

function BaseService.LeaveBase(player: Player): (boolean, string)
	local slot = playerSlots[player]
	if not slot then
		return false, "You are not currently assigned to a base."
	end
	releaseSlot(player)
	player:SetAttribute("BaseSlot", nil)
	player:SetAttribute("InBaseSelectLobby", true)
	player:SetAttribute("KickedFromBaseNotice", "Choose a new Co-op Base or join a friend's base!")
	if charConnections[player] then
		charConnections[player]:Disconnect()
	end
	charConnections[player] = player.CharacterAdded:Connect(function(character)
		if playerSlots[player] then
			teleportToBaseSpawn(player, character)
		else
			teleportToCentralLobby(character)
		end
	end)
	if player.Character then
		teleportToCentralLobby(player.Character)
	end
	print(string.format("[BaseService] %s left %s Co-op Base to choose a new base.", player.Name, slot))
	return true, string.format("Left %s Co-op Base — choose a new base!", slot)
end

function BaseService.KickPartner(leader: Player, targetUserId: number?): (boolean, string, Player?)
	local slot = playerSlots[leader]
	if not slot then
		return false, "You don't own a Co-op Base yet.", nil
	end
	if BaseService.GetBaseLeadPlayer(slot) ~= leader then
		return false, "Only the Base Leader (Host) can kick a co-op partner!", nil
	end
	local members = BaseService.GetBasePlayers(slot)
	local victim: Player? = nil
	for _, m in ipairs(members) do
		if m ~= leader then
			if not targetUserId or targetUserId == 0 or m.UserId == targetUserId then
				victim = m
				break
			end
		end
	end
	if not victim then
		return false, "No co-op partner is currently on your base to kick.", nil
	end

	-- Apply 30s kick cooldown on this base so kicked player cannot immediately spam-rejoin
	kickedCooldowns[tostring(victim.UserId) .. "_" .. slot] = os.clock() + KICK_REJOIN_COOLDOWN_SEC

	releaseSlot(victim)
	victim:SetAttribute("BaseSlot", nil)
	victim:SetAttribute("InBaseSelectLobby", true)
	victim:SetAttribute(
		"KickedFromBaseNotice",
		string.format("Removed from %s Base by Leader %s — choose another base!", slot, leader.DisplayName)
	)
	if charConnections[victim] then
		charConnections[victim]:Disconnect()
	end
	charConnections[victim] = victim.CharacterAdded:Connect(function(character)
		if playerSlots[victim] then
			teleportToBaseSpawn(victim, character)
		else
			teleportToCentralLobby(character)
		end
	end)
	if victim.Character then
		teleportToCentralLobby(victim.Character)
	end

	print(string.format("[BaseService] Leader %s kicked %s from %s Co-op Base.", leader.Name, victim.Name, slot))
	return true, string.format("Kicked %s from %s Co-op Base! Your slot is open for a new comrade.", victim.DisplayName, slot), victim
end

local function spawnTurretTracer(fromPos: Vector3, toPos: Vector3, color: Color3): ()
	local delta = toPos - fromPos
	local dist = delta.Magnitude
	if dist < 1 then
		return
	end
	local beam = Instance.new("Part")
	beam.Name = "BaseTurretTracer"
	beam.Size = Vector3.new(0.28, 0.28, dist)
	beam.CFrame = CFrame.lookAt(fromPos + delta * 0.5, toPos)
	beam.Color = color
	beam.Material = Enum.Material.Neon
	beam.Transparency = 0.15
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CastShadow = false
	beam.Parent = workspace
	Debris:AddItem(beam, 0.14)
end

local function broadcastTurretSFX(pos: Vector3, isHeavy: boolean): ()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local sfx = if remotes then remotes:FindFirstChild("CombatSFX") else nil
	if sfx and sfx:IsA("RemoteEvent") then
		sfx:FireAllClients(if isHeavy then "SMGShot" else "EnemyShot", pos)
	end
end

local DEFENSE_HOSTILE_TAGS = {
	"MafiaUnit",
	"NightRaidMafiaUnit",
	"RivalAIUnit",
	"ApexMafiaUnit",
	"RivalSamuraiUnit",
	"BountyTarget",
	"TurfGuardUnit",
}

-- Active Automated Wall & Watchtower Defense Turrets repel Mafia, Night Raiders, Rival AI & Invaders!
local function runDefenseTurretTick(): ()
	local hostileEntries: { { Model: Model, Hum: Humanoid, Root: BasePart, Faction: string? } } = {}
	local seenModels: { [Model]: boolean } = {}

	for _, tagName in ipairs(DEFENSE_HOSTILE_TAGS) do
		for _, unit in ipairs(CollectionService:GetTagged(tagName)) do
			if unit:IsA("Model") and not seenModels[unit] then
				local hum = unit:FindFirstChildOfClass("Humanoid")
				local root = unit:FindFirstChild("HumanoidRootPart")
				if hum and hum.Health > 0 and root and root:IsA("BasePart") then
					seenModels[unit] = true
					local fAttr = unit:GetAttribute("Faction")
					table.insert(hostileEntries, {
						Model = unit,
						Hum = hum,
						Root = root,
						Faction = if typeof(fAttr) == "string" then fAttr else nil,
					})
				end
			end
		end
	end

	for _, slot in ipairs(SLOT_ORDER) do
		local tier = baseDefenseTiers[slot] or 1
		if tier < 2 or BaseService.GetBasePlayerCount(slot) <= 0 then
			continue
		end
		local baseModel = BaseService.GetBaseModel(slot)
		local bp = if baseModel then (baseModel:FindFirstChild("BasePivot") or baseModel.PrimaryPart) else nil
		if not baseModel or not bp or not bp:IsA("BasePart") then
			continue
		end

		local bCF = bp.CFrame
		local myFaction = BaseService.GetBaseFactionId(slot)
		local baseMembers = BaseService.GetBasePlayers(slot)
		local leadFam = if baseMembers[1] then baseMembers[1]:GetAttribute("SyndicateFamilyName") else nil

		-- Collect all active invaders targeting or trespassing on this base!
		local invaders: { { Hum: Humanoid, Root: BasePart, IsPlayer: boolean } } = {}
		local npcRange = if tier >= 3 then 185 else 150
		for _, entry in ipairs(hostileEntries) do
			if entry.Faction ~= myFaction and entry.Hum.Health > 0 and entry.Root.Parent then
				local rel = bCF:PointToObjectSpace(entry.Root.Position)
				-- Engage any Mafia/Rival inside the expanded compound OR approaching the front gate / walls!
				if math.abs(rel.X) <= (176 + (if tier >= 3 then 28 else 16))
					and rel.Z >= -196
					and rel.Z <= (124 + (if tier >= 3 then 42 else 28))
				then
					table.insert(invaders, { Hum = entry.Hum, Root = entry.Root, IsPlayer = false })
				elseif (entry.Root.Position - bp.Position).Magnitude <= npcRange then
					table.insert(invaders, { Hum = entry.Hum, Root = entry.Root, IsPlayer = false })
				end
			end
		end

		-- Also repel invading enemy Players who walk directly inside the fortified compound walls!
		for _, otherPlr in ipairs(Players:GetPlayers()) do
			if playerSlots[otherPlr] ~= slot and otherPlr:GetAttribute("InBaseSelectLobby") ~= true then
				local otherFam = otherPlr:GetAttribute("SyndicateFamilyName")
				local isFamilyAlly = (typeof(leadFam) == "string" and leadFam ~= "" and leadFam == otherFam)
				if not isFamilyAlly and otherPlr.Character then
					local oh = otherPlr.Character:FindFirstChildOfClass("Humanoid")
					local oroot = otherPlr.Character:FindFirstChild("HumanoidRootPart")
					if oh and oh.Health > 0 and oroot and oroot:IsA("BasePart") then
						local rel = bCF:PointToObjectSpace(oroot.Position)
						if math.abs(rel.X) <= 166 and rel.Z >= -174 and rel.Z <= 106 then
							table.insert(invaders, { Hum = oh, Root = oroot, IsPlayer = true })
						end
					end
				end
			end
		end

		if #invaders == 0 then
			continue
		end

		-- Gather all physical Wall & Watchtower Turrets on this base
		local defs = baseModel:FindFirstChild("Defenses")
		local turrets: { Model } = {}
		if defs then
			for _, folderName in ipairs({ "Tier2", "Tier3" }) do
				local tf = defs:FindFirstChild(folderName)
				if tf then
					for _, child in ipairs(tf:GetChildren()) do
						if child:IsA("Model") and child:FindFirstChild("TurretHead") then
							table.insert(turrets, child)
						end
					end
				end
			end
		end

		local turretRange = if tier >= 3 then 165 else 135
		local npcDmg = if tier >= 3 then 56 else 34
		local playerDmg = if tier >= 3 then 18 else 12
		local tracerCol = if tier >= 3 then Color3.fromRGB(255, 86, 68) else Color3.fromRGB(255, 214, 72)
		local shotsFired = 0

		for _, turret in ipairs(turrets) do
			if shotsFired >= 4 then
				break
			end
			local head = turret:FindFirstChild("TurretHead")
			if not head or not head:IsA("Model") or not head.PrimaryPart then
				continue
			end
			local headPos = head.PrimaryPart.Position
			local bestInv: { Hum: Humanoid, Root: BasePart, IsPlayer: boolean }? = nil
			local bestDist = turretRange
			for _, inv in ipairs(invaders) do
				if inv.Hum.Health > 0 and inv.Root.Parent then
					local d = (inv.Root.Position - headPos).Magnitude
					if d < bestDist then
						bestDist = d
						bestInv = inv
					end
				end
			end
			if bestInv then
				shotsFired += 1
				-- Visually rotate the physical wall turret head to track the invader!
				local aimPoint = bestInv.Root.Position + Vector3.new(0, 1.2, 0)
				head:PivotTo(CFrame.lookAt(headPos, aimPoint))

				local muzzle = head:FindFirstChild("MuzzlePoint")
				local fromPos = if muzzle and muzzle:IsA("BasePart") then muzzle.Position else headPos
				spawnTurretTracer(fromPos, aimPoint, tracerCol)

				if muzzle and muzzle:IsA("BasePart") then
					local ml = muzzle:FindFirstChild("MuzzleLight")
					if ml and ml:IsA("PointLight") then
						ml.Brightness = 3.2
						task.delay(0.11, function()
							if ml.Parent then ml.Brightness = 0 end
						end)
					end
				end
				if shotsFired == 1 then
					broadcastTurretSFX(fromPos, tier >= 3)
				end

				bestInv.Hum:TakeDamage(if bestInv.IsPlayer then playerDmg else npcDmg)
			end
		end
	end
end

-- Expands every Castle Base estate from 224x224 to a spacious 336x288 2-Player Co-op Estate
-- (keeps BasePivot.CFrame & GrandFrontGate at Z=+112 100% locked to the City Road,
-- widens +/-X by +56 studs each side, deepens -Z rear by +64 studs, reorganizes the 4 existing
-- WarehousePlots with wide 72-stud spacing & unobstructed aprons, and adds paved low-poly
-- dual-player circulation paths & dual spawn medallions — ZERO duplicated buildings!).
local function expandBaseEstate(slot: BaseSlot): ()
	local baseModel = BaseService.GetBaseModel(slot)
	if not baseModel or baseModel:GetAttribute("EstateExpandedV2") == true then
		return
	end
	local bp = baseModel:FindFirstChild("BasePivot")
	if not bp or not bp:IsA("BasePart") then
		return
	end
	baseModel:SetAttribute("EstateExpandedV2", true)

	local bCF = bp.CFrame
	-- Option A: Warm Muted European Cobblestone courtyard ground (eliminates glaring pale-white stone wash)
	bp.Color = Color3.fromRGB(168, 158, 142)
	bp.Material = Enum.Material.Cobblestone

	local SIDE_EXPAND = 56 -- +/-112 -> +/-168 (336 studs wide!)
	local REAR_EXPAND = 64 -- -112 -> -176 (288 studs deep!)

	-- 1. Seamless Estate Ground Apron Extensions (keeps BasePivot.CFrame untouched & 100% flush with BasePivot top!)
	local oldExt = baseModel:FindFirstChild("BaseEstateExtension")
	if oldExt then oldExt:Destroy() end
	local extFolder = Instance.new("Folder")
	extFolder.Name = "BaseEstateExtension"

	local function addFloorSlab(name: string, sz: Vector3, relPos: Vector3): ()
		local p = Instance.new("Part")
		p.Name = name
		p.Size = sz
		p.CFrame = bCF * CFrame.new(relPos)
		p.Color = bp.Color
		p.Material = bp.Material
		p.Anchored = true
		p.CanCollide = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = extFolder
	end

	local floorY = 0
	local floorH = bp.Size.Y -- Exact match to BasePivot.Size.Y so zero 0.15-stud raised ledge occurs!
	addFloorSlab("EstateSlab_Left", Vector3.new(SIDE_EXPAND + 2, floorH, 288 + 2), Vector3.new(-112 - SIDE_EXPAND * 0.5, floorY, -REAR_EXPAND * 0.5))
	addFloorSlab("EstateSlab_Right", Vector3.new(SIDE_EXPAND + 2, floorH, 288 + 2), Vector3.new(112 + SIDE_EXPAND * 0.5, floorY, -REAR_EXPAND * 0.5))
	addFloorSlab("EstateSlab_Rear", Vector3.new(224 + 4, floorH, REAR_EXPAND + 2), Vector3.new(0, floorY, -112 - REAR_EXPAND * 0.5))
	extFolder.Parent = baseModel

	-- 2. Reorganize the 4 EXISTING WarehousePlots across the 336-stud rear estate with wide 72-stud spacing
	--    (36-stud open walking alleys between every warehouse, 45+ studs clear logistics apron in front of CargoDoors!)
	local WAREHOUSE_COOP_SLOTS: { [number]: Vector3 } = {
		[1] = Vector3.new(-108, 0, -134),
		[2] = Vector3.new(-36, 0, -134),
		[3] = Vector3.new(36, 0, -134),
		[4] = Vector3.new(108, 0, -134),
	}
	local CATEGORY_FALLBACK_IDX: { [string]: number } = {
		Fish = 1,
		Vegetable = 2,
		Fruit = 3,
		Meat = 4,
	}
	local whFolder = baseModel:FindFirstChild("WarehousePlots")
	if whFolder then
		for _, plot in ipairs(whFolder:GetChildren()) do
			if plot:IsA("Model") then
				local pivotPart = plot:FindFirstChild("PlotPivot")
				if pivotPart and pivotPart:IsA("BasePart") then
					local idxAttr = plot:GetAttribute("PlotIndex")
					local catAttr = plot:GetAttribute("Category")
					local pIdx = if typeof(idxAttr) == "number"
						then idxAttr
						elseif typeof(catAttr) == "string" then (CATEGORY_FALLBACK_IDX[catAttr] or 1)
						else 1
					local targetXZ = WAREHOUSE_COOP_SLOTS[pIdx] or WAREHOUSE_COOP_SLOTS[1]
					local curRel = bCF:PointToObjectSpace(pivotPart.Position)
					local dx = targetXZ.X - curRel.X
					local dz = targetXZ.Z - curRel.Z
					for _, d in ipairs(plot:GetDescendants()) do
						if d:IsA("BasePart") then
							local rel = bCF:ToObjectSpace(d.CFrame)
							d.CFrame = bCF * (CFrame.new(dx, 0, dz) * rel)
						end
					end
				end
			end
		end
	end

	-- Move BOTH rear gardens (_1/_2) to far rear corners (+/-138, -142) AND front gardens (_3/_4) cleanly between the max Lv.15 outdoor wood dining pavilions (Z<=91) and the brick perimeter wall (X=±160)!
	local gardenShifts: { { Prefix: string, TargetX: number, TargetZ: number } } = {
		{ Prefix = "_1", TargetX = -138, TargetZ = -142 },
		{ Prefix = "_2", TargetX = 138, TargetZ = -142 },
		{ Prefix = "_3", TargetX = -138, TargetZ = 116 },
		{ Prefix = "_4", TargetX = 138, TargetZ = 116 },
	}
	for _, g in ipairs(gardenShifts) do
		local turf = baseModel:FindFirstChild("GardenTurf" .. g.Prefix)
		if turf and turf:IsA("BasePart") then
			local curRel = bCF:PointToObjectSpace(turf.Position)
			local dx = g.TargetX - curRel.X
			local dz = g.TargetZ - curRel.Z
			for _, child in ipairs(baseModel:GetChildren()) do
				if child:IsA("BasePart") and (
					child.Name == ("GardenTurf" .. g.Prefix)
					or child.Name == ("GardenTrunk" .. g.Prefix)
					or child.Name == ("GardenCanopy" .. g.Prefix)
					or child.Name == ("Bush" .. g.Prefix)
				) then
					local rel = bCF:ToObjectSpace(child.CFrame)
					child.CFrame = bCF * (CFrame.new(dx, 0, dz) * rel)
				end
			end
		end
	end

	-- 2B. Build Low-Poly 2-Player Co-op Circulation Network, Loading Aprons & Dual Spawn Medallions!
	local oldInfra = baseModel:FindFirstChild("BaseCoopInfrastructure")
	if oldInfra then oldInfra:Destroy() end
	local infraFolder = Instance.new("Folder")
	infraFolder.Name = "BaseCoopInfrastructure"

	local mainPath = baseModel:FindFirstChild("CourtyardPath_Main")
	-- Option A: Warm European Slate boulevard & service paths framed with Limestone curbs
	local pathColor = Color3.fromRGB(142, 134, 122)
	local pathMat = Enum.Material.Slate
	local curbColor = Color3.fromRGB(206, 196, 178)
	local accentAttr = baseModel:GetAttribute("AccentColor")
	local teamAccent = if typeof(accentAttr) == "Color3" then accentAttr else Color3.fromRGB(184, 152, 86)

	-- Widen & restyle existing main courtyard boulevard and side cross lane; hide Cross2 so it never Z-fights under outdoor pavilions!
	if mainPath and mainPath:IsA("BasePart") then
		mainPath.Size = Vector3.new(32, mainPath.Size.Y, mainPath.Size.Z)
		mainPath.Color = pathColor
		mainPath.Material = pathMat
	end
	local cross1 = baseModel:FindFirstChild("CourtyardPath_Cross1")
	if cross1 and cross1:IsA("BasePart") then
		cross1.Color = pathColor
		cross1.Material = pathMat
	end
	local cross2 = baseModel:FindFirstChild("CourtyardPath_Cross2")
	if cross2 and cross2:IsA("BasePart") then
		cross2.Transparency = 1
		cross2.CanCollide = false
	end
	local frontPlaza = baseModel:FindFirstChild("FrontDiningPlaza")
	local backAlley = if frontPlaza then frontPlaza:FindFirstChild("BackServiceAlley") else nil
	if backAlley and backAlley:IsA("BasePart") then
		backAlley.Transparency = 1
	end

	local function addPathSlab(name: string, sz: Vector3, relPos: Vector3, col: Color3?, mat: Enum.Material?, collide: boolean?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = sz
		p.CFrame = bCF * CFrame.new(relPos)
		p.Color = col or pathColor
		p.Material = mat or pathMat
		p.Anchored = true
		p.CanCollide = if collide == nil then false else collide
		p.CanTouch = false
		p.CanQuery = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = infraFolder
		return p
	end

	-- Main Front Boulevard Limestone Curbs flanking CourtyardPath_Main from Palace Steps (Z=+19) to Grand Front Gate (Z=+110)
	for _, side in ipairs({ -1, 1 }) do
		local cTag = if side < 0 then "L" else "R"
		addPathSlab("CoopMainPathCurb_" .. cTag, Vector3.new(1.1, 0.22, 91.0), Vector3.new(side * 16.5, 0.34, 64.5), curbColor, Enum.Material.Limestone, false)
	end

	-- Rear Warehouse Logistics Boulevard (22 studs wide across full 324-stud span in front of all 4 CargoDoors!)
	addPathSlab("CoopWarehouseBoulevard", Vector3.new(324, 0.14, 22), Vector3.new(0, 0.34, -102), pathColor, pathMat, false)
	addPathSlab("CoopWarehouseCurbN", Vector3.new(324, 0.18, 1.0), Vector3.new(0, 0.38, -113.2), curbColor, Enum.Material.Limestone, false)
	addPathSlab("CoopWarehouseCurbS", Vector3.new(324, 0.18, 1.0), Vector3.new(0, 0.38, -90.8), curbColor, Enum.Material.Limestone, false)

	-- 4 Spacious Warehouse Loading Aprons connecting Boulevard directly to each CargoDoor (X = -108, -36, +36, +108)
	for idx, wx in ipairs({ -108, -36, 36, 108 }) do
		addPathSlab("WarehouseApron_" .. tostring(idx), Vector3.new(26, 0.14, 18), Vector3.new(wx, 0.34, -116), pathColor, pathMat, false)
		addPathSlab("WarehouseApronStripe_" .. tostring(idx), Vector3.new(18, 0.16, 0.9), Vector3.new(wx, 0.36, -110.5), teamAccent, Enum.Material.SmoothPlastic, false)
	end

	-- Twin Outer Perimeter Co-op Bypass Avenues (X = +/-158.5 -> 100% clear even at Max HQ Lv.15 wings at +/-150!)
	for _, side in ipairs({ -1, 1 }) do
		local tag = if side < 0 then "West" else "East"
		addPathSlab("CoopOuterBypass_" .. tag, Vector3.new(13, 0.14, 208), Vector3.new(side * 158.5, 0.34, -8), pathColor, pathMat, false)
		-- Inner Courtyard Fast-Loop Lanes (connect front courtyard around Lv.1-5 restaurant straight to rear boulevard)
		addPathSlab("CoopInnerLoop_" .. tag, Vector3.new(12, 0.14, 104), Vector3.new(side * 96, 0.32, -50), pathColor, pathMat, false)
	end

	-- Rear Restaurant-to-Warehouse Direct Service Spines (serves Lv.3-15 Rear Atrium Archway at X=-10 AND Lv.1-2 Back/West Kitchen Doors!)
	addPathSlab("CoopRearServiceSpine_Main", Vector3.new(18, 0.14, 48), Vector3.new(-10, 0.34, -78), pathColor, pathMat, false)
	addPathSlab("CoopRearServiceSpine_Lv1Back", Vector3.new(14, 0.14, 48), Vector3.new(28.5, 0.33, -78), pathColor, pathMat, false)
	addPathSlab("CoopRearServiceSpine_WestKitchen", Vector3.new(12, 0.14, 74), Vector3.new(-46, 0.33, -65), pathColor, pathMat, false)

	-- Dual Co-op Spawn Medallions (flanking BaseSpawn at X = -11 and +11 so 2 teammates never spawn stacked!)
	for idx, sx in ipairs({ -11, 11 }) do
		local pad = addPathSlab("CoopSpawn_" .. tostring(idx), Vector3.new(8.2, 0.38, 8.2), Vector3.new(sx, 0.48, 72.0), Color3.fromRGB(48, 52, 60), Enum.Material.Slate, true)
		pad.CanQuery = true
		addPathSlab("CoopSpawnTrim_" .. tostring(idx), Vector3.new(8.8, 0.18, 8.8), Vector3.new(sx, 0.42, 72.0), teamAccent, Enum.Material.Metal, false)
	end

	-- Warm European Wrought-Iron & Brass Courtyard Boulevard Lamp Posts, Grand Gate Arch Lights & Staff Desk Lantern (Candlelit Bistro)!
	local lampIron = Color3.fromRGB(34, 38, 46)
	local lampStone = Color3.fromRGB(132, 122, 108)
	local lampBrass = Color3.fromRGB(204, 168, 82)
	local lampGlowCol = Color3.fromRGB(255, 188, 106) -- Candle Gold!

	local function addCourtyardLampPost(tag: string, lx: number, lz: number, range: number, brightness: number): ()
		addPathSlab(tag .. "_Base", Vector3.new(1.5, 1.3, 1.5), Vector3.new(lx, 0.90, lz), lampStone, Enum.Material.Limestone, true)
		addPathSlab(tag .. "_Post", Vector3.new(0.42, 9.2, 0.42), Vector3.new(lx, 6.0, lz), lampIron, Enum.Material.Metal, true)
		addPathSlab(tag .. "_Collar", Vector3.new(0.85, 0.30, 0.85), Vector3.new(lx, 10.4, lz), lampBrass, Enum.Material.Metal, false)
		local globe = addPathSlab("BoulevardLamp_" .. tag, Vector3.new(1.35, 1.65, 1.35), Vector3.new(lx, 11.35, lz), lampGlowCol, Enum.Material.Neon, false)
		globe.Transparency = 0.08
		addPathSlab(tag .. "_Cap", Vector3.new(1.65, 0.34, 1.65), Vector3.new(lx, 12.28, lz), lampBrass, Enum.Material.Metal, false)
		local pl = Instance.new("PointLight")
		pl.Color = lampGlowCol
		pl.Range = range
		pl.Brightness = brightness
		pl.Shadows = false
		pl.Parent = globe
	end

	-- 8 Boulevard Lamp Posts lining the Main Front Promenade (smooth 35-stud Candle Gold overlap -> zero dark center gaps!)
	for _, side in ipairs({ -1, 1 }) do
		local sTag = if side < 0 then "L" else "R"
		for zIdx, lz in ipairs({ 24.0, 48.0, 74.0, 98.0 }) do
			addCourtyardLampPost("Blvd" .. sTag .. tostring(zIdx), side * 17.4, lz, 35, 0.62)
		end
	end

	-- 2 Grand Front Gate Archway Pillar Sconces + 1 Center Arch Downlight illuminating the Plaza Gate at night!
	for _, side in ipairs({ -1, 1 }) do
		local gTag = if side < 0 then "L" else "R"
		addPathSlab("GateSconceBrkt_" .. gTag, Vector3.new(1.2, 0.45, 0.45), Vector3.new(side * 22.0, 11.4, 107.6), lampBrass, Enum.Material.Metal, false)
		local gGlobe = addPathSlab("GateLantern_Arch" .. gTag, Vector3.new(1.45, 1.95, 1.45), Vector3.new(side * 21.1, 11.9, 107.6), lampGlowCol, Enum.Material.Neon, false)
		gGlobe.Transparency = 0.08
		local gPl = Instance.new("PointLight")
		gPl.Color = lampGlowCol
		gPl.Range = 32
		gPl.Brightness = 0.66
		gPl.Shadows = false
		gPl.Parent = gGlobe
	end
	local gateCenter = addPathSlab("GateLantern_Center", Vector3.new(4.8, 0.45, 1.2), Vector3.new(0, 17.6, 107.8), lampGlowCol, Enum.Material.Neon, false)
	gateCenter.Transparency = 0.12
	local gateCenterPl = Instance.new("PointLight")
	gateCenterPl.Color = lampGlowCol
	gateCenterPl.Range = 34
	gateCenterPl.Brightness = 0.72
	gateCenterPl.Shadows = false
	gateCenterPl.Parent = gateCenter

	-- Raise FrontStaffKiosk blue awning + posts by +3.2 studs so players standing on or near the desk NEVER clip their head into the roof!
	local kiosk = baseModel:FindFirstChild("FrontStaffKiosk", true)
	if kiosk then
		for _, kp in ipairs(kiosk:GetDescendants()) do
			if kp:IsA("BasePart") then
				local rel = bCF:ToObjectSpace(kp.CFrame)
				if kp.Name == "KioskAwning" then
					kp.CFrame = bCF * (CFrame.new(0, 3.2, 0) * rel)
				elseif kp.Name == "Post" then
					kp.Size = Vector3.new(kp.Size.X, 12.0, kp.Size.Z)
					kp.CFrame = bCF * (CFrame.new(0, 1.6, 0) * rel)
				end
			end
		end
	end

	-- Ground every floating BistroPatioSet chair (both Left & Right patio tables!) with solid walnut legs/base reaching cleanly to PatioDeck!
	local hqForPatio = baseModel:FindFirstChild("RestaurantHQ")
	local patioDeck = if hqForPatio then hqForPatio:FindFirstChild("PatioDeck", true) else nil
	if hqForPatio and patioDeck and patioDeck:IsA("BasePart") then
		local deckTopY = patioDeck.Position.Y + patioDeck.Size.Y * 0.5
		for _, chPart in ipairs(hqForPatio:GetDescendants()) do
			if chPart:IsA("BasePart") and chPart.Name == "ChairSeat" and chPart.Parent and chPart.Parent.Name == "BistroPatioSet" then
				local seatBotY = chPart.Position.Y - chPart.Size.Y * 0.5
				local legH = seatBotY - deckTopY
				if legH > 0.25 and legH < 4.5 then
					local base = Instance.new("Part")
					base.Name = "PatioChairBase"
					base.Size = Vector3.new(chPart.Size.X * 0.86, legH, chPart.Size.Z * 0.86)
					base.CFrame = CFrame.new(chPart.Position.X, deckTopY + legH * 0.5, chPart.Position.Z) * (chPart.CFrame - chPart.CFrame.Position)
					base.Color = Color3.fromRGB(64, 42, 28)
					base.Material = Enum.Material.Wood
					base.Anchored = true
					base.CanCollide = false
					base.TopSurface = Enum.SurfaceType.Smooth
					base.BottomSurface = Enum.SurfaceType.Smooth
					base.Parent = chPart.Parent
				end
			end
		end
	end

	-- Warm Overhead Lantern illuminating the Front Staff Hiring Desk (rel = -22, 50)
	local staffLamp = addPathSlab("StaffLamp_Globe", Vector3.new(1.25, 0.65, 1.25), Vector3.new(-22.0, 11.4, 50.0), lampGlowCol, Enum.Material.Neon, false)
	staffLamp.Transparency = 0.10
	local staffPl = Instance.new("PointLight")
	staffPl.Color = lampGlowCol
	staffPl.Range = 28
	staffPl.Brightness = 0.68
	staffPl.Shadows = false
	staffPl.Parent = staffLamp

	-- 2 Rear Warehouse Logistics Boulevard Lamp Posts so rear supply runs stay warmly lit at night!
	for _, side in ipairs({ -1, 1 }) do
		local rTag = if side < 0 then "L" else "R"
		addCourtyardLampPost("Rear" .. rTag, side * 72.0, -90.5, 34, 0.68)
	end

	infraFolder.Parent = baseModel
	DayNightService.ApplyLightsToSubtree(infraFolder)

	-- 3. Expand Perimeter Castle Defenses outward cleanly while keeping GrandFrontGate at Z = +112 locked to City Road!
	local defenses = baseModel:FindFirstChild("Defenses")
	if defenses then
		local gateModel = defenses:FindFirstChild("GrandFrontGate", true)
		for _, d in ipairs(defenses:GetDescendants()) do
			if d:IsA("BasePart") then
				if gateModel and d:IsDescendantOf(gateModel) then
					continue
				end
				local rel = bCF:ToObjectSpace(d.CFrame)
				local rx, ry, rz = rel:ToOrientation()
				local px, py, pz = rel.Position.X, rel.Position.Y, rel.Position.Z
				local sx, sy, sz = d.Size.X, d.Size.Y, d.Size.Z

				local isSideWall = math.abs(px) > 96
				local isRear = pz < -92
				local isFrontFlank = pz > 92 and math.abs(px) > 16

				if isSideWall and isRear then
					px += (if px > 0 then SIDE_EXPAND else -SIDE_EXPAND)
					pz -= REAR_EXPAND
				elseif isSideWall and isFrontFlank then
					px += (if px > 0 then SIDE_EXPAND else -SIDE_EXPAND)
				elseif isSideWall then
					px += (if px > 0 then SIDE_EXPAND else -SIDE_EXPAND)
					if sz > sx and sz >= 30 then
						sz += REAR_EXPAND
						pz -= REAR_EXPAND * 0.5
					elseif sx > sz and sx >= 30 then
						sx += REAR_EXPAND
						pz -= REAR_EXPAND * 0.5
					end
				elseif isRear then
					pz -= REAR_EXPAND
					if sx > sz and sx >= 30 then
						sx += SIDE_EXPAND * 2
					elseif sz > sx and sz >= 30 then
						sz += SIDE_EXPAND * 2
					end
				elseif isFrontFlank then
					local signX = if px > 0 then 1 else -1
					if sx > sz and sx >= 20 then
						sx += SIDE_EXPAND
						px += signX * (SIDE_EXPAND * 0.5)
					elseif sz > sx and sz >= 20 then
						sz += SIDE_EXPAND
						px += signX * (SIDE_EXPAND * 0.5)
					else
						px += signX * SIDE_EXPAND
					end
				end

				d.Size = Vector3.new(sx, sy, sz)
				d.CFrame = bCF * CFrame.new(px, py, pz) * CFrame.fromOrientation(rx, ry, rz)
			end
		end

		-- 3B. Seal ALL Corner Tower & Gate Wall Seams to exact 0.0-stud closure on all 4 perimeter walls!
		local wallSealSpecs: { [string]: { CenterX: number?, CenterZ: number?, BodyLen: number, CopingLen: number, HedgeLen: number } } = {
			Wall_Front_Left  = { CenterX = -94, CenterZ = 108,  BodyLen = 142, CopingLen = 143, HedgeLen = 136 },
			Wall_Front_Right = { CenterX = 94,  CenterZ = 108,  BodyLen = 142, CopingLen = 143, HedgeLen = 136 },
			Wall_West        = { CenterX = -164, CenterZ = -32, BodyLen = 282, CopingLen = 283, HedgeLen = 274 },
			Wall_East        = { CenterX = 164,  CenterZ = -32, BodyLen = 282, CopingLen = 283, HedgeLen = 274 },
			Wall_Back        = { CenterX = 0,    CenterZ = -172, BodyLen = 330, CopingLen = 331, HedgeLen = 322 },
		}
		for wallName, spec in pairs(wallSealSpecs) do
			local wallModel = defenses:FindFirstChild(wallName, true)
			if wallModel then
				for _, part in ipairs(wallModel:GetChildren()) do
					if part:IsA("BasePart") then
						local targetLen: number? = nil
						if part.Name == "WallBrickBase" or part.Name == "WallBody" then
							targetLen = spec.BodyLen
						elseif part.Name == "WallCoping" then
							targetLen = spec.CopingLen
						elseif part.Name == "TopHedge" then
							targetLen = spec.HedgeLen
						end
						if targetLen then
							local rel = bCF:ToObjectSpace(part.CFrame)
							local rx, ry, rz = rel:ToOrientation()
							local curPos = rel.Position
							local newX = if spec.CenterX ~= nil then spec.CenterX else curPos.X
							local newZ = if spec.CenterZ ~= nil then spec.CenterZ else curPos.Z
							if part.Size.X >= part.Size.Z then
								part.Size = Vector3.new(targetLen, part.Size.Y, part.Size.Z)
							else
								part.Size = Vector3.new(part.Size.X, part.Size.Y, targetLen)
							end
							part.CFrame = bCF * CFrame.new(newX, curPos.Y, newZ) * CFrame.fromOrientation(rx, ry, rz)
						end
					end
				end
			end
		end
	end

	-- 4. Build dedicated Left Moto Service Gate (Wall_West cutout at Z=-102) + Exterior Merge Driveway to Front Gate!
	CourierAlcoveBuilder.BuildLeftMotoGateAndDriveway(baseModel, slot)
end

function BaseService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	for _, slot in ipairs(SLOT_ORDER) do
		expandBaseEstate(slot)
		applyDistinctRestaurantTheme(slot)
		local bm = BaseService.GetBaseModel(slot)
		local hq = if bm then bm:FindFirstChild("RestaurantHQ") else nil
		if bm and hq and hq:IsA("Model") then
			RestaurantExpansionBuilder.BuildTierForHQ(bm, hq, slot, 1)
			RestaurantExpansionBuilder.BuildFrontWoodPavilion(bm, slot, 1)
		end
		syncBaseTeamAttributes(slot)
	end

	local function hookPendingPlayer(player: Player)
		if playerSlots[player] then
			return
		end
		player:SetAttribute("InBaseSelectLobby", true)
		if charConnections[player] then
			charConnections[player]:Disconnect()
		end
		charConnections[player] = player.CharacterAdded:Connect(function(character)
			if playerSlots[player] then
				teleportToBaseSpawn(player, character)
			else
				teleportToCentralLobby(character)
			end
		end)
		if player.Character then
			teleportToCentralLobby(player.Character)
		end
	end

	playerAddedConn = Players.PlayerAdded:Connect(hookPendingPlayer)
	playerRemovingConn = Players.PlayerRemoving:Connect(function(player)
		releaseSlot(player)
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		hookPendingPlayer(player)
	end

	turretThread = task.spawn(function()
		while isRunning do
			task.wait(0.65)
			if not isRunning then
				break
			end
			runDefenseTurretTick()
		end
	end)

	print("[Food Empire] BaseService started (4 Co-op Bases x 2 Players = 8-Player Co-op + Expanded Dual-Access Layouts ready)!")
end

function BaseService.Stop(): ()
	isRunning = false
	if turretThread then
		task.cancel(turretThread)
		turretThread = nil
	end
	if playerAddedConn then
		playerAddedConn:Disconnect()
		playerAddedConn = nil
	end
	if playerRemovingConn then
		playerRemovingConn:Disconnect()
		playerRemovingConn = nil
	end
	for player, conn in pairs(charConnections) do
		conn:Disconnect()
		charConnections[player] = nil
	end
end

return BaseService
