--!strict

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponModelBuilder = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("utils"):WaitForChild("WeaponModelBuilder")
)
local BaseService = require("./BaseService")
local PlayerDataService = require("./PlayerDataService")
local BlackMarketService = require("./BlackMarketService")
local SyndicateContractService = require("./SyndicateContractService")
local LootDropService = require("./LootDropService")
local SyndicateFamilyService = require("./SyndicateFamilyService")
local TaskService = require("./TaskService")

local CombatService = {}

local ATTACK_COOLDOWN = 0.45
local ATTACK_RANGE = 11.5
local ATTACK_DAMAGE = 35
local SAFE_ZONE_RADIUS = 172 -- Matches expanded 336x288 Grand Castle Base walls

local RIVAL_KILL_COINS = 35
local RIVAL_KILL_EXP = 20
local RIVAL_KILL_REP = 10

local MAFIA_KILL_COINS = 90
local MAFIA_KILL_EXP = 35
local MAFIA_KILL_REP = 20

local BOSS_KILL_COINS = 220
local BOSS_KILL_EXP = 80
local BOSS_KILL_REP = 45

local PVP_KILL_COINS = 50
local PVP_KILL_EXP = 25
local PVP_KILL_REP = 15

local lastAttackTime: { [Player]: number } = {}
local isRunning = false
local playerAddedConn: RBXScriptConnection? = nil
local playerRemovingConn: RBXScriptConnection? = nil
local charConns: { [Player]: RBXScriptConnection } = {}

local function isInsideOwnBase(player: Player, pos: Vector3): boolean
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then
		return false
	end
	local baseModel = BaseService.GetBaseModel(slot)
	if not baseModel or not baseModel.PrimaryPart then
		return false
	end
	local delta = pos - baseModel.PrimaryPart.Position
	return math.abs(delta.X) <= SAFE_ZONE_RADIUS and math.abs(delta.Z) <= SAFE_ZONE_RADIUS
end

local function spawnHitBurst(position: Vector3): ()
	local burstPart = Instance.new("Part")
	burstPart.Name = "HitBurst"
	burstPart.Size = Vector3.new(1, 1, 1)
	burstPart.CFrame = CFrame.new(position)
	burstPart.Transparency = 1
	burstPart.Anchored = true
	burstPart.CanCollide = false
	burstPart.CanTouch = false
	burstPart.CanQuery = false
	burstPart.Parent = workspace

	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(Color3.fromRGB(255, 224, 82))
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0) })
	pe.Lifetime = NumberRange.new(0.25, 0.45)
	pe.Speed = NumberRange.new(10, 18)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Parent = burstPart
	pe:Emit(14)

	task.delay(0.6, function()
		if burstPart.Parent then
			burstPart:Destroy()
		end
	end)
end

local function createGoldenSpatulaTool(owner: Player): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Golden Spatula"
	tool.ToolTip = "Swing to fight Rival Chefs & rival players over territories!"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	WeaponModelBuilder.PopulateTool(tool, "GoldenSpatula")
	local blade = tool:FindFirstChild("SpatulaBlade")

	tool.Activated:Connect(function()
		local now = os.clock()
		if lastAttackTime[owner] and (now - lastAttackTime[owner]) < ATTACK_COOLDOWN then
			return
		end
		lastAttackTime[owner] = now

		local character = owner.Character
		if not character then
			return
		end
		local root = character:FindFirstChild("HumanoidRootPart")
		local hum = character:FindFirstChildOfClass("Humanoid")
		if not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 or hum.Sit then
			return
		end

		if blade and blade:IsA("BasePart") then
			blade.Material = Enum.Material.Neon
		end
		BlackMarketService.BroadcastSFX("MeleeSwing", root.Position)
		task.delay(0.14, function()
			if blade and blade:IsA("BasePart") and blade.Parent then
				blade.Material = Enum.Material.Metal
			end
		end)

		-- 1. Hit nearby Rival AI Raiders
		for _, unit in ipairs(CollectionService:GetTagged("RivalAIUnit")) do
			if unit:IsA("Model") then
				local enemyHum = unit:FindFirstChildOfClass("Humanoid")
				local enemyRoot = unit:FindFirstChild("HumanoidRootPart")
				if enemyHum and enemyHum.Health > 0 and enemyRoot and enemyRoot:IsA("BasePart") then
					if (enemyRoot.Position - root.Position).Magnitude <= ATTACK_RANGE then
						local pushDir = enemyRoot.Position - root.Position
						if pushDir.Magnitude > 0.01 then
							unit:SetAttribute("LastHitDir", pushDir.Unit)
						end
						enemyHum:TakeDamage(ATTACK_DAMAGE)
						if math.abs(enemyRoot.Position.X) <= 195 and math.abs(enemyRoot.Position.Z) <= 195 then
							owner:SetAttribute("CentralParkProvokedUntil", os.clock() + 35)
						end
						spawnHitBurst(enemyRoot.Position)
						BlackMarketService.BroadcastSFX("MeleeHit", enemyRoot.Position)
						BlackMarketService.BroadcastSFX(if enemyHum.Health <= 0 then "EnemyDeathScream" else "EnemyHitScream", enemyRoot.Position)

						if enemyHum.Health > 0 and pushDir.Magnitude > 0.01 then
							enemyRoot.AssemblyLinearVelocity = pushDir.Unit * 28 + Vector3.new(0, 12, 0)
						end

						if enemyHum.Health <= 0 then
							PlayerDataService.AddRewards(owner, RIVAL_KILL_COINS, RIVAL_KILL_EXP, RIVAL_KILL_REP)
							SyndicateContractService.RecordProgress(owner, "EliminateHostiles", 1)
							TaskService.RecordProgress(owner, "KillHostiles", 1)
							if unit:GetAttribute("IsBoss") == true then
								TaskService.RecordProgress(owner, "BossTakedown", 1)
							end
							LootDropService.SpawnCombatLoot(enemyRoot.Position, false, owner, nil)
						end
					end
				end
			end
		end

		-- 1.5. Hit nearby Food Mafia Enforcers & Mafia Capo Boss!
		for _, unit in ipairs(CollectionService:GetTagged("MafiaUnit")) do
			if unit:IsA("Model") then
				local enemyHum = unit:FindFirstChildOfClass("Humanoid")
				local enemyRoot = unit:FindFirstChild("HumanoidRootPart")
				if enemyHum and enemyHum.Health > 0 and enemyRoot and enemyRoot:IsA("BasePart") then
					if (enemyRoot.Position - root.Position).Magnitude <= ATTACK_RANGE + 1.5 then
						enemyHum:TakeDamage(ATTACK_DAMAGE)
						if math.abs(enemyRoot.Position.X) <= 195 and math.abs(enemyRoot.Position.Z) <= 195 then
							owner:SetAttribute("CentralParkProvokedUntil", os.clock() + 35)
						end
						spawnHitBurst(enemyRoot.Position)
						BlackMarketService.BroadcastSFX("MeleeHit", enemyRoot.Position)
						BlackMarketService.BroadcastSFX(if enemyHum.Health <= 0 then "EnemyDeathScream" else "EnemyHitScream", enemyRoot.Position)

						local pushDir = enemyRoot.Position - root.Position
						if pushDir.Magnitude > 0.01 then
							enemyRoot.AssemblyLinearVelocity = pushDir.Unit * 26 + Vector3.new(0, 12, 0)
						end

						if enemyHum.Health <= 0 then
							local isBoss = unit:GetAttribute("IsMafiaBoss") == true or unit:GetAttribute("IsBoss") == true
							if isBoss then
								PlayerDataService.AddRewards(owner, BOSS_KILL_COINS, BOSS_KILL_EXP, BOSS_KILL_REP)
							else
								PlayerDataService.AddRewards(owner, MAFIA_KILL_COINS, MAFIA_KILL_EXP, MAFIA_KILL_REP)
							end
							SyndicateContractService.RecordProgress(owner, "EliminateHostiles", 1)
							TaskService.RecordProgress(owner, "KillHostiles", 1)
							if isBoss then
								TaskService.RecordProgress(owner, "BossTakedown", 1)
							end
							LootDropService.SpawnCombatLoot(enemyRoot.Position, isBoss, owner, nil)
						end
					end
				end
			end
		end

		-- 1.75. Hit Rival Players' Turf Guards when invading their controlled urban blocks!
		local myFaction = BaseService.GetPlayerFactionId(owner)
		for _, unit in ipairs(CollectionService:GetTagged("TurfGuardUnit")) do
			if unit:IsA("Model") and unit:GetAttribute("Faction") ~= myFaction then
				local enemyHum = unit:FindFirstChildOfClass("Humanoid")
				local enemyRoot = unit:FindFirstChild("HumanoidRootPart")
				if enemyHum and enemyHum.Health > 0 and enemyRoot and enemyRoot:IsA("BasePart") then
					if (enemyRoot.Position - root.Position).Magnitude <= ATTACK_RANGE + 1.0 then
						enemyHum:TakeDamage(ATTACK_DAMAGE)
						if math.abs(enemyRoot.Position.X) <= 195 and math.abs(enemyRoot.Position.Z) <= 195 then
							owner:SetAttribute("CentralParkProvokedUntil", os.clock() + 35)
						end
						spawnHitBurst(enemyRoot.Position)
						BlackMarketService.BroadcastSFX("MeleeHit", enemyRoot.Position)
						BlackMarketService.BroadcastSFX(if enemyHum.Health <= 0 then "EnemyDeathScream" else "EnemyHitScream", enemyRoot.Position)
						if enemyHum.Health <= 0 then
							if unit:GetAttribute("IsEliteTurfGuard") == true then
								PlayerDataService.AddRewards(owner, 105, 40, 22)
							else
								PlayerDataService.AddRewards(owner, 65, 25, 15)
							end
							TaskService.RecordProgress(owner, "KillHostiles", 1)
						end
					end
				end
			end
		end

		-- 1.85. Hit Apex Mafia (Mafia Restaurants & Hit Contracts), Central Park Samurai/Ninja Mafia & Penthouse Raid Bosses!
		for _, tagName in ipairs({ "ApexMafiaUnit", "RivalSamuraiUnit", "PenthouseBossUnit" }) do
			for _, unit in ipairs(CollectionService:GetTagged(tagName)) do
				if unit:IsA("Model") then
					local enemyHum = unit:FindFirstChildOfClass("Humanoid")
					local enemyRoot = unit:FindFirstChild("HumanoidRootPart")
					if enemyHum and enemyHum.Health > 0 and enemyRoot and enemyRoot:IsA("BasePart") then
						if (enemyRoot.Position - root.Position).Magnitude <= ATTACK_RANGE + 1.5 then
							local pushDir = enemyRoot.Position - root.Position
							if pushDir.Magnitude > 0.01 then
								unit:SetAttribute("LastHitDir", pushDir.Unit)
							end
							enemyHum:TakeDamage(ATTACK_DAMAGE)
							spawnHitBurst(enemyRoot.Position)
							BlackMarketService.BroadcastSFX("MeleeHit", enemyRoot.Position)
							BlackMarketService.BroadcastSFX(if enemyHum.Health <= 0 then "EnemyDeathScream" else "EnemyHitScream", enemyRoot.Position)
							if enemyHum.Health > 0 and pushDir.Magnitude > 0.01 then
								enemyRoot.AssemblyLinearVelocity = pushDir.Unit * 22 + Vector3.new(0, 10, 0)
							end
							if enemyHum.Health <= 0 then
								local gAttr = unit:GetAttribute("BountyGold")
								local eAttr = unit:GetAttribute("BountyExp")
								local rAttr = unit:GetAttribute("BountyRep")
								local g = if typeof(gAttr) == "number" then gAttr else 180
								local e = if typeof(eAttr) == "number" then eAttr else 75
								local r = if typeof(rAttr) == "number" then rAttr else 40
								PlayerDataService.AddRewards(owner, g, e, r)
								SyndicateContractService.RecordProgress(owner, "EliminateHostiles", 1)
								TaskService.RecordProgress(owner, "KillHostiles", 1)
								if tagName == "PenthouseBossUnit" or unit:GetAttribute("IsBoss") == true or unit:GetAttribute("IsMafiaBoss") == true then
									TaskService.RecordProgress(owner, "BossTakedown", 1)
								end
								BlackMarketService.NotifyHostileKilled(owner, unit, "Golden Spatula")
							end
						end
					end
				end
			end
		end

		-- 2. Territory PvP against other Players (Safe-Zone, Co-op Base Teammate & Syndicate Family friendly-fire protected!)
		for _, other in ipairs(Players:GetPlayers()) do
			if other ~= owner
				and not BaseService.AreBaseTeammates(owner, other)
				and not SyndicateFamilyService.AreFamilyAllies(owner, other)
				and other.Character
			then
				local otherHum = other.Character:FindFirstChildOfClass("Humanoid")
				local otherRoot = other.Character:FindFirstChild("HumanoidRootPart")
				if otherHum and otherHum.Health > 0 and otherRoot and otherRoot:IsA("BasePart") then
					if (otherRoot.Position - root.Position).Magnitude <= ATTACK_RANGE then
						if not isInsideOwnBase(other, otherRoot.Position) and not isInsideOwnBase(owner, root.Position) then
							otherHum:TakeDamage(ATTACK_DAMAGE)
							spawnHitBurst(otherRoot.Position)

							local pushDir = otherRoot.Position - root.Position
							if pushDir.Magnitude > 0.01 then
								otherRoot.AssemblyLinearVelocity = pushDir.Unit * 24 + Vector3.new(0, 10, 0)
							end

							if otherHum.Health <= 0 then
								PlayerDataService.AddRewards(owner, PVP_KILL_COINS, PVP_KILL_EXP, PVP_KILL_REP)
								BlackMarketService.NotifyHostileKilled(owner, other.Character, "Golden Spatula")
							end
						end
					end
				end
			end
		end
	end)

	return tool
end

local function giveSpatula(player: Player): ()
	local backpack = player:WaitForChild("Backpack", 5)
	if not backpack then
		return
	end
	if backpack:FindFirstChild("Golden Spatula") then
		return
	end
	if player.Character and player.Character:FindFirstChild("Golden Spatula") then
		return
	end
	local tool = createGoldenSpatulaTool(player)
	tool.Parent = backpack
end

local function hookPlayer(player: Player): ()
	if charConns[player] then
		charConns[player]:Disconnect()
	end
	charConns[player] = player.CharacterAdded:Connect(function()
		task.defer(function()
			if player.Parent then
				giveSpatula(player)
			end
		end)
	end)
	if player.Character then
		giveSpatula(player)
	end
end

function CombatService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	playerAddedConn = Players.PlayerAdded:Connect(hookPlayer)
	playerRemovingConn = Players.PlayerRemoving:Connect(function(player)
		lastAttackTime[player] = nil
		if charConns[player] then
			charConns[player]:Disconnect()
			charConns[player] = nil
		end
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayer(player)
	end

	print("[Food Empire] CombatService started (Golden Spatula PvE + Safe-Zone PvP combat live)!")
end

function CombatService.Stop(): ()
	isRunning = false
	if playerAddedConn then
		playerAddedConn:Disconnect()
		playerAddedConn = nil
	end
	if playerRemovingConn then
		playerRemovingConn:Disconnect()
		playerRemovingConn = nil
	end
	for player, conn in pairs(charConns) do
		conn:Disconnect()
		charConns[player] = nil
	end
end

return CombatService
