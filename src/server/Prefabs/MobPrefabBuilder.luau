--!strict
-- Procedural HxH / Greed Island mob prefab constructor (Phase 3 — Theme Pivot 2/2).
-- Replaces dark sci-fi drones/robots with natural world creatures & foes:
--   1. DroneStalker      -> Forest Beast (quadruped horned wild wolf/boar beast)
--   2. SentinelBrute     -> Canyon Bandit (rogue outlaw/bandit with cloak, bandana, leather armor & heavy wooden club)
--   3. ContestedMiniBoss -> Ruin Guardian (giant muscular ancient ruin ape/golem guardian with mossy stone plates & Nen crest)
-- Preserves 100% compatibility with MobService 3.2 (Model keys, Humanoid, HumanoidRootPart, Head, CorePart, OverheadStatusBar).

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
		DisplayName = "Forest Beast",
		Role = "Normal",
		DefaultZone = "Frontier Sector",
		MaxHealth = 90,
		WalkSpeed = 16,
		HipHeight = 2.0,
		AccentColor = Color3.fromRGB(107, 207, 99),
		AccentHex = "#6BCF63",
	},
	SentinelBrute = {
		Id = "SentinelBrute",
		DisplayName = "Canyon Bandit",
		Role = "Normal",
		DefaultZone = "Frontier Sector",
		MaxHealth = 175,
		WalkSpeed = 11,
		HipHeight = 2.6,
		AccentColor = Color3.fromRGB(217, 155, 56),
		AccentHex = "#D99B38",
	},
	ContestedMiniBoss = {
		Id = "ContestedMiniBoss",
		DisplayName = "Ruin Guardian",
		Role = "MiniBoss",
		DefaultZone = "Contested Zone",
		MaxHealth = 650,
		WalkSpeed = 12,
		HipHeight = 4.2,
		AccentColor = Color3.fromRGB(229, 193, 88),
		AccentHex = "#E5C158",
	},
}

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
	part.Material = props.Material or Enum.Material.SmoothPlastic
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

local function createWedge(props: {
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
	wedge.Material = props.Material or Enum.Material.SmoothPlastic
	wedge.CanCollide = false
	wedge.Massless = true
	wedge.Anchored = false
	wedge.TopSurface = Enum.SurfaceType.Smooth
	wedge.BottomSurface = Enum.SurfaceType.Smooth
	wedge.Parent = props.Parent
	return wedge
end

local function weldParts(part0: BasePart, part1: BasePart): WeldConstraint
	local weld = Instance.new("WeldConstraint")
	weld.Name = `Weld_{part1.Name}`
	weld.Part0 = part0
	weld.Part1 = part1
	weld.Parent = part1
	return weld
end

local function createOverheadBar(head: BasePart, spec: MobArchetypeSpec, studsOffsetY: number): BillboardGui
	local isBoss = spec.Role == "MiniBoss"

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "OverheadStatusBar"
	billboard.Adornee = head
	billboard.AlwaysOnTop = false
	billboard.MaxDistance = if isBoss then 120 else 70
	billboard.Size = if isBoss then UDim2.fromOffset(176, 38) else UDim2.fromOffset(126, 30)
	billboard.StudsOffset = Vector3.new(0, studsOffsetY, 0)
	billboard.Parent = head

	local container = Instance.new("Frame")
	container.Name = "Container"
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundColor3 = Color3.fromHex("#23262E")
	container.BackgroundTransparency = 0.16
	container.BorderSizePixel = 0
	container.Parent = billboard

	local stroke = Instance.new("UIStroke")
	stroke.Color = if isBoss then Color3.fromHex("#E5C158") else Color3.fromHex("#6E768A")
	stroke.Thickness = if isBoss then 1.8 else 1.2
	stroke.Transparency = 0.2
	stroke.Parent = container

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = container

	local title = Instance.new("TextLabel")
	title.Name = "NameLabel"
	title.Size = UDim2.new(1, -8, 0, if isBoss then 18 else 14)
	title.Position = UDim2.fromOffset(4, 2)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.Text = if isBoss then `MINI-BOSS • {string.upper(spec.DisplayName)}` else string.upper(spec.DisplayName)
	title.TextColor3 = if isBoss then Color3.fromHex("#F5ECD7") else Color3.fromHex("#EFE6D5")
	title.TextScaled = true
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.Parent = container

	local barBg = Instance.new("Frame")
	barBg.Name = "HealthBarBg"
	barBg.Size = UDim2.new(1, -10, 0, if isBoss then 8 else 6)
	barBg.Position = UDim2.new(0, 5, 1, if isBoss then -12 else -9)
	barBg.BackgroundColor3 = Color3.fromRGB(42, 46, 54)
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
		Color = Color3.fromRGB(90, 72, 54),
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

-- 1. Forest Beast (key: DroneStalker) — Quadruped Greed Island wild horned wolf/boar beast
local function buildForestBeast(spec: MobArchetypeSpec): Model
	local model, root = createBaseRig(spec, Vector3.new(2.2, 2.2, 2.8))
	local rootCF = root.CFrame

	local furDark = Color3.fromRGB(108, 76, 48)
	local furMane = Color3.fromRGB(78, 54, 34)
	local furUnder = Color3.fromRGB(154, 118, 82)
	local boneIvory = Color3.fromRGB(238, 226, 198)

	-- Muscular beast torso & thick shoulder mane
	local torso = createPart({
		Name = "BeastTorso",
		Size = Vector3.new(2.2, 1.6, 3.2),
		CFrame = rootCF * CFrame.new(0, -0.1, 0.1),
		Color = furDark,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(root, torso)

	local mane = createPart({
		Name = "ShoulderMane",
		Size = Vector3.new(2.5, 1.85, 1.5),
		CFrame = rootCF * CFrame.new(0, 0.15, -0.85),
		Color = furMane,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(torso, mane)

	local belly = createPart({
		Name = "Underbelly",
		Size = Vector3.new(1.8, 0.4, 2.6),
		CFrame = torso.CFrame * CFrame.new(0, -0.75, 0),
		Color = furUnder,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(torso, belly)

	-- Dorsal crest (named CorePart so MobService attack-windup flash highlights beast's wild crest!)
	local crest = createPart({
		Name = "CorePart",
		Size = Vector3.new(0.45, 0.55, 2.0),
		CFrame = torso.CFrame * CFrame.new(0, 0.98, -0.15),
		Color = spec.AccentColor,
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	weldParts(torso, crest)

	-- Beast Head, snout, ears, tusks & fierce amber eyes
	local head = createPart({
		Name = "Head",
		Size = Vector3.new(1.75, 1.45, 1.65),
		CFrame = rootCF * CFrame.new(0, 0.45, -1.95),
		Color = furDark,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(root, head)

	local snout = createPart({
		Name = "Snout",
		Size = Vector3.new(1.15, 0.8, 1.05),
		CFrame = head.CFrame * CFrame.new(0, -0.22, -1.05),
		Color = furUnder,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(head, snout)

	local nose = createPart({
		Name = "Nose",
		Size = Vector3.new(0.45, 0.32, 0.25),
		CFrame = snout.CFrame * CFrame.new(0, 0.18, -0.52),
		Color = Color3.fromRGB(42, 30, 26),
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	weldParts(snout, nose)

	for _, side in { -1, 1 } do
		local eye = createPart({
			Name = if side == -1 then "LeftEye" else "RightEye",
			Size = Vector3.new(0.24, 0.22, 0.18),
			CFrame = head.CFrame * CFrame.new(side * 0.52, 0.16, -0.78),
			Color = Color3.fromRGB(245, 188, 56),
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
		weldParts(head, eye)

		local ear = createWedge({
			Name = if side == -1 then "LeftEar" else "RightEar",
			Size = Vector3.new(0.42, 0.85, 0.55),
			CFrame = head.CFrame * CFrame.new(side * 0.62, 0.95, 0.2) * CFrame.Angles(math.rad(-14), 0, side * math.rad(-18)),
			Color = furMane,
			Material = Enum.Material.Fabric,
			Parent = model,
		})
		weldParts(head, ear)

		local tusk = createWedge({
			Name = if side == -1 then "LeftTusk" else "RightTusk",
			Size = Vector3.new(0.24, 0.75, 0.28),
			CFrame = snout.CFrame * CFrame.new(side * 0.58, 0.05, -0.25) * CFrame.Angles(math.rad(25), 0, side * math.rad(-14)),
			Color = boneIvory,
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
		weldParts(snout, tusk)
	end

	-- 4 Quadruped Beast Legs + Claws (grounded cleanly at Y = 0 relative to HipHeight)
	local legConfigs = {
		{ Name = "FrontLeftLeg", X = -0.82, Z = -1.0 },
		{ Name = "FrontRightLeg", X = 0.82, Z = -1.0 },
		{ Name = "BackLeftLeg", X = -0.85, Z = 1.15 },
		{ Name = "BackRightLeg", X = 0.85, Z = 1.15 },
	}
	for _, cfg in legConfigs do
		local leg = createPart({
			Name = cfg.Name,
			Size = Vector3.new(0.62, 2.0, 0.68),
			CFrame = rootCF * CFrame.new(cfg.X, -1.9, cfg.Z),
			Color = furMane,
			Material = Enum.Material.Fabric,
			Parent = model,
		})
		weldParts(root, leg)

		local paw = createPart({
			Name = `{cfg.Name}Paw`,
			Size = Vector3.new(0.72, 0.35, 0.88),
			CFrame = leg.CFrame * CFrame.new(0, -0.9, -0.12),
			Color = furDark,
			Material = Enum.Material.Fabric,
			Parent = model,
		})
		weldParts(leg, paw)
	end

	-- Bushy beast tail
	local tail = createPart({
		Name = "BeastTail",
		Size = Vector3.new(0.55, 0.55, 1.65),
		CFrame = torso.CFrame * CFrame.new(0, 0.25, 2.05) * CFrame.Angles(math.rad(-24), 0, 0),
		Color = furMane,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(torso, tail)

	local overheadAnchor = Instance.new("Attachment")
	overheadAnchor.Name = "OverheadAnchor"
	overheadAnchor.Position = Vector3.new(0, 1.5, 0)
	overheadAnchor.Parent = head

	createOverheadBar(head, spec, 1.8)
	return model
end

-- 2. Rogue / Canyon Bandit (key: SentinelBrute) — Outlaw Hunter/Bandit with bandana, leather vest, scarf & heavy spiked wooden club
local function buildRogueBandit(spec: MobArchetypeSpec): Model
	local model, root = createBaseRig(spec, Vector3.new(2.8, 3.4, 2.0))
	local rootCF = root.CFrame

	local skinTone = Color3.fromRGB(218, 176, 138)
	local tunicCloth = Color3.fromRGB(76, 86, 68)
	local leatherArmor = Color3.fromRGB(112, 72, 44)
	local darkPants = Color3.fromRGB(58, 52, 46)
	local banditCrimson = Color3.fromRGB(178, 54, 46)

	-- Humanoid Bandit Torso & Leather Brigandine Vest
	local torso = createPart({
		Name = "Torso",
		Size = Vector3.new(2.5, 2.6, 1.45),
		CFrame = rootCF * CFrame.new(0, 0.25, 0),
		Color = tunicCloth,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(root, torso)

	local leatherVest = createPart({
		Name = "LeatherVest",
		Size = Vector3.new(2.62, 1.9, 1.58),
		CFrame = torso.CFrame * CFrame.new(0, 0.18, 0),
		Color = leatherArmor,
		Material = Enum.Material.Leather,
		Parent = model,
	})
	weldParts(torso, leatherVest)

	local belt = createPart({
		Name = "UtilityBelt",
		Size = Vector3.new(2.68, 0.42, 1.64),
		CFrame = torso.CFrame * CFrame.new(0, -0.95, 0),
		Color = Color3.fromRGB(74, 48, 28),
		Material = Enum.Material.Leather,
		Parent = model,
	})
	weldParts(torso, belt)

	-- Bandit Emblem Buckle (named CorePart so MobService attack-windup flash highlights buckle/stance)
	local buckle = createPart({
		Name = "CorePart",
		Size = Vector3.new(0.65, 0.55, 0.25),
		CFrame = belt.CFrame * CFrame.new(0, 0, -0.82),
		Color = spec.AccentColor,
		Material = Enum.Material.Metal,
		Parent = model,
	})
	weldParts(belt, buckle)

	-- Red Rogue Scarf & Trailing Cape
	local scarf = createPart({
		Name = "RogueScarf",
		Size = Vector3.new(2.2, 0.55, 1.75),
		CFrame = torso.CFrame * CFrame.new(0, 1.25, 0),
		Color = banditCrimson,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(torso, scarf)

	local cloak = createPart({
		Name = "TravellerCloak",
		Size = Vector3.new(2.4, 2.7, 0.28),
		CFrame = torso.CFrame * CFrame.new(0, -0.1, 0.92) * CFrame.Angles(math.rad(10), 0, 0),
		Color = Color3.fromRGB(92, 62, 44),
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(torso, cloak)

	-- Bandit Head, Face Mask, Headband & Eyes
	local head = createPart({
		Name = "Head",
		Size = Vector3.new(1.45, 1.45, 1.45),
		CFrame = torso.CFrame * CFrame.new(0, 2.05, 0),
		Color = skinTone,
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	weldParts(torso, head)

	local faceMask = createPart({
		Name = "BanditMask",
		Size = Vector3.new(1.52, 0.72, 1.52),
		CFrame = head.CFrame * CFrame.new(0, -0.36, -0.02),
		Color = Color3.fromRGB(48, 44, 42),
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(head, faceMask)

	local headband = createPart({
		Name = "BandanaHeadband",
		Size = Vector3.new(1.56, 0.42, 1.56),
		CFrame = head.CFrame * CFrame.new(0, 0.42, 0),
		Color = banditCrimson,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(head, headband)

	local hair = createPart({
		Name = "SpikyHair",
		Size = Vector3.new(1.5, 0.48, 1.5),
		CFrame = head.CFrame * CFrame.new(0, 0.78, 0.05),
		Color = Color3.fromRGB(52, 38, 28),
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(head, hair)

	for _, side in { -1, 1 } do
		local eye = createPart({
			Name = if side == -1 then "LeftEye" else "RightEye",
			Size = Vector3.new(0.24, 0.16, 0.12),
			CFrame = head.CFrame * CFrame.new(side * 0.34, 0.12, -0.72),
			Color = Color3.fromRGB(36, 28, 24),
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
		weldParts(head, eye)
	end

	-- Asymmetric Leather Shoulder Pads, Arms & Boots
	for _, side in { -1, 1 } do
		local pauldron = createPart({
			Name = if side == -1 then "LeftLeatherGuard" else "RightLeatherGuard",
			Size = Vector3.new(1.15, 0.95, 1.65),
			CFrame = torso.CFrame * CFrame.new(side * 1.65, 0.95, 0) * CFrame.Angles(0, 0, side * math.rad(-14)),
			Color = leatherArmor,
			Material = Enum.Material.Leather,
			Parent = model,
		})
		weldParts(torso, pauldron)

		local armAngle = if side == 1 then math.rad(34) else math.rad(10)
		local arm = createPart({
			Name = if side == -1 then "LeftArm" else "RightArm",
			Size = Vector3.new(0.88, 2.4, 0.92),
			CFrame = torso.CFrame * CFrame.new(side * 1.75, -0.15, if side == 1 then -0.45 else -0.1) * CFrame.Angles(armAngle, 0, 0),
			Color = skinTone,
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
		weldParts(torso, arm)

		local bracer = createPart({
			Name = if side == -1 then "LeftBracer" else "RightBracer",
			Size = Vector3.new(0.96, 0.95, 1.0),
			CFrame = arm.CFrame * CFrame.new(0, -0.45, 0),
			Color = leatherArmor,
			Material = Enum.Material.Leather,
			Parent = model,
		})
		weldParts(arm, bracer)

		-- Heavy Wooden Club / Cleaver held in Right Hand
		if side == 1 then
			local clubHandle = createPart({
				Name = "BanditClubHandle",
				Size = Vector3.new(0.38, 0.38, 1.6),
				CFrame = arm.CFrame * CFrame.new(0, -1.1, -0.65),
				Color = Color3.fromRGB(98, 66, 38),
				Material = Enum.Material.Wood,
				Parent = model,
			})
			weldParts(arm, clubHandle)

			local clubHead = createPart({
				Name = "BanditClubHead",
				Size = Vector3.new(0.85, 0.85, 2.2),
				CFrame = clubHandle.CFrame * CFrame.new(0, 0, -1.65),
				Color = Color3.fromRGB(118, 78, 44),
				Material = Enum.Material.Wood,
				Parent = model,
			})
			weldParts(clubHandle, clubHead)

			local ironBand = createPart({
				Name = "ClubIronBand",
				Size = Vector3.new(0.95, 0.95, 0.38),
				CFrame = clubHead.CFrame * CFrame.new(0, 0, -0.45),
				Color = Color3.fromRGB(112, 116, 122),
				Material = Enum.Material.Slate,
				Parent = model,
			})
			weldParts(clubHead, ironBand)
		end

		local leg = createPart({
			Name = if side == -1 then "LeftLeg" else "RightLeg",
			Size = Vector3.new(0.98, 2.4, 1.05),
			CFrame = rootCF * CFrame.new(side * 0.68, -1.9, 0),
			Color = darkPants,
			Material = Enum.Material.Fabric,
			Parent = model,
		})
		weldParts(root, leg)

		local boot = createPart({
			Name = if side == -1 then "LeftBoot" else "RightBoot",
			Size = Vector3.new(1.06, 0.95, 1.25),
			CFrame = leg.CFrame * CFrame.new(0, -0.75, -0.1),
			Color = leatherArmor,
			Material = Enum.Material.Leather,
			Parent = model,
		})
		weldParts(leg, boot)
	end

	local overheadAnchor = Instance.new("Attachment")
	overheadAnchor.Name = "OverheadAnchor"
	overheadAnchor.Position = Vector3.new(0, 1.5, 0)
	overheadAnchor.Parent = head

	createOverheadBar(head, spec, 1.9)
	return model
end

-- 3. Giant Ruin Ape / Ancient Guardian (key: ContestedMiniBoss) — Towering muscular primal ape-guardian clad in mossy ancient ruin stones & golden Nen crest
local function buildGiantRuinApeGuardian(spec: MobArchetypeSpec): Model
	local model, root = createBaseRig(spec, Vector3.new(5.2, 5.6, 3.8))
	local rootCF = root.CFrame

	local apeFurDark = Color3.fromRGB(72, 56, 44)
	local apeSkinChest = Color3.fromRGB(98, 82, 68)
	local ancientStone = Color3.fromRGB(182, 168, 142)
	local mossyGreen = Color3.fromRGB(92, 148, 76)
	local goldRelic = Color3.fromRGB(224, 182, 74)

	-- Massive broad-shouldered Silverback Ape Torso
	local torso = createPart({
		Name = "ApeTorso",
		Size = Vector3.new(5.2, 4.7, 3.5),
		CFrame = rootCF * CFrame.new(0, 0.65, -0.15) * CFrame.Angles(math.rad(-10), 0, 0),
		Color = apeFurDark,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(root, torso)

	local silverBack = createPart({
		Name = "SilverbackMane",
		Size = Vector3.new(5.4, 3.6, 1.6),
		CFrame = torso.CFrame * CFrame.new(0, 0.5, 1.25),
		Color = Color3.fromRGB(146, 138, 128),
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(torso, silverBack)

	local chestMuscle = createPart({
		Name = "MuscularChest",
		Size = Vector3.new(4.2, 3.1, 0.75),
		CFrame = torso.CFrame * CFrame.new(0, 0.4, -1.55),
		Color = apeSkinChest,
		Material = Enum.Material.Slate,
		Parent = model,
	})
	weldParts(torso, chestMuscle)

	-- Ancient Carved Ruin Breastplate & Golden Nen Medallion (CorePart for boss slam telegraph flash)
	local stoneHarness = createPart({
		Name = "AncientStoneHarness",
		Size = Vector3.new(3.0, 2.5, 0.6),
		CFrame = torso.CFrame * CFrame.new(0, 0.55, -1.78),
		Color = ancientStone,
		Material = Enum.Material.Limestone,
		Parent = model,
	})
	weldParts(torso, stoneHarness)

	local nenCrest = createPart({
		Name = "CorePart",
		Size = Vector3.new(1.55, 1.55, 0.45),
		CFrame = stoneHarness.CFrame * CFrame.new(0, 0, -0.22) * CFrame.Angles(0, 0, math.rad(45)),
		Color = spec.AccentColor,
		Material = Enum.Material.Foil,
		Parent = model,
	})
	weldParts(stoneHarness, nenCrest)

	-- Ancient Ruin Belt Loincloth
	local stoneBelt = createPart({
		Name = "RuinStoneBelt",
		Size = Vector3.new(4.8, 1.1, 3.6),
		CFrame = rootCF * CFrame.new(0, -1.35, 0),
		Color = ancientStone,
		Material = Enum.Material.Cobblestone,
		Parent = model,
	})
	weldParts(root, stoneBelt)

	-- Primal Ape Guardian Head, Heavy Brow, Jaw, Fangs & Ancient Stone Crown
	local head = createPart({
		Name = "Head",
		Size = Vector3.new(2.45, 2.25, 2.45),
		CFrame = torso.CFrame * CFrame.new(0, 2.85, -0.65) * CFrame.Angles(math.rad(10), 0, 0),
		Color = apeFurDark,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	weldParts(torso, head)

	local muzzle = createPart({
		Name = "ApeJawMuzzle",
		Size = Vector3.new(1.85, 1.15, 1.45),
		CFrame = head.CFrame * CFrame.new(0, -0.45, -0.95),
		Color = apeSkinChest,
		Material = Enum.Material.Slate,
		Parent = model,
	})
	weldParts(head, muzzle)

	local brow = createPart({
		Name = "HeavyStoneBrow",
		Size = Vector3.new(2.55, 0.55, 1.5),
		CFrame = head.CFrame * CFrame.new(0, 0.45, -0.75),
		Color = ancientStone,
		Material = Enum.Material.Limestone,
		Parent = model,
	})
	weldParts(head, brow)

	local crownCrest = createPart({
		Name = "GuardianStoneCrown",
		Size = Vector3.new(1.8, 1.25, 0.55),
		CFrame = head.CFrame * CFrame.new(0, 1.25, -0.72),
		Color = goldRelic,
		Material = Enum.Material.Foil,
		Parent = model,
	})
	weldParts(head, crownCrest)

	for _, side in { -1, 1 } do
		local eye = createPart({
			Name = if side == -1 then "LeftGuardianEye" else "RightGuardianEye",
			Size = Vector3.new(0.38, 0.24, 0.2),
			CFrame = head.CFrame * CFrame.new(side * 0.58, 0.15, -1.18),
			Color = spec.AccentColor,
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
		weldParts(head, eye)

		local fang = createWedge({
			Name = if side == -1 then "LeftFang" else "RightFang",
			Size = Vector3.new(0.32, 0.78, 0.34),
			CFrame = muzzle.CFrame * CFrame.new(side * 0.66, 0.28, -0.52) * CFrame.Angles(0, 0, side * math.rad(-10)),
			Color = Color3.fromRGB(242, 232, 206),
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
		weldParts(muzzle, fang)

		-- Mossy Ancient Ruin Shoulder Monoliths & Giant Knuckle-Crushing Ape Arms
		local pauldron = createPart({
			Name = if side == -1 then "LeftRuinShoulder" else "RightRuinShoulder",
			Size = Vector3.new(2.5, 2.4, 3.2),
			CFrame = torso.CFrame * CFrame.new(side * 3.45, 1.55, 0) * CFrame.Angles(0, 0, side * math.rad(-16)),
			Color = ancientStone,
			Material = Enum.Material.Limestone,
			Parent = model,
		})
		weldParts(torso, pauldron)

		local mossPatch = createPart({
			Name = if side == -1 then "LeftShoulderMoss" else "RightShoulderMoss",
			Size = Vector3.new(2.2, 0.55, 2.8),
			CFrame = pauldron.CFrame * CFrame.new(0, 1.15, 0),
			Color = mossyGreen,
			Material = Enum.Material.Grass,
			Parent = model,
		})
		weldParts(pauldron, mossPatch)

		local upperArm = createPart({
			Name = if side == -1 then "LeftUpperArm" else "RightUpperArm",
			Size = Vector3.new(2.0, 3.2, 2.1),
			CFrame = torso.CFrame * CFrame.new(side * 3.55, -0.35, -0.35) * CFrame.Angles(math.rad(16), 0, side * math.rad(-8)),
			Color = apeFurDark,
			Material = Enum.Material.Fabric,
			Parent = model,
		})
		weldParts(torso, upperArm)

		local forearm = createPart({
			Name = if side == -1 then "LeftStoneGauntlet" else "RightStoneGauntlet",
			Size = Vector3.new(2.35, 3.1, 2.45),
			CFrame = upperArm.CFrame * CFrame.new(side * 0.15, -2.55, -0.55) * CFrame.Angles(math.rad(14), 0, 0),
			Color = ancientStone,
			Material = Enum.Material.Cobblestone,
			Parent = model,
		})
		weldParts(upperArm, forearm)

		local fist = createPart({
			Name = if side == -1 then "LeftPrimalFist" else "RightPrimalFist",
			Size = Vector3.new(2.5, 1.7, 2.6),
			CFrame = forearm.CFrame * CFrame.new(0, -1.65, -0.1),
			Color = apeSkinChest,
			Material = Enum.Material.Slate,
			Parent = model,
		})
		weldParts(forearm, fist)

		-- Thick Pillar-like Hind Legs
		local leg = createPart({
			Name = if side == -1 then "LeftLeg" else "RightLeg",
			Size = Vector3.new(1.95, 3.6, 2.2),
			CFrame = rootCF * CFrame.new(side * 1.45, -2.9, 0.2),
			Color = apeFurDark,
			Material = Enum.Material.Fabric,
			Parent = model,
		})
		weldParts(root, leg)

		local shinGuard = createPart({
			Name = if side == -1 then "LeftRuinGreave" else "RightRuinGreave",
			Size = Vector3.new(2.1, 2.0, 2.35),
			CFrame = leg.CFrame * CFrame.new(0, -0.65, -0.08),
			Color = ancientStone,
			Material = Enum.Material.Limestone,
			Parent = model,
		})
		weldParts(leg, shinGuard)
	end

	local overheadAnchor = Instance.new("Attachment")
	overheadAnchor.Name = "OverheadAnchor"
	overheadAnchor.Position = Vector3.new(0, 2.5, 0)
	overheadAnchor.Parent = head

	createOverheadBar(head, spec, 2.9)
	return model
end

function MobPrefabBuilder.GetArchetypeSpecs(): { [MobArchetypeId]: MobArchetypeSpec }
	return ARCHETYPES
end

function MobPrefabBuilder.BuildMobModel(archetypeId: MobArchetypeId): Model
	local spec = ARCHETYPES[archetypeId]
	assert(spec ~= nil, `[MobPrefabBuilder] Unknown mob archetype: {tostring(archetypeId)}`)

	if archetypeId == "DroneStalker" then
		return buildForestBeast(spec)
	elseif archetypeId == "SentinelBrute" then
		return buildRogueBandit(spec)
	else
		return buildGiantRuinApeGuardian(spec)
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
