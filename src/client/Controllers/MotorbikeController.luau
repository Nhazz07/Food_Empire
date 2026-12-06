--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

type RiderAnimState = {
	WheelAngle: number,
	CurrentBank: number,
	CurrentSteer: number,
	CurrentPitch: number,
	WheelieBlend: number,
	DriftBlend: number,
	LastSpeed: number,
	VirtualSpeed: number,
	SimulatedRPM: number,
	CurrentGear: number,
	LastRevBurstAt: number,
	WasTurbo: boolean,
	WasMoving: boolean,
	EngineIdleVol: number,
	EngineDriveVol: number,
	WindVol: number,
	ThrottleLoad: number,
	ShiftDipUntil: number,
	JumpDisabled: boolean,
}

local MotorbikeController = {}

local BIKE_WHEEL_RADIUS = 1.32
local CAR_WHEEL_RADIUS = 1.35
local MAX_BANK_RAD = math.rad(22)
local MAX_STEER_RAD = math.rad(26)

-- Realistic Sportbike Throttle Physics (Client-smoothed WalkSpeed acceleration & coasting)
local BIKE_CRUISE_SPEED = 46
local BIKE_NITRO_SPEED = 68
local BIKE_START_SPEED = 14
local BIKE_ACCEL_RATE = 28      -- studs/s^2 smooth throttle pull
local BIKE_NITRO_ACCEL = 58     -- punchy Nitro Overdrive pull
local BIKE_COAST_DECEL = 34     -- smooth engine-braking coast down

local steppedConn: RBXScriptConnection? = nil
local inputConn: RBXScriptConnection? = nil
local riderStates: { [Model]: RiderAnimState } = {}
local headlightsEnabled = true
local lastHornAt = 0

-- Sleek Racing Digital Tachometer HUD (visible ONLY while riding/driving!)
local dashGui: ScreenGui? = nil
local dashFrame: Frame? = nil
local speedLabel: TextLabel? = nil
local gearLabel: TextLabel? = nil
local statusLabel: TextLabel? = nil
local rpmFill: Frame? = nil
local rpmStroke: UIStroke? = nil
local lightsBtnRef: TextButton? = nil

local function triggerBikeHorn(): ()
	local now = os.clock()
	if (now - lastHornAt) < 0.55 then
		return
	end
	local char = Players.LocalPlayer and Players.LocalPlayer.Character
	local bike = if char then char:FindFirstChild("FoodDeliveryMotorbike") else nil
	local chassis = if bike then bike:FindFirstChild("BikeChassis") else nil
	local horn = if chassis then chassis:FindFirstChild("BikeHornSFX") else nil
	if horn and horn:IsA("Sound") then
		lastHornAt = now
		horn.TimePosition = 0.05
		horn:Play()
		task.delay(0.32, function()
			if horn and horn.Parent then
				horn:Stop()
			end
		end)
	end
end

local function toggleBikeHeadlights(): ()
	headlightsEnabled = not headlightsEnabled
	local char = Players.LocalPlayer and Players.LocalPlayer.Character
	local bike = if char then char:FindFirstChild("FoodDeliveryMotorbike") else nil
	if bike then
		for _, d in ipairs(bike:GetDescendants()) do
			if d:IsA("SpotLight") then
				d.Enabled = headlightsEnabled
			elseif d:IsA("BasePart") and (d.Name == "HeadlightL" or d.Name == "HeadlightR" or d.Name == "Headlight") then
				d.Color = if headlightsEnabled then Color3.fromRGB(245, 250, 255) else Color3.fromRGB(58, 62, 72)
			end
		end
	end
	if lightsBtnRef then
		lightsBtnRef.Text = if headlightsEnabled then "💡 ON" else "💡 OFF"
		lightsBtnRef.TextColor3 = if headlightsEnabled then Color3.fromRGB(255, 232, 128) else Color3.fromRGB(130, 138, 152)
	end
end

local function ensureVehicleDashHUD(): ()
	if dashGui and dashGui.Parent then
		return
	end
	local lp = Players.LocalPlayer
	local pg = lp and lp:FindFirstChildOfClass("PlayerGui")
	if not pg then
		return
	end
	local old = pg:FindFirstChild("VehicleDashHUD")
	if old then
		old:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "VehicleDashHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 18
	gui.Parent = pg

	-- Compact carbon racing cluster flush above the Health/Armor bar (zero overlap with bike or hotbar!)
	local frame = Instance.new("Frame")
	frame.Name = "DashCluster"
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Position = UDim2.new(0.5, 0, 1, -120)
	frame.Size = UDim2.fromOffset(316, 58)
	frame.BackgroundColor3 = Color3.fromRGB(13, 15, 20)
	frame.BackgroundTransparency = 0.12
	frame.Visible = false
	frame.Parent = gui
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(208, 42, 52)
	stroke.Thickness = 1.4
	stroke.Transparency = 0.2
	stroke.Parent = frame

	-- Gear badge on left
	local gearBox = Instance.new("Frame")
	gearBox.Position = UDim2.fromOffset(8, 7)
	gearBox.Size = UDim2.fromOffset(38, 34)
	gearBox.BackgroundColor3 = Color3.fromRGB(26, 30, 38)
	gearBox.Parent = frame
	Instance.new("UICorner", gearBox).CornerRadius = UDim.new(0, 6)
	local gLbl = Instance.new("TextLabel")
	gLbl.Size = UDim2.fromScale(1, 1)
	gLbl.BackgroundTransparency = 1
	gLbl.Font = Enum.Font.GothamBlack
	gLbl.Text = "N"
	gLbl.TextSize = 18
	gLbl.TextColor3 = Color3.fromRGB(246, 212, 92)
	gLbl.Parent = gearBox

	-- Speed readout (KM/H)
	local spdLbl = Instance.new("TextLabel")
	spdLbl.Position = UDim2.fromOffset(54, 4)
	spdLbl.Size = UDim2.fromOffset(92, 26)
	spdLbl.BackgroundTransparency = 1
	spdLbl.Font = Enum.Font.GothamBlack
	spdLbl.TextXAlignment = Enum.TextXAlignment.Left
	spdLbl.Text = "0 KM/H"
	spdLbl.TextSize = 18
	spdLbl.TextColor3 = Color3.fromRGB(244, 246, 250)
	spdLbl.Parent = frame

	-- Status badge (NITRO / WHEELIE / DRIFT / CRUISE)
	local stLbl = Instance.new("TextLabel")
	stLbl.Position = UDim2.fromOffset(148, 6)
	stLbl.Size = UDim2.fromOffset(80, 20)
	stLbl.BackgroundTransparency = 1
	stLbl.Font = Enum.Font.GothamBold
	stLbl.TextXAlignment = Enum.TextXAlignment.Right
	stLbl.Text = "SUPERBIKE"
	stLbl.TextSize = 10
	stLbl.TextColor3 = Color3.fromRGB(162, 174, 196)
	stLbl.Parent = frame

	-- Quick clickable Horn & Headlight toggle pills on the right edge (works on PC & Mobile!)
	local hornBtn = Instance.new("TextButton")
	hornBtn.Position = UDim2.fromOffset(234, 6)
	hornBtn.Size = UDim2.fromOffset(36, 18)
	hornBtn.BackgroundColor3 = Color3.fromRGB(30, 34, 44)
	hornBtn.Font = Enum.Font.GothamBold
	hornBtn.Text = "HORN"
	hornBtn.TextSize = 9
	hornBtn.TextColor3 = Color3.fromRGB(232, 236, 246)
	hornBtn.Parent = frame
	Instance.new("UICorner", hornBtn).CornerRadius = UDim.new(0, 4)
	hornBtn.MouseButton1Click:Connect(triggerBikeHorn)

	local lBtn = Instance.new("TextButton")
	lBtn.Position = UDim2.fromOffset(274, 6)
	lBtn.Size = UDim2.fromOffset(36, 18)
	lBtn.BackgroundColor3 = Color3.fromRGB(30, 34, 44)
	lBtn.Font = Enum.Font.GothamBold
	lBtn.Text = if headlightsEnabled then "💡 ON" else "💡 OFF"
	lBtn.TextSize = 9
	lBtn.TextColor3 = if headlightsEnabled then Color3.fromRGB(255, 232, 128) else Color3.fromRGB(130, 138, 152)
	lBtn.Parent = frame
	Instance.new("UICorner", lBtn).CornerRadius = UDim.new(0, 4)
	lBtn.MouseButton1Click:Connect(toggleBikeHeadlights)
	lightsBtnRef = lBtn

	-- Live RPM Tachometer Bar
	local rpmBg = Instance.new("Frame")
	rpmBg.Position = UDim2.fromOffset(54, 31)
	rpmBg.Size = UDim2.fromOffset(254, 8)
	rpmBg.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
	rpmBg.ClipsDescendants = true
	rpmBg.Parent = frame
	Instance.new("UICorner", rpmBg).CornerRadius = UDim.new(0, 4)

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0.1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(56, 212, 255)
	fill.BorderSizePixel = 0
	fill.Parent = rpmBg
	Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 4)

	-- Micro controls hint bar at bottom
	local hint = Instance.new("TextLabel")
	hint.Position = UDim2.fromOffset(8, 43)
	hint.Size = UDim2.fromOffset(300, 13)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.GothamMedium
	hint.Text = "[Shift] Nitro • [Space] Wheelie • [Ctrl] Drift • [R] Horn • [V] Park"
	hint.TextSize = 9
	hint.TextColor3 = Color3.fromRGB(154, 162, 178)
	hint.Parent = frame

	dashGui = gui
	dashFrame = frame
	speedLabel = spdLbl
	gearLabel = gLbl
	statusLabel = stLbl
	rpmFill = fill
	rpmStroke = stroke
end

local function updateVehicleDashHUD(
	visible: boolean,
	absSpeed: number,
	gear: number,
	rpm: number,
	isTurbo: boolean,
	isWheelie: boolean,
	isDrifting: boolean,
	isSedan: boolean
): ()
	if visible then
		ensureVehicleDashHUD()
	end
	if not dashFrame then
		return
	end
	dashFrame.Visible = visible
	if not visible then
		return
	end
	local kmh = math.floor(absSpeed * 2.45 + 0.5)
	if speedLabel then
		speedLabel.Text = string.format("%d KM/H", kmh)
	end
	if gearLabel then
		gearLabel.Text = if absSpeed < 1.5 then "N" else ("G" .. tostring(gear))
		gearLabel.TextColor3 = if isTurbo
			then Color3.fromRGB(92, 224, 255)
			elseif rpm > 0.85 then Color3.fromRGB(255, 72, 76)
			else Color3.fromRGB(246, 212, 92)
	end
	if statusLabel then
		if isTurbo then
			statusLabel.Text = "NITRO OVERDRIVE"
			statusLabel.TextColor3 = Color3.fromRGB(92, 224, 255)
		elseif isWheelie then
			statusLabel.Text = "WHEELIE!"
			statusLabel.TextColor3 = Color3.fromRGB(255, 198, 72)
		elseif isDrifting then
			statusLabel.Text = "DRIFTING"
			statusLabel.TextColor3 = Color3.fromRGB(255, 118, 86)
		elseif isSedan then
			statusLabel.Text = "V8 SEDAN"
			statusLabel.TextColor3 = Color3.fromRGB(198, 206, 220)
		else
			statusLabel.Text = "SUPERBIKE"
			statusLabel.TextColor3 = Color3.fromRGB(172, 182, 200)
		end
	end
	if rpmFill then
		local frac = math.clamp(rpm, 0.06, 1.0)
		rpmFill.Size = UDim2.fromScale(frac, 1)
		if isTurbo then
			rpmFill.BackgroundColor3 = Color3.fromRGB(92, 224, 255)
		elseif frac > 0.84 then
			rpmFill.BackgroundColor3 = Color3.fromRGB(248, 56, 62)
		elseif frac > 0.58 then
			rpmFill.BackgroundColor3 = Color3.fromRGB(248, 178, 52)
		else
			rpmFill.BackgroundColor3 = Color3.fromRGB(56, 212, 255)
		end
	end
	if rpmStroke then
		rpmStroke.Color = if isTurbo
			then Color3.fromRGB(72, 216, 255)
			elseif isWheelie then Color3.fromRGB(255, 196, 68)
			else Color3.fromRGB(208, 42, 52)
	end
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

local function resetSeatedBikePose(char: Model): ()
	local joints = {
		{ "LowerTorso", "Root" },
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
		{ "LeftHand", "LeftWrist" },
		{ "RightHand", "RightWrist" },
	}
	for _, spec in ipairs(joints) do
		local j = getMotor(char, spec[1], spec[2])
		if j then
			j.Transform = CFrame.new()
		end
	end
end

local function getCharScale(char: Model): number
	local ut = char:FindFirstChild("UpperTorso")
	if ut and ut:IsA("BasePart") then
		return math.clamp(ut.Size.Y / 1.6, 0.85, 2.2)
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return math.clamp(root.Size.Y / 2.0, 0.85, 2.2)
	end
	return 1.0
end

local function stopConflictingWalkTracks(hum: Humanoid): ()
	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		if track.IsPlaying then
			track:Stop(0.08)
		end
	end
end

local function applySeatedBikePose(
	char: Model,
	hum: Humanoid,
	root: BasePart,
	tiltJoint: Motor6D?,
	bankRad: number,
	steerRad: number,
	pitchRad: number,
	speedFrac: number,
	isTurbo: boolean,
	isSedan: boolean
): ()
	local s = getCharScale(char)

	-- Dynamic sportbike tuck (subtle and realistic — head always clearly ABOVE the smoked windscreen!)
	local tuck = math.clamp(speedFrac * 0.50 + (if isTurbo then 0.40 else 0), 0, 1)

	-- EXACT attachment-aware vertical calculation so pelvis ALWAYS rests flush ON TOP of RiderSeat (SeatTop = chassis Y +1.70)!
	local lowerTorso = char:FindFirstChild("LowerTorso")
	local halfPelvis = if lowerTorso and lowerTorso:IsA("BasePart") then (lowerTorso.Size.Y * 0.5) else (0.34 * s)
	local tiltC0Y = if tiltJoint then tiltJoint.C0.Position.Y else -(root.Size.Y * 0.5 + hum.HipHeight - BIKE_WHEEL_RADIUS)
	local hrpAtt = root:FindFirstChild("RootRigAttachment")
	local ltAtt = if lowerTorso then lowerTorso:FindFirstChild("RootRigAttachment") else nil
	local hrpAttY = if hrpAtt and hrpAtt:IsA("Attachment") then hrpAtt.Position.Y else -(root.Size.Y * 0.5)
	local ltAttY = if ltAtt and ltAtt:IsA("Attachment") then ltAtt.Position.Y else -halfPelvis
	-- Where LowerTorso sits in BikeChassis space when Root.Transform == Identity:
	local baseLtChassisY = (-tiltC0Y) + hrpAttY - ltAttY
	-- Desired LowerTorso center: RiderSeat top (1.70) + halfPelvis + 0.08 thigh cushion = ~2.12 in chassis space!
	local targetPelvisChassisY = 1.78 + halfPelvis
	local seatYOffset = math.clamp(targetPelvisChassisY - baseLtChassisY, -0.5, 2.2)

	-- 1. Seat pelvis squarely on top of RiderSeat (Z = +0.66 behind fuel tank) & tilt/bank cleanly with chassis!
	local rootJoint = getMotor(char, "LowerTorso", "Root")
	if rootJoint then
		if isSedan then
			rootJoint.Transform = CFrame.new(-1.35, -0.15, -0.15)
				* CFrame.Angles(math.rad(-4), 0, bankRad * 0.32)
		else
			-- Follow bike wheelie pitch + cornering lean seamlessly so rider stays glued to the saddle!
			local rootPitch = math.rad(-10 - tuck * 5) + pitchRad * 0.72
			rootJoint.Transform = CFrame.new(0, seatYOffset, 0.68)
				* CFrame.Angles(rootPitch, 0, bankRad * 0.90)
		end
	end

	-- 2. Realistic street-sport forward lean (total ~24-30 deg, chest above tank, head clearly above windscreen!)
	local waist = getMotor(char, "UpperTorso", "Waist")
	if waist then
		if isSedan then
			waist.Transform = CFrame.Angles(math.rad(-6), 0, 0)
		else
			local waistPitch = math.rad(-14 - tuck * 7)
			waist.Transform = CFrame.Angles(waistPitch, -steerRad * 0.14, bankRad * 0.14)
		end
	end

	local neck = getMotor(char, "Head", "Neck")
	if neck then
		if isSedan then
			neck.Transform = CFrame.Angles(math.rad(8), steerRad * 0.30, 0)
		else
			local neckPitch = math.rad(22 + tuck * 10) - pitchRad * 0.45
			neck.Transform = CFrame.Angles(neckPitch, steerRad * 0.42, -bankRad * 0.45)
		end
	end

	-- 3. Legs straddling sculpted fuel tank with boots tucked cleanly UP on alloy rearset footpegs!
	local lHip = getMotor(char, "LeftUpperLeg", "LeftHip")
	local rHip = getMotor(char, "RightUpperLeg", "RightHip")
	local lKnee = getMotor(char, "LeftLowerLeg", "LeftKnee")
	local rKnee = getMotor(char, "RightLowerLeg", "RightKnee")
	local lAnkle = getMotor(char, "LeftFoot", "LeftAnkle")
	local rAnkle = getMotor(char, "RightFoot", "RightAnkle")

	if isSedan then
		if lHip then lHip.Transform = CFrame.Angles(math.rad(76), 0, math.rad(-8)) end
		if rHip then rHip.Transform = CFrame.Angles(math.rad(76), 0, math.rad(8)) end
		if lKnee then lKnee.Transform = CFrame.Angles(math.rad(-74), 0, 0) end
		if rKnee then rKnee.Transform = CFrame.Angles(math.rad(-74), 0, 0) end
		if lAnkle then lAnkle.Transform = CFrame.Angles(math.rad(-8), 0, 0) end
		if rAnkle then rAnkle.Transform = CFrame.Angles(math.rad(-8), 0, 0) end
	else
		local leftKneeFlare = math.clamp(bankRad * 0.45, 0, math.rad(12))
		local rightKneeFlare = math.clamp(-bankRad * 0.45, 0, math.rad(12))
		if lHip then
			lHip.Transform = CFrame.Angles(math.rad(56), math.rad(8), math.rad(-22) - leftKneeFlare)
		end
		if rHip then
			rHip.Transform = CFrame.Angles(math.rad(56), math.rad(-8), math.rad(22) + rightKneeFlare)
		end
		if lKnee then
			lKnee.Transform = CFrame.Angles(math.rad(-92), 0, 0)
		end
		if rKnee then
			rKnee.Transform = CFrame.Angles(math.rad(-92), 0, 0)
		end
		if lAnkle then
			lAnkle.Transform = CFrame.Angles(math.rad(24), 0, 0)
		end
		if rAnkle then
			rAnkle.Transform = CFrame.Angles(math.rad(24), 0, 0)
		end
	end

	-- 4. Arms reaching forward gripping the clip-on rubber handlebars (tracking steering angle!)
	local lShoulder = getMotor(char, "LeftUpperArm", "LeftShoulder")
	local rShoulder = getMotor(char, "RightUpperArm", "RightShoulder")
	local lElbow = getMotor(char, "LeftLowerArm", "LeftElbow")
	local rElbow = getMotor(char, "RightLowerArm", "RightElbow")
	local lWrist = getMotor(char, "LeftHand", "LeftWrist")
	local rWrist = getMotor(char, "RightHand", "RightWrist")

	if isSedan then
		if lShoulder then lShoulder.Transform = CFrame.Angles(math.rad(60), math.rad(14), math.rad(-8)) end
		if rShoulder then rShoulder.Transform = CFrame.Angles(math.rad(60), math.rad(-14), math.rad(8)) end
		if lElbow then lElbow.Transform = CFrame.Angles(math.rad(30), 0, 0) end
		if rElbow then rElbow.Transform = CFrame.Angles(math.rad(30), 0, 0) end
	else
		local lSteerReach = -steerRad * 0.24
		local rSteerReach = steerRad * 0.24
		local baseReach = math.rad(62 + tuck * 6)
		local elbowBend = math.rad(10 + tuck * 5)
		if lShoulder then
			lShoulder.Transform = CFrame.Angles(baseReach + lSteerReach, math.rad(4), math.rad(-5))
		end
		if rShoulder then
			rShoulder.Transform = CFrame.Angles(baseReach + rSteerReach, math.rad(-4), math.rad(5))
		end
		if lElbow then
			lElbow.Transform = CFrame.Angles(elbowBend - lSteerReach * 0.4, 0, 0)
		end
		if rElbow then
			rElbow.Transform = CFrame.Angles(elbowBend - rSteerReach * 0.4, 0, 0)
		end
		if lWrist then
			lWrist.Transform = CFrame.Angles(math.rad(-14), 0, 0)
		end
		if rWrist then
			rWrist.Transform = CFrame.Angles(math.rad(-14), 0, 0)
		end
	end
end

local function smoothstep(edge0: number, edge1: number, x: number): number
	local t = math.clamp((x - edge0) / math.max(0.001, edge1 - edge0), 0, 1)
	return t * t * (3 - 2 * t)
end

local function updateMotorcycleEngineAudio(
	chassis: BasePart,
	st: RiderAnimState,
	absSpeed: number,
	accel: number,
	isMovingInput: boolean,
	isTurbo: boolean,
	isWheelie: boolean,
	dt: number
): ()
	local idleSound = chassis:FindFirstChild("EngineIdleLoop")
	local driveSound = chassis:FindFirstChild("EngineDriveLoop")
	local highSound = chassis:FindFirstChild("EngineHighLoop")
	local windSound = chassis:FindFirstChild("WindRushLoop")
	local revSound = chassis:FindFirstChild("EngineRevBurst")

	if not idleSound or not idleSound:IsA("Sound") or not driveSound or not driveSound:IsA("Sound") then
		return
	end

	if not idleSound.IsPlaying then
		idleSound:Play()
	end
	if not driveSound.IsPlaying then
		driveSound:Play()
	end
	if highSound and highSound:IsA("Sound") and not highSound.IsPlaying then
		highSound:Play()
	end
	if windSound and windSound:IsA("Sound") and not windSound.IsPlaying then
		windSound:Play()
	end

	-- 4-Speed Sequential Sportbike Transmission RPM Simulation
	local gear = 1
	local gearMin = 0
	local gearMax = 19
	if absSpeed >= 46 then
		gear = 4
		gearMin = 41
		gearMax = 72
	elseif absSpeed >= 32 then
		gear = 3
		gearMin = 27
		gearMax = 50
	elseif absSpeed >= 17 then
		gear = 2
		gearMin = 13
		gearMax = 35
	end

	local now = os.clock()
	local shiftedUp = gear > st.CurrentGear
	st.CurrentGear = gear
	if shiftedUp then
		-- Brief organic quick-shifter RPM dip (smooth, never harsh!)
		st.ShiftDipUntil = now + 0.16
		st.SimulatedRPM = math.max(0.26, st.SimulatedRPM - 0.16)
	end

	-- Smooth throttle-load envelope (opens exhaust tone on gas, mellows cleanly when coasting!)
	local inShiftCut = now < (st.ShiftDipUntil or 0)
	local targetLoad = if inShiftCut
		then 0.25
		elseif isTurbo then 1.0
		elseif isMovingInput then math.clamp(0.62 + math.max(0, accel) * 0.014, 0.55, 0.96)
		else 0.05
	local curLoad = st.ThrottleLoad or 0
	local loadRate = if targetLoad > curLoad then 6.0 else 4.2
	st.ThrottleLoad = curLoad + (targetLoad - curLoad) * math.min(1, dt * loadRate)

	-- Normalized RPM within current gear (0.06 idle -> 1.0 redline)
	local gearRatio = math.clamp((absSpeed - gearMin) / math.max(1, gearMax - gearMin), 0, 1)
	local targetRpm = if absSpeed < 1.2 and not isMovingInput
		then 0.07
		else math.clamp(0.18 + gearRatio * 0.68 + st.ThrottleLoad * 0.10 + (if isWheelie then 0.08 else 0) + (if isTurbo then 0.08 else 0), 0.10, 1.02)
	local rpmRate = if targetRpm > st.SimulatedRPM then 5.8 else 3.8
	st.SimulatedRPM += (targetRpm - st.SimulatedRPM) * math.min(1, dt * rpmRate)

	-- Smooth S-curve crossfade: warm 450cc idle fades cleanly OUT as smooth inline-4 drive hum fades IN!
	local driveBlend = smoothstep(2.0, 20.0, absSpeed)
	local idleFactor = 1.0 - smoothstep(4.0, 22.0, absSpeed)

	local targetIdleVol = idleFactor * (0.28 + st.ThrottleLoad * 0.05)
	local targetDriveVol = driveBlend * (0.18 + st.ThrottleLoad * 0.13 + (if isTurbo then 0.07 else 0))
	st.EngineIdleVol += (targetIdleVol - st.EngineIdleVol) * math.min(1, dt * 6.5)
	st.EngineDriveVol += (targetDriveVol - st.EngineDriveVol) * math.min(1, dt * 6.5)

	-- Tight, natural acoustic pitch bounds (eliminates synthetic high-pitched mosquito whine!)
	idleSound.Volume = st.EngineIdleVol
	idleSound.PlaybackSpeed = 0.91 + st.SimulatedRPM * 0.16

	driveSound.Volume = st.EngineDriveVol
	driveSound.PlaybackSpeed = 0.76 + st.SimulatedRPM * 0.42 + (if isTurbo then 0.08 else 0)

	-- Dynamic Exhaust Butterfly EQ: warmer & punchier under throttle, deep & mellow when coasting!
	local driveEq = driveSound:FindFirstChild("ExhaustEQ")
	if driveEq and driveEq:IsA("EqualizerSoundEffect") then
		driveEq.MidGain = -3.2 + st.ThrottleLoad * 4.6
		driveEq.HighGain = -9.5 + st.ThrottleLoad * 4.8 + (if isTurbo then 1.2 else 0)
		driveEq.LowGain = 4.4 - st.SimulatedRPM * 0.9
	end

	-- Layer 3: Aggressive High-RPM Sport Exhaust Bite (smoothly enters above 52% RPM on throttle / Nitro / Wheelie!)
	if highSound and highSound:IsA("Sound") then
		local highFactor = smoothstep(0.46, 0.96, st.SimulatedRPM) * (0.35 + st.ThrottleLoad * 0.65)
		local targetHighVol = highFactor * (if isTurbo then 0.28 elseif isWheelie then 0.24 else 0.19) * driveBlend
		highSound.Volume += (targetHighVol - highSound.Volume) * math.min(1, dt * 6.5)
		highSound.PlaybackSpeed = 0.80 + st.SimulatedRPM * 0.34 + (if isTurbo then 0.08 else 0)
	end

	-- Layer 4: Natural aerodynamic helmet wind rush above 20 studs/s!
	if windSound and windSound:IsA("Sound") then
		local windFactor = smoothstep(20.0, 62.0, absSpeed)
		local targetWindVol = windFactor * (if isTurbo then 0.22 else 0.14)
		local curWind = st.WindVol or 0
		st.WindVol = curWind + (targetWindVol - curWind) * math.min(1, dt * 4.5)
		windSound.Volume = st.WindVol
		windSound.PlaybackSpeed = 0.88 + windFactor * 0.28
	end

	-- Subtle filtered Nitro surge ONLY on Nitro Overdrive press (never interrupts normal driving!)
	if revSound and revSound:IsA("Sound") then
		local justEngagedTurbo = isTurbo and not st.WasTurbo
		if justEngagedTurbo and (now - st.LastRevBurstAt) > 2.5 then
			st.LastRevBurstAt = now
			revSound.PlaybackSpeed = 0.98
			revSound.Volume = 0.24
			revSound.TimePosition = 0
			revSound:Play()
		end
	end
end

function MotorbikeController.Start(): ()
	if steppedConn then
		return
	end

	-- Vehicle-only hotkeys: [R] Streetbike Horn (no gun reload while driving!)
	inputConn = UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or UserInputService:GetFocusedTextBox() then
			return
		end
		local char = Players.LocalPlayer and Players.LocalPlayer.Character
		if not char or char:GetAttribute("RidingMotorbike") ~= true then
			return
		end
		if input.KeyCode == Enum.KeyCode.R then
			triggerBikeHorn()
		end
	end)

	-- Stepped runs AFTER Animator, MovementController, and WeaponController so our riding pose & bike physics cleanly own the joints!
	steppedConn = RunService.Stepped:Connect(function(_, dt: number)
		local clampedDt = math.min(dt, 0.05)
		local localPlr = Players.LocalPlayer
		local localRiding = false

		for _, player in ipairs(Players:GetPlayers()) do
			local char = player.Character
			if not char then
				continue
			end

			if char:GetAttribute("RidingMotorbike") ~= true then
				local oldSt = riderStates[char]
				if oldSt then
					riderStates[char] = nil
					resetSeatedBikePose(char)
					if oldSt.JumpDisabled and player == localPlr then
						local h = char:FindFirstChildOfClass("Humanoid")
						if h then
							pcall(function()
								h:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
							end)
						end
					end
				end
				continue
			end

			local hum = char:FindFirstChildOfClass("Humanoid")
			local root = char:FindFirstChild("HumanoidRootPart")
			local bike = char:FindFirstChild("FoodDeliveryMotorbike")
			local chassis = if bike then bike:FindFirstChild("BikeChassis") else nil
			if not hum or not root or not root:IsA("BasePart") or not bike or not chassis or not chassis:IsA("BasePart") then
				continue
			end

			local st = riderStates[char]
			if not st then
				st = {
					WheelAngle = 0,
					CurrentBank = 0,
					CurrentSteer = 0,
					CurrentPitch = 0,
					WheelieBlend = 0,
					DriftBlend = 0,
					LastSpeed = 0,
					VirtualSpeed = BIKE_START_SPEED,
					SimulatedRPM = 0.08,
					CurrentGear = 1,
					LastRevBurstAt = 0,
					WasTurbo = false,
					WasMoving = false,
					EngineIdleVol = 0.30,
					EngineDriveVol = 0,
					WindVol = 0,
					ThrottleLoad = 0,
					ShiftDipUntil = 0,
					JumpDisabled = false,
				}
				riderStates[char] = st
			end

			local isSedan = char:GetAttribute("RidingMafiaSedan") == true
			local isTurbo = char:GetAttribute("BikeTurboActive") == true
			local isMovingInput = hum.MoveDirection.Magnitude > 0.12
			local isLocal = (player == localPlr)

			-- Disable bunny-hop jumping while on Superbike so [Space] pops a realistic Wheelie instead!
			if isLocal and not isSedan and not st.JumpDisabled then
				st.JumpDisabled = true
				pcall(function()
					hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
				end)
			end

			-- Wheelie ([Space]) & Tight Rear Drift ([LeftControl]) inputs for LocalPlayer on Superbike!
			local wantsWheelie = isLocal and not isSedan and not UserInputService:GetFocusedTextBox()
				and UserInputService:IsKeyDown(Enum.KeyCode.Space) and isMovingInput
			local wantsDrift = isLocal and not isSedan and not UserInputService:GetFocusedTextBox()
				and UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) and isMovingInput

			-- 0. Smooth realistic motorbike throttle acceleration & engine-braking coasting (supports Stage 1-3 Engine Tuning!)
			local tunedCruise = char:GetAttribute("BikeCruiseSpeed")
			local tunedNitro = char:GetAttribute("BikeNitroSpeed")
			local cruiseMax = if typeof(tunedCruise) == "number" then tunedCruise else BIKE_CRUISE_SPEED
			local nitroMax = if typeof(tunedNitro) == "number" then tunedNitro else BIKE_NITRO_SPEED
			if isLocal and not isSedan and hum.Health > 0 then
				local targetTopSpeed = if isTurbo
					then nitroMax
					elseif wantsDrift then (cruiseMax * 0.84)
					else cruiseMax
				if isMovingInput then
					local accelRate = if isTurbo then BIKE_NITRO_ACCEL else (BIKE_ACCEL_RATE + (cruiseMax - BIKE_CRUISE_SPEED) * 0.65)
					if st.VirtualSpeed < targetTopSpeed then
						st.VirtualSpeed = math.min(targetTopSpeed, st.VirtualSpeed + accelRate * clampedDt)
					else
						st.VirtualSpeed = math.max(targetTopSpeed, st.VirtualSpeed - BIKE_COAST_DECEL * clampedDt)
					end
				else
					st.VirtualSpeed = math.max(BIKE_START_SPEED, st.VirtualSpeed - BIKE_COAST_DECEL * clampedDt)
				end
				if math.abs(hum.WalkSpeed - st.VirtualSpeed) > 0.25 then
					hum.WalkSpeed = st.VirtualSpeed
				end
			end

			stopConflictingWalkTracks(hum)

			-- 1. Forward velocity -> spin front & rear multi-spoke wheels smoothly
			local vel = root.AssemblyLinearVelocity
			local flatVel = Vector3.new(vel.X, 0, vel.Z)
			local forwardSpeed = flatVel:Dot(root.CFrame.LookVector)
			local absSpeed = math.abs(forwardSpeed)
			local wheelRadius = if isSedan then CAR_WHEEL_RADIUS else BIKE_WHEEL_RADIUS
			st.WheelAngle = (st.WheelAngle + (forwardSpeed * clampedDt) / wheelRadius) % (math.pi * 2)

			local steerStem = bike:FindFirstChild("FrontSteerStem")
			local frontWheel = (if steerStem then steerStem:FindFirstChild("FrontWheelJoint") else nil)
				or chassis:FindFirstChild("FrontWheelJoint")
			local rearWheel = chassis:FindFirstChild("RearWheelJoint")
			local frontRightWheel = chassis:FindFirstChild("FrontRightWheelJoint")
			local rearRightWheel = chassis:FindFirstChild("RearRightWheelJoint")
			local wheelSpinCF = CFrame.Angles(-st.WheelAngle, 0, 0)
			if frontWheel and frontWheel:IsA("Motor6D") then
				frontWheel.Transform = wheelSpinCF
			end
			if rearWheel and rearWheel:IsA("Motor6D") then
				rearWheel.Transform = wheelSpinCF
			end
			if frontRightWheel and frontRightWheel:IsA("Motor6D") then
				frontRightWheel.Transform = wheelSpinCF
			end
			if rearRightWheel and rearRightWheel:IsA("Motor6D") then
				rearRightWheel.Transform = wheelSpinCF
			end

			-- 2. Compute smooth turning steering angle, cornering bank, Wheelie & Drift blend!
			local yawRate = root.AssemblyAngularVelocity.Y
			local moveSteerBias = 0
			if isMovingInput then
				local rightDot = hum.MoveDirection:Dot(root.CFrame.RightVector)
				moveSteerBias = -rightDot * 2.4
			end
			local combinedTurn = yawRate + moveSteerBias * 0.45
			local speedFactor = math.clamp(absSpeed / 24, 0, 1)

			local isWheelieActive = wantsWheelie and absSpeed > 12
			local isDriftActive = wantsDrift and absSpeed > 16 and math.abs(combinedTurn) > 0.35
			st.WheelieBlend += ((if isWheelieActive then 1 else 0) - st.WheelieBlend) * math.min(1, clampedDt * 7.5)
			st.DriftBlend += ((if isDriftActive then 1 else 0) - st.DriftBlend) * math.min(1, clampedDt * 9.0)

			local maxBank = if isSedan then (MAX_BANK_RAD * 0.22) elseif isDriftActive then math.rad(27) else MAX_BANK_RAD
			local targetBank = math.clamp(combinedTurn * (0.16 + st.DriftBlend * 0.08) * speedFactor, -maxBank, maxBank)
			st.CurrentBank += (targetBank - st.CurrentBank) * math.min(1, clampedDt * 9.5)

			local steerSens = 0.20 - speedFactor * 0.08
			local targetSteer = math.clamp(combinedTurn * steerSens, -MAX_STEER_RAD, MAX_STEER_RAD)
			st.CurrentSteer += (targetSteer - st.CurrentSteer) * math.min(1, clampedDt * 12)

			local steerPivot = chassis:FindFirstChild("FrontSteerPivot")
			if steerPivot and steerPivot:IsA("Motor6D") then
				steerPivot.Transform = CFrame.Angles(0, st.CurrentSteer, 0)
			end

			-- 3. Acceleration squat + controlled [Space] Wheelie lift + braking nose dive!
			local accel = math.clamp((forwardSpeed - st.LastSpeed) / math.max(0.01, clampedDt), -70, 70)
			st.LastSpeed = forwardSpeed
			local turboPitch = if isTurbo then (if isSedan then math.rad(1.4) else math.rad(5.0)) else 0
			local wheeliePitch = math.rad(19) * st.WheelieBlend
			local targetPitch = math.clamp(accel * 0.0018 + turboPitch + wheeliePitch, math.rad(-4.5), math.rad(22.0))
			if isSedan then
				targetPitch *= 0.40
			end
			st.CurrentPitch += (targetPitch - st.CurrentPitch) * math.min(1, clampedDt * 9.5)

			local tiltJoint = chassis:FindFirstChild("BikeTiltJoint")
			local tiltMotor = if tiltJoint and tiltJoint:IsA("Motor6D") then tiltJoint else nil
			if tiltMotor then
				-- Pivot wheelie slightly upward so rear tire stays planted on asphalt!
				local wheelieLiftY = st.WheelieBlend * 0.65
				tiltMotor.Transform = CFrame.new(0, wheelieLiftY, 0) * CFrame.Angles(st.CurrentPitch, 0, st.CurrentBank)
			end

			-- 4. Brake-light flare, exhaust smoke, Nitro flame, and Rear Tire Drift Smoke!
			local tailLight = bike:FindFirstChild("TailLight")
			if tailLight and tailLight:IsA("BasePart") then
				local isBraking = (accel < -8) or (absSpeed < 1.5 and not isMovingInput) or isDriftActive
				tailLight.Color = if isBraking
					then Color3.fromRGB(255, 36, 46)
					else Color3.fromRGB(168, 18, 26)
			end

			local exhaust = bike:FindFirstChild("ExhaustPipeR")
			local smoke = if exhaust then exhaust:FindFirstChild("ExhaustSmoke") else nil
			if smoke and smoke:IsA("ParticleEmitter") then
				smoke.Rate = if isTurbo then 28 else (3 + speedFactor * 14)
			end
			local exhaustTipR = bike:FindFirstChild("ExhaustTipR")
			local nitroFlame = if exhaustTipR then exhaustTipR:FindFirstChild("NitroFlame") else nil
			if nitroFlame and nitroFlame:IsA("ParticleEmitter") then
				nitroFlame.Rate = if isTurbo then 65 else 0
			end
			local rearTire = bike:FindFirstChild("RearWheelJoint_Tire")
			local driftSmoke = if rearTire then rearTire:FindFirstChild("DriftSmoke") else nil
			if driftSmoke and driftSmoke:IsA("ParticleEmitter") then
				driftSmoke.Rate = if st.DriftBlend > 0.25 then math.floor(42 * st.DriftBlend) else 0
			end

			-- 5. Drive Real Spatial 4-Gear RPM Motorbike Engine Audio!
			if not isSedan then
				updateMotorcycleEngineAudio(chassis, st, absSpeed, accel, isMovingInput, isTurbo, isWheelieActive, clampedDt)
			end

			-- 6. Update Live Racing Digital Tachometer HUD for LocalPlayer!
			if isLocal then
				localRiding = true
				updateVehicleDashHUD(true, absSpeed, st.CurrentGear, st.SimulatedRPM, isTurbo, isWheelieActive, isDriftActive, isSedan)
			end

			st.WasTurbo = isTurbo
			st.WasMoving = isMovingInput

			-- 7. Lock rider flush ON TOP of the saddle, knees hugging tank, boots on pegs, hands gripping handlebars!
			local speedFrac = math.clamp(absSpeed / BIKE_CRUISE_SPEED, 0, 1)
			applySeatedBikePose(char, hum, root, tiltMotor, st.CurrentBank, st.CurrentSteer, st.CurrentPitch, speedFrac, isTurbo, isSedan)
		end

		if not localRiding then
			updateVehicleDashHUD(false, 0, 1, 0, false, false, false, false)
		end
	end)
end

function MotorbikeController.Stop(): ()
	if steppedConn then
		steppedConn:Disconnect()
		steppedConn = nil
	end
	if inputConn then
		inputConn:Disconnect()
		inputConn = nil
	end
	if dashGui and dashGui.Parent then
		dashGui:Destroy()
		dashGui = nil
	end
	table.clear(riderStates)
end

return MotorbikeController
