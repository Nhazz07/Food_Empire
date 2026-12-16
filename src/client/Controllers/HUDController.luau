--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SectorConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("SectorConfig")
)
local TurfConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("TurfConfig")
)
local RestaurantSecurityConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("RestaurantSecurityConfig")
)
local CurrencyIconHelper = require("./CurrencyIconHelper")
local WaypointController = require("./WaypointController")
local AudioController = require("./AudioController")

export type OpenMenuCallback = (tabName: "Kitchen" | "Warehouses" | "Upgrades" | "Market" | "BlackMarket" | "Shop") -> ()
export type QuickServeCallback = () -> ()
export type ReturnHomeCallback = () -> ()
export type ToggleScooterCallback = () -> ()
export type AcceptExpressCallback = () -> ()

local HUDController = {}

local FONT_TITLE = Enum.Font.GothamBlack
local FONT_BODY = Enum.Font.GothamBold
local FONT_REG = Enum.Font.Gotham

local SECTOR_TAGS: { [string]: string } = {
	FishingPort = "FISH",
	VegetableFarm = "VEG",
	Ranch = "MEAT",
	FruitOrchard = "FRUIT",
}

-- Luxury "Noir Syndicate Bistro" Palette (Obsidian & Brushed Brass)
local C_OBS = Color3.fromRGB(14, 23, 38)
local C_OBS_DEEP = Color3.fromRGB(10, 17, 29)
local C_INNER = Color3.fromRGB(27, 40, 58)
local C_BORDER = Color3.fromRGB(61, 80, 103)
local C_GOLD = Color3.fromRGB(216, 174, 94)
local C_GOLD_DIM = Color3.fromRGB(132, 108, 58)
local C_BONE = Color3.fromRGB(244, 239, 230)
local C_ASH = Color3.fromRGB(195, 209, 226)
local C_EMERALD = Color3.fromRGB(46, 152, 92)
local C_EMERALD_BRIGHT = Color3.fromRGB(68, 178, 112)
local C_OXBLOOD = Color3.fromRGB(152, 34, 44)
local C_CRIMSON_BG = Color3.fromRGB(46, 19, 25)
local C_STEEL = Color3.fromRGB(62, 108, 156)
local C_VIOLET = Color3.fromRGB(142, 92, 212)

local screenGui: ScreenGui? = nil
local uiScaleInst: UIScale? = nil
local coinsLabel: TextLabel? = nil
local repLabel: TextLabel? = nil
local levelLabel: TextLabel? = nil
local xpSubLabel: TextLabel? = nil
local xpBarFill: Frame? = nil
local baseBadge: TextLabel? = nil
local baseAccentBar: Frame? = nil
local emperorBanner: TextLabel? = nil
local objectiveLabel: TextLabel? = nil
local vipOrderLabel: TextLabel? = nil
local expressOrderLabel: TextLabel? = nil
local expressAcceptBtn: TextButton? = nil
local sellBadgeBtn: TextButton? = nil
local sellTextLabel: TextLabel? = nil
local smokeMainLbl: TextLabel? = nil
local smokeKeyLabel: TextLabel? = nil
local smokeBtnRef: TextButton? = nil
local toastLabel: TextLabel? = nil
local receiptTicket: Frame? = nil
local receiptHeaderLbl: TextLabel? = nil
local receiptBodyLbl: TextLabel? = nil
local turfBlocksLabel: TextLabel? = nil
local turfIncomeLabel: TextLabel? = nil
local turfProgressFill: Frame? = nil
local turfAlertLabel: TextLabel? = nil
local parkVaultBtn: TextButton? = nil
local parkVaultLbl: TextLabel? = nil
local lowStockCard: Frame? = nil
local lowStockStroke: UIStroke? = nil
local lowStockTitleLbl: TextLabel? = nil
local lowStockDescLbl: TextLabel? = nil
local lowStockGpsBtn: TextButton? = nil
local latestSupplyGpsPos: Vector3 = Vector3.new(0, 4, 42)
local latestSupplyGpsLabel: string = "Central Park Mega Storage (100-300)"
local latestCentralParkVaultPos: Vector3 = Vector3.new(0, 4, 42)
local latestVaultReady: boolean = true
local activeBlockBanner: Frame? = nil
local activeBlockTitle: TextLabel? = nil
local activeBlockOwnerPill: TextLabel? = nil
local activeBlockFill: Frame? = nil
local activeBlockSub: TextLabel? = nil

-- Top-Right Customer Patience Queue Card (below UrbanTurfCard)
type PatienceRowUI = {
	Row: Frame,
	NameLbl: TextLabel,
	TimeLbl: TextLabel,
	BarFill: Frame,
}
local patienceCard: Frame? = nil
local patienceCardStroke: UIStroke? = nil
local patienceHeaderLabel: TextLabel? = nil
local patienceRows: { PatienceRowUI } = {}
local latestPatienceList: { { [string]: any } } = {}
local patienceReceivedAt = 0

-- Left-Rail Hired Security Contracts HUD Card (shows live MM:SS remaining contract & 20s respawn timers)
type CompanionRowUI = {
	Row: Frame,
	NameLbl: TextLabel,
	TimerLbl: TextLabel,
	BarFill: Frame,
}
local companionCard: Frame? = nil
local companionHeaderLabel: TextLabel? = nil
local companionRows: { CompanionRowUI } = {}
local latestCompanionList: { { [string]: any } } = {}
local companionReceivedAt = 0

-- Bottom-Center Integrated Combat, Vitals & Squad Widgets
local vitalsDockFrame: Frame? = nil
local playerHpFill: Frame? = nil
local playerHpLabel: TextLabel? = nil
local playerArmorFill: Frame? = nil
local playerArmorLabel: TextLabel? = nil
local tacticalGridFrame: Frame? = nil
local actionClusterFrame: Frame? = nil
local attackBtnRef: TextButton? = nil
local recallBtnRef: TextButton? = nil
local flashBtnRef: TextButton? = nil
local flashMainLbl: TextLabel? = nil
local c4BtnRef: TextButton? = nil
local c4MainLbl: TextLabel? = nil
local dashBtnRef: TextButton? = nil
local dashMainLbl: TextLabel? = nil

local latestTurfState: { [string]: any }? = nil
local turfProximityConn: RBXScriptConnection? = nil
local vitalsConn: RBXScriptConnection? = nil
local scaleConn: RBXScriptConnection? = nil
local hotbarWidthConn: RBXScriptConnection? = nil
local minimapAttrConns: { RBXScriptConnection } = {}
local sectorPills: { [string]: Frame } = {}
local sectorDots: { [string]: Frame } = {}
local sectorStatusLabels: { [string]: TextLabel } = {}
local toastToken = 0
local lastReceiptOrderNo = 0
local receiptHideToken = 0

local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local formatted = string.reverse(s):gsub("(%d%d%d)", "%1,")
	formatted = string.reverse(formatted)
	if string.sub(formatted, 1, 1) == "," then
		formatted = string.sub(formatted, 2)
	end
	return formatted
end

local function makeCorner(parent: Instance, radius: number): ()
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function makeBorderStroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
	return s
end

local function makeTextOutline(parent: GuiObject, thickness: number?): ()
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Color = Color3.fromRGB(10, 12, 18)
	s.Thickness = thickness or 1.4
	s.Transparency = 0.2
	s.Parent = parent
end

local function addSubtleGradient(parent: Instance, topCol: Color3, botCol: Color3): ()
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(topCol, botCol)
	g.Parent = parent
end

local function computeHudScale(): number
	local cam = Workspace.CurrentCamera
	if not cam then
		return 1
	end
	local vp = cam.ViewportSize
	if vp.X <= 1 or vp.Y <= 1 then
		return 1
	end
	return math.clamp(math.min(vp.X / 1360, vp.Y / 760), 0.62, 1.15)
end

-- Bespoke Matte Obsidian & Brushed Brass Dock Tile (ZERO rainbow cartoon fills!)
local function createDockGridButton(
	parent: Instance,
	name: string,
	labelText: string,
	keyHint: string,
	accentCol: Color3,
	_borderCol: Color3,
	_accentText: Color3,
	layoutOrder: number,
	onClick: () -> ()
): TextButton
	local baseBg = C_INNER:Lerp(accentCol, 0.13)
	local baseBorder = C_BORDER

	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.LayoutOrder = layoutOrder
	btn.BackgroundColor3 = baseBg
	btn.BackgroundTransparency = 0.02
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.ClipsDescendants = true
	btn.Parent = parent
	makeCorner(btn, 6)
	local stroke = makeBorderStroke(btn, baseBorder, 1.1)

	-- Subtle 2px top semantic micro-bar
	local topPip = Instance.new("Frame")
	topPip.Position = UDim2.fromOffset(0, 0)
	topPip.Size = UDim2.new(1, 0, 0, 2)
	topPip.BackgroundColor3 = accentCol
	topPip.BackgroundTransparency = 0.12
	topPip.BorderSizePixel = 0
	topPip.Active = false
	topPip.Parent = btn

	-- Tactile 3px dark bottom bevel lip
	local lip = Instance.new("Frame")
	lip.AnchorPoint = Vector2.new(0, 1)
	lip.Position = UDim2.fromScale(0, 1)
	lip.Size = UDim2.new(1, 0, 0, 3)
	lip.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	lip.BackgroundTransparency = 0.52
	lip.BorderSizePixel = 0
	lip.Active = false
	lip.Parent = btn

	local lbl = Instance.new("TextLabel")
	lbl.Name = "Label"
	local icons = {"Empire", "Food", "Storage", "Guard", "Market", "Robux"}
	CurrencyIconHelper.CreateCategoryIcon(btn, icons[layoutOrder] :: any, 23, UDim2.fromOffset(15, 5), 3)
	lbl.Position = UDim2.new(0, 2, 0, 29)
	lbl.Size = UDim2.new(1, -4, 0, 16)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBold
	lbl.Text = string.upper(labelText)
	lbl.TextSize = 10
	lbl.TextColor3 = C_BONE
	lbl.Active = false
	lbl.Parent = btn

	-- Recessed dark obsidian keycap pill
	local keyLbl = Instance.new("TextLabel")
	keyLbl.Name = "KeyCap"
	keyLbl.AnchorPoint = Vector2.new(0.5, 0)
	keyLbl.Position = UDim2.new(1, -11, 0, 6)
	keyLbl.Size = UDim2.fromOffset(15, 15)
	keyLbl.BackgroundColor3 = Color3.fromRGB(10, 11, 16)
	keyLbl.Font = Enum.Font.Oswald
	keyLbl.Text = keyHint
	keyLbl.TextSize = 11
	keyLbl.TextColor3 = C_GOLD
	keyLbl.Active = false
	keyLbl.Parent = btn
	makeCorner(keyLbl, 4)
	makeBorderStroke(keyLbl, Color3.fromRGB(48, 42, 32), 1.0)

	btn.MouseEnter:Connect(function()
		btn.BackgroundColor3 = Color3.fromRGB(28, 30, 39)
		stroke.Color = accentCol:Lerp(C_GOLD, 0.5)
	end)
	btn.MouseLeave:Connect(function()
		btn.BackgroundColor3 = baseBg
		stroke.Color = baseBorder
	end)
	btn.Activated:Connect(onClick)
	return btn
end

local function createTacticalTile(
	parent: Instance,
	name: string,
	titleText: string,
	keyText: string,
	bg: Color3,
	borderCol: Color3,
	keyCol: Color3,
	layoutOrder: number,
	cb: (() -> ())?
): (TextButton, TextLabel, TextLabel)
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.LayoutOrder = layoutOrder
	btn.BackgroundColor3 = bg
	btn.BackgroundTransparency = 0.05
	btn.AutoButtonColor = false
	btn.Text = ""
	btn.Parent = parent
	makeCorner(btn, 6)
	local stroke = makeBorderStroke(btn, borderCol, 1.2)

	local topLbl = Instance.new("TextLabel")
	topLbl.Name = "Title"
	topLbl.Position = UDim2.new(0, 2, 0, 5)
	topLbl.Size = UDim2.new(1, -4, 0, 14)
	topLbl.BackgroundTransparency = 1
	topLbl.Font = FONT_TITLE
	topLbl.Text = titleText
	topLbl.TextSize = 10
	topLbl.TextColor3 = C_BONE
	topLbl.Parent = btn

	local botLbl = Instance.new("TextLabel")
	botLbl.Name = "KeyLabel"
	botLbl.Position = UDim2.new(0, 2, 0, 21)
	botLbl.Size = UDim2.new(1, -4, 0, 13)
	botLbl.BackgroundTransparency = 1
	botLbl.Font = FONT_BODY
	botLbl.Text = keyText
	botLbl.TextSize = 9
	botLbl.TextColor3 = keyCol
	botLbl.Parent = btn

	btn.MouseEnter:Connect(function()
		btn.BackgroundColor3 = bg:Lerp(Color3.new(1, 1, 1), 0.12)
		stroke.Color = borderCol:Lerp(Color3.new(1, 1, 1), 0.2)
	end)
	btn.MouseLeave:Connect(function()
		btn.BackgroundColor3 = bg
		stroke.Color = borderCol
	end)
	btn.MouseButton1Click:Connect(function()
		if cb then
			cb()
		end
	end)
	return btn, topLbl, botLbl
end

local function syncBottomClusterOffsets(): ()
	local playerGui = Players.LocalPlayer:FindFirstChild("PlayerGui")
	local halfW = if playerGui and typeof(playerGui:GetAttribute("FoodEmpireHotbarHalfW")) == "number"
		then (playerGui:GetAttribute("FoodEmpireHotbarHalfW") :: number)
		else 207

	if vitalsDockFrame then
		vitalsDockFrame.Size = UDim2.fromOffset(math.max(360, halfW * 2), 24)
	end
	if tacticalGridFrame then
		tacticalGridFrame.Position = UDim2.new(0.5, -(halfW + 10), 1, -30)
	end
	if actionClusterFrame then
		actionClusterFrame.Position = UDim2.new(0.5, halfW + 10, 1, -30)
	end
end

local function getMinimapClearanceMetrics(): (number, number, number, number, number, number)
	local playerGui = Players.LocalPlayer:FindFirstChild("PlayerGui")
	local hudScale = if uiScaleInst and uiScaleInst.Scale > 0.1 then uiScaleInst.Scale else computeHudScale()
	local logicalH = 702
	if screenGui and screenGui.AbsoluteSize.Y > 1 then
		logicalH = screenGui.AbsoluteSize.Y / hudScale
	else
		local cam = Workspace.CurrentCamera
		if cam and cam.ViewportSize.Y > 1 then
			logicalH = math.max(320, (cam.ViewportSize.Y - 58) / hudScale)
		end
	end

	local mmW = 200
	local mmH = 236
	local mmBot = 14
	local mmRight = 14
	if playerGui then
		local attrW = playerGui:GetAttribute("FoodEmpireMinimapWidth")
		local attrH = playerGui:GetAttribute("FoodEmpireMinimapHeight")
		local attrBot = playerGui:GetAttribute("FoodEmpireMinimapBottomOffset")
		local attrRight = playerGui:GetAttribute("FoodEmpireMinimapRightOffset")
		if typeof(attrW) == "number" and attrW > 80 then
			mmW = attrW
		end
		if typeof(attrH) == "number" and attrH > 80 then
			mmH = attrH
		end
		if typeof(attrBot) == "number" and attrBot >= 0 then
			mmBot = attrBot
		end
		if typeof(attrRight) == "number" and attrRight >= 0 then
			mmRight = attrRight
		end
	end

	local minimapTopY = logicalH - mmBot - mmH
	return mmW, mmH, mmBot, mmRight, logicalH, minimapTopY
end

local function syncReceiptTicketPosition(): ()
	if not receiptTicket then
		return
	end
	local mmW, mmH, mmBot, mmRight, logicalH, minimapTopY = getMinimapClearanceMetrics()
	local ticketH = receiptTicket.Size.Y.Offset
	local railBottom = 146
	if patienceCard and patienceCard.Visible and patienceCard.Position.X.Offset > -50 then
		railBottom = math.max(railBottom, patienceCard.Position.Y.Offset + patienceCard.Size.Y.Offset)
	end
	if companionCard and companionCard.Visible and companionCard.Position.X.Offset > -50 then
		railBottom = math.max(railBottom, companionCard.Position.Y.Offset + companionCard.Size.Y.Offset)
	end

	-- Dock cleanly above minimap when space allows; otherwise slide cleanly to the left of the minimap
	if (minimapTopY - 10 - ticketH) >= (railBottom + 8) then
		receiptTicket.AnchorPoint = Vector2.new(1, 1)
		receiptTicket.Position = UDim2.new(1, -mmRight, 1, -(mmBot + mmH + 10))
	else
		local safeY = math.clamp(minimapTopY, 84, math.max(84, logicalH - 134 - ticketH))
		receiptTicket.AnchorPoint = Vector2.new(1, 0)
		receiptTicket.Position = UDim2.new(1, -(mmRight + mmW + 10), 0, safeY)
	end
end

function HUDController.Init(
	onOpenMenu: OpenMenuCallback,
	onQuickServe: QuickServeCallback,
	onReturnHome: ReturnHomeCallback?,
	onToggleScooter: ToggleScooterCallback?,
	onAcceptExpress: AcceptExpressCallback?,
	onSquadAttack: (() -> ())?,
	onSquadRecall: (() -> ())?,
	onThrowFlashbang: (() -> ())?,
	onDeployC4: (() -> ())?,
	onTriggerShadowDash: (() -> ())?
): ScreenGui
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

	local existing = playerGui:FindFirstChild("FoodEmpireHUD")
	if existing then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "FoodEmpireHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui
	screenGui = gui

	-- Viewport-responsive UIScale so ALL corners & docks stay zero-overlap from 720p/Studio up to 4K!
	local uis = Instance.new("UIScale")
	uis.Name = "ResponsiveHUDScale"
	uis.Scale = computeHudScale()
	uis.Parent = gui
	uiScaleInst = uis
	playerGui:SetAttribute("FoodEmpireHUDScale", uis.Scale)

	if scaleConn then
		scaleConn:Disconnect()
	end
	local function bindCameraResize(): ()
		local cam = Workspace.CurrentCamera
		if cam then
			local function onResize()
				local sc = computeHudScale()
				if uiScaleInst then
					uiScaleInst.Scale = sc
				end
				playerGui:SetAttribute("FoodEmpireHUDScale", sc)
			end
			onResize()
			scaleConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(onResize)
		end
	end
	bindCameraResize()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		if scaleConn then
			scaleConn:Disconnect()
		end
		bindCameraResize()
	end)

	-- =========================================================================
	-- 1. TOP-CENTER: UNIFIED LUXURY OBSIDIAN-GOLD EMPIRE HEADER BAR + TICKER
	-- =========================================================================
	local topBar = Instance.new("Frame")
	topBar.Name = "TopStatsBar"
	topBar.AnchorPoint = Vector2.new(0.5, 0)
	topBar.Position = UDim2.new(0.5, 0, 0, 8)
	topBar.Size = UDim2.fromOffset(600, 44)
	topBar.BackgroundColor3 = C_OBS
	topBar.BackgroundTransparency = 0.06
	topBar.Parent = gui
	makeCorner(topBar, 8)
	makeBorderStroke(topBar, C_GOLD, 1.3)
	addSubtleGradient(topBar, Color3.fromRGB(22, 26, 36), C_OBS_DEEP)

	local function addDivider(xOffset: number): ()
		local div = Instance.new("Frame")
		div.Position = UDim2.new(0, xOffset, 0, 8)
		div.Size = UDim2.new(0, 1, 1, -16)
		div.BackgroundColor3 = C_BORDER
		div.BorderSizePixel = 0
		div.Parent = topBar
	end

	-- Segment 1: Base Slot (0..154)
	local segBase = Instance.new("Frame")
	segBase.Name = "BaseSlot"
	segBase.Position = UDim2.new(0, 0, 0, 0)
	segBase.Size = UDim2.new(0, 154, 1, 0)
	segBase.BackgroundTransparency = 1
	segBase.Parent = topBar

	local bStrip = Instance.new("Frame")
	bStrip.Name = "AccentStrip"
	bStrip.Position = UDim2.new(0, 8, 0.5, -11)
	bStrip.Size = UDim2.fromOffset(4, 22)
	bStrip.BackgroundColor3 = C_GOLD
	bStrip.BorderSizePixel = 0
	bStrip.Parent = segBase
	makeCorner(bStrip, 2)
	baseAccentBar = bStrip

	local baseIcon = Instance.new("TextLabel")
	baseIcon.Position = UDim2.new(0, 17, 0.5, -11)
	baseIcon.Size = UDim2.fromOffset(22, 22)
	baseIcon.BackgroundColor3 = C_INNER
	baseIcon.Font = FONT_TITLE
	baseIcon.Text = "HQ"
	baseIcon.TextSize = 9
	baseIcon.TextColor3 = C_GOLD
	baseIcon.Parent = segBase
	makeCorner(baseIcon, 5)
	makeBorderStroke(baseIcon, C_GOLD_DIM, 1)

	local bLbl = Instance.new("TextLabel")
	bLbl.Name = "ValueText"
	bLbl.Position = UDim2.new(0, 45, 0, 0)
	bLbl.Size = UDim2.new(1, -50, 1, 0)
	bLbl.BackgroundTransparency = 1
	bLbl.Font = FONT_TITLE
	bLbl.Text = "BASE: --"
	bLbl.TextSize = 12
	bLbl.TextXAlignment = Enum.TextXAlignment.Left
	bLbl.TextColor3 = C_BONE
	bLbl.TextTruncate = Enum.TextTruncate.AtEnd
	bLbl.Parent = segBase
	baseBadge = bLbl
	addDivider(154)

	-- Segment 2: Gold Coins (154..292) with gleaming 24K vector Gold Coin icon!
	local segGold = Instance.new("Frame")
	segGold.Name = "Coins"
	segGold.Position = UDim2.new(0, 154, 0, 0)
	segGold.Size = UDim2.new(0, 138, 1, 0)
	segGold.BackgroundTransparency = 1
	segGold.Parent = topBar

	CurrencyIconHelper.CreateGoldCoin(segGold, 24, UDim2.new(0, 11, 0.5, -12), 4)

	local cLbl = Instance.new("TextLabel")
	cLbl.Name = "ValueText"
	cLbl.Position = UDim2.new(0, 41, 0, 0)
	cLbl.Size = UDim2.new(1, -46, 1, 0)
	cLbl.BackgroundTransparency = 1
	cLbl.Font = FONT_TITLE
	cLbl.Text = "90"
	cLbl.TextSize = 14
	cLbl.TextXAlignment = Enum.TextXAlignment.Left
	cLbl.TextColor3 = Color3.fromRGB(252, 224, 132)
	cLbl.Parent = segGold
	coinsLabel = cLbl
	addDivider(292)

	-- Segment 3: Level + Integrated XP Progress Bar (292..448)
	local segLvl = Instance.new("Frame")
	segLvl.Name = "Level"
	segLvl.Position = UDim2.new(0, 292, 0, 0)
	segLvl.Size = UDim2.new(0, 156, 1, 0)
	segLvl.BackgroundTransparency = 1
	segLvl.Parent = topBar

	local lvBadge = Instance.new("TextLabel")
	lvBadge.Position = UDim2.new(0, 12, 0.5, -11)
	lvBadge.Size = UDim2.fromOffset(22, 22)
	lvBadge.BackgroundColor3 = Color3.fromRGB(48, 36, 78)
	lvBadge.Font = FONT_TITLE
	lvBadge.Text = "LV"
	lvBadge.TextSize = 9
	lvBadge.TextColor3 = C_GOLD
	lvBadge.Parent = segLvl
	makeCorner(lvBadge, 5)
	makeBorderStroke(lvBadge, C_VIOLET, 1)

	local lLbl = Instance.new("TextLabel")
	lLbl.Name = "ValueText"
	lLbl.Position = UDim2.new(0, 42, 0, 4)
	lLbl.Size = UDim2.new(1, -48, 0, 15)
	lLbl.BackgroundTransparency = 1
	lLbl.Font = FONT_TITLE
	lLbl.Text = "LV. 1"
	lLbl.TextSize = 12
	lLbl.TextXAlignment = Enum.TextXAlignment.Left
	lLbl.TextColor3 = C_BONE
	lLbl.Parent = segLvl
	levelLabel = lLbl

	local xpBg = Instance.new("Frame")
	xpBg.Position = UDim2.new(0, 42, 0, 22)
	xpBg.Size = UDim2.new(1, -54, 0, 5)
	xpBg.BackgroundColor3 = C_OBS_DEEP
	xpBg.BorderSizePixel = 0
	xpBg.Parent = segLvl
	makeCorner(xpBg, 3)

	local xpFill = Instance.new("Frame")
	xpFill.Size = UDim2.fromScale(0.15, 1)
	xpFill.BackgroundColor3 = C_VIOLET
	xpFill.BorderSizePixel = 0
	xpFill.Parent = xpBg
	makeCorner(xpFill, 3)
	xpBarFill = xpFill

	local xpLbl = Instance.new("TextLabel")
	xpLbl.Position = UDim2.new(0, 42, 0, 28)
	xpLbl.Size = UDim2.new(1, -48, 0, 12)
	xpLbl.BackgroundTransparency = 1
	xpLbl.Font = FONT_BODY
	xpLbl.Text = "0 XP"
	xpLbl.TextSize = 9
	xpLbl.TextXAlignment = Enum.TextXAlignment.Left
	xpLbl.TextColor3 = C_ASH
	xpLbl.Parent = segLvl
	xpSubLabel = xpLbl
	addDivider(448)

	-- Segment 4: Reputation (448..600)
	local segRep = Instance.new("Frame")
	segRep.Name = "Reputation"
	segRep.Position = UDim2.new(0, 448, 0, 0)
	segRep.Size = UDim2.new(0, 152, 1, 0)
	segRep.BackgroundTransparency = 1
	segRep.Parent = topBar

	local repBadge = Instance.new("TextLabel")
	repBadge.Position = UDim2.new(0, 12, 0.5, -11)
	repBadge.Size = UDim2.fromOffset(22, 22)
	repBadge.BackgroundColor3 = C_CRIMSON_BG
	repBadge.Font = FONT_TITLE
	repBadge.Text = "R"
	repBadge.TextSize = 11
	repBadge.TextColor3 = Color3.fromRGB(228, 92, 102)
	repBadge.Parent = segRep
	makeCorner(repBadge, 5)
	makeBorderStroke(repBadge, C_OXBLOOD, 1)

	local rLbl = Instance.new("TextLabel")
	rLbl.Name = "ValueText"
	rLbl.Position = UDim2.new(0, 41, 0, 0)
	rLbl.Size = UDim2.new(1, -46, 1, 0)
	rLbl.BackgroundTransparency = 1
	rLbl.Font = FONT_TITLE
	rLbl.Text = "0 REP"
	rLbl.TextSize = 13
	rLbl.TextXAlignment = Enum.TextXAlignment.Left
	rLbl.TextColor3 = C_BONE
	rLbl.Parent = segRep
	repLabel = rLbl

	-- Slim Dual Sub-Ticker directly below Header Bar (Rank/Bistro Pill + Active Event Pill)
	local tickerRow = Instance.new("Frame")
	tickerRow.Name = "TopSubTicker"
	tickerRow.AnchorPoint = Vector2.new(0.5, 0)
	tickerRow.Position = UDim2.new(0.5, 0, 0, 56)
	tickerRow.Size = UDim2.fromOffset(640, 22)
	tickerRow.BackgroundTransparency = 1
	tickerRow.Parent = gui

	local tickerLayout = Instance.new("UIListLayout")
	tickerLayout.FillDirection = Enum.FillDirection.Horizontal
	tickerLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	tickerLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	tickerLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tickerLayout.Padding = UDim.new(0, 8)
	tickerLayout.Parent = tickerRow

	local emp = Instance.new("TextLabel")
	emp.Name = "FoodEmperorBanner"
	emp.LayoutOrder = 1
	emp.AutomaticSize = Enum.AutomaticSize.X
	emp.Size = UDim2.fromOffset(0, 22)
	emp.BackgroundColor3 = C_OBS
	emp.BackgroundTransparency = 0.08
	emp.Font = FONT_BODY
	emp.Text = "STREET RUNNER  |  1-STAR BISTRO"
	emp.TextSize = 10
	emp.TextColor3 = C_BONE
	emp.Parent = tickerRow
	makeCorner(emp, 5)
	makeBorderStroke(emp, C_BORDER, 1)
	local empPad = Instance.new("UIPadding")
	empPad.PaddingLeft = UDim.new(0, 10)
	empPad.PaddingRight = UDim.new(0, 10)
	empPad.Parent = emp
	emperorBanner = emp

	local evBanner = Instance.new("TextLabel")
	evBanner.Name = "ActiveEventBanner"
	evBanner.LayoutOrder = 2
	evBanner.AutomaticSize = Enum.AutomaticSize.X
	evBanner.Size = UDim2.fromOffset(0, 22)
	evBanner.BackgroundColor3 = C_CRIMSON_BG
	evBanner.BackgroundTransparency = 0.06
	evBanner.Font = FONT_TITLE
	evBanner.TextSize = 10
	evBanner.TextColor3 = C_GOLD
	evBanner.Parent = tickerRow
	makeCorner(evBanner, 5)
	makeBorderStroke(evBanner, C_OXBLOOD, 1)
	local evPad = Instance.new("UIPadding")
	evPad.PaddingLeft = UDim.new(0, 10)
	evPad.PaddingRight = UDim.new(0, 10)
	evPad.Parent = evBanner

	local function refreshEventText()
		local title = ReplicatedStorage:GetAttribute("ActiveEventTitle")
		evBanner.Text = string.upper(if typeof(title) == "string" then title else "CENTRAL MARKET OPEN")
	end
	refreshEventText()
	ReplicatedStorage:GetAttributeChangedSignal("ActiveEventTitle"):Connect(refreshEventText)

	-- =========================================================================
	-- 2. LEFT SIDEBAR: COMPACT 2x2 SHIPMENTS + UNIFIED ACTIVE ORDERS (COLLAPSIBLE!)
	-- =========================================================================
	local leftRail = Instance.new("Frame")
	leftRail.Name = "LeftOpsRail"
	leftRail.Position = UDim2.new(0, 14, 0, 62)
	leftRail.Size = UDim2.fromOffset(220, 410)
	leftRail.BackgroundTransparency = 1
	leftRail.Parent = gui

	local leftLayout = Instance.new("UIListLayout")
	leftLayout.FillDirection = Enum.FillDirection.Vertical
	leftLayout.SortOrder = Enum.SortOrder.LayoutOrder
	leftLayout.Padding = UDim.new(0, 8)
	leftLayout.Parent = leftRail

	-- Card 0: Smart Pulsing Low / Out-of-Stock Alert + 1-Click Supply GPS (only shown when unlocked stock <= 10!)
	local stockCard = Instance.new("Frame")
	stockCard.Name = "LowStockAlertCard"
	stockCard.LayoutOrder = 0
	stockCard.Size = UDim2.fromOffset(220, 48)
	stockCard.BackgroundColor3 = Color3.fromRGB(40, 14, 18)
	stockCard.BackgroundTransparency = 0.06
	stockCard.Visible = false
	stockCard.Parent = leftRail
	makeCorner(stockCard, 8)
	local stStroke = makeBorderStroke(stockCard, Color3.fromRGB(238, 72, 82), 1.5)
	lowStockCard = stockCard
	lowStockStroke = stStroke

	local stTitle = Instance.new("TextLabel")
	stTitle.Position = UDim2.new(0, 8, 0, 5)
	stTitle.Size = UDim2.new(1, -86, 0, 14)
	stTitle.BackgroundTransparency = 1
	stTitle.Font = FONT_TITLE
	stTitle.Text = "OUT OF STOCK: FISH!"
	stTitle.TextSize = 9.5
	stTitle.TextXAlignment = Enum.TextXAlignment.Left
	stTitle.TextColor3 = Color3.fromRGB(255, 112, 118)
	stTitle.TextTruncate = Enum.TextTruncate.AtEnd
	stTitle.Parent = stockCard
	lowStockTitleLbl = stTitle

	local stDesc = Instance.new("TextLabel")
	stDesc.Position = UDim2.new(0, 8, 0, 20)
	stDesc.Size = UDim2.new(1, -86, 0, 24)
	stDesc.BackgroundTransparency = 1
	stDesc.Font = FONT_REG
	stDesc.Text = "Raid Park Vault or Turf!"
	stDesc.TextSize = 10
	stDesc.TextWrapped = true
	stDesc.TextXAlignment = Enum.TextXAlignment.Left
	stDesc.TextYAlignment = Enum.TextYAlignment.Top
	stDesc.TextColor3 = C_BONE
	stDesc.Parent = stockCard
	lowStockDescLbl = stDesc

	local stGps = Instance.new("TextButton")
	stGps.Name = "SupplyGPSBtn"
	stGps.AnchorPoint = Vector2.new(1, 0.5)
	stGps.Position = UDim2.new(1, -7, 0.5, 0)
	stGps.Size = UDim2.fromOffset(70, 28)
	stGps.BackgroundColor3 = Color3.fromRGB(26, 132, 168)
	stGps.Font = FONT_TITLE
	stGps.Text = "GPS SUPPLY"
	stGps.TextSize = 9.5
	stGps.TextColor3 = Color3.new(1, 1, 1)
	stGps.AutoButtonColor = true
	stGps.Parent = stockCard
	makeCorner(stGps, 6)
	makeBorderStroke(stGps, Color3.fromRGB(112, 228, 255), 1.1)
	stGps.MouseButton1Click:Connect(function()
		AudioController.PlayClick()
		WaypointController.SetCustomWaypoint(latestSupplyGpsPos, latestSupplyGpsLabel)
		HUDController.ShowToast("GPS Locked -> " .. latestSupplyGpsLabel)
	end)
	lowStockGpsBtn = stGps

	-- Card 1: Compact 2x2 Corner Shipments
	local terrPanel = Instance.new("Frame")
	terrPanel.Name = "TerritoryStrip"
	terrPanel.LayoutOrder = 1
	terrPanel.Size = UDim2.fromOffset(220, 88)
	terrPanel.BackgroundColor3 = C_OBS
	terrPanel.BackgroundTransparency = 0.08
	terrPanel.Parent = leftRail
	makeCorner(terrPanel, 8)
	makeBorderStroke(terrPanel, C_GOLD_DIM, 1.1)

	local terrHeader = Instance.new("TextLabel")
	terrHeader.Position = UDim2.new(0, 10, 0, 5)
	terrHeader.Size = UDim2.new(1, -38, 0, 16)
	terrHeader.BackgroundTransparency = 1
	terrHeader.Font = FONT_TITLE
	terrHeader.Text = "MAFIA SHIPMENTS"
	terrHeader.TextSize = 10
	terrHeader.TextXAlignment = Enum.TextXAlignment.Left
	terrHeader.TextColor3 = C_GOLD
	terrHeader.Parent = terrPanel

	local shipGrid = Instance.new("Frame")
	shipGrid.Position = UDim2.new(0, 8, 0, 25)
	shipGrid.Size = UDim2.new(1, -16, 0, 56)
	shipGrid.BackgroundTransparency = 1
	shipGrid.Parent = terrPanel

	local shipGridLayout = Instance.new("UIGridLayout")
	shipGridLayout.CellSize = UDim2.fromOffset(99, 25)
	shipGridLayout.CellPadding = UDim2.fromOffset(6, 5)
	shipGridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	shipGridLayout.Parent = shipGrid

	local sectorOrder = { "FishingPort", "VegetableFarm", "FruitOrchard", "Ranch" }
	for idx, sectorId in ipairs(sectorOrder) do
		local tag = SECTOR_TAGS[sectorId] or "SEC"
		local pill = Instance.new("Frame")
		pill.Name = "ShipPill_" .. sectorId
		pill.LayoutOrder = idx
		pill.BackgroundColor3 = C_INNER
		pill.BackgroundTransparency = 0.08
		pill.Parent = shipGrid
		makeCorner(pill, 5)
		makeBorderStroke(pill, C_BORDER, 1)
		sectorPills[sectorId] = pill

		local dot = Instance.new("Frame")
		dot.Size = UDim2.fromOffset(7, 7)
		dot.Position = UDim2.new(0, 7, 0.5, -3)
		dot.BackgroundColor3 = SectorConfig.FactionColors.Neutral
		dot.BorderSizePixel = 0
		dot.Parent = pill
		makeCorner(dot, 4)
		sectorDots[sectorId] = dot

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Position = UDim2.new(0, 18, 0, 0)
		nameLbl.Size = UDim2.new(1, -22, 1, 0)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Font = FONT_BODY
		nameLbl.Text = tag .. " • --"
		nameLbl.TextSize = 9
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextColor3 = C_ASH
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl.Parent = pill
		sectorStatusLabels[sectorId] = nameLbl
	end

	-- Card 2: Unified Active Orders Card (Objective + VIP Critic + Express Delivery)
	local ordersPanel = Instance.new("Frame")
	ordersPanel.Name = "ActiveOrdersCard"
	ordersPanel.LayoutOrder = 2
	ordersPanel.Size = UDim2.fromOffset(220, 254)
	ordersPanel.BackgroundColor3 = C_OBS
	ordersPanel.BackgroundTransparency = 0.08
	ordersPanel.Parent = leftRail
	makeCorner(ordersPanel, 8)
	makeBorderStroke(ordersPanel, C_GOLD_DIM, 1.1)

	local ordersHeader = Instance.new("TextLabel")
	ordersHeader.Position = UDim2.new(0, 10, 0, 5)
	ordersHeader.Size = UDim2.new(1, -40, 0, 16)
	ordersHeader.BackgroundTransparency = 1
	ordersHeader.Font = FONT_TITLE
	ordersHeader.Text = "ACTIVE ORDERS"
	ordersHeader.TextSize = 10
	ordersHeader.TextXAlignment = Enum.TextXAlignment.Left
	ordersHeader.TextColor3 = C_GOLD
	ordersHeader.Parent = ordersPanel

	local ordersBody = Instance.new("Frame")
	ordersBody.Name = "Body"
	ordersBody.Position = UDim2.new(0, 8, 0, 25)
	ordersBody.Size = UDim2.new(1, -16, 1, -33)
	ordersBody.BackgroundTransparency = 1
	ordersBody.Parent = ordersPanel

	-- Collapse toggle button on Active Orders (minimizes during combat!)
	local ordersCollapsed = false
	local collapseOrdersBtn = Instance.new("TextButton")
	collapseOrdersBtn.Name = "CollapseBtn"
	collapseOrdersBtn.AnchorPoint = Vector2.new(1, 0)
	collapseOrdersBtn.Position = UDim2.new(1, -7, 0, 4)
	collapseOrdersBtn.Size = UDim2.fromOffset(20, 18)
	collapseOrdersBtn.BackgroundColor3 = C_INNER
	collapseOrdersBtn.Font = FONT_TITLE
	collapseOrdersBtn.Text = "−"
	collapseOrdersBtn.TextSize = 12
	collapseOrdersBtn.TextColor3 = C_ASH
	collapseOrdersBtn.Parent = ordersPanel
	makeCorner(collapseOrdersBtn, 4)
	makeBorderStroke(collapseOrdersBtn, C_BORDER, 1)
	collapseOrdersBtn.MouseButton1Click:Connect(function()
		ordersCollapsed = not ordersCollapsed
		ordersBody.Visible = not ordersCollapsed
		ordersPanel.Size = UDim2.fromOffset(220, if ordersCollapsed then 26 else 254)
		collapseOrdersBtn.Text = if ordersCollapsed then "+" else "−"
	end)

	-- Start Shipments compactly collapsed to keep early-game HUD clean (1-click "+" to expand anytime!)
	local shipCollapsed = true
	shipGrid.Visible = false
	terrPanel.Size = UDim2.fromOffset(220, 26)
	local collapseShipBtn = Instance.new("TextButton")
	collapseShipBtn.Name = "CollapseBtn"
	collapseShipBtn.AnchorPoint = Vector2.new(1, 0)
	collapseShipBtn.Position = UDim2.new(1, -7, 0, 4)
	collapseShipBtn.Size = UDim2.fromOffset(20, 18)
	collapseShipBtn.BackgroundColor3 = C_INNER
	collapseShipBtn.Font = FONT_TITLE
	collapseShipBtn.Text = "+"
	collapseShipBtn.TextSize = 12
	collapseShipBtn.TextColor3 = C_ASH
	collapseShipBtn.Parent = terrPanel
	makeCorner(collapseShipBtn, 4)
	makeBorderStroke(collapseShipBtn, C_BORDER, 1)
	collapseShipBtn.MouseButton1Click:Connect(function()
		shipCollapsed = not shipCollapsed
		shipGrid.Visible = not shipCollapsed
		terrPanel.Size = UDim2.fromOffset(220, if shipCollapsed then 26 else 88)
		collapseShipBtn.Text = if shipCollapsed then "+" else "−"
	end)

	local function makeOrderSection(name: string, yPos: number, height: number, title: string): Frame
		local sec = Instance.new("Frame")
		sec.Name = name
		sec.Position = UDim2.new(0, 0, 0, yPos)
		sec.Size = UDim2.new(1, 0, 0, height)
		sec.BackgroundColor3 = C_INNER
		sec.BackgroundTransparency = 0.08
		sec.Parent = ordersBody
		makeCorner(sec, 6)
		makeBorderStroke(sec, C_BORDER, 1)

		local hdr = Instance.new("TextLabel")
		hdr.Position = UDim2.new(0, 8, 0, 4)
		hdr.Size = UDim2.new(1, -16, 0, 14)
		hdr.BackgroundTransparency = 1
		hdr.Font = FONT_TITLE
		hdr.Text = title
		hdr.TextSize = 9
		hdr.TextXAlignment = Enum.TextXAlignment.Left
		hdr.TextColor3 = C_GOLD
		hdr.Parent = sec
		return sec
	end

	-- Section A: Objective
	local objSec = makeOrderSection("ObjectivePanel", 0, 62, "OBJECTIVE")
	local goalTxt = Instance.new("TextLabel")
	goalTxt.Position = UDim2.new(0, 8, 0, 18)
	goalTxt.Size = UDim2.new(1, -16, 1, -21)
	goalTxt.BackgroundTransparency = 1
	goalTxt.Font = FONT_REG
	goalTxt.TextWrapped = true
	goalTxt.TextXAlignment = Enum.TextXAlignment.Left
	goalTxt.TextYAlignment = Enum.TextYAlignment.Top
	goalTxt.TextSize = 9.5
	goalTxt.TextColor3 = C_BONE
	goalTxt.Text = "Steal a Mafia Seafood & Fish Shipment at Central Park [E] to supply your Seafood Warehouse."
	goalTxt.Parent = objSec
	objectiveLabel = goalTxt

	-- Section B: VIP Critic
	local vipSec = makeOrderSection("VIPOrderPanel", 67, 50, "VIP CRITIC")
	local vipTxt = Instance.new("TextLabel")
	vipTxt.Position = UDim2.new(0, 8, 0, 18)
	vipTxt.Size = UDim2.new(1, -16, 1, -21)
	vipTxt.BackgroundTransparency = 1
	vipTxt.Font = FONT_REG
	vipTxt.TextWrapped = true
	vipTxt.TextXAlignment = Enum.TextXAlignment.Left
	vipTxt.TextYAlignment = Enum.TextYAlignment.Top
	vipTxt.TextSize = 9.5
	vipTxt.TextColor3 = C_BONE
	vipTxt.Text = "Waiting for VIP Critic..."
	vipTxt.Parent = vipSec
	vipOrderLabel = vipTxt

	-- Section C: Express Delivery + Emerald ACCEPT EXPRESS Button
	local expSec = makeOrderSection("ExpressDeliveryPanel", 122, 98, "EXPRESS DELIVERY")
	local expTxt = Instance.new("TextLabel")
	expTxt.Position = UDim2.new(0, 8, 0, 18)
	expTxt.Size = UDim2.new(1, -16, 0, 44)
	expTxt.BackgroundTransparency = 1
	expTxt.Font = FONT_REG
	expTxt.TextWrapped = true
	expTxt.TextXAlignment = Enum.TextXAlignment.Left
	expTxt.TextYAlignment = Enum.TextYAlignment.Top
	expTxt.TextSize = 9.5
	expTxt.TextColor3 = C_BONE
	expTxt.Text = "Express dispatch pending..."
	expTxt.Parent = expSec
	expressOrderLabel = expTxt

	local expBtn = Instance.new("TextButton")
	expBtn.Name = "AcceptExpressBtn"
	expBtn.Position = UDim2.new(0, 8, 1, -30)
	expBtn.Size = UDim2.new(1, -16, 0, 24)
	expBtn.BackgroundColor3 = C_EMERALD
	expBtn.AutoButtonColor = false
	expBtn.Font = FONT_TITLE
	expBtn.Text = "ACCEPT EXPRESS"
	expBtn.TextSize = 10
	expBtn.TextColor3 = Color3.new(1, 1, 1)
	expBtn.Parent = expSec
	makeCorner(expBtn, 5)
	makeBorderStroke(expBtn, C_EMERALD_BRIGHT, 1)
	expBtn.MouseButton1Click:Connect(function()
		if onAcceptExpress then
			onAcceptExpress()
		end
	end)
	expressAcceptBtn = expBtn

	-- Card 3 (Right Rail, below Waiting Guests / Weapon HUD — zero overlap with BottomDock or Minimap!)
	local compPanel = Instance.new("Frame")
	compPanel.Name = "HiredSecurityCard"
	compPanel.AnchorPoint = Vector2.new(1, 0)
	compPanel.Position = UDim2.new(1, -14, 0, 270)
	compPanel.Size = UDim2.fromOffset(216, 44)
	compPanel.BackgroundColor3 = C_OBS
	compPanel.BackgroundTransparency = 0.06
	compPanel.Visible = false
	compPanel.Parent = gui
	makeCorner(compPanel, 8)
	makeBorderStroke(compPanel, C_GOLD, 1.2)
	companionCard = compPanel

	local compHeader = Instance.new("TextLabel")
	compHeader.Position = UDim2.new(0, 10, 0, 5)
	compHeader.Size = UDim2.new(1, -38, 0, 15)
	compHeader.BackgroundTransparency = 1
	compHeader.Font = FONT_TITLE
	compHeader.Text = "HIRED SECURITY (0)"
	compHeader.TextSize = 10
	compHeader.TextXAlignment = Enum.TextXAlignment.Left
	compHeader.TextColor3 = C_GOLD
	compHeader.Parent = compPanel
	companionHeaderLabel = compHeader

	local compRowsHolder = Instance.new("Frame")
	compRowsHolder.Name = "Rows"
	compRowsHolder.Position = UDim2.new(0, 0, 0, 22)
	compRowsHolder.Size = UDim2.new(1, 0, 1, -24)
	compRowsHolder.BackgroundTransparency = 1
	compRowsHolder.Parent = compPanel

	local compCollapsed = false
	local collapseCompBtn = Instance.new("TextButton")
	collapseCompBtn.Name = "CollapseBtn"
	collapseCompBtn.AnchorPoint = Vector2.new(1, 0)
	collapseCompBtn.Position = UDim2.new(1, -6, 0, 4)
	collapseCompBtn.Size = UDim2.fromOffset(18, 16)
	collapseCompBtn.BackgroundColor3 = C_INNER
	collapseCompBtn.Font = FONT_TITLE
	collapseCompBtn.Text = "−"
	collapseCompBtn.TextSize = 11
	collapseCompBtn.TextColor3 = C_ASH
	collapseCompBtn.Parent = compPanel
	makeCorner(collapseCompBtn, 4)
	makeBorderStroke(collapseCompBtn, C_BORDER, 1)
	collapseCompBtn.MouseButton1Click:Connect(function()
		compCollapsed = not compCollapsed
		compRowsHolder.Visible = not compCollapsed
		collapseCompBtn.Text = if compCollapsed then "+" else "−"
		if compCollapsed then
			compPanel.Size = UDim2.fromOffset(216, 24)
		end
	end)

	table.clear(companionRows)
	for i = 1, 4 do
		local r = Instance.new("Frame")
		r.Name = "CompanionRow_" .. tostring(i)
		r.Position = UDim2.new(0, 8, 0, (i - 1) * 20)
		r.Size = UDim2.new(1, -16, 0, 18)
		r.BackgroundTransparency = 1
		r.Visible = false
		r.Parent = compRowsHolder

		local nLbl = Instance.new("TextLabel")
		nLbl.Position = UDim2.new(0, 0, 0, 0)
		nLbl.Size = UDim2.new(0.56, 0, 0, 12)
		nLbl.BackgroundTransparency = 1
		nLbl.Font = FONT_BODY
		nLbl.Text = "Shadow Ninja"
		nLbl.TextSize = 9
		nLbl.TextXAlignment = Enum.TextXAlignment.Left
		nLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nLbl.TextColor3 = C_BONE
		nLbl.Parent = r

		local tLbl = Instance.new("TextLabel")
		tLbl.Position = UDim2.new(0.56, 0, 0, 0)
		tLbl.Size = UDim2.new(0.44, 0, 0, 12)
		tLbl.BackgroundTransparency = 1
		tLbl.Font = FONT_TITLE
		tLbl.Text = "05:00"
		tLbl.TextSize = 9
		tLbl.TextXAlignment = Enum.TextXAlignment.Right
		tLbl.TextColor3 = C_EMERALD_BRIGHT
		tLbl.Parent = r

		local bBg = Instance.new("Frame")
		bBg.Position = UDim2.new(0, 0, 0, 13)
		bBg.Size = UDim2.new(1, 0, 0, 3)
		bBg.BackgroundColor3 = C_INNER
		bBg.BorderSizePixel = 0
		bBg.Parent = r
		makeCorner(bBg, 2)

		local bFill = Instance.new("Frame")
		bFill.Size = UDim2.fromScale(1, 1)
		bFill.BackgroundColor3 = C_EMERALD_BRIGHT
		bFill.BorderSizePixel = 0
		bFill.Parent = bBg
		makeCorner(bFill, 2)

		table.insert(companionRows, {
			Row = r,
			NameLbl = nLbl,
			TimerLbl = tLbl,
			BarFill = bFill,
		})
	end

	-- =========================================================================
	-- 3. BOTTOM-LEFT: BESPOKE OBSIDIAN & BRUSHED BRASS 2x3 EMPIRE MENU DOCK
	-- =========================================================================
	local menuDock = Instance.new("Frame")
	menuDock.Name = "BottomDock"
	menuDock.AnchorPoint = Vector2.new(0, 1)
	menuDock.Position = UDim2.new(0, 14, 1, -14)
	menuDock.Size = UDim2.fromOffset(224, 136)
	menuDock.BackgroundColor3 = Color3.fromRGB(11, 12, 16)
	menuDock.BackgroundTransparency = 0.04
	menuDock.ZIndex = 12
	menuDock.Parent = gui
	makeCorner(menuDock, 8)
	makeBorderStroke(menuDock, Color3.fromRGB(132, 108, 62), 1.2)

	local dockTopRule = Instance.new("Frame")
	dockTopRule.Position = UDim2.fromOffset(10, 1)
	dockTopRule.Size = UDim2.new(1, -20, 0, 1)
	dockTopRule.BackgroundColor3 = C_GOLD
	dockTopRule.BackgroundTransparency = 0.65
	dockTopRule.BorderSizePixel = 0
	dockTopRule.Parent = menuDock

	local dockTitle = Instance.new("TextLabel")
	dockTitle.Position = UDim2.new(0, 0, 0, 3)
	dockTitle.Size = UDim2.new(1, 0, 0, 16)
	dockTitle.BackgroundTransparency = 1
	dockTitle.Font = Enum.Font.Oswald
	dockTitle.Text = "EMPIRE MENU"
	dockTitle.TextSize = 11
	dockTitle.TextColor3 = C_GOLD
	dockTitle.Parent = menuDock

	local dockGrid = Instance.new("Frame")
	dockGrid.Position = UDim2.new(0, 8, 0, 22)
	dockGrid.Size = UDim2.new(1, -16, 1, -29)
	dockGrid.BackgroundTransparency = 1
	dockGrid.Parent = menuDock

	local dockGridLayout = Instance.new("UIGridLayout")
	dockGridLayout.CellSize = UDim2.fromOffset(65, 49)
	dockGridLayout.CellPadding = UDim2.fromOffset(6, 6)
	dockGridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	dockGridLayout.Parent = dockGrid

	createDockGridButton(dockGrid, "BaseBtn", "Base", "H", Color3.fromRGB(178, 146, 86), C_GOLD, C_GOLD, 1, function()
		if onReturnHome then
			onReturnHome()
		end
	end)
	createDockGridButton(dockGrid, "KitchenBtn", "Kitchen", "C", Color3.fromRGB(216, 174, 94), C_GOLD, C_GOLD, 2, function()
		onOpenMenu("Kitchen")
	end)
	createDockGridButton(dockGrid, "WarehouseBtn", "Storage", "B", Color3.fromRGB(76, 136, 196), C_GOLD, C_GOLD, 3, function()
		onOpenMenu("Warehouses")
	end)
	createDockGridButton(dockGrid, "UpgradeBtn", "Empire", "U", Color3.fromRGB(216, 174, 94), C_GOLD, C_GOLD, 4, function()
		onOpenMenu("Upgrades")
	end)
	createDockGridButton(dockGrid, "MarketBtn", "Market", "M", Color3.fromRGB(52, 152, 144), C_GOLD, C_GOLD, 5, function()
		onOpenMenu("Market")
	end)
	createDockGridButton(dockGrid, "RobuxShopBtn", "Store", "P", Color3.fromRGB(44, 158, 100), C_GOLD, C_GOLD, 6, function()
		onOpenMenu("Shop")
	end)

	-- =========================================================================
	-- 4. BOTTOM-CENTER: DUAL HP/ARMOR BAR + LEFT 2x2 TACTICAL GRID + RIGHT SERVE/SQUAD
	-- =========================================================================
	local vitalsDock = Instance.new("Frame")
	vitalsDock.Name = "BottomVitalsDock"
	vitalsDock.AnchorPoint = Vector2.new(0.5, 1)
	vitalsDock.Position = UDim2.new(0.5, 0, 1, -122)
	vitalsDock.Size = UDim2.fromOffset(414, 24)
	vitalsDock.BackgroundTransparency = 1
	vitalsDock.Parent = gui
	vitalsDockFrame = vitalsDock

	-- Left half: HP Bar
	local hpPill = Instance.new("Frame")
	hpPill.Name = "PlayerHUDHealthBar"
	hpPill.Position = UDim2.new(0, 0, 0, 0)
	hpPill.Size = UDim2.new(0.5, -3, 1, 0)
	hpPill.BackgroundColor3 = C_OBS_DEEP
	hpPill.ClipsDescendants = true
	hpPill.Parent = vitalsDock
	makeCorner(hpPill, 6)
	makeBorderStroke(hpPill, C_BORDER, 1.2)

	local hpFill = Instance.new("Frame")
	hpFill.Name = "Fill"
	hpFill.Size = UDim2.fromScale(1, 1)
	hpFill.BackgroundColor3 = C_EMERALD
	hpFill.BorderSizePixel = 0
	hpFill.Parent = hpPill
	makeCorner(hpFill, 5)
	playerHpFill = hpFill

	local hpLbl = Instance.new("TextLabel")
	hpLbl.Size = UDim2.fromScale(1, 1)
	hpLbl.BackgroundTransparency = 1
	hpLbl.Font = FONT_TITLE
	hpLbl.Text = "100 / 100 HP"
	hpLbl.TextSize = 11
	hpLbl.TextColor3 = Color3.new(1, 1, 1)
	hpLbl.ZIndex = 3
	hpLbl.Parent = hpPill
	makeTextOutline(hpLbl, 1.1)
	playerHpLabel = hpLbl

	-- Right half: Armor Bar
	local armorPill = Instance.new("Frame")
	armorPill.Name = "PlayerHUDArmorBar"
	armorPill.Position = UDim2.new(0.5, 3, 0, 0)
	armorPill.Size = UDim2.new(0.5, -3, 1, 0)
	armorPill.BackgroundColor3 = C_OBS_DEEP
	armorPill.ClipsDescendants = true
	armorPill.Parent = vitalsDock
	makeCorner(armorPill, 6)
	makeBorderStroke(armorPill, C_BORDER, 1.2)

	local arFill = Instance.new("Frame")
	arFill.Name = "Fill"
	arFill.Size = UDim2.fromScale(0, 1)
	arFill.BackgroundColor3 = C_STEEL
	arFill.BorderSizePixel = 0
	arFill.Parent = armorPill
	makeCorner(arFill, 5)
	playerArmorFill = arFill

	local arLbl = Instance.new("TextLabel")
	arLbl.Size = UDim2.fromScale(1, 1)
	arLbl.BackgroundTransparency = 1
	arLbl.Font = FONT_BODY
	arLbl.Text = "0 / 100 ARMOR"
	arLbl.TextSize = 10
	arLbl.TextColor3 = Color3.fromRGB(210, 216, 228)
	arLbl.ZIndex = 3
	arLbl.Parent = armorPill
	makeTextOutline(arLbl, 1.0)
	playerArmorLabel = arLbl

	-- Left of Hotbar: 2x2 Tactical Grid (C4 [7], FLASH [6], DASH [8], SMOKE [T])
	local tacGrid = Instance.new("Frame")
	tacGrid.Name = "SquadTacticalCommandBar"
	tacGrid.AnchorPoint = Vector2.new(1, 1)
	tacGrid.Position = UDim2.new(0.5, -217, 1, -30)
	tacGrid.Size = UDim2.fromOffset(128, 86)
	tacGrid.BackgroundTransparency = 1
	tacGrid.Parent = gui
	tacticalGridFrame = tacGrid

	local tacLayout = Instance.new("UIGridLayout")
	tacLayout.CellSize = UDim2.fromOffset(61, 40)
	tacLayout.CellPadding = UDim2.fromOffset(6, 6)
	tacLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tacLayout.Parent = tacGrid

	local c4Btn, c4Top = createTacticalTile(tacGrid, "GadgetC4Btn", "C4", "[7]", C_OBS, C_BORDER, C_GOLD, 1, onDeployC4)
	c4BtnRef = c4Btn
	c4MainLbl = c4Top
	c4Btn:SetAttribute("IsGadgetBtn", "C4")

	local flashBtn, flashTop = createTacticalTile(tacGrid, "GadgetFlashBtn", "FLASH", "[6]", C_OBS, C_BORDER, C_GOLD, 2, onThrowFlashbang)
	flashBtnRef = flashBtn
	flashMainLbl = flashTop
	flashBtn:SetAttribute("IsGadgetBtn", "Flash")

	local dashBtn, dashTop = createTacticalTile(tacGrid, "GadgetDashBtn", "SHADOW", "[8]", C_OBS, C_BORDER, C_ASH, 3, onTriggerShadowDash)
	dashBtnRef = dashBtn
	dashMainLbl = dashTop
	dashBtn:SetAttribute("IsGadgetBtn", "Dash")

	local smokeBtn, smokeTop, smokeKey = createTacticalTile(tacGrid, "GadgetSmokeBtn", "SMOKE", "[T]", C_OBS, C_BORDER, C_ASH, 4, onToggleScooter)
	smokeBtnRef = smokeBtn
	smokeMainLbl = smokeTop
	smokeKeyLabel = smokeKey
	smokeBtn:SetAttribute("IsGadgetBtn", "Smoke")

	gui:SetAttribute("HasGadgetStrip", true)

	-- Right of Hotbar: Prominent Emerald SERVE + Compact ATTACK [Y] & RECALL [Z]
	local actCluster = Instance.new("Frame")
	actCluster.Name = "ActionSquadCluster"
	actCluster.AnchorPoint = Vector2.new(0, 1)
	actCluster.Position = UDim2.new(0.5, 217, 1, -30)
	actCluster.Size = UDim2.fromOffset(146, 86)
	actCluster.BackgroundTransparency = 1
	actCluster.Parent = gui
	actionClusterFrame = actCluster

	local sBtn = Instance.new("TextButton")
	sBtn.Name = "SellBtn"
	sBtn.Position = UDim2.new(0, 0, 0, 0)
	sBtn.Size = UDim2.fromOffset(146, 42)
	sBtn.BackgroundColor3 = C_EMERALD
	sBtn.AutoButtonColor = false
	sBtn.Text = ""
	sBtn.Parent = actCluster
	makeCorner(sBtn, 6)
	makeBorderStroke(sBtn, C_EMERALD_BRIGHT, 1.3)

	local sLbl = Instance.new("TextLabel")
	sLbl.Name = "Label"
	sLbl.Size = UDim2.fromScale(1, 1)
	sLbl.BackgroundTransparency = 1
	sLbl.Font = FONT_TITLE
	sLbl.Text = "SERVE"
	sLbl.TextSize = 14
	sLbl.TextColor3 = Color3.new(1, 1, 1)
	sLbl.Parent = sBtn
	makeTextOutline(sLbl, 1.0)

	sBtn.MouseButton1Click:Connect(onQuickServe)
	sellBadgeBtn = sBtn
	sellTextLabel = sLbl

	local function makeSquadPill(name: string, xPos: number, title: string, keyStr: string, bg: Color3, borderCol: Color3, keyCol: Color3, cb: (() -> ())?): TextButton
		local b = Instance.new("TextButton")
		b.Name = name
		b.Position = UDim2.new(0, xPos, 0, 48)
		b.Size = UDim2.fromOffset(70, 38)
		b.BackgroundColor3 = bg
		b.AutoButtonColor = false
		b.Text = ""
		b.Parent = actCluster
		makeCorner(b, 6)
		local st = makeBorderStroke(b, borderCol, 1.2)

		local t1 = Instance.new("TextLabel")
		t1.Position = UDim2.new(0, 2, 0, 4)
		t1.Size = UDim2.new(1, -4, 0, 14)
		t1.BackgroundTransparency = 1
		t1.Font = FONT_TITLE
		t1.Text = title
		t1.TextSize = 10
		t1.TextColor3 = C_BONE
		t1.Parent = b

		local t2 = Instance.new("TextLabel")
		t2.Position = UDim2.new(0, 2, 0, 20)
		t2.Size = UDim2.new(1, -4, 0, 13)
		t2.BackgroundTransparency = 1
		t2.Font = FONT_BODY
		t2.Text = keyStr
		t2.TextSize = 9
		t2.TextColor3 = keyCol
		t2.Parent = b

		b.MouseEnter:Connect(function()
			b.BackgroundColor3 = bg:Lerp(Color3.new(1, 1, 1), 0.12)
			st.Color = borderCol:Lerp(Color3.new(1, 1, 1), 0.2)
		end)
		b.MouseLeave:Connect(function()
			b.BackgroundColor3 = bg
			st.Color = borderCol
		end)
		b.MouseButton1Click:Connect(function()
			if cb then
				cb()
			end
		end)
		return b
	end

	attackBtnRef = makeSquadPill("SquadAttackBtn", 0, "ATTACK", "[Y]", C_CRIMSON_BG, C_OXBLOOD, Color3.fromRGB(238, 120, 126), onSquadAttack)
	recallBtnRef = makeSquadPill("SquadRecallBtn", 76, "RECALL", "[Z]", Color3.fromRGB(24, 32, 46), C_STEEL, Color3.fromRGB(168, 198, 232), onSquadRecall)

	-- Clean Dark Translucent Controls Hint Pill tucked neatly below the Hotbar
	local hintStrip = Instance.new("TextLabel")
	hintStrip.Name = "ControlsHint"
	hintStrip.AnchorPoint = Vector2.new(0.5, 1)
	hintStrip.Position = UDim2.new(0.5, 0, 1, -6)
	hintStrip.Size = UDim2.fromOffset(496, 18)
	hintStrip.BackgroundColor3 = C_OBS_DEEP
	hintStrip.BackgroundTransparency = 0.14
	hintStrip.Font = FONT_BODY
	hintStrip.Text = "[1-5] Equip  •  [Shift] Sprint  •  [Ctrl] Slide/Crouch  •  [Q] Dash  •  [Space] Jump"
	hintStrip.TextSize = 9
	hintStrip.TextColor3 = Color3.fromRGB(194, 198, 208)
	hintStrip.Parent = gui
	makeCorner(hintStrip, 5)
	makeBorderStroke(hintStrip, C_BORDER, 0.8)

	-- Dynamically keep flanking docks aligned whenever Hotbar slot count changes (5..9 slots)
	if hotbarWidthConn then
		hotbarWidthConn:Disconnect()
	end
	hotbarWidthConn = playerGui:GetAttributeChangedSignal("FoodEmpireHotbarHalfW"):Connect(syncBottomClusterOffsets)
	syncBottomClusterOffsets()

	-- Live Player HP & Armor Bar updater (synced cleanly on Heartbeat)
	if vitalsConn then
		vitalsConn:Disconnect()
	end
	vitalsConn = RunService.Heartbeat:Connect(function()
		local char = Players.LocalPlayer.Character
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		if char and hum and playerHpFill and playerHpLabel then
			local baseHp = math.clamp(math.ceil(hum.Health), 0, 100)
			local armorAttr = char:GetAttribute("Armor")
			local armor = if typeof(armorAttr) == "number"
				then math.clamp(math.floor(armorAttr), 0, 100)
				else math.clamp(math.ceil(hum.Health) - 100, 0, 100)
			local frac = math.clamp(baseHp / 100, 0, 1)
			playerHpFill.Size = UDim2.fromScale(frac, 1)
			playerHpLabel.Text = string.format("%d / 100 HP", baseHp)
			playerHpFill.BackgroundColor3 = if frac > 0.5
				then C_EMERALD
				elseif frac > 0.25 then Color3.fromRGB(184, 146, 56)
				else C_OXBLOOD

			if playerArmorFill and playerArmorLabel then
				playerArmorFill.Size = UDim2.fromScale(math.clamp(armor / 100, 0, 1), 1)
				playerArmorLabel.Text = string.format("%d / 100 ARMOR", armor)
			end
		end

		-- Smooth real-time Seated Customer Patience countdown bars
		if patienceCard and patienceHeaderLabel then
			local cfg = RestaurantSecurityConfig.CustomerPatience
			local elapsed = math.max(0, os.clock() - patienceReceivedAt)
			local activeCount = 0
			local minRem = math.huge
			local shown = 0
			for _, item in ipairs(latestPatienceList) do
				local rem0 = tonumber(item.RemainingSeconds) or 0
				local total = math.max(1, tonumber(item.TotalSeconds) or cfg.MaxSeconds)
				local rem = math.max(0, rem0 - elapsed)
				if rem > 0.05 then
					activeCount += 1
					if rem < minRem then
						minRem = rem
					end
					if shown < #patienceRows then
						shown += 1
						local r = patienceRows[shown]
						r.Row.Visible = true
						local cname = tostring(item.CustomerName or "Guest")
						local dish = tostring(item.DishName or "Order")
						r.NameLbl.Text = cname .. " • " .. dish
						local frac = math.clamp(rem / total, 0, 1)
						r.BarFill.Size = UDim2.fromScale(frac, 1)
						local isCook = item.IsBeingCooked == true
						if rem <= cfg.CriticalThresholdSeconds then
							r.BarFill.BackgroundColor3 = Color3.fromRGB(204, 48, 56)
							r.TimeLbl.TextColor3 = Color3.fromRGB(246, 118, 124)
							r.TimeLbl.Text = string.format("%ds!", math.ceil(rem))
						elseif rem <= cfg.WarningThresholdSeconds then
							r.BarFill.BackgroundColor3 = Color3.fromRGB(214, 152, 42)
							r.TimeLbl.TextColor3 = C_GOLD
							r.TimeLbl.Text = if isCook then string.format("COOK %ds", math.ceil(rem)) else string.format("%ds", math.ceil(rem))
						else
							r.BarFill.BackgroundColor3 = C_EMERALD_BRIGHT
							r.TimeLbl.TextColor3 = Color3.fromRGB(168, 232, 188)
							r.TimeLbl.Text = if isCook then string.format("COOK %ds", math.ceil(rem)) else string.format("%ds", math.ceil(rem))
						end
					end
				end
			end
			for idx = shown + 1, #patienceRows do
				patienceRows[idx].Row.Visible = false
			end
			if activeCount > 0 then
				patienceCard.Visible = true
				local cardH = 26 + shown * 27
				patienceCard.Size = UDim2.fromOffset(216, cardH)
				-- Dock cleanly 8px below UrbanTurfCard (Y=76, H=94 -> bottom=170) so Park Vault GPS pill stays unobstructed!
				local startY = 178
				local weaponGui = playerGui:FindFirstChild("WeaponAimHUD")
				local ammoCardRef = if weaponGui then weaponGui:FindFirstChild("WeaponAmmoCard") else nil
				if ammoCardRef and ammoCardRef:IsA("Frame") and ammoCardRef.Visible then
					local scopeBtnRef = weaponGui:FindFirstChild("SniperScopeToggleBtn")
					local extraScope = if scopeBtnRef and scopeBtnRef:IsA("GuiObject") and scopeBtnRef.Visible then 32 else 0
					startY = math.max(startY, 260 + extraScope)
				end
				local mmW, _, _, mmRight, _, minimapTopY = getMinimapClearanceMetrics()
				if (startY + cardH) > (minimapTopY - 8) then
					local altX = if (76 + cardH) > (minimapTopY - 8)
						then math.max(240, mmRight + mmW + 10)
						else 240
					patienceCard.Position = UDim2.new(1, -altX, 0, 76)
				else
					patienceCard.Position = UDim2.new(1, -14, 0, startY)
				end
				patienceHeaderLabel.Text = string.format("WAITING GUESTS (%d)", activeCount)
				if patienceCardStroke then
					patienceCardStroke.Color = if minRem <= cfg.CriticalThresholdSeconds
						then Color3.fromRGB(204, 56, 66)
						elseif minRem <= cfg.WarningThresholdSeconds then C_GOLD
						else C_GOLD_DIM
				end
			else
				patienceCard.Visible = false
			end
		end
	end)

	-- =========================================================================
	-- 5. TOAST BANNER & THERMAL RECEIPT TICKET
	-- =========================================================================
	local toast = Instance.new("TextLabel")
	toast.Name = "ToastBanner"
	toast.AnchorPoint = Vector2.new(0.5, 1)
	toast.Position = UDim2.new(0.5, 0, 1, -174)
	toast.Size = UDim2.fromOffset(470, 32)
	toast.BackgroundColor3 = C_OBS
	toast.BackgroundTransparency = 0.04
	toast.Font = FONT_BODY
	toast.Text = ""
	toast.TextSize = 12
	toast.TextColor3 = C_BONE
	toast.Visible = false
	toast.Parent = gui
	makeCorner(toast, 6)
	makeBorderStroke(toast, C_GOLD, 1.2)
	toastLabel = toast

	local ticket = Instance.new("Frame")
	ticket.Name = "ReceiptTicket"
	ticket.AnchorPoint = Vector2.new(1, 1)
	ticket.Position = UDim2.new(1, -14, 1, -252)
	ticket.Size = UDim2.fromOffset(200, 128)
	ticket.BackgroundColor3 = Color3.fromRGB(242, 238, 226)
	ticket.Visible = false
	ticket.Parent = gui
	makeCorner(ticket, 6)
	makeBorderStroke(ticket, C_GOLD_DIM, 1.2)
	receiptTicket = ticket

	-- Keep ReceiptTicket dynamically aligned with live minimap size & screen aspect ratio
	for _, conn in ipairs(minimapAttrConns) do
		conn:Disconnect()
	end
	table.clear(minimapAttrConns)
	local trackedMinimapAttrs = {
		"FoodEmpireMinimapWidth",
		"FoodEmpireMinimapHeight",
		"FoodEmpireMinimapBottomOffset",
		"FoodEmpireMinimapRightOffset",
		"FoodEmpireHUDScale",
	}
	for _, attrName in ipairs(trackedMinimapAttrs) do
		table.insert(minimapAttrConns, playerGui:GetAttributeChangedSignal(attrName):Connect(syncReceiptTicketPosition))
	end
	table.insert(minimapAttrConns, gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncReceiptTicketPosition))
	syncReceiptTicketPosition()

	local rHead = Instance.new("TextLabel")
	rHead.Name = "Header"
	rHead.Size = UDim2.new(1, 0, 0, 22)
	rHead.BackgroundColor3 = C_OBS
	rHead.Font = FONT_TITLE
	rHead.Text = "RECEIPT #1"
	rHead.TextSize = 10
	rHead.TextColor3 = C_GOLD
	rHead.Parent = ticket
	makeCorner(rHead, 5)
	receiptHeaderLbl = rHead

	local rBody = Instance.new("TextLabel")
	rBody.Name = "Body"
	rBody.Position = UDim2.new(0, 8, 0, 26)
	rBody.Size = UDim2.new(1, -16, 1, -32)
	rBody.BackgroundTransparency = 1
	rBody.Font = Enum.Font.Code
	rBody.TextWrapped = true
	rBody.TextXAlignment = Enum.TextXAlignment.Left
	rBody.TextYAlignment = Enum.TextYAlignment.Top
	rBody.TextSize = 10
	rBody.TextColor3 = Color3.fromRGB(28, 30, 36)
	rBody.Text = ""
	rBody.Parent = ticket
	receiptBodyLbl = rBody

	-- =========================================================================
	-- 6. TOP-RIGHT: STREAMLINED URBAN TURF CONTROL CARD (BELOW NIGHT CLOCK)
	-- =========================================================================
	local turfCard = Instance.new("Frame")
	turfCard.Name = "UrbanTurfCard"
	turfCard.AnchorPoint = Vector2.new(1, 0)
	turfCard.Position = UDim2.new(1, -14, 0, 76)
	turfCard.Size = UDim2.fromOffset(216, 94)
	turfCard.BackgroundColor3 = C_OBS
	turfCard.BackgroundTransparency = 0.06
	turfCard.Parent = gui
	makeCorner(turfCard, 8)
	makeBorderStroke(turfCard, C_GOLD_DIM, 1.1)

	local tHead = Instance.new("TextLabel")
	tHead.Position = UDim2.new(0, 10, 0, 6)
	tHead.Size = UDim2.new(1, -20, 0, 14)
	tHead.BackgroundTransparency = 1
	tHead.Font = FONT_TITLE
	tHead.Text = "URBAN TURF CONTROL"
	tHead.TextSize = 10
	tHead.TextXAlignment = Enum.TextXAlignment.Left
	tHead.TextColor3 = C_GOLD
	tHead.Parent = turfCard

	local tBlocks = Instance.new("TextLabel")
	tBlocks.Position = UDim2.new(0, 10, 0, 22)
	tBlocks.Size = UDim2.new(0.58, -10, 0, 16)
	tBlocks.BackgroundTransparency = 1
	tBlocks.Font = FONT_TITLE
	tBlocks.Text = "0 / 52 BLOCKS"
	tBlocks.TextSize = 11
	tBlocks.TextXAlignment = Enum.TextXAlignment.Left
	tBlocks.TextColor3 = C_BONE
	tBlocks.Parent = turfCard
	turfBlocksLabel = tBlocks

	local tInc = Instance.new("TextLabel")
	tInc.AnchorPoint = Vector2.new(1, 0)
	tInc.Position = UDim2.new(1, -10, 0, 22)
	tInc.Size = UDim2.new(0.42, 0, 0, 16)
	tInc.BackgroundTransparency = 1
	tInc.Font = FONT_BODY
	tInc.Text = "+0G/20s"
	tInc.TextSize = 10
	tInc.TextXAlignment = Enum.TextXAlignment.Right
	tInc.TextColor3 = C_EMERALD_BRIGHT
	tInc.Parent = turfCard
	turfIncomeLabel = tInc

	local tBarBg = Instance.new("Frame")
	tBarBg.Position = UDim2.new(0, 10, 0, 42)
	tBarBg.Size = UDim2.new(1, -20, 0, 5)
	tBarBg.BackgroundColor3 = C_OBS_DEEP
	tBarBg.BorderSizePixel = 0
	tBarBg.Parent = turfCard
	makeCorner(tBarBg, 3)

	local tBarFill = Instance.new("Frame")
	tBarFill.Size = UDim2.fromScale(0, 1)
	tBarFill.BackgroundColor3 = C_GOLD
	tBarFill.BorderSizePixel = 0
	tBarFill.Parent = tBarBg
	makeCorner(tBarFill, 3)
	turfProgressFill = tBarFill

	local tAlert = Instance.new("TextLabel")
	tAlert.Position = UDim2.new(0, 10, 0, 50)
	tAlert.Size = UDim2.new(1, -20, 0, 14)
	tAlert.BackgroundTransparency = 1
	tAlert.Font = FONT_REG
	tAlert.Text = "Engage Mafia across 52 urban blocks & outposts"
	tAlert.TextSize = 9
	tAlert.TextXAlignment = Enum.TextXAlignment.Left
	tAlert.TextColor3 = C_ASH
	tAlert.TextTruncate = Enum.TextTruncate.AtEnd
	tAlert.Parent = turfCard
	turfAlertLabel = tAlert

	-- Central Park Mega Supply Vault Live Tracker Pill (1-Click GPS straight to 100-300 Stock Vault!)
	local pvBtn = Instance.new("TextButton")
	pvBtn.Name = "ParkVaultTrackerBtn"
	pvBtn.Position = UDim2.new(0, 8, 0, 68)
	pvBtn.Size = UDim2.new(1, -16, 0, 20)
	pvBtn.BackgroundColor3 = Color3.fromRGB(18, 44, 34)
	pvBtn.Text = ""
	pvBtn.AutoButtonColor = true
	pvBtn.Parent = turfCard
	makeCorner(pvBtn, 5)
	makeBorderStroke(pvBtn, Color3.fromRGB(64, 192, 124), 1)
	parkVaultBtn = pvBtn

	local pvLbl = Instance.new("TextLabel")
	pvLbl.Size = UDim2.fromScale(1, 1)
	pvLbl.BackgroundTransparency = 1
	pvLbl.Font = FONT_TITLE
	pvLbl.Text = "PARK VAULT: READY (100-300)  [GPS]"
	pvLbl.TextSize = 8.5
	pvLbl.TextColor3 = Color3.fromRGB(122, 242, 174)
	pvLbl.Active = false
	pvLbl.Parent = pvBtn
	parkVaultLbl = pvLbl

	pvBtn.MouseButton1Click:Connect(function()
		AudioController.PlayClick()
		WaypointController.SetCustomWaypoint(latestCentralParkVaultPos, "Central Park Mega Vault (100-300 Stock)")
		HUDController.ShowToast("GPS Locked -> Central Park Mega Supply Vault (Guard Alert!)")
	end)

	-- =========================================================================
	-- 6B. TOP-RIGHT: SEATED CUSTOMER PATIENCE CARD (BELOW URBAN TURF CARD)
	-- =========================================================================
	local pCard = Instance.new("Frame")
	pCard.Name = "CustomerPatienceCard"
	pCard.AnchorPoint = Vector2.new(1, 0)
	pCard.Position = UDim2.new(1, -14, 0, 178)
	pCard.Size = UDim2.fromOffset(216, 108)
	pCard.BackgroundColor3 = C_OBS
	pCard.BackgroundTransparency = 0.06
	pCard.Visible = false
	pCard.Parent = gui
	makeCorner(pCard, 8)
	patienceCardStroke = makeBorderStroke(pCard, C_GOLD_DIM, 1.1)
	patienceCard = pCard

	local pHead = Instance.new("TextLabel")
	pHead.Position = UDim2.new(0, 10, 0, 6)
	pHead.Size = UDim2.new(1, -20, 0, 14)
	pHead.BackgroundTransparency = 1
	pHead.Font = FONT_TITLE
	pHead.Text = "WAITING GUESTS (0)"
	pHead.TextSize = 10
	pHead.TextXAlignment = Enum.TextXAlignment.Left
	pHead.TextColor3 = C_GOLD
	pHead.Parent = pCard
	patienceHeaderLabel = pHead

	table.clear(patienceRows)
	for rIdx = 1, 3 do
		local row = Instance.new("Frame")
		row.Name = "PatienceRow_" .. tostring(rIdx)
		row.Position = UDim2.new(0, 8, 0, 23 + (rIdx - 1) * 27)
		row.Size = UDim2.new(1, -16, 0, 23)
		row.BackgroundColor3 = C_INNER
		row.BackgroundTransparency = 0.12
		row.Visible = false
		row.Parent = pCard
		makeCorner(row, 4)

		local nLbl = Instance.new("TextLabel")
		nLbl.Position = UDim2.new(0, 6, 0, 1)
		nLbl.Size = UDim2.new(1, -56, 0, 13)
		nLbl.BackgroundTransparency = 1
		nLbl.Font = FONT_BODY
		nLbl.Text = ""
		nLbl.TextSize = 9
		nLbl.TextXAlignment = Enum.TextXAlignment.Left
		nLbl.TextColor3 = C_BONE
		nLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nLbl.Parent = row

		local tmLbl = Instance.new("TextLabel")
		tmLbl.AnchorPoint = Vector2.new(1, 0)
		tmLbl.Position = UDim2.new(1, -6, 0, 1)
		tmLbl.Size = UDim2.fromOffset(48, 13)
		tmLbl.BackgroundTransparency = 1
		tmLbl.Font = FONT_TITLE
		tmLbl.Text = "18s"
		tmLbl.TextSize = 9
		tmLbl.TextXAlignment = Enum.TextXAlignment.Right
		tmLbl.TextColor3 = Color3.fromRGB(168, 232, 188)
		tmLbl.Parent = row

		local barBg = Instance.new("Frame")
		barBg.Position = UDim2.new(0, 6, 0, 16)
		barBg.Size = UDim2.new(1, -12, 0, 4)
		barBg.BackgroundColor3 = C_OBS_DEEP
		barBg.BorderSizePixel = 0
		barBg.ClipsDescendants = true
		barBg.Parent = row
		makeCorner(barBg, 2)

		local barFill = Instance.new("Frame")
		barFill.Size = UDim2.fromScale(1, 1)
		barFill.BackgroundColor3 = C_EMERALD_BRIGHT
		barFill.BorderSizePixel = 0
		barFill.Parent = barBg
		makeCorner(barFill, 2)

		table.insert(patienceRows, {
			Row = row,
			NameLbl = nLbl,
			TimeLbl = tmLbl,
			BarFill = barFill,
		})
	end

	-- =========================================================================
	-- 7. CONTEXTUAL BLOCK CAPTURE BANNER (SHOWN ONLY INSIDE A CAPTURE PLAZA)
	-- =========================================================================
	local bBanner = Instance.new("Frame")
	bBanner.Name = "ActiveBlockCaptureBanner"
	bBanner.AnchorPoint = Vector2.new(0.5, 0)
	bBanner.Position = UDim2.new(0.5, 0, 0, 84)
	bBanner.Size = UDim2.fromOffset(368, 52)
	bBanner.BackgroundColor3 = C_OBS
	bBanner.BackgroundTransparency = 0.05
	bBanner.Visible = false
	bBanner.Parent = gui
	makeCorner(bBanner, 8)
	makeBorderStroke(bBanner, C_GOLD, 1.2)
	activeBlockBanner = bBanner

	local bTitle = Instance.new("TextLabel")
	bTitle.Position = UDim2.new(0, 10, 0, 4)
	bTitle.Size = UDim2.new(0.58, -10, 0, 22)
	bTitle.BackgroundTransparency = 1
	bTitle.Font = FONT_TITLE
	bTitle.TextXAlignment = Enum.TextXAlignment.Left
	bTitle.Text = "LITTLE ITALY ROW"
	bTitle.TextSize = 12
	bTitle.TextColor3 = C_GOLD
	bTitle.Parent = bBanner
	makeTextOutline(bTitle, 1.1)
	activeBlockTitle = bTitle

	local bOwner = Instance.new("TextLabel")
	bOwner.AnchorPoint = Vector2.new(1, 0)
	bOwner.Position = UDim2.new(1, -10, 0, 5)
	bOwner.Size = UDim2.new(0.40, 0, 0, 20)
	bOwner.BackgroundColor3 = Color3.fromRGB(238, 112, 24)
	bOwner.Font = FONT_TITLE
	bOwner.Text = "IRON CLAW"
	bOwner.TextSize = 10
	bOwner.TextColor3 = Color3.new(1, 1, 1)
	bOwner.Parent = bBanner
	makeCorner(bOwner, 5)
	makeTextOutline(bOwner, 1.0)
	activeBlockOwnerPill = bOwner

	local bBarBg = Instance.new("Frame")
	bBarBg.Position = UDim2.new(0, 10, 0, 30)
	bBarBg.Size = UDim2.new(1, -20, 0, 17)
	bBarBg.BackgroundColor3 = C_OBS_DEEP
	bBarBg.Parent = bBanner
	makeCorner(bBarBg, 5)

	local bFill = Instance.new("Frame")
	bFill.Size = UDim2.fromScale(0, 1)
	bFill.BackgroundColor3 = C_EMERALD_BRIGHT
	bFill.Parent = bBarBg
	makeCorner(bFill, 5)
	activeBlockFill = bFill

	local bSub = Instance.new("TextLabel")
	bSub.Size = UDim2.fromScale(1, 1)
	bSub.BackgroundTransparency = 1
	bSub.Font = FONT_TITLE
	bSub.Text = "MAFIA CONTROLLED"
	bSub.TextSize = 10
	bSub.TextColor3 = Color3.new(1, 1, 1)
	bSub.ZIndex = 3
	bSub.Parent = bBarBg
	makeTextOutline(bSub, 1.0)
	activeBlockSub = bSub

	if turfProximityConn then
		turfProximityConn:Disconnect()
	end
	local checkAcc = 0
	turfProximityConn = RunService.Heartbeat:Connect(function(dt: number)
		checkAcc += dt
		if checkAcc < 0.2 then
			return
		end
		checkAcc = 0

		-- Smooth live ticking for Right-Rail Hired Security Contract & 20s Respawn Card
		if companionCard then
			local elapsed = math.max(0, os.clock() - companionReceivedAt)
			local shown = 0
			for i = 1, #companionRows do
				local rowUI = companionRows[i]
				local entry = latestCompanionList[i]
				if typeof(entry) == "table" and entry.State ~= "Expired" then
					local rem = math.max(0, (tonumber(entry.TimeRemaining) or 0) - elapsed)
					if rem > 0.05 then
						shown += 1
						local dur = math.max(1, tonumber(entry.DurationSeconds) or 300)
						local isResp = entry.State == "Respawning"
						local respRem = if isResp then math.max(0, math.ceil((tonumber(entry.RespawnRemaining) or 0) - elapsed)) else 0
						local mins = math.floor(math.ceil(rem) / 60)
						local secs = math.ceil(rem) % 60
						rowUI.Row.Visible = true
						rowUI.NameLbl.Text = tostring(entry.DisplayName or entry.CompanionType or "Guard")
						if isResp and respRem > 0 then
							rowUI.TimerLbl.Text = string.format("RESP %ds • %02d:%02d", respRem, mins, secs)
							rowUI.TimerLbl.TextColor3 = C_GOLD
							rowUI.BarFill.BackgroundColor3 = C_GOLD
						else
							rowUI.TimerLbl.Text = string.format("%02d:%02d LEFT", mins, secs)
							rowUI.TimerLbl.TextColor3 = if rem <= 30 then Color3.fromRGB(242, 118, 124) else C_EMERALD_BRIGHT
							rowUI.BarFill.BackgroundColor3 = if rem <= 30 then C_OXBLOOD else C_EMERALD_BRIGHT
						end
						rowUI.BarFill.Size = UDim2.fromScale(math.clamp(rem / dur, 0, 1), 1)
					else
						rowUI.Row.Visible = false
					end
				else
					rowUI.Row.Visible = false
				end
			end
			if shown > 0 then
				companionCard.Visible = true
				local yPos = 178
				local weaponGui = playerGui:FindFirstChild("WeaponAimHUD")
				local ammoCardRef = if weaponGui then weaponGui:FindFirstChild("WeaponAmmoCard") else nil
				if ammoCardRef and ammoCardRef:IsA("Frame") and ammoCardRef.Visible then
					local scopeBtnRef = weaponGui:FindFirstChild("SniperScopeToggleBtn")
					local extraScope = if scopeBtnRef and scopeBtnRef:IsA("GuiObject") and scopeBtnRef.Visible then 32 else 0
					yPos = math.max(yPos, 260 + extraScope)
				end
				if patienceCard and patienceCard.Visible and patienceCard.Position.X.Offset > -50 then
					yPos = math.max(yPos, patienceCard.Position.Y.Offset + patienceCard.Size.Y.Offset + 8)
				end
				local rowsHolder = companionCard:FindFirstChild("Rows")
				local isMin = rowsHolder ~= nil and rowsHolder:IsA("Frame") and not rowsHolder.Visible
				local compHeight = if isMin then 24 else (24 + shown * 20)
				companionCard.Size = UDim2.fromOffset(216, compHeight)
				local mmW, _, _, mmRight, _, minimapTopY = getMinimapClearanceMetrics()
				if (yPos + compHeight) > (minimapTopY - 8) then
					local altY = if patienceCard and patienceCard.Visible and patienceCard.Position.X.Offset <= -50
						then (76 + patienceCard.Size.Y.Offset + 8)
						else 178
					local altX = if (altY + compHeight) > (minimapTopY - 8)
						then math.max(240, mmRight + mmW + 10)
						else 240
					companionCard.Position = UDim2.new(1, -altX, 0, altY)
				else
					companionCard.Position = UDim2.new(1, -14, 0, yPos)
				end
				if companionHeaderLabel then
					companionHeaderLabel.Text = string.format("HIRED SECURITY (%d)", shown)
				end
			else
				companionCard.Visible = false
			end
		end

		if not activeBlockBanner then
			return
		end
		local char = Players.LocalPlayer.Character
		local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
		local turf = latestTurfState
		if not root or not root:IsA("BasePart") or typeof(turf) ~= "table" or typeof(turf.Blocks) ~= "table" then
			activeBlockBanner.Visible = false
			return
		end

		local pos = root.Position
		local foundBlock: { [string]: any }? = nil
		for _, blockId in ipairs(TurfConfig.BlockOrder) do
			local b = turf.Blocks[blockId]
			if typeof(b) == "table" and typeof(b.PlazaX) == "number" and typeof(b.PlazaZ) == "number" then
				local r = (tonumber(b.CaptureRadius) or 29) + 12
				local dx = pos.X - b.PlazaX
				local dz = pos.Z - b.PlazaZ
				if (dx * dx + dz * dz) <= (r * r) then
					foundBlock = b
					break
				end
			end
		end

		if not foundBlock then
			activeBlockBanner.Visible = false
			return
		end

		activeBlockBanner.Visible = true
		local ownerCol = Color3.fromRGB(
			tonumber(foundBlock.ColorR) or 160,
			tonumber(foundBlock.ColorG) or 160,
			tonumber(foundBlock.ColorB) or 160
		)
		local capCol = Color3.fromRGB(
			tonumber(foundBlock.CapColorR) or 68,
			tonumber(foundBlock.CapColorG) or 214,
			tonumber(foundBlock.CapColorB) or 118
		)
		if activeBlockTitle then
			activeBlockTitle.Text = string.upper(tostring(foundBlock.DisplayName or "BLOCK"))
		end
		if activeBlockOwnerPill then
			if foundBlock.Status == "Contested" then
				activeBlockOwnerPill.Text = "CONTESTED"
				activeBlockOwnerPill.BackgroundColor3 = TurfConfig.ContestedColor
			else
				activeBlockOwnerPill.Text = string.upper(tostring(foundBlock.OwnerName or "MAFIA"))
				activeBlockOwnerPill.BackgroundColor3 = ownerCol
			end
		end
		if activeBlockFill then
			activeBlockFill.Size = UDim2.fromScale(math.clamp(tonumber(foundBlock.Progress) or 0, 0, 1), 1)
			activeBlockFill.BackgroundColor3 = capCol
		end
		if activeBlockSub then
			local defs = tonumber(foundBlock.DefendersAlive) or 0
			local prog = tonumber(foundBlock.Progress) or 0
			if foundBlock.Status == "Contested" then
				activeBlockSub.Text = "CONTESTED  •  Clear rival units"
			elseif prog > 0.01 then
				activeBlockSub.Text = string.format("%s CAPTURING... %d%%", string.upper(tostring(foundBlock.CapturingName or "CAPTURING")), math.floor(prog * 100))
			elseif TurfConfig.IsMafiaFaction(tostring(foundBlock.Owner or "")) then
				activeBlockSub.Text = if defs > 0
					then string.format("%d Mafia Defender(s)  •  Clear & hold plaza", defs)
					else "Defenders cleared  •  Hold plaza to claim"
			else
				activeBlockSub.Text = string.format("Controlled (+%dG/20s)  •  %d Guard(s)", tonumber(foundBlock.IncomeGold) or 18, defs)
			end
		end
	end)

	return gui
end

function HUDController.ShowToast(message: string, isError: boolean?): ()
	if not toastLabel then
		return
	end
	toastToken += 1
	local myToken = toastToken
	toastLabel.Text = message
	toastLabel.TextColor3 = if isError then Color3.fromRGB(238, 124, 130) else C_BONE
	toastLabel.Visible = true
	task.delay(3.2, function()
		if toastToken == myToken and toastLabel then
			toastLabel.Visible = false
		end
	end)
end

function HUDController.Update(state: { [string]: any }): ()
	local profile = state.Profile
	if profile then
		local coins = tonumber(profile.Coins) or 0
		local rep = tonumber(profile.Reputation) or 0
		local lv = tonumber(profile.Level) or 1
		local xp = tonumber(profile.EXP) or 0
		local nextXp = math.max(100, lv * 100)

		if coinsLabel then
			coinsLabel.Text = formatNumber(coins)
		end
		if repLabel then
			repLabel.Text = formatNumber(rep) .. " REP"
		end
		if levelLabel then
			levelLabel.Text = string.format("LV. %d", lv)
		end
		if xpSubLabel then
			xpSubLabel.Text = string.format("%s XP", formatNumber(xp))
		end
		if xpBarFill then
			xpBarFill.Size = UDim2.fromScale(math.clamp((xp % nextXp) / nextXp, 0.08, 1), 1)
		end
	end

	local slot = state.BaseSlot
	if baseBadge and typeof(slot) == "string" then
		local coop = state.CoopTeam
		local mCount = if typeof(coop) == "table" and typeof(coop.MemberCount) == "number" then coop.MemberCount else 1
		local mMax = if typeof(coop) == "table" and typeof(coop.MaxMembers) == "number" then coop.MaxMembers else 2
		local partners = if typeof(coop) == "table" and typeof(coop.PartnerNames) == "table" then coop.PartnerNames else nil
		local partnerName = if partners and typeof(partners[1]) == "string" and partners[1] ~= "" then partners[1] else nil
		if partnerName then
			baseBadge.Text = string.format("%s CO-OP • %s", string.upper(slot), string.upper(partnerName))
		else
			baseBadge.Text = string.format("%s BASE (%d/%d)", string.upper(slot), mCount, mMax)
		end
		local col = SectorConfig.FactionColors[slot]
		if col and baseAccentBar then
			baseAccentBar.BackgroundColor3 = col
		end
	elseif baseBadge then
		baseBadge.Text = "SELECT BASE"
	end

	local emperor = state.FoodEmperor
	local starInfo = state.StarRating
	local syn = state.Syndicate
	if emperorBanner and typeof(emperor) == "table" then
		local stars = if typeof(starInfo) == "table" and typeof(starInfo.Stars) == "number" then starInfo.Stars else 1
		local rankTitle = if typeof(syn) == "table" and typeof(syn.RankTitle) == "string" then syn.RankTitle else "STREET RUNNER"
		local pv = state.PrestigeVault
		local pLv = if typeof(pv) == "table" and typeof(pv.PrestigeLevel) == "number" then pv.PrestigeLevel else 0
		local fam = state.SyndicateFamily
		local famTag = if typeof(fam) == "table" and fam.InFamily and typeof(fam.FamilyName) == "string" then (" • " .. fam.FamilyName) else ""
		local pTag = if pLv > 0 then string.format(" P%d", pLv) else ""
		emperorBanner.Text = string.format(
			"%s%s  |  %d-STAR BISTRO  |  DON: %s%s",
			rankTitle,
			pTag,
			stars,
			string.upper(emperor.Name or "--"),
			famTag
		)
	end

	local kitchen = state.Kitchen
	local waiting = state.WaitingCustomer
	if typeof(state.SeatedPatience) == "table" then
		latestPatienceList = state.SeatedPatience
		patienceReceivedAt = os.clock()
	else
		latestPatienceList = {}
		patienceReceivedAt = os.clock()
	end
	if typeof(state.HiredCompanions) == "table" and typeof(state.HiredCompanions.List) == "table" then
		latestCompanionList = state.HiredCompanions.List
		companionReceivedAt = os.clock()
	else
		latestCompanionList = {}
		companionReceivedAt = os.clock()
	end
	if sellBadgeBtn and sellTextLabel and kitchen then
		local ready = kitchen.ReadyTotal or 0
		if ready > 0 then
			sellTextLabel.Text = string.format("SELL (%d)", ready)
			sellBadgeBtn.BackgroundColor3 = C_EMERALD
		elseif typeof(waiting) == "table" and waiting.IsBeingCooked then
			sellTextLabel.Text = "COOKING"
			sellBadgeBtn.BackgroundColor3 = Color3.fromRGB(134, 96, 36)
		elseif typeof(waiting) == "table" and waiting.CustomerName then
			sellTextLabel.Text = "SERVE"
			sellBadgeBtn.BackgroundColor3 = C_EMERALD
		else
			sellTextLabel.Text = "SERVE"
			sellBadgeBtn.BackgroundColor3 = Color3.fromRGB(36, 98, 62)
		end
	end

	-- Pop up Printed Restaurant Receipt Ticket above Bottom-Right Minimap
	local latest = state.LatestReceipt
	if typeof(latest) == "table" and typeof(latest.OrderNo) == "number" and latest.OrderNo > lastReceiptOrderNo then
		lastReceiptOrderNo = latest.OrderNo
		if receiptTicket and receiptHeaderLbl and receiptBodyLbl then
			receiptHeaderLbl.Text = string.format("RECEIPT #%d  •  PAID", latest.OrderNo)
			receiptBodyLbl.Text = string.format(
				"FOOD EMPIRE DINER\n-------------------\nGuest: %s\nItem:  %s\nChef:  %s\n-------------------\n+%dG | +%d Rep",
				tostring(latest.CustomerName or "Guest"),
				tostring(latest.DishName or "Meal"),
				tostring(latest.ChefName or "Chef"),
				tonumber(latest.GoldEarned) or 0,
				tonumber(latest.RepEarned) or 0
			)
			syncReceiptTicketPosition()
			receiptTicket.Visible = true
			receiptHideToken += 1
			local myReceiptToken = receiptHideToken
			task.delay(5.0, function()
				if receiptHideToken == myReceiptToken and receiptTicket then
					receiptTicket.Visible = false
				end
			end)
		end
	end

	-- Compact 2x2 Smoke Grenade Tile update (replaced retired Bike tile)
	if smokeMainLbl and smokeKeyLabel then
		local bmSmoke = state.BlackMarket
		local smokeCnt = if typeof(bmSmoke) == "table" then (tonumber(bmSmoke.SmokeGrenades) or 0) else 0
		smokeMainLbl.Text = if smokeCnt > 0 then string.format("SMOKE %d", smokeCnt) else "SMOKE"
		smokeKeyLabel.Text = "[T]"
		smokeKeyLabel.TextColor3 = if smokeCnt > 0 then C_GOLD else C_ASH
		if smokeBtnRef then
			smokeBtnRef.BackgroundColor3 = if smokeCnt > 0 then Color3.fromRGB(28, 32, 42) else C_OBS
			smokeBtnRef.BackgroundTransparency = if smokeCnt > 0 then 0.04 else 0.16
			local st = smokeBtnRef:FindFirstChildOfClass("UIStroke")
			if st then st.Color = if smokeCnt > 0 then C_GOLD_DIM else C_BORDER end
		end
	end

	-- Compact 2x2 Central Park Mafia Ingredient Shipment pills (shows LOCKED if matching Warehouse not yet unlocked!)
	local shipments = state.Shipments
	local whLevels = if typeof(state.Warehouse) == "table" and typeof(state.Warehouse.Levels) == "table"
		then state.Warehouse.Levels
		else nil
	if typeof(shipments) == "table" then
		for sectorId, dot in pairs(sectorDots) do
			local sh = shipments[sectorId]
			local lbl = sectorStatusLabels[sectorId]
			local pill = sectorPills[sectorId]
			local tag = SECTOR_TAGS[sectorId] or "SEC"
			if typeof(sh) == "table" then
				local st = if pill then pill:FindFirstChildOfClass("UIStroke") else nil
				local isUnlocked = (whLevels == nil) or ((whLevels[sh.Category] or 0) >= 1)
				if not isUnlocked then
					dot.BackgroundColor3 = C_OXBLOOD
					if pill then pill.BackgroundColor3 = Color3.fromRGB(34, 18, 22) end
					if st then st.Color = Color3.fromRGB(118, 42, 50) end
					if lbl then
						lbl.Text = tag .. " • LOCKED"
						lbl.TextColor3 = Color3.fromRGB(224, 146, 150)
					end
				elseif sh.Phase == "EnRoute" then
					dot.BackgroundColor3 = C_GOLD
					if pill then pill.BackgroundColor3 = Color3.fromRGB(44, 36, 22) end
					if st then st.Color = C_GOLD_DIM end
					if lbl then
						lbl.Text = tag .. " • EN ROUTE"
						lbl.TextColor3 = C_GOLD
					end
				elseif sh.Phase == "Arrived" then
					dot.BackgroundColor3 = C_EMERALD_BRIGHT
					if pill then pill.BackgroundColor3 = Color3.fromRGB(22, 42, 32) end
					if st then st.Color = C_EMERALD end
					if lbl then
						lbl.Text = tag .. " • STEAL!"
						lbl.TextColor3 = Color3.fromRGB(168, 232, 188)
					end
				else
					dot.BackgroundColor3 = C_ASH
					if pill then pill.BackgroundColor3 = C_INNER end
					if st then st.Color = C_BORDER end
					if lbl then
						lbl.Text = string.format("%s • %ds", tag, tonumber(sh.SecondsUntilNext) or 0)
						lbl.TextColor3 = C_BONE
					end
				end
			end
		end
	end

	-- Objective copy
	if objectiveLabel then
		local totalStock = 0
		local unlockedWh = 0
		if state.Warehouse then
			if state.Warehouse.CategoryTotals then
				for _, v in pairs(state.Warehouse.CategoryTotals) do
					totalStock += v
				end
			end
			if state.Warehouse.Levels then
				for _, lv in pairs(state.Warehouse.Levels) do
					if lv >= 1 then
						unlockedWh += 1
					end
				end
			end
		end
		local readyDishes = if kitchen then (kitchen.ReadyTotal or 0) else 0
		local rep = if profile then (profile.Reputation or 0) else 0
		local restLv = if profile then (profile.RestaurantLevel or 1) else 1
		local crewCount = if profile then (profile.CrewCount or 0) else 0
		local waiterCount = tonumber(state.WaiterCount) or 0
		local courierCount = tonumber(state.CourierCount) or 0
		local branch = state.CentralParkBranch
		local underShakedown = typeof(branch) == "table" and branch.UnderShakedown == true

		local dishesServed = tonumber(profile.TotalDishesServed) or 0
		local dailyStreak = tonumber(profile.DailyStreak) or 0
		local lastFreeSpin = tonumber(profile.LastFreeSpinAt) or 0
		local guardCount = tonumber(state.BodyguardCount) or tonumber(profile.BodyguardCount) or 0
		local hasVaultOrSpin = dailyStreak >= 1 or lastFreeSpin > 0
		local hasStarterStaff = crewCount >= 1 or waiterCount >= 1 or guardCount >= 1
		local starterDoneCount = (if dishesServed >= 1 then 1 else 0)
			+ (if dishesServed >= 2 then 1 else 0)
			+ (if hasVaultOrSpin then 1 else 0)
			+ (if hasStarterStaff then 1 else 0)

		if underShakedown then
			objectiveLabel.Text = "ALERT: Central Park Bistro under Shakedown! Open Empire [U] -> DEFEND (+260G)!"
		elseif not state.BaseSlot then
			objectiveLabel.Text = "STEP 1: Select and claim your Restaurant Plaza Base."
		elseif readyDishes > 0 and waiterCount == 0 then
			objectiveLabel.Text = "STARTER GUIDE (+500G): Press [SERVE] below to deliver your hot dish to a waiting guest!"
		elseif starterDoneCount < 4 then
			if dishesServed < 1 then
				objectiveLabel.Text = string.format("STARTER %d/4 (+500G): Open Kitchen [C] and cook Grilled Island Fish (starter stock ready!).", starterDoneCount)
			elseif dishesServed < 2 then
				objectiveLabel.Text = string.format("STARTER %d/4 (+500G): Cook & Serve 1 more guest (%d/2) in Kitchen [C] or [SERVE]!", starterDoneCount, dishesServed)
			elseif not hasVaultOrSpin then
				objectiveLabel.Text = string.format("STARTER %d/4 (+500G): Claim Day 1 Vault in Empire [U] -> Ops (+250G) or Spin Lucky Wheel!", starterDoneCount)
			else
				objectiveLabel.Text = string.format("STARTER %d/4 (+500G): Hire your 1st Chef, Waiter, or Bodyguard in Empire [U]!", starterDoneCount)
			end
		elseif courierCount == 0 or crewCount == 0 or waiterCount == 0 then
			objectiveLabel.Text = string.format(
				"Hire Couriers (%d/2), Chefs (%d), & Waiters (%d/5) in Empire [U].",
				courierCount,
				crewCount,
				waiterCount
			)
		elseif typeof(branch) == "table" and not branch.Owned then
			objectiveLabel.Text = "Buy Central Park Bistro (3,750G in Empire [U]) & call your staff!"
		elseif unlockedWh < 4 then
			objectiveLabel.Text = string.format("Open Storage [B] to unlock Ingredient Warehouses (%d/4) for more dishes & Mafia shipments.", unlockedWh)
		elseif restLv < 2 then
			objectiveLabel.Text = "Upgrade Restaurant HQ [U], escort Convoys & complete Contracts!"
		else
			objectiveLabel.Text = "Conquer all 52 Turf Blocks & Outposts, finish Contracts [U] & reign as Food Emperor!"
		end
	end

	-- VIP Critic copy
	if vipOrderLabel then
		local vip = state.VIPOrder
		if typeof(vip) == "table" and vip.DisplayName then
			vipOrderLabel.Text = string.format(
				"%s\n+%dG  •  +%d Rep  •  %ds",
				vip.DisplayName,
				vip.BonusCoins or 0,
				vip.BonusRep or 0,
				vip.Remaining or 0
			)
		else
			vipOrderLabel.Text = "Next VIP Critic order pending..."
		end
	end

	-- Express Delivery copy & button state
	if expressOrderLabel and expressAcceptBtn then
		local exp = state.ExpressDelivery
		if typeof(exp) == "table" then
			local comboStr = if (exp.Combo or 0) > 0 then string.format(" [x%d]", exp.Combo) else ""
			if exp.Status == "Active" then
				expressOrderLabel.Text = string.format(
					"%s -> %s\n%ds left • +%dG + Tip%s",
					tostring(exp.DishName or "Meal"),
					tostring(exp.DropName or "Center"),
					tonumber(exp.Remaining) or 0,
					tonumber(exp.BaseGold) or 100,
					comboStr
				)
				expressAcceptBtn.Text = string.format("EN ROUTE (%ds)", tonumber(exp.Remaining) or 0)
				expressAcceptBtn.BackgroundColor3 = Color3.fromRGB(134, 92, 34)
			elseif exp.Status == "Available" then
				expressOrderLabel.Text = string.format(
					"%s • %s\n%s • +%dG (%ds)%s",
					tostring(exp.CustomerName or "Guest"),
					tostring(exp.DishName or "Meal"),
					tostring(exp.DropName or "Center"),
					tonumber(exp.BaseGold) or 100,
					tonumber(exp.Duration) or 45,
					comboStr
				)
				expressAcceptBtn.Text = "ACCEPT EXPRESS"
				expressAcceptBtn.BackgroundColor3 = C_EMERALD
			else
				expressOrderLabel.Text = string.format("Next express dispatch in %ds%s", tonumber(exp.Remaining) or 5, comboStr)
				expressAcceptBtn.Text = "STANDBY"
				expressAcceptBtn.BackgroundColor3 = C_BORDER
			end
		end
	end

	-- Top-Right Urban Turf Control Card (52 Blocks & Outposts + Progress Bar)
	local turf = state.Turf
	if typeof(turf) == "table" then
		latestTurfState = turf
		local owned = tonumber(turf.OwnedCount) or 0
		local total = tonumber(turf.TotalBlocks) or 52
		local inc = tonumber(turf.IncomePerCycle) or 0
		local mono = tonumber(turf.Monopolies) or 0
		if turfBlocksLabel then
			turfBlocksLabel.Text = string.format("%d / %d BLOCKS", owned, total)
		end
		if turfIncomeLabel then
			local monoTag = if mono > 0 then string.format(" (%dM)", mono) else ""
			turfIncomeLabel.Text = string.format("+%dG/20s%s", inc, monoTag)
		end
		if turfProgressFill then
			turfProgressFill.Size = UDim2.fromScale(math.clamp(owned / math.max(1, total), 0, 1), 1)
		end
		if turfAlertLabel and typeof(turf.Blocks) == "table" then
			local myFaction = if typeof(turf.MyFaction) == "string" and turf.MyFaction ~= ""
				then turf.MyFaction
				elseif typeof(slot) == "string" and slot ~= "" then ("Base_" .. slot)
				else ("Player_" .. tostring(Players.LocalPlayer.UserId))
			local underAttackName: string? = nil
			for _, b in pairs(turf.Blocks) do
				if typeof(b) == "table" and b.Owner == myFaction and b.UnderAttack == true then
					underAttackName = tostring(b.DisplayName or "Your Block")
					break
				end
			end
			if underAttackName then
				turfAlertLabel.Text = "RAID ACTIVE: " .. string.upper(underAttackName)
				turfAlertLabel.TextColor3 = Color3.fromRGB(232, 102, 108)
			elseif owned == 0 then
				turfAlertLabel.Text = "Capture blocks for Gold + 10-70 Stock"
				turfAlertLabel.TextColor3 = C_ASH
			else
				turfAlertLabel.Text = "Hold all 13 in a quadrant for +50%"
				turfAlertLabel.TextColor3 = Color3.fromRGB(154, 212, 172)
			end
		end
	end

	-- Update Central Park Mega Supply Vault Live Tracker Pill
	local cpBranch = state.CentralParkBranch
	if typeof(cpBranch) == "table" then
		local vPos = cpBranch.MegaVaultPos
		if typeof(vPos) == "table" then
			latestCentralParkVaultPos = Vector3.new(tonumber(vPos.X) or 0, tonumber(vPos.Y) or 4, tonumber(vPos.Z) or 42)
		end
		local cdLeft = tonumber(cpBranch.MegaVaultCooldownLeft) or 0
		latestVaultReady = (cdLeft <= 0)
		if parkVaultBtn and parkVaultLbl then
			local st = parkVaultBtn:FindFirstChildOfClass("UIStroke")
			if latestVaultReady then
				parkVaultBtn.BackgroundColor3 = Color3.fromRGB(18, 44, 34)
				parkVaultLbl.Text = "PARK VAULT: READY (100-300)  [GPS]"
				parkVaultLbl.TextColor3 = Color3.fromRGB(122, 242, 174)
				if st then st.Color = Color3.fromRGB(64, 192, 124) end
			else
				parkVaultBtn.BackgroundColor3 = Color3.fromRGB(32, 26, 18)
				parkVaultLbl.Text = string.format("PARK VAULT: RESTOCKING %ds [GPS]", cdLeft)
				parkVaultLbl.TextColor3 = Color3.fromRGB(244, 196, 98)
				if st then st.Color = C_GOLD_DIM end
			end
		end
	end

	-- Update Smart Low / Out-of-Stock Alert + 1-Click Supply GPS!
	if lowStockCard and lowStockTitleLbl and lowStockDescLbl then
		local wh = state.Warehouse
		local zeroCats: { string } = {}
		local lowCats: { string } = {}
		local lowestQty = math.huge
		local lowestName = ""
		if typeof(wh) == "table" and typeof(wh.Levels) == "table" and typeof(wh.CategoryTotals) == "table" then
			for _, cat in ipairs({ "Fish", "Meat", "Vegetable", "Fruit" }) do
				local lv = tonumber(wh.Levels[cat]) or 0
				if lv >= 1 then
					local qty = tonumber(wh.CategoryTotals[cat]) or 0
					if qty <= 0 then
						table.insert(zeroCats, string.upper(cat))
						if qty < lowestQty then
							lowestQty = qty
							lowestName = string.upper(cat)
						end
					elseif qty <= 10 then
						table.insert(lowCats, string.upper(cat))
						if qty < lowestQty then
							lowestQty = qty
							lowestName = string.upper(cat)
						end
					end
				end
			end
		end

		if #zeroCats > 0 or #lowCats > 0 then
			lowStockCard.Visible = true
			if #zeroCats > 0 then
				lowStockCard.BackgroundColor3 = Color3.fromRGB(48, 14, 18)
				if lowStockStroke then lowStockStroke.Color = Color3.fromRGB(246, 74, 84) end
				lowStockTitleLbl.Text = "OUT OF STOCK: " .. table.concat(zeroCats, ", ")
				lowStockTitleLbl.TextColor3 = Color3.fromRGB(255, 118, 124)
				lowStockDescLbl.Text = "0 storage pauses cooking! Tap GPS to raid Central Park or Turf."
			else
				lowStockCard.BackgroundColor3 = Color3.fromRGB(42, 32, 14)
				if lowStockStroke then lowStockStroke.Color = Color3.fromRGB(244, 184, 62) end
				lowStockTitleLbl.Text = string.format("LOW STOCK: %s (%d LEFT)", lowestName, math.floor(lowestQty))
				lowStockTitleLbl.TextColor3 = Color3.fromRGB(252, 212, 112)
				lowStockDescLbl.Text = "Running low! Tap GPS for Central Park (100-300) or Turf."
			end

			-- Smart best supply target selection for 1-click GPS button!
			if latestVaultReady then
				latestSupplyGpsPos = latestCentralParkVaultPos
				latestSupplyGpsLabel = "Central Park Mega Vault (100-300 Stock)"
			else
				-- Pick nearest Turf Block (or Central Park Shipments fallback)
				local bestTurfPos: Vector3? = nil
				local bestTurfName = "Central Park Mafia Shipments"
				local bestDist = math.huge
				local lpChar = Players.LocalPlayer.Character
				local lpRoot = if lpChar then lpChar:FindFirstChild("HumanoidRootPart") else nil
				local refPos = if lpRoot and lpRoot:IsA("BasePart") then lpRoot.Position else Vector3.new(0, 4, 0)
				if typeof(turf) == "table" and typeof(turf.Blocks) == "table" then
					for _, b in pairs(turf.Blocks) do
						if typeof(b) == "table" and typeof(b.PlazaX) == "number" and typeof(b.PlazaZ) == "number" then
							local p = Vector3.new(b.PlazaX, 4, b.PlazaZ)
							local d = (p - refPos).Magnitude
							if d < bestDist then
								bestDist = d
								bestTurfPos = p
								bestTurfName = tostring(b.DisplayName or "Turf Block") .. " (10-70 Stock)"
							end
						end
					end
				end
				latestSupplyGpsPos = bestTurfPos or Vector3.new(0, 4, 0)
				latestSupplyGpsLabel = bestTurfName
			end
		else
			lowStockCard.Visible = false
		end
	end

	-- Update 2x2 Tactical Gadgets (always cleanly shown in symmetric 2x2 grid; highlights when owned/ready!)
	local bm = state.BlackMarket
	local flashCount = if typeof(bm) == "table" then (tonumber(bm.Flashbangs) or 0) else 0
	local c4Count = if typeof(bm) == "table" then (tonumber(bm.C4Charges) or 0) else 0
	local hasDash = typeof(bm) == "table" and bm.HasShadowDash == true

	if flashBtnRef and flashMainLbl then
		flashMainLbl.Text = if flashCount > 0 then string.format("FLASH %d", flashCount) else "FLASH"
		flashBtnRef.BackgroundColor3 = if flashCount > 0 then Color3.fromRGB(48, 42, 26) else C_OBS
		flashBtnRef.BackgroundTransparency = if flashCount > 0 then 0.04 else 0.16
		local st = flashBtnRef:FindFirstChildOfClass("UIStroke")
		if st then st.Color = if flashCount > 0 then C_GOLD else C_BORDER end
	end
	if c4BtnRef and c4MainLbl then
		c4MainLbl.Text = if c4Count > 0 then string.format("C4 (%d)", c4Count) else "C4"
		c4BtnRef.BackgroundColor3 = if c4Count > 0 then C_CRIMSON_BG else C_OBS
		c4BtnRef.BackgroundTransparency = if c4Count > 0 then 0.04 else 0.16
		local st = c4BtnRef:FindFirstChildOfClass("UIStroke")
		if st then st.Color = if c4Count > 0 then C_OXBLOOD else C_BORDER end
	end
	if dashBtnRef and dashMainLbl then
		dashMainLbl.Text = "SHADOW"
		local keyLbl = dashBtnRef:FindFirstChild("KeyLabel")
		if keyLbl and keyLbl:IsA("TextLabel") then
			keyLbl.Text = if hasDash then "[8]" else "[LOCK]"
			keyLbl.TextColor3 = if hasDash then Color3.fromRGB(168, 198, 232) else C_ASH
		end
		dashBtnRef.BackgroundColor3 = if hasDash then Color3.fromRGB(24, 34, 48) else C_OBS
		dashBtnRef.BackgroundTransparency = if hasDash then 0.04 else 0.16
		local st = dashBtnRef:FindFirstChildOfClass("UIStroke")
		if st then st.Color = if hasDash then C_STEEL else C_BORDER end
	end

	-- Update Squad Command Buttons (bright when guards/mercenaries active, subtly dimmed when none hired)
	local hasGuards = (tonumber(state.BodyguardCount) or 0) > 0
	local merc = state.MercenaryMafia
	local hasMerc = typeof(merc) == "table" and merc.Active == true
	local showSquad = hasGuards or hasMerc
	if attackBtnRef then
		attackBtnRef.BackgroundTransparency = if showSquad then 0.04 else 0.22
	end
	if recallBtnRef then
		recallBtnRef.BackgroundTransparency = if showSquad then 0.04 else 0.22
	end

	-- Option 4: Live Top Mafia Raid Status Banner Bar (auto-appears on Warning / Active Raid, hides cleanly when Idle!)
	local pg = Players.LocalPlayer and Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local mainGui = if pg then pg:FindFirstChild("FoodEmpireHUD") else nil
	if mainGui and mainGui:IsA("ScreenGui") then
		local raidBar = mainGui:FindFirstChild("MafiaRaidStatusBar")
		local raidState = state.NightRaid
		local rPhase = if typeof(raidState) == "table" then tostring(raidState.Phase or "Idle") else "Idle"
		local showRaid = (rPhase == "Warning" or rPhase == "Active")
		if showRaid and not raidBar then
			local bar = Instance.new("Frame")
			bar.Name = "MafiaRaidStatusBar"
			bar.AnchorPoint = Vector2.new(0.5, 0)
			bar.Position = UDim2.new(0.5, 0, 0, 102)
			bar.Size = UDim2.fromOffset(424, 44)
			bar.BackgroundColor3 = Color3.fromRGB(22, 12, 16)
			bar.BackgroundTransparency = 0.08
			bar.ZIndex = 24
			bar.Parent = mainGui
			Instance.new("UICorner", bar).CornerRadius = UDim.new(0, 8)
			local st = Instance.new("UIStroke")
			st.Name = "Border"
			st.Color = Color3.fromRGB(228, 52, 62)
			st.Thickness = 1.6
			st.Parent = bar

			local title = Instance.new("TextLabel")
			title.Name = "TitleLabel"
			title.Position = UDim2.fromOffset(10, 3)
			title.Size = UDim2.new(1, -20, 0, 20)
			title.BackgroundTransparency = 1
			title.Font = Enum.Font.GothamBlack
			title.TextSize = 12
			title.TextColor3 = Color3.fromRGB(255, 224, 152)
			title.Parent = bar

			local track = Instance.new("Frame")
			track.Name = "Track"
			track.Position = UDim2.fromOffset(10, 26)
			track.Size = UDim2.new(1, -20, 0, 10)
			track.BackgroundColor3 = Color3.fromRGB(36, 22, 26)
			track.ClipsDescendants = true
			track.Parent = bar
			Instance.new("UICorner", track).CornerRadius = UDim.new(0, 4)

			local fill = Instance.new("Frame")
			fill.Name = "Fill"
			fill.Size = UDim2.fromScale(1, 1)
			fill.BackgroundColor3 = Color3.fromRGB(228, 46, 56)
			fill.BorderSizePixel = 0
			fill.Parent = track
			Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 4)
			raidBar = bar
		end
		if raidBar and raidBar:IsA("Frame") then
			raidBar.Visible = showRaid
			if showRaid and typeof(raidState) == "table" then
				local title = raidBar:FindFirstChild("TitleLabel")
				local track = raidBar:FindFirstChild("Track")
				local fill = if track then track:FindFirstChild("Fill") else nil
				local border = raidBar:FindFirstChild("Border")
				local grp = string.upper(tostring(raidState.GroupName or "MAFIA RAID"))
				local remSec = tonumber(raidState.TimeRemaining) or 0
				if rPhase == "Warning" then
					if title and title:IsA("TextLabel") then
						title.Text = string.format("⚠️ INCOMING %s  •  ARRIVING IN %ds  •  DEFEND YOUR BASE!", grp, remSec)
						title.TextColor3 = Color3.fromRGB(255, 212, 88)
					end
					if border and border:IsA("UIStroke") then
						border.Color = Color3.fromRGB(246, 184, 52)
					end
					if fill and fill:IsA("Frame") then
						fill.Size = UDim2.fromScale(math.clamp(remSec / 12, 0.04, 1), 1)
						fill.BackgroundColor3 = Color3.fromRGB(246, 184, 52)
					end
				else
					local alive = tonumber(raidState.AliveCount) or 0
					local total = math.max(1, tonumber(raidState.TotalCount) or 1)
					local breach = tonumber(raidState.BreachProgress) or 0
					if title and title:IsA("TextLabel") then
						title.Text = string.format("⚔️ %s  •  %d/%d RAIDERS LEFT  •  BREACH %d%%  •  %ds", grp, alive, total, breach, remSec)
						title.TextColor3 = Color3.fromRGB(255, 224, 196)
					end
					if border and border:IsA("UIStroke") then
						border.Color = Color3.fromRGB(228, 48, 58)
					end
					if fill and fill:IsA("Frame") then
						fill.Size = UDim2.fromScale(math.clamp(alive / total, 0.04, 1), 1)
						fill.BackgroundColor3 = Color3.fromRGB(228, 46, 56)
					end
				end
			end
		end

		-- Option 4b: Crisp Red Damage Edge Flash whenever the player takes damage!
		if not mainGui:GetAttribute("DamageVignetteHooked") then
			mainGui:SetAttribute("DamageVignetteHooked", true)
			local vig = Instance.new("Frame")
			vig.Name = "DamageEdgeFlash"
			vig.Size = UDim2.fromScale(1, 1)
			vig.BackgroundColor3 = Color3.fromRGB(218, 28, 38)
			vig.BackgroundTransparency = 1
			vig.ZIndex = 30
			vig.Active = false
			vig.Parent = mainGui
			local vStroke = Instance.new("UIStroke")
			vStroke.Color = Color3.fromRGB(238, 36, 48)
			vStroke.Thickness = 14
			vStroke.Transparency = 1
			vStroke.Parent = vig

			local function hookCharDmg(ch: Model)
				local h = ch:WaitForChild("Humanoid", 8)
				if not h or not h:IsA("Humanoid") then return end
				local lastHp = h.Health
				h.HealthChanged:Connect(function(newHp: number)
					if newHp < lastHp - 1.5 then
						local ts = game:GetService("TweenService")
						vig.BackgroundTransparency = 0.84
						vStroke.Transparency = 0.28
						ts:Create(vig, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()
						ts:Create(vStroke, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Transparency = 1 }):Play()
					end
					lastHp = newHp
				end)
			end
			if Players.LocalPlayer.Character then
				task.spawn(hookCharDmg, Players.LocalPlayer.Character)
			end
			Players.LocalPlayer.CharacterAdded:Connect(hookCharDmg)
		end
	end
end

return HUDController
