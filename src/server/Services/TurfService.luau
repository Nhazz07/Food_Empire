--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TurfConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("TurfConfig")
)
local MafiaVisualBuilder = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("MafiaVisualBuilder")
)
local BaseService = require("./BaseService")
local PlayerDataService = require("./PlayerDataService")
local BlackMarketService = require("./BlackMarketService")
local MonetizationService = require("./MonetizationService")
local CombatLockService = require("./CombatLockService")
local WarehouseService = require("./WarehouseService")
local TaskService = require("./TaskService")

export type BlockStatus = "Controlled" | "Contested" | "Capturing"

export type TurfBlockState = {
	Id: string,
	Spec: TurfConfig.TurfBlockSpec,
	Owner: string,
	Status: BlockStatus,
	CapturingFaction: string?,
	CaptureProgress: number,
	UnderAttackUntil: number,
	AttackerName: string?,
	DefendersAlive: number,
	HiredGuardQuota: number,
	RaidEscalation: number,
}

type TurfAgent = {
	Kind: "Mafia" | "PlayerGuard" | "MafiaRaider",
	FactionId: string,
	HomeBlockId: string,
	TargetBlockId: string,
	IsBoss: boolean,
	GuardLevel: number,
	RaidTier: number,
	BladeStyle: ("Ninja" | "Samurai")?,
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	PatrolPoints: { Vector3 },
	PatrolIndex: number,
	LastAttackAt: number,
	AlertedUntil: number,
	OwnerUserId: number?,
}

type ActiveRaid = {
	TargetBlockId: string,
	MafiaFactionId: string,
	OwnerFaction: string,
	Raiders: { TurfAgent },
	RaidTier: number,
	StartedAt: number,
}

export type TurfChangedCallback = () -> ()

local TurfService = {}

local CAPTURE_TICK = 0.25
local AI_TICK = 0.75
local INCOME_INTERVAL = 20
local RAID_INTERVAL = 56
local GARRISON_RESPAWN_DELAY = 22
local EXTRA_UNIT_SPEED_BONUS = 0.25
local DECAY_PER_SECOND = 0.18
local VAULT_COOLDOWN = 45
local KIOSK_COOLDOWN = 20
local MAX_BLOCK_GUARD_UPGRADES = TurfConfig.MAX_BLOCK_GUARD_UPGRADES
local MAX_RAID_ESCALATION = TurfConfig.MAX_RAID_ESCALATION
local RAID_ESCALATION_HP_STEP = 0.15
local RAID_ESCALATION_DMG_STEP = 0.12
local RAID_ESCALATION_SPEED_STEP = 0.6
local PLAYER_GUARD_NPC_DAMAGE_MULT = 1.5
local PLAYER_GUARD_RETALIATION_RANGE = 135
local PLAYER_GUARD_REGEN_IDLE_SEC = 6
local PLAYER_GUARD_REGEN_PCT_PER_TICK = 0.04
local TURF_STOCK_MIN = 10
local TURF_STOCK_MAX = 70
local STREAM_SPAWN_RADIUS = 265
local STREAM_DESPAWN_RADIUS = 335

local isRunning = false
local blockStates: { [string]: TurfBlockState } = {}
local blockHibernated: { [string]: boolean } = {}
local blockColorParts: { [string]: { BasePart } } = {}
local blockBillboards: { [string]: BillboardGui } = {}
local blockZones: { [string]: BasePart } = {}

local npcFolder: Folder? = nil
local activeAgents: { TurfAgent } = {}
local activeRaids: { ActiveRaid } = {}
local lastGuardDiedAt: { [string]: number } = {}
local vaultCooldowns: { [string]: number } = {} -- key: userId .. "_" .. blockId
local kioskCooldowns: { [number]: number } = {}

local listeners: { TurfChangedCallback } = {}
local conns: { RBXScriptConnection } = {}
local captureThread: thread? = nil
local aiThread: thread? = nil
local economyThread: thread? = nil
local unsubBase: (() -> ())? = nil
local unsubBaseReleased: (() -> ())? = nil
local unsubProfile: (() -> ())? = nil
local lastBroadcastAt = 0

local function sendToast(player: Player, msg: string): ()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local ev = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
	if ev and ev:IsA("RemoteEvent") then
		ev:FireClient(player, msg)
	end
end

local function broadcastToast(msg: string): ()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local ev = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
	if ev and ev:IsA("RemoteEvent") then
		ev:FireAllClients(msg)
	end
end

local function notifyChanged(force: boolean?): ()
	local now = os.clock()
	if not force and (now - lastBroadcastAt) < 0.35 then
		return
	end
	lastBroadcastAt = now
	for _, cb in ipairs(listeners) do
		task.spawn(cb)
	end
end

function TurfService.OnTurfChanged(cb: TurfChangedCallback): () -> ()
	table.insert(listeners, cb)
	return function()
		local idx = table.find(listeners, cb)
		if idx then
			table.remove(listeners, idx)
		end
	end
end

local function getPlayersFromFaction(factionId: string): { Player }
	return BaseService.GetPlayersForFaction(factionId)
end

local function getPlayerFromFaction(factionId: string): Player?
	local list = BaseService.GetPlayersForFaction(factionId)
	return list[1]
end

local function getPlayerOwnGuardLevel(player: Player): number
	local prof = PlayerDataService.GetProfile(player)
	return math.clamp(math.floor(prof.TurfGuardLevel or 1), 1, TurfConfig.MAX_GUARD_LEVEL)
end

local function getFactionGuardLevel(factionId: string): number
	if TurfConfig.IsMafiaFaction(factionId) then
		return 1
	end
	local best = 1
	for _, p in ipairs(getPlayersFromFaction(factionId)) do
		local lv = getPlayerOwnGuardLevel(p)
		if lv > best then
			best = lv
		end
	end
	return best
end

local function getPlayerSmallTurfGuardTier(player: Player): number
	return math.clamp(PlayerDataService.GetSmallTurfGuardTier(player), 0, MAX_BLOCK_GUARD_UPGRADES)
end

local function getPlayerBigTurfGuardTier(player: Player): number
	return math.clamp(PlayerDataService.GetBigTurfGuardTier(player), 0, MAX_BLOCK_GUARD_UPGRADES)
end

local function getFactionSmallTurfGuardTier(factionId: string): number
	if TurfConfig.IsMafiaFaction(factionId) then
		return 0
	end
	local best = 0
	for _, p in ipairs(getPlayersFromFaction(factionId)) do
		local tier = getPlayerSmallTurfGuardTier(p)
		if tier > best then
			best = tier
		end
	end
	return best
end

local function getFactionBigTurfGuardTier(factionId: string): number
	if TurfConfig.IsMafiaFaction(factionId) then
		return 0
	end
	local best = 0
	for _, p in ipairs(getPlayersFromFaction(factionId)) do
		local tier = getPlayerBigTurfGuardTier(p)
		if tier > best then
			best = tier
		end
	end
	return best
end

local function getFactionBlockGuardQuota(factionId: string, blockId: string): number
	if TurfConfig.IsMafiaFaction(factionId) then
		return 0
	end
	local st = blockStates[blockId]
	local isMini = if st then (st.Spec.IsMiniOutpost == true) else false
	return if isMini then getFactionSmallTurfGuardTier(factionId) else getFactionBigTurfGuardTier(factionId)
end

local function formatPlayerGuardTitle(factionId: string, isBoss: boolean, guardLevel: number): string
	local roleLabel = if isBoss then "TURF BODYGUARD" else "GUARD"
	return string.format("%s %s [LV.%d]", TurfConfig.GetFactionDisplayName(factionId), roleLabel, guardLevel)
end

local function applyGuardLevelToAgent(agent: TurfAgent, newLevel: number): ()
	if agent.Kind ~= "PlayerGuard" or not agent.Model.Parent or agent.Humanoid.Health <= 0 then
		return
	end
	local spec = TurfConfig.GetGuardUpgradeSpec(newLevel)
	agent.GuardLevel = spec.Level

	local newMaxHp = if agent.IsBoss then spec.EliteHP else spec.StandardHP
	local oldMaxHp = agent.Humanoid.MaxHealth
	local hpGain = math.max(0, newMaxHp - oldMaxHp)
	agent.Humanoid.MaxHealth = newMaxHp
	agent.Humanoid.Health = math.min(newMaxHp, agent.Humanoid.Health + hpGain)

	local newTitle = formatPlayerGuardTitle(agent.FactionId, agent.IsBoss, spec.Level)
	agent.Model:SetAttribute("TurfGuardLevel", spec.Level)
	agent.Model:SetAttribute("MafiaTitle", newTitle)

	local head = agent.Model:FindFirstChild("Head")
	local bb = if head then head:FindFirstChild("TurfAgentTag") else nil
	if bb and bb:IsA("BillboardGui") then
		local titleLbl = bb:FindFirstChild("TitleLabel")
		if titleLbl and titleLbl:IsA("TextLabel") then
			titleLbl.Text = newTitle
			titleLbl.TextColor3 = if spec.Level >= TurfConfig.MAX_GUARD_LEVEL
				then Color3.fromRGB(255, 224, 128)
				else Color3.fromRGB(192, 232, 204)
			local stroke = titleLbl:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Color = if spec.Level >= TurfConfig.MAX_GUARD_LEVEL
					then Color3.fromRGB(242, 196, 72)
					else TurfConfig.ResolveFactionColor(agent.FactionId)
				stroke.Thickness = if spec.Level >= TurfConfig.MAX_GUARD_LEVEL then 1.6 else 1.2
			end
		end
		local hpBg = bb:FindFirstChild("HPBarBg")
		if hpBg then
			local hpFill = hpBg:FindFirstChild("HPFill")
			local hpText = hpBg:FindFirstChild("HPText")
			local cur = math.max(0, math.ceil(agent.Humanoid.Health))
			local maxH = math.max(1, math.ceil(agent.Humanoid.MaxHealth))
			if hpFill and hpFill:IsA("Frame") then
				hpFill.Size = UDim2.fromScale(math.clamp(agent.Humanoid.Health / maxH, 0, 1), 1)
			end
			if hpText and hpText:IsA("TextLabel") then
				hpText.Text = string.format("%d / %d HP", cur, maxH)
			end
		end
	end
end

local function syncFactionGuardStats(factionId: string): ()
	if TurfConfig.IsMafiaFaction(factionId) then
		return
	end
	local targetLevel = getFactionGuardLevel(factionId)
	for _, a in ipairs(activeAgents) do
		if a.Kind == "PlayerGuard" and a.FactionId == factionId and a.GuardLevel ~= targetLevel then
			applyGuardLevelToAgent(a, targetLevel)
		end
	end
end

local function spawnCaptureBurst(pos: Vector3, color: Color3): ()
	local p = Instance.new("Part")
	p.Name = "TurfCaptureBurst"
	p.Size = Vector3.new(2, 2, 2)
	p.CFrame = CFrame.new(pos + Vector3.new(0, 6, 0))
	p.Transparency = 1
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Parent = Workspace

	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.8), NumberSequenceKeypoint.new(1, 0) })
	pe.Lifetime = NumberRange.new(0.7, 1.3)
	pe.Speed = NumberRange.new(18, 34)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Parent = p
	pe:Emit(36)

	task.delay(1.8, function()
		if p.Parent then
			p:Destroy()
		end
	end)
end

-- Automatically syncs all 3D turf borders, beacons, flag banners, skyline trims & billboards to controlling faction's Base Color!
local function syncBlockVisuals(blockId: string): ()
	local st = blockStates[blockId]
	if not st then
		return
	end

	local ownerColor = TurfConfig.ResolveFactionColor(st.Owner)
	local visualColor = if st.Status == "Contested" then TurfConfig.ContestedColor else ownerColor

	local parts = blockColorParts[blockId]
	if parts then
		for _, part in ipairs(parts) do
			if part.Parent then
				part.Color = visualColor
				local pl = part:FindFirstChildOfClass("PointLight")
				if pl then
					pl.Color = visualColor
				end
			end
		end
	end

	local bb = blockBillboards[blockId]
	if bb and bb.Parent then
		local ownerLbl = bb:FindFirstChild("OwnerLabel")
		if ownerLbl and ownerLbl:IsA("TextLabel") then
			local ownerName = TurfConfig.GetFactionDisplayName(st.Owner)
			if st.Status == "Contested" then
				ownerLbl.Text = "CONTESTED TURF"
				ownerLbl.BackgroundColor3 = TurfConfig.ContestedColor
			elseif TurfConfig.IsMafiaFaction(st.Owner) then
				ownerLbl.Text = ownerName .. " TURF"
				ownerLbl.BackgroundColor3 = ownerColor
			else
				ownerLbl.Text = "OWNED BY " .. ownerName
				ownerLbl.BackgroundColor3 = ownerColor
			end
		end

		local pBg = bb:FindFirstChild("ProgressBar")
		if pBg then
			local fill = pBg:FindFirstChild("ProgressFill")
			if fill and fill:IsA("Frame") then
				fill.Size = UDim2.fromScale(math.clamp(st.CaptureProgress, 0, 1), 1)
				fill.BackgroundColor3 = if st.CapturingFaction
					then TurfConfig.ResolveFactionColor(st.CapturingFaction)
					else ownerColor
			end
			local statusLbl = pBg:FindFirstChild("StatusLabel")
			if statusLbl and statusLbl:IsA("TextLabel") then
				if st.Status == "Contested" then
					statusLbl.Text = "CLEAR RIVALS IN PLAZA"
				elseif st.CaptureProgress > 0.01 and st.CapturingFaction then
					local capName = TurfConfig.GetFactionDisplayName(st.CapturingFaction)
					statusLbl.Text = string.format("%s CAPTURING %d%%", capName, math.floor(st.CaptureProgress * 100))
				elseif TurfConfig.IsMafiaFaction(st.Owner) then
					local fSpec = TurfConfig.MafiaFactions[st.Owner]
					local squadWord = if fSpec then fSpec.GuardTitle else "MAFIA"
					if st.DefendersAlive > 0 then
						statusLbl.Text = string.format("%d %s  |  FIGHT!", st.DefendersAlive, squadWord)
					else
						statusLbl.Text = "RIVALS CLEARED  |  STAND TO CAPTURE"
					end
				else
					statusLbl.Text = string.format("+%dG/20s  |  %d GUARD%s", st.Spec.IncomeGold, st.DefendersAlive, if st.DefendersAlive == 1 then "" else "S")
				end
			end
		end
	end
end

local function configureLightweightHumanoid(hum: Humanoid): ()
	hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	hum:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	hum:SetStateEnabled(Enum.HumanoidStateType.Flying, false)
	hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	hum:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
	hum:SetStateEnabled(Enum.HumanoidStateType.PlatformStanding, false)
end

-- Build a Realistic Ninja Assassin Mafia / Samurai Mafia Turf Specialist OR a Player Turf Guard (Zero Neon, Zero Emojis!)
local function buildTurfAgentModel(
	kind: "Mafia" | "PlayerGuard" | "MafiaRaider",
	factionId: string,
	homeBlockId: string,
	targetBlockId: string,
	spawnPos: Vector3,
	isBoss: boolean,
	patrolPoints: { Vector3 },
	raidTierArg: number?
): TurfAgent
	local isMafia = (kind ~= "PlayerGuard")
	local raidTier = if kind == "MafiaRaider" then math.clamp(math.floor(raidTierArg or 0), 0, MAX_RAID_ESCALATION) else 0
	local mafiaSpec = TurfConfig.MafiaFactions[factionId]
	local factionCol = TurfConfig.ResolveFactionColor(factionId)
	local scale = if isBoss then 1.12 elseif kind == "MafiaRaider" then 1.02 else 0.98
	local bladeStyle: ("Ninja" | "Samurai")? = if isMafia and mafiaSpec then mafiaSpec.BladeStyle elseif isMafia then "Samurai" else nil
	local specialistKind: "NinjaMafia" | "SamuraiMafia" = if isMafia and mafiaSpec then mafiaSpec.SpecialistKind else "SamuraiMafia"

	local shortTag = if isMafia
		then (if isBoss then (specialistKind .. "Boss") else specialistKind)
		else "PlayerTurfGuard"
	local modelName = string.format("%s_%s", shortTag, homeBlockId)

	local rig: MafiaVisualBuilder.RigHandle
	if isMafia then
		rig = MafiaVisualBuilder.BuildSyndicateSpecialistRig(modelName, specialistKind, scale, CFrame.new(spawnPos), false)
	else
		local guardArchetype = if isBoss then "HeavyGuard" else "BasicGuard"
		rig = MafiaVisualBuilder.BuildBodyguardRig(modelName, guardArchetype, if isBoss then 1.08 else scale, CFrame.new(spawnPos), {
			OutfitColor = factionCol,
			IsRanged = true,
		}, false)
	end

	local model = rig.Model
	local root = rig.Root
	local head = rig.Head

	-- Balanced stats: Player Turf Guards scale from Lv.1 to Lv.5; Mafia Raiders escalate up to Tier 3!
	local guardLevel = if isMafia then 1 else getFactionGuardLevel(factionId)
	local upgradeSpec = TurfConfig.GetGuardUpgradeSpec(guardLevel)
	local isNinja = (bladeStyle == "Ninja")
	local maxHp = if not isMafia then (if isBoss then upgradeSpec.EliteHP else upgradeSpec.StandardHP)
		elseif isBoss then (if isNinja then 420 else 480)
		elseif kind == "MafiaRaider" then (if isNinja then 280 else 320)
		else (if isNinja then 260 else 310)
	if kind == "MafiaRaider" and raidTier > 0 then
		maxHp = math.floor(maxHp * (1 + raidTier * RAID_ESCALATION_HP_STEP) + 0.5)
	end

	local titleText: string
	if isMafia and mafiaSpec then
		if isBoss then
			titleText = mafiaSpec.BossTitle
		elseif kind == "MafiaRaider" then
			titleText = mafiaSpec.ShortName .. " RAIDER"
		else
			titleText = mafiaSpec.GuardTitle
		end
		if kind == "MafiaRaider" and raidTier > 0 then
			titleText = string.format("%s [T%d]", titleText, raidTier)
		end
	else
		titleText = formatPlayerGuardTitle(factionId, isBoss, guardLevel)
	end

	local bb = Instance.new("BillboardGui")
	bb.Name = "TurfAgentTag"
	bb.Size = UDim2.fromOffset(if isBoss then 216 else 196, 40)
	bb.StudsOffset = Vector3.new(0, 3.15 * scale, 0)
	bb.MaxDistance = 145
	bb.Parent = head

	local title = Instance.new("TextLabel")
	title.Name = "TitleLabel"
	title.Size = UDim2.new(1, 0, 0, 20)
	title.BackgroundColor3 = Color3.fromRGB(16, 17, 22)
	title.BackgroundTransparency = 0.08
	title.Font = Enum.Font.GothamBlack
	title.TextSize = if isBoss then 10 else 9
	title.TextColor3 = if not isMafia
		then (if guardLevel >= TurfConfig.MAX_GUARD_LEVEL then Color3.fromRGB(255, 224, 128) else Color3.fromRGB(192, 232, 204))
		elseif isNinja then Color3.fromRGB(198, 214, 232)
		else Color3.fromRGB(232, 168, 152)
	title.Text = titleText
	title.Parent = bb
	local tc = Instance.new("UICorner"); tc.CornerRadius = UDim.new(0, 4); tc.Parent = title
	local ts = Instance.new("UIStroke")
	ts.Color = if isMafia and mafiaSpec
		then mafiaSpec.BaseColor
		elseif not isMafia and guardLevel >= TurfConfig.MAX_GUARD_LEVEL then Color3.fromRGB(242, 196, 72)
		else factionCol
	ts.Thickness = if not isMafia and guardLevel >= TurfConfig.MAX_GUARD_LEVEL then 1.6 else 1.2
	ts.Parent = title

	local hpBg = Instance.new("Frame")
	hpBg.Name = "HPBarBg"
	hpBg.Position = UDim2.new(0.03, 0, 0, 23)
	hpBg.Size = UDim2.new(0.94, 0, 0, 13)
	hpBg.BackgroundColor3 = Color3.fromRGB(14, 15, 19)
	hpBg.Parent = bb
	local hpc = Instance.new("UICorner"); hpc.CornerRadius = UDim.new(0, 3); hpc.Parent = hpBg

	local hpFill = Instance.new("Frame")
	hpFill.Name = "HPFill"
	hpFill.Size = UDim2.fromScale(1, 1)
	hpFill.BackgroundColor3 = if isMafia then Color3.fromRGB(154, 30, 38) else Color3.fromRGB(78, 134, 96)
	hpFill.Parent = hpBg
	local hpfc = Instance.new("UICorner"); hpfc.CornerRadius = UDim.new(0, 3); hpfc.Parent = hpFill

	local hpText = Instance.new("TextLabel")
	hpText.Name = "HPText"
	hpText.Size = UDim2.fromScale(1, 1)
	hpText.BackgroundTransparency = 1
	hpText.Font = Enum.Font.GothamBold
	hpText.Text = string.format("%d / %d HP", maxHp, maxHp)
	hpText.TextSize = 9
	hpText.TextColor3 = Color3.fromRGB(238, 236, 232)
	hpText.ZIndex = 3
	hpText.Parent = hpBg

	local hum = Instance.new("Humanoid")
	hum.MaxHealth = maxHp
	hum.Health = maxHp
	local baseSpeed = if not isMafia then 20.5
		elseif isNinja then (if isBoss then 23.5 else 22.0)
		else (if isBoss then 20.5 else 19.2)
	hum.WalkSpeed = if kind == "MafiaRaider" and raidTier > 0
		then baseSpeed + raidTier * RAID_ESCALATION_SPEED_STEP
		else baseSpeed
	hum.HipHeight = 2.42 * scale
	hum.BreakJointsOnDeath = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	configureLightweightHumanoid(hum)
	hum.Parent = model

	hum.Died:Connect(function()
		MafiaVisualBuilder.PlayDeathSequence(model, isBoss, function(impactPos: Vector3)
			BlackMarketService.BroadcastSFX("BodyDrop", impactPos)
		end)
	end)

	hum.HealthChanged:Connect(function(hp: number)
		local cur = math.max(0, math.ceil(hp))
		local maxH = math.max(1, math.ceil(hum.MaxHealth))
		hpFill.Size = UDim2.fromScale(math.clamp(hp / maxH, 0, 1), 1)
		hpText.Text = string.format("%d / %d HP", cur, maxH)
		if hp <= 0 then
			MafiaVisualBuilder.PlayDeathSequence(model, isBoss, function(impactPos: Vector3)
				BlackMarketService.BroadcastSFX("BodyDrop", impactPos)
			end)
		end
	end)

	local ownerUidStr = string.match(factionId, "^Player_(%d+)$")
	local ownerSlotStr = string.match(factionId, "^Base_(%a+)$")
	local ownerUid: number? = if ownerUidStr then tonumber(ownerUidStr) else nil
	if not ownerUid and ownerSlotStr then
		local lead = BaseService.GetBaseLeadPlayer(ownerSlotStr :: BaseService.BaseSlot)
		if lead then
			ownerUid = lead.UserId
		end
	end

	model.PrimaryPart = root
	model:SetAttribute("Faction", factionId)
	if ownerSlotStr then
		model:SetAttribute("BaseSlot", ownerSlotStr)
	end
	model:SetAttribute("BlockId", homeBlockId)
	model:SetAttribute("IsMafiaBoss", isMafia and isBoss)
	model:SetAttribute("IsEliteTurfGuard", (not isMafia) and isBoss)
	if not isMafia then
		model:SetAttribute("TurfGuardLevel", guardLevel)
	elseif kind == "MafiaRaider" and raidTier > 0 then
		model:SetAttribute("RaidTier", raidTier)
	end
	model:SetAttribute("IsTurfUnit", true)
	model:SetAttribute("MafiaTitle", titleText)
	if bladeStyle then
		model:SetAttribute("BladeStyle", bladeStyle)
	end
	if isMafia then
		model:SetAttribute("BountyGold", if isBoss then 160 else 75)
		model:SetAttribute("BountyExp", if isBoss then 65 else 32)
		model:SetAttribute("BountyRep", if isBoss then 35 else 16)
	end
	if ownerUid then
		model:SetAttribute("OwnerUserId", ownerUid)
	end

	if isMafia then
		CollectionService:AddTag(model, "MafiaUnit")
		CollectionService:AddTag(model, "AnimatedRaiderLimbs")
	else
		CollectionService:AddTag(model, "TurfGuardUnit")
		CollectionService:AddTag(model, "AnimatedRaiderLimbs")
	end

	model.Parent = npcFolder or Workspace

	return {
		Kind = kind,
		FactionId = factionId,
		HomeBlockId = homeBlockId,
		TargetBlockId = targetBlockId,
		IsBoss = isBoss,
		GuardLevel = guardLevel,
		RaidTier = raidTier,
		BladeStyle = bladeStyle,
		Model = model,
		Humanoid = hum,
		Root = root,
		PatrolPoints = patrolPoints,
		PatrolIndex = math.random(1, math.max(1, #patrolPoints)),
		LastAttackAt = 0,
		AlertedUntil = 0,
		OwnerUserId = ownerUid,
	}
end

local function clearBlockGarrison(blockId: string, factionFilter: string?): ()
	for i = #activeAgents, 1, -1 do
		local a = activeAgents[i]
		if a.HomeBlockId == blockId and a.Kind ~= "MafiaRaider" then
			if not factionFilter or a.FactionId == factionFilter then
				if a.Model.Parent then
					a.Model:Destroy()
				end
				table.remove(activeAgents, i)
			end
		end
	end
end

local function countLivingDefendersForBlock(blockId: string, ownerFaction: string): number
	local n = 0
	for _, a in ipairs(activeAgents) do
		if a.HomeBlockId == blockId and a.FactionId == ownerFaction and a.Model.Parent and a.Humanoid.Health > 0 then
			n += 1
		end
	end
	return n
end

local function getExpectedGarrisonCount(st: TurfBlockState): number
	local isMini = st.Spec.IsMiniOutpost == true
	if TurfConfig.IsMafiaFaction(st.Owner) then
		return if isMini then 2 else 4
	end
	return (if isMini then 1 else 2) + (st.HiredGuardQuota or 0)
end

local function isBlockNearActivity(st: TurfBlockState, now: number, radius: number): boolean
	if st.Status ~= "Controlled" or st.CaptureProgress > 0.01 or st.UnderAttackUntil > now then
		return true
	end
	for _, raid in ipairs(activeRaids) do
		if raid.TargetBlockId == st.Id then
			return true
		end
	end
	local plaza = st.Spec.PlazaPos
	local rSq = radius * radius
	for _, p in ipairs(Players:GetPlayers()) do
		local ch = p.Character
		local root = if ch then ch:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") then
			local dx = root.Position.X - plaza.X
			local dz = root.Position.Z - plaza.Z
			if (dx * dx + dz * dz) <= rSq then
				return true
			end
		end
	end
	for _, unit in ipairs(CollectionService:GetTagged("PlayerRaiderUnit")) do
		if unit:IsA("Model") and unit.Parent then
			local root = unit:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local dx = root.Position.X - plaza.X
				local dz = root.Position.Z - plaza.Z
				if (dx * dx + dz * dz) <= rSq then
					return true
				end
			end
		end
	end
	return false
end

local PLAZA_GUARD_OFFSETS = {
	Vector3.new(-16, 3.8, -16),
	Vector3.new(16, 3.8, -16),
	Vector3.new(-16, 3.8, 16),
	Vector3.new(16, 3.8, 16),
	Vector3.new(0, 3.8, -19),
	Vector3.new(-19, 3.8, 0),
	Vector3.new(19, 3.8, 0),
}

local function getMiniOutpostSpawnPos(pts: { Vector3 }, plazaPos: Vector3, slotIndex: number): Vector3
	local count = #pts
	if count >= 5 then
		local order = { 2, 3, 1, 4, 5 }
		local idx = order[((slotIndex - 1) % #order) + 1]
		local extraRing = math.floor((slotIndex - 1) / #order)
		if extraRing > 0 then
			return pts[idx] + Vector3.new(4 * extraRing, 0, -4 * extraRing)
		end
		return pts[idx]
	elseif count >= 1 then
		return pts[((slotIndex - 1) % count) + 1]
	end
	return plazaPos + PLAZA_GUARD_OFFSETS[((slotIndex - 1) % #PLAZA_GUARD_OFFSETS) + 1]
end

local function populateBlockGarrison(blockId: string): ()
	local st = blockStates[blockId]
	if not st then
		return
	end
	local spec = st.Spec
	local pts = spec.PatrolPoints
	local isMafia = TurfConfig.IsMafiaFaction(st.Owner)

	local existingNormal = 0
	local existingBoss = 0
	for _, a in ipairs(activeAgents) do
		if a.HomeBlockId == blockId and a.FactionId == st.Owner and a.Kind ~= "MafiaRaider" and a.Model.Parent and a.Humanoid.Health > 0 then
			if a.IsBoss then
				existingBoss += 1
			else
				existingNormal += 1
			end
		end
	end

	-- Major Urban Turf Blocks: 4 Rivals (HQ = 3 + 1 Boss) OR (2 + HiredGuardQuota) Player Standard Turf Guards
	-- Secondary Mini Outposts: 2 Rivals OR (1 + HiredGuardQuota) Player Standard Turf Guards
	local isMini = spec.IsMiniOutpost == true
	local targetNormal = if not isMafia then ((if isMini then 1 else 2) + (st.HiredGuardQuota or 0))
		elseif isMini then 2
		elseif spec.IsHQ then 3
		else 4
	local kind: "Mafia" | "PlayerGuard" = if isMafia then "Mafia" else "PlayerGuard"

	while existingNormal < targetNormal do
		existingNormal += 1
		local sp: Vector3
		if isMini then
			sp = getMiniOutpostSpawnPos(pts, spec.PlazaPos, existingNormal)
		else
			local offset = PLAZA_GUARD_OFFSETS[((existingNormal - 1) % #PLAZA_GUARD_OFFSETS) + 1]
			sp = spec.PlazaPos + offset
		end
		table.insert(activeAgents, buildTurfAgentModel(kind, st.Owner, blockId, blockId, sp, false, pts))
	end

	if isMafia and spec.IsHQ and existingBoss < 1 then
		local bossPos = spec.PlazaPos + PLAZA_GUARD_OFFSETS[4]
		table.insert(activeAgents, buildTurfAgentModel("Mafia", st.Owner, blockId, blockId, bossPos, true, pts))
	end

	st.DefendersAlive = countLivingDefendersForBlock(blockId, st.Owner)
end

local function syncFactionBlockQuotas(factionId: string): ()
	if TurfConfig.IsMafiaFaction(factionId) then
		return
	end
	local anyChanged = false
	for blockId, st in pairs(blockStates) do
		if st.Owner == factionId then
			local desired = getFactionBlockGuardQuota(factionId, blockId)
			if st.HiredGuardQuota ~= desired then
				local prevQuota = st.HiredGuardQuota or 0
				st.HiredGuardQuota = desired
				anyChanged = true
				if blockHibernated[blockId] == true then
					st.DefendersAlive = getExpectedGarrisonCount(st)
				else
					if desired > prevQuota then
						populateBlockGarrison(blockId)
					else
						local baseFree = if st.Spec.IsMiniOutpost == true then 1 else 2
						local maxAllowed = baseFree + desired
						local kept = 0
						for i = #activeAgents, 1, -1 do
							local a = activeAgents[i]
							if a.HomeBlockId == blockId and a.FactionId == factionId and a.Kind == "PlayerGuard" and a.Model.Parent and a.Humanoid.Health > 0 then
								if kept < maxAllowed then
									kept += 1
								else
									a.Model:Destroy()
									table.remove(activeAgents, i)
								end
							end
						end
						st.DefendersAlive = countLivingDefendersForBlock(blockId, factionId)
					end
				end
				syncBlockVisuals(blockId)
			end
		end
	end
	if anyChanged then
		notifyChanged(true)
	end
end

local function isInsideSafePlayerBase(pos: Vector3): boolean
	for _, base in ipairs(CollectionService:GetTagged("PlayerBase")) do
		if base:IsA("Model") and base:IsDescendantOf(Workspace) then
			local bp = base:FindFirstChild("BasePivot")
			local refCF = if bp and bp:IsA("BasePart") then bp.CFrame else base:GetPivot()
			local rel = refCF:PointToObjectSpace(pos)
			if math.abs(rel.X) <= 168 and rel.Z >= -176 and rel.Z <= 112 then
				return true
			end
		end
	end
	return false
end

local function findBestEnemyTarget(agent: TurfAgent): (Humanoid?, BasePart?, Model?, number)
	local myPos = agent.Root.Position
	local myFaction = agent.FactionId
	local isMafia = (agent.Kind ~= "PlayerGuard")
	local isNight = ReplicatedStorage:GetAttribute("IsNight") == true
	local upgradeSpec = if not isMafia then TurfConfig.GetGuardUpgradeSpec(agent.GuardLevel) else nil
	local maxRange = if agent.Kind == "MafiaRaider" then 78
		elseif isNight and isMafia then 74
		elseif isMafia then 66
		elseif upgradeSpec then upgradeSpec.DetectRange
		else 78

	local bestHum: Humanoid? = nil
	local bestRoot: BasePart? = nil
	local bestModel: Model? = nil
	local bestDist = maxRange

	local function considerModel(model: Model, targetFaction: string?): ()
		if targetFaction == myFaction then
			return
		end
		local r = model:FindFirstChild("HumanoidRootPart")
		local h = model:FindFirstChildOfClass("Humanoid")
		if not r or not r:IsA("BasePart") or not h or h.Health <= 0 then
			return
		end
		if isInsideSafePlayerBase(r.Position) then
			return
		end
		local d = (r.Position - myPos).Magnitude
		if d < bestDist then
			bestDist = d
			bestHum = h
			bestRoot = r
			bestModel = model
		end
	end

	-- 1. Players (Mafia turf Ninja/Samurai clans ALWAYS defend their outer turf blocks,
	--    but NEVER randomly attack peaceful visitors inside the Central Market unless they stole a shipment!)
	local function isInCentralMarket(pos: Vector3): boolean
		return math.abs(pos.X) <= 185 and math.abs(pos.Z) <= 185
	end
	local function hasStolenCentralMarket(p: Player): boolean
		local u = p:GetAttribute("StolenShipmentUntil")
		return (typeof(u) == "number" and u > os.clock()) or (p:GetAttribute("CarryingCrate") ~= nil)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		local pFaction = BaseService.GetPlayerFactionId(player)
		if pFaction ~= myFaction and player.Character then
			local r = player.Character:FindFirstChild("HumanoidRootPart")
			if r and r:IsA("BasePart") then
				if isMafia and isInCentralMarket(r.Position) and not hasStolenCentralMarket(player) then
					continue
				end
				local smokeUntil = player:GetAttribute("InSmokeUntil")
				if typeof(smokeUntil) == "number" and smokeUntil > os.clock() and (r.Position - myPos).Magnitude > 16 then
					continue
				end
			end
			considerModel(player.Character, pFaction)
		end
	end

	-- 2. Enemy Turf Guards, Raider Chefs, Bodyguards & Hired Mercenary Samurai/Ninja Mafia!
	for _, tagName in ipairs({ "MercenaryMafiaUnit", "TurfGuardUnit", "PlayerRaiderUnit", "PlayerBodyguardUnit" }) do
		for _, unit in ipairs(CollectionService:GetTagged(tagName)) do
			if unit:IsA("Model") then
				local fAttr = unit:GetAttribute("Faction")
				local ownerUid = unit:GetAttribute("OwnerUserId")
				local unitSlot = unit:GetAttribute("BaseSlot")
				local resolvedFaction: string
				if typeof(fAttr) == "string" and (string.sub(fAttr, 1, 5) == "Base_" or TurfConfig.MafiaFactions[fAttr]) then
					resolvedFaction = fAttr
				elseif typeof(unitSlot) == "string" and unitSlot ~= "" then
					resolvedFaction = "Base_" .. unitSlot
				elseif typeof(ownerUid) == "number" then
					local ownerP = Players:GetPlayerByUserId(ownerUid)
					resolvedFaction = if ownerP then BaseService.GetPlayerFactionId(ownerP) else ("Player_" .. tostring(ownerUid))
				elseif typeof(fAttr) == "string" then
					resolvedFaction = fAttr
				else
					resolvedFaction = "Player_Unknown"
				end
				if resolvedFaction ~= myFaction then
					if isMafia then
						local ur = unit:FindFirstChild("HumanoidRootPart")
						if ur and ur:IsA("BasePart") and isInCentralMarket(ur.Position) then
							local ownerPlayer = if typeof(ownerUid) == "number" then Players:GetPlayerByUserId(ownerUid) else nil
							if not (ownerPlayer and hasStolenCentralMarket(ownerPlayer)) then
								continue
							end
						end
					end
					considerModel(unit, resolvedFaction)
				end
			end
		end
	end

	-- 3. Player Turf Guards also fight all Mafia & Rival AI units!
	if not isMafia then
		for _, tagName in ipairs({ "MafiaUnit", "RivalAIUnit" }) do
			for _, unit in ipairs(CollectionService:GetTagged(tagName)) do
				if unit:IsA("Model") then
					local fAttr = unit:GetAttribute("Faction")
					considerModel(unit, if typeof(fAttr) == "string" then fAttr else "Mafia")
				end
			end
		end

		-- 4. Retaliate against long-range snipers who recently shot this Turf Guard!
		if not bestHum then
			local lastAtkAt = agent.Model:GetAttribute("LastAttackedAt")
			local lastAtkUid = agent.Model:GetAttribute("LastAttackerUserId")
			if typeof(lastAtkAt) == "number" and (os.clock() - lastAtkAt) <= 6 and typeof(lastAtkUid) == "number" then
				local attacker = Players:GetPlayerByUserId(lastAtkUid)
				if attacker and attacker.Character then
					local pFaction = BaseService.GetPlayerFactionId(attacker)
					if pFaction ~= myFaction then
						local r = attacker.Character:FindFirstChild("HumanoidRootPart")
						local h = attacker.Character:FindFirstChildOfClass("Humanoid")
						if r and r:IsA("BasePart") and h and h.Health > 0 and not isInsideSafePlayerBase(r.Position) then
							local d = (r.Position - myPos).Magnitude
							local smokeUntil = attacker:GetAttribute("InSmokeUntil")
							local inSmoke = typeof(smokeUntil) == "number" and smokeUntil > os.clock() and d > 16
							if not inSmoke and d <= PLAYER_GUARD_RETALIATION_RANGE then
								bestHum = h
								bestRoot = r
								bestModel = attacker.Character
								bestDist = d
							end
						end
					end
				end
			end
		end
	end

	return bestHum, bestRoot, bestModel, bestDist
end

local function stepAgentAI(agent: TurfAgent, now: number): ()
	if not agent.Model.Parent or agent.Humanoid.Health <= 0 then
		return
	end
	local stunUntil = agent.Model:GetAttribute("StunnedUntil")
	if typeof(stunUntil) == "number" and stunUntil > now then
		return
	end

	local homeState = blockStates[agent.TargetBlockId]
	local homePlaza = if homeState then homeState.Spec.PlazaPos else agent.Root.Position
	local distFromHome = (agent.Root.Position - homePlaza).Magnitude

	-- Leash garrison defenders back to their territory block so they don't wander across the whole island!
	if agent.Kind ~= "MafiaRaider" and distFromHome > 95 then
		agent.Humanoid:MoveTo(homePlaza + Vector3.new(math.random(-8, 8), 0, math.random(-8, 8)))
		return
	end

	local enemyHum, enemyRoot, enemyModel, enemyDist = findBestEnemyTarget(agent)
	if enemyHum and enemyRoot and enemyModel then
		local isPlayerGuard = (agent.Kind == "PlayerGuard")
		local upgradeSpec = if isPlayerGuard then TurfConfig.GetGuardUpgradeSpec(agent.GuardLevel) else nil
		local isBladeMafia = (agent.BladeStyle ~= nil)
		local isNinja = (agent.BladeStyle == "Ninja")
		local meleeRange = if isBladeMafia then 13.5 else 11.5
		local shootRange = if isPlayerGuard and upgradeSpec
			then (if agent.IsBoss then upgradeSpec.EliteShootRange else upgradeSpec.StandardShootRange)
			elseif agent.IsBoss then 60
			else 54
		local meleeCd = if isPlayerGuard then 0.70 elseif isNinja then 0.85 elseif isBladeMafia then 1.0 else 1.1
		local rangedCd = if isPlayerGuard then 0.70 elseif agent.IsBoss then 1.05 else 1.35

		if enemyDist <= meleeRange and (now - agent.LastAttackAt) >= meleeCd then
			agent.LastAttackAt = now
			MafiaVisualBuilder.TriggerAttackAnim(agent.Model)
			local victimPlayer = Players:GetPlayerFromCharacter(enemyModel)
			if victimPlayer then
				CombatLockService.MarkUnderAttack(victimPlayer, agent.Root.Position, if isBladeMafia then (tostring(agent.BladeStyle) .. " Mafia") else "Turf Guard")
			else
				enemyModel:SetAttribute("LastAttackedAt", now)
			end
			local dmg: number
			if isPlayerGuard and upgradeSpec then
				local basePvP = if agent.IsBoss then upgradeSpec.ElitePvPMeleeDmg else upgradeSpec.StandardPvPMeleeDmg
				dmg = if victimPlayer then basePvP else math.floor(basePvP * PLAYER_GUARD_NPC_DAMAGE_MULT + 0.5)
			else
				local baseMafia = if agent.IsBoss then 26 elseif isBladeMafia then 18 else 14
				dmg = if agent.Kind == "MafiaRaider" and agent.RaidTier > 0
					then math.floor(baseMafia * (1 + agent.RaidTier * RAID_ESCALATION_DMG_STEP) + 0.5)
					else baseMafia
			end
			enemyHum:TakeDamage(dmg)
			if isBladeMafia and agent.BladeStyle then
				local clashPoint = (agent.Root.Position + enemyRoot.Position) * 0.5 + Vector3.new(0, 1.5, 0)
				local targetStyle = tostring(enemyModel:GetAttribute("MercenaryType") or enemyModel:GetAttribute("BladeStyle") or "Samurai")
				BlackMarketService.SpawnBladeClashVFX(clashPoint, agent.BladeStyle, targetStyle)
				local slashCol = if isNinja then Color3.fromRGB(168, 184, 214) else Color3.fromRGB(204, 48, 56)
				BlackMarketService.SpawnBulletTracer(agent.Root.Position + Vector3.new(0, 1.4, 0), enemyRoot.Position, slashCol)
				BlackMarketService.BroadcastSFX("MeleeHit", clashPoint)
			else
				BlackMarketService.BroadcastSFX("MeleeHit", enemyRoot.Position)
			end
		elseif enemyDist > meleeRange and enemyDist <= shootRange and (now - agent.LastAttackAt) >= rangedCd then
			agent.LastAttackAt = now
			MafiaVisualBuilder.TriggerAttackAnim(agent.Model)
			local victimPlayer = Players:GetPlayerFromCharacter(enemyModel)
			if victimPlayer then
				CombatLockService.MarkUnderAttack(victimPlayer, agent.Root.Position, if isBladeMafia then (tostring(agent.BladeStyle) .. " Mafia") else "Turf Guard")
			else
				enemyModel:SetAttribute("LastAttackedAt", now)
			end
			local fromPos = agent.Root.Position + Vector3.new(0, 1.4, 0)
			local tracerCol = if isNinja then Color3.fromRGB(178, 192, 218) elseif isBladeMafia then Color3.fromRGB(214, 62, 68) else TurfConfig.ResolveFactionColor(agent.FactionId)
			BlackMarketService.SpawnBulletTracer(fromPos, enemyRoot.Position, tracerCol)
			BlackMarketService.BroadcastSFX(if agent.IsBoss then "SMGShot" else "EnemyShot", fromPos)
			local hitChance = if isPlayerGuard then (if agent.IsBoss then 0.85 else 0.80) else 0.70
			if math.random() < hitChance then
				local dmg: number
				if isPlayerGuard and upgradeSpec then
					local basePvP = if agent.IsBoss then upgradeSpec.ElitePvPRangedDmg else upgradeSpec.StandardPvPRangedDmg
					dmg = if victimPlayer then basePvP else math.floor(basePvP * PLAYER_GUARD_NPC_DAMAGE_MULT + 0.5)
				else
					local baseMafia = if agent.IsBoss then 16 elseif isBladeMafia then 12 else 10
					dmg = if agent.Kind == "MafiaRaider" and agent.RaidTier > 0
						then math.floor(baseMafia * (1 + agent.RaidTier * RAID_ESCALATION_DMG_STEP) + 0.5)
						else baseMafia
				end
				enemyHum:TakeDamage(dmg)
				BlackMarketService.BroadcastSFX("MeleeHit", enemyRoot.Position)
			end
		end

		-- Ninja & Samurai Mafia sprint relentlessly into melee clash range; ranged guards hold standoff!
		local closeThreshold = if isBladeMafia then 8.5 else 18
		if enemyDist > closeThreshold then
			agent.Humanoid:MoveTo(enemyRoot.Position)
		else
			agent.Humanoid:MoveTo(agent.Root.Position)
		end
		return
	end

	-- Out-of-combat health regeneration for Player Turf Guards so survivors recover between raids!
	if agent.Kind == "PlayerGuard" and agent.Humanoid.Health < agent.Humanoid.MaxHealth then
		local lastHitAt = agent.Model:GetAttribute("LastAttackedAt")
		local lastHitNum = if typeof(lastHitAt) == "number" then lastHitAt else 0
		if (now - agent.LastAttackAt) >= PLAYER_GUARD_REGEN_IDLE_SEC and (now - lastHitNum) >= PLAYER_GUARD_REGEN_IDLE_SEC then
			local healAmt = math.max(8, math.ceil(agent.Humanoid.MaxHealth * PLAYER_GUARD_REGEN_PCT_PER_TICK))
			agent.Humanoid.Health = math.min(agent.Humanoid.MaxHealth, agent.Humanoid.Health + healAmt)
		end
	end

	-- Mafia Raiders march relentlessly into their target block's Capture Plaza!
	if agent.Kind == "MafiaRaider" and homeState then
		local targetDest = homeState.Spec.PlazaPos + Vector3.new(math.random(-8, 8), 2, math.random(-8, 8))
		if (agent.Root.Position - targetDest).Magnitude > 12 then
			agent.Humanoid:MoveTo(targetDest)
		end
		return
	end

	-- If home block is being captured or contested, rally straight to the Capture Plaza!
	if homeState and (homeState.Status == "Contested" or homeState.CaptureProgress > 0.05) then
		if distFromHome > 14 then
			agent.Humanoid:MoveTo(homePlaza + Vector3.new(math.random(-6, 6), 2, math.random(-6, 6)))
		end
		return
	end

	-- Calm Sidewalk & Plaza Patrol
	local pts = agent.PatrolPoints
	if #pts > 0 then
		local dest = pts[agent.PatrolIndex]
		if (agent.Root.Position - dest).Magnitude <= 9 then
			agent.PatrolIndex = (agent.PatrolIndex % #pts) + 1
			dest = pts[agent.PatrolIndex]
		end
		agent.Humanoid:MoveTo(dest)
	end
end

local function transferBlockOwnership(blockId: string, newOwner: string): ()
	local st = blockStates[blockId]
	if not st or st.Owner == newOwner then
		return
	end

	local oldOwner = st.Owner
	st.Owner = newOwner
	st.Status = "Controlled"
	st.CaptureProgress = 0
	st.CapturingFaction = nil
	st.UnderAttackUntil = 0
	st.AttackerName = nil
	st.HiredGuardQuota = getFactionBlockGuardQuota(newOwner, blockId)
	st.RaidEscalation = 0

	-- Replace old garrison with new owner's garrison!
	clearBlockGarrison(blockId, oldOwner)
	populateBlockGarrison(blockId)

	-- Clean up any finished Mafia Raid targeting this block
	for i = #activeRaids, 1, -1 do
		local raid = activeRaids[i]
		if raid.TargetBlockId == blockId then
			for _, r in ipairs(raid.Raiders) do
				if r.Model.Parent then
					r.Model:Destroy()
				end
			end
			table.remove(activeRaids, i)
		end
	end

	local newColor = TurfConfig.ResolveFactionColor(newOwner)
	local newName = TurfConfig.GetFactionDisplayName(newOwner)
	local oldName = TurfConfig.GetFactionDisplayName(oldOwner)

	syncBlockVisuals(blockId)
	spawnCaptureBurst(st.Spec.PlazaPos, newColor)
	BlackMarketService.BroadcastSFX("MeleeHit", st.Spec.PlazaPos)

	-- Reward all Co-op teammates in winning faction with Gold + Rep + 10-70 Random Storage Haul (unlocked warehouses, fallback to Fish)!
	local winnerPlayers = getPlayersFromFaction(newOwner)
	if #winnerPlayers > 0 then
		local bestGold = st.Spec.CaptureBountyGold
		local bestRep = st.Spec.CaptureBountyRep
		local firstStockSummary = ""
		for _, wp in ipairs(winnerPlayers) do
			local passMult = MonetizationService.GetPayoutMultiplier(wp)
			local repMult = MonetizationService.GetRepMultiplier(wp)
			local gold = math.floor(st.Spec.CaptureBountyGold * passMult)
			local rep = math.floor(st.Spec.CaptureBountyRep * repMult)
			bestGold = math.max(bestGold, gold)
			bestRep = math.max(bestRep, rep)
			PlayerDataService.AddRewards(wp, gold, 45, rep)
			TaskService.RecordProgress(wp, "CaptureTurf", 1)
			local _, stockSummary = WarehouseService.AddRandomStorageHaul(wp, TURF_STOCK_MIN, TURF_STOCK_MAX)
			if firstStockSummary == "" then
				firstStockSummary = stockSummary
			end
			local sizeLabel = if st.Spec.IsMiniOutpost == true then "Small Turf" else "Big Turf"
			local guardHint = if st.HiredGuardQuota >= MAX_BLOCK_GUARD_UPGRADES
				then string.format("MAX +%d %s Guards Deployed!", st.HiredGuardQuota, sizeLabel)
				elseif st.HiredGuardQuota > 0 then string.format("+%d/%d %s Guards Deployed • Upgrade more in Empire [U]!", st.HiredGuardQuota, MAX_BLOCK_GUARD_UPGRADES, sizeLabel)
				else string.format("Upgrade %s Guards (0/%d) in Empire [U] -> Syndicate Ops!", sizeLabel, MAX_BLOCK_GUARD_UPGRADES)
			sendToast(
				wp,
				string.format(
					"📦 %s STOLEN! +%dG, %s • %s",
					st.Spec.DisplayName,
					gold,
					stockSummary,
					guardHint
				)
			)
		end
		broadcastToast(string.format("🏙️ %s captured %s from %s! (+%dG, +%d Rep, %s)", newName, st.Spec.DisplayName, oldName, bestGold, bestRep, firstStockSummary))
	else
		broadcastToast(string.format("🕶️ %s seized %s from %s!", newName, st.Spec.DisplayName, oldName))
	end

	local loserPlayers = getPlayersFromFaction(oldOwner)
	for _, lp in ipairs(loserPlayers) do
		if not table.find(winnerPlayers, lp) then
			sendToast(lp, string.format("🚨 YOUR TEAM LOST %s to %s! Fight back to reclaim it!", st.Spec.DisplayName, newName))
		end
	end

	print(string.format("[TurfService] Block %s transferred: %s -> %s", blockId, oldOwner, newOwner))
	notifyChanged(true)
end

local function collectPlazaOccupants(st: TurfBlockState): { [string]: number }
	local counts: { [string]: number } = {}
	local center = st.Spec.PlazaPos
	local rSq = st.Spec.CaptureRadius * st.Spec.CaptureRadius

	local function addIfInside(root: BasePart, factionId: string): ()
		local dx = root.Position.X - center.X
		local dz = root.Position.Z - center.Z
		if (dx * dx + dz * dz) <= rSq and math.abs(root.Position.Y - center.Y) <= 18 then
			counts[factionId] = (counts[factionId] or 0) + 1
		end
	end

	-- 1. Living Players (only those who claimed a Castle Base — co-op teammates share Base_<Slot> faction!)
	for _, player in ipairs(Players:GetPlayers()) do
		if BaseService.GetPlayerBaseSlot(player) or player:GetAttribute("BaseSlot") ~= nil then
			local char = player.Character
			local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
			local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if hum and hum.Health > 0 and root and root:IsA("BasePart") then
				addIfInside(root, BaseService.GetPlayerFactionId(player))
			end
		end
	end

	-- 2. Living Player Raider Chefs & Turf Guards
	for _, tagName in ipairs({ "PlayerRaiderUnit", "TurfGuardUnit" }) do
		for _, unit in ipairs(CollectionService:GetTagged(tagName)) do
			if unit:IsA("Model") then
				local hum = unit:FindFirstChildOfClass("Humanoid")
				local root = unit:FindFirstChild("HumanoidRootPart")
				local fAttr = unit:GetAttribute("Faction")
				if hum and hum.Health > 0 and root and root:IsA("BasePart") and typeof(fAttr) == "string" then
					addIfInside(root, fAttr)
				end
			end
		end
	end

	-- 3. Living Mafia Units (garrison + raiding squads!)
	for _, unit in ipairs(CollectionService:GetTagged("MafiaUnit")) do
		if unit:IsA("Model") then
			local hum = unit:FindFirstChildOfClass("Humanoid")
			local root = unit:FindFirstChild("HumanoidRootPart")
			local fAttr = unit:GetAttribute("Faction")
			if hum and hum.Health > 0 and root and root:IsA("BasePart") and typeof(fAttr) == "string" then
				local factionId = if TurfConfig.MafiaFactions[fAttr] then fAttr else st.Spec.InitialOwner
				addIfInside(root, factionId)
			end
		end
	end

	return counts
end

local function stepBlockCapture(st: TurfBlockState, dt: number, now: number): ()
	if blockHibernated[st.Id] then
		if isBlockNearActivity(st, now, STREAM_SPAWN_RADIUS) then
			blockHibernated[st.Id] = false
			populateBlockGarrison(st.Id)
			syncBlockVisuals(st.Id)
		else
			st.DefendersAlive = getExpectedGarrisonCount(st)
			return
		end
	end
	local prevDefenders = st.DefendersAlive
	st.DefendersAlive = countLivingDefendersForBlock(st.Id, st.Owner)
	if st.DefendersAlive < prevDefenders then
		lastGuardDiedAt[st.Id] = now
	end

	local occupants = collectPlazaOccupants(st)
	local factions: { string } = {}
	for fid in pairs(occupants) do
		table.insert(factions, fid)
	end

	local prevStatus = st.Status
	local prevProgress = st.CaptureProgress
	local prevCapFaction = st.CapturingFaction

	if #factions > 1 then
		-- Multiple rival factions fighting inside the Capture Plaza -> CONTESTED!
		st.Status = "Contested"
		if not TurfConfig.IsMafiaFaction(st.Owner) then
			st.UnderAttackUntil = now + 8
		end
	elseif #factions == 1 then
		local activeFaction = factions[1]
		local unitCount = occupants[activeFaction]

		if activeFaction == st.Owner then
			-- Owner controls plaza cleanly -> heal/decay any enemy capture progress
			st.Status = "Controlled"
			if st.CaptureProgress > 0 then
				st.CaptureProgress = math.max(0, st.CaptureProgress - DECAY_PER_SECOND * 2.4 * dt)
				if st.CaptureProgress <= 0 then
					st.CapturingFaction = nil
				end
			end
		else
			-- Alert any nearby defenders belonging to the current owner so they rush to defend the plaza!
			for _, ag in ipairs(activeAgents) do
				if ag.HomeBlockId == st.Id and ag.FactionId == st.Owner and ag.Model.Parent and ag.Humanoid.Health > 0 then
					if (ag.Root.Position - st.Spec.PlazaPos).Magnitude > (st.Spec.CaptureRadius * 0.65) then
						ag.Humanoid:MoveTo(st.Spec.PlazaPos)
					end
				end
			end

			-- Challenging faction holds the plaza uncontested!
			if st.CapturingFaction ~= activeFaction then
				st.CapturingFaction = activeFaction
				st.CaptureProgress = 0
				-- Warn ALL co-op teammates if someone starts capturing their shared turf!
				local ownerPlayers = getPlayersFromFaction(st.Owner)
				if #ownerPlayers > 0 then
					st.UnderAttackUntil = now + 12
					st.AttackerName = TurfConfig.GetFactionDisplayName(activeFaction)
					for _, op in ipairs(ownerPlayers) do
						sendToast(op, string.format("⚠️ %s is capturing your team's block %s!", st.AttackerName or "Rivals", st.Spec.DisplayName))
					end
				end
			end

			st.Status = "Capturing"
			local speedMult = 1 + math.max(0, unitCount - 1) * EXTRA_UNIT_SPEED_BONUS
			local nextProg = st.CaptureProgress + (dt / math.max(3, st.Spec.CaptureTime)) * speedMult
			if nextProg >= 1 then
				transferBlockOwnership(st.Id, activeFaction)
				return
			else
				st.CaptureProgress = nextProg
			end
		end
	else
		-- Empty plaza -> decay partial progress back to 0
		st.Status = "Controlled"
		if st.CaptureProgress > 0 then
			st.CaptureProgress = math.max(0, st.CaptureProgress - DECAY_PER_SECOND * dt)
			if st.CaptureProgress <= 0 then
				st.CapturingFaction = nil
			end
		end
	end

	if
		st.Status ~= prevStatus
		or st.CapturingFaction ~= prevCapFaction
		or st.DefendersAlive ~= prevDefenders
		or math.abs(st.CaptureProgress - prevProgress) >= 0.04
	then
		syncBlockVisuals(st.Id)
		notifyChanged(false)
	end
end

-- Periodic Dynamic Mafia Counter-Attack / Turf Raid against Player-Controlled Blocks!
local function tryLaunchMafiaRaid(): ()
	if #activeRaids >= 2 then
		return
	end

	local playerOwnedBlocks: { TurfBlockState } = {}
	for _, st in pairs(blockStates) do
		if not TurfConfig.IsMafiaFaction(st.Owner) and st.Status == "Controlled" then
			local alreadyTargeted = false
			for _, raid in ipairs(activeRaids) do
				if raid.TargetBlockId == st.Id then
					alreadyTargeted = true
					break
				end
			end
			if not alreadyTargeted then
				table.insert(playerOwnedBlocks, st)
			end
		end
	end

	if #playerOwnedBlocks == 0 then
		return
	end

	local target = playerOwnedBlocks[math.random(1, #playerOwnedBlocks)]
	local ownerPlayers = getPlayersFromFaction(target.Owner)
	if #ownerPlayers == 0 then
		return
	end

	-- Prefer an adjacent Mafia faction (realistic street expansion!), otherwise original quadrant Mafia!
	local attackingMafia = target.Spec.InitialOwner
	local spawnOrigin = target.Spec.PlazaPos
	for _, neighborId in ipairs(target.Spec.Neighbors) do
		local nState = blockStates[neighborId]
		if nState and TurfConfig.IsMafiaFaction(nState.Owner) then
			attackingMafia = nState.Owner
			spawnOrigin = nState.Spec.PlazaPos
			break
		end
	end

	-- Spawn squad partway between neighboring block & target street edge so they arrive promptly!
	local approachDir = (spawnOrigin - target.Spec.PlazaPos)
	local spawnBase = if approachDir.Magnitude > 5
		then target.Spec.PlazaPos + approachDir.Unit * 72
		else target.Spec.PlazaPos + Vector3.new(65, 0, 0)

	local playerOwnedCount = 0
	for _, st in pairs(blockStates) do
		if st.Owner == target.Owner then
			playerOwnedCount += 1
		end
	end

	local raidTier = math.clamp(target.RaidEscalation or 0, 0, MAX_RAID_ESCALATION)
	local raiderCount = 4 + raidTier
	local raiders: { TurfAgent } = {}
	for i = 1, raiderCount do
		local offset = Vector3.new((i - (raiderCount + 1) * 0.5) * 4.8, 3.5, math.random(-5, 5))
		local isCapo = (i == 1)
		local agent = buildTurfAgentModel(
			"MafiaRaider",
			attackingMafia,
			target.Id,
			target.Id,
			Vector3.new(spawnBase.X, 4, spawnBase.Z) + offset,
			isCapo,
			target.Spec.PatrolPoints,
			raidTier
		)
		table.insert(activeAgents, agent)
		table.insert(raiders, agent)
	end

	local mafiaName = TurfConfig.GetFactionDisplayName(attackingMafia)
	target.UnderAttackUntil = os.clock() + 45
	target.AttackerName = mafiaName
	target.RaidEscalation = math.min(MAX_RAID_ESCALATION, raidTier + 1)

	table.insert(activeRaids, {
		TargetBlockId = target.Id,
		MafiaFactionId = attackingMafia,
		OwnerFaction = target.Owner,
		Raiders = raiders,
		RaidTier = raidTier,
		StartedAt = os.clock(),
	})

	for _, op in ipairs(ownerPlayers) do
		if raidTier > 0 then
			sendToast(
				op,
				string.format(
					"%s launched a %d-unit ESCALATED RAID (Tier %d/%d) on %s! Defend your team's territory!",
					mafiaName,
					raiderCount,
					raidTier,
					MAX_RAID_ESCALATION,
					target.Spec.DisplayName
				)
			)
		else
			sendToast(op, string.format("%s launched a %d-unit raid on %s! Defend your team's territory!", mafiaName, raiderCount, target.Spec.DisplayName))
		end
	end
	notifyChanged(true)
	print(string.format("[TurfService] %s launched a %d-unit raid (Tier %d/%d) on %s!", mafiaName, raiderCount, raidTier, MAX_RAID_ESCALATION, target.Id))
end

local function updateActiveRaids(now: number): ()
	for i = #activeRaids, 1, -1 do
		local raid = activeRaids[i]
		local alive = 0
		for _, r in ipairs(raid.Raiders) do
			if r.Model.Parent and r.Humanoid.Health > 0 then
				alive += 1
			end
		end

		local st = blockStates[raid.TargetBlockId]
		if alive == 0 then
			-- Raid defeated -> reward all co-op base defenders (scales with raid escalation tier)!
			if st and st.Owner == raid.OwnerFaction then
				local goldReward = 110 + raid.RaidTier * 35
				local expReward = 40 + raid.RaidTier * 10
				local repReward = 25 + raid.RaidTier * 8
				for _, op in ipairs(getPlayersFromFaction(raid.OwnerFaction)) do
					PlayerDataService.AddRewards(op, goldReward, expReward, repReward)
					TaskService.RecordProgress(op, "DefendRaid", 1)
					sendToast(
						op,
						string.format(
							"🛡️ DEFENDED %s! Repelled %s raid (+%dG, +%d Rep)!",
							st.Spec.DisplayName,
							TurfConfig.GetFactionDisplayName(raid.MafiaFactionId),
							goldReward,
							repReward
						)
					)
				end
				st.UnderAttackUntil = 0
			end
			table.remove(activeRaids, i)
			notifyChanged(true)
		elseif (now - raid.StartedAt) > 75 then
			-- Raid timed out -> survivors retreat
			for _, r in ipairs(raid.Raiders) do
				if r.Model.Parent then
					r.Model:Destroy()
				end
			end
			if st then
				st.UnderAttackUntil = 0
			end
			table.remove(activeRaids, i)
			notifyChanged(true)
		end
	end
end

-- Passive Territory Income + Quadrant Monopoly Bonus (paid to every active co-op teammate of the owning base!)
local function payPassiveTurfIncome(): ()
	for _, player in ipairs(Players:GetPlayers()) do
		local factionId = BaseService.GetPlayerFactionId(player)
		local totalGold = 0
		local totalRep = 0
		local ownedCount = 0
		local quadCounts: { [string]: number } = { NW = 0, NE = 0, SW = 0, SE = 0 }
		local quadTotals: { [string]: number } = { NW = 0, NE = 0, SW = 0, SE = 0 }

		for _, st in pairs(blockStates) do
			quadTotals[st.Spec.Quadrant] = (quadTotals[st.Spec.Quadrant] or 0) + 1
			if st.Owner == factionId then
				ownedCount += 1
				totalGold += st.Spec.IncomeGold
				totalRep += st.Spec.IncomeRep
				quadCounts[st.Spec.Quadrant] = (quadCounts[st.Spec.Quadrant] or 0) + 1
			end
		end

		if ownedCount > 0 then
			local monopolies = 0
			for quad, c in pairs(quadCounts) do
				local needed = quadTotals[quad] or 7
				if needed > 0 and c >= needed then
					monopolies += 1
				end
			end
			local monopolyMult = 1 + monopolies * 0.5
			local passMult = MonetizationService.GetPayoutMultiplier(player)
			local repMult = MonetizationService.GetRepMultiplier(player)
			local finalGold = math.floor(totalGold * monopolyMult * passMult)
			local finalRep = math.floor(totalRep * monopolyMult * repMult)
			PlayerDataService.AddRewards(player, finalGold, ownedCount * 4, finalRep)

			-- Every owned Turf Block generates 10-70 total random ingredients split across unlocked warehouses (fallback to Fish)!
			local totalStockAdded = 0
			local blocksToRoll = math.min(ownedCount, 8)
			for _ = 1, blocksToRoll do
				local added = WarehouseService.AddRandomStorageHaul(player, TURF_STOCK_MIN, TURF_STOCK_MAX)
				totalStockAdded += added
			end
			if ownedCount > blocksToRoll then
				local extra = WarehouseService.AddRandomStorageHaul(player, (ownedCount - blocksToRoll) * TURF_STOCK_MIN, (ownedCount - blocksToRoll) * TURF_STOCK_MAX)
				totalStockAdded += extra
			end
			if totalStockAdded > 0 then
				sendToast(
					player,
					string.format("🏙️ TURF SUPPLY (%d Block%s): +%dG & +%d Ingredients delivered to Warehouses!", ownedCount, if ownedCount == 1 then "" else "s", finalGold, totalStockAdded)
				)
			end
		end
	end
end

-- Permanent Global Small Turf (Mini Outposts) & Big Turf (Major Blocks) Guard Upgrades (0/5 -> 5/5).
-- Can be upgraded anytime WITH OR WITHOUT capturing any turf! Saved permanently in DataStore and
-- automatically deploys extra Standard Turf Guards to every owned or newly captured block of that size.
function TurfService.UpgradeTurfSizeGuards(player: Player, sizeKind: string): (boolean, string)
	local isSmall = (sizeKind == "Small")
	local isBig = (sizeKind == "Big")
	if not isSmall and not isBig then
		return false, "Invalid turf guard upgrade category!"
	end

	local sizeLabel = if isSmall then "Small Turf" else "Big Turf"
	local zoneLabel = if isSmall then "Mini Outpost" else "Major Block"
	local baseFree = if isSmall then 1 else 2

	local curTier = if isSmall then getPlayerSmallTurfGuardTier(player) else getPlayerBigTurfGuardTier(player)
	if curTier >= MAX_BLOCK_GUARD_UPGRADES then
		return false, string.format("%s Guards are already at MAX %d/%d!", sizeLabel, MAX_BLOCK_GUARD_UPGRADES, MAX_BLOCK_GUARD_UPGRADES)
	end

	local nextTier = curTier + 1
	local cost = TurfConfig.GetTurfSizeGuardCost(isSmall, nextTier)
	if not cost then
		return false, string.format("%s Guards are already at MAX %d/%d!", sizeLabel, MAX_BLOCK_GUARD_UPGRADES, MAX_BLOCK_GUARD_UPGRADES)
	end

	if not PlayerDataService.SpendCoins(player, cost) then
		return false, string.format("Need %d Gold to upgrade %s Guards to %d/%d!", cost, sizeLabel, nextTier, MAX_BLOCK_GUARD_UPGRADES)
	end

	if isSmall then
		PlayerDataService.SetSmallTurfGuardTier(player, nextTier)
	else
		PlayerDataService.SetBigTurfGuardTier(player, nextTier)
	end

	local myFaction = BaseService.GetPlayerFactionId(player)
	syncFactionBlockQuotas(myFaction)
	notifyChanged(true)

	local totalPerBlock = baseFree + nextTier
	return true, string.format(
		"%s GUARDS %d/%d UNLOCKED (-%dG)! Every %s you own or capture now deploys %d guards (%d base + %d bonus)!",
		string.upper(sizeLabel),
		nextTier,
		MAX_BLOCK_GUARD_UPGRADES,
		cost,
		zoneLabel,
		totalPerBlock,
		baseFree,
		nextTier
	)
end

-- Legacy alias: routes per-block guard hire calls to the matching Small/Big Turf Guard upgrade!
function TurfService.HireTurfGuards(player: Player, blockId: string): (boolean, string)
	local st = blockStates[blockId]
	local isSmall = if st then (st.Spec.IsMiniOutpost == true) else false
	return TurfService.UpgradeTurfSizeGuards(player, if isSmall then "Small" else "Big")
end

-- Upgrade Player Turf Guards (Lv.1 -> Lv.5) via Empire Menu: increases Health & PvP Damage across all controlled blocks!
function TurfService.UpgradeTurfGuards(player: Player): (boolean, string)
	local curLevel = getPlayerOwnGuardLevel(player)
	if curLevel >= TurfConfig.MAX_GUARD_LEVEL then
		local maxSpec = TurfConfig.GetGuardUpgradeSpec(TurfConfig.MAX_GUARD_LEVEL)
		return false, string.format("Your Turf Guards are already MAX Lv.%d %s!", TurfConfig.MAX_GUARD_LEVEL, maxSpec.Title)
	end

	local nextLevel = curLevel + 1
	local nextSpec = TurfConfig.GetGuardUpgradeSpec(nextLevel)
	if not PlayerDataService.SpendCoins(player, nextSpec.Cost) then
		return false, string.format("Need %d Gold to upgrade Turf Guards to Lv.%d %s!", nextSpec.Cost, nextLevel, nextSpec.Title)
	end

	PlayerDataService.SetTurfGuardLevel(player, nextLevel)
	local myFaction = BaseService.GetPlayerFactionId(player)
	syncFactionGuardStats(myFaction)
	notifyChanged(true)

	return true, string.format(
		"TURF GUARDS LV.%d: %s! (%d HP • %d/%d PvP DMG across all controlled turf)",
		nextLevel,
		nextSpec.Title,
		nextSpec.StandardHP,
		nextSpec.StandardPvPRangedDmg,
		nextSpec.StandardPvPMeleeDmg
	)
end

-- Wire All 16 Interactive Tribute Vaults & Neighborhood Street Food / Buff Kiosks!
local function wireInteractivePOIs(): ()
	-- 1. Tribute Cash Vaults
	for _, vault in ipairs(CollectionService:GetTagged("TurfTributeVault")) do
		local blockIdAttr = vault:GetAttribute("BlockId")
		local prompt = vault:FindFirstChild("TributeVaultPrompt", true)
		if typeof(blockIdAttr) == "string" and prompt and prompt:IsA("ProximityPrompt") then
			table.insert(
				conns,
				prompt.Triggered:Connect(function(player: Player)
					local st = blockStates[blockIdAttr]
					if not st then return end
					local myFaction = BaseService.GetPlayerFactionId(player)
					local key = tostring(player.UserId) .. "_" .. blockIdAttr
					local now = os.clock()
					local readyAt = vaultCooldowns[key] or 0
					if now < readyAt then
						sendToast(player, string.format("⏳ Vault refilling (%ds left)!", math.ceil(readyAt - now)))
						return
					end

					if st.Owner == myFaction then
						vaultCooldowns[key] = now + VAULT_COOLDOWN
						local amount = if st.Spec.IsHQ then 115 else 65
						local rep = if st.Spec.IsHQ then 15 else 8
						PlayerDataService.AddRewards(player, amount, 15, rep)
						sendToast(player, string.format("💰 Collected %s Turf Tribute: +%d Gold & +%d Rep!", st.Spec.DisplayName, amount, rep))
					else
						if st.DefendersAlive > 0 then
							sendToast(player, string.format("🔒 Clear the %d Mafia guards or capture %s first!", st.DefendersAlive, st.Spec.DisplayName))
						else
							vaultCooldowns[key] = now + VAULT_COOLDOWN
							PlayerDataService.AddRewards(player, 40, 10, 5)
							sendToast(player, string.format("🔓 Raided %s Mafia Stash: +40 Gold! Capture the block for full Tribute!", st.Spec.DisplayName))
						end
					end
				end)
			)
		end
	end

	-- 2. Neighborhood Buff Kiosks (Speed Espresso / Noodle Heal / Tactical Med-Cabinet / Stim)
	for _, kiosk in ipairs(CollectionService:GetTagged("UrbanBuffKiosk")) do
		local blockIdAttr = kiosk:GetAttribute("BlockId")
		local buffAttr = kiosk:GetAttribute("BuffType")
		local prompt = kiosk:FindFirstChild("BuffKioskPrompt", true)
		if typeof(blockIdAttr) == "string" and typeof(buffAttr) == "string" and prompt and prompt:IsA("ProximityPrompt") then
			table.insert(
				conns,
				prompt.Triggered:Connect(function(player: Player)
					local st = blockStates[blockIdAttr]
					if not st then return end
					local now = os.clock()
					local readyAt = kioskCooldowns[player.UserId] or 0
					if now < readyAt then
						sendToast(player, string.format("⏳ Street stand ready in %ds!", math.ceil(readyAt - now)))
						return
					end

					local myFaction = BaseService.GetPlayerFactionId(player)
					local isFree = (st.Owner == myFaction)
					if not isFree then
						if not PlayerDataService.SpendCoins(player, 25) then
							sendToast(player, "Need 25 Gold (or capture this block for FREE neighborhood buffs!)")
							return
						end
					end

					kioskCooldowns[player.UserId] = now + KIOSK_COOLDOWN
					local char = player.Character
					local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
					if not hum or hum.Health <= 0 then return end

					local tagStr = if isFree then " (FREE on your turf!)" else " (-25G)"
					if buffAttr == "Speed" then
						hum.WalkSpeed = math.max(hum.WalkSpeed, 25)
						task.delay(15, function()
							if hum.Parent and hum.WalkSpeed >= 24 then
								hum.WalkSpeed = 16
							end
						end)
						sendToast(player, "⚡ " .. st.Spec.BuffTitle .. " active for 15s!" .. tagStr)
					elseif buffAttr == "Heal" then
						hum.Health = math.min(hum.MaxHealth, hum.Health + 45)
						sendToast(player, "🍜 " .. st.Spec.BuffTitle .. " restored +45 HP!" .. tagStr)
					elseif buffAttr == "ArmorPatch" then
						hum.Health = math.min(hum.MaxHealth, hum.Health + 50)
						local prof = PlayerDataService.GetProfile(player)
						local nextArmor = math.min(100, (prof.Armor or 0) + 35)
						PlayerDataService.SetArmor(player, nextArmor)
						if char then
							char:SetAttribute("Armor", nextArmor)
							hum.MaxHealth = 100 + nextArmor
							hum.Health = math.min(hum.MaxHealth, hum.Health + 35)
						end
						sendToast(player, "🛡️ " .. st.Spec.BuffTitle .. ": +50 HP & +35 Armor!" .. tagStr)
					else -- CombatStim
						hum.Health = math.min(hum.MaxHealth, hum.Health + 30)
						hum.WalkSpeed = math.max(hum.WalkSpeed, 23)
						task.delay(14, function()
							if hum.Parent and hum.WalkSpeed >= 22 then
								hum.WalkSpeed = 16
							end
						end)
						sendToast(player, "🔥 " .. st.Spec.BuffTitle .. ": +30 HP & Speed Boost!" .. tagStr)
					end
				end)
			)
		end
	end
end

-- Public API for RaiderChefService & RestaurantService
function TurfService.GetBestCaptureTargetForPlayer(player: Player, fromPos: Vector3): (string?, Vector3?)
	local myFaction = BaseService.GetPlayerFactionId(player)
	local bestId: string? = nil
	local bestPos: Vector3? = nil
	local bestScore = -math.huge

	for _, blockId in ipairs(TurfConfig.BlockOrder) do
		local st = blockStates[blockId]
		if st then
			local dist = (st.Spec.PlazaPos - fromPos).Magnitude
			local priority = 0
			if st.Owner == myFaction and (st.Status == "Contested" or os.clock() < st.UnderAttackUntil) then
				priority = 800 -- Rush to defend player's block under attack!
			elseif st.Owner ~= myFaction then
				priority = if st.Spec.IsHQ then 520 else 580
			else
				priority = 60
			end
			local score = priority - dist * 0.45
			if score > bestScore then
				bestScore = score
				bestId = blockId
				bestPos = st.Spec.PlazaPos
			end
		end
	end
	return bestId, bestPos
end

function TurfService.GetSnapshotForPlayer(player: Player): { [string]: any }
	local myFaction = BaseService.GetPlayerFactionId(player)
	local blocksOut: { [string]: any } = {}
	local ownedCount = 0
	local totalIncome = 0
	local quadCounts: { [string]: number } = { NW = 0, NE = 0, SW = 0, SE = 0 }
	local quadTotals: { [string]: number } = { NW = 0, NE = 0, SW = 0, SE = 0 }
	local now = os.clock()

	for _, blockId in ipairs(TurfConfig.BlockOrder) do
		local st = blockStates[blockId]
		if st then
			quadTotals[st.Spec.Quadrant] = (quadTotals[st.Spec.Quadrant] or 0) + 1
			local col = TurfConfig.ResolveFactionColor(st.Owner)
			local capCol = if st.CapturingFaction then TurfConfig.ResolveFactionColor(st.CapturingFaction) else col
			local isUnderAttack = (now < st.UnderAttackUntil) or (st.Status == "Contested")
			if st.Owner == myFaction then
				ownedCount += 1
				totalIncome += st.Spec.IncomeGold
				quadCounts[st.Spec.Quadrant] = (quadCounts[st.Spec.Quadrant] or 0) + 1
			end
			blocksOut[blockId] = {
				Id = blockId,
				DisplayName = st.Spec.DisplayName,
				ShortCode = st.Spec.ShortCode,
				Owner = st.Owner,
				OwnerName = TurfConfig.GetFactionDisplayName(st.Owner),
				ColorR = math.floor(col.R * 255),
				ColorG = math.floor(col.G * 255),
				ColorB = math.floor(col.B * 255),
				CapColorR = math.floor(capCol.R * 255),
				CapColorG = math.floor(capCol.G * 255),
				CapColorB = math.floor(capCol.B * 255),
				Status = st.Status,
				Progress = st.CaptureProgress,
				CapturingName = if st.CapturingFaction then TurfConfig.GetFactionDisplayName(st.CapturingFaction) else nil,
				UnderAttack = isUnderAttack,
				DefendersAlive = st.DefendersAlive,
				HiredGuards = st.HiredGuardQuota,
				NextGuardHireCost = TurfConfig.GetBlockGuardHireCost(st.Spec.IsMiniOutpost == true, (st.HiredGuardQuota or 0) + 1),
				RaidEscalation = st.RaidEscalation or 0,
				IsHQ = st.Spec.IsHQ,
				IsMiniOutpost = st.Spec.IsMiniOutpost == true,
				PlazaX = st.Spec.PlazaPos.X,
				PlazaZ = st.Spec.PlazaPos.Z,
				CaptureRadius = st.Spec.CaptureRadius,
				IncomeGold = st.Spec.IncomeGold,
			}
		end
	end

	local monopolies = 0
	for quad, c in pairs(quadCounts) do
		local needed = quadTotals[quad] or 7
		if needed > 0 and c >= needed then monopolies += 1 end
	end

	local ownGuardLevel = getPlayerOwnGuardLevel(player)
	local effectiveGuardLevel = getFactionGuardLevel(myFaction)
	local nextGuardCost = if ownGuardLevel < TurfConfig.MAX_GUARD_LEVEL
		then TurfConfig.GetGuardUpgradeSpec(ownGuardLevel + 1).Cost
		else nil

	local ownSmallTier = getPlayerSmallTurfGuardTier(player)
	local effectiveSmallTier = getFactionSmallTurfGuardTier(myFaction)
	local nextSmallCost = if ownSmallTier < MAX_BLOCK_GUARD_UPGRADES
		then TurfConfig.GetTurfSizeGuardCost(true, ownSmallTier + 1)
		else nil

	local ownBigTier = getPlayerBigTurfGuardTier(player)
	local effectiveBigTier = getFactionBigTurfGuardTier(myFaction)
	local nextBigCost = if ownBigTier < MAX_BLOCK_GUARD_UPGRADES
		then TurfConfig.GetTurfSizeGuardCost(false, ownBigTier + 1)
		else nil

	return {
		Blocks = blocksOut,
		OwnedCount = ownedCount,
		TotalBlocks = #TurfConfig.BlockOrder,
		IncomePerCycle = math.floor(totalIncome * (1 + monopolies * 0.5)),
		Monopolies = monopolies,
		MyFaction = myFaction,
		GuardHireCost = TurfConfig.BIG_TURF_GUARD_COSTS[1],
		MaxHiredGuards = MAX_BLOCK_GUARD_UPGRADES,
		MaxRaidEscalation = MAX_RAID_ESCALATION,
		TurfGuardLevel = ownGuardLevel,
		EffectiveTurfGuardLevel = effectiveGuardLevel,
		MaxTurfGuardLevel = TurfConfig.MAX_GUARD_LEVEL,
		NextGuardUpgradeCost = nextGuardCost,
		SmallTurfGuardTier = ownSmallTier,
		EffectiveSmallTurfGuardTier = effectiveSmallTier,
		NextSmallTurfGuardCost = nextSmallCost,
		BigTurfGuardTier = ownBigTier,
		EffectiveBigTurfGuardTier = effectiveBigTier,
		NextBigTurfGuardCost = nextBigCost,
	}
end

local function indexWorldInstances(): ()
	table.clear(blockColorParts)
	table.clear(blockBillboards)
	table.clear(blockZones)

	for _, part in ipairs(CollectionService:GetTagged("TurfBlockColorPart")) do
		if part:IsA("BasePart") then
			local bid = part:GetAttribute("BlockId")
			if typeof(bid) == "string" then
				local list = blockColorParts[bid]
				if not list then
					list = {}
					blockColorParts[bid] = list
				end
				table.insert(list, part)
			end
		end
	end

	for _, zone in ipairs(CollectionService:GetTagged("TurfCaptureZone")) do
		if zone:IsA("BasePart") then
			zone.CanCollide = false
			zone.CanTouch = false
			zone.CanQuery = false
			local bid = zone:GetAttribute("BlockId")
			if typeof(bid) == "string" then
				blockZones[bid] = zone
			end
		end
	end

	for _, blockModel in ipairs(CollectionService:GetTagged("TurfBlockModel")) do
		local bid = blockModel:GetAttribute("BlockId")
		if typeof(bid) == "string" then
			local bb = blockModel:FindFirstChild("BlockBillboard", true)
			if bb and bb:IsA("BillboardGui") then
				blockBillboards[bid] = bb
			end
		end
	end
end

function TurfService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	local existing = Workspace:FindFirstChild("UrbanTurfForces")
	if existing and existing:IsA("Folder") then
		existing:ClearAllChildren()
		npcFolder = existing
	else
		local f = Instance.new("Folder")
		f.Name = "UrbanTurfForces"
		f.Parent = Workspace
		npcFolder = f
	end

	indexWorldInstances()

	-- Initialize all urban blocks owned by The Main Mafia Factions (proximity-streamed so distant blocks cost 0 Humanoids!)
	table.clear(blockStates)
	table.clear(blockHibernated)
	local now = os.clock()
	for _, blockId in ipairs(TurfConfig.BlockOrder) do
		local spec = TurfConfig.Blocks[blockId]
		if spec then
			local st: TurfBlockState = {
				Id = blockId,
				Spec = spec,
				Owner = spec.InitialOwner,
				Status = "Controlled",
				CapturingFaction = nil,
				CaptureProgress = 0,
				UnderAttackUntil = 0,
				AttackerName = nil,
				DefendersAlive = 0,
				HiredGuardQuota = 0,
				RaidEscalation = 0,
			}
			blockStates[blockId] = st
			lastGuardDiedAt[blockId] = 0
			if isBlockNearActivity(st, now, STREAM_SPAWN_RADIUS) then
				blockHibernated[blockId] = false
				populateBlockGarrison(blockId)
			else
				blockHibernated[blockId] = true
				st.DefendersAlive = getExpectedGarrisonCount(st)
			end
			syncBlockVisuals(blockId)
		end
	end

	wireInteractivePOIs()

	-- Re-sync colors, team names, Turf Guard levels & permanent per-block quotas whenever a player joins a Castle Base!
	unsubBase = BaseService.OnBaseAssigned(function(_, slot)
		local baseFaction = BaseService.GetBaseFactionId(slot)
		syncFactionGuardStats(baseFaction)
		syncFactionBlockQuotas(baseFaction)
		for blockId, st in pairs(blockStates) do
			if st.Owner == baseFaction then
				syncBlockVisuals(blockId)
			end
		end
		notifyChanged(true)
	end)

	-- Also sync if DataStore finishes loading a player's saved TurfGuardLevel / TurfBlockGuards after joining a base!
	unsubProfile = PlayerDataService.OnProfileChanged(function(player)
		local myFaction = BaseService.GetPlayerFactionId(player)
		syncFactionGuardStats(myFaction)
		syncFactionBlockQuotas(myFaction)
	end)

	-- ONLY return controlled blocks back to Mafia when the LAST co-op teammate leaves the base!
	unsubBaseReleased = BaseService.OnBaseReleased(function(slot, _, remainingCount)
		local baseFaction = BaseService.GetBaseFactionId(slot)
		if remainingCount == 0 then
			for blockId, st in pairs(blockStates) do
				if st.Owner == baseFaction then
					st.Owner = st.Spec.InitialOwner
					st.Status = "Controlled"
					st.CaptureProgress = 0
					st.CapturingFaction = nil
					st.UnderAttackUntil = 0
					st.HiredGuardQuota = 0
					st.RaidEscalation = 0
					clearBlockGarrison(blockId, baseFaction)
					if blockHibernated[blockId] then
						st.DefendersAlive = getExpectedGarrisonCount(st)
					else
						populateBlockGarrison(blockId)
					end
					syncBlockVisuals(blockId)
				end
			end
		else
			syncFactionGuardStats(baseFaction)
			syncFactionBlockQuotas(baseFaction)
			for blockId, st in pairs(blockStates) do
				if st.Owner == baseFaction then
					syncBlockVisuals(blockId)
				end
			end
		end
		notifyChanged(true)
	end)

	table.insert(
		conns,
		Players.PlayerRemoving:Connect(function(player: Player)
			kioskCooldowns[player.UserId] = nil
		end)
	)

	-- 1. Real-Time Block-by-Block Capture Engine (0.25s tick)
	captureThread = task.spawn(function()
		while isRunning do
			task.wait(CAPTURE_TICK)
			if not isRunning then break end
			local t = os.clock()
			for _, blockId in ipairs(TurfConfig.BlockOrder) do
				local st = blockStates[blockId]
				if st then
					stepBlockCapture(st, CAPTURE_TICK, t)
				end
			end
		end
	end)

	-- 2. Mafia Defenders, Player Turf Guards & Raid Squad AI Loop (0.75s tick)
	aiThread = task.spawn(function()
		task.wait(3)
		while isRunning do
			task.wait(AI_TICK)
			if not isRunning then break end
			local t = os.clock()

			-- Clean up dead agents & record death timestamps so killed guards never instant-respawn!
			for i = #activeAgents, 1, -1 do
				local a = activeAgents[i]
				if not a.Model.Parent or a.Humanoid.Health <= 0 then
					lastGuardDiedAt[a.HomeBlockId] = t
					if a.Model.Parent and a.Model:GetAttribute("IsDying") ~= true then
						MafiaVisualBuilder.PlayDeathSequence(a.Model, a.IsBoss, function(impactPos: Vector3)
							BlackMarketService.BroadcastSFX("BodyDrop", impactPos)
						end)
					end
					table.remove(activeAgents, i)
				else
					stepAgentAI(a, t)
				end
			end

			-- Proximity Streaming + Garrison replenishment (only wake blocks near players/raids; hibernate empty faraway blocks!)
			for _, blockId in ipairs(TurfConfig.BlockOrder) do
				local st = blockStates[blockId]
				if not st then
					continue
				end
				if blockHibernated[blockId] then
					if isBlockNearActivity(st, t, STREAM_SPAWN_RADIUS) then
						blockHibernated[blockId] = false
						populateBlockGarrison(blockId)
						syncBlockVisuals(blockId)
					end
				else
					if st.Status == "Controlled" and st.CaptureProgress <= 0.01 and not isBlockNearActivity(st, t, STREAM_DESPAWN_RADIUS) then
						blockHibernated[blockId] = true
						clearBlockGarrison(blockId, nil)
						st.DefendersAlive = getExpectedGarrisonCount(st)
						syncBlockVisuals(blockId)
					elseif st.Status == "Controlled" and st.CaptureProgress <= 0.01 then
						local expected = getExpectedGarrisonCount(st)
						if st.DefendersAlive < expected and (t - (lastGuardDiedAt[blockId] or 0)) >= GARRISON_RESPAWN_DELAY then
							lastGuardDiedAt[blockId] = t
							local before = st.DefendersAlive
							populateBlockGarrison(blockId)
							if st.DefendersAlive ~= before then
								syncBlockVisuals(blockId)
								notifyChanged(false)
							end
						end
					end
				end
			end

			updateActiveRaids(t)
		end
	end)

	-- 3. Passive Turf Income & Dynamic Mafia Counter-Attack Raids Loop
	economyThread = task.spawn(function()
		local incomeAcc = 0
		local raidAcc = 22 -- First possible raid ~34s after capturing a block
		while isRunning do
			task.wait(4)
			if not isRunning then break end
			incomeAcc += 4
			raidAcc += 4

			if incomeAcc >= INCOME_INTERVAL then
				incomeAcc = 0
				payPassiveTurfIncome()
			end
			if raidAcc >= RAID_INTERVAL then
				raidAcc = 0
				tryLaunchMafiaRaid()
			end
		end
	end)

	print(string.format("[Food Empire] TurfService started (%d Urban Territory Blocks • 4 Main Mafia Factions • Dynamic Raids & Base-Color Ownership live)!", #TurfConfig.BlockOrder))
end

function TurfService.Stop(): ()
	isRunning = false
	if captureThread then task.cancel(captureThread); captureThread = nil end
	if aiThread then task.cancel(aiThread); aiThread = nil end
	if economyThread then task.cancel(economyThread); economyThread = nil end
	if unsubBase then unsubBase(); unsubBase = nil end
	if unsubBaseReleased then unsubBaseReleased(); unsubBaseReleased = nil end
	if unsubProfile then unsubProfile(); unsubProfile = nil end
	for _, c in ipairs(conns) do c:Disconnect() end
	table.clear(conns)
	if npcFolder then npcFolder:ClearAllChildren() end
	table.clear(activeAgents)
	table.clear(activeRaids)
end

return TurfService