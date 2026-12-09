--!strict
-- Procedural Clean HxH Adventure / Card Binder Popup UI for dropped Loot Crates:
--   * Opens when the local Hunter triggers a LootCrate ProximityPrompt.
--   * Reads replicated model.Contents manifest (StringValue Name=Uuid, Value=ItemId, Attributes Rarity & Pillar).
--   * Renders official docs/NAMING.md Rarity colors (including ETERNAL hologram & ANOMALY monochrome glitch gradients).
--   * Fast per-item TAKE buttons + TAKE BEST quick-grab -> fires ClaimCrateItem(crateId, itemUuid).
--   * Auto-updates as items are claimed and auto-closes on empty/despawn/out-of-range/death.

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
export type Pillar = ItemTypes.Pillar
export type Element = ItemTypes.Element
export type ProfileSnapshot = ItemTypes.ProfileSnapshot

type InventoryUITarget = {
	IsOpen: (self: any) -> boolean,
	Close: (self: any) -> (),
}

type CrateItemEntry = {
	Uuid: string,
	ItemId: string,
	DisplayName: string,
	Rarity: Rarity,
	RarityOrder: number,
	Pillar: Pillar,
	Element: Element,
	SlotLabel: string?,
}

type AnimatedGradientEntry = {
	Rarity: Rarity,
	StripeGradient: UIGradient,
	TitleGradient: UIGradient,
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

local VALID_PILLARS: { [string]: Pillar } = {
	Rig = "Rig",
	CT = "CT",
	Shard = "Shard",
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
	SurfaceHeader = Color3.fromHex("#2C2925"),
	SurfaceSecondary = Color3.fromHex("#2E323D"),
	SurfaceCard = Color3.fromHex("#363B48"),
	SurfaceElevated = Color3.fromHex("#424858"),
	SurfaceButton = Color3.fromHex("#3D3526"),
	SurfaceButtonHover = Color3.fromHex("#4F442F"),
	SurfaceButtonDisabled = Color3.fromHex("#2A2D36"),
	BorderDim = Color3.fromHex("#52586A"),
	BorderSubtle = Color3.fromHex("#7A8296"),
	TextPrimary = Color3.fromHex("#F6EFE2"),
	TextSecondary = Color3.fromHex("#C8C2B4"),
	TextMuted = Color3.fromHex("#8E8A80"),
	AccentGold = Color3.fromHex("#E5C158"),
	AccentCream = Color3.fromHex("#F5ECD7"),
	AccentSilver = Color3.fromHex("#CBD2E1"),
	AccentHealthy = Color3.fromHex("#5EC269"),
	AccentWarning = Color3.fromHex("#E69F3B"),
	AccentDanger = Color3.fromHex("#D94B5A"),
}

local LootCrateUIController = {}

local localPlayer = Players.LocalPlayer
local claimCrateItemRemote: RemoteEvent? = nil
local inventoryUI: InventoryUITarget? = nil

local screenGui: ScreenGui? = nil
local popupWindow: Frame? = nil
local popupScale: UIScale? = nil
local timerBadgeLabel: TextLabel? = nil
local timerBadgeStroke: UIStroke? = nil
local crateSummaryLabel: TextLabel? = nil
local quickTakeButton: TextButton? = nil
local quickTakeStroke: UIStroke? = nil
local itemListScroll: ScrollingFrame? = nil
local emptyNoticeLabel: TextLabel? = nil
local statusFooterLabel: TextLabel? = nil

local activeCrateModel: Model? = nil
local activeCrateId: string? = nil
local activeContentsFolder: Folder? = nil
local activeCrateConnections: { RBXScriptConnection } = {}
local sortedEntries: { CrateItemEntry } = {}
local animatedGradients: { AnimatedGradientEntry } = {}
local pendingClaimsByUuid: { [string]: number } = {}

local currentHaulCount = 0
local lastClaimSentAt = 0
local queuedClaimScheduled = false
local queuedCrateId: string? = nil
local queuedItemUuid: string? = nil

local isOpen = false
local openAnimToken = 0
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

local function clearCrateConnections()
	for _, conn in activeCrateConnections do
		conn:Disconnect()
	end
	table.clear(activeCrateConnections)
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

local function getCrateAnchorPosition(crateModel: Model): Vector3?
	local body = crateModel:FindFirstChild("Body")
	if body ~= nil and body:IsA("BasePart") then
		return body.Position
	end
	if crateModel.PrimaryPart ~= nil then
		return crateModel.PrimaryPart.Position
	end
	return crateModel:GetPivot().Position
end

local function resolveLootCrateFromPrompt(prompt: ProximityPrompt): (Model?, string?, Folder?)
	local current: Instance? = prompt.Parent
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") then
			local crateIdAttr = current:GetAttribute("CrateId")
			local contents = current:FindFirstChild("Contents")
			if
				type(crateIdAttr) == "string"
				and crateIdAttr ~= ""
				and contents ~= nil
				and contents:IsA("Folder")
			then
				return current, crateIdAttr, contents
			end
		end
		current = current.Parent
	end
	return nil, nil, nil
end

local function collectSortedCrateEntries(contentsFolder: Folder): { CrateItemEntry }
	local entries: { CrateItemEntry } = {}
	local now = os.clock()

	for uuid, claimedAt in pendingClaimsByUuid do
		if (now - claimedAt) > 0.75 then
			pendingClaimsByUuid[uuid] = nil
		end
	end

	for _, child in contentsFolder:GetChildren() do
		if child:IsA("StringValue") and child.Name ~= "" and child.Value ~= "" then
			local uuid = child.Name
			local itemId = child.Value
			local catalogEntry = ItemCatalog.GetEntry(itemId)

			local attrRarity = child:GetAttribute("Rarity")
			local resolvedRarity: Rarity = if type(attrRarity) == "string" and VALID_RARITIES[attrRarity] ~= nil
				then VALID_RARITIES[attrRarity]
				elseif catalogEntry ~= nil then catalogEntry.Rarity
				else "SCRAP"

			local attrPillar = child:GetAttribute("Pillar")
			local resolvedPillar: Pillar = if type(attrPillar) == "string" and VALID_PILLARS[attrPillar] ~= nil
				then VALID_PILLARS[attrPillar]
				elseif catalogEntry ~= nil then catalogEntry.Pillar
				else "Rig"

			local resolvedElement: Element = if catalogEntry ~= nil then catalogEntry.Element else "PYRO"
			local rarityVisual = ItemCatalog.GetRarityVisual(resolvedRarity)

			table.insert(entries, {
				Uuid = uuid,
				ItemId = itemId,
				DisplayName = ItemCatalog.GetDisplayName(itemId),
				Rarity = resolvedRarity,
				RarityOrder = rarityVisual.Order,
				Pillar = resolvedPillar,
				Element = resolvedElement,
				SlotLabel = if catalogEntry ~= nil then catalogEntry.Slot else nil,
			})
		end
	end

	table.sort(entries, function(a: CrateItemEntry, b: CrateItemEntry): boolean
		if a.RarityOrder ~= b.RarityOrder then
			return a.RarityOrder > b.RarityOrder
		end
		if a.DisplayName ~= b.DisplayName then
			return a.DisplayName < b.DisplayName
		end
		return a.Uuid < b.Uuid
	end)

	return entries
end

local renderCrateContents: () -> ()

local function sendClaimImmediate(crateId: string, itemUuid: string, rarityHint: Rarity?)
	local remote = claimCrateItemRemote
	if remote == nil then
		return
	end
	lastClaimSentAt = os.clock()
	pendingClaimsByUuid[itemUuid] = lastClaimSentAt
	remote:FireServer(crateId, itemUuid)

	if rarityHint ~= nil then
		local soundKey = if RARE_SOUND_TIERS[rarityHint]
			then AssetRegistry.Sounds.DropRare
			else AssetRegistry.Sounds.DropCommon
		playRegistrySound(soundKey, 0.45)
	end
end

function LootCrateUIController:RequestClaimItem(crateId: string, itemUuid: string, rarityHint: Rarity?)
	if
		type(crateId) ~= "string"
		or crateId == ""
		or string.len(crateId) > Config.Inventory.MaxUuidLength
		or type(itemUuid) ~= "string"
		or itemUuid == ""
		or string.len(itemUuid) > Config.Inventory.MaxUuidLength
	then
		return
	end

	if currentHaulCount >= Config.Inventory.MaxHaulItems then
		if statusFooterLabel ~= nil then
			statusFooterLabel.Text = `Haul is full ({Config.Inventory.MaxHaulItems}/{Config.Inventory.MaxHaulItems})! Extract at Citadel first.`
			statusFooterLabel.TextColor3 = PALETTE.AccentDanger
		end
		return
	end

	local now = os.clock()
	local minGap = Config.RateLimits.ClaimCrateItemSeconds + 0.02
	local elapsed = now - lastClaimSentAt

	if elapsed >= minGap then
		sendClaimImmediate(crateId, itemUuid, rarityHint)
		renderCrateContents()
		return
	end

	-- Queue the latest rapid click right after the rate-limit window so fast multi-item looting never drops silently.
	pendingClaimsByUuid[itemUuid] = now
	queuedCrateId = crateId
	queuedItemUuid = itemUuid
	renderCrateContents()

	if not queuedClaimScheduled then
		queuedClaimScheduled = true
		local waitTime = math.max(0.03, minGap - elapsed)
		task.delay(waitTime, function()
			queuedClaimScheduled = false
			local nextCrate = queuedCrateId
			local nextUuid = queuedItemUuid
			queuedCrateId = nil
			queuedItemUuid = nil
			if
				isOpen
				and nextCrate ~= nil
				and nextUuid ~= nil
				and activeCrateId == nextCrate
				and activeContentsFolder ~= nil
				and activeContentsFolder:FindFirstChild(nextUuid) ~= nil
			then
				sendClaimImmediate(nextCrate, nextUuid, rarityHint)
				renderCrateContents()
			end
		end)
	end
end

function LootCrateUIController:RequestClaimBestItem()
	local crateId = activeCrateId
	if not isOpen or crateId == nil then
		return
	end
	for _, entry in sortedEntries do
		if pendingClaimsByUuid[entry.Uuid] == nil then
			self:RequestClaimItem(crateId, entry.Uuid, entry.Rarity)
			return
		end
	end
	if #sortedEntries > 0 then
		local top = sortedEntries[1]
		self:RequestClaimItem(crateId, top.Uuid, top.Rarity)
	end
end

renderCrateContents = function()
	local scroll = itemListScroll
	local summary = crateSummaryLabel
	local emptyLabel = emptyNoticeLabel
	local quickBtn = quickTakeButton
	local quickStroke = quickTakeStroke
	local footer = statusFooterLabel
	local contents = activeContentsFolder
	local crateId = activeCrateId

	if scroll == nil or summary == nil or emptyLabel == nil then
		return
	end

	for _, child in scroll:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	table.clear(animatedGradients)

	if contents == nil or contents.Parent == nil or crateId == nil then
		table.clear(sortedEntries)
		emptyLabel.Visible = true
		return
	end

	sortedEntries = collectSortedCrateEntries(contents)
	local count = #sortedEntries
	local maxHaul = Config.Inventory.MaxHaulItems
	local haulFull = currentHaulCount >= maxHaul

	summary.Text = `{count} Item(s) Inside  •  Haul: {currentHaulCount}/{maxHaul}`
	summary.TextColor3 = if haulFull then PALETTE.AccentDanger else PALETTE.TextSecondary

	if quickBtn ~= nil and quickStroke ~= nil then
		local canQuickTake = count > 0 and not haulFull
		quickBtn.Active = canQuickTake
		quickBtn.BackgroundColor3 = if canQuickTake then PALETTE.SurfaceButton else PALETTE.SurfaceButtonDisabled
		quickBtn.TextColor3 = if canQuickTake then PALETTE.AccentGold else PALETTE.TextMuted
		quickBtn.Text = if isTouchOnlyPreferred() then "TAKE BEST" else "TAKE BEST [F]"
		quickStroke.Color = if canQuickTake then PALETTE.AccentGold else PALETTE.BorderDim
	end

	if footer ~= nil then
		if haulFull then
			footer.Text = `Haul Full ({currentHaulCount}/{maxHaul}) — Extract to The Citadel to free space!`
			footer.TextColor3 = PALETTE.AccentDanger
		else
			footer.Text = `First-come atomic claim into Haul • Stay within {Config.LootCrate.ClaimDistance} studs`
			footer.TextColor3 = PALETTE.TextMuted
		end
	end

	emptyLabel.Visible = (count == 0)

	for index, entry in sortedEntries do
		local rarityVisual = ItemCatalog.GetRarityVisual(entry.Rarity)
		local elementVisual = ItemCatalog.GetElementVisual(entry.Element)
		local isPending = pendingClaimsByUuid[entry.Uuid] ~= nil

		local pillarTag = if entry.Pillar == "CT"
			then "SKILL CARD"
			elseif entry.Pillar == "Shard" then "RELIC SHARD"
			elseif entry.SlotLabel ~= nil then `HUNTER RIG ({string.upper(entry.SlotLabel)})`
			else "HUNTER RIG"

		local row = Instance.new("Frame")
		row.Name = `CrateItem_{index}`
		row.LayoutOrder = index
		row.Size = UDim2.new(1, -6, 0, 62)
		row.BackgroundColor3 = PALETTE.SurfaceCard
		row.BackgroundTransparency = 0.04
		row.BorderSizePixel = 0
		row.Parent = scroll
		addCorner(row, 7)
		addStroke(row, rarityVisual.Color, 1.3, 0.2)

		local innerTrim = Instance.new("Frame")
		innerTrim.Name = "BinderRowTrim"
		innerTrim.BackgroundTransparency = 1
		innerTrim.Position = UDim2.new(0, 3, 0, 3)
		innerTrim.Size = UDim2.new(1, -6, 1, -6)
		innerTrim.Parent = row
		addCorner(innerTrim, 5)
		addStroke(innerTrim, PALETTE.AccentSilver, 1, 0.8)

		-- Left Rarity Ribbon
		local stripe = Instance.new("Frame")
		stripe.Name = "RarityStripe"
		stripe.Position = UDim2.new(0, 7, 0, 7)
		stripe.Size = UDim2.new(0, 5, 1, -14)
		stripe.BackgroundColor3 = if rarityVisual.Gradient ~= nil then Color3.new(1, 1, 1) else rarityVisual.Color
		stripe.BorderSizePixel = 0
		stripe.Parent = row
		addCorner(stripe, 2)

		local stripeGrad: UIGradient? = nil
		if rarityVisual.Gradient ~= nil then
			local grad = Instance.new("UIGradient")
			grad.Color = rarityVisual.Gradient
			grad.Rotation = 90
			grad.Parent = stripe
			stripeGrad = grad
		end

		-- Element Emblem Box
		local elemBox = Instance.new("Frame")
		elemBox.Name = "ElementEmblem"
		elemBox.AnchorPoint = Vector2.new(0, 0.5)
		elemBox.Position = UDim2.new(0, 18, 0.5, 0)
		elemBox.Size = UDim2.new(0, 34, 0, 36)
		elemBox.BackgroundColor3 = PALETTE.SurfacePrimary
		elemBox.BorderSizePixel = 0
		elemBox.Parent = row
		addCorner(elemBox, 6)
		addStroke(elemBox, elementVisual.Color, 1.1, 0.28)

		local elemGlyph = Instance.new("TextLabel")
		elemGlyph.BackgroundTransparency = 1
		elemGlyph.Size = UDim2.fromScale(1, 1)
		elemGlyph.Font = Enum.Font.GothamBlack
		elemGlyph.TextSize = 11
		elemGlyph.TextColor3 = elementVisual.Color
		elemGlyph.Text = elementVisual.Glyph
		elemGlyph.Parent = elemBox

		-- Item Title (colored by Rarity)
		local nameLabel = Instance.new("TextLabel")
		nameLabel.Name = "ItemTitle"
		nameLabel.BackgroundTransparency = 1
		nameLabel.Position = UDim2.new(0, 60, 0, 9)
		nameLabel.Size = UDim2.new(1, -152, 0, 20)
		nameLabel.Font = Enum.Font.GothamBold
		nameLabel.TextSize = 13
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
		nameLabel.TextColor3 = if rarityVisual.Gradient ~= nil then Color3.new(1, 1, 1) else rarityVisual.Color
		nameLabel.Text = entry.DisplayName
		nameLabel.Parent = row

		local titleGrad: UIGradient? = nil
		if rarityVisual.Gradient ~= nil then
			local grad = Instance.new("UIGradient")
			grad.Color = rarityVisual.Gradient
			grad.Rotation = 12
			grad.Parent = nameLabel
			titleGrad = grad
		end

		if stripeGrad ~= nil and titleGrad ~= nil then
			table.insert(animatedGradients, {
				Rarity = entry.Rarity,
				StripeGradient = stripeGrad,
				TitleGradient = titleGrad,
			})
		end

		-- Rarity & Pillar Meta Line
		local metaLabel = Instance.new("TextLabel")
		metaLabel.Name = "ItemMeta"
		metaLabel.BackgroundTransparency = 1
		metaLabel.Position = UDim2.new(0, 60, 0, 31)
		metaLabel.Size = UDim2.new(1, -152, 0, 18)
		metaLabel.Font = Enum.Font.GothamSemibold
		metaLabel.TextSize = 10
		metaLabel.TextXAlignment = Enum.TextXAlignment.Left
		metaLabel.TextTruncate = Enum.TextTruncate.AtEnd
		metaLabel.TextColor3 = PALETTE.TextSecondary
		metaLabel.Text = `[{entry.Rarity}]  •  {pillarTag}  •  {entry.Element}`
		metaLabel.Parent = row

		-- Fast Claim Button (`ClaimCrateItem(crateId, itemUuid)`)
		local takeBtn = Instance.new("TextButton")
		takeBtn.Name = "TakeItemButton"
		takeBtn.AutoButtonColor = false
		takeBtn.AnchorPoint = Vector2.new(1, 0.5)
		takeBtn.Position = UDim2.new(1, -10, 0.5, 0)
		takeBtn.Size = UDim2.new(0, 76, 0, 36)
		takeBtn.BackgroundColor3 = if haulFull or isPending
			then PALETTE.SurfaceButtonDisabled
			else PALETTE.SurfaceButton
		takeBtn.BorderSizePixel = 0
		takeBtn.Font = Enum.Font.GothamBlack
		takeBtn.TextSize = 11
		takeBtn.TextColor3 = if haulFull
			then PALETTE.TextMuted
			elseif isPending then PALETTE.AccentCream
			else PALETTE.AccentGold
		takeBtn.Text = if haulFull then "FULL" elseif isPending then "..." else "TAKE"
		takeBtn.Active = not haulFull and not isPending
		takeBtn.Parent = row
		addCorner(takeBtn, 6)
		addStroke(
			takeBtn,
			if haulFull or isPending then PALETTE.BorderDim else rarityVisual.Color,
			1.2,
			0.22
		)

		takeBtn.MouseEnter:Connect(function()
			if takeBtn.Active then
				TweenService:Create(
					takeBtn,
					TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ BackgroundColor3 = PALETTE.SurfaceButtonHover }
				):Play()
			end
		end)

		takeBtn.MouseLeave:Connect(function()
			if takeBtn.Active then
				TweenService:Create(
					takeBtn,
					TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ BackgroundColor3 = PALETTE.SurfaceButton }
				):Play()
			end
		end)

		local targetCrateId = crateId
		local targetUuid = entry.Uuid
		local targetRarity = entry.Rarity
		takeBtn.Activated:Connect(function()
			LootCrateUIController:RequestClaimItem(targetCrateId, targetUuid, targetRarity)
		end)
	end
end

function LootCrateUIController:IsOpen(): boolean
	return isOpen
end

function LootCrateUIController:Close()
	if not isOpen then
		return
	end

	isOpen = false
	openAnimToken += 1
	local myToken = openAnimToken

	clearCrateConnections()
	activeCrateModel = nil
	activeCrateId = nil
	activeContentsFolder = nil
	table.clear(sortedEntries)
	table.clear(animatedGradients)
	table.clear(pendingClaimsByUuid)

	local window = popupWindow
	local scale = popupScale
	if window == nil or scale == nil then
		return
	end

	local closeInfo = TweenInfo.new(Config.UI.TweenCloseSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local fadeTween = TweenService:Create(window, closeInfo, { BackgroundTransparency = 0.45 })
	TweenService:Create(scale, closeInfo, { Scale = 0.94 }):Play()
	fadeTween:Play()

	fadeTween.Completed:Connect(function()
		if openAnimToken == myToken and not isOpen then
			window.Visible = false
		end
	end)
end

function LootCrateUIController:OpenCrate(crateModel: Model, crateId: string, contentsFolder: Folder)
	local root = getAliveLocalRoot()
	if root == nil then
		return
	end

	local cratePos = getCrateAnchorPosition(crateModel)
	if cratePos ~= nil and (root.Position - cratePos).Magnitude > (Config.LootCrate.ClaimDistance + Config.UI.CrateAutoCloseBufferStuds) then
		return
	end

	local inv = inventoryUI
	if inv ~= nil and inv:IsOpen() then
		inv:Close()
	end

	clearCrateConnections()
	table.clear(pendingClaimsByUuid)

	activeCrateModel = crateModel
	activeCrateId = crateId
	activeContentsFolder = contentsFolder
	isOpen = true
	openAnimToken += 1

	table.insert(
		activeCrateConnections,
		contentsFolder.ChildAdded:Connect(function()
			if isOpen and activeContentsFolder == contentsFolder then
				renderCrateContents()
			end
		end)
	)

	table.insert(
		activeCrateConnections,
		contentsFolder.ChildRemoved:Connect(function(removedChild: Instance)
			pendingClaimsByUuid[removedChild.Name] = nil
			if not isOpen or activeContentsFolder ~= contentsFolder then
				return
			end
			if #contentsFolder:GetChildren() == 0 then
				self:Close()
			else
				renderCrateContents()
			end
		end)
	)

	table.insert(
		activeCrateConnections,
		crateModel.AncestryChanged:Connect(function(_, newParent: Instance?)
			if newParent == nil and activeCrateModel == crateModel then
				self:Close()
			end
		end)
	)

	renderCrateContents()

	local window = popupWindow
	local scale = popupScale
	if window ~= nil and scale ~= nil then
		window.Visible = true
		window.BackgroundTransparency = 0.25
		scale.Scale = 0.94

		local openInfo = TweenInfo.new(Config.UI.TweenOpenSeconds, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		TweenService:Create(window, openInfo, { BackgroundTransparency = 0.03 }):Play()
		TweenService:Create(scale, openInfo, { Scale = 1.0 }):Play()
	end
end

local function stepOpenCratePopup()
	if not isOpen then
		return
	end

	local inv = inventoryUI
	if inv ~= nil and inv:IsOpen() then
		LootCrateUIController:Close()
		return
	end

	local crateModel = activeCrateModel
	local contents = activeContentsFolder
	if crateModel == nil or crateModel.Parent == nil or contents == nil or contents.Parent == nil then
		LootCrateUIController:Close()
		return
	end

	local root = getAliveLocalRoot()
	if root == nil then
		LootCrateUIController:Close()
		return
	end

	local cratePos = getCrateAnchorPosition(crateModel)
	local maxAllowedDistance = Config.LootCrate.ClaimDistance + Config.UI.CrateAutoCloseBufferStuds
	if cratePos ~= nil and (root.Position - cratePos).Magnitude > maxAllowedDistance then
		LootCrateUIController:Close()
		return
	end

	-- Update live despawn timer badge
	local expiresAttr = crateModel:GetAttribute("ExpiresAt")
	if type(expiresAttr) == "number" and timerBadgeLabel ~= nil and timerBadgeStroke ~= nil then
		local remaining = math.max(0, expiresAttr - Workspace:GetServerTimeNow())
		if remaining <= 0 then
			LootCrateUIController:Close()
			return
		end
		local secs = math.ceil(remaining)
		timerBadgeLabel.Text = `{secs}s left`
		local timerColor = if secs <= 7
			then PALETTE.AccentDanger
			elseif secs <= 15 then PALETTE.AccentWarning
			else PALETTE.AccentGold
		timerBadgeLabel.TextColor3 = timerColor
		timerBadgeStroke.Color = timerColor
	end

	-- Shimmer ETERNAL hologram & ANOMALY monochrome glitch gradients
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

	local existing = playerGui:FindFirstChild("AetherLootCrateGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "AetherLootCrateGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 16
	gui.Parent = playerGui
	screenGui = gui

	-- Tactical floating Clean HxH Adventure / Card Binder Loot Crate window (no blackout backdrop so Hunters retain PvP awareness)
	local window = Instance.new("Frame")
	window.Name = "LootCratePopup"
	window.Visible = false
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.new(0.5, 0, 0.45, 0)
	window.Size = UDim2.new(0.9, 0, 0.66, 0)
	window.BackgroundColor3 = PALETTE.SurfacePrimary
	window.BackgroundTransparency = 0.03
	window.BorderSizePixel = 0
	window.Parent = gui
	addCorner(window, 10)
	addStroke(window, PALETTE.AccentGold, 1.5, 0.2)
	popupWindow = window

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(310, 250)
	sizeConstraint.MaxSize = Vector2.new(416, 360)
	sizeConstraint.Parent = window

	local scale = Instance.new("UIScale")
	scale.Scale = 1.0
	scale.Parent = window
	popupScale = scale

	local innerBorder = Instance.new("Frame")
	innerBorder.Name = "BinderFrameBorder"
	innerBorder.BackgroundTransparency = 1
	innerBorder.Position = UDim2.new(0, 4, 0, 4)
	innerBorder.Size = UDim2.new(1, -8, 1, -8)
	innerBorder.Parent = window
	addCorner(innerBorder, 8)
	addStroke(innerBorder, PALETTE.AccentSilver, 1, 0.78)

	-- Header Bar
	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, 0, 0, 44)
	header.BackgroundColor3 = PALETTE.SurfaceHeader
	header.BackgroundTransparency = 0.06
	header.BorderSizePixel = 0
	header.Parent = window
	addCorner(header, 10)

	local headerRule = Instance.new("Frame")
	headerRule.Name = "GoldDivider"
	headerRule.Position = UDim2.new(0, 12, 1, -2)
	headerRule.Size = UDim2.new(1, -24, 0, 2)
	headerRule.BackgroundColor3 = PALETTE.AccentGold
	headerRule.BackgroundTransparency = 0.32
	headerRule.BorderSizePixel = 0
	headerRule.Parent = header

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "CrateTitle"
	titleLabel.BackgroundTransparency = 1
	titleLabel.Position = UDim2.new(0, 14, 0, 0)
	titleLabel.Size = UDim2.new(0, 150, 1, 0)
	titleLabel.Font = Enum.Font.GothamBlack
	titleLabel.TextSize = 15
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextColor3 = PALETTE.AccentCream
	titleLabel.Text = "LOOT CRATE"
	titleLabel.Parent = header

	local timerPill = Instance.new("Frame")
	timerPill.Name = "DespawnTimerPill"
	timerPill.AnchorPoint = Vector2.new(1, 0.5)
	timerPill.Position = UDim2.new(1, -48, 0.5, 0)
	timerPill.Size = UDim2.new(0, 74, 0, 24)
	timerPill.BackgroundColor3 = PALETTE.SurfacePrimary
	timerPill.BorderSizePixel = 0
	timerPill.Parent = header
	addCorner(timerPill, 6)
	timerBadgeStroke = addStroke(timerPill, PALETTE.AccentGold, 1, 0.35)

	local timerText = Instance.new("TextLabel")
	timerText.BackgroundTransparency = 1
	timerText.Size = UDim2.fromScale(1, 1)
	timerText.Font = Enum.Font.GothamBold
	timerText.TextSize = 11
	timerText.TextColor3 = PALETTE.AccentGold
	timerText.Text = "60s left"
	timerText.Parent = timerPill
	timerBadgeLabel = timerText

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -12, 0.5, 0)
	closeBtn.Size = UDim2.new(0, 28, 0, 28)
	closeBtn.BackgroundColor3 = PALETTE.SurfaceSecondary
	closeBtn.BorderSizePixel = 0
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextSize = 12
	closeBtn.TextColor3 = PALETTE.AccentCream
	closeBtn.Text = "X"
	closeBtn.Parent = header
	addCorner(closeBtn, 6)
	addStroke(closeBtn, PALETTE.BorderSubtle, 1, 0.35)

	closeBtn.Activated:Connect(function()
		LootCrateUIController:Close()
	end)

	-- Sub-header Tactical Bar (Item count + Haul count + Quick Take Best button)
	local subBar = Instance.new("Frame")
	subBar.Name = "TacticalBar"
	subBar.Position = UDim2.new(0, 12, 0, 50)
	subBar.Size = UDim2.new(1, -24, 0, 32)
	subBar.BackgroundTransparency = 1
	subBar.Parent = window

	local summary = Instance.new("TextLabel")
	summary.Name = "CrateSummary"
	summary.BackgroundTransparency = 1
	summary.Position = UDim2.new(0, 2, 0, 0)
	summary.Size = UDim2.new(1, -126, 1, 0)
	summary.Font = Enum.Font.GothamSemibold
	summary.TextSize = 11
	summary.TextXAlignment = Enum.TextXAlignment.Left
	summary.TextTruncate = Enum.TextTruncate.AtEnd
	summary.TextColor3 = PALETTE.TextSecondary
	summary.Text = `0 Item(s) Inside  •  Haul: 0/{Config.Inventory.MaxHaulItems}`
	summary.Parent = subBar
	crateSummaryLabel = summary

	local quickBtn = Instance.new("TextButton")
	quickBtn.Name = "QuickTakeBestButton"
	quickBtn.AutoButtonColor = false
	quickBtn.AnchorPoint = Vector2.new(1, 0.5)
	quickBtn.Position = UDim2.new(1, 0, 0.5, 0)
	quickBtn.Size = UDim2.new(0, 114, 0, 28)
	quickBtn.BackgroundColor3 = PALETTE.SurfaceButton
	quickBtn.BorderSizePixel = 0
	quickBtn.Font = Enum.Font.GothamBlack
	quickBtn.TextSize = 10
	quickBtn.TextColor3 = PALETTE.AccentGold
	quickBtn.Text = if isTouchOnlyPreferred() then "TAKE BEST" else "TAKE BEST [F]"
	quickBtn.Parent = subBar
	addCorner(quickBtn, 6)
	quickTakeStroke = addStroke(quickBtn, PALETTE.AccentGold, 1.1, 0.25)
	quickTakeButton = quickBtn

	quickBtn.Activated:Connect(function()
		LootCrateUIController:RequestClaimBestItem()
	end)

	-- Item List ScrollingFrame
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "CrateContentsScroll"
	scroll.Position = UDim2.new(0, 12, 0, 86)
	scroll.Size = UDim2.new(1, -24, 1, -114)
	scroll.BackgroundColor3 = PALETTE.SurfaceSecondary
	scroll.BackgroundTransparency = 0.35
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 5
	scroll.ScrollBarImageColor3 = PALETTE.AccentGold
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = window
	addCorner(scroll, 8)
	addStroke(scroll, PALETTE.BorderDim, 1, 0.45)
	itemListScroll = scroll

	local scrollPadding = Instance.new("UIPadding")
	scrollPadding.PaddingTop = UDim.new(0, 6)
	scrollPadding.PaddingBottom = UDim.new(0, 6)
	scrollPadding.PaddingLeft = UDim.new(0, 6)
	scrollPadding.PaddingRight = UDim.new(0, 6)
	scrollPadding.Parent = scroll

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 6)
	listLayout.Parent = scroll

	local emptyLabel = Instance.new("TextLabel")
	emptyLabel.Name = "EmptyCrateNotice"
	emptyLabel.Visible = false
	emptyLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	emptyLabel.Position = UDim2.new(0.5, 0, 0.5, 10)
	emptyLabel.Size = UDim2.new(1, -40, 0, 36)
	emptyLabel.BackgroundTransparency = 1
	emptyLabel.Font = Enum.Font.GothamMedium
	emptyLabel.TextSize = 12
	emptyLabel.TextColor3 = PALETTE.TextMuted
	emptyLabel.Text = "All items in this Loot Crate have been claimed."
	emptyLabel.Parent = window
	emptyNoticeLabel = emptyLabel

	-- Footer Notice
	local footer = Instance.new("TextLabel")
	footer.Name = "CrateFooterNotice"
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.new(0, 14, 1, -7)
	footer.Size = UDim2.new(1, -28, 0, 16)
	footer.BackgroundTransparency = 1
	footer.Font = Enum.Font.GothamMedium
	footer.TextSize = 10
	footer.TextXAlignment = Enum.TextXAlignment.Left
	footer.TextTruncate = Enum.TextTruncate.AtEnd
	footer.TextColor3 = PALETTE.TextMuted
	footer.Text = `First-come atomic claim into Haul • Stay within {Config.LootCrate.ClaimDistance} studs`
	footer.Parent = window
	statusFooterLabel = footer
end

function LootCrateUIController:Init(controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	local invCandidate = controllers["InventoryUIController"]
	if type(invCandidate) == "table" then
		inventoryUI = invCandidate :: InventoryUITarget
	end

	local remotes = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	claimCrateItemRemote = remotes:WaitForChild("ClaimCrateItem") :: RemoteEvent

	buildProceduralUI()
end

function LootCrateUIController:Start()
	if isStarted then
		return
	end
	isStarted = true

	ProfileController:OnProfileUpdated(function(snapshot: ProfileSnapshot)
		currentHaulCount = #snapshot.Haul
		if isOpen then
			renderCrateContents()
		end
	end)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, playerWhoTriggered: Player)
		if localPlayer == nil or playerWhoTriggered ~= localPlayer then
			return
		end
		local crateModel, crateId, contentsFolder = resolveLootCrateFromPrompt(prompt)
		if crateModel ~= nil and crateId ~= nil and contentsFolder ~= nil then
			self:OpenCrate(crateModel, crateId, contentsFolder)
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if not isOpen or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			self:Close()
		elseif not gameProcessedEvent and input.KeyCode == Enum.KeyCode.F then
			self:RequestClaimBestItem()
		end
	end)

	RunService.RenderStepped:Connect(stepOpenCratePopup)
end

return LootCrateUIController
