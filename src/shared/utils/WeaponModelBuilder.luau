--!strict

-- WeaponModelBuilder: Single source of truth for all 14 Upgraded Stylized Food Empire weapon models.
-- Used by BlackMarketService (in-hand 3D Tools + FPS Viewmodels), CombatService (Golden Spatula),
-- and ModelPreviewHelper (Shop / Inventory / Hotbar 3D ViewportFrame previews) so every view matches 1:1.
--
-- Naming contracts preserved across all weapons:
--   • Firearms keep an unrotated invisible Handle at (0,0,0) with tilted ergonomic Grip parts around it
--     so CombatViewmodelController AdsPos, RightHandLocal & handleInv math stay millimeter-exact.
--   • MuzzleTip on firearms is always unrotated along -Z so GunsmithSuppressor attaches straight forward.
--   • Stock / Butt / Buffer parts contain "Stock", "Butt", or "Buffer" for smooth HideInADS fading.
--   • OpticGlass / OpticReticleDot / Tritium / SightDot / ScopeLens names are preserved so Mastery Skins
--     never paint over glowing sights or crystal-clear reflex glass.
--   • EjectionPort is present on every firearm for CombatViewmodelController brass shell ejection.
--   • SpatulaBlade / BrassBolster / HabakiCollar / MuzzleTip are preserved for melee trails & swing flash.

local WeaponModelBuilder = {}

-- Cohesive Noir-Mafia Stylized Palette (matches Food Empire world lighting & materials)
local C_GUNMETAL = Color3.fromRGB(28, 32, 40)
local C_DARK_STEEL = Color3.fromRGB(40, 44, 54)
local C_BRUSHED_STEEL = Color3.fromRGB(128, 136, 150)
local C_CHROME = Color3.fromRGB(208, 216, 228)
local C_POLYMER = Color3.fromRGB(22, 24, 30)
local C_BORE = Color3.fromRGB(10, 12, 16)
local C_WALNUT = Color3.fromRGB(124, 70, 38)
local C_WALNUT_DARK = Color3.fromRGB(82, 44, 22)
local C_GOLD = Color3.fromRGB(232, 182, 52)
local C_GOLD_BRIGHT = Color3.fromRGB(248, 208, 84)
local C_CRIMSON = Color3.fromRGB(208, 34, 52)
local C_CRIMSON_DARK = Color3.fromRGB(132, 22, 34)
local C_OLIVE = Color3.fromRGB(62, 74, 58)
local C_OLIVE_DARK = Color3.fromRGB(44, 52, 42)
local C_IVORY = Color3.fromRGB(240, 234, 220)
local C_VIOLET = Color3.fromRGB(174, 78, 242)
local C_SHELL_RED = Color3.fromRGB(186, 36, 44)
local C_GLASS_TINT = Color3.fromRGB(160, 224, 255)

type EmitPartFn = (
	name: string,
	sz: Vector3,
	relCF: CFrame,
	col: Color3,
	mat: Enum.Material,
	shape: Enum.PartType?,
	transparency: number?
) -> Part

type EmitWedgeFn = (
	name: string,
	sz: Vector3,
	relCF: CFrame,
	col: Color3,
	mat: Enum.Material
) -> WedgePart

local function buildWeaponGeometry(weaponId: string, gPart: EmitPartFn, gWedge: EmitWedgeFn): ()
	-- -------------------------------------------------------------------------
	-- Shared Precision Modular Sub-Assemblies
	-- -------------------------------------------------------------------------
	local function addErgonomicGrip(gripCol: Color3, scaleCol: Color3, capCol: Color3, triggerCol: Color3): ()
		-- 16-deg tilted contoured ergonomic pistol grip around invisible Handle anchor
		gPart("GripCore", Vector3.new(0.21, 0.84, 0.33), CFrame.new(0, -0.02, 0.08) * CFrame.Angles(math.rad(-16), 0, 0), gripCol, Enum.Material.SmoothPlastic, nil)
		gPart("GripScaleL", Vector3.new(0.032, 0.62, 0.22), CFrame.new(-0.108, -0.04, 0.09) * CFrame.Angles(math.rad(-16), 0, 0), scaleCol, Enum.Material.SmoothPlastic, nil)
		gPart("GripScaleR", Vector3.new(0.032, 0.62, 0.22), CFrame.new(0.108, -0.04, 0.09) * CFrame.Angles(math.rad(-16), 0, 0), scaleCol, Enum.Material.SmoothPlastic, nil)
		gPart("GripCap", Vector3.new(0.235, 0.075, 0.37), CFrame.new(0, -0.43, 0.20) * CFrame.Angles(math.rad(-16), 0, 0), capCol, Enum.Material.Metal, nil)
		gWedge("GripBeavertail", Vector3.new(0.20, 0.14, 0.20), CFrame.new(0, 0.37, 0.24) * CFrame.Angles(math.rad(180), 0, 0), C_GUNMETAL, Enum.Material.Metal)
		-- Sculpted Trigger Guard + Curved Trigger
		gPart("TriggerGuardBot", Vector3.new(0.10, 0.048, 0.41), CFrame.new(0, 0.15, -0.33) * CFrame.Angles(math.rad(4), 0, 0), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("TriggerGuardFront", Vector3.new(0.10, 0.22, 0.05), CFrame.new(0, 0.25, -0.52) * CFrame.Angles(math.rad(-16), 0, 0), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("Trigger", Vector3.new(0.046, 0.19, 0.068), CFrame.new(0, 0.27, -0.31) * CFrame.Angles(math.rad(18), 0, 0), triggerCol, Enum.Material.Metal, nil)
	end

	-- True Hollow See-Through Reflex / EOTech Holographic Sight (Sight center at Y = yBase + 0.145!)
	local function addOpenHoloSight(zCenter: number, yBase: number, frameCol: Color3, earCol: Color3, topAccent: Color3?, dotCol: Color3): ()
		gPart("OpticMountBase", Vector3.new(0.21, 0.055, 0.48), CFrame.new(0, yBase + 0.015, zCenter), frameCol, Enum.Material.Metal, nil)
		gPart("OpticBatteryHood", Vector3.new(0.215, 0.075, 0.17), CFrame.new(0, yBase + 0.07, zCenter - 0.18), earCol, Enum.Material.Metal, nil)
		gPart("OpticFrameL", Vector3.new(0.032, 0.24, 0.16), CFrame.new(-0.145, yBase + 0.145, zCenter), frameCol, Enum.Material.Metal, nil)
		gPart("OpticFrameR", Vector3.new(0.032, 0.24, 0.16), CFrame.new(0.145, yBase + 0.145, zCenter), frameCol, Enum.Material.Metal, nil)
		gPart("OpticFrameTop", Vector3.new(0.322, 0.034, 0.16), CFrame.new(0, yBase + 0.275, zCenter), frameCol, Enum.Material.Metal, nil)
		if topAccent then
			gPart("OpticTopTrim", Vector3.new(0.25, 0.02, 0.14), CFrame.new(0, yBase + 0.298, zCenter), topAccent, Enum.Material.Metal, nil)
		end
		gPart("OpticEarL", Vector3.new(0.026, 0.11, 0.30), CFrame.new(-0.152, yBase + 0.075, zCenter - 0.02), earCol, Enum.Material.Metal, nil)
		gPart("OpticEarR", Vector3.new(0.026, 0.11, 0.30), CFrame.new(0.152, yBase + 0.075, zCenter - 0.02), earCol, Enum.Material.Metal, nil)
		gPart("OpticGlass", Vector3.new(0.258, 0.215, 0.012), CFrame.new(0, yBase + 0.145, zCenter), C_GLASS_TINT, Enum.Material.Glass, nil, 0.86)
		gPart("OpticReticleDot", Vector3.new(0.026, 0.026, 0.016), CFrame.new(0, yBase + 0.145, zCenter), dotCol, Enum.Material.Neon, nil)
	end

	-- True Open Split U-Notch Tritium Iron Sights (Sightline Y = yTop + 0.055!)
	local function addOpenIronSights(yTop: number, zRear: number, zFront: number, postCol: Color3, rearDotCol: Color3, frontDotCol: Color3): ()
		gPart("RearSightL", Vector3.new(0.055, 0.085, 0.09), CFrame.new(-0.078, yTop + 0.042, zRear), postCol, Enum.Material.Metal, nil)
		gPart("RearSightR", Vector3.new(0.055, 0.085, 0.09), CFrame.new(0.078, yTop + 0.042, zRear), postCol, Enum.Material.Metal, nil)
		gPart("RearTritiumL", Vector3.new(0.022, 0.022, 0.015), CFrame.new(-0.076, yTop + 0.055, zRear + 0.046), rearDotCol, Enum.Material.Neon, nil)
		gPart("RearTritiumR", Vector3.new(0.022, 0.022, 0.015), CFrame.new(0.076, yTop + 0.055, zRear + 0.046), rearDotCol, Enum.Material.Neon, nil)
		gPart("FrontSightPost", Vector3.new(0.036, 0.085, 0.09), CFrame.new(0, yTop + 0.042, zFront), postCol, Enum.Material.Metal, nil)
		gPart("FrontSightDot", Vector3.new(0.028, 0.028, 0.020), CFrame.new(0, yTop + 0.055, zFront + 0.046), frontDotCol, Enum.Material.Neon, nil)
	end

	-- Segmented Top Picatinny Rail with Machined Teeth
	local function addSegmentedRail(yTop: number, zStart: number, zEnd: number, baseCol: Color3, toothCol: Color3): ()
		local len = math.abs(zEnd - zStart)
		local midZ = (zStart + zEnd) * 0.5
		gPart("PicatinnyBase", Vector3.new(0.15, 0.035, len), CFrame.new(0, yTop + 0.015, midZ), baseCol, Enum.Material.Metal, nil)
		local step = 0.22
		local count = math.max(2, math.floor(len / step))
		for i = 0, count do
			local z = zStart + (zEnd - zStart) * (i / count)
			gPart("RailTooth_" .. i, Vector3.new(0.17, 0.028, 0.095), CFrame.new(0, yTop + 0.034, z), toothCol, Enum.Material.Metal, nil)
		end
	end

	-- Unrotated MuzzleTip anchor (for GunsmithSuppressor & VMMuzzleFlash) + recessed circular dark MuzzleBore!
	local function addMuzzleEnd(y: number, z: number, boreDia: number): ()
		gPart("MuzzleBore", Vector3.new(0.06, boreDia, boreDia), CFrame.new(0, y, z) * CFrame.Angles(0, math.rad(90), 0), C_BORE, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("MuzzleTip", Vector3.new(0.12, 0.12, 0.06), CFrame.new(0, y, z), C_BORE, Enum.Material.Metal, nil, 1)
	end

	-- =========================================================================
	-- 1. GOLDEN SPATULA (Starter Restaurant Melee)
	-- =========================================================================
	if weaponId == "GoldenSpatula" then
		-- Rounded cylindrical walnut handle with gold ferrule rings, brass pommel & rivets!
		gPart("GripWoodShaft", Vector3.new(2.38, 0.28, 0.28), CFrame.new(0, 0, 0) * CFrame.Angles(0, 0, math.rad(90)), C_WALNUT, Enum.Material.Wood, Enum.PartType.Cylinder)
		gPart("GripWoodBand", Vector3.new(0.85, 0.30, 0.30), CFrame.new(0, -0.30, 0) * CFrame.Angles(0, 0, math.rad(90)), C_WALNUT_DARK, Enum.Material.Wood, Enum.PartType.Cylinder)
		gPart("PommelCap", Vector3.new(0.20, 0.34, 0.34), CFrame.new(0, -1.24, 0) * CFrame.Angles(0, 0, math.rad(90)), C_GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("PommelRing", Vector3.new(0.07, 0.37, 0.37), CFrame.new(0, -1.14, 0) * CFrame.Angles(0, 0, math.rad(90)), C_GOLD_BRIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BrassBolster", Vector3.new(0.28, 0.38, 0.38), CFrame.new(0, 1.24, 0) * CFrame.Angles(0, 0, math.rad(90)), C_GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BolsterCollar", Vector3.new(0.10, 0.42, 0.42), CFrame.new(0, 1.38, 0) * CFrame.Angles(0, 0, math.rad(90)), C_GOLD_BRIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)
		-- Angled tapered chef spatula neck
		gPart("SpatulaNeck", Vector3.new(0.22, 0.72, 0.095), CFrame.new(0, 1.72, 0.045) * CFrame.Angles(math.rad(-10), 0, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)
		gPart("NeckRib", Vector3.new(0.08, 0.62, 0.13), CFrame.new(0, 1.72, 0.045) * CFrame.Angles(math.rad(-10), 0, 0), C_GOLD, Enum.Material.Metal, nil)
		-- Sculpted Golden Spatula Head (SpatulaBlade name kept for Neon swing flash & slash trail!)
		gPart("SpatulaBlade", Vector3.new(1.10, 1.22, 0.095), CFrame.new(0, 2.48, 0.11), C_GOLD_BRIGHT, Enum.Material.Metal, nil)
		gPart("BladeRimL", Vector3.new(0.07, 1.18, 0.125), CFrame.new(-0.55, 2.48, 0.11), C_GOLD, Enum.Material.Metal, nil)
		gPart("BladeRimR", Vector3.new(0.07, 1.18, 0.125), CFrame.new(0.55, 2.48, 0.11), C_GOLD, Enum.Material.Metal, nil)
		-- Crisp beveled leading spatula edge
		gWedge("BladeLeadingEdge", Vector3.new(1.14, 0.18, 0.095), CFrame.new(0, 3.18, 0.11) * CFrame.Angles(0, math.rad(180), 0), C_GOLD_BRIGHT, Enum.Material.Metal)
		for idx, slotX in ipairs({ -0.28, 0, 0.28 }) do
			gPart("SpatulaSlot_" .. idx, Vector3.new(0.11, 0.80, 0.115), CFrame.new(slotX, 2.48, 0.11), C_BORE, Enum.Material.SmoothPlastic, nil)
		end
		return
	end

	-- =========================================================================
	-- 2. STILETTO MAFIA KNIFE (Concealed Italian Switchblade)
	-- =========================================================================
	if weaponId == "MafiaKnife" then
		-- Tapered Italian Stiletto Grip with Pearl-Ivory Inlay Scales, Brass Pins & Release Button
		gPart("GripCore", Vector3.new(0.20, 0.94, 0.26), CFrame.new(0, 0, 0), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		gPart("GripPearlL", Vector3.new(0.035, 0.70, 0.19), CFrame.new(-0.105, -0.02, 0), C_IVORY, Enum.Material.SmoothPlastic, nil)
		gPart("GripPearlR", Vector3.new(0.035, 0.70, 0.19), CFrame.new(0.105, -0.02, 0), C_IVORY, Enum.Material.SmoothPlastic, nil)
		for pIdx, py in ipairs({ -0.26, 0.0, 0.24 }) do
			gPart("GripPin_" .. pIdx, Vector3.new(0.245, 0.045, 0.045), CFrame.new(0, py, 0), C_GOLD_BRIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		gPart("SwitchButton", Vector3.new(0.06, 0.085, 0.085), CFrame.new(0.115, 0.14, 0), C_CHROME, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("PommelCap", Vector3.new(0.24, 0.15, 0.29), CFrame.new(0, -0.52, 0), C_GOLD, Enum.Material.Metal, nil)
		-- Iconic Italian Stiletto S-Curved Swing Crossguard (BrassBolster kept for trail base!)
		gPart("BrassBolster", Vector3.new(0.25, 0.14, 0.34), CFrame.new(0, 0.50, 0), C_GOLD, Enum.Material.Metal, nil)
		gPart("GuardWingF", Vector3.new(0.12, 0.09, 0.26), CFrame.new(0, 0.56, -0.24) * CFrame.Angles(math.rad(28), 0, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)
		gPart("GuardWingB", Vector3.new(0.12, 0.09, 0.26), CFrame.new(0, 0.44, 0.24) * CFrame.Angles(math.rad(28), 0, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)
		-- Slim Forged Carbon-Steel Stiletto Blade + Fuller Groove + Razor Wedge Tip!
		gPart("CarbonBlade", Vector3.new(0.055, 1.56, 0.21), CFrame.new(0, 1.34, 0), C_CHROME, Enum.Material.Metal, nil)
		gPart("BladeSpine", Vector3.new(0.068, 1.48, 0.07), CFrame.new(0, 1.32, 0.065), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("BladeFuller", Vector3.new(0.065, 1.15, 0.04), CFrame.new(0, 1.24, -0.01), C_DARK_STEEL, Enum.Material.Metal, nil)
		-- Default WedgePart has vertical back (+Z) matching BladeSpine, flat bottom (-Y) flush on CarbonBlade, tapering up to sharp point at (+Y,+Z)!
		gWedge("MuzzleTip", Vector3.new(0.055, 0.56, 0.21), CFrame.new(0, 2.40, 0), C_CHROME, Enum.Material.Metal)
		return
	end

	-- =========================================================================
	-- 3. KUROGANE SAMURAI KATANA (Approved Pilot Masterpiece!)
	-- =========================================================================
	if weaponId == "SamuraiKatana" then
		-- Tapered Tsuka (Samegawa cream ray-skin core + 7 crimson diamond tsuka-ito silk wraps + gold menuki + fuchi/kashira)
		gPart("TsukaCore", Vector3.new(0.19, 1.48, 0.26), CFrame.new(0, 0, 0), C_IVORY, Enum.Material.Fabric, nil)
		gPart("SilkSpineF", Vector3.new(0.21, 1.44, 0.06), CFrame.new(0, 0, -0.115), C_POLYMER, Enum.Material.Fabric, nil)
		gPart("SilkSpineB", Vector3.new(0.21, 1.44, 0.06), CFrame.new(0, 0, 0.115), C_POLYMER, Enum.Material.Fabric, nil)
		for i = 0, 6 do
			local wy = -0.54 + i * 0.18
			gPart("SilkDiamondWrap_" .. i, Vector3.new(0.225, 0.13, 0.13), CFrame.new(0, wy, 0) * CFrame.Angles(math.rad(45), 0, 0), C_CRIMSON, Enum.Material.Fabric, nil)
		end
		gPart("MenukiL", Vector3.new(0.04, 0.16, 0.09), CFrame.new(-0.115, 0.18, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)
		gPart("MenukiR", Vector3.new(0.04, 0.16, 0.09), CFrame.new(0.115, -0.14, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)
		gPart("FuchiRing", Vector3.new(0.24, 0.11, 0.30), CFrame.new(0, 0.72, 0), C_GOLD, Enum.Material.Metal, nil)
		gPart("KashiraCap", Vector3.new(0.24, 0.13, 0.30), CFrame.new(0, -0.76, 0), C_GOLD, Enum.Material.Metal, nil)
		gPart("KashiraCore", Vector3.new(0.20, 0.08, 0.24), CFrame.new(0, -0.82, 0), C_GUNMETAL, Enum.Material.Metal, nil)

		-- Ornate Circular Layered Tsuba + Seppa Washers + Tapered Gold Habaki Collar
		gPart("SeppaBot", Vector3.new(0.03, 0.28, 0.34), CFrame.new(0, 0.78, 0) * CFrame.Angles(0, 0, math.rad(90)), C_GOLD_BRIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("TsubaRim", Vector3.new(0.09, 0.62, 0.62), CFrame.new(0, 0.83, 0) * CFrame.Angles(0, 0, math.rad(90)), C_GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("TsubaInner", Vector3.new(0.105, 0.46, 0.46), CFrame.new(0, 0.83, 0) * CFrame.Angles(0, 0, math.rad(90)), C_GUNMETAL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("TsubaSpokeA", Vector3.new(0.115, 0.06, 0.46), CFrame.new(0, 0.83, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)
		gPart("TsubaSpokeB", Vector3.new(0.115, 0.46, 0.06), CFrame.new(0, 0.83, 0) * CFrame.Angles(0, math.rad(90), 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)
		gPart("SeppaTop", Vector3.new(0.03, 0.28, 0.34), CFrame.new(0, 0.89, 0) * CFrame.Angles(0, 0, math.rad(90)), C_GOLD_BRIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("HabakiCollar", Vector3.new(0.13, 0.24, 0.28), CFrame.new(0, 1.00, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)

		-- Graceful 3-Segment Curved Sori Forged Blade (Obsidian Mune + Chrome Ha + Crimson Hamon!)
		local segs = {
			{ y = 1.82, z = -0.01, len = 1.46, w = 0.22, ang = -1.5 },
			{ y = 3.22, z = -0.08, len = 1.42, w = 0.20, ang = -4.5 },
			{ y = 4.54, z = -0.23, len = 1.28, w = 0.18, ang = -8.0 },
		}
		for idx, s in ipairs(segs) do
			local scf = CFrame.new(0, s.y, s.z) * CFrame.Angles(math.rad(s.ang), 0, 0)
			gPart("BladeSpine_" .. idx, Vector3.new(0.068, s.len, s.w * 0.46), scf * CFrame.new(0, 0, s.w * 0.27), C_GUNMETAL, Enum.Material.Metal, nil)
			gPart("BladeEdge_" .. idx, Vector3.new(0.044, s.len, s.w * 0.58), scf * CFrame.new(0, 0, -s.w * 0.22), C_CHROME, Enum.Material.Metal, nil)
			gPart("BladeHamon_" .. idx, Vector3.new(0.052, s.len * 0.96, 0.025), scf * CFrame.new(0, 0, -s.w * 0.02), C_CRIMSON_DARK, Enum.Material.Metal, nil)
		end

		-- Flush Swept Wedge Kissaki Tip!
		local seg3CF = CFrame.new(0, 4.54, -0.23) * CFrame.Angles(math.rad(-8.0), 0, 0)
		gWedge("MuzzleTip", Vector3.new(0.050, 0.58, 0.18), seg3CF * CFrame.new(0, 0.92, 0.01) * CFrame.Angles(math.rad(-3.0), 0, 0), C_CHROME, Enum.Material.Metal)
		return
	end

	-- =========================================================================
	-- 4. PEPPER SHOTGUN (Classic Trench Pump 12G — Sightline Y = 0.765)
	-- =========================================================================
	if weaponId == "PepperShotgun" then
		-- Classic blended walnut shotgun wrist & sculpted stock + rubber buttpad + brass sling stud
		gPart("GripWoodWrist", Vector3.new(0.22, 0.34, 0.68), CFrame.new(0, 0.32, 0.36) * CFrame.Angles(math.rad(-22), 0, 0), C_WALNUT, Enum.Material.Wood, nil)
		gPart("StockWoodMain", Vector3.new(0.24, 0.48, 0.98), CFrame.new(0, 0.22, 1.06) * CFrame.Angles(math.rad(-6), 0, 0), C_WALNUT, Enum.Material.Wood, nil)
		gWedge("StockWoodComb", Vector3.new(0.22, 0.14, 0.78), CFrame.new(0, 0.50, 1.04) * CFrame.Angles(math.rad(-6), 0, 0), C_WALNUT_DARK, Enum.Material.Wood)
		gPart("ButtPad", Vector3.new(0.25, 0.52, 0.12), CFrame.new(0, 0.19, 1.56) * CFrame.Angles(math.rad(-6), 0, 0), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		gPart("TriggerGuardBot", Vector3.new(0.10, 0.048, 0.38), CFrame.new(0, 0.17, -0.28), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("TriggerGuardFront", Vector3.new(0.10, 0.22, 0.05), CFrame.new(0, 0.27, -0.46), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("Trigger", Vector3.new(0.046, 0.18, 0.068), CFrame.new(0, 0.28, -0.26) * CFrame.Angles(math.rad(18), 0, 0), C_GOLD, Enum.Material.Metal, nil)

		-- Machined Blued-Steel Receiver + Chrome Bolt EjectionPort + 4-Shell Side Saddle!
		gPart("Receiver", Vector3.new(0.28, 0.41, 1.26), CFrame.new(0, 0.50, -0.38), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("ReceiverTopBevel", Vector3.new(0.21, 0.04, 1.22), CFrame.new(0, 0.71, -0.38), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.04, 0.14, 0.44), CFrame.new(0.135, 0.54, -0.44), C_CHROME, Enum.Material.Metal, nil)
		gPart("ShellSaddlePlate", Vector3.new(0.04, 0.20, 0.62), CFrame.new(-0.15, 0.50, -0.44), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		for s = 0, 3 do
			local sz = -0.22 - s * 0.145
			gPart("SideShellHull_" .. s, Vector3.new(0.22, 0.095, 0.095), CFrame.new(-0.18, 0.52, sz) * CFrame.Angles(0, 0, math.rad(90)), C_SHELL_RED, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
			gPart("SideShellBrass_" .. s, Vector3.new(0.075, 0.10, 0.10), CFrame.new(-0.18, 0.39, sz) * CFrame.Angles(0, 0, math.rad(90)), C_GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
		end

		-- Barrel + Under-Barrel Mag Tube + Clamp + Carved 5-Rib Walnut Pump Forend
		gPart("UpperBarrel", Vector3.new(2.58, 0.20, 0.20), CFrame.new(0, 0.60, -2.20) * CFrame.Angles(0, math.rad(90), 0), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("MagTube", Vector3.new(2.10, 0.18, 0.18), CFrame.new(0, 0.39, -1.96) * CFrame.Angles(0, math.rad(90), 0), C_BRUSHED_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("MagTubeCap", Vector3.new(0.12, 0.205, 0.205), CFrame.new(0, 0.39, -3.02) * CFrame.Angles(0, math.rad(90), 0), C_GUNMETAL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BarrelClamp", Vector3.new(0.24, 0.40, 0.16), CFrame.new(0, 0.50, -2.76), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("PumpForeGrip", Vector3.new(0.31, 0.29, 0.96), CFrame.new(0, 0.38, -1.78), C_WALNUT, Enum.Material.Wood, nil)
		for r = -2, 2 do
			gPart("PumpRib_" .. r, Vector3.new(0.335, 0.26, 0.055), CFrame.new(0, 0.38, -1.78 + r * 0.17), C_WALNUT_DARK, Enum.Material.Wood, nil)
		end
		addOpenIronSights(0.71, 0.12, -3.28, C_GUNMETAL, Color3.fromRGB(110, 236, 148), Color3.fromRGB(255, 214, 72))
		addMuzzleEnd(0.60, -3.49, 0.135)
		return
	end

	-- =========================================================================
	-- 5. BREACHER COMBAT SHOTGUN (AutoCombatShotgun — Sightline Y = 0.925)
	-- =========================================================================
	if weaponId == "AutoCombatShotgun" then
		addErgonomicGrip(C_POLYMER, C_DARK_STEEL, C_VIOLET, C_BRUSHED_STEEL)
		-- Tactical Collapsible Stock + Cheek Rest (Stock* / Buffer* fade cleanly in ADS!)
		gPart("BufferNeck", Vector3.new(0.86, 0.18, 0.18), CFrame.new(0, 0.46, 0.62) * CFrame.Angles(0, math.rad(90), 0), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("StockBody", Vector3.new(0.24, 0.48, 0.64), CFrame.new(0, 0.36, 1.12), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		gWedge("StockCheek", Vector3.new(0.24, 0.14, 0.54), CFrame.new(0, 0.62, 1.06), C_DARK_STEEL, Enum.Material.SmoothPlastic)
		gPart("ButtPad", Vector3.new(0.26, 0.54, 0.10), CFrame.new(0, 0.36, 1.46), C_GUNMETAL, Enum.Material.SmoothPlastic, nil)

		-- Heavy Tactical Receiver + Violet Syndicate Trim + 5-Shell Side Carrier
		gPart("Receiver", Vector3.new(0.30, 0.44, 1.40), CFrame.new(0, 0.52, -0.42), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.04, 0.14, 0.46), CFrame.new(0.148, 0.56, -0.44), C_CHROME, Enum.Material.Metal, nil)
		gPart("VioletStripe", Vector3.new(0.318, 0.07, 1.08), CFrame.new(0, 0.52, -0.46), C_VIOLET, Enum.Material.Metal, nil)
		gPart("ShellSaddlePlate", Vector3.new(0.04, 0.20, 0.76), CFrame.new(-0.16, 0.52, -0.44), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		for s = 0, 4 do
			local sz = -0.16 - s * 0.14
			gPart("SideShellHull_" .. s, Vector3.new(0.22, 0.095, 0.095), CFrame.new(-0.19, 0.54, sz) * CFrame.Angles(0, 0, math.rad(90)), C_SHELL_RED, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
			gPart("SideShellBrass_" .. s, Vector3.new(0.075, 0.10, 0.10), CFrame.new(-0.19, 0.41, sz) * CFrame.Angles(0, 0, math.rad(90)), C_GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
		end

		addSegmentedRail(0.74, 0.18, -1.32, C_GUNMETAL, C_BRUSHED_STEEL)
		-- Perforated Vented Heat Shield + Barrel + Breacher Spiked Choke + Extended Tube + Ribbed Pump
		gPart("BarrelCore", Vector3.new(2.24, 0.19, 0.19), CFrame.new(0, 0.62, -2.08) * CFrame.Angles(0, math.rad(90), 0), C_BRUSHED_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("HeatShield", Vector3.new(0.27, 0.23, 1.96), CFrame.new(0, 0.63, -2.04), C_DARK_STEEL, Enum.Material.Metal, nil)
		for v = 0, 5 do
			gPart("ShieldVent_" .. v, Vector3.new(0.29, 0.085, 0.18), CFrame.new(0, 0.64, -1.26 - v * 0.30), C_BORE, Enum.Material.Metal, nil)
		end
		gPart("BreacherChoke", Vector3.new(0.26, 0.25, 0.32), CFrame.new(0, 0.62, -3.14), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("BreacherRing", Vector3.new(0.275, 0.265, 0.06), CFrame.new(0, 0.62, -3.27), C_VIOLET, Enum.Material.Metal, nil)
		gPart("ExtendedTube", Vector3.new(2.30, 0.21, 0.21), CFrame.new(0, 0.38, -2.08) * CFrame.Angles(0, math.rad(90), 0), C_BRUSHED_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("TubeClamp", Vector3.new(0.26, 0.42, 0.14), CFrame.new(0, 0.50, -2.86), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("RibbedPump", Vector3.new(0.34, 0.30, 1.04), CFrame.new(0, 0.38, -1.78), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		for r = -2, 2 do
			gPart("PumpGripRib_" .. r, Vector3.new(0.365, 0.26, 0.06), CFrame.new(0, 0.38, -1.78 + r * 0.18), C_DARK_STEEL, Enum.Material.SmoothPlastic, nil)
		end
		addOpenHoloSight(-0.36, 0.78, C_GUNMETAL, C_DARK_STEEL, C_VIOLET, Color3.fromRGB(204, 108, 255))
		addMuzzleEnd(0.62, -3.30, 0.16)
		return
	end

	-- =========================================================================
	-- 6. TACTICAL SMG (Suppressed MPX/MP5 — Sightline Y = 0.925)
	-- =========================================================================
	if weaponId == "TacticalSMG" then
		addErgonomicGrip(C_POLYMER, C_DARK_STEEL, C_GOLD, C_BRUSHED_STEEL)
		-- Collapsible Twin-Rail PDW Wire Stock
		gPart("StockEndCap", Vector3.new(0.27, 0.34, 0.14), CFrame.new(0, 0.48, 0.26), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("StockRailL", Vector3.new(0.05, 0.055, 0.92), CFrame.new(-0.11, 0.44, 0.72), C_BRUSHED_STEEL, Enum.Material.Metal, nil)
		gPart("StockRailR", Vector3.new(0.05, 0.055, 0.92), CFrame.new(0.11, 0.44, 0.72), C_BRUSHED_STEEL, Enum.Material.Metal, nil)
		gPart("StockButt", Vector3.new(0.23, 0.50, 0.13), CFrame.new(0, 0.36, 1.18), C_POLYMER, Enum.Material.SmoothPlastic, nil)

		-- Split Upper/Lower Receiver + Beveled Magwell + EjectionPort + Charging Handle
		gPart("UpperReceiver", Vector3.new(0.26, 0.25, 1.34), CFrame.new(0, 0.60, -0.42), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("LowerReceiver", Vector3.new(0.24, 0.22, 1.04), CFrame.new(0, 0.38, -0.44), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("MagwellCollar", Vector3.new(0.26, 0.24, 0.40), CFrame.new(0, 0.26, -0.76), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.04, 0.12, 0.36), CFrame.new(0.128, 0.60, -0.46), C_CHROME, Enum.Material.Metal, nil)
		gPart("ChargingHandle", Vector3.new(0.22, 0.06, 0.12), CFrame.new(0, 0.68, 0.28), C_GOLD, Enum.Material.Metal, nil)
		addSegmentedRail(0.74, 0.18, -1.86, C_GUNMETAL, C_GOLD)

		-- True Forward-Curved 2-Segment 30-rd Banana Magazine (+X tilt curves forward toward -Z!)
		gPart("MagUpper", Vector3.new(0.175, 0.54, 0.28), CFrame.new(0, -0.06, -0.78) * CFrame.Angles(math.rad(10), 0, 0), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("MagLower", Vector3.new(0.175, 0.54, 0.28), CFrame.new(0, -0.52, -0.92) * CFrame.Angles(math.rad(24), 0, 0), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("MagBase", Vector3.new(0.205, 0.095, 0.32), CFrame.new(0, -0.78, -1.04) * CFrame.Angles(math.rad(24), 0, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)

		-- Vented M-LOK Handguard + Gold Accents + Angled Tactical Foregrip
		gPart("Handguard", Vector3.new(0.27, 0.34, 0.92), CFrame.new(0, 0.53, -1.52), C_GUNMETAL, Enum.Material.Metal, nil)
		for v = 0, 2 do
			gPart("VentSlot_" .. v, Vector3.new(0.29, 0.08, 0.20), CFrame.new(0, 0.53, -1.24 - v * 0.28), C_BORE, Enum.Material.Metal, nil)
			gPart("GoldTrim_" .. v, Vector3.new(0.285, 0.03, 0.22), CFrame.new(0, 0.61, -1.24 - v * 0.28), C_GOLD, Enum.Material.Metal, nil)
		end
		gPart("AngledForegrip", Vector3.new(0.17, 0.17, 0.44), CFrame.new(0, 0.27, -1.54) * CFrame.Angles(math.rad(24), 0, 0), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		gPart("HandStop", Vector3.new(0.18, 0.24, 0.09), CFrame.new(0, 0.23, -1.78) * CFrame.Angles(math.rad(-14), 0, 0), C_GOLD, Enum.Material.Metal, nil)

		-- Ribbed Integral Suppressor + 24K Gold Locking Collar
		gPart("SuppressorCollar", Vector3.new(0.16, 0.27, 0.27), CFrame.new(0, 0.54, -2.02) * CFrame.Angles(0, math.rad(90), 0), C_GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("SuppressorBarrel", Vector3.new(1.06, 0.235, 0.235), CFrame.new(0, 0.54, -2.54) * CFrame.Angles(0, math.rad(90), 0), C_GUNMETAL, Enum.Material.Metal, Enum.PartType.Cylinder)
		for s = 0, 2 do
			gPart("SuppRing_" .. s, Vector3.new(0.05, 0.25, 0.25), CFrame.new(0, 0.54, -2.26 - s * 0.28) * CFrame.Angles(0, math.rad(90), 0), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		addOpenHoloSight(-0.42, 0.78, C_GUNMETAL, C_DARK_STEEL, C_GOLD, Color3.fromRGB(255, 68, 72))
		addMuzzleEnd(0.54, -3.08, 0.14)
		return
	end

	-- =========================================================================
	-- 7. SYNDICATE .45 DRUM TOMMY (1928 Mafia Thompson — Sightline Y = 0.805)
	-- =========================================================================
	if weaponId == "SyndicateTommyDrum" then
		-- Classic Mafia Walnut Rear Pistol Grip + Trigger Guard + Swept Walnut Stock!
		addErgonomicGrip(C_WALNUT, C_WALNUT_DARK, C_GOLD, C_GOLD_BRIGHT)
		gPart("StockWoodMain", Vector3.new(0.24, 0.48, 1.32), CFrame.new(0, 0.28, 0.86) * CFrame.Angles(math.rad(-10), 0, 0), C_WALNUT, Enum.Material.Wood, nil)
		gWedge("StockWoodComb", Vector3.new(0.22, 0.14, 0.96), CFrame.new(0, 0.54, 0.90) * CFrame.Angles(math.rad(-10), 0, 0), C_WALNUT_DARK, Enum.Material.Wood)
		gPart("ButtPlate", Vector3.new(0.255, 0.52, 0.09), CFrame.new(0, 0.18, 1.52) * CFrame.Angles(math.rad(-10), 0, 0), C_GOLD, Enum.Material.Metal, nil)

		-- Classic Slab Blued-Steel Receiver + Gold Actuator Knob + EjectionPort
		gPart("Receiver", Vector3.new(0.28, 0.40, 1.54), CFrame.new(0, 0.54, -0.48), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("ReceiverGoldTrim", Vector3.new(0.295, 0.05, 1.24), CFrame.new(0, 0.54, -0.50), C_GOLD, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.04, 0.13, 0.36), CFrame.new(0.138, 0.58, -0.52), C_CHROME, Enum.Material.Metal, nil)
		gPart("BoltKnob", Vector3.new(0.14, 0.10, 0.10), CFrame.new(0.16, 0.62, -0.26), C_GOLD_BRIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)

		-- Iconic Multi-Layered 50-Round Circular Drum Magazine!
		gPart("DrumFeedNeck", Vector3.new(0.20, 0.24, 0.36), CFrame.new(0, 0.30, -0.82), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("DrumMag", Vector3.new(0.36, 0.98, 0.98), CFrame.new(0, -0.02, -0.82), C_GUNMETAL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("DrumOuterRing", Vector3.new(0.40, 0.72, 0.72), CFrame.new(0, -0.02, -0.82), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("DrumBrassHub", Vector3.new(0.44, 0.34, 0.34), CFrame.new(0, -0.02, -0.82), C_GOLD_BRIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("DrumWinderKey", Vector3.new(0.47, 0.08, 0.26), CFrame.new(0, -0.02, -0.82) * CFrame.Angles(math.rad(35), 0, 0), C_GOLD, Enum.Material.Metal, nil)

		-- Classic Forward-Angled Walnut Foregrip + Foregrip Mount Rail
		gPart("ForegripRail", Vector3.new(0.16, 0.12, 0.74), CFrame.new(0, 0.44, -1.62), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("WoodForegrip", Vector3.new(0.22, 0.64, 0.26), CFrame.new(0, 0.14, -1.68) * CFrame.Angles(math.rad(14), 0, 0), C_WALNUT, Enum.Material.Wood, nil)
		gPart("ForegripCap", Vector3.new(0.24, 0.07, 0.28), CFrame.new(0, -0.17, -1.75) * CFrame.Angles(math.rad(14), 0, 0), C_GOLD, Enum.Material.Metal, nil)

		-- Brushed-Steel Barrel + 6 Real Circular Cooling Fins + Slotted Cutts Compensator!
		gPart("FinnedBarrel", Vector3.new(1.72, 0.19, 0.19), CFrame.new(0, 0.58, -2.08) * CFrame.Angles(0, math.rad(90), 0), C_BRUSHED_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		for f = 0, 5 do
			gPart("CoolFin_" .. f, Vector3.new(0.055, 0.285, 0.285), CFrame.new(0, 0.58, -1.36 - f * 0.13) * CFrame.Angles(0, math.rad(90), 0), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		gPart("CuttsCompensator", Vector3.new(0.22, 0.24, 0.36), CFrame.new(0, 0.58, -3.02), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("CompVent1", Vector3.new(0.14, 0.05, 0.08), CFrame.new(0, 0.70, -2.96), C_BORE, Enum.Material.Metal, nil)
		gPart("CompVent2", Vector3.new(0.14, 0.05, 0.08), CFrame.new(0, 0.70, -3.08), C_BORE, Enum.Material.Metal, nil)
		addOpenIronSights(0.75, 0.16, -3.02, C_GUNMETAL, Color3.fromRGB(255, 224, 102), Color3.fromRGB(255, 214, 72))
		addMuzzleEnd(0.58, -3.22, 0.135)
		return
	end

	-- =========================================================================
	-- 8. SYNDICATE 5.56 CARBINE (M4/HK416 Tactical — Sightline Y = 0.935)
	-- =========================================================================
	if weaponId == "SyndicateCarbine" then
		addErgonomicGrip(C_POLYMER, C_OLIVE_DARK, C_DARK_STEEL, C_BRUSHED_STEEL)
		-- Crane Stock + Buffer Tube + Castle Nut
		gPart("BufferCastleNut", Vector3.new(0.14, 0.23, 0.23), CFrame.new(0, 0.50, 0.30) * CFrame.Angles(0, math.rad(90), 0), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BufferTube", Vector3.new(0.96, 0.18, 0.18), CFrame.new(0, 0.50, 0.78) * CFrame.Angles(0, math.rad(90), 0), C_GUNMETAL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("StockCrane", Vector3.new(0.24, 0.48, 0.64), CFrame.new(0, 0.38, 1.14), C_OLIVE, Enum.Material.SmoothPlastic, nil)
		gWedge("StockCheekSlope", Vector3.new(0.24, 0.13, 0.50), CFrame.new(0, 0.64, 1.10), C_OLIVE_DARK, Enum.Material.SmoothPlastic)
		gPart("StockButtPad", Vector3.new(0.25, 0.54, 0.09), CFrame.new(0, 0.38, 1.48), C_POLYMER, Enum.Material.SmoothPlastic, nil)

		-- Sculpted M4 Upper/Lower Receiver + Brass Deflector + Forward Assist + EjectionPort
		gPart("LowerReceiver", Vector3.new(0.25, 0.24, 1.16), CFrame.new(0, 0.40, -0.40), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("MagwellBody", Vector3.new(0.27, 0.30, 0.50), CFrame.new(0, 0.32, -0.82), C_GUNMETAL, Enum.Material.Metal, nil)
		gWedge("MagwellBevel", Vector3.new(0.25, 0.22, 0.15), CFrame.new(0, 0.32, -1.12) * CFrame.Angles(0, 0, math.rad(180)), C_OLIVE, Enum.Material.Metal)
		gPart("UpperReceiver", Vector3.new(0.27, 0.25, 1.44), CFrame.new(0, 0.60, -0.46), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.04, 0.12, 0.42), CFrame.new(0.132, 0.60, -0.50), C_CHROME, Enum.Material.Metal, nil)
		gWedge("BrassDeflector", Vector3.new(0.07, 0.10, 0.12), CFrame.new(0.155, 0.60, -0.22), C_DARK_STEEL, Enum.Material.Metal)
		gPart("ForwardAssist", Vector3.new(0.14, 0.075, 0.075), CFrame.new(0.14, 0.56, -0.06) * CFrame.Angles(0, math.rad(-25), 0), C_BRUSHED_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("ChargingHandle", Vector3.new(0.22, 0.055, 0.12), CFrame.new(0, 0.69, 0.28), C_BRUSHED_STEEL, Enum.Material.Metal, nil)

		-- Forward-Curved 2-Segment 5.56 STANAG Magazine!
		gPart("MagUpper", Vector3.new(0.19, 0.54, 0.36), CFrame.new(0, -0.10, -0.84) * CFrame.Angles(math.rad(8), 0, 0), C_POLYMER, Enum.Material.Metal, nil)
		gPart("MagLower", Vector3.new(0.19, 0.52, 0.36), CFrame.new(0, -0.56, -0.96) * CFrame.Angles(math.rad(20), 0, 0), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("MagFloorplate", Vector3.new(0.215, 0.085, 0.39), CFrame.new(0, -0.82, -1.06) * CFrame.Angles(math.rad(20), 0, 0), C_OLIVE, Enum.Material.SmoothPlastic, nil)

		-- Olive Vented M-LOK Rail Handguard + Angled Foregrip + Gas Block + Multi-Prong Flash Hider
		gPart("RailHandguard", Vector3.new(0.27, 0.34, 1.48), CFrame.new(0, 0.55, -1.90), C_OLIVE, Enum.Material.Metal, nil)
		for i = 0, 3 do
			gPart("VentSlot_" .. i, Vector3.new(0.295, 0.085, 0.21), CFrame.new(0, 0.56, -1.34 - i * 0.34), C_BORE, Enum.Material.Metal, nil)
		end
		gPart("AngledGrip", Vector3.new(0.17, 0.16, 0.44), CFrame.new(0, 0.27, -1.84) * CFrame.Angles(math.rad(24), 0, 0), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		addSegmentedRail(0.75, 0.20, -2.56, C_GUNMETAL, C_DARK_STEEL)
		gPart("GasBlock", Vector3.new(0.19, 0.24, 0.22), CFrame.new(0, 0.60, -2.74), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("Barrel", Vector3.new(1.12, 0.155, 0.155), CFrame.new(0, 0.56, -3.14) * CFrame.Angles(0, math.rad(90), 0), C_BRUSHED_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("FlashHider", Vector3.new(0.22, 0.21, 0.34), CFrame.new(0, 0.56, -3.72), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("FlashPort", Vector3.new(0.24, 0.09, 0.16), CFrame.new(0, 0.56, -3.74), C_BORE, Enum.Material.Metal, nil)
		addOpenHoloSight(-0.44, 0.79, C_GUNMETAL, C_OLIVE_DARK, nil, Color3.fromRGB(68, 255, 134))
		addMuzzleEnd(0.56, -3.90, 0.13)
		return
	end

	-- =========================================================================
	-- 9. CRIMSON DRAGON AR (Approved Mythic Pilot Masterpiece — Sightline Y = 0.935)
	-- =========================================================================
	if weaponId == "CrimsonDragonAR" then
		addErgonomicGrip(C_POLYMER, C_CRIMSON_DARK, C_GOLD, C_GOLD_BRIGHT)
		-- Skeletonized Tactical Dragon Stock
		gPart("BufferCastleNut", Vector3.new(0.14, 0.24, 0.24), CFrame.new(0, 0.50, 0.32) * CFrame.Angles(0, math.rad(90), 0), C_GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BufferTube", Vector3.new(1.06, 0.18, 0.18), CFrame.new(0, 0.50, 0.86) * CFrame.Angles(0, math.rad(90), 0), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("StockUpper", Vector3.new(0.24, 0.20, 0.72), CFrame.new(0, 0.52, 1.18), C_CRIMSON, Enum.Material.Metal, nil)
		gWedge("StockCheekSlope", Vector3.new(0.22, 0.12, 0.52), CFrame.new(0, 0.66, 1.12), C_DARK_STEEL, Enum.Material.SmoothPlastic)
		gPart("StockStrutDiag", Vector3.new(0.16, 0.12, 0.64), CFrame.new(0, 0.26, 1.10) * CFrame.Angles(math.rad(-32), 0, 0), C_CRIMSON_DARK, Enum.Material.Metal, nil)
		gPart("StockToe", Vector3.new(0.22, 0.44, 0.22), CFrame.new(0, 0.34, 1.44), C_CRIMSON, Enum.Material.Metal, nil)
		gPart("StockGoldInlay", Vector3.new(0.255, 0.06, 0.54), CFrame.new(0, 0.52, 1.18), C_GOLD, Enum.Material.Metal, nil)
		gPart("ButtPad", Vector3.new(0.25, 0.62, 0.10), CFrame.new(0, 0.36, 1.58) * CFrame.Angles(math.rad(-6), 0, 0), C_POLYMER, Enum.Material.SmoothPlastic, nil)

		-- Sculpted Two-Tone Dragon Receiver
		gPart("LowerRec", Vector3.new(0.25, 0.25, 1.18), CFrame.new(0, 0.40, -0.40), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("MagwellBody", Vector3.new(0.27, 0.32, 0.52), CFrame.new(0, 0.32, -0.82), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("MagwellFlare", Vector3.new(0.30, 0.07, 0.56), CFrame.new(0, 0.15, -0.82), C_GOLD, Enum.Material.Metal, nil)
		gWedge("MagwellFrontBevel", Vector3.new(0.25, 0.24, 0.16), CFrame.new(0, 0.32, -1.14) * CFrame.Angles(0, 0, math.rad(180)), C_CRIMSON, Enum.Material.Metal)
		gPart("UpperRec", Vector3.new(0.27, 0.24, 1.48), CFrame.new(0, 0.60, -0.46), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("UpperTopFlat", Vector3.new(0.20, 0.055, 1.46), CFrame.new(0, 0.74, -0.46), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("DragonWingMain", Vector3.new(0.295, 0.11, 1.24), CFrame.new(0, 0.58, -0.48), C_CRIMSON, Enum.Material.Metal, nil)
		gPart("SightDotDragonVein", Vector3.new(0.305, 0.025, 0.96), CFrame.new(0, 0.58, -0.52), Color3.fromRGB(255, 58, 72), Enum.Material.Neon, nil)
		gPart("EjectionPort", Vector3.new(0.04, 0.12, 0.42), CFrame.new(0.132, 0.60, -0.54), C_CHROME, Enum.Material.Metal, nil)
		gPart("DustCover", Vector3.new(0.03, 0.08, 0.42), CFrame.new(0.145, 0.49, -0.54) * CFrame.Angles(0, 0, math.rad(-18)), C_GUNMETAL, Enum.Material.Metal, nil)
		gWedge("BrassDeflector", Vector3.new(0.07, 0.10, 0.12), CFrame.new(0.155, 0.60, -0.24), C_DARK_STEEL, Enum.Material.Metal)
		gPart("ForwardAssist", Vector3.new(0.14, 0.075, 0.075), CFrame.new(0.14, 0.56, -0.06) * CFrame.Angles(0, math.rad(-25), 0), C_GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("SafetySwitch", Vector3.new(0.30, 0.04, 0.11), CFrame.new(0, 0.41, -0.04) * CFrame.Angles(math.rad(-22), 0, 0), C_GOLD, Enum.Material.Metal, nil)
		gPart("ChargingHandle", Vector3.new(0.24, 0.055, 0.12), CFrame.new(0, 0.69, 0.30), C_GOLD_BRIGHT, Enum.Material.Metal, nil)

		-- Forward-Curved 35-rd Crimson Dragon Banana Magazine
		gPart("MagUpper", Vector3.new(0.19, 0.56, 0.36), CFrame.new(0, -0.10, -0.84) * CFrame.Angles(math.rad(8), 0, 0), C_CRIMSON, Enum.Material.Metal, nil)
		gPart("MagLower", Vector3.new(0.19, 0.58, 0.36), CFrame.new(0, -0.60, -0.98) * CFrame.Angles(math.rad(22), 0, 0), C_CRIMSON_DARK, Enum.Material.Metal, nil)
		gPart("MagRibA", Vector3.new(0.215, 0.46, 0.06), CFrame.new(0, -0.56, -0.96) * CFrame.Angles(math.rad(22), 0, 0), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("MagGoldBumper", Vector3.new(0.225, 0.11, 0.41), CFrame.new(0, -0.88, -1.10) * CFrame.Angles(math.rad(22), 0, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)

		-- Sculpted Vented M-LOK Dragon Handguard + Foregrip + Segmented Gold Rail
		gPart("HandguardCore", Vector3.new(0.26, 0.32, 1.56), CFrame.new(0, 0.55, -1.96), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("HandguardTopRidge", Vector3.new(0.18, 0.06, 1.56), CFrame.new(0, 0.72, -1.96), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("HandguardBotRail", Vector3.new(0.16, 0.05, 1.48), CFrame.new(0, 0.37, -1.96), C_DARK_STEEL, Enum.Material.Metal, nil)
		for i = 0, 3 do
			local vz = -1.36 - i * 0.36
			gPart("VentSlot_" .. i, Vector3.new(0.285, 0.085, 0.22), CFrame.new(0, 0.56, vz), C_BORE, Enum.Material.Metal, nil)
			gPart("DragonScaleTrim_" .. i, Vector3.new(0.28, 0.032, 0.26), CFrame.new(0, 0.64, vz), C_GOLD, Enum.Material.Metal, nil)
		end
		gWedge("HandguardNoseTop", Vector3.new(0.24, 0.14, 0.22), CFrame.new(0, 0.64, -2.84), C_CRIMSON, Enum.Material.Metal)
		gPart("AFGMain", Vector3.new(0.17, 0.16, 0.48), CFrame.new(0, 0.28, -1.92) * CFrame.Angles(math.rad(22), 0, 0), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		gPart("AFGStop", Vector3.new(0.18, 0.24, 0.10), CFrame.new(0, 0.24, -2.20) * CFrame.Angles(math.rad(-14), 0, 0), C_CRIMSON, Enum.Material.Metal, nil)
		addSegmentedRail(0.75, 0.14, -2.50, C_GUNMETAL, C_GOLD)

		-- Fluted 24K Gold Barrel + 2-Port Dragon Compensator
		gPart("GasBlock", Vector3.new(0.19, 0.24, 0.24), CFrame.new(0, 0.60, -2.86), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("GoldBarrel", Vector3.new(1.16, 0.155, 0.155), CFrame.new(0, 0.56, -3.28) * CFrame.Angles(0, math.rad(90), 0), C_GOLD_BRIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BarrelCollar", Vector3.new(0.12, 0.20, 0.20), CFrame.new(0, 0.56, -3.62) * CFrame.Angles(0, math.rad(90), 0), C_GUNMETAL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BrakeCore", Vector3.new(0.24, 0.21, 0.44), CFrame.new(0, 0.56, -3.96), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("BrakePort1", Vector3.new(0.26, 0.11, 0.10), CFrame.new(0, 0.56, -3.86), C_BORE, Enum.Material.Metal, nil)
		gPart("BrakePort2", Vector3.new(0.26, 0.11, 0.10), CFrame.new(0, 0.56, -4.04), C_BORE, Enum.Material.Metal, nil)
		gPart("BrakeGoldRim", Vector3.new(0.255, 0.225, 0.06), CFrame.new(0, 0.56, -4.16), C_GOLD, Enum.Material.Metal, nil)
		addOpenHoloSight(-0.44, 0.79, C_GUNMETAL, C_CRIMSON, C_GOLD, Color3.fromRGB(255, 62, 78))
		addMuzzleEnd(0.56, -4.19, 0.13)
		return
	end

	-- =========================================================================
	-- 10. SHADOW .308 SNIPER (Precision Bolt Rifle — Full-Screen Scope)
	-- =========================================================================
	if weaponId == "ShadowSniper" then
		addErgonomicGrip(C_POLYMER, C_DARK_STEEL, C_BRUSHED_STEEL, C_CHROME)
		-- Precision Skeletonized Sniper Stock + Cheek Riser + Rear Monopod
		gPart("StockUpperBar", Vector3.new(0.22, 0.18, 1.40), CFrame.new(0, 0.48, 0.88), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		gPart("StockLowerStrut", Vector3.new(0.18, 0.13, 1.18), CFrame.new(0, 0.20, 0.88) * CFrame.Angles(math.rad(-10), 0, 0), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("StockCheekRiser", Vector3.new(0.26, 0.15, 0.64), CFrame.new(0, 0.64, 0.90), C_DARK_STEEL, Enum.Material.SmoothPlastic, nil)
		gPart("StockButtPad", Vector3.new(0.25, 0.60, 0.14), CFrame.new(0, 0.34, 1.58), C_POLYMER, Enum.Material.SmoothPlastic, nil)
		gPart("StockMonopod", Vector3.new(0.26, 0.10, 0.10), CFrame.new(0, 0.02, 1.38) * CFrame.Angles(0, 0, math.rad(90)), C_BRUSHED_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)

		-- Long Beveled Chassis + Forend Vents + Box Mag + Bolt Action Handle + Folded Bipod
		gPart("ChassisBody", Vector3.new(0.28, 0.40, 2.34), CFrame.new(0, 0.52, -0.84), C_DARK_STEEL, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.04, 0.13, 0.42), CFrame.new(0.138, 0.58, -0.44), C_CHROME, Enum.Material.Metal, nil)
		for v = 0, 3 do
			gPart("ForendVent_" .. v, Vector3.new(0.30, 0.08, 0.20), CFrame.new(0, 0.54, -1.04 - v * 0.30), C_BORE, Enum.Material.Metal, nil)
		end
		gWedge("ChassisNose", Vector3.new(0.26, 0.18, 0.24), CFrame.new(0, 0.44, -2.12) * CFrame.Angles(0, 0, math.rad(180)), C_GUNMETAL, Enum.Material.Metal)
		gPart("BoxMag", Vector3.new(0.22, 0.62, 0.46), CFrame.new(0, 0.04, -0.78), C_BRUSHED_STEEL, Enum.Material.Metal, nil)
		gPart("BoxMagBase", Vector3.new(0.24, 0.08, 0.50), CFrame.new(0, -0.28, -0.78), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("BoltStem", Vector3.new(0.26, 0.065, 0.065), CFrame.new(0.22, 0.58, -0.18), C_CHROME, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BoltKnob", Vector3.new(0.12, 0.12, 0.12), CFrame.new(0.36, 0.56, -0.18), C_GOLD, Enum.Material.Metal, Enum.PartType.Ball)
		-- Folded Twin Tactical Bipod Legs
		gPart("BipodMount", Vector3.new(0.24, 0.12, 0.22), CFrame.new(0, 0.28, -1.86), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("BipodLegL", Vector3.new(0.92, 0.075, 0.075), CFrame.new(-0.18, 0.24, -2.30) * CFrame.Angles(0, math.rad(90), math.rad(6)), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BipodLegR", Vector3.new(0.92, 0.075, 0.075), CFrame.new(0.18, 0.24, -2.30) * CFrame.Angles(0, math.rad(90), math.rad(6)), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)

		-- Segmented Rail + Detailed High-Power Sniper Optic (Eyepiece, Turrets, Sunshade, Tinted Glass Lens!)
		addSegmentedRail(0.73, 0.16, -1.88, C_GUNMETAL, C_DARK_STEEL)
		gPart("ScopeRingRear", Vector3.new(0.24, 0.26, 0.12), CFrame.new(0, 0.86, -0.26), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("ScopeRingFront", Vector3.new(0.24, 0.26, 0.12), CFrame.new(0, 0.86, -0.96), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("ScopeEyepiece", Vector3.new(0.34, 0.28, 0.28), CFrame.new(0, 0.98, 0.14) * CFrame.Angles(0, math.rad(90), 0), C_POLYMER, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("ScopeTube", Vector3.new(1.38, 0.20, 0.20), CFrame.new(0, 0.98, -0.62) * CFrame.Angles(0, math.rad(90), 0), C_GUNMETAL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("ScopeTurretTop", Vector3.new(0.11, 0.12, 0.12), CFrame.new(0, 1.12, -0.62) * CFrame.Angles(0, 0, math.rad(90)), C_GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("ScopeTurretSide", Vector3.new(0.10, 0.11, 0.11), CFrame.new(0.14, 0.98, -0.62), C_GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("ScopeBell", Vector3.new(0.42, 0.32, 0.32), CFrame.new(0, 0.98, -1.46) * CFrame.Angles(0, math.rad(90), 0), C_GUNMETAL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("ScopeGoldRing", Vector3.new(0.06, 0.34, 0.34), CFrame.new(0, 0.98, -1.64) * CFrame.Angles(0, math.rad(90), 0), C_GOLD_BRIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("ScopeLens", Vector3.new(0.04, 0.27, 0.27), CFrame.new(0, 0.98, -1.68) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(56, 178, 242), Enum.Material.Glass, Enum.PartType.Cylinder, 0.25)

		-- Free-Floating Long Fluted Barrel + 3-Chamber Barrett-Style Wedge Muzzle Brake
		gPart("LongBarrel", Vector3.new(2.26, 0.17, 0.17), CFrame.new(0, 0.58, -3.02) * CFrame.Angles(0, math.rad(90), 0), C_BRUSHED_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("MuzzleBrake", Vector3.new(0.30, 0.24, 0.52), CFrame.new(0, 0.58, -4.30), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("BrakeBaffle1", Vector3.new(0.32, 0.12, 0.10), CFrame.new(0, 0.58, -4.16), C_BORE, Enum.Material.Metal, nil)
		gPart("BrakeBaffle2", Vector3.new(0.32, 0.12, 0.10), CFrame.new(0, 0.58, -4.32), C_BORE, Enum.Material.Metal, nil)
		gPart("BrakeBaffle3", Vector3.new(0.32, 0.12, 0.10), CFrame.new(0, 0.58, -4.46), C_BORE, Enum.Material.Metal, nil)
		addMuzzleEnd(0.58, -4.57, 0.14)
		return
	end

	-- =========================================================================
	-- 11. PHANTOM .308 ASSASSIN RIFLE (Mythic Stealth Anti-Armor — Full-Screen Scope)
	-- =========================================================================
	if weaponId == "PhantomAssassinRifle" then
		addErgonomicGrip(C_POLYMER, C_CRIMSON_DARK, C_CRIMSON, C_CRIMSON)
		-- Distinct Stealth Carbon Thumbhole Stock + Crimson Cheek Rest
		gPart("StockStealthTop", Vector3.new(0.24, 0.22, 1.44), CFrame.new(0, 0.48, 0.90), C_POLYMER, Enum.Material.Metal, nil)
		gWedge("StockCrimsonCheek", Vector3.new(0.25, 0.14, 0.68), CFrame.new(0, 0.64, 0.92), C_CRIMSON, Enum.Material.Metal)
		gPart("StockThumbholeBar", Vector3.new(0.18, 0.14, 1.24), CFrame.new(0, 0.16, 0.90) * CFrame.Angles(math.rad(-12), 0, 0), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("StockButtPad", Vector3.new(0.26, 0.64, 0.14), CFrame.new(0, 0.34, 1.62), C_POLYMER, Enum.Material.SmoothPlastic, nil)

		-- Angular Faceted Stealth Chassis + Glowing Crimson Energy Veins + Rangefinder Laser!
		gPart("ChassisBody", Vector3.new(0.29, 0.44, 2.38), CFrame.new(0, 0.52, -0.86), C_POLYMER, Enum.Material.Metal, nil)
		gPart("OxbloodArmor", Vector3.new(0.31, 0.12, 1.72), CFrame.new(0, 0.58, -0.82), C_CRIMSON_DARK, Enum.Material.Metal, nil)
		gPart("SightDotStealthVein", Vector3.new(0.32, 0.025, 1.45), CFrame.new(0, 0.58, -0.84), Color3.fromRGB(255, 52, 74), Enum.Material.Neon, nil)
		gPart("EjectionPort", Vector3.new(0.04, 0.12, 0.40), CFrame.new(0.144, 0.58, -0.44), C_BRUSHED_STEEL, Enum.Material.Metal, nil)
		gPart("BoltKnob", Vector3.new(0.28, 0.08, 0.08), CFrame.new(0.24, 0.58, -0.18), C_CRIMSON, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BoxMag", Vector3.new(0.22, 0.68, 0.48), CFrame.new(0, 0.02, -0.82) * CFrame.Angles(math.rad(6), 0, 0), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("MagCrimsonPlate", Vector3.new(0.245, 0.09, 0.52), CFrame.new(0, -0.32, -0.86) * CFrame.Angles(math.rad(6), 0, 0), C_CRIMSON, Enum.Material.Metal, nil)
		-- Side Tactical Rangefinder Laser + Folded Carbon Bipod
		gPart("LaserModule", Vector3.new(0.12, 0.13, 0.46), CFrame.new(0.19, 0.54, -1.68), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("SightDotLaserEmitter", Vector3.new(0.05, 0.05, 0.04), CFrame.new(0.20, 0.54, -1.92), Color3.fromRGB(255, 42, 62), Enum.Material.Neon, nil)
		gPart("BipodLegL", Vector3.new(0.96, 0.07, 0.07), CFrame.new(-0.18, 0.24, -2.30) * CFrame.Angles(0, math.rad(90), math.rad(6)), C_POLYMER, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("BipodLegR", Vector3.new(0.96, 0.07, 0.07), CFrame.new(0.18, 0.24, -2.30) * CFrame.Angles(0, math.rad(90), math.rad(6)), C_POLYMER, Enum.Material.Metal, Enum.PartType.Cylinder)

		-- Digital Shrouded Assassin Optic
		addSegmentedRail(0.74, 0.16, -1.94, C_POLYMER, C_CRIMSON_DARK)
		gPart("ScopeMount", Vector3.new(0.24, 0.22, 0.96), CFrame.new(0, 0.86, -0.62), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("ScopeHousing", Vector3.new(0.30, 0.30, 1.56), CFrame.new(0, 1.02, -0.66), C_POLYMER, Enum.Material.Metal, nil)
		gPart("ScopeHoodFront", Vector3.new(0.34, 0.34, 0.38), CFrame.new(0, 1.02, -1.52), C_CRIMSON, Enum.Material.Metal, nil)
		gPart("ScopeLens", Vector3.new(0.26, 0.26, 0.04), CFrame.new(0, 1.02, -1.72), Color3.fromRGB(255, 62, 86), Enum.Material.Glass, nil, 0.28)
		gPart("ScopeTurretTop", Vector3.new(0.12, 0.08, 0.18), CFrame.new(0, 1.20, -0.66), C_CRIMSON, Enum.Material.Metal, nil)

		-- Heavy Integral Fluted Suppressor Shroud + Crimson Cooling Collars!
		gPart("SuppressedBarrel", Vector3.new(2.58, 0.26, 0.26), CFrame.new(0, 0.58, -3.22) * CFrame.Angles(0, math.rad(90), 0), C_POLYMER, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("SuppressorTopRib", Vector3.new(0.12, 0.08, 2.30), CFrame.new(0, 0.72, -3.14), C_GUNMETAL, Enum.Material.Metal, nil)
		for r = 0, 3 do
			gPart("SuppressorRing_" .. r, Vector3.new(0.06, 0.285, 0.285), CFrame.new(0, 0.58, -2.35 - r * 0.55) * CFrame.Angles(0, math.rad(90), 0), C_CRIMSON, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		addMuzzleEnd(0.58, -4.52, 0.15)
		return
	end

	-- =========================================================================
	-- 12. ENFORCER HEAVY PISTOL (SilencedDeagle — Sightline Y = 0.875)
	-- =========================================================================
	if weaponId == "SilencedDeagle" then
		addErgonomicGrip(C_POLYMER, C_DARK_STEEL, C_CHROME, C_CHROME)
		-- Heavy Matte Lower Frame + Iconic Desert Eagle Angled Nose Wedge + Under-Barrel Cyan Laser!
		gPart("LowerFrame", Vector3.new(0.24, 0.21, 1.56), CFrame.new(0, 0.42, -0.54), C_GUNMETAL, Enum.Material.Metal, nil)
		gWedge("DeagleChinWedge", Vector3.new(0.23, 0.16, 0.34), CFrame.new(0, 0.40, -1.42) * CFrame.Angles(0, 0, math.rad(180)), C_DARK_STEEL, Enum.Material.Metal)
		gPart("UnderLaser", Vector3.new(0.19, 0.15, 0.54), CFrame.new(0, 0.25, -1.02), C_POLYMER, Enum.Material.Metal, nil)
		gPart("SightDotCyanLaser", Vector3.new(0.06, 0.06, 0.04), CFrame.new(0, 0.25, -1.30), Color3.fromRGB(58, 214, 255), Enum.Material.Neon, nil)

		-- Sculpted Heavy Chrome Slide + Top Bevel + 4 Rear Serrations + EjectionPort + Spur Hammer
		gPart("HeavySlide", Vector3.new(0.26, 0.30, 1.66), CFrame.new(0, 0.64, -0.56), C_CHROME, Enum.Material.Metal, nil)
		gPart("SlideTopBevel", Vector3.new(0.19, 0.045, 1.62), CFrame.new(0, 0.80, -0.56), C_BRUSHED_STEEL, Enum.Material.Metal, nil)
		gPart("EjectionPort", Vector3.new(0.04, 0.14, 0.40), CFrame.new(0.128, 0.68, -0.36), C_GUNMETAL, Enum.Material.Metal, nil)
		for s = 0, 3 do
			gPart("SlideSerr_" .. s, Vector3.new(0.275, 0.20, 0.04), CFrame.new(0, 0.64, 0.12 - s * 0.09), C_DARK_STEEL, Enum.Material.Metal, nil)
		end
		gPart("Hammer", Vector3.new(0.08, 0.15, 0.13), CFrame.new(0, 0.64, 0.29) * CFrame.Angles(math.rad(-26), 0, 0), C_DARK_STEEL, Enum.Material.Metal, nil)

		-- Ribbed Suppressor + Threaded Chrome Collar
		gPart("SuppressorCollar", Vector3.new(0.14, 0.25, 0.25), CFrame.new(0, 0.63, -1.46) * CFrame.Angles(0, math.rad(90), 0), C_BRUSHED_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		gPart("Suppressor", Vector3.new(0.96, 0.215, 0.215), CFrame.new(0, 0.63, -1.96) * CFrame.Angles(0, math.rad(90), 0), C_POLYMER, Enum.Material.Metal, Enum.PartType.Cylinder)
		for r = 0, 2 do
			gPart("SuppFlute_" .. r, Vector3.new(0.045, 0.23, 0.23), CFrame.new(0, 0.63, -1.72 - r * 0.24) * CFrame.Angles(0, math.rad(90), 0), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		addOpenIronSights(0.82, 0.20, -1.32, C_GUNMETAL, Color3.fromRGB(100, 212, 255), Color3.fromRGB(58, 206, 255))
		addMuzzleEnd(0.63, -2.45, 0.13)
		return
	end

	-- =========================================================================
	-- 13. GOLDEN EMPEROR PISTOL (Mythic 24K Luxury 2011 — Sightline Y = 0.815)
	-- =========================================================================
	if weaponId == "GoldenEmperorPistol" then
		-- Pearl-Ivory Grip + Gold Inlay Medallions + Flared Gold Competition Magwell + Gold Trigger
		addErgonomicGrip(C_IVORY, C_GOLD, C_GOLD_BRIGHT, C_GOLD_BRIGHT)
		gPart("GripMagwellFlare", Vector3.new(0.28, 0.08, 0.42), CFrame.new(0, -0.38, 0.18) * CFrame.Angles(math.rad(-16), 0, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)

		-- Obsidian Lower Frame + Gold Rail Pins
		gPart("LowerFrame", Vector3.new(0.23, 0.20, 1.48), CFrame.new(0, 0.41, -0.50), C_GUNMETAL, Enum.Material.Metal, nil)
		gPart("FrameGoldPin", Vector3.new(0.255, 0.05, 0.56), CFrame.new(0, 0.41, -0.82), C_GOLD, Enum.Material.Metal, nil)

		-- Sculpted 24K Gold Slide + Dark Engraved Lightening Cuts + Chrome EjectionPort + Gold Hammer
		gPart("GoldSlide", Vector3.new(0.25, 0.27, 1.54), CFrame.new(0, 0.62, -0.50), C_GOLD_BRIGHT, Enum.Material.Metal, nil)
		gPart("SlideEngraveStripe", Vector3.new(0.265, 0.055, 1.18), CFrame.new(0, 0.62, -0.56), C_GUNMETAL, Enum.Material.Metal, nil)
		for s = 0, 3 do
			gPart("SlideSerr_" .. s, Vector3.new(0.268, 0.17, 0.036), CFrame.new(0, 0.62, 0.14 - s * 0.085), C_GUNMETAL, Enum.Material.Metal, nil)
		end
		gPart("EjectionPort", Vector3.new(0.04, 0.12, 0.36), CFrame.new(0.124, 0.66, -0.34), C_CHROME, Enum.Material.Metal, nil)
		gPart("Hammer", Vector3.new(0.08, 0.15, 0.13), CFrame.new(0, 0.63, 0.30) * CFrame.Angles(math.rad(-26), 0, 0), C_GOLD_BRIGHT, Enum.Material.Metal, nil)

		-- Extended Multi-Port Gold Competition Compensator + Angled Wedge Nose!
		gPart("Compensator", Vector3.new(0.245, 0.26, 0.46), CFrame.new(0, 0.61, -1.48), C_GOLD, Enum.Material.Metal, nil)
		gPart("CompPortTop1", Vector3.new(0.14, 0.05, 0.10), CFrame.new(0, 0.74, -1.38), C_BORE, Enum.Material.Metal, nil)
		gPart("CompPortTop2", Vector3.new(0.14, 0.05, 0.10), CFrame.new(0, 0.74, -1.54), C_BORE, Enum.Material.Metal, nil)
		gPart("CompPortSide", Vector3.new(0.265, 0.10, 0.14), CFrame.new(0, 0.62, -1.48), C_BORE, Enum.Material.Metal, nil)
		gWedge("CompChinWedge", Vector3.new(0.23, 0.14, 0.28), CFrame.new(0, 0.42, -1.40) * CFrame.Angles(0, 0, math.rad(180)), C_GUNMETAL, Enum.Material.Metal)
		addOpenIronSights(0.76, 0.18, -1.62, C_GUNMETAL, Color3.fromRGB(255, 224, 102), Color3.fromRGB(255, 238, 128))
		addMuzzleEnd(0.61, -1.72, 0.13)
		return
	end

	-- =========================================================================
	-- 14. STREET PISTOL (Default 9mm Tactical Sidearm — Sightline Y = 0.815)
	-- =========================================================================
	addErgonomicGrip(C_POLYMER, C_DARK_STEEL, C_DARK_STEEL, C_BRUSHED_STEEL)
	gPart("LowerFrame", Vector3.new(0.22, 0.19, 1.36), CFrame.new(0, 0.40, -0.45), C_POLYMER, Enum.Material.SmoothPlastic, nil)
	gPart("UnderRail", Vector3.new(0.18, 0.055, 0.48), CFrame.new(0, 0.29, -0.84), C_GUNMETAL, Enum.Material.Metal, nil)
	gPart("Slide", Vector3.new(0.24, 0.26, 1.44), CFrame.new(0, 0.60, -0.45), C_BRUSHED_STEEL, Enum.Material.Metal, nil)
	gPart("SlideTopChamfer", Vector3.new(0.18, 0.038, 1.40), CFrame.new(0, 0.74, -0.45), C_DARK_STEEL, Enum.Material.Metal, nil)
	gPart("EjectionPort", Vector3.new(0.04, 0.12, 0.34), CFrame.new(0.118, 0.64, -0.34), C_GUNMETAL, Enum.Material.Metal, nil)
	for s = 0, 3 do
		gPart("SlideSerr_" .. s, Vector3.new(0.255, 0.18, 0.036), CFrame.new(0, 0.60, 0.14 - s * 0.085), C_DARK_STEEL, Enum.Material.Metal, nil)
	end
	gPart("SlideRelease", Vector3.new(0.03, 0.045, 0.18), CFrame.new(-0.125, 0.49, -0.26), C_GUNMETAL, Enum.Material.Metal, nil)
	gPart("BarrelCylinder", Vector3.new(0.32, 0.15, 0.15), CFrame.new(0, 0.59, -1.24) * CFrame.Angles(0, math.rad(90), 0), C_DARK_STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
	addOpenIronSights(0.76, 0.18, -1.10, C_GUNMETAL, Color3.fromRGB(110, 240, 148), Color3.fromRGB(255, 220, 72))
	addMuzzleEnd(0.59, -1.40, 0.11)
end

-- Populates a live Roblox Tool with an invisible axis-aligned Handle and all welded stylized weapon parts.
-- Returns the Handle BasePart (and sets exact Tool.Grip per weapon class).
function WeaponModelBuilder.PopulateTool(tool: Tool, weaponId: string): BasePart
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.CanCollide = false
	handle.CanTouch = false
	handle.CanQuery = false
	handle.Massless = true
	handle.TopSurface = Enum.SurfaceType.Smooth
	handle.BottomSurface = Enum.SurfaceType.Smooth
	handle.Transparency = 1 -- Visible ergonomic tilted grip / shaft is built around this exact anchor!

	if weaponId == "GoldenSpatula" then
		handle.Size = Vector3.new(0.28, 2.40, 0.28)
		tool.Grip = CFrame.new(0, -1.2, 0) * CFrame.Angles(math.rad(-15), 0, 0)
	elseif weaponId == "MafiaKnife" then
		handle.Size = Vector3.new(0.24, 0.90, 0.28)
		tool.Grip = CFrame.new(0, 0.04, 0) * CFrame.Angles(math.rad(-14), 0, 0)
	elseif weaponId == "SamuraiKatana" then
		handle.Size = Vector3.new(0.24, 1.38, 0.28)
		tool.Grip = CFrame.new(0, 0.24, 0) * CFrame.Angles(math.rad(-10), 0, 0)
	else
		handle.Size = Vector3.new(0.22, 0.80, 0.32)
		tool.Grip = CFrame.new(0, -0.25, 0.15)
	end
	handle.Parent = tool

	local function weldToHandle(p: BasePart, relCF: CFrame): ()
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.CFrame = handle.CFrame * relCF
		p.Parent = tool
		local w = Instance.new("WeldConstraint")
		w.Part0 = handle
		w.Part1 = p
		w.Parent = p
	end

	local function gPart(
		name: string,
		sz: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		shape: Enum.PartType?,
		transparency: number?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = sz
		p.Color = col
		p.Material = mat
		if shape then
			p.Shape = shape
		end
		if transparency then
			p.Transparency = transparency
		end
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		weldToHandle(p, relCF)
		return p
	end

	local function gWedge(name: string, sz: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material): WedgePart
		local w = Instance.new("WedgePart")
		w.Name = name
		w.Size = sz
		w.Color = col
		w.Material = mat
		weldToHandle(w, relCF)
		return w
	end

	buildWeaponGeometry(weaponId, gPart, gWedge)
	return handle
end

-- Builds a 1:1 anchored Model for ViewportFrame UI thumbnails (ModelPreviewHelper) or World Displays!
-- Note: Lays MafiaKnife & SamuraiKatana horizontally along -Z so ModelPreviewHelper's "Weapon" camera
-- frames their full blade length across the UI card identically to firearms.
function WeaponModelBuilder.BuildPreviewModel(weaponId: string, keepUprightMelee: boolean?): Model
	local mdl = Instance.new("Model")
	mdl.Name = "Preview_" .. weaponId

	-- World-axis-aligned invisible PrimaryPart ensures Model:GetBoundingBox() is always world-aligned
	-- (never skewed by tilted pistol grips, cylinders, or horizontal blade rotations) while ignored by visible bounds.
	local previewRoot = Instance.new("Part")
	previewRoot.Name = "PreviewRoot"
	previewRoot.Size = Vector3.new(0.01, 0.01, 0.01)
	previewRoot.Transparency = 1
	previewRoot.Anchored = true
	previewRoot.CanCollide = false
	previewRoot.CanTouch = false
	previewRoot.CanQuery = false
	previewRoot.CastShadow = false
	previewRoot.CFrame = CFrame.new()
	previewRoot.Parent = mdl
	mdl.PrimaryPart = previewRoot

	local rootCF = CFrame.new()
	if not keepUprightMelee and (weaponId == "MafiaKnife" or weaponId == "SamuraiKatana") then
		-- Right-handed orthonormal basis: tool +Y (blade) -> -Z, tool -Z (curve/edge) -> +Y (UP!), tool -X -> +X (camera!)
		rootCF = CFrame.fromMatrix(Vector3.zero, Vector3.new(-1, 0, 0), Vector3.new(0, 0, -1), Vector3.new(0, -1, 0))
	end

	local function gPart(
		name: string,
		sz: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		shape: Enum.PartType?,
		transparency: number?
	): Part
		-- Skip invisible anchor parts (e.g. MuzzleTip anchor) so ViewportFrame GetBoundingBox stays razor-tight
		if transparency and transparency >= 0.99 then
			local dummy = Instance.new("Part")
			dummy.Name = name
			dummy.Transparency = 1
			return dummy
		end
		local p = Instance.new("Part")
		p.Name = name
		p.Size = sz
		p.Color = col
		p.Material = mat
		if shape then
			p.Shape = shape
		end
		if transparency then
			p.Transparency = transparency
		end
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.CFrame = rootCF * relCF
		p.Parent = mdl
		return p
	end

	local function gWedge(name: string, sz: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material): WedgePart
		local w = Instance.new("WedgePart")
		w.Name = name
		w.Size = sz
		w.Color = col
		w.Material = mat
		w.Anchored = true
		w.CanCollide = false
		w.CanTouch = false
		w.CanQuery = false
		w.CastShadow = false
		w.CFrame = rootCF * relCF
		w.Parent = mdl
		return w
	end

	buildWeaponGeometry(weaponId, gPart, gWedge)
	return mdl
end

return WeaponModelBuilder
