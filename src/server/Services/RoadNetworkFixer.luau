--!strict

-- RoadNetworkFixer: Repairs the city road network seams, roundabout edges, junction pads & curb z-fighting.
-- Idempotent: safe to call in Edit mode (to bake the fixes into the place) and at server start (DayNightService).

local RoadNetworkFixer = {}

local ROAD_TOP = 1.30
local PAINT_TOP = 1.38
local CURB_TOP = 1.64
local ASPHALT_COL = Color3.fromRGB(54, 58, 68)
local CURB_COL = Color3.fromRGB(164, 168, 176)
local ROUNDABOUT_RADIUS = 21.0
local RING_RADIUS = 21.9
local RING_THICKNESS = 1.9
local RING_HEIGHT = 0.46
local LEG_MARGIN = 1.8
local TWO_PI = 2 * math.pi

type LegLine = {
	Dir: Vector3,
	Right: Vector3,
	Offset: number,
	HalfLength: number,
	HalfWidth: number,
	NearS: number,
	FarS: number,
}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function halfHeightY(part: BasePart): number
	local cf = part.CFrame
	return 0.5 * (math.abs(cf.RightVector.Y) * part.Size.X + math.abs(cf.UpVector.Y) * part.Size.Y + math.abs(cf.LookVector.Y) * part.Size.Z)
end

local function getTop(part: BasePart): number
	return part.Position.Y + halfHeightY(part)
end

local function alignTop(part: BasePart, targetTop: number): ()
	local dy = targetTop - getTop(part)
	if math.abs(dy) > 0.0005 then
		part.CFrame = part.CFrame + Vector3.new(0, dy, 0)
	end
end

local function getLongAxisInfo(part: BasePart): (Vector3, number, number)
	local cf = part.CFrame
	local sx, sz = part.Size.X, part.Size.Z
	local dir: Vector3
	local halfLen: number
	local halfWid: number
	if sz >= sx then
		local lv = cf.LookVector
		dir = Vector3.new(lv.X, 0, lv.Z)
		halfLen = sz * 0.5
		halfWid = sx * 0.5
	else
		local rv = cf.RightVector
		dir = Vector3.new(rv.X, 0, rv.Z)
		halfLen = sx * 0.5
		halfWid = sz * 0.5
	end
	if dir.Magnitude < 1e-4 then
		return Vector3.new(1, 0, 0), halfLen, halfWid
	end
	return dir.Unit, halfLen, halfWid
end

local function makeLegLine(part: BasePart, cx: number, cz: number): LegLine
	local dir, halfLen, halfWid = getLongAxisInfo(part)
	local rel = Vector3.new(part.Position.X - cx, 0, part.Position.Z - cz)
	if rel:Dot(dir) < 0 then
		dir = -dir
	end
	local right = Vector3.new(dir.Z, 0, -dir.X)
	local along = rel:Dot(dir)
	local off = rel:Dot(right)
	return {
		Dir = dir,
		Right = right,
		Offset = off,
		HalfLength = halfLen,
		HalfWidth = halfWid,
		NearS = along - halfLen,
		FarS = along + halfLen,
	}
end

local function closestXZDistance(part: BasePart, cx: number, cz: number): number
	local inv = part.CFrame:Inverse()
	local lp = inv * Vector3.new(cx, part.Position.Y, cz)
	local qx = math.clamp(lp.X, -part.Size.X * 0.5, part.Size.X * 0.5)
	local qz = math.clamp(lp.Z, -part.Size.Z * 0.5, part.Size.Z * 0.5)
	local wp = part.CFrame * Vector3.new(qx, 0, qz)
	local dx, dz = wp.X - cx, wp.Z - cz
	return math.sqrt(dx * dx + dz * dz)
end

local function isLegLikeAsphalt(part: BasePart, cx: number, cz: number): (boolean, LegLine?)
	local n = part.Name
	if string.find(n, "Roundabout_Asphalt", 1, true) or string.find(n, "Junction", 1, true) or string.find(n, "BlendApron", 1, true) or string.find(n, "OuterJunction", 1, true) then
		return false, nil
	end
	local leg = makeLegLine(part, cx, cz)
	if leg.FarS < 6 then
		return false, nil
	end
	if leg.HalfLength < 12 then
		return false, nil
	end
	-- The leg's centerline must pass close to the circle, and its near end must be near the circle rim.
	if math.abs(leg.Offset) > leg.HalfWidth + 3.5 then
		return false, nil
	end
	if leg.NearS > 30 or leg.NearS < -leg.HalfLength - 8 then
		return false, nil
	end
	return true, leg
end

-- Returns the angular interval [a1, a2] (radians, atan2(z, x) convention) of the roundabout rim occupied by a leg.
local function legGapInterval(leg: LegLine, margin: number?): (number, number)
	local R = RING_RADIUS
	local m = if margin ~= nil then margin else LEG_MARGIN
	local cA = math.clamp(leg.Offset - leg.HalfWidth - m, -R * 0.985, R * 0.985)
	local cB = math.clamp(leg.Offset + leg.HalfWidth + m, -R * 0.985, R * 0.985)
	local theta = math.atan2(leg.Dir.Z, leg.Dir.X)
	local a1 = theta - math.asin(cB / R)
	local a2 = theta - math.asin(cA / R)
	return a1, a2
end

-- Returns the overlap interval of two angular intervals on the circle, or nil when they do not overlap.
local function overlapIntervals(a1: number, a2: number, b1: number, b2: number): (number?, number?)
	local function normCenterHalf(a: number, b: number): (number, number)
		local c = ((a + b) * 0.5) % TWO_PI
		local h = math.abs(b - a) * 0.5
		return c, h
	end
	local ca, ha = normCenterHalf(a1, a2)
	local cb, hb = normCenterHalf(b1, b2)
	local diff = (ca - cb) % TWO_PI
	if diff > math.pi then
		diff -= TWO_PI
	end
	local left = math.max(-ha, diff - hb)
	local right = math.min(ha, diff + hb)
	if right - left <= 0.02 then
		return nil, nil
	end
	local mid = cb + (left + right) * 0.5
	return mid - (right - left) * 0.5, mid + (right - left) * 0.5
end

-- Complement of a union of gap intervals on the circle -> exposed arc intervals to line with curbs.
local function buildExposedArcs(gaps: { { number } }): { { number } }
	if #gaps == 0 then
		return { { 0, TWO_PI } }
	end
	local pieces: { { number } } = {}
	for _, g in ipairs(gaps) do
		local a, b = g[1], g[2]
		local center = (a + b) * 0.5
		local half = (b - a) * 0.5
		center = center % TWO_PI
		local s, e = center - half, center + half
		if s < 0 then
			table.insert(pieces, { s + TWO_PI, TWO_PI })
			table.insert(pieces, { 0, e })
		elseif e > TWO_PI then
			table.insert(pieces, { s, TWO_PI })
			table.insert(pieces, { 0, e - TWO_PI })
		else
			table.insert(pieces, { s, e })
		end
	end
	table.sort(pieces, function(x, y)
		return x[1] < y[1]
	end)
	local merged: { { number } } = {}
	for _, iv in ipairs(pieces) do
		local last = merged[#merged]
		if last and iv[1] <= last[2] + 0.002 then
			last[2] = math.max(last[2], iv[2])
		else
			table.insert(merged, { iv[1], iv[2] })
		end
	end
	local arcs: { { number } } = {}
	for i = 1, #merged do
		local curEnd = merged[i][2]
		local nextStart = if i == #merged then merged[1][1] + TWO_PI else merged[i + 1][1]
		if nextStart - curEnd > 0.035 then
			table.insert(arcs, { curEnd, nextStart })
		end
	end
	return arcs
end

local function makeArcCurb(parent: Instance, cx: number, cz: number, a0: number, a1: number): number
	local sweep = a1 - a0
	if sweep < 0.04 then
		return 0
	end
	local maxStep = math.rad(4.5)
	local segs = math.max(1, math.ceil(sweep / maxStep))
	local step = sweep / segs
	local yBase = CURB_TOP - RING_HEIGHT * 0.5
	local chord = 2 * RING_RADIUS * math.sin(step * 0.5) + 0.14
	for i = 1, segs do
		local mid = a0 + step * (i - 0.5)
		local pos = Vector3.new(cx + math.cos(mid) * RING_RADIUS, yBase, cz + math.sin(mid) * RING_RADIUS)
		local tangent = Vector3.new(-math.sin(mid), 0, math.cos(mid))
		local p = Instance.new("Part")
		p.Name = "FixCurbArc"
		p.Size = Vector3.new(RING_THICKNESS, RING_HEIGHT, chord)
		p.CFrame = CFrame.lookAt(pos, pos + tangent)
		p.Anchored = true
		p.CanCollide = false
		p.CastShadow = false
		p.Material = Enum.Material.Concrete
		p.Color = CURB_COL
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = parent
	end
	return segs
end

local function buildArcsFromGaps(parent: Instance, cx: number, cz: number, gaps: { { number } }): number
	local arcs = buildExposedArcs(gaps)
	local total = 0
	for _, arc in ipairs(arcs) do
		total += makeArcCurb(parent, cx, cz, arc[1], arc[2])
	end
	return total
end

local function isRoadAsphalt(d: Instance): boolean
	if not d:IsA("BasePart") then
		return false
	end
	if d.Material == Enum.Material.Asphalt then
		return true
	end
	local n = d.Name
	return string.find(n, "Asphalt", 1, true) ~= nil or string.find(n, "Junction", 1, true) ~= nil
end

local function normalizeRoadAsphalt(roads: Instance): number
	local count = 0
	for _, d in ipairs(roads:GetDescendants()) do
		if d:IsA("BasePart") and isRoadAsphalt(d) then
			d.Color = ASPHALT_COL
			d.Material = Enum.Material.Asphalt
			d.TopSurface = Enum.SurfaceType.Smooth
			d.BottomSurface = Enum.SurfaceType.Smooth
			alignTop(d, ROAD_TOP)
			count += 1
		end
	end
	return count
end

local function raiseRoadPaint(map: Instance): number
	local count = 0
	for _, d in ipairs(map:GetDescendants()) do
		if d:IsA("BasePart") and d.Material ~= Enum.Material.Asphalt then
			local n = d.Name
			local isPaint = string.find(n, "Dash", 1, true) ~= nil
				or string.find(n, "XWalk", 1, true) ~= nil
				or n == "Crosswalk"
				or string.find(n, "CrosswalkStripe", 1, true) ~= nil
				or string.find(n, "StopBar", 1, true) ~= nil
			if isPaint then
				local top = getTop(d)
				if top >= 1.25 and top <= 1.45 then
					alignTop(d, PAINT_TOP)
					count += 1
				end
			end
		end
	end
	return count
end

local function raiseCurbs(map: Instance): number
	local count = 0
	for _, d in ipairs(map:GetDescendants()) do
		if d:IsA("BasePart") then
			local lname = string.lower(d.Name)
			if string.find(lname, "curb", 1, true) ~= nil and not string.find(lname, "thresholdcurb", 1, true) and not string.find(lname, "curbpatch", 1, true) then
				local top = getTop(d)
				if top >= 1.46 and top <= 1.63 then
					alignTop(d, CURB_TOP)
					count += 1
				end
			end
		end
	end
	return count
end

local function normalizeSidewalkOverlays(map: Instance): number
	local count = 0
	for _, d in ipairs(map:GetDescendants()) do
		if d:IsA("BasePart") then
			local top = getTop(d)
			if d.Name == "NodeSidewalkDeck" then
				alignTop(d, 1.44)
				count += 1
			elseif d.Material == Enum.Material.Cobblestone and top >= 1.49 and top <= 1.58 then
				alignTop(d, 1.60)
				count += 1
			elseif string.find(d.Name, "TurfEdge", 1, true) ~= nil and top >= 1.55 and top <= 1.67 and d.Size.Y <= 0.3 then
				-- Keep the colored turf edge strip slightly above the curbs while keeping its base on the sidewalk.
				local half = halfHeightY(d)
				local bottom = d.Position.Y - half
				local newTop = 1.72
				if newTop - bottom > 0.08 then
					local newH = newTop - bottom
					d.Size = Vector3.new(d.Size.X, newH, d.Size.Z)
					d.Position = Vector3.new(d.Position.X, bottom + newH * 0.5, d.Position.Z)
					count += 1
				end
			elseif string.find(d.Name, "Roundabout_Island", 1, true) ~= nil and top < 1.44 then
				alignTop(d, 1.44)
				count += 1
			end
		end
	end
	return count
end

local function removeSeamPads(roads: Instance): number
	local removed = 0
	local fb = roads:FindFirstChild("FlankingBypassHighways")
	if fb then
		for _, c in ipairs(fb:GetChildren()) do
			if string.find(c.Name, "BlendApron", 1, true) ~= nil then
				c:Destroy()
				removed += 1
			end
		end
	end
	for _, c in ipairs(roads:GetChildren()) do
		if string.match(c.Name, "^OuterJunction_%d+$") then
			c:Destroy()
			removed += 1
		end
	end
	return removed
end

local function trimNearCurbs(scanRoots: { Instance }, curbs: { BasePart }, cx: number, cz: number, legs: { LegLine }, targetS: number): number
	local adjusted: { [BasePart]: boolean } = {}
	local count = 0
	for _, leg in ipairs(legs) do
		for _, curb in ipairs(curbs) do
			if not adjusted[curb] and curb.Parent then
				local cDir, cHalfLen, cHalfWid = getLongAxisInfo(curb)
				local par = math.abs(cDir:Dot(leg.Dir))
				if par > 0.985 then
					local rel = Vector3.new(curb.Position.X - cx, 0, curb.Position.Z - cz)
					local cOff = rel:Dot(leg.Right)
					local edgeOff = math.abs(cOff - leg.Offset)
					if edgeOff >= leg.HalfWidth - 1.0 and edgeOff <= leg.HalfWidth + 3.6 then
						local along = rel:Dot(leg.Dir)
						local len = cHalfLen * 2
						local sNear = along - cHalfLen
						local sFar = along + cHalfLen
						if sNear > 2 and sNear < 32 and (sFar - sNear) > 18 then
							local delta = targetS - sNear
							local newLen = len - delta
							if newLen > 4 then
								local longAxisIsZ = curb.Size.Z >= curb.Size.X
								if longAxisIsZ then
									curb.Size = Vector3.new(curb.Size.X, curb.Size.Y, newLen)
								else
									curb.Size = Vector3.new(newLen, curb.Size.Y, curb.Size.Z)
								end
								curb.CFrame = curb.CFrame + leg.Dir * (delta * 0.5)
								adjusted[curb] = true
								count += 1
							end
						end
					end
				end
			end
		end
	end
	-- mark scan roots as used to keep API explicit
	local _ = scanRoots
	return count
end

local function getNearCurbEndpoints(leg: LegLine, curbs: { BasePart }, cx: number, cz: number): { Vector3 }
	local pts: { Vector3 } = {}
	local center = Vector3.new(cx, 0, cz)
	for _, curb in ipairs(curbs) do
		if curb.Parent then
			local cDir, cHalfLen, _ = getLongAxisInfo(curb)
			if math.abs(cDir:Dot(leg.Dir)) > 0.985 then
				local rel = Vector3.new(curb.Position.X - cx, 0, curb.Position.Z - cz)
				local cOff = rel:Dot(leg.Right)
				local edgeOff = math.abs(cOff - leg.Offset)
				if edgeOff >= leg.HalfWidth - 0.6 and edgeOff <= leg.HalfWidth + 3.6 then
					local base = Vector3.new(curb.Position.X, 0, curb.Position.Z)
					local p1 = base + cDir * cHalfLen
					local p2 = base - cDir * cHalfLen
					local d1 = (p1 - center).Magnitude
					local d2 = (p2 - center).Magnitude
					table.insert(pts, if d1 <= d2 then p1 else p2)
				end
			end
		end
	end
	return pts
end

local function getFlankCurbs(roads: Instance, model: Instance): { BasePart }
	local curbs: { BasePart } = {}
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and string.find(string.lower(d.Name), "curb", 1, true) ~= nil then
			table.insert(curbs, d)
		end
	end
	local cfr = roads:FindFirstChild("CornerFlankRoads")
	if cfr then
		for _, d in ipairs(cfr:GetDescendants()) do
			if d:IsA("BasePart") and string.find(string.lower(d.Name), "curb", 1, true) ~= nil then
				table.insert(curbs, d)
			end
		end
	end
	return curbs
end

local function fixFlankRoundabouts(roads: Instance, arcFolder: Folder): (number, number, number)
	local fb = roads:FindFirstChild("FlankingBypassHighways")
	local cfr = roads:FindFirstChild("CornerFlankRoads")
	if not fb or not cfr then
		return 0, 0, 0
	end
	local crossAsphalts: { BasePart } = {}
	for _, d in ipairs(cfr:GetDescendants()) do
		if d:IsA("BasePart") and (d.Material == Enum.Material.Asphalt or string.find(d.Name, "Asphalt", 1, true) ~= nil) then
			table.insert(crossAsphalts, d)
		end
	end
	local arcsBuilt = 0
	local curbsTrimmed = 0
	local wedgeHits = 0
	for _, model in ipairs(fb:GetChildren()) do
		if model:IsA("Model") then
			local disc = model:FindFirstChild("FlankRoundabout_Asphalt")
			if disc and disc:IsA("BasePart") then
				local cx, cz = disc.Position.X, disc.Position.Z
				local legs: { LegLine } = {}
				local crossLegs: { LegLine } = {}
				local gaps: { { number } } = {}
				local function addLeg(part: BasePart, isCross: boolean)
					local ok, leg = isLegLikeAsphalt(part, cx, cz)
					if ok and leg then
						table.insert(legs, leg)
						if isCross then
							table.insert(crossLegs, leg)
						end
						local a1, a2 = legGapInterval(leg)
						table.insert(gaps, { a1, a2 })
					end
				end
				for _, nm in ipairs({ "LegBase_Asphalt", "LegOuter_Asphalt" }) do
					local legPart = model:FindFirstChild(nm)
					if legPart and legPart:IsA("BasePart") then
						addLeg(legPart, false)
					end
				end
				for _, part in ipairs(crossAsphalts) do
					if closestXZDistance(part, cx, cz) <= 29 then
						addLeg(part, true)
					end
				end
				local sub = Instance.new("Folder")
				sub.Name = model.Name
				sub.Parent = arcFolder
				arcsBuilt += buildArcsFromGaps(sub, cx, cz, gaps)
				local curbs = getFlankCurbs(roads, model)
				curbsTrimmed += trimNearCurbs({ model, cfr }, curbs, cx, cz, legs, 19.7)
				-- Close the tiny grass sliver at the corner where the two perpendicular cross-street curbs meet
				-- with a rounded concrete curb bullnose.
				if #crossLegs >= 2 then
					local ptsA = getNearCurbEndpoints(crossLegs[1], curbs, cx, cz)
					local ptsB = getNearCurbEndpoints(crossLegs[2], curbs, cx, cz)
					local bestD, bestMid = math.huge, nil :: Vector3?
					for _, a in ipairs(ptsA) do
						for _, b in ipairs(ptsB) do
							local d = (a - b).Magnitude
							if d < bestD then
								bestD = d
								bestMid = (a + b) * 0.5
							end
						end
					end
					if bestMid and bestD < 12 then
						local r = math.clamp(bestD * 0.45 + 1.6, 2.2, 3.2)
						local p = Instance.new("Part")
						p.Name = "FixCurbCorner"
						p.Shape = Enum.PartType.Cylinder
						p.Size = Vector3.new(0.5, r * 2, r * 2)
						p.CFrame = CFrame.new(bestMid.X, CURB_TOP - 0.25, bestMid.Z) * CFrame.Angles(0, 0, math.rad(90))
						p.Anchored = true
						p.CanCollide = false
						p.CastShadow = false
						p.Material = Enum.Material.Concrete
						p.Color = CURB_COL
						p.TopSurface = Enum.SurfaceType.Smooth
						p.BottomSurface = Enum.SurfaceType.Smooth
						p.Parent = sub
						wedgeHits += 1
					end
				end
			end
		end
	end
	return arcsBuilt, curbsTrimmed, wedgeHits
end

local function hasExistingRoundaboutArcs(roads: Instance, map: Instance, cx: number, cz: number): boolean
	for _, root in ipairs({ roads, map }) do
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("BasePart") and string.find(d.Name, "Roundabout_CurbArc", 1, true) ~= nil then
				local dx = d.Position.X - cx
				local dz = d.Position.Z - cz
				if dx * dx + dz * dz < 28 * 28 then
					return true
				end
			end
		end
	end
	return false
end

local function fixTerritoryRoundabouts(roads: Instance, map: Instance, arcFolder: Folder): (number, number)
	local asphalts: { BasePart } = {}
	for _, d in ipairs(roads:GetDescendants()) do
		if d:IsA("BasePart") and (d.Material == Enum.Material.Asphalt or string.find(d.Name, "Asphalt", 1, true) ~= nil) then
			table.insert(asphalts, d)
		end
	end
	local arcsBuilt = 0
	local curbsTrimmed = 0
	for _, d in ipairs(asphalts) do
		local nm = d.Name
		if string.find(nm, "MidRoundabout_Asphalt", 1, true) ~= nil or string.find(nm, "InnerRoundabout_Asphalt", 1, true) ~= nil or string.find(nm, "CornerRoundabout_Asphalt", 1, true) ~= nil then
			local cx, cz = d.Position.X, d.Position.Z
			local isMid = string.find(nm, "MidRoundabout", 1, true) ~= nil
			-- Inner & Corner roundabouts already have block-built CurbArc rings; only add ours where none exist.
			if isMid or not hasExistingRoundaboutArcs(roads, map, cx, cz) then
				local legs: { LegLine } = {}
				local gaps: { { number } } = {}
				for _, part in ipairs(asphalts) do
					if part ~= d and not part:IsDescendantOf(arcFolder) then
						if closestXZDistance(part, cx, cz) <= 29 then
							local ok, leg = isLegLikeAsphalt(part, cx, cz)
							if ok and leg then
								table.insert(legs, leg)
								local a1, a2 = legGapInterval(leg)
								table.insert(gaps, { a1, a2 })
							end
						end
					end
				end
				if #legs > 0 then
					local sub = Instance.new("Folder")
					local model = d:FindFirstAncestorOfClass("Model")
					sub.Name = (model and model.Name or "Mid") .. "_" .. tostring(math.floor(cx)) .. "_" .. tostring(math.floor(cz))
					sub.Parent = arcFolder
					arcsBuilt += buildArcsFromGaps(sub, cx, cz, gaps)
					if isMid then
						local curbs: { BasePart } = {}
						local modelRoot = model or roads
						for _, c in ipairs(modelRoot:GetDescendants()) do
							if c:IsA("BasePart") and string.find(string.lower(c.Name), "curb", 1, true) ~= nil then
								table.insert(curbs, c)
							end
						end
						curbsTrimmed += trimNearCurbs({ modelRoot }, curbs, cx, cz, legs, 19.7)
					end
				end
			end
		end
	end
	return arcsBuilt, curbsTrimmed
end

function RoadNetworkFixer.Apply(): { [string]: number }
	local stats = { Asphalt = 0, Paint = 0, Curbs = 0, Overlays = 0, Removed = 0, Arcs = 0, Trimmed = 0 }
	local map = workspace:FindFirstChild("FoodEmpireMap")
	if not map then
		return stats
	end
	local roads = map:FindFirstChild("Roads")
	if not roads then
		return stats
	end

	local oldFix = roads:FindFirstChild("RoadFix_RoundaboutCurbs")
	if oldFix then
		oldFix:Destroy()
	end
	local arcFolder = Instance.new("Folder")
	arcFolder.Name = "RoadFix_RoundaboutCurbs"
	arcFolder.Parent = roads

	stats.Removed = removeSeamPads(roads)
	stats.Asphalt = normalizeRoadAsphalt(roads)
	stats.Paint = raiseRoadPaint(map)
	stats.Curbs = raiseCurbs(map)
	stats.Overlays = normalizeSidewalkOverlays(map)

	local flankArcs, flankTrim, flankWedges = fixFlankRoundabouts(roads, arcFolder)
	local territoryArcs, territoryTrim = fixTerritoryRoundabouts(roads, map, arcFolder)
	stats.Arcs = flankArcs + territoryArcs
	stats.Trimmed = flankTrim + territoryTrim
	stats.Wedges = flankWedges

	if #arcFolder:GetChildren() == 0 then
		arcFolder:Destroy()
	end
	return stats
end

return RoadNetworkFixer
