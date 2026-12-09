--!strict
-- Procedural Clean HxH Adventure / Card Binder Workshop UI for Citadel `NPCTechnician` (Hunter Craftsman & Appraiser):
--   * Opens when the local Hunter triggers the `NPCTechnician` ProximityPrompt in The Citadel.
--   * Lists Citadel Inventory items (Rig, Skill Card CT, Relic Shard) with live `Integrity` progress bars & `CORRUPTED` highlights.
--   * `RepairItem(itemUuid)`: calculates exact `Creds` repair cost from `Config.Repair` and restores `Integrity` to 100%.
--   * `SellScrap(itemUuid?)`: supports selling individual `SCRAP` items or bulk **SELL ALL SCRAP** into `Creds` (respects `Locked`, `MissionBound`, and equipped items).
--   * Auto-closes when walking away from `NPCTechnician`, opening another window, or losing character health.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetRegistry = require(Shared:WaitForChild("AssetRegistry"))
local Config = require(Shared:WaitForChild("Config"))
local ItemCatalog = require(Shared:WaitForChild("ItemCatalog"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local ProfileController = require(script.Parent:WaitForChild("ProfileController"))

export type Pillar = ItemTypes.Pillar
export type Rarity = ItemTypes.Rarity
export type ItemInstance = ItemTypes.ItemInstance
export type ProfileSnapshot = ItemTypes.ProfileSnapshot

type FilterTab = "ALL" | "DAMAGED" | "SCRAP"

type ClosableUI = {
	IsOpen: (self: any) -> boolean,
	Close: (self: any) -> (),
}

type AnimatedGradientPair = {
	Rarity: Rarity,
	StripeGradient: UIGradient,
	TitleGradient: UIGradient,
}

local PALETTE = {
	Backdrop = Color3.fromHex("#161412"),
	WorkshopWood = Color3.fromHex("#2C241D"),
	WorkshopEmerald = Color3.fromHex("#20382C"),
	SurfacePrimary = Color3.fromHex("#252830"),
	SurfaceHeader = Color3.fromHex("#2D2721"),
	SurfaceSecondary = Color3.fromHex("#2E323D"),
	SurfaceCard = Color3.fromHex("#363B48"),
	SurfaceCardDamaged = Color3.fromHex("#3E3237"),
	SurfaceTabActive = Color3.fromHex("#474031"),
	SurfaceButtonRepair = Color3.fromHex("#253D31"),
	SurfaceButtonRepairHover = Color3.fromHex("#2F4F3F"),
	SurfaceButtonSell = Color3.fromHex("#423622"),
	SurfaceButtonSellHover = Color3.fromHex("#56462B"),
	SurfaceButtonDisabled = Color3.fromHex("#292C35"),
	BorderDim = Color3.fromHex("#52586A"),
	BorderSubtle = Color3.fromHex("#7A8296"),
	TextPrimary = Color3.fromHex("#F6EFE2"),
	TextSecondary = Color3.fromHex("#C8C2B4"),
	TextMuted = Color3.fromHex("#8E8A80"),
	AccentGold = Color3.fromHex("#E5C158"),
	AccentCream = Color3.fromHex("#F5ECD7"),
	AccentSilver = Color3.fromHex("#CBD2E1"),
	AccentEmerald = Color3.fromHex("#5EC269"),
	AccentWarning = Color3.fromHex("#E69F3B"),
	AccentDanger = Color3.fromHex("#D94B5A"),
}

local CraftsmanUIController = {}

local localPlayer = Players.LocalPlayer
local repairItemRemote: RemoteEvent? = nil
local sellScrapRemote: RemoteEvent? = nil

local peerWindows: { ClosableUI } = {}

local screenGui: ScreenGui? = nil
local backdropFrame: Frame? = nil
local mainWindow: Frame? = nil
local windowScale: UIScale? = nil

local npcTitleLabel: TextLabel? = nil
local credsBadgeLabel: TextLabel? = nil
local summaryStatsLabel: TextLabel? = nil

local tabAllButton: TextButton? = nil
local tabAllStroke: UIStroke? = nil
local tabDamagedButton: TextButton? = nil
local tabDamagedStroke: UIStroke? = nil
local tabScrapButton: TextButton? = nil
local tabScrapStroke: UIStroke? = nil

local sellAllScrapButton: TextButton? = nil
local sellAllScrapStroke: UIStroke? = nil

local gearScrollFrame: ScrollingFrame? = nil
local emptyWorkshopLabel: TextLabel? = nil
local footerStatusLabel: TextLabel? = nil

local currentSnapshot: ProfileSnapshot? = nil
local activeNpcModel: Model? = nil
local activeNpcConnections: { RBXScriptConnection } = {}
local activeFilter: FilterTab = "ALL"

local lastRepairSentAt = 0
local lastSellSentAt = 0

local animatedGradients: { AnimatedGradientPair } = {}
local isOpen = false
local openAnimToken = 0
local isInitialized = false
local isStarted = false

local function formatIntegerWithCommas(amount: number): string
	local formatted = tostring(math.floor(amount))
	while true do
		local nextFormatted, count = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
		formatted = nextFormatted
		if count == 0 then
			break
		end
	end
	return formatted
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

local function clearNpcConnections()
	for _, conn in activeNpcConnections do
		conn:Disconnect()
	end
	table.clear(activeNpcConnections)
end

local function getAliveLocalRoot(): BasePart?
	if localPlayer == nil then
		return nil
	end
	local character = localPlayer.Character
	if character == nil then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function getNpcAnchorPosition(npcModel: Model): Vector3?
	local hrp = npcModel:FindFirstChild("HumanoidRootPart")
	if hrp ~= nil and hrp:IsA("BasePart") then
		return hrp.Position
	end
	if npcModel.PrimaryPart ~= nil then
		return npcModel.PrimaryPart.Position
	end
	local interact = npcModel:FindFirstChild("InteractPart", true)
	if interact ~= nil and interact:IsA("BasePart") then
		return interact.Position
	end
	return npcModel:GetPivot().Position
end

local function resolveTechnicianFromPrompt(prompt: ProximityPrompt): Model?
	local npcName = Config.Repair.NpcName
	local current: Instance? = prompt.Parent
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") then
			if current.Name == npcName or current:GetAttribute("NpcRole") == "Technician" then
				return current
			end
		end
		current = current.Parent
	end
	return nil
end

local function calculateRepairCost(item: ItemInstance): number
	local maxIntegrity = Config.ItemDefaults.MaxIntegrity
	local missing = math.clamp(maxIntegrity - item.Integrity, 0, maxIntegrity)
	if missing <= 0 then
		return 0
	end

	local missingRatio = missing / maxIntegrity
	local rarityMult = (Config.Repair.RarityCostMultiplier :: { [string]: number })[item.Rarity] or 1.0
	local rawCost = Config.Repair.BaseRepairCost * missingRatio * rarityMult
	return math.max(1, math.ceil(rawCost))
end

local function getEquippedStatusTag(snapshot: ProfileSnapshot, uuid: string): (boolean, string?)
	for slotName, rigUuid in snapshot.Loadout.Rig do
		if rigUuid == uuid then
			return true, `EQUIPPED ({string.upper(slotName)})`
		end
	end
	for slotKey, ctUuid in snapshot.Loadout.CT do
		if ctUuid == uuid then
			return true, `BOUND (SLOT {slotKey})`
		end
	end
	if snapshot.Loadout.Shard == uuid then
		return true, "ACTIVE SHARD"
	end
	return false, nil
end

local function canSellScrapItem(snapshot: ProfileSnapshot, item: ItemInstance): (boolean, string?)
	if item.Rarity ~= "SCRAP" then
		return false, "NotSCRAP"
	end
	if item.Locked then
		return false, "LOCKED"
	end
	if item.MissionBound then
		return false, "MISSION_BOUND"
	end
	local isEquipped = getEquippedStatusTag(snapshot, item.Uuid)
	if isEquipped then
		return false, "EQUIPPED"
	end
	return true, nil
end

local function countEligibleScrap(snapshot: ProfileSnapshot): number
	local count = 0
	for _, uuid in snapshot.Inventory do
		local item = snapshot.Items[uuid]
		if item ~= nil then
			local ok = canSellScrapItem(snapshot, item)
			if ok then
				count += 1
			end
		end
	end
	return count
end

local function applyRarityGradientOrClear(target: GuiObject, rarity: Rarity, rotation: number): UIGradient?
	local existing = target:FindFirstChildOfClass("UIGradient")
	local visual = ItemCatalog.GetRarityVisual(rarity)
	if visual.Gradient ~= nil then
		local grad = if existing ~= nil then existing else Instance.new("UIGradient")
		grad.Color = visual.Gradient
		grad.Rotation = rotation
		grad.Parent = target
		return grad
	elseif existing ~= nil then
		existing:Destroy()
	end
	return nil
end

local function setFooterMessage(message: string, color: Color3)
	if footerStatusLabel ~= nil then
		footerStatusLabel.Text = message
		footerStatusLabel.TextColor3 = color
	end
end

local renderWorkshopUI: () -> ()

function CraftsmanUIController:SetFilter(nextFilter: FilterTab)
	if activeFilter == nextFilter then
		return
	end
	activeFilter = nextFilter
	renderWorkshopUI()
end

function CraftsmanUIController:RequestRepairItem(itemUuid: string)
	local snapshot = currentSnapshot
	if not isOpen or snapshot == nil then
		return
	end
	if typeof(itemUuid) ~= "string" or itemUuid == "" or string.len(itemUuid) > Config.Inventory.MaxUuidLength then
		return
	end

	local now = os.clock()
	if (now - lastRepairSentAt) < Config.RateLimits.RepairItemSeconds then
		return
	end

	local item = snapshot.Items[itemUuid]
	if item == nil then
		return
	end

	local cost = calculateRepairCost(item)
	if cost <= 0 then
		setFooterMessage("This item is already at 100% Integrity.", PALETTE.TextSecondary)
		return
	end

	if snapshot.Creds < cost then
		setFooterMessage(
			`Insufficient Creds — need {formatIntegerWithCommas(cost)} Creds (you have {formatIntegerWithCommas(snapshot.Creds)} Creds).`,
			PALETTE.AccentDanger
		)
		return
	end

	local remote = repairItemRemote
	if remote ~= nil then
		lastRepairSentAt = now
		remote:FireServer(itemUuid)
		playRegistrySound(AssetRegistry.Sounds.DropCommon, 0.45)
		setFooterMessage(
			`Crafting repair on {ItemCatalog.GetDisplayName(item.Id)} for {formatIntegerWithCommas(cost)} Creds...`,
			PALETTE.AccentEmerald
		)
	end
end

function CraftsmanUIController:RequestSellScrap(itemUuid: string?)
	local snapshot = currentSnapshot
	if not isOpen or snapshot == nil then
		return
	end

	local now = os.clock()
	if (now - lastSellSentAt) < Config.RateLimits.SellScrapSeconds then
		return
	end

	if itemUuid ~= nil and itemUuid ~= "" then
		local item = snapshot.Items[itemUuid]
		if item == nil then
			return
		end
		local eligible, blockReason = canSellScrapItem(snapshot, item)
		if not eligible then
			setFooterMessage(`Cannot sell this SCRAP item ({blockReason or "Protected"}).`, PALETTE.AccentWarning)
			return
		end

		local remote = sellScrapRemote
		if remote ~= nil then
			lastSellSentAt = now
			remote:FireServer(itemUuid)
			playRegistrySound(AssetRegistry.Sounds.DropCommon, 0.42)
			setFooterMessage(
				`Appraising & selling {ItemCatalog.GetDisplayName(item.Id)} for +{Config.Repair.ScrapSellValue} Creds...`,
				PALETTE.AccentGold
			)
		end
	else
		local eligibleCount = countEligibleScrap(snapshot)
		if eligibleCount <= 0 then
			setFooterMessage("No eligible unequipped SCRAP items in Citadel Inventory to sell.", PALETTE.TextMuted)
			return
		end

		local totalCreds = eligibleCount * Config.Repair.ScrapSellValue
		local remote = sellScrapRemote
		if remote ~= nil then
			lastSellSentAt = now
			remote:FireServer()
			playRegistrySound(AssetRegistry.Sounds.DropCommon, 0.48)
			setFooterMessage(
				`Selling {eligibleCount} SCRAP item(s) for +{formatIntegerWithCommas(totalCreds)} Creds...`,
				PALETTE.AccentGold
			)
		end
	end
end

local function collectWorkshopItems(snapshot: ProfileSnapshot): ({ ItemInstance }, number, number)
	local filtered: { ItemInstance } = {}
	local damagedCount = 0
	local scrapCount = 0
	local maxIntegrity = Config.ItemDefaults.MaxIntegrity

	for _, uuid in snapshot.Inventory do
		local item = snapshot.Items[uuid]
		if item ~= nil then
			local isDamaged = item.Integrity < maxIntegrity
			local isScrap = item.Rarity == "SCRAP"
			if isDamaged then
				damagedCount += 1
			end
			if isScrap then
				scrapCount += 1
			end

			local include = true
			if activeFilter == "DAMAGED" then
				include = isDamaged
			elseif activeFilter == "SCRAP" then
				include = isScrap
			end

			if include then
				table.insert(filtered, item)
			end
		end
	end

	table.sort(filtered, function(a: ItemInstance, b: ItemInstance): boolean
		local corruptedA = a.Integrity <= 0
		local corruptedB = b.Integrity <= 0
		if corruptedA ~= corruptedB then
			return corruptedA
		end

		local damagedA = a.Integrity < maxIntegrity
		local damagedB = b.Integrity < maxIntegrity
		if damagedA ~= damagedB then
			return damagedA
		end

		if a.Integrity ~= b.Integrity then
			return a.Integrity < b.Integrity
		end

		local visA = ItemCatalog.GetRarityVisual(a.Rarity)
		local visB = ItemCatalog.GetRarityVisual(b.Rarity)
		if visA.Order ~= visB.Order then
			return visA.Order > visB.Order
		end

		local nameA = ItemCatalog.GetDisplayName(a.Id)
		local nameB = ItemCatalog.GetDisplayName(b.Id)
		if nameA ~= nameB then
			return nameA < nameB
		end

		return a.Uuid < b.Uuid
	end)

	return filtered, damagedCount, scrapCount
end

local function updateFilterTabAppearance(
	btn: TextButton?,
	stroke: UIStroke?,
	label: string,
	isActive: boolean,
	highlightColor: Color3
)
	if btn == nil or stroke == nil then
		return
	end
	btn.Text = label
	btn.BackgroundColor3 = if isActive then PALETTE.SurfaceTabActive else PALETTE.SurfaceSecondary
	btn.TextColor3 = if isActive then PALETTE.AccentCream else PALETTE.TextSecondary
	stroke.Color = if isActive then highlightColor else PALETTE.BorderDim
	stroke.Thickness = if isActive then 1.4 else 1.0
end

renderWorkshopUI = function()
	local scroll = gearScrollFrame
	local emptyLabel = emptyWorkshopLabel
	if scroll == nil or emptyLabel == nil then
		return
	end

	for _, child in scroll:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	table.clear(animatedGradients)

	local snapshot = currentSnapshot
	local creds = if snapshot ~= nil then snapshot.Creds else 0

	if credsBadgeLabel ~= nil then
		credsBadgeLabel.Text = `{formatIntegerWithCommas(creds)} Creds`
	end

	if snapshot == nil then
		emptyLabel.Visible = true
		emptyLabel.Text = "Syncing Citadel Inventory with Hunter Craftsman..."
		return
	end

	local items, damagedCount, scrapCount = collectWorkshopItems(snapshot)
	local totalInvCount = #snapshot.Inventory
	local eligibleScrapCount = countEligibleScrap(snapshot)
	local bulkScrapValue = eligibleScrapCount * Config.Repair.ScrapSellValue
	local maxIntegrity = Config.ItemDefaults.MaxIntegrity

	updateFilterTabAppearance(tabAllButton, tabAllStroke, `ALL GEAR ({totalInvCount})`, activeFilter == "ALL", PALETTE.AccentGold)
	updateFilterTabAppearance(
		tabDamagedButton,
		tabDamagedStroke,
		`NEEDS REPAIR ({damagedCount})`,
		activeFilter == "DAMAGED",
		PALETTE.AccentEmerald
	)
	updateFilterTabAppearance(
		tabScrapButton,
		tabScrapStroke,
		`SCRAP ({scrapCount})`,
		activeFilter == "SCRAP",
		PALETTE.AccentGold
	)

	if summaryStatsLabel ~= nil then
		summaryStatsLabel.Text = `Damaged Gear: {damagedCount}  •  Sellable SCRAP: {eligibleScrapCount} (+{Config.Repair.ScrapSellValue} Creds each)`
	end

	if sellAllScrapButton ~= nil and sellAllScrapStroke ~= nil then
		local canSellAll = eligibleScrapCount > 0
		sellAllScrapButton.Active = canSellAll
		sellAllScrapButton.BackgroundColor3 = if canSellAll then PALETTE.SurfaceButtonSell else PALETTE.SurfaceButtonDisabled
		sellAllScrapButton.TextColor3 = if canSellAll then PALETTE.AccentGold else PALETTE.TextMuted
		sellAllScrapButton.Text = if canSellAll
			then `SELL ALL SCRAP ({eligibleScrapCount})  +{formatIntegerWithCommas(bulkScrapValue)} Creds`
			else "NO SELLABLE SCRAP"
		sellAllScrapStroke.Color = if canSellAll then PALETTE.AccentGold else PALETTE.BorderDim
	end

	if #items == 0 then
		emptyLabel.Visible = true
		if activeFilter == "DAMAGED" then
			emptyLabel.Text = "All Hunter Gear & Skill Cards are at 100% Integrity!"
		elseif activeFilter == "SCRAP" then
			emptyLabel.Text = "No SCRAP-tier items in your Citadel Inventory."
		else
			emptyLabel.Text = "Your Citadel Inventory is currently empty.\nExtract Haul from Frontier or Contested Zone first!"
		end
		return
	end
	emptyLabel.Visible = false

	for index, item in items do
		local rarityVisual = ItemCatalog.GetRarityVisual(item.Rarity)
		local elemVisual = ItemCatalog.GetElementVisual(item.Element)
		local rigSlot = ItemCatalog.GetRigSlot(item.Id)
		local isCorrupted = item.Integrity <= 0
		local clampedInt = math.clamp(item.Integrity, 0, maxIntegrity)
		local ratio = if maxIntegrity > 0 then clampedInt / maxIntegrity else 0
		local repairCost = calculateRepairCost(item)
		local _, equippedLabel = getEquippedStatusTag(snapshot, item.Uuid)
		local sellableScrap, scrapBlockReason = canSellScrapItem(snapshot, item)

		local pillarTag = if item.Pillar == "CT"
			then "SKILL CARD (CT)"
			elseif item.Pillar == "Shard" then "RELIC SHARD"
			elseif rigSlot ~= nil then `HUNTER RIG ({string.upper(rigSlot)})`
			else "HUNTER RIG"

		local row = Instance.new("Frame")
		row.Name = `WorkshopRow_{index}`
		row.LayoutOrder = index
		row.Size = UDim2.new(1, -6, 0, 80)
		row.BackgroundColor3 = if isCorrupted then PALETTE.SurfaceCardDamaged else PALETTE.SurfaceCard
		row.BackgroundTransparency = 0.03
		row.BorderSizePixel = 0
		row.Parent = scroll
		addCorner(row, 8)
		addStroke(row, if isCorrupted then PALETTE.AccentDanger else rarityVisual.Color, 1.3, 0.22)

		local innerTrim = Instance.new("Frame")
		innerTrim.Name = "WorkshopRowTrim"
		innerTrim.BackgroundTransparency = 1
		innerTrim.Position = UDim2.new(0, 3, 0, 3)
		innerTrim.Size = UDim2.new(1, -6, 1, -6)
		innerTrim.Parent = row
		addCorner(innerTrim, 6)
		addStroke(innerTrim, PALETTE.AccentSilver, 1, 0.82)

		-- Left Rarity Ribbon
		local stripe = Instance.new("Frame")
		stripe.Name = "RarityRibbon"
		stripe.Position = UDim2.new(0, 7, 0, 8)
		stripe.Size = UDim2.new(0, 5, 1, -16)
		stripe.BackgroundColor3 = if rarityVisual.Gradient ~= nil then Color3.new(1, 1, 1) else rarityVisual.Color
		stripe.BorderSizePixel = 0
		stripe.Parent = row
		addCorner(stripe, 2)
		local stripeGrad = applyRarityGradientOrClear(stripe, item.Rarity, 90)

		-- Element & Pillar Crest
		local crest = Instance.new("Frame")
		crest.Name = "ElementCrest"
		crest.AnchorPoint = Vector2.new(0, 0.5)
		crest.Position = UDim2.new(0, 18, 0.5, 0)
		crest.Size = UDim2.new(0, 42, 0, 52)
		crest.BackgroundColor3 = PALETTE.SurfacePrimary
		crest.BorderSizePixel = 0
		crest.Parent = row
		addCorner(crest, 6)
		addStroke(crest, if isCorrupted then PALETTE.AccentDanger else elemVisual.Color, 1.2, 0.25)

		local glyphLabel = Instance.new("TextLabel")
		glyphLabel.BackgroundTransparency = 1
		glyphLabel.Position = UDim2.new(0, 0, 0, 7)
		glyphLabel.Size = UDim2.new(1, 0, 0, 20)
		glyphLabel.Font = Enum.Font.GothamBlack
		glyphLabel.TextSize = 12
		glyphLabel.TextColor3 = if isCorrupted then PALETTE.AccentDanger else elemVisual.Color
		glyphLabel.Text = elemVisual.Glyph
		glyphLabel.Parent = crest

		local pillarShort = if item.Pillar == "CT" then "CARD" elseif item.Pillar == "Shard" then "SHARD" else "RIG"
		local pillarMini = Instance.new("TextLabel")
		pillarMini.BackgroundTransparency = 1
		pillarMini.Position = UDim2.new(0, 0, 1, -18)
		pillarMini.Size = UDim2.new(1, 0, 0, 13)
		pillarMini.Font = Enum.Font.GothamBold
		pillarMini.TextSize = 8
		pillarMini.TextColor3 = PALETTE.TextMuted
		pillarMini.Text = pillarShort
		pillarMini.Parent = crest

		local hasScrapButton = (item.Rarity == "SCRAP")
		local rightControlsWidth = if hasScrapButton then 236 else 132

		-- Item Title
		local titleLabel = Instance.new("TextLabel")
		titleLabel.Name = "GearTitle"
		titleLabel.BackgroundTransparency = 1
		titleLabel.Position = UDim2.new(0, 68, 0, 8)
		titleLabel.Size = UDim2.new(1, -(76 + rightControlsWidth), 0, 20)
		titleLabel.Font = Enum.Font.GothamBold
		titleLabel.TextSize = 13
		titleLabel.TextXAlignment = Enum.TextXAlignment.Left
		titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
		titleLabel.TextColor3 = if rarityVisual.Gradient ~= nil then Color3.new(1, 1, 1) else rarityVisual.Color
		titleLabel.Text = if item.Level > 0
			then `{ItemCatalog.GetDisplayName(item.Id)} +{item.Level}`
			else ItemCatalog.GetDisplayName(item.Id)
		titleLabel.Parent = row
		local titleGrad = applyRarityGradientOrClear(titleLabel, item.Rarity, 12)

		if stripeGrad ~= nil and titleGrad ~= nil then
			table.insert(animatedGradients, {
				Rarity = item.Rarity,
				StripeGradient = stripeGrad,
				TitleGradient = titleGrad,
			})
		end

		-- Meta & Equipped / Flag Tags
		local statusSuffix = ""
		if equippedLabel ~= nil then
			statusSuffix = `  •  {equippedLabel}`
		elseif item.Locked then
			statusSuffix = "  •  LOCKED"
		elseif item.MissionBound then
			statusSuffix = "  •  MISSION_BOUND"
		end

		local metaLabel = Instance.new("TextLabel")
		metaLabel.Name = "GearMeta"
		metaLabel.BackgroundTransparency = 1
		metaLabel.Position = UDim2.new(0, 68, 0, 28)
		metaLabel.Size = UDim2.new(1, -(76 + rightControlsWidth), 0, 16)
		metaLabel.Font = Enum.Font.GothamSemibold
		metaLabel.TextSize = 10
		metaLabel.TextXAlignment = Enum.TextXAlignment.Left
		metaLabel.TextTruncate = Enum.TextTruncate.AtEnd
		metaLabel.TextColor3 = if equippedLabel ~= nil then PALETTE.AccentGold else PALETTE.TextSecondary
		metaLabel.Text = `[{item.Rarity}]  •  {pillarTag}  •  {item.Element}{statusSuffix}`
		metaLabel.Parent = row

		-- Integrity Bar + Percentage Label
		local barTrack = Instance.new("Frame")
		barTrack.Name = "IntegrityTrack"
		barTrack.Position = UDim2.new(0, 68, 0, 53)
		barTrack.Size = UDim2.new(0, 142, 0, 9)
		barTrack.BackgroundColor3 = PALETTE.SurfacePrimary
		barTrack.BorderSizePixel = 0
		barTrack.Parent = row
		addCorner(barTrack, 4)
		addStroke(barTrack, PALETTE.BorderDim, 1, 0.45)

		local barFill = Instance.new("Frame")
		barFill.Name = "IntegrityFill"
		barFill.Size = UDim2.new(ratio, 0, 1, 0)
		barFill.BackgroundColor3 = if isCorrupted
			then PALETTE.AccentDanger
			elseif ratio > 0.45 then PALETTE.AccentEmerald
			elseif ratio > 0.2 then PALETTE.AccentWarning
			else PALETTE.AccentDanger
		barFill.BorderSizePixel = 0
		barFill.Parent = barTrack
		addCorner(barFill, 4)

		local intText = Instance.new("TextLabel")
		intText.Name = "IntegrityLabel"
		intText.BackgroundTransparency = 1
		intText.Position = UDim2.new(0, 218, 0, 49)
		intText.Size = UDim2.new(1, -(226 + rightControlsWidth), 0, 16)
		intText.Font = Enum.Font.GothamBold
		intText.TextSize = 10
		intText.TextXAlignment = Enum.TextXAlignment.Left
		intText.TextTruncate = Enum.TextTruncate.AtEnd
		intText.TextColor3 = if isCorrupted
			then PALETTE.AccentDanger
			elseif repairCost > 0 then PALETTE.AccentWarning
			else PALETTE.AccentEmerald
		intText.Text = if isCorrupted
			then "0% [CORRUPTED]"
			else `{clampedInt}/{maxIntegrity}% Integrity`
		intText.Parent = row

		-- Optional Per-Item Sell SCRAP Button (`SellScrap(itemUuid)`)
		if hasScrapButton then
			local sellBtn = Instance.new("TextButton")
			sellBtn.Name = "SellScrapItemButton"
			sellBtn.AutoButtonColor = false
			sellBtn.AnchorPoint = Vector2.new(1, 0.5)
			sellBtn.Position = UDim2.new(1, -134, 0.5, 0)
			sellBtn.Size = UDim2.new(0, 96, 0, 42)
			sellBtn.BackgroundColor3 = if sellableScrap then PALETTE.SurfaceButtonSell else PALETTE.SurfaceButtonDisabled
			sellBtn.BorderSizePixel = 0
			sellBtn.Font = Enum.Font.GothamBlack
			sellBtn.TextSize = 9
			sellBtn.TextWrapped = true
			sellBtn.TextColor3 = if sellableScrap then PALETTE.AccentGold else PALETTE.TextMuted
			sellBtn.Text = if sellableScrap
				then `SELL SCRAP\n+{Config.Repair.ScrapSellValue} Creds`
				else `SCRAP\n({scrapBlockReason or "IN USE"})`
			sellBtn.Active = sellableScrap
			sellBtn.Parent = row
			addCorner(sellBtn, 6)
			addStroke(sellBtn, if sellableScrap then PALETTE.AccentGold else PALETTE.BorderDim, 1.1, 0.25)

			sellBtn.MouseEnter:Connect(function()
				if sellBtn.Active then
					TweenService:Create(
						sellBtn,
						TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{ BackgroundColor3 = PALETTE.SurfaceButtonSellHover }
					):Play()
				end
			end)

			sellBtn.MouseLeave:Connect(function()
				if sellBtn.Active then
					TweenService:Create(
						sellBtn,
						TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{ BackgroundColor3 = PALETTE.SurfaceButtonSell }
					):Play()
				end
			end)

			local targetSellUuid = item.Uuid
			sellBtn.Activated:Connect(function()
				CraftsmanUIController:RequestSellScrap(targetSellUuid)
			end)
		end

		-- Repair Button (`RepairItem(itemUuid)`)
		local repairBtn = Instance.new("TextButton")
		repairBtn.Name = "RepairGearButton"
		repairBtn.AutoButtonColor = false
		repairBtn.AnchorPoint = Vector2.new(1, 0.5)
		repairBtn.Position = UDim2.new(1, -10, 0.5, 0)
		repairBtn.Size = UDim2.new(0, 116, 0, 42)
		repairBtn.BorderSizePixel = 0
		repairBtn.Font = Enum.Font.GothamBlack
		repairBtn.TextSize = 10
		repairBtn.TextWrapped = true
		repairBtn.Parent = row
		addCorner(repairBtn, 6)

		local canAfford = creds >= repairCost
		local canRepair = repairCost > 0 and canAfford
		local repairStrokeColor = PALETTE.BorderDim

		if repairCost <= 0 then
			repairBtn.Text = "INTACT\n100%"
			repairBtn.BackgroundColor3 = PALETTE.SurfaceButtonDisabled
			repairBtn.TextColor3 = PALETTE.TextMuted
		elseif not canAfford then
			repairBtn.Text = `REPAIR\n{formatIntegerWithCommas(repairCost)} Creds`
			repairBtn.BackgroundColor3 = PALETTE.SurfaceButtonDisabled
			repairBtn.TextColor3 = PALETTE.AccentDanger
			repairStrokeColor = PALETTE.AccentDanger
		else
			repairBtn.Text = `REPAIR\n{formatIntegerWithCommas(repairCost)} Creds`
			repairBtn.BackgroundColor3 = PALETTE.SurfaceButtonRepair
			repairBtn.TextColor3 = PALETTE.AccentCream
			repairStrokeColor = PALETTE.AccentEmerald
		end

		repairBtn.Active = canRepair
		addStroke(repairBtn, repairStrokeColor, 1.2, 0.2)

		repairBtn.MouseEnter:Connect(function()
			if repairBtn.Active then
				TweenService:Create(
					repairBtn,
					TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ BackgroundColor3 = PALETTE.SurfaceButtonRepairHover }
				):Play()
			end
		end)

		repairBtn.MouseLeave:Connect(function()
			if repairBtn.Active then
				TweenService:Create(
					repairBtn,
					TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ BackgroundColor3 = PALETTE.SurfaceButtonRepair }
				):Play()
			end
		end)

		local targetRepairUuid = item.Uuid
		local needsRepair = repairCost > 0
		repairBtn.Activated:Connect(function()
			if not needsRepair then
				return
			end
			CraftsmanUIController:RequestRepairItem(targetRepairUuid)
		end)
	end
end

function CraftsmanUIController:IsOpen(): boolean
	return isOpen
end

function CraftsmanUIController:Close()
	if not isOpen then
		return
	end

	isOpen = false
	openAnimToken += 1
	local myToken = openAnimToken

	clearNpcConnections()
	activeNpcModel = nil
	table.clear(animatedGradients)

	local window = mainWindow
	local backdrop = backdropFrame
	local scale = windowScale
	if window == nil or backdrop == nil or scale == nil then
		return
	end

	local closeInfo = TweenInfo.new(Config.UI.TweenCloseSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(backdrop, closeInfo, { BackgroundTransparency = 1 }):Play()
	TweenService:Create(scale, closeInfo, { Scale = 0.95 }):Play()
	local fadeTween = TweenService:Create(window, closeInfo, { BackgroundTransparency = 0.4 })
	fadeTween:Play()

	fadeTween.Completed:Connect(function()
		if openAnimToken == myToken and not isOpen then
			window.Visible = false
			backdrop.Visible = false
		end
	end)
end

function CraftsmanUIController:OpenWorkshop(npcModel: Model)
	local root = getAliveLocalRoot()
	if root == nil then
		return
	end

	local npcPos = getNpcAnchorPosition(npcModel)
	if npcPos ~= nil and (root.Position - npcPos).Magnitude > (Config.Repair.InteractDistance + 2.0) then
		return
	end

	for _, peer in peerWindows do
		if peer:IsOpen() then
			peer:Close()
		end
	end

	clearNpcConnections()
	activeNpcModel = npcModel
	isOpen = true
	openAnimToken += 1

	local displayAttr = npcModel:GetAttribute("DisplayName")
	local npcDisplayName = if type(displayAttr) == "string" and displayAttr ~= "" then displayAttr else "Master Zepile"
	if npcTitleLabel ~= nil then
		npcTitleLabel.Text = `{string.upper(npcDisplayName)}  •  HUNTER CRAFTSMAN & APPRAISER`
	end

	table.insert(
		activeNpcConnections,
		npcModel.AncestryChanged:Connect(function(_, newParent: Instance?)
			if newParent == nil and activeNpcModel == npcModel then
				self:Close()
			end
		end)
	)

	setFooterMessage(
		`Restore damaged or Corrupted gear to 100% Integrity with Creds, or appraise & sell SCRAP (+{Config.Repair.ScrapSellValue} Creds each).`,
		PALETTE.TextMuted
	)
	renderWorkshopUI()

	local window = mainWindow
	local backdrop = backdropFrame
	local scale = windowScale
	if window ~= nil and backdrop ~= nil and scale ~= nil then
		backdrop.Visible = true
		backdrop.BackgroundTransparency = 1
		window.Visible = true
		window.BackgroundTransparency = 0.25
		scale.Scale = 0.95

		local openInfo = TweenInfo.new(Config.UI.TweenOpenSeconds, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		TweenService:Create(backdrop, openInfo, { BackgroundTransparency = 0.42 }):Play()
		TweenService:Create(window, openInfo, { BackgroundTransparency = 0.02 }):Play()
		TweenService:Create(scale, openInfo, { Scale = 1.0 }):Play()
	end
end

local function stepOpenWorkshopUI()
	if not isOpen then
		return
	end

	for _, peer in peerWindows do
		if peer:IsOpen() then
			CraftsmanUIController:Close()
			return
		end
	end

	local npcModel = activeNpcModel
	if npcModel == nil or npcModel.Parent == nil then
		CraftsmanUIController:Close()
		return
	end

	local root = getAliveLocalRoot()
	if root == nil then
		CraftsmanUIController:Close()
		return
	end

	local npcPos = getNpcAnchorPosition(npcModel)
	if npcPos ~= nil and (root.Position - npcPos).Magnitude > (Config.Repair.InteractDistance + 1.5) then
		CraftsmanUIController:Close()
		return
	end

	-- Shimmer ETERNAL hologram & ANOMALY glitch rarity gradients
	local now = os.clock()
	for _, anim in animatedGradients do
		if anim.Rarity == "ETERNAL" then
			local angle = (now * 110) % 360
			anim.StripeGradient.Rotation = angle
			anim.TitleGradient.Rotation = (angle * 0.5) % 360
		elseif anim.Rarity == "ANOMALY" then
			local stepAngle = if math.floor(now * 9) % 2 == 0 then 0 else 180
			anim.StripeGradient.Rotation = 90 + stepAngle
			anim.TitleGradient.Rotation = stepAngle
		end
	end
end

local function buildProceduralUI()
	if localPlayer == nil then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("AetherCraftsmanGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "AetherCraftsmanGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 18
	gui.Parent = playerGui
	screenGui = gui

	local backdrop = Instance.new("Frame")
	backdrop.Name = "CraftsmanBackdrop"
	backdrop.Visible = false
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = PALETTE.Backdrop
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Parent = gui
	backdropFrame = backdrop

	-- Clean HxH Hunter Craftsman & Gear Appraiser Ledger Window
	local window = Instance.new("Frame")
	window.Name = "CraftsmanWorkshopWindow"
	window.Visible = false
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	window.Size = UDim2.new(0.90, 0, 0.80, 0)
	window.BackgroundColor3 = PALETTE.SurfacePrimary
	window.BackgroundTransparency = 0.02
	window.BorderSizePixel = 0
	window.Parent = gui
	addCorner(window, 12)
	addStroke(window, PALETTE.AccentGold, 2, 0.15)
	mainWindow = window

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(500, 330)
	sizeConstraint.MaxSize = Vector2.new(800, 510)
	sizeConstraint.Parent = window

	local scale = Instance.new("UIScale")
	scale.Scale = 1.0
	scale.Parent = window
	windowScale = scale

	local innerBorder = Instance.new("Frame")
	innerBorder.Name = "BinderInnerBorder"
	innerBorder.BackgroundTransparency = 1
	innerBorder.Position = UDim2.new(0, 4, 0, 4)
	innerBorder.Size = UDim2.new(1, -8, 1, -8)
	innerBorder.Parent = window
	addCorner(innerBorder, 10)
	addStroke(innerBorder, PALETTE.AccentSilver, 1, 0.78)

	-- Header Bar
	local header = Instance.new("Frame")
	header.Name = "WorkshopHeader"
	header.Size = UDim2.new(1, 0, 0, 50)
	header.BackgroundColor3 = PALETTE.SurfaceHeader
	header.BackgroundTransparency = 0.04
	header.BorderSizePixel = 0
	header.Parent = window
	addCorner(header, 12)

	local headerDivider = Instance.new("Frame")
	headerDivider.Name = "GoldHeaderRule"
	headerDivider.Position = UDim2.new(0, 14, 1, -2)
	headerDivider.Size = UDim2.new(1, -28, 0, 2)
	headerDivider.BackgroundColor3 = PALETTE.AccentGold
	headerDivider.BackgroundTransparency = 0.3
	headerDivider.BorderSizePixel = 0
	headerDivider.Parent = header

	local badgeBox = Instance.new("Frame")
	badgeBox.Name = "CraftsmanEmblem"
	badgeBox.AnchorPoint = Vector2.new(0, 0.5)
	badgeBox.Position = UDim2.new(0, 14, 0.5, 0)
	badgeBox.Size = UDim2.new(0, 32, 0, 32)
	badgeBox.BackgroundColor3 = PALETTE.WorkshopWood
	badgeBox.BorderSizePixel = 0
	badgeBox.Parent = header
	addCorner(badgeBox, 7)
	addStroke(badgeBox, PALETTE.AccentGold, 1.3, 0.15)

	local badgeText = Instance.new("TextLabel")
	badgeText.BackgroundTransparency = 1
	badgeText.Size = UDim2.fromScale(1, 1)
	badgeText.Font = Enum.Font.GothamBlack
	badgeText.TextSize = 11
	badgeText.TextColor3 = PALETTE.AccentGold
	badgeText.Text = "FIX"
	badgeText.Parent = badgeBox

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "CraftsmanTitle"
	titleLabel.BackgroundTransparency = 1
	titleLabel.Position = UDim2.new(0, 54, 0, 6)
	titleLabel.Size = UDim2.new(1, -246, 0, 20)
	titleLabel.Font = Enum.Font.GothamBlack
	titleLabel.TextSize = 14
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.TextColor3 = PALETTE.AccentCream
	titleLabel.Text = "MASTER ZEPILE  •  HUNTER CRAFTSMAN & APPRAISER"
	titleLabel.Parent = header
	npcTitleLabel = titleLabel

	local subTitle = Instance.new("TextLabel")
	subTitle.Name = "CraftsmanSubtitle"
	subTitle.BackgroundTransparency = 1
	subTitle.Position = UDim2.new(0, 54, 0, 27)
	subTitle.Size = UDim2.new(1, -246, 0, 16)
	subTitle.Font = Enum.Font.GothamBold
	subTitle.TextSize = 10
	subTitle.TextXAlignment = Enum.TextXAlignment.Left
	subTitle.TextTruncate = Enum.TextTruncate.AtEnd
	subTitle.TextColor3 = PALETTE.AccentGold
	subTitle.Text = "GEAR INTEGRITY REPAIR & SCRAP APPRAISAL  •  THE CITADEL"
	subTitle.Parent = header

	-- Creds Wallet Pill
	local credsPill = Instance.new("Frame")
	credsPill.Name = "CredsWalletPill"
	credsPill.AnchorPoint = Vector2.new(1, 0.5)
	credsPill.Position = UDim2.new(1, -52, 0.5, 0)
	credsPill.Size = UDim2.new(0, 128, 0, 28)
	credsPill.BackgroundColor3 = PALETTE.SurfacePrimary
	credsPill.BorderSizePixel = 0
	credsPill.Parent = header
	addCorner(credsPill, 6)
	addStroke(credsPill, PALETTE.AccentGold, 1.2, 0.25)

	local credsText = Instance.new("TextLabel")
	credsText.BackgroundTransparency = 1
	credsText.Size = UDim2.fromScale(1, 1)
	credsText.Font = Enum.Font.GothamBlack
	credsText.TextSize = 11
	credsText.TextColor3 = PALETTE.AccentGold
	credsText.Text = "0 Creds"
	credsText.Parent = credsPill
	credsBadgeLabel = credsText

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -14, 0.5, 0)
	closeBtn.Size = UDim2.new(0, 30, 0, 30)
	closeBtn.BackgroundColor3 = PALETTE.SurfaceSecondary
	closeBtn.BorderSizePixel = 0
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextSize = 12
	closeBtn.TextColor3 = PALETTE.AccentCream
	closeBtn.Text = "X"
	closeBtn.Parent = header
	addCorner(closeBtn, 6)
	addStroke(closeBtn, PALETTE.BorderSubtle, 1, 0.3)

	closeBtn.Activated:Connect(function()
		CraftsmanUIController:Close()
	end)

	-- Toolbar: Filter Tabs (Left) + Sell All SCRAP Quick Action (Right)
	local toolbar = Instance.new("Frame")
	toolbar.Name = "WorkshopToolbar"
	toolbar.Position = UDim2.new(0, 14, 0, 56)
	toolbar.Size = UDim2.new(1, -28, 0, 34)
	toolbar.BackgroundTransparency = 1
	toolbar.Parent = window

	local tabsHolder = Instance.new("Frame")
	tabsHolder.Name = "FilterTabs"
	tabsHolder.Size = UDim2.new(1, -238, 1, 0)
	tabsHolder.BackgroundTransparency = 1
	tabsHolder.Parent = toolbar

	local tabsLayout = Instance.new("UIListLayout")
	tabsLayout.FillDirection = Enum.FillDirection.Horizontal
	tabsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	tabsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabsLayout.Padding = UDim.new(0, 6)
	tabsLayout.Parent = tabsHolder

	local function createFilterTabButton(name: string, order: number, text: string, width: number, targetTab: FilterTab): (TextButton, UIStroke)
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.LayoutOrder = order
		btn.AutoButtonColor = false
		btn.Size = UDim2.new(0, width, 0, 30)
		btn.BackgroundColor3 = PALETTE.SurfaceSecondary
		btn.BorderSizePixel = 0
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 10
		btn.TextColor3 = PALETTE.TextSecondary
		btn.Text = text
		btn.Parent = tabsHolder
		addCorner(btn, 6)
		local stroke = addStroke(btn, PALETTE.BorderDim, 1, 0.25)

		btn.Activated:Connect(function()
			CraftsmanUIController:SetFilter(targetTab)
		end)

		return btn, stroke
	end

	tabAllButton, tabAllStroke = createFilterTabButton("TabAll", 1, "ALL GEAR (0)", 102, "ALL")
	tabDamagedButton, tabDamagedStroke = createFilterTabButton("TabDamaged", 2, "NEEDS REPAIR (0)", 128, "DAMAGED")
	tabScrapButton, tabScrapStroke = createFilterTabButton("TabScrap", 3, "SCRAP (0)", 92, "SCRAP")

	local sellAllBtn = Instance.new("TextButton")
	sellAllBtn.Name = "SellAllScrapButton"
	sellAllBtn.AutoButtonColor = false
	sellAllBtn.AnchorPoint = Vector2.new(1, 0.5)
	sellAllBtn.Position = UDim2.new(1, 0, 0.5, 0)
	sellAllBtn.Size = UDim2.new(0, 228, 0, 30)
	sellAllBtn.BackgroundColor3 = PALETTE.SurfaceButtonSell
	sellAllBtn.BorderSizePixel = 0
	sellAllBtn.Font = Enum.Font.GothamBlack
	sellAllBtn.TextSize = 10
	sellAllBtn.TextColor3 = PALETTE.AccentGold
	sellAllBtn.Text = "SELL ALL SCRAP"
	sellAllBtn.Parent = toolbar
	addCorner(sellAllBtn, 6)
	sellAllScrapStroke = addStroke(sellAllBtn, PALETTE.AccentGold, 1.2, 0.2)
	sellAllScrapButton = sellAllBtn

	sellAllBtn.MouseEnter:Connect(function()
		if sellAllBtn.Active then
			TweenService:Create(
				sellAllBtn,
				TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundColor3 = PALETTE.SurfaceButtonSellHover }
			):Play()
		end
	end)

	sellAllBtn.MouseLeave:Connect(function()
		if sellAllBtn.Active then
			TweenService:Create(
				sellAllBtn,
				TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundColor3 = PALETTE.SurfaceButtonSell }
			):Play()
		end
	end)

	sellAllBtn.Activated:Connect(function()
		CraftsmanUIController:RequestSellScrap(nil)
	end)

	-- Summary Strip
	local summaryLabel = Instance.new("TextLabel")
	summaryLabel.Name = "WorkshopSummaryLine"
	summaryLabel.BackgroundTransparency = 1
	summaryLabel.Position = UDim2.new(0, 16, 0, 92)
	summaryLabel.Size = UDim2.new(1, -32, 0, 16)
	summaryLabel.Font = Enum.Font.GothamSemibold
	summaryLabel.TextSize = 10
	summaryLabel.TextXAlignment = Enum.TextXAlignment.Left
	summaryLabel.TextColor3 = PALETTE.TextSecondary
	summaryLabel.Text = "Damaged Gear: 0  •  Sellable SCRAP: 0"
	summaryLabel.Parent = window
	summaryStatsLabel = summaryLabel

	-- Gear & Card List Scroll
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "WorkshopGearScroll"
	scroll.Position = UDim2.new(0, 14, 0, 112)
	scroll.Size = UDim2.new(1, -28, 1, -140)
	scroll.BackgroundColor3 = PALETTE.SurfaceSecondary
	scroll.BackgroundTransparency = 0.28
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 5
	scroll.ScrollBarImageColor3 = PALETTE.AccentGold
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = window
	addCorner(scroll, 9)
	addStroke(scroll, PALETTE.BorderDim, 1.1, 0.38)
	gearScrollFrame = scroll

	local scrollPad = Instance.new("UIPadding")
	scrollPad.PaddingTop = UDim.new(0, 7)
	scrollPad.PaddingBottom = UDim.new(0, 7)
	scrollPad.PaddingLeft = UDim.new(0, 7)
	scrollPad.PaddingRight = UDim.new(0, 7)
	scrollPad.Parent = scroll

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 7)
	listLayout.Parent = scroll

	local emptyLabel = Instance.new("TextLabel")
	emptyLabel.Name = "EmptyWorkshopNotice"
	emptyLabel.Visible = false
	emptyLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	emptyLabel.Position = UDim2.new(0.5, 0, 0.54, 0)
	emptyLabel.Size = UDim2.new(1, -48, 0, 48)
	emptyLabel.BackgroundTransparency = 1
	emptyLabel.Font = Enum.Font.GothamMedium
	emptyLabel.TextSize = 12
	emptyLabel.TextWrapped = true
	emptyLabel.TextColor3 = PALETTE.TextMuted
	emptyLabel.Text = "No items match the current filter."
	emptyLabel.Parent = window
	emptyWorkshopLabel = emptyLabel

	-- Footer Notice
	local footer = Instance.new("TextLabel")
	footer.Name = "WorkshopFooterStatus"
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.new(0, 16, 1, -7)
	footer.Size = UDim2.new(1, -32, 0, 16)
	footer.BackgroundTransparency = 1
	footer.Font = Enum.Font.GothamMedium
	footer.TextSize = 10
	footer.TextXAlignment = Enum.TextXAlignment.Left
	footer.TextTruncate = Enum.TextTruncate.AtEnd
	footer.TextColor3 = PALETTE.TextMuted
	footer.Text = `Restore damaged or Corrupted gear to 100% Integrity with Creds, or appraise & sell SCRAP (+{Config.Repair.ScrapSellValue} Creds each).`
	footer.Parent = window
	footerStatusLabel = footer
end

function CraftsmanUIController:Init(controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	for _, peerName in { "InventoryUIController", "LootCrateUIController", "PodUIController" } do
		local candidate = controllers[peerName]
		if type(candidate) == "table" and type(candidate.IsOpen) == "function" and type(candidate.Close) == "function" then
			table.insert(peerWindows, candidate :: ClosableUI)
		end
	end

	local remotes = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	repairItemRemote = remotes:WaitForChild("RepairItem") :: RemoteEvent
	sellScrapRemote = remotes:WaitForChild("SellScrap") :: RemoteEvent

	buildProceduralUI()
end

function CraftsmanUIController:Start()
	if isStarted then
		return
	end
	isStarted = true

	ProfileController:OnProfileUpdated(function(snapshot: ProfileSnapshot)
		currentSnapshot = snapshot
		if isOpen then
			renderWorkshopUI()
		end
	end)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, playerWhoTriggered: Player)
		if localPlayer == nil or playerWhoTriggered ~= localPlayer then
			return
		end
		local npcModel = resolveTechnicianFromPrompt(prompt)
		if npcModel ~= nil then
			self:OpenWorkshop(npcModel)
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, _gameProcessedEvent: boolean)
		if not isOpen or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			self:Close()
		end
	end)

	RunService.RenderStepped:Connect(stepOpenWorkshopUI)
end

return CraftsmanUIController
