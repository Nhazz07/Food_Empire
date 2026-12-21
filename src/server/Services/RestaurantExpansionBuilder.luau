--!strict

-- RestaurantExpansionBuilder: Reusable modular Level 1-10 physical expansion builder
-- for Player RestaurantHQs inside the expanded 336x288 Grand Base Estate.
--  * Builds relative to RestaurantHQ.PrimaryPart.CFrame (identical across all 4 bases).
--  * Relocates Grand Staircases cleanly into a spacious Rear Atrium Hall (Lv.3+ 1F->2F,
--    Lv.7+ 2F->3F) so Ground Floor dining stays 100% open and uncrowded!
--  * Uses thick 1.4-stud 2nd/3rd floor ceiling slabs + raised seat Y offsets so seated
--    customers' feet NEVER poke through downstairs ceilings.
--  * Scales physically at EVERY level from Lv.1 (78W x 22H x 52D, 1F) up to
--    Lv.10 (252W x 88H x 106D, 3 Full Walkable Floors + Imperial Sky-Atrium Dome).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RestaurantExpansionConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("RestaurantExpansionConfig")
)
local MafiaVisualBuilder = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("MafiaVisualBuilder")
)
local DayNightService = require("./DayNightService")
local SeatService = require("./SeatService")
local CourierAlcoveBuilder = require("./CourierAlcoveBuilder")

local RestaurantExpansionBuilder = {}

type ThemePalette = {
	WallPrimary: Color3,
	WallTrim: Color3,
	FloorWood: Color3,
	TableTop: Color3,
	TableMat: Enum.Material,
	SeatLeather: Color3,
	BrassAccent: Color3,
	RoofColor: Color3,
	BrandTitle: string,
}

local SLOT_PALETTES: { [string]: ThemePalette } = {
	East = {
		WallPrimary = Color3.fromRGB(238, 222, 192), -- Warm Classical Sandstone Cream (matches HQ icon!)
		WallTrim = Color3.fromRGB(246, 240, 226),    -- Crisp Ivory Marble Columns & Cornices
		FloorWood = Color3.fromRGB(122, 82, 48),
		TableTop = Color3.fromRGB(156, 108, 66),
		TableMat = Enum.Material.Wood,
		SeatLeather = Color3.fromRGB(142, 28, 42),
		BrassAccent = Color3.fromRGB(238, 192, 68),  -- Gleaming Classical Gold Trim
		RoofColor = Color3.fromRGB(54, 106, 122),    -- Signature Classical Dome Teal-Slate
		BrandTitle = "KUROSHIO IZAKAYA",
	},
	West = {
		WallPrimary = Color3.fromRGB(238, 222, 192),
		WallTrim = Color3.fromRGB(246, 240, 226),
		FloorWood = Color3.fromRGB(112, 74, 44),
		TableTop = Color3.fromRGB(142, 94, 58),
		TableMat = Enum.Material.Wood,
		SeatLeather = Color3.fromRGB(148, 26, 40),
		BrassAccent = Color3.fromRGB(240, 194, 70),
		RoofColor = Color3.fromRGB(54, 106, 122),
		BrandTitle = "TRATTORIA CORLEONE",
	},
	North = {
		WallPrimary = Color3.fromRGB(238, 222, 192),
		WallTrim = Color3.fromRGB(246, 240, 226),
		FloorWood = Color3.fromRGB(108, 76, 52),
		TableTop = Color3.fromRGB(236, 232, 224),
		TableMat = Enum.Material.Marble,
		SeatLeather = Color3.fromRGB(146, 26, 40),
		BrassAccent = Color3.fromRGB(242, 196, 72),
		RoofColor = Color3.fromRGB(54, 106, 122),
		BrandTitle = "BRASSERIE LE NOIR",
	},
	South = {
		WallPrimary = Color3.fromRGB(238, 222, 192),
		WallTrim = Color3.fromRGB(246, 240, 226),
		FloorWood = Color3.fromRGB(124, 82, 48),
		TableTop = Color3.fromRGB(154, 102, 58),
		TableMat = Enum.Material.Wood,
		SeatLeather = Color3.fromRGB(150, 28, 38),
		BrassAccent = Color3.fromRGB(240, 194, 70),
		RoofColor = Color3.fromRGB(54, 106, 122),
		BrandTitle = "CANTINA EL CARTEL",
	},
}

local UPPER_STORY_PART_NAMES: { [string]: boolean } = {
	UpperFrontWall = true,
	LeftUpper = true,
	RightUpper = true,
	RoofEaves = true,
	RoofFascia = true,
	RoofSlope_Front = true,
	RoofSlope_Back = true,
	RoofRidgeCap = true,
	SignFacadeBox = true,
	SignTopTrim = true,
	RestaurantMarquee = true,
}

local ROOF_ONLY_PART_NAMES: { [string]: boolean } = {
	RoofEaves = true,
	RoofFascia = true,
	RoofSlope_Front = true,
	RoofSlope_Back = true,
	RoofRidgeCap = true,
	SignFacadeBox = true,
	SignTopTrim = true,
	RestaurantMarquee = true,
}

local function isUpperStoryPart(name: string): boolean
	if UPPER_STORY_PART_NAMES[name] then
		return true
	end
	return string.find(name, "UpWin", 1, true) ~= nil
		or string.find(name, "BalconyRail", 1, true) ~= nil
		or string.find(name, "Roof", 1, true) ~= nil
end

local function isRoofPart(name: string): boolean
	if ROOF_ONLY_PART_NAMES[name] then
		return true
	end
	return string.find(name, "Roof", 1, true) ~= nil
end

local function captureAndRestoreArchBaseline(hq: Model, hqCF: CFrame): ()
	for _, folderName in ipairs({ "BistroArchitecture", "InteriorFurniture", "OrderReceiptStation", "Anchors", "CustomVibeDecor", "BistroPatioSet" }) do
		local folder = hq:FindFirstChild(folderName)
		if not folder then
			continue
		end
		for _, desc in ipairs(folder:GetDescendants()) do
			if desc:IsA("BasePart") then
				if desc:GetAttribute("OrigCaptured") ~= true then
					desc:SetAttribute("OrigCaptured", true)
					desc:SetAttribute("OrigTransp", desc.Transparency)
					desc:SetAttribute("OrigCollide", desc.CanCollide)
					desc:SetAttribute("OrigQuery", desc.CanQuery)
					desc:SetAttribute("OrigSize", desc.Size)
					desc:SetAttribute("OrigRelPos", hqCF:ToObjectSpace(desc.CFrame).Position)
					local rx, ry, rz = hqCF:ToObjectSpace(desc.CFrame):ToOrientation()
					desc:SetAttribute("OrigRelRot", Vector3.new(rx, ry, rz))
				else
					local origT = desc:GetAttribute("OrigTransp")
					local origC = desc:GetAttribute("OrigCollide")
					local origQ = desc:GetAttribute("OrigQuery")
					local origS = desc:GetAttribute("OrigSize")
					local origP = desc:GetAttribute("OrigRelPos")
					local origR = desc:GetAttribute("OrigRelRot")
					if typeof(origT) == "number" then desc.Transparency = origT end
					if typeof(origC) == "boolean" then desc.CanCollide = origC end
					if typeof(origQ) == "boolean" then desc.CanQuery = origQ end
					if typeof(origS) == "Vector3" then desc.Size = origS end
					if typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
						desc.CFrame = hqCF * CFrame.new(origP) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					end
				end
				for _, gui in ipairs(desc:GetChildren()) do
					if gui:IsA("SurfaceGui") then
						gui.Enabled = true
					end
				end
			end
		end
	end
end

local function hideArchPart(p: BasePart): ()
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	for _, gui in ipairs(p:GetChildren()) do
		if gui:IsA("SurfaceGui") then
			gui.Enabled = false
		end
	end
end

local function setArchMarqueeText(p: BasePart, title: string, subtitle: string, accent: Color3): ()
	for _, child in ipairs(p:GetChildren()) do
		if child:IsA("SurfaceGui") then
			child:Destroy()
		end
	end
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sgui = Instance.new("SurfaceGui")
		sgui.Name = "ExpansionMarqueeGui"
		sgui.Face = face
		sgui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sgui.PixelsPerStud = 30
		sgui.Parent = p

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(15, 17, 22)
		bg.BorderSizePixel = 0
		bg.Parent = sgui

		local topBar = Instance.new("Frame")
		topBar.Size = UDim2.new(1, 0, 0, 5)
		topBar.BackgroundColor3 = accent
		topBar.BorderSizePixel = 0
		topBar.Parent = bg

		local t1 = Instance.new("TextLabel")
		t1.Position = UDim2.new(0.03, 0, 0.10, 0)
		t1.Size = UDim2.new(0.94, 0, 0.44, 0)
		t1.BackgroundTransparency = 1
		t1.Font = Enum.Font.GothamBlack
		t1.TextScaled = true
		t1.Text = title
		t1.TextColor3 = Color3.fromRGB(242, 238, 228)
		t1.Parent = bg

		local t2 = Instance.new("TextLabel")
		t2.Position = UDim2.new(0.04, 0, 0.56, 0)
		t2.Size = UDim2.new(0.92, 0, 0.24, 0)
		t2.BackgroundTransparency = 1
		t2.Font = Enum.Font.GothamBold
		t2.TextScaled = true
		t2.Text = subtitle
		t2.TextColor3 = accent
		t2.Parent = bg
	end
end

function RestaurantExpansionBuilder.BuildTierForHQ(
	baseModel: Model,
	hq: Model,
	slot: string,
	restaurantLevel: number
): { Tier: number, PartCount: number, BoundsViolations: number, Width: number, Height: number, Depth: number }
	local primary = hq.PrimaryPart
	if not primary then
		return { Tier = 1, PartCount = 0, BoundsViolations = 0, Width = 78, Height = 22, Depth = 52 }
	end

	local hqCF = primary.CFrame
	local tier = math.clamp(math.floor(restaurantLevel or 1), 1, RestaurantExpansionConfig.MAX_PHYSICAL_TIER)
	local spec = RestaurantExpansionConfig.GetTierSpec(tier)
	local palette = SLOT_PALETTES[slot] or SLOT_PALETTES.East
	local safe = RestaurantExpansionConfig.SAFE_BOUNDS

	-- 1. Restore BistroArchitecture to clean baseline first
	captureAndRestoreArchBaseline(hq, hqCF)

	-- Option A: Warm Travertine Limestone Palace Porch (replaces raw outdoor wood planks on PatioDeck!)
	primary.Color = Color3.fromRGB(216, 204, 182)
	primary.Material = Enum.Material.Limestone

	local oldExp = hq:FindFirstChild("HQPhysicalExpansion")
	if oldExp then oldExp:Destroy() end
	local oldLegacy = hq:FindFirstChild("HQUpgradeVisuals")
	if oldLegacy then oldLegacy:Destroy() end

	-- 2A. ALIGN FRONT PATIO STATIONS SYMMETRICALLY (ServeCounter, OrderBoard, Register, UpgradePad & Patio Bistro Tables -> ZERO overlaps!)
	local FLOOR1_LIFT = 5.5 -- Raises Floor 1 ceiling from 15.7 -> 21.2 studs (airy, modern, head-clear luxury hall!)
	local orderStation = hq:FindFirstChild("OrderReceiptStation")
	if orderStation then
		for _, desc in ipairs(orderStation:GetDescendants()) do
			if desc:IsA("BasePart") then
				local n = desc.Name
				local origP = desc:GetAttribute("OrigRelPos")
				local origR = desc:GetAttribute("OrigRelRot")
				if typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
					if n == "GrillBase" or n == "GrillTop" or n == "SizzleSkillet" or n == "CookingFoodProp" then
						-- Hide redundant starter grill prop (replaced by full commercial range in CustomVibeDecor; stops clipping into Chef #3!)
						hideArchPart(desc)
					elseif n == "RegisterBody" or n == "RegisterDrawer" or n == "RegisterScreen" or n == "ReceiptCurl" then
						-- Sit cash register cleanly on the left half of ServeCounter (X=+19.5, Z=+26.6 -> clear of Portico Column & Order Board!)
						local shifted = Vector3.new(origP.X - 0.9, origP.Y, origP.Z + 0.6)
						desc.CFrame = hqCF * CFrame.new(shifted) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					elseif n == "BoardFrame" or n == "ReceiptPaper" then
						-- Mount Live Order Receipt Board cleanly ABOVE the right half of ServeCounter (X=+25.2, Z=+24.8, zero counter clipping!)
						local shifted = Vector3.new(origP.X - 0.4, origP.Y + 2.6, origP.Z - 1.0)
						desc.CFrame = hqCF * CFrame.new(shifted) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					elseif n == "StandBase" or n == "StandPostL" or n == "StandPostR" then
						local dy = if n == "StandBase" then 0 else 1.2
						local shifted = Vector3.new(origP.X - 0.4, origP.Y + dy, origP.Z - 1.0)
						desc.CFrame = hqCF * CFrame.new(shifted) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					end
				end
			end
		end
	end
	local anchorsFolder = hq:FindFirstChild("Anchors")
	if anchorsFolder then
		local serveCounter = anchorsFolder:FindFirstChild("ServeCounter")
		if serveCounter and serveCounter:IsA("BasePart") then
			local origR = serveCounter:GetAttribute("OrigRelRot")
			local rotCF = if typeof(origR) == "Vector3" then CFrame.fromOrientation(origR.X, origR.Y, origR.Z) else CFrame.identity
			serveCounter.Size = Vector3.new(11.6, 4.5, 4.5)
			serveCounter.CFrame = hqCF * CFrame.new(22.5, 2.9, 26.8) * rotCF
		end
		local upgradePad = anchorsFolder:FindFirstChild("UpgradePad")
		if upgradePad and upgradePad:IsA("BasePart") then
			local origR = upgradePad:GetAttribute("OrigRelRot")
			local rotCF = if typeof(origR) == "Vector3" then CFrame.fromOrientation(origR.X, origR.Y, origR.Z) else CFrame.identity
			upgradePad.Size = Vector3.new(7.2, 0.22, 7.2)
			upgradePad.CFrame = hqCF * CFrame.new(-21.0, 0.72, 27.2) * rotCF
		end
	end
	-- Symmetrically frame BOTH front patio bistro tables at X = ±37.5 (clean breathing room from ServeCounter, UpgradePad & Deck edges!)
	-- NOTE: BistroPatioSet models live inside BistroArchitecture (2 separate models: Left & Right), so scan descendants!
	for _, child in ipairs(hq:GetDescendants()) do
		if child.Name == "BistroPatioSet" then
			for _, desc in ipairs(child:GetDescendants()) do
				if desc:IsA("BasePart") then
					local n = desc.Name
					local origP = desc:GetAttribute("OrigRelPos")
					local origR = desc:GetAttribute("OrigRelRot")
					if typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
						if string.find(n, "Umb", 1, true) then
							hideArchPart(desc)
						else
							local dx = if origP.X < 0 then -5.0 else 4.5
							desc.CFrame = hqCF * CFrame.new(origP.X + dx, origP.Y, origP.Z) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
						end
					end
				end
			end
		end
	end

	-- 2B. Raise interior pendant bulbs, cords, ceiling rafters & exhaust hood cleanly up to the 21-stud ceiling;
	--     hide overlapping legacy RangeHood; shift ThemeBackWall clear of the Lv.3+ Rear Staircase Archway!
	local interiorFurn = hq:FindFirstChild("InteriorFurniture")
	if interiorFurn then
		for _, desc in ipairs(interiorFurn:GetDescendants()) do
			if desc:IsA("BasePart") then
				local n = desc.Name
				local origP = desc:GetAttribute("OrigRelPos")
				local origR = desc:GetAttribute("OrigRelRot")
				if typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
					if n == "RangeHood" then
						-- Hide legacy dark range hood so IslandExhaustHood + DualStove Hood2 form one clean seamless canopy!
						hideArchPart(desc)
					elseif n == "KitchenBackCounter" then
						-- Fit KitchenBackCounter cleanly between BackFridgeUnit (-24.6) and East Dry-Storage Rack (-7.4), flush beneath KitchenPrep_SteelTop (Y=3.82)!
						desc.Size = Vector3.new(11.2, 3.0, 2.7)
						desc.CFrame = hqCF * CFrame.new(-16.2, 2.30, -27.95) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					elseif n == "PendantBulb" or n == "Cord" or string.find(n, "Lamp", 1, true) or string.find(n, "Shade", 1, true) then
						-- Shift kitchen-wall overlapping pendant (-22,-14) cleanly forward to Z=-9.8 so it illuminates the Bakery & Chef's Pass!
						local adjZ = if origP.X < -3.0 and origP.Z < -10.0 then -9.8 else origP.Z
						desc.CFrame = hqCF * CFrame.new(origP.X, origP.Y + FLOOR1_LIFT, adjZ) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
						if n == "PendantBulb" then
							desc.CanCollide = false
							desc.Color = Color3.fromRGB(255, 224, 152)
							desc.Material = Enum.Material.Neon
							desc:SetAttribute("KeepAlwaysOn", true)
							local pl = desc:FindFirstChildOfClass("PointLight")
							if not pl then
								pl = Instance.new("PointLight")
								pl.Shadows = false
								pl.Parent = desc
							end
							if pl then
								pl.Color = Color3.fromRGB(255, 218, 154)
								pl.Brightness = 0.68
								pl.Range = 30
								pl.Enabled = true
								pl:SetAttribute("KeepAlwaysOn", true)
							end
						elseif n == "Cord" then
							desc.CanCollide = false
						end
					end
				end
			end
		end
	end
	local customVibe = hq:FindFirstChild("CustomVibeDecor")
	if customVibe then
		local themeBackWall = customVibe:FindFirstChild("ThemeBackWall")
		local bwShiftX = if tier >= 3 then 19.5 else 0
		for _, desc in ipairs(customVibe:GetDescendants()) do
			if desc:IsA("BasePart") then
				local n = desc.Name
				local origP = desc:GetAttribute("OrigRelPos")
				local origR = desc:GetAttribute("OrigRelRot")
				if typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
					if n == "LanternShade" then
						-- Hide legacy opaque black cube lamp shades if present
						hideArchPart(desc)
					elseif n == "LanternCollar" or n == "LanternRosette" or n == "CeilingRafter"
						or n == "IslandExhaustHood" or n == "HoodBrassTrim" or n == "HoodTaskLight"
						or n == "HoodDuctL" or n == "HoodDuctR" then
						local adjZ = if (n == "LanternCollar" or n == "LanternRosette") and origP.X < -3.0 and origP.Z < -10.0 then -9.8 else origP.Z
						desc.CFrame = hqCF * CFrame.new(origP.X, origP.Y + FLOOR1_LIFT, adjZ) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
						desc.CanCollide = false
						if n == "IslandExhaustHood" then
							desc.Color = if tier >= 6 then Color3.fromRGB(184, 108, 62) else Color3.fromRGB(36, 40, 46)
						end
					elseif n == "ServeCounterTop" then
						desc.Size = Vector3.new(12.0, 0.32, 4.9)
						desc.CFrame = hqCF * CFrame.new(22.5, 5.22, 26.8) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					elseif n == "ServeBrassTrim" then
						desc.Size = Vector3.new(12.1, 0.22, 5.0)
						desc.CFrame = hqCF * CFrame.new(22.5, 3.2, 26.8) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					elseif n == "UpgradePadRim" then
						desc.CFrame = hqCF * CFrame.new(-21.0, 0.68, 27.2) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					elseif themeBackWall and desc:IsDescendantOf(themeBackWall) then
						-- Lv.1-2 sits at X=+6.5 against solid back wall; Lv.3+ shifts +19.5 -> X=+26.0 so Rear Staircase Archway is 100% unobstructed!
						desc.CFrame = hqCF * CFrame.new(origP.X + bwShiftX, origP.Y, origP.Z) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					end
				end
			end
		end
	end
	local dualStoveModel = hq:FindFirstChild("DualStoveExpansion")
	if dualStoveModel then
		local h2Col = if tier >= 6 then Color3.fromRGB(184, 108, 62) else Color3.fromRGB(36, 40, 46)
		for _, hName in ipairs({ "Hood2", "Hood2Plenum" }) do
			local hp = dualStoveModel:FindFirstChild(hName)
			if hp and hp:IsA("BasePart") then
				hp.Color = h2Col
			end
		end
	end

	-- 2C. Configure BistroArchitecture: BIGGER 24-stud Grand Entrance Door + Taller 21-stud Ceiling + Elevated Upper Floors!
	local arch = hq:FindFirstChild("BistroArchitecture")
	if arch then
		for _, desc in ipairs(arch:GetDescendants()) do
			if desc:IsA("BasePart") then
				local n = desc.Name
				local origP = desc:GetAttribute("OrigRelPos")
				local origR = desc:GetAttribute("OrigRelRot")
				local origS = desc:GetAttribute("OrigSize")

				-- Always hide cramped old narrow door parts, striped bistro awnings, shutters, umbrellas & legacy sloped roofs
				-- so our Classical Sandstone & Golden-Domed Palace architecture matches the UI icon 1:1 at every level!
				if n == "DoorPillarL" or n == "DoorPillarR" or n == "DoorTransom" or n == "DoorSconce"
					or n == "OpenDoorFrame" or n == "OpenDoorGlass" or n == "WelcomeMat" or n == "StoryBelt"
					or n == "FlowerBox" or n == "BushLeaf" or n == "Flower"
					or string.find(n, "Awning", 1, true) or string.find(n, "StringBulb", 1, true)
					or string.find(n, "Shutter", 1, true) or string.find(n, "Umb", 1, true)
					or n == "UpWinFrame" or n == "UpWinGlass" or n == "BalconyRail"
					or n == "KitchenChimney" or n == "ChimneyCap" or n == "KitchenTileFloor"
					or isRoofPart(n) then
					hideArchPart(desc)
				elseif n == "DiningFloor" then
					-- Option A: Unify Main Hall indoor floor planks with East Wing, West Wing & Spiral Rotunda!
					desc.Color = palette.FloorWood
					desc.Material = Enum.Material.WoodPlanks
				elseif n == "FrontBrickL" then
					desc.Size = Vector3.new(24.5, 4.8, 1.8)
					desc.CFrame = hqCF * CFrame.new(-25.8, 2.9, 18.0)
					desc.Color = palette.WallPrimary
					desc.Material = Enum.Material.SmoothPlastic
				elseif n == "FrontBrickR" then
					desc.Size = Vector3.new(24.5, 4.8, 1.8)
					desc.CFrame = hqCF * CFrame.new(25.8, 2.9, 18.0)
					desc.Color = palette.WallPrimary
					desc.Material = Enum.Material.SmoothPlastic
				elseif n == "FrontGlassL" then
					desc.Size = Vector3.new(21.5, 14.2, 0.35)
					desc.CFrame = hqCF * CFrame.new(-25.8, 12.6, 18.0)
					desc.Color = Color3.fromRGB(255, 224, 152)
					desc.Transparency = 0.38
				elseif n == "FrontGlassR" then
					desc.Size = Vector3.new(21.5, 14.2, 0.35)
					desc.CFrame = hqCF * CFrame.new(25.8, 12.6, 18.0)
					desc.Color = Color3.fromRGB(255, 224, 152)
					desc.Transparency = 0.38
				elseif n == "WinSill" or n == "WinTopBar" then
					desc.Color = palette.WallTrim
					desc.Material = Enum.Material.Marble
				elseif n == "Mullion" and typeof(origP) == "Vector3" then
					if math.abs(origP.X) < 13.0 then
						hideArchPart(desc)
					else
						desc.Size = Vector3.new(0.45, 14.4, 0.7)
						desc.CFrame = hqCF * CFrame.new(origP.X, 12.6, origP.Z)
						desc.Color = palette.BrassAccent
						desc.Material = Enum.Material.Metal
					end
				elseif n == "ChalkboardMenu" and typeof(origP) == "Vector3" then
					-- Tuck chalkboard menu neatly beside the left portico entry, facing arriving guests
					desc.CFrame = hqCF * CFrame.new(-16.2, 3.1, 21.8) * CFrame.Angles(0, math.rad(16), 0)
				elseif n == "OpenNeonBox" and typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
					desc.CFrame = hqCF * CFrame.new(-25.8, 12.2, origP.Z) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
				elseif (n == "LeftMidL" or n == "LeftMidR" or n == "RightMidL" or n == "RightMidR" or n == "LeftGlass" or n == "RightGlass") and typeof(origP) == "Vector3" and typeof(origS) == "Vector3" then
					if (tier >= 2 and (n == "RightGlass" or n == "RightMidL" or n == "RightMidR"))
						or n == "LeftGlass" or n == "LeftMidL" or n == "LeftMidR" then
						hideArchPart(desc)
					else
						local newH = origS.Y + FLOOR1_LIFT
						desc.Size = Vector3.new(origS.X, newH, origS.Z)
						desc.CFrame = hqCF * CFrame.new(origP.X, 6.5 + newH * 0.5, origP.Z)
						if n ~= "LeftGlass" and n ~= "RightGlass" then
							desc.Color = palette.WallPrimary
							desc.Material = Enum.Material.SmoothPlastic
						end
					end
				elseif (tier >= 2 and n == "RightBrick") or n == "LeftBrick" then
					hideArchPart(desc)
				elseif n == "RightBrick" then
					-- Match Lv.1 Classical Stone Brick wainscoting used on side/rear walls (fixes black marble strip on NorthBase)
					desc.Color = Color3.fromRGB(196, 178, 150)
					desc.Material = Enum.Material.Brick
				elseif tier <= 2 then
					-- Genuine tall 1-story Classical Sandstone starter palace (21-stud ceiling!): hide upper-story walls
					local isHighPart = typeof(origP) == "Vector3" and origP.Y > 16.4 and n ~= "BackStucco" and n ~= "CornerPilaster"
					if isUpperStoryPart(n) or isHighPart or n == "BackBrick" or n == "BackStucco" then
						hideArchPart(desc)
					elseif n == "CornerPilaster" and typeof(origP) == "Vector3" then
						desc.Size = Vector3.new(2.8, 21.6, 2.8)
						desc.CFrame = hqCF * CFrame.new(origP.X, 11.4, origP.Z)
						desc.Color = palette.WallTrim
						desc.Material = Enum.Material.Marble
					end
				else
					-- Levels 3-15: Classical 2nd-story Sandstone Palace walls (sits cleanly on Y=22.20 Floor 2 deck!)
					if n == "BackBrick" or n == "BackStucco" then
						hideArchPart(desc)
					elseif n == "CornerPilaster" and typeof(origP) == "Vector3" then
						local pilH = if tier >= 7 then 42.5 else 42.0
						desc.Size = Vector3.new(3.0, pilH, 3.0)
						desc.CFrame = hqCF * CFrame.new(origP.X, pilH * 0.5 + 0.6, origP.Z)
						desc.Color = palette.WallTrim
						desc.Material = Enum.Material.Marble
					elseif (isUpperStoryPart(n) or (typeof(origP) == "Vector3" and origP.Y > 16.4)) and typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
						if n == "UpperFrontWall" or n == "LeftUpper" or n == "RightUpper" then
							-- Stretch 2nd-floor Classical Sandstone walls cleanly from Floor 2 (22.2) to Floor 3 (42.8)
							if typeof(origS) == "Vector3" then
								desc.Size = Vector3.new(origS.X, 20.4, origS.Z)
								desc.CFrame = hqCF * CFrame.new(origP.X, 32.4, origP.Z) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
								desc.Color = palette.WallPrimary
								desc.Material = Enum.Material.SmoothPlastic
							end
						else
							hideArchPart(desc)
						end
					end
				end
			end
		end
	end

	-- 3. Build modular physical expansion geometry strictly validated inside expanded base SAFE_BOUNDS
	local expFolder = Instance.new("Folder")
	expFolder.Name = "HQPhysicalExpansion"
	expFolder:SetAttribute("PhysicalTier", tier)
	expFolder:SetAttribute("DisplayName", spec.DisplayName)
	expFolder:SetAttribute("Floors", spec.Floors)

	local partCount = 0
	local boundsViolations = 0
	local minX, maxX = -38.0, 38.0
	local minY, maxY = 0.0, if tier >= 3 then 42.5 else 18.5
	local minZ, maxZ = -31.0, 19.0

	local function recordAndCheckBounds(relCF: CFrame, sz: Vector3): boolean
		local hx, hy, hz = sz.X * 0.5, sz.Y * 0.5, sz.Z * 0.5
		local rv, uv, lv = relCF.RightVector, relCF.UpVector, relCF.LookVector
		local ex = math.abs(rv.X) * hx + math.abs(uv.X) * hy + math.abs(lv.X) * hz
		local ey = math.abs(rv.Y) * hx + math.abs(uv.Y) * hy + math.abs(lv.Y) * hz
		local ez = math.abs(rv.Z) * hx + math.abs(uv.Z) * hy + math.abs(lv.Z) * hz
		local relPos = relCF.Position
		local pMinX, pMaxX = relPos.X - ex, relPos.X + ex
		local pMinY, pMaxY = relPos.Y - ey, relPos.Y + ey
		local pMinZ, pMaxZ = relPos.Z - ez, relPos.Z + ez

		if pMinX < safe.MinX - 0.5 or pMaxX > safe.MaxX + 0.5 or pMinZ < safe.MinZ - 0.5 or pMaxZ > safe.MaxZ + 0.5 or pMaxY > safe.MaxY + 0.5 then
			boundsViolations += 1
			warn(string.format(
				"[RestaurantExpansionBuilder] Clamped out-of-bounds part at (%.1f, %.1f, %.1f) ext(%.1f, %.1f, %.1f)",
				relPos.X, relPos.Y, relPos.Z, ex * 2, ey * 2, ez * 2
			))
			return false
		end

		minX = math.min(minX, pMinX)
		maxX = math.max(maxX, pMaxX)
		minY = math.min(minY, pMinY)
		maxY = math.max(maxY, pMaxY)
		minZ = math.min(minZ, pMinZ)
		maxZ = math.max(maxZ, pMaxZ)
		return true
	end

	local function mPart(
		name: string,
		sz: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		collide: boolean?,
		transp: number?,
		shape: Enum.PartType?
	): Part?
		if not recordAndCheckBounds(relCF, sz) then
			return nil
		end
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
		if transp then p.Transparency = transp end
		if shape then p.Shape = shape end
		p.Parent = expFolder
		partCount += 1
		return p
	end

	local function mWedge(
		name: string,
		sz: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		collide: boolean?,
		transp: number?
	): WedgePart?
		if not recordAndCheckBounds(relCF, sz) then
			return nil
		end
		local w = Instance.new("WedgePart")
		w.Name = name
		w.Size = sz
		w.CFrame = hqCF * relCF
		w.Color = col
		w.Material = mat
		w.Anchored = true
		w.CanCollide = if collide == nil then false else collide
		w.CanTouch = false
		w.CanQuery = w.CanCollide
		if transp then w.Transparency = transp end
		w.Parent = expFolder
		partCount += 1
		return w
	end

	local function addWarmLight(parent: Instance?, range: number, brightness: number, col: Color3?, keepAlwaysOn: boolean?): ()
		if not parent then return end
		local pl = Instance.new("PointLight")
		pl.Color = col or Color3.fromRGB(255, 214, 152)
		local pName = parent.Name
		local isAccent = string.find(pName, "Sky", 1, true) ~= nil
			or string.find(pName, "FacadeSconce", 1, true) ~= nil
			or string.find(pName, "CornerLamp", 1, true) ~= nil
			or string.find(pName, "Portico", 1, true) ~= nil
		if keepAlwaysOn then
			pl.Range = math.min(range, 34)
			pl.Brightness = math.min(brightness * 0.62, 0.74)
			pl:SetAttribute("KeepAlwaysOn", true)
			parent:SetAttribute("KeepAlwaysOn", true)
		elseif isAccent then
			pl.Range = math.min(range, 36)
			pl.Brightness = math.min(brightness, 1.35)
		else
			pl.Range = math.min(range, 32)
			-- Balanced warm glow so interior marble/sandstone walls NEVER blow out into pure white!
			pl.Brightness = math.min(brightness * 0.65, 0.82)
		end
		pl.Shadows = false
		pl.Parent = parent
	end

	-- Shared Architectural Material Palette (declared before all art-style helpers!)
	local darkSteel = Color3.fromRGB(36, 40, 48)
	local brushedSteel = Color3.fromRGB(154, 160, 170)
	local copper = Color3.fromRGB(184, 108, 62)
	local glassCol = Color3.fromRGB(162, 190, 212)
	local marbleWhite = Color3.fromRGB(218, 206, 186) -- Soft Warm Limestone/Cream (ZERO blinding white glare!)
	local stoneWainscot = Color3.fromRGB(196, 178, 150)
	local velvetRed = Color3.fromRGB(128, 22, 34) -- Deep Royal Burgundy (refined fine-dining carpet & velvet tone)
	local warmWinGlow = Color3.fromRGB(246, 204, 126)
	local hedgeCol = Color3.fromRGB(58, 134, 62)

	-- =========================================================================
	-- ART-STYLE ARCHITECTURAL HELPERS (Beaux-Arts + Art-Deco Tiered Palace!)
	-- =========================================================================
	-- Striped Parisian Boutique Bistro Awning (sloped WedgePart stripes + scalloped gold valance)
	local function addBoutiqueAwning(prefix: string, cx: number, y: number, frontZ: number, totalW: number): ()
		local stripeCount = 5
		local sw = totalW / stripeCount
		local awningDepth = 3.2
		local awningH = 1.6
		local burgundy = Color3.fromRGB(132, 26, 40)
		local cream = Color3.fromRGB(238, 226, 204)
		for i = 1, stripeCount do
			local sx = cx - totalW * 0.5 + (i - 0.5) * sw
			local col = if (i % 2 == 1) then burgundy else cream
			mWedge(prefix .. "_St" .. i, Vector3.new(sw + 0.04, awningH, awningDepth), CFrame.new(sx, y, frontZ + awningDepth * 0.5) * CFrame.Angles(0, math.pi, 0), col, Enum.Material.Fabric, false)
		end
		mPart(prefix .. "_Valance", Vector3.new(totalW + 0.2, 0.42, 0.16), CFrame.new(cx, y - awningH * 0.5 - 0.14, frontZ + awningDepth), palette.BrassAccent, Enum.Material.Metal, false)
	end

	-- Sculpted Wrought-Iron & Brass Juliet Balcony with Terracotta Flower-Box Greenery!
	local function addJulietBalcony(prefix: string, cx: number, floorY: number, frontZ: number, w: number): ()
		local depth = 2.6
		local cz = frontZ + depth * 0.5
		mPart(prefix .. "_Slab", Vector3.new(w + 1.2, 0.65, depth + 0.4), CFrame.new(cx, floorY + 0.2, cz), marbleWhite, Enum.Material.Marble, false)
		-- Sculpted corbel brackets underneath balcony
		for _, bx in ipairs({ -w * 0.36, w * 0.36 }) do
			mWedge(prefix .. "_Corbel", Vector3.new(0.85, 1.8, depth * 0.8), CFrame.new(cx + bx, floorY - 0.95, frontZ + depth * 0.4) * CFrame.Angles(math.pi, 0, 0), marbleWhite, Enum.Material.Marble, false)
		end
		-- Ornate dark iron + brass handrail balustrade
		local railTopY = floorY + 3.2
		mPart(prefix .. "_RailF", Vector3.new(w + 0.6, 0.22, 0.26), CFrame.new(cx, railTopY, frontZ + depth), palette.BrassAccent, Enum.Material.Metal, false)
		mPart(prefix .. "_RailBotF", Vector3.new(w + 0.6, 0.18, 0.22), CFrame.new(cx, floorY + 0.8, frontZ + depth), darkSteel, Enum.Material.Metal, false)
		for _, side in ipairs({ -1, 1 }) do
			mPart(prefix .. "_RailS", Vector3.new(0.22, 0.22, depth), CFrame.new(cx + side * (w * 0.5 + 0.2), railTopY, cz), palette.BrassAccent, Enum.Material.Metal, false)
		end
		local balCount = math.max(4, math.floor(w / 1.4))
		for i = 0, balCount do
			local bx = cx - w * 0.5 + (i / balCount) * w
			mPart(prefix .. "_Bal", Vector3.new(0.16, 2.4, 0.16), CFrame.new(bx, floorY + 1.9, frontZ + depth), darkSteel, Enum.Material.Metal, false)
		end
		-- Flower box planter with vibrant greenery & blossoms
		mPart(prefix .. "_Box", Vector3.new(w * 0.72, 0.85, 0.95), CFrame.new(cx, floorY + 1.0, frontZ + depth - 0.4), Color3.fromRGB(146, 78, 52), Enum.Material.Brick, false)
		mPart(prefix .. "_Foliage", Vector3.new(w * 0.68, 0.75, 0.95), CFrame.new(cx, floorY + 1.65, frontZ + depth - 0.4), Color3.fromRGB(48, 128, 66), Enum.Material.Grass, false)
		for _, fx in ipairs({ -w * 0.22, 0, w * 0.22 }) do
			mPart(prefix .. "_Bloom", Vector3.new(0.65, 0.45, 0.65), CFrame.new(cx + fx, floorY + 2.1, frontZ + depth - 0.4), Color3.fromRGB(232, 76, 98), Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Ball)
		end
	end

	-- Sculpted Brass & Warm Glass Architectural Wall Sconce (illuminates Grand Palace pilasters at night!)
	local function addFacadeSconce(prefix: string, sx: number, sy: number, sz: number, emitLight: boolean?): ()
		mPart(prefix .. "_Brkt", Vector3.new(0.45, 1.3, 0.75), CFrame.new(sx, sy, sz), palette.BrassAccent, Enum.Material.Metal, false)
		local globe = mPart("FacadeSconce", Vector3.new(0.95, 1.5, 0.95), CFrame.new(sx, sy + 0.55, sz + 0.42), Color3.fromRGB(255, 214, 132), Enum.Material.Neon, false, 0.10, Enum.PartType.Ball)
		mPart(prefix .. "_Cap", Vector3.new(1.15, 0.25, 1.15), CFrame.new(sx, sy + 1.35, sz + 0.42), palette.BrassAccent, Enum.Material.Metal, false)
		if emitLight then
			addWarmLight(globe, 26, 0.95, Color3.fromRGB(255, 206, 128))
		end
	end

	-- Sculpted Beaux-Arts Curved Center Pediment Crest with Golden Sunburst Medallion & Flanking Urns!
	local function addCenterCrestPediment(prefix: string, baseY: number, frontZ: number, spanW: number): ()
		mPart(prefix .. "_Plinth", Vector3.new(spanW, 1.6, 1.4), CFrame.new(0, baseY + 0.8, frontZ), marbleWhite, Enum.Material.Marble, false)
		mPart(prefix .. "_ArchStep", Vector3.new(spanW * 0.66, 2.2, 1.5), CFrame.new(0, baseY + 2.5, frontZ), marbleWhite, Enum.Material.Marble, false)
		mPart(prefix .. "_ArchCrown", Vector3.new(1.4, spanW * 0.46, spanW * 0.46), CFrame.new(0, baseY + 3.2, frontZ) * CFrame.Angles(0, math.rad(90), 0), marbleWhite, Enum.Material.Marble, false, nil, Enum.PartType.Cylinder)
		mPart(prefix .. "_GoldMedallion", Vector3.new(1.55, spanW * 0.24, spanW * 0.24), CFrame.new(0, baseY + 3.2, frontZ + 0.15) * CFrame.Angles(0, math.rad(90), 0), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		-- Stepped side scrolls (WedgeParts sloping gracefully down from crown!)
		for _, side in ipairs({ -1, 1 }) do
			local rotY = if side < 0 then (math.pi * 0.5) else (-math.pi * 0.5)
			mWedge(prefix .. "_Scroll", Vector3.new(1.4, 2.4, spanW * 0.26), CFrame.new(side * (spanW * 0.36), baseY + 2.4, frontZ) * CFrame.Angles(0, rotY, 0), marbleWhite, Enum.Material.Marble, false)
			mPart(prefix .. "_UrnBase", Vector3.new(1.2, 1.4, 1.2), CFrame.new(side * (spanW * 0.48), baseY + 2.2, frontZ), marbleWhite, Enum.Material.Marble, false)
			mPart(prefix .. "_UrnOrb", Vector3.new(1.1, 1.1, 1.1), CFrame.new(side * (spanW * 0.48), baseY + 3.25, frontZ), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Ball)
		end
	end

	-- Pitched Parisian Mansard Slate Eave Skirt with Sculpted Dormer Windows (destroys cube edges!)
	local function addMansardEaveSkirt(prefix: string, baseY: number, outerHalfW: number, outerFrontZ: number, backZ: number, skirtH: number, skirtDepth: number): ()
		local slateCol = palette.RoofColor
		local midZ = (outerFrontZ + backZ) * 0.5
		local sideD = outerFrontZ - backZ
		-- Front pitched mansard slope
		mWedge(prefix .. "_SkirtF", Vector3.new(outerHalfW * 2, skirtH, skirtDepth), CFrame.new(0, baseY + skirtH * 0.5, outerFrontZ - skirtDepth * 0.5) * CFrame.Angles(0, math.pi, 0), slateCol, Enum.Material.Slate, false)
		mPart(prefix .. "_EaveTrimF", Vector3.new(outerHalfW * 2 + 0.8, 0.45, 0.7), CFrame.new(0, baseY + 0.2, outerFrontZ + 0.15), palette.BrassAccent, Enum.Material.Metal, false)
		mPart(prefix .. "_CrestTrimF", Vector3.new((outerHalfW - skirtDepth) * 2 + 0.8, 0.42, 0.55), CFrame.new(0, baseY + skirtH, outerFrontZ - skirtDepth), palette.BrassAccent, Enum.Material.Metal, false)
		-- Parisian Mansard Dormer Windows punctuating the front pitched slate roof!
		local dormerCount = if outerHalfW >= 34 then 4 else 2
		for i = 1, dormerCount do
			local dx = -outerHalfW * 0.72 + ((i - 0.5) / dormerCount) * (outerHalfW * 1.44)
			local dz = outerFrontZ - skirtDepth * 0.35
			mPart(prefix .. "_DormerFrame" .. i, Vector3.new(3.2, skirtH * 0.82, 1.8), CFrame.new(dx, baseY + skirtH * 0.52, dz), marbleWhite, Enum.Material.Marble, false)
			mPart(prefix .. "_DormerCap" .. i, Vector3.new(3.6, 0.48, 2.2), CFrame.new(dx, baseY + skirtH * 0.96, dz), palette.BrassAccent, Enum.Material.Metal, false)
			mPart(prefix .. "_DormerArchWin_Glass" .. i, Vector3.new(2.1, skirtH * 0.54, 0.35), CFrame.new(dx, baseY + skirtH * 0.50, dz + 0.82), warmWinGlow, Enum.Material.Neon, false, 0.14)
		end
		-- Left & Right pitched mansard slopes
		for _, side in ipairs({ -1, 1 }) do
			local tag = if side < 0 then "L" else "R"
			local rotY = if side < 0 then (math.pi * 0.5) else (-math.pi * 0.5)
			mWedge(prefix .. "_Skirt" .. tag, Vector3.new(sideD, skirtH, skirtDepth), CFrame.new(side * (outerHalfW - skirtDepth * 0.5), baseY + skirtH * 0.5, midZ) * CFrame.Angles(0, rotY, 0), slateCol, Enum.Material.Slate, false)
			mPart(prefix .. "_EaveTrim" .. tag, Vector3.new(0.65, 0.45, sideD + 0.8), CFrame.new(side * (outerHalfW + 0.15), baseY + 0.2, midZ), palette.BrassAccent, Enum.Material.Metal, false)
		end
	end

	-- Stepped Terrace Balustrade with Carved Corner Pedestal Urns & Soft Golden Orb Lamps!
	local function addArtDecoBalustrade(prefix: string, y: number, halfW: number, frontZ: number, backZ: number): ()
		local railH = 3.0
		local midZ = (frontZ + backZ) * 0.5
		local sideD = frontZ - backZ
		-- Low stone curb + brass top handrail + solid invisible waist-high guard so players on Lv.7-8 / upper terraces NEVER cross or fall through the wall line!
		mPart(prefix .. "_CurbF", Vector3.new(halfW * 2, 0.65, 0.7), CFrame.new(0, y + 0.32, frontZ), marbleWhite, Enum.Material.Marble, true)
		mPart(prefix .. "_RailF", Vector3.new(halfW * 2 + 0.4, 0.32, 0.85), CFrame.new(0, y + railH, frontZ), palette.BrassAccent, Enum.Material.Metal, true)
		mPart(prefix .. "_GuardF", Vector3.new(halfW * 2, railH + 0.4, 0.85), CFrame.new(0, y + (railH + 0.4) * 0.5, frontZ), marbleWhite, Enum.Material.SmoothPlastic, true, 1)
		-- Vertical stone balusters along front terrace
		local frontCount = math.max(8, math.floor(halfW * 2 / 3.8))
		for i = 1, frontCount - 1 do
			local bx = -halfW + (i / frontCount) * (halfW * 2)
			mPart(prefix .. "_BalF", Vector3.new(0.42, railH - 0.7, 0.42), CFrame.new(bx, y + railH * 0.5 + 0.1, frontZ), marbleWhite, Enum.Material.Marble, false)
		end
		for _, side in ipairs({ -1, 1 }) do
			local tag = if side < 0 then "L" else "R"
			mPart(prefix .. "_Curb" .. tag, Vector3.new(0.7, 0.65, sideD), CFrame.new(side * halfW, y + 0.32, midZ), marbleWhite, Enum.Material.Marble, true)
			mPart(prefix .. "_Rail" .. tag, Vector3.new(0.85, 0.32, sideD + 0.4), CFrame.new(side * halfW, y + railH, midZ), palette.BrassAccent, Enum.Material.Metal, true)
			mPart(prefix .. "_Guard" .. tag, Vector3.new(0.85, railH + 0.4, sideD), CFrame.new(side * halfW, y + (railH + 0.4) * 0.5, midZ), marbleWhite, Enum.Material.SmoothPlastic, true, 1)
		end
		-- Sculpted Corner Pedestal Urns with Soft Warm Orb Lamps!
		for _, sx in ipairs({ -halfW, halfW }) do
			mPart(prefix .. "_CornerPed", Vector3.new(2.0, railH + 0.8, 2.0), CFrame.new(sx, y + (railH + 0.8) * 0.5, frontZ), marbleWhite, Enum.Material.Marble, true)
			mPart(prefix .. "_CornerCap", Vector3.new(2.4, 0.4, 2.4), CFrame.new(sx, y + railH + 0.95, frontZ), palette.BrassAccent, Enum.Material.Metal, false)
			local orb = mPart(prefix .. "_CornerLamp", Vector3.new(1.5, 1.5, 1.5), CFrame.new(sx, y + railH + 1.9, frontZ), Color3.fromRGB(255, 224, 152), Enum.Material.Neon, false, 0.25, Enum.PartType.Ball)
			addWarmLight(orb, 16, 0.36, Color3.fromRGB(255, 214, 146))
		end
	end

	-- Reusable dining table + 2 plush chairs + glowing glass lantern & fine place settings (zero-clipping!)
	local function addDiningTableSet(tag: string, tx: number, floorY: number, tz: number, isLuxury: boolean): ()
		local topCol = if isLuxury then Color3.fromRGB(240, 236, 228)
			elseif tier >= 4 then Color3.fromRGB(52, 56, 66)
			else palette.TableTop
		local topMat = if isLuxury or tier >= 4 then Enum.Material.Marble else palette.TableMat
		local legCol = if isLuxury then palette.BrassAccent else Color3.fromRGB(36, 38, 44)
		local seatCol = if isLuxury then Color3.fromRGB(122, 28, 38) else palette.SeatLeather
		local runnerCol = if isLuxury then Color3.fromRGB(132, 24, 38) else Color3.fromRGB(236, 228, 212)

		mPart(tag .. "_Base", Vector3.new(2.2, 0.35, 2.2), CFrame.new(tx, floorY + 0.18, tz), legCol, Enum.Material.Metal, false)
		mPart(tag .. "_Pedestal", Vector3.new(0.7, 2.75, 0.7), CFrame.new(tx, floorY + 1.65, tz), legCol, Enum.Material.Metal, true)
		mPart(tag .. "_Top", Vector3.new(6.2, 0.32, 4.4), CFrame.new(tx, floorY + 3.12, tz), topCol, topMat, true)
		if isLuxury then
			mPart(tag .. "_GoldRim", Vector3.new(6.4, 0.14, 4.6), CFrame.new(tx, floorY + 3.04, tz), palette.BrassAccent, Enum.Material.Metal, false)
		end
		-- Woven linen runner + glowing amber glass tabletop lantern + porcelain dining plates
		mPart(tag .. "_Runner", Vector3.new(1.75, 0.05, 4.35), CFrame.new(tx, floorY + 3.30, tz), runnerCol, Enum.Material.Fabric, false)
		mPart(tag .. "_LampFoot", Vector3.new(0.22, 0.52, 0.52), CFrame.new(tx, floorY + 3.40, tz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		local tblLamp = mPart(tag .. "_LampGlow", Vector3.new(0.50, 0.54, 0.54), CFrame.new(tx, floorY + 3.74, tz) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(255, 224, 148), Enum.Material.Neon, false, nil, Enum.PartType.Cylinder)
		if tblLamp then
			tblLamp:SetAttribute("KeepAlwaysOn", true)
		end
		mPart(tag .. "_LampCap", Vector3.new(0.12, 0.64, 0.64), CFrame.new(tx, floorY + 4.02, tz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)

		for _, dz in ipairs({ 3.25, -3.25 }) do
			local dir = if dz > 0 then 1 else -1
			mPart(tag .. "_Plate", Vector3.new(0.08, 1.15, 1.15), CFrame.new(tx, floorY + 3.32, tz + dir * 1.42) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(246, 244, 238), Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
			mPart(tag .. "_Seat", Vector3.new(2.3, 0.45, 2.2), CFrame.new(tx, floorY + 1.65, tz + dz), seatCol, Enum.Material.Fabric, false)
			mPart(tag .. "_Legs", Vector3.new(1.9, 1.45, 1.8), CFrame.new(tx, floorY + 0.72, tz + dz), legCol, Enum.Material.Wood, false)
			mPart(tag .. "_Back", Vector3.new(2.3, 2.1, 0.32), CFrame.new(tx, floorY + 2.85, tz + dz + dir * 1.0), seatCol, Enum.Material.Fabric, false)
		end
	end

	-- Seamless Floor-1 Subfloor recessed cleanly 0.08 below DiningFloor (top 0.72 vs 0.80 -> ZERO floor z-fighting!)
	mPart("MainHall_FlushSubfloor", Vector3.new(77.4, 0.44, 50.4), CFrame.new(0, 0.50, -6.2), palette.FloorWood, Enum.Material.WoodPlanks, true)

	-- Sculptural Grand Circular Spiral Staircase (40 smooth wide radial treads per 308° flight, centered at (cx, cz), plush velvet runner, brass leading nosing & solid curved balustrade!)
	-- Leaves a wide 52° flat South Landing gate (a=64°..116°) facing the Mezzanine Bridge so every floor enters/exits cleanly with ZERO gaps, sticking, or collisions!
	local SPIRAL_CX = 8.5
	local SPIRAL_CZ = -45.0
	local SPIRAL_CORE_R = 1.8
	local SPIRAL_OUTER_R = 11.0

	local function addSpiralStaircase(
		prefix: string,
		cx: number,
		cz: number,
		startY: number,
		endY: number,
		coreR: number,
		outerR: number,
		stepCol: Color3,
		stepMat: Enum.Material
	): ()
		local steps = 40
		local startDeg = 116.0
		local sweepDeg = 308.0 -- Sweeps 116° -> 180° (W) -> 270° (N) -> 360° (E) -> 424° (= 64° S-Landing)
		local stepDeg = sweepDeg / steps
		local dy = (endY - startY) / steps
		local radLen = outerR - coreR
		local midR = (coreR + outerR) * 0.5
		local railR = outerR - 0.22
		local treadDepth = 2.25

		local prevRailPos: Vector3? = nil
		local prevKneePos: Vector3? = nil
		local prevGuardPos: Vector3? = nil
		for i = 1, steps do
			local a = math.rad(startDeg + (i - 0.5) * stepDeg)
			local cosA = math.cos(a)
			local sinA = math.sin(a)
			local stepTopY = startY + i * dy
			local treadCF = CFrame.new(cx + cosA * midR, stepTopY - 0.34, cz + sinA * midR) * CFrame.Angles(0, -a, 0)

			-- Walkable wide wood tread (silky 0.535-stud rise & smooth tangent overlap -> zero cracks or getting stuck!)
			local tread = mPart(prefix .. "_Step_" .. tostring(i), Vector3.new(radLen, 0.68, treadDepth), treadCF, stepCol, stepMat, true)
			if tread then
				tread.CanQuery = true
			end
			-- Plush burgundy velvet carpet inlay + gleaming brass leading-edge stair nosing on the FRONT (+Z) step edge!
			mPart(prefix .. "_Runner_" .. tostring(i), Vector3.new(radLen - 2.4, 0.06, 1.82), treadCF * CFrame.new(0, 0.36, 0), velvetRed, Enum.Material.Fabric, false)
			mPart(prefix .. "_Nose_" .. tostring(i), Vector3.new(radLen - 0.12, 0.10, 0.16), treadCF * CFrame.new(0, 0.32, treadDepth * 0.5 - 0.08), palette.BrassAccent, Enum.Material.Metal, false)

			-- Outer curved wrought-iron spindle balustrade, continuous brass handrail & solid invisible safety guard!
			local rx = cx + cosA * railR
			local rz = cz + sinA * railR
			if i % 2 == 1 or i == steps then
				mPart(prefix .. "_Spindle_" .. tostring(i), Vector3.new(0.18, 3.3, 0.18), CFrame.new(rx, stepTopY + 1.65, rz), darkSteel, Enum.Material.Metal, false)
			end
			local railPos = Vector3.new(rx, stepTopY + 3.3, rz)
			local kneePos = Vector3.new(rx, stepTopY + 1.60, rz)
			local guardPos = Vector3.new(rx, stepTopY + 1.85, rz)
			if prevRailPos and prevKneePos and prevGuardPos then
				local segVec = railPos - prevRailPos
				if segVec.Magnitude > 0.05 then
					mPart(prefix .. "_Handrail_" .. tostring(i), Vector3.new(0.32, 0.30, segVec.Magnitude + 0.14), CFrame.lookAt((prevRailPos + railPos) * 0.5, railPos), palette.BrassAccent, Enum.Material.Metal, false)
					mPart(prefix .. "_KneeRail_" .. tostring(i), Vector3.new(0.18, 0.18, segVec.Magnitude + 0.12), CFrame.lookAt((prevKneePos + kneePos) * 0.5, kneePos), darkSteel, Enum.Material.Metal, false)
					-- Invisible solid railing guard keeps players cleanly on the grand staircase when sprinting!
					mPart(prefix .. "_Guard_" .. tostring(i), Vector3.new(0.35, 3.6, segVec.Magnitude + 0.20), CFrame.lookAt((prevGuardPos + guardPos) * 0.5, guardPos), darkSteel, Enum.Material.SmoothPlastic, true, 1)
				end
			end
			prevRailPos = railPos
			prevKneePos = kneePos
			prevGuardPos = guardPos
		end

		-- Sculpted Marble & Brass Newel Posts with Warm Glowing Orbs framing the start (116°) & arrival (64°) of the spiral flight!
		local newels = {
			{ ang = math.rad(startDeg), y = startY, emit = true },
			{ ang = math.rad(startDeg + sweepDeg), y = endY, emit = false },
		}
		for idx, nw in ipairs(newels) do
			local nx = cx + math.cos(nw.ang) * railR
			local nz = cz + math.sin(nw.ang) * railR
			mPart(prefix .. "_NewelPost_" .. tostring(idx), Vector3.new(0.90, 3.6, 0.90), CFrame.new(nx, nw.y + 1.80, nz), marbleWhite, Enum.Material.Marble, false)
			mPart(prefix .. "_NewelCap_" .. tostring(idx), Vector3.new(1.12, 0.26, 1.12), CFrame.new(nx, nw.y + 3.70, nz), palette.BrassAccent, Enum.Material.Metal, false)
			local orb = mPart(prefix .. "_NewelOrb_" .. tostring(idx), Vector3.new(0.86, 0.86, 0.86), CFrame.new(nx, nw.y + 4.22, nz), Color3.fromRGB(255, 224, 148), Enum.Material.Neon, false, nil, Enum.PartType.Ball)
			if orb then
				orb:SetAttribute("KeepAlwaysOn", true)
				if nw.emit then
					addWarmLight(orb, 34, 0.95, Color3.fromRGB(255, 218, 152), true)
				end
			end
		end
	end

	-- Sleek Open-Shaft Upper Mezzanine Bridge & Flush Radial South Landing Fan connecting each upper floor seamlessly to the Spiral Staircase!
	local function addSpiralMezzanineDeck(prefix: string, floorY: number, deckCol: Color3, deckMat: Enum.Material): ()
		local deckCenterY = floorY - 0.70
		-- Main Mezzanine Bridge spanning the 28-stud rear archway (X = -14.2..+14.2, Z = -34.0..-30.2)
		mPart(prefix .. "_Bridge", Vector3.new(28.4, 1.4, 3.8), CFrame.new(0.0, deckCenterY, -32.1), deckCol, deckMat, true)
		mPart(prefix .. "_BridgeTrim", Vector3.new(28.6, 0.24, 0.32), CFrame.new(0.0, floorY - 0.08, -34.0), palette.BrassAccent, Enum.Material.Metal, false)

		-- 5 Flush Radial Pie-Slices filling the wide 52° South Landing Sector (a=70°..110°) with 6° clearance from top step -> ZERO clipping or gaps!
		local radLen = SPIRAL_OUTER_R - SPIRAL_CORE_R
		local midR = (SPIRAL_CORE_R + SPIRAL_OUTER_R) * 0.5
		for sliceIdx, deg in ipairs({ 70.0, 80.0, 90.0, 100.0, 110.0 }) do
			local a = math.rad(deg)
			local sliceCF = CFrame.new(SPIRAL_CX + math.cos(a) * midR, deckCenterY, SPIRAL_CZ + math.sin(a) * midR) * CFrame.Angles(0, -a, 0)
			mPart(prefix .. "_FanLanding_" .. tostring(sliceIdx), Vector3.new(radLen, 1.4, 2.35), sliceCF, deckCol, deckMat, true)
			mPart(prefix .. "_FanCarpet_" .. tostring(sliceIdx), Vector3.new(radLen - 2.4, 0.06, 1.95), sliceCF * CFrame.new(0, 0.73, 0), velvetRed, Enum.Material.Fabric, false)
		end
		-- Flush curved-to-straight Bridge Apron strictly at the tangent seam (X=+3.6..+13.4, Z=-34.9..-33.1)
		mPart(prefix .. "_BridgeApron", Vector3.new(9.8, 1.4, 1.8), CFrame.new(SPIRAL_CX, deckCenterY, -34.0), deckCol, deckMat, true)

		-- Ornamental Wrought-Iron & Brass Mezzanine Balustrades (leaving X=+3.6..+13.4 wide open onto the Grand Spiral Landing!)
		local function addBalustradeRun(rTag: string, pA: Vector3, pB: Vector3): ()
			local vec = pB - pA
			local len = vec.Magnitude
			if len < 0.5 then return end
			local mid = (pA + pB) * 0.5
			local runCF = CFrame.lookAt(mid, pB)
			-- Invisible solid waist-high guard prevents accidental falls while keeping open sightlines!
			mPart(rTag .. "_Guard", Vector3.new(0.28, 3.1, len), runCF * CFrame.new(0, 1.55, 0), darkSteel, Enum.Material.SmoothPlastic, true, 1)
			mPart(rTag .. "_TopRail", Vector3.new(0.32, 0.26, len + 0.16), runCF * CFrame.new(0, 3.15, 0), palette.BrassAccent, Enum.Material.Metal, false)
			mPart(rTag .. "_BotRail", Vector3.new(0.22, 0.18, len), runCF * CFrame.new(0, 0.35, 0), darkSteel, Enum.Material.Metal, false)
			local postCount = math.max(2, math.floor(len / 1.8))
			for pi = 0, postCount do
				local t = pi / postCount
				local pos = pA:Lerp(pB, t)
				mPart(rTag .. "_Post", Vector3.new(0.16, 2.9, 0.16), CFrame.new(pos.X, floorY + 1.65, pos.Z), darkSteel, Enum.Material.Metal, false)
			end
		end
		addBalustradeRun(prefix .. "_RailNL", Vector3.new(-14.0, floorY, -34.0), Vector3.new(3.6, floorY, -34.0))
		addBalustradeRun(prefix .. "_RailNR", Vector3.new(13.4, floorY, -34.0), Vector3.new(14.0, floorY, -34.0))
		addBalustradeRun(prefix .. "_RailW", Vector3.new(-14.0, floorY, -34.0), Vector3.new(-14.0, floorY, -30.4))
		addBalustradeRun(prefix .. "_RailE", Vector3.new(14.0, floorY, -34.0), Vector3.new(14.0, floorY, -30.4))
	end

	-- =========================================================================
	-- FINE-DINING INTERIOR LIVING DECOR HELPERS (Trees, Chandeliers, Rugs, Art, Piano, Signage)
	-- =========================================================================
	local function addIndoorTree(tag: string, px: number, floorY: number, pz: number, sc: number?): ()
		local s = sc or 1.0
		mPart(tag .. "_Pot", Vector3.new(2.0 * s, 2.2 * s, 2.0 * s), CFrame.new(px, floorY + 1.1 * s, pz), marbleWhite, Enum.Material.Marble, false)
		mPart(tag .. "_Rim", Vector3.new(2.25 * s, 0.26 * s, 2.25 * s), CFrame.new(px, floorY + 2.25 * s, pz), palette.BrassAccent, Enum.Material.Metal, false)
		mPart(tag .. "_Soil", Vector3.new(0.18 * s, 1.75 * s, 1.75 * s), CFrame.new(px, floorY + 2.22 * s, pz) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(58, 42, 30), Enum.Material.Slate, false, nil, Enum.PartType.Cylinder)
		mPart(tag .. "_Trunk", Vector3.new(3.6 * s, 0.44 * s, 0.44 * s), CFrame.new(px, floorY + 3.8 * s, pz) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(92, 62, 40), Enum.Material.Wood, false, nil, Enum.PartType.Cylinder)
		mPart(tag .. "_LeafMain", Vector3.new(3.2 * s, 2.9 * s, 3.2 * s), CFrame.new(px, floorY + 6.2 * s, pz), Color3.fromRGB(64, 114, 58), Enum.Material.Grass, false, nil, Enum.PartType.Ball)
		mPart(tag .. "_LeafHi", Vector3.new(2.2 * s, 2.0 * s, 2.2 * s), CFrame.new(px + 0.55 * s, floorY + 7.4 * s, pz - 0.35 * s), Color3.fromRGB(82, 132, 70), Enum.Material.Grass, false, nil, Enum.PartType.Ball)
		mPart(tag .. "_LeafLow", Vector3.new(2.1 * s, 1.8 * s, 2.1 * s), CFrame.new(px - 0.65 * s, floorY + 5.6 * s, pz + 0.45 * s), Color3.fromRGB(50, 96, 48), Enum.Material.Grass, false, nil, Enum.PartType.Ball)
	end

	local function addInteriorChandelier(tag: string, cx: number, ceilingY: number, cz: number, radius: number, dropLen: number): ()
		local ringY = ceilingY - dropLen
		mPart(tag .. "_Rosette", Vector3.new(0.32, 1.9, 1.9), CFrame.new(cx, ceilingY - 0.16, cz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		mPart(tag .. "_Rod", Vector3.new(0.22, dropLen, 0.22), CFrame.new(cx, ceilingY - dropLen * 0.5, cz), palette.BrassAccent, Enum.Material.Metal, false)
		-- Golden Spokes + Crystal Center Core
		mPart(tag .. "_SpokeX", Vector3.new(radius * 2, 0.20, 0.24), CFrame.new(cx, ringY, cz), palette.BrassAccent, Enum.Material.Metal, false)
		mPart(tag .. "_SpokeZ", Vector3.new(0.24, 0.20, radius * 2), CFrame.new(cx, ringY, cz), palette.BrassAccent, Enum.Material.Metal, false)
		local core = mPart(tag .. "_CrystalCore", Vector3.new(1.5, 1.9, 1.5), CFrame.new(cx, ringY - 0.55, cz), Color3.fromRGB(255, 232, 182), Enum.Material.Neon, false, 0.22, Enum.PartType.Ball)
		addWarmLight(core, 32, 0.54, Color3.fromRGB(255, 218, 156), true)
		-- 6 Glowing Warm Candle Bulbs around perimeter
		for i = 0, 5 do
			local ang = math.rad(i * 60)
			local bx = cx + math.cos(ang) * radius
			local bz = cz + math.sin(ang) * radius
			mPart(tag .. "_Cup", Vector3.new(0.22, 0.65, 0.65), CFrame.new(bx, ringY + 0.15, bz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
			local bulb = mPart(tag .. "_Bulb", Vector3.new(0.55, 0.85, 0.55), CFrame.new(bx, ringY + 0.62, bz), Color3.fromRGB(255, 228, 158), Enum.Material.Neon, false, nil, Enum.PartType.Ball)
			if bulb then
				bulb:SetAttribute("KeepAlwaysOn", true)
			end
		end
	end

	local function addGlobePendant(tag: string, cx: number, ceilingY: number, cz: number, dropLen: number, emitLight: boolean?): ()
		local bulbY = ceilingY - dropLen
		mPart(tag .. "_Rosette", Vector3.new(0.24, 1.1, 1.1), CFrame.new(cx, ceilingY - 0.12, cz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		mPart(tag .. "_Rod", Vector3.new(0.16, dropLen - 0.5, 0.16), CFrame.new(cx, ceilingY - (dropLen - 0.5) * 0.5, cz), darkSteel, Enum.Material.Metal, false)
		mPart(tag .. "_Collar", Vector3.new(0.32, 1.5, 1.5), CFrame.new(cx, bulbY + 0.55, cz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		local globe = mPart(tag .. "_Globe", Vector3.new(1.35, 1.35, 1.35), CFrame.new(cx, bulbY, cz), Color3.fromRGB(255, 226, 156), Enum.Material.Neon, false, nil, Enum.PartType.Ball)
		if globe then
			globe:SetAttribute("KeepAlwaysOn", true)
			if emitLight ~= false then
				addWarmLight(globe, 28, 0.52, Color3.fromRGB(255, 218, 152), true)
			end
		end
	end

	local function addAreaRug(tag: string, cx: number, floorY: number, cz: number, w: number, d: number, mainCol: Color3, trimCol: Color3?): ()
		mPart(tag .. "_Border", Vector3.new(w, 0.05, d), CFrame.new(cx, floorY + 0.035, cz), trimCol or Color3.fromRGB(168, 136, 76), Enum.Material.Fabric, false)
		mPart(tag .. "_Field", Vector3.new(math.max(1, w - 0.9), 0.07, math.max(1, d - 0.9)), CFrame.new(cx, floorY + 0.048, cz), mainCol, Enum.Material.Fabric, false)
	end

	local function addInteriorSconce(tag: string, sx: number, sy: number, sz: number, normalDir: string, emitLight: boolean?): ()
		local ox, oz = 0, 0
		if normalDir == "Z+" then oz = 0.42
		elseif normalDir == "Z-" then oz = -0.42
		elseif normalDir == "X+" then ox = 0.42
		else ox = -0.42 end
		mPart(tag .. "_Plate", Vector3.new(0.55, 1.35, 0.55), CFrame.new(sx, sy, sz), palette.BrassAccent, Enum.Material.Metal, false)
		local glow = mPart(tag .. "_Shade", Vector3.new(1.1, 0.65, 0.65), CFrame.new(sx + ox, sy + 0.4, sz + oz) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(255, 224, 148), Enum.Material.Neon, false, nil, Enum.PartType.Cylinder)
		if glow then
			glow:SetAttribute("KeepAlwaysOn", true)
			if emitLight then
				addWarmLight(glow, 22, 0.46, Color3.fromRGB(255, 214, 144), true)
			end
		end
	end

	local function addWallArt(tag: string, cx: number, cy: number, cz: number, w: number, h: number, facingAxis: string, accentCol: Color3): ()
		local rotY = if facingAxis == "Z+" then 0
			elseif facingAxis == "Z-" then math.pi
			elseif facingAxis == "X+" then math.rad(90)
			else math.rad(-90)
		local cf = CFrame.new(cx, cy, cz) * CFrame.Angles(0, rotY, 0)
		mPart(tag .. "_Frame", Vector3.new(w, h, 0.35), cf, Color3.fromRGB(74, 48, 30), Enum.Material.Wood, false)
		mPart(tag .. "_GoldInlay", Vector3.new(w - 0.45, h - 0.45, 0.28), cf * CFrame.new(0, 0, 0.06), palette.BrassAccent, Enum.Material.Metal, false)
		mPart(tag .. "_Canvas", Vector3.new(w - 0.95, h - 0.95, 0.14), cf * CFrame.new(0, 0, 0.18), Color3.fromRGB(36, 46, 62), Enum.Material.Fabric, false)
		mPart(tag .. "_ArtHorizon", Vector3.new(w - 1.35, (h - 1.35) * 0.44, 0.12), cf * CFrame.new(0, -h * 0.18, 0.24), Color3.fromRGB(162, 114, 72), Enum.Material.SmoothPlastic, false)
		mPart(tag .. "_ArtAccent", Vector3.new((w - 1.6) * 0.42, (h - 1.6) * 0.42, 0.12), cf * CFrame.new(-w * 0.16, h * 0.04, 0.25), accentCol, Enum.Material.SmoothPlastic, false)
		mPart(tag .. "_ArtMoon", Vector3.new(0.14, h * 0.24, h * 0.24), cf * CFrame.new(w * 0.18, h * 0.16, 0.25) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(246, 206, 126), Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
		local pLight = mPart(tag .. "_PicLamp", Vector3.new(w * 0.42, 0.16, 0.50), cf * CFrame.new(0, h * 0.5 + 0.32, 0.40), Color3.fromRGB(255, 226, 156), Enum.Material.Neon, false)
		if pLight then
			pLight:SetAttribute("KeepAlwaysOn", true)
		end
	end

	local function addGrandPiano(tag: string, cx: number, floorY: number, cz: number): ()
		local ebony = Color3.fromRGB(22, 24, 30)
		-- Glossy Ebony Grand Piano Cabinet + Curved Tail + 3 Tapered Legs + Brass Pedals
		mPart(tag .. "_Body", Vector3.new(5.6, 1.35, 4.4), CFrame.new(cx, floorY + 2.85, cz + 0.6), ebony, Enum.Material.SmoothPlastic, true)
		mPart(tag .. "_Tail", Vector3.new(1.35, 4.6, 4.6), CFrame.new(cx - 0.55, floorY + 2.85, cz - 1.55) * CFrame.Angles(0, 0, math.rad(90)), ebony, Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
		mPart(tag .. "_Lid", Vector3.new(5.4, 0.22, 6.2), CFrame.new(cx - 0.2, floorY + 4.35, cz - 0.2) * CFrame.Angles(0, 0, math.rad(24)), ebony, Enum.Material.SmoothPlastic, false)
		mPart(tag .. "_PropStick", Vector3.new(0.12, 2.3, 0.12), CFrame.new(cx + 1.9, floorY + 4.45, cz - 0.6) * CFrame.Angles(0, 0, math.rad(-14)), palette.BrassAccent, Enum.Material.Metal, false)
		mPart(tag .. "_KeyWhite", Vector3.new(4.9, 0.22, 0.95), CFrame.new(cx, floorY + 2.55, cz + 3.05), Color3.fromRGB(248, 246, 240), Enum.Material.SmoothPlastic, false)
		mPart(tag .. "_KeyBlack", Vector3.new(4.5, 0.14, 0.48), CFrame.new(cx, floorY + 2.70, cz + 2.86), ebony, Enum.Material.SmoothPlastic, false)
		mPart(tag .. "_MusicStand", Vector3.new(2.2, 0.95, 0.12), CFrame.new(cx, floorY + 3.85, cz + 2.2) * CFrame.Angles(math.rad(-18), 0, 0), palette.BrassAccent, Enum.Material.Metal, false)
		for _, lp in ipairs({ Vector3.new(-2.2, 1.15, 2.2), Vector3.new(2.2, 1.15, 2.2), Vector3.new(-0.5, 1.15, -3.1) }) do
			mPart(tag .. "_Leg", Vector3.new(0.36, 2.3, 0.36), CFrame.new(cx + lp.X, floorY + lp.Y, cz + lp.Z), ebony, Enum.Material.SmoothPlastic, false)
			mPart(tag .. "_Caster", Vector3.new(0.42, 0.25, 0.42), CFrame.new(cx + lp.X, floorY + 0.14, cz + lp.Z), palette.BrassAccent, Enum.Material.Metal, false)
		end
		-- Plush Velvet Piano Bench facing keyboard (+Z)
		mPart(tag .. "_BenchBase", Vector3.new(3.2, 1.35, 1.3), CFrame.new(cx, floorY + 0.72, cz + 4.65), ebony, Enum.Material.Wood, false)
		mPart(tag .. "_BenchTop", Vector3.new(3.4, 0.36, 1.45), CFrame.new(cx, floorY + 1.55, cz + 4.65), velvetRed, Enum.Material.Fabric, false)
	end

	local function addArchwaySign(tag: string, cx: number, cy: number, cz: number, w: number, h: number, frontText: string, frontSub: string, backText: string, backSub: string): ()
		mPart(tag .. "_Frame", Vector3.new(w + 0.6, h + 0.5, 0.45), CFrame.new(cx, cy, cz), palette.BrassAccent, Enum.Material.Metal, false)
		local board = mPart(tag .. "_Board", Vector3.new(w, h, 0.52), CFrame.new(cx, cy, cz), Color3.fromRGB(20, 22, 28), Enum.Material.SmoothPlastic, false)
		if not board then return end
		local faces = {
			{ Face = Enum.NormalId.Back, Title = frontText, Sub = frontSub }, -- +Z faces Dining Hall
			{ Face = Enum.NormalId.Front, Title = backText, Sub = backSub }, -- -Z faces Rear Atrium
		}
		for _, f in ipairs(faces) do
			local sg = Instance.new("SurfaceGui")
			sg.Name = "WayfindingGui_" .. f.Face.Name
			sg.Face = f.Face
			sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			sg.PixelsPerStud = 34
			sg.LightInfluence = 0
			sg.Parent = board

			local bg = Instance.new("Frame")
			bg.Size = UDim2.fromScale(1, 1)
			bg.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
			bg.BorderSizePixel = 0
			bg.Parent = sg

			local t1 = Instance.new("TextLabel")
			t1.Position = UDim2.new(0.03, 0, 0.08, 0)
			t1.Size = UDim2.new(0.94, 0, 0.48, 0)
			t1.BackgroundTransparency = 1
			t1.Font = Enum.Font.GothamBlack
			t1.TextScaled = true
			t1.Text = f.Title
			t1.TextColor3 = Color3.fromRGB(255, 226, 146)
			t1.Parent = bg

			local t2 = Instance.new("TextLabel")
			t2.Position = UDim2.new(0.04, 0, 0.58, 0)
			t2.Size = UDim2.new(0.92, 0, 0.32, 0)
			t2.BackgroundTransparency = 1
			t2.Font = Enum.Font.GothamBold
			t2.TextScaled = true
			t2.Text = f.Sub
			t2.TextColor3 = Color3.fromRGB(232, 226, 212)
			t2.Parent = bg
		end
	end

	-- Double-sided brass architectural wall/door plaque supporting any orientation (always readable from both sides!)
	local function addRotatedSign(tag: string, cf: CFrame, w: number, h: number, title: string, sub: string): ()
		mPart(tag .. "_Frame", Vector3.new(w + 0.45, h + 0.38, 0.34), cf, palette.BrassAccent, Enum.Material.Metal, false)
		local board = mPart(tag .. "_Board", Vector3.new(w, h, 0.40), cf, Color3.fromRGB(20, 22, 28), Enum.Material.SmoothPlastic, false)
		if not board then return end
		for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
			local sg = Instance.new("SurfaceGui")
			sg.Name = "PlaqueGui_" .. face.Name
			sg.Face = face
			sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			sg.PixelsPerStud = 36
			sg.LightInfluence = 0
			sg.Parent = board

			local bg = Instance.new("Frame")
			bg.Size = UDim2.fromScale(1, 1)
			bg.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
			bg.BorderSizePixel = 0
			bg.Parent = sg

			local t1 = Instance.new("TextLabel")
			t1.Position = UDim2.new(0.03, 0, 0.08, 0)
			t1.Size = UDim2.new(0.94, 0, 0.50, 0)
			t1.BackgroundTransparency = 1
			t1.Font = Enum.Font.GothamBlack
			t1.TextScaled = true
			t1.Text = title
			t1.TextColor3 = Color3.fromRGB(255, 226, 146)
			t1.Parent = bg

			local t2 = Instance.new("TextLabel")
			t2.Position = UDim2.new(0.04, 0, 0.58, 0)
			t2.Size = UDim2.new(0.92, 0, 0.32, 0)
			t2.BackgroundTransparency = 1
			t2.Font = Enum.Font.GothamBold
			t2.TextScaled = true
			t2.Text = sub
			t2.TextColor3 = Color3.fromRGB(232, 226, 212)
			t2.Parent = bg
		end
	end

	-- Iconic Ribbed Classical Palace Dome Builder (1:1 visual match to the Restaurant HQ UI icon!)
	local function buildClassicalDome(
		prefix: string,
		cx: number,
		baseY: number,
		cz: number,
		radius: number,
		drumH: number,
		isGoldCrown: boolean
	): ()
		local domeMainCol = if isGoldCrown then Color3.fromRGB(240, 194, 68) else palette.RoofColor
		local goldCol = palette.BrassAccent

		-- Square Sandstone/Marble Plinth Base + Golden Cornice Belt
		local plinthW = radius * 2.25
		mPart(prefix .. "_Plinth", Vector3.new(plinthW, 2.2, plinthW), CFrame.new(cx, baseY + 1.1, cz), palette.WallPrimary, Enum.Material.SmoothPlastic, false)
		mPart(prefix .. "_PlinthGold", Vector3.new(plinthW + 0.9, 0.65, plinthW + 0.9), CFrame.new(cx, baseY + 2.35, cz), goldCol, Enum.Material.Metal, false)

		-- Circular Classical Marble Drum with Illuminated Warm Drum Windows
		local drumY = baseY + 2.4 + drumH * 0.5
		mPart(prefix .. "_Drum", Vector3.new(drumH, radius * 2.02, radius * 2.02), CFrame.new(cx, drumY, cz) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, false, nil, Enum.PartType.Cylinder)
		mPart(prefix .. "_DrumCrown", Vector3.new(0.85, radius * 2.16, radius * 2.16), CFrame.new(cx, baseY + 2.4 + drumH, cz) * CFrame.Angles(0, 0, math.rad(90)), goldCol, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)

		-- 8 Warm Illuminated Drum Windows around the circular drum
		for i = 0, 7 do
			local ang = math.rad(i * 45)
			local wx = cx + math.sin(ang) * (radius * 0.98)
			local wz = cz + math.cos(ang) * (radius * 0.98)
			mPart(prefix .. "_DrumWin_" .. i, Vector3.new(radius * 0.34, drumH * 0.56, 0.55), CFrame.new(wx, drumY, wz) * CFrame.Angles(0, ang, 0), warmWinGlow, Enum.Material.Neon, false, 0.12)
		end

		-- True Hemispherical Classical Dome Shell (sunk slightly into drum crown so bottom half hides cleanly!)
		local domeCenterY = baseY + 2.4 + drumH + 0.2
		mPart(prefix .. "_DomeShell", Vector3.new(radius * 1.98, radius * 1.72, radius * 1.98), CFrame.new(cx, domeCenterY, cz), domeMainCol, Enum.Material.Metal, false, nil, Enum.PartType.Ball)

		-- 6 Bold Gleaming Golden Meridian Ribs hugging the classical dome (pops crisply day & night!)
		local ribGold = Color3.fromRGB(252, 206, 72)
		for r = 0, 5 do
			local rotY = math.rad(r * 30)
			mPart(prefix .. "_DomeRib_" .. r, Vector3.new(radius * 2.08, radius * 1.80, math.max(0.95, radius * 0.105)), CFrame.new(cx, domeCenterY, cz) * CFrame.Angles(0, rotY, 0), ribGold, Enum.Material.Metal, false, nil, Enum.PartType.Ball)
		end

		-- Classical Golden Lantern Cupola + Tapered Spire Finial
		local lanternBaseY = domeCenterY + radius * 0.86
		mPart(prefix .. "_CupolaRing", Vector3.new(0.75, radius * 0.54, radius * 0.54), CFrame.new(cx, lanternBaseY, cz) * CFrame.Angles(0, 0, math.rad(90)), goldCol, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		local lanternCore = mPart(prefix .. "_CupolaLantern", Vector3.new(radius * 0.34, radius * 0.42, radius * 0.42), CFrame.new(cx, lanternBaseY + radius * 0.20, cz) * CFrame.Angles(0, 0, math.rad(90)), warmWinGlow, Enum.Material.Neon, false, 0.20, Enum.PartType.Cylinder)
		addWarmLight(lanternCore, math.min(44, radius * 2.0), 0.62, Color3.fromRGB(255, 224, 148))
		mPart(prefix .. "_CupolaCap", Vector3.new(radius * 0.48, radius * 0.38, radius * 0.48), CFrame.new(cx, lanternBaseY + radius * 0.40, cz), goldCol, Enum.Material.Metal, false, nil, Enum.PartType.Ball)
		mPart(prefix .. "_SpireShaft", Vector3.new(radius * 0.52, math.max(0.6, radius * 0.08), math.max(0.6, radius * 0.08)), CFrame.new(cx, lanternBaseY + radius * 0.72, cz) * CFrame.Angles(0, 0, math.rad(90)), goldCol, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		mPart(prefix .. "_SpireOrb", Vector3.new(radius * 0.19, radius * 0.19, radius * 0.19), CFrame.new(cx, lanternBaseY + radius * 0.98, cz), Color3.fromRGB(255, 232, 146), Enum.Material.Neon, false, nil, Enum.PartType.Ball)
	end

	-- Reusable Warm Glowing Classical Arched Window Bay (matches the golden arched windows in the HQ icon!)
	local function addClassicalArchedWindow(prefix: string, wx: number, wy: number, wz: number, w: number, h: number): ()
		mPart(prefix .. "_Frame", Vector3.new(w + 0.9, h + 0.6, 0.65), CFrame.new(wx, wy, wz), marbleWhite, Enum.Material.Marble, false)
		mPart(prefix .. "_Glass", Vector3.new(w, h, 0.42), CFrame.new(wx, wy, wz + 0.22), warmWinGlow, Enum.Material.Neon, false, 0.14)
		mPart(prefix .. "_ArchTop", Vector3.new(0.42, w, w), CFrame.new(wx, wy + h * 0.5, wz + 0.22) * CFrame.Angles(0, math.rad(90), 0), warmWinGlow, Enum.Material.Neon, false, 0.14, Enum.PartType.Cylinder)
		mPart(prefix .. "_ArchRim", Vector3.new(0.6, w + 0.85, w + 0.85), CFrame.new(wx, wy + h * 0.5, wz + 0.05) * CFrame.Angles(0, math.rad(90), 0), marbleWhite, Enum.Material.Marble, false, nil, Enum.PartType.Cylinder)
		mPart(prefix .. "_Sill", Vector3.new(w + 1.4, 0.55, 1.15), CFrame.new(wx, wy - h * 0.5 - 0.3, wz + 0.3), marbleWhite, Enum.Material.Marble, false)
		mPart(prefix .. "_MullionV", Vector3.new(0.24, h + w * 0.45, 0.55), CFrame.new(wx, wy + w * 0.15, wz + 0.28), palette.BrassAccent, Enum.Material.Metal, false)
		mPart(prefix .. "_MullionH", Vector3.new(w + 0.1, 0.24, 0.55), CFrame.new(wx, wy + 0.2, wz + 0.28), palette.BrassAccent, Enum.Material.Metal, false)
	end

	local function buildWingShell(
		prefix: string,
		innerX: number,
		outerX: number,
		zBack: number,
		zFront: number,
		floorColor: Color3,
		floorMat: Enum.Material,
		wallLowColor: Color3,
		wallLowMat: Enum.Material
	): ()
		local w = math.abs(outerX - innerX)
		local cx = (innerX + outerX) * 0.5
		local d = zFront - zBack
		local cz = (zBack + zFront) * 0.5
		local outerSign = if outerX > innerX then 1 else -1

		mPart(prefix .. "_Foundation", Vector3.new(w + 2.4, 1.16, d + 2.4), CFrame.new(cx - outerSign * 0.6, -0.02, cz), Color3.fromRGB(132, 122, 108), Enum.Material.Limestone, true)
		mPart(prefix .. "_Floor", Vector3.new(w + 2.2, 0.44, d + 1.2), CFrame.new(cx - outerSign * 0.7, 0.59, cz), floorColor, floorMat, true)
		mPart(prefix .. "_Ceiling", Vector3.new(w + 1.4, 1.2, d + 1.2), CFrame.new(cx, 21.2, cz), Color3.fromRGB(108, 70, 42), Enum.Material.WoodPlanks, true)
		mPart(prefix .. "_Roof", Vector3.new(w + 2.4, 1.6, d + 2.4), CFrame.new(cx, 22.6, cz), palette.RoofColor, Enum.Material.Slate, true)
		mPart(prefix .. "_RoofTrim", Vector3.new(w + 2.8, 0.80, d + 2.8), CFrame.new(cx, 23.7, cz), palette.BrassAccent, Enum.Material.Metal, false)

		-- Outer End Wall (tall airy 12.8-stud panoramic glass!)
		mPart(prefix .. "_WallOut_Low", Vector3.new(1.6, 5.2, d + 0.6), CFrame.new(outerX, 3.2, cz), wallLowColor, wallLowMat, true)
		mPart(prefix .. "_WallOut_Glass", Vector3.new(0.4, 12.8, math.max(8, d - 6.0)), CFrame.new(outerX, 12.2, cz), glassCol, Enum.Material.Glass, true, 0.52)
		mPart(prefix .. "_WallOut_Top", Vector3.new(1.6, 2.8, d + 0.6), CFrame.new(outerX, 19.8, cz), palette.WallPrimary, Enum.Material.SmoothPlastic, true)

		-- Front Wall (tall panoramic glass) & Rear Wall
		mPart(prefix .. "_WallF_Low", Vector3.new(w, 5.2, 1.6), CFrame.new(cx, 3.2, zFront), wallLowColor, wallLowMat, true)
		mPart(prefix .. "_WallF_Glass", Vector3.new(math.max(8, w - 6.0), 12.8, 0.4), CFrame.new(cx, 12.2, zFront), glassCol, Enum.Material.Glass, true, 0.52)
		mPart(prefix .. "_WallF_Top", Vector3.new(w, 2.8, 1.6), CFrame.new(cx, 19.8, zFront), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart(prefix .. "_WallB_Low", Vector3.new(w, 5.2, 1.6), CFrame.new(cx, 3.2, zBack), wallLowColor, wallLowMat, true)
		mPart(prefix .. "_WallB_Top", Vector3.new(w, 15.6, 1.6), CFrame.new(cx, 13.4, zBack), palette.WallPrimary, Enum.Material.SmoothPlastic, true)

		-- Tall Fluted Ivory Classical Columns + Golden Cornice Trim (matches HQ icon!)
		for _, pz in ipairs({ zBack, cz, zFront }) do
			mPart(prefix .. "_Col", Vector3.new(21.2, 2.3, 2.3), CFrame.new(outerX + outerSign * 0.2, 11.1, pz) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, true, nil, Enum.PartType.Cylinder)
			mPart(prefix .. "_ColCap", Vector3.new(2.9, 0.85, 2.9), CFrame.new(outerX + outerSign * 0.2, 21.2, pz), palette.BrassAccent, Enum.Material.Metal, false)
		end
		mPart(prefix .. "_ClassicalCorniceF", Vector3.new(math.max(12, w + 1.4), 0.9, 2.4), CFrame.new(cx, 21.8, zFront + 0.8), marbleWhite, Enum.Material.Marble, false)
	end

	-- =========================================================================
	-- ALL LEVELS (LV.1-15): CLASSICAL GRAND PALACE FRONT ENTRANCE, TRAVERTINE TERRACE PLINTH,
	-- CORINTHIAN COLUMNS, RAZOR-ALIGNED ROYAL RED CARPET & MANICURED BOXWOOD HEDGES
	-- =========================================================================
	-- Option A: Grounded Dark Cobblestone Plinth Skirt, Ivory Marble Coping Rim & Broad Limestone Step around PatioDeck!
	local terracePlinthStone = Color3.fromRGB(132, 122, 108)
	local terraceStepStone = Color3.fromRGB(206, 196, 178)
	if tier <= 4 then
		mPart("PalaceTerrace_PlinthSkirtF", Vector3.new(91.4, 0.90, 0.55), CFrame.new(0, -0.17, 35.15), terracePlinthStone, Enum.Material.Cobblestone, true)
		mPart("PalaceTerrace_PlinthCopingF", Vector3.new(91.8, 0.34, 0.72), CFrame.new(0, 0.45, 35.15), marbleWhite, Enum.Material.Marble, true)
		mPart("PalaceTerrace_StepF", Vector3.new(93.0, 0.44, 1.40), CFrame.new(0, -0.40, 35.95), terraceStepStone, Enum.Material.Limestone, true)
	else
		-- Split cleanly around Lv.5+ Grand Marble Entry Steps (X = -8.0..+8.0) so zero Z-fighting occurs at the red carpet!
		for _, tSide in ipairs({ -1, 1 }) do
			local tTag = if tSide < 0 then "L" else "R"
			mPart("PalaceTerrace_PlinthSkirtF" .. tTag, Vector3.new(37.6, 0.90, 0.55), CFrame.new(tSide * 26.9, -0.17, 35.15), terracePlinthStone, Enum.Material.Cobblestone, true)
			mPart("PalaceTerrace_PlinthCopingF" .. tTag, Vector3.new(37.8, 0.34, 0.72), CFrame.new(tSide * 27.0, 0.45, 35.15), marbleWhite, Enum.Material.Marble, true)
			mPart("PalaceTerrace_StepF" .. tTag, Vector3.new(38.4, 0.44, 1.40), CFrame.new(tSide * 27.3, -0.40, 35.95), terraceStepStone, Enum.Material.Limestone, true)
		end
	end
	-- Side Porch Plinth & Coping strictly along exposed front terrace flanks (Z = +18.0..+35.1 -> never enters East/West wings!)
	for _, tSide in ipairs({ -1, 1 }) do
		local tTag = if tSide < 0 then "L" else "R"
		mPart("PalaceTerrace_PlinthSkirt" .. tTag, Vector3.new(0.55, 0.90, 17.2), CFrame.new(tSide * 45.15, -0.17, 26.55), terracePlinthStone, Enum.Material.Cobblestone, true)
		mPart("PalaceTerrace_PlinthCoping" .. tTag, Vector3.new(0.72, 0.34, 17.4), CFrame.new(tSide * 45.15, 0.45, 26.55), marbleWhite, Enum.Material.Marble, true)
	end

	-- Grounded 4-Leg Supports, Stretcher Rails & Plush Seat Cushions for all 4 Front Bistro Patio Chairs (fixes floating legless L-chairs!)
	local patioChairWood = Color3.fromRGB(76, 46, 28)
	for cIdx, chairX in ipairs({ -40.80, -34.20, 34.20, 40.80 }) do
		local cTag = "PatioChair_" .. tostring(cIdx)
		mPart(cTag .. "_Cushion", Vector3.new(1.80, 0.14, 1.80), CFrame.new(chairX, 2.64, 28.00), velvetRed, Enum.Material.Fabric, false)
		for lIdx, lOff in ipairs({
			Vector3.new(-0.82, 1.42, -0.82),
			Vector3.new(0.82, 1.42, -0.82),
			Vector3.new(-0.82, 1.42, 0.82),
			Vector3.new(0.82, 1.42, 0.82),
		}) do
			mPart(cTag .. "_Leg" .. tostring(lIdx), Vector3.new(0.22, 1.62, 0.22), CFrame.new(chairX + lOff.X, lOff.Y, 28.00 + lOff.Z), patioChairWood, Enum.Material.Wood, false)
		end
		mPart(cTag .. "_RailN", Vector3.new(1.66, 0.14, 0.14), CFrame.new(chairX, 1.05, 27.18), patioChairWood, Enum.Material.Wood, false)
		mPart(cTag .. "_RailS", Vector3.new(1.66, 0.14, 0.14), CFrame.new(chairX, 1.05, 28.82), patioChairWood, Enum.Material.Wood, false)
	end

	-- Flush marble entrance threshold & continuous royal burgundy carpet aligned dead-center on X=0.0 from Doorway to Patio Edge (Z=16.2..34.8)!
	mPart("GrandDoor_Threshold", Vector3.new(26.4, 0.22, 6.0), CFrame.new(0, 0.66, 19.2), marbleWhite, Enum.Material.Marble, false)
	mPart("Classic_CarpetUnderlay", Vector3.new(12.6, 0.16, 18.6), CFrame.new(0, 0.68, 25.5), marbleWhite, Enum.Material.Marble, false)
	mPart("Classic_RedCarpet", Vector3.new(11.4, 0.12, 18.6), CFrame.new(0, 0.81, 25.5), velvetRed, Enum.Material.Fabric, false)
	mPart("Classic_CarpetTrimL", Vector3.new(0.42, 0.14, 18.6), CFrame.new(-5.7, 0.82, 25.5), palette.BrassAccent, Enum.Material.Metal, false)
	mPart("Classic_CarpetTrimR", Vector3.new(0.42, 0.14, 18.6), CFrame.new(5.7, 0.82, 25.5), palette.BrassAccent, Enum.Material.Metal, false)

	-- 4 Classical Fluted Ivory Corinthian Columns framing the Grand Entrance (±13.0) & Outer Corners (±36.5) — ZERO columns piercing windows/awnings!
	for _, cx in ipairs({ -36.5, -13.0, 13.0, 36.5 }) do
		local isDoorCol = (math.abs(cx) < 14.0)
		local colZ = if isDoorCol then 19.2 else 18.6
		mPart("Classic_ColBase", Vector3.new(3.2, 1.5, 3.2), CFrame.new(cx, 1.35, colZ), marbleWhite, Enum.Material.Marble, false)
		mPart("Classic_ColShaft", Vector3.new(19.0, 2.35, 2.35), CFrame.new(cx, 11.4, colZ) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, isDoorCol, nil, Enum.PartType.Cylinder)
		mPart("Classic_ColCap", Vector3.new(3.3, 0.9, 3.3), CFrame.new(cx, 20.9, colZ), palette.BrassAccent, Enum.Material.Metal, false)
	end
	for _, dx in ipairs({ -13.0, 13.0 }) do
		local lantern = mPart("GrandDoor_Lantern", Vector3.new(1.2, 2.2, 1.2), CFrame.new(dx, 14.5, 20.8), warmWinGlow, Enum.Material.Neon, false, 0.12)
		addWarmLight(lantern, 28, 1.3)
		-- Swung-open decorative glass & brass double-door leaves neatly tucked alongside the wide 24-stud opening!
		local leafSign = if dx < 0 then 1 else -1
		mPart("GrandDoor_OpenLeaf", Vector3.new(0.45, 17.0, 5.2), CFrame.new(dx + leafSign * 1.4, 9.2, 15.2), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("GrandDoor_OpenGlass", Vector3.new(0.22, 14.6, 4.0), CFrame.new(dx + leafSign * 1.4, 9.2, 15.2), warmWinGlow, Enum.Material.Glass, false, 0.45)
	end

	-- Classical Entablature Header & Golden Pediment Trim above Entrance
	mPart("GrandDoor_Header", Vector3.new(78.6, 2.2, 2.6), CFrame.new(0, 20.2, 18.4), marbleWhite, Enum.Material.Marble, true)
	mPart("GrandDoor_BrassArch", Vector3.new(79.4, 0.65, 3.0), CFrame.new(0, 21.5, 18.4), palette.BrassAccent, Enum.Material.Metal, false)
	-- Manicured Boxwood Hedge Planters centered dead-on under Left & Right Front Windows (±25.8, tucked snug at Z=19.8 -> clear of ServeCounter & UpgradePad!)
	for _, hx in ipairs({ -25.8, 25.8 }) do
		mPart("Classic_Planter", Vector3.new(16.4, 1.8, 1.8), CFrame.new(hx, 1.5, 19.8), marbleWhite, Enum.Material.Marble, false)
		mPart("Classic_PlanterRim", Vector3.new(16.8, 0.24, 2.0), CFrame.new(hx, 2.45, 19.8), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("Classic_Hedge", Vector3.new(15.6, 2.1, 1.5), CFrame.new(hx, 3.4, 19.8), hedgeCol, Enum.Material.Grass, false)
	end
	-- Front upper frieze beam tucked cleanly beneath GrandDoor_Header (Y = 18.6, ZERO overlap with Y=20.2 Header!)
	mPart("FrontWall_TopBeamL", Vector3.new(24.0, 1.4, 1.6), CFrame.new(-25.8, 18.4, 18.0), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
	mPart("FrontWall_TopBeamR", Vector3.new(24.0, 1.4, 1.6), CFrame.new(25.8, 18.4, 18.0), palette.WallPrimary, Enum.Material.SmoothPlastic, true)

	-- =========================================================================
	-- FLOOR 1 LIVING INTERIOR (ALL LEVELS): PROMENADE RUNNER, GRAND CHANDELIERS,
	-- MAÎTRE D' HOST PODIUM, UNIFIED ENCLOSED KITCHEN & ARTISAN BAKERY ROOM!
	-- =========================================================================
	-- Continuous royal burgundy & gold interior promenade carpet centered dead-on X=0.0 (5.4W -> cleanly clear of East Kitchen Wall at X=-4.0!)
	addAreaRug("Floor1_PromenadeRunner", 0.0, 0.80, -6.6, 5.4, 45.6, velvetRed)
	-- Warm woven cream/taupe dining area rug framing the 3 starter east dining tables (contrasts crisply with burgundy runner!)
	addAreaRug("Floor1_EastDiningRug", 18.0, 0.80, -8.0, 10.6, 35.0, Color3.fromRGB(184, 162, 134), Color3.fromRGB(132, 98, 58))
	-- Twin Floor-1 Grand Chandeliers (centered dead-on X=0.0 symmetry axis, 24/7 warm glow!)
	addInteriorChandelier("Floor1_MainChand", 0.0, 20.8, -5.0, 3.6, 3.6)
	addInteriorChandelier("Floor1_FoyerChand", 0.0, 20.8, 10.0, 2.8, 3.2)
	-- Potted Mediterranean Olive Trees & Warm Interior Wall Sconces flanking the Grand Entrance
	addIndoorTree("Floor1_EntryTreeL", -15.2, 0.80, 15.2, 1.0)
	addIndoorTree("Floor1_EntryTreeR", 15.2, 0.80, 15.2, 1.0)
	addInteriorSconce("Floor1_FrontSconceL", -36.0, 11.4, 16.5, "Z-", true)
	addInteriorSconce("Floor1_FrontSconceR", 36.0, 11.4, 16.5, "Z-", true)

	-- Maître d' Host Podium & Glowing Reservation Stand at (+8.2, 0.80, +11.6) — clear of doors, register, carpet & tables!
	mPart("HostPodium_Base", Vector3.new(2.6, 0.25, 2.0), CFrame.new(8.2, 0.92, 11.6), palette.BrassAccent, Enum.Material.Metal, false)
	mPart("HostPodium_Body", Vector3.new(2.3, 3.2, 1.7), CFrame.new(8.2, 2.65, 11.6), Color3.fromRGB(72, 44, 28), Enum.Material.Wood, true)
	mPart("HostPodium_Top", Vector3.new(2.7, 0.22, 2.1), CFrame.new(8.2, 4.35, 11.6) * CFrame.Angles(math.rad(14), 0, 0), palette.BrassAccent, Enum.Material.Metal, false)
	mPart("HostPodium_Book", Vector3.new(1.5, 0.14, 1.15), CFrame.new(8.2, 4.52, 11.6) * CFrame.Angles(math.rad(14), 0, 0), velvetRed, Enum.Material.Fabric, false)
	local podLamp = mPart("HostPodium_Lamp", Vector3.new(0.85, 0.26, 0.34), CFrame.new(8.2, 4.95, 11.0), Color3.fromRGB(255, 224, 148), Enum.Material.Neon, false)
	if podLamp then podLamp:SetAttribute("KeepAlwaysOn", true) end

	-- -------------------------------------------------------------------------
	-- UNIFIED ENCLOSED KITCHEN & ARTISAN BAKERY ROOM (ALL LEVELS Lv.1-15!)
	-- Pushed back to Z = -30.5..-13.2, X = -37.2..-4.0 so the front dining hall
	-- opens up spaciously while keeping Hot Kitchen & Bakery in ONE connected room!
	-- -------------------------------------------------------------------------
	local walnutWood = Color3.fromRGB(74, 46, 28)
	local subwayTile = Color3.fromRGB(238, 236, 230)
	local ovenBrick = Color3.fromRGB(154, 72, 50)
	local hearthTerracotta = Color3.fromRGB(132, 76, 56)
	local quarrySlate = Color3.fromRGB(68, 72, 78)
	local mapleTop = Color3.fromRGB(196, 152, 102)
	local pastryGold = Color3.fromRGB(214, 154, 76)

	-- 1. Unified Room Flooring: Warm Terracotta Bakery Hearth (-36.8..-24.5) + Commercial Quarry Kitchen Tile (-24.5..-4.2) + Brass Transition Inlay!
	mPart("KitchenRoom_BakeryFloor", Vector3.new(12.3, 0.04, 16.6), CFrame.new(-30.65, 0.82, -21.7), hearthTerracotta, Enum.Material.Brick, false)
	mPart("KitchenRoom_HotLineFloor", Vector3.new(20.3, 0.04, 16.6), CFrame.new(-14.35, 0.82, -21.7), quarrySlate, Enum.Material.Slate, false)
	mPart("KitchenRoom_BrassDivider", Vector3.new(0.24, 0.06, 16.4), CFrame.new(-24.5, 0.835, -21.7), palette.BrassAccent, Enum.Material.Metal, false)
	mPart("KitchenRoom_ChefMat1", Vector3.new(9.6, 0.06, 2.2), CFrame.new(-18.8, 0.84, -16.6), Color3.fromRGB(32, 34, 38), Enum.Material.Rubber, false)
	mPart("KitchenRoom_ChefMat2", Vector3.new(7.4, 0.06, 2.2), CFrame.new(-9.5, 0.84, -16.6), Color3.fromRGB(32, 34, 38), Enum.Material.Rubber, false)

	-- 2. Enclosing Partition Walls (South Wall Z=-13.2 + East Wall X=-4.0) matching Classical Sandstone / Walnut / Brass Palace style!
	for _, px in ipairs({ -36.8, -20.2, -8.2, -4.0 }) do
		mPart("KitchenRoom_SPillar", Vector3.new(1.0, 20.0, 1.15), CFrame.new(px, 10.8, -13.2), walnutWood, Enum.Material.Wood, true)
		mPart("KitchenRoom_SPillarBase", Vector3.new(1.25, 0.65, 1.35), CFrame.new(px, 1.12, -13.2), marbleWhite, Enum.Material.Marble, false)
		mPart("KitchenRoom_SPillarCap", Vector3.new(1.25, 0.45, 1.35), CFrame.new(px, 20.55, -13.2), palette.BrassAccent, Enum.Material.Metal, false)
	end
	-- South Wall: Artisan Bakery Pastry & Bread Display Showcase Window (X = -36.4..-20.6, Z = -13.2)
	mPart("BakeryWin_Wainscot", Vector3.new(15.6, 3.2, 0.90), CFrame.new(-28.5, 2.40, -13.2), stoneWainscot, Enum.Material.Brick, true)
	mPart("BakeryWin_Sill", Vector3.new(16.0, 0.28, 1.35), CFrame.new(-28.5, 4.06, -13.2), marbleWhite, Enum.Material.Marble, true)
	mPart("BakeryWin_Glass", Vector3.new(15.6, 5.2, 0.16), CFrame.new(-28.5, 6.80, -13.2), glassCol, Enum.Material.Glass, true, 0.62)
	for _, mx in ipairs({ -32.4, -28.5, -24.6 }) do
		mPart("BakeryWin_Mullion", Vector3.new(0.20, 5.2, 0.34), CFrame.new(mx, 6.80, -13.2), palette.BrassAccent, Enum.Material.Metal, false)
	end
	mPart("BakeryWin_UpperWall", Vector3.new(15.8, 11.4, 0.85), CFrame.new(-28.5, 15.10, -13.2), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
	mPart("BakeryWin_BrassTrim", Vector3.new(16.0, 0.24, 1.15), CFrame.new(-28.5, 9.45, -13.2), palette.BrassAccent, Enum.Material.Metal, false)
	-- Interior Bakery Display Shelf & Warm-Lit Golden Sourdough Loaves, Croissants & Rustic Pizza visible from the Dining Hall!
	mPart("BakeryDisplay_Shelf", Vector3.new(14.8, 0.22, 1.45), CFrame.new(-28.5, 4.22, -13.85), marbleWhite, Enum.Material.Marble, false)
	local bakLight = mPart("BakeryDisplay_Glow", Vector3.new(14.2, 0.14, 0.22), CFrame.new(-28.5, 9.15, -13.75), Color3.fromRGB(255, 218, 134), Enum.Material.Neon, false)
	if bakLight then
		bakLight:SetAttribute("KeepAlwaysOn", true)
		addWarmLight(bakLight, 20, 0.72, Color3.fromRGB(255, 208, 126), true)
	end
	for _, lx in ipairs({ -34.2, -31.8, -29.4 }) do
		mPart("BakeryDisplay_Tray", Vector3.new(1.85, 0.10, 1.15), CFrame.new(lx, 4.38, -13.85), walnutWood, Enum.Material.Wood, false)
		mPart("BakeryDisplay_Boule", Vector3.new(1.35, 0.62, 1.00), CFrame.new(lx, 4.68, -13.85), pastryGold, Enum.Material.Fabric, false, nil, Enum.PartType.Ball)
	end
	for _, cx in ipairs({ -26.8, -25.4, -24.0 }) do
		mPart("BakeryDisplay_Croissant", Vector3.new(0.88, 0.38, 0.56), CFrame.new(cx, 4.52, -13.85) * CFrame.Angles(0, math.rad(22), 0), Color3.fromRGB(224, 162, 74), Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Ball)
	end
	mPart("BakeryDisplay_PizzaBoard", Vector3.new(0.10, 1.35, 1.35), CFrame.new(-22.0, 4.38, -13.85) * CFrame.Angles(0, 0, math.rad(90)), walnutWood, Enum.Material.Wood, false, nil, Enum.PartType.Cylinder)
	mPart("BakeryDisplay_PizzaPie", Vector3.new(0.14, 1.18, 1.18), CFrame.new(-22.0, 4.48, -13.85) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(228, 174, 88), Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
	mPart("BakeryDisplay_PizzaSauce", Vector3.new(0.08, 0.94, 0.94), CFrame.new(-22.0, 4.56, -13.85) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(196, 56, 38), Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
	addRotatedSign("BakeryWin_Sign", CFrame.new(-28.5, 11.5, -12.70), 11.4, 2.0, "ARTISAN BAKERY", "WOOD-FIRED PIZZA & FRESH BREAD")

	-- South Wall: Open Chef's Pass-Through Serving Window & Marble Counter (-14.2, -13.2) — waiter pickup sits cleanly at (-14.2, -11.2)!
	mPart("KitchenPass_Body", Vector3.new(11.0, 3.0, 2.0), CFrame.new(-14.2, 2.30, -13.2), walnutWood, Enum.Material.Wood, true)
	mPart("KitchenPass_Trim", Vector3.new(11.2, 0.18, 2.12), CFrame.new(-14.2, 1.02, -13.2), palette.BrassAccent, Enum.Material.Metal, false)
	local passKick = mPart("KitchenPass_ToeGlow", Vector3.new(10.6, 0.14, 0.14), CFrame.new(-14.2, 0.90, -12.14), Color3.fromRGB(255, 214, 134), Enum.Material.Neon, false)
	if passKick then passKick:SetAttribute("KeepAlwaysOn", true) end
	mPart("KitchenPass_Top", Vector3.new(11.2, 0.28, 2.35), CFrame.new(-14.2, 3.94, -13.2), marbleWhite, Enum.Material.Marble, true)
	mPart("KitchenPass_SneezeGuard", Vector3.new(10.8, 1.15, 0.12), CFrame.new(-14.2, 4.65, -12.12), glassCol, Enum.Material.Glass, false, 0.56)
	for _, px in ipairs({ -18.8, -9.6 }) do
		mPart("KitchenPass_Post", Vector3.new(0.22, 2.2, 0.22), CFrame.new(px, 5.15, -13.2), palette.BrassAccent, Enum.Material.Metal, false)
	end
	mPart("KitchenPass_HeatBar", Vector3.new(9.8, 0.30, 0.68), CFrame.new(-14.2, 6.25, -13.2), palette.BrassAccent, Enum.Material.Metal, false)
	mPart("KitchenPass_TicketRail", Vector3.new(8.6, 0.14, 0.12), CFrame.new(-14.2, 6.42, -13.56), brushedSteel, Enum.Material.Metal, false)
	for idx, bx in ipairs({ -17.0, -14.2, -11.4 }) do
		local hBulb = mPart("KitchenPass_HeatGlow", Vector3.new(1.6, 0.14, 0.36), CFrame.new(bx, 6.06, -13.2), Color3.fromRGB(255, 198, 114), Enum.Material.Neon, false)
		if hBulb then hBulb:SetAttribute("KeepAlwaysOn", true) end
		mPart("KitchenPass_Dish", Vector3.new(0.10, 1.25, 1.25), CFrame.new(bx, 4.13, -13.2) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(246, 244, 238), Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
		local entreeCol = if idx == 1 then Color3.fromRGB(168, 72, 44) elseif idx == 2 then Color3.fromRGB(224, 174, 72) else Color3.fromRGB(76, 148, 72)
		mPart("KitchenPass_Entree", Vector3.new(0.26, 0.72, 0.72), CFrame.new(bx, 4.24, -13.2) * CFrame.Angles(0, 0, math.rad(90)), entreeCol, Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
		mPart("KitchenPass_Ticket", Vector3.new(0.45, 0.65, 0.04), CFrame.new(bx + 0.5, 6.05, -13.56), Color3.fromRGB(248, 246, 236), Enum.Material.SmoothPlastic, false)
	end
	mPart("KitchenPass_Bell", Vector3.new(0.28, 0.42, 0.42), CFrame.new(-9.5, 4.22, -12.6) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
	mPart("KitchenPass_UpperWall", Vector3.new(11.6, 10.4, 0.85), CFrame.new(-14.2, 15.60, -13.2), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
	mPart("KitchenPass_BrassHeader", Vector3.new(11.8, 0.26, 1.15), CFrame.new(-14.2, 10.45, -13.2), palette.BrassAccent, Enum.Material.Metal, false)
	addRotatedSign("KitchenPass_Sign", CFrame.new(-14.2, 12.2, -12.70), 9.6, 2.0, "CHEF'S PASS", "HOT KITCHEN  •  ORDER PICKUP")

	-- South-East Corner Wall Segment (-8.2..-4.0, Z = -13.2) with warm dining-side sconce
	mPart("KitchenRoom_SELow", Vector3.new(3.6, 3.2, 0.85), CFrame.new(-6.1, 2.40, -13.2), stoneWainscot, Enum.Material.Brick, true)
	mPart("KitchenRoom_SEUp", Vector3.new(3.6, 16.8, 0.85), CFrame.new(-6.1, 12.40, -13.2), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
	addInteriorSconce("KitchenRoom_SESconce", -6.1, 10.4, -12.65, "Z+", false)

	-- East Kitchen Wall (X = -4.0, Z = -30.5..-13.2): Swinging Stainless Double Service Doors (-18.8..-13.6) + Solid Rear Subway-Tile Wall (-30.5..-19.0)!
	mPart("KitchenEast_DoorJambN", Vector3.new(1.0, 20.0, 0.85), CFrame.new(-4.0, 10.8, -19.0), walnutWood, Enum.Material.Wood, true)
	mPart("KitchenEast_DoorTransom", Vector3.new(0.85, 10.8, 5.4), CFrame.new(-4.0, 15.4, -16.1), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
	mPart("KitchenEast_DoorTrim", Vector3.new(1.10, 0.28, 5.6), CFrame.new(-4.0, 10.0, -16.1), palette.BrassAccent, Enum.Material.Metal, false)
	-- Twin Swinging Stainless Steel Kitchen Doors propped cleanly open (±62°, CanCollide=false) so Chefs/Waiters/Players glide straight through with zero visual blocking!
	local swingSpecs = {
		{ name = "KitchenDoor_S", hingeZ = -13.7, dir = -1, yaw = math.rad(-62) },
		{ name = "KitchenDoor_N", hingeZ = -18.5, dir = 1, yaw = math.rad(62) },
	}
	for _, ds in ipairs(swingSpecs) do
		local dCF = CFrame.new(-4.0, 5.25, ds.hingeZ) * CFrame.Angles(0, ds.yaw, 0) * CFrame.new(0, 0, ds.dir * 1.15)
		mPart(ds.name .. "_Leaf", Vector3.new(0.24, 8.9, 2.25), dCF, brushedSteel, Enum.Material.Metal, false)
		mPart(ds.name .. "_Kick", Vector3.new(0.28, 1.8, 2.15), dCF * CFrame.new(0, -3.55, 0), palette.BrassAccent, Enum.Material.Metal, false)
		mPart(ds.name .. "_Push", Vector3.new(0.32, 0.24, 1.45), dCF * CFrame.new(0, -0.2, 0), palette.BrassAccent, Enum.Material.Metal, false)
		mPart(ds.name .. "_PortholeRim", Vector3.new(0.30, 1.30, 1.30), dCF * CFrame.new(0, 1.85, 0), darkSteel, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		mPart(ds.name .. "_PortholeGlass", Vector3.new(0.34, 1.00, 1.00), dCF * CFrame.new(0, 1.85, 0), glassCol, Enum.Material.Glass, false, 0.45, Enum.PartType.Cylinder)
	end
	addRotatedSign("KitchenEast_DoorSign", CFrame.new(-3.36, 11.6, -16.1) * CFrame.Angles(0, math.rad(90), 0), 5.0, 1.65, "KITCHEN", "STAFF IN / OUT")
	-- Solid Rear East Wall (-30.5..-19.2) with Brick/Sandstone dining exterior & White Subway-Tile kitchen interior!
	mPart("KitchenEast_RearLow", Vector3.new(0.85, 5.4, 11.2), CFrame.new(-4.0, 3.5, -24.8), stoneWainscot, Enum.Material.Brick, true)
	mPart("KitchenEast_RearUp", Vector3.new(0.85, 14.6, 11.2), CFrame.new(-4.0, 13.5, -24.8), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
	mPart("KitchenEast_SubwayTile", Vector3.new(0.16, 8.8, 10.6), CFrame.new(-4.50, 5.2, -24.7), subwayTile, Enum.Material.CeramicTiles, false)
	mPart("KitchenEast_TileRail", Vector3.new(0.22, 0.20, 10.8), CFrame.new(-4.50, 9.65, -24.7), palette.BrassAccent, Enum.Material.Metal, false)

	-- Continuous Interior White Subway-Tile Backsplash across North Wall of BOTH Bakery & Hot Kitchen (clear of RearArch_PillarL at Z=-29.4!)
	mPart("KitchenNorth_SubwayTile", Vector3.new(32.2, 8.8, 0.18), CFrame.new(-20.65, 5.2, -29.30), subwayTile, Enum.Material.CeramicTiles, false)
	mPart("KitchenNorth_TileRail", Vector3.new(32.4, 0.22, 0.24), CFrame.new(-20.65, 9.65, -29.27), palette.BrassAccent, Enum.Material.Metal, false)
	-- Brushed Brass Pot-Hook Mounting Rail behind the 4 hanging copper skillets!
	mPart("KitchenNorth_PanRail", Vector3.new(10.6, 0.16, 0.22), CFrame.new(-16.2, 10.12, -28.90), palette.BrassAccent, Enum.Material.Metal, false)
	for px = -20.2, -12.2, 2.65 do
		mPart("KitchenNorth_PanHook", Vector3.new(0.10, 0.42, 0.12), CFrame.new(px, 9.95, -28.76), darkSteel, Enum.Material.Metal, false)
	end

	-- 3. ARTISAN BAKERY ZONE INTERIOR (West Half of Room: X = -36.8..-24.5)
	-- Domed Brick Wood-Fired Pizza & Bread Oven at (-33.8, 0.80, -25.8) facing East (+X) — clear of Baker1 at (-30.0, -25.8)!
	local ovX, ovZ = -33.8, -25.8
	mPart("BakeryOven_BaseL", Vector3.new(5.2, 3.1, 1.4), CFrame.new(ovX, 2.35, ovZ - 2.3), ovenBrick, Enum.Material.Brick, true)
	mPart("BakeryOven_BaseR", Vector3.new(5.2, 3.1, 1.4), CFrame.new(ovX, 2.35, ovZ + 2.3), ovenBrick, Enum.Material.Brick, true)
	mPart("BakeryOven_BaseBack", Vector3.new(1.8, 3.1, 3.4), CFrame.new(ovX - 1.7, 2.35, ovZ), ovenBrick, Enum.Material.Brick, true)
	-- Stacked Oak Firewood Logs tucked inside the open under-hearth wood niche!
	for logRow = 0, 1 do
		for _, lzOff in ipairs({ -0.95, 0.0, 0.95 }) do
			mPart("BakeryOven_Log", Vector3.new(2.2, 0.52, 0.52), CFrame.new(ovX + 0.45, 1.18 + logRow * 0.54, ovZ + lzOff), Color3.fromRGB(92, 58, 34), Enum.Material.Wood, false, nil, Enum.PartType.Cylinder)
		end
	end
	-- Thick Marble Hearth Landing Ledge + Sculpted Brick Oven Bell & Dome Crown
	mPart("BakeryOven_HearthSlab", Vector3.new(6.0, 0.36, 6.2), CFrame.new(ovX + 0.35, 4.02, ovZ), marbleWhite, Enum.Material.Marble, true)
	mPart("BakeryOven_ChamberBack", Vector3.new(2.4, 3.6, 5.4), CFrame.new(ovX - 1.35, 5.95, ovZ), ovenBrick, Enum.Material.Brick, true)
	mPart("BakeryOven_ChamberN", Vector3.new(3.2, 3.6, 1.35), CFrame.new(ovX + 0.85, 5.95, ovZ - 2.02), ovenBrick, Enum.Material.Brick, true)
	mPart("BakeryOven_ChamberS", Vector3.new(3.2, 3.6, 1.35), CFrame.new(ovX + 0.85, 5.95, ovZ + 2.02), ovenBrick, Enum.Material.Brick, true)
	mPart("BakeryOven_ChamberTop", Vector3.new(5.2, 1.0, 5.4), CFrame.new(ovX, 7.65, ovZ), ovenBrick, Enum.Material.Brick, true)
	mPart("BakeryOven_Dome", Vector3.new(5.0, 3.6, 5.2), CFrame.new(ovX - 0.15, 8.65, ovZ), ovenBrick, Enum.Material.Brick, false, nil, Enum.PartType.Ball)
	mPart("BakeryOven_Chimney", Vector3.new(2.0, 11.4, 2.0), CFrame.new(ovX - 0.35, 15.1, ovZ), Color3.fromRGB(134, 62, 44), Enum.Material.Brick, false)
	mPart("BakeryOven_ChimneyBand", Vector3.new(2.25, 0.34, 2.25), CFrame.new(ovX - 0.35, 10.6, ovZ), palette.BrassAccent, Enum.Material.Metal, false)
	-- Open U-shaped Cast-Iron Mouth Frame showing blazing Neon Orange Fire, Embers, Charred Logs & Baking Pizza!
	mPart("BakeryOven_MouthL", Vector3.new(0.42, 2.55, 0.36), CFrame.new(ovX + 2.52, 5.45, ovZ - 1.32), darkSteel, Enum.Material.Metal, false)
	mPart("BakeryOven_MouthR", Vector3.new(0.42, 2.55, 0.36), CFrame.new(ovX + 2.52, 5.45, ovZ + 1.32), darkSteel, Enum.Material.Metal, false)
	mPart("BakeryOven_MouthArch", Vector3.new(0.46, 0.45, 3.05), CFrame.new(ovX + 2.52, 6.72, ovZ), darkSteel, Enum.Material.Metal, false)
	local ovenFire = mPart("BakeryOven_FireCore", Vector3.new(1.55, 1.45, 2.25), CFrame.new(ovX + 0.55, 5.05, ovZ), Color3.fromRGB(255, 128, 36), Enum.Material.Neon, false)
	if ovenFire then
		ovenFire:SetAttribute("KeepAlwaysOn", true)
		addWarmLight(ovenFire, 26, 1.15, Color3.fromRGB(255, 148, 62), true)
	end
	local ovenEmber = mPart("BakeryOven_EmberGlow", Vector3.new(2.1, 0.32, 2.35), CFrame.new(ovX + 1.05, 4.35, ovZ), Color3.fromRGB(255, 184, 66), Enum.Material.Neon, false)
	if ovenEmber then ovenEmber:SetAttribute("KeepAlwaysOn", true) end
	mPart("BakeryOven_CharLog", Vector3.new(0.38, 1.85, 0.38), CFrame.new(ovX + 0.95, 4.55, ovZ) * CFrame.Angles(math.rad(90), 0, math.rad(14)), Color3.fromRGB(42, 26, 18), Enum.Material.Wood, false, nil, Enum.PartType.Cylinder)
	mPart("BakeryOven_BakingPizza", Vector3.new(0.14, 1.15, 1.15), CFrame.new(ovX + 2.05, 4.28, ovZ + 0.2) * CFrame.Angles(0, 0, math.rad(90)), pastryGold, Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)
	-- Wooden Pizza Peel leaning beside the brick oven
	mPart("BakeryOven_PeelBlade", Vector3.new(0.10, 1.25, 1.15), CFrame.new(ovX + 2.85, 1.55, ovZ + 3.25) * CFrame.Angles(0, math.rad(-18), math.rad(10)), mapleTop, Enum.Material.Wood, false)
	mPart("BakeryOven_PeelHandle", Vector3.new(0.14, 4.2, 0.14), CFrame.new(ovX + 2.52, 3.65, ovZ + 3.25) * CFrame.Angles(0, 0, math.rad(10)), mapleTop, Enum.Material.Wood, false)

	-- Maple Butcher-Block Dough & Pastry Island (-29.2, 0.80, -18.5) + Overhead Hanging Copper Pot Rack!
	local islX, islZ = -29.2, -18.5
	mPart("BakeryIsland_Base", Vector3.new(6.4, 2.8, 2.9), CFrame.new(islX, 2.20, islZ), darkSteel, Enum.Material.Metal, true)
	mPart("BakeryIsland_Trim", Vector3.new(6.55, 0.16, 3.02), CFrame.new(islX, 1.10, islZ), palette.BrassAccent, Enum.Material.Metal, false)
	mPart("BakeryIsland_MapleTop", Vector3.new(6.8, 0.32, 3.3), CFrame.new(islX, 3.76, islZ), mapleTop, Enum.Material.Wood, true)
	mPart("BakeryIsland_FlourPatch", Vector3.new(2.2, 0.04, 1.6), CFrame.new(islX - 1.1, 3.94, islZ), Color3.fromRGB(244, 240, 232), Enum.Material.Sand, false)
	mPart("BakeryIsland_DoughBall", Vector3.new(0.95, 0.52, 0.85), CFrame.new(islX - 1.2, 4.16, islZ - 0.1), Color3.fromRGB(242, 224, 186), Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Ball)
	mPart("BakeryIsland_RollingPin", Vector3.new(1.45, 0.24, 0.24), CFrame.new(islX - 0.1, 4.06, islZ + 0.55) * CFrame.Angles(0, math.rad(28), 0), Color3.fromRGB(162, 114, 68), Enum.Material.Wood, false, nil, Enum.PartType.Cylinder)
	mPart("BakeryIsland_MixBowl", Vector3.new(0.55, 1.15, 1.15), CFrame.new(islX + 1.4, 4.22, islZ - 0.2) * CFrame.Angles(0, 0, math.rad(90)), brushedSteel, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
	mPart("BakeryIsland_FreshLoaf", Vector3.new(1.35, 0.58, 0.88), CFrame.new(islX + 2.55, 4.20, islZ + 0.35), pastryGold, Enum.Material.Fabric, false, nil, Enum.PartType.Ball)
	-- Hanging Copper Pot & Utensil Rack suspended cleanly above the Bakery Island
	mPart("BakeryPotRack_Bar", Vector3.new(6.4, 0.24, 1.85), CFrame.new(islX, 11.4, islZ), copper, Enum.Material.Metal, false)
	for _, cx in ipairs({ islX - 2.6, islX + 2.6 }) do
		mPart("BakeryPotRack_Chain", Vector3.new(0.14, 9.4, 0.14), CFrame.new(cx, 16.1, islZ), darkSteel, Enum.Material.Metal, false)
	end
	for _, px in ipairs({ islX - 2.0, islX, islX + 2.0 }) do
		mPart("BakeryPotRack_Pan", Vector3.new(0.38, 1.25, 1.25), CFrame.new(px, 10.55, islZ) * CFrame.Angles(0, 0, math.rad(90)), copper, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
	end

	-- 4. HOT KITCHEN LINE INTERIOR (East Half of Room: X = -24.5..-4.4)
	-- Sculpted Canopy Hood Crown capping Range #1 (-24.2..-13.4; DualStoveExpansion adds matching Hood2 crown seamlessly from -13.4..-5.2!)
	local hoodCrownCol = if tier >= 6 then copper else darkSteel
	mPart("KitchenHood_CrownBeam", Vector3.new(10.8, 0.30, 6.6), CFrame.new(-18.8, 17.85, -20.8), palette.BrassAccent, Enum.Material.Metal, false)
	mWedge("KitchenHood_SlopeF", Vector3.new(10.6, 1.8, 1.4), CFrame.new(-18.8, 18.85, -18.2) * CFrame.Angles(0, math.pi, 0), hoodCrownCol, Enum.Material.Metal, false)
	mWedge("KitchenHood_SlopeB", Vector3.new(10.6, 1.8, 1.4), CFrame.new(-18.8, 18.85, -23.4), hoodCrownCol, Enum.Material.Metal, false)
	mPart("KitchenHood_Plenum", Vector3.new(10.6, 2.2, 3.8), CFrame.new(-18.8, 19.65, -20.8), hoodCrownCol, Enum.Material.Metal, false)
	for _, sx in ipairs({ -23.8, -18.8, -13.8 }) do
		mPart("KitchenHood_BrassStrap", Vector3.new(0.22, 2.2, 6.68), CFrame.new(sx, 16.75, -20.8), palette.BrassAccent, Enum.Material.Metal, false)
	end

	-- Back Prep Counter Upgrades (-16.2, -27.8): Stainless Top, Recessed Prep Sink & Gooseneck Faucet, Chopping Board, Knife Strip & Spice Jars!
	mPart("KitchenPrep_SteelTop", Vector3.new(11.3, 0.22, 2.8), CFrame.new(-16.2, 3.82, -27.8), brushedSteel, Enum.Material.Metal, false)
	mPart("KitchenPrep_SinkBasin", Vector3.new(3.2, 0.14, 1.9), CFrame.new(-18.8, 3.92, -27.7), Color3.fromRGB(118, 126, 136), Enum.Material.Metal, false)
	mPart("KitchenPrep_FaucetStem", Vector3.new(0.18, 1.35, 0.18), CFrame.new(-18.8, 4.58, -28.65), brushedSteel, Enum.Material.Metal, false)
	mPart("KitchenPrep_FaucetSpout", Vector3.new(0.16, 0.16, 0.95), CFrame.new(-18.8, 5.20, -28.22), brushedSteel, Enum.Material.Metal, false)
	mPart("KitchenPrep_Board", Vector3.new(2.8, 0.18, 1.75), CFrame.new(-13.8, 4.02, -27.65), mapleTop, Enum.Material.Wood, false)
	mPart("KitchenPrep_Tomato1", Vector3.new(0.42, 0.36, 0.42), CFrame.new(-14.4, 4.24, -27.5), Color3.fromRGB(214, 52, 42), Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Ball)
	mPart("KitchenPrep_Herbs", Vector3.new(0.85, 0.16, 0.55), CFrame.new(-13.2, 4.18, -27.75), Color3.fromRGB(64, 146, 62), Enum.Material.Grass, false)
	mPart("KitchenPrep_KnifeStrip", Vector3.new(4.2, 0.24, 0.14), CFrame.new(-14.2, 5.15, -29.40), darkSteel, Enum.Material.Metal, false)
	for ki = -1.5, 1.5, 1.0 do
		mPart("KitchenPrep_KnifeBlade", Vector3.new(0.18, 0.95, 0.05), CFrame.new(-14.2 + ki * 0.95, 5.20, -29.32), Color3.fromRGB(224, 230, 238), Enum.Material.Metal, false)
		mPart("KitchenPrep_KnifeHandle", Vector3.new(0.20, 0.42, 0.10), CFrame.new(-14.2 + ki * 0.95, 4.55, -29.32), darkSteel, Enum.Material.SmoothPlastic, false)
	end
	local spiceCols = { Color3.fromRGB(214, 68, 42), Color3.fromRGB(234, 186, 56), Color3.fromRGB(78, 146, 64), Color3.fromRGB(168, 92, 46), Color3.fromRGB(238, 228, 206) }
	for si, sc in ipairs(spiceCols) do
		mPart("KitchenPrep_SpiceJar", Vector3.new(0.55, 0.38, 0.38), CFrame.new(-20.4 + (si - 1) * 1.15, 8.62, -28.0) * CFrame.Angles(0, 0, math.rad(90)), sc, Enum.Material.Glass, false, nil, Enum.PartType.Cylinder)
	end

	-- Commercial Dry-Storage Stainless Shelving Rack (-7.4, -27.8) stocked with flour canisters, olive oil & copper stockpots!
	local rackX, rackZ = -7.4, -27.8
	for _, rpx in ipairs({ rackX - 2.6, rackX + 2.6 }) do
		for _, rpz in ipairs({ rackZ - 1.05, rackZ + 1.05 }) do
			mPart("KitchenRack_Post", Vector3.new(0.18, 7.6, 0.18), CFrame.new(rpx, 4.6, rpz), brushedSteel, Enum.Material.Metal, false)
		end
	end
	for shIdx = 1, 4 do
		local sy = 1.45 + (shIdx - 1) * 2.05
		mPart("KitchenRack_Shelf_" .. tostring(shIdx), Vector3.new(5.4, 0.16, 2.2), CFrame.new(rackX, sy, rackZ), brushedSteel, Enum.Material.Metal, true)
		if shIdx == 1 or shIdx == 2 then
			for _, cxOff in ipairs({ -1.7, 0.0, 1.7 }) do
				mPart("KitchenRack_Bin", Vector3.new(1.35, 1.15, 1.55), CFrame.new(rackX + cxOff, sy + 0.66, rackZ), Color3.fromRGB(232, 224, 206), Enum.Material.SmoothPlastic, false)
			end
		elseif shIdx == 3 then
			for _, cxOff in ipairs({ -1.4, 1.2 }) do
				mPart("KitchenRack_CopperPot", Vector3.new(1.25, 1.45, 1.45), CFrame.new(rackX + cxOff, sy + 0.72, rackZ) * CFrame.Angles(0, 0, math.rad(90)), copper, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
			end
		else
			for _, cxOff in ipairs({ -1.8, -0.6, 0.6, 1.8 }) do
				mPart("KitchenRack_OilBottle", Vector3.new(1.15, 0.42, 0.42), CFrame.new(rackX + cxOff, sy + 0.66, rackZ) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(168, 184, 58), Enum.Material.Glass, false, nil, Enum.PartType.Cylinder)
			end
		end
	end

	-- Bright Recessed Warm-White Commercial Kitchen Ceiling Light Panels (keeps the entire enclosed Kitchen + Bakery crisp & inviting 24/7!)
	for _, klx in ipairs({ -29.5, -14.2 }) do
		mPart("KitchenLight_Frame", Vector3.new(9.4, 0.18, 2.8), CFrame.new(klx, 20.66, -21.8), brushedSteel, Enum.Material.Metal, false)
		local kPanel = mPart("KitchenLight_Panel", Vector3.new(8.8, 0.16, 2.2), CFrame.new(klx, 20.56, -21.8), Color3.fromRGB(255, 240, 208), Enum.Material.Neon, false)
		if kPanel then
			kPanel:SetAttribute("KeepAlwaysOn", true)
			addWarmLight(kPanel, 30, 0.88, Color3.fromRGB(255, 236, 198), true)
		end
	end

	-- Framed Culinary Gallery Art on Lv.1 solid East Wall (before Lv.2 East Wing opens)
	if tier == 1 then
		addWallArt("Floor1_EastGalleryArt", 36.4, 11.4, -6.0, 9.2, 5.8, "X-", velvetRed)
	end

	-- =========================================================================
	-- LEVEL 1 & 2: TALL AIRY SINGLE-STORY PARAPET ROOF, CO-OP REAR/SIDE SERVICE DOORS & GRAND SIGN
	-- =========================================================================
	if tier <= 2 then
		-- Co-op Back Wall (Z = -30.5) trimmed flush to door pillars & corners (ZERO wall/header z-fighting!)
		mPart("CoopBackWall_LeftLow", Vector3.new(57.2, 6.0, 1.7), CFrame.new(-7.9, 3.5, -30.5), stoneWainscot, Enum.Material.Brick, true)
		mPart("CoopBackWall_LeftUp", Vector3.new(57.2, 15.0, 1.5), CFrame.new(-7.9, 13.8, -30.5), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("CoopBackWall_RightLow", Vector3.new(1.8, 6.0, 1.7), CFrame.new(36.7, 3.5, -30.5), stoneWainscot, Enum.Material.Brick, true)
		mPart("CoopBackWall_RightUp", Vector3.new(1.8, 15.0, 1.5), CFrame.new(36.7, 13.8, -30.5), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("CoopBackDoor_Header", Vector3.new(13.2, 6.0, 1.9), CFrame.new(28.3, 18.3, -30.5), marbleWhite, Enum.Material.Marble, true)
		mPart("CoopBackDoor_PillarL", Vector3.new(1.8, 16.0, 2.2), CFrame.new(21.6, 8.6, -30.5), marbleWhite, Enum.Material.Marble, true)
		mPart("CoopBackDoor_PillarR", Vector3.new(1.8, 16.0, 2.2), CFrame.new(35.0, 8.6, -30.5), marbleWhite, Enum.Material.Marble, true)
		mPart("CoopBackDoor_BrassTrim", Vector3.new(13.6, 0.45, 2.4), CFrame.new(28.5, 15.3, -30.5), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("CoopBackDoor_Threshold", Vector3.new(14.2, 0.22, 6.4), CFrame.new(28.5, 0.74, -31.8), marbleWhite, Enum.Material.Marble, false)

		-- Co-op West Wall (X = -37.5): Solid Enclosed Bakery Wall (Z = -30.5..-13.2) + wide 12-stud West Service Doorway (Z = -12.6..-0.6)!
		mPart("CoopWestWall_RearLow", Vector3.new(1.7, 6.0, 17.6), CFrame.new(-37.5, 3.5, -21.8), stoneWainscot, Enum.Material.Brick, true)
		mPart("CoopWestWall_RearUp", Vector3.new(1.5, 15.0, 17.6), CFrame.new(-37.5, 13.8, -21.8), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("CoopWestWall_FrontLow", Vector3.new(1.7, 6.0, 18.4), CFrame.new(-37.5, 3.5, 8.6), stoneWainscot, Enum.Material.Brick, true)
		mPart("CoopWestWall_FrontUpL", Vector3.new(1.5, 15.0, 4.4), CFrame.new(-37.5, 13.8, 1.6), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("CoopWestWall_FrontUpR", Vector3.new(1.5, 15.0, 5.2), CFrame.new(-37.5, 13.8, 15.2), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("CoopWestWall_FrontGlass", Vector3.new(0.4, 14.5, 8.8), CFrame.new(-37.5, 13.75, 8.2), glassCol, Enum.Material.Glass, true, 0.52)
		mPart("CoopWestDoor_Header", Vector3.new(1.9, 6.0, 12.6), CFrame.new(-37.5, 18.3, -6.6), marbleWhite, Enum.Material.Marble, true)
		mPart("CoopWestDoor_PillarN", Vector3.new(2.2, 16.0, 1.6), CFrame.new(-37.5, 8.6, -13.0), marbleWhite, Enum.Material.Marble, true)
		mPart("CoopWestDoor_PillarS", Vector3.new(2.2, 16.0, 1.6), CFrame.new(-37.5, 8.6, -0.2), marbleWhite, Enum.Material.Marble, true)
		mPart("CoopWestDoor_BrassTrim", Vector3.new(2.4, 0.45, 12.8), CFrame.new(-37.5, 15.3, -6.6), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("CoopWestDoor_Threshold", Vector3.new(6.8, 0.22, 12.8), CFrame.new(-39.2, 0.74, -6.6), marbleWhite, Enum.Material.Marble, false)

		mPart("Lv12_ParapetRoof", Vector3.new(80.4, 1.6, 52.4), CFrame.new(0, 22.1, -6.5), marbleWhite, Enum.Material.Marble, true)
		mPart("Lv12_RoofTrimFront", Vector3.new(81.6, 1.4, 1.6), CFrame.new(0, 23.1, 18.8), marbleWhite, Enum.Material.Marble, false)
		mPart("Lv12_RoofTrimBack", Vector3.new(81.6, 1.4, 1.6), CFrame.new(0, 23.1, -31.6), marbleWhite, Enum.Material.Marble, false)
		mPart("Lv12_BrassCornice", Vector3.new(82.2, 0.6, 53.4), CFrame.new(0, 23.9, -6.5), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("Lv12_SignBox", Vector3.new(36.0, 5.4, 2.2), CFrame.new(0, 25.8, 18.2), marbleWhite, Enum.Material.Marble, false)
		local signFace = mPart("Lv12_SignMarquee", Vector3.new(34.2, 4.6, 0.3), CFrame.new(0, 25.8, 19.4), Color3.fromRGB(16, 18, 22), Enum.Material.SmoothPlastic, false)
		if signFace then
			setArchMarqueeText(signFace, palette.BrandTitle, spec.Subtitle, palette.BrassAccent)
		end

		-- Iconic Classical Ribbed Golden-Teal Palace Dome right from Lv.1-2 (matches HQ icon immediately!)
		buildClassicalDome("Lv12_PalaceDome", 0, 23.2, -6.5, if tier >= 2 then 13.5 else 11.5, 4.4, false)
	end

	-- =========================================================================
	-- LEVEL 2+ (GROWS PROGRESSIVELY AT LV.2, LV.5, LV.8, LV.10!): EAST DINING WING CHAIN
	-- =========================================================================
	if tier >= 2 then
		-- Tall Open East Archway from Main Hall (X = +37.5, Z = -18..+6, 19 studs tall!)
		mPart("EastArch_Header", Vector3.new(2.2, 2.6, 25.0), CFrame.new(37.5, 19.6, -6.0), marbleWhite, Enum.Material.Marble, true)
		mPart("EastArch_PillarN", Vector3.new(2.2, 20.2, 1.8), CFrame.new(37.5, 10.6, -18.0), marbleWhite, Enum.Material.Marble, true)
		mPart("EastArch_PillarS", Vector3.new(2.2, 20.2, 1.8), CFrame.new(37.5, 10.6, 6.0), marbleWhite, Enum.Material.Marble, true)
		mPart("EastArch_BrickS", Vector3.new(1.8, 6.0, 12.0), CFrame.new(37.5, 3.5, 12.0), stoneWainscot, Enum.Material.Brick, true)
		mPart("EastArch_BrickN", Vector3.new(1.8, 6.0, 12.5), CFrame.new(37.5, 3.5, -24.2), stoneWainscot, Enum.Material.Brick, true)

		-- East Wing Outer X grows progressively wider with level (up to +150 at Lv.11-15)!
		local eastOuterX = if tier >= 11 then 150.0
			elseif tier >= 10 then 134.0
			elseif tier >= 8 then 118.0
			elseif tier >= 5 then 94.0
			else 70.0
		local eastWallCol = if tier >= 8 then marbleWhite else stoneWainscot
		local eastWallMat = if tier >= 8 then Enum.Material.Marble else Enum.Material.Brick
		buildWingShell("EastWing", 37.5, eastOuterX, -26.0, 18.0, palette.FloorWood, Enum.Material.WoodPlanks, eastWallCol, eastWallMat)

		-- Lv.2+: 3 Spacious Dining Tables at X = +54 (+6 seats)
		addDiningTableSet("EastWingTable_1", 54.0, 0.80, 8.0, tier >= 5)
		addDiningTableSet("EastWingTable_2", 54.0, 0.80, -6.0, tier >= 5)
		addDiningTableSet("EastWingTable_3", 54.0, 0.80, -20.0, tier >= 5)

		-- Lv.5+: 3 Grand East Banquet Hall Tables at X = +80 (+6 seats!)
		if tier >= 5 then
			addDiningTableSet("EastBanquet_1", 80.0, 0.80, 8.0, true)
			addDiningTableSet("EastBanquet_2", 80.0, 0.80, -6.0, true)
			addDiningTableSet("EastBanquet_3", 80.0, 0.80, -20.0, true)
		end
		-- Lv.8+: 2 Imperial Colonnade East Tables at X = +106 (+4 seats!)
		if tier >= 8 then
			addDiningTableSet("EastImperial_1", 106.0, 0.80, 4.0, true)
			addDiningTableSet("EastImperial_2", 106.0, 0.80, -14.0, true)
		end
		-- Lv.10+: Grand Palace Wing VIP Table at X = +124 (+2 seats!)
		if tier >= 10 then
			addDiningTableSet("EastPalace_VIP", 124.0, 0.80, -4.0, true)
		end
		-- Lv.11+: Outer Imperial Arcade VIP Tables at X = +138 (+4 seats!)
		if tier >= 11 then
			addDiningTableSet("EastOuterArcade_1", 138.0, 0.80, 6.0, true)
			addDiningTableSet("EastOuterArcade_2", 138.0, 0.80, -14.0, true)
		end
		-- Lv.15: Supreme Food Empire Royal Throne Banquet Table at X = +124, Z = +10
		if tier >= 15 then
			addDiningTableSet("EastSupremeThrone_VIP", 124.0, 0.80, 10.0, true)
		end

		-- Warm Open Brass-and-Glass Globe Pendants (24/7 glow!), Area Rugs, Wall Art & Olive Trees in East Wing!
		local lampXList = { 54.0 }
		if tier >= 5 then table.insert(lampXList, 80.0) end
		if tier >= 8 then table.insert(lampXList, 106.0) end
		if tier >= 11 then table.insert(lampXList, 136.0) end
		for _, lx in ipairs(lampXList) do
			for _, lz in ipairs({ 6.0, -14.0 }) do
				addGlobePendant("EastWing_Pendant_" .. tostring(math.floor(lx)) .. "_" .. tostring(math.floor(lz)), lx, 20.6, lz, 3.2, true)
			end
			addWallArt("EastWing_Art_" .. tostring(math.floor(lx)), lx, 11.6, -24.9, 8.6, 5.4, "Z+", velvetRed)
		end
		addAreaRug("EastWing_Rug54", 54.0, 0.81, -6.0, 10.4, 34.0, velvetRed)
		if tier >= 5 then
			addAreaRug("EastWing_Rug80", 80.0, 0.81, -6.0, 10.4, 34.0, velvetRed)
		end
		if tier >= 8 then
			addAreaRug("EastWing_Rug106", 106.0, 0.81, -5.0, 10.4, 26.0, velvetRed)
		end
		if tier >= 11 then
			addAreaRug("EastWing_Rug138", 138.0, 0.81, -4.0, 10.4, 28.0, velvetRed)
		end
		addIndoorTree("EastWing_TreeIn", 42.5, 0.81, 14.2, 0.95)
		addIndoorTree("EastWing_TreeOutF", eastOuterX - 4.2, 0.81, 14.2, 0.95)
		addIndoorTree("EastWing_TreeOutB", eastOuterX - 4.2, 0.81, -22.2, 0.95)
	end

	-- =========================================================================
	-- LEVEL 3+: WIDE-OPEN FLOOR 1 (21-STUD CEILING!) + REAR ATRIUM + SOLID 2ND FLOOR (Y=22.2) + WEST WING!
	-- =========================================================================
	if tier >= 3 then
		-- 3A. SOLID 1.4-STUD-THICK 2ND FLOOR DECK (Y = 20.8..22.2, top = 22.20 -> ZERO feet poking through ceiling!)
		mPart("Floor2_MainDeck", Vector3.new(74.4, 1.4, 48.2), CFrame.new(0.0, 21.5, -6.5), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Floor2_ExtBeltF", Vector3.new(79.4, 1.4, 1.8), CFrame.new(0, 21.8, 18.6), marbleWhite, Enum.Material.Marble, false)
		mPart("Floor2_GoldBeltF", Vector3.new(80.0, 0.55, 2.2), CFrame.new(0, 22.7, 18.6), palette.BrassAccent, Enum.Material.Metal, false)

		-- Classical 2nd-Story Fluted Columns, Warm Pilaster Sconces, Curved Arched Windows, Wrought-Iron Juliet Balconies & Striped Awnings!
		for _, cx2 in ipairs({ -36.5, -18.5, 0.0, 18.5, 36.5 }) do
			mPart("Floor2_ClassicCol", Vector3.new(19.6, 2.1, 2.1), CFrame.new(cx2, 32.4, 18.8) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, false, nil, Enum.PartType.Cylinder)
			mPart("Floor2_ClassicCap", Vector3.new(2.8, 0.8, 2.8), CFrame.new(cx2, 42.1, 18.8), palette.BrassAccent, Enum.Material.Metal, false)
			addFacadeSconce("Floor2_Sconce_" .. tostring(math.floor(cx2)), cx2, 31.8, 19.8, math.abs(cx2) == 18.5 or cx2 == 0.0)
		end
		for _, wx2 in ipairs({ -27.5, -9.2, 9.2, 27.5 }) do
			addClassicalArchedWindow("Floor2_ArchWin_" .. tostring(math.floor(wx2)), wx2, 31.2, 18.9, 6.2, 7.6)
			addJulietBalcony("Floor2_Juliet_" .. tostring(math.floor(wx2)), wx2, 24.4, 19.2, 7.6)
		end
		-- 2 Symmetrical Parisian Boutique Awnings centered dead-on over the Left & Right Front Windows (±25.8 -> ZERO overlap with Portico or Columns!)
		for _, ax in ipairs({ -25.8, 25.8 }) do
			addBoutiqueAwning("Floor1_Awning_" .. tostring(math.floor(ax)), ax, 16.2, 18.8, 15.6)
		end

		-- For Levels 3-6: Classical Marble Cornice Roof + Marquee + Grand Ribbed Golden-Teal Palace Dome!
		if tier <= 6 then
			mPart("Floor2_ClassicRoof", Vector3.new(80.6, 1.6, 52.6), CFrame.new(0, 42.9, -6.5), marbleWhite, Enum.Material.Marble, true)
			mPart("Floor2_RoofCornice", Vector3.new(82.4, 1.4, 54.4), CFrame.new(0, 44.1, -6.5), marbleWhite, Enum.Material.Marble, false)
			mPart("Floor2_RoofGoldTrim", Vector3.new(83.2, 0.65, 55.2), CFrame.new(0, 45.0, -6.5), palette.BrassAccent, Enum.Material.Metal, false)
			mPart("Floor2_SignBox", Vector3.new(38.0, 5.8, 2.2), CFrame.new(0, 47.4, 18.4), marbleWhite, Enum.Material.Marble, false)
			local sign2 = mPart("Floor2_SignMarquee", Vector3.new(36.2, 5.0, 0.3), CFrame.new(0, 47.4, 19.6), Color3.fromRGB(16, 18, 22), Enum.Material.SmoothPlastic, false)
			if sign2 then
				setArchMarqueeText(sign2, palette.BrandTitle, spec.Subtitle, palette.BrassAccent)
			end
			buildClassicalDome("Lv36_GrandPalaceDome", 0, 44.0, -6.5, if tier >= 5 then 16.5 else 15.0, 5.2, false)
		end

		-- Framed Rear Back Wall with a HUGE 28-stud-wide open Grand Archway (X = -14..+14) on Upper Floors,
		-- and an enclosed Rear Kitchen Wall (X = -14.2..-4.0) + 18.2-stud Grand Spiral Rotunda Archway (X = -4.0..+14.2) on Floor 1!
		local atriumBackZ = -59.5
		local atriumD = -30.5 - atriumBackZ
		local atriumCZ = (-30.5 + atriumBackZ) * 0.5
		local atriumTopY = if tier >= 15 then 123.0
			elseif tier >= 14 then 107.0
			elseif tier >= 11 then 85.6
			elseif tier >= 9 then 64.2
			elseif tier >= 7 then 60.0
			else 42.5
		local backTopH = if tier >= 14 then 107.0 else atriumTopY

		-- Stepped Rear Back Walls flanking the open X=-14..+14 Rear Atrium Archway — matches each floor's exact stepped palace width (ZERO holes, ZERO protruding corners!)
		local lowerRearTop = math.min(backTopH, 43.2)
		for _, sx in ipairs({ -26.4, 26.4 }) do
			mPart("RearWallSide_Low", Vector3.new(24.6, 6.0, 1.8), CFrame.new(sx, 3.5, -30.5), stoneWainscot, Enum.Material.Brick, true)
			if lowerRearTop > 6.5 then
				local segH = lowerRearTop - 5.5
				mPart("RearWallSide_Up12", Vector3.new(24.6, segH, 1.6), CFrame.new(sx, 6.0 + segH * 0.5, -30.5), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
			end
		end
		-- Floor 1 Enclosed Rear Kitchen Back Wall Closure (X = -14.2..-4.0, Y = 0.8..20.8) so Dual Stove #2 & Dry-Storage sit 100% inside the enclosed Kitchen Room!
		mPart("KitchenRearClosure_Low", Vector3.new(10.4, 6.0, 1.8), CFrame.new(-9.1, 3.5, -30.5), stoneWainscot, Enum.Material.Brick, true)
		mPart("KitchenRearClosure_Up", Vector3.new(10.4, 15.0, 1.6), CFrame.new(-9.1, 13.8, -30.5), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("RearArch_Pillar1F_Kitchen", Vector3.new(2.0, 20.2, 2.2), CFrame.new(-4.0, 10.7, -30.5), marbleWhite, Enum.Material.Marble, true)

		if tier >= 7 then
			-- 3F stepped rear flank walls (X = ±14..±35.0): clamp flush beneath Floor3_SkyRoof (59.6) on Lv.7-8 and full 65.0 on Lv.9+
			local f3WallTop = if tier >= 9 then 65.0 else 59.6
			local f3WallH = f3WallTop - 43.2
			local f3WallMidY = 43.2 + f3WallH * 0.5
			for _, side in ipairs({ -1, 1 }) do
				mPart("RearWallSide_F3", Vector3.new(21.0, f3WallH, 1.6), CFrame.new(side * 24.5, f3WallMidY, -30.5), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
			end
		end
		if tier >= 11 then
			-- 4F stepped rear flank walls (X = ±14..±31.0)
			for _, side in ipairs({ -1, 1 }) do
				mPart("RearWallSide_F4", Vector3.new(17.0, 21.8, 1.6), CFrame.new(side * 22.5, 75.5, -30.5), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
			end
		end
		if tier >= 14 then
			-- 5F stepped rear flank walls (X = ±14..±27.0)
			for _, side in ipairs({ -1, 1 }) do
				mPart("RearWallSide_F5", Vector3.new(13.0, 21.8, 1.6), CFrame.new(side * 20.5, 96.9, -30.5), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
			end
		end
		mPart("RearArch_PillarL", Vector3.new(2.2, backTopH, 2.2), CFrame.new(-14.2, backTopH * 0.5 + 0.5, -30.5), marbleWhite, Enum.Material.Marble, true)
		mPart("RearArch_PillarR", Vector3.new(2.2, backTopH, 2.2), CFrame.new(14.2, backTopH * 0.5 + 0.5, -30.5), marbleWhite, Enum.Material.Marble, true)
		mPart("RearArch_Header1F", Vector3.new(28.4, 2.2, 2.0), CFrame.new(0, 20.4, -30.5), marbleWhite, Enum.Material.Marble, true)
		if tier >= 7 then
			mPart("RearArch_Header2F", Vector3.new(28.4, 2.2, 2.0), CFrame.new(0, 41.8, -30.5), marbleWhite, Enum.Material.Marble, true)
		end
		if tier >= 9 then
			mPart("RearArch_Header3F", Vector3.new(28.4, 2.2, 2.0), CFrame.new(0, 63.2, -30.5), marbleWhite, Enum.Material.Marble, true)
		end
		if tier >= 11 then
			mPart("RearArch_Header4F", Vector3.new(28.4, 2.2, 2.0), CFrame.new(0, 84.6, -30.5), marbleWhite, Enum.Material.Marble, true)
		end
		if tier >= 14 then
			mPart("RearArch_Header5F", Vector3.new(28.4, 2.2, 2.0), CFrame.new(0, 106.0, -30.5), marbleWhite, Enum.Material.Marble, true)
		end

		-- 3B. GRAND CIRCULAR SPIRAL STAIRCASE ROTUNDA & REAR WAITING LOUNGE (X = -26..+26, Z = atriumBackZ..-30.5!)
		mPart("Atrium_Foundation", Vector3.new(53.0, 1.16, atriumD + 1.4), CFrame.new(0, -0.02, atriumCZ), Color3.fromRGB(132, 122, 108), Enum.Material.Limestone, true)
		mPart("Atrium_Floor1", Vector3.new(52.4, 0.44, atriumD + 0.8), CFrame.new(0, 0.59, atriumCZ), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Atrium_WallL", Vector3.new(1.6, atriumTopY, atriumD + 1.0), CFrame.new(-26.0, atriumTopY * 0.5 + 0.5, atriumCZ), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("Atrium_WallR", Vector3.new(1.6, atriumTopY, atriumD + 1.0), CFrame.new(26.0, atriumTopY * 0.5 + 0.5, atriumCZ), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		-- Split Rear Rotunda Back Wall with clean 14-stud Co-op Rear Warehouse Archway at X = -12.5 (-19.5..-5.5 -> wide clear corridor completely clear of the widened Grand Spiral Staircase!)
		local glassTopH = math.max(8, atriumTopY - 17.5)
		mPart("Atrium_WallB_LowL", Vector3.new(5.6, 5.2, 1.6), CFrame.new(-23.2, 3.2, atriumBackZ), stoneWainscot, Enum.Material.Brick, true)
		mPart("Atrium_WallB_LowR", Vector3.new(30.6, 5.2, 1.6), CFrame.new(10.7, 3.2, atriumBackZ), stoneWainscot, Enum.Material.Brick, true)
		mPart("Atrium_WallB_GlassL", Vector3.new(5.4, atriumTopY - 6.8, 0.4), CFrame.new(-23.1, 5.8 + (atriumTopY - 6.8) * 0.5, atriumBackZ), glassCol, Enum.Material.Glass, true, 0.52)
		mPart("Atrium_WallB_GlassR", Vector3.new(30.4, atriumTopY - 6.8, 0.4), CFrame.new(10.6, 5.8 + (atriumTopY - 6.8) * 0.5, atriumBackZ), glassCol, Enum.Material.Glass, true, 0.52)
		mPart("Atrium_WallB_GlassTop", Vector3.new(14.0, glassTopH, 0.4), CFrame.new(-12.5, 16.9 + glassTopH * 0.5, atriumBackZ), glassCol, Enum.Material.Glass, true, 0.52)
		mPart("Atrium_RearDoor_PillarL", Vector3.new(1.8, 16.2, 2.2), CFrame.new(-19.5, 8.7, atriumBackZ), marbleWhite, Enum.Material.Marble, true)
		mPart("Atrium_RearDoor_PillarR", Vector3.new(1.8, 16.2, 2.2), CFrame.new(-5.5, 8.7, atriumBackZ), marbleWhite, Enum.Material.Marble, true)
		mPart("Atrium_RearDoor_Header", Vector3.new(15.8, 2.2, 2.2), CFrame.new(-12.5, 15.8, atriumBackZ), marbleWhite, Enum.Material.Marble, true)
		mPart("Atrium_RearDoor_BrassTrim", Vector3.new(14.2, 0.45, 2.5), CFrame.new(-12.5, 14.6, atriumBackZ), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("Atrium_RearDoor_Threshold", Vector3.new(14.6, 0.22, 6.2), CFrame.new(-12.5, 0.65, atriumBackZ - 1.4), marbleWhite, Enum.Material.Marble, false)
		-- Architectural full-height curtain-wall mullions tying Rear Door pillars cleanly into the Rotunda Roof!
		local mullionH = math.max(6, atriumTopY - 16.8)
		mPart("Atrium_RearDoor_MullionL", Vector3.new(1.0, mullionH, 1.2), CFrame.new(-19.5, 16.8 + mullionH * 0.5, atriumBackZ), marbleWhite, Enum.Material.Marble, true)
		mPart("Atrium_RearDoor_MullionR", Vector3.new(1.0, mullionH, 1.2), CFrame.new(-5.5, 16.8 + mullionH * 0.5, atriumBackZ), marbleWhite, Enum.Material.Marble, true)
		mPart("Atrium_Roof", Vector3.new(54.6, 1.6, atriumD + 2.6), CFrame.new(0, atriumTopY + 1.2, atriumCZ), palette.RoofColor, Enum.Material.Slate, true)
		mPart("Atrium_RoofTrim", Vector3.new(55.2, 0.75, atriumD + 3.0), CFrame.new(0, atriumTopY + 2.2, atriumCZ), palette.BrassAccent, Enum.Material.Metal, false)

		-- Central Sculpted Fluted Marble Spiral Core Column rising from Floor 1 straight to the Rotunda Ceiling!
		local coreHeight = atriumTopY - 0.3
		mPart("SpiralCore_Column", Vector3.new(coreHeight, SPIRAL_CORE_R * 2, SPIRAL_CORE_R * 2), CFrame.new(SPIRAL_CX, 0.80 + coreHeight * 0.5, SPIRAL_CZ) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, true, nil, Enum.PartType.Cylinder)
		mPart("SpiralCore_BasePlinth", Vector3.new(0.85, SPIRAL_CORE_R * 2.45, SPIRAL_CORE_R * 2.45), CFrame.new(SPIRAL_CX, 1.22, SPIRAL_CZ) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		local collarFloors = { 22.2 }
		if tier >= 7 then table.insert(collarFloors, 43.6) end
		if tier >= 11 then table.insert(collarFloors, 65.0) end
		if tier >= 14 then table.insert(collarFloors, 86.4) end
		if tier >= 15 then table.insert(collarFloors, 107.8) end
		for cIdx, cy in ipairs(collarFloors) do
			mPart("SpiralCore_Collar_" .. tostring(cIdx), Vector3.new(0.45, SPIRAL_CORE_R * 2.28, SPIRAL_CORE_R * 2.28), CFrame.new(SPIRAL_CX, cy, SPIRAL_CZ) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		end

		-- Open-Shaft 2nd-Floor Mezzanine Bridge & 1F -> 2F Circular Spiral Staircase!
		addSpiralMezzanineDeck("Atrium_2F", 22.20, palette.FloorWood, Enum.Material.WoodPlanks)
		addSpiralStaircase("Stair1F", SPIRAL_CX, SPIRAL_CZ, 0.80, 22.20, SPIRAL_CORE_R, SPIRAL_OUTER_R, palette.FloorWood, Enum.Material.WoodPlanks)

		-- Illuminated Brass Wayfinding Archway Sign & Flanking Pillar Sconces centered over the open 1F Rotunda Archway (X = -4.0..+14.2 -> center +5.1)!
		local stairSub = if tier >= 14 then "2F GALLERY  •  3F–5F IMPERIAL SUITES"
			elseif tier >= 11 then "2F GALLERY  •  3F–4F SKY LOUNGES"
			elseif tier >= 7 then "2F GRAND GALLERY  •  3F SKY TERRACE"
			else "2F GRAND GALLERY & PIANO LOUNGE"
		addArchwaySign("RearArch_Sign", 5.1, 16.8, -29.3, 14.8, 2.7, "▲ SPIRAL STAIRCASE  •  UPPER FLOORS", stairSub, "▼ MAIN DINING HALL", "KITCHEN & BAKERY  •  FRONT ENTRANCE")
		addInteriorSconce("RearArch_SconceL", -4.0, 11.2, -29.2, "Z+", true)
		addInteriorSconce("RearArch_SconceR", 14.2, 11.2, -29.2, "Z+", true)

		-- Saved Floor-1 Space Utilization: Welcoming Spiral Entry Carpet + Grand Rear Waiting & Aperitif Lounge along West Rotunda Wall!
		addAreaRug("Atrium_EntryCarpet", 6.5, 0.81, -33.4, 18.4, 5.6, velvetRed)
		-- Circular Gold-Bordered Rotunda Floor Medallion under the Grand Spiral Staircase!
		mPart("SpiralBase_MedallionRim", Vector3.new(0.06, SPIRAL_OUTER_R * 2 + 1.4, SPIRAL_OUTER_R * 2 + 1.4), CFrame.new(SPIRAL_CX, 0.83, SPIRAL_CZ) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		mPart("SpiralBase_MedallionStone", Vector3.new(0.08, SPIRAL_OUTER_R * 2 + 0.5, SPIRAL_OUTER_R * 2 + 0.5), CFrame.new(SPIRAL_CX, 0.835, SPIRAL_CZ) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, false, nil, Enum.PartType.Cylinder)

		-- Grand Rear Waiting & Aperitif Lounge (X = -25.0..-18.6, Z = -49.5..-37.5 — clear of X=-12.5 Rear Warehouse Doorway & Widened Spiral Staircase!)
		addAreaRug("AtriumLounge_Rug", -21.4, 0.81, -43.5, 6.4, 12.2, velvetRed)
		mPart("AtriumLounge_SofaBase", Vector3.new(2.8, 1.35, 9.2), CFrame.new(-23.8, 1.48, -43.5), walnutWood, Enum.Material.Wood, true)
		mPart("AtriumLounge_SofaSeat", Vector3.new(2.6, 0.48, 8.8), CFrame.new(-23.6, 2.28, -43.5), velvetRed, Enum.Material.Fabric, false)
		mPart("AtriumLounge_SofaBack", Vector3.new(0.65, 2.4, 9.2), CFrame.new(-24.8, 3.35, -43.5), velvetRed, Enum.Material.Fabric, true)
		for _, armZ in ipairs({ -47.8, -39.2 }) do
			mPart("AtriumLounge_SofaArm", Vector3.new(2.8, 1.6, 0.55), CFrame.new(-23.8, 2.75, armZ), velvetRed, Enum.Material.Fabric, false)
		end
		mPart("AtriumLounge_TableBase", Vector3.new(1.5, 1.4, 4.4), CFrame.new(-20.4, 1.50, -43.5), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("AtriumLounge_TableTop", Vector3.new(2.2, 0.24, 5.2), CFrame.new(-20.4, 2.30, -43.5), marbleWhite, Enum.Material.Marble, true)
		local loungeLantern = mPart("AtriumLounge_Lantern", Vector3.new(0.65, 0.95, 0.65), CFrame.new(-20.4, 2.88, -43.5), Color3.fromRGB(255, 224, 148), Enum.Material.Neon, false, nil, Enum.PartType.Ball)
		if loungeLantern then
			loungeLantern:SetAttribute("KeepAlwaysOn", true)
			addWarmLight(loungeLantern, 24, 0.80, Color3.fromRGB(255, 214, 144), true)
		end
		addWallArt("AtriumLounge_Art", -25.0, 10.6, -43.5, 8.6, 5.2, "X+", velvetRed)

		addIndoorTree("Atrium_TreeL1", -23.0, 0.81, -33.2, 0.95)
		addIndoorTree("Atrium_TreeL2", -23.0, 0.81, atriumBackZ + 3.8, 0.95)
		addIndoorTree("Atrium_TreeR1", 22.8, 0.81, -33.5, 1.0)
		addIndoorTree("Atrium_TreeR2", 22.8, 0.81, atriumBackZ + 3.8, 0.95)
		addInteriorChandelier("Atrium_LoungeChand", -15.5, 20.8, -43.5, 2.8, 3.2)

		-- Concentric Spiral Rotunda Halo Chandelier wrapping gracefully around the Central Marble Core at the top of the shaft!
		local haloY = atriumTopY - 4.4
		local haloR = 7.2
		mPart("SpiralHalo_Collar", Vector3.new(0.65, SPIRAL_CORE_R * 2.45, SPIRAL_CORE_R * 2.45), CFrame.new(SPIRAL_CX, haloY, SPIRAL_CZ) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		for hi = 0, 7 do
			local hang = math.rad(hi * 45)
			local cosH, sinH = math.cos(hang), math.sin(hang)
			local armMidR = (SPIRAL_CORE_R + haloR) * 0.5
			mPart("SpiralHalo_Arm_" .. tostring(hi), Vector3.new(haloR - SPIRAL_CORE_R, 0.22, 0.22), CFrame.new(SPIRAL_CX + cosH * armMidR, haloY, SPIRAL_CZ + sinH * armMidR) * CFrame.Angles(0, -hang, 0), palette.BrassAccent, Enum.Material.Metal, false)
			local bx = SPIRAL_CX + cosH * haloR
			local bz = SPIRAL_CZ + sinH * haloR
			mPart("SpiralHalo_Cup_" .. tostring(hi), Vector3.new(0.24, 0.72, 0.72), CFrame.new(bx, haloY + 0.16, bz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
			local hBulb = mPart("SpiralHalo_Bulb_" .. tostring(hi), Vector3.new(0.62, 0.95, 0.62), CFrame.new(bx, haloY + 0.68, bz), Color3.fromRGB(255, 228, 158), Enum.Material.Neon, false, nil, Enum.PartType.Ball)
			if hBulb then
				hBulb:SetAttribute("KeepAlwaysOn", true)
				if hi % 2 == 0 then
					addWarmLight(hBulb, 38, 0.95, Color3.fromRGB(255, 222, 158), true)
				end
			end
		end
		addInteriorSconce("Atrium_WallSconceL1", -25.0, 11.2, -33.2, "X+", true)
		addInteriorSconce("Atrium_WallSconceR1", 25.0, 11.2, -41.5, "X-", true)
		if tier >= 7 then
			addInteriorSconce("Atrium_WallSconceL2", -25.0, 32.5, -41.5, "X+", true)
			addInteriorSconce("Atrium_WallSconceR2", 25.0, 32.5, -41.5, "X-", true)
		end

		-- 3C. 2nd-Floor Grand Gallery: Dining Tables, Grand Piano Showcase, Area Rug, Chandeliers, Wall Art & Corner Trees!
		addDiningTableSet("Floor2Table_RF", 24.0, 22.20, 8.0, tier >= 5)
		addDiningTableSet("Floor2Table_RM", 24.0, 22.20, -10.0, tier >= 5)
		addDiningTableSet("Floor2Table_LF", -24.0, 22.20, 8.0, tier >= 5)
		addDiningTableSet("Floor2Table_CF", 0.0, 22.20, 8.0, tier >= 5)

		addAreaRug("Floor2_CenterRug", 0.0, 22.20, -15.5, 16.0, 15.0, velvetRed)
		addGrandPiano("Floor2_GrandPiano", 0.0, 22.20, -16.5)
		addInteriorChandelier("Floor2_ChandC", 0.0, 42.1, -6.0, 3.8, 3.6)
		addInteriorChandelier("Floor2_ChandL", -23.0, 42.1, -4.0, 2.8, 3.4)
		addInteriorChandelier("Floor2_ChandR", 23.0, 42.1, -4.0, 2.8, 3.4)
		addGlobePendant("Floor2_RearGlobeL", -23.0, 42.1, -21.0, 3.4, true)
		addGlobePendant("Floor2_RearGlobeR", 23.0, 42.1, -21.0, 3.4, true)
		addIndoorTree("Floor2_TreeFL", -32.8, 22.20, 13.8, 0.95)
		addIndoorTree("Floor2_TreeFR", 32.8, 22.20, 13.8, 0.95)
		addIndoorTree("Floor2_TreeBL", -32.8, 22.20, -26.5, 0.95)
		addIndoorTree("Floor2_TreeBR", 32.8, 22.20, -26.5, 0.95)
		addWallArt("Floor2_SideArtL", -36.2, 32.2, -5.0, 9.2, 5.8, "X+", velvetRed)
		addWallArt("Floor2_SideArtR", 36.2, 32.2, -5.0, 9.2, 5.8, "X-", velvetRed)

		-- 3D. Cohesive West Conservatory Lounge & Estate Dining Wing (Bakery moved inside main Kitchen Room -> warm oak salon flowing into West Dining!)
		local westOuterX = if tier >= 11 then -150.0
			elseif tier >= 10 then -134.0
			elseif tier >= 8 then -118.0
			elseif tier >= 6 then -98.0
			elseif tier >= 4 then -70.0
			else -62.0
		local westFrontZ = if tier >= 4 then 18.0 else 12.0
		local westWallCol = if tier >= 8 then marbleWhite else stoneWainscot
		local westWallMat = if tier >= 8 then Enum.Material.Marble else Enum.Material.Brick

		-- West Archway opens cleanly south of the Enclosed Bakery Wall (Z = -13.2..+6.0) while sealing X=-37.5, Z=-30.5..-13.2 full height!
		mPart("WestArch_Header", Vector3.new(2.2, 2.6, 20.4), CFrame.new(-37.5, 19.6, -3.6), marbleWhite, Enum.Material.Marble, true)
		mPart("WestArch_PillarN", Vector3.new(2.2, 20.2, 1.8), CFrame.new(-37.5, 10.6, -13.2), marbleWhite, Enum.Material.Marble, true)
		mPart("WestArch_PillarS", Vector3.new(2.2, 20.2, 1.8), CFrame.new(-37.5, 10.6, 6.0), marbleWhite, Enum.Material.Marble, true)
		mPart("WestArch_BrickS", Vector3.new(1.8, 6.0, 12.0), CFrame.new(-37.5, 3.5, 12.0), stoneWainscot, Enum.Material.Brick, true)
		mPart("WestArch_UpperS", Vector3.new(1.6, 14.8, 12.0), CFrame.new(-37.5, 13.6, 12.0), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("WestArch_BrickN", Vector3.new(1.8, 6.0, 17.6), CFrame.new(-37.5, 3.5, -21.8), stoneWainscot, Enum.Material.Brick, true)
		mPart("WestArch_UpperN", Vector3.new(1.6, 14.8, 17.6), CFrame.new(-37.5, 13.6, -21.8), palette.WallPrimary, Enum.Material.SmoothPlastic, true)

		buildWingShell("WestWing", -37.5, westOuterX, -26.0, westFrontZ, palette.FloorWood, Enum.Material.WoodPlanks, westWallCol, westWallMat)

		-- Warm West Conservatory Tasting Salon & Aperitif Lounge (X = -38.5..-62.0 — cohesive warm oak & burgundy aesthetic!)
		addAreaRug("WestSalon_Rug", -50.5, 0.81, -6.0, 13.6, 22.0, velvetRed)
		-- Back-Wall Artisan Wine & Espresso Tasting Credenza (-50.5, -23.6) with backlit bottles & warm lamps!
		mPart("WestSalon_CredBase", Vector3.new(12.4, 3.2, 2.2), CFrame.new(-50.5, 2.40, -23.6), walnutWood, Enum.Material.Wood, true)
		mPart("WestSalon_CredTop", Vector3.new(12.8, 0.28, 2.6), CFrame.new(-50.5, 4.12, -23.6), marbleWhite, Enum.Material.Marble, true)
		mPart("WestSalon_CredTrim", Vector3.new(12.6, 0.16, 2.34), CFrame.new(-50.5, 1.05, -23.6), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("WestSalon_BackShelf", Vector3.new(11.6, 0.22, 1.1), CFrame.new(-50.5, 6.4, -24.4), palette.BrassAccent, Enum.Material.Metal, false)
		local salonGlow = mPart("WestSalon_ShelfGlow", Vector3.new(11.2, 0.12, 0.14), CFrame.new(-50.5, 6.56, -24.7), Color3.fromRGB(255, 214, 134), Enum.Material.Neon, false)
		if salonGlow then salonGlow:SetAttribute("KeepAlwaysOn", true) end
		for wi = -3, 3 do
			local bCol = if (wi % 2 == 0) then Color3.fromRGB(42, 118, 58) else Color3.fromRGB(146, 30, 42)
			mPart("WestSalon_Bottle", Vector3.new(1.2, 0.40, 0.40), CFrame.new(-50.5 + wi * 1.55, 7.10, -24.4) * CFrame.Angles(0, 0, math.rad(90)), bCol, Enum.Material.Glass, false, nil, Enum.PartType.Cylinder)
		end
		for _, lx in ipairs({ -55.2, -45.8 }) do
			local cLamp = mPart("WestSalon_CredLamp", Vector3.new(0.75, 0.95, 0.75), CFrame.new(lx, 4.78, -23.6), Color3.fromRGB(255, 224, 148), Enum.Material.Neon, false, nil, Enum.PartType.Ball)
			if cLamp then cLamp:SetAttribute("KeepAlwaysOn", true) end
		end
		-- Cozy Tasting Lounge Seating Vignette (-51.5, -5.5): Marble Coffee Table + Twin Velvet Lounge Chairs (clear of main walkway!)
		mPart("WestSalon_CoffeeBase", Vector3.new(2.0, 1.4, 2.8), CFrame.new(-51.5, 1.50, -5.5), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("WestSalon_CoffeeTop", Vector3.new(3.0, 0.24, 4.2), CFrame.new(-51.5, 2.30, -5.5), marbleWhite, Enum.Material.Marble, true)
		local salonLantern = mPart("WestSalon_TableGlow", Vector3.new(0.62, 0.85, 0.62), CFrame.new(-51.5, 2.82, -5.5), Color3.fromRGB(255, 224, 148), Enum.Material.Neon, false, nil, Enum.PartType.Ball)
		if salonLantern then salonLantern:SetAttribute("KeepAlwaysOn", true) end
		for _, chSpec in ipairs({ { z = -10.8, dir = 1 }, { z = -0.2, dir = -1 } }) do
			mPart("WestSalon_ChairBase", Vector3.new(3.6, 1.35, 2.6), CFrame.new(-51.5, 1.48, chSpec.z), walnutWood, Enum.Material.Wood, true)
			mPart("WestSalon_ChairSeat", Vector3.new(3.3, 0.45, 2.4), CFrame.new(-51.5, 2.28, chSpec.z), velvetRed, Enum.Material.Fabric, false)
			mPart("WestSalon_ChairBack", Vector3.new(3.6, 2.2, 0.55), CFrame.new(-51.5, 3.25, chSpec.z - chSpec.dir * 1.05), velvetRed, Enum.Material.Fabric, false)
		end
		addWallArt("WestSalon_ArtBack", -50.5, 12.2, -24.9, 8.6, 5.4, "Z+", velvetRed)
		addWallArt("WestSalon_ArtBakeryWall", -38.6, 11.4, -19.5, 7.6, 5.0, "X-", velvetRed)
		addIndoorTree("WestSalon_TreeInF", -42.0, 0.81, westFrontZ - 3.6, 0.95)
		addIndoorTree("WestSalon_TreeInB", -58.5, 0.81, -22.2, 0.95)

		-- Warm Open Brass-and-Glass Globe Pendants across the ENTIRE West Conservatory & West Estate Wing!
		local westLampXList = { -50.5 }
		if tier >= 6 then table.insert(westLampXList, -84.0) end
		if tier >= 8 then table.insert(westLampXList, -106.0) end
		if tier >= 11 then table.insert(westLampXList, -136.0) end
		for _, wlx in ipairs(westLampXList) do
			for _, wlz in ipairs({ 6.0, -14.0 }) do
				addGlobePendant("WestWing_Pendant_" .. tostring(math.floor(math.abs(wlx))) .. "_" .. tostring(math.floor(wlz)), wlx, 20.6, wlz, 3.2, true)
			end
		end

		-- Lv.6+: Grand West Estate Dining Pavilion Tables (X = -84 -> +6 seats!), Area Rugs, Wall Art & Olive Trees!
		if tier >= 6 then
			addAreaRug("WestEstate_Rug84", -84.0, 0.81, -6.0, 10.4, 34.0, velvetRed)
			addWallArt("WestEstate_Art84", -84.0, 11.6, -24.9, 8.6, 5.4, "Z+", velvetRed)
			addDiningTableSet("WestEstate_1", -84.0, 0.80, 8.0, true)
			addDiningTableSet("WestEstate_2", -84.0, 0.80, -6.0, true)
			addDiningTableSet("WestEstate_3", -84.0, 0.80, -20.0, true)
			addIndoorTree("WestEstate_TreeF", westOuterX + 4.2, 0.81, 14.2, 0.95)
			addIndoorTree("WestEstate_TreeB", westOuterX + 4.2, 0.81, -22.2, 0.95)
		end
		-- Lv.8+: Imperial West Colonnade Table at X = -106 (+2 seats!)
		if tier >= 8 then
			addAreaRug("WestEstate_Rug106", -106.0, 0.81, -4.0, 10.4, 15.0, velvetRed)
			addWallArt("WestEstate_Art106", -106.0, 11.6, -24.9, 8.6, 5.4, "Z+", velvetRed)
			addDiningTableSet("WestImperial_1", -106.0, 0.80, -4.0, true)
		end
		-- Lv.10+: Grand Palace West Wing VIP Table at X = -124 (+2 seats!)
		if tier >= 10 then
			addDiningTableSet("WestPalace_VIP", -124.0, 0.80, -4.0, true)
		end
		-- Lv.11+: Outer Imperial West Arcade VIP Tables at X = -138 (+4 seats!)
		if tier >= 11 then
			addAreaRug("WestEstate_Rug138", -138.0, 0.81, -4.0, 10.4, 28.0, velvetRed)
			addDiningTableSet("WestOuterArcade_1", -138.0, 0.80, 6.0, true)
			addDiningTableSet("WestOuterArcade_2", -138.0, 0.80, -14.0, true)
		end
		-- Lv.15: Supreme Food Empire West Royal Throne Banquet Table at X = -124, Z = +10
		if tier >= 15 then
			addDiningTableSet("WestSupremeThrone_VIP", -124.0, 0.80, 10.0, true)
		end
	end

	-- =========================================================================
	-- LEVEL 4+: SOARING CANTILEVERED GLASS PORTICO (Y=20.6!), FACADE FINS, WINE WALL & 2F LOUNGES
	-- =========================================================================
	if tier >= 4 then
		local porticoCol = if tier >= 7 then marbleWhite else darkSteel
		local porticoMat = if tier >= 7 then Enum.Material.Marble else Enum.Material.Metal
		-- Razor-aligned Classical Portico: front columns at ±13.0 align DEAD-ON with Doorway Columns (±13.0), leaving full clearance for UpgradePad & ServeCounter!
		mPart("Lv4_PorticoRoof", Vector3.new(29.4, 1.4, 13.4), CFrame.new(0, 20.6, 24.4), porticoCol, porticoMat, false)
		mPart("Lv4_PorticoTrim", Vector3.new(30.2, 0.55, 14.0), CFrame.new(0, 21.5, 24.4), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("Lv4_PorticoGlass", Vector3.new(24.4, 0.25, 10.6), CFrame.new(0, 19.8, 24.4), glassCol, Enum.Material.Glass, false, 0.55)
		local pLamp = mPart("Lv4_PorticoSoffit", Vector3.new(12.0, 0.25, 4.4), CFrame.new(0, 19.7, 24.0), Color3.fromRGB(255, 224, 162), Enum.Material.SmoothPlastic, false)
		addWarmLight(pLamp, 34, 1.25, Color3.fromRGB(255, 212, 140))
		for _, px in ipairs({ -13.0, 13.0 }) do
			mPart("Lv4_PorticoCol", Vector3.new(19.8, 2.1, 2.1), CFrame.new(px, 10.4, 29.8) * CFrame.Angles(0, 0, math.rad(90)), porticoCol, porticoMat, true, nil, Enum.PartType.Cylinder)
			mPart("Lv4_PorticoPlinth", Vector3.new(2.8, 1.6, 2.8), CFrame.new(px, 1.3, 29.8), marbleWhite, Enum.Material.Marble, false)
			mPart("Lv4_PorticoCap", Vector3.new(2.9, 0.9, 2.9), CFrame.new(px, 20.2, 29.8), palette.BrassAccent, Enum.Material.Metal, false)
			addFacadeSconce("Portico_Sconce_" .. tostring(math.floor(px)), px, 12.2, 30.8, true)
		end
		if tier >= 7 then
			addCenterCrestPediment("Portico_Crest", 21.7, 30.2, 18.0)
		end
		for _, fx in ipairs({ -66, -54, -42, 42, 54, 66 }) do
			mPart("Lv4_FacadeFin", Vector3.new(0.7, 20.4, 1.2), CFrame.new(fx, 10.9, 18.9), porticoCol, porticoMat, false)
		end

		-- Additional 2nd-Floor Lounge Tables (Floor 2 = 22.20!)
		addDiningTableSet("Floor2Modern_LM", -24.0, 22.20, -10.0, tier >= 5)
		addDiningTableSet("Floor2Modern_RB", 24.0, 22.20, -23.0, tier >= 5)
		addDiningTableSet("Floor2Modern_LB", -24.0, 22.20, -23.0, tier >= 5)

		-- Modern Backlit Glass Wine Cellar Feature on 2F Front Center Wall (populated with vintage bottles & glowing shelves!)
		mPart("Lv4_WineCabinet", Vector3.new(14.0, 11.2, 1.6), CFrame.new(0.0, 27.8, 16.8), darkSteel, Enum.Material.Wood, true)
		mPart("Lv4_WineGlass", Vector3.new(12.8, 9.8, 0.2), CFrame.new(0.0, 27.8, 15.9), glassCol, Enum.Material.Glass, false, 0.58)
		for row = 1, 4 do
			local sy = 23.2 + row * 2.1
			mPart("Lv4_WineShelf_" .. tostring(row), Vector3.new(12.4, 0.22, 1.2), CFrame.new(0.0, sy, 16.5), palette.BrassAccent, Enum.Material.Metal, false)
			local sGlow = mPart("Lv4_WineGlow_" .. tostring(row), Vector3.new(12.0, 0.12, 0.14), CFrame.new(0.0, sy + 0.18, 16.18), Color3.fromRGB(255, 212, 134), Enum.Material.Neon, false)
			if sGlow then
				sGlow:SetAttribute("KeepAlwaysOn", true)
				if row == 3 then
					addWarmLight(sGlow, 24, 0.85, Color3.fromRGB(255, 212, 138), true)
				end
			end
			for bi = -3, 3 do
				local bCol = if (bi + row) % 3 == 0 then Color3.fromRGB(38, 116, 58)
					elseif (bi + row) % 3 == 1 then Color3.fromRGB(148, 32, 42)
					else Color3.fromRGB(218, 174, 62)
				mPart("Lv4_WineBottle", Vector3.new(1.18, 0.38, 0.38), CFrame.new(bi * 1.65, sy + 0.65, 16.45) * CFrame.Angles(0, 0, math.rad(90)), bCol, Enum.Material.Glass, false, nil, Enum.PartType.Cylinder)
			end
		end
	end

	-- =========================================================================
	-- LEVEL 5+: MARBLE ENTRY STEPS, VELVET ROPE STANCHIONS & GROUNDED COURTYARD FOUNTAINS
	-- =========================================================================
	if tier >= 5 then
		-- Grand 2-Step Marble Apron & Matching-Width Carpet transitioning smoothly off the PatioDeck edge (Z=34.8..38.0 -> ZERO floating carpet!)
		mPart("Lv5_EntryStep1", Vector3.new(14.8, 0.65, 1.8), CFrame.new(0, 0.24, 35.7), marbleWhite, Enum.Material.Marble, true)
		mPart("Lv5_EntryStep2", Vector3.new(16.0, 0.55, 1.8), CFrame.new(0, -0.32, 37.1), marbleWhite, Enum.Material.Marble, true)
		mPart("Lv5_RedCarpet", Vector3.new(11.4, 0.10, 1.6), CFrame.new(0, 0.61, 35.6), velvetRed, Enum.Material.Fabric, false)
		mPart("Lv5_RedCarpetLow", Vector3.new(11.4, 0.10, 1.6), CFrame.new(0, 0.00, 37.1), velvetRed, Enum.Material.Fabric, false)
		mPart("Lv5_CarpetEdgeL", Vector3.new(0.42, 0.12, 1.6), CFrame.new(-5.7, 0.62, 35.6), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("Lv5_CarpetEdgeR", Vector3.new(0.42, 0.12, 1.6), CFrame.new(5.7, 0.62, 35.6), palette.BrassAccent, Enum.Material.Metal, false)
		-- Brass Stanchions standing 100% ON the PatioDeck (Z=21.8, 27.6, 33.4) connected by plush velvet ropes!
		for _, sx in ipairs({ -6.8, 6.8 }) do
			for _, sz in ipairs({ 21.8, 27.6, 33.4 }) do
				mPart("Lv5_StanchionBase", Vector3.new(0.16, 1.1, 1.1), CFrame.new(sx, 0.68, sz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
				mPart("Lv5_Stanchion", Vector3.new(0.36, 3.0, 0.36), CFrame.new(sx, 2.2, sz), palette.BrassAccent, Enum.Material.Metal, false)
				mPart("Lv5_StanchionBall", Vector3.new(0.72, 0.72, 0.72), CFrame.new(sx, 3.82, sz), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Ball)
			end
			for _, midZ in ipairs({ 24.7, 30.5 }) do
				mPart("Lv5_VelvetRope", Vector3.new(0.24, 0.24, 5.6), CFrame.new(sx, 3.05, midZ), velvetRed, Enum.Material.Fabric, false)
			end
		end
		-- Grounded Classical Marble Courtyard Fountains placed cleanly on dedicated limestone plinths outside the PatioDeck (±53.0, Z=26.5 -> ZERO deck overhang!)
		for _, fx in ipairs({ -53.0, 53.0 }) do
			mPart("Lv5_FountainPlinth", Vector3.new(11.0, 1.2, 11.0), CFrame.new(fx, 0.0, 26.5), marbleWhite, Enum.Material.Marble, true)
			mPart("Lv5_FountainPlinthTrim", Vector3.new(11.3, 0.22, 11.3), CFrame.new(fx, 0.62, 26.5), palette.BrassAccent, Enum.Material.Metal, false)
			mPart("Lv5_FountainBasin", Vector3.new(1.6, 8.6, 8.6), CFrame.new(fx, 1.5, 26.5) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, true, nil, Enum.PartType.Cylinder)
			mPart("Lv5_FountainWater", Vector3.new(0.45, 7.4, 7.4), CFrame.new(fx, 2.15, 26.5) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(76, 178, 214), Enum.Material.Glass, false, 0.28, Enum.PartType.Cylinder)
			mPart("Lv5_FountainTier", Vector3.new(0.55, 3.2, 3.2), CFrame.new(fx, 3.4, 26.5) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, false, nil, Enum.PartType.Cylinder)
			mPart("Lv5_FountainSpire", Vector3.new(3.8, 1.15, 1.15), CFrame.new(fx, 3.6, 26.5) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
			mPart("Lv5_FountainJet", Vector3.new(0.85, 0.85, 0.85), CFrame.new(fx, 5.65, 26.5), Color3.fromRGB(162, 232, 255), Enum.Material.Neon, false, 0.18, Enum.PartType.Ball)
		end
	end

	-- =========================================================================
	-- LEVEL 6+: EXECUTIVE COPPER RANGE HOOD FINISH (handled cleanly on IslandExhaustHood & Hood2!) & ELEVATED WING PARAPETS
	-- =========================================================================
	if tier >= 6 then
		local parapetSpans = {
			{ Inner = 39.0, Outer = if tier >= 11 then 149.5 elseif tier >= 10 then 133.5 elseif tier >= 8 then 117.5 else 93.5 },
			{ Inner = -39.0, Outer = if tier >= 11 then -149.5 elseif tier >= 10 then -133.5 elseif tier >= 8 then -117.5 else -97.5 },
		}
		for _, span in ipairs(parapetSpans) do
			local wLen = math.abs(span.Outer - span.Inner)
			local wx = (span.Inner + span.Outer) * 0.5
			mPart("Lv6_WingParapetGlassF", Vector3.new(wLen, 2.8, 0.3), CFrame.new(wx, 25.2, 18.2), glassCol, Enum.Material.Glass, false, 0.45)
			mPart("Lv6_WingParapetCapF", Vector3.new(wLen + 0.6, 0.3, 0.55), CFrame.new(wx, 26.7, 18.2), palette.BrassAccent, Enum.Material.Metal, false)
		end
	end

	-- =========================================================================
	-- LEVEL 7+: WALKABLE 3RD-FLOOR STEPPED BEAUX-ARTS PALACE (Y=43.60, W=70, FrontZ=+15.2!)
	-- Stepped setback creates an outdoor wraparound terrace + pitched Mansard slate eave skirt!
	-- =========================================================================
	if tier >= 7 then
		-- Floor 3 Terrace Deck spans outer 2F shoulder (78.4 x 51.6) so wraparound balustrade terrace is solid!
		mPart("Floor3_MainDeck", Vector3.new(78.4, 1.4, 51.6), CFrame.new(0.0, 42.9, -6.5), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Floor3_GoldCorniceF", Vector3.new(80.2, 0.95, 1.5), CFrame.new(0.0, 43.1, 19.3), palette.BrassAccent, Enum.Material.Metal, false)
		-- Pitched Parisian Mansard Eave Skirt, Stone Balustrade Terrace & Center Pediment Crest around the 2F->3F setback!
		addMansardEaveSkirt("Floor3_Mansard", 42.4, 39.2, 19.0, -30.5, 3.2, 3.8)
		addArtDecoBalustrade("Floor3_TerraceBal", 43.6, 38.6, 18.8, -30.0)
		addCenterCrestPediment("Floor3_CenterCrest", 44.0, 19.1, 15.0)

		addSpiralMezzanineDeck("Atrium_3F", 43.60, palette.FloorWood, Enum.Material.WoodPlanks)
		addSpiralStaircase("Stair2F", SPIRAL_CX, SPIRAL_CZ, 22.20, 43.60, SPIRAL_CORE_R, SPIRAL_OUTER_R, palette.FloorWood, Enum.Material.WoodPlanks)

		if tier < 9 then
			for _, cx in ipairs({ -30.0, 0.0, 30.0 }) do
				for _, cz in ipairs({ -22.0, 12.0 }) do
					mPart("Floor3_Col", Vector3.new(2.0, 15.5, 2.0), CFrame.new(cx, 51.3, cz), marbleWhite, Enum.Material.Marble, true)
				end
			end
			mPart("Floor3_SkyRoof", Vector3.new(70.0, 1.6, 46.5), CFrame.new(0, 59.6, -7.75), marbleWhite, Enum.Material.Marble, true)
			mPart("Floor3_SkyRoofTrim", Vector3.new(71.4, 0.85, 47.9), CFrame.new(0, 60.6, -7.75), palette.BrassAccent, Enum.Material.Metal, false)
			local sign3 = mPart("Floor3_Marquee", Vector3.new(38.0, 6.4, 0.5), CFrame.new(0, 64.4, 15.8), Color3.fromRGB(16, 18, 22), Enum.Material.SmoothPlastic, false)
			if sign3 then
				setArchMarqueeText(sign3, palette.BrandTitle, spec.Subtitle, palette.BrassAccent)
			end
			buildClassicalDome("Lv78_SkyPalaceDome", 0, 60.6, -6.5, 16.5, 5.2, false)
			-- Warm 24/7 Sky-Terrace Chandeliers & Lounge Carpet (fixes unlit Lv.7-8 3rd Floor!)
			addAreaRug("Floor3Sky_Rug", 0.0, 43.60, 4.0, 50.0, 14.0, velvetRed)
			for _, cx3 in ipairs({ -20.0, 0.0, 20.0 }) do
				addInteriorChandelier("Floor3Sky_Chand_" .. tostring(math.floor(cx3)), cx3, 58.8, 2.0, 2.8, 3.0)
			end
			addIndoorTree("Floor3Sky_TreeFL", -26.8, 43.60, 10.5, 0.95)
			addIndoorTree("Floor3Sky_TreeFR", 26.8, 43.60, 10.5, 0.95)
			addIndoorTree("Floor3Sky_TreeBL", -26.8, 43.60, -24.5, 0.95)
			addIndoorTree("Floor3Sky_TreeBR", 26.8, 43.60, -24.5, 0.95)
		end

		addDiningTableSet("Floor3Sky_R", 20.0, 43.60, 4.0, true)
		addDiningTableSet("Floor3Sky_L", -20.0, 43.60, 4.0, true)
		addDiningTableSet("Floor3Sky_C", 0.0, 43.60, 4.0, true)
	end

	-- =========================================================================
	-- LEVEL 8+: TALL IMPERIAL MARBLE COLONNADE WING PAVILIONS & CRYSTAL CHANDELIER!
	-- =========================================================================
	if tier >= 8 then
		local colX = if tier >= 11 then 151.0 elseif tier >= 10 then 135.0 else 119.0
		for _, side in ipairs({ -1, 1 }) do
			for _, pz in ipairs({ -22.0, -4.0, 14.0 }) do
				mPart("Lv8_FlutedCol", Vector3.new(22.6, 2.4, 2.4), CFrame.new(side * colX, 11.9, pz) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, false, nil, Enum.PartType.Cylinder)
				mPart("Lv8_ColCap", Vector3.new(3.0, 1.0, 3.0), CFrame.new(side * colX, 23.4, pz), palette.BrassAccent, Enum.Material.Metal, false)
			end
		end
		local chY = if tier >= 14 then 98.0 elseif tier >= 11 then 76.6 elseif tier >= 9 then 55.2 else 51.0
		mPart("Lv8_ChandChain", Vector3.new(0.35, 7.0, 0.35), CFrame.new(-15.5, chY + 3.6, -41.5), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("Lv8_ChandRing1", Vector3.new(0.5, 9.0, 9.0), CFrame.new(-15.5, chY, -41.5) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		mPart("Lv8_ChandRing2", Vector3.new(0.5, 5.8, 5.8), CFrame.new(-15.5, chY - 2.0, -41.5) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		local crystal = mPart("Lv8_ChandCore", Vector3.new(2.6, 3.0, 2.6), CFrame.new(-15.5, chY - 0.9, -41.5), Color3.fromRGB(255, 230, 178), Enum.Material.Neon, false, 0.24, Enum.PartType.Ball)
		addWarmLight(crystal, 34, 0.58, Color3.fromRGB(255, 220, 156), true)
		for ci = 0, 5 do
			local ang = math.rad(ci * 60)
			local cb = mPart("Lv8_ChandBulb", Vector3.new(0.65, 0.95, 0.65), CFrame.new(-15.5 + math.cos(ang) * 4.2, chY + 0.72, -41.5 + math.sin(ang) * 4.2), Color3.fromRGB(255, 228, 158), Enum.Material.Neon, false, nil, Enum.PartType.Ball)
			if cb then cb:SetAttribute("KeepAlwaysOn", true) end
		end
	end

	-- =========================================================================
	-- ART-STYLE PALACE STORY BUILDER (Stepped Beaux-Arts & Art-Deco Arched Architecture!)
	-- Replaces boxy glass walls with sculpted stone piers, curved arched cathedral windows,
	-- Art-Deco golden sunburst fanlights, projecting bay balconies, & chamfered penthouse corners!
	-- =========================================================================
	local function buildPalaceStory(
		prefix: string,
		floorY: number,
		halfW: number,
		frontZ: number,
		backZ: number,
		bayCount: number,
		styleMode: "BeauxArts" | "ArtDeco" | "ChamferPenthouse"
	): ()
		local totalW = halfW * 2
		local depthD = frontZ - backZ
		local midZ = (frontZ + backZ) * 0.5
		local chamfer = if styleMode == "ChamferPenthouse" then 6.0 else 0.0
		local frontSpan = totalW - chamfer * 2
		local sideSpan = depthD - chamfer

		-- 1. Warm Limestone Wainscoting Base + Ornate Top Entablature Frieze (Front, Left, Right)
		mPart(prefix .. "_FrontBase", Vector3.new(frontSpan, 4.4, 1.6), CFrame.new(0, floorY + 2.2, frontZ), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart(prefix .. "_FrontFrieze", Vector3.new(frontSpan + 0.8, 3.0, 1.9), CFrame.new(0, floorY + 19.3, frontZ), marbleWhite, Enum.Material.Marble, true)
		mPart(prefix .. "_FrontGoldMold", Vector3.new(frontSpan + 1.4, 0.55, 2.3), CFrame.new(0, floorY + 17.7, frontZ + 0.15), palette.BrassAccent, Enum.Material.Metal, false)
		mPart(prefix .. "_FrontGlass", Vector3.new(frontSpan - 2.0, 13.4, 0.35), CFrame.new(0, floorY + 11.1, frontZ - 0.15), glassCol, Enum.Material.Glass, true, 0.44)

		-- 2. Sculpted Front Arched Window Bays with Curved Arch Crowns, Warm Pilaster Sconces, Gold Keystones & Art-Deco Sunbursts!
		local bayW = frontSpan / bayCount
		for i = 0, bayCount do
			local px = -frontSpan * 0.5 + i * bayW
			-- Fluted Marble Corinthian Pilaster Column separating each arched window bay!
			mPart(prefix .. "_Pilaster" .. i, Vector3.new(19.6, 2.2, 2.2), CFrame.new(px, floorY + 10.2, frontZ + 0.35) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, false, nil, Enum.PartType.Cylinder)
			mPart(prefix .. "_PilBase" .. i, Vector3.new(2.7, 1.2, 2.7), CFrame.new(px, floorY + 0.7, frontZ + 0.35), marbleWhite, Enum.Material.Marble, false)
			mPart(prefix .. "_PilCap" .. i, Vector3.new(2.9, 0.9, 2.9), CFrame.new(px, floorY + 17.6, frontZ + 0.35), palette.BrassAccent, Enum.Material.Metal, false)
			-- Warm Architectural Brass Wall Sconce bathing the marble facade in luxury golden light at night!
			addFacadeSconce(prefix .. "_Sconce" .. i, px, floorY + 10.6, frontZ + 1.35, i == 0 or i == bayCount or i == math.floor(bayCount * 0.5))
			-- Stepped Art-Deco vertical golden fluting fins rising along outer piers!
			if styleMode ~= "BeauxArts" and (i == 0 or i == bayCount) then
				local sideS = if i == 0 then -1 else 1
				mPart(prefix .. "_DecoFin" .. i, Vector3.new(0.65, 21.8, 1.6), CFrame.new(px + sideS * 0.85, floorY + 11.0, frontZ + 0.9), palette.BrassAccent, Enum.Material.Metal, false)
				mPart(prefix .. "_DecoFinTip" .. i, Vector3.new(1.1, 3.2, 1.1), CFrame.new(px + sideS * 0.85, floorY + 23.2, frontZ + 0.9), palette.BrassAccent, Enum.Material.Metal, false)
			end
		end

		for i = 1, bayCount do
			local cx = -frontSpan * 0.5 + (i - 0.5) * bayW
			local archR = math.min(bayW * 0.42, 4.8)
			local archCenterY = floorY + 13.4
			-- Crystal-clear arched cathedral window bay (removed blinding interior Neon WindowGlow sheet so Lv.9+ Ballrooms have crisp views & balanced warm lighting!)
			-- Sculpted Stone Spandrel Arch Header Framing each Bay (gives genuine arched facade curves!)
			mPart(prefix .. "_ArchTop" .. i, Vector3.new(bayW - 1.4, 2.2, 1.2), CFrame.new(cx, floorY + 16.9, frontZ + 0.1), palette.WallPrimary, Enum.Material.SmoothPlastic, false)
			-- Curved Golden Arch Crown Ring (segmented arc!)
			for seg = -2, 2 do
				local ang = math.rad(seg * 26)
				local ax = cx + math.sin(ang) * archR
				local ay = archCenterY + math.cos(ang) * (archR * 0.68)
				mPart(prefix .. "_ArchSeg", Vector3.new(archR * 0.52, 0.48, 0.65), CFrame.new(ax, ay, frontZ + 0.35) * CFrame.Angles(0, 0, -ang * 0.85), palette.BrassAccent, Enum.Material.Metal, false)
			end
			-- Golden Keystone Medallion at top of arch
			mPart(prefix .. "_Keystone" .. i, Vector3.new(1.0, 1.6, 0.9), CFrame.new(cx, archCenterY + archR * 0.68 + 0.25, frontZ + 0.45), palette.BrassAccent, Enum.Material.Metal, false)
			-- Decorative French Window Mullions + Art-Deco Sunburst Rays inside the Arch!
			mPart(prefix .. "_MullV" .. i, Vector3.new(0.28, 12.6, 0.45), CFrame.new(cx, floorY + 10.7, frontZ + 0.05), marbleWhite, Enum.Material.Marble, false)
			mPart(prefix .. "_MullH" .. i, Vector3.new(bayW - 2.2, 0.32, 0.52), CFrame.new(cx, floorY + 12.6, frontZ + 0.1), palette.BrassAccent, Enum.Material.Metal, false)
			if styleMode == "ArtDeco" or styleMode == "ChamferPenthouse" then
				for _, rayDeg in ipairs({ -42, -20, 0, 20, 42 }) do
					mPart(prefix .. "_SunRay", Vector3.new(0.18, 2.6, 0.35), CFrame.new(cx, floorY + 14.1, frontZ + 0.15) * CFrame.Angles(0, 0, math.rad(rayDeg)), palette.BrassAccent, Enum.Material.Metal, false)
				end
			end
			-- Beaux-Arts 3F Projecting Juliet Balconies on outer & center bays!
			if styleMode == "BeauxArts" and (i == 1 or i == bayCount or i == math.ceil(bayCount / 2)) then
				addJulietBalcony(prefix .. "_BayBal" .. i, cx, floorY + 0.8, frontZ + 0.3, math.min(bayW - 2.4, 8.2))
			end
		end

		-- 3. Left & Right Sculpted Arched Side Walls (with Fluted Pilasters & Arched Mullions!)
		local sideMidZ = (backZ + (frontZ - chamfer)) * 0.5
		for _, side in ipairs({ -1, 1 }) do
			local sx = side * halfW
			local tag = if side < 0 then "L" else "R"
			mPart(prefix .. "_SideBase" .. tag, Vector3.new(1.6, 4.4, sideSpan), CFrame.new(sx, floorY + 2.2, sideMidZ), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
			mPart(prefix .. "_SideFrieze" .. tag, Vector3.new(1.9, 3.0, sideSpan + 0.6), CFrame.new(sx, floorY + 19.3, sideMidZ), marbleWhite, Enum.Material.Marble, true)
			mPart(prefix .. "_SideGoldMold" .. tag, Vector3.new(2.2, 0.55, sideSpan + 1.0), CFrame.new(sx + side * 0.15, floorY + 17.7, sideMidZ), palette.BrassAccent, Enum.Material.Metal, false)
			mPart(prefix .. "_SideGlass" .. tag, Vector3.new(0.35, 13.4, sideSpan - 1.6), CFrame.new(sx - side * 0.15, floorY + 11.1, sideMidZ), glassCol, Enum.Material.Glass, true, 0.44)

			local sideBays = 3
			local sBayD = sideSpan / sideBays
			for k = 0, sideBays do
				local pz = backZ + k * sBayD
				mPart(prefix .. "_SideCol" .. tag .. k, Vector3.new(19.6, 2.0, 2.0), CFrame.new(sx + side * 0.25, floorY + 10.2, pz) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, false, nil, Enum.PartType.Cylinder)
				mPart(prefix .. "_SideCap" .. tag .. k, Vector3.new(2.6, 0.8, 2.6), CFrame.new(sx + side * 0.25, floorY + 17.6, pz), palette.BrassAccent, Enum.Material.Metal, false)
			end
			for k = 1, sideBays do
				local cz = backZ + (k - 0.5) * sBayD
				mPart(prefix .. "_SideMullH" .. tag .. k, Vector3.new(0.5, 0.32, sBayD - 2.0), CFrame.new(sx + side * 0.05, floorY + 12.6, cz), palette.BrassAccent, Enum.Material.Metal, false)
				mPart(prefix .. "_SideKey" .. tag .. k, Vector3.new(0.8, 1.5, 1.0), CFrame.new(sx + side * 0.35, floorY + 16.5, cz), palette.BrassAccent, Enum.Material.Metal, false)
			end
		end

		-- 4. 45° ANGLED CHAMFERED GLASS PENTHOUSE CORNERS (Floor 5 — breaks the 90° box forever!)
		if chamfer > 0 then
			local diagLen = math.sqrt(chamfer * chamfer * 2) + 0.6
			for _, side in ipairs({ -1, 1 }) do
				local tag = if side < 0 then "FL" else "FR"
				local cx = side * (halfW - chamfer * 0.5)
				local cz = frontZ - chamfer * 0.5
				local rotY = if side < 0 then math.rad(-45) else math.rad(45)
				mPart(prefix .. "_ChamfBase_" .. tag, Vector3.new(diagLen, 4.4, 1.5), CFrame.new(cx, floorY + 2.2, cz) * CFrame.Angles(0, rotY, 0), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
				mPart(prefix .. "_ChamfGlass_" .. tag, Vector3.new(diagLen - 0.6, 13.4, 0.4), CFrame.new(cx, floorY + 11.1, cz) * CFrame.Angles(0, rotY, 0), glassCol, Enum.Material.Glass, true, 0.40)
				mPart(prefix .. "_ChamfTop_" .. tag, Vector3.new(diagLen + 0.4, 3.0, 1.8), CFrame.new(cx, floorY + 19.3, cz) * CFrame.Angles(0, rotY, 0), marbleWhite, Enum.Material.Marble, true)
				mPart(prefix .. "_ChamfGold_" .. tag, Vector3.new(diagLen + 0.8, 0.55, 2.1), CFrame.new(cx, floorY + 17.7, cz) * CFrame.Angles(0, rotY, 0), palette.BrassAccent, Enum.Material.Metal, false)
				mPart(prefix .. "_ChamfFin_" .. tag, Vector3.new(0.55, 19.6, 0.9), CFrame.new(cx, floorY + 10.2, cz) * CFrame.Angles(0, rotY, 0), palette.BrassAccent, Enum.Material.Metal, false)
			end
		end

		-- 5. Interior Luxury Lounge Carpet, Glowing Multi-Bulb Chandeliers & Corner Olive Trees (24/7 warm glow!)
		addAreaRug(prefix .. "_LoungeRug", 0, floorY, midZ, halfW * 1.44, depthD * 0.62, velvetRed)
		addInteriorChandelier(prefix .. "_MainChand", 0, floorY + 20.0, midZ, 4.2, 3.6)
		addInteriorChandelier(prefix .. "_SideChandL", -halfW * 0.52, floorY + 20.0, midZ, 2.5, 3.2)
		addInteriorChandelier(prefix .. "_SideChandR", halfW * 0.52, floorY + 20.0, midZ, 2.5, 3.2)
		addIndoorTree(prefix .. "_TreeBL", -(halfW - 4.2), floorY, backZ + 4.2, 0.95)
		addIndoorTree(prefix .. "_TreeBR", (halfW - 4.2), floorY, backZ + 4.2, 0.95)
	end

	-- =========================================================================
	-- LEVEL 9+: ENCLOSED 3RD-FLOOR STEPPED BEAUX-ARTS GRAND BALLROOM (W=70, FrontZ=+15.2!)
	-- =========================================================================
	if tier >= 9 then
		buildPalaceStory("Ballroom3F", 43.60, 35.0, 15.2, -30.5, 4, "BeauxArts")
		addDiningTableSet("BallroomVIP_R", 20.0, 43.60, -14.0, true)
		addDiningTableSet("BallroomVIP_L", -20.0, 43.60, -14.0, true)
		addDiningTableSet("BallroomVIP_C", 0.0, 43.60, -14.0, true)
		-- Sleek Champagne Service Credenzas with Brass Ice Buckets & Glowing Lamps flanking the 3F Ballroom!
		for _, side in ipairs({ -1, 1 }) do
			local cx = side * 32.9
			mPart("Ballroom3F_Credenza", Vector3.new(2.2, 3.2, 9.6), CFrame.new(cx, 45.2, -5.5), palette.WallTrim, Enum.Material.Wood, true)
			mPart("Ballroom3F_CredTop", Vector3.new(2.6, 0.26, 10.0), CFrame.new(cx, 46.92, -5.5), marbleWhite, Enum.Material.Marble, false)
			mPart("Ballroom3F_IceBucket", Vector3.new(1.1, 0.95, 0.95), CFrame.new(cx, 47.55, -5.5) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
			for _, lz in ipairs({ -8.6, -2.4 }) do
				local cl = mPart("Ballroom3F_CredLamp", Vector3.new(0.65, 0.85, 0.65), CFrame.new(cx, 47.45, lz), Color3.fromRGB(255, 224, 148), Enum.Material.Neon, false, nil, Enum.PartType.Ball)
				if cl then cl:SetAttribute("KeepAlwaysOn", true) end
			end
		end
	end

	if tier >= 10 then
		addDiningTableSet("EmperorPenthouse_VIP", 0.0, 43.60, -24.0, true)
	end

	-- =========================================================================
	-- LEVEL 11+: WALKABLE 4TH-FLOOR STEPPED ART-DECO ARCHED LOGGIA (Y=65.00, W=62, FrontZ=+11.6!)
	-- =========================================================================
	if tier >= 11 then
		-- Floor 4 Terrace Deck spans 3F roof (70.4 x 46.2) creating a 4th-Floor Sky Veranda!
		mPart("Floor4_MainDeck", Vector3.new(70.4, 1.4, 46.2), CFrame.new(0.0, 64.3, -7.6), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Floor4_GoldCorniceF", Vector3.new(71.8, 0.9, 1.4), CFrame.new(0.0, 64.5, 15.6), palette.BrassAccent, Enum.Material.Metal, false)
		addMansardEaveSkirt("Floor4_Mansard", 63.8, 35.0, 15.4, -30.5, 3.0, 3.6)
		addArtDecoBalustrade("Floor4_TerraceBal", 65.0, 34.4, 15.0, -30.0)
		addCenterCrestPediment("Floor4_CenterCrest", 65.4, 15.3, 13.0)

		addSpiralMezzanineDeck("Atrium_4F", 65.00, palette.FloorWood, Enum.Material.WoodPlanks)
		addSpiralStaircase("Stair3F", SPIRAL_CX, SPIRAL_CZ, 43.60, 65.00, SPIRAL_CORE_R, SPIRAL_OUTER_R, palette.FloorWood, Enum.Material.WoodPlanks)
		buildPalaceStory("SkyLounge4F", 65.00, 31.0, 11.6, -30.5, 4, "ArtDeco")

		addDiningTableSet("Floor4VIP_RF", 17.5, 65.00, 1.0, true)
		addDiningTableSet("Floor4VIP_LF", -17.5, 65.00, 1.0, true)
		addDiningTableSet("Floor4VIP_RB", 17.5, 65.00, -15.0, true)
		addDiningTableSet("Floor4VIP_LB", -17.5, 65.00, -15.0, true)

		for _, side in ipairs({ -1, 1 }) do
			mPart("Lv11_OuterParapetF", Vector3.new(110.0, 2.8, 0.5), CFrame.new(side * 94.0, 25.4, 18.8), marbleWhite, Enum.Material.Marble, false)
			mPart("Lv11_OuterGoldCapF", Vector3.new(111.0, 0.45, 0.9), CFrame.new(side * 94.0, 27.0, 18.8), palette.BrassAccent, Enum.Material.Metal, false)
			for _, pz in ipairs({ -16.0, 0.0, 16.0 }) do
				local archGlow = mPart("Lv11_ArcadeSconce", Vector3.new(1.1, 2.4, 1.1), CFrame.new(side * 149.2, 13.5, pz), Color3.fromRGB(255, 224, 150), Enum.Material.Glass, false, 0.15)
				addWarmLight(archGlow, 24, 0.85)
			end
		end
	end

	-- =========================================================================
	-- LEVEL 12+: TWIN WING ROOFTOP SKY-TOWER PAVILIONS (EAST & WEST CUPOLAS!)
	-- =========================================================================
	if tier >= 12 then
		for _, side in ipairs({ -1, 1 }) do
			local tx = side * 86.0
			local tz = -4.0
			mPart("Lv12_SkyTowerPlinth", Vector3.new(26.0, 3.0, 22.0), CFrame.new(tx, 25.0, tz), marbleWhite, Enum.Material.Marble, false)
			mPart("Lv12_SkyTowerGoldBelt", Vector3.new(27.0, 0.8, 23.0), CFrame.new(tx, 26.9, tz), palette.BrassAccent, Enum.Material.Metal, false)
			mPart("Lv12_SkyTowerGlass", Vector3.new(21.0, 12.6, 17.0), CFrame.new(tx, 33.6, tz), glassCol, Enum.Material.Glass, false, 0.35)
			for _, cx in ipairs({ -10.5, 10.5 }) do
				for _, cz in ipairs({ -8.5, 8.5 }) do
					mPart("Lv12_SkyTowerCol", Vector3.new(1.8, 13.2, 1.8), CFrame.new(tx + cx, 33.6, tz + cz), marbleWhite, Enum.Material.Marble, false)
				end
			end
			mPart("Lv12_SkyTowerRoof", Vector3.new(25.4, 2.2, 21.4), CFrame.new(tx, 41.2, tz), marbleWhite, Enum.Material.Marble, false)
			buildClassicalDome("Lv12_WingDome_" .. (if side < 0 then "W" else "E"), tx, 42.2, tz, 8.6, 3.0, tier >= 15)
		end
	end

	-- =========================================================================
	-- LEVEL 13+: GILDED SYNDICATE PALAZZO FACADE & 3F VIP ALCOVES
	-- =========================================================================
	if tier >= 13 then
		for _, gx in ipairs({ -122, -96, -70, -34, 34, 70, 96, 122 }) do
			mPart("Lv13_GoldPilaster", Vector3.new(1.1, 20.6, 1.1), CFrame.new(gx, 11.0, 19.0), palette.BrassAccent, Enum.Material.Metal, false)
		end
		mPart("Lv13_PorticoCrestArch", Vector3.new(30.2, 2.2, 1.4), CFrame.new(0, 22.8, 30.2), palette.BrassAccent, Enum.Material.Metal, false)
		addDiningTableSet("Palazzo3F_VIP_R", 20.0, 43.60, -24.0, true)
		addDiningTableSet("Palazzo3F_VIP_L", -20.0, 43.60, -24.0, true)
	end

	-- =========================================================================
	-- LEVEL 14+: WALKABLE 5TH-FLOOR CHAMFERED PENTHOUSE ROTUNDA (Y=86.40, W=54, FrontZ=+8.0!)
	-- =========================================================================
	if tier >= 14 then
		-- Floor 5 Terrace Deck spans 4F roof (62.4 x 42.6) creating an elevated 5th-Floor Penthouse Terrace!
		mPart("Floor5_MainDeck", Vector3.new(62.4, 1.4, 42.6), CFrame.new(0.0, 85.7, -9.4), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Floor5_GoldCorniceF", Vector3.new(63.8, 0.9, 1.4), CFrame.new(0.0, 85.9, 12.0), palette.BrassAccent, Enum.Material.Metal, false)
		addMansardEaveSkirt("Floor5_Mansard", 85.2, 31.0, 11.8, -30.5, 2.8, 3.6)
		addArtDecoBalustrade("Floor5_TerraceBal", 86.4, 30.4, 11.4, -30.0)
		addCenterCrestPediment("Floor5_CenterCrest", 86.8, 11.7, 11.0)

		addSpiralMezzanineDeck("Atrium_5F", 86.40, palette.FloorWood, Enum.Material.WoodPlanks)
		addSpiralStaircase("Stair4F", SPIRAL_CX, SPIRAL_CZ, 65.00, 86.40, SPIRAL_CORE_R, SPIRAL_OUTER_R, palette.FloorWood, Enum.Material.WoodPlanks)
		buildPalaceStory("Penthouse5F", 86.40, 27.0, 8.0, -30.5, 3, "ChamferPenthouse")

		addDiningTableSet("Floor5VIP_RF", 13.5, 86.40, -2.5, true)
		addDiningTableSet("Floor5VIP_LF", -13.5, 86.40, -2.5, true)
		addDiningTableSet("Floor5VIP_RB", 13.5, 86.40, -16.5, true)
		addDiningTableSet("Floor5VIP_LB", -13.5, 86.40, -16.5, true)
	end

	-- =========================================================================
	-- STEPPED PALACE ROOF CROWN (Tiers 9-14) & AESTHETIC NIGHTTIME ROOFTOP SKY BAR (Tier 15 MAX!)
	-- =========================================================================
	if tier >= 9 and tier < 15 then
		local topRoofY = if tier >= 14 then 107.0 elseif tier >= 11 then 85.6 else 64.2
		local roofHalfW = if tier >= 14 then 27.4 elseif tier >= 11 then 31.4 else 35.4
		local roofFrontZ = if tier >= 14 then 8.4 elseif tier >= 11 then 12.0 else 15.6
		local roofMidZ = (roofFrontZ - 30.5) * 0.5
		local roofD = roofFrontZ + 30.5

		mPart("TopPalace_Ceiling", Vector3.new(roofHalfW * 2, 1.6, roofD), CFrame.new(0, topRoofY, roofMidZ), marbleWhite, Enum.Material.Marble, true)
		addMansardEaveSkirt("TopPalace_MansardCrown", topRoofY + 0.6, roofHalfW + 0.6, roofFrontZ + 0.4, -30.5, 5.8, 5.2)
		mPart("TopPalace_UpperDeck", Vector3.new(roofHalfW * 1.65, 2.0, roofD * 0.72), CFrame.new(0, topRoofY + 7.2, roofMidZ), palette.RoofColor, Enum.Material.Slate, false)

		local marqueeTop = mPart("TopPalace_Marquee", Vector3.new(40.0, 7.0, 0.6), CFrame.new(0, topRoofY + 4.4, roofFrontZ + 0.8), Color3.fromRGB(16, 18, 22), Enum.Material.SmoothPlastic, false)
		if marqueeTop then
			setArchMarqueeText(marqueeTop, palette.BrandTitle, spec.Subtitle, palette.BrassAccent)
		end

		local domeRadius = if tier >= 14 then 14.5 elseif tier >= 11 then 16.5 else 18.0
		buildClassicalDome("TopPalace_GrandDome", 0, topRoofY + 8.4, roofMidZ, domeRadius, 5.4, false)

		if tier >= 14 then
			for _, sx in ipairs({ -25.0, 25.0 }) do
				for _, sz in ipairs({ -28.0, 6.0 }) do
					mPart("Lv14_CornerTowerBase", Vector3.new(6.8, 13.0, 6.8), CFrame.new(sx, topRoofY + 13.5, sz), marbleWhite, Enum.Material.Marble, false)
					mPart("Lv14_CornerTowerBand", Vector3.new(7.4, 1.1, 7.4), CFrame.new(sx, topRoofY + 20.6, sz), palette.BrassAccent, Enum.Material.Metal, false)
					mPart("Lv14_CornerTowerLantern", Vector3.new(4.8, 6.2, 4.8), CFrame.new(sx, topRoofY + 24.4, sz), glassCol, Enum.Material.Glass, false, 0.3)
					mPart("Lv14_CornerTowerCap", Vector3.new(6.2, 1.8, 6.2), CFrame.new(sx, topRoofY + 28.4, sz), darkSteel, Enum.Material.Metal, false)
					local cSpire = mPart("Lv14_CornerSpire", Vector3.new(8.2, 2.2, 2.2), CFrame.new(sx, topRoofY + 33.2, sz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
					addWarmLight(cSpire, 26, 0.68, Color3.fromRGB(255, 218, 134))
				end
			end
		end
	elseif tier >= 15 then
		local skyY = 107.80
		local goldBright = Color3.fromRGB(246, 198, 68)
		local onyxCol = Color3.fromRGB(22, 24, 32)
		local teakCol = Color3.fromRGB(116, 74, 46)
		local velvetCol = Color3.fromRGB(128, 26, 44)
		local sunsetAmber = Color3.fromRGB(255, 186, 98)
		local roseGoldGlow = Color3.fromRGB(255, 148, 122)
		local fairyGold = Color3.fromRGB(255, 210, 118)
		local twilightViolet = Color3.fromRGB(178, 134, 255)

		-- 1. Walkable 5F -> Aesthetic Rooftop Sky Bar Circular Spiral Flight + Mezzanine Bridge!
		addSpiralMezzanineDeck("Atrium_Sky", skyY - 0.04, teakCol, Enum.Material.WoodPlanks)
		addSpiralStaircase("Stair5F", SPIRAL_CX, SPIRAL_CZ, 86.40, skyY - 0.04, SPIRAL_CORE_R, SPIRAL_OUTER_R, teakCol, Enum.Material.WoodPlanks)

		-- 2. Gracefully Tapered Rooftop Sky Bar Terrace (W=58, FrontZ=+9.6, BackZ=-32.6 — hugs 5F crown cleanly!)
		local skyHalfW = 29.0
		local skyFrontZ = 9.6
		local skyBackZ = -32.6
		local skyMidZ = (skyFrontZ + skyBackZ) * 0.5
		local skyD = skyFrontZ - skyBackZ

		mPart("SkyBar_MainDeck", Vector3.new(skyHalfW * 2, 1.6, skyD), CFrame.new(0, 107.0, skyMidZ), teakCol, Enum.Material.WoodPlanks, true)
		-- Sculpted Classical Limestone Cornice + Champagne Gold Trim wrapping the Rooftop Terrace (ZERO boxy overhang!)
		mPart("SkyBar_CorniceF", Vector3.new(skyHalfW * 2 + 1.2, 1.1, 1.4), CFrame.new(0, 106.8, skyFrontZ + 0.35), marbleWhite, Enum.Material.Marble, false)
		mPart("SkyBar_BrassTrimF", Vector3.new(skyHalfW * 2 + 1.8, 0.45, 1.8), CFrame.new(0, 107.55, skyFrontZ + 0.4), goldBright, Enum.Material.Metal, false)
		for _, side in ipairs({ -1, 1 }) do
			local tag = if side < 0 then "L" else "R"
			mPart("SkyBar_Cornice" .. tag, Vector3.new(1.4, 1.1, skyD + 1.2), CFrame.new(side * (skyHalfW + 0.35), 106.8, skyMidZ), marbleWhite, Enum.Material.Marble, false)
			mPart("SkyBar_BrassTrim" .. tag, Vector3.new(1.8, 0.45, skyD + 1.8), CFrame.new(side * (skyHalfW + 0.4), 107.55, skyMidZ), goldBright, Enum.Material.Metal, false)
		end
		-- Sculpted Corbel Brackets supporting the terrace cornice gracefully into Floor 5!
		for _, bx in ipairs({ -22, -11, 0, 11, 22 }) do
			mWedge("SkyBar_CorbelF", Vector3.new(0.9, 2.2, 2.0), CFrame.new(bx, 105.4, 8.8) * CFrame.Angles(math.pi, 0, 0), marbleWhite, Enum.Material.Marble, false)
		end
		-- Refined Onyx Lounge Rug Inlay framed in Champagne Brass (cleanly tiered Y -> ZERO floor z-fighting!)
		mPart("SkyBar_CenterInlay", Vector3.new(24.0, 0.10, 20.0), CFrame.new(0, skyY + 0.09, -10.5), onyxCol, Enum.Material.Marble, false)
		mPart("SkyBar_CenterTrim", Vector3.new(25.0, 0.08, 21.0), CFrame.new(0, skyY + 0.04, -10.5), goldBright, Enum.Material.Metal, false)

		-- 3. 360° Low-Profile Frameless Glass City-View Observation Railings + Warm Recessed Under-Rail Cove Glow!
		local railH = 3.6
		local railY = skyY + railH * 0.5
		mPart("SkyBar_GlassRail_F", Vector3.new(skyHalfW * 2 - 0.6, railH, 0.25), CFrame.new(0, railY, skyFrontZ - 0.2), glassCol, Enum.Material.Glass, true, 0.54)
		mPart("SkyBar_Handrail_F", Vector3.new(skyHalfW * 2, 0.28, 0.45), CFrame.new(0, skyY + railH + 0.12, skyFrontZ - 0.2), palette.BrassAccent, Enum.Material.Metal, true)
		local rGlowF = mPart("SkyBar_RailGlowF", Vector3.new(skyHalfW * 2 - 4.0, 0.18, 0.22), CFrame.new(0, skyY + 0.16, skyFrontZ - 0.55), sunsetAmber, Enum.Material.Neon, false, 0.14)
		addWarmLight(rGlowF, 26, 0.85, sunsetAmber)
		for _, sx in ipairs({ -skyHalfW + 0.2, skyHalfW - 0.2 }) do
			local tag = if sx < 0 then "L" else "R"
			local inward = if sx < 0 then 0.55 else -0.55
			mPart("SkyBar_GlassRail_" .. tag, Vector3.new(0.25, railH, skyD - 0.6), CFrame.new(sx, railY, skyMidZ), glassCol, Enum.Material.Glass, true, 0.54)
			mPart("SkyBar_Handrail_" .. tag, Vector3.new(0.45, 0.28, skyD), CFrame.new(sx, skyY + railH + 0.12, skyMidZ), palette.BrassAccent, Enum.Material.Metal, true)
			mPart("SkyBar_RailGlow" .. tag, Vector3.new(0.22, 0.18, skyD - 4.0), CFrame.new(sx + inward, skyY + 0.16, skyMidZ), roseGoldGlow, Enum.Material.Neon, false, 0.18)
		end
		for _, rx in ipairs({ -21.0, 21.0 }) do
			local tag = if rx < 0 then "BL" else "BR"
			mPart("SkyBar_GlassRail_" .. tag, Vector3.new(15.6, railH, 0.25), CFrame.new(rx, railY, skyBackZ + 0.2), glassCol, Enum.Material.Glass, true, 0.54)
			mPart("SkyBar_Handrail_" .. tag, Vector3.new(16.0, 0.28, 0.45), CFrame.new(rx, skyY + railH + 0.12, skyBackZ + 0.2), palette.BrassAccent, Enum.Material.Metal, true)
		end

		-- Helper for Aesthetic Glowing Tabletop Glass Candle Lanterns (cozy amber tabletop mood!)
		local function addTableLantern(lx: number, ly: number, lz: number, emitLight: boolean?): ()
			mPart("SkyLantern_Base", Vector3.new(0.58, 0.14, 0.58), CFrame.new(lx, ly + 0.07, lz), goldBright, Enum.Material.Metal, false)
			local flame = mPart("SkyLantern_Flame", Vector3.new(0.36, 0.52, 0.36), CFrame.new(lx, ly + 0.38, lz), fairyGold, Enum.Material.Neon, false, 0.05)
			mPart("SkyLantern_Glass", Vector3.new(0.56, 0.78, 0.56), CFrame.new(lx, ly + 0.46, lz), sunsetAmber, Enum.Material.Glass, false, 0.42)
			if emitLight then
				addWarmLight(flame, 22, 0.95, sunsetAmber)
			end
		end

		-- 4. Centerpiece Aesthetic Illuminated Fluted-Brass & Onyx SKY BAR Counter (Z = -10.5)
		local barFront = mPart("SkyBar_CounterFront", Vector3.new(16.4, 3.6, 2.2), CFrame.new(0, skyY + 1.8, -5.8), onyxCol, Enum.Material.Marble, true)
		mPart("SkyBar_CounterTopF", Vector3.new(17.4, 0.34, 3.0), CFrame.new(0, skyY + 3.72, -5.7), marbleWhite, Enum.Material.Marble, true)
		mPart("SkyBar_CounterGoldF", Vector3.new(17.6, 0.18, 3.2), CFrame.new(0, skyY + 3.50, -5.7), goldBright, Enum.Material.Metal, false)
		-- Luxury Warm Backlit Panel + Vertical Champagne-Brass Fluted Ribs across the Bar Front!
		local backlitPanel = mPart("SkyBar_BacklitPanel", Vector3.new(15.6, 2.5, 0.16), CFrame.new(0, skyY + 1.85, -4.64), sunsetAmber, Enum.Material.Neon, false, 0.24)
		addWarmLight(backlitPanel, 30, 1.15, sunsetAmber)
		for fIdx = -7, 7 do
			mPart("SkyBar_FluteRib", Vector3.new(0.22, 2.8, 0.26), CFrame.new(fIdx * 1.04, skyY + 1.85, -4.55), goldBright, Enum.Material.Metal, false)
		end
		-- Dual Aesthetic Warm Under-Bar + Rose-Gold Toe-Kick LED Glow Strips!
		local barStrip = mPart("SkyBar_UnderGlowF", Vector3.new(16.2, 0.22, 0.22), CFrame.new(0, skyY + 3.26, -4.48), fairyGold, Enum.Material.Neon, false, 0.06)
		addWarmLight(barStrip, 28, 1.05, sunsetAmber)
		local barKick = mPart("SkyBar_ToeKickGlow", Vector3.new(16.2, 0.20, 0.22), CFrame.new(0, skyY + 0.20, -4.52), roseGoldGlow, Enum.Material.Neon, false, 0.10)
		addWarmLight(barKick, 24, 0.90, roseGoldGlow)

		for _, sx in ipairs({ -7.4, 7.4 }) do
			mPart("SkyBar_CounterSide", Vector3.new(2.2, 3.6, 8.8), CFrame.new(sx, skyY + 1.8, -11.0), onyxCol, Enum.Material.Marble, true)
			mPart("SkyBar_CounterTopS", Vector3.new(3.0, 0.34, 9.6), CFrame.new(sx, skyY + 3.72, -11.0), marbleWhite, Enum.Material.Marble, true)
			local sGlow = mPart("SkyBar_SideGlow", Vector3.new(0.22, 0.22, 8.4), CFrame.new(sx + (if sx < 0 then -1.2 else 1.2), skyY + 3.22, -11.0), sunsetAmber, Enum.Material.Neon, false, 0.08)
			addWarmLight(sGlow, 24, 0.95, sunsetAmber)
		end
		mPart("SkyBar_FootRail", Vector3.new(16.8, 0.18, 0.18), CFrame.new(0, skyY + 0.72, -4.0), palette.BrassAccent, Enum.Material.Metal, false)

		-- Backlit Luxury Bottle Display Tower with Soft Warm Backlight Glow!
		mPart("SkyBar_BackShelfBase", Vector3.new(11.6, 3.2, 2.2), CFrame.new(0, skyY + 1.6, -15.0), onyxCol, Enum.Material.Marble, true)
		local bottleCols = {
			Color3.fromRGB(58, 214, 146),
			Color3.fromRGB(246, 178, 66),
			Color3.fromRGB(232, 76, 104),
			Color3.fromRGB(98, 186, 252),
			Color3.fromRGB(252, 212, 92),
		}
		for tierIdx = 1, 3 do
			local shelfY = skyY + 3.4 + (tierIdx - 1) * 2.1
			mPart("SkyBar_Shelf_" .. tierIdx, Vector3.new(11.2, 0.24, 1.4), CFrame.new(0, shelfY, -15.0), palette.BrassAccent, Enum.Material.Metal, false)
			local backStrip = mPart("SkyBar_ShelfBackGlow_" .. tierIdx, Vector3.new(10.8, 0.24, 0.18), CFrame.new(0, shelfY + 0.26, -15.7), sunsetAmber, Enum.Material.Neon, false, 0.08)
			if tierIdx == 2 then
				addWarmLight(backStrip, 28, 1.15, sunsetAmber)
			end
			for bIdx = -4, 4 do
				local bCol = bottleCols[((bIdx + 4 + tierIdx) % #bottleCols) + 1]
				mPart("SkyBar_Bottle", Vector3.new(0.45, 1.25, 0.45), CFrame.new(bIdx * 1.18, shelfY + 0.72, -15.0), bCol, Enum.Material.Glass, false, 0.2)
				mPart("SkyBar_BottleNeck", Vector3.new(0.18, 0.42, 0.18), CFrame.new(bIdx * 1.18, shelfY + 1.52, -15.0), goldBright, Enum.Material.Metal, false)
			end
		end
		local sbSign = mPart("SkyBar_HeaderSign", Vector3.new(13.6, 2.4, 0.35), CFrame.new(0, skyY + 10.6, -15.0), Color3.fromRGB(16, 18, 24), Enum.Material.SmoothPlastic, false)
		if sbSign then
			setArchMarqueeText(sbSign, "SKYLINE ROOFTOP BAR", "360° CITY PANORAMA • VIP LOUNGE", goldBright)
			-- Soft spatial rooftop lounge jazz/nightlife ambience (audible ONLY up on the Lv.15 Sky Bar!)
			local loungeSfx = Instance.new("Sound")
			loungeSfx.Name = "SkyBarLoungeAmbience"
			loungeSfx.SoundId = "rbxassetid://1837879082"
			loungeSfx.Looped = true
			loungeSfx.Volume = 0.22
			loungeSfx.RollOffMode = Enum.RollOffMode.InverseTapered
			loungeSfx.RollOffMinDistance = 14
			loungeSfx.RollOffMaxDistance = 48
			loungeSfx.Parent = sbSign
			loungeSfx:Play()
		end

		-- Sky Bar Master Bartender standing behind the marble bar counter + Chrome Cocktail Shaker!
		local bartendCF = hqCF * CFrame.new(0, skyY + 3.05, -9.8) * CFrame.Angles(0, math.pi, 0)
		local bartendRig = MafiaVisualBuilder.BuildWaiterRig("SkyBar_Bartender", false, 1.04, bartendCF)
		local bartendModel = bartendRig.Model
		bartendModel:SetAttribute("IsFriendlyRestaurantNPC", true)
		bartendRig.Root.Anchored = true
		for _, desc in ipairs(bartendModel:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
				if desc ~= bartendRig.Root then
					desc.Anchored = false
					desc.Massless = true
				end
			end
		end
		local rHandB = bartendModel:FindFirstChild("RightHand") or bartendModel:FindFirstChild("RightLowerArm")
		if rHandB and rHandB:IsA("BasePart") then
			local shaker = Instance.new("Part")
			shaker.Name = "CocktailShaker"
			shaker.Shape = Enum.PartType.Cylinder
			shaker.Size = Vector3.new(1.05, 0.38, 0.38)
			shaker.Color = Color3.fromRGB(220, 226, 236)
			shaker.Material = Enum.Material.Metal
			shaker.CanCollide = false; shaker.CanTouch = false; shaker.CanQuery = false; shaker.Massless = true
			shaker.CFrame = rHandB.CFrame * CFrame.new(0, 0.15, -0.3) * CFrame.Angles(0, 0, math.rad(75))
			shaker.Parent = bartendModel
			local sw = Instance.new("WeldConstraint")
			sw.Part0 = rHandB; sw.Part1 = shaker; sw.Parent = shaker
		end
		local bGui = Instance.new("BillboardGui")
		bGui.Size = UDim2.fromOffset(188, 24)
		bGui.StudsOffset = Vector3.new(0, 2.55, 0)
		bGui.MaxDistance = 42
		bGui.Parent = bartendRig.Head
		local bLbl = Instance.new("TextLabel")
		bLbl.Size = UDim2.fromScale(1, 1)
		bLbl.BackgroundColor3 = Color3.fromRGB(16, 17, 22)
		bLbl.BackgroundTransparency = 0.12
		bLbl.Font = Enum.Font.GothamBlack
		bLbl.Text = "🍸 SKY BAR MIXOLOGIST  •  [E]"
		bLbl.TextSize = 9
		bLbl.TextColor3 = Color3.fromRGB(255, 222, 118)
		bLbl.Parent = bGui
		Instance.new("UICorner", bLbl).CornerRadius = UDim.new(0, 5)
		local bSt = Instance.new("UIStroke")
		bSt.Color = goldBright; bSt.Thickness = 1.1; bSt.Parent = bLbl
		bartendModel.Parent = expFolder

		-- Ambient Rooftop VIP Lounge Guests admiring the 360-degree City Panorama!
		local skyGuests = {
			{ Name = "VIP Elena", Pos = Vector3.new(-16.5, skyY + 3.05, 4.8), Yaw = math.rad(165), Style = 2, Line = "What a skyline view!" },
			{ Name = "VIP Dante", Pos = Vector3.new(16.5, skyY + 3.05, 4.8), Yaw = math.rad(-165), Style = 5, Line = "Best Sky Bar in town!" },
			{ Name = "VIP Aria", Pos = Vector3.new(-3.6, skyY + 3.05, -0.8), Yaw = math.rad(15), Style = 7, Line = "Cheers to the Don! 🍸" },
		}
		for gIdx, gSpec in ipairs(skyGuests) do
			local gCF = hqCF * CFrame.new(gSpec.Pos) * CFrame.Angles(0, gSpec.Yaw, 0)
			local gRig = MafiaVisualBuilder.BuildCustomerRig("SkyBar_VIPGuest_" .. tostring(gIdx), gSpec.Style, 1.0, gCF)
			local gm = gRig.Model
			gm:SetAttribute("IsFriendlyRestaurantNPC", true)
			gRig.Root.Anchored = true
			for _, desc in ipairs(gm:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.CanCollide = false; desc.CanTouch = false; desc.CanQuery = false
					if desc ~= gRig.Root then desc.Anchored = false; desc.Massless = true end
				end
			end
			local gGui = Instance.new("BillboardGui")
			gGui.Size = UDim2.fromOffset(162, 22)
			gGui.StudsOffset = Vector3.new(0, 2.35, 0)
			gGui.MaxDistance = 36
			gGui.Parent = gRig.Head
			local gLbl = Instance.new("TextLabel")
			gLbl.Size = UDim2.fromScale(1, 1)
			gLbl.BackgroundColor3 = Color3.fromRGB(16, 17, 22)
			gLbl.BackgroundTransparency = 0.20
			gLbl.Font = Enum.Font.GothamBold
			gLbl.Text = gSpec.Name .. ": " .. gSpec.Line
			gLbl.TextSize = 9
			gLbl.TextColor3 = Color3.fromRGB(238, 228, 204)
			gLbl.Parent = gGui
			Instance.new("UICorner", gLbl).CornerRadius = UDim.new(0, 4)
			gm.Parent = expFolder
		end

		-- Interactive [E] Signature Skyline Cocktail Prompt right on the Bar Counter!
		if barFront then
			local drinkPrompt = Instance.new("ProximityPrompt")
			drinkPrompt.Name = "SkyBarCocktailPrompt"
			drinkPrompt.ActionText = "Order Skyline Signature Drink"
			drinkPrompt.ObjectText = "Rooftop Sky Bar (Free VIP Perk)"
			drinkPrompt.KeyboardKeyCode = Enum.KeyCode.E
			drinkPrompt.HoldDuration = 0.25
			drinkPrompt.MaxActivationDistance = 12
			drinkPrompt.RequiresLineOfSight = false
			drinkPrompt.Parent = barFront

			local drinkCooldowns: { [number]: number } = {}
			drinkPrompt.Triggered:Connect(function(plr: Player)
				local now = os.clock()
				if drinkCooldowns[plr.UserId] and (now - drinkCooldowns[plr.UserId]) < 15 then
					return
				end
				drinkCooldowns[plr.UserId] = now
				local ch = plr.Character
				local hum = if ch then ch:FindFirstChildOfClass("Humanoid") else nil
				if hum and hum.Health > 0 then
					hum.Health = math.min(hum.MaxHealth, hum.Health + 25)
					plr:SetAttribute("SkyBarSpeedBoostUntil", now + 45)
					local baseSpeed = hum.WalkSpeed
					if baseSpeed < 24 then
						hum.WalkSpeed = baseSpeed + 3
						task.delay(45, function()
							if hum.Parent and hum.Health > 0 and (plr:GetAttribute("SkyBarSpeedBoostUntil") or 0) <= os.clock() + 0.5 then
								hum.WalkSpeed = math.max(16, hum.WalkSpeed - 3)
							end
						end)
					end
				end
				local remotes = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes")
				local toast = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
				if toast and toast:IsA("RemoteEvent") then
					toast:FireClient(plr, "🍸 SKYLINE TOAST! Enjoy the 360° City View (+25 HP & 45s Speed Boost)!")
				end
			end)
		end

		-- Sit-Ready Luxury Brass & Velvet Barstools + Glowing Bar Lanterns!
		local function addSkyBarstool(bx: number, bz: number, lookZ: number): ()
			mPart("SkyBar_StoolBase", Vector3.new(0.22, 1.4, 1.4), CFrame.new(bx, skyY + 0.11, bz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
			mPart("SkyBar_StoolStem", Vector3.new(2.1, 0.24, 0.24), CFrame.new(bx, skyY + 1.15, bz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
			local seat = Instance.new("Seat")
			seat.Name = "SkyBar_StoolSeat"
			seat.Size = Vector3.new(1.8, 0.45, 1.8)
			seat.CFrame = CFrame.lookAt(hqCF:PointToWorldSpace(Vector3.new(bx, skyY + 2.35, bz)), hqCF:PointToWorldSpace(Vector3.new(bx, skyY + 2.35, lookZ)))
			seat.Color = velvetCol
			seat.Material = Enum.Material.Fabric
			seat.Anchored = true
			seat.CanCollide = true
			seat.Parent = expFolder
		end
		for _, bx in ipairs({ -6.0, -3.6, -1.2, 1.2, 3.6, 6.0 }) do
			addSkyBarstool(bx, -2.7, -6.2)
		end
		addTableLantern(-5.8, skyY + 3.9, -5.4, true)
		addTableLantern(0.0, skyY + 3.9, -5.4, true)
		addTableLantern(5.8, skyY + 3.9, -5.4, true)

		-- 5. Twin Aesthetic Moonlit VIP Sky Cabanas (East & West) + Glowing 2-Layer Firepit Tables + Panoramic Rail Counters!
		for _, side in ipairs({ -1, 1 }) do
			local lx = side * 19.6
			local tag = if side < 0 then "W" else "E"
			-- Warm Illuminated Obsidian Firepit Table with 2-Layer Amber + Gold Flame Core!
			mPart("SkyLounge_FireBase_" .. tag, Vector3.new(6.4, 1.9, 3.8), CFrame.new(lx, skyY + 0.95, -0.8), onyxCol, Enum.Material.Marble, true)
			mPart("SkyLounge_FireRim_" .. tag, Vector3.new(6.8, 0.22, 4.2), CFrame.new(lx, skyY + 1.95, -0.8), palette.BrassAccent, Enum.Material.Metal, false)
			local ember = mPart("SkyLounge_Ember_" .. tag, Vector3.new(4.2, 0.38, 1.6), CFrame.new(lx, skyY + 2.08, -0.8), Color3.fromRGB(255, 134, 48), Enum.Material.Neon, false, 0.06)
			mPart("SkyLounge_EmberCore_" .. tag, Vector3.new(2.8, 0.45, 0.9), CFrame.new(lx, skyY + 2.30, -0.8), fairyGold, Enum.Material.Neon, false, 0.14)
			addWarmLight(ember, 30, 1.25, sunsetAmber)

			-- Moonlit Cabana Open Timber & Brass Frame + Plush Velvet Sofa facing the City Skyline!
			mPart("SkyLounge_SofaBack_" .. tag, Vector3.new(9.6, 2.8, 1.1), CFrame.new(lx, skyY + 1.8, -7.8), velvetCol, Enum.Material.Fabric, true)
			mPart("SkyLounge_SofaBase_" .. tag, Vector3.new(10.0, 0.7, 3.5), CFrame.new(lx, skyY + 0.35, -6.1), onyxCol, Enum.Material.Marble, true)
			for _, offX in ipairs({ -2.8, 0.0, 2.8 }) do
				local sofaSeat = Instance.new("Seat")
				sofaSeat.Name = "SkyLounge_SofaSeat_" .. tag
				sofaSeat.Size = Vector3.new(2.8, 0.65, 2.8)
				sofaSeat.CFrame = CFrame.lookAt(hqCF:PointToWorldSpace(Vector3.new(lx + offX, skyY + 1.0, -6.0)), hqCF:PointToWorldSpace(Vector3.new(lx + offX, skyY + 1.0, 18.0)))
				sofaSeat.Color = velvetCol
				sofaSeat.Material = Enum.Material.Fabric
				sofaSeat.Anchored = true
				sofaSeat.CanCollide = true
				sofaSeat.Parent = expFolder
			end
			-- Sleek Cabana Canopy Frame + Glowing Warm Moroccan Golden Lantern Orb overhead!
			for _, cxOff in ipairs({ -4.8, 4.8 }) do
				mPart("SkyCabana_Post_" .. tag, Vector3.new(0.45, 9.2, 0.45), CFrame.new(lx + cxOff, skyY + 4.6, -8.2), palette.BrassAccent, Enum.Material.Metal, false)
				mPart("SkyCabana_PostF_" .. tag, Vector3.new(0.45, 9.2, 0.45), CFrame.new(lx + cxOff, skyY + 4.6, -3.4), palette.BrassAccent, Enum.Material.Metal, false)
			end
			mPart("SkyCabana_Top_" .. tag, Vector3.new(10.4, 0.35, 5.4), CFrame.new(lx, skyY + 9.2, -5.8), teakCol, Enum.Material.Wood, false)
			mPart("SkyCabana_Chain_" .. tag, Vector3.new(0.14, 1.2, 0.14), CFrame.new(lx, skyY + 8.5, -5.8), palette.BrassAccent, Enum.Material.Metal, false)
			local orbLantern = mPart("SkyCabana_Orb_" .. tag, Vector3.new(1.35, 1.35, 1.35), CFrame.new(lx, skyY + 7.6, -5.8), fairyGold, Enum.Material.Neon, false, 0.05, Enum.PartType.Ball)
			addWarmLight(orbLantern, 30, 1.25, sunsetAmber)

			-- Front Panoramic Bar-Height Glass Viewing Counter, Barstools & Glowing Table Lanterns!
			mPart("SkyView_RailTable_" .. tag, Vector3.new(11.0, 0.28, 2.0), CFrame.new(lx, skyY + 3.65, skyFrontZ - 1.7), onyxCol, Enum.Material.Marble, true)
			mPart("SkyView_RailLeg1_" .. tag, Vector3.new(0.32, 3.6, 0.32), CFrame.new(lx - 4.4, skyY + 1.8, skyFrontZ - 1.7), palette.BrassAccent, Enum.Material.Metal, false)
			mPart("SkyView_RailLeg2_" .. tag, Vector3.new(0.32, 3.6, 0.32), CFrame.new(lx + 4.4, skyY + 1.8, skyFrontZ - 1.7), palette.BrassAccent, Enum.Material.Metal, false)
			addSkyBarstool(lx - 2.3, skyFrontZ - 3.6, skyFrontZ + 6.0)
			addSkyBarstool(lx + 2.3, skyFrontZ - 3.6, skyFrontZ + 6.0)
			addTableLantern(lx, skyY + 3.8, skyFrontZ - 1.7, true)
		end

		-- 6. AESTHETIC NIGHTTIME CRISSCROSSING FAIRY STRING-LIGHT GARLANDS (WITH CABLES!) & TWILIGHT-VIOLET COLUMN UPLIGHTS!
		local canopyY = 123.5
		local colX = 26.8
		local colFrontZ = 7.8
		local colBackZ = -29.8
		for _, sx in ipairs({ -colX, colX }) do
			for _, sz in ipairs({ colBackZ, colFrontZ }) do
				-- Sculpted Art-Deco Marble & Gold Corner Columns with Subtle Twilight-Lavender Uplight Glow!
				mPart("SkyCanopy_Col", Vector3.new(15.6, 2.2, 2.2), CFrame.new(sx, skyY + 7.8, sz) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, true, nil, Enum.PartType.Cylinder)
				mPart("SkyCanopy_ColCap", Vector3.new(3.0, 0.85, 3.0), CFrame.new(sx, canopyY - 0.5, sz), palette.BrassAccent, Enum.Material.Metal, false)
				local upLamp = mPart("SkyCanopy_TwilightUplight", Vector3.new(2.8, 0.38, 2.8), CFrame.new(sx, skyY + 0.35, sz), twilightViolet, Enum.Material.Neon, false, 0.14)
				addWarmLight(upLamp, 28, 1.15, twilightViolet)
				-- Sleek Art-Deco Corner Finial Spires above the Open Crown!
				mPart("Lv14_CornerTowerBase", Vector3.new(5.0, 7.6, 5.0), CFrame.new(sx, canopyY + 4.8, sz), marbleWhite, Enum.Material.Marble, false)
				mPart("Lv14_CornerTowerBand", Vector3.new(5.6, 0.85, 5.6), CFrame.new(sx, canopyY + 8.9, sz), palette.BrassAccent, Enum.Material.Metal, false)
				local cSpire = mPart("Lv14_CornerSpire", Vector3.new(8.2, 1.9, 1.9), CFrame.new(sx, canopyY + 13.4, sz) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
				addWarmLight(cSpire, 24, 0.85, fairyGold)
			end
		end

		-- Crisscrossing Warm Fairy String-Light Garlands with Visible Dark-Bronze String Cables & Rich Golden Pools!
		local function addFairyStrand(pA: Vector3, pB: Vector3, sag: number, bulbCount: number): ()
			local prevPos = pA
			for i = 1, bulbCount + 1 do
				local t = i / (bulbCount + 1)
				local pos = pA:Lerp(pB, t) - Vector3.new(0, math.sin(t * math.pi) * sag, 0)
				local segVec = pos - prevPos
				local segLen = segVec.Magnitude
				if segLen > 0.2 then
					local mid = (prevPos + pos) * 0.5
					mPart("SkyFairyWire", Vector3.new(0.10, 0.10, segLen), CFrame.lookAt(mid, pos), darkSteel, Enum.Material.Metal, false)
				end
				if i <= bulbCount then
					local bulb = mPart("SkyFairyBulb", Vector3.new(0.68, 0.68, 0.68), CFrame.new(pos - Vector3.new(0, 0.36, 0)), fairyGold, Enum.Material.Neon, false, 0.04, Enum.PartType.Ball)
					if i == math.ceil(bulbCount * 0.28) or i == math.ceil(bulbCount * 0.50) or i == math.ceil(bulbCount * 0.72) then
						addWarmLight(bulb, 34, 1.15, sunsetAmber)
					end
				end
				prevPos = pos
			end
		end
		local strandY = canopyY - 1.1
		addFairyStrand(Vector3.new(-colX, strandY, colFrontZ), Vector3.new(colX, strandY, colBackZ), 2.5, 9)
		addFairyStrand(Vector3.new(colX, strandY, colFrontZ), Vector3.new(-colX, strandY, colBackZ), 2.5, 9)
		addFairyStrand(Vector3.new(-colX, strandY, 0.5), Vector3.new(colX, strandY, 0.5), 1.9, 9)
		addFairyStrand(Vector3.new(-colX, strandY, -16.0), Vector3.new(colX, strandY, -16.0), 1.9, 9)

		-- Open-Air Art-Deco Perimeter Frame + Grounded Sweeping Crown Arch Buttresses & Golden Palace Dome!
		mPart("SkyCanopy_BeamF", Vector3.new(colX * 2 + 2.4, 1.8, 2.2), CFrame.new(0, canopyY, colFrontZ), marbleWhite, Enum.Material.Marble, false)
		mPart("SkyCanopy_BeamB", Vector3.new(colX * 2 + 2.4, 1.8, 2.2), CFrame.new(0, canopyY, colBackZ), marbleWhite, Enum.Material.Marble, false)
		mPart("SkyCanopy_BeamL", Vector3.new(2.2, 1.8, (colFrontZ - colBackZ) + 2.4), CFrame.new(-colX, canopyY, (colFrontZ + colBackZ) * 0.5), marbleWhite, Enum.Material.Marble, false)
		mPart("SkyCanopy_BeamR", Vector3.new(2.2, 1.8, (colFrontZ - colBackZ) + 2.4), CFrame.new(colX, canopyY, (colFrontZ + colBackZ) * 0.5), marbleWhite, Enum.Material.Marble, false)
		mPart("SkyCanopy_GoldTrimF", Vector3.new(colX * 2 + 3.2, 0.65, 2.6), CFrame.new(0, canopyY + 1.15, colFrontZ), goldBright, Enum.Material.Metal, false)

		-- 4 Sweeping Golden Crown Arch Buttress Ribs connecting Perimeter Canopy Beams seamlessly into the Central Dome!
		local domeMidZ = -11.0
		local domeDeckY = canopyY + 2.2
		mPart("SkyCanopy_CrossBeamX", Vector3.new(colX * 2, 1.4, 2.6), CFrame.new(0, canopyY + 0.8, domeMidZ), marbleWhite, Enum.Material.Marble, false)
		mPart("SkyCanopy_CrossBeamZ", Vector3.new(2.6, 1.4, colFrontZ - colBackZ), CFrame.new(0, canopyY + 0.8, (colFrontZ + colBackZ) * 0.5), marbleWhite, Enum.Material.Marble, false)
		mPart("SkyCanopy_DomeBase", Vector3.new(28.0, 2.2, 24.0), CFrame.new(0, domeDeckY, domeMidZ), marbleWhite, Enum.Material.Marble, false)
		mPart("SkyCanopy_DomeBaseGold", Vector3.new(29.0, 0.65, 25.0), CFrame.new(0, domeDeckY + 1.3, domeMidZ), goldBright, Enum.Material.Metal, false)
		for _, ribCorner in ipairs({
			Vector3.new(-colX, canopyY + 1.2, colFrontZ),
			Vector3.new(colX, canopyY + 1.2, colFrontZ),
			Vector3.new(-colX, canopyY + 1.2, colBackZ),
			Vector3.new(colX, canopyY + 1.2, colBackZ),
		}) do
			local targetTop = Vector3.new(0, domeDeckY + 3.6, domeMidZ)
			local ribMid = (ribCorner + targetTop) * 0.5
			local ribLen = (targetTop - ribCorner).Magnitude
			mPart("SkyCanopy_CrownButtress", Vector3.new(1.1, 1.4, ribLen), CFrame.lookAt(ribMid, targetTop), goldBright, Enum.Material.Metal, false)
		end
		-- Grounded Classical Ribbed Golden Palace Dome sitting FLUSH atop SkyCanopy_DomeBase (ZERO floating!)
		buildClassicalDome("TopPalace_GrandDome", 0, domeDeckY + 1.1, domeMidZ, 11.4, 4.0, true)

		local crownBeacon = mPart("Lv15_SupremeStarOrb", Vector3.new(3.8, 3.8, 3.8), CFrame.new(0, domeDeckY + 31.5, domeMidZ), fairyGold, Enum.Material.Neon, false, 0.08, Enum.PartType.Ball)
		addWarmLight(crownBeacon, 34, 1.1, fairyGold)
		mPart("Lv15_SupremeHaloRing", Vector3.new(0.75, 10.4, 10.4), CFrame.new(0, domeDeckY + 28.6, domeMidZ) * CFrame.Angles(0, 0, math.rad(90)), goldBright, Enum.Material.Neon, false, 0.2, Enum.PartType.Cylinder)

		-- Single Clean Supreme Lv.15 Marquee Mounted on the Elevated Sky Canopy Beam!
		local sign15 = mPart("Lv15_SupremeCrestMarquee", Vector3.new(44.0, 6.8, 0.7), CFrame.new(0, canopyY + 4.8, colFrontZ + 1.5), Color3.fromRGB(16, 18, 22), Enum.Material.SmoothPlastic, false)
		if sign15 then
			setArchMarqueeText(sign15, "★ " .. palette.BrandTitle .. " ★", "LV.15 MAX • GRAND PALACE & ROOFTOP SKY BAR", goldBright)
		end

		for _, tx in ipairs({ -22.5, 22.5 }) do
			mPart("Lv15_TriumphColumn", Vector3.new(21.6, 2.6, 2.6), CFrame.new(tx, 11.4, 30.0) * CFrame.Angles(0, 0, math.rad(90)), goldBright, Enum.Material.Metal, true, nil, Enum.PartType.Cylinder)
			mPart("Lv15_TriumphOrb", Vector3.new(3.2, 3.2, 3.2), CFrame.new(tx, 23.4, 30.0), fairyGold, Enum.Material.Neon, false, nil, Enum.PartType.Ball)
		end
	end

	local bp = baseModel:FindFirstChild("BasePivot")
	if bp and bp:IsA("BasePart") then
		expFolder:SetAttribute("BaseWidth", 336)
		expFolder:SetAttribute("BaseDepth", 288)
	end

	expFolder.Parent = hq
	DayNightService.ApplyLightsToSubtree(expFolder)
	SeatService.RefreshModel(hq, true)
	CourierAlcoveBuilder.BuildRearKitchenAlcove(baseModel, hq, slot, tier)

	local actualW = math.floor((maxX - minX) * 10 + 0.5) / 10
	local actualH = math.floor((maxY - minY) * 10 + 0.5) / 10
	local actualD = math.floor((maxZ - minZ) * 10 + 0.5) / 10
	hq:SetAttribute("PhysicalTier", tier)
	hq:SetAttribute("PhysicalWidth", actualW)
	hq:SetAttribute("PhysicalHeight", actualH)
	hq:SetAttribute("PhysicalDepth", actualD)

	return {
		Tier = tier,
		PartCount = partCount,
		BoundsViolations = boundsViolations,
		Width = actualW,
		Height = actualH,
		Depth = actualD,
	}
end

-- =========================================================================
-- FRONT WOOD RESTAURANT WITH ROOF (FrontDiningPlaza — Levels 1 to 15!)
-- Progressively upgrades & widens the covered wooden outdoor dining restaurant
-- in front of RestaurantHQ so a higher-level restaurant looks bigger & seats more customers!
-- =========================================================================
function RestaurantExpansionBuilder.BuildFrontWoodPavilion(baseModel: Model, slot: string, restaurantLevel: number): ()
	local bp = baseModel:FindFirstChild("BasePivot")
	local plaza = baseModel:FindFirstChild("FrontDiningPlaza")
	if not bp or not bp:IsA("BasePart") or not plaza then
		return
	end

	local tier = math.clamp(math.floor(restaurantLevel or 1), 1, RestaurantExpansionConfig.MAX_PHYSICAL_TIER)
	local palette = SLOT_PALETTES[slot] or SLOT_PALETTES.East
	local bCF = bp.CFrame

	local oldRoofs = plaza:FindFirstChild("PergolaPavilionRoofs")
	if oldRoofs then
		oldRoofs:Destroy()
	end
	local roofFolder = Instance.new("Folder")
	roofFolder.Name = "PergolaPavilionRoofs"
	roofFolder:SetAttribute("PavilionLevel", tier)

	local cedarWood = Color3.fromRGB(134, 86, 48)
	local richTimber = Color3.fromRGB(88, 56, 34) -- Option A: Rich Warm Walnut/Cedar Timber (replaces pale ivory wood fascia/posts!)
	local deckWood = Color3.fromRGB(128, 84, 50) -- Option A: Unified Warm Cedar Planks across Inner, Veranda & Royal Wing decks
	local plinthStone = Color3.fromRGB(132, 122, 108) -- Dark Cobblestone Masonry Foundation Plinth
	local limestoneCoping = Color3.fromRGB(206, 196, 178) -- Warm Limestone Coping Curb & Promenade Entry Step
	local soffitWood = Color3.fromRGB(148, 102, 62)
	local roofShingle = if tier >= 15 then Color3.fromRGB(184, 134, 42) else Color3.fromRGB(58, 42, 32)
	local slateRoof = palette.RoofColor
	local brassCol = if tier >= 13 then Color3.fromRGB(238, 192, 72) else palette.BrassAccent
	local skylightCol = Color3.fromRGB(186, 214, 236)
	local lanternGlow = Color3.fromRGB(255, 188, 106) -- Candlelit Bistro: warm Candle Gold!
	local darkIron = Color3.fromRGB(34, 38, 44)
	local hedgeGreen = Color3.fromRGB(48, 96, 52)

	-- Option A: Lift & unify starter DiningTerraceDeck planks cleanly onto stone masonry plinth (top Y = +0.54 -> 0.15 studs clear of courtyard paths, ZERO Z-fighting!)
	for _, child in ipairs(plaza:GetChildren()) do
		if child:IsA("BasePart") and child.Name == "DiningTerraceDeck" then
			local origRel = child:GetAttribute("OrigPavilionRelPos")
			local origSz = child:GetAttribute("OrigPavilionSize")
			if typeof(origRel) ~= "Vector3" then
				origRel = bCF:PointToObjectSpace(child.Position)
				child:SetAttribute("OrigPavilionRelPos", origRel)
			end
			if typeof(origSz) ~= "Vector3" then
				origSz = child.Size
				child:SetAttribute("OrigPavilionSize", origSz)
			end
			child.Size = Vector3.new((origSz :: Vector3).X, 0.24, (origSz :: Vector3).Z)
			child.CFrame = bCF * CFrame.new((origRel :: Vector3).X, 0.42, (origRel :: Vector3).Z)
			child.Color = deckWood
			child.Material = Enum.Material.WoodPlanks
		end
	end

	local function rPart(
		prefix: string,
		name: string,
		sz: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		transp: number?,
		collide: boolean?,
		shape: Enum.PartType?
	): Part
		local part = Instance.new("Part")
		part.Name = prefix .. name
		part.Size = sz
		part.CFrame = bCF * relCF
		part.Color = col
		part.Material = mat
		if shape then
			part.Shape = shape
		end
		part.Anchored = true
		part.CanCollide = if collide == nil then true else collide
		part.CanTouch = false
		part.CanQuery = false
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		if transp then
			part.Transparency = transp
		end
		part.Parent = roofFolder
		return part
	end

	local function addGlow(parent: BasePart, range: number, brightness: number): ()
		local pl = Instance.new("PointLight")
		pl.Color = lanternGlow
		pl.Range = math.min(range, 32)
		pl.Brightness = math.min(brightness, 0.88)
		pl.Shadows = false
		pl.Parent = parent
	end

	local function buildWoodDiningTable(tag: string, tx: number, tz: number, isVIP: boolean): ()
		local topCol = if isVIP then Color3.fromRGB(162, 110, 62) else cedarWood
		local seatCol = if isVIP then Color3.fromRGB(132, 34, 40) else palette.SeatLeather
		rPart(tag, "Pedestal", Vector3.new(1.1, 2.5, 1.1), CFrame.new(tx, 1.72, tz), darkIron, Enum.Material.Metal, nil, true)
		rPart(tag, "Foot", Vector3.new(2.2, 0.16, 2.2), CFrame.new(tx, 0.60, tz), brassCol, Enum.Material.Metal, nil, false)
		rPart(tag, "WoodTop", Vector3.new(4.8, 0.36, 4.0), CFrame.new(tx, 3.06, tz), topCol, Enum.Material.Wood, nil, true)
		if isVIP then
			rPart(tag, "BrassRim", Vector3.new(5.0, 0.16, 4.2), CFrame.new(tx, 3.06, tz), brassCol, Enum.Material.Metal, nil, false)
			local candle = rPart(tag, "TableLantern", Vector3.new(0.45, 0.75, 0.45), CFrame.new(tx, 3.60, tz), lanternGlow, Enum.Material.Neon, 0.1, false)
			addGlow(candle, 12, 0.7)
		end
		for _, dz in ipairs({ -3.1, 3.1 }) do
			local faceIn = if dz > 0 then math.rad(180) else 0
			local sCF = CFrame.new(tx, 0.40, tz + dz) * CFrame.Angles(0, faceIn, 0)
			rPart(tag, "ChairBase", Vector3.new(2.1, 1.5, 2.0), sCF * CFrame.new(0, 0.85, 0), richTimber, Enum.Material.Wood, nil, false)
			rPart(tag, "ChairCushion", Vector3.new(2.15, 0.32, 2.05), sCF * CFrame.new(0, 1.72, 0), seatCol, Enum.Material.Leather, nil, false)
			rPart(tag, "ChairBack", Vector3.new(2.15, 1.85, 0.34), sCF * CFrame.new(0, 2.65, -0.86), richTimber, Enum.Material.Wood, nil, false)
		end
	end

	local function buildPitchedWoodRoof(
		tag: string,
		cx: number,
		cz: number,
		w: number,
		dLen: number,
		eaveY: number,
		roofMat: Enum.Material,
		roofCol: Color3
	): ()
		-- Cedar Timber Fascia Beam Ring
		rPart(tag, "FasciaF", Vector3.new(w + 1.4, 1.35, 0.95), CFrame.new(cx, eaveY + 0.55, cz + dLen * 0.5), richTimber, Enum.Material.Wood, nil, false)
		rPart(tag, "FasciaB", Vector3.new(w + 1.4, 1.35, 0.95), CFrame.new(cx, eaveY + 0.55, cz - dLen * 0.5), richTimber, Enum.Material.Wood, nil, false)
		rPart(tag, "FasciaL", Vector3.new(0.95, 1.35, dLen + 1.4), CFrame.new(cx - w * 0.5, eaveY + 0.55, cz), richTimber, Enum.Material.Wood, nil, false)
		rPart(tag, "FasciaR", Vector3.new(0.95, 1.35, dLen + 1.4), CFrame.new(cx + w * 0.5, eaveY + 0.55, cz), richTimber, Enum.Material.Wood, nil, false)

		-- Brushed Brass Eave Trim
		rPart(tag, "BrassF", Vector3.new(w + 1.8, 0.34, 1.18), CFrame.new(cx, eaveY + 1.24, cz + dLen * 0.5), brassCol, Enum.Material.Metal, nil, false)
		rPart(tag, "BrassB", Vector3.new(w + 1.8, 0.34, 1.18), CFrame.new(cx, eaveY + 1.24, cz - dLen * 0.5), brassCol, Enum.Material.Metal, nil, false)
		rPart(tag, "BrassL", Vector3.new(1.18, 0.34, dLen + 1.8), CFrame.new(cx - w * 0.5, eaveY + 1.24, cz), brassCol, Enum.Material.Metal, nil, false)
		rPart(tag, "BrassR", Vector3.new(1.18, 0.34, dLen + 1.8), CFrame.new(cx + w * 0.5, eaveY + 1.24, cz), brassCol, Enum.Material.Metal, nil, false)

		-- Solid Pitched Wood & Shingle Roof Slopes + Warm Cedar Plank Ceiling Soffit
		local slopeW = w * 0.45
		local pitchRad = math.rad(12)
		local roofMidY = eaveY + 2.45
		rPart(tag, "RoofSlopeL", Vector3.new(slopeW, 0.68, dLen + 1.8), CFrame.new(cx - w * 0.27, roofMidY, cz) * CFrame.Angles(0, 0, pitchRad), roofCol, roofMat, nil, true)
		rPart(tag, "RoofSlopeR", Vector3.new(slopeW, 0.68, dLen + 1.8), CFrame.new(cx + w * 0.27, roofMidY, cz) * CFrame.Angles(0, 0, -pitchRad), roofCol, roofMat, nil, true)
		rPart(tag, "CedarSoffitL", Vector3.new(slopeW - 0.6, 0.30, dLen - 0.4), CFrame.new(cx - w * 0.27, roofMidY - 0.44, cz) * CFrame.Angles(0, 0, pitchRad), soffitWood, Enum.Material.WoodPlanks, nil, false)
		rPart(tag, "CedarSoffitR", Vector3.new(slopeW - 0.6, 0.30, dLen - 0.4), CFrame.new(cx + w * 0.27, roofMidY - 0.44, cz) * CFrame.Angles(0, 0, -pitchRad), soffitWood, Enum.Material.WoodPlanks, nil, false)

		-- Center Frosted Skylight Ridge & Illuminated Cedar/Brass Ridge Beam
		rPart(tag, "Skylight", Vector3.new(w * 0.18, 0.36, dLen + 0.6), CFrame.new(cx, eaveY + 4.35, cz), skylightCol, Enum.Material.Glass, 0.36, true)
		local ridge = rPart(tag, "RidgeCap", Vector3.new(1.3, 0.72, dLen + 2.4), CFrame.new(cx, eaveY + 4.78, cz), brassCol, Enum.Material.Metal, nil, false)
		addGlow(ridge, 46, 1.35)

		-- Carved Cedar Gable Ends
		rPart(tag, "GableLowF", Vector3.new(w * 0.86, 2.2, 0.6), CFrame.new(cx, eaveY + 2.25, cz + dLen * 0.49), cedarWood, Enum.Material.Wood, nil, false)
		rPart(tag, "GableLowB", Vector3.new(w * 0.86, 2.2, 0.6), CFrame.new(cx, eaveY + 2.25, cz - dLen * 0.49), cedarWood, Enum.Material.Wood, nil, false)
		rPart(tag, "GableHighF", Vector3.new(w * 0.42, 1.5, 0.6), CFrame.new(cx, eaveY + 3.70, cz + dLen * 0.49), richTimber, Enum.Material.Wood, nil, false)
		rPart(tag, "GableHighB", Vector3.new(w * 0.42, 1.5, 0.6), CFrame.new(cx, eaveY + 3.70, cz - dLen * 0.49), richTimber, Enum.Material.Wood, nil, false)
	end

	for _, side in ipairs({ -1, 1 }) do
		local sideTag = if side < 0 then "LeftWoodRest_" else "RightWoodRest_"
		local innerCX = side * 58.0
		local innerCZ = 62.0
		local innerW = 54.4
		local innerD = 62.4
		local topY = 11.4

		-- Option A: Grounded Dark Cobblestone Masonry Plinth + Limestone Coping Curb + Inner Promenade Entry Step!
		local innerEdge = 30.2
		local mainOuterEdge = if tier >= 5 then 127.8 else 85.8
		local curbW = mainOuterEdge - innerEdge
		local curbCX = side * ((innerEdge + mainOuterEdge) * 0.5)
		local curbD = 64.0
		rPart(sideTag, "StonePlinth", Vector3.new(curbW + 0.4, 0.26, curbD + 0.4), CFrame.new(curbCX, 0.27, innerCZ), plinthStone, Enum.Material.Cobblestone, nil, true)
		rPart(sideTag, "CopingF", Vector3.new(curbW + 0.2, 0.20, 1.1), CFrame.new(curbCX, 0.45, 93.45), limestoneCoping, Enum.Material.Limestone, nil, true)
		rPart(sideTag, "CopingB", Vector3.new(curbW + 0.2, 0.20, 1.1), CFrame.new(curbCX, 0.45, 30.55), limestoneCoping, Enum.Material.Limestone, nil, true)
		rPart(sideTag, "CopingInN", Vector3.new(1.1, 0.20, 21.0), CFrame.new(side * (innerEdge + 0.55), 0.45, 40.5), limestoneCoping, Enum.Material.Limestone, nil, true)
		rPart(sideTag, "CopingInS", Vector3.new(1.1, 0.20, 21.0), CFrame.new(side * (innerEdge + 0.55), 0.45, 83.5), limestoneCoping, Enum.Material.Limestone, nil, true)
		rPart(sideTag, "EntryStep", Vector3.new(2.2, 0.16, 22.4), CFrame.new(side * 29.0, 0.35, innerCZ), limestoneCoping, Enum.Material.Limestone, nil, true)
		if tier >= 12 then
			-- Keep walkway open into Royal Outer Wing (Z = 35..89) with crisp stone end returns at Z = 30..35 & 89..94
			rPart(sideTag, "CopingOutN", Vector3.new(1.1, 0.20, 5.2), CFrame.new(side * (mainOuterEdge - 0.55), 0.45, 32.6), limestoneCoping, Enum.Material.Limestone, nil, true)
			rPart(sideTag, "CopingOutS", Vector3.new(1.1, 0.20, 5.2), CFrame.new(side * (mainOuterEdge - 0.55), 0.45, 91.4), limestoneCoping, Enum.Material.Limestone, nil, true)
		else
			rPart(sideTag, "CopingOut", Vector3.new(1.1, 0.20, curbD), CFrame.new(side * (mainOuterEdge - 0.55), 0.45, innerCZ), limestoneCoping, Enum.Material.Limestone, nil, true)
		end

		-- Stone Column Plinths on Inner Terrace Corners (All Levels — harmonized with dark cobblestone plinth + limestone cap)
		for _, sx in ipairs({ -innerW * 0.47, innerW * 0.47 }) do
			for _, sz in ipairs({ -innerD * 0.47, innerD * 0.47 }) do
				rPart(sideTag, "CornerPlinth", Vector3.new(2.5, 2.1, 2.5), CFrame.new(innerCX + sx, 1.55, innerCZ + sz), plinthStone, Enum.Material.Cobblestone, nil, false)
				rPart(sideTag, "CornerPlinthCap", Vector3.new(2.75, 0.24, 2.75), CFrame.new(innerCX + sx, 2.66, innerCZ + sz), limestoneCoping, Enum.Material.Limestone, nil, false)
			end
		end

		if tier == 1 then
			-- LEVEL 1: Starter Open Cedar Pergola with Timber Rafters & Warm Bistro Bulbs
			rPart(sideTag, "StarterBeamF", Vector3.new(innerW, 1.0, 0.8), CFrame.new(innerCX, topY + 0.4, innerCZ + innerD * 0.5), cedarWood, Enum.Material.Wood, nil, false)
			rPart(sideTag, "StarterBeamB", Vector3.new(innerW, 1.0, 0.8), CFrame.new(innerCX, topY + 0.4, innerCZ - innerD * 0.5), cedarWood, Enum.Material.Wood, nil, false)
			for rz = 36, 88, 13 do
				rPart(sideTag, "OpenRafter", Vector3.new(innerW - 1.0, 0.55, 0.55), CFrame.new(innerCX, topY + 0.65, rz), soffitWood, Enum.Material.WoodPlanks, nil, false)
				rPart(sideTag, "BistroBulb", Vector3.new(0.75, 0.75, 0.75), CFrame.new(innerCX, topY + 0.05, rz), lanternGlow, Enum.Material.Neon, 0.08, false, Enum.PartType.Ball)
			end
		else
			-- LEVEL 2+: Full Pitched Cedar & Shingle Wood Restaurant Roof over Entire 54x62 Terrace!
			buildPitchedWoodRoof(sideTag .. "Inner_", innerCX, innerCZ, innerW, innerD, topY, Enum.Material.WoodPlanks, roofShingle)
		end

		-- ALL LEVELS (LV.1-15): Warm Hanging Bistro Pavilion Lanterns (smooth 30-stud Candle Gold overlap!)
		for _, lz in ipairs({ 43.0, 62.0, 81.0 }) do
			rPart(sideTag, "LanternCord", Vector3.new(0.16, 2.0, 0.16), CFrame.new(innerCX, topY - 0.6, lz), darkIron, Enum.Material.Metal, nil, false)
			rPart(sideTag, "LanternCap", Vector3.new(1.55, 0.24, 1.55), CFrame.new(innerCX, topY - 1.35, lz), brassCol, Enum.Material.Metal, nil, false)
			local lant = rPart(sideTag, "WarmLantern", Vector3.new(1.35, 1.85, 1.35), CFrame.new(innerCX, topY - 2.25, lz), lanternGlow, Enum.Material.Neon, 0.12, false)
			addGlow(lant, 30, 0.78)
		end

		-- LEVEL 3+: Carved Cedar Host & Appetizer Bar Counter
		if tier >= 3 then
			local barX = side * 34.8
			rPart(sideTag, "HostBarBody", Vector3.new(3.4, 3.2, 9.6), CFrame.new(barX, 2.0, 36.8), cedarWood, Enum.Material.Wood, nil, true)
			rPart(sideTag, "HostBarTop", Vector3.new(4.0, 0.34, 10.2), CFrame.new(barX, 3.75, 36.8), brassCol, Enum.Material.WoodPlanks, nil, true)
			rPart(sideTag, "EspressoMachine", Vector3.new(1.8, 1.6, 2.2), CFrame.new(barX, 4.7, 35.0), brassCol, Enum.Material.Metal, nil, false)
		end

		-- LEVEL 4+: Cedar Planter Boxes & Decorative Gable Crest Trim
		if tier >= 4 then
			for _, pz in ipairs({ 31.6, 92.4 }) do
				rPart(sideTag, "CedarPlanter", Vector3.new(18.0, 1.8, 2.2), CFrame.new(innerCX, 1.3, pz), richTimber, Enum.Material.Wood, nil, true)
				rPart(sideTag, "BoxwoodHedge", Vector3.new(17.2, 1.6, 1.7), CFrame.new(innerCX, 2.7, pz), hedgeGreen, Enum.Material.Grass, nil, false)
			end
		end

		-- LEVEL 5+: EXPANDED COVERED SIDE WOOD VERANDA (X = +/-85..+/-127, +6 Wood Tables at Lv.5 & +6 at Lv.9!)
		if tier >= 5 then
			local midCX = side * 106.0
			local midW = 42.0
			local midD = 60.0
			local midTag = sideTag .. "Veranda_"

			-- Seamless Flush Cedar Plank Deck (top Y = +0.54, matching lifted DiningTerraceDeck & framed by Limestone Coping!)
			rPart(midTag, "WoodDeck", Vector3.new(midW + 0.8, 0.24, 62.0), CFrame.new(midCX, 0.42, innerCZ), deckWood, Enum.Material.WoodPlanks, nil, true)

			-- Heavy Cedar Support Columns (clear of all table & chair lanes!)
			for _, px in ipairs({ side * 87.0, side * 125.0 }) do
				for _, pz in ipairs({ 33.0, 52.0, 72.0, 91.0 }) do
					rPart(midTag, "Plinth", Vector3.new(2.2, 1.75, 2.2), CFrame.new(px, 1.40, pz), plinthStone, Enum.Material.Cobblestone, nil, false)
					rPart(midTag, "PlinthCap", Vector3.new(2.45, 0.22, 2.45), CFrame.new(px, 2.34, pz), limestoneCoping, Enum.Material.Limestone, nil, false)
					rPart(midTag, "CedarPost", Vector3.new(1.5, 10.6, 1.5), CFrame.new(px, 6.2, pz), richTimber, Enum.Material.Wood, nil, true)
					if tier >= 8 then
						rPart(midTag, "BrassCap", Vector3.new(1.9, 0.55, 1.9), CFrame.new(px, 11.2, pz), brassCol, Enum.Material.Metal, nil, false)
					end
				end
			end

			buildPitchedWoodRoof(midTag, midCX, innerCZ, midW, midD, 11.0, Enum.Material.Slate, slateRoof)

			-- Lv.5+: Column A Handcrafted Wood Dining Tables (X = +/-98, Z = 43, 62, 81) + Warm Hanging Veranda Lanterns
			for _, tz in ipairs({ 43.0, 62.0, 81.0 }) do
				buildWoodDiningTable(midTag .. "TblA_" .. tostring(tz) .. "_", side * 98.0, tz, tier >= 8)
				rPart(midTag, "LanternCord_" .. tostring(tz), Vector3.new(0.14, 1.8, 0.14), CFrame.new(midCX, 10.3, tz), darkIron, Enum.Material.Metal, nil, false)
				local vLant = rPart(midTag, "WarmLantern_" .. tostring(tz), Vector3.new(1.25, 1.65, 1.25), CFrame.new(midCX, 8.8, tz), lanternGlow, Enum.Material.Neon, 0.12, false)
				addGlow(vLant, 30, 0.78)
			end
		end

		-- LEVEL 6+: Outdoor Cedar & Stone Wood-Fired Grill Bar at Rear of Veranda
		if tier >= 6 then
			local gx = side * 107.0
			local gz = 33.4
			rPart(sideTag, "GrillStoneBase", Vector3.new(9.6, 3.4, 2.8), CFrame.new(gx, 2.1, gz), Color3.fromRGB(116, 62, 48), Enum.Material.Brick, nil, true)
			rPart(sideTag, "GrillWoodCounter", Vector3.new(10.2, 0.36, 3.4), CFrame.new(gx, 3.95, gz), cedarWood, Enum.Material.Wood, nil, true)
			local ember = rPart(sideTag, "GrillEmbers", Vector3.new(4.2, 0.25, 1.6), CFrame.new(gx, 4.18, gz), Color3.fromRGB(242, 112, 38), Enum.Material.Neon, 0.08, false)
			addGlow(ember, 18, 1.1)
			rPart(sideTag, "GrillCopperHood", Vector3.new(5.4, 2.2, 2.4), CFrame.new(gx, 8.6, gz), Color3.fromRGB(184, 108, 64), Enum.Material.Metal, nil, false)
		end

		-- LEVEL 7+: Carved Cedar Entry Archway Welcoming Diners from Center Walkway
		if tier >= 7 then
			local archX = side * 31.2
			for _, az in ipairs({ 55.5, 68.5 }) do
				rPart(sideTag, "EntryArchPost", Vector3.new(1.6, 11.4, 1.6), CFrame.new(archX, 6.1, az), richTimber, Enum.Material.Wood, nil, true)
			end
			rPart(sideTag, "EntryArchBeam", Vector3.new(2.0, 1.6, 15.6), CFrame.new(archX, 12.2, 62.0), cedarWood, Enum.Material.Wood, nil, false)
			rPart(sideTag, "EntryArchGold", Vector3.new(2.2, 0.38, 16.0), CFrame.new(archX, 13.1, 62.0), brassCol, Enum.Material.Metal, nil, false)
		end

		-- LEVEL 8+: Exposed Cedar King-Post Trusses Across Inner & Veranda Roofs
		if tier >= 8 then
			for _, tz in ipairs({ 42.0, 62.0, 82.0 }) do
				rPart(sideTag, "KingTrussTie", Vector3.new(innerW - 2.0, 0.55, 0.65), CFrame.new(innerCX, topY + 0.9, tz), cedarWood, Enum.Material.Wood, nil, false)
				rPart(sideTag, "KingPost", Vector3.new(0.75, 3.2, 0.75), CFrame.new(innerCX, topY + 2.6, tz), brassCol, Enum.Material.Metal, nil, false)
			end
		end

		-- LEVEL 9+: TWO-TIER PAGODA CLERESTORY WOOD ROOF & COLUMN B WOOD TABLES (+12 Seats!)
		if tier >= 9 then
			local pagW = 28.0
			local pagD = 38.0
			local pagBaseY = topY + 4.4
			rPart(sideTag, "PagodaClerestoryGlass", Vector3.new(pagW - 2.0, 2.8, pagD - 2.0), CFrame.new(innerCX, pagBaseY + 1.4, innerCZ), skylightCol, Enum.Material.Glass, 0.28, false)
			for _, cx in ipairs({ -pagW * 0.46, pagW * 0.46 }) do
				for _, czOff in ipairs({ -pagD * 0.46, pagD * 0.46 }) do
					rPart(sideTag, "PagodaPost", Vector3.new(1.4, 3.2, 1.4), CFrame.new(innerCX + cx, pagBaseY + 1.5, innerCZ + czOff), richTimber, Enum.Material.Wood, nil, false)
				end
			end
			buildPitchedWoodRoof(sideTag .. "PagodaTop_", innerCX, innerCZ, pagW + 3.0, pagD + 3.0, pagBaseY + 2.8, Enum.Material.WoodPlanks, roofShingle)

			for _, tz in ipairs({ 43.0, 62.0, 81.0 }) do
				buildWoodDiningTable(sideTag .. "Veranda_TblB_" .. tostring(tz) .. "_", side * 116.0, tz, true)
			end
		end

		-- LEVEL 10+: Twin Illuminated Wood Restaurant Level Marquee Signs Facing City Gate!
		if tier >= 10 then
			local mBacking = rPart(sideTag, "MarqueeWoodFrame", Vector3.new(28.0, 4.6, 1.2), CFrame.new(innerCX, topY + 3.4, innerCZ + innerD * 0.5 + 0.8), richTimber, Enum.Material.Wood, nil, false)
			local mFace = rPart(sideTag, "MarqueeSignFace", Vector3.new(26.4, 3.6, 0.35), CFrame.new(innerCX, topY + 3.4, innerCZ + innerD * 0.5 + 1.35), Color3.fromRGB(18, 20, 26), Enum.Material.SmoothPlastic, nil, false)
			setArchMarqueeText(mFace, palette.BrandTitle .. " WOOD PAVILION", string.format("LV.%d OUTDOOR DINING HALL", tier), brassCol)
			mBacking.CanQuery = false
		end

		-- LEVEL 11+: Suspended Brass & Cedar Ring Chandeliers + Connecting Cedar Bridges
		if tier >= 11 then
			local chRing = rPart(sideTag, "WoodPavilionChandelier", Vector3.new(0.45, 6.4, 6.4), CFrame.new(side * 106.0, 9.2, 62.0) * CFrame.Angles(0, 0, math.rad(90)), brassCol, Enum.Material.Metal, nil, false, Enum.PartType.Cylinder)
			addGlow(chRing, 38, 1.4)
			rPart(sideTag, "ArcadeBridgeBeam", Vector3.new(10.0, 1.2, 58.0), CFrame.new(side * 85.5, 11.4, 62.0), cedarWood, Enum.Material.Wood, nil, false)
		end

		-- LEVEL 12+: ROYAL OUTER WOOD RESTAURANT WINGS (X = +/-127..+/-157, +4 VIP Tables at Lv.12 & +2 at Lv.14!)
		if tier >= 12 then
			local outCX = side * 142.0
			local outW = 30.0
			local outD = 54.0
			local outTag = sideTag .. "RoyalWing_"

			-- Dedicated Stone Masonry Plinth & Limestone Coping framing the Royal Outer Wing (top Y = +0.54 flush with Veranda!)
			rPart(outTag, "StonePlinth", Vector3.new(outW + 2.0, 0.26, outD + 2.4), CFrame.new(outCX + side * 0.3, 0.27, innerCZ), plinthStone, Enum.Material.Cobblestone, nil, true)
			rPart(outTag, "CopingF", Vector3.new(outW + 1.6, 0.20, 1.1), CFrame.new(outCX + side * 0.3, 0.45, innerCZ + outD * 0.5 + 0.55), limestoneCoping, Enum.Material.Limestone, nil, true)
			rPart(outTag, "CopingB", Vector3.new(outW + 1.6, 0.20, 1.1), CFrame.new(outCX + side * 0.3, 0.45, innerCZ - outD * 0.5 - 0.55), limestoneCoping, Enum.Material.Limestone, nil, true)
			rPart(outTag, "CopingOut", Vector3.new(1.1, 0.20, outD + 2.2), CFrame.new(side * 157.45, 0.45, innerCZ), limestoneCoping, Enum.Material.Limestone, nil, true)
			rPart(outTag, "WoodDeck", Vector3.new(outW + 0.8, 0.24, outD), CFrame.new(outCX, 0.42, innerCZ), deckWood, Enum.Material.WoodPlanks, nil, true)
			for _, px in ipairs({ side * 128.0, side * 156.0 }) do
				for _, pz in ipairs({ 36.0, 53.0, 71.0, 88.0 }) do
					rPart(outTag, "Plinth", Vector3.new(2.0, 1.75, 2.0), CFrame.new(px, 1.40, pz), plinthStone, Enum.Material.Cobblestone, nil, false)
					rPart(outTag, "PlinthCap", Vector3.new(2.25, 0.22, 2.25), CFrame.new(px, 2.34, pz), limestoneCoping, Enum.Material.Limestone, nil, false)
					rPart(outTag, "CedarPost", Vector3.new(1.4, 10.2, 1.4), CFrame.new(px, 5.9, pz), richTimber, Enum.Material.Wood, nil, true)
					rPart(outTag, "BrassCap", Vector3.new(1.8, 0.5, 1.8), CFrame.new(px, 10.8, pz), brassCol, Enum.Material.Metal, nil, false)
				end
			end
			buildPitchedWoodRoof(outTag, outCX, innerCZ, outW, outD, 10.6, Enum.Material.WoodPlanks, roofShingle)

			buildWoodDiningTable(outTag .. "VIP_44_", outCX, 44.0, true)
			buildWoodDiningTable(outTag .. "VIP_80_", outCX, 80.0, true)
			for _, tz in ipairs({ 44.0, 80.0 }) do
				rPart(outTag, "LanternCord_" .. tostring(tz), Vector3.new(0.14, 1.8, 0.14), CFrame.new(outCX, 9.9, tz), darkIron, Enum.Material.Metal, nil, false)
				local rLant = rPart(outTag, "WarmLantern_" .. tostring(tz), Vector3.new(1.25, 1.65, 1.25), CFrame.new(outCX, 8.4, tz), lanternGlow, Enum.Material.Neon, 0.12, false)
				addGlow(rLant, 30, 0.78)
			end
		end

		-- LEVEL 13+: Outdoor Cedar Teppanyaki Chef Counter & Gilded Gable Trim
		if tier >= 13 then
			local tepX = side * 142.0
			rPart(sideTag, "TeppanyakiCounter", Vector3.new(8.6, 3.3, 2.6), CFrame.new(tepX, 2.05, 36.2), richTimber, Enum.Material.Wood, nil, true)
			rPart(sideTag, "TeppanyakiSteelPlate", Vector3.new(6.8, 0.24, 1.9), CFrame.new(tepX, 3.82, 36.2), Color3.fromRGB(178, 184, 194), Enum.Material.Metal, nil, false)
			rPart(sideTag, "GildedGableBar", Vector3.new(innerW * 0.90, 0.45, 0.85), CFrame.new(innerCX, topY + 2.25, innerCZ + innerD * 0.50), brassCol, Enum.Material.Metal, nil, false)
		end

		-- LEVEL 14+: Twin Golden Pagoda Roof Finials & Center Royal VIP Wood Table
		if tier >= 14 then
			local fin = rPart(sideTag, "GoldenPagodaFinial", Vector3.new(5.4, 1.8, 1.8), CFrame.new(innerCX, topY + 14.2, innerCZ) * CFrame.Angles(0, 0, math.rad(90)), brassCol, Enum.Material.Metal, nil, false, Enum.PartType.Cylinder)
			addGlow(fin, 42, 1.5)
			buildWoodDiningTable(sideTag .. "RoyalWing_VIP_62_", side * 142.0, 62.0, true)
		end

		-- LEVEL 15 (MAX): SUPREME GOLDEN-ROOF WOOD EMPIRE BEACONS & IMPERIAL CREST!
		if tier >= 15 then
			local goldOrb = rPart(sideTag, "SupremeWoodCrestOrb", Vector3.new(2.8, 2.8, 2.8), CFrame.new(innerCX, topY + 17.5, innerCZ), Color3.fromRGB(255, 232, 152), Enum.Material.Neon, 0.06, false, Enum.PartType.Ball)
			addGlow(goldOrb, 64, 2.0)
			rPart(sideTag, "SupremeVerandaGoldRidge", Vector3.new(1.5, 0.9, 62.0), CFrame.new(side * 106.0, 16.2, innerCZ), Color3.fromRGB(248, 202, 68), Enum.Material.Metal, nil, false)
		end
	end

	roofFolder.Parent = plaza
	DayNightService.ApplyLightsToSubtree(roofFolder)
	SeatService.RefreshModel(plaza, true)
end

return RestaurantExpansionBuilder
