--!strict
-- Procedural 3D Prefab Builder for Phase 5 (HxH / Greed Island Natural Adventure Theme):
-- Pure visual/geometry constructor for The Citadel interactive stations:
--   1. Model `InstallPod` (CONTRACTS.md §3):
--      - Styled as an Ancient Greed Island Card Binder Pedestal & Stone Spell Altar (NO sci-fi iron tube!).
--      - Preserves 100% required contract Parts & Attribute:
--          * `StandPoint`  (stone floor seal pad in front of pedestal where Hunter stands during ritual)
--          * `PodLight`    (luminous carved spell crystal / ancient rune crest)
--          * `InteractPart`(carved Binder lectern face containing `ProximityPrompt`)
--          * `CTPort`      (gold-framed recessed Skill Card slot cradle atop the open ancient Card Binder)
--          * `GlassLid`    (translucent warm crystal/light protective ritual dome over the binder pedestal)
--          * Attribute `PodId` (`"pod_01"`, `"pod_02"`, ...)
--   2. Model `NPCTechnician`:
--      - Styled as a Hunter Craftsman / Relic Appraiser in front of The Citadel's Gear & Appraisal shop,
--        complete with crafting workbench, leather smith apron, magnifying appraiser monocle, Nano-Kit tools,
--        overhead nameplate, and `ProximityPrompt` for Rig Repair / Appraisal interaction.
-- Contains ZERO server gameplay, inventory, or remote logic.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

export type InstallPodBuildOptions = {
	PodId: string,
	CFrame: CFrame?,
	ActionText: string?,
	ObjectText: string?,
	MaxActivationDistance: number?,
}

export type NPCTechnicianBuildOptions = {
	NpcId: string?,
	DisplayName: string?,
	RoleTitle: string?,
	CFrame: CFrame?,
	IncludeWorkbench: boolean?,
	ActionText: string?,
	ObjectText: string?,
	MaxActivationDistance: number?,
}

local ALTAR_LIMESTONE = Color3.fromRGB(218, 206, 182)
local ALTAR_STONE_DARK = Color3.fromRGB(172, 158, 136)
local ALTAR_MOSS_ACCENT = Color3.fromRGB(98, 152, 82)
local BINDER_EMERALD = Color3.fromRGB(46, 122, 84)
local BINDER_LEATHER = Color3.fromRGB(108, 68, 40)
local PARCHMENT_CREAM = Color3.fromRGB(246, 236, 210)
local RELIC_GOLD = Color3.fromRGB(226, 186, 84)
local RUNE_AZURE_GLOW = Color3.fromRGB(112, 222, 242)
local RITUAL_DOME_TINT = Color3.fromRGB(248, 234, 184)

local CitadelPrefabBuilder = {}

local function createPart(props: {
	Name: string,
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3,
	Material: Enum.Material,
	Transparency: number?,
	Shape: Enum.PartType?,
	Anchored: boolean?,
	CanCollide: boolean?,
	CanQuery: boolean?,
	CanTouch: boolean?,
	CastShadow: boolean?,
	Massless: boolean?,
	Parent: Instance?,
}): Part
	local part = Instance.new("Part")
	part.Name = props.Name
	part.Size = props.Size
	part.CFrame = props.CFrame
	part.Color = props.Color
	part.Material = props.Material
	part.Transparency = props.Transparency or 0
	if props.Shape ~= nil then
		part.Shape = props.Shape
	end
	part.Anchored = if props.Anchored ~= nil then props.Anchored else true
	part.CanCollide = if props.CanCollide ~= nil then props.CanCollide else true
	part.CanQuery = if props.CanQuery ~= nil then props.CanQuery else true
	part.CanTouch = if props.CanTouch ~= nil then props.CanTouch else false
	if props.CastShadow ~= nil then
		part.CastShadow = props.CastShadow
	end
	part.Massless = if props.Massless ~= nil then props.Massless else false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if props.Parent ~= nil then
		part.Parent = props.Parent
	end
	return part
end

local function createWedge(props: {
	Name: string,
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3,
	Material: Enum.Material,
	Anchored: boolean?,
	CanCollide: boolean?,
	Parent: Instance?,
}): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Name = props.Name
	wedge.Size = props.Size
	wedge.CFrame = props.CFrame
	wedge.Color = props.Color
	wedge.Material = props.Material
	wedge.Anchored = if props.Anchored ~= nil then props.Anchored else true
	wedge.CanCollide = if props.CanCollide ~= nil then props.CanCollide else true
	wedge.CanQuery = true
	wedge.CanTouch = false
	wedge.TopSurface = Enum.SurfaceType.Smooth
	wedge.BottomSurface = Enum.SurfaceType.Smooth
	if props.Parent ~= nil then
		wedge.Parent = props.Parent
	end
	return wedge
end

local function createOverheadTag(head: BasePart, displayName: string, roleTitle: string): BillboardGui
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "NPCOverheadTag"
	billboard.Adornee = head
	billboard.AlwaysOnTop = false
	billboard.MaxDistance = 65
	billboard.Size = UDim2.fromOffset(168, 42)
	billboard.StudsOffset = Vector3.new(0, 2.3, 0)
	billboard.Parent = head

	local card = Instance.new("Frame")
	card.Name = "BinderBadge"
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Color3.fromRGB(246, 237, 214)
	card.BackgroundTransparency = 0.06
	card.BorderSizePixel = 0
	card.Parent = billboard

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(122, 86, 48)
	stroke.Thickness = 2
	stroke.Parent = card

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "NameLabel"
	nameLabel.Size = UDim2.new(1, -12, 0.54, 0)
	nameLabel.Position = UDim2.new(0, 6, 0.06, 0)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.GothamBlack
	nameLabel.Text = displayName
	nameLabel.TextColor3 = Color3.fromRGB(64, 42, 24)
	nameLabel.TextScaled = true
	nameLabel.Parent = card

	local roleLabel = Instance.new("TextLabel")
	roleLabel.Name = "RoleLabel"
	roleLabel.Size = UDim2.new(1, -12, 0.34, 0)
	roleLabel.Position = UDim2.new(0, 6, 0.60, 0)
	roleLabel.BackgroundTransparency = 1
	roleLabel.Font = Enum.Font.GothamBold
	roleLabel.Text = roleTitle
	roleLabel.TextColor3 = Color3.fromRGB(168, 108, 38)
	roleLabel.TextScaled = true
	roleLabel.Parent = card

	return billboard
end

-- CONTRACTS.md §3:
-- Model `InstallPod`: Part `StandPoint`, `PodLight`, `InteractPart`, `CTPort`, `GlassLid`.
-- Attribute `PodId` (string, unik per Pod).
-- Note: baseCF origin is grounded on the floor surface (Y = floor top); forward (-Z local) faces the Hunter standing on StandPoint.
function CitadelPrefabBuilder.BuildInstallPod(options: InstallPodBuildOptions): Model
	local podId = if type(options.PodId) == "string" and options.PodId ~= "" then options.PodId else "pod_01"
	local baseCF = options.CFrame or CFrame.new(0, 1, 0)

	local model = Instance.new("Model")
	model.Name = "InstallPod"
	model:SetAttribute("PodId", podId)
	model:SetAttribute("PodState", "Idle")

	-- Stepped octagonal/round ancient Greed Island stone altar dais
	local lowerDais = createPart({
		Name = "AltarDaisBase",
		Size = Vector3.new(0.45, 5.4, 5.4),
		CFrame = baseCF * CFrame.new(0, 0.225, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = ALTAR_STONE_DARK,
		Material = Enum.Material.Cobblestone,
		Shape = Enum.PartType.Cylinder,
		Parent = model,
	})

	createPart({
		Name = "AltarUpperStep",
		Size = Vector3.new(0.42, 4.2, 4.2),
		CFrame = baseCF * CFrame.new(0, 0.66, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = ALTAR_LIMESTONE,
		Material = Enum.Material.Limestone,
		Shape = Enum.PartType.Cylinder,
		Parent = model,
	})

	-- Decorative mossy stone corner runes around the dais
	for i = 0, 3 do
		local angle = math.rad(45 + i * 90)
		local rx = math.cos(angle) * 2.15
		local rz = math.sin(angle) * 2.15
		createPart({
			Name = `AltarCornerStone_{i + 1}`,
			Size = Vector3.new(0.85, 0.72, 0.85),
			CFrame = baseCF * CFrame.new(rx, 0.46, rz) * CFrame.Angles(0, -angle, 0),
			Color = if i % 2 == 0 then ALTAR_LIMESTONE else ALTAR_MOSS_ACCENT,
			Material = if i % 2 == 0 then Enum.Material.Limestone else Enum.Material.Grass,
			Parent = model,
		})
	end

	-- Carved central stone pedestal pillar & flared lectern capital
	local pedestalColumn = createPart({
		Name = "PedestalColumn",
		Size = Vector3.new(2.35, 2.2, 2.2),
		CFrame = baseCF * CFrame.new(0, 2.04, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = ALTAR_LIMESTONE,
		Material = Enum.Material.Limestone,
		Shape = Enum.PartType.Cylinder,
		Parent = model,
	})
	model.PrimaryPart = pedestalColumn

	createPart({
		Name = "PedestalGoldRing",
		Size = Vector3.new(0.22, 2.38, 2.38),
		CFrame = baseCF * CFrame.new(0, 2.35, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = RELIC_GOLD,
		Material = Enum.Material.Foil,
		Shape = Enum.PartType.Cylinder,
		CanCollide = false,
		Parent = model,
	})

	local lecternDesk = createPart({
		Name = "StoneLecternTop",
		Size = Vector3.new(3.1, 0.42, 2.45),
		CFrame = baseCF * CFrame.new(0, 3.32, 0) * CFrame.Angles(math.rad(-16), 0, 0),
		Color = ALTAR_STONE_DARK,
		Material = Enum.Material.Limestone,
		Parent = model,
	})

	-- Open Ancient Greed Island Card Binder resting atop the stone lectern
	local binderSpine = createPart({
		Name = "BinderLeatherSpine",
		Size = Vector3.new(0.42, 0.24, 1.96),
		CFrame = lecternDesk.CFrame * CFrame.new(0, 0.28, 0),
		Color = BINDER_LEATHER,
		Material = Enum.Material.Leather,
		CanCollide = false,
		Parent = model,
	})

	for _, side in { -1, 1 } do
		local cover = createPart({
			Name = if side == -1 then "BinderCoverLeft" else "BinderCoverRight",
			Size = Vector3.new(1.26, 0.16, 1.92),
			CFrame = binderSpine.CFrame
				* CFrame.new(side * 0.76, 0.05, 0)
				* CFrame.Angles(0, 0, side * math.rad(-7)),
			Color = BINDER_EMERALD,
			Material = Enum.Material.Leather,
			CanCollide = false,
			Parent = model,
		})

		local page = createPart({
			Name = if side == -1 then "BinderPageLeft" else "BinderPageRight",
			Size = Vector3.new(1.14, 0.12, 1.76),
			CFrame = cover.CFrame * CFrame.new(-side * 0.03, 0.11, 0),
			Color = PARCHMENT_CREAM,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
			Parent = model,
		})

		-- Subtle 3-card grid embossing slots on the left binder page
		if side == -1 then
			for slotIdx = -1, 1 do
				createPart({
					Name = `BinderCardGrid_{slotIdx + 2}`,
					Size = Vector3.new(0.36, 0.04, 0.46),
					CFrame = page.CFrame * CFrame.new(-0.18, 0.07, slotIdx * 0.52),
					Color = RELIC_GOLD,
					Material = Enum.Material.Foil,
					CanCollide = false,
					CanQuery = false,
					Parent = model,
				})
			end
		end
	end

	-- 1. Required Contract Part: `StandPoint`
	-- Carved Hunter ritual floor seal directly in front (-Z) of the pedestal, facing the altar (+Z back toward pedestal)
	local standCenterPos = (baseCF * CFrame.new(0, 0.12, -4.1)).Position
	local lookTargetPos = (baseCF * CFrame.new(0, 0.12, 0)).Position
	local standPoint = createPart({
		Name = "StandPoint",
		Size = Vector3.new(2.8, 0.18, 2.8),
		CFrame = CFrame.lookAt(standCenterPos, lookTargetPos),
		Color = ALTAR_LIMESTONE,
		Material = Enum.Material.Limestone,
		CanCollide = false,
		CanQuery = false,
		Parent = model,
	})

	createPart({
		Name = "StandSealRing",
		Size = Vector3.new(0.14, 2.55, 2.55),
		CFrame = standPoint.CFrame * CFrame.new(0, 0.04, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = RELIC_GOLD,
		Material = Enum.Material.Foil,
		Transparency = 0.18,
		Shape = Enum.PartType.Cylinder,
		CanCollide = false,
		CanQuery = false,
		Parent = model,
	})

	-- 2. Required Contract Part: `CTPort`
	-- Gold-trimmed spell-card socket cradle embedded on the right open page of the ancient Card Binder
	local ctPort = createPart({
		Name = "CTPort",
		Size = Vector3.new(0.86, 0.12, 1.24),
		CFrame = binderSpine.CFrame * CFrame.new(0.76, 0.22, 0) * CFrame.Angles(0, 0, math.rad(-7)),
		Color = RELIC_GOLD,
		Material = Enum.Material.Foil,
		CanCollide = false,
		CanQuery = true,
		Parent = model,
	})

	local cardInsertAttach = Instance.new("Attachment")
	cardInsertAttach.Name = "CardSlotAttachment"
	cardInsertAttach.Position = Vector3.new(0, 0.1, 0)
	cardInsertAttach.Parent = ctPort

	createPart({
		Name = "CTPortRecess",
		Size = Vector3.new(0.70, 0.06, 1.08),
		CFrame = ctPort.CFrame * CFrame.new(0, 0.05, 0),
		Color = RUNE_AZURE_GLOW,
		Material = Enum.Material.Glass,
		Transparency = 0.25,
		CanCollide = false,
		CanQuery = false,
		Parent = model,
	})

	-- 3. Required Contract Part: `PodLight`
	-- Floating carved Greed Island spell rune crystal crest hovering above the upper rim of the Card Binder
	local podLight = createPart({
		Name = "PodLight",
		Size = Vector3.new(0.72, 1.15, 0.72),
		CFrame = baseCF * CFrame.new(0, 4.75, 0.55) * CFrame.Angles(0, math.rad(45), 0),
		Color = RUNE_AZURE_GLOW,
		Material = Enum.Material.Glass,
		Transparency = 0.08,
		CanCollide = false,
		CanQuery = false,
		Parent = model,
	})

	createPart({
		Name = "RuneCrystalFrame",
		Size = Vector3.new(0.92, 0.22, 0.92),
		CFrame = baseCF * CFrame.new(0, 4.12, 0.55),
		Color = RELIC_GOLD,
		Material = Enum.Material.Foil,
		CanCollide = false,
		CanQuery = false,
		Parent = model,
	})

	local runePointLight = Instance.new("PointLight")
	runePointLight.Name = "RuneLight"
	runePointLight.Color = Color3.fromRGB(168, 236, 252)
	runePointLight.Brightness = 1.6
	runePointLight.Range = 16
	runePointLight.Shadows = false
	runePointLight.Parent = podLight

	local runeMotes = Instance.new("ParticleEmitter")
	runeMotes.Name = "BinderRuneMotes"
	runeMotes.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, RITUAL_DOME_TINT),
		ColorSequenceKeypoint.new(1, RUNE_AZURE_GLOW),
	})
	runeMotes.LightEmission = 0.65
	runeMotes.LightInfluence = 0.25
	runeMotes.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.4),
		NumberSequenceKeypoint.new(0.5, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	runeMotes.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.14),
		NumberSequenceKeypoint.new(1, 0),
	})
	runeMotes.Rate = 7
	runeMotes.Lifetime = NumberRange.new(1.0, 1.6)
	runeMotes.Speed = NumberRange.new(0.5, 1.2)
	runeMotes.SpreadAngle = Vector2.new(180, 180)
	runeMotes.Acceleration = Vector3.new(0, 1.2, 0)
	runeMotes.Parent = podLight

	-- 4. Required Contract Part: `GlassLid`
	-- Translucent crystal/warm-light protective ritual dome arching above the ancient Card Binder during CT installation
	local glassLid = createPart({
		Name = "GlassLid",
		Size = Vector3.new(3.75, 3.25, 3.75),
		CFrame = baseCF * CFrame.new(0, 3.95, 0),
		Color = RITUAL_DOME_TINT,
		Material = Enum.Material.Glass,
		Transparency = 0.78,
		Shape = Enum.PartType.Ball,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
		Parent = model,
	})

	-- 5. Required Contract Part: `InteractPart` (with `ProximityPrompt`)
	local interactPart = createPart({
		Name = "InteractPart",
		Size = Vector3.new(1.5, 0.9, 0.24),
		CFrame = baseCF * CFrame.new(0, 2.55, -1.12),
		Color = RELIC_GOLD,
		Material = Enum.Material.Metal,
		CanCollide = false,
		CanQuery = true,
		Parent = model,
	})

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "InstallPodPrompt"
	prompt.ActionText = options.ActionText or "Open Card Binder"
	prompt.ObjectText = options.ObjectText or "Card Binder Pedestal"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = options.MaxActivationDistance or 10
	prompt.RequiresLineOfSight = false
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.Parent = interactPart

	return model
end

-- Phase 6: Hunter Craftsman / Relic Appraiser NPC Technician in The Citadel shop quarter
-- Base CFrame origin sits cleanly on the floor surface (Y = floor top); forward (-Z local) faces approaching Hunters.
function CitadelPrefabBuilder.BuildNPCTechnician(options: NPCTechnicianBuildOptions?): Model
	local opts: NPCTechnicianBuildOptions = options or {}
	local npcId = opts.NpcId or "npc_technician_01"
	local displayName = opts.DisplayName or "Master Zepile"
	local roleTitle = opts.RoleTitle or "HUNTER CRAFTSMAN • GEAR REPAIR"
	local baseCF = opts.CFrame or CFrame.new(0, 1, 0)
	local includeWorkbench = if opts.IncludeWorkbench ~= nil then opts.IncludeWorkbench else true

	local model = Instance.new("Model")
	model.Name = "NPCTechnician"
	model:SetAttribute("NpcId", npcId)
	model:SetAttribute("NpcRole", "Technician")
	model:SetAttribute("DisplayName", displayName)

	local skinTone = Color3.fromRGB(226, 184, 146)
	local shirtlinen = Color3.fromRGB(238, 228, 204)
	local apronLeather = Color3.fromRGB(118, 74, 42)
	local vestOlive = Color3.fromRGB(68, 96, 74)
	local trouserSlate = Color3.fromRGB(64, 58, 52)
	local hairChestnut = Color3.fromRGB(86, 58, 38)
	local brassAccent = Color3.fromRGB(218, 176, 78)

	local root = createPart({
		Name = "HumanoidRootPart",
		Size = Vector3.new(2.0, 2.2, 1.2),
		CFrame = baseCF * CFrame.new(0, 3.0, 0),
		Color = trouserSlate,
		Material = Enum.Material.SmoothPlastic,
		Transparency = 1,
		CanCollide = true,
		CanQuery = true,
		Parent = model,
	})
	model.PrimaryPart = root

	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.DisplayName = displayName
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.MaxHealth = 100
	humanoid.Health = 100
	humanoid.WalkSpeed = 0
	humanoid.JumpPower = 0
	humanoid.AutoRotate = false
	humanoid.Parent = model

	-- Torso, Hunter Guild waistcoat & Craftsman Leather Apron
	local torso = createPart({
		Name = "Torso",
		Size = Vector3.new(2.0, 2.1, 1.1),
		CFrame = baseCF * CFrame.new(0, 3.35, 0),
		Color = vestOlive,
		Material = Enum.Material.Fabric,
		Parent = model,
	})

	createPart({
		Name = "CraftsmanApron",
		Size = Vector3.new(1.78, 2.15, 0.22),
		CFrame = torso.CFrame * CFrame.new(0, -0.25, -0.52),
		Color = apronLeather,
		Material = Enum.Material.Leather,
		CanCollide = false,
		Parent = model,
	})

	createPart({
		Name = "ToolBelt",
		Size = Vector3.new(2.12, 0.34, 1.22),
		CFrame = torso.CFrame * CFrame.new(0, -0.82, 0),
		Color = Color3.fromRGB(78, 48, 28),
		Material = Enum.Material.Leather,
		CanCollide = false,
		Parent = model,
	})

	createPart({
		Name = "BeltBrassBuckle",
		Size = Vector3.new(0.44, 0.38, 0.18),
		CFrame = torso.CFrame * CFrame.new(0, -0.82, -0.62),
		Color = brassAccent,
		Material = Enum.Material.Metal,
		CanCollide = false,
		Parent = model,
	})

	-- Head, Appraiser Magnifying Loupe Monocle, Hair & Friendly Eyes
	local head = createPart({
		Name = "Head",
		Size = Vector3.new(1.3, 1.3, 1.3),
		CFrame = torso.CFrame * CFrame.new(0, 1.72, 0),
		Color = skinTone,
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})

	createPart({
		Name = "CraftsmanHair",
		Size = Vector3.new(1.38, 0.48, 1.38),
		CFrame = head.CFrame * CFrame.new(0, 0.56, 0.04),
		Color = hairChestnut,
		Material = Enum.Material.Fabric,
		CanCollide = false,
		Parent = model,
	})

	createPart({
		Name = "HeadbandStrap",
		Size = Vector3.new(1.42, 0.22, 1.42),
		CFrame = head.CFrame * CFrame.new(0, 0.26, 0),
		Color = apronLeather,
		Material = Enum.Material.Leather,
		CanCollide = false,
		Parent = model,
	})

	-- Appraiser's brass magnifying loupe monocle over right eye
	createPart({
		Name = "AppraiserLoupeRim",
		Size = Vector3.new(0.18, 0.42, 0.42),
		CFrame = head.CFrame * CFrame.new(0.32, 0.10, -0.66) * CFrame.Angles(0, math.rad(90), 0),
		Color = brassAccent,
		Material = Enum.Material.Metal,
		Shape = Enum.PartType.Cylinder,
		CanCollide = false,
		Parent = model,
	})

	createPart({
		Name = "AppraiserLoupeLens",
		Size = Vector3.new(0.12, 0.32, 0.32),
		CFrame = head.CFrame * CFrame.new(0.32, 0.10, -0.71) * CFrame.Angles(0, math.rad(90), 0),
		Color = RUNE_AZURE_GLOW,
		Material = Enum.Material.Glass,
		Transparency = 0.25,
		Shape = Enum.PartType.Cylinder,
		CanCollide = false,
		Parent = model,
	})

	createPart({
		Name = "LeftEye",
		Size = Vector3.new(0.18, 0.16, 0.10),
		CFrame = head.CFrame * CFrame.new(-0.30, 0.10, -0.63),
		Color = Color3.fromRGB(44, 34, 28),
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
		Parent = model,
	})

	createPart({
		Name = "CraftsmanMustache",
		Size = Vector3.new(0.66, 0.18, 0.16),
		CFrame = head.CFrame * CFrame.new(0, -0.22, -0.64),
		Color = hairChestnut,
		Material = Enum.Material.Fabric,
		CanCollide = false,
		Parent = model,
	})

	-- Rolled-up Linen Sleeves, Leather Cuffs, Craftsman Hammer & Legs
	for _, side in { -1, 1 } do
		local sleeve = createPart({
			Name = if side == -1 then "LeftSleeve" else "RightSleeve",
			Size = Vector3.new(0.76, 1.0, 0.78),
			CFrame = torso.CFrame * CFrame.new(side * 1.38, 0.48, 0),
			Color = shirtlinen,
			Material = Enum.Material.Fabric,
			CanCollide = false,
			Parent = model,
		})

		local forearm = createPart({
			Name = if side == -1 then "LeftForearm" else "RightForearm",
			Size = Vector3.new(0.68, 1.05, 0.70),
			CFrame = sleeve.CFrame * CFrame.new(0, -0.95, if side == 1 then -0.22 else -0.08)
				* CFrame.Angles(if side == 1 then math.rad(24) else math.rad(8), 0, 0),
			Color = skinTone,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
			Parent = model,
		})

		createPart({
			Name = if side == -1 then "LeftWorkGlove" else "RightWorkGlove",
			Size = Vector3.new(0.74, 0.52, 0.76),
			CFrame = forearm.CFrame * CFrame.new(0, -0.34, 0),
			Color = apronLeather,
			Material = Enum.Material.Leather,
			CanCollide = false,
			Parent = model,
		})

		-- Precision Craftsman Hammer held in Right Hand
		if side == 1 then
			local hammerShaft = createPart({
				Name = "CraftHammerHandle",
				Size = Vector3.new(0.20, 0.20, 1.35),
				CFrame = forearm.CFrame * CFrame.new(0, -0.46, -0.48),
				Color = Color3.fromRGB(112, 74, 42),
				Material = Enum.Material.Wood,
				CanCollide = false,
				Parent = model,
			})

			createPart({
				Name = "CraftHammerHead",
				Size = Vector3.new(0.72, 0.36, 0.36),
				CFrame = hammerShaft.CFrame * CFrame.new(0, 0, -0.62),
				Color = brassAccent,
				Material = Enum.Material.Metal,
				CanCollide = false,
				Parent = model,
			})
		end

		local leg = createPart({
			Name = if side == -1 then "LeftLeg" else "RightLeg",
			Size = Vector3.new(0.84, 2.1, 0.88),
			CFrame = baseCF * CFrame.new(side * 0.52, 1.25, 0),
			Color = trouserSlate,
			Material = Enum.Material.Fabric,
			Parent = model,
		})

		createPart({
			Name = if side == -1 then "LeftBoot" else "RightBoot",
			Size = Vector3.new(0.90, 0.58, 1.08),
			CFrame = leg.CFrame * CFrame.new(0, -0.82, -0.08),
			Color = apronLeather,
			Material = Enum.Material.Leather,
			CanCollide = false,
			Parent = model,
		})
	end

	-- Optional Wooden Craftsman & Appraiser Counter / Workbench directly in front (-Z) of the NPC
	local promptHost: BasePart = torso
	if includeWorkbench then
		local tableTop = createPart({
			Name = "AppraiserWorkbench",
			Size = Vector3.new(5.4, 0.38, 2.3),
			CFrame = baseCF * CFrame.new(0, 2.65, -2.05),
			Color = Color3.fromRGB(126, 84, 48),
			Material = Enum.Material.WoodPlanks,
			Parent = model,
		})
		promptHost = tableTop

		for _, xSide in { -1, 1 } do
			for _, zSide in { -1, 1 } do
				createPart({
					Name = "WorkbenchLeg",
					Size = Vector3.new(0.42, 2.5, 0.42),
					CFrame = baseCF * CFrame.new(xSide * 2.35, 1.25, -2.05 + zSide * 0.85),
					Color = Color3.fromRGB(96, 62, 36),
					Material = Enum.Material.Wood,
					Parent = model,
				})
			end
		end

		-- Green felt appraisal cloth, Nano-Kit repair toolbox, & sample Hunter Gear visor on the workbench
		createPart({
			Name = "AppraisalCloth",
			Size = Vector3.new(2.2, 0.06, 1.45),
			CFrame = tableTop.CFrame * CFrame.new(0, 0.22, 0),
			Color = BINDER_EMERALD,
			Material = Enum.Material.Fabric,
			CanCollide = false,
			Parent = model,
		})

		createPart({
			Name = "NanoKitToolbox",
			Size = Vector3.new(1.25, 0.68, 0.82),
			CFrame = tableTop.CFrame * CFrame.new(-1.65, 0.52, 0.15) * CFrame.Angles(0, math.rad(14), 0),
			Color = apronLeather,
			Material = Enum.Material.Leather,
			CanCollide = false,
			Parent = model,
		})

		createWedge({
			Name = " ToolboxClasps",
			Size = Vector3.new(0.32, 0.22, 0.18),
			CFrame = tableTop.CFrame * CFrame.new(-1.65, 0.55, -0.28) * CFrame.Angles(0, math.rad(14), 0),
			Color = brassAccent,
			Material = Enum.Material.Metal,
			CanCollide = false,
			Parent = model,
		})

		local deskLantern = createPart({
			Name = "WorkbenchLantern",
			Size = Vector3.new(0.62, 0.92, 0.62),
			CFrame = tableTop.CFrame * CFrame.new(1.85, 0.65, 0.25),
			Color = Color3.fromRGB(255, 224, 152),
			Material = Enum.Material.Glass,
			Transparency = 0.15,
			CanCollide = false,
			Parent = model,
		})
		local lanternLight = Instance.new("PointLight")
		lanternLight.Name = "WorkbenchWarmLight"
		lanternLight.Color = Color3.fromRGB(255, 214, 138)
		lanternLight.Brightness = 1.4
		lanternLight.Range = 18
		lanternLight.Shadows = false
		lanternLight.Parent = deskLantern
	end

	-- Dedicated `InteractPart` with `ProximityPrompt` for clean Phase 6 Repair/Appraisal hookup
	local interactPart = createPart({
		Name = "InteractPart",
		Size = Vector3.new(1.4, 1.0, 0.4),
		CFrame = promptHost.CFrame * CFrame.new(0, 0.35, -0.6),
		Color = brassAccent,
		Material = Enum.Material.SmoothPlastic,
		Transparency = 1,
		CanCollide = false,
		CanQuery = true,
		CastShadow = false,
		Parent = model,
	})

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TechnicianPrompt"
	prompt.ActionText = opts.ActionText or "Repair & Appraise Gear"
	prompt.ObjectText = opts.ObjectText or displayName
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = opts.MaxActivationDistance or 11
	prompt.RequiresLineOfSight = false
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.Parent = interactPart

	createOverheadTag(head, displayName, roleTitle)

	return model
end

function CitadelPrefabBuilder.EnsureReplicatedTemplates(): Folder
	local existing = ReplicatedStorage:FindFirstChild("Prefabs")
	local folder: Folder
	if existing ~= nil and existing:IsA("Folder") then
		folder = existing
	else
		folder = Instance.new("Folder")
		folder.Name = "Prefabs"
		folder.Parent = ReplicatedStorage
	end

	if folder:FindFirstChild("InstallPod") == nil then
		local pod = CitadelPrefabBuilder.BuildInstallPod({ PodId = "pod_template" })
		pod.Parent = folder
	end

	if folder:FindFirstChild("NPCTechnician") == nil then
		local npc = CitadelPrefabBuilder.BuildNPCTechnician({ NpcId = "npc_technician_template" })
		npc.Parent = folder
	end

	return folder
end

return CitadelPrefabBuilder
