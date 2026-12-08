--!strict
-- Procedural Clean HxH Adventure / Card Binder UI for Inventory, Haul ("Loot Trip"), Loadout, and Creds synced via ProfileController.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local ItemCatalog = require(Shared:WaitForChild("ItemCatalog"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local ProfileController = require(script.Parent:WaitForChild("ProfileController"))

export type ItemInstance = ItemTypes.ItemInstance
export type RigSlot = ItemTypes.RigSlot
export type ProfileSnapshot = ItemTypes.ProfileSnapshot
type ActiveTab = "Inventory" | "Haul"

local RIG_SLOT_ORDER: { RigSlot } = {
	"Visor",
	"Mask",
	"Cuff",
	"Pauldron",
}

local PALETTE = {
	Backdrop = Color3.fromHex("#161412"),
	SurfacePrimary = Color3.fromHex("#252830"),
	SurfaceSecondary = Color3.fromHex("#2E323D"),
	SurfaceCard = Color3.fromHex("#363B48"),
	SurfaceCardSelected = Color3.fromHex("#464034"),
	SurfaceElevated = Color3.fromHex("#404656"),
	BorderDim = Color3.fromHex("#52586A"),
	BorderSubtle = Color3.fromHex("#7A8296"),
	TextPrimary = Color3.fromHex("#F6EFE2"),
	TextSecondary = Color3.fromHex("#C8C2B4"),
	TextMuted = Color3.fromHex("#918C80"),
	AccentGold = Color3.fromHex("#E5C158"),
	AccentCream = Color3.fromHex("#F5ECD7"),
	AccentSilver = Color3.fromHex("#CBD2E1"),
	AccentWarning = Color3.fromHex("#E69F3B"),
	AccentDanger = Color3.fromHex("#D94B5A"),
	AccentHealthy = Color3.fromHex("#5EC269"),
}

type SlotWidget = {
	Button: TextButton,
	TitleLabel: TextLabel,
	ItemLabel: TextLabel,
	Stroke: UIStroke,
	AccentBar: Frame,
	BoundUuid: string?,
}

local InventoryUIController = {}

local screenGui: ScreenGui? = nil
local backdropFrame: Frame? = nil
local mainWindow: Frame? = nil
local windowScale: UIScale? = nil

local hudToggleButton: TextButton? = nil
local hudCredsLabel: TextLabel? = nil
local hudHaulBadge: TextLabel? = nil

local headerCredsLabel: TextLabel? = nil
local tabInventoryButton: TextButton? = nil
local tabInventoryStroke: UIStroke? = nil
local tabHaulButton: TextButton? = nil
local tabHaulStroke: UIStroke? = nil
local haulContextBanner: Frame? = nil
local itemScrollFrame: ScrollingFrame? = nil
local emptyListLabel: TextLabel? = nil

local rigSlotWidgets: { [RigSlot]: SlotWidget } = {}
local ctSlotWidgets: { [number]: SlotWidget } = {}
local shardSlotWidget: SlotWidget? = nil

local detailTitleLabel: TextLabel? = nil
local detailMetaLabel: TextLabel? = nil
local detailLocationLabel: TextLabel? = nil
local detailDescLabel: TextLabel? = nil
local detailIntegrityLabel: TextLabel? = nil
local detailIntegrityFill: Frame? = nil
local detailStatsLabel: TextLabel? = nil
local detailFlagsLabel: TextLabel? = nil
local detailAccentStroke: UIStroke? = nil
local detailAccentBar: Frame? = nil
local equipActionButton: TextButton? = nil
local equipActionStroke: UIStroke? = nil
local podNoticeFrame: Frame? = nil
local podNoticeLabel: TextLabel? = nil

local isOpen = false
local isStarted = false
local activeTab: ActiveTab = "Inventory"
local selectedUuid: string? = nil
local currentSnapshot: ProfileSnapshot? = nil
local activeTweens: { Tween } = {}

local function cancelActiveTweens()
	for _, tween in activeTweens do
		tween:Cancel()
	end
	table.clear(activeTweens)
end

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

local function addPadding(parent: Instance, top: number, bottom: number, left: number, right: number): UIPadding
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, top)
	padding.PaddingBottom = UDim.new(0, bottom)
	padding.PaddingLeft = UDim.new(0, left)
	padding.PaddingRight = UDim.new(0, right)
	padding.Parent = parent
	return padding
end

local function isUuidInList(list: { string }, targetUuid: string): boolean
	return table.find(list, targetUuid) ~= nil
end

local function isRigEquipped(snapshot: ProfileSnapshot, itemUuid: string): (boolean, RigSlot?)
	for _, slotName in RIG_SLOT_ORDER do
		if snapshot.Loadout.Rig[slotName] == itemUuid then
			return true, slotName
		end
	end
	return false, nil
end

local function getInstalledCTSlot(snapshot: ProfileSnapshot, itemUuid: string): number?
	for slotIndex = 1, Config.CTSlots do
		if snapshot.Loadout.CT[tostring(slotIndex)] == itemUuid then
			return slotIndex
		end
	end
	return nil
end

local function applyRarityGradientOrClear(target: GuiObject, rarity: ItemTypes.Rarity)
	local existing = target:FindFirstChildOfClass("UIGradient")
	local visual = ItemCatalog.GetRarityVisual(rarity)
	if visual.Gradient ~= nil then
		local grad = if existing ~= nil then existing else Instance.new("UIGradient")
		grad.Color = visual.Gradient
		grad.Rotation = 15
		grad.Parent = target
	elseif existing ~= nil then
		existing:Destroy()
	end
end

local function renderDetailPanel()
	local titleLbl = detailTitleLabel
	local metaLbl = detailMetaLabel
	local locLbl = detailLocationLabel
	local descLbl = detailDescLabel
	local intLbl = detailIntegrityLabel
	local intFill = detailIntegrityFill
	local statsLbl = detailStatsLabel
	local flagsLbl = detailFlagsLabel
	local stroke = detailAccentStroke
	local topBar = detailAccentBar
	local actionBtn = equipActionButton
	local actionStroke = equipActionStroke
	local podFrame = podNoticeFrame
	local podLbl = podNoticeLabel

	if
		titleLbl == nil
		or metaLbl == nil
		or locLbl == nil
		or descLbl == nil
		or intLbl == nil
		or intFill == nil
		or statsLbl == nil
		or flagsLbl == nil
		or stroke == nil
		or topBar == nil
		or actionBtn == nil
		or actionStroke == nil
		or podFrame == nil
		or podLbl == nil
	then
		return
	end

	local snapshot = currentSnapshot
	local uuid = selectedUuid
	local item: ItemInstance? = if snapshot ~= nil and uuid ~= nil then snapshot.Items[uuid] else nil

	if snapshot == nil or item == nil then
		titleLbl.Text = "Select a Card or Gear"
		titleLbl.TextColor3 = PALETTE.TextSecondary
		metaLbl.Text = "Select any slot in your Binder, Haul, or Loadout to inspect."
		metaLbl.TextColor3 = PALETTE.TextMuted
		locLbl.Text = ""
		descLbl.Text = "Hunter Rigs can be equipped directly from Citadel Inventory. Skill Cards (CT) must be bound into your active deck at an Install Pod inside The Citadel."
		intLbl.Text = "INTEGRITY  -- / --"
		intFill.Size = UDim2.new(0, 0, 1, 0)
		intFill.BackgroundColor3 = PALETTE.BorderSubtle
		statsLbl.Text = ""
		flagsLbl.Text = ""
		stroke.Color = PALETTE.BorderDim
		topBar.BackgroundColor3 = PALETTE.BorderDim
		local existingGrad = topBar:FindFirstChildOfClass("UIGradient")
		if existingGrad ~= nil then
			existingGrad:Destroy()
		end
		actionBtn.Visible = false
		podFrame.Visible = false
		return
	end

	local rarityVisual = ItemCatalog.GetRarityVisual(item.Rarity)
	local displayName = ItemCatalog.GetDisplayName(item.Id)
	local rigSlot = ItemCatalog.GetRigSlot(item.Id)

	local inHaul = isUuidInList(snapshot.Haul, item.Uuid)
	local equippedRig, equippedSlotName = isRigEquipped(snapshot, item.Uuid)
	local installedCTSlot = getInstalledCTSlot(snapshot, item.Uuid)
	local isActiveShard = snapshot.Loadout.Shard == item.Uuid
	local isCorrupted = item.Integrity <= 0

	local pillarSubtitle = item.Pillar
	if item.Pillar == "Rig" and rigSlot ~= nil then
		pillarSubtitle = `Hunter Rig ({rigSlot})`
	elseif item.Pillar == "CT" then
		pillarSubtitle = "CT • Skill Card"
	elseif item.Pillar == "Shard" then
		pillarSubtitle = "Shard • Back Relic"
	end

	local levelTag = if item.Level > 0 then ` +{item.Level}` else ""
	titleLbl.Text = `{displayName}{levelTag}`
	titleLbl.TextColor3 = rarityVisual.Color

	metaLbl.Text = `{item.Rarity}  •  {pillarSubtitle}  •  {item.Element}`
	metaLbl.TextColor3 = PALETTE.TextSecondary

	if equippedRig and equippedSlotName ~= nil then
		locLbl.Text = `STATUS: EQUIPPED ({string.upper(equippedSlotName)} SLOT)`
		locLbl.TextColor3 = PALETTE.AccentGold
	elseif installedCTSlot ~= nil then
		locLbl.Text = `STATUS: BOUND IN CARD SLOT {installedCTSlot}`
		locLbl.TextColor3 = PALETTE.AccentGold
	elseif isActiveShard then
		locLbl.Text = "STATUS: ACTIVE RELIC SHARD"
		locLbl.TextColor3 = PALETTE.AccentGold
	elseif inHaul then
		locLbl.Text = "LOCATION: HAUL (LOOT TRIP — EXTRACT TO CITADEL)"
		locLbl.TextColor3 = PALETTE.AccentWarning
	else
		locLbl.Text = "LOCATION: CITADEL BINDER & INVENTORY"
		locLbl.TextColor3 = PALETTE.TextMuted
	end

	descLbl.Text = ItemCatalog.GetDescription(item.Id, item.Pillar)

	local maxIntegrity = Config.ItemDefaults.MaxIntegrity
	local clampedIntegrity = math.clamp(item.Integrity, 0, maxIntegrity)
	local ratio = if maxIntegrity > 0 then clampedIntegrity / maxIntegrity else 0
	if isCorrupted then
		intLbl.Text = `INTEGRITY  0%  [CORRUPTED — REPAIR WITH NANO-KIT]`
		intLbl.TextColor3 = PALETTE.AccentDanger
		intFill.BackgroundColor3 = PALETTE.AccentDanger
	else
		intLbl.Text = `INTEGRITY  {clampedIntegrity}%`
		intLbl.TextColor3 = PALETTE.TextSecondary
		intFill.BackgroundColor3 = if ratio > 0.45
			then PALETTE.AccentHealthy
			elseif ratio > 0.2 then PALETTE.AccentWarning
			else PALETTE.AccentDanger
	end
	intFill.Size = UDim2.new(ratio, 0, 1, 0)

	local statLines: { string } = {}
	local statKeys: { string } = {}
	for key in item.SubStats do
		table.insert(statKeys, key)
	end
	table.sort(statKeys)
	for _, key in statKeys do
		local value = item.SubStats[key]
		table.insert(statLines, `• {ItemCatalog.FormatSubStat(key, value)}`)
	end
	if #statLines > 0 then
		statsLbl.Text = "SUB-STATS\n" .. table.concat(statLines, "\n")
	else
		statsLbl.Text = "SUB-STATS\n• None"
	end

	local flags: { string } = {}
	if isCorrupted then
		table.insert(flags, "CORRUPTED")
	end
	if item.Locked then
		table.insert(flags, "LOCKED")
	end
	if item.Insured then
		table.insert(flags, "INSURED")
	end
	if item.MissionBound then
		table.insert(flags, "MISSION_BOUND")
	end
	flagsLbl.Text = if #flags > 0 then "FLAGS: " .. table.concat(flags, "  |  ") else `UUID: {string.sub(item.Uuid, 1, 8)}`

	stroke.Color = rarityVisual.Color
	topBar.BackgroundColor3 = rarityVisual.Color
	applyRarityGradientOrClear(topBar, item.Rarity)

	-- Configure action button & Install Pod indicator strictly by Pillar and state.
	if item.Pillar == "Rig" then
		podFrame.Visible = false
		actionBtn.Visible = true

		if inHaul then
			actionBtn.Text = "EXTRACT HAUL TO EQUIP"
			actionBtn.Active = false
			actionBtn.AutoButtonColor = false
			actionBtn.BackgroundColor3 = PALETTE.SurfaceSecondary
			actionBtn.TextColor3 = PALETTE.AccentWarning
			actionStroke.Color = PALETTE.AccentWarning
		elseif isCorrupted and not equippedRig then
			actionBtn.Text = "CORRUPTED (REPAIR REQUIRED)"
			actionBtn.Active = false
			actionBtn.AutoButtonColor = false
			actionBtn.BackgroundColor3 = PALETTE.SurfaceSecondary
			actionBtn.TextColor3 = PALETTE.AccentDanger
			actionStroke.Color = PALETTE.AccentDanger
		elseif equippedRig then
			actionBtn.Text = "UNEQUIP RIG"
			actionBtn.Active = true
			actionBtn.AutoButtonColor = true
			actionBtn.BackgroundColor3 = PALETTE.SurfaceElevated
			actionBtn.TextColor3 = PALETTE.TextPrimary
			actionStroke.Color = PALETTE.BorderSubtle
		else
			actionBtn.Text = "EQUIP HUNTER RIG"
			actionBtn.Active = true
			actionBtn.AutoButtonColor = true
			actionBtn.BackgroundColor3 = Color3.fromHex("#3D3422")
			actionBtn.TextColor3 = PALETTE.AccentCream
			actionStroke.Color = PALETTE.AccentGold
		end
	elseif item.Pillar == "CT" then
		actionBtn.Visible = false
		podFrame.Visible = true
		if inHaul then
			podLbl.Text = "INSTALL POD REQUIRED — Return this Haul to The Citadel first, then use an Install Pod to bind this Skill Card."
		elseif installedCTSlot ~= nil then
			podLbl.Text = `BOUND IN CARD SLOT {installedCTSlot} — Visit a Citadel Install Pod to unbind or swap this Skill Card.`
		elseif isCorrupted then
			podLbl.Text = "CORRUPTED SKILL CARD — Repair with a Nano-Kit before binding at a Citadel Install Pod."
		else
			podLbl.Text = "INSTALL POD ONLY — Skill Cards (CT) cannot be bound directly from the Binder. Visit an Install Pod in The Citadel."
		end
	else
		-- Shard pillar
		actionBtn.Visible = false
		podFrame.Visible = true
		if isActiveShard then
			podLbl.Text = "ACTIVE SHARD — Radiating passive elemental aura behind your Hunter."
		elseif inHaul then
			podLbl.Text = "SHARD IN HAUL — Return safely to The Citadel to attune this Shard."
		else
			podLbl.Text = "RELIC SHARD — Back aura attunement unlocks in Fase 6."
		end
	end
end

local function updateSlotWidget(widget: SlotWidget, snapshot: ProfileSnapshot?, slotTitle: string, itemUuid: string?, emptyHint: string)
	widget.TitleLabel.Text = slotTitle
	widget.BoundUuid = itemUuid

	local item: ItemInstance? = if snapshot ~= nil and itemUuid ~= nil then snapshot.Items[itemUuid] else nil
	if item == nil then
		widget.ItemLabel.Text = emptyHint
		widget.ItemLabel.TextColor3 = PALETTE.TextMuted
		widget.Stroke.Color = PALETTE.BorderDim
		widget.Stroke.Transparency = 0.35
		widget.AccentBar.BackgroundColor3 = PALETTE.BorderDim
		widget.Button.BackgroundColor3 = PALETTE.SurfaceSecondary
		local grad = widget.AccentBar:FindFirstChildOfClass("UIGradient")
		if grad ~= nil then
			grad:Destroy()
		end
		return
	end

	local visual = ItemCatalog.GetRarityVisual(item.Rarity)
	local isSelected = selectedUuid == item.Uuid
	widget.ItemLabel.Text = ItemCatalog.GetDisplayName(item.Id)
	widget.ItemLabel.TextColor3 = visual.Color
	widget.Stroke.Color = if isSelected then PALETTE.TextPrimary else visual.Color
	widget.Stroke.Transparency = if isSelected then 0.05 else 0.25
	widget.AccentBar.BackgroundColor3 = visual.Color
	widget.Button.BackgroundColor3 = if isSelected then PALETTE.SurfaceCardSelected else PALETTE.SurfaceCard
	applyRarityGradientOrClear(widget.AccentBar, item.Rarity)
end

local function renderLoadoutPanel()
	local snapshot = currentSnapshot

	for _, slotName in RIG_SLOT_ORDER do
		local widget = rigSlotWidgets[slotName]
		if widget ~= nil then
			local rigUuid = if snapshot ~= nil then snapshot.Loadout.Rig[slotName] else nil
			updateSlotWidget(widget, snapshot, `RIG • {string.upper(slotName)}`, rigUuid, "Empty Rig Slot")
		end
	end

	for slotIndex = 1, Config.CTSlots do
		local widget = ctSlotWidgets[slotIndex]
		if widget ~= nil then
			local ctUuid = if snapshot ~= nil then snapshot.Loadout.CT[tostring(slotIndex)] else nil
			updateSlotWidget(widget, snapshot, `SKILL CARD {slotIndex}`, ctUuid, "Bind at Install Pod")
		end
	end

	if shardSlotWidget ~= nil then
		local shardUuid = if snapshot ~= nil then snapshot.Loadout.Shard else nil
		updateSlotWidget(shardSlotWidget, snapshot, "SHARD • BACK RELIC", shardUuid, "No Active Shard")
	end
end

local function renderItemGrid()
	local scroll = itemScrollFrame
	local emptyLbl = emptyListLabel
	local banner = haulContextBanner
	if scroll == nil or emptyLbl == nil or banner == nil then
		return
	end

	for _, child in scroll:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	local snapshot = currentSnapshot
	local invCount = if snapshot ~= nil then #snapshot.Inventory else 0
	local haulCount = if snapshot ~= nil then #snapshot.Haul else 0

	if tabInventoryButton ~= nil and tabInventoryStroke ~= nil then
		local isInv = activeTab == "Inventory"
		tabInventoryButton.Text = `INVENTORY ({invCount})`
		tabInventoryButton.BackgroundColor3 = if isInv then PALETTE.SurfaceCardSelected else PALETTE.SurfaceSecondary
		tabInventoryButton.TextColor3 = if isInv then PALETTE.AccentCream else PALETTE.TextSecondary
		tabInventoryStroke.Color = if isInv then PALETTE.AccentGold else PALETTE.BorderDim
	end

	if tabHaulButton ~= nil and tabHaulStroke ~= nil then
		local isHaul = activeTab == "Haul"
		tabHaulButton.Text = `HAUL • LOOT TRIP ({haulCount})`
		tabHaulButton.BackgroundColor3 = if isHaul then Color3.fromHex("#3D3120") else PALETTE.SurfaceSecondary
		tabHaulButton.TextColor3 = if isHaul then PALETTE.AccentWarning else PALETTE.TextSecondary
		tabHaulStroke.Color = if isHaul then PALETTE.AccentWarning else PALETTE.BorderDim
	end

	banner.Visible = activeTab == "Haul"

	if snapshot == nil then
		emptyLbl.Visible = true
		emptyLbl.Text = "Opening Hunter Binder..."
		return
	end

	local sourceUuids = if activeTab == "Inventory" then snapshot.Inventory else snapshot.Haul
	if #sourceUuids == 0 then
		emptyLbl.Visible = true
		if activeTab == "Inventory" then
			emptyLbl.Text = "No cards or gear stored in Citadel Inventory."
		else
			emptyLbl.Text = "Haul is empty for this trip.\nLoot gathered in Contested hunting grounds stays here until you return to The Citadel."
		end
		return
	end

	emptyLbl.Visible = false

	for index, uuid in sourceUuids do
		local item = snapshot.Items[uuid]
		if item ~= nil then
			local visual = ItemCatalog.GetRarityVisual(item.Rarity)
			local isSelected = selectedUuid == uuid
			local equippedRig = isRigEquipped(snapshot, uuid)
			local installedSlot = getInstalledCTSlot(snapshot, uuid)
			local isActiveShard = snapshot.Loadout.Shard == uuid

			local card = Instance.new("TextButton")
			card.Name = `Item_{index}_{string.sub(uuid, 1, 6)}`
			card.LayoutOrder = index
			card.AutoButtonColor = false
			card.Text = ""
			card.BackgroundColor3 = if isSelected then PALETTE.SurfaceCardSelected else PALETTE.SurfaceCard
			card.BackgroundTransparency = 0.03
			card.Size = UDim2.new(0.485, 0, 0, 76)
			card.Parent = scroll
			addCorner(card, 6)

			local stroke = addStroke(
				card,
				if isSelected then PALETTE.AccentGold else visual.Color,
				if isSelected then 1.8 else 1.1,
				if isSelected then 0.04 else 0.3
			)

			-- Inner Greed Island card binder pocket frame.
			local innerBorder = Instance.new("Frame")
			innerBorder.Name = "BinderCardFrame"
			innerBorder.BackgroundTransparency = 1
			innerBorder.Position = UDim2.new(0, 4, 0, 4)
			innerBorder.Size = UDim2.new(1, -8, 1, -8)
			innerBorder.Parent = card
			addCorner(innerBorder, 4)
			addStroke(innerBorder, PALETTE.AccentSilver, 1, 0.72)

			local accentStrip = Instance.new("Frame")
			accentStrip.Name = "RarityStrip"
			accentStrip.BorderSizePixel = 0
			accentStrip.BackgroundColor3 = visual.Color
			accentStrip.Size = UDim2.new(0, 4, 1, -14)
			accentStrip.Position = UDim2.new(0, 7, 0, 7)
			accentStrip.Parent = card
			addCorner(accentStrip, 2)
			applyRarityGradientOrClear(accentStrip, item.Rarity)

			local nameLabel = Instance.new("TextLabel")
			nameLabel.BackgroundTransparency = 1
			nameLabel.Position = UDim2.new(0, 17, 0, 8)
			nameLabel.Size = UDim2.new(1, -26, 0, 20)
			nameLabel.Font = Enum.Font.GothamBold
			nameLabel.TextSize = 13
			nameLabel.TextXAlignment = Enum.TextXAlignment.Left
			nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
			nameLabel.TextColor3 = if isSelected then PALETTE.AccentCream else visual.Color
			nameLabel.Text = ItemCatalog.GetDisplayName(item.Id)
			nameLabel.Parent = card

			local subLabel = Instance.new("TextLabel")
			subLabel.BackgroundTransparency = 1
			subLabel.Position = UDim2.new(0, 17, 0, 29)
			subLabel.Size = UDim2.new(1, -26, 0, 16)
			subLabel.Font = Enum.Font.GothamMedium
			subLabel.TextSize = 11
			subLabel.TextXAlignment = Enum.TextXAlignment.Left
			subLabel.TextColor3 = PALETTE.TextSecondary
			local rigSlot = ItemCatalog.GetRigSlot(item.Id)
			local categoryTag = if item.Pillar == "Rig" and rigSlot ~= nil
				then `Rig • {rigSlot}`
				elseif item.Pillar == "CT" then "Skill Card"
				else "Relic Shard"
			subLabel.Text = `{item.Rarity}  |  {categoryTag}  |  {item.Element}`
			subLabel.Parent = card

			local footerLabel = Instance.new("TextLabel")
			footerLabel.BackgroundTransparency = 1
			footerLabel.Position = UDim2.new(0, 17, 0, 48)
			footerLabel.Size = UDim2.new(1, -26, 0, 16)
			footerLabel.Font = Enum.Font.GothamSemibold
			footerLabel.TextSize = 10
			footerLabel.TextXAlignment = Enum.TextXAlignment.Left

			if item.Integrity <= 0 then
				footerLabel.Text = "CORRUPTED (0%)"
				footerLabel.TextColor3 = PALETTE.AccentDanger
			elseif equippedRig then
				footerLabel.Text = `EQUIPPED  •  INT {item.Integrity}%`
				footerLabel.TextColor3 = PALETTE.AccentGold
			elseif installedSlot ~= nil then
				footerLabel.Text = `BOUND [SLOT {installedSlot}]  •  INT {item.Integrity}%`
				footerLabel.TextColor3 = PALETTE.AccentGold
			elseif isActiveShard then
				footerLabel.Text = `ACTIVE SHARD  •  INT {item.Integrity}%`
				footerLabel.TextColor3 = PALETTE.AccentGold
			elseif activeTab == "Haul" then
				footerLabel.Text = `IN HAUL  •  INT {item.Integrity}%`
				footerLabel.TextColor3 = PALETTE.AccentWarning
			elseif item.Pillar == "CT" then
				footerLabel.Text = `POD BIND  •  INT {item.Integrity}%`
				footerLabel.TextColor3 = PALETTE.TextMuted
			else
				footerLabel.Text = `INTEGRITY {item.Integrity}%`
				footerLabel.TextColor3 = PALETTE.TextMuted
			end
			footerLabel.Parent = card

			card.MouseEnter:Connect(function()
				if selectedUuid ~= uuid then
					TweenService:Create(
						card,
						TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{ BackgroundColor3 = PALETTE.SurfaceElevated }
					):Play()
					stroke.Transparency = 0.12
				end
			end)

			card.MouseLeave:Connect(function()
				if selectedUuid ~= uuid then
					TweenService:Create(
						card,
						TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{ BackgroundColor3 = PALETTE.SurfaceCard }
					):Play()
					stroke.Transparency = 0.35
				end
			end)

			card.Activated:Connect(function()
				selectedUuid = uuid
				renderItemGrid()
				renderLoadoutPanel()
				renderDetailPanel()
			end)
		end
	end
end

local function renderHudAndHeader()
	local creds = if currentSnapshot ~= nil then currentSnapshot.Creds else 0
	local haulCount = if currentSnapshot ~= nil then #currentSnapshot.Haul else 0
	local formattedCreds = formatIntegerWithCommas(creds)

	if hudCredsLabel ~= nil then
		hudCredsLabel.Text = `{formattedCreds} Creds`
	end
	if headerCredsLabel ~= nil then
		headerCredsLabel.Text = `CREDS  {formattedCreds}`
	end
	if hudHaulBadge ~= nil then
		hudHaulBadge.Visible = haulCount > 0
		hudHaulBadge.Text = `HAUL {haulCount}`
	end
end

local function renderAll()
	if currentSnapshot ~= nil and selectedUuid ~= nil and currentSnapshot.Items[selectedUuid] == nil then
		selectedUuid = nil
	end
	if currentSnapshot ~= nil and selectedUuid == nil then
		local defaultList = if activeTab == "Inventory" then currentSnapshot.Inventory else currentSnapshot.Haul
		if #defaultList > 0 then
			selectedUuid = defaultList[1]
		end
	end

	renderHudAndHeader()
	renderLoadoutPanel()
	renderItemGrid()
	renderDetailPanel()
end

local function createSlotWidget(parent: Instance, layoutOrder: number): SlotWidget
	local button = Instance.new("TextButton")
	button.LayoutOrder = layoutOrder
	button.AutoButtonColor = false
	button.Text = ""
	button.BackgroundColor3 = PALETTE.SurfaceSecondary
	button.BackgroundTransparency = 0.08
	button.Size = UDim2.new(1, 0, 0, 44)
	button.Parent = parent
	addCorner(button, 6)

	local stroke = addStroke(button, PALETTE.BorderDim, 1, 0.35)

	local accentBar = Instance.new("Frame")
	accentBar.BorderSizePixel = 0
	accentBar.BackgroundColor3 = PALETTE.BorderDim
	accentBar.Position = UDim2.new(0, 4, 0, 6)
	accentBar.Size = UDim2.new(0, 3, 1, -12)
	accentBar.Parent = button
	addCorner(accentBar, 2)

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.Position = UDim2.new(0, 14, 0, 5)
	titleLabel.Size = UDim2.new(1, -20, 0, 14)
	titleLabel.Font = Enum.Font.GothamSemibold
	titleLabel.TextSize = 10
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextColor3 = PALETTE.TextMuted
	titleLabel.Text = "SLOT"
	titleLabel.Parent = button

	local itemLabel = Instance.new("TextLabel")
	itemLabel.BackgroundTransparency = 1
	itemLabel.Position = UDim2.new(0, 14, 0, 20)
	itemLabel.Size = UDim2.new(1, -20, 0, 18)
	itemLabel.Font = Enum.Font.GothamSemibold
	itemLabel.TextSize = 12
	itemLabel.TextXAlignment = Enum.TextXAlignment.Left
	itemLabel.TextTruncate = Enum.TextTruncate.AtEnd
	itemLabel.TextColor3 = PALETTE.TextMuted
	itemLabel.Text = "Empty"
	itemLabel.Parent = button

	local widget: SlotWidget = {
		Button = button,
		TitleLabel = titleLabel,
		ItemLabel = itemLabel,
		Stroke = stroke,
		AccentBar = accentBar,
		BoundUuid = nil,
	}

	button.Activated:Connect(function()
		if widget.BoundUuid ~= nil then
			selectedUuid = widget.BoundUuid
			renderLoadoutPanel()
			renderItemGrid()
			renderDetailPanel()
		end
	end)

	return widget
end

local function buildProceduralUI()
	local localPlayer = Players.LocalPlayer
	if localPlayer == nil then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("AetherInventoryGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "AetherInventoryGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 15
	gui.Parent = playerGui
	screenGui = gui

	-- Persistent compact HUD bar (accessible on both PC and Mobile touch screens).
	local hudCluster = Instance.new("Frame")
	hudCluster.Name = "HudCluster"
	hudCluster.AnchorPoint = Vector2.new(1, 0)
	hudCluster.Position = UDim2.new(1, -14, 0, 12)
	hudCluster.Size = UDim2.new(0, 250, 0, 40)
	hudCluster.BackgroundTransparency = 1
	hudCluster.Parent = gui

	local hudLayout = Instance.new("UIListLayout")
	hudLayout.FillDirection = Enum.FillDirection.Horizontal
	hudLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	hudLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	hudLayout.Padding = UDim.new(0, 8)
	hudLayout.Parent = hudCluster

	local credsPill = Instance.new("Frame")
	credsPill.Name = "CredsPill"
	credsPill.BackgroundColor3 = PALETTE.SurfacePrimary
	credsPill.BackgroundTransparency = 0.08
	credsPill.Size = UDim2.new(0, 118, 0, 36)
	credsPill.LayoutOrder = 1
	credsPill.Parent = hudCluster
	addCorner(credsPill, 8)
	addStroke(credsPill, PALETTE.AccentGold, 1.1, 0.35)

	local credsText = Instance.new("TextLabel")
	credsText.BackgroundTransparency = 1
	credsText.Size = UDim2.new(1, -16, 1, 0)
	credsText.Position = UDim2.new(0, 8, 0, 0)
	credsText.Font = Enum.Font.GothamBold
	credsText.TextSize = 12
	credsText.TextColor3 = PALETTE.AccentGold
	credsText.TextXAlignment = Enum.TextXAlignment.Center
	credsText.Text = "0 Creds"
	credsText.Parent = credsPill
	hudCredsLabel = credsText

	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Name = "ToggleInventoryButton"
	toggleBtn.LayoutOrder = 2
	toggleBtn.AutoButtonColor = true
	toggleBtn.BackgroundColor3 = PALETTE.SurfacePrimary
	toggleBtn.BackgroundTransparency = 0.06
	toggleBtn.Size = UDim2.new(0, 120, 0, 36)
	toggleBtn.Font = Enum.Font.GothamBold
	toggleBtn.TextSize = 12
	toggleBtn.TextColor3 = PALETTE.AccentCream
	toggleBtn.Text = "BINDER [TAB]"
	toggleBtn.Parent = hudCluster
	addCorner(toggleBtn, 8)
	addStroke(toggleBtn, PALETTE.AccentGold, 1.2, 0.25)
	hudToggleButton = toggleBtn

	local haulBadge = Instance.new("TextLabel")
	haulBadge.Name = "HaulBadge"
	haulBadge.Visible = false
	haulBadge.AnchorPoint = Vector2.new(1, 0)
	haulBadge.Position = UDim2.new(1, 4, 0, -8)
	haulBadge.Size = UDim2.new(0, 58, 0, 16)
	haulBadge.BackgroundColor3 = Color3.fromHex("#3D2E18")
	haulBadge.Font = Enum.Font.GothamBold
	haulBadge.TextSize = 10
	haulBadge.TextColor3 = PALETTE.AccentWarning
	haulBadge.Text = "HAUL 0"
	haulBadge.Parent = toggleBtn
	addCorner(haulBadge, 4)
	addStroke(haulBadge, PALETTE.AccentWarning, 1, 0.2)
	hudHaulBadge = haulBadge

	toggleBtn.Activated:Connect(function()
		InventoryUIController:Toggle()
	end)

	-- Dim ambient backdrop when modal is open.
	local backdrop = Instance.new("Frame")
	backdrop.Name = "AmbientBackdrop"
	backdrop.Visible = false
	backdrop.BackgroundColor3 = PALETTE.Backdrop
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.Parent = gui
	backdropFrame = backdrop

	-- Main Clean HxH Card Binder modal window (PC + Mobile responsive).
	local window = Instance.new("Frame")
	window.Name = "InventoryWindow"
	window.Visible = false
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.52)
	window.Size = UDim2.fromScale(0.88, 0.82)
	window.BackgroundColor3 = PALETTE.SurfacePrimary
	window.BackgroundTransparency = 0.03
	window.Parent = gui
	addCorner(window, 10)
	addStroke(window, PALETTE.AccentGold, 1.4, 0.25)
	mainWindow = window

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(540, 340)
	sizeConstraint.MaxSize = Vector2.new(980, 600)
	sizeConstraint.Parent = window

	local scale = Instance.new("UIScale")
	scale.Scale = 0.95
	scale.Parent = window
	windowScale = scale

	-- Top Binder header bar.
	local header = Instance.new("Frame")
	header.Name = "Header"
	header.BackgroundColor3 = Color3.fromHex("#2C2925")
	header.BackgroundTransparency = 0.08
	header.Size = UDim2.new(1, 0, 0, 48)
	header.BorderSizePixel = 0
	header.Parent = window
	addCorner(header, 10)

	local headerAccentLine = Instance.new("Frame")
	headerAccentLine.BorderSizePixel = 0
	headerAccentLine.BackgroundColor3 = PALETTE.AccentGold
	headerAccentLine.BackgroundTransparency = 0.35
	headerAccentLine.Position = UDim2.new(0, 14, 1, -2)
	headerAccentLine.Size = UDim2.new(1, -28, 0, 2)
	headerAccentLine.Parent = header

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.Position = UDim2.new(0, 18, 0, 6)
	titleLabel.Size = UDim2.new(0.5, 0, 0, 20)
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextSize = 15
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextColor3 = PALETTE.AccentCream
	titleLabel.Text = "HUNTER BINDER & PACK"
	titleLabel.Parent = header

	local subtitleLabel = Instance.new("TextLabel")
	subtitleLabel.BackgroundTransparency = 1
	subtitleLabel.Position = UDim2.new(0, 18, 0, 26)
	subtitleLabel.Size = UDim2.new(0.55, 0, 0, 14)
	subtitleLabel.Font = Enum.Font.GothamMedium
	subtitleLabel.TextSize = 11
	subtitleLabel.TextXAlignment = Enum.TextXAlignment.Left
	subtitleLabel.TextColor3 = PALETTE.TextSecondary
	subtitleLabel.Text = "HUNTER GEAR  •  SKILL CARDS  •  LOOT TRIP HAUL"
	subtitleLabel.Parent = header

	local headerCreds = Instance.new("TextLabel")
	headerCreds.BackgroundTransparency = 1
	headerCreds.AnchorPoint = Vector2.new(1, 0.5)
	headerCreds.Position = UDim2.new(1, -56, 0.5, 0)
	headerCreds.Size = UDim2.new(0, 180, 0, 26)
	headerCreds.Font = Enum.Font.GothamBold
	headerCreds.TextSize = 14
	headerCreds.TextXAlignment = Enum.TextXAlignment.Right
	headerCreds.TextColor3 = PALETTE.AccentGold
	headerCreds.Text = "CREDS  0"
	headerCreds.Parent = header
	headerCredsLabel = headerCreds

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -12, 0.5, 0)
	closeBtn.Size = UDim2.new(0, 32, 0, 32)
	closeBtn.BackgroundColor3 = PALETTE.SurfaceCard
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextSize = 14
	closeBtn.TextColor3 = PALETTE.TextSecondary
	closeBtn.Text = "X"
	closeBtn.Parent = header
	addCorner(closeBtn, 6)
	addStroke(closeBtn, PALETTE.BorderDim, 1, 0.3)

	closeBtn.Activated:Connect(function()
		InventoryUIController:Close()
	end)

	-- 3-column body container: Left = Loadout, Center = Inventory / Haul Grid, Right = Item Inspector.
	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.Position = UDim2.new(0, 12, 0, 56)
	body.Size = UDim2.new(1, -24, 1, -68)
	body.Parent = window

	-- LEFT COLUMN: Active Loadout (Rig, CT slots from Config.CTSlots, Shard).
	local loadoutCol = Instance.new("ScrollingFrame")
	loadoutCol.Name = "LoadoutColumn"
	loadoutCol.Position = UDim2.new(0, 0, 0, 0)
	loadoutCol.Size = UDim2.new(0.25, -8, 1, 0)
	loadoutCol.BackgroundColor3 = PALETTE.SurfaceSecondary
	loadoutCol.BackgroundTransparency = 0.25
	loadoutCol.BorderSizePixel = 0
	loadoutCol.ScrollBarThickness = 3
	loadoutCol.ScrollBarImageColor3 = PALETTE.BorderSubtle
	loadoutCol.AutomaticCanvasSize = Enum.AutomaticSize.Y
	loadoutCol.CanvasSize = UDim2.new(0, 0, 0, 0)
	loadoutCol.Parent = body
	addCorner(loadoutCol, 8)
	addStroke(loadoutCol, PALETTE.BorderDim, 1, 0.35)
	addPadding(loadoutCol, 10, 10, 10, 10)

	local loadoutLayout = Instance.new("UIListLayout")
	loadoutLayout.SortOrder = Enum.SortOrder.LayoutOrder
	loadoutLayout.Padding = UDim.new(0, 6)
	loadoutLayout.Parent = loadoutCol

	local loadoutHeader = Instance.new("TextLabel")
	loadoutHeader.LayoutOrder = 1
	loadoutHeader.BackgroundTransparency = 1
	loadoutHeader.Size = UDim2.new(1, 0, 0, 18)
	loadoutHeader.Font = Enum.Font.GothamBold
	loadoutHeader.TextSize = 12
	loadoutHeader.TextXAlignment = Enum.TextXAlignment.Left
	loadoutHeader.TextColor3 = PALETTE.AccentCream
	loadoutHeader.Text = "HUNTER GEAR (RIG)"
	loadoutHeader.Parent = loadoutCol

	local orderCounter = 2
	for _, slotName in RIG_SLOT_ORDER do
		rigSlotWidgets[slotName] = createSlotWidget(loadoutCol, orderCounter)
		orderCounter += 1
	end

	local ctSectionLabel = Instance.new("TextLabel")
	ctSectionLabel.LayoutOrder = orderCounter
	orderCounter += 1
	ctSectionLabel.BackgroundTransparency = 1
	ctSectionLabel.Size = UDim2.new(1, 0, 0, 18)
	ctSectionLabel.Font = Enum.Font.GothamBold
	ctSectionLabel.TextSize = 11
	ctSectionLabel.TextXAlignment = Enum.TextXAlignment.Left
	ctSectionLabel.TextColor3 = PALETTE.AccentGold
	ctSectionLabel.Text = `ACTIVE SKILL CARDS ({Config.CTSlots})`
	ctSectionLabel.Parent = loadoutCol

	for slotIndex = 1, Config.CTSlots do
		ctSlotWidgets[slotIndex] = createSlotWidget(loadoutCol, orderCounter)
		orderCounter += 1
	end

	local shardSectionLabel = Instance.new("TextLabel")
	shardSectionLabel.LayoutOrder = orderCounter
	orderCounter += 1
	shardSectionLabel.BackgroundTransparency = 1
	shardSectionLabel.Size = UDim2.new(1, 0, 0, 18)
	shardSectionLabel.Font = Enum.Font.GothamBold
	shardSectionLabel.TextSize = 11
	shardSectionLabel.TextXAlignment = Enum.TextXAlignment.Left
	shardSectionLabel.TextColor3 = PALETTE.AccentSilver
	shardSectionLabel.Text = "RELIC SHARD"
	shardSectionLabel.Parent = loadoutCol

	shardSlotWidget = createSlotWidget(loadoutCol, orderCounter)

	-- CENTER COLUMN: Inventory & Haul tabs + scrollable item cards.
	local centerCol = Instance.new("Frame")
	centerCol.Name = "ItemsColumn"
	centerCol.Position = UDim2.new(0.25, 4, 0, 0)
	centerCol.Size = UDim2.new(0.44, -8, 1, 0)
	centerCol.BackgroundColor3 = PALETTE.SurfaceSecondary
	centerCol.BackgroundTransparency = 0.25
	centerCol.Parent = body
	addCorner(centerCol, 8)
	addStroke(centerCol, PALETTE.BorderDim, 1, 0.35)

	local tabRow = Instance.new("Frame")
	tabRow.Name = "TabRow"
	tabRow.BackgroundTransparency = 1
	tabRow.Position = UDim2.new(0, 10, 0, 10)
	tabRow.Size = UDim2.new(1, -20, 0, 34)
	tabRow.Parent = centerCol

	local invTabBtn = Instance.new("TextButton")
	invTabBtn.Name = "InventoryTab"
	invTabBtn.AutoButtonColor = false
	invTabBtn.Position = UDim2.new(0, 0, 0, 0)
	invTabBtn.Size = UDim2.new(0.49, 0, 1, 0)
	invTabBtn.BackgroundColor3 = PALETTE.SurfaceCardSelected
	invTabBtn.Font = Enum.Font.GothamBold
	invTabBtn.TextSize = 12
	invTabBtn.TextColor3 = PALETTE.AccentCream
	invTabBtn.Text = "INVENTORY (0)"
	invTabBtn.Parent = tabRow
	addCorner(invTabBtn, 6)
	tabInventoryStroke = addStroke(invTabBtn, PALETTE.AccentGold, 1.1, 0.2)
	tabInventoryButton = invTabBtn

	local haulTabBtn = Instance.new("TextButton")
	haulTabBtn.Name = "HaulTab"
	haulTabBtn.AutoButtonColor = false
	haulTabBtn.Position = UDim2.new(0.51, 0, 0, 0)
	haulTabBtn.Size = UDim2.new(0.49, 0, 1, 0)
	haulTabBtn.BackgroundColor3 = PALETTE.SurfaceSecondary
	haulTabBtn.Font = Enum.Font.GothamBold
	haulTabBtn.TextSize = 12
	haulTabBtn.TextColor3 = PALETTE.TextSecondary
	haulTabBtn.Text = "HAUL • LOOT TRIP (0)"
	haulTabBtn.Parent = tabRow
	addCorner(haulTabBtn, 6)
	tabHaulStroke = addStroke(haulTabBtn, PALETTE.BorderDim, 1, 0.2)
	tabHaulButton = haulTabBtn

	invTabBtn.Activated:Connect(function()
		if activeTab ~= "Inventory" then
			activeTab = "Inventory"
			if currentSnapshot ~= nil and #currentSnapshot.Inventory > 0 then
				selectedUuid = currentSnapshot.Inventory[1]
			end
			renderAll()
		end
	end)

	haulTabBtn.Activated:Connect(function()
		if activeTab ~= "Haul" then
			activeTab = "Haul"
			if currentSnapshot ~= nil and #currentSnapshot.Haul > 0 then
				selectedUuid = currentSnapshot.Haul[1]
			end
			renderAll()
		end
	end)

	local banner = Instance.new("Frame")
	banner.Name = "HaulBanner"
	banner.Visible = false
	banner.Position = UDim2.new(0, 10, 0, 50)
	banner.Size = UDim2.new(1, -20, 0, 28)
	banner.BackgroundColor3 = Color3.fromHex("#3B2E1D")
	banner.Parent = centerCol
	addCorner(banner, 6)
	addStroke(banner, PALETTE.AccentWarning, 1, 0.35)
	haulContextBanner = banner

	local bannerText = Instance.new("TextLabel")
	bannerText.BackgroundTransparency = 1
	bannerText.Position = UDim2.new(0, 10, 0, 0)
	bannerText.Size = UDim2.new(1, -20, 1, 0)
	bannerText.Font = Enum.Font.GothamSemibold
	bannerText.TextSize = 11
	bannerText.TextXAlignment = Enum.TextXAlignment.Left
	bannerText.TextColor3 = PALETTE.AccentWarning
	bannerText.Text = "LOOT TRIP HAUL: Drops into a Loot Crate on death. Return to Citadel or call Extract Beacon."
	bannerText.TextTruncate = Enum.TextTruncate.AtEnd
	bannerText.Parent = banner

	local gridContainer = Instance.new("ScrollingFrame")
	gridContainer.Name = "ItemScroll"
	gridContainer.Position = UDim2.new(0, 10, 0, 52)
	gridContainer.Size = UDim2.new(1, -20, 1, -62)
	gridContainer.BackgroundTransparency = 1
	gridContainer.BorderSizePixel = 0
	gridContainer.ScrollBarThickness = 4
	gridContainer.ScrollBarImageColor3 = PALETTE.BorderSubtle
	gridContainer.AutomaticCanvasSize = Enum.AutomaticSize.Y
	gridContainer.CanvasSize = UDim2.new(0, 0, 0, 0)
	gridContainer.Parent = centerCol
	addPadding(gridContainer, 4, 8, 2, 6)
	itemScrollFrame = gridContainer

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.new(0.485, 0, 0, 76)
	gridLayout.CellPadding = UDim2.new(0.03, 0, 0, 8)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = gridContainer

	banner:GetPropertyChangedSignal("Visible"):Connect(function()
		if banner.Visible then
			gridContainer.Position = UDim2.new(0, 10, 0, 84)
			gridContainer.Size = UDim2.new(1, -20, 1, -94)
		else
			gridContainer.Position = UDim2.new(0, 10, 0, 52)
			gridContainer.Size = UDim2.new(1, -20, 1, -62)
		end
	end)

	local emptyLabel = Instance.new("TextLabel")
	emptyLabel.Name = "EmptyState"
	emptyLabel.Visible = false
	emptyLabel.BackgroundTransparency = 1
	emptyLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	emptyLabel.Position = UDim2.fromScale(0.5, 0.55)
	emptyLabel.Size = UDim2.new(0.85, 0, 0, 60)
	emptyLabel.Font = Enum.Font.GothamMedium
	emptyLabel.TextSize = 13
	emptyLabel.TextWrapped = true
	emptyLabel.TextColor3 = PALETTE.TextMuted
	emptyLabel.Text = "No items."
	emptyLabel.Parent = centerCol
	emptyListLabel = emptyLabel

	-- RIGHT COLUMN: Item Detail Inspector & Equip / Install Pod Controls.
	local detailCol = Instance.new("Frame")
	detailCol.Name = "DetailColumn"
	detailCol.Position = UDim2.new(0.69, 4, 0, 0)
	detailCol.Size = UDim2.new(0.31, -4, 1, 0)
	detailCol.BackgroundColor3 = PALETTE.SurfaceSecondary
	detailCol.BackgroundTransparency = 0.18
	detailCol.Parent = body
	addCorner(detailCol, 8)
	detailAccentStroke = addStroke(detailCol, PALETTE.BorderDim, 1.2, 0.3)

	local topAccent = Instance.new("Frame")
	topAccent.Name = "RarityTopBar"
	topAccent.BorderSizePixel = 0
	topAccent.BackgroundColor3 = PALETTE.BorderDim
	topAccent.Position = UDim2.new(0, 12, 0, 10)
	topAccent.Size = UDim2.new(1, -24, 0, 3)
	topAccent.Parent = detailCol
	addCorner(topAccent, 2)
	detailAccentBar = topAccent

	local dTitle = Instance.new("TextLabel")
	dTitle.BackgroundTransparency = 1
	dTitle.Position = UDim2.new(0, 14, 0, 20)
	dTitle.Size = UDim2.new(1, -28, 0, 24)
	dTitle.Font = Enum.Font.GothamBold
	dTitle.TextSize = 16
	dTitle.TextXAlignment = Enum.TextXAlignment.Left
	dTitle.TextTruncate = Enum.TextTruncate.AtEnd
	dTitle.TextColor3 = PALETTE.TextPrimary
	dTitle.Text = "Select an Item"
	dTitle.Parent = detailCol
	detailTitleLabel = dTitle

	local dMeta = Instance.new("TextLabel")
	dMeta.BackgroundTransparency = 1
	dMeta.Position = UDim2.new(0, 14, 0, 44)
	dMeta.Size = UDim2.new(1, -28, 0, 16)
	dMeta.Font = Enum.Font.GothamMedium
	dMeta.TextSize = 12
	dMeta.TextXAlignment = Enum.TextXAlignment.Left
	dMeta.TextColor3 = PALETTE.TextSecondary
	dMeta.Text = ""
	dMeta.Parent = detailCol
	detailMetaLabel = dMeta

	local dLoc = Instance.new("TextLabel")
	dLoc.BackgroundTransparency = 1
	dLoc.Position = UDim2.new(0, 14, 0, 62)
	dLoc.Size = UDim2.new(1, -28, 0, 16)
	dLoc.Font = Enum.Font.GothamSemibold
	dLoc.TextSize = 11
	dLoc.TextXAlignment = Enum.TextXAlignment.Left
	dLoc.TextTruncate = Enum.TextTruncate.AtEnd
	dLoc.TextColor3 = PALETTE.TextMuted
	dLoc.Text = ""
	dLoc.Parent = detailCol
	detailLocationLabel = dLoc

	local dDesc = Instance.new("TextLabel")
	dDesc.BackgroundTransparency = 1
	dDesc.Position = UDim2.new(0, 14, 0, 86)
	dDesc.Size = UDim2.new(1, -28, 0, 64)
	dDesc.Font = Enum.Font.Gotham
	dDesc.TextSize = 12
	dDesc.TextWrapped = true
	dDesc.TextXAlignment = Enum.TextXAlignment.Left
	dDesc.TextYAlignment = Enum.TextYAlignment.Top
	dDesc.TextColor3 = PALETTE.TextPrimary
	dDesc.Text = ""
	dDesc.Parent = detailCol
	detailDescLabel = dDesc

	local dIntLabel = Instance.new("TextLabel")
	dIntLabel.BackgroundTransparency = 1
	dIntLabel.Position = UDim2.new(0, 14, 0, 156)
	dIntLabel.Size = UDim2.new(1, -28, 0, 16)
	dIntLabel.Font = Enum.Font.GothamSemibold
	dIntLabel.TextSize = 11
	dIntLabel.TextXAlignment = Enum.TextXAlignment.Left
	dIntLabel.TextColor3 = PALETTE.TextSecondary
	dIntLabel.Text = "INTEGRITY  -- / --"
	dIntLabel.Parent = detailCol
	detailIntegrityLabel = dIntLabel

	local intBarTrack = Instance.new("Frame")
	intBarTrack.Position = UDim2.new(0, 14, 0, 176)
	intBarTrack.Size = UDim2.new(1, -28, 0, 7)
	intBarTrack.BackgroundColor3 = PALETTE.Backdrop
	intBarTrack.BorderSizePixel = 0
	intBarTrack.Parent = detailCol
	addCorner(intBarTrack, 4)

	local intBarFill = Instance.new("Frame")
	intBarFill.Size = UDim2.new(0, 0, 1, 0)
	intBarFill.BackgroundColor3 = PALETTE.AccentHealthy
	intBarFill.BorderSizePixel = 0
	intBarFill.Parent = intBarTrack
	addCorner(intBarFill, 4)
	detailIntegrityFill = intBarFill

	local dStats = Instance.new("TextLabel")
	dStats.BackgroundTransparency = 1
	dStats.Position = UDim2.new(0, 14, 0, 194)
	dStats.Size = UDim2.new(1, -28, 0, 72)
	dStats.Font = Enum.Font.GothamMedium
	dStats.TextSize = 12
	dStats.TextWrapped = true
	dStats.TextXAlignment = Enum.TextXAlignment.Left
	dStats.TextYAlignment = Enum.TextYAlignment.Top
	dStats.TextColor3 = PALETTE.TextSecondary
	dStats.Text = ""
	dStats.Parent = detailCol
	detailStatsLabel = dStats

	local dFlags = Instance.new("TextLabel")
	dFlags.BackgroundTransparency = 1
	dFlags.Position = UDim2.new(0, 14, 0, 270)
	dFlags.Size = UDim2.new(1, -28, 0, 18)
	dFlags.Font = Enum.Font.GothamMedium
	dFlags.TextSize = 11
	dFlags.TextXAlignment = Enum.TextXAlignment.Left
	dFlags.TextTruncate = Enum.TextTruncate.AtEnd
	dFlags.TextColor3 = PALETTE.TextMuted
	dFlags.Text = ""
	dFlags.Parent = detailCol
	detailFlagsLabel = dFlags

	local equipBtn = Instance.new("TextButton")
	equipBtn.Name = "EquipRigAction"
	equipBtn.Visible = false
	equipBtn.AnchorPoint = Vector2.new(0.5, 1)
	equipBtn.Position = UDim2.new(0.5, 0, 1, -14)
	equipBtn.Size = UDim2.new(1, -28, 0, 40)
	equipBtn.BackgroundColor3 = Color3.fromHex("#3D3422")
	equipBtn.Font = Enum.Font.GothamBold
	equipBtn.TextSize = 13
	equipBtn.TextColor3 = PALETTE.AccentCream
	equipBtn.Text = "EQUIP HUNTER RIG"
	equipBtn.Parent = detailCol
	addCorner(equipBtn, 7)
	equipActionStroke = addStroke(equipBtn, PALETTE.AccentGold, 1.3, 0.15)
	equipActionButton = equipBtn

	equipBtn.Activated:Connect(function()
		local snapshot = currentSnapshot
		local uuid = selectedUuid
		if snapshot == nil or uuid == nil then
			return
		end
		local item = snapshot.Items[uuid]
		if item == nil or item.Pillar ~= Enums.Pillar.Rig then
			return
		end
		if isUuidInList(snapshot.Haul, uuid) then
			return
		end

		local alreadyEquipped = isRigEquipped(snapshot, uuid)
		if item.Integrity <= 0 and not alreadyEquipped then
			return
		end

		-- Send pure UUID intent to Server; Server validates ownership, Integrity, and slot atomically.
		ProfileController:RequestEquipRig(uuid)
	end)

	local podFrame = Instance.new("Frame")
	podFrame.Name = "InstallPodNotice"
	podFrame.Visible = false
	podFrame.AnchorPoint = Vector2.new(0.5, 1)
	podFrame.Position = UDim2.new(0.5, 0, 1, -14)
	podFrame.Size = UDim2.new(1, -28, 0, 58)
	podFrame.BackgroundColor3 = Color3.fromHex("#363129")
	podFrame.Parent = detailCol
	addCorner(podFrame, 7)
	addStroke(podFrame, PALETTE.AccentGold, 1, 0.35)
	podNoticeFrame = podFrame

	local podText = Instance.new("TextLabel")
	podText.BackgroundTransparency = 1
	podText.Position = UDim2.new(0, 10, 0, 6)
	podText.Size = UDim2.new(1, -20, 1, -12)
	podText.Font = Enum.Font.GothamMedium
	podText.TextSize = 11
	podText.TextWrapped = true
	podText.TextXAlignment = Enum.TextXAlignment.Left
	podText.TextYAlignment = Enum.TextYAlignment.Center
	podText.TextColor3 = PALETTE.AccentCream
	podText.Text = "INSTALL POD ONLY"
	podText.Parent = podFrame
	podNoticeLabel = podText
end

function InventoryUIController:IsOpen(): boolean
	return isOpen
end

function InventoryUIController:Open()
	if isOpen then
		return
	end
	local window = mainWindow
	local backdrop = backdropFrame
	local scale = windowScale
	if window == nil or backdrop == nil or scale == nil then
		return
	end

	isOpen = true
	cancelActiveTweens()

	if hudToggleButton ~= nil then
		hudToggleButton.Text = "CLOSE [TAB]"
	end

	backdrop.Visible = true
	window.Visible = true
	window.Position = UDim2.fromScale(0.5, 0.53)
	scale.Scale = 0.95

	renderAll()

	local tweenInfo = TweenInfo.new(Config.UI.TweenOpenSeconds, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local backdropTween = TweenService:Create(backdrop, tweenInfo, { BackgroundTransparency = 0.42 })
	local windowTween = TweenService:Create(window, tweenInfo, {
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 0.05,
	})
	local scaleTween = TweenService:Create(scale, tweenInfo, { Scale = 1 })

	table.insert(activeTweens, backdropTween)
	table.insert(activeTweens, windowTween)
	table.insert(activeTweens, scaleTween)

	backdropTween:Play()
	windowTween:Play()
	scaleTween:Play()
end

function InventoryUIController:Close()
	if not isOpen then
		return
	end
	local window = mainWindow
	local backdrop = backdropFrame
	local scale = windowScale
	if window == nil or backdrop == nil or scale == nil then
		return
	end

	isOpen = false
	cancelActiveTweens()

	if hudToggleButton ~= nil then
		hudToggleButton.Text = "BINDER [TAB]"
	end

	local tweenInfo = TweenInfo.new(Config.UI.TweenCloseSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local backdropTween = TweenService:Create(backdrop, tweenInfo, { BackgroundTransparency = 1 })
	local windowTween = TweenService:Create(window, tweenInfo, {
		Position = UDim2.fromScale(0.5, 0.52),
		BackgroundTransparency = 0.35,
	})
	local scaleTween = TweenService:Create(scale, tweenInfo, { Scale = 0.95 })

	table.insert(activeTweens, backdropTween)
	table.insert(activeTweens, windowTween)
	table.insert(activeTweens, scaleTween)

	windowTween.Completed:Connect(function(playbackState: Enum.PlaybackState)
		if playbackState == Enum.PlaybackState.Completed and not isOpen then
			window.Visible = false
			backdrop.Visible = false
		end
	end)

	backdropTween:Play()
	windowTween:Play()
	scaleTween:Play()
end

function InventoryUIController:Toggle()
	if isOpen then
		self:Close()
	else
		self:Open()
	end
end

function InventoryUIController:Init(_controllers: { [string]: any })
	buildProceduralUI()
end

function InventoryUIController:Start()
	if isStarted then
		return
	end
	isStarted = true

	ProfileController:OnProfileUpdated(function(snapshot: ProfileSnapshot)
		currentSnapshot = snapshot
		renderAll()
	end)

	renderAll()
end

return InventoryUIController
