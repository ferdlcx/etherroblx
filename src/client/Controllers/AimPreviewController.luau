--!strict
-- Pooled Clean HxH Natural Adventure ground aim indicator (Line / Wall / Dash) rendered smoothly on terrain without interfering with aim raycasts.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ItemCatalog = require(Shared:WaitForChild("ItemCatalog"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

export type Element = ItemTypes.Element
export type AimPreviewKind = "Line" | "Wall" | "Dash"

export type AimProfile = {
	SkillId: string,
	Kind: AimPreviewKind,
	Element: Element,
	Range: number,
	Radius: number,
	WallWidth: number,
	WallHeight: number,
	WallDepth: number,
}

type RingPool = {
	Segments: { Part },
	FillDisc: Part,
}

type ChevronPair = {
	Left: Part,
	Right: Part,
}

local PREVIEW_FOLDER_NAME = "AetherAimPreview"
local HIDDEN_CFRAME = CFrame.new(0, -10000, 0)
local GROUND_LIFT = 0.12
local RING_SEGMENT_COUNT = 28
local LOCK_RING_SEGMENT_COUNT = 20
local CHEVRON_COUNT = 4
local CANCEL_COLOR = Color3.fromHex("#D94B5A")
local CANCEL_ACCENT = Color3.fromHex("#F29AA3")
local NATURAL_PARCHMENT = Color3.fromHex("#F5ECD7")
local NATURAL_GOLD = Color3.fromHex("#E5C158")

-- Client telegraph profiles synced with CTDatabase MVP stats (Line / Wall / Dash).
local SKILL_AIM_PROFILES: { [string]: AimProfile } = {
	ct_flame_01 = {
		SkillId = "ct_flame_01",
		Kind = "Line",
		Element = "PYRO",
		Range = 75,
		Radius = 3,
		WallWidth = 0,
		WallHeight = 0,
		WallDepth = 0,
	},
	ct_stone_wall_01 = {
		SkillId = "ct_stone_wall_01",
		Kind = "Wall",
		Element = "TERRA",
		Range = 45,
		Radius = 12,
		WallWidth = 12,
		WallHeight = 6.5,
		WallDepth = 2.6,
	},
	ct_gale_dash_01 = {
		SkillId = "ct_gale_dash_01",
		Kind = "Dash",
		Element = "AERO",
		Range = 30,
		Radius = 10,
		WallWidth = 0,
		WallHeight = 0,
		WallDepth = 0,
	},
}

local AimPreviewController = {}

local localPlayer = Players.LocalPlayer
local previewFolder: Folder? = nil

-- Pooled hologram primitives (allocated once, reused forever with zero leaks).
local primaryRingPool: RingPool? = nil
local secondaryRingPool: RingPool? = nil
local targetLockRingPool: RingPool? = nil
local targetLockTicks: { Part } = {}
local corridorFill: Part? = nil
local corridorLeftRail: Part? = nil
local corridorRightRail: Part? = nil
local corridorCenterRail: Part? = nil
local arrowLeftWing: Part? = nil
local arrowRightWing: Part? = nil
local chevronPairs: { ChevronPair } = {}
local wallBodyPart: Part? = nil
local wallSelectionBox: SelectionBox? = nil
local wallBaseEdges: { Part } = {}

local isInitialized = false
local isStarted = false
local isActive = false
local activeSlotIndex: number? = nil
local activeProfile: AimProfile? = nil
local activePrimaryColor = NATURAL_GOLD
local activeAccentColor = NATURAL_PARCHMENT
local currentTargetPosition: Vector3? = nil
local smoothedTargetPosition: Vector3? = nil
local currentIsCancelling = false
local lockedTargetModel: Model? = nil
local lockedTargetSnapPos: Vector3? = nil
local smoothedLockedPos: Vector3? = nil
local lockPulseUntil = 0
local AIM_SMOOTH_SPEED = 42

local function isFiniteNumber(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function isFiniteVector3(vec: Vector3): boolean
	return isFiniteNumber(vec.X) and isFiniteNumber(vec.Y) and isFiniteNumber(vec.Z)
end

local function configurePreviewPart(part: Part, name: string, parent: Instance): Part
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.Locked = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = Enum.Material.SmoothPlastic
	part.Reflectance = 0
	part.Transparency = 1
	part.CFrame = HIDDEN_CFRAME
	part.Parent = parent
	return part
end

local function createRingPool(folder: Folder, prefix: string, segmentCount: number): RingPool
	local segments: { Part } = {}
	for i = 1, segmentCount do
		local seg = configurePreviewPart(Instance.new("Part"), `{prefix}_Seg_{i}`, folder)
		seg.Size = Vector3.new(1, 0.08, 0.14)
		table.insert(segments, seg)
	end

	local disc = configurePreviewPart(Instance.new("Part"), `{prefix}_Fill`, folder)
	disc.Shape = Enum.PartType.Cylinder
	disc.Material = Enum.Material.SmoothPlastic
	disc.Size = Vector3.new(0.04, 2, 2)

	return {
		Segments = segments,
		FillDisc = disc,
	}
end

local function ensurePoolAllocated(): Folder
	local existing = previewFolder
	if existing ~= nil and existing.Parent == Workspace then
		return existing
	end

	local stale = Workspace:FindFirstChild(PREVIEW_FOLDER_NAME)
	if stale ~= nil then
		stale:Destroy()
	end

	local folder = Instance.new("Folder")
	folder.Name = PREVIEW_FOLDER_NAME
	folder.Parent = Workspace
	previewFolder = folder

	primaryRingPool = createRingPool(folder, "PrimaryRing", RING_SEGMENT_COUNT)
	secondaryRingPool = createRingPool(folder, "SecondaryRing", RING_SEGMENT_COUNT)
	targetLockRingPool = createRingPool(folder, "TargetLockRing", LOCK_RING_SEGMENT_COUNT)

	table.clear(targetLockTicks)
	for i = 1, 4 do
		local tick = configurePreviewPart(Instance.new("Part"), `TargetLockTick_{i}`, folder)
		tick.Size = Vector3.new(0.14, 0.08, 0.65)
		table.insert(targetLockTicks, tick)
	end

	local fill = configurePreviewPart(Instance.new("Part"), "CorridorFill", folder)
	fill.Material = Enum.Material.SmoothPlastic
	corridorFill = fill

	corridorLeftRail = configurePreviewPart(Instance.new("Part"), "CorridorLeftRail", folder)
	corridorRightRail = configurePreviewPart(Instance.new("Part"), "CorridorRightRail", folder)
	corridorCenterRail = configurePreviewPart(Instance.new("Part"), "CorridorCenterRail", folder)
	arrowLeftWing = configurePreviewPart(Instance.new("Part"), "ArrowLeftWing", folder)
	arrowRightWing = configurePreviewPart(Instance.new("Part"), "ArrowRightWing", folder)

	table.clear(chevronPairs)
	for i = 1, CHEVRON_COUNT do
		local left = configurePreviewPart(Instance.new("Part"), `Chevron_{i}_L`, folder)
		local right = configurePreviewPart(Instance.new("Part"), `Chevron_{i}_R`, folder)
		table.insert(chevronPairs, { Left = left, Right = right })
	end

	local wallBody = configurePreviewPart(Instance.new("Part"), "WallSilhouetteBody", folder)
	wallBody.Material = Enum.Material.SmoothPlastic
	wallBodyPart = wallBody

	local selBox = Instance.new("SelectionBox")
	selBox.Name = "WallSilhouetteWireframe"
	selBox.Adornee = wallBody
	selBox.LineThickness = 0.04
	selBox.Transparency = 0.28
	selBox.SurfaceTransparency = 0.9
	selBox.Visible = false
	selBox.Parent = folder
	wallSelectionBox = selBox

	table.clear(wallBaseEdges)
	for i = 1, 4 do
		local edge = configurePreviewPart(Instance.new("Part"), `WallBaseEdge_{i}`, folder)
		table.insert(wallBaseEdges, edge)
	end

	return folder
end

local function hidePart(part: Part?)
	if part ~= nil then
		part.Transparency = 1
		part.CFrame = HIDDEN_CFRAME
	end
end

local function hideRing(pool: RingPool?)
	if pool == nil then
		return
	end
	for _, seg in pool.Segments do
		seg.Transparency = 1
		seg.CFrame = HIDDEN_CFRAME
	end
	pool.FillDisc.Transparency = 1
	pool.FillDisc.CFrame = HIDDEN_CFRAME
end

local function hideCorridorParts()
	hidePart(corridorFill)
	hidePart(corridorLeftRail)
	hidePart(corridorRightRail)
	hidePart(corridorCenterRail)
	hidePart(arrowLeftWing)
	hidePart(arrowRightWing)
	for _, pair in chevronPairs do
		hidePart(pair.Left)
		hidePart(pair.Right)
	end
end

local function hideWallParts()
	hidePart(wallBodyPart)
	if wallSelectionBox ~= nil then
		wallSelectionBox.Visible = false
	end
	for _, edge in wallBaseEdges do
		hidePart(edge)
	end
end

local function hideTargetLockParts()
	hideRing(targetLockRingPool)
	for _, tick in targetLockTicks do
		hidePart(tick)
	end
end

local function hideSkillTelegraphParts()
	hideRing(primaryRingPool)
	hideRing(secondaryRingPool)
	hideCorridorParts()
	hideWallParts()
end

local function hideAllParts()
	hideSkillTelegraphParts()
	hideTargetLockParts()
end

local function getCharacterRoot(): (Model?, BasePart?)
	local character = localPlayer.Character
	if character == nil then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or rootPart == nil or not rootPart:IsA("BasePart") then
		return nil, nil
	end
	return character, rootPart
end

local function buildGroundRaycastParams(character: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclusions: { Instance } = { character }
	local effectsFolder = Workspace:FindFirstChild("AetherCombatEffects")
	if effectsFolder ~= nil then
		table.insert(exclusions, effectsFolder)
	end
	if previewFolder ~= nil then
		table.insert(exclusions, previewFolder)
	end
	params.FilterDescendantsInstances = exclusions
	params.IgnoreWater = true
	return params
end

function AimPreviewController:SampleGroundY(worldPos: Vector3, fallbackY: number): number
	local character = localPlayer.Character
	if character == nil then
		return fallbackY
	end
	local params = buildGroundRaycastParams(character)
	local hit = Workspace:Raycast(
		Vector3.new(worldPos.X, worldPos.Y + 24, worldPos.Z),
		Vector3.new(0, -56, 0),
		params
	)
	if hit ~= nil and isFiniteNumber(hit.Position.Y) then
		return hit.Position.Y + GROUND_LIFT
	end
	return fallbackY
end

local function renderRing(
	pool: RingPool?,
	center: Vector3,
	radius: number,
	rimColor: Color3,
	fillColor: Color3,
	rimThickness: number,
	rimTransparency: number,
	fillTransparency: number
)
	if pool == nil then
		return
	end
	local safeRadius = math.max(1, radius)
	local segCount = #pool.Segments
	local angleStep = (math.pi * 2) / segCount
	local chordLength = (2 * safeRadius * math.sin(angleStep * 0.5)) + 0.08

	for i, seg in pool.Segments do
		local angle = (i - 0.5) * angleStep
		local offsetX = math.cos(angle) * safeRadius
		local offsetZ = math.sin(angle) * safeRadius
		local segPos = Vector3.new(center.X + offsetX, center.Y, center.Z + offsetZ)
		-- Tangent along the circle circumference so segments form a crisp continuous neon ring.
		local tangent = Vector3.new(-math.sin(angle), 0, math.cos(angle))
		seg.Size = Vector3.new(rimThickness, 0.07, chordLength)
		seg.Color = rimColor
		seg.Transparency = rimTransparency
		seg.CFrame = CFrame.lookAt(segPos, segPos + tangent)
	end

	local disc = pool.FillDisc
	disc.Size = Vector3.new(0.03, safeRadius * 2, safeRadius * 2)
	disc.Color = fillColor
	disc.Transparency = fillTransparency
	disc.CFrame = CFrame.new(center.X, center.Y - 0.03, center.Z) * CFrame.Angles(0, 0, math.pi * 0.5)
end

local function renderCorridorArrow(
	originGround: Vector3,
	flatDir: Vector3,
	length: number,
	width: number,
	primaryColor: Color3,
	accentColor: Color3,
	now: number
)
	local safeLen = math.max(3, length)
	local safeWidth = math.max(1.5, width)
	local halfWidth = safeWidth * 0.5
	local endPos = originGround + (flatDir * safeLen)
	local midPos = originGround + (flatDir * (safeLen * 0.5))
	local baseCF = CFrame.lookAt(midPos, endPos)
	local rightVec = baseCF.RightVector

	if corridorFill ~= nil then
		corridorFill.Size = Vector3.new(safeWidth, 0.04, safeLen)
		corridorFill.Color = primaryColor
		corridorFill.Transparency = 0.8
		corridorFill.CFrame = baseCF * CFrame.new(0, -0.02, 0)
	end

	if corridorLeftRail ~= nil then
		corridorLeftRail.Size = Vector3.new(0.15, 0.07, safeLen)
		corridorLeftRail.Color = accentColor
		corridorLeftRail.Transparency = 0.28
		corridorLeftRail.CFrame = CFrame.lookAt(midPos - (rightVec * halfWidth), endPos - (rightVec * halfWidth))
	end

	if corridorRightRail ~= nil then
		corridorRightRail.Size = Vector3.new(0.15, 0.07, safeLen)
		corridorRightRail.Color = accentColor
		corridorRightRail.Transparency = 0.28
		corridorRightRail.CFrame = CFrame.lookAt(midPos + (rightVec * halfWidth), endPos + (rightVec * halfWidth))
	end

	if corridorCenterRail ~= nil then
		corridorCenterRail.Size = Vector3.new(0.08, 0.05, safeLen)
		corridorCenterRail.Color = primaryColor
		corridorCenterRail.Transparency = 0.58
		corridorCenterRail.CFrame = baseCF
	end

	-- Clean directional pointer wings at the tip.
	local wingLen = math.clamp(safeWidth * 0.56, 1.8, 3.6)
	local tipCF = CFrame.lookAt(endPos, endPos + flatDir)
	if arrowLeftWing ~= nil then
		arrowLeftWing.Size = Vector3.new(0.18, 0.08, wingLen)
		arrowLeftWing.Color = accentColor
		arrowLeftWing.Transparency = 0.18
		arrowLeftWing.CFrame = tipCF
			* CFrame.new(-wingLen * 0.34, 0.02, wingLen * 0.34)
			* CFrame.Angles(0, math.rad(45), 0)
	end
	if arrowRightWing ~= nil then
		arrowRightWing.Size = Vector3.new(0.18, 0.08, wingLen)
		arrowRightWing.Color = accentColor
		arrowRightWing.Transparency = 0.18
		arrowRightWing.CFrame = tipCF
			* CFrame.new(wingLen * 0.34, 0.02, wingLen * 0.34)
			* CFrame.Angles(0, math.rad(-45), 0)
	end

	-- Gentle natural wind-guide markers flowing along the ground path.
	local chevWingLen = math.clamp(safeWidth * 0.4, 1.2, 2.2)
	local scrollSpeed = 0.48
	local usableLen = math.max(1, safeLen - wingLen - 1.5)
	for i, pair in chevronPairs do
		local phase = ((now * scrollSpeed) + ((i - 1) / CHEVRON_COUNT)) % 1
		local dist = 1.2 + (phase * usableLen)
		local alphaEdge = math.sin(phase * math.pi)
		local transparency = 1 - (0.56 * alphaEdge)
		local chevCF = CFrame.lookAt(originGround + (flatDir * dist), originGround + (flatDir * (dist + 1)))

		pair.Left.Size = Vector3.new(0.12, 0.07, chevWingLen)
		pair.Left.Color = accentColor
		pair.Left.Transparency = transparency
		pair.Left.CFrame = chevCF
			* CFrame.new(-chevWingLen * 0.34, 0.01, chevWingLen * 0.34)
			* CFrame.Angles(0, math.rad(45), 0)

		pair.Right.Size = Vector3.new(0.12, 0.07, chevWingLen)
		pair.Right.Color = accentColor
		pair.Right.Transparency = transparency
		pair.Right.CFrame = chevCF
			* CFrame.new(chevWingLen * 0.34, 0.01, chevWingLen * 0.34)
			* CFrame.Angles(0, math.rad(-45), 0)
	end
end

local function renderWallHologram(
	wallGroundPos: Vector3,
	flatDirFromCaster: Vector3,
	width: number,
	height: number,
	depth: number,
	primaryColor: Color3,
	accentColor: Color3,
	pulse: number
)
	-- Wall faces perpendicular to the caster-to-target vector (X = wall width, Z = wall depth).
	local wallCenter = Vector3.new(wallGroundPos.X, wallGroundPos.Y + (height * 0.5), wallGroundPos.Z)
	local wallCF = CFrame.lookAt(wallCenter, wallCenter + flatDirFromCaster)

	if wallBodyPart ~= nil then
		wallBodyPart.Size = Vector3.new(width, height, depth)
		wallBodyPart.Color = primaryColor
		wallBodyPart.Transparency = 0.72 - (0.05 * pulse)
		wallBodyPart.CFrame = wallCF
	end

	if wallSelectionBox ~= nil then
		wallSelectionBox.Color3 = accentColor
		wallSelectionBox.SurfaceColor3 = primaryColor
		wallSelectionBox.Transparency = 0.28
		wallSelectionBox.SurfaceTransparency = 0.9
		wallSelectionBox.Visible = true
	end

	-- Crisp neon ground perimeter rectangle under the wall silhouette.
	local groundCF = CFrame.lookAt(wallGroundPos, wallGroundPos + flatDirFromCaster)
	local halfW = width * 0.5
	local halfD = depth * 0.5
	local edgeConfigs = {
		{ Size = Vector3.new(width + 0.16, 0.08, 0.14), Offset = CFrame.new(0, 0, -halfD) },
		{ Size = Vector3.new(width + 0.16, 0.08, 0.14), Offset = CFrame.new(0, 0, halfD) },
		{ Size = Vector3.new(0.14, 0.08, depth + 0.16), Offset = CFrame.new(-halfW, 0, 0) },
		{ Size = Vector3.new(0.14, 0.08, depth + 0.16), Offset = CFrame.new(halfW, 0, 0) },
	}
	for i, cfg in edgeConfigs do
		local edge = wallBaseEdges[i]
		if edge ~= nil then
			edge.Size = cfg.Size
			edge.Color = accentColor
			edge.Transparency = 0.15
			edge.CFrame = groundCF * cfg.Offset
		end
	end
end

local function updateTargetLockRingFrame(dt: number, now: number)
	local model = lockedTargetModel
	local overridePos = lockedTargetSnapPos
	local targetRoot: BasePart? = nil

	if model ~= nil then
		local hum = model:FindFirstChildOfClass("Humanoid")
		local rootCandidate = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
		if
			model.Parent == nil
			or hum == nil
			or hum.Health <= 0
			or rootCandidate == nil
			or not rootCandidate:IsA("BasePart")
		then
			lockedTargetModel = nil
			lockedTargetSnapPos = nil
			smoothedLockedPos = nil
			hideTargetLockParts()
			return
		end
		targetRoot = rootCandidate
	end

	if targetRoot == nil and (overridePos == nil or not isFiniteVector3(overridePos)) then
		smoothedLockedPos = nil
		hideTargetLockParts()
		return
	end

	local _, casterRoot = getCharacterRoot()
	if casterRoot == nil then
		smoothedLockedPos = nil
		hideTargetLockParts()
		return
	end

	ensurePoolAllocated()

	local rawAnchor = if targetRoot ~= nil then targetRoot.Position else (overridePos :: Vector3)
	local groundY = AimPreviewController:SampleGroundY(rawAnchor, rawAnchor.Y - 2.8)
	local goalGround = Vector3.new(rawAnchor.X, groundY + 0.02, rawAnchor.Z)

	local prevPos = smoothedLockedPos
	local ringCenter: Vector3
	if prevPos == nil or not isFiniteVector3(prevPos) then
		ringCenter = goalGround
	else
		local safeDt = math.clamp(dt, 0, 0.1)
		local alpha = 1 - math.exp(-safeDt * (AIM_SMOOTH_SPEED * 1.25))
		ringCenter = prevPos:Lerp(goalGround, alpha)
	end
	smoothedLockedPos = ringCenter

	local footprint = if targetRoot ~= nil
		then math.max(targetRoot.Size.X, targetRoot.Size.Z)
		else 2.4
	local isPulsing = now < lockPulseUntil
	local isEngaged = (isActive and not currentIsCancelling) or isPulsing
	local breath = 0.09 * math.sin(now * 5.2)
	local pulseBoost = if isPulsing then 0.24 else 0
	local baseRadius = math.clamp(footprint * 0.95, 2.2, 4.8) + breath + pulseBoost

	local rimColor = if isActive and not currentIsCancelling
		then activePrimaryColor
		else NATURAL_GOLD
	local tickColor = if isActive and not currentIsCancelling
		then activeAccentColor
		else NATURAL_PARCHMENT
	local rimTrans = if isEngaged then 0.16 else 0.38
	local fillTrans = if isEngaged then 0.89 else 0.95

	renderRing(
		targetLockRingPool,
		ringCenter,
		baseRadius,
		rimColor,
		rimColor,
		if isEngaged then 0.13 else 0.09,
		rimTrans,
		fillTrans
	)

	local rotOffset = now * (if isEngaged then 1.35 else 0.65)
	local tickLen = if isEngaged then 0.72 else 0.54
	for i, tick in targetLockTicks do
		local angle = rotOffset + ((i - 1) * (math.pi * 0.5))
		local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local tickPos = ringCenter + (dir * (baseRadius + (tickLen * 0.35)))
		tick.Size = Vector3.new(0.13, 0.08, tickLen)
		tick.Color = tickColor
		tick.Transparency = if isEngaged then 0.12 else 0.34
		tick.CFrame = CFrame.lookAt(tickPos, ringCenter)
	end
end

local function updatePreviewFrame(dt: number)
	local now = os.clock()
	updateTargetLockRingFrame(dt, now)

	if not isActive then
		return
	end
	local profile = activeProfile
	local targetGoal = currentTargetPosition
	if profile == nil or targetGoal == nil or not isFiniteVector3(targetGoal) then
		hideSkillTelegraphParts()
		return
	end

	local prevSmoothed = smoothedTargetPosition
	local rawTarget: Vector3
	if prevSmoothed == nil or not isFiniteVector3(prevSmoothed) then
		rawTarget = targetGoal
	else
		local safeDt = math.clamp(dt, 0, 0.1)
		local alpha = 1 - math.exp(-safeDt * AIM_SMOOTH_SPEED)
		rawTarget = prevSmoothed:Lerp(targetGoal, alpha)
	end
	smoothedTargetPosition = rawTarget

	local _, rootPart = getCharacterRoot()
	if rootPart == nil then
		AimPreviewController:Hide()
		return
	end

	ensurePoolAllocated()

	local originPos = rootPart.Position
	local fallbackGroundY = originPos.Y - 2.8
	local originGroundY = AimPreviewController:SampleGroundY(originPos, fallbackGroundY)
	local originGround = Vector3.new(originPos.X, originGroundY, originPos.Z)

	local flatDelta = Vector3.new(rawTarget.X - originPos.X, 0, rawTarget.Z - originPos.Z)
	local flatDist = flatDelta.Magnitude
	local flatDir: Vector3
	if flatDist > 0.05 then
		flatDir = flatDelta.Unit
	else
		local look = rootPart.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		flatDir = if flatLook.Magnitude > 0.05 then flatLook.Unit else Vector3.new(0, 0, -1)
	end

	local pulse = 0.5 + (0.5 * math.sin(now * 6.0))
	local primaryColor = if currentIsCancelling then CANCEL_COLOR else activePrimaryColor
	local accentColor = if currentIsCancelling then CANCEL_ACCENT else activeAccentColor

	if profile.Kind == "Line" then
		hideRing(primaryRingPool)
		hideRing(secondaryRingPool)
		hideWallParts()

		local corridorWidth = math.max(2.4, profile.Radius * 1.45)
		renderCorridorArrow(originGround, flatDir, profile.Range, corridorWidth, primaryColor, accentColor, now)
	elseif profile.Kind == "Wall" then
		hideCorridorParts()

		-- Outer max cast range ring around the caster.
		renderRing(
			primaryRingPool,
			originGround,
			profile.Range,
			primaryColor,
			primaryColor,
			0.14,
			0.45,
			0.95
		)

		-- Clamp wall placement point within max cast range.
		local clampedDist = math.min(flatDist, profile.Range)
		local wallXZ = originPos + (flatDir * clampedDist)
		local wallGroundY = AimPreviewController:SampleGroundY(wallXZ, originGroundY)
		local wallGroundPos = Vector3.new(wallXZ.X, wallGroundY, wallXZ.Z)

		-- Subtle AOE slow radius ring around the wall placement point.
		renderRing(
			secondaryRingPool,
			wallGroundPos,
			profile.Radius,
			accentColor,
			primaryColor,
			0.11,
			0.52,
			0.91
		)

		renderWallHologram(
			wallGroundPos,
			flatDir,
			profile.WallWidth,
			profile.WallHeight,
			profile.WallDepth,
			primaryColor,
			accentColor,
			pulse
		)
	elseif profile.Kind == "Dash" then
		hideRing(primaryRingPool)
		hideWallParts()

		-- Dash path arrow + AOE impact ring at dash endpoint.
		local dashDist = profile.Range
		local endXZ = originPos + (flatDir * dashDist)
		local endGroundY = AimPreviewController:SampleGroundY(endXZ, originGroundY)
		local endGroundPos = Vector3.new(endXZ.X, endGroundY, endXZ.Z)

		renderCorridorArrow(originGround, flatDir, dashDist, 3.6, primaryColor, accentColor, now)
		renderRing(
			secondaryRingPool,
			endGroundPos,
			profile.Radius,
			accentColor,
			primaryColor,
			0.16,
			0.22 - (0.08 * pulse),
			0.84
		)
	end
end

function AimPreviewController:GetAimProfile(itemId: string, element: Element): AimProfile
	local preset = SKILL_AIM_PROFILES[itemId]
	if preset ~= nil then
		return preset
	end

	local entry = ItemCatalog.GetEntry(itemId)
	local delivery = if entry ~= nil and entry.Delivery ~= nil then entry.Delivery else "PROJ"
	local kind: AimPreviewKind = if delivery == "PROJ" then "Line" else "Wall"

	return {
		SkillId = itemId,
		Kind = kind,
		Element = element,
		Range = math.min(50, Config.Combat.MaxAimDistance),
		Radius = if kind == "Line" then 3 else 10,
		WallWidth = 10,
		WallHeight = 5.5,
		WallDepth = 2.4,
	}
end

function AimPreviewController:Show(slotIndex: number, itemId: string, element: Element)
	ensurePoolAllocated()
	local profile = self:GetAimProfile(itemId, element)
	local elementVisual = ItemCatalog.GetElementVisual(element)

	activeSlotIndex = slotIndex
	activeProfile = profile
	-- Blend elemental tint with warm parchment cream & Hunter gold for a clean natural aura indicator (non-neon).
	activePrimaryColor = elementVisual.Color:Lerp(NATURAL_GOLD, 0.25)
	activeAccentColor = elementVisual.AccentColor:Lerp(NATURAL_PARCHMENT, 0.42)
	smoothedTargetPosition = nil
	currentIsCancelling = false
	isActive = true
end

function AimPreviewController:Update(targetPosition: Vector3, isCancelling: boolean?)
	if not isActive or not isFiniteVector3(targetPosition) then
		return
	end
	currentTargetPosition = targetPosition
	if smoothedTargetPosition == nil then
		smoothedTargetPosition = targetPosition
	end
	currentIsCancelling = isCancelling == true
end

function AimPreviewController:Hide()
	isActive = false
	activeSlotIndex = nil
	activeProfile = nil
	currentTargetPosition = nil
	smoothedTargetPosition = nil
	currentIsCancelling = false
	hideSkillTelegraphParts()
end

function AimPreviewController:SetLockedTarget(targetModel: Model?, snapPosition: Vector3?)
	if targetModel == nil and snapPosition == nil then
		if lockedTargetModel ~= nil or lockedTargetSnapPos ~= nil then
			lockedTargetModel = nil
			lockedTargetSnapPos = nil
			smoothedLockedPos = nil
			hideTargetLockParts()
		end
		return
	end
	if targetModel ~= lockedTargetModel then
		smoothedLockedPos = nil
	end
	lockedTargetModel = targetModel
	lockedTargetSnapPos = if snapPosition ~= nil and isFiniteVector3(snapPosition) then snapPosition else nil
end

function AimPreviewController:PulseLockedTarget(targetModel: Model?)
	if targetModel ~= nil then
		if targetModel ~= lockedTargetModel then
			smoothedLockedPos = nil
		end
		lockedTargetModel = targetModel
	end
	if lockedTargetModel ~= nil or lockedTargetSnapPos ~= nil then
		lockPulseUntil = os.clock() + 0.28
	end
end

function AimPreviewController:GetLockedTarget(): Model?
	return lockedTargetModel
end

function AimPreviewController:IsActive(): boolean
	return isActive
end

function AimPreviewController:GetActiveSlot(): number?
	return activeSlotIndex
end

function AimPreviewController:GetCurrentTargetPosition(): Vector3?
	return currentTargetPosition
end

function AimPreviewController:Init(_controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true
	ensurePoolAllocated()
	hideAllParts()
end

function AimPreviewController:Start()
	if isStarted then
		return
	end
	isStarted = true

	localPlayer.CharacterRemoving:Connect(function()
		self:SetLockedTarget(nil, nil)
		self:Hide()
	end)

	RunService:BindToRenderStep(
		"AetherAimPreviewRender",
		Enum.RenderPriority.Camera.Value + 10,
		updatePreviewFrame
	)
end

return AimPreviewController
