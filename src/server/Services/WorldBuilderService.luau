--!strict
-- Procedural World Builder (Phase 3.1 — HxH / Greed Island Natural Adventure Theme):
-- Sets up warm, bright outdoor HxH adventure lighting, builds the 3 MVP zones side-by-side when no manual map exists,
-- registers ZoneBounds + MobSpawnPoints markers, and prepares HxH Mob prefabs in ServerStorage.
-- Non-destructive: never deletes existing Studio objects.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MobPrefabBuilder = require(script.Parent.Parent.Prefabs.MobPrefabBuilder)
local Shared = ReplicatedStorage:WaitForChild("Shared")
local SharedPrefabs = Shared:WaitForChild("Prefabs")
local CitadelPrefabBuilder = require(SharedPrefabs:WaitForChild("CitadelPrefabBuilder"))
local ShardPrefabBuilder = require(SharedPrefabs:WaitForChild("ShardPrefabBuilder"))

export type ZoneDefinition = {
	Name: string,
	FolderName: string,
	Tier: number,
	IsSafeZone: boolean,
	PvPEnabled: boolean,
	DropMultiplier: number,
	CenterZ: number,
	AccentColor: Color3,
}

local ZONE_WIDTH = 160
local ZONE_DEPTH = 160
local ZONE_HEIGHT = 80
local FLOOR_HEIGHT = 2
local FLOOR_CENTER_Y = 0 -- Top surface sits cleanly at Y = 1.0 (above default Studio Baseplate at Y = 0)
local FLOOR_TOP_Y = FLOOR_CENTER_Y + FLOOR_HEIGHT * 0.5
local GATE_HALF_WIDTH = 14

local ZONES: { ZoneDefinition } = {
	{
		Name = "The Citadel",
		FolderName = "TheCitadel",
		Tier = 1,
		IsSafeZone = true,
		PvPEnabled = false,
		DropMultiplier = 0,
		CenterZ = 0,
		AccentColor = Color3.fromRGB(238, 198, 118),
	},
	{
		Name = "Frontier Sector",
		FolderName = "FrontierSector",
		Tier = 2,
		IsSafeZone = false,
		PvPEnabled = false,
		DropMultiplier = 1.0,
		CenterZ = -ZONE_DEPTH,
		AccentColor = Color3.fromRGB(107, 207, 99),
	},
	{
		Name = "Contested Zone",
		FolderName = "ContestedZone",
		Tier = 3,
		IsSafeZone = false,
		PvPEnabled = true,
		DropMultiplier = 1.5,
		CenterZ = -ZONE_DEPTH * 2,
		AccentColor = Color3.fromRGB(217, 155, 56),
	},
}

local WorldBuilderService = {}
local worldRootFolder: Folder? = nil
local zoneBoundsParts: { BasePart } = {}

local function createStaticPart(props: {
	Name: string,
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3,
	Material: Enum.Material?,
	Transparency: number?,
	CanCollide: boolean?,
	CanQuery: boolean?,
	Shape: Enum.PartType?,
	Parent: Instance,
}): Part
	local part = Instance.new("Part")
	part.Name = props.Name
	part.Size = props.Size
	part.CFrame = props.CFrame
	part.Color = props.Color
	part.Material = props.Material or Enum.Material.Cobblestone
	part.Transparency = props.Transparency or 0
	part.Anchored = true
	part.CanCollide = if props.CanCollide ~= nil then props.CanCollide else true
	part.CanQuery = if props.CanQuery ~= nil then props.CanQuery else true
	if props.Shape ~= nil then
		part.Shape = props.Shape
	end
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = props.Parent
	return part
end

local function createStaticWedge(props: {
	Name: string,
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3,
	Material: Enum.Material?,
	Parent: Instance,
}): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Name = props.Name
	wedge.Size = props.Size
	wedge.CFrame = props.CFrame
	wedge.Color = props.Color
	wedge.Material = props.Material or Enum.Material.Brick
	wedge.Anchored = true
	wedge.CanCollide = true
	wedge.CanQuery = true
	wedge.TopSurface = Enum.SurfaceType.Smooth
	wedge.BottomSurface = Enum.SurfaceType.Smooth
	wedge.Parent = props.Parent
	return wedge
end

local function addPointLight(parent: Instance, color: Color3, brightness: number, range: number, shadows: boolean?): PointLight
	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = brightness
	light.Range = range
	light.Shadows = if shadows ~= nil then shadows else true
	light.Parent = parent
	return light
end

local function addGateSign(parent: BasePart, face: Enum.NormalId, titleText: string, subtitleText: string, accentColor: Color3)
	local gui = Instance.new("SurfaceGui")
	gui.Name = `GateSign_{face.Name}`
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 24
	gui.LightInfluence = 0.25
	gui.Parent = parent

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(242, 231, 206)
	frame.BackgroundTransparency = 0.04
	frame.BorderSizePixel = 0
	frame.Parent = gui

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(116, 82, 48)
	stroke.Thickness = 4
	stroke.Parent = frame

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -18, 0.56, 0)
	title.Position = UDim2.new(0, 9, 0.07, 0)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.Text = titleText
	title.TextColor3 = Color3.fromRGB(72, 48, 28)
	title.TextScaled = true
	title.Parent = frame

	local divider = Instance.new("Frame")
	divider.Size = UDim2.new(0.84, 0, 0, 3)
	divider.Position = UDim2.fromScale(0.08, 0.63)
	divider.BackgroundColor3 = accentColor
	divider.BorderSizePixel = 0
	divider.Parent = frame

	local subtitle = Instance.new("TextLabel")
	subtitle.Size = UDim2.new(1, -18, 0.27, 0)
	subtitle.Position = UDim2.new(0, 9, 0.68, 0)
	subtitle.BackgroundTransparency = 1
	subtitle.Font = Enum.Font.GothamBold
	subtitle.Text = subtitleText
	subtitle.TextColor3 = Color3.fromRGB(110, 78, 46)
	subtitle.TextScaled = true
	subtitle.Parent = frame
end

local function ensureLightingEffect<T>(className: string, name: string): T
	local existingByName = Lighting:FindFirstChild(name)
	if existingByName ~= nil and existingByName:IsA(className) then
		return (existingByName :: any) :: T
	end

	local existingByClass = Lighting:FindFirstChildOfClass(className)
	if existingByClass ~= nil then
		return (existingByClass :: any) :: T
	end

	local created = Instance.new(className)
	created.Name = name
	created.Parent = Lighting
	return (created :: any) :: T
end

local function configureNaturalAdventureLighting()
	pcall(function()
		(Lighting :: any).Technology = Enum.Technology.Future
	end)

	-- Bright, warm late-afternoon Greed Island outdoor sun & clear blue sky
	Lighting.ClockTime = 15.6
	Lighting.GeographicLatitude = 24
	Lighting.Brightness = 2.5
	Lighting.GlobalShadows = true
	Lighting.Ambient = Color3.fromRGB(118, 128, 138)
	Lighting.OutdoorAmbient = Color3.fromRGB(148, 162, 176)
	Lighting.ColorShift_Top = Color3.fromRGB(255, 236, 198)
	Lighting.ColorShift_Bottom = Color3.fromRGB(182, 198, 212)
	Lighting.EnvironmentDiffuseScale = 0.75
	Lighting.EnvironmentSpecularScale = 0.65
	Lighting.FogColor = Color3.fromRGB(198, 224, 246)
	Lighting.FogStart = 350
	Lighting.FogEnd = 2200

	local sky = ensureLightingEffect("Sky", "AdventureSky") :: Sky
	sky.SunAngularSize = 14
	sky.CelestialBodiesShown = true

	local atmosphere = ensureLightingEffect("Atmosphere", "AetherAtmosphere") :: Atmosphere
	atmosphere.Density = 0.24
	atmosphere.Offset = 0.12
	atmosphere.Color = Color3.fromRGB(196, 226, 252)
	atmosphere.Decay = Color3.fromRGB(246, 218, 178)
	atmosphere.Glare = 0.15
	atmosphere.Haze = 0.85

	local sunRays = ensureLightingEffect("SunRaysEffect", "AdventureSunRays") :: SunRaysEffect
	sunRays.Enabled = true
	sunRays.Intensity = 0.08
	sunRays.Spread = 0.65

	local colorCorrection = ensureLightingEffect("ColorCorrectionEffect", "AetherColorCorrection") :: ColorCorrectionEffect
	colorCorrection.Enabled = true
	colorCorrection.Brightness = 0.03
	colorCorrection.Contrast = 0.08
	colorCorrection.Saturation = 0.14
	colorCorrection.TintColor = Color3.fromRGB(255, 249, 238)

	local bloom = ensureLightingEffect("BloomEffect", "AetherBloom") :: BloomEffect
	bloom.Enabled = true
	bloom.Intensity = 0.35
	bloom.Size = 20
	bloom.Threshold = 1.4
end

local function createZoneBounds(zoneDef: ZoneDefinition, parent: Folder): Part
	local bounds = createStaticPart({
		Name = "ZoneBounds",
		Size = Vector3.new(ZONE_WIDTH, ZONE_HEIGHT, ZONE_DEPTH),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + ZONE_HEIGHT * 0.5, zoneDef.CenterZ),
		Color = zoneDef.AccentColor,
		Material = Enum.Material.SmoothPlastic,
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = parent,
	})

	bounds:SetAttribute("ZoneName", zoneDef.Name)
	bounds:SetAttribute("ZoneTier", zoneDef.Tier)
	bounds:SetAttribute("IsSafeZone", zoneDef.IsSafeZone)
	bounds:SetAttribute("PvPEnabled", zoneDef.PvPEnabled)
	bounds:SetAttribute("DropMultiplier", zoneDef.DropMultiplier)

	table.insert(zoneBoundsParts, bounds)
	return bounds
end

local function buildTree(
	parent: Instance,
	name: string,
	basePos: Vector3,
	scale: number,
	leafPrimary: Color3,
	leafSecondary: Color3
)
	local treeModel = Instance.new("Model")
	treeModel.Name = name
	treeModel.Parent = parent

	local trunkHeight = 11 * scale
	local trunkRadius = 2.2 * scale
	local trunk = createStaticPart({
		Name = "Trunk",
		Size = Vector3.new(trunkRadius, trunkHeight, trunkRadius),
		CFrame = CFrame.new(basePos.X, FLOOR_TOP_Y + trunkHeight * 0.5, basePos.Z),
		Color = Color3.fromRGB(112, 78, 48),
		Material = Enum.Material.Wood,
		Parent = treeModel,
	})

	-- Root flares
	for i = 1, 2 do
		createStaticPart({
			Name = `RootFlare_{i}`,
			Size = Vector3.new(trunkRadius * 1.45, 1.4 * scale, trunkRadius * 0.8),
			CFrame = CFrame.new(basePos.X, FLOOR_TOP_Y + 0.6 * scale, basePos.Z) * CFrame.Angles(0, math.rad(i * 90 - 45), 0),
			Color = Color3.fromRGB(102, 70, 42),
			Material = Enum.Material.Wood,
			Parent = treeModel,
		})
	end

	-- Layered lush foliage canopy
	createStaticPart({
		Name = "CanopyMain",
		Size = Vector3.new(11.5 * scale, 7.5 * scale, 11.5 * scale),
		CFrame = trunk.CFrame * CFrame.new(0, trunkHeight * 0.5 + 1.8 * scale, 0),
		Color = leafPrimary,
		Material = Enum.Material.Grass,
		Shape = Enum.PartType.Ball,
		Parent = treeModel,
	})

	createStaticPart({
		Name = "CanopyTop",
		Size = Vector3.new(8.2 * scale, 6.2 * scale, 8.2 * scale),
		CFrame = trunk.CFrame * CFrame.new(0.8 * scale, trunkHeight * 0.5 + 4.8 * scale, -0.6 * scale),
		Color = leafSecondary,
		Material = Enum.Material.Grass,
		Shape = Enum.PartType.Ball,
		Parent = treeModel,
	})

	createStaticPart({
		Name = "CanopySide",
		Size = Vector3.new(7.6 * scale, 5.5 * scale, 7.6 * scale),
		CFrame = trunk.CFrame * CFrame.new(-2.4 * scale, trunkHeight * 0.5 + 1.4 * scale, 1.8 * scale),
		Color = leafSecondary,
		Material = Enum.Material.Grass,
		Shape = Enum.PartType.Ball,
		Parent = treeModel,
	})
end

local function buildWarmStreetLamp(parent: Instance, name: string, basePos: Vector3)
	local lampModel = Instance.new("Model")
	lampModel.Name = name
	lampModel.Parent = parent

	createStaticPart({
		Name = "StonePlinth",
		Size = Vector3.new(2.4, 1.8, 2.4),
		CFrame = CFrame.new(basePos.X, FLOOR_TOP_Y + 0.9, basePos.Z),
		Color = Color3.fromRGB(178, 166, 148),
		Material = Enum.Material.Cobblestone,
		Parent = lampModel,
	})

	local post = createStaticPart({
		Name = "TimberPost",
		Size = Vector3.new(1.1, 11.5, 1.1),
		CFrame = CFrame.new(basePos.X, FLOOR_TOP_Y + 7.5, basePos.Z),
		Color = Color3.fromRGB(98, 66, 40),
		Material = Enum.Material.Wood,
		Parent = lampModel,
	})

	createStaticPart({
		Name = "CrossArm",
		Size = Vector3.new(2.8, 0.7, 0.8),
		CFrame = post.CFrame * CFrame.new(0.7, 5.2, 0),
		Color = Color3.fromRGB(92, 60, 36),
		Material = Enum.Material.Wood,
		Parent = lampModel,
	})

	local lanternGlass = createStaticPart({
		Name = "LanternGlass",
		Size = Vector3.new(1.5, 1.9, 1.5),
		CFrame = post.CFrame * CFrame.new(1.4, 3.8, 0),
		Color = Color3.fromRGB(255, 224, 152),
		Material = Enum.Material.Glass,
		Transparency = 0.15,
		CanCollide = false,
		Parent = lampModel,
	})
	addPointLight(lanternGlass, Color3.fromRGB(255, 214, 142), 1.8, 42, true)

	createStaticPart({
		Name = "LanternCap",
		Size = Vector3.new(2.0, 0.5, 2.0),
		CFrame = lanternGlass.CFrame * CFrame.new(0, 1.15, 0),
		Color = Color3.fromRGB(74, 58, 46),
		Material = Enum.Material.Slate,
		CanCollide = false,
		Parent = lampModel,
	})
end

local function buildTownBuilding(
	parent: Instance,
	name: string,
	centerCF: CFrame,
	width: number,
	height: number,
	depth: number,
	roofColor: Color3,
	awningColor: Color3,
	shopLabel: string
)
	local bldg = Instance.new("Model")
	bldg.Name = name
	bldg.Parent = parent

	-- Stone foundation
	createStaticPart({
		Name = "Foundation",
		Size = Vector3.new(width + 0.8, 1.6, depth + 0.8),
		CFrame = centerCF * CFrame.new(0, 0.8, 0),
		Color = Color3.fromRGB(168, 156, 138),
		Material = Enum.Material.Cobblestone,
		Parent = bldg,
	})

	-- Warm plaster / light stone walls
	local wallCenterCF = centerCF * CFrame.new(0, 1.6 + height * 0.5, 0)
	createStaticPart({
		Name = "MainWalls",
		Size = Vector3.new(width, height, depth),
		CFrame = wallCenterCF,
		Color = Color3.fromRGB(238, 226, 202),
		Material = Enum.Material.Brick,
		Parent = bldg,
	})

	-- Timber corner beams & horizontal crossbeam
	for _, xSide in { -1, 1 } do
		for _, zSide in { -1, 1 } do
			createStaticPart({
				Name = "CornerTimber",
				Size = Vector3.new(1.1, height, 1.1),
				CFrame = wallCenterCF * CFrame.new(xSide * (width * 0.5 - 0.35), 0, zSide * (depth * 0.5 - 0.35)),
				Color = Color3.fromRGB(108, 72, 42),
				Material = Enum.Material.Wood,
				Parent = bldg,
			})
		end
	end

	createStaticPart({
		Name = "MidTimberBelt",
		Size = Vector3.new(width + 0.4, 0.9, depth + 0.4),
		CFrame = centerCF * CFrame.new(0, 1.6 + height * 0.52, 0),
		Color = Color3.fromRGB(108, 72, 42),
		Material = Enum.Material.Wood,
		Parent = bldg,
	})

	-- Front wooden door (facing -Z local of centerCF)
	createStaticPart({
		Name = "ShopDoor",
		Size = Vector3.new(4.4, 7.2, 0.5),
		CFrame = centerCF * CFrame.new(0, 1.6 + 3.6, -(depth * 0.5 + 0.15)),
		Color = Color3.fromRGB(122, 80, 44),
		Material = Enum.Material.WoodPlanks,
		Parent = bldg,
	})

	-- Warm sunlit windows
	for _, side in { -1, 1 } do
		local win = createStaticPart({
			Name = `Window_{if side == -1 then "L" else "R"}`,
			Size = Vector3.new(3.4, 3.6, 0.4),
			CFrame = centerCF * CFrame.new(side * (width * 0.3), 1.6 + height * 0.62, -(depth * 0.5 + 0.12)),
			Color = Color3.fromRGB(252, 226, 162),
			Material = Enum.Material.Glass,
			Transparency = 0.15,
			Parent = bldg,
		})
		addPointLight(win, Color3.fromRGB(255, 216, 148), 0.9, 18, false)
	end

	-- Cloth shop awning over the front
	createStaticPart({
		Name = "ShopAwning",
		Size = Vector3.new(width * 0.82, 0.5, 4.2),
		CFrame = centerCF * CFrame.new(0, 1.6 + 8.0, -(depth * 0.5 + 1.8)) * CFrame.Angles(math.rad(-16), 0, 0),
		Color = awningColor,
		Material = Enum.Material.Fabric,
		Parent = bldg,
	})

	-- Wooden shop signboard
	local signBoard = createStaticPart({
		Name = "ShopSign",
		Size = Vector3.new(9.5, 2.2, 0.5),
		CFrame = centerCF * CFrame.new(0, 1.6 + height - 2.0, -(depth * 0.5 + 0.3)),
		Color = Color3.fromRGB(96, 64, 38),
		Material = Enum.Material.Wood,
		Parent = bldg,
	})
	addGateSign(signBoard, Enum.NormalId.Front, shopLabel, "HUNTER GUILD QUARTER", awningColor)

	-- Classic pitched roof (2 opposing wedges)
	local roofHeight = 5.6
	local roofOverhang = 1.8
	local halfRoofDepth = (depth + roofOverhang * 2) * 0.5
	local roofY = 1.6 + height + roofHeight * 0.5

	createStaticWedge({
		Name = "RoofFrontSlope",
		Size = Vector3.new(width + roofOverhang * 2, roofHeight, halfRoofDepth),
		CFrame = centerCF * CFrame.new(0, roofY, -halfRoofDepth * 0.5) * CFrame.Angles(0, math.rad(180), 0),
		Color = roofColor,
		Material = Enum.Material.Slate,
		Parent = bldg,
	})

	createStaticWedge({
		Name = "RoofBackSlope",
		Size = Vector3.new(width + roofOverhang * 2, roofHeight, halfRoofDepth),
		CFrame = centerCF * CFrame.new(0, roofY, halfRoofDepth * 0.5),
		Color = roofColor,
		Material = Enum.Material.Slate,
		Parent = bldg,
	})
end

local function buildCentralFountain(parent: Instance, centerZ: number)
	local fountain = Instance.new("Model")
	fountain.Name = "TownPlazaFountain"
	fountain.Parent = parent

	-- Outer stone basin rim (cylinder laid flat)
	createStaticPart({
		Name = "BasinBase",
		Size = Vector3.new(2.2, 13.5, 13.5),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 1.3, centerZ) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(208, 198, 180),
		Material = Enum.Material.Limestone,
		Shape = Enum.PartType.Cylinder,
		Parent = fountain,
	})

	-- Clear sparkling water pool inside basin
	createStaticPart({
		Name = "FountainWater",
		Size = Vector3.new(1.8, 11.4, 11.4),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 1.65, centerZ) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(96, 188, 224),
		Material = Enum.Material.Glass,
		Transparency = 0.22,
		Shape = Enum.PartType.Cylinder,
		Parent = fountain,
	})

	-- Central carved stone column & upper water bowl
	createStaticPart({
		Name = "CenterColumn",
		Size = Vector3.new(5.8, 3.0, 3.0),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 3.4, centerZ) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(216, 206, 188),
		Material = Enum.Material.Limestone,
		Shape = Enum.PartType.Cylinder,
		Parent = fountain,
	})

	createStaticPart({
		Name = "UpperBowl",
		Size = Vector3.new(1.1, 6.4, 6.4),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 5.6, centerZ) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(212, 202, 184),
		Material = Enum.Material.Limestone,
		Shape = Enum.PartType.Cylinder,
		Parent = fountain,
	})

	local spout = createStaticPart({
		Name = "WaterSpoutCrest",
		Size = Vector3.new(2.0, 2.0, 2.0),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 6.9, centerZ),
		Color = Color3.fromRGB(132, 212, 242),
		Material = Enum.Material.Glass,
		Transparency = 0.2,
		Shape = Enum.PartType.Ball,
		Parent = fountain,
	})

	local splash = Instance.new("ParticleEmitter")
	splash.Name = "WaterMist"
	splash.Color = ColorSequence.new(Color3.fromRGB(215, 244, 255))
	splash.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	splash.Rate = 18
	splash.Lifetime = NumberRange.new(0.8, 1.3)
	splash.Speed = NumberRange.new(3, 5)
	splash.SpreadAngle = Vector2.new(45, 45)
	splash.Acceleration = Vector3.new(0, -10, 0)
	splash.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 0.8),
	})
	splash.Parent = spout
end

local function buildPerimeterBorder(
	parent: Instance,
	centerZ: number,
	borderStyle: "TownStone" | "ForestRidge" | "CanyonCliff",
	openNorth: boolean,
	openSouth: boolean
)
	local halfW = ZONE_WIDTH * 0.5
	local halfD = ZONE_DEPTH * 0.5

	local wallHeight = if borderStyle == "CanyonCliff" then 22 elseif borderStyle == "ForestRidge" then 14 else 13
	local wallThickness = if borderStyle == "TownStone" then 4.5 else 7
	local wallY = FLOOR_TOP_Y + wallHeight * 0.5

	local wallColor = if borderStyle == "TownStone"
		then Color3.fromRGB(196, 182, 158)
		elseif borderStyle == "ForestRidge" then Color3.fromRGB(118, 128, 102)
		else Color3.fromRGB(154, 108, 72)

	local wallMaterial = if borderStyle == "TownStone"
		then Enum.Material.Brick
		elseif borderStyle == "ForestRidge" then Enum.Material.Rock
		else Enum.Material.Sandstone

	-- East & West solid boundaries
	for _, side in { -1, 1 } do
		createStaticPart({
			Name = if side == -1 then "WestBoundary" else "EastBoundary",
			Size = Vector3.new(wallThickness, wallHeight, ZONE_DEPTH),
			CFrame = CFrame.new(side * (halfW - wallThickness * 0.5), wallY, centerZ),
			Color = wallColor,
			Material = wallMaterial,
			Parent = parent,
		})

		if borderStyle == "ForestRidge" then
			-- Grassy ridge crest along forest border
			createStaticPart({
				Name = if side == -1 then "WestGrassCrest" else "EastGrassCrest",
				Size = Vector3.new(wallThickness + 1.2, 2.2, ZONE_DEPTH),
				CFrame = CFrame.new(side * (halfW - wallThickness * 0.5), FLOOR_TOP_Y + wallHeight + 0.8, centerZ),
				Color = Color3.fromRGB(86, 158, 74),
				Material = Enum.Material.Grass,
				Parent = parent,
			})
		elseif borderStyle == "TownStone" then
			-- Classic stone coping cap along town walls
			createStaticPart({
				Name = if side == -1 then "WestWallCap" else "EastWallCap",
				Size = Vector3.new(wallThickness + 0.8, 1.2, ZONE_DEPTH),
				CFrame = CFrame.new(side * (halfW - wallThickness * 0.5), FLOOR_TOP_Y + wallHeight + 0.5, centerZ),
				Color = Color3.fromRGB(168, 154, 134),
				Material = Enum.Material.Cobblestone,
				Parent = parent,
			})
		end
	end

	-- North & South walls (with open passable gate when adjacent to another zone)
	local segmentWidth = (ZONE_WIDTH - GATE_HALF_WIDTH * 2) * 0.5
	local segmentOffsetX = GATE_HALF_WIDTH + segmentWidth * 0.5

	local function buildNorthSouthEdge(zPos: number, isOpen: boolean, prefix: string)
		if isOpen then
			for _, side in { -1, 1 } do
				createStaticPart({
					Name = `{prefix}Boundary_{if side == -1 then "W" else "E"}`,
					Size = Vector3.new(segmentWidth, wallHeight, wallThickness),
					CFrame = CFrame.new(side * segmentOffsetX, wallY, zPos),
					Color = wallColor,
					Material = wallMaterial,
					Parent = parent,
				})
			end
		else
			createStaticPart({
				Name = `{prefix}Boundary_Closed`,
				Size = Vector3.new(ZONE_WIDTH, wallHeight, wallThickness),
				CFrame = CFrame.new(0, wallY, zPos),
				Color = wallColor,
				Material = wallMaterial,
				Parent = parent,
			})
		end
	end

	buildNorthSouthEdge(centerZ - halfD, openNorth, "North")
	buildNorthSouthEdge(centerZ + halfD, openSouth, "South")

	-- Natural / architectural corner landmarks (stone watchposts or cliff buttresses)
	for _, xSide in { -1, 1 } do
		for _, zSide in { -1, 1 } do
			createStaticPart({
				Name = "CornerButtress",
				Size = Vector3.new(7, wallHeight + 3.5, 7),
				CFrame = CFrame.new(xSide * (halfW - 4), FLOOR_TOP_Y + (wallHeight + 3.5) * 0.5, centerZ + zSide * (halfD - 4)),
				Color = if borderStyle == "TownStone" then Color3.fromRGB(172, 158, 138) else wallColor,
				Material = if borderStyle == "TownStone" then Enum.Material.Cobblestone else wallMaterial,
				Parent = parent,
			})
		end
	end
end

local function buildZoneGate(
	parent: Instance,
	gateName: string,
	zPos: number,
	southColor: Color3,
	northColor: Color3,
	southTitle: string,
	southSubtitle: string,
	northTitle: string,
	northSubtitle: string
)
	local gateModel = Instance.new("Model")
	gateModel.Name = gateName
	gateModel.Parent = parent

	local pillarHeight = 19
	local archWidth = GATE_HALF_WIDTH * 2 + 8

	for _, side in { -1, 1 } do
		local pillar = createStaticPart({
			Name = if side == -1 then "GateStonePillarWest" else "GateStonePillarEast",
			Size = Vector3.new(5.2, pillarHeight, 6.2),
			CFrame = CFrame.new(side * (GATE_HALF_WIDTH + 2.5), FLOOR_TOP_Y + pillarHeight * 0.5, zPos),
			Color = Color3.fromRGB(186, 174, 152),
			Material = Enum.Material.Cobblestone,
			Parent = gateModel,
		})

		createStaticPart({
			Name = "PillarTimberBand",
			Size = Vector3.new(5.6, 1.4, 6.6),
			CFrame = pillar.CFrame * CFrame.new(0, pillarHeight * 0.32, 0),
			Color = Color3.fromRGB(108, 72, 42),
			Material = Enum.Material.Wood,
			Parent = gateModel,
		})

		-- Warm hanging lanterns on both faces of the gate
		for _, zFace in { -1, 1 } do
			local lantern = createStaticPart({
				Name = "GateLantern",
				Size = Vector3.new(1.3, 1.7, 1.3),
				CFrame = pillar.CFrame * CFrame.new(-side * 2.2, 2.2, zFace * 3.2),
				Color = Color3.fromRGB(255, 222, 148),
				Material = Enum.Material.Glass,
				Transparency = 0.15,
				CanCollide = false,
				Parent = gateModel,
			})
			addPointLight(lantern, Color3.fromRGB(255, 212, 138), 1.5, 28, false)
		end
	end

	-- Timber & carved stone archway beam
	local lintel = createStaticPart({
		Name = "GateTimberHeader",
		Size = Vector3.new(archWidth, 4.4, 6.4),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + pillarHeight + 1.6, zPos),
		Color = Color3.fromRGB(104, 70, 42),
		Material = Enum.Material.Wood,
		Parent = gateModel,
	})

	-- Pitched tiled gate roof cap
	createStaticPart({
		Name = "GateRoofCap",
		Size = Vector3.new(archWidth + 2.4, 1.6, 7.6),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + pillarHeight + 4.4, zPos),
		Color = Color3.fromRGB(164, 86, 58),
		Material = Enum.Material.Slate,
		Parent = gateModel,
	})

	addGateSign(lintel, Enum.NormalId.Back, northTitle, northSubtitle, northColor)
	addGateSign(lintel, Enum.NormalId.Front, southTitle, southSubtitle, southColor)

	-- Cobblestone threshold crossing
	createStaticPart({
		Name = "GateStoneThreshold",
		Size = Vector3.new(GATE_HALF_WIDTH * 2, 0.16, 3.4),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.08, zPos),
		Color = Color3.fromRGB(178, 166, 146),
		Material = Enum.Material.Cobblestone,
		CanCollide = false,
		CanQuery = false,
		Parent = gateModel,
	})
end

local function createMobSpawnMarker(
	parent: Folder,
	index: number,
	position: Vector3,
	zoneName: string,
	archetypeId: string,
	isMiniBoss: boolean,
	accentColor: Color3
): Part
	-- Subtle natural stone/earth ring marker (kept exact attributes & names for MobService 3.2)
	local marker = createStaticPart({
		Name = if isMiniBoss then `MiniBossSpawn_{index}` else `MobSpawn_{index}`,
		Size = if isMiniBoss then Vector3.new(0.16, 10, 10) else Vector3.new(0.12, 4.5, 4.5),
		CFrame = CFrame.new(position.X, FLOOR_TOP_Y + 0.08, position.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = accentColor,
		Material = Enum.Material.Limestone,
		Transparency = if isMiniBoss then 0.55 else 0.78,
		CanCollide = false,
		CanQuery = false,
		Shape = Enum.PartType.Cylinder,
		Parent = parent,
	})

	marker:SetAttribute("ZoneName", zoneName)
	marker:SetAttribute("MobArchetype", archetypeId)
	marker:SetAttribute("IsMiniBoss", isMiniBoss)
	marker:SetAttribute("SpawnIndex", index)
	return marker
end

local function buildTheCitadel(worldFolder: Folder, zoneDef: ZoneDefinition)
	local folder = Instance.new("Folder")
	folder.Name = zoneDef.FolderName
	folder.Parent = worldFolder

	createZoneBounds(zoneDef, folder)

	-- Greed Island safe Hunter town: warm green town lawns + bright brick/cobblestone square
	createStaticPart({
		Name = "CitadelGrassBase",
		Size = Vector3.new(ZONE_WIDTH, FLOOR_HEIGHT, ZONE_DEPTH),
		CFrame = CFrame.new(0, FLOOR_CENTER_Y, zoneDef.CenterZ),
		Color = Color3.fromRGB(102, 168, 86),
		Material = Enum.Material.Grass,
		Parent = folder,
	})

	-- Bright warm stone brick town square
	createStaticPart({
		Name = "TownCobbleSquare",
		Size = Vector3.new(88, 0.22, 92),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.11, zoneDef.CenterZ + 4),
		Color = Color3.fromRGB(214, 198, 172),
		Material = Enum.Material.Cobblestone,
		Parent = folder,
	})

	-- Raised circular/square inner sandstone plaza around the central fountain
	createStaticPart({
		Name = "CentralPlazaDeck",
		Size = Vector3.new(54, 0.34, 54),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.22, zoneDef.CenterZ),
		Color = Color3.fromRGB(228, 214, 186),
		Material = Enum.Material.Brick,
		Parent = folder,
	})

	-- Stone road leading North to Frontier Sector gate
	createStaticPart({
		Name = "NorthTownRoad",
		Size = Vector3.new(24, 0.24, 56),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.12, zoneDef.CenterZ - 52),
		Color = Color3.fromRGB(204, 188, 162),
		Material = Enum.Material.Cobblestone,
		Parent = folder,
	})

	-- Central Greed Island town fountain
	buildCentralFountain(folder, zoneDef.CenterZ)

	-- Phase 5: Ancient Greed Island Card Binder Pedestal units (`InstallPod` contract: pod_01, pod_02, pod_03)
	-- Placed cleanly around the West plaza quarter facing the central town fountain square
	local podsFolder = Instance.new("Folder")
	podsFolder.Name = "InstallPods"
	podsFolder.Parent = folder

	local plazaDeckTopY = FLOOR_TOP_Y + 0.39
	local cobbleSquareTopY = FLOOR_TOP_Y + 0.22

	local podPlacements = {
		{
			PodId = "pod_01",
			Pos = Vector3.new(-17, plazaDeckTopY, zoneDef.CenterZ - 11),
			LookAt = Vector3.new(0, plazaDeckTopY, zoneDef.CenterZ - 4),
		},
		{
			PodId = "pod_02",
			Pos = Vector3.new(-19, plazaDeckTopY, zoneDef.CenterZ - 2),
			LookAt = Vector3.new(0, plazaDeckTopY, zoneDef.CenterZ - 2),
		},
		{
			PodId = "pod_03",
			Pos = Vector3.new(-17, plazaDeckTopY, zoneDef.CenterZ + 7),
			LookAt = Vector3.new(0, plazaDeckTopY, zoneDef.CenterZ + 2),
		},
	}

	for _, podInfo in podPlacements do
		local podModel = CitadelPrefabBuilder.BuildInstallPod({
			PodId = podInfo.PodId,
			CFrame = CFrame.lookAt(podInfo.Pos, podInfo.LookAt),
		})
		podModel.Parent = podsFolder
	end

	-- Phase 6: Hunter Craftsman / Relic Appraiser (`NPCTechnician`) stationed at the Gear & Appraisal shop front
	local npcFolder = Instance.new("Folder")
	npcFolder.Name = "CitadelNPCs"
	npcFolder.Parent = folder

	local shopFrontPos = Vector3.new(41, cobbleSquareTopY, zoneDef.CenterZ - 16)
	local shopLookTarget = Vector3.new(0, cobbleSquareTopY, zoneDef.CenterZ - 16)
	local technicianModel = CitadelPrefabBuilder.BuildNPCTechnician({
		NpcId = "npc_technician_01",
		DisplayName = "Master Zepile",
		RoleTitle = "HUNTER CRAFTSMAN • GEAR & APPRAISAL",
		CFrame = CFrame.lookAt(shopFrontPos, shopLookTarget),
		IncludeWorkbench = true,
	})
	technicianModel.Parent = npcFolder

	-- Wooden benches around the fountain plaza
	for _, side in { -1, 1 } do
		createStaticPart({
			Name = `PlazaBench_{if side == -1 then "W" else "E"}`,
			Size = Vector3.new(2.2, 1.4, 8.5),
			CFrame = CFrame.new(side * 12, FLOOR_TOP_Y + 1.0, zoneDef.CenterZ + 12),
			Color = Color3.fromRGB(122, 82, 46),
			Material = Enum.Material.WoodPlanks,
			Parent = folder,
		})
	end

	-- Classic Greed Island timber & brick shops framing the town square
	buildTownBuilding(
		folder,
		"CardShopWest",
		CFrame.new(-55, FLOOR_TOP_Y, zoneDef.CenterZ - 16) * CFrame.Angles(0, math.rad(-90), 0),
		26,
		14,
		18,
		Color3.fromRGB(178, 86, 56),
		Color3.fromRGB(58, 134, 94),
		"SPELL CARD SHOP"
	)

	buildTownBuilding(
		folder,
		"TavernWestSouth",
		CFrame.new(-55, FLOOR_TOP_Y, zoneDef.CenterZ + 22) * CFrame.Angles(0, math.rad(-90), 0),
		28,
		15,
		18,
		Color3.fromRGB(154, 78, 52),
		Color3.fromRGB(198, 136, 58),
		"HUNTER TAVERN"
	)

	buildTownBuilding(
		folder,
		"GearSmithEast",
		CFrame.new(55, FLOOR_TOP_Y, zoneDef.CenterZ - 16) * CFrame.Angles(0, math.rad(90), 0),
		26,
		14,
		18,
		Color3.fromRGB(78, 108, 136),
		Color3.fromRGB(184, 76, 62),
		"GEAR & APPRAISAL"
	)

	buildTownBuilding(
		folder,
		"GuildHallEastSouth",
		CFrame.new(55, FLOOR_TOP_Y, zoneDef.CenterZ + 22) * CFrame.Angles(0, math.rad(90), 0),
		28,
		16,
		18,
		Color3.fromRGB(168, 84, 54),
		Color3.fromRGB(68, 122, 168),
		"GUILD HALL"
	)

	-- Warm lantern street lamps around the plaza & north road
	local lampPositions = {
		Vector3.new(-24, 0, zoneDef.CenterZ - 24),
		Vector3.new(24, 0, zoneDef.CenterZ - 24),
		Vector3.new(-24, 0, zoneDef.CenterZ + 24),
		Vector3.new(24, 0, zoneDef.CenterZ + 24),
		Vector3.new(-14, 0, zoneDef.CenterZ - 54),
		Vector3.new(14, 0, zoneDef.CenterZ - 54),
	}
	for i, pos in lampPositions do
		buildWarmStreetLamp(folder, `TownStreetLamp_{i}`, pos)
	end

	-- Lush shade trees around the town square
	local townTrees = {
		{ Pos = Vector3.new(-36, 0, zoneDef.CenterZ - 42), Scale = 1.1 },
		{ Pos = Vector3.new(36, 0, zoneDef.CenterZ - 42), Scale = 1.15 },
		{ Pos = Vector3.new(-36, 0, zoneDef.CenterZ + 48), Scale = 1.05 },
		{ Pos = Vector3.new(36, 0, zoneDef.CenterZ + 48), Scale = 1.1 },
		{ Pos = Vector3.new(-62, 0, zoneDef.CenterZ + 56), Scale = 1.25 },
		{ Pos = Vector3.new(62, 0, zoneDef.CenterZ + 56), Scale = 1.25 },
	}
	for i, tree in townTrees do
		buildTree(
			folder,
			`TownShadeTree_{i}`,
			tree.Pos,
			tree.Scale,
			Color3.fromRGB(84, 166, 74),
			Color3.fromRGB(108, 186, 88)
		)
	end

	-- SpawnLocation inside The Citadel facing North (-Z) toward the fountain & gate
	local spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "CitadelSpawnLocation"
	spawnLocation.Size = Vector3.new(10, 0.5, 10)
	spawnLocation.CFrame = CFrame.lookAt(
		Vector3.new(0, FLOOR_TOP_Y + 0.25, zoneDef.CenterZ + 44),
		Vector3.new(0, FLOOR_TOP_Y + 0.25, zoneDef.CenterZ)
	)
	spawnLocation.Anchored = true
	spawnLocation.Neutral = true
	spawnLocation.Enabled = true
	spawnLocation.Duration = 0
	spawnLocation.Color = Color3.fromRGB(232, 216, 186)
	spawnLocation.Material = Enum.Material.Limestone
	spawnLocation.TopSurface = Enum.SurfaceType.Smooth
	spawnLocation.Parent = folder

	buildPerimeterBorder(folder, zoneDef.CenterZ, "TownStone", true, false)
end

local function buildFrontierSector(worldFolder: Folder, zoneDef: ZoneDefinition)
	local folder = Instance.new("Folder")
	folder.Name = zoneDef.FolderName
	folder.Parent = worldFolder

	createZoneBounds(zoneDef, folder)

	-- Fresh lush green meadow & woodland floor
	createStaticPart({
		Name = "FrontierGrasslandFloor",
		Size = Vector3.new(ZONE_WIDTH, FLOOR_HEIGHT, ZONE_DEPTH),
		CFrame = CFrame.new(0, FLOOR_CENTER_Y, zoneDef.CenterZ),
		Color = Color3.fromRGB(88, 166, 76),
		Material = Enum.Material.Grass,
		Parent = folder,
	})

	-- Winding natural dirt trail connecting South Gate (Citadel) to North Gate (Contested Canyon)
	local trailSegments = {
		{ Pos = Vector3.new(0, 0, zoneDef.CenterZ + 58), Size = Vector3.new(18, 0.18, 42), RotY = 4 },
		{ Pos = Vector3.new(-5, 0, zoneDef.CenterZ + 20), Size = Vector3.new(17, 0.18, 40), RotY = -10 },
		{ Pos = Vector3.new(4, 0, zoneDef.CenterZ - 18), Size = Vector3.new(17, 0.18, 42), RotY = 11 },
		{ Pos = Vector3.new(0, 0, zoneDef.CenterZ - 58), Size = Vector3.new(18, 0.18, 42), RotY = -4 },
	}
	for i, seg in trailSegments do
		createStaticPart({
			Name = `DirtTrail_{i}`,
			Size = seg.Size,
			CFrame = CFrame.new(seg.Pos.X, FLOOR_TOP_Y + 0.09, seg.Pos.Z) * CFrame.Angles(0, math.rad(seg.RotY), 0),
			Color = Color3.fromRGB(154, 122, 82),
			Material = Enum.Material.Ground,
			Parent = folder,
		})
	end

	-- Gentle grassy knolls & natural mossy boulders (keeping mob patrol lanes clear)
	local boulders = {
		{ Pos = Vector3.new(-22, 2.0, zoneDef.CenterZ + 28), Size = Vector3.new(8, 4.5, 7), RotY = 18 },
		{ Pos = Vector3.new(24, 2.4, zoneDef.CenterZ + 24), Size = Vector3.new(10, 5.2, 8), RotY = -24 },
		{ Pos = Vector3.new(-24, 1.8, zoneDef.CenterZ - 18), Size = Vector3.new(9, 4.2, 6.5), RotY = 32 },
		{ Pos = Vector3.new(22, 2.2, zoneDef.CenterZ - 26), Size = Vector3.new(8.5, 4.8, 7.5), RotY = -15 },
		{ Pos = Vector3.new(-60, 3.2, zoneDef.CenterZ - 18), Size = Vector3.new(14, 7.0, 11), RotY = 14 },
		{ Pos = Vector3.new(60, 3.0, zoneDef.CenterZ + 16), Size = Vector3.new(13, 6.5, 11), RotY = -20 },
	}
	for i, rock in boulders do
		createStaticPart({
			Name = `MeadowBoulder_{i}`,
			Size = rock.Size,
			CFrame = CFrame.new(rock.Pos.X, FLOOR_TOP_Y + rock.Pos.Y, rock.Pos.Z) * CFrame.Angles(0, math.rad(rock.RotY), 0),
			Color = Color3.fromRGB(134, 138, 128),
			Material = Enum.Material.Rock,
			Parent = folder,
		})
	end

	-- Woodland trees & bushes across the grassland
	local forestTrees = {
		{ Pos = Vector3.new(-58, 0, zoneDef.CenterZ + 56), Scale = 1.3 },
		{ Pos = Vector3.new(-46, 0, zoneDef.CenterZ + 24), Scale = 1.1 },
		{ Pos = Vector3.new(-62, 0, zoneDef.CenterZ + 2), Scale = 1.25 },
		{ Pos = Vector3.new(-54, 0, zoneDef.CenterZ - 56), Scale = 1.2 },
		{ Pos = Vector3.new(-18, 0, zoneDef.CenterZ + 60), Scale = 0.95 },
		{ Pos = Vector3.new(58, 0, zoneDef.CenterZ + 58), Scale = 1.25 },
		{ Pos = Vector3.new(52, 0, zoneDef.CenterZ + 24), Scale = 1.05 },
		{ Pos = Vector3.new(62, 0, zoneDef.CenterZ - 18), Scale = 1.3 },
		{ Pos = Vector3.new(56, 0, zoneDef.CenterZ - 58), Scale = 1.15 },
		{ Pos = Vector3.new(18, 0, zoneDef.CenterZ - 60), Scale = 1.0 },
		{ Pos = Vector3.new(-18, 0, zoneDef.CenterZ - 2), Scale = 0.95 },
		{ Pos = Vector3.new(18, 0, zoneDef.CenterZ + 6), Scale = 0.95 },
	}
	for i, tree in forestTrees do
		buildTree(
			folder,
			`ForestTree_{i}`,
			tree.Pos,
			tree.Scale,
			Color3.fromRGB(72, 154, 66),
			Color3.fromRGB(98, 178, 82)
		)
	end

	-- Wooden trail signposts with warm lanterns along the dirt road
	local trailLanterns = {
		Vector3.new(-12, 0, zoneDef.CenterZ + 44),
		Vector3.new(12, 0, zoneDef.CenterZ + 4),
		Vector3.new(-12, 0, zoneDef.CenterZ - 42),
	}
	for i, pos in trailLanterns do
		buildWarmStreetLamp(folder, `TrailWaypost_{i}`, pos)
	end

	-- MobSpawnPoints for Frontier Sector (exact keys & positions preserved for MobService 3.2)
	local spawnFolder = Instance.new("Folder")
	spawnFolder.Name = "MobSpawnPoints"
	spawnFolder.Parent = folder

	local frontierSpawns = {
		{ Pos = Vector3.new(-32, 0, zoneDef.CenterZ + 44), Archetype = "DroneStalker" },
		{ Pos = Vector3.new(34, 0, zoneDef.CenterZ + 42), Archetype = "DroneStalker" },
		{ Pos = Vector3.new(-48, 0, zoneDef.CenterZ + 4), Archetype = "SentinelBrute" },
		{ Pos = Vector3.new(32, 0, zoneDef.CenterZ - 6), Archetype = "DroneStalker" },
		{ Pos = Vector3.new(-34, 0, zoneDef.CenterZ - 44), Archetype = "DroneStalker" },
		{ Pos = Vector3.new(36, 0, zoneDef.CenterZ - 46), Archetype = "SentinelBrute" },
	}
	for i, entry in frontierSpawns do
		createMobSpawnMarker(spawnFolder, i, entry.Pos, zoneDef.Name, entry.Archetype, false, zoneDef.AccentColor)
	end

	buildPerimeterBorder(folder, zoneDef.CenterZ, "ForestRidge", true, true)
end

local function buildContestedZone(worldFolder: Folder, zoneDef: ZoneDefinition)
	local folder = Instance.new("Folder")
	folder.Name = zoneDef.FolderName
	folder.Parent = worldFolder

	createZoneBounds(zoneDef, folder)

	-- Sun-baked brownish rocky canyon floor
	createStaticPart({
		Name = "CanyonEarthFloor",
		Size = Vector3.new(ZONE_WIDTH, FLOOR_HEIGHT, ZONE_DEPTH),
		CFrame = CFrame.new(0, FLOOR_CENTER_Y, zoneDef.CenterZ),
		Color = Color3.fromRGB(168, 128, 88),
		Material = Enum.Material.Sandstone,
		Parent = folder,
	})

	-- Old weathered stone causeway / bridge path leading from South Gate into the Central Ruins Arena
	createStaticPart({
		Name = "AncientStoneCauseway",
		Size = Vector3.new(18, 0.35, 46),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.18, zoneDef.CenterZ + 55),
		Color = Color3.fromRGB(186, 170, 144),
		Material = Enum.Material.Cobblestone,
		Parent = folder,
	})

	for _, side in { -1, 1 } do
		createStaticPart({
			Name = `BridgeParapet_{if side == -1 then "W" else "E"}`,
			Size = Vector3.new(1.8, 2.4, 36),
			CFrame = CFrame.new(side * 9.2, FLOOR_TOP_Y + 1.2, zoneDef.CenterZ + 54),
			Color = Color3.fromRGB(172, 156, 130),
			Material = Enum.Material.Cobblestone,
			Parent = folder,
		})
	end

	-- Open Central Ancient Ruins Arena for the Ruin Guardian Mini-Boss
	createStaticPart({
		Name = "AncientRuinsArenaFloor",
		Size = Vector3.new(1.0, 56, 56),
		CFrame = CFrame.new(0, FLOOR_TOP_Y - 0.3, zoneDef.CenterZ) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(194, 178, 148),
		Material = Enum.Material.Limestone,
		Shape = Enum.PartType.Cylinder,
		Parent = folder,
	})

	createStaticPart({
		Name = "BossArenaCenterPad",
		Size = Vector3.new(0.6, 26, 26),
		CFrame = CFrame.new(0, FLOOR_TOP_Y - 0.05, zoneDef.CenterZ) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(176, 156, 124),
		Material = Enum.Material.Cobblestone,
		Shape = Enum.PartType.Cylinder,
		Parent = folder,
	})

	-- Ring of weathered ancient stone arches & broken temple walls framing the open arena
	local arenaRadius = 33
	local segments = 12
	for i = 1, segments do
		local angle = (i / segments) * math.pi * 2
		local nextAngle = ((i + 1) / segments) * math.pi * 2
		local midAngle = (angle + nextAngle) * 0.5

		-- Wide North/South & East/West openings for smooth combat navigation
		local deg = math.deg(midAngle)
		local isEntryGap = (deg >= 68 and deg <= 112) or (deg >= 248 and deg <= 292)
		if not isEntryGap then
			local px = math.cos(midAngle) * arenaRadius
			local pz = zoneDef.CenterZ + math.sin(midAngle) * arenaRadius
			local wallH = if i % 2 == 0 then 5.5 else 3.8
			createStaticPart({
				Name = `RuinRingWall_{i}`,
				Size = Vector3.new(13, wallH, 3.6),
				CFrame = CFrame.lookAt(
					Vector3.new(px, FLOOR_TOP_Y + wallH * 0.5, pz),
					Vector3.new(0, FLOOR_TOP_Y + wallH * 0.5, zoneDef.CenterZ)
				),
				Color = Color3.fromRGB(182, 164, 136),
				Material = Enum.Material.Limestone,
				Parent = folder,
			})
		end
	end

	-- 4 Ancient carved stone pillars & fire braziers around the arena
	local pillarOffsets = {
		Vector3.new(-23, 0, -23),
		Vector3.new(23, 0, -23),
		Vector3.new(-23, 0, 23),
		Vector3.new(23, 0, 23),
	}
	for i, offset in pillarOffsets do
		local colHeight = if i == 2 then 11 else 15 -- One broken ancient column for ruin character
		local col = createStaticPart({
			Name = `AncientRuinColumn_{i}`,
			Size = Vector3.new(3.8, colHeight, 3.8),
			CFrame = CFrame.new(offset.X, FLOOR_TOP_Y + colHeight * 0.5, zoneDef.CenterZ + offset.Z),
			Color = Color3.fromRGB(188, 172, 144),
			Material = Enum.Material.Limestone,
			Parent = folder,
		})

		local brazier = createStaticPart({
			Name = `StoneBrazier_{i}`,
			Size = Vector3.new(4.4, 1.4, 4.4),
			CFrame = col.CFrame * CFrame.new(0, colHeight * 0.5 + 0.7, 0),
			Color = Color3.fromRGB(122, 98, 76),
			Material = Enum.Material.Slate,
			Parent = folder,
		})

		local ember = createStaticPart({
			Name = `BrazierEmber_{i}`,
			Size = Vector3.new(2.6, 0.8, 2.6),
			CFrame = brazier.CFrame * CFrame.new(0, 0.8, 0),
			Color = Color3.fromRGB(242, 158, 62),
			Material = Enum.Material.CrackedLava,
			CanCollide = false,
			Parent = folder,
		})
		addPointLight(ember, Color3.fromRGB(255, 178, 86), 1.8, 38, true)

		local fire = Instance.new("Fire")
		fire.Heat = 6
		fire.Size = 4
		fire.Color = Color3.fromRGB(255, 176, 68)
		fire.SecondaryColor = Color3.fromRGB(214, 84, 32)
		fire.Parent = ember
	end

	-- Stepped brownish canyon rock mesas & ruin archways in the outer perimeter
	local canyonMesas = {
		{ Pos = Vector3.new(-60, 7, zoneDef.CenterZ + 52), Size = Vector3.new(20, 14, 18), RotY = 16 },
		{ Pos = Vector3.new(60, 8, zoneDef.CenterZ + 50), Size = Vector3.new(18, 16, 20), RotY = -22 },
		{ Pos = Vector3.new(-62, 9, zoneDef.CenterZ - 50), Size = Vector3.new(22, 18, 18), RotY = -14 },
		{ Pos = Vector3.new(62, 8.5, zoneDef.CenterZ - 52), Size = Vector3.new(20, 17, 18), RotY = 24 },
		{ Pos = Vector3.new(0, 6.5, zoneDef.CenterZ - 64), Size = Vector3.new(34, 13, 12), RotY = 0 },
	}
	for i, mesa in canyonMesas do
		createStaticPart({
			Name = `CanyonMesa_{i}`,
			Size = mesa.Size,
			CFrame = CFrame.new(mesa.Pos.X, FLOOR_TOP_Y + mesa.Pos.Y, mesa.Pos.Z) * CFrame.Angles(0, math.rad(mesa.RotY), 0),
			Color = Color3.fromRGB(152, 106, 70),
			Material = Enum.Material.Sandstone,
			Parent = folder,
		})
	end

	-- MobSpawnPoints for Contested Zone (4 outer + 1 central Mini-Boss, exact attributes preserved)
	local spawnFolder = Instance.new("Folder")
	spawnFolder.Name = "MobSpawnPoints"
	spawnFolder.Parent = folder

	local contestedSpawns = {
		{ Pos = Vector3.new(-48, 0, zoneDef.CenterZ + 22), Archetype = "DroneStalker", IsMiniBoss = false },
		{ Pos = Vector3.new(48, 0, zoneDef.CenterZ + 22), Archetype = "SentinelBrute", IsMiniBoss = false },
		{ Pos = Vector3.new(-48, 0, zoneDef.CenterZ - 22), Archetype = "SentinelBrute", IsMiniBoss = false },
		{ Pos = Vector3.new(48, 0, zoneDef.CenterZ - 22), Archetype = "DroneStalker", IsMiniBoss = false },
		{ Pos = Vector3.new(0, 0, zoneDef.CenterZ), Archetype = "ContestedMiniBoss", IsMiniBoss = true },
	}
	for i, entry in contestedSpawns do
		createMobSpawnMarker(
			spawnFolder,
			i,
			entry.Pos,
			zoneDef.Name,
			entry.Archetype,
			entry.IsMiniBoss,
			zoneDef.AccentColor
		)
	end

	buildPerimeterBorder(folder, zoneDef.CenterZ, "CanyonCliff", false, true)
end

local function hasManualMapInWorkspace(): boolean
	local candidates = { "WorldMap", "Map", "Zones" }
	for _, candidateName in candidates do
		local found = Workspace:FindFirstChild(candidateName)
		if found ~= nil and found:GetAttribute("GeneratedByWorldBuilder") ~= true then
			return true
		end
	end
	return false
end

local function collectExistingZoneBounds()
	table.clear(zoneBoundsParts)
	for _, descendant in Workspace:GetDescendants() do
		if descendant:IsA("BasePart") and descendant.Name == "ZoneBounds" and type(descendant:GetAttribute("ZoneName")) == "string" then
			table.insert(zoneBoundsParts, descendant)
		end
	end
end

function WorldBuilderService.IsPositionInsideZone(position: Vector3, targetZoneName: string, paddingStuds: number?): boolean
	local pad = if type(paddingStuds) == "number" then paddingStuds else 0
	for _, bounds in zoneBoundsParts do
		if bounds.Parent ~= nil and bounds:GetAttribute("ZoneName") == targetZoneName then
			local localPos = bounds.CFrame:PointToObjectSpace(position)
			local half = bounds.Size * 0.5
			if
				math.abs(localPos.X) <= (half.X + pad)
				and math.abs(localPos.Y) <= (half.Y + pad)
				and math.abs(localPos.Z) <= (half.Z + pad)
			then
				return true
			end
		end
	end
	return false
end

function WorldBuilderService.GetZoneAtPosition(position: Vector3): string?
	for _, bounds in zoneBoundsParts do
		if bounds.Parent ~= nil then
			local localPos = bounds.CFrame:PointToObjectSpace(position)
			local half = bounds.Size * 0.5
			if math.abs(localPos.X) <= half.X and math.abs(localPos.Y) <= half.Y and math.abs(localPos.Z) <= half.Z then
				local zoneName = bounds:GetAttribute("ZoneName")
				if type(zoneName) == "string" then
					return zoneName
				end
			end
		end
	end
	return nil
end

function WorldBuilderService.GetMobSpawnPoints(zoneName: string?): { BasePart }
	local results: { BasePart } = {}
	local root: Instance = worldRootFolder or Workspace
	for _, descendant in root:GetDescendants() do
		if descendant:IsA("BasePart") and descendant.Parent ~= nil and descendant.Parent.Name == "MobSpawnPoints" then
			local markerZone = descendant:GetAttribute("ZoneName")
			if zoneName == nil or markerZone == zoneName then
				table.insert(results, descendant)
			end
		end
	end
	return results
end

function WorldBuilderService.Init(_self: any, _services: { [string]: any })
	configureNaturalAdventureLighting()
	MobPrefabBuilder.EnsureServerStoragePrefabs()
	CitadelPrefabBuilder.EnsureReplicatedTemplates()
	ShardPrefabBuilder.EnsureReplicatedTemplates()

	if hasManualMapInWorkspace() then
		collectExistingZoneBounds()
		print("[WorldBuilderService] Manual map detected in Workspace; skipping procedural geometry generation.")
		return
	end

	local existingGenerated = Workspace:FindFirstChild("WorldMap")
	if existingGenerated ~= nil and existingGenerated:IsA("Folder") and existingGenerated:GetAttribute("GeneratedByWorldBuilder") == true then
		worldRootFolder = existingGenerated
		collectExistingZoneBounds()
		return
	end

	local root = Instance.new("Folder")
	root.Name = "WorldMap"
	root:SetAttribute("GeneratedByWorldBuilder", true)
	root.Parent = Workspace
	worldRootFolder = root

	buildTheCitadel(root, ZONES[1])
	buildFrontierSector(root, ZONES[2])
	buildContestedZone(root, ZONES[3])

	-- Zone transition timber & cobblestone archways
	buildZoneGate(
		root,
		"CitadelToFrontierGate",
		-ZONE_DEPTH * 0.5,
		ZONES[1].AccentColor,
		ZONES[2].AccentColor,
		"THE CITADEL",
		"SAFE HUNTER TOWN • NO PVP",
		"FRONTIER SECTOR",
		"GRASSLAND & FOREST • WILD FOES"
	)

	buildZoneGate(
		root,
		"FrontierToContestedGate",
		-ZONE_DEPTH * 1.5,
		ZONES[2].AccentColor,
		ZONES[3].AccentColor,
		"FRONTIER SECTOR",
		"SAFE FROM PVP • WILDLANDS",
		"CONTESTED ZONE",
		"CANYON RUINS • OPEN PVP & GUARDIAN"
	)

	print("[WorldBuilderService] HxH Natural Adventure 3-Zone world, warm outdoor lighting, and MobPrefabs ready.")
end

function WorldBuilderService.Start(_self: any)
	-- Ensure every spawning Hunter character automatically receives the CONTRACTS.md §6 `BackAttach` back attachment
	Players.PlayerAdded:Connect(function(player: Player)
		player.CharacterAdded:Connect(function(character: Model)
			task.defer(function()
				ShardPrefabBuilder.EnsureBackAttach(character)
			end)
		end)
		if player.Character ~= nil then
			ShardPrefabBuilder.EnsureBackAttach(player.Character)
		end
	end)
	for _, player in Players:GetPlayers() do
		player.CharacterAdded:Connect(function(character: Model)
			task.defer(function()
				ShardPrefabBuilder.EnsureBackAttach(character)
			end)
		end)
		if player.Character ~= nil then
			ShardPrefabBuilder.EnsureBackAttach(player.Character)
		end
	end
end

return WorldBuilderService
