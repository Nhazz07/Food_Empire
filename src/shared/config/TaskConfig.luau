--!strict

-- TaskConfig:
-- Standalone Random & Daily Task Board configuration (completely separate from Syndicate Ops!).
-- Defines 10 distinct gameplay task categories with level-scaled goals, Gold/Rep/EXP payouts,
-- Daily Bonus Chest scaling, and UI category accents matching the Noir Syndicate Bistro theme.

export type TaskKind =
	"ServeCustomers"
	| "KillHostiles"
	| "CaptureTurf"
	| "DefendRaid"
	| "RaidSupply"
	| "ExpressRun"
	| "CookSpecialty"
	| "StockWarehouse"
	| "UpgradeEmpire"
	| "BossTakedown"

export type TaskCategory = "Kitchen" | "Combat" | "Turf" | "Hustle"

export type TaskTemplate = {
	Id: string,
	Kind: TaskKind,
	Category: TaskCategory,
	Title: string,
	ActionVerb: string, -- Used to format dynamic scaled descriptions, e.g. "Serve %d restaurant guests"
	BaseGoal: number,
	GoalPer3Levels: number, -- Extra goal added every 3 player levels
	MaxGoal: number,
	MinLevel: number,
	BaseGold: number,
	BaseRep: number,
	BaseExp: number,
	AccentColor: Color3,
}

export type ActiveTaskEntry = {
	Id: string,
	TemplateId: string,
	Kind: TaskKind,
	Category: TaskCategory,
	Title: string,
	Description: string,
	Progress: number,
	Goal: number,
	RewardGold: number,
	RewardRep: number,
	RewardExp: number,
	Claimed: boolean,
	CooldownUntil: number?, -- Unix timestamp when a claimed Random Task slot refreshes (30m cooldown)
}

export type PersistedTaskBoard = {
	DayKey: number,
	DailyTasks: { ActiveTaskEntry },
	DailyBonusClaimed: boolean,
	RandomTasks: { ActiveTaskEntry },
	TotalCompleted: number,
}

local TaskConfig = {}

TaskConfig.DAILY_TASK_COUNT = 4
TaskConfig.RANDOM_TASK_COUNT = 3
TaskConfig.RANDOM_TASK_COOLDOWN_SECONDS = 1800 -- 30-minute recharge per claimed Random Task slot
TaskConfig.REROLL_COOLDOWN_SECONDS = 45

TaskConfig.CATEGORY_COLORS = {
	Kitchen = Color3.fromRGB(242, 188, 72),
	Combat = Color3.fromRGB(228, 72, 84),
	Turf = Color3.fromRGB(162, 98, 246),
	Hustle = Color3.fromRGB(56, 198, 138),
} :: { [TaskCategory]: Color3 }

TaskConfig.CATEGORY_LABELS = {
	Kitchen = "BISTRO",
	Combat = "COMBAT",
	Turf = "TURF WAR",
	Hustle = "HUSTLE",
} :: { [TaskCategory]: string }

TaskConfig.TEMPLATES = {
	-- KITCHEN / BISTRO TASKS
	{
		Id = "ServeCustomers_Main",
		Kind = "ServeCustomers",
		Category = "Kitchen",
		Title = "DINNER RUSH",
		ActionVerb = "Serve %d dishes to dining customers",
		BaseGoal = 4,
		GoalPer3Levels = 2,
		MaxGoal = 24,
		MinLevel = 1,
		BaseGold = 210,
		BaseRep = 28,
		BaseExp = 55,
		AccentColor = Color3.fromRGB(242, 188, 72),
	},
	{
		Id = "CookSpecialty_Main",
		Kind = "CookSpecialty",
		Category = "Kitchen",
		Title = "CHEF'S SIGNATURE",
		ActionVerb = "Serve %d specialty platters (Sushi, Steak, Crab, or Tuna)",
		BaseGoal = 2,
		GoalPer3Levels = 1,
		MaxGoal = 9,
		MinLevel = 2,
		BaseGold = 310,
		BaseRep = 42,
		BaseExp = 75,
		AccentColor = Color3.fromRGB(246, 166, 56),
	},
	{
		Id = "StockWarehouse_Main",
		Kind = "StockWarehouse",
		Category = "Hustle",
		Title = "FRESH INVENTORY",
		ActionVerb = "Store %d ingredients in your Warehouses",
		BaseGoal = 15,
		GoalPer3Levels = 8,
		MaxGoal = 95,
		MinLevel = 1,
		BaseGold = 230,
		BaseRep = 30,
		BaseExp = 60,
		AccentColor = Color3.fromRGB(64, 178, 236),
	},

	-- COMBAT TASKS
	{
		Id = "KillHostiles_Main",
		Kind = "KillHostiles",
		Category = "Combat",
		Title = "STREET SWEEP",
		ActionVerb = "Eliminate %d hostile Mafia, Rival, or Turf NPCs",
		BaseGoal = 4,
		GoalPer3Levels = 2,
		MaxGoal = 20,
		MinLevel = 1,
		BaseGold = 290,
		BaseRep = 42,
		BaseExp = 75,
		AccentColor = Color3.fromRGB(228, 72, 84),
	},
	{
		Id = "BossTakedown_Main",
		Kind = "BossTakedown",
		Category = "Combat",
		Title = "HEADHUNTING",
		ActionVerb = "Defeat %d Mafia Bosses, Warlords, or Elite Leaders",
		BaseGoal = 1,
		GoalPer3Levels = 0,
		MaxGoal = 3,
		MinLevel = 2,
		BaseGold = 460,
		BaseRep = 65,
		BaseExp = 110,
		AccentColor = Color3.fromRGB(242, 62, 78),
	},

	-- TURF & RAID DEFENSE TASKS
	{
		Id = "CaptureTurf_Main",
		Kind = "CaptureTurf",
		Category = "Turf",
		Title = "BLOCK TAKEOVER",
		ActionVerb = "Capture %d Urban Turf Block(s) or Outpost(s)",
		BaseGoal = 1,
		GoalPer3Levels = 1,
		MaxGoal = 5,
		MinLevel = 1,
		BaseGold = 340,
		BaseRep = 52,
		BaseExp = 90,
		AccentColor = Color3.fromRGB(162, 98, 246),
	},
	{
		Id = "DefendRaid_Main",
		Kind = "DefendRaid",
		Category = "Turf",
		Title = "HOLD THE LINE",
		ActionVerb = "Repel %d Night Mafia Raid, Turf Raid, or Bistro Shakedown",
		BaseGoal = 1,
		GoalPer3Levels = 0,
		MaxGoal = 3,
		MinLevel = 1,
		BaseGold = 420,
		BaseRep = 60,
		BaseExp = 105,
		AccentColor = Color3.fromRGB(196, 86, 248),
	},

	-- CITY HUSTLE & LOGISTICS TASKS
	{
		Id = "RaidSupply_Main",
		Kind = "RaidSupply",
		Category = "Hustle",
		Title = "CONTRABAND HEIST",
		ActionVerb = "Steal %d Mafia Shipment(s) or crack a Supply Vault",
		BaseGoal = 1,
		GoalPer3Levels = 1,
		MaxGoal = 4,
		MinLevel = 1,
		BaseGold = 310,
		BaseRep = 46,
		BaseExp = 80,
		AccentColor = Color3.fromRGB(56, 198, 138),
	},
	{
		Id = "ExpressRun_Main",
		Kind = "ExpressRun",
		Category = "Hustle",
		Title = "HOT DELIVERY",
		ActionVerb = "Complete %d Express Delivery run(s)",
		BaseGoal = 1,
		GoalPer3Levels = 1,
		MaxGoal = 4,
		MinLevel = 1,
		BaseGold = 270,
		BaseRep = 38,
		BaseExp = 70,
		AccentColor = Color3.fromRGB(48, 208, 128),
	},
	{
		Id = "UpgradeEmpire_Main",
		Kind = "UpgradeEmpire",
		Category = "Kitchen",
		Title = "GROWING EMPIRE",
		ActionVerb = "Hire %d staff member(s) or upgrade HQ / Warehouse / Defenses",
		BaseGoal = 1,
		GoalPer3Levels = 0,
		MaxGoal = 3,
		MinLevel = 1,
		BaseGold = 260,
		BaseRep = 35,
		BaseExp = 65,
		AccentColor = Color3.fromRGB(238, 196, 82),
	},
} :: { TaskTemplate }

TaskConfig.BY_ID = {} :: { [string]: TaskTemplate }
for _, tpl in ipairs(TaskConfig.TEMPLATES) do
	TaskConfig.BY_ID[tpl.Id] = tpl
end

function TaskConfig.ComputeScaledValues(tpl: TaskTemplate, playerLevel: number, isDaily: boolean): (number, number, number, number)
	local lv = math.max(1, math.floor(playerLevel))
	local tiers = math.floor((lv - 1) / 3)
	local rawGoal = tpl.BaseGoal + tiers * tpl.GoalPer3Levels

	if isDaily then
		-- Daily Jobs: noticeably tougher objectives in exchange for much bigger rewards!
		if tpl.BaseGoal >= 2 then
			rawGoal = math.ceil(rawGoal * 1.55)
		else
			rawGoal = rawGoal + 1
		end
	end
	local goal = math.clamp(rawGoal, 1, tpl.MaxGoal)

	-- Random Tasks = small-to-medium quick payouts (0.72x); Daily Jobs = big high-value payouts (2.25x)!
	local levelMult = math.min(3.5, 1.0 + (lv - 1) * 0.14)
	local tierMult = if isDaily then 2.25 else 0.72
	local mult = levelMult * tierMult
	local gold = math.max(80, math.floor((tpl.BaseGold * mult) / 10 + 0.5) * 10)
	local rep = math.max(10, math.floor(tpl.BaseRep * mult + 0.5))
	local exp = math.max(20, math.floor(tpl.BaseExp * mult + 0.5))
	return goal, gold, rep, exp
end

function TaskConfig.ComputeDailyBonusReward(playerLevel: number): { Gold: number, Rep: number, Exp: number, StockEach: number }
	local lv = math.max(1, math.floor(playerLevel))
	local mult = math.min(3.5, 1.0 + (lv - 1) * 0.16)
	return {
		Gold = math.floor((1500 * mult) / 25 + 0.5) * 25,
		Rep = math.floor(200 * mult + 0.5),
		Exp = math.floor(320 * mult + 0.5),
		StockEach = math.min(28, 12 + math.floor(lv / 2)),
	}
end

return TaskConfig
