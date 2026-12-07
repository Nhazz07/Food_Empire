--!strict

-- LootDropService: Physical glowing Gold Bullion, Tactical Ammo Crates & Kevlar Armor Plates
-- dropped by defeated Turf Rivals, Samurai/Ninja Mafia & Bosses. Auto-vacuums when players run nearby!

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("WeaponConfig")
)
local PlayerDataService = require("./PlayerDataService")

export type LootKind = "Gold" | "Ammo" | "Armor"

type ActiveLoot = {
	Id: number,
	Kind: LootKind,
	Amount: number,
	AmmoType: WeaponConfig.AmmoTypeId?,
	Part: BasePart,
	BasePos: Vector3,
	ExpiresAt: number,
	OwnerUserId: number?,
}

local LootDropService = {}

local PICKUP_RADIUS = 12.5
local DESPAWN_SECONDS = 26
local MAX_ACTIVE_DROPS = 48

local isRunning = false
local lootFolder: Folder? = nil
local activeDrops: { ActiveLoot } = {}
local nextDropId = 0
local loopThread: thread? = nil
local lootPickupRemote: RemoteEvent? = nil

local function ensureLootRemote(): RemoteEvent?
	if lootPickupRemote and lootPickupRemote.Parent then
		return lootPickupRemote
	end
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotes then
		return nil
	end
	local ev = remotes:FindFirstChild("LootPickup")
	if not ev then
		local created = Instance.new("RemoteEvent")
		created.Name = "LootPickup"
		created.Parent = remotes
		ev = created
	end
	if ev and ev:IsA("RemoteEvent") then
		lootPickupRemote = ev
		return ev
	end
	return nil
end

local function broadcastPickupSFX(kind: string, pos: Vector3): ()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local sfx = if remotes then remotes:FindFirstChild("CombatSFX") else nil
	if sfx and sfx:IsA("RemoteEvent") then
		sfx:FireAllClients(kind, pos)
	end
end

local function findGroundY(pos: Vector3): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local map = Workspace:FindFirstChild("FoodEmpireMap")
	if map then
		params.FilterDescendantsInstances = { map }
	else
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = {}
	end
	local res = Workspace:Raycast(Vector3.new(pos.X, pos.Y + 6, pos.Z), Vector3.new(0, -24, 0), params)
	if res then
		return res.Position.Y
	end
	return math.max(1.5, pos.Y - 2.2)
end

local function buildLootPart(kind: LootKind, pos: Vector3, labelText: string): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth

	local lightCol: Color3
	local strokeCol: Color3
	local textCol: Color3

	if kind == "Gold" then
		p.Name = "LootGoldBullion"
		p.Size = Vector3.new(1.55, 0.55, 0.92)
		p.Color = Color3.fromRGB(236, 186, 62)
		p.Material = Enum.Material.Metal
		lightCol = Color3.fromRGB(255, 204, 78)
		strokeCol = Color3.fromRGB(212, 168, 72)
		textCol = Color3.fromRGB(255, 224, 128)
	elseif kind == "Ammo" then
		p.Name = "LootAmmoCrate"
		p.Size = Vector3.new(1.45, 0.85, 1.05)
		p.Color = Color3.fromRGB(58, 72, 54)
		p.Material = Enum.Material.Metal
		lightCol = Color3.fromRGB(132, 214, 255)
		strokeCol = Color3.fromRGB(102, 178, 228)
		textCol = Color3.fromRGB(172, 228, 255)

		local stripe = Instance.new("Part")
		stripe.Name = "BrassBand"
		stripe.Size = Vector3.new(1.48, 0.20, 0.34)
		stripe.Color = Color3.fromRGB(214, 172, 68)
		stripe.Material = Enum.Material.Metal
		stripe.Anchored = false
		stripe.CanCollide = false
		stripe.CanQuery = false
		stripe.Massless = true
		stripe.CFrame = p.CFrame * CFrame.new(0, 0.14, 0)
		stripe.Parent = p
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = p
		weld.Part1 = stripe
		weld.Parent = stripe
	else
		p.Name = "LootArmorPlate"
		p.Size = Vector3.new(1.25, 1.35, 0.38)
		p.Color = Color3.fromRGB(48, 76, 118)
		p.Material = Enum.Material.SmoothPlastic
		lightCol = Color3.fromRGB(98, 176, 255)
		strokeCol = Color3.fromRGB(88, 152, 232)
		textCol = Color3.fromRGB(168, 216, 255)
	end

	p.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.rad(math.random(0, 359)), 0)
	p:SetAttribute("LootKind", kind)
	p:SetAttribute("BaseY", pos.Y)
	p:SetAttribute("SpawnAt", os.clock())

	local pl = Instance.new("PointLight")
	pl.Color = lightCol
	pl.Brightness = 1.65
	pl.Range = 8.5
	pl.Shadows = false
	pl.Parent = p

	local bb = Instance.new("BillboardGui")
	bb.Name = "LootTag"
	bb.Size = UDim2.fromOffset(92, 22)
	bb.StudsOffset = Vector3.new(0, 1.55, 0)
	bb.MaxDistance = 58
	bb.AlwaysOnTop = false
	bb.Parent = p

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(14, 16, 22)
	lbl.BackgroundTransparency = 0.12
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = labelText
	lbl.TextSize = 11
	lbl.TextColor3 = textCol
	lbl.Parent = bb
	Instance.new("UICorner", lbl).CornerRadius = UDim.new(0, 4)
	local st = Instance.new("UIStroke")
	st.Color = strokeCol
	st.Thickness = 1.2
	st.Parent = lbl

	if lootFolder and lootFolder.Parent then
		p.Parent = lootFolder
	else
		p.Parent = Workspace
	end
	CollectionService:AddTag(p, "CombatLootDrop")
	return p
end

local function spawnSingleDrop(
	kind: LootKind,
	amount: number,
	worldPos: Vector3,
	ownerUserId: number?,
	ammoType: WeaponConfig.AmmoTypeId?
): ()
	if #activeDrops >= MAX_ACTIVE_DROPS then
		local oldest = table.remove(activeDrops, 1)
		if oldest and oldest.Part.Parent then
			oldest.Part:Destroy()
		end
	end

	local groundY = findGroundY(worldPos)
	local finalPos = Vector3.new(worldPos.X, groundY + 1.15, worldPos.Z)
	local label = if kind == "Gold"
		then string.format("+%dG", amount)
		elseif kind == "Ammo" then string.format("+%d %s", amount, if ammoType and WeaponConfig.AMMO_TYPES[ammoType] then WeaponConfig.AMMO_TYPES[ammoType].ShortName else "AMMO")
		else string.format("+%d ARMOR", amount)

	nextDropId += 1
	local part = buildLootPart(kind, finalPos, label)
	table.insert(activeDrops, {
		Id = nextDropId,
		Kind = kind,
		Amount = amount,
		AmmoType = ammoType,
		Part = part,
		BasePos = finalPos,
		ExpiresAt = os.clock() + DESPAWN_SECONDS,
		OwnerUserId = ownerUserId,
	})
end

local function resolveDropAmmoType(killer: Player?, preferredAmmoType: string?): WeaponConfig.AmmoTypeId
	if preferredAmmoType and WeaponConfig.AMMO_TYPES[preferredAmmoType :: WeaponConfig.AmmoTypeId] then
		return preferredAmmoType :: WeaponConfig.AmmoTypeId
	end
	if killer then
		local char = killer.Character
		local tool = if char then char:FindFirstChildOfClass("Tool") else nil
		local wid = if tool then tool:GetAttribute("WeaponId") else nil
		if typeof(wid) == "string" then
			local wSpec = WeaponConfig.WEAPONS[wid]
			if wSpec and not wSpec.IsMelee then
				return wSpec.AmmoType
			end
		end
		local prof = PlayerDataService.GetProfile(killer)
		if prof and typeof(prof.OwnedWeapons) == "table" then
			for _, id in ipairs(WeaponConfig.WEAPON_ORDER) do
				local wSpec = WeaponConfig.WEAPONS[id]
				if wSpec and not wSpec.IsMelee and prof.OwnedWeapons[id] then
					return wSpec.AmmoType
				end
			end
		end
	end
	return "Pistol9mm"
end

local function getAmmoDropCount(ammoId: WeaponConfig.AmmoTypeId, isBoss: boolean): number
	local base = if ammoId == "Shotgun12G"
		then 6
		elseif ammoId == "Sniper308" then 4
		elseif ammoId == "SMG45" then 18
		elseif ammoId == "Rifle556" then 15
		else 12
	return if isBoss then base * 2 else base
end

function LootDropService.SpawnCombatLoot(
	deathPos: Vector3,
	isBoss: boolean,
	killerPlayer: Player?,
	preferredAmmoType: string?
): ()
	if not isRunning then
		return
	end
	local ownerUid = if killerPlayer then killerPlayer.UserId else nil
	local ammoId = resolveDropAmmoType(killerPlayer, preferredAmmoType)

	if isBoss then
		-- Boss Loot Fountain: 3 Gold Bullion stacks + Double Ammo Crate + Kevlar Armor Plate!
		for i = 1, 3 do
			local ang = ((i - 1) / 3) * math.pi * 2 + math.random() * 0.6
			local r = 3.2 + math.random() * 2.4
			local off = Vector3.new(math.cos(ang) * r, 0, math.sin(ang) * r)
			spawnSingleDrop("Gold", math.random(55, 95), deathPos + off, ownerUid, nil)
		end
		spawnSingleDrop("Ammo", getAmmoDropCount(ammoId, true), deathPos + Vector3.new(2.8, 0, -2.5), ownerUid, ammoId)
		spawnSingleDrop("Armor", 35, deathPos + Vector3.new(-2.8, 0, 2.5), ownerUid, nil)
	else
		-- Standard Rival / Turf Kill: 1 Glowing Gold Stack + 55% Tactical Ammo Crate!
		local ang = math.random() * math.pi * 2
		local off = Vector3.new(math.cos(ang) * 2.2, 0, math.sin(ang) * 2.2)
		spawnSingleDrop("Gold", math.random(22, 46), deathPos + off, ownerUid, nil)
		if math.random() < 0.55 then
			local off2 = Vector3.new(-math.cos(ang) * 2.4, 0, -math.sin(ang) * 2.4)
			spawnSingleDrop("Ammo", getAmmoDropCount(ammoId, false), deathPos + off2, ownerUid, ammoId)
		end
	end
end

local function grantLootToPlayer(player: Player, drop: ActiveLoot): ()
	local label: string
	if drop.Kind == "Gold" then
		PlayerDataService.AddRewards(player, drop.Amount, 8, 2)
		label = string.format("+%dG LOOT", drop.Amount)
		broadcastPickupSFX("CashRegister", drop.BasePos)
	elseif drop.Kind == "Ammo" then
		local ammoId: WeaponConfig.AmmoTypeId = drop.AmmoType or "Pistol9mm"
		local aSpec = WeaponConfig.AMMO_TYPES[ammoId]
		local maxRes = if aSpec then aSpec.MaxReserve else 144
		local cur = PlayerDataService.GetAmmo(player, ammoId)
		if cur >= maxRes then
			-- Full ammo -> convert seamlessly into bonus Gold so pickup always feels rewarding!
			PlayerDataService.AddRewards(player, 35, 6, 0)
			label = "+35G (AMMO FULL)"
		else
			local newRes = PlayerDataService.AddAmmo(player, ammoId, drop.Amount, maxRes)
			local shortName = if aSpec then aSpec.ShortName else "AMMO"
			label = string.format("+%d %s", drop.Amount, shortName)
			-- Sync any matching equipped/backpack Tool attributes immediately
			local containers: { Instance? } = { player.Character, player:FindFirstChild("Backpack") }
			for _, cont in ipairs(containers) do
				if cont then
					for _, ch in ipairs(cont:GetChildren()) do
						if ch:IsA("Tool") then
							local wid = ch:GetAttribute("WeaponId")
							local wSpec = if typeof(wid) == "string" then WeaponConfig.WEAPONS[wid] else nil
							if wSpec and wSpec.AmmoType == ammoId then
								ch:SetAttribute("AmmoReserve", newRes)
								ch:SetAttribute("AmmoReserveMax", maxRes)
							end
						end
					end
				end
			end
		end
	else
		local curArmor = tonumber(player:GetAttribute("Armor")) or 0
		if curArmor >= 100 then
			PlayerDataService.AddRewards(player, 60, 10, 4)
			label = "+60G (ARMOR FULL)"
		else
			local nextArmor = math.min(100, curArmor + drop.Amount)
			player:SetAttribute("Armor", nextArmor)
			label = string.format("+%d ARMOR", nextArmor - curArmor)
		end
	end

	local ev = ensureLootRemote()
	if ev then
		ev:FireClient(player, drop.Kind, label, drop.BasePos)
	end
end

function LootDropService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	local existing = Workspace:FindFirstChild("CombatLootDrops")
	if existing and existing:IsA("Folder") then
		existing:ClearAllChildren()
		lootFolder = existing
	else
		local f = Instance.new("Folder")
		f.Name = "CombatLootDrops"
		f.Parent = Workspace
		lootFolder = f
	end

	ensureLootRemote()

	loopThread = task.spawn(function()
		while isRunning do
			task.wait(0.12)
			if not isRunning then
				break
			end
			if #activeDrops == 0 then
				continue
			end
			local now = os.clock()
			local players = Players:GetPlayers()
			local pickupSq = PICKUP_RADIUS * PICKUP_RADIUS

			for i = #activeDrops, 1, -1 do
				local drop = activeDrops[i]
				if now >= drop.ExpiresAt or not drop.Part.Parent then
					if drop.Part.Parent then
						drop.Part:Destroy()
					end
					table.remove(activeDrops, i)
					continue
				end

				local pickedBy: Player? = nil
				local bestDistSq = pickupSq
				for _, p in ipairs(players) do
					-- Brief 2.5s killer priority so your own boss loot isn't sniped mid-fight
					if drop.OwnerUserId and p.UserId ~= drop.OwnerUserId and (drop.ExpiresAt - now) > (DESPAWN_SECONDS - 2.5) then
						continue
					end
					local ch = p.Character
					local hum = if ch then ch:FindFirstChildOfClass("Humanoid") else nil
					local root = if ch then ch:FindFirstChild("HumanoidRootPart") else nil
					if hum and hum.Health > 0 and root and root:IsA("BasePart") then
						local d = root.Position - drop.BasePos
						local dSq = d.X * d.X + d.Z * d.Z
						if dSq <= bestDistSq and math.abs(d.Y) <= 10 then
							bestDistSq = dSq
							pickedBy = p
						end
					end
				end

				if pickedBy then
					grantLootToPlayer(pickedBy, drop)
					if drop.Part.Parent then
						drop.Part:Destroy()
					end
					table.remove(activeDrops, i)
				end
			end
		end
	end)

	print("[Food Empire] LootDropService started (Physical Gold Bullion, Ammo Crates & Boss Loot Drops active)!")
end

function LootDropService.Stop(): ()
	isRunning = false
	if loopThread then
		task.cancel(loopThread)
		loopThread = nil
	end
	if lootFolder then
		lootFolder:ClearAllChildren()
	end
	table.clear(activeDrops)
end

return LootDropService
