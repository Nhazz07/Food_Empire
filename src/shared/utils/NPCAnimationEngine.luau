--!strict

-- NPCAnimationEngine:
-- Unified Option 3 Hybrid 15-Joint R15 IK/FK Animation Engine for Food Empire.
-- Drives all combat NPCs (Gunman, Samurai, Ninja, Shield, Melee, Bodyguards, Turf Guards),
-- crowd citizens (Urban & Central Plaza), dining customers, waiters, kitchen chefs, and
-- 5-beat staggered 15-joint death collapses on RunService.Stepped.
--
-- Features:
--   * Zero per-frame FindFirstChild lookups (caches all 15 Motor6Ds, bone lengths & Animator once)
--   * Option 3 Hybrid AnimationTrack bridge: auto-loads any non-empty ClipSlot from NPCAnimationConfig
--     and layers live aim-tracking, hit-flinch & procedural overrides cleanly on Stepped
--   * Real analytic 2-Bone Arm IK in UpperTorso local space (locks LeftHand onto rifle foregrip
--     and katana lower tsuka across any NPC scale or Studio NPCTemplate)
--   * Directional locomotion (forward, backpedal, left/right strafe — zero moonwalking!)
--   * Distance-based LOD (Full 60Hz -> 30Hz -> Culled)

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")

local NPCAnimationConfig = require(script.Parent:WaitForChild("NPCAnimationConfig"))

export type R15MotorCache = {
	Root: Motor6D?,
	Waist: Motor6D?,
	Neck: Motor6D?,
	LeftShoulder: Motor6D?,
	LeftElbow: Motor6D?,
	LeftWrist: Motor6D?,
	RightShoulder: Motor6D?,
	RightElbow: Motor6D?,
	RightWrist: Motor6D?,
	LeftHip: Motor6D?,
	LeftKnee: Motor6D?,
	LeftAnkle: Motor6D?,
	RightHip: Motor6D?,
	RightKnee: Motor6D?,
	RightAnkle: Motor6D?,
	-- Legacy R6 fallback motors (if a non-R15 template is ever spawned)
	R6Neck: Motor6D?,
	R6LeftArm: Motor6D?,
	R6RightArm: Motor6D?,
	R6LeftLeg: Motor6D?,
	R6RightLeg: Motor6D?,
}

export type RigState = {
	Model: Model,
	RootPart: BasePart,
	Humanoid: Humanoid?,
	Animator: Animator?,
	IsR15: boolean,
	Scale: number,
	Motors: R15MotorCache,
	PhaseSeed: number,
	StridePhase: number,
	SmoothFwdSpeed: number,
	SmoothRightSpeed: number,
	SmoothSpeed: number,
	PrevPos: Vector3,
	PrevHealth: number?,
	FlinchStart: number,
	FlinchSide: number,
	AimYaw: number,
	AimPitch: number,
	LODFrame: number,
	LoadedClips: { [string]: AnimationTrack },
	ActiveClipKey: string?,
	DeathDustPlayed: boolean,
	DeathOrigTrans: { { Obj: BasePart | Decal, BaseT: number } }?,
	ChefBasePivot: CFrame?,
	ChefHustlePhase: number,
	ChefSmoothOffX: number,
	ChefSmoothOffZ: number,
	ChefSmoothYaw: number,
	CitizenStartleAt: number,
	SmoothTurnBank: number,
	SmoothSpeedFrac: number,
	PhoneParts: { BasePart }?,
	PhoneVisible: boolean,
	CleanupConn: RBXScriptConnection?,
}

local NPCAnimationEngine = {}

local rigCache: { [Model]: RigState } = {}
local targetPoseScratch = {
	Root = CFrame.identity,
	Waist = CFrame.identity,
	Neck = CFrame.identity,
	LeftShoulder = CFrame.identity,
	LeftElbow = CFrame.identity,
	LeftWrist = CFrame.identity,
	RightShoulder = CFrame.identity,
	RightElbow = CFrame.identity,
	RightWrist = CFrame.identity,
	LeftHip = CFrame.identity,
	LeftKnee = CFrame.identity,
	LeftAnkle = CFrame.identity,
	RightHip = CFrame.identity,
	RightKnee = CFrame.identity,
	RightAnkle = CFrame.identity,
}

-- ============================================================================
-- MATH & EASING HELPERS
-- ============================================================================
local function easeOutCubic(t: number): number
	local x = math.clamp(t, 0, 1)
	local inv = 1 - x
	return 1 - inv * inv * inv
end

local function easeInOutCubic(t: number): number
	local x = math.clamp(t, 0, 1)
	if x < 0.5 then
		return 4 * x * x * x
	end
	local u = -2 * x + 2
	return 1 - (u * u * u) * 0.5
end

local function easeInQuad(t: number): number
	local x = math.clamp(t, 0, 1)
	return x * x
end

local function lerpNum(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function impactBounce(elapsed: number, dur: number): number
	if elapsed <= 0 or elapsed >= dur then
		return 0
	end
	local p = elapsed / dur
	return math.sin(p * math.pi) * math.exp(-3.8 * p)
end

local function dampMotor(motor: Motor6D?, targetCF: CFrame, alpha: number): ()
	if motor then
		motor.Transform = motor.Transform:Lerp(targetCF, alpha)
	end
end

local function setMotor(motor: Motor6D?, targetCF: CFrame): ()
	if motor then
		motor.Transform = targetCF
	end
end

local function resetScratch(): ()
	targetPoseScratch.Root = CFrame.identity
	targetPoseScratch.Waist = CFrame.identity
	targetPoseScratch.Neck = CFrame.identity
	targetPoseScratch.LeftShoulder = CFrame.identity
	targetPoseScratch.LeftElbow = CFrame.identity
	targetPoseScratch.LeftWrist = CFrame.identity
	targetPoseScratch.RightShoulder = CFrame.identity
	targetPoseScratch.RightElbow = CFrame.identity
	targetPoseScratch.RightWrist = CFrame.identity
	targetPoseScratch.LeftHip = CFrame.identity
	targetPoseScratch.LeftKnee = CFrame.identity
	targetPoseScratch.LeftAnkle = CFrame.identity
	targetPoseScratch.RightHip = CFrame.identity
	targetPoseScratch.RightKnee = CFrame.identity
	targetPoseScratch.RightAnkle = CFrame.identity
end

-- ============================================================================
-- ANALYTIC 2-BONE ARM IK IN UPPERTORSO LOCAL SPACE
-- Accounts for native R15 lateral shoulder attachment offsets (C1^-1 * Elbow.C0)
-- so LeftHand locks accurately onto rifle handguards & katana hilts at any scale!
-- ============================================================================
local function solveLeftArmIK(
	m: R15MotorCache,
	targetWristInUpperTorso: Vector3,
	poleDirInUpperTorso: Vector3
): (CFrame, CFrame)
	local shMot = m.LeftShoulder
	local elbMot = m.LeftElbow
	local wriMot = m.LeftWrist
	if not shMot or not elbMot or not wriMot then
		return CFrame.identity, CFrame.identity
	end

	local sPos = shMot.C0.Position
	local b1 = (shMot.C1:Inverse() * elbMot.C0).Position
	local b2 = (elbMot.C1:Inverse() * wriMot.C0).Position
	local L1 = b1.Magnitude
	local L2 = b2.Magnitude
	if L1 < 0.05 or L2 < 0.05 then
		return CFrame.identity, CFrame.identity
	end

	local toT = targetWristInUpperTorso - sPos
	local rawMag = toT.Magnitude
	if rawMag < 1e-4 then
		return CFrame.identity, CFrame.identity
	end
	local dist = math.clamp(rawMag, math.abs(L1 - L2) + 0.02, L1 + L2 - 0.01)
	local dir = toT / rawMag

	local poleOrtho = poleDirInUpperTorso - dir * poleDirInUpperTorso:Dot(dir)
	if poleOrtho.Magnitude < 1e-4 then
		poleOrtho = Vector3.new(-0.5, -0.5, 0.7).Unit
	else
		poleOrtho = poleOrtho.Unit
	end

	local x = (L1 * L1 - L2 * L2 + dist * dist) / (2 * dist)
	local y = math.sqrt(math.max(0, L1 * L1 - x * x))
	local M = sPos + dir * x + poleOrtho * y
	local E = sPos + dir * dist
	local u1 = (M - sPos).Unit
	local u2 = (E - M).Unit

	local xAxis = poleOrtho:Cross(u1)
	if xAxis.Magnitude < 1e-4 then
		xAxis = Vector3.xAxis
	else
		xAxis = xAxis.Unit
	end
	local yAxis = -u1
	local zAxis = xAxis:Cross(yAxis).Unit
	local upperDes = CFrame.fromMatrix(Vector3.zero, xAxis, yAxis, zAxis)

	local b1U = b1.Unit
	local restAxis = b1U:Cross(-Vector3.yAxis)
	local restFix = if restAxis.Magnitude > 1e-4
		then CFrame.fromAxisAngle(restAxis.Unit, math.acos(math.clamp(b1U:Dot(-Vector3.yAxis), -1, 1)))
		else CFrame.identity

	local shTransform = shMot.C0.Rotation:Inverse() * upperDes * restFix

	local elbBaseRot = shMot.C0.Rotation * shTransform * shMot.C1.Rotation:Inverse() * elbMot.C0.Rotation
	local u2Local = elbBaseRot:Inverse():VectorToWorldSpace(u2)
	local b2U = b2.Unit
	local eAxis = b2U:Cross(u2Local)
	local elbTransform = if eAxis.Magnitude > 1e-4
		then CFrame.fromAxisAngle(eAxis.Unit, math.acos(math.clamp(b2U:Dot(u2Local), -1, 1)))
		else CFrame.identity

	return shTransform, elbTransform
end

-- Computes RightHand CFrame in UpperTorso local space directly from target right-arm Transforms
-- (zero stale-frame WorldCFrame lag!)
local function computeRightHandInUpperTorso(m: R15MotorCache, rShT: CFrame, rElbT: CFrame, rWriT: CFrame): CFrame?
	local rs = m.RightShoulder
	local re = m.RightElbow
	local rw = m.RightWrist
	if not rs or not re or not rw then
		return nil
	end
	local upperArmCF = rs.C0 * rShT * rs.C1:Inverse()
	local lowerArmCF = upperArmCF * re.C0 * rElbT * re.C1:Inverse()
	return lowerArmCF * rw.C0 * rWriT * rw.C1:Inverse()
end

-- ============================================================================
-- RIG CACHING & HYBRID ANIMATION CLIP BRIDGE
-- ============================================================================
local function findMotor(model: Model, partName: string, motorName: string): Motor6D?
	local part = model:FindFirstChild(partName)
	if part then
		local m = part:FindFirstChild(motorName)
		if m and m:IsA("Motor6D") then
			return m
		end
	end
	local fallback = model:FindFirstChild(motorName, true)
	return if fallback and fallback:IsA("Motor6D") then fallback else nil
end

function NPCAnimationEngine.GetOrCacheRig(model: Model): RigState?
	local cached = rigCache[model]
	if cached then
		if cached.RootPart.Parent and model.Parent then
			return cached
		end
		NPCAnimationEngine.ForgetRig(model)
	end

	local root = model:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end

	local hum = model:FindFirstChildOfClass("Humanoid")
	local animator: Animator? = nil
	if hum then
		local existingAnim = hum:FindFirstChildOfClass("Animator")
		if existingAnim then
			animator = existingAnim
		end
	end

	local isR15 = model:GetAttribute("IsR15Rig") == true
		or (model:FindFirstChild("UpperTorso") ~= nil and model:FindFirstChild("LowerTorso") ~= nil)

	local motors: R15MotorCache = if isR15
		then {
			Root = findMotor(model, "LowerTorso", "Root"),
			Waist = findMotor(model, "UpperTorso", "Waist"),
			Neck = findMotor(model, "Head", "Neck"),
			LeftShoulder = findMotor(model, "LeftUpperArm", "LeftShoulder"),
			LeftElbow = findMotor(model, "LeftLowerArm", "LeftElbow"),
			LeftWrist = findMotor(model, "LeftHand", "LeftWrist"),
			RightShoulder = findMotor(model, "RightUpperArm", "RightShoulder"),
			RightElbow = findMotor(model, "RightLowerArm", "RightElbow"),
			RightWrist = findMotor(model, "RightHand", "RightWrist"),
			LeftHip = findMotor(model, "LeftUpperLeg", "LeftHip"),
			LeftKnee = findMotor(model, "LeftLowerLeg", "LeftKnee"),
			LeftAnkle = findMotor(model, "LeftFoot", "LeftAnkle"),
			RightHip = findMotor(model, "RightUpperLeg", "RightHip"),
			RightKnee = findMotor(model, "RightLowerLeg", "RightKnee"),
			RightAnkle = findMotor(model, "RightFoot", "RightAnkle"),
		}
		else {
			R6Neck = findMotor(model, "HumanoidRootPart", "NeckJoint"),
			R6LeftArm = findMotor(model, "HumanoidRootPart", "LeftArmJoint"),
			R6RightArm = findMotor(model, "HumanoidRootPart", "RightArmJoint"),
			R6LeftLeg = findMotor(model, "HumanoidRootPart", "LeftLegJoint"),
			R6RightLeg = findMotor(model, "HumanoidRootPart", "RightLegJoint"),
		}

	local scaleAttr = model:GetAttribute("BaseScale")
	local scale = if typeof(scaleAttr) == "number" and scaleAttr > 0.2 then scaleAttr else 1.0
	local nameLen = #model.Name
	local b1 = if nameLen > 0 then string.byte(model.Name, 1) else 7
	local bN = if nameLen > 0 then string.byte(model.Name, nameLen) else 13
	local seed = (bN + b1 * 0.37) * 0.75

	local state: RigState = {
		Model = model,
		RootPart = root,
		Humanoid = hum,
		Animator = animator,
		IsR15 = isR15,
		Scale = scale,
		Motors = motors,
		PhaseSeed = seed,
		StridePhase = seed,
		SmoothFwdSpeed = 0,
		SmoothRightSpeed = 0,
		SmoothSpeed = 0,
		PrevPos = root.Position,
		PrevHealth = if hum then hum.Health else nil,
		FlinchStart = -99,
		FlinchSide = 1,
		AimYaw = 0,
		AimPitch = 0,
		LODFrame = bN % 2,
		LoadedClips = {},
		ActiveClipKey = nil,
		DeathDustPlayed = false,
		DeathOrigTrans = nil,
		ChefBasePivot = nil,
		ChefHustlePhase = seed,
		ChefSmoothOffX = 0,
		ChefSmoothOffZ = 0,
		ChefSmoothYaw = 0,
		CitizenStartleAt = -99,
		SmoothTurnBank = 0,
		SmoothSpeedFrac = 0,
		PhoneParts = nil,
		PhoneVisible = true,
		CleanupConn = nil,
	}

	state.CleanupConn = model.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			NPCAnimationEngine.ForgetRig(model)
		end
	end)

	rigCache[model] = state
	return state
end

function NPCAnimationEngine.ForgetRig(model: Model): ()
	local st = rigCache[model]
	if not st then
		return
	end
	if st.CleanupConn then
		st.CleanupConn:Disconnect()
		st.CleanupConn = nil
	end
	for _, track in pairs(st.LoadedClips) do
		pcall(function()
			track:Stop(0)
			track:Destroy()
		end)
	end
	rigCache[model] = nil
end

-- Option 3 Hybrid Clip Bridge: if NPCAnimationConfig.ClipSlots[style][slot] has a valid rbxassetid,
-- plays it on the NPC's Animator and returns true so the procedural layer applies additive aim/flinch only.
local function tryPlayHybridClip(st: RigState, styleKey: string, slotName: string, looped: boolean, fadeTime: number): boolean
	local styleTable = NPCAnimationConfig.ClipSlots[styleKey]
	if not styleTable then
		return false
	end
	local assetId = (styleTable :: any)[slotName]
	if typeof(assetId) ~= "string" or assetId == "" then
		return false
	end

	local hum = st.Humanoid
	if not hum then
		return false
	end
	local anim = st.Animator
	if not anim then
		anim = Instance.new("Animator")
		anim.Parent = hum
		st.Animator = anim
	end

	local clipKey = styleKey .. "_" .. slotName
	local track = st.LoadedClips[clipKey]
	if not track then
		local animObj = Instance.new("Animation")
		animObj.AnimationId = assetId
		local ok, loaded = pcall(function()
			return (anim :: Animator):LoadAnimation(animObj)
		end)
		animObj:Destroy()
		if not ok or not loaded then
			return false
		end
		loaded.Looped = looped
		loaded.Priority = if looped then Enum.AnimationPriority.Movement else Enum.AnimationPriority.Action
		st.LoadedClips[clipKey] = loaded
		track = loaded
	end

	if st.ActiveClipKey ~= clipKey then
		if st.ActiveClipKey then
			local prev = st.LoadedClips[st.ActiveClipKey]
			if prev and prev.IsPlaying then
				prev:Stop(fadeTime)
			end
		end
		st.ActiveClipKey = clipKey
		if not track.IsPlaying then
			track:Play(fadeTime)
		end
	elseif not looped and not track.IsPlaying then
		track:Play(fadeTime)
	end

	return true
end

-- ============================================================================
-- DISTANCE LOD & AIM-TRACKING HELPERS
-- ============================================================================
function NPCAnimationEngine.ShouldUpdateLOD(st: RigState, camPos: Vector3, frameCounter: number): (boolean, boolean)
	local distSq = (st.RootPart.Position - camPos).Magnitude
	if distSq > NPCAnimationConfig.LOD.CULL_DIST then
		return false, false
	end
	if distSq > NPCAnimationConfig.LOD.HALF_DIST then
		if ((frameCounter + st.LODFrame) % 2) ~= 0 then
			return false, false
		end
		return true, false -- reduced LOD (skip expensive IK/aim-track)
	end
	return true, distSq <= NPCAnimationConfig.LOD.FULL_DIST
end

local function computeLookAtLocalPlayer(st: RigState, maxRange: number, dt: number): (number, number)
	local targetYaw = 0
	local targetPitch = 0
	local localPlayer = Players.LocalPlayer
	local char = if localPlayer then localPlayer.Character else nil
	local pHead = if char then char:FindFirstChild("Head") else nil
	if pHead and pHead:IsA("BasePart") then
		local delta = pHead.Position - (st.RootPart.Position + Vector3.new(0, 1.5 * st.Scale, 0))
		local dist = delta.Magnitude
		if dist > 1.5 and dist <= maxRange then
			local localDir = st.RootPart.CFrame:VectorToObjectSpace(delta / dist)
			-- Forward is -Z in Roblox! Only track targets generally in front hemisphere
			if localDir.Z < -0.15 then
				targetYaw = math.clamp(math.atan2(-localDir.X, -localDir.Z), math.rad(-44), math.rad(44))
				targetPitch = math.clamp(math.asin(math.clamp(localDir.Y, -0.7, 0.7)), math.rad(-22), math.rad(24))
			end
		end
	end
	local a = 1 - math.exp(-7.5 * dt)
	st.AimYaw = lerpNum(st.AimYaw, targetYaw, a)
	st.AimPitch = lerpNum(st.AimPitch, targetPitch, a)
	return st.AimYaw, st.AimPitch
end

-- ============================================================================
-- 4-PHASE BIOMECHANICAL HUMAN WALK HELPERS (Heel-Strike -> Weight-Catch ->
-- Mid-Stance Vault -> Heel-Up Toe-Off -> Crisp High-Clearance Swing!)
-- ============================================================================
local function sample4PhaseLeg(p01: number, strideScale: number, blend: number): (number, number, number)
	local p = p01 % 1
	local hipDeg: number
	local kneeDeg: number
	local ankleDeg: number

	if p < 0.14 then
		-- Phase 1: Heel strike & immediate loading knee weight-catch!
		local u = easeInOutCubic(p / 0.14)
		hipDeg = lerpNum(31, 23, u)
		kneeDeg = lerpNum(-7, -20, u)
		ankleDeg = lerpNum(20, -1, u)
	elseif p < 0.42 then
		-- Phase 2: Mid-stance vault (knee straightens lifting pelvis cleanly over planted foot)
		local u = easeInOutCubic((p - 0.14) / 0.28)
		hipDeg = lerpNum(23, -16, u)
		kneeDeg = lerpNum(-20, -6, u)
		ankleDeg = lerpNum(-1, 8, u)
	elseif p < 0.58 then
		-- Phase 3: Heel-up toe-off push (crisp plantarflexion as heel peels off pavement!)
		local u = easeInOutCubic((p - 0.42) / 0.16)
		hipDeg = lerpNum(-16, -25, u)
		kneeDeg = lerpNum(-6, -34, u)
		ankleDeg = lerpNum(8, -26, u)
	elseif p < 0.76 then
		-- Phase 4a: High-clearance early swing (clears toes smoothly above ground)
		local u = easeInOutCubic((p - 0.58) / 0.18)
		hipDeg = lerpNum(-25, 8, u)
		kneeDeg = lerpNum(-34, -56, u)
		ankleDeg = lerpNum(-26, -4, u)
	else
		-- Phase 4b: Forward shin whip into next crisp heel-strike
		local u = easeInOutCubic((p - 0.76) / 0.24)
		hipDeg = lerpNum(8, 31, u)
		kneeDeg = lerpNum(-56, -7, u)
		ankleDeg = lerpNum(-4, 20, u)
	end

	local b = math.clamp(blend, 0, 1)
	return hipDeg * strideScale * b,
		lerpNum(-7, kneeDeg, b),
		lerpNum(3, ankleDeg, b)
end

local function setCitizenPhoneVisible(st: RigState, visible: boolean): ()
	if st.PhoneVisible == visible then
		return
	end
	if st.PhoneParts == nil then
		local found: { BasePart } = {}
		for _, ch in ipairs(st.Model:GetChildren()) do
			if ch:IsA("BasePart") and string.sub(ch.Name, 1, 12) == "CitizenPhone" then
				table.insert(found, ch)
			end
		end
		local rHand = st.Model:FindFirstChild("RightHand")
		if rHand then
			for _, d in ipairs(rHand:GetDescendants()) do
				if d:IsA("BasePart") and string.sub(d.Name, 1, 12) == "CitizenPhone" then
					table.insert(found, d)
				end
			end
		end
		st.PhoneParts = found
	end
	st.PhoneVisible = visible
	local parts = st.PhoneParts
	if parts then
		local targetT = if visible then 0 else 1
		for _, p in ipairs(parts) do
			if p.Parent then
				p.Transparency = targetT
			end
		end
	end
end

-- ============================================================================
-- DIRECTIONAL LOCOMOTION LEGS (Forward, Backpedal, Strafe — Zero Moonwalking!)
-- ============================================================================
local function applyDirectionalLegsForState(
	st: RigState,
	crouchDip: number,
	athleticBias: number,
	elapsed: number
): ()
	local spd = st.SmoothSpeed
	local fwd = st.SmoothFwdSpeed
	local right = st.SmoothRightSpeed
	local moveBlend = math.clamp((spd - 0.5) / 10.5, 0, 1)

	if spd > 0.65 then
		local ph = st.StridePhase
		local sSin = math.sin(ph)
		local sCos = math.cos(ph)

		-- Determine forward/back direction (+1 forward, -1 backpedaling) & lateral strafe ratio
		local fwdRatio = math.clamp(fwd / math.max(spd, 0.5), -1, 1)
		local rightRatio = math.clamp(right / math.max(spd, 0.5), -1, 1)
		local strafeMag = math.abs(rightRatio)

		local strideAmp = math.rad(28 + 18 * moveBlend) * (0.45 + 0.55 * math.abs(fwdRatio))
		local dirSign = if fwdRatio < -0.25 then -1 else 1

		local lSwing = -sSin * strideAmp * dirSign
		local rSwing = sSin * strideAmp * dirSign
		local lStrafeAbd = math.rad(-2.5) - sSin * math.rad(14 * strafeMag * moveBlend)
		local rStrafeAbd = math.rad(2.5) + sSin * math.rad(14 * strafeMag * moveBlend)

		-- Natural higher knee flex during swing phase (reversed cleanly when backpedaling!)
		local lKneeLift = math.max(0, sCos * dirSign)
		local rKneeLift = math.max(0, -sCos * dirSign)
		local lKnee = -math.rad(10 + lKneeLift * (38 + 20 * moveBlend))
		local rKnee = -math.rad(10 + rKneeLift * (38 + 20 * moveBlend))

		-- Crisp heel-strike (+rx) into toe-off (-rx) ankle roll!
		local lAnkle = math.rad(math.max(0, -sSin * dirSign) * 18 - math.max(0, sCos * dirSign) * 16)
		local rAnkle = math.rad(math.max(0, sSin * dirSign) * 18 - math.max(0, -sCos * dirSign) * 16)

		-- Double-bounce highest at mid-stance passing (|cos|), lowest at heel strike (|sin|)
		local bobY = (math.abs(sCos) * (0.14 + 0.10 * moveBlend) - crouchDip) * st.Scale
		local hipYaw = sSin * math.rad((7 + 5 * moveBlend) * dirSign)
		local hipRoll = (-sSin * math.rad(3.0 * moveBlend)) - rightRatio * math.rad(5.5 * moveBlend)
		local leanPitch = -fwdRatio * math.rad(5.5 * moveBlend)

		targetPoseScratch.Root = CFrame.new(0, bobY, 0) * CFrame.Angles(leanPitch, hipYaw, hipRoll)
		targetPoseScratch.LeftHip = CFrame.Angles(lSwing + math.rad(athleticBias), 0, lStrafeAbd)
		targetPoseScratch.RightHip = CFrame.Angles(rSwing + math.rad(athleticBias), 0, rStrafeAbd)
		targetPoseScratch.LeftKnee = CFrame.Angles(lKnee, 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(rKnee, 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(lAnkle, 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(rAnkle, 0, 0)
	else
		-- Athletic planted stance with subtle organic weight shift
		local sway = math.sin(elapsed * 1.45 + st.PhaseSeed)
		local breathY = math.sin(elapsed * 2.1 + st.PhaseSeed) * 0.03 * st.Scale
		local stanceFwd = 10 + athleticBias
		local stanceBack = -10 - athleticBias * 0.6

		targetPoseScratch.Root = CFrame.new(sway * 0.05 * st.Scale, breathY - crouchDip * st.Scale, 0)
			* CFrame.Angles(0, math.rad(-6 + sway * 2.5), math.rad(sway * 1.4))
		targetPoseScratch.LeftHip = CFrame.Angles(math.rad(stanceFwd), 0, math.rad(-4))
		targetPoseScratch.RightHip = CFrame.Angles(math.rad(stanceBack), 0, math.rad(4))
		targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-(12 + athleticBias * 1.1)), 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-(10 + athleticBias * 0.9)), 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(6), 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(6), 0, 0)
	end
end

local function applyScratchDamped(m: R15MotorCache, alpha: number): ()
	dampMotor(m.Root, targetPoseScratch.Root, alpha)
	dampMotor(m.Waist, targetPoseScratch.Waist, alpha)
	dampMotor(m.Neck, targetPoseScratch.Neck, alpha)
	dampMotor(m.LeftShoulder, targetPoseScratch.LeftShoulder, alpha)
	dampMotor(m.LeftElbow, targetPoseScratch.LeftElbow, alpha)
	dampMotor(m.LeftWrist, targetPoseScratch.LeftWrist, alpha)
	dampMotor(m.RightShoulder, targetPoseScratch.RightShoulder, alpha)
	dampMotor(m.RightElbow, targetPoseScratch.RightElbow, alpha)
	dampMotor(m.RightWrist, targetPoseScratch.RightWrist, alpha)
	dampMotor(m.LeftHip, targetPoseScratch.LeftHip, alpha)
	dampMotor(m.LeftKnee, targetPoseScratch.LeftKnee, alpha)
	dampMotor(m.LeftAnkle, targetPoseScratch.LeftAnkle, alpha)
	dampMotor(m.RightHip, targetPoseScratch.RightHip, alpha)
	dampMotor(m.RightKnee, targetPoseScratch.RightKnee, alpha)
	dampMotor(m.RightAnkle, targetPoseScratch.RightAnkle, alpha)
end

-- ============================================================================
-- 1. COMBAT, DINING & WAITER UNITS (Gunman, Samurai, Ninja, Shield, Melee, Customers)
-- ============================================================================
function NPCAnimationEngine.StepUnit(
	model: Model,
	dt: number,
	elapsed: number,
	serverNow: number,
	camPos: Vector3,
	frameCounter: number
): ()
	if model:GetAttribute("IsDying") == true then
		return
	end
	local st = NPCAnimationEngine.GetOrCacheRig(model)
	if not st then
		return
	end
	if st.Humanoid and st.Humanoid.Health <= 0 then
		return
	end

	local shouldStep, isFullLOD = NPCAnimationEngine.ShouldUpdateLOD(st, camPos, frameCounter)
	if not shouldStep then
		st.PrevPos = st.RootPart.Position
		return
	end

	-- Measure true directional planar velocity (works for BOTH physics Humanoids & anchored PivotTo runners!)
	local root = st.RootPart
	local vel: Vector3
	if root.Anchored then
		vel = if dt > 1e-4 then (root.Position - st.PrevPos) / dt else Vector3.zero
	else
		vel = root.AssemblyLinearVelocity
	end
	st.PrevPos = root.Position

	local flatVel = Vector3.new(vel.X, 0, vel.Z)
	local rawSpeed = flatVel.Magnitude
	local lookFlat = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	local rightFlat = Vector3.new(root.CFrame.RightVector.X, 0, root.CFrame.RightVector.Z)
	local rawFwd = if lookFlat.Magnitude > 0.05 then flatVel:Dot(lookFlat.Unit) else rawSpeed
	local rawRight = if rightFlat.Magnitude > 0.05 then flatVel:Dot(rightFlat.Unit) else 0

	local velAlpha = 1 - math.exp(-12 * dt)
	st.SmoothSpeed = lerpNum(st.SmoothSpeed, rawSpeed, velAlpha)
	st.SmoothFwdSpeed = lerpNum(st.SmoothFwdSpeed, rawFwd, velAlpha)
	st.SmoothRightSpeed = lerpNum(st.SmoothRightSpeed, rawRight, velAlpha)

	if not st.IsR15 then
		local swing = if st.SmoothSpeed > 0.8 then math.sin(elapsed * 8.5 + st.PhaseSeed) * math.rad(34) else 0
		setMotor(st.Motors.R6LeftArm, CFrame.Angles(swing, 0, 0))
		setMotor(st.Motors.R6RightArm, CFrame.Angles(-swing + math.rad(16), 0, 0))
		setMotor(st.Motors.R6LeftLeg, CFrame.Angles(-swing, 0, 0))
		setMotor(st.Motors.R6RightLeg, CFrame.Angles(swing, 0, 0))
		return
	end

	local strideFreq = if st.SmoothSpeed > 0.6 then math.clamp(st.SmoothSpeed * 0.56, 6.0, 14.5) else 0
	st.StridePhase += dt * strideFreq
	local moveBlend = math.clamp((st.SmoothSpeed - 0.5) / 9.0, 0, 1)

	local diningPose = model:GetAttribute("DiningPose")
	local waiterState = model:GetAttribute("WaiterState")
	local combatStyleAttr = model:GetAttribute("CombatStyle")
	local combatStyle = if typeof(combatStyleAttr) == "string" then combatStyleAttr else nil
	local lastAttackAttr = model:GetAttribute("LastAttackAt")
	local lastReloadAttr = model:GetAttribute("LastReloadAt")
	local comboStep = tonumber(model:GetAttribute("AttackCombo")) or 1

	-- Hit-stagger flinch detection (triggers automatically whenever combat unit loses HP!)
	if st.Humanoid and combatStyle then
		local curHp = st.Humanoid.Health
		if st.PrevHealth ~= nil and curHp < st.PrevHealth - 0.5 then
			st.FlinchStart = elapsed
			st.FlinchSide = if ((math.floor(elapsed * 100) % 2) == 0) then -1 else 1
		end
		st.PrevHealth = curHp
	end

	local flinchT = elapsed - st.FlinchStart
	local attackElapsed = if typeof(lastAttackAttr) == "number" then math.max(0, serverNow - lastAttackAttr) else 99
	local reloadElapsed = if typeof(lastReloadAttr) == "number" then math.max(0, serverNow - lastReloadAttr) else 99
	local attackDur = if combatStyle == "Katana"
		then 0.58
		elseif combatStyle == "DualNinja" then 0.48
		elseif combatStyle == "Melee" then 0.50
		else 0.36
	local inCombatRecent = (attackElapsed < 3.6)

	local aimYaw, aimPitch = 0, 0
	local suppressPlayerLook = (diningPose == "SeatedWaiting"
		or diningPose == "SittingDown"
		or diningPose == "StandingUp"
		or diningPose == "Ordering"
		or diningPose == "Delighted"
		or diningPose == "Eating"
		or diningPose == "Unhappy"
		or diningPose == "RaidDuck"
		or waiterState == "RaidDuck"
		or waiterState == "WipingTable")
	if isFullLOD and not suppressPlayerLook then
		local range = if combatStyle then 78 else 28
		aimYaw, aimPitch = computeLookAtLocalPlayer(st, range, dt)
	end

	-- Hybrid Clip Slot check: if user populates an AnimationId for this state, play it and add aim/flinch layer!
	if combatStyle then
		local desiredSlot = if attackElapsed < attackDur
			then ("Attack" .. tostring(math.clamp(comboStep, 1, 3)))
			elseif reloadElapsed < 1.1 then "Reload"
			elseif st.SmoothSpeed > 13 then "Run"
			elseif st.SmoothSpeed > 0.7 then "Walk"
			else "Idle"
		local isLooped = (desiredSlot == "Idle" or desiredSlot == "Walk" or desiredSlot == "Run")
		if tryPlayHybridClip(st, combatStyle, desiredSlot, isLooped, if isLooped then NPCAnimationConfig.Hybrid.FadeTime else NPCAnimationConfig.Hybrid.AttackFadeTime) then
			-- Additive procedural aim-track & hit-flinch on top of the active keyframed clip!
			local wAim = NPCAnimationConfig.Hybrid.AimTrackWeight
			if st.Motors.Neck then
				st.Motors.Neck.Transform = st.Motors.Neck.Transform * CFrame.Angles(aimPitch * 0.5 * wAim, aimYaw * 0.65 * wAim, 0)
			end
			if flinchT < 0.24 and st.Motors.Waist then
				local fu = math.sin((flinchT / 0.24) * math.pi) * NPCAnimationConfig.Hybrid.FlinchAdditiveWeight
				st.Motors.Waist.Transform = st.Motors.Waist.Transform * CFrame.Angles(math.rad(14 * fu), math.rad(st.FlinchSide * 14 * fu), 0)
			end
			return
		end
	end

	resetScratch()
	local m = st.Motors
	local blendAlpha = 1 - math.exp(-13 * dt)
	local combatAlpha = 1 - math.exp(-22 * dt)
	local sSin = math.sin(st.StridePhase)
	local sCos = math.cos(st.StridePhase)
	local sCos2 = math.cos(st.StridePhase * 2)

	local function applyDirectionalLegs(crouchDip: number, athleticBias: number, nowElapsed: number): ()
		applyDirectionalLegsForState(st, crouchDip, athleticBias, nowElapsed)
	end

	-- Helper: Solve Left Arm 2-Bone IK onto a point offset from RightHand (with safe FK fallback at reduced LOD)
	local function lockLeftHandToRightProp(propOffset: Vector3, poleDir: Vector3, fallbackLS: CFrame, fallbackLE: CFrame): ()
		if isFullLOD then
			local rHandCF = computeRightHandInUpperTorso(m, targetPoseScratch.RightShoulder, targetPoseScratch.RightElbow, targetPoseScratch.RightWrist)
			if rHandCF then
				local targetInUpper = (rHandCF * CFrame.new(propOffset)).Position
				local lShT, lElbT = solveLeftArmIK(m, targetInUpper, poleDir)
				targetPoseScratch.LeftShoulder = lShT
				targetPoseScratch.LeftElbow = lElbT
				targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-18), math.rad(-12), 0)
				return
			end
		end
		targetPoseScratch.LeftShoulder = fallbackLS
		targetPoseScratch.LeftElbow = fallbackLE
		targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-32), math.rad(-14), 0)
	end

	-- ------------------------------------------------------------------------
	-- BRANCH A: DINING CUSTOMERS (Sit-Down, Stand-Up, Seated States, Raid Cover & Queue)
	-- ------------------------------------------------------------------------
	if diningPose == "SittingDown" then
		-- 4-Phase Natural R15 Sit-Down Transition (1.15s):
		-- 1) Pivot & glance back at chair  2) Weight shift forward & knee/hip bend
		-- 3) Soft cushion bounce & backrest recline  4) Arms lift comfortably above tabletop
		local sitStartAttr = model:GetAttribute("SitAnimStart")
		local sitT = if typeof(sitStartAttr) == "number" then math.clamp(serverNow - sitStartAttr, 0, 1.15) else 0.55
		local u = sitT / 1.15
		local sScale = st.Scale

		if u < 0.26 then
			-- Phase 1 (0.00 - 0.30s): Step to chair front, pivot toward table & quick over-shoulder glance at chair
			local k = easeInOutCubic(u / 0.26)
			local stride = math.sin(k * math.pi) * 20
			local glance = math.sin(k * math.pi)
			targetPoseScratch.Root = CFrame.new(0, math.sin(k * math.pi) * 0.06 * sScale, 0)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(stride), 0, math.rad(-3))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(-stride), 0, math.rad(3))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-math.abs(stride) * 0.65), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-math.abs(stride) * 0.65), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-stride * 0.45), 0, math.rad(-6))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(stride * 0.45), 0, math.rad(6))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(16), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(16), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(-2, -6, k)), math.rad(-10 * glance), 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-14 * glance), math.rad(-26 * glance), 0)
		elseif u < 0.59 then
			-- Phase 2 (0.30 - 0.68s): Forward balance lean + smooth hip & knee bend down onto chair cushion
			local k = easeInOutCubic((u - 0.26) / 0.33)
			local steady = math.sin(k * math.pi)
			local hipDeg = lerpNum(0, 84, k)
			local kneeDeg = lerpNum(0, -84, k)
			local shDeg = lerpNum(0, -14, steady)
			local elbDeg = lerpNum(16, 30, k)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(hipDeg), 0, math.rad(-4 * k))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(hipDeg), 0, math.rad(4 * k))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(kneeDeg), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(kneeDeg), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(6 * k), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(6 * k), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(shDeg), 0, math.rad(-8))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(shDeg), 0, math.rad(8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(elbDeg), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(elbDeg), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(-6, -20, math.sin(k * math.pi * 0.85))), 0, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(-8, -4, k)), math.rad(lerpNum(-6, 0, k)), 0)
		elseif u < 0.80 then
			-- Phase 3 (0.68 - 0.92s): Cushion settle bounce + torso straightens gently toward backrest
			local k = easeInOutCubic((u - 0.59) / 0.21)
			local bounce = math.sin(k * math.pi) * -0.07 * sScale
			local shDeg = lerpNum(0, 22, k)
			local elbDeg = lerpNum(30, 44, k)
			targetPoseScratch.Root = CFrame.new(0, bounce, 0)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(84), 0, math.rad(-4))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(84), 0, math.rad(4))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-84), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-84), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(6), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(6), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(shDeg), 0, math.rad(-8))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(shDeg), 0, math.rad(8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(elbDeg), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(elbDeg), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(-14, 3, k)), 0, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(-4, 2, k)), 0, 0)
		else
			-- Phase 4 (0.92 - 1.15s): Arms settle comfortably above tabletop rim & blend cleanly into SeatedWaiting!
			local k = easeInOutCubic((u - 0.80) / 0.20)
			local shDeg = lerpNum(22, 34, k)
			local elbDeg = lerpNum(44, 52, k)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(84), 0, math.rad(-4))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(84), 0, math.rad(4))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-84), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-84), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(6), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(6), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(shDeg), 0, math.rad(-8))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(shDeg), 0, math.rad(8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(elbDeg), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(elbDeg), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(3, -2, k)), 0, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(2, 1, k)), math.rad(math.sin(k * math.pi * 0.5) * 6), 0)
		end

	elseif diningPose == "StandingUp" then
		-- 3-Phase Natural R15 Stand-Up Transition (0.65s): Lean forward -> Push off & straighten -> Step out!
		local sitStartAttr = model:GetAttribute("SitAnimStart")
		local upT = if typeof(sitStartAttr) == "number" then math.clamp(serverNow - sitStartAttr, 0, 0.65) else 0.30
		local u = upT / 0.65

		if u < 0.30 then
			local k = easeInOutCubic(u / 0.30)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(lerpNum(84, 78, k)), 0, math.rad(-4))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(lerpNum(84, 78, k)), 0, math.rad(4))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(lerpNum(-84, -92, k)), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(lerpNum(-84, -92, k)), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(34, -8, k)), 0, math.rad(-8))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(34, -8, k)), 0, math.rad(8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(52, 28, k)), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(52, 28, k)), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(-2, -22, k)), 0, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(0, -10, k)), 0, 0)
		elseif u < 0.72 then
			local k = easeInOutCubic((u - 0.30) / 0.42)
			local hipDeg = lerpNum(78, 4, k)
			local kneeDeg = lerpNum(-92, -6, k)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(hipDeg), 0, math.rad(-4 * (1 - k)))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(hipDeg), 0, math.rad(4 * (1 - k)))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(kneeDeg), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(kneeDeg), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(-8, 6, k)), 0, math.rad(-6))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(-8, 6, k)), 0, math.rad(6))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(28, 14, k)), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(28, 14, k)), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(-22, -3, k)), 0, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(-10, 0, k)), 0, 0)
		else
			local k = easeInOutCubic((u - 0.72) / 0.28)
			local stride = math.sin(k * math.pi) * 22
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(stride), 0, math.rad(-2))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(-stride), 0, math.rad(2))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-math.abs(stride) * 0.6), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-math.abs(stride) * 0.6), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-stride * 0.45), 0, math.rad(-5))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(stride * 0.45), 0, math.rad(5))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(16), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(16), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(-3, 0, k)), 0, 0)
			targetPoseScratch.Neck = CFrame.Angles(0, math.rad(lerpNum(0, 8, k)), 0)
		end

	elseif diningPose == "SeatedWaiting"
		or diningPose == "Ordering"
		or diningPose == "Delighted"
		or diningPose == "Eating"
		or diningPose == "Unhappy"
	then
		-- Firm seated base across ALL seated poses (including Unhappy!) — zero chair/floor clipping!
		targetPoseScratch.LeftHip = CFrame.Angles(math.rad(84), 0, math.rad(-4))
		targetPoseScratch.RightHip = CFrame.Angles(math.rad(84), 0, math.rad(4))
		targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-84), 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-84), 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(6), 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(6), 0, 0)

		if diningPose == "Eating" then
			local biteLift = (math.sin(elapsed * 3.0 + st.PhaseSeed) + 1) * 0.5
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(44 + biteLift * 46), math.rad(-14 * biteLift), math.rad(8))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(40 + biteLift * 64), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-20 - biteLift * 22), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(34), 0, math.rad(-10))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(42), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-7 - biteLift * 3.5), 0, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-10 + biteLift * 14), math.sin(elapsed * 1.4 + st.PhaseSeed) * math.rad(8), 0)
		elseif diningPose == "Ordering" then
			local nod = math.sin(elapsed * 4.6 + st.PhaseSeed)
			local point = math.sin(elapsed * 3.2 + st.PhaseSeed)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(52 + point * 14), math.rad(-10), math.rad(10))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(48 - point * 10), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-16 + point * 12), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(38), math.rad(8), math.rad(-8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(50), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-10 + nod * 2.5), math.rad(-6), 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-4 + nod * 9), math.rad(6), 0)
		elseif diningPose == "Delighted" then
			local clap = (math.sin(elapsed * 11.5 + st.PhaseSeed) + 1) * 0.5
			local bounce = math.sin(elapsed * 6.0 + st.PhaseSeed)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(56 + clap * 8), math.rad(-18 - clap * 10), math.rad(10 - clap * 8))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(56 + clap * 14), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-12), 0, math.rad(-8))
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(56 + clap * 8), math.rad(18 + clap * 10), math.rad(-10 + clap * 8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(56 + clap * 14), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-12), 0, math.rad(8))
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-4 + bounce * 3.5), 0, math.rad(bounce * 3))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(4 + bounce * 9), math.sin(elapsed * 3.0 + st.PhaseSeed) * math.rad(8), 0)
		elseif diningPose == "Unhappy" then
			local shake = math.sin(elapsed * 9.5 + st.PhaseSeed)
			local throw = (math.sin(elapsed * 4.4 + st.PhaseSeed) + 1) * 0.5
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(62 + throw * 18), math.rad(-14), math.rad(24 + throw * 12))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(44 - throw * 12), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-22), 0, math.rad(10))
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(62 + throw * 18), math.rad(14), math.rad(-24 - throw * 12))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(44 - throw * 12), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-22), 0, math.rad(-10))
			targetPoseScratch.Waist = CFrame.Angles(math.rad(6 - throw * 4), math.rad(shake * 5), 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-4), math.rad(shake * 26), math.rad(-shake * 5))
		else
			local lookAround = math.sin(elapsed * 1.1 + st.PhaseSeed) * math.rad(22)
			local signalWave = math.max(0, math.sin(elapsed * 0.55 + st.PhaseSeed) - 0.65) / 0.35
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(34), 0, math.rad(-8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(52), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(34 + signalWave * 84), 0, math.rad(8 + signalWave * 14))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(52 - signalWave * 18), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-2), 0, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(1), lookAround, 0)
		end

	elseif diningPose == "RaidDuck" then
		local shiver = math.sin(elapsed * 19.0 + st.PhaseSeed) * 1.6
		local peek = math.max(0, math.sin(elapsed * 0.85 + st.PhaseSeed) - 0.62) / 0.38
		if st.RootPart.Anchored then
			-- Seated guest ducking protectively over tabletop (clamped to -32 deg so head never clips through tabletop!)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(84), 0, math.rad(-4))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(84), 0, math.rad(4))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-84), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-84), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(6), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(6), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-32 + peek * 10), 0, math.rad(shiver))
		else
			-- Standing / queue guest dropping into tight crouch cover on floor
			targetPoseScratch.Root = CFrame.new(0, -1.14 * st.Scale, 0) * CFrame.Angles(math.rad(-8), 0, 0)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(74), 0, math.rad(-7))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-114), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(34), 0, 0)
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(64), 0, math.rad(7))
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-104), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(30), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-34 + peek * 10), 0, math.rad(shiver))
		end
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(112 - peek * 10), math.rad(18), math.rad(-18))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(104), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-24), 0, 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(112 - peek * 10), math.rad(-18), math.rad(18))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(104), 0, 0)
		targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-24), 0, 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-20 + peek * 18), math.rad(peek * math.sin(elapsed * 1.4 + st.PhaseSeed) * 28), 0)

	elseif diningPose == "QueueWait" and st.SmoothSpeed <= 0.65 then
		-- Relaxed contrapposto velvet-rope wait with periodic wristwatch glance
		local sway = math.sin(elapsed * 1.05 + st.PhaseSeed)
		local watch = math.max(0, math.sin(elapsed * 0.55 + st.PhaseSeed) - 0.68) / 0.32
		targetPoseScratch.Root = CFrame.new(sway * 0.05 * st.Scale, 0, 0) * CFrame.Angles(0, math.rad(sway * 4), math.rad(-sway * 1.5))
		targetPoseScratch.LeftHip = CFrame.Angles(math.rad(4), 0, math.rad(-4))
		targetPoseScratch.RightHip = CFrame.Angles(math.rad(-4), 0, math.rad(6))
		targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-6), 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-10), 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(2), 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(5), 0, 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(8, 46, watch)), math.rad(lerpNum(4, 18, watch)), math.rad(lerpNum(-6, -4, watch)))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(18, 78, watch)), 0, 0)
		targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(lerpNum(-4, -22, watch)), 0, 0)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(6), 0, math.rad(6))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(16), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-2 - watch * 4), math.rad(sway * 4), 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(2, -18, watch)), math.rad(lerpNum(math.sin(elapsed * 0.8 + st.PhaseSeed) * 20, 18, watch)), 0)

	-- ------------------------------------------------------------------------
	-- BRANCH B: WAITERS, HOST & CRATE RUNNERS
	-- ------------------------------------------------------------------------
	elseif waiterState == "CarryingTray" then
		-- Level tray carry in BOTH moving & paused states with counter-bob stabilization!
		applyDirectionalLegs(0.02, 2, elapsed)
		local armSwing = sSin * math.rad(26 * (0.45 + 0.55 * moveBlend))
		local stab = if st.SmoothSpeed > 0.65 then math.abs(sCos) * 4.8 * moveBlend else 0
		if st.SmoothSpeed > 0.65 then
			targetPoseScratch.LeftShoulder = CFrame.Angles(armSwing * 0.52, 0, math.rad(-6))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(24), 0, 0)
		else
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-12), 0, math.rad(-8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(42), 0, 0)
		end
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(58 - stab), math.rad(4), math.rad(8))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(34 + stab), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-70), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-4), -sSin * math.rad(4 * moveBlend), 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(2), sSin * math.rad(3 * moveBlend) + aimYaw * 0.25, 0)
	elseif waiterState == "ServingTable" then
		applyDirectionalLegs(0.02, 2, elapsed)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-16), 0, 0)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(68), 0, math.rad(6))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(28), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-64), 0, 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-14), 0, math.rad(-10))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(48), 0, 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-8), 0, 0)
	elseif waiterState == "TakingOrder" or waiterState == "Greeting" then
		applyDirectionalLegs(0.01, 1, elapsed)
		local scribble = math.sin(elapsed * 13.0 + st.PhaseSeed)
		local nod = math.sin(elapsed * 3.8 + st.PhaseSeed)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-12 + nod * 2), 0, 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-8 + nod * 7), aimYaw * 0.25, 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(46), math.rad(16), math.rad(-6))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(64), 0, 0)
		targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-22), 0, 0)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(48 + scribble * 4), math.rad(-16 + math.cos(elapsed * 11.0 + st.PhaseSeed) * 5), math.rad(6))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(68 + scribble * 6), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-18 - scribble * 12), 0, 0)
	elseif waiterState == "WipingTable" then
		applyDirectionalLegs(0.04, 2, elapsed)
		local wipeSin = math.sin(elapsed * 6.8 + st.PhaseSeed)
		local wipeCos = math.cos(elapsed * 6.8 + st.PhaseSeed)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-22), math.rad(wipeSin * 8), 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-22), math.rad(wipeCos * 10), 0)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(58 + wipeSin * 14), math.rad(-12 + wipeCos * 22), math.rad(10))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(34 + wipeSin * 12), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-28), 0, math.rad(wipeCos * 12))
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(22), math.rad(8), math.rad(-10))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(48), 0, 0)
	elseif waiterState == "RaidDuck" then
		if st.SmoothSpeed > 0.9 then
			-- Hunched hurried sprint toward kitchen pass cover
			applyDirectionalLegs(0.28, 12, elapsed)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-28), -sSin * math.rad(6), 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(14), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(76), math.rad(-14), math.rad(14))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(88), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(76), math.rad(14), math.rad(-14))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(88), 0, 0)
		else
			-- Deep crouched cover behind kitchen pass + periodic reassuring "STAY DOWN!" hand signal
			local shiver = math.sin(elapsed * 16.0 + st.PhaseSeed) * 1.2
			local stayDown = math.max(0, math.sin(elapsed * 1.05 + st.PhaseSeed) - 0.56) / 0.44
			local pump = math.sin(elapsed * 9.0 + st.PhaseSeed) * stayDown
			targetPoseScratch.Root = CFrame.new(0, -1.18 * st.Scale, 0) * CFrame.Angles(math.rad(-8), 0, 0)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(74), 0, math.rad(-7))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-114), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(34), 0, 0)
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(64), 0, math.rad(7))
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-104), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(30), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-34 + stayDown * 10), 0, math.rad(shiver))
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(110), math.rad(-18), math.rad(18))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(102), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(110, 56 + pump * 16, stayDown)), math.rad(lerpNum(18, -10, stayDown)), math.rad(lerpNum(-18, 16, stayDown)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(102, 24, stayDown)), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(lerpNum(-22, -46, stayDown)), 0, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-14 + stayDown * 16), math.rad(stayDown * 18), 0)
		end
	elseif waiterState == "AllClear" then
		applyDirectionalLegs(0.0, 0, elapsed)
		local wave = math.sin(elapsed * 10.5 + st.PhaseSeed)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(4), math.rad(-6), 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(6), aimYaw * 0.35, 0)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(132), math.rad(-6), math.rad(22 + wave * 14))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(26 - wave * 6), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-12), 0, math.rad(wave * 14))
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(10), 0, math.rad(-8))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(24), 0, 0)
	elseif waiterState == "HostStand" then
		local sway = math.sin(elapsed * 1.15 + st.PhaseSeed)
		targetPoseScratch.Root = CFrame.new(sway * 0.03 * st.Scale, math.sin(elapsed * 2.1 + st.PhaseSeed) * 0.015 * st.Scale, 0)
		targetPoseScratch.LeftHip = CFrame.Angles(math.rad(3), 0, math.rad(-4))
		targetPoseScratch.RightHip = CFrame.Angles(math.rad(-3), 0, math.rad(4))
		targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-6), 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-6), 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(3), 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(3), 0, 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(40), math.rad(14), math.rad(-8))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(62), 0, 0)
		targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-14), 0, 0)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(24), math.rad(-6), math.rad(6))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(36), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-2), math.rad(sway * 5) + aimYaw * 0.18, 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(2) + aimPitch * 0.25, math.sin(elapsed * 0.85 + st.PhaseSeed) * math.rad(20) + aimYaw * 0.35, 0)
	elseif waiterState == "HostGesture" then
		local sweep = math.sin(elapsed * 2.8 + st.PhaseSeed)
		targetPoseScratch.LeftHip = CFrame.Angles(math.rad(6), 0, math.rad(-5))
		targetPoseScratch.RightHip = CFrame.Angles(math.rad(-6), 0, math.rad(5))
		targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-8), 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-8), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-10), math.rad(-14 + sweep * 6), 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-4), math.rad(-12 + sweep * 8), 0)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(54 + sweep * 12), math.rad(-28), math.rad(24 + sweep * 8))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(22 - sweep * 6), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-22), 0, math.rad(12))
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(44), math.rad(16), math.rad(-8))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(68), 0, 0)
	elseif waiterState == "CarryingCrate" then
		applyDirectionalLegs(0.05, 4, elapsed)
		local bounce = math.abs(sCos) * 4
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-8), -sSin * math.rad(5), 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(6), sSin * math.rad(4), 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(54 + bounce), math.rad(14), math.rad(-10))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(42), 0, 0)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(54 + bounce), math.rad(-14), math.rad(10))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(42), 0, 0)

	-- ------------------------------------------------------------------------
	-- BRANCH C: ACTIVE COMBAT ATTACKS, RELOAD & HIT-RECOIL FLINCH
	-- ------------------------------------------------------------------------
	elseif combatStyle and (attackElapsed < attackDur or reloadElapsed < 1.15 or flinchT < 0.26) then
		blendAlpha = combatAlpha
		local isBladed = (combatStyle == "Katana" or combatStyle == "DualNinja")
		applyDirectionalLegs(if combatStyle == "DualNinja" then 0.24 elseif isBladed then 0.14 else 0.08, if isBladed then 10 else 5, elapsed)

		if flinchT < 0.26 and attackElapsed >= attackDur * 0.65 then
			-- Kinetic chest hit-stagger recoil
			local fu = math.sin(math.clamp(flinchT / 0.26, 0, 1) * math.pi)
			local fs = st.FlinchSide
			targetPoseScratch.Root = targetPoseScratch.Root * CFrame.new(0, -0.08 * fu * st.Scale, 0.14 * fu * st.Scale) * CFrame.Angles(math.rad(9 * fu), math.rad(fs * 11 * fu), math.rad(-fs * 5 * fu))
			targetPoseScratch.Waist = CFrame.Angles(math.rad(18 * fu), math.rad(fs * 18 * fu), math.rad(-fs * 8 * fu))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(16 * fu), math.rad(-fs * 14 * fu), 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(24 * fu), 0, math.rad(-26 * fu))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(30 * fu), 0, math.rad(26 * fu))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(44), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(44), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-56), 0, 0)

		elseif reloadElapsed < 1.15 and (combatStyle == "Rifle" or combatStyle == "Pistol") then
			-- Tactical magazine reload (right hand tilts carbine cleanly, left hand drops to hip pouch & slaps mag!)
			local ru = reloadElapsed / 1.15
			local magDip = if ru < 0.45 then easeOutCubic(ru / 0.45) else 1 - easeInOutCubic((ru - 0.45) / 0.55)
			local slap = if ru > 0.72 then math.sin(math.clamp((ru - 0.72) / 0.20, 0, 1) * math.pi) else 0
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-10 - 4 * magDip), math.rad(-18), math.rad(4 * magDip))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-14 * magDip), math.rad(16), 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(32 - 6 * slap), math.rad(20), math.rad(-18))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(68), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-100 - 18 + 8 * slap), math.rad(26), math.rad(24 * magDip))
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(36, -12, magDip)), math.rad(lerpNum(26, 8, magDip)), math.rad(lerpNum(-12, -24, magDip)))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(52, 74, magDip)), 0, 0)

		elseif combatStyle == "Katana" then
			-- APPROVED 3-HIT SAMURAI KENJUTSU (Two-Hand IK Overhead Cleave & Reverse Sweep + Clean FK Lunge Thrust!)
			local rawU = math.clamp(attackElapsed / attackDur, 0, 1)
			-- Micro hit-stop feel right at impact midpoint on Hit 1!
			local u = if comboStep == 1 and rawU > 0.44 and rawU < 0.54
				then 0.44 + (rawU - 0.44) * 0.18
				elseif comboStep == 1 and rawU >= 0.54 then 0.458 + ((rawU - 0.54) / 0.46) * 0.542
				else rawU

			if comboStep == 1 then
				-- Hit 1: Jodan Overhead -> Explosive Kesa-Giri Cleave (2-Hand IK locked on tsuka!)
				local rShX, rShY, rShZ, rElbX, rWriX, tYaw, tPitch
				if u < 0.28 then
					local k = easeOutCubic(u / 0.28)
					rShX = lerpNum(34, 132, k)
					rShY = lerpNum(20, 8, k)
					rShZ = lerpNum(-22, -6, k)
					rElbX = lerpNum(62, 54, k)
					rWriX = lerpNum(-72, -46, k)
					tYaw = lerpNum(-16, -28, k)
					tPitch = lerpNum(-6, 8, k)
				elseif u < 0.64 then
					local k = easeOutCubic((u - 0.28) / 0.36)
					rShX = lerpNum(132, 10, k)
					rShY = lerpNum(8, 34, k)
					rShZ = lerpNum(-6, -28, k)
					rElbX = lerpNum(54, 42, k)
					rWriX = lerpNum(-46, -108, k)
					tYaw = lerpNum(-28, 42, k)
					tPitch = lerpNum(8, -22, k)
				else
					local k = easeInOutCubic((u - 0.64) / 0.36)
					rShX = lerpNum(10, 34, k)
					rShY = lerpNum(34, 20, k)
					rShZ = lerpNum(-28, -22, k)
					rElbX = lerpNum(42, 62, k)
					rWriX = lerpNum(-108, -72, k)
					tYaw = lerpNum(42, -16, k)
					tPitch = lerpNum(-22, -6, k)
				end
				targetPoseScratch.Root = targetPoseScratch.Root * CFrame.new(0, -0.14 * math.sin(u * math.pi) * st.Scale, -0.24 * math.sin(u * math.pi) * st.Scale) * CFrame.Angles(0, math.rad(tYaw * 0.42), 0)
				targetPoseScratch.Waist = CFrame.Angles(math.rad(tPitch), math.rad(tYaw * 0.65) + aimYaw * 0.3, math.rad(-tYaw * 0.12))
				targetPoseScratch.Neck = CFrame.Angles(math.rad(-tPitch * 0.5) + aimPitch * 0.4, math.rad(-tYaw * 0.85) + aimYaw * 0.4, 0)
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(rShY), math.rad(rShZ))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
				targetPoseScratch.RightWrist = CFrame.Angles(math.rad(rWriX), math.rad(14), math.rad(-8))
				lockLeftHandToRightProp(
					Vector3.new(0, 0.02, 0.24) * st.Scale,
					Vector3.new(-0.75, -0.30, 0.60).Unit,
					CFrame.Angles(math.rad(rShX * 0.82), math.rad(34), math.rad(-14)),
					CFrame.Angles(math.rad(56), 0, 0)
				)
			elseif comboStep == 2 then
				-- Hit 2: Gyaku-Kesa Reverse Sweep (2-Hand IK)
				local coil = if u < 0.24 then easeOutCubic(u / 0.24) else 1
				local sweep = if u < 0.24 then 0 elseif u < 0.72 then easeOutCubic((u - 0.24) / 0.48) else 1
				local rec = if u >= 0.72 then easeInOutCubic((u - 0.72) / 0.28) else 0
				local yaw = (30 * coil) - (78 * sweep) + (32 * rec)
				local rShX = 28 + 52 * sweep - 42 * rec
				local rShY = 38 * coil - 56 * sweep + 38 * rec
				local rShZ = -26 * coil + 44 * sweep - 38 * rec
				local rElbX = 56 - 20 * math.sin(sweep * math.pi)
				targetPoseScratch.Root = targetPoseScratch.Root * CFrame.new(0, -0.10 * math.sin(u * math.pi) * st.Scale, -0.18 * math.sin(u * math.pi) * st.Scale) * CFrame.Angles(0, math.rad(-yaw * 0.42), 0)
				targetPoseScratch.Waist = CFrame.Angles(math.rad(-12 * math.sin(u * math.pi)), math.rad(-yaw * 0.65) + aimYaw * 0.3, math.rad(yaw * 0.14))
				targetPoseScratch.Neck = CFrame.Angles(math.rad(6) + aimPitch * 0.4, math.rad(yaw * 0.82) + aimYaw * 0.4, 0)
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(rShY), math.rad(rShZ))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
				targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-82 + 16 * sweep), math.rad(-14 + 32 * sweep), math.rad(18))
				lockLeftHandToRightProp(
					Vector3.new(0, 0.02, 0.24) * st.Scale,
					Vector3.new(-0.75, -0.35, 0.56).Unit,
					CFrame.Angles(math.rad(46 - 14 * sweep), math.rad(28), math.rad(-16)),
					CFrame.Angles(math.rad(50), 0, 0)
				)
			else
				-- Hit 3: Single-Hand Stepping Lunge Thrust (clean FK right arm drives blade dead-level, left arm counter-balances back!)
				local coil = if u < 0.24 then easeOutCubic(u / 0.24) else (1 - easeOutCubic((u - 0.24) / 0.28))
				local thrust = if u < 0.24 then 0 elseif u < 0.56 then easeOutCubic((u - 0.24) / 0.32) else (1 - easeInOutCubic((u - 0.56) / 0.44))
				local posT = math.max(0, thrust)
				targetPoseScratch.Root = targetPoseScratch.Root * CFrame.new(0, -0.26 * posT * st.Scale, (-0.38 * posT + 0.14 * coil) * st.Scale) * CFrame.Angles(math.rad(-8 * posT), math.rad(-20 * coil + 40 * posT), 0)
				targetPoseScratch.Waist = CFrame.Angles(math.rad(-16 * posT), math.rad(-18 * coil + 38 * posT) + aimYaw * 0.3, 0)
				targetPoseScratch.Neck = CFrame.Angles(math.rad(14 * posT) + aimPitch * 0.4, math.rad(32 * coil - 72 * posT) + aimYaw * 0.4, 0)
				local rShX = lerpNum(-10, 82, posT)
				local rElbX = lerpNum(84, 12, posT)
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(lerpNum(-4, 14, posT)), math.rad(lerpNum(14, 6, posT)))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
				targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + rElbX) + 4), math.rad(lerpNum(0, -14, posT)), 0)
				targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(18, -36, posT)), 0, math.rad(lerpNum(-12, -28, posT)))
				targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(42, 34, posT)), 0, 0)
			end

		elseif combatStyle == "DualNinja" then
			-- APPROVED CHEST-CLEAR ATHLETIC FK SHINOBI 3-HIT DUAL-BLADE FLURRY!
			local u = math.clamp(attackElapsed / attackDur, 0, 1)
			local coil = if u < 0.22 then easeOutCubic(u / 0.22) else 1
			local cut = if u < 0.22 then 0 else easeOutCubic((u - 0.22) / 0.78)
			local whip = math.sin(u * math.pi)
			if comboStep == 1 then
				-- Hit 1: Right Shadow Whip (elbow strictly outside chest!)
				local rShX = lerpNum(122, -24, cut) * coil + (1 - coil) * 42
				targetPoseScratch.Root = targetPoseScratch.Root * CFrame.new(0, -0.16 * whip * st.Scale, -0.26 * whip * st.Scale) * CFrame.Angles(math.rad(-10 * whip), math.rad(-22 * coil + 52 * cut), 0)
				targetPoseScratch.Waist = CFrame.Angles(math.rad(-18 - 10 * whip), math.rad(-24 * coil + 62 * cut) + aimYaw * 0.3, math.rad(-10 * whip))
				targetPoseScratch.Neck = CFrame.Angles(math.rad(16) + aimPitch * 0.4, math.rad(42 * coil - 96 * cut) + aimYaw * 0.4, 0)
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(lerpNum(-18, 22, cut)), math.rad(lerpNum(34, 18, cut)))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(46, 22, cut)), math.rad(lerpNum(0, 26, cut)), 0)
				targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + 26)), 0, math.rad(-16))
				targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-32), 0, math.rad(-24))
				targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(54), 0, 0)
				targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-18), 0, 0)
			elseif comboStep == 2 then
				-- Hit 2: Left Reverse Arc
				local lShX = lerpNum(122, -24, cut) * coil + (1 - coil) * 42
				targetPoseScratch.Root = targetPoseScratch.Root * CFrame.new(0, -0.16 * whip * st.Scale, -0.26 * whip * st.Scale) * CFrame.Angles(math.rad(-10 * whip), math.rad(22 * coil - 52 * cut), 0)
				targetPoseScratch.Waist = CFrame.Angles(math.rad(-18 - 10 * whip), math.rad(24 * coil - 62 * cut) + aimYaw * 0.3, math.rad(10 * whip))
				targetPoseScratch.Neck = CFrame.Angles(math.rad(16) + aimPitch * 0.4, math.rad(-42 * coil + 96 * cut) + aimYaw * 0.4, 0)
				targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lShX), math.rad(lerpNum(18, -22, cut)), math.rad(lerpNum(-34, -18, cut)))
				targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(46, 22, cut)), math.rad(lerpNum(0, -26, cut)), 0)
				targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-(lShX + 26)), 0, math.rad(16))
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(-32), 0, math.rad(24))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(54), 0, 0)
				targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-18), 0, 0)
			else
				-- Hit 3: Leaping Twin X-Cross Execution (elbows wide, forearms sweep cleanly outward!)
				local leap = if u > 0.16 and u < 0.68 then math.sin(((u - 0.16) / 0.52) * math.pi) else 0
				targetPoseScratch.Root = targetPoseScratch.Root * CFrame.new(0, (0.36 * leap - 0.16 * (1 - leap)) * st.Scale, -0.32 * whip * st.Scale) * CFrame.Angles(math.rad(-12 * whip), 0, 0)
				targetPoseScratch.Waist = CFrame.Angles(math.rad(-26 + 16 * cut), aimYaw * 0.3, 0)
				targetPoseScratch.Neck = CFrame.Angles(math.rad(18 - 10 * cut) + aimPitch * 0.4, aimYaw * 0.4, 0)
				local shX = lerpNum(96, 16, cut)
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(shX), math.rad(lerpNum(16, -24, cut)), math.rad(lerpNum(22, 68, cut)))
				targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(shX), math.rad(lerpNum(-16, 24, cut)), math.rad(lerpNum(-22, -68, cut)))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(52, 18, cut)), math.rad(lerpNum(28, -12, cut)), 0)
				targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(52, 18, cut)), math.rad(lerpNum(-28, 12, cut)), 0)
				targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(shX + 20)), 0, math.rad(-16))
				targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-(shX + 20)), 0, math.rad(16))
			end

		elseif combatStyle == "Melee" then
			-- Heavy Cleaver / Crowbar Diagonal Overhead Swing
			local u = math.clamp(attackElapsed / attackDur, 0, 1)
			local rShX = if u < 0.25 then lerpNum(44, 136, easeOutCubic(u / 0.25)) else lerpNum(136, 8, easeOutCubic((u - 0.25) / 0.75))
			local whip = math.sin(u * math.pi)
			targetPoseScratch.Root = targetPoseScratch.Root * CFrame.new(0, -0.08 * whip * st.Scale, -0.14 * whip * st.Scale) * CFrame.Angles(0, math.rad(18 * whip), 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-14 * whip), math.rad(28 * whip) + aimYaw * 0.25, math.rad(-6 * whip))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(8) + aimPitch * 0.35, math.rad(-22 * whip) + aimYaw * 0.45, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(-14 * whip), math.rad(18 - 22 * u))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(34 - 14 * whip), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + 24) + 18 * (1 - u)), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-14 + 26 * whip), 0, math.rad(-20))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(46), 0, 0)

		else
			-- APPROVED LEVEL-AIM FIREARM BURST RECOIL (2-Bone IK locks LeftHand on foregrip, dead-level barrel!)
			local u = math.clamp(attackElapsed / attackDur, 0, 1)
			local kick = math.sin(math.min(1, u * 3.0) * math.pi) * math.exp(-3.6 * u)
			local sway = math.sin(elapsed * 2.8 + st.PhaseSeed) * 1.2
			local pitchDeg = math.deg(aimPitch)

			if combatStyle == "Shield" then
				local rShX = 52 + 10 * kick + pitchDeg * 0.4
				local rElbX = 32 + 10 * kick
				targetPoseScratch.Waist = CFrame.Angles(math.rad(-6 + 7 * kick), math.rad(-18) + aimYaw * 0.35, math.rad(-2 * kick))
				targetPoseScratch.Neck = CFrame.Angles(math.rad(4 + 3 * kick) + aimPitch * 0.4, math.rad(18) + aimYaw * 0.45, 0)
				targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(56), math.rad(40), math.rad(-10))
				targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(46), 0, 0)
				targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-44), 0, 0)
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(-8), math.rad(6))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
				targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + rElbX) + 2 + 14 * kick + pitchDeg * 0.5), math.rad(8), math.rad(-4))
			elseif combatStyle == "Pistol" then
				local rShX = 54 + 10 * kick + sway + pitchDeg * 0.45
				local rElbX = 36 + 9 * kick
				targetPoseScratch.Waist = CFrame.Angles(math.rad(-5 + 6 * kick), math.rad(-16) + aimYaw * 0.35, math.rad(-2 * kick))
				targetPoseScratch.Neck = CFrame.Angles(math.rad(4 + 3 * kick) + aimPitch * 0.4, math.rad(16) + aimYaw * 0.45, 0)
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(12), math.rad(-12))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
				targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + rElbX) + 5 + 14 * kick + pitchDeg * 0.45), math.rad(18), math.rad(-4))
				lockLeftHandToRightProp(
					Vector3.new(0, -0.06, -0.18) * st.Scale,
					Vector3.new(-0.55, -0.60, 0.58).Unit,
					CFrame.Angles(math.rad(52 + 9 * kick), math.rad(32), math.rad(-8)),
					CFrame.Angles(math.rad(42 + 8 * kick), 0, 0)
				)
			else
				-- Dead-level Two-Handed Braced Rifle/SMG/Sniper Burst Aim (verified 0.1° level sights + IK foregrip lock!)
				local rShX = 46 + 9 * kick + sway + pitchDeg * 0.45
				local rElbX = 62 + 8 * kick
				targetPoseScratch.Waist = CFrame.Angles(math.rad(-6 + 7 * kick), math.rad(-26) + aimYaw * 0.38, math.rad(-3 * kick))
				targetPoseScratch.Neck = CFrame.Angles(math.rad(5 + 3 * kick) + aimPitch * 0.4, math.rad(26) + aimYaw * 0.45, math.rad(-4))
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(18), math.rad(-22))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
				targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + rElbX) + 8 + 13 * kick + pitchDeg * 0.45), math.rad(28), math.rad(-6))
				lockLeftHandToRightProp(
					Vector3.new(0, -0.02, -0.82) * st.Scale,
					Vector3.new(-0.55, -0.60, 0.58).Unit,
					CFrame.Angles(math.rad(48 + 8 * kick), math.rad(38), math.rad(-8)),
					CFrame.Angles(math.rad(50 + 7 * kick), 0, 0)
				)
			end
		end

	-- ------------------------------------------------------------------------
	-- BRANCH D: MOVING / ADVANCING / STRAFING / PATROLLING
	-- ------------------------------------------------------------------------
	elseif st.SmoothSpeed > 0.65 then
		local armSwing = sSin * math.rad(30 * (0.45 + 0.55 * moveBlend))
		if combatStyle == "DualNinja" then
			-- Low-crouched athletic shinobi sprint (swept-back twin tanto blades!)
			applyDirectionalLegs(0.22, 12, elapsed)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-38) + armSwing * 0.25, 0, math.rad(-20))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(-38) - armSwing * 0.25, 0, math.rad(20))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(28), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(28), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-16), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-16), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-20 - 4 * moveBlend), -sSin * math.rad(8), math.rad(sSin * 3))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(18) + aimPitch * 0.3, sSin * math.rad(6) + aimYaw * 0.5, 0)

		elseif combatStyle == "Katana" then
			-- Ronin hip-run carry (katana swept safely back-down on right side, free left arm pumps!)
			applyDirectionalLegs(0.10, 8, elapsed)
			local rShX = -16 - sSin * 9 * moveBlend
			local rElbX = 28 + sCos2 * 4
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(-10), math.rad(16))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + rElbX) - 24), math.rad(6), math.rad(-12))
			targetPoseScratch.LeftShoulder = CFrame.Angles(armSwing * 0.95 + math.rad(10), math.rad(6), math.rad(-10))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(32 + math.max(0, sSin) * 26), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-10), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-12 - 4 * moveBlend), -sSin * math.rad(9), math.rad(sSin * 3))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(10) + aimPitch * 0.3, sSin * math.rad(7) + aimYaw * 0.5, 0)

		elseif combatStyle == "Shield" then
			applyDirectionalLegs(0.06, 5, elapsed)
			local rShX = 44 + sCos2 * 3.5
			local rElbX = 34
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(54), math.rad(36), math.rad(-8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(44), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-42), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(-6), math.rad(8))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + rElbX) - 10), math.rad(6), 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-8), math.rad(-12) - sSin * math.rad(4), 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(6) + aimPitch * 0.3, math.rad(12) + aimYaw * 0.5, 0)

		elseif combatStyle == "Rifle" or combatStyle == "Pistol" then
			-- APPROVED LOW-READY PATROL WALK (~31° downward barrel across chest matching user reference!)
			-- Smoothly raises up to dead-level tactical combat aim while engaging!
			applyDirectionalLegs(0.06, 5, elapsed)
			local figX = sSin * 4.0 * moveBlend
			local figY = sCos2 * 2.8 * moveBlend
			local aimBlend = if inCombatRecent then 1 else 0
			local rShX = lerpNum(14, 44, aimBlend) + figY
			local rElbX = lerpNum(78, 62, aimBlend)
			local wriPitch = lerpNum(-92 - 42, -106 + 8, aimBlend)
			local waistYaw = lerpNum(-24, -26, aimBlend)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-8 - 3 * moveBlend), math.rad(waistYaw) - sSin * math.rad(5) + aimYaw * 0.25 * aimBlend, math.rad(sSin * 2.5))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(6) + aimPitch * 0.4, math.rad(-waistYaw) + sSin * math.rad(4) + aimYaw * 0.55, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(16 + figX * 0.4), math.rad(lerpNum(-26, -22, aimBlend)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(wriPitch), math.rad(32), math.rad(-8))
			lockLeftHandToRightProp(
				Vector3.new(0, -0.02, if combatStyle == "Pistol" then -0.18 else -0.82) * st.Scale,
				Vector3.new(-0.55, -0.55, 0.65).Unit,
				CFrame.Angles(math.rad(lerpNum(24, 46, aimBlend)), math.rad(34), math.rad(-8)),
				CFrame.Angles(math.rad(52), 0, 0)
			)

		elseif combatStyle == "Melee" then
			applyDirectionalLegs(0.06, 6, elapsed)
			local rShX = -8 - sSin * 18 * moveBlend
			local rElbX = 30
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), 0, math.rad(10))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + rElbX) - 28), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(armSwing, 0, math.rad(-8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(28 + math.max(0, sSin) * 24), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-8), -sSin * math.rad(8), math.rad(sSin * 2.5))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(6), sSin * math.rad(6) + aimYaw * 0.45, 0)

		else
			-- Upgraded 4-Phase Biomechanical Urban Stride for restaurant customers & unarmed staff!
			local p01 = (st.StridePhase / (math.pi * 2)) % 1
			local w = p01 * math.pi * 2
			local spdBlend = math.clamp((st.SmoothSpeed - 0.4) / 6.5, 0, 1)
			local lHipD, lKneeD, lAnkD = sample4PhaseLeg(p01, 0.96, spdBlend)
			local rHipD, rKneeD, rAnkD = sample4PhaseLeg(p01 + 0.5, 0.96, spdBlend)

			local hipRise = (-math.cos(2 * (w - 0.58)) * 0.075 + 0.015) * spdBlend * st.Scale
			local latShift = -math.sin(w - 0.12) * 0.12 * spdBlend * st.Scale
			local hipRollD = -math.sin(w - 0.18) * 4.4 * spdBlend
			local hipYawD = -math.cos(w) * 9.0 * spdBlend

			local lSwing = -math.cos(w)
			local rSwing = math.cos(w)
			local lElbWave = -math.cos(w - 0.78)
			local rElbWave = math.cos(w - 0.78)
			local lWriWave = -math.cos(w - 1.22)
			local rWriWave = math.cos(w - 1.22)

			targetPoseScratch.Root = CFrame.new(latShift, hipRise, 0)
				* CFrame.Angles(math.rad(-2.4 * spdBlend), math.rad(hipYawD), math.rad(hipRollD))
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(lHipD), 0, math.rad(-2.5))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(rHipD), 0, math.rad(2.5))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(lKneeD), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(rKneeD), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(lAnkD), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(rAnkD), 0, 0)

			local lShX = (if lSwing > 0 then lSwing * 33 else lSwing * 25) * spdBlend
			local rShX = (if rSwing > 0 then rSwing * 33 else rSwing * 25) * spdBlend
			targetPoseScratch.LeftShoulder = CFrame.Angles(
				math.rad(lShX),
				math.rad((if lSwing > 0 then -lSwing * 7 else 2) * spdBlend),
				math.rad(-6.5 - math.max(0, -lSwing) * 3.5 * spdBlend)
			)
			targetPoseScratch.RightShoulder = CFrame.Angles(
				math.rad(rShX),
				math.rad((if rSwing > 0 then rSwing * 7 else -2) * spdBlend),
				math.rad(6.5 + math.max(0, -rSwing) * 3.5 * spdBlend)
			)
			targetPoseScratch.LeftElbow = CFrame.Angles(
				math.rad(lerpNum(14, lerpNum(8, 42, (lElbWave + 1) * 0.5), spdBlend)),
				math.rad((if lSwing > 0 then -lSwing * 6 else 0) * spdBlend),
				0
			)
			targetPoseScratch.RightElbow = CFrame.Angles(
				math.rad(lerpNum(14, lerpNum(8, 42, (rElbWave + 1) * 0.5), spdBlend)),
				math.rad((if rSwing > 0 then rSwing * 6 else 0) * spdBlend),
				0
			)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(lerpNum(-13, 11, (lWriWave + 1) * 0.5) * spdBlend), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(lerpNum(-13, 11, (rWriWave + 1) * 0.5) * spdBlend), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(
				math.rad(-4.0 * spdBlend),
				math.rad(-hipYawD * 1.15) + aimYaw * 0.22,
				math.rad(-hipRollD * 0.82)
			)
			targetPoseScratch.Neck = CFrame.Angles(
				math.rad(1.5 * spdBlend) + aimPitch * 0.35,
				math.rad(hipYawD * 0.32) + aimYaw * 0.65,
				math.rad(-hipRollD * 0.25)
			)
		end

	-- ------------------------------------------------------------------------
	-- BRANCH E: LIVING BREATHING IDLE STANCES
	-- ------------------------------------------------------------------------
	else
		local breath = math.sin(elapsed * 2.1 + st.PhaseSeed)
		local scan = math.sin(elapsed * 0.78 + st.PhaseSeed * 1.3)
		if combatStyle == "Katana" then
			-- Chudan-no-Kamae Breathing Guard (Two-Hand IK!)
			applyDirectionalLegs(0.08, 6, elapsed)
			local rShX = 28 + breath * 2.0
			local rElbX = 68
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-6 + breath * 1.4), math.rad(-16) + aimYaw * 0.35, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(4) + aimPitch * 0.4, math.rad(16) + aimYaw * 0.55 + scan * math.rad(8), 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(24), math.rad(-24))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + rElbX) + 26), math.rad(16), math.rad(-6))
			lockLeftHandToRightProp(
				Vector3.new(0, 0.02, 0.24) * st.Scale,
				Vector3.new(-0.72, -0.35, 0.60).Unit,
				CFrame.Angles(math.rad(42 + breath * 2.0), math.rad(34), math.rad(-12)),
				CFrame.Angles(math.rad(50), 0, 0)
			)
		elseif combatStyle == "DualNinja" then
			applyDirectionalLegs(0.22, 12, elapsed)
			local rShX = 40 + breath * 2.6
			local rElbX = 46
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(-14), math.rad(18))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + rElbX) + 14), math.rad(8), 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-22 + breath * 2.6), math.rad(8), math.rad(-22))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(52), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-24), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-14 + breath * 1.8), math.rad(12) + aimYaw * 0.3, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(12) + aimPitch * 0.4, math.rad(-12) + aimYaw * 0.55 + scan * math.rad(10), 0)
		elseif combatStyle == "Shield" then
			applyDirectionalLegs(0.06, 5, elapsed)
			local rShX = 44 + breath * 2.0
			local rElbX = 32
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(56 + breath * 1.8), math.rad(38), math.rad(-10))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(46), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-42), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(-8), math.rad(6))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-(rShX + rElbX) - 8), math.rad(8), 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-4 + breath * 1.3), math.rad(-16) + aimYaw * 0.3, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(3) + aimPitch * 0.4, math.rad(16) + aimYaw * 0.55 + scan * math.rad(8), 0)
		elseif combatStyle == "Rifle" or combatStyle == "Pistol" then
			-- Low-Ready Idle (or Level Aim when recently engaged!) with 2-Bone IK Foregrip Lock
			applyDirectionalLegs(0.05, 4, elapsed)
			local aimBlend = if inCombatRecent then 1 else 0
			local rShX = lerpNum(14, 46, aimBlend) + breath * 1.8
			local rElbX = lerpNum(78, 62, aimBlend)
			local wriPitch = lerpNum(-92 - 42, -108 + 8, aimBlend)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-5 + breath * 1.3), math.rad(-24) + aimYaw * 0.35, 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(4) + aimPitch * 0.4, math.rad(24) + aimYaw * 0.55 + scan * math.rad(9 * (1 - aimBlend)), 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad(16), math.rad(lerpNum(-26, -22, aimBlend)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(rElbX), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(wriPitch), math.rad(30), math.rad(-8))
			lockLeftHandToRightProp(
				Vector3.new(0, -0.02, if combatStyle == "Pistol" then -0.18 else -0.82) * st.Scale,
				Vector3.new(-0.55, -0.58, 0.60).Unit,
				CFrame.Angles(math.rad(lerpNum(26, 46, aimBlend) + breath * 1.8), math.rad(34), math.rad(-8)),
				CFrame.Angles(math.rad(52), 0, 0)
			)
		else
			-- Relaxed contrapposto weight-shift idle breathing & subtle stance sway
			local sw = math.sin(elapsed * 1.45 + st.PhaseSeed)
			targetPoseScratch.Root = CFrame.new((0.04 + sw * 0.04) * st.Scale, breath * 0.024 * st.Scale, 0)
				* CFrame.Angles(0, math.rad(6 - sw * 2.5), math.rad(-2.2 + sw * 2.0))
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(5), 0, math.rad(-4))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(-4), 0, math.rad(4))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-8), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-6), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(4), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(4), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(4), 0, math.rad(-6 - breath * 1.5))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(6), 0, math.rad(6 + breath * 1.5))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(16), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(18), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-4), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-4), 0, 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-1.5 + breath * 1.6), math.rad(-5 + sw * 2) + aimYaw * 0.2, math.rad(1.8 - sw * 1.6))
			targetPoseScratch.Neck = CFrame.Angles(aimPitch * 0.35, aimYaw * 0.55 + scan * math.rad(9), 0)
		end
	end

	applyScratchDamped(m, blendAlpha)
end

-- ============================================================================
-- 2. CROWD CITIZENS (Urban & Central Plaza — 4-Phase Biomechanical Gait,
--    4 Urban Personalities, Corner Look-Ahead Banking, Cushioned Stop-Go,
--    2-Stage Gunshot Flinch Duck & Athletic Pumping Panic Sprint!)
-- ============================================================================
function NPCAnimationEngine.StepCitizen(
	model: Model,
	mode: "Walk" | "Idle" | "Panic" | "Nervous",
	walkPhase: number,
	panicStartAt: number,
	weaveSeed: number,
	now: number,
	dt: number,
	camPos: Vector3,
	frameCounter: number,
	personality: string?,
	turnBank: number?,
	speedFrac: number?
): number
	local st = NPCAnimationEngine.GetOrCacheRig(model)
	if not st or not st.IsR15 then
		return 0
	end

	local shouldStep, isFullLOD = NPCAnimationEngine.ShouldUpdateLOD(st, camPos, frameCounter)
	if not shouldStep then
		return 0
	end

	local style = personality
	if not style or style == "" then
		local attr = model:GetAttribute("WalkPersonality")
		style = if typeof(attr) == "string" and attr ~= "" then attr else "UrbanStride"
	end

	-- Hide handheld smartphone during panic/nervous states, show cleanly during calm walk/idle
	setCitizenPhoneVisible(st, style == "PhoneStroll" and (mode == "Walk" or mode == "Idle"))

	local bankAlpha = 1 - math.exp(-10 * dt)
	local targetBank = if mode == "Walk" then math.clamp(turnBank or 0, -1, 1) else 0
	st.SmoothTurnBank = lerpNum(st.SmoothTurnBank, targetBank, bankAlpha)

	local targetSpd = if speedFrac ~= nil
		then math.clamp(speedFrac, 0, 1.2)
		elseif mode == "Walk" then 1
		else 0
	st.SmoothSpeedFrac = lerpNum(st.SmoothSpeedFrac, targetSpd, 1 - math.exp(-12 * dt))

	resetScratch()
	local m = st.Motors
	local aimYaw, aimPitch = 0, 0
	if isFullLOD and (mode == "Walk" or mode == "Idle") then
		aimYaw, aimPitch = computeLookAtLocalPlayer(st, 28, dt)
	end

	local dampRate = 14
	local rootBobY = 0

	if mode == "Panic" then
		local panicElapsed = math.max(0, now - panicStartAt)
		if panicElapsed < 0.58 then
			-- Stage 1: Violent 2-stage gunshot startle duck + head-shield -> coil to bolt!
			dampRate = 24
			local su = panicElapsed / 0.58
			if su < 0.48 then
				local j = easeOutCubic(su / 0.48)
				rootBobY = -0.45 * j * st.Scale
				targetPoseScratch.Root = CFrame.new(-0.08 * j * st.Scale, 0, 0.22 * j * st.Scale) * CFrame.Angles(math.rad(-12 * j), math.rad(18 * j), math.rad(-6 * j))
				targetPoseScratch.Waist = CFrame.Angles(math.rad(-24 * j), math.rad(16 * j), math.rad(-6 * j))
				targetPoseScratch.Neck = CFrame.Angles(math.rad(14 * j), math.rad(-44 * j), math.rad(8 * j))
				targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(96 * j), math.rad(-16 * j), math.rad(-24 * j))
				targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(86 * j), math.rad(-42 * j), 0)
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(102 * j), math.rad(16 * j), math.rad(24 * j))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(86 * j), math.rad(42 * j), 0)
				targetPoseScratch.LeftHip = CFrame.Angles(math.rad(44 * j), 0, math.rad(-8 * j))
				targetPoseScratch.RightHip = CFrame.Angles(math.rad(38 * j), 0, math.rad(8 * j))
				targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-68 * j), 0, 0)
				targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-62 * j), 0, 0)
				targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(24 * j), 0, 0)
				targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(24 * j), 0, 0)
			else
				local k = easeInOutCubic((su - 0.48) / 0.52)
				rootBobY = lerpNum(-0.45, -0.18, k) * st.Scale
				targetPoseScratch.Root = CFrame.Angles(math.rad(lerpNum(-12, -14, k)), math.rad(lerpNum(18, -6, k)), 0)
				targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(-24, -18, k)), math.rad(lerpNum(16, 6, k)), 0)
				targetPoseScratch.Neck = CFrame.Angles(math.rad(12), math.rad(lerpNum(-44, 0, k)), 0)
				targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(96, 54, k)), 0, math.rad(-14))
				targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(84), 0, 0)
				targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(102, -34, k)), 0, math.rad(14))
				targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(86, 64, k)), 0, 0)
				targetPoseScratch.LeftHip = CFrame.Angles(math.rad(lerpNum(44, 34, k)), 0, math.rad(-4))
				targetPoseScratch.RightHip = CFrame.Angles(math.rad(lerpNum(38, -28, k)), 0, math.rad(4))
				targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(lerpNum(-68, -28, k)), 0, 0)
				targetPoseScratch.RightKnee = CFrame.Angles(math.rad(lerpNum(-62, -44, k)), 0, 0)
			end
		else
			-- Stage 2: Athletic pumping panic sprint + periodic mid-run cower duck & over-shoulder head-shield!
			dampRate = 20
			local cs = math.cos(walkPhase)
			local sn = math.sin(walkPhase)
			local duckCycle = (panicElapsed + weaveSeed * 0.5) % 2.95
			local duck = if duckCycle >= 1.45 and duckCycle < 2.35
				then math.sin(((duckCycle - 1.45) / 0.90) * math.pi)
				else 0

			rootBobY = (math.abs(sn) * 0.22 - 0.24 * duck) * st.Scale
			local legSwing = cs * math.rad(54)
			targetPoseScratch.Root = CFrame.Angles(math.rad(-14 - 4 * duck), math.rad(-cs * 12), math.rad(cs * 5))
			targetPoseScratch.LeftHip = CFrame.Angles(legSwing + math.rad(8 * duck), 0, math.rad(-3))
			targetPoseScratch.RightHip = CFrame.Angles(-legSwing + math.rad(8 * duck), 0, math.rad(3))
			targetPoseScratch.LeftKnee = CFrame.Angles(-math.rad(12 + math.max(0, sn) * 62 + 16 * duck), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(-math.rad(12 + math.max(0, -sn) * 62 + 16 * duck), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(math.max(0, cs) * 20 - math.max(0, sn) * 18), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(math.max(0, -cs) * 20 - math.max(0, -sn) * 18), 0, 0)

			-- Vigorous chest-clear bent-arm sprinter pumping (+66° fwd <-> -44° back)
			local lPumpX = lerpNum(-44, 66, (-cs + 1) * 0.5)
			local lElbX = lerpNum(60, 90, (-cs + 1) * 0.5)
			local rPumpX = lerpNum(-44, 66, (cs + 1) * 0.5)
			local rElbX = lerpNum(60, 90, (cs + 1) * 0.5)

			targetPoseScratch.Waist = CFrame.Angles(math.rad(-16 - 16 * duck), math.rad(cs * 15 + 16 * duck), math.rad(-cs * 4 - 6 * duck))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(12 + 12 * duck), math.rad(-cs * 6 + 62 * duck), math.rad(10 * duck))
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lPumpX), 0, math.rad(-12 - 4 * duck))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lElbX), 0, 0)
			-- During mid-sprint duck, right arm breaks pump to frantically shield head/temple!
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(rPumpX, 126, duck)), math.rad(16 * duck), math.rad(lerpNum(12, 30, duck)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(rElbX, 92, duck)), math.rad(46 * duck), 0)
		end

	elseif mode == "Nervous" then
		-- Shaky crouched recovery looking rapidly left/right over shoulders
		dampRate = 14
		local shiver = math.sin(now * 16 + weaveSeed) * 2.2
		local scanYaw = math.sin(now * 4.2 + weaveSeed) * 44
		rootBobY = -0.10 * st.Scale
		targetPoseScratch.Root = CFrame.Angles(math.rad(-4), math.rad(shiver * 0.8), 0)
		targetPoseScratch.LeftHip = CFrame.Angles(math.rad(14), 0, math.rad(-5))
		targetPoseScratch.RightHip = CFrame.Angles(math.rad(-10), 0, math.rad(5))
		targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-22), 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-18), 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(8), 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(8), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-12), math.rad(scanYaw * 0.28 + shiver), 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(6), math.rad(scanYaw * 0.72), 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(54 + shiver), math.rad(-10), math.rad(-16))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(76), math.rad(-20), 0)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(58 - shiver), math.rad(10), math.rad(16))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(78), math.rad(20), 0)

	elseif mode == "Walk" then
		-- Upgraded 4-Phase Biomechanical Walk with 4 Street Personalities,
		-- Contrapposto Hip Weight Transfer, Lagged Wrists & Look-Ahead Corner Banking!
		local spdF = math.clamp(st.SmoothSpeedFrac, 0.12, 1.15)
		local gaitBlend = math.clamp(spdF, 0, 1)
		local bank = st.SmoothTurnBank * gaitBlend
		local p01 = (walkPhase / (math.pi * 2)) % 1
		local w = p01 * math.pi * 2

		local isPockets = (style == "CasualPockets")
		local isPhone = (style == "PhoneStroll")
		local isBrisk = (style == "BriskCommuter")

		local strideScale = if isBrisk then 1.08 elseif isPockets or isPhone then 0.90 else 0.98
		local lateralSway = if isPockets then 0.155 elseif isPhone then 0.115 elseif isBrisk then 0.115 else 0.135
		local hipDropDeg = if isPockets then 5.4 elseif isPhone then 4.2 elseif isBrisk then 4.8 else 4.6
		local torsoLeanDeg = if isBrisk then 7.6 elseif isPockets then -1.2 elseif isPhone then 4.4 else 5.0
		-- Subtle forward-lean step-off launch boost while accelerating from a stop!
		local launchImpulse = math.clamp(spdF * (1 - math.min(spdF, 1)) * 4, 0, 1)
		local totalLean = torsoLeanDeg * gaitBlend + 4.5 * launchImpulse

		dampRate = if isBrisk then 16 else 14

		-- 4-Phase Biomechanical Legs (Heel-Strike -> Weight-Catch -> Mid-Stance Vault -> Toe-Off -> Swing)
		local lHipD, lKneeD, lAnkD = sample4PhaseLeg(p01, strideScale, gaitBlend)
		local rHipD, rKneeD, rAnkD = sample4PhaseLeg(p01 + 0.5, strideScale, gaitBlend)

		-- Two-harmonic vertical pelvis curve (lowest right after heel-strike catch, highest at mid-stance vault!)
		rootBobY = ((-math.cos(2 * (w - 0.58)) * 0.082 + 0.015) * gaitBlend - 0.045 * launchImpulse) * st.Scale
		-- Contrapposto lateral hip shift over stance foot + unsupported swinging hip dip!
		local latShift = -math.sin(w - 0.12) * lateralSway * gaitBlend * st.Scale
		local hipRollDeg = -math.sin(w - 0.18) * hipDropDeg * gaitBlend
		local hipYawDeg = -math.cos(w) * 9.5 * strideScale * gaitBlend

		targetPoseScratch.Root = CFrame.new(latShift, 0, -0.08 * launchImpulse * st.Scale)
			* CFrame.Angles(math.rad(-totalLean * 0.45), math.rad(hipYawDeg + bank * 10), math.rad(hipRollDeg + bank * 5.2))
		targetPoseScratch.LeftHip = CFrame.Angles(math.rad(lHipD), math.rad(bank * 6), math.rad(-2.5))
		targetPoseScratch.RightHip = CFrame.Angles(math.rad(rHipD), math.rad(bank * 6), math.rad(2.5))
		targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(lKneeD), 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(math.rad(rKneeD), 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(lAnkD), 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(rAnkD), 0, 0)

		-- Contra-lateral shoulder/elbow/wrist phase waves (45° forearm lag, 70° wrist lag!)
		local lSwing = -math.cos(w)
		local rSwing = math.cos(w)
		local lElbWave = -math.cos(w - 0.78)
		local rElbWave = math.cos(w - 0.78)
		local lWriWave = -math.cos(w - 1.22)
		local rWriWave = math.cos(w - 1.22)

		if isPockets then
			-- Personality 2: Casual Hands-in-Pockets Swagger + Window-Shopping Glances!
			local stepJostle = math.sin(2 * w) * 2.8 * gaitBlend
			local shopLook = math.sin(now * 0.72 + weaveSeed) * math.rad(22)
			local useShop = if math.abs(aimYaw) < 0.05 then shopLook else 0

			targetPoseScratch.Waist = CFrame.Angles(
				math.rad(-1.0 * gaitBlend),
				math.rad(-hipYawDeg * 0.95 + bank * 12) + aimYaw * 0.22 + useShop * 0.25,
				math.rad(-hipRollDeg * 0.78 + bank * 6.0)
			)
			targetPoseScratch.Neck = CFrame.Angles(
				math.rad(2.0) + aimPitch * 0.40,
				math.rad(hipYawDeg * 0.25 + bank * 28) + aimYaw * 0.72 + useShop * 0.75,
				math.rad(-hipRollDeg * 0.25 - bank * 3.8)
			)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-14 - stepJostle * 0.6), 0, math.rad(-8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(54 + stepJostle * 0.8), math.rad(-14), math.rad(38))
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-10), 0, math.rad(10))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(-14 + stepJostle * 0.6), 0, math.rad(8))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(54 - stepJostle * 0.8), math.rad(14), math.rad(-38))
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-10), 0, math.rad(-10))

		elseif isPhone then
			-- Personality 3: Stabilized Phone-in-Hand Stroll (glances between glowing screen & street ahead!)
			local gazeCyc = (now + weaveSeed * 1.1) % 4.6
			local lookPhone = if gazeCyc < 2.8
				then 1
				elseif gazeCyc < 3.2 then 1 - easeInOutCubic((gazeCyc - 2.8) / 0.4)
				elseif gazeCyc > 4.2 then easeInOutCubic((gazeCyc - 4.2) / 0.4)
				else 0
			-- Active stride counter-stabilization keeps smartphone steady in hand!
			local stab = math.cos(2 * (w - 0.58)) * 3.5 * gaitBlend

			targetPoseScratch.Waist = CFrame.Angles(
				math.rad(-(4.5 + 3.2 * lookPhone) * gaitBlend),
				math.rad(-hipYawDeg * 0.85 + 5 + bank * 11) + aimYaw * 0.16,
				math.rad(-hipRollDeg * 0.82 + bank * 5.8)
			)
			targetPoseScratch.Neck = CFrame.Angles(
				lerpNum(math.rad(2.5) + aimPitch * 0.35, math.rad(-20), lookPhone),
				lerpNum(math.rad(bank * 26) + aimYaw * 0.68, math.rad(-10), lookPhone),
				math.rad(-hipRollDeg * 0.2 + 3 * lookPhone - bank * 3.5)
			)
			-- Left arm swings free with 45° elbow lag & 70° wrist whip
			local lShX = (if lSwing > 0 then lSwing * 30 else lSwing * 24) * gaitBlend
			targetPoseScratch.LeftShoulder = CFrame.Angles(
				math.rad(lShX),
				math.rad((if lSwing > 0 then -lSwing * 7 else 2) * gaitBlend),
				math.rad(-7 - math.max(0, -lSwing) * 4 * gaitBlend)
			)
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(14, lerpNum(10, 40, (lElbWave + 1) * 0.5), gaitBlend)), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(lerpNum(-12, 10, (lWriWave + 1) * 0.5) * gaitBlend), 0, 0)
			-- Right arm holds phone steadily in front of chest
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(32 - stab), math.rad(20), math.rad(-6))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(82 + stab * 1.1), math.rad(40), 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-14), math.rad(10), math.rad(-12))

		elseif isBrisk then
			-- Personality 4: Brisk Commuter Stride (energetic bent-arm pump & forward lean!)
			targetPoseScratch.Waist = CFrame.Angles(
				math.rad(-(7.0 * gaitBlend + 3.5 * launchImpulse)),
				math.rad(-hipYawDeg * 1.25 + bank * 13) + aimYaw * 0.18,
				math.rad(-hipRollDeg * 0.85 + bank * 6.8)
			)
			targetPoseScratch.Neck = CFrame.Angles(
				math.rad(4.5 * gaitBlend) + aimPitch * 0.35,
				math.rad(hipYawDeg * 0.35 + bank * 30) + aimYaw * 0.68,
				math.rad(-hipRollDeg * 0.22 - bank * 4.2)
			)
			local lShX = (if lSwing > 0 then lSwing * 42 else lSwing * 30) * gaitBlend
			local rShX = (if rSwing > 0 then rSwing * 42 else rSwing * 30) * gaitBlend
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lShX), math.rad((if lSwing > 0 then -lSwing * 8 else 0) * gaitBlend), math.rad(-9))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(rShX), math.rad((if rSwing > 0 then rSwing * 8 else 0) * gaitBlend), math.rad(9))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(22, lerpNum(38, 68, (lElbWave + 1) * 0.5), gaitBlend)), 0, 0)
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(22, lerpNum(38, 68, (rElbWave + 1) * 0.5), gaitBlend)), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(lerpNum(-8, 10, (lElbWave + 1) * 0.5) * gaitBlend), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(lerpNum(-8, 10, (rElbWave + 1) * 0.5) * gaitBlend), 0, 0)

		else
			-- Personality 1: Signature Urban Stride (full 45° elbow lag & 70° wrist whip + organic glances!)
			local streetGlance = math.sin(now * 0.85 + weaveSeed) * math.rad(13)
			local useGlance = if math.abs(aimYaw) < 0.05 then streetGlance else 0

			targetPoseScratch.Waist = CFrame.Angles(
				math.rad(-(4.2 * gaitBlend + 3.0 * launchImpulse)),
				math.rad(-hipYawDeg * 1.18 + bank * 13) + aimYaw * 0.22,
				math.rad(-hipRollDeg * 0.82 + bank * 6.5)
			)
			targetPoseScratch.Neck = CFrame.Angles(
				math.rad(1.8 * gaitBlend) + aimPitch * 0.40,
				math.rad(hipYawDeg * 0.32 + bank * 28) + aimYaw * 0.72 + useGlance,
				math.rad(-hipRollDeg * 0.25 - bank * 4.0)
			)
			local lShX = (if lSwing > 0 then lSwing * 34 else lSwing * 26) * gaitBlend
			local rShX = (if rSwing > 0 then rSwing * 34 else rSwing * 26) * gaitBlend
			targetPoseScratch.LeftShoulder = CFrame.Angles(
				math.rad(lShX),
				math.rad((if lSwing > 0 then -lSwing * 8 else 2) * gaitBlend),
				math.rad(-7 - math.max(0, -lSwing) * 4 * gaitBlend)
			)
			targetPoseScratch.RightShoulder = CFrame.Angles(
				math.rad(rShX),
				math.rad((if rSwing > 0 then rSwing * 8 else -2) * gaitBlend),
				math.rad(7 + math.max(0, -rSwing) * 4 * gaitBlend)
			)
			targetPoseScratch.LeftElbow = CFrame.Angles(
				math.rad(lerpNum(14, lerpNum(8, 42, (lElbWave + 1) * 0.5), gaitBlend)),
				math.rad((if lSwing > 0 then -lSwing * 7 else 0) * gaitBlend),
				0
			)
			targetPoseScratch.RightElbow = CFrame.Angles(
				math.rad(lerpNum(14, lerpNum(8, 42, (rElbWave + 1) * 0.5), gaitBlend)),
				math.rad((if rSwing > 0 then rSwing * 7 else 0) * gaitBlend),
				0
			)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(lerpNum(-14, 12, (lWriWave + 1) * 0.5) * gaitBlend), 0, 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(lerpNum(-14, 12, (rWriWave + 1) * 0.5) * gaitBlend), 0, 0)
		end

	else
		-- Cushioned Contrapposto Weight-Shift Idle (personality-aware: Pockets, Phone, or Watch Check!)
		dampRate = 8.5
		local sw = math.sin(now * 1.65 + weaveSeed)
		local br = math.sin(now * 2.4 + weaveSeed)
		local isPockets = (style == "CasualPockets")
		local isPhone = (style == "PhoneStroll")

		rootBobY = br * 0.025 * st.Scale
		targetPoseScratch.Root = CFrame.new((-0.055 + sw * 0.05) * st.Scale, 0, 0)
			* CFrame.Angles(0, math.rad(8 - sw * 3), math.rad(-3.0 + sw * 2.4))
		targetPoseScratch.LeftHip = CFrame.Angles(math.rad(6), 0, math.rad(-4.5))
		targetPoseScratch.RightHip = CFrame.Angles(math.rad(-4), 0, math.rad(4.5))
		targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-8), 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-6), 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(4), 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(4), 0, 0)

		if isPockets then
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-1.0 - br * 1.4), math.rad(-6 + sw * 2.5) + aimYaw * 0.22, math.rad(2.4 - sw * 2.0))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(2) + aimPitch * 0.4, aimYaw * 0.65 + math.sin(now * 0.95 + weaveSeed) * math.rad(18), 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-14), 0, math.rad(-8))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(54), math.rad(-14), math.rad(38))
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-10), 0, math.rad(10))
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(-14), 0, math.rad(8))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(54), math.rad(14), math.rad(-38))
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-10), 0, math.rad(-10))
		elseif isPhone then
			local gazeCyc = (now + weaveSeed * 1.1) % 4.6
			local lookPhone = if gazeCyc < 3.1 then 1 elseif gazeCyc < 3.5 then 1 - easeInOutCubic((gazeCyc - 3.1) / 0.4) elseif gazeCyc > 4.2 then easeInOutCubic((gazeCyc - 4.2) / 0.4) else 0
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-3.5 - 3.0 * lookPhone - br * 1.4), math.rad(-4 + sw * 2) + aimYaw * 0.18, math.rad(2.2 - sw * 1.8))
			targetPoseScratch.Neck = CFrame.Angles(
				lerpNum(aimPitch * 0.35, math.rad(-19), lookPhone),
				lerpNum(aimYaw * 0.60 + math.sin(now * 1.1 + weaveSeed) * math.rad(12), math.rad(-10), lookPhone),
				math.rad(3 * lookPhone)
			)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(4), 0, math.rad(-7))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(18), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-4), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(32 + br * 1.5), math.rad(20), math.rad(-6))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(82 - br * 1.5), math.rad(40), 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-14), math.rad(10), math.rad(-12))
		else
			local watchCycle = (now + weaveSeed * 1.4) % 5.2
			local watchK = if watchCycle >= 1.2 and watchCycle < 3.4
				then math.sin(((watchCycle - 1.2) / 2.2) * math.pi)
				else 0

			targetPoseScratch.Waist = CFrame.Angles(math.rad(-2 - br * 1.8), math.rad(-6 + sw * 2) + aimYaw * 0.20, math.rad(2.4 - sw * 2.0))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-12 * watchK) + aimPitch * 0.4, math.rad(-14 * watchK) + aimYaw * 0.55 + math.sin(now * 1.1 + weaveSeed) * math.rad(12 * (1 - watchK)), math.rad(4 * watchK))
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(4), 0, math.rad(-7))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(18), 0, 0)
			targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-4), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(5, 34, watchK)), math.rad(12 * watchK), math.rad(lerpNum(7, 15, watchK)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(18, 86, watchK)), math.rad(36 * watchK), 0)
			targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-8 * watchK), 0, 0)
		end
	end

	local alpha = 1 - math.exp(-dampRate * dt)
	applyScratchDamped(m, alpha)
	return rootBobY
end

-- ============================================================================
-- 3. KITCHEN CHEFS & CASHIERS (Grounded Side-Step Legs + Smooth Damped Cooking!)
-- Replaces floating PivotTo hopping with true 15-joint leg footwork & wrist flicks!
-- ============================================================================
function NPCAnimationEngine.StepChef(
	model: Model,
	chefIndex: number,
	dt: number,
	elapsed: number,
	camPos: Vector3,
	frameCounter: number
): ()
	if not model.PrimaryPart then
		return
	end
	local st = NPCAnimationEngine.GetOrCacheRig(model)
	if not st then
		-- Legacy non-R15 block fallback (ProChef without template): gentle grounded sway, no bouncy hopping!
		local basePiv = model:GetAttribute("_ChefBaseCF")
		if typeof(basePiv) ~= "CFrame" then
			basePiv = model:GetPivot()
			model:SetAttribute("_ChefBaseCF", basePiv)
		end
		local isMaster = (model.Name == "MasterProChef_NPC")
		local ph = elapsed * (if isMaster then 2.2 else 1.6) + chefIndex * 1.3
		local slideX = if isMaster then math.sin(ph * 0.65) * 4.8 else math.sin(ph * 0.5) * 1.1
		local turnYaw = math.cos(ph * 0.65) * math.rad(if isMaster then 22 else 10)
		model:PivotTo((basePiv :: CFrame) * CFrame.new(slideX, 0, 0) * CFrame.Angles(0, turnYaw, 0))
		return
	end

	if not st.ChefBasePivot then
		st.ChefBasePivot = model:GetPivot()
	end
	local basePiv = st.ChefBasePivot :: CFrame

	local shouldStep, isFullLOD = NPCAnimationEngine.ShouldUpdateLOD(st, camPos, frameCounter)
	if not shouldStep then
		return
	end

	local isMaster = (model.Name == "MasterProChef_NPC")
	local actionAttr = model:GetAttribute("ChefAction")
	local action = if typeof(actionAttr) == "string" and actionAttr ~= ""
		then actionAttr
		elseif isMaster then "TossingPan"
		else "Searing"
	local idx = tonumber(model:GetAttribute("ChefIndex")) or chefIndex
	local seed = idx * 1.45

	-- Smooth client-damped station-to-station offsets driven by server ChefOffsetX/Z/TargetYaw attributes!
	local rawOffX = tonumber(model:GetAttribute("ChefOffsetX")) or 0
	local rawOffZ = tonumber(model:GetAttribute("ChefOffsetZ")) or 0
	local rawYaw = tonumber(model:GetAttribute("ChefTargetYaw")) or 0
	if action == "RaidDuck" then
		rawOffX = 0
		rawOffZ = 0
		rawYaw = 0
	end
	local offAlpha = 1 - math.exp(-5.5 * dt)
	local prevOffX = st.ChefSmoothOffX
	st.ChefSmoothOffX = lerpNum(st.ChefSmoothOffX, rawOffX, offAlpha)
	st.ChefSmoothOffZ = lerpNum(st.ChefSmoothOffZ, rawOffZ, offAlpha)
	st.ChefSmoothYaw = lerpNum(st.ChefSmoothYaw, rawYaw, offAlpha)
	local stationVelX = if dt > 1e-4 then (st.ChefSmoothOffX - prevOffX) / dt else 0

	-- Tighter, non-overlapping hustle envelope so MasterProChef never clips CrewChef_1/2!
	local hustleAmp = if action == "RaidDuck"
		then 0
		elseif action == "IdleWatch" then 0.20
		elseif action == "Cashier" then 0.45
		elseif isMaster then 1.15
		elseif action == "Plating" then 0.85
		else 0.65
	local hustleFreq = if isMaster then 1.20 elseif action == "Plating" then 0.90 elseif action == "IdleWatch" then 0.55 else 0.80
	local hustleArg = elapsed * hustleFreq + seed
	local hustleX = math.sin(hustleArg) * hustleAmp
	local hustleVelX = math.cos(hustleArg) * hustleAmp * hustleFreq + stationVelX
	local hustleSpeed = math.abs(hustleVelX)
	local turnYaw = st.ChefSmoothYaw + math.clamp(-hustleVelX * 0.06, math.rad(-24), math.rad(24))

	-- Keep feet planted cleanly on the tile floor (ZERO artificial PivotTo Y bounce!)
	model:PivotTo(basePiv * CFrame.new(st.ChefSmoothOffX + hustleX, 0, st.ChefSmoothOffZ) * CFrame.Angles(0, turnYaw, 0))

	if not st.IsR15 then
		return
	end

	resetScratch()

	-- Special emergency cover pose during Night Mafia Raids (stays strictly behind own station!)
	if action == "RaidDuck" then
		local shiver = math.sin(elapsed * 18.0 + seed) * 1.4
		local peek = math.max(0, math.sin(elapsed * 0.9 + seed) - 0.65) / 0.35
		targetPoseScratch.Root = CFrame.new(0, -1.24 * st.Scale, 0) * CFrame.Angles(math.rad(-8), 0, 0)
		targetPoseScratch.LeftHip = CFrame.Angles(math.rad(76), 0, math.rad(-7))
		targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-116), 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(34), 0, 0)
		targetPoseScratch.RightHip = CFrame.Angles(math.rad(66), 0, math.rad(7))
		targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-106), 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(30), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-36 + peek * 12), 0, math.rad(shiver))
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(112 - peek * 10), math.rad(18), math.rad(-18))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(104), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-22), 0, 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(112 - peek * 10), math.rad(-18), math.rad(18))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(104), 0, 0)
		targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-22), 0, 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-18 + peek * 18), math.rad(peek * math.sin(elapsed * 1.3 + seed) * 26), 0)
		local alpha = 1 - math.exp(-14 * dt)
		applyScratchDamped(st.Motors, alpha)
		return
	end

	local stepRate = if hustleSpeed > 0.35 then math.clamp(hustleSpeed * 1.25, 4.5, 9.5) else 0
	st.ChefHustlePhase += dt * stepRate
	local stepBlend = math.clamp((hustleSpeed - 0.3) / 3.2, 0, 1)
	local sSin = math.sin(st.ChefHustlePhase)
	local sCos = math.cos(st.ChefHustlePhase)

	-- Grounded lateral step footwork (feet actually step cleanly as the chef hustles along the line!)
	if stepBlend > 0.05 then
		local lStepX = sSin * math.rad(18 * stepBlend)
		local rStepX = -sSin * math.rad(18 * stepBlend)
		local lAbd = math.rad(-3) - math.max(0, sSin) * math.rad(14 * stepBlend)
		local rAbd = math.rad(3) + math.max(0, -sSin) * math.rad(14 * stepBlend)
		local bobY = math.abs(sCos) * 0.08 * stepBlend * st.Scale
		targetPoseScratch.Root = CFrame.new(0, bobY, 0) * CFrame.Angles(math.rad(-3 * stepBlend), sSin * math.rad(6 * stepBlend), math.clamp(-hustleVelX * 0.015, -0.08, 0.08))
		targetPoseScratch.LeftHip = CFrame.Angles(lStepX, 0, lAbd)
		targetPoseScratch.RightHip = CFrame.Angles(rStepX, 0, rAbd)
		targetPoseScratch.LeftKnee = CFrame.Angles(-math.rad(8 + math.max(0, sCos) * 32 * stepBlend), 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(-math.rad(8 + math.max(0, -sCos) * 32 * stepBlend), 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(math.max(0, sSin) * 12 * stepBlend), 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(math.max(0, -sSin) * 12 * stepBlend), 0, 0)
	else
		local sw = math.sin(elapsed * 1.8 + seed)
		targetPoseScratch.Root = CFrame.new(sw * 0.04 * st.Scale, math.sin(elapsed * 2.4 + seed) * 0.02 * st.Scale, 0) * CFrame.Angles(0, math.rad(sw * 3), 0)
		targetPoseScratch.LeftHip = CFrame.Angles(math.rad(6), 0, math.rad(-4))
		targetPoseScratch.RightHip = CFrame.Angles(math.rad(-4), 0, math.rad(4))
		targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-10), 0, 0)
		targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-8), 0, 0)
		targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(4), 0, 0)
		targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(4), 0, 0)
	end

	local aimYaw, aimPitch = 0, 0
	if isFullLOD and (action == "Cashier" or action == "Plating" or action == "IdleWatch") then
		aimYaw, aimPitch = computeLookAtLocalPlayer(st, 22, dt)
	end

	-- Expressive damped upper-body culinary & cashier choreography (including wrists!)
	if action == "IdleWatch" then
		-- Calm standby stance when kitchen has no active tickets (no fake nonstop tossing!)
		local breathe = math.sin(elapsed * 2.0 + seed)
		local wipe = math.max(0, math.sin(elapsed * 0.65 + seed) - 0.72) / 0.28
		local wipeMotion = math.sin(elapsed * 7.5 + seed) * wipe
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(16 + wipe * 12 + wipeMotion * 6), math.rad(-8 - wipe * 10), math.rad(8))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(34 + wipe * 20), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-12 + wipeMotion * 10), 0, 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(16 + wipe * 10), math.rad(8 + wipe * 10), math.rad(-8))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(34 + wipe * 16), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-2 + breathe * 1.5), math.sin(elapsed * 0.7 + seed) * math.rad(4) + aimYaw * 0.2, 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-2) + aimPitch * 0.3, math.sin(elapsed * 0.75 + seed) * math.rad(20) + aimYaw * 0.45, 0)
	elseif action == "TossingPan" then
		local toss = math.sin(elapsed * 5.6 + seed)
		local flick = math.max(0, toss)
		local wokFlip = math.max(0, math.sin(elapsed * 1.45 + seed) - 0.68) / 0.32
		local flipWhip = math.sin(wokFlip * math.pi)
		local sprinkle = math.sin(elapsed * 10.2 + seed)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(40 + flick * 30 + flipWhip * 24), math.rad(-6), math.rad(8))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(34 + flick * 32 + flipWhip * 28), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-26 + flick * 40 + flipWhip * 30), 0, math.rad(-8 * flick))
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(62 + sprinkle * 12), math.rad(14), math.rad(-12))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(56), 0, 0)
		targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-18 + sprinkle * 22), 0, math.rad(sprinkle * 16))
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-8 - flick * 4 - flipWhip * 6), math.sin(elapsed * 2.4 + seed) * math.rad(7), 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-14 + flick * 8 + flipWhip * 12), 0, 0)
	elseif action == "Chopping" then
		local chop = math.sin(elapsed * 12.2 + seed)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(46 + chop * 16), math.rad(-8), math.rad(8))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(46 + chop * 28), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-24 - chop * 28), 0, 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(46), math.rad(14), math.rad(-10))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(44), 0, 0)
		targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-16), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-11), math.sin(elapsed * 1.8 + seed) * math.rad(5), 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-18), 0, 0)
	elseif action == "Plating" then
		local sweep = math.sin(elapsed * 3.0 + seed)
		local bellTap = math.max(0, math.sin(elapsed * 1.2 + seed) - 0.78) / 0.22
		local tapSnap = math.sin(bellTap * math.pi)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(50), math.rad(sweep * 18), math.rad(8))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(46 + math.abs(sweep) * 16), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-18 + sweep * 14), 0, 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(48 + tapSnap * 24), math.rad(-sweep * 14), math.rad(-8))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(42 - tapSnap * 20), 0, 0)
		targetPoseScratch.LeftWrist = CFrame.Angles(math.rad(-10 - tapSnap * 24), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-7 - tapSnap * 4), sweep * math.rad(12) + aimYaw * 0.25, 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-10) + aimPitch * 0.35, sweep * math.rad(8) + aimYaw * 0.55, 0)
	elseif action == "Cashier" then
		local tap = math.sin(elapsed * 6.5 + seed)
		local wave = math.max(0, math.sin(elapsed * 0.9 + seed) - 0.65) / 0.35
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(44 + tap * 8, 118, wave)), math.rad(-10), math.rad(lerpNum(8, 22 + math.sin(elapsed * 11) * 14, wave)))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(52 - tap * 10, 42, wave)), 0, 0)
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(38 - tap * 6), math.rad(10), math.rad(-8))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(48), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-4), aimYaw * 0.28, 0)
		targetPoseScratch.Neck = CFrame.Angles(aimPitch * 0.4, aimYaw * 0.65, 0)
	else
		-- Searing / Stirring smoothly over stove flames
		local stir = math.sin(elapsed * 4.5 + seed)
		local stirY = math.cos(elapsed * 4.5 + seed)
		targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(44 + stir * 14), math.rad(stirY * 14), math.rad(8))
		targetPoseScratch.RightElbow = CFrame.Angles(math.rad(38 + stir * 14), 0, 0)
		targetPoseScratch.RightWrist = CFrame.Angles(math.rad(-18 + stirY * 18), 0, math.rad(stir * 12))
		targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(38 - stir * 8), math.rad(10), math.rad(-8))
		targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(36), 0, 0)
		targetPoseScratch.Waist = CFrame.Angles(math.rad(-8), stir * math.rad(7), 0)
		targetPoseScratch.Neck = CFrame.Angles(math.rad(-14), stirY * math.rad(8), 0)
	end

	local alpha = 1 - math.exp(-14 * dt)
	applyScratchDamped(st.Motors, alpha)
end

-- ============================================================================
-- 4. 5-BEAT STAGGERED 15-JOINT DEATH COLLAPSE (Exact Match to Approved Preview!)
-- Hips hit first -> Shoulders whip-slam 100ms later (dust!) -> Head snaps 90ms later
-- -> Delayed limp arms & asymmetric resting legs flush on floor -> Smooth fade-out!
-- ============================================================================
local function spawnDeathDust(pos: Vector3, scale: number): ()
	local holder = Instance.new("Part")
	holder.Name = "DeathImpactDust"
	holder.Size = Vector3.new(0.5, 0.2, 0.5)
	holder.CFrame = CFrame.new(pos + Vector3.new(0, 0.15, 0))
	holder.Transparency = 1
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanTouch = false
	holder.CanQuery = false
	holder.Parent = Workspace

	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(Color3.fromRGB(132, 128, 122), Color3.fromRGB(78, 76, 74))
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.40),
		NumberSequenceKeypoint.new(0.6, 0.72),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	pe.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.70 * scale),
		NumberSequenceKeypoint.new(1, 2.50 * scale),
	})
	pe.Lifetime = NumberRange.new(0.45, 0.78)
	pe.Speed = NumberRange.new(3.8, 7.8)
	pe.Drag = 4.5
	pe.SpreadAngle = Vector2.new(84, 84)
	pe.EmissionDirection = Enum.NormalId.Top
	pe.Parent = holder
	pe:Emit(16)

	task.delay(0.95, function()
		if holder.Parent then
			holder:Destroy()
		end
	end)
end

function NPCAnimationEngine.StepDeath(model: Model, serverNow: number): ()
	local st = NPCAnimationEngine.GetOrCacheRig(model)
	if not st then
		return
	end
	local startAttr = model:GetAttribute("DeathStartTime")
	local baseCFAttr = model:GetAttribute("DeathBaseCF")
	if typeof(startAttr) ~= "number" or typeof(baseCFAttr) ~= "CFrame" then
		return
	end

	-- Stop any running hybrid AnimationTracks so death pose owns 100% of the skeleton
	if st.ActiveClipKey then
		for _, track in pairs(st.LoadedClips) do
			if track.IsPlaying then
				track:Stop(0.05)
			end
		end
		st.ActiveClipKey = nil
	end

	local styleAttr = model:GetAttribute("DeathStyle")
	local sideAttr = model:GetAttribute("DeathSide")
	local floorAttr = model:GetAttribute("DeathFloorY")
	local scaleAttr = model:GetAttribute("DeathScale")
	local hitDirAttr = model:GetAttribute("DeathHitDir")

	local style = if typeof(styleAttr) == "number" then styleAttr else 1
	local side = if typeof(sideAttr) == "number" then sideAttr else 1
	local scale = if typeof(scaleAttr) == "number" then scaleAttr else st.Scale
	local floorY = if typeof(floorAttr) == "number" then floorAttr else (baseCFAttr.Position.Y - 3.2 * scale)
	local hitDir = if typeof(hitDirAttr) == "Vector3" and hitDirAttr.Magnitude > 0.05
		then hitDirAttr.Unit
		else -baseCFAttr.LookVector

	local t = math.max(0, serverNow - startAttr)
	local basePos = baseCFAttr.Position
	local baseRot = baseCFAttr - basePos

	resetScratch()
	local posOffset = Vector3.zero
	local targetY = basePos.Y
	local rotOffset = CFrame.identity

	if style == 1 then
		-- STYLE 1 (Signature Preview Collapse):
		-- 0.00..0.20s Chest impact whiplash -> 0.20..0.52s Deep knee buckle ->
		-- 0.52..0.72s Hips slam FIRST -> 0.82s Shoulders slam (dust!) -> 0.91s Head snaps -> 1.02..1.36s Limp limb settle!
		local groundY = floorY + 0.62 * scale
		local buckleY = floorY + 1.72 * scale

		-- 1. Hips / Root + Legs (hips land FIRST at t = 0.72s!)
		if t < 0.20 then
			local k = easeOutCubic(t / 0.20)
			posOffset = hitDir * (0.48 * scale * k)
			targetY = lerpNum(basePos.Y, basePos.Y - 0.22 * scale, k)
			rotOffset = CFrame.Angles(math.rad(12 * k), math.rad(side * 6 * k), math.rad(-side * 3 * k))
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(18 * k), 0, math.rad(-4 * k))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(12 * k), 0, math.rad(4 * k))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-26 * k), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-20 * k), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(10 * k), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(8 * k), 0, 0)
		elseif t < 0.50 then
			local k = easeInOutCubic((t - 0.20) / 0.30)
			posOffset = hitDir * (lerpNum(0.48, 0.92, k) * scale)
			targetY = lerpNum(basePos.Y - 0.22 * scale, buckleY, k)
			rotOffset = CFrame.Angles(math.rad(lerpNum(12, 18, k)), math.rad(side * lerpNum(6, 10, k)), math.rad(-side * lerpNum(3, 5, k)))
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(lerpNum(18, 66, k)), 0, math.rad(lerpNum(-4, -10, k)))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(lerpNum(12, 52, k)), 0, math.rad(lerpNum(4, 12, k)))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(lerpNum(-26, -112, k)), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(lerpNum(-20, -96, k)), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(lerpNum(10, 32, k)), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(lerpNum(8, 26, k)), 0, 0)
		elseif t < 0.72 then
			local k = easeInQuad((t - 0.50) / 0.22)
			posOffset = hitDir * (lerpNum(0.92, 1.95, k) * scale)
			targetY = lerpNum(buckleY, groundY, k)
			rotOffset = CFrame.Angles(math.rad(lerpNum(18, 88, k)), math.rad(side * lerpNum(10, 14, k)), math.rad(-side * 4))
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(lerpNum(66, 48, k)), 0, math.rad(-10))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(lerpNum(52, 8, k)), 0, math.rad(lerpNum(12, 16, k)))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(lerpNum(-112, -88, k)), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(lerpNum(-96, -24, k)), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(28), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(lerpNum(26, -14, k)), 0, 0)
		else
			local hb = impactBounce(t - 0.72, 0.26)
			local legK = easeOutCubic(math.clamp((t - 0.72) / 0.44, 0, 1))
			local rb = impactBounce(t - 1.02, 0.24)
			posOffset = hitDir * (1.95 * scale)
			targetY = groundY + 0.11 * scale * hb
			rotOffset = CFrame.Angles(math.rad(88 - 4.5 * hb), math.rad(side * 14), math.rad(-side * 4))
			-- Left knee casually bent up, right leg splayed flat on concrete!
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(lerpNum(48, 42, legK)), 0, math.rad(-10))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(lerpNum(-88, -82, legK) + 6 * hb), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(28), 0, 0)
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(lerpNum(8, -4, legK) + 5 * rb), 0, math.rad(16))
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(lerpNum(-24, -12, legK) - 4 * rb), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(lerpNum(-14, -20, legK)), 0, 0)
		end

		-- 2. Waist / Shoulders (lags curved UP during hip fall, slams 100ms LATER at t = 0.82s + dust!)
		if t < 0.20 then
			local k = easeOutCubic(t / 0.20)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(24 * k), math.rad(side * 16 * k), math.rad(side * 8 * k))
		elseif t < 0.50 then
			local k = easeInOutCubic((t - 0.20) / 0.30)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(24, -18, k)), math.rad(side * lerpNum(16, 4, k)), math.rad(side * lerpNum(8, 2, k)))
		elseif t < 0.72 then
			local k = easeInOutCubic((t - 0.50) / 0.22)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(-18, -28, k)), math.rad(side * lerpNum(4, -4, k)), math.rad(-side * 2))
		elseif t < 0.82 then
			local k = easeInQuad((t - 0.72) / 0.10)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(-28, 0, k)), math.rad(side * lerpNum(-4, -6, k)), math.rad(-side * 2))
		else
			if not st.DeathDustPlayed then
				st.DeathDustPlayed = true
				spawnDeathDust(Vector3.new(basePos.X + hitDir.X * 2.15 * scale, floorY, basePos.Z + hitDir.Z * 2.15 * scale), scale)
			end
			local sb = impactBounce(t - 0.82, 0.32)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-9 * sb), math.rad(-side * 6), math.rad(-side * 2))
		end

		-- 3. Head / Neck (lags 40ms on impact, stays tucked UP until t = 0.82s, whips onto concrete at t = 0.91s!)
		if t < 0.24 then
			local k = easeOutCubic(math.clamp((t - 0.04) / 0.20, 0, 1))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(28 * k), math.rad(-side * 20 * k), math.rad(side * 8 * k))
		elseif t < 0.58 then
			local k = easeInOutCubic((t - 0.24) / 0.34)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(28, -26, k)), math.rad(-side * lerpNum(20, 12, k)), math.rad(-side * 6 * k))
		elseif t < 0.82 then
			local k = easeOutCubic((t - 0.58) / 0.24)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(-26, -34, k)), math.rad(-side * lerpNum(12, 22, k)), math.rad(-side * 10))
		elseif t < 0.91 then
			local k = easeInQuad((t - 0.82) / 0.09)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(-34, 8, k)), math.rad(-side * lerpNum(22, 30, k)), math.rad(-side * 12))
		else
			local nb = impactBounce(t - 0.91, 0.28)
			local loll = easeOutCubic(math.clamp((t - 0.91) / 0.38, 0, 1))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-6 - 14 * nb), math.rad(-side * lerpNum(30, 36, loll)), math.rad(-side * lerpNum(12, 15, loll)))
		end

		-- 4. Left Arm (flops heavy onto concrete at t = 1.02s!)
		if t < 0.20 then
			local k = easeOutCubic(t / 0.20)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(42, 64, k)), 0, math.rad(lerpNum(-12, -36, k)))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(48, 32, k)), 0, 0)
		elseif t < 0.74 then
			local k = easeInOutCubic((t - 0.20) / 0.54)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(64, 34, k)), math.rad(10 * k), math.rad(lerpNum(-36, -38, k)))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(32, 52, k)), 0, 0)
		elseif t < 1.02 then
			local k = easeInQuad((t - 0.74) / 0.28)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(34, -14, k)), math.rad(lerpNum(10, 12, k)), math.rad(lerpNum(-38, -60, k)))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(52, 18, k)), 0, 0)
		else
			local ab = impactBounce(t - 1.02, 0.32)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(-14 + 14 * ab), math.rad(12), math.rad(-60))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(18 + 12 * ab), 0, 0)
		end

		-- 5. Right Arm (flings off weapon on impact, lands LAST at t = 1.12s, verified flush Y = 0.44!)
		if t < 0.20 then
			local k = easeOutCubic(t / 0.20)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(44, 32, k)), 0, math.rad(lerpNum(14, 46, k)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(48, 28, k)), 0, 0)
		elseif t < 0.80 then
			local k = easeInOutCubic((t - 0.20) / 0.60)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(32, 42, k)), math.rad(-8 * k), math.rad(lerpNum(46, 52, k)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(28, 56, k)), 0, 0)
		elseif t < 1.12 then
			local k = easeInQuad((t - 0.80) / 0.32)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(42, -16, k)), math.rad(lerpNum(-8, -26, k)), math.rad(lerpNum(52, 68, k)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(56, 14, k)), 0, 0)
		else
			local ab = impactBounce(t - 1.12, 0.34)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(-16 + 12 * ab), math.rad(-26), math.rad(68))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(14 + 10 * ab), 0, 0)
		end

	elseif style == 2 then
		-- STYLE 2 (Signature Boss / Enforcer): Dramatic Drop-to-Knees -> Stagger -> Staggered Face-Down Collapse!
		local groundY = floorY + 0.58 * scale
		local kneeY = floorY + 1.88 * scale
		local fwdDir = Vector3.new(baseCFAttr.LookVector.X, 0, baseCFAttr.LookVector.Z)
		fwdDir = if fwdDir.Magnitude > 0.05 then fwdDir.Unit else -Vector3.zAxis

		if t < 0.34 then
			local k = easeOutCubic(t / 0.34)
			posOffset = hitDir * (0.36 * scale * k)
			targetY = lerpNum(basePos.Y, kneeY, k)
			rotOffset = CFrame.Angles(math.rad(-14 * k), math.rad(side * 6 * k), 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-22 * k), math.rad(-side * 8 * k), 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-28 * k), math.rad(side * 8 * k), 0)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(82 * k), 0, math.rad(-6 * k))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(76 * k), 0, math.rad(6 * k))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-124 * k), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-118 * k), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(-32 * k), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(-32 * k), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(38 * k), math.rad(22 * k), math.rad(-14 * k))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(72 * k), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(28 * k), math.rad(-18 * k), math.rad(16 * k))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(64 * k), 0, 0)
		elseif t < 0.54 then
			-- Suspended dramatic sway on knees before tipping forward!
			local u = (t - 0.34) / 0.20
			local sway = math.sin(u * math.pi)
			posOffset = hitDir * (0.36 * scale) + fwdDir * (0.20 * scale * u)
			targetY = kneeY - 0.10 * scale * u
			rotOffset = CFrame.Angles(math.rad(-14 - 12 * u), math.rad(side * 6), math.rad(side * 6 * sway))
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-22 - 12 * u), math.rad(-side * 8), math.rad(side * 5 * sway))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-28 - 10 * u), math.rad(side * (8 + 10 * u)), 0)
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(82), 0, math.rad(-6))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(76), 0, math.rad(6))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-124), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-118), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(38 - 10 * u), math.rad(22), math.rad(-14))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(72 - 14 * u), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(28 - 10 * u), math.rad(-18), math.rad(16))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(64 - 14 * u), 0, 0)
		elseif t < 0.84 then
			-- Heavy gravity face-down collapse (knees extend behind, arms flail out wide!)
			local g = easeInQuad((t - 0.54) / 0.30)
			posOffset = hitDir * (0.36 * scale) + fwdDir * ((0.20 + 1.88 * g) * scale)
			targetY = lerpNum(kneeY - 0.10 * scale, groundY, g)
			rotOffset = CFrame.Angles(math.rad(lerpNum(-26, -88, g)), math.rad(side * lerpNum(6, 14, g)), 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(-34, 6, g)), math.rad(side * 6 * g), 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(-38, 12, g)), math.rad(side * lerpNum(18, 48, g)), math.rad(side * 12))
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(lerpNum(82, 8, g)), 0, math.rad(-8))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(lerpNum(76, 4, g)), 0, math.rad(12))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(lerpNum(-124, -26, g)), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(lerpNum(-118, -12, g)), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(-26), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(-22), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(28, 118, g)), math.rad(-10 * g), math.rad(lerpNum(-14, -42, g)))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(58, 34, g)), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(18, 92, g)), math.rad(12 * g), math.rad(lerpNum(16, 48, g)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(50, 44, g)), 0, 0)
		else
			if not st.DeathDustPlayed then
				st.DeathDustPlayed = true
				spawnDeathDust(Vector3.new(basePos.X + fwdDir.X * 2.1 * scale, floorY, basePos.Z + fwdDir.Z * 2.1 * scale), scale * 1.18)
			end
			local b = impactBounce(t - 0.84, 0.30)
			local armSettle = easeOutCubic(math.clamp((t - 0.84) / 0.36, 0, 1))
			local headB = impactBounce(t - 0.92, 0.24)
			posOffset = hitDir * (0.36 * scale) + fwdDir * (2.08 * scale)
			targetY = groundY + 0.10 * scale * b
			rotOffset = CFrame.Angles(math.rad(-88 + 4.5 * b), math.rad(side * 14), 0)
			targetPoseScratch.Waist = CFrame.Angles(math.rad(4 + 6 * b), math.rad(side * 6), 0)
			targetPoseScratch.Neck = CFrame.Angles(math.rad(10 + 10 * headB), math.rad(side * lerpNum(48, 56, armSettle)), math.rad(side * 14))
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(6), 0, math.rad(-8))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(2), 0, math.rad(12))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-28 + 8 * b), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-12 + 5 * b), 0, 0)
			targetPoseScratch.LeftAnkle = CFrame.Angles(math.rad(-26), 0, 0)
			targetPoseScratch.RightAnkle = CFrame.Angles(math.rad(-22), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(118, 128, armSettle) - 10 * b), math.rad(-10), math.rad(-46))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(34, 24, armSettle)), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(92, 102, armSettle) - 10 * b), math.rad(12), math.rad(52))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(44, 34, armSettle)), 0, 0)
		end

	else
		-- STYLE 3: Side-Spin Flank Collapse onto Hip & Shoulder (15-joint articulated twist & settle!)
		local groundY = floorY + 0.66 * scale
		local sideVec = Vector3.new(-hitDir.Z, 0, hitDir.X) * side

		if t < 0.22 then
			local k = easeOutCubic(t / 0.22)
			posOffset = (hitDir * 0.45 + sideVec * 0.48) * (scale * k)
			targetY = basePos.Y - 0.34 * scale * k
			rotOffset = CFrame.Angles(math.rad(10 * k), math.rad(side * 38 * k), math.rad(side * 18 * k))
			targetPoseScratch.Waist = CFrame.Angles(math.rad(10 * k), math.rad(side * 24 * k), math.rad(side * 14 * k))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(-12 * k), math.rad(-side * 26 * k), math.rad(-side * 14 * k))
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(34 * k), 0, math.rad(-8 * k))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(14 * k), 0, math.rad(8 * k))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-54 * k), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-32 * k), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(42 * k), 0, math.rad(-46 * k))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(44 * k), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(48 * k), 0, math.rad(44 * k))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(48 * k), 0, 0)
		elseif t < 0.62 then
			local g = easeInQuad((t - 0.22) / 0.40)
			posOffset = (hitDir * lerpNum(0.45, 1.32, g) + sideVec * lerpNum(0.48, 1.92, g)) * scale
			targetY = lerpNum(basePos.Y - 0.34 * scale, groundY, g)
			rotOffset = CFrame.Angles(math.rad(10 * (1 - g)), math.rad(side * lerpNum(38, 60, g)), math.rad(side * lerpNum(18, 86, g)))
			targetPoseScratch.Waist = CFrame.Angles(math.rad(lerpNum(10, -8, g)), math.rad(side * lerpNum(24, 14, g)), math.rad(side * lerpNum(14, -10, g)))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(lerpNum(-12, 8, g)), math.rad(-side * 26), math.rad(side * lerpNum(-14, 24, g)))
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(lerpNum(34, 48, g)), 0, math.rad(-8))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(lerpNum(14, 10, g)), 0, math.rad(10))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(lerpNum(-54, -76, g)), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(lerpNum(-32, -26, g)), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(42, 62, g)), 0, math.rad(lerpNum(-46, -18, g)))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(44, 52, g)), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(48, 18, g)), 0, math.rad(lerpNum(44, 58, g)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(48, 28, g)), 0, 0)
		else
			if not st.DeathDustPlayed then
				st.DeathDustPlayed = true
				spawnDeathDust(Vector3.new(basePos.X + (hitDir.X * 1.32 + sideVec.X * 1.92) * scale, floorY, basePos.Z + (hitDir.Z * 1.32 + sideVec.Z * 1.92) * scale), scale)
			end
			local b = impactBounce(t - 0.62, 0.28)
			local headB = impactBounce(t - 0.72, 0.24)
			local armK = easeOutCubic(math.clamp((t - 0.62) / 0.42, 0, 1))
			posOffset = (hitDir * 1.32 + sideVec * 1.92) * scale
			targetY = groundY + 0.10 * scale * b
			rotOffset = CFrame.Angles(0, math.rad(side * 60), math.rad(side * (86 - 4.5 * b)))
			targetPoseScratch.Waist = CFrame.Angles(math.rad(-8 + 5 * b), math.rad(side * 14), math.rad(side * (-10 + 8 * b)))
			targetPoseScratch.Neck = CFrame.Angles(math.rad(8), math.rad(-side * 28), math.rad(side * (24 + 10 * headB)))
			targetPoseScratch.LeftHip = CFrame.Angles(math.rad(48), 0, math.rad(-8))
			targetPoseScratch.RightHip = CFrame.Angles(math.rad(10), 0, math.rad(10))
			targetPoseScratch.LeftKnee = CFrame.Angles(math.rad(-76 + 8 * b), 0, 0)
			targetPoseScratch.RightKnee = CFrame.Angles(math.rad(-26 + 6 * b), 0, 0)
			targetPoseScratch.LeftShoulder = CFrame.Angles(math.rad(lerpNum(62, 54, armK)), 0, math.rad(-16))
			targetPoseScratch.LeftElbow = CFrame.Angles(math.rad(lerpNum(52, 40, armK)), 0, 0)
			targetPoseScratch.RightShoulder = CFrame.Angles(math.rad(lerpNum(18, 8, armK)), 0, math.rad(lerpNum(58, 66, armK)))
			targetPoseScratch.RightElbow = CFrame.Angles(math.rad(lerpNum(28, 18, armK)), 0, 0)
		end
	end

	st.RootPart.CFrame = CFrame.new(basePos.X + posOffset.X, targetY, basePos.Z + posOffset.Z) * baseRot * rotOffset
	local m = st.Motors
	if st.IsR15 then
		setMotor(m.Root, targetPoseScratch.Root)
		setMotor(m.Waist, targetPoseScratch.Waist)
		setMotor(m.Neck, targetPoseScratch.Neck)
		setMotor(m.LeftShoulder, targetPoseScratch.LeftShoulder)
		setMotor(m.LeftElbow, targetPoseScratch.LeftElbow)
		setMotor(m.LeftWrist, targetPoseScratch.LeftWrist)
		setMotor(m.RightShoulder, targetPoseScratch.RightShoulder)
		setMotor(m.RightElbow, targetPoseScratch.RightElbow)
		setMotor(m.RightWrist, targetPoseScratch.RightWrist)
		setMotor(m.LeftHip, targetPoseScratch.LeftHip)
		setMotor(m.LeftKnee, targetPoseScratch.LeftKnee)
		setMotor(m.LeftAnkle, targetPoseScratch.LeftAnkle)
		setMotor(m.RightHip, targetPoseScratch.RightHip)
		setMotor(m.RightKnee, targetPoseScratch.RightKnee)
		setMotor(m.RightAnkle, targetPoseScratch.RightAnkle)
	else
		setMotor(m.R6Neck, targetPoseScratch.Neck)
		setMotor(m.R6LeftArm, targetPoseScratch.LeftShoulder)
		setMotor(m.R6RightArm, targetPoseScratch.RightShoulder)
		setMotor(m.R6LeftLeg, targetPoseScratch.LeftHip)
		setMotor(m.R6RightLeg, targetPoseScratch.RightHip)
	end

	-- Smooth fade-out starting at 2.30s so bodies disappear cleanly instead of popping!
	if t >= 2.30 then
		local list = st.DeathOrigTrans
		if not list then
			list = {}
			for _, desc in ipairs(model:GetDescendants()) do
				if desc:IsA("BasePart") or desc:IsA("Decal") then
					table.insert(list, { Obj = desc, BaseT = desc.Transparency })
				end
			end
			st.DeathOrigTrans = list
		end
		local fadeAlpha = math.clamp((t - 2.30) / 0.80, 0, 1)
		for _, item in ipairs(list) do
			if item.Obj.Parent then
				item.Obj.Transparency = item.BaseT + (1 - item.BaseT) * fadeAlpha
			end
		end
	end
end

return NPCAnimationEngine
