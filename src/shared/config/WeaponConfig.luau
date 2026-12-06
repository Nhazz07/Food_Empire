--!strict

-- Shared configuration for all Black Market Weapons, Ammo Calibers, Recoil Profiles & Reload Mechanics.
-- Used by both BlackMarketService (server authority) and WeaponController / EmpireMenuController (client UI & feel).

export type AmmoTypeId = "Pistol9mm" | "Shotgun12G" | "SMG45" | "Rifle556" | "Sniper308"
export type WeaponCategory = "Pistol" | "Shotgun" | "SMG" | "AssaultRifle" | "Sniper" | "Melee"
export type ReloadType = "Magazine" | "ShellByShell"
export type WeaponRarity = "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary" | "Mythic"
export type MarketTier = "Market" | "BlackMarket"

export type AmmoPackOption = {
	Quantity: number,
	Price: number,
}

export type AmmoTypeSpec = {
	Id: AmmoTypeId,
	DisplayName: string,
	ShortName: string,
	Icon: string,
	MaxReserve: number,
	StarterReserve: number,
	Packs: { AmmoPackOption },
	AccentColor: Color3,
}

export type WeaponSpec = {
	Id: string,
	DisplayName: string,
	Icon: string,
	Category: WeaponCategory,
	Rarity: WeaponRarity,
	MarketTier: MarketTier?, -- "Market" (regular city market) | "BlackMarket" (underground contraband)
	Price: number,
	RobuxItemId: string?, -- Non-nil for optional Robux GamePass weapons
	RobuxPrice: number?,
	RequiredLevel: number,
	Description: string,
	Damage: number,
	Pellets: number,
	Range: number,
	Cooldown: number,
	AutoFire: boolean,
	Spread: number,
	AmmoType: AmmoTypeId,
	MagSize: number,
	ReloadType: ReloadType,
	ReloadTime: number, -- Full magazine swap time OR per-shell insert time for ShellByShell
	ShellFinishTime: number?, -- Pump finish time after shotgun shell reload
	RecoilPitchDeg: number,
	RecoilBackStuds: number,
	RecoilYawDeg: number,
	RecoilCapDeg: number,
	AudioKey: "PistolShot" | "ShotgunBlast" | "SMGShot",
	ModelStyle: "StreetPistol" | "PepperShotgun" | "TacticalSMG" | "SilencedDeagle" | "AutoCombatShotgun" | "SyndicateCarbine" | "ShadowSniper" | "GoldenEmperorPistol" | "CrimsonDragonAR" | "MafiaKnife" | "SamuraiKatana" | "SyndicateTommyDrum" | "PhantomAssassinRifle",
	AccentColor: Color3,
	IsMelee: boolean?,
	AlwaysSuppressed: boolean?,
}

local WeaponConfig = {}

WeaponConfig.RARITY_COLORS = {
	Common = Color3.fromRGB(160, 168, 184),
	Uncommon = Color3.fromRGB(68, 198, 114),
	Rare = Color3.fromRGB(58, 152, 242),
	Epic = Color3.fromRGB(174, 86, 242),
	Legendary = Color3.fromRGB(246, 178, 42),
	Mythic = Color3.fromRGB(244, 72, 92),
} :: { [WeaponRarity]: Color3 }

WeaponConfig.AMMO_ORDER = {
	"Pistol9mm",
	"Shotgun12G",
	"SMG45",
	"Rifle556",
	"Sniper308",
} :: { AmmoTypeId }

WeaponConfig.AMMO_TYPES = {
	Pistol9mm = {
		Id = "Pistol9mm",
		DisplayName = "9mm Pistol Rounds",
		ShortName = "9mm",
		Icon = "9MM",
		MaxReserve = 144,
		StarterReserve = 60,
		Packs = {
			{ Quantity = 24, Price = 200 },
			{ Quantity = 60, Price = 450 },
			{ Quantity = 120, Price = 825 },
		},
		AccentColor = Color3.fromRGB(142, 162, 196),
	},
	Shotgun12G = {
		Id = "Shotgun12G",
		DisplayName = "12-Gauge Shotgun Shells",
		ShortName = "12G Shells",
		Icon = "12G",
		MaxReserve = 60,
		StarterReserve = 24,
		Packs = {
			{ Quantity = 12, Price = 275 },
			{ Quantity = 24, Price = 500 },
			{ Quantity = 48, Price = 925 },
		},
		AccentColor = Color3.fromRGB(228, 86, 56),
	},
	SMG45 = {
		Id = "SMG45",
		DisplayName = ".45 ACP SMG Rounds",
		ShortName = ".45 ACP",
		Icon = ".45",
		MaxReserve = 240,
		StarterReserve = 120,
		Packs = {
			{ Quantity = 60, Price = 375 },
			{ Quantity = 120, Price = 675 },
			{ Quantity = 240, Price = 1225 },
		},
		AccentColor = Color3.fromRGB(242, 186, 52),
	},
	Rifle556 = {
		Id = "Rifle556",
		DisplayName = "5.56mm Rifle Rounds",
		ShortName = "5.56mm",
		Icon = "556",
		MaxReserve = 210,
		StarterReserve = 90,
		Packs = {
			{ Quantity = 30, Price = 350 },
			{ Quantity = 90, Price = 925 },
			{ Quantity = 180, Price = 1700 },
		},
		AccentColor = Color3.fromRGB(246, 134, 48),
	},
	Sniper308 = {
		Id = "Sniper308",
		DisplayName = ".308 Magnum Rounds",
		ShortName = ".308 Mag",
		Icon = "308",
		MaxReserve = 50,
		StarterReserve = 20,
		Packs = {
			{ Quantity = 10, Price = 450 },
			{ Quantity = 25, Price = 1000 },
			{ Quantity = 50, Price = 1850 },
		},
		AccentColor = Color3.fromRGB(168, 92, 242),
	},
} :: { [AmmoTypeId]: AmmoTypeSpec }

WeaponConfig.WEAPON_ORDER = {
	"MafiaKnife",
	"SamuraiKatana",
	"StreetPistol",
	"SilencedDeagle",
	"PepperShotgun",
	"AutoCombatShotgun",
	"TacticalSMG",
	"SyndicateCarbine",
	"SyndicateTommyDrum",
	"ShadowSniper",
	"PhantomAssassinRifle",
	"GoldenEmperorPistol",
	"CrimsonDragonAR",
}

WeaponConfig.WEAPONS = {
	StreetPistol = {
		Id = "StreetPistol",
		DisplayName = "Street Pistol",
		Icon = "PST",
		Category = "Pistol",
		Rarity = "Common",
		Price = 1250,
		RobuxItemId = nil,
		RobuxPrice = 29,
		RequiredLevel = 1,
		Description = "Dependable 9mm semi-auto sidearm (12-rd mag). Balanced handling and snappy reload.",
		Damage = 32,
		Pellets = 1,
		Range = 95,
		Cooldown = 0.22,
		AutoFire = false,
		Spread = 0.012,
		AmmoType = "Pistol9mm",
		MagSize = 12,
		ReloadType = "Magazine",
		ReloadTime = 1.45,
		ShellFinishTime = nil,
		RecoilPitchDeg = 7.5,
		RecoilBackStuds = 0.16,
		RecoilYawDeg = 1.2,
		RecoilCapDeg = 16,
		AudioKey = "PistolShot",
		ModelStyle = "StreetPistol",
		AccentColor = Color3.fromRGB(142, 152, 174),
	},
	SilencedDeagle = {
		Id = "SilencedDeagle",
		DisplayName = "Enforcer Heavy Pistol",
		Icon = "DGL",
		Category = "Pistol",
		Rarity = "Rare",
		Price = 3400,
		RobuxItemId = nil,
		RobuxPrice = 59,
		RequiredLevel = 2,
		Description = "High-caliber heavy pistol (8-rd mag, 54 DMG). Punches through Hard & Elite rivals.",
		Damage = 54,
		Pellets = 1,
		Range = 115,
		Cooldown = 0.34,
		AutoFire = false,
		Spread = 0.010,
		AmmoType = "Pistol9mm",
		MagSize = 8,
		ReloadType = "Magazine",
		ReloadTime = 1.65,
		ShellFinishTime = nil,
		RecoilPitchDeg = 10.5,
		RecoilBackStuds = 0.22,
		RecoilYawDeg = 1.8,
		RecoilCapDeg = 20,
		AudioKey = "PistolShot",
		ModelStyle = "SilencedDeagle",
		AccentColor = Color3.fromRGB(64, 152, 236),
	},
	PepperShotgun = {
		Id = "PepperShotgun",
		DisplayName = "Pepper Shotgun",
		Icon = "SHG",
		Category = "Shotgun",
		Rarity = "Uncommon",
		Price = 2750,
		RobuxItemId = nil,
		RobuxPrice = 49,
		RequiredLevel = 1,
		Description = "Pump-action 12G scattergun (6 shells loaded individually, 4 pellets x 24 DMG!).",
		Damage = 24,
		Pellets = 4,
		Range = 62,
		Cooldown = 0.72,
		AutoFire = false,
		Spread = 0.072,
		AmmoType = "Shotgun12G",
		MagSize = 6,
		ReloadType = "ShellByShell",
		ReloadTime = 0.50,
		ShellFinishTime = 0.25,
		RecoilPitchDeg = 13.5,
		RecoilBackStuds = 0.30,
		RecoilYawDeg = 2.4,
		RecoilCapDeg = 24,
		AudioKey = "ShotgunBlast",
		ModelStyle = "PepperShotgun",
		AccentColor = Color3.fromRGB(238, 92, 48),
	},
	AutoCombatShotgun = {
		Id = "AutoCombatShotgun",
		DisplayName = "Breacher Combat Shotgun",
		Icon = "CSG",
		Category = "Shotgun",
		Rarity = "Epic",
		Price = 8500,
		RobuxItemId = nil,
		RobuxPrice = 89,
		RequiredLevel = 4,
		Description = "Underground rapid-cycle 8-shell tactical shotgun (5 pellets x 26 DMG!). Devastating in close raids.",
		Damage = 26,
		Pellets = 5,
		Range = 68,
		Cooldown = 0.46,
		AutoFire = false,
		Spread = 0.068,
		AmmoType = "Shotgun12G",
		MagSize = 8,
		ReloadType = "ShellByShell",
		ReloadTime = 0.42,
		ShellFinishTime = 0.22,
		RecoilPitchDeg = 12.0,
		RecoilBackStuds = 0.28,
		RecoilYawDeg = 2.2,
		RecoilCapDeg = 22,
		AudioKey = "ShotgunBlast",
		ModelStyle = "AutoCombatShotgun",
		AccentColor = Color3.fromRGB(178, 78, 242),
	},
	TacticalSMG = {
		Id = "TacticalSMG",
		DisplayName = "Tactical SMG",
		Icon = "SMG",
		Category = "SMG",
		Rarity = "Rare",
		Price = 4750,
		RobuxItemId = nil,
		RobuxPrice = 69,
		RequiredLevel = 2,
		Description = "Hold-to-fire .45 ACP submachine gun (30-rd mag, 0.16s rate). Shreds Mafia patrols.",
		Damage = 22,
		Pellets = 1,
		Range = 104,
		Cooldown = 0.11,
		AutoFire = true,
		Spread = 0.022,
		AmmoType = "SMG45",
		MagSize = 30,
		ReloadType = "Magazine",
		ReloadTime = 1.80,
		ShellFinishTime = nil,
		RecoilPitchDeg = 4.2,
		RecoilBackStuds = 0.10,
		RecoilYawDeg = 1.6,
		RecoilCapDeg = 15,
		AudioKey = "SMGShot",
		ModelStyle = "TacticalSMG",
		AccentColor = Color3.fromRGB(238, 174, 38),
	},
	SyndicateCarbine = {
		Id = "SyndicateCarbine",
		DisplayName = "Syndicate 5.56 Carbine",
		Icon = "CAR",
		Category = "AssaultRifle",
		Rarity = "Epic",
		Price = 11500,
		RobuxItemId = nil,
		RobuxPrice = 99,
		RequiredLevel = 4,
		Description = "Smuggled full-auto 5.56mm assault rifle (28-rd mag, 34 DMG, 138 range). Built for Elite & Boss wars.",
		Damage = 34,
		Pellets = 1,
		Range = 138,
		Cooldown = 0.14,
		AutoFire = true,
		Spread = 0.015,
		AmmoType = "Rifle556",
		MagSize = 28,
		ReloadType = "Magazine",
		ReloadTime = 2.00,
		ShellFinishTime = nil,
		RecoilPitchDeg = 5.4,
		RecoilBackStuds = 0.14,
		RecoilYawDeg = 1.5,
		RecoilCapDeg = 17,
		AudioKey = "SMGShot",
		ModelStyle = "SyndicateCarbine",
		AccentColor = Color3.fromRGB(242, 128, 44),
	},
	ShadowSniper = {
		Id = "ShadowSniper",
		DisplayName = "Shadow .308 Sniper",
		Icon = "SNP",
		Category = "Sniper",
		Rarity = "Legendary",
		Price = 14500,
		RobuxItemId = nil,
		RobuxPrice = 129,
		RequiredLevel = 5,
		Description = "Contraband long-range .308 bolt rifle (5-rd mag, 118 DMG, 210 range). Drops Bosses from afar.",
		Damage = 118,
		Pellets = 1,
		Range = 210,
		Cooldown = 1.00,
		AutoFire = false,
		Spread = 0.003,
		AmmoType = "Sniper308",
		MagSize = 5,
		ReloadType = "Magazine",
		ReloadTime = 2.35,
		ShellFinishTime = nil,
		RecoilPitchDeg = 14.0,
		RecoilBackStuds = 0.34,
		RecoilYawDeg = 1.0,
		RecoilCapDeg = 22,
		AudioKey = "ShotgunBlast",
		ModelStyle = "ShadowSniper",
		AccentColor = Color3.fromRGB(246, 186, 48),
	},
	GoldenEmperorPistol = {
		Id = "GoldenEmperorPistol",
		DisplayName = "Golden Emperor Pistol",
		Icon = "GLD",
		Category = "Pistol",
		Rarity = "Mythic",
		Price = 0,
		RobuxItemId = "GoldenEmperorPistolPass",
		RobuxPrice = 129,
		RequiredLevel = 1,
		Description = "Optional Robux Exclusive: 24K Gold precision sidearm (15-rd mag, 46 DMG, rapid 1.2s reload).",
		Damage = 46,
		Pellets = 1,
		Range = 118,
		Cooldown = 0.20,
		AutoFire = false,
		Spread = 0.008,
		AmmoType = "Pistol9mm",
		MagSize = 15,
		ReloadType = "Magazine",
		ReloadTime = 1.20,
		ShellFinishTime = nil,
		RecoilPitchDeg = 6.5,
		RecoilBackStuds = 0.14,
		RecoilYawDeg = 0.9,
		RecoilCapDeg = 14,
		AudioKey = "PistolShot",
		ModelStyle = "GoldenEmperorPistol",
		AccentColor = Color3.fromRGB(255, 208, 56),
	},
	CrimsonDragonAR = {
		Id = "CrimsonDragonAR",
		DisplayName = "Crimson Dragon AR",
		Icon = "DRG",
		Category = "AssaultRifle",
		Rarity = "Mythic",
		Price = 0,
		RobuxItemId = "CrimsonDragonARPass",
		RobuxPrice = 249,
		RequiredLevel = 1,
		Description = "Optional Robux Exclusive: Custom crimson-gold 5.56mm rifle (35-rd mag, 39 DMG, tight recoil).",
		Damage = 39,
		Pellets = 1,
		Range = 148,
		Cooldown = 0.13,
		AutoFire = true,
		Spread = 0.011,
		AmmoType = "Rifle556",
		MagSize = 35,
		ReloadType = "Magazine",
		ReloadTime = 1.75,
		ShellFinishTime = nil,
		RecoilPitchDeg = 4.6,
		RecoilBackStuds = 0.12,
		RecoilYawDeg = 1.1,
		RecoilCapDeg = 15,
		AudioKey = "SMGShot",
		ModelStyle = "CrimsonDragonAR",
		AccentColor = Color3.fromRGB(238, 52, 74),
	},
	MafiaKnife = {
		Id = "MafiaKnife",
		DisplayName = "Stiletto Mafia Knife",
		Icon = "KNF",
		Category = "Melee",
		Rarity = "Uncommon",
		Price = 2400,
		RobuxItemId = nil,
		RobuxPrice = 39,
		RequiredLevel = 1,
		Description = "Concealed carbon-steel stiletto blade (52 DMG, ultra-fast 0.36s slash, 1.75x backstab/crit). No ammo needed.",
		Damage = 52,
		Pellets = 1,
		Range = 11,
		Cooldown = 0.36,
		AutoFire = false,
		Spread = 0.0,
		AmmoType = "Pistol9mm",
		MagSize = 99,
		ReloadType = "Magazine",
		ReloadTime = 0.5,
		ShellFinishTime = nil,
		RecoilPitchDeg = 0,
		RecoilBackStuds = 0,
		RecoilYawDeg = 0,
		RecoilCapDeg = 0,
		AudioKey = "PistolShot",
		ModelStyle = "MafiaKnife",
		AccentColor = Color3.fromRGB(142, 148, 162),
		IsMelee = true,
	},
	SamuraiKatana = {
		Id = "SamuraiKatana",
		DisplayName = "Kurogane Samurai Katana",
		Icon = "KAT",
		Category = "Melee",
		Rarity = "Legendary",
		Price = 9600,
		RobuxItemId = nil,
		RobuxPrice = 109,
		RequiredLevel = 3,
		Description = "Hand-forged Yakuza obsidian steel katana (96 DMG, wide 15-stud cleave arc, forward iaijutsu lunge). Cuts through Apex Mafia!",
		Damage = 96,
		Pellets = 1,
		Range = 15,
		Cooldown = 0.48,
		AutoFire = false,
		Spread = 0.0,
		AmmoType = "Pistol9mm",
		MagSize = 99,
		ReloadType = "Magazine",
		ReloadTime = 0.5,
		ShellFinishTime = nil,
		RecoilPitchDeg = 0,
		RecoilBackStuds = 0,
		RecoilYawDeg = 0,
		RecoilCapDeg = 0,
		AudioKey = "PistolShot",
		ModelStyle = "SamuraiKatana",
		AccentColor = Color3.fromRGB(186, 46, 52),
		IsMelee = true,
	},
	SyndicateTommyDrum = {
		Id = "SyndicateTommyDrum",
		DisplayName = "Syndicate .45 Drum Tommy",
		Icon = "DRUM",
		Category = "SMG",
		Rarity = "Legendary",
		Price = 17500,
		RobuxItemId = nil,
		RobuxPrice = 159,
		RequiredLevel = 4,
		Description = "Heavy mafia 50-round drum submachine gun (38 DMG, blistering 0.12s full-auto fire rate). Built to shred Apex Mafia garrisons.",
		Damage = 38,
		Pellets = 1,
		Range = 132,
		Cooldown = 0.10,
		AutoFire = true,
		Spread = 0.017,
		AmmoType = "SMG45",
		MagSize = 50,
		ReloadType = "Magazine",
		ReloadTime = 2.15,
		ShellFinishTime = nil,
		RecoilPitchDeg = 3.8,
		RecoilBackStuds = 0.11,
		RecoilYawDeg = 1.4,
		RecoilCapDeg = 15,
		AudioKey = "SMGShot",
		ModelStyle = "SyndicateTommyDrum",
		AccentColor = Color3.fromRGB(194, 152, 76),
	},
	PhantomAssassinRifle = {
		Id = "PhantomAssassinRifle",
		DisplayName = "Phantom .308 Assassin Rifle",
		Icon = "ASN",
		Category = "Sniper",
		Rarity = "Mythic",
		Price = 24000,
		RobuxItemId = nil,
		RobuxPrice = 189,
		RequiredLevel = 5,
		Description = "Integrally suppressed anti-armor assassin rifle (168 DMG, 6-rd mag, 235 range, 1.75x headshot crits, silent stealth hits).",
		Damage = 168,
		Pellets = 1,
		Range = 235,
		Cooldown = 0.78,
		AutoFire = false,
		Spread = 0.002,
		AmmoType = "Sniper308",
		MagSize = 6,
		ReloadType = "Magazine",
		ReloadTime = 2.10,
		ShellFinishTime = nil,
		RecoilPitchDeg = 11.5,
		RecoilBackStuds = 0.28,
		RecoilYawDeg = 0.8,
		RecoilCapDeg = 18,
		AudioKey = "PistolShot",
		ModelStyle = "PhantomAssassinRifle",
		AccentColor = Color3.fromRGB(168, 44, 58),
		AlwaysSuppressed = true,
	},
} :: { [string]: WeaponSpec }

export type GunsmithModId = "Suppressor" | "ExtendedMag" | "HeavyBarrel"

export type GunsmithModSpec = {
	Id: GunsmithModId,
	DisplayName: string,
	ShortLabel: string,
	Price: number,
	Description: string,
}

WeaponConfig.GUNSMITH_MOD_ORDER = {
	"Suppressor",
	"ExtendedMag",
	"HeavyBarrel",
} :: { GunsmithModId }

WeaponConfig.GUNSMITH_MODS = {
	Suppressor = {
		Id = "Suppressor",
		DisplayName = "Tactical Suppressor",
		ShortLabel = "SUPPRESSOR",
		Price = 1600,
		Description = "Silences gunfire and prevents nearby rival squad alerts when eliminating targets.",
	},
	ExtendedMag = {
		Id = "ExtendedMag",
		DisplayName = "Extended Magazine",
		ShortLabel = "EXT. MAG (+50%)",
		Price = 1900,
		Description = "Increases loaded magazine or shell tube capacity by +50%.",
	},
	HeavyBarrel = {
		Id = "HeavyBarrel",
		DisplayName = "Heavy Match Barrel",
		ShortLabel = "HEAVY BARREL (+22% DMG)",
		Price = 2250,
		Description = "+22% bullet damage, +18% effective range, and -25% weapon recoil.",
	},
} :: { [string]: GunsmithModSpec }

export type MasterySkinId = "Standard" | "Damascus" | "Crimson" | "Gold"

export type MasteryTierSpec = {
	Id: MasterySkinId,
	DisplayName: string,
	ShortLabel: string,
	KillsRequired: number,
	ReloadMult: number,
	DamageMult: number,
	SwatchColor: Color3,
	BonusLabel: string,
}

WeaponConfig.MASTERY_ORDER = {
	"Damascus",
	"Crimson",
	"Gold",
} :: { MasterySkinId }

WeaponConfig.MASTERY_TIERS = {
	Standard = {
		Id = "Standard",
		DisplayName = "Factory Matte",
		ShortLabel = "STD",
		KillsRequired = 0,
		ReloadMult = 1.00,
		DamageMult = 1.00,
		SwatchColor = Color3.fromRGB(72, 78, 88),
		BonusLabel = "Standard Handling",
	},
	Damascus = {
		Id = "Damascus",
		DisplayName = "Damascus Steel",
		ShortLabel = "DAMASCUS",
		KillsRequired = 3,
		ReloadMult = 0.92,
		DamageMult = 1.00,
		SwatchColor = Color3.fromRGB(132, 148, 168),
		BonusLabel = "-8% Reload & Handling",
	},
	Crimson = {
		Id = "Crimson",
		DisplayName = "Crimson Lacquer",
		ShortLabel = "CRIMSON",
		KillsRequired = 8,
		ReloadMult = 0.86,
		DamageMult = 1.06,
		SwatchColor = Color3.fromRGB(158, 30, 42),
		BonusLabel = "-14% Reload, +6% DMG",
	},
	Gold = {
		Id = "Gold",
		DisplayName = "24K Gold Engraved",
		ShortLabel = "24K GOLD",
		KillsRequired = 15,
		ReloadMult = 0.80,
		DamageMult = 1.12,
		SwatchColor = Color3.fromRGB(218, 174, 62),
		BonusLabel = "-20% Reload, +12% DMG",
	},
} :: { [string]: MasteryTierSpec }

-- ===== Fire-rate (single source of truth for CLIENT + SERVER) =====
-- Minimum seconds between shots = weapon.Cooldown * mastery multiplier.
-- Per-weapon overrides (optional fields on the weapon spec):
--   FireIntervalMult  : scales the weapon's cooldown (e.g. 0.9 = 10% faster)
--   FireTolerance     : fraction of the interval the SERVER enforces (jitter allowance)
WeaponConfig.DEFAULT_FIRE_TOLERANCE = 0.80 -- server accepts a shot if (now-last) >= interval * tolerance
WeaponConfig.MIN_FIRE_MULT = 0.80 -- fastest mastery multiplier (matches Gold tier)

function WeaponConfig.GetFireInterval(weaponId: string, masteryMult: number?): number
	local spec: any = WeaponConfig.WEAPONS[weaponId]
	local base = if spec and typeof(spec.Cooldown) == "number" then spec.Cooldown else 0.35
	local perWeapon = if spec and typeof(spec.FireIntervalMult) == "number" then spec.FireIntervalMult else 1.0
	local mastery = math.clamp(masteryMult or 1.0, WeaponConfig.MIN_FIRE_MULT, 1.0)
	return math.max(0.05, base * perWeapon * mastery)
end

function WeaponConfig.GetServerFireGate(weaponId: string, masteryMult: number?): number
	local spec: any = WeaponConfig.WEAPONS[weaponId]
	local tol = if spec and typeof(spec.FireTolerance) == "number" then spec.FireTolerance else WeaponConfig.DEFAULT_FIRE_TOLERANCE
	return WeaponConfig.GetFireInterval(weaponId, masteryMult) * math.clamp(tol, 0.5, 1.0)
end

function WeaponConfig.GetHighestUnlockedMastery(kills: number): MasterySkinId
	if kills >= 15 then
		return "Gold"
	elseif kills >= 8 then
		return "Crimson"
	elseif kills >= 3 then
		return "Damascus"
	end
	return "Standard"
end

function WeaponConfig.GetCompatibleWeaponsForAmmo(ammoId: AmmoTypeId): { string }
	local names: { string } = {}
	for _, wid in ipairs(WeaponConfig.WEAPON_ORDER) do
		local w = WeaponConfig.WEAPONS[wid]
		if w and w.AmmoType == ammoId then
			table.insert(names, w.DisplayName)
		end
	end
	return names
end

-- Regular City Market vs Underground Black Market classification (single source of truth!)
local REGULAR_MARKET_WEAPONS: { [string]: boolean } = {
	MafiaKnife = true,
	StreetPistol = true,
	PepperShotgun = true,
	SilencedDeagle = true,
	TacticalSMG = true,
}

for wid, spec in pairs(WeaponConfig.WEAPONS) do
	if spec.MarketTier == nil then
		spec.MarketTier = if REGULAR_MARKET_WEAPONS[wid] then "Market" else "BlackMarket"
	end
end

function WeaponConfig.GetMarketTier(weaponId: string): MarketTier
	local w = WeaponConfig.WEAPONS[weaponId]
	if w and w.MarketTier then
		return w.MarketTier
	end
	return if REGULAR_MARKET_WEAPONS[weaponId] then "Market" else "BlackMarket"
end

-- Single source of truth for City Market vs Underground Black Market Gadget Gold Pricing (2.7x-4x Contraband Markup!)
WeaponConfig.GADGET_PRICES = {
	SmokeGrenade = 900, -- City Market everyday tactical cover
	Flashbang = 2400, -- Black Market contraband (~2.7x Smoke Grenade)
	C4Charge = 3600, -- Black Market contraband (4.0x Smoke Grenade — breaches vaults for cash!)
	ShadowDash = 12500, -- Black Market contraband permanent shinobi blink
}

-- Don Vinnie's Rotating Underground Smuggler Quips & 5-Minute Flash Contraband Drop Pool (CCU retention + Food-Mafia humor!)
WeaponConfig.SMUGGLER_DROP_INTERVAL_SEC = 300 -- Fresh Smuggler Drop every 5 minutes!
WeaponConfig.SMUGGLER_DAY_DISCOUNT_PCT = 35 -- 35% OFF Gold during daytime
WeaponConfig.SMUGGLER_NIGHT_DISCOUNT_PCT = 45 -- 45% OFF Gold during Night Market!

WeaponConfig.SMUGGLER_QUIPS = {
	"\"Fell off a noodle truck, boss. Don't ask why it smells like spicy ramen.\"",
	"\"2x-4x contraband markup? Hey, bribing the Health Inspector ain't cheap!\"",
	"\"City Market sells training wheels. Down here we sell 'instant rival retirement'.\"",
	"\"No receipts, no refunds, no Yelp reviews. Just top-shelf Syndicate heat.\"",
	"\"Grab the 5-min Smuggler Drop before I sell it to the Rival Samurai, chef!\"",
	"\"Midnight tip: everything underground drops to 45% OFF when the streetlamps click on!\"",
}

export type SmugglerDealEntry = {
	Category: "Weapon" | "GuardClass" | "GuardGear" | "ShadowDash",
	ItemId: string,
}

WeaponConfig.SMUGGLER_DEAL_POOL = {
	{ Category = "Weapon", ItemId = "AutoCombatShotgun" },
	{ Category = "GuardClass", ItemId = "NinjaGuard" },
	{ Category = "GuardGear", ItemId = "GuardJuggernautArmor" },
	{ Category = "Weapon", ItemId = "SamuraiKatana" },
	{ Category = "ShadowDash", ItemId = "ShadowDash" },
	{ Category = "Weapon", ItemId = "SyndicateCarbine" },
	{ Category = "GuardClass", ItemId = "EliteGuard" },
	{ Category = "GuardGear", ItemId = "GuardSyndicateSuit" },
	{ Category = "Weapon", ItemId = "ShadowSniper" },
	{ Category = "GuardGear", ItemId = "GuardPrecisionSniper" },
	{ Category = "Weapon", ItemId = "SyndicateTommyDrum" },
	{ Category = "GuardClass", ItemId = "BossBodyguard" },
	{ Category = "Weapon", ItemId = "PhantomAssassinRifle" },
} :: { SmugglerDealEntry }

return WeaponConfig
