--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local playerScripts = script.Parent :: Instance
local controllersFolder = playerScripts:WaitForChild("Controllers")

local HUDController = require(controllersFolder:WaitForChild("HUDController"))
local EmpireMenuController = require(controllersFolder:WaitForChild("EmpireMenuController"))
local MinimapController = require(controllersFolder:WaitForChild("MinimapController"))
local FeedbackController = require(controllersFolder:WaitForChild("FeedbackController"))
local WaypointController = require(controllersFolder:WaitForChild("WaypointController"))
local AmbientEffectsController = require(controllersFolder:WaitForChild("AmbientEffectsController"))
local CentralNPCController = require(controllersFolder:WaitForChild("CentralNPCController"))
local BenchNPCController = require(controllersFolder:WaitForChild("BenchNPCController"))
local UrbanNPCController = require(controllersFolder:WaitForChild("UrbanNPCController"))
local AudioController = require(controllersFolder:WaitForChild("AudioController"))
local MotorbikeController = require(controllersFolder:WaitForChild("MotorbikeController"))
local BaseSelectController = require(controllersFolder:WaitForChild("BaseSelectController"))
local WeaponController = require(controllersFolder:WaitForChild("WeaponController"))
local HotbarController = require(controllersFolder:WaitForChild("HotbarController"))
local NightController = require(controllersFolder:WaitForChild("NightController"))
local RaidWarningController = require(controllersFolder:WaitForChild("RaidWarningController"))
local CinematicRevealController = require(controllersFolder:WaitForChild("CinematicRevealController"))
local SpinWheelController = require(controllersFolder:WaitForChild("SpinWheelController"))
local ScoreboardController = require(controllersFolder:WaitForChild("ScoreboardController"))
local SyndicateFamilyController = require(controllersFolder:WaitForChild("SyndicateFamilyController"))
local MovementController = require(controllersFolder:WaitForChild("MovementController"))
local SettingsController = require(controllersFolder:WaitForChild("SettingsController"))
local CombatViewmodelController = require(controllersFolder:WaitForChild("CombatViewmodelController"))
local MobileControlsController = require(controllersFolder:WaitForChild("MobileControlsController"))
local BossEncounterController = require(controllersFolder:WaitForChild("BossEncounterController"))
local RetentionController = require(controllersFolder:WaitForChild("RetentionController"))
local TaskBoardController = require(controllersFolder:WaitForChild("TaskBoardController"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local stateSync = remotes:WaitForChild("StateSync") :: RemoteEvent
local actionRequest = remotes:WaitForChild("ActionRequest") :: RemoteFunction

local lastPrintedReceiptNo = 0

local function applyState(state: { [string]: any }): ()
	local latest = state.LatestReceipt
	if typeof(latest) == "table" and typeof(latest.OrderNo) == "number" and latest.OrderNo > lastPrintedReceiptNo then
		lastPrintedReceiptNo = latest.OrderNo
		AudioController.PlayCoins()
	end
	HUDController.Update(state)
	EmpireMenuController.Update(state)
	MinimapController.Update(state)
	FeedbackController.OnStateUpdate(state)
	WaypointController.Update(state)
	if typeof(state.BaseSlot) ~= "string" or state.BaseSlot == "" then
		EmpireMenuController.Close()
		ScoreboardController.Close()
		SyndicateFamilyController.Close()
		SettingsController.Close()
		RetentionController.Close()
		TaskBoardController.Close()
		WeaponController.ExitScope()
	end
	BaseSelectController.Update(state)
	UrbanNPCController.Update(state)
	SpinWheelController.Update(state)
	RaidWarningController.Update(state)
	SyndicateFamilyController.Update(state)
	RetentionController.Update(state)
	TaskBoardController.Update(state)
end

local function sendAction(action: string, arg: any?): ()
	local ok, response = pcall(function()
		return actionRequest:InvokeServer(action, arg)
	end)
	if not ok or typeof(response) ~= "table" then
		HUDController.ShowToast("Action failed—try again!", true)
		return
	end

	if typeof(response.State) == "table" then
		applyState(response.State)
	end
	if typeof(response.Message) == "string" and response.Message ~= "OK" then
		HUDController.ShowToast(response.Message, not response.Success)
		if action == "RedeemPromoCode" or action == "ClaimPlaytimeReward" or action == "ClaimDailyVault" then
			RetentionController.ShowFeedback(response.Success == true, response.Message)
		end
	end
	if not response.Success then
		AudioController.PlayError()
	elseif action == "BuyAmmo" then
		AudioController.PlayAmmoRestock()
	elseif action == "BuyBlackMarketItem" and (arg == "KevlarArmor" or (typeof(arg) == "table" and (arg :: any).ItemId == "KevlarArmor")) then
		AudioController.PlayArmorEquip()
	elseif action == "ClaimPlaytimeReward" or action == "RedeemPromoCode" or action == "ClaimTask" or action == "ClaimDailyTaskBonus" then
		AudioController.PlayFanfare()
	elseif action == "ServeFood" then
		AudioController.PlayCoins()
	elseif action == "CookRecipe" or action == "ServeCustomerOrder" or action == "SearBoostCook" then
		AudioController.PlayCook()
	elseif action == "BuyRobuxItem" or action == "BuyWithRobuxOption" or action == "HireDefenseCompanion" or action == "BuyMotorbikeCoins" or action == "BuyDualStove" or action == "BuyVIPBooths" or action == "BuyMafiaSedan" or action == "ToggleMafiaSedan" or action == "BuyArmoredVan" or action == "ToggleArmoredVan" or action == "BuyGetawayCoupe" or action == "ToggleGetawayCoupe" or action == "BuyVehicleArmor" or action == "SetVehiclePaint" or action == "UpgradeEngineStage" or action == "SetUnderglowColor" or action == "SetDriftSmokeColor" or action == "UpgradeChefMastery" or action == "UpgradeWaiterMastery" or action == "ClaimDailyVault" or action == "TriggerGodfatherPrestige" or action == "CreateFamily" or action == "JoinFamily" or action == "CommandAllAttack" or action == "CommandAllRecall" or action == "CrackTerritoryVault" or action == "ClaimEmperorTribute" or action == "BuyWeaponMod" or action == "SetGuardStance" or action == "OrderMercenaryAssault" or action == "HireMafiaRestaurantChef" or action == "BuyFrontBusiness" or action == "CollectBusinessSafe" or action == "StartPenthouseHeist" or action == "AcceptHitContract" or action == "PlacePlayerBounty" or action == "RaidBlackoutTruck" or action == "BuySmokeGrenades" or action == "ThrowSmokeGrenade" or action == "BuyFlashbangs" or action == "ThrowFlashbang" or action == "BuyC4Charges" or action == "DeployC4Charge" or action == "BuyShadowDash" or action == "TriggerShadowDash" or action == "EquipWeaponMasterySkin" or action == "ChooseBase" or action == "UpgradeRestaurant" or action == "UpgradeDefenses" or action == "UpgradeWarehouse" or action == "HireCrew" or action == "HireWaiter" or action == "HireCourier" or action == "BuyCentralParkBranch" or action == "ToggleCentralParkStaff" or action == "DefendCentralParkBranch" or action == "StartSmugglerConvoy" or action == "StartGangWarDrop" or action == "TriggerBikeTurbo" or action == "ClaimSyndicateContract" or action == "HireRaider" or action == "BuyGuardGear" or action == "DispatchDeliveryRunner" or action == "BuyBlackMarketItem" or action == "SkipDayNight" then
		AudioController.PlayFanfare()
	elseif action ~= "GetState" and action ~= "SetSprint" then
		AudioController.PlayClick()
	end
end

local function openMarket(): ()
	WeaponController.ExitScope()
	AudioController.PlayClick()
	EmpireMenuController.ToggleTab("Market")
end

-- Initialize HUD, Tabbed Empire Menu, Minimap, Feedback VFX, Guide Arrow & Ambient Windmill/Boats
local hudGui = HUDController.Init(function(tab)
	ScoreboardController.Close()
	SyndicateFamilyController.Close()
	SettingsController.Close()
	RetentionController.Close()
	TaskBoardController.Close()
	WeaponController.ExitScope()
	AudioController.PlayClick()
	EmpireMenuController.ToggleTab(tab)
end, function()
	sendAction("ServeFood", nil)
end, function()
	sendAction("ReturnHome", nil)
end, function()
	sendAction("ThrowSmokeGrenade", nil)
end, function()
	sendAction("AcceptExpressDelivery", nil)
end, function()
	sendAction("CommandAllAttack", nil)
end, function()
	sendAction("CommandAllRecall", nil)
end, function()
	sendAction("ThrowFlashbang", nil)
end, function()
	sendAction("DeployC4Charge", nil)
end, function()
	sendAction("TriggerShadowDash", nil)
end)

EmpireMenuController.Init(hudGui, sendAction)
CinematicRevealController.Init(hudGui)
SpinWheelController.Init(hudGui, applyState)
BaseSelectController.Init(hudGui, function(slot)
	sendAction("ChooseBase", slot)
end)
MinimapController.Init(hudGui)
FeedbackController.Init(hudGui)
NightController.Init(hudGui, function()
	sendAction("SkipDayNight", nil)
end)
RaidWarningController.Init(hudGui)
ScoreboardController.Init(hudGui, function()
	SyndicateFamilyController.Close()
	SettingsController.Close()
	RetentionController.Close()
	TaskBoardController.Close()
	EmpireMenuController.Close()
	AudioController.PlayClick()
end)
SyndicateFamilyController.Init(hudGui, sendAction, function()
	AudioController.PlayClick()
end, function()
	ScoreboardController.Close()
	SettingsController.Close()
	RetentionController.Close()
	TaskBoardController.Close()
	EmpireMenuController.Close()
	WeaponController.ExitScope()
end)
SettingsController.Init(hudGui, function()
	ScoreboardController.Close()
	SyndicateFamilyController.Close()
	RetentionController.Close()
	TaskBoardController.Close()
	EmpireMenuController.Close()
	WeaponController.ExitScope()
end)
RetentionController.Init(hudGui, sendAction, function()
	ScoreboardController.Close()
	SyndicateFamilyController.Close()
	SettingsController.Close()
	TaskBoardController.Close()
	EmpireMenuController.Close()
	WeaponController.ExitScope()
end)
TaskBoardController.Init(hudGui, sendAction, function()
	ScoreboardController.Close()
	SyndicateFamilyController.Close()
	SettingsController.Close()
	RetentionController.Close()
	EmpireMenuController.Close()
	WeaponController.ExitScope()
end)
WaypointController.Start()
AmbientEffectsController.Start()
CentralNPCController.Start()
BenchNPCController.Start()
UrbanNPCController.Start()
MovementController.Init(hudGui)
CombatViewmodelController.Init()
WeaponController.Start(function()
	EmpireMenuController.ToggleTab("BlackMarket")
end)
MotorbikeController.Start()
MobileControlsController.Init()
BossEncounterController.Init(hudGui)
HotbarController.Init()

-- Keyboard shortcuts (Tab = Scoreboard, O = Syndicate Family, C = Kitchen, B = Warehouses, U = Upgrades, H = Base, G = Guide Arrow, LeftShift = Sprint)
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if BaseSelectController.IsOpen() then
		return
	end
	if input.KeyCode == Enum.KeyCode.Tab and not UserInputService:GetFocusedTextBox() then
		SyndicateFamilyController.Close()
		SettingsController.Close()
		RetentionController.Close()
		TaskBoardController.Close()
		EmpireMenuController.Close()
		ScoreboardController.Toggle()
		return
	end
	if input.KeyCode == Enum.KeyCode.O and not UserInputService:GetFocusedTextBox() then
		SettingsController.Close()
		RetentionController.Close()
		TaskBoardController.Close()
		SyndicateFamilyController.Toggle()
		return
	end
	if input.KeyCode == Enum.KeyCode.I and not UserInputService:GetFocusedTextBox() then
		SettingsController.Close()
		SyndicateFamilyController.Close()
		TaskBoardController.Close()
		RetentionController.Toggle()
		return
	end
	if input.KeyCode == Enum.KeyCode.V and not UserInputService:GetFocusedTextBox() then
		SettingsController.Close()
		SyndicateFamilyController.Close()
		RetentionController.Close()
		ScoreboardController.Close()
		EmpireMenuController.Close()
		WeaponController.ExitScope()
		TaskBoardController.Toggle()
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape then
		if TaskBoardController.IsOpen() then
			TaskBoardController.Close()
			return
		end
		if RetentionController.IsOpen() then
			RetentionController.Close()
			return
		end
		if SettingsController.IsOpen() then
			SettingsController.Close()
			return
		end
		if SyndicateFamilyController.IsOpen() then
			SyndicateFamilyController.Close()
			return
		end
		if ScoreboardController.IsOpen() then
			ScoreboardController.Close()
			return
		end
	end
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.C then
		SyndicateFamilyController.Close()
		SettingsController.Close()
		RetentionController.Close()
		TaskBoardController.Close()
		WeaponController.ExitScope()
		AudioController.PlayClick()
		EmpireMenuController.ToggleTab("Kitchen")
	elseif input.KeyCode == Enum.KeyCode.B then
		SyndicateFamilyController.Close()
		SettingsController.Close()
		RetentionController.Close()
		TaskBoardController.Close()
		WeaponController.ExitScope()
		AudioController.PlayClick()
		EmpireMenuController.ToggleTab("Warehouses")
	elseif input.KeyCode == Enum.KeyCode.U then
		SyndicateFamilyController.Close()
		SettingsController.Close()
		RetentionController.Close()
		TaskBoardController.Close()
		WeaponController.ExitScope()
		AudioController.PlayClick()
		EmpireMenuController.ToggleTab("Upgrades")
	elseif input.KeyCode == Enum.KeyCode.P then
		SyndicateFamilyController.Close()
		SettingsController.Close()
		RetentionController.Close()
		TaskBoardController.Close()
		WeaponController.ExitScope()
		AudioController.PlayClick()
		EmpireMenuController.ToggleTab("Shop")
	elseif input.KeyCode == Enum.KeyCode.M then
		SyndicateFamilyController.Close()
		SettingsController.Close()
		RetentionController.Close()
		TaskBoardController.Close()
		openMarket()
	elseif input.KeyCode == Enum.KeyCode.N then
		sendAction("SkipDayNight", nil)
	elseif input.KeyCode == Enum.KeyCode.H then
		sendAction("ReturnHome", nil)
	elseif input.KeyCode == Enum.KeyCode.J then
		sendAction("ToggleMafiaSedan", nil)
	elseif input.KeyCode == Enum.KeyCode.K then
		sendAction("ToggleArmoredVan", nil)
	elseif input.KeyCode == Enum.KeyCode.L then
		sendAction("ToggleGetawayCoupe", nil)
	elseif input.KeyCode == Enum.KeyCode.X then
		sendAction("SetGuardStance", nil)
	elseif input.KeyCode == Enum.KeyCode.Y then
		sendAction("CommandAllAttack", nil)
	elseif input.KeyCode == Enum.KeyCode.Z then
		-- Respect Sniper Scope Zoom on [Z] so zooming never accidentally recalls your whole squad!
		if not WeaponController.IsScoped() then
			sendAction("CommandAllRecall", nil)
		end
	elseif input.KeyCode == Enum.KeyCode.T then
		sendAction("ThrowSmokeGrenade", nil)
	elseif input.KeyCode == Enum.KeyCode.Six then
		-- Only fire tactical gadget on [6] when Hotbar Slot 6 has no weapon (prevents weapon-switch misfire!)
		if not HotbarController.HasToolInSlot(6) then
			sendAction("ThrowFlashbang", nil)
		end
	elseif input.KeyCode == Enum.KeyCode.Seven then
		if not HotbarController.HasToolInSlot(7) then
			sendAction("DeployC4Charge", nil)
		end
	elseif input.KeyCode == Enum.KeyCode.Eight then
		if not HotbarController.HasToolInSlot(8) then
			sendAction("TriggerShadowDash", nil)
		end
	elseif input.KeyCode == Enum.KeyCode.G then
		local on = WaypointController.Toggle()
		HUDController.ShowToast(if on then "Objective Guide Arrow: ON" else "Objective Guide Arrow: OFF", false)
	elseif input.KeyCode == Enum.KeyCode.Zero then
		local fpOn = CombatViewmodelController.ToggleFirstPerson()
		AudioController.PlayClick()
		HUDController.ShowToast(if fpOn then "Combat Arena View: 1ST PERSON (AUTO)" else "Combat Arena View: 3RD PERSON", false)
	elseif input.KeyCode == Enum.KeyCode.LeftShift then
		-- Client MovementController drives zero-latency on-foot momentum Sprint;
		-- only send SetSprint to server when riding a vehicle to trigger Vehicle Turbo!
		if Players.LocalPlayer:GetAttribute("OnScooter") == true then
			task.spawn(sendAction, "SetSprint", true)
		end
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.KeyCode == Enum.KeyCode.LeftShift then
		if Players.LocalPlayer:GetAttribute("OnScooter") == true then
			task.spawn(sendAction, "SetSprint", false)
		end
	end
end)

stateSync.OnClientEvent:Connect(function(state: { [string]: any })
	if typeof(state) == "table" then
		applyState(state)
	end
end)

task.spawn(function()
	local milestoneEv = remotes:WaitForChild("MilestoneToast", 10)
	if milestoneEv and milestoneEv:IsA("RemoteEvent") then
		milestoneEv.OnClientEvent:Connect(function(msg: string)
			AudioController.PlayFanfare()
			HUDController.ShowToast(msg, false)
			local up = string.upper(msg)
			if string.find(up, "PENTHOUSE") or string.find(up, "VAULT") or string.find(up, "CAPTURED") or string.find(up, "BULLION") then
				FeedbackController.ShowRaidLootBanner("SYNDICATE OPERATION", msg, Color3.fromRGB(246, 200, 82))
			end
		end)
	end
end)

task.spawn(function()
	local dmgEv = remotes:WaitForChild("DamageIndicator", 10)
	if dmgEv and dmgEv:IsA("RemoteEvent") then
		dmgEv.OnClientEvent:Connect(function(attackerPos: any, _attackerName: any)
			if typeof(attackerPos) == "Vector3" then
				WeaponController.TriggerDamageIndicator(attackerPos)
			end
		end)
	end
end)

task.spawn(function()
	local lootEv = remotes:WaitForChild("LootPickup", 10)
	if lootEv and lootEv:IsA("RemoteEvent") then
		lootEv.OnClientEvent:Connect(function(kind: any, label: any, worldPos: any)
			if kind == "Ammo" then
				AudioController.PlayAmmoRestock()
			elseif kind == "Armor" then
				AudioController.PlayArmorEquip()
			else
				AudioController.PlayCoins()
			end
			if typeof(label) == "string" and label ~= "" then
				HUDController.ShowToast("LOOT COLLECTED: " .. label, false)
			end
			local _ = worldPos
		end)
	end
end)

task.spawn(function()
	sendAction("GetState", nil)
end)

print("[Food Empire] All Client Controllers active (HUD, Menu, Minimap, Feedback, Waypoint, Sprint & Base Return) for", Players.LocalPlayer.Name)
