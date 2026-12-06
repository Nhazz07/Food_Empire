--!strict

-- GlobalLeaderboardService:
-- Cross-server All-Time Top 25 Global Leaderboards powered by Roblox OrderedDataStore
-- for Playtime (Hours), Highest Level, and Top Reputation.
-- Gracefully merges live online players so Studio playtests & real-time updates stay accurate with zero errors.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerDataService = require("./PlayerDataService")

export type GlobalRankEntry = {
	Rank: number,
	UserId: number,
	Name: string,
	Value: number,
	Formatted: string,
	IsOnline: boolean,
}

export type GlobalLeaderboardSnapshot = {
	UpdatedAt: number,
	IsCloudSynced: boolean,
	Playtime: { GlobalRankEntry },
	Level: { GlobalRankEntry },
	Reputation: { GlobalRankEntry },
}

local GlobalLeaderboardService = {}

local STORE_PLAYTIME = "FoodEmpire_Global_PlaytimeSec_v1"
local STORE_LEVEL = "FoodEmpire_Global_Level_v1"
local STORE_REPUTATION = "FoodEmpire_Global_Reputation_v1"

local TOP_LIMIT = 25
local REFRESH_INTERVAL = 60

local isRunning = false
local isCloudSynced = false
local cloudAccessBlocked = false
local refreshThread: thread? = nil
local syncRemote: RemoteEvent? = nil
local requestFn: RemoteFunction? = nil

local odsPlaytime: OrderedDataStore? = nil
local odsLevel: OrderedDataStore? = nil
local odsReputation: OrderedDataStore? = nil

local nameCache: { [number]: string } = {}
local latestSnapshot: GlobalLeaderboardSnapshot = {
	UpdatedAt = 0,
	IsCloudSynced = false,
	Playtime = {},
	Level = {},
	Reputation = {},
}

local function ensureRemotes(): (RemoteEvent?, RemoteFunction?)
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotes then
		local f = Instance.new("Folder")
		f.Name = "Remotes"
		f.Parent = ReplicatedStorage
		remotes = f
	end
	if not remotes then
		return nil, nil
	end

	local ev = remotes:FindFirstChild("GlobalLeaderboardSync")
	if not (ev and ev:IsA("RemoteEvent")) then
		local created = Instance.new("RemoteEvent")
		created.Name = "GlobalLeaderboardSync"
		created.Parent = remotes
		ev = created
	end

	local fn = remotes:FindFirstChild("RequestGlobalLeaderboard")
	if not (fn and fn:IsA("RemoteFunction")) then
		local created = Instance.new("RemoteFunction")
		created.Name = "RequestGlobalLeaderboard"
		created.Parent = remotes
		fn = created
	end

	syncRemote = ev :: RemoteEvent
	requestFn = fn :: RemoteFunction
	return syncRemote, requestFn
end

local function initOrderedStores(): ()
	local ok1, s1 = pcall(function()
		return DataStoreService:GetOrderedDataStore(STORE_PLAYTIME)
	end)
	local ok2, s2 = pcall(function()
		return DataStoreService:GetOrderedDataStore(STORE_LEVEL)
	end)
	local ok3, s3 = pcall(function()
		return DataStoreService:GetOrderedDataStore(STORE_REPUTATION)
	end)
	if ok1 and s1 then odsPlaytime = s1 end
	if ok2 and s2 then odsLevel = s2 end
	if ok3 and s3 then odsReputation = s3 end
end

local function resolveUserName(userId: number): string
	if userId <= 0 then
		return "Guest"
	end
	local online = Players:GetPlayerByUserId(userId)
	if online then
		nameCache[userId] = online.DisplayName
		return online.DisplayName
	end
	if nameCache[userId] then
		return nameCache[userId]
	end
	local ok, fetched = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	if ok and typeof(fetched) == "string" and fetched ~= "" then
		nameCache[userId] = fetched
		return fetched
	end
	local fallback = "Player_" .. tostring(userId)
	nameCache[userId] = fallback
	return fallback
end

local function formatCompact(n: number): string
	local v = math.max(0, math.floor(n))
	if v >= 1_000_000 then
		return string.format("%.1fM", v / 1_000_000)
	elseif v >= 1_000 then
		return string.format("%.1fK", v / 1_000)
	end
	return tostring(v)
end

local function formatHoursBoard(sec: number): string
	local hrs = math.max(0, sec) / 3600
	if hrs >= 100 then
		return string.format("%.0f HRS", hrs)
	elseif hrs >= 10 then
		return string.format("%.1f HRS", hrs)
	end
	return string.format("%.2f HRS", hrs)
end

local function isStudioApiDenied(err: any): boolean
	local s = tostring(err or "")
	return string.find(s, "StudioAccessToApisNotAllowed", 1, true) ~= nil
		or string.find(s, "API access is not enabled", 1, true) ~= nil
end

local function pushOnlinePlayersToCloud(): ()
	if cloudAccessBlocked then
		return
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.UserId > 0 then
			local prof = PlayerDataService.GetProfile(plr)
			local key = tostring(plr.UserId)
			local ptSec = math.max(0, math.floor(PlayerDataService.GetTotalPlaytimeSeconds(plr)))
			local lv = math.max(1, math.floor(prof.Level or 1))
			local rep = math.max(0, math.floor(prof.Reputation or 0))

			if odsPlaytime and ptSec > 0 then
				local ok, err = pcall(function()
					(odsPlaytime :: OrderedDataStore):SetAsync(key, ptSec)
				end)
				if not ok and isStudioApiDenied(err) then
					cloudAccessBlocked = true
					return
				end
			end
			if odsLevel and lv > 0 then
				local ok, err = pcall(function()
					(odsLevel :: OrderedDataStore):SetAsync(key, lv)
				end)
				if not ok and isStudioApiDenied(err) then
					cloudAccessBlocked = true
					return
				end
			end
			if odsReputation and rep > 0 then
				local ok, err = pcall(function()
					(odsReputation :: OrderedDataStore):SetAsync(key, rep)
				end)
				if not ok and isStudioApiDenied(err) then
					cloudAccessBlocked = true
					return
				end
			end
		end
	end
end

local function buildBoardList(
	store: OrderedDataStore?,
	liveGetter: (player: Player) -> number,
	formatter: (val: number) -> string
): ({ GlobalRankEntry }, boolean)
	local byUser: { [number]: number } = {}
	local cloudOk = false

	if store and not cloudAccessBlocked then
		local ok, pages = pcall(function()
			return store:GetSortedAsync(false, TOP_LIMIT)
		end)
		if not ok and isStudioApiDenied(pages) then
			cloudAccessBlocked = true
		elseif ok and pages then
			cloudOk = true
			local okPage, rows = pcall(function()
				return pages:GetCurrentPage()
			end)
			if okPage and typeof(rows) == "table" then
				for _, entry in ipairs(rows) do
					local uid = tonumber(entry.key)
					local val = tonumber(entry.value)
					if uid and uid > 0 and val and val >= 0 then
						byUser[uid] = math.floor(val)
					end
				end
			end
		end
	end

	-- Always merge/override with live online players so current progress reflects instantly!
	local onlineSet: { [number]: boolean } = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		onlineSet[plr.UserId] = true
		local liveVal = math.max(0, math.floor(liveGetter(plr)))
		local prev = byUser[plr.UserId] or 0
		byUser[plr.UserId] = math.max(prev, liveVal)
	end

	local rawList: { { UserId: number, Value: number } } = {}
	for uid, val in pairs(byUser) do
		table.insert(rawList, { UserId = uid, Value = val })
	end
	table.sort(rawList, function(a, b)
		if a.Value ~= b.Value then
			return a.Value > b.Value
		end
		return a.UserId < b.UserId
	end)

	local out: { GlobalRankEntry } = {}
	for i = 1, math.min(TOP_LIMIT, #rawList) do
		local r = rawList[i]
		table.insert(out, {
			Rank = i,
			UserId = r.UserId,
			Name = resolveUserName(r.UserId),
			Value = r.Value,
			Formatted = formatter(r.Value),
			IsOnline = onlineSet[r.UserId] == true,
		})
	end

	return out, cloudOk
end

function GlobalLeaderboardService.RefreshNow(): GlobalLeaderboardSnapshot
	pushOnlinePlayersToCloud()

	local ptList, ok1 = buildBoardList(odsPlaytime, function(plr)
		return PlayerDataService.GetTotalPlaytimeSeconds(plr)
	end, formatHoursBoard)

	local lvList, ok2 = buildBoardList(odsLevel, function(plr)
		return PlayerDataService.GetProfile(plr).Level or 1
	end, function(v)
		return "LV." .. tostring(math.max(1, math.floor(v)))
	end)

	local repList, ok3 = buildBoardList(odsReputation, function(plr)
		return PlayerDataService.GetProfile(plr).Reputation or 0
	end, function(v)
		return formatCompact(v) .. " REP"
	end)

	isCloudSynced = ok1 or ok2 or ok3
	latestSnapshot = {
		UpdatedAt = os.time(),
		IsCloudSynced = isCloudSynced,
		Playtime = ptList,
		Level = lvList,
		Reputation = repList,
	}

	if syncRemote and #Players:GetPlayers() > 0 then
		syncRemote:FireAllClients(latestSnapshot)
	end

	return latestSnapshot
end

function GlobalLeaderboardService.GetSnapshot(): GlobalLeaderboardSnapshot
	-- Merge live players quickly if snapshot is still empty
	if #latestSnapshot.Playtime == 0 and #Players:GetPlayers() > 0 then
		return GlobalLeaderboardService.RefreshNow()
	end
	return latestSnapshot
end

function GlobalLeaderboardService.Start(): ()
	if isRunning then
		return
	end
	isRunning = true

	initOrderedStores()
	local _, fn = ensureRemotes()
	if fn then
		fn.OnServerInvoke = function(_player: Player)
			return GlobalLeaderboardService.GetSnapshot()
		end
	end

	Players.PlayerAdded:Connect(function(plr)
		nameCache[plr.UserId] = plr.DisplayName
		task.delay(3, function()
			if isRunning and plr.Parent and syncRemote then
				syncRemote:FireClient(plr, GlobalLeaderboardService.GetSnapshot())
			end
		end)
	end)

	task.spawn(function()
		task.wait(2.5)
		if isRunning then
			GlobalLeaderboardService.RefreshNow()
		end
	end)

	refreshThread = task.spawn(function()
		while isRunning do
			task.wait(REFRESH_INTERVAL)
			if not isRunning then
				break
			end
			GlobalLeaderboardService.RefreshNow()
		end
	end)

	print("[Food Empire] GlobalLeaderboardService started (All-Time Top 25 OrderedDataStore: Playtime Hours, Level & Reputation)!")
end

function GlobalLeaderboardService.Stop(): ()
	isRunning = false
	if refreshThread then
		task.cancel(refreshThread)
		refreshThread = nil
	end
end

return GlobalLeaderboardService
