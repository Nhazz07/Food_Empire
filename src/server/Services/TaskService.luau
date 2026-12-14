--!strict

-- TaskService:
-- Standalone Random Tasks & Daily Jobs backend (completely separate from Syndicate Ops / SYS!).
--   • 3 Random Tasks (Left Tab): small-to-medium rewards + 30-minute recharge cooldown per claimed slot + 45s Free Reroll
--   • 4 Daily Jobs (Right Tab): tougher objectives + much bigger rewards + Grand Daily Bonus Chest (UTC daily reset)
--   • Live progress tracking across Restaurant serving, Hostile NPC kills, Boss takedowns,
--     Turf capture, Night/Turf Raid defense, Supply/Vault heists, Express Delivery, Warehouse stocking & Upgrades
--   • Full DataStore persistence via PlayerDataService.TaskBoard (including 30m offline cooldown timers!)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TaskConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("TaskConfig")
)
local WarehouseConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("WarehouseConfig")
)
local PlayerDataService = require("./PlayerDataService")
local WarehouseService = require("./WarehouseService")
local CrewService = require("./CrewService")

local TaskService = {}

local isRunning = false
local onChangedCb: ((Player) -> ())? = nil
local lastRerollAt: { [Player]: number } = {}
local lastWarehouseTotal: { [Player]: number } = {}
local suppressStockTrack: { [Player]: boolean } = {}
local unsubWarehouse: (() -> ())? = nil
local cooldownWatcherThread: thread? = nil
local nextInstanceSeq = 0
local conns: { RBXScriptConnection } = {}

local function getUtcDayKey(): number
	return math.floor(os.time() / 86400)
end

local function getSecondsUntilUtcReset(): number
	local now = os.time()
	return math.max(1, 86400 - (now % 86400))
end

local function sendToast(player: Player, msg: string): ()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local ev = if remotes then remotes:FindFirstChild("MilestoneToast") else nil
	if ev and ev:IsA("RemoteEvent") and player.Parent then
		ev:FireClient(player, msg)
	end
end

local function notifyChanged(player: Player): ()
	if onChangedCb and player.Parent then
		onChangedCb(player)
	end
end

function TaskService.SetChangedCallback(cb: (Player) -> ()): ()
	onChangedCb = cb
end

local function createTaskFromTemplate(tpl: TaskConfig.TaskTemplate, playerLevel: number, isDaily: boolean): TaskConfig.ActiveTaskEntry
	nextInstanceSeq += 1
	local goal, gold, rep, exp = TaskConfig.ComputeScaledValues(tpl, playerLevel, isDaily)
	return {
		Id = string.format("%s_%d_%d", if isDaily then "D" else "R", os.time(), nextInstanceSeq),
		TemplateId = tpl.Id,
		Kind = tpl.Kind,
		Category = tpl.Category,
		Title = tpl.Title,
		Description = string.format(tpl.ActionVerb, goal),
		Progress = 0,
		Goal = goal,
		RewardGold = gold,
		RewardRep = rep,
		RewardExp = exp,
		Claimed = false,
		CooldownUntil = nil,
	}
end

local MAX_RESTAURANT_LEVEL = 15
local MAX_DEFENSE_LEVEL = 3
local MAX_COURIERS = 2

-- Counts how many finite HQ / Defense / Warehouse / Staff upgrades remain unmaxed for this player
-- so maxed-out veterans never get soft-locked on "Growing Empire"!
local function countRemainingEmpireUpgrades(player: Player): number
	local prof = PlayerDataService.GetProfile(player)
	local remaining = 0
	remaining += math.max(0, MAX_RESTAURANT_LEVEL - (prof.RestaurantLevel or 1))
	remaining += math.max(0, MAX_DEFENSE_LEVEL - (prof.DefenseLevel or 1))
	remaining += math.max(0, CrewService.GetMaxCrew(player) - (prof.CrewCount or 0))
	remaining += math.max(0, CrewService.MAX_WAITERS - (prof.WaiterCount or 0))
	remaining += math.max(0, MAX_COURIERS - (prof.CourierCount or 0))

	local whSnap = WarehouseService.GetInventorySnapshot(player)
	local levels = if whSnap then whSnap.Levels else nil
	for _, cat in ipairs(WarehouseConfig.Categories) do
		local curLv = if levels then (levels[cat] or 0) else 0
		remaining += math.max(0, WarehouseConfig.MaxLevel - curLv)
	end
	return remaining
end

local function isTemplateEligible(
	player: Player,
	tpl: TaskConfig.TaskTemplate,
	playerLevel: number,
	isDaily: boolean
): boolean
	if playerLevel < tpl.MinLevel then
		return false
	end
	if tpl.Kind == "UpgradeEmpire" then
		local goal = TaskConfig.ComputeScaledValues(tpl, playerLevel, isDaily)
		return countRemainingEmpireUpgrades(player) >= goal
	end
	return true
end

local function pickRandomTemplate(
	player: Player,
	playerLevel: number,
	isDaily: boolean,
	excludeKinds: { [string]: boolean },
	preferredCategory: TaskConfig.TaskCategory?
): TaskConfig.TaskTemplate
	local pool: { TaskConfig.TaskTemplate } = {}
	for _, tpl in ipairs(TaskConfig.TEMPLATES) do
		if isTemplateEligible(player, tpl, playerLevel, isDaily) and not excludeKinds[tpl.Kind] then
			if not preferredCategory or tpl.Category == preferredCategory then
				table.insert(pool, tpl)
			end
		end
	end

	-- Fallback: ignore category preference if none available
	if #pool == 0 then
		for _, tpl in ipairs(TaskConfig.TEMPLATES) do
			if isTemplateEligible(player, tpl, playerLevel, isDaily) and not excludeKinds[tpl.Kind] then
				table.insert(pool, tpl)
			end
		end
	end

	-- Final fallback: allow any eligible template (still excludes maxed-out UpgradeEmpire!)
	if #pool == 0 then
		for _, tpl in ipairs(TaskConfig.TEMPLATES) do
			if isTemplateEligible(player, tpl, playerLevel, isDaily) then
				table.insert(pool, tpl)
			end
		end
	end

	if #pool == 0 then
		return TaskConfig.TEMPLATES[1]
	end
	return pool[math.random(1, #pool)]
end

local function generateDailySet(player: Player, playerLevel: number): { TaskConfig.ActiveTaskEntry }
	local out: { TaskConfig.ActiveTaskEntry } = {}
	local usedKinds: { [string]: boolean } = {}
	-- Guarantee balanced variety across all 4 gameplay pillars: Kitchen, Combat, Turf, Hustle!
	local categorySlots: { TaskConfig.TaskCategory } = { "Kitchen", "Combat", "Turf", "Hustle" }
	for i = 1, TaskConfig.DAILY_TASK_COUNT do
		local prefCat = categorySlots[((i - 1) % #categorySlots) + 1]
		local tpl = pickRandomTemplate(player, playerLevel, true, usedKinds, prefCat)
		usedKinds[tpl.Kind] = true
		table.insert(out, createTaskFromTemplate(tpl, playerLevel, true))
	end
	return out
end

local function generateRandomSet(player: Player, playerLevel: number, existingDaily: { TaskConfig.ActiveTaskEntry }?): { TaskConfig.ActiveTaskEntry }
	local out: { TaskConfig.ActiveTaskEntry } = {}
	local usedKinds: { [string]: boolean } = {}
	local _ = existingDaily
	for _ = 1, TaskConfig.RANDOM_TASK_COUNT do
		local tpl = pickRandomTemplate(player, playerLevel, false, usedKinds, nil)
		usedKinds[tpl.Kind] = true
		table.insert(out, createTaskFromTemplate(tpl, playerLevel, false))
	end
	return out
end

local function refreshExpiredRandomSlots(player: Player, playerLevel: number, board: TaskConfig.PersistedTaskBoard): boolean
	local nowUnix = os.time()
	local refreshed = false
	for idx, entry in ipairs(board.RandomTasks) do
		local cdUntil = entry.CooldownUntil
		if entry.Claimed and (typeof(cdUntil) ~= "number" or nowUnix >= cdUntil) then
			local usedKinds: { [string]: boolean } = {}
			for i, other in ipairs(board.RandomTasks) do
				if i ~= idx and not other.Claimed then
					usedKinds[other.Kind] = true
				end
			end
			usedKinds[entry.Kind] = true
			local nextTpl = pickRandomTemplate(player, playerLevel, false, usedKinds, nil)
			board.RandomTasks[idx] = createTaskFromTemplate(nextTpl, playerLevel, false)
			refreshed = true
		end
	end
	return refreshed
end

-- Auto-swaps any active, incomplete UpgradeEmpire task if the player no longer has enough remaining upgrades to finish it!
local function replaceImpossibleTasks(player: Player, playerLevel: number, board: TaskConfig.PersistedTaskBoard): boolean
	local remainingUpgrades = countRemainingEmpireUpgrades(player)
	local swapped = false

	local function checkList(list: { TaskConfig.ActiveTaskEntry }, isDaily: boolean): ()
		for idx, entry in ipairs(list) do
			if entry.Kind == "UpgradeEmpire" and not entry.Claimed and entry.Progress < entry.Goal then
				local needed = entry.Goal - entry.Progress
				if remainingUpgrades < needed then
					local usedKinds: { [string]: boolean } = { UpgradeEmpire = true }
					for i, other in ipairs(list) do
						if i ~= idx then
							usedKinds[other.Kind] = true
						end
					end
					local prefCat: TaskConfig.TaskCategory? = if isDaily then entry.Category else nil
					local nextTpl = pickRandomTemplate(player, playerLevel, isDaily, usedKinds, prefCat)
					local replacement = createTaskFromTemplate(nextTpl, playerLevel, isDaily)
					list[idx] = replacement
					swapped = true
					sendToast(
						player,
						string.format("EMPIRE MAXED: Auto-swapped Growing Empire -> %s!", replacement.Title)
					)
				end
			end
		end
	end

	checkList(board.DailyTasks, true)
	checkList(board.RandomTasks, false)
	return swapped
end

local function ensurePlayerTaskBoard(player: Player, skipImpossibleCheck: boolean?): TaskConfig.PersistedTaskBoard
	local prof = PlayerDataService.GetProfile(player)
	local lv = math.max(1, math.floor(prof.Level or 1))
	local today = getUtcDayKey()

	local rawBoard: any = prof.TaskBoard
	local board: TaskConfig.PersistedTaskBoard
	local dirty = false

	if typeof(rawBoard) ~= "table" then
		board = {
			DayKey = today,
			DailyTasks = generateDailySet(player, lv),
			DailyBonusClaimed = false,
			RandomTasks = generateRandomSet(player, lv, nil),
			TotalCompleted = 0,
		}
		prof.TaskBoard = board :: any
		dirty = true
	else
		board = rawBoard :: TaskConfig.PersistedTaskBoard
		-- UTC Day rollover -> refresh all 4 Daily Jobs & reset Daily Bonus Chest!
		if board.DayKey ~= today or typeof(board.DailyTasks) ~= "table" or #board.DailyTasks ~= TaskConfig.DAILY_TASK_COUNT then
			board.DayKey = today
			board.DailyTasks = generateDailySet(player, lv)
			board.DailyBonusClaimed = false
			dirty = true
		end
		if typeof(board.RandomTasks) ~= "table" or #board.RandomTasks ~= TaskConfig.RANDOM_TASK_COUNT then
			board.RandomTasks = generateRandomSet(player, lv, board.DailyTasks)
			dirty = true
		end
		if typeof(board.TotalCompleted) ~= "number" then
			board.TotalCompleted = 0
			dirty = true
		end
		if refreshExpiredRandomSlots(player, lv, board) then
			dirty = true
		end
		if not skipImpossibleCheck and replaceImpossibleTasks(player, lv, board) then
			dirty = true
		end
	end

	if dirty then
		PlayerDataService.SaveNow(player)
	end

	return board
end

function TaskService.RecordProgress(player: Player, kind: TaskConfig.TaskKind, amount: number?): ()
	if not isRunning or not player or not player.Parent then
		return
	end
	local delta = math.max(1, math.floor(amount or 1))
	local board = ensurePlayerTaskBoard(player, kind == "UpgradeEmpire")

	local changed = false
	local newlyCompletedTitle: string? = nil
	local newlyCompletedGold = 0

	local function applyList(list: { TaskConfig.ActiveTaskEntry }): ()
		for _, task in ipairs(list) do
			if task.Kind == kind and not task.Claimed and task.Progress < task.Goal then
				local prev = task.Progress
				task.Progress = math.min(task.Goal, prev + delta)
				if task.Progress ~= prev then
					changed = true
					if task.Progress >= task.Goal then
						newlyCompletedTitle = task.Title
						newlyCompletedGold = task.RewardGold
					end
				end
			end
		end
	end

	applyList(board.DailyTasks)
	applyList(board.RandomTasks)

	if kind == "UpgradeEmpire" then
		local prof = PlayerDataService.GetProfile(player)
		local lv = math.max(1, math.floor(prof.Level or 1))
		if replaceImpossibleTasks(player, lv, board) then
			changed = true
			PlayerDataService.SaveNow(player)
		end
	end

	if changed then
		if newlyCompletedTitle then
			sendToast(
				player,
				string.format(
					"TASK READY: %s! Open Tasks [V] to claim +%dG!",
					newlyCompletedTitle,
					newlyCompletedGold
				)
			)
		end
		notifyChanged(player)
	end
end

function TaskService.ClaimTask(player: Player, poolRaw: any, slotIndexRaw: any): (boolean, string)
	if typeof(poolRaw) ~= "string" or typeof(slotIndexRaw) ~= "number" then
		return false, "Invalid task claim request!"
	end
	local isDaily = (poolRaw == "Daily")
	local isRandom = (poolRaw == "Random")
	if not isDaily and not isRandom then
		return false, "Unknown task group!"
	end

	local idx = math.floor(slotIndexRaw)
	local board = ensurePlayerTaskBoard(player)
	local list = if isDaily then board.DailyTasks else board.RandomTasks
	local task = list[idx]
	if not task then
		return false, "Task slot not found!"
	end
	if task.Claimed then
		local cdLeft = if typeof(task.CooldownUntil) == "number" then math.max(0, task.CooldownUntil - os.time()) else 0
		if not isDaily and cdLeft > 0 then
			return false, string.format("Slot recharging — next Random Task in %dm %02ds!", math.floor(cdLeft / 60), cdLeft % 60)
		end
		return false, string.format("%s is already claimed!", task.Title)
	end
	if task.Progress < task.Goal then
		return false, string.format("%s in progress (%d/%d) — %s", task.Title, task.Progress, task.Goal, task.Description)
	end

	local rewardGold = task.RewardGold
	local rewardRep = task.RewardRep
	local rewardExp = task.RewardExp
	local title = task.Title

	board.TotalCompleted = (board.TotalCompleted or 0) + 1
	PlayerDataService.AddRewards(player, rewardGold, rewardExp, rewardRep)

	if isDaily then
		task.Claimed = true
	else
		-- Start 30-minute cooldown before rolling the next Random Task in this slot!
		task.Claimed = true
		task.CooldownUntil = os.time() + TaskConfig.RANDOM_TASK_COOLDOWN_SECONDS
	end

	PlayerDataService.SaveNow(player)
	notifyChanged(player)

	if isDaily then
		return true, string.format(
			"DAILY JOB CLAIMED: %s (+%dG, +%d Rep, +%d EXP)!",
			title,
			rewardGold,
			rewardRep,
			rewardExp
		)
	end
	return true, string.format(
		"RANDOM TASK CLAIMED: %s (+%dG, +%d Rep, +%d EXP)! New task in 30m!",
		title,
		rewardGold,
		rewardRep,
		rewardExp
	)
end

function TaskService.ClaimDailyBonus(player: Player): (boolean, string)
	local board = ensurePlayerTaskBoard(player)
	if board.DailyBonusClaimed then
		return false, "Today's Grand Daily Bonus Chest is already claimed!"
	end

	local claimedDaily = 0
	for _, t in ipairs(board.DailyTasks) do
		if t.Claimed then
			claimedDaily += 1
		end
	end
	if claimedDaily < TaskConfig.DAILY_TASK_COUNT then
		return false, string.format("Claim all %d Daily Jobs first (%d/%d done)!", TaskConfig.DAILY_TASK_COUNT, claimedDaily, TaskConfig.DAILY_TASK_COUNT)
	end

	board.DailyBonusClaimed = true
	local prof = PlayerDataService.GetProfile(player)
	local bonus = TaskConfig.ComputeDailyBonusReward(prof.Level or 1)

	PlayerDataService.AddRewards(player, bonus.Gold, bonus.Exp, bonus.Rep)
	suppressStockTrack[player] = true
	WarehouseService.AddIngredient(player, "fish", bonus.StockEach)
	WarehouseService.AddIngredient(player, "shrimp", bonus.StockEach)
	suppressStockTrack[player] = nil
	local armorExtra = "Full Armor"
	if (prof.Armor or 0) < 100 then
		PlayerDataService.SetArmor(player, 100)
	else
		PlayerDataService.AddRewards(player, 500, 0, 0)
		armorExtra = "+500G Armor Bonus"
	end

	PlayerDataService.SaveNow(player)
	notifyChanged(player)

	return true, string.format(
		"DAILY BONUS CHEST CLAIMED! +%dG, +%d Rep, +%d Fish & Shrimp + %s!",
		bonus.Gold,
		bonus.Rep,
		bonus.StockEach,
		armorExtra
	)
end

function TaskService.RerollRandomTask(player: Player, slotIndexRaw: any): (boolean, string)
	if typeof(slotIndexRaw) ~= "number" then
		return false, "Invalid task slot!"
	end
	local idx = math.floor(slotIndexRaw)
	local board = ensurePlayerTaskBoard(player)
	local cur = board.RandomTasks[idx]
	if not cur then
		return false, "Random task slot not found!"
	end
	if cur.Claimed then
		local cdLeft = if typeof(cur.CooldownUntil) == "number" then math.max(0, cur.CooldownUntil - os.time()) else 0
		return false, string.format("Slot recharging — next Random Task arrives in %dm %02ds!", math.floor(cdLeft / 60), cdLeft % 60)
	end
	if cur.Progress >= cur.Goal then
		return false, "This task is already complete — claim your reward first!"
	end

	local now = os.clock()
	local lastAt = lastRerollAt[player] or 0
	local rem = TaskConfig.REROLL_COOLDOWN_SECONDS - (now - lastAt)
	if rem > 0.5 then
		return false, string.format("Free Reroll ready in %ds!", math.ceil(rem))
	end
	lastRerollAt[player] = now

	local prof = PlayerDataService.GetProfile(player)
	local lv = math.max(1, math.floor(prof.Level or 1))
	local usedKinds: { [string]: boolean } = {}
	for _, other in ipairs(board.RandomTasks) do
		usedKinds[other.Kind] = true
	end
	local nextTpl = pickRandomTemplate(player, lv, false, usedKinds, nil)
	local fresh = createTaskFromTemplate(nextTpl, lv, false)
	board.RandomTasks[idx] = fresh

	PlayerDataService.SaveNow(player)
	notifyChanged(player)

	return true, string.format("Rerolled Task -> %s: %s!", fresh.Title, fresh.Description)
end

function TaskService.GetSnapshot(player: Player): { [string]: any }
	local board = ensurePlayerTaskBoard(player)
	local prof = PlayerDataService.GetProfile(player)
	local bonus = TaskConfig.ComputeDailyBonusReward(prof.Level or 1)

	local nowUnix = os.time()
	local dailyClaimedCount = 0
	local randomActiveCount = 0
	local readyCount = 0
	local featuredTitle = ""
	local featuredProgress = 0
	local featuredGoal = 1

	local function serializeList(list: { TaskConfig.ActiveTaskEntry }, isRandomPool: boolean): { { [string]: any } }
		local arr: { { [string]: any } } = {}
		for i, t in ipairs(list) do
			local cdLeft = if isRandomPool and t.Claimed and typeof(t.CooldownUntil) == "number"
				then math.max(0, t.CooldownUntil - nowUnix)
				else 0
			local onCooldown = isRandomPool and t.Claimed and cdLeft > 0
			local ready = (not t.Claimed) and (t.Progress >= t.Goal)
			if ready then
				readyCount += 1
			end
			if isRandomPool and not onCooldown and not t.Claimed then
				randomActiveCount += 1
			end
			if featuredTitle == "" and not t.Claimed and not onCooldown then
				featuredTitle = t.Title
				featuredProgress = t.Progress
				featuredGoal = t.Goal
			end
			table.insert(arr, {
				SlotIndex = i,
				Id = t.Id,
				Kind = t.Kind,
				Category = t.Category,
				Title = t.Title,
				Description = t.Description,
				Progress = t.Progress,
				Goal = t.Goal,
				RewardGold = t.RewardGold,
				RewardRep = t.RewardRep,
				RewardExp = t.RewardExp,
				Claimed = t.Claimed,
				Ready = ready,
				OnCooldown = onCooldown,
				CooldownLeft = cdLeft,
			})
		end
		return arr
	end

	-- Serialize Random Tasks first so the HUD pill prioritizes quick active Random Tasks, then Daily Jobs!
	local randomOut = serializeList(board.RandomTasks, true)
	local dailyOut = serializeList(board.DailyTasks, false)
	for _, t in ipairs(board.DailyTasks) do
		if t.Claimed then
			dailyClaimedCount += 1
		end
	end

	local dailyBonusReady = (not board.DailyBonusClaimed) and (dailyClaimedCount >= TaskConfig.DAILY_TASK_COUNT)
	if dailyBonusReady then
		readyCount += 1
	end

	local rerollRem = math.max(0, math.ceil(TaskConfig.REROLL_COOLDOWN_SECONDS - (os.clock() - (lastRerollAt[player] or 0))))

	return {
		DailyTasks = dailyOut,
		RandomTasks = randomOut,
		DailyClaimedCount = dailyClaimedCount,
		DailyTotalCount = TaskConfig.DAILY_TASK_COUNT,
		RandomActiveCount = randomActiveCount,
		RandomTotalCount = TaskConfig.RANDOM_TASK_COUNT,
		RandomCooldownSeconds = TaskConfig.RANDOM_TASK_COOLDOWN_SECONDS,
		DailyBonusClaimed = board.DailyBonusClaimed == true,
		DailyBonusReady = dailyBonusReady,
		DailyBonusReward = bonus,
		ReadyCount = readyCount,
		TotalCompleted = board.TotalCompleted or 0,
		ResetSeconds = getSecondsUntilUtcReset(),
		RerollCooldown = rerollRem,
		FeaturedTitle = featuredTitle,
		FeaturedProgress = featuredProgress,
		FeaturedGoal = featuredGoal,
	}
end

function TaskService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	table.insert(
		conns,
		Players.PlayerRemoving:Connect(function(player)
			lastRerollAt[player] = nil
			lastWarehouseTotal[player] = nil
			suppressStockTrack[player] = nil
		end)
	)

	unsubWarehouse = WarehouseService.OnInventoryChanged(function(player, snapshot)
		if not isRunning or not player.Parent then
			return
		end
		local total = 0
		if typeof(snapshot) == "table" and typeof(snapshot.CategoryTotals) == "table" then
			for _, qty in pairs(snapshot.CategoryTotals) do
				if typeof(qty) == "number" then
					total += qty
				end
			end
		end
		local prev = lastWarehouseTotal[player]
		lastWarehouseTotal[player] = total
		if prev ~= nil and not suppressStockTrack[player] and total > prev then
			TaskService.RecordProgress(player, "StockWarehouse", total - prev)
		end
	end)

	-- Periodically auto-refresh any Random Task slot whose 30-minute cooldown just finished!
	cooldownWatcherThread = task.spawn(function()
		while isRunning do
			task.wait(5)
			if not isRunning then
				break
			end
			for _, plr in ipairs(Players:GetPlayers()) do
				local prof = PlayerDataService.GetProfile(plr)
				local rawBoard: any = prof.TaskBoard
				if typeof(rawBoard) == "table" and typeof(rawBoard.RandomTasks) == "table" then
					local lv = math.max(1, math.floor(prof.Level or 1))
					if refreshExpiredRandomSlots(plr, lv, rawBoard :: TaskConfig.PersistedTaskBoard) then
						PlayerDataService.SaveNow(plr)
						sendToast(plr, "NEW RANDOM TASK READY! Open Tasks [V] to view your fresh street task!")
						notifyChanged(plr)
					end
				end
			end
		end
	end)

	print("[Food Empire] TaskService started (Standalone Random Tasks [30m CD] & High-Reward Daily Jobs active)!")
end

function TaskService.Stop(): ()
	isRunning = false
	if cooldownWatcherThread then
		task.cancel(cooldownWatcherThread)
		cooldownWatcherThread = nil
	end
	if unsubWarehouse then
		unsubWarehouse()
		unsubWarehouse = nil
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	table.clear(lastWarehouseTotal)
	table.clear(suppressStockTrack)
end

return TaskService
