--!strict

-- SettingsController:
-- Sleek compact Noir-Gold Settings HUD Pill & Popover (SFX Volume, Auto-Sprint, Low-GFX FPS Boost)
-- Docked cleanly right beside Scoreboard [TAB] with zero overlap across all screen widths.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local AudioController = require(script.Parent:WaitForChild("AudioController"))
local MovementController = require(script.Parent:WaitForChild("MovementController"))
local CombatViewmodelController = require(script.Parent:WaitForChild("CombatViewmodelController"))

local SettingsController = {}

local FONT_TITLE = Enum.Font.GothamBlack
local FONT_BODY = Enum.Font.GothamBold
local FONT_REG = Enum.Font.Gotham

local C_OBS = Color3.fromRGB(15, 18, 25)
local C_OBS_DEEP = Color3.fromRGB(10, 12, 18)
local C_INNER = Color3.fromRGB(22, 26, 36)
local C_BORDER = Color3.fromRGB(54, 60, 74)
local C_GOLD = Color3.fromRGB(228, 186, 92)
local C_GOLD_HI = Color3.fromRGB(255, 224, 128)
local C_GOLD_DIM = Color3.fromRGB(122, 102, 58)
local C_BONE = Color3.fromRGB(242, 240, 234)
local C_ASH = Color3.fromRGB(156, 164, 182)
local C_GREEN = Color3.fromRGB(48, 198, 116)
local C_GREEN_BG = Color3.fromRGB(18, 48, 34)
local C_RED = Color3.fromRGB(218, 66, 78)

local VOLUME_STEPS = {
	{ Label = "100%", Scale = 1.0, Color = C_GREEN },
	{ Label = "50%", Scale = 0.5, Color = C_GOLD },
	{ Label = "MUTE", Scale = 0.0, Color = C_RED },
}

local initialized = false
local isOpen = false
local volumeIdx = 1
local autoSprintOn = false
local lowGfxOn = false
local savedShadows: boolean? = nil
local onBeforeOpen: (() -> ())? = nil

local hudBtn: TextButton? = nil
local hudStroke: UIStroke? = nil
local overlayScale: UIScale? = nil
local backdrop: TextButton? = nil
local cardFrame: Frame? = nil
local cardScale: UIScale? = nil

local volBtnRef: TextButton? = nil
local sprintBtnRef: TextButton? = nil
local gfxBtnRef: TextButton? = nil
local fpBtnRef: TextButton? = nil

local function makeCorner(parent: Instance, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function makeStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function applyLowGraphics(enabled: boolean): ()
	lowGfxOn = enabled
	if enabled then
		if savedShadows == nil then
			savedShadows = Lighting.GlobalShadows
		end
		Lighting.GlobalShadows = false
	else
		Lighting.GlobalShadows = if savedShadows ~= nil then savedShadows else true
	end
	for _, ch in ipairs(Lighting:GetChildren()) do
		if ch:IsA("BloomEffect") or ch:IsA("SunRaysEffect") or ch:IsA("DepthOfFieldEffect") then
			ch.Enabled = not enabled
		end
	end
end

local function refreshToggleVisuals(): ()
	if volBtnRef then
		local vSpec = VOLUME_STEPS[volumeIdx] or VOLUME_STEPS[1]
		volBtnRef.Text = vSpec.Label
		volBtnRef.TextColor3 = if vSpec.Scale == 0 then Color3.fromRGB(255, 168, 174) else Color3.new(1, 1, 1)
		volBtnRef.BackgroundColor3 = vSpec.Color:Lerp(C_OBS_DEEP, 0.52)
		local st = volBtnRef:FindFirstChildOfClass("UIStroke")
		if st then st.Color = vSpec.Color end
	end
	if sprintBtnRef then
		sprintBtnRef.Text = if autoSprintOn then "ON" else "OFF"
		sprintBtnRef.TextColor3 = if autoSprintOn then C_GREEN else C_ASH
		sprintBtnRef.BackgroundColor3 = if autoSprintOn then C_GREEN_BG else C_INNER
		local st = sprintBtnRef:FindFirstChildOfClass("UIStroke")
		if st then st.Color = if autoSprintOn then C_GREEN else C_BORDER end
	end
	if gfxBtnRef then
		gfxBtnRef.Text = if lowGfxOn then "ON (FAST)" else "OFF"
		gfxBtnRef.TextColor3 = if lowGfxOn then C_GREEN else C_ASH
		gfxBtnRef.BackgroundColor3 = if lowGfxOn then C_GREEN_BG else C_INNER
		local st = gfxBtnRef:FindFirstChildOfClass("UIStroke")
		if st then st.Color = if lowGfxOn then C_GREEN else C_BORDER end
	end
	if fpBtnRef then
		local fpOn = CombatViewmodelController.IsFirstPersonEnabled()
		fpBtnRef.Text = if fpOn then "1P (AUTO)" else "3RD PERSON"
		fpBtnRef.TextColor3 = if fpOn then C_GREEN else C_GOLD
		fpBtnRef.BackgroundColor3 = if fpOn then C_GREEN_BG else C_INNER
		local st = fpBtnRef:FindFirstChildOfClass("UIStroke")
		if st then st.Color = if fpOn then C_GREEN else C_GOLD_DIM end
	end
end

local function updateResponsiveLayout(): ()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	if vp.X <= 1 or vp.Y <= 1 then return end

	local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
	local scaleAttr = if pg then pg:GetAttribute("FoodEmpireHUDScale") else nil
	local hudScale = if typeof(scaleAttr) == "number" and scaleAttr > 0.1
		then scaleAttr
		else math.clamp(math.min(vp.X / 1360, vp.Y / 760), 0.62, 1.15)
	if overlayScale then
		overlayScale.Scale = hudScale
	end

	local logicalW = vp.X / hudScale
	if hudBtn then
		if logicalW >= 1180 then
			hudBtn.AnchorPoint = Vector2.new(0, 0)
			hudBtn.Position = UDim2.new(0.5, 426, 0, 8)
			hudBtn.Size = UDim2.fromOffset(48, 44)
		else
			hudBtn.AnchorPoint = Vector2.new(0, 0)
			hudBtn.Position = UDim2.new(0.5, 72, 0, 84)
			hudBtn.Size = UDim2.fromOffset(48, 28)
		end
	end
end

function SettingsController.IsOpen(): boolean
	return isOpen
end

function SettingsController.Open(): ()
	if isOpen or not backdrop or not cardScale then return end
	if onBeforeOpen then onBeforeOpen() end
	isOpen = true
	AudioController.PlayClick()
	refreshToggleVisuals()
	updateResponsiveLayout()
	backdrop.Visible = true
	cardScale.Scale = 0.94
	TweenService:Create(cardScale, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	if hudStroke then hudStroke.Color = C_GOLD_HI end
end

function SettingsController.Close(): ()
	if not isOpen or not backdrop or not cardScale then return end
	isOpen = false
	local bd = backdrop
	local sc = cardScale
	local tw = TweenService:Create(sc, TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.95 })
	tw.Completed:Connect(function()
		if not isOpen and bd then bd.Visible = false end
	end)
	tw:Play()
	if hudStroke then hudStroke.Color = C_GOLD_DIM end
end

function SettingsController.Toggle(): ()
	if isOpen then SettingsController.Close() else SettingsController.Open() end
end

function SettingsController.Init(parentGui: ScreenGui, beforeOpenCallback: (() -> ())?): ()
	if initialized then return end
	initialized = true
	onBeforeOpen = beforeOpenCallback

	-- 1. Sleek Top-Bar Settings Pill (Right beside 1/8 ROSTER [TAB])
	local btn = Instance.new("TextButton")
	btn.Name = "SettingsHudBtn"
	btn.AnchorPoint = Vector2.new(0, 0)
	btn.Position = UDim2.new(0.5, 426, 0, 8)
	btn.Size = UDim2.fromOffset(48, 44)
	btn.BackgroundColor3 = C_OBS
	btn.BackgroundTransparency = 0.06
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.ZIndex = 12
	btn.Parent = parentGui
	makeCorner(btn, 8)
	hudStroke = makeStroke(btn, C_GOLD_DIM, 1.2, 0.1)
	hudBtn = btn

	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(Color3.fromRGB(22, 26, 36), C_OBS_DEEP)
	g.Parent = btn

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Font = FONT_TITLE
	lbl.Text = "OPT"
	lbl.TextSize = 11
	lbl.TextColor3 = C_GOLD
	lbl.Active = false
	lbl.ZIndex = 13
	lbl.Parent = btn

	btn.MouseEnter:Connect(function()
		if not isOpen and hudStroke then hudStroke.Color = C_GOLD end
	end)
	btn.MouseLeave:Connect(function()
		if not isOpen and hudStroke then hudStroke.Color = C_GOLD_DIM end
	end)
	btn.MouseButton1Click:Connect(function()
		SettingsController.Toggle()
	end)

	-- 2. Compact Noir-Gold Settings Modal
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild("FoodEmpireSettingsGui")
	if existing then existing:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "FoodEmpireSettingsGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 54
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	local sc = Instance.new("UIScale")
	sc.Scale = 1
	sc.Parent = gui
	overlayScale = sc

	local scrim = Instance.new("TextButton")
	scrim.Name = "SettingsBackdrop"
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.BackgroundColor3 = Color3.fromRGB(6, 8, 13)
	scrim.BackgroundTransparency = 0.45
	scrim.BorderSizePixel = 0
	scrim.Text = ""
	scrim.AutoButtonColor = false
	scrim.Visible = false
	scrim.ZIndex = 60
	scrim.Parent = gui
	backdrop = scrim
	scrim.MouseButton1Click:Connect(function()
		SettingsController.Close()
	end)

	local card = Instance.new("TextButton")
	card.Name = "SettingsCard"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(374, 332)
	card.BackgroundColor3 = C_OBS_DEEP
	card.BorderSizePixel = 0
	card.Text = ""
	card.AutoButtonColor = false
	card.ClipsDescendants = true
	card.ZIndex = 62
	card.Parent = scrim
	makeCorner(card, 12)
	makeStroke(card, C_GOLD, 1.6, 0.12)
	cardFrame = card

	local cScale = Instance.new("UIScale")
	cScale.Scale = 1
	cScale.Parent = card
	cardScale = cScale

	local header = Instance.new("Frame")
	header.Size = UDim2.new(1, 0, 0, 48)
	header.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
	header.BorderSizePixel = 0
	header.Parent = card

	local hTitle = Instance.new("TextLabel")
	hTitle.Position = UDim2.fromOffset(16, 8)
	hTitle.Size = UDim2.new(1, -68, 0, 18)
	hTitle.BackgroundTransparency = 1
	hTitle.Font = FONT_TITLE
	hTitle.TextXAlignment = Enum.TextXAlignment.Left
	hTitle.Text = "GAME SETTINGS"
	hTitle.TextSize = 15
	hTitle.TextColor3 = C_GOLD_HI
	hTitle.Parent = header

	local hSub = Instance.new("TextLabel")
	hSub.Position = UDim2.fromOffset(16, 27)
	hSub.Size = UDim2.new(1, -68, 0, 14)
	hSub.BackgroundTransparency = 1
	hSub.Font = FONT_BODY
	hSub.TextXAlignment = Enum.TextXAlignment.Left
	hSub.Text = "AUDIO • MOVEMENT • PERFORMANCE"
	hSub.TextSize = 9
	hSub.TextColor3 = C_ASH
	hSub.Parent = header

	local closeBtn = Instance.new("TextButton")
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -12, 0.5, 0)
	closeBtn.Size = UDim2.fromOffset(28, 28)
	closeBtn.BackgroundColor3 = C_RED
	closeBtn.Font = FONT_TITLE
	closeBtn.Text = "X"
	closeBtn.TextSize = 13
	closeBtn.TextColor3 = Color3.new(1, 1, 1)
	closeBtn.AutoButtonColor = false
	closeBtn.Parent = header
	makeCorner(closeBtn, 6)
	closeBtn.MouseButton1Click:Connect(function()
		AudioController.PlayClick()
		SettingsController.Close()
	end)

	local body = Instance.new("Frame")
	body.Position = UDim2.fromOffset(14, 58)
	body.Size = UDim2.new(1, -28, 1, -70)
	body.BackgroundTransparency = 1
	body.Parent = card

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 8)
	layout.Parent = body

	local function addSettingRow(order: number, title: string, desc: string, onClick: () -> ()): TextButton
		local row = Instance.new("Frame")
		row.LayoutOrder = order
		row.Size = UDim2.new(1, 0, 0, 58)
		row.BackgroundColor3 = C_INNER
		row.BorderSizePixel = 0
		row.Parent = body
		makeCorner(row, 8)
		makeStroke(row, C_BORDER, 1, 0.3)

		local tLbl = Instance.new("TextLabel")
		tLbl.Position = UDim2.fromOffset(12, 9)
		tLbl.Size = UDim2.new(1, -126, 0, 18)
		tLbl.BackgroundTransparency = 1
		tLbl.Font = FONT_TITLE
		tLbl.TextXAlignment = Enum.TextXAlignment.Left
		tLbl.Text = title
		tLbl.TextSize = 12
		tLbl.TextColor3 = C_BONE
		tLbl.Parent = row

		local dLbl = Instance.new("TextLabel")
		dLbl.Position = UDim2.fromOffset(12, 28)
		dLbl.Size = UDim2.new(1, -126, 0, 22)
		dLbl.BackgroundTransparency = 1
		dLbl.Font = FONT_REG
		dLbl.TextWrapped = true
		dLbl.TextXAlignment = Enum.TextXAlignment.Left
		dLbl.Text = desc
		dLbl.TextSize = 9
		dLbl.TextColor3 = C_ASH
		dLbl.Parent = row

		local toggle = Instance.new("TextButton")
		toggle.AnchorPoint = Vector2.new(1, 0.5)
		toggle.Position = UDim2.new(1, -10, 0.5, 0)
		toggle.Size = UDim2.fromOffset(96, 32)
		toggle.BackgroundColor3 = C_OBS_DEEP
		toggle.Font = FONT_TITLE
		toggle.Text = "OFF"
		toggle.TextSize = 11
		toggle.TextColor3 = C_BONE
		toggle.AutoButtonColor = false
		toggle.Parent = row
		makeCorner(toggle, 7)
		makeStroke(toggle, C_BORDER, 1.1, 0.2)

		toggle.MouseButton1Click:Connect(function()
			onClick()
			AudioController.PlayClick()
			refreshToggleVisuals()
		end)
		return toggle
	end

	volBtnRef = addSettingRow(1, "SFX VOLUME", "Control firearms, cooking, cash & movement audio.", function()
		volumeIdx = (volumeIdx % #VOLUME_STEPS) + 1
		AudioController.SetMasterVolume(VOLUME_STEPS[volumeIdx].Scale)
	end)

	sprintBtnRef = addSettingRow(2, "AUTO-SPRINT", "Automatically sprint when moving (tap [Ctrl] to Slide!).", function()
		autoSprintOn = not autoSprintOn
		MovementController.SetAutoSprint(autoSprintOn)
	end)

	gfxBtnRef = addSettingRow(3, "FPS BOOST (LOW GFX)", "Disables heavy shadows & post-FX for smooth 60 FPS.", function()
		applyLowGraphics(not lowGfxOn)
	end)

	fpBtnRef = addSettingRow(4, "COMBAT ARENA VIEW", "Auto First-Person viewmodel when armed (hotkey [0]).", function()
		CombatViewmodelController.ToggleFirstPerson()
	end)

	local function bindResize(): ()
		local cam = Workspace.CurrentCamera
		if cam then
			cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveLayout)
		end
	end
	bindResize()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindResize)
	local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
	if pg then
		pg:GetAttributeChangedSignal("FoodEmpireHUDScale"):Connect(updateResponsiveLayout)
	end

	refreshToggleVisuals()
	updateResponsiveLayout()
end

return SettingsController
