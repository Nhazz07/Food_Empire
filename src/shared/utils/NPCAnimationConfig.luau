--!strict

-- NPCAnimationConfig:
-- Hybrid Option 3 animation registry for Food Empire NPCs.
-- Drop Roblox Studio-generated R15 AnimationIds ("rbxassetid://...") into any ClipSlots entry
-- to automatically blend keyframed clips underneath the live 15-joint Stepped IK/FK layer.
-- Empty strings ("") seamlessly run the full 15-joint procedural IK/FK choreography at 100%.

export type StyleClipSlots = {
	Idle: string,
	Walk: string,
	Run: string,
	Attack1: string,
	Attack2: string,
	Attack3: string,
	Flinch: string,
	Reload: string,
}

local NPCAnimationConfig = {}

-- Distance LOD thresholds (studs from local camera)
NPCAnimationConfig.LOD = {
	FULL_DIST = 145, -- Full 60Hz 15-joint IK/FK + aim tracking
	HALF_DIST = 265, -- Reduced-rate (30Hz) damped FK update
	CULL_DIST = 380, -- Skip joint updates for far-away NPCs
}

-- Hybrid clip blending parameters (used automatically whenever a ClipSlot has a valid rbxassetid)
NPCAnimationConfig.Hybrid = {
	FadeTime = 0.16,
	AttackFadeTime = 0.08,
	AimTrackWeight = 0.72,
	FlinchAdditiveWeight = 0.85,
}

-- Option 3 AnimationId Clip Slots (populate with generated R15 AnimationIds whenever ready)
NPCAnimationConfig.ClipSlots = {
	Rifle = {
		Idle = "",
		Walk = "",
		Run = "",
		Attack1 = "",
		Attack2 = "",
		Attack3 = "",
		Flinch = "",
		Reload = "",
	},
	Pistol = {
		Idle = "",
		Walk = "",
		Run = "",
		Attack1 = "",
		Attack2 = "",
		Attack3 = "",
		Flinch = "",
		Reload = "",
	},
	Shield = {
		Idle = "",
		Walk = "",
		Run = "",
		Attack1 = "",
		Attack2 = "",
		Attack3 = "",
		Flinch = "",
		Reload = "",
	},
	Katana = {
		Idle = "",
		Walk = "",
		Run = "",
		Attack1 = "",
		Attack2 = "",
		Attack3 = "",
		Flinch = "",
		Reload = "",
	},
	DualNinja = {
		Idle = "",
		Walk = "",
		Run = "",
		Attack1 = "",
		Attack2 = "",
		Attack3 = "",
		Flinch = "",
		Reload = "",
	},
	Melee = {
		Idle = "",
		Walk = "",
		Run = "",
		Attack1 = "",
		Attack2 = "",
		Attack3 = "",
		Flinch = "",
		Reload = "",
	},
	Citizen = {
		Idle = "",
		Walk = "",
		Run = "",
		Attack1 = "",
		Attack2 = "",
		Attack3 = "",
		Flinch = "",
		Reload = "",
	},
	Chef = {
		Idle = "",
		Walk = "",
		Run = "",
		Attack1 = "",
		Attack2 = "",
		Attack3 = "",
		Flinch = "",
		Reload = "",
	},
} :: { [string]: StyleClipSlots }

return NPCAnimationConfig
