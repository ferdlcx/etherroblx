--!strict
-- Procedural Clean HxH Adventure / Greed Island Spell-Card UI for Extract Beacon:
--   * Persistent Top-Left HUD Extract Beacon button showing Creds cost, Haul count, and zone readiness -> fires ActivateBeacon().
--   * Center-Bottom countdown progress bar while BeaconState is "Channeling".
--   * High-contrast crimson interrupt warning when BeaconState becomes "Cancelled" (hit/damaged) or rejected (e.g. InCombat).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetRegistry = require(Shared:WaitForChild("AssetRegistry"))
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local ProfileController = require(script.Parent:WaitForChild("ProfileController"))

export type ProfileSnapshot = ItemTypes.ProfileSnapshot

type ModalTarget = {
	IsOpen: (self: any) -> boolean,
}

type BannerVisualMode = "Hidden" | "Channeling" | "Cancelled" | "Completed" | "Rejected"

local PALETTE = {
	SurfacePrimary = Color3.fromHex("#252830"),
	SurfaceSecondary = Color3.fromHex("#2E323D"),
	SurfaceElevated = Color3.fromHex("#3B404F"),
	SurfaceMuted = Color3.fromHex("#22242B"),
	SurfaceDanger = Color3.fromHex("#3A151B"),
	SurfaceSuccess = Color3.fromHex("#1E3326"),
	BorderDim = Color3.fromHex("#52586A"),
	BorderSubtle = Color3.fromHex("#7A8296"),
	TextPrimary = Color3.fromHex("#F6EFE2"),
	TextSecondary = Color3.fromHex("#C8C2B4"),
	TextMuted = Color3.fromHex("#8E8A80"),
	AccentGold = Color3.fromHex("#E5C158"),
	AccentCream = Color3.fromHex("#F5ECD7"),
	AccentSilver = Color3.fromHex("#CBD2E1"),
	AccentAzure = Color3.fromHex("#62D6EE"),
	AccentHealthy = Color3.fromHex("#5EC269"),
	AccentWarning = Color3.fromHex("#E69F3B"),
	AccentDanger = Color3.fromHex("#D94B5A"),
	AccentDangerBright = Color3.fromHex("#FF4D5E"),
}

local BeaconUIController = {}

local localPlayer = Players.LocalPlayer
local activateBeaconRemote: RemoteEvent? = nil
local beaconStateRemote: RemoteEvent? = nil
local inventoryUI: ModalTarget? = nil
local lootCrateUI: ModalTarget? = nil

local screenGui: ScreenGui? = nil

-- Top-Left HUD Extract Beacon Card Button
local beaconHudButton: TextButton? = nil
local beaconHudScale: UIScale? = nil
local beaconHudStroke: UIStroke? = nil
local beaconGemFrame: Frame? = nil
local beaconGemCore: Frame? = nil
local beaconKeybindBadge: Frame? = nil
local beaconTitleLabel: TextLabel? = nil
local beaconCostBadge: TextLabel? = nil
local beaconSubLabel: TextLabel? = nil

-- Center-Bottom Countdown & Interrupt Alert Card
local channelCard: Frame? = nil
local channelScale: UIScale? = nil
local channelStroke: UIStroke? = nil
local channelInnerStroke: UIStroke? = nil
local channelTopTrim: Frame? = nil
local channelTitleLabel: TextLabel? = nil
local channelTimerLabel: TextLabel? = nil
local channelTrackFrame: Frame? = nil
local channelFillFrame: Frame? = nil
local channelFillGradient: UIGradient? = nil
local channelDetailLabel: TextLabel? = nil

local activeHumSound: Sound? = nil

local currentCreds = 0
local currentHaulCount = 0
local lastActivateSentAt = 0

local bannerMode: BannerVisualMode = "Hidden"
local bannerStateToken = 0
local channelTotalSeconds = Config.Beacon.MinChannel
local channelEndClock = 0

local isInitialized = false
local isStarted = false

local function isTouchOnlyPreferred(): boolean
	return UserInputService.TouchEnabled and not UserInputService.MouseEnabled
end

local function addCorner(parent: Instance, radiusOffset: number): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radiusOffset)
	corner.Parent = parent
	return corner
end

local function addStroke(parent: Instance, color: Color3, thickness: number, transparency: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = transparency
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

local function stopBeaconHumSound()
	local sound = activeHumSound
	activeHumSound = nil
	if sound ~= nil then
		sound:Stop()
		sound:Destroy()
	end
end

local function startBeaconHumSound()
	stopBeaconHumSound()
	local soundId = AssetRegistry.Sounds.BeaconHum
	if type(soundId) ~= "string" or soundId == "" or soundId == AssetRegistry.Placeholder then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = "BeaconChannelHum"
	sound.SoundId = soundId
	sound.Volume = 0.4
	sound.Looped = true
	sound.Parent = SoundService
	sound:Play()
	activeHumSound = sound
end

local function isLocalPlayerInSafeCitadel(): boolean
	if localPlayer == nil then
		return false
	end
	local zoneAttr = localPlayer:GetAttribute("CurrentZone")
	local zoneName = if type(zoneAttr) == "string" and zoneAttr ~= "" then zoneAttr else Config.Zones.DefaultZone
	if zoneName == Enums.Zone.Citadel then
		return true
	end
	return localPlayer:GetAttribute("InSafeZone") == true
end

local function refreshHudButtonVisuals()
	local btn = beaconHudButton
	local stroke = beaconHudStroke
	local gem = beaconGemFrame
	local gemCore = beaconGemCore
	local title = beaconTitleLabel
	local costBadge = beaconCostBadge
	local sub = beaconSubLabel
	local keyBadge = beaconKeybindBadge

	if
		btn == nil
		or stroke == nil
		or gem == nil
		or gemCore == nil
		or title == nil
		or costBadge == nil
		or sub == nil
	then
		return
	end

	if keyBadge ~= nil then
		keyBadge.Visible = not isTouchOnlyPreferred()
	end

	local cost = Config.Beacon.CredsCost
	costBadge.Text = `{cost} Creds`

	if bannerMode == "Channeling" then
		local rem = math.max(0, channelEndClock - os.clock())
		btn.BackgroundColor3 = PALETTE.SurfaceElevated
		stroke.Color = PALETTE.AccentAzure
		stroke.Transparency = 0.1
		gem.BackgroundColor3 = PALETTE.AccentAzure
		gemCore.BackgroundColor3 = PALETTE.AccentCream
		title.TextColor3 = PALETTE.AccentCream
		costBadge.TextColor3 = PALETTE.AccentAzure
		sub.Text = `Channeling Return... ({math.ceil(rem)}s)`
		sub.TextColor3 = PALETTE.AccentAzure
		return
	end

	if isLocalPlayerInSafeCitadel() then
		btn.BackgroundColor3 = PALETTE.SurfaceMuted
		stroke.Color = PALETTE.BorderDim
		stroke.Transparency = 0.45
		gem.BackgroundColor3 = PALETTE.BorderSubtle
		gemCore.BackgroundColor3 = PALETTE.TextMuted
		title.TextColor3 = PALETTE.TextSecondary
		costBadge.TextColor3 = PALETTE.TextMuted
		sub.Text = "At The Citadel • Safe Town"
		sub.TextColor3 = PALETTE.TextMuted
		return
	end

	if currentCreds < cost then
		btn.BackgroundColor3 = PALETTE.SurfacePrimary
		stroke.Color = PALETTE.AccentDanger
		stroke.Transparency = 0.3
		gem.BackgroundColor3 = PALETTE.BorderDim
		gemCore.BackgroundColor3 = PALETTE.AccentDanger
		title.TextColor3 = PALETTE.TextSecondary
		costBadge.TextColor3 = PALETTE.AccentDanger
		sub.Text = `Need {cost} Creds (Have {currentCreds})`
		sub.TextColor3 = PALETTE.AccentDanger
		return
	end

	btn.BackgroundColor3 = PALETTE.SurfacePrimary
	stroke.Color = PALETTE.AccentGold
	stroke.Transparency = 0.22
	gem.BackgroundColor3 = PALETTE.AccentGold
	gemCore.BackgroundColor3 = PALETTE.AccentAzure
	title.TextColor3 = PALETTE.AccentCream
	costBadge.TextColor3 = PALETTE.AccentGold

	if currentHaulCount > 0 then
		sub.Text = `Extract {currentHaulCount} Haul Item(s) to Citadel`
		sub.TextColor3 = PALETTE.AccentGold
	else
		sub.Text = "Return to The Citadel (5-15s)"
		sub.TextColor3 = PALETTE.TextSecondary
	end
end

local function flashHudButtonDanger()
	local btn = beaconHudButton
	local stroke = beaconHudStroke
	local scale = beaconHudScale
	if btn == nil or stroke == nil or scale == nil then
		return
	end

	stroke.Color = PALETTE.AccentDangerBright
	stroke.Transparency = 0
	btn.BackgroundColor3 = PALETTE.SurfaceDanger
	scale.Scale = 0.96

	TweenService:Create(
		scale,
		TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1.0 }
	):Play()

	task.delay(0.38, function()
		refreshHudButtonVisuals()
	end)
end

local function hideChannelCardAnimated(expectedToken: number)
	local card = channelCard
	local scale = channelScale
	local stroke = channelStroke
	if card == nil or scale == nil or stroke == nil then
		return
	end
	if bannerStateToken ~= expectedToken then
		return
	end

	bannerMode = "Hidden"
	refreshHudButtonVisuals()

	local closeInfo = TweenInfo.new(Config.UI.TweenCloseSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local fadeTween = TweenService:Create(card, closeInfo, { BackgroundTransparency = 1 })
	TweenService:Create(scale, closeInfo, { Scale = 0.94 }):Play()
	TweenService:Create(stroke, closeInfo, { Transparency = 1 }):Play()
	fadeTween:Play()

	fadeTween.Completed:Connect(function()
		if bannerStateToken == expectedToken and bannerMode == "Hidden" then
			card.Visible = false
		end
	end)
end

local function presentChannelCardBase(bgColor: Color3, borderColor: Color3, trimColor: Color3)
	local card = channelCard
	local scale = channelScale
	local stroke = channelStroke
	local innerStroke = channelInnerStroke
	local topTrim = channelTopTrim
	if card == nil or scale == nil or stroke == nil or innerStroke == nil or topTrim == nil then
		return
	end

	card.Visible = true
	card.BackgroundColor3 = bgColor
	card.BackgroundTransparency = 0.25
	stroke.Color = borderColor
	stroke.Transparency = 0.12
	innerStroke.Color = borderColor
	innerStroke.Transparency = 0.65
	topTrim.BackgroundColor3 = trimColor

	local openInfo = TweenInfo.new(Config.UI.TweenOpenSeconds, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	TweenService:Create(card, openInfo, { BackgroundTransparency = 0.04 }):Play()
	TweenService:Create(scale, openInfo, { Scale = 1.0 }):Play()
end

local function playCardDangerJolt()
	local card = channelCard
	local scale = channelScale
	if card == nil or scale == nil then
		return
	end

	local baseYOffset = if isTouchOnlyPreferred() then -196 else -184
	scale.Scale = 1.06
	TweenService:Create(
		scale,
		TweenInfo.new(0.26, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1.0 }
	):Play()

	card.Position = UDim2.new(0.5, -8, 1, baseYOffset)
	task.delay(0.045, function()
		if card.Parent ~= nil and (bannerMode == "Cancelled" or bannerMode == "Rejected") then
			card.Position = UDim2.new(0.5, 7, 1, baseYOffset)
		end
	end)
	task.delay(0.09, function()
		if card.Parent ~= nil and (bannerMode == "Cancelled" or bannerMode == "Rejected") then
			card.Position = UDim2.new(0.5, -4, 1, baseYOffset)
		end
	end)
	task.delay(0.135, function()
		if card.Parent ~= nil then
			card.Position = UDim2.new(0.5, 0, 1, baseYOffset)
		end
	end)
end

local function showRejectedWarning(titleText: string, detailText: string)
	if bannerMode == "Channeling" then
		return
	end

	bannerStateToken += 1
	local myToken = bannerStateToken
	bannerMode = "Rejected"

	presentChannelCardBase(PALETTE.SurfaceDanger, PALETTE.AccentDangerBright, PALETTE.AccentDangerBright)

	if channelTitleLabel ~= nil then
		channelTitleLabel.Text = titleText
		channelTitleLabel.TextColor3 = PALETTE.AccentDangerBright
	end
	if channelTimerLabel ~= nil then
		channelTimerLabel.Text = "BLOCKED"
		channelTimerLabel.TextColor3 = PALETTE.AccentDangerBright
	end
	if channelFillFrame ~= nil then
		channelFillFrame.Size = UDim2.fromScale(1, 1)
		channelFillFrame.BackgroundColor3 = PALETTE.AccentDanger
	end
	if channelFillGradient ~= nil then
		channelFillGradient.Enabled = false
	end
	if channelDetailLabel ~= nil then
		channelDetailLabel.Text = detailText
		channelDetailLabel.TextColor3 = PALETTE.AccentCream
	end

	flashHudButtonDanger()
	playCardDangerJolt()

	task.delay(Config.UI.BeaconNoticeHoldSeconds, function()
		hideChannelCardAnimated(myToken)
	end)
end

local function enterChannelingState(secondsLeft: number)
	local clampedSeconds = math.clamp(secondsLeft, 0.1, Config.Beacon.MaxChannel + 2)
	local now = os.clock()

	if bannerMode ~= "Channeling" then
		bannerStateToken += 1
		bannerMode = "Channeling"
		channelTotalSeconds = math.max(clampedSeconds, Config.Beacon.MinChannel)
		channelEndClock = now + clampedSeconds
		startBeaconHumSound()

		if channelScale ~= nil then
			channelScale.Scale = 0.94
		end
		presentChannelCardBase(PALETTE.SurfacePrimary, PALETTE.AccentAzure, PALETTE.AccentGold)
	else
		if clampedSeconds > channelTotalSeconds then
			channelTotalSeconds = clampedSeconds
		end
		-- Gently resync against authoritative server whole-second ticks without jarring visual jumps.
		local serverTargetEnd = now + clampedSeconds
		if math.abs(serverTargetEnd - channelEndClock) > 0.45 then
			channelEndClock = serverTargetEnd
		end
	end

	if channelTitleLabel ~= nil then
		channelTitleLabel.Text = "EXTRACT BEACON  •  CHANNELING"
		channelTitleLabel.TextColor3 = PALETTE.AccentCream
	end
	if channelTimerLabel ~= nil then
		channelTimerLabel.TextColor3 = PALETTE.AccentAzure
	end
	if channelFillFrame ~= nil then
		channelFillFrame.BackgroundColor3 = Color3.new(1, 1, 1)
	end
	if channelFillGradient ~= nil then
		channelFillGradient.Enabled = true
	end
	if channelDetailLabel ~= nil then
		channelDetailLabel.Text = "Returning to The Citadel • Taking damage cancels (Creds lost)"
		channelDetailLabel.TextColor3 = PALETTE.AccentWarning
	end

	refreshHudButtonVisuals()
end

local function enterCancelledState()
	stopBeaconHumSound()
	bannerStateToken += 1
	local myToken = bannerStateToken
	bannerMode = "Cancelled"

	presentChannelCardBase(PALETTE.SurfaceDanger, PALETTE.AccentDangerBright, PALETTE.AccentDangerBright)

	if channelTitleLabel ~= nil then
		channelTitleLabel.Text = "EXTRACT BEACON CANCELLED!"
		channelTitleLabel.TextColor3 = PALETTE.AccentDangerBright
	end
	if channelTimerLabel ~= nil then
		channelTimerLabel.Text = "INTERRUPTED"
		channelTimerLabel.TextColor3 = PALETTE.AccentDangerBright
	end
	if channelFillFrame ~= nil then
		channelFillFrame.Size = UDim2.fromScale(1, 1)
		channelFillFrame.BackgroundColor3 = PALETTE.AccentDangerBright
	end
	if channelFillGradient ~= nil then
		channelFillGradient.Enabled = false
	end
	if channelDetailLabel ~= nil then
		channelDetailLabel.Text = "Hit by attack! Extraction aborted & Creds were consumed."
		channelDetailLabel.TextColor3 = PALETTE.AccentCream
	end

	flashHudButtonDanger()
	playCardDangerJolt()

	task.delay(Config.UI.BeaconCancelHoldSeconds, function()
		hideChannelCardAnimated(myToken)
	end)
end

local function enterCompletedState()
	stopBeaconHumSound()
	bannerStateToken += 1
	local myToken = bannerStateToken
	bannerMode = "Completed"

	presentChannelCardBase(PALETTE.SurfaceSuccess, PALETTE.AccentHealthy, PALETTE.AccentGold)

	if channelTitleLabel ~= nil then
		channelTitleLabel.Text = "EXTRACTION COMPLETE!"
		channelTitleLabel.TextColor3 = PALETTE.AccentHealthy
	end
	if channelTimerLabel ~= nil then
		channelTimerLabel.Text = "ARRIVED"
		channelTimerLabel.TextColor3 = PALETTE.AccentGold
	end
	if channelFillFrame ~= nil then
		channelFillFrame.Size = UDim2.fromScale(1, 1)
		channelFillFrame.BackgroundColor3 = PALETTE.AccentHealthy
	end
	if channelFillGradient ~= nil then
		channelFillGradient.Enabled = false
	end
	if channelDetailLabel ~= nil then
		channelDetailLabel.Text = "Returned safely to The Citadel • Haul moved to Inventory."
		channelDetailLabel.TextColor3 = PALETTE.AccentCream
	end

	refreshHudButtonVisuals()

	task.delay(Config.UI.BeaconCompleteHoldSeconds, function()
		hideChannelCardAnimated(myToken)
	end)
end

local function handleBeaconStateEvent(inPlayerId: any, inState: any, inSecondsLeft: any)
	if localPlayer == nil then
		return
	end
	if typeof(inPlayerId) ~= "number" or inPlayerId ~= localPlayer.UserId then
		return
	end
	if typeof(inState) ~= "string" then
		return
	end
	local secondsLeft = if typeof(inSecondsLeft) == "number" and inSecondsLeft == inSecondsLeft
		then math.max(0, inSecondsLeft)
		else 0

	if inState == "Channeling" then
		enterChannelingState(secondsLeft)
	elseif inState == "Cancelled" then
		enterCancelledState()
	elseif inState == "Completed" then
		enterCompletedState()
	end
end

local function handleServerBeaconError()
	if localPlayer == nil then
		return
	end
	local reason = localPlayer:GetAttribute("BeaconLastError")
	if type(reason) ~= "string" or reason == "" then
		return
	end

	if reason == "InCombat" then
		showRejectedWarning(
			"CANNOT EXTRACT IN COMBAT!",
			`Wait {Config.CombatLogSeconds}s out of combat before activating Extract Beacon.`
		)
	elseif reason == "InsufficientCreds" then
		showRejectedWarning(
			"INSUFFICIENT CREDS!",
			`Extract Beacon requires {Config.Beacon.CredsCost} Creds (you have {currentCreds}).`
		)
	elseif reason == "AlreadyInCitadel" then
		showRejectedWarning(
			"ALREADY AT THE CITADEL",
			"You are already inside Hunter Town Sanctuary."
		)
	elseif reason == "NotAlive" then
		showRejectedWarning(
			"EXTRACTION UNAVAILABLE",
			"Cannot activate Extract Beacon while defeated."
		)
	end
end

function BeaconUIController:RequestActivateBeacon()
	if localPlayer == nil then
		return
	end
	if bannerMode == "Channeling" then
		return
	end

	local character = localPlayer.Character
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid == nil or humanoid.Health <= 0 then
		return
	end

	if isLocalPlayerInSafeCitadel() then
		showRejectedWarning(
			"ALREADY AT THE CITADEL",
			"Extract Beacon can only be used outside Hunter Town Sanctuary."
		)
		return
	end

	local cost = Config.Beacon.CredsCost
	if currentCreds < cost then
		showRejectedWarning(
			"INSUFFICIENT CREDS!",
			`Extract Beacon costs {cost} Creds (current balance: {currentCreds} Creds).`
		)
		return
	end

	local now = os.clock()
	if (now - lastActivateSentAt) < Config.RateLimits.ActivateBeaconSeconds then
		return
	end
	lastActivateSentAt = now

	local scale = beaconHudScale
	if scale ~= nil then
		scale.Scale = 0.96
		TweenService:Create(
			scale,
			TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = 1.0 }
		):Play()
	end

	local remote = activateBeaconRemote
	if remote ~= nil then
		remote:FireServer()
	end
end

local function stepChannelCountdown()
	if bannerMode ~= "Channeling" then
		return
	end

	local remaining = math.max(0, channelEndClock - os.clock())
	local denom = math.max(0.1, channelTotalSeconds)
	local ratio = math.clamp(remaining / denom, 0, 1)

	if channelFillFrame ~= nil then
		channelFillFrame.Size = UDim2.fromScale(ratio, 1)
	end
	if channelTimerLabel ~= nil then
		channelTimerLabel.Text = string.format("%.1fs", remaining)
	end
	if beaconSubLabel ~= nil then
		beaconSubLabel.Text = `Channeling Return... ({math.ceil(remaining)}s)`
	end
end

local function buildProceduralUI()
	if localPlayer == nil then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("AetherBeaconGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "AetherBeaconGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 13
	gui.Parent = playerGui
	screenGui = gui

	-- 1. Top-Left HUD Extract Beacon Card Button (stacked cleanly beneath ZoneAndPityCluster at y = 102)
	local hudBtn = Instance.new("TextButton")
	hudBtn.Name = "ExtractBeaconHudButton"
	hudBtn.AutoButtonColor = false
	hudBtn.Text = ""
	hudBtn.Position = UDim2.new(0, 14, 0, 102)
	hudBtn.Size = UDim2.new(0, 248, 0, 52)
	hudBtn.BackgroundColor3 = PALETTE.SurfacePrimary
	hudBtn.BackgroundTransparency = 0.08
	hudBtn.BorderSizePixel = 0
	hudBtn.Parent = gui
	addCorner(hudBtn, 8)
	beaconHudButton = hudBtn

	local hudScale = Instance.new("UIScale")
	hudScale.Scale = 1.0
	hudScale.Parent = hudBtn
	beaconHudScale = hudScale

	beaconHudStroke = addStroke(hudBtn, PALETTE.AccentGold, 1.2, 0.22)

	-- Printed Greed Island inner card trim
	local hudInnerTrim = Instance.new("Frame")
	hudInnerTrim.Name = "BinderTrim"
	hudInnerTrim.BackgroundTransparency = 1
	hudInnerTrim.Position = UDim2.new(0, 3, 0, 3)
	hudInnerTrim.Size = UDim2.new(1, -6, 1, -6)
	hudInnerTrim.Parent = hudBtn
	addCorner(hudInnerTrim, 6)
	addStroke(hudInnerTrim, PALETTE.AccentSilver, 1, 0.78)

	-- Carved BeaconStone Gem Emblem
	local gemOuter = Instance.new("Frame")
	gemOuter.Name = "BeaconStoneEmblem"
	gemOuter.AnchorPoint = Vector2.new(0, 0.5)
	gemOuter.Position = UDim2.new(0, 11, 0.5, 0)
	gemOuter.Size = UDim2.new(0, 26, 0, 32)
	gemOuter.BackgroundColor3 = PALETTE.AccentGold
	gemOuter.BackgroundTransparency = 0.12
	gemOuter.BorderSizePixel = 0
	gemOuter.Parent = hudBtn
	addCorner(gemOuter, 6)
	addStroke(gemOuter, PALETTE.AccentCream, 1, 0.45)
	beaconGemFrame = gemOuter

	local gemInner = Instance.new("Frame")
	gemInner.Name = "GemCrystal"
	gemInner.AnchorPoint = Vector2.new(0.5, 0.5)
	gemInner.Position = UDim2.new(0.5, 0, 0.5, 0)
	gemInner.Size = UDim2.new(0, 14, 0, 20)
	gemInner.BackgroundColor3 = PALETTE.AccentAzure
	gemInner.BorderSizePixel = 0
	gemInner.Parent = gemOuter
	addCorner(gemInner, 4)
	beaconGemCore = gemInner

	local title = Instance.new("TextLabel")
	title.Name = "BeaconTitle"
	title.BackgroundTransparency = 1
	title.Position = UDim2.new(0, 45, 0, 7)
	title.Size = UDim2.new(0, 126, 0, 16)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 11
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = PALETTE.AccentCream
	title.Text = "EXTRACT BEACON"
	title.Parent = hudBtn
	beaconTitleLabel = title

	local keyBadge = Instance.new("Frame")
	keyBadge.Name = "KeybindBadge"
	keyBadge.AnchorPoint = Vector2.new(1, 0)
	keyBadge.Position = UDim2.new(1, -8, 0, 7)
	keyBadge.Size = UDim2.new(0, 22, 0, 15)
	keyBadge.BackgroundColor3 = PALETTE.SurfaceSecondary
	keyBadge.BorderSizePixel = 0
	keyBadge.Visible = not isTouchOnlyPreferred()
	keyBadge.Parent = hudBtn
	addCorner(keyBadge, 4)
	addStroke(keyBadge, PALETTE.BorderSubtle, 1, 0.45)
	beaconKeybindBadge = keyBadge

	local keyLabel = Instance.new("TextLabel")
	keyLabel.BackgroundTransparency = 1
	keyLabel.Size = UDim2.fromScale(1, 1)
	keyLabel.Font = Enum.Font.GothamBold
	keyLabel.TextSize = 9
	keyLabel.TextColor3 = PALETTE.AccentSilver
	keyLabel.Text = "B"
	keyLabel.Parent = keyBadge

	local costTag = Instance.new("TextLabel")
	costTag.Name = "CredsCostLabel"
	costTag.AnchorPoint = Vector2.new(1, 0)
	costTag.Position = UDim2.new(1, -34, 0, 7)
	costTag.Size = UDim2.new(0, 66, 0, 16)
	costTag.BackgroundTransparency = 1
	costTag.Font = Enum.Font.GothamBold
	costTag.TextSize = 10
	costTag.TextXAlignment = Enum.TextXAlignment.Right
	costTag.TextColor3 = PALETTE.AccentGold
	costTag.Text = `{Config.Beacon.CredsCost} Creds`
	costTag.Parent = hudBtn
	beaconCostBadge = costTag

	local sub = Instance.new("TextLabel")
	sub.Name = "BeaconStatusSub"
	sub.BackgroundTransparency = 1
	sub.Position = UDim2.new(0, 45, 0, 26)
	sub.Size = UDim2.new(1, -54, 0, 16)
	sub.Font = Enum.Font.GothamMedium
	sub.TextSize = 10
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.TextTruncate = Enum.TextTruncate.AtEnd
	sub.TextColor3 = PALETTE.TextSecondary
	sub.Text = "Return to The Citadel (5-15s)"
	sub.Parent = hudBtn
	beaconSubLabel = sub

	hudBtn.MouseEnter:Connect(function()
		if bannerMode ~= "Channeling" and not isLocalPlayerInSafeCitadel() then
			TweenService:Create(
				hudBtn,
				TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundColor3 = PALETTE.SurfaceElevated }
			):Play()
		end
	end)

	hudBtn.MouseLeave:Connect(function()
		refreshHudButtonVisuals()
	end)

	hudBtn.Activated:Connect(function()
		BeaconUIController:RequestActivateBeacon()
	end)

	-- 2. Center-Bottom Beacon Channeling Countdown & Crimson Interrupt Warning Card
	local baseYOffset = if isTouchOnlyPreferred() then -196 else -184
	local card = Instance.new("Frame")
	card.Name = "BeaconChannelCard"
	card.Visible = false
	card.Active = false
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.Position = UDim2.new(0.5, 0, 1, baseYOffset)
	card.Size = UDim2.new(0, 356, 0, 76)
	card.BackgroundColor3 = PALETTE.SurfacePrimary
	card.BackgroundTransparency = 0.04
	card.BorderSizePixel = 0
	card.Parent = gui
	addCorner(card, 9)
	channelCard = card

	local cScale = Instance.new("UIScale")
	cScale.Scale = 1.0
	cScale.Parent = card
	channelScale = cScale

	channelStroke = addStroke(card, PALETTE.AccentAzure, 1.5, 0.12)

	local innerCard = Instance.new("Frame")
	innerCard.Name = "InnerCardBorder"
	innerCard.BackgroundTransparency = 1
	innerCard.Position = UDim2.new(0, 4, 0, 4)
	innerCard.Size = UDim2.new(1, -8, 1, -8)
	innerCard.Parent = card
	addCorner(innerCard, 6)
	channelInnerStroke = addStroke(innerCard, PALETTE.AccentSilver, 1, 0.68)

	local topTrim = Instance.new("Frame")
	topTrim.Name = "TopSpellTrim"
	topTrim.AnchorPoint = Vector2.new(0.5, 0)
	topTrim.Position = UDim2.new(0.5, 0, 0, 0)
	topTrim.Size = UDim2.new(0.68, 0, 0, 2)
	topTrim.BackgroundColor3 = PALETTE.AccentGold
	topTrim.BorderSizePixel = 0
	topTrim.Parent = card
	channelTopTrim = topTrim

	local cTitle = Instance.new("TextLabel")
	cTitle.Name = "ChannelTitle"
	cTitle.BackgroundTransparency = 1
	cTitle.Position = UDim2.new(0, 14, 0, 9)
	cTitle.Size = UDim2.new(1, -104, 0, 18)
	cTitle.Font = Enum.Font.GothamBlack
	cTitle.TextSize = 12
	cTitle.TextXAlignment = Enum.TextXAlignment.Left
	cTitle.TextTruncate = Enum.TextTruncate.AtEnd
	cTitle.TextColor3 = PALETTE.AccentCream
	cTitle.Text = "EXTRACT BEACON  •  CHANNELING"
	cTitle.Parent = card
	channelTitleLabel = cTitle

	local cTimer = Instance.new("TextLabel")
	cTimer.Name = "ChannelTimer"
	cTimer.AnchorPoint = Vector2.new(1, 0)
	cTimer.Position = UDim2.new(1, -14, 0, 9)
	cTimer.Size = UDim2.new(0, 84, 0, 18)
	cTimer.BackgroundTransparency = 1
	cTimer.Font = Enum.Font.GothamBlack
	cTimer.TextSize = 12
	cTimer.TextXAlignment = Enum.TextXAlignment.Right
	cTimer.TextColor3 = PALETTE.AccentAzure
	cTimer.Text = "5.0s"
	cTimer.Parent = card
	channelTimerLabel = cTimer

	local track = Instance.new("Frame")
	track.Name = "CountdownTrack"
	track.Position = UDim2.new(0, 14, 0, 32)
	track.Size = UDim2.new(1, -28, 0, 12)
	track.BackgroundColor3 = PALETTE.SurfaceSecondary
	track.BorderSizePixel = 0
	track.ClipsDescendants = true
	track.Parent = card
	addCorner(track, 6)
	addStroke(track, PALETTE.BorderDim, 1, 0.4)
	channelTrackFrame = track

	local fill = Instance.new("Frame")
	fill.Name = "CountdownFill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.new(1, 1, 1)
	fill.BorderSizePixel = 0
	fill.Parent = track
	addCorner(fill, 6)
	channelFillFrame = fill

	local fillGrad = Instance.new("UIGradient")
	fillGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, PALETTE.AccentGold),
		ColorSequenceKeypoint.new(0.55, PALETTE.AccentCream),
		ColorSequenceKeypoint.new(1, PALETTE.AccentAzure),
	})
	fillGrad.Parent = fill
	channelFillGradient = fillGrad

	local detail = Instance.new("TextLabel")
	detail.Name = "ChannelDetail"
	detail.BackgroundTransparency = 1
	detail.Position = UDim2.new(0, 14, 0, 50)
	detail.Size = UDim2.new(1, -28, 0, 16)
	detail.Font = Enum.Font.GothamMedium
	detail.TextSize = 10
	detail.TextXAlignment = Enum.TextXAlignment.Left
	detail.TextTruncate = Enum.TextTruncate.AtEnd
	detail.TextColor3 = PALETTE.AccentWarning
	detail.Text = "Returning to The Citadel • Taking damage cancels (Creds lost)"
	detail.Parent = card
	channelDetailLabel = detail
end

function BeaconUIController:IsChanneling(): boolean
	return bannerMode == "Channeling"
end

function BeaconUIController:Init(controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	local invCandidate = controllers["InventoryUIController"]
	if type(invCandidate) == "table" then
		inventoryUI = invCandidate :: ModalTarget
	end
	local crateCandidate = controllers["LootCrateUIController"]
	if type(crateCandidate) == "table" then
		lootCrateUI = crateCandidate :: ModalTarget
	end

	local remotes = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	activateBeaconRemote = remotes:WaitForChild("ActivateBeacon") :: RemoteEvent
	beaconStateRemote = remotes:WaitForChild("BeaconState") :: RemoteEvent

	buildProceduralUI()
end

function BeaconUIController:Start()
	if isStarted then
		return
	end
	isStarted = true

	local stateRemote = beaconStateRemote
	if stateRemote ~= nil then
		stateRemote.OnClientEvent:Connect(handleBeaconStateEvent)
	end

	ProfileController:OnProfileUpdated(function(snapshot: ProfileSnapshot)
		currentCreds = snapshot.Creds
		currentHaulCount = #snapshot.Haul
		refreshHudButtonVisuals()
	end)

	if localPlayer ~= nil then
		localPlayer:GetAttributeChangedSignal("CurrentZone"):Connect(refreshHudButtonVisuals)
		localPlayer:GetAttributeChangedSignal("InSafeZone"):Connect(refreshHudButtonVisuals)
		localPlayer:GetAttributeChangedSignal("BeaconLastError"):Connect(handleServerBeaconError)
		localPlayer:GetAttributeChangedSignal("BeaconLastErrorAt"):Connect(handleServerBeaconError)
	end

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if gameProcessedEvent or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.B then
			local inv = inventoryUI
			if inv ~= nil and inv:IsOpen() then
				return
			end
			local crate = lootCrateUI
			if crate ~= nil and crate:IsOpen() then
				return
			end
			self:RequestActivateBeacon()
		end
	end)

	RunService.RenderStepped:Connect(stepChannelCountdown)
	refreshHudButtonVisuals()
end

return BeaconUIController
