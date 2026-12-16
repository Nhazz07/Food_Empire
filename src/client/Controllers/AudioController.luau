--!strict

local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("WeaponConfig")
)

local AudioController = {}

local PING_URL = "rbxasset://sounds/electronicpingshort.wav"
local CLICK_URL = "rbxasset://sounds/button.wav"
local SWING_URL = "rbxasset://sounds/action_jump.mp3"
local HIT_URL = "rbxasset://sounds/hit.wav"
local SNAP_URL = "rbxasset://sounds/snap.wav"
local EXPLOSION_URL = "rbxasset://sounds/impact_explosion_03.mp3"

-- Upgraded Verified Creator Store Combat Arena Firearms Audio (distinct punch per weapon class!)
local PISTOL_SFX_URL = "rbxassetid://17599184153"       -- P226 9mm Outdoor crisp handgun report
local DEAGLE_SFX_URL = "rbxassetid://132076521503918"   -- Heavy Desert Eagle / Emperor Pistol punch
local SUPPRESSED_SFX_URL = "rbxassetid://116410975224593" -- BO6 Tactical Suppressed thwip
local RIFLE_SFX_URL = "rbxassetid://136984740307266"    -- MW BAS-B crisp modern 5.56 AR crack
local DRAGON_AR_SFX_URL = "rbxassetid://80084982787807" -- Aggressive custom AR urban echo roar
local SMG_SFX_URL = "rbxassetid://3096150128"           -- Crisp CS:GO UMP45 punchy SMG burst
local SHOTGUN_SFX_URL = "rbxassetid://122726576944172"  -- BO6 Marine SP thunderous tactical shotgun
local SNIPER_SFX_URL = "rbxassetid://5682471970"        -- High-caliber sniper rifle thunder

-- Verified 3-Stage Tactical Reload, Equip & Armor Audio Suite!
local PUNCH_SFX_URL = HIT_URL
local RELOAD_MAG_URL = "rbxassetid://117963160131194"
local MAG_OUT_RIFLE_URL = "rbxassetid://76567571821567"   -- M4 Mag Out
local MAG_OUT_SMG_URL = "rbxassetid://135839844556152"    -- MP5/Pistol Mag Out
local MAG_IN_URL = "rbxassetid://119135275284846"         -- Tactile metallic Mag In lock
local SLIDE_RELEASE_URL = "rbxassetid://76227060766066"   -- Crisp Pistol Slide Release
local BOLT_RACK_AR_URL = "rbxassetid://103965660605477"   -- Metallic AR/AK Bolt Rack
local BOLT_SLAP_SMG_URL = "rbxassetid://122355649549749"  -- Iconic MP5 Bolt Slap
local RIFLE_EQUIP_URL = "rbxassetid://88464328082868"     -- Tactical Rifle Equip Draw
local SHOTGUN_EQUIP_URL = "rbxassetid://127439513566800"  -- Benelli Shotgun Draw
local ARMOR_EQUIP_URL = "rbxassetid://73469074692385"     -- BMBS Kevlar Armor Equip
local AMMO_RESTOCK_URL = "rbxassetid://98287826880087"    -- Tactical Ammo / Gear Pickup
local ARMOR_CLANK_URL = "rbxassetid://9113157481"         -- ProSoundEffects: Ceramic/Metal Armor Clank
local ARMOR_CRACK_URL = "rbxassetid://86693923170549"     -- Kevlar Plate Impact Crack
local ARMOR_SHATTER_URL = "rbxassetid://9114617899"       -- ProSoundEffects: Armor Plate Shatter
local ARMOR_BREAK_METAL_URL = "rbxassetid://113899322216292" -- Metallic Armor Destruction
local SHOTGUN_SHELL_URL = "rbxassetid://113268851418553"
local SHOTGUN_PUMP_URL = "rbxassetid://139827026287805"
local DRY_FIRE_EMPTY_URL = "rbxassetid://119913880585422"  -- Crisp metallic firing-pin dry-fire click
local NO_AMMO_RELOAD_URL = "rbxassetid://109546490845433"  -- Hollow metallic empty-chamber clack

-- Official ProSoundEffects + Verified Combat Hit Screams, Pain Grunts & Civilian Panic Screams
local PLAYER_HURT_A_URL = "rbxassetid://9120417632"      -- ProSoundEffects: Fight Vocals / Getting Hit Grunt
local PLAYER_HURT_B_URL = "rbxassetid://118159008749338" -- Damage Grunt 2
local ENEMY_HIT_A_URL = "rbxassetid://9125653559"        -- ProSoundEffects: Male Scream / Short Yell / Death Cry
local ENEMY_HIT_B_URL = "rbxassetid://121052703957549"   -- Combat Hurt Vocal 2
local CIVILIAN_PANIC_A_URL = "rbxassetid://9114399475"   -- ProSoundEffects: Short Screams & Panic Yells
local CIVILIAN_PANIC_B_URL = "rbxassetid://103266285456711" -- Scared Civilian Scream 1

-- Verified Official ProSoundEffects, APMOfficial & Creator Store Cinematic Surprise Audio Suite
local CINEMATIC_BOOM_URL = "rbxassetid://9125484367"       -- ProSoundEffects: Deep Hits Big Reverberant Booms 2
local SUB_DROP_URL = "rbxassetid://1837830050"             -- APMOfficial: BOOM-Sub Boom 01
local VAULT_RUMBLE_URL = "rbxassetid://9125484526"         -- ProSoundEffects: Deep Hits Big Reverberant Booms 1
local KATANA_DRAW_URL = "rbxassetid://79499154333475"      -- Crisp Steel Katana Unsheathe
local KATANA_SLASH_WIND_URL = "rbxassetid://130317074796316" -- Katana Slash Wind 7
local PETAL_WHOOSH_URL = "rbxassetid://81471688425359"     -- Long Petal Woosh SFX
local NINJA_WHOOSH_URL = "rbxassetid://80454497832356"     -- Fast Kunai / Smoke Whoosh
local LEGENDARY_CHIME_URL = "rbxassetid://73774648241042"  -- RatingExcellent Jackpot Chime
local MYSTERY_STING_URL = "rbxassetid://9042321434"        -- APMOfficial: Dramatic Reveal Sting

-- Verified Approved Combat Arena Knife, Samurai Katana, Hitmarker & Movement Audio Suite!
local MURASAMA_DRAW_URL = "rbxassetid://90615095006322"    -- Crisp Samurai Katana Unsheathe Shing!
local SWORD_FAST_SWING_URL = "rbxassetid://87270439466820" -- Razor-Fast Combat Arena Blade Swing
local SWORD_IMPACT_URL = "rbxassetid://108257794693139"    -- Visceral Blade / Katana Impact
local METAL_BLADE_URL = "rbxassetid://101250227095999"     -- Ringing Steel Katana Clash
local KNIFE_SHEATH_URL = "rbxassetid://9116197251"         -- ProSoundEffects: Knife Out of Sheath / Slice
local KNIFE_WHOOSH_URL = "rbxassetid://9113158923"         -- ProSoundEffects: Crisp Airy Blade Whoosh
local KNIFE_RIP_URL = "rbxassetid://9113832225"            -- ProSoundEffects: Sharp Stab / Slice Rip
local KILL_DING_URL = "rbxassetid://8462659577"            -- Combat Arena Crisp Kill Confirmation Ding
local SLIDE_GRAVEL_URL = "rbxassetid://136296905927842"    -- Gritty Asphalt/Gravel Knee-Slide Skid

type PoolSpec = {
	SoundId: string,
	PoolSize: number,
	BaseVolume: number,
	BaseSpeed: number,
	StartOffset: number,
	PitchJitter: number,
	Distort: number?,
	LowGain: number?,
	MidGain: number?,
	HighGain: number?,
}

type PoolEntry = {
	Sounds: { Sound },
	Cursor: number,
	BaseVolume: number,
	BaseSpeed: number,
	StartOffset: number,
	PitchJitter: number,
}

local POOL_SPECS: { [string]: PoolSpec } = {
	PistolShot = {
		SoundId = PISTOL_SFX_URL,
		PoolSize = 6,
		BaseVolume = 0.88,
		BaseSpeed = 1.03,
		StartOffset = 0.01,
		PitchJitter = 0.035,
		LowGain = 3.5,
		MidGain = 1.8,
	},
	DeagleShot = {
		SoundId = DEAGLE_SFX_URL,
		PoolSize = 6,
		BaseVolume = 0.94,
		BaseSpeed = 1.00,
		StartOffset = 0.01,
		PitchJitter = 0.03,
		LowGain = 5.0,
		MidGain = 1.5,
	},
	SuppressedShot = {
		SoundId = SUPPRESSED_SFX_URL,
		PoolSize = 6,
		BaseVolume = 0.78,
		BaseSpeed = 1.06,
		StartOffset = 0.01,
		PitchJitter = 0.035,
		LowGain = 2.0,
		HighGain = -2.0,
	},
	RifleShot = {
		SoundId = RIFLE_SFX_URL,
		PoolSize = 8,
		BaseVolume = 0.90,
		BaseSpeed = 1.02,
		StartOffset = 0.01,
		PitchJitter = 0.035,
		LowGain = 4.2,
		MidGain = 1.6,
		HighGain = 1.2,
	},
	DragonARShot = {
		SoundId = DRAGON_AR_SFX_URL,
		PoolSize = 8,
		BaseVolume = 0.90,
		BaseSpeed = 1.00,
		StartOffset = 0.01,
		PitchJitter = 0.035,
		LowGain = 4.5,
		MidGain = 1.5,
		HighGain = 1.4,
	},
	SMGShot = {
		SoundId = SMG_SFX_URL,
		PoolSize = 8,
		BaseVolume = 0.82,
		BaseSpeed = 1.06,
		StartOffset = 0.01,
		PitchJitter = 0.04,
		LowGain = 3.0,
		MidGain = 1.5,
	},
	ShotgunBlast = {
		SoundId = SHOTGUN_SFX_URL,
		PoolSize = 4,
		BaseVolume = 0.96,
		BaseSpeed = 0.98,
		StartOffset = 0.01,
		PitchJitter = 0.025,
		LowGain = 6.0,
		MidGain = 1.8,
	},
	ShotgunBoomTail = {
		SoundId = EXPLOSION_URL,
		PoolSize = 4,
		BaseVolume = 0.28,
		BaseSpeed = 1.68,
		StartOffset = 0.02,
		PitchJitter = 0.03,
	},
	SniperShot = {
		SoundId = SNIPER_SFX_URL,
		PoolSize = 4,
		BaseVolume = 0.96,
		BaseSpeed = 0.96,
		StartOffset = 0.01,
		PitchJitter = 0.02,
		LowGain = 5.0,
		HighGain = 1.5,
	},
	ReloadMag = {
		SoundId = RELOAD_MAG_URL,
		PoolSize = 2,
		BaseVolume = 0.86,
		BaseSpeed = 1.0,
		StartOffset = 0,
		PitchJitter = 0.02,
	},
	ShotgunShell = {
		SoundId = SHOTGUN_SHELL_URL,
		PoolSize = 3,
		BaseVolume = 0.88,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.04,
	},
	ShotgunPump = {
		SoundId = SHOTGUN_PUMP_URL,
		PoolSize = 2,
		BaseVolume = 0.85,
		BaseSpeed = 1.05,
		StartOffset = 0.08,
		PitchJitter = 0.02,
	},
	BodyDrop = {
		SoundId = PUNCH_SFX_URL,
		PoolSize = 4,
		BaseVolume = 0.68,
		BaseSpeed = 0.44,
		StartOffset = 0.02,
		PitchJitter = 0.06,
	},
	BodyDropTail = {
		SoundId = HIT_URL,
		PoolSize = 4,
		BaseVolume = 0.36,
		BaseSpeed = 0.50,
		StartOffset = 0,
		PitchJitter = 0.06,
	},
	DryFireClick = {
		SoundId = DRY_FIRE_EMPTY_URL,
		PoolSize = 3,
		BaseVolume = 0.92,
		BaseSpeed = 1.02,
		StartOffset = 0,
		PitchJitter = 0.04,
		MidGain = 1.5,
		HighGain = 2.5,
	},
	DryFireSnap = {
		SoundId = SNAP_URL,
		PoolSize = 2,
		BaseVolume = 0.42,
		BaseSpeed = 1.55,
		StartOffset = 0,
		PitchJitter = 0.04,
		HighGain = 2.0,
	},
	NoAmmoReload = {
		SoundId = NO_AMMO_RELOAD_URL,
		PoolSize = 3,
		BaseVolume = 0.96,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.03,
		MidGain = 2.0,
		HighGain = 2.5,
	},
	MeleeSwing = {
		SoundId = SWING_URL,
		PoolSize = 3,
		BaseVolume = 0.44,
		BaseSpeed = 1.55,
		StartOffset = 0,
		PitchJitter = 0.04,
	},
	MeleeSnap = {
		SoundId = SNAP_URL,
		PoolSize = 3,
		BaseVolume = 0.26,
		BaseSpeed = 1.30,
		StartOffset = 0,
		PitchJitter = 0.04,
	},
	MeleePunch = {
		SoundId = PUNCH_SFX_URL,
		PoolSize = 4,
		BaseVolume = 0.74,
		BaseSpeed = 1.05,
		StartOffset = 0,
		PitchJitter = 0.04,
	},
	MeleeHitTail = {
		SoundId = HIT_URL,
		PoolSize = 4,
		BaseVolume = 0.42,
		BaseSpeed = 1.15,
		StartOffset = 0,
		PitchJitter = 0.04,
		Distort = 0.2,
	},
	-- Combat Hit Screams, Pain Grunts & Civilian Panic Screams
	PlayerHurtA = {
		SoundId = PLAYER_HURT_A_URL,
		PoolSize = 3,
		BaseVolume = 0.90,
		BaseSpeed = 1.00,
		StartOffset = 0,
		PitchJitter = 0.06,
	},
	PlayerHurtB = {
		SoundId = PLAYER_HURT_B_URL,
		PoolSize = 3,
		BaseVolume = 0.88,
		BaseSpeed = 1.00,
		StartOffset = 0,
		PitchJitter = 0.06,
	},
	EnemyHitA = {
		SoundId = ENEMY_HIT_A_URL,
		PoolSize = 4,
		BaseVolume = 0.82,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.08,
	},
	EnemyHitB = {
		SoundId = ENEMY_HIT_B_URL,
		PoolSize = 4,
		BaseVolume = 0.86,
		BaseSpeed = 1.00,
		StartOffset = 0,
		PitchJitter = 0.08,
	},
	EnemyDeathScream = {
		SoundId = ENEMY_HIT_A_URL,
		PoolSize = 4,
		BaseVolume = 0.96,
		BaseSpeed = 0.88,
		StartOffset = 0,
		PitchJitter = 0.06,
		LowGain = 2.0,
	},
	CivilianPanicA = {
		SoundId = CIVILIAN_PANIC_A_URL,
		PoolSize = 3,
		BaseVolume = 0.72,
		BaseSpeed = 1.02,
		StartOffset = 0,
		PitchJitter = 0.07,
	},
	CivilianPanicB = {
		SoundId = CIVILIAN_PANIC_B_URL,
		PoolSize = 3,
		BaseVolume = 0.68,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.07,
	},
	-- Surprise Cinematic Reveal & Unit Welcome Audio Suite
	CinematicBoom = {
		SoundId = CINEMATIC_BOOM_URL,
		PoolSize = 2,
		BaseVolume = 1.0,
		BaseSpeed = 1.0,
		StartOffset = 0,
		PitchJitter = 0.02,
		LowGain = 6.0,
		MidGain = 1.5,
	},
	SubDrop = {
		SoundId = SUB_DROP_URL,
		PoolSize = 2,
		BaseVolume = 1.0,
		BaseSpeed = 0.96,
		StartOffset = 0,
		PitchJitter = 0.02,
		LowGain = 6.5,
	},
	VaultRumble = {
		SoundId = VAULT_RUMBLE_URL,
		PoolSize = 2,
		BaseVolume = 0.85,
		BaseSpeed = 0.82,
		StartOffset = 0,
		PitchJitter = 0.02,
		LowGain = 5.0,
	},
	KatanaDraw = {
		SoundId = KATANA_DRAW_URL,
		PoolSize = 2,
		BaseVolume = 0.92,
		BaseSpeed = 1.02,
		StartOffset = 0,
		PitchJitter = 0.03,
		HighGain = 3.0,
	},
	KatanaSlashWind = {
		SoundId = KATANA_SLASH_WIND_URL,
		PoolSize = 3,
		BaseVolume = 0.90,
		BaseSpeed = 1.05,
		StartOffset = 0,
		PitchJitter = 0.04,
		HighGain = 2.0,
	},
	PetalWhoosh = {
		SoundId = PETAL_WHOOSH_URL,
		PoolSize = 2,
		BaseVolume = 0.86,
		BaseSpeed = 1.0,
		StartOffset = 0,
		PitchJitter = 0.03,
	},
	NinjaWhoosh = {
		SoundId = NINJA_WHOOSH_URL,
		PoolSize = 4,
		BaseVolume = 0.84,
		BaseSpeed = 1.18,
		StartOffset = 0,
		PitchJitter = 0.06,
	},
	LegendaryChime = {
		SoundId = LEGENDARY_CHIME_URL,
		PoolSize = 2,
		BaseVolume = 0.95,
		BaseSpeed = 1.0,
		StartOffset = 0,
		PitchJitter = 0.01,
		HighGain = 2.5,
	},
	MysterySting = {
		SoundId = MYSTERY_STING_URL,
		PoolSize = 2,
		BaseVolume = 0.82,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.02,
	},
	-- Combat Arena Knife, Samurai Katana, Kill Ding & Tactical Slide Audio Pools
	MurasamaDraw = {
		SoundId = MURASAMA_DRAW_URL,
		PoolSize = 2,
		BaseVolume = 0.78,
		BaseSpeed = 1.06,
		StartOffset = 0,
		PitchJitter = 0.03,
		HighGain = 3.0,
	},
	SwordFastSwing = {
		SoundId = SWORD_FAST_SWING_URL,
		PoolSize = 4,
		BaseVolume = 0.80,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.06,
		HighGain = 2.0,
	},
	SwordImpact = {
		SoundId = SWORD_IMPACT_URL,
		PoolSize = 4,
		BaseVolume = 0.84,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.05,
		LowGain = 2.5,
		HighGain = 2.0,
	},
	MetalBlade = {
		SoundId = METAL_BLADE_URL,
		PoolSize = 3,
		BaseVolume = 0.64,
		BaseSpeed = 1.12,
		StartOffset = 0,
		PitchJitter = 0.05,
		HighGain = 3.5,
	},
	KnifeSheath = {
		SoundId = KNIFE_SHEATH_URL,
		PoolSize = 3,
		BaseVolume = 0.74,
		BaseSpeed = 1.18,
		StartOffset = 0,
		PitchJitter = 0.04,
		HighGain = 2.5,
	},
	KnifeWhoosh = {
		SoundId = KNIFE_WHOOSH_URL,
		PoolSize = 4,
		BaseVolume = 0.78,
		BaseSpeed = 1.14,
		StartOffset = 0,
		PitchJitter = 0.07,
		HighGain = 1.5,
	},
	KnifeRip = {
		SoundId = KNIFE_RIP_URL,
		PoolSize = 4,
		BaseVolume = 0.84,
		BaseSpeed = 1.06,
		StartOffset = 0,
		PitchJitter = 0.05,
		MidGain = 2.0,
	},
	KillDing = {
		SoundId = KILL_DING_URL,
		PoolSize = 3,
		BaseVolume = 0.70,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.02,
		HighGain = 2.5,
	},
	SlideGravel = {
		SoundId = SLIDE_GRAVEL_URL,
		PoolSize = 3,
		BaseVolume = 0.56,
		BaseSpeed = 1.12,
		StartOffset = 0.04,
		PitchJitter = 0.06,
		LowGain = 1.5,
		HighGain = 1.0,
	},
	-- Natural Athletic Dash Layers (warm low-mid cloth/air rush + subtle grounded sneaker push-off!)
	DashAirWhoosh = {
		SoundId = KNIFE_WHOOSH_URL,
		PoolSize = 4,
		BaseVolume = 0.56,
		BaseSpeed = 0.74,
		StartOffset = 0.01,
		PitchJitter = 0.06,
		LowGain = 4.0,
		MidGain = 1.2,
		HighGain = -6.0,
	},
	DashAirTail = {
		SoundId = NINJA_WHOOSH_URL,
		PoolSize = 4,
		BaseVolume = 0.24,
		BaseSpeed = 0.78,
		StartOffset = 0.02,
		PitchJitter = 0.06,
		LowGain = 3.2,
		MidGain = 0.5,
		HighGain = -8.0,
	},
	DashFootPush = {
		SoundId = SLIDE_GRAVEL_URL,
		PoolSize = 3,
		BaseVolume = 0.24,
		BaseSpeed = 1.55,
		StartOffset = 0.05,
		PitchJitter = 0.08,
		LowGain = 2.0,
		HighGain = -4.5,
	},
	-- 3-Stage Tactical Reload, Equip & Kevlar Armor Foley Pools
	MagOutRifle = {
		SoundId = MAG_OUT_RIFLE_URL,
		PoolSize = 2,
		BaseVolume = 0.88,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.03,
		HighGain = 2.0,
	},
	MagOutSMG = {
		SoundId = MAG_OUT_SMG_URL,
		PoolSize = 2,
		BaseVolume = 0.88,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.03,
		HighGain = 2.0,
	},
	MagIn = {
		SoundId = MAG_IN_URL,
		PoolSize = 3,
		BaseVolume = 0.92,
		BaseSpeed = 1.05,
		StartOffset = 0,
		PitchJitter = 0.03,
		MidGain = 2.0,
		HighGain = 2.5,
	},
	SlideRelease = {
		SoundId = SLIDE_RELEASE_URL,
		PoolSize = 3,
		BaseVolume = 0.90,
		BaseSpeed = 1.02,
		StartOffset = 0,
		PitchJitter = 0.03,
		HighGain = 2.5,
	},
	BoltRackAR = {
		SoundId = BOLT_RACK_AR_URL,
		PoolSize = 3,
		BaseVolume = 0.92,
		BaseSpeed = 1.00,
		StartOffset = 0,
		PitchJitter = 0.03,
		MidGain = 1.5,
		HighGain = 2.5,
	},
	BoltSlapSMG = {
		SoundId = BOLT_SLAP_SMG_URL,
		PoolSize = 3,
		BaseVolume = 0.90,
		BaseSpeed = 1.02,
		StartOffset = 0,
		PitchJitter = 0.03,
		HighGain = 2.0,
	},
	RifleEquip = {
		SoundId = RIFLE_EQUIP_URL,
		PoolSize = 2,
		BaseVolume = 0.72,
		BaseSpeed = 1.12,
		StartOffset = 0,
		PitchJitter = 0.03,
	},
	ShotgunEquip = {
		SoundId = SHOTGUN_EQUIP_URL,
		PoolSize = 2,
		BaseVolume = 0.78,
		BaseSpeed = 1.08,
		StartOffset = 0,
		PitchJitter = 0.03,
	},
	ArmorEquip = {
		SoundId = ARMOR_EQUIP_URL,
		PoolSize = 2,
		BaseVolume = 0.92,
		BaseSpeed = 1.02,
		StartOffset = 0,
		PitchJitter = 0.02,
		LowGain = 2.0,
		HighGain = 1.5,
	},
	AmmoRestock = {
		SoundId = AMMO_RESTOCK_URL,
		PoolSize = 2,
		BaseVolume = 0.88,
		BaseSpeed = 1.04,
		StartOffset = 0,
		PitchJitter = 0.03,
		HighGain = 2.0,
	},
	ArmorClank = {
		SoundId = ARMOR_CLANK_URL,
		PoolSize = 3,
		BaseVolume = 0.48,
		BaseSpeed = 1.24,
		StartOffset = 0.02,
		PitchJitter = 0.06,
		MidGain = 2.0,
	},
	ArmorCrack = {
		SoundId = ARMOR_CRACK_URL,
		PoolSize = 4,
		BaseVolume = 0.86,
		BaseSpeed = 1.08,
		StartOffset = 0,
		PitchJitter = 0.06,
		HighGain = 2.5,
	},
	ArmorShatter = {
		SoundId = ARMOR_SHATTER_URL,
		PoolSize = 3,
		BaseVolume = 0.96,
		BaseSpeed = 1.12,
		StartOffset = 0,
		PitchJitter = 0.04,
		MidGain = 2.0,
		HighGain = 3.0,
	},
	ArmorBreakMetal = {
		SoundId = ARMOR_BREAK_METAL_URL,
		PoolSize = 2,
		BaseVolume = 0.76,
		BaseSpeed = 1.10,
		StartOffset = 0,
		PitchJitter = 0.04,
		LowGain = 2.5,
	},
}

local audioPoolFolder: Folder? = nil
local pools: { [string]: PoolEntry } = {}
local isPreloaded = false

-- Smart throttle timestamps so combat vocal screams stay realistic and never spam/clip
local lastPlayerHurtAt = 0
local lastEnemyHitAt = 0
local lastEnemyDeathAt = 0
local lastCivilianPanicAt = 0
local playerHurtFlip = false
local enemyHitFlip = false
local civilianPanicFlip = false

-- Shared Client Combat Threat Bus (alerts Central & Urban Civilian NPCs to panic and flee!)
type CombatThreatListener = (worldPos: Vector3, threatKind: string) -> ()
local threatListeners: { CombatThreatListener } = {}

function AudioController.OnCombatThreat(cb: CombatThreatListener): ()
	table.insert(threatListeners, cb)
end

function AudioController.NotifyCombatThreat(worldPos: Vector3, threatKind: string): ()
	for _, cb in ipairs(threatListeners) do
		cb(worldPos, threatKind)
	end
end

local function ensurePoolInitialized(): ()
	if audioPoolFolder and audioPoolFolder.Parent then
		return
	end

	local existing = SoundService:FindFirstChild("FoodEmpireAudioPool")
	if existing and existing:IsA("Folder") then
		existing:Destroy()
	end

	local folder = Instance.new("Folder")
	folder.Name = "FoodEmpireAudioPool"
	folder.Parent = SoundService
	audioPoolFolder = folder

	local preloadList: { Instance } = {}
	table.clear(pools)

	for key, spec in pairs(POOL_SPECS) do
		local sounds: { Sound } = {}
		for i = 1, spec.PoolSize do
			local s = Instance.new("Sound")
			s.Name = key .. "_" .. tostring(i)
			s.SoundId = spec.SoundId
			s.Volume = spec.BaseVolume
			s.PlaybackSpeed = spec.BaseSpeed
			if spec.Distort and spec.Distort > 0 then
				local d = Instance.new("DistortionSoundEffect")
				d.Level = spec.Distort
				d.Parent = s
			end
			if spec.LowGain ~= nil or spec.MidGain ~= nil or spec.HighGain ~= nil then
				local eq = Instance.new("EqualizerSoundEffect")
				eq.LowGain = spec.LowGain or 0
				eq.MidGain = spec.MidGain or 0
				eq.HighGain = spec.HighGain or 0
				eq.Parent = s
			end
			s.Parent = folder
			table.insert(sounds, s)
			if i == 1 then
				table.insert(preloadList, s)
			end
		end
		pools[key] = {
			Sounds = sounds,
			Cursor = 1,
			BaseVolume = spec.BaseVolume,
			BaseSpeed = spec.BaseSpeed,
			StartOffset = spec.StartOffset,
			PitchJitter = spec.PitchJitter,
		}
	end

	if not isPreloaded then
		isPreloaded = true
		task.spawn(function()
			pcall(function()
				ContentProvider:PreloadAsync(preloadList)
			end)
		end)
	end
end

local masterVolumeScale = 1.0

function AudioController.SetMasterVolume(scale: number): ()
	masterVolumeScale = math.clamp(scale, 0, 1.5)
end

function AudioController.GetMasterVolume(): number
	return masterVolumeScale
end

local function playPooled(key: string, volScale: number?, speedScale: number?): ()
	if masterVolumeScale <= 0.001 then
		return
	end
	ensurePoolInitialized()
	local entry = pools[key]
	if not entry or #entry.Sounds == 0 then
		return
	end
	local s = entry.Sounds[entry.Cursor]
	entry.Cursor = (entry.Cursor % #entry.Sounds) + 1

	local v = (volScale or 1) * masterVolumeScale
	local sp = speedScale or 1
	local jitter = if entry.PitchJitter > 0 then (1 + (math.random() * 2 - 1) * entry.PitchJitter) else 1

	if s.IsPlaying then
		s:Stop()
	end
	s.Volume = entry.BaseVolume * v
	s.PlaybackSpeed = entry.BaseSpeed * sp * jitter
	s.TimePosition = entry.StartOffset
	s:Play()
end

local function playTone(soundId: string, volume: number, speed: number, delaySec: number?, distort: number?): ()
	if masterVolumeScale <= 0.001 then
		return
	end
	local scaledVol = volume * masterVolumeScale
	local function fire()
		local s = Instance.new("Sound")
		s.SoundId = soundId
		s.Volume = scaledVol
		s.PlaybackSpeed = speed
		if distort and distort > 0 then
			local d = Instance.new("DistortionSoundEffect")
			d.Level = distort
			d.Parent = s
		end
		s.Parent = SoundService
		s:Play()
		s.Ended:Connect(function()
			s:Destroy()
		end)
		task.delay(2.5, function()
			if s.Parent then
				s:Destroy()
			end
		end)
	end

	if delaySec and delaySec > 0 then
		task.delay(delaySec, fire)
	else
		fire()
	end
end

function AudioController.Preload(): ()
	ensurePoolInitialized()
end

function AudioController.PlayClick(): ()
	playTone(CLICK_URL, 0.35, 1.18, 0)
end

function AudioController.PlayCook(): ()
	playTone(PING_URL, 0.32, 1.0, 0)
	playTone(PING_URL, 0.28, 1.25, 0.08)
end

function AudioController.PlayCoins(): ()
	playTone(PING_URL, 0.42, 1.35, 0)
	playTone(PING_URL, 0.45, 1.68, 0.09)
end

function AudioController.PlayFanfare(): ()
	playTone(PING_URL, 0.40, 1.00, 0.00)
	playTone(PING_URL, 0.42, 1.26, 0.09)
	playTone(PING_URL, 0.45, 1.50, 0.18)
	playTone(PING_URL, 0.50, 2.00, 0.28)
end

function AudioController.PlayError(): ()
	playTone(CLICK_URL, 0.38, 0.65, 0)
	playTone(CLICK_URL, 0.35, 0.55, 0.09)
end

-- Crisp Melee Fighting Swing & Punch Impact Sound Effects
function AudioController.PlayMeleeSwing(volScale: number?): ()
	local v = volScale or 1
	playPooled("MeleeSwing", v, 1)
	task.delay(0.02, function()
		playPooled("MeleeSnap", v, 1)
	end)
end

function AudioController.PlayMeleeHit(volScale: number?): ()
	local v = volScale or 1
	playPooled("MeleePunch", v, 1)
	playPooled("MeleeHitTail", v, 1)
end

-- Upgraded Zero-Latency Preloaded & Pooled Realistic Firearms Audio
function AudioController.PlayPistolShot(volScale: number?): ()
	playPooled("PistolShot", volScale or 1, 1)
end

function AudioController.PlaySuppressedShot(volScale: number?): ()
	playPooled("SuppressedShot", volScale or 1, 1)
end

function AudioController.PlayRifleShot(volScale: number?): ()
	playPooled("RifleShot", volScale or 1, 1)
end

function AudioController.PlayShotgunBlast(volScale: number?): ()
	local v = volScale or 1
	playPooled("ShotgunBlast", v, 1)
	playPooled("ShotgunBoomTail", v, 1)
end

function AudioController.PlaySMGShot(volScale: number?): ()
	playPooled("SMGShot", volScale or 1, 1)
end

function AudioController.PlaySniperShot(volScale: number?): ()
	local v = volScale or 1
	playPooled("SniperShot", v, 1)
	playPooled("ShotgunBoomTail", v * 0.72, 1.40)
end

function AudioController.PlayWeaponFire(weaponId: string, volScale: number?, isSuppressed: boolean?): ()
	local v = volScale or 1
	local spec = WeaponConfig.WEAPONS[weaponId]
	local suppressed = (isSuppressed == true) or (spec ~= nil and spec.AlwaysSuppressed == true)

	if suppressed then
		playPooled("SuppressedShot", v * 1.10, if weaponId == "PhantomAssassinRifle" then 0.90 else 1.04)
		return
	end

	if weaponId == "ShadowSniper" then
		AudioController.PlaySniperShot(v)
		return
	elseif weaponId == "SilencedDeagle" then
		AudioController.PlaySuppressedShot(v * 1.08)
		return
	elseif weaponId == "CrimsonDragonAR" then
		playPooled("DragonARShot", v, 1.00)
		return
	elseif weaponId == "SyndicateCarbine" then
		playPooled("RifleShot", v, 1.02)
		return
	elseif weaponId == "GoldenEmperorPistol" then
		playPooled("DeagleShot", v * 1.04, 1.00)
		return
	end

	local audioKey = if spec then spec.AudioKey else "PistolShot"
	if audioKey == "ShotgunBlast" then
		AudioController.PlayShotgunBlast(v)
	elseif audioKey == "SMGShot" then
		AudioController.PlaySMGShot(v)
	else
		AudioController.PlayPistolShot(v)
	end
end

-- Realistic Combat Hit Screams, Pain Grunts & Panicked Civilian Screams
function AudioController.PlayPlayerHurtScream(volScale: number?): ()
	local now = os.clock()
	if (now - lastPlayerHurtAt) < 0.55 then
		return
	end
	lastPlayerHurtAt = now
	playerHurtFlip = not playerHurtFlip
	playPooled(if playerHurtFlip then "PlayerHurtA" else "PlayerHurtB", volScale or 1, 1)
end

function AudioController.PlayEnemyHitScream(volScale: number?): ()
	local now = os.clock()
	if (now - lastEnemyHitAt) < 0.36 then
		return
	end
	lastEnemyHitAt = now
	enemyHitFlip = not enemyHitFlip
	playPooled(if enemyHitFlip then "EnemyHitA" else "EnemyHitB", volScale or 1, 1)
end

function AudioController.PlayEnemyDeathScream(volScale: number?): ()
	local now = os.clock()
	if (now - lastEnemyDeathAt) < 0.26 then
		return
	end
	lastEnemyDeathAt = now
	playPooled("EnemyDeathScream", volScale or 1, 1)
end

function AudioController.PlayCivilianPanicScream(volScale: number?): ()
	local now = os.clock()
	if (now - lastCivilianPanicAt) < 1.65 then
		return
	end
	lastCivilianPanicAt = now
	civilianPanicFlip = not civilianPanicFlip
	playPooled(if civilianPanicFlip then "CivilianPanicA" else "CivilianPanicB", volScale or 1, 1)
end

-- 3-Stage Synchronized Tactical Reload, Slide Release, Bolt Rack, Shell Insert & Dry-Fire SFX
local magReloadToken = 0

function AudioController.CancelMagReload(): ()
	magReloadToken += 1
end

function AudioController.PlayDryFire(): ()
	playPooled("DryFireClick", 1, 1)
	playPooled("DryFireSnap", 0.75, 1.05)
end

function AudioController.PlayNoAmmoReload(): ()
	-- Distinct tactile metallic empty-chamber double clack-click so out-of-ammo reload is unmistakable
	playPooled("NoAmmoReload", 1.0, 1.02)
	playPooled("DryFireClick", 0.85, 1.08)
	task.delay(0.11, function()
		playPooled("DryFireClick", 0.72, 0.88)
	end)
end

function AudioController.PlayMagReload(weaponId: string): ()
	magReloadToken += 1
	local token = magReloadToken
	local spec = WeaponConfig.WEAPONS[weaponId]
	local dur = if spec then spec.ReloadTime else 1.45
	local isCompact = (
		weaponId == "StreetPistol"
		or weaponId == "SilencedDeagle"
		or weaponId == "GoldenEmperorPistol"
		or weaponId == "TacticalSMG"
		or weaponId == "SyndicateTommyDrum"
	)

	-- Stage 1 (0.00s): Crisp Magazine Release / Mag Out!
	playPooled(if isCompact then "MagOutSMG" else "MagOutRifle", 1.0, 1.04)

	-- Stage 2 (~48%): Tactile Metallic Fresh Magazine Lock-In!
	task.delay(math.max(0.32, dur * 0.48), function()
		if magReloadToken ~= token then
			return
		end
		playPooled("MagIn", 1.0, if isCompact then 1.08 else 0.98)
	end)
end

function AudioController.PlayMagLatch(weaponId: string?): ()
	-- Stage 3 (Reload Finish): Weapon-Class Slide Release / HK Bolt Slap / AR Charging Rack!
	if weaponId == "StreetPistol" or weaponId == "SilencedDeagle" or weaponId == "GoldenEmperorPistol" then
		playPooled("SlideRelease", 1.0, 1.02)
	elseif weaponId == "TacticalSMG" or weaponId == "SyndicateTommyDrum" then
		playPooled("BoltSlapSMG", 1.0, 1.04)
	else
		playPooled("BoltRackAR", 1.0, 1.02)
	end
end

function AudioController.PlayShotgunShellInsert(): ()
	playPooled("ShotgunShell", 1, 1)
end

function AudioController.PlayShotgunPump(): ()
	playPooled("ShotgunPump", 1, 1)
end

function AudioController.PlayBodyDrop(volScale: number?): ()
	local v = volScale or 1
	playPooled("BodyDrop", v, 1)
	playPooled("BodyDropTail", v, 1)
end

-- Black Market Tier 2 Tactical Gadget SFX (Flashbang, C4 Breach Charge, Shadow Smoke Dash)
function AudioController.PlayFlashbangPop(volScale: number?): ()
	local v = volScale or 1
	playPooled("ShotgunBlast", v * 0.85, 1.55)
	playTone(PING_URL, 0.36 * v, 2.35, 0.04)
end

function AudioController.PlayC4Beep(volScale: number?): ()
	local v = volScale or 1
	playTone(PING_URL, 0.42 * v, 1.85, 0)
end

function AudioController.PlayC4Explosion(volScale: number?): ()
	local v = volScale or 1
	playPooled("ShotgunBoomTail", v * 1.45, 0.62)
	playPooled("ShotgunBlast", v * 1.15, 0.68)
end

function AudioController.PlayShadowDash(volScale: number?): ()
	local v = volScale or 1
	playPooled("MeleeSwing", v * 1.25, 0.78)
	playPooled("MeleeSnap", v * 0.9, 0.85)
end

-- =========================================================================
-- SURPRISE CINEMATIC AUDIO SUITE (Roulette Tick, Vault Drop, Ninja, Samurai, Bodyguard)
-- =========================================================================

-- Crisp pitch-escalating roulette peg click as the spin slows toward a jackpot!
function AudioController.PlaySpinTick(progress01: number): ()
	local p = math.clamp(progress01, 0, 1)
	local pitch = 0.92 + p * 0.62
	local vol = 0.30 + p * 0.22
	playTone(CLICK_URL, vol, pitch, 0)
	if p > 0.68 then
		playTone(SNAP_URL, 0.22 * p, 1.45 + p * 0.35, 0)
	end
end

-- Tense obsidian vault buildup right before doors blast apart
function AudioController.PlayVaultCharge(): ()
	playPooled("VaultRumble", 0.78, 0.76)
	playPooled("MysterySting", 0.72, 0.96)
	playTone(SNAP_URL, 0.42, 0.72, 0.14)
	playTone(SNAP_URL, 0.48, 0.88, 0.30)
	playTone(SNAP_URL, 0.56, 1.08, 0.44)
end

-- Jaw-dropping LEGENDARY surprise impact drop + reverberant gong + 24K golden chord arpeggio!
function AudioController.PlayLegendarySurpriseDrop(): ()
	playPooled("SubDrop", 1.15, 0.92)
	playPooled("CinematicBoom", 1.05, 0.98)
	task.delay(0.05, function()
		playPooled("LegendaryChime", 1.05, 1.0)
	end)
	-- Sparkling ascending syndicate brass/crystal chord
	playTone(PING_URL, 0.48, 1.00, 0.08)
	playTone(PING_URL, 0.50, 1.25, 0.17)
	playTone(PING_URL, 0.54, 1.50, 0.26)
	playTone(PING_URL, 0.58, 2.00, 0.36)
	playTone(PING_URL, 0.42, 2.50, 0.48)
end

-- Dramatic EPIC Black Market firearm reveal drop (Sub Drop + Heavy Rack + Chime)
function AudioController.PlayEpicRevealDrop(): ()
	playPooled("SubDrop", 1.0, 1.0)
	playPooled("CinematicBoom", 0.88, 1.06)
	task.delay(0.12, function()
		playPooled("ShotgunPump", 0.95, 0.96)
	end)
	task.delay(0.22, function()
		playPooled("LegendaryChime", 0.85, 1.06)
	end)
	playTone(PING_URL, 0.44, 1.18, 0.14)
	playTone(PING_URL, 0.48, 1.50, 0.25)
	playTone(PING_URL, 0.50, 1.88, 0.36)
end

-- Crisp RARE celebration chime
function AudioController.PlayRareRevealDrop(): ()
	playPooled("LegendaryChime", 0.82, 1.08)
	AudioController.PlayFanfare()
end

-- Surprise NINJA ASSASSIN Welcome SFX: whistling kunai barrage -> smoke sub drop -> razor katana X-slash!
function AudioController.PlayNinjaArrivalSFX(): ()
	playPooled("KatanaDraw", 0.95, 1.10)
	playPooled("NinjaWhoosh", 0.88, 1.32)
	task.delay(0.11, function()
		playPooled("NinjaWhoosh", 0.85, 1.18)
	end)
	task.delay(0.21, function()
		playPooled("NinjaWhoosh", 0.92, 1.04)
	end)
	task.delay(0.32, function()
		playPooled("SubDrop", 1.12, 0.94)
		playPooled("KatanaSlashWind", 1.05, 1.08)
	end)
	task.delay(0.46, function()
		playPooled("KatanaSlashWind", 0.90, 1.24)
		playPooled("MysterySting", 0.78, 1.08)
	end)
end

-- Surprise SAMURAI MAFIA Welcome SFX: slow metallic iaijutsu blade draw -> sakura petal whoosh -> deep gong boom!
function AudioController.PlaySamuraiArrivalSFX(): ()
	playPooled("KatanaDraw", 1.05, 0.92)
	task.delay(0.18, function()
		playPooled("PetalWhoosh", 0.95, 0.96)
	end)
	task.delay(0.42, function()
		playPooled("CinematicBoom", 1.08, 0.94)
		playPooled("SubDrop", 1.02, 0.96)
		playPooled("KatanaSlashWind", 1.02, 0.94)
	end)
	task.delay(0.62, function()
		playPooled("LegendaryChime", 0.88, 0.96)
		playTone(PING_URL, 0.44, 1.00, 0.00)
		playTone(PING_URL, 0.46, 1.33, 0.11)
		playTone(PING_URL, 0.50, 1.50, 0.22)
	end)
end

-- Surprise BODYGUARD Recruitment Welcome SFX: sub bass impact -> tactical rack -> brass fanfare chime!
function AudioController.PlayBodyguardArrivalSFX(): ()
	playPooled("SubDrop", 1.04, 0.98)
	playPooled("MysterySting", 0.82, 0.98)
	task.delay(0.16, function()
		playPooled("ShotgunPump", 0.96, 1.02)
	end)
	task.delay(0.32, function()
		playPooled("CinematicBoom", 0.85, 1.06)
		playPooled("LegendaryChime", 0.96, 1.02)
	end)
	playTone(PING_URL, 0.44, 1.12, 0.34)
	playTone(PING_URL, 0.48, 1.50, 0.46)
	playTone(PING_URL, 0.52, 2.00, 0.58)
end

-- Clean Character Movement SFX (natural athletic dash, gritty slide; jump/fall/run wind silent)
function AudioController.PlayMovementDash(isGrounded: boolean?): ()
	-- 1. Warm, natural low-mid rushing air & cloth dodge whoosh
	playPooled("DashAirWhoosh", 1.0, 1.0)
	-- 2. Soft low-passed Doppler air tail 25ms later for realistic movement decay
	task.delay(0.025, function()
		playPooled("DashAirTail", 0.95, 0.96)
	end)
	-- 3. Subtle brief sneaker/turf push-off burst ONLY when dashing off the ground
	if isGrounded ~= false then
		local entry = pools["DashFootPush"]
		if not entry then
			buildPool("DashFootPush")
			entry = pools["DashFootPush"]
		end
		if entry and #entry.Sounds > 0 then
			entry.Cursor = (entry.Cursor % #entry.Sounds) + 1
			local s = entry.Sounds[entry.Cursor]
			local jitter = 1 + (math.random() * 2 - 1) * entry.PitchJitter
			s.Volume = entry.BaseVolume
			s.PlaybackSpeed = entry.BaseSpeed * jitter
			s.TimePosition = entry.StartOffset
			s:Play()
			-- Smooth 110ms fade-out so it feels like a crisp shoe push-off, not a long gravel slide
			task.delay(0.06, function()
				for step = 1, 4 do
					if not s.Parent or not s.Playing then
						break
					end
					s.Volume = entry.BaseVolume * (1 - step / 4)
					task.wait(0.015)
				end
				if s.Parent and s.Playing then
					s:Stop()
				end
			end)
		end
	end
end

function AudioController.PlayMovementSlide(): ()
	playPooled("SlideGravel", 0.68, 1.04)
end

function AudioController.PlayMovementFootstep(_isSprint: boolean): ()
	-- Running wind/puff audio disabled for clean quiet sprinting
end

function AudioController.PlayMovementDoubleJump(): ()
	-- Jump sound effect disabled per user request
end

function AudioController.PlayMovementVault(): ()
	-- Jump/vault sound effect disabled per user request
end

function AudioController.PlayMovementLand(_impactNorm: number): ()
	-- Jump/landing thud sound (hit.wav) disabled per user request so jumping is completely silent!
end

-- =========================================================================
-- COMBAT ARENA KNIFE, SAMURAI KATANA, GUN EQUIP & HITMARKER AUDIO SUITE
-- =========================================================================
function AudioController.PlayKnifeEquip(): ()
	playPooled("KnifeSheath", 0.86, 1.14)
	task.delay(0.05, function()
		playPooled("KnifeWhoosh", 0.44, 1.36)
	end)
end

function AudioController.PlayKnifeSlash(comboStep: number?): ()
	local step = comboStep or 1
	if step == 3 then
		-- Finisher rapid lunge stab: razor zip + piercing whoosh!
		playPooled("KnifeWhoosh", 0.94, 1.26)
		playPooled("SwordFastSwing", 0.62, 1.38)
	elseif step == 2 then
		playPooled("KnifeWhoosh", 0.86, 1.12)
		playPooled("NinjaWhoosh", 0.38, 1.36)
	else
		playPooled("KnifeWhoosh", 0.84, 0.98)
		playPooled("SwordFastSwing", 0.44, 1.28)
	end
end

function AudioController.PlayKnifeHit(volScale: number?): ()
	local v = volScale or 1
	playPooled("KnifeRip", v * 0.96, 1.08)
	playPooled("SwordImpact", v * 0.64, 1.22)
end

function AudioController.PlayKatanaEquip(): ()
	playPooled("MurasamaDraw", 0.92, 1.05)
	task.delay(0.06, function()
		playPooled("KatanaDraw", 0.46, 1.12)
	end)
end

function AudioController.PlayKatanaSlash(comboStep: number?): ()
	local step = comboStep or 1
	if step == 3 then
		-- Heavy Kabuto-Wari overhead cleave: deep metallic swing + roaring blade wind!
		playPooled("SwordFastSwing", 0.96, 0.90)
		playPooled("KatanaSlashWind", 0.76, 0.94)
		playPooled("MetalBlade", 0.38, 1.26)
	elseif step == 2 then
		-- Rising Gyaku-Kesa slash
		playPooled("SwordFastSwing", 0.90, 1.10)
		playPooled("KatanaSlashWind", 0.64, 1.12)
	else
		-- Crisp Kesa-Giri diagonal slash
		playPooled("SwordFastSwing", 0.88, 1.00)
		playPooled("KatanaSlashWind", 0.62, 1.02)
	end
end

function AudioController.PlayKatanaHit(volScale: number?): ()
	local v = volScale or 1
	playPooled("SwordImpact", v * 0.96, 1.00)
	playPooled("MetalBlade", v * 0.68, 1.14)
end

function AudioController.PlayGunEquip(weaponId: string?): ()
	if weaponId == "PepperShotgun" or weaponId == "AutoCombatShotgun" then
		playPooled("ShotgunEquip", 0.92, 1.06)
	elseif weaponId == "StreetPistol" or weaponId == "SilencedDeagle" or weaponId == "GoldenEmperorPistol" then
		playPooled("SlideRelease", 0.82, 1.08)
	else
		playPooled("RifleEquip", 0.90, 1.10)
	end
end

-- Kevlar Armor Plate Equip, Impact Crack, Ceramic Shatter & Ammo Box Restock SFX!
function AudioController.PlayArmorEquip(): ()
	playPooled("ArmorEquip", 1.0, 1.02)
	task.delay(0.16, function()
		playPooled("ArmorClank", 0.52, 1.28)
	end)
end

function AudioController.PlayArmorHit(volScale: number?): ()
	local v = volScale or 1
	playPooled("ArmorCrack", v * 0.88, 1.12)
	playPooled("ArmorClank", v * 0.45, 1.32)
end

function AudioController.PlayArmorBreak(volScale: number?): ()
	local v = volScale or 1
	playPooled("ArmorShatter", v * 1.0, 1.08)
	playPooled("ArmorBreakMetal", v * 0.78, 1.04)
end

function AudioController.PlayAmmoRestock(): ()
	playPooled("AmmoRestock", 0.96, 1.04)
	task.delay(0.10, function()
		playPooled("MagIn", 0.72, 1.14)
	end)
end

function AudioController.PlaySpatulaEquip(): ()
	playPooled("KnifeWhoosh", 0.56, 0.94)
	playTone(SNAP_URL, 0.24, 1.18, 0.04)
end

function AudioController.PlaySpatulaSwing(): ()
	playPooled("KnifeWhoosh", 0.72, 0.84)
	playPooled("MeleeSwing", 0.55, 1.10)
end

function AudioController.PlayHitmarker(isHeadshot: boolean, isKill: boolean): ()
	if isKill then
		-- Iconic Combat Arena kill confirmation tick + resonant bell ding!
		playTone(SNAP_URL, 0.48, 2.05, 0)
		playPooled("KillDing", 0.86, if isHeadshot then 1.12 else 1.00)
	elseif isHeadshot then
		-- Sharp crisp Combat Arena headshot crunch/tick!
		playTone(SNAP_URL, 0.46, 2.25, 0)
		playTone(PING_URL, 0.28, 2.40, 0.02)
	else
		-- Ultra-clean tactile Combat Arena body hitmarker tick!
		playTone(SNAP_URL, 0.36, 1.75, 0)
	end
end

function AudioController.PlayCombatSFX(kind: string, volScale: number?): ()
	if kind == "PistolShot" or kind == "EnemyShot" then
		AudioController.PlayPistolShot(volScale)
	elseif kind == "SuppressedShot" then
		AudioController.PlaySuppressedShot(volScale)
	elseif kind == "RifleShot" then
		AudioController.PlayRifleShot(volScale)
	elseif kind == "ShotgunBlast" then
		AudioController.PlayShotgunBlast(volScale)
	elseif kind == "SMGShot" then
		AudioController.PlaySMGShot(volScale)
	elseif kind == "SniperShot" then
		AudioController.PlaySniperShot(volScale)
	elseif kind == "MeleeHit" then
		AudioController.PlayMeleeHit(volScale)
	elseif kind == "MeleeSwing" then
		AudioController.PlayMeleeSwing(volScale)
	elseif kind == "KnifeSlash" then
		AudioController.PlayKnifeSlash(1)
	elseif kind == "KnifeHit" then
		AudioController.PlayKnifeHit(volScale)
	elseif kind == "KatanaSlash" then
		AudioController.PlayKatanaSlash(1)
	elseif kind == "KatanaHit" then
		AudioController.PlayKatanaHit(volScale)
	elseif kind == "ArmorEquip" then
		AudioController.PlayArmorEquip()
	elseif kind == "ArmorHit" then
		AudioController.PlayArmorHit(volScale)
	elseif kind == "ArmorBreak" then
		AudioController.PlayArmorBreak(volScale)
	elseif kind == "ShotgunPump" then
		AudioController.PlayShotgunPump()
	elseif kind == "BodyDrop" then
		AudioController.PlayBodyDrop(volScale)
	elseif kind == "FlashbangPop" then
		AudioController.PlayFlashbangPop(volScale)
	elseif kind == "C4Beep" then
		AudioController.PlayC4Beep(volScale)
	elseif kind == "C4Explosion" then
		AudioController.PlayC4Explosion(volScale)
	elseif kind == "ShadowDash" then
		AudioController.PlayShadowDash(volScale)
	elseif kind == "PlayerHurtScream" then
		AudioController.PlayPlayerHurtScream(volScale)
	elseif kind == "EnemyHitScream" then
		AudioController.PlayEnemyHitScream(volScale)
	elseif kind == "EnemyDeathScream" then
		AudioController.PlayEnemyDeathScream(volScale)
	elseif kind == "CivilianPanicScream" then
		AudioController.PlayCivilianPanicScream(volScale)
	end
end

-- Warm up & preload all combat & weapon audio pools immediately on module load
ensurePoolInitialized()

return AudioController
