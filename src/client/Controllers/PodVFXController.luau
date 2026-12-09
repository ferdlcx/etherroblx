--!strict
-- Client-only 3D Ritual Animation & Cinematic Camera Controller for Citadel `InstallPod` pedestals (Fase 5):
--   * Listens to RemoteEvent `PodState(podId, state)` ("Idle", "Installing", "Installed", "Uninstalling", "Uninstalled").
--   * Strictly targets contract Parts on Model `InstallPod` (docs/CONTRACTS.md §3):
--       - `StandPoint`  : Hunter ritual floor seal in front of pedestal
--       - `GlassLid`    : Translucent crystal/light protective ritual dome (tweens open -> seals over binder -> pulses)
--       - `CTPort`      : Gold-framed Skill Card socket cradle where the 3D CT card slots in on `PodInsert`
--       - `PodLight`    : Floating spell rune crystal crest that ignites in the exact CT card Element color
--       - `InteractPart`: Pedestal prompt anchor
--   * Supports `AssetRegistry.Animations.PodInstall` with `GetMarkerReachedSignal("PodInsert")` (docs/CONTRACTS.md §7)
--     and full procedural R15/R6 character pose + 3D Skill Card flight fallback when `rbxassetid://0`.
--   * Smooth cinematic camera framing the local Hunter's pedestal during their active Install/Uninstall ritual,
--     with wall-occlusion raycast protection and seamless blend back to `Enum.CameraType.Custom`.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetRegistry = require(Shared:WaitForChild("AssetRegistry"))
local Config = require(Shared:WaitForChild("Config"))
local ItemCatalog = require(Shared:WaitForChild("ItemCatalog"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local ProfileController = require(script.Parent:WaitForChild("ProfileController"))

export type Element = ItemTypes.Element
export type Rarity = ItemTypes.Rarity
export type ProfileSnapshot = ItemTypes.ProfileSnapshot
export type PodStateName = "Idle" | "Installing" | "Installed" | "Uninstalling" | "Uninstalled"
export type PodInsertListener = (podId: string, character: Model?, element: Element) -> ()

export type RitualCardContext = {
	PodId: string,
	Action: "Install" | "Uninstall",
	ItemUuid: string?,
	ItemId: string?,
	Element: Element,
	Rarity: Rarity,
	SlotIndex: number?,
	RequestedAt: number,
}

type PodUIContextProvider = {
	GetRitualCardContext: ((self: any, podId: string) -> RitualCardContext?)?,
	IsOpenOnPod: ((self: any, podId: string) -> boolean)?,
}

type CharacterJointSet = {
	IsR15: boolean,
	RightArm: Motor6D?,
	LeftArm: Motor6D?,
	Torso: Motor6D?,
}

type SavedMotorMap = { [Motor6D]: CFrame }

type PodBaseSnapshot = {
	Model: Model,
	GlassLid: BasePart?,
	GlassLidCFrame: CFrame,
	GlassLidSize: Vector3,
	GlassLidColor: Color3,
	GlassLidTransparency: number,
	PodLight: BasePart?,
	PodLightCFrame: CFrame,
	PodLightSize: Vector3,
	PodLightColor: Color3,
	PodLightTransparency: number,
	RuneLight: PointLight?,
	RuneLightColor: Color3,
	RuneLightBrightness: number,
	RuneLightRange: number,
	RuneMotes: ParticleEmitter?,
	RuneMotesColor: ColorSequence,
	RuneMotesRate: number,
	CTPort: BasePart?,
	CTPortRecess: BasePart?,
	CTPortRecessColor: Color3,
	CTPortRecessTransparency: number,
	StandPoint: BasePart?,
	StandSealRing: BasePart?,
	StandSealColor: Color3,
	StandSealTransparency: number,
	AltarFrameCF: CFrame,
}

type CardVisualAssembly = {
	Root: Part,
	Parts: { { Part: BasePart, Offset: CFrame } },
	Light: PointLight,
	Motes: ParticleEmitter,
}

type ActivePodRitual = {
	PodId: string,
	PodModel: Model,
	Base: PodBaseSnapshot,
	Mode: "Install" | "Uninstall",
	State: PodStateName,
	Element: Element,
	Rarity: Rarity,
	ItemId: string?,
	ElementColor: Color3,
	ElementAccent: Color3,
	RarityColor: Color3,
	IsLocalOccupant: boolean,
	Character: Model?,
	StartedAt: number,
	Duration: number,
	InsertTimeOffset: number,
	InsertTriggered: boolean,
	InsertTriggeredAt: number?,
	CompletedAt: number?,
	Container: Folder,
	Card: CardVisualAssembly?,
	CardStartCF: CFrame,
	CardSlotCF: CFrame,
	AnimTrack: AnimationTrack?,
	SavedMotors: SavedMotorMap,
	Joints: CharacterJointSet?,
	ActiveTweens: { Tween },
	Connections: { RBXScriptConnection },
	CrystalSpinRad: number,
	Cleaned: boolean,
}

type CameraRigState = {
	Active: boolean,
	PodId: string?,
	BlendingOut: boolean,
	BlendStartedAt: number,
	BlendDuration: number,
	OriginCFrame: CFrame,
	OriginFov: number,
	CurrentCFrame: CFrame,
	CurrentFov: number,
	TargetCFrame: CFrame,
	TargetFov: number,
	SavedSubjectCFrame: CFrame?,
}

local VALID_POD_STATES: { [string]: PodStateName } = {
	Idle = "Idle",
	Installing = "Installing",
	Installed = "Installed",
	Uninstalling = "Uninstalling",
	Uninstalled = "Uninstalled",
}

local PALETTE = {
	ParchmentCream = Color3.fromRGB(248, 239, 216),
	RelicGold = Color3.fromRGB(228, 188, 86),
	WarmIvory = Color3.fromRGB(255, 248, 224),
	PureWhite = Color3.fromRGB(255, 255, 255),
	BinderEmerald = Color3.fromRGB(46, 122, 84),
	RitualDomeTint = Color3.fromRGB(248, 234, 184),
	RuneAzure = Color3.fromRGB(112, 222, 242),
}

local CLIENT_VFX_FOLDER_NAME = "PodVFX_Client"
local CAMERA_BIND_NAME = "AetherPodCinematicCamera"

local PodVFXController = {}

local localPlayer = Players.LocalPlayer
local podStateRemote: RemoteEvent? = nil
local podUIProvider: PodUIContextProvider? = nil
local vfxFolder: Folder? = nil

local podBaseCache: { [Model]: PodBaseSnapshot } = {}
local activeRitualsByPodId: { [string]: ActivePodRitual } = {}
local podInsertListeners: { PodInsertListener } = {}
local poseRestoreTokens: { [Model]: number } = {}
local resetTokenByPodId: { [string]: number } = {}
local latestSnapshot: ProfileSnapshot? = nil

local cameraState: CameraRigState = {
	Active = false,
	PodId = nil,
	BlendingOut = false,
	BlendStartedAt = 0,
	BlendDuration = 0.45,
	OriginCFrame = CFrame.identity,
	OriginFov = 70,
	CurrentCFrame = CFrame.identity,
	CurrentFov = 70,
	TargetCFrame = CFrame.identity,
	TargetFov = 56,
	SavedSubjectCFrame = nil,
}

local isCameraBound = false
local isInitialized = false
local isStarted = false

local function isUsableAssetId(assetId: string?): boolean
	return type(assetId) == "string" and assetId ~= "" and assetId ~= AssetRegistry.Placeholder
end

local function ensureClientVFXFolder(): Folder
	if vfxFolder ~= nil and vfxFolder.Parent == Workspace then
		return vfxFolder
	end
	local existing = Workspace:FindFirstChild(CLIENT_VFX_FOLDER_NAME)
	if existing ~= nil and existing:IsA("Folder") then
		vfxFolder = existing
		return existing
	end
	local created = Instance.new("Folder")
	created.Name = CLIENT_VFX_FOLDER_NAME
	created.Parent = Workspace
	vfxFolder = created
	return created
end

local function cancelTweenList(tweens: { Tween })
	for _, tw in tweens do
		tw:Cancel()
	end
	table.clear(tweens)
end

local function trackTween(list: { Tween }, tween: Tween): Tween
	table.insert(list, tween)
	return tween
end

local function easeOutQuint(t: number): number
	local clamped = math.clamp(t, 0, 1)
	local inv = 1 - clamped
	return 1 - (inv * inv * inv * inv * inv)
end

local function easeInOutSine(t: number): number
	local clamped = math.clamp(t, 0, 1)
	return -(math.cos(math.pi * clamped) - 1) * 0.5
end

local function createTransientPart(props: {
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
	part.Anchored = true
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

local function playSpatialSoundIfConfigured(soundId: string?, parent: Instance, volume: number, playbackSpeed: number)
	if not isUsableAssetId(soundId) then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = "PodRitualSpatialSFX"
	sound.SoundId = soundId :: string
	sound.Volume = volume
	sound.PlaybackSpeed = playbackSpeed
	sound.RollOffMaxDistance = 90
	sound.RollOffMinDistance = 10
	sound.Parent = parent
	sound:Play()
	sound.Ended:Once(function()
		if sound.Parent ~= nil then
			sound:Destroy()
		end
	end)
end

local function findInstallPodModel(podId: string): Model?
	if podId == "" then
		return nil
	end

	local podsFolder = Workspace:FindFirstChild(Config.Install.FolderName, true)
	if podsFolder ~= nil then
		for _, child in podsFolder:GetChildren() do
			if child:IsA("Model") and child:GetAttribute("PodId") == podId then
				return child
			end
		end
	end

	for _, desc in Workspace:GetDescendants() do
		if desc:IsA("Model") and desc.Name == "InstallPod" and desc:GetAttribute("PodId") == podId then
			return desc
		end
	end

	return nil
end

local function computeUprightAltarFrame(podModel: Model, standPoint: BasePart?, glassLid: BasePart?, interactPart: BasePart?): CFrame
	local centerPos: Vector3
	if glassLid ~= nil then
		centerPos = glassLid.Position
	elseif podModel.PrimaryPart ~= nil then
		centerPos = podModel.PrimaryPart.Position
	else
		centerPos = podModel:GetPivot().Position
	end

	local floorY = if standPoint ~= nil
		then standPoint.Position.Y - (standPoint.Size.Y * 0.5)
		else centerPos.Y - 3.95
	local baseOrigin = Vector3.new(centerPos.X, floorY, centerPos.Z)

	local frontRefPos: Vector3? = nil
	if standPoint ~= nil then
		frontRefPos = standPoint.Position
	elseif interactPart ~= nil then
		frontRefPos = interactPart.Position
	end

	local toPlayerDir = Vector3.new(0, 0, -1)
	if frontRefPos ~= nil then
		local flat = Vector3.new(frontRefPos.X - baseOrigin.X, 0, frontRefPos.Z - baseOrigin.Z)
		if flat.Magnitude > 0.05 then
			toPlayerDir = flat.Unit
		end
	end

	-- LookVector (-Z in local space) points horizontally from the pedestal center toward `StandPoint` (the Hunter).
	return CFrame.lookAt(baseOrigin, baseOrigin + toPlayerDir, Vector3.yAxis)
end

local function capturePodBaseSnapshot(podModel: Model): PodBaseSnapshot
	local cached = podBaseCache[podModel]
	if cached ~= nil then
		return cached
	end

	local glassLidInst = podModel:FindFirstChild("GlassLid", true)
	local glassLid = if glassLidInst ~= nil and glassLidInst:IsA("BasePart") then glassLidInst else nil

	local podLightInst = podModel:FindFirstChild("PodLight", true)
	local podLight = if podLightInst ~= nil and podLightInst:IsA("BasePart") then podLightInst else nil

	local ctPortInst = podModel:FindFirstChild("CTPort", true)
	local ctPort = if ctPortInst ~= nil and ctPortInst:IsA("BasePart") then ctPortInst else nil

	local recessInst = podModel:FindFirstChild("CTPortRecess", true)
	local ctPortRecess = if recessInst ~= nil and recessInst:IsA("BasePart") then recessInst else nil

	local standInst = podModel:FindFirstChild("StandPoint", true)
	local standPoint = if standInst ~= nil and standInst:IsA("BasePart") then standInst else nil

	local sealInst = podModel:FindFirstChild("StandSealRing", true)
	local standSeal = if sealInst ~= nil and sealInst:IsA("BasePart") then sealInst else nil

	local interactInst = podModel:FindFirstChild("InteractPart", true)
	local interactPart = if interactInst ~= nil and interactInst:IsA("BasePart") then interactInst else nil

	local runeLight: PointLight? = nil
	local runeMotes: ParticleEmitter? = nil
	if podLight ~= nil then
		runeLight = podLight:FindFirstChildOfClass("PointLight")
		runeMotes = podLight:FindFirstChildOfClass("ParticleEmitter")
	end

	local altarFrameCF = computeUprightAltarFrame(podModel, standPoint, glassLid, interactPart)

	local snap: PodBaseSnapshot = {
		Model = podModel,
		GlassLid = glassLid,
		GlassLidCFrame = if glassLid ~= nil then glassLid.CFrame else altarFrameCF * CFrame.new(0, 3.95, 0),
		GlassLidSize = if glassLid ~= nil then glassLid.Size else Vector3.new(3.75, 3.25, 3.75),
		GlassLidColor = if glassLid ~= nil then glassLid.Color else PALETTE.RitualDomeTint,
		GlassLidTransparency = if glassLid ~= nil then glassLid.Transparency else 0.78,
		PodLight = podLight,
		PodLightCFrame = if podLight ~= nil then podLight.CFrame else altarFrameCF * CFrame.new(0, 4.75, -0.55),
		PodLightSize = if podLight ~= nil then podLight.Size else Vector3.new(0.72, 1.15, 0.72),
		PodLightColor = if podLight ~= nil then podLight.Color else PALETTE.RuneAzure,
		PodLightTransparency = if podLight ~= nil then podLight.Transparency else 0.08,
		RuneLight = runeLight,
		RuneLightColor = if runeLight ~= nil then runeLight.Color else PALETTE.RuneAzure,
		RuneLightBrightness = if runeLight ~= nil then runeLight.Brightness else 1.6,
		RuneLightRange = if runeLight ~= nil then runeLight.Range else 16,
		RuneMotes = runeMotes,
		RuneMotesColor = if runeMotes ~= nil
			then runeMotes.Color
			else ColorSequence.new(PALETTE.RitualDomeTint, PALETTE.RuneAzure),
		RuneMotesRate = if runeMotes ~= nil then runeMotes.Rate else 7,
		CTPort = ctPort,
		CTPortRecess = ctPortRecess,
		CTPortRecessColor = if ctPortRecess ~= nil then ctPortRecess.Color else PALETTE.RuneAzure,
		CTPortRecessTransparency = if ctPortRecess ~= nil then ctPortRecess.Transparency else 0.25,
		StandPoint = standPoint,
		StandSealRing = standSeal,
		StandSealColor = if standSeal ~= nil then standSeal.Color else PALETTE.RelicGold,
		StandSealTransparency = if standSeal ~= nil then standSeal.Transparency else 0.18,
		AltarFrameCF = altarFrameCF,
	}

	podBaseCache[podModel] = snap
	podModel.AncestryChanged:Connect(function(_, parent: Instance?)
		if parent == nil then
			podBaseCache[podModel] = nil
		end
	end)

	return snap
end

local function getCharacterRoot(character: Model?): BasePart?
	if character == nil or character.Parent == nil then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		return root
	end
	return character.PrimaryPart
end

local function resolveRitualOccupant(
	podId: string,
	base: PodBaseSnapshot,
	uiContext: RitualCardContext?
): (boolean, Model?)
	local standPos = if base.StandPoint ~= nil
		then base.StandPoint.Position
		else (base.AltarFrameCF * CFrame.new(0, 0.12, -4.1)).Position
	local maxRange = Config.Install.InteractDistance + 2.5

	if localPlayer ~= nil then
		local localChar = localPlayer.Character
		local localRoot = getCharacterRoot(localChar)
		if localRoot ~= nil and (localRoot.Position - standPos).Magnitude <= maxRange then
			local hasRecentClaim = uiContext ~= nil and (os.clock() - uiContext.RequestedAt) <= 4.0
			local uiOpenHere = podUIProvider ~= nil
				and type(podUIProvider.IsOpenOnPod) == "function"
				and (podUIProvider :: any):IsOpenOnPod(podId) == true
			if hasRecentClaim or uiOpenHere then
				return true, localChar
			end
		end
	end

	-- Otherwise find the closest alive Hunter standing near StandPoint (could be another player or local player via Studio test)
	local closestPlayer: Player? = nil
	local closestChar: Model? = nil
	local bestDist = maxRange
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local root = getCharacterRoot(char)
		if root ~= nil then
			local dist = (root.Position - standPos).Magnitude
			if dist <= bestDist then
				bestDist = dist
				closestPlayer = player
				closestChar = char
			end
		end
	end

	local isLocal = (localPlayer ~= nil and closestPlayer == localPlayer and uiContext ~= nil)
	return isLocal, closestChar
end

local function resolveRitualCardAppearance(
	podId: string,
	mode: "Install" | "Uninstall",
	uiContext: RitualCardContext?
): (Element, Rarity, string?)
	if uiContext ~= nil then
		return uiContext.Element, uiContext.Rarity, uiContext.ItemId
	end

	local snap = latestSnapshot or ProfileController:GetSnapshot()
	if snap ~= nil then
		if mode == "Uninstall" then
			for slotIdx = 1, Config.CTSlots do
				local boundUuid = snap.Loadout.CT[tostring(slotIdx)]
				if boundUuid ~= nil then
					local item = snap.Items[boundUuid]
					if item ~= nil and item.Pillar == "CT" then
						return item.Element, item.Rarity, item.Id
					end
				end
			end
		else
			for _, uuid in snap.Inventory do
				local item = snap.Items[uuid]
				if item ~= nil and item.Pillar == "CT" and item.Integrity > 0 then
					return item.Element, item.Rarity, item.Id
				end
			end
		end
	end

	-- Graceful fallback for distant observers watching another player's pedestal
	local _ = podId
	return "LUX", "PROTO", nil
end

local function findCharacterJoints(character: Model): CharacterJointSet?
	local upperTorso = character:FindFirstChild("UpperTorso")
	local rightUpperArm = character:FindFirstChild("RightUpperArm")
	local leftUpperArm = character:FindFirstChild("LeftUpperArm")
	if upperTorso ~= nil and rightUpperArm ~= nil then
		local rightShoulder = rightUpperArm:FindFirstChild("RightShoulder")
		local leftShoulder = if leftUpperArm ~= nil then leftUpperArm:FindFirstChild("LeftShoulder") else nil
		local waist = upperTorso:FindFirstChild("Waist")
		return {
			IsR15 = true,
			RightArm = if rightShoulder ~= nil and rightShoulder:IsA("Motor6D") then rightShoulder else nil,
			LeftArm = if leftShoulder ~= nil and leftShoulder:IsA("Motor6D") then leftShoulder else nil,
			Torso = if waist ~= nil and waist:IsA("Motor6D") then waist else nil,
		}
	end

	local torso = character:FindFirstChild("Torso")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if torso ~= nil and torso:IsA("BasePart") then
		local rightShoulder = torso:FindFirstChild("Right Shoulder")
		local leftShoulder = torso:FindFirstChild("Left Shoulder")
		local rootJoint = if rootPart ~= nil then rootPart:FindFirstChild("RootJoint") else nil
		return {
			IsR15 = false,
			RightArm = if rightShoulder ~= nil and rightShoulder:IsA("Motor6D") then rightShoulder else nil,
			LeftArm = if leftShoulder ~= nil and leftShoulder:IsA("Motor6D") then leftShoulder else nil,
			Torso = if rootJoint ~= nil and rootJoint:IsA("Motor6D") then rootJoint else nil,
		}
	end

	return nil
end

local function captureBaseMotor(saved: SavedMotorMap, motor: Motor6D?)
	if motor ~= nil and saved[motor] == nil then
		saved[motor] = motor.C0
	end
end

local function restoreCharacterPose(character: Model?, saved: SavedMotorMap, immediate: boolean)
	if character == nil then
		return
	end
	local hasAny = false
	for _ in saved do
		hasAny = true
		break
	end
	if not hasAny then
		return
	end

	local token = (poseRestoreTokens[character] or 0) + 1
	poseRestoreTokens[character] = token

	local recoverSeconds = Config.VFX.PoseRecoverSeconds or 0.24
	for motor, baseC0 in saved do
		if motor.Parent ~= nil then
			if immediate or character.Parent == nil then
				motor.C0 = baseC0
			else
				TweenService:Create(
					motor,
					TweenInfo.new(recoverSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ C0 = baseC0 }
				):Play()
			end
		end
	end

	if not immediate and character.Parent ~= nil then
		task.delay(recoverSeconds + 0.05, function()
			if poseRestoreTokens[character] ~= token then
				return
			end
			for motor, baseC0 in saved do
				if motor.Parent ~= nil then
					motor.C0 = baseC0
				end
			end
		end)
	end
end

local function applyProceduralCardDrawPose(ritual: ActivePodRitual)
	local character = ritual.Character
	if character == nil or character.Parent == nil then
		return
	end
	local joints = findCharacterJoints(character)
	if joints == nil then
		return
	end
	ritual.Joints = joints
	poseRestoreTokens[character] = (poseRestoreTokens[character] or 0) + 1

	captureBaseMotor(ritual.SavedMotors, joints.RightArm)
	captureBaseMotor(ritual.SavedMotors, joints.LeftArm)
	captureBaseMotor(ritual.SavedMotors, joints.Torso)

	local drawInfo = TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	if joints.IsR15 then
		if joints.RightArm ~= nil then
			local base = ritual.SavedMotors[joints.RightArm]
			if base ~= nil then
				trackTween(
					ritual.ActiveTweens,
					TweenService:Create(joints.RightArm, drawInfo, {
						C0 = base * CFrame.new(-0.04, 0.04, -0.08) * CFrame.Angles(math.rad(68), math.rad(18), math.rad(-14)),
					})
				):Play()
			end
		end
		if joints.LeftArm ~= nil then
			local base = ritual.SavedMotors[joints.LeftArm]
			if base ~= nil then
				trackTween(
					ritual.ActiveTweens,
					TweenService:Create(joints.LeftArm, drawInfo, {
						C0 = base * CFrame.Angles(math.rad(26), math.rad(-12), math.rad(-10)),
					})
				):Play()
			end
		end
	else
		if joints.RightArm ~= nil then
			local base = ritual.SavedMotors[joints.RightArm]
			if base ~= nil then
				trackTween(
					ritual.ActiveTweens,
					TweenService:Create(joints.RightArm, drawInfo, {
						C0 = base * CFrame.Angles(math.rad(-10), math.rad(-16), math.rad(68)),
					})
				):Play()
			end
		end
	end
end

local function applyProceduralCardInsertPose(ritual: ActivePodRitual)
	local joints = ritual.Joints
	if joints == nil then
		return
	end

	local insertInfo = TweenInfo.new(0.26, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	if joints.IsR15 then
		if joints.RightArm ~= nil then
			local base = ritual.SavedMotors[joints.RightArm]
			if base ~= nil then
				trackTween(
					ritual.ActiveTweens,
					TweenService:Create(joints.RightArm, insertInfo, {
						C0 = base * CFrame.new(0.02, 0.08, -0.18) * CFrame.Angles(math.rad(96), math.rad(6), math.rad(-4)),
					})
				):Play()
			end
		end
		if joints.Torso ~= nil then
			local base = ritual.SavedMotors[joints.Torso]
			if base ~= nil then
				trackTween(
					ritual.ActiveTweens,
					TweenService:Create(joints.Torso, insertInfo, {
						C0 = base * CFrame.Angles(math.rad(-8), math.rad(-6), 0),
					})
				):Play()
			end
		end
	else
		if joints.RightArm ~= nil then
			local base = ritual.SavedMotors[joints.RightArm]
			if base ~= nil then
				trackTween(
					ritual.ActiveTweens,
					TweenService:Create(joints.RightArm, insertInfo, {
						C0 = base * CFrame.Angles(math.rad(4), math.rad(-6), math.rad(96)),
					})
				):Play()
			end
		end
	end
end

local function buildRitualSkillCard3D(
	parent: Instance,
	initialCF: CFrame,
	element: Element,
	rarity: Rarity,
	itemId: string?
): CardVisualAssembly
	local elemVisual = ItemCatalog.GetElementVisual(element)
	local rarityVisual = ItemCatalog.GetRarityVisual(rarity)

	-- Sized to fit snugly inside `CTPort` (0.86 x 0.12 x 1.24) & `CTPortRecess` (0.70 x 0.06 x 1.08)
	local cardRoot = createTransientPart({
		Name = "GreedIslandSkillCard",
		Size = Vector3.new(0.68, 0.045, 1.02),
		CFrame = initialCF,
		Color = PALETTE.ParchmentCream,
		Material = Enum.Material.SmoothPlastic,
		Parent = parent,
	})

	local foilBorder = createTransientPart({
		Name = "CardFoilFrame",
		Size = Vector3.new(0.72, 0.036, 1.06),
		CFrame = initialCF,
		Color = rarityVisual.Color:Lerp(PALETTE.RelicGold, 0.45),
		Material = Enum.Material.Foil,
		Parent = parent,
	})

	local elemSeal = createTransientPart({
		Name = "CardElementJewel",
		Size = Vector3.new(0.38, 0.052, 0.46),
		CFrame = initialCF * CFrame.new(0, 0.008, -0.08),
		Color = elemVisual.Color,
		Material = Enum.Material.Neon,
		Transparency = 0.08,
		Parent = parent,
	})

	-- Crisp miniature Greed Island Card face rendered on top (+Y) face of the 3D card
	local surfaceGui = Instance.new("SurfaceGui")
	surfaceGui.Name = "CardFaceGui"
	surfaceGui.Face = Enum.NormalId.Top
	surfaceGui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	surfaceGui.CanvasSize = Vector2.new(170, 255)
	surfaceGui.LightInfluence = 0.25
	surfaceGui.Brightness = 1.25
	surfaceGui.Parent = cardRoot

	local borderBox = Instance.new("Frame")
	borderBox.Size = UDim2.new(1, -12, 1, -12)
	borderBox.Position = UDim2.fromOffset(6, 6)
	borderBox.BackgroundColor3 = Color3.fromRGB(36, 40, 48)
	borderBox.BorderSizePixel = 0
	borderBox.Parent = surfaceGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = borderBox

	local stroke = Instance.new("UIStroke")
	stroke.Color = elemVisual.Color
	stroke.Thickness = 4
	stroke.Parent = borderBox

	local glyphLabel = Instance.new("TextLabel")
	glyphLabel.Size = UDim2.new(1, -12, 0.46, 0)
	glyphLabel.Position = UDim2.new(0, 6, 0.16, 0)
	glyphLabel.BackgroundTransparency = 1
	glyphLabel.Font = Enum.Font.GothamBlack
	glyphLabel.TextScaled = true
	glyphLabel.TextColor3 = elemVisual.AccentColor
	glyphLabel.Text = elemVisual.Glyph
	glyphLabel.Parent = borderBox

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Size = UDim2.new(1, -16, 0.22, 0)
	titleLabel.Position = UDim2.new(0, 8, 0.68, 0)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextScaled = true
	titleLabel.TextColor3 = PALETTE.ParchmentCream
	titleLabel.Text = if itemId ~= nil then string.upper(ItemCatalog.GetShortDisplayName(itemId)) else elemVisual.Label
	titleLabel.Parent = borderBox

	local cardLight = Instance.new("PointLight")
	cardLight.Name = "CardElementGlow"
	cardLight.Color = elemVisual.Color
	cardLight.Brightness = 1.65
	cardLight.Range = 7
	cardLight.Shadows = false
	cardLight.Parent = cardRoot

	local motes = Instance.new("ParticleEmitter")
	motes.Name = "CardSpellMotes"
	motes.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, elemVisual.AccentColor),
		ColorSequenceKeypoint.new(1, elemVisual.Color),
	})
	motes.LightEmission = 0.85
	motes.LightInfluence = 0.1
	motes.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.6, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	motes.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.13),
		NumberSequenceKeypoint.new(1, 0),
	})
	motes.Rate = 18
	motes.Lifetime = NumberRange.new(0.45, 0.85)
	motes.Speed = NumberRange.new(0.5, 1.5)
	motes.SpreadAngle = Vector2.new(180, 180)
	motes.Acceleration = Vector3.new(0, 1.6, 0)
	motes.Parent = cardRoot

	return {
		Root = cardRoot,
		Parts = {
			{ Part = foilBorder, Offset = CFrame.new(0, -0.002, 0) },
			{ Part = elemSeal, Offset = CFrame.new(0, 0.008, -0.08) },
		},
		Light = cardLight,
		Motes = motes,
	}
end

local function setCardAssemblyCFrame(card: CardVisualAssembly, cf: CFrame)
	card.Root.CFrame = cf
	for _, entry in card.Parts do
		if entry.Part.Parent ~= nil then
			entry.Part.CFrame = cf * entry.Offset
		end
	end
end

local function resolveCardHandOriginCF(ritual: ActivePodRitual): CFrame
	local character = ritual.Character
	local slotPos = ritual.CardSlotCF.Position
	if character ~= nil and character.Parent ~= nil then
		local rightHand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
		if rightHand ~= nil and rightHand:IsA("BasePart") then
			local handPos = rightHand.Position + Vector3.new(0, 0.32, 0)
			local lookDir = (slotPos - handPos)
			if lookDir.Magnitude > 0.1 then
				return CFrame.lookAt(handPos, slotPos, Vector3.yAxis) * CFrame.Angles(math.rad(28), 0, 0)
			end
		end
		local root = getCharacterRoot(character)
		if root ~= nil then
			local chestPos = (root.CFrame * CFrame.new(0.45, 0.85, -1.35)).Position
			return CFrame.lookAt(chestPos, slotPos, Vector3.yAxis) * CFrame.Angles(math.rad(24), 0, 0)
		end
	end

	-- Fallback when no character model is nearby: hover cleanly above StandPoint facing CTPort
	local fallbackPos = (ritual.Base.AltarFrameCF * CFrame.new(0.35, 3.85, -2.55)).Position
	return CFrame.lookAt(fallbackPos, slotPos, Vector3.yAxis) * CFrame.Angles(math.rad(24), 0, 0)
end

local function resolveCardPortTargetCF(base: PodBaseSnapshot): CFrame
	local ctPort = base.CTPort
	if ctPort ~= nil then
		local slotAttach = ctPort:FindFirstChild("CardSlotAttachment")
		if slotAttach ~= nil and slotAttach:IsA("Attachment") then
			return slotAttach.WorldCFrame
		end
		return ctPort.CFrame * CFrame.new(0, 0.085, 0)
	end
	return base.AltarFrameCF * CFrame.new(0.72, 3.68, 0)
end

local function emitAltarShockwaveRing(container: Folder, originCF: CFrame, color: Color3, startDiam: number, endDiam: number, duration: number)
	local ring = createTransientPart({
		Name = "PodSpellPulseRing",
		Size = Vector3.new(0.08, startDiam, startDiam),
		CFrame = originCF * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Material = Enum.Material.Neon,
		Transparency = 0.18,
		Shape = Enum.PartType.Cylinder,
		Parent = container,
	})
	local tw = TweenService:Create(
		ring,
		TweenInfo.new(duration, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.03, endDiam, endDiam),
			Transparency = 1,
		}
	)
	tw:Play()
	tw.Completed:Once(function()
		if ring.Parent ~= nil then
			ring:Destroy()
		end
	end)
end

local function applyPodLightElementIgnition(ritual: ActivePodRitual, intensityScale: number)
	local base = ritual.Base
	local podLight = base.PodLight
	local elemColor = ritual.ElementColor
	local accentColor = ritual.ElementAccent
	local tweenInfo = TweenInfo.new(0.34, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	if podLight ~= nil then
		trackTween(
			ritual.ActiveTweens,
			TweenService:Create(podLight, tweenInfo, {
				Color = elemColor:Lerp(accentColor, 0.25),
				Transparency = 0.02,
			})
		):Play()
	end

	if base.RuneLight ~= nil then
		trackTween(
			ritual.ActiveTweens,
			TweenService:Create(base.RuneLight, tweenInfo, {
				Color = elemColor:Lerp(accentColor, 0.35),
				Brightness = math.max(base.RuneLightBrightness, 3.5 * intensityScale),
				Range = math.max(base.RuneLightRange, 22 * intensityScale),
			})
		):Play()
	end

	if base.RuneMotes ~= nil then
		base.RuneMotes.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, accentColor),
			ColorSequenceKeypoint.new(1, elemColor),
		})
		base.RuneMotes.Rate = math.round(24 * intensityScale)
	end

	if base.CTPortRecess ~= nil then
		trackTween(
			ritual.ActiveTweens,
			TweenService:Create(base.CTPortRecess, tweenInfo, {
				Color = elemColor,
				Transparency = 0.06,
			})
		):Play()
	end

	if base.StandSealRing ~= nil then
		trackTween(
			ritual.ActiveTweens,
			TweenService:Create(base.StandSealRing, tweenInfo, {
				Color = elemColor:Lerp(PALETTE.RelicGold, 0.35),
				Transparency = 0.05,
			})
		):Play()
	end
end

local function firePodInsertMarker(ritual: ActivePodRitual)
	if ritual.Cleaned or ritual.InsertTriggered then
		return
	end
	ritual.InsertTriggered = true
	ritual.InsertTriggeredAt = os.clock()

	local character = ritual.Character
	if character ~= nil and character.Parent ~= nil then
		character:SetAttribute("LastAnimMarker", "PodInsert")
	end
	for _, listener in podInsertListeners do
		task.spawn(listener, ritual.PodId, character, ritual.Element)
	end

	if ritual.AnimTrack == nil then
		applyProceduralCardInsertPose(ritual)
	end

	-- `GlassLid` descends back over the open Card Binder to seal the Skill Card inside a glowing elemental dome!
	local base = ritual.Base
	if base.GlassLid ~= nil then
		local sealDomeColor = base.GlassLidColor:Lerp(ritual.ElementAccent, 0.55)
		trackTween(
			ritual.ActiveTweens,
			TweenService:Create(
				base.GlassLid,
				TweenInfo.new(0.46, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{
					CFrame = base.GlassLidCFrame,
					Size = base.GlassLidSize * 1.02,
					Color = sealDomeColor,
					Transparency = 0.48,
				}
			)
		):Play()
	end

	-- `PodLight` ignites vividly in the CT card's Element color right as the card enters `CTPort`
	applyPodLightElementIgnition(ritual, 1.0)

	-- Crisp golden-elemental seal ring pulse around `CTPort`
	emitAltarShockwaveRing(ritual.Container, ritual.CardSlotCF, ritual.ElementAccent, 0.8, 3.8, 0.42)
	if base.PodLight ~= nil then
		playSpatialSoundIfConfigured(AssetRegistry.Sounds.PodInstall, base.PodLight, 0.55, 1.06)
	end
end

local function startCharacterPodAnimation(ritual: ActivePodRitual)
	local character = ritual.Character
	local animId = AssetRegistry.Animations.PodInstall

	if character ~= nil and character.Parent ~= nil and isUsableAssetId(animId) then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local animator = if humanoid ~= nil then humanoid:FindFirstChildOfClass("Animator") else nil
		if animator ~= nil then
			local animation = Instance.new("Animation")
			animation.AnimationId = animId
			local ok, trackOrErr = pcall(function()
				return animator:LoadAnimation(animation)
			end)
			animation:Destroy()
			if ok and trackOrErr ~= nil then
				local track = trackOrErr :: AnimationTrack
				track.Priority = Enum.AnimationPriority.Action2
				ritual.AnimTrack = track
				if ritual.Mode == "Install" then
					table.insert(
						ritual.Connections,
						track:GetMarkerReachedSignal("PodInsert"):Connect(function()
							firePodInsertMarker(ritual)
						end)
					)
				end
				track:Play(0.12)
				return
			end
		end
	end

	-- Procedural fallback when AssetRegistry.Animations.PodInstall == "rbxassetid://0"
	applyProceduralCardDrawPose(ritual)
end

local function computeSafeCinematicCameraCFrame(ritual: ActivePodRitual, progressAlpha: number): CFrame
	local base = ritual.Base
	local altarCF = base.AltarFrameCF

	-- Smooth 3/4 diagonal framing: shows Hunter at StandPoint (-Z) slotting the card into CTPort + glowing GlassLid & PodLight
	local dollyAlpha = easeInOutSine(progressAlpha)
	local localOffset = Vector3.new(3.95, 5.30, -6.25):Lerp(Vector3.new(3.05, 4.88, -5.05), dollyAlpha)
	if ritual.InsertTriggered then
		localOffset = localOffset + Vector3.new(-0.18, -0.10, 0.22)
	end

	local desiredCamPos = (altarCF * CFrame.new(localOffset)).Position

	local portPos = ritual.CardSlotCF.Position
	local lightPos = if base.PodLight ~= nil then base.PodLight.Position else (altarCF * CFrame.new(0, 4.75, 0)).Position
	local focusPos = portPos:Lerp(lightPos, 0.30) + Vector3.new(0, -0.12, 0)

	-- Anti-wall occlusion check
	local rayVec = desiredCamPos - focusPos
	local dist = rayVec.Magnitude
	if dist > 0.2 then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local exclude: { Instance } = { ritual.PodModel, ritual.Container }
		if vfxFolder ~= nil then
			table.insert(exclude, vfxFolder)
		end
		for _, player in Players:GetPlayers() do
			if player.Character ~= nil then
				table.insert(exclude, player.Character)
			end
		end
		params.FilterDescendantsInstances = exclude

		local hit = Workspace:Raycast(focusPos, rayVec, params)
		if hit ~= nil then
			local safeDist = math.max(2.3, hit.Distance - 0.45)
			desiredCamPos = focusPos + rayVec.Unit * safeDist
		end
	end

	return CFrame.lookAt(desiredCamPos, focusPos, Vector3.yAxis)
end

local function unbindCinematicCameraImmediate()
	if isCameraBound then
		RunService:UnbindFromRenderStep(CAMERA_BIND_NAME)
		isCameraBound = false
	end
	local camera = Workspace.CurrentCamera
	if camera ~= nil and cameraState.Active then
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = cameraState.OriginFov
	end
	cameraState.Active = false
	cameraState.BlendingOut = false
	cameraState.PodId = nil
end

local function stepCinematicCamera(_dt: number)
	local camera = Workspace.CurrentCamera
	if camera == nil or not cameraState.Active then
		unbindCinematicCameraImmediate()
		return
	end

	-- Abort safely if local Hunter died or left character
	if localPlayer ~= nil and getCharacterRoot(localPlayer.Character) == nil then
		unbindCinematicCameraImmediate()
		return
	end

	local now = os.clock()

	if cameraState.BlendingOut then
		local alpha = easeOutQuint((now - cameraState.BlendStartedAt) / math.max(0.08, cameraState.BlendDuration))
		local returnTargetCF = cameraState.SavedSubjectCFrame or cameraState.OriginCFrame
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = cameraState.OriginCFrame:Lerp(returnTargetCF, alpha)
		camera.FieldOfView = cameraState.CurrentFov + (cameraState.OriginFov - cameraState.CurrentFov) * alpha

		if alpha >= 0.999 then
			camera.CameraType = Enum.CameraType.Custom
			camera.FieldOfView = cameraState.OriginFov
			cameraState.Active = false
			cameraState.BlendingOut = false
			cameraState.PodId = nil
			if isCameraBound then
				RunService:UnbindFromRenderStep(CAMERA_BIND_NAME)
				isCameraBound = false
			end
		end
		return
	end

	local podId = cameraState.PodId
	local ritual = if podId ~= nil then activeRitualsByPodId[podId] else nil
	if ritual ~= nil and not ritual.Cleaned then
		local progress = math.clamp((now - ritual.StartedAt) / math.max(0.4, ritual.Duration), 0, 1)
		cameraState.TargetCFrame = computeSafeCinematicCameraCFrame(ritual, progress)
		local targetFov = Config.VFX.PodCameraFov or 56
		cameraState.TargetFov = if ritual.InsertTriggered then (targetFov - 2) else targetFov
	end

	local blendInAlpha = easeOutQuint((now - cameraState.BlendStartedAt) / math.max(0.08, cameraState.BlendDuration))
	camera.CameraType = Enum.CameraType.Scriptable
	cameraState.CurrentCFrame = cameraState.OriginCFrame:Lerp(cameraState.TargetCFrame, blendInAlpha)
	cameraState.CurrentFov = cameraState.OriginFov + (cameraState.TargetFov - cameraState.OriginFov) * blendInAlpha
	camera.CFrame = cameraState.CurrentCFrame
	camera.FieldOfView = cameraState.CurrentFov
end

local function engageCinematicCamera(ritual: ActivePodRitual)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end

	if not cameraState.Active then
		cameraState.OriginCFrame = camera.CFrame
		cameraState.OriginFov = camera.FieldOfView
		cameraState.SavedSubjectCFrame = camera.CFrame
		cameraState.CurrentCFrame = camera.CFrame
		cameraState.CurrentFov = camera.FieldOfView
	else
		cameraState.OriginCFrame = cameraState.CurrentCFrame
	end

	cameraState.Active = true
	cameraState.BlendingOut = false
	cameraState.PodId = ritual.PodId
	cameraState.BlendStartedAt = os.clock()
	cameraState.BlendDuration = Config.VFX.PodCameraBlendInSeconds or 0.48
	cameraState.TargetCFrame = computeSafeCinematicCameraCFrame(ritual, 0)
	cameraState.TargetFov = Config.VFX.PodCameraFov or 56

	if not isCameraBound then
		isCameraBound = true
		RunService:BindToRenderStep(CAMERA_BIND_NAME, Enum.RenderPriority.Camera.Value + 2, stepCinematicCamera)
	end
end

local function releaseCinematicCameraForPod(podId: string, immediate: boolean)
	if not cameraState.Active or cameraState.PodId ~= podId then
		return
	end
	if immediate then
		unbindCinematicCameraImmediate()
		return
	end
	if cameraState.BlendingOut then
		return
	end
	cameraState.BlendingOut = true
	cameraState.OriginCFrame = cameraState.CurrentCFrame
	cameraState.BlendStartedAt = os.clock()
	cameraState.BlendDuration = Config.VFX.PodCameraBlendOutSeconds or 0.42
end

local function tweenPodToIdleRest(base: PodBaseSnapshot, podId: string, holdAfterglowSeconds: number)
	local token = (resetTokenByPodId[podId] or 0) + 1
	resetTokenByPodId[podId] = token

	-- Dome settles immediately & smoothly back to resting translucent warm crystal sphere
	if base.GlassLid ~= nil and base.GlassLid.Parent ~= nil then
		TweenService:Create(
			base.GlassLid,
			TweenInfo.new(0.42, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
			{
				CFrame = base.GlassLidCFrame,
				Size = base.GlassLidSize,
				Color = base.GlassLidColor,
				Transparency = base.GlassLidTransparency,
			}
		):Play()
	end

	local function applyLightRest()
		if resetTokenByPodId[podId] ~= token then
			return
		end
		local restInfo = TweenInfo.new(0.48, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		if base.PodLight ~= nil and base.PodLight.Parent ~= nil then
			TweenService:Create(base.PodLight, restInfo, {
				CFrame = base.PodLightCFrame,
				Size = base.PodLightSize,
				Color = base.PodLightColor,
				Transparency = base.PodLightTransparency,
			}):Play()
		end
		if base.RuneLight ~= nil and base.RuneLight.Parent ~= nil then
			TweenService:Create(base.RuneLight, restInfo, {
				Color = base.RuneLightColor,
				Brightness = base.RuneLightBrightness,
				Range = base.RuneLightRange,
			}):Play()
		end
		if base.RuneMotes ~= nil and base.RuneMotes.Parent ~= nil then
			base.RuneMotes.Color = base.RuneMotesColor
			base.RuneMotes.Rate = base.RuneMotesRate
		end
		if base.CTPortRecess ~= nil and base.CTPortRecess.Parent ~= nil then
			TweenService:Create(base.CTPortRecess, restInfo, {
				Color = base.CTPortRecessColor,
				Transparency = base.CTPortRecessTransparency,
			}):Play()
		end
		if base.StandSealRing ~= nil and base.StandSealRing.Parent ~= nil then
			TweenService:Create(base.StandSealRing, restInfo, {
				Color = base.StandSealColor,
				Transparency = base.StandSealTransparency,
			}):Play()
		end
	end

	if holdAfterglowSeconds > 0 then
		task.delay(holdAfterglowSeconds, applyLightRest)
	else
		applyLightRest()
	end
end

local function cleanupRitualSession(ritual: ActivePodRitual, immediatePoseRestore: boolean, holdLightSeconds: number)
	if ritual.Cleaned then
		return
	end
	ritual.Cleaned = true

	if activeRitualsByPodId[ritual.PodId] == ritual then
		activeRitualsByPodId[ritual.PodId] = nil
	end

	for _, conn in ritual.Connections do
		conn:Disconnect()
	end
	table.clear(ritual.Connections)

	cancelTweenList(ritual.ActiveTweens)

	if ritual.AnimTrack ~= nil then
		pcall(function()
			ritual.AnimTrack:Stop(0.18)
			ritual.AnimTrack:Destroy()
		end)
		ritual.AnimTrack = nil
	end

	restoreCharacterPose(ritual.Character, ritual.SavedMotors, immediatePoseRestore)
	releaseCinematicCameraForPod(ritual.PodId, immediatePoseRestore)

	if ritual.Container.Parent ~= nil then
		ritual.Container:Destroy()
	end

	tweenPodToIdleRest(ritual.Base, ritual.PodId, holdLightSeconds)
end

local function beginPodRitual(podId: string, mode: "Install" | "Uninstall")
	local podModel = findInstallPodModel(podId)
	if podModel == nil then
		return
	end

	local existing = activeRitualsByPodId[podId]
	if existing ~= nil then
		cleanupRitualSession(existing, true, 0)
	end

	-- Invalidate any pending delayed idle-light restore on this pod
	resetTokenByPodId[podId] = (resetTokenByPodId[podId] or 0) + 1

	local base = capturePodBaseSnapshot(podModel)
	local uiContext: RitualCardContext? = nil
	if podUIProvider ~= nil and type(podUIProvider.GetRitualCardContext) == "function" then
		uiContext = (podUIProvider :: any):GetRitualCardContext(podId)
	end

	local isLocalOccupant, occupantChar = resolveRitualOccupant(podId, base, uiContext)
	local element, rarity, itemId = resolveRitualCardAppearance(podId, mode, uiContext)
	local elemVisual = ItemCatalog.GetElementVisual(element)
	local rarityVisual = ItemCatalog.GetRarityVisual(rarity)

	local duration = if mode == "Install"
		then math.clamp(Config.Install.InstallDurationSeconds, Config.Install.MinSeconds, Config.Install.MaxSeconds)
		else math.max(0.5, Config.Install.UninstallDurationSeconds)

	local insertRatio = math.clamp(Config.VFX.PodInsertNormalizedTime or 0.48, 0.25, 0.78)
	local container = Instance.new("Folder")
	container.Name = `PodRitual_{podId}`
	container.Parent = ensureClientVFXFolder()

	local slotCF = resolveCardPortTargetCF(base)

	local ritual: ActivePodRitual = {
		PodId = podId,
		PodModel = podModel,
		Base = base,
		Mode = mode,
		State = if mode == "Install" then "Installing" else "Uninstalling",
		Element = element,
		Rarity = rarity,
		ItemId = itemId,
		ElementColor = elemVisual.Color,
		ElementAccent = elemVisual.AccentColor,
		RarityColor = rarityVisual.Color,
		IsLocalOccupant = isLocalOccupant,
		Character = occupantChar,
		StartedAt = os.clock(),
		Duration = duration,
		InsertTimeOffset = duration * insertRatio,
		InsertTriggered = false,
		InsertTriggeredAt = nil,
		CompletedAt = nil,
		Container = container,
		Card = nil,
		CardStartCF = slotCF,
		CardSlotCF = slotCF,
		AnimTrack = nil,
		SavedMotors = {},
		Joints = nil,
		ActiveTweens = {},
		Connections = {},
		CrystalSpinRad = 0,
		Cleaned = false,
	}

	ritual.CardStartCF = if mode == "Install" then resolveCardHandOriginCF(ritual) else slotCF
	ritual.Card = buildRitualSkillCard3D(container, ritual.CardStartCF, element, rarity, itemId)

	activeRitualsByPodId[podId] = ritual

	table.insert(
		ritual.Connections,
		podModel.AncestryChanged:Connect(function(_, newParent: Instance?)
			if newParent == nil then
				cleanupRitualSession(ritual, true, 0)
			end
		end)
	)

	-- 1. Open/lift `GlassLid` ritual light dome so the Card Binder receives or releases the Skill Card
	if base.GlassLid ~= nil then
		local liftStuds = Config.VFX.PodDomeOpenLiftStuds or 1.18
		local openScale = Config.VFX.PodDomeOpenScale or 1.08
		local openColor = base.GlassLidColor:Lerp(elemVisual.AccentColor, 0.35)
		trackTween(
			ritual.ActiveTweens,
			TweenService:Create(
				base.GlassLid,
				TweenInfo.new(0.45, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
				{
					CFrame = base.GlassLidCFrame + Vector3.new(0, liftStuds, 0),
					Size = base.GlassLidSize * openScale,
					Color = openColor,
					Transparency = 0.86,
				}
			)
		):Play()
	end

	-- 2. Warm `PodLight` pre-glow toward the CT card's Element color
	if base.PodLight ~= nil then
		trackTween(
			ritual.ActiveTweens,
			TweenService:Create(
				base.PodLight,
				TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{
					Color = base.PodLightColor:Lerp(elemVisual.Color, 0.55),
					Transparency = 0.04,
				}
			)
		):Play()
	end
	if base.RuneLight ~= nil then
		trackTween(
			ritual.ActiveTweens,
			TweenService:Create(
				base.RuneLight,
				TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{
					Color = base.RuneLightColor:Lerp(elemVisual.Color, 0.6),
					Brightness = 2.4,
					Range = 19,
				}
			)
		):Play()
	end
	if base.StandSealRing ~= nil then
		trackTween(
			ritual.ActiveTweens,
			TweenService:Create(
				base.StandSealRing,
				TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{
					Color = PALETTE.RelicGold:Lerp(elemVisual.AccentColor, 0.4),
					Transparency = 0.06,
				}
			)
		):Play()
	end

	-- 3. Character ritual animation + `PodInsert` marker scheduling
	startCharacterPodAnimation(ritual)

	-- 4. Cinematic camera facing the local Hunter's pedestal
	if isLocalOccupant then
		engageCinematicCamera(ritual)
	end
end

local function playRitualCompletionBurst(ritual: ActivePodRitual, finalState: "Installed" | "Uninstalled")
	ritual.State = finalState
	ritual.CompletedAt = os.clock()

	-- Ensure `PodInsert` visual seal fired even if server completed slightly ahead of client clock
	if finalState == "Installed" and not ritual.InsertTriggered then
		firePodInsertMarker(ritual)
	end

	local base = ritual.Base
	if finalState == "Installed" then
		-- Refresh Element from ProfileController if newly bound CT just synced
		applyPodLightElementIgnition(ritual, 1.25)

		if base.GlassLid ~= nil then
			trackTween(
				ritual.ActiveTweens,
				TweenService:Create(
					base.GlassLid,
					TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{
						Color = ritual.ElementAccent:Lerp(PALETTE.WarmIvory, 0.35),
						Transparency = 0.36,
						Size = base.GlassLidSize * 1.05,
					}
				)
			):Play()
		end

		emitAltarShockwaveRing(ritual.Container, ritual.CardSlotCF, ritual.ElementColor, 1.1, 5.4, 0.52)
		if base.PodLight ~= nil then
			emitAltarShockwaveRing(
				ritual.Container,
				CFrame.new(base.PodLight.Position),
				ritual.ElementAccent,
				0.7,
				4.2,
				0.48
			)
		end
	else
		-- Uninstalled: card dissolves cleanly into golden binder motes
		if ritual.Card ~= nil then
			ritual.Card.Motes:Emit(14)
			ritual.Card.Root.Transparency = 1
			for _, sub in ritual.Card.Parts do
				sub.Part.Transparency = 1
			end
		end
		emitAltarShockwaveRing(ritual.Container, ritual.CardSlotCF, PALETTE.RelicGold, 0.9, 4.2, 0.45)
	end

	-- Recover character arm pose smoothly right on completion
	restoreCharacterPose(ritual.Character, ritual.SavedMotors, false)
	table.clear(ritual.SavedMotors)
end

local function stepActivePodRituals(dt: number)
	local now = os.clock()

	for _, ritual in activeRitualsByPodId do
		if ritual.Cleaned then
			continue
		end

		local elapsed = now - ritual.StartedAt
		local base = ritual.Base

		-- 1. Spin & hover `PodLight` rune crystal above the altar
		if base.PodLight ~= nil and base.PodLight.Parent ~= nil then
			local spinSpeed = if ritual.InsertTriggered or ritual.CompletedAt ~= nil then 2.8 else 1.5
			ritual.CrystalSpinRad += dt * spinSpeed
			local bobY = math.sin(elapsed * 3.4) * 0.11
			base.PodLight.CFrame = base.PodLightCFrame
				* CFrame.new(0, bobY, 0)
				* CFrame.Angles(0, ritual.CrystalSpinRad, math.sin(elapsed * 2.2) * math.rad(5))
		end

		-- 2. Subtle dome resonance shimmer after `PodInsert` seals `GlassLid`
		if
			ritual.Mode == "Install"
			and ritual.InsertTriggered
			and ritual.CompletedAt == nil
			and base.GlassLid ~= nil
			and base.GlassLid.Parent ~= nil
		then
			local sinceInsert = now - (ritual.InsertTriggeredAt or now)
			if sinceInsert > 0.48 then
				local pulse = 0.5 + 0.5 * math.sin(sinceInsert * 5.2)
				base.GlassLid.Transparency = 0.44 + pulse * 0.12
			end
		end

		-- 3. Animate 3D Greed Island Skill Card trajectory (`StandPoint`/Hand <-> `CTPort`)
		local card = ritual.Card
		if card ~= nil and card.Root.Parent ~= nil then
			if ritual.Mode == "Install" then
				-- Trigger procedural `PodInsert` marker at exact scheduled normalized time
				if not ritual.InsertTriggered and ritual.AnimTrack == nil and elapsed >= ritual.InsertTimeOffset then
					firePodInsertMarker(ritual)
				elseif not ritual.InsertTriggered and ritual.AnimTrack ~= nil and elapsed >= (ritual.InsertTimeOffset + 0.35) then
					-- Watchdog fallback if an uploaded AnimationId lacked the `PodInsert` keyframe marker
					firePodInsertMarker(ritual)
				end

				if not ritual.InsertTriggered then
					-- Pre-insert: Skill Card hovers & gathers elemental energy above Hunter's raised hand
					local liveHandCF = resolveCardHandOriginCF(ritual)
					ritual.CardStartCF = ritual.CardStartCF:Lerp(liveHandCF, math.clamp(dt * 9, 0, 1))
					local hoverBob = CFrame.new(0, math.sin(elapsed * 4.5) * 0.08, 0)
						* CFrame.Angles(0, math.sin(elapsed * 2.4) * math.rad(10), math.cos(elapsed * 3.0) * math.rad(5))
					setCardAssemblyCFrame(card, ritual.CardStartCF * hoverBob)
				else
					-- `PodInsert`: curved arc flight directly into `CTPort` socket cradle!
					local flightDur = 0.40
					local flightT = math.clamp((now - (ritual.InsertTriggeredAt or now)) / flightDur, 0, 1)
					local smoothT = easeOutQuint(flightT)
					local arcLift = math.sin(flightT * math.pi) * 0.58
					local interpCF = ritual.CardStartCF:Lerp(ritual.CardSlotCF, smoothT) + Vector3.new(0, arcLift, 0)
					setCardAssemblyCFrame(card, interpCF)
					card.Motes.Rate = if flightT >= 1 then 8 else 26
				end
			else
				-- Uninstalling: Skill Card levitates out of `CTPort` and arcs gracefully back toward the Hunter
				if ritual.CompletedAt == nil then
					local alpha = math.clamp(elapsed / math.max(0.4, ritual.Duration), 0, 1)
					local handTargetCF = resolveCardHandOriginCF(ritual)
					local smoothT = easeInOutSine(alpha)
					local arcLift = math.sin(alpha * math.pi) * 0.65
					local interpCF = ritual.CardSlotCF:Lerp(handTargetCF, smoothT) + Vector3.new(0, arcLift, 0)
					setCardAssemblyCFrame(card, interpCF)
				end
			end
		end
	end
end

local function handlePodStateEvent(rawPodId: any, rawState: any)
	if type(rawPodId) ~= "string" or type(rawState) ~= "string" then
		return
	end
	local state = VALID_POD_STATES[rawState]
	if state == nil then
		return
	end

	if state == "Installing" then
		beginPodRitual(rawPodId, "Install")
	elseif state == "Uninstalling" then
		beginPodRitual(rawPodId, "Uninstall")
	elseif state == "Installed" or state == "Uninstalled" then
		local active = activeRitualsByPodId[rawPodId]
		if active ~= nil then
			playRitualCompletionBurst(active, state)
		else
			-- Late-event fallback: flash `PodLight` even if client joined right at completion
			local podModel = findInstallPodModel(rawPodId)
			if podModel ~= nil then
				local base = capturePodBaseSnapshot(podModel)
				tweenPodToIdleRest(base, rawPodId, Config.VFX.PodLightCompleteHoldSeconds or 0.75)
			end
		end
	elseif state == "Idle" then
		local active = activeRitualsByPodId[rawPodId]
		if active ~= nil then
			local wasCompleted = active.CompletedAt ~= nil
			local holdSeconds = if wasCompleted then (Config.VFX.PodLightCompleteHoldSeconds or 0.75) else 0
			cleanupRitualSession(active, false, holdSeconds)
		else
			local podModel = findInstallPodModel(rawPodId)
			if podModel ~= nil then
				local base = capturePodBaseSnapshot(podModel)
				tweenPodToIdleRest(base, rawPodId, 0)
			end
		end
	end
end

function PodVFXController:OnPodInsert(callback: PodInsertListener): () -> ()
	table.insert(podInsertListeners, callback)
	return function()
		local idx = table.find(podInsertListeners, callback)
		if idx ~= nil then
			table.remove(podInsertListeners, idx)
		end
	end
end

function PodVFXController:IsCinematicActive(): boolean
	return cameraState.Active and not cameraState.BlendingOut
end

function PodVFXController:Init(controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	local candidateUI = controllers["PodUIController"]
	if type(candidateUI) == "table" then
		podUIProvider = candidateUI :: PodUIContextProvider
	end

	local remotes = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	podStateRemote = remotes:WaitForChild("PodState") :: RemoteEvent
	ensureClientVFXFolder()
end

function PodVFXController:Start()
	if isStarted then
		return
	end
	isStarted = true

	ProfileController:OnProfileUpdated(function(snapshot: ProfileSnapshot)
		latestSnapshot = snapshot
	end)

	local remote = podStateRemote
	if remote ~= nil then
		remote.OnClientEvent:Connect(handlePodStateEvent)
	end

	if localPlayer ~= nil then
		localPlayer.CharacterRemoving:Connect(function()
			unbindCinematicCameraImmediate()
		end)
	end

	RunService.RenderStepped:Connect(stepActivePodRituals)
end

return PodVFXController
