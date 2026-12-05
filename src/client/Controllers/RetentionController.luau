--!strict

-- RetentionController:
-- AAA 3-Tab "SYNDICATE REWARDS VAULT"
--   Tab 1: PLAYTIME GIFTS (6-tier 3x2 visual treasure chest grid + live session timer)
--   Tab 2: WEEKLY LOGIN   (7-day daily login streak calendar + Day 7 Grand Jackpot hero banner)
--   Tab 3: PROMO CODES    (Syndicate Code Vault + interactive launch code cards + inline feedback)
-- Plus sleek zero-overlap bottom-left "GIFTS & WEEKLY" HUD dock pill directly above Empire Menu Dock!

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local RetentionConfig = require(
	ReplicatedStorage:WaitForChild("shared"):WaitForChild("config"):WaitForChild("RetentionConfig")
)
local AudioController = require("./AudioController")

export type SendActionFn = (action: string, arg: any?) -> ()
export type VaultTab = "Playtime" | "Weekly" | "Codes"

local RetentionController = {}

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
local C_RED = Color3.fromRGB(224, 58, 72)

type PlaytimeCardUI = {
	Index: number,
	Spec: RetentionConfig.PlaytimeGiftTier,
	Card: Frame,
	CardStroke: UIStroke,
	GlowBg: Frame,
	ChestHolder: Frame,
	DoneOverlay: TextLabel,
	ProgressFill: Frame,
	ClaimBtn: TextButton,
	ClaimStroke: UIStroke,
}

type WeeklyCardUI = {
	Day: number,
	Spec: RetentionConfig.WeeklyGiftDay,
	Card: Frame,
	CardStroke: UIStroke,
	StatusChip: TextLabel,
	ActionBtn: TextButton,
	ActionStroke: UIStroke,
	GlowBg: Frame?,
}

type PromoCardUI = {
	Code: string,
	CardStroke: UIStroke,
	UseBtn: TextButton,
	UseStroke: UIStroke,
}

local initialized = false
local isOpen = false
local activeTab: VaultTab = "Playtime"
local sendActionFn: SendActionFn? = nil
local onBeforeOpen: (() -> ())? = nil

-- Live Playtime State
local baseSessionSec = 0
local lastSyncClock = os.clock()
local claimedTiersMap: { [number]: boolean } = {}

-- Live Weekly Login State (synced from PrestigeVault snapshot)
local weeklyStreak = 0
local weeklyCanClaim = true
local weeklyNextDay = 1
local weeklyResetSec = 86400
local weeklySyncClock = os.clock()

-- Live Promo Code State
local redeemedCount = 0
local redeemedCodesMap: { [string]: boolean } = {}

-- HUD Dock Pill Refs
local hudBtn: TextButton? = nil
local hudStroke: UIStroke? = nil
local hudTitleLbl: TextLabel? = nil
local hudBadgeLbl: TextLabel? = nil

-- Modal & Tab Refs
local overlayScale: UIScale? = nil
local backdrop: TextButton? = nil
local cardScale: UIScale? = nil
local tabButtons: { [VaultTab]: TextButton } = {}
local tabBadges: { [VaultTab]: TextLabel } = {}
local tabPages: { [VaultTab]: Frame } = {}

-- Playtime Tab Refs
local sessionTimeLbl: TextLabel? = nil
local playtimeStatusPill: TextLabel? = nil
local playtimeCards: { PlaytimeCardUI } = {}

-- Weekly Tab Refs
local weeklyStreakLbl: TextLabel? = nil
local weeklyStatusPill: TextLabel? = nil
local weeklyStreakPips: { Frame } = {}
local weeklyCards: { WeeklyCardUI } = {}

-- Codes Tab Refs
local codeInputBox: TextBox? = nil
local codeCountLbl: TextLabel? = nil
local codeFeedbackLbl: TextLabel? = nil
local promoCards: { PromoCardUI } = {}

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

local function makeGradient(parent: Instance, topColor: Color3, botColor: Color3, rotation: number?): UIGradient
	local g = Instance.new("UIGradient")
	g.Rotation = rotation or 90
	g.Color = ColorSequence.new(topColor, botColor)
	g.Parent = parent
	return g
end

local function getLiveSessionSeconds(): number
	return baseSessionSec + math.max(0, os.clock() - lastSyncClock)
end

local function getLiveResetSeconds(): number
	local elapsed = math.max(0, os.clock() - weeklySyncClock)
	local rem = weeklyResetSec - elapsed
	if rem <= 0 then
		return 86400 - (math.floor(-rem) % 86400)
	end
	return rem
end

local function formatMMSS(sec: number): string
	local s = math.max(0, math.ceil(sec))
	return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

local function formatHHMMSS(sec: number): string
	local s = math.max(0, math.floor(sec))
	local h = math.floor(s / 3600)
	local m = math.floor((s % 3600) / 60)
	local r = s % 60
	return string.format("%02d:%02d:%02d", h, m, r)
end

-- Crisp geometric vector-style 3D-look Treasure Chest emblem built with pure Luau frames (zero broken asset IDs!)
local function buildChestEmblem(parent: Instance, accent: Color3, sizeScale: number): (Frame, Frame)
	local w = math.floor(56 * sizeScale)
	local h = math.floor(44 * sizeScale)

	local glow = Instance.new("Frame")
	glow.Name = "AuraGlow"
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	glow.Size = UDim2.fromOffset(math.floor(78 * sizeScale), math.floor(48 * sizeScale))
	glow.BackgroundColor3 = accent
	glow.BackgroundTransparency = 0.78
	glow.BorderSizePixel = 0
	glow.Parent = parent
	makeCorner(glow, math.floor(24 * sizeScale))

	local holder = Instance.new("Frame")
	holder.Name = "ChestEmblem"
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Size = UDim2.fromOffset(w, h)
	holder.BackgroundTransparency = 1
	holder.Parent = parent

	-- Lower chest body
	local body = Instance.new("Frame")
	body.AnchorPoint = Vector2.new(0.5, 1)
	body.Position = UDim2.new(0.5, 0, 1, -2)
	body.Size = UDim2.fromOffset(math.floor(46 * sizeScale), math.floor(26 * sizeScale))
	body.BackgroundColor3 = accent:Lerp(C_OBS_DEEP, 0.45)
	body.BorderSizePixel = 0
	body.Parent = holder
	makeCorner(body, math.floor(6 * sizeScale))
	makeStroke(body, C_GOLD, math.max(1.2, 1.5 * sizeScale), 0.15)
	makeGradient(body, accent:Lerp(Color3.new(1, 1, 1), 0.08), accent:Lerp(C_OBS_DEEP, 0.65), 90)

	-- Vertical gold trim straps
	for _, xOff in ipairs({ -12, 12 }) do
		local strap = Instance.new("Frame")
		strap.AnchorPoint = Vector2.new(0.5, 0)
		strap.Position = UDim2.new(0.5, math.floor(xOff * sizeScale), 0, 0)
		strap.Size = UDim2.new(0, math.max(3, math.floor(4 * sizeScale)), 1, 0)
		strap.BackgroundColor3 = C_GOLD
		strap.BorderSizePixel = 0
		strap.Parent = body
	end

	-- Upper chest lid
	local lid = Instance.new("Frame")
	lid.AnchorPoint = Vector2.new(0.5, 0)
	lid.Position = UDim2.new(0.5, 0, 0, math.floor(3 * sizeScale))
	lid.Size = UDim2.fromOffset(math.floor(52 * sizeScale), math.floor(15 * sizeScale))
	lid.BackgroundColor3 = accent
	lid.BorderSizePixel = 0
	lid.Parent = holder
	makeCorner(lid, math.floor(6 * sizeScale))
	makeStroke(lid, C_GOLD_HI, math.max(1.2, 1.5 * sizeScale), 0.1)
	makeGradient(lid, accent:Lerp(Color3.new(1, 1, 1), 0.30), accent:Lerp(C_OBS_DEEP, 0.35), 90)

	-- Glowing gold center clasp lock
	local clasp = Instance.new("Frame")
	clasp.AnchorPoint = Vector2.new(0.5, 0.5)
	clasp.Position = UDim2.new(0.5, 0, 0, math.floor(19 * sizeScale))
	clasp.Size = UDim2.fromOffset(math.floor(12 * sizeScale), math.floor(12 * sizeScale))
	clasp.BackgroundColor3 = C_GOLD_HI
	clasp.BorderSizePixel = 0
	clasp.ZIndex = 3
	clasp.Parent = holder
	makeCorner(clasp, math.floor(4 * sizeScale))
	makeStroke(clasp, C_OBS_DEEP, 1.4, 0)

	local gem = Instance.new("Frame")
	gem.AnchorPoint = Vector2.new(0.5, 0.5)
	gem.Position = UDim2.fromScale(0.5, 0.5)
	gem.Size = UDim2.fromOffset(math.floor(5 * sizeScale), math.floor(5 * sizeScale))
	gem.BackgroundColor3 = accent:Lerp(Color3.new(1, 1, 1), 0.4)
	gem.BorderSizePixel = 0
	gem.ZIndex = 4
	gem.Parent = clasp
	makeCorner(gem, 3)

	return holder, glow
end

local function setActiveTab(tab: VaultTab): ()
	activeTab = tab
	for key, page in pairs(tabPages) do
		page.Visible = (key == tab)
	end
	for key, btn in pairs(tabButtons) do
		local isAct = (key == tab)
		local grad = btn:FindFirstChildOfClass("UIGradient")
		local st = btn:FindFirstChildOfClass("UIStroke")
		if isAct then
			btn.BackgroundColor3 = C_GOLD
			btn.BackgroundTransparency = 0
			btn.TextColor3 = Color3.fromRGB(14, 16, 24)
			if grad then grad.Enabled = true end
			if st then
				st.Color = C_GOLD_HI
				st.Transparency = 0.05
			end
		else
			btn.BackgroundColor3 = C_INNER
			btn.BackgroundTransparency = 0.25
			btn.TextColor3 = C_ASH
			if grad then grad.Enabled = false end
			if st then
				st.Color = C_BORDER
				st.Transparency = 0.45
			end
		end
	end
end

local function refreshUI(): ()
	local now = os.clock()
	local pulse = 0.5 + 0.5 * math.sin(now * 6.2)

	-- 1. Refresh Playtime Gifts Grid
	local elapsed = getLiveSessionSeconds()
	local playtimeReady = 0
	local playtimeClaimed = 0
	local nextLockedRem: number? = nil
	local totalTiers = #RetentionConfig.PLAYTIME_GIFTS

	for _, c in ipairs(playtimeCards) do
		local claimed = claimedTiersMap[c.Index] == true
		local unlocked = elapsed >= c.Spec.Seconds
		local frac = math.clamp(elapsed / math.max(1, c.Spec.Seconds), 0, 1)
		c.ProgressFill.Size = UDim2.fromScale(if claimed then 1 else frac, 1)

		if claimed then
			playtimeClaimed += 1
			c.DoneOverlay.Visible = true
			c.GlowBg.BackgroundTransparency = 0.90
			c.CardStroke.Color = Color3.fromRGB(40, 96, 66)
			c.CardStroke.Thickness = 1.2
			c.ProgressFill.BackgroundColor3 = C_GREEN
			c.ClaimBtn.Text = "CLAIMED ✓"
			c.ClaimBtn.BackgroundColor3 = C_GREEN_DARK
			c.ClaimBtn.TextColor3 = C_GREEN
			c.ClaimStroke.Color = Color3.fromRGB(48, 128, 84)
		elseif unlocked then
			playtimeReady += 1
			c.DoneOverlay.Visible = false
			c.GlowBg.BackgroundTransparency = 0.58 - (pulse * 0.16)
			c.CardStroke.Color = C_GREEN:Lerp(C_GOLD_HI, pulse)
			c.CardStroke.Thickness = 2.0
			c.ProgressFill.BackgroundColor3 = C_GREEN
			c.ClaimBtn.Text = "CLAIM CHEST!"
			c.ClaimBtn.BackgroundColor3 = C_GREEN
			c.ClaimBtn.TextColor3 = Color3.fromRGB(10, 20, 14)
			c.ClaimStroke.Color = C_GOLD_HI
		else
			local rem = c.Spec.Seconds - elapsed
			if nextLockedRem == nil or rem < nextLockedRem then
				nextLockedRem = rem
			end
			c.DoneOverlay.Visible = false
			c.GlowBg.BackgroundTransparency = 0.82
			c.CardStroke.Color = c.Spec.AccentColor:Lerp(C_BORDER, 0.55)
			c.CardStroke.Thickness = 1.2
			c.ProgressFill.BackgroundColor3 = c.Spec.AccentColor
			c.ClaimBtn.Text = formatMMSS(rem)
			c.ClaimBtn.BackgroundColor3 = C_OBS_DEEP
			c.ClaimBtn.TextColor3 = C_GOLD
			c.ClaimStroke.Color = C_GOLD_DIM
		end
	end

	if sessionTimeLbl then
		sessionTimeLbl.Text = string.format("SESSION: %s   •   CLAIMED: %d / %d CHESTS", formatMMSS(elapsed), playtimeClaimed, totalTiers)
	end
	if playtimeStatusPill then
		if playtimeReady > 0 then
			playtimeStatusPill.Text = string.format("%d CHEST%s READY!", playtimeReady, if playtimeReady == 1 then "" else "S")
			playtimeStatusPill.BackgroundColor3 = C_GREEN
			playtimeStatusPill.TextColor3 = Color3.fromRGB(10, 20, 14)
		elseif nextLockedRem ~= nil then
			playtimeStatusPill.Text = "NEXT CHEST: " .. formatMMSS(nextLockedRem)
			playtimeStatusPill.BackgroundColor3 = C_OBS_DEEP
			playtimeStatusPill.TextColor3 = C_GOLD_HI
		else
			playtimeStatusPill.Text = "ALL 6 CHESTS CLAIMED!"
			playtimeStatusPill.BackgroundColor3 = Color3.fromRGB(36, 30, 14)
			playtimeStatusPill.TextColor3 = C_GOLD_HI
		end
	end

	-- 2. Refresh 7-Day Weekly Login Calendar
	local completedDays = if weeklyCanClaim then math.max(0, weeklyNextDay - 1) else math.clamp(weeklyStreak, 0, 7)
	for i, pip in ipairs(weeklyStreakPips) do
		if i <= completedDays then
			pip.BackgroundColor3 = C_GOLD
		elseif weeklyCanClaim and i == weeklyNextDay then
			pip.BackgroundColor3 = C_GREEN:Lerp(C_GOLD_HI, pulse)
		else
			pip.BackgroundColor3 = Color3.fromRGB(36, 42, 58)
		end
	end

	if weeklyStreakLbl then
		weeklyStreakLbl.Text = string.format("7-DAY WEEKLY STREAK:  DAY %d / 7", math.clamp(if weeklyCanClaim then weeklyNextDay else weeklyStreak, 1, 7))
	end
	if weeklyStatusPill then
		if weeklyCanClaim then
			weeklyStatusPill.Text = string.format("DAY %d GIFT READY!", weeklyNextDay)
			weeklyStatusPill.BackgroundColor3 = C_GREEN
			weeklyStatusPill.TextColor3 = Color3.fromRGB(10, 20, 14)
		else
			weeklyStatusPill.Text = "NEXT GIFT: " .. formatHHMMSS(getLiveResetSeconds())
			weeklyStatusPill.BackgroundColor3 = C_OBS_DEEP
			weeklyStatusPill.TextColor3 = C_GOLD_HI
		end
	end

	for _, w in ipairs(weeklyCards) do
		local isClaimed = w.Day <= completedDays
		local isTodayReady = weeklyCanClaim and (w.Day == weeklyNextDay)
		local isDay7 = (w.Day == 7)

		if isClaimed then
			w.StatusChip.Text = if isDay7 then "DAY 7  •  JACKPOT CLAIMED ✓" else "CLAIMED ✓"
			w.StatusChip.BackgroundColor3 = C_GREEN_DARK
			w.StatusChip.TextColor3 = C_GREEN
			w.CardStroke.Color = Color3.fromRGB(44, 114, 76)
			w.CardStroke.Thickness = 1.3
			w.ActionBtn.Text = "CLAIMED ✓"
			w.ActionBtn.BackgroundColor3 = C_GREEN_DARK
			w.ActionBtn.TextColor3 = C_GREEN
			w.ActionStroke.Color = Color3.fromRGB(44, 114, 76)
			if w.GlowBg then w.GlowBg.BackgroundTransparency = 0.88 end
		elseif isTodayReady then
			w.StatusChip.Text = if isDay7 then "DAY 7  •  READY TO CLAIM!" else "TODAY!"
			w.StatusChip.BackgroundColor3 = C_GOLD
			w.StatusChip.TextColor3 = Color3.fromRGB(14, 16, 24)
			w.CardStroke.Color = C_GREEN:Lerp(C_GOLD_HI, pulse)
			w.CardStroke.Thickness = 2.2
			w.ActionBtn.Text = if isDay7 then "CLAIM JACKPOT!" else string.format("CLAIM DAY %d!", w.Day)
			w.ActionBtn.BackgroundColor3 = C_GREEN
			w.ActionBtn.TextColor3 = Color3.fromRGB(10, 20, 14)
			w.ActionStroke.Color = C_GOLD_HI
			if w.GlowBg then w.GlowBg.BackgroundTransparency = 0.56 - (pulse * 0.16) end
		else
			local daysAway = math.max(1, w.Day - (if weeklyCanClaim then weeklyNextDay else completedDays))
			w.StatusChip.Text = if isDay7 then "DAY 7  •  GRAND WEEKLY JACKPOT" else "LOCKED"
			w.StatusChip.BackgroundColor3 = if isDay7 then Color3.fromRGB(62, 46, 16) else C_OBS_DEEP
			w.StatusChip.TextColor3 = if isDay7 then C_GOLD_HI else C_ASH
			w.CardStroke.Color = if isDay7 then C_GOLD_DIM else C_BORDER
			w.CardStroke.Thickness = if isDay7 then 1.6 else 1.1
			w.ActionBtn.Text = if isDay7
				then string.format("%d DAY%s LEFT", daysAway, if daysAway == 1 then "" else "S")
				else string.format("DAY %d LOGIN", w.Day)
			w.ActionBtn.BackgroundColor3 = C_OBS_DEEP
			w.ActionBtn.TextColor3 = if isDay7 then C_GOLD else C_ASH
			w.ActionStroke.Color = if isDay7 then C_GOLD_DIM else C_BORDER
			if w.GlowBg then w.GlowBg.BackgroundTransparency = 0.80 end
		end
	end

	-- 3. Refresh Promo Codes Tab
	local totalCodes = #RetentionConfig.PROMO_CODE_ORDER
	if codeCountLbl then
		codeCountLbl.Text = string.format("REDEEMED: %d / %d", redeemedCount, totalCodes)
	end
	for _, pc in ipairs(promoCards) do
		local used = redeemedCodesMap[pc.Code] == true
		if used then
			pc.CardStroke.Color = Color3.fromRGB(44, 114, 76)
			pc.UseBtn.Text = "CLAIMED ✓"
			pc.UseBtn.BackgroundColor3 = C_GREEN_DARK
			pc.UseBtn.TextColor3 = C_GREEN
			pc.UseStroke.Color = Color3.fromRGB(44, 114, 76)
		else
			pc.CardStroke.Color = C_GOLD_DIM
			pc.UseBtn.Text = "USE CODE"
			pc.UseBtn.BackgroundColor3 = C_OBS_DEEP
			pc.UseBtn.TextColor3 = C_GOLD_HI
			pc.UseStroke.Color = C_GOLD
		end
	end

	-- 4. Refresh Tab Badges
	local ptBadge = tabBadges.Playtime
	if ptBadge then
		if playtimeReady > 0 then
			ptBadge.Visible = true
			ptBadge.Text = string.format("%d!", playtimeReady)
			ptBadge.BackgroundColor3 = C_GREEN
			ptBadge.TextColor3 = Color3.fromRGB(10, 20, 14)
		else
			ptBadge.Visible = true
			ptBadge.Text = string.format("%d/%d", playtimeClaimed, totalTiers)
			ptBadge.BackgroundColor3 = C_OBS_DEEP
			ptBadge.TextColor3 = C_GOLD
		end
	end

	local wkBadge = tabBadges.Weekly
	if wkBadge then
		if weeklyCanClaim then
			wkBadge.Visible = true
			wkBadge.Text = "CLAIM!"
			wkBadge.BackgroundColor3 = C_GREEN
			wkBadge.TextColor3 = Color3.fromRGB(10, 20, 14)
		else
			wkBadge.Visible = true
			wkBadge.Text = string.format("%d/7", completedDays)
			wkBadge.BackgroundColor3 = C_OBS_DEEP
			wkBadge.TextColor3 = C_GOLD
		end
	end

	local cdBadge = tabBadges.Codes
	if cdBadge then
		cdBadge.Visible = true
		cdBadge.Text = string.format("%d/%d", redeemedCount, totalCodes)
		cdBadge.BackgroundColor3 = C_OBS_DEEP
		cdBadge.TextColor3 = C_GOLD
	end

	-- 5. Refresh Bottom-Left HUD Dock Pill (unified count of Playtime + Weekly Ready!)
	local totalReady = playtimeReady + (if weeklyCanClaim then 1 else 0)
	if hudBtn and hudStroke and hudTitleLbl and hudBadgeLbl then
		hudTitleLbl.Text = "GIFTS & WEEKLY"
		if totalReady > 0 then
			hudTitleLbl.TextColor3 = C_GOLD_HI
			hudBadgeLbl.Text = string.format("%d READY!", totalReady)
			hudBadgeLbl.BackgroundColor3 = C_GREEN
			hudBadgeLbl.TextColor3 = Color3.fromRGB(10, 20, 14)
			hudStroke.Color = C_GREEN:Lerp(C_GOLD_HI, pulse)
		elseif nextLockedRem ~= nil then
			hudTitleLbl.TextColor3 = C_GOLD
			hudBadgeLbl.Text = formatMMSS(nextLockedRem)
			hudBadgeLbl.BackgroundColor3 = C_INNER
			hudBadgeLbl.TextColor3 = C_BONE
			hudStroke.Color = C_GOLD_DIM
		else
			hudTitleLbl.TextColor3 = C_GOLD
			hudBadgeLbl.Text = "VAULT [I]"
			hudBadgeLbl.BackgroundColor3 = C_INNER
			hudBadgeLbl.TextColor3 = C_GOLD_HI
			hudStroke.Color = C_GOLD_DIM
		end
	end
end

local function updateResponsiveScale(): ()
	local cam = Workspace.CurrentCamera
	if not cam or not overlayScale then return end
	local vp = cam.ViewportSize
	if vp.X <= 1 or vp.Y <= 1 then return end
	local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
	local scaleAttr = if pg then pg:GetAttribute("FoodEmpireHUDScale") else nil
	local baseScale = if typeof(scaleAttr) == "number" and scaleAttr > 0.1
		then scaleAttr
		else math.clamp(math.min(vp.X / 1360, vp.Y / 760), 0.62, 1.15)
	local fitScale = math.min((vp.X - 36) / 684, (vp.Y - 36) / 536)
	overlayScale.Scale = math.clamp(math.min(baseScale, fitScale), 0.52, 1.12)
end

function RetentionController.IsOpen(): boolean
	return isOpen
end

function RetentionController.SetTab(tab: VaultTab): ()
	setActiveTab(tab)
	refreshUI()
end

function RetentionController.ShowFeedback(success: boolean, message: string): ()
	if not codeFeedbackLbl then
		return
	end
	codeFeedbackLbl.Text = message
	codeFeedbackLbl.TextColor3 = if success then C_GREEN else C_RED
end

function RetentionController.Open(requestedTab: VaultTab?): ()
	if isOpen or not backdrop or not cardScale then return end
	if onBeforeOpen then onBeforeOpen() end
	isOpen = true
	AudioController.PlayClick()

	if requestedTab then
		setActiveTab(requestedTab)
	else
		-- Smart tab focus: jump to whichever tab has an unclaimed reward ready!
		local elapsed = getLiveSessionSeconds()
		local hasPlaytimeReady = false
		for _, spec in ipairs(RetentionConfig.PLAYTIME_GIFTS) do
			if not claimedTiersMap[spec.Index] and elapsed >= spec.Seconds then
				hasPlaytimeReady = true
				break
			end
		end
		if hasPlaytimeReady then
			setActiveTab("Playtime")
		elseif weeklyCanClaim then
			setActiveTab("Weekly")
		else
			setActiveTab(activeTab)
		end
	end

	refreshUI()
	updateResponsiveScale()
	backdrop.Visible = true
	cardScale.Scale = 0.93
	TweenService:Create(cardScale, TweenInfo.new(0.17, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

function RetentionController.Close(): ()
	if not isOpen or not backdrop or not cardScale then return end
	isOpen = false
	local bd = backdrop
	local sc = cardScale
	local tw = TweenService:Create(sc, TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.94 })
	tw.Completed:Connect(function()
		if not isOpen and bd then bd.Visible = false end
	end)
	tw:Play()
end

function RetentionController.Toggle(): ()
	if isOpen then RetentionController.Close() else RetentionController.Open() end
end

function RetentionController.Update(state: { [string]: any }): ()
	local ret = state.Retention
	if typeof(ret) == "table" then
		if typeof(ret.SessionSeconds) == "number" then
			baseSessionSec = ret.SessionSeconds
			lastSyncClock = os.clock()
		end
		if typeof(ret.ClaimedTiers) == "table" then
			table.clear(claimedTiersMap)
			for k, v in pairs(ret.ClaimedTiers) do
				local idx = tonumber(k)
				if idx and v == true then
					claimedTiersMap[idx] = true
				end
			end
		end
		if typeof(ret.RedeemedCount) == "number" then
			redeemedCount = ret.RedeemedCount
		end
		if typeof(ret.RedeemedCodes) == "table" then
			table.clear(redeemedCodesMap)
			for k, v in pairs(ret.RedeemedCodes) do
				if v == true then
					redeemedCodesMap[string.upper(tostring(k))] = true
				end
			end
		end
	end

	local pv = state.PrestigeVault
	if typeof(pv) == "table" then
		if typeof(pv.Streak) == "number" then
			weeklyStreak = pv.Streak
		end
		if typeof(pv.CanClaimToday) == "boolean" then
			weeklyCanClaim = pv.CanClaimToday
		end
		if typeof(pv.NextDayNum) == "number" then
			weeklyNextDay = math.clamp(math.floor(pv.NextDayNum), 1, 7)
		end
		if typeof(pv.SecondsUntilReset) == "number" then
			weeklyResetSec = math.max(1, pv.SecondsUntilReset)
			weeklySyncClock = os.clock()
		end
	end

	refreshUI()
end

function RetentionController.Init(parentGui: ScreenGui, sendAction: SendActionFn, beforeOpenCallback: (() -> ())?): ()
	if initialized then return end
	initialized = true
	sendActionFn = sendAction
	onBeforeOpen = beforeOpenCallback

	-- 1. Sleek "GIFTS & WEEKLY" Pill directly above bottom-left Empire Menu Dock (224px exact width, ZERO overlap!)
	local oldBtn = parentGui:FindFirstChild("RetentionGiftsBtn")
	if oldBtn then oldBtn:Destroy() end

	local btn = Instance.new("TextButton")
	btn.Name = "RetentionGiftsBtn"
	btn.AnchorPoint = Vector2.new(0, 1)
	btn.Position = UDim2.new(0, 14, 1, -158)
	btn.Size = UDim2.fromOffset(224, 34)
	btn.BackgroundColor3 = C_OBS
	btn.BackgroundTransparency = 0.04
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.ZIndex = 12
	btn.Parent = parentGui
	makeCorner(btn, 8)
	hudStroke = makeStroke(btn, C_GOLD_DIM, 1.5, 0.05)
	hudBtn = btn
	makeGradient(btn, Color3.fromRGB(30, 36, 56), C_OBS_DEEP, 90)

	local title = Instance.new("TextLabel")
	title.Position = UDim2.fromOffset(11, 0)
	title.Size = UDim2.new(1, -98, 1, 0)
	title.BackgroundTransparency = 1
	title.Font = FONT_TITLE
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "GIFTS & WEEKLY"
	title.TextSize = 11
	title.TextColor3 = C_GOLD_HI
	title.Active = false
	title.ZIndex = 13
	title.Parent = btn
	hudTitleLbl = title

	local badge = Instance.new("TextLabel")
	badge.AnchorPoint = Vector2.new(1, 0.5)
	badge.Position = UDim2.new(1, -7, 0.5, 0)
	badge.Size = UDim2.fromOffset(78, 22)
	badge.BackgroundColor3 = C_INNER
	badge.Font = FONT_TITLE
	badge.Text = "1 READY!"
	badge.TextSize = 10
	badge.TextColor3 = C_BONE
	badge.Active = false
	badge.ZIndex = 13
	badge.Parent = btn
	makeCorner(badge, 6)
	hudBadgeLbl = badge

	btn.MouseButton1Click:Connect(function()
		RetentionController.Toggle()
	end)

	-- 2. Dedicated Responsive ScreenGui for the AAA 3-Tab Rewards Vault Modal
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
	local existing = pg:FindFirstChild("FoodEmpireRetentionGui")
	if existing then existing:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "FoodEmpireRetentionGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 86
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = pg

	local sc = Instance.new("UIScale")
	sc.Scale = 1
	sc.Parent = gui
	overlayScale = sc

	local bd = Instance.new("TextButton")
	bd.Name = "RetentionBackdrop"
	bd.Size = UDim2.fromScale(1, 1)
	bd.BackgroundColor3 = Color3.fromRGB(4, 6, 12)
	bd.BackgroundTransparency = 0.42
	bd.Text = ""
	bd.AutoButtonColor = false
	bd.Visible = false
	bd.Parent = gui
	backdrop = bd
	bd.MouseButton1Click:Connect(function()
		RetentionController.Close()
	end)

	-- Main Luxury Noir-Gold Vault Card (684 x 536)
	local card = Instance.new("Frame")
	card.Name = "RewardsVaultCard"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(684, 536)
	card.BackgroundColor3 = C_OBS
	card.BorderSizePixel = 0
	card.Active = true
	card.ClipsDescendants = true
	card.Parent = bd
	makeCorner(card, 14)
	makeStroke(card, C_GOLD, 1.8, 0.08)
	makeGradient(card, Color3.fromRGB(24, 30, 48), C_OBS_DEEP, 90)

	local cScale = Instance.new("UIScale")
	cScale.Scale = 1
	cScale.Parent = card
	cardScale = cScale

	-- Gold top accent line
	local topRibbon = Instance.new("Frame")
	topRibbon.Size = UDim2.new(1, 0, 0, 3)
	topRibbon.BackgroundColor3 = C_GOLD_HI
	topRibbon.BorderSizePixel = 0
	topRibbon.Parent = card
	makeGradient(topRibbon, C_GOLD_DIM, C_GOLD_HI, 0)

	-- Header (Height 64px)
	local header = Instance.new("Frame")
	header.Position = UDim2.fromOffset(0, 3)
	header.Size = UDim2.new(1, 0, 0, 62)
	header.BackgroundColor3 = Color3.fromRGB(16, 20, 32)
	header.BackgroundTransparency = 0.25
	header.BorderSizePixel = 0
	header.Parent = card

	local crestBg = Instance.new("Frame")
	crestBg.Position = UDim2.fromOffset(18, 11)
	crestBg.Size = UDim2.fromOffset(40, 40)
	crestBg.BackgroundColor3 = C_GOLD
	crestBg.BorderSizePixel = 0
	crestBg.Parent = header
	makeCorner(crestBg, 10)
	makeGradient(crestBg, C_GOLD_HI, Color3.fromRGB(186, 132, 40), 90)
	makeStroke(crestBg, C_GOLD_HI, 1.2, 0.2)
	buildChestEmblem(crestBg, C_GOLD, 0.58)

	local hTitle = Instance.new("TextLabel")
	hTitle.Position = UDim2.fromOffset(68, 10)
	hTitle.Size = UDim2.new(1, -130, 0, 22)
	hTitle.BackgroundTransparency = 1
	hTitle.Font = FONT_TITLE
	hTitle.TextXAlignment = Enum.TextXAlignment.Left
	hTitle.Text = "SYNDICATE REWARDS VAULT"
	hTitle.TextSize = 17
	hTitle.TextColor3 = C_GOLD_HI
	hTitle.Parent = header

	local hSub = Instance.new("TextLabel")
	hSub.Position = UDim2.fromOffset(68, 34)
	hSub.Size = UDim2.new(1, -130, 0, 16)
	hSub.BackgroundTransparency = 1
	hSub.Font = FONT_BODY
	hSub.TextXAlignment = Enum.TextXAlignment.Left
	hSub.Text = "STAY ONLINE FOR FREE CHESTS  •  LOG IN DAILY FOR 7-DAY STREAK REWARDS"
	hSub.TextSize = 10
	hSub.TextColor3 = C_ASH
	hSub.Parent = header

	local closeBtn = Instance.new("TextButton")
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -16, 0.5, 0)
	closeBtn.Size = UDim2.fromOffset(32, 32)
	closeBtn.BackgroundColor3 = C_RED
	closeBtn.Font = FONT_TITLE
	closeBtn.Text = "X"
	closeBtn.TextSize = 14
	closeBtn.TextColor3 = Color3.new(1, 1, 1)
	closeBtn.AutoButtonColor = false
	closeBtn.Parent = header
	makeCorner(closeBtn, 8)
	makeStroke(closeBtn, Color3.fromRGB(255, 134, 146), 1.1, 0.35)
	closeBtn.MouseButton1Click:Connect(function()
		AudioController.PlayClick()
		RetentionController.Close()
	end)

	local div = Instance.new("Frame")
	div.Position = UDim2.fromOffset(18, 66)
	div.Size = UDim2.new(1, -36, 0, 1)
	div.BackgroundColor3 = C_GOLD_DIM
	div.BackgroundTransparency = 0.45
	div.BorderSizePixel = 0
	div.Parent = card

	-- 3. Sleek 3-Tab Navigation Bar (Y = 75..113)
	local tabRail = Instance.new("Frame")
	tabRail.Position = UDim2.fromOffset(18, 75)
	tabRail.Size = UDim2.fromOffset(648, 38)
	tabRail.BackgroundColor3 = C_OBS_DEEP
	tabRail.BorderSizePixel = 0
	tabRail.Parent = card
	makeCorner(tabRail, 10)
	makeStroke(tabRail, C_BORDER, 1.1, 0.25)

	local tabDefs: { { Key: VaultTab, Label: string, X: number } } = {
		{ Key = "Playtime", Label = "PLAYTIME GIFTS", X = 4 },
		{ Key = "Weekly", Label = "WEEKLY LOGIN", X = 219 },
		{ Key = "Codes", Label = "PROMO CODES", X = 434 },
	}
	for _, td in ipairs(tabDefs) do
		local tBtn = Instance.new("TextButton")
		tBtn.Name = "Tab_" .. td.Key
		tBtn.Position = UDim2.fromOffset(td.X, 4)
		tBtn.Size = UDim2.fromOffset(210, 30)
		tBtn.BackgroundColor3 = C_INNER
		tBtn.Font = FONT_TITLE
		tBtn.Text = td.Label
		tBtn.TextXAlignment = Enum.TextXAlignment.Left
		tBtn.TextSize = 11
		tBtn.TextColor3 = C_ASH
		tBtn.AutoButtonColor = false
		tBtn.Parent = tabRail
		makeCorner(tBtn, 7)
		makeStroke(tBtn, C_BORDER, 1.1, 0.4)
		local tGrad = makeGradient(tBtn, C_GOLD_HI, Color3.fromRGB(194, 140, 46), 90)
		tGrad.Enabled = false

		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 14)
		pad.Parent = tBtn

		local tBadge = Instance.new("TextLabel")
		tBadge.Name = "Badge"
		tBadge.AnchorPoint = Vector2.new(1, 0.5)
		tBadge.Position = UDim2.new(1, -6, 0.5, 0)
		tBadge.Size = UDim2.fromOffset(50, 20)
		tBadge.BackgroundColor3 = C_OBS_DEEP
		tBadge.Font = FONT_TITLE
		tBadge.Text = "0/6"
		tBadge.TextSize = 9
		tBadge.TextColor3 = C_GOLD
		tBadge.Active = false
		tBadge.Parent = tBtn
		makeCorner(tBadge, 5)

		local keyCopy = td.Key
		tBtn.MouseButton1Click:Connect(function()
			AudioController.PlayClick()
			setActiveTab(keyCopy)
			refreshUI()
		end)

		tabButtons[td.Key] = tBtn
		tabBadges[td.Key] = tBadge
	end

	-- Content Container (Y = 123..520, Size 648 x 397)
	local content = Instance.new("Frame")
	content.Name = "VaultContent"
	content.Position = UDim2.fromOffset(18, 123)
	content.Size = UDim2.fromOffset(648, 397)
	content.BackgroundTransparency = 1
	content.Parent = card

	--------------------------------------------------------------------
	-- PAGE 1: PLAYTIME GIFTS (3x2 Visual Treasure Chest Grid)
	--------------------------------------------------------------------
	local ptPage = Instance.new("Frame")
	ptPage.Name = "PlaytimePage"
	ptPage.Size = UDim2.fromScale(1, 1)
	ptPage.BackgroundTransparency = 1
	ptPage.Parent = content
	tabPages.Playtime = ptPage

	local ptTopBar = Instance.new("Frame")
	ptTopBar.Size = UDim2.fromOffset(648, 38)
	ptTopBar.BackgroundColor3 = C_INNER
	ptTopBar.BorderSizePixel = 0
	ptTopBar.Parent = ptPage
	makeCorner(ptTopBar, 9)
	makeStroke(ptTopBar, C_BORDER, 1.1, 0.25)

	local ptDot = Instance.new("Frame")
	ptDot.AnchorPoint = Vector2.new(0, 0.5)
	ptDot.Position = UDim2.new(0, 12, 0.5, 0)
	ptDot.Size = UDim2.fromOffset(8, 8)
	ptDot.BackgroundColor3 = C_GREEN
	ptDot.BorderSizePixel = 0
	ptDot.Parent = ptTopBar
	makeCorner(ptDot, 4)

	local ptSesLbl = Instance.new("TextLabel")
	ptSesLbl.Position = UDim2.fromOffset(28, 0)
	ptSesLbl.Size = UDim2.new(1, -210, 1, 0)
	ptSesLbl.BackgroundTransparency = 1
	ptSesLbl.Font = FONT_TITLE
	ptSesLbl.TextXAlignment = Enum.TextXAlignment.Left
	ptSesLbl.Text = "SESSION: 0:00   •   CLAIMED: 0 / 6 CHESTS"
	ptSesLbl.TextSize = 11
	ptSesLbl.TextColor3 = C_BONE
	ptSesLbl.Parent = ptTopBar
	sessionTimeLbl = ptSesLbl

	local ptStat = Instance.new("TextLabel")
	ptStat.AnchorPoint = Vector2.new(1, 0.5)
	ptStat.Position = UDim2.new(1, -8, 0.5, 0)
	ptStat.Size = UDim2.fromOffset(172, 24)
	ptStat.BackgroundColor3 = C_OBS_DEEP
	ptStat.Font = FONT_TITLE
	ptStat.Text = "NEXT CHEST: 2:00"
	ptStat.TextSize = 10
	ptStat.TextColor3 = C_GOLD_HI
	ptStat.Parent = ptTopBar
	makeCorner(ptStat, 6)
	playtimeStatusPill = ptStat

	table.clear(playtimeCards)
	for i, spec in ipairs(RetentionConfig.PLAYTIME_GIFTS) do
		local col = (i - 1) % 3
		local row = math.floor((i - 1) / 3)
		local cx = col * (208 + 12)
		local cy = 48 + row * (168 + 13)

		local tile = Instance.new("Frame")
		tile.Name = "PlaytimeCard_" .. tostring(spec.Index)
		tile.Position = UDim2.fromOffset(cx, cy)
		tile.Size = UDim2.fromOffset(208, 168)
		tile.BackgroundColor3 = C_INNER
		tile.BorderSizePixel = 0
		tile.ClipsDescendants = true
		tile.Parent = ptPage
		makeCorner(tile, 10)
		local tSt = makeStroke(tile, C_BORDER, 1.2, 0.15)
		makeGradient(tile, spec.AccentColor:Lerp(C_INNER, 0.78), C_OBS_DEEP, 90)

		-- Top time badge + rarity tag
		local timeChip = Instance.new("TextLabel")
		timeChip.Position = UDim2.fromOffset(10, 9)
		timeChip.Size = UDim2.fromOffset(54, 19)
		timeChip.BackgroundColor3 = spec.AccentColor:Lerp(C_OBS_DEEP, 0.62)
		timeChip.Font = FONT_TITLE
		timeChip.Text = spec.TimeLabel
		timeChip.TextSize = 9.5
		timeChip.TextColor3 = C_BONE
		timeChip.Parent = tile
		makeCorner(timeChip, 5)
		makeStroke(timeChip, spec.AccentColor, 1, 0.25)

		local rarLbl = Instance.new("TextLabel")
		rarLbl.AnchorPoint = Vector2.new(1, 0)
		rarLbl.Position = UDim2.new(1, -10, 0, 10)
		rarLbl.Size = UDim2.fromOffset(124, 17)
		rarLbl.BackgroundTransparency = 1
		rarLbl.Font = FONT_TITLE
		rarLbl.TextXAlignment = Enum.TextXAlignment.Right
		rarLbl.Text = spec.RarityTag
		rarLbl.TextSize = 9
		rarLbl.TextColor3 = spec.AccentColor
		rarLbl.Parent = tile

		-- Center visual chest stage
		local stage = Instance.new("Frame")
		stage.Position = UDim2.fromOffset(0, 31)
		stage.Size = UDim2.new(1, 0, 0, 50)
		stage.BackgroundTransparency = 1
		stage.Parent = tile
		local chestHolder, glowBg = buildChestEmblem(stage, spec.AccentColor, 0.96)

		local doneBadge = Instance.new("TextLabel")
		doneBadge.AnchorPoint = Vector2.new(0.5, 0.5)
		doneBadge.Position = UDim2.fromScale(0.5, 0.5)
		doneBadge.Size = UDim2.fromOffset(72, 22)
		doneBadge.BackgroundColor3 = C_GREEN_DARK
		doneBadge.Font = FONT_TITLE
		doneBadge.Text = "OPENED ✓"
		doneBadge.TextSize = 10
		doneBadge.TextColor3 = C_GREEN
		doneBadge.Visible = false
		doneBadge.ZIndex = 6
		doneBadge.Parent = stage
		makeCorner(doneBadge, 6)
		makeStroke(doneBadge, C_GREEN, 1.3, 0.1)

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Position = UDim2.fromOffset(8, 83)
		titleLbl.Size = UDim2.new(1, -16, 0, 16)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = FONT_TITLE
		titleLbl.Text = spec.Title
		titleLbl.TextSize = 10.5
		titleLbl.TextColor3 = C_BONE
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.Parent = tile

		local rewLbl = Instance.new("TextLabel")
		rewLbl.Position = UDim2.fromOffset(8, 100)
		rewLbl.Size = UDim2.new(1, -16, 0, 15)
		rewLbl.BackgroundTransparency = 1
		rewLbl.Font = FONT_BODY
		rewLbl.Text = spec.RewardText
		rewLbl.TextSize = 9.5
		rewLbl.TextColor3 = C_GOLD_HI
		rewLbl.TextTruncate = Enum.TextTruncate.AtEnd
		rewLbl.Parent = tile

		local pBg = Instance.new("Frame")
		pBg.Position = UDim2.fromOffset(10, 120)
		pBg.Size = UDim2.new(1, -20, 0, 6)
		pBg.BackgroundColor3 = C_OBS_DEEP
		pBg.BorderSizePixel = 0
		pBg.ClipsDescendants = true
		pBg.Parent = tile
		makeCorner(pBg, 3)

		local pFill = Instance.new("Frame")
		pFill.Size = UDim2.fromScale(0, 1)
		pFill.BackgroundColor3 = spec.AccentColor
		pFill.BorderSizePixel = 0
		pFill.Parent = pBg
		makeCorner(pFill, 3)

		local cBtn = Instance.new("TextButton")
		cBtn.Position = UDim2.fromOffset(10, 132)
		cBtn.Size = UDim2.new(1, -20, 0, 27)
		cBtn.BackgroundColor3 = C_OBS_DEEP
		cBtn.Font = FONT_TITLE
		cBtn.Text = formatMMSS(spec.Seconds)
		cBtn.TextSize = 10.5
		cBtn.TextColor3 = C_GOLD
		cBtn.AutoButtonColor = false
		cBtn.Parent = tile
		makeCorner(cBtn, 7)
		local cSt = makeStroke(cBtn, C_GOLD_DIM, 1.2, 0.15)

		local idxCopy = spec.Index
		cBtn.MouseButton1Click:Connect(function()
			if sendActionFn then
				sendActionFn("ClaimPlaytimeReward", idxCopy)
			end
		end)

		table.insert(playtimeCards, {
			Index = spec.Index,
			Spec = spec,
			Card = tile,
			CardStroke = tSt,
			GlowBg = glowBg,
			ChestHolder = chestHolder,
			DoneOverlay = doneBadge,
			ProgressFill = pFill,
			ClaimBtn = cBtn,
			ClaimStroke = cSt,
		})
	end

	--------------------------------------------------------------------
	-- PAGE 2: 7-DAY WEEKLY LOGIN CALENDAR
	--------------------------------------------------------------------
	local wkPage = Instance.new("Frame")
	wkPage.Name = "WeeklyPage"
	wkPage.Size = UDim2.fromScale(1, 1)
	wkPage.BackgroundTransparency = 1
	wkPage.Visible = false
	wkPage.Parent = content
	tabPages.Weekly = wkPage

	-- Top Weekly Streak Bar (Y = 0..42)
	local wkBar = Instance.new("Frame")
	wkBar.Size = UDim2.fromOffset(648, 42)
	wkBar.BackgroundColor3 = C_INNER
	wkBar.BorderSizePixel = 0
	wkBar.Parent = wkPage
	makeCorner(wkBar, 9)
	makeStroke(wkBar, C_GOLD_DIM, 1.2, 0.2)

	local wkLbl = Instance.new("TextLabel")
	wkLbl.Position = UDim2.fromOffset(14, 5)
	wkLbl.Size = UDim2.fromOffset(360, 16)
	wkLbl.BackgroundTransparency = 1
	wkLbl.Font = FONT_TITLE
	wkLbl.TextXAlignment = Enum.TextXAlignment.Left
	wkLbl.Text = "7-DAY WEEKLY STREAK:  DAY 1 / 7"
	wkLbl.TextSize = 11.5
	wkLbl.TextColor3 = C_GOLD_HI
	wkLbl.Parent = wkBar
	weeklyStreakLbl = wkLbl

	table.clear(weeklyStreakPips)
	for d = 1, 7 do
		local pip = Instance.new("Frame")
		pip.Position = UDim2.fromOffset(14 + (d - 1) * 32, 26)
		pip.Size = UDim2.fromOffset(26, 7)
		pip.BackgroundColor3 = Color3.fromRGB(36, 42, 58)
		pip.BorderSizePixel = 0
		pip.Parent = wkBar
		makeCorner(pip, 3)
		table.insert(weeklyStreakPips, pip)
	end

	local wkStat = Instance.new("TextLabel")
	wkStat.AnchorPoint = Vector2.new(1, 0.5)
	wkStat.Position = UDim2.new(1, -10, 0.5, 0)
	wkStat.Size = UDim2.fromOffset(196, 26)
	wkStat.BackgroundColor3 = C_GREEN
	wkStat.Font = FONT_TITLE
	wkStat.Text = "DAY 1 GIFT READY!"
	wkStat.TextSize = 10.5
	wkStat.TextColor3 = Color3.fromRGB(10, 20, 14)
	wkStat.Parent = wkBar
	makeCorner(wkStat, 7)
	weeklyStatusPill = wkStat

	table.clear(weeklyCards)
	-- Days 1–6 in crisp 3x2 grid (Y = 52..294)
	for d = 1, 6 do
		local spec = RetentionConfig.WEEKLY_GIFTS[d]
		local col = (d - 1) % 3
		local row = math.floor((d - 1) / 3)
		local dx = col * (208 + 12)
		local dy = 52 + row * (116 + 10)

		local tile = Instance.new("Frame")
		tile.Name = "WeeklyDay_" .. tostring(d)
		tile.Position = UDim2.fromOffset(dx, dy)
		tile.Size = UDim2.fromOffset(208, 116)
		tile.BackgroundColor3 = C_INNER
		tile.BorderSizePixel = 0
		tile.ClipsDescendants = true
		tile.Parent = wkPage
		makeCorner(tile, 10)
		local dSt = makeStroke(tile, C_BORDER, 1.2, 0.15)
		makeGradient(tile, spec.AccentColor:Lerp(C_INNER, 0.80), C_OBS_DEEP, 90)

		local dayTag = Instance.new("TextLabel")
		dayTag.Position = UDim2.fromOffset(10, 8)
		dayTag.Size = UDim2.fromOffset(52, 18)
		dayTag.BackgroundColor3 = spec.AccentColor:Lerp(C_OBS_DEEP, 0.58)
		dayTag.Font = FONT_TITLE
		dayTag.Text = "DAY " .. tostring(d)
		dayTag.TextSize = 9.5
		dayTag.TextColor3 = C_BONE
		dayTag.Parent = tile
		makeCorner(dayTag, 5)
		makeStroke(dayTag, spec.AccentColor, 1, 0.25)

		local stChip = Instance.new("TextLabel")
		stChip.AnchorPoint = Vector2.new(1, 0)
		stChip.Position = UDim2.new(1, -10, 0, 8)
		stChip.Size = UDim2.fromOffset(66, 18)
		stChip.BackgroundColor3 = C_OBS_DEEP
		stChip.Font = FONT_TITLE
		stChip.Text = "LOCKED"
		stChip.TextSize = 8.5
		stChip.TextColor3 = C_ASH
		stChip.Parent = tile
		makeCorner(stChip, 5)

		-- Left mini vector chest emblem
		local miniStage = Instance.new("Frame")
		miniStage.Position = UDim2.fromOffset(8, 32)
		miniStage.Size = UDim2.fromOffset(42, 42)
		miniStage.BackgroundTransparency = 1
		miniStage.Parent = tile
		local _, miniGlow = buildChestEmblem(miniStage, spec.AccentColor, 0.68)

		local dTitle = Instance.new("TextLabel")
		dTitle.Position = UDim2.fromOffset(56, 33)
		dTitle.Size = UDim2.new(1, -64, 0, 15)
		dTitle.BackgroundTransparency = 1
		dTitle.Font = FONT_TITLE
		dTitle.TextXAlignment = Enum.TextXAlignment.Left
		dTitle.Text = spec.Title
		dTitle.TextSize = 10
		dTitle.TextColor3 = C_BONE
		dTitle.TextTruncate = Enum.TextTruncate.AtEnd
		dTitle.Parent = tile

		local dRew = Instance.new("TextLabel")
		dRew.Position = UDim2.fromOffset(56, 49)
		dRew.Size = UDim2.new(1, -64, 0, 26)
		dRew.BackgroundTransparency = 1
		dRew.Font = FONT_BODY
		dRew.TextXAlignment = Enum.TextXAlignment.Left
		dRew.TextYAlignment = Enum.TextYAlignment.Top
		dRew.TextWrapped = true
		dRew.Text = spec.RewardText
		dRew.TextSize = 9.5
		dRew.TextColor3 = C_GOLD_HI
		dRew.Parent = tile

		local aBtn = Instance.new("TextButton")
		aBtn.Position = UDim2.fromOffset(10, 82)
		aBtn.Size = UDim2.new(1, -20, 0, 26)
		aBtn.BackgroundColor3 = C_OBS_DEEP
		aBtn.Font = FONT_TITLE
		aBtn.Text = "DAY " .. tostring(d) .. " LOGIN"
		aBtn.TextSize = 10
		aBtn.TextColor3 = C_ASH
		aBtn.AutoButtonColor = false
		aBtn.Parent = tile
		makeCorner(aBtn, 7)
		local aSt = makeStroke(aBtn, C_BORDER, 1.1, 0.2)

		local dayCopy = d
		aBtn.MouseButton1Click:Connect(function()
			if weeklyCanClaim and weeklyNextDay == dayCopy and sendActionFn then
				sendActionFn("ClaimDailyVault")
			else
				AudioController.PlayError()
			end
		end)

		table.insert(weeklyCards, {
			Day = d,
			Spec = spec,
			Card = tile,
			CardStroke = dSt,
			StatusChip = stChip,
			ActionBtn = aBtn,
			ActionStroke = aSt,
			GlowBg = miniGlow,
		})
	end

	-- DAY 7 GRAND JACKPOT HERO BANNER (Y = 304..395, Full Width 648 x 91)
	local day7Spec = RetentionConfig.WEEKLY_GIFTS[7]
	local hero = Instance.new("Frame")
	hero.Name = "WeeklyDay_7_Jackpot"
	hero.Position = UDim2.fromOffset(0, 304)
	hero.Size = UDim2.fromOffset(648, 91)
	hero.BackgroundColor3 = Color3.fromRGB(36, 28, 14)
	hero.BorderSizePixel = 0
	hero.ClipsDescendants = true
	hero.Parent = wkPage
	makeCorner(hero, 12)
	local h7Stroke = makeStroke(hero, C_GOLD, 1.8, 0.05)
	makeGradient(hero, Color3.fromRGB(58, 42, 16), Color3.fromRGB(16, 14, 20), 0)

	local h7Stage = Instance.new("Frame")
	h7Stage.Position = UDim2.fromOffset(14, 14)
	h7Stage.Size = UDim2.fromOffset(66, 62)
	h7Stage.BackgroundTransparency = 1
	h7Stage.Parent = hero
	local _, h7Glow = buildChestEmblem(h7Stage, C_GOLD_HI, 1.12)

	local h7Badge = Instance.new("TextLabel")
	h7Badge.Position = UDim2.fromOffset(92, 12)
	h7Badge.Size = UDim2.fromOffset(192, 18)
	h7Badge.BackgroundColor3 = Color3.fromRGB(62, 46, 16)
	h7Badge.Font = FONT_TITLE
	h7Badge.Text = "DAY 7  •  GRAND WEEKLY JACKPOT"
	h7Badge.TextSize = 9.5
	h7Badge.TextColor3 = C_GOLD_HI
	h7Badge.Parent = hero
	makeCorner(h7Badge, 5)
	makeStroke(h7Badge, C_GOLD, 1, 0.25)

	local h7Title = Instance.new("TextLabel")
	h7Title.Position = UDim2.fromOffset(92, 34)
	h7Title.Size = UDim2.fromOffset(382, 22)
	h7Title.BackgroundTransparency = 1
	h7Title.Font = FONT_TITLE
	h7Title.TextXAlignment = Enum.TextXAlignment.Left
	h7Title.Text = day7Spec.Title
	h7Title.TextSize = 15
	h7Title.TextColor3 = C_BONE
	h7Title.Parent = hero

	local h7Rew = Instance.new("TextLabel")
	h7Rew.Position = UDim2.fromOffset(92, 58)
	h7Rew.Size = UDim2.fromOffset(390, 20)
	h7Rew.BackgroundTransparency = 1
	h7Rew.Font = FONT_BODY
	h7Rew.TextXAlignment = Enum.TextXAlignment.Left
	h7Rew.Text = day7Spec.RewardText
	h7Rew.TextSize = 10.5
	h7Rew.TextColor3 = C_GOLD_HI
	h7Rew.Parent = hero

	local h7Btn = Instance.new("TextButton")
	h7Btn.AnchorPoint = Vector2.new(1, 0.5)
	h7Btn.Position = UDim2.new(1, -14, 0.5, 0)
	h7Btn.Size = UDim2.fromOffset(146, 44)
	h7Btn.BackgroundColor3 = C_OBS_DEEP
	h7Btn.Font = FONT_TITLE
	h7Btn.Text = "6 DAYS LEFT"
	h7Btn.TextSize = 11.5
	h7Btn.TextColor3 = C_GOLD
	h7Btn.AutoButtonColor = false
	h7Btn.Parent = hero
	makeCorner(h7Btn, 9)
	local h7BtnSt = makeStroke(h7Btn, C_GOLD_DIM, 1.5, 0.1)

	h7Btn.MouseButton1Click:Connect(function()
		if weeklyCanClaim and weeklyNextDay == 7 and sendActionFn then
			sendActionFn("ClaimDailyVault")
		else
			AudioController.PlayError()
		end
	end)

	table.insert(weeklyCards, {
		Day = 7,
		Spec = day7Spec,
		Card = hero,
		CardStroke = h7Stroke,
		StatusChip = h7Badge,
		ActionBtn = h7Btn,
		ActionStroke = h7BtnSt,
		GlowBg = h7Glow,
	})

	--------------------------------------------------------------------
	-- PAGE 3: PROMO CODES VAULT
	--------------------------------------------------------------------
	local cdPage = Instance.new("Frame")
	cdPage.Name = "CodesPage"
	cdPage.Size = UDim2.fromScale(1, 1)
	cdPage.BackgroundTransparency = 1
	cdPage.Visible = false
	cdPage.Parent = content
	tabPages.Codes = cdPage

	local codeBoxPanel = Instance.new("Frame")
	codeBoxPanel.Size = UDim2.fromOffset(648, 134)
	codeBoxPanel.BackgroundColor3 = C_INNER
	codeBoxPanel.BorderSizePixel = 0
	codeBoxPanel.Parent = cdPage
	makeCorner(codeBoxPanel, 10)
	makeStroke(codeBoxPanel, C_GOLD_DIM, 1.3, 0.15)
	makeGradient(codeBoxPanel, Color3.fromRGB(28, 34, 52), C_OBS_DEEP, 90)

	local cHead = Instance.new("TextLabel")
	cHead.Position = UDim2.fromOffset(16, 12)
	cHead.Size = UDim2.fromOffset(420, 18)
	cHead.BackgroundTransparency = 1
	cHead.Font = FONT_TITLE
	cHead.TextXAlignment = Enum.TextXAlignment.Left
	cHead.Text = "REDEEM SYNDICATE PROMO CODE"
	cHead.TextSize = 13
	cHead.TextColor3 = C_GOLD_HI
	cHead.Parent = codeBoxPanel

	local cCnt = Instance.new("TextLabel")
	cCnt.AnchorPoint = Vector2.new(1, 0)
	cCnt.Position = UDim2.new(1, -16, 0, 13)
	cCnt.Size = UDim2.fromOffset(150, 16)
	cCnt.BackgroundTransparency = 1
	cCnt.Font = FONT_TITLE
	cCnt.TextXAlignment = Enum.TextXAlignment.Right
	cCnt.Text = "REDEEMED: 0 / 5"
	cCnt.TextSize = 10.5
	cCnt.TextColor3 = C_GOLD
	cCnt.Parent = codeBoxPanel
	codeCountLbl = cCnt

	local cSub = Instance.new("TextLabel")
	cSub.Position = UDim2.fromOffset(16, 32)
	cSub.Size = UDim2.new(1, -32, 0, 14)
	cSub.BackgroundTransparency = 1
	cSub.Font = FONT_REG
	cSub.TextXAlignment = Enum.TextXAlignment.Left
	cSub.Text = "Type a Syndicate promo code below or tap any available code card to auto-fill it!"
	cSub.TextSize = 10
	cSub.TextColor3 = C_ASH
	cSub.Parent = codeBoxPanel

	local box = Instance.new("TextBox")
	box.Name = "PromoCodeInput"
	box.Position = UDim2.fromOffset(16, 54)
	box.Size = UDim2.fromOffset(466, 40)
	box.BackgroundColor3 = C_OBS_DEEP
	box.Font = FONT_TITLE
	box.PlaceholderText = "ENTER CODE (TRY: RELEASE)"
	box.PlaceholderColor3 = Color3.fromRGB(108, 118, 140)
	box.Text = ""
	box.TextSize = 13
	box.TextColor3 = C_BONE
	box.ClearTextOnFocus = false
	box.Parent = codeBoxPanel
	makeCorner(box, 8)
	makeStroke(box, C_GOLD_DIM, 1.3, 0.15)
	codeInputBox = box

	local redeemBtn = Instance.new("TextButton")
	redeemBtn.AnchorPoint = Vector2.new(1, 0)
	redeemBtn.Position = UDim2.new(1, -16, 0, 54)
	redeemBtn.Size = UDim2.fromOffset(140, 40)
	redeemBtn.BackgroundColor3 = C_GREEN
	redeemBtn.Font = FONT_TITLE
	redeemBtn.Text = "REDEEM CODE"
	redeemBtn.TextSize = 12
	redeemBtn.TextColor3 = Color3.fromRGB(10, 20, 14)
	redeemBtn.AutoButtonColor = false
	redeemBtn.Parent = codeBoxPanel
	makeCorner(redeemBtn, 8)
	makeStroke(redeemBtn, C_GOLD_HI, 1.2, 0.2)

	local fbLbl = Instance.new("TextLabel")
	fbLbl.Position = UDim2.fromOffset(16, 102)
	fbLbl.Size = UDim2.new(1, -32, 0, 22)
	fbLbl.BackgroundTransparency = 1
	fbLbl.Font = FONT_BODY
	fbLbl.TextXAlignment = Enum.TextXAlignment.Left
	fbLbl.Text = "All launch promo codes save permanently to your account once redeemed."
	fbLbl.TextSize = 10.5
	fbLbl.TextColor3 = C_ASH
	fbLbl.Parent = codeBoxPanel
	codeFeedbackLbl = fbLbl

	local function submitCode(): ()
		if not codeInputBox or not sendActionFn then return end
		local txt = codeInputBox.Text
		if #txt == 0 then
			AudioController.PlayError()
			RetentionController.ShowFeedback(false, "Enter a promo code first (try: RELEASE)!")
			return
		end
		sendActionFn("RedeemPromoCode", txt)
		codeInputBox.Text = ""
	end

	redeemBtn.MouseButton1Click:Connect(submitCode)
	box.FocusLost:Connect(function(enterPressed: boolean)
		if enterPressed then submitCode() end
	end)

	-- Interactive Launch Code Cards (Y = 148..395)
	local codesHeader = Instance.new("TextLabel")
	codesHeader.Position = UDim2.fromOffset(2, 148)
	codesHeader.Size = UDim2.fromOffset(400, 16)
	codesHeader.BackgroundTransparency = 1
	codesHeader.Font = FONT_TITLE
	codesHeader.TextXAlignment = Enum.TextXAlignment.Left
	codesHeader.Text = "ACTIVE LAUNCH CODES  •  TAP TO AUTO-FILL"
	codesHeader.TextSize = 10.5
	codesHeader.TextColor3 = C_GOLD
	codesHeader.Parent = cdPage

	table.clear(promoCards)
	for i, codeKey in ipairs(RetentionConfig.PROMO_CODE_ORDER) do
		local spec = RetentionConfig.PROMO_CODES[codeKey]
		if not spec then continue end

		local isTopRow = i <= 3
		local w = if isTopRow then 208 else 318
		local h = 104
		local px = if isTopRow then (i - 1) * (208 + 12) else (i - 4) * (318 + 12)
		local py = if isTopRow then 172 else 288

		local pCard = Instance.new("Frame")
		pCard.Name = "PromoCard_" .. spec.Code
		pCard.Position = UDim2.fromOffset(px, py)
		pCard.Size = UDim2.fromOffset(w, h)
		pCard.BackgroundColor3 = C_INNER
		pCard.BorderSizePixel = 0
		pCard.Parent = cdPage
		makeCorner(pCard, 10)
		local pSt = makeStroke(pCard, C_GOLD_DIM, 1.2, 0.25)
		makeGradient(pCard, Color3.fromRGB(26, 32, 48), C_OBS_DEEP, 90)

		local cName = Instance.new("TextLabel")
		cName.Position = UDim2.fromOffset(12, 10)
		cName.Size = UDim2.new(1, -24, 0, 18)
		cName.BackgroundTransparency = 1
		cName.Font = FONT_TITLE
		cName.TextXAlignment = Enum.TextXAlignment.Left
		cName.Text = spec.Code
		cName.TextSize = 13.5
		cName.TextColor3 = C_GOLD_HI
		cName.Parent = pCard

		local cDesc = Instance.new("TextLabel")
		cDesc.Position = UDim2.fromOffset(12, 30)
		cDesc.Size = UDim2.new(1, -24, 0, 28)
		cDesc.BackgroundTransparency = 1
		cDesc.Font = FONT_BODY
		cDesc.TextXAlignment = Enum.TextXAlignment.Left
		cDesc.TextYAlignment = Enum.TextYAlignment.Top
		cDesc.TextWrapped = true
		cDesc.Text = spec.RewardText
		cDesc.TextSize = 9.5
		cDesc.TextColor3 = C_BONE
		cDesc.Parent = pCard

		local useBtn = Instance.new("TextButton")
		useBtn.Position = UDim2.fromOffset(12, 66)
		useBtn.Size = UDim2.new(1, -24, 0, 28)
		useBtn.BackgroundColor3 = C_OBS_DEEP
		useBtn.Font = FONT_TITLE
		useBtn.Text = "USE CODE"
		useBtn.TextSize = 10
		useBtn.TextColor3 = C_GOLD_HI
		useBtn.AutoButtonColor = false
		useBtn.Parent = pCard
		makeCorner(useBtn, 7)
		local uSt = makeStroke(useBtn, C_GOLD, 1.1, 0.2)

		local codeCopy = spec.Code
		useBtn.MouseButton1Click:Connect(function()
			if redeemedCodesMap[codeCopy] then
				AudioController.PlayError()
				RetentionController.ShowFeedback(false, string.format("You already redeemed '%s'!", codeCopy))
				return
			end
			AudioController.PlayClick()
			if codeInputBox then
				codeInputBox.Text = codeCopy
				RetentionController.ShowFeedback(true, string.format("Filled '%s' — click REDEEM CODE to claim!", codeCopy))
			end
		end)

		table.insert(promoCards, {
			Code = spec.Code,
			CardStroke = pSt,
			UseBtn = useBtn,
			UseStroke = uSt,
		})
	end

	-- Live 0.4s timer & pulse refresh
	local accum = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accum += dt
		if accum >= 0.35 then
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

	setActiveTab("Playtime")
	refreshUI()
	updateResponsiveScale()
end

return RetentionController
