--!strict
-- Procedural Clean HxH Adventure / Card Binder HUD for Zone Status, Zone Transition Banner, Mini-Boss Pity Counter,
-- and DropNotify Card/Loot Toasts colored with official docs/NAMING.md Rarity hex palettes & shimmer gradients.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetRegistry = require(Shared:WaitForChild("AssetRegistry"))
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local ItemCatalog = require(Shared:WaitForChild("ItemCatalog"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local ProfileController = require(script.Parent:WaitForChild("ProfileController"))

export type Rarity = ItemTypes.Rarity
export type ProfileSnapshot = ItemTypes.ProfileSnapshot

type ToastEntry = {
	Root: Frame,
	Scale: UIScale,
	Rarity: Rarity,
	Stroke: UIStroke,
	StripeGradient: UIGradient?,
	TitleGradient: UIGradient?,
	CreatedAt: number,
	Dismissing: boolean,
}

local VALID_RARITIES: { [string]: Rarity } = {
	SCRAP = "SCRAP",
	PROTO = "PROTO",
	CYBER = "CYBER",
	OVERCLOCK = "OVERCLOCK",
	OMEGA = "OMEGA",
	MYTHOS = "MYTHOS",
	ETERNAL = "ETERNAL",
	ANOMALY = "ANOMALY",
}

local RARE_SOUND_TIERS: { [Rarity]: boolean } = {
	OVERCLOCK = true,
	OMEGA = true,
	MYTHOS = true,
	ETERNAL = true,
	ANOMALY = true,
}

local PALETTE = {
	SurfacePrimary = Color3.fromHex("#252830"),
	SurfaceSecondary = Color3.fromHex("#2E323D"),
	SurfaceElevated = Color3.fromHex("#3A3F4D"),
	BorderDim = Color3.fromHex("#52586A"),
	BorderSubtle = Color3.fromHex("#7A8296"),
	TextPrimary = Color3.fromHex("#F6EFE2"),
	TextSecondary = Color3.fromHex("#C8C2B4"),
	TextMuted = Color3.fromHex("#918C80"),
	AccentGold = Color3.fromHex("#E5C158"),
	AccentCream = Color3.fromHex("#F5ECD7"),
	AccentSilver = Color3.fromHex("#CBD2E1"),
	AccentOmega = Color3.fromHex("#FFD700"),
	AccentWarning = Color3.fromHex("#E69F3B"),
	AccentHealthy = Color3.fromHex("#5EC269"),
	AccentDanger = Color3.fromHex("#D94B5A"),
}

local ZoneDropUIController = {}

local localPlayer = Players.LocalPlayer
local dropNotifyRemote: RemoteEvent? = nil

local screenGui: ScreenGui? = nil

-- Persistent Top-Left HUD widgets (Zone Pill + Mini-Boss Pity Counter)
local zoneAccentBar: Frame? = nil
local zoneStroke: UIStroke? = nil
local zoneNameLabel: TextLabel? = nil
local zoneRuleLabel: TextLabel? = nil

local pityPillFrame: Frame? = nil
local pityStroke: UIStroke? = nil
local pityLabel: TextLabel? = nil
local pityFillBar: Frame? = nil

-- Center-Top Zone Transition Banner
local bannerContainer: Frame? = nil
local bannerScale: UIScale? = nil
local bannerStroke: UIStroke? = nil
local bannerTopLine: Frame? = nil
local bannerBottomLine: Frame? = nil
local bannerOverlineLabel: TextLabel? = nil
local bannerTitleLabel: TextLabel? = nil
local bannerSubtitleLabel: TextLabel? = nil

-- Upper-Right DropNotify Toast Stack
local toastStackContainer: Frame? = nil
local activeToasts: { ToastEntry } = {}

local displayedZoneName: string? = nil
local currentPityCount: number = -1
local lastHandledHaulExtractAt: number = 0
local bannerToken = 0
local toastOrderCounter = 0
local isInitialized = false
local isStarted = false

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

local function playRegistrySound(soundId: string, volume: number)
	if type(soundId) ~= "string" or soundId == "" or soundId == AssetRegistry.Placeholder then
		return
	end

	local sound = Instance.new("Sound")
	sound.SoundId = soundId
	sound.Volume = volume
	sound.Parent = SoundService
	sound.Ended:Connect(function()
		sound:Destroy()
	end)
	sound:Play()
end

local function getZoneConfigEntry(zoneName: string): {
	HexColor: string,
	BannerSubtitle: string,
	HudStatusTag: string,
	IsSafeZone: boolean,
	PvPEnabled: boolean,
}
	local defs = Config.Zones.Definitions :: { [string]: any }
	local entry = defs[zoneName] or defs[Config.Zones.DefaultZone]
	return {
		HexColor = entry.HexColor,
		BannerSubtitle = entry.BannerSubtitle,
		HudStatusTag = entry.HudStatusTag,
		IsSafeZone = entry.IsSafeZone == true,
		PvPEnabled = entry.PvPEnabled == true,
	}
end

local function triggerZoneBanner(zoneName: string, extractedHaulCount: number?)
	local container = bannerContainer
	local scale = bannerScale
	local stroke = bannerStroke
	local topLine = bannerTopLine
	local bottomLine = bannerBottomLine
	local overline = bannerOverlineLabel
	local title = bannerTitleLabel
	local subtitle = bannerSubtitleLabel

	if
		container == nil
		or scale == nil
		or stroke == nil
		or topLine == nil
		or bottomLine == nil
		or overline == nil
		or title == nil
		or subtitle == nil
	then
		return
	end

	local zoneInfo = getZoneConfigEntry(zoneName)
	local accentColor = Color3.fromHex(zoneInfo.HexColor)

	bannerToken += 1
	local myToken = bannerToken

	if extractedHaulCount ~= nil and extractedHaulCount > 0 then
		overline.Text = "RETURNED TO THE CITADEL"
		overline.TextColor3 = PALETTE.AccentGold
		subtitle.Text = `+{extractedHaulCount} Haul Item(s) Moved to Citadel Inventory`
		subtitle.TextColor3 = PALETTE.AccentCream
	else
		overline.Text = if zoneInfo.PvPEnabled
			then "DANGER • CONTESTED HUNTING GROUNDS"
			elseif zoneInfo.IsSafeZone then "HUNTER TOWN SANCTUARY"
			else "EXPLORING FRONTIER WILDS"
		overline.TextColor3 = PALETTE.AccentSilver
		subtitle.Text = zoneInfo.BannerSubtitle
		subtitle.TextColor3 = if zoneInfo.PvPEnabled then PALETTE.AccentWarning else PALETTE.TextSecondary
	end

	title.Text = string.upper(zoneName)
	title.TextColor3 = accentColor
	stroke.Color = accentColor
	topLine.BackgroundColor3 = accentColor
	bottomLine.BackgroundColor3 = accentColor

	container.Visible = true
	container.BackgroundTransparency = 0.45
	scale.Scale = 0.94
	overline.TextTransparency = 0.4
	title.TextTransparency = 0.35
	subtitle.TextTransparency = 0.4
	stroke.Transparency = 0.55

	playRegistrySound(AssetRegistry.Sounds.ZoneEnter, 0.45)

	local openInfo = TweenInfo.new(Config.UI.ZoneBannerTweenSeconds, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	TweenService:Create(container, openInfo, { BackgroundTransparency = 0.08 }):Play()
	TweenService:Create(scale, openInfo, { Scale = 1.0 }):Play()
	TweenService:Create(overline, openInfo, { TextTransparency = 0 }):Play()
	TweenService:Create(title, openInfo, { TextTransparency = 0 }):Play()
	TweenService:Create(subtitle, openInfo, { TextTransparency = 0 }):Play()
	TweenService:Create(stroke, openInfo, { Transparency = 0.18 }):Play()

	task.delay(Config.UI.ZoneBannerHoldSeconds, function()
		if bannerToken ~= myToken or container.Parent == nil then
			return
		end

		local closeInfo = TweenInfo.new(Config.UI.ZoneBannerTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local fadeTween = TweenService:Create(container, closeInfo, { BackgroundTransparency = 1 })
		TweenService:Create(scale, closeInfo, { Scale = 0.96 }):Play()
		TweenService:Create(overline, closeInfo, { TextTransparency = 1 }):Play()
		TweenService:Create(title, closeInfo, { TextTransparency = 1 }):Play()
		TweenService:Create(subtitle, closeInfo, { TextTransparency = 1 }):Play()
		TweenService:Create(stroke, closeInfo, { Transparency = 1 }):Play()
		TweenService:Create(topLine, closeInfo, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(bottomLine, closeInfo, { BackgroundTransparency = 1 }):Play()
		fadeTween:Play()

		fadeTween.Completed:Connect(function()
			if bannerToken == myToken then
				container.Visible = false
				topLine.BackgroundTransparency = 0.15
				bottomLine.BackgroundTransparency = 0.15
			end
		end)
	end)
end

local function refreshZoneHud(showBannerIfChanged: boolean)
	if localPlayer == nil then
		return
	end

	local zoneAttr = localPlayer:GetAttribute("CurrentZone")
	local zoneName = if type(zoneAttr) == "string" and zoneAttr ~= "" then zoneAttr else Config.Zones.DefaultZone
	local zoneInfo = getZoneConfigEntry(zoneName)
	local accentColor = Color3.fromHex(zoneInfo.HexColor)

	if zoneAccentBar ~= nil then
		zoneAccentBar.BackgroundColor3 = accentColor
	end
	if zoneStroke ~= nil then
		zoneStroke.Color = if zoneInfo.PvPEnabled then accentColor else PALETTE.BorderSubtle
	end
	if zoneNameLabel ~= nil then
		zoneNameLabel.Text = string.upper(zoneName)
		zoneNameLabel.TextColor3 = accentColor
	end
	if zoneRuleLabel ~= nil then
		zoneRuleLabel.Text = zoneInfo.HudStatusTag
		zoneRuleLabel.TextColor3 = if zoneInfo.PvPEnabled then PALETTE.AccentWarning else PALETTE.TextSecondary
	end

	if displayedZoneName ~= zoneName then
		local hadPrevious = displayedZoneName ~= nil
		displayedZoneName = zoneName
		if showBannerIfChanged or hadPrevious then
			triggerZoneBanner(zoneName, nil)
		end
	end
end

local function refreshHaulExtractionNotice()
	if localPlayer == nil then
		return
	end

	local extractedAt = localPlayer:GetAttribute("LastHaulExtractedAt")
	local extractedCount = localPlayer:GetAttribute("LastHaulExtractedCount")
	if
		type(extractedAt) == "number"
		and extractedAt > lastHandledHaulExtractAt
		and type(extractedCount) == "number"
		and extractedCount > 0
	then
		lastHandledHaulExtractAt = extractedAt
		local zoneName = if type(localPlayer:GetAttribute("CurrentZone")) == "string"
			then (localPlayer:GetAttribute("CurrentZone") :: string)
			else Enums.Zone.Citadel
		triggerZoneBanner(zoneName, math.floor(extractedCount))
	end
end

local function updatePityCounterDisplay(newCount: number)
	local threshold = math.max(1, Config.Drops.MiniBossPityThreshold)
	local clampedCount = math.clamp(math.floor(newCount), 0, threshold)
	local increased = currentPityCount >= 0 and clampedCount > currentPityCount
	local resetAfterTrigger = currentPityCount > 0 and clampedCount == 0

	currentPityCount = clampedCount

	if pityLabel ~= nil then
		pityLabel.Text = `Boss Bounty Pity: {clampedCount}/{threshold} • Guaranteed OMEGA+`
	end

	if pityFillBar ~= nil then
		local ratio = math.clamp(clampedCount / threshold, 0, 1)
		TweenService:Create(
			pityFillBar,
			TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = UDim2.fromScale(ratio, 1) }
		):Play()
	end

	if (increased or resetAfterTrigger) and pityStroke ~= nil and pityPillFrame ~= nil then
		pityStroke.Color = PALETTE.AccentOmega
		pityStroke.Transparency = 0.05
		TweenService:Create(
			pityStroke,
			TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Color = PALETTE.BorderSubtle, Transparency = 0.25 }
		):Play()
	end
end

local function dismissToast(entry: ToastEntry)
	if entry.Dismissing then
		return
	end
	entry.Dismissing = true

	local idx = table.find(activeToasts, entry)
	if idx ~= nil then
		table.remove(activeToasts, idx)
	end

	if entry.Root.Parent == nil then
		return
	end

	local closeInfo = TweenInfo.new(Config.UI.DropToastTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local tween = TweenService:Create(entry.Root, closeInfo, { BackgroundTransparency = 1 })
	TweenService:Create(entry.Scale, closeInfo, { Scale = 0.92 }):Play()
	TweenService:Create(entry.Stroke, closeInfo, { Transparency = 1 }):Play()
	for _, desc in entry.Root:GetDescendants() do
		if desc:IsA("TextLabel") then
			TweenService:Create(desc, closeInfo, { TextTransparency = 1 }):Play()
		elseif desc:IsA("Frame") then
			TweenService:Create(desc, closeInfo, { BackgroundTransparency = 1 }):Play()
		end
	end
	tween:Play()
	tween.Completed:Connect(function()
		if entry.Root.Parent ~= nil then
			entry.Root:Destroy()
		end
	end)
end

local function spawnDropToast(itemId: string, rarity: Rarity)
	local stack = toastStackContainer
	if stack == nil then
		return
	end

	while #activeToasts >= Config.UI.MaxVisibleDropToasts do
		dismissToast(activeToasts[1])
	end

	local rarityVisual = ItemCatalog.GetRarityVisual(rarity)
	local catalogEntry = ItemCatalog.GetEntry(itemId)
	local displayName = ItemCatalog.GetDisplayName(itemId)
	local elementName = if catalogEntry ~= nil then catalogEntry.Element else "PYRO"
	local pillarLabel = if catalogEntry ~= nil
		then (if catalogEntry.Pillar == "Rig" and catalogEntry.Slot ~= nil
			then `Hunter Rig ({catalogEntry.Slot})`
			elseif catalogEntry.Pillar == "CT" then "Skill Card"
			else "Relic Shard")
		else "Hunter Item"
	local isSkillCard = catalogEntry ~= nil and catalogEntry.Pillar == "CT"

	local currentZone = if localPlayer ~= nil and type(localPlayer:GetAttribute("CurrentZone")) == "string"
		then (localPlayer:GetAttribute("CurrentZone") :: string)
		else Config.Zones.DefaultZone
	local goesToHaul = currentZone == Enums.Zone.Contested or currentZone == Enums.Zone.Deadzone

	toastOrderCounter += 1

	local card = Instance.new("Frame")
	card.Name = `DropToast_{toastOrderCounter}`
	card.LayoutOrder = toastOrderCounter
	card.Size = UDim2.new(0, 278, 0, 68)
	card.BackgroundColor3 = PALETTE.SurfacePrimary
	card.BackgroundTransparency = 0.35
	card.BorderSizePixel = 0
	card.Parent = stack
	addCorner(card, 7)

	local scale = Instance.new("UIScale")
	scale.Scale = 0.92
	scale.Parent = card

	local stroke = addStroke(card, rarityVisual.Color, 1.4, 0.16)

	local innerFrame = Instance.new("Frame")
	innerFrame.Name = "BinderCardTrim"
	innerFrame.BackgroundTransparency = 1
	innerFrame.Position = UDim2.new(0, 4, 0, 4)
	innerFrame.Size = UDim2.new(1, -8, 1, -8)
	innerFrame.Parent = card
	addCorner(innerFrame, 5)
	addStroke(innerFrame, PALETTE.AccentSilver, 1, 0.72)

	-- Left rarity ribbon (supports NAMING.md solid hex, ETERNAL gradient, & ANOMALY black-white glitch).
	local stripe = Instance.new("Frame")
	stripe.Name = "RarityStripe"
	stripe.Size = UDim2.new(0, 5, 1, -14)
	stripe.Position = UDim2.new(0, 7, 0, 7)
	stripe.BackgroundColor3 = if rarityVisual.Gradient ~= nil then Color3.new(1, 1, 1) else rarityVisual.Color
	stripe.BorderSizePixel = 0
	stripe.Parent = card
	addCorner(stripe, 2)

	local stripeGradient: UIGradient? = nil
	if rarityVisual.Gradient ~= nil then
		local grad = Instance.new("UIGradient")
		grad.Color = rarityVisual.Gradient
		grad.Rotation = 90
		grad.Parent = stripe
		stripeGradient = grad
	end

	local rarityTag = Instance.new("TextLabel")
	rarityTag.Name = "RarityBadge"
	rarityTag.BackgroundTransparency = 1
	rarityTag.Position = UDim2.new(0, 19, 0, 7)
	rarityTag.Size = UDim2.new(0, 146, 0, 15)
	rarityTag.Font = Enum.Font.GothamBold
	rarityTag.TextSize = 10
	rarityTag.TextXAlignment = Enum.TextXAlignment.Left
	rarityTag.TextColor3 = rarityVisual.Color
	rarityTag.Text = if isSkillCard then `SKILL CARD • [{rarity}]` else `LOOT • [{rarity}]`
	rarityTag.Parent = card

	local destBadge = Instance.new("TextLabel")
	destBadge.Name = "DestinationBadge"
	destBadge.AnchorPoint = Vector2.new(1, 0)
	destBadge.Position = UDim2.new(1, -11, 0, 7)
	destBadge.Size = UDim2.new(0, 102, 0, 15)
	destBadge.BackgroundTransparency = 1
	destBadge.Font = Enum.Font.GothamSemibold
	destBadge.TextSize = 10
	destBadge.TextXAlignment = Enum.TextXAlignment.Right
	destBadge.TextColor3 = if goesToHaul then PALETTE.AccentWarning else PALETTE.AccentHealthy
	destBadge.Text = if goesToHaul then "TO HAUL" else "TO INVENTORY"
	destBadge.Parent = card

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "ItemTitle"
	titleLabel.BackgroundTransparency = 1
	titleLabel.Position = UDim2.new(0, 19, 0, 24)
	titleLabel.Size = UDim2.new(1, -30, 0, 20)
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextSize = 14
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.TextColor3 = if rarityVisual.Gradient ~= nil then Color3.new(1, 1, 1) else rarityVisual.Color
	titleLabel.Text = displayName
	titleLabel.Parent = card

	local titleGradient: UIGradient? = nil
	if rarityVisual.Gradient ~= nil then
		local grad = Instance.new("UIGradient")
		grad.Color = rarityVisual.Gradient
		grad.Rotation = 12
		grad.Parent = titleLabel
		titleGradient = grad
	end

	local metaLabel = Instance.new("TextLabel")
	metaLabel.Name = "MetaLine"
	metaLabel.BackgroundTransparency = 1
	metaLabel.Position = UDim2.new(0, 19, 0, 45)
	metaLabel.Size = UDim2.new(1, -30, 0, 15)
	metaLabel.Font = Enum.Font.GothamMedium
	metaLabel.TextSize = 11
	metaLabel.TextXAlignment = Enum.TextXAlignment.Left
	metaLabel.TextColor3 = PALETTE.TextSecondary
	metaLabel.Text = `{pillarLabel}  •  {elementName}`
	metaLabel.Parent = card

	local entry: ToastEntry = {
		Root = card,
		Scale = scale,
		Rarity = rarity,
		Stroke = stroke,
		StripeGradient = stripeGradient,
		TitleGradient = titleGradient,
		CreatedAt = os.clock(),
		Dismissing = false,
	}
	table.insert(activeToasts, entry)

	local soundKey = if RARE_SOUND_TIERS[rarity]
		then AssetRegistry.Sounds.DropRare
		else AssetRegistry.Sounds.DropCommon
	playRegistrySound(soundKey, if RARE_SOUND_TIERS[rarity] then 0.65 else 0.45)

	local openInfo = TweenInfo.new(Config.UI.DropToastTweenSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(card, openInfo, { BackgroundTransparency = 0.06 }):Play()
	TweenService:Create(scale, openInfo, { Scale = 1.0 }):Play()

	task.delay(Config.UI.DropToastHoldSeconds, function()
		dismissToast(entry)
	end)
end

local function handleDropNotifyEvent(inItemId: any, inRarity: any)
	if typeof(inItemId) ~= "string" or inItemId == "" or string.len(inItemId) > Config.Inventory.MaxUuidLength then
		return
	end
	if typeof(inRarity) ~= "string" then
		return
	end

	local validRarity = VALID_RARITIES[inRarity]
	if validRarity == nil then
		return
	end

	spawnDropToast(inItemId, validRarity)
end

local function buildProceduralUI()
	if localPlayer == nil then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("AetherZoneDropGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "AetherZoneDropGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 14
	gui.Parent = playerGui
	screenGui = gui

	-- 1. Top-Left Persistent Zone Status + Mini-Boss Pity HUD Cluster
	local topLeftCluster = Instance.new("Frame")
	topLeftCluster.Name = "ZoneAndPityCluster"
	topLeftCluster.Position = UDim2.new(0, 14, 0, 12)
	topLeftCluster.Size = UDim2.new(0, 248, 0, 84)
	topLeftCluster.BackgroundTransparency = 1
	topLeftCluster.Parent = gui

	local zonePill = Instance.new("Frame")
	zonePill.Name = "ZoneStatusPill"
	zonePill.Size = UDim2.new(1, 0, 0, 38)
	zonePill.BackgroundColor3 = PALETTE.SurfacePrimary
	zonePill.BackgroundTransparency = 0.1
	zonePill.BorderSizePixel = 0
	zonePill.Parent = topLeftCluster
	addCorner(zonePill, 8)
	zoneStroke = addStroke(zonePill, PALETTE.BorderSubtle, 1, 0.25)

	local zBar = Instance.new("Frame")
	zBar.Name = "ZoneAccentBar"
	zBar.Size = UDim2.new(0, 4, 1, -12)
	zBar.Position = UDim2.new(0, 6, 0, 6)
	zBar.BackgroundColor3 = PALETTE.AccentCream
	zBar.BorderSizePixel = 0
	zBar.Parent = zonePill
	addCorner(zBar, 2)
	zoneAccentBar = zBar

	local zName = Instance.new("TextLabel")
	zName.Name = "ZoneNameLabel"
	zName.BackgroundTransparency = 1
	zName.Position = UDim2.new(0, 16, 0, 4)
	zName.Size = UDim2.new(1, -24, 0, 16)
	zName.Font = Enum.Font.GothamBold
	zName.TextSize = 12
	zName.TextXAlignment = Enum.TextXAlignment.Left
	zName.TextColor3 = PALETTE.AccentCream
	zName.Text = "THE CITADEL"
	zName.Parent = zonePill
	zoneNameLabel = zName

	local zRule = Instance.new("TextLabel")
	zRule.Name = "ZoneRuleLabel"
	zRule.BackgroundTransparency = 1
	zRule.Position = UDim2.new(0, 16, 0, 20)
	zRule.Size = UDim2.new(1, -24, 0, 14)
	zRule.Font = Enum.Font.GothamSemibold
	zRule.TextSize = 10
	zRule.TextXAlignment = Enum.TextXAlignment.Left
	zRule.TextColor3 = PALETTE.TextSecondary
	zRule.Text = "SAFE TOWN • NO PVP"
	zRule.Parent = zonePill
	zoneRuleLabel = zRule

	-- Mini-Boss Pity Counter Pill (right underneath Zone Status Pill)
	local pityPill = Instance.new("Frame")
	pityPill.Name = "MiniBossPityPill"
	pityPill.Position = UDim2.new(0, 0, 0, 44)
	pityPill.Size = UDim2.new(1, 0, 0, 36)
	pityPill.BackgroundColor3 = PALETTE.SurfacePrimary
	pityPill.BackgroundTransparency = 0.08
	pityPill.BorderSizePixel = 0
	pityPill.Parent = topLeftCluster
	addCorner(pityPill, 8)
	pityStroke = addStroke(pityPill, PALETTE.AccentGold, 1, 0.4)
	pityPillFrame = pityPill

	local pText = Instance.new("TextLabel")
	pText.Name = "PityText"
	pText.BackgroundTransparency = 1
	pText.Position = UDim2.new(0, 10, 0, 5)
	pText.Size = UDim2.new(1, -20, 0, 16)
	pText.Font = Enum.Font.GothamSemibold
	pText.TextSize = 10
	pText.TextXAlignment = Enum.TextXAlignment.Left
	pText.TextTruncate = Enum.TextTruncate.AtEnd
	pText.TextColor3 = PALETTE.AccentGold
	pText.Text = `Boss Bounty Pity: 0/{Config.Drops.MiniBossPityThreshold} • Guaranteed OMEGA+`
	pText.Parent = pityPill
	pityLabel = pText

	local pTrack = Instance.new("Frame")
	pTrack.Name = "PityProgressTrack"
	pTrack.Position = UDim2.new(0, 10, 1, -9)
	pTrack.Size = UDim2.new(1, -20, 0, 4)
	pTrack.BackgroundColor3 = PALETTE.BorderDim
	pTrack.BorderSizePixel = 0
	pTrack.Parent = pityPill
	addCorner(pTrack, 2)

	local pFill = Instance.new("Frame")
	pFill.Name = "PityProgressFill"
	pFill.Size = UDim2.fromScale(0, 1)
	pFill.BackgroundColor3 = PALETTE.AccentGold
	pFill.BorderSizePixel = 0
	pFill.Parent = pTrack
	addCorner(pFill, 2)
	pityFillBar = pFill

	-- 2. Center-Top Zone Transition Banner (non-interactive HxH region plate)
	local banner = Instance.new("Frame")
	banner.Name = "ZoneTransitionBanner"
	banner.Visible = false
	banner.Active = false
	banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Position = UDim2.new(0.5, 0, 0, 52)
	banner.Size = UDim2.new(0, 368, 0, 66)
	banner.BackgroundColor3 = PALETTE.SurfacePrimary
	banner.BackgroundTransparency = 0.06
	banner.BorderSizePixel = 0
	banner.Parent = gui
	addCorner(banner, 8)
	bannerContainer = banner

	local bScale = Instance.new("UIScale")
	bScale.Scale = 1.0
	bScale.Parent = banner
	bannerScale = bScale

	bannerStroke = addStroke(banner, PALETTE.AccentGold, 1.3, 0.2)

	local topTrim = Instance.new("Frame")
	topTrim.Name = "TopTrim"
	topTrim.AnchorPoint = Vector2.new(0.5, 0)
	topTrim.Position = UDim2.new(0.5, 0, 0, 0)
	topTrim.Size = UDim2.new(0.72, 0, 0, 2)
	topTrim.BackgroundColor3 = PALETTE.AccentGold
	topTrim.BackgroundTransparency = 0.15
	topTrim.BorderSizePixel = 0
	topTrim.Parent = banner
	bannerTopLine = topTrim

	local bottomTrim = Instance.new("Frame")
	bottomTrim.Name = "BottomTrim"
	bottomTrim.AnchorPoint = Vector2.new(0.5, 1)
	bottomTrim.Position = UDim2.new(0.5, 0, 1, 0)
	bottomTrim.Size = UDim2.new(0.48, 0, 0, 2)
	bottomTrim.BackgroundColor3 = PALETTE.AccentGold
	bottomTrim.BackgroundTransparency = 0.15
	bottomTrim.BorderSizePixel = 0
	bottomTrim.Parent = banner
	bannerBottomLine = bottomTrim

	local bOverline = Instance.new("TextLabel")
	bOverline.Name = "Overline"
	bOverline.BackgroundTransparency = 1
	bOverline.Position = UDim2.new(0, 12, 0, 6)
	bOverline.Size = UDim2.new(1, -24, 0, 13)
	bOverline.Font = Enum.Font.GothamBold
	bOverline.TextSize = 10
	bOverline.TextColor3 = PALETTE.AccentSilver
	bOverline.Text = "HUNTER TOWN SANCTUARY"
	bOverline.Parent = banner
	bannerOverlineLabel = bOverline

	local bTitle = Instance.new("TextLabel")
	bTitle.Name = "ZoneTitle"
	bTitle.BackgroundTransparency = 1
	bTitle.Position = UDim2.new(0, 12, 0, 20)
	bTitle.Size = UDim2.new(1, -24, 0, 24)
	bTitle.Font = Enum.Font.GothamBlack
	bTitle.TextSize = 19
	bTitle.TextColor3 = PALETTE.AccentCream
	bTitle.Text = "THE CITADEL"
	bTitle.Parent = banner
	bannerTitleLabel = bTitle

	local bSub = Instance.new("TextLabel")
	bSub.Name = "ZoneSubtitle"
	bSub.BackgroundTransparency = 1
	bSub.Position = UDim2.new(0, 12, 0, 45)
	bSub.Size = UDim2.new(1, -24, 0, 14)
	bSub.Font = Enum.Font.GothamMedium
	bSub.TextSize = 11
	bSub.TextColor3 = PALETTE.TextSecondary
	bSub.Text = "Hunter Town Sanctuary • Safe Zone (No PvP)"
	bSub.Parent = banner
	bannerSubtitleLabel = bSub

	-- 3. Upper-Right Drop Notification Toast Stack (below Creds & Inventory HUD buttons)
	local toastStack = Instance.new("Frame")
	toastStack.Name = "DropToastStack"
	toastStack.Active = false
	toastStack.AnchorPoint = Vector2.new(1, 0)
	toastStack.Position = UDim2.new(1, -14, 0, 58)
	toastStack.Size = UDim2.new(0, 274, 0, 300)
	toastStack.BackgroundTransparency = 1
	toastStack.Parent = gui
	toastStackContainer = toastStack

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	listLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 8)
	listLayout.Parent = toastStack
end

function ZoneDropUIController:Init(_controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	local remotes = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	dropNotifyRemote = remotes:WaitForChild("DropNotify") :: RemoteEvent
	buildProceduralUI()
end

function ZoneDropUIController:Start()
	if isStarted then
		return
	end
	isStarted = true

	local remote = dropNotifyRemote
	if remote ~= nil then
		remote.OnClientEvent:Connect(handleDropNotifyEvent)
	end

	if localPlayer ~= nil then
		localPlayer:GetAttributeChangedSignal("CurrentZone"):Connect(function()
			refreshZoneHud(true)
		end)

		localPlayer:GetAttributeChangedSignal("LastHaulExtractedAt"):Connect(function()
			refreshHaulExtractionNotice()
		end)

		localPlayer:GetAttributeChangedSignal("MiniBossPity"):Connect(function()
			local attrVal = localPlayer:GetAttribute("MiniBossPity")
			if type(attrVal) == "number" then
				updatePityCounterDisplay(attrVal)
			end
		end)

		refreshZoneHud(true)
		local initialPity = localPlayer:GetAttribute("MiniBossPity")
		updatePityCounterDisplay(if type(initialPity) == "number" then initialPity else 0)
	end

	ProfileController:OnProfileUpdated(function(snapshot: ProfileSnapshot)
		local pityMap = snapshot.PityCounters
		if pityMap ~= nil then
			local bossPity = pityMap[Config.Drops.MiniBossPityKey] or 0
			updatePityCounterDisplay(bossPity)
		end
	end)

	-- Animate ETERNAL hologram shimmer & ANOMALY black-white glitch flicker on active drop toasts.
	RunService.RenderStepped:Connect(function(dt: number)
		if #activeToasts == 0 then
			return
		end

		local now = os.clock()
		for _, toast in activeToasts do
			if not toast.Dismissing and toast.Root.Parent ~= nil then
				if toast.Rarity == "ETERNAL" then
					if toast.StripeGradient ~= nil then
						toast.StripeGradient.Rotation = (toast.StripeGradient.Rotation + dt * 95) % 360
					end
					if toast.TitleGradient ~= nil then
						toast.TitleGradient.Rotation = (toast.TitleGradient.Rotation + dt * 65) % 360
					end
				elseif toast.Rarity == "ANOMALY" then
					local glitchPulse = math.sin(now * 28) > 0.25
					toast.Stroke.Color = if glitchPulse
						then Color3.fromHex("#FFFFFF")
						else Color3.fromHex("#2B2B33")
					if toast.TitleGradient ~= nil then
						toast.TitleGradient.Offset = Vector2.new(math.sin(now * 22) * 0.18, 0)
					end
				end
			end
		end
	end)
end

return ZoneDropUIController
