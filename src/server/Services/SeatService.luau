--!strict

-- SeatService: Universal "Sit Everywhere" system!
-- Automatically attaches invisible, properly oriented Roblox Seat parts + crisp [E] Sit prompts
-- to EVERY bench, sofa, piano bench, starter/upgraded restaurant chair, outdoor wood pavilion chair,
-- bistro chair, bar stool, lounge chair, and VIP booth across Central Park, City Boulevards,
-- Urban Turf Blocks, Central Park Bistro & all 4 Player Bases (including ALL Restaurant HQ Tier 1-15
-- upgrades, VIP Booths & Outdoor Wood Pavilions!).

-- Automatically unequips tools/weapons while seated and cleans up overlapping street planters.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local SeatService = {}

local isRunning = false
local seatFolder: Folder? = nil
local processedParts: { [BasePart]: boolean } = {}
local partSeats: { [BasePart]: { Seat } } = {}
local descAddedConn: RBXScriptConnection? = nil
local seatCount = 0

local function ensureSeatFolder(): Folder
	if seatFolder and seatFolder.Parent then
		return seatFolder
	end
	local existing = Workspace:FindFirstChild("UniversalSeats")
	if existing and existing:IsA("Folder") then
		seatFolder = existing
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = "UniversalSeats"
	f.Parent = Workspace
	seatFolder = f
	return f
end

local function flatUnit(v: Vector3, fallback: Vector3?): Vector3
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.Magnitude < 0.01 then
		return fallback or Vector3.new(0, 0, 1)
	end
	return flat.Unit
end

local function computeMultiSeatOutward(part: BasePart): Vector3
	local parent = part.Parent
	local nm = string.lower(part.Name)
	local basePrefix: string? = nil
	if string.sub(nm, -9) == "_sofaseat" then
		basePrefix = string.sub(nm, 1, -10)
	elseif string.sub(nm, -9) == "_benchtop" then
		basePrefix = string.sub(nm, 1, -10)
	elseif string.sub(nm, -5) == "_seat" then
		basePrefix = string.sub(nm, 1, -6)
	end

	if parent then
		-- 1. Prefer an exact matching backrest sibling (e.g. AtriumLounge_SofaSeat -> AtriumLounge_SofaBack)
		local bestDist = 6.5
		local backPos: Vector3? = nil
		for _, sib in ipairs(parent:GetChildren()) do
			if sib:IsA("BasePart") and sib ~= part then
				local sn = string.lower(sib.Name)
				local isExactBack = basePrefix ~= nil and string.find(sn, basePrefix, 1, true) == 1 and string.find(sn, "back", 1, true) ~= nil
				if isExactBack then
					local d = (sib.Position - part.Position).Magnitude
					if d < bestDist then
						bestDist = d
						backPos = sib.Position
					end
				end
			end
		end
		if not backPos then
			bestDist = 6.0
			for _, sib in ipairs(parent:GetChildren()) do
				if sib:IsA("BasePart") and sib ~= part and string.find(string.lower(sib.Name), "back", 1, true) then
					local d = (sib.Position - part.Position).Magnitude
					if d < bestDist then
						bestDist = d
						backPos = sib.Position
					end
				end
			end
		end
		if backPos then
			local away = Vector3.new(part.Position.X - backPos.X, 0, part.Position.Z - backPos.Z)
			if away.Magnitude > 0.08 then
				return away.Unit
			end
		end

		-- 2. For backrest-free benches (like Grand Piano bench), face toward nearest piano / keys / table!
		local bestTargetDist = 9.0
		local targetPos: Vector3? = nil
		for _, sib in ipairs(parent:GetChildren()) do
			if sib:IsA("BasePart") and sib ~= part then
				local sn = string.lower(sib.Name)
				if string.find(sn, "key", 1, true) or string.find(sn, "piano", 1, true) or string.find(sn, "table", 1, true) then
					local d = (sib.Position - part.Position).Magnitude
					if d < bestTargetDist then
						bestTargetDist = d
						targetPos = sib.Position
					end
				end
			end
		end
		if targetPos then
			local toward = Vector3.new(targetPos.X - part.Position.X, 0, targetPos.Z - part.Position.Z)
			if toward.Magnitude > 0.08 then
				return toward.Unit
			end
		end
	end

	-- Fallback: perpendicular to the longest horizontal axis
	if part.Size.Z > part.Size.X then
		return flatUnit(part.CFrame.RightVector)
	end
	return flatUnit(part.CFrame.LookVector)
end

local function computeChairFacing(part: BasePart): Vector3
	local parent = part.Parent
	local nm = string.lower(part.Name)
	local exactPrefix: string? = nil
	if string.sub(nm, -5) == "_seat" then
		exactPrefix = string.sub(nm, 1, -6)
	end

	if parent then
		-- 1. If a matching ChairBack / <prefix>_Back sibling is right next to this chair, face AWAY from its backrest!
		local bestBackDist = 3.2
		local backPos: Vector3? = nil
		if exactPrefix then
			for _, sib in ipairs(parent:GetChildren()) do
				if sib:IsA("BasePart") and sib ~= part then
					local sn = string.lower(sib.Name)
					if sn == exactPrefix .. "_back" then
						local d = (sib.Position - part.Position).Magnitude
						if d < bestBackDist then
							bestBackDist = d
							backPos = sib.Position
						end
					end
				end
			end
		end
		if not backPos then
			bestBackDist = 3.2
			for _, sib in ipairs(parent:GetChildren()) do
				if sib:IsA("BasePart") and sib ~= part then
					local sn = string.lower(sib.Name)
					if string.find(sn, "back", 1, true) then
						local d = (sib.Position - part.Position).Magnitude
						if d < bestBackDist then
							bestBackDist = d
							backPos = sib.Position
						end
					end
				end
			end
		end
		if backPos then
			local away = Vector3.new(part.Position.X - backPos.X, 0, part.Position.Z - backPos.Z)
			if away.Magnitude > 0.08 then
				return away.Unit
			end
		end

		-- 2. Otherwise face TOWARD the nearest Table / Counter sibling (perfect for FrontDiningPlaza chairs & stools!)
		local bestTableDist = 9.5
		local tablePos: Vector3? = nil
		for _, sib in ipairs(parent:GetChildren()) do
			if sib:IsA("BasePart") and sib ~= part then
				local sn = string.lower(sib.Name)
				if string.find(sn, "table", 1, true) or string.find(sn, "counter", 1, true) or string.find(sn, "piano", 1, true) then
					local d = (sib.Position - part.Position).Magnitude
					if d < bestTableDist then
						bestTableDist = d
						tablePos = sib.Position
					end
				end
			end
		end
		if tablePos then
			local toward = Vector3.new(tablePos.X - part.Position.X, 0, tablePos.Z - part.Position.Z)
			if toward.Magnitude > 0.08 then
				return toward.Unit
			end
		end
	end

	return flatUnit(part.CFrame.LookVector)
end

local function attachSitPrompt(seat: Seat, objectText: string): ()
	if seat:FindFirstChild("SitPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "SitPrompt"
	prompt.ActionText = "Sit"
	prompt.ObjectText = objectText
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 7.5
	prompt.RequiresLineOfSight = false
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.Parent = seat

	prompt.Triggered:Connect(function(player: Player)
		if seat.Occupant ~= nil then
			return
		end
		local ch = player.Character
		local hum = if ch then ch:FindFirstChildOfClass("Humanoid") else nil
		if hum and hum.Health > 0 and not hum.Sit then
			hum:UnequipTools()
			seat:Sit(hum)
		end
	end)

	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		prompt.Enabled = (seat.Occupant == nil)
	end)
end

local function createSittableSeat(seatCF: CFrame, objectText: string, sourcePart: BasePart): ()
	local folder = ensureSeatFolder()
	seatCount += 1
	local s = Instance.new("Seat")
	s.Name = "UniversalSeat_" .. tostring(seatCount)
	s.Size = Vector3.new(1.8, 0.3, 1.8)
	s.CFrame = seatCF
	s.Transparency = 1
	s.Anchored = true
	s.CanCollide = false
	s.CanQuery = false
	s.CanTouch = false
	s.CastShadow = false
	-- Disabled = true prevents accidental touch-sitting during combat or serving, while Seat:Sit(hum) via [E] works cleanly!
	s.Disabled = true
	s.Parent = folder

	attachSitPrompt(s, objectText)

	local list = partSeats[sourcePart]
	if not list then
		list = {}
		partSeats[sourcePart] = list
	end
	table.insert(list, s)

	-- Clean up automatically if the parent furniture is ever rebuilt or hidden (e.g., HQ Tier upgrade!)
	sourcePart.AncestryChanged:Connect(function(_, newParent)
		if newParent == nil then
			processedParts[sourcePart] = nil
			partSeats[sourcePart] = nil
			if s.Parent then
				s:Destroy()
			end
		end
	end)
	sourcePart:GetPropertyChangedSignal("Transparency"):Connect(function()
		if sourcePart.Transparency >= 0.98 and s.Parent then
			processedParts[sourcePart] = nil
			partSeats[sourcePart] = nil
			s:Destroy()
		end
	end)
end

local function tryWireSeatPart(inst: Instance): ()
	if not inst:IsA("BasePart") or processedParts[inst] then
		return
	end
	-- Native Roblox Seats (e.g. Lv.15 Sky Lounge barstools & cabana sofas): attach [E] Sit prompt directly!
	if inst:IsA("Seat") then
		if inst.Parent == seatFolder then
			return
		end
		processedParts[inst] = true
		local nmNative = string.lower(inst.Name)
		local nativeLabel = if string.find(nmNative, "sofa", 1, true)
			then "Lounge Sofa"
			elseif string.find(nmNative, "stool", 1, true) then "Sky Bar Stool"
			else "Restaurant Seat"
		attachSitPrompt(inst, nativeLabel)
		return
	end
	if inst:IsA("VehicleSeat") then
		return
	end
	-- Skip hidden legacy/retired parts so invisible hidden chairs never show phantom prompts
	if inst.Transparency >= 0.98 then
		return
	end

	local nm = string.lower(inst.Name)
	local pNm = if inst.Parent then string.lower(inst.Parent.Name) else ""

	-- Skip backrests, legs, stems, bases, armrests, pillars, frames, or signage
	if
		string.find(nm, "back", 1, true)
		or string.find(nm, "leg", 1, true)
		or string.find(nm, "stem", 1, true)
		or string.find(nm, "base", 1, true)
		or string.find(nm, "arm", 1, true)
		or string.find(nm, "frame", 1, true)
		or string.find(nm, "sign", 1, true)
	then
		return
	end

	-- 1. Wide Park / Central Park / Boulevard / Turf Benches, Lounge Sofas, Couches & Piano Benches
	local isBench = (string.find(nm, "benchseat", 1, true) ~= nil)
		or (string.find(nm, "benchtop", 1, true) ~= nil)
		or (nm == "seat" and string.find(pNm, "bench", 1, true) ~= nil)
	local isSofa = (string.find(nm, "sofaseat", 1, true) ~= nil)
		or (string.find(nm, "couchseat", 1, true) ~= nil)
		or (string.find(nm, "banquette", 1, true) ~= nil)
		or (string.find(nm, "loveseat", 1, true) ~= nil)
		or (string.find(nm, "settee", 1, true) ~= nil)
		or ((string.find(nm, "sofa", 1, true) ~= nil or string.find(nm, "couch", 1, true) ~= nil) and inst.Size.Y <= 1.2)

	if isBench or isSofa then
		processedParts[inst] = true
		local outward = computeMultiSeatOutward(inst)
		local longAxis: Vector3
		local longLen: number
		if inst.Size.X >= inst.Size.Z then
			longAxis = flatUnit(inst.CFrame.RightVector, outward:Cross(Vector3.yAxis))
			longLen = inst.Size.X
		else
			longAxis = flatUnit(inst.CFrame.LookVector, outward:Cross(Vector3.yAxis))
			longLen = inst.Size.Z
		end

		local topY = inst.Position.Y + inst.Size.Y * 0.5 + 0.14
		local label = if isSofa
			then "Lounge Sofa"
			elseif string.find(nm, "piano", 1, true) then "Piano Bench"
			else "Bench"

		if longLen < 3.8 then
			local pos = Vector3.new(inst.Position.X, topY, inst.Position.Z) + outward * 0.10
			createSittableSeat(CFrame.lookAt(pos, pos + outward), label, inst)
		elseif longLen >= 7.5 then
			-- 3 comfortable seats along wide luxury sofas (e.g. 8.8-stud Rear Atrium Velvet Sofa!)
			local lat = math.min(2.8, longLen * 0.30)
			for _, mult in ipairs({ -1, 0, 1 }) do
				local pos = Vector3.new(inst.Position.X, topY, inst.Position.Z) + longAxis * (mult * lat) + outward * 0.18
				createSittableSeat(CFrame.lookAt(pos, pos + outward), label, inst)
			end
		else
			-- 2 comfortable seats (left & right) on standard park benches / loveseats
			local lat = math.min(1.85, longLen * 0.27)
			for _, sign in ipairs({ -1, 1 }) do
				local pos = Vector3.new(inst.Position.X, topY, inst.Position.Z) + longAxis * (sign * lat) + outward * 0.15
				createSittableSeat(CFrame.lookAt(pos, pos + outward), label, inst)
			end
		end
		return
	end

	-- 2. ALL Restaurant Chairs (Starter InteriorFurniture, Upgraded HQ Tier 2-15 *_Seat, Outdoor Wood Pavilion ChairCushion,
	--    Patio Bistro ChairSeat, FrontDiningPlaza Chair, West Salon Lounge Chair, Bar Stools & VIP Private Booths!)
	local isChairFootprint = inst.Size.X <= 4.5 and inst.Size.Z <= 4.5 and inst.Size.Y <= 2.4
	local isDiningChair = (nm == "chair" and (string.find(pNm, "dining", 1, true) ~= nil or string.find(pNm, "plaza", 1, true) ~= nil or string.find(pNm, "bistro", 1, true) ~= nil))
		or (nm == "seat" and isChairFootprint)
		or (string.sub(nm, -5) == "_seat" and isChairFootprint)
		or (string.find(nm, "chairseat", 1, true) ~= nil)
		or (string.find(nm, "chaircushion", 1, true) ~= nil)
		or (nm == "barstoolcushion")
		or (string.find(nm, "vipseat", 1, true) ~= nil)
		or (string.find(nm, "stool", 1, true) ~= nil and inst.Size.Y <= 2.6)

	if isDiningChair then
		processedParts[inst] = true
		local facing = computeChairFacing(inst)
		local topY = inst.Position.Y + inst.Size.Y * 0.5 + 0.12
		local pos = Vector3.new(inst.Position.X, topY, inst.Position.Z)
		local label = if string.find(nm, "vip", 1, true)
			then "VIP Booth"
			elseif string.find(nm, "stool", 1, true) then "Bar Stool"
			elseif string.find(nm, "salon", 1, true) then "Lounge Chair"
			else "Restaurant Chair"
		createSittableSeat(CFrame.lookAt(pos, pos + facing), label, inst)
	end
end

local function clearSeatsForPart(part: BasePart): ()
	processedParts[part] = nil
	local list = partSeats[part]
	if list then
		for _, s in ipairs(list) do
			if s.Parent then
				s:Destroy()
			end
		end
		partSeats[part] = nil
	end
end

function SeatService.RefreshModel(root: Instance?, forceResync: boolean?): ()
	if not isRunning or not root or not root.Parent then
		return
	end
	if root:IsA("BasePart") then
		if forceResync then
			clearSeatsForPart(root)
		end
		tryWireSeatPart(root)
		return
	end
	for _, desc in ipairs(root:GetDescendants()) do
		if not isRunning then
			break
		end
		if forceResync and desc:IsA("BasePart") then
			clearSeatsForPart(desc)
		end
		tryWireSeatPart(desc)
	end
end

function SeatService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	local folder = ensureSeatFolder()
	folder:ClearAllChildren()
	table.clear(processedParts)
	table.clear(partSeats)
	seatCount = 0

	local map = Workspace:FindFirstChild("FoodEmpireMap")
	-- Enforce strict "no weapons/tools while sitting" on every player character (even if equipped right as they sit!)
	local function hookPlayerSitGuard(player: Player): ()
		local function hookChar(char: Model)
			local hum = char:WaitForChild("Humanoid", 8)
			if not hum or not hum:IsA("Humanoid") then
				return
			end
			hum:GetPropertyChangedSignal("Sit"):Connect(function()
				if hum.Sit then
					hum:UnequipTools()
				end
			end)
			char.ChildAdded:Connect(function(child: Instance)
				if child:IsA("Tool") and hum.Sit then
					task.defer(function()
						if hum.Parent and hum.Sit then
							hum:UnequipTools()
						end
					end)
				end
			end)
		end
		if player.Character then
			task.spawn(hookChar, player.Character)
		end
		player.CharacterAdded:Connect(hookChar)
	end
	for _, p in ipairs(Players:GetPlayers()) do
		hookPlayerSitGuard(p)
	end
	Players.PlayerAdded:Connect(hookPlayerSitGuard)

	if map then
		-- Clean up BoulevardProps FlowerPlanters that were placed directly on top of ParkBenches (16 exact overlaps!)
		local env = map:FindFirstChild("Environment")
		local polish = if env then env:FindFirstChild("Pass3_IslandPolish") else nil
		local bProps = if polish then polish:FindFirstChild("BoulevardProps") else nil
		if bProps then
			local benchCenters: { Vector3 } = {}
			for _, child in ipairs(bProps:GetChildren()) do
				if child.Name == "ParkBench" then
					local seat = child:FindFirstChild("Seat")
					if seat and seat:IsA("BasePart") then
						table.insert(benchCenters, seat.Position)
					end
				end
			end
			local removedPlanters = 0
			for _, child in ipairs(bProps:GetChildren()) do
				if child.Name == "FlowerPlanter" then
					local pos: Vector3? = nil
					if child:IsA("Model") then
						pos = child:GetPivot().Position
					elseif child:IsA("BasePart") then
						pos = child.Position
					end
					if pos then
						for _, bpPos in ipairs(benchCenters) do
							if (Vector3.new(pos.X, 0, pos.Z) - Vector3.new(bpPos.X, 0, bpPos.Z)).Magnitude < 5.5 then
								child:Destroy()
								removedPlanters += 1
								break
							end
						end
					end
				end
			end
			if removedPlanters > 0 then
				print(string.format("[Food Empire] SeatService removed %d overlapping FlowerPlanters colliding with street ParkBenches!", removedPlanters))
			end
		end

		-- Wire existing map seats cleanly in non-blocking chunks
		task.spawn(function()
			local descs = map:GetDescendants()
			for i, inst in ipairs(descs) do
				if not isRunning then break end
				tryWireSeatPart(inst)
				if i % 250 == 0 then
					task.wait()
				end
			end
			print(string.format("[Food Empire] SeatService active (%d sittable benches, sofas, restaurant chairs, stools & VIP booths ready)!", seatCount))
		end)

		-- Dynamically wire newly spawned Restaurant HQ expansions, Outdoor Wood Pavilions, VIP booths & Central Park Bistro chairs!
		descAddedConn = map.DescendantAdded:Connect(function(desc: Instance)
			if not isRunning then
				return
			end
			if desc:IsA("BasePart") then
				task.delay(0.15, function()
					if isRunning and desc.Parent then
						tryWireSeatPart(desc)
					end
				end)
			elseif desc:IsA("Folder") or desc:IsA("Model") then
				task.delay(0.20, function()
					if isRunning and desc.Parent then
						SeatService.RefreshModel(desc)
					end
				end)
			end
		end)
	end
end

function SeatService.Stop(): ()
	isRunning = false
	if descAddedConn then
		descAddedConn:Disconnect()
		descAddedConn = nil
	end
	if seatFolder then
		seatFolder:ClearAllChildren()
	end
	table.clear(processedParts)
	table.clear(partSeats)
	seatCount = 0
end

return SeatService
