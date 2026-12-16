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
		RightHandLocal = Vector3.new(0.0, -0.10, 0.08),
		LeftHandLocal = Vector3.new(-0.08, -0.14, 0.02),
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
		RightHandLocal = Vector3.new(0.0, -0.10, 0.08),
		LeftHandLocal = Vector3.new(-0.08, -0.14, 0.02),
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
		RightHandLocal = Vector3.new(0.0, -0.10, 0.08),
		LeftHandLocal = Vector3.new(-0.08, -0.14, 0.02),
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
		RightHandLocal = Vector3.new(0.0, -0.06, 0.08),
		LeftHandLocal = Vector3.new(0.0, 0.30, -1.72),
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
		RightHandLocal = Vector3.new(0.0, -0.06, 0.08),
		LeftHandLocal = Vector3.new(0.0, 0.30, -1.74),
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
}

type ArmParts = {
	Upper: Part,
	Forearm: Part,
	Cuff: Part,
	Glove: Part,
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

-- Reload & melee slash timers
local reloadStartAt = -10.0
local reloadDuration = 1.4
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

local function getPlayerAppearanceColors(): (Color3, Color3)
	local skinCol = Color3.fromRGB(232, 186, 146)
	-- Signature Combat Arena Obsidian Syndicate Tactical Sleeves (high contrast on both day & night streets!)
	local sleeveCol = Color3.fromRGB(26, 30, 40)
	local char = Players.LocalPlayer.Character
	if char then
		local rHand = char:FindFirstChild("RightHand") or char:FindFirstChild("Head")
		if rHand and rHand:IsA("BasePart") then
			skinCol = rHand.Color
		end
	end
	return skinCol, sleeveCol
end

local function makeArmPart(parent: Instance, name: string, size: Vector3, col: Color3, mat: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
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

local function createTacticalArm(parent: Instance, side: string, skinCol: Color3, sleeveCol: Color3): ArmParts
	local gloveCol = Color3.fromRGB(18, 20, 26)
	local forearmWrap = Color3.fromRGB(36, 40, 52):Lerp(skinCol, 0.14)
	local goldTrim = Color3.fromRGB(232, 190, 92)
	return {
		Upper = makeArmPart(parent, side .. "UpperArm", Vector3.new(0.28, 0.28, 1.05), sleeveCol, Enum.Material.Fabric),
		Forearm = makeArmPart(parent, side .. "Forearm", Vector3.new(0.24, 0.24, 0.92), forearmWrap, Enum.Material.SmoothPlastic),
		Cuff = makeArmPart(parent, side .. "GoldCuff", Vector3.new(0.26, 0.26, 0.08), goldTrim, Enum.Material.Metal),
		Glove = makeArmPart(parent, side .. "Glove", Vector3.new(0.23, 0.20, 0.28), gloveCol, Enum.Material.SmoothPlastic),
	}
end

-- Place a sleek 2-bone tactical arm smoothly from shoulderPos -> elbow -> wrist/handPos
local function placeTacticalArm(arm: ArmParts, shoulderPos: Vector3, handPos: Vector3, elbowDrop: Vector3, handLookDir: Vector3): ()
	local delta = handPos - shoulderPos
	local dist = delta.Magnitude
	if dist < 0.05 then
		return
	end
	local dir = delta / dist
	local mid = shoulderPos + delta * 0.48 + elbowDrop

	-- Upper arm segment: shoulder -> elbow
	local upDelta = mid - shoulderPos
	local upLen = math.max(0.15, upDelta.Magnitude)
	arm.Upper.Size = Vector3.new(0.27, 0.27, upLen + 0.08)
	arm.Upper.CFrame = CFrame.lookAt(shoulderPos + upDelta * 0.5, mid)

	-- Forearm segment: elbow -> wrist
	local wristPos = handPos - dir * 0.10
	local faDelta = wristPos - mid
	local faLen = math.max(0.15, faDelta.Magnitude)
	local faCF = CFrame.lookAt(mid + faDelta * 0.5, wristPos)
	arm.Forearm.Size = Vector3.new(0.23, 0.23, faLen + 0.06)
	arm.Forearm.CFrame = faCF

	-- 24K Syndicate Gold Tactical Wrist Cuff
	arm.Cuff.CFrame = CFrame.lookAt(wristPos - dir * 0.06, handPos)

	-- Obsidian Tactical Glove gripping handle/foregrip cleanly
	local lookTarget = handPos + (if handLookDir.Magnitude > 0.05 then handLookDir.Unit else dir)
	arm.Glove.CFrame = CFrame.lookAt(handPos, lookTarget)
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

	local skinCol, sleeveCol = getPlayerAppearanceColors()
	rightArm = createTacticalArm(mdl, "Right", skinCol, sleeveCol)
	leftArm = createTacticalArm(mdl, "Left", skinCol, sleeveCol)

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

			table.insert(clonedToolParts, {
				Part = clone,
				RelCF = scaledRel,
				HideInADS = hideInADS,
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
	slashStartAt = os.clock()
	slashComboStep = comboStep
	slashDuration = if wid == "SamuraiKatana" then 0.34 elseif wid == "GoldenSpatula" then 0.32 else 0.25
end

function CombatViewmodelController.OnReloadStart(wid: string, durationSec: number): ()
	reloadStartAt = os.clock()
	reloadDuration = math.max(0.45, durationSec)
end

function CombatViewmodelController.OnReloadEnd(): ()
	reloadStartAt = -10.0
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

	-- 6. Reload Animation Offset (Firearms tilt diagonally inward while left hand swaps mag!)
	local relPosOff = Vector3.zero
	local relRotDeg = Vector3.zero
	local reloadLeftArmOverrideCam: Vector3? = nil
	if isReloadingNow and not profile.IsMelee then
		local rt = math.clamp((now - reloadStartAt) / math.max(0.2, reloadDuration), 0, 1)
		local env = if rt < 0.16 then smoothstep(rt / 0.16) elseif rt > 0.84 then (1 - smoothstep((rt - 0.84) / 0.16)) else 1
		local slapBump = if rt > 0.62 and rt < 0.78 then math.sin(((rt - 0.62) / 0.16) * math.pi) * 0.08 else 0
		relPosOff = Vector3.new(-0.18 * env, -0.14 * env + slapBump, 0.14 * env)
		relRotDeg = Vector3.new(18 * env + slapBump * 55, 22 * env, 26 * env)

		-- Animate left tactical arm dipping to belt pouch & slapping mag up into receiver!
		if rt >= 0.15 and rt <= 0.85 then
			local m = (rt - 0.15) / 0.70
			local dip = math.sin(m * math.pi)
			reloadLeftArmOverrideCam = Vector3.new(-0.22 - 0.24 * dip, -0.95 - 0.62 * dip, -1.18 + 0.25 * dip)
		end
	end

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
		+ slashPosOff
		+ Vector3.new(bobX + swayX, bobY + swayY, recZ)
	local finalRotDeg = baseRotDeg
		+ eqRotDeg
		+ relRotDeg
		+ slashRotDeg
		+ Vector3.new(recPitch + swayY * 32, recYaw + swayX * 42, recRoll - swayX * 48)

	local handleCamCF = CFrame.new(finalPos)
		* CFrame.Angles(math.rad(finalRotDeg.X), math.rad(finalRotDeg.Y), math.rad(finalRotDeg.Z))
	local worldHandleCF = camera.CFrame * handleCamCF

	-- Update all cloned weapon parts in one zero-jitter pass (smoothly recess rear stock when fully ADS for crystal-clear optics!)
	local stockFade = smoothstep((adsBlend - 0.45) / 0.40)
	for _, rec in ipairs(clonedToolParts) do
		if rec.Part.Parent then
			rec.Part.CFrame = worldHandleCF * rec.RelCF
			if rec.HideInADS then
				rec.Part.LocalTransparencyModifier = stockFade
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

	-- Position Right & Left Tactical Combat Arms seamlessly onto the weapon grips!
	local rShoulderWorld = (camera.CFrame * CFrame.new(1.18, -1.08, 0.30)).Position
	local lShoulderWorld = (camera.CFrame * CFrame.new(-1.18, -1.08, 0.30)).Position

	local rHandWorld = (worldHandleCF * CFrame.new(profile.RightHandLocal * scale)).Position
	local rElbowDrop = camera.CFrame:VectorToWorldSpace(Vector3.new(0.24, -0.34, 0.22))
	placeTacticalArm(rightArm, rShoulderWorld, rHandWorld, rElbowDrop, worldHandleCF.LookVector)

	local lHandWorld: Vector3
	if reloadLeftArmOverrideCam then
		lHandWorld = (camera.CFrame * CFrame.new(reloadLeftArmOverrideCam)).Position
	elseif profile.LeftHandLocal then
		lHandWorld = (worldHandleCF * CFrame.new(profile.LeftHandLocal * scale)).Position
	else
		local guardCam = profile.LeftGuardCamPos or Vector3.new(-0.92, -0.96, -1.28)
		local guardBob = Vector3.new(-bobX * 0.7 - swayX * 0.6, -bobY * 0.7 + swayY * 0.5, 0)
		lHandWorld = (camera.CFrame * CFrame.new(guardCam + guardBob)).Position
	end
	local lElbowDrop = camera.CFrame:VectorToWorldSpace(Vector3.new(-0.24, -0.34, 0.22))
	placeTacticalArm(leftArm, lShoulderWorld, lHandWorld, lElbowDrop, worldHandleCF.LookVector)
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
