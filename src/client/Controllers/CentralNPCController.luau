--!strict

-- CentralNPCController: 36 authentic Roblox R15 MeshPart strolling citizens & street chefs
-- across Central Park, Central Plaza & Mid-Town Boulevards.
-- Reacts realistically to nearby gunfire & fights: startled scream, hands raised / head-shielding,
-- nervous shoulder glances, frantic sprint directly away from danger, then shaky nervous cooldown!

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local MafiaVisualBuilder = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("MafiaVisualBuilder")
)
local NPCAnimationEngine = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("NPCAnimationEngine")
)
local AudioController = require("./AudioController")

type CitizenRig = {
	Model: Model,
	RootPart: BasePart,
	Head: BasePart,
	FootOffset: number,
	ChatLabel: TextLabel,
	ChatStroke: UIStroke,
	ChatGui: BillboardGui,
	Waypoints: { Vector3 },
	TargetIndex: number,
	CurrentPos: Vector3,
	FacingYaw: number,
	WalkSpeed: number,
	CurrentSpeed: number,
	WalkPhase: number,
	WalkPersonality: string,
	TurnBank: number,
	WillPauseNext: boolean,
	PauseTimer: number,
	ChatTimer: number,
	PanicStartAt: number,
	PanicUntil: number,
	NervousUntil: number,
	ThreatPos: Vector3,
	PanicStyle: number,
	WeaveSeed: number,
	WasPanicking: boolean,
}

local CentralNPCController = {}

local PLATFORM_Y = 1.35
local PANIC_TRIGGER_RADIUS = 115
local PANIC_SAFE_DIST = 108
local steppedConn: RBXScriptConnection? = nil
local npcFolder: Folder? = nil
local rigs: { CitizenRig } = {}
local threatWired = false
local globalRng = Random.new(20261130)
local frameCounter = 0

local CHAT_LINES = {
	"Mmm, smells delicious here!",
	"Heading to Sushi Palace!",
	"Fresh pastries at the Bakery!",
	"Who's the Food Emperor?",
	"Best burgers on the island!",
	"Love these cherry blossoms!",
	"Craving a Tropical Smoothie!",
	"Checking out Spice Market!",
	"That Crown Hall is huge!",
	"Time for a sizzling steak!",
	"Great food at Ramen Bar!",
	"Such a lively town square!",
}

local PANIC_LINES = {
	"GUNSHOTS! RUN!",
	"GET OUT OF HERE!",
	"TAKE COVER! SHOOTING!",
	"MAFIA FIGHT! RUN AWAY!",
	"HELP! SOMEONE'S SHOOTING!",
	"OH NO! GET DOWN!",
	"STAY BACK! DON'T LOOK BACK!",
	"CLEAR THE PLAZA! RUN!",
}

local NERVOUS_LINES = {
	"Is the shooting over...?",
	"My heart is pounding...",
	"That was way too close...",
	"Better stay away from there...",
	"Are they still fighting...?",
}

local C_CALM_STROKE = Color3.fromRGB(64, 68, 78)
local C_CALM_TEXT = Color3.fromRGB(228, 224, 216)
local C_PANIC_STROKE = Color3.fromRGB(168, 36, 44)
local C_PANIC_TEXT = Color3.fromRGB(248, 178, 174)
local C_NERVOUS_STROKE = Color3.fromRGB(172, 142, 76)
local C_NERVOUS_TEXT = Color3.fromRGB(236, 218, 174)

local CHEF_APRONS = {
	Color3.fromRGB(128, 34, 40),
	Color3.fromRGB(48, 72, 58),
	Color3.fromRGB(52, 62, 82),
	Color3.fromRGB(98, 74, 46),
}

local function pickWalkPersonality(index: number, isChef: boolean): string
	if isChef then
		return if index % 3 == 0 then "BriskCommuter" else "UrbanStride"
	end
	local slot = index % 10
	if slot == 2 or slot == 6 or slot == 9 then
		return "CasualPockets"
	elseif slot == 3 or slot == 7 then
		return "PhoneStroll"
	elseif slot == 5 then
		return "BriskCommuter"
	end
	return "UrbanStride"
end

local function buildNPCModel(parent: Instance, index: number, rng: Random, startPos: Vector3, waypoints: { Vector3 }, startIdx: number): CitizenRig
	local isChef = (index % 4 == 0)
	local personality = pickWalkPersonality(index, isChef)
	local spawnCF = CFrame.new(startPos.X, PLATFORM_Y + 3.0, startPos.Z)
	local scale = rng:NextNumber(0.95, 1.05)

	local rigHandle: MafiaVisualBuilder.RigHandle
	if isChef then
		local apronCol = CHEF_APRONS[(index % #CHEF_APRONS) + 1]
		rigHandle = MafiaVisualBuilder.BuildChefRig("PlazaCitizen_" .. tostring(index), apronCol, scale, spawnCF, false)
	else
		rigHandle = MafiaVisualBuilder.BuildCustomerRig("PlazaCitizen_" .. tostring(index), index, scale, spawnCF)
	end

	if personality == "PhoneStroll" then
		MafiaVisualBuilder.AttachCitizenPhone(rigHandle)
	end

	local m = rigHandle.Model
	local root = rigHandle.Root
	local head = rigHandle.Head

	-- Measure exact vertical offset from HumanoidRootPart center down to the sole of LeftFoot
	local footOffset = math.clamp(root.Position.Y - (rigHandle.LeftFoot.Position.Y - rigHandle.LeftFoot.Size.Y * 0.5), 2.5, 3.6)

	-- Anchor ONLY HumanoidRootPart; keep all R15 limbs & welded accessories massless/non-collidable
	root.Anchored = true
	for _, desc in ipairs(m:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.CastShadow = false
			if desc ~= root then
				desc.Anchored = false
				desc.Massless = true
			end
		end
	end

	m:SetAttribute("IsPanicking", false)
	m:SetAttribute("PanicState", "Calm")
	m:SetAttribute("WalkPersonality", personality)

	-- Dark-noir refined citizen speech bubble
	local bb = Instance.new("BillboardGui")
	bb.Name = "CitizenChat"
	bb.Size = UDim2.fromOffset(198, 32)
	bb.StudsOffset = Vector3.new(0, 2.35, 0)
	bb.MaxDistance = 82
	bb.Enabled = false
	bb.Parent = head

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
	lbl.BackgroundTransparency = 0.08
	lbl.Font = Enum.Font.GothamBold
	lbl.Text = ""
	lbl.TextColor3 = C_CALM_TEXT
	lbl.TextSize = 11
	lbl.TextWrapped = true
	lbl.Parent = bb

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = lbl

	local stroke = Instance.new("UIStroke")
	stroke.Color = C_CALM_STROKE
	stroke.Thickness = 1.3
	stroke.Parent = lbl

	m.Parent = parent

	local baseSpeed = if personality == "BriskCommuter"
		then rng:NextNumber(9.4, 11.2)
		elseif personality == "CasualPockets" then rng:NextNumber(6.5, 7.9)
		elseif personality == "PhoneStroll" then rng:NextNumber(6.0, 7.4)
		else rng:NextNumber(7.5, 9.2)

	return {
		Model = m,
		RootPart = root,
		Head = head,
		FootOffset = footOffset,
		ChatLabel = lbl,
		ChatStroke = stroke,
		ChatGui = bb,
		Waypoints = waypoints,
		TargetIndex = startIdx,
		CurrentPos = startPos,
		FacingYaw = 0,
		WalkSpeed = baseSpeed,
		CurrentSpeed = 0,
		WalkPhase = rng:NextNumber(0, math.pi * 2),
		WalkPersonality = personality,
		TurnBank = 0,
		WillPauseNext = rng:NextNumber(0, 1) < 0.35,
		PauseTimer = rng:NextNumber(0, 1.5),
		ChatTimer = 0,
		PanicStartAt = -99,
		PanicUntil = 0,
		NervousUntil = 0,
		ThreatPos = Vector3.zero,
		PanicStyle = rng:NextInteger(1, 2),
		WeaveSeed = rng:NextNumber(0, math.pi * 2),
		WasPanicking = false,
	}
end

local function updateRigPose(
	rig: CitizenRig,
	mode: "Walk" | "Idle" | "Panic" | "Nervous",
	now: number,
	dt: number,
	camPos: Vector3
): ()
	local spdFrac = if mode == "Walk"
		then math.clamp(rig.CurrentSpeed / math.max(rig.WalkSpeed, 1), 0, 1.15)
		else 0
	local bob = NPCAnimationEngine.StepCitizen(
		rig.Model,
		mode,
		rig.WalkPhase,
		rig.PanicStartAt,
		rig.WeaveSeed,
		now,
		dt,
		camPos,
		frameCounter,
		rig.WalkPersonality,
		rig.TurnBank,
		spdFrac
	)
	rig.RootPart.CFrame = CFrame.new(rig.CurrentPos.X, PLATFORM_Y + rig.FootOffset + bob, rig.CurrentPos.Z)
		* CFrame.Angles(0, rig.FacingYaw, 0)
end

local function triggerPanicNear(threatPos: Vector3): ()
	local now = os.clock()
	local panickedAny = false
	local closestDist = 9999

	for _, rig in ipairs(rigs) do
		local d = (Vector3.new(rig.CurrentPos.X - threatPos.X, 0, rig.CurrentPos.Z - threatPos.Z)).Magnitude
		if d <= PANIC_TRIGGER_RADIUS then
			local newlyScared = rig.PanicUntil <= now
			if newlyScared then
				rig.PanicStartAt = now
			end
			rig.ThreatPos = threatPos
			local dur = globalRng:NextNumber(7.5, 10.5)
			rig.PanicUntil = math.max(rig.PanicUntil, now + dur)
			rig.NervousUntil = rig.PanicUntil + globalRng:NextNumber(3.0, 4.2)
			rig.PauseTimer = 0
			rig.Model:SetAttribute("IsPanicking", true)
			rig.Model:SetAttribute("PanicState", "Panic")

			if newlyScared or rig.ChatTimer <= 0.4 then
				rig.ChatLabel.Text = PANIC_LINES[globalRng:NextInteger(1, #PANIC_LINES)]
				rig.ChatLabel.TextColor3 = C_PANIC_TEXT
				rig.ChatStroke.Color = C_PANIC_STROKE
				rig.ChatGui.Enabled = true
				rig.ChatTimer = globalRng:NextNumber(3.2, 4.8)
			end
			panickedAny = true
			if d < closestDist then
				closestDist = d
			end
		end
	end

	if panickedAny then
		local playerChar = Players.LocalPlayer.Character
		local pRoot = if playerChar then playerChar:FindFirstChild("HumanoidRootPart") else nil
		local listenerDist = if pRoot and pRoot:IsA("BasePart")
			then (pRoot.Position - threatPos).Magnitude
			else closestDist
		if listenerDist <= 140 then
			local vol = math.clamp(1 - (listenerDist / 145), 0.25, 1.0)
			AudioController.PlayCivilianPanicScream(vol)
		end
	end
end

local function findNearestWaypointIdx(pos: Vector3, waypoints: { Vector3 }): number
	local bestIdx = 1
	local bestDist = math.huge
	for i, wp in ipairs(waypoints) do
		local d = (Vector3.new(wp.X - pos.X, 0, wp.Z - pos.Z)).Magnitude
		if d < bestDist then
			bestDist = d
			bestIdx = i
		end
	end
	return bestIdx
end

local function makeCircleWaypoints(radius: number, count: number, reverse: boolean): { Vector3 }
	local pts: { Vector3 } = {}
	for i = 1, count do
		local idx = if reverse then (count - i + 1) else i
		local a = (idx / count) * math.pi * 2
		table.insert(pts, Vector3.new(math.cos(a) * radius, PLATFORM_Y, math.sin(a) * radius))
	end
	return pts
end

function CentralNPCController.Start(): ()
	if steppedConn then
		return
	end

	if not threatWired then
		threatWired = true
		AudioController.OnCombatThreat(function(worldPos: Vector3, _kind: string)
			triggerPanicNear(worldPos)
		end)
	end

	local existing = Workspace:FindFirstChild("CentralDistrictCitizens")
	if existing then existing:Destroy() end

	local folder = Instance.new("Folder")
	folder.Name = "CentralDistrictCitizens"
	folder.Parent = Workspace
	npcFolder = folder

	local rng = Random.new(20261130)
	table.clear(rigs)

	-- Circuit 1: Expanded Grand Central Shop Promenade (routed clear of Royal Hall Steps, Mafia Restaurants, Blackout Truck & Central Park Bistro)
	local outerCW: { Vector3 } = {
		Vector3.new(0, PLATFORM_Y, -94),
		Vector3.new(86, PLATFORM_Y, -86),
		Vector3.new(124, PLATFORM_Y, 0),
		Vector3.new(86, PLATFORM_Y, 86),
		Vector3.new(86, PLATFORM_Y, 124),
		Vector3.new(0, PLATFORM_Y, 124),
		Vector3.new(-86, PLATFORM_Y, 86),
		Vector3.new(-124, PLATFORM_Y, 0),
		Vector3.new(-86, PLATFORM_Y, -86),
	}
	local outerCCW: { Vector3 } = {
		Vector3.new(0, PLATFORM_Y, 118),
		Vector3.new(78, PLATFORM_Y, 118),
		Vector3.new(80, PLATFORM_Y, 80),
		Vector3.new(116, PLATFORM_Y, 0),
		Vector3.new(80, PLATFORM_Y, -80),
		Vector3.new(0, PLATFORM_Y, -90),
		Vector3.new(-80, PLATFORM_Y, -88),
		Vector3.new(-116, PLATFORM_Y, 0),
		Vector3.new(-80, PLATFORM_Y, 80),
	}

	-- Circuit 2: Inner Turquoise Fountain & Shipment Bay Plaza Ring
	local fountainCW = makeCircleWaypoints(32, 12, false)
	local fountainCCW = makeCircleWaypoints(35, 12, true)

	-- Circuit 3: Grand Avenue Crosswalks inside Expanded Central Plaza
	local ewRoute: { Vector3 } = {
		Vector3.new(-126, PLATFORM_Y, 10),
		Vector3.new(-42, PLATFORM_Y, 10),
		Vector3.new(-42, PLATFORM_Y, -10),
		Vector3.new(-126, PLATFORM_Y, -10),
	}
	local ewRouteEast: { Vector3 } = {
		Vector3.new(126, PLATFORM_Y, -10),
		Vector3.new(42, PLATFORM_Y, -10),
		Vector3.new(42, PLATFORM_Y, 10),
		Vector3.new(126, PLATFORM_Y, 10),
	}
	local southRoute: { Vector3 } = {
		Vector3.new(-12, PLATFORM_Y, 126),
		Vector3.new(-12, PLATFORM_Y, 62),
		Vector3.new(12, PLATFORM_Y, 62),
		Vector3.new(12, PLATFORM_Y, 126),
	}

	-- Circuit 4: Mid-Town Culinary Boulevard Sidewalks
	local midNorth: { Vector3 } = {
		Vector3.new(-22, PLATFORM_Y, -245),
		Vector3.new(-22, PLATFORM_Y, -455),
		Vector3.new(22, PLATFORM_Y, -455),
		Vector3.new(22, PLATFORM_Y, -245),
	}
	local midSouth: { Vector3 } = {
		Vector3.new(-22, PLATFORM_Y, 245),
		Vector3.new(-22, PLATFORM_Y, 455),
		Vector3.new(22, PLATFORM_Y, 455),
		Vector3.new(22, PLATFORM_Y, 245),
	}
	local midEast: { Vector3 } = {
		Vector3.new(245, PLATFORM_Y, -22),
		Vector3.new(455, PLATFORM_Y, -22),
		Vector3.new(455, PLATFORM_Y, 22),
		Vector3.new(245, PLATFORM_Y, 22),
	}
	local midWest: { Vector3 } = {
		Vector3.new(-245, PLATFORM_Y, -22),
		Vector3.new(-455, PLATFORM_Y, -22),
		Vector3.new(-455, PLATFORM_Y, 22),
		Vector3.new(-245, PLATFORM_Y, 22),
	}

	local routeDefs: { { Waypoints: { Vector3 }, StartIdx: number } } = {
		{ Waypoints = outerCW, StartIdx = 1 }, { Waypoints = outerCW, StartIdx = 2 },
		{ Waypoints = outerCW, StartIdx = 4 }, { Waypoints = outerCW, StartIdx = 5 },
		{ Waypoints = outerCW, StartIdx = 7 }, { Waypoints = outerCW, StartIdx = 8 },
		{ Waypoints = outerCCW, StartIdx = 1 }, { Waypoints = outerCCW, StartIdx = 3 },
		{ Waypoints = outerCCW, StartIdx = 4 }, { Waypoints = outerCCW, StartIdx = 6 },
		{ Waypoints = outerCCW, StartIdx = 7 }, { Waypoints = outerCCW, StartIdx = 9 },
		{ Waypoints = fountainCW, StartIdx = 1 }, { Waypoints = fountainCW, StartIdx = 5 }, { Waypoints = fountainCW, StartIdx = 9 },
		{ Waypoints = fountainCCW, StartIdx = 2 }, { Waypoints = fountainCCW, StartIdx = 6 }, { Waypoints = fountainCCW, StartIdx = 10 },
		{ Waypoints = ewRoute, StartIdx = 1 }, { Waypoints = ewRoute, StartIdx = 3 },
		{ Waypoints = ewRouteEast, StartIdx = 1 }, { Waypoints = ewRouteEast, StartIdx = 3 },
		{ Waypoints = southRoute, StartIdx = 1 }, { Waypoints = southRoute, StartIdx = 3 },
		{ Waypoints = midNorth, StartIdx = 1 }, { Waypoints = midNorth, StartIdx = 2 }, { Waypoints = midNorth, StartIdx = 4 },
		{ Waypoints = midSouth, StartIdx = 1 }, { Waypoints = midSouth, StartIdx = 2 }, { Waypoints = midSouth, StartIdx = 4 },
		{ Waypoints = midEast, StartIdx = 1 }, { Waypoints = midEast, StartIdx = 2 }, { Waypoints = midEast, StartIdx = 4 },
		{ Waypoints = midWest, StartIdx = 1 }, { Waypoints = midWest, StartIdx = 2 }, { Waypoints = midWest, StartIdx = 4 },
	}

	local initNow = os.clock()
	for i, def in ipairs(routeDefs) do
		local wp = def.Waypoints
		local startPos = wp[def.StartIdx]
		local nextIdx = (def.StartIdx % #wp) + 1
		local rig = buildNPCModel(folder, i, rng, startPos, wp, nextIdx)
		updateRigPose(rig, "Idle", initNow, 0.016, Vector3.zero)
		table.insert(rigs, rig)
	end

	steppedConn = RunService.Stepped:Connect(function(_time: number, dt: number)
		local clampedDt = math.min(dt, 0.05)
		local now = os.clock()
		frameCounter += 1
		local cam = Workspace.CurrentCamera
		local camPos = if cam then cam.CFrame.Position else Vector3.zero

		for _, rig in ipairs(rigs) do
			if rig.ChatTimer > 0 then
				rig.ChatTimer -= clampedDt
				if rig.ChatTimer <= 0 then
					rig.ChatGui.Enabled = false
				end
			end

			local isPanicking = now < rig.PanicUntil
			local isNervous = (not isPanicking) and (now < rig.NervousUntil)

			if isPanicking then
				rig.WasPanicking = true
				local away = Vector3.new(rig.CurrentPos.X - rig.ThreatPos.X, 0, rig.CurrentPos.Z - rig.ThreatPos.Z)
				local distFromThreat = away.Magnitude
				if distFromThreat >= PANIC_SAFE_DIST then
					-- Reached safe distance -> transition into shaky nervous look-around!
					rig.PanicUntil = now
					rig.NervousUntil = now + rng:NextNumber(2.8, 4.0)
					rig.Model:SetAttribute("PanicState", "Nervous")
					rig.ChatLabel.Text = NERVOUS_LINES[rng:NextInteger(1, #NERVOUS_LINES)]
					rig.ChatLabel.TextColor3 = C_NERVOUS_TEXT
					rig.ChatStroke.Color = C_NERVOUS_STROKE
					rig.ChatGui.Enabled = true
					rig.ChatTimer = 3.0
					updateRigPose(rig, "Nervous", now, clampedDt, camPos)
					continue
				end

				local baseDir = if distFromThreat > 0.2 then (away / distFromThreat) else Vector3.new(math.cos(rig.WeaveSeed), 0, math.sin(rig.WeaveSeed))
				-- Slight realistic organic weave so fleeing citizens scatter naturally
				local perp = Vector3.new(-baseDir.Z, 0, baseDir.X)
				local fleeDir = (baseDir + perp * (math.sin(now * 2.2 + rig.WeaveSeed) * 0.26)).Unit
				-- Brief crouch-flinch beat (0.28s) before bolting at full sprint speed!
				local panicElapsed = now - rig.PanicStartAt
				local startleMult = if panicElapsed < 0.28 then 0.14 elseif panicElapsed < 0.56 then 0.62 else 1.0
				local fleeSpeed = math.clamp(rig.WalkSpeed * 2.15, 19.5, 24.5) * startleMult
				local nextPos = rig.CurrentPos + fleeDir * (fleeSpeed * clampedDt)

				-- Keep Central Plaza / Boulevard citizens safely on dry island ground
				nextPos = Vector3.new(
					math.clamp(nextPos.X, -470, 470),
					PLATFORM_Y,
					math.clamp(nextPos.Z, -470, 470)
				)
				rig.CurrentPos = nextPos

				local desiredYaw = math.atan2(-fleeDir.X, -fleeDir.Z)
				local diff = (desiredYaw - rig.FacingYaw + math.pi) % (math.pi * 2) - math.pi
				rig.FacingYaw += diff * math.min(1, clampedDt * 13)

				rig.WalkPhase += clampedDt * (fleeSpeed * 0.78)
				updateRigPose(rig, "Panic", now, clampedDt, camPos)
				continue
			elseif isNervous then
				if rig.WasPanicking then
					rig.WasPanicking = false
					rig.Model:SetAttribute("PanicState", "Nervous")
					if rig.ChatTimer <= 0.4 then
						rig.ChatLabel.Text = NERVOUS_LINES[rng:NextInteger(1, #NERVOUS_LINES)]
						rig.ChatLabel.TextColor3 = C_NERVOUS_TEXT
						rig.ChatStroke.Color = C_NERVOUS_STROKE
						rig.ChatGui.Enabled = true
						rig.ChatTimer = 2.8
					end
				end
				updateRigPose(rig, "Nervous", now, clampedDt, camPos)
				continue
			elseif rig.Model:GetAttribute("IsPanicking") == true then
				rig.WasPanicking = false
				rig.CurrentSpeed = 0
				rig.TurnBank = 0
				rig.Model:SetAttribute("IsPanicking", false)
				rig.Model:SetAttribute("PanicState", "Calm")
				rig.TargetIndex = findNearestWaypointIdx(rig.CurrentPos, rig.Waypoints)
			end

			if rig.PauseTimer > 0 then
				rig.PauseTimer -= clampedDt
				rig.CurrentSpeed = 0
				rig.TurnBank *= math.max(0, 1 - clampedDt * 8)
				updateRigPose(rig, "Idle", now, clampedDt, camPos)
				continue
			end

			local target = rig.Waypoints[rig.TargetIndex]
			local delta = Vector3.new(target.X - rig.CurrentPos.X, 0, target.Z - rig.CurrentPos.Z)
			local dist = delta.Magnitude
			local arriveThreshold = if rig.WillPauseNext then 1.25 else 2.2

			if dist < arriveThreshold then
				local shouldPause = rig.WillPauseNext
				rig.TargetIndex = (rig.TargetIndex % #rig.Waypoints) + 1
				rig.WillPauseNext = rng:NextNumber(0, 1) < 0.35
				if shouldPause then
					rig.PauseTimer = rng:NextNumber(1.8, 3.6)
					rig.CurrentSpeed = 0
					rig.TurnBank = 0
					if rng:NextNumber(0, 1) < 0.45 then
						rig.ChatLabel.Text = CHAT_LINES[rng:NextInteger(1, #CHAT_LINES)]
						rig.ChatLabel.TextColor3 = C_CALM_TEXT
						rig.ChatStroke.Color = C_CALM_STROKE
						rig.ChatGui.Enabled = true
						rig.ChatTimer = 3.2
					end
					updateRigPose(rig, "Idle", now, clampedDt, camPos)
				else
					updateRigPose(rig, "Walk", now, clampedDt, camPos)
				end
			else
				-- Smooth step-off acceleration & cushioned plant-step deceleration before stopping!
				local targetSpeed = rig.WalkSpeed
				if rig.WillPauseNext and dist < 4.8 then
					targetSpeed = rig.WalkSpeed * math.clamp(dist / 4.8, 0.24, 1.0)
				end
				local accelRate = if targetSpeed < rig.CurrentSpeed then 7.5 else 5.2
				rig.CurrentSpeed += (targetSpeed - rig.CurrentSpeed) * math.min(1, clampedDt * accelRate)

				local step = math.min(dist, math.max(0.2, rig.CurrentSpeed) * clampedDt)
				local dir = delta / dist
				rig.CurrentPos += dir * step

				local desiredYaw = math.atan2(-dir.X, -dir.Z)
				local diff = (desiredYaw - rig.FacingYaw + math.pi) % (math.pi * 2) - math.pi
				local prevYaw = rig.FacingYaw
				rig.FacingYaw += diff * math.min(1, clampedDt * 7.5)
				local yawRate = ((rig.FacingYaw - prevYaw + math.pi) % (math.pi * 2) - math.pi) / math.max(clampedDt, 0.001)

				-- Anticipatory look-ahead corner bank when gliding toward a non-pausing turn!
				local lookAheadBank = 0
				if not rig.WillPauseNext and dist < 9.5 and #rig.Waypoints >= 2 then
					local nextIdx = (rig.TargetIndex % #rig.Waypoints) + 1
					local nextWp = rig.Waypoints[nextIdx]
					local nextDelta = Vector3.new(nextWp.X - target.X, 0, nextWp.Z - target.Z)
					if nextDelta.Magnitude > 0.5 then
						local nextDir = nextDelta.Unit
						local nextYaw = math.atan2(-nextDir.X, -nextDir.Z)
						local turnAng = (nextYaw - desiredYaw + math.pi) % (math.pi * 2) - math.pi
						local prox = 1 - math.clamp((dist - 2.0) / 7.5, 0, 1)
						lookAheadBank = math.clamp(turnAng / math.rad(55), -1, 1) * prox * 0.72
					end
				end
				local rawBank = math.clamp(yawRate / 1.9 + lookAheadBank, -1, 1)
				rig.TurnBank += (rawBank - rig.TurnBank) * math.min(1, clampedDt * 8)

				local phaseGain = if rig.WalkPersonality == "BriskCommuter" then 0.96 else 1.02
				rig.WalkPhase += clampedDt * (rig.CurrentSpeed * phaseGain)
				updateRigPose(rig, "Walk", now, clampedDt, camPos)
			end
		end
	end)
end

function CentralNPCController.Stop(): ()
	if steppedConn then
		steppedConn:Disconnect()
		steppedConn = nil
	end
	if npcFolder then
		npcFolder:Destroy()
		npcFolder = nil
	end
	table.clear(rigs)
end

return CentralNPCController
