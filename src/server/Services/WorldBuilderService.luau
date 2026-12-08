--!strict
-- Procedural World Builder (Phase 3.1):
-- Sets up Ambient Dark MMORPG Lighting, builds the 3 MVP zones side-by-side when no manual map exists,
-- registers ZoneBounds + MobSpawnPoints markers, and prepares placeholder Mob prefabs in ServerStorage.
-- Non-destructive: never deletes existing Studio objects.

local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local MobPrefabBuilder = require(script.Parent.Parent.Prefabs.MobPrefabBuilder)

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
		AccentColor = Color3.fromRGB(214, 232, 255),
	},
	{
		Name = "Frontier Sector",
		FolderName = "FrontierSector",
		Tier = 2,
		IsSafeZone = false,
		PvPEnabled = false,
		DropMultiplier = 1.0,
		CenterZ = -ZONE_DEPTH,
		AccentColor = Color3.fromRGB(54, 186, 98),
	},
	{
		Name = "Contested Zone",
		FolderName = "ContestedZone",
		Tier = 3,
		IsSafeZone = false,
		PvPEnabled = true,
		DropMultiplier = 1.5,
		CenterZ = -ZONE_DEPTH * 2,
		AccentColor = Color3.fromRGB(224, 168, 42),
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
	part.Material = props.Material or Enum.Material.Concrete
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
	gui.LightInfluence = 0.15
	gui.Parent = parent

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(10, 12, 16)
	frame.BackgroundTransparency = 0.15
	frame.BorderSizePixel = 0
	frame.Parent = gui

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -16, 0.58, 0)
	title.Position = UDim2.new(0, 8, 0.06, 0)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.Text = titleText
	title.TextColor3 = accentColor
	title.TextScaled = true
	title.Parent = frame

	local subtitle = Instance.new("TextLabel")
	subtitle.Size = UDim2.new(1, -16, 0.3, 0)
	subtitle.Position = UDim2.new(0, 8, 0.65, 0)
	subtitle.BackgroundTransparency = 1
	subtitle.Font = Enum.Font.GothamMedium
	subtitle.Text = subtitleText
	subtitle.TextColor3 = Color3.fromRGB(190, 200, 212)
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

local function configureAmbientDarkLighting()
	pcall(function()
		(Lighting :: any).Technology = Enum.Technology.Future
	end)

	Lighting.ClockTime = 0.5
	Lighting.Brightness = 0.65
	Lighting.GlobalShadows = true
	Lighting.Ambient = Color3.fromRGB(14, 18, 26)
	Lighting.OutdoorAmbient = Color3.fromRGB(18, 24, 34)
	Lighting.ColorShift_Top = Color3.fromRGB(24, 34, 52)
	Lighting.ColorShift_Bottom = Color3.fromRGB(10, 12, 16)
	Lighting.EnvironmentDiffuseScale = 0.25
	Lighting.EnvironmentSpecularScale = 0.55
	Lighting.FogColor = Color3.fromRGB(10, 13, 18)
	Lighting.FogStart = 70
	Lighting.FogEnd = 340

	local atmosphere = ensureLightingEffect("Atmosphere", "AetherAtmosphere") :: Atmosphere
	atmosphere.Density = 0.44
	atmosphere.Offset = 0.15
	atmosphere.Color = Color3.fromRGB(14, 18, 26)
	atmosphere.Decay = Color3.fromRGB(8, 10, 14)
	atmosphere.Glare = 0.08
	atmosphere.Haze = 2.4

	local colorCorrection = ensureLightingEffect("ColorCorrectionEffect", "AetherColorCorrection") :: ColorCorrectionEffect
	colorCorrection.Enabled = true
	colorCorrection.Brightness = -0.04
	colorCorrection.Contrast = 0.16
	colorCorrection.Saturation = -0.18
	colorCorrection.TintColor = Color3.fromRGB(226, 236, 250)

	local bloom = ensureLightingEffect("BloomEffect", "AetherBloom") :: BloomEffect
	bloom.Enabled = true
	bloom.Intensity = 0.65
	bloom.Size = 22
	bloom.Threshold = 1.15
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

local function buildPerimeterWalls(
	parent: Instance,
	centerZ: number,
	wallColor: Color3,
	accentColor: Color3,
	openNorth: boolean,
	openSouth: boolean
)
	local halfW = ZONE_WIDTH * 0.5
	local halfD = ZONE_DEPTH * 0.5
	local wallHeight = 14
	local wallThickness = 4
	local wallY = FLOOR_TOP_Y + wallHeight * 0.5

	-- East & West solid perimeter walls
	for _, side in { -1, 1 } do
		createStaticPart({
			Name = if side == -1 then "WestWall" else "EastWall",
			Size = Vector3.new(wallThickness, wallHeight, ZONE_DEPTH),
			CFrame = CFrame.new(side * (halfW - wallThickness * 0.5), wallY, centerZ),
			Color = wallColor,
			Material = Enum.Material.Metal,
			Parent = parent,
		})
	end

	-- North & South walls (with gate opening when adjacent to another zone)
	local segmentWidth = (ZONE_WIDTH - GATE_HALF_WIDTH * 2) * 0.5
	local segmentOffsetX = GATE_HALF_WIDTH + segmentWidth * 0.5

	local function buildBorder(zPos: number, isOpen: boolean, prefix: string)
		if isOpen then
			for _, side in { -1, 1 } do
				createStaticPart({
					Name = `{prefix}Wall_{if side == -1 then "W" else "E"}`,
					Size = Vector3.new(segmentWidth, wallHeight, wallThickness),
					CFrame = CFrame.new(side * segmentOffsetX, wallY, zPos),
					Color = wallColor,
					Material = Enum.Material.Metal,
					Parent = parent,
				})
			end
		else
			createStaticPart({
				Name = `{prefix}Wall_Closed`,
				Size = Vector3.new(ZONE_WIDTH, wallHeight, wallThickness),
				CFrame = CFrame.new(0, wallY, zPos),
				Color = wallColor,
				Material = Enum.Material.Metal,
				Parent = parent,
			})
		end
	end

	buildBorder(centerZ - halfD, openNorth, "North")
	buildBorder(centerZ + halfD, openSouth, "South")

	-- Corner accent beacons
	for _, xSide in { -1, 1 } do
		for _, zSide in { -1, 1 } do
			local pillar = createStaticPart({
				Name = "CornerPillar",
				Size = Vector3.new(5, wallHeight + 4, 5),
				CFrame = CFrame.new(xSide * (halfW - 3), FLOOR_TOP_Y + (wallHeight + 4) * 0.5, centerZ + zSide * (halfD - 3)),
				Color = Color3.fromRGB(30, 34, 42),
				Material = Enum.Material.Metal,
				Parent = parent,
			})
			createStaticPart({
				Name = "CornerNeonCap",
				Size = Vector3.new(5.2, 0.7, 5.2),
				CFrame = pillar.CFrame * CFrame.new(0, (wallHeight + 4) * 0.5 - 1.2, 0),
				Color = accentColor,
				Material = Enum.Material.Neon,
				CanCollide = false,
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

	local pillarHeight = 20
	local archWidth = GATE_HALF_WIDTH * 2 + 6

	for _, side in { -1, 1 } do
		local pillar = createStaticPart({
			Name = if side == -1 then "GatePillarWest" else "GatePillarEast",
			Size = Vector3.new(4.5, pillarHeight, 6),
			CFrame = CFrame.new(side * (GATE_HALF_WIDTH + 2), FLOOR_TOP_Y + pillarHeight * 0.5, zPos),
			Color = Color3.fromRGB(28, 32, 38),
			Material = Enum.Material.Metal,
			Parent = gateModel,
		})

		local southStrip = createStaticPart({
			Name = "SouthAccentStrip",
			Size = Vector3.new(0.6, pillarHeight - 3, 0.6),
			CFrame = pillar.CFrame * CFrame.new(-side * 2.1, 0, 2.9),
			Color = southColor,
			Material = Enum.Material.Neon,
			CanCollide = false,
			Parent = gateModel,
		})
		addPointLight(southStrip, southColor, 1.4, 24, false)

		local northStrip = createStaticPart({
			Name = "NorthAccentStrip",
			Size = Vector3.new(0.6, pillarHeight - 3, 0.6),
			CFrame = pillar.CFrame * CFrame.new(-side * 2.1, 0, -2.9),
			Color = northColor,
			Material = Enum.Material.Neon,
			CanCollide = false,
			Parent = gateModel,
		})
		addPointLight(northStrip, northColor, 1.4, 24, false)
	end

	local lintel = createStaticPart({
		Name = "GateHeader",
		Size = Vector3.new(archWidth, 4.5, 6.4),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + pillarHeight + 1.5, zPos),
		Color = Color3.fromRGB(22, 26, 32),
		Material = Enum.Material.Metal,
		Parent = gateModel,
	})

	addGateSign(lintel, Enum.NormalId.Back, northTitle, northSubtitle, northColor)
	addGateSign(lintel, Enum.NormalId.Front, southTitle, southSubtitle, southColor)

	-- Ground threshold strip
	createStaticPart({
		Name = "GateThreshold",
		Size = Vector3.new(GATE_HALF_WIDTH * 2, 0.15, 2.2),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.08, zPos),
		Color = northColor,
		Material = Enum.Material.Neon,
		Transparency = 0.35,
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
	local size = if isMiniBoss then Vector3.new(9, 0.2, 9) else Vector3.new(4.5, 0.15, 4.5)
	local marker = createStaticPart({
		Name = if isMiniBoss then `MiniBossSpawn_{index}` else `MobSpawn_{index}`,
		Size = size,
		CFrame = CFrame.new(position.X, FLOOR_TOP_Y + size.Y * 0.5, position.Z),
		Color = accentColor,
		Material = Enum.Material.Neon,
		Transparency = if isMiniBoss then 0.4 else 0.65,
		CanCollide = false,
		CanQuery = false,
		Shape = Enum.PartType.Cylinder,
		Parent = parent,
	})

	-- Rotate cylinder so flat circular face lies parallel to ground
	marker.CFrame = CFrame.new(position.X, FLOOR_TOP_Y + 0.08, position.Z) * CFrame.Angles(0, 0, math.rad(90))
	marker.Size = if isMiniBoss then Vector3.new(0.16, 10, 10) else Vector3.new(0.12, 4.5, 4.5)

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

	-- Clean cold-metallic floor
	createStaticPart({
		Name = "CitadelFloor",
		Size = Vector3.new(ZONE_WIDTH, FLOOR_HEIGHT, ZONE_DEPTH),
		CFrame = CFrame.new(0, FLOOR_CENTER_Y, zoneDef.CenterZ),
		Color = Color3.fromRGB(142, 152, 166),
		Material = Enum.Material.Metal,
		Parent = folder,
	})

	-- Central enclave plaza (for future Install Pod & Repair NPC)
	createStaticPart({
		Name = "CentralPlazaDeck",
		Size = Vector3.new(54, 0.4, 54),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.2, zoneDef.CenterZ),
		Color = Color3.fromRGB(184, 194, 206),
		Material = Enum.Material.SmoothPlastic,
		Parent = folder,
	})

	-- Clean glowing trim framing the central plaza
	for _, side in { -1, 1 } do
		createStaticPart({
			Name = "PlazaTrimNS",
			Size = Vector3.new(54, 0.16, 0.5),
			CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.42, zoneDef.CenterZ + side * 27),
			Color = zoneDef.AccentColor,
			Material = Enum.Material.Neon,
			CanCollide = false,
			Parent = folder,
		})
		createStaticPart({
			Name = "PlazaTrimEW",
			Size = Vector3.new(0.5, 0.16, 54),
			CFrame = CFrame.new(side * 27, FLOOR_TOP_Y + 0.42, zoneDef.CenterZ),
			Color = zoneDef.AccentColor,
			Material = Enum.Material.Neon,
			CanCollide = false,
			Parent = folder,
		})
	end

	-- Reserved area markers for InstallPod & Repair NPC (non-colliding pads)
	local podMarker = createStaticPart({
		Name = "PodAreaMarker",
		Size = Vector3.new(12, 0.2, 12),
		CFrame = CFrame.new(-14, FLOOR_TOP_Y + 0.5, zoneDef.CenterZ - 4),
		Color = Color3.fromRGB(0, 212, 255),
		Material = Enum.Material.Neon,
		Transparency = 0.65,
		CanCollide = false,
		CanQuery = false,
		Parent = folder,
	})
	podMarker:SetAttribute("ReservedFor", "InstallPod")
	podMarker:SetAttribute("ZoneName", zoneDef.Name)

	local npcMarker = createStaticPart({
		Name = "NPCAreaMarker",
		Size = Vector3.new(10, 0.2, 10),
		CFrame = CFrame.new(14, FLOOR_TOP_Y + 0.5, zoneDef.CenterZ - 4),
		Color = zoneDef.AccentColor,
		Material = Enum.Material.Neon,
		Transparency = 0.65,
		CanCollide = false,
		CanQuery = false,
		Parent = folder,
	})
	npcMarker:SetAttribute("ReservedFor", "RepairNPC")
	npcMarker:SetAttribute("ZoneName", zoneDef.Name)

	-- Bright cold-white sanctuary light towers around the plaza
	local lightOffsets = {
		Vector3.new(-26, 0, -26),
		Vector3.new(26, 0, -26),
		Vector3.new(-26, 0, 26),
		Vector3.new(26, 0, 26),
	}
	for i, offset in lightOffsets do
		local post = createStaticPart({
			Name = `CitadelLightPylon_{i}`,
			Size = Vector3.new(2.2, 16, 2.2),
			CFrame = CFrame.new(offset.X, FLOOR_TOP_Y + 8, zoneDef.CenterZ + offset.Z),
			Color = Color3.fromRGB(196, 206, 218),
			Material = Enum.Material.Metal,
			Parent = folder,
		})
		local lamp = createStaticPart({
			Name = `CitadelLamp_{i}`,
			Size = Vector3.new(2.5, 2.6, 2.5),
			CFrame = post.CFrame * CFrame.new(0, 8.6, 0),
			Color = zoneDef.AccentColor,
			Material = Enum.Material.Neon,
			CanCollide = false,
			Parent = folder,
		})
		addPointLight(lamp, zoneDef.AccentColor, 2.4, 60, true)
	end

	-- Walkway leading North to Frontier Sector
	createStaticPart({
		Name = "NorthWalkway",
		Size = Vector3.new(22, 0.2, 52),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.1, zoneDef.CenterZ - 53),
		Color = Color3.fromRGB(168, 178, 190),
		Material = Enum.Material.SmoothPlastic,
		Parent = folder,
	})

	-- SpawnLocation inside The Citadel facing North (-Z)
	local spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "CitadelSpawnLocation"
	spawnLocation.Size = Vector3.new(10, 0.6, 10)
	spawnLocation.CFrame = CFrame.lookAt(
		Vector3.new(0, FLOOR_TOP_Y + 0.3, zoneDef.CenterZ + 44),
		Vector3.new(0, FLOOR_TOP_Y + 0.3, zoneDef.CenterZ)
	)
	spawnLocation.Anchored = true
	spawnLocation.Neutral = true
	spawnLocation.Enabled = true
	spawnLocation.Duration = 0
	spawnLocation.Color = Color3.fromRGB(196, 208, 222)
	spawnLocation.Material = Enum.Material.Metal
	spawnLocation.TopSurface = Enum.SurfaceType.Smooth
	spawnLocation.Parent = folder

	addPointLight(spawnLocation, zoneDef.AccentColor, 1.5, 28, false)

	buildPerimeterWalls(folder, zoneDef.CenterZ, Color3.fromRGB(110, 120, 134), zoneDef.AccentColor, true, false)
end

local function buildFrontierSector(worldFolder: Folder, zoneDef: ZoneDefinition)
	local folder = Instance.new("Folder")
	folder.Name = zoneDef.FolderName
	folder.Parent = worldFolder

	createZoneBounds(zoneDef, folder)

	-- Dark ruined floor
	createStaticPart({
		Name = "FrontierFloor",
		Size = Vector3.new(ZONE_WIDTH, FLOOR_HEIGHT, ZONE_DEPTH),
		CFrame = CFrame.new(0, FLOOR_CENTER_Y, zoneDef.CenterZ),
		Color = Color3.fromRGB(24, 28, 32),
		Material = Enum.Material.Slate,
		Parent = folder,
	})

	-- Central cracked road spine running North-South
	createStaticPart({
		Name = "FrontierRoad",
		Size = Vector3.new(20, 0.18, ZONE_DEPTH - 6),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.09, zoneDef.CenterZ),
		Color = Color3.fromRGB(34, 38, 44),
		Material = Enum.Material.Asphalt,
		Parent = folder,
	})

	-- Dark sci-fi ruins & cover structures
	local ruinBlocks = {
		{ Pos = Vector3.new(-36, 5, zoneDef.CenterZ + 32), Size = Vector3.new(18, 10, 3), RotY = 12 },
		{ Pos = Vector3.new(-44, 3.5, zoneDef.CenterZ + 18), Size = Vector3.new(3, 7, 22), RotY = 12 },
		{ Pos = Vector3.new(38, 4.5, zoneDef.CenterZ + 28), Size = Vector3.new(20, 9, 3.5), RotY = -18 },
		{ Pos = Vector3.new(44, 6, zoneDef.CenterZ - 14), Size = Vector3.new(14, 12, 14), RotY = 8 },
		{ Pos = Vector3.new(-42, 4, zoneDef.CenterZ - 26), Size = Vector3.new(22, 8, 4), RotY = -10 },
		{ Pos = Vector3.new(-22, 2.5, zoneDef.CenterZ - 4), Size = Vector3.new(10, 5, 3), RotY = 24 },
		{ Pos = Vector3.new(24, 2.5, zoneDef.CenterZ - 36), Size = Vector3.new(12, 5, 3), RotY = -22 },
	}
	for i, ruin in ruinBlocks do
		createStaticPart({
			Name = `FrontierRuin_{i}`,
			Size = ruin.Size,
			CFrame = CFrame.new(ruin.Pos.X, FLOOR_TOP_Y + ruin.Pos.Y, ruin.Pos.Z) * CFrame.Angles(0, math.rad(ruin.RotY), 0),
			Color = Color3.fromRGB(36, 40, 46),
			Material = Enum.Material.Concrete,
			Parent = folder,
		})
	end

	-- Dim green neon street/beacon lamps
	local lampPositions = {
		Vector3.new(-15, 0, zoneDef.CenterZ + 48),
		Vector3.new(15, 0, zoneDef.CenterZ + 16),
		Vector3.new(-15, 0, zoneDef.CenterZ - 16),
		Vector3.new(15, 0, zoneDef.CenterZ - 48),
		Vector3.new(-52, 0, zoneDef.CenterZ - 4),
		Vector3.new(52, 0, zoneDef.CenterZ + 6),
	}
	for i, pos in lampPositions do
		local pole = createStaticPart({
			Name = `FrontierBeaconPole_{i}`,
			Size = Vector3.new(1.2, 12, 1.2),
			CFrame = CFrame.new(pos.X, FLOOR_TOP_Y + 6, pos.Z),
			Color = Color3.fromRGB(26, 30, 36),
			Material = Enum.Material.Metal,
			Parent = folder,
		})
		local bulb = createStaticPart({
			Name = `FrontierBeaconLight_{i}`,
			Size = Vector3.new(1.5, 2.2, 1.5),
			CFrame = pole.CFrame * CFrame.new(0, 6.2, 0),
			Color = zoneDef.AccentColor,
			Material = Enum.Material.Neon,
			CanCollide = false,
			Parent = folder,
		})
		addPointLight(bulb, zoneDef.AccentColor, 1.5, 34, false)
	end

	-- MobSpawnPoints for Frontier Sector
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

	buildPerimeterWalls(folder, zoneDef.CenterZ, Color3.fromRGB(30, 34, 38), zoneDef.AccentColor, true, true)
end

local function buildContestedZone(worldFolder: Folder, zoneDef: ZoneDefinition)
	local folder = Instance.new("Folder")
	folder.Name = zoneDef.FolderName
	folder.Parent = worldFolder

	createZoneBounds(zoneDef, folder)

	-- Charred crater basin floor
	createStaticPart({
		Name = "ContestedFloor",
		Size = Vector3.new(ZONE_WIDTH, FLOOR_HEIGHT, ZONE_DEPTH),
		CFrame = CFrame.new(0, FLOOR_CENTER_Y, zoneDef.CenterZ),
		Color = Color3.fromRGB(20, 19, 22),
		Material = Enum.Material.Basalt,
		Parent = folder,
	})

	-- Central Mini-Boss Crater Arena ring
	local arenaRadius = 32
	local segments = 12
	for i = 1, segments do
		local angle = (i / segments) * math.pi * 2
		local nextAngle = ((i + 1) / segments) * math.pi * 2
		local midAngle = (angle + nextAngle) * 0.5

		-- Leave North/South entry gaps into the arena
		local deg = math.deg(midAngle)
		local isEntryGap = (deg >= 70 and deg <= 110) or (deg >= 250 and deg <= 290)
		if not isEntryGap then
			local px = math.cos(midAngle) * arenaRadius
			local pz = zoneDef.CenterZ + math.sin(midAngle) * arenaRadius
			createStaticPart({
				Name = `CraterRimWall_{i}`,
				Size = Vector3.new(15, 4.5, 4),
				CFrame = CFrame.lookAt(Vector3.new(px, FLOOR_TOP_Y + 2.25, pz), Vector3.new(0, FLOOR_TOP_Y + 2.25, zoneDef.CenterZ)),
				Color = Color3.fromRGB(32, 30, 34),
				Material = Enum.Material.Basalt,
				Parent = folder,
			})
		end
	end

	-- Arena center floor grate + 4 amber obelisks
	createStaticPart({
		Name = "BossArenaCenterPad",
		Size = Vector3.new(26, 0.25, 26),
		CFrame = CFrame.new(0, FLOOR_TOP_Y + 0.12, zoneDef.CenterZ),
		Color = Color3.fromRGB(28, 28, 32),
		Material = Enum.Material.DiamondPlate,
		Parent = folder,
	})

	local obeliskOffsets = {
		Vector3.new(-22, 0, -22),
		Vector3.new(22, 0, -22),
		Vector3.new(-22, 0, 22),
		Vector3.new(22, 0, 22),
	}
	for i, offset in obeliskOffsets do
		local obelisk = createStaticPart({
			Name = `ArenaObelisk_{i}`,
			Size = Vector3.new(3.2, 15, 3.2),
			CFrame = CFrame.new(offset.X, FLOOR_TOP_Y + 7.5, zoneDef.CenterZ + offset.Z),
			Color = Color3.fromRGB(26, 26, 30),
			Material = Enum.Material.Metal,
			Parent = folder,
		})
		local core = createStaticPart({
			Name = `ArenaObeliskNeon_{i}`,
			Size = Vector3.new(3.4, 2.4, 3.4),
			CFrame = obelisk.CFrame * CFrame.new(0, 5.2, 0),
			Color = zoneDef.AccentColor,
			Material = Enum.Material.Neon,
			CanCollide = false,
			Parent = folder,
		})
		addPointLight(core, zoneDef.AccentColor, 2.0, 42, true)
	end

	-- Outer crater wreckage & jagged monoliths
	local outerRocks = {
		{ Pos = Vector3.new(-54, 5, zoneDef.CenterZ + 46), Size = Vector3.new(16, 10, 10), RotY = 20 },
		{ Pos = Vector3.new(54, 6, zoneDef.CenterZ + 42), Size = Vector3.new(14, 12, 12), RotY = -28 },
		{ Pos = Vector3.new(-56, 7, zoneDef.CenterZ - 42), Size = Vector3.new(18, 14, 10), RotY = -15 },
		{ Pos = Vector3.new(56, 5.5, zoneDef.CenterZ - 46), Size = Vector3.new(15, 11, 12), RotY = 32 },
	}
	for i, rock in outerRocks do
		createStaticPart({
			Name = `CraterMonolith_{i}`,
			Size = rock.Size,
			CFrame = CFrame.new(rock.Pos.X, FLOOR_TOP_Y + rock.Pos.Y, rock.Pos.Z) * CFrame.Angles(0, math.rad(rock.RotY), 0),
			Color = Color3.fromRGB(30, 28, 32),
			Material = Enum.Material.Basalt,
			Parent = folder,
		})
	end

	-- MobSpawnPoints for Contested Zone (4 outer + 1 central Mini-Boss)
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

	buildPerimeterWalls(folder, zoneDef.CenterZ, Color3.fromRGB(28, 26, 30), zoneDef.AccentColor, false, true)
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
	configureAmbientDarkLighting()
	MobPrefabBuilder.EnsureServerStoragePrefabs()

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

	-- Zone transition gates
	buildZoneGate(
		root,
		"CitadelToFrontierGate",
		-ZONE_DEPTH * 0.5,
		ZONES[1].AccentColor,
		ZONES[2].AccentColor,
		"THE CITADEL",
		"SAFE ZONE // NO PVP",
		"FRONTIER SECTOR",
		"TIER II // EARLY GRIND"
	)

	buildZoneGate(
		root,
		"FrontierToContestedGate",
		-ZONE_DEPTH * 1.5,
		ZONES[2].AccentColor,
		ZONES[3].AccentColor,
		"FRONTIER SECTOR",
		"TIER II // 0% DROP",
		"CONTESTED ZONE",
		"TIER III // PVP & MINI-BOSS"
	)

	print("[WorldBuilderService] Procedural 3-Zone MVP world, Ambient Dark lighting, and MobPrefabs ready.")
end

function WorldBuilderService.Start(_self: any)
	-- Pure world/lighting/prefab setup; AI, mob spawning, and drops are handled in Phase 3.2.
end

return WorldBuilderService
