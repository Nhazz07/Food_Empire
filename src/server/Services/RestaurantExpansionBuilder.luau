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
	for _, folderName in ipairs({ "BistroArchitecture", "InteriorFurniture", "OrderReceiptStation", "Anchors", "CustomVibeDecor" }) do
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
					desc:SetAttribute("OrigSize", desc.Size)
					desc:SetAttribute("OrigRelPos", hqCF:ToObjectSpace(desc.CFrame).Position)
					local rx, ry, rz = hqCF:ToObjectSpace(desc.CFrame):ToOrientation()
					desc:SetAttribute("OrigRelRot", Vector3.new(rx, ry, rz))
				else
					local origT = desc:GetAttribute("OrigTransp")
					local origC = desc:GetAttribute("OrigCollide")
					local origS = desc:GetAttribute("OrigSize")
					local origP = desc:GetAttribute("OrigRelPos")
					local origR = desc:GetAttribute("OrigRelRot")
					if typeof(origT) == "number" then desc.Transparency = origT end
					if typeof(origC) == "boolean" then desc.CanCollide = origC end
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

	local oldExp = hq:FindFirstChild("HQPhysicalExpansion")
	if oldExp then oldExp:Destroy() end
	local oldLegacy = hq:FindFirstChild("HQUpgradeVisuals")
	if oldLegacy then oldLegacy:Destroy() end

	-- 2A. REMOVE THE DOORWAY BLOCK & CLEAR THE ENTIRE GRAND ENTRANCE (relocate Grill inside Kitchen pass & shift front register out of doorway!)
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
						-- Relocate the grill cleanly off the front entrance red carpet into the rear kitchen line!
						local shifted = Vector3.new(origP.X - 22.5, origP.Y, origP.Z - 46.0)
						desc.CFrame = hqCF * CFrame.new(shifted) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					elseif n == "RegisterBody" or n == "RegisterDrawer" or n == "RegisterScreen" or n == "ReceiptCurl" then
						-- Shift host cash register slightly right so the 24-stud front entrance is 100% unobstructed
						local shifted = Vector3.new(origP.X + 6.5, origP.Y, origP.Z)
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
			local origP = serveCounter:GetAttribute("OrigRelPos")
			local origR = serveCounter:GetAttribute("OrigRelRot")
			if typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
				serveCounter.CFrame = hqCF * CFrame.new(origP.X + 6.5, origP.Y, origP.Z) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
			end
		end
	end

	-- 2B. Raise low head-hitting interior pendant lamps, wooden lantern shades, ceiling rafters & exhaust hood up into our new airy 21-stud ceiling!
	local interiorFurn = hq:FindFirstChild("InteriorFurniture")
	if interiorFurn then
		for _, desc in ipairs(interiorFurn:GetDescendants()) do
			if desc:IsA("BasePart") then
				local n = desc.Name
				local origP = desc:GetAttribute("OrigRelPos")
				local origR = desc:GetAttribute("OrigRelRot")
				if typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
					if n == "PendantBulb" or n == "Cord" or n == "RangeHood" or string.find(n, "Lamp", 1, true) or string.find(n, "Shade", 1, true) then
						desc.CFrame = hqCF * CFrame.new(origP.X, origP.Y + FLOOR1_LIFT, origP.Z) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
						if n == "PendantBulb" then
							desc.CanCollide = false
						end
					end
				end
			end
		end
	end
	local customVibe = hq:FindFirstChild("CustomVibeDecor")
	if customVibe then
		for _, desc in ipairs(customVibe:GetDescendants()) do
			if desc:IsA("BasePart") then
				local n = desc.Name
				local origP = desc:GetAttribute("OrigRelPos")
				local origR = desc:GetAttribute("OrigRelRot")
				if typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
					if n == "LanternShade" or n == "CeilingRafter" or n == "IslandExhaustHood" or n == "HoodBrassTrim" or n == "HoodDuctL" or n == "HoodDuctR" then
						desc.CFrame = hqCF * CFrame.new(origP.X, origP.Y + FLOOR1_LIFT, origP.Z) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
						if n == "LanternShade" then
							desc.CanCollide = false
						end
					elseif n == "ServeCounterTop" or n == "ServeBrassTrim" then
						desc.CFrame = hqCF * CFrame.new(origP.X + 6.5, origP.Y, origP.Z) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
					end
				end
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
					or string.find(n, "Awning", 1, true) or string.find(n, "StringBulb", 1, true)
					or string.find(n, "Shutter", 1, true) or string.find(n, "Umb", 1, true)
					or n == "UpWinFrame" or n == "UpWinGlass" or n == "BalconyRail"
					or n == "KitchenChimney" or n == "ChimneyCap"
					or isRoofPart(n) then
					hideArchPart(desc)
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
					desc.CFrame = hqCF * CFrame.new(-28.0, 3.1, 21.8) * CFrame.Angles(0, math.rad(14), 0)
				elseif n == "OpenNeonBox" and typeof(origP) == "Vector3" and typeof(origR) == "Vector3" then
					desc.CFrame = hqCF * CFrame.new(-24.0, origP.Y + 4.5, origP.Z) * CFrame.fromOrientation(origR.X, origR.Y, origR.Z)
				elseif (n == "LeftMidL" or n == "LeftMidR" or n == "RightMidL" or n == "RightMidR" or n == "LeftGlass" or n == "RightGlass") and typeof(origP) == "Vector3" and typeof(origS) == "Vector3" then
					if (tier >= 2 and (n == "RightGlass" or n == "RightMidL" or n == "RightMidR"))
						or (tier >= 3 and (n == "LeftGlass" or n == "LeftMidL" or n == "LeftMidR"))
						or (tier <= 2 and n == "LeftGlass") then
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

	local function addWarmLight(parent: Instance?, range: number, brightness: number, col: Color3?): ()
		if not parent then return end
		local pl = Instance.new("PointLight")
		pl.Color = col or Color3.fromRGB(255, 214, 152)
		local pName = parent.Name
		local isAccent = string.find(pName, "Sky", 1, true) ~= nil
			or string.find(pName, "FacadeSconce", 1, true) ~= nil
			or string.find(pName, "CornerLamp", 1, true) ~= nil
			or string.find(pName, "Portico", 1, true) ~= nil
		if isAccent then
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
	local velvetRed = Color3.fromRGB(168, 24, 38)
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
		-- Low stone curb + brass top handrail
		mPart(prefix .. "_CurbF", Vector3.new(halfW * 2, 0.65, 0.7), CFrame.new(0, y + 0.32, frontZ), marbleWhite, Enum.Material.Marble, false)
		mPart(prefix .. "_RailF", Vector3.new(halfW * 2 + 0.4, 0.32, 0.85), CFrame.new(0, y + railH, frontZ), palette.BrassAccent, Enum.Material.Metal, false)
		-- Vertical stone balusters along front terrace
		local frontCount = math.max(8, math.floor(halfW * 2 / 3.8))
		for i = 1, frontCount - 1 do
			local bx = -halfW + (i / frontCount) * (halfW * 2)
			mPart(prefix .. "_BalF", Vector3.new(0.42, railH - 0.7, 0.42), CFrame.new(bx, y + railH * 0.5 + 0.1, frontZ), marbleWhite, Enum.Material.Marble, false)
		end
		for _, side in ipairs({ -1, 1 }) do
			local tag = if side < 0 then "L" else "R"
			mPart(prefix .. "_Curb" .. tag, Vector3.new(0.7, 0.65, sideD), CFrame.new(side * halfW, y + 0.32, midZ), marbleWhite, Enum.Material.Marble, false)
			mPart(prefix .. "_Rail" .. tag, Vector3.new(0.85, 0.32, sideD + 0.4), CFrame.new(side * halfW, y + railH, midZ), palette.BrassAccent, Enum.Material.Metal, false)
		end
		-- Sculpted Corner Pedestal Urns with Warm Glowing Orb Lamps!
		for _, sx in ipairs({ -halfW, halfW }) do
			mPart(prefix .. "_CornerPed", Vector3.new(2.0, railH + 0.8, 2.0), CFrame.new(sx, y + (railH + 0.8) * 0.5, frontZ), marbleWhite, Enum.Material.Marble, false)
			mPart(prefix .. "_CornerCap", Vector3.new(2.4, 0.4, 2.4), CFrame.new(sx, y + railH + 0.95, frontZ), palette.BrassAccent, Enum.Material.Metal, false)
			local orb = mPart(prefix .. "_CornerLamp", Vector3.new(1.5, 1.5, 1.5), CFrame.new(sx, y + railH + 1.9, frontZ), Color3.fromRGB(255, 224, 152), Enum.Material.Neon, false, 0.12, Enum.PartType.Ball)
			addWarmLight(orb, 20, 0.65, Color3.fromRGB(255, 214, 146))
		end
	end

	-- Reusable dining table + 2 plush chairs module (matches exact zero-clipping SeatOffset/TableOffset!)
	local function addDiningTableSet(tag: string, tx: number, floorY: number, tz: number, isLuxury: boolean): ()
		local topCol = if isLuxury then Color3.fromRGB(240, 236, 228)
			elseif tier >= 4 then Color3.fromRGB(52, 56, 66)
			else palette.TableTop
		local topMat = if isLuxury or tier >= 4 then Enum.Material.Marble else palette.TableMat
		local legCol = if isLuxury then palette.BrassAccent else Color3.fromRGB(36, 38, 44)
		local seatCol = if isLuxury then Color3.fromRGB(122, 28, 38) else palette.SeatLeather

		mPart(tag .. "_Base", Vector3.new(2.2, 0.35, 2.2), CFrame.new(tx, floorY + 0.18, tz), legCol, Enum.Material.Metal, false)
		mPart(tag .. "_Pedestal", Vector3.new(0.7, 2.75, 0.7), CFrame.new(tx, floorY + 1.65, tz), legCol, Enum.Material.Metal, true)
		mPart(tag .. "_Top", Vector3.new(6.2, 0.32, 4.4), CFrame.new(tx, floorY + 3.12, tz), topCol, topMat, true)
		if isLuxury then
			mPart(tag .. "_GoldRim", Vector3.new(6.4, 0.14, 4.6), CFrame.new(tx, floorY + 3.04, tz), palette.BrassAccent, Enum.Material.Metal, false)
		end
		mPart(tag .. "_Candle", Vector3.new(0.7, 0.45, 0.45), CFrame.new(tx, floorY + 3.62, tz) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(246, 224, 162), Enum.Material.SmoothPlastic, false, nil, Enum.PartType.Cylinder)

		for _, dz in ipairs({ 3.25, -3.25 }) do
			local dir = if dz > 0 then 1 else -1
			mPart(tag .. "_Seat", Vector3.new(2.3, 0.45, 2.2), CFrame.new(tx, floorY + 1.65, tz + dz), seatCol, Enum.Material.Fabric, false)
			mPart(tag .. "_Legs", Vector3.new(1.9, 1.45, 1.8), CFrame.new(tx, floorY + 0.72, tz + dz), legCol, Enum.Material.Wood, false)
			mPart(tag .. "_Back", Vector3.new(2.3, 2.1, 0.32), CFrame.new(tx, floorY + 2.85, tz + dz + dir * 1.0), seatCol, Enum.Material.Fabric, false)
		end
	end

	-- Seamless Floor-1 Subfloor recessed cleanly 0.08 below DiningFloor (top 0.72 vs 0.80 -> ZERO floor z-fighting!)
	mPart("MainHall_FlushSubfloor", Vector3.new(77.4, 0.44, 50.4), CFrame.new(0, 0.50, -6.2), palette.FloorWood, Enum.Material.WoodPlanks, true)

	-- Reusable thin-slab smooth staircase builder (ZERO invisible solid WedgePart blocking under the stairs!)
	local function addSmoothStaircase(
		prefix: string,
		startX: number,
		endX: number,
		startY: number,
		endY: number,
		stairZ: number,
		stepCol: Color3,
		stepMat: Enum.Material
	): ()
		local steps = 22
		local dx = (endX - startX) / steps
		local dy = (endY - startY) / steps
		for i = 1, steps do
			local sx = startX + (i - 0.5) * dx
			local sy = startY + (i - 0.5) * dy
			mPart(prefix .. "_Step_" .. tostring(i), Vector3.new(math.abs(dx) + 0.18, dy + 0.14, 7.4), CFrame.new(sx, sy, stairZ), stepCol, stepMat, false)
			mPart(prefix .. "_Nose_" .. tostring(i), Vector3.new(0.18, 0.12, 7.46), CFrame.new(sx - dx * 0.48, sy + dy * 0.46, stairZ), palette.BrassAccent, Enum.Material.Metal, false)
		end

		-- Thin 0.55-stud sloped invisible collision plank tucked tightly along the stair slope
		-- Leaves the ENTIRE space underneath the stairs 100% open and walkable (fixes invisible doorway block!)
		local rampH = endY - startY
		local rampRun = endX - startX
		local slopeLen = math.sqrt(rampH * rampH + rampRun * rampRun) + 0.6
		local slopeAng = math.atan2(rampH, rampRun)
		local midX = (startX + endX) * 0.5
		local midY = (startY + endY) * 0.5 - 0.25
		local rampCF = CFrame.new(midX, midY, stairZ) * CFrame.Angles(0, 0, slopeAng)
		local ramp = mPart(prefix .. "_SmoothRamp", Vector3.new(slopeLen, 0.55, 7.4), rampCF, stepCol, Enum.Material.SmoothPlastic, true, 1)
		if ramp then
			ramp.CanQuery = true
		end

		for _, dz in ipairs({ -3.9, 3.9 }) do
			mPart(prefix .. "_Rail", Vector3.new(slopeLen, 0.34, 0.34), CFrame.new(midX, (startY + endY) * 0.5 + 3.2, stairZ + dz) * CFrame.Angles(0, 0, slopeAng), palette.BrassAccent, Enum.Material.Metal, false)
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
		local lanternCore = mPart(prefix .. "_CupolaLantern", Vector3.new(radius * 0.34, radius * 0.42, radius * 0.42), CFrame.new(cx, lanternBaseY + radius * 0.20, cz) * CFrame.Angles(0, 0, math.rad(90)), warmWinGlow, Enum.Material.Neon, false, 0.08, Enum.PartType.Cylinder)
		addWarmLight(lanternCore, math.min(95, radius * 3.8), 1.8, Color3.fromRGB(255, 224, 148))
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

		mPart(prefix .. "_Foundation", Vector3.new(w + 2.4, 1.2, d + 2.4), CFrame.new(cx - outerSign * 0.6, 0.0, cz), stoneWainscot, Enum.Material.Concrete, true)
		mPart(prefix .. "_Floor", Vector3.new(w + 2.2, 0.44, d + 1.2), CFrame.new(cx - outerSign * 0.7, 0.59, cz), floorColor, floorMat, true)
		mPart(prefix .. "_Ceiling", Vector3.new(w + 1.4, 1.2, d + 1.2), CFrame.new(cx, 21.2, cz), palette.WallTrim, Enum.Material.Wood, true)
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
	-- ALL LEVELS (LV.1-15): CLASSICAL GRAND PALACE FRONT ENTRANCE, CORINTHIAN COLUMNS,
	-- ROYAL RED CARPET STEPS & MANICURED BOXWOOD HEDGES (1:1 MATCH TO HQ ICON!)
	-- =========================================================================
	mPart("GrandDoor_Threshold", Vector3.new(26.4, 0.28, 9.0), CFrame.new(0, 0.71, 20.6), marbleWhite, Enum.Material.Marble, false)
	-- Royal Red Velvet Carpet Runner with Golden Trim right up the Front Entrance (sits cleanly above threshold!)
	mPart("Classic_RedCarpet", Vector3.new(11.6, 0.14, 14.0), CFrame.new(0, 0.92, 23.2), velvetRed, Enum.Material.Fabric, false)
	mPart("Classic_CarpetTrimL", Vector3.new(0.45, 0.16, 14.0), CFrame.new(-5.8, 0.93, 23.2), palette.BrassAccent, Enum.Material.Metal, false)
	mPart("Classic_CarpetTrimR", Vector3.new(0.45, 0.16, 14.0), CFrame.new(5.8, 0.93, 23.2), palette.BrassAccent, Enum.Material.Metal, false)

	-- Classical Fluted Ivory Corinthian Columns flanking the Grand Archway + Facade Bays!
	for _, cx in ipairs({ -36.5, -24.8, -13.0, 13.0, 24.8, 36.5 }) do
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
	-- Manicured Green Boxwood Hedges in Classical Sandstone Planters flanking Front Entrance (exact icon match!)
	for _, hx in ipairs({ -24.5, 24.5 }) do
		mPart("Classic_Planter", Vector3.new(16.0, 1.8, 2.8), CFrame.new(hx, 1.5, 21.0), marbleWhite, Enum.Material.Marble, false)
		mPart("Classic_Hedge", Vector3.new(15.2, 2.2, 2.2), CFrame.new(hx, 3.2, 21.0), hedgeCol, Enum.Material.Grass, false)
	end
	-- Front upper frieze beam tucked cleanly beneath GrandDoor_Header (Y = 18.6, ZERO overlap with Y=20.2 Header!)
	mPart("FrontWall_TopBeamL", Vector3.new(24.0, 1.4, 1.6), CFrame.new(-25.8, 18.4, 18.0), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
	mPart("FrontWall_TopBeamR", Vector3.new(24.0, 1.4, 1.6), CFrame.new(25.8, 18.4, 18.0), palette.WallPrimary, Enum.Material.SmoothPlastic, true)

	-- =========================================================================
	-- LEVEL 1 & 2: TALL AIRY SINGLE-STORY PARAPET ROOF, CO-OP REAR/SIDE SERVICE DOORS & GRAND SIGN
	-- =========================================================================
	if tier <= 2 then
		-- Co-op Back Wall (Z = -30.5) trimmed flush to door pillars & corners (ZERO wall/header z-fighting!)
		mPart("CoopBackWall_LeftLow", Vector3.new(57.2, 6.0, 1.7), CFrame.new(-7.9, 3.5, -30.5), stoneWainscot, Enum.Material.Brick, true)
		mPart("CoopBackWall_LeftUp", Vector3.new(57.2, 15.0, 1.5), CFrame.new(-7.9, 13.8, -30.5), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("CoopBackWall_RightLow", Vector3.new(1.8, 6.0, 1.7), CFrame.new(36.7, 3.5, -30.5), stoneWainscot, Enum.Material.Brick, true)
		mPart("CoopBackWall_RightUp", Vector3.new(1.8, 15.0, 1.5), CFrame.new(36.7, 13.8, -30.5), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("CoopBackDoor_Header", Vector3.new(13.2, 6.0, 1.9), CFrame.new(28.3, 18.3, -30.5), palette.WallTrim, Enum.Material.Wood, true)
		mPart("CoopBackDoor_PillarL", Vector3.new(1.8, 16.0, 2.2), CFrame.new(21.6, 8.6, -30.5), palette.WallTrim, Enum.Material.Wood, true)
		mPart("CoopBackDoor_PillarR", Vector3.new(1.8, 16.0, 2.2), CFrame.new(35.0, 8.6, -30.5), palette.WallTrim, Enum.Material.Wood, true)
		mPart("CoopBackDoor_BrassTrim", Vector3.new(13.6, 0.45, 2.4), CFrame.new(28.5, 15.3, -30.5), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("CoopBackDoor_Threshold", Vector3.new(14.2, 0.22, 6.4), CFrame.new(28.5, 0.74, -31.8), marbleWhite, Enum.Material.Marble, false)

		-- Co-op West Kitchen Side Wall (X = -37.5) with wide 13-stud Kitchen Delivery Doorway (Z = -17..-4) directly beside the stove!
		mPart("CoopWestWall_RearLow", Vector3.new(1.7, 6.0, 12.6), CFrame.new(-37.5, 3.5, -23.6), stoneWainscot, Enum.Material.Brick, true)
		mPart("CoopWestWall_FrontLow", Vector3.new(1.7, 6.0, 21.6), CFrame.new(-37.5, 3.5, 7.0), stoneWainscot, Enum.Material.Brick, true)
		mPart("CoopWestWall_FrontGlass", Vector3.new(0.4, 14.5, 8.0), CFrame.new(-37.5, 13.75, 0.0), glassCol, Enum.Material.Glass, true, 0.52)
		mPart("CoopWestDoor_Header", Vector3.new(1.9, 6.0, 13.2), CFrame.new(-37.5, 18.3, -10.5), palette.WallTrim, Enum.Material.Wood, true)
		mPart("CoopWestDoor_PillarN", Vector3.new(2.2, 16.0, 1.6), CFrame.new(-37.5, 8.6, -17.2), palette.WallTrim, Enum.Material.Wood, true)
		mPart("CoopWestDoor_PillarS", Vector3.new(2.2, 16.0, 1.6), CFrame.new(-37.5, 8.6, -3.8), palette.WallTrim, Enum.Material.Wood, true)
		mPart("CoopWestDoor_BrassTrim", Vector3.new(2.4, 0.45, 13.4), CFrame.new(-37.5, 15.3, -10.5), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("CoopWestDoor_Threshold", Vector3.new(6.8, 0.22, 13.6), CFrame.new(-39.2, 0.74, -10.5), marbleWhite, Enum.Material.Marble, false)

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
		mPart("EastArch_Header", Vector3.new(2.2, 2.6, 25.0), CFrame.new(37.5, 19.6, -6.0), palette.WallTrim, Enum.Material.Wood, true)
		mPart("EastArch_PillarN", Vector3.new(2.2, 20.2, 1.8), CFrame.new(37.5, 10.6, -18.0), palette.WallTrim, Enum.Material.Wood, true)
		mPart("EastArch_PillarS", Vector3.new(2.2, 20.2, 1.8), CFrame.new(37.5, 10.6, 6.0), palette.WallTrim, Enum.Material.Wood, true)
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

		-- Elevated warm brass pendant lamps (Y = 17.5 — well above head height!)
		local lampXList = { 54.0 }
		if tier >= 5 then table.insert(lampXList, 80.0) end
		if tier >= 8 then table.insert(lampXList, 106.0) end
		if tier >= 11 then table.insert(lampXList, 136.0) end
		for _, lx in ipairs(lampXList) do
			for _, lz in ipairs({ 6.0, -14.0 }) do
				mPart("EastWing_LampRod", Vector3.new(0.18, 3.2, 0.18), CFrame.new(lx, 19.2, lz), darkSteel, Enum.Material.Metal, false)
				local shade = mPart("EastWing_LampShade", Vector3.new(2.2, 1.0, 2.2), CFrame.new(lx, 17.4, lz), palette.BrassAccent, Enum.Material.Metal, false)
				addWarmLight(shade, 34, 1.2)
			end
		end

		-- Improved Kitchen Prep Island (positioned cleanly clear of VIP Curved Booth!) & Elevated Copper Pot Rack
		mPart("Lv2_PrepIslandBase", Vector3.new(7.4, 2.8, 3.2), CFrame.new(-30.5, 2.2, -21.0), darkSteel, Enum.Material.Metal, true)
		mPart("Lv2_PrepIslandTop", Vector3.new(7.8, 0.25, 3.6), CFrame.new(-30.5, 3.72, -21.0), brushedSteel, Enum.Material.Metal, true)
		mPart("Lv2_PotRackBar", Vector3.new(9.2, 0.25, 2.4), CFrame.new(-17.5, 16.4, -19.5), copper, Enum.Material.Metal, false)
		for _, px in ipairs({ -20.5, -17.5, -14.5 }) do
			mPart("Lv2_CopperPan", Vector3.new(0.55, 1.4, 1.4), CFrame.new(px, 15.6, -19.5) * CFrame.Angles(0, 0, math.rad(90)), copper, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		end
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
			addBoutiqueAwning("Floor1_Awning_" .. tostring(math.floor(wx2)), wx2, 16.4, 19.1, 9.2)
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

		-- Framed Rear Back Wall with a HUGE 28-stud-wide open Grand Archway (X = -14..+14) into the Rear Atrium!
		-- Scales cleanly to the FULL height of ALL floors (2F=42.5, 3F=64.2, 4F=85.6, 5F=107.0) so ZERO holes ever appear!
		local atriumBackZ = if tier >= 7 then -58.5 else -49.5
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
		if tier >= 7 then
			-- 3F stepped rear flank walls (X = ±14..±35.0)
			for _, side in ipairs({ -1, 1 }) do
				mPart("RearWallSide_F3", Vector3.new(21.0, 21.8, 1.6), CFrame.new(side * 24.5, 54.1, -30.5), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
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
		mPart("RearArch_PillarL", Vector3.new(2.2, backTopH, 2.2), CFrame.new(-14.2, backTopH * 0.5 + 0.5, -30.5), palette.WallTrim, Enum.Material.Wood, true)
		mPart("RearArch_PillarR", Vector3.new(2.2, backTopH, 2.2), CFrame.new(14.2, backTopH * 0.5 + 0.5, -30.5), palette.WallTrim, Enum.Material.Wood, true)
		mPart("RearArch_Header1F", Vector3.new(28.4, 2.2, 2.0), CFrame.new(0, 20.4, -30.5), palette.WallTrim, Enum.Material.Wood, true)
		if tier >= 7 then
			mPart("RearArch_Header2F", Vector3.new(28.4, 2.2, 2.0), CFrame.new(0, 41.8, -30.5), palette.WallTrim, Enum.Material.Wood, true)
		end
		if tier >= 9 then
			mPart("RearArch_Header3F", Vector3.new(28.4, 2.2, 2.0), CFrame.new(0, 63.2, -30.5), palette.WallTrim, Enum.Material.Wood, true)
		end
		if tier >= 11 then
			mPart("RearArch_Header4F", Vector3.new(28.4, 2.2, 2.0), CFrame.new(0, 84.6, -30.5), palette.WallTrim, Enum.Material.Wood, true)
		end
		if tier >= 14 then
			mPart("RearArch_Header5F", Vector3.new(28.4, 2.2, 2.0), CFrame.new(0, 106.0, -30.5), palette.WallTrim, Enum.Material.Wood, true)
		end

		-- 3B. REAR GRAND STAIRCASE ATRIUM HALL (X = -26..+26, Z = -58..-30.5 -> keeps Ground Floor 100% uncrowded!)
		mPart("Atrium_Foundation", Vector3.new(53.0, 1.2, atriumD + 1.4), CFrame.new(0, 0.0, atriumCZ), stoneWainscot, Enum.Material.Concrete, true)
		mPart("Atrium_Floor1", Vector3.new(52.4, 0.44, atriumD + 0.8), CFrame.new(0, 0.59, atriumCZ), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Atrium_WallL", Vector3.new(1.6, atriumTopY, atriumD + 1.0), CFrame.new(-26.0, atriumTopY * 0.5 + 0.5, atriumCZ), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		mPart("Atrium_WallR", Vector3.new(1.6, atriumTopY, atriumD + 1.0), CFrame.new(26.0, atriumTopY * 0.5 + 0.5, atriumCZ), palette.WallPrimary, Enum.Material.SmoothPlastic, true)
		-- Split Rear Atrium Back Wall with wide 16-stud Co-op Rear Warehouse Archway (X = +4..+20, full 14-stud headroom, 100% unobstructed!)
		mPart("Atrium_WallB_LowL", Vector3.new(30.4, 5.2, 1.6), CFrame.new(-11.2, 3.2, atriumBackZ), stoneWainscot, Enum.Material.Brick, true)
		mPart("Atrium_WallB_LowR", Vector3.new(6.4, 5.2, 1.6), CFrame.new(23.2, 3.2, atriumBackZ), stoneWainscot, Enum.Material.Brick, true)
		mPart("Atrium_WallB_GlassL", Vector3.new(28.0, atriumTopY - 7.0, 0.4), CFrame.new(-11.2, 5.8 + (atriumTopY - 7.0) * 0.5, atriumBackZ), glassCol, Enum.Material.Glass, true, 0.52)
		mPart("Atrium_WallB_GlassR", Vector3.new(5.2, atriumTopY - 7.0, 0.4), CFrame.new(23.2, 5.8 + (atriumTopY - 7.0) * 0.5, atriumBackZ), glassCol, Enum.Material.Glass, true, 0.52)
		mPart("Atrium_WallB_GlassTop", Vector3.new(16.0, math.max(8, atriumTopY - 17.5), 0.4), CFrame.new(12.0, 16.8 + math.max(8, atriumTopY - 17.5) * 0.5, atriumBackZ), glassCol, Enum.Material.Glass, true, 0.52)
		mPart("Atrium_RearDoor_PillarL", Vector3.new(1.8, 16.0, 2.2), CFrame.new(3.8, 8.6, atriumBackZ), palette.WallTrim, Enum.Material.Wood, true)
		mPart("Atrium_RearDoor_PillarR", Vector3.new(1.8, 16.0, 2.2), CFrame.new(20.2, 8.6, atriumBackZ), palette.WallTrim, Enum.Material.Wood, true)
		mPart("Atrium_RearDoor_Header", Vector3.new(18.2, 2.2, 2.2), CFrame.new(12.0, 15.8, atriumBackZ), palette.WallTrim, Enum.Material.Wood, true)
		mPart("Atrium_RearDoor_BrassTrim", Vector3.new(16.6, 0.45, 2.5), CFrame.new(12.0, 14.6, atriumBackZ), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("Atrium_RearDoor_Threshold", Vector3.new(16.8, 0.22, 6.2), CFrame.new(12.0, 0.65, atriumBackZ - 1.4), marbleWhite, Enum.Material.Marble, false)
		mPart("Atrium_Roof", Vector3.new(54.6, 1.6, atriumD + 2.6), CFrame.new(0, atriumTopY + 1.2, atriumCZ), palette.RoofColor, Enum.Material.Slate, true)
		mPart("Atrium_RoofTrim", Vector3.new(55.2, 0.75, atriumD + 3.0), CFrame.new(0, atriumTopY + 2.2, atriumCZ), palette.BrassAccent, Enum.Material.Metal, false)

		-- Atrium 2nd-Floor Upper Landing Bridge (Y = 22.20 top!)
		mPart("Atrium_2FLandingR", Vector3.new(14.0, 1.4, atriumD), CFrame.new(19.0, 21.5, atriumCZ), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Atrium_2FBridge", Vector3.new(28.0, 1.4, 6.2), CFrame.new(0.0, 21.5, -33.4), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Atrium_2FRail", Vector3.new(25.5, 3.0, 0.4), CFrame.new(-0.5, 23.7, -36.4), palette.BrassAccent, Enum.Material.Metal, true)

		-- Smooth 1F -> 2F Grand Staircase (thin sloped ramp -> space underneath is 100% open to Atrium_RearDoor!)
		addSmoothStaircase("Stair1F", -14.0, 12.5, 0.80, 22.20, -40.5, palette.FloorWood, Enum.Material.WoodPlanks)

		local atLight = mPart("Atrium_Light", Vector3.new(5.0, 0.6, 5.0), CFrame.new(0, atriumTopY - 0.4, atriumCZ), palette.BrassAccent, Enum.Material.Metal, false)
		addWarmLight(atLight, 34, 0.95)

		-- 3C. 2nd-Floor Dining Tables (Floor 2 top = 22.20!)
		addDiningTableSet("Floor2Table_RF", 24.0, 22.20, 8.0, tier >= 5)
		addDiningTableSet("Floor2Table_RM", 24.0, 22.20, -10.0, tier >= 5)
		addDiningTableSet("Floor2Table_LF", -24.0, 22.20, 8.0, tier >= 5)
		addDiningTableSet("Floor2Table_CF", 0.0, 22.20, 8.0, tier >= 5)

		for _, lx in ipairs({ -20.0, 0.0, 20.0 }) do
			for _, lz in ipairs({ 8.0, -12.0 }) do
				local f2Light = mPart("Floor2_Light", Vector3.new(2.0, 0.55, 2.0), CFrame.new(lx, 41.2, lz), palette.BrassAccent, Enum.Material.Metal, false)
				addWarmLight(f2Light, 38, 1.25)
			end
		end

		-- 3D. West Culinary Kitchen & Estate Dining Wing (wider at every level up to -150!)
		local westOuterX = if tier >= 11 then -150.0
			elseif tier >= 10 then -134.0
			elseif tier >= 8 then -118.0
			elseif tier >= 6 then -98.0
			elseif tier >= 4 then -70.0
			else -62.0
		local westFrontZ = if tier >= 4 then 18.0 else 12.0
		local westWallCol = if tier >= 8 then marbleWhite else stoneWainscot
		local westWallMat = if tier >= 8 then Enum.Material.Marble else Enum.Material.Brick

		mPart("WestArch_Header", Vector3.new(2.2, 2.6, 25.0), CFrame.new(-37.5, 19.6, -6.0), palette.WallTrim, Enum.Material.Wood, true)
		mPart("WestArch_PillarN", Vector3.new(2.2, 20.2, 1.8), CFrame.new(-37.5, 10.6, -18.0), palette.WallTrim, Enum.Material.Wood, true)
		mPart("WestArch_PillarS", Vector3.new(2.2, 20.2, 1.8), CFrame.new(-37.5, 10.6, 6.0), palette.WallTrim, Enum.Material.Wood, true)
		mPart("WestArch_BrickS", Vector3.new(1.8, 6.0, 12.0), CFrame.new(-37.5, 3.5, 12.0), stoneWainscot, Enum.Material.Brick, true)
		mPart("WestArch_BrickN", Vector3.new(1.8, 6.0, 12.5), CFrame.new(-37.5, 3.5, -24.2), stoneWainscot, Enum.Material.Brick, true)

		buildWingShell("WestWing", -37.5, westOuterX, -26.0, westFrontZ, Color3.fromRGB(64, 68, 74), Enum.Material.Slate, westWallCol, westWallMat)

		-- Commercial Kitchen Fixtures tucked cleanly in the inner West Kitchen zone
		mPart("WestKitchen_HearthBase", Vector3.new(6.4, 7.6, 7.4), CFrame.new(-54.0, 4.6, -18.5), Color3.fromRGB(132, 62, 46), Enum.Material.Brick, true)
		mPart("WestKitchen_HearthChimney", Vector3.new(3.2, 13.0, 3.2), CFrame.new(-54.0, 14.5, -18.5), Color3.fromRGB(118, 56, 42), Enum.Material.Brick, false)
		local emberBox = mPart("WestKitchen_HearthFire", Vector3.new(2.2, 2.0, 3.2), CFrame.new(-51.6, 4.4, -18.5), Color3.fromRGB(238, 114, 42), Enum.Material.SmoothPlastic, false)
		addWarmLight(emberBox, 26, 1.4, Color3.fromRGB(255, 162, 74))
		mPart("WestKitchen_ColdVault", Vector3.new(8.2, 8.4, 1.2), CFrame.new(-45.5, 5.0, -24.4), brushedSteel, Enum.Material.Metal, true)
		mPart("WestKitchen_PrepCounter", Vector3.new(10.0, 3.0, 3.8), CFrame.new(-48.0, 2.3, -4.0), darkSteel, Enum.Material.Metal, true)
		mPart("WestKitchen_PrepTop", Vector3.new(10.4, 0.28, 4.2), CFrame.new(-48.0, 3.92, -4.0), brushedSteel, Enum.Material.Metal, true)

		-- Lv.6+: Grand West Estate Dining Pavilion Tables (X = -84 -> +6 seats!)
		if tier >= 6 then
			mPart("WestDining_WoodFloor", Vector3.new(math.abs(westOuterX) - 64.0, 0.42, 43.2), CFrame.new((-64.0 + westOuterX) * 0.5, 0.62, -4.0), palette.FloorWood, Enum.Material.WoodPlanks, true)
			addDiningTableSet("WestEstate_1", -84.0, 0.80, 8.0, true)
			addDiningTableSet("WestEstate_2", -84.0, 0.80, -6.0, true)
			addDiningTableSet("WestEstate_3", -84.0, 0.80, -20.0, true)
		end
		-- Lv.8+: Imperial West Colonnade Table at X = -106 (+2 seats!)
		if tier >= 8 then
			addDiningTableSet("WestImperial_1", -106.0, 0.80, -4.0, true)
		end
		-- Lv.10+: Grand Palace West Wing VIP Table at X = -124 (+2 seats!)
		if tier >= 10 then
			addDiningTableSet("WestPalace_VIP", -124.0, 0.80, -4.0, true)
		end
		-- Lv.11+: Outer Imperial West Arcade VIP Tables at X = -138 (+4 seats!)
		if tier >= 11 then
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
		mPart("Lv4_PorticoRoof", Vector3.new(34.0, 1.4, 13.4), CFrame.new(0, 20.6, 24.4), porticoCol, porticoMat, false)
		mPart("Lv4_PorticoTrim", Vector3.new(35.0, 0.55, 14.0), CFrame.new(0, 21.5, 24.4), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("Lv4_PorticoGlass", Vector3.new(28.0, 0.25, 10.6), CFrame.new(0, 19.8, 24.4), glassCol, Enum.Material.Glass, false, 0.55)
		local pLamp = mPart("Lv4_PorticoSoffit", Vector3.new(12.0, 0.25, 4.4), CFrame.new(0, 19.7, 24.0), Color3.fromRGB(255, 224, 162), Enum.Material.SmoothPlastic, false)
		addWarmLight(pLamp, 34, 1.25, Color3.fromRGB(255, 212, 140))
		for _, px in ipairs({ -15.2, 15.2 }) do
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

		-- Modern Illuminated Glass Wine Cellar Feature on 2F Front Center Wall
		mPart("Lv4_WineCabinet", Vector3.new(14.0, 11.2, 1.6), CFrame.new(0.0, 27.8, 16.8), darkSteel, Enum.Material.Wood, true)
		mPart("Lv4_WineGlass", Vector3.new(12.8, 9.8, 0.2), CFrame.new(0.0, 27.8, 15.9), glassCol, Enum.Material.Glass, false, 0.55)
		for row = 1, 4 do
			mPart("Lv4_WineShelf_" .. tostring(row), Vector3.new(12.4, 0.22, 1.2), CFrame.new(0.0, 23.2 + row * 2.1, 16.5), palette.BrassAccent, Enum.Material.Metal, false)
		end
	end

	-- =========================================================================
	-- LEVEL 5+: WIDE UNOBSTRUCTED VIP VELVET CARPET, STANCHIONS & COURTYARD FOUNTAINS
	-- =========================================================================
	if tier >= 5 then
		-- Extended Courtyard Red Velvet Carpet continuing cleanly forward of Classic_RedCarpet (Z = 30.2..38.0, ZERO carpet overlap!)
		mPart("Lv5_RedCarpet", Vector3.new(12.4, 0.14, 7.6), CFrame.new(0, 0.91, 34.0), velvetRed, Enum.Material.Fabric, false)
		mPart("Lv5_CarpetEdgeL", Vector3.new(0.45, 0.16, 7.6), CFrame.new(-6.2, 0.92, 34.0), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("Lv5_CarpetEdgeR", Vector3.new(0.45, 0.16, 7.6), CFrame.new(6.2, 0.92, 34.0), palette.BrassAccent, Enum.Material.Metal, false)
		for _, sx in ipairs({ -7.4, 7.4 }) do
			for _, sz in ipairs({ 22.0, 27.5, 33.0 }) do
				mPart("Lv5_Stanchion", Vector3.new(0.42, 3.2, 0.42), CFrame.new(sx, 2.2, sz), palette.BrassAccent, Enum.Material.Metal, false)
				mPart("Lv5_StanchionBall", Vector3.new(0.75, 0.75, 0.75), CFrame.new(sx, 3.9, sz), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Ball)
			end
		end
		for _, fx in ipairs({ -46.0, 46.0 }) do
			mPart("Lv5_FountainBasin", Vector3.new(1.8, 8.2, 8.2), CFrame.new(fx, 1.4, 25.0) * CFrame.Angles(0, 0, math.rad(90)), marbleWhite, Enum.Material.Marble, true, nil, Enum.PartType.Cylinder)
			mPart("Lv5_FountainWater", Vector3.new(0.5, 7.0, 7.0), CFrame.new(fx, 2.1, 25.0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(76, 178, 214), Enum.Material.Glass, false, 0.32, Enum.PartType.Cylinder)
			mPart("Lv5_FountainSpire", Vector3.new(4.2, 1.4, 1.4), CFrame.new(fx, 4.0, 25.0) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		end
	end

	-- =========================================================================
	-- LEVEL 6+: EXECUTIVE COPPER RANGE HOOD & ELEVATED WING ROOFTOP BALUSTRADES
	-- =========================================================================
	if tier >= 6 then
		mPart("Lv6_ExecutiveCopperHood", Vector3.new(12.4, 2.4, 6.4), CFrame.new(-18.0, 15.6, -20.5), copper, Enum.Material.Metal, false)
		mPart("Lv6_ExecutiveHoodTrim", Vector3.new(12.8, 0.35, 6.8), CFrame.new(-18.0, 14.4, -20.5), palette.BrassAccent, Enum.Material.Metal, false)
		for _, wx in ipairs({ -68.0, 68.0 }) do
			mPart("Lv6_WingParapetGlassF", Vector3.new(58.0, 2.8, 0.3), CFrame.new(wx, 25.2, 18.2), glassCol, Enum.Material.Glass, false, 0.45)
			mPart("Lv6_WingParapetCapF", Vector3.new(58.6, 0.3, 0.55), CFrame.new(wx, 26.7, 18.2), palette.BrassAccent, Enum.Material.Metal, false)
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

		mPart("Atrium_3FLandingL", Vector3.new(14.0, 1.4, 27.6), CFrame.new(-19.0, 42.9, -44.5), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Atrium_3FBridge", Vector3.new(28.0, 1.4, 6.2), CFrame.new(0.0, 42.9, -33.4), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Atrium_3FRail", Vector3.new(25.5, 3.0, 0.4), CFrame.new(0.5, 45.1, -36.4), palette.BrassAccent, Enum.Material.Metal, true)

		addSmoothStaircase("Stair2F", 12.5, -14.0, 22.20, 43.60, -50.5, palette.FloorWood, Enum.Material.WoodPlanks)

		if tier < 9 then
			for _, cx in ipairs({ -30.0, 0.0, 30.0 }) do
				for _, cz in ipairs({ -22.0, 12.0 }) do
					mPart("Floor3_Col", Vector3.new(2.0, 15.5, 2.0), CFrame.new(cx, 51.3, cz), marbleWhite, Enum.Material.Marble, true)
				end
			end
			mPart("Floor3_SkyRoof", Vector3.new(70.0, 1.6, 44.0), CFrame.new(0, 59.6, -6.5), marbleWhite, Enum.Material.Marble, true)
			mPart("Floor3_SkyRoofTrim", Vector3.new(71.4, 0.85, 45.4), CFrame.new(0, 60.6, -6.5), palette.BrassAccent, Enum.Material.Metal, false)
			local sign3 = mPart("Floor3_Marquee", Vector3.new(38.0, 6.4, 0.5), CFrame.new(0, 64.4, 15.8), Color3.fromRGB(16, 18, 22), Enum.Material.SmoothPlastic, false)
			if sign3 then
				setArchMarqueeText(sign3, palette.BrandTitle, spec.Subtitle, palette.BrassAccent)
			end
			buildClassicalDome("Lv78_SkyPalaceDome", 0, 60.6, -6.5, 16.5, 5.2, false)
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
		mPart("Lv8_ChandChain", Vector3.new(0.35, 7.0, 0.35), CFrame.new(0.0, chY + 3.6, -41.0), palette.BrassAccent, Enum.Material.Metal, false)
		mPart("Lv8_ChandRing1", Vector3.new(0.5, 9.0, 9.0), CFrame.new(0.0, chY, -41.0) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		mPart("Lv8_ChandRing2", Vector3.new(0.5, 5.8, 5.8), CFrame.new(0.0, chY - 2.0, -41.0) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		local crystal = mPart("Lv8_ChandCore", Vector3.new(2.6, 3.0, 2.6), CFrame.new(0.0, chY - 0.9, -41.0), Color3.fromRGB(244, 240, 224), Enum.Material.Glass, false, 0.2, Enum.PartType.Ball)
		addWarmLight(crystal, 36, 0.95, Color3.fromRGB(255, 222, 158))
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
			-- Warm Interior Window Backlight Transom (soft golden Ritz-Paris window warmth at night, crisp glass in daytime!)
			mPart("WindowGlow_" .. prefix .. "_" .. i, Vector3.new(bayW - 2.6, 10.8, 0.14), CFrame.new(cx, floorY + 10.2, frontZ - 0.52), Color3.fromRGB(255, 206, 126), Enum.Material.Neon, false, 0.62)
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

		-- 5. Interior Warm Coffered Ceiling Medallion & Brass Chandelier!
		local chand = mPart(prefix .. "_Chand", Vector3.new(0.65, 8.8, 8.8), CFrame.new(0, floorY + 17.8, midZ) * CFrame.Angles(0, 0, math.rad(90)), palette.BrassAccent, Enum.Material.Metal, false, nil, Enum.PartType.Cylinder)
		addWarmLight(chand, 32, 0.9, Color3.fromRGB(255, 220, 156))
	end

	-- =========================================================================
	-- LEVEL 9+: ENCLOSED 3RD-FLOOR STEPPED BEAUX-ARTS GRAND BALLROOM (W=70, FrontZ=+15.2!)
	-- =========================================================================
	if tier >= 9 then
		buildPalaceStory("Ballroom3F", 43.60, 35.0, 15.2, -30.5, 4, "BeauxArts")
		addDiningTableSet("BallroomVIP_R", 20.0, 43.60, -14.0, true)
		addDiningTableSet("BallroomVIP_L", -20.0, 43.60, -14.0, true)
		addDiningTableSet("BallroomVIP_C", 0.0, 43.60, -14.0, true)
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

		mPart("Atrium_4FLandingR", Vector3.new(14.0, 1.4, 27.6), CFrame.new(19.0, 64.3, -44.5), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Atrium_4FBridge", Vector3.new(28.0, 1.4, 6.2), CFrame.new(0.0, 64.3, -33.4), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Atrium_4FRail", Vector3.new(25.5, 3.0, 0.4), CFrame.new(-0.5, 66.5, -36.4), palette.BrassAccent, Enum.Material.Metal, true)

		addSmoothStaircase("Stair3F", -14.0, 12.5, 43.60, 65.00, -40.5, palette.FloorWood, Enum.Material.WoodPlanks)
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
		mPart("Lv13_PorticoCrestArch", Vector3.new(35.0, 2.2, 1.4), CFrame.new(0, 22.8, 30.2), palette.BrassAccent, Enum.Material.Metal, false)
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

		mPart("Atrium_5FLandingL", Vector3.new(14.0, 1.4, 27.6), CFrame.new(-19.0, 85.7, -44.5), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Atrium_5FBridge", Vector3.new(28.0, 1.4, 6.2), CFrame.new(0.0, 85.7, -33.4), palette.FloorWood, Enum.Material.WoodPlanks, true)
		mPart("Atrium_5FRail", Vector3.new(25.5, 3.0, 0.4), CFrame.new(0.5, 87.9, -36.4), palette.BrassAccent, Enum.Material.Metal, true)

		addSmoothStaircase("Stair4F", 12.5, -14.0, 65.00, 86.40, -50.5, palette.FloorWood, Enum.Material.WoodPlanks)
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

		-- 1. Walkable 5F -> Aesthetic Rooftop Sky Bar Staircase + Atrium Roof Bridge!
		mPart("Atrium_SkyLandingR", Vector3.new(14.0, 1.4, 27.6), CFrame.new(19.0, 107.1, -44.5), teakCol, Enum.Material.WoodPlanks, true)
		mPart("Atrium_SkyBridge", Vector3.new(28.0, 1.4, 6.2), CFrame.new(0.0, 107.1, -33.4), teakCol, Enum.Material.WoodPlanks, true)
		mPart("Atrium_SkyRail", Vector3.new(25.5, 3.2, 0.4), CFrame.new(-0.5, 109.4, -36.4), palette.BrassAccent, Enum.Material.Metal, true)
		addSmoothStaircase("Stair5F", -14.0, 12.5, 86.40, skyY, -40.5, teakCol, Enum.Material.WoodPlanks)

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
	local richTimber = palette.WallTrim
	local deckWood = Color3.fromRGB(118, 78, 46)
	local soffitWood = Color3.fromRGB(148, 102, 62)
	local roofShingle = if tier >= 15 then Color3.fromRGB(184, 134, 42) else Color3.fromRGB(58, 42, 32)
	local slateRoof = palette.RoofColor
	local brassCol = if tier >= 13 then Color3.fromRGB(238, 192, 72) else palette.BrassAccent
	local skylightCol = Color3.fromRGB(186, 214, 236)
	local lanternGlow = Color3.fromRGB(255, 224, 156)
	local darkIron = Color3.fromRGB(34, 38, 44)
	local hedgeGreen = Color3.fromRGB(48, 96, 52)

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
		pl.Range = math.min(range, 28)
		pl.Brightness = math.min(brightness * 0.55, 0.68)
		pl.Shadows = false
		pl.Parent = parent
	end

	local function buildWoodDiningTable(tag: string, tx: number, tz: number, isVIP: boolean): ()
		local topCol = if isVIP then Color3.fromRGB(162, 110, 62) else cedarWood
		local seatCol = if isVIP then Color3.fromRGB(132, 34, 40) else palette.SeatLeather
		rPart(tag, "Pedestal", Vector3.new(1.1, 2.5, 1.1), CFrame.new(tx, 1.65, tz), darkIron, Enum.Material.Metal, nil, true)
		rPart(tag, "Foot", Vector3.new(2.2, 0.22, 2.2), CFrame.new(tx, 0.50, tz), brassCol, Enum.Material.Metal, nil, false)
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

		-- Stone Column Plinths on Inner Terrace Corners (All Levels)
		for _, sx in ipairs({ -innerW * 0.47, innerW * 0.47 }) do
			for _, sz in ipairs({ -innerD * 0.47, innerD * 0.47 }) do
				rPart(sideTag, "CornerPlinth", Vector3.new(2.5, 2.2, 2.5), CFrame.new(innerCX + sx, 1.4, innerCZ + sz), Color3.fromRGB(84, 80, 74), Enum.Material.Brick, nil, false)
			end
		end

		if tier == 1 then
			-- LEVEL 1: Starter Open Cedar Pergola with Timber Rafters & Warm Bistro Bulbs
			rPart(sideTag, "StarterBeamF", Vector3.new(innerW, 1.0, 0.8), CFrame.new(innerCX, topY + 0.4, innerCZ + innerD * 0.5), cedarWood, Enum.Material.Wood, nil, false)
			rPart(sideTag, "StarterBeamB", Vector3.new(innerW, 1.0, 0.8), CFrame.new(innerCX, topY + 0.4, innerCZ - innerD * 0.5), cedarWood, Enum.Material.Wood, nil, false)
			for rz = 36, 88, 13 do
				rPart(sideTag, "OpenRafter", Vector3.new(innerW - 1.0, 0.55, 0.55), CFrame.new(innerCX, topY + 0.65, rz), soffitWood, Enum.Material.WoodPlanks, nil, false)
				local bulb = rPart(sideTag, "BistroBulb", Vector3.new(0.65, 0.65, 0.65), CFrame.new(innerCX, topY + 0.1, rz), lanternGlow, Enum.Material.Neon, 0.1, false, Enum.PartType.Ball)
				if rz == 62 then
					addGlow(bulb, 36, 1.1)
				end
			end
		else
			-- LEVEL 2+: Full Pitched Cedar & Shingle Wood Restaurant Roof over Entire 54x62 Terrace!
			buildPitchedWoodRoof(sideTag .. "Inner_", innerCX, innerCZ, innerW, innerD, topY, Enum.Material.WoodPlanks, roofShingle)
		end

		-- LEVEL 3+: Carved Cedar Host & Appetizer Bar Counter + Hanging Timber Lanterns
		if tier >= 3 then
			local barX = side * 34.8
			rPart(sideTag, "HostBarBody", Vector3.new(3.4, 3.2, 9.6), CFrame.new(barX, 2.0, 36.8), cedarWood, Enum.Material.Wood, nil, true)
			rPart(sideTag, "HostBarTop", Vector3.new(4.0, 0.34, 10.2), CFrame.new(barX, 3.75, 36.8), brassCol, Enum.Material.WoodPlanks, nil, true)
			rPart(sideTag, "EspressoMachine", Vector3.new(1.8, 1.6, 2.2), CFrame.new(barX, 4.7, 35.0), brassCol, Enum.Material.Metal, nil, false)
			for _, lz in ipairs({ 43.0, 62.0, 81.0 }) do
				rPart(sideTag, "LanternCord", Vector3.new(0.16, 2.0, 0.16), CFrame.new(innerCX, topY - 0.6, lz), darkIron, Enum.Material.Metal, nil, false)
				local lant = rPart(sideTag, "WarmLantern", Vector3.new(1.3, 1.8, 1.3), CFrame.new(innerCX, topY - 2.1, lz), lanternGlow, Enum.Material.Glass, 0.15, false)
				addGlow(lant, 26, 0.95)
			end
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

			-- Seamless Flush Cedar Plank Deck (top Y = 0.40, matching DiningTerraceDeck!)
			rPart(midTag, "WoodDeck", Vector3.new(midW + 0.8, 0.40, midD), CFrame.new(midCX, 0.20, innerCZ), deckWood, Enum.Material.WoodPlanks, nil, true)
			rPart(midTag, "DeckBorderF", Vector3.new(midW + 1.2, 0.44, 0.8), CFrame.new(midCX, 0.22, innerCZ + midD * 0.5), richTimber, Enum.Material.Wood, nil, false)
			rPart(midTag, "DeckBorderB", Vector3.new(midW + 1.2, 0.44, 0.8), CFrame.new(midCX, 0.22, innerCZ - midD * 0.5), richTimber, Enum.Material.Wood, nil, false)

			-- Heavy Cedar Support Columns (clear of all table & chair lanes!)
			for _, px in ipairs({ side * 87.0, side * 125.0 }) do
				for _, pz in ipairs({ 33.0, 52.0, 72.0, 91.0 }) do
					rPart(midTag, "Plinth", Vector3.new(2.2, 1.8, 2.2), CFrame.new(px, 1.1, pz), Color3.fromRGB(84, 80, 74), Enum.Material.Brick, nil, false)
					rPart(midTag, "CedarPost", Vector3.new(1.5, 10.6, 1.5), CFrame.new(px, 6.2, pz), richTimber, Enum.Material.Wood, nil, true)
					if tier >= 8 then
						rPart(midTag, "BrassCap", Vector3.new(1.9, 0.55, 1.9), CFrame.new(px, 11.2, pz), brassCol, Enum.Material.Metal, nil, false)
					end
				end
			end

			buildPitchedWoodRoof(midTag, midCX, innerCZ, midW, midD, 11.0, Enum.Material.Slate, slateRoof)

			-- Lv.5+: Column A Handcrafted Wood Dining Tables (X = +/-98, Z = 43, 62, 81)
			for _, tz in ipairs({ 43.0, 62.0, 81.0 }) do
				buildWoodDiningTable(midTag .. "TblA_" .. tostring(tz) .. "_", side * 98.0, tz, tier >= 8)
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

			rPart(outTag, "WoodDeck", Vector3.new(outW + 0.8, 0.40, outD), CFrame.new(outCX, 0.20, innerCZ), deckWood, Enum.Material.WoodPlanks, nil, true)
			for _, px in ipairs({ side * 128.0, side * 156.0 }) do
				for _, pz in ipairs({ 36.0, 53.0, 71.0, 88.0 }) do
					rPart(outTag, "Plinth", Vector3.new(2.0, 1.8, 2.0), CFrame.new(px, 1.1, pz), Color3.fromRGB(84, 80, 74), Enum.Material.Brick, nil, false)
					rPart(outTag, "CedarPost", Vector3.new(1.4, 10.2, 1.4), CFrame.new(px, 5.9, pz), richTimber, Enum.Material.Wood, nil, true)
					rPart(outTag, "BrassCap", Vector3.new(1.8, 0.5, 1.8), CFrame.new(px, 10.8, pz), brassCol, Enum.Material.Metal, nil, false)
				end
			end
			buildPitchedWoodRoof(outTag, outCX, innerCZ, outW, outD, 10.6, Enum.Material.WoodPlanks, roofShingle)

			buildWoodDiningTable(outTag .. "VIP_44_", outCX, 44.0, true)
			buildWoodDiningTable(outTag .. "VIP_80_", outCX, 80.0, true)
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
end

return RestaurantExpansionBuilder
