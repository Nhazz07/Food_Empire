--!strict

-- CombatViewmodelController:
-- Authentic Roblox "Combat Arena" First-Person Weapon, Knife, Samurai Katana & Spatula Viewmodel System!
-- Features:
--   * Automatically enters crisp First-Person Combat View when holding ANY Firearm, Stiletto Mafia Knife,
--     Samurai Katana, or Golden Spatula (toggleable anytime via [0] or Settings -> COMBAT ARENA 1P!).
--   * Sleek procedural R15 Combat Arms matching the player's avatar skin & shirt sleeve + obsidian fingerless
--     tactical gloves + 24K Syndicate gold wrist cuffs, anchored cleanly to both weapon grip points!
--   * Exact cloned weapon geometry scaled cleanly for FPS view (zero near-plane clipping, zero jitter!).
--   * Distinct per-class Combat Arena animations:
--       - Equip Draws: Knife tactical flick-spin, Katana Iaido unsheathe sweep, Firearm tactical rack-lift, Spatula flip!
--       - Center-screen Iron-Sight / Red-Dot ADS alignment on [RMB]!
--       - 40-degree Combat Arena / COD Tactical Sprint Cant + Figure-8 momentum bob!
--       - -16-degree Tactical Knee-Slide Cant + Strafe Roll + Mouse-Look Spring Inertia!
--       - Multi-Axis Recoil Kickback + Viewmodel Muzzle Flash + Animated Reload Dip!
--       - 3-Hit Knife & Samurai Katana Diagonal FP Slash Combos with glowing neon blade slash trails!
--   * Smart Auto-Release: Instantly unlocks mouse & restores Third-Person whenever unarmed, opening ANY menu
--     (Kitchen, Storage, Empire, Market, Black Market, Store, Family, Scoreboard, Settings, Spin, Base Select),
--     entering Sniper Scope, chatting, or riding any vehicle!

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local AudioController = require("./AudioController")

local CombatViewmodelController = {}

type ViewProfile = {
	Class: "Pistol" | "SMG" | "Rifle" | "Shotgun" | "Sniper" | "Knife" | "Katana" | "Spatula",
	Scale: number,
	IdlePos: Vector3,
	IdleRotDeg: Vector3,
	AdsPos: Vector3,
	AdsRotDeg: Vector3,
	SprintPos: Vector3,
	SprintRotDeg: Vector3,
	RightHandLocal: Vector3,
	LeftHandLocal: Vector3?, -- nil for one-hand weapons (uses CQC off-hand guard in camera space)
	LeftGuardCamPos: Vector3?,
	HasADS: boolean,
	IsMelee: boolean,
}

local VIEW_PROFILES: { [string]: ViewProfile } = {
	StreetPistol = {
		Class = "Pistol",
		Scale = 0.68,
		IdlePos = Vector3.new(0.76, -0.70, -1.72),
		IdleRotDeg = Vector3.new(1.5, -3.5, 2.0),
		AdsPos = Vector3.new(0.0, -0.554, -1.52),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.32, -0.92, -1.46),
		SprintRotDeg = Vector3.new(26, 22, -18),
		RightHandLocal = Vector3.new(0.0, -0.02, 0.09),
		LeftHandLocal = Vector3.new(-0.04, -0.07, -0.03),
		HasADS = true,
		IsMelee = false,
	},
	SilencedDeagle = {
		Class = "Pistol",
		Scale = 0.65,
		IdlePos = Vector3.new(0.76, -0.72, -1.76),
		IdleRotDeg = Vector3.new(1.5, -3.5, 2.0),
		AdsPos = Vector3.new(0.0, -0.569, -1.54),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.30, -0.94, -1.50),
		SprintRotDeg = Vector3.new(28, 22, -18),
		RightHandLocal = Vector3.new(0.0, -0.02, 0.09),
		LeftHandLocal = Vector3.new(-0.04, -0.07, -0.03),
		HasADS = true,
		IsMelee = false,
	},
	GoldenEmperorPistol = {
		Class = "Pistol",
		Scale = 0.66,
		IdlePos = Vector3.new(0.76, -0.71, -1.74),
		IdleRotDeg = Vector3.new(1.5, -3.5, 2.0),
		AdsPos = Vector3.new(0.0, -0.538, -1.52),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.30, -0.93, -1.48),
		SprintRotDeg = Vector3.new(26, 22, -18),
		RightHandLocal = Vector3.new(0.0, -0.02, 0.09),
		LeftHandLocal = Vector3.new(-0.04, -0.07, -0.03),
		HasADS = true,
		IsMelee = false,
	},
	TacticalSMG = {
		Class = "SMG",
		Scale = 0.62,
		IdlePos = Vector3.new(0.78, -0.78, -1.62),
		IdleRotDeg = Vector3.new(1.0, -3.5, 2.5),
		AdsPos = Vector3.new(0.0, -0.574, -1.18),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.24, -0.94, -1.40),
		SprintRotDeg = Vector3.new(-10, 38, 16),
		RightHandLocal = Vector3.new(0.0, -0.06, 0.08),
		LeftHandLocal = Vector3.new(0.0, 0.06, -1.44),
		HasADS = true,
		IsMelee = false,
	},
	SyndicateTommyDrum = {
		Class = "SMG",
		Scale = 0.60,
		IdlePos = Vector3.new(0.80, -0.78, -1.64),
		IdleRotDeg = Vector3.new(1.0, -3.5, 2.5),
		AdsPos = Vector3.new(0.0, -0.483, -1.24),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.22, -0.94, -1.42),
		SprintRotDeg = Vector3.new(-12, 40, 18),
		RightHandLocal = Vector3.new(0.0, -0.06, 0.08),
		LeftHandLocal = Vector3.new(0.0, 0.08, -1.62),
		HasADS = true,
		IsMelee = false,
	},
	SyndicateCarbine = {
		Class = "Rifle",
		Scale = 0.60,
		IdlePos = Vector3.new(0.82, -0.80, -1.62),
		IdleRotDeg = Vector3.new(1.0, -3.5, 2.5),
		AdsPos = Vector3.new(0.0, -0.561, -1.18),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.20, -0.96, -1.38),
		SprintRotDeg = Vector3.new(-12, 42, 18),
		RightHandLocal = Vector3.new(0.0, -0.06, 0.08),
		LeftHandLocal = Vector3.new(0.0, 0.18, -1.72),
		HasADS = true,
		IsMelee = false,
	},
	CrimsonDragonAR = {
		Class = "Rifle",
		Scale = 0.60,
		IdlePos = Vector3.new(0.82, -0.82, -1.62),
		IdleRotDeg = Vector3.new(1.0, -3.5, 2.5),
		AdsPos = Vector3.new(0.0, -0.561, -1.18),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.20, -0.96, -1.38),
		SprintRotDeg = Vector3.new(-12, 42, 18),
		RightHandLocal = Vector3.new(0.0, -0.06, 0.08),
		LeftHandLocal = Vector3.new(0.0, 0.24, -1.78),
		HasADS = true,
		IsMelee = false,
	},
	PepperShotgun = {
		Class = "Shotgun",
		Scale = 0.60,
		IdlePos = Vector3.new(0.84, -0.78, -1.62),
		IdleRotDeg = Vector3.new(1.5, -3.5, 2.5),
		AdsPos = Vector3.new(0.0, -0.459, -1.28),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.22, -0.94, -1.40),
		SprintRotDeg = Vector3.new(-14, 42, 18),
		RightHandLocal = Vector3.new(0.0, 0.24, 0.28),
		LeftHandLocal = Vector3.new(0.0, 0.26, -1.78),
		HasADS = true,
		IsMelee = false,
	},
	AutoCombatShotgun = {
		Class = "Shotgun",
		Scale = 0.60,
		IdlePos = Vector3.new(0.84, -0.80, -1.62),
		IdleRotDeg = Vector3.new(1.5, -3.5, 2.5),
		AdsPos = Vector3.new(0.0, -0.555, -1.20),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.22, -0.95, -1.40),
		SprintRotDeg = Vector3.new(-14, 42, 18),
		RightHandLocal = Vector3.new(0.0, -0.04, 0.10),
		LeftHandLocal = Vector3.new(0.0, 0.26, -1.78),
		HasADS = true,
		IsMelee = false,
	},
	ShadowSniper = {
		Class = "Sniper",
		Scale = 0.56,
		IdlePos = Vector3.new(0.84, -0.80, -1.58),
		IdleRotDeg = Vector3.new(1.0, -3.5, 2.5),
		AdsPos = Vector3.new(0.0, -0.58, -1.38),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.20, -0.94, -1.36),
		SprintRotDeg = Vector3.new(-14, 44, 18),
		RightHandLocal = Vector3.new(0.0, -0.06, 0.08),
		LeftHandLocal = Vector3.new(0.0, 0.30, -1.68),
		HasADS = false, -- uses full-screen sniper scope!
		IsMelee = false,
	},
	PhantomAssassinRifle = {
		Class = "Sniper",
		Scale = 0.56,
		IdlePos = Vector3.new(0.84, -0.80, -1.58),
		IdleRotDeg = Vector3.new(1.0, -3.5, 2.5),
		AdsPos = Vector3.new(0.0, -0.58, -1.38),
		AdsRotDeg = Vector3.new(0, 0, 0),
		SprintPos = Vector3.new(0.20, -0.94, -1.36),
		SprintRotDeg = Vector3.new(-14, 44, 18),
		RightHandLocal = Vector3.new(0.0, -0.06, 0.08),
		LeftHandLocal = Vector3.new(0.0, 0.30, -1.68),
		HasADS = false,
		IsMelee = false,
	},
	MafiaKnife = {
		Class = "Knife",
		Scale = 0.70,
		-- Classic Combat Arena / CS2 tactical forward stiletto ready hold (unobstructed center reticle!)
		IdlePos = Vector3.new(1.02, -0.78, -1.64),
		IdleRotDeg = Vector3.new(-40, 14, 14),
		AdsPos = Vector3.new(1.02, -0.78, -1.64),
		AdsRotDeg = Vector3.new(-40, 14, 14),
		SprintPos = Vector3.new(1.04, -0.86, -1.48),
		SprintRotDeg = Vector3.new(-26, 26, 26),
		RightHandLocal = Vector3.new(0.0, -0.06, 0.04),
		LeftHandLocal = nil,
		LeftGuardCamPos = Vector3.new(-0.98, -0.84, -1.36),
		HasADS = false,
		IsMelee = true,
	},
	SamuraiKatana = {
		Class = "Katana",
		Scale = 0.48,
		-- Iconic Combat Arena / Cyber-Samurai diagonal blade guard framing the right side cleanly (zero crosshair block!)
		IdlePos = Vector3.new(1.08, -0.86, -1.58),
		IdleRotDeg = Vector3.new(-32, 16, 18),
		AdsPos = Vector3.new(1.08, -0.86, -1.58),
		AdsRotDeg = Vector3.new(-32, 16, 18),
		SprintPos = Vector3.new(1.12, -0.96, -1.42),
		SprintRotDeg = Vector3.new(-18, 32, 34),
		RightHandLocal = Vector3.new(0.0, 0.24, 0.0),
		LeftHandLocal = Vector3.new(0.0, -0.44, 0.0),
		HasADS = false,
		IsMelee = true,
	},
	GoldenSpatula = {
		Class = "Spatula",
		Scale = 0.34,
		-- Sleek, unobstructed Combat Arena lower-right melee framing!
		IdlePos = Vector3.new(1.20, -1.04, -1.78),
		IdleRotDeg = Vector3.new(-24, 20, 16),
		AdsPos = Vector3.new(1.20, -1.04, -1.78),
		AdsRotDeg = Vector3.new(-24, 20, 16),
		SprintPos = Vector3.new(1.26, -1.16, -1.56),
		SprintRotDeg = Vector3.new(-14, 30, 24),
		RightHandLocal = Vector3.new(0.0, -0.58, 0.0),
		LeftHandLocal = nil,
		LeftGuardCamPos = Vector3.new(-1.04, -0.96, -1.42),
		HasADS = false,
		IsMelee = true,
	},
}

local DEFAULT_PROFILE = VIEW_PROFILES.StreetPistol

type ClonedPartRecord = {
	Part: BasePart,
	RelCF: CFrame, -- relative to scaled Handle CFrame
	HideInADS: boolean,
	IsPumpPart: boolean,
	IsMagPart: boolean,
}

type HandGripStyle = "RightFirearm" | "LeftPistolSupport" | "LeftLongGunCClamp" | "RightMelee" | "LeftMelee" | "LeftGuard" | "LeftOpenInteract"

type ArmParts = {
	SideSign: number, -- +1 right, -1 left
	IsAvatarR15: boolean,
	Upper: BasePart,
	ElbowJoint: Part,
	Lower: BasePart,
	Hand: BasePart,
	-- Optional rolled suit cuff shown only when avatar has no Shirt equipped
	RolledCuff: Part?,
	ShirtLiner: Part?,
	-- Sleek fingerless tactical glove accent wrapping the player's real Roblox hand
	WristBand: Part,
	WristBuckle: Part,
	GloveWrap: Part,
	KnucklePlate: Part,
	KnuckleTrim: Part,
	Thumb: Part,
	IndexFinger: Part,
	-- Left wrist luxury 24K Gold Syndicate Chronograph (nil on right arm)
	WatchStrap: Part?,
	WatchCase: Part?,
	WatchDial: Part?,
	WatchHandA: Part?,
	WatchHandB: Part?,
	WatchCrown: Part?,
}

local initialized = false
local fpUserEnabled = true -- Default ON: automatic Combat Arena 1st-Person whenever holding a weapon/knife/katana/spatula!
local is1PActive = false

local vmModel: Model? = nil
local rightArm: ArmParts? = nil
local leftArm: ArmParts? = nil
local clonedToolParts: { ClonedPartRecord } = {}
local vmMuzzlePart: BasePart? = nil
local vmSuppressorPart: BasePart? = nil
local vmScale = 1.0
local vmEjectionPart: BasePart? = nil
local vmSlashTrail: Trail? = nil
local currentToolRef: Tool? = nil
local currentWid: string? = nil
local spatulaActivatedConn: RBXScriptConnection? = nil
local hiddenWorldTool: Tool? = nil

-- Smooth procedural animation state
local equipStartAt = -10.0
local adsBlend = 0.0
local sprintBlend = 0.0
local slideBlend = 0.0
local crouchBlend = 0.0
local bobDist = 0.0
local breathTime = 0.0

-- Mouse-look inertia spring
local swayX = 0.0
local swayY = 0.0

-- Multi-axis firing recoil spring
local recZ = 0.0
local recPitch = 0.0
local recYaw = 0.0
local recRoll = 0.0
local recVelZ = 0.0
local recVelPitch = 0.0
local muzzleFlashUntil = -10.0
local muzzleFlashLight: PointLight? = nil
local muzzleFlashPart: Part? = nil

-- Reload, pump, inspect & melee slash timers
local reloadStartAt = -10.0
local reloadDuration = 1.4
local reloadStyle: "Magazine" | "ShellByShell" = "Magazine"
local shellInsertPulseAt = -10.0
local pumpStartAt = -10.0
local PUMP_DURATION = 0.30
local inspectStartAt = -10.0
local INSPECT_DURATION = 2.45
local triggerDisciplineBlend = 0.0
local triggerSqueeze = 0.0
local slashStartAt = -10.0
local slashDuration = 0.34
local slashComboStep = 1
local spatulaSwingStep = 1

-- Saved camera restore settings
local savedCameraMode: Enum.CameraMode = Enum.CameraMode.Classic

local function smoothstep(t: number): number
	local c = math.clamp(t, 0, 1)
	return c * c * (3 - 2 * c)
end

local function isAnyMenuModalOpen(): boolean
	if UserInputService:GetFocusedTextBox() ~= nil then
		return true
	end
	local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
	if not pg then
		return false
	end

	local empireGui = pg:FindFirstChild("EmpireMenuGui")
	if empireGui then
		local modal = empireGui:FindFirstChild("EmpireMenuModal")
		if modal and modal:IsA("GuiObject") and modal.Visible then
			return true
		end
	end

	local famGui = pg:FindFirstChild("FoodEmpireFamilyGui")
	if famGui then
		local bd = famGui:FindFirstChild("SyndicateFamilyBackdrop")
		if bd and bd:IsA("GuiObject") and bd.Visible then
			return true
		end
	end

	local sbGui = pg:FindFirstChild("FoodEmpireScoreboardGui")
	if sbGui then
		local ov = sbGui:FindFirstChild("CoopScoreboardOverlay")
		if ov and ov:IsA("GuiObject") and ov.Visible then
			return true
		end
	end

	local setGui = pg:FindFirstChild("FoodEmpireSettingsGui")
	if setGui then
		local bd = setGui:FindFirstChild("SettingsBackdrop")
		if bd and bd:IsA("GuiObject") and bd.Visible then
			return true
		end
	end

	local retGui = pg:FindFirstChild("FoodEmpireRetentionGui")
	if retGui then
		local bd = retGui:FindFirstChild("RetentionBackdrop")
		if bd and bd:IsA("GuiObject") and bd.Visible then
			return true
		end
	end

	local taskGui = pg:FindFirstChild("FoodEmpireTasksGui")
	if taskGui then
		local bd = taskGui:FindFirstChild("TaskBoardBackdrop")
		if bd and bd:IsA("GuiObject") and bd.Visible then
			return true
		end
	end

	for _, gui in ipairs(pg:GetChildren()) do
		if gui:IsA("ScreenGui") and gui.Enabled then
			local spinModal = gui:FindFirstChild("CentralMarketSpinModal")
			if spinModal and spinModal:IsA("GuiObject") and spinModal.Visible then
				return true
			end
			local baseOv = gui:FindFirstChild("BaseSelectOverlay")
			if baseOv and baseOv:IsA("GuiObject") and baseOv.Visible then
				return true
			end
			local cinOv = gui:FindFirstChild("CinematicRevealBackdrop")
			if cinOv and cinOv:IsA("GuiObject") and cinOv.Visible then
				return true
			end
		end
	end

	return false
end

local function getEquippedCombatTool(): (Tool?, string?)
	local char = Players.LocalPlayer.Character
	if not char then
		return nil, nil
	end
	local tool = char:FindFirstChildOfClass("Tool")
	if not tool then
		return nil, nil
	end
	local wid = tool:GetAttribute("WeaponId")
	if typeof(wid) == "string" then
		return tool, wid
	end
	if string.find(string.lower(tool.Name), "spatula") then
		return tool, "GoldenSpatula"
	end
	return nil, nil
end

local function setWorldToolHidden(tool: Tool?, hidden: boolean): ()
	if not tool or not tool.Parent then
		return
	end
	local mod = if hidden then 1 else 0
	for _, desc in ipairs(tool:GetDescendants()) do
		if desc:IsA("BasePart") or desc:IsA("Decal") or desc:IsA("Texture") then
			desc.LocalTransparencyModifier = mod
		elseif desc:IsA("Trail") then
			if hidden then
				desc.Enabled = false
			end
		end
	end
end

local function destroyViewmodel(): ()
	if vmModel and vmModel.Parent then
		vmModel:Destroy()
	end
	vmModel = nil
	rightArm = nil
	leftArm = nil
	vmMuzzlePart = nil
	vmSuppressorPart = nil
	vmScale = 1.0
	vmEjectionPart = nil
	vmSlashTrail = nil
	muzzleFlashLight = nil
	muzzleFlashPart = nil
	table.clear(clonedToolParts)
end

local function getAvatarArmColors(char: Model?, side: string): (Color3, Color3, Color3)
	local skinCol = Color3.fromRGB(232, 186, 146)
	local sleeveCol = Color3.fromRGB(38, 44, 58)
	local lowerCol = skinCol
	if char then
		local handPart = char:FindFirstChild(side .. "Hand")
			or char:FindFirstChild(side .. " Arm")
			or char:FindFirstChild("Head")
		if handPart and handPart:IsA("BasePart") then
			skinCol = handPart.Color
			lowerCol = handPart.Color
		end
		local lowerPart = char:FindFirstChild(side .. "LowerArm")
		if lowerPart and lowerPart:IsA("BasePart") then
			lowerCol = lowerPart.Color
		end
		local upperPart = char:FindFirstChild(side .. "UpperArm") or char:FindFirstChild(side .. " Arm")
		if upperPart and upperPart:IsA("BasePart") then
			sleeveCol = upperPart.Color
		end
	end
	return skinCol, lowerCol, sleeveCol
end

local function makeArmPart(parent: Instance, name: string, size: Vector3, col: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.Color = col
	p.Material = mat
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function cloneAvatarLimbPart(src: BasePart, parent: Instance): BasePart
	local cl = src:Clone()
	for _, ch in ipairs(cl:GetDescendants()) do
		if ch:IsA("Motor6D")
			or ch:IsA("JointInstance")
			or ch:IsA("Attachment")
			or ch:IsA("WrapTarget")
			or ch:IsA("WrapLayer")
			or ch:IsA("BaseScript")
			or ch:IsA("SurfaceGui")
			or ch:IsA("BillboardGui")
			or ch:IsA("ParticleEmitter")
			or ch:IsA("Light")
		then
			ch:Destroy()
		end
	end
	cl.Anchored = true
	cl.CanCollide = false
	cl.CanQuery = false
	cl.CanTouch = false
	cl.CastShadow = false
	cl.Massless = true
	cl.Transparency = 0
	cl.LocalTransparencyModifier = 0
	cl.Parent = parent
	return cl
end

-- Attach player's real Roblox Shirt + BodyColors + dormant display Humanoid so R15 avatar arms/hands match 1:1!
local function setupAvatarDisplayHumanoid(mdl: Model, char: Model?): (boolean, boolean)
	if not char then
		return false, false
	end
	local hasR15Arms = char:FindFirstChild("RightUpperArm") ~= nil
		and char:FindFirstChild("RightLowerArm") ~= nil
		and char:FindFirstChild("RightHand") ~= nil
		and char:FindFirstChild("LeftUpperArm") ~= nil
		and char:FindFirstChild("LeftLowerArm") ~= nil
		and char:FindFirstChild("LeftHand") ~= nil
	if not hasR15Arms then
		return false, false
	end

	local hasShirt = false
	local hum = Instance.new("Humanoid")
	hum.Name = "ViewmodelDisplayHumanoid"
	hum.RigType = Enum.HumanoidRigType.R15
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.EvaluateStateMachine = false
	hum.RequiresNeck = false
	hum.AutoRotate = false
	hum.Parent = mdl

	local bc = char:FindFirstChildOfClass("BodyColors")
	if bc then
		bc:Clone().Parent = mdl
	end
	local shirt = char:FindFirstChildOfClass("Shirt")
	if shirt and shirt.ShirtTemplate ~= "" then
		local sc = shirt:Clone()
		sc.Parent = mdl
		hasShirt = true
		-- Ensure R15 Shirt texture composites immediately after all R15 arm parts are parented
		task.defer(function()
			if sc.Parent == mdl then
				sc.Parent = nil
				sc.Parent = mdl
			end
		end)
	end
	return true, hasShirt
end

-- Player-Matched Roblox 1P Arm + Real Avatar Hand + Sleek Fingerless Syndicate Glove Wrap & Left Gold Watch!
local function createTacticalArm(parent: Instance, side: string, char: Model?, useAvatarR15: boolean, hasShirt: boolean): ArmParts
	local isLeft = (side == "Left")
	local sideSign = if isLeft then -1 else 1
	local skinCol, lowerCol, sleeveCol = getAvatarArmColors(char, side)
	local gloveLeather = Color3.fromRGB(44, 48, 60)
	local knuckleSteel = Color3.fromRGB(76, 84, 102)
	local goldTrim = Color3.fromRGB(238, 196, 92)
	local goldBright = Color3.fromRGB(255, 222, 120)

	local upperPart: BasePart
	local lowerPart: BasePart
	local handPart: BasePart
	if useAvatarR15 and char then
		local srcUp = char:FindFirstChild(side .. "UpperArm") :: BasePart
		local srcLo = char:FindFirstChild(side .. "LowerArm") :: BasePart
		local srcHa = char:FindFirstChild(side .. "Hand") :: BasePart
		upperPart = cloneAvatarLimbPart(srcUp, parent)
		lowerPart = cloneAvatarLimbPart(srcLo, parent)
		handPart = cloneAvatarLimbPart(srcHa, parent)
	else
		local fallbackSleeve = if hasShirt then sleeveCol else Color3.fromRGB(38, 44, 58)
		upperPart = makeArmPart(parent, side .. "UpperArm", Vector3.new(0.32, 1.0, 0.32), fallbackSleeve, Enum.Material.SmoothPlastic, nil)
		lowerPart = makeArmPart(parent, side .. "LowerArm", Vector3.new(0.28, 0.90, 0.28), lowerCol, Enum.Material.SmoothPlastic, nil)
		handPart = makeArmPart(parent, side .. "Hand", Vector3.new(0.24, 0.24, 0.24), skinCol, Enum.Material.SmoothPlastic, nil)
	end

	-- Smooth elbow bridge matching the avatar's arm color (blends cleanly under shirt sleeves too)
	local elbowCol = if hasShirt then sleeveCol else lowerCol
	local elbowJoint = makeArmPart(parent, side .. "ElbowJoint", Vector3.new(0.275, 0.275, 0.275), elbowCol, Enum.Material.SmoothPlastic, Enum.PartType.Ball)

	-- Only show subtle rolled Syndicate cuff if avatar has NO Shirt (when wearing a Shirt, player's real sleeves shine!)
	local rolledCuff: Part? = nil
	local shirtLiner: Part? = nil
	if not hasShirt then
		rolledCuff = makeArmPart(parent, side .. "RolledCuff", Vector3.new(0.325, 0.325, 0.125), Color3.fromRGB(48, 55, 72), Enum.Material.Fabric, nil)
		shirtLiner = makeArmPart(parent, side .. "ShirtLiner", Vector3.new(0.295, 0.295, 0.048), Color3.fromRGB(232, 230, 224), Enum.Material.Fabric, nil)
	end

	local watchStrap: Part? = nil
	local watchCase: Part? = nil
	local watchDial: Part? = nil
	local watchHandA: Part? = nil
	local watchHandB: Part? = nil
	local watchCrown: Part? = nil
	if isLeft then
		watchStrap = makeArmPart(parent, "LeftWatchStrap", Vector3.new(0.285, 0.272, 0.076), Color3.fromRGB(28, 30, 38), Enum.Material.SmoothPlastic, nil)
		watchCase = makeArmPart(parent, "LeftWatchCase", Vector3.new(0.038, 0.132, 0.132), goldTrim, Enum.Material.Metal, Enum.PartType.Cylinder)
		watchDial = makeArmPart(parent, "LeftWatchDial", Vector3.new(0.036, 0.098, 0.098), Color3.fromRGB(16, 26, 48), Enum.Material.Glass, Enum.PartType.Cylinder)
		watchHandA = makeArmPart(parent, "LeftWatchHandA", Vector3.new(0.012, 0.008, 0.042), goldBright, Enum.Material.Metal, nil)
		watchHandB = makeArmPart(parent, "LeftWatchHandB", Vector3.new(0.012, 0.008, 0.030), goldBright, Enum.Material.Metal, nil)
		watchCrown = makeArmPart(parent, "LeftWatchCrown", Vector3.new(0.022, 0.022, 0.020), goldTrim, Enum.Material.Metal, nil)
	end

	return {
		SideSign = sideSign,
		IsAvatarR15 = useAvatarR15,
		Upper = upperPart,
		ElbowJoint = elbowJoint,
		Lower = lowerPart,
		Hand = handPart,
		RolledCuff = rolledCuff,
		ShirtLiner = shirtLiner,
		-- Slim fitted fingerless glove accents so the player's REAL Roblox Hand stays clearly visible!
		WristBand = makeArmPart(parent, side .. "GloveWristBand", Vector3.new(0.278, 0.266, 0.056), gloveLeather, Enum.Material.SmoothPlastic, nil),
		WristBuckle = makeArmPart(parent, side .. "GloveBuckle", Vector3.new(0.030, 0.072, 0.048), goldTrim, Enum.Material.Metal, nil),
		GloveWrap = makeArmPart(parent, side .. "GloveWrap", Vector3.new(0.254, 0.156, 0.102), gloveLeather, Enum.Material.SmoothPlastic, nil),
		KnucklePlate = makeArmPart(parent, side .. "KnucklePlate", Vector3.new(0.032, 0.146, 0.072), knuckleSteel, Enum.Material.Metal, nil),
		KnuckleTrim = makeArmPart(parent, side .. "KnuckleTrim", Vector3.new(0.018, 0.122, 0.022), goldTrim, Enum.Material.Metal, nil),
		-- Clean Roblox-chunky Thumb & Trigger Finger matched directly to player's real hand color!
		Thumb = makeArmPart(parent, side .. "AvatarThumb", Vector3.new(0.074, 0.072, 0.145), skinCol, Enum.Material.SmoothPlastic, nil),
		IndexFinger = makeArmPart(parent, side .. "AvatarIndex", Vector3.new(0.058, 0.060, 0.155), skinCol, Enum.Material.SmoothPlastic, nil),
		WatchStrap = watchStrap,
		WatchCase = watchCase,
		WatchDial = watchDial,
		WatchHandA = watchHandA,
		WatchHandB = watchHandB,
		WatchCrown = watchCrown,
	}
end

-- Place Player-Matched Roblox R15 Arm & Hand + Sleek Fingerless Glove Wrap + Gold Watch + Alive Trigger Discipline!
local function placeTacticalArm(
	arm: ArmParts,
	shoulderPos: Vector3,
	handPos: Vector3,
	elbowDrop: Vector3,
	handBasisCF: CFrame,
	camUp: Vector3,
	gripStyle: HandGripStyle,
	trigDisc: number,
	trigSqueeze: number
): ()
	local delta = handPos - shoulderPos
	local dist = delta.Magnitude
	if dist < 0.05 then
		return
	end
	local elbowPos = shoulderPos + delta * 0.46 + elbowDrop

	-- Compute the hand's local frame FIRST so the player's real wrist & forearm plug cleanly into the palm heel!
	local hCF = CFrame.fromMatrix(handPos, handBasisCF.RightVector, handBasisCF.UpVector, -handBasisCF.LookVector)
	local gCF: CFrame
	local wristLocalInHand: Vector3
	if gripStyle == "RightFirearm" then
		gCF = hCF * CFrame.Angles(math.rad(-14), 0, 0)
		wristLocalInHand = Vector3.new(0.018, -0.012, 0.138)
	elseif gripStyle == "LeftPistolSupport" then
		gCF = hCF * CFrame.Angles(math.rad(-12), math.rad(10), math.rad(5))
		wristLocalInHand = Vector3.new(-0.052, -0.024, 0.132)
	elseif gripStyle == "LeftLongGunCClamp" then
		gCF = hCF * CFrame.Angles(math.rad(6), math.rad(8), math.rad(-14))
		wristLocalInHand = Vector3.new(-0.036, -0.044, 0.136)
	elseif gripStyle == "LeftOpenInteract" then
		gCF = CFrame.lookAt(handPos, handPos + handBasisCF.LookVector, camUp) * CFrame.Angles(math.rad(10), math.rad(14), math.rad(-22))
		wristLocalInHand = Vector3.new(-0.018, -0.015, 0.136)
	else
		gCF = if gripStyle == "LeftGuard"
			then CFrame.lookAt(handPos, handPos + handBasisCF.LookVector, camUp) * CFrame.Angles(math.rad(18), math.rad(28), math.rad(-18))
			else hCF * CFrame.Angles(math.rad(-8), 0, 0)
		wristLocalInHand = Vector3.new(arm.SideSign * 0.018, -0.012, 0.136)
	end

	local wristPos = (gCF * CFrame.new(wristLocalInHand)).Position
	-- R15 limb local -Y runs shoulder->wrist->fingertips; +90 deg around X maps local -Y onto forward (-Z) & -Z (thumb/front) onto UP (+Y)!
	local r15Align = CFrame.Angles(math.rad(90), 0, 0)

	-- 1. Player's Real Roblox Upper Arm + Smooth Elbow Joint
	local upDelta = elbowPos - shoulderPos
	local upLen = math.max(0.16, upDelta.Magnitude)
	arm.Upper.Size = Vector3.new(0.325, upLen + 0.08, 0.325)
	arm.Upper.CFrame = CFrame.lookAt(shoulderPos + upDelta * 0.5, elbowPos, camUp) * r15Align
	arm.ElbowJoint.CFrame = CFrame.new(elbowPos)

	-- 2. Player's Real Roblox Lower Arm / Forearm (extends cleanly into palm heel for zero wrist gap!)
	local faDelta = wristPos - elbowPos
	local faLen = math.max(0.24, faDelta.Magnitude)
	local faDir = faDelta / faLen
	arm.Lower.Size = Vector3.new(0.272, faLen + 0.11, 0.260)
	arm.Lower.CFrame = CFrame.lookAt(elbowPos + faDir * (faLen * 0.5 + 0.032), wristPos, camUp) * r15Align

	-- Optional subtle rolled cuff only when avatar has no Shirt
	if arm.RolledCuff and arm.ShirtLiner then
		local cuffPos = elbowPos + faDir * (faLen * 0.56)
		arm.RolledCuff.CFrame = CFrame.lookAt(cuffPos, wristPos, camUp)
		arm.ShirtLiner.CFrame = CFrame.lookAt(cuffPos + faDir * 0.062, wristPos, camUp)
	end

	-- 3. Left Wrist Luxury 24K Gold-Bezel Syndicate Chronograph seated neatly on the player's real forearm wrist!
	if arm.WatchStrap and arm.WatchCase and arm.WatchDial and arm.WatchHandA and arm.WatchHandB and arm.WatchCrown then
		local watchDist = math.min(0.150, faLen * 0.22)
		local watchPos = wristPos - faDir * watchDist
		local watchWristCF = CFrame.lookAt(watchPos, wristPos, camUp)
		arm.WatchStrap.CFrame = watchWristCF
		local dialBaseCF = watchWristCF * CFrame.new(-0.048, 0.132, 0) * CFrame.Angles(0, 0, math.rad(20))
		arm.WatchCase.CFrame = dialBaseCF * CFrame.Angles(0, 0, math.rad(90))
		arm.WatchDial.CFrame = dialBaseCF * CFrame.new(0, 0.008, 0) * CFrame.Angles(0, 0, math.rad(90))
		arm.WatchHandA.CFrame = dialBaseCF * CFrame.new(0.010, 0.026, -0.012) * CFrame.Angles(0, math.rad(-32), 0)
		arm.WatchHandB.CFrame = dialBaseCF * CFrame.new(-0.008, 0.026, 0.007) * CFrame.Angles(0, math.rad(58), 0)
		arm.WatchCrown.CFrame = dialBaseCF * CFrame.new(0, 0.002, -0.072)
	end

	-- 4. Slim Glove Wrist Strap + Brushed-Gold Clasp bridging real forearm -> real hand seamlessly!
	local wristCF = CFrame.lookAt(wristPos, handPos, camUp)
	arm.WristBand.CFrame = wristCF
	arm.WristBuckle.CFrame = wristCF * CFrame.new(arm.SideSign * 0.132, 0.044, 0.0)

	-- 5. Player's REAL Roblox Hand Mesh (front & center!) + Slim Fingerless Glove Band + Matching Thumb & Trigger Finger!
	if gripStyle == "RightFirearm" then
		-- Real Roblox RightHand gripping cleanly around the pistol grip (clearly visible player hand!)
		arm.Hand.Size = Vector3.new(0.244, 0.262, 0.232)
		arm.Hand.CFrame = gCF * CFrame.new(0.012, -0.002, -0.008) * r15Align

		-- Slim fingerless leather strap across the mid-palm (leaves player's real hand fingers, top & heel clearly showing!)
		arm.GloveWrap.Size = Vector3.new(0.254, 0.154, 0.098)
		arm.GloveWrap.CFrame = gCF * CFrame.new(0.012, -0.002, 0.022)

		arm.KnucklePlate.Size = Vector3.new(0.032, 0.144, 0.070)
		arm.KnucklePlate.CFrame = gCF * CFrame.new(0.132, 0.006, -0.012) * CFrame.Angles(0, math.rad(-6), 0)

		arm.KnuckleTrim.Size = Vector3.new(0.018, 0.120, 0.022)
		arm.KnuckleTrim.CFrame = gCF * CFrame.new(0.140, 0.006, 0.038)

		-- Player-matched blocky Roblox thumb wrapping snugly over the upper-left grip tang
		arm.Thumb.Size = Vector3.new(0.072, 0.070, 0.144)
		arm.Thumb.CFrame = gCF * CFrame.new(-0.076, 0.098, -0.014) * CFrame.Angles(math.rad(6), math.rad(-10), 0)

		-- Player-matched blocky Roblox Trigger Finger with live Trigger Discipline!
		local sqZ = trigSqueeze * 0.034 * (1 - trigDisc)
		local idxReady = CFrame.new(0.064, 0.068, -0.152 + sqZ) * CFrame.Angles(math.rad(5), math.rad(30), 0)
		local idxSafe = CFrame.new(0.120, 0.088, -0.172) * CFrame.Angles(math.rad(2), math.rad(2), 0)
		arm.IndexFinger.Size = Vector3.new(0.056, 0.058, 0.152)
		arm.IndexFinger.CFrame = gCF * idxReady:Lerp(idxSafe, trigDisc)

	elseif gripStyle == "LeftPistolSupport" then
		-- Real Roblox LeftHand cupping snugly around front-left of right hand (thumbs-forward grip!)
		arm.Hand.Size = Vector3.new(0.232, 0.252, 0.218)
		arm.Hand.CFrame = gCF * CFrame.new(-0.028, -0.012, -0.018) * r15Align

		arm.GloveWrap.Size = Vector3.new(0.242, 0.146, 0.094)
		arm.GloveWrap.CFrame = gCF * CFrame.new(-0.032, -0.012, 0.016)

		arm.KnucklePlate.Size = Vector3.new(0.030, 0.134, 0.068)
		arm.KnucklePlate.CFrame = gCF * CFrame.new(-0.146, -0.006, -0.014) * CFrame.Angles(0, math.rad(8), 0)

		arm.KnuckleTrim.Size = Vector3.new(0.018, 0.112, 0.022)
		arm.KnuckleTrim.CFrame = gCF * CFrame.new(-0.154, -0.006, 0.032)

		-- Player-matched Roblox left thumb tucked straight forward along left side of pistol frame
		arm.Thumb.Size = Vector3.new(0.068, 0.066, 0.158)
		arm.Thumb.CFrame = gCF * CFrame.new(-0.074, 0.090, -0.116) * CFrame.Angles(math.rad(4), 0, 0)

		-- Support index tucked neatly under front trigger guard
		arm.IndexFinger.Size = Vector3.new(0.054, 0.056, 0.130)
		arm.IndexFinger.CFrame = gCF * CFrame.new(-0.006, 0.044, -0.128) * CFrame.Angles(0, math.rad(-32), 0)

	elseif gripStyle == "LeftLongGunCClamp" then
		-- Real Roblox LeftHand cradling the rifle/SMG/shotgun/sniper forend cleanly!
		arm.Hand.Size = Vector3.new(0.246, 0.256, 0.222)
		arm.Hand.CFrame = gCF * CFrame.new(-0.010, -0.030, -0.012) * r15Align

		arm.GloveWrap.Size = Vector3.new(0.256, 0.150, 0.096)
		arm.GloveWrap.CFrame = gCF * CFrame.new(-0.014, -0.030, 0.018)

		arm.KnucklePlate.Size = Vector3.new(0.032, 0.136, 0.070)
		arm.KnucklePlate.CFrame = gCF * CFrame.new(-0.136, -0.022, -0.012) * CFrame.Angles(0, math.rad(6), 0)

		arm.KnuckleTrim.Size = Vector3.new(0.018, 0.112, 0.022)
		arm.KnuckleTrim.CFrame = gCF * CFrame.new(-0.144, -0.022, 0.034)

		-- Opposable Roblox Left Thumb wrapping forward along upper-left side of handguard (tactical C-clamp!)
		arm.Thumb.Size = Vector3.new(0.070, 0.070, 0.156)
		arm.Thumb.CFrame = gCF * CFrame.new(-0.074, 0.104, -0.098) * CFrame.Angles(math.rad(8), math.rad(-16), 0)

		-- Index finger wrapping forward along underside/right edge of forend
		arm.IndexFinger.Size = Vector3.new(0.056, 0.056, 0.136)
		arm.IndexFinger.CFrame = gCF * CFrame.new(0.074, -0.036, -0.120) * CFrame.Angles(math.rad(16), math.rad(-14), 0)

	elseif gripStyle == "LeftOpenInteract" then
		-- Reload / Shell-Insert / Mag-Swap real Roblox hand pose
		arm.Hand.Size = Vector3.new(0.236, 0.246, 0.216)
		arm.Hand.CFrame = gCF * CFrame.new(-0.008, -0.006, -0.010) * r15Align

		arm.GloveWrap.Size = Vector3.new(0.246, 0.146, 0.092)
		arm.GloveWrap.CFrame = gCF * CFrame.new(-0.010, -0.006, 0.018)

		arm.KnucklePlate.Size = Vector3.new(0.032, 0.132, 0.068)
		arm.KnucklePlate.CFrame = gCF * CFrame.new(-0.126, 0.0, -0.010)

		arm.KnuckleTrim.Size = Vector3.new(0.018, 0.108, 0.022)
		arm.KnuckleTrim.CFrame = gCF * CFrame.new(-0.134, 0.0, 0.032)

		arm.Thumb.Size = Vector3.new(0.066, 0.066, 0.142)
		arm.Thumb.CFrame = gCF * CFrame.new(-0.038, 0.096, -0.092) * CFrame.Angles(math.rad(12), math.rad(-18), 0)

		arm.IndexFinger.Size = Vector3.new(0.054, 0.056, 0.136)
		arm.IndexFinger.CFrame = gCF * CFrame.new(0.034, 0.048, -0.136) * CFrame.Angles(0, math.rad(-18), 0)

	else
		-- Melee Hilt Firm Roblox Fist Wrap (RightMelee / LeftMelee / LeftGuard)
		local s = arm.SideSign
		arm.Hand.Size = Vector3.new(0.240, 0.252, 0.226)
		arm.Hand.CFrame = gCF * CFrame.new(s * 0.010, -0.004, -0.006) * r15Align

		arm.GloveWrap.Size = Vector3.new(0.250, 0.150, 0.096)
		arm.GloveWrap.CFrame = gCF * CFrame.new(s * 0.010, -0.004, 0.020)

		arm.KnucklePlate.Size = Vector3.new(0.032, 0.138, 0.070)
		arm.KnucklePlate.CFrame = gCF * CFrame.new(s * 0.130, 0.006, -0.010) * CFrame.Angles(0, math.rad(-s * 8), 0)

		arm.KnuckleTrim.Size = Vector3.new(0.018, 0.114, 0.022)
		arm.KnuckleTrim.CFrame = gCF * CFrame.new(s * 0.138, 0.006, 0.034)

		arm.Thumb.Size = Vector3.new(0.068, 0.068, 0.138)
		arm.Thumb.CFrame = gCF * CFrame.new(-s * 0.042, 0.096, -0.036) * CFrame.Angles(math.rad(6), math.rad(-s * 30), 0)

		arm.IndexFinger.Size = Vector3.new(0.054, 0.056, 0.126)
		arm.IndexFinger.CFrame = gCF * CFrame.new(s * 0.012, 0.062, -0.108) * CFrame.Angles(0, math.rad(s * 42), 0)
	end
end

local function rebuildViewmodelForTool(tool: Tool, wid: string): ()
	destroyViewmodel()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local handle = tool:FindFirstChild("Handle")
	if not handle or not handle:IsA("BasePart") then
		return
	end

	local profile = VIEW_PROFILES[wid] or DEFAULT_PROFILE
	local scale = profile.Scale
	vmScale = scale

	local mdl = Instance.new("Model")
	mdl.Name = "CombatArenaViewmodel"
	mdl.Parent = camera
	vmModel = mdl

	local char = Players.LocalPlayer.Character
	local useAvatarR15, hasShirt = setupAvatarDisplayHumanoid(mdl, char)
	rightArm = createTacticalArm(mdl, "Right", char, useAvatarR15, hasShirt)
	leftArm = createTacticalArm(mdl, "Left", char, useAvatarR15, hasShirt)

	local handleInv = handle.CFrame:Inverse()
	local bladeBasePart: BasePart? = nil
	local bladeTipPart: BasePart? = nil

	for _, desc in ipairs(tool:GetDescendants()) do
		if desc:IsA("BasePart") then
			local clone = desc:Clone()
			-- Strip scripts, joints, sounds, touch interests & trails from cloned viewmodel geometry
			for _, child in ipairs(clone:GetChildren()) do
				if child:IsA("JointInstance")
					or child:IsA("WeldConstraint")
					or child:IsA("Script")
					or child:IsA("LocalScript")
					or child:IsA("Sound")
					or child:IsA("TouchTransmitter")
					or child:IsA("Trail")
					or child:IsA("ParticleEmitter")
					or child:IsA("PointLight")
				then
					child:Destroy()
				end
			end
			clone.Anchored = true
			clone.CanCollide = false
			clone.CanQuery = false
			clone.CanTouch = false
			clone.CastShadow = false
			clone.Massless = true
			clone.LocalTransparencyModifier = 0
			clone.Size = desc.Size * scale

			local relOrig = handleInv * desc.CFrame
			local scaledRel = CFrame.new(relOrig.Position * scale) * relOrig.Rotation
			clone.Parent = mdl

			local lname = string.lower(desc.Name)
			local hideInADS = (string.find(lname, "stock") ~= nil)
				or (string.find(lname, "butt") ~= nil)
				or (string.find(lname, "buffer") ~= nil)
			local isPumpPart = (string.find(lname, "pump") ~= nil)
			local isMagPart = ((string.find(lname, "mag") ~= nil) or (string.find(lname, "drum") ~= nil))
				and (string.find(lname, "magwell") == nil)
				and (string.find(lname, "magtube") == nil)
				and (string.find(lname, "feedneck") == nil)

			table.insert(clonedToolParts, {
				Part = clone,
				RelCF = scaledRel,
				HideInADS = hideInADS,
				IsPumpPart = isPumpPart,
				IsMagPart = isMagPart,
			})

			if desc.Name == "MuzzleTip" then
				vmMuzzlePart = clone
				bladeTipPart = clone
			elseif desc.Name == "GunsmithSuppressor" then
				vmSuppressorPart = clone
			elseif desc.Name == "EjectionPort" or desc.Name == "UpperReceiver" or desc.Name == "Slide" then
				if not vmEjectionPart or desc.Name == "EjectionPort" then
					vmEjectionPart = clone
				end
			elseif desc.Name == "SpatulaBlade" then
				bladeTipPart = clone
			elseif desc.Name == "HabakiCollar" or desc.Name == "BrassBolster" or desc == handle then
				if not bladeBasePart or desc.Name == "HabakiCollar" or desc.Name == "BrassBolster" then
					bladeBasePart = clone
				end
			end
		end
	end

	-- Attach sleek translucent multi-fin Viewmodel Muzzle Flash for firearms (never blocks ADS sights!)
	if not profile.IsMelee and vmMuzzlePart then
		local flash = Instance.new("Part")
		flash.Name = "VMMuzzleFlash"
		flash.Shape = Enum.PartType.Ball
		flash.Size = Vector3.new(0.11, 0.11, 0.14)
		flash.Color = Color3.fromRGB(255, 238, 178)
		flash.Material = Enum.Material.Neon
		flash.Transparency = 1
		flash.Anchored = true
		flash.CanCollide = false
		flash.CanQuery = false
		flash.CanTouch = false
		flash.CastShadow = false
		flash.Parent = mdl
		muzzleFlashPart = flash

		local finA = Instance.new("Part")
		finA.Name = "FlashFinA"
		finA.Size = Vector3.new(0.24, 0.024, 0.22)
		finA.Color = Color3.fromRGB(255, 198, 96)
		finA.Material = Enum.Material.Neon
		finA.Transparency = 1
		finA.Anchored = true
		finA.CanCollide = false
		finA.CanQuery = false
		finA.CanTouch = false
		finA.CastShadow = false
		finA.Parent = flash

		local finB = finA:Clone()
		finB.Name = "FlashFinB"
		finB.Size = Vector3.new(0.024, 0.24, 0.22)
		finB.Parent = flash

		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 198, 96)
		light.Brightness = 0
		light.Range = 8
		light.Shadows = false
		light.Parent = flash
		muzzleFlashLight = light
	end

	-- Attach vibrant Combat Arena Slash Ribbon Trail for Knife, Samurai Katana & Golden Spatula!
	if profile.IsMelee and bladeBasePart and bladeTipPart then
		local att0 = Instance.new("Attachment")
		att0.Name = "VMSlashBase"
		att0.Parent = bladeBasePart

		local att1 = Instance.new("Attachment")
		att1.Name = "VMSlashTip"
		att1.Position = if wid == "GoldenSpatula" then Vector3.new(0, 0.45, 0) else Vector3.new(0, 0.14, 0)
		att1.Parent = bladeTipPart

		local tr = Instance.new("Trail")
		tr.Name = "VMSlashTrail"
		tr.Attachment0 = att0
		tr.Attachment1 = att1
		tr.Lifetime = if wid == "SamuraiKatana" then 0.20 else 0.14
		tr.MinLength = 0.04
		tr.LightEmission = 0.75
		tr.FaceCamera = true
		if wid == "SamuraiKatana" then
			tr.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 248, 232)),
				ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 78, 86)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(168, 22, 38)),
			})
		elseif wid == "GoldenSpatula" then
			tr.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 246, 176)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(244, 172, 32)),
			})
		else
			tr.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(246, 250, 255)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(128, 168, 224)),
			})
		end
		tr.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.08),
			NumberSequenceKeypoint.new(0.65, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
		tr.Enabled = false
		tr.Parent = bladeTipPart
		vmSlashTrail = tr
	end
end

local function enterFirstPersonMode(): ()
	if is1PActive then
		return
	end
	is1PActive = true
	local lp = Players.LocalPlayer
	if lp.CameraMode ~= Enum.CameraMode.LockFirstPerson then
		savedCameraMode = lp.CameraMode
	end
	lp.CameraMode = Enum.CameraMode.LockFirstPerson
	lp:SetAttribute("CombatArena1PActive", true)
end

local function exitFirstPersonMode(keepScoped: boolean): ()
	if hiddenWorldTool then
		setWorldToolHidden(hiddenWorldTool, false)
		hiddenWorldTool = nil
	end
	destroyViewmodel()

	if not is1PActive then
		Players.LocalPlayer:SetAttribute("CombatArena1PActive", false)
		return
	end
	is1PActive = false
	local lp = Players.LocalPlayer
	lp:SetAttribute("CombatArena1PActive", false)

	if not keepScoped then
		lp.CameraMode = if savedCameraMode == Enum.CameraMode.LockFirstPerson then Enum.CameraMode.Classic else savedCameraMode
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		-- Momentarily nudge zoom back out to sleek 3rd-person distance so player never gets stuck at 0.5 studs!
		lp.CameraMinZoomDistance = 10.5
		task.defer(function()
			if not is1PActive and lp:GetAttribute("WeaponIsScoped") ~= true then
				lp.CameraMinZoomDistance = 0.5
			end
		end)
	end
end

-- Ejects a spinning brass casing or red 12G shotgun hull straight out of the 1st-Person Viewmodel!
function CombatViewmodelController.EjectShell(wid: string): ()
	if not is1PActive then
		return
	end
	local cam = Workspace.CurrentCamera
	local src = vmEjectionPart or vmMuzzlePart
	if not cam or not src or not src.Parent then
		return
	end

	local isShotgun = (wid == "PepperShotgun" or wid == "AutoCombatShotgun")
	local shell = Instance.new("Part")
	shell.Name = "VM1PShell"
	shell.Shape = Enum.PartType.Cylinder
	shell.Size = if isShotgun then Vector3.new(0.18, 0.075, 0.075) else Vector3.new(0.12, 0.05, 0.05)
	shell.Color = if isShotgun then Color3.fromRGB(218, 42, 46) else Color3.fromRGB(246, 204, 78)
	shell.Material = Enum.Material.Metal
	shell.CanCollide = false
	shell.CanTouch = false
	shell.CanQuery = false
	shell.CastShadow = false
	shell.CFrame = src.CFrame * CFrame.new(0.14, 0.05, 0) * CFrame.Angles(0, math.rad(90), 0)
	shell.Parent = Workspace

	local ejectDir = cam.CFrame.RightVector * (5.2 + math.random() * 2.2)
		+ cam.CFrame.UpVector * (3.6 + math.random() * 1.8)
		- cam.CFrame.LookVector * (1.2 + math.random() * 0.8)
	shell.AssemblyLinearVelocity = ejectDir
	shell.AssemblyAngularVelocity = Vector3.new(math.random(-28, 28), math.random(-28, 28), math.random(-28, 28))

	task.delay(0.45, function()
		if shell.Parent then
			shell:Destroy()
		end
	end)
end

-- Public Hooks called by WeaponController (0ms lockstep synchronization!)
function CombatViewmodelController.OnShoot(wid: string, kickBack: number, kickPitchDeg: number, kickYawDeg: number): ()
	sprintBlend = 0
	inspectStartAt = -10.0
	triggerSqueeze = 1.0
	local adsScale = 1 - 0.35 * adsBlend
	recVelZ += math.clamp(kickBack * 18.0, 1.8, 7.5) * adsScale
	recVelPitch += math.clamp(kickPitchDeg * 14.0, 26, 120) * adsScale
	recYaw = math.clamp(recYaw + (math.random() * 2 - 1) * math.max(1.2, kickYawDeg) * adsScale, -6, 6)
	recRoll = math.clamp(recRoll + (if math.random() > 0.5 then 1 else -1) * math.clamp(kickPitchDeg * 0.65, 1.5, 5.5), -8, 8)
	muzzleFlashUntil = os.clock() + 0.045
	if wid ~= "PepperShotgun" and wid ~= "AutoCombatShotgun" then
		CombatViewmodelController.EjectShell(wid)
	end
end

function CombatViewmodelController.OnMeleeSlash(wid: string, comboStep: number): ()
	inspectStartAt = -10.0
	slashStartAt = os.clock()
	slashComboStep = comboStep
	slashDuration = if wid == "SamuraiKatana" then 0.34 elseif wid == "GoldenSpatula" then 0.32 else 0.25
end

function CombatViewmodelController.OnReloadStart(wid: string, durationSec: number, style: ("Magazine" | "ShellByShell")?): ()
	inspectStartAt = -10.0
	reloadStartAt = os.clock()
	reloadDuration = math.max(0.45, durationSec)
	reloadStyle = style or (if wid == "PepperShotgun" or wid == "AutoCombatShotgun" then "ShellByShell" else "Magazine")
	shellInsertPulseAt = os.clock()
end

function CombatViewmodelController.OnShellInsert(): ()
	shellInsertPulseAt = os.clock()
end

function CombatViewmodelController.OnShotgunPump(): ()
	inspectStartAt = -10.0
	pumpStartAt = os.clock()
end

function CombatViewmodelController.OnReloadEnd(): ()
	reloadStartAt = -10.0
end

function CombatViewmodelController.OnEmptyReload(): ()
	if not is1PActive then
		return
	end
	inspectStartAt = -10.0
	-- Snappy mechanical empty-check jolt in 1st-person so no-ammo reload feels tactile
	recVelPitch += 14.0
	recVelZ += 0.9
	recRoll = math.clamp(recRoll + 3.5, -8, 8)
end

function CombatViewmodelController.TriggerInspect(): ()
	if not is1PActive then
		return
	end
	local now = os.clock()
	if (now - reloadStartAt) >= 0 and (now - reloadStartAt) < reloadDuration then
		return
	end
	if (now - slashStartAt) >= 0 and (now - slashStartAt) < slashDuration then
		return
	end
	if (now - pumpStartAt) >= 0 and (now - pumpStartAt) < PUMP_DURATION then
		return
	end
	inspectStartAt = now
end

function CombatViewmodelController.SetFirstPersonEnabled(enabled: boolean): ()
	fpUserEnabled = enabled
	Players.LocalPlayer:SetAttribute("CombatArena1PEnabled", enabled)
	if not enabled then
		exitFirstPersonMode(Players.LocalPlayer:GetAttribute("WeaponIsScoped") == true)
	end
end

function CombatViewmodelController.IsFirstPersonEnabled(): boolean
	return fpUserEnabled
end

function CombatViewmodelController.ToggleFirstPerson(): boolean
	CombatViewmodelController.SetFirstPersonEnabled(not fpUserEnabled)
	return fpUserEnabled
end

function CombatViewmodelController.IsActive(): boolean
	return is1PActive
end

function CombatViewmodelController.GetMuzzleWorldPosition(): Vector3?
	if is1PActive and vmMuzzlePart and vmMuzzlePart.Parent then
		local fwdOffset = if vmSuppressorPart and vmSuppressorPart.Parent then (-0.90 * vmScale) else -0.14
		return (vmMuzzlePart.CFrame * CFrame.new(0, 0, fwdOffset)).Position
	end
	return nil
end

function CombatViewmodelController.IsMenuOpen(): boolean
	return isAnyMenuModalOpen()
end

-- Main Per-Frame Render Loop (runs at Camera.Value + 2, strictly AFTER MovementController Dutch-tilt!)
local function stepViewmodel(dt: number): ()
	local clampedDt = math.min(dt, 0.05)
	local now = os.clock()
	local lp = Players.LocalPlayer
	local camera = Workspace.CurrentCamera
	local char = lp.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil

	local tool, wid = getEquippedCombatTool()

	-- Hook Golden Spatula activation & equip sound seamlessly!
	if tool ~= currentToolRef or wid ~= currentWid then
		if spatulaActivatedConn then
			spatulaActivatedConn:Disconnect()
			spatulaActivatedConn = nil
		end
		if hiddenWorldTool and hiddenWorldTool ~= tool then
			setWorldToolHidden(hiddenWorldTool, false)
			hiddenWorldTool = nil
		end
		-- Always tear down the previous weapon's viewmodel immediately on direct weapon-to-weapon switch!
		destroyViewmodel()
		currentToolRef = tool
		currentWid = wid
		reloadStartAt = -10.0
		pumpStartAt = -10.0
		inspectStartAt = -10.0
		slashStartAt = -10.0

		if tool and wid then
			equipStartAt = now
			if wid == "GoldenSpatula" then
				AudioController.PlaySpatulaEquip()
				spatulaActivatedConn = tool.Activated:Connect(function()
					if (os.clock() - slashStartAt) < 0.28 then
						return
					end
					spatulaSwingStep = (spatulaSwingStep % 2) + 1
					AudioController.PlaySpatulaSwing()
					CombatViewmodelController.OnMeleeSlash("GoldenSpatula", spatulaSwingStep)
				end)
			end
		end
	end

	local isScoped = lp:GetAttribute("WeaponIsScoped") == true
	local isVehicle = (hum ~= nil and hum.Sit)
		or (char ~= nil and char:GetAttribute("RidingMotorbike") == true)
		or lp:GetAttribute("OnScooter") == true
	local menuOpen = isAnyMenuModalOpen()

	local shouldBeActive = fpUserEnabled
		and tool ~= nil
		and wid ~= nil
		and camera ~= nil
		and char ~= nil
		and hum ~= nil
		and hum.Health > 0
		and root ~= nil
		and root:IsA("BasePart")
		and not isScoped
		and not isVehicle
		and not menuOpen

	if not shouldBeActive then
		exitFirstPersonMode(isScoped)
		return
	end

	assert(camera ~= nil and tool ~= nil and wid ~= nil and hum ~= nil and root ~= nil and root:IsA("BasePart"))

	enterFirstPersonMode()

	-- Ensure world tool stays hidden locally while our crisp 1P viewmodel renders
	if hiddenWorldTool ~= tool then
		if hiddenWorldTool then
			setWorldToolHidden(hiddenWorldTool, false)
		end
		hiddenWorldTool = tool
	end
	setWorldToolHidden(tool, true)

	if not vmModel or not vmModel.Parent then
		rebuildViewmodelForTool(tool, wid)
	end
	if not vmModel or not rightArm or not leftArm then
		return
	end

	local profile = VIEW_PROFILES[wid] or DEFAULT_PROFILE
	local scale = profile.Scale
	vmScale = scale

	-- Read live movement & combat states
	local maneuver = tostring(lp:GetAttribute("MovementActiveManeuver") or "None")
	local isSliding = (maneuver == "Slide")
	local isSprintingAttr = lp:GetAttribute("MovementSprinting") == true
	local isWeaponSprinting = lp:GetAttribute("WeaponIsSprinting") == true
	local isCrouchingAttr = lp:GetAttribute("MovementCrouching") == true
	local isAimingAttr = lp:GetAttribute("WeaponIsAimingADS") == true
	local isReloadingNow = (now - reloadStartAt) >= 0 and (now - reloadStartAt) < reloadDuration
	local isSlashingNow = (now - slashStartAt) >= 0 and (now - slashStartAt) < slashDuration

	local flatVel = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z)
	local horizSpeed = flatVel.Magnitude
	local grounded = hum.FloorMaterial ~= Enum.Material.Air

	local wantADS = profile.HasADS and isAimingAttr and not isReloadingNow and not isSliding
	local wantSprint = (isSprintingAttr or isWeaponSprinting) and horizSpeed > 14 and grounded and not wantADS and not isReloadingNow and not isSlashingNow and not isSliding

	adsBlend += ((if wantADS then 1 else 0) - adsBlend) * (1 - math.exp(-18 * clampedDt))
	sprintBlend += ((if wantSprint then 1 else 0) - sprintBlend) * (1 - math.exp(-13 * clampedDt))
	slideBlend += ((if isSliding then 1 else 0) - slideBlend) * (1 - math.exp(-16 * clampedDt))
	crouchBlend += ((if isCrouchingAttr and not isSliding then 1 else 0) - crouchBlend) * (1 - math.exp(-14 * clampedDt))

	-- 1. Mouse-Look Inertia Sway (classic Combat Arena weight!)
	local mDelta = UserInputService:GetMouseDelta()
	local swayMult = 1 - 0.65 * adsBlend
	local targetSwayX = math.clamp(-mDelta.X * 0.0042, -0.09, 0.09) * swayMult
	local targetSwayY = math.clamp(mDelta.Y * 0.0042, -0.07, 0.07) * swayMult
	swayX += (targetSwayX - swayX) * (1 - math.exp(-14 * clampedDt))
	swayY += (targetSwayY - swayY) * (1 - math.exp(-14 * clampedDt))

	-- 2. Figure-8 Walk / Sprint Bob + Idle Breathing Sway
	breathTime += clampedDt
	if grounded and horizSpeed > 1.2 and not isSliding then
		bobDist += horizSpeed * clampedDt * 0.48
	end
	local moveNorm = math.clamp(horizSpeed / 26, 0, 1.15) * (if grounded and not isSliding then 1 else 0)
	local bobScale = (1 - 0.78 * adsBlend) * (0.55 + 0.55 * sprintBlend)
	local bobX = math.sin(bobDist) * 0.042 * moveNorm * bobScale + math.sin(breathTime * 1.6) * 0.006 * (1 - 0.7 * adsBlend)
	local bobY = math.abs(math.cos(bobDist)) * -0.036 * moveNorm * bobScale + math.cos(breathTime * 2.2) * 0.005 * (1 - 0.7 * adsBlend)

	-- 3. Damped Spring Firing Recoil Update
	local springK = 240
	local springD = 22
	recVelZ += (-springK * recZ - springD * recVelZ) * clampedDt
	recZ = math.clamp(recZ + recVelZ * clampedDt, -0.08, 0.42)
	recVelPitch += (-220 * recPitch - 21 * recVelPitch) * clampedDt
	recPitch = math.clamp(recPitch + recVelPitch * clampedDt, -4, 24)
	recYaw *= math.exp(-16 * clampedDt)
	recRoll *= math.exp(-16 * clampedDt)

	-- 4. Base Idle -> ADS -> Sprint Pose Blending
	local adsT = smoothstep(adsBlend)
	local sprT = smoothstep(sprintBlend)
	local basePos = profile.IdlePos:Lerp(profile.AdsPos, adsT):Lerp(profile.SprintPos, sprT)
	local baseRotDeg = profile.IdleRotDeg:Lerp(profile.AdsRotDeg, adsT):Lerp(profile.SprintRotDeg, sprT)

	-- Apply Tactical Knee-Slide Cant (-16 deg tilted gangster/Combat Arena slide!)
	if slideBlend > 0.01 then
		basePos += Vector3.new(-0.08 * slideBlend, -0.09 * slideBlend, 0.05 * slideBlend)
		baseRotDeg += Vector3.new(-4 * slideBlend, 6 * slideBlend, -16 * slideBlend)
	end

	-- 5. Equip Draw Animation (0.30s: Knife flick-spin, Katana Iaido unsheathe, Gun tactical lift!)
	local eqElapsed = now - equipStartAt
	local eqPosOff = Vector3.zero
	local eqRotDeg = Vector3.zero
	if eqElapsed >= 0 and eqElapsed < 0.32 then
		local u = eqElapsed / 0.32
		local inv = 1 - smoothstep(u)
		if profile.Class == "Knife" then
			eqPosOff = Vector3.new(0.20 * inv, -0.68 * inv, 0.28 * inv)
			eqRotDeg = Vector3.new(-48 * inv, -24 * inv, -195 * inv)
		elseif profile.Class == "Katana" then
			eqPosOff = Vector3.new(-0.85 * inv, -0.58 * inv, 0.35 * inv)
			eqRotDeg = Vector3.new(38 * inv, -62 * inv, -54 * inv)
		elseif profile.Class == "Spatula" then
			eqPosOff = Vector3.new(0.16 * inv, -0.72 * inv, 0.22 * inv)
			eqRotDeg = Vector3.new(-140 * inv, 14 * inv, 20 * inv)
		else
			eqPosOff = Vector3.new(0.08 * inv, -0.54 * inv, 0.24 * inv)
			eqRotDeg = Vector3.new(-32 * inv, 14 * inv, 18 * inv)
		end
	end

	-- 6. Multi-Stage Interactive Reload Animation (Mag Drop/Insert/Rack + Shotgun Shell Insert!)
	local relPosOff = Vector3.zero
	local relRotDeg = Vector3.zero
	local reloadLeftTargetWorld: Vector3? = nil
	local reloadLeftOverrideCam: Vector3? = nil
	local magDropOffset = Vector3.zero
	local magHidden = false
	local leftInteracting = false
	if isReloadingNow and not profile.IsMelee then
		leftInteracting = true
		if reloadStyle == "ShellByShell" then
			local rt = math.clamp((now - reloadStartAt) / math.max(0.25, reloadDuration), 0, 1)
			local env = if rt < 0.14 then smoothstep(rt / 0.14) elseif rt > 0.88 then (1 - smoothstep((rt - 0.88) / 0.12)) else 1
			local pulseElapsed = now - shellInsertPulseAt
			local cycleT = math.clamp((pulseElapsed % 0.42) / 0.42, 0, 1)
			local pushUp = math.sin(cycleT * math.pi)
			local seatNudge = if cycleT > 0.45 and cycleT < 0.72 then math.sin(((cycleT - 0.45) / 0.27) * math.pi) * 0.045 else 0
			relPosOff = Vector3.new(-0.14 * env, -0.06 * env + seatNudge, 0.10 * env)
			relRotDeg = Vector3.new(16 * env + seatNudge * 40, 18 * env, -34 * env)
			-- Left hand cycles cleanly between belt pouch and bottom shotgun loading port!
			local pouchCam = Vector3.new(-0.46, -1.48, -1.02)
			local portCam = Vector3.new(0.10, -0.82, -1.30)
			reloadLeftOverrideCam = pouchCam:Lerp(portCam, smoothstep(pushUp))
		else
			local rt = math.clamp((now - reloadStartAt) / math.max(0.2, reloadDuration), 0, 1)
			local env = if rt < 0.14 then smoothstep(rt / 0.14) elseif rt > 0.88 then (1 - smoothstep((rt - 0.88) / 0.12)) else 1
			local slapBump = if rt > 0.64 and rt < 0.78 then math.sin(((rt - 0.64) / 0.14) * math.pi) * 0.075 else 0
			local rackBump = if rt > 0.79 and rt < 0.92 then math.sin(((rt - 0.79) / 0.13) * math.pi) * 0.055 else 0
			relPosOff = Vector3.new(-0.18 * env, -0.12 * env + slapBump, 0.12 * env + rackBump)
			relRotDeg = Vector3.new(18 * env + slapBump * 52 + rackBump * 25, 22 * env, 28 * env - rackBump * 45)

			-- Animate cloned magazine sliding out with left hand & seating back cleanly!
			if rt >= 0.22 and rt < 0.46 then
				local u = smoothstep((rt - 0.22) / 0.24)
				magDropOffset = Vector3.new(0, -1.25 * u * scale, 0.15 * u * scale)
			elseif rt >= 0.46 and rt < 0.56 then
				magHidden = true
			elseif rt >= 0.56 and rt < 0.72 then
				local u = 1 - smoothstep((rt - 0.56) / 0.16)
				magDropOffset = Vector3.new(0, -1.15 * u * scale, 0.12 * u * scale)
			end
		end
	end

	-- 6B. Synchronized Shotgun Pump Slide Action (moves BOTH cloned pump forend & left sculpted hand!)
	local pumpSlideStuds = 0.0
	local pumpPosOff = Vector3.zero
	local pumpRotDeg = Vector3.zero
	local pumpElapsed = now - pumpStartAt
	if pumpElapsed >= 0 and pumpElapsed < PUMP_DURATION and profile.Class == "Shotgun" then
		local pt = pumpElapsed / PUMP_DURATION
		local backFactor: number
		if pt < 0.42 then
			backFactor = smoothstep(pt / 0.42)
		elseif pt < 0.58 then
			backFactor = 1.0
		else
			backFactor = 1 - smoothstep((pt - 0.58) / 0.42)
		end
		pumpSlideStuds = 0.52 * scale * backFactor
		pumpPosOff = Vector3.new(-0.04 * backFactor, -0.02 * backFactor, 0.07 * backFactor)
		pumpRotDeg = Vector3.new(4.5 * backFactor, 2.5 * backFactor, -7.5 * backFactor)
	end

	-- 6C. Syndicate Weapon & Gold-Watch Inspect Animation ([F] key — cancels instantly on ADS/Sprint/Shoot/Reload!)
	local inspPosOff = Vector3.zero
	local inspRotDeg = Vector3.zero
	local isInspectingNow = false
	if wantADS or wantSprint or isReloadingNow or isSlashingNow or isSliding then
		inspectStartAt = -10.0
	else
		local inspElapsed = now - inspectStartAt
		if inspElapsed >= 0 and inspElapsed < INSPECT_DURATION then
			isInspectingNow = true
			local it = inspElapsed / INSPECT_DURATION
			local w1 = if it < 0.22 then smoothstep(it / 0.22) elseif it < 0.55 then 1.0 elseif it < 0.78 then (1 - smoothstep((it - 0.55) / 0.23)) else 0
			local w2 = if it > 0.42 and it < 0.65 then smoothstep((it - 0.42) / 0.23) elseif it >= 0.65 and it < 0.84 then 1.0 elseif it >= 0.84 then (1 - smoothstep((it - 0.84) / 0.16)) else 0
			local overallEnv = if it < 0.16 then smoothstep(it / 0.16) elseif it > 0.82 then (1 - smoothstep((it - 0.82) / 0.18)) else 1
			inspPosOff = Vector3.new(-0.34 * overallEnv, 0.08 * w1 + 0.04 * w2, 0.18 * overallEnv)
			inspRotDeg = Vector3.new(12 * w1 - 6 * w2, 42 * w1 - 22 * w2, 26 * w1 - 36 * w2)
		end
	end

	-- Update live Trigger Discipline & firing trigger-squeeze springs!
	local wantTriggerSafe = (sprintBlend > 0.25) or isReloadingNow or isInspectingNow or (eqElapsed >= 0 and eqElapsed < 0.28)
	triggerDisciplineBlend += ((if wantTriggerSafe then 1 else 0) - triggerDisciplineBlend) * (1 - math.exp(-16 * clampedDt))
	triggerSqueeze *= math.exp(-22 * clampedDt)
	if triggerSqueeze < 0.005 then triggerSqueeze = 0 end

	-- 7. Combat Arena 3-Hit Melee Slash Combo Animations (Knife / Samurai Katana / Spatula!)
	local slashPosOff = Vector3.zero
	local slashRotDeg = Vector3.zero
	local trailOn = false
	if isSlashingNow and profile.IsMelee then
		local u = math.clamp((now - slashStartAt) / math.max(0.1, slashDuration), 0, 1)
		-- Fast explosive strike curve: brief windup -> razor snap -> smooth settle
		local strike: number
		if u < 0.16 then
			strike = -0.20 * smoothstep(u / 0.16)
		elseif u < 0.56 then
			local s = (u - 0.16) / 0.40
			strike = -0.20 + 1.20 * (1 - (1 - s) * (1 - s) * (1 - s))
		else
			strike = 1.0
		end
		local settle = if u > 0.60 then smoothstep((u - 0.60) / 0.40) else 0
		local env = math.sin(u * math.pi)
		trailOn = (u >= 0.14 and u <= 0.62)

		local combo = ((slashComboStep - 1) % 3) + 1
		if profile.Class == "Katana" then
			if combo == 1 then
				-- Kesa-Giri: Wide diagonal upper-right -> lower-left cleave!
				slashPosOff = Vector3.new(0.32 - strike * 1.48, 0.42 - strike * 0.82, -0.45 * env)
				slashRotDeg = Vector3.new(-16 - strike * 36, 46 - strike * 124, -22 + strike * 98)
			elseif combo == 2 then
				-- Gyaku-Kesa: Rising lower-left -> upper-right diagonal cleave!
				slashPosOff = Vector3.new(-1.12 + strike * 1.46, -0.44 + strike * 0.82, -0.46 * env)
				slashRotDeg = Vector3.new(-52 + strike * 38, -72 + strike * 122, 68 - strike * 102)
			else
				-- Kabuto-Wari: Dramatic overhead downward cleaver finisher!
				slashPosOff = Vector3.new(-0.32, 0.62 - strike * 1.18, -0.58 * env)
				slashRotDeg = Vector3.new(48 - strike * 128, -14 + strike * 18, -32 + strike * 26)
			end
		elseif profile.Class == "Knife" then
			if combo == 3 then
				-- Explosive center stiletto thrust lunge!
				local thrust = math.sin(u * math.pi)
				slashPosOff = Vector3.new(-0.34 * thrust, 0.18 * thrust, -0.82 * thrust)
				slashRotDeg = Vector3.new(-42 * thrust, -14 * thrust, -24 * thrust)
			elseif combo == 1 then
				-- Razor right-to-left diagonal slash
				slashPosOff = Vector3.new(0.18 - strike * 1.24, 0.22 - strike * 0.44, -0.48 * env)
				slashRotDeg = Vector3.new(-28 * env, 48 - strike * 118, -18 + strike * 82)
			else
				-- Reverse left-to-right backhand slice
				slashPosOff = Vector3.new(-0.98 + strike * 1.22, -0.18 + strike * 0.42, -0.48 * env)
				slashRotDeg = Vector3.new(-24 * env, -64 + strike * 116, 62 - strike * 84)
			end
		else
			-- Golden Spatula snappy diagonal slap!
			local side = if (combo % 2) == 1 then 1 else -1
			slashPosOff = Vector3.new(side * (0.20 - strike * 1.15), 0.26 - strike * 0.46, -0.50 * env)
			slashRotDeg = Vector3.new(-30 - strike * 35, side * (36 - strike * 96), side * (-20 + strike * 72))
		end

		slashPosOff *= (1 - settle)
		slashRotDeg *= (1 - settle)
	end

	if vmSlashTrail and vmSlashTrail.Parent then
		vmSlashTrail.Enabled = trailOn
	end

	-- Compose final camera-space Handle CFrame!
	local finalPos = basePos
		+ eqPosOff
		+ relPosOff
		+ pumpPosOff
		+ inspPosOff
		+ slashPosOff
		+ Vector3.new(bobX + swayX, bobY + swayY, recZ)
	local finalRotDeg = baseRotDeg
		+ eqRotDeg
		+ relRotDeg
		+ pumpRotDeg
		+ inspRotDeg
		+ slashRotDeg
		+ Vector3.new(recPitch + swayY * 32, recYaw + swayX * 42, recRoll - swayX * 48)

	local handleCamCF = CFrame.new(finalPos)
		* CFrame.Angles(math.rad(finalRotDeg.X), math.rad(finalRotDeg.Y), math.rad(finalRotDeg.Z))
	local worldHandleCF = camera.CFrame * handleCamCF

	-- Update all cloned weapon parts in one zero-jitter pass (with live shotgun pump slide, mag swap & ADS stock recess!)
	local stockFade = smoothstep((adsBlend - 0.45) / 0.40)
	for _, rec in ipairs(clonedToolParts) do
		if rec.Part.Parent then
			local extraCF = CFrame.identity
			if rec.IsPumpPart and pumpSlideStuds > 0.001 then
				extraCF = CFrame.new(0, 0, pumpSlideStuds)
			elseif rec.IsMagPart and magDropOffset.Magnitude > 0.001 then
				extraCF = CFrame.new(magDropOffset)
			end
			rec.Part.CFrame = worldHandleCF * extraCF * rec.RelCF
			if rec.IsMagPart and magHidden then
				rec.Part.LocalTransparencyModifier = 1
			elseif rec.HideInADS then
				rec.Part.LocalTransparencyModifier = stockFade
			else
				rec.Part.LocalTransparencyModifier = 0
			end
		end
	end

	-- Update sleek translucent multi-fin Viewmodel Muzzle Flash (scales down in ADS so sights stay crystal-clear!)
	if muzzleFlashPart and muzzleFlashLight then
		local finA = muzzleFlashPart:FindFirstChild("FlashFinA")
		local finB = muzzleFlashPart:FindFirstChild("FlashFinB")
		if now < muzzleFlashUntil and vmMuzzlePart and vmMuzzlePart.Parent then
			local rem = math.clamp((muzzleFlashUntil - now) / 0.048, 0, 1)
			local adsScale = 1 - 0.48 * adsBlend
			local rollAng = math.rad((math.floor(now * 900) % 180))
			local flashFwd = if vmSuppressorPart and vmSuppressorPart.Parent then (-0.92 * scale) else -0.14
			local baseCF = vmMuzzlePart.CFrame * CFrame.new(0, 0, flashFwd) * CFrame.Angles(0, 0, rollAng)
			muzzleFlashPart.CFrame = baseCF
			muzzleFlashPart.Size = Vector3.new(0.09, 0.09, 0.12) * adsScale * (0.65 + 0.35 * rem)
			muzzleFlashPart.Transparency = math.clamp(0.42 + (1 - rem) * 0.56, 0.38, 0.98)
			if finA and finA:IsA("BasePart") then
				finA.CFrame = baseCF * CFrame.new(0, 0, -0.04)
				finA.Size = Vector3.new(0.22 * adsScale, 0.022, 0.18 * adsScale)
				finA.Transparency = math.clamp(0.50 + (1 - rem) * 0.48, 0.48, 0.98)
			end
			if finB and finB:IsA("BasePart") then
				finB.CFrame = baseCF * CFrame.new(0, 0, -0.04)
				finB.Size = Vector3.new(0.022, 0.22 * adsScale, 0.18 * adsScale)
				finB.Transparency = math.clamp(0.50 + (1 - rem) * 0.48, 0.48, 0.98)
			end
			muzzleFlashLight.Brightness = 2.2 * rem
		else
			muzzleFlashPart.Transparency = 1
			if finA and finA:IsA("BasePart") then finA.Transparency = 1 end
			if finB and finB:IsA("BasePart") then finB.Transparency = 1 end
			muzzleFlashLight.Brightness = 0
		end
	end

	-- Position Right & Left Sculpted Syndicate Arms seamlessly onto the weapon grips!
	local camUp = camera.CFrame.UpVector
	local rShoulderWorld = (camera.CFrame * CFrame.new(1.18, -1.08, 0.30)).Position
	local lShoulderWorld = (camera.CFrame * CFrame.new(-1.18, -1.08, 0.30)).Position

	local rHandWorld = (worldHandleCF * CFrame.new(profile.RightHandLocal * scale)).Position
	local rElbowDrop = camera.CFrame:VectorToWorldSpace(Vector3.new(0.24, -0.34, 0.22))
	local rightStyle: HandGripStyle = if profile.IsMelee then "RightMelee" else "RightFirearm"
	placeTacticalArm(rightArm, rShoulderWorld, rHandWorld, rElbowDrop, worldHandleCF, camUp, rightStyle, triggerDisciplineBlend, triggerSqueeze)

	-- Compute Magazine-Reload Left Hand World Path (Grip -> Magwell -> Belt Pouch -> Magwell Slap -> Charging Handle -> Grip!)
	if isReloadingNow and not profile.IsMelee and reloadStyle == "Magazine" then
		local rt = math.clamp((now - reloadStartAt) / math.max(0.2, reloadDuration), 0, 1)
		local homeLocal = (profile.LeftHandLocal or Vector3.new(-0.08, -0.10, -0.04)) * scale
		local homeWorld = (worldHandleCF * CFrame.new(homeLocal)).Position
		local magLocal = if profile.Class == "Pistol"
			then Vector3.new(0.0, -0.45, 0.14) * scale
			elseif profile.Class == "Sniper" then Vector3.new(0.0, -0.10, -0.80) * scale
			else Vector3.new(0.0, -0.24, -0.84) * scale
		local magWorld = (worldHandleCF * CFrame.new(magLocal)).Position
		local pouchWorld = (camera.CFrame * CFrame.new(-0.48, -1.56, -0.96)).Position
		local rackLocal = if profile.Class == "Pistol"
			then Vector3.new(-0.10, 0.56, -0.18) * scale
			else Vector3.new(-0.16, 0.58, -0.18) * scale
		local rackFwdWorld = (worldHandleCF * CFrame.new(rackLocal)).Position
		local rackBackWorld = (worldHandleCF * CFrame.new(rackLocal + Vector3.new(0, 0, 0.34 * scale))).Position

		if rt < 0.20 then
			reloadLeftTargetWorld = homeWorld:Lerp(magWorld, smoothstep(rt / 0.20))
		elseif rt < 0.46 then
			reloadLeftTargetWorld = magWorld:Lerp(pouchWorld, smoothstep((rt - 0.20) / 0.26))
		elseif rt < 0.56 then
			reloadLeftTargetWorld = pouchWorld
		elseif rt < 0.72 then
			reloadLeftTargetWorld = pouchWorld:Lerp(magWorld, smoothstep((rt - 0.56) / 0.16))
		elseif rt < 0.80 then
			reloadLeftTargetWorld = magWorld:Lerp(rackFwdWorld, smoothstep((rt - 0.72) / 0.08))
		elseif rt < 0.88 then
			local rp = (rt - 0.80) / 0.08
			reloadLeftTargetWorld = rackFwdWorld:Lerp(rackBackWorld, math.sin(rp * math.pi))
		else
			reloadLeftTargetWorld = rackFwdWorld:Lerp(homeWorld, smoothstep((rt - 0.88) / 0.12))
		end
	end

	local lHandWorld: Vector3
	local leftStyle: HandGripStyle
	if reloadLeftTargetWorld then
		lHandWorld = reloadLeftTargetWorld
		leftStyle = "LeftOpenInteract"
	elseif reloadLeftOverrideCam then
		lHandWorld = (camera.CFrame * CFrame.new(reloadLeftOverrideCam)).Position
		leftStyle = "LeftOpenInteract"
	elseif profile.LeftHandLocal then
		local leftLocal = profile.LeftHandLocal * scale + Vector3.new(0, 0, pumpSlideStuds)
		lHandWorld = (worldHandleCF * CFrame.new(leftLocal)).Position
		if profile.Class == "Pistol" then
			leftStyle = "LeftPistolSupport"
		elseif profile.IsMelee then
			leftStyle = "LeftMelee"
		else
			leftStyle = "LeftLongGunCClamp"
		end
	else
		local guardCam = profile.LeftGuardCamPos or Vector3.new(-0.92, -0.96, -1.28)
		local guardBob = Vector3.new(-bobX * 0.7 - swayX * 0.6, -bobY * 0.7 + swayY * 0.5, 0)
		lHandWorld = (camera.CFrame * CFrame.new(guardCam + guardBob)).Position
		leftStyle = "LeftGuard"
	end
	if leftInteracting then
		leftStyle = "LeftOpenInteract"
	end
	local lElbowDrop = camera.CFrame:VectorToWorldSpace(Vector3.new(-0.24, -0.34, 0.22))
	placeTacticalArm(leftArm, lShoulderWorld, lHandWorld, lElbowDrop, worldHandleCF, camUp, leftStyle, 0, 0)
end

function CombatViewmodelController.Init(): ()
	if initialized then
		return
	end
	initialized = true
	Players.LocalPlayer:SetAttribute("CombatArena1PEnabled", fpUserEnabled)
	Players.LocalPlayer:SetAttribute("CombatArena1PActive", false)

	-- Clean up safely on character respawn/death
	Players.LocalPlayer.CharacterRemoving:Connect(function()
		exitFirstPersonMode(false)
		currentToolRef = nil
		currentWid = nil
	end)

	-- Bind strictly AFTER MovementController camera Dutch-tilt (Camera.Value + 1) -> ZERO 1-frame jitter!
	RunService:BindToRenderStep("CombatArenaViewmodel", Enum.RenderPriority.Camera.Value + 2, stepViewmodel)
end

return CombatViewmodelController
