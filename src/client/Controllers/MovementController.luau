--!strict

-- MovementController:
-- AAA Front-Page Roblox Character Movement Suite for Food Empires!
-- Features:
--   1. Zero-Latency Momentum Sprint ([LeftShift]) with smooth acceleration/deceleration & dynamic FOV punch
--   2. Tactical Knee-Slide ([LeftControl] while sprinting) with downhill slope boost, sparks/dust & Slide-Jump Launch
--   3. Universal Smooth Crouch ([LeftControl] while walking/standing — works unarmed AND armed!)
--   4. 8-Way Tactical Combat Dash ([Q], respects Sniper Scope) with Noir-Gold ghost afterimages
--   5. Responsive Parkour Jumping: Coyote Time (0.14s), Jump Buffering (0.14s), Mid-Air Double Jump & Ledge Vault
--   6. Unarmed R15 Procedural Locomotion: athletic turn banking, sprint lean, landing squash & boot dust VFX
--   7. Sleek Auto-Fading Agility Charge Micro-HUD (2 fast-recharging charges for Dash & Slide; unlimited Sprint!)

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local AudioController = require(script.Parent:WaitForChild("AudioController"))

local MovementController = {}

local CFG = {
	WALK_SPEED = 17.5,
	SPRINT_SPEED = 28.5,
	CROUCH_SPEED = 11.0,
	ACCEL_RATE = 13.5,
	DECEL_RATE = 18.0,

	-- Agility Charges (used by Dash & Slide; Sprint is always unlimited for smooth city flow!)
	MAX_CHARGES = 2,
	CHARGE_RECHARGE_SEC = 1.35,

	-- Combat Arena Tactical Knee-Slide & Slide-Jump B-Hop Tuning (v3 Zero-Shake Silky Flow!)
	SLIDE_MIN_SPEED = 18.5,
	SLIDE_START_SPEED = 46.5,
	SLIDE_END_SPEED = 24.0,
	SLIDE_BASE_DURATION = 0.70,
	SLIDE_EXIT_FADE = 0.20,
	SLIDE_MAX_SLOPE_BONUS = 0.36,
	SLIDE_COOLDOWN = 0.34,
	SLIDE_JUMP_FWD = 42.0,
	SLIDE_JUMP_UP = 58.0,

	-- 8-Way Natural Athletic Dash Tuning (smooth push-off -> glide -> natural momentum carry!)
	DASH_START_SPEED = 52.0,
	DASH_END_SPEED = 24.0,
	DASH_DURATION = 0.26,
	DASH_COOLDOWN = 0.34,

	-- Parkour Jumping Tuning
	COYOTE_TIME = 0.14,
	JUMP_BUFFER_TIME = 0.14,
	DOUBLE_JUMP_UP = 56.0,
	DOUBLE_JUMP_STEER = 27.0,
	VAULT_UP = 48.0,
	VAULT_FWD = 23.0,
	VAULT_COOLDOWN = 0.44,
}

local STATE = {
	initialized = false,
	isShiftHeld = false,
	autoSprint = false,
	isCrouching = false,
	isSliding = false,
	isDashing = false,

	charges = 2.0,
	hudFadeAlpha = 0.0,
	lastAgilityActivityAt = -10.0,

	slideStartAt = 0.0,
	slideDuration = 0.70,
	slideEndAt = -10.0,
	slideExitStartAt = -10.0,
	slideDir = Vector3.new(0, 0, -1),
	slideTrailAccum = 0.0,
	slideSparkAccum = 0.0,
	slidePoseSeeded = false,
	slideMotorCF = {} :: { [string]: CFrame },
	slideCamEnv = 0.0,
	lastSteppedAt = 0.0,

	dashStartAt = 0.0,
	dashEndAt = -10.0,
	dashDir = Vector3.new(0, 0, -1),
	dashAfterimageStep = 0,

	lastGroundedAt = 0.0,
	lastJumpAt = -10.0,
	jumpBufferUntil = -10.0,
	airJumpUsed = false,
	lastVaultAt = -10.0,
	doubleJumpPoseUntil = -10.0,
	vaultPoseUntil = -10.0,
	peakFallSpeed = 0.0,

	-- Smooth procedural animation & camera blends
	crouchBlend = 0.0,
	slideBlend = 0.0,
	dashBlend = 0.0,
	sprintBlend = 0.0,
	bankRoll = 0.0,
	forwardLean = 0.0,
	landSquash = 0.0,
	landVel = 0.0,
	prevYaw = nil :: number?,
	locomotionDist = 0.0,
	lastStepCycle = 0,
	fovBonus = 0.0,
	camOffsetY = 0.0,
	camRollRad = 0.0,

	activeLinearVel = nil :: LinearVelocity?,
	activeChar = nil :: Model?,
	activeHum = nil :: Humanoid?,
	activeRoot = nil :: BasePart?,
	activeScale = 1.0,
	charConns = {} :: { RBXScriptConnection },
}

local UI = {
	container = nil :: Frame?,
	chargeFills = {} :: { Frame },
	chargeStrokes = {} :: { UIStroke },
	statusLbl = nil :: TextLabel?,
	containerScale = nil :: UIScale?,
}

local COLORS = {
	OBS_DEEP = Color3.fromRGB(10, 12, 18),
	BORDER = Color3.fromRGB(54, 60, 74),
	GOLD = Color3.fromRGB(246, 200, 82),
	GOLD_DIM = Color3.fromRGB(142, 114, 52),
	CYAN = Color3.fromRGB(68, 212, 246),
	GREEN = Color3.fromRGB(64, 218, 134),
	BONE = Color3.fromRGB(238, 236, 230),
}

local SCOPE_RIFLE_IDS: { [string]: boolean } = {
	ShadowSniper = true,
	PhantomAssassinRifle = true,
}

local function getLocalCharParts(): (Model?, Humanoid?, BasePart?)
	local char = Players.LocalPlayer.Character
	if not char then
		return nil, nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil, nil
	end
	return char, hum, root
end

local function isHoldingWeapon(char: Model): (boolean, string?)
	for _, ch in ipairs(char:GetChildren()) do
		if ch:IsA("Tool") then
			local wid = ch:GetAttribute("WeaponId")
			if typeof(wid) == "string" then
				return true, wid
			end
			if string.find(string.lower(ch.Name), "spatula") then
				return true, "GoldenSpatula"
			end
		end
	end
	return false, nil
end

local function isRidingVehicle(char: Model, hum: Humanoid): boolean
	return hum.Sit
		or char:GetAttribute("RidingMotorbike") == true
		or Players.LocalPlayer:GetAttribute("OnScooter") == true
end

local function getCharScale(char: Model): number
	local s = char:GetAttribute("CharacterVisualScale")
	if typeof(s) == "number" and s > 0.25 and s < 4.0 then
		return s
	end
	return 1.0
end

local function getMotor(char: Model, partName: string, motorName: string): (Motor6D | AnimationConstraint)?
	local part = char:FindFirstChild(partName)
	if not part then
		return nil
	end
	local m = part:FindFirstChild(motorName)
	if m and (m:IsA("Motor6D") or m:IsA("AnimationConstraint")) then
		return m
	end
	return nil
end

local function getOrCreateRootAttachment(root: BasePart): Attachment
	local existing = root:FindFirstChild("MovementRootAtt")
	if existing and existing:IsA("Attachment") then
		return existing
	end
	local att = Instance.new("Attachment")
	att.Name = "MovementRootAtt"
	att.Parent = root
	return att
end

local function clearLinearVelocity(): ()
	if STATE.activeLinearVel then
		if STATE.activeLinearVel.Parent then
			STATE.activeLinearVel:Destroy()
		end
		STATE.activeLinearVel = nil
	end
end

local function setHorizontalVelocity(root: BasePart, flatVel: Vector3, maxForce: number): ()
	local lv = STATE.activeLinearVel
	if not lv or not lv.Parent or lv.Parent ~= root then
		clearLinearVelocity()
		local att = getOrCreateRootAttachment(root)
		local newLv = Instance.new("LinearVelocity")
		newLv.Name = "MovementManeuverVel"
		newLv.Attachment0 = att
		newLv.RelativeTo = Enum.ActuatorRelativeTo.World
		newLv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
		newLv.ForceLimitMode = Enum.ForceLimitMode.PerAxis
		newLv.MaxAxesForce = Vector3.new(maxForce, 0, maxForce)
		newLv.VectorVelocity = Vector3.new(flatVel.X, 0, flatVel.Z)
		newLv.Parent = root
		STATE.activeLinearVel = newLv
	else
		lv.MaxAxesForce = Vector3.new(maxForce, 0, maxForce)
		lv.VectorVelocity = Vector3.new(flatVel.X, 0, flatVel.Z)
	end
end

local function buildRaycastParams(char: Model): RaycastParams
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = { char }
	rp.IgnoreWater = true
	return rp
end

local function qstep(e0: number, e1: number, x: number): number
	local t = math.clamp((x - e0) / math.max(0.0001, e1 - e0), 0, 1)
	return t * t * t * (t * (t * 6 - 15) + 10)
end

local function lerpNum(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function isHardSparkMaterial(mat: Enum.Material): boolean
	return mat ~= Enum.Material.Grass
		and mat ~= Enum.Material.LeafyGrass
		and mat ~= Enum.Material.Sand
		and mat ~= Enum.Material.Snow
		and mat ~= Enum.Material.Mud
		and mat ~= Enum.Material.Water
		and mat ~= Enum.Material.Air
end

local function getMaterialDustColor(mat: Enum.Material): Color3
	if mat == Enum.Material.Grass or mat == Enum.Material.LeafyGrass then
		return Color3.fromRGB(168, 178, 142)
	elseif mat == Enum.Material.Sand then
		return Color3.fromRGB(224, 204, 158)
	elseif mat == Enum.Material.Wood or mat == Enum.Material.WoodPlanks then
		return Color3.fromRGB(196, 172, 138)
	elseif mat == Enum.Material.Snow or mat == Enum.Material.Ice then
		return Color3.fromRGB(230, 242, 255)
	end
	return Color3.fromRGB(206, 206, 214)
end

-- Lightweight VFX: Expanding boot dust puff (footsteps, slides, landings)
local function spawnDustPuff(pos: Vector3, color: Color3, sizeStart: number, sizeEnd: number, life: number): ()
	local p = Instance.new("Part")
	p.Name = "MoveDustPuff"
	p.Shape = Enum.PartType.Ball
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = color
	p.Transparency = 0.42
	p.Size = Vector3.new(sizeStart, sizeStart * 0.55, sizeStart)
	p.CFrame = CFrame.new(pos)
	p.Parent = Workspace

	TweenService:Create(
		p,
		TweenInfo.new(life, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(sizeEnd, sizeEnd * 0.45, sizeEnd),
			CFrame = CFrame.new(pos + Vector3.new(0, 0.45, 0)),
			Transparency = 1,
		}
	):Play()
	Debris:AddItem(p, life + 0.05)
end

-- Lightweight VFX: Golden-amber asphalt friction spark streak (v3 Tactical Knee-Slide)
local function spawnSlideSpark(pos: Vector3, backDir: Vector3, color: Color3?): ()
	local sp = Instance.new("Part")
	sp.Name = "MoveSlideSpark"
	sp.Anchored = true
	sp.CanCollide = false
	sp.CanQuery = false
	sp.CanTouch = false
	sp.CastShadow = false
	sp.Material = Enum.Material.Neon
	sp.Color = color or (if math.random() < 0.35 then Color3.fromRGB(255, 246, 175) else Color3.fromRGB(255, 182, 46))
	sp.Transparency = 0.06
	sp.Size = Vector3.new(0.07, 0.07, 0.92)
	local sideJitter = Vector3.new((math.random() - 0.5) * 0.85, 0.20 + math.random() * 0.48, (math.random() - 0.5) * 0.35)
	local flyDir = (backDir * 1.7 + sideJitter)
	if flyDir.Magnitude < 0.01 then
		flyDir = Vector3.new(0, 0.3, 1)
	else
		flyDir = flyDir.Unit
	end
	sp.CFrame = CFrame.lookAt(pos, pos + flyDir)
	sp.Parent = Workspace

	local life = 0.16 + math.random() * 0.10
	local endPos = pos + flyDir * (2.5 + math.random() * 1.3) + Vector3.new(0, -0.22, 0)
	TweenService:Create(
		sp,
		TweenInfo.new(life, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			CFrame = CFrame.lookAt(endPos, endPos + flyDir),
			Size = Vector3.new(0.03, 0.03, 0.24),
			Transparency = 1,
		}
	):Play()
	Debris:AddItem(sp, life + 0.05)
end

-- Lightweight VFX: Expanding air-shockwave ring under boots (Double Jump / Slide-Jump / Landing)
local function spawnAirRing(pos: Vector3, color: Color3, radiusStart: number, radiusEnd: number, life: number): ()
	local ring = Instance.new("Part")
	ring.Name = "MoveAirRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.25
	ring.Size = Vector3.new(0.14, radiusStart, radiusStart)
	ring.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = Workspace

	TweenService:Create(
		ring,
		TweenInfo.new(life, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.05, radiusEnd, radiusEnd),
			Transparency = 1,
		}
	):Play()
	Debris:AddItem(ring, life + 0.05)
end

-- Lightweight VFX: Glowing Noir-Gold Dash Afterimage silhouette
local function spawnDashAfterimage(char: Model): ()
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local cloneParts = { "UpperTorso", "LowerTorso", "Head", "LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg" }
	for _, pname in ipairs(cloneParts) do
		local src = char:FindFirstChild(pname)
		if src and src:IsA("BasePart") then
			local ghost = Instance.new("Part")
			ghost.Name = "DashGhost"
			ghost.Anchored = true
			ghost.CanCollide = false
			ghost.CanQuery = false
			ghost.CanTouch = false
			ghost.CastShadow = false
			ghost.Material = Enum.Material.Neon
			ghost.Color = COLORS.GOLD
			ghost.Transparency = 0.62
			ghost.Size = src.Size * 0.96
			ghost.CFrame = src.CFrame
			ghost.Parent = Workspace

			TweenService:Create(
				ghost,
				TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Transparency = 1 }
			):Play()
			Debris:AddItem(ghost, 0.27)
		end
	end
end

local function publishAttributes(): ()
	local lp = Players.LocalPlayer
	local maneuver = "None"
	if STATE.isSliding then
		maneuver = "Slide"
	elseif STATE.isDashing then
		maneuver = "Dash"
	elseif os.clock() < STATE.vaultPoseUntil then
		maneuver = "Vault"
	elseif os.clock() < STATE.doubleJumpPoseUntil then
		maneuver = "DoubleJump"
	elseif STATE.isCrouching then
		maneuver = "Crouch"
	elseif STATE.sprintBlend > 0.35 then
		maneuver = "Sprint"
	end
	lp:SetAttribute("MovementActiveManeuver", maneuver)
	lp:SetAttribute("MovementCrouching", STATE.isCrouching)
	lp:SetAttribute("MovementSprinting", STATE.sprintBlend > 0.35)
	lp:SetAttribute("MovementFOVBonus", STATE.fovBonus)
	lp:SetAttribute("MovementCamOffsetY", STATE.camOffsetY)
end

local function cancelManeuvers(keepCrouch: boolean?, smoothSlideExit: boolean?): ()
	local wasSliding = STATE.isSliding
	STATE.isSliding = false
	STATE.isDashing = false
	if wasSliding and smoothSlideExit then
		STATE.slideExitStartAt = os.clock()
	else
		STATE.slideExitStartAt = -10.0
		STATE.slidePoseSeeded = false
		table.clear(STATE.slideMotorCF)
	end
	if not keepCrouch then
		STATE.isCrouching = false
	end
	clearLinearVelocity()
end

local function consumeAgilityCharge(): boolean
	if STATE.charges < 1.0 then
		return false
	end
	STATE.charges = math.max(0, STATE.charges - 1.0)
	STATE.lastAgilityActivityAt = os.clock()
	return true
end

local function getInputMoveDirection(char: Model, hum: Humanoid, root: BasePart): Vector3
	local md = hum.MoveDirection
	local flat = Vector3.new(md.X, 0, md.Z)
	if flat.Magnitude > 0.12 then
		return flat.Unit
	end
	local cam = Workspace.CurrentCamera
	if cam then
		local cf = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
		if cf.Magnitude > 0.05 then
			return cf.Unit
		end
	end
	local rf = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	return if rf.Magnitude > 0.05 then rf.Unit else Vector3.new(0, 0, -1)
end

local function tryStartSlide(): boolean
	local now = os.clock()
	if STATE.isSliding or STATE.isDashing or (now - STATE.slideEndAt) < CFG.SLIDE_COOLDOWN then
		return false
	end
	local char, hum, root = getLocalCharParts()
	if not char or not hum or not root or isRidingVehicle(char, hum) then
		return false
	end
	if hum.FloorMaterial == Enum.Material.Air then
		return false
	end
	local horizSpeed = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
	if horizSpeed < CFG.SLIDE_MIN_SPEED then
		return false
	end
	if not consumeAgilityCharge() then
		return false
	end

	local dir = getInputMoveDirection(char, hum, root)
	STATE.isCrouching = false
	STATE.isSliding = true
	STATE.slideStartAt = now
	STATE.slideDuration = CFG.SLIDE_BASE_DURATION
	STATE.slideExitStartAt = -10.0
	STATE.slidePoseSeeded = false
	table.clear(STATE.slideMotorCF)
	STATE.slideDir = dir
	STATE.slideTrailAccum = 0
	STATE.slideSparkAccum = 0

	-- Face slide direction crisply
	local targetYaw = math.atan2(-dir.X, -dir.Z)
	root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, targetYaw, 0)
	setHorizontalVelocity(root, dir * CFG.SPRINT_SPEED, 26000)

	local bootPos = root.Position - Vector3.new(0, hum.HipHeight + 0.7 * STATE.activeScale, 0)
	spawnDustPuff(bootPos, getMaterialDustColor(hum.FloorMaterial), 1.0, 3.0, 0.34)
	AudioController.PlayMovementSlide()
	return true
end

local function tryStartDash(): boolean
	local now = os.clock()
	if STATE.isDashing or (now - STATE.dashEndAt) < CFG.DASH_COOLDOWN then
		return false
	end
	local char, hum, root = getLocalCharParts()
	if not char or not hum or not root or isRidingVehicle(char, hum) then
		return false
	end
	if not consumeAgilityCharge() then
		return false
	end

	local dir = getInputMoveDirection(char, hum, root)
	local grounded = hum.FloorMaterial ~= Enum.Material.Air
	cancelManeuvers(false)
	STATE.isDashing = true
	STATE.dashStartAt = now
	STATE.dashDir = dir
	STATE.dashAfterimageStep = 0

	setHorizontalVelocity(root, dir * (CFG.DASH_START_SPEED * 0.78), 26000)
	spawnDashAfterimage(char)
	local bootPos = root.Position - Vector3.new(0, hum.HipHeight + 0.65 * STATE.activeScale, 0)
	if grounded then
		spawnDustPuff(bootPos, getMaterialDustColor(hum.FloorMaterial), 0.9, 2.8, 0.28)
	end
	spawnAirRing(bootPos, COLORS.GOLD, 1.1, 4.2, 0.22)
	AudioController.PlayMovementDash(grounded)
	return true
end

local function tryLedgeVault(char: Model, hum: Humanoid, root: BasePart): boolean
	local now = os.clock()
	if (now - STATE.lastVaultAt) < CFG.VAULT_COOLDOWN then
		return false
	end
	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if look.Magnitude < 0.1 then
		return false
	end
	look = look.Unit
	local scale = STATE.activeScale
	local rp = buildRaycastParams(char)

	-- 1. Forward obstacle check at waist/chest height
	local chestOrigin = root.Position + Vector3.new(0, 0.4 * scale, 0)
	local wallHit = Workspace:Raycast(chestOrigin, look * (2.6 * scale), rp)
	if not wallHit or not wallHit.Instance or not wallHit.Instance.CanCollide then
		return false
	end

	-- 2. Verify head space above the obstacle is clear
	local highOrigin = root.Position + Vector3.new(0, 4.6 * scale, 0)
	local headBlocked = Workspace:Raycast(highOrigin, look * (2.8 * scale), rp)
	if headBlocked then
		return false
	end

	-- 3. Raycast downward just past the ledge edge to find a walkable flat top
	local topProbe = wallHit.Position + look * (1.1 * scale) + Vector3.new(0, 4.2 * scale, 0)
	local topHit = Workspace:Raycast(topProbe, Vector3.new(0, -4.6 * scale, 0), rp)
	if not topHit or topHit.Normal.Y < 0.72 then
		return false
	end
	local footY = root.Position.Y - (hum.HipHeight + 0.8 * scale)
	local ledgeHeight = topHit.Position.Y - footY
	if ledgeHeight < 1.8 * scale or ledgeHeight > 6.2 * scale then
		return false
	end

	STATE.lastVaultAt = now
	STATE.vaultPoseUntil = now + 0.28
	STATE.airJumpUsed = false -- Vaulting onto a ledge refreshes air mobility cleanly!
	STATE.lastAgilityActivityAt = now

	root.AssemblyLinearVelocity = Vector3.new(look.X * CFG.VAULT_FWD, CFG.VAULT_UP, look.Z * CFG.VAULT_FWD)
	spawnDustPuff(topHit.Position + Vector3.new(0, 0.15, 0), COLORS.BONE, 0.9, 2.6, 0.28)
	AudioController.PlayMovementVault()
	return true
end

local function handleJumpInput(): ()
	local now = os.clock()
	local char, hum, root = getLocalCharParts()
	if not char or not hum or not root or isRidingVehicle(char, hum) then
		return
	end

	-- 1. Slide-Jump Momentum Launch!
	if STATE.isSliding then
		local dir = STATE.slideDir
		cancelManeuvers(false)
		STATE.slideEndAt = now
		STATE.lastJumpAt = now
		STATE.airJumpUsed = false
		STATE.doubleJumpPoseUntil = now + 0.28
		STATE.lastAgilityActivityAt = now

		hum:ChangeState(Enum.HumanoidStateType.Jumping)
		root.AssemblyLinearVelocity = Vector3.new(dir.X * CFG.SLIDE_JUMP_FWD, CFG.SLIDE_JUMP_UP, dir.Z * CFG.SLIDE_JUMP_FWD)
		local bootPos = root.Position - Vector3.new(0, hum.HipHeight + 0.6 * STATE.activeScale, 0)
		spawnAirRing(bootPos, COLORS.GOLD, 1.6, 5.8, 0.28)
		AudioController.PlayMovementDoubleJump()
		return
	end

	-- 2. Stand up cleanly if crouched on ground
	if STATE.isCrouching then
		STATE.isCrouching = false
		return
	end

	local grounded = hum.FloorMaterial ~= Enum.Material.Air
	if grounded then
		STATE.lastJumpAt = now
		STATE.airJumpUsed = false
		return
	end

	-- 3. Coyote Time Jump (just stepped off a curb/roof within 0.14s)
	if (now - STATE.lastGroundedAt) <= CFG.COYOTE_TIME and (now - STATE.lastJumpAt) > 0.20 then
		STATE.lastJumpAt = now
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
		local vel = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(vel.X, math.max(vel.Y, 52), vel.Z)
		return
	end

	-- 4. Ledge Vault check if airborne right in front of a climbable ledge
	if tryLedgeVault(char, hum, root) then
		return
	end

	-- 5. Buffer Jump Input for exact landing frame (Double Jump removed per user request)
	STATE.jumpBufferUntil = now + CFG.JUMP_BUFFER_TIME
end

local function bindCharacter(char: Model): ()
	for _, conn in ipairs(STATE.charConns) do
		conn:Disconnect()
	end
	table.clear(STATE.charConns)
	cancelManeuvers(false)

	STATE.activeChar = char
	STATE.activeScale = getCharScale(char)
	STATE.charges = CFG.MAX_CHARGES
	STATE.airJumpUsed = false
	STATE.peakFallSpeed = 0
	STATE.prevYaw = nil
	STATE.locomotionDist = 0
	STATE.lastStepCycle = 0

	local hum = char:WaitForChild("Humanoid", 8)
	local root = char:WaitForChild("HumanoidRootPart", 8)
	if not hum or not hum:IsA("Humanoid") or not root or not root:IsA("BasePart") then
		return
	end
	STATE.activeHum = hum
	STATE.activeRoot = root

	-- Completely silence Roblox's default Jumping, FreeFalling & Landing sounds (clears SoundId so
	-- RbxCharacterSounds cannot emit even a 1-frame audio blip when jumping or landing!).
	-- Running / Climbing / Swimming / Splash sounds remain intact.
	local mutedSounds: { [Sound]: boolean } = {}
	local function muteDefaultJumpSound(inst: Instance): ()
		if not inst:IsA("Sound") or mutedSounds[inst] then
			return
		end
		if inst.Name ~= "Jumping" and inst.Name ~= "FreeFalling" and inst.Name ~= "Landing" then
			return
		end
		mutedSounds[inst] = true
		local function silence()
			if inst.SoundId ~= "" then
				inst.SoundId = ""
			end
			if inst.Volume ~= 0 then
				inst.Volume = 0
			end
			if inst.Playing then
				inst:Stop()
			end
		end
		silence()
		table.insert(STATE.charConns, inst:GetPropertyChangedSignal("SoundId"):Connect(silence))
		table.insert(STATE.charConns, inst:GetPropertyChangedSignal("Volume"):Connect(silence))
		table.insert(STATE.charConns, inst:GetPropertyChangedSignal("Playing"):Connect(silence))
	end
	for _, d in ipairs(char:GetDescendants()) do
		muteDefaultJumpSound(d)
	end
	table.insert(STATE.charConns, char.DescendantAdded:Connect(muteDefaultJumpSound))

	table.insert(STATE.charConns, char:GetAttributeChangedSignal("CharacterVisualScale"):Connect(function()
		STATE.activeScale = getCharScale(char)
	end))

	table.insert(STATE.charConns, hum.Died:Connect(function()
		cancelManeuvers(false)
		publishAttributes()
	end))

	table.insert(STATE.charConns, hum.StateChanged:Connect(function(_, newState: Enum.HumanoidStateType)
		local now = os.clock()
		if newState == Enum.HumanoidStateType.Landed then
			STATE.airJumpUsed = false
			STATE.lastGroundedAt = now

			-- Weighted landing impact squash, dust & SFX (only on high drops >72 studs/s, never normal flat jumps!)
			local fallSpd = STATE.peakFallSpeed
			STATE.peakFallSpeed = 0
			if fallSpd > 72 and not isRidingVehicle(char, hum) then
				local norm = math.clamp((fallSpd - 20) / 55, 0.15, 1.0)
				STATE.landVel = math.max(STATE.landVel, 4.8 + 5.2 * norm)
				local bootPos = root.Position - Vector3.new(0, hum.HipHeight + 0.7 * STATE.activeScale, 0)
				spawnDustPuff(bootPos, getMaterialDustColor(hum.FloorMaterial), 1.1, 2.8 + 1.8 * norm, 0.30)
				if norm > 0.55 then
					spawnAirRing(bootPos, COLORS.BONE, 1.2, 4.4 * norm, 0.22)
				end
				AudioController.PlayMovementLand(norm)
			end

			-- Execute buffered jump frame-perfectly on touchdown!
			if now <= STATE.jumpBufferUntil and not isRidingVehicle(char, hum) then
				STATE.jumpBufferUntil = -10
				STATE.lastJumpAt = now
				task.defer(function()
					if hum.Parent and hum.Health > 0 then
						hum.Jump = true
					end
				end)
			end
		elseif newState == Enum.HumanoidStateType.Jumping then
			STATE.lastJumpAt = now
		end
	end))
end

-- Build Ultra-Clean Auto-Fading Agility Charge Micro-HUD (Right above BottomVitalsDock)
local function buildAgilityMicroHud(parentGui: ScreenGui): ()
	local existing = parentGui:FindFirstChild("MovementAgilityHud")
	if existing then
		existing:Destroy()
	end

	local wrap = Instance.new("Frame")
	wrap.Name = "MovementAgilityHud"
	wrap.AnchorPoint = Vector2.new(0.5, 1)
	wrap.Position = UDim2.new(0.5, 0, 1, -150)
	wrap.Size = UDim2.fromOffset(224, 18)
	wrap.BackgroundTransparency = 1
	wrap.Visible = false
	wrap.ZIndex = 10
	wrap.Parent = parentGui
	UI.container = wrap

	local sc = Instance.new("UIScale")
	sc.Scale = 1
	sc.Parent = wrap
	UI.containerScale = sc

	local lbl = Instance.new("TextLabel")
	lbl.Name = "ManeuverBadge"
	lbl.Position = UDim2.fromOffset(0, 0)
	lbl.Size = UDim2.fromOffset(72, 16)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = "AGILITY"
	lbl.TextSize = 9
	lbl.TextXAlignment = Enum.TextXAlignment.Right
	lbl.TextColor3 = COLORS.GOLD
	lbl.Parent = wrap
	UI.statusLbl = lbl

	table.clear(UI.chargeFills)
	table.clear(UI.chargeStrokes)

	for i = 1, CFG.MAX_CHARGES do
		local slot = Instance.new("Frame")
		slot.Name = "ChargeSlot_" .. tostring(i)
		slot.Position = UDim2.fromOffset(78 + (i - 1) * 72, 4)
		slot.Size = UDim2.fromOffset(66, 8)
		slot.BackgroundColor3 = COLORS.OBS_DEEP
		slot.BackgroundTransparency = 0.15
		slot.ClipsDescendants = true
		slot.Parent = wrap

		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 4)
		c.Parent = slot

		local st = Instance.new("UIStroke")
		st.Color = COLORS.BORDER
		st.Thickness = 1.1
		st.Parent = slot
		UI.chargeStrokes[i] = st

		local fill = Instance.new("Frame")
		fill.Name = "Fill"
		fill.Size = UDim2.fromScale(1, 1)
		fill.BackgroundColor3 = COLORS.GOLD
		fill.BorderSizePixel = 0
		fill.Parent = slot

		local fc = Instance.new("UICorner")
		fc.CornerRadius = UDim.new(0, 4)
		fc.Parent = fill

		UI.chargeFills[i] = fill
	end
end

local function updateAgilityHud(dt: number, now: number): ()
	local wrap = UI.container
	local statusLbl = UI.statusLbl
	if not wrap or not statusLbl then
		return
	end

	local activeNow = STATE.isSliding
		or STATE.isDashing
		or STATE.isCrouching
		or STATE.charges < (CFG.MAX_CHARGES - 0.01)
		or (now - STATE.lastAgilityActivityAt) < 1.25

	local targetAlpha = if activeNow then 1 else 0
	STATE.hudFadeAlpha += (targetAlpha - STATE.hudFadeAlpha) * (1 - math.exp(-10 * dt))
	if STATE.hudFadeAlpha < 0.02 then
		wrap.Visible = false
		return
	end
	wrap.Visible = true

	if STATE.isSliding then
		statusLbl.Text = "SLIDING"
		statusLbl.TextColor3 = COLORS.GOLD
	elseif STATE.isDashing then
		statusLbl.Text = "DASH"
		statusLbl.TextColor3 = COLORS.CYAN
	elseif now < STATE.vaultPoseUntil then
		statusLbl.Text = "VAULT"
		statusLbl.TextColor3 = COLORS.GREEN
	elseif now < STATE.doubleJumpPoseUntil then
		statusLbl.Text = "AIR JUMP"
		statusLbl.TextColor3 = COLORS.CYAN
	elseif STATE.isCrouching then
		statusLbl.Text = "CROUCH"
		statusLbl.TextColor3 = COLORS.BONE
	else
		statusLbl.Text = "AGILITY"
		statusLbl.TextColor3 = COLORS.GOLD
	end
	statusLbl.TextTransparency = 1 - STATE.hudFadeAlpha

	for i = 1, CFG.MAX_CHARGES do
		local fill = UI.chargeFills[i]
		local st = UI.chargeStrokes[i]
		if fill and st then
			local seg = math.clamp(STATE.charges - (i - 1), 0, 1)
			fill.Size = UDim2.fromScale(seg, 1)
			fill.BackgroundColor3 = if seg >= 0.99 then COLORS.GOLD else COLORS.CYAN
			fill.BackgroundTransparency = 1 - STATE.hudFadeAlpha
			st.Color = if seg >= 0.99 then COLORS.GOLD_DIM else COLORS.BORDER
			st.Transparency = 1 - STATE.hudFadeAlpha * 0.85
			local parentFrame = fill.Parent
			if parentFrame and parentFrame:IsA("Frame") then
				parentFrame.BackgroundTransparency = 1 - STATE.hudFadeAlpha * 0.85
			end
		end
	end
end

-- Per-Frame Physics, Momentum WalkSpeed, Slide/Dash Progression & Camera Offsets
local function stepRender(dt: number): ()
	local clampedDt = math.min(dt, 0.05)
	local now = os.clock()
	local char, hum, root = getLocalCharParts()
	if not char or not hum or not root then
		cancelManeuvers(false)
		STATE.slideCamEnv = 0
		STATE.fovBonus = 0
		STATE.camOffsetY = 0
		publishAttributes()
		updateAgilityHud(clampedDt, now)
		return
	end

	-- Respect Vehicles 100% (Motorbike / Sedan / Van / Coupe)
	if isRidingVehicle(char, hum) then
		cancelManeuvers(false)
		STATE.sprintBlend = 0
		STATE.crouchBlend = 0
		STATE.slideBlend = 0
		STATE.slideCamEnv = 0
		STATE.dashBlend = 0
		STATE.fovBonus += (0 - STATE.fovBonus) * (1 - math.exp(-12 * clampedDt))
		STATE.camOffsetY += (0 - STATE.camOffsetY) * (1 - math.exp(-12 * clampedDt))
		publishAttributes()
		updateAgilityHud(clampedDt, now)
		return
	end

	local scale = STATE.activeScale
	local holdingGun = isHoldingWeapon(char)
	local grounded = hum.FloorMaterial ~= Enum.Material.Air
	local vel = root.AssemblyLinearVelocity
	local flatVel = Vector3.new(vel.X, 0, vel.Z)
	local horizSpeed = flatVel.Magnitude
	local moveMag = hum.MoveDirection.Magnitude

	-- Recharge Agility Charges smoothly
	if not STATE.isSliding and not STATE.isDashing and STATE.charges < CFG.MAX_CHARGES then
		STATE.charges = math.min(CFG.MAX_CHARGES, STATE.charges + clampedDt / CFG.CHARGE_RECHARGE_SEC)
	end

	-- Track grounding & fall speed for Coyote Time + Landing Squash
	if grounded then
		STATE.lastGroundedAt = now
		if (now - STATE.lastJumpAt) > 0.18 then
			STATE.airJumpUsed = false
		end
	else
		if vel.Y < -STATE.peakFallSpeed then
			STATE.peakFallSpeed = -vel.Y
		end
	end

	-- Update Landing Compression Spring (crisp damped harmonic spring)
	if STATE.landSquash > 0.001 or math.abs(STATE.landVel) > 0.01 then
		local springForce = -110 * STATE.landSquash - 16 * STATE.landVel
		STATE.landVel += springForce * clampedDt
		STATE.landSquash = math.clamp(STATE.landSquash + STATE.landVel * clampedDt, 0, 1.2)
		if STATE.landSquash < 0.003 and math.abs(STATE.landVel) < 0.03 then
			STATE.landSquash = 0
			STATE.landVel = 0
		end
	end

	-- 1. Active Tactical Knee-Slide progression
	if STATE.isSliding then
		local elapsed = now - STATE.slideStartAt
		local rp = buildRaycastParams(char)

		-- Stop cleanly if sliding directly into a solid wall
		local wallCheck = Workspace:Raycast(root.Position, STATE.slideDir * (2.6 * scale), rp)
		if wallCheck and wallCheck.Instance and wallCheck.Instance.CanCollide then
			cancelManeuvers(true, true)
			STATE.slideEndAt = now
		else
			-- Slope check: downhill boosts speed & extends slide; uphill ends slightly earlier!
			local slopeBoost = 0
			local groundHit = Workspace:Raycast(root.Position, Vector3.new(0, -(hum.HipHeight + 3.2 * scale), 0), rp)
			if groundHit then
				local downDot = groundHit.Normal:Dot(STATE.slideDir)
				if downDot > 0.06 then
					slopeBoost = math.clamp(downDot * 22, 0, 14)
					STATE.slideDuration = math.min(CFG.SLIDE_BASE_DURATION + CFG.SLIDE_MAX_SLOPE_BONUS, STATE.slideDuration + clampedDt * 0.45)
				elseif downDot < -0.10 then
					slopeBoost = -8
				end
			end

			-- Silky C2 quintic push-in -> smooth cosine glide back into sprint speed!
			local progress = math.clamp(elapsed / math.max(0.15, STATE.slideDuration), 0, 1)
			local rampIn = qstep(0.0, 0.14, progress)
			local glideDecay = 0.5 * (1 + math.cos(math.pi * qstep(0.14, 1.0, progress)))
			local baseSlideSpd = CFG.SLIDE_END_SPEED + (CFG.SLIDE_START_SPEED - CFG.SLIDE_END_SPEED) * glideDecay
			local curSpeed = lerpNum(CFG.SPRINT_SPEED, baseSlideSpd, rampIn) + slopeBoost

			-- Subtle gentle steering while sliding!
			if moveMag > 0.15 then
				local steerDir = Vector3.new(hum.MoveDirection.X, 0, hum.MoveDirection.Z)
				if steerDir.Magnitude > 0.1 then
					STATE.slideDir = STATE.slideDir:Lerp(steerDir.Unit, 1 - math.exp(-2.8 * clampedDt)).Unit
				end
			end

			setHorizontalVelocity(root, STATE.slideDir * math.max(12, curSpeed), 26000)

			-- Trailing boot dust wake + golden-amber asphalt friction sparks!
			local floorY = if groundHit then groundHit.Position.Y else (root.Position.Y - (hum.HipHeight + 0.72 * scale))
			STATE.slideTrailAccum += clampedDt
			if grounded and progress >= 0.08 and progress <= 0.80 and STATE.slideTrailAccum >= 0.055 then
				STATE.slideTrailAccum = 0
				local bootPos = Vector3.new(root.Position.X, floorY + 0.16 * scale, root.Position.Z) - STATE.slideDir * (0.65 * scale)
				spawnDustPuff(bootPos, getMaterialDustColor(hum.FloorMaterial), 0.55, 1.95, 0.26)
			end

			STATE.slideSparkAccum += clampedDt
			if grounded and progress >= 0.12 and progress <= 0.74 and STATE.slideSparkAccum >= 0.032 then
				STATE.slideSparkAccum = 0
				local rightVec = Vector3.new(-STATE.slideDir.Z, 0, STATE.slideDir.X)
				local hardFloor = isHardSparkMaterial(hum.FloorMaterial)
				local sparkCol = if hardFloor then nil else getMaterialDustColor(hum.FloorMaterial)
				local kneeOrigin = Vector3.new(root.Position.X, floorY + 0.10 * scale, root.Position.Z)
					- rightVec * (0.42 * scale)
					- STATE.slideDir * (0.25 * scale)
				local heelOrigin = Vector3.new(root.Position.X, floorY + 0.10 * scale, root.Position.Z)
					+ rightVec * (0.35 * scale)
					+ STATE.slideDir * (1.05 * scale)
				spawnSlideSpark(kneeOrigin, -STATE.slideDir, sparkCol)
				if hardFloor then
					spawnSlideSpark(heelOrigin, -STATE.slideDir, nil)
				end
			end

			if elapsed >= STATE.slideDuration or not grounded then
				STATE.isSliding = false
				STATE.slideEndAt = now
				STATE.slideExitStartAt = now
				clearLinearVelocity()
				-- Keep crouched if still holding Ctrl after slide, otherwise flow seamlessly right back into run!
				STATE.isCrouching = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) and grounded
			end
		end
	end

	-- 2. Active 8-Way Combat Dash progression
	if STATE.isDashing then
		local elapsed = now - STATE.dashStartAt
		local rp = buildRaycastParams(char)
		local wallCheck = Workspace:Raycast(root.Position, STATE.dashDir * (2.6 * scale), rp)
		if (wallCheck and wallCheck.Instance and wallCheck.Instance.CanCollide) or elapsed >= CFG.DASH_DURATION then
			STATE.isDashing = false
			STATE.dashEndAt = now
			clearLinearVelocity()
		else
			local t = math.clamp(elapsed / CFG.DASH_DURATION, 0, 1)
			-- Natural athletic velocity curve: brisk 15% push-off acceleration -> smooth cubic ease-out glide into run speed
			local curSpeed: number
			if t < 0.15 then
				local p = t / 0.15
				curSpeed = CFG.DASH_START_SPEED * (0.76 + 0.24 * p)
			else
				local p = (t - 0.15) / 0.85
				local easeOut = 1 - (1 - p) * (1 - p) * (1 - p)
				curSpeed = CFG.DASH_START_SPEED + (CFG.DASH_END_SPEED - CFG.DASH_START_SPEED) * easeOut
			end
			setHorizontalVelocity(root, STATE.dashDir * curSpeed, 26000)

			-- Spawn 2 extra glowing Noir-Gold afterimages mid-dash
			local stepTarget = math.floor(t * 3)
			if stepTarget > STATE.dashAfterimageStep and STATE.dashAfterimageStep < 2 then
				STATE.dashAfterimageStep = stepTarget
				spawnDashAfterimage(char)
			end
		end
	end

	-- 3. Smooth Zero-Latency Momentum WalkSpeed (when unarmed & not in Medkit 28 adrenaline boost!)
	local lp = Players.LocalPlayer
	local isWeaponBlockingSprint = holdingGun
		and (lp:GetAttribute("WeaponIsAimingADS") == true
			or lp:GetAttribute("WeaponIsScoped") == true
			or lp:GetAttribute("WeaponIsReloading") == true)
	local wantSprint = (STATE.isShiftHeld or STATE.autoSprint)
		and moveMag > 0.14
		and not STATE.isSliding
		and not STATE.isDashing
		and not isWeaponBlockingSprint
	if STATE.isShiftHeld and STATE.isCrouching then
		STATE.isCrouching = false
	end
	if STATE.isCrouching then
		wantSprint = false
	end

	if not holdingGun and not STATE.isSliding and not STATE.isDashing then
		-- Smoothly ramp momentum WalkSpeed up to 28.5 & back down cleanly (respects >29.5 speed buffs!)
		if hum.WalkSpeed <= 29.2 then
			local targetSpd = if STATE.isCrouching
				then CFG.CROUCH_SPEED
				elseif wantSprint then CFG.SPRINT_SPEED
				else CFG.WALK_SPEED
			local rate = if targetSpd > hum.WalkSpeed then CFG.ACCEL_RATE else CFG.DECEL_RATE
			hum.WalkSpeed = hum.WalkSpeed + (targetSpd - hum.WalkSpeed) * (1 - math.exp(-rate * clampedDt))
		end
	end

	-- 4. Update Smooth Blends (Sprint, Crouch, Slide, Dash, Turn Banking, Footstep Dust)
	local sprintRate = if wantSprint and grounded then 10 else 18
	STATE.sprintBlend += ((if wantSprint and grounded then 1 else 0) - STATE.sprintBlend) * (1 - math.exp(-sprintRate * clampedDt))
	STATE.crouchBlend += ((if STATE.isCrouching and not STATE.isSliding then 1 else 0) - STATE.crouchBlend) * (1 - math.exp(-14 * clampedDt))
	STATE.slideBlend += ((if STATE.isSliding then 1 else 0) - STATE.slideBlend) * (1 - math.exp(-18 * clampedDt))
	STATE.dashBlend += ((if STATE.isDashing then 1 else 0) - STATE.dashBlend) * (1 - math.exp(-22 * clampedDt))

	-- Compute smooth turn rate for athletic corner banking!
	local _, curYaw, _ = root.CFrame:ToOrientation()
	local targetBank = 0
	if STATE.prevYaw ~= nil and horizSpeed > 8 and grounded and not STATE.isSliding then
		local dYaw = math.atan2(math.sin(curYaw - STATE.prevYaw), math.cos(curYaw - STATE.prevYaw))
		local yawRate = dYaw / math.max(0.008, clampedDt)
		local spdNorm = math.clamp((horizSpeed - 6) / 20, 0, 1)
		targetBank = math.clamp(yawRate * 0.048 * spdNorm, -math.rad(13), math.rad(13))
	end
	STATE.prevYaw = curYaw
	STATE.bankRoll += (targetBank - STATE.bankRoll) * (1 - math.exp(-12 * clampedDt))

	local targetFwdLean = if grounded and horizSpeed > 4
		then math.clamp((horizSpeed - 6) / 22, 0, 1) * math.rad(10.5)
		else 0
	STATE.forwardLean += (targetFwdLean - STATE.forwardLean) * (1 - math.exp(-10 * clampedDt))

	-- Stride distance & sprint footstep boot dust puffs + subtle Combat Arena sprint footfalls!
	if grounded and horizSpeed > 1.5 and not STATE.isSliding and not STATE.isDashing then
		STATE.locomotionDist += horizSpeed * clampedDt
		if STATE.sprintBlend > 0.50 then
			local stepCycle = math.floor(STATE.locomotionDist / (5.6 * scale))
			if stepCycle ~= STATE.lastStepCycle then
				STATE.lastStepCycle = stepCycle
				local side = if (stepCycle % 2) == 0 then 0.55 else -0.55
				local bootPos = (root.CFrame * CFrame.new(side * scale, -(hum.HipHeight + 0.72 * scale), 0.35 * scale)).Position
				spawnDustPuff(bootPos, getMaterialDustColor(hum.FloorMaterial), 0.38, 1.25, 0.22)
			end
		end
	end

	-- 5. Dynamic FOV Punch + Smooth C2 Camera Bell Envelope (published for WeaponController unified blending!)
	local targetSlideCamEnv = 0.0
	if STATE.isSliding then
		local slideP = math.clamp((now - STATE.slideStartAt) / math.max(0.15, STATE.slideDuration), 0, 1)
		targetSlideCamEnv = qstep(0.0, 0.24, slideP) * (1 - qstep(0.66, 1.0, slideP))
	end
	STATE.slideCamEnv += (targetSlideCamEnv - STATE.slideCamEnv) * (1 - math.exp(-18 * clampedDt))

	local desiredFovBonus = 0
	if STATE.isSliding then
		desiredFovBonus = 7.5 + 4.8 * STATE.slideCamEnv
	elseif STATE.isDashing then
		desiredFovBonus = 10.0
	elseif now < STATE.doubleJumpPoseUntil then
		desiredFovBonus = 4.5
	elseif STATE.sprintBlend > 0.05 then
		desiredFovBonus = 7.5 * STATE.sprintBlend
	end
	STATE.fovBonus += (desiredFovBonus - STATE.fovBonus) * (1 - math.exp(-11 * clampedDt))

	local sprintBobY = if not holdingGun and STATE.sprintBlend > 0.1 and grounded
		then math.sin(STATE.locomotionDist * 0.72) * 0.09 * STATE.sprintBlend * scale
		else 0
	local landDipY = -0.34 * STATE.landSquash * scale
	local slideDropY = -1.38 * STATE.slideCamEnv * scale
	local unarmedCrouchDropY = if not holdingGun then (-1.06 * STATE.crouchBlend * scale) else 0
	local desiredCamY = slideDropY + unarmedCrouchDropY + landDipY + sprintBobY
	STATE.camOffsetY += (desiredCamY - STATE.camOffsetY) * (1 - math.exp(-16 * clampedDt))

	publishAttributes()
	updateAgilityHud(clampedDt, now)
end

-- Post-Animator Procedural R15 Body Articulation (Runs on Stepped!)
local function stepProceduralBody(): ()
	local char, hum, root = getLocalCharParts()
	if not char or not hum or not root or isRidingVehicle(char, hum) then
		return
	end

	local now = os.clock()
	local stepDt = if STATE.lastSteppedAt > 0 then math.clamp(now - STATE.lastSteppedAt, 0.001, 0.04) else (1 / 60)
	STATE.lastSteppedAt = now
	local scale = STATE.activeScale
	local holdingGun = isHoldingWeapon(char)
	local rootMotor = getMotor(char, "LowerTorso", "Root")
	local waistMotor = getMotor(char, "UpperTorso", "Waist")
	if not rootMotor or not waistMotor then
		return
	end

	local neckMotor = getMotor(char, "Head", "Neck")
	local lHip = getMotor(char, "LeftUpperLeg", "LeftHip")
	local rHip = getMotor(char, "RightUpperLeg", "RightHip")
	local lKnee = getMotor(char, "LeftLowerLeg", "LeftKnee")
	local rKnee = getMotor(char, "RightLowerLeg", "RightKnee")
	local lAnkle = getMotor(char, "LeftFoot", "LeftAnkle")
	local rAnkle = getMotor(char, "RightFoot", "RightAnkle")
	local lShoulder = getMotor(char, "LeftUpperArm", "LeftShoulder")
	local rShoulder = getMotor(char, "RightUpperArm", "RightShoulder")
	local lElbow = getMotor(char, "LeftLowerArm", "LeftElbow")
	local rElbow = getMotor(char, "RightLowerArm", "RightElbow")
	local lWrist = getMotor(char, "LeftHand", "LeftWrist")
	local rWrist = getMotor(char, "RightHand", "RightWrist")

	-- A. v3 ZERO-SHAKE JOHN WICK / COD TACTICAL KNEE-SLIDE
	-- Snapshots calm pre-slide transforms once and 100% overrides active motors from persistent
	-- smoothed CFrames so Roblox's 3x-speed running Animator NEVER shakes the hands or limbs!
	local exitElapsed = now - STATE.slideExitStartAt
	local inSlideExit = (not STATE.isSliding) and STATE.slidePoseSeeded and exitElapsed >= 0 and exitElapsed < CFG.SLIDE_EXIT_FADE
	if STATE.isSliding or inSlideExit then
		local motors: { [string]: (Motor6D | AnimationConstraint)? } = {
			Root = rootMotor,
			Waist = waistMotor,
			Neck = neckMotor,
			RHip = rHip,
			RKnee = rKnee,
			RAnk = rAnkle,
			LHip = lHip,
			LKnee = lKnee,
			LAnk = lAnkle,
		}
		if not holdingGun then
			motors.RSh = rShoulder
			motors.RElb = rElbow
			motors.RWrist = rWrist
			motors.LSh = lShoulder
			motors.LElb = lElbow
			motors.LWrist = lWrist
		end

		if not STATE.slidePoseSeeded then
			STATE.slidePoseSeeded = true
			table.clear(STATE.slideMotorCF)
			for name, m in pairs(motors) do
				if m then
					STATE.slideMotorCF[name] = m.Transform
				end
			end
		end

		if STATE.isSliding then
			local hipScale = math.clamp(hum.HipHeight / 2.0, 0.75, 1.65)
			local p = math.clamp((now - STATE.slideStartAt) / math.max(0.15, STATE.slideDuration), 0, 1)
			local shift = qstep(0.18, 0.85, p)
			local rise = math.sin(math.pi * qstep(0.68, 1.00, p)) * 0.85

			local rootPitch = math.rad(lerpNum(28, 15, shift) - 12 * rise)
			local rootYaw = math.rad(lerpNum(-24, -12, shift))
			local rootRoll = math.rad(lerpNum(9.0, 4.5, shift))
			local rootDropY = -(lerpNum(1.04, 0.94, shift) - 0.36 * rise) * hipScale
			local rootOffZ = (lerpNum(0.22, 0.02, shift) - 0.12 * rise) * hipScale

			local waistPitch = math.rad(lerpNum(-18.5, -12.0, shift) - 5 * rise)
			local waistYaw = math.rad(lerpNum(22.0, 11.0, shift))
			local waistRoll = math.rad(lerpNum(-8.2, -4.0, shift))

			local targets: { [string]: CFrame } = {
				Root = CFrame.new(0, rootDropY, rootOffZ) * CFrame.Angles(rootPitch, rootYaw, rootRoll),
				Waist = CFrame.Angles(waistPitch, waistYaw, waistRoll),
				Neck = CFrame.Angles(-(rootPitch + waistPitch) * 0.92, math.rad(lerpNum(2.0, 0.5, shift)), math.rad(lerpNum(-0.8, -0.3, shift))),
				RHip = CFrame.Angles(math.rad(lerpNum(76, 50, shift) - 18 * rise), math.rad(lerpNum(6, 2, shift)), math.rad(lerpNum(10, 4, shift))),
				RKnee = CFrame.Angles(math.rad(lerpNum(-14, -46, shift) - 16 * rise), 0, 0),
				RAnk = CFrame.Angles(math.rad(lerpNum(24, 14, shift)), 0, 0),
				LHip = CFrame.Angles(math.rad(lerpNum(-6, -12, shift) - 14 * rise), math.rad(lerpNum(-8, -3, shift)), math.rad(lerpNum(-22, -10, shift))),
				LKnee = CFrame.Angles(math.rad(lerpNum(-108, -74, shift) + 34 * rise), 0, 0),
				LAnk = CFrame.Angles(math.rad(lerpNum(-26, -12, shift)), 0, 0),
				RSh = CFrame.Angles(math.rad(lerpNum(42, 26, shift) - 20 * rise), math.rad(lerpNum(10, 4, shift)), math.rad(lerpNum(24, 12, shift))),
				RElb = CFrame.Angles(math.rad(lerpNum(36, 44, shift)), 0, 0),
				RWrist = CFrame.identity,
				LSh = CFrame.Angles(math.rad(lerpNum(-32, -14, shift) + 22 * rise), math.rad(lerpNum(-8, -3, shift)), math.rad(lerpNum(-34, -14, shift))),
				LElb = CFrame.Angles(math.rad(lerpNum(18, 34, shift)), 0, 0),
				LWrist = CFrame.identity,
			}

			-- Staggered overlapping-action rates: legs lead (21), hips follow (17), torso/head glide (14-15), arms/wrists stay rock-steady (13-16)!
			local rates: { [string]: number } = {
				Root = 17, Waist = 14, Neck = 15,
				RHip = 21, RKnee = 21, RAnk = 19,
				LHip = 21, LKnee = 21, LAnk = 19,
				RSh = 13, RElb = 14, RWrist = 16,
				LSh = 13, LElb = 14, LWrist = 16,
			}

			for name, m in pairs(motors) do
				if m then
					local prev = STATE.slideMotorCF[name] or m.Transform
					local a = 1 - math.exp(-(rates[name] or 16) * stepDt)
					local nextCF = prev:Lerp(targets[name], a)
					STATE.slideMotorCF[name] = nextCF
					m.Transform = nextCF
				end
			end
		else
			-- Smoothly hand back to calm normal-speed Animator once slide speed has settled!
			local exitAlpha = qstep(0, CFG.SLIDE_EXIT_FADE, exitElapsed)
			for name, m in pairs(motors) do
				if m then
					local prev = STATE.slideMotorCF[name]
					if prev then
						local nextCF = prev:Lerp(m.Transform, exitAlpha)
						STATE.slideMotorCF[name] = nextCF
						m.Transform = nextCF
					end
				end
			end
		end
		return
	elseif STATE.slidePoseSeeded then
		STATE.slidePoseSeeded = false
		table.clear(STATE.slideMotorCF)
	end

	-- B. 8-WAY COMBAT DASH TUCK POSE
	if STATE.dashBlend > 0.02 then
		local b = STATE.dashBlend
		local localDash = root.CFrame:VectorToObjectSpace(STATE.dashDir)
		local pitch = math.clamp(localDash.Z * math.rad(24), -math.rad(24), math.rad(24))
		local roll = math.clamp(-localDash.X * math.rad(22), -math.rad(22), math.rad(22))
		rootMotor.Transform = rootMotor.Transform * CFrame.new(0, -0.35 * scale * b, 0) * CFrame.Angles(pitch * b, 0, roll * b)
		if not holdingGun then
			waistMotor.Transform = waistMotor.Transform * CFrame.Angles(pitch * 0.45 * b, 0, roll * 0.45 * b)
		end
		return
	end

	-- C. DOUBLE-JUMP / LEDGE-VAULT ATHLETIC AIR TUCK
	local airBurstAlpha = 0
	if now < STATE.doubleJumpPoseUntil then
		airBurstAlpha = math.clamp((STATE.doubleJumpPoseUntil - now) / 0.30, 0, 1)
	elseif now < STATE.vaultPoseUntil then
		airBurstAlpha = math.clamp((STATE.vaultPoseUntil - now) / 0.28, 0, 1)
	end
	if airBurstAlpha > 0.02 then
		local tuck = math.sin(airBurstAlpha * math.pi)
		rootMotor.Transform = rootMotor.Transform * CFrame.new(0, 0.22 * scale * tuck, 0) * CFrame.Angles(math.rad(-14 * tuck), 0, 0)
		if lHip and rHip and lKnee and rKnee then
			lHip.Transform = lHip.Transform:Lerp(CFrame.Angles(math.rad(68), 0, math.rad(-8)), tuck * 0.8)
			rHip.Transform = rHip.Transform:Lerp(CFrame.Angles(math.rad(52), 0, math.rad(8)), tuck * 0.8)
			lKnee.Transform = lKnee.Transform:Lerp(CFrame.Angles(math.rad(-105), 0, 0), tuck * 0.8)
			rKnee.Transform = rKnee.Transform:Lerp(CFrame.Angles(math.rad(-86), 0, 0), tuck * 0.8)
		end
		return
	end

	-- D. UNARMED FULL-BODY PROCEDURAL POLISH (Sprint Lean, Turn Banking, Universal Crouch & Landing Squash!)
	-- (When holding a weapon, WeaponController owns standing/crouch/strafe locomotion cleanly!)
	if holdingGun then
		-- Still apply crisp landing impact squash subtly even while armed!
		if STATE.landSquash > 0.02 then
			rootMotor.Transform = rootMotor.Transform * CFrame.new(0, -0.38 * scale * STATE.landSquash, 0)
		end
		return
	end

	local grounded = hum.FloorMaterial ~= Enum.Material.Air
	local crouchDrop = -1.04 * scale * STATE.crouchBlend
	local landDrop = -0.42 * scale * STATE.landSquash
	local sprintBob = if STATE.sprintBlend > 0.08 and grounded
		then math.abs(math.sin(STATE.locomotionDist * 0.68)) * 0.10 * scale * STATE.sprintBlend
		else 0

	rootMotor.Transform = rootMotor.Transform
		* CFrame.new(0, crouchDrop + landDrop + sprintBob, 0)
		* CFrame.Angles(0, 0, STATE.bankRoll * 0.45)

	local strideTwist = if STATE.sprintBlend > 0.08 and grounded
		then math.sin(STATE.locomotionDist * 0.68) * math.rad(7.5) * STATE.sprintBlend
		else 0
	local crouchLean = math.rad(11) * STATE.crouchBlend
	local landPitch = math.rad(9) * STATE.landSquash
	waistMotor.Transform = waistMotor.Transform
		* CFrame.Angles(-(STATE.forwardLean + crouchLean + landPitch), strideTwist, STATE.bankRoll * 0.72)

	-- Unarmed Universal Crouch Leg Flex (even while crouch-walking!)
	if STATE.crouchBlend > 0.01 and grounded and lHip and rHip and lKnee and rKnee then
		local moveMag = math.clamp(hum.MoveDirection.Magnitude, 0, 1)
		local cStride = math.sin(STATE.locomotionDist * 0.75) * moveMag * math.rad(24)
		lHip.Transform = lHip.Transform:Lerp(CFrame.Angles(math.rad(54) + cStride, 0, math.rad(-5)), STATE.crouchBlend)
		rHip.Transform = rHip.Transform:Lerp(CFrame.Angles(math.rad(46) - cStride, 0, math.rad(5)), STATE.crouchBlend)
		lKnee.Transform = lKnee.Transform:Lerp(CFrame.Angles(math.rad(-88) - math.max(0, -cStride) * 0.4, 0, 0), STATE.crouchBlend)
		rKnee.Transform = rKnee.Transform:Lerp(CFrame.Angles(math.rad(-82) - math.max(0, cStride) * 0.4, 0, 0), STATE.crouchBlend)
		if lAnkle then lAnkle.Transform = lAnkle.Transform:Lerp(CFrame.Angles(math.rad(34), 0, 0), STATE.crouchBlend) end
		if rAnkle then rAnkle.Transform = rAnkle.Transform:Lerp(CFrame.Angles(math.rad(34), 0, 0), STATE.crouchBlend) end
	elseif STATE.landSquash > 0.04 and grounded and lHip and rHip and lKnee and rKnee then
		-- Springy knee absorption on heavy landings!
		local sq = math.clamp(STATE.landSquash, 0, 1)
		lHip.Transform = lHip.Transform * CFrame.Angles(math.rad(26 * sq), 0, 0)
		rHip.Transform = rHip.Transform * CFrame.Angles(math.rad(26 * sq), 0, 0)
		lKnee.Transform = lKnee.Transform * CFrame.Angles(math.rad(-44 * sq), 0, 0)
		rKnee.Transform = rKnee.Transform * CFrame.Angles(math.rad(-44 * sq), 0, 0)
	end
end

function MovementController.IsSlidingOrDashing(): boolean
	return STATE.isSliding or STATE.isDashing
end

function MovementController.SetAutoSprint(enabled: boolean): ()
	STATE.autoSprint = enabled
	Players.LocalPlayer:SetAttribute("AutoSprintEnabled", enabled)
end

function MovementController.IsAutoSprint(): boolean
	return STATE.autoSprint
end

function MovementController.TriggerSlideOrCrouch(): ()
	local char, hum = getLocalCharParts()
	if not char or not hum or isRidingVehicle(char, hum) then
		return
	end
	if STATE.isSliding then
		cancelManeuvers(false, true)
		STATE.slideEndAt = os.clock()
		STATE.lastAgilityActivityAt = os.clock()
		return
	end
	if not tryStartSlide() then
		STATE.isCrouching = not STATE.isCrouching
		STATE.lastAgilityActivityAt = os.clock()
	end
end

function MovementController.TriggerDash(): ()
	tryStartDash()
end

function MovementController.ToggleTouchSprint(): boolean
	STATE.autoSprint = not STATE.autoSprint
	Players.LocalPlayer:SetAttribute("AutoSprintEnabled", STATE.autoSprint)
	if STATE.autoSprint then
		STATE.isCrouching = false
	end
	return STATE.autoSprint
end

function MovementController.IsSprinting(): boolean
	return STATE.isShiftHeld or STATE.autoSprint
end

function MovementController.Init(hudGui: ScreenGui): ()
	if STATE.initialized then
		return
	end
	STATE.initialized = true

	buildAgilityMicroHud(hudGui)

	local lp = Players.LocalPlayer
	if lp.Character then
		task.spawn(bindCharacter, lp.Character)
	end
	lp.CharacterAdded:Connect(function(char: Model)
		task.spawn(bindCharacter, char)
	end)

	-- Keyboard & Gamepad Movement Inputs
	UserInputService.InputBegan:Connect(function(input: InputObject, gp: boolean)
		if gp or UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.LeftShift then
			STATE.isShiftHeld = true
			STATE.isCrouching = false
		elseif input.KeyCode == Enum.KeyCode.LeftControl then
			local char, hum = getLocalCharParts()
			if not char or not hum or isRidingVehicle(char, hum) then
				return
			end
			-- Combat Arena Slide-Cancel: tapping [Ctrl] again mid-slide snaps right back into agile sprint!
			if STATE.isSliding then
				cancelManeuvers(false)
				STATE.slideEndAt = os.clock()
				STATE.lastAgilityActivityAt = os.clock()
				return
			end
			-- Sprinting -> Tactical Knee-Slide! Otherwise -> Toggle Smooth Universal Crouch!
			if not tryStartSlide() then
				STATE.isCrouching = not STATE.isCrouching
				STATE.lastAgilityActivityAt = os.clock()
			end
		elseif input.KeyCode == Enum.KeyCode.Q then
			-- Respect Sniper Scope on [Q]; for all other weapons & unarmed, trigger 8-Way Combat Dash!
			local char = Players.LocalPlayer.Character
			if char then
				local _, wid = isHoldingWeapon(char)
				if wid and SCOPE_RIFLE_IDS[wid] then
					return
				end
			end
			tryStartDash()
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.LeftShift then
			STATE.isShiftHeld = false
		end
	end)

	UserInputService.WindowFocusReleased:Connect(function()
		STATE.isShiftHeld = false
	end)

	-- Unified JumpRequest covers Keyboard [Space], Mobile Touch Jump Button & Gamepad [A]!
	UserInputService.JumpRequest:Connect(function()
		if UserInputService:GetFocusedTextBox() then
			return
		end
		handleJumpInput()
	end)

	-- Stepped runs right after Roblox Animator -> drives crisp R15 Slide, Dash, Tuck, Banking & Crouch poses!
	RunService.Stepped:Connect(function()
		stepProceduralBody()
	end)

	-- RenderStepped runs smooth physics velocity curves, momentum WalkSpeed & FOV/Camera offsets!
	RunService.RenderStepped:Connect(function(dt: number)
		stepRender(dt)
	end)

	-- Combat Arena Signature Camera Dutch-Tilt / Roll (Runs at Camera + 1, strictly BEFORE FPS Viewmodel at Camera + 2!)
	RunService:BindToRenderStep("CombatArenaCameraTilt", Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local clampedDt = math.min(dt, 0.05)
		local targetRoll = 0
		local lp = Players.LocalPlayer
		local char, hum, root = getLocalCharParts()
		local isScoped = lp:GetAttribute("WeaponIsScoped") == true

		if char and hum and root and not isScoped and not isRidingVehicle(char, hum) then
			local rightDot = cam.CFrame.RightVector:Dot(hum.MoveDirection)
			local is1P = lp:GetAttribute("CombatArena1PActive") == true
			local strafeMaxDeg = if is1P then 2.4 else 1.4
			targetRoll = -rightDot * math.rad(strafeMaxDeg)

			if STATE.isSliding or STATE.slideCamEnv > 0.01 then
				-- Smooth C2 COD tactical knee-slide camera Dutch-tilt!
				targetRoll += math.rad(-5.6) * STATE.slideCamEnv
			elseif STATE.isDashing then
				local dashRight = cam.CFrame.RightVector:Dot(STATE.dashDir)
				targetRoll += -dashRight * math.rad(4.2) * STATE.dashBlend
			end
		end

		STATE.camRollRad += (targetRoll - STATE.camRollRad) * (1 - math.exp(-14 * clampedDt))
		if math.abs(STATE.camRollRad) > 0.0004 then
			cam.CFrame = cam.CFrame * CFrame.Angles(0, 0, STATE.camRollRad)
		end
	end)
end

return MovementController
