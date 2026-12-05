--!strict

local TweenService = game:GetService("TweenService")

local FeedbackController = {}

local hostGui: ScreenGui? = nil
local lastCoins: number? = nil
local lastRep: number? = nil

local function spawnFloatingPopup(text: string, color: Color3, xOffset: number): ()
	if not hostGui then
		return
	end

	local pop = Instance.new("TextLabel")
	pop.AnchorPoint = Vector2.new(0.5, 0.5)
	pop.Position = UDim2.new(0.5, xOffset, 0.34, 0)
	pop.Size = UDim2.fromOffset(220, 34)
	pop.BackgroundTransparency = 1
	pop.Font = Enum.Font.GothamBlack
	pop.Text = text
	pop.TextSize = 22
	pop.TextColor3 = color
	pop.TextStrokeTransparency = 0.15
	pop.ZIndex = 20
	pop.Parent = hostGui

	local tween = TweenService:Create(
		pop,
		TweenInfo.new(1.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Position = UDim2.new(0.5, xOffset, 0.22, 0),
			TextTransparency = 1,
			TextStrokeTransparency = 1,
		}
	)
	tween:Play()
	tween.Completed:Connect(function()
		if pop.Parent then
			pop:Destroy()
		end
	end)
end

function FeedbackController.Init(parentGui: ScreenGui): ()
	hostGui = parentGui
end

-- Sleek Center-Top Syndicate Loot / Boss Victory / Kill-Streak Banner!
function FeedbackController.ShowRaidLootBanner(title: string, subtitle: string, accentColor: Color3?): ()
	if not hostGui then
		return
	end
	local old = hostGui:FindFirstChild("SyndicateLootBanner")
	if old then
		old:Destroy()
	end
	local col = accentColor or Color3.fromRGB(246, 200, 82)

	local banner = Instance.new("Frame")
	banner.Name = "SyndicateLootBanner"
	banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Position = UDim2.new(0.5, 0, 0, 122)
	banner.Size = UDim2.fromOffset(380, 56)
	banner.BackgroundColor3 = Color3.fromRGB(12, 14, 20)
	banner.BackgroundTransparency = 0.08
	banner.ZIndex = 26
	banner.Parent = hostGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = banner

	local stroke = Instance.new("UIStroke")
	stroke.Color = col
	stroke.Thickness = 2.0
	stroke.Parent = banner

	local topBar = Instance.new("Frame")
	topBar.Size = UDim2.new(1, 0, 0, 3)
	topBar.BackgroundColor3 = col
	topBar.BorderSizePixel = 0
	topBar.ZIndex = 27
	topBar.Parent = banner

	local tLbl = Instance.new("TextLabel")
	tLbl.Position = UDim2.fromOffset(12, 6)
	tLbl.Size = UDim2.new(1, -24, 0, 24)
	tLbl.BackgroundTransparency = 1
	tLbl.Font = Enum.Font.GothamBlack
	tLbl.Text = string.upper(title)
	tLbl.TextSize = 16
	tLbl.TextColor3 = col
	tLbl.ZIndex = 27
	tLbl.Parent = banner

	local sLbl = Instance.new("TextLabel")
	sLbl.Position = UDim2.fromOffset(12, 31)
	sLbl.Size = UDim2.new(1, -24, 0, 18)
	sLbl.BackgroundTransparency = 1
	sLbl.Font = Enum.Font.GothamBold
	sLbl.Text = subtitle
	sLbl.TextSize = 11
	sLbl.TextColor3 = Color3.fromRGB(238, 236, 230)
	sLbl.ZIndex = 27
	sLbl.Parent = banner

	local sc = Instance.new("UIScale")
	sc.Scale = 0.82
	sc.Parent = banner
	TweenService:Create(sc, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1.0 }):Play()

	task.delay(3.2, function()
		if not banner.Parent then
			return
		end
		local out = TweenService:Create(banner, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.new(0.5, 0, 0, 96),
			BackgroundTransparency = 1,
		})
		TweenService:Create(tLbl, TweenInfo.new(0.32), { TextTransparency = 1 }):Play()
		TweenService:Create(sLbl, TweenInfo.new(0.32), { TextTransparency = 1 }):Play()
		TweenService:Create(stroke, TweenInfo.new(0.32), { Transparency = 1 }):Play()
		TweenService:Create(topBar, TweenInfo.new(0.32), { BackgroundTransparency = 1 }):Play()
		out:Play()
		out.Completed:Connect(function()
			if banner.Parent then
				banner:Destroy()
			end
		end)
	end)
end

function FeedbackController.OnStateUpdate(state: { [string]: any }): ()
	local profile = state.Profile
	if typeof(profile) ~= "table" then
		return
	end

	local coins = profile.Coins
	local rep = profile.Reputation

	if typeof(coins) == "number" then
		if lastCoins ~= nil and coins > lastCoins then
			spawnFloatingPopup(string.format("+%d Coins!", coins - lastCoins), Color3.fromRGB(255, 224, 72), -45)
		end
		lastCoins = coins
	end

	if typeof(rep) == "number" then
		if lastRep ~= nil and rep > lastRep then
			spawnFloatingPopup(string.format("+%d Rep!", rep - lastRep), Color3.fromRGB(204, 146, 255), 55)
		end
		lastRep = rep
	end
end

return FeedbackController
