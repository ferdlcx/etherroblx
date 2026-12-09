--!strict
-- Procedural 3D Prefab Builder for Phase 6 (HxH / Greed Island Natural Adventure Theme):
-- Pure visual/geometry constructor & character attachment helper for Relic Aura Shards (CONTRACTS.md §6):
--   - Model `ShardModel` (`shard_garuda_01` — Golden-Wind `AERO+LUX` Sky-Spirit Wings):
--       * PrimaryPart contains Attachment `ShardAnchor` (exact contract name)
--       * Radiant layered golden-light (`LUX`) feather pinions + emerald-breeze (`AERO`) wind crest, sun halo,
--         gentle wind/solar mote particles, and warm skyward aura glow (zero cyberpunk/neon sci-fi metal!)
--   - Character Back Attachment Helpers:
--       * `EnsureBackAttach(character, offsetCFrame?) -> Attachment?`: ensures Attachment `BackAttach` on character torso (`UpperTorso` / `Torso` / `HumanoidRootPart`)
--       * `AttachShardToCharacter(character, shardId?, options?) -> Model?`: mounts `ShardModel` cleanly so `ShardAnchor` aligns with `BackAttach` via `RigidConstraint` (with `WeldConstraint` fallback)
--       * `DetachShardFromCharacter(character)`: removes any mounted `ShardModel` from the character
-- Contains ZERO server gameplay, stat buff, or inventory mutation logic.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

export type ShardBuildOptions = {
	ShardId: string?,
	CFrame: CFrame?,
	Scale: number?,
}

export type AttachShardOptions = {
	BackOffsetCFrame: CFrame?,
	Scale: number?,
}

local LUX_GOLD_CORE = Color3.fromRGB(255, 224, 128)
local LUX_SUN_AMBER = Color3.fromRGB(238, 186, 72)
local LUX_IVORY_GLOW = Color3.fromRGB(255, 248, 218)
local AERO_BREEZE_TEAL = Color3.fromRGB(132, 238, 214)
local AERO_SKY_MIST = Color3.fromRGB(186, 248, 238)
local RELIC_LIMESTONE = Color3.fromRGB(228, 218, 194)

-- Default position behind Hunter's upper back: +Z in R15/R6 torso space is the character's back.
-- Elevated slightly & set back 1.15 studs so the hovering Garuda wings float gracefully behind the shoulders.
local DEFAULT_BACK_OFFSET = CFrame.new(0, 0.45, 1.15)

local ShardPrefabBuilder = {}

local function createPart(props: {
	Name: string,
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3,
	Material: Enum.Material,
	Transparency: number?,
	Shape: Enum.PartType?,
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
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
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
	Transparency: number?,
	Parent: Instance?,
}): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Name = props.Name
	wedge.Size = props.Size
	wedge.CFrame = props.CFrame
	wedge.Color = props.Color
	wedge.Material = props.Material
	wedge.Transparency = props.Transparency or 0
	wedge.Anchored = false
	wedge.CanCollide = false
	wedge.CanQuery = false
	wedge.CanTouch = false
	wedge.CastShadow = false
	wedge.Massless = true
	wedge.TopSurface = Enum.SurfaceType.Smooth
	wedge.BottomSurface = Enum.SurfaceType.Smooth
	if props.Parent ~= nil then
		wedge.Parent = props.Parent
	end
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

local function resolveCharacterTorso(character: Model): BasePart?
	local upperTorso = character:FindFirstChild("UpperTorso")
	if upperTorso ~= nil and upperTorso:IsA("BasePart") then
		return upperTorso
	end

	local torso = character:FindFirstChild("Torso")
	if torso ~= nil and torso:IsA("BasePart") then
		return torso
	end

	local hrp = character:FindFirstChild("HumanoidRootPart")
	if hrp ~= nil and hrp:IsA("BasePart") then
		return hrp
	end

	return character.PrimaryPart
end

local function buildGarudaGoldenWindGeometry(model: Model, hub: Part, originCF: CFrame, scale: number)
	-- Central Garuda Sun-Crest Medallion & Wind Spirit Gem
	local relicSetting = createPart({
		Name = "GarudaRelicCrest",
		Size = Vector3.new(0.68, 0.92, 0.24) * scale,
		CFrame = originCF * CFrame.Angles(0, 0, math.rad(45)),
		Color = RELIC_LIMESTONE,
		Material = Enum.Material.Limestone,
		Parent = model,
	})
	weldParts(hub, relicSetting)

	local sunCoreGem = createPart({
		Name = "GarudaSunGem",
		Size = Vector3.new(0.46, 0.66, 0.30) * scale,
		CFrame = originCF,
		Color = LUX_GOLD_CORE,
		Material = Enum.Material.Foil,
		Transparency = 0.08,
		Parent = model,
	})
	weldParts(hub, sunCoreGem)

	-- Floating Solar-Wind Halo Ring behind the crest
	local solarHalo = createPart({
		Name = "SolarTailwindHalo",
		Size = Vector3.new(0.10, 2.35, 2.35) * scale,
		CFrame = originCF * CFrame.new(0, 0.22 * scale, 0.12 * scale) * CFrame.Angles(0, math.rad(90), 0),
		Color = LUX_IVORY_GLOW,
		Material = Enum.Material.ForceField,
		Transparency = 0.32,
		Shape = Enum.PartType.Cylinder,
		Parent = model,
	})
	weldParts(hub, solarHalo)

	local aeroInnerHalo = createPart({
		Name = "AeroCurrentHalo",
		Size = Vector3.new(0.08, 1.72, 1.72) * scale,
		CFrame = originCF * CFrame.new(0, 0.22 * scale, 0.14 * scale) * CFrame.Angles(0, math.rad(90), 0),
		Color = AERO_BREEZE_TEAL,
		Material = Enum.Material.Glass,
		Transparency = 0.45,
		Shape = Enum.PartType.Cylinder,
		Parent = model,
	})
	weldParts(hub, aeroInnerHalo)

	-- Symmetrical Layered Garuda Aura Wings (AERO emerald-wind + LUX golden-sunlight feather blades)
	-- Swept slightly backward (+Z) and upward (+Y) for a majestic hovering HxH Nen/Spirit Relic silhouette
	local primaryPinions = {
		{ Span = 0.95, Rise = 0.52, SweepZ = 0.10, Length = 1.65, Width = 0.34, TiltZ = 34, SweepY = 12, IsAero = false },
		{ Span = 1.55, Rise = 0.88, SweepZ = 0.22, Length = 2.15, Width = 0.36, TiltZ = 46, SweepY = 16, IsAero = false },
		{ Span = 2.18, Rise = 1.16, SweepZ = 0.36, Length = 2.55, Width = 0.34, TiltZ = 58, SweepY = 20, IsAero = true },
		{ Span = 2.68, Rise = 1.32, SweepZ = 0.50, Length = 2.35, Width = 0.28, TiltZ = 68, SweepY = 24, IsAero = false },
		{ Span = 1.85, Rise = 0.18, SweepZ = 0.26, Length = 1.75, Width = 0.28, TiltZ = 82, SweepY = 18, IsAero = true },
		{ Span = 1.25, Rise = -0.32, SweepZ = 0.20, Length = 1.45, Width = 0.25, TiltZ = 104, SweepY = 14, IsAero = true },
	}

	for _, side in { -1, 1 } do
		local sideLabel = if side == -1 then "Left" else "Right"

		-- Upper golden wing arch arm
		local wingArch = createPart({
			Name = `{sideLabel}WingArch`,
			Size = Vector3.new(1.55, 0.24, 0.18) * scale,
			CFrame = originCF
				* CFrame.new(side * 0.82 * scale, 0.46 * scale, 0.08 * scale)
				* CFrame.Angles(0, side * math.rad(-14), side * math.rad(26)),
			Color = LUX_SUN_AMBER,
			Material = Enum.Material.Foil,
			Transparency = 0.10,
			Parent = model,
		})
		weldParts(hub, wingArch)

		for idx, feather in primaryPinions do
			local featherCF = originCF
				* CFrame.new(side * feather.Span * scale, feather.Rise * scale, feather.SweepZ * scale)
				* CFrame.Angles(0, side * math.rad(-feather.SweepY), side * math.rad(-feather.TiltZ))

			local bladeColor = if feather.IsAero then AERO_BREEZE_TEAL else LUX_GOLD_CORE
			local bladeMat = if feather.IsAero then Enum.Material.Glass else Enum.Material.Foil
			local bladeTrans = if feather.IsAero then 0.24 else 0.14

			local pinion = createWedge({
				Name = `{sideLabel}GarudaFeather_{idx}`,
				Size = Vector3.new(0.12, feather.Length, feather.Width) * scale,
				CFrame = featherCF,
				Color = bladeColor,
				Material = bladeMat,
				Transparency = bladeTrans,
				Parent = model,
			})
			weldParts(hub, pinion)

			-- Soft inner luminous wind-gold sheen core along major feathers
			if idx <= 4 then
				local innerVane = createPart({
					Name = `{sideLabel}FeatherSheen_{idx}`,
					Size = Vector3.new(0.07, feather.Length * 0.78, feather.Width * 0.48) * scale,
					CFrame = featherCF * CFrame.new(0, 0, 0.02 * scale),
					Color = if feather.IsAero then AERO_SKY_MIST else LUX_IVORY_GLOW,
					Material = Enum.Material.ForceField,
					Transparency = 0.35,
					Parent = model,
				})
				weldParts(pinion, innerVane)
			end
		end

		-- Trailing Garuda wind-ribbon tail streamer below each wing
		local tailStreamer = createWedge({
			Name = `{sideLabel}TailwindStreamer`,
			Size = Vector3.new(0.09, 1.85, 0.26) * scale,
			CFrame = originCF
				* CFrame.new(side * 0.58 * scale, -0.92 * scale, 0.24 * scale)
				* CFrame.Angles(math.rad(14), side * math.rad(-8), side * math.rad(-158)),
			Color = AERO_SKY_MIST,
			Material = Enum.Material.Glass,
			Transparency = 0.30,
			Parent = model,
		})
		weldParts(hub, tailStreamer)
	end

	-- Warm Golden-Wind ambient aura light & ascending feather/breeze particles
	local auraLight = Instance.new("PointLight")
	auraLight.Name = "GarudaAuraLight"
	auraLight.Color = Color3.fromRGB(255, 232, 164)
	auraLight.Brightness = 1.45
	auraLight.Range = 12 * scale
	auraLight.Shadows = false
	auraLight.Parent = hub

	local windMotes = Instance.new("ParticleEmitter")
	windMotes.Name = "GarudaAeroLuxMotes"
	windMotes.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, LUX_IVORY_GLOW),
		ColorSequenceKeypoint.new(0.45, LUX_GOLD_CORE),
		ColorSequenceKeypoint.new(1, AERO_BREEZE_TEAL),
	})
	windMotes.LightEmission = 0.75
	windMotes.LightInfluence = 0.2
	windMotes.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(0.35, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	windMotes.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18 * scale),
		NumberSequenceKeypoint.new(0.6, 0.11 * scale),
		NumberSequenceKeypoint.new(1, 0),
	})
	windMotes.Rate = 12
	windMotes.Lifetime = NumberRange.new(0.9, 1.6)
	windMotes.Speed = NumberRange.new(0.8, 2.0)
	windMotes.SpreadAngle = Vector2.new(180, 180)
	windMotes.Acceleration = Vector3.new(0, 1.4, 0)
	windMotes.Parent = hub
end

-- CONTRACTS.md §6:
-- Model `ShardModel`: Attachment `BackAttach` (di karakter), `ShardAnchor` (di model).
function ShardPrefabBuilder.BuildShardModel(shardIdOrOptions: (string | ShardBuildOptions)?): Model
	local opts: ShardBuildOptions
	if type(shardIdOrOptions) == "string" then
		opts = { ShardId = shardIdOrOptions }
	elseif type(shardIdOrOptions) == "table" then
		opts = shardIdOrOptions
	else
		opts = {}
	end

	local shardId = if type(opts.ShardId) == "string" and opts.ShardId ~= "" then opts.ShardId else "shard_garuda_01"
	local originCF = opts.CFrame or CFrame.new(0, 3, 0)
	local scale = if type(opts.Scale) == "number" and opts.Scale > 0 then opts.Scale else 1.0

	local model = Instance.new("Model")
	model.Name = "ShardModel"
	model:SetAttribute("ShardId", shardId)
	model:SetAttribute("Elements", "AERO+LUX")

	-- Root anchor part holding required Attachment `ShardAnchor`
	local anchorHub = createPart({
		Name = "ShardCoreHub",
		Size = Vector3.new(0.35, 0.35, 0.25) * scale,
		CFrame = originCF,
		Color = LUX_GOLD_CORE,
		Material = Enum.Material.SmoothPlastic,
		Transparency = 1,
		Parent = model,
	})
	model.PrimaryPart = anchorHub

	local shardAnchor = Instance.new("Attachment")
	shardAnchor.Name = "ShardAnchor"
	shardAnchor.CFrame = CFrame.identity
	shardAnchor.Parent = anchorHub

	-- Currently MVP features `shard_garuda_01` (AERO+LUX Golden-Wind Wings); defaults gracefully to Garuda visuals for unknown IDs
	buildGarudaGoldenWindGeometry(model, anchorHub, originCF, scale)

	return model
end

-- Ensures Attachment `BackAttach` exists on the character's upper back (`UpperTorso` / `Torso` / `HumanoidRootPart`) per CONTRACTS.md §6.
function ShardPrefabBuilder.EnsureBackAttach(character: Model, offsetCFrame: CFrame?): Attachment?
	if character == nil or not character:IsA("Model") then
		return nil
	end

	local torso = resolveCharacterTorso(character)
	if torso == nil then
		return nil
	end

	local desiredOffset = offsetCFrame or DEFAULT_BACK_OFFSET
	local existing = torso:FindFirstChild("BackAttach")
	if existing ~= nil and existing:IsA("Attachment") then
		if offsetCFrame ~= nil then
			existing.CFrame = desiredOffset
		end
		return existing
	end

	-- Also check if another part on the character already owns `BackAttach`
	local existingAnywhere = character:FindFirstChild("BackAttach", true)
	if existingAnywhere ~= nil and existingAnywhere:IsA("Attachment") then
		if offsetCFrame ~= nil then
			existingAnywhere.CFrame = desiredOffset
		end
		return existingAnywhere
	end

	local backAttach = Instance.new("Attachment")
	backAttach.Name = "BackAttach"
	backAttach.CFrame = desiredOffset
	backAttach.Parent = torso
	return backAttach
end

function ShardPrefabBuilder.DetachShardFromCharacter(character: Model)
	if character == nil or not character:IsA("Model") then
		return
	end

	for _, child in character:GetChildren() do
		if child:IsA("Model") and child.Name == "ShardModel" then
			child:Destroy()
		end
	end
end

-- Builds `ShardModel`, ensures `BackAttach` on the character's back, aligns `ShardAnchor` to `BackAttach`, and locks with `RigidConstraint`.
function ShardPrefabBuilder.AttachShardToCharacter(
	character: Model,
	shardId: string?,
	options: AttachShardOptions?
): Model?
	local opts: AttachShardOptions = options or {}
	local backAttach = ShardPrefabBuilder.EnsureBackAttach(character, opts.BackOffsetCFrame)
	if backAttach == nil or backAttach.Parent == nil or not backAttach.Parent:IsA("BasePart") then
		return nil
	end

	ShardPrefabBuilder.DetachShardFromCharacter(character)

	local targetWorldCF = backAttach.WorldCFrame
	local shardModel = ShardPrefabBuilder.BuildShardModel({
		ShardId = shardId or "shard_garuda_01",
		CFrame = targetWorldCF,
		Scale = opts.Scale,
	})

	local primary = shardModel.PrimaryPart
	local shardAnchor = if primary ~= nil then primary:FindFirstChild("ShardAnchor") else shardModel:FindFirstChild("ShardAnchor", true)
	if primary == nil or shardAnchor == nil or not shardAnchor:IsA("Attachment") then
		shardModel:Destroy()
		return nil
	end

	-- Position model so ShardAnchor coincides exactly with BackAttach in world space before binding
	shardModel:PivotTo(targetWorldCF * shardAnchor.CFrame:Inverse())
	shardModel.Parent = character

	local rigid = Instance.new("RigidConstraint")
	rigid.Name = "ShardBackBinding"
	rigid.Attachment0 = backAttach
	rigid.Attachment1 = shardAnchor
	rigid.Parent = primary

	return shardModel
end

function ShardPrefabBuilder.EnsureReplicatedTemplates(): Folder
	local existing = ReplicatedStorage:FindFirstChild("Prefabs")
	local folder: Folder
	if existing ~= nil and existing:IsA("Folder") then
		folder = existing
	else
		folder = Instance.new("Folder")
		folder.Name = "Prefabs"
		folder.Parent = ReplicatedStorage
	end

	if folder:FindFirstChild("ShardModel") == nil then
		local template = ShardPrefabBuilder.BuildShardModel("shard_garuda_01")
		if template.PrimaryPart ~= nil then
			template.PrimaryPart.Anchored = true
		end
		template.Parent = folder
	end

	return folder
end

return ShardPrefabBuilder
