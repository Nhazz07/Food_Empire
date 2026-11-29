--!strict

-- UrbanNPCController: Authentic Roblox R15 MeshPart friendly neighborhood citizens
-- across all 52 Urban Turf Districts (Mid-Town, Expanded Corner Neighborhoods & Mini Outposts). Reacts realistically to nearby gunshots, mafia fights,
-- and turf wars: panicked scream, hands raised / head-shielding sprint directly away from
-- combat, shaky nervous cooldown glancing around, then calm return to neighborhood sidewalks!

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local TurfConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("TurfConfig")
)
local MafiaVisualBuilder = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("MafiaVisualBuilder")
)
local NPCAnimationEngine = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("NPCAnimationEngine")
)
local AudioController = require("./AudioController")

type UrbanCitizen = {
	BlockId: string,
	HomeCenter: Vector3,
	Model: Model,
	RootPart: BasePart,
	Head: BasePart,
	FootOffset: number,
	ChatGui: BillboardGui,
	ChatLabel: TextLabel,
	ChatStroke: UIStroke,
	Waypoints: { Vector3 },
	TargetIndex: number,
	CurrentPos: Vector3,
	FacingYaw: number,
	BaseWalkSpeed: number,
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

local UrbanNPCController = {}

local SIDEWALK_Y = 1.55
local PANIC_TRIGGER_RADIUS = 115
local PANIC_SAFE_DIST = 105
local steppedConn: RBXScriptConnection? = nil
local npcFolder: Folder? = nil
local citizens: { UrbanCitizen } = {}
local blockStatesCache: { [string]: { Owner: string, Status: string, UnderAttack: boolean, OwnerName: string } } = {}
local threatWired = false
local globalRng = Random.new(20261123)
local frameCounter = 0

local MAFIA_CHAT_LINES = {
	"Keep your head down, Mafia runs this block...",
	"Great coffee at the corner shop!",
	"Hope someone drives the syndicate out soon!",
	"Love these new midtown towers!",
	"Heading to the bistro for lunch!",
	"Watch out for armed enforcers near the plaza!",
	"Busy neighborhood today!",
	"Best street food in the district!",
}

local LIBERATED_CHAT_LINES = {
	"Streets feel way safer under the new boss!",
	"So glad the Mafia got kicked off our block!",
	"Business is booming on this street!",
	"Best neighborhood in Food Empire!",
	"Grabbing a snack at the plaza kiosk!",
	"Love the new colors on the plaza!",
}

local PANIC_CHAT_LINES = {
	"GUNSHOTS! RUN!",
	"TAKE COVER! SHOOTOUT!",
	"MAFIA FIGHT! GET OUT OF HERE!",
	"HELP! SOMEONE'S SHOOTING!",
	"OH NO! GET OFF THE STREET!",
	"RUN! DON'T LOOK BACK!",
}

local NERVOUS_CHAT_LINES = {
	"Is the fight over...?",
	"My hands are shaking...",
	"That was terrifying...",
	"Stay clear of that corner...",
}

local C_CALM_STROKE = Color3.fromRGB(64, 68, 78)
local C_CALM_TEXT = Color3.fromRGB(228, 224, 216)
local C_PANIC_STROKE = Color3.fromRGB(168, 36, 44)
local C_PANIC_TEXT = Color3.fromRGB(248, 178, 174)
local C_NERVOUS_STROKE = Color3.fromRGB(172, 142, 76)
local C_NERVOUS_TEXT = Color3.fromRGB(236, 218, 174)

local function pickUrbanWalkPersonality(index: number, isChef: boolean): string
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

local function buildCitizen(parent: Instance, blockId: string, homeCenter: Vector3, index: number, rng: Random, waypoints: { Vector3 }, startIdx: number): UrbanCitizen
	local startPos = waypoints[startIdx]
	local nextIdx = (startIdx % #waypoints) + 1
	local spawnCF = CFrame.new(startPos.X, SIDEWALK_Y + 3.0, startPos.Z)
	local scale = rng:NextNumber(0.95, 1.05)
	local isChef = (index % 5 == 0)
	local personality = pickUrbanWalkPersonality(index, isChef)

	local rigHandle: MafiaVisualBuilder.RigHandle
	if isChef then
		rigHandle = MafiaVisualBuilder.BuildChefRig("UrbanCitizen_" .. blockId .. "_" .. tostring(index), Color3.fromRGB(52, 64, 78), scale, spawnCF, false)
	else
		rigHandle = MafiaVisualBuilder.BuildCustomerRig("UrbanCitizen_" .. blockId .. "_" .. tostring(index), index, scale, spawnCF)
	end

	if personality == "PhoneStroll" then
		MafiaVisualBuilder.AttachCitizenPhone(rigHandle)
	end

	local m = rigHandle.Model
	local root = rigHandle.Root
	local head = rigHandle.Head
	local footOffset = math.clamp(root.Position.Y - (rigHandle.LeftFoot.Position.Y - rigHandle.LeftFoot.Size.Y * 0.5), 2.5, 3.6)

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

	local bb = Instance.new("BillboardGui")
	bb.Name = "CitizenChat"
	bb.Size = UDim2.fromOffset(196, 32)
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
	local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 5); c.Parent = lbl
	local st = Instance.new("UIStroke"); st.Color = C_CALM_STROKE; st.Thickness = 1.3; st.Parent = lbl

	m.Parent = parent

	local baseSpeed = if personality == "BriskCommuter"
		then rng:NextNumber(9.2, 11.0)
		elseif personality == "CasualPockets" then rng:NextNumber(6.4, 7.8)
		elseif personality == "PhoneStroll" then rng:NextNumber(5.9, 7.3)
		else rng:NextNumber(7.4, 9.0)

	return {
		BlockId = blockId,
		HomeCenter = homeCenter,
		Model = m,
		RootPart = root,
		Head = head,
		FootOffset = footOffset,
		ChatGui = bb,
		ChatLabel = lbl,
		ChatStroke = st,
		Waypoints = waypoints,
		TargetIndex = nextIdx,
		CurrentPos = startPos,
		FacingYaw = 0,
		BaseWalkSpeed = baseSpeed,
		CurrentSpeed = 0,
		WalkPhase = rng:NextNumber(0, math.pi * 2),
		WalkPersonality = personality,
		TurnBank = 0,
		WillPauseNext = rng:NextNumber(0, 1) < 0.32,
		PauseTimer = rng:NextNumber(0, 1.6),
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

local function updateCitizenPose(
	c: UrbanCitizen,
	mode: "Walk" | "Idle" | "Panic" | "Nervous",
	now: number,
	dt: number,
	camPos: Vector3
): ()
	local spdFrac = if mode == "Walk"
		then math.clamp(c.CurrentSpeed / math.max(c.BaseWalkSpeed, 1), 0, 1.15)
		else 0
	local bob = NPCAnimationEngine.StepCitizen(
		c.Model,
		mode,
		c.WalkPhase,
		c.PanicStartAt,
		c.WeaveSeed,
		now,
		dt,
		camPos,
		frameCounter,
		c.WalkPersonality,
		c.TurnBank,
		spdFrac
	)
	c.RootPart.CFrame = CFrame.new(c.CurrentPos.X, SIDEWALK_Y + c.FootOffset + bob, c.CurrentPos.Z)
		* CFrame.Angles(0, c.FacingYaw, 0)
end

local function triggerUrbanPanicNear(threatPos: Vector3): ()
	local now = os.clock()
	local panickedAny = false
	local closestDist = 9999

	for _, c in ipairs(citizens) do
		local d = (Vector3.new(c.CurrentPos.X - threatPos.X, 0, c.CurrentPos.Z - threatPos.Z)).Magnitude
		if d <= PANIC_TRIGGER_RADIUS then
			local newlyScared = c.PanicUntil <= now
			if newlyScared then
				c.PanicStartAt = now
			end
			c.ThreatPos = threatPos
			local dur = globalRng:NextNumber(7.5, 10.5)
			c.PanicUntil = math.max(c.PanicUntil, now + dur)
			c.NervousUntil = c.PanicUntil + globalRng:NextNumber(3.0, 4.2)
			c.PauseTimer = 0
			c.Model:SetAttribute("IsPanicking", true)
			c.Model:SetAttribute("PanicState", "Panic")

			if newlyScared or c.ChatTimer <= 0.4 then
				c.ChatLabel.Text = PANIC_CHAT_LINES[globalRng:NextInteger(1, #PANIC_CHAT_LINES)]
				c.ChatLabel.TextColor3 = C_PANIC_TEXT
				c.ChatStroke.Color = C_PANIC_STROKE
				c.ChatGui.Enabled = true
				c.ChatTimer = globalRng:NextNumber(3.2, 4.8)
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

local function getBlockWalkRoutes(spec: TurfConfig.TurfBlockSpec): { { Vector3 } }
	local uv = TurfConfig.UVToWorld
	local w = spec.Wedge
	if spec.Ring == "Outpost" then
		local p2 = spec.PatrolPoints[2]
		local p3 = spec.PatrolPoints[3]
		local p4 = spec.PatrolPoints[4]
		local p5 = spec.PatrolPoints[5]
		if p2 and p3 and p4 and p5 then
			local midFront = (p2 + p3) * 0.5
			local midBack = (p4 + p5) * 0.5
			local flatDir = Vector3.new(midFront.X - midBack.X, 0, midFront.Z - midBack.Z)
			local f = if flatDir.Magnitude > 0.01 then flatDir.Unit else Vector3.new(0, 0, 1)
			local r = Vector3.new(-f.Z, 0, f.X)
			local sitePos = Vector3.new(midBack.X, SIDEWALK_Y, midBack.Z) - f * 1
			local courtyardLoop = {
				sitePos + f * 18 - r * 6,
				sitePos + f * 18 + r * 6,
				sitePos + f * 34 + r * 6,
				sitePos + f * 34 - r * 6,
			}
			local courtyardLoopRev = {
				courtyardLoop[4],
				courtyardLoop[3],
				courtyardLoop[2],
				courtyardLoop[1],
			}
			return { courtyardLoop, courtyardLoopRev }
		end
		local px, pz = spec.PlazaPos.X, spec.PlazaPos.Z
		return {
			{
				Vector3.new(px - 6, SIDEWALK_Y, pz - 6),
				Vector3.new(px + 6, SIDEWALK_Y, pz - 6),
				Vector3.new(px + 6, SIDEWALK_Y, pz + 6),
				Vector3.new(px - 6, SIDEWALK_Y, pz + 6),
			},
		}
	elseif spec.Ring == "Corner" then
		local px, pz = spec.PlazaPos.X, spec.PlazaPos.Z
		if string.find(spec.Id, "Apex", 1, true) ~= nil then
			-- Apex blocks have infill crates/planters at ±32 on the X sides; step cleanly around them onto X = ±38
			local r, rx, ch = 34, 38, 20
			local plazaLoop = {
				Vector3.new(px - rx, SIDEWALK_Y, pz - ch),
				Vector3.new(px - r, SIDEWALK_Y, pz - r),
				Vector3.new(px + r, SIDEWALK_Y, pz - r),
				Vector3.new(px + rx, SIDEWALK_Y, pz - ch),
				Vector3.new(px + rx, SIDEWALK_Y, pz + ch),
				Vector3.new(px + r, SIDEWALK_Y, pz + r),
				Vector3.new(px - r, SIDEWALK_Y, pz + r),
				Vector3.new(px - rx, SIDEWALK_Y, pz + ch),
			}
			local alleyLoop = {
				Vector3.new(px - 86, SIDEWALK_Y, pz),
				Vector3.new(px - rx, SIDEWALK_Y, pz),
				Vector3.new(px - rx, SIDEWALK_Y, pz - ch),
				Vector3.new(px - r, SIDEWALK_Y, pz - r),
				Vector3.new(px, SIDEWALK_Y, pz - r),
				Vector3.new(px, SIDEWALK_Y, pz - 86),
				Vector3.new(px, SIDEWALK_Y, pz - r),
				Vector3.new(px + r, SIDEWALK_Y, pz - r),
				Vector3.new(px + rx, SIDEWALK_Y, pz - ch),
				Vector3.new(px + rx, SIDEWALK_Y, pz),
				Vector3.new(px + 86, SIDEWALK_Y, pz),
				Vector3.new(px + rx, SIDEWALK_Y, pz),
				Vector3.new(px + rx, SIDEWALK_Y, pz + ch),
				Vector3.new(px + r, SIDEWALK_Y, pz + r),
				Vector3.new(px, SIDEWALK_Y, pz + r),
				Vector3.new(px, SIDEWALK_Y, pz + 86),
				Vector3.new(px, SIDEWALK_Y, pz + r),
				Vector3.new(px - r, SIDEWALK_Y, pz + r),
				Vector3.new(px - rx, SIDEWALK_Y, pz + ch),
				Vector3.new(px - rx, SIDEWALK_Y, pz),
			}
			return { plazaLoop, alleyLoop }
		end
		local plazaLoop = {
			Vector3.new(px - 35, SIDEWALK_Y, pz - 35),
			Vector3.new(px + 35, SIDEWALK_Y, pz - 35),
			Vector3.new(px + 35, SIDEWALK_Y, pz + 35),
			Vector3.new(px - 35, SIDEWALK_Y, pz + 35),
		}
		local alleyLoop = {
			Vector3.new(px - 86, SIDEWALK_Y, pz),
			Vector3.new(px - 35, SIDEWALK_Y, pz),
			Vector3.new(px - 35, SIDEWALK_Y, pz - 35),
			Vector3.new(px, SIDEWALK_Y, pz - 35),
			Vector3.new(px, SIDEWALK_Y, pz - 86),
			Vector3.new(px, SIDEWALK_Y, pz - 35),
			Vector3.new(px + 35, SIDEWALK_Y, pz - 35),
			Vector3.new(px + 35, SIDEWALK_Y, pz),
			Vector3.new(px + 86, SIDEWALK_Y, pz),
			Vector3.new(px + 35, SIDEWALK_Y, pz),
			Vector3.new(px + 35, SIDEWALK_Y, pz + 35),
			Vector3.new(px, SIDEWALK_Y, pz + 35),
			Vector3.new(px, SIDEWALK_Y, pz + 86),
			Vector3.new(px, SIDEWALK_Y, pz + 35),
			Vector3.new(px - 35, SIDEWALK_Y, pz + 35),
			Vector3.new(px - 35, SIDEWALK_Y, pz),
		}
		return { plazaLoop, alleyLoop }
	elseif spec.Ring == "Inner" then
		if w == "WSW" then
			local loopA = {
				uv(w, 186, 274, SIDEWALK_Y),
				uv(w, 244, 274, SIDEWALK_Y),
				uv(w, 244, 332, SIDEWALK_Y),
				uv(w, 186, 332, SIDEWALK_Y),
			}
			local loopB = {
				uv(w, 182, 272, SIDEWALK_Y),
				uv(w, 252, 272, SIDEWALK_Y),
				uv(w, 252, 338, SIDEWALK_Y),
				uv(w, 182, 338, SIDEWALK_Y),
			}
			return { loopA, loopB }
		else
			local plazaLoop = {
				uv(w, 122, 254, SIDEWALK_Y),
				uv(w, 194, 254, SIDEWALK_Y),
				uv(w, 194, 312, SIDEWALK_Y),
				uv(w, 122, 312, SIDEWALK_Y),
			}
			local alleyLoop = {
				uv(w, 95, 224, SIDEWALK_Y),
				uv(w, 95, 348, SIDEWALK_Y),
				uv(w, 192, 348, SIDEWALK_Y),
				uv(w, 192, 254, SIDEWALK_Y),
				uv(w, 104, 254, SIDEWALK_Y),
				uv(w, 104, 224, SIDEWALK_Y),
			}
			return { plazaLoop, alleyLoop }
		end
	else
		local outerPlazaLoop = {
			uv(w, 180, 392, SIDEWALK_Y),
			uv(w, 254, 392, SIDEWALK_Y),
			uv(w, 254, 448, SIDEWALK_Y),
			uv(w, 180, 448, SIDEWALK_Y),
		}
		local streetLoop = {
			uv(w, 98, 360, SIDEWALK_Y),
			uv(w, 268, 360, SIDEWALK_Y),
			uv(w, 268, 482, SIDEWALK_Y),
			uv(w, 98, 482, SIDEWALK_Y),
		}
		return { outerPlazaLoop, streetLoop }
	end
end

function UrbanNPCController.Update(state: { [string]: any }): ()
	local turf = state.Turf
	if typeof(turf) == "table" and typeof(turf.Blocks) == "table" then
		for blockId, info in pairs(turf.Blocks) do
			if typeof(info) == "table" then
				blockStatesCache[blockId] = {
					Owner = tostring(info.Owner or ""),
					Status = tostring(info.Status or "Controlled"),
					UnderAttack = info.UnderAttack == true,
					OwnerName = tostring(info.OwnerName or ""),
				}
			end
		end
	end
end

function UrbanNPCController.Start(): ()
	if steppedConn then
		return
	end

	if not threatWired then
		threatWired = true
		AudioController.OnCombatThreat(function(worldPos: Vector3, _kind: string)
			triggerUrbanPanicNear(worldPos)
		end)
	end

	local existing = Workspace:FindFirstChild("UrbanDistrictCitizens")
	if existing then existing:Destroy() end

	local folder = Instance.new("Folder")
	folder.Name = "UrbanDistrictCitizens"
	folder.Parent = Workspace
	npcFolder = folder

	local rng = Random.new(20261123)
	table.clear(citizens)

	local initNow = os.clock()
	local globalIdx = 0
	for _, blockId in ipairs(TurfConfig.BlockOrder) do
		local spec = TurfConfig.Blocks[blockId]
		if spec then
			local routes = getBlockWalkRoutes(spec)
			local citizenCount = if spec.IsMiniOutpost then 2 else 3
			for localSlot = 1, citizenCount do
				globalIdx += 1
				local baseRoute = routes[((localSlot - 1) % #routes) + 1]
				-- Reverse direction for citizens sharing a loop so pedestrians stroll both ways naturally
				local route: { Vector3 }
				if localSlot > #routes then
					route = {}
					for idx = #baseRoute, 1, -1 do
						table.insert(route, baseRoute[idx])
					end
				else
					route = baseRoute
				end
				local startIdx = ((localSlot - 1) % #route) + 1
				local c = buildCitizen(folder, blockId, spec.PlazaPos, globalIdx, rng, route, startIdx)
				updateCitizenPose(c, "Idle", initNow, 0.016, Vector3.zero)
				table.insert(citizens, c)
			end
		end
	end

	steppedConn = RunService.Stepped:Connect(function(_time: number, dt: number)
		local clampedDt = math.min(dt, 0.05)
		local now = os.clock()
		frameCounter += 1
		local cam = Workspace.CurrentCamera
		local camPos = if cam then cam.CFrame.Position else Vector3.zero

		for _, c in ipairs(citizens) do
			if c.ChatTimer > 0 then
				c.ChatTimer -= clampedDt
				if c.ChatTimer <= 0 then
					c.ChatGui.Enabled = false
				end
			end

			local bState = blockStatesCache[c.BlockId]
			local isConflict = bState ~= nil and (bState.Status == "Contested" or bState.UnderAttack)
			local isPlayerOwned = bState ~= nil and not TurfConfig.IsMafiaFaction(bState.Owner) and bState.Owner ~= ""

			-- If their block enters an active turf conflict, automatically flee from the plaza!
			if isConflict and now >= c.PanicUntil then
				c.PanicStartAt = now
				c.ThreatPos = c.HomeCenter
				c.PanicUntil = now + 4.0
				c.NervousUntil = now + 7.2
				c.Model:SetAttribute("IsPanicking", true)
				c.Model:SetAttribute("PanicState", "Panic")
			end

			local isPanicking = now < c.PanicUntil
			local isNervous = (not isPanicking) and (now < c.NervousUntil)

			if isPanicking then
				c.WasPanicking = true
				local away = Vector3.new(c.CurrentPos.X - c.ThreatPos.X, 0, c.CurrentPos.Z - c.ThreatPos.Z)
				local distFromThreat = away.Magnitude
				if distFromThreat >= PANIC_SAFE_DIST and not isConflict then
					c.PanicUntil = now
					c.NervousUntil = now + rng:NextNumber(2.8, 4.0)
					c.Model:SetAttribute("PanicState", "Nervous")
					c.ChatLabel.Text = NERVOUS_CHAT_LINES[rng:NextInteger(1, #NERVOUS_CHAT_LINES)]
					c.ChatLabel.TextColor3 = C_NERVOUS_TEXT
					c.ChatStroke.Color = C_NERVOUS_STROKE
					c.ChatGui.Enabled = true
					c.ChatTimer = 3.0
					updateCitizenPose(c, "Nervous", now, clampedDt, camPos)
					continue
				end

				local baseDir = if distFromThreat > 0.2 then (away / distFromThreat) else Vector3.new(math.cos(c.WeaveSeed), 0, math.sin(c.WeaveSeed))
				local perp = Vector3.new(-baseDir.Z, 0, baseDir.X)
				local fleeDir = (baseDir + perp * (math.sin(now * 2.2 + c.WeaveSeed) * 0.26)).Unit
				-- Brief crouch-flinch beat (0.28s) before bolting at full sprint speed!
				local panicElapsed = now - c.PanicStartAt
				local startleMult = if panicElapsed < 0.28 then 0.14 elseif panicElapsed < 0.56 then 0.62 else 1.0
				local fleeSpeed = math.clamp(c.BaseWalkSpeed * 2.1, 19.0, 23.8) * startleMult
				local nextPos = c.CurrentPos + fleeDir * (fleeSpeed * clampedDt)

				-- Keep within safe neighborhood leash radius (125 studs of their block) & dry land
				local fromHome = Vector3.new(nextPos.X - c.HomeCenter.X, 0, nextPos.Z - c.HomeCenter.Z)
				if fromHome.Magnitude > 118 then
					nextPos = c.HomeCenter + fromHome.Unit * 118
				end
				c.CurrentPos = Vector3.new(
					math.clamp(nextPos.X, -940, 940),
					SIDEWALK_Y,
					math.clamp(nextPos.Z, -940, 940)
				)

				local desiredYaw = math.atan2(-fleeDir.X, -fleeDir.Z)
				local diff = (desiredYaw - c.FacingYaw + math.pi) % (math.pi * 2) - math.pi
				c.FacingYaw += diff * math.min(1, clampedDt * 13)

				c.WalkPhase += clampedDt * (fleeSpeed * 0.78)
				updateCitizenPose(c, "Panic", now, clampedDt, camPos)
				continue
			elseif isNervous then
				if c.WasPanicking then
					c.WasPanicking = false
					c.Model:SetAttribute("PanicState", "Nervous")
					if c.ChatTimer <= 0.4 then
						c.ChatLabel.Text = NERVOUS_CHAT_LINES[rng:NextInteger(1, #NERVOUS_CHAT_LINES)]
						c.ChatLabel.TextColor3 = C_NERVOUS_TEXT
						c.ChatStroke.Color = C_NERVOUS_STROKE
						c.ChatGui.Enabled = true
						c.ChatTimer = 2.8
					end
				end
				updateCitizenPose(c, "Nervous", now, clampedDt, camPos)
				continue
			elseif c.Model:GetAttribute("IsPanicking") == true then
				c.WasPanicking = false
				c.CurrentSpeed = 0
				c.TurnBank = 0
				c.Model:SetAttribute("IsPanicking", false)
				c.Model:SetAttribute("PanicState", "Calm")
				c.TargetIndex = findNearestWaypointIdx(c.CurrentPos, c.Waypoints)
			end

			if c.PauseTimer > 0 then
				c.PauseTimer -= clampedDt
				c.CurrentSpeed = 0
				c.TurnBank *= math.max(0, 1 - clampedDt * 8)
				updateCitizenPose(c, "Idle", now, clampedDt, camPos)
				continue
			end

			local speed = c.BaseWalkSpeed
			local target = c.Waypoints[c.TargetIndex]
			local delta = Vector3.new(target.X - c.CurrentPos.X, 0, target.Z - c.CurrentPos.Z)
			local dist = delta.Magnitude
			local arriveThreshold = if c.WillPauseNext then 1.3 else 2.3

			if dist < arriveThreshold then
				local shouldPause = c.WillPauseNext
				c.TargetIndex = (c.TargetIndex % #c.Waypoints) + 1
				c.WillPauseNext = rng:NextNumber(0, 1) < 0.32
				if rng:NextNumber(0, 1) < 0.32 then
					local pool = if isPlayerOwned then LIBERATED_CHAT_LINES else MAFIA_CHAT_LINES
					c.ChatLabel.Text = pool[rng:NextInteger(1, #pool)]
					c.ChatLabel.TextColor3 = C_CALM_TEXT
					c.ChatStroke.Color = C_CALM_STROKE
					c.ChatGui.Enabled = true
					c.ChatTimer = 3.0
				end
				if shouldPause then
					c.PauseTimer = rng:NextNumber(1.4, 3.2)
					c.CurrentSpeed = 0
					c.TurnBank = 0
					updateCitizenPose(c, "Idle", now, clampedDt, camPos)
				else
					updateCitizenPose(c, "Walk", now, clampedDt, camPos)
				end
			else
				-- Smooth step-off acceleration & cushioned plant-step deceleration before stopping!
				local targetSpeed = speed
				if c.WillPauseNext and dist < 4.8 then
					targetSpeed = speed * math.clamp(dist / 4.8, 0.24, 1.0)
				end
				local accelRate = if targetSpeed < c.CurrentSpeed then 7.5 else 5.2
				c.CurrentSpeed += (targetSpeed - c.CurrentSpeed) * math.min(1, clampedDt * accelRate)

				local step = math.min(dist, math.max(0.2, c.CurrentSpeed) * clampedDt)
				local dir = delta / dist
				c.CurrentPos += dir * step

				local desiredYaw = math.atan2(-dir.X, -dir.Z)
				local diff = (desiredYaw - c.FacingYaw + math.pi) % (math.pi * 2) - math.pi
				local prevYaw = c.FacingYaw
				c.FacingYaw += diff * math.min(1, clampedDt * 7.5)
				local yawRate = ((c.FacingYaw - prevYaw + math.pi) % (math.pi * 2) - math.pi) / math.max(clampedDt, 0.001)

				-- Anticipatory look-ahead corner bank when gliding toward a non-pausing turn!
				local lookAheadBank = 0
				if not c.WillPauseNext and dist < 9.5 and #c.Waypoints >= 2 then
					local nextIdx = (c.TargetIndex % #c.Waypoints) + 1
					local nextWp = c.Waypoints[nextIdx]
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
				c.TurnBank += (rawBank - c.TurnBank) * math.min(1, clampedDt * 8)

				local phaseGain = if c.WalkPersonality == "BriskCommuter" then 0.96 else 1.02
				c.WalkPhase += clampedDt * (c.CurrentSpeed * phaseGain)
				updateCitizenPose(c, "Walk", now, clampedDt, camPos)
			end
		end
	end)
end

function UrbanNPCController.Stop(): ()
	if steppedConn then
		steppedConn:Disconnect()
		steppedConn = nil
	end
	if npcFolder then
		npcFolder:Destroy()
		npcFolder = nil
	end
	table.clear(citizens)
end

return UrbanNPCController
