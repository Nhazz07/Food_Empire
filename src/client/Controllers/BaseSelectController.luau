--!strict

-- BaseSelectController: Free-Roam Explore Mode + Floating PLAY Button -> 4-Base Co-op Selector.
-- Before clicking PLAY, players can walk, jump, sprint, and explore the city freely while all
-- game HUD & functions stay cleanly hidden. Clicking PLAY opens the 4-Base Co-op Picker;
-- selecting a base teleports you to your base and reveals the full game!

export type ChooseBaseCallback = (slot: "North" | "South" | "East" | "West" | "Auto") -> ()

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")

type BaseOptionSpec = {
	Slot: "North" | "South" | "East" | "West",
	Title: string,
	ZoneLabel: string,
	SupplyText: string,
	Accent: Color3,
}

local BaseSelectController = {}

local C_OBS = Color3.fromRGB(11, 13, 18)
local C_PANEL = Color3.fromRGB(17, 20, 27)
local C_CARD = Color3.fromRGB(22, 26, 35)
local C_BORDER = Color3.fromRGB(50, 56, 70)
local C_BRASS = Color3.fromRGB(198, 162, 84)
local C_GOLD = Color3.fromRGB(244, 214, 134)
local C_TEXT = Color3.fromRGB(238, 236, 228)
local C_MUTED = Color3.fromRGB(164, 170, 184)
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
	},
	{
		Slot = "South",
		Title = "SOUTH CASTLE",
		ZoneLabel = "GOLD SYNDICATE",
		SupplyText = "Near Fishing Port & Fruit Orchard",
		Accent = Color3.fromRGB(218, 168, 52),
	},
	{
		Slot = "East",
		Title = "EAST CASTLE",
		ZoneLabel = "CYAN SYNDICATE",
		SupplyText = "Near Butcher Ranch & Fishing Port",
		Accent = Color3.fromRGB(48, 162, 224),
	},
	{
		Slot = "West",
		Title = "WEST CASTLE",
		ZoneLabel = "CRIMSON SYNDICATE",
		SupplyText = "Near Veg Farm & Fruit Orchard",
		Accent = Color3.fromRGB(214, 66, 72),
	},
}

local dedicatedGuiRef: ScreenGui? = nil
local exploreDock: Frame? = nil
local exploreStatsLabel: TextLabel? = nil
local pickerBackdrop: Frame? = nil
local noticeBar: Frame? = nil
local noticeLabel: TextLabel? = nil
local claimButtons: { [string]: TextButton } = {}
local statusLabels: { [string]: TextLabel } = {}
local countBadges: { [string]: TextLabel } = {}
local cardStrokes: { [string]: UIStroke } = {}

local hiddenGameplayGuis: { [ScreenGui]: boolean } = {}
local guiAddedConn: RBXScriptConnection? = nil

local isPreGameActive = true -- true whenever player has not claimed a base yet (Explore Mode OR Picker open)
local isPickerOpen = false
local pendingChoice = false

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

-- Hide ALL gameplay ScreenGuis & world ProximityPrompts while in Pre-Game Explore Mode,
-- while keeping full WASD / Jump / Sprint / Camera exploration 100% unlocked!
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

	-- Keep steal/buy prompts off during Free Explore so game actions only activate once you PLAY & pick a base!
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
		return
	end
	dedicatedGuiRef.Enabled = true
	if exploreDock then
		exploreDock.Visible = not isPickerOpen
	end
	if pickerBackdrop then
		pickerBackdrop.Visible = isPickerOpen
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
	-- STAGE 1: UNOBTRUSIVE FLOATING "PLAY" DOCK (FREE-ROAM EXPLORE MODE!)
	-- Player can walk, jump, sprint & explore the entire world freely!
	-- =========================================================================
	local dock = Instance.new("Frame")
	dock.Name = "ExplorePlayDock"
	dock.AnchorPoint = Vector2.new(0.5, 1)
	dock.Position = UDim2.new(0.5, 0, 1, -28)
	dock.Size = UDim2.fromOffset(368, 96)
	dock.BackgroundColor3 = C_PANEL
	dock.BackgroundTransparency = 0.06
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
	-- STAGE 2: 4-BASE CO-OP SELECTOR MODAL (OPENS WHEN PLAYER CLICKS "PLAY"!)
	-- =========================================================================
	local backdrop = Instance.new("Frame")
	backdrop.Name = "BasePickerBackdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.fromRGB(7, 9, 13)
	backdrop.BackgroundTransparency = 0.28
	backdrop.ZIndex = 64
	backdrop.Visible = false
	backdrop.Active = true
	backdrop.Parent = dedicatedGui
	pickerBackdrop = backdrop

	local modal = Instance.new("Frame")
	modal.Name = "BaseSelectModal"
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.5)
	modal.Size = UDim2.fromOffset(748, 524)
	modal.BackgroundColor3 = C_PANEL
	modal.ZIndex = 65
	modal.Parent = backdrop
	makeCorner(modal, 12)
	makeStroke(modal, C_BRASS, 1.8)

	local pTrim = Instance.new("Frame")
	pTrim.Size = UDim2.new(1, 0, 0, 3)
	pTrim.BackgroundColor3 = C_BRASS
	pTrim.BorderSizePixel = 0
	pTrim.ZIndex = 66
	pTrim.Parent = modal

	local title = Instance.new("TextLabel")
	title.Position = UDim2.new(0, 24, 0, 18)
	title.Size = UDim2.new(1, -210, 0, 30)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "CHOOSE YOUR CO-OP BASE"
	title.TextSize = 22
	title.TextColor3 = C_GOLD
	title.ZIndex = 66
	title.Parent = modal

	local keepExploreBtn = Instance.new("TextButton")
	keepExploreBtn.Name = "KeepExploringBtn"
	keepExploreBtn.AnchorPoint = Vector2.new(1, 0)
	keepExploreBtn.Position = UDim2.new(1, -22, 0, 18)
	keepExploreBtn.Size = UDim2.fromOffset(132, 28)
	keepExploreBtn.BackgroundColor3 = C_CARD
	keepExploreBtn.Font = Enum.Font.GothamBold
	keepExploreBtn.Text = "KEEP EXPLORING"
	keepExploreBtn.TextSize = 10
	keepExploreBtn.TextColor3 = C_TEXT
	keepExploreBtn.ZIndex = 67
	keepExploreBtn.Parent = modal
	makeCorner(keepExploreBtn, 6)
	makeStroke(keepExploreBtn, C_BORDER, 1)
	keepExploreBtn.MouseButton1Click:Connect(function()
		isPickerOpen = false
		syncPreGameVisibility()
	end)

	local sub = Instance.new("TextLabel")
	sub.Position = UDim2.new(0, 24, 0, 50)
	sub.Size = UDim2.new(1, -48, 0, 20)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.GothamMedium
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.Text = "Claim an open base (0/2) to become Base Leader, or join a comrade's 1/2 base to share Restaurant, Warehouses & Turf."
	sub.TextSize = 12
	sub.TextColor3 = C_MUTED
	sub.ZIndex = 66
	sub.Parent = modal

	local nBar = Instance.new("Frame")
	nBar.Name = "NoticeBar"
	nBar.Position = UDim2.new(0, 24, 0, 76)
	nBar.Size = UDim2.new(1, -48, 0, 28)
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
	gridHolder.Position = UDim2.new(0, 24, 0, 112)
	gridHolder.Size = UDim2.new(1, -48, 0, 344)
	gridHolder.BackgroundTransparency = 1
	gridHolder.ZIndex = 66
	gridHolder.Parent = modal

	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(342, 164)
	grid.CellPadding = UDim2.fromOffset(16, 14)
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.VerticalAlignment = Enum.VerticalAlignment.Top
	grid.Parent = gridHolder

	for _, opt in ipairs(BASE_OPTIONS) do
		local card = Instance.new("Frame")
		card.Name = "Card_" .. opt.Slot
		card.BackgroundColor3 = C_CARD
		card.ZIndex = 66
		card.Parent = gridHolder
		makeCorner(card, 10)
		cardStrokes[opt.Slot] = makeStroke(card, C_BORDER, 1.4)

		local accentBar = Instance.new("Frame")
		accentBar.Size = UDim2.new(1, 0, 0, 4)
		accentBar.BackgroundColor3 = opt.Accent
		accentBar.BorderSizePixel = 0
		accentBar.ZIndex = 67
		accentBar.Parent = card

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Position = UDim2.new(0, 14, 0, 14)
		nameLbl.Size = UDim2.new(1, -110, 0, 22)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Font = Enum.Font.GothamBlack
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.Text = opt.Title
		nameLbl.TextSize = 16
		nameLbl.TextColor3 = C_TEXT
		nameLbl.ZIndex = 67
		nameLbl.Parent = card

		local badge = Instance.new("TextLabel")
		badge.Name = "CountBadge"
		badge.AnchorPoint = Vector2.new(1, 0)
		badge.Position = UDim2.new(1, -14, 0, 14)
		badge.Size = UDim2.fromOffset(82, 22)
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
		zoneLbl.Position = UDim2.new(0, 14, 0, 38)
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
		statusBox.Position = UDim2.new(0, 14, 0, 62)
		statusBox.Size = UDim2.new(1, -28, 0, 36)
		statusBox.BackgroundColor3 = C_OBS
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
		statusLbl.TextSize = 11
		statusLbl.TextColor3 = C_GOLD
		statusLbl.ZIndex = 68
		statusLbl.Parent = statusBox
		statusLabels[opt.Slot] = statusLbl

		local btn = Instance.new("TextButton")
		btn.Name = "Claim_" .. opt.Slot
		btn.Position = UDim2.new(0, 14, 1, -48)
		btn.Size = UDim2.new(1, -28, 0, 36)
		btn.BackgroundColor3 = opt.Accent
		btn.Font = Enum.Font.GothamBlack
		btn.Text = "CLAIM " .. string.upper(opt.Slot) .. " BASE"
		btn.TextSize = 13
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.ZIndex = 68
		btn.Parent = card
		makeCorner(btn, 7)
		claimButtons[opt.Slot] = btn

		btn.MouseButton1Click:Connect(function()
			if pendingChoice or not btn.Active then
				return
			end
			pendingChoice = true
			task.delay(0.6, function()
				pendingChoice = false
			end)
			onChooseBase(opt.Slot)
		end)
	end

	local footHint = Instance.new("TextLabel")
	footHint.Position = UDim2.new(0, 24, 1, -46)
	footHint.Size = UDim2.new(1, -220, 0, 32)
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
	autoBtn.Position = UDim2.new(1, -24, 1, -16)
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

	isPreGameActive = true
	isPickerOpen = false
	setGameplayHUDHidden(true)
	syncPreGameVisibility()
end

function BaseSelectController.Update(state: { [string]: any }): ()
	if not dedicatedGuiRef then
		return
	end

	local hasBase = typeof(state.BaseSlot) == "string" and state.BaseSlot ~= ""
	if hasBase then
		isPreGameActive = false
		isPickerOpen = false
		pendingChoice = false
		setGameplayHUDHidden(false)
		syncPreGameVisibility()
		return
	end

	-- Player has no base yet (Explore Mode on join, OR switched bases / kicked by Leader!)
	isPreGameActive = true
	setGameplayHUDHidden(true)

	local kickNotice = state.KickedFromBaseNotice
	if typeof(kickNotice) == "string" and kickNotice ~= "" then
		-- If kicked by Leader or clicked Switch Base, open the 4-Base Picker right away (still lets them click KEEP EXPLORING!)
		isPickerOpen = true
		if noticeBar and noticeLabel then
			noticeLabel.Text = kickNotice
			noticeBar.Visible = true
		end
	else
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
		end
	end

	if exploreStatsLabel then
		exploreStatsLabel.Text = string.format("Explore freely (%d/8 in bases • %d open) — click PLAY to begin!", totalOnline, openBases)
	end
end

return BaseSelectController
