--!strict
-- Procedural dark sci-fi placeholder mob prefab constructor for Phase 3.
-- Produces rig-ready Models (Humanoid, HumanoidRootPart, Head, visual anchors, and overhead bar)
-- without any combat AI, drop logic, or inventory mutation.

local ServerStorage = game:GetService("ServerStorage")

export type MobArchetypeId = "DroneStalker" | "SentinelBrute" | "ContestedMiniBoss"

export type MobArchetypeSpec = {
	Id: MobArchetypeId,
	DisplayName: string,
	Role: "Normal" | "MiniBoss",
	DefaultZone: string,
	MaxHealth: number,
	WalkSpeed: number,
	HipHeight: number,
	AccentColor: Color3,
	AccentHex: string,
}

local ARCHETYPES: { [MobArchetypeId]: MobArchetypeSpec } = {
	DroneStalker = {
		Id = "DroneStalker",
		DisplayName = "Stalker Drone",
		Role = "Normal",
		DefaultZone = "Frontier Sector",
		MaxHealth = 90,
		WalkSpeed = 16,
		HipHeight = 2.0,
		AccentColor = Color3.fromRGB(57, 210, 105),
		AccentHex = "#39D269",
	},
	SentinelBrute = {
		Id = "SentinelBrute",
		DisplayName = "Sentinel Brute",
		Role = "Normal",
		DefaultZone = "Frontier Sector",
		MaxHealth = 175,
		WalkSpeed = 11,
		HipHeight = 2.6,
		AccentColor = Color3.fromRGB(88, 195, 110),
		AccentHex = "#58C36E",
	},
	ContestedMiniBoss = {
		Id = "ContestedMiniBoss",
		DisplayName = "Crater Warden",
		Role = "MiniBoss",
		DefaultZone = "Contested Zone",
		MaxHealth = 650,
		WalkSpeed = 12,
		HipHeight = 4.2,
		AccentColor = Color3.fromRGB(235, 175, 45),
		AccentHex = "#EBAF2D",
	},
}

local DARK_ARMOR = Color3.fromRGB(26, 30, 36)
local DARK_FRAME = Color3.fromRGB(16, 19, 24)
local TRIM_STEEL = Color3.fromRGB(52, 58, 68)

local MobPrefabBuilder = {}

local function createPart(props: {
	Name: string,
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3,
	Material: Enum.Material?,
	Transparency: number?,
	Shape: Enum.PartType?,
	CanCollide: boolean?,
	Massless: boolean?,
	Parent: Instance,
}): Part
	local part = Instance.new("Part")
	part.Name = props.Name
	part.Size = props.Size
	part.CFrame = props.CFrame
	part.Color = props.Color
	part.Material = props.Material or Enum.Material.Metal
	part.Transparency = props.Transparency or 0
	if props.Shape ~= nil then
		part.Shape = props.Shape
	end
	part.CanCollide = if props.CanCollide ~= nil then props.CanCollide else false
	part.Massless = if props.Massless ~= nil then props.Massless else true
	part.Anchored = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = props.Parent
	return part
end

local function weldParts(part0: BasePart, part1: BasePart): WeldConstraint
	local weld = Instance.new("WeldConstraint")
	weld.Name = `Weld_{part1.Name}`
	weld.Part0 = part0
	weld.Part1 = part1
	weld.Parent = part1
	return weld
end

local function attachPointLight(parent: BasePart, color: Color3, brightness: number, range: number): PointLight
	local light = Instance.new("PointLight")
	light.Name = "CoreLight"
	light.Color = color
	light.Brightness = brightness
	light.Range = range
	light.Shadows = false
	light.Parent = parent
	return light
end

local function createOverheadBar(head: BasePart, spec: MobArchetypeSpec, studsOffsetY: number): BillboardGui
	local isBoss = spec.Role == "MiniBoss"

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "OverheadStatusBar"
	billboard.Adornee = head
	billboard.AlwaysOnTop = false
	billboard.MaxDistance = if isBoss then 120 else 70
	billboard.Size = if isBoss then UDim2.fromOffset(170, 38) else UDim2.fromOffset(120, 30)
	billboard.StudsOffset = Vector3.new(0, studsOffsetY, 0)
	billboard.Parent = head

	local container = Instance.new("Frame")
	container.Name = "Container"
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundColor3 = Color3.fromRGB(12, 14, 18)
	container.BackgroundTransparency = 0.25
	container.BorderSizePixel = 0
	container.Parent = billboard

	local stroke = Instance.new("UIStroke")
	stroke.Color = spec.AccentColor
	stroke.Thickness = if isBoss then 1.5 else 1
	stroke.Transparency = 0.35
	stroke.Parent = container

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = container

	local title = Instance.new("TextLabel")
	title.Name = "NameLabel"
	title.Size = UDim2.new(1, -8, 0, if isBoss then 18 else 14)
	title.Position = UDim2.fromOffset(4, 2)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.Text = if isBoss then `[MINI-BOSS] {spec.DisplayName}` else spec.DisplayName
	title.TextColor3 = if isBoss then spec.AccentColor else Color3.fromRGB(220, 228, 236)
	title.TextScaled = true
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.Parent = container

	local barBg = Instance.new("Frame")
	barBg.Name = "HealthBarBg"
	barBg.Size = UDim2.new(1, -10, 0, if isBoss then 8 else 6)
	barBg.Position = UDim2.new(0, 5, 1, if isBoss then -12 else -9)
	barBg.BackgroundColor3 = Color3.fromRGB(30, 34, 42)
	barBg.BorderSizePixel = 0
	barBg.Parent = container

	local barBgCorner = Instance.new("UICorner")
	barBgCorner.CornerRadius = UDim.new(0, 3)
	barBgCorner.Parent = barBg

	local barFill = Instance.new("Frame")
	barFill.Name = "HealthFill"
	barFill.Size = UDim2.fromScale(1, 1)
	barFill.BackgroundColor3 = spec.AccentColor
	barFill.BorderSizePixel = 0
	barFill.Parent = barBg

	local barFillCorner = Instance.new("UICorner")
	barFillCorner.CornerRadius = UDim.new(0, 3)
	barFillCorner.Parent = barFill

	return billboard
end

local function createBaseRig(spec: MobArchetypeSpec, rootSize: Vector3): (Model, Part, Humanoid)
	local model = Instance.new("Model")
	model.Name = spec.Id

	model:SetAttribute("MobArchetype", spec.Id)
	model:SetAttribute("MobDisplayName", spec.DisplayName)
	model:SetAttribute("MobRole", spec.Role)
	model:SetAttribute("ZoneName", spec.DefaultZone)
	model:SetAttribute("IsHostile", true)
	model:SetAttribute("VisualAccentHex", spec.AccentHex)

	local root = createPart({
		Name = "HumanoidRootPart",
		Size = rootSize,
		CFrame = CFrame.new(0, spec.HipHeight + rootSize.Y * 0.5, 0),
		Color = DARK_FRAME,
		Transparency = 1,
		CanCollide = true,
		Massless = false,
		Parent = model,
	})

	local vfxAnchor = Instance.new("Attachment")
	vfxAnchor.Name = "VFXAnchor"
	vfxAnchor.Parent = root

	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.DisplayName = spec.DisplayName
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.MaxHealth = spec.MaxHealth
	humanoid.Health = spec.MaxHealth
	humanoid.WalkSpeed = spec.WalkSpeed
	humanoid.HipHeight = spec.HipHeight
	humanoid.AutoRotate = true
	humanoid.Parent = model

	model.PrimaryPart = root
	return model, root, humanoid
end

local function buildDroneStalker(spec: MobArchetypeSpec): Model
	local model, root = createBaseRig(spec, Vector3.new(2.2, 2.2, 2.6))
	local rootCF = root.CFrame

	local chassis = createPart({
		Name = "Chassis",
		Size = Vector3.new(2.1, 1.3, 2.5),
		CFrame = rootCF,
		Color = DARK_ARMOR,
		Material = Enum.Material.Metal,
		Parent = model,
	})
	weldParts(root, chassis)

	local head = createPart({
		Name = "Head",
		Size = Vector3.new(1.5, 0.9, 1.4),
		CFrame = rootCF * CFrame.new(0, 0.45, -1.05),
		Color = DARK_FRAME,
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	weldParts(root, head)

	local optic = createPart({
		Name = "OpticVisor",
		Size = Vector3.new(1.2, 0.3, 0.2),
		CFrame = head.CFrame * CFrame.new(0, 0.05, -0.68),
		Color = spec.AccentColor,
		Material = Enum.Material.Neon,
		Parent = model,
	})
	weldParts(head, optic)

	local core = createPart({
		Name = "CorePart",
		Size = Vector3.new(0.85, 0.85, 0.85),
		CFrame = rootCF * CFrame.new(0, 0, 1.15),
		Color = spec.AccentColor,
		Material = Enum.Material.Neon,
		Shape = Enum.PartType.Ball,
		Parent = model,
	})
	weldParts(root, core)
	attachPointLight(core, spec.AccentColor, 1.4, 12)

	for _, side in { -1, 1 } do
		local fin = createPart({
			Name = if side == -1 then "LeftWingFin" else "RightWingFin",
			Size = Vector3.new(1.8, 0.22, 1.5),
			CFrame = rootCF * CFrame.new(side * 1.65, 0.15, 0.2) * CFrame.Angles(0, side * math.rad(14), side * math.rad(-18)),
			Color = TRIM_STEEL,
			Material = Enum.Material.Metal,
			Parent = model,
		})
		weldParts(root, fin)

		local strip = createPart({
			Name = if side == -1 then "LeftNeonStrip" else "RightNeonStrip",
			Size = Vector3.new(1.4, 0.1, 0.18),
			CFrame = fin.CFrame * CFrame.new(0, 0.12, -0.45),
			Color = spec.AccentColor,
			Material = Enum.Material.Neon,
			Parent = model,
		})
		weldParts(fin, strip)
	end

	local overheadAnchor = Instance.new("Attachment")
	overheadAnchor.Name = "OverheadAnchor"
	overheadAnchor.Position = Vector3.new(0, 1.6, 0)
	overheadAnchor.Parent = head

	createOverheadBar(head, spec, 1.8)
	return model
end

local function buildSentinelBrute(spec: MobArchetypeSpec): Model
	local model, root = createBaseRig(spec, Vector3.new(3.2, 3.6, 2.2))
	local rootCF = root.CFrame

	local torso = createPart({
		Name = "Torso",
		Size = Vector3.new(3.0, 2.8, 1.9),
		CFrame = rootCF * CFrame.new(0, 0.3, 0),
		Color = DARK_ARMOR,
		Material = Enum.Material.Metal,
		Parent = model,
	})
	weldParts(root, torso)

	local chestCore = createPart({
		Name = "CorePart",
		Size = Vector3.new(1.1, 0.85, 0.25),
		CFrame = torso.CFrame * CFrame.new(0, 0.25, -0.95),
		Color = spec.AccentColor,
		Material = Enum.Material.Neon,
		Parent = model,
	})
	weldParts(torso, chestCore)
	attachPointLight(chestCore, spec.AccentColor, 1.6, 14)

	local head = createPart({
		Name = "Head",
		Size = Vector3.new(1.5, 1.3, 1.5),
		CFrame = torso.CFrame * CFrame.new(0, 2.05, -0.1),
		Color = DARK_FRAME,
		Material = Enum.Material.Metal,
		Parent = model,
	})
	weldParts(torso, head)

	local visor = createPart({
		Name = "Visor",
		Size = Vector3.new(1.25, 0.28, 0.2),
		CFrame = head.CFrame * CFrame.new(0, 0.05, -0.72),
		Color = spec.AccentColor,
		Material = Enum.Material.Neon,
		Parent = model,
	})
	weldParts(head, visor)

	for _, side in { -1, 1 } do
		local pauldron = createPart({
			Name = if side == -1 then "LeftPauldron" else "RightPauldron",
			Size = Vector3.new(1.4, 1.4, 2.2),
			CFrame = torso.CFrame * CFrame.new(side * 2.15, 0.95, 0) * CFrame.Angles(0, 0, side * math.rad(-12)),
			Color = TRIM_STEEL,
			Material = Enum.Material.Metal,
			Parent = model,
		})
		weldParts(torso, pauldron)

		local arm = createPart({
			Name = if side == -1 then "LeftArm" else "RightArm",
			Size = Vector3.new(1.1, 2.7, 1.2),
			CFrame = torso.CFrame * CFrame.new(side * 2.1, -0.65, -0.15),
			Color = DARK_ARMOR,
			Material = Enum.Material.Metal,
			Parent = model,
		})
		weldParts(torso, arm)

		local leg = createPart({
			Name = if side == -1 then "LeftLeg" else "RightLeg",
			Size = Vector3.new(1.15, 2.4, 1.3),
			CFrame = rootCF * CFrame.new(side * 0.85, -1.9, 0),
			Color = DARK_FRAME,
			Material = Enum.Material.Metal,
			Parent = model,
		})
		weldParts(root, leg)
	end

	local overheadAnchor = Instance.new("Attachment")
	overheadAnchor.Name = "OverheadAnchor"
	overheadAnchor.Position = Vector3.new(0, 1.5, 0)
	overheadAnchor.Parent = head

	createOverheadBar(head, spec, 1.9)
	return model
end

local function buildContestedMiniBoss(spec: MobArchetypeSpec): Model
	local model, root = createBaseRig(spec, Vector3.new(5.2, 5.6, 3.8))
	local rootCF = root.CFrame

	local torso = createPart({
		Name = "Torso",
		Size = Vector3.new(4.8, 4.6, 3.2),
		CFrame = rootCF * CFrame.new(0, 0.6, 0),
		Color = DARK_FRAME,
		Material = Enum.Material.Metal,
		Parent = model,
	})
	weldParts(root, torso)

	local coreHousing = createPart({
		Name = "CoreHousing",
		Size = Vector3.new(2.4, 2.4, 0.7),
		CFrame = torso.CFrame * CFrame.new(0, 0.35, -1.45),
		Color = TRIM_STEEL,
		Material = Enum.Material.Metal,
		Parent = model,
	})
	weldParts(torso, coreHousing)

	local reactorCore = createPart({
		Name = "CorePart",
		Size = Vector3.new(1.8, 1.8, 1.8),
		CFrame = torso.CFrame * CFrame.new(0, 0.35, -1.55),
		Color = spec.AccentColor,
		Material = Enum.Material.Neon,
		Shape = Enum.PartType.Ball,
		Parent = model,
	})
	weldParts(torso, reactorCore)
	attachPointLight(reactorCore, spec.AccentColor, 3.2, 26)

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "CoreSparks"
	sparks.Color = ColorSequence.new(spec.AccentColor)
	sparks.LightEmission = 1
	sparks.Rate = 10
	sparks.Lifetime = NumberRange.new(0.5, 1.1)
	sparks.Speed = NumberRange.new(1.5, 4)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Parent = reactorCore

	local head = createPart({
		Name = "Head",
		Size = Vector3.new(2.2, 2.0, 2.2),
		CFrame = torso.CFrame * CFrame.new(0, 3.3, -0.15),
		Color = DARK_ARMOR,
		Material = Enum.Material.Metal,
		Parent = model,
	})
	weldParts(torso, head)

	local visor = createPart({
		Name = "CrownVisor",
		Size = Vector3.new(1.9, 0.42, 0.25),
		CFrame = head.CFrame * CFrame.new(0, 0.1, -1.08),
		Color = spec.AccentColor,
		Material = Enum.Material.Neon,
		Parent = model,
	})
	weldParts(head, visor)

	for _, side in { -1, 1 } do
		local crownPylon = createPart({
			Name = if side == -1 then "LeftCrownPylon" else "RightCrownPylon",
			Size = Vector3.new(0.45, 2.2, 0.45),
			CFrame = head.CFrame * CFrame.new(side * 1.55, 0.85, 0.25) * CFrame.Angles(0, 0, side * math.rad(-16)),
			Color = spec.AccentColor,
			Material = Enum.Material.Neon,
			Parent = model,
		})
		weldParts(head, crownPylon)

		local pauldron = createPart({
			Name = if side == -1 then "LeftBossPauldron" else "RightBossPauldron",
			Size = Vector3.new(2.4, 2.4, 3.4),
			CFrame = torso.CFrame * CFrame.new(side * 3.5, 1.55, 0) * CFrame.Angles(0, 0, side * math.rad(-15)),
			Color = TRIM_STEEL,
			Material = Enum.Material.Metal,
			Parent = model,
		})
		weldParts(torso, pauldron)

		local pauldronTrim = createPart({
			Name = if side == -1 then "LeftPauldronNeon" else "RightPauldronNeon",
			Size = Vector3.new(0.25, 1.8, 2.8),
			CFrame = pauldron.CFrame * CFrame.new(side * 1.22, 0, 0),
			Color = spec.AccentColor,
			Material = Enum.Material.Neon,
			Parent = model,
		})
		weldParts(pauldron, pauldronTrim)

		local arm = createPart({
			Name = if side == -1 then "LeftArm" else "RightArm",
			Size = Vector3.new(1.8, 4.4, 2.0),
			CFrame = torso.CFrame * CFrame.new(side * 3.35, -1.1, -0.25),
			Color = DARK_ARMOR,
			Material = Enum.Material.Metal,
			Parent = model,
		})
		weldParts(torso, arm)

		local leg = createPart({
			Name = if side == -1 then "LeftLeg" else "RightLeg",
			Size = Vector3.new(1.85, 3.8, 2.1),
			CFrame = rootCF * CFrame.new(side * 1.35, -2.9, 0),
			Color = DARK_FRAME,
			Material = Enum.Material.Metal,
			Parent = model,
		})
		weldParts(root, leg)
	end

	local overheadAnchor = Instance.new("Attachment")
	overheadAnchor.Name = "OverheadAnchor"
	overheadAnchor.Position = Vector3.new(0, 2.4, 0)
	overheadAnchor.Parent = head

	createOverheadBar(head, spec, 2.8)
	return model
end

function MobPrefabBuilder.GetArchetypeSpecs(): { [MobArchetypeId]: MobArchetypeSpec }
	return ARCHETYPES
end

function MobPrefabBuilder.BuildMobModel(archetypeId: MobArchetypeId): Model
	local spec = ARCHETYPES[archetypeId]
	assert(spec ~= nil, `[MobPrefabBuilder] Unknown mob archetype: {tostring(archetypeId)}`)

	if archetypeId == "DroneStalker" then
		return buildDroneStalker(spec)
	elseif archetypeId == "SentinelBrute" then
		return buildSentinelBrute(spec)
	else
		return buildContestedMiniBoss(spec)
	end
end

function MobPrefabBuilder.EnsureServerStoragePrefabs(): Folder
	local existing = ServerStorage:FindFirstChild("MobPrefabs")
	local folder: Folder
	if existing ~= nil and existing:IsA("Folder") then
		folder = existing
	else
		folder = Instance.new("Folder")
		folder.Name = "MobPrefabs"
		folder.Parent = ServerStorage
	end

	local order: { MobArchetypeId } = { "DroneStalker", "SentinelBrute", "ContestedMiniBoss" }
	for _, archetypeId in order do
		if folder:FindFirstChild(archetypeId) == nil then
			local prefab = MobPrefabBuilder.BuildMobModel(archetypeId)
			prefab.Parent = folder
		end
	end

	return folder
end

return MobPrefabBuilder
