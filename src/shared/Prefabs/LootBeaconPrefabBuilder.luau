--!strict
-- Procedural 3D Prefab Builder for Phase 4.1 (HxH / Greed Island Natural Adventure Theme):
-- Pure visual/geometry constructor for:
--   1. Model `LootCrate` (CONTRACTS.md §5): classic wooden adventurer chest reinforced with wrought-iron bands & brass clasp,
--      containing required Part `Body`, Part `PromptPart` (with `ProximityPrompt`), and Attribute `CrateId`.
--   2. Extract Beacon templates (CONTRACTS.md §4):
--      - Part `BeaconStone`: carved Greed Island spell-card travel gem/relic ("Return / Magnetic Force") for hand/waist attachment.
--      - Part `BeaconPillar`: natural warm skyward light/wind aura column template.
--      - Part `BeaconRing`: natural carved magic circle / wind-light ground ring template.
-- Contains ZERO server gameplay, inventory, combat, or extraction logic.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

export type LootCrateBuildOptions = {
	CrateId: string?,
	CFrame: CFrame?,
	ActionText: string?,
	ObjectText: string?,
	MaxActivationDistance: number?,
}

export type ExtractBeaconBundle = {
	BeaconStone: Part,
	BeaconPillar: Part,
	BeaconRing: Part,
}

local AGED_OAK = Color3.fromRGB(124, 82, 46)
local DARK_TIMBER = Color3.fromRGB(92, 58, 32)
local WROUGHT_IRON = Color3.fromRGB(72, 76, 84)
local ANTIQUE_BRASS = Color3.fromRGB(214, 174, 84)
local LEATHER_STRAP = Color3.fromRGB(84, 52, 34)

local RELIC_STONE_TRIM = Color3.fromRGB(218, 206, 182)
local RELIC_GOLD_FRAME = Color3.fromRGB(226, 186, 88)
local SPELL_GEM_AZURE = Color3.fromRGB(98, 214, 238)
local SPELL_AURA_WARM = Color3.fromRGB(246, 232, 178)

local LootBeaconPrefabBuilder = {}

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
	part.CanCollide = if props.CanCollide ~= nil then props.CanCollide else false
	part.CanQuery = if props.CanQuery ~= nil then props.CanQuery else false
	part.CanTouch = if props.CanTouch ~= nil then props.CanTouch else false
	if props.CastShadow ~= nil then
		part.CastShadow = props.CastShadow
	end
	part.Massless = if props.Massless ~= nil then props.Massless else true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if props.Parent ~= nil then
		part.Parent = props.Parent
	end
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

-- CONTRACTS.md §5:
-- Model `LootCrate`: Part `Body`, `PromptPart`. Attribute `CrateId`.
function LootBeaconPrefabBuilder.BuildLootCrate(options: LootCrateBuildOptions?): Model
	local opts: LootCrateBuildOptions = options or {}
	local crateId = if type(opts.CrateId) == "string" then opts.CrateId else ""
	local baseCF = opts.CFrame or CFrame.new(0, 1.3, 0)

	local model = Instance.new("Model")
	model.Name = "LootCrate"
	model:SetAttribute("CrateId", crateId)

	-- Required contract Part: `Body` (aged oak adventurer chest hull)
	local bodySize = Vector3.new(3.8, 2.2, 2.6)
	local body = createPart({
		Name = "Body",
		Size = bodySize,
		CFrame = baseCF,
		Color = AGED_OAK,
		Material = Enum.Material.WoodPlanks,
		Anchored = true,
		CanCollide = true,
		CanQuery = true,
		CanTouch = false,
		Massless = false,
		Parent = model,
	})
	model.PrimaryPart = body

	-- Lower dark timber base plinth
	local baseTrim = createPart({
		Name = "TimberPlinth",
		Size = Vector3.new(4.0, 0.32, 2.8),
		CFrame = baseCF * CFrame.new(0, -0.98, 0),
		Color = DARK_TIMBER,
		Material = Enum.Material.Wood,
		Anchored = false,
		Parent = model,
	})
	weldParts(body, baseTrim)

	-- Curved classic adventurer chest lid (arched wooden top + flat side endcaps)
	local lidLower = createPart({
		Name = "ChestLidRim",
		Size = Vector3.new(3.92, 0.36, 2.72),
		CFrame = baseCF * CFrame.new(0, 1.24, 0),
		Color = DARK_TIMBER,
		Material = Enum.Material.Wood,
		Anchored = false,
		Parent = model,
	})
	weldParts(body, lidLower)

	local lidArch = createPart({
		Name = "ChestLidArch",
		Size = Vector3.new(3.84, 2.56, 1.35),
		CFrame = baseCF * CFrame.new(0, 1.38, 0) * CFrame.Angles(0, math.rad(90), math.rad(90)),
		Color = AGED_OAK,
		Material = Enum.Material.WoodPlanks,
		Shape = Enum.PartType.Cylinder,
		Anchored = false,
		Parent = model,
	})
	weldParts(body, lidArch)

	-- Wrought-iron straps & corner brackets wrapping the chest
	for _, xOffset in { -1.35, 1.35 } do
		local ironBand = createPart({
			Name = if xOffset < 0 then "IronStrapWest" else "IronStrapEast",
			Size = Vector3.new(0.28, 2.48, 2.78),
			CFrame = baseCF * CFrame.new(xOffset, 0.14, 0),
			Color = WROUGHT_IRON,
			Material = Enum.Material.Slate,
			Anchored = false,
			Parent = model,
		})
		weldParts(body, ironBand)

		local leatherBelt = createPart({
			Name = if xOffset < 0 then "LeatherBeltWest" else "LeatherBeltEast",
			Size = Vector3.new(0.18, 2.54, 2.82),
			CFrame = baseCF * CFrame.new(xOffset * 0.62, 0.16, 0),
			Color = LEATHER_STRAP,
			Material = Enum.Material.Leather,
			Anchored = false,
			Parent = model,
		})
		weldParts(body, leatherBelt)
	end

	-- Side wrought-iron carrying handles
	for _, side in { -1, 1 } do
		local handleMount = createPart({
			Name = if side == -1 then "LeftHandlePlate" else "RightHandlePlate",
			Size = Vector3.new(0.16, 0.55, 0.9),
			CFrame = baseCF * CFrame.new(side * 1.95, 0.1, 0),
			Color = WROUGHT_IRON,
			Material = Enum.Material.Slate,
			Anchored = false,
			Parent = model,
		})
		weldParts(body, handleMount)

		local handleBar = createPart({
			Name = if side == -1 then "LeftCarryHandle" else "RightCarryHandle",
			Size = Vector3.new(0.18, 0.18, 0.72),
			CFrame = baseCF * CFrame.new(side * 2.08, -0.05, 0),
			Color = ANTIQUE_BRASS,
			Material = Enum.Material.Metal,
			Anchored = false,
			Parent = model,
		})
		weldParts(body, handleBar)
	end

	-- Front antique brass lock plate &Hunter crest clasp (facing -Z)
	local lockPlate = createPart({
		Name = "BrassLockPlate",
		Size = Vector3.new(0.75, 0.92, 0.18),
		CFrame = baseCF * CFrame.new(0, 0.88, -1.36),
		Color = ANTIQUE_BRASS,
		Material = Enum.Material.Metal,
		Anchored = false,
		Parent = model,
	})
	weldParts(body, lockPlate)

	local lockLoop = createPart({
		Name = "BrassPadlock",
		Size = Vector3.new(0.36, 0.44, 0.22),
		CFrame = lockPlate.CFrame * CFrame.new(0, -0.22, -0.1),
		Color = RELIC_GOLD_FRAME,
		Material = Enum.Material.Foil,
		Anchored = false,
		Parent = model,
	})
	weldParts(lockPlate, lockLoop)

	-- Soft warm lantern-gold ambient glint so dropped crates are readable on canyon/grass ground without neon sci-fi glow
	local warmGlint = Instance.new("PointLight")
	warmGlint.Name = "RelicGlintLight"
	warmGlint.Color = Color3.fromRGB(255, 214, 136)
	warmGlint.Brightness = 1.15
	warmGlint.Range = 12
	warmGlint.Shadows = false
	warmGlint.Parent = lockPlate

	-- Required contract Part: `PromptPart` (holds ProximityPrompt for claiming Haul items)
	local promptPart = createPart({
		Name = "PromptPart",
		Size = Vector3.new(1.2, 1.2, 1.2),
		CFrame = baseCF * CFrame.new(0, 0.65, 0),
		Color = ANTIQUE_BRASS,
		Material = Enum.Material.SmoothPlastic,
		Transparency = 1,
		Anchored = false,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Parent = model,
	})
	weldParts(body, promptPart)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ClaimPrompt"
	prompt.ActionText = opts.ActionText or "Inspect Haul"
	prompt.ObjectText = opts.ObjectText or "Loot Crate"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = opts.MaxActivationDistance or 10
	prompt.RequiresLineOfSight = false
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.Parent = promptPart

	return model
end

-- CONTRACTS.md §4:
-- Part `BeaconStone` (batu di tangan/pinggang): Greed Island travel spell gem/relic ("Return / Magnetic Force")
function LootBeaconPrefabBuilder.BuildBeaconStone(cframe: CFrame?): Part
	local originCF = cframe or CFrame.new(0, 2, 0)

	-- Root Part named `BeaconStone` per CONTRACTS.md §4
	local stone = createPart({
		Name = "BeaconStone",
		Size = Vector3.new(0.85, 1.25, 0.55),
		CFrame = originCF,
		Color = SPELL_GEM_AZURE,
		Material = Enum.Material.Glass,
		Transparency = 0.08,
		Anchored = false,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Massless = true,
	})

	--Attachment points so character hand or waist rigs can weld/align cleanly
	local gripAttach = Instance.new("Attachment")
	gripAttach.Name = "GripAttachment"
	gripAttach.Position = Vector3.new(0, -0.2, 0)
	gripAttach.Parent = stone

	local waistAttach = Instance.new("Attachment")
	waistAttach.Name = "WaistAttachment"
	waistAttach.Position = Vector3.new(0, 0.35, 0.28)
	waistAttach.Parent = stone

	-- Inner luminous crystal core (warm celestial cyan-gold travel gem)
	local innerFacet = createPart({
		Name = "CrystalCore",
		Size = Vector3.new(0.52, 0.86, 0.34),
		CFrame = originCF * CFrame.Angles(0, 0, math.rad(12)),
		Color = SPELL_AURA_WARM,
		Material = Enum.Material.Foil,
		Transparency = 0.12,
		Anchored = false,
		CastShadow = false,
		Parent = stone,
	})
	weldParts(stone, innerFacet)

	-- Carved ancient limestone & gold card-relic setting framing the gem
	local upperCap = createPart({
		Name = "RelicCrownSetting",
		Size = Vector3.new(0.94, 0.24, 0.64),
		CFrame = originCF * CFrame.new(0, 0.54, 0),
		Color = RELIC_STONE_TRIM,
		Material = Enum.Material.Limestone,
		Anchored = false,
		Parent = stone,
	})
	weldParts(stone, upperCap)

	local lowerCap = createPart({
		Name = "RelicBaseSetting",
		Size = Vector3.new(0.94, 0.26, 0.64),
		CFrame = originCF * CFrame.new(0, -0.54, 0),
		Color = RELIC_STONE_TRIM,
		Material = Enum.Material.Limestone,
		Anchored = false,
		Parent = stone,
	})
	weldParts(stone, lowerCap)

	local goldBand = createPart({
		Name = "SpellRingBand",
		Size = Vector3.new(0.98, 0.18, 0.66),
		CFrame = originCF,
		Color = RELIC_GOLD_FRAME,
		Material = Enum.Material.Foil,
		Anchored = false,
		Parent = stone,
	})
	weldParts(stone, goldBand)

	local stoneLight = Instance.new("PointLight")
	stoneLight.Name = "RelicAuraLight"
	stoneLight.Color = Color3.fromRGB(162, 232, 248)
	stoneLight.Brightness = 1.4
	stoneLight.Range = 10
	stoneLight.Shadows = false
	stoneLight.Parent = stone

	local motes = Instance.new("ParticleEmitter")
	motes.Name = "TravelSpellMotes"
	motes.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, SPELL_AURA_WARM),
		ColorSequenceKeypoint.new(1, SPELL_GEM_AZURE),
	})
	motes.LightEmission = 0.65
	motes.LightInfluence = 0.25
	motes.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(0.5, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	motes.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.12),
		NumberSequenceKeypoint.new(1, 0),
	})
	motes.Rate = 8
	motes.Lifetime = NumberRange.new(0.8, 1.4)
	motes.Speed = NumberRange.new(0.8, 1.8)
	motes.SpreadAngle = Vector2.new(180, 180)
	motes.Acceleration = Vector3.new(0, 1.6, 0)
	motes.Parent = stone

	return stone
end

-- CONTRACTS.md §4:
-- Efek `BeaconPillar`: natural Greed Island "Return" spell skyward aura stream (soft sunlit wind-light column)
function LootBeaconPrefabBuilder.BuildBeaconPillar(groundPosition: Vector3?, heightStuds: number?, radiusStuds: number?): Part
	local height = if type(heightStuds) == "number" and heightStuds > 0 then heightStuds else 34
	local diameter = (if type(radiusStuds) == "number" and radiusStuds > 0 then radiusStuds else 3.2) * 2
	local groundPos = groundPosition or Vector3.new(0, 1, 0)

	-- Roblox Cylinder axis is along local X; rotate 90 deg on Z so cylinder stands vertically
	local pillarCF = CFrame.new(groundPos.X, groundPos.Y + height * 0.5, groundPos.Z) * CFrame.Angles(0, 0, math.rad(90))

	local pillar = createPart({
		Name = "BeaconPillar",
		Size = Vector3.new(height, diameter, diameter),
		CFrame = pillarCF,
		Color = SPELL_AURA_WARM,
		Material = Enum.Material.ForceField,
		Transparency = 0.42,
		Shape = Enum.PartType.Cylinder,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	})

	-- Soft inner sky-breeze core stream welded inside `BeaconPillar`
	local innerStream = createPart({
		Name = "InnerAuraStream",
		Size = Vector3.new(height, diameter * 0.52, diameter * 0.52),
		CFrame = pillarCF,
		Color = SPELL_GEM_AZURE,
		Material = Enum.Material.Glass,
		Transparency = 0.58,
		Shape = Enum.PartType.Cylinder,
		Anchored = false,
		CastShadow = false,
		Parent = pillar,
	})
	weldParts(pillar, innerStream)

	local baseAttachment = Instance.new("Attachment")
	baseAttachment.Name = "GroundEmitter"
	baseAttachment.Position = Vector3.new(-height * 0.48, 0, 0)
	baseAttachment.Parent = pillar

	local risingWind = Instance.new("ParticleEmitter")
	risingWind.Name = "AscendingAuraLeaves"
	risingWind.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, SPELL_AURA_WARM),
		ColorSequenceKeypoint.new(0.6, SPELL_GEM_AZURE),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 255, 255)),
	})
	risingWind.LightEmission = 0.7
	risingWind.LightInfluence = 0.2
	risingWind.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5),
		NumberSequenceKeypoint.new(0.25, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	risingWind.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.28),
		NumberSequenceKeypoint.new(0.6, 0.2),
		NumberSequenceKeypoint.new(1, 0),
	})
	risingWind.EmissionDirection = Enum.NormalId.Right -- Local +X points straight up (+Y world) after +90deg Z rotation
	risingWind.Rate = 22
	risingWind.Lifetime = NumberRange.new(1.4, 2.2)
	risingWind.Speed = NumberRange.new(10, 16)
	risingWind.SpreadAngle = Vector2.new(10, 10)
	risingWind.Parent = baseAttachment

	local beaconLight = Instance.new("PointLight")
	beaconLight.Name = "PillarWarmLight"
	beaconLight.Color = Color3.fromRGB(244, 232, 186)
	beaconLight.Brightness = 2.0
	beaconLight.Range = 24
	beaconLight.Shadows = false
	beaconLight.Parent = baseAttachment

	return pillar
end

-- CONTRACTS.md §4:
-- Efek `BeaconRing`: natural Greed Island spell-card ground circle ("Return" seal ring)
function LootBeaconPrefabBuilder.BuildBeaconRing(groundPosition: Vector3?, radiusStuds: number?): Part
	local diameter = (if type(radiusStuds) == "number" and radiusStuds > 0 then radiusStuds else 4.6) * 2
	local groundPos = groundPosition or Vector3.new(0, 1, 0)
	local ringCF = CFrame.new(groundPos.X, groundPos.Y + 0.08, groundPos.Z) * CFrame.Angles(0, 0, math.rad(90))

	local ring = createPart({
		Name = "BeaconRing",
		Size = Vector3.new(0.14, diameter, diameter),
		CFrame = ringCF,
		Color = RELIC_GOLD_FRAME,
		Material = Enum.Material.ForceField,
		Transparency = 0.28,
		Shape = Enum.PartType.Cylinder,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	})

	-- Inner azure-gold inscribed seal disc
	local innerSeal = createPart({
		Name = "SpellSealInner",
		Size = Vector3.new(0.1, diameter * 0.76, diameter * 0.76),
		CFrame = ringCF * CFrame.new(0.02, 0, 0),
		Color = SPELL_GEM_AZURE,
		Material = Enum.Material.Glass,
		Transparency = 0.62,
		Shape = Enum.PartType.Cylinder,
		Anchored = false,
		CastShadow = false,
		Parent = ring,
	})
	weldParts(ring, innerSeal)

	-- 4 Cardinal compass / card-binder corner markers around the spell circle
	local markerRadius = diameter * 0.46
	for i = 0, 3 do
		local angle = i * (math.pi * 0.5)
		local offsetZ = math.cos(angle) * markerRadius
		local offsetY = math.sin(angle) * markerRadius
		local glyph = createPart({
			Name = `CompassGlyph_{i + 1}`,
			Size = Vector3.new(0.18, 0.55, 0.55),
			CFrame = ringCF * CFrame.new(0.03, offsetY, offsetZ) * CFrame.Angles(math.rad(45), 0, 0),
			Color = SPELL_AURA_WARM,
			Material = Enum.Material.Foil,
			Transparency = 0.15,
			Anchored = false,
			CastShadow = false,
			Parent = ring,
		})
		weldParts(ring, glyph)
	end

	return ring
end

function LootBeaconPrefabBuilder.BuildExtractBeaconTemplates(origin: Vector3?): ExtractBeaconBundle
	local pos = origin or Vector3.new(0, 1, 0)
	return {
		BeaconStone = LootBeaconPrefabBuilder.BuildBeaconStone(CFrame.new(pos + Vector3.new(0, 2.5, 0))),
		BeaconPillar = LootBeaconPrefabBuilder.BuildBeaconPillar(pos),
		BeaconRing = LootBeaconPrefabBuilder.BuildBeaconRing(pos),
	}
end

-- Ensures ready-to-clone template instances exist under ReplicatedStorage.Prefabs (accessible by both Server & Client VFX)
function LootBeaconPrefabBuilder.EnsureReplicatedTemplates(): Folder
	local existing = ReplicatedStorage:FindFirstChild("Prefabs")
	local folder: Folder
	if existing ~= nil and existing:IsA("Folder") then
		folder = existing
	else
		folder = Instance.new("Folder")
		folder.Name = "Prefabs"
		folder.Parent = ReplicatedStorage
	end

	if folder:FindFirstChild("LootCrate") == nil then
		local crate = LootBeaconPrefabBuilder.BuildLootCrate({ CrateId = "" })
		crate.Parent = folder
	end

	if folder:FindFirstChild("BeaconStone") == nil then
		local stone = LootBeaconPrefabBuilder.BuildBeaconStone()
		stone.Anchored = true
		stone.Parent = folder
	end

	if folder:FindFirstChild("BeaconPillar") == nil then
		local pillar = LootBeaconPrefabBuilder.BuildBeaconPillar()
		pillar.Parent = folder
	end

	if folder:FindFirstChild("BeaconRing") == nil then
		local ring = LootBeaconPrefabBuilder.BuildBeaconRing()
		ring.Parent = folder
	end

	return folder
end

return LootBeaconPrefabBuilder
