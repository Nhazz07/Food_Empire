--!strict

-- MobileControlsController:
-- Auto-detected Ergonomic Noir-Gold Touch Controls for Mobile & Tablet players!
-- Only renders on touch-capable devices (zero clutter on desktop mouse+keyboard).
-- Drives the exact same Combat Arena Fire/Slash, ADS/Scope, Reload, Slide/Crouch,
-- 8-Way Dash, Sprint Lock, and 1P/3P Viewmodel codepaths as PC controls.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local AudioController = require("./AudioController")
local CombatViewmodelController = require("./CombatViewmodelController")
local MovementController = require("./MovementController")
local WeaponController = require("./WeaponController")

local MobileControlsController = {}

local C_OBS = Color3.fromRGB(14, 17, 24)
local C_GOLD = Color3.fromRGB(238, 194, 88)
local C_CRIMSON = Color3.fromRGB(196, 36, 48)
local C_CYAN = Color3.fromRGB(58, 196, 236)
local C_GREEN = Color3.fromRGB(48, 198, 116)
local C_BONE = Color3.fromRGB(246, 244, 238)

local initialized = false
local touchGui: ScreenGui? = nil
local rootFrame: Frame? = nil
local fireBtn: TextButton? = nil
local fireStroke: UIStroke? = nil
local adsBtn: TextButton? = nil
local adsStroke: UIStroke? = nil
local reloadBtn: TextButton? = nil
local slideBtn: TextButton? = nil
local dashBtn: TextButton? = nil
local sprintBtn: TextButton? = nil
local sprintStroke: UIStroke? = nil
local viewBtn: TextButton? = nil

local function makeTouchBtn(
	parent: Instance,
	name: string,
	text: string,
	pos: UDim2,
	size: UDim2,
	bgCol: Color3,
	strokeCol: Color3,
	cornerScale: number,
	textSize: number
): (TextButton, UIStroke)
	local b = Instance.new("TextButton")
	b.Name = name
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Position = pos
	b.Size = size
	b.BackgroundColor3 = bgCol
	b.BackgroundTransparency = 0.22
	b.Font = Enum.Font.GothamBlack
	b.Text = text
	b.TextSize = textSize
	b.TextColor3 = C_BONE
	b.AutoButtonColor = false
	b.ZIndex = 36
	b.Parent = parent

	local c = Instance.new("UICorner")
	c.CornerRadius = if cornerScale >= 0.5 then UDim.new(0.5, 0) else UDim.new(0, cornerScale)
	c.Parent = b

	local s = Instance.new("UIStroke")
	s.Color = strokeCol
	s.Thickness = 1.8
	s.Transparency = 0.12
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = b

	return b, s
end

local function getHeldToolKind(): (Tool?, string?, boolean)
	local char = Players.LocalPlayer.Character
	if not char then
		return nil, nil, false
	end
	local tool = char:FindFirstChildOfClass("Tool")
	if not tool then
		return nil, nil, false
	end
	local wid = tool:GetAttribute("WeaponId")
	if typeof(wid) == "string" then
		local isMelee = (wid == "MafiaKnife" or wid == "SamuraiKatana")
		return tool, wid, isMelee
	end
	if string.find(string.lower(tool.Name), "spatula") then
		return tool, "GoldenSpatula", true
	end
	return nil, nil, false
end

function MobileControlsController.Init(): ()
	if initialized then
		return
	end
	initialized = true

	-- Strictly only build touch controls on touch-capable devices!
	if not UserInputService.TouchEnabled then
		return
	end

	local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
	local existing = pg:FindFirstChild("FoodEmpireMobileControlsGui")
	if existing then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "FoodEmpireMobileControlsGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 42
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = pg
	touchGui = gui

	local holder = Instance.new("Frame")
	holder.Name = "TouchControlsRoot"
	holder.Size = UDim2.fromScale(1, 1)
	holder.BackgroundTransparency = 1
	holder.Parent = gui
	rootFrame = holder

	-- Right-Hand Ergonomic Combat Arena Thumb Arc (clears both bottom hotbar & jump button!)
	local fBtn, fSt = makeTouchBtn(
		holder,
		"TouchFireBtn",
		"FIRE",
		UDim2.new(1, -138, 1, -158),
		UDim2.fromOffset(74, 74),
		C_CRIMSON,
		C_GOLD,
		0.5,
		14
	)
	fireBtn = fBtn
	fireStroke = fSt

	local aBtn, aSt = makeTouchBtn(
		holder,
		"TouchAdsBtn",
		"AIM",
		UDim2.new(1, -214, 1, -172),
		UDim2.fromOffset(54, 54),
		C_OBS,
		C_GOLD,
		0.5,
		11
	)
	adsBtn = aBtn
	adsStroke = aSt

	local rBtn = makeTouchBtn(
		holder,
		"TouchReloadBtn",
		"RLD",
		UDim2.new(1, -196, 1, -234),
		UDim2.fromOffset(48, 48),
		C_OBS,
		C_CYAN,
		0.5,
		10
	)
	reloadBtn = rBtn

	local slBtn = makeTouchBtn(
		holder,
		"TouchSlideBtn",
		"SLIDE",
		UDim2.new(1, -128, 1, -242),
		UDim2.fromOffset(52, 52),
		C_OBS,
		C_GOLD,
		0.5,
		10
	)
	slideBtn = slBtn

	local dBtn = makeTouchBtn(
		holder,
		"TouchDashBtn",
		"DASH",
		UDim2.new(1, -64, 1, -228),
		UDim2.fromOffset(52, 52),
		C_OBS,
		C_CYAN,
		0.5,
		10
	)
	dashBtn = dBtn

	local vBtn = makeTouchBtn(
		holder,
		"TouchViewBtn",
		"1P",
		UDim2.new(1, -64, 1, -284),
		UDim2.fromOffset(46, 30),
		C_OBS,
		C_GOLD,
		8,
		10
	)
	viewBtn = vBtn

	-- Left-Hand Sprint-Lock Pill (sits comfortably above the mobile thumbstick)
	local spBtn, spSt = makeTouchBtn(
		holder,
		"TouchSprintBtn",
		"SPRINT",
		UDim2.new(0, 62, 1, -246),
		UDim2.fromOffset(66, 36),
		C_OBS,
		C_GOLD,
		9,
		10
	)
	sprintBtn = spBtn
	sprintStroke = spSt

	-- Wire Touch Interactions
	fBtn.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			local tool, wid = getHeldToolKind()
			if wid == "GoldenSpatula" and tool then
				tool:Activate()
			elseif wid ~= nil then
				WeaponController.SetTouchFireHeld(true)
			end
			fBtn.BackgroundTransparency = 0.05
		end
	end)
	fBtn.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			WeaponController.SetTouchFireHeld(false)
			fBtn.BackgroundTransparency = 0.22
		end
	end)

	aBtn.MouseButton1Click:Connect(function()
		AudioController.PlayClick()
		WeaponController.ToggleTouchADS()
	end)

	rBtn.MouseButton1Click:Connect(function()
		WeaponController.TriggerReload()
	end)

	slBtn.MouseButton1Click:Connect(function()
		MovementController.TriggerSlideOrCrouch()
	end)

	dBtn.MouseButton1Click:Connect(function()
		MovementController.TriggerDash()
	end)

	spBtn.MouseButton1Click:Connect(function()
		AudioController.PlayClick()
		MovementController.ToggleTouchSprint()
	end)

	vBtn.MouseButton1Click:Connect(function()
		AudioController.PlayClick()
		CombatViewmodelController.ToggleFirstPerson()
	end)

	-- Dynamic Visibility & State Sync (hides cleanly in menus, vehicles, or sniper scope!)
	RunService.Heartbeat:Connect(function()
		if not rootFrame then
			return
		end
		local lp = Players.LocalPlayer
		local char = lp.Character
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		local isDead = not hum or hum.Health <= 0
		local isVehicle = (hum ~= nil and hum.Sit)
			or (char ~= nil and char:GetAttribute("RidingMotorbike") == true)
			or lp:GetAttribute("OnScooter") == true
		local hideAll = isDead
			or isVehicle
			or WeaponController.IsScoped()
			or CombatViewmodelController.IsMenuOpen()

		rootFrame.Visible = not hideAll
		if hideAll then
			WeaponController.SetTouchFireHeld(false)
			return
		end

		local tool, wid, isMelee = getHeldToolKind()
		local hasTool = (tool ~= nil and wid ~= nil)
		local isFirearm = hasTool and not isMelee

		if fireBtn then
			fireBtn.Visible = hasTool
			fireBtn.Text = if isMelee then "SLASH" else "FIRE"
			fireBtn.BackgroundColor3 = if isMelee then Color3.fromRGB(168, 122, 32) else C_CRIMSON
		end
		if adsBtn and adsStroke then
			adsBtn.Visible = isFirearm
			local aiming = WeaponController.IsAimingADS()
			local isScope = (wid == "ShadowSniper" or wid == "PhantomAssassinRifle")
			adsBtn.Text = if isScope then "SCOPE" else "AIM"
			adsBtn.BackgroundColor3 = if aiming then Color3.fromRGB(48, 38, 16) else C_OBS
			adsStroke.Color = if aiming then C_GREEN else C_GOLD
		end
		if reloadBtn then
			reloadBtn.Visible = isFirearm
		end
		if viewBtn then
			viewBtn.Visible = hasTool
			viewBtn.Text = if CombatViewmodelController.IsFirstPersonEnabled() then "1P" else "3P"
		end
		if sprintBtn and sprintStroke then
			local spr = MovementController.IsSprinting()
			sprintBtn.Text = if spr then "SPRINT ON" else "SPRINT"
			sprintBtn.BackgroundColor3 = if spr then Color3.fromRGB(18, 48, 34) else C_OBS
			sprintStroke.Color = if spr then C_GREEN else C_GOLD
		end
	end)
end

return MobileControlsController
