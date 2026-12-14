--!strict

-- TaskBoardController:
-- Standalone AAA "TASKS & DAILY JOBS" Board (completely separate from Syndicate Ops / EmpireMenu!).
--   • Sleek compact bottom-left "TASKS [V]" HUD pill directly above "GIFTS & WEEKLY" (zero overlap!)
--     showing live featured task progress and pulsing emerald "X READY!" claim badge.
--   • Dedicated 2-Tab Responsive Modal (FoodEmpireTasksGui):
--       Left Tab  : RANDOM TASKS (3 quick small-to-medium tasks with 30m recharge cooldown per claimed slot + Free Reroll)
--       Right Tab : DAILY JOBS   (4 tougher daily jobs with BIG rewards + Grand Daily Jobs Bonus Chest)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local TaskConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("TaskConfig")
)
local AudioController = require("./AudioController")

export type SendActionFn = (action: string, arg: any?) -> ()
export type TaskTab = "Daily" | "Random"

local TaskBoardController = {}

local FONT_TITLE = Enum.Font.GothamBlack
local FONT_BODY = Enum.Font.GothamBold
local FONT_REG = Enum.Font.Gotham

local C_OBS = Color3.fromRGB(16, 20, 30)
local C_OBS_DEEP = Color3.fromRGB(10, 12, 19)
local C_INNER = Color3.fromRGB(22, 27, 40)
local C_BORDER = Color3.fromRGB(54, 64, 84)
local C_GOLD = Color3.fromRGB(242, 196, 86)
local C_GOLD_HI = Color3.fromRGB(255, 228, 134)
local C_GOLD_DIM = Color3.fromRGB(134, 108, 54)
local C_BONE = Color3.fromRGB(245, 243, 237)
local C_ASH = Color3.fromRGB(156, 166, 186)
local C_GREEN = Color3.fromRGB(48, 212, 122)
local C_GREEN_DARK = Color3.fromRGB(15, 42, 28)
local C_PURPLE = Color3.fromRGB(162, 98, 246)
local C_CYAN = Color3.fromRGB(64, 186, 242)

type DailyCardUI = {
	SlotIndex: number,
	Card: Frame,
	CardStroke: UIStroke,
	TopBar: Frame,
	CatChip: TextLabel,
	TitleLbl: TextLabel,
	DescLbl: TextLabel,
	RewardLbl: TextLabel,
	ProgLbl: TextLabel,
	ProgFill: Frame,
	ClaimBtn: TextButton,
	ClaimStroke: UIStroke,
}

type RandomRowUI = {
	SlotIndex: number,
	Card: Frame,
	CardStroke: UIStroke,
	SideBar: Frame,
	CatChip: TextLabel,
	TitleLbl: TextLabel,
	DescLbl: TextLabel,
	RewardLbl: TextLabel,
	ProgLbl: TextLabel,
	ProgFill: Frame,
	ClaimBtn: TextButton,
	ClaimStroke: UIStroke,
	RerollBtn: TextButton,
	RerollStroke: UIStroke,
}

local initialized = false
local isOpen = false
local activeTab: TaskTab = "Random"
local sendActionFn: SendActionFn? = nil
local onBeforeOpen: (() -> ())? = nil

-- Synced server state
local latestSnap: { [string]: any }? = nil
local snapSyncClock = os.clock()
local resetBaseSec = 86400
local resetSyncClock = os.clock()
local rerollBaseSec = 0
local rerollSyncClock = os.clock()

-- HUD Pill refs
local hudBtn: TextButton? = nil
local hudStroke: UIStroke? = nil
local hudTitleLbl: TextLabel? = nil
local hudSubLbl: TextLabel? = nil
local hudBadgeLbl: TextLabel? = nil

-- Modal refs
local overlayScale: UIScale? = nil
local backdrop: TextButton? = nil
local cardScale: UIScale? = nil
local headerSubLbl: TextLabel? = nil
local tabButtons: { [TaskTab]: TextButton } = {}
local tabBadges: { [TaskTab]: TextLabel } = {}
local tabPages: { [TaskTab]: Frame } = {}

-- Daily Tab refs
local bonusBanner: Frame? = nil
local bonusStroke: UIStroke? = nil
local bonusTitleLbl: TextLabel? = nil
local bonusRewardLbl: TextLabel? = nil
local bonusPips: { Frame } = {}
local bonusClaimBtn: TextButton? = nil
local bonusClaimStroke: UIStroke? = nil
local dailyCards: { DailyCardUI } = {}

-- Random Tab refs
local randomInfoLbl: TextLabel? = nil
local randomRerollPill: TextLabel? = nil
local randomRows: { RandomRowUI } = {}

local function makeCorner(parent: Instance, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function makeStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function makeGradient(parent: Instance, topCol: Color3, botCol: Color3, rotation: number?): UIGradient
	local g = Instance.new("UIGradient")
	g.Rotation = rotation or 90
	g.Color = ColorSequence.new(topCol, botCol)
	g.Parent = parent
	return g
end

local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local rev = string.reverse(s):gsub("(%d%d%d)", "%1,")
	local out = string.reverse(rev)
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return out
end

local function formatHMS(sec: number): string
	local s = math.max(0, math.floor(sec))
	local h = math.floor(s / 3600)
	local m = math.floor((s % 3600) / 60)
	local r = s % 60
	return string.format("%02d:%02d:%02d", h, m, r)
end

local function formatMS(sec: number): string
	local s = math.max(0, math.ceil(sec))
	local m = math.floor(s / 60)
	local r = s % 60
	return string.format("%02d:%02d", m, r)
end

local function getLiveResetSeconds(): number
	local rem = resetBaseSec - math.max(0, os.clock() - resetSyncClock)
	if rem <= 0 then
		return 86400 - (math.floor(-rem) % 86400)
	end
	return rem
end

local function getLiveRerollSeconds(): number
	return math.max(0, math.ceil(rerollBaseSec - math.max(0, os.clock() - rerollSyncClock)))
end

local function getCategoryAccent(catStr: string): Color3
	local c = (TaskConfig.CATEGORY_COLORS :: any)[catStr]
	return if typeof(c) == "Color3" then c else C_GOLD
end

local function getCategoryLabel(catStr: string): string
	local lbl = (TaskConfig.CATEGORY_LABELS :: any)[catStr]
	return if typeof(lbl) == "string" then lbl else string.upper(catStr)
end

local function updateResponsiveScale(): ()
	if not overlayScale then
		return
	end
	local cam = Workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	local sx = (vp.X - 28) / 700
	local sy = (vp.Y - 28) / 556
	overlayScale.Scale = math.clamp(math.min(1, sx, sy), 0.54, 1.05)
end

local function setActiveTab(tab: TaskTab): ()
	activeTab = tab
	for key, page in pairs(tabPages) do
		page.Visible = (key == tab)
	end
	for key, btn in pairs(tabButtons) do
		local active = (key == tab)
		btn.BackgroundColor3 = if active then Color3.fromRGB(36, 44, 66) else C_OBS_DEEP
		btn.TextColor3 = if active then C_GOLD_HI else C_ASH
		local st = btn:FindFirstChildOfClass("UIStroke")
		if st then
			st.Color = if active then C_GOLD else C_BORDER
			st.Thickness = if active then 1.5 else 1
		end
	end
end

local function refreshUI(): ()
	local snap = latestSnap
	local dailyList: { any } = if snap and typeof(snap.DailyTasks) == "table" then snap.DailyTasks else {}
	local randomList: { any } = if snap and typeof(snap.RandomTasks) == "table" then snap.RandomTasks else {}
	local dailyClaimed = if snap then (tonumber(snap.DailyClaimedCount) or 0) else 0
	local dailyTotal = if snap then (tonumber(snap.DailyTotalCount) or TaskConfig.DAILY_TASK_COUNT) else TaskConfig.DAILY_TASK_COUNT
	local bonusClaimed = snap ~= nil and snap.DailyBonusClaimed == true
	local bonusReady = snap ~= nil and snap.DailyBonusReady == true
	local totalDone = if snap then (tonumber(snap.TotalCompleted) or 0) else 0
	local rerollRem = getLiveRerollSeconds()

	local dailyReadyCount = 0
	for _, item in ipairs(dailyList) do
		if typeof(item) == "table" and item.Ready == true then
			dailyReadyCount += 1
		end
	end
	if bonusReady then
		dailyReadyCount += 1
	end

	local randomReadyCount = 0
	local randomActiveLive = 0
	local elapsedSinceSnap = math.max(0, os.clock() - snapSyncClock)
	local cooldownTotalSec = if snap then math.max(60, tonumber(snap.RandomCooldownSeconds) or TaskConfig.RANDOM_TASK_COOLDOWN_SECONDS) else TaskConfig.RANDOM_TASK_COOLDOWN_SECONDS
	for _, item in ipairs(randomList) do
		if typeof(item) == "table" then
			local baseCd = tonumber(item.CooldownLeft) or 0
			local liveCd = math.max(0, baseCd - elapsedSinceSnap)
			local isCd = (item.OnCooldown == true) and (liveCd > 0)
			if not isCd and item.Claimed ~= true then
				randomActiveLive += 1
			end
			if item.Ready == true and not isCd then
				randomReadyCount += 1
			end
		end
	end

	local totalReady = dailyReadyCount + randomReadyCount
	local pulseAlpha = 0.5 + 0.5 * math.sin(os.clock() * 4.5)

	-- 1. Update Compact Bottom-Left HUD Task Pill
	if hudBtn and hudStroke and hudTitleLbl and hudSubLbl and hudBadgeLbl then
		local isTouch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		hudTitleLbl.Text = if isTouch then "TASKS" else "TASKS [V]"

		if totalReady > 0 then
			hudStroke.Color = C_GREEN:Lerp(C_GOLD_HI, pulseAlpha * 0.6)
			hudBadgeLbl.BackgroundColor3 = C_GREEN
			hudBadgeLbl.TextColor3 = Color3.fromRGB(10, 22, 14)
			hudBadgeLbl.Text = string.format("%d READY!", totalReady)
			if bonusReady then
				hudSubLbl.Text = "Daily Jobs Chest ready to claim!"
			else
				hudSubLbl.Text = "Tap to claim Gold & Rep rewards!"
			end
			hudSubLbl.TextColor3 = Color3.fromRGB(156, 246, 194)
		else
			hudStroke.Color = C_GOLD_DIM
			hudBadgeLbl.BackgroundColor3 = C_INNER
			hudBadgeLbl.TextColor3 = C_GOLD_HI
			hudBadgeLbl.Text = string.format("%d/%d JOBS", dailyClaimed, dailyTotal)
			local featTitle = if snap and typeof(snap.FeaturedTitle) == "string" then snap.FeaturedTitle else ""
			if featTitle ~= "" then
				local fp = tonumber(snap and snap.FeaturedProgress) or 0
				local fg = math.max(1, tonumber(snap and snap.FeaturedGoal) or 1)
				hudSubLbl.Text = string.format("%s (%d/%d)", featTitle, fp, fg)
			else
				hudSubLbl.Text = "Recharging tasks..."
			end
			hudSubLbl.TextColor3 = C_ASH
		end
	end

	-- 2. Modal Header Subtitle & Tab Badges
	if headerSubLbl then
		headerSubLbl.Text = string.format(
			"COMPLETED: %s  •  DAILY JOBS RESET IN %s",
			formatNumber(totalDone),
			formatHMS(getLiveResetSeconds())
		)
	end

	local dBadge = tabBadges.Daily
	if dBadge then
		if dailyReadyCount > 0 then
			dBadge.BackgroundColor3 = C_GREEN
			dBadge.TextColor3 = Color3.fromRGB(10, 22, 14)
			dBadge.Text = string.format("%d READY", dailyReadyCount)
		else
			dBadge.BackgroundColor3 = C_INNER
			dBadge.TextColor3 = C_GOLD_HI
			dBadge.Text = string.format("%d/%d", dailyClaimed, dailyTotal)
		end
	end

	local rBadge = tabBadges.Random
	if rBadge then
		if randomReadyCount > 0 then
			rBadge.BackgroundColor3 = C_GREEN
			rBadge.TextColor3 = Color3.fromRGB(10, 22, 14)
			rBadge.Text = string.format("%d READY", randomReadyCount)
		else
			rBadge.BackgroundColor3 = C_INNER
			rBadge.TextColor3 = C_ASH
			rBadge.Text = string.format("%d/%d LIVE", randomActiveLive, TaskConfig.RANDOM_TASK_COUNT)
		end
	end

	-- 3. Daily Jobs Grand Bonus Chest Hero Banner
	if bonusBanner and bonusStroke and bonusTitleLbl and bonusRewardLbl and bonusClaimBtn and bonusClaimStroke then
		local bonusInfo = if snap and typeof(snap.DailyBonusReward) == "table" then snap.DailyBonusReward else nil
		local bGold = if bonusInfo then (tonumber(bonusInfo.Gold) or 1500) else 1500
		local bRep = if bonusInfo then (tonumber(bonusInfo.Rep) or 200) else 200
		local bStock = if bonusInfo then (tonumber(bonusInfo.StockEach) or 12) else 12

		bonusTitleLbl.Text = string.format("GRAND DAILY JOBS CHEST  (%d / %d CLAIMED)  •  BIG PAYOUT", dailyClaimed, dailyTotal)
		bonusRewardLbl.Text = string.format("+%sG  •  +%d REP  •  +%d FISH & SHRIMP  •  FULL ARMOR", formatNumber(bGold), bRep, bStock)

		for i, pip in ipairs(bonusPips) do
			pip.BackgroundColor3 = if i <= dailyClaimed then C_GREEN else Color3.fromRGB(36, 44, 62)
		end

		if bonusClaimed then
			bonusStroke.Color = C_BORDER
			bonusClaimBtn.BackgroundColor3 = C_INNER
			bonusClaimBtn.TextColor3 = C_ASH
			bonusClaimBtn.Text = "CLAIMED ✓"
			bonusClaimStroke.Color = C_BORDER
		elseif bonusReady then
			bonusStroke.Color = C_GREEN:Lerp(C_GOLD_HI, pulseAlpha * 0.5)
			bonusClaimBtn.BackgroundColor3 = C_GREEN
			bonusClaimBtn.TextColor3 = Color3.fromRGB(10, 22, 14)
			bonusClaimBtn.Text = "CLAIM CHEST!"
			bonusClaimStroke.Color = Color3.fromRGB(180, 255, 212)
		else
			bonusStroke.Color = C_GOLD_DIM
			bonusClaimBtn.BackgroundColor3 = C_OBS_DEEP
			bonusClaimBtn.TextColor3 = C_ASH
			bonusClaimBtn.Text = string.format("%d / %d DONE", dailyClaimed, dailyTotal)
			bonusClaimStroke.Color = C_BORDER
		end
	end

	-- 4. Daily Task Cards (2x2)
	for i, cardUI in ipairs(dailyCards) do
		local item = dailyList[i]
		if typeof(item) == "table" then
			local cat = tostring(item.Category or "Kitchen")
			local accent = getCategoryAccent(cat)
			local prog = tonumber(item.Progress) or 0
			local goal = math.max(1, tonumber(item.Goal) or 1)
			local frac = math.clamp(prog / goal, 0, 1)
			local claimed = item.Claimed == true
			local ready = item.Ready == true

			cardUI.TopBar.BackgroundColor3 = if claimed then C_BORDER else accent
			cardUI.CatChip.BackgroundColor3 = if claimed then C_OBS_DEEP else accent:Lerp(C_OBS_DEEP, 0.72)
			cardUI.CatChip.TextColor3 = if claimed then C_ASH else accent
			cardUI.CatChip.Text = getCategoryLabel(cat)
			cardUI.TitleLbl.Text = tostring(item.Title or "DAILY TASK")
			cardUI.DescLbl.Text = tostring(item.Description or "")
			cardUI.RewardLbl.Text = string.format(
				"+%sG  •  +%d REP  •  +%d XP",
				formatNumber(tonumber(item.RewardGold) or 0),
				tonumber(item.RewardRep) or 0,
				tonumber(item.RewardExp) or 0
			)
			cardUI.ProgLbl.Text = if claimed then "COMPLETED" else string.format("%d / %d", prog, goal)
			cardUI.ProgFill.Size = UDim2.fromScale(if claimed then 1 else frac, 1)
			cardUI.ProgFill.BackgroundColor3 = if claimed then C_BORDER elseif ready then C_GREEN else accent

			if claimed then
				cardUI.CardStroke.Color = C_BORDER
				cardUI.ClaimBtn.BackgroundColor3 = C_OBS_DEEP
				cardUI.ClaimBtn.TextColor3 = C_ASH
				cardUI.ClaimBtn.Text = "CLAIMED ✓"
				cardUI.ClaimStroke.Color = C_BORDER
			elseif ready then
				cardUI.CardStroke.Color = C_GREEN:Lerp(C_GOLD_HI, pulseAlpha * 0.45)
				cardUI.ClaimBtn.BackgroundColor3 = C_GREEN
				cardUI.ClaimBtn.TextColor3 = Color3.fromRGB(10, 22, 14)
				cardUI.ClaimBtn.Text = "CLAIM REWARD"
				cardUI.ClaimStroke.Color = Color3.fromRGB(180, 255, 212)
			else
				cardUI.CardStroke.Color = accent:Lerp(C_BORDER, 0.55)
				cardUI.ClaimBtn.BackgroundColor3 = C_OBS_DEEP
				cardUI.ClaimBtn.TextColor3 = C_ASH
				cardUI.ClaimBtn.Text = "IN PROGRESS"
				cardUI.ClaimStroke.Color = C_BORDER
			end
		end
	end

	-- 5. Random Jobs Tab
	if randomRerollPill then
		if rerollRem > 0 then
			randomRerollPill.BackgroundColor3 = C_OBS_DEEP
			randomRerollPill.TextColor3 = C_ASH
			randomRerollPill.Text = string.format("REROLL: %ds", rerollRem)
		else
			randomRerollPill.BackgroundColor3 = Color3.fromRGB(22, 46, 62)
			randomRerollPill.TextColor3 = C_CYAN
			randomRerollPill.Text = "FREE REROLL READY"
		end
	end

	for i, rowUI in ipairs(randomRows) do
		local item = randomList[i]
		if typeof(item) == "table" then
			local baseCd = tonumber(item.CooldownLeft) or 0
			local liveCd = math.max(0, baseCd - elapsedSinceSnap)
			local onCooldown = (item.OnCooldown == true) and (liveCd > 0)

			if onCooldown then
				local elapsedCd = math.clamp(1 - (liveCd / cooldownTotalSec), 0, 1)
				local timeText = formatMS(liveCd)
				rowUI.SideBar.BackgroundColor3 = C_CYAN:Lerp(C_BORDER, 0.45)
				rowUI.CardStroke.Color = C_BORDER
				rowUI.CatChip.BackgroundColor3 = Color3.fromRGB(18, 30, 46)
				rowUI.CatChip.TextColor3 = C_CYAN
				rowUI.CatChip.Text = "COOLDOWN"
				rowUI.TitleLbl.Text = "RECHARGING RANDOM TASK"
				rowUI.DescLbl.Text = string.format("Next street task arrives automatically in %s (works offline too!).", timeText)
				rowUI.RewardLbl.Text = "Small-to-medium Gold, Rep & EXP payout on refresh"
				rowUI.ProgLbl.Text = timeText
				rowUI.ProgFill.Size = UDim2.fromScale(elapsedCd, 1)
				rowUI.ProgFill.BackgroundColor3 = C_CYAN
				rowUI.ClaimBtn.BackgroundColor3 = C_OBS_DEEP
				rowUI.ClaimBtn.TextColor3 = C_CYAN
				rowUI.ClaimBtn.Text = "WAIT " .. timeText
				rowUI.ClaimStroke.Color = C_BORDER
				rowUI.RerollBtn.Visible = false
			else
				local cat = tostring(item.Category or "Hustle")
				local accent = getCategoryAccent(cat)
				local prog = tonumber(item.Progress) or 0
				local goal = math.max(1, tonumber(item.Goal) or 1)
				local frac = math.clamp(prog / goal, 0, 1)
				local ready = item.Ready == true

				rowUI.SideBar.BackgroundColor3 = if ready then C_GREEN else accent
				rowUI.CatChip.BackgroundColor3 = accent:Lerp(C_OBS_DEEP, 0.72)
				rowUI.CatChip.TextColor3 = accent
				rowUI.CatChip.Text = getCategoryLabel(cat)
				rowUI.TitleLbl.Text = tostring(item.Title or "RANDOM TASK")
				rowUI.DescLbl.Text = tostring(item.Description or "")
				rowUI.RewardLbl.Text = string.format(
					"+%sG  •  +%d REP  •  +%d XP",
					formatNumber(tonumber(item.RewardGold) or 0),
					tonumber(item.RewardRep) or 0,
					tonumber(item.RewardExp) or 0
				)
				rowUI.ProgLbl.Text = string.format("%d / %d", prog, goal)
				rowUI.ProgFill.Size = UDim2.fromScale(frac, 1)
				rowUI.ProgFill.BackgroundColor3 = if ready then C_GREEN else accent

				if ready then
					rowUI.CardStroke.Color = C_GREEN:Lerp(C_GOLD_HI, pulseAlpha * 0.45)
					rowUI.ClaimBtn.BackgroundColor3 = C_GREEN
					rowUI.ClaimBtn.TextColor3 = Color3.fromRGB(10, 22, 14)
					rowUI.ClaimBtn.Text = "CLAIM REWARD"
					rowUI.ClaimStroke.Color = Color3.fromRGB(180, 255, 212)
					rowUI.RerollBtn.Visible = false
				else
					rowUI.CardStroke.Color = accent:Lerp(C_BORDER, 0.55)
					rowUI.ClaimBtn.BackgroundColor3 = C_OBS_DEEP
					rowUI.ClaimBtn.TextColor3 = C_ASH
					rowUI.ClaimBtn.Text = string.format("%d / %d", prog, goal)
					rowUI.ClaimStroke.Color = C_BORDER
					rowUI.RerollBtn.Visible = true
					local canReroll = (rerollRem <= 0)
					rowUI.RerollBtn.BackgroundColor3 = if canReroll then Color3.fromRGB(22, 36, 54) else C_OBS_DEEP
					rowUI.RerollBtn.TextColor3 = if canReroll then C_CYAN else C_ASH
					rowUI.RerollStroke.Color = if canReroll then C_CYAN else C_BORDER
					rowUI.RerollBtn.Text = if canReroll then "REROLL" else string.format("%ds", rerollRem)
				end
			end
		end
	end
end

function TaskBoardController.IsOpen(): boolean
	return isOpen
end

function TaskBoardController.Close(): ()
	if not isOpen then
		return
	end
	isOpen = false
	if backdrop then
		backdrop.Visible = false
	end
end

function TaskBoardController.Open(tab: TaskTab?): ()
	if onBeforeOpen then
		onBeforeOpen()
	end
	if tab then
		setActiveTab(tab)
	end
	isOpen = true
	if backdrop then
		backdrop.Visible = true
	end
	if cardScale then
		cardScale.Scale = 0.94
		TweenService:Create(
			cardScale,
			TweenInfo.new(0.20, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		):Play()
	end
	AudioController.PlayClick()
	refreshUI()
end

function TaskBoardController.Toggle(): ()
	if isOpen then
		AudioController.PlayClick()
		TaskBoardController.Close()
	else
		TaskBoardController.Open(nil)
	end
end

function TaskBoardController.Update(state: { [string]: any }): ()
	if typeof(state.TaskBoard) == "table" then
		latestSnap = state.TaskBoard
		snapSyncClock = os.clock()
		if typeof(state.TaskBoard.ResetSeconds) == "number" then
			resetBaseSec = state.TaskBoard.ResetSeconds
			resetSyncClock = os.clock()
		end
		if typeof(state.TaskBoard.RerollCooldown) == "number" then
			rerollBaseSec = state.TaskBoard.RerollCooldown
			rerollSyncClock = os.clock()
		end
		refreshUI()
	end
end

function TaskBoardController.Init(parentGui: ScreenGui, sendAction: SendActionFn, beforeOpenCallback: (() -> ())?): ()
	if initialized then
		return
	end
	initialized = true
	sendActionFn = sendAction
	onBeforeOpen = beforeOpenCallback

	-- 1. Compact Bottom-Left "TASKS [V]" HUD Pill directly above "GIFTS & WEEKLY" (exact 224px width, zero overlap!)
	local oldBtn = parentGui:FindFirstChild("TaskBoardHudBtn")
	if oldBtn then
		oldBtn:Destroy()
	end

	local btn = Instance.new("TextButton")
	btn.Name = "TaskBoardHudBtn"
	btn.AnchorPoint = Vector2.new(0, 1)
	btn.Position = UDim2.new(0, 14, 1, -198)
	btn.Size = UDim2.fromOffset(224, 38)
	btn.BackgroundColor3 = C_OBS
	btn.BackgroundTransparency = 0.04
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.ZIndex = 12
	btn.Parent = parentGui
	makeCorner(btn, 8)
	hudStroke = makeStroke(btn, C_GOLD_DIM, 1.5, 0.05)
	hudBtn = btn
	makeGradient(btn, Color3.fromRGB(28, 32, 48), C_OBS_DEEP, 90)

	local accentBar = Instance.new("Frame")
	accentBar.Position = UDim2.fromOffset(0, 6)
	accentBar.Size = UDim2.new(0, 3, 1, -12)
	accentBar.BackgroundColor3 = C_PURPLE
	accentBar.BorderSizePixel = 0
	accentBar.Active = false
	accentBar.ZIndex = 13
	accentBar.Parent = btn
	makeCorner(accentBar, 2)

	local tTitle = Instance.new("TextLabel")
	tTitle.Position = UDim2.fromOffset(11, 3)
	tTitle.Size = UDim2.new(1, -98, 0, 16)
	tTitle.BackgroundTransparency = 1
	tTitle.Font = FONT_TITLE
	tTitle.TextXAlignment = Enum.TextXAlignment.Left
	tTitle.Text = "TASKS [V]"
	tTitle.TextSize = 11
	tTitle.TextColor3 = C_GOLD_HI
	tTitle.Active = false
	tTitle.ZIndex = 13
	tTitle.Parent = btn
	hudTitleLbl = tTitle

	local tSub = Instance.new("TextLabel")
	tSub.Position = UDim2.fromOffset(11, 19)
	tSub.Size = UDim2.new(1, -98, 0, 14)
	tSub.BackgroundTransparency = 1
	tSub.Font = FONT_BODY
	tSub.TextXAlignment = Enum.TextXAlignment.Left
	tSub.TextTruncate = Enum.TextTruncate.AtEnd
	tSub.Text = "Loading tasks..."
	tSub.TextSize = 9.5
	tSub.TextColor3 = C_ASH
	tSub.Active = false
	tSub.ZIndex = 13
	tSub.Parent = btn
	hudSubLbl = tSub

	local tBadge = Instance.new("TextLabel")
	tBadge.AnchorPoint = Vector2.new(1, 0.5)
	tBadge.Position = UDim2.new(1, -7, 0.5, 0)
	tBadge.Size = UDim2.fromOffset(78, 22)
	tBadge.BackgroundColor3 = C_INNER
	tBadge.Font = FONT_TITLE
	tBadge.Text = "0/4 DAILY"
	tBadge.TextSize = 9.5
	tBadge.TextColor3 = C_GOLD_HI
	tBadge.Active = false
	tBadge.ZIndex = 13
	tBadge.Parent = btn
	makeCorner(tBadge, 6)
	hudBadgeLbl = tBadge

	btn.MouseButton1Click:Connect(function()
		TaskBoardController.Toggle()
	end)

	-- 2. Dedicated Responsive ScreenGui for Standalone Task Board Modal
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
	local existing = pg:FindFirstChild("FoodEmpireTasksGui")
	if existing then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "FoodEmpireTasksGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 87
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = pg

	local sc = Instance.new("UIScale")
	sc.Scale = 1
	sc.Parent = gui
	overlayScale = sc

	local bd = Instance.new("TextButton")
	bd.Name = "TaskBoardBackdrop"
	bd.Size = UDim2.fromScale(1, 1)
	bd.BackgroundColor3 = Color3.fromRGB(4, 6, 12)
	bd.BackgroundTransparency = 0.34
	bd.Text = ""
	bd.AutoButtonColor = false
	bd.Visible = false
	bd.Parent = gui
	backdrop = bd

	bd.MouseButton1Click:Connect(function()
		AudioController.PlayClick()
		TaskBoardController.Close()
	end)

	local card = Instance.new("Frame")
	card.Name = "TaskBoardCard"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(684, 536)
	card.BackgroundColor3 = C_OBS
	card.BorderSizePixel = 0
	card.Active = true
	card.Parent = bd
	makeCorner(card, 14)
	makeStroke(card, C_GOLD, 1.8, 0.1)
	makeGradient(card, Color3.fromRGB(20, 24, 38), C_OBS_DEEP, 90)

	local cs = Instance.new("UIScale")
	cs.Scale = 1
	cs.Parent = card
	cardScale = cs

	local topRibbon = Instance.new("Frame")
	topRibbon.Size = UDim2.new(1, 0, 0, 3)
	topRibbon.BackgroundColor3 = C_GOLD
	topRibbon.BorderSizePixel = 0
	topRibbon.Parent = card
	makeCorner(topRibbon, 2)

	-- Header
	local header = Instance.new("Frame")
	header.Position = UDim2.fromOffset(0, 3)
	header.Size = UDim2.new(1, 0, 0, 62)
	header.BackgroundTransparency = 1
	header.Parent = card

	local crest = Instance.new("Frame")
	crest.Position = UDim2.fromOffset(18, 11)
	crest.Size = UDim2.fromOffset(40, 40)
	crest.BackgroundColor3 = Color3.fromRGB(34, 26, 52)
	crest.Parent = header
	makeCorner(crest, 10)
	makeStroke(crest, C_GOLD, 1.3, 0.1)

	local crestLbl = Instance.new("TextLabel")
	crestLbl.Size = UDim2.fromScale(1, 1)
	crestLbl.BackgroundTransparency = 1
	crestLbl.Font = FONT_TITLE
	crestLbl.Text = "✓"
	crestLbl.TextSize = 20
	crestLbl.TextColor3 = C_GOLD_HI
	crestLbl.Parent = crest

	local hTitle = Instance.new("TextLabel")
	hTitle.Position = UDim2.fromOffset(68, 10)
	hTitle.Size = UDim2.new(1, -130, 0, 22)
	hTitle.BackgroundTransparency = 1
	hTitle.Font = FONT_TITLE
	hTitle.TextXAlignment = Enum.TextXAlignment.Left
	hTitle.Text = "TASKS & DAILY JOBS"
	hTitle.TextSize = 18
	hTitle.TextColor3 = C_GOLD_HI
	hTitle.Parent = header

	local hSub = Instance.new("TextLabel")
	hSub.Position = UDim2.fromOffset(68, 34)
	hSub.Size = UDim2.new(1, -130, 0, 16)
	hSub.BackgroundTransparency = 1
	hSub.Font = FONT_BODY
	hSub.TextXAlignment = Enum.TextXAlignment.Left
	hSub.Text = "COMPLETED: 0  •  DAILY RESET IN 24:00:00"
	hSub.TextSize = 10.5
	hSub.TextColor3 = C_ASH
	hSub.Parent = header
	headerSubLbl = hSub

	local closeBtn = Instance.new("TextButton")
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -16, 0.5, 0)
	closeBtn.Size = UDim2.fromOffset(32, 32)
	closeBtn.BackgroundColor3 = C_INNER
	closeBtn.Font = FONT_TITLE
	closeBtn.Text = "X"
	closeBtn.TextSize = 14
	closeBtn.TextColor3 = C_BONE
	closeBtn.AutoButtonColor = false
	closeBtn.Parent = header
	makeCorner(closeBtn, 8)
	makeStroke(closeBtn, C_BORDER, 1.2)
	closeBtn.MouseButton1Click:Connect(function()
		AudioController.PlayClick()
		TaskBoardController.Close()
	end)

	local div = Instance.new("Frame")
	div.Position = UDim2.fromOffset(18, 66)
	div.Size = UDim2.new(1, -36, 0, 1)
	div.BackgroundColor3 = C_BORDER
	div.BackgroundTransparency = 0.35
	div.BorderSizePixel = 0
	div.Parent = card

	-- 2-Tab Navigation Rail (Left: RANDOM TASKS | Right: DAILY JOBS)
	local tabRail = Instance.new("Frame")
	tabRail.Position = UDim2.fromOffset(18, 75)
	tabRail.Size = UDim2.fromOffset(648, 38)
	tabRail.BackgroundColor3 = C_OBS_DEEP
	tabRail.Parent = card
	makeCorner(tabRail, 9)
	makeStroke(tabRail, C_BORDER, 1, 0.25)

	local tabDefs: { { Id: TaskTab, Label: string, X: number } } = {
		{ Id = "Random", Label = "RANDOM TASKS", X = 4 },
		{ Id = "Daily", Label = "DAILY JOBS (BIG REWARDS)", X = 326 },
	}
	for _, td in ipairs(tabDefs) do
		local tb = Instance.new("TextButton")
		tb.Name = "Tab_" .. td.Id
		tb.Position = UDim2.fromOffset(td.X, 4)
		tb.Size = UDim2.fromOffset(318, 30)
		tb.BackgroundColor3 = C_OBS_DEEP
		tb.Font = FONT_TITLE
		tb.Text = "  " .. td.Label
		tb.TextXAlignment = Enum.TextXAlignment.Left
		tb.TextSize = 11.5
		tb.TextColor3 = C_ASH
		tb.AutoButtonColor = false
		tb.Parent = tabRail
		makeCorner(tb, 7)
		makeStroke(tb, C_BORDER, 1, 0.2)

		local bdg = Instance.new("TextLabel")
		bdg.AnchorPoint = Vector2.new(1, 0.5)
		bdg.Position = UDim2.new(1, -6, 0.5, 0)
		bdg.Size = UDim2.fromOffset(72, 20)
		bdg.BackgroundColor3 = C_INNER
		bdg.Font = FONT_TITLE
		bdg.Text = "0/4"
		bdg.TextSize = 9.5
		bdg.TextColor3 = C_ASH
		bdg.Active = false
		bdg.Parent = tb
		makeCorner(bdg, 5)

		local tabId = td.Id
		tb.MouseButton1Click:Connect(function()
			AudioController.PlayClick()
			setActiveTab(tabId)
		end)

		tabButtons[tabId] = tb
		tabBadges[tabId] = bdg
	end

	-- Content Container
	local content = Instance.new("Frame")
	content.Position = UDim2.fromOffset(18, 123)
	content.Size = UDim2.fromOffset(648, 397)
	content.BackgroundTransparency = 1
	content.Parent = card

	-- =========================================================================
	-- TAB 1: DAILY TASKS (Hero Bonus Chest + 2x2 Daily Task Grid)
	-- =========================================================================
	local dailyPage = Instance.new("Frame")
	dailyPage.Name = "DailyPage"
	dailyPage.Size = UDim2.fromScale(1, 1)
	dailyPage.BackgroundTransparency = 1
	dailyPage.Visible = false
	dailyPage.Parent = content
	tabPages.Daily = dailyPage

	-- Grand Daily Bonus Chest Hero Banner (Y = 0..84)
	local bFrame = Instance.new("Frame")
	bFrame.Name = "DailyBonusBanner"
	bFrame.Size = UDim2.fromOffset(648, 84)
	bFrame.BackgroundColor3 = C_INNER
	bFrame.BorderSizePixel = 0
	bFrame.Parent = dailyPage
	makeCorner(bFrame, 10)
	bonusStroke = makeStroke(bFrame, C_GOLD_DIM, 1.5, 0.1)
	makeGradient(bFrame, Color3.fromRGB(34, 30, 50), C_OBS_DEEP, 90)
	bonusBanner = bFrame

	local bTitle = Instance.new("TextLabel")
	bTitle.Position = UDim2.fromOffset(14, 10)
	bTitle.Size = UDim2.fromOffset(470, 18)
	bTitle.BackgroundTransparency = 1
	bTitle.Font = FONT_TITLE
	bTitle.TextXAlignment = Enum.TextXAlignment.Left
	bTitle.Text = "GRAND DAILY BONUS CHEST  (0 / 4 DAILY CLAIMED)"
	bTitle.TextSize = 12.5
	bTitle.TextColor3 = C_GOLD_HI
	bTitle.Parent = bFrame
	bonusTitleLbl = bTitle

	local bRew = Instance.new("TextLabel")
	bRew.Position = UDim2.fromOffset(14, 31)
	bRew.Size = UDim2.fromOffset(470, 16)
	bRew.BackgroundTransparency = 1
	bRew.Font = FONT_BODY
	bRew.TextXAlignment = Enum.TextXAlignment.Left
	bRew.Text = "+750G  •  +110 REP  •  +8 FISH & SHRIMP  •  FULL ARMOR"
	bRew.TextSize = 10.5
	bRew.TextColor3 = C_BONE
	bRew.Parent = bFrame
	bonusRewardLbl = bRew

	table.clear(bonusPips)
	for pIdx = 1, TaskConfig.DAILY_TASK_COUNT do
		local pip = Instance.new("Frame")
		pip.Position = UDim2.fromOffset(14 + (pIdx - 1) * 112, 56)
		pip.Size = UDim2.fromOffset(104, 14)
		pip.BackgroundColor3 = Color3.fromRGB(36, 44, 62)
		pip.BorderSizePixel = 0
		pip.Parent = bFrame
		makeCorner(pip, 4)
		table.insert(bonusPips, pip)
	end

	local bBtn = Instance.new("TextButton")
	bBtn.AnchorPoint = Vector2.new(1, 0.5)
	bBtn.Position = UDim2.new(1, -14, 0.5, 0)
	bBtn.Size = UDim2.fromOffset(136, 42)
	bBtn.BackgroundColor3 = C_OBS_DEEP
	bBtn.Font = FONT_TITLE
	bBtn.Text = "0 / 4 DONE"
	bBtn.TextSize = 11.5
	bBtn.TextColor3 = C_ASH
	bBtn.AutoButtonColor = false
	bBtn.Parent = bFrame
	makeCorner(bBtn, 8)
	bonusClaimStroke = makeStroke(bBtn, C_BORDER, 1.3)
	bonusClaimBtn = bBtn
	bBtn.MouseButton1Click:Connect(function()
		if sendActionFn then
			sendActionFn("ClaimDailyTaskBonus", nil)
		end
	end)

	-- 2x2 Daily Task Cards (Y = 96..396)
	table.clear(dailyCards)
	for i = 1, TaskConfig.DAILY_TASK_COUNT do
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		local cx = col * (318 + 12)
		local cy = 96 + row * (144 + 12)

		local tile = Instance.new("Frame")
		tile.Name = "DailyTaskCard_" .. tostring(i)
		tile.Position = UDim2.fromOffset(cx, cy)
		tile.Size = UDim2.fromOffset(318, 144)
		tile.BackgroundColor3 = C_INNER
		tile.BorderSizePixel = 0
		tile.ClipsDescendants = true
		tile.Parent = dailyPage
		makeCorner(tile, 10)
		local cSt = makeStroke(tile, C_BORDER, 1.3, 0.15)
		makeGradient(tile, Color3.fromRGB(25, 30, 46), C_OBS_DEEP, 90)

		local tBar = Instance.new("Frame")
		tBar.Size = UDim2.new(1, 0, 0, 3)
		tBar.BackgroundColor3 = C_GOLD
		tBar.BorderSizePixel = 0
		tBar.Parent = tile

		local catChip = Instance.new("TextLabel")
		catChip.Position = UDim2.fromOffset(12, 11)
		catChip.Size = UDim2.fromOffset(74, 18)
		catChip.BackgroundColor3 = C_OBS_DEEP
		catChip.Font = FONT_TITLE
		catChip.Text = "BISTRO"
		catChip.TextSize = 9
		catChip.TextColor3 = C_GOLD
		catChip.Parent = tile
		makeCorner(catChip, 5)

		local pLbl = Instance.new("TextLabel")
		pLbl.AnchorPoint = Vector2.new(1, 0)
		pLbl.Position = UDim2.new(1, -12, 0, 11)
		pLbl.Size = UDim2.fromOffset(92, 18)
		pLbl.BackgroundTransparency = 1
		pLbl.Font = FONT_TITLE
		pLbl.TextXAlignment = Enum.TextXAlignment.Right
		pLbl.Text = "0 / 4"
		pLbl.TextSize = 11
		pLbl.TextColor3 = C_BONE
		pLbl.Parent = tile

		local titleL = Instance.new("TextLabel")
		titleL.Position = UDim2.fromOffset(12, 34)
		titleL.Size = UDim2.new(1, -24, 0, 18)
		titleL.BackgroundTransparency = 1
		titleL.Font = FONT_TITLE
		titleL.TextXAlignment = Enum.TextXAlignment.Left
		titleL.Text = "DAILY TASK"
		titleL.TextSize = 13
		titleL.TextColor3 = C_BONE
		titleL.Parent = tile

		local descL = Instance.new("TextLabel")
		descL.Position = UDim2.fromOffset(12, 53)
		descL.Size = UDim2.new(1, -24, 0, 26)
		descL.BackgroundTransparency = 1
		descL.Font = FONT_REG
		descL.TextWrapped = true
		descL.TextXAlignment = Enum.TextXAlignment.Left
		descL.TextYAlignment = Enum.TextYAlignment.Top
		descL.Text = ""
		descL.TextSize = 10
		descL.TextColor3 = C_ASH
		descL.Parent = tile

		local pBg = Instance.new("Frame")
		pBg.Position = UDim2.fromOffset(12, 83)
		pBg.Size = UDim2.new(1, -24, 0, 7)
		pBg.BackgroundColor3 = C_OBS_DEEP
		pBg.BorderSizePixel = 0
		pBg.ClipsDescendants = true
		pBg.Parent = tile
		makeCorner(pBg, 4)

		local pFill = Instance.new("Frame")
		pFill.Size = UDim2.fromScale(0, 1)
		pFill.BackgroundColor3 = C_GOLD
		pFill.BorderSizePixel = 0
		pFill.Parent = pBg
		makeCorner(pFill, 4)

		local rewL = Instance.new("TextLabel")
		rewL.Position = UDim2.fromOffset(12, 95)
		rewL.Size = UDim2.new(1, -142, 0, 34)
		rewL.BackgroundTransparency = 1
		rewL.Font = FONT_BODY
		rewL.TextWrapped = true
		rewL.TextXAlignment = Enum.TextXAlignment.Left
		rewL.Text = "+200G • +30 REP"
		rewL.TextSize = 9.5
		rewL.TextColor3 = C_GOLD_HI
		rewL.Parent = tile

		local claimBtn = Instance.new("TextButton")
		claimBtn.AnchorPoint = Vector2.new(1, 1)
		claimBtn.Position = UDim2.new(1, -12, 1, -10)
		claimBtn.Size = UDim2.fromOffset(118, 30)
		claimBtn.BackgroundColor3 = C_OBS_DEEP
		claimBtn.Font = FONT_TITLE
		claimBtn.Text = "IN PROGRESS"
		claimBtn.TextSize = 10
		claimBtn.TextColor3 = C_ASH
		claimBtn.AutoButtonColor = false
		claimBtn.Parent = tile
		makeCorner(claimBtn, 7)
		local cbSt = makeStroke(claimBtn, C_BORDER, 1.1)

		local slotIdx = i
		claimBtn.MouseButton1Click:Connect(function()
			if sendActionFn then
				sendActionFn("ClaimTask", { Pool = "Daily", SlotIndex = slotIdx })
			end
		end)

		table.insert(dailyCards, {
			SlotIndex = i,
			Card = tile,
			CardStroke = cSt,
			TopBar = tBar,
			CatChip = catChip,
			TitleLbl = titleL,
			DescLbl = descL,
			RewardLbl = rewL,
			ProgLbl = pLbl,
			ProgFill = pFill,
			ClaimBtn = claimBtn,
			ClaimStroke = cbSt,
		})
	end

	-- =========================================================================
	-- TAB 2: RANDOM JOBS (Always-Fresh Infinite Street Tasks + Free Reroll!)
	-- =========================================================================
	local randomPage = Instance.new("Frame")
	randomPage.Name = "RandomPage"
	randomPage.Size = UDim2.fromScale(1, 1)
	randomPage.BackgroundTransparency = 1
	randomPage.Visible = true
	randomPage.Parent = content
	tabPages.Random = randomPage

	local rTopBar = Instance.new("Frame")
	rTopBar.Size = UDim2.fromOffset(648, 38)
	rTopBar.BackgroundColor3 = C_INNER
	rTopBar.Parent = randomPage
	makeCorner(rTopBar, 8)
	makeStroke(rTopBar, C_BORDER, 1, 0.25)

	local rInfo = Instance.new("TextLabel")
	rInfo.Position = UDim2.fromOffset(12, 0)
	rInfo.Size = UDim2.new(1, -180, 1, 0)
	rInfo.BackgroundTransparency = 1
	rInfo.Font = FONT_BODY
	rInfo.TextXAlignment = Enum.TextXAlignment.Left
	rInfo.Text = "Quick small-to-medium street tasks • 30m cooldown per slot after claiming!"
	rInfo.TextSize = 10.5
	rInfo.TextColor3 = C_BONE
	rInfo.Parent = rTopBar
	randomInfoLbl = rInfo

	local rPill = Instance.new("TextLabel")
	rPill.AnchorPoint = Vector2.new(1, 0.5)
	rPill.Position = UDim2.new(1, -8, 0.5, 0)
	rPill.Size = UDim2.fromOffset(156, 24)
	rPill.BackgroundColor3 = Color3.fromRGB(22, 46, 62)
	rPill.Font = FONT_TITLE
	rPill.Text = "FREE REROLL READY"
	rPill.TextSize = 9.5
	rPill.TextColor3 = C_CYAN
	rPill.Parent = rTopBar
	makeCorner(rPill, 6)
	randomRerollPill = rPill

	table.clear(randomRows)
	for i = 1, TaskConfig.RANDOM_TASK_COUNT do
		local ry = 48 + (i - 1) * 116
		local row = Instance.new("Frame")
		row.Name = "RandomJobRow_" .. tostring(i)
		row.Position = UDim2.fromOffset(0, ry)
		row.Size = UDim2.fromOffset(648, 106)
		row.BackgroundColor3 = C_INNER
		row.BorderSizePixel = 0
		row.ClipsDescendants = true
		row.Parent = randomPage
		makeCorner(row, 10)
		local rSt = makeStroke(row, C_BORDER, 1.3, 0.15)
		makeGradient(row, Color3.fromRGB(25, 30, 46), C_OBS_DEEP, 90)

		local sideBar = Instance.new("Frame")
		sideBar.Size = UDim2.new(0, 4, 1, 0)
		sideBar.BackgroundColor3 = C_GREEN
		sideBar.BorderSizePixel = 0
		sideBar.Parent = row

		local catChip = Instance.new("TextLabel")
		catChip.Position = UDim2.fromOffset(16, 10)
		catChip.Size = UDim2.fromOffset(78, 18)
		catChip.BackgroundColor3 = C_OBS_DEEP
		catChip.Font = FONT_TITLE
		catChip.Text = "HUSTLE"
		catChip.TextSize = 9
		catChip.TextColor3 = C_GREEN
		catChip.Parent = row
		makeCorner(catChip, 5)

		local titleL = Instance.new("TextLabel")
		titleL.Position = UDim2.fromOffset(102, 9)
		titleL.Size = UDim2.fromOffset(320, 20)
		titleL.BackgroundTransparency = 1
		titleL.Font = FONT_TITLE
		titleL.TextXAlignment = Enum.TextXAlignment.Left
		titleL.Text = "RANDOM JOB"
		titleL.TextSize = 13.5
		titleL.TextColor3 = C_BONE
		titleL.Parent = row

		local descL = Instance.new("TextLabel")
		descL.Position = UDim2.fromOffset(16, 33)
		descL.Size = UDim2.fromOffset(440, 18)
		descL.BackgroundTransparency = 1
		descL.Font = FONT_REG
		descL.TextXAlignment = Enum.TextXAlignment.Left
		descL.TextTruncate = Enum.TextTruncate.AtEnd
		descL.Text = ""
		descL.TextSize = 11
		descL.TextColor3 = C_ASH
		descL.Parent = row

		local pBg = Instance.new("Frame")
		pBg.Position = UDim2.fromOffset(16, 58)
		pBg.Size = UDim2.fromOffset(370, 9)
		pBg.BackgroundColor3 = C_OBS_DEEP
		pBg.BorderSizePixel = 0
		pBg.ClipsDescendants = true
		pBg.Parent = row
		makeCorner(pBg, 5)

		local pFill = Instance.new("Frame")
		pFill.Size = UDim2.fromScale(0, 1)
		pFill.BackgroundColor3 = C_GREEN
		pFill.BorderSizePixel = 0
		pFill.Parent = pBg
		makeCorner(pFill, 5)

		local pLbl = Instance.new("TextLabel")
		pLbl.Position = UDim2.fromOffset(394, 54)
		pLbl.Size = UDim2.fromOffset(72, 16)
		pLbl.BackgroundTransparency = 1
		pLbl.Font = FONT_TITLE
		pLbl.TextXAlignment = Enum.TextXAlignment.Left
		pLbl.Text = "0 / 1"
		pLbl.TextSize = 11
		pLbl.TextColor3 = C_BONE
		pLbl.Parent = row

		local rewL = Instance.new("TextLabel")
		rewL.Position = UDim2.fromOffset(16, 76)
		rewL.Size = UDim2.fromOffset(430, 18)
		rewL.BackgroundTransparency = 1
		rewL.Font = FONT_BODY
		rewL.TextXAlignment = Enum.TextXAlignment.Left
		rewL.Text = "+250G  •  +35 REP  •  +70 XP"
		rewL.TextSize = 10.5
		rewL.TextColor3 = C_GOLD_HI
		rewL.Parent = row

		local claimBtn = Instance.new("TextButton")
		claimBtn.AnchorPoint = Vector2.new(1, 0)
		claimBtn.Position = UDim2.new(1, -14, 0, 16)
		claimBtn.Size = UDim2.fromOffset(132, 34)
		claimBtn.BackgroundColor3 = C_OBS_DEEP
		claimBtn.Font = FONT_TITLE
		claimBtn.Text = "0 / 1"
		claimBtn.TextSize = 10.5
		claimBtn.TextColor3 = C_ASH
		claimBtn.AutoButtonColor = false
		claimBtn.Parent = row
		makeCorner(claimBtn, 8)
		local cbSt = makeStroke(claimBtn, C_BORDER, 1.2)

		local rerollBtn = Instance.new("TextButton")
		rerollBtn.AnchorPoint = Vector2.new(1, 1)
		rerollBtn.Position = UDim2.new(1, -14, 1, -14)
		rerollBtn.Size = UDim2.fromOffset(132, 30)
		rerollBtn.BackgroundColor3 = Color3.fromRGB(22, 36, 54)
		rerollBtn.Font = FONT_TITLE
		rerollBtn.Text = "REROLL"
		rerollBtn.TextSize = 10
		rerollBtn.TextColor3 = C_CYAN
		rerollBtn.AutoButtonColor = false
		rerollBtn.Parent = row
		makeCorner(rerollBtn, 7)
		local rrSt = makeStroke(rerollBtn, C_CYAN, 1.1)

		local slotIdx = i
		claimBtn.MouseButton1Click:Connect(function()
			if sendActionFn then
				sendActionFn("ClaimTask", { Pool = "Random", SlotIndex = slotIdx })
			end
		end)
		rerollBtn.MouseButton1Click:Connect(function()
			if sendActionFn then
				sendActionFn("RerollRandomTask", slotIdx)
			end
		end)

		table.insert(randomRows, {
			SlotIndex = i,
			Card = row,
			CardStroke = rSt,
			SideBar = sideBar,
			CatChip = catChip,
			TitleLbl = titleL,
			DescLbl = descL,
			RewardLbl = rewL,
			ProgLbl = pLbl,
			ProgFill = pFill,
			ClaimBtn = claimBtn,
			ClaimStroke = cbSt,
			RerollBtn = rerollBtn,
			RerollStroke = rrSt,
		})
	end

	-- Live 0.4s timer & pulse refresh
	local accum = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accum += dt
		if accum >= 0.4 then
			accum = 0
			refreshUI()
		end
	end)

	local function bindResize(): ()
		local cam = Workspace.CurrentCamera
		if cam then
			cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale)
		end
	end
	bindResize()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindResize)
	pg:GetAttributeChangedSignal("FoodEmpireHUDScale"):Connect(updateResponsiveScale)

	setActiveTab("Random")
	refreshUI()
	updateResponsiveScale()
end

return TaskBoardController
