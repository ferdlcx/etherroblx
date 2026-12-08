--!strict
-- Client-only Ambient Dark MMORPG combat animation hook (CastRelease / HitStart markers + procedural pose fallback), pooled skill VFX, and hit micro-feedback.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetRegistry = require(Shared:WaitForChild("AssetRegistry"))
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local ItemCatalog = require(Shared:WaitForChild("ItemCatalog"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

export type Element = ItemTypes.Element
export type SkillVFXKind = ItemTypes.SkillVFXKind
export type SkillVFXPayload = ItemTypes.SkillVFXPayload
export type AnimationMarkerName = "CastRelease" | "HitStart"

export type MarkerCallbacks = {
	OnCastRelease: (() -> ())?,
	OnHitStart: (() -> ())?,
}

type MarkerListener = (character: Model, skillId: string) -> ()
type PartShapeKind = "Block" | "Ball" | "Cylinder" | "Wedge"

type JointPoseMap = {
	RightArm: CFrame,
	LeftArm: CFrame,
	Torso: CFrame,
}

type CharacterRigJoints = {
	RightArm: Motor6D?,
	LeftArm: Motor6D?,
	Torso: Motor6D?,
}

type ActiveProjectileVFX = {
	CasterUserId: number,
	SkillId: string,
	StartPos: Vector3,
	EndPos: Vector3,
	Direction: Vector3,
	Speed: number,
	TotalDistance: number,
	Traveled: number,
	Radius: number,
	Elapsed: number,
	MaxLifetime: number,
	CorePart: BasePart,
	ShellPart: BasePart,
	OrbitRingPart: BasePart,
	CoreLight: PointLight,
	EmberEmitter: ParticleEmitter?,
	Cleaned: boolean,
}

type ActiveDuststormVortex = {
	Center: Vector3,
	Radius: number,
	StartedAt: number,
	Duration: number,
	BaseRingPart: BasePart,
	OuterSwirlPart: BasePart,
	InnerSiltPart: BasePart,
	AeroBladeA: BasePart,
	AeroBladeB: BasePart,
	DustCloudEmitter: ParticleEmitter?,
	WindGritEmitter: ParticleEmitter?,
	EmittingStopped: boolean,
	Cleaned: boolean,
}

type TargetHealthTracker = {
	LastHealth: number,
	LastFlashAt: number,
	Connections: { RBXScriptConnection },
}

local PALETTE = {
	ObsidianDark = Color3.fromHex("#12151E"),
	CharcoalRock = Color3.fromHex("#221D19"),
	BasaltSlab = Color3.fromHex("#302822"),
	ScorchedAsh = Color3.fromHex("#1A1110"),
	PyroCore = Color3.fromHex("#FFD17A"),
	PyroNeon = Color3.fromHex("#FF5A1F"),
	PyroCrimson = Color3.fromHex("#FF2214"),
	PyroDeepEmber = Color3.fromHex("#6E1208"),
	TerraGoldNeon = Color3.fromHex("#E6B450"),
	TerraOchre = Color3.fromHex("#C89B54"),
	TerraDust = Color3.fromHex("#735A3D"),
	AeroCyanNeon = Color3.fromHex("#52F2C8"),
	AeroIceWhite = Color3.fromHex("#E8FFFF"),
	AeroDeepTeal = Color3.fromHex("#00A8CC"),
	DuststormSilt = Color3.fromHex("#3B2D1F"),
	DuststormSand = Color3.fromHex("#9E7B4F"),
	HitFlashFill = Color3.fromHex("#FFF3DF"),
}

local SERVER_PLACEHOLDER_NAMES: { [string]: boolean } = {
	FlameProjectileServer = true,
	FlameImpactBurst = true,
	GaleDashTrail = true,
	StoneWallBarrier = true,
	DuststormZone = true,
}

local CombatVFXController = {}

local localPlayer = Players.LocalPlayer
local replicateSkillVFXRemote: RemoteEvent? = nil

local vfxRootFolder: Folder? = nil
local activeFolder: Folder? = nil
local parkedPoolFolder: Folder? = nil

local partPools: { [PartShapeKind]: { BasePart } } = {
	Block = {},
	Ball = {},
	Cylinder = {},
	Wedge = {},
}
local totalPooledParts = 0
local activeEmitterCount = 0

local markerListeners: { [AnimationMarkerName]: { MarkerListener } } = {
	CastRelease = {},
	HitStart = {},
}

local baseC0ByMotor: { [Motor6D]: CFrame } = {}
local activePoseTokenByCharacter: { [Model]: number } = {}
local cachedTracksByAnimator: { [Animator]: { [string]: AnimationTrack } } = {}

local activeProjectiles: { ActiveProjectileVFX } = {}
local activeVortices: { ActiveDuststormVortex } = {}
local trackedHumanoids: { [Humanoid]: TargetHealthTracker } = {}

local cameraShakeTrauma = 0
local cameraShakeSeed = 0
local lastAppliedCameraOffset = Vector3.zero
local lastLocalSkillCastAt = 0

local isInitialized = false
local isStarted = false

local function isFiniteNumber(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function isFiniteVector3(vec: Vector3): boolean
	return isFiniteNumber(vec.X) and isFiniteNumber(vec.Y) and isFiniteNumber(vec.Z)
end

local function isUsableAssetId(assetId: string?): boolean
	return type(assetId) == "string" and assetId ~= "" and assetId ~= AssetRegistry.Placeholder
end

local function safeUnit(vec: Vector3, fallback: Vector3): Vector3
	if isFiniteVector3(vec) and vec.Magnitude > 0.001 then
		return vec.Unit
	end
	return fallback
end

local function ensureVFXFolders(): (Folder, Folder)
	local root = vfxRootFolder
	if root == nil or root.Parent ~= Workspace then
		local existing = Workspace:FindFirstChild("AetherClientVFX")
		if existing ~= nil and existing:IsA("Folder") then
			root = existing
		else
			local created = Instance.new("Folder")
			created.Name = "AetherClientVFX"
			created.Parent = Workspace
			root = created
		end
		vfxRootFolder = root
	end

	local live = activeFolder
	if live == nil or live.Parent ~= root then
		local existingLive = (root :: Folder):FindFirstChild("Active")
		if existingLive ~= nil and existingLive:IsA("Folder") then
			live = existingLive
		else
			local createdLive = Instance.new("Folder")
			createdLive.Name = "Active"
			createdLive.Parent = root
			live = createdLive
		end
		activeFolder = live
	end

	local parked = parkedPoolFolder
	if parked == nil or parked.Parent ~= root then
		local existingPool = (root :: Folder):FindFirstChild("Pool")
		if existingPool ~= nil and existingPool:IsA("Folder") then
			parked = existingPool
		else
			local createdPool = Instance.new("Folder")
			createdPool.Name = "Pool"
			createdPool.Parent = root
			parked = createdPool
		end
		parkedPoolFolder = parked
	end

	return live :: Folder, parked :: Folder
end

local function acquirePart(shapeKind: PartShapeKind, name: string): BasePart
	local liveFolder, _ = ensureVFXFolders()
	local bucket = partPools[shapeKind]
	local part: BasePart? = nil

	while #bucket > 0 do
		local candidate = table.remove(bucket)
		totalPooledParts = math.max(0, totalPooledParts - 1)
		if candidate ~= nil then
			part = candidate
			break
		end
	end

	if part == nil then
		if shapeKind == "Wedge" then
			local wedge = Instance.new("WedgePart")
			part = wedge
		else
			local stdPart = Instance.new("Part")
			if shapeKind == "Ball" then
				stdPart.Shape = Enum.PartType.Ball
			elseif shapeKind == "Cylinder" then
				stdPart.Shape = Enum.PartType.Cylinder
			else
				stdPart.Shape = Enum.PartType.Block
			end
			part = stdPart
		end
	end

	local resolved = part :: BasePart
	resolved.Name = name
	resolved.Anchored = true
	resolved.CanCollide = false
	resolved.CanQuery = false
	resolved.CanTouch = false
	resolved.CastShadow = false
	resolved.Massless = true
	resolved.Transparency = 0
	resolved.Reflectance = 0
	resolved.Material = Enum.Material.SmoothPlastic
	resolved.Color = PALETTE.ObsidianDark
	resolved.Size = Vector3.one
	resolved.AssemblyLinearVelocity = Vector3.zero
	resolved.AssemblyAngularVelocity = Vector3.zero
	resolved:SetAttribute("PoolShapeKind", shapeKind)
	resolved.Parent = liveFolder
	return resolved
end

local function unregisterEmitterBudget(count: number)
	if count > 0 then
		activeEmitterCount = math.max(0, activeEmitterCount - count)
	end
end

local function releasePart(part: BasePart)
	if part.Parent == nil then
		return
	end

	local freedEmitters = 0
	for _, child in part:GetDescendants() do
		if child:IsA("ParticleEmitter") then
			if child:GetAttribute("CountsTowardBudget") == true then
				child:SetAttribute("CountsTowardBudget", false)
				freedEmitters += 1
			end
			child.Enabled = false
		end
	end
	unregisterEmitterBudget(freedEmitters)
	part:ClearAllChildren()

	local _, parkedFolder = ensureVFXFolders()
	local shapeAttr = part:GetAttribute("PoolShapeKind")
	local shapeKind: PartShapeKind = if shapeAttr == "Ball"
			or shapeAttr == "Cylinder"
			or shapeAttr == "Wedge"
		then (shapeAttr :: PartShapeKind)
		else "Block"

	if totalPooledParts < Config.VFX.MaxPooledParts then
		part.Transparency = 1
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CFrame = CFrame.new(0, -4096, 0)
		part.Parent = parkedFolder
		table.insert(partPools[shapeKind], part)
		totalPooledParts += 1
	else
		part:Destroy()
	end
end

local function tryCreateBudgetedEmitter(parent: Instance, continuous: boolean, textureAssetId: string?): ParticleEmitter?
	if continuous and activeEmitterCount >= Config.VFX.MaxActiveEmitters then
		return nil
	end
	if not continuous and activeEmitterCount >= (Config.VFX.MaxActiveEmitters + 8) then
		return nil
	end

	local emitter = Instance.new("ParticleEmitter")
	emitter.Enabled = continuous
	emitter.LightInfluence = 0.15
	emitter.LightEmission = 0.75
	if isUsableAssetId(textureAssetId) then
		emitter.Texture = textureAssetId :: string
	end

	if continuous then
		emitter:SetAttribute("CountsTowardBudget", true)
		activeEmitterCount += 1
	end

	emitter.Parent = parent
	return emitter
end

local function tryPlayRegisteredSound(soundKey: string, worldPosition: Vector3, volume: number, playbackSpeed: number)
	local soundsTable = AssetRegistry.Sounds :: { [string]: string? }
	local assetId = soundsTable[soundKey]
	if assetId == nil or not isUsableAssetId(assetId) then
		return
	end

	local anchor = acquirePart("Block", "SFXAnchor")
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Position = worldPosition

	local sound = Instance.new("Sound")
	sound.SoundId = assetId
	sound.Volume = volume
	sound.PlaybackSpeed = playbackSpeed
	sound.RollOffMaxDistance = 110
	sound.RollOffMinDistance = 8
	sound.Parent = anchor
	sound:Play()

	task.delay(2.5, function()
		releasePart(anchor)
	end)
end

local function isWithinRenderDistance(position: Vector3): boolean
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return true
	end
	return (camera.CFrame.Position - position).Magnitude <= Config.VFX.MaxRenderDistance
end

-- ============================================================================
-- HIT MICRO-FEEDBACK: SAFE BOUNDED CAMERA SHAKE & TARGET HIT-FLASH
-- ============================================================================

function CombatVFXController:AddCameraShake(intensity: number, worldOrigin: Vector3?)
	if not isFiniteNumber(intensity) or intensity <= 0 then
		return
	end

	local attenuation = 1
	if worldOrigin ~= nil then
		local character = localPlayer.Character
		local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
		local listenerPos: Vector3? = nil
		if root ~= nil and root:IsA("BasePart") then
			listenerPos = root.Position
		elseif Workspace.CurrentCamera ~= nil then
			listenerPos = Workspace.CurrentCamera.CFrame.Position
		end

		if listenerPos ~= nil then
			local maxDist = Config.VFX.CameraShakeMaxDistance
			local dist = (listenerPos - worldOrigin).Magnitude
			if dist >= maxDist then
				return
			end
			attenuation = 1 - math.clamp(dist / maxDist, 0, 1)
			attenuation *= attenuation
		end
	end

	local added = math.clamp(intensity * attenuation, 0, 1)
	cameraShakeTrauma = math.clamp(cameraShakeTrauma + added, 0, 1)
end

local function stepCameraShake(dt: number)
	local character = localPlayer.Character
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil

	if cameraShakeTrauma <= 0.001 then
		cameraShakeTrauma = 0
		if humanoid ~= nil and lastAppliedCameraOffset.Magnitude > 0.0001 then
			humanoid.CameraOffset = humanoid.CameraOffset - lastAppliedCameraOffset
		end
		lastAppliedCameraOffset = Vector3.zero
		return
	end

	cameraShakeSeed += dt * 44
	local maxAmplitude = Config.VFX.MaxCameraShakeStuds
	local shakePower = cameraShakeTrauma * cameraShakeTrauma
	local amplitude = math.clamp(maxAmplitude * shakePower, 0, maxAmplitude)

	local offsetX = (math.sin(cameraShakeSeed * 1.7) + (0.45 * math.cos(cameraShakeSeed * 3.1))) * 0.65 * amplitude
	local offsetY = (math.cos(cameraShakeSeed * 2.3) + (0.4 * math.sin(cameraShakeSeed * 3.9))) * 0.65 * amplitude
	local offsetZ = math.sin(cameraShakeSeed * 1.3) * 0.25 * amplitude
	local nextOffset = Vector3.new(
		math.clamp(offsetX, -maxAmplitude, maxAmplitude),
		math.clamp(offsetY, -maxAmplitude, maxAmplitude),
		math.clamp(offsetZ, -maxAmplitude, maxAmplitude)
	)

	if humanoid ~= nil and humanoid.Health > 0 then
		local baseOffset = humanoid.CameraOffset - lastAppliedCameraOffset
		humanoid.CameraOffset = baseOffset + nextOffset
		lastAppliedCameraOffset = nextOffset
	else
		lastAppliedCameraOffset = Vector3.zero
	end

	cameraShakeTrauma = math.max(0, cameraShakeTrauma - (dt * Config.VFX.CameraShakeDecayPerSecond))
end

local function resolveTargetElementAccent(targetModel: Model): Color3
	local activeElements = targetModel:GetAttribute("ActiveElements")
	if type(activeElements) == "string" and activeElements ~= "" then
		local commaIndex = string.find(activeElements, ",")
		local primary = if commaIndex ~= nil
			then string.sub(activeElements, 1, commaIndex - 1)
			else activeElements
		local visual = ItemCatalog.GetElementVisual(primary :: Element)
		return visual.AccentColor
	end
	return PALETTE.PyroCore
end

function CombatVFXController:TriggerTargetHitFlash(targetModel: Model, accentOverride: Color3?)
	if targetModel.Parent == nil then
		return
	end

	local root = targetModel.PrimaryPart or targetModel:FindFirstChild("HumanoidRootPart") or targetModel:FindFirstChild("Torso")
	if root ~= nil and root:IsA("BasePart") and not isWithinRenderDistance(root.Position) then
		return
	end

	local highlight: Highlight
	local existing = targetModel:FindFirstChild("AetherHitFlash")
	if existing ~= nil and existing:IsA("Highlight") then
		highlight = existing
	else
		local created = Instance.new("Highlight")
		created.Name = "AetherHitFlash"
		-- Occluded mode guarantees hit-flashes never reveal targets through walls in Contested PvP.
		created.DepthMode = Enum.HighlightDepthMode.Occluded
		created.Adornee = targetModel
		created.Parent = targetModel
		highlight = created
	end

	local outlineColor = accentOverride or resolveTargetElementAccent(targetModel)
	highlight.Enabled = true
	highlight.FillColor = PALETTE.HitFlashFill
	highlight.OutlineColor = outlineColor
	highlight.FillTransparency = 0.34
	highlight.OutlineTransparency = 0.12

	local fadeTween = TweenService:Create(
		highlight,
		TweenInfo.new(Config.VFX.HitFlashDurationSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			FillTransparency = 1,
			OutlineTransparency = 1,
		}
	)
	fadeTween:Play()
end

local function bindTargetHealthMicroFeedback(model: Model)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or trackedHumanoids[humanoid] ~= nil then
		return
	end

	local tracker: TargetHealthTracker = {
		LastHealth = humanoid.Health,
		LastFlashAt = 0,
		Connections = {},
	}
	trackedHumanoids[humanoid] = tracker

	local healthConn = humanoid.HealthChanged:Connect(function(newHealth: number)
		local previous = tracker.LastHealth
		tracker.LastHealth = newHealth

		if newHealth < (previous - 0.1) then
			local now = os.clock()
			if (now - tracker.LastFlashAt) >= Config.VFX.HitFlashThrottleSeconds then
				tracker.LastFlashAt = now
				CombatVFXController:TriggerTargetHitFlash(model, nil)
			end

			local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
			local hitPos = if root ~= nil and root:IsA("BasePart") then root.Position else nil

			if localPlayer.Character == model then
				-- Crisp micro-shake when the local player takes damage.
				CombatVFXController:AddCameraShake(0.34, nil)
			elseif (now - lastLocalSkillCastAt) <= 3.5 and hitPos ~= nil then
				-- Light tactile confirmation when a target takes damage right after local player's cast.
				CombatVFXController:AddCameraShake(0.22, hitPos)
			end
		end
	end)
	table.insert(tracker.Connections, healthConn)

	local destroyConn = humanoid.Destroying:Connect(function()
		local entry = trackedHumanoids[humanoid]
		if entry ~= nil then
			for _, conn in entry.Connections do
				conn:Disconnect()
			end
			trackedHumanoids[humanoid] = nil
		end
	end)
	table.insert(tracker.Connections, destroyConn)
end

-- ============================================================================
-- CHARACTER ANIMATION HOOK + CastRelease / HitStart MARKERS & PROCEDURAL POSE
-- ============================================================================

local function emitAnimationMarker(markerName: AnimationMarkerName, character: Model, skillId: string)
	local bucket = markerListeners[markerName]
	for _, listener in bucket do
		task.spawn(listener, character, skillId)
	end
end

function CombatVFXController:OnAnimationMarker(
	markerName: AnimationMarkerName,
	listener: MarkerListener
): () -> ()
	local bucket = markerListeners[markerName]
	table.insert(bucket, listener)
	return function()
		local index = table.find(bucket, listener)
		if index ~= nil then
			table.remove(bucket, index)
		end
	end
end

local function cacheMotorBaseC0(motor: Motor6D): CFrame
	local cached = baseC0ByMotor[motor]
	if cached ~= nil then
		return cached
	end

	local initial = motor.C0
	baseC0ByMotor[motor] = initial
	motor.Destroying:Connect(function()
		baseC0ByMotor[motor] = nil
	end)
	return initial
end

local function resolveCharacterRigJoints(character: Model): CharacterRigJoints
	local rightShoulder = character:FindFirstChild("RightShoulder", true)
	if rightShoulder == nil or not rightShoulder:IsA("Motor6D") then
		rightShoulder = character:FindFirstChild("Right Shoulder", true)
	end

	local leftShoulder = character:FindFirstChild("LeftShoulder", true)
	if leftShoulder == nil or not leftShoulder:IsA("Motor6D") then
		leftShoulder = character:FindFirstChild("Left Shoulder", true)
	end

	local torsoJoint = character:FindFirstChild("Waist", true)
	if torsoJoint == nil or not torsoJoint:IsA("Motor6D") then
		torsoJoint = character:FindFirstChild("RootJoint", true)
	end
	if torsoJoint == nil or not torsoJoint:IsA("Motor6D") then
		torsoJoint = character:FindFirstChild("Root", true)
	end

	return {
		RightArm = if rightShoulder ~= nil and rightShoulder:IsA("Motor6D") then rightShoulder else nil,
		LeftArm = if leftShoulder ~= nil and leftShoulder:IsA("Motor6D") then leftShoulder else nil,
		Torso = if torsoJoint ~= nil and torsoJoint:IsA("Motor6D") then torsoJoint else nil,
	}
end

local function applyBlendedJointOffsets(joints: CharacterRigJoints, offsets: JointPoseMap, alpha: number)
	local clamped = math.clamp(alpha, 0, 1)
	if joints.RightArm ~= nil then
		local base = cacheMotorBaseC0(joints.RightArm)
		joints.RightArm.C0 = base * CFrame.identity:Lerp(offsets.RightArm, clamped)
	end
	if joints.LeftArm ~= nil then
		local base = cacheMotorBaseC0(joints.LeftArm)
		joints.LeftArm.C0 = base * CFrame.identity:Lerp(offsets.LeftArm, clamped)
	end
	if joints.Torso ~= nil then
		local base = cacheMotorBaseC0(joints.Torso)
		joints.Torso.C0 = base * CFrame.identity:Lerp(offsets.Torso, clamped)
	end
end

local function restoreBaseRigPose(joints: CharacterRigJoints)
	if joints.RightArm ~= nil and baseC0ByMotor[joints.RightArm] ~= nil then
		joints.RightArm.C0 = baseC0ByMotor[joints.RightArm]
	end
	if joints.LeftArm ~= nil and baseC0ByMotor[joints.LeftArm] ~= nil then
		joints.LeftArm.C0 = baseC0ByMotor[joints.LeftArm]
	end
	if joints.Torso ~= nil and baseC0ByMotor[joints.Torso] ~= nil then
		joints.Torso.C0 = baseC0ByMotor[joints.Torso]
	end
end

local function runProceduralFallbackCastPose(
	character: Model,
	skillId: string,
	callbacks: MarkerCallbacks?
)
	local nextToken = (activePoseTokenByCharacter[character] or 0) + 1
	activePoseTokenByCharacter[character] = nextToken

	local joints = resolveCharacterRigJoints(character)
	if joints.RightArm ~= nil then
		cacheMotorBaseC0(joints.RightArm)
	end
	if joints.LeftArm ~= nil then
		cacheMotorBaseC0(joints.LeftArm)
	end
	if joints.Torso ~= nil then
		cacheMotorBaseC0(joints.Torso)
	end

	local windupPose: JointPoseMap
	local releasePose: JointPoseMap
	local windupDuration: number
	local firesCastRelease = true
	local firesHitStart = false

	if skillId == "ct_stone_wall_01" then
		windupDuration = Config.VFX.SlamWindupSeconds
		firesCastRelease = true
		firesHitStart = true
		windupPose = {
			RightArm = CFrame.new(0, 0.15, 0) * CFrame.Angles(math.rad(125), 0, math.rad(14)),
			LeftArm = CFrame.new(0, 0.15, 0) * CFrame.Angles(math.rad(125), 0, math.rad(-14)),
			Torso = CFrame.Angles(math.rad(10), 0, 0),
		}
		releasePose = {
			RightArm = CFrame.new(0, -0.12, -0.18) * CFrame.Angles(math.rad(42), 0, math.rad(-10)),
			LeftArm = CFrame.new(0, -0.12, -0.18) * CFrame.Angles(math.rad(42), 0, math.rad(10)),
			Torso = CFrame.new(0, -0.18, 0) * CFrame.Angles(math.rad(-20), 0, 0),
		}
	elseif skillId == "ct_gale_dash_01" then
		windupDuration = Config.VFX.DashMarkerDelaySeconds
		firesCastRelease = true
		firesHitStart = true
		windupPose = {
			RightArm = CFrame.Angles(math.rad(-20), 0, math.rad(16)),
			LeftArm = CFrame.Angles(math.rad(-20), 0, math.rad(-16)),
			Torso = CFrame.Angles(math.rad(-12), 0, 0),
		}
		releasePose = {
			RightArm = CFrame.new(0, 0, 0.15) * CFrame.Angles(math.rad(-48), 0, math.rad(26)),
			LeftArm = CFrame.new(0, 0, 0.15) * CFrame.Angles(math.rad(-48), 0, math.rad(-26)),
			Torso = CFrame.new(0, -0.1, -0.15) * CFrame.Angles(math.rad(-26), 0, 0),
		}
	else
		-- Default projectile / ct_flame_01 cast recoil sequence.
		windupDuration = Config.VFX.CastWindupSeconds
		firesCastRelease = true
		firesHitStart = false
		windupPose = {
			RightArm = CFrame.new(0, 0.05, 0.14) * CFrame.Angles(math.rad(52), math.rad(-20), math.rad(12)),
			LeftArm = CFrame.Angles(math.rad(18), 0, math.rad(-14)),
			Torso = CFrame.Angles(math.rad(5), math.rad(-14), 0),
		}
		releasePose = {
			RightArm = CFrame.new(0, 0.06, -0.22) * CFrame.Angles(math.rad(88), math.rad(8), math.rad(-6)),
			LeftArm = CFrame.Angles(math.rad(-16), 0, math.rad(-20)),
			Torso = CFrame.new(0, 0, 0.08) * CFrame.Angles(math.rad(-8), math.rad(12), 0),
		}
	end

	task.spawn(function()
		-- Phase 1: Crisp wind-up into cast release.
		local startClock = os.clock()
		while true do
			if activePoseTokenByCharacter[character] ~= nextToken or character.Parent == nil then
				return
			end
			local elapsed = os.clock() - startClock
			local alpha = math.clamp(elapsed / math.max(0.015, windupDuration), 0, 1)
			local eased = 1 - ((1 - alpha) * (1 - alpha))
			applyBlendedJointOffsets(joints, windupPose, eased)
			if alpha >= 1 then
				break
			end
			RunService.RenderStepped:Wait()
		end

		if activePoseTokenByCharacter[character] ~= nextToken or character.Parent == nil then
			return
		end

		-- Snap into release / recoil pose and fire CONTRACTS.md markers!
		applyBlendedJointOffsets(joints, releasePose, 1)

		if firesCastRelease then
			emitAnimationMarker("CastRelease", character, skillId)
			if callbacks ~= nil and callbacks.OnCastRelease ~= nil then
				task.spawn(callbacks.OnCastRelease)
			end
		end
		if firesHitStart then
			emitAnimationMarker("HitStart", character, skillId)
			if callbacks ~= nil and callbacks.OnHitStart ~= nil then
				task.spawn(callbacks.OnHitStart)
			end
		end

		-- Phase 2: Smooth recoil ease-out recovery back to neutral BaseC0.
		local recoverDuration = Config.VFX.PoseRecoverSeconds
		local recoverStart = os.clock()
		while true do
			if activePoseTokenByCharacter[character] ~= nextToken or character.Parent == nil then
				return
			end
			local elapsed = os.clock() - recoverStart
			local alpha = math.clamp(elapsed / math.max(0.05, recoverDuration), 0, 1)
			local remaining = (1 - alpha) * (1 - alpha)
			applyBlendedJointOffsets(joints, releasePose, remaining)
			if alpha >= 1 then
				break
			end
			RunService.RenderStepped:Wait()
		end

		if activePoseTokenByCharacter[character] == nextToken then
			restoreBaseRigPose(joints)
			activePoseTokenByCharacter[character] = nil
		end
	end)
end

local function getOrLoadAnimationTrack(animator: Animator, animKey: string, assetId: string): AnimationTrack?
	local bucket = cachedTracksByAnimator[animator]
	if bucket == nil then
		bucket = {}
		cachedTracksByAnimator[animator] = bucket
		animator.Destroying:Connect(function()
			cachedTracksByAnimator[animator] = nil
		end)
	end

	local existing = bucket[animKey]
	if existing ~= nil then
		return existing
	end

	local animation = Instance.new("Animation")
	animation.Name = `Anim_{animKey}`
	animation.AnimationId = assetId

	local ok, trackOrErr = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	animation:Destroy()

	if ok and trackOrErr ~= nil then
		local track = trackOrErr :: AnimationTrack
		track.Priority = Enum.AnimationPriority.Action
		bucket[animKey] = track
		return track
	end

	return nil
end

function CombatVFXController:PlayCastAnimation(
	character: Model,
	skillId: string,
	callbacks: MarkerCallbacks?
)
	if character.Parent == nil then
		if callbacks ~= nil and callbacks.OnCastRelease ~= nil then
			task.spawn(callbacks.OnCastRelease)
		end
		if callbacks ~= nil and callbacks.OnHitStart ~= nil then
			task.spawn(callbacks.OnHitStart)
		end
		return
	end

	local animationsTable = AssetRegistry.Animations :: { [string]: string? }
	local resolvedAssetId = animationsTable[skillId]
	if resolvedAssetId == nil or not isUsableAssetId(resolvedAssetId) then
		local fallbackKey = if skillId == "ct_gale_dash_01" then "MeleeDefault" else "CastDefault"
		resolvedAssetId = animationsTable[fallbackKey]
	end

	if resolvedAssetId ~= nil and isUsableAssetId(resolvedAssetId) then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local animator: Animator? = if humanoid ~= nil then humanoid:FindFirstChildOfClass("Animator") else nil
		if humanoid ~= nil and animator == nil then
			local createdAnimator = Instance.new("Animator")
			createdAnimator.Parent = humanoid
			animator = createdAnimator
		end

		if animator ~= nil then
			local track = getOrLoadAnimationTrack(animator, skillId, resolvedAssetId)
			if track ~= nil then
				local castReleaseFired = false
				local hitStartFired = false
				local castConn: RBXScriptConnection? = nil
				local hitConn: RBXScriptConnection? = nil
				local stopConn: RBXScriptConnection? = nil

				local function fireCastOnce()
					if castReleaseFired then
						return
					end
					castReleaseFired = true
					emitAnimationMarker("CastRelease", character, skillId)
					if callbacks ~= nil and callbacks.OnCastRelease ~= nil then
						task.spawn(callbacks.OnCastRelease)
					end
				end

				local function fireHitOnce()
					if hitStartFired then
						return
					end
					hitStartFired = true
					emitAnimationMarker("HitStart", character, skillId)
					if callbacks ~= nil and callbacks.OnHitStart ~= nil then
						task.spawn(callbacks.OnHitStart)
					end
				end

				local function disconnectMarkers()
					if castConn ~= nil then
						castConn:Disconnect()
						castConn = nil
					end
					if hitConn ~= nil then
						hitConn:Disconnect()
						hitConn = nil
					end
					if stopConn ~= nil then
						stopConn:Disconnect()
						stopConn = nil
					end
				end

				castConn = track:GetMarkerReachedSignal("CastRelease"):Connect(fireCastOnce)
				hitConn = track:GetMarkerReachedSignal("HitStart"):Connect(fireHitOnce)
				stopConn = track.Stopped:Connect(function()
					fireCastOnce()
					disconnectMarkers()
				end)

				track:Play(0.06, 1, 1)

				-- Watchdog ensures VFX callbacks never hang if an uploaded clip omits a marker.
				task.delay(Config.VFX.MarkerWatchdogSeconds, function()
					if not castReleaseFired then
						fireCastOnce()
					end
					if (skillId == "ct_stone_wall_01" or skillId == "ct_gale_dash_01") and not hitStartFired then
						fireHitOnce()
					end
				end)
				return
			end
		end
	end

	-- Fallback when AssetRegistry entry is still set to AssetRegistry.Placeholder.
	runProceduralFallbackCastPose(character, skillId, callbacks)
end

-- ============================================================================
-- PROCEDURAL SKILL & REACTION VFX (PYRO, TERRA, AERO, DUSTSTORM)
-- ============================================================================

local function resolveCasterCharacter(casterUserId: number): Model?
	if casterUserId <= 0 then
		return nil
	end
	local player = Players:GetPlayerByUserId(casterUserId)
	if player ~= nil then
		return player.Character
	end
	return nil
end

local function spawnPyroMuzzleFlash(origin: Vector3, direction: Vector3)
	if not isWithinRenderDistance(origin) then
		return
	end

	local forward = safeUnit(direction, Vector3.new(0, 0, -1))
	local flashCore = acquirePart("Ball", "PyroMuzzleCore")
	flashCore.Material = Enum.Material.Neon
	flashCore.Color = PALETTE.PyroCore
	flashCore.Size = Vector3.new(0.9, 0.9, 0.9)
	flashCore.CFrame = CFrame.lookAt(origin, origin + forward)
	flashCore.Transparency = 0.08

	local ring = acquirePart("Cylinder", "PyroMuzzleRing")
	ring.Material = Enum.Material.Neon
	ring.Color = PALETTE.PyroNeon
	ring.Size = Vector3.new(0.22, 1.2, 1.2)
	ring.CFrame = CFrame.lookAt(origin, origin + forward) * CFrame.Angles(0, math.rad(90), 0)
	ring.Transparency = 0.2

	local sparkEmitter = tryCreateBudgetedEmitter(flashCore, false, AssetRegistry.VFX.PyroEmber)
	if sparkEmitter ~= nil then
		sparkEmitter.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.PyroCore),
			ColorSequenceKeypoint.new(0.55, PALETTE.PyroNeon),
			ColorSequenceKeypoint.new(1, PALETTE.PyroCrimson),
		})
		sparkEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.24),
			NumberSequenceKeypoint.new(1, 0),
		})
		sparkEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.05),
			NumberSequenceKeypoint.new(1, 1),
		})
		sparkEmitter.Lifetime = NumberRange.new(0.14, 0.26)
		sparkEmitter.Speed = NumberRange.new(10, 22)
		sparkEmitter.SpreadAngle = Vector2.new(32, 32)
		sparkEmitter.EmissionDirection = Enum.NormalId.Front
		sparkEmitter.Drag = 4
		sparkEmitter:Emit(10)
	end

	TweenService:Create(
		flashCore,
		TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(2.1, 2.1, 2.1),
			Transparency = 1,
			Color = PALETTE.PyroCrimson,
		}
	):Play()

	TweenService:Create(
		ring,
		TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.12, 3.6, 3.6),
			Transparency = 1,
		}
	):Play()

	task.delay(0.28, function()
		releasePart(flashCore)
		releasePart(ring)
	end)
end

local function cleanupActiveProjectile(proj: ActiveProjectileVFX)
	if proj.Cleaned then
		return
	end
	proj.Cleaned = true

	if proj.EmberEmitter ~= nil then
		proj.EmberEmitter.Enabled = false
	end
	proj.CoreLight.Enabled = false

	-- Delay final release briefly so the glowing ember trail tapers naturally instead of vanishing instantly.
	proj.CorePart.Transparency = 1
	releasePart(proj.ShellPart)
	releasePart(proj.OrbitRingPart)

	local coreRef = proj.CorePart
	task.delay(0.24, function()
		releasePart(coreRef)
	end)
end

local function spawnFlameProjectileVFX(payload: SkillVFXPayload)
	local casterChar = resolveCasterCharacter(payload.CasterUserId)
	if payload.CasterUserId == localPlayer.UserId then
		lastLocalSkillCastAt = os.clock()
	end

	local forward = safeUnit(payload.Direction, safeUnit(payload.TargetPosition - payload.Origin, Vector3.new(0, 0, -1)))
	local speed = if payload.ProjectileSpeed ~= nil and payload.ProjectileSpeed > 1
		then payload.ProjectileSpeed
		else Config.Combat.ProjectileFallbackSpeed
	local totalDist = math.max(1, (payload.TargetPosition - payload.Origin).Magnitude)
	local scaleRatio = math.clamp(payload.Radius / math.max(0.5, Config.Combat.ProjectileDefaultRadius), 0.7, 1.85)

	if casterChar ~= nil then
		CombatVFXController:PlayCastAnimation(casterChar, payload.SkillId, {
			OnCastRelease = function()
				spawnPyroMuzzleFlash(payload.Origin, forward)
			end,
		})
	else
		spawnPyroMuzzleFlash(payload.Origin, forward)
	end

	tryPlayRegisteredSound(payload.SkillId, payload.Origin, 0.55, 1.0)

	if not isWithinRenderDistance(payload.Origin) then
		return
	end

	local core = acquirePart("Ball", "PyroBoltCore")
	core.Material = Enum.Material.Neon
	core.Color = PALETTE.PyroCore
	core.Size = Vector3.new(1.05, 1.05, 1.45) * scaleRatio
	core.CFrame = CFrame.lookAt(payload.Origin, payload.Origin + forward)
	core.Transparency = 0.02

	local shell = acquirePart("Ball", "PyroBoltShell")
	shell.Material = Enum.Material.Neon
	shell.Color = PALETTE.PyroNeon
	shell.Size = Vector3.new(1.75, 1.75, 2.7) * scaleRatio
	shell.CFrame = core.CFrame
	shell.Transparency = 0.34

	local darkRing = acquirePart("Cylinder", "PyroCinderCollar")
	darkRing.Material = Enum.Material.Slate
	darkRing.Color = PALETTE.ScorchedAsh
	darkRing.Size = Vector3.new(0.28, 2.15, 2.15) * scaleRatio
	darkRing.CFrame = core.CFrame * CFrame.Angles(0, math.rad(90), 0)
	darkRing.Transparency = 0.18

	local light = Instance.new("PointLight")
	light.Color = PALETTE.PyroNeon
	light.Brightness = 1.9
	light.Range = 11 * scaleRatio
	light.Shadows = false
	light.Parent = core

	-- Dual attachments on core for sharp tapered neon ember Trail.
	local attTop = Instance.new("Attachment")
	attTop.Position = Vector3.new(0, 0.42 * scaleRatio, 0)
	attTop.Parent = core

	local attBottom = Instance.new("Attachment")
	attBottom.Position = Vector3.new(0, -0.42 * scaleRatio, 0)
	attBottom.Parent = core

	local trail = Instance.new("Trail")
	trail.Attachment0 = attTop
	trail.Attachment1 = attBottom
	trail.FaceCamera = true
	trail.LightEmission = 0.88
	trail.LightInfluence = 0.08
	trail.Lifetime = 0.2
	trail.MinLength = 0.08
	if isUsableAssetId(AssetRegistry.VFX.PyroTrail) then
		trail.Texture = AssetRegistry.VFX.PyroTrail
	end
	trail.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, PALETTE.PyroCore),
		ColorSequenceKeypoint.new(0.38, PALETTE.PyroNeon),
		ColorSequenceKeypoint.new(0.78, PALETTE.PyroCrimson),
		ColorSequenceKeypoint.new(1, PALETTE.PyroDeepEmber),
	})
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.08),
		NumberSequenceKeypoint.new(0.55, 0.38),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(1, 0.08),
	})
	trail.Parent = core

	local emberEmitter = tryCreateBudgetedEmitter(core, true, AssetRegistry.VFX.PyroEmber)
	if emberEmitter ~= nil then
		emberEmitter.Rate = 34
		emberEmitter.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.PyroCore),
			ColorSequenceKeypoint.new(0.45, PALETTE.PyroNeon),
			ColorSequenceKeypoint.new(1, PALETTE.ScorchedAsh),
		})
		emberEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.28 * scaleRatio),
			NumberSequenceKeypoint.new(0.7, 0.14 * scaleRatio),
			NumberSequenceKeypoint.new(1, 0),
		})
		emberEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.1),
			NumberSequenceKeypoint.new(0.8, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
		emberEmitter.Lifetime = NumberRange.new(0.18, 0.34)
		emberEmitter.Speed = NumberRange.new(2, 6)
		emberEmitter.SpreadAngle = Vector2.new(160, 160)
		emberEmitter.Acceleration = Vector3.new(0, 7, 0)
		emberEmitter.Drag = 3.5
	end

	table.insert(activeProjectiles, {
		CasterUserId = payload.CasterUserId,
		SkillId = payload.SkillId,
		StartPos = payload.Origin,
		EndPos = payload.TargetPosition,
		Direction = forward,
		Speed = speed,
		TotalDistance = totalDist,
		Traveled = 0,
		Radius = payload.Radius,
		Elapsed = 0,
		MaxLifetime = math.max(0.15, payload.Duration + 0.12),
		CorePart = core,
		ShellPart = shell,
		OrbitRingPart = darkRing,
		CoreLight = light,
		EmberEmitter = emberEmitter,
		Cleaned = false,
	})
end

local function spawnFlameImpactVFX(payload: SkillVFXPayload)
	-- Terminate earliest matching in-flight projectile from this caster at the authoritative server impact point.
	for index, proj in activeProjectiles do
		if not proj.Cleaned and proj.CasterUserId == payload.CasterUserId and proj.SkillId == payload.SkillId then
			proj.CorePart.CFrame = CFrame.lookAt(payload.Origin, payload.Origin + proj.Direction)
			cleanupActiveProjectile(proj)
			table.remove(activeProjectiles, index)
			break
		end
	end

	CombatVFXController:AddCameraShake(
		if payload.CasterUserId == localPlayer.UserId then 0.32 else 0.18,
		payload.Origin
	)

	if not isWithinRenderDistance(payload.Origin) then
		return
	end

	local radius = math.max(1.8, payload.Radius)
	local forward = safeUnit(payload.Direction, Vector3.new(0, 0, -1))

	local innerFlash = acquirePart("Ball", "PyroImpactFlash")
	innerFlash.Material = Enum.Material.Neon
	innerFlash.Color = PALETTE.PyroCore
	innerFlash.Size = Vector3.new(1.1, 1.1, 1.1)
	innerFlash.Position = payload.Origin
	innerFlash.Transparency = 0.04

	local outerBlast = acquirePart("Ball", "PyroImpactSphere")
	outerBlast.Material = Enum.Material.Neon
	outerBlast.Color = PALETTE.PyroCrimson
	outerBlast.Size = Vector3.new(1.5, 1.5, 1.5)
	outerBlast.Position = payload.Origin
	outerBlast.Transparency = 0.25

	local shockRing = acquirePart("Cylinder", "PyroImpactShockRing")
	shockRing.Material = Enum.Material.Neon
	shockRing.Color = PALETTE.PyroNeon
	shockRing.Size = Vector3.new(0.24, 1.8, 1.8)
	shockRing.CFrame = CFrame.lookAt(payload.Origin, payload.Origin + forward) * CFrame.Angles(0, math.rad(90), 0)
	shockRing.Transparency = 0.16

	local flashLight = Instance.new("PointLight")
	flashLight.Color = PALETTE.PyroNeon
	flashLight.Brightness = 2.8
	flashLight.Range = radius * 4.2
	flashLight.Shadows = false
	flashLight.Parent = innerFlash

	local sparkBurst = tryCreateBudgetedEmitter(innerFlash, false, AssetRegistry.VFX.PyroEmber)
	if sparkBurst ~= nil then
		sparkBurst.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.PyroCore),
			ColorSequenceKeypoint.new(0.4, PALETTE.PyroNeon),
			ColorSequenceKeypoint.new(0.85, PALETTE.PyroCrimson),
			ColorSequenceKeypoint.new(1, PALETTE.ScorchedAsh),
		})
		sparkBurst.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.36),
			NumberSequenceKeypoint.new(0.6, 0.2),
			NumberSequenceKeypoint.new(1, 0),
		})
		sparkBurst.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.75, 0.3),
			NumberSequenceKeypoint.new(1, 1),
		})
		sparkBurst.Lifetime = NumberRange.new(0.22, 0.44)
		sparkBurst.Speed = NumberRange.new(14, 30)
		sparkBurst.SpreadAngle = Vector2.new(180, 180)
		sparkBurst.Acceleration = Vector3.new(0, -24, 0)
		sparkBurst.Drag = 4.2
		sparkBurst:Emit(20)
	end

	TweenService:Create(
		innerFlash,
		TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(radius * 1.45, radius * 1.45, radius * 1.45),
			Transparency = 1,
		}
	):Play()

	TweenService:Create(
		outerBlast,
		TweenInfo.new(0.26, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(radius * 2.25, radius * 2.25, radius * 2.25),
			Transparency = 1,
		}
	):Play()

	TweenService:Create(
		shockRing,
		TweenInfo.new(0.25, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.1, radius * 2.9, radius * 2.9),
			Transparency = 1,
		}
	):Play()

	TweenService:Create(
		flashLight,
		TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Brightness = 0,
		}
	):Play()

	task.delay(0.48, function()
		releasePart(innerFlash)
		releasePart(outerBlast)
		releasePart(shockRing)
	end)
end

-- 2. ct_stone_wall_01 (TERRA): Dark monolith pillars slamming upward from underground with neon amber fault-lines, fissures & dust, collapsing smoothly at expiry.
local function spawnStoneWallVFX(payload: SkillVFXPayload)
	local casterChar = resolveCasterCharacter(payload.CasterUserId)
	if payload.CasterUserId == localPlayer.UserId then
		lastLocalSkillCastAt = os.clock()
	end

	if casterChar ~= nil then
		CombatVFXController:PlayCastAnimation(casterChar, payload.SkillId, nil)
	end

	tryPlayRegisteredSound(payload.SkillId, payload.TargetPosition, 0.65, 0.96)
	CombatVFXController:AddCameraShake(
		if payload.CasterUserId == localPlayer.UserId then 0.42 else 0.28,
		payload.TargetPosition
	)

	if not isWithinRenderDistance(payload.TargetPosition) then
		return
	end

	local baseWallSize = Config.Combat.StoneWallSize
	local sizeMult = math.clamp(payload.Radius / 12, 0.75, 1.8)
	local totalWidth = baseWallSize.X * sizeMult
	local wallHeight = baseWallSize.Y
	local wallThickness = baseWallSize.Z

	local forwardFlat = Vector3.new(payload.Direction.X, 0, payload.Direction.Z)
	forwardFlat = safeUnit(forwardFlat, Vector3.new(0, 0, -1))

	local wallCenter = payload.TargetPosition
	local groundCenter = Vector3.new(wallCenter.X, wallCenter.Y - (wallHeight * 0.5), wallCenter.Z)
	local baseFrame = CFrame.lookAt(groundCenter, groundCenter + forwardFlat, Vector3.yAxis)

	-- Tectonic fissure shockwave & glowing amber fault-line along the ground.
	local fissureStrip = acquirePart("Block", "TerraGroundFissure")
	fissureStrip.Material = Enum.Material.Neon
	fissureStrip.Color = PALETTE.TerraGoldNeon
	fissureStrip.Size = Vector3.new(totalWidth * 0.35, 0.16, wallThickness * 1.45)
	fissureStrip.CFrame = baseFrame * CFrame.new(0, 0.08, 0)
	fissureStrip.Transparency = 0.14

	local shockRing = acquirePart("Cylinder", "TerraQuakeRing")
	shockRing.Material = Enum.Material.Neon
	shockRing.Color = PALETTE.TerraOchre
	shockRing.Size = Vector3.new(0.18, 2.5, 2.5)
	shockRing.CFrame = baseFrame * CFrame.new(0, 0.12, 0) * CFrame.Angles(0, 0, math.rad(90))
	shockRing.Transparency = 0.25

	local dustBurstEmitter = tryCreateBudgetedEmitter(fissureStrip, false, AssetRegistry.VFX.TerraDust)
	if dustBurstEmitter ~= nil then
		dustBurstEmitter.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.TerraOchre),
			ColorSequenceKeypoint.new(0.45, PALETTE.TerraDust),
			ColorSequenceKeypoint.new(1, PALETTE.CharcoalRock),
		})
		dustBurstEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.85),
			NumberSequenceKeypoint.new(0.65, 2.2),
			NumberSequenceKeypoint.new(1, 3.1),
		})
		dustBurstEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.28),
			NumberSequenceKeypoint.new(0.7, 0.62),
			NumberSequenceKeypoint.new(1, 1),
		})
		dustBurstEmitter.Lifetime = NumberRange.new(0.45, 0.8)
		dustBurstEmitter.Speed = NumberRange.new(9, 20)
		dustBurstEmitter.SpreadAngle = Vector2.new(85, 25)
		dustBurstEmitter.EmissionDirection = Enum.NormalId.Top
		dustBurstEmitter.Acceleration = Vector3.new(0, -14, 0)
		dustBurstEmitter.Drag = 3.2
		dustBurstEmitter:Emit(22)
	end

	TweenService:Create(
		fissureStrip,
		TweenInfo.new(0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(totalWidth * 1.12, 0.14, wallThickness * 1.65),
			Transparency = 0.45,
		}
	):Play()

	TweenService:Create(
		shockRing,
		TweenInfo.new(0.36, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.1, payload.Radius * 1.9, payload.Radius * 1.9),
			Transparency = 1,
		}
	):Play()

	task.delay(0.4, function()
		releasePart(shockRing)
	end)

	-- 5 staggered dark basalt/slate monolith pillars + 4 recessed TERRA neon fault seams.
	local pillarCount = 5
	local pillarWidth = (totalWidth / pillarCount) * 1.04
	local heightFactors = { 0.86, 0.98, 1.06, 0.97, 0.85 }
	local tiltAnglesDeg = { 3.5, -2.0, 0.8, 2.2, -3.5 }

	local pillarParts: { BasePart } = {}
	local pillarStandingCFrames: { CFrame } = {}
	local seamParts: { BasePart } = {}
	local rubbleChunks: { BasePart } = {}

	local riseSeconds = Config.VFX.StoneWallRiseSeconds
	local collapseSeconds = Config.VFX.StoneWallCollapseSeconds

	for idx = 1, pillarCount do
		local normalizedIndex = (idx - ((pillarCount + 1) * 0.5))
		local xOffset = normalizedIndex * (totalWidth / pillarCount)
		local zJitter = if idx % 2 == 0 then 0.14 else -0.14
		local pHeight = wallHeight * heightFactors[idx]
		local tiltRad = math.rad(tiltAnglesDeg[idx])

		local slab = acquirePart("Block", `TerraMonolith_{idx}`)
		slab.Material = if idx % 2 == 1 then Enum.Material.Slate else Enum.Material.Basalt
		slab.Color = if idx % 2 == 1 then PALETTE.CharcoalRock else PALETTE.BasaltSlab
		slab.Size = Vector3.new(pillarWidth, pHeight, wallThickness)

		local buriedCf = baseFrame * CFrame.new(xOffset, -(pHeight * 0.55), zJitter) * CFrame.Angles(0, 0, tiltRad)
		local standingCf = baseFrame * CFrame.new(xOffset, pHeight * 0.5, zJitter) * CFrame.Angles(0, 0, tiltRad)
		slab.CFrame = buriedCf

		table.insert(pillarParts, slab)
		table.insert(pillarStandingCFrames, standingCf)

		local staggerDelay = math.abs(normalizedIndex) * 0.022
		task.delay(staggerDelay, function()
			if slab.Parent == activeFolder then
				TweenService:Create(
					slab,
					TweenInfo.new(riseSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
					{ CFrame = standingCf }
				):Play()
			end
		end)

		if idx < pillarCount then
			local seamX = (normalizedIndex + 0.5) * (totalWidth / pillarCount)
			local seamHeight = pHeight * 0.82
			local seam = acquirePart("Block", `TerraFaultSeam_{idx}`)
			seam.Material = Enum.Material.Neon
			seam.Color = PALETTE.TerraGoldNeon
			seam.Size = Vector3.new(0.16, seamHeight, wallThickness * 1.05)
			local seamBuried = baseFrame * CFrame.new(seamX, -(seamHeight * 0.55), 0)
			local seamStanding = baseFrame * CFrame.new(seamX, seamHeight * 0.5, 0)
			seam.CFrame = seamBuried
			seam.Transparency = 0.12
			table.insert(seamParts, seam)

			task.delay(staggerDelay + 0.015, function()
				if seam.Parent == activeFolder then
					TweenService:Create(
						seam,
						TweenInfo.new(riseSeconds, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
						{ CFrame = seamStanding }
					):Play()
				end
			end)
		end
	end

	-- Angular dark rock wedges at base edge for jagged tectonic silhouette.
	for side = -1, 1, 2 do
		for k = 1, 3 do
			local xPos = (k - 2) * (totalWidth * 0.34)
			local zPos = side * (wallThickness * 0.62)
			local wedge = acquirePart("Wedge", "TerraBaseSpur")
			wedge.Material = Enum.Material.Slate
			wedge.Color = PALETTE.CharcoalRock
			wedge.Size = Vector3.new(1.5, 1.6, 1.35)
			local targetWedgeCf = baseFrame
				* CFrame.new(xPos, 0.72, zPos)
				* CFrame.Angles(0, if side > 0 then 0 else math.rad(180), 0)
			wedge.CFrame = targetWedgeCf * CFrame.new(0, -1.8, 0)
			table.insert(rubbleChunks, wedge)

			TweenService:Create(
				wedge,
				TweenInfo.new(riseSeconds + 0.05, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
				{ CFrame = targetWedgeCf }
			):Play()
		end
	end

	-- Schedule smooth collapse right before authoritative server wall duration ends.
	local totalDuration = math.max(0.6, payload.Duration)
	local collapseStartDelay = math.max(riseSeconds + 0.1, totalDuration - collapseSeconds)

	task.delay(collapseStartDelay, function()
		if dustBurstEmitter ~= nil and fissureStrip.Parent == activeFolder then
			dustBurstEmitter:Emit(14)
		end

		TweenService:Create(
			fissureStrip,
			TweenInfo.new(collapseSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{
				Transparency = 1,
				Size = Vector3.new(totalWidth * 0.7, 0.08, wallThickness * 0.8),
			}
		):Play()

		for _, seam in seamParts do
			if seam.Parent == activeFolder then
				TweenService:Create(
					seam,
					TweenInfo.new(collapseSeconds * 0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
					{
						Transparency = 1,
						CFrame = seam.CFrame * CFrame.new(0, -wallHeight * 0.7, 0),
					}
				):Play()
			end
		end

		for idx, slab in pillarParts do
			if slab.Parent == activeFolder then
				local standingCf = pillarStandingCFrames[idx]
				local collapseTilt = math.rad(if idx % 2 == 0 then 11 else -11)
				local sunkenCf = standingCf
					* CFrame.new(0, -(wallHeight * 0.92), 0)
					* CFrame.Angles(collapseTilt * 0.4, 0, collapseTilt)

				TweenService:Create(
					slab,
					TweenInfo.new(collapseSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
					{
						CFrame = sunkenCf,
						Transparency = 0.45,
					}
				):Play()
			end
		end

		for _, spur in rubbleChunks do
			if spur.Parent == activeFolder then
				TweenService:Create(
					spur,
					TweenInfo.new(collapseSeconds * 0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
					{
						CFrame = spur.CFrame * CFrame.new(0, -1.9, 0),
						Transparency = 0.6,
					}
				):Play()
			end
		end

		task.delay(collapseSeconds + 0.45, function()
			releasePart(fissureStrip)
			for _, seam in seamParts do
				releasePart(seam)
			end
			for _, slab in pillarParts do
				releasePart(slab)
			end
			for _, spur in rubbleChunks do
				releasePart(spur)
			end
		end)
	end)
end

-- 3. ct_gale_dash_01 (AERO): Sonic wind rings, thin cyan/white character Trail & slipstream ribbons following the dash.
local function attachTemporaryCharacterAeroTrail(character: Model, holdDuration: number)
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart == nil or not rootPart:IsA("BasePart") then
		return
	end

	local attUpper = Instance.new("Attachment")
	attUpper.Name = "AetherAeroTrailTop"
	attUpper.Position = Vector3.new(0, 1.15, 0)
	attUpper.Parent = rootPart

	local attLower = Instance.new("Attachment")
	attLower.Name = "AetherAeroTrailBottom"
	attLower.Position = Vector3.new(0, -1.15, 0)
	attLower.Parent = rootPart

	local mainTrail = Instance.new("Trail")
	mainTrail.Name = "AetherAeroWake"
	mainTrail.Attachment0 = attUpper
	mainTrail.Attachment1 = attLower
	mainTrail.FaceCamera = true
	mainTrail.LightEmission = 0.9
	mainTrail.LightInfluence = 0.05
	mainTrail.Lifetime = 0.26
	mainTrail.MinLength = 0.05
	if isUsableAssetId(AssetRegistry.VFX.AeroTrail) then
		mainTrail.Texture = AssetRegistry.VFX.AeroTrail
	end
	mainTrail.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, PALETTE.AeroIceWhite),
		ColorSequenceKeypoint.new(0.4, PALETTE.AeroCyanNeon),
		ColorSequenceKeypoint.new(1, PALETTE.AeroDeepTeal),
	})
	mainTrail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.14),
		NumberSequenceKeypoint.new(0.5, 0.48),
		NumberSequenceKeypoint.new(1, 1),
	})
	mainTrail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.85),
		NumberSequenceKeypoint.new(1, 0.05),
	})
	mainTrail.Parent = rootPart

	-- Razor-thin white core streak along waist level.
	local attLeft = Instance.new("Attachment")
	attLeft.Name = "AetherAeroWingL"
	attLeft.Position = Vector3.new(-1.35, 0.2, 0.2)
	attLeft.Parent = rootPart

	local attRight = Instance.new("Attachment")
	attRight.Name = "AetherAeroWingR"
	attRight.Position = Vector3.new(1.35, 0.2, 0.2)
	attRight.Parent = rootPart

	local wingTrail = Instance.new("Trail")
	wingTrail.Name = "AetherAeroRibbon"
	wingTrail.Attachment0 = attLeft
	wingTrail.Attachment1 = attRight
	wingTrail.FaceCamera = false
	wingTrail.LightEmission = 0.95
	wingTrail.LightInfluence = 0.05
	wingTrail.Lifetime = 0.22
	wingTrail.MinLength = 0.05
	wingTrail.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, PALETTE.AeroIceWhite),
		ColorSequenceKeypoint.new(1, PALETTE.AeroCyanNeon),
	})
	wingTrail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	wingTrail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.42),
		NumberSequenceKeypoint.new(1, 0),
	})
	wingTrail.Parent = rootPart

	local totalWait = math.max(0.18, holdDuration) + Config.VFX.GaleTrailPersistSeconds
	task.delay(totalWait, function()
		mainTrail.Enabled = false
		wingTrail.Enabled = false
		task.delay(0.28, function()
			mainTrail:Destroy()
			wingTrail:Destroy()
			attUpper:Destroy()
			attLower:Destroy()
			attLeft:Destroy()
			attRight:Destroy()
		end)
	end)
end

local function spawnGaleDashVFX(payload: SkillVFXPayload)
	local casterChar = resolveCasterCharacter(payload.CasterUserId)
	if payload.CasterUserId == localPlayer.UserId then
		lastLocalSkillCastAt = os.clock()
	end

	if casterChar ~= nil then
		CombatVFXController:PlayCastAnimation(casterChar, payload.SkillId, nil)
		attachTemporaryCharacterAeroTrail(casterChar, payload.Duration)
	end

	tryPlayRegisteredSound(payload.SkillId, payload.Origin, 0.55, 1.08)
	CombatVFXController:AddCameraShake(
		if payload.CasterUserId == localPlayer.UserId then 0.26 else 0.14,
		payload.TargetPosition
	)

	if not isWithinRenderDistance(payload.Origin) and not isWithinRenderDistance(payload.TargetPosition) then
		return
	end

	local delta = payload.TargetPosition - payload.Origin
	local dashDistance = delta.Magnitude
	local forward = safeUnit(payload.Direction, safeUnit(delta, Vector3.new(0, 0, -1)))
	local rightVec = safeUnit(forward:Cross(Vector3.yAxis), Vector3.xAxis)
	local aoeRadius = math.max(4, payload.Radius)

	-- 1) Sonic launch wind rings at Origin (perpendicular to dash vector).
	local sonicRingOuter = acquirePart("Cylinder", "AeroSonicRingOuter")
	sonicRingOuter.Material = Enum.Material.Neon
	sonicRingOuter.Color = PALETTE.AeroCyanNeon
	sonicRingOuter.Size = Vector3.new(0.14, 2.2, 2.2)
	sonicRingOuter.CFrame = CFrame.lookAt(payload.Origin, payload.Origin + forward) * CFrame.Angles(0, math.rad(90), 0)
	sonicRingOuter.Transparency = 0.16

	local sonicRingInner = acquirePart("Cylinder", "AeroSonicRingInner")
	sonicRingInner.Material = Enum.Material.Neon
	sonicRingInner.Color = PALETTE.AeroIceWhite
	sonicRingInner.Size = Vector3.new(0.1, 1.4, 1.4)
	sonicRingInner.CFrame = CFrame.lookAt(payload.Origin + (forward * 1.4), payload.Origin + (forward * 2.4))
		* CFrame.Angles(0, math.rad(90), 0)
	sonicRingInner.Transparency = 0.1

	TweenService:Create(
		sonicRingOuter,
		TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.08, 8.2, 8.2),
			Transparency = 1,
		}
	):Play()

	TweenService:Create(
		sonicRingInner,
		TweenInfo.new(0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.06, 5.8, 5.8),
			Transparency = 1,
		}
	):Play()

	-- 2) Razor-thin cyan/white slipstream Beams & core streak bridging Origin -> TargetPosition.
	local slipstreamParts: { BasePart } = {}
	if dashDistance > 0.75 then
		local midpoint = payload.Origin + (forward * (dashDistance * 0.5))

		local coreStreak = acquirePart("Block", "AeroCoreSlipstream")
		coreStreak.Material = Enum.Material.Neon
		coreStreak.Color = PALETTE.AeroIceWhite
		coreStreak.Size = Vector3.new(0.18, 0.18, dashDistance)
		coreStreak.CFrame = CFrame.lookAt(midpoint, payload.TargetPosition)
		coreStreak.Transparency = 0.18
		table.insert(slipstreamParts, coreStreak)

		TweenService:Create(
			coreStreak,
			TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Size = Vector3.new(0.04, 0.04, dashDistance),
				Transparency = 1,
			}
		):Play()

		-- Dual swept wind-ribbon Beams on left and right flanks.
		for side = -1, 1, 2 do
			local ribbonHost = acquirePart("Block", "AeroBeamHost")
			ribbonHost.Transparency = 1
			ribbonHost.Size = Vector3.new(0.2, 0.2, 0.2)
			ribbonHost.Position = midpoint
			table.insert(slipstreamParts, ribbonHost)

			local lateral = (rightVec * (1.45 * side)) + Vector3.new(0, 0.25 * side, 0)
			local startAtt = Instance.new("Attachment")
			startAtt.WorldPosition = payload.Origin + lateral
			startAtt.Parent = ribbonHost

			local endAtt = Instance.new("Attachment")
			endAtt.WorldPosition = payload.TargetPosition + (lateral * 0.35)
			endAtt.Parent = ribbonHost

			local beam = Instance.new("Beam")
			beam.Attachment0 = startAtt
			beam.Attachment1 = endAtt
			beam.FaceCamera = true
			beam.LightEmission = 0.92
			beam.LightInfluence = 0.05
			beam.Segments = 12
			beam.CurveSize0 = 2.2 * side
			beam.CurveSize1 = -1.6 * side
			beam.Width0 = 0.55
			beam.Width1 = 0.12
			if isUsableAssetId(AssetRegistry.VFX.AeroTrail) then
				beam.Texture = AssetRegistry.VFX.AeroTrail
			end
			beam.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, PALETTE.AeroCyanNeon),
				ColorSequenceKeypoint.new(0.65, PALETTE.AeroIceWhite),
				ColorSequenceKeypoint.new(1, PALETTE.AeroCyanNeon),
			})
			beam.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.55),
				NumberSequenceKeypoint.new(0.35, 0.16),
				NumberSequenceKeypoint.new(1, 0.25),
			})
			beam.Parent = ribbonHost

			TweenService:Create(
				beam,
				TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{
					Width0 = 0,
					Width1 = 0,
				}
			):Play()
		end
	end

	-- 3) Arrival radial gale shockwave & wind-shear wisps at TargetPosition.
	local arrivalRing = acquirePart("Cylinder", "AeroArrivalPulseRing")
	arrivalRing.Material = Enum.Material.Neon
	arrivalRing.Color = PALETTE.AeroCyanNeon
	arrivalRing.Size = Vector3.new(0.14, 2.4, 2.4)
	arrivalRing.CFrame = CFrame.new(payload.TargetPosition - Vector3.new(0, 2.1, 0))
		* CFrame.Angles(0, 0, math.rad(90))
	arrivalRing.Transparency = 0.18

	local wispEmitter = tryCreateBudgetedEmitter(arrivalRing, false, AssetRegistry.VFX.AeroWisps)
	if wispEmitter ~= nil then
		wispEmitter.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.AeroIceWhite),
			ColorSequenceKeypoint.new(0.5, PALETTE.AeroCyanNeon),
			ColorSequenceKeypoint.new(1, PALETTE.AeroDeepTeal),
		})
		wispEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(0.6, 0.18),
			NumberSequenceKeypoint.new(1, 0),
		})
		wispEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(1, 1),
		})
		wispEmitter.Lifetime = NumberRange.new(0.22, 0.38)
		wispEmitter.Speed = NumberRange.new(14, 26)
		wispEmitter.SpreadAngle = Vector2.new(180, 35)
		wispEmitter.Drag = 4.5
		wispEmitter:Emit(16)
	end

	TweenService:Create(
		arrivalRing,
		TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.08, aoeRadius * 1.85, aoeRadius * 1.85),
			Transparency = 1,
		}
	):Play()

	task.delay(0.42, function()
		releasePart(sonicRingOuter)
		releasePart(sonicRingInner)
		releasePart(arrivalRing)
		for _, part in slipstreamParts do
			releasePart(part)
		end
	end)
end

-- 4. Reaction Duststorm (TERRA + AERO): Swirling dark sandstorm cyclone accented with earthen grit & razor cyan aero currents.
local function cleanupDuststormVortex(vortex: ActiveDuststormVortex)
	if vortex.Cleaned then
		return
	end
	vortex.Cleaned = true

	if vortex.DustCloudEmitter ~= nil then
		vortex.DustCloudEmitter.Enabled = false
	end
	if vortex.WindGritEmitter ~= nil then
		vortex.WindGritEmitter.Enabled = false
	end

	releasePart(vortex.OuterSwirlPart)
	releasePart(vortex.InnerSiltPart)
	releasePart(vortex.AeroBladeA)
	releasePart(vortex.AeroBladeB)

	local baseRef = vortex.BaseRingPart
	baseRef.Transparency = 1
	task.delay(0.65, function()
		releasePart(baseRef)
	end)
end

local function spawnDuststormReactionVFX(payload: SkillVFXPayload)
	tryPlayRegisteredSound(Enums.Reaction.Duststorm, payload.Origin, 0.7, 0.92)
	CombatVFXController:AddCameraShake(0.45, payload.Origin)

	if not isWithinRenderDistance(payload.Origin) then
		return
	end

	local center = payload.Origin
	local radius = math.max(5, payload.Radius)
	local duration = math.max(0.8, payload.Duration)

	-- Dual-element ignition flash ring (TERRA amber + AERO cyan) telegraphing the combo reaction!
	local terraBurstRing = acquirePart("Cylinder", "DuststormIgnitionTerra")
	terraBurstRing.Material = Enum.Material.Neon
	terraBurstRing.Color = PALETTE.TerraGoldNeon
	terraBurstRing.Size = Vector3.new(0.24, 3.0, 3.0)
	terraBurstRing.CFrame = CFrame.new(center - Vector3.new(0, 1.8, 0)) * CFrame.Angles(0, 0, math.rad(90))
	terraBurstRing.Transparency = 0.12

	local aeroBurstRing = acquirePart("Cylinder", "DuststormIgnitionAero")
	aeroBurstRing.Material = Enum.Material.Neon
	aeroBurstRing.Color = PALETTE.AeroCyanNeon
	aeroBurstRing.Size = Vector3.new(0.18, 2.2, 2.2)
	aeroBurstRing.CFrame = CFrame.new(center - Vector3.new(0, 1.2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	aeroBurstRing.Transparency = 0.14

	TweenService:Create(
		terraBurstRing,
		TweenInfo.new(0.38, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.12, radius * 2.05, radius * 2.05),
			Transparency = 1,
		}
	):Play()

	TweenService:Create(
		aeroBurstRing,
		TweenInfo.new(0.32, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.1, radius * 1.9, radius * 1.9),
			Transparency = 1,
		}
	):Play()

	task.delay(0.42, function()
		releasePart(terraBurstRing)
		releasePart(aeroBurstRing)
	end)

	-- Persistent rotating cyclone components driven in the consolidated Heartbeat loop.
	local baseRing = acquirePart("Cylinder", "DuststormBaseAnchor")
	baseRing.Material = Enum.Material.Sand
	baseRing.Color = PALETTE.DuststormSilt
	baseRing.Size = Vector3.new(0.35, radius * 1.9, radius * 1.9)
	baseRing.CFrame = CFrame.new(center - Vector3.new(0, 2.3, 0)) * CFrame.Angles(0, 0, math.rad(90))
	baseRing.Transparency = 0.55

	local outerSwirl = acquirePart("Ball", "DuststormOuterShroud")
	outerSwirl.Material = Enum.Material.Sand
	outerSwirl.Color = PALETTE.DuststormSand
	outerSwirl.Size = Vector3.new(radius * 0.4, radius * 0.35, radius * 0.4)
	outerSwirl.Position = center
	outerSwirl.Transparency = 0.62

	local innerSilt = acquirePart("Ball", "DuststormInnerCore")
	innerSilt.Material = Enum.Material.Slate
	innerSilt.Color = PALETTE.DuststormSilt
	innerSilt.Size = Vector3.new(radius * 0.25, radius * 0.25, radius * 0.25)
	innerSilt.Position = center
	innerSilt.Transparency = 0.52

	-- Two orbiting thin neon wind-shear arcs (TERRA ochre + AERO cyan) slicing around the cyclone perimeter.
	local aeroBladeA = acquirePart("Block", "DuststormWindArcA")
	aeroBladeA.Material = Enum.Material.Neon
	aeroBladeA.Color = PALETTE.AeroCyanNeon
	aeroBladeA.Size = Vector3.new(0.22, 0.28, radius * 0.72)
	aeroBladeA.Position = center
	aeroBladeA.Transparency = 0.32

	local aeroBladeB = acquirePart("Block", "DuststormTerraArcB")
	aeroBladeB.Material = Enum.Material.Neon
	aeroBladeB.Color = PALETTE.TerraGoldNeon
	aeroBladeB.Size = Vector3.new(0.22, 0.24, radius * 0.68)
	aeroBladeB.Position = center
	aeroBladeB.Transparency = 0.36

	TweenService:Create(
		outerSwirl,
		TweenInfo.new(0.34, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(radius * 1.92, radius * 1.38, radius * 1.92),
		}
	):Play()

	TweenService:Create(
		innerSilt,
		TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(radius * 1.25, radius * 1.15, radius * 1.25),
		}
	):Play()

	-- Emitter 1: Dense dark ochre dust clouds obscuring vision inside the radius.
	local cloudEmitter = tryCreateBudgetedEmitter(baseRing, true, AssetRegistry.VFX.DuststormSand)
	if cloudEmitter ~= nil then
		cloudEmitter.Rate = 30
		cloudEmitter.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.DuststormSand),
			ColorSequenceKeypoint.new(0.55, PALETTE.TerraDust),
			ColorSequenceKeypoint.new(1, PALETTE.DuststormSilt),
		})
		cloudEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, radius * 0.22),
			NumberSequenceKeypoint.new(0.5, radius * 0.42),
			NumberSequenceKeypoint.new(1, radius * 0.52),
		})
		cloudEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.85),
			NumberSequenceKeypoint.new(0.3, 0.42),
			NumberSequenceKeypoint.new(0.78, 0.55),
			NumberSequenceKeypoint.new(1, 1),
		})
		cloudEmitter.Lifetime = NumberRange.new(0.65, 1.1)
		cloudEmitter.Speed = NumberRange.new(8, 18)
		cloudEmitter.SpreadAngle = Vector2.new(180, 55)
		cloudEmitter.Rotation = NumberRange.new(0, 360)
		cloudEmitter.RotSpeed = NumberRange.new(-140, 140)
		cloudEmitter.LightInfluence = 0.65
		cloudEmitter.LightEmission = 0.08
		cloudEmitter.Acceleration = Vector3.new(0, 5, 0)
		cloudEmitter.Drag = 2.2
		cloudEmitter:Emit(14)
	end

	-- Emitter 2: High-speed earthen pebbles & cyan wind-grit accents whipping through the storm.
	local gritEmitter = tryCreateBudgetedEmitter(baseRing, true, AssetRegistry.VFX.AeroWisps)
	if gritEmitter ~= nil then
		gritEmitter.Rate = 26
		gritEmitter.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.AeroCyanNeon),
			ColorSequenceKeypoint.new(0.35, PALETTE.TerraGoldNeon),
			ColorSequenceKeypoint.new(1, PALETTE.CharcoalRock),
		})
		gritEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.26),
			NumberSequenceKeypoint.new(0.7, 0.16),
			NumberSequenceKeypoint.new(1, 0),
		})
		gritEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(0.8, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
		gritEmitter.Lifetime = NumberRange.new(0.35, 0.65)
		gritEmitter.Speed = NumberRange.new(18, 34)
		gritEmitter.SpreadAngle = Vector2.new(180, 45)
		gritEmitter.RotSpeed = NumberRange.new(-240, 240)
		gritEmitter.Drag = 3.0
		gritEmitter:Emit(16)
	end

	table.insert(activeVortices, {
		Center = center,
		Radius = radius,
		StartedAt = os.clock(),
		Duration = duration,
		BaseRingPart = baseRing,
		OuterSwirlPart = outerSwirl,
		InnerSiltPart = innerSilt,
		AeroBladeA = aeroBladeA,
		AeroBladeB = aeroBladeB,
		DustCloudEmitter = cloudEmitter,
		WindGritEmitter = gritEmitter,
		EmittingStopped = false,
		Cleaned = false,
	})
end

-- ============================================================================
-- CONSOLIDATED RUNTIME STEP & PAYLOAD DISPATCH
-- ============================================================================

local function stepActiveVFX(dt: number)
	-- 1) Advance flying projectiles.
	for index = #activeProjectiles, 1, -1 do
		local proj = activeProjectiles[index]
		if proj.Cleaned then
			table.remove(activeProjectiles, index)
		else
			proj.Elapsed += dt
			proj.Traveled += proj.Speed * dt

			if proj.Traveled >= proj.TotalDistance or proj.Elapsed >= proj.MaxLifetime then
				cleanupActiveProjectile(proj)
				table.remove(activeProjectiles, index)
			else
				local pos = proj.StartPos + (proj.Direction * proj.Traveled)
				local spinAngle = proj.Elapsed * 16
				local baseCf = CFrame.lookAt(pos, pos + proj.Direction)
				proj.CorePart.CFrame = baseCf * CFrame.Angles(0, 0, spinAngle)
				proj.ShellPart.CFrame = baseCf * CFrame.Angles(0, 0, -spinAngle * 0.7)
				proj.OrbitRingPart.CFrame = baseCf
					* CFrame.new(0, 0, 0.35)
					* CFrame.Angles(math.sin(spinAngle) * 0.25, math.rad(90), spinAngle)
			end
		end
	end

	-- 2) Spin active Duststorm vortices and fade out smoothly at duration end.
	local now = os.clock()
	for index = #activeVortices, 1, -1 do
		local vortex = activeVortices[index]
		if vortex.Cleaned then
			table.remove(activeVortices, index)
		else
			local elapsed = now - vortex.StartedAt
			local remaining = vortex.Duration - elapsed
			if remaining <= 0 then
				cleanupDuststormVortex(vortex)
				table.remove(activeVortices, index)
			else
				local fadeOutWindow = 0.45
				local fadeRatio = if remaining < fadeOutWindow then math.clamp(remaining / fadeOutWindow, 0, 1) else 1

				if remaining < fadeOutWindow and not vortex.EmittingStopped then
					vortex.EmittingStopped = true
					if vortex.DustCloudEmitter ~= nil then
						vortex.DustCloudEmitter.Enabled = false
					end
					if vortex.WindGritEmitter ~= nil then
						vortex.WindGritEmitter.Enabled = false
					end
				end

				local angleA = elapsed * 8.5
				local angleB = -(elapsed * 6.4) + math.pi
				local orbitR = vortex.Radius * 0.74

				vortex.OuterSwirlPart.CFrame = CFrame.new(vortex.Center)
					* CFrame.Angles(math.rad(6) * math.sin(elapsed * 3), angleA * 0.55, 0)
				vortex.OuterSwirlPart.Transparency = 1 - (0.38 * fadeRatio)

				vortex.InnerSiltPart.CFrame = CFrame.new(vortex.Center)
					* CFrame.Angles(0, angleB * 0.75, math.rad(5) * math.cos(elapsed * 4))
				vortex.InnerSiltPart.Transparency = 1 - (0.48 * fadeRatio)

				vortex.BaseRingPart.Transparency = 1 - (0.45 * fadeRatio)

				local posA = vortex.Center
					+ Vector3.new(
						math.cos(angleA) * orbitR,
						0.35 + (math.sin(elapsed * 5.2) * 1.1),
						math.sin(angleA) * orbitR
					)
				local tangentA = Vector3.new(-math.sin(angleA), 0.12, math.cos(angleA))
				vortex.AeroBladeA.CFrame = CFrame.lookAt(posA, posA + tangentA) * CFrame.Angles(0, 0, math.rad(22))
				vortex.AeroBladeA.Transparency = 1 - (0.68 * fadeRatio)

				local posB = vortex.Center
					+ Vector3.new(
						math.cos(angleB) * (orbitR * 0.84),
						-0.5 + (math.cos(elapsed * 4.4) * 0.9),
						math.sin(angleB) * (orbitR * 0.84)
					)
				local tangentB = Vector3.new(math.sin(angleB), -0.1, -math.cos(angleB))
				vortex.AeroBladeB.CFrame = CFrame.lookAt(posB, posB + tangentB) * CFrame.Angles(0, 0, math.rad(-18))
				vortex.AeroBladeB.Transparency = 1 - (0.64 * fadeRatio)
			end
		end
	end

	-- 3) Step bounded camera micro-shake.
	stepCameraShake(dt)
end

local function isValidVFXPayload(candidate: any): boolean
	if type(candidate) ~= "table" then
		return false
	end
	if type(candidate.Kind) ~= "string" or type(candidate.SkillId) ~= "string" or type(candidate.Element) ~= "string" then
		return false
	end
	if type(candidate.CasterUserId) ~= "number" or not isFiniteNumber(candidate.CasterUserId) then
		return false
	end
	if typeof(candidate.Origin) ~= "Vector3" or not isFiniteVector3(candidate.Origin) then
		return false
	end
	if typeof(candidate.TargetPosition) ~= "Vector3" or not isFiniteVector3(candidate.TargetPosition) then
		return false
	end
	if typeof(candidate.Direction) ~= "Vector3" or not isFiniteVector3(candidate.Direction) then
		return false
	end
	if type(candidate.Radius) ~= "number" or not isFiniteNumber(candidate.Radius) or candidate.Radius < 0 then
		return false
	end
	if type(candidate.Duration) ~= "number" or not isFiniteNumber(candidate.Duration) or candidate.Duration < 0 then
		return false
	end
	if candidate.ProjectileSpeed ~= nil then
		if type(candidate.ProjectileSpeed) ~= "number" or not isFiniteNumber(candidate.ProjectileSpeed) then
			return false
		end
	end
	return true
end

local function handleReplicatedSkillVFX(incomingPayload: any)
	if not isValidVFXPayload(incomingPayload) then
		return
	end

	local payload = incomingPayload :: SkillVFXPayload
	local kind: SkillVFXKind = payload.Kind

	if kind == "Projectile" then
		spawnFlameProjectileVFX(payload)
	elseif kind == "Impact" then
		spawnFlameImpactVFX(payload)
	elseif kind == "StoneWall" then
		spawnStoneWallVFX(payload)
	elseif kind == "GaleDash" then
		spawnGaleDashVFX(payload)
	elseif kind == "ReactionDuststorm" then
		spawnDuststormReactionVFX(payload)
	end
end

local function concealServerPlaceholderInstance(inst: Instance)
	if inst:IsA("BasePart") and SERVER_PLACEHOLDER_NAMES[inst.Name] == true then
		-- Hide un-animated server block/ball visuals locally while preserving StoneWallBarrier collision.
		inst.LocalTransparencyModifier = 1
		inst.Transparency = 1
	end
end

local function watchServerEffectsFolder(folder: Folder)
	folder.ChildAdded:Connect(concealServerPlaceholderInstance)
end

local function watchTrainingDummiesFolder(folder: Folder)
	for _, child in folder:GetChildren() do
		if child:IsA("Model") then
			bindTargetHealthMicroFeedback(child)
		end
	end
	folder.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Model") then
			task.defer(function()
				bindTargetHealthMicroFeedback(child)
			end)
		end
	end)
end

local function watchPlayerCharacters(player: Player)
	if player.Character ~= nil then
		bindTargetHealthMicroFeedback(player.Character)
	end
	player.CharacterAdded:Connect(function(character: Model)
		local hum = character:WaitForChild("Humanoid", 5)
		if hum ~= nil and hum:IsA("Humanoid") then
			bindTargetHealthMicroFeedback(character)
		end
	end)
end

function CombatVFXController:Init(_controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	ensureVFXFolders()

	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	replicateSkillVFXRemote = remotesFolder:WaitForChild("ReplicateSkillVFX") :: RemoteEvent
end

function CombatVFXController:Start()
	if isStarted then
		return
	end
	isStarted = true

	local remote = replicateSkillVFXRemote
	if remote ~= nil then
		remote.OnClientEvent:Connect(handleReplicatedSkillVFX)
	end

	-- Watch server combat effects folder to hide static server placeholder parts cleanly on this client.
	local existingEffects = Workspace:FindFirstChild("AetherCombatEffects")
	if existingEffects ~= nil and existingEffects:IsA("Folder") then
		watchServerEffectsFolder(existingEffects)
	end

	-- Watch Studio Training Dummies + Player Characters for hit-flash & micro-feedback.
	local dummyFolderName = Config.Combat.TrainingDummy.FolderName
	local existingDummies = Workspace:FindFirstChild(dummyFolderName)
	if existingDummies ~= nil and existingDummies:IsA("Folder") then
		watchTrainingDummiesFolder(existingDummies)
	end

	Workspace.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Folder") then
			if child.Name == "AetherCombatEffects" then
				watchServerEffectsFolder(child)
			elseif child.Name == dummyFolderName then
				watchTrainingDummiesFolder(child)
			end
		end
	end)

	for _, player in Players:GetPlayers() do
		watchPlayerCharacters(player)
	end
	Players.PlayerAdded:Connect(watchPlayerCharacters)

	RunService.Heartbeat:Connect(stepActiveVFX)
end

return CombatVFXController
