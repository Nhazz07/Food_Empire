--!strict

-- AmbientEffectsController:
-- Drives world ambient props (Windmill, Boats, Sailboats, Drifting Clouds, Motorbike Wheels, Spin Wheel)
-- on Heartbeat, and runs ALL live NPC skeletal animations (Combat Mafia/Rivals/Bodyguards,
-- Customers, Waiters, Grounded Kitchen Chefs & 5-Beat Staggered Deaths) on RunService.Stepped
-- via the unified Option 3 Hybrid 15-Joint IK/FK NPCAnimationEngine!

local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NPCAnimationEngine = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("NPCAnimationEngine")
)

type BobbingBoat = {
	Model: Model,
	BasePivot: CFrame,
	Phase: number,
}

type DriftingCloud = {
	Model: Model,
	Speed: number,
}

local AmbientEffectsController = {}

local heartbeatConn: RBXScriptConnection? = nil
local steppedConn: RBXScriptConnection? = nil

function AmbientEffectsController.Start(): ()
	if heartbeatConn or steppedConn then
		return
	end

	local cachedBlades: Model? = nil
	local cachedBoats: { BobbingBoat } = {}
	local cachedClouds: { DriftingCloud } = {}
	local cachedBurners: { BasePart } = {}
	local cachedKitchenEmitters: { ParticleEmitter } = {}
	local cachedSailboats = false
	local searchCooldown = 0
	local kitchenScanCooldown = 0.5
	local elapsed = 0
	local frameCounter = 0

	local function attachKitchenVFX(part: BasePart, kind: "Steam" | "Sizzle"): ()
		if part:FindFirstChild("KitchenAmbientFX") then
			return
		end
		local pe = Instance.new("ParticleEmitter")
		pe.Name = "KitchenAmbientFX"
		if kind == "Steam" then
			pe.Color = ColorSequence.new(Color3.fromRGB(252, 248, 240))
			pe.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.88),
				NumberSequenceKeypoint.new(0.35, 0.72),
				NumberSequenceKeypoint.new(1, 1),
			})
			pe.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.45),
				NumberSequenceKeypoint.new(1, 1.85),
			})
			pe.Lifetime = NumberRange.new(1.4, 2.2)
			pe.Rate = 4
			pe.Speed = NumberRange.new(1.2, 2.2)
			pe.SpreadAngle = Vector2.new(14, 14)
			pe.EmissionDirection = Enum.NormalId.Top
		else
			pe.Color = ColorSequence.new(Color3.fromRGB(255, 214, 92), Color3.fromRGB(255, 118, 36))
			pe.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.25),
				NumberSequenceKeypoint.new(1, 1),
			})
			pe.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.16),
				NumberSequenceKeypoint.new(1, 0),
			})
			pe.Lifetime = NumberRange.new(0.45, 0.85)
			pe.Rate = 3
			pe.Speed = NumberRange.new(1.8, 3.2)
			pe.SpreadAngle = Vector2.new(32, 32)
			pe.LightEmission = 0.9
			pe.EmissionDirection = Enum.NormalId.Top
		end
		pe.Parent = part
		table.insert(cachedKitchenEmitters, pe)
	end

	-- ------------------------------------------------------------------------
	-- 1. WORLD AMBIENT PROPS (Heartbeat: Windmill, Boats, Clouds, Wheels)
	-- ------------------------------------------------------------------------
	heartbeatConn = RunService.Heartbeat:Connect(function(dt: number)
		local clampedDt = math.min(dt, 0.05)
		elapsed += clampedDt
		searchCooldown -= clampedDt

		if searchCooldown <= 0 then
			searchCooldown = 2.5
			local map = Workspace:FindFirstChild("FoodEmpireMap")
			local sectors = if map then map:FindFirstChild("Sectors") else nil
			local env = if map then map:FindFirstChild("Environment") else nil
			local polish = if env then env:FindFirstChild("Pass3_IslandPolish") else nil

			if (not cachedBlades or not cachedBlades.Parent) and sectors then
				local ranch = sectors:FindFirstChild("Ranch_Territory")
				local wm = if ranch then ranch:FindFirstChild("Ranch_Windmill") else nil
				local blades = if wm then wm:FindFirstChild("WindmillBlades") else nil
				if blades and blades:IsA("Model") and blades.PrimaryPart then
					cachedBlades = blades
				end
			end

			if #cachedBoats == 0 and sectors then
				local port = sectors:FindFirstChild("FishingPort_Territory")
				if port then
					for i = 1, 3 do
						local boat = port:FindFirstChild("FishingBoat_" .. tostring(i))
						if boat and boat:IsA("Model") then
							table.insert(cachedBoats, {
								Model = boat,
								BasePivot = boat:GetPivot(),
								Phase = i * 2.1,
							})
						end
					end
				end
			end

			if not cachedSailboats and polish then
				local sailboats = polish:FindFirstChild("OceanSailboats")
				if sailboats then
					cachedSailboats = true
					local idx = 10
					for _, sb in ipairs(sailboats:GetChildren()) do
						if sb:IsA("Model") then
							idx += 1
							table.insert(cachedBoats, {
								Model = sb,
								BasePivot = sb:GetPivot(),
								Phase = idx * 1.7,
							})
						end
					end
				end
			end

			if #cachedClouds == 0 and polish then
				local cloudGroup = polish:FindFirstChild("StylizedSkyClouds")
				if cloudGroup then
					for _, c in ipairs(cloudGroup:GetChildren()) do
						if c:IsA("Model") and c.PrimaryPart then
							local spd = c:GetAttribute("DriftSpeed")
							table.insert(cachedClouds, {
								Model = c,
								Speed = if type(spd) == "number" then spd else 6.0,
							})
						end
					end
				end
			end
		end

		-- Spin Northeast Ranch Windmill Blades
		if cachedBlades and cachedBlades.Parent then
			local pivot = cachedBlades:GetPivot()
			cachedBlades:PivotTo(pivot * CFrame.Angles(0, 0, clampedDt * 0.85))
		end

		-- Gently bob Fishing Port Boats & Ocean Sailboats
		for i = #cachedBoats, 1, -1 do
			local b = cachedBoats[i]
			if not b.Model.Parent then
				table.remove(cachedBoats, i)
			else
				local waveY = math.sin(elapsed * 1.6 + b.Phase) * 0.45
				local roll = math.cos(elapsed * 1.2 + b.Phase) * math.rad(2.2)
				b.Model:PivotTo(b.BasePivot * CFrame.new(0, waveY, 0) * CFrame.Angles(0, 0, roll))
			end
		end

		-- Drift stylized sky clouds
		for i = #cachedClouds, 1, -1 do
			local c = cachedClouds[i]
			if not c.Model.Parent then
				table.remove(cachedClouds, i)
			else
				local piv = c.Model:GetPivot()
				local nextX = piv.Position.X + c.Speed * clampedDt
				if nextX > 1150 then
					nextX = -1150
				end
				c.Model:PivotTo(CFrame.new(nextX, piv.Position.Y, piv.Position.Z) * piv.Rotation)
			end
		end

		-- Spin 3D Delivery Motorbike Wheels & Central Market Lucky Spin Wheel
		for _, bikeNpc in ipairs(CollectionService:GetTagged("AnimatedMotorbikeWheels")) do
			if bikeNpc:IsA("Model") and bikeNpc:GetAttribute("IsDying") ~= true then
				local root = bikeNpc:FindFirstChild("HumanoidRootPart")
				if root and root:IsA("BasePart") then
					local vel = root.AssemblyLinearVelocity
					local spd = Vector3.new(vel.X, 0, vel.Z).Magnitude
					local fw = root:FindFirstChild("FrontWheelJoint")
					local rw = root:FindFirstChild("RearWheelJoint")
					local spin = CFrame.Angles(-elapsed * math.max(0, spd) * 0.72, 0, 0)
					if fw and fw:IsA("Motor6D") then
						fw.Transform = spin
					end
					if rw and rw:IsA("Motor6D") then
						rw.Transform = spin
					end
				end
			end
		end

		for _, wheelPart in ipairs(CollectionService:GetTagged("SpinningMarketWheel")) do
			if wheelPart:IsA("BasePart") then
				wheelPart.CFrame = wheelPart.CFrame * CFrame.Angles(0, 0, clampedDt * 0.65)
			end
		end

		-- Living Restaurant Kitchen Stove Steam, Sizzle Embers & Warm Flame Flicker (respects Low-GFX FPS Boost!)
		kitchenScanCooldown -= clampedDt
		if kitchenScanCooldown <= 0 then
			kitchenScanCooldown = 4.5
			table.clear(cachedBurners)
			local map = Workspace:FindFirstChild("FoodEmpireMap")
			local bases = if map then (map:FindFirstChild("PlayerBases") or map:FindFirstChild("Bases")) else nil
			if bases then
				for _, desc in ipairs(bases:GetDescendants()) do
					if desc:IsA("BasePart") then
						if desc.Name == "BurnerFlame" then
							table.insert(cachedBurners, desc)
						elseif desc.Name == "StockPotSauce" then
							attachKitchenVFX(desc, "Steam")
						elseif desc.Name == "SauteSkillet" or desc.Name == "TeppanyakiPlancha" then
							attachKitchenVFX(desc, "Sizzle")
						end
					end
				end
			end
		end

		local fxEnabled = Lighting.GlobalShadows ~= false
		for i = #cachedKitchenEmitters, 1, -1 do
			local em = cachedKitchenEmitters[i]
			if not em.Parent then
				table.remove(cachedKitchenEmitters, i)
			elseif em.Enabled ~= fxEnabled then
				em.Enabled = fxEnabled
			end
		end

		if #cachedBurners > 0 then
			local pulse = 0.5 + 0.5 * math.sin(elapsed * 9.5)
			local flameCol = Color3.fromRGB(255, math.floor(132 + 46 * pulse), math.floor(28 + 26 * pulse))
			for i = #cachedBurners, 1, -1 do
				local b = cachedBurners[i]
				if not b.Parent then
					table.remove(cachedBurners, i)
				else
					b.Color = flameCol
				end
			end
		end
	end)

	-- ------------------------------------------------------------------------
	-- 2. OPTION 3 HYBRID 15-JOINT R15 NPC ANIMATION ENGINE (RunService.Stepped!)
	-- Runs cleanly after Roblox Animator/Keyframe evaluation so procedural IK/FK
	-- & aim-tracking never fight keyframed clips and always render at crisp 60 FPS!
	-- ------------------------------------------------------------------------
	local animatedThisFrame: { [Instance]: boolean } = {}
	local UNIT_TAGS = {
		"RivalAIUnit",
		"MafiaUnit",
		"AnimatedCustomerLimbs",
		"AnimatedRaiderLimbs",
	}

	steppedConn = RunService.Stepped:Connect(function(_time: number, dt: number)
		local clampedDt = math.min(dt, 0.05)
		frameCounter += 1
		local serverNow = Workspace:GetServerTimeNow()
		local cam = Workspace.CurrentCamera
		local camPos = if cam then cam.CFrame.Position else Vector3.zero

		table.clear(animatedThisFrame)

		-- 2a. All Combat NPCs (Gunmen, Samurai, Ninjas, Bodyguards, Turf Guards, Raiders) & Dining/Waiter Staff
		for _, tagName in ipairs(UNIT_TAGS) do
			for _, unit in ipairs(CollectionService:GetTagged(tagName)) do
				if not animatedThisFrame[unit] and unit:IsA("Model") then
					animatedThisFrame[unit] = true
					NPCAnimationEngine.StepUnit(unit, clampedDt, elapsed, serverNow, camPos, frameCounter)
				end
			end
		end

		-- 2b. Grounded Kitchen Chefs & Cashiers (real side-stepping leg strides + damped pan toss/chop/sear/plate!)
		local chefIdx = 0
		for _, chef in ipairs(CollectionService:GetTagged("AnimatedKitchenChef")) do
			if chef:IsA("Model") then
				chefIdx += 1
				NPCAnimationEngine.StepChef(chef, chefIdx, clampedDt, elapsed, camPos, frameCounter)
			end
		end

		-- 2c. 5-Beat Staggered 15-Joint Death Collapses (Rivals, Mafia, Specialists & Bodyguards)
		for _, dying in ipairs(CollectionService:GetTagged("DyingNPCUnit")) do
			if dying:IsA("Model") then
				NPCAnimationEngine.StepDeath(dying, serverNow)
			end
		end
	end)
end

function AmbientEffectsController.Stop(): ()
	if heartbeatConn then
		heartbeatConn:Disconnect()
		heartbeatConn = nil
	end
	if steppedConn then
		steppedConn:Disconnect()
		steppedConn = nil
	end
end

return AmbientEffectsController
