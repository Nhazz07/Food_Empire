--!strict

-- BenchNPCController: Proximity-streamed ambient citizens sitting naturally on benches
-- across Central Park, City Boulevards & Urban Turf Blocks, having random back-and-forth
-- conversations and casual city gossip! Zero server Humanoids, ultra-lightweight client R15 rigs.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MafiaVisualBuilder = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("MafiaVisualBuilder")
)
local AudioController = require("./AudioController")

type BenchSpot = {
	Id: number,
	Seat: BasePart,
	Center: Vector3,
	Outward: Vector3,
	Right: Vector3,
	TopY: number,
	Width: number,
	Zone: "CentralPark" | "Boulevard" | "Turf",
	PairCount: number, -- 1 (solo) or 2 (chatting pair)
	Seed: number,
	Active: boolean,
	Sitters: { BenchSitter },
	ConvoIndex: number,
	ConvoLine: number,
	NextTalkAt: number,
	PanicUntil: number,
}

type BenchSitter = {
	Model: Model,
	Root: BasePart,
	Head: BasePart,
	SeatCF: CFrame,
	SlotSign: number, -- -1 (left), +1 (right), 0 (solo)
	IsPhone: boolean,
	Phase: number,
	ChatGui: BillboardGui,
	ChatLabel: TextLabel,
	ChatStroke: UIStroke,
	ChatHideAt: number,
	SpeakingUntil: number,
	Joints: { [string]: Motor6D },
}

local BenchNPCController = {}

local STREAM_IN_DIST = 185
local STREAM_OUT_DIST = 228
local MAX_ACTIVE_SITTERS = 14
local PANIC_RADIUS = 88

local C_BUBBLE_BG = Color3.fromRGB(14, 16, 22)
local C_BUBBLE_STROKE = Color3.fromRGB(78, 84, 98)
local C_SPEAK_STROKE = Color3.fromRGB(196, 162, 86)
local C_PANIC_STROKE = Color3.fromRGB(184, 44, 52)
local C_TEXT_CALM = Color3.fromRGB(234, 230, 220)
local C_TEXT_PANIC = Color3.fromRGB(252, 184, 178)

local PAIR_CONVERSATIONS: { { string } } = {
	{
		"Did you hear the Obsidian Samurai rolled into the South block?",
		"Yeah, I'm sticking to this side of the street today!",
		"Smart move—my cousin saw a whole shootout there last night.",
	},
	{
		"Honestly, that Grilled Island Fish down the street is unbeatable.",
		"Facts! I waited in line twenty minutes and I'd do it again.",
	},
	{
		"Heard Don Vinnie's Black Market drops crazy discounts after sundown.",
		"Keep your voice down! You never know who's listening out here.",
	},
	{
		"My feet are wrecked from walking all around Central Park.",
		"Same. Best bench in the whole neighborhood right here.",
	},
	{
		"Think the Food Emperor is hiring more kitchen chefs soon?",
		"I'd rather flip burgers than fight Ninja Mafia for territory, man.",
	},
	{
		"Somebody actually took down a Turf Boss earlier—gold went flying everywhere!",
		"No way! Wish I was close enough to grab a bar or two.",
	},
	{
		"You smell that? Somebody's searing Sizzling Steak nearby.",
		"Stop talking about steak, I haven't even had lunch yet!",
	},
	{
		"Wait till the Night Market lights turn on—everything gets wild.",
		"That's why I grab my food early and head home before midnight.",
	},
	{
		"Saw a guy sprint right past here with a katana five minutes ago.",
		"Just a normal Tuesday in Food Empire, honestly.",
	},
	{
		"Do you prefer Sushi Palace or the Harbor Bistro?",
		"Harbor Bistro all day—their King Crab Platter is legendary.",
	},
	{
		"Ever tried the Lucky Spin Wheel over at Central Plaza?",
		"Once! Won a stack of gold and immediately spent it on snacks.",
	},
	{
		"The weather feels super calm right now, doesn't it?",
		"Enjoy it while it lasts—noir rainstorms roll in out of nowhere.",
	},
	{
		"I swear the VIP Food Critic is impossible to please sometimes.",
		"Hey, if you nail their order, the tip pays your whole rent!",
	},
	{
		"Which syndicate controls this block right now?",
		"Hard to keep track—changes hands every ten minutes around here.",
	},
	{
		"That new restaurant expansion looks straight out of a movie.",
		"Right? Marble arches, glowing awnings, the whole five-star vibe.",
	},
	{
		"Should we grab Tropical Smoothies after this?",
		"100%. Lead the way whenever you're ready.",
	},
}

local SOLO_LINES: { string } = {
	"Nice quiet spot to take a breather...",
	"Man, I could really go for some Grilled Island Fish right now.",
	"Wonder who's gonna claim the next turf block...",
	"Just checking the city feed—looks busy downtown.",
	"Always watch your corners when walking past Mafia turf.",
	"Best people-watching bench on the entire island.",
	"Should I order delivery or walk over to the bistro?",
	"Hope the Night Market opens soon, I need supplies.",
	"Crazy how fast restaurants expand around here.",
	"Nothing beats a cool breeze and street food.",
	"Heard a boss bounty just popped up across town.",
	"Finally sitting down after running errands all day.",
	"That fountain over in Central Park looks way cleaner today.",
	"Gotta save up enough gold for a Crab Feast tonight.",
}

local PANIC_LINES: { string } = {
	"WHOA—GET DOWN! SHOTS FIRED!",
	"STAY LOW! MAFIA SHOOTOUT!",
	"NOT AGAIN—KEEP YOUR HEAD DOWN!",
	"TAKE COVER BEHIND THE BENCH!",
}

local spots: { BenchSpot } = {}
local knownSeats: { [BasePart]: boolean } = {}
local chosenPositions: { Vector3 } = {}
local centralPickedCount = 0
local spotIdCounter = 0
local benchFolder: Folder? = nil
local steppedConn: RBXScriptConnection? = nil
local descAddedConn: RBXScriptConnection? = nil
local threatWired = false
local globalRng = Random.new(20261207)
local activeSitterCount = 0
local lastStreamScan = 0

local function findJoint(model: Model, partName: string, jointName: string): Motor6D?
	local part = model:FindFirstChild(partName)
	if not part then
		return nil
	end
	local j = part:FindFirstChild(jointName)
	if j and j:IsA("Motor6D") then
		return j
	end
	return nil
end

local function collectJoints(model: Model): { [string]: Motor6D }
	local j: { [string]: Motor6D } = {}
	local mapList = {
		{ "UpperTorso", "Waist" },
		{ "Head", "Neck" },
		{ "LeftUpperLeg", "LeftHip" },
		{ "RightUpperLeg", "RightHip" },
		{ "LeftLowerLeg", "LeftKnee" },
		{ "RightLowerLeg", "RightKnee" },
		{ "LeftFoot", "LeftAnkle" },
		{ "RightFoot", "RightAnkle" },
		{ "LeftUpperArm", "LeftShoulder" },
		{ "RightUpperArm", "RightShoulder" },
		{ "LeftLowerArm", "LeftElbow" },
		{ "RightLowerArm", "RightElbow" },
	}
	for _, pair in ipairs(mapList) do
		local m = findJoint(model, pair[1], pair[2])
		if m then
			j[pair[2]] = m
		end
	end
	return j
end

local function computeBenchOutward(seat: BasePart): Vector3
	local parent = seat.Parent
	local backLocalZ: number? = nil
	if parent then
		local bestDist = 5.5
		for _, sib in ipairs(parent:GetChildren()) do
			if sib:IsA("BasePart") and sib ~= seat and string.find(string.lower(sib.Name), "back", 1, true) then
				local rel = seat.CFrame:PointToObjectSpace(sib.Position)
				local d = rel.Magnitude
				if d < bestDist then
					bestDist = d
					backLocalZ = rel.Z
				end
			end
		end
	end
	local rawOut: Vector3
	if backLocalZ ~= nil then
		-- Face AWAY from the backrest!
		rawOut = if backLocalZ > 0 then seat.CFrame.LookVector else -seat.CFrame.LookVector
	else
		rawOut = seat.CFrame.LookVector
	end
	local flat = Vector3.new(rawOut.X, 0, rawOut.Z)
	if flat.Magnitude < 0.01 then
		return Vector3.new(0, 0, 1)
	end
	return flat.Unit
end

local function isFarEnough(pos: Vector3, minDist: number): boolean
	local minSq = minDist * minDist
	for _, p in ipairs(chosenPositions) do
		local dx = pos.X - p.X
		local dz = pos.Z - p.Z
		if (dx * dx + dz * dz) < minSq then
			return false
		end
	end
	return true
end

local function tryRegisterBenchSeat(inst: Instance): ()
	if not inst:IsA("BasePart") or knownSeats[inst] then
		return
	end
	local nm = string.lower(inst.Name)
	local pNm = if inst.Parent then string.lower(inst.Parent.Name) else ""
	local isBenchSeat = string.find(nm, "benchseat", 1, true) ~= nil
		or (nm == "seat" and string.find(pNm, "bench", 1, true) ~= nil)
	if not isBenchSeat or inst.Size.X < 4.2 then
		return
	end
	knownSeats[inst] = true

	local full = inst:GetFullName()
	local zone: "CentralPark" | "Boulevard" | "Turf"
	local minSpacing: number
	local pairCount: number

	if string.find(full, "CentralDistrict", 1, true) then
		-- Keep Central Park spacious: at most 2 opposite fountain benches occupied!
		if centralPickedCount >= 2 then
			return
		end
		zone = "CentralPark"
		minSpacing = 20
		if not isFarEnough(inst.Position, minSpacing) then
			return
		end
		centralPickedCount += 1
		pairCount = if centralPickedCount == 1 then 2 else 1
	elseif string.find(full, "BoulevardProps", 1, true) then
		zone = "Boulevard"
		minSpacing = 54
		if not isFarEnough(inst.Position, minSpacing) then
			return
		end
		pairCount = if (spotIdCounter % 2 == 0) then 2 else 1
	else
		zone = "Turf"
		minSpacing = 62
		if not isFarEnough(inst.Position, minSpacing) then
			return
		end
		pairCount = if (spotIdCounter % 3 == 0) then 1 else 2
	end

	local outward = computeBenchOutward(inst)
	local rightVec = Vector3.new(inst.CFrame.RightVector.X, 0, inst.CFrame.RightVector.Z)
	if rightVec.Magnitude < 0.01 then
		rightVec = outward:Cross(Vector3.yAxis)
	end
	rightVec = rightVec.Unit
	spotIdCounter += 1
	table.insert(chosenPositions, inst.Position)
	table.insert(spots, {
		Id = spotIdCounter,
		Seat = inst,
		Center = inst.Position,
		Outward = outward,
		Right = rightVec,
		TopY = inst.Position.Y + inst.Size.Y * 0.5,
		Width = inst.Size.X,
		Zone = zone,
		PairCount = pairCount,
		Seed = spotIdCounter * 17 + math.floor(math.abs(inst.Position.X + inst.Position.Z)),
		Active = false,
		Sitters = {},
		ConvoIndex = ((spotIdCounter - 1) % #PAIR_CONVERSATIONS) + 1,
		ConvoLine = 1,
		NextTalkAt = 0,
		PanicUntil = 0,
	})
end

local function discoverBenchSpots(): ()
	local map = Workspace:FindFirstChild("FoodEmpireMap") or Workspace:WaitForChild("FoodEmpireMap", 15)
	if not map then
		return
	end
	for _, inst in ipairs(map:GetDescendants()) do
		tryRegisterBenchSeat(inst)
	end
	if not descAddedConn then
		-- StreamingEnabled-native: wait 0.25s so sibling Backrest parts replicate before computing outward facing!
		descAddedConn = map.DescendantAdded:Connect(function(desc: Instance)
			if desc:IsA("BasePart") then
				task.delay(0.25, function()
					if desc.Parent then
						tryRegisterBenchSeat(desc)
					end
				end)
			end
		end)
	end
end

local function spawnSitter(spot: BenchSpot, slotSign: number, seedOffset: number): BenchSitter?
	if not benchFolder or not benchFolder.Parent then
		return nil
	end
	local rng = Random.new(spot.Seed + seedOffset * 97)
	local scale = rng:NextNumber(0.95, 1.03)
	local isChef = (seedOffset == 2 and (spot.Id % 4 == 0))
	local isPhone = (slotSign == 0) and (spot.Id % 2 == 0)

	local lateralOffset = if slotSign == 0 then 0 else slotSign * math.min(1.85, spot.Width * 0.27)
	local hipPos = Vector3.new(spot.Center.X, spot.TopY + 1.18 * scale, spot.Center.Z)
		+ spot.Right * lateralOffset
		+ spot.Outward * 0.16
	-- Turn bench partners slightly toward each other (~12 deg) with clean shoulder room!
	local yawTurn = if slotSign == 0 then 0 else math.rad(-slotSign * 12)
	local baseCF = CFrame.lookAt(hipPos, hipPos + spot.Outward) * CFrame.Angles(0, yawTurn, 0)

	local rigName = string.format("BenchLocal_%d_%d", spot.Id, seedOffset)
	local rigHandle: MafiaVisualBuilder.RigHandle
	if isChef then
		rigHandle = MafiaVisualBuilder.BuildChefRig(rigName, Color3.fromRGB(52, 62, 82), scale, baseCF, false)
	else
		rigHandle = MafiaVisualBuilder.BuildCustomerRig(rigName, spot.Seed + seedOffset * 13, scale, baseCF)
	end
	if isPhone then
		MafiaVisualBuilder.AttachCitizenPhone(rigHandle)
	end

	local m = rigHandle.Model
	local root = rigHandle.Root
	local head = rigHandle.Head
	root.Anchored = true
	root.CFrame = baseCF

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

	local bb = Instance.new("BillboardGui")
	bb.Name = "BenchChat"
	bb.Size = UDim2.fromOffset(214, 38)
	bb.StudsOffset = Vector3.new(0, 2.35, 0)
	bb.MaxDistance = 64
	bb.AlwaysOnTop = false
	bb.Enabled = false
	bb.Parent = head

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = C_BUBBLE_BG
	lbl.BackgroundTransparency = 0.08
	lbl.Font = Enum.Font.GothamMedium
	lbl.Text = ""
	lbl.TextColor3 = C_TEXT_CALM
	lbl.TextSize = 11
	lbl.TextWrapped = true
	lbl.Parent = bb

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 7)
	pad.PaddingRight = UDim.new(0, 7)
	pad.PaddingTop = UDim.new(0, 3)
	pad.PaddingBottom = UDim.new(0, 3)
	pad.Parent = lbl

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = lbl

	local stroke = Instance.new("UIStroke")
	stroke.Color = C_BUBBLE_STROKE
	stroke.Thickness = 1.25
	stroke.Parent = lbl

	m.Parent = benchFolder
	activeSitterCount += 1

	return {
		Model = m,
		Root = root,
		Head = head,
		SeatCF = baseCF,
		SlotSign = slotSign,
		IsPhone = isPhone,
		Phase = rng:NextNumber(0, math.pi * 2),
		ChatGui = bb,
		ChatLabel = lbl,
		ChatStroke = stroke,
		ChatHideAt = 0,
		SpeakingUntil = 0,
		Joints = collectJoints(m),
	}
end

local function activateSpot(spot: BenchSpot, now: number): ()
	if spot.Active then
		return
	end
	if activeSitterCount + spot.PairCount > MAX_ACTIVE_SITTERS then
		return
	end
	spot.Active = true
	table.clear(spot.Sitters)
	if spot.PairCount >= 2 then
		local leftS = spawnSitter(spot, -1, 1)
		local rightS = spawnSitter(spot, 1, 2)
		if leftS then table.insert(spot.Sitters, leftS) end
		if rightS then table.insert(spot.Sitters, rightS) end
	else
		local solo = spawnSitter(spot, 0, 1)
		if solo then table.insert(spot.Sitters, solo) end
	end
	spot.ConvoIndex = globalRng:NextInteger(1, #PAIR_CONVERSATIONS)
	spot.ConvoLine = 1
	spot.NextTalkAt = now + globalRng:NextNumber(1.2, 4.5)
end

local function deactivateSpot(spot: BenchSpot): ()
	if not spot.Active then
		return
	end
	spot.Active = false
	for _, s in ipairs(spot.Sitters) do
		if s.Model.Parent then
			s.Model:Destroy()
		end
		activeSitterCount = math.max(0, activeSitterCount - 1)
	end
	table.clear(spot.Sitters)
end

local function poseSeatedSitter(s: BenchSitter, now: number, isPanicking: boolean, partnerSpeaking: boolean): ()
	local j = s.Joints
	local breath = math.sin(now * 1.85 + s.Phase) * 1.4
	local isSpeaking = now < s.SpeakingUntil

	-- Grounded seated legs (thighs forward horizontally, shins resting down over the front of the bench)
	local lHip = j.LeftHip
	local rHip = j.RightHip
	local lKnee = j.LeftKnee
	local rKnee = j.RightKnee
	local lAnkle = j.LeftAnkle
	local rAnkle = j.RightAnkle

	if lHip then lHip.Transform = CFrame.Angles(math.rad(86), math.rad(4), math.rad(-5)) end
	if rHip then rHip.Transform = CFrame.Angles(math.rad(86), math.rad(-4), math.rad(5)) end
	if lKnee then lKnee.Transform = CFrame.Angles(math.rad(-84), 0, 0) end
	if rKnee then rKnee.Transform = CFrame.Angles(math.rad(-84), 0, 0) end
	if lAnkle then lAnkle.Transform = CFrame.Angles(math.rad(6), 0, 0) end
	if rAnkle then rAnkle.Transform = CFrame.Angles(math.rad(6), 0, 0) end

	local waist = j.Waist
	local neck = j.Neck
	local lSh = j.LeftShoulder
	local rSh = j.RightShoulder
	local lEl = j.LeftElbow
	local rEl = j.RightElbow

	if isPanicking then
		-- Duck forward & shield head during nearby gunfire!
		local tremble = math.sin(now * 22 + s.Phase) * 2.5
		if waist then waist.Transform = CFrame.Angles(math.rad(-26), math.rad(tremble), 0) end
		if neck then neck.Transform = CFrame.Angles(math.rad(-22), math.rad(tremble * 1.8), 0) end
		if lSh then lSh.Transform = CFrame.Angles(math.rad(132), math.rad(16), math.rad(-18)) end
		if rSh then rSh.Transform = CFrame.Angles(math.rad(132), math.rad(-16), math.rad(18)) end
		if lEl then lEl.Transform = CFrame.Angles(math.rad(92), 0, 0) end
		if rEl then rEl.Transform = CFrame.Angles(math.rad(92), 0, 0) end
		return
	end

	-- Relaxed torso + conversational turn toward bench partner
	local partnerYawDeg = if s.SlotSign ~= 0
		then (-s.SlotSign * (if isSpeaking then 18 elseif partnerSpeaking then 20 else 9))
		else math.sin(now * 0.55 + s.Phase) * 8
	local talkNod = if isSpeaking then math.sin(now * 7.2 + s.Phase) * 4.5 elseif partnerSpeaking then math.sin(now * 2.4 + s.Phase) * 3.0 else 0
	local torsoPitch = -5 + breath * 0.6 + (if isSpeaking then 3.5 else 0)

	if waist then
		waist.Transform = CFrame.Angles(math.rad(torsoPitch), math.rad(partnerYawDeg * 0.45), 0)
	end
	if neck then
		local phoneDip = if s.IsPhone and not isSpeaking then -18 else 0
		neck.Transform = CFrame.Angles(math.rad(talkNod + phoneDip), math.rad(partnerYawDeg * 0.85), 0)
	end

	-- Arms: casual lap rest, occasional expressive hand gesture while talking, or checking phone
	local gesture = if isSpeaking then math.sin(now * 5.8 + s.Phase) * 14 else 0
	if lSh then
		local lPitch = if isSpeaking and s.SlotSign <= 0 then (38 + gesture) else 22
		lSh.Transform = CFrame.Angles(math.rad(lPitch), math.rad(8), math.rad(-8))
	end
	if lEl then
		lEl.Transform = CFrame.Angles(math.rad(if isSpeaking and s.SlotSign <= 0 then 62 else 46), 0, 0)
	end
	if rSh then
		local rPitch = if s.IsPhone then 46 elseif isSpeaking and s.SlotSign >= 0 then (38 - gesture) else 22
		rSh.Transform = CFrame.Angles(math.rad(rPitch), math.rad(-10), math.rad(8))
	end
	if rEl then
		rEl.Transform = CFrame.Angles(math.rad(if s.IsPhone then 72 elseif isSpeaking and s.SlotSign >= 0 then 62 else 46), 0, 0)
	end
end

local function stepSpotConversation(spot: BenchSpot, now: number): ()
	if #spot.Sitters == 0 then
		return
	end
	if now < spot.PanicUntil then
		return
	end
	if now < spot.NextTalkAt then
		return
	end

	if #spot.Sitters >= 2 then
		local convo = PAIR_CONVERSATIONS[spot.ConvoIndex] or PAIR_CONVERSATIONS[1]
		local lineText = convo[spot.ConvoLine]
		local speakerIdx = ((spot.ConvoLine - 1) % 2) + 1
		local speaker = spot.Sitters[speakerIdx]
		local listener = spot.Sitters[3 - speakerIdx]
		if speaker and lineText then
			if listener then
				listener.ChatGui.Enabled = false
			end
			speaker.ChatLabel.Text = lineText
			speaker.ChatLabel.TextColor3 = C_TEXT_CALM
			speaker.ChatStroke.Color = C_SPEAK_STROKE
			speaker.ChatGui.Enabled = true
			speaker.ChatHideAt = now + 3.6
			speaker.SpeakingUntil = now + 3.4
		end
		spot.ConvoLine += 1
		if spot.ConvoLine > #convo then
			spot.ConvoIndex = globalRng:NextInteger(1, #PAIR_CONVERSATIONS)
			spot.ConvoLine = 1
			spot.NextTalkAt = now + globalRng:NextNumber(6.5, 11.5)
		else
			spot.NextTalkAt = now + 4.1
		end
	else
		local solo = spot.Sitters[1]
		if solo then
			solo.ChatLabel.Text = SOLO_LINES[globalRng:NextInteger(1, #SOLO_LINES)]
			solo.ChatLabel.TextColor3 = C_TEXT_CALM
			solo.ChatStroke.Color = C_SPEAK_STROKE
			solo.ChatGui.Enabled = true
			solo.ChatHideAt = now + 3.6
			solo.SpeakingUntil = now + 3.2
		end
		spot.NextTalkAt = now + globalRng:NextNumber(8.0, 14.0)
	end
end

local function triggerPanicNear(threatPos: Vector3): ()
	local now = os.clock()
	for _, spot in ipairs(spots) do
		if not spot.Active then
			continue
		end
		local dx = spot.Center.X - threatPos.X
		local dz = spot.Center.Z - threatPos.Z
		if (dx * dx + dz * dz) <= (PANIC_RADIUS * PANIC_RADIUS) then
			spot.PanicUntil = math.max(spot.PanicUntil, now + 6.5)
			local first = spot.Sitters[1]
			if first then
				first.ChatLabel.Text = PANIC_LINES[globalRng:NextInteger(1, #PANIC_LINES)]
				first.ChatLabel.TextColor3 = C_TEXT_PANIC
				first.ChatStroke.Color = C_PANIC_STROKE
				first.ChatGui.Enabled = true
				first.ChatHideAt = now + 3.8
			end
		end
	end
end

function BenchNPCController.Start(): ()
	if steppedConn then
		return
	end

	if not threatWired then
		threatWired = true
		AudioController.OnCombatThreat(function(worldPos: Vector3, _kind: string)
			triggerPanicNear(worldPos)
		end)
	end

	local existing = Workspace:FindFirstChild("CityBenchCitizens")
	if existing then
		existing:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = "CityBenchCitizens"
	f.Parent = Workspace
	benchFolder = f
	activeSitterCount = 0

	discoverBenchSpots()

	steppedConn = RunService.Stepped:Connect(function()
		local now = os.clock()
		local cam = Workspace.CurrentCamera
		local camPos = if cam then cam.CFrame.Position else Vector3.zero

		-- 1. Stream benches in/out smoothly every 0.65s based on camera proximity!
		if (now - lastStreamScan) >= 0.65 then
			lastStreamScan = now
			local inSq = STREAM_IN_DIST * STREAM_IN_DIST
			local outSq = STREAM_OUT_DIST * STREAM_OUT_DIST

			-- First deactivate benches that went far away so slots open up cleanly
			for _, spot in ipairs(spots) do
				if spot.Active then
					local dx = spot.Center.X - camPos.X
					local dz = spot.Center.Z - camPos.Z
					if (dx * dx + dz * dz) > outSq or not spot.Seat.Parent then
						deactivateSpot(spot)
					end
				end
			end

			-- Then activate the closest inactive benches within range
			local candidates: { { Spot: BenchSpot, DistSq: number } } = {}
			for _, spot in ipairs(spots) do
				if not spot.Active and spot.Seat.Parent then
					local dx = spot.Center.X - camPos.X
					local dz = spot.Center.Z - camPos.Z
					local dSq = dx * dx + dz * dz
					if dSq <= inSq then
						table.insert(candidates, { Spot = spot, DistSq = dSq })
					end
				end
			end
			if #candidates > 1 then
				table.sort(candidates, function(a, b)
					return a.DistSq < b.DistSq
				end)
			end
			for _, c in ipairs(candidates) do
				if activeSitterCount >= MAX_ACTIVE_SITTERS then
					break
				end
				activateSpot(c.Spot, now)
			end
		end

		-- 2. Animate active seated bench citizens & advance their conversations!
		for _, spot in ipairs(spots) do
			if not spot.Active then
				continue
			end
			stepSpotConversation(spot, now)
			local isPanicking = now < spot.PanicUntil
			local s1Speaking = spot.Sitters[1] ~= nil and now < spot.Sitters[1].SpeakingUntil
			local s2Speaking = spot.Sitters[2] ~= nil and now < spot.Sitters[2].SpeakingUntil

			for idx, s in ipairs(spot.Sitters) do
				if s.ChatGui.Enabled and now >= s.ChatHideAt then
					s.ChatGui.Enabled = false
				end
				local partnerSpeaking = if idx == 1 then s2Speaking else s1Speaking
				poseSeatedSitter(s, now, isPanicking, partnerSpeaking)
			end
		end
	end)
end

function BenchNPCController.Stop(): ()
	if steppedConn then
		steppedConn:Disconnect()
		steppedConn = nil
	end
	if descAddedConn then
		descAddedConn:Disconnect()
		descAddedConn = nil
	end
	for _, spot in ipairs(spots) do
		deactivateSpot(spot)
	end
	table.clear(spots)
	table.clear(knownSeats)
	table.clear(chosenPositions)
	centralPickedCount = 0
	spotIdCounter = 0
	if benchFolder then
		benchFolder:Destroy()
		benchFolder = nil
	end
	activeSitterCount = 0
end

return BenchNPCController
