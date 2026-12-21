--!strict

-- CourierAlcoveBuilder:
--  1. Builds the homely, Wall-Hugging Rear Kitchen Alcove directly behind the RestaurantHQ's
--     rear kitchen service door across ALL 15 restaurant tiers (Lv.1-2 & Lv.3-15):
--       * Continuous pitched timber-and-slate roof with rafters, wrought-iron brackets & warm brass lanterns
--       * Expandable motorbike parking stalls (M1..M4) with wheel stops & slate apron
--       * Covered rider chill porch (warm stone deck, wooden & wrought-iron bench, round bistro espresso
--         table with 2 ceramic coffee cups, potted planters) — zero neon, zero ashtray, zero physical board!
--  2. Cuts the dedicated Left Moto Service Gate cleanly into Wall_West (aligned with Rear Warehouse Blvd
--     at Z = -102), builds matching limestone piers + brass-and-iron arch + swinging gate leaves that
--     auto-open for base teammates & couriers while blocking rivals, and lays the curved Exterior Side
--     Driveway merging smoothly into the Front Gate / City Road.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local PhysicsService = game:GetService("PhysicsService")
local CollectionService = game:GetService("CollectionService")

local DayNightService = require("./DayNightService")
local SeatService = require("./SeatService")

local CourierAlcoveBuilder = {}

-- Exact Wall_West gate cutout geometry (BasePivot local space)
CourierAlcoveBuilder.MOTO_GATE_X = -164.0
CourierAlcoveBuilder.MOTO_GATE_Z = -102.0
CourierAlcoveBuilder.MOTO_GATE_HALF_W = 9.5 -- 19-stud clear opening (Z = -111.5 .. -92.5)
CourierAlcoveBuilder.EXTERIOR_LANE_X = -178.0
CourierAlcoveBuilder.EXTERIOR_MERGE_Z = 122.0

local COURIER_GATE_BLOCKER_GROUP = "MotoGateRivalBlocker"
local COURIER_GATE_ALLOWED_GROUP = "MotoGateAllowed"
local collisionGroupsInitialized = false

type GateController = {
	BaseModel: Model,
	Slot: string,
	PivotN: BasePart,
	PivotS: BasePart,
	ClosedCFN: CFrame,
	ClosedCFS: CFrame,
	OpenCFN: CFrame,
	OpenCFS: CFrame,
	CenterPos: Vector3,
	IsOpen: boolean,
	CloseAt: number,
}

local gateControllers: { [string]: GateController } = {}
local gateLoopRunning = false

local function ensureGateCollisionGroups(): ()
	if collisionGroupsInitialized then
		return
	end
	collisionGroupsInitialized = true
	pcall(function()
		PhysicsService:RegisterCollisionGroup(COURIER_GATE_BLOCKER_GROUP)
	end)
	pcall(function()
		PhysicsService:RegisterCollisionGroup(COURIER_GATE_ALLOWED_GROUP)
	end)
	pcall(function()
		-- Allowed couriers & teammates pass right through the rival blocker; Default / rivals stay blocked!
		PhysicsService:CollisionGroupSetCollidable(COURIER_GATE_BLOCKER_GROUP, COURIER_GATE_ALLOWED_GROUP, false)
		PhysicsService:CollisionGroupSetCollidable(COURIER_GATE_BLOCKER_GROUP, "Default", true)
	end)
end

local function assignGroupToModel(model: Instance, groupName: string): ()
	ensureGateCollisionGroups()
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			pcall(function()
				desc.CollisionGroup = groupName
			end)
		end
	end
end

function CourierAlcoveBuilder.MarkCourierAllowed(model: Model): ()
	assignGroupToModel(model, COURIER_GATE_ALLOWED_GROUP)
end

-- Check if a player belongs to this base slot (via BaseSlot attribute or OwnerUserId)
local function isPlayerAuthorizedForBase(baseModel: Model, slot: string, player: Player): boolean
	if player:GetAttribute("BaseSlot") == slot then
		return true
	end
	local ownerId = baseModel:GetAttribute("OwnerUserId")
	if typeof(ownerId) == "number" and ownerId == player.UserId then
		return true
	end
	local coopId = baseModel:GetAttribute("CoopOwnerUserId")
	if typeof(coopId) == "number" and coopId == player.UserId then
		return true
	end
	return false
end

local function setGateOpenState(ctrl: GateController, open: boolean): ()
	if ctrl.IsOpen == open then
		return
	end
	ctrl.IsOpen = open
	local info = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local targetN = if open then ctrl.OpenCFN else ctrl.ClosedCFN
	local targetS = if open then ctrl.OpenCFS else ctrl.ClosedCFS
	if ctrl.PivotN.Parent then
		TweenService:Create(ctrl.PivotN, info, { CFrame = targetN }):Play()
	end
	if ctrl.PivotS.Parent then
		TweenService:Create(ctrl.PivotS, info, { CFrame = targetS }):Play()
	end
end

local function ensureGateProximityLoop(): ()
	if gateLoopRunning then
		return
	end
	gateLoopRunning = true

	task.spawn(function()
		while gateLoopRunning do
			task.wait(0.25)
			local now = os.clock()

			for slot, ctrl in pairs(gateControllers) do
				if not ctrl.BaseModel.Parent or not ctrl.PivotN.Parent then
					gateControllers[slot] = nil
					continue
				end

				local shouldOpen = false
				local gatePos = ctrl.CenterPos

				-- 1. Check authorized teammates near gate (also ensure they can walk/ride smoothly through blocker)
				for _, player in ipairs(Players:GetPlayers()) do
					if isPlayerAuthorizedForBase(ctrl.BaseModel, slot, player) then
						local char = player.Character
						local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
						if root and root:IsA("BasePart") then
							local dist = (root.Position - gatePos).Magnitude
							if dist <= 26 then
								shouldOpen = true
								if root.CollisionGroup ~= COURIER_GATE_ALLOWED_GROUP and char then
									assignGroupToModel(char, COURIER_GATE_ALLOWED_GROUP)
								end
								break
							end
						end
					end
				end

				-- 2. Check this base's Motorbike Couriers near gate
				if not shouldOpen then
					for _, courier in ipairs(CollectionService:GetTagged("PlayerDeliveryRunner")) do
						if courier:IsA("Model") and courier:GetAttribute("BaseSlot") == slot then
							local root = courier:FindFirstChild("HumanoidRootPart") or courier.PrimaryPart
							if root and root:IsA("BasePart") then
								if (root.Position - gatePos).Magnitude <= 30 then
									shouldOpen = true
									if root.CollisionGroup ~= COURIER_GATE_ALLOWED_GROUP then
										assignGroupToModel(courier, COURIER_GATE_ALLOWED_GROUP)
									end
									break
								end
							end
						end
					end
				end

				if shouldOpen then
					ctrl.CloseAt = now + 2.2
					setGateOpenState(ctrl, true)
				elseif ctrl.IsOpen and now >= ctrl.CloseAt then
					setGateOpenState(ctrl, false)
				end
			end
		end
	end)
end

-- ============================================================================
-- 1. WALL-HUGGING HOMELY REAR KITCHEN ALCOVE (ALL 15 RESTAURANT TIERS!)
-- ============================================================================
function CourierAlcoveBuilder.BuildRearKitchenAlcove(
	baseModel: Model,
	hq: Model,
	slot: string,
	restaurantLevel: number,
	unlockedSlots: number?
): Folder?
	local primary = hq.PrimaryPart
	local bp = baseModel:FindFirstChild("BasePivot")
	if not primary or not bp or not bp:IsA("BasePart") then
		return nil
	end

	local oldAlcove = baseModel:FindFirstChild("RearKitchenCourierAlcove")
	if oldAlcove then
		oldAlcove:Destroy()
	end

	local hqCF = primary.CFrame
	local bCF = bp.CFrame
	local tier = math.clamp(math.floor(restaurantLevel or 1), 1, 15)
	local activeSlots = math.clamp(math.floor(unlockedSlots or 2), 2, 4)

	local alcoveFolder = Instance.new("Folder")
	alcoveFolder.Name = "RearKitchenCourierAlcove"
	alcoveFolder:SetAttribute("RestaurantTier", tier)
	alcoveFolder:SetAttribute("UnlockedSlots", activeSlots)

	-- Match the RestaurantHQ's signature Classical Sandstone / Cedar / Teal-Slate / Brass palette!
	local accentAttr = baseModel:GetAttribute("AccentColor")
	local teamAccent = if typeof(accentAttr) == "Color3" then accentAttr else Color3.fromRGB(204, 168, 82)
	local richTimber = Color3.fromRGB(114, 72, 42)
	local cedarBeam = Color3.fromRGB(142, 92, 52)
	local roofSlate = Color3.fromRGB(54, 106, 122)      -- Exact match to RestaurantHQ Palace Dome & Atrium Roof!
	local roofRibCol = Color3.fromRGB(40, 82, 96)       -- Architectural standing-seam roof ribs (breaks up top-down silhouette!)
	local roofTrim = Color3.fromRGB(242, 236, 222)      -- Crisp Ivory Marble fascia/cornice matching HQ trim!
	local darkIron = Color3.fromRGB(38, 42, 50)
	local brassCol = Color3.fromRGB(232, 188, 72)
	local warmStone = Color3.fromRGB(216, 206, 188)
	local plinthStone = Color3.fromRGB(134, 124, 110)
	local slatePad = Color3.fromRGB(138, 130, 120)
	local porchTile = Color3.fromRGB(212, 200, 180)
	local lanternGlow = Color3.fromRGB(255, 198, 118)
	local planterPot = Color3.fromRGB(142, 84, 58)
	local foliageCol = Color3.fromRGB(66, 112, 64)
	local ceramicCol = Color3.fromRGB(242, 238, 230)
	local coffeeCol = Color3.fromRGB(56, 32, 18)

	-- Exact edge-to-edge architectural alignment with the real building wall (ZERO overhang past corners!):
	--  * Lv.1-2: Back wall spans X = -37.5..+37.5 at Z = -30.5, CoopBackDoor at X = +28.5 (+21.6..+35.0)
	--    -> Bikes on West (X = -17..+13, 4 x 7.5-stud stalls), Covered Porch + Door on East (X = +13..+37.2)
	--  * Lv.3-15: Rear Rotunda spans EXACTLY X = -26.0..+26.0 at Z = -59.5, Atrium_RearDoor at X = -12.5 (-19.5..-5.5)
	--    -> Flush edge-to-edge X = -26.0..+26.0! Covered Porch & Open Archway on West (-26.0..+1.6),
	--       4 crisp 6.0-stud Bike Stalls cleanly tucked along the solid Rotunda back wall on East (+1.6..+25.6)!
	local rearWallZ: number
	local doorX: number
	local stallW: number
	local bayStartX: number
	local porchMinX: number
	local porchMaxX: number
	local totalMinX: number
	local totalMaxX: number

	if tier <= 2 then
		rearWallZ = -31.2
		doorX = 28.5
		stallW = 7.5
		bayStartX = -17.0
		porchMinX = 13.0
		porchMaxX = 37.0
		totalMinX = -18.2
		totalMaxX = 37.5
	else
		rearWallZ = -60.2
		doorX = -12.5
		stallW = 6.0
		porchMinX = -25.8
		porchMaxX = 1.6
		bayStartX = 1.6
		totalMinX = -26.0
		totalMaxX = 26.0
	end

	-- Compute safe alcove depth so it NEVER encroaches onto Rear Warehouse Boulevard (base-local Z = -90.8):
	local wallInBase = bCF:PointToObjectSpace((hqCF * CFrame.new(0, 0, rearWallZ)).Position)
	local distToBlvd = math.abs(-91.0 - wallInBase.Z)
	local alcoveDepth = if tier <= 2 then math.min(16.0, math.max(10.8, distToBlvd)) else math.clamp(distToBlvd, 10.4, 11.2)

	local frontZ = rearWallZ
	local backZ = rearWallZ - alcoveDepth
	local midZ = (frontZ + backZ) * 0.5

	local totalBaysW = 4 * stallW
	local bikesMinX = bayStartX
	local totalW = totalMaxX - totalMinX
	local totalCX = (totalMinX + totalMaxX) * 0.5

	-- Floor top Y in HQ-local space (~0.35 aligns cleanly with courtyard slabs)
	local baseFloorY = bCF.Position.Y + bp.Size.Y * 0.5
	local hqOriginY = hqCF.Position.Y
	local groundY = baseFloorY - hqOriginY -- Local Y of estate ground surface!

	local function addPart(
		name: string,
		sz: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		collide: boolean?,
		transp: number?,
		shape: Enum.PartType?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = sz
		p.CFrame = hqCF * relCF
		p.Color = col
		p.Material = mat
		p.Anchored = true
		p.CanCollide = if collide == nil then true else collide
		p.CanTouch = false
		p.CanQuery = p.CanCollide
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if transp then
			p.Transparency = transp
		end
		if shape then
			p.Shape = shape
		end
		p.Parent = alcoveFolder
		return p
	end

	local function addLantern(tag: string, lx: number, ly: number, lz: number): ()
		addPart(tag .. "_Cord", Vector3.new(0.14, 1.35, 0.14), CFrame.new(lx, ly + 0.95, lz), darkIron, Enum.Material.Metal, false)
		addPart(tag .. "_Cap", Vector3.new(1.05, 0.24, 1.05), CFrame.new(lx, ly + 0.36, lz), brassCol, Enum.Material.Metal, false)
		local globe = addPart(tag .. "_Globe", Vector3.new(0.82, 1.05, 0.82), CFrame.new(lx, ly - 0.22, lz), lanternGlow, Enum.Material.Neon, false, 0.08)
		addPart(tag .. "_Base", Vector3.new(0.95, 0.20, 0.95), CFrame.new(lx, ly - 0.80, lz), darkIron, Enum.Material.Metal, false)
		local pl = Instance.new("PointLight")
		pl.Color = lanternGlow
		pl.Range = 26
		pl.Brightness = 0.72
		pl.Shadows = false
		pl.Parent = globe
	end

	local function addPlanter(tag: string, px: number, pz: number): ()
		addPart(tag .. "_Pot", Vector3.new(2.2, 1.8, 2.2), CFrame.new(px, groundY + 1.15, pz), planterPot, Enum.Material.Brick, true)
		addPart(tag .. "_Rim", Vector3.new(2.5, 0.28, 2.5), CFrame.new(px, groundY + 2.10, pz), warmStone, Enum.Material.Limestone, false)
		addPart(tag .. "_Soil", Vector3.new(1.9, 0.18, 1.9), CFrame.new(px, groundY + 2.02, pz), coffeeCol, Enum.Material.Mud, false)
		addPart(tag .. "_BushA", Vector3.new(2.4, 2.3, 2.4), CFrame.new(px, groundY + 3.2, pz), foliageCol, Enum.Material.Grass, false, nil, Enum.PartType.Ball)
		addPart(tag .. "_BushB", Vector3.new(1.7, 1.7, 1.7), CFrame.new(px + 0.3, groundY + 4.3, pz - 0.15), Color3.fromRGB(78, 128, 72), Enum.Material.Grass, false, nil, Enum.PartType.Ball)
	end

	-- ------------------------------------------------------------------------
	-- A. GROUND SLATE BIKE PAD + RAISED WARM TRAVERTINE PORCH DECK
	-- ------------------------------------------------------------------------
	local bikeZoneW = totalBaysW + 0.6
	local bikeZoneCX = bikesMinX + totalBaysW * 0.5
	addPart("BikeApron_Slab", Vector3.new(bikeZoneW, 0.16, alcoveDepth + 0.8), CFrame.new(bikeZoneCX, groundY + 0.08, midZ - 0.15), slatePad, Enum.Material.Slate, false)
	addPart("BikeApron_CurbBack", Vector3.new(bikeZoneW + 0.4, 0.22, 0.6), CFrame.new(bikeZoneCX, groundY + 0.11, backZ - 0.45), warmStone, Enum.Material.Limestone, false)

	local porchW = (porchMaxX - porchMinX)
	local porchCX = (porchMinX + porchMaxX) * 0.5
	addPart("PorchDeck_Stone", Vector3.new(porchW, 0.30, alcoveDepth + 0.4), CFrame.new(porchCX, groundY + 0.15, midZ), porchTile, Enum.Material.Limestone, true)
	addPart("PorchDeck_EdgeTrim", Vector3.new(porchW + 0.2, 0.32, 0.65), CFrame.new(porchCX, groundY + 0.16, backZ - 0.3), warmStone, Enum.Material.Limestone, false)

	local backEdgeBase = bCF:PointToObjectSpace((hqCF * CFrame.new(totalCX, 0, backZ)).Position)
	local gapToBlvd = math.abs(-91.2 - backEdgeBase.Z)
	if gapToBlvd > 1.0 and gapToBlvd < 60.0 then
		local connZ = backZ - gapToBlvd * 0.5
		addPart("AlcoveToBlvd_Connector", Vector3.new(totalBaysW + 2.0, 0.14, gapToBlvd + 1.4), CFrame.new(bikeZoneCX, groundY + 0.07, connZ), slatePad, Enum.Material.Slate, false)
	end

	-- ------------------------------------------------------------------------
	-- B. ARCHITECTURAL TEAL-SLATE & IVORY MARBLE VERANDA ROOF (MATCHES HQ PALACE!)
	-- ------------------------------------------------------------------------
	local eaveY = groundY + 10.6
	local ridgeY = groundY + 13.8

	addPart("Roof_FrontLedger", Vector3.new(totalW + 0.6, 0.85, 0.85), CFrame.new(totalCX, ridgeY - 0.35, frontZ - 0.15), roofTrim, Enum.Material.Marble, false)
	addPart("Roof_RearEaveBeam", Vector3.new(totalW + 1.4, 0.95, 1.05), CFrame.new(totalCX, eaveY + 0.08, backZ - 0.55), roofTrim, Enum.Material.Marble, false)
	addPart("Roof_BrassEaveTrim", Vector3.new(totalW + 1.65, 0.28, 1.22), CFrame.new(totalCX, eaveY - 0.38, backZ - 0.55), brassCol, Enum.Material.Metal, false)
	addPart("Roof_BrassUpperTrim", Vector3.new(totalW + 1.65, 0.24, 1.22), CFrame.new(totalCX, eaveY + 0.60, backZ - 0.55), brassCol, Enum.Material.Metal, false)

	local fullSlopeLen = math.sqrt((alcoveDepth + 1.6) ^ 2 + (ridgeY - eaveY) ^ 2) + 0.5
	local leanAngle = math.atan2(ridgeY - eaveY, alcoveDepth + 1.6)
	local roofMidY = (ridgeY + eaveY) * 0.5 + 0.42
	local roofMidZ = (frontZ + (backZ - 1.0)) * 0.5

	addPart(
		"Roof_TimberSoffit",
		Vector3.new(totalW + 1.0, 0.36, fullSlopeLen - 0.2),
		CFrame.new(totalCX, roofMidY - 0.26, roofMidZ) * CFrame.Angles(-leanAngle, 0, 0),
		cedarBeam,
		Enum.Material.WoodPlanks,
		true
	)
	addPart(
		"Roof_SlateShingles",
		Vector3.new(totalW + 1.4, 0.46, fullSlopeLen + 0.2),
		CFrame.new(totalCX, roofMidY + 0.16, roofMidZ) * CFrame.Angles(-leanAngle, 0, 0),
		roofSlate,
		Enum.Material.Slate,
		true
	)
	addPart("Roof_SideCapL", Vector3.new(0.65, 0.72, fullSlopeLen + 0.35), CFrame.new(totalMinX - 0.45, roofMidY + 0.12, roofMidZ) * CFrame.Angles(-leanAngle, 0, 0), roofTrim, Enum.Material.Marble, false)
	addPart("Roof_SideCapR", Vector3.new(0.65, 0.72, fullSlopeLen + 0.35), CFrame.new(totalMaxX + 0.45, roofMidY + 0.12, roofMidZ) * CFrame.Angles(-leanAngle, 0, 0), roofTrim, Enum.Material.Marble, false)
	addPart("Roof_RidgeFlashing", Vector3.new(totalW + 1.8, 0.52, 0.85), CFrame.new(totalCX, ridgeY + 0.52, frontZ - 0.12), brassCol, Enum.Material.Metal, false)

	local ribCount = math.max(6, math.floor(totalW / 6.5))
	for ri = 0, ribCount do
		local rx = totalMinX + 0.8 + (ri / ribCount) * (totalW - 1.6)
		addPart(
			"Roof_SeamRib_" .. tostring(ri),
			Vector3.new(0.32, 0.22, fullSlopeLen + 0.15),
			CFrame.new(rx, roofMidY + 0.44, roofMidZ) * CFrame.Angles(-leanAngle, 0, 0),
			roofRibCol,
			Enum.Material.Metal,
			false
		)
		if ri % 2 == 0 then
			addPart(
				"Roof_Rafter_" .. tostring(ri),
				Vector3.new(0.45, 0.52, fullSlopeLen - 0.8),
				CFrame.new(rx, roofMidY - 0.52, roofMidZ) * CFrame.Angles(-leanAngle, 0, 0),
				richTimber,
				Enum.Material.Wood,
				false
			)
		end
	end

	local dividerX = if tier <= 2 then (porchMinX - 0.2) else (bayStartX - 0.2)
	local postXs = { totalMinX + 0.65, dividerX, totalMaxX - 0.65 }
	local postH = eaveY - (groundY + 1.5)
	local colColor = if tier >= 3 then roofTrim else richTimber
	local colMat = if tier >= 3 then Enum.Material.Marble else Enum.Material.Wood
	for pi, px in ipairs(postXs) do
		local pTag = "AlcovePost_" .. tostring(pi)
		addPart(pTag .. "_Plinth", Vector3.new(1.7, 1.5, 1.7), CFrame.new(px, groundY + 0.75, backZ - 0.55), plinthStone, Enum.Material.Cobblestone, true)
		addPart(pTag .. "_Cap", Vector3.new(1.95, 0.24, 1.95), CFrame.new(px, groundY + 1.60, backZ - 0.55), warmStone, Enum.Material.Limestone, false)
		addPart(pTag .. "_Shaft", Vector3.new(1.0, postH, 1.0), CFrame.new(px, groundY + 1.65 + postH * 0.5, backZ - 0.55), colColor, colMat, true)
		addPart(pTag .. "_Collar", Vector3.new(1.32, 0.36, 1.32), CFrame.new(px, eaveY - 0.52, backZ - 0.55), brassCol, Enum.Material.Metal, false)
		addPart(
			pTag .. "_BracketL",
			Vector3.new(0.22, 2.0, 0.22),
			CFrame.new(px - 0.85, eaveY - 1.1, backZ - 0.55) * CFrame.Angles(0, 0, math.rad(-42)),
			darkIron,
			Enum.Material.Metal,
			false
		)
		addPart(
			pTag .. "_BracketR",
			Vector3.new(0.22, 2.0, 0.22),
			CFrame.new(px + 0.85, eaveY - 1.1, backZ - 0.55) * CFrame.Angles(0, 0, math.rad(42)),
			darkIron,
			Enum.Material.Metal,
			false
		)
	end

	local railStartX = if tier <= 2 then (porchMinX + 0.5) else (doorX + 6.8)
	local railEndX = if tier <= 2 then (doorX - 5.2) else (porchMaxX - 0.6)
	local railW = railEndX - railStartX
	if railW > 3.0 then
		local railCX = (railStartX + railEndX) * 0.5
		addPart("PorchRail_Top", Vector3.new(railW, 0.24, 0.24), CFrame.new(railCX, groundY + 3.2, backZ - 0.55), darkIron, Enum.Material.Metal, true)
		addPart("PorchRail_Bot", Vector3.new(railW, 0.20, 0.20), CFrame.new(railCX, groundY + 0.75, backZ - 0.55), darkIron, Enum.Material.Metal, false)
		local balCount = math.floor(railW / 1.4)
		for bi = 0, balCount do
			local bx = railStartX + (bi / math.max(1, balCount)) * railW
			addPart("PorchRail_Bal_" .. tostring(bi), Vector3.new(0.14, 2.45, 0.14), CFrame.new(bx, groundY + 1.98, backZ - 0.55), darkIron, Enum.Material.Metal, false)
		end
	end

	-- ------------------------------------------------------------------------
	-- C. EXPANDABLE MOTORBIKE PARKING BAYS (M1..M4) + WAYPOINT MARKERS
	-- ------------------------------------------------------------------------
	local baysFolder = Instance.new("Folder")
	baysFolder.Name = "ParkingBays"
	baysFolder.Parent = alcoveFolder

	for i = 1, 4 do
		local bayCX = bikesMinX + (i - 0.5) * stallW
		local isUnlocked = i <= activeSlots
		local lineCol = if isUnlocked then teamAccent else Color3.fromRGB(96, 94, 90)

		-- Subtle stall dividers & rubberized wheel stop
		addPart("BayDivider_" .. tostring(i), Vector3.new(0.28, 0.08, alcoveDepth - 2.6), CFrame.new(bayCX - stallW * 0.5, groundY + 0.18, midZ), lineCol, Enum.Material.SmoothPlastic, false)
		if i == 4 then
			addPart("BayDivider_End", Vector3.new(0.28, 0.08, alcoveDepth - 2.6), CFrame.new(bayCX + stallW * 0.5, groundY + 0.18, midZ), lineCol, Enum.Material.SmoothPlastic, false)
		end
		addPart("WheelStop_" .. tostring(i), Vector3.new(4.2, 0.42, 0.72), CFrame.new(bayCX, groundY + 0.34, frontZ - 2.4), warmStone, Enum.Material.Limestone, true)

		-- Invisible Bay Anchor (faces -Z toward Rear Warehouse Blvd, ready to pull straight out!)
		local marker = Instance.new("Part")
		marker.Name = "Bay_" .. tostring(i)
		marker.Size = Vector3.new(1, 0.2, 1)
		marker.CFrame = hqCF * CFrame.new(bayCX, groundY + 0.25, midZ - 0.4)
		marker.Transparency = 1
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanQuery = false
		marker:SetAttribute("BayIndex", i)
		marker:SetAttribute("Unlocked", isUnlocked)
		marker.Parent = baysFolder

		-- Warm brass overhead lanterns over pairs of bays (M1-2 & M3-4)
		if i == 1 or i == 3 then
			addLantern("BayLantern_" .. tostring(i), bayCX + stallW * 0.5, eaveY + 0.25, midZ)
		end
	end

	-- ------------------------------------------------------------------------
	-- D. HOMELY COVERED RIDER CHILL LOUNGE (BENCH, ESPRESSO TABLE, PLANTERS — NO NEON/ASHTRAY/BOARD!)
	-- ------------------------------------------------------------------------
	local loungeX = if tier <= 2 then (porchMinX + 4.4) else -2.1
	local benchZ = frontZ - math.min(2.4, alcoveDepth * 0.22)
	local tableX = if tier <= 2 then (loungeX + 4.8) else -22.6
	local tableZ = frontZ - math.min(6.4, alcoveDepth * 0.52)

	local benchModel = Instance.new("Model")
	benchModel.Name = "RiderChillBench"
	benchModel.Parent = alcoveFolder

	local function addBenchPart(n: string, sz: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, collide: boolean?): Part
		local p = addPart(n, sz, relCF, col, mat, collide)
		p.Parent = benchModel
		return p
	end

	local benchLen = if tier <= 2 then 6.4 else 5.6
	addBenchPart("CourierLoungePlank", Vector3.new(benchLen, 0.34, 2.0), CFrame.new(loungeX, groundY + 1.95, benchZ), cedarBeam, Enum.Material.WoodPlanks, true)
	addBenchPart("CourierLoungeBack", Vector3.new(benchLen, 1.45, 0.28), CFrame.new(loungeX, groundY + 3.15, benchZ + 0.92) * CFrame.Angles(math.rad(10), 0, 0), cedarBeam, Enum.Material.WoodPlanks, true)
	local legSpan = benchLen * 0.42
	for _, bx in ipairs({ -legSpan, 0, legSpan }) do
		addBenchPart("BenchLegF", Vector3.new(0.28, 1.65, 0.28), CFrame.new(loungeX + bx, groundY + 1.12, benchZ - 0.72), darkIron, Enum.Material.Metal, true)
		addBenchPart("BenchLegB", Vector3.new(0.28, 3.35, 0.28), CFrame.new(loungeX + bx, groundY + 1.98, benchZ + 0.85), darkIron, Enum.Material.Metal, true)
	end
	local seatSpan = benchLen * 0.26
	for _, sx in ipairs({ -seatSpan, seatSpan }) do
		local seat = Instance.new("Seat")
		seat.Name = "ChillSeat"
		seat.Size = Vector3.new(2.0, 0.3, 1.6)
		seat.CFrame = hqCF * CFrame.new(loungeX + sx, groundY + 2.25, benchZ - 0.1)
		seat.Transparency = 1
		seat.Anchored = true
		seat.CanCollide = false
		seat.Parent = benchModel
	end

	-- 2. Small Round Bistro Espresso Table + 2 Ceramic Espresso Cups (clean, classy, zero ashtray!)
	addPart("EspressoTable_Base", Vector3.new(0.30, 1.9, 1.9), CFrame.new(tableX, groundY + 0.48, tableZ) * CFrame.Angles(0, 0, math.rad(90)), darkIron, Enum.Material.Metal, true, nil, Enum.PartType.Cylinder)
	addPart("EspressoTable_Post", Vector3.new(2.7, 0.36, 0.36), CFrame.new(tableX, groundY + 1.75, tableZ) * CFrame.Angles(0, 0, math.rad(90)), darkIron, Enum.Material.Metal, true, nil, Enum.PartType.Cylinder)
	addPart("EspressoTable_Top", Vector3.new(0.26, 3.2, 3.2), CFrame.new(tableX, groundY + 3.15, tableZ) * CFrame.Angles(0, 0, math.rad(90)), warmStone, Enum.Material.Marble, true, nil, Enum.PartType.Cylinder)
	addPart("EspressoTable_BrassRim", Vector3.new(0.20, 3.32, 3.32), CFrame.new(tableX, groundY + 3.10, tableZ) * CFrame.Angles(0, 0, math.rad(90)), brassCol, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)

	for ci, cupOff in ipairs({ Vector3.new(-0.55, 0, -0.35), Vector3.new(0.55, 0, 0.40) }) do
		local cx = tableX + cupOff.X
		local cz = tableZ + cupOff.Z
		addPart("Saucer_" .. tostring(ci), Vector3.new(0.08, 0.72, 0.72), CFrame.new(cx, groundY + 3.32, cz) * CFrame.Angles(0, 0, math.rad(90)), ceramicCol, Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
		addPart("EspressoCup_" .. tostring(ci), Vector3.new(0.42, 0.46, 0.46), CFrame.new(cx, groundY + 3.55, cz) * CFrame.Angles(0, 0, math.rad(90)), ceramicCol, Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
		addPart("EspressoFill_" .. tostring(ci), Vector3.new(0.06, 0.36, 0.36), CFrame.new(cx, groundY + 3.74, cz) * CFrame.Angles(0, 0, math.rad(90)), coffeeCol, Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
	end

	-- 3. Potted Bistro Planters framing the chill porch cleanly without blocking the door or espresso table
	if tier <= 2 then
		addPlanter("AlcovePlanter_L", porchMinX + 1.2, backZ + 1.2)
		addPlanter("AlcovePlanter_R", porchMaxX - 1.2, backZ + 1.2)
	else
		addPlanter("AlcovePlanter_L", porchMinX + 1.5, frontZ - 2.0)
		addPlanter("AlcovePlanter_R", doorX + 6.5, backZ + 1.4)
	end

	-- 4. Warm Brass Hanging Porch Lanterns (over lounge + over kitchen back door)
	addLantern("PorchLantern_Lounge", loungeX, eaveY + 0.18, midZ)
	addLantern("PorchLantern_Door", doorX, eaveY + 0.35, frontZ - 2.4)

	-- 5. Waiter Handoff & Rider Idle Waypoint Anchors (ready for Step 2 AI!)
	local handoffPt = addPart("WaiterHandoffAnchor", Vector3.new(1, 0.2, 1), CFrame.new(doorX, groundY + 0.4, frontZ - 4.8), warmStone, Enum.Material.SmoothPlastic, false, 1)
	handoffPt:SetAttribute("Role", "WaiterHandoff")
	local chillPt1 = addPart("RiderChillAnchor_1", Vector3.new(1, 0.2, 1), CFrame.new(loungeX, groundY + 0.4, benchZ - 2.2), warmStone, Enum.Material.SmoothPlastic, false, 1)
	chillPt1:SetAttribute("Role", "RiderChill")
	local chillPt2 = addPart("RiderChillAnchor_2", Vector3.new(1, 0.2, 1), CFrame.new(tableX, groundY + 0.4, tableZ - 2.4), warmStone, Enum.Material.SmoothPlastic, false, 1)
	chillPt2:SetAttribute("Role", "RiderChill")

	alcoveFolder.Parent = baseModel
	DayNightService.ApplyLightsToSubtree(alcoveFolder)
	SeatService.RefreshModel(alcoveFolder, true)
	return alcoveFolder
end

-- ============================================================================
-- 2. LEFT MOTO SERVICE GATE (WALL_WEST CUTOUT) + EXTERIOR MERGE DRIVEWAY
-- ============================================================================
function CourierAlcoveBuilder.BuildLeftMotoGateAndDriveway(baseModel: Model, slot: string): Folder?
	local bp = baseModel:FindFirstChild("BasePivot")
	if not bp or not bp:IsA("BasePart") then
		return nil
	end
	ensureGateCollisionGroups()

	local bCF = bp.CFrame
	local groundY = bp.Size.Y * 0.5
	local gateX = CourierAlcoveBuilder.MOTO_GATE_X
	local gateZ = CourierAlcoveBuilder.MOTO_GATE_Z
	local halfOpen = CourierAlcoveBuilder.MOTO_GATE_HALF_W
	local openMinZ = gateZ - halfOpen -- -111.5
	local openMaxZ = gateZ + halfOpen -- -92.5

	local accentAttr = baseModel:GetAttribute("AccentColor")
	local teamAccent = if typeof(accentAttr) == "Color3" then accentAttr else Color3.fromRGB(204, 168, 82)
	local pathColor = Color3.fromRGB(142, 134, 122)
	local curbColor = Color3.fromRGB(206, 196, 178)
	local stonePier = Color3.fromRGB(196, 186, 168)
	local darkIron = Color3.fromRGB(34, 38, 46)
	local brassCol = Color3.fromRGB(218, 178, 82)
	local lanternGlow = Color3.fromRGB(255, 190, 108)

	-- 2A. Cleanly split Wall_West around Z = -111.5 .. -92.5 (idempotent via attribute!)
	local defenses = baseModel:FindFirstChild("Defenses")
	if defenses and not baseModel:GetAttribute("WallWestSplitForMotoGate") then
		local wallWest = defenses:FindFirstChild("Wall_West", true)
		if wallWest then
			baseModel:SetAttribute("WallWestSplitForMotoGate", true)

			-- Original Wall_West spans Z = -173 .. +109 (length 282, center -32)
			-- Split into:
			--   North piece: Z = -173 .. -111.5 (len = 61.5, center = -142.25)
			--   South piece: Z = -92.5 .. +109  (len = 201.5, center = +8.25)
			local northLen = 61.5
			local northCZ = -142.25
			local southLen = 201.5
			local southCZ = 8.25

			local northClone = wallWest:Clone()
			northClone.Name = "Wall_West_NorthOfMotoGate"
			-- Strip cloned piers/lanterns from North clone so South piers aren't duplicated
			for _, child in ipairs(northClone:GetChildren()) do
				if child:IsA("BasePart") then
					local cn = child.Name
					if cn ~= "WallBrickBase" and cn ~= "WallBody" and cn ~= "WallCoping" and cn ~= "TopHedge" then
						child:Destroy()
					end
				end
			end
			northClone.Parent = wallWest.Parent

			-- Remove any original Wall_West pier/cap/lantern overlapping the new Moto Gate opening (Z = -117..-88)
			for _, child in ipairs(wallWest:GetChildren()) do
				if child:IsA("BasePart") then
					local cn = child.Name
					if cn ~= "WallBrickBase" and cn ~= "WallBody" and cn ~= "WallCoping" and cn ~= "TopHedge" then
						local relPos = bCF:PointToObjectSpace(child.Position)
						if relPos.Z >= (openMinZ - 5.5) and relPos.Z <= (openMaxZ + 5.5) then
							child:Destroy()
						end
					end
				end
			end

			local function resizeWallSegment(model: Instance, segLen: number, segCZ: number): ()
				for _, part in ipairs(model:GetChildren()) do
					if part:IsA("BasePart") then
						local n = part.Name
						if n == "WallBrickBase" or n == "WallBody" or n == "WallCoping" or n == "TopHedge" then
							local rel = bCF:ToObjectSpace(part.CFrame)
							local rx, ry, rz = rel:ToOrientation()
							local curPos = rel.Position
							local adjLen = if n == "TopHedge" then math.max(8, segLen - 2.0) else segLen
							if part.Size.X >= part.Size.Z then
								part.Size = Vector3.new(adjLen, part.Size.Y, part.Size.Z)
							else
								part.Size = Vector3.new(part.Size.X, part.Size.Y, adjLen)
							end
							part.CFrame = bCF * CFrame.new(gateX, curPos.Y, segCZ) * CFrame.fromOrientation(rx, ry, rz)
						end
					end
				end
			end

			resizeWallSegment(northClone, northLen, northCZ)
			resizeWallSegment(wallWest, southLen, southCZ)
		end
	end

	-- 2B. Build Dedicated Left Moto Service Gate & Exterior Merge Driveway Folder
	local oldGateFolder = baseModel:FindFirstChild("LeftMotoGateAndDriveway")
	if oldGateFolder then
		oldGateFolder:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "LeftMotoGateAndDriveway"

	local function addBasePart(
		name: string,
		sz: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		collide: boolean?,
		transp: number?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = sz
		p.CFrame = bCF * relCF
		p.Color = col
		p.Material = mat
		p.Anchored = true
		p.CanCollide = if collide == nil then true else collide
		p.CanTouch = false
		p.CanQuery = p.CanCollide
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if transp then
			p.Transparency = transp
		end
		p.Parent = folder
		return p
	end

	-- Matching Limestone & Brass Gate Piers flanking the 19-stud opening
	for _, side in ipairs({ -1, 1 }) do
		local tag = if side < 0 then "N" else "S"
		local pz = if side < 0 then (openMinZ - 1.2) else (openMaxZ + 1.2)
		addBasePart("MotoPierBase_" .. tag, Vector3.new(4.8, 2.2, 3.6), CFrame.new(gateX, groundY + 1.1, pz), Color3.fromRGB(132, 122, 108), Enum.Material.Cobblestone, true)
		addBasePart("MotoPierShaft_" .. tag, Vector3.new(4.2, 11.8, 3.0), CFrame.new(gateX, groundY + 7.8, pz), stonePier, Enum.Material.Limestone, true)
		addBasePart("MotoPierCap_" .. tag, Vector3.new(4.9, 0.8, 3.7), CFrame.new(gateX, groundY + 14.0, pz), curbColor, Enum.Material.Limestone, true)
		addBasePart("MotoPierBrass_" .. tag, Vector3.new(4.5, 0.35, 3.3), CFrame.new(gateX, groundY + 13.3, pz), brassCol, Enum.Material.Metal, false)
		-- Warm Brass Gate Pier Lantern
		local lamp = addBasePart("MotoPierLamp_" .. tag, Vector3.new(1.3, 1.55, 1.3), CFrame.new(gateX, groundY + 15.2, pz), lanternGlow, Enum.Material.Neon, false, 0.08)
		addBasePart("MotoPierLampCap_" .. tag, Vector3.new(1.6, 0.32, 1.6), CFrame.new(gateX, groundY + 16.1, pz), darkIron, Enum.Material.Metal, false)
		local pl = Instance.new("PointLight")
		pl.Color = lanternGlow
		pl.Range = 34
		pl.Brightness = 0.78
		pl.Shadows = false
		pl.Parent = lamp
	end

	-- Overhead Wrought-Iron & Brass Arch Header (14 studs clear headroom!)
	addBasePart("MotoGate_ArchHeader", Vector3.new(2.2, 1.8, 22.8), CFrame.new(gateX, groundY + 14.2, gateZ), darkIron, Enum.Material.Metal, true)
	addBasePart("MotoGate_BrassCrest", Vector3.new(2.5, 0.5, 16.0), CFrame.new(gateX, groundY + 15.35, gateZ), brassCol, Enum.Material.Metal, false)
	addBasePart("MotoGate_AccentBand", Vector3.new(2.4, 0.4, 18.0), CFrame.new(gateX, groundY + 13.4, gateZ), teamAccent, Enum.Material.SmoothPlastic, false)

	-- Twin Swinging Wrought-Iron Gate Leaves (auto-open for teammates & couriers!)
	local function buildGateLeaf(tag: string, hingeZ: number, leafDirZ: number): (BasePart, CFrame, CFrame)
		local pivotCF = bCF * CFrame.new(gateX, groundY + 5.6, hingeZ)
		local pivot = Instance.new("Part")
		pivot.Name = "MotoGatePivot_" .. tag
		pivot.Size = Vector3.new(0.6, 10.6, 0.6)
		pivot.CFrame = pivotCF
		pivot.Color = darkIron
		pivot.Material = Enum.Material.Metal
		pivot.Anchored = true
		pivot.CanCollide = false
		pivot.CanQuery = false
		pivot.Parent = folder

		local leafW = halfOpen - 0.55 -- ~8.95 studs per leaf
		local function weldBar(bName: string, sz: Vector3, localOff: CFrame, col: Color3): ()
			local p = Instance.new("Part")
			p.Name = bName
			p.Size = sz
			p.CFrame = pivotCF * localOff
			p.Color = col
			p.Material = Enum.Material.Metal
			p.Anchored = false
			p.CanCollide = false
			p.CanQuery = false
			p.Massless = true
			p.Parent = pivot
			local w = Instance.new("WeldConstraint")
			w.Part0 = pivot
			w.Part1 = p
			w.Parent = p
		end

		local midOffZ = leafDirZ * (leafW * 0.5)
		weldBar("TopRail_" .. tag, Vector3.new(0.42, 0.45, leafW), CFrame.new(0, 4.8, midOffZ), darkIron)
		weldBar("MidRail_" .. tag, Vector3.new(0.36, 0.36, leafW), CFrame.new(0, 0.0, midOffZ), brassCol)
		weldBar("BotRail_" .. tag, Vector3.new(0.45, 0.55, leafW), CFrame.new(0, -4.8, midOffZ), darkIron)
		for bi = 1, 6 do
			local bz = leafDirZ * (bi * (leafW / 6.5))
			weldBar("Picket_" .. tag .. "_" .. tostring(bi), Vector3.new(0.24, 9.6, 0.24), CFrame.new(0, 0, bz), darkIron)
			weldBar("Finial_" .. tag .. "_" .. tostring(bi), Vector3.new(0.34, 0.55, 0.34), CFrame.new(0, 5.15, bz), brassCol)
		end

		-- Swing outward to the West (-X) so bikes rolling through have zero obstruction
		local openAngle = if leafDirZ > 0 then math.rad(-88) else math.rad(88)
		return pivot, pivotCF, pivotCF * CFrame.Angles(0, openAngle, 0)
	end

	local pivotN, closedN, openN = buildGateLeaf("N", openMinZ + 0.3, 1)
	local pivotS, closedS, openS = buildGateLeaf("S", openMaxZ - 0.3, -1)

	-- Invisible Rival-Only Collision Blocker (allows base teammates & couriers, blocks Rival raiders!)
	local blocker = addBasePart(
		"MotoGate_RivalBlocker",
		Vector3.new(1.4, 12.0, halfOpen * 2),
		CFrame.new(gateX, groundY + 6.0, gateZ),
		darkIron,
		Enum.Material.SmoothPlastic,
		true,
		1
	)
	pcall(function()
		blocker.CollisionGroup = COURIER_GATE_BLOCKER_GROUP
	end)

	-- 2C. EXTERIOR SIDE DRIVEWAY (WALL_WEST -> CURVES AROUND FRONT-LEFT CORNER -> MERGES INTO FRONT GATE ROAD!)
	local extX = CourierAlcoveBuilder.EXTERIOR_LANE_X -- -178 (14 studs outside Wall_West at -164)
	local mergeZ = CourierAlcoveBuilder.EXTERIOR_MERGE_Z -- +122 (right outside GrandFrontGate at +112!)
	local roadW = 16.0
	local roadY = groundY + 0.08

	-- Underlying walkable ground support strip so bikes never fall off estate edge outside Wall_West
	local extFloorH = bp.Size.Y
	addBasePart("ExtGround_WestStrip", Vector3.new(28.0, extFloorH, 256.0), CFrame.new(extX - 2.0, 0, 12.0), bp.Color, bp.Material, true)
	addBasePart("ExtGround_FrontMerge", Vector3.new(196.0, extFloorH, 28.0), CFrame.new(-88.0, 0, mergeZ), bp.Color, bp.Material, true)

	-- 1. Gate Threshold Apron (connects Rear Warehouse Blvd X=-160 through Moto Gate X=-164 out to X=-186)
	addBasePart("ExtDrive_GateApron", Vector3.new(28.0, 0.16, roadW + 2.0), CFrame.new(-172.0, roadY, gateZ), pathColor, Enum.Material.Slate, false)
	addBasePart("ExtDrive_GateCurbN", Vector3.new(24.0, 0.22, 0.9), CFrame.new(-174.0, roadY + 0.05, gateZ - (roadW * 0.5 + 1.2)), curbColor, Enum.Material.Limestone, false)

	-- 2. Exterior West Straightaway (runs cleanly South outside Wall_West from Z = -102 down to Z = +122)
	local straightLen = (mergeZ - gateZ) + roadW
	local straightCZ = (gateZ + mergeZ) * 0.5
	addBasePart("ExtDrive_WestStraight", Vector3.new(roadW, 0.16, straightLen), CFrame.new(extX, roadY, straightCZ), pathColor, Enum.Material.Slate, false)
	addBasePart("ExtDrive_WestCurbOut", Vector3.new(0.95, 0.22, straightLen + 1.0), CFrame.new(extX - roadW * 0.5 - 0.5, roadY + 0.05, straightCZ), curbColor, Enum.Material.Limestone, false)
	addBasePart("ExtDrive_WestCurbIn", Vector3.new(0.95, 0.22, mergeZ - openMaxZ - 8.0), CFrame.new(extX + roadW * 0.5 + 0.5, roadY + 0.05, (openMaxZ + mergeZ - 8.0) * 0.5), curbColor, Enum.Material.Limestone, false)

	-- 3. Front-Left Merge Lane (sweeps East from X = -178 straight into Front Gate / City Road at X = 0, Z = +122!)
	local mergeLen = math.abs(extX) + roadW * 0.5 + 12.0
	local mergeCX = (extX - roadW * 0.5 + 12.0) * 0.5
	addBasePart("ExtDrive_FrontMerge", Vector3.new(mergeLen, 0.16, roadW), CFrame.new(mergeCX, roadY, mergeZ), pathColor, Enum.Material.Slate, false)
	addBasePart("ExtDrive_MergeCurbS", Vector3.new(mergeLen, 0.22, 0.95), CFrame.new(mergeCX, roadY + 0.05, mergeZ + roadW * 0.5 + 0.5), curbColor, Enum.Material.Limestone, false)
	addBasePart("ExtDrive_MergeCurbN", Vector3.new(146.0, 0.22, 0.95), CFrame.new(-96.0, roadY + 0.05, mergeZ - roadW * 0.5 - 0.5), curbColor, Enum.Material.Limestone, false)

	-- Subtle warm brass road stripes & wrought-iron driveway lamps guiding riders around the merge corner
	for li, lPos in ipairs({
		Vector3.new(extX - 9.5, 0, -45),
		Vector3.new(extX - 9.5, 0, 45),
		Vector3.new(extX - 9.5, 0, mergeZ + 8.5),
		Vector3.new(-92, 0, mergeZ + 9.5),
	}) do
		local lt = "ExtLamp_" .. tostring(li)
		addBasePart(lt .. "_Base", Vector3.new(1.4, 1.2, 1.4), CFrame.new(lPos.X, groundY + 0.6, lPos.Z), Color3.fromRGB(132, 122, 108), Enum.Material.Limestone, true)
		addBasePart(lt .. "_Post", Vector3.new(0.4, 8.6, 0.4), CFrame.new(lPos.X, groundY + 5.2, lPos.Z), darkIron, Enum.Material.Metal, true)
		local g = addBasePart(lt .. "_Globe", Vector3.new(1.2, 1.45, 1.2), CFrame.new(lPos.X, groundY + 10.2, lPos.Z), lanternGlow, Enum.Material.Neon, false, 0.08)
		addBasePart(lt .. "_Cap", Vector3.new(1.5, 0.3, 1.5), CFrame.new(lPos.X, groundY + 11.1, lPos.Z), brassCol, Enum.Material.Metal, false)
		local pl = Instance.new("PointLight")
		pl.Color = lanternGlow
		pl.Range = 36
		pl.Brightness = 0.68
		pl.Shadows = false
		pl.Parent = g
	end

	-- Waypoint Markers for Step 2 Bike Road Routing (guaranteed road-only navigation!)
	local wpFolder = Instance.new("Folder")
	wpFolder.Name = "MotoRouteWaypoints"
	wpFolder.Parent = folder
	local waypoints = {
		{ Name = "WP_GateInside",  Pos = Vector3.new(gateX + 10.0, groundY + 1.0, gateZ) },
		{ Name = "WP_GateOutside", Pos = Vector3.new(extX, groundY + 1.0, gateZ) },
		{ Name = "WP_WestMid",     Pos = Vector3.new(extX, groundY + 1.0, 10.0) },
		{ Name = "WP_MergeCorner", Pos = Vector3.new(extX, groundY + 1.0, mergeZ) },
		{ Name = "WP_FrontMerge",  Pos = Vector3.new(0.0, groundY + 1.0, mergeZ) },
	}
	for _, wp in ipairs(waypoints) do
		local p = Instance.new("Part")
		p.Name = wp.Name
		p.Size = Vector3.new(1, 0.2, 1)
		p.CFrame = bCF * CFrame.new(wp.Pos)
		p.Transparency = 1
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.Parent = wpFolder
	end

	folder.Parent = baseModel
	DayNightService.ApplyLightsToSubtree(folder)

	-- Register smooth auto-swinging gate controller for this base slot
	gateControllers[slot] = {
		BaseModel = baseModel,
		Slot = slot,
		PivotN = pivotN,
		PivotS = pivotS,
		ClosedCFN = closedN,
		ClosedCFS = closedS,
		OpenCFN = openN,
		OpenCFS = openS,
		CenterPos = (bCF * CFrame.new(gateX, groundY + 4.0, gateZ)).Position,
		IsOpen = false,
		CloseAt = 0,
	}
	ensureGateProximityLoop()

	return folder
end

-- ============================================================================
-- 3. LIVE WAYPOINT & BAY HELPERS FOR DELIVERY RUNNER AI
-- ============================================================================
function CourierAlcoveBuilder.UpdateUnlockedBayVisuals(baseModel: Model, unlockedSlots: number): ()
	local alcove = baseModel:FindFirstChild("RearKitchenCourierAlcove")
	if not alcove then
		return
	end
	local active = math.clamp(math.floor(unlockedSlots), 1, 4)
	alcove:SetAttribute("UnlockedSlots", active)
	local accentAttr = baseModel:GetAttribute("AccentColor")
	local teamAccent = if typeof(accentAttr) == "Color3" then accentAttr else Color3.fromRGB(204, 168, 82)
	local lockedCol = Color3.fromRGB(96, 94, 90)
	for i = 1, 4 do
		local div = alcove:FindFirstChild("BayDivider_" .. tostring(i))
		if div and div:IsA("BasePart") then
			div.Color = if i <= active then teamAccent else lockedCol
		end
		local bays = alcove:FindFirstChild("ParkingBays")
		local marker = if bays then bays:FindFirstChild("Bay_" .. tostring(i)) else nil
		if marker then
			marker:SetAttribute("Unlocked", i <= active)
		end
	end
end

function CourierAlcoveBuilder.GetBayCFrame(baseModel: Model, slotIndex: number): CFrame?
	local alcove = baseModel:FindFirstChild("RearKitchenCourierAlcove")
	local bays = if alcove then alcove:FindFirstChild("ParkingBays") else nil
	local idx = math.clamp(math.floor(slotIndex), 1, 4)
	local marker = if bays then bays:FindFirstChild("Bay_" .. tostring(idx)) else nil
	if marker and marker:IsA("BasePart") then
		return marker.CFrame
	end
	return nil
end

function CourierAlcoveBuilder.GetChillTarget(baseModel: Model, slotIndex: number): (Vector3?, Seat?)
	local alcove = baseModel:FindFirstChild("RearKitchenCourierAlcove")
	if not alcove then
		return nil, nil
	end
	local bench = alcove:FindFirstChild("RiderChillBench")
	local seats: { Seat } = {}
	if bench then
		for _, ch in ipairs(bench:GetChildren()) do
			if ch:IsA("Seat") then
				table.insert(seats, ch)
			end
		end
	end
	-- Slot 1 & 3 prefer sitting on the cozy wooden bench; Slot 2 & 4 chill beside the espresso table!
	if (slotIndex == 1 or slotIndex == 3) and #seats >= 1 then
		local seat = seats[((slotIndex == 1) and 1) or math.min(2, #seats)]
		if seat and seat.Occupant == nil then
			return seat.Position, seat
		end
	end
	local anchorName = if (slotIndex % 2 == 1) then "RiderChillAnchor_1" else "RiderChillAnchor_2"
	local anchor = alcove:FindFirstChild(anchorName)
	if anchor and anchor:IsA("BasePart") then
		local jitter = if slotIndex > 2 then Vector3.new(2.2, 0, 0) else Vector3.zero
		return anchor.Position + jitter, nil
	end
	return nil, nil
end

function CourierAlcoveBuilder.GetWaiterHandoffPoints(baseModel: Model): (Vector3?, Vector3?)
	local alcove = baseModel:FindFirstChild("RearKitchenCourierAlcove")
	if not alcove then
		return nil, nil
	end
	local handoff = alcove:FindFirstChild("WaiterHandoffAnchor")
	if handoff and handoff:IsA("BasePart") then
		-- Inside kitchen door is +8.5 studs along the alcove's +Z (into the building) from WaiterHandoffAnchor!
		local doorInside = (handoff.CFrame * CFrame.new(0, 0, 8.2)).Position
		return doorInside, handoff.Position
	end
	return nil, nil
end

-- Returns ordered road waypoints from Rear Warehouse Blvd -> Left Moto Gate -> Exterior Driveway -> Front Merge!
function CourierAlcoveBuilder.GetMotoExitWaypoints(baseModel: Model): { Vector3 }
	local out: { Vector3 } = {}
	local gateFolder = baseModel:FindFirstChild("LeftMotoGateAndDriveway")
	local wpFolder = if gateFolder then gateFolder:FindFirstChild("MotoRouteWaypoints") else nil
	if wpFolder then
		for _, wpName in ipairs({ "WP_GateInside", "WP_GateOutside", "WP_WestMid", "WP_MergeCorner", "WP_FrontMerge" }) do
			local p = wpFolder:FindFirstChild(wpName)
			if p and p:IsA("BasePart") then
				table.insert(out, p.Position)
			end
		end
	end
	return out
end

function CourierAlcoveBuilder.GetBlvdPointForX(baseModel: Model, worldPos: Vector3): Vector3
	local bp = baseModel:FindFirstChild("BasePivot")
	if bp and bp:IsA("BasePart") then
		local rel = bp.CFrame:PointToObjectSpace(worldPos)
		local clampedX = math.clamp(rel.X, -154.0, 145.0)
		return (bp.CFrame * CFrame.new(clampedX, bp.Size.Y * 0.5 + 1.0, CourierAlcoveBuilder.MOTO_GATE_Z)).Position
	end
	return worldPos
end

return CourierAlcoveBuilder
