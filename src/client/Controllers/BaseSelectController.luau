--!strict

-- BaseSelectController: Cinematic City Flyover Camera + Immediate 4-Base Co-op Center Modal.
-- On join, the camera smoothly flies around the city and circles Central Park while the
-- translucent 4-Base Co-op Center Modal opens immediately so players can pick a base right away.
-- Hovering a base subtly pans the camera toward that base's quadrant; claiming a base plays a
-- smooth swoop-in transition to the player's Castle Base before revealing the full gameplay HUD.

export type ChooseBaseCallback = (slot: "North" | "South" | "East" | "West" | "Auto") -> ()

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ContextActionService = game:GetService("ContextActionService")

type BaseOptionSpec = {
	Slot: "North" | "South" | "East" | "West",
	Title: string,
	ZoneLabel: string,
	SupplyText: string,
	Accent: Color3,
	Direction: Vector3,
}

local BaseSelectController = {}

local C_OBS = Color3.fromRGB(11, 13, 18)
local C_PANEL = Color3.fromRGB(15, 18, 26)
local C_CARD = Color3.fromRGB(20, 24, 34)
local C_BORDER = Color3.fromRGB(54, 62, 78)
local C_BRASS = Color3.fromRGB(198, 162, 84)
local C_GOLD = Color3.fromRGB(244, 214, 134)
local C_TEXT = Color3.fromRGB(238, 236, 228)
local C_MUTED = Color3.fromRGB(172, 178, 192)
local C_EMERALD = Color3.fromRGB(36, 138, 86)
local C_CRIMSON = Color3.fromRGB(154, 38, 46)
local C_DISABLED = Color3.fromRGB(36, 40, 50)

local BASE_OPTIONS: { BaseOptionSpec } = {
	{
		Slot = "North",
		Title = "NORTH CASTLE",
		ZoneLabel = "PURPLE SYNDICATE",
		SupplyText = "Near Veg Farm & Butcher Ranch",
		Accent = Color3.fromRGB(142, 82, 224),
		Direction = Vector3.new(0, 0, -1),
	},
	{
		Slot = "South",
		Title = "SOUTH CASTLE",
		ZoneLabel = "GOLD SYNDICATE",
		SupplyText = "Near Fishing Port & Fruit Orchard",
		Accent = Color3.fromRGB(218, 168, 52),
		Direction = Vector3.new(0, 0, 1),
	},
	{
		Slot = "East",
		Title = "EAST CASTLE",
		ZoneLabel = "CYAN SYNDICATE",
		SupplyText = "Near Butcher Ranch & Fishing Port",
		Accent = Color3.fromRGB(48, 162, 224),
		Direction = Vector3.new(1, 0, 0),
	},
	{
		Slot = "West",
		Title = "WEST CASTLE",
		ZoneLabel = "CRIMSON SYNDICATE",
		SupplyText = "Near Veg Farm & Fruit Orchard",
		Accent = Color3.fromRGB(214, 66, 72),
		Direction = Vector3.new(-1, 0, 0),
	},
}

-- Cinematic Flyover + Circle-Center Camera tuning (clears 103-stud skyline & stays inside 512-stud streaming target!)
local ORBIT_CENTER = Vector3.new(0, 20, 0)
local ORBIT_BASE_RADIUS = 268
local ORBIT_RADIUS_SWING = 64 -- smoothly breathes between ~204 and ~332 studs
local ORBIT_BASE_HEIGHT = 152
local ORBIT_HEIGHT_SWING = 22 -- smoothly glides between ~130 and ~174 studs
local ORBIT_ANGULAR_SPEED = 0.14 -- calm, cinematic full orbit (~45s)
local ORBIT_FOV = 64
local DEFAULT_GAME_FOV = 70
local SWOOP_DURATION = 1.05
local MOVE_FREEZE_ACTION = "FoodEmpire_BaseSelectFreezeMove"

local dedicatedGuiRef: ScreenGui? = nil
local exploreDock: Frame? = nil
local exploreStatsLabel: TextLabel? = nil
local pickerBackdrop: Frame? = nil
local modalScaleRef: UIScale? = nil
local noticeBar: Frame? = nil
local noticeLabel: TextLabel? = nil
local claimButtons: { [string]: TextButton } = {}
local statusLabels: { [string]: TextLabel } = {}
local countBadges: { [string]: TextLabel } = {}
local cardStrokes: { [string]: UIStroke } = {}

local hiddenGameplayGuis: { [ScreenGui]: boolean } = {}
local guiAddedConn: RBXScriptConnection? = nil
local viewportConn: RBXScriptConnection? = nil
local camChangedConn: RBXScriptConnection? = nil
local camRenderConn: RBXScriptConnection? = nil

local isPreGameActive = true
local isPickerOpen = true -- Immediately open Team Select Center Modal on spawn!
local pendingChoice = false
local moveFrozen = false

-- Live cinematic camera state
local orbitAngle = 0.65
local hoveredSlot: string? = nil
local currentCamPos: Vector3? = nil
local currentLookPos: Vector3? = nil
local isSwooping = false
local swoopElapsed = 0
local swoopStartPos = Vector3.new(268, 152, 0)
local swoopStartLook = ORBIT_CENTER
local swoopFallbackSlot: string? = nil
local savedFov = DEFAULT_GAME_FOV

local function makeCorner(parent: Instance, radius: number): ()
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function makeStroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
	return s
end

local function setMovementFrozen(freeze: boolean): ()
	if freeze == moveFrozen then
		return
	end
	moveFrozen = freeze
	if freeze then
		ContextActionService:BindActionAtPriority(
			MOVE_FREEZE_ACTION,
			function()
				return Enum.ContextActionResult.Sink
			end,
			false,
			Enum.ContextActionPriority.High.Value + 50,
			Enum.KeyCode.W,
			Enum.KeyCode.A,
			Enum.KeyCode.S,
			Enum.KeyCode.D,
			Enum.KeyCode.Up,
			Enum.KeyCode.Down,
			Enum.KeyCode.Left,
			Enum.KeyCode.Right,
			Enum.KeyCode.Space
		)
	else
		ContextActionService:UnbindAction(MOVE_FREEZE_ACTION)
	end
end

local function getBaseDirection(slot: string?): Vector3?
	if not slot then
		return nil
	end
	for _, opt in ipairs(BASE_OPTIONS) do
		if opt.Slot == slot then
			return opt.Direction
		end
	end
	return nil
end

local function computeOrbitTargets(angle: number): (Vector3, Vector3)
	local radius = ORBIT_BASE_RADIUS + math.sin(angle * 0.65) * ORBIT_RADIUS_SWING
	local height = ORBIT_BASE_HEIGHT + math.cos(angle * 0.65) * ORBIT_HEIGHT_SWING
	local pos = Vector3.new(math.cos(angle) * radius, height, math.sin(angle) * radius)

	-- Gentle figure-drift around Central Park; smoothly pans toward a Castle Base when hovered
	local drift = Vector3.new(math.cos(angle * 0.5) * 32, 0, math.sin(angle * 0.5) * 32)
	local look = ORBIT_CENTER + drift
	local hoverDir = getBaseDirection(hoveredSlot)
	if hoverDir then
		look = ORBIT_CENTER + hoverDir * 240 + Vector3.new(0, 10, 0)
	end
	return pos, look
end

local function restorePlayerCamera(): ()
	if camRenderConn then
		camRenderConn:Disconnect()
		camRenderConn = nil
	end
	isSwooping = false
	currentCamPos = nil
	currentLookPos = nil

	local cam = Workspace.CurrentCamera
	if cam then
		cam.CameraType = Enum.CameraType.Custom
		cam.FieldOfView = savedFov
		local lp = Players.LocalPlayer
		local char = if lp then lp.Character else nil
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		if hum then
			cam.CameraSubject = hum
		end
	end
end

local function getSwoopDestination(): (Vector3, Vector3)
	local fallbackDir = getBaseDirection(swoopFallbackSlot) or Vector3.new(0, 0, 1)
	local basePos = fallbackDir * 748 + Vector3.new(0, 6, 0)
	local map = Workspace:FindFirstChild("FoodEmpireMap")
	local bases = if map then map:FindFirstChild("PlayerBases") else nil
	local baseModel = if bases and swoopFallbackSlot then bases:FindFirstChild(swoopFallbackSlot .. "Base") else nil
	local baseSpawn = if baseModel then baseModel:FindFirstChild("BaseSpawn") else nil
	if baseSpawn and baseSpawn:IsA("BasePart") then
		basePos = baseSpawn.Position + Vector3.new(0, 5, 0)
	end

	local lp = Players.LocalPlayer
	local char = if lp then lp.Character else nil
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	-- Only track character root once it has teleported near the chosen base (avoids snapping from Central Park!)
	if root and root:IsA("BasePart") and (root.Position - basePos).Magnitude < 180 then
		local p = root.Position
		local back = -root.CFrame.LookVector
		local horiz = Vector3.new(back.X, 0, back.Z)
		local dir = if horiz.Magnitude > 0.05 then horiz.Unit else fallbackDir
		return p + dir * 20 + Vector3.new(0, 9, 0), p + Vector3.new(0, 2, 0)
	end
	return basePos - fallbackDir * 24 + Vector3.new(0, 12, 0), basePos
end

local function ensureCinematicCameraRunning(): ()
	if camRenderConn then
		return
	end
	local cam = Workspace.CurrentCamera
	if cam then
		if cam.FieldOfView >= 50 and cam.FieldOfView <= 95 and cam.FieldOfView ~= ORBIT_FOV then
			savedFov = cam.FieldOfView
		end
	end

	local initPos, initLook = computeOrbitTargets(orbitAngle)
	currentCamPos = initPos
	currentLookPos = initLook

	camRenderConn = RunService.RenderStepped:Connect(function(dt: number)
		local activeCam = Workspace.CurrentCamera
		if not activeCam then
			return
		end
		local clampedDt = math.min(dt, 0.05)

		if isSwooping then
			swoopElapsed += clampedDt
			local alpha = math.clamp(swoopElapsed / SWOOP_DURATION, 0, 1)
			local eased = 1 - ((1 - alpha) ^ 3)
			local destPos, destLook = getSwoopDestination()
			local pos = swoopStartPos:Lerp(destPos, eased)
			local look = swoopStartLook:Lerp(destLook, eased)

			activeCam.CameraType = Enum.CameraType.Scriptable
			activeCam.FieldOfView = ORBIT_FOV + (savedFov - ORBIT_FOV) * eased
			activeCam.CFrame = CFrame.lookAt(pos, look)
			activeCam.Focus = CFrame.new(look)

			if alpha >= 1 then
				restorePlayerCamera()
			end
			return
		end

		if not (isPreGameActive and isPickerOpen) then
			restorePlayerCamera()
			return
		end

		orbitAngle += clampedDt * ORBIT_ANGULAR_SPEED
		local targetPos, targetLook = computeOrbitTargets(orbitAngle)
		local smoothAlpha = 1 - math.exp(-clampedDt * 3.2)

		local curPos = currentCamPos or targetPos
		local curLook = currentLookPos or targetLook
		curPos = curPos:Lerp(targetPos, smoothAlpha)
		curLook = curLook:Lerp(targetLook, smoothAlpha)
		currentCamPos = curPos
		currentLookPos = curLook

		activeCam.CameraType = Enum.CameraType.Scriptable
		activeCam.FieldOfView = activeCam.FieldOfView + (ORBIT_FOV - activeCam.FieldOfView) * smoothAlpha
		activeCam.CFrame = CFrame.lookAt(curPos, curLook)
		activeCam.Focus = CFrame.new(curLook)
	end)
end

local function startClaimSwoop(baseSlot: string?): ()
	swoopFallbackSlot = baseSlot
	if not camRenderConn then
		restorePlayerCamera()
		return
	end
	local cam = Workspace.CurrentCamera
	swoopStartPos = currentCamPos or (if cam then cam.CFrame.Position else Vector3.new(ORBIT_BASE_RADIUS, ORBIT_BASE_HEIGHT, 0))
	swoopStartLook = currentLookPos or ORBIT_CENTER
	swoopElapsed = 0
	isSwooping = true
end

local function updateResponsiveModalScale(): ()
	if not modalScaleRef then
		return
	end
	local cam = Workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	local scaleX = (vp.X - 28) / 728
	local scaleY = (vp.Y - 28) / 510
	modalScaleRef.Scale = math.clamp(math.min(1, scaleX, scaleY), 0.56, 1)
end

-- Hide ALL gameplay ScreenGuis & world ProximityPrompts while in Pre-Game / Base Select
local function setGameplayHUDHidden(hidden: boolean): ()
	local lp = Players.LocalPlayer
	local pg = lp and lp:FindFirstChildOfClass("PlayerGui")

	if pg then
		if hidden then
			for _, child in ipairs(pg:GetChildren()) do
				if child:IsA("ScreenGui") and child ~= dedicatedGuiRef then
					if hiddenGameplayGuis[child] == nil then
						hiddenGameplayGuis[child] = child.Enabled
					end
					child.Enabled = false
				end
			end
			if not guiAddedConn then
				guiAddedConn = pg.ChildAdded:Connect(function(child: Instance)
					if isPreGameActive and child:IsA("ScreenGui") and child ~= dedicatedGuiRef then
						if hiddenGameplayGuis[child] == nil then
							hiddenGameplayGuis[child] = child.Enabled
						end
						child.Enabled = false
					end
				end)
			end
		else
			if guiAddedConn then
				guiAddedConn:Disconnect()
				guiAddedConn = nil
			end
			for guiObj, wasEnabled in pairs(hiddenGameplayGuis) do
				if guiObj.Parent then
					guiObj.Enabled = wasEnabled
				end
			end
			table.clear(hiddenGameplayGuis)
		end
	end

	ProximityPromptService.Enabled = not hidden
end

local function syncPreGameVisibility(): ()
	if not dedicatedGuiRef then
		return
	end
	if not isPreGameActive then
		dedicatedGuiRef.Enabled = false
		if exploreDock then exploreDock.Visible = false end
		if pickerBackdrop then pickerBackdrop.Visible = false end
		setMovementFrozen(false)
		return
	end

	dedicatedGuiRef.Enabled = true
	if exploreDock then
		exploreDock.Visible = not isPickerOpen
	end
	if pickerBackdrop then
		pickerBackdrop.Visible = isPickerOpen
	end
	setMovementFrozen(isPickerOpen)

	if isPickerOpen then
		isSwooping = false
		ensureCinematicCameraRunning()
	else
		restorePlayerCamera()
	end
end

function BaseSelectController.IsOpen(): boolean
	return isPreGameActive
end

function BaseSelectController.Init(parentGui: ScreenGui, onChooseBase: ChooseBaseCallback): ()
	local hostParent: Instance = parentGui.Parent or parentGui
	local existingGui = hostParent:FindFirstChild("BaseSelectScreenGui")
	if existingGui then
		existingGui:Destroy()
	end
	local dedicatedGui = Instance.new("ScreenGui")
	dedicatedGui.Name = "BaseSelectScreenGui"
	dedicatedGui.DisplayOrder = 120
	dedicatedGui.ResetOnSpawn = false
	dedicatedGui.IgnoreGuiInset = true
	dedicatedGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	dedicatedGui.Parent = hostParent
	dedicatedGuiRef = dedicatedGui

	-- =========================================================================
	-- OPTIONAL EXPLORE DOCK (Shown only if player clicks "EXPLORE CITY")
	-- =========================================================================
	local dock = Instance.new("Frame")
	dock.Name = "ExplorePlayDock"
	dock.AnchorPoint = Vector2.new(0.5, 1)
	dock.Position = UDim2.new(0.5, 0, 1, -28)
	dock.Size = UDim2.fromOffset(368, 96)
	dock.BackgroundColor3 = C_PANEL
	dock.BackgroundTransparency = 0.08
	dock.Visible = false
	dock.ZIndex = 61
	dock.Parent = dedicatedGui
	makeCorner(dock, 12)
	makeStroke(dock, C_BRASS, 1.6)
	exploreDock = dock

	local dockTrim = Instance.new("Frame")
	dockTrim.Size = UDim2.new(1, 0, 0, 3)
	dockTrim.BackgroundColor3 = C_BRASS
	dockTrim.BorderSizePixel = 0
	dockTrim.ZIndex = 62
	dockTrim.Parent = dock

	local dockHeader = Instance.new("TextLabel")
	dockHeader.Position = UDim2.new(0, 14, 0, 9)
	dockHeader.Size = UDim2.new(1, -28, 0, 16)
	dockHeader.BackgroundTransparency = 1
	dockHeader.Font = Enum.Font.GothamBlack
	dockHeader.Text = "FOOD EMPIRES  •  EXPLORE MODE"
	dockHeader.TextSize = 11
	dockHeader.TextColor3 = C_GOLD
	dockHeader.ZIndex = 62
	dockHeader.Parent = dock

	local dockSub = Instance.new("TextLabel")
	dockSub.Name = "ExploreStatsLabel"
	dockSub.Position = UDim2.new(0, 14, 0, 25)
	dockSub.Size = UDim2.new(1, -28, 0, 14)
	dockSub.BackgroundTransparency = 1
	dockSub.Font = Enum.Font.GothamMedium
	dockSub.Text = "Walk & explore freely — click PLAY when ready to pick a base!"
	dockSub.TextSize = 10
	dockSub.TextColor3 = C_MUTED
	dockSub.ZIndex = 62
	dockSub.Parent = dock
	exploreStatsLabel = dockSub

	local playBtn = Instance.new("TextButton")
	playBtn.Name = "PlayBtn"
	playBtn.AnchorPoint = Vector2.new(0.5, 1)
	playBtn.Position = UDim2.new(0.5, 0, 1, -10)
	playBtn.Size = UDim2.new(1, -28, 0, 40)
	playBtn.BackgroundColor3 = C_EMERALD
	playBtn.AutoButtonColor = true
	playBtn.Font = Enum.Font.GothamBlack
	playBtn.Text = "PLAY  •  CHOOSE YOUR BASE"
	playBtn.TextSize = 15
	playBtn.TextColor3 = Color3.new(1, 1, 1)
	playBtn.ZIndex = 63
	playBtn.Parent = dock
	makeCorner(playBtn, 8)
	makeStroke(playBtn, Color3.fromRGB(116, 224, 158), 1.4)

	playBtn.MouseButton1Click:Connect(function()
		isPickerOpen = true
		syncPreGameVisibility()
	end)

	-- =========================================================================
	-- IMMEDIATE 4-BASE CO-OP CENTER MODAL (OPEN OVER LIVE CINEMATIC FLYOVER!)
	-- =========================================================================
	local backdrop = Instance.new("Frame")
	backdrop.Name = "BasePickerBackdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.fromRGB(7, 9, 14)
	backdrop.BackgroundTransparency = 0.72 -- Light tint so the orbiting city flyover shines behind the modal!
	backdrop.ZIndex = 64
	backdrop.Visible = true
	backdrop.Active = true
	backdrop.Parent = dedicatedGui
	pickerBackdrop = backdrop

	local modal = Instance.new("Frame")
	modal.Name = "BaseSelectModal"
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.5)
	modal.Size = UDim2.fromOffset(704, 488)
	modal.BackgroundColor3 = C_PANEL
	modal.BackgroundTransparency = 0.14
	modal.ZIndex = 65
	modal.Parent = backdrop
	makeCorner(modal, 12)
	makeStroke(modal, C_BRASS, 1.8)

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 1
	uiScale.Parent = modal
	modalScaleRef = uiScale

	local pTrim = Instance.new("Frame")
	pTrim.Size = UDim2.new(1, 0, 0, 3)
	pTrim.BackgroundColor3 = C_BRASS
	pTrim.BorderSizePixel = 0
	pTrim.ZIndex = 66
	pTrim.Parent = modal

	local title = Instance.new("TextLabel")
	title.Position = UDim2.new(0, 24, 0, 16)
	title.Size = UDim2.new(1, -210, 0, 28)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "FOOD EMPIRES  •  CHOOSE YOUR BASE"
	title.TextSize = 20
	title.TextColor3 = C_GOLD
	title.ZIndex = 66
	title.Parent = modal

	local keepExploreBtn = Instance.new("TextButton")
	keepExploreBtn.Name = "KeepExploringBtn"
	keepExploreBtn.AnchorPoint = Vector2.new(1, 0)
	keepExploreBtn.Position = UDim2.new(1, -22, 0, 16)
	keepExploreBtn.Size = UDim2.fromOffset(124, 28)
	keepExploreBtn.BackgroundColor3 = C_CARD
	keepExploreBtn.BackgroundTransparency = 0.12
	keepExploreBtn.Font = Enum.Font.GothamBold
	keepExploreBtn.Text = "EXPLORE CITY"
	keepExploreBtn.TextSize = 10
	keepExploreBtn.TextColor3 = C_TEXT
	keepExploreBtn.ZIndex = 67
	keepExploreBtn.Parent = modal
	makeCorner(keepExploreBtn, 6)
	makeStroke(keepExploreBtn, C_BORDER, 1)
	keepExploreBtn.MouseButton1Click:Connect(function()
		hoveredSlot = nil
		isPickerOpen = false
		syncPreGameVisibility()
	end)

	local sub = Instance.new("TextLabel")
	sub.Position = UDim2.new(0, 24, 0, 46)
	sub.Size = UDim2.new(1, -48, 0, 18)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.GothamMedium
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.Text = "Claim an open base (0/2) to host, or join a comrade's 1/2 base to share HQ, Warehouses & Turf."
	sub.TextSize = 11.5
	sub.TextColor3 = C_MUTED
	sub.ZIndex = 66
	sub.Parent = modal

	local nBar = Instance.new("Frame")
	nBar.Name = "NoticeBar"
	nBar.Position = UDim2.new(0, 24, 0, 70)
	nBar.Size = UDim2.new(1, -48, 0, 26)
	nBar.BackgroundColor3 = Color3.fromRGB(46, 18, 24)
	nBar.Visible = false
	nBar.ZIndex = 66
	nBar.Parent = modal
	makeCorner(nBar, 6)
	makeStroke(nBar, C_CRIMSON, 1.2)
	noticeBar = nBar

	local nLbl = Instance.new("TextLabel")
	nLbl.Position = UDim2.new(0, 10, 0, 0)
	nLbl.Size = UDim2.new(1, -20, 1, 0)
	nLbl.BackgroundTransparency = 1
	nLbl.Font = Enum.Font.GothamBold
	nLbl.TextXAlignment = Enum.TextXAlignment.Left
	nLbl.Text = ""
	nLbl.TextSize = 11
	nLbl.TextColor3 = Color3.fromRGB(252, 188, 184)
	nLbl.TextTruncate = Enum.TextTruncate.AtEnd
	nLbl.ZIndex = 67
	nLbl.Parent = nBar
	noticeLabel = nLbl

	local gridHolder = Instance.new("Frame")
	gridHolder.Position = UDim2.new(0, 24, 0, 102)
	gridHolder.Size = UDim2.new(1, -48, 0, 326)
	gridHolder.BackgroundTransparency = 1
	gridHolder.ZIndex = 66
	gridHolder.Parent = modal

	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(320, 154)
	grid.CellPadding = UDim2.fromOffset(16, 14)
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.VerticalAlignment = Enum.VerticalAlignment.Top
	grid.Parent = gridHolder

	for _, opt in ipairs(BASE_OPTIONS) do
		local card = Instance.new("Frame")
		card.Name = "Card_" .. opt.Slot
		card.BackgroundColor3 = C_CARD
		card.BackgroundTransparency = 0.12
		card.ZIndex = 66
		card.Parent = gridHolder
		makeCorner(card, 10)
		local cStroke = makeStroke(card, C_BORDER, 1.4)
		cardStrokes[opt.Slot] = cStroke

		local accentBar = Instance.new("Frame")
		accentBar.Size = UDim2.new(1, 0, 0, 4)
		accentBar.BackgroundColor3 = opt.Accent
		accentBar.BorderSizePixel = 0
		accentBar.ZIndex = 67
		accentBar.Parent = card

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Position = UDim2.new(0, 14, 0, 12)
		nameLbl.Size = UDim2.new(1, -108, 0, 22)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Font = Enum.Font.GothamBlack
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.Text = opt.Title
		nameLbl.TextSize = 15
		nameLbl.TextColor3 = C_TEXT
		nameLbl.ZIndex = 67
		nameLbl.Parent = card

		local badge = Instance.new("TextLabel")
		badge.Name = "CountBadge"
		badge.AnchorPoint = Vector2.new(1, 0)
		badge.Position = UDim2.new(1, -14, 0, 12)
		badge.Size = UDim2.fromOffset(80, 22)
		badge.BackgroundColor3 = C_OBS
		badge.Font = Enum.Font.GothamBlack
		badge.Text = "0/2 OPEN"
		badge.TextSize = 10
		badge.TextColor3 = Color3.fromRGB(116, 224, 158)
		badge.ZIndex = 67
		badge.Parent = card
		makeCorner(badge, 5)
		makeStroke(badge, opt.Accent, 1.1)
		countBadges[opt.Slot] = badge

		local zoneLbl = Instance.new("TextLabel")
		zoneLbl.Position = UDim2.new(0, 14, 0, 36)
		zoneLbl.Size = UDim2.new(1, -28, 0, 16)
		zoneLbl.BackgroundTransparency = 1
		zoneLbl.Font = Enum.Font.GothamBold
		zoneLbl.TextXAlignment = Enum.TextXAlignment.Left
		zoneLbl.Text = opt.ZoneLabel .. "  •  " .. opt.SupplyText
		zoneLbl.TextSize = 10
		zoneLbl.TextColor3 = C_MUTED
		zoneLbl.TextTruncate = Enum.TextTruncate.AtEnd
		zoneLbl.ZIndex = 67
		zoneLbl.Parent = card

		local statusBox = Instance.new("Frame")
		statusBox.Position = UDim2.new(0, 14, 0, 58)
		statusBox.Size = UDim2.new(1, -28, 0, 34)
		statusBox.BackgroundColor3 = C_OBS
		statusBox.BackgroundTransparency = 0.14
		statusBox.ZIndex = 67
		statusBox.Parent = card
		makeCorner(statusBox, 6)
		makeStroke(statusBox, C_BORDER, 1)

		local statusLbl = Instance.new("TextLabel")
		statusLbl.Position = UDim2.new(0, 10, 0, 0)
		statusLbl.Size = UDim2.new(1, -20, 1, 0)
		statusLbl.BackgroundTransparency = 1
		statusLbl.Font = Enum.Font.GothamBold
		statusLbl.TextXAlignment = Enum.TextXAlignment.Left
		statusLbl.TextWrapped = true
		statusLbl.Text = "OPEN BASE  •  Claim to become Base Leader (Host)"
		statusLbl.TextSize = 10.5
		statusLbl.TextColor3 = C_GOLD
		statusLbl.ZIndex = 68
		statusLbl.Parent = statusBox
		statusLabels[opt.Slot] = statusLbl

		local btn = Instance.new("TextButton")
		btn.Name = "Claim_" .. opt.Slot
		btn.Position = UDim2.new(0, 14, 1, -46)
		btn.Size = UDim2.new(1, -28, 0, 34)
		btn.BackgroundColor3 = opt.Accent
		btn.Font = Enum.Font.GothamBlack
		btn.Text = "CLAIM " .. string.upper(opt.Slot) .. " BASE"
		btn.TextSize = 13
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.ZIndex = 68
		btn.Parent = card
		makeCorner(btn, 7)
		claimButtons[opt.Slot] = btn

		card.MouseEnter:Connect(function()
			hoveredSlot = opt.Slot
			cStroke.Thickness = 2.0
		end)
		card.MouseLeave:Connect(function()
			if hoveredSlot == opt.Slot then
				hoveredSlot = nil
			end
			cStroke.Thickness = 1.4
		end)

		btn.MouseButton1Click:Connect(function()
			if pendingChoice or not btn.Active then
				return
			end
			pendingChoice = true
			swoopFallbackSlot = opt.Slot
			task.delay(0.6, function()
				pendingChoice = false
			end)
			onChooseBase(opt.Slot)
		end)
	end

	local footHint = Instance.new("TextLabel")
	footHint.Position = UDim2.new(0, 24, 1, -44)
	footHint.Size = UDim2.new(1, -220, 0, 30)
	footHint.BackgroundTransparency = 1
	footHint.Font = Enum.Font.GothamMedium
	footHint.TextXAlignment = Enum.TextXAlignment.Left
	footHint.TextWrapped = true
	footHint.Text = "Tip: Base Leaders can kick a co-op partner or switch bases anytime from Empire [U]."
	footHint.TextSize = 11
	footHint.TextColor3 = C_MUTED
	footHint.ZIndex = 66
	footHint.Parent = modal

	local autoBtn = Instance.new("TextButton")
	autoBtn.Name = "QuickJoinBtn"
	autoBtn.AnchorPoint = Vector2.new(1, 1)
	autoBtn.Position = UDim2.new(1, -24, 1, -14)
	autoBtn.Size = UDim2.fromOffset(172, 34)
	autoBtn.BackgroundColor3 = C_CARD
	autoBtn.Font = Enum.Font.GothamBlack
	autoBtn.Text = "QUICK JOIN (AUTO)"
	autoBtn.TextSize = 11
	autoBtn.TextColor3 = C_GOLD
	autoBtn.ZIndex = 67
	autoBtn.Parent = modal
	makeCorner(autoBtn, 7)
	makeStroke(autoBtn, C_BRASS, 1.3)
	autoBtn.MouseButton1Click:Connect(function()
		if pendingChoice then
			return
		end
		pendingChoice = true
		task.delay(0.6, function()
			pendingChoice = false
		end)
		onChooseBase("Auto")
	end)

	local function bindViewportResize(): ()
		if viewportConn then
			viewportConn:Disconnect()
			viewportConn = nil
		end
		local cam = Workspace.CurrentCamera
		if cam then
			viewportConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveModalScale)
		end
		updateResponsiveModalScale()
	end
	if camChangedConn then
		camChangedConn:Disconnect()
	end
	camChangedConn = Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindViewportResize)
	bindViewportResize()

	-- Immediately open Center Modal + start cinematic city flyover camera on join!
	isPreGameActive = true
	isPickerOpen = true
	hoveredSlot = nil
	setGameplayHUDHidden(true)
	syncPreGameVisibility()
end

function BaseSelectController.Update(state: { [string]: any }): ()
	if not dedicatedGuiRef then
		return
	end

	local hasBase = typeof(state.BaseSlot) == "string" and state.BaseSlot ~= ""
	if hasBase then
		local wasInCinematic = isPreGameActive and isPickerOpen
		isPreGameActive = false
		isPickerOpen = false
		pendingChoice = false
		hoveredSlot = nil
		setGameplayHUDHidden(false)
		syncPreGameVisibility()
		if wasInCinematic then
			startClaimSwoop(state.BaseSlot)
		elseif camRenderConn and not isSwooping then
			restorePlayerCamera()
		end
		return
	end

	-- Player has no base yet (on join, switched bases, or kicked by Leader)
	local enteredPreGame = not isPreGameActive
	isPreGameActive = true
	setGameplayHUDHidden(true)

	local kickNotice = state.KickedFromBaseNotice
	if typeof(kickNotice) == "string" and kickNotice ~= "" then
		isPickerOpen = true
		if noticeBar and noticeLabel then
			noticeLabel.Text = kickNotice
			noticeBar.Visible = true
		end
	else
		if enteredPreGame then
			isPickerOpen = true
		end
		if noticeBar then
			noticeBar.Visible = false
		end
	end

	syncPreGameVisibility()

	local details = if typeof(state.BaseSlotDetails) == "table" then state.BaseSlotDetails else {}
	local totalOnline = 0
	local openBases = 0

	for _, opt in ipairs(BASE_OPTIONS) do
		local info = details[opt.Slot]
		local count = if typeof(info) == "table" then (tonumber(info.Count) or 0) else 0
		local maxC = if typeof(info) == "table" then (tonumber(info.Max) or 2) else 2
		local leaderName = if typeof(info) == "table" and typeof(info.LeaderName) == "string" then info.LeaderName else ""
		local partnerName = if typeof(info) == "table" and typeof(info.PartnerName) == "string" then info.PartnerName else ""
		local isFull = count >= maxC

		totalOnline += count
		if not isFull then
			openBases += 1
		end

		local badge = countBadges[opt.Slot]
		local stLbl = statusLabels[opt.Slot]
		local btn = claimButtons[opt.Slot]
		local stroke = cardStrokes[opt.Slot]

		if badge then
			if count == 0 then
				badge.Text = "0/2 OPEN"
				badge.TextColor3 = Color3.fromRGB(116, 224, 158)
			elseif count == 1 then
				badge.Text = "1/2 CO-OP"
				badge.TextColor3 = C_GOLD
			else
				badge.Text = "2/2 FULL"
				badge.TextColor3 = Color3.fromRGB(238, 118, 122)
			end
		end

		if stLbl then
			if count == 0 then
				stLbl.Text = "OPEN BASE  •  Claim to become Base Leader (Host)"
				stLbl.TextColor3 = C_TEXT
			elseif count == 1 then
				stLbl.Text = string.format("BASE LEADER: %s  •  1 Co-op Comrade Slot Open!", leaderName)
				stLbl.TextColor3 = C_GOLD
			else
				stLbl.Text = string.format("CO-OP FULL  •  %s (Leader) & %s", leaderName, partnerName)
				stLbl.TextColor3 = C_MUTED
			end
		end

		if btn then
			if isFull then
				btn.Active = false
				btn.AutoButtonColor = false
				btn.BackgroundColor3 = C_DISABLED
				btn.TextColor3 = C_MUTED
				btn.Text = "BASE FULL (2/2)"
			elseif count == 1 then
				btn.Active = true
				btn.AutoButtonColor = true
				btn.BackgroundColor3 = C_EMERALD
				btn.TextColor3 = Color3.new(1, 1, 1)
				btn.Text = string.format("JOIN %s'S BASE (2/2)", string.upper(string.sub(leaderName, 1, 14)))
			else
				btn.Active = true
				btn.AutoButtonColor = true
				btn.BackgroundColor3 = opt.Accent
				btn.TextColor3 = Color3.new(1, 1, 1)
				btn.Text = "CLAIM " .. string.upper(opt.Slot) .. " BASE (HOST)"
			end
		end

		if stroke then
			stroke.Color = if count == 1 then C_BRASS elseif isFull then C_BORDER else opt.Accent
			stroke.Thickness = if hoveredSlot == opt.Slot then 2.0 else 1.4
		end
	end

	if exploreStatsLabel then
		exploreStatsLabel.Text = string.format("Explore freely (%d/8 in bases • %d open) — click PLAY to begin!", totalOnline, openBases)
	end
end

return BaseSelectController
