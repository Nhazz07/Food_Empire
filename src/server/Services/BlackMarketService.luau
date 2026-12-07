--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local WeaponConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("WeaponConfig")
)
local BodyguardConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("BodyguardConfig")
)
local PlayerDataService = require("./PlayerDataService")
local BaseService = require("./BaseService")
local MonetizationService = require("./MonetizationService")
local SyndicateContractService = require("./SyndicateContractService")
local SyndicateFamilyService = require("./SyndicateFamilyService")
local CombatLockService = require("./CombatLockService")
local LootDropService = require("./LootDropService")

export type BlackMarketItemSpec = {
	Id: string,
	DisplayName: string,
	Icon: string,
	Price: number,
	RobuxItemId: string?,
	RobuxPrice: number?,
	RequiredLevel: number?,
	Category: string?,
	Rarity: string?,
	Description: string,
	Kind: "Weapon" | "Armor" | "Consumable",
	Damage: number?,
	Range: number?,
	Cooldown: number?,
	Pellets: number?,
	Spread: number?,
	AmmoType: WeaponConfig.AmmoTypeId?,
	AmmoLabel: string?,
	ReloadStyle: ("Magazine" | "ShellByShell")?,
	MagSize: number?,
	ReserveMax: number?,
	ReloadTime: number?,
	ShellStartTime: number?,
	ShellLoadTime: number?,
	ShellFinishTime: number?,
	AudioKey: ("PistolShot" | "ShotgunBlast" | "SMGShot")?,
	ModelStyle: string?,
	AccentColor: Color3,
	IsMelee: boolean?,
	AlwaysSuppressed: boolean?,
}

local BlackMarketService = {}

BlackMarketService.ORDER = {} :: { string }
BlackMarketService.ITEMS = {} :: { [string]: BlackMarketItemSpec }

-- Populate all weapons from shared WeaponConfig so server & client never drift
for _, weaponId in ipairs(WeaponConfig.WEAPON_ORDER) do
	local w = WeaponConfig.WEAPONS[weaponId]
	if w then
		local ammoSpec = WeaponConfig.AMMO_TYPES[w.AmmoType]
		table.insert(BlackMarketService.ORDER, weaponId)
		BlackMarketService.ITEMS[weaponId] = {
			Id = w.Id,
			DisplayName = w.DisplayName,
			Icon = w.Icon,
			Price = w.Price,
			RobuxItemId = w.RobuxItemId,
			RobuxPrice = w.RobuxPrice,
			RequiredLevel = w.RequiredLevel,
			Category = w.Category,
			Rarity = w.Rarity,
			Description = w.Description,
			Kind = "Weapon",
			Damage = w.Damage,
			Range = w.Range,
			Cooldown = w.Cooldown,
			Pellets = w.Pellets,
			Spread = w.Spread,
			AmmoType = w.AmmoType,
			AmmoLabel = if ammoSpec then ammoSpec.ShortName else w.AmmoType,
			ReloadStyle = w.ReloadType,
			MagSize = w.MagSize,
			ReserveMax = if ammoSpec then ammoSpec.MaxReserve else 96,
			ReloadTime = w.ReloadTime,
			ShellStartTime = 0.20,
			ShellLoadTime = w.ReloadTime,
			ShellFinishTime = w.ShellFinishTime or 0.24,
			AudioKey = w.AudioKey,
			ModelStyle = w.ModelStyle,
			AccentColor = w.AccentColor,
			IsMelee = w.IsMelee,
			AlwaysSuppressed = w.AlwaysSuppressed,
		}
	end
end

-- Add Player Tactical Protection & Healing Items (5x Gold Prices + Robux Option!)
table.insert(BlackMarketService.ORDER, "KevlarVest")
BlackMarketService.ITEMS.KevlarVest = {
	Id = "KevlarVest",
	DisplayName = "Kevlar Chef Armor",
	Icon = "ARMOR",
	Price = 2100,
	RobuxPrice = 29,
	RequiredLevel = 1,
	Category = "Armor",
	Rarity = "Rare",
	Description = "+100 Breakable Tactical Armor Shield. Absorbs bullet and melee damage before HP until depleted.",
	Kind = "Armor",
	AccentColor = Color3.fromRGB(68, 108, 148),
}

table.insert(BlackMarketService.ORDER, "Medkit")
BlackMarketService.ITEMS.Medkit = {
	Id = "Medkit",
	DisplayName = "Flash-Spice Medkit",
	Icon = "MED",
	Price = 750,
	RobuxPrice = 19,
	RequiredLevel = 1,
	Category = "Consumable",
	Rarity = "Common",
	Description = "Instant 100% Full Heal + 6-second adrenaline speed boost. Available anytime at low HP.",
	Kind = "Consumable",
	AccentColor = Color3.fromRGB(68, 128, 86),
}

local BLACK_MARKET_WARP_POS = Vector3.new(-264, 5.5, 130)
local BLACK_MARKET_LOOK_POS = Vector3.new(-295, 5.5, 130)
local SAFE_ZONE_RADIUS = 114

local isRunning = false
local smugglerWatcherThread: thread? = nil
local fireEv: RemoteEvent? = nil
local reloadEv: RemoteEvent? = nil
local ammoSyncEv: RemoteEvent? = nil
local sfxEv: RemoteEvent? = nil
local openUiEv: RemoteEvent? = nil
local combatFeedbackEv: RemoteEvent? = nil
local hostileKilledListeners: { (player: Player, hitModel: Model, weaponName: string) -> () } = {}
local lastFireAt: { [Player]: number } = {}

function BlackMarketService.OnHostileKilled(cb: (player: Player, hitModel: Model, weaponName: string) -> ()): ()
	table.insert(hostileKilledListeners, cb)
end

function BlackMarketService.NotifyHostileKilled(player: Player, hitModel: Model, weaponName: string): ()
	for _, cb in ipairs(hostileKilledListeners) do
		task.spawn(cb, player, hitModel, weaponName)
	end
end
local conns: { RBXScriptConnection } = {}
local charConns: { [Player]: RBXScriptConnection } = {}
local charRemoveConns: { [Player]: RBXScriptConnection } = {}

type WeaponMagState = {
	Mag: number,
	Reloading: boolean,
	ReloadToken: number,
}

-- Loaded magazine state per weapon; shared caliber reserves live authoritatively in PlayerDataService.AmmoInventory!
local playerMagState: { [Player]: { [string]: WeaponMagState } } = {}
local playerKillStreaks: { [Player]: { Count: number, LastKillAt: number } } = {}

local KILL_SCAVENGE_AMMO: { [WeaponConfig.AmmoTypeId]: number } = {
	Pistol9mm = 6,
	Shotgun12G = 2,
	SMG45 = 12,
	Rifle556 = 10,
	Sniper308 = 2,
}

local function emitCombatSFX(sfxName: string, origin: Vector3, excludePlayer: Player?): ()
	if not sfxEv then
		return
	end
	if excludePlayer then
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= excludePlayer then
				sfxEv:FireClient(p, sfxName, origin)
			end
		end
	else
		sfxEv:FireAllClients(sfxName, origin)
	end
end

function BlackMarketService.BroadcastSFX(sfxName: string, origin: Vector3): ()
	emitCombatSFX(sfxName, origin, nil)
end

local function playerOwnsWeapon(player: Player, weaponId: string): boolean
	local spec = BlackMarketService.ITEMS[weaponId]
	if not spec or spec.Kind ~= "Weapon" then
		return false
	end
	local profile = PlayerDataService.GetProfile(player)
	if profile.OwnedWeapons and profile.OwnedWeapons[weaponId] then
		return true
	end
	if spec.RobuxItemId and MonetizationService.HasPass(player, spec.RobuxItemId) then
		PlayerDataService.UnlockWeapon(player, weaponId)
		return true
	end
	return false
end

local function getReserveForWeapon(player: Player, spec: BlackMarketItemSpec): (number, number)
	local ammoType = spec.AmmoType or "Pistol9mm"
	local ammoSpec = WeaponConfig.AMMO_TYPES[ammoType]
	local maxRes = if ammoSpec then ammoSpec.MaxReserve else (spec.ReserveMax or 96)
	local cur = math.clamp(PlayerDataService.GetAmmo(player, ammoType), 0, maxRes)
	return cur, maxRes
end

local function getEffectiveMagSize(player: Player, weaponId: string, spec: BlackMarketItemSpec): number
	local baseMag = spec.MagSize or 12
	if PlayerDataService.HasWeaponMod(player, weaponId, "ExtendedMag") then
		return math.max(baseMag + 2, math.ceil(baseMag * 1.5))
	end
	return baseMag
end

local function ensureWeaponMag(player: Player, weaponId: string): WeaponMagState?
	local spec = BlackMarketService.ITEMS[weaponId]
	if not spec or spec.Kind ~= "Weapon" then
		return nil
	end
	local byWeapon = playerMagState[player]
	if not byWeapon then
		byWeapon = {}
		playerMagState[player] = byWeapon
	end
	local st = byWeapon[weaponId]
	if not st then
		st = {
			Mag = getEffectiveMagSize(player, weaponId, spec),
			Reloading = false,
			ReloadToken = 0,
		}
		byWeapon[weaponId] = st
	end
	return st
end

local function findPlayerWeaponTool(player: Player, weaponId: string): Tool?
	local char = player.Character
	if char then
		for _, ch in ipairs(char:GetChildren()) do
			if ch:IsA("Tool") and ch:GetAttribute("WeaponId") == weaponId then
				return ch
			end
		end
	end
	local bp = player:FindFirstChild("Backpack")
	if bp then
		for _, ch in ipairs(bp:GetChildren()) do
			if ch:IsA("Tool") and ch:GetAttribute("WeaponId") == weaponId then
				return ch
			end
		end
	end
	return nil
end

local function getEquippedWeaponIdForPlayer(player: Player): string?
	local char = player.Character
	if not char then
		return nil
	end
	local tool = char:FindFirstChildOfClass("Tool")
	if not tool then
		return nil
	end
	local wid = tool:GetAttribute("WeaponId")
	if typeof(wid) == "string" then
		return wid
	end
	return nil
end

local function applyWeaponMasteryFinish(tool: Tool, weaponId: string, skinId: string): ()
	local tier = WeaponConfig.MASTERY_TIERS[skinId] or WeaponConfig.MASTERY_TIERS.Standard
	tool:SetAttribute("MasterySkin", tier.Id)
	tool:SetAttribute("MasteryReloadMult", tier.ReloadMult)
	tool:SetAttribute("MasteryDamageMult", tier.DamageMult)

	for _, desc in ipairs(tool:GetDescendants()) do
		if desc:IsA("BasePart") and desc.Name ~= "MuzzleTip" and desc.Name ~= "GunsmithSuppressor" then
			-- Snapshot factory appearance once so switching back to Standard restores original colors cleanly
			if desc:GetAttribute("OrigR") == nil then
				desc:SetAttribute("OrigR", desc.Color.R)
				desc:SetAttribute("OrigG", desc.Color.G)
				desc:SetAttribute("OrigB", desc.Color.B)
				desc:SetAttribute("OrigMat", desc.Material.Name)
			end

			local lname = string.lower(desc.Name)
			local isAccent = (
				lname == "frontsight"
				or lname == "holoreddot"
				or lname == "crimsondot"
				or lname == "scopelens"
				or string.find(lname, "opticglass") ~= nil
				or string.find(lname, "opticreticle") ~= nil
				or string.find(lname, "tritium") ~= nil
				or string.find(lname, "sightdot") ~= nil
			)
			local isGrip = (desc.Name == "Handle" or string.find(lname, "grip") ~= nil or string.find(lname, "stock") ~= nil or string.find(lname, "butt") ~= nil or string.find(lname, "silk") ~= nil)
			if isAccent then
				continue
			end

			if tier.Id == "Standard" then
				local r = desc:GetAttribute("OrigR")
				local g = desc:GetAttribute("OrigG")
				local b = desc:GetAttribute("OrigB")
				local matName = desc:GetAttribute("OrigMat")
				if typeof(r) == "number" and typeof(g) == "number" and typeof(b) == "number" then
					desc.Color = Color3.new(r, g, b)
				end
				if typeof(matName) == "string" then
					local okM, enumVal = pcall(function()
						return (Enum.Material :: any)[matName]
					end)
					if okM and enumVal then
						desc.Material = enumVal
					end
				end
			elseif tier.Id == "Damascus" then
				if isGrip then
					desc.Color = Color3.fromRGB(32, 36, 44)
					desc.Material = Enum.Material.SmoothPlastic
				elseif string.find(lname, "blade") ~= nil or string.find(lname, "slide") ~= nil or string.find(lname, "barrel") ~= nil then
					desc.Color = Color3.fromRGB(182, 196, 214)
					desc.Material = Enum.Material.DiamondPlate
				else
					desc.Color = Color3.fromRGB(84, 96, 112)
					desc.Material = Enum.Material.Metal
				end
			elseif tier.Id == "Crimson" then
				if isGrip then
					desc.Color = Color3.fromRGB(24, 22, 26)
					desc.Material = Enum.Material.Leather
				elseif string.find(lname, "trim") ~= nil or string.find(lname, "tsuba") ~= nil or string.find(lname, "bolster") ~= nil or string.find(lname, "base") ~= nil then
					desc.Color = Color3.fromRGB(196, 162, 74)
					desc.Material = Enum.Material.Metal
				else
					desc.Color = Color3.fromRGB(148, 24, 34)
					desc.Material = Enum.Material.Metal
				end
			elseif tier.Id == "Gold" then
				if isGrip then
					desc.Color = Color3.fromRGB(18, 20, 24)
					desc.Material = Enum.Material.Leather
				elseif string.find(lname, "barrel") ~= nil or string.find(lname, "scope") ~= nil or string.find(lname, "tube") ~= nil then
					desc.Color = Color3.fromRGB(194, 152, 52)
					desc.Material = Enum.Material.Metal
				else
					desc.Color = Color3.fromRGB(232, 188, 62)
					desc.Material = Enum.Material.Metal
				end
			end
		end
	end
end

local function syncToolGunsmithAttachments(player: Player, weaponId: string, tool: Tool): ()
	local hasSup = PlayerDataService.HasWeaponMod(player, weaponId, "Suppressor")
	local hasExt = PlayerDataService.HasWeaponMod(player, weaponId, "ExtendedMag")
	local hasHvy = PlayerDataService.HasWeaponMod(player, weaponId, "HeavyBarrel")
	tool:SetAttribute("Mod_Suppressor", hasSup)
	tool:SetAttribute("Mod_ExtendedMag", hasExt)
	tool:SetAttribute("Mod_HeavyBarrel", hasHvy)
	applyWeaponMasteryFinish(tool, weaponId, PlayerDataService.GetWeaponSkin(player, weaponId))

	if hasSup and not tool:FindFirstChild("GunsmithSuppressor") then
		local handle = tool:FindFirstChild("Handle")
		local muzzle = tool:FindFirstChild("MuzzleTip")
		if handle and handle:IsA("BasePart") and muzzle and muzzle:IsA("BasePart") then
			local sup = Instance.new("Part")
			sup.Name = "GunsmithSuppressor"
			sup.Shape = Enum.PartType.Cylinder
			sup.Size = Vector3.new(0.92, 0.28, 0.28)
			sup.Color = Color3.fromRGB(22, 24, 30)
			sup.Material = Enum.Material.Metal
			sup.CanCollide = false
			sup.CanTouch = false
			sup.CanQuery = false
			sup.Massless = true
			sup.CFrame = muzzle.CFrame * CFrame.new(0, 0, -0.42) * CFrame.Angles(0, math.rad(90), 0)
			sup.Parent = tool
			local w = Instance.new("WeldConstraint")
			w.Part0 = handle
			w.Part1 = sup
			w.Parent = sup
		end
	end
end

local function syncToolAmmoAttributes(player: Player, weaponId: string): ()
	local spec = BlackMarketService.ITEMS[weaponId]
	local st = ensureWeaponMag(player, weaponId)
	local tool = findPlayerWeaponTool(player, weaponId)
	if not spec or not st or not tool then
		return
	end
	local reserve, reserveMax = getReserveForWeapon(player, spec)
	local maxMag = getEffectiveMagSize(player, weaponId, spec)
	tool:SetAttribute("AmmoMag", st.Mag)
	tool:SetAttribute("AmmoMaxMag", maxMag)
	tool:SetAttribute("AmmoReserve", reserve)
	tool:SetAttribute("AmmoReserveMax", reserveMax)
	tool:SetAttribute("AmmoType", spec.AmmoType or "Pistol9mm")
	tool:SetAttribute("AmmoLabel", spec.AmmoLabel or "9mm")
	tool:SetAttribute("ReloadStyle", spec.ReloadStyle or "Magazine")
	tool:SetAttribute("IsReloading", st.Reloading)
	syncToolGunsmithAttachments(player, weaponId, tool)
end

local function sendWeaponAmmoSync(
	player: Player,
	eventType: string,
	weaponId: string,
	extra: { [string]: any }?
): ()
	local spec = BlackMarketService.ITEMS[weaponId]
	local st = ensureWeaponMag(player, weaponId)
	if not ammoSyncEv or not spec or not st or not player.Parent then
		return
	end
	local reserve, reserveMax = getReserveForWeapon(player, spec)
	local maxMag = getEffectiveMagSize(player, weaponId, spec)
	local payload: { [string]: any } = {
		Type = eventType,
		WeaponId = weaponId,
		Mag = st.Mag,
		MaxMag = maxMag,
		Reserve = reserve,
		ReserveMax = reserveMax,
		AmmoType = spec.AmmoType or "Pistol9mm",
		AmmoLabel = spec.AmmoLabel or "9mm",
		ReloadStyle = spec.ReloadStyle or "Magazine",
		IsReloading = st.Reloading,
	}
	if extra then
		for k, v in pairs(extra) do
			payload[k] = v
		end
	end
	ammoSyncEv:FireClient(player, payload)
end

local function syncAllWeaponsForAmmoType(player: Player, ammoType: WeaponConfig.AmmoTypeId, skipWeaponId: string?): ()
	for _, weaponId in ipairs(WeaponConfig.WEAPON_ORDER) do
		local spec = BlackMarketService.ITEMS[weaponId]
		if spec and spec.AmmoType == ammoType and playerOwnsWeapon(player, weaponId) then
			syncToolAmmoAttributes(player, weaponId)
			if weaponId ~= skipWeaponId then
				sendWeaponAmmoSync(player, "Update", weaponId, nil)
			end
		end
	end
end

local function sendFullAmmoSync(player: Player): ()
	if not ammoSyncEv or not player.Parent then
		return
	end
	local weaponsPayload: { [string]: any } = {}
	for _, weaponId in ipairs(WeaponConfig.WEAPON_ORDER) do
		local spec = BlackMarketService.ITEMS[weaponId]
		if spec and playerOwnsWeapon(player, weaponId) then
			local st = ensureWeaponMag(player, weaponId)
			if st then
				syncToolAmmoAttributes(player, weaponId)
				local reserve, reserveMax = getReserveForWeapon(player, spec)
				local maxMag = getEffectiveMagSize(player, weaponId, spec)
				weaponsPayload[weaponId] = {
					Mag = st.Mag,
					MaxMag = maxMag,
					Reserve = reserve,
					ReserveMax = reserveMax,
					AmmoType = spec.AmmoType or "Pistol9mm",
					AmmoLabel = spec.AmmoLabel or "9mm",
					ReloadStyle = spec.ReloadStyle or "Magazine",
					IsReloading = st.Reloading,
				}
			end
		end
	end
	ammoSyncEv:FireClient(player, {
		Type = "Full",
		Weapons = weaponsPayload,
	})
end

local function cancelReload(player: Player, weaponId: string, notifyClient: boolean): ()
	local byWeapon = playerMagState[player]
	if not byWeapon then
		return
	end
	local st = byWeapon[weaponId]
	if not st or not st.Reloading then
		return
	end
	st.Reloading = false
	st.ReloadToken += 1
	syncToolAmmoAttributes(player, weaponId)
	if notifyClient then
		sendWeaponAmmoSync(player, "ReloadCancel", weaponId, nil)
	end
end

local function cancelAllReloads(player: Player, notifyClient: boolean): ()
	local byWeapon = playerMagState[player]
	if not byWeapon then
		return
	end
	for weaponId, st in pairs(byWeapon) do
		if st.Reloading then
			st.Reloading = false
			st.ReloadToken += 1
			syncToolAmmoAttributes(player, weaponId)
			if notifyClient then
				sendWeaponAmmoSync(player, "ReloadCancel", weaponId, nil)
			end
		end
	end
end

local function grantKillAmmoBonus(player: Player, usedWeaponId: string?): ()
	local ammoType: WeaponConfig.AmmoTypeId = "Pistol9mm"
	if usedWeaponId then
		local spec = BlackMarketService.ITEMS[usedWeaponId]
		if spec and spec.AmmoType then
			ammoType = spec.AmmoType
		end
	end
	local ammoSpec = WeaponConfig.AMMO_TYPES[ammoType]
	if not ammoSpec then
		return
	end
	local bonus = KILL_SCAVENGE_AMMO[ammoType] or 6
	local before = PlayerDataService.GetAmmo(player, ammoType)
	if before < ammoSpec.MaxReserve then
		PlayerDataService.AddAmmo(player, ammoType, bonus, ammoSpec.MaxReserve)
		syncAllWeaponsForAmmoType(player, ammoType, nil)
	end
end

local function isInsideOwnBase(player: Player, pos: Vector3): boolean
	local slot = BaseService.GetPlayerBaseSlot(player)
	if not slot then return false end
	local base = BaseService.GetBaseModel(slot)
	if not base or not base.PrimaryPart then return false end
	local d = pos - base.PrimaryPart.Position
	return math.abs(d.X) <= SAFE_ZONE_RADIUS and math.abs(d.Z) <= SAFE_ZONE_RADIUS
end

function BlackMarketService.SpawnBulletTracer(fromPos: Vector3, toPos: Vector3, color: Color3): ()
	local delta = toPos - fromPos
	local len = delta.Magnitude
	if len < 0.5 then return end

	local beam = Instance.new("Part")
	beam.Name = "BulletTracer"
	beam.Size = Vector3.new(0.20, 0.20, len)
	beam.CFrame = CFrame.lookAt((fromPos + toPos) * 0.5, toPos)
	beam.Color = color
	beam.Material = Enum.Material.Neon
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanTouch = false
	beam.CanQuery = false
	beam.CastShadow = false
	beam.Parent = Workspace

	task.delay(0.085, function()
		if beam.Parent then
			beam:Destroy()
		end
	end)
end

-- Cinematic Steel-on-Steel Blade Clash VFX when Ninja Mafia vs Samurai Mafia (or Katana vs Katana) fight!
function BlackMarketService.SpawnBladeClashVFX(clashPos: Vector3, styleA: string, styleB: string): ()
	local isCrossStyle = (styleA ~= styleB)
	local anchor = Instance.new("Part")
	anchor.Name = "BladeClashVFX"
	anchor.Size = Vector3.new(0.6, 0.6, 0.6)
	anchor.CFrame = CFrame.new(clashPos)
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.Parent = Workspace

	-- 1. Forged-Steel Metallic Spark Shower
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 232, 168), Color3.fromRGB(234, 148, 56))
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.38), NumberSequenceKeypoint.new(1, 0) })
	sparks.Lifetime = NumberRange.new(0.18, 0.36)
	sparks.Speed = NumberRange.new(16, 30)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Drag = 4
	sparks.LightEmission = 0.85
	sparks.Parent = anchor
	sparks:Emit(if isCrossStyle then 24 else 14)

	-- 2. Shadow-Step Ink/Smoke Burst when Ninja clashes with Samurai!
	if styleA == "Ninja" or styleB == "Ninja" then
		local smoke = Instance.new("ParticleEmitter")
		smoke.Color = ColorSequence.new(Color3.fromRGB(36, 40, 50), Color3.fromRGB(92, 98, 112))
		smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
		smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 3.8) })
		smoke.Lifetime = NumberRange.new(0.28, 0.52)
		smoke.Speed = NumberRange.new(6, 14)
		smoke.SpreadAngle = Vector2.new(180, 180)
		smoke.Parent = anchor
		smoke:Emit(14)
	end

	-- 3. Twin Crossed Steel & Crimson Slash Arcs
	local slashA = Instance.new("Part")
	slashA.Name = "SlashArcA"
	slashA.Size = Vector3.new(0.16, 0.45, if isCrossStyle then 6.4 else 4.8)
	slashA.CFrame = CFrame.new(clashPos) * CFrame.Angles(math.rad(math.random(-25, 25)), math.rad(math.random(0, 180)), math.rad(35))
	slashA.Color = if styleA == "Samurai" then Color3.fromRGB(218, 54, 62) else Color3.fromRGB(178, 198, 228)
	slashA.Material = Enum.Material.Neon
	slashA.Transparency = 0.22
	slashA.Anchored = true
	slashA.CanCollide = false
	slashA.CanTouch = false
	slashA.CanQuery = false
	slashA.Parent = Workspace

	local slashB = slashA:Clone()
	slashB.Name = "SlashArcB"
	slashB.CFrame = CFrame.new(clashPos) * CFrame.Angles(math.rad(math.random(-25, 25)), math.rad(math.random(0, 180)), math.rad(-35))
	slashB.Color = if styleB == "Samurai" then Color3.fromRGB(224, 64, 72) else Color3.fromRGB(238, 224, 178)
	slashB.Parent = Workspace

	-- 4. Subtle Steel Shockwave Ring
	local ring = Instance.new("Part")
	ring.Name = "ClashShockRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.14, 1.8, 1.8)
	ring.CFrame = CFrame.new(clashPos) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = if isCrossStyle then Color3.fromRGB(232, 184, 96) else Color3.fromRGB(210, 214, 224)
	ring.Material = Enum.Material.SmoothPlastic
	ring.Transparency = 0.35
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanTouch = false
	ring.CanQuery = false
	ring.Parent = Workspace

	task.spawn(function()
		for i = 1, 7 do
			if not ring.Parent then break end
			local s = 1.8 + i * (if isCrossStyle then 1.05 else 0.72)
			ring.Size = Vector3.new(0.12, s, s)
			ring.Transparency = 0.35 + (i / 7) * 0.65
			if slashA.Parent then slashA.Transparency = 0.22 + (i / 7) * 0.78 end
			if slashB.Parent then slashB.Transparency = 0.22 + (i / 7) * 0.78 end
			task.wait(0.025)
		end
		if slashA.Parent then slashA:Destroy() end
		if slashB.Parent then slashB:Destroy() end
		if ring.Parent then ring:Destroy() end
	end)

	task.delay(0.75, function()
		if anchor.Parent then anchor:Destroy() end
	end)
end

-- Preserves existing StreetPistol, PepperShotgun & TacticalSMG models intact,
-- and builds distinct sculpted realistic models for the 6 new expansion weapons!
local function buildGunTool(weaponId: string): Tool
	local spec = BlackMarketService.ITEMS[weaponId]
	local tool = Instance.new("Tool")
	tool.Name = if spec then spec.DisplayName else weaponId
	tool.ToolTip = if spec then spec.Description else "Black Market Gun"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	tool:SetAttribute("WeaponId", weaponId)
	tool.Grip = CFrame.new(0, -0.25, 0.15)

	local darkSteel = Color3.fromRGB(38, 42, 50)
	local brushedSteel = Color3.fromRGB(116, 124, 138)
	local chromeSilver = Color3.fromRGB(196, 204, 216)
	local polymerGrip = Color3.fromRGB(24, 26, 32)
	local woodStock = Color3.fromRGB(122, 68, 36)
	local goldTrim = Color3.fromRGB(228, 176, 48)
	local crimsonAccent = Color3.fromRGB(218, 38, 56)
	local oliveTactical = Color3.fromRGB(58, 68, 56)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.22, 0.84, 0.34)
	handle.Color = if weaponId == "GoldenEmperorPistol" then Color3.fromRGB(242, 236, 224) else polymerGrip
	handle.Material = Enum.Material.SmoothPlastic
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool

	local function gPart(name: string, sz: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?, transparency: number?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = sz
		p.Color = col
		p.Material = mat
		if shape then p.Shape = shape end
		if transparency then p.Transparency = transparency end
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.CFrame = handle.CFrame * relCF
		p.Parent = tool
		local w = Instance.new("WeldConstraint")
		w.Part0 = handle
		w.Part1 = p
		w.Parent = p
		return p
	end

	-- True Hollow See-Through Combat Arena Reflex / EOTech Holographic Sight (ZERO solid black blocking cube!)
	-- Sight center sits cleanly at Y = yBase + 0.145!
	local function addOpenHoloSight(zCenter: number, yBase: number, frameCol: Color3, dotCol: Color3): ()
		-- Low rail clamp base
		gPart("OpticMountBase", Vector3.new(0.20, 0.05, 0.44), CFrame.new(0, yBase + 0.015, zCenter), frameCol, Enum.Material.Metal, nil)
		-- Razor-thin hollow perimeter window frame (Left / Right / Top hood)
		gPart("OpticFrameL", Vector3.new(0.032, 0.24, 0.14), CFrame.new(-0.145, yBase + 0.145, zCenter), frameCol, Enum.Material.Metal, nil)
		gPart("OpticFrameR", Vector3.new(0.032, 0.24, 0.14), CFrame.new(0.145, yBase + 0.145, zCenter), frameCol, Enum.Material.Metal, nil)
		gPart("OpticFrameTop", Vector3.new(0.322, 0.032, 0.14), CFrame.new(0, yBase + 0.275, zCenter), frameCol, Enum.Material.Metal, nil)
		-- Sleek angled side protective ears
		gPart("OpticEarL", Vector3.new(0.025, 0.10, 0.28), CFrame.new(-0.148, yBase + 0.075, zCenter - 0.02), darkSteel, Enum.Material.Metal, nil)
		gPart("OpticEarR", Vector3.new(0.025, 0.10, 0.28), CFrame.new(0.148, yBase + 0.075, zCenter - 0.02), darkSteel, Enum.Material.Metal, nil)
		-- Crystal-clear anti-glare reflex glass pane
		gPart("OpticGlass", Vector3.new(0.258, 0.215, 0.012), CFrame.new(0, yBase + 0.145, zCenter), Color3.fromRGB(160, 224, 255), Enum.Material.Glass, nil, 0.88)
		-- Crisp floating Neon Reticle Micro-Dot dead center of the hollow window!
		gPart("OpticReticleDot", Vector3.new(0.026, 0.026, 0.016), CFrame.new(0, yBase + 0.145, zCenter), dotCol, Enum.Material.Neon, nil)
	end

	-- True Open Split U-Notch Tritium Iron Sights (aim cleanly BETWEEN the two rear posts onto the glowing front dot!)
	local function addOpenIronSights(yTop: number, zRear: number, zFront: number, postCol: Color3, rearDotCol: Color3, frontDotCol: Color3): ()
		-- Split Left & Right rear sight posts leaving a wide open center channel!
		gPart("RearSightL", Vector3.new(0.055, 0.085, 0.09), CFrame.new(-0.078, yTop + 0.042, zRear), postCol, Enum.Material.Metal, nil)
		gPart("RearSightR", Vector3.new(0.055, 0.085, 0.09), CFrame.new(0.078, yTop + 0.042, zRear), postCol, Enum.Material.Metal, nil)
		gPart("RearTritiumL", Vector3.new(0.022, 0.022, 0.015), CFrame.new(-0.076, yTop + 0.055, zRear + 0.046), rearDotCol, Enum.Material.Neon, nil)
		gPart("RearTritiumR", Vector3.new(0.022, 0.022, 0.015), CFrame.new(0.076, yTop + 0.055, zRear + 0.046), rearDotCol, Enum.Material.Neon, nil)
		-- Crisp slim front blade & glowing front tritium dot at the exact same sightline Y!
		gPart("FrontSightPost", Vector3.new(0.036, 0.085, 0.09), CFrame.new(0, yTop + 0.042, zFront), postCol, Enum.Material.Metal, nil)
		gPart("FrontSightDot", Vector3.new(0.028, 0.028, 0.020), CFrame.new(0, yTop + 0.055, zFront + 0.046), frontDotCol, Enum.Material.Neon, nil)
	end

	-- Sleek segmented top Picatinny rail teeth
	local function addPicatinnyRail(yTop: number, zStart: number, zEnd: number, railCol: Color3): ()
		local len = math.abs(zEnd - zStart)
		local midZ = (zStart + zEnd) * 0.5
		gPart("PicatinnyBase", Vector3.new(0.15, 0.04, len), CFrame.new(0, yTop + 0.018, midZ), railCol, Enum.Material.Metal, nil)
	end

	-- Common Ergonomic Trigger Guard & Curved Metallic Trigger
	gPart("TriggerGuardBottom", Vector3.new(0.11, 0.055, 0.38), CFrame.new(0, 0.16, -0.32), darkSteel, Enum.Material.Metal, nil)
	gPart("TriggerGuardFront", Vector3.new(0.11, 0.24, 0.055), CFrame.new(0, 0.27, -0.49), darkSteel, Enum.Material.Metal, nil)
	gPart("Trigger", Vector3.new(0.055, 0.19, 0.08), CFrame.new(0, 0.27, -0.30) * CFrame.Angles(math.rad(22), 0, 0), brushedSteel, Enum.Material.Metal, nil)

	if weaponId == "PepperShotgun" then
		-- Tactical Combat Pump Shotgun: Sculpted low walnut stock (never blocks ADS!), machined receiver & Open Ghost-Ring Sight!
		gPart("WoodStockNeck", Vector3.new(0.22, 0.30, 0.62), CFrame.new(0, 0.34, 0.44) * CFrame.Angles(math.rad(-14), 0, 0), woodStock, Enum.Material.Wood, nil)
		gPart("WoodStock", Vector3.new(0.24, 0.46, 0.92), CFrame.new(0, 0.22, 1.06) * CFrame.Angles(math.rad(-6), 0, 0), woodStock, Enum.Material.Wood, nil)
		gPart("ButtPad", Vector3.new(0.25, 0.50, 0.11), CFrame.new(0, 0.19, 1.54) * CFrame.Angles(math.rad(-6), 0, 0), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("Receiver", Vector3.new(0.28, 0.42, 1.24), CFrame.new(0, 0.50, -0.38), darkSteel, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.295, 0.15, 0.44), CFrame.new(0.01, 0.54, -0.44), chromeSilver, Enum.Material.Metal, nil)
		gPart("UpperBarrel", Vector3.new(2.55, 0.20, 0.20), CFrame.new(0, 0.60, -2.18) * CFrame.Angles(0, math.rad(90), 0), darkSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("MagTube", Vector3.new(2.05, 0.18, 0.18), CFrame.new(0, 0.39, -1.94) * CFrame.Angles(0, math.rad(90), 0), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BarrelClamp", Vector3.new(0.23, 0.38, 0.16), CFrame.new(0, 0.50, -2.76), darkSteel, Enum.Material.Metal, nil)
		gPart("PumpForeGrip", Vector3.new(0.32, 0.30, 0.94), CFrame.new(0, 0.38, -1.78), woodStock, Enum.Material.Wood, nil)
		-- Open Ghost-Ring Iron Sight (Sightline Y = 0.77)
		addOpenIronSights(0.71, 0.12, -3.26, darkSteel, Color3.fromRGB(110, 236, 148), Color3.fromRGB(255, 214, 72))
		gPart("MuzzleTip", Vector3.new(0.20, 0.20, 0.10), CFrame.new(0, 0.60, -3.46), Color3.fromRGB(16, 18, 22), Enum.Material.Metal, nil)
	elseif weaponId == "TacticalSMG" then
		-- Sleek MPX-Style Tactical SMG: Compact rail receiver, wire collapsible stock, gold accents & Open Hollow Red-Dot!
		gPart("UpperReceiver", Vector3.new(0.26, 0.40, 1.32), CFrame.new(0, 0.54, -0.42), darkSteel, Enum.Material.Metal, nil)
		gPart("LowerReceiver", Vector3.new(0.24, 0.22, 0.92), CFrame.new(0, 0.34, -0.44), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("EjectionPort", Vector3.new(0.275, 0.13, 0.34), CFrame.new(0.01, 0.57, -0.46), chromeSilver, Enum.Material.Metal, nil)
		gPart("ChargingHandle", Vector3.new(0.14, 0.08, 0.14), CFrame.new(0, 0.68, 0.26), brushedSteel, Enum.Material.Metal, nil)
		addPicatinnyRail(0.74, 0.20, -1.86, goldTrim)
		gPart("ExtendedMag", Vector3.new(0.18, 1.02, 0.28), CFrame.new(0, -0.14, -0.78) * CFrame.Angles(math.rad(-14), 0, 0), darkSteel, Enum.Material.Metal, nil)
		gPart("MagBase", Vector3.new(0.21, 0.10, 0.32), CFrame.new(0, -0.64, -0.90) * CFrame.Angles(math.rad(-14), 0, 0), goldTrim, Enum.Material.Metal, nil)
		gPart("Handguard", Vector3.new(0.27, 0.34, 0.90), CFrame.new(0, 0.52, -1.50), polymerGrip, Enum.Material.Metal, nil)
		gPart("HandguardVentL", Vector3.new(0.04, 0.10, 0.72), CFrame.new(-0.14, 0.52, -1.50), goldTrim, Enum.Material.Metal, nil)
		gPart("HandguardVentR", Vector3.new(0.04, 0.10, 0.72), CFrame.new(0.14, 0.52, -1.50), goldTrim, Enum.Material.Metal, nil)
		gPart("VerticalForeGrip", Vector3.new(0.18, 0.50, 0.20), CFrame.new(0, 0.14, -1.50), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("SuppressorBarrel", Vector3.new(1.08, 0.23, 0.23), CFrame.new(0, 0.54, -2.38) * CFrame.Angles(0, math.rad(90), 0), darkSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("StockRailL", Vector3.new(0.05, 0.06, 0.88), CFrame.new(-0.10, 0.44, 0.68), darkSteel, Enum.Material.Metal, nil)
		gPart("StockRailR", Vector3.new(0.05, 0.06, 0.88), CFrame.new(0.10, 0.44, 0.68), darkSteel, Enum.Material.Metal, nil)
		gPart("StockButt", Vector3.new(0.22, 0.48, 0.12), CFrame.new(0, 0.36, 1.12), polymerGrip, Enum.Material.SmoothPlastic, nil)
		-- Open Hollow Holographic Sight (Sightline Y = 0.78 + 0.145 = 0.925!)
		addOpenHoloSight(-0.42, 0.78, darkSteel, Color3.fromRGB(255, 68, 72))
		gPart("MuzzleTip", Vector3.new(0.18, 0.18, 0.10), CFrame.new(0, 0.54, -2.92), Color3.fromRGB(16, 18, 22), Enum.Material.Metal, nil)
	elseif weaponId == "SilencedDeagle" then
		-- Enforcer Heavy Pistol: Sculpted brushed chrome slide, serrations, under-laser, cylindrical suppressor & Open U-Notch Tritium Sights!
		gPart("MagBasePlate", Vector3.new(0.25, 0.10, 0.40), CFrame.new(0, -0.44, 0.02), chromeSilver, Enum.Material.Metal, nil)
		gPart("LowerFrame", Vector3.new(0.23, 0.21, 1.56), CFrame.new(0, 0.42, -0.54), darkSteel, Enum.Material.Metal, nil)
		gPart("HeavySlide", Vector3.new(0.25, 0.30, 1.66), CFrame.new(0, 0.64, -0.56), chromeSilver, Enum.Material.Metal, nil)
		gPart("SlideTopBevel", Vector3.new(0.19, 0.04, 1.62), CFrame.new(0, 0.80, -0.56), brushedSteel, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.26, 0.14, 0.38), CFrame.new(0.01, 0.68, -0.34), darkSteel, Enum.Material.Metal, nil)
		gPart("Hammer", Vector3.new(0.08, 0.14, 0.12), CFrame.new(0, 0.64, 0.28) * CFrame.Angles(math.rad(-24), 0, 0), darkSteel, Enum.Material.Metal, nil)
		gPart("UnderLaser", Vector3.new(0.19, 0.14, 0.52), CFrame.new(0, 0.26, -1.02), polymerGrip, Enum.Material.Metal, nil)
		gPart("Suppressor", Vector3.new(0.98, 0.21, 0.21), CFrame.new(0, 0.63, -1.86) * CFrame.Angles(0, math.rad(90), 0), polymerGrip, Enum.Material.Metal, Enum.PartType.Cylinder)
		-- Open Split U-Notch Cyan Tritium Iron Sights (Sightline Y = 0.82 + 0.055 = 0.875)
		addOpenIronSights(0.82, 0.20, -1.32, darkSteel, Color3.fromRGB(100, 212, 255), Color3.fromRGB(58, 206, 255))
		gPart("MuzzleTip", Vector3.new(0.18, 0.18, 0.08), CFrame.new(0, 0.63, -2.36), Color3.fromRGB(14, 16, 20), Enum.Material.Metal, nil)
	elseif weaponId == "AutoCombatShotgun" then
		-- Breacher Combat Shotgun: Matte tactical frame, ventilated heat-shield, violet trim & Open Hollow Reflex Optic!
		gPart("BufferNeck", Vector3.new(0.18, 0.22, 0.72), CFrame.new(0, 0.42, 0.54), darkSteel, Enum.Material.Metal, nil)
		gPart("TacStock", Vector3.new(0.24, 0.52, 0.56), CFrame.new(0, 0.34, 1.06), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("Receiver", Vector3.new(0.30, 0.44, 1.38), CFrame.new(0, 0.52, -0.42), darkSteel, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.315, 0.15, 0.46), CFrame.new(0.01, 0.56, -0.44), brushedSteel, Enum.Material.Metal, nil)
		addPicatinnyRail(0.74, 0.18, -1.24, brushedSteel)
		gPart("HeatShield", Vector3.new(0.27, 0.24, 1.98), CFrame.new(0, 0.62, -2.02), darkSteel, Enum.Material.Metal, nil)
		gPart("ExtendedTube", Vector3.new(2.28, 0.21, 0.21), CFrame.new(0, 0.38, -2.06) * CFrame.Angles(0, math.rad(90), 0), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("RibbedPump", Vector3.new(0.34, 0.30, 1.04), CFrame.new(0, 0.38, -1.78), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("VioletStripe", Vector3.new(0.315, 0.08, 0.92), CFrame.new(0, 0.54, -0.46), Color3.fromRGB(168, 74, 236), Enum.Material.Metal, nil)
		-- Open Hollow Reflex Optic (Sightline Y = 0.78 + 0.145 = 0.925!)
		addOpenHoloSight(-0.36, 0.78, darkSteel, Color3.fromRGB(204, 108, 255))
		gPart("MuzzleTip", Vector3.new(0.24, 0.24, 0.12), CFrame.new(0, 0.62, -3.22), Color3.fromRGB(16, 18, 22), Enum.Material.Metal, nil)
	elseif weaponId == "SyndicateCarbine" then
		-- Syndicate 5.56 Carbine (M4/HK416 Combat Arena Silhouette): Slim receiver, M-LOK rail, collapsible stock & Open Reflex Sight!
		gPart("BufferTube", Vector3.new(0.92, 0.19, 0.19), CFrame.new(0, 0.50, 0.66) * CFrame.Angles(0, math.rad(90), 0), darkSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("CarbineStock", Vector3.new(0.22, 0.52, 0.46), CFrame.new(0, 0.38, 1.12), oliveTactical, Enum.Material.SmoothPlastic, nil)
		gPart("StockPad", Vector3.new(0.23, 0.54, 0.08), CFrame.new(0, 0.38, 1.36), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("UpperReceiver", Vector3.new(0.27, 0.42, 1.44), CFrame.new(0, 0.54, -0.46), darkSteel, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.285, 0.14, 0.42), CFrame.new(0.01, 0.58, -0.50), chromeSilver, Enum.Material.Metal, nil)
		gPart("ChargingHandle", Vector3.new(0.18, 0.07, 0.12), CFrame.new(0, 0.68, 0.28), brushedSteel, Enum.Material.Metal, nil)
		addPicatinnyRail(0.75, 0.22, -2.48, darkSteel)
		gPart("RifleMag", Vector3.new(0.19, 1.04, 0.36), CFrame.new(0, -0.18, -0.84) * CFrame.Angles(math.rad(-16), 0, 0), polymerGrip, Enum.Material.Metal, nil)
		gPart("MagFloorplate", Vector3.new(0.21, 0.08, 0.38), CFrame.new(0, -0.70, -0.98) * CFrame.Angles(math.rad(-16), 0, 0), oliveTactical, Enum.Material.SmoothPlastic, nil)
		gPart("RailHandguard", Vector3.new(0.29, 0.36, 1.42), CFrame.new(0, 0.54, -1.86), oliveTactical, Enum.Material.Metal, nil)
		gPart("GasBlock", Vector3.new(0.18, 0.24, 0.22), CFrame.new(0, 0.60, -2.62), darkSteel, Enum.Material.Metal, nil)
		gPart("AngledGrip", Vector3.new(0.18, 0.34, 0.36), CFrame.new(0, 0.25, -1.78) * CFrame.Angles(math.rad(28), 0, 0), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("Barrel", Vector3.new(1.18, 0.16, 0.16), CFrame.new(0, 0.56, -3.04) * CFrame.Angles(0, math.rad(90), 0), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("FlashHider", Vector3.new(0.22, 0.22, 0.28), CFrame.new(0, 0.56, -3.62), darkSteel, Enum.Material.Metal, nil)
		-- Open Hollow Tactical Holographic Sight (Sightline Y = 0.79 + 0.145 = 0.935!)
		addOpenHoloSight(-0.44, 0.79, darkSteel, Color3.fromRGB(68, 255, 134))
		gPart("MuzzleTip", Vector3.new(0.18, 0.18, 0.10), CFrame.new(0, 0.56, -3.76), Color3.fromRGB(16, 18, 22), Enum.Material.Metal, nil)
	elseif weaponId == "ShadowSniper" then
		-- Shadow .308 Precision Sniper: Skeletonized chassis, fluted barrel, multi-port brake & detailed dual-ring sniper optic!
		gPart("SniperStockFrame", Vector3.new(0.22, 0.18, 1.38), CFrame.new(0, 0.48, 0.88), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("SniperStockStrut", Vector3.new(0.20, 0.14, 1.15), CFrame.new(0, 0.20, 0.88) * CFrame.Angles(math.rad(-10), 0, 0), darkSteel, Enum.Material.Metal, nil)
		gPart("SniperButtPad", Vector3.new(0.24, 0.56, 0.14), CFrame.new(0, 0.34, 1.54), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("CheekRiser", Vector3.new(0.26, 0.14, 0.62), CFrame.new(0, 0.62, 0.90), darkSteel, Enum.Material.SmoothPlastic, nil)
		gPart("ChassisBody", Vector3.new(0.28, 0.42, 2.26), CFrame.new(0, 0.52, -0.82), darkSteel, Enum.Material.Metal, nil)
		addPicatinnyRail(0.73, 0.20, -1.85, darkSteel)
		gPart("BoxMag", Vector3.new(0.22, 0.62, 0.44), CFrame.new(0, 0.04, -0.78), brushedSteel, Enum.Material.Metal, nil)
		gPart("BoltKnob", Vector3.new(0.32, 0.10, 0.10), CFrame.new(0.24, 0.60, -0.18), chromeSilver, Enum.Material.Metal, nil)
		gPart("ScopeRingRear", Vector3.new(0.24, 0.26, 0.12), CFrame.new(0, 0.86, -0.28), darkSteel, Enum.Material.Metal, nil)
		gPart("ScopeRingFront", Vector3.new(0.24, 0.26, 0.12), CFrame.new(0, 0.86, -0.96), darkSteel, Enum.Material.Metal, nil)
		gPart("ScopeTube", Vector3.new(1.48, 0.22, 0.22), CFrame.new(0, 0.98, -0.62) * CFrame.Angles(0, math.rad(90), 0), polymerGrip, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("ScopeLens", Vector3.new(0.28, 0.30, 0.30), CFrame.new(0, 0.98, -1.40) * CFrame.Angles(0, math.rad(90), 0), goldTrim, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("LongBarrel", Vector3.new(2.28, 0.18, 0.18), CFrame.new(0, 0.58, -3.00) * CFrame.Angles(0, math.rad(90), 0), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("MuzzleBrake", Vector3.new(0.28, 0.24, 0.38), CFrame.new(0, 0.58, -4.22), darkSteel, Enum.Material.Metal, nil)
		gPart("MuzzleTip", Vector3.new(0.18, 0.18, 0.10), CFrame.new(0, 0.58, -4.44), Color3.fromRGB(14, 16, 20), Enum.Material.Metal, nil)
	elseif weaponId == "GoldenEmperorPistol" then
		-- Mythic 24K Gold Precision Pistol: Ivory grip, sculpted 24K gold slide, vented compensator & Open U-Notch Gold Tritium Sights!
		gPart("MagBasePlate", Vector3.new(0.25, 0.10, 0.40), CFrame.new(0, -0.44, 0.02), goldTrim, Enum.Material.Metal, nil)
		gPart("LowerFrame", Vector3.new(0.23, 0.20, 1.44), CFrame.new(0, 0.41, -0.48), darkSteel, Enum.Material.Metal, nil)
		gPart("GoldSlide", Vector3.new(0.25, 0.28, 1.54), CFrame.new(0, 0.62, -0.50), goldTrim, Enum.Material.Metal, nil)
		gPart("SlideAccent", Vector3.new(0.26, 0.06, 1.18), CFrame.new(0, 0.62, -0.56), darkSteel, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.26, 0.12, 0.34), CFrame.new(0.01, 0.66, -0.32), chromeSilver, Enum.Material.Metal, nil)
		gPart("Compensator", Vector3.new(0.24, 0.26, 0.36), CFrame.new(0, 0.62, -1.42), goldTrim, Enum.Material.Metal, nil)
		gPart("CompPort", Vector3.new(0.14, 0.06, 0.20), CFrame.new(0, 0.74, -1.42), darkSteel, Enum.Material.Metal, nil)
		-- Open Split U-Notch Tritium Iron Sights (Sightline Y = 0.76 + 0.055 = 0.815)
		addOpenIronSights(0.76, 0.18, -1.50, darkSteel, Color3.fromRGB(255, 224, 102), Color3.fromRGB(255, 238, 128))
		gPart("MuzzleTip", Vector3.new(0.16, 0.16, 0.08), CFrame.new(0, 0.62, -1.62), Color3.fromRGB(22, 20, 18), Enum.Material.Metal, nil)
	elseif weaponId == "MafiaKnife" then
		-- Concealed Stiletto Mafia Knife (no trigger guard; realistic stiletto silhouette)
		for _, ch in ipairs(tool:GetChildren()) do
			if ch.Name == "TriggerGuardBottom" or ch.Name == "TriggerGuardFront" or ch.Name == "Trigger" then
				ch:Destroy()
			end
		end
		handle.Size = Vector3.new(0.24, 0.88, 0.28)
		tool.Grip = CFrame.new(0, 0.04, 0) * CFrame.Angles(math.rad(-14), 0, 0)
		gPart("BrassBolster", Vector3.new(0.32, 0.14, 0.34), CFrame.new(0, 0.48, 0), goldTrim, Enum.Material.Metal, nil)
		gPart("PommelCap", Vector3.new(0.26, 0.12, 0.30), CFrame.new(0, -0.48, 0), darkSteel, Enum.Material.Metal, nil)
		gPart("CarbonBlade", Vector3.new(0.08, 1.65, 0.22), CFrame.new(0, 1.36, 0), chromeSilver, Enum.Material.Metal, nil)
		gPart("BladeSpine", Vector3.new(0.06, 1.45, 0.08), CFrame.new(0, 1.28, 0.08), darkSteel, Enum.Material.Metal, nil)
		gPart("MuzzleTip", Vector3.new(0.08, 0.24, 0.14), CFrame.new(0, 2.28, 0), chromeSilver, Enum.Material.Metal, nil)
	elseif weaponId == "SamuraiKatana" then
		-- Hand-Forged Kurogane Yakuza Samurai Katana
		for _, ch in ipairs(tool:GetChildren()) do
			if ch.Name == "TriggerGuardBottom" or ch.Name == "TriggerGuardFront" or ch.Name == "Trigger" then
				ch:Destroy()
			end
		end
		handle.Size = Vector3.new(0.24, 1.35, 0.28)
		tool.Grip = CFrame.new(0, 0.24, 0) * CFrame.Angles(math.rad(-10), 0, 0)
		gPart("SilkWrapBand", Vector3.new(0.26, 0.22, 0.30), CFrame.new(0, 0.15, 0), Color3.fromRGB(142, 26, 34), Enum.Material.Fabric, nil)
		gPart("PommelKashira", Vector3.new(0.28, 0.14, 0.32), CFrame.new(0, -0.72, 0), goldTrim, Enum.Material.Metal, nil)
		gPart("TsubaGuard", Vector3.new(0.56, 0.10, 0.56), CFrame.new(0, 0.72, 0), goldTrim, Enum.Material.Metal, nil)
		gPart("HabakiCollar", Vector3.new(0.20, 0.22, 0.26), CFrame.new(0, 0.86, 0), goldTrim, Enum.Material.Metal, nil)
		gPart("KatanaBladeLower", Vector3.new(0.07, 2.35, 0.24), CFrame.new(0, 2.12, -0.02), chromeSilver, Enum.Material.Metal, nil)
		gPart("KatanaBladeUpper", Vector3.new(0.06, 1.85, 0.20), CFrame.new(0, 4.18, -0.14) * CFrame.Angles(math.rad(-6), 0, 0), brushedSteel, Enum.Material.Metal, nil)
		gPart("MuzzleTip", Vector3.new(0.06, 0.35, 0.14), CFrame.new(0, 5.18, -0.26) * CFrame.Angles(math.rad(-10), 0, 0), chromeSilver, Enum.Material.Metal, nil)
	elseif weaponId == "SyndicateTommyDrum" then
		-- Heavy 50-Round Mafia Drum SMG: Slim walnut stock, blued-steel receiver, gold drum hub & Open Iron Sights!
		gPart("WoodStock", Vector3.new(0.24, 0.48, 1.32), CFrame.new(0, 0.26, 0.84) * CFrame.Angles(math.rad(-10), 0, 0), woodStock, Enum.Material.Wood, nil)
		gPart("ButtPlate", Vector3.new(0.25, 0.50, 0.08), CFrame.new(0, 0.18, 1.50) * CFrame.Angles(math.rad(-10), 0, 0), darkSteel, Enum.Material.Metal, nil)
		gPart("Receiver", Vector3.new(0.28, 0.42, 1.54), CFrame.new(0, 0.54, -0.48), darkSteel, Enum.Material.Metal, nil)
		gPart("BoltKnob", Vector3.new(0.10, 0.08, 0.12), CFrame.new(0.16, 0.62, -0.28), goldTrim, Enum.Material.Metal, nil)
		gPart("DrumMag", Vector3.new(0.38, 0.98, 0.98), CFrame.new(0, 0.02, -0.82), darkSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("DrumCenter", Vector3.new(0.42, 0.32, 0.32), CFrame.new(0, 0.02, -0.82), goldTrim, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("WoodForegrip", Vector3.new(0.22, 0.60, 0.26), CFrame.new(0, 0.16, -1.68), woodStock, Enum.Material.Wood, nil)
		gPart("FinnedBarrel", Vector3.new(1.66, 0.20, 0.20), CFrame.new(0, 0.58, -2.06) * CFrame.Angles(0, math.rad(90), 0), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("CuttsCompensator", Vector3.new(0.22, 0.24, 0.34), CFrame.new(0, 0.58, -2.98), darkSteel, Enum.Material.Metal, nil)
		-- Open Split U-Notch Iron Sight (Sightline Y = 0.75 + 0.055 = 0.805)
		addOpenIronSights(0.75, 0.16, -2.96, darkSteel, Color3.fromRGB(255, 224, 102), Color3.fromRGB(255, 214, 72))
		gPart("MuzzleTip", Vector3.new(0.18, 0.18, 0.10), CFrame.new(0, 0.58, -3.20), Color3.fromRGB(16, 18, 22), Enum.Material.Metal, nil)
	elseif weaponId == "PhantomAssassinRifle" then
		-- Integrally Suppressed Anti-Armor Assassin Marksman Rifle
		gPart("AssassinStockFrame", Vector3.new(0.22, 0.18, 1.40), CFrame.new(0, 0.48, 0.90), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("AssassinStockStrut", Vector3.new(0.20, 0.14, 1.16), CFrame.new(0, 0.20, 0.90) * CFrame.Angles(math.rad(-10), 0, 0), darkSteel, Enum.Material.Metal, nil)
		gPart("AssassinButt", Vector3.new(0.24, 0.56, 0.14), CFrame.new(0, 0.34, 1.56), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("ChassisBody", Vector3.new(0.28, 0.42, 2.30), CFrame.new(0, 0.52, -0.84), Color3.fromRGB(24, 26, 32), Enum.Material.Metal, nil)
		gPart("OxbloodStripe", Vector3.new(0.295, 0.09, 1.65), CFrame.new(0, 0.58, -0.78), Color3.fromRGB(168, 28, 40), Enum.Material.Metal, nil)
		gPart("BoxMag", Vector3.new(0.22, 0.64, 0.46), CFrame.new(0, 0.04, -0.80), darkSteel, Enum.Material.Metal, nil)
		gPart("ScopeRingRear", Vector3.new(0.24, 0.26, 0.12), CFrame.new(0, 0.86, -0.28), darkSteel, Enum.Material.Metal, nil)
		gPart("ScopeRingFront", Vector3.new(0.24, 0.26, 0.12), CFrame.new(0, 0.86, -0.96), darkSteel, Enum.Material.Metal, nil)
		gPart("ScopeTube", Vector3.new(1.55, 0.24, 0.24), CFrame.new(0, 0.98, -0.62) * CFrame.Angles(0, math.rad(90), 0), polymerGrip, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("ScopeLens", Vector3.new(0.26, 0.30, 0.30), CFrame.new(0, 0.98, -1.42) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(218, 42, 56), Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("SuppressedBarrel", Vector3.new(2.55, 0.24, 0.24), CFrame.new(0, 0.58, -3.15) * CFrame.Angles(0, math.rad(90), 0), darkSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("MuzzleTip", Vector3.new(0.20, 0.20, 0.10), CFrame.new(0, 0.58, -4.46), Color3.fromRGB(14, 16, 20), Enum.Material.Metal, nil)
	elseif weaponId == "CrimsonDragonAR" then
		-- Mythic Crimson-Gold 5.56mm Custom Assault Rifle (Sleek Combat Arena Design + TRUE See-Through Crimson Holo Optic!)
		-- Low-profile buffer tube & sleek minimalist stock (NEVER blocks your ADS view!)
		gPart("BufferTube", Vector3.new(0.88, 0.17, 0.17), CFrame.new(0, 0.48, 0.62) * CFrame.Angles(0, math.rad(90), 0), darkSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("DragonStock", Vector3.new(0.21, 0.46, 0.42), CFrame.new(0, 0.34, 1.04), crimsonAccent, Enum.Material.Metal, nil)
		gPart("DragonStockPad", Vector3.new(0.22, 0.48, 0.08), CFrame.new(0, 0.34, 1.26), polymerGrip, Enum.Material.SmoothPlastic, nil)
		-- Sleek tapered upper & lower tactical receivers with chrome bolt & crimson bevel trim
		gPart("UpperReceiver", Vector3.new(0.27, 0.42, 1.48), CFrame.new(0, 0.54, -0.46), darkSteel, Enum.Material.Metal, nil)
		gPart("CrimsonAccent", Vector3.new(0.288, 0.12, 1.38), CFrame.new(0, 0.62, -0.48), crimsonAccent, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.292, 0.13, 0.40), CFrame.new(0.01, 0.56, -0.52), chromeSilver, Enum.Material.Metal, nil)
		gPart("ChargingHandle", Vector3.new(0.18, 0.065, 0.12), CFrame.new(0, 0.67, 0.28), goldTrim, Enum.Material.Metal, nil)
		-- Curved Crimson Dragon extended 5.56 magazine with 24K gold baseplate
		gPart("ExtendedDragonMag", Vector3.new(0.19, 1.18, 0.38), CFrame.new(0, -0.22, -0.84) * CFrame.Angles(math.rad(-16), 0, 0), crimsonAccent, Enum.Material.Metal, nil)
		gPart("GoldMagBase", Vector3.new(0.22, 0.12, 0.42), CFrame.new(0, -0.80, -1.00) * CFrame.Angles(math.rad(-16), 0, 0), goldTrim, Enum.Material.Metal, nil)
		-- Ventilated M-LOK Handguard + Gold Side Strips + Angled Foregrip + Top Gold Picatinny Rail
		gPart("RailHandguard", Vector3.new(0.29, 0.36, 1.48), CFrame.new(0, 0.54, -1.88), darkSteel, Enum.Material.Metal, nil)
		gPart("HandguardGoldL", Vector3.new(0.035, 0.08, 1.22), CFrame.new(-0.15, 0.54, -1.88), goldTrim, Enum.Material.Metal, nil)
		gPart("HandguardGoldR", Vector3.new(0.035, 0.08, 1.22), CFrame.new(0.15, 0.54, -1.88), goldTrim, Enum.Material.Metal, nil)
		gPart("AngledForegrip", Vector3.new(0.18, 0.30, 0.38), CFrame.new(0, 0.26, -1.82) * CFrame.Angles(math.rad(28), 0, 0), polymerGrip, Enum.Material.SmoothPlastic, nil)
		addPicatinnyRail(0.75, 0.22, -2.56, goldTrim)
		-- TRUE Crystal-Clear Hollow Crimson-Dot Holographic Sight (Sightline Y = 0.79 + 0.145 = 0.935!)
		addOpenHoloSight(-0.44, 0.79, darkSteel, Color3.fromRGB(255, 62, 78))
		-- Fluted 24K Gold Barrel + Multi-Port Black Compensator!
		gPart("Barrel", Vector3.new(1.18, 0.17, 0.17), CFrame.new(0, 0.56, -3.10) * CFrame.Angles(0, math.rad(90), 0), goldTrim, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("Compensator", Vector3.new(0.24, 0.22, 0.32), CFrame.new(0, 0.56, -3.68), darkSteel, Enum.Material.Metal, nil)
		gPart("MuzzleTip", Vector3.new(0.18, 0.18, 0.10), CFrame.new(0, 0.56, -3.84), Color3.fromRGB(16, 18, 22), Enum.Material.Metal, nil)
	else
		-- Street 9mm Tactical Pistol (Glock/P226 Silhouette): Slim matte frame, machined steel slide & Open U-Notch Iron Sights!
		gPart("MagBasePlate", Vector3.new(0.24, 0.09, 0.38), CFrame.new(0, -0.44, 0.02), darkSteel, Enum.Material.Metal, nil)
		gPart("LowerFrame", Vector3.new(0.22, 0.19, 1.34), CFrame.new(0, 0.40, -0.44), polymerGrip, Enum.Material.SmoothPlastic, nil)
		gPart("Slide", Vector3.new(0.24, 0.26, 1.44), CFrame.new(0, 0.60, -0.45), brushedSteel, Enum.Material.Metal, nil)
		gPart("SlideTopChamfer", Vector3.new(0.18, 0.035, 1.40), CFrame.new(0, 0.74, -0.45), darkSteel, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.25, 0.12, 0.34), CFrame.new(0.01, 0.64, -0.34), darkSteel, Enum.Material.Metal, nil)
		gPart("BarrelCylinder", Vector3.new(0.32, 0.15, 0.15), CFrame.new(0, 0.59, -1.24) * CFrame.Angles(0, math.rad(90), 0), darkSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		-- Open Split U-Notch Tritium Iron Sights (Sightline Y = 0.76 + 0.055 = 0.815)
		addOpenIronSights(0.76, 0.18, -1.10, darkSteel, Color3.fromRGB(110, 240, 148), Color3.fromRGB(255, 220, 72))
		gPart("MuzzleTip", Vector3.new(0.15, 0.15, 0.08), CFrame.new(0, 0.59, -1.40), Color3.fromRGB(14, 16, 20), Enum.Material.Metal, nil)
	end

	return tool
end

local function syncKevlarVestVisual(char: Model, hasArmor: boolean): ()
	local existing = char:FindFirstChild("KevlarArmorVisual")
	if not hasArmor then
		if existing then
			existing:Destroy()
		end
		return
	end
	if existing then
		return
	end
	local torso = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or char:FindFirstChild("HumanoidRootPart")
	if not torso or not torso:IsA("BasePart") then
		return
	end

	local vest = Instance.new("Model")
	vest.Name = "KevlarArmorVisual"

	local function vPart(name: string, sz: Vector3, rel: CFrame, col: Color3, mat: Enum.Material): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = sz
		p.Color = col
		p.Material = mat
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.CFrame = torso.CFrame * rel
		p.Parent = vest
		local w = Instance.new("WeldConstraint")
		w.Part0 = torso
		w.Part1 = p
		w.Parent = p
		return p
	end

	local slateArmor = Color3.fromRGB(34, 44, 62)
	local bluePlate = Color3.fromRGB(48, 146, 224)
	vPart("ChestBody", Vector3.new(2.12, 1.65, 1.18), CFrame.new(0, 0.05, 0), slateArmor, Enum.Material.Metal)
	vPart("FrontPlate", Vector3.new(1.55, 1.15, 0.14), CFrame.new(0, 0.10, -0.58), bluePlate, Enum.Material.Metal)
	vPart("BackPlate", Vector3.new(1.55, 1.15, 0.14), CFrame.new(0, 0.10, 0.58), bluePlate, Enum.Material.Metal)
	vPart("StrapL", Vector3.new(0.42, 0.35, 1.22), CFrame.new(-0.68, 0.82, 0), slateArmor, Enum.Material.Fabric)
	vPart("StrapR", Vector3.new(0.42, 0.35, 1.22), CFrame.new(0.68, 0.82, 0), slateArmor, Enum.Material.Fabric)

	vest.Parent = char
end

local armorHookedChars: { [Model]: boolean } = {}
local armorSyncLockUntil: { [Model]: number } = {}

local function syncCharacterArmor(player: Player): ()
	local profile = PlayerDataService.GetProfile(player)
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if not char or not hum or hum.Health <= 0 then
		return
	end

	local armor = math.clamp(math.floor(profile.Armor or 0), 0, 100)
	local prevArmorAttr = char:GetAttribute("Armor")
	local prevArmor = if typeof(prevArmorAttr) == "number" then math.clamp(math.floor(prevArmorAttr), 0, 100) else 0
	local baseMaxAttr = char:GetAttribute("BaseMaxHealth")
	local baseMax = if typeof(baseMaxAttr) == "number"
		then math.max(100, math.floor(baseMaxAttr))
		else math.max(100, math.floor(hum.MaxHealth - prevArmor))
	-- Preserve any Syndicate Rank BonusMaxHP above 100 without letting Armor double-count it
	local inferredBase = math.floor(hum.MaxHealth - prevArmor)
	if inferredBase > baseMax and inferredBase <= 160 then
		baseMax = inferredBase
	end

	local baseHp = math.clamp(hum.Health - prevArmor, 1, baseMax)

	-- Guard deferred HealthChanged callbacks queued earlier in the same frame (e.g. rank HP bump + armor grant!)
	armorSyncLockUntil[char] = os.clock() + 0.18
	char:SetAttribute("BaseMaxHealth", baseMax)
	char:SetAttribute("Armor", armor)
	char:SetAttribute("MaxArmor", 100)
	syncKevlarVestVisual(char, armor > 0)

	hum.MaxHealth = baseMax + armor
	hum.Health = baseHp + armor

	if not armorHookedChars[char] then
		armorHookedChars[char] = true
		local updating = false
		hum.HealthChanged:Connect(function(_staleHealth: number)
			if updating or not char.Parent or hum.Health <= 0 then
				return
			end
			if (armorSyncLockUntil[char] or 0) > os.clock() then
				return
			end
			local curArmor = math.clamp(math.floor(PlayerDataService.GetProfile(player).Armor or 0), 0, 100)
			if curArmor <= 0 then
				return
			end

			-- Always inspect LIVE hum.Health (never the deferred event argument) against BaseMaxHealth!
			local liveHealth = hum.Health
			local curBaseAttr = char:GetAttribute("BaseMaxHealth")
			local curBaseMax = if typeof(curBaseAttr) == "number" then math.max(100, math.floor(curBaseAttr)) else 100
			local remainingArmor = math.clamp(math.ceil(liveHealth) - curBaseMax, 0, curArmor)
			if remainingArmor < curArmor then
				updating = true
				PlayerDataService.SetArmor(player, remainingArmor)
				char:SetAttribute("Armor", remainingArmor)
				hum.MaxHealth = curBaseMax + remainingArmor
				syncKevlarVestVisual(char, remainingArmor > 0)
				-- Fire crisp Kevlar Armor Hit / Ceramic Shatter audio to the local player!
				if sfxEv then
					local rootP = char:FindFirstChild("HumanoidRootPart")
					local pos = if rootP and rootP:IsA("BasePart") then rootP.Position else nil
					sfxEv:FireClient(player, if remainingArmor == 0 then "ArmorBreak" else "ArmorHit", pos)
				end
				if remainingArmor == 0 then
					local remotes = ReplicatedStorage:FindFirstChild("Remotes")
					local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
					if toastEv and toastEv:IsA("RemoteEvent") then
						toastEv:FireClient(player, "Kevlar Armor shattered! Visit Market [M] to replace it.")
					end
				end
				updating = false
			end
		end)
	end
end

local function grantOwnedGearToPlayer(player: Player, fillMagsOnGrant: boolean?): ()
	local char = player.Character
	if char then
		syncCharacterArmor(player)
	end

	local bp = player:FindFirstChild("Backpack")
	if not bp then return end

	for _, weaponId in ipairs(WeaponConfig.WEAPON_ORDER) do
		local spec = BlackMarketService.ITEMS[weaponId]
		if spec and spec.Kind == "Weapon" and playerOwnsWeapon(player, weaponId) then
			local existingTool = findPlayerWeaponTool(player, weaponId)
			if not existingTool then
				local tool = buildGunTool(weaponId)
				tool.Parent = bp
			end
			local st = ensureWeaponMag(player, weaponId)
			if st and fillMagsOnGrant and not st.Reloading then
				st.Mag = spec.MagSize or 12
			end
			syncToolAmmoAttributes(player, weaponId)
		end
	end
	sendFullAmmoSync(player)
end

function BlackMarketService.SyncPlayerAmmoAndGear(player: Player): ()
	grantOwnedGearToPlayer(player, false)
end

	local function recordPlayerKillStreak(killer: Player): ()
		local now = os.clock()
		local st = playerKillStreaks[killer]
		if not st or (now - st.LastKillAt) > 9.5 then
			st = { Count = 1, LastKillAt = now }
			playerKillStreaks[killer] = st
		else
			st.Count += 1
			st.LastKillAt = now
		end

		if st.Count >= 2 then
			local title: string
			local bonusGold: number
			if st.Count == 2 then
				title = "DOUBLE KILL!"
				bonusGold = 40
			elseif st.Count == 3 then
				title = "TRIPLE KILL!"
				bonusGold = 90
			elseif st.Count == 4 then
				title = "QUAD KILL!"
				bonusGold = 160
			else
				title = string.format("GODFATHER RAMPAGE! (%dX)", st.Count)
				bonusGold = 250
			end
			PlayerDataService.AddRewards(killer, bonusGold, st.Count * 15, st.Count * 5)
			if combatFeedbackEv then
				combatFeedbackEv:FireClient(killer, {
					Kind = "KillStreak",
					Streak = st.Count,
					Title = title,
					BonusGold = bonusGold,
				})
			end
		end
	end

	local function getTargetDisplayName(hitModel: Model): string
	local titleAttr = hitModel:GetAttribute("RivalTitle")
	if typeof(titleAttr) == "string" and titleAttr ~= "" then
		return titleAttr
	end
	local mafiaAttr = hitModel:GetAttribute("MafiaTitle")
	if typeof(mafiaAttr) == "string" and mafiaAttr ~= "" then
		return mafiaAttr
	end
	return hitModel.Name
end

local function applyBulletHit(player: Player, root: BasePart, hitModel: Model, hitPos: Vector3, baseDmg: number, usedWeaponId: string, isHeadshot: boolean): boolean
	if hitModel:GetAttribute("IsFriendlyRestaurantNPC") == true then
		return false
	end
	local targetHum = hitModel:FindFirstChildOfClass("Humanoid")
	if not targetHum or targetHum.Health <= 0 then
		return false
	end

	local spec = BlackMarketService.ITEMS[usedWeaponId]
	local weaponName = if spec then spec.DisplayName else usedWeaponId
	local dmg = if isHeadshot then math.ceil(baseDmg * 1.75) else baseDmg

	local isRival = CollectionService:HasTag(hitModel, "RivalAIUnit")
	local isMafia = CollectionService:HasTag(hitModel, "MafiaUnit")
	local isApexMafia = CollectionService:HasTag(hitModel, "ApexMafiaUnit")
	local isRivalSamurai = CollectionService:HasTag(hitModel, "RivalSamuraiUnit")
	local isPenthouseBoss = CollectionService:HasTag(hitModel, "PenthouseBossUnit")
	local isEnemyTurfGuard = CollectionService:HasTag(hitModel, "TurfGuardUnit")
		and hitModel:GetAttribute("Faction") ~= BaseService.GetPlayerFactionId(player)
	if isRival or isMafia or isApexMafia or isRivalSamurai or isPenthouseBoss or isEnemyTurfGuard then
		local hitDir = hitPos - root.Position
		if hitDir.Magnitude > 0.05 then
			hitModel:SetAttribute("LastHitDir", hitDir.Unit)
		end
		hitModel:SetAttribute("LastAttackerUserId", player.UserId)
		hitModel:SetAttribute("LastAttackedAt", os.clock())
		-- Attacking any rival inside Central Park breaks Central Park Peace Truce for this player!
		if math.abs(hitPos.X) <= 195 and math.abs(hitPos.Z) <= 195 then
			player:SetAttribute("CentralParkProvokedUntil", os.clock() + 35)
		end
		targetHum:TakeDamage(dmg)
		local isKill = (targetHum.Health <= 0)
		emitCombatSFX("MeleeHit", hitPos, nil)
		emitCombatSFX(if isKill then "EnemyDeathScream" else "EnemyHitScream", hitPos, nil)
		if combatFeedbackEv then
			combatFeedbackEv:FireClient(player, {
				Kind = "Hit",
				Damage = dmg,
				IsHeadshot = isHeadshot,
				IsKill = isKill,
				HitPos = hitPos,
			})
		end
		if isKill then
			local targetName = getTargetDisplayName(hitModel)
			if combatFeedbackEv then
				combatFeedbackEv:FireAllClients({
					Kind = "KillFeed",
					Killer = player.DisplayName,
					Victim = targetName,
					Weapon = weaponName,
					IsHeadshot = isHeadshot,
				})
			end
			for _, cb in ipairs(hostileKilledListeners) do
				task.spawn(cb, player, hitModel, weaponName)
			end
			local isMafiaBoss = hitModel:GetAttribute("IsMafiaBoss") == true
			local isRivalBoss = hitModel:GetAttribute("IsRivalBoss") == true
			if isRivalBoss then
				local goldAttr = hitModel:GetAttribute("BountyGold")
				local expAttr = hitModel:GetAttribute("BountyExp")
				local repAttr = hitModel:GetAttribute("BountyRep")
				local g = if typeof(goldAttr) == "number" then goldAttr else 480
				local e = if typeof(expAttr) == "number" then expAttr else 185
				local r = if typeof(repAttr) == "number" then repAttr else 110
				PlayerDataService.AddRewards(player, g, e, r)
				local remotes = ReplicatedStorage:FindFirstChild("Remotes")
				local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
				if toastEv and toastEv:IsA("RemoteEvent") then
					toastEv:FireAllClients(string.format("%s eliminated THE CRIMSON DON (+%dG, +%d Rep).", player.DisplayName, g, r))
				end
			elseif isApexMafia or isRivalSamurai or isPenthouseBoss then
				local goldAttr = hitModel:GetAttribute("BountyGold")
				local expAttr = hitModel:GetAttribute("BountyExp")
				local repAttr = hitModel:GetAttribute("BountyRep")
				local g = if typeof(goldAttr) == "number" then goldAttr else 240
				local e = if typeof(expAttr) == "number" then expAttr else 95
				local r = if typeof(repAttr) == "number" then repAttr else 50
				PlayerDataService.AddRewards(player, g, e, r)
			elseif CollectionService:HasTag(hitModel, "NightRaidMafiaUnit") then
				local goldAttr = hitModel:GetAttribute("BountyGold")
				local expAttr = hitModel:GetAttribute("BountyExp")
				local repAttr = hitModel:GetAttribute("BountyRep")
				local g = if typeof(goldAttr) == "number" then goldAttr else 85
				local e = if typeof(expAttr) == "number" then expAttr else 32
				local r = if typeof(repAttr) == "number" then repAttr else 15
				PlayerDataService.AddRewards(player, g, e, r)
			elseif isMafiaBoss then
				PlayerDataService.AddRewards(player, 220, 80, 45)
			elseif isMafia then
				PlayerDataService.AddRewards(player, 90, 35, 20)
			elseif isEnemyTurfGuard then
				if hitModel:GetAttribute("IsEliteTurfGuard") == true then
					PlayerDataService.AddRewards(player, 105, 40, 22)
				else
					PlayerDataService.AddRewards(player, 65, 25, 15)
				end
			else
				local goldAttr = hitModel:GetAttribute("BountyGold")
				local expAttr = hitModel:GetAttribute("BountyExp")
				local repAttr = hitModel:GetAttribute("BountyRep")
				local g = if typeof(goldAttr) == "number" then goldAttr else 50
				local e = if typeof(expAttr) == "number" then expAttr else math.floor(g * 0.55)
				local r = if typeof(repAttr) == "number" then repAttr else math.floor(g * 0.28)
				PlayerDataService.AddRewards(player, g, e, r)
			end
			if not (spec and spec.IsMelee) then
				grantKillAmmoBonus(player, usedWeaponId)
			end
			local dropPos = hitPos
			local hmRoot = hitModel:FindFirstChild("HumanoidRootPart")
			if hmRoot and hmRoot:IsA("BasePart") then
				dropPos = hmRoot.Position
			end
			local isBossDrop = isRivalBoss or isMafiaBoss or isPenthouseBoss or (hitModel:GetAttribute("IsBoss") == true)
			LootDropService.SpawnCombatLoot(dropPos, isBossDrop, player, if spec and not spec.IsMelee then spec.AmmoType else nil)
			if usedWeaponId then
				local _, unlockedSkin = PlayerDataService.AddWeaponKill(player, usedWeaponId)
				if unlockedSkin then
					syncToolAmmoAttributes(player, usedWeaponId)
					local mTier = WeaponConfig.MASTERY_TIERS[unlockedSkin]
					local remotes = ReplicatedStorage:FindFirstChild("Remotes")
					local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
					if toastEv and toastEv:IsA("RemoteEvent") and mTier then
						toastEv:FireClient(player, string.format("WEAPON MASTERY UNLOCKED: %s on %s (%s)!", mTier.DisplayName, weaponName, mTier.BonusLabel))
					end
				end
			end
			SyndicateContractService.RecordProgress(player, "EliminateHostiles", 1)
			recordPlayerKillStreak(player)
		end
		return true
	end

	-- PvP outside safe plazas (respects Co-op Base Teammate AND Syndicate Family friendly-fire immunity!)
	local otherPlayer = Players:GetPlayerFromCharacter(hitModel)
	if otherPlayer and otherPlayer ~= player and not BaseService.AreBaseTeammates(player, otherPlayer) and not SyndicateFamilyService.AreFamilyAllies(player, otherPlayer) then
		if not isInsideOwnBase(otherPlayer, hitPos) and not isInsideOwnBase(player, root.Position) then
			local pvpDmg = math.floor(dmg * 0.75)
			targetHum:TakeDamage(pvpDmg)
			local isKill = (targetHum.Health <= 0)
			if combatFeedbackEv then
				combatFeedbackEv:FireClient(otherPlayer, {
					Kind = "Damaged",
					AttackerPos = root.Position,
				})
			end
			if isKill then
				recordPlayerKillStreak(player)
			end
			emitCombatSFX("MeleeHit", hitPos, nil)
			emitCombatSFX(if isKill then "EnemyDeathScream" else "EnemyHitScream", hitPos, nil)
			if combatFeedbackEv then
				combatFeedbackEv:FireClient(player, {
					Kind = "Hit",
					Damage = pvpDmg,
					IsHeadshot = isHeadshot,
					IsKill = isKill,
					HitPos = hitPos,
				})
			end
			if isKill then
				if combatFeedbackEv then
					combatFeedbackEv:FireAllClients({
						Kind = "KillFeed",
						Killer = player.DisplayName,
						Victim = otherPlayer.DisplayName,
						Weapon = weaponName,
						IsHeadshot = isHeadshot,
					})
				end
				for _, cb in ipairs(hostileKilledListeners) do
					task.spawn(cb, player, hitModel, weaponName)
				end
				PlayerDataService.AddRewards(player, 50, 25, 15)
				grantKillAmmoBonus(player, usedWeaponId)
			end
			return true
		end
	end
	return false
end

local function handleWeaponFire(player: Player, weaponId: any, aimPoint: any, shotSeq: any): ()
	if typeof(weaponId) ~= "string" or typeof(aimPoint) ~= "Vector3" then
		return
	end
	-- Guard against NaN / Infinity / extreme exploit aim vectors
	if aimPoint.X ~= aimPoint.X or aimPoint.Y ~= aimPoint.Y or aimPoint.Z ~= aimPoint.Z
		or math.abs(aimPoint.X) > 1e6 or math.abs(aimPoint.Y) > 1e6 or math.abs(aimPoint.Z) > 1e6
	then
		return
	end
	local spec = BlackMarketService.ITEMS[weaponId]
	if not spec or spec.Kind ~= "Weapon" then
		return
	end
	if not playerOwnsWeapon(player, weaponId) then
		return
	end

	local char = player.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if not char or not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
		return
	end

	if getEquippedWeaponIdForPlayer(player) ~= weaponId then
		return
	end

	local st = ensureWeaponMag(player, weaponId)
	if not st then
		return
	end

	local ackSeq = if typeof(shotSeq) == "number" then shotSeq else nil

	local now = os.clock()
	local skinId = PlayerDataService.GetWeaponSkin(player, weaponId)
	local mTier = WeaponConfig.MASTERY_TIERS[skinId] or WeaponConfig.MASTERY_TIERS.Standard
	local fireGate = WeaponConfig.GetServerFireGate(weaponId, mTier.ReloadMult)
	if lastFireAt[player] and (now - lastFireAt[player]) < fireGate then
		-- Too early: reject the shot server-side, but ACK so the client resyncs its optimistic ammo
		-- (prevents ammo flicker / "ghost" shots) instead of silently dropping the request.
		if ackSeq and not st.Reloading then
			sendWeaponAmmoSync(player, "Update", weaponId, { AckSeq = ackSeq })
		end
		return
	end

	-- Shadow Smoke Dash Backstab Crit Check (1.5x burst on next melee/close hit!)
	local shadowCritMult = 1.0
	local backstabUntil = player:GetAttribute("ShadowBackstabUntil")
	if typeof(backstabUntil) == "number" and backstabUntil > now then
		shadowCritMult = 1.50
		player:SetAttribute("ShadowBackstabUntil", 0)
	end

	-- Close-Quarters Blade Combat (Stiletto Mafia Knife & Kurogane Samurai Katana — zero ammo cost, wide cleave + backstab crit!)
	if spec.IsMelee == true then
		lastFireAt[player] = now
		local bladeRange = spec.Range or 12
		local bladeDmg = math.ceil((spec.Damage or 52) * mTier.DamageMult * shadowCritMult)
		local look = root.CFrame.LookVector
		local origin = root.Position + Vector3.new(0, 1.2, 0)
		local slashEnd = origin + look * bladeRange
		local slashCol = if weaponId == "SamuraiKatana" then Color3.fromRGB(218, 52, 58) else Color3.fromRGB(214, 218, 226)
		BlackMarketService.SpawnBulletTracer(origin + root.CFrame.RightVector * -2.2, slashEnd + root.CFrame.RightVector * 2.2, slashCol)
		emitCombatSFX("MeleeHit", origin, player)

		local hitAny = false
		for _, tagName in ipairs({ "RivalAIUnit", "MafiaUnit", "ApexMafiaUnit", "RivalSamuraiUnit", "PenthouseBossUnit", "TurfGuardUnit" }) do
			for _, unit in ipairs(CollectionService:GetTagged(tagName)) do
				if unit:IsA("Model") then
					local uRoot = unit:FindFirstChild("HumanoidRootPart")
					local uHum = unit:FindFirstChildOfClass("Humanoid")
					if uRoot and uRoot:IsA("BasePart") and uHum and uHum.Health > 0 then
						local toTarget = uRoot.Position - root.Position
						local dist = toTarget.Magnitude
						local toUnit = if dist > 0.001 then toTarget.Unit else look
						if dist <= bladeRange and (dist < 4.5 or look:Dot(toUnit) >= 0.20) then
							local isBackstab = toUnit:Dot(uRoot.CFrame.LookVector) > 0.35
							unit:SetAttribute("SuppressedHitAt", now)
							applyBulletHit(player, root, unit, uRoot.Position, bladeDmg, weaponId, isBackstab)
							hitAny = true
						end
					end
				end
			end
		end
		if not hitAny then
			for _, otherP in ipairs(Players:GetPlayers()) do
				if otherP ~= player and otherP.Character then
					local oRoot = otherP.Character:FindFirstChild("HumanoidRootPart")
					if oRoot and oRoot:IsA("BasePart") and (oRoot.Position - root.Position).Magnitude <= bladeRange then
						applyBulletHit(player, root, otherP.Character, oRoot.Position, bladeDmg, weaponId, false)
					end
				end
			end
		end
		return
	end

	-- If reloading: allow interrupting shell-by-shell shotgun reload when >= 1 shell is chambered
	if st.Reloading then
		if spec.ReloadStyle == "ShellByShell" and st.Mag >= 1 then
			cancelReload(player, weaponId, true)
		else
			sendWeaponAmmoSync(player, "Update", weaponId, { AckSeq = ackSeq })
			return
		end
	end

	-- Authoritatively block firing when magazine/tube is empty
	if st.Mag <= 0 then
		sendWeaponAmmoSync(player, "DryFire", weaponId, { AckSeq = ackSeq })
		return
	end

	lastFireAt[player] = now

	-- Deduct 1 round authoritatively and sync immediately
	st.Mag = math.max(0, st.Mag - 1)
	syncToolAmmoAttributes(player, weaponId)
	sendWeaponAmmoSync(player, "Update", weaponId, { AckSeq = ackSeq })

	local muzzlePart = char:FindFirstChild("MuzzleTip", true)
	local origin = if muzzlePart and muzzlePart:IsA("BasePart") then muzzlePart.Position else (root.Position + Vector3.new(0, 1.5, 0))
	local hasHeavyBarrel = PlayerDataService.HasWeaponMod(player, weaponId, "HeavyBarrel")
	local hasSuppressor = (spec.AlwaysSuppressed == true) or PlayerDataService.HasWeaponMod(player, weaponId, "Suppressor")
	local range = math.floor((spec.Range or 95) * (if hasHeavyBarrel then 1.18 else 1.0))
	local pellets = spec.Pellets or 1
	local dmg = math.ceil((spec.Damage or 25) * (if hasHeavyBarrel then 1.22 else 1.0) * mTier.DamageMult * shadowCritMult)
	local spread = (spec.Spread or (if pellets > 1 then 0.072 else 0.014)) * (if hasHeavyBarrel then 0.78 else 1.0)

	local rawDir = aimPoint - origin
	if rawDir.Magnitude < 0.2 then
		rawDir = root.CFrame.LookVector
	end
	local baseDir = rawDir.Unit

	-- Broadcast gunshot audio to OTHER players only (suppressed shots are silent at distance!)
	if not hasSuppressor then
		local sfxType = spec.AudioKey or "PistolShot"
		emitCombatSFX(sfxType, origin, player)
	end

	local ignoreList: { Instance } = { char }
	for _, ch in ipairs(Workspace:GetChildren()) do
		if ch.Name == "SportMotorbike_" .. player.Name or ch.Name == "FoodEmpireGuideArrow" or ch.Name == "BulletTracer" then
			table.insert(ignoreList, ch)
		end
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = ignoreList

	for _ = 1, pellets do
		local dir = (baseDir + Vector3.new((math.random() - 0.5) * spread, (math.random() - 0.5) * spread, (math.random() - 0.5) * spread)).Unit
		local result = Workspace:Raycast(origin, dir * range, rayParams)
		local hitPos = if result then result.Position else (origin + dir * range)
		local didHit = false

		if result and result.Instance then
			local hitModel = result.Instance:FindFirstAncestorOfClass("Model")
			if hitModel then
				local isHeadshot = (result.Instance.Name == "Head" or string.find(result.Instance.Name, "Hat") ~= nil or string.find(result.Instance.Name, "Fedora") ~= nil or string.find(result.Instance.Name, "Helmet") ~= nil)
				if hasSuppressor then
					hitModel:SetAttribute("SuppressedHitAt", os.clock())
				end
				didHit = applyBulletHit(player, root, hitModel, hitPos, dmg, weaponId, isHeadshot)
			end
		end

		local tracerCol = if didHit
			then Color3.fromRGB(255, 108, 56)
			elseif weaponId == "GoldenEmperorPistol" then Color3.fromRGB(255, 224, 96)
			elseif weaponId == "CrimsonDragonAR" then Color3.fromRGB(255, 86, 104)
			elseif weaponId == "ShadowSniper" or weaponId == "PhantomAssassinRifle" then Color3.fromRGB(196, 138, 255)
			else Color3.fromRGB(255, 224, 92)
		BlackMarketService.SpawnBulletTracer(origin, hitPos, tracerCol)
	end
end

local function handleWeaponReload(player: Player, weaponId: any, action: any): ()
	if typeof(weaponId) ~= "string" then
		return
	end
	local spec = BlackMarketService.ITEMS[weaponId]
	if not spec or spec.Kind ~= "Weapon" then
		return
	end
	if not playerOwnsWeapon(player, weaponId) then
		return
	end

	if action == "Cancel" then
		cancelReload(player, weaponId, true)
		return
	end

	local char = player.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if not char or not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
		return
	end

	if getEquippedWeaponIdForPlayer(player) ~= weaponId then
		return
	end

	local st = ensureWeaponMag(player, weaponId)
	if not st or st.Reloading then
		return
	end

	local ammoType = spec.AmmoType or "Pistol9mm"
	local ammoSpec = WeaponConfig.AMMO_TYPES[ammoType]
	local reserveMax = if ammoSpec then ammoSpec.MaxReserve else 96
	local magSize = getEffectiveMagSize(player, weaponId, spec)
	local curReserve = PlayerDataService.GetAmmo(player, ammoType)

	if st.Mag >= magSize then
		sendWeaponAmmoSync(player, "Update", weaponId, nil)
		return
	end
	if curReserve <= 0 then
		sendWeaponAmmoSync(player, "NoReserve", weaponId, nil)
		return
	end

	st.Reloading = true
	st.ReloadToken += 1
	local token = st.ReloadToken
	syncToolAmmoAttributes(player, weaponId)

	local mSkin = PlayerDataService.GetWeaponSkin(player, weaponId)
	local mSpec = WeaponConfig.MASTERY_TIERS[mSkin] or WeaponConfig.MASTERY_TIERS.Standard
	local rMult = mSpec.ReloadMult

	if spec.ReloadStyle == "ShellByShell" then
		local startTime = (spec.ShellStartTime or 0.20) * rMult
		local shellTime = (spec.ShellLoadTime or 0.48) * rMult
		local finishTime = (spec.ShellFinishTime or 0.24) * rMult

		sendWeaponAmmoSync(player, "ReloadStart", weaponId, {
			ReloadStyle = "ShellByShell",
			StartTime = startTime,
			ShellTime = shellTime,
			FinishTime = finishTime,
		})

		task.spawn(function()
			task.wait(startTime)
			while st.Reloading and st.ReloadToken == token and st.Mag < magSize do
				local liveRes = PlayerDataService.GetAmmo(player, ammoType)
				if liveRes <= 0 then
					break
				end
				local curChar = player.Character
				local curHum = if curChar then curChar:FindFirstChildOfClass("Humanoid") else nil
				if not player.Parent or not curHum or curHum.Health <= 0 or getEquippedWeaponIdForPlayer(player) ~= weaponId then
					cancelReload(player, weaponId, true)
					return
				end

				task.wait(shellTime)

				curChar = player.Character
				curHum = if curChar then curChar:FindFirstChildOfClass("Humanoid") else nil
				if not st.Reloading or st.ReloadToken ~= token then
					return
				end
				if not player.Parent or not curHum or curHum.Health <= 0 or getEquippedWeaponIdForPlayer(player) ~= weaponId then
					cancelReload(player, weaponId, true)
					return
				end

				liveRes = PlayerDataService.GetAmmo(player, ammoType)
				if liveRes <= 0 then
					break
				end

				st.Mag = math.min(magSize, st.Mag + 1)
				PlayerDataService.SetAmmo(player, ammoType, liveRes - 1, reserveMax)
				syncToolAmmoAttributes(player, weaponId)
				syncAllWeaponsForAmmoType(player, ammoType, weaponId)

				local nextRes = PlayerDataService.GetAmmo(player, ammoType)
				local hasMore = (st.Mag < magSize and nextRes > 0)
				sendWeaponAmmoSync(player, "ShellLoaded", weaponId, {
					ReloadStyle = "ShellByShell",
					HasMore = hasMore,
					ShellTime = shellTime,
					FinishTime = finishTime,
				})
			end

			if not st.Reloading or st.ReloadToken ~= token then
				return
			end

			task.wait(finishTime)
			if not st.Reloading or st.ReloadToken ~= token then
				return
			end

			st.Reloading = false
			syncToolAmmoAttributes(player, weaponId)
			sendWeaponAmmoSync(player, "ReloadComplete", weaponId, {
				ReloadStyle = "ShellByShell",
			})
		end)
	else
		local reloadTime = (spec.ReloadTime or 1.45) * rMult
		sendWeaponAmmoSync(player, "ReloadStart", weaponId, {
			ReloadStyle = "Magazine",
			Duration = reloadTime,
		})

		task.delay(reloadTime, function()
			if not st.Reloading or st.ReloadToken ~= token then
				return
			end
			local curChar = player.Character
			local curHum = if curChar then curChar:FindFirstChildOfClass("Humanoid") else nil
			if not player.Parent or not curHum or curHum.Health <= 0 or getEquippedWeaponIdForPlayer(player) ~= weaponId then
				cancelReload(player, weaponId, true)
				return
			end

			local liveRes = PlayerDataService.GetAmmo(player, ammoType)
			local needed = magSize - st.Mag
			local loaded = math.min(needed, liveRes)
			st.Mag += loaded
			PlayerDataService.SetAmmo(player, ammoType, liveRes - loaded, reserveMax)
			st.Reloading = false
			syncToolAmmoAttributes(player, weaponId)
			syncAllWeaponsForAmmoType(player, ammoType, weaponId)
			sendWeaponAmmoSync(player, "ReloadComplete", weaponId, {
				ReloadStyle = "Magazine",
			})
		end)
	end
end

-- Dedicated Server-Authoritative Ammunition Purchasing (3 Pack Quantities per Caliber!)
function BlackMarketService.BuyAmmo(player: Player, ammoTypeRaw: string, packIndex: number): (boolean, string)
	local ammoSpec = WeaponConfig.AMMO_TYPES[ammoTypeRaw :: WeaponConfig.AmmoTypeId]
	if not ammoSpec then
		return false, "Unknown ammunition caliber!"
	end
	local idx = math.floor(packIndex)
	local pack = ammoSpec.Packs[idx]
	if not pack then
		return false, "Invalid ammunition pack quantity!"
	end

	local cur = PlayerDataService.GetAmmo(player, ammoSpec.Id)
	if cur >= ammoSpec.MaxReserve then
		return false, string.format("%s reserve is already full (%d / %d)!", ammoSpec.ShortName, cur, ammoSpec.MaxReserve)
	end

	local finalPrice = if PlayerDataService.HasBusiness(player, "BackAlleyArms")
		then math.max(10, math.floor(pack.Price * 0.80))
		else pack.Price
	if not PlayerDataService.SpendCoins(player, finalPrice) then
		return false, string.format("Need %d Gold for +%d %s!", finalPrice, pack.Quantity, ammoSpec.ShortName)
	end

	local newVal = PlayerDataService.AddAmmo(player, ammoSpec.Id, pack.Quantity, ammoSpec.MaxReserve)
	local added = newVal - cur
	syncAllWeaponsForAmmoType(player, ammoSpec.Id, nil)

	return true, string.format("Bought +%d %s (%d / %d reserve).", added, ammoSpec.ShortName, newVal, ammoSpec.MaxReserve)
end

function BlackMarketService.BuyItem(player: Player, itemId: string, useRobux: boolean?, bypassGold: boolean?): (boolean, string)
	local spec = BlackMarketService.ITEMS[itemId]
	if not spec then
		return false, "Unknown Black Market item!"
	end

	local profile = PlayerDataService.GetProfile(player)

	-- Optional Robux GamePass Weapons -> verify duplicate prevention & delegate securely to MonetizationService
	if spec.RobuxItemId then
		if playerOwnsWeapon(player, itemId) then
			grantOwnedGearToPlayer(player, false)
			return true, spec.DisplayName .. " is already unlocked and ready in your hotbar!"
		end
		return MonetizationService.TryPromptPurchase(player, spec.RobuxItemId)
	end

	if spec.Kind == "Weapon" and playerOwnsWeapon(player, itemId) then
		grantOwnedGearToPlayer(player, false)
		return true, spec.DisplayName .. " is already owned and ready in your hotbar!"
	end

	if spec.Kind == "Armor" and (profile.Armor or 0) >= 100 then
		return false, "Your Kevlar Armor is already full (100 / 100)!"
	end

	-- Dual-Currency Robux Option for Gold-based Weapons, Armor & Medkits!
	if useRobux == true and not bypassGold and typeof(spec.RobuxPrice) == "number" and spec.RobuxPrice > 0 then
		return MonetizationService.TryPromptDualPurchase(
			player,
			"BM_" .. spec.Id,
			spec.RobuxPrice,
			spec.DisplayName,
			function()
				return BlackMarketService.BuyItem(player, itemId, false, true)
			end
		)
	end

	local reqLv = spec.RequiredLevel or 1
	if not bypassGold and profile.Level < reqLv then
		return false, string.format("Requires Player Lv.%d to unlock %s!", reqLv, spec.DisplayName)
	end

	local effectivePrice = spec.Price
	local isSmugglerDeal = false
	local dealDiscPct = 0
	if spec.Kind == "Weapon" and WeaponConfig.GetMarketTier(itemId) == "BlackMarket" then
		effectivePrice, isSmugglerDeal, dealDiscPct = BlackMarketService.GetEffectivePrice("Weapon", itemId, spec.Price)
	end

	if not bypassGold and not PlayerDataService.SpendCoins(player, effectivePrice) then
		return false, string.format("Need %d Gold to buy %s!", effectivePrice, spec.DisplayName)
	end

	if spec.Kind == "Weapon" then
		PlayerDataService.UnlockWeapon(player, itemId)
		-- Ensure first-time buyer has at least starter reserve of that caliber
		local ammoType = spec.AmmoType or "Pistol9mm"
		local ammoSpec = WeaponConfig.AMMO_TYPES[ammoType]
		if ammoSpec then
			local curRes = PlayerDataService.GetAmmo(player, ammoType)
			if curRes < ammoSpec.StarterReserve then
				PlayerDataService.SetAmmo(player, ammoType, ammoSpec.StarterReserve, ammoSpec.MaxReserve)
			end
		end
		local st = ensureWeaponMag(player, itemId)
		if st then
			st.Mag = spec.MagSize or 12
		end
		grantOwnedGearToPlayer(player, false)
		if isSmugglerDeal and not bypassGold then
			return true, string.format(
				"DON VINNIE'S DROP (-%d%%)! Snagged %s for %dG (saved %dG off contraband price)!",
				dealDiscPct,
				spec.DisplayName,
				effectivePrice,
				math.max(0, spec.Price - effectivePrice)
			)
		elseif WeaponConfig.GetMarketTier(itemId) == "BlackMarket" and not bypassGold then
			return true, string.format("Don Vinnie slid %s under the noodle counter — loaded & hot! Press [R] to reload.", spec.DisplayName)
		end
		return true, string.format("%s unlocked with full magazine. Press [R] to reload.", spec.DisplayName)
	elseif spec.Kind == "Armor" then
		PlayerDataService.SetArmor(player, 100)
		syncCharacterArmor(player)
		if sfxEv then
			sfxEv:FireClient(player, "ArmorEquip", nil)
		end
		return true, "Kevlar Chef Armor equipped (100 / 100 Armor). Absorbs damage until broken."
	else
		-- Medkit consumable (heals Base HP + 6s 32-stud/s adrenaline burst without granting free armor)
		local char = player.Character
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		if char and hum and hum.Health > 0 then
			local curArmor = math.clamp(math.floor(profile.Armor or 0), 0, 100)
			local baseMaxAttr = char:GetAttribute("BaseMaxHealth")
			local baseMax = if typeof(baseMaxAttr) == "number" then math.max(100, math.floor(baseMaxAttr)) else 100
			armorSyncLockUntil[char] = os.clock() + 0.18
			hum.MaxHealth = baseMax + curArmor
			hum.Health = baseMax + curArmor
			hum.WalkSpeed = math.max(hum.WalkSpeed, 32)
			task.delay(6, function()
				if hum.Parent and hum.WalkSpeed >= 31.5 then
					hum.WalkSpeed = 17.5
				end
			end)
		end
		return true, "Flash-Spice Medkit used. Full HP restored + 6s speed boost."
	end
end

function BlackMarketService.TeleportToBlackMarket(player: Player): (boolean, string)
	local canTp, tpReason = CombatLockService.CanTeleport(player)
	if not canTp then
		return false, tpReason
	end
	local char = player.Character
	if not char then
		return false, "Character unavailable"
	end
	local warpPos = BLACK_MARKET_WARP_POS
	local lookPos = BLACK_MARKET_LOOK_POS
	local map = Workspace:FindFirstChild("FoodEmpireMap")
	local bm = if map then map:FindFirstChild("BlackMarketOutpost") else nil
	if bm and bm:IsA("Model") then
		local bmCF = bm:GetPivot()
		lookPos = bmCF.Position + Vector3.new(0, 4.3, 0)
		warpPos = (bmCF * CFrame.new(0, 4.3, 24)).Position
	end
	pcall(function()
		player:RequestStreamAroundAsync(warpPos)
	end)
	char:PivotTo(CFrame.lookAt(warpPos, lookPos))
	return true, "Arrived at the Underground Black Market."
end

-- Gunsmith Attachment Workbench: Suppressor, ExtendedMag, HeavyBarrel per owned firearm!
function BlackMarketService.BuyWeaponMod(player: Player, weaponId: string, modId: string): (boolean, string)
	local spec = BlackMarketService.ITEMS[weaponId]
	if not spec or spec.Kind ~= "Weapon" then
		return false, "Invalid firearm for Gunsmith attachment!"
	end
	if not playerOwnsWeapon(player, weaponId) then
		return false, string.format("Unlock %s first before installing Gunsmith attachments!", spec.DisplayName)
	end
	local modSpec = WeaponConfig.GUNSMITH_MODS[modId]
	if not modSpec then
		return false, "Unknown Gunsmith attachment!"
	end
	if PlayerDataService.HasWeaponMod(player, weaponId, modId) then
		return false, string.format("%s is already installed on %s!", modSpec.DisplayName, spec.DisplayName)
	end
	if not PlayerDataService.SpendCoins(player, modSpec.Price) then
		return false, string.format("Need %d Gold to install %s on %s!", modSpec.Price, modSpec.DisplayName, spec.DisplayName)
	end

	PlayerDataService.UnlockWeaponMod(player, weaponId, modId)
	local st = ensureWeaponMag(player, weaponId)
	if st and modId == "ExtendedMag" then
		st.Mag = getEffectiveMagSize(player, weaponId, spec)
	end
	syncToolAmmoAttributes(player, weaponId)
	sendWeaponAmmoSync(player, "Update", weaponId, nil)
	return true, string.format("Installed %s on %s!", modSpec.DisplayName, spec.DisplayName)
end

function BlackMarketService.BuySmokeGrenades(player: Player, bypassGold: boolean?): (boolean, string)
	local prof = PlayerDataService.GetProfile(player)
	if (prof.SmokeGrenades or 0) >= 12 then
		return false, "Smoke Grenades full (12/12)! Press [T] to deploy a tactical smoke screen."
	end
	local cost = WeaponConfig.GADGET_PRICES.SmokeGrenade
	if not bypassGold and not PlayerDataService.SpendCoins(player, cost) then
		return false, string.format("Need %d Gold to buy 3x Tactical Smoke Grenades!", cost)
	end
	local newCount = PlayerDataService.AddSmokeGrenades(player, 3)
	return true, string.format("Bought 3x Tactical Smoke Grenades (%d/12). Press [T] to deploy smoke cover!", newCount)
end

function BlackMarketService.ThrowSmokeGrenade(player: Player): (boolean, string)
	local char = player.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not char or not root or not root:IsA("BasePart") then
		return false, "Character unavailable!"
	end
	if not PlayerDataService.ConsumeSmokeGrenade(player) then
		return false, string.format("Out of Smoke Grenades! Buy 3x (%dG or 19 R$) in City Market [M] -> Ammo & Gear.", WeaponConfig.GADGET_PRICES.SmokeGrenade)
	end

	local dropPos = root.Position + root.CFrame.LookVector * 10 + Vector3.new(0, -1.5, 0)
	local canister = Instance.new("Part")
	canister.Name = "TacticalSmokeCanister"
	canister.Shape = Enum.PartType.Cylinder
	canister.Size = Vector3.new(0.85, 0.36, 0.36)
	canister.CFrame = CFrame.new(dropPos) * CFrame.Angles(0, 0, math.rad(90))
	canister.Color = Color3.fromRGB(36, 40, 46)
	canister.Material = Enum.Material.Metal
	canister.Anchored = true
	canister.CanCollide = false
	canister.Parent = Workspace

	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(Color3.fromRGB(72, 76, 84), Color3.fromRGB(118, 122, 130))
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.5, 0.08),
		NumberSequenceKeypoint.new(1, 1),
	})
	pe.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 4.5),
		NumberSequenceKeypoint.new(0.5, 11.5),
		NumberSequenceKeypoint.new(1, 15.0),
	})
	pe.Lifetime = NumberRange.new(2.4, 3.6)
	pe.Rate = 48
	pe.Speed = NumberRange.new(2, 6)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Parent = canister

	player:SetAttribute("InSmokeUntil", os.clock() + 10)
	emitCombatSFX("ShotgunBlast", dropPos, nil)
	task.delay(10, function()
		if pe.Parent then pe.Rate = 0 end
		task.delay(3.5, function()
			if canister.Parent then canister:Destroy() end
		end)
	end)

	local rem = PlayerDataService.GetProfile(player).SmokeGrenades or 0
	return true, string.format("Tactical Smoke Screen deployed (10s stealth cover, %d left)!", rem)
end

local HOSTILE_UNIT_TAGS = {
	"RivalAIUnit",
	"MafiaUnit",
	"ApexMafiaUnit",
	"RivalSamuraiUnit",
	"PenthouseBossUnit",
	"TurfGuardUnit",
}
local lastShadowDashAt: { [Player]: number } = {}
local lastBreachBonusAt: { [string]: number } = {}
local SHADOW_DASH_COOLDOWN = 5.0

-- ============================================================================
-- BLACK MARKET TIER 2 TACTICAL GADGETS: FLASHBANGS, C4 BREACH CHARGES & SHADOW SMOKE DASH
-- ============================================================================

function BlackMarketService.BuyFlashbangs(player: Player, bypassGold: boolean?): (boolean, string)
	local prof = PlayerDataService.GetProfile(player)
	if (prof.Flashbangs or 0) >= 12 then
		return false, "Flashbangs full (12/12)! Press [6] to stun rival squads."
	end
	local cost = WeaponConfig.GADGET_PRICES.Flashbang
	if not bypassGold and not PlayerDataService.SpendCoins(player, cost) then
		return false, string.format("Need %d Gold to buy 3x Contraband Flashbangs!", cost)
	end
	local newCount = PlayerDataService.AddFlashbangs(player, 3)
	return true, string.format("Bought 3x Contraband Flashbangs (%d/12). Press [6] to stun enemies for 4s!", newCount)
end

function BlackMarketService.ThrowFlashbang(player: Player): (boolean, string)
	local char = player.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not char or not root or not root:IsA("BasePart") then
		return false, "Character unavailable!"
	end
	if not PlayerDataService.ConsumeFlashbang(player) then
		return false, string.format("Out of Flashbangs! Buy 3x (%dG or 25 R$) in Black Market -> Gadgets.", WeaponConfig.GADGET_PRICES.Flashbang)
	end

	local startPos = root.Position + Vector3.new(0, 1.4, 0)
	local look = root.CFrame.LookVector
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { char }
	local hitWall = Workspace:Raycast(startPos, look * 16, rayParams)
	local landPos = if hitWall then (hitWall.Position - look * 1.4) else (root.Position + look * 15 + Vector3.new(0, -1.2, 0))

	-- 3D Cylindrical Stun Canister
	local can = Instance.new("Part")
	can.Name = "TacticalFlashbang"
	can.Shape = Enum.PartType.Cylinder
	can.Size = Vector3.new(0.82, 0.34, 0.34)
	can.CFrame = CFrame.new(landPos) * CFrame.Angles(0, 0, math.rad(90))
	can.Color = Color3.fromRGB(168, 174, 184)
	can.Material = Enum.Material.Metal
	can.Anchored = true
	can.CanCollide = false
	can.Parent = Workspace

	local myFaction = BaseService.GetPlayerFactionId(player)
	emitCombatSFX("MeleeSwing", startPos, nil)

	task.delay(0.32, function()
		if can.Parent then can:Destroy() end
		local now = os.clock()

		-- Bright White-Gold Concussion Flash Sphere + Expanding Shock Ring
		local flash = Instance.new("Part")
		flash.Name = "FlashbangBurst"
		flash.Shape = Enum.PartType.Ball
		flash.Size = Vector3.new(4, 4, 4)
		flash.CFrame = CFrame.new(landPos + Vector3.new(0, 1.2, 0))
		flash.Color = Color3.fromRGB(255, 250, 224)
		flash.Material = Enum.Material.Neon
		flash.Transparency = 0.08
		flash.Anchored = true
		flash.CanCollide = false
		flash.CastShadow = false
		flash.Parent = Workspace

		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 248, 220)
		pl.Brightness = 8
		pl.Range = 46
		pl.Shadows = false
		pl.Parent = flash

		local ring = Instance.new("Part")
		ring.Name = "FlashShockRing"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.18, 3, 3)
		ring.CFrame = CFrame.new(landPos + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
		ring.Color = Color3.fromRGB(244, 236, 198)
		ring.Material = Enum.Material.Neon
		ring.Transparency = 0.25
		ring.Anchored = true
		ring.CanCollide = false
		ring.Parent = Workspace

		emitCombatSFX("FlashbangPop", landPos, nil)

		task.spawn(function()
			for step = 1, 10 do
				task.wait(0.028)
				local u = step / 10
				if flash.Parent then
					local sz = 4 + u * 26
					flash.Size = Vector3.new(sz, sz, sz)
					flash.Transparency = 0.08 + u * 0.92
					pl.Brightness = 8 * (1 - u)
				end
				if ring.Parent then
					local rsz = 3 + u * 44
					ring.Size = Vector3.new(0.16, rsz, rsz)
					ring.Transparency = 0.25 + u * 0.75
				end
			end
			if flash.Parent then flash:Destroy() end
			if ring.Parent then ring:Destroy() end
		end)

		-- Stun & Disorient all hostile Samurai, Ninja, Mafia & Turf squads within 32 studs for 4.0 seconds!
		local stunnedCount = 0
		local seen: { [Model]: boolean } = {}
		for _, tagName in ipairs(HOSTILE_UNIT_TAGS) do
			for _, unit in ipairs(CollectionService:GetTagged(tagName)) do
				if unit:IsA("Model") and not seen[unit] then
					if tagName == "TurfGuardUnit" and unit:GetAttribute("Faction") == myFaction then
						continue
					end
					seen[unit] = true
					local uRoot = unit:FindFirstChild("HumanoidRootPart")
					local uHum = unit:FindFirstChildOfClass("Humanoid")
					if uRoot and uRoot:IsA("BasePart") and uHum and uHum.Health > 0 then
						if (uRoot.Position - landPos).Magnitude <= 32 then
							stunnedCount += 1
							unit:SetAttribute("StunnedUntil", now + 4.0)
							local prevSpeed = unit:GetAttribute("PreStunWalkSpeed")
							if typeof(prevSpeed) ~= "number" or prevSpeed <= 0 then
								local curSpd = if uHum.WalkSpeed > 0 then uHum.WalkSpeed else 14
								unit:SetAttribute("PreStunWalkSpeed", curSpd)
							end
							uHum.WalkSpeed = 0

							-- Visible Disoriented Stun Halo & Spark Emitter above stunned enemy head
							local head = unit:FindFirstChild("Head")
							if head and head:IsA("BasePart") then
								local oldHalo = head:FindFirstChild("FlashStunFX")
								if oldHalo then oldHalo:Destroy() end
								local pe = Instance.new("ParticleEmitter")
								pe.Name = "FlashStunFX"
								pe.Color = ColorSequence.new(Color3.fromRGB(255, 232, 128), Color3.fromRGB(255, 255, 255))
								pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.42), NumberSequenceKeypoint.new(1, 0) })
								pe.Lifetime = NumberRange.new(0.4, 0.7)
								pe.Rate = 18
								pe.Speed = NumberRange.new(2.5, 5.5)
								pe.SpreadAngle = Vector2.new(180, 180)
								pe.LightEmission = 0.9
								pe.Parent = head

								task.delay(4.0, function()
									if pe.Parent then pe:Destroy() end
									if unit.Parent and uHum.Parent and uHum.Health > 0 then
										local su = unit:GetAttribute("StunnedUntil")
										if typeof(su) ~= "number" or os.clock() >= su - 0.05 then
											local restore = unit:GetAttribute("PreStunWalkSpeed")
											uHum.WalkSpeed = if typeof(restore) == "number" and restore > 0 then restore else 14
										end
									end
								end)
							end
						end
					end
				end
			end
		end

		if stunnedCount > 0 then
			emitCombatSFX("EnemyHitScream", landPos, nil)
		end
	end)

	local rem = PlayerDataService.GetProfile(player).Flashbangs or 0
	return true, string.format("Flashbang deployed! Stuns nearby rival squads for 4s (%d left).", rem)
end

function BlackMarketService.BuyC4Charges(player: Player, bypassGold: boolean?): (boolean, string)
	local prof = PlayerDataService.GetProfile(player)
	if (prof.C4Charges or 0) >= 8 then
		return false, "C4 Breach Charges full (8/8)! Press [7] to plant & detonate."
	end
	local cost = WeaponConfig.GADGET_PRICES.C4Charge
	if not bypassGold and not PlayerDataService.SpendCoins(player, cost) then
		return false, string.format("Need %d Gold to buy 2x Contraband C4 Breach Charges!", cost)
	end
	local newCount = PlayerDataService.AddC4Charges(player, 2)
	return true, string.format("Bought 2x Contraband C4 Breach Charges (%d/8). Press [7] to breach vaults & blast squads!", newCount)
end

function BlackMarketService.DeployC4Charge(player: Player): (boolean, string)
	local char = player.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not char or not root or not root:IsA("BasePart") then
		return false, "Character unavailable!"
	end
	if not PlayerDataService.ConsumeC4Charge(player) then
		return false, string.format("Out of C4 Breach Charges! Buy 2x (%dG or 35 R$) in Black Market -> Gadgets.", WeaponConfig.GADGET_PRICES.C4Charge)
	end

	local plantPos = root.Position + root.CFrame.LookVector * 6.5 + Vector3.new(0, -1.6, 0)
	local c4Model = Instance.new("Model")
	c4Model.Name = "PlantedC4Charge"

	local brick = Instance.new("Part")
	brick.Name = "C4Brick"
	brick.Size = Vector3.new(1.15, 0.36, 0.72)
	brick.CFrame = CFrame.new(plantPos) * CFrame.Angles(0, math.atan2(-root.CFrame.LookVector.X, -root.CFrame.LookVector.Z), 0)
	brick.Color = Color3.fromRGB(58, 66, 54)
	brick.Material = Enum.Material.SmoothPlastic
	brick.Anchored = true
	brick.CanCollide = false
	brick.Parent = c4Model

	local led = Instance.new("Part")
	led.Name = "DetonatorLED"
	led.Size = Vector3.new(0.20, 0.14, 0.20)
	led.CFrame = brick.CFrame * CFrame.new(0.28, 0.22, 0)
	led.Color = Color3.fromRGB(238, 42, 48)
	led.Material = Enum.Material.Neon
	led.Anchored = true
	led.CanCollide = false
	led.Parent = c4Model
	c4Model.Parent = Workspace

	-- 3 rapid blinking armed chirps over 1.15 seconds, then massive breach detonation!
	task.spawn(function()
		for i = 1, 3 do
			if led.Parent then
				led.Color = if i % 2 == 1 then Color3.fromRGB(255, 48, 54) else Color3.fromRGB(255, 204, 62)
			end
			emitCombatSFX("C4Beep", plantPos, nil)
			task.wait(0.36)
		end
		if c4Model.Parent then c4Model:Destroy() end

		-- Fiery Explosion Fireball + Shockwave Ring + Debris Particles!
		local blast = Instance.new("Part")
		blast.Name = "C4Fireball"
		blast.Shape = Enum.PartType.Ball
		blast.Size = Vector3.new(5, 5, 5)
		blast.CFrame = CFrame.new(plantPos + Vector3.new(0, 1.5, 0))
		blast.Color = Color3.fromRGB(255, 138, 42)
		blast.Material = Enum.Material.Neon
		blast.Transparency = 0.1
		blast.Anchored = true
		blast.CanCollide = false
		blast.Parent = Workspace

		local fireEmit = Instance.new("ParticleEmitter")
		fireEmit.Color = ColorSequence.new(Color3.fromRGB(255, 186, 68), Color3.fromRGB(48, 44, 42))
		fireEmit.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.8), NumberSequenceKeypoint.new(0.5, 5.2), NumberSequenceKeypoint.new(1, 0.4) })
		fireEmit.Lifetime = NumberRange.new(0.55, 1.05)
		fireEmit.Speed = NumberRange.new(18, 42)
		fireEmit.SpreadAngle = Vector2.new(180, 180)
		fireEmit.Drag = 3.5
		fireEmit.Parent = blast
		fireEmit:Emit(44)

		local ring = Instance.new("Part")
		ring.Name = "C4ShockRing"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.28, 4, 4)
		ring.CFrame = CFrame.new(plantPos + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
		ring.Color = Color3.fromRGB(248, 168, 72)
		ring.Material = Enum.Material.Neon
		ring.Transparency = 0.2
		ring.Anchored = true
		ring.CanCollide = false
		ring.Parent = Workspace

		emitCombatSFX("C4Explosion", plantPos, nil)

		task.spawn(function()
			for step = 1, 12 do
				task.wait(0.03)
				local u = step / 12
				if blast.Parent then
					local s = 5 + u * 22
					blast.Size = Vector3.new(s, s, s)
					blast.Transparency = 0.1 + u * 0.9
				end
				if ring.Parent then
					local rs = 4 + u * 46
					ring.Size = Vector3.new(0.22, rs, rs)
					ring.Transparency = 0.2 + u * 0.8
				end
			end
			if ring.Parent then ring:Destroy() end
			task.delay(1.1, function()
				if blast.Parent then blast:Destroy() end
			end)
		end)

		-- Heavy Explosive Damage (125 DMG) + Knockback to all hostile units within 26 studs!
		local myFaction = BaseService.GetPlayerFactionId(player)
		local seen: { [Model]: boolean } = {}
		local blastedCount = 0
		for _, tagName in ipairs(HOSTILE_UNIT_TAGS) do
			for _, unit in ipairs(CollectionService:GetTagged(tagName)) do
				if unit:IsA("Model") and not seen[unit] then
					if tagName == "TurfGuardUnit" and unit:GetAttribute("Faction") == myFaction then
						continue
					end
					seen[unit] = true
					local uRoot = unit:FindFirstChild("HumanoidRootPart")
					local uHum = unit:FindFirstChildOfClass("Humanoid")
					if uRoot and uRoot:IsA("BasePart") and uHum and uHum.Health > 0 then
						local delta = uRoot.Position - plantPos
						if delta.Magnitude <= 26 then
							blastedCount += 1
							local dir = if delta.Magnitude > 0.1 then delta.Unit else Vector3.new(1, 0, 0)
							unit:SetAttribute("LastHitDir", dir)
							uHum:TakeDamage(125)
							if uHum.Health > 0 then
								uRoot.AssemblyLinearVelocity = dir * 36 + Vector3.new(0, 16, 0)
							else
								PlayerDataService.AddRewards(player, 85, 32, 18)
								SyndicateContractService.RecordProgress(player, "EliminateHostiles", 1)
								for _, cb in ipairs(hostileKilledListeners) do
									task.spawn(cb, player, unit, "C4 Breach Charge")
								end
							end
						end
					end
				end
			end
		end
		if blastedCount > 0 then
			emitCombatSFX("EnemyDeathScream", plantPos, nil)
		end

		-- Breach Bonus against nearby Armored Bullion Trucks, Territory Vaults, or Rival Mafia Restaurants!
		local now = os.clock()
		local breachTargetKey: string? = nil
		local breachBonusGold = 0
		local breachLabel = ""

		local truck = Workspace:FindFirstChild("BlackoutBullionTruck", true)
		if truck and truck:IsA("Model") and truck.PrimaryPart and (truck.PrimaryPart.Position - plantPos).Magnitude <= 32 then
			breachTargetKey = "BullionTruck"
			breachBonusGold = 450
			breachLabel = "Armored Bullion Truck"
		end

		if not breachTargetKey then
			local mRestFolder = Workspace:FindFirstChild("MafiaControlledRestaurants")
			if mRestFolder then
				for _, rModel in ipairs(mRestFolder:GetChildren()) do
					if rModel:IsA("Model") and rModel.PrimaryPart and (rModel.PrimaryPart.Position - plantPos).Magnitude <= 36 then
						breachTargetKey = "MafiaRest_" .. rModel.Name
						breachBonusGold = 280
						breachLabel = "Reinforced Mafia Restaurant Vault"
						break
					end
				end
			end
		end

		if not breachTargetKey then
			for _, desc in ipairs(Workspace:GetChildren()) do
				if string.find(desc.Name, "Vault") and desc:IsA("Model") and desc.PrimaryPart and (desc.PrimaryPart.Position - plantPos).Magnitude <= 30 then
					breachTargetKey = "Vault_" .. desc.Name
					breachBonusGold = 260
					breachLabel = "Reinforced Syndicate Vault"
					break
				end
			end
		end

		if breachTargetKey and (now - (lastBreachBonusAt[breachTargetKey] or 0)) >= 25 then
			lastBreachBonusAt[breachTargetKey] = now
			PlayerDataService.AddRewards(player, breachBonusGold, 65, 32)
			local remotes = ReplicatedStorage:FindFirstChild("Remotes")
			local toastEv = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
			if toastEv and toastEv:IsA("RemoteEvent") then
				toastEv:FireClient(player, string.format("C4 BREACH SUCCESS: Blew open %s (+%dG, +32 Rep)!", breachLabel, breachBonusGold))
			end
		end
	end)

	local rem = PlayerDataService.GetProfile(player).C4Charges or 0
	return true, string.format("C4 Breach Charge armed — stand clear! (%d left)", rem)
end

function BlackMarketService.BuyShadowDash(player: Player, bypassGold: boolean?): (boolean, string)
	if PlayerDataService.HasShadowDash(player) then
		return false, "Shadow Smoke Dash already unlocked! Press [8] to dash & gain 1.5x backstab crits."
	end
	local baseCost = WeaponConfig.GADGET_PRICES.ShadowDash
	local effectiveCost, isDeal, discPct = BlackMarketService.GetEffectivePrice("ShadowDash", "ShadowDash", baseCost)
	if not bypassGold and not PlayerDataService.SpendCoins(player, effectiveCost) then
		return false, string.format("Need %d Gold to unlock permanent Shadow Smoke Dash!", effectiveCost)
	end
	PlayerDataService.UnlockShadowDash(player)
	if isDeal and not bypassGold then
		return true, string.format("DON VINNIE'S DROP (-%d%%)! Unlocked SHADOW SMOKE DASH for %dG (saved %dG)! Press [8]!", discPct, effectiveCost, math.max(0, baseCost - effectiveCost))
	end
	return true, "Unlocked SHADOW SMOKE DASH! Press [8] to blink through smoke & score 1.5x backstab crits!"
end

function BlackMarketService.TriggerShadowDash(player: Player): (boolean, string)
	if not PlayerDataService.HasShadowDash(player) then
		return false, string.format("Unlock Shadow Smoke Dash (%dG or 89 R$) in Black Market -> Gadgets first!", WeaponConfig.GADGET_PRICES.ShadowDash)
	end
	local now = os.clock()
	local lastAt = lastShadowDashAt[player] or 0
	if (now - lastAt) < SHADOW_DASH_COOLDOWN then
		return false, string.format("Shadow Dash recharging (%.1fs)...", SHADOW_DASH_COOLDOWN - (now - lastAt))
	end

	local char = player.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if not char or not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
		return false, "Character unavailable!"
	end

	lastShadowDashAt[player] = now
	local startPos = root.Position
	local dashDir = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if dashDir.Magnitude < 0.05 then
		dashDir = Vector3.new(0, 0, -1)
	else
		dashDir = dashDir.Unit
	end

	-- Wall-safe raycast so Shadow Dash never clips inside buildings
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { char }
	local maxDist = 26
	local wallHit = Workspace:Raycast(startPos + Vector3.new(0, 1.2, 0), dashDir * maxDist, rayParams)
	local actualDist = if wallHit then math.max(3, wallHit.Distance - 2.6) else maxDist
	local endPos = startPos + dashDir * actualDist

	-- Spawn dark Ninja Smoke Burst at origin + 3 shadowy translucent afterimages along dash trail!
	local smokeOrigin = Instance.new("Part")
	smokeOrigin.Name = "ShadowDashSmoke"
	smokeOrigin.Size = Vector3.new(1, 1, 1)
	smokeOrigin.CFrame = CFrame.new(startPos)
	smokeOrigin.Transparency = 1
	smokeOrigin.Anchored = true
	smokeOrigin.CanCollide = false
	smokeOrigin.Parent = Workspace
	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(Color3.fromRGB(22, 24, 32), Color3.fromRGB(84, 88, 102))
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.6), NumberSequenceKeypoint.new(1, 6.2) })
	pe.Lifetime = NumberRange.new(0.45, 0.85)
	pe.Speed = NumberRange.new(4, 11)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Parent = smokeOrigin
	pe:Emit(26)
	task.delay(1.2, function()
		if smokeOrigin.Parent then smokeOrigin:Destroy() end
	end)

	for i = 1, 3 do
		local ghostPos = startPos:Lerp(endPos, i / 4)
		local ghost = Instance.new("Part")
		ghost.Name = "ShadowAfterimage_" .. tostring(i)
		ghost.Size = Vector3.new(2.0, 4.8, 1.1)
		ghost.CFrame = CFrame.lookAt(ghostPos, ghostPos + dashDir)
		ghost.Color = Color3.fromRGB(24, 26, 34)
		ghost.Material = Enum.Material.SmoothPlastic
		ghost.Transparency = 0.35 + i * 0.12
		ghost.Anchored = true
		ghost.CanCollide = false
		ghost.CastShadow = false
		ghost.Parent = Workspace
		task.delay(0.32 + i * 0.06, function()
			if ghost.Parent then ghost:Destroy() end
		end)
	end

	-- Move player cleanly into shadow flank position + grant dodge grace & 1.5x Shadow Backstab Crit!
	local targetYaw = math.atan2(-dashDir.X, -dashDir.Z)
	char:PivotTo(CFrame.new(endPos.X, math.max(startPos.Y, 4.5), endPos.Z) * CFrame.Angles(0, targetYaw, 0))
	player:SetAttribute("InSmokeUntil", math.max(tonumber(player:GetAttribute("InSmokeUntil")) or 0, now + 1.2))
	player:SetAttribute("ShadowDodgeUntil", now + 0.75)
	player:SetAttribute("ShadowBackstabUntil", now + 3.0)
	emitCombatSFX("ShadowDash", endPos, nil)

	return true, "SHADOW SMOKE DASH! Dodged incoming fire — next hit deals 1.5x Backstab Crit!"
end

function BlackMarketService.EquipWeaponMasterySkin(player: Player, weaponId: string, skinId: string): (boolean, string)
	if not playerOwnsWeapon(player, weaponId) then
		return false, "Buy this weapon first to equip Mastery finishes!"
	end
	local ok, msg = PlayerDataService.SetWeaponSkin(player, weaponId, skinId)
	if not ok then
		return false, msg
	end
	syncToolAmmoAttributes(player, weaponId)
	local spec = BlackMarketService.ITEMS[weaponId]
	local mTier = WeaponConfig.MASTERY_TIERS[skinId]
	local wName = if spec then spec.DisplayName else weaponId
	local sName = if mTier then mTier.DisplayName else skinId
	return true, string.format("Equipped %s finish on %s!", sName, wName)
end

-- ============================================================================
-- DON VINNIE'S 5-MINUTE ROTATING SMUGGLER DROP (35% OFF DAY / 45% OFF NIGHT!)
-- ============================================================================
function BlackMarketService.GetActiveSmugglerDeal(): { [string]: any }
	local nowSec = math.floor(Workspace:GetServerTimeNow())
	local interval = WeaponConfig.SMUGGLER_DROP_INTERVAL_SEC
	local epoch = math.floor(nowSec / interval)
	local remSec = math.max(1, interval - (nowSec % interval))
	local pool = WeaponConfig.SMUGGLER_DEAL_POOL
	local entry = pool[(epoch % #pool) + 1]
	local quips = WeaponConfig.SMUGGLER_QUIPS
	local quip = quips[(epoch % #quips) + 1]
	local isNight = (ReplicatedStorage:GetAttribute("IsNight") == true)
	local discPct = if isNight then WeaponConfig.SMUGGLER_NIGHT_DISCOUNT_PCT else WeaponConfig.SMUGGLER_DAY_DISCOUNT_PCT

	local displayName = entry.ItemId
	local basePrice = 8500
	local rarity = "Epic"
	local previewCategory = "Weapon"
	local previewId = entry.ItemId
	local robuxPrice: number? = nil
	local robuxItemId: string? = nil
	local reqLevel = 1

	if entry.Category == "Weapon" then
		local w = WeaponConfig.WEAPONS[entry.ItemId]
		if w then
			displayName = w.DisplayName
			basePrice = w.Price
			rarity = w.Rarity
			previewCategory = "Weapon"
			previewId = w.Id
			robuxPrice = w.RobuxPrice
			robuxItemId = w.RobuxItemId
			reqLevel = w.RequiredLevel
		end
	elseif entry.Category == "GuardClass" then
		local c = BodyguardConfig.CLASSES[entry.ItemId :: BodyguardConfig.GuardClassId]
		if c then
			displayName = c.DisplayName
			basePrice = c.Cost
			rarity = c.Rarity
			previewCategory = "Bodyguard"
			previewId = c.Id
			robuxPrice = c.RobuxPrice
			robuxItemId = c.RobuxItemId
			reqLevel = c.RequiredLevel
		end
	elseif entry.Category == "GuardGear" then
		local g = BodyguardConfig.GEAR[entry.ItemId]
		if g then
			displayName = g.DisplayName
			basePrice = g.Price
			rarity = g.Rarity
			previewCategory = "Equipment"
			previewId = g.Id
			robuxPrice = g.RobuxPrice
			robuxItemId = g.RobuxItemId
			reqLevel = g.RequiredLevel
		end
	else
		displayName = "Shadow Smoke Dash"
		basePrice = WeaponConfig.GADGET_PRICES.ShadowDash
		rarity = "Legendary"
		previewCategory = "Equipment"
		previewId = "ShadowDash"
		robuxPrice = 89
		reqLevel = 1
	end

	local rawDeal = basePrice * (100 - discPct) / 100
	local dealPrice = math.max(500, math.floor(rawDeal / 25 + 0.5) * 25)

	return {
		DealId = string.format("%d_%s_%s", epoch, entry.Category, entry.ItemId),
		Epoch = epoch,
		Category = entry.Category,
		ItemId = entry.ItemId,
		DisplayName = displayName,
		Rarity = rarity,
		BasePrice = basePrice,
		DealPrice = dealPrice,
		DiscountPct = discPct,
		IsNightBonus = isNight,
		TimeRemaining = remSec,
		Quip = quip,
		PreviewCategory = previewCategory,
		PreviewId = previewId,
		RobuxPrice = robuxPrice,
		RobuxItemId = robuxItemId,
		RequiredLevel = reqLevel,
	}
end

function BlackMarketService.GetEffectivePrice(category: string, itemId: string, basePrice: number): (number, boolean, number)
	local deal = BlackMarketService.GetActiveSmugglerDeal()
	if deal and deal.Category == category and deal.ItemId == itemId and basePrice > 0 then
		return deal.DealPrice, true, deal.DiscountPct
	end
	return basePrice, false, 0
end

function BlackMarketService.GetCatalogPayload(player: Player): { [string]: any }
	local profile = PlayerDataService.GetProfile(player)
	local armor = math.clamp(math.floor(profile.Armor or 0), 0, 100)
	local ownedMap: { [string]: boolean } = {}
	for _, wid in ipairs(WeaponConfig.WEAPON_ORDER) do
		if playerOwnsWeapon(player, wid) then
			ownedMap[wid] = true
		end
	end
	local ammoCopy: { [string]: number } = {}
	for _, aid in ipairs(WeaponConfig.AMMO_ORDER) do
		ammoCopy[aid] = PlayerDataService.GetAmmo(player, aid)
	end
	return {
		OwnedWeapons = ownedMap,
		AmmoInventory = ammoCopy,
		WeaponMods = profile.WeaponMods or {},
		WeaponKills = profile.WeaponKills or {},
		WeaponSkins = profile.WeaponSkins or {},
		HasKevlarVest = armor > 0,
		Armor = armor,
		SmokeGrenades = profile.SmokeGrenades or 0,
		Flashbangs = profile.Flashbangs or 0,
		C4Charges = profile.C4Charges or 0,
		HasShadowDash = profile.HasShadowDash == true,
		HasAmmoDiscount = PlayerDataService.HasBusiness(player, "BackAlleyArms"),
		SmugglerDeal = BlackMarketService.GetActiveSmugglerDeal(),
	}
end

function BlackMarketService.Start(): ()
	if isRunning then return end
	isRunning = true

	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotes then
		local f = Instance.new("Folder")
		f.Name = "Remotes"
		f.Parent = ReplicatedStorage
		remotes = f
	end

	local function ensureRemote(name: string): RemoteEvent
		local ex = remotes:FindFirstChild(name)
		if ex and ex:IsA("RemoteEvent") then return ex end
		local c = Instance.new("RemoteEvent")
		c.Name = name
		c.Parent = remotes
		return c
	end

	fireEv = ensureRemote("WeaponFire")
	reloadEv = ensureRemote("WeaponReload")
	ammoSyncEv = ensureRemote("AmmoSync")
	sfxEv = ensureRemote("CombatSFX")
	openUiEv = ensureRemote("OpenBlackMarketUI")
	combatFeedbackEv = ensureRemote("CombatFeedback")

	if fireEv then
		table.insert(conns, fireEv.OnServerEvent:Connect(handleWeaponFire))
	end
	if reloadEv then
		table.insert(conns, reloadEv.OnServerEvent:Connect(handleWeaponReload))
	end

	-- Wire 3D Black Market Dealer ProximityPrompt
	local map = Workspace:FindFirstChild("FoodEmpireMap")
	local bm = if map then map:FindFirstChild("BlackMarketOutpost") else nil
	local prompt = if bm then bm:FindFirstChild("OpenBlackMarketPrompt", true) else nil
	if prompt and prompt:IsA("ProximityPrompt") then
		table.insert(
			conns,
			prompt.Triggered:Connect(function(player)
				if openUiEv then
					openUiEv:FireClient(player)
				end
			end)
		)
	end

	local function hookCharacter(player: Player, char: Model)
		if charRemoveConns[player] then
			charRemoveConns[player]:Disconnect()
			charRemoveConns[player] = nil
		end
		charRemoveConns[player] = char.ChildRemoved:Connect(function(child: Instance)
			if child:IsA("Tool") then
				local wid = child:GetAttribute("WeaponId")
				if typeof(wid) == "string" then
					cancelReload(player, wid, true)
				end
			end
		end)
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.Died:Connect(function()
				cancelAllReloads(player, false)
			end)
		end
	end

	local function hookPlayer(player: Player)
		if charConns[player] then charConns[player]:Disconnect() end
		charConns[player] = player.CharacterAdded:Connect(function(newChar: Model)
			cancelAllReloads(player, false)
			hookCharacter(player, newChar)
			task.delay(0.4, function()
				if player.Parent then
					grantOwnedGearToPlayer(player, true)
				end
			end)
		end)
		if player.Character then
			hookCharacter(player, player.Character)
			grantOwnedGearToPlayer(player, true)
		end
	end

	table.insert(conns, Players.PlayerAdded:Connect(hookPlayer))
	table.insert(
		conns,
		Players.PlayerRemoving:Connect(function(p)
			lastFireAt[p] = nil
			playerMagState[p] = nil
			playerKillStreaks[p] = nil
			if charConns[p] then charConns[p]:Disconnect(); charConns[p] = nil end
			if charRemoveConns[p] then charRemoveConns[p]:Disconnect(); charRemoveConns[p] = nil end
		end)
	)
	for _, p in ipairs(Players:GetPlayers()) do
		hookPlayer(p)
	end

	-- Broadcast server-wide toast whenever Don Vinnie's 5-minute Smuggler Contraband Drop rotates!
	local lastAnnouncedEpoch = BlackMarketService.GetActiveSmugglerDeal().Epoch
	smugglerWatcherThread = task.spawn(function()
		while isRunning do
			task.wait(5)
			if not isRunning then break end
			local deal = BlackMarketService.GetActiveSmugglerDeal()
			if deal.Epoch ~= lastAnnouncedEpoch then
				lastAnnouncedEpoch = deal.Epoch
				local rFolder = ReplicatedStorage:FindFirstChild("Remotes")
				local toastEv = if rFolder then rFolder:FindFirstChild("MilestoneToast") else nil
				if toastEv and toastEv:IsA("RemoteEvent") then
					local prefix = if deal.IsNightBonus then "MIDNIGHT HEIST DROP" else "DON VINNIE'S BLACK MARKET DROP"
					toastEv:FireAllClients(string.format(
						"%s: %s is -%d%% OFF GOLD (%dG -> %dG) for 5 min! Open Black Market!",
						prefix,
						deal.DisplayName,
						deal.DiscountPct,
						deal.BasePrice,
						deal.DealPrice
					))
				end
			end
		end
	end)

	print("[Food Empire] BlackMarketService started (13 Weapons, Contraband Economy, Rotating Smuggler Drop & CombatSFX ready)!")
end

function BlackMarketService.Stop(): ()
	isRunning = false
	if smugglerWatcherThread then
		task.cancel(smugglerWatcherThread)
		smugglerWatcherThread = nil
	end
	for _, c in ipairs(conns) do c:Disconnect() end
	table.clear(conns)
	for p, c in pairs(charConns) do c:Disconnect(); charConns[p] = nil end
	for p, c in pairs(charRemoveConns) do c:Disconnect(); charRemoveConns[p] = nil end
	table.clear(playerMagState)
end

return BlackMarketService
