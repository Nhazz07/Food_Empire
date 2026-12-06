--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")
local Workspace = game:GetService("Workspace")

local SectorConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("SectorConfig")
)
local BaseService = require("./BaseService")
local PlayerDataService = require("./PlayerDataService")
local MonetizationService = require("./MonetizationService")

local ScooterService = {}

ScooterService.MOTORBIKE_COIN_COST = 3750
ScooterService.SEDAN_COIN_COST = 6250
ScooterService.VAN_COIN_COST = 9000
ScooterService.COUPE_COIN_COST = 13000
ScooterService.ARMOR_PLATE_COST = 3500

ScooterService.PAINTS = {
	Obsidian = { Label = "OBSIDIAN BLACK", Color = Color3.fromRGB(16, 18, 22) },
	Oxblood = { Label = "OXBLOOD CRIMSON", Color = Color3.fromRGB(86, 20, 26) },
	Gunmetal = { Label = "GUNMETAL STEEL", Color = Color3.fromRGB(48, 52, 62) },
	MidnightNavy = { Label = "MIDNIGHT NAVY", Color = Color3.fromRGB(22, 32, 52) },
	BrushedBrass = { Label = "SYNDICATE BRASS", Color = Color3.fromRGB(118, 94, 48) },
}

ScooterService.ENGINE_STAGES = {
	[1] = { Label = "STAGE 1 STOCK", SpeedBonus = 0, NitroBonus = 0, Cost = 0 },
	[2] = { Label = "STAGE 2 SPORT ECU", SpeedBonus = 8, NitroBonus = 10, Cost = 4500 },
	[3] = { Label = "STAGE 3 RACE SUPERBIKE", SpeedBonus = 16, NitroBonus = 20, Cost = 11000 },
}

ScooterService.UNDERGLOWS = {
	None = { Label = "OFF", Color = nil :: Color3?, Cost = 0 },
	Crimson = { Label = "CRIMSON NEON", Color = Color3.fromRGB(255, 36, 56), Cost = 1200 },
	Cyan = { Label = "ELECTRIC CYAN", Color = Color3.fromRGB(42, 224, 255), Cost = 1200 },
	Gold = { Label = "EMPEROR GOLD", Color = Color3.fromRGB(255, 204, 56), Cost = 1200 },
	Violet = { Label = "MIDNIGHT VIOLET", Color = Color3.fromRGB(178, 68, 255), Cost = 1200 },
	Emerald = { Label = "TOXIC EMERALD", Color = Color3.fromRGB(46, 238, 118), Cost = 1200 },
}

ScooterService.DRIFT_SMOKES = {
	Classic = { Label = "CLASSIC WHITE", Color = Color3.fromRGB(210, 214, 222), Cost = 0 },
	Crimson = { Label = "CRIMSON SMOKE", Color = Color3.fromRGB(238, 56, 68), Cost = 900 },
	NeonBlue = { Label = "NEON BLUE", Color = Color3.fromRGB(68, 198, 255), Cost = 900 },
	Gold = { Label = "GOLD DUST", Color = Color3.fromRGB(255, 206, 72), Cost = 900 },
	ToxicGreen = { Label = "TOXIC GREEN", Color = Color3.fromRGB(72, 236, 112), Cost = 900 },
}

local MOTORBIKE_WALK_SPEED = 46
local MOTORBIKE_TURBO_SPEED = 68
local SEDAN_WALK_SPEED = 50
local SEDAN_TURBO_SPEED = 74
local VAN_WALK_SPEED = 46
local VAN_TURBO_SPEED = 68
local COUPE_WALK_SPEED = 62
local COUPE_TURBO_SPEED = 84
local TURBO_DURATION = 4.5
local TURBO_COOLDOWN = 9.0
local NORMAL_WALK_SPEED = 16
local WHEEL_RADIUS = 1.35
local BIKE_WHEEL_RADIUS = 1.32

-- Verified Creator Store & ProSoundEffects real superbike audio layers
local SOUND_BIKE_START = "rbxassetid://9114896953"       -- ProSoundEffects Kawasaki Z1000 ignition crank & bark!
local SOUND_BIKE_IDLE = "rbxassetid://134638037198140"   -- Motorcycle Idle 450cc (warm deep idle thump)
local SOUND_BIKE_DRIVE = "rbxassetid://98812161953798"   -- Smooth inline-4 sportbike steady engine loop
local SOUND_BIKE_HIGH = "rbxassetid://93053081729071"    -- Aggressive high-RPM exhaust bite (full throttle / Nitro)
local SOUND_BIKE_WIND = "rbxassetid://116499982163496"   -- Seamless aerodynamic wind rush loop
local SOUND_BIKE_NITRO = "rbxassetid://130977893661282"  -- Filtered Nitro exhaust surge
local SOUND_BIKE_HORN = "rbxassetid://6518096982"        -- Crisp streetbike horn beep
local SOUND_BIKE_IMPACT = "rbxassetid://9125402735"      -- Heavy vehicle ram / bail-out thud

local activeBikes: { [Player]: Model } = {}
local turboCooldownUntil: { [Player]: number } = {}
local turboToken: { [Player]: number } = {}
local ramHitCooldowns: { [Model]: number } = {}
local lastBikePos: { [Player]: Vector3 } = {}
local lastBikeSampleAt: { [Player]: number } = {}
local recentPeakSpeed: { [Player]: { Speed: number, Dir: Vector3, At: number } } = {}
local isRunning = false
local playerRemovingConn: RBXScriptConnection? = nil
local ramHeartbeatConn: RBXScriptConnection? = nil
local charConns: { [Player]: RBXScriptConnection } = {}

local function getPaintColor(player: Player): Color3
	local pId = PlayerDataService.GetProfile(player).VehiclePaint or "Obsidian"
	local spec = ScooterService.PAINTS[pId]
	return if spec then spec.Color else Color3.fromRGB(16, 18, 22)
end

function ScooterService.OwnsMotorbike(player: Player): boolean
	if PlayerDataService.GetProfile(player).OwnsMotorbike then
		return true
	end
	if MonetizationService.HasPass(player, "DeliveryMotorbike") then
		return true
	end
	return false
end

function ScooterService.OwnsMafiaSedan(player: Player): boolean
	return PlayerDataService.GetProfile(player).OwnsMafiaSedan == true
end

function ScooterService.OwnsArmoredVan(player: Player): boolean
	return PlayerDataService.GetProfile(player).OwnsArmoredVan == true
end

function ScooterService.OwnsGetawayCoupe(player: Player): boolean
	return PlayerDataService.GetProfile(player).OwnsGetawayCoupe == true
end

local function getEngineBonus(player: Player): (number, number)
	local stage = math.clamp(PlayerDataService.GetProfile(player).EngineStage or 1, 1, 3)
	local spec = ScooterService.ENGINE_STAGES[stage] or ScooterService.ENGINE_STAGES[1]
	return spec.SpeedBonus, spec.NitroBonus
end

local function spawnImpactBurst(worldPos: Vector3, color: Color3, count: number, volume: number, pitch: number): ()
	local anchor = Instance.new("Part")
	anchor.Name = "VehicleImpactVFX"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.CFrame = CFrame.new(worldPos)
	anchor.Parent = Workspace

	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(color, Color3.fromRGB(255, 224, 152))
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	sparks.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
	sparks.Lifetime = NumberRange.new(0.25, 0.55)
	sparks.Speed = NumberRange.new(8, 20)
	sparks.SpreadAngle = Vector2.new(75, 75)
	sparks.LightEmission = 0.7
	sparks.Rate = 0
	sparks.Parent = anchor
	sparks:Emit(count)

	local thud = Instance.new("Sound")
	thud.SoundId = SOUND_BIKE_IMPACT
	thud.Volume = volume
	thud.PlaybackSpeed = pitch
	thud.RollOffMaxDistance = 75
	thud.Parent = anchor
	thud:Play()

	Debris:AddItem(anchor, 1.2)
end

local function unmountMotorbike(player: Player, allowBailPhysics: boolean?): string?
	local existing = activeBikes[player]
	local wasMounted = existing ~= nil and existing.Parent ~= nil
	if existing and existing.Parent then
		existing:Destroy()
	end
	activeBikes[player] = nil
	player:SetAttribute("OnScooter", false)

	local bailNotice: string? = nil
	local char = player.Character
	local peakRec = recentPeakSpeed[player]
	lastBikePos[player] = nil
	lastBikeSampleAt[player] = nil
	recentPeakSpeed[player] = nil

	if char then
		local root = char:FindFirstChild("HumanoidRootPart")
		local hum = char:FindFirstChildOfClass("Humanoid")
		local horizVel = if root and root:IsA("BasePart")
			then Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z)
			else Vector3.zero
		local horizSpeed = horizVel.Magnitude
		local moveDir = if horizSpeed > 0.1 then horizVel.Unit elseif root and root:IsA("BasePart") then root.CFrame.LookVector else Vector3.new(0, 0, -1)
		-- Use recent peak server-measured speed (within 0.45s) so client-owned velocity lag never skips high-speed bail-out physics!
		if peakRec and (os.clock() - peakRec.At) <= 0.45 and peakRec.Speed > horizSpeed then
			horizSpeed = peakRec.Speed
			if peakRec.Dir.Magnitude > 0.1 then
				moveDir = peakRec.Dir
			end
		end

		char:SetAttribute("RidingMotorbike", false)
		char:SetAttribute("RidingMafiaSedan", false)
		char:SetAttribute("ActiveVehicleKind", nil)
		char:SetAttribute("BikeTurboActive", false)
		if hum and hum.Health > 0 then
			hum.WalkSpeed = NORMAL_WALK_SPEED
			-- Natural High-Speed Bail-Out Physics: jumping off a moving bike > 22 studs/s causes realistic momentum tumble & road-rash damage!
			if allowBailPhysics and wasMounted and horizSpeed >= 22 and root and root:IsA("BasePart") then
				local prof = PlayerDataService.GetProfile(player)
				local rawDmg = math.clamp(math.floor((horizSpeed - 18) * 0.72), 8, 36)
				local armorMult = if (prof.Armor or 0) > 0 then 0.65 else 1.0
				local finalDmg = math.max(5, math.floor(rawDmg * armorMult))
				hum:TakeDamage(finalDmg)

				-- Forward road-tumble momentum carry + brief fall & recovery!
				root.AssemblyLinearVelocity = moveDir * math.min(horizSpeed * 0.62, 34) + Vector3.new(0, 10, 0)
				pcall(function()
					hum:ChangeState(Enum.HumanoidStateType.FallingDown)
				end)
				task.delay(0.42, function()
					if hum.Parent and hum.Health > 0 then
						pcall(function()
							hum:ChangeState(Enum.HumanoidStateType.GettingUp)
						end)
					end
				end)
				spawnImpactBurst(root.Position - Vector3.new(0, 1.5, 0), Color3.fromRGB(190, 184, 174), 16, 0.55, 0.92)
				local kmh = math.floor(horizSpeed * 2.45)
				bailNotice = string.format("BAILED AT %d KM/H! Road rash (-%d HP) — slow down before jumping off!", kmh, finalDmg)
			end
		end
	end
	return bailNotice
end

local function createRigidPart(
	parent: Instance,
	chassis: BasePart,
	name: string,
	size: Vector3,
	relCF: CFrame,
	color: Color3,
	mat: Enum.Material,
	shape: Enum.PartType?,
	transparency: number?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = chassis.CFrame * relCF
	p.Color = color
	p.Material = mat
	if shape then
		p.Shape = shape
	end
	if transparency then
		p.Transparency = transparency
	end
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = chassis
	weld.Part1 = p
	weld.Parent = p
	return p
end

local function buildSpinningWheel(
	parent: Instance,
	chassis: BasePart,
	jointName: string,
	localOffset: Vector3,
	accentColor: Color3
): Part
	-- Cylinder's local X axis is the axle, so width = X, diameter = Y & Z!
	local tire = Instance.new("Part")
	tire.Name = jointName .. "_Tire"
	tire.Shape = Enum.PartType.Cylinder
	tire.Size = Vector3.new(0.95, WHEEL_RADIUS * 2, WHEEL_RADIUS * 2)
	tire.CFrame = chassis.CFrame * CFrame.new(localOffset)
	tire.Color = Color3.fromRGB(26, 28, 34)
	tire.Material = Enum.Material.SmoothPlastic
	tire.CanCollide = false
	tire.CanTouch = false
	tire.CanQuery = false
	tire.Massless = true
	tire.CastShadow = false
	tire.Parent = parent

	-- Motor6D allows smooth real-time spinning around local X axis!
	local motor = Instance.new("Motor6D")
	motor.Name = jointName
	motor.Part0 = chassis
	motor.Part1 = tire
	motor.C0 = CFrame.new(localOffset)
	motor.C1 = CFrame.new()
	motor.Parent = chassis

	local function addWheelDetail(name: string, size: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?)
		local d = Instance.new("Part")
		d.Name = name
		d.Size = size
		d.CFrame = tire.CFrame * relCF
		d.Color = col
		d.Material = mat
		if shape then
			d.Shape = shape
		end
		d.CanCollide = false
		d.CanTouch = false
		d.CanQuery = false
		d.Massless = true
		d.CastShadow = false
		d.Parent = parent

		local w = Instance.new("WeldConstraint")
		w.Part0 = tire
		w.Part1 = d
		w.Parent = d
	end

	-- Metallic alloy rim, colored rim stripe, brake hub, and crossed spokes (so wheel spin is clearly visible!)
	addWheelDetail("Rim", Vector3.new(1.02, WHEEL_RADIUS * 1.25, WHEEL_RADIUS * 1.25), CFrame.new(), Color3.fromRGB(196, 202, 212), Enum.Material.Metal, Enum.PartType.Cylinder)
	addWheelDetail("RimAccent", Vector3.new(1.04, WHEEL_RADIUS * 1.40, WHEEL_RADIUS * 1.40), CFrame.new(), accentColor, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	addWheelDetail("Hub", Vector3.new(1.16, 0.65, 0.65), CFrame.new(), Color3.fromRGB(64, 70, 82), Enum.Material.Metal, Enum.PartType.Cylinder)
	addWheelDetail("SpokeA", Vector3.new(1.08, 0.28, WHEEL_RADIUS * 1.24), CFrame.new(), Color3.fromRGB(236, 240, 248), Enum.Material.Metal, nil)
	addWheelDetail("SpokeB", Vector3.new(1.08, WHEEL_RADIUS * 1.24, 0.28), CFrame.new(), Color3.fromRGB(236, 240, 248), Enum.Material.Metal, nil)

	return tire
end

local function createWedgePart(
	parent: Instance,
	chassis: BasePart,
	name: string,
	size: Vector3,
	relCF: CFrame,
	color: Color3,
	mat: Enum.Material,
	transparency: number?
): WedgePart
	local p = Instance.new("WedgePart")
	p.Name = name
	p.Size = size
	p.CFrame = chassis.CFrame * relCF
	p.Color = color
	p.Material = mat
	if transparency then
		p.Transparency = transparency
	end
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = chassis
	weld.Part1 = p
	weld.Parent = p
	return p
end

local function buildSuperbikeWheel(
	parent: Instance,
	axleHost: BasePart,
	jointName: string,
	localOffset: Vector3,
	tireWidth: number,
	radius: number,
	rimAccent: Color3
): Part
	-- Cylinder local X = axle width, Y & Z = tire diameter
	local tire = Instance.new("Part")
	tire.Name = jointName .. "_Tire"
	tire.Shape = Enum.PartType.Cylinder
	tire.Size = Vector3.new(tireWidth, radius * 2, radius * 2)
	tire.CFrame = axleHost.CFrame * CFrame.new(localOffset)
	tire.Color = Color3.fromRGB(22, 24, 28)
	tire.Material = Enum.Material.SmoothPlastic
	tire.CanCollide = false
	tire.CanTouch = false
	tire.CanQuery = false
	tire.Massless = true
	tire.CastShadow = false
	tire.Parent = parent

	local motor = Instance.new("Motor6D")
	motor.Name = jointName
	motor.Part0 = axleHost
	motor.Part1 = tire
	motor.C0 = CFrame.new(localOffset)
	motor.C1 = CFrame.new()
	motor.Parent = axleHost

	local function addW(name: string, size: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?)
		local d = Instance.new("Part")
		d.Name = name
		d.Size = size
		d.CFrame = tire.CFrame * relCF
		d.Color = col
		d.Material = mat
		if shape then
			d.Shape = shape
		end
		d.CanCollide = false
		d.CanTouch = false
		d.CanQuery = false
		d.Massless = true
		d.CastShadow = false
		d.Parent = parent
		local w = Instance.new("WeldConstraint")
		w.Part0 = tire
		w.Part1 = d
		w.Parent = d
	end

	-- Dark forged alloy barrel + racing rim pinstripe + ventilated steel brake rotor + 5 crisp racing spokes
	addW("OuterLip", Vector3.new(tireWidth + 0.03, radius * 1.48, radius * 1.48), CFrame.new(), rimAccent, Enum.Material.Metal, Enum.PartType.Cylinder)
	addW("AlloyBarrel", Vector3.new(tireWidth + 0.05, radius * 1.36, radius * 1.36), CFrame.new(), Color3.fromRGB(28, 31, 38), Enum.Material.Metal, Enum.PartType.Cylinder)
	addW("BrakeRotorL", Vector3.new(0.08, radius * 1.10, radius * 1.10), CFrame.new(-tireWidth * 0.48, 0, 0), Color3.fromRGB(194, 200, 212), Enum.Material.Metal, Enum.PartType.Cylinder)
	addW("BrakeRotorR", Vector3.new(0.08, radius * 1.10, radius * 1.10), CFrame.new(tireWidth * 0.48, 0, 0), Color3.fromRGB(194, 200, 212), Enum.Material.Metal, Enum.PartType.Cylinder)
	addW("Hub", Vector3.new(tireWidth + 0.14, 0.56, 0.56), CFrame.new(), Color3.fromRGB(54, 58, 68), Enum.Material.Metal, Enum.PartType.Cylinder)
	for sIdx = 0, 4 do
		local ang = math.rad(sIdx * 36)
		addW(
			"Spoke_" .. tostring(sIdx),
			Vector3.new(tireWidth + 0.08, 0.16, radius * 1.30),
			CFrame.Angles(ang, 0, 0),
			Color3.fromRGB(178, 184, 198),
			Enum.Material.Metal,
			nil
		)
	end

	return tire
end

local function attachMotorbikeSounds(chassis: BasePart): ()
	local function makeLoop(name: string, assetId: string, baseVol: number, basePitch: number, lowGain: number, midGain: number, highGain: number): Sound
		local s = Instance.new("Sound")
		s.Name = name
		s.SoundId = assetId
		s.Looped = true
		s.Volume = baseVol
		s.PlaybackSpeed = basePitch
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance = 10
		s.RollOffMaxDistance = 85
		local eq = Instance.new("EqualizerSoundEffect")
		eq.Name = "ExhaustEQ"
		eq.LowGain = lowGain
		eq.MidGain = midGain
		eq.HighGain = highGain
		eq.Parent = s
		s.Parent = chassis
		s:Play()
		return s
	end

	-- Layer 1: Warm deep idle thump (fades out cleanly above cruising speed)
	makeLoop("EngineIdleLoop", SOUND_BIKE_IDLE, 0.28, 0.94, 4.8, 0.0, -8.5)
	-- Layer 2: Smooth inline-4 superbike drive hum (dynamic throttle-load EQ & tight realistic pitch!)
	makeLoop("EngineDriveLoop", SOUND_BIKE_DRIVE, 0.0, 0.80, 3.8, -2.5, -8.5)
	-- Layer 3: Aggressive high-RPM sport exhaust bite (smoothly opens up above 60% RPM / Full Throttle / Nitro!)
	makeLoop("EngineHighLoop", SOUND_BIKE_HIGH, 0.0, 0.88, 2.2, 1.5, -5.5)
	-- Layer 4: Whisper-soft aerodynamic wind rush at high speed
	makeLoop("WindRushLoop", SOUND_BIKE_WIND, 0.0, 0.95, -4.0, -1.0, -3.5)

	-- Authentic ProSoundEffects Kawasaki Z1000 ignition crank & bark right when mounting!
	local startSfx = Instance.new("Sound")
	startSfx.Name = "EngineStartSFX"
	startSfx.SoundId = SOUND_BIKE_START
	startSfx.Looped = false
	startSfx.Volume = 0.40
	startSfx.PlaybackSpeed = 1.02
	startSfx.RollOffMode = Enum.RollOffMode.InverseTapered
	startSfx.RollOffMinDistance = 12
	startSfx.RollOffMaxDistance = 85
	local stEq = Instance.new("EqualizerSoundEffect")
	stEq.LowGain = 3.5
	stEq.MidGain = 1.0
	stEq.HighGain = -4.5
	stEq.Parent = startSfx
	startSfx.Parent = chassis
	startSfx.TimePosition = 0.0
	startSfx:Play()
	task.delay(1.65, function()
		if startSfx and startSfx.Parent then
			startSfx:Stop()
		end
	end)

	-- Crisp streetbike horn beep (triggered via [R] or Dash HUD Horn button!)
	local horn = Instance.new("Sound")
	horn.Name = "BikeHornSFX"
	horn.SoundId = SOUND_BIKE_HORN
	horn.Looped = false
	horn.Volume = 0.45
	horn.PlaybackSpeed = 1.48
	horn.RollOffMode = Enum.RollOffMode.InverseTapered
	horn.RollOffMinDistance = 14
	horn.RollOffMaxDistance = 110
	horn.Parent = chassis

	-- Subtle filtered exhaust growl ONLY when engaging Nitro Overdrive (never spammed on normal launch!)
	local nitroGrowl = Instance.new("Sound")
	nitroGrowl.Name = "EngineRevBurst"
	nitroGrowl.SoundId = SOUND_BIKE_NITRO
	nitroGrowl.Looped = false
	nitroGrowl.Volume = 0.24
	nitroGrowl.PlaybackSpeed = 0.96
	nitroGrowl.RollOffMode = Enum.RollOffMode.InverseTapered
	nitroGrowl.RollOffMinDistance = 12
	nitroGrowl.RollOffMaxDistance = 95
	local revEq = Instance.new("EqualizerSoundEffect")
	revEq.Name = "ExhaustEQ"
	revEq.LowGain = 4.0
	revEq.MidGain = 0.5
	revEq.HighGain = -7.0
	revEq.Parent = nitroGrowl
	nitroGrowl.Parent = chassis
end

local function mountMotorbike(player: Player): (boolean, string)
	if not ScooterService.OwnsMotorbike(player) then
		return false, "LOCKED_BIKE"
	end

	local char = player.Character
	if not char then
		return false, "Character not loaded"
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
		return false, "Cannot ride right now"
	end

	unmountMotorbike(player)
	hum:UnequipTools()

	-- Sleek Superbike Paint Palette: use player's Syndicate Paint (default Ducati Crimson-Black if Obsidian!)
	local paintId = PlayerDataService.GetProfile(player).VehiclePaint or "Obsidian"
	local bodyColor = if paintId == "Obsidian"
		then Color3.fromRGB(24, 26, 32)
		else getPaintColor(player)
	local accentColor = if paintId == "Oxblood"
		then Color3.fromRGB(232, 188, 72) -- Gold racing accent on Crimson bike
		elseif paintId == "BrushedBrass" then Color3.fromRGB(22, 24, 30)
		else Color3.fromRGB(208, 36, 44) -- Classic Ducati Rosso Corsa racing stripe & calipers!

	local carbon = Color3.fromRGB(20, 22, 27)
	local gunmetal = Color3.fromRGB(48, 52, 62)
	local alloy = Color3.fromRGB(192, 198, 210)
	local usdGold = Color3.fromRGB(218, 172, 58)
	local leather = Color3.fromRGB(24, 25, 30)
	local titanium = Color3.fromRGB(168, 174, 188)
	local heatBlue = Color3.fromRGB(82, 124, 198)

	local bike = Instance.new("Model")
	bike.Name = "FoodDeliveryMotorbike"

	-- Dynamic ground height calculation so tires rest flush on the road even for 1.5x players!
	local groundY = -(root.Size.Y * 0.5 + hum.HipHeight)
	local wheelY = groundY + BIKE_WHEEL_RADIUS

	-- Invisible Chassis Pivot attached to HumanoidRootPart via Motor6D (enables realistic cornering lean & wheelie pitch!)
	local chassis = Instance.new("Part")
	chassis.Name = "BikeChassis"
	chassis.Size = Vector3.new(1.5, 0.9, 5.4)
	chassis.CFrame = root.CFrame * CFrame.new(0, wheelY, 0)
	chassis.Transparency = 1
	chassis.CanCollide = false
	chassis.CanTouch = false
	chassis.CanQuery = false
	chassis.Massless = true
	chassis.CastShadow = false
	chassis.Parent = bike

	local tiltJoint = Instance.new("Motor6D")
	tiltJoint.Name = "BikeTiltJoint"
	tiltJoint.Part0 = root
	tiltJoint.Part1 = chassis
	tiltJoint.C0 = CFrame.new(0, wheelY, 0)
	tiltJoint.C1 = CFrame.new()
	tiltJoint.Parent = chassis

	-- 1. Real Steerable Front Fork & Clip-On Handlebar Assembly (1:1 superbike ergonomics!)
	local steerStem = Instance.new("Part")
	steerStem.Name = "FrontSteerStem"
	steerStem.Size = Vector3.new(0.4, 0.4, 0.4)
	local stemRelCF = CFrame.new(0, 1.95, -1.95) * CFrame.Angles(math.rad(-22), 0, 0)
	steerStem.CFrame = chassis.CFrame * stemRelCF
	steerStem.Transparency = 1
	steerStem.CanCollide = false
	steerStem.CanTouch = false
	steerStem.CanQuery = false
	steerStem.Massless = true
	steerStem.CastShadow = false
	steerStem.Parent = bike

	local steerPivot = Instance.new("Motor6D")
	steerPivot.Name = "FrontSteerPivot"
	steerPivot.Part0 = chassis
	steerPivot.Part1 = steerStem
	steerPivot.C0 = stemRelCF
	steerPivot.C1 = CFrame.new()
	steerPivot.Parent = chassis

	-- Inverted Anodized Gold USD Forks + Lower Sliders + CNC Triple Clamps (attached to steerStem!)
	createRigidPart(bike, steerStem, "UpperTripleClamp", Vector3.new(1.26, 0.14, 0.46), CFrame.new(0, 0.56, 0), gunmetal, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, steerStem, "LowerTripleClamp", Vector3.new(1.26, 0.16, 0.42), CFrame.new(0, -0.08, 0), gunmetal, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, steerStem, "StemNut", Vector3.new(0.12, 0.30, 0.30), CFrame.new(0, 0.66, 0) * CFrame.Angles(0, 0, math.rad(90)), accentColor, Enum.Material.Metal, Enum.PartType.Cylinder, nil)

	-- Twin gold USD upper tubes + chrome inner stanchions running cleanly down to front axle
	createRigidPart(bike, steerStem, "ForkUpperL", Vector3.new(1.75, 0.24, 0.24), CFrame.new(-0.48, -0.05, 0) * CFrame.Angles(0, 0, math.rad(90)), usdGold, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, steerStem, "ForkUpperR", Vector3.new(1.75, 0.24, 0.24), CFrame.new(0.48, -0.05, 0) * CFrame.Angles(0, 0, math.rad(90)), usdGold, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, steerStem, "ForkSliderL", Vector3.new(1.45, 0.18, 0.18), CFrame.new(-0.48, -1.42, 0) * CFrame.Angles(0, 0, math.rad(90)), alloy, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, steerStem, "ForkSliderR", Vector3.new(1.45, 0.18, 0.18), CFrame.new(0.48, -1.42, 0) * CFrame.Angles(0, 0, math.rad(90)), alloy, Enum.Material.Metal, Enum.PartType.Cylinder, nil)

	-- Front Axle Dropouts & Red Brembo Brake Calipers (Y = -2.10 lands front wheel axle at exact chassis Y = 0.00!)
	local frontAxleOffset = Vector3.new(0, -2.10, 0)
	createRigidPart(bike, steerStem, "FrontCaliperL", Vector3.new(0.20, 0.48, 0.32), CFrame.new(-0.42, -2.10, 0.50), accentColor, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, steerStem, "FrontCaliperR", Vector3.new(0.20, 0.48, 0.32), CFrame.new(0.42, -2.10, 0.50), accentColor, Enum.Material.Metal, nil, nil)

	-- Aerodynamic Front Mudguard Fender hugging the front tire
	createRigidPart(bike, steerStem, "FrontFender", Vector3.new(0.84, 0.14, 1.68), CFrame.new(0, -0.78, -0.14) * CFrame.Angles(math.rad(20), 0, 0), carbon, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, steerStem, "FrontFenderTip", Vector3.new(0.76, 0.12, 0.62), CFrame.new(0, -1.02, -1.00) * CFrame.Angles(math.rad(46), 0, 0), bodyColor, Enum.Material.SmoothPlastic, nil, nil)

	-- Clip-on Sportbike Handlebars aligned to exact rider hand reach (chassis approx (±1.22, 2.56, -1.44))
	createRigidPart(bike, steerStem, "ClipOnBarL", Vector3.new(1.08, 0.16, 0.16), CFrame.new(-0.92, 0.52, 0.24) * CFrame.Angles(0, math.rad(-14), math.rad(8)), gunmetal, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, steerStem, "ClipOnBarR", Vector3.new(1.08, 0.16, 0.16), CFrame.new(0.92, 0.52, 0.24) * CFrame.Angles(0, math.rad(14), math.rad(-8)), gunmetal, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, steerStem, "GripL", Vector3.new(0.74, 0.24, 0.24), CFrame.new(-1.24, 0.48, 0.34) * CFrame.Angles(0, math.rad(-14), math.rad(8)), leather, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, steerStem, "GripR", Vector3.new(0.74, 0.24, 0.24), CFrame.new(1.24, 0.48, 0.34) * CFrame.Angles(0, math.rad(14), math.rad(-8)), leather, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, steerStem, "ClutchLever", Vector3.new(0.58, 0.05, 0.09), CFrame.new(-1.20, 0.50, 0.12) * CFrame.Angles(0, math.rad(-10), 0), alloy, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, steerStem, "BrakeLever", Vector3.new(0.58, 0.05, 0.09), CFrame.new(1.20, 0.50, 0.12) * CFrame.Angles(0, math.rad(10), 0), alloy, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, steerStem, "BarEndL", Vector3.new(0.14, 0.25, 0.25), CFrame.new(-1.62, 0.43, 0.44) * CFrame.Angles(0, math.rad(-14), math.rad(8)), accentColor, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, steerStem, "BarEndR", Vector3.new(0.14, 0.25, 0.25), CFrame.new(1.62, 0.43, 0.44) * CFrame.Angles(0, math.rad(14), math.rad(-8)), accentColor, Enum.Material.Metal, Enum.PartType.Cylinder, nil)

	-- Spinning Front Tire mounted right on the steerable fork dropouts!
	buildSuperbikeWheel(bike, steerStem, "FrontWheelJoint", frontAxleOffset, 0.68, BIKE_WHEEL_RADIUS, accentColor)

	-- Spinning Wide Rear Racing Slick mounted on rear swingarm (Z = +2.78) + Custom-Colored Rear Tire Skid Smoke!
	local rearTire = buildSuperbikeWheel(bike, chassis, "RearWheelJoint", Vector3.new(0, 0, 2.78), 0.96, BIKE_WHEEL_RADIUS, accentColor)
	local smokeSpec = ScooterService.DRIFT_SMOKES[PlayerDataService.GetProfile(player).DriftSmokeColor or "Classic"] or ScooterService.DRIFT_SMOKES.Classic
	local skidSmoke = Instance.new("ParticleEmitter")
	skidSmoke.Name = "DriftSmoke"
	skidSmoke.Color = ColorSequence.new(smokeSpec.Color, Color3.fromRGB(130, 134, 144))
	skidSmoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.28), NumberSequenceKeypoint.new(1, 1) })
	skidSmoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1.85) })
	skidSmoke.Lifetime = NumberRange.new(0.45, 0.85)
	skidSmoke.Rate = 0
	skidSmoke.Speed = NumberRange.new(2, 5)
	skidSmoke.SpreadAngle = Vector2.new(28, 28)
	skidSmoke.Parent = rearTire

	-- Optional Garage Neon Underglow Kit under belly pan!
	local glowSpec = ScooterService.UNDERGLOWS[PlayerDataService.GetProfile(player).UnderglowColor or "None"]
	if glowSpec and glowSpec.Color then
		local glowBar = createRigidPart(bike, chassis, "UnderglowStrip", Vector3.new(0.76, 0.08, 2.55), CFrame.new(0, -0.18, -0.35), glowSpec.Color, Enum.Material.Neon, nil, nil)
		local glowLight = Instance.new("PointLight")
		glowLight.Name = "UnderglowLight"
		glowLight.Color = glowSpec.Color
		glowLight.Brightness = 2.6
		glowLight.Range = 14
		glowLight.Shadows = false
		glowLight.Parent = glowBar
	end

	-- 2. Exposed Superbike Mechanicals: Engine Block, Gold Clutch Cover, Trellis Frame, Swingarm & Monoshock
	createRigidPart(bike, chassis, "EngineBlock", Vector3.new(1.16, 1.12, 1.95), CFrame.new(0, 0.56, -0.32), gunmetal, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "CylinderHead", Vector3.new(1.28, 0.36, 1.24), CFrame.new(0, 1.16, -0.56) * CFrame.Angles(math.rad(-16), 0, 0), alloy, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "ClutchCoverR", Vector3.new(0.20, 0.66, 0.66), CFrame.new(0.62, 0.40, 0.04), usdGold, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, chassis, "StatorCoverL", Vector3.new(0.18, 0.62, 0.62), CFrame.new(-0.62, 0.40, 0.04), gunmetal, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, chassis, "RadiatorCore", Vector3.new(1.18, 0.96, 0.22), CFrame.new(0, 0.84, -1.52) * CFrame.Angles(math.rad(-20), 0, 0), Color3.fromRGB(64, 68, 78), Enum.Material.DiamondPlate, nil, nil)

	-- Iconic Red/Metallic Trellis Steel Frame Rails
	createRigidPart(bike, chassis, "TrellisMainL", Vector3.new(0.16, 0.20, 2.95), CFrame.new(-0.62, 1.38, -0.26) * CFrame.Angles(math.rad(-12), 0, 0), accentColor, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "TrellisMainR", Vector3.new(0.16, 0.20, 2.95), CFrame.new(0.62, 1.38, -0.26) * CFrame.Angles(math.rad(-12), 0, 0), accentColor, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "TrellisSubL", Vector3.new(0.12, 0.16, 2.02), CFrame.new(-0.56, 1.62, 1.38) * CFrame.Angles(math.rad(16), 0, 0), gunmetal, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "TrellisSubR", Vector3.new(0.12, 0.16, 2.02), CFrame.new(0.56, 1.62, 1.38) * CFrame.Angles(math.rad(16), 0, 0), gunmetal, Enum.Material.Metal, nil, nil)

	-- Sculpted Aluminum Rear Swingarm + Rear Brembo Caliper + Ohlins-Gold Monoshock
	createRigidPart(bike, chassis, "SwingarmL", Vector3.new(0.20, 0.36, 2.45), CFrame.new(-0.64, 0.14, 1.70) * CFrame.Angles(math.rad(-6), 0, 0), gunmetal, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "SwingarmR", Vector3.new(0.20, 0.36, 2.45), CFrame.new(0.64, 0.14, 1.70) * CFrame.Angles(math.rad(-6), 0, 0), gunmetal, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "RearCaliper", Vector3.new(0.18, 0.38, 0.30), CFrame.new(0.56, 0.48, 2.52), accentColor, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "MonoShock", Vector3.new(1.16, 0.28, 0.28), CFrame.new(0, 0.84, 1.24) * CFrame.Angles(math.rad(-42), 0, math.rad(90)), usdGold, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, chassis, "RearHugger", Vector3.new(0.98, 0.12, 1.32), CFrame.new(0, 1.32, 2.30) * CFrame.Angles(math.rad(-22), 0, 0), carbon, Enum.Material.SmoothPlastic, nil, nil)

	-- 3. Aggressive Aerodynamic Superbike Nose, Side Fairings, Belly Pan & MotoGP Winglets
	createWedgePart(bike, chassis, "AeroNoseTop", Vector3.new(1.42, 0.96, 2.05), CFrame.new(0, 1.98, -2.22) * CFrame.Angles(math.rad(-8), 0, 0), bodyColor, Enum.Material.SmoothPlastic, nil)
	createRigidPart(bike, chassis, "NoseLowerChin", Vector3.new(1.34, 0.46, 1.36), CFrame.new(0, 1.42, -2.40) * CFrame.Angles(math.rad(14), 0, 0), carbon, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "NoseAccentStripe", Vector3.new(0.28, 0.08, 1.98), CFrame.new(0, 2.40, -2.06) * CFrame.Angles(math.rad(-26), 0, 0), accentColor, Enum.Material.SmoothPlastic, nil, nil)

	-- Smoked Double-Bubble Racing Windscreen + Glowing Full-Color TFT Dash
	createWedgePart(bike, chassis, "Windscreen", Vector3.new(1.16, 0.86, 1.25), CFrame.new(0, 2.68, -2.06) * CFrame.Angles(math.rad(-6), 0, 0), Color3.fromRGB(24, 30, 42), Enum.Material.Glass, 0.42)
	createRigidPart(bike, chassis, "DashHousing", Vector3.new(0.94, 0.40, 0.16), CFrame.new(0, 2.58, -1.90) * CFrame.Angles(math.rad(34), 0, 0), carbon, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "SpeedoDash", Vector3.new(0.80, 0.30, 0.05), CFrame.new(0, 2.59, -1.82) * CFrame.Angles(math.rad(34), 0, 0), Color3.fromRGB(56, 212, 255), Enum.Material.Neon, nil, nil)

	-- Twin Angry Recessed LED Headlights + Forward SpotLight
	local headlightL = createRigidPart(bike, chassis, "HeadlightL", Vector3.new(0.48, 0.20, 0.16), CFrame.new(-0.40, 1.74, -3.12) * CFrame.Angles(math.rad(10), math.rad(14), math.rad(-10)), Color3.fromRGB(245, 250, 255), Enum.Material.Neon, nil, nil)
	createRigidPart(bike, chassis, "HeadlightR", Vector3.new(0.48, 0.20, 0.16), CFrame.new(0.40, 1.74, -3.12) * CFrame.Angles(math.rad(10), math.rad(-14), math.rad(10)), Color3.fromRGB(245, 250, 255), Enum.Material.Neon, nil, nil)
	local spot = Instance.new("SpotLight")
	spot.Color = Color3.fromRGB(242, 248, 255)
	spot.Brightness = 3.2
	spot.Range = 54
	spot.Angle = 56
	spot.Face = Enum.NormalId.Front
	spot.Shadows = false
	spot.Parent = headlightL

	-- Layered Shark-Gill Side Fairings + Carbon Underbelly Spoiler Pan + MotoGP Front Winglets
	createRigidPart(bike, chassis, "SideFairingL", Vector3.new(0.20, 1.18, 2.12), CFrame.new(-0.76, 1.28, -1.42) * CFrame.Angles(math.rad(-14), math.rad(6), math.rad(8)), bodyColor, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "SideFairingR", Vector3.new(0.20, 1.18, 2.12), CFrame.new(0.76, 1.28, -1.42) * CFrame.Angles(math.rad(-14), math.rad(-6), math.rad(-8)), bodyColor, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "SideStripeL", Vector3.new(0.22, 0.18, 1.92), CFrame.new(-0.78, 1.50, -1.36) * CFrame.Angles(math.rad(-14), math.rad(6), math.rad(8)), accentColor, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "SideStripeR", Vector3.new(0.22, 0.18, 1.92), CFrame.new(0.78, 1.50, -1.36) * CFrame.Angles(math.rad(-14), math.rad(-6), math.rad(-8)), accentColor, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "BellyPan", Vector3.new(1.28, 0.36, 2.70), CFrame.new(0, 0.04, -0.48) * CFrame.Angles(math.rad(-4), 0, 0), carbon, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "WingletL", Vector3.new(0.54, 0.07, 0.48), CFrame.new(-0.98, 1.54, -2.20) * CFrame.Angles(math.rad(-12), math.rad(16), math.rad(-14)), carbon, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "WingletR", Vector3.new(0.54, 0.07, 0.48), CFrame.new(0.98, 1.54, -2.20) * CFrame.Angles(math.rad(-12), math.rad(-16), math.rad(14)), carbon, Enum.Material.SmoothPlastic, nil, nil)

	-- Sleek Fairing-Mounted Mirrors
	createRigidPart(bike, chassis, "MirrorStalkL", Vector3.new(0.08, 0.52, 0.08), CFrame.new(-0.82, 2.62, -2.24) * CFrame.Angles(0, 0, math.rad(28)), carbon, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "MirrorStalkR", Vector3.new(0.08, 0.52, 0.08), CFrame.new(0.82, 2.62, -2.24) * CFrame.Angles(0, 0, math.rad(-28)), carbon, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "MirrorHeadL", Vector3.new(0.56, 0.24, 0.14), CFrame.new(-1.12, 2.86, -2.18) * CFrame.Angles(0, math.rad(14), 0), bodyColor, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "MirrorHeadR", Vector3.new(0.56, 0.24, 0.14), CFrame.new(1.12, 2.86, -2.18) * CFrame.Angles(0, math.rad(-14), 0), bodyColor, Enum.Material.SmoothPlastic, nil, nil)

	-- 4. Sculpted Tear-Drop Fuel Tank (narrow waist so rider's knees hug it cleanly!)
	createRigidPart(bike, chassis, "FuelTankMain", Vector3.new(1.34, 0.78, 1.60), CFrame.new(0, 1.96, -0.72) * CFrame.Angles(math.rad(14), 0, 0), bodyColor, Enum.Material.SmoothPlastic, nil, nil)
	createWedgePart(bike, chassis, "FuelTankFront", Vector3.new(1.26, 0.62, 0.98), CFrame.new(0, 2.16, -1.40) * CFrame.Angles(math.rad(-6), 0, 0), bodyColor, Enum.Material.SmoothPlastic, nil)
	createRigidPart(bike, chassis, "TankKneePadL", Vector3.new(0.10, 0.42, 1.02), CFrame.new(-0.69, 1.78, -0.52) * CFrame.Angles(math.rad(10), 0, 0), leather, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "TankKneePadR", Vector3.new(0.10, 0.42, 1.02), CFrame.new(0.69, 1.78, -0.52) * CFrame.Angles(math.rad(10), 0, 0), leather, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "TankCap", Vector3.new(0.08, 0.38, 0.38), CFrame.new(0, 2.42, -0.94) * CFrame.Angles(0, 0, math.rad(90)), alloy, Enum.Material.Metal, Enum.PartType.Cylinder, nil)

	-- 5. Stepped Racing Leather Saddle (Seat Top = Y +1.70), Upswept Superbike Tail & Sleek Carbon Tail-Pack
	createRigidPart(bike, chassis, "RiderSeat", Vector3.new(1.20, 0.28, 1.64), CFrame.new(0, 1.56, 0.62) * CFrame.Angles(math.rad(-5), 0, 0), leather, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "SeatBolster", Vector3.new(1.08, 0.26, 0.40), CFrame.new(0, 1.78, 1.40) * CFrame.Angles(math.rad(28), 0, 0), leather, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "TailCowling", Vector3.new(1.16, 0.44, 1.88), CFrame.new(0, 1.98, 2.20) * CFrame.Angles(math.rad(18), 0, 0), bodyColor, Enum.Material.SmoothPlastic, nil, nil)
	createWedgePart(bike, chassis, "TailTip", Vector3.new(1.00, 0.36, 0.90), CFrame.new(0, 2.30, 3.16) * CFrame.Angles(math.rad(14), math.rad(180), 0), bodyColor, Enum.Material.SmoothPlastic, nil)
	createRigidPart(bike, chassis, "TailStripe", Vector3.new(0.24, 0.07, 1.66), CFrame.new(0, 2.22, 2.28) * CFrame.Angles(math.rad(18), 0, 0), accentColor, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "CarbonTailPack", Vector3.new(0.92, 0.34, 1.10), CFrame.new(0, 2.28, 2.12) * CFrame.Angles(math.rad(16), 0, 0), carbon, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(bike, chassis, "TailPackTrim", Vector3.new(0.94, 0.07, 1.04), CFrame.new(0, 2.40, 2.10) * CFrame.Angles(math.rad(16), 0, 0), accentColor, Enum.Material.SmoothPlastic, nil, nil)

	-- Bright Crimson LED Brake-Light Bar + Tucked Tail Tidy
	createRigidPart(bike, chassis, "TailLight", Vector3.new(0.90, 0.16, 0.16), CFrame.new(0, 2.26, 3.46) * CFrame.Angles(math.rad(14), 0, 0), Color3.fromRGB(220, 24, 34), Enum.Material.Neon, nil, nil)
	createRigidPart(bike, chassis, "TailTidy", Vector3.new(0.16, 0.52, 0.10), CFrame.new(0, 1.78, 3.22) * CFrame.Angles(math.rad(32), 0, 0), carbon, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "LicensePlate", Vector3.new(0.58, 0.30, 0.05), CFrame.new(0, 1.58, 3.36) * CFrame.Angles(math.rad(32), 0, 0), Color3.fromRGB(236, 234, 224), Enum.Material.SmoothPlastic, nil, nil)

	-- Rearset CNC Alloy Footpegs positioned right under rider's bent boots!
	createRigidPart(bike, chassis, "RearsetBracketL", Vector3.new(0.12, 0.44, 0.62), CFrame.new(-0.74, 0.56, 0.56) * CFrame.Angles(math.rad(18), 0, 0), gunmetal, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "RearsetBracketR", Vector3.new(0.12, 0.44, 0.62), CFrame.new(0.74, 0.56, 0.56) * CFrame.Angles(math.rad(18), 0, 0), gunmetal, Enum.Material.Metal, nil, nil)
	createRigidPart(bike, chassis, "FootpegL", Vector3.new(0.58, 0.16, 0.16), CFrame.new(-1.04, 0.46, 0.70), alloy, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, chassis, "FootpegR", Vector3.new(0.58, 0.16, 0.16), CFrame.new(1.04, 0.46, 0.70), alloy, Enum.Material.Metal, Enum.PartType.Cylinder, nil)

	-- 6. Twin Upswept Titanium Racing Exhausts + Heat-Blued Tips + Smoke & Nitro Afterburner Flame
	createRigidPart(bike, chassis, "ExhaustPipeL", Vector3.new(2.35, 0.32, 0.32), CFrame.new(-0.84, 0.54, 1.88) * CFrame.Angles(0, math.rad(90), math.rad(22)), titanium, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	createRigidPart(bike, chassis, "ExhaustTipL", Vector3.new(0.40, 0.36, 0.36), CFrame.new(-0.84, 0.98, 2.98) * CFrame.Angles(0, math.rad(90), math.rad(22)), heatBlue, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	local exhaustR = createRigidPart(bike, chassis, "ExhaustPipeR", Vector3.new(2.35, 0.32, 0.32), CFrame.new(0.84, 0.54, 1.88) * CFrame.Angles(0, math.rad(90), math.rad(22)), titanium, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	local exhaustTipR = createRigidPart(bike, chassis, "ExhaustTipR", Vector3.new(0.40, 0.36, 0.36), CFrame.new(0.84, 0.98, 2.98) * CFrame.Angles(0, math.rad(90), math.rad(22)), heatBlue, Enum.Material.Metal, Enum.PartType.Cylinder, nil)

	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "ExhaustSmoke"
	smoke.Color = ColorSequence.new(Color3.fromRGB(220, 226, 236), Color3.fromRGB(162, 168, 180))
	smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.62), NumberSequenceKeypoint.new(1, 1) })
	smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.28), NumberSequenceKeypoint.new(1, 1.15) })
	smoke.Lifetime = NumberRange.new(0.32, 0.65)
	smoke.Rate = 4
	smoke.Speed = NumberRange.new(3, 6)
	smoke.EmissionDirection = Enum.NormalId.Right
	smoke.Parent = exhaustR

	local nitroFlame = Instance.new("ParticleEmitter")
	nitroFlame.Name = "NitroFlame"
	nitroFlame.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(96, 210, 255)),
		ColorSequenceKeypoint.new(0.45, Color3.fromRGB(255, 168, 52)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 68, 28)),
	})
	nitroFlame.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
	nitroFlame.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.42), NumberSequenceKeypoint.new(1, 0.08) })
	nitroFlame.Lifetime = NumberRange.new(0.12, 0.24)
	nitroFlame.Rate = 0
	nitroFlame.Speed = NumberRange.new(14, 24)
	nitroFlame.LightEmission = 1
	nitroFlame.EmissionDirection = Enum.NormalId.Right
	nitroFlame.Parent = exhaustTipR

	-- 7. Attach Real Spatial Motorcycle Engine Audio to BikeChassis!
	attachMotorbikeSounds(chassis)

	local spdBonus, nitroBonus = getEngineBonus(player)
	local cruiseSpd = MOTORBIKE_WALK_SPEED + spdBonus
	local nitroSpd = MOTORBIKE_TURBO_SPEED + nitroBonus

	bike.PrimaryPart = chassis
	bike.Parent = char
	activeBikes[player] = bike
	player:SetAttribute("OnScooter", true)
	char:SetAttribute("RidingMotorbike", true)
	char:SetAttribute("RidingMafiaSedan", false)
	char:SetAttribute("ActiveVehicleKind", "Motorbike")
	char:SetAttribute("BikeTurboActive", false)
	char:SetAttribute("BikeCruiseSpeed", cruiseSpd)
	char:SetAttribute("BikeNitroSpeed", nitroSpd)
	hum.WalkSpeed = cruiseSpd

	return true, string.format("Superbike Mounted (%d Top / %d Nitro)! Ram enemies at speed! [Shift] Nitro • [Space] Wheelie • [Ctrl] Drift • [R] Horn • [V] Park", cruiseSpd, nitroSpd)
end

local function mountMafiaSedan(player: Player): (boolean, string)
	if not ScooterService.OwnsMafiaSedan(player) then
		return false, "LOCKED_SEDAN"
	end

	local char = player.Character
	if not char then
		return false, "Character not loaded"
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
		return false, "Cannot drive right now"
	end

	unmountMotorbike(player)

	local obsidian = getPaintColor(player)
	local hasArmor = PlayerDataService.GetProfile(player).HasVehicleArmor == true
	local darkSteel = Color3.fromRGB(30, 34, 42)
	local brass = Color3.fromRGB(178, 144, 78)
	local chrome = Color3.fromRGB(204, 210, 220)
	local oxbloodLeather = Color3.fromRGB(72, 24, 28)

	local sedan = Instance.new("Model")
	sedan.Name = "FoodDeliveryMotorbike"

	local groundY = -(root.Size.Y * 0.5 + hum.HipHeight)
	local wheelY = groundY + WHEEL_RADIUS

	local chassis = Instance.new("Part")
	chassis.Name = "BikeChassis"
	chassis.Size = Vector3.new(6.4, 1.2, 11.8)
	chassis.CFrame = root.CFrame * CFrame.new(0, wheelY, 0)
	chassis.Transparency = 1
	chassis.CanCollide = false
	chassis.CanTouch = false
	chassis.CanQuery = false
	chassis.Massless = true
	chassis.CastShadow = false
	chassis.Parent = sedan

	local tiltJoint = Instance.new("Motor6D")
	tiltJoint.Name = "BikeTiltJoint"
	tiltJoint.Part0 = root
	tiltJoint.Part1 = chassis
	tiltJoint.C0 = CFrame.new(0, wheelY, 0)
	tiltJoint.C1 = CFrame.new()
	tiltJoint.Parent = chassis

	-- 4 Spinning Spoked Alloy & Brass Wheels
	buildSpinningWheel(sedan, chassis, "FrontWheelJoint", Vector3.new(-3.25, 0, -3.85), brass)
	buildSpinningWheel(sedan, chassis, "FrontRightWheelJoint", Vector3.new(3.25, 0, -3.85), brass)
	buildSpinningWheel(sedan, chassis, "RearWheelJoint", Vector3.new(-3.25, 0, 3.85), brass)
	buildSpinningWheel(sedan, chassis, "RearRightWheelJoint", Vector3.new(3.25, 0, 3.85), brass)

	-- Lower Armored Chassis, Running Boards, Sweeping Fenders & Long V8 Hood
	createRigidPart(sedan, chassis, "LowerChassis", Vector3.new(6.1, 1.45, 11.6), CFrame.new(0, 0.9, 0), obsidian, Enum.Material.Metal, nil, nil)
	createRigidPart(sedan, chassis, "RunningBoardL", Vector3.new(0.65, 0.35, 6.2), CFrame.new(-3.35, 0.35, 0.1), darkSteel, Enum.Material.Metal, nil, nil)
	createRigidPart(sedan, chassis, "RunningBoardR", Vector3.new(0.65, 0.35, 6.2), CFrame.new(3.35, 0.35, 0.1), darkSteel, Enum.Material.Metal, nil, nil)
	createRigidPart(sedan, chassis, "LongHood", Vector3.new(5.2, 1.65, 4.2), CFrame.new(0, 2.05, -3.7), obsidian, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(sedan, chassis, "BrassHoodTrim", Vector3.new(0.18, 0.18, 4.1), CFrame.new(0, 2.92, -3.7), brass, Enum.Material.Metal, nil, nil)
	createRigidPart(sedan, chassis, "WaterfallGrille", Vector3.new(3.4, 1.85, 0.35), CFrame.new(0, 1.95, -5.85), chrome, Enum.Material.Metal, nil, nil)
	createRigidPart(sedan, chassis, "FrontBumper", Vector3.new(6.6, 0.55, 0.55), CFrame.new(0, 0.85, -6.05), chrome, Enum.Material.Metal, nil, nil)
	createRigidPart(sedan, chassis, "RearBumper", Vector3.new(6.6, 0.55, 0.55), CFrame.new(0, 0.85, 6.05), chrome, Enum.Material.Metal, nil, nil)
	createRigidPart(sedan, chassis, "RearTrunk", Vector3.new(5.6, 1.65, 2.8), CFrame.new(0, 1.95, 4.45), obsidian, Enum.Material.SmoothPlastic, nil, nil)

	-- Passenger Cabin Doors, Oxblood Leather Seats & Steering Wheel (Open visibility so you see your Bodyguards inside!)
	createRigidPart(sedan, chassis, "DoorLeft", Vector3.new(0.45, 1.65, 5.8), CFrame.new(-2.95, 2.05, 0.45), obsidian, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(sedan, chassis, "DoorRight", Vector3.new(0.45, 1.65, 5.8), CFrame.new(2.95, 2.05, 0.45), obsidian, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(sedan, chassis, "BrassBeltlineL", Vector3.new(0.52, 0.14, 11.2), CFrame.new(-2.95, 2.82, 0), brass, Enum.Material.Metal, nil, nil)
	createRigidPart(sedan, chassis, "BrassBeltlineR", Vector3.new(0.52, 0.14, 11.2), CFrame.new(2.95, 2.82, 0), brass, Enum.Material.Metal, nil, nil)
	createRigidPart(sedan, chassis, "FrontBenchSeat", Vector3.new(5.1, 0.85, 1.8), CFrame.new(0, 1.65, -0.15), oxbloodLeather, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(sedan, chassis, "RearBenchSeat", Vector3.new(5.1, 0.95, 1.9), CFrame.new(0, 1.7, 2.35), oxbloodLeather, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(sedan, chassis, "SteeringWheel", Vector3.new(0.25, 1.25, 1.25), CFrame.new(-1.35, 2.85, -1.25) * CFrame.Angles(math.rad(25), math.rad(90), 0), darkSteel, Enum.Material.Metal, Enum.PartType.Cylinder, nil)

	-- Armored Cabin Roof, Pillars & Tinted Windshield
	createRigidPart(sedan, chassis, "CabinRoof", Vector3.new(5.6, 0.35, 5.8), CFrame.new(0, 4.95, 0.55), obsidian, Enum.Material.SmoothPlastic, nil, nil)
	createRigidPart(sedan, chassis, "Windshield", Vector3.new(5.2, 2.05, 0.22), CFrame.new(0, 3.85, -2.05) * CFrame.Angles(math.rad(-22), 0, 0), Color3.fromRGB(28, 34, 44), Enum.Material.Glass, nil, 0.52)
	createRigidPart(sedan, chassis, "RearWindow", Vector3.new(5.0, 1.85, 0.22), CFrame.new(0, 3.85, 3.25) * CFrame.Angles(math.rad(20), 0, 0), Color3.fromRGB(28, 34, 44), Enum.Material.Glass, nil, 0.52)
	for _, px in ipairs({ -2.65, 2.65 }) do
		for _, pz in ipairs({ -1.75, 0.65, 3.05 }) do
			createRigidPart(sedan, chassis, "RoofPillar", Vector3.new(0.28, 2.2, 0.28), CFrame.new(px, 3.85, pz), darkSteel, Enum.Material.Metal, nil, nil)
		end
	end

	-- Dual Warm Headlights, Taillights & Twin Chrome Exhaust Pipes
	local hlL = createRigidPart(sedan, chassis, "HeadlightL", Vector3.new(0.45, 0.95, 0.95), CFrame.new(-2.25, 2.1, -5.85) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(255, 240, 192), Enum.Material.Neon, Enum.PartType.Cylinder, nil)
	createRigidPart(sedan, chassis, "HeadlightR", Vector3.new(0.45, 0.95, 0.95), CFrame.new(2.25, 2.1, -5.85) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(255, 240, 192), Enum.Material.Neon, Enum.PartType.Cylinder, nil)
	local spot = Instance.new("SpotLight")
	spot.Color = Color3.fromRGB(255, 242, 198)
	spot.Brightness = 2.6
	spot.Range = 48
	spot.Face = Enum.NormalId.Front
	spot.Shadows = false
	spot.Parent = hlL

	createRigidPart(sedan, chassis, "TailLightL", Vector3.new(1.1, 0.45, 0.28), CFrame.new(-2.15, 1.95, 5.88), Color3.fromRGB(218, 36, 42), Enum.Material.Neon, nil, nil)
	createRigidPart(sedan, chassis, "TailLightR", Vector3.new(1.1, 0.45, 0.28), CFrame.new(2.15, 1.95, 5.88), Color3.fromRGB(218, 36, 42), Enum.Material.Neon, nil, nil)

	createRigidPart(sedan, chassis, "ExhaustPipeL", Vector3.new(2.4, 0.42, 0.42), CFrame.new(-1.85, 0.45, 5.45) * CFrame.Angles(0, math.rad(90), 0), chrome, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	local exhaustR = createRigidPart(sedan, chassis, "ExhaustPipeR", Vector3.new(2.4, 0.42, 0.42), CFrame.new(1.85, 0.45, 5.45) * CFrame.Angles(0, math.rad(90), 0), chrome, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "ExhaustSmoke"
	smoke.Color = ColorSequence.new(Color3.fromRGB(210, 214, 222), Color3.fromRGB(150, 156, 168))
	smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1) })
	smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 2.1) })
	smoke.Lifetime = NumberRange.new(0.45, 0.85)
	smoke.Rate = 6
	smoke.Speed = NumberRange.new(3, 7)
	smoke.EmissionDirection = Enum.NormalId.Right
	smoke.Parent = exhaustR

	sedan.PrimaryPart = chassis
	sedan.Parent = char
	activeBikes[player] = sedan
	player:SetAttribute("OnScooter", true)
	char:SetAttribute("RidingMotorbike", true)
	char:SetAttribute("RidingMafiaSedan", true)
	char:SetAttribute("ActiveVehicleKind", "Sedan")
	char:SetAttribute("BikeTurboActive", false)
	hum.WalkSpeed = SEDAN_WALK_SPEED + (if hasArmor then 2 else 0)

	return true, "Armored Black Mafia Sedan Mounted (50 Speed, Bodyguards riding inside)! Press [LeftShift] for V8 OVERDRIVE or [J] to park."
end

local function mountSyndicateCar(player: Player, kind: "Van" | "Coupe"): (boolean, string)
	local isVan = (kind == "Van")
	if isVan and not ScooterService.OwnsArmoredVan(player) then
		return false, string.format("Unlock the Armored Syndicate Van (%d Gold) in Empire Upgrades (U) first!", ScooterService.VAN_COIN_COST)
	elseif not isVan and not ScooterService.OwnsGetawayCoupe(player) then
		return false, string.format("Unlock the Midnight Getaway Coupe (%d Gold) in Empire Upgrades (U) first!", ScooterService.COUPE_COIN_COST)
	end

	local char = player.Character
	if not char then return false, "Character not loaded" end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
		return false, "Cannot drive right now"
	end

	unmountMotorbike(player)
	local bodyCol = getPaintColor(player)
	local hasArmor = PlayerDataService.GetProfile(player).HasVehicleArmor == true
	local darkSteel = Color3.fromRGB(30, 34, 42)
	local brass = Color3.fromRGB(178, 144, 78)
	local chrome = Color3.fromRGB(204, 210, 220)

	local car = Instance.new("Model")
	car.Name = "FoodDeliveryMotorbike"
	local groundY = -(root.Size.Y * 0.5 + hum.HipHeight)
	local wheelY = groundY + WHEEL_RADIUS

	local chassis = Instance.new("Part")
	chassis.Name = "BikeChassis"
	chassis.Size = if isVan then Vector3.new(6.8, 1.4, 13.0) else Vector3.new(6.2, 1.0, 11.4)
	chassis.CFrame = root.CFrame * CFrame.new(0, wheelY, 0)
	chassis.Transparency = 1
	chassis.CanCollide = false; chassis.CanTouch = false; chassis.CanQuery = false; chassis.Massless = true; chassis.CastShadow = false
	chassis.Parent = car

	local tiltJoint = Instance.new("Motor6D")
	tiltJoint.Name = "BikeTiltJoint"
	tiltJoint.Part0 = root
	tiltJoint.Part1 = chassis
	tiltJoint.C0 = CFrame.new(0, wheelY, 0)
	tiltJoint.C1 = CFrame.new()
	tiltJoint.Parent = chassis

	local wx = if isVan then 3.45 else 3.15
	local wz = if isVan then 4.25 else 3.65
	buildSpinningWheel(car, chassis, "FrontWheelJoint", Vector3.new(-wx, 0, -wz), brass)
	buildSpinningWheel(car, chassis, "FrontRightWheelJoint", Vector3.new(wx, 0, -wz), brass)
	buildSpinningWheel(car, chassis, "RearWheelJoint", Vector3.new(-wx, 0, wz), brass)
	buildSpinningWheel(car, chassis, "RearRightWheelJoint", Vector3.new(wx, 0, wz), brass)

	if isVan then
		-- Heavy Armored Syndicate Cargo Van (Carries Bodyguards + +25% Shipment/Vault bonus!)
		createRigidPart(car, chassis, "LowerBody", Vector3.new(6.6, 2.2, 12.6), CFrame.new(0, 1.35, 0), bodyCol, Enum.Material.Metal, nil, nil)
		createRigidPart(car, chassis, "CargoBoxRoof", Vector3.new(6.4, 3.0, 8.2), CFrame.new(0, 3.85, 1.9), bodyCol, Enum.Material.Metal, nil, nil)
		createRigidPart(car, chassis, "CabRoof", Vector3.new(6.2, 0.35, 3.6), CFrame.new(0, 5.2, -3.4), darkSteel, Enum.Material.Metal, nil, nil)
		createRigidPart(car, chassis, "ArmoredBullbar", Vector3.new(6.8, 1.4, 0.45), CFrame.new(0, 1.5, -6.5), darkSteel, Enum.Material.Metal, nil, nil)
		createRigidPart(car, chassis, "RoofRack", Vector3.new(5.6, 0.3, 7.6), CFrame.new(0, 5.55, 1.9), brass, Enum.Material.Metal, nil, nil)
		createRigidPart(car, chassis, "Windshield", Vector3.new(5.6, 1.9, 0.22), CFrame.new(0, 3.8, -5.2) * CFrame.Angles(math.rad(-14), 0, 0), Color3.fromRGB(26, 32, 42), Enum.Material.Glass, nil, 0.50)
	else
		-- Low-Slung Midnight Sports Getaway Coupe (Fastest 62/84 Speed Street Car!)
		createRigidPart(car, chassis, "AeroChassis", Vector3.new(6.0, 1.45, 11.4), CFrame.new(0, 0.95, 0), bodyCol, Enum.Material.SmoothPlastic, nil, nil)
		createRigidPart(car, chassis, "LongSportHood", Vector3.new(5.4, 0.95, 4.4), CFrame.new(0, 1.85, -3.3), bodyCol, Enum.Material.SmoothPlastic, nil, nil)
		createRigidPart(car, chassis, "HoodIntake", Vector3.new(2.2, 0.24, 1.6), CFrame.new(0, 2.38, -3.1), darkSteel, Enum.Material.Metal, nil, nil)
		createRigidPart(car, chassis, "CoupeRoof", Vector3.new(4.8, 0.28, 3.8), CFrame.new(0, 4.15, 0.8), bodyCol, Enum.Material.SmoothPlastic, nil, nil)
		createRigidPart(car, chassis, "RearSpoiler", Vector3.new(5.8, 0.18, 0.95), CFrame.new(0, 2.55, 5.25) * CFrame.Angles(math.rad(-10), 0, 0), darkSteel, Enum.Material.Metal, nil, nil)
		createRigidPart(car, chassis, "Windshield", Vector3.new(4.8, 1.75, 0.22), CFrame.new(0, 3.25, -1.35) * CFrame.Angles(math.rad(-32), 0, 0), Color3.fromRGB(24, 30, 40), Enum.Material.Glass, nil, 0.48)
		createRigidPart(car, chassis, "BrassStripe", Vector3.new(0.28, 0.08, 11.2), CFrame.new(0, 2.35, 0), brass, Enum.Material.Metal, nil, nil)
	end

	if hasArmor then
		createRigidPart(car, chassis, "SideArmorPlateL", Vector3.new(0.25, 1.35, 8.8), CFrame.new(-wx + 0.15, 1.75, 0), darkSteel, Enum.Material.Metal, nil, nil)
		createRigidPart(car, chassis, "SideArmorPlateR", Vector3.new(0.25, 1.35, 8.8), CFrame.new(wx - 0.15, 1.75, 0), darkSteel, Enum.Material.Metal, nil, nil)
	end

	local hl = createRigidPart(car, chassis, "HeadlightL", Vector3.new(1.1, 0.55, 0.25), CFrame.new(-2.1, 1.85, if isVan then -6.35 else -5.75), Color3.fromRGB(255, 240, 194), Enum.Material.Neon, nil, nil)
	createRigidPart(car, chassis, "HeadlightR", Vector3.new(1.1, 0.55, 0.25), CFrame.new(2.1, 1.85, if isVan then -6.35 else -5.75), Color3.fromRGB(255, 240, 194), Enum.Material.Neon, nil, nil)
	local spot = Instance.new("SpotLight")
	spot.Color = Color3.fromRGB(255, 242, 198); spot.Brightness = 2.6; spot.Range = 52; spot.Face = Enum.NormalId.Front; spot.Shadows = false; spot.Parent = hl
	createRigidPart(car, chassis, "TailLight", Vector3.new(5.2, 0.38, 0.24), CFrame.new(0, 1.85, if isVan then 6.35 else 5.75), Color3.fromRGB(218, 34, 42), Enum.Material.Neon, nil, nil)
	local exhaustR = createRigidPart(car, chassis, "ExhaustPipeR", Vector3.new(2.2, 0.40, 0.40), CFrame.new(1.8, 0.5, if isVan then 5.8 else 5.2) * CFrame.Angles(0, math.rad(90), 0), chrome, Enum.Material.Metal, Enum.PartType.Cylinder, nil)
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "ExhaustSmoke"
	smoke.Color = ColorSequence.new(Color3.fromRGB(210, 214, 222), Color3.fromRGB(150, 156, 168))
	smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1) })
	smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 2.0) })
	smoke.Lifetime = NumberRange.new(0.4, 0.8); smoke.Rate = 6; smoke.Speed = NumberRange.new(3, 7); smoke.EmissionDirection = Enum.NormalId.Right; smoke.Parent = exhaustR

	car.PrimaryPart = chassis
	car.Parent = char
	activeBikes[player] = car
	player:SetAttribute("OnScooter", true)
	char:SetAttribute("RidingMotorbike", true)
	char:SetAttribute("RidingMafiaSedan", true) -- Enables Bodyguard passenger seating & car physics!
	char:SetAttribute("ActiveVehicleKind", kind)
	char:SetAttribute("BikeTurboActive", false)
	local baseSpd = (if isVan then VAN_WALK_SPEED else COUPE_WALK_SPEED) + (if hasArmor then 2 else 0)
	hum.WalkSpeed = baseSpd

	return true, if isVan
		then "Armored Syndicate Van Mounted (46 Speed, +25% Vault/Shipment Bonus, Bodyguards inside)! Press [K] to park."
		else "Midnight Getaway Coupe Mounted (62 Speed / 84 Turbo)! Press [LeftShift] for Overdrive or [L] to park."
end

function ScooterService.TriggerTurbo(player: Player): (boolean, string)
	if not ScooterService.IsOnScooter(player) then
		-- If player owns the bike and isn't mounted yet, mount and immediately engage Nitro!
		if ScooterService.OwnsMotorbike(player) then
			local mountedOk = mountMotorbike(player)
			if not mountedOk then
				return false, "Mount your Sport Motorbike [V] first!"
			end
		else
			return false, "Unlock & mount your Sport Motorbike [V] first!"
		end
	end

	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local bike = activeBikes[player]
	if not char or not hum or hum.Health <= 0 or not bike or not bike.Parent then
		return false, "Mount your Sport Motorbike [V] first!"
	end

	local now = os.clock()
	local cdUntil = turboCooldownUntil[player] or 0
	if cdUntil > now then
		return false, string.format("Motorbike Nitro recharging (%ds)!", math.ceil(cdUntil - now))
	end

	turboCooldownUntil[player] = now + TURBO_COOLDOWN
	local nextTok = (turboToken[player] or 0) + 1
	turboToken[player] = nextTok

	local vKind = char:GetAttribute("ActiveVehicleKind")
	local isSedan = char:GetAttribute("RidingMafiaSedan") == true
	char:SetAttribute("BikeTurboActive", true)
	hum.WalkSpeed = if vKind == "Coupe" then COUPE_TURBO_SPEED elseif vKind == "Van" then VAN_TURBO_SPEED elseif isSedan then SEDAN_TURBO_SPEED else MOTORBIKE_TURBO_SPEED

	local exhaust = bike:FindFirstChild("ExhaustPipeR")
	local smoke = if exhaust then exhaust:FindFirstChild("ExhaustSmoke") else nil
	if smoke and smoke:IsA("ParticleEmitter") then
		smoke.Color = ColorSequence.new(Color3.fromRGB(255, 168, 62), Color3.fromRGB(120, 124, 134))
		smoke.Rate = 38
		smoke.Speed = NumberRange.new(12, 22)
	end

	task.delay(TURBO_DURATION, function()
		if turboToken[player] ~= nextTok then
			return
		end
		if char.Parent then
			char:SetAttribute("BikeTurboActive", false)
		end
		if ScooterService.IsOnScooter(player) and hum.Parent and hum.Health > 0 then
			local curKind = char:GetAttribute("ActiveVehicleKind")
			local stillSedan = char:GetAttribute("RidingMafiaSedan") == true
			hum.WalkSpeed = if curKind == "Coupe" then COUPE_WALK_SPEED elseif curKind == "Van" then VAN_WALK_SPEED elseif stillSedan then SEDAN_WALK_SPEED else MOTORBIKE_WALK_SPEED
		end
		if smoke and smoke.Parent then
			smoke.Color = ColorSequence.new(Color3.fromRGB(220, 224, 232), Color3.fromRGB(170, 176, 188))
			smoke.Rate = 5
			smoke.Speed = NumberRange.new(3, 6)
		end
	end)

	if vKind == "Coupe" then
		return true, "GETAWAY COUPE TWIN-TURBO ENGAGED (84 Speed for 4.5s)!"
	elseif vKind == "Van" then
		return true, "ARMORED VAN OVERDRIVE ENGAGED (68 Speed for 4.5s)!"
	elseif isSedan then
		return true, "MAFIA SEDAN V8 OVERDRIVE ENGAGED (74 Speed for 4.5s)!"
	end
	return true, "MOTORBIKE NITRO OVERDRIVE ENGAGED (66 Speed for 4.5s)!"
end

function ScooterService.BuyArmoredVan(player: Player): (boolean, string)
	if ScooterService.OwnsArmoredVan(player) then
		return mountSyndicateCar(player, "Van")
	end
	if not PlayerDataService.SpendCoins(player, ScooterService.VAN_COIN_COST) then
		return false, string.format("Need %d Gold to buy the Armored Syndicate Van!", ScooterService.VAN_COIN_COST)
	end
	PlayerDataService.SetOwnsArmoredVan(player, true)
	return mountSyndicateCar(player, "Van")
end

function ScooterService.ToggleArmoredVan(player: Player): (boolean, string)
	local char = player.Character
	if activeBikes[player] and activeBikes[player].Parent and char and char:GetAttribute("ActiveVehicleKind") == "Van" then
		local bail = unmountMotorbike(player, true)
		return true, bail or "Armored Syndicate Van Parked"
	end
	return mountSyndicateCar(player, "Van")
end

function ScooterService.BuyGetawayCoupe(player: Player): (boolean, string)
	if ScooterService.OwnsGetawayCoupe(player) then
		return mountSyndicateCar(player, "Coupe")
	end
	if not PlayerDataService.SpendCoins(player, ScooterService.COUPE_COIN_COST) then
		return false, string.format("Need %d Gold to buy the Midnight Getaway Coupe!", ScooterService.COUPE_COIN_COST)
	end
	PlayerDataService.SetOwnsGetawayCoupe(player, true)
	return mountSyndicateCar(player, "Coupe")
end

function ScooterService.ToggleGetawayCoupe(player: Player): (boolean, string)
	local char = player.Character
	if activeBikes[player] and activeBikes[player].Parent and char and char:GetAttribute("ActiveVehicleKind") == "Coupe" then
		local bail = unmountMotorbike(player, true)
		return true, bail or "Midnight Getaway Coupe Parked"
	end
	return mountSyndicateCar(player, "Coupe")
end

function ScooterService.BuyVehicleArmor(player: Player): (boolean, string)
	if PlayerDataService.GetProfile(player).HasVehicleArmor then
		return false, "Garage Ballistic Armor Plating is already installed on your fleet!"
	end
	if not PlayerDataService.SpendCoins(player, ScooterService.ARMOR_PLATE_COST) then
		return false, string.format("Need %d Gold for Garage Ballistic Armor Plating!", ScooterService.ARMOR_PLATE_COST)
	end
	PlayerDataService.SetHasVehicleArmor(player, true)
	return true, "Installed Ballistic Steel Armor Plating across your entire Syndicate Garage (+2 Speed & Reinforced Side Plates)!"
end

function ScooterService.SetVehiclePaint(player: Player, paintId: string): (boolean, string)
	local spec = ScooterService.PAINTS[paintId]
	if not spec then
		return false, "Unknown Garage Paint finish!"
	end
	PlayerDataService.SetVehiclePaint(player, paintId)
	return true, string.format("Garage Fleet Repainted: %s! Remount vehicle to admire your new finish.", spec.Label)
end

function ScooterService.UpgradeEngineStage(player: Player): (boolean, string)
	local curStage = math.clamp(PlayerDataService.GetProfile(player).EngineStage or 1, 1, 3)
	if curStage >= 3 then
		return false, "Your Superbike & Fleet already have the MAX Stage 3 Race Tune!"
	end
	local nextStage = curStage + 1
	local spec = ScooterService.ENGINE_STAGES[nextStage]
	if not PlayerDataService.SpendCoins(player, spec.Cost) then
		return false, string.format("Need %d Gold for %s!", spec.Cost, spec.Label)
	end
	PlayerDataService.SetEngineStage(player, nextStage)
	if activeBikes[player] and activeBikes[player].Parent and player.Character then
		local vKind = player.Character:GetAttribute("ActiveVehicleKind")
		if vKind == "Motorbike" then
			mountMotorbike(player)
		end
	end
	return true, string.format("Installed %s! (+%d Top Speed / +%d Nitro Boost!)", spec.Label, spec.SpeedBonus, spec.NitroBonus)
end

function ScooterService.SetUnderglowColor(player: Player, glowId: string): (boolean, string)
	local spec = ScooterService.UNDERGLOWS[glowId]
	if not spec then
		return false, "Unknown Underglow color!"
	end
	local cur = PlayerDataService.GetProfile(player).UnderglowColor or "None"
	if cur == glowId then
		return false, string.format("Underglow %s is already equipped!", spec.Label)
	end
	if spec.Cost > 0 and not PlayerDataService.SpendCoins(player, spec.Cost) then
		return false, string.format("Need %d Gold for %s Underglow!", spec.Cost, spec.Label)
	end
	PlayerDataService.SetUnderglowColor(player, glowId)
	if activeBikes[player] and activeBikes[player].Parent and player.Character and player.Character:GetAttribute("ActiveVehicleKind") == "Motorbike" then
		mountMotorbike(player)
	end
	return true, string.format("Equipped %s Neon Underglow!", spec.Label)
end

function ScooterService.SetDriftSmokeColor(player: Player, smokeId: string): (boolean, string)
	local spec = ScooterService.DRIFT_SMOKES[smokeId]
	if not spec then
		return false, "Unknown Drift Smoke color!"
	end
	local cur = PlayerDataService.GetProfile(player).DriftSmokeColor or "Classic"
	if cur == smokeId then
		return false, string.format("Drift Smoke %s is already equipped!", spec.Label)
	end
	if spec.Cost > 0 and not PlayerDataService.SpendCoins(player, spec.Cost) then
		return false, string.format("Need %d Gold for %s Drift Smoke!", spec.Cost, spec.Label)
	end
	PlayerDataService.SetDriftSmokeColor(player, smokeId)
	if activeBikes[player] and activeBikes[player].Parent and player.Character and player.Character:GetAttribute("ActiveVehicleKind") == "Motorbike" then
		mountMotorbike(player)
	end
	return true, string.format("Equipped %s Tire Drift Smoke!", spec.Label)
end

function ScooterService.BuySedanWithCoins(player: Player): (boolean, string)
	if ScooterService.OwnsMafiaSedan(player) then
		return mountMafiaSedan(player)
	end
	if not PlayerDataService.SpendCoins(player, ScooterService.SEDAN_COIN_COST) then
		return false, string.format("Need %d Gold to buy the Armored Black Mafia Sedan!", ScooterService.SEDAN_COIN_COST)
	end
	PlayerDataService.SetOwnsMafiaSedan(player, true)
	mountMafiaSedan(player)
	return true, "Purchased Armored Black Mafia Sedan! Your Bodyguards ride inside with you (Press [J] anytime)."
end

function ScooterService.ToggleMafiaSedan(player: Player): (boolean, string)
	local char = player.Character
	if activeBikes[player] and activeBikes[player].Parent and char and char:GetAttribute("RidingMafiaSedan") == true then
		local bail = unmountMotorbike(player, true)
		return true, bail or "Armored Black Mafia Sedan Parked"
	end
	if not ScooterService.OwnsMafiaSedan(player) then
		return false, string.format("Unlock the Armored Black Mafia Sedan (%d Gold) in Empire Upgrades (U) first!", ScooterService.SEDAN_COIN_COST)
	end
	return mountMafiaSedan(player)
end

function ScooterService.BuyWithCoins(player: Player): (boolean, string)
	if ScooterService.OwnsMotorbike(player) then
		return false, "You already own the Sport Motorbike!"
	end
	if not PlayerDataService.SpendCoins(player, ScooterService.MOTORBIKE_COIN_COST) then
		return false, string.format("Need %d Gold to buy Motorbike (or unlock with 79 R$!)", ScooterService.MOTORBIKE_COIN_COST)
	end
	PlayerDataService.SetOwnsMotorbike(player, true)
	mountMotorbike(player)
	print(string.format("[ScooterService] %s bought the Sport Delivery Motorbike with %d Gold!", player.Name, ScooterService.MOTORBIKE_COIN_COST))
	return true, "Unlocked Sport Delivery Motorbike! (Press V anytime to ride)"
end

function ScooterService.ToggleScooter(player: Player): (boolean, string)
	if activeBikes[player] and activeBikes[player].Parent then
		local bail = unmountMotorbike(player, true)
		return true, bail or "Motorbike Parked"
	end
	return mountMotorbike(player)
end

function ScooterService.IsOnScooter(player: Player): boolean
	return activeBikes[player] ~= nil and activeBikes[player].Parent ~= nil
end

local HOSTILE_RAM_TAGS = {
	"RivalAIUnit",
	"MafiaUnit",
	"ApexMafiaUnit",
	"RivalSamuraiUnit",
	"PenthouseBossUnit",
	"TurfGuardUnit",
}

local function stepVehicleRamCollisions(): ()
	if next(activeBikes) == nil then
		return
	end
	local now = os.clock()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local combatFeedbackEv = if remotes then remotes:FindFirstChild("CombatFeedback") else nil

	for player, bike in pairs(activeBikes) do
		if not bike or not bike.Parent then
			continue
		end
		local char = player.Character
		local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		if not char or not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
			continue
		end

		local curPos = root.Position
		local prevPos = lastBikePos[player]
		local prevAt = lastBikeSampleAt[player]
		local measuredSpeed = 0
		local measuredDir = root.CFrame.LookVector
		if prevPos and prevAt then
			local sampleDt = math.max(0.02, now - prevAt)
			local flatDisp = Vector3.new(curPos.X - prevPos.X, 0, curPos.Z - prevPos.Z)
			if flatDisp.Magnitude < 25 then -- Ignore teleports (ReturnHome, etc.)
				measuredSpeed = flatDisp.Magnitude / sampleDt
				if flatDisp.Magnitude > 0.15 then
					measuredDir = flatDisp.Unit
				end
			end
		end
		lastBikePos[player] = curPos
		lastBikeSampleAt[player] = now

		local vel = root.AssemblyLinearVelocity
		local horizVel = Vector3.new(vel.X, 0, vel.Z)
		local horizSpeed = math.max(measuredSpeed, horizVel.Magnitude)
		local moveDir = if measuredSpeed >= horizVel.Magnitude and measuredSpeed > 1
			then measuredDir
			elseif horizVel.Magnitude > 0.1 then horizVel.Unit
			else root.CFrame.LookVector

		if horizSpeed >= 12 then
			local prevPeak = recentPeakSpeed[player]
			if not prevPeak or (now - prevPeak.At) > 0.35 or horizSpeed >= prevPeak.Speed then
				recentPeakSpeed[player] = { Speed = horizSpeed, Dir = moveDir, At = now }
			end
		end

		if horizSpeed < 16 then
			continue
		end

		local isTurbo = char:GetAttribute("BikeTurboActive") == true
		local hasArmor = PlayerDataService.GetProfile(player).HasVehicleArmor == true
		local myFaction = BaseService.GetPlayerFactionId(player)
		local impactOrigin = root.Position + root.CFrame.LookVector * 2.5
		local hitRadius = if char:GetAttribute("RidingMafiaSedan") == true then 8.2 else 6.4

		for _, tagName in ipairs(HOSTILE_RAM_TAGS) do
			for _, inst in ipairs(CollectionService:GetTagged(tagName)) do
				if not inst:IsA("Model") or not inst.Parent then
					continue
				end
				if inst:GetAttribute("IsFriendlyRestaurantNPC") == true then
					continue
				end
				if tagName == "TurfGuardUnit" and inst:GetAttribute("Faction") == myFaction then
					continue
				end
				local cdUntil = ramHitCooldowns[inst]
				if cdUntil and cdUntil > now then
					continue
				end
				local tHum = inst:FindFirstChildOfClass("Humanoid")
				local tRoot = inst:FindFirstChild("HumanoidRootPart") or inst.PrimaryPart
				if not tHum or tHum.Health <= 0 or not tRoot or not tRoot:IsA("BasePart") then
					continue
				end
				local delta = tRoot.Position - impactOrigin
				if math.abs(delta.Y) <= 6.5 and Vector3.new(delta.X, 0, delta.Z).Magnitude <= hitRadius then
					ramHitCooldowns[inst] = now + 0.65
					local baseDmg = math.clamp((horizSpeed - 14) * 1.45, 20, 88)
					if isTurbo then
						baseDmg *= 1.30
					end
					if hasArmor then
						baseDmg *= 1.15
					end
					local finalDmg = math.floor(baseDmg + 0.5)
					inst:SetAttribute("LastAttackerUserId", player.UserId)
					inst:SetAttribute("LastAttackedAt", now)
					inst:SetAttribute("LastHitDir", moveDir)
					tHum:TakeDamage(finalDmg)
					local isKill = (tHum.Health <= 0)

					-- Realistic physics knockback launch along the motorbike's velocity!
					local knockSpeed = math.clamp(horizSpeed * 0.95, 24, 58)
					pcall(function()
						tRoot.AssemblyLinearVelocity = moveDir * knockSpeed + Vector3.new(0, 14, 0)
					end)
					spawnImpactBurst(tRoot.Position, Color3.fromRGB(255, 142, 48), 18, 0.62, if isKill then 0.85 else 1.05)

					if combatFeedbackEv and combatFeedbackEv:IsA("RemoteEvent") then
						combatFeedbackEv:FireClient(player, {
							Kind = "Hit",
							Damage = finalDmg,
							IsHeadshot = false,
							IsKill = isKill,
							HitPos = tRoot.Position,
						})
					end
				end
			end
		end
	end

	-- Prune expired cooldown entries periodically
	for m, expAt in pairs(ramHitCooldowns) do
		if expAt < now - 2 or not m.Parent then
			ramHitCooldowns[m] = nil
		end
	end
end

function ScooterService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	local function hookPlayer(player: Player)
		if charConns[player] then
			charConns[player]:Disconnect()
		end
		charConns[player] = player.CharacterAdded:Connect(function()
			unmountMotorbike(player, false)
		end)
	end

	Players.PlayerAdded:Connect(hookPlayer)
	playerRemovingConn = Players.PlayerRemoving:Connect(function(player)
		unmountMotorbike(player, false)
		if charConns[player] then
			charConns[player]:Disconnect()
			charConns[player] = nil
		end
	end)

	local ramAccum = 0
	ramHeartbeatConn = RunService.Heartbeat:Connect(function(dt: number)
		ramAccum += dt
		if ramAccum >= 0.08 then
			ramAccum = 0
			stepVehicleRamCollisions()
		end
	end)

	for _, p in ipairs(Players:GetPlayers()) do
		hookPlayer(p)
	end

	print("[Food Empire] ScooterService started (Superbike Ram Combat, High-Speed Bail-Out Physics, Garage Tuning & Kawasaki Z1000 Audio ready)!")
end

function ScooterService.Stop(): ()
	isRunning = false
	if ramHeartbeatConn then
		ramHeartbeatConn:Disconnect()
		ramHeartbeatConn = nil
	end
	if playerRemovingConn then
		playerRemovingConn:Disconnect()
		playerRemovingConn = nil
	end
	for p, conn in pairs(charConns) do
		conn:Disconnect()
		charConns[p] = nil
		unmountMotorbike(p, false)
	end
	table.clear(ramHitCooldowns)
end

return ScooterService
