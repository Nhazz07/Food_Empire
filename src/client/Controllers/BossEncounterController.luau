--!strict

-- BossEncounterController:
-- Cinematic Top-Center Boss Health Bar (with Trailing Gold Damage Drain Bar + Enraged Pulse),
-- Ground Threat Aura Ring VFX beneath active Bosses (Crimson Don, Mafia Capo, Rival Bosses,
-- Apex Mafia & Elite Samurai/Ninja Warlords), and Boss Elimination Loot Banners!

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AudioController = require("./AudioController")
local FeedbackController = require("./FeedbackController")

local BossEncounterController = {}

local BOSS_DETECT_RANGE = 225
local BOSS_TAGS = {
	"PenthouseBossUnit",
	"MafiaUnit",
	"RivalAIUnit",
	"ApexMafiaUnit",
	"RivalSamuraiUnit",
}

local C_OBS = Color3.fromRGB(12, 14, 21)
local C_CRIMSON = Color3.fromRGB(218, 42, 56)
local C_GOLD = Color3.fromRGB(246, 200, 82)
local C_BONE = Color3.fromRGB(244, 242, 236)
local C_ASH = Color3.fromRGB(168, 174, 190)

local initialized = false
local barFrame: Frame? = nil
local barStroke: UIStroke? = nil
local titleLbl: TextLabel? = nil
local metaLbl: TextLabel? = nil
local hpFill: Frame? = nil
local ghostFill: Frame? = nil
local hpTextLbl: TextLabel? = nil
local enragedBadge: TextLabel? = nil

local trackedBoss: Model? = nil
local trackedTitle = ""
local trackedGold = 220
local trackedRep = 45
local ghostFrac = 1.0
local announcedDeaths: { [Model]: boolean } = {}
local auraRingPart: Part? = nil
local scanAccum = 0.0

local function isQualifyingBoss(model: Model, tagName: string): boolean
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return false
	end
	if tagName == "PenthouseBossUnit" then
		return true
	end
	if model:GetAttribute("IsMafiaBoss") == true or model:GetAttribute("IsRivalBoss") == true then
		return true
	end
	if (tagName == "ApexMafiaUnit" or tagName == "RivalSamuraiUnit") and hum.MaxHealth >= 480 then
		return true
	end
	return false
end

local function getBossTitle(model: Model): string
	local t1 = model:GetAttribute("MafiaTitle")
	if typeof(t1) == "string" and t1 ~= "" then
		return string.upper(t1)
	end
	local t2 = model:GetAttribute("RivalTitle")
	if typeof(t2) == "string" and t2 ~= "" then
		return string.upper(t2)
	end
	return string.upper(model.Name)
end

local function ensureAuraRing(): Part
	if auraRingPart and auraRingPart.Parent then
		return auraRingPart
	end
	local ring = Instance.new("Part")
	ring.Name = "BossThreatAuraRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.Neon
	ring.Color = C_CRIMSON
	ring.Transparency = 0.55
	ring.Size = Vector3.new(0.14, 7.6, 7.6)
	ring.Parent = Workspace
	auraRingPart = ring
	return ring
end

local function hideAuraRing(): ()
	if auraRingPart and auraRingPart.Parent then
		auraRingPart.Transparency = 1
	end
end

local function findNearestActiveBoss(playerPos: Vector3): (Model?, number)
	local bestModel: Model? = nil
	local bestScore = math.huge
	local bestDist = math.huge

	for _, tagName in ipairs(BOSS_TAGS) do
		for _, inst in ipairs(CollectionService:GetTagged(tagName)) do
			if inst:IsA("Model") and inst.Parent then
				if isQualifyingBoss(inst, tagName) then
					local root = inst:FindFirstChild("HumanoidRootPart") or inst.PrimaryPart
					if root and root:IsA("BasePart") then
						local dist = (root.Position - playerPos).Magnitude
						if dist <= BOSS_DETECT_RANGE then
							-- Prioritize Penthouse Bosses & High-HP bosses slightly closer in score
							local bonus = if tagName == "PenthouseBossUnit" then -45 else 0
							local score = dist + bonus
							if score < bestScore then
								bestScore = score
								bestModel = inst
								bestDist = dist
							end
						end
					end
				end
			end
		end
	end

	return bestModel, bestDist
end

function BossEncounterController.Init(parentGui: ScreenGui): ()
	if initialized then
		return
	end
	initialized = true

	local existing = parentGui:FindFirstChild("CinematicBossBar")
	if existing then
		existing:Destroy()
	end

	local wrap = Instance.new("Frame")
	wrap.Name = "CinematicBossBar"
	wrap.AnchorPoint = Vector2.new(0.5, 0)
	wrap.Position = UDim2.new(0.5, 0, 0, 92)
	wrap.Size = UDim2.fromOffset(420, 48)
	wrap.BackgroundColor3 = C_OBS
	wrap.BackgroundTransparency = 0.08
	wrap.Visible = false
	wrap.ZIndex = 18
	wrap.Parent = parentGui
	barFrame = wrap

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 9)
	corner.Parent = wrap

	local stroke = Instance.new("UIStroke")
	stroke.Color = C_CRIMSON
	stroke.Thickness = 1.8
	stroke.Parent = wrap
	barStroke = stroke

	local tLbl = Instance.new("TextLabel")
	tLbl.Position = UDim2.fromOffset(12, 4)
	tLbl.Size = UDim2.new(0.66, -12, 0, 18)
	tLbl.BackgroundTransparency = 1
	tLbl.Font = Enum.Font.GothamBlack
	tLbl.TextXAlignment = Enum.TextXAlignment.Left
	tLbl.Text = "BOSS"
	tLbl.TextSize = 12
	tLbl.TextColor3 = C_GOLD
	tLbl.TextTruncate = Enum.TextTruncate.AtEnd
	tLbl.ZIndex = 19
	tLbl.Parent = wrap
	titleLbl = tLbl

	local mLbl = Instance.new("TextLabel")
	mLbl.Position = UDim2.new(0.66, 0, 0, 4)
	mLbl.Size = UDim2.new(0.34, -12, 0, 18)
	mLbl.BackgroundTransparency = 1
	mLbl.Font = Enum.Font.GothamBold
	mLbl.TextXAlignment = Enum.TextXAlignment.Right
	mLbl.Text = "0m  •  +220G"
	mLbl.TextSize = 10
	mLbl.TextColor3 = C_ASH
	mLbl.ZIndex = 19
	mLbl.Parent = wrap
	metaLbl = mLbl

	local bg = Instance.new("Frame")
	bg.Position = UDim2.fromOffset(12, 24)
	bg.Size = UDim2.new(1, -24, 0, 16)
	bg.BackgroundColor3 = Color3.fromRGB(22, 24, 34)
	bg.BorderSizePixel = 0
	bg.ClipsDescendants = true
	bg.ZIndex = 19
	bg.Parent = wrap
	Instance.new("UICorner", bg).CornerRadius = UDim.new(0, 5)

	-- Trailing Gold Damage Bar (smoothly drains behind Crimson HP bar on big hits!)
	local gFill = Instance.new("Frame")
	gFill.Name = "DamageGhostFill"
	gFill.Size = UDim2.fromScale(1, 1)
	gFill.BackgroundColor3 = C_GOLD
	gFill.BorderSizePixel = 0
	gFill.ZIndex = 20
	gFill.Parent = bg
	Instance.new("UICorner", gFill).CornerRadius = UDim.new(0, 5)
	ghostFill = gFill

	-- Live Crimson Health Fill
	local hFill = Instance.new("Frame")
	hFill.Name = "HealthFill"
	hFill.Size = UDim2.fromScale(1, 1)
	hFill.BackgroundColor3 = C_CRIMSON
	hFill.BorderSizePixel = 0
	hFill.ZIndex = 21
	hFill.Parent = bg
	Instance.new("UICorner", hFill).CornerRadius = UDim.new(0, 5)
	hpFill = hFill

	local hpLbl = Instance.new("TextLabel")
	hpLbl.Size = UDim2.fromScale(1, 1)
	hpLbl.BackgroundTransparency = 1
	hpLbl.Font = Enum.Font.GothamBlack
	hpLbl.Text = "1000 / 1000 HP"
	hpLbl.TextSize = 10
	hpLbl.TextColor3 = C_BONE
	hpLbl.TextStrokeTransparency = 0.25
	hpLbl.ZIndex = 22
	hpLbl.Parent = bg
	hpTextLbl = hpLbl

	local enr = Instance.new("TextLabel")
	enr.AnchorPoint = Vector2.new(1, 0.5)
	enr.Position = UDim2.new(1, -6, 0.5, 0)
	enr.Size = UDim2.fromOffset(72, 14)
	enr.BackgroundTransparency = 1
	enr.Font = Enum.Font.GothamBlack
	enr.TextXAlignment = Enum.TextXAlignment.Right
	enr.Text = "ENRAGED!"
	enr.TextSize = 9
	enr.TextColor3 = Color3.fromRGB(255, 224, 92)
	enr.Visible = false
	enr.ZIndex = 23
	enr.Parent = bg
	enragedBadge = enr

	RunService.Heartbeat:Connect(function(dt: number)
		local clampedDt = math.min(dt, 0.05)
		local lp = Players.LocalPlayer
		local char = lp.Character
		local pRoot = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if not pRoot or not pRoot:IsA("BasePart") then
			if barFrame then barFrame.Visible = false end
			hideAuraRing()
			return
		end

		-- Check if previously tracked boss was just defeated!
		if trackedBoss then
			local tHum = trackedBoss:FindFirstChildOfClass("Humanoid")
			local died = (not trackedBoss.Parent) or (tHum ~= nil and tHum.Health <= 0)
			if died and not announcedDeaths[trackedBoss] then
				announcedDeaths[trackedBoss] = true
				AudioController.PlayFanfare()
				FeedbackController.ShowRaidLootBanner(
					"BOSS ELIMINATED!",
					string.format("%s  •  +%dG & +%d REP", trackedTitle, trackedGold, trackedRep),
					C_GOLD
				)
				trackedBoss = nil
			end
		end

		scanAccum += clampedDt
		if scanAccum >= 0.22 then
			scanAccum = 0
			local nearest, _ = findNearestActiveBoss(pRoot.Position)
			if nearest ~= trackedBoss then
				trackedBoss = nearest
				if nearest then
					local nh = nearest:FindFirstChildOfClass("Humanoid")
					ghostFrac = if nh and nh.MaxHealth > 0 then math.clamp(nh.Health / nh.MaxHealth, 0, 1) else 1
					trackedTitle = getBossTitle(nearest)
					local bgAttr = nearest:GetAttribute("BountyGold")
					local brAttr = nearest:GetAttribute("BountyRep")
					trackedGold = if typeof(bgAttr) == "number" then math.floor(bgAttr) else 220
					trackedRep = if typeof(brAttr) == "number" then math.floor(brAttr) else 45
				end
			end
		end

		if not trackedBoss or not trackedBoss.Parent then
			if barFrame then barFrame.Visible = false end
			hideAuraRing()
			return
		end

		local bHum = trackedBoss:FindFirstChildOfClass("Humanoid")
		local bRoot = trackedBoss:FindFirstChild("HumanoidRootPart") or trackedBoss.PrimaryPart
		if not bHum or bHum.Health <= 0 or not bRoot or not bRoot:IsA("BasePart") then
			if barFrame then barFrame.Visible = false end
			hideAuraRing()
			return
		end

		local dist = (bRoot.Position - pRoot.Position).Magnitude
		if dist > (BOSS_DETECT_RANGE + 20) then
			if barFrame then barFrame.Visible = false end
			hideAuraRing()
			return
		end

		local frac = math.clamp(bHum.Health / math.max(1, bHum.MaxHealth), 0, 1)
		if ghostFrac < frac then
			ghostFrac = frac
		else
			ghostFrac += (frac - ghostFrac) * (1 - math.exp(-3.8 * clampedDt))
		end

		local isEnraged = (frac <= 0.35)
		local pulse = 0.5 + 0.5 * math.sin(os.clock() * (if isEnraged then 11 else 4.2))

		if barFrame then barFrame.Visible = true end
		if titleLbl then titleLbl.Text = trackedTitle end
		if metaLbl then
			metaLbl.Text = string.format("%dm  •  +%dG", math.floor(dist + 0.5), trackedGold)
		end
		if hpFill then
			hpFill.Size = UDim2.fromScale(frac, 1)
			hpFill.BackgroundColor3 = if isEnraged
				then C_CRIMSON:Lerp(Color3.fromRGB(255, 86, 56), pulse * 0.5)
				else C_CRIMSON
		end
		if ghostFill then
			ghostFill.Size = UDim2.fromScale(ghostFrac, 1)
		end
		if hpTextLbl then
			hpTextLbl.Text = string.format("%d / %d HP", math.ceil(bHum.Health), math.ceil(bHum.MaxHealth))
		end
		if enragedBadge then
			enragedBadge.Visible = isEnraged
		end
		if barStroke then
			barStroke.Color = if isEnraged then C_GOLD:Lerp(C_CRIMSON, pulse) else C_CRIMSON
		end

		-- Sleek Ground Boss Threat Aura Ring right beneath the active boss!
		local ring = ensureAuraRing()
		local ringDiam = (if isEnraged then 8.4 else 7.2) + pulse * 0.75
		ring.Size = Vector3.new(0.14, ringDiam, ringDiam)
		ring.Color = if isEnraged then Color3.fromRGB(255, 118, 42) else C_CRIMSON
		ring.Transparency = 0.52 - 0.16 * pulse
		local groundY = bRoot.Position.Y - (bHum.HipHeight + 0.75)
		ring.CFrame = CFrame.new(bRoot.Position.X, groundY, bRoot.Position.Z) * CFrame.Angles(0, 0, math.rad(90))
	end)
end

return BossEncounterController
