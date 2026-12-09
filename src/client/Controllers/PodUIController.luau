--!strict
-- Procedural Clean HxH Adventure / Greed Island Card Binder UI for Citadel `InstallPod` pedestals (Fase 5):
--   * Opens when the local Hunter triggers an `InstallPod` ProximityPrompt (`PodId` attribute).
--   * Left Page: Active Skill Card Deck slots (`1..Config.CTSlots`), Integrity bar, Corrupted status, and `UninstallCT(podId, slotIndex)` button.
--   * Right Page: Citadel Inventory Skill Cards (`Pillar == "CT"`), Integrity check (blocks `Corrupted` / `Integrity <= 0`), and `InstallCT(podId, itemUuid, slotIndex)` button.
--   * Syncs live with `PodState(podId, state)` ritual feedback ("Idle", "Installing", "Installed", "Uninstalling", "Uninstalled") and `ProfileController`.
--   * Auto-closes when leaving pedestal range, opening another window, or losing character health.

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

export type Rarity = ItemTypes.Rarity
export type Element = ItemTypes.Element
export type ItemInstance = ItemTypes.ItemInstance
export type ProfileSnapshot = ItemTypes.ProfileSnapshot
export type PodStateName = "Idle" | "Installing" | "Installed" | "Uninstalling" | "Uninstalled"

type ClosableUI = {
	IsOpen: (self: any) -> boolean,
	Close: (self: any) -> (),
}

type SlotCardWidget = {
	RootButton: TextButton,
	OuterStroke: UIStroke,
	RarityStripe: Frame,
	SlotBadgeLabel: TextLabel,
	NameLabel: TextLabel,
	MetaLabel: TextLabel,
	IntegrityFill: Frame,
	IntegrityText: TextLabel,
	UninstallButton: TextButton,
	UninstallStroke: UIStroke,
}

type AnimatedGradientPair = {
	Rarity: Rarity,
	StripeGradient: UIGradient,
	TitleGradient: UIGradient,
}

export type RitualCardContext = {
	PodId: string,
	Action: "Install" | "Uninstall",
	ItemUuid: string?,
	ItemId: string?,
	Element: Element,
	Rarity: Rarity,
	SlotIndex: number?,
	RequestedAt: number,
}

local VALID_POD_STATES: { [string]: PodStateName } = {
	Idle = "Idle",
	Installing = "Installing",
	Installed = "Installed",
	Uninstalling = "Uninstalling",
	Uninstalled = "Uninstalled",
}

local PALETTE = {
	Backdrop = Color3.fromHex("#161412"),
	BinderLeather = Color3.fromHex("#2A221B"),
	BinderEmerald = Color3.fromHex("#1E382D"),
	SurfacePrimary = Color3.fromHex("#252830"),
	SurfaceHeader = Color3.fromHex("#2C2721"),
	SurfacePage = Color3.fromHex("#2E323D"),
	SurfaceCard = Color3.fromHex("#363B48"),
	SurfaceCardSelected = Color3.fromHex("#474031"),
	SurfaceElevated = Color3.fromHex("#414757"),
	SurfaceButtonGold = Color3.fromHex("#3F3523"),
	SurfaceButtonGoldHover = Color3.fromHex("#52452D"),
	SurfaceButtonRed = Color3.fromHex("#45272C"),
	SurfaceButtonRedHover = Color3.fromHex("#593138"),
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
	AccentAzure = Color3.fromHex("#70DEF2"),
	AccentWarning = Color3.fromHex("#E69F3B"),
	AccentDanger = Color3.fromHex("#D94B5A"),
}

local PodUIController = {}

local localPlayer = Players.LocalPlayer
local installCTRemote: RemoteEvent? = nil
local uninstallCTRemote: RemoteEvent? = nil
local podStateRemote: RemoteEvent? = nil

local peerWindows: { ClosableUI } = {}

local screenGui: ScreenGui? = nil
local backdropFrame: Frame? = nil
local mainWindow: Frame? = nil
local windowScale: UIScale? = nil

local headerSubtitleLabel: TextLabel? = nil
local podStatusPill: Frame? = nil
local podStatusStroke: UIStroke? = nil
local podStatusLabel: TextLabel? = nil
local ritualBannerFrame: Frame? = nil
local ritualBannerStroke: UIStroke? = nil
local ritualBannerLabel: TextLabel? = nil
local ritualProgressFill: Frame? = nil

local leftDeckSummaryLabel: TextLabel? = nil
local slotWidgets: { [number]: SlotCardWidget } = {}

local rightHeaderTitleLabel: TextLabel? = nil
local rightSubHintLabel: TextLabel? = nil
local ctInventoryScroll: ScrollingFrame? = nil
local emptyCTNoticeLabel: TextLabel? = nil
local footerStatusLabel: TextLabel? = nil

local currentSnapshot: ProfileSnapshot? = nil
local podStatesById: { [string]: PodStateName } = {}
local podRitualStartedAt: { [string]: number } = {}
local podRitualDuration: { [string]: number } = {}

local activePodModel: Model? = nil
local activePodId: string? = nil
local activePodConnections: { RBXScriptConnection } = {}
local selectedSlotIndex: number = 1
local selectedCardUuid: string? = nil
local lastActionSentAt = 0

local animatedGradients: { AnimatedGradientPair } = {}
local ritualContextByPodId: { [string]: RitualCardContext } = {}
local isCinematicPeek = false
local isOpen = false
local openAnimToken = 0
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

local function clearPodConnections()
	for _, conn in activePodConnections do
		conn:Disconnect()
	end
	table.clear(activePodConnections)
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

local function getPodAnchorPosition(podModel: Model): Vector3?
	local standPoint = podModel:FindFirstChild("StandPoint", true)
	if standPoint ~= nil and standPoint:IsA("BasePart") then
		return standPoint.Position
	end
	local interactPart = podModel:FindFirstChild("InteractPart", true)
	if interactPart ~= nil and interactPart:IsA("BasePart") then
		return interactPart.Position
	end
	if podModel.PrimaryPart ~= nil then
		return podModel.PrimaryPart.Position
	end
	return podModel:GetPivot().Position
end

local function resolveInstallPodFromPrompt(prompt: ProximityPrompt): (Model?, string?)
	local current: Instance? = prompt.Parent
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") then
			local podIdAttr = current:GetAttribute("PodId")
			if current.Name == "InstallPod" and type(podIdAttr) == "string" and podIdAttr ~= "" then
				return current, podIdAttr
			end
		end
		current = current.Parent
	end
	return nil, nil
end

local function getInstalledSlotMap(snapshot: ProfileSnapshot): { [string]: number }
	local map: { [string]: number } = {}
	for slotIndex = 1, Config.CTSlots do
		local installedUuid = snapshot.Loadout.CT[tostring(slotIndex)]
		if type(installedUuid) == "string" and installedUuid ~= "" then
			map[installedUuid] = slotIndex
		end
	end
	return map
end

local function getCurrentPodState(): PodStateName
	local podId = activePodId
	if podId == nil then
		return "Idle"
	end
	local tracked = podStatesById[podId]
	if tracked ~= nil then
		return tracked
	end
	local model = activePodModel
	if model ~= nil then
		local attr = model:GetAttribute("PodState")
		if type(attr) == "string" and VALID_POD_STATES[attr] ~= nil then
			return VALID_POD_STATES[attr]
		end
	end
	return "Idle"
end

local function isPodBusyState(state: PodStateName): boolean
	return state == "Installing" or state == "Uninstalling"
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

local renderBinderUI: () -> ()

function PodUIController:SelectSlot(slotIndex: number)
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return
	end
	selectedSlotIndex = slotIndex
	renderBinderUI()
end

function PodUIController:RequestInstallCT(itemUuid: string)
	local podId = activePodId
	local snapshot = currentSnapshot
	if not isOpen or podId == nil or snapshot == nil then
		return
	end

	local podState = getCurrentPodState()
	if isPodBusyState(podState) then
		setFooterMessage("Card Binder Pedestal is currently performing a spell ritual — wait a moment.", PALETTE.AccentWarning)
		return
	end

	local now = os.clock()
	if (now - lastActionSentAt) < Config.RateLimits.InstallCTSeconds then
		return
	end

	local slotIndex = selectedSlotIndex
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return
	end

	if snapshot.Loadout.CT[tostring(slotIndex)] ~= nil then
		setFooterMessage(
			`Card Slot {slotIndex} is occupied — press UNBIND on Slot {slotIndex} first or pick an empty slot.`,
			PALETTE.AccentWarning
		)
		return
	end

	local item = snapshot.Items[itemUuid]
	if item == nil or item.Pillar ~= "CT" then
		return
	end

	if table.find(snapshot.Inventory, itemUuid) == nil then
		setFooterMessage("Only Skill Cards stored in Citadel Inventory can be bound at an Install Pod.", PALETTE.AccentWarning)
		return
	end

	if item.Integrity <= 0 then
		setFooterMessage(
			"CORRUPTED SKILL CARD (0% Integrity) — Repair at Hunter Craftsman Master Zepile before binding!",
			PALETTE.AccentDanger
		)
		return
	end

	local installedMap = getInstalledSlotMap(snapshot)
	local existingSlot = installedMap[itemUuid]
	if existingSlot ~= nil then
		setFooterMessage(`This Skill Card is already bound in Card Slot {existingSlot}.`, PALETTE.AccentWarning)
		return
	end

	local remote = installCTRemote
	if remote ~= nil then
		lastActionSentAt = now
		selectedCardUuid = itemUuid
		ritualContextByPodId[podId] = {
			PodId = podId,
			Action = "Install",
			ItemUuid = itemUuid,
			ItemId = item.Id,
			Element = item.Element,
			Rarity = item.Rarity,
			SlotIndex = slotIndex,
			RequestedAt = now,
		}
		remote:FireServer(podId, itemUuid, slotIndex)
		playRegistrySound(AssetRegistry.Sounds.PodInstall, 0.5)
		setFooterMessage(
			`Binding {ItemCatalog.GetDisplayName(item.Id)} into Card Slot {slotIndex}... stay near pedestal!`,
			PALETTE.AccentAzure
		)
	end
end

function PodUIController:RequestUninstallCT(slotIndex: number)
	local podId = activePodId
	local snapshot = currentSnapshot
	if not isOpen or podId == nil or snapshot == nil then
		return
	end
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return
	end

	local podState = getCurrentPodState()
	if isPodBusyState(podState) then
		setFooterMessage("Card Binder Pedestal is currently performing a spell ritual — wait a moment.", PALETTE.AccentWarning)
		return
	end

	local now = os.clock()
	if (now - lastActionSentAt) < Config.RateLimits.UninstallCTSeconds then
		return
	end

	local boundUuid = snapshot.Loadout.CT[tostring(slotIndex)]
	if boundUuid == nil or boundUuid == "" then
		return
	end

	local remote = uninstallCTRemote
	if remote ~= nil then
		lastActionSentAt = now
		selectedSlotIndex = slotIndex
		local boundItem = snapshot.Items[boundUuid]
		if boundItem ~= nil then
			ritualContextByPodId[podId] = {
				PodId = podId,
				Action = "Uninstall",
				ItemUuid = boundUuid,
				ItemId = boundItem.Id,
				Element = boundItem.Element,
				Rarity = boundItem.Rarity,
				SlotIndex = slotIndex,
				RequestedAt = now,
			}
		end
		remote:FireServer(podId, slotIndex)
		playRegistrySound(AssetRegistry.Sounds.PodInstall, 0.42)
		setFooterMessage(`Unbinding Card Slot {slotIndex}... stay near the Card Binder Pedestal!`, PALETTE.AccentWarning)
	end
end

local function collectInventoryCTCards(snapshot: ProfileSnapshot): { ItemInstance }
	local installedMap = getInstalledSlotMap(snapshot)
	local cards: { ItemInstance } = {}

	for _, uuid in snapshot.Inventory do
		local item = snapshot.Items[uuid]
		if item ~= nil and item.Pillar == "CT" then
			table.insert(cards, item)
		end
	end

	table.sort(cards, function(a: ItemInstance, b: ItemInstance): boolean
		local slotA = installedMap[a.Uuid]
		local slotB = installedMap[b.Uuid]
		local isInstalledA = slotA ~= nil
		local isInstalledB = slotB ~= nil
		if isInstalledA ~= isInstalledB then
			return not isInstalledA
		end

		local corruptedA = a.Integrity <= 0
		local corruptedB = b.Integrity <= 0
		if corruptedA ~= corruptedB then
			return not corruptedA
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

	return cards
end

local function renderPodStateHeader(podState: PodStateName)
	local pill = podStatusPill
	local pillStroke = podStatusStroke
	local pillLabel = podStatusLabel
	local banner = ritualBannerFrame
	local bannerStroke = ritualBannerStroke
	local bannerText = ritualBannerLabel
	local podId = activePodId or "pod_01"

	if headerSubtitleLabel ~= nil then
		headerSubtitleLabel.Text = `PEDESTAL {string.upper(podId)}  •  THE CITADEL SANCTUARY`
	end

	if pill == nil or pillStroke == nil or pillLabel == nil or banner == nil or bannerStroke == nil or bannerText == nil then
		return
	end

	if podState == "Installing" then
		pillLabel.Text = "BINDING CARD..."
		pillLabel.TextColor3 = PALETTE.AccentAzure
		pillStroke.Color = PALETTE.AccentAzure
		banner.Visible = true
		bannerStroke.Color = PALETTE.AccentAzure
		bannerText.Text = "SPELL BINDING RITUAL IN PROGRESS — Remain on the altar seal until complete..."
		bannerText.TextColor3 = PALETTE.AccentAzure
	elseif podState == "Uninstalling" then
		pillLabel.Text = "UNBINDING..."
		pillLabel.TextColor3 = PALETTE.AccentWarning
		pillStroke.Color = PALETTE.AccentWarning
		banner.Visible = true
		bannerStroke.Color = PALETTE.AccentWarning
		bannerText.Text = "RELEASING CARD SEAL — Remain near the pedestal until unbinding finishes..."
		bannerText.TextColor3 = PALETTE.AccentWarning
	elseif podState == "Installed" then
		pillLabel.Text = "CARD BOUND!"
		pillLabel.TextColor3 = PALETTE.AccentEmerald
		pillStroke.Color = PALETTE.AccentEmerald
		banner.Visible = true
		bannerStroke.Color = PALETTE.AccentEmerald
		bannerText.Text = "SKILL CARD BOUND TO ACTIVE DECK!"
		bannerText.TextColor3 = PALETTE.AccentEmerald
	elseif podState == "Uninstalled" then
		pillLabel.Text = "UNBOUND"
		pillLabel.TextColor3 = PALETTE.AccentGold
		pillStroke.Color = PALETTE.AccentGold
		banner.Visible = true
		bannerStroke.Color = PALETTE.AccentGold
		bannerText.Text = "SKILL CARD RETURNED TO BINDER INVENTORY."
		bannerText.TextColor3 = PALETTE.AccentGold
	else
		pillLabel.Text = "ALTAR READY"
		pillLabel.TextColor3 = PALETTE.AccentEmerald
		pillStroke.Color = PALETTE.AccentEmerald
		banner.Visible = false
	end
end

local function renderLeftActiveDeck(snapshot: ProfileSnapshot?, podBusy: boolean)
	local maxIntegrity = Config.ItemDefaults.MaxIntegrity
	local boundCount = 0

	for slotIndex = 1, Config.CTSlots do
		local widget = slotWidgets[slotIndex]
		if widget == nil then
			continue
		end

		local isSelected = (selectedSlotIndex == slotIndex)
		local boundUuid = if snapshot ~= nil then snapshot.Loadout.CT[tostring(slotIndex)] else nil
		local item: ItemInstance? = if snapshot ~= nil and boundUuid ~= nil then snapshot.Items[boundUuid] else nil

		if item ~= nil then
			boundCount += 1
			local rarityVisual = ItemCatalog.GetRarityVisual(item.Rarity)
			local elemVisual = ItemCatalog.GetElementVisual(item.Element)
			local isCorrupted = item.Integrity <= 0
			local clampedInt = math.clamp(item.Integrity, 0, maxIntegrity)
			local ratio = if maxIntegrity > 0 then clampedInt / maxIntegrity else 0
			local cooldown = ItemCatalog.GetBaseCooldown(item.Id)
			local cdTag = if cooldown ~= nil then `  •  {cooldown}s CD` else ""

			widget.RootButton.BackgroundColor3 = if isSelected then PALETTE.SurfaceCardSelected else PALETTE.SurfaceCard
			widget.OuterStroke.Color = if isSelected then PALETTE.AccentGold else rarityVisual.Color
			widget.OuterStroke.Thickness = if isSelected then 2.0 else 1.3
			widget.OuterStroke.Transparency = if isSelected then 0.02 else 0.25

			widget.SlotBadgeLabel.Text = if isSelected then `SLOT 0{slotIndex} • SELECTED` else `CARD SLOT 0{slotIndex}`
			widget.SlotBadgeLabel.TextColor3 = if isSelected then PALETTE.AccentGold else PALETTE.AccentCream

			widget.RarityStripe.BackgroundColor3 = if rarityVisual.Gradient ~= nil then Color3.new(1, 1, 1) else rarityVisual.Color
			local stripeGrad = applyRarityGradientOrClear(widget.RarityStripe, item.Rarity, 90)

			widget.NameLabel.Text = ItemCatalog.GetDisplayName(item.Id)
			widget.NameLabel.TextColor3 = if rarityVisual.Gradient ~= nil then Color3.new(1, 1, 1) else rarityVisual.Color
			local titleGrad = applyRarityGradientOrClear(widget.NameLabel, item.Rarity, 14)

			if stripeGrad ~= nil and titleGrad ~= nil then
				table.insert(animatedGradients, {
					Rarity = item.Rarity,
					StripeGradient = stripeGrad,
					TitleGradient = titleGrad,
				})
			end

			widget.MetaLabel.Text = `[{item.Rarity}]  •  {elemVisual.Label}{cdTag}`
			widget.MetaLabel.TextColor3 = PALETTE.TextSecondary

			widget.IntegrityFill.Size = UDim2.new(ratio, 0, 1, 0)
			if isCorrupted then
				widget.IntegrityFill.BackgroundColor3 = PALETTE.AccentDanger
				widget.IntegrityText.Text = "0% • CORRUPTED"
				widget.IntegrityText.TextColor3 = PALETTE.AccentDanger
			else
				widget.IntegrityFill.BackgroundColor3 = if ratio > 0.45
					then PALETTE.AccentEmerald
					elseif ratio > 0.2 then PALETTE.AccentWarning
					else PALETTE.AccentDanger
				widget.IntegrityText.Text = `Integrity {clampedInt}%`
				widget.IntegrityText.TextColor3 = PALETTE.TextSecondary
			end

			widget.UninstallButton.Visible = true
			widget.UninstallButton.Active = not podBusy
			widget.UninstallButton.BackgroundColor3 = if podBusy then PALETTE.SurfaceButtonDisabled else PALETTE.SurfaceButtonRed
			widget.UninstallButton.TextColor3 = if podBusy then PALETTE.TextMuted else PALETTE.AccentCream
			widget.UninstallButton.Text = if podBusy then "WAIT..." else "UNBIND"
			widget.UninstallStroke.Color = if podBusy then PALETTE.BorderDim else PALETTE.AccentDanger
		else
			widget.RootButton.BackgroundColor3 = if isSelected then PALETTE.SurfaceCardSelected else PALETTE.SurfacePage
			widget.OuterStroke.Color = if isSelected then PALETTE.AccentGold else PALETTE.BorderDim
			widget.OuterStroke.Thickness = if isSelected then 2.0 else 1.2
			widget.OuterStroke.Transparency = if isSelected then 0.04 else 0.38

			widget.SlotBadgeLabel.Text = if isSelected then `SLOT 0{slotIndex} • READY TO BIND` else `CARD SLOT 0{slotIndex} • EMPTY`
			widget.SlotBadgeLabel.TextColor3 = if isSelected then PALETTE.AccentGold else PALETTE.TextMuted

			widget.RarityStripe.BackgroundColor3 = if isSelected then PALETTE.AccentGold else PALETTE.BorderDim
			local existingStripeGrad = widget.RarityStripe:FindFirstChildOfClass("UIGradient")
			if existingStripeGrad ~= nil then
				existingStripeGrad:Destroy()
			end

			widget.NameLabel.Text = "Empty Binder Pocket"
			widget.NameLabel.TextColor3 = if isSelected then PALETTE.AccentCream else PALETTE.TextMuted
			local existingTitleGrad = widget.NameLabel:FindFirstChildOfClass("UIGradient")
			if existingTitleGrad ~= nil then
				existingTitleGrad:Destroy()
			end

			widget.MetaLabel.Text = if isSelected
				then "Choose an intact Skill Card on the right page to bind"
				else "Tap to select this slot for Skill Card installation"
			widget.MetaLabel.TextColor3 = PALETTE.TextMuted

			widget.IntegrityFill.Size = UDim2.new(0, 0, 1, 0)
			widget.IntegrityText.Text = "No Card Bound"
			widget.IntegrityText.TextColor3 = PALETTE.TextMuted
			widget.UninstallButton.Visible = false
		end
	end

	if leftDeckSummaryLabel ~= nil then
		leftDeckSummaryLabel.Text = `ACTIVE DECK  ({boundCount}/{Config.CTSlots} BOUND)`
	end
end

local function renderRightInventoryPage(snapshot: ProfileSnapshot?, podBusy: boolean)
	local scroll = ctInventoryScroll
	local emptyLabel = emptyCTNoticeLabel
	if scroll == nil or emptyLabel == nil then
		return
	end

	for _, child in scroll:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local selectedSlotOccupied = false
	if snapshot ~= nil and snapshot.Loadout.CT[tostring(selectedSlotIndex)] ~= nil then
		selectedSlotOccupied = true
	end

	if rightHeaderTitleLabel ~= nil then
		rightHeaderTitleLabel.Text = `BINDER SKILL CARDS  ->  TARGET SLOT 0{selectedSlotIndex}`
	end

	if rightSubHintLabel ~= nil then
		if selectedSlotOccupied then
			rightSubHintLabel.Text = `Slot 0{selectedSlotIndex} already holds a card. Unbind Slot 0{selectedSlotIndex} on the left page or select an empty slot.`
			rightSubHintLabel.TextColor3 = PALETTE.AccentWarning
		else
			rightSubHintLabel.Text = `Slot 0{selectedSlotIndex} is open ({Config.Install.InstallDurationSeconds}s ritual). Corrupted cards (0% Integrity) are blocked.`
			rightSubHintLabel.TextColor3 = PALETTE.TextSecondary
		end
	end

	if snapshot == nil then
		emptyLabel.Visible = true
		emptyLabel.Text = "Syncing Hunter Card Binder..."
		return
	end

	local cards = collectInventoryCTCards(snapshot)
	local installedMap = getInstalledSlotMap(snapshot)
	local maxIntegrity = Config.ItemDefaults.MaxIntegrity

	if #cards == 0 then
		emptyLabel.Visible = true
		emptyLabel.Text = "No Skill Cards (CT) in your Citadel Inventory.\nHunt monsters in Frontier or Contested Zone and extract your Haul!"
		return
	end
	emptyLabel.Visible = false

	for index, item in cards do
		local rarityVisual = ItemCatalog.GetRarityVisual(item.Rarity)
		local elemVisual = ItemCatalog.GetElementVisual(item.Element)
		local catalogEntry = ItemCatalog.GetEntry(item.Id)
		local boundInSlot = installedMap[item.Uuid]
		local isCorrupted = item.Integrity <= 0
		local clampedInt = math.clamp(item.Integrity, 0, maxIntegrity)
		local ratio = if maxIntegrity > 0 then clampedInt / maxIntegrity else 0

		local row = Instance.new("Frame")
		row.Name = `BinderCTCard_{index}`
		row.LayoutOrder = index
		row.Size = UDim2.new(1, -6, 0, 82)
		row.BackgroundColor3 = if selectedCardUuid == item.Uuid then PALETTE.SurfaceCardSelected else PALETTE.SurfaceCard
		row.BackgroundTransparency = if isCorrupted then 0.14 else 0.03
		row.BorderSizePixel = 0
		row.Parent = scroll
		addCorner(row, 8)
		addStroke(row, if isCorrupted then PALETTE.AccentDanger else rarityVisual.Color, 1.3, 0.22)

		local innerTrim = Instance.new("Frame")
		innerTrim.Name = "CardPocketTrim"
		innerTrim.BackgroundTransparency = 1
		innerTrim.Position = UDim2.new(0, 3, 0, 3)
		innerTrim.Size = UDim2.new(1, -6, 1, -6)
		innerTrim.Parent = row
		addCorner(innerTrim, 6)
		addStroke(innerTrim, PALETTE.AccentSilver, 1, 0.82)

		-- Left Rarity Foil Ribbon
		local stripe = Instance.new("Frame")
		stripe.Name = "RarityRibbon"
		stripe.Position = UDim2.new(0, 7, 0, 8)
		stripe.Size = UDim2.new(0, 5, 1, -16)
		stripe.BackgroundColor3 = if rarityVisual.Gradient ~= nil then Color3.new(1, 1, 1) else rarityVisual.Color
		stripe.BorderSizePixel = 0
		stripe.Parent = row
		addCorner(stripe, 2)
		local stripeGrad = applyRarityGradientOrClear(stripe, item.Rarity, 90)

		-- Greed Island Spell Card Emblem
		local emblem = Instance.new("Frame")
		emblem.Name = "CardElementSeal"
		emblem.AnchorPoint = Vector2.new(0, 0.5)
		emblem.Position = UDim2.new(0, 18, 0.5, 0)
		emblem.Size = UDim2.new(0, 42, 0, 56)
		emblem.BackgroundColor3 = PALETTE.SurfacePrimary
		emblem.BorderSizePixel = 0
		emblem.Parent = row
		addCorner(emblem, 6)
		addStroke(emblem, if isCorrupted then PALETTE.AccentDanger else elemVisual.Color, 1.3, 0.2)

		local cardNoLabel = Instance.new("TextLabel")
		cardNoLabel.BackgroundTransparency = 1
		cardNoLabel.Position = UDim2.new(0, 0, 0, 4)
		cardNoLabel.Size = UDim2.new(1, 0, 0, 12)
		cardNoLabel.Font = Enum.Font.GothamBold
		cardNoLabel.TextSize = 9
		cardNoLabel.TextColor3 = PALETTE.AccentGold
		cardNoLabel.Text = string.format("#%02d", index)
		cardNoLabel.Parent = emblem

		local glyphLabel = Instance.new("TextLabel")
		glyphLabel.BackgroundTransparency = 1
		glyphLabel.Position = UDim2.new(0, 0, 0, 18)
		glyphLabel.Size = UDim2.new(1, 0, 0, 20)
		glyphLabel.Font = Enum.Font.GothamBlack
		glyphLabel.TextSize = 12
		glyphLabel.TextColor3 = if isCorrupted then PALETTE.AccentDanger else elemVisual.Color
		glyphLabel.Text = elemVisual.Glyph
		glyphLabel.Parent = emblem

		local deliveryTag = if catalogEntry ~= nil and catalogEntry.Delivery ~= nil then catalogEntry.Delivery else "CT"
		local delivLabel = Instance.new("TextLabel")
		delivLabel.BackgroundTransparency = 1
		delivLabel.Position = UDim2.new(0, 0, 1, -15)
		delivLabel.Size = UDim2.new(1, 0, 0, 12)
		delivLabel.Font = Enum.Font.GothamSemibold
		delivLabel.TextSize = 8
		delivLabel.TextColor3 = PALETTE.TextMuted
		delivLabel.Text = deliveryTag
		delivLabel.Parent = emblem

		-- Card Title & Metadata
		local titleLabel = Instance.new("TextLabel")
		titleLabel.Name = "CardTitle"
		titleLabel.BackgroundTransparency = 1
		titleLabel.Position = UDim2.new(0, 68, 0, 8)
		titleLabel.Size = UDim2.new(1, -188, 0, 20)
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

		local cdPart = if catalogEntry ~= nil and catalogEntry.Cooldown ~= nil then `  •  {catalogEntry.Cooldown}s CD` else ""
		local metaLabel = Instance.new("TextLabel")
		metaLabel.Name = "CardMeta"
		metaLabel.BackgroundTransparency = 1
		metaLabel.Position = UDim2.new(0, 68, 0, 29)
		metaLabel.Size = UDim2.new(1, -188, 0, 16)
		metaLabel.Font = Enum.Font.GothamSemibold
		metaLabel.TextSize = 10
		metaLabel.TextXAlignment = Enum.TextXAlignment.Left
		metaLabel.TextTruncate = Enum.TextTruncate.AtEnd
		metaLabel.TextColor3 = PALETTE.TextSecondary
		metaLabel.Text = `[{item.Rarity}]  •  {item.Element}{cdPart}`
		metaLabel.Parent = row

		-- Integrity Bar + Text
		local barBg = Instance.new("Frame")
		barBg.Name = "IntegrityTrack"
		barBg.Position = UDim2.new(0, 68, 0, 54)
		barBg.Size = UDim2.new(0, 132, 0, 8)
		barBg.BackgroundColor3 = PALETTE.SurfacePrimary
		barBg.BorderSizePixel = 0
		barBg.Parent = row
		addCorner(barBg, 4)
		addStroke(barBg, PALETTE.BorderDim, 1, 0.5)

		local barFill = Instance.new("Frame")
		barFill.Name = "IntegrityFill"
		barFill.Size = UDim2.new(ratio, 0, 1, 0)
		barFill.BackgroundColor3 = if isCorrupted
			then PALETTE.AccentDanger
			elseif ratio > 0.45 then PALETTE.AccentEmerald
			elseif ratio > 0.2 then PALETTE.AccentWarning
			else PALETTE.AccentDanger
		barFill.BorderSizePixel = 0
		barFill.Parent = barBg
		addCorner(barFill, 4)

		local intText = Instance.new("TextLabel")
		intText.Name = "IntegrityLabel"
		intText.BackgroundTransparency = 1
		intText.Position = UDim2.new(0, 208, 0, 50)
		intText.Size = UDim2.new(1, -326, 0, 16)
		intText.Font = Enum.Font.GothamBold
		intText.TextSize = 10
		intText.TextXAlignment = Enum.TextXAlignment.Left
		intText.TextTruncate = Enum.TextTruncate.AtEnd
		intText.TextColor3 = if isCorrupted then PALETTE.AccentDanger else PALETTE.TextSecondary
		intText.Text = if isCorrupted then "0% [CORRUPTED]" else `{clampedInt}% Integrity`
		intText.Parent = row

		-- Action Button (`InstallCT` / Blocked State)
		local actionBtn = Instance.new("TextButton")
		actionBtn.Name = "BindCardButton"
		actionBtn.AutoButtonColor = false
		actionBtn.AnchorPoint = Vector2.new(1, 0.5)
		actionBtn.Position = UDim2.new(1, -10, 0.5, 0)
		actionBtn.Size = UDim2.new(0, 106, 0, 40)
		actionBtn.BorderSizePixel = 0
		actionBtn.Font = Enum.Font.GothamBlack
		actionBtn.TextSize = 10
		actionBtn.Parent = row
		addCorner(actionBtn, 6)

		local canBind = false
		local btnStrokeColor = PALETTE.BorderDim

		if boundInSlot ~= nil then
			actionBtn.Text = `BOUND (S{boundInSlot})`
			actionBtn.BackgroundColor3 = PALETTE.SurfaceButtonDisabled
			actionBtn.TextColor3 = PALETTE.AccentGold
			btnStrokeColor = PALETTE.AccentGold
		elseif isCorrupted then
			actionBtn.Text = "CORRUPTED"
			actionBtn.BackgroundColor3 = PALETTE.SurfaceButtonDisabled
			actionBtn.TextColor3 = PALETTE.AccentDanger
			btnStrokeColor = PALETTE.AccentDanger
		elseif podBusy then
			actionBtn.Text = "RITUAL..."
			actionBtn.BackgroundColor3 = PALETTE.SurfaceButtonDisabled
			actionBtn.TextColor3 = PALETTE.TextMuted
		elseif selectedSlotOccupied then
			actionBtn.Text = `SLOT {selectedSlotIndex} FULL`
			actionBtn.BackgroundColor3 = PALETTE.SurfaceButtonDisabled
			actionBtn.TextColor3 = PALETTE.AccentWarning
			btnStrokeColor = PALETTE.AccentWarning
		else
			canBind = true
			actionBtn.Text = `BIND -> S{selectedSlotIndex}`
			actionBtn.BackgroundColor3 = PALETTE.SurfaceButtonGold
			actionBtn.TextColor3 = PALETTE.AccentGold
			btnStrokeColor = PALETTE.AccentGold
		end

		actionBtn.Active = canBind
		addStroke(actionBtn, btnStrokeColor, 1.2, 0.2)

		actionBtn.MouseEnter:Connect(function()
			if actionBtn.Active then
				TweenService:Create(
					actionBtn,
					TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ BackgroundColor3 = PALETTE.SurfaceButtonGoldHover }
				):Play()
			end
		end)

		actionBtn.MouseLeave:Connect(function()
			if actionBtn.Active then
				TweenService:Create(
					actionBtn,
					TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ BackgroundColor3 = PALETTE.SurfaceButtonGold }
				):Play()
			end
		end)

		local targetUuid = item.Uuid
		local cardCorrupted = isCorrupted
		local cardBoundSlot = boundInSlot
		actionBtn.Activated:Connect(function()
			if cardCorrupted then
				setFooterMessage(
					"Blocked: Corrupted Skill Card (0% Integrity) cannot be installed! Visit Hunter Craftsman Master Zepile.",
					PALETTE.AccentDanger
				)
				return
			end
			if cardBoundSlot ~= nil then
				PodUIController:SelectSlot(cardBoundSlot)
				setFooterMessage(`Selected Card Slot {cardBoundSlot}. Press UNBIND on the left page to remove it.`, PALETTE.AccentCream)
				return
			end
			PodUIController:RequestInstallCT(targetUuid)
		end)
	end
end

renderBinderUI = function()
	table.clear(animatedGradients)
	local snapshot = currentSnapshot
	local podState = getCurrentPodState()
	local podBusy = isPodBusyState(podState)

	renderPodStateHeader(podState)
	renderLeftActiveDeck(snapshot, podBusy)
	renderRightInventoryPage(snapshot, podBusy)
end

function PodUIController:IsOpen(): boolean
	return isOpen
end

function PodUIController:IsOpenOnPod(podId: string): boolean
	return isOpen and activePodId == podId
end

function PodUIController:GetRitualCardContext(podId: string): RitualCardContext?
	return ritualContextByPodId[podId]
end

local function setCinematicPeekMode(peekActive: boolean)
	if isCinematicPeek == peekActive then
		return
	end
	isCinematicPeek = peekActive

	local window = mainWindow
	local backdrop = backdropFrame
	local scale = windowScale
	if not isOpen or window == nil or backdrop == nil or scale == nil then
		return
	end

	local tweenInfo = TweenInfo.new(0.36, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	if peekActive then
		TweenService:Create(backdrop, tweenInfo, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(scale, tweenInfo, { Scale = 0.90 }):Play()
		TweenService:Create(window, tweenInfo, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 1, -92),
			BackgroundTransparency = 0.14,
		}):Play()
	else
		TweenService:Create(backdrop, tweenInfo, { BackgroundTransparency = 0.45 }):Play()
		TweenService:Create(scale, tweenInfo, { Scale = 1.0 }):Play()
		TweenService:Create(window, tweenInfo, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			BackgroundTransparency = 0.02,
		}):Play()
	end
end

function PodUIController:Close()
	if not isOpen then
		return
	end

	isOpen = false
	isCinematicPeek = false
	openAnimToken += 1
	local myToken = openAnimToken

	clearPodConnections()
	activePodModel = nil
	activePodId = nil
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

function PodUIController:OpenPod(podModel: Model, podId: string)
	local root = getAliveLocalRoot()
	if root == nil then
		return
	end

	local podPos = getPodAnchorPosition(podModel)
	if podPos ~= nil and (root.Position - podPos).Magnitude > (Config.Install.InteractDistance + 2.0) then
		return
	end

	for _, peer in peerWindows do
		if peer:IsOpen() then
			peer:Close()
		end
	end

	clearPodConnections()
	activePodModel = podModel
	activePodId = podId
	isOpen = true
	isCinematicPeek = false
	openAnimToken += 1

	-- Auto-pick the first empty CT slot if available so binding is 1-click smooth
	local snapshot = currentSnapshot
	if snapshot ~= nil then
		local foundEmpty: number? = nil
		for slotIndex = 1, Config.CTSlots do
			if snapshot.Loadout.CT[tostring(slotIndex)] == nil then
				foundEmpty = slotIndex
				break
			end
		end
		selectedSlotIndex = foundEmpty or 1
	else
		selectedSlotIndex = 1
	end

	table.insert(
		activePodConnections,
		podModel.AncestryChanged:Connect(function(_, newParent: Instance?)
			if newParent == nil and activePodModel == podModel then
				self:Close()
			end
		end)
	)

	setFooterMessage(
		`Stand within {Config.Install.InteractDistance} studs of the Card Binder Pedestal during Skill Card binding.`,
		PALETTE.TextMuted
	)
	renderBinderUI()

	local window = mainWindow
	local backdrop = backdropFrame
	local scale = windowScale
	if window ~= nil and backdrop ~= nil and scale ~= nil then
		backdrop.Visible = true
		backdrop.BackgroundTransparency = 1
		window.Visible = true
		window.AnchorPoint = Vector2.new(0.5, 0.5)
		window.Position = UDim2.fromScale(0.5, 0.5)
		window.BackgroundTransparency = 0.25
		scale.Scale = 0.95

		local openInfo = TweenInfo.new(Config.UI.TweenOpenSeconds, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		TweenService:Create(backdrop, openInfo, { BackgroundTransparency = 0.45 }):Play()
		TweenService:Create(window, openInfo, { BackgroundTransparency = 0.02 }):Play()
		TweenService:Create(scale, openInfo, { Scale = 1.0 }):Play()
	end
end

local function stepOpenPodUI()
	if not isOpen then
		return
	end

	for _, peer in peerWindows do
		if peer:IsOpen() then
			PodUIController:Close()
			return
		end
	end

	local podModel = activePodModel
	local podId = activePodId
	if podModel == nil or podModel.Parent == nil or podId == nil then
		PodUIController:Close()
		return
	end

	local root = getAliveLocalRoot()
	if root == nil then
		PodUIController:Close()
		return
	end

	local podPos = getPodAnchorPosition(podModel)
	if podPos ~= nil and (root.Position - podPos).Magnitude > (Config.Install.InteractDistance + 1.5) then
		PodUIController:Close()
		return
	end

	local now = os.clock()

	-- Animate ritual progress bar while Installing / Uninstalling
	local state = getCurrentPodState()
	local progressFill = ritualProgressFill
	if progressFill ~= nil then
		if isPodBusyState(state) then
			local startedAt = podRitualStartedAt[podId] or now
			local totalDur = podRitualDuration[podId] or Config.Install.InstallDurationSeconds
			local alpha = math.clamp((now - startedAt) / math.max(0.25, totalDur), 0, 1)
			progressFill.Size = UDim2.new(alpha, 0, 1, 0)
			progressFill.BackgroundColor3 = if state == "Installing" then PALETTE.AccentAzure else PALETTE.AccentWarning
		elseif state == "Installed" or state == "Uninstalled" then
			progressFill.Size = UDim2.new(1, 0, 1, 0)
			progressFill.BackgroundColor3 = PALETTE.AccentEmerald
		else
			progressFill.Size = UDim2.new(0, 0, 1, 0)
		end
	end

	-- Shimmer ETERNAL hologram & ANOMALY glitch rarity gradients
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

	local existing = playerGui:FindFirstChild("AetherInstallPodGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "AetherInstallPodGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 18
	gui.Parent = playerGui
	screenGui = gui

	local backdrop = Instance.new("Frame")
	backdrop.Name = "BinderBackdrop"
	backdrop.Visible = false
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = PALETTE.Backdrop
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Parent = gui
	backdropFrame = backdrop

	-- Open Greed Island Spell Card Binder Book Spread
	local window = Instance.new("Frame")
	window.Name = "CardBinderPodWindow"
	window.Visible = false
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	window.Size = UDim2.new(0.92, 0, 0.82, 0)
	window.BackgroundColor3 = PALETTE.SurfacePrimary
	window.BackgroundTransparency = 0.02
	window.BorderSizePixel = 0
	window.Parent = gui
	addCorner(window, 12)
	addStroke(window, PALETTE.AccentGold, 2, 0.14)
	mainWindow = window

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(540, 340)
	sizeConstraint.MaxSize = Vector2.new(880, 520)
	sizeConstraint.Parent = window

	local scale = Instance.new("UIScale")
	scale.Scale = 1.0
	scale.Parent = window
	windowScale = scale

	-- Outer Emerald Leather & Gold Binder Trim
	local outerTrim = Instance.new("Frame")
	outerTrim.Name = "BinderEmeraldRim"
	outerTrim.BackgroundTransparency = 1
	outerTrim.Position = UDim2.new(0, 4, 0, 4)
	outerTrim.Size = UDim2.new(1, -8, 1, -8)
	outerTrim.Parent = window
	addCorner(outerTrim, 10)
	addStroke(outerTrim, PALETTE.AccentSilver, 1, 0.76)

	-- Header Bar
	local header = Instance.new("Frame")
	header.Name = "BinderHeader"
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

	local emblemTag = Instance.new("Frame")
	emblemTag.Name = "BookCrest"
	emblemTag.AnchorPoint = Vector2.new(0, 0.5)
	emblemTag.Position = UDim2.new(0, 14, 0.5, 0)
	emblemTag.Size = UDim2.new(0, 32, 0, 32)
	emblemTag.BackgroundColor3 = PALETTE.BinderEmerald
	emblemTag.BorderSizePixel = 0
	emblemTag.Parent = header
	addCorner(emblemTag, 7)
	addStroke(emblemTag, PALETTE.AccentGold, 1.3, 0.15)

	local emblemGlyph = Instance.new("TextLabel")
	emblemGlyph.BackgroundTransparency = 1
	emblemGlyph.Size = UDim2.fromScale(1, 1)
	emblemGlyph.Font = Enum.Font.GothamBlack
	emblemGlyph.TextSize = 12
	emblemGlyph.TextColor3 = PALETTE.AccentGold
	emblemGlyph.Text = "CT"
	emblemGlyph.Parent = emblemTag

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "BinderTitle"
	titleLabel.BackgroundTransparency = 1
	titleLabel.Position = UDim2.new(0, 54, 0, 6)
	titleLabel.Size = UDim2.new(1, -240, 0, 20)
	titleLabel.Font = Enum.Font.GothamBlack
	titleLabel.TextSize = 15
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextColor3 = PALETTE.AccentCream
	titleLabel.Text = "GREED ISLAND CARD BINDER  •  INSTALL POD"
	titleLabel.Parent = header

	local subLabel = Instance.new("TextLabel")
	subLabel.Name = "PedestalSubtitle"
	subLabel.BackgroundTransparency = 1
	subLabel.Position = UDim2.new(0, 54, 0, 27)
	subLabel.Size = UDim2.new(1, -240, 0, 16)
	subLabel.Font = Enum.Font.GothamBold
	subLabel.TextSize = 10
	subLabel.TextXAlignment = Enum.TextXAlignment.Left
	subLabel.TextColor3 = PALETTE.AccentGold
	subLabel.Text = "PEDESTAL POD_01  •  THE CITADEL SANCTUARY"
	subLabel.Parent = header
	headerSubtitleLabel = subLabel

	local statusPill = Instance.new("Frame")
	statusPill.Name = "PodStatusPill"
	statusPill.AnchorPoint = Vector2.new(1, 0.5)
	statusPill.Position = UDim2.new(1, -52, 0.5, 0)
	statusPill.Size = UDim2.new(0, 122, 0, 26)
	statusPill.BackgroundColor3 = PALETTE.SurfacePrimary
	statusPill.BorderSizePixel = 0
	statusPill.Parent = header
	addCorner(statusPill, 6)
	podStatusStroke = addStroke(statusPill, PALETTE.AccentEmerald, 1.2, 0.25)
	podStatusPill = statusPill

	local statusText = Instance.new("TextLabel")
	statusText.BackgroundTransparency = 1
	statusText.Size = UDim2.fromScale(1, 1)
	statusText.Font = Enum.Font.GothamBlack
	statusText.TextSize = 10
	statusText.TextColor3 = PALETTE.AccentEmerald
	statusText.Text = "ALTAR READY"
	statusText.Parent = statusPill
	podStatusLabel = statusText

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -14, 0.5, 0)
	closeBtn.Size = UDim2.new(0, 30, 0, 30)
	closeBtn.BackgroundColor3 = PALETTE.SurfacePage
	closeBtn.BorderSizePixel = 0
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextSize = 12
	closeBtn.TextColor3 = PALETTE.AccentCream
	closeBtn.Text = "X"
	closeBtn.Parent = header
	addCorner(closeBtn, 6)
	addStroke(closeBtn, PALETTE.BorderSubtle, 1, 0.3)

	closeBtn.Activated:Connect(function()
		PodUIController:Close()
	end)

	-- Ritual Progress Banner (shown during Installing / Uninstalling / Completion)
	local ritualBanner = Instance.new("Frame")
	ritualBanner.Name = "RitualProgressBanner"
	ritualBanner.Visible = false
	ritualBanner.Position = UDim2.new(0, 14, 0, 56)
	ritualBanner.Size = UDim2.new(1, -28, 0, 28)
	ritualBanner.BackgroundColor3 = PALETTE.BinderLeather
	ritualBanner.BorderSizePixel = 0
	ritualBanner.Parent = window
	addCorner(ritualBanner, 6)
	ritualBannerStroke = addStroke(ritualBanner, PALETTE.AccentAzure, 1.1, 0.25)
	ritualBannerFrame = ritualBanner

	local rLabel = Instance.new("TextLabel")
	rLabel.BackgroundTransparency = 1
	rLabel.Position = UDim2.new(0, 10, 0, 2)
	rLabel.Size = UDim2.new(1, -20, 0, 18)
	rLabel.Font = Enum.Font.GothamBold
	rLabel.TextSize = 10
	rLabel.TextXAlignment = Enum.TextXAlignment.Left
	rLabel.TextColor3 = PALETTE.AccentAzure
	rLabel.Text = "SPELL BINDING RITUAL IN PROGRESS..."
	rLabel.Parent = ritualBanner
	ritualBannerLabel = rLabel

	local rTrack = Instance.new("Frame")
	rTrack.Name = "ProgressTrack"
	rTrack.Position = UDim2.new(0, 10, 1, -6)
	rTrack.Size = UDim2.new(1, -20, 0, 3)
	rTrack.BackgroundColor3 = PALETTE.SurfacePrimary
	rTrack.BorderSizePixel = 0
	rTrack.Parent = ritualBanner
	addCorner(rTrack, 2)

	local rFill = Instance.new("Frame")
	rFill.Name = "ProgressFill"
	rFill.Size = UDim2.new(0, 0, 1, 0)
	rFill.BackgroundColor3 = PALETTE.AccentAzure
	rFill.BorderSizePixel = 0
	rFill.Parent = rTrack
	addCorner(rFill, 2)
	ritualProgressFill = rFill

	-- Two-Page Open Binder Spread Container
	local pagesArea = Instance.new("Frame")
	pagesArea.Name = "BinderPagesSpread"
	pagesArea.Position = UDim2.new(0, 14, 0, 88)
	pagesArea.Size = UDim2.new(1, -28, 1, -116)
	pagesArea.BackgroundTransparency = 1
	pagesArea.Parent = window

	-- Left Page: Active Skill Card Slots (`1..Config.CTSlots`)
	local leftPage = Instance.new("Frame")
	leftPage.Name = "LeftDeckPage"
	leftPage.Position = UDim2.new(0, 0, 0, 0)
	leftPage.Size = UDim2.new(0.40, -8, 1, 0)
	leftPage.BackgroundColor3 = PALETTE.SurfacePage
	leftPage.BackgroundTransparency = 0.16
	leftPage.BorderSizePixel = 0
	leftPage.Parent = pagesArea
	addCorner(leftPage, 9)
	addStroke(leftPage, PALETTE.BorderDim, 1.2, 0.35)

	local leftHeader = Instance.new("TextLabel")
	leftHeader.Name = "LeftPageHeader"
	leftHeader.BackgroundTransparency = 1
	leftHeader.Position = UDim2.new(0, 12, 0, 8)
	leftHeader.Size = UDim2.new(1, -24, 0, 18)
	leftHeader.Font = Enum.Font.GothamBlack
	leftHeader.TextSize = 12
	leftHeader.TextXAlignment = Enum.TextXAlignment.Left
	leftHeader.TextColor3 = PALETTE.AccentGold
	leftHeader.Text = `ACTIVE DECK  (0/{Config.CTSlots} BOUND)`
	leftHeader.Parent = leftPage
	leftDeckSummaryLabel = leftHeader

	local leftSub = Instance.new("TextLabel")
	leftSub.Name = "LeftPageHint"
	leftSub.BackgroundTransparency = 1
	leftSub.Position = UDim2.new(0, 12, 0, 26)
	leftSub.Size = UDim2.new(1, -24, 0, 14)
	leftSub.Font = Enum.Font.GothamMedium
	leftSub.TextSize = 10
	leftSub.TextXAlignment = Enum.TextXAlignment.Left
	leftSub.TextTruncate = Enum.TextTruncate.AtEnd
	leftSub.TextColor3 = PALETTE.TextMuted
	leftSub.Text = "Select a Card Slot [1-3] to bind or unbind:"
	leftSub.Parent = leftPage

	local slotsContainer = Instance.new("ScrollingFrame")
	slotsContainer.Name = "ActiveSlotsList"
	slotsContainer.Position = UDim2.new(0, 8, 0, 44)
	slotsContainer.Size = UDim2.new(1, -16, 1, -52)
	slotsContainer.BackgroundTransparency = 1
	slotsContainer.BorderSizePixel = 0
	slotsContainer.ScrollBarThickness = 4
	slotsContainer.ScrollBarImageColor3 = PALETTE.AccentGold
	slotsContainer.CanvasSize = UDim2.fromOffset(0, 0)
	slotsContainer.AutomaticCanvasSize = Enum.AutomaticSize.Y
	slotsContainer.Parent = leftPage

	local slotsLayout = Instance.new("UIListLayout")
	slotsLayout.FillDirection = Enum.FillDirection.Vertical
	slotsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	slotsLayout.Padding = UDim.new(0, 8)
	slotsLayout.Parent = slotsContainer

	for slotIndex = 1, Config.CTSlots do
		local slotBtn = Instance.new("TextButton")
		slotBtn.Name = `ActiveSlotCard_{slotIndex}`
		slotBtn.LayoutOrder = slotIndex
		slotBtn.AutoButtonColor = false
		slotBtn.Size = UDim2.new(1, -4, 0, 96)
		slotBtn.BackgroundColor3 = PALETTE.SurfacePage
		slotBtn.BorderSizePixel = 0
		slotBtn.Text = ""
		slotBtn.Parent = slotsContainer
		addCorner(slotBtn, 8)
		local outerStroke = addStroke(slotBtn, PALETTE.BorderDim, 1.2, 0.35)

		local stripe = Instance.new("Frame")
		stripe.Name = "SlotRarityStripe"
		stripe.Position = UDim2.new(0, 6, 0, 8)
		stripe.Size = UDim2.new(0, 5, 1, -16)
		stripe.BackgroundColor3 = PALETTE.BorderDim
		stripe.BorderSizePixel = 0
		stripe.Parent = slotBtn
		addCorner(stripe, 2)

		local badgeLabel = Instance.new("TextLabel")
		badgeLabel.Name = "SlotNumberBadge"
		badgeLabel.BackgroundTransparency = 1
		badgeLabel.Position = UDim2.new(0, 18, 0, 7)
		badgeLabel.Size = UDim2.new(1, -104, 0, 14)
		badgeLabel.Font = Enum.Font.GothamBlack
		badgeLabel.TextSize = 10
		badgeLabel.TextXAlignment = Enum.TextXAlignment.Left
		badgeLabel.TextColor3 = PALETTE.AccentGold
		badgeLabel.Text = `CARD SLOT 0{slotIndex}`
		badgeLabel.Parent = slotBtn

		local cardNameLabel = Instance.new("TextLabel")
		cardNameLabel.Name = "BoundCardName"
		cardNameLabel.BackgroundTransparency = 1
		cardNameLabel.Position = UDim2.new(0, 18, 0, 24)
		cardNameLabel.Size = UDim2.new(1, -104, 0, 20)
		cardNameLabel.Font = Enum.Font.GothamBold
		cardNameLabel.TextSize = 13
		cardNameLabel.TextXAlignment = Enum.TextXAlignment.Left
		cardNameLabel.TextTruncate = Enum.TextTruncate.AtEnd
		cardNameLabel.TextColor3 = PALETTE.TextMuted
		cardNameLabel.Text = "Empty Binder Pocket"
		cardNameLabel.Parent = slotBtn

		local metaLabel = Instance.new("TextLabel")
		metaLabel.Name = "BoundCardMeta"
		metaLabel.BackgroundTransparency = 1
		metaLabel.Position = UDim2.new(0, 18, 0, 44)
		metaLabel.Size = UDim2.new(1, -104, 0, 16)
		metaLabel.Font = Enum.Font.GothamSemibold
		metaLabel.TextSize = 10
		metaLabel.TextXAlignment = Enum.TextXAlignment.Left
		metaLabel.TextTruncate = Enum.TextTruncate.AtEnd
		metaLabel.TextColor3 = PALETTE.TextMuted
		metaLabel.Text = "Tap to select slot"
		metaLabel.Parent = slotBtn

		local intTrack = Instance.new("Frame")
		intTrack.Name = "IntegrityTrack"
		intTrack.Position = UDim2.new(0, 18, 0, 70)
		intTrack.Size = UDim2.new(0, 92, 0, 7)
		intTrack.BackgroundColor3 = PALETTE.SurfacePrimary
		intTrack.BorderSizePixel = 0
		intTrack.Parent = slotBtn
		addCorner(intTrack, 3)

		local intFill = Instance.new("Frame")
		intFill.Name = "IntegrityFill"
		intFill.Size = UDim2.new(0, 0, 1, 0)
		intFill.BackgroundColor3 = PALETTE.AccentEmerald
		intFill.BorderSizePixel = 0
		intFill.Parent = intTrack
		addCorner(intFill, 3)

		local intLabel = Instance.new("TextLabel")
		intLabel.Name = "IntegrityText"
		intLabel.BackgroundTransparency = 1
		intLabel.Position = UDim2.new(0, 116, 0, 66)
		intLabel.Size = UDim2.new(1, -124, 0, 14)
		intLabel.Font = Enum.Font.GothamBold
		intLabel.TextSize = 9
		intLabel.TextXAlignment = Enum.TextXAlignment.Left
		intLabel.TextTruncate = Enum.TextTruncate.AtEnd
		intLabel.TextColor3 = PALETTE.TextMuted
		intLabel.Text = "No Card Bound"
		intLabel.Parent = slotBtn

		local unbindBtn = Instance.new("TextButton")
		unbindBtn.Name = "UnbindButton"
		unbindBtn.Visible = false
		unbindBtn.AutoButtonColor = false
		unbindBtn.AnchorPoint = Vector2.new(1, 0)
		unbindBtn.Position = UDim2.new(1, -8, 0, 8)
		unbindBtn.Size = UDim2.new(0, 76, 0, 32)
		unbindBtn.BackgroundColor3 = PALETTE.SurfaceButtonRed
		unbindBtn.BorderSizePixel = 0
		unbindBtn.Font = Enum.Font.GothamBlack
		unbindBtn.TextSize = 10
		unbindBtn.TextColor3 = PALETTE.AccentCream
		unbindBtn.Text = "UNBIND"
		unbindBtn.ZIndex = 3
		unbindBtn.Parent = slotBtn
		addCorner(unbindBtn, 6)
		local unbindStroke = addStroke(unbindBtn, PALETTE.AccentDanger, 1.1, 0.2)

		unbindBtn.MouseEnter:Connect(function()
			if unbindBtn.Active then
				TweenService:Create(
					unbindBtn,
					TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ BackgroundColor3 = PALETTE.SurfaceButtonRedHover }
				):Play()
			end
		end)

		unbindBtn.MouseLeave:Connect(function()
			if unbindBtn.Active then
				TweenService:Create(
					unbindBtn,
					TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ BackgroundColor3 = PALETTE.SurfaceButtonRed }
				):Play()
			end
		end)

		local capturedSlot = slotIndex
		slotBtn.Activated:Connect(function()
			PodUIController:SelectSlot(capturedSlot)
		end)

		unbindBtn.Activated:Connect(function()
			PodUIController:RequestUninstallCT(capturedSlot)
		end)

		slotWidgets[slotIndex] = {
			RootButton = slotBtn,
			OuterStroke = outerStroke,
			RarityStripe = stripe,
			SlotBadgeLabel = badgeLabel,
			NameLabel = cardNameLabel,
			MetaLabel = metaLabel,
			IntegrityFill = intFill,
			IntegrityText = intLabel,
			UninstallButton = unbindBtn,
			UninstallStroke = unbindStroke,
		}
	end

	-- Center Binder Spine Ring Divider
	local spine = Instance.new("Frame")
	spine.Name = "BinderCenterSpine"
	spine.AnchorPoint = Vector2.new(0.5, 0)
	spine.Position = UDim2.new(0.40, 0, 0, 6)
	spine.Size = UDim2.new(0, 4, 1, -12)
	spine.BackgroundColor3 = PALETTE.BinderLeather
	spine.BorderSizePixel = 0
	spine.Parent = pagesArea
	addCorner(spine, 2)
	addStroke(spine, PALETTE.AccentGold, 1, 0.55)

	-- Right Page: Citadel Inventory Skill Cards (`Pillar == "CT"`)
	local rightPage = Instance.new("Frame")
	rightPage.Name = "RightInventoryPage"
	rightPage.Position = UDim2.new(0.40, 8, 0, 0)
	rightPage.Size = UDim2.new(0.60, -8, 1, 0)
	rightPage.BackgroundColor3 = PALETTE.SurfacePage
	rightPage.BackgroundTransparency = 0.16
	rightPage.BorderSizePixel = 0
	rightPage.Parent = pagesArea
	addCorner(rightPage, 9)
	addStroke(rightPage, PALETTE.BorderDim, 1.2, 0.35)

	local rightHeader = Instance.new("TextLabel")
	rightHeader.Name = "RightPageHeader"
	rightHeader.BackgroundTransparency = 1
	rightHeader.Position = UDim2.new(0, 12, 0, 8)
	rightHeader.Size = UDim2.new(1, -24, 0, 18)
	rightHeader.Font = Enum.Font.GothamBlack
	rightHeader.TextSize = 12
	rightHeader.TextXAlignment = Enum.TextXAlignment.Left
	rightHeader.TextColor3 = PALETTE.AccentCream
	rightHeader.Text = "BINDER SKILL CARDS  ->  TARGET SLOT 01"
	rightHeader.Parent = rightPage
	rightHeaderTitleLabel = rightHeader

	local rightHint = Instance.new("TextLabel")
	rightHint.Name = "RightPageHint"
	rightHint.BackgroundTransparency = 1
	rightHint.Position = UDim2.new(0, 12, 0, 26)
	rightHint.Size = UDim2.new(1, -24, 0, 14)
	rightHint.Font = Enum.Font.GothamMedium
	rightHint.TextSize = 10
	rightHint.TextXAlignment = Enum.TextXAlignment.Left
	rightHint.TextTruncate = Enum.TextTruncate.AtEnd
	rightHint.TextColor3 = PALETTE.TextSecondary
	rightHint.Text = "Choose an intact Skill Card to bind into the selected slot."
	rightHint.Parent = rightPage
	rightSubHintLabel = rightHint

	local invScroll = Instance.new("ScrollingFrame")
	invScroll.Name = "CTCardsScroll"
	invScroll.Position = UDim2.new(0, 8, 0, 44)
	invScroll.Size = UDim2.new(1, -16, 1, -52)
	invScroll.BackgroundColor3 = PALETTE.SurfacePrimary
	invScroll.BackgroundTransparency = 0.45
	invScroll.BorderSizePixel = 0
	invScroll.ScrollBarThickness = 5
	invScroll.ScrollBarImageColor3 = PALETTE.AccentGold
	invScroll.CanvasSize = UDim2.fromOffset(0, 0)
	invScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	invScroll.Parent = rightPage
	addCorner(invScroll, 8)
	ctInventoryScroll = invScroll

	local invPad = Instance.new("UIPadding")
	invPad.PaddingTop = UDim.new(0, 6)
	invPad.PaddingBottom = UDim.new(0, 6)
	invPad.PaddingLeft = UDim.new(0, 6)
	invPad.PaddingRight = UDim.new(0, 6)
	invPad.Parent = invScroll

	local invLayout = Instance.new("UIListLayout")
	invLayout.FillDirection = Enum.FillDirection.Vertical
	invLayout.SortOrder = Enum.SortOrder.LayoutOrder
	invLayout.Padding = UDim.new(0, 7)
	invLayout.Parent = invScroll

	local emptyNotice = Instance.new("TextLabel")
	emptyNotice.Name = "EmptyCTNotice"
	emptyNotice.Visible = false
	emptyNotice.AnchorPoint = Vector2.new(0.5, 0.5)
	emptyNotice.Position = UDim2.new(0.5, 0, 0.55, 0)
	emptyNotice.Size = UDim2.new(1, -36, 0, 56)
	emptyNotice.BackgroundTransparency = 1
	emptyNotice.Font = Enum.Font.GothamMedium
	emptyNotice.TextSize = 11
	emptyNotice.TextWrapped = true
	emptyNotice.TextColor3 = PALETTE.TextMuted
	emptyNotice.Text = "No Skill Cards (CT) in your Citadel Inventory."
	emptyNotice.Parent = rightPage
	emptyCTNoticeLabel = emptyNotice

	-- Footer Bar
	local footer = Instance.new("TextLabel")
	footer.Name = "PodFooterStatus"
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.new(0, 16, 1, -7)
	footer.Size = UDim2.new(1, -32, 0, 16)
	footer.BackgroundTransparency = 1
	footer.Font = Enum.Font.GothamMedium
	footer.TextSize = 10
	footer.TextXAlignment = Enum.TextXAlignment.Left
	footer.TextTruncate = Enum.TextTruncate.AtEnd
	footer.TextColor3 = PALETTE.TextMuted
	footer.Text = `Stand within {Config.Install.InteractDistance} studs of the Card Binder Pedestal during Skill Card binding.`
	footer.Parent = window
	footerStatusLabel = footer
end

local function handlePodStateEvent(rawPodId: any, rawState: any)
	if type(rawPodId) ~= "string" or type(rawState) ~= "string" then
		return
	end
	local state = VALID_POD_STATES[rawState]
	if state == nil then
		return
	end

	podStatesById[rawPodId] = state
	if state == "Installing" then
		podRitualStartedAt[rawPodId] = os.clock()
		podRitualDuration[rawPodId] = math.clamp(
			Config.Install.InstallDurationSeconds,
			Config.Install.MinSeconds,
			Config.Install.MaxSeconds
		)
	elseif state == "Uninstalling" then
		podRitualStartedAt[rawPodId] = os.clock()
		podRitualDuration[rawPodId] = math.max(0.5, Config.Install.UninstallDurationSeconds)
	end

	if isOpen and activePodId == rawPodId then
		if state == "Installing" or state == "Uninstalling" then
			setCinematicPeekMode(true)
		elseif state == "Idle" then
			setCinematicPeekMode(false)
		end
		if state == "Installed" then
			setFooterMessage("Skill Card successfully bound into your active deck!", PALETTE.AccentEmerald)
		elseif state == "Uninstalled" then
			setFooterMessage("Skill Card unbound and returned to Citadel Inventory.", PALETTE.AccentGold)
		end
		renderBinderUI()
	end
end

function PodUIController:Init(controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	for _, peerName in { "InventoryUIController", "LootCrateUIController", "CraftsmanUIController" } do
		local candidate = controllers[peerName]
		if type(candidate) == "table" and type(candidate.IsOpen) == "function" and type(candidate.Close) == "function" then
			table.insert(peerWindows, candidate :: ClosableUI)
		end
	end

	local remotes = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	installCTRemote = remotes:WaitForChild("InstallCT") :: RemoteEvent
	uninstallCTRemote = remotes:WaitForChild("UninstallCT") :: RemoteEvent
	podStateRemote = remotes:WaitForChild("PodState") :: RemoteEvent

	buildProceduralUI()
end

function PodUIController:Start()
	if isStarted then
		return
	end
	isStarted = true

	local stateRemote = podStateRemote
	if stateRemote ~= nil then
		stateRemote.OnClientEvent:Connect(handlePodStateEvent)
	end

	ProfileController:OnProfileUpdated(function(snapshot: ProfileSnapshot)
		currentSnapshot = snapshot
		if isOpen then
			renderBinderUI()
		end
	end)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, playerWhoTriggered: Player)
		if localPlayer == nil or playerWhoTriggered ~= localPlayer then
			return
		end
		local podModel, podId = resolveInstallPodFromPrompt(prompt)
		if podModel ~= nil and podId ~= nil then
			self:OpenPod(podModel, podId)
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if not isOpen or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			self:Close()
		elseif not gameProcessedEvent then
			if input.KeyCode == Enum.KeyCode.One and Config.CTSlots >= 1 then
				self:SelectSlot(1)
			elseif input.KeyCode == Enum.KeyCode.Two and Config.CTSlots >= 2 then
				self:SelectSlot(2)
			elseif input.KeyCode == Enum.KeyCode.Three and Config.CTSlots >= 3 then
				self:SelectSlot(3)
			elseif input.KeyCode == Enum.KeyCode.Four and Config.CTSlots >= 4 then
				self:SelectSlot(4)
			end
		end
	end)

	RunService.RenderStepped:Connect(stepOpenPodUI)
end

return PodUIController
