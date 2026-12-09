--!strict
-- Client-only 3D VFX & Procedural Animation Controller for Extract Beacon (Phase 4.4):
--   * Listens to RemoteEvent `BeaconState(playerId, state, secondsLeft)` (docs/CONTRACTS.md §2).
--   * Animates Greed Island "Return" spell extraction sequence (docs/CONTRACTS.md §§4, 7):
--       - `BeaconStone`: appears at hunter's waist, then lifts above raised palm on `BeaconRaise` marker.
--       - `BeaconRing`: rotating golden-azure spell & wind circle on the ground, accelerating as countdown nears 0.
--       - `BeaconPillar`: towering sunlit gold & pure-white skyward light column visible from afar across Contested Zone.
--   * Terminal outcomes:
--       - "Completed": blinding golden-white skyward launch flash ("Return" teleport streak to the heavens + Citadel landing flash).
--       - "Cancelled": violent shatter burst (`BeaconStone` breaks into tumbling shards, `BeaconPillar` & `BeaconRing` fracture).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetRegistry = require(Shared:WaitForChild("AssetRegistry"))
local Config = require(Shared:WaitForChild("Config"))
local LootBeaconPrefabBuilder = require(Shared:WaitForChild("Prefabs"):WaitForChild("LootBeaconPrefabBuilder"))

export type BeaconStateName = "Channeling" | "Cancelled" | "Completed"
export type BeaconRaiseListener = (character: Model, userId: number) -> ()

type CharacterJointSet = {
	IsR15: boolean,
	RightArm: Motor6D?,
	LeftArm: Motor6D?,
	Torso: Motor6D?,
}

type SavedMotorMap = { [Motor6D]: CFrame }

type ActiveChannelVFX = {
	UserId: number,
	Player: Player?,
	Character: Model?,
	Container: Folder,
	Stone: Part,
	Pillar: Part,
	PillarCore: Part,
	Ring: Part,
	OuterWindRing: Part,
	AscendHalos: { Part },
	SkyBeams: { Beam },
	PillarBaseLight: PointLight?,
	StoneLight: PointLight?,
	GroundPos: Vector3,
	StoneWorldPos: Vector3,
	StartedAt: number,
	InitialDuration: number,
	TargetSecondsLeft: number,
	VisualSecondsLeft: number,
	LastWholeSecond: number,
	SpinAngleRad: number,
	OuterSpinAngleRad: number,
	RaiseProgress: number,
	RaiseTriggered: boolean,
	AnimTrack: AnimationTrack?,
	SavedMotors: SavedMotorMap,
	Joints: CharacterJointSet?,
	PoseTweens: { Tween },
	Connections: { RBXScriptConnection },
	Cleaned: boolean,
}

type ShatterChip = {
	Part: BasePart,
	Position: Vector3,
	Velocity: Vector3,
	Rotation: Vector3,
	AngularVelocity: Vector3,
	GroundY: number,
	BaseTransparency: number,
}

type ActiveShatterBurst = {
	Container: Folder,
	StartedAt: number,
	Duration: number,
	Chips: { ShatterChip },
}

local PALETTE = {
	SunlitGold = Color3.fromRGB(246, 206, 102),
	WarmIvory = Color3.fromRGB(255, 248, 224),
	PureWhite = Color3.fromRGB(255, 255, 255),
	SpellAzure = Color3.fromRGB(106, 220, 242),
	RelicStone = Color3.fromRGB(218, 206, 182),
	RelicGold = Color3.fromRGB(228, 188, 86),
	InterruptCrimson = Color3.fromRGB(255, 78, 88),
	InterruptAmber = Color3.fromRGB(238, 154, 58),
}

local SERVER_EFFECTS_FOLDER_NAME = "CombatEffects"
local CLIENT_VFX_FOLDER_NAME = "BeaconVFX_Client"

local BeaconVFXController = {}

local beaconStateRemote: RemoteEvent? = nil
local vfxFolder: Folder? = nil

local activeChannelsByUserId: { [number]: ActiveChannelVFX } = {}
local activeShatterBursts: { ActiveShatterBurst } = {}
local beaconRaiseListeners: { BeaconRaiseListener } = {}
local hiddenServerEffects: { [Instance]: boolean } = {}
local poseRestoreTokens: { [Model]: number } = {}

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

local function isWithinRenderBudget(worldPos: Vector3, userId: number): boolean
	local localPlayer = Players.LocalPlayer
	if localPlayer ~= nil and localPlayer.UserId == userId then
		return true
	end
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return true
	end
	local maxDist = Config.VFX.BeaconMaxRenderDistance or 750
	return (camera.CFrame.Position - worldPos).Magnitude <= maxDist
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
	sound.Name = "BeaconSpatialSFX"
	sound.SoundId = soundId :: string
	sound.Volume = volume
	sound.PlaybackSpeed = playbackSpeed
	sound.RollOffMaxDistance = 180
	sound.RollOffMinDistance = 14
	sound.Parent = parent
	sound:Play()
	sound.Ended:Once(function()
		if sound.Parent ~= nil then
			sound:Destroy()
		end
	end)
end

local function resolveGroundPosition(originPos: Vector3, character: Model?): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	if character ~= nil then
		table.insert(exclude, character)
	end
	if vfxFolder ~= nil then
		table.insert(exclude, vfxFolder)
	end
	local serverEffects = Workspace:FindFirstChild(SERVER_EFFECTS_FOLDER_NAME)
	if serverEffects ~= nil then
		table.insert(exclude, serverEffects)
	end
	local mobsFolder = Workspace:FindFirstChild(Config.Mobs.FolderName)
	if mobsFolder ~= nil then
		table.insert(exclude, mobsFolder)
	end
	params.FilterDescendantsInstances = exclude

	local hit = Workspace:Raycast(originPos + Vector3.new(0, 2.5, 0), Vector3.new(0, -18, 0), params)
	if hit ~= nil then
		return hit.Position
	end
	return originPos - Vector3.new(0, 2.8, 0)
end

local function getCharacterRoot(character: Model?): BasePart?
	if character == nil or character.Parent == nil then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		return root
	end
	return character.PrimaryPart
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

local function cancelTweenList(tweens: { Tween })
	for _, tw in tweens do
		tw:Cancel()
	end
	table.clear(tweens)
end

local function restoreCharacterPose(character: Model?, saved: SavedMotorMap, immediate: boolean)
	if character == nil then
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

local function applyProceduralWaistReachPose(session: ActiveChannelVFX)
	local character = session.Character
	if character == nil or character.Parent == nil then
		return
	end
	local joints = findCharacterJoints(character)
	if joints == nil then
		return
	end
	session.Joints = joints
	poseRestoreTokens[character] = (poseRestoreTokens[character] or 0) + 1

	captureBaseMotor(session.SavedMotors, joints.RightArm)
	captureBaseMotor(session.SavedMotors, joints.LeftArm)
	captureBaseMotor(session.SavedMotors, joints.Torso)

	cancelTweenList(session.PoseTweens)
	local windupInfo = TweenInfo.new(
		math.max(0.08, (Config.VFX.BeaconRaiseDelaySeconds or 0.22) * 0.85),
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.Out
	)

	if joints.IsR15 then
		if joints.RightArm ~= nil then
			local base = session.SavedMotors[joints.RightArm]
			local tw = TweenService:Create(joints.RightArm, windupInfo, {
				C0 = base * CFrame.new(0.05, -0.08, -0.05) * CFrame.Angles(math.rad(-22), math.rad(-14), math.rad(12)),
			})
			table.insert(session.PoseTweens, tw)
			tw:Play()
		end
		if joints.LeftArm ~= nil then
			local base = session.SavedMotors[joints.LeftArm]
			local tw = TweenService:Create(joints.LeftArm, windupInfo, {
				C0 = base * CFrame.Angles(math.rad(28), math.rad(16), math.rad(-14)),
			})
			table.insert(session.PoseTweens, tw)
			tw:Play()
		end
	else
		if joints.RightArm ~= nil then
			local base = session.SavedMotors[joints.RightArm]
			local tw = TweenService:Create(joints.RightArm, windupInfo, {
				C0 = base * CFrame.Angles(math.rad(-18), 0, math.rad(-15)),
			})
			table.insert(session.PoseTweens, tw)
			tw:Play()
		end
		if joints.LeftArm ~= nil then
			local base = session.SavedMotors[joints.LeftArm]
			local tw = TweenService:Create(joints.LeftArm, windupInfo, {
				C0 = base * CFrame.Angles(math.rad(24), 0, math.rad(-18)),
			})
			table.insert(session.PoseTweens, tw)
			tw:Play()
		end
	end
end

local function applyProceduralSkyRaisePose(session: ActiveChannelVFX)
	local joints = session.Joints
	if joints == nil then
		return
	end
	cancelTweenList(session.PoseTweens)

	local raiseInfo = TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	if joints.IsR15 then
		if joints.RightArm ~= nil then
			local base = session.SavedMotors[joints.RightArm]
			if base ~= nil then
				local tw = TweenService:Create(joints.RightArm, raiseInfo, {
					C0 = base * CFrame.new(0, 0.14, 0) * CFrame.Angles(math.rad(162), math.rad(-10), math.rad(8)),
				})
				table.insert(session.PoseTweens, tw)
				tw:Play()
			end
		end
		if joints.LeftArm ~= nil then
			local base = session.SavedMotors[joints.LeftArm]
			if base ~= nil then
				local tw = TweenService:Create(joints.LeftArm, raiseInfo, {
					C0 = base * CFrame.new(0.08, 0.02, -0.14) * CFrame.Angles(math.rad(56), math.rad(28), math.rad(-22)),
				})
				table.insert(session.PoseTweens, tw)
				tw:Play()
			end
		end
		if joints.Torso ~= nil then
			local base = session.SavedMotors[joints.Torso]
			if base ~= nil then
				local tw = TweenService:Create(joints.Torso, raiseInfo, {
					C0 = base * CFrame.Angles(math.rad(5), math.rad(-8), 0),
				})
				table.insert(session.PoseTweens, tw)
				tw:Play()
			end
		end
	else
		-- R6 "Right Shoulder" & "Left Shoulder" local axes rotate along Z for arm lift
		if joints.RightArm ~= nil then
			local base = session.SavedMotors[joints.RightArm]
			if base ~= nil then
				local tw = TweenService:Create(joints.RightArm, raiseInfo, {
					C0 = base * CFrame.new(0, 0.12, 0) * CFrame.Angles(math.rad(8), 0, math.rad(164)),
				})
				table.insert(session.PoseTweens, tw)
				tw:Play()
			end
		end
		if joints.LeftArm ~= nil then
			local base = session.SavedMotors[joints.LeftArm]
			if base ~= nil then
				local tw = TweenService:Create(joints.LeftArm, raiseInfo, {
					C0 = base * CFrame.Angles(0, math.rad(18), math.rad(-52)),
				})
				table.insert(session.PoseTweens, tw)
				tw:Play()
			end
		end
	end
end

local function fireBeaconRaiseMarker(session: ActiveChannelVFX)
	if session.Cleaned or session.RaiseTriggered then
		return
	end
	session.RaiseTriggered = true

	local character = session.Character
	if character ~= nil and character.Parent ~= nil then
		character:SetAttribute("LastAnimMarker", "BeaconRaise")
		for _, listener in beaconRaiseListeners do
			task.spawn(listener, character, session.UserId)
		end
	end

	if session.AnimTrack == nil then
		applyProceduralSkyRaisePose(session)
	end

	-- Small crisp golden-white activation pulse right as `BeaconStone` lifts on `BeaconRaise`
	local pulseRing = createTransientPart({
		Name = "BeaconRaisePulse",
		Size = Vector3.new(0.12, 2.2, 2.2),
		CFrame = CFrame.new(session.GroundPos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = PALETTE.WarmIvory,
		Material = Enum.Material.Neon,
		Transparency = 0.2,
		Shape = Enum.PartType.Cylinder,
		Parent = session.Container,
	})
	local ringDiameter = (Config.Beacon.EffectRadius * 2) * 1.45
	local pulseTween = TweenService:Create(
		pulseRing,
		TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.06, ringDiameter, ringDiameter),
			Transparency = 1,
		}
	)
	pulseTween:Play()
	pulseTween.Completed:Once(function()
		if pulseRing.Parent ~= nil then
			pulseRing:Destroy()
		end
	end)
end

local function startChannelAnimationAndMarker(session: ActiveChannelVFX)
	local character = session.Character
	local raiseDelay = Config.VFX.BeaconRaiseDelaySeconds or 0.22
	local animId = AssetRegistry.Animations.ExtractBeacon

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
				session.AnimTrack = track
				table.insert(
					session.Connections,
					track:GetMarkerReachedSignal("BeaconRaise"):Connect(function()
						fireBeaconRaiseMarker(session)
					end)
				)
				track:Play(0.12)

				local watchdog = Config.VFX.MarkerWatchdogSeconds or 0.35
				task.delay(watchdog, function()
					if not session.Cleaned and not session.RaiseTriggered then
						fireBeaconRaiseMarker(session)
					end
				end)
				return
			end
		end
	end

	-- Procedural fallback when AssetRegistry.Animations.ExtractBeacon is AssetRegistry.Placeholder
	applyProceduralWaistReachPose(session)
	task.delay(raiseDelay, function()
		if not session.Cleaned then
			fireBeaconRaiseMarker(session)
		end
	end)
end

local function suppressServerStaticBeaconPart(inst: Instance)
	if hiddenServerEffects[inst] then
		return
	end
	if inst.Name ~= "BeaconPillar" and inst.Name ~= "BeaconRing" then
		return
	end
	local ownerId = inst:GetAttribute("BeaconOwnerUserId")
	if type(ownerId) ~= "number" then
		return
	end

	hiddenServerEffects[inst] = true
	if inst:IsA("BasePart") then
		inst.LocalTransparencyModifier = 1
	end
	for _, desc in inst:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.LocalTransparencyModifier = 1
		elseif desc:IsA("ParticleEmitter") or desc:IsA("Beam") or desc:IsA("Light") then
			desc.Enabled = false
		end
	end
	inst.DescendantAdded:Connect(function(desc: Instance)
		if desc:IsA("BasePart") then
			desc.LocalTransparencyModifier = 1
		elseif desc:IsA("ParticleEmitter") or desc:IsA("Beam") or desc:IsA("Light") then
			desc.Enabled = false
		end
	end)
	inst.AncestryChanged:Connect(function(_, parent: Instance?)
		if parent == nil then
			hiddenServerEffects[inst] = nil
		end
	end)

	-- Late-join bootstrap: if a server BeaconPillar already exists before the next whole-second BeaconState tick
	if inst.Name == "BeaconPillar" and activeChannelsByUserId[ownerId] == nil then
		task.defer(function()
			if inst.Parent ~= nil and activeChannelsByUserId[ownerId] == nil then
				startOrUpdateChannelSession(ownerId, Config.Beacon.MinChannel)
			end
		end)
	end
end

local function scanAndSuppressServerBeaconFolder(folder: Instance)
	for _, child in folder:GetChildren() do
		suppressServerStaticBeaconPart(child)
	end
	folder.ChildAdded:Connect(suppressServerStaticBeaconPart)
end

local function prepareAnchoredVisualHierarchy(rootPart: Part)
	-- Detach welds so client RenderStepped/Tween scaling and CFrame updates stay crisp & deterministic
	rootPart.Anchored = true
	for _, desc in rootPart:GetDescendants() do
		if desc:IsA("WeldConstraint") then
			desc:Destroy()
		elseif desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanQuery = false
			desc.CanTouch = false
		end
	end
end

local function orientStoneAssembly(stone: Part, stoneCF: CFrame, spinAngle: number)
	stone.CFrame = stoneCF * CFrame.Angles(0, spinAngle, math.rad(6) * math.sin(spinAngle * 1.5))
	local crystalCore = stone:FindFirstChild("CrystalCore")
	if crystalCore ~= nil and crystalCore:IsA("BasePart") then
		crystalCore.CFrame = stone.CFrame * CFrame.Angles(0, -spinAngle * 1.4, math.rad(12))
	end
	local upperCap = stone:FindFirstChild("RelicCrownSetting")
	if upperCap ~= nil and upperCap:IsA("BasePart") then
		upperCap.CFrame = stone.CFrame * CFrame.new(0, 0.54, 0)
	end
	local lowerCap = stone:FindFirstChild("RelicBaseSetting")
	if lowerCap ~= nil and lowerCap:IsA("BasePart") then
		lowerCap.CFrame = stone.CFrame * CFrame.new(0, -0.54, 0)
	end
	local goldBand = stone:FindFirstChild("SpellRingBand")
	if goldBand ~= nil and goldBand:IsA("BasePart") then
		goldBand.CFrame = stone.CFrame * CFrame.Angles(0, spinAngle * 0.6, 0)
	end
end

local function orientRingAssembly(ring: Part, groundPos: Vector3, spinAngle: number, diameter: number)
	local ringCF = CFrame.new(groundPos.X, groundPos.Y + 0.08, groundPos.Z)
		* CFrame.Angles(0, spinAngle, 0)
		* CFrame.Angles(0, 0, math.rad(90))

	ring.Size = Vector3.new(0.14, diameter, diameter)
	ring.CFrame = ringCF

	local innerSeal = ring:FindFirstChild("SpellSealInner")
	if innerSeal ~= nil and innerSeal:IsA("BasePart") then
		local innerDiam = diameter * 0.76
		innerSeal.Size = Vector3.new(0.1, innerDiam, innerDiam)
		innerSeal.CFrame = CFrame.new(groundPos.X, groundPos.Y + 0.1, groundPos.Z)
			* CFrame.Angles(0, -spinAngle * 1.35, 0)
			* CFrame.Angles(0, 0, math.rad(90))
	end

	local markerRadius = diameter * 0.46
	local glyphScale = math.clamp(diameter / (Config.Beacon.EffectRadius * 2), 0.25, 1.35)
	for i = 0, 3 do
		local glyph = ring:FindFirstChild(`CompassGlyph_{i + 1}`)
		if glyph ~= nil and glyph:IsA("BasePart") then
			local angle = i * (math.pi * 0.5)
			local offsetZ = math.cos(angle) * markerRadius
			local offsetY = math.sin(angle) * markerRadius
			glyph.Size = Vector3.new(0.18, 0.55 * glyphScale, 0.55 * glyphScale)
			glyph.CFrame = ringCF * CFrame.new(0.03, offsetY, offsetZ) * CFrame.Angles(math.rad(45), 0, 0)
		end
	end
end

local function orientPillarAssembly(
	pillar: Part,
	pillarCore: Part,
	groundPos: Vector3,
	height: number,
	diameter: number
)
	local clampedHeight = math.max(1.5, height)
	local clampedDiameter = math.max(0.35, diameter)
	local pillarCF = CFrame.new(groundPos.X, groundPos.Y + clampedHeight * 0.5, groundPos.Z)
		* CFrame.Angles(0, 0, math.rad(90))

	pillar.Size = Vector3.new(clampedHeight, clampedDiameter, clampedDiameter)
	pillar.CFrame = pillarCF

	pillarCore.Size = Vector3.new(clampedHeight, clampedDiameter * 0.44, clampedDiameter * 0.44)
	pillarCore.CFrame = pillarCF

	local innerStream = pillar:FindFirstChild("InnerAuraStream")
	if innerStream ~= nil and innerStream:IsA("BasePart") then
		innerStream.Size = Vector3.new(clampedHeight, clampedDiameter * 0.66, clampedDiameter * 0.66)
		innerStream.CFrame = pillarCF
	end

	local groundAttach = pillar:FindFirstChild("GroundEmitter")
	if groundAttach ~= nil and groundAttach:IsA("Attachment") then
		groundAttach.Position = Vector3.new(-clampedHeight * 0.495, 0, 0)
	end

	local skyCrownAttach = pillar:FindFirstChild("SkyCrownAttachment")
	if skyCrownAttach ~= nil and skyCrownAttach:IsA("Attachment") then
		skyCrownAttach.Position = Vector3.new(clampedHeight * 0.495, 0, 0)
	end
end

local function emitCountdownGroundRipple(session: ActiveChannelVFX, urgencyAlpha: number)
	if session.Cleaned or not session.RaiseTriggered then
		return
	end
	local baseDiameter = Config.Beacon.EffectRadius * 2
	local ripple = createTransientPart({
		Name = "SpellCountdownRipple",
		Size = Vector3.new(0.08, baseDiameter * 0.85, baseDiameter * 0.85),
		CFrame = CFrame.new(session.GroundPos + Vector3.new(0, 0.11, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = PALETTE.SunlitGold:Lerp(PALETTE.PureWhite, urgencyAlpha * 0.7),
		Material = Enum.Material.Neon,
		Transparency = 0.38,
		Shape = Enum.PartType.Cylinder,
		Parent = session.Container,
	})
	local targetDiam = baseDiameter * (1.35 + urgencyAlpha * 0.45)
	local tw = TweenService:Create(
		ripple,
		TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.04, targetDiam, targetDiam),
			Transparency = 1,
		}
	)
	tw:Play()
	tw.Completed:Once(function()
		if ripple.Parent ~= nil then
			ripple:Destroy()
		end
	end)
end

local function createSkyBeams(pillar: Part, skyRadius: number): { Beam }
	local groundAttach = pillar:FindFirstChild("GroundEmitter")
	local bottom: Attachment
	if groundAttach ~= nil and groundAttach:IsA("Attachment") then
		bottom = groundAttach
	else
		bottom = Instance.new("Attachment")
		bottom.Name = "GroundEmitter"
		bottom.Parent = pillar
	end

	local top = Instance.new("Attachment")
	top.Name = "SkyCrownAttachment"
	top.Position = Vector3.new(pillar.Size.X * 0.495, 0, 0)
	top.Parent = pillar

	-- Two FaceCamera beams (warm sunlit gold halo + bright white-ivory core) guarantee long-range visibility across Contested Zone
	local outerBeam = Instance.new("Beam")
	outerBeam.Name = "SkyBeaconOuterBeam"
	outerBeam.Attachment0 = bottom
	outerBeam.Attachment1 = top
	outerBeam.FaceCamera = true
	outerBeam.LightEmission = 0.82
	outerBeam.LightInfluence = 0
	outerBeam.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, PALETTE.SunlitGold),
		ColorSequenceKeypoint.new(0.45, PALETTE.WarmIvory),
		ColorSequenceKeypoint.new(1, PALETTE.SunlitGold),
	})
	outerBeam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.7, 0.35),
		NumberSequenceKeypoint.new(1, 0.92),
	})
	outerBeam.Width0 = skyRadius * 2.5
	outerBeam.Width1 = skyRadius * 1.55
	outerBeam.Parent = pillar

	local coreBeam = Instance.new("Beam")
	coreBeam.Name = "SkyBeaconCoreBeam"
	coreBeam.Attachment0 = bottom
	coreBeam.Attachment1 = top
	coreBeam.FaceCamera = true
	coreBeam.LightEmission = 1
	coreBeam.LightInfluence = 0
	coreBeam.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, PALETTE.PureWhite),
		ColorSequenceKeypoint.new(0.65, PALETTE.WarmIvory),
		ColorSequenceKeypoint.new(1, PALETTE.PureWhite),
	})
	coreBeam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.08),
		NumberSequenceKeypoint.new(0.65, 0.18),
		NumberSequenceKeypoint.new(1, 0.85),
	})
	coreBeam.Width0 = skyRadius * 1.15
	coreBeam.Width1 = skyRadius * 0.65
	coreBeam.Parent = pillar

	return { outerBeam, coreBeam }
end

local function cleanupChannelSession(session: ActiveChannelVFX, immediatePoseRestore: boolean)
	if session.Cleaned then
		return
	end
	session.Cleaned = true

	if activeChannelsByUserId[session.UserId] == session then
		activeChannelsByUserId[session.UserId] = nil
	end

	for _, conn in session.Connections do
		conn:Disconnect()
	end
	table.clear(session.Connections)

	cancelTweenList(session.PoseTweens)

	if session.AnimTrack ~= nil then
		pcall(function()
			(session.AnimTrack :: AnimationTrack):Stop(0.18)
		end)
		session.AnimTrack = nil
	end

	restoreCharacterPose(session.Character, session.SavedMotors, immediatePoseRestore)
	table.clear(session.SavedMotors)

	if session.Container.Parent ~= nil then
		session.Container:Destroy()
	end
end

local function startOrUpdateChannelSession(userId: number, secondsLeft: number)
	local existing = activeChannelsByUserId[userId]
	if existing ~= nil and not existing.Cleaned then
		if secondsLeft > existing.InitialDuration then
			existing.InitialDuration = secondsLeft
		end
		existing.TargetSecondsLeft = math.max(0, secondsLeft)
		local whole = math.ceil(secondsLeft)
		if whole ~= existing.LastWholeSecond and whole > 0 then
			existing.LastWholeSecond = whole
			local progress = 1 - math.clamp(secondsLeft / math.max(1, existing.InitialDuration), 0, 1)
			emitCountdownGroundRipple(existing, progress)
		end
		return
	end

	local player = Players:GetPlayerByUserId(userId)
	local character = if player ~= nil then player.Character else nil
	local root = getCharacterRoot(character)

	-- Fallback position if player's character hasn't streamed in yet: check server CombatEffects for BeaconPillar
	local startRootPos: Vector3? = if root ~= nil then root.Position else nil
	if startRootPos == nil then
		local serverEffects = Workspace:FindFirstChild(SERVER_EFFECTS_FOLDER_NAME)
		if serverEffects ~= nil then
			for _, child in serverEffects:GetChildren() do
				if child:IsA("BasePart") and child:GetAttribute("BeaconOwnerUserId") == userId then
					startRootPos = Vector3.new(child.Position.X, child.Position.Y + 2.8, child.Position.Z)
					break
				end
			end
		end
	end
	if startRootPos == nil then
		return
	end

	if not isWithinRenderBudget(startRootPos, userId) then
		return
	end

	local groundPos = resolveGroundPosition(startRootPos, character)
	local rootFolder = ensureClientVFXFolder()

	local container = Instance.new("Folder")
	container.Name = `BeaconChannel_{userId}`
	container.Parent = rootFolder

	local skyHeight = Config.VFX.BeaconSkyPillarHeight or 168
	local skyRadius = Config.VFX.BeaconSkyPillarRadius or 3.5
	local ringRadius = Config.Beacon.EffectRadius or 4.6

	-- Official CONTRACTS.md §4 Parts via LootBeaconPrefabBuilder: `BeaconStone`, `BeaconPillar`, `BeaconRing`
	local waistStartPos = startRootPos + Vector3.new(0.85, -0.55, -0.35)
	local stone = LootBeaconPrefabBuilder.BuildBeaconStone(CFrame.new(waistStartPos))
	prepareAnchoredVisualHierarchy(stone)
	stone.Parent = container

	local pillar = LootBeaconPrefabBuilder.BuildBeaconPillar(groundPos, skyHeight, skyRadius)
	prepareAnchoredVisualHierarchy(pillar)
	pillar.Color = PALETTE.SunlitGold
	pillar.Transparency = 0.72
	pillar.Parent = container

	-- Luminous golden-white skyward core inside `BeaconPillar` for clear visibility across Contested Zone
	local pillarCore = createTransientPart({
		Name = "SkyBeaconLuminousCore",
		Size = Vector3.new(2, skyRadius * 0.88, skyRadius * 0.88),
		CFrame = pillar.CFrame,
		Color = PALETTE.WarmIvory,
		Material = Enum.Material.Neon,
		Transparency = 0.35,
		Shape = Enum.PartType.Cylinder,
		Parent = pillar,
	})

	local skyBeams = createSkyBeams(pillar, skyRadius)

	-- Boost rising aura emitter speed & lifetime so golden-white spell motes climb high up the sky pillar
	local groundAttach = pillar:FindFirstChild("GroundEmitter")
	local pillarLight: PointLight? = nil
	if groundAttach ~= nil and groundAttach:IsA("Attachment") then
		local leaves = groundAttach:FindFirstChild("AscendingAuraLeaves")
		if leaves ~= nil and leaves:IsA("ParticleEmitter") then
			leaves.Rate = 34
			leaves.Lifetime = NumberRange.new(2.0, 3.2)
			leaves.Speed = NumberRange.new(22, 38)
			leaves.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.42),
				NumberSequenceKeypoint.new(0.55, 0.3),
				NumberSequenceKeypoint.new(1, 0),
			})
		end
		local foundLight = groundAttach:FindFirstChildOfClass("PointLight")
		if foundLight ~= nil then
			foundLight.Color = PALETTE.WarmIvory
			foundLight.Range = 30
			foundLight.Brightness = 2.4
			pillarLight = foundLight
		end
	end

	local ring = LootBeaconPrefabBuilder.BuildBeaconRing(groundPos, ringRadius)
	prepareAnchoredVisualHierarchy(ring)
	ring.Parent = container

	local outerWindRing = createTransientPart({
		Name = "OuterWindSpellCircle",
		Size = Vector3.new(0.08, ringRadius * 2.32, ringRadius * 2.32),
		CFrame = CFrame.new(groundPos + Vector3.new(0, 0.06, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = PALETTE.WarmIvory,
		Material = Enum.Material.Neon,
		Transparency = 0.55,
		Shape = Enum.PartType.Cylinder,
		Parent = container,
	})

	local ascendHalos: { Part } = {}
	for i = 1, 2 do
		local halo = createTransientPart({
			Name = `AscendWindHalo_{i}`,
			Size = Vector3.new(0.24, skyRadius * 2.3, skyRadius * 2.3),
			CFrame = CFrame.new(groundPos + Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = if i == 1 then PALETTE.WarmIvory else PALETTE.SunlitGold,
			Material = Enum.Material.Neon,
			Transparency = 0.5,
			Shape = Enum.PartType.Cylinder,
			Parent = container,
		})
		table.insert(ascendHalos, halo)
	end

	local stoneLight = stone:FindFirstChildOfClass("PointLight")
	local initialDur = math.max(Config.Beacon.MinChannel, secondsLeft)

	local session: ActiveChannelVFX = {
		UserId = userId,
		Player = player,
		Character = character,
		Container = container,
		Stone = stone,
		Pillar = pillar,
		PillarCore = pillarCore,
		Ring = ring,
		OuterWindRing = outerWindRing,
		AscendHalos = ascendHalos,
		SkyBeams = skyBeams,
		PillarBaseLight = pillarLight,
		StoneLight = stoneLight,
		GroundPos = groundPos,
		StoneWorldPos = waistStartPos,
		StartedAt = os.clock(),
		InitialDuration = initialDur,
		TargetSecondsLeft = math.max(0, secondsLeft),
		VisualSecondsLeft = math.max(0, secondsLeft),
		LastWholeSecond = math.ceil(secondsLeft),
		SpinAngleRad = 0,
		OuterSpinAngleRad = 0,
		RaiseProgress = 0,
		RaiseTriggered = false,
		AnimTrack = nil,
		SavedMotors = {},
		Joints = nil,
		PoseTweens = {},
		Connections = {},
		Cleaned = false,
	}

	-- Start compact before `BeaconRaise` unfurls the spell circle & skyward beam
	orientRingAssembly(ring, groundPos, 0, ringRadius * 0.45)
	orientPillarAssembly(pillar, pillarCore, groundPos, 2.5, skyRadius * 0.45)

	activeChannelsByUserId[userId] = session
	startChannelAnimationAndMarker(session)
end

-- Spawns the Greed Island "Return" arrival descent flash at The Citadel destination
local function playArrivalDescentFlash(arrivalGroundPos: Vector3)
	local rootFolder = ensureClientVFXFolder()
	if not isWithinRenderBudget(arrivalGroundPos, -1) then
		return
	end

	local container = Instance.new("Folder")
	container.Name = "BeaconArrivalFlash"
	container.Parent = rootFolder

	local skyHeight = (Config.VFX.BeaconSkyPillarHeight or 168) * 0.75
	local beamPart = createTransientPart({
		Name = "ReturnArrivalColumn",
		Size = Vector3.new(skyHeight, 4.6, 4.6),
		CFrame = CFrame.new(arrivalGroundPos.X, arrivalGroundPos.Y + skyHeight * 0.5, arrivalGroundPos.Z)
			* CFrame.Angles(0, 0, math.rad(90)),
		Color = PALETTE.WarmIvory,
		Material = Enum.Material.Neon,
		Transparency = 0.16,
		Shape = Enum.PartType.Cylinder,
		Parent = container,
	})

	local landingRing = createTransientPart({
		Name = "ReturnLandingSeal",
		Size = Vector3.new(0.14, 3.2, 3.2),
		CFrame = CFrame.new(arrivalGroundPos + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = PALETTE.SunlitGold,
		Material = Enum.Material.Neon,
		Transparency = 0.15,
		Shape = Enum.PartType.Cylinder,
		Parent = container,
	})

	local flashDuration = Config.VFX.BeaconCompleteFlashSeconds or 0.56
	TweenService:Create(
		beamPart,
		TweenInfo.new(flashDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(skyHeight, 0.25, 0.25),
			Transparency = 1,
		}
	):Play()

	TweenService:Create(
		landingRing,
		TweenInfo.new(flashDuration, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.05, 16.5, 16.5),
			Transparency = 1,
		}
	):Play()

	task.delay(flashDuration + 0.08, function()
		if container.Parent ~= nil then
			container:Destroy()
		end
	end)
end

-- "Completed" VFX: Blinding golden-white Greed Island "Return" flash rocketing straight into the sky
local function playCompletedSkywardTeleportVFX(
	userId: number,
	departureGroundPos: Vector3,
	stoneStartPos: Vector3,
	character: Model?
)
	if isWithinRenderBudget(departureGroundPos, userId) then
		local rootFolder = ensureClientVFXFolder()
		local container = Instance.new("Folder")
		container.Name = `BeaconComplete_{userId}`
		container.Parent = rootFolder

		local flashDuration = Config.VFX.BeaconCompleteFlashSeconds or 0.56
		local skyHeight = (Config.VFX.BeaconSkyPillarHeight or 168) * 1.18
		local baseDiameter = (Config.VFX.BeaconSkyPillarRadius or 3.5) * 2.25

		-- 1. Bright golden-white spherical spell burst at hunter origin
		local flashSphere = createTransientPart({
			Name = "ReturnTeleportFlashCore",
			Size = Vector3.new(3.2, 3.2, 3.2),
			CFrame = CFrame.new(departureGroundPos + Vector3.new(0, 3.2, 0)),
			Color = PALETTE.PureWhite,
			Material = Enum.Material.Neon,
			Transparency = 0.05,
			Shape = Enum.PartType.Ball,
			Parent = container,
		})

		local flashLight = Instance.new("PointLight")
		flashLight.Color = PALETTE.WarmIvory
		flashLight.Brightness = 5.5
		flashLight.Range = 42
		flashLight.Shadows = false
		flashLight.Parent = flashSphere

		playSpatialSoundIfConfigured(AssetRegistry.Sounds.BeaconComplete, flashSphere, 0.85, 1.04)

		-- 2. Sky-piercing golden-white launch lance pinching razor-thin as it shoots into the heavens
		local skyLanceOuter = createTransientPart({
			Name = "ReturnSkyLaunchOuter",
			Size = Vector3.new(skyHeight, baseDiameter * 1.35, baseDiameter * 1.35),
			CFrame = CFrame.new(departureGroundPos.X, departureGroundPos.Y + skyHeight * 0.5, departureGroundPos.Z)
				* CFrame.Angles(0, 0, math.rad(90)),
			Color = PALETTE.SunlitGold,
			Material = Enum.Material.Neon,
			Transparency = 0.18,
			Shape = Enum.PartType.Cylinder,
			Parent = container,
		})

		local skyLanceCore = createTransientPart({
			Name = "ReturnSkyLaunchCore",
			Size = Vector3.new(skyHeight, baseDiameter * 0.72, baseDiameter * 0.72),
			CFrame = skyLanceOuter.CFrame,
			Color = PALETTE.PureWhite,
			Material = Enum.Material.Neon,
			Transparency = 0.04,
			Shape = Enum.PartType.Cylinder,
			Parent = container,
		})

		-- 3. Ascending spell comet (`BeaconStone` light orb streaking 160+ studs straight up into the sky)
		local ascendingComet = createTransientPart({
			Name = "ReturnAscendingOrb",
			Size = Vector3.new(2.4, 5.5, 2.4),
			CFrame = CFrame.new(stoneStartPos),
			Color = PALETTE.PureWhite,
			Material = Enum.Material.Neon,
			Transparency = 0.02,
			Shape = Enum.PartType.Ball,
			Parent = container,
		})

		local cometEmitter = Instance.new("ParticleEmitter")
		cometEmitter.Name = "SkyStreakSparks"
		if isUsableAssetId(AssetRegistry.VFX.BeaconSpark) then
			cometEmitter.Texture = AssetRegistry.VFX.BeaconSpark
		end
		cometEmitter.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.PureWhite),
			ColorSequenceKeypoint.new(0.45, PALETTE.SunlitGold),
			ColorSequenceKeypoint.new(1, PALETTE.SpellAzure),
		})
		cometEmitter.LightEmission = 1
		cometEmitter.LightInfluence = 0
		cometEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.55),
			NumberSequenceKeypoint.new(1, 0),
		})
		cometEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.1),
			NumberSequenceKeypoint.new(1, 1),
		})
		cometEmitter.Lifetime = NumberRange.new(0.28, 0.52)
		cometEmitter.Speed = NumberRange.new(14, 34)
		cometEmitter.SpreadAngle = Vector2.new(180, 180)
		cometEmitter.Rate = 0
		cometEmitter.Parent = flashSphere
		cometEmitter:Emit(28)

		-- 4. Expanding golden wind shockwave across the ground
		local shockRing = createTransientPart({
			Name = "ReturnGroundShockRing",
			Size = Vector3.new(0.18, 5.5, 5.5),
			CFrame = CFrame.new(departureGroundPos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = PALETTE.WarmIvory,
			Material = Enum.Material.Neon,
			Transparency = 0.12,
			Shape = Enum.PartType.Cylinder,
			Parent = container,
		})

		TweenService:Create(
			flashSphere,
			TweenInfo.new(flashDuration * 0.72, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Size = Vector3.new(14.5, 18.0, 14.5),
				Color = PALETTE.SunlitGold,
				Transparency = 1,
			}
		):Play()

		TweenService:Create(
			flashLight,
			TweenInfo.new(flashDuration * 0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Brightness = 0, Range = 12 }
		):Play()

		TweenService:Create(
			ascendingComet,
			TweenInfo.new(flashDuration * 0.85, Enum.EasingStyle.Cubic, Enum.EasingDirection.In),
			{
				CFrame = CFrame.new(departureGroundPos + Vector3.new(0, skyHeight * 0.96, 0)),
				Size = Vector3.new(0.6, 16.0, 0.6),
				Transparency = 0.85,
			}
		):Play()

		TweenService:Create(
			skyLanceOuter,
			TweenInfo.new(flashDuration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
			{
				CFrame = CFrame.new(
					departureGroundPos.X,
					departureGroundPos.Y + skyHeight * 0.72,
					departureGroundPos.Z
				) * CFrame.Angles(0, 0, math.rad(90)),
				Size = Vector3.new(skyHeight * 1.1, 0.25, 0.25),
				Transparency = 1,
			}
		):Play()

		TweenService:Create(
			skyLanceCore,
			TweenInfo.new(flashDuration * 0.9, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
			{
				CFrame = CFrame.new(
					departureGroundPos.X,
					departureGroundPos.Y + skyHeight * 0.75,
					departureGroundPos.Z
				) * CFrame.Angles(0, 0, math.rad(90)),
				Size = Vector3.new(skyHeight * 1.15, 0.12, 0.12),
				Transparency = 1,
			}
		):Play()

		local ringBurstDiameter = (Config.Beacon.EffectRadius * 2) * 2.65
		TweenService:Create(
			shockRing,
			TweenInfo.new(flashDuration * 0.88, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out),
			{
				Size = Vector3.new(0.05, ringBurstDiameter, ringBurstDiameter),
				Color = PALETTE.SunlitGold,
				Transparency = 1,
			}
		):Play()

		task.delay(flashDuration + 0.15, function()
			if container.Parent ~= nil then
				container:Destroy()
			end
		end)
	end

	-- Also check Citadel arrival landing flash so the teleported hunter sees the beam touch down at their new location
	if character ~= nil and character.Parent ~= nil then
		task.spawn(function()
			for _ = 1, 8 do
				local root = getCharacterRoot(character)
				if root ~= nil and (root.Position - departureGroundPos).Magnitude > 18 then
					local arrivalGround = resolveGroundPosition(root.Position, character)
					playArrivalDescentFlash(arrivalGround)
					return
				end
				task.wait(0.04)
			end
		end)
	end
end

-- "Cancelled" VFX: Violent shatter burst (`BeaconStone` breaks into tumbling shards, `BeaconPillar` & `BeaconRing` fracture)
local function playCancelledShatterVFX(userId: number, groundPos: Vector3, stonePos: Vector3)
	if not isWithinRenderBudget(groundPos, userId) then
		return
	end

	local rootFolder = ensureClientVFXFolder()
	local container = Instance.new("Folder")
	container.Name = `BeaconShatter_{userId}`
	container.Parent = rootFolder

	local shatterSeconds = Config.VFX.BeaconShatterSeconds or 0.68
	local pieceCount = Config.VFX.BeaconShatterPieceCount or 12

	-- 1. Crimson-amber interrupt shock flash at `BeaconStone` position
	local fractureCore = createTransientPart({
		Name = "BeaconInterruptShockCore",
		Size = Vector3.new(1.6, 1.6, 1.6),
		CFrame = CFrame.new(stonePos),
		Color = PALETTE.InterruptCrimson,
		Material = Enum.Material.Neon,
		Transparency = 0.08,
		Shape = Enum.PartType.Ball,
		Parent = container,
	})

	local shockLight = Instance.new("PointLight")
	shockLight.Color = PALETTE.InterruptCrimson
	shockLight.Brightness = 4.0
	shockLight.Range = 24
	shockLight.Shadows = false
	shockLight.Parent = fractureCore

	playSpatialSoundIfConfigured(AssetRegistry.Sounds.BeaconShatter, fractureCore, 0.9, 0.96)

	local sparkBurst = Instance.new("ParticleEmitter")
	sparkBurst.Name = "ShatterInterruptSparks"
	if isUsableAssetId(AssetRegistry.VFX.BeaconSpark) then
		sparkBurst.Texture = AssetRegistry.VFX.BeaconSpark
	end
	sparkBurst.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, PALETTE.WarmIvory),
		ColorSequenceKeypoint.new(0.35, PALETTE.SpellAzure),
		ColorSequenceKeypoint.new(0.7, PALETTE.InterruptCrimson),
		ColorSequenceKeypoint.new(1, PALETTE.InterruptAmber),
	})
	sparkBurst.LightEmission = 0.95
	sparkBurst.LightInfluence = 0.1
	sparkBurst.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.36),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparkBurst.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(1, 1),
	})
	sparkBurst.Lifetime = NumberRange.new(0.3, 0.58)
	sparkBurst.Speed = NumberRange.new(12, 28)
	sparkBurst.SpreadAngle = Vector2.new(180, 180)
	sparkBurst.Acceleration = Vector3.new(0, -34, 0)
	sparkBurst.Rate = 0
	sparkBurst.Parent = fractureCore
	sparkBurst:Emit(26)

	TweenService:Create(
		fractureCore,
		TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(7.4, 7.4, 7.4),
			Color = PALETTE.InterruptAmber,
			Transparency = 1,
		}
	):Play()

	TweenService:Create(
		shockLight,
		TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Brightness = 0 }
	):Play()

	-- 2. Fracturing sky pillar remnant collapsing rapidly in crimson-gold static
	local collapseHeight = math.min(54, Config.VFX.BeaconSkyPillarHeight or 168)
	local brokenPillar = createTransientPart({
		Name = "FracturedBeaconPillar",
		Size = Vector3.new(collapseHeight, 5.8, 5.8),
		CFrame = CFrame.new(groundPos.X, groundPos.Y + collapseHeight * 0.5, groundPos.Z)
			* CFrame.Angles(0, 0, math.rad(90)),
		Color = PALETTE.InterruptCrimson,
		Material = Enum.Material.ForceField,
		Transparency = 0.22,
		Shape = Enum.PartType.Cylinder,
		Parent = container,
	})

	TweenService:Create(
		brokenPillar,
		TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.In),
		{
			CFrame = CFrame.new(groundPos.X, groundPos.Y + 3.0, groundPos.Z) * CFrame.Angles(0, 0, math.rad(90)),
			Size = Vector3.new(6.0, 11.5, 11.5),
			Color = PALETTE.InterruptAmber,
			Transparency = 1,
		}
	):Play()

	-- 3. `BeaconRing` breaks into 6 skidding broken seal slabs sliding outward across the ground
	local ringRadius = Config.Beacon.EffectRadius or 4.6
	for i = 1, 6 do
		local angle = ((i - 1) / 6) * (math.pi * 2) + (i % 2) * 0.14
		local radialDir = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local startArcPos = groundPos + radialDir * (ringRadius * 0.85) + Vector3.new(0, 0.12, 0)
		local endArcPos = groundPos + radialDir * (ringRadius * 1.65) + Vector3.new(0, 0.04, 0)

		local brokenArc = createTransientPart({
			Name = `BrokenSealSlab_{i}`,
			Size = Vector3.new(2.1, 0.14, 0.58),
			CFrame = CFrame.lookAt(startArcPos, startArcPos + radialDir) * CFrame.Angles(0, math.rad(90), 0),
			Color = if i % 2 == 0 then PALETTE.InterruptCrimson else PALETTE.RelicGold,
			Material = Enum.Material.Neon,
			Transparency = 0.18,
			Parent = container,
		})

		TweenService:Create(
			brokenArc,
			TweenInfo.new(0.44, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				CFrame = CFrame.lookAt(endArcPos, endArcPos + radialDir)
					* CFrame.Angles(math.rad(14 * (if i % 2 == 0 then 1 else -1)), math.rad(108), math.rad(18)),
				Size = Vector3.new(0.9, 0.06, 0.25),
				Transparency = 1,
			}
		):Play()
	end

	-- 4. `BeaconStone` bursts into angular crystal, gold & limestone shatter chips tumbling under gravity
	local chips: { ShatterChip } = {}
	for i = 1, pieceCount do
		local theta = ((i - 1) / pieceCount) * (math.pi * 2) + math.sin(i * 2.1) * 0.28
		local horizSpeed = 7.5 + (i % 4) * 3.4
		local upSpeed = 8.0 + (i % 3) * 4.2

		local isCrystal = (i % 3 ~= 0)
		local chipColor = if i % 4 == 0
			then PALETTE.InterruptCrimson
			elseif i % 3 == 0 then PALETTE.RelicStone
			elseif i % 2 == 0 then PALETTE.SpellAzure
			else PALETTE.RelicGold
		local chipMaterial = if isCrystal then Enum.Material.Glass else Enum.Material.Limestone

		local chipPart: BasePart
		if isCrystal then
			local wedge = Instance.new("WedgePart")
			wedge.Name = `BeaconShatterChip_{i}`
			wedge.Size = Vector3.new(0.24 + (i % 2) * 0.1, 0.38 + (i % 3) * 0.12, 0.28 + (i % 2) * 0.1)
			wedge.Color = chipColor
			wedge.Material = if i % 4 == 0 then Enum.Material.Neon else chipMaterial
			wedge.Transparency = 0.08
			wedge.Anchored = true
			wedge.CanCollide = false
			wedge.CanQuery = false
			wedge.CanTouch = false
			wedge.CastShadow = false
			wedge.Parent = container
			chipPart = wedge
		else
			chipPart = createTransientPart({
				Name = `BeaconShatterChip_{i}`,
				Size = Vector3.new(0.32, 0.24, 0.28),
				CFrame = CFrame.new(stonePos),
				Color = chipColor,
				Material = chipMaterial,
				Transparency = 0.04,
				Parent = container,
			})
		end

		local startOffset = Vector3.new(math.cos(theta) * 0.22, ((i % 3) - 1) * 0.18, math.sin(theta) * 0.22)
		local initPos = stonePos + startOffset
		local initRot = Vector3.new(i * 0.7, theta, i * 1.1)
		chipPart.CFrame = CFrame.new(initPos) * CFrame.Angles(initRot.X, initRot.Y, initRot.Z)

		table.insert(chips, {
			Part = chipPart,
			Position = initPos,
			Velocity = Vector3.new(math.cos(theta) * horizSpeed, upSpeed, math.sin(theta) * horizSpeed),
			Rotation = initRot,
			AngularVelocity = Vector3.new(
				(if i % 2 == 0 then 1 else -1) * (9 + (i % 4) * 3),
				(if i % 3 == 0 then -1 else 1) * (11 + (i % 3) * 3),
				7 + (i % 5) * 2
			),
			GroundY = groundPos.Y + 0.14,
			BaseTransparency = chipPart.Transparency,
		})
	end

	table.insert(activeShatterBursts, {
		Container = container,
		StartedAt = os.clock(),
		Duration = shatterSeconds,
		Chips = chips,
	})
end

local function stepActiveChannels(dt: number)
	local now = os.clock()
	local skyHeight = Config.VFX.BeaconSkyPillarHeight or 168
	local skyRadius = Config.VFX.BeaconSkyPillarRadius or 3.5
	local ringDiameter = (Config.Beacon.EffectRadius or 4.6) * 2
	local minSpinRad = math.rad(Config.VFX.BeaconRingSpinMinDeg or 55)
	local maxSpinRad = math.rad(Config.VFX.BeaconRingSpinMaxDeg or 235)

	for _, session in activeChannelsByUserId do
		if session.Cleaned then
			continue
		end

		-- Smoothly track remaining channel countdown between whole-second server broadcasts
		session.VisualSecondsLeft = math.max(0, session.VisualSecondsLeft - dt)
		local drift = session.TargetSecondsLeft - session.VisualSecondsLeft
		if math.abs(drift) > 1.15 then
			session.VisualSecondsLeft = session.TargetSecondsLeft
		else
			session.VisualSecondsLeft += drift * math.min(1, dt * 5)
		end

		local progress = 1 - math.clamp(session.VisualSecondsLeft / math.max(1, session.InitialDuration), 0, 1)

		-- Refresh character & ground anchor if character is present
		if session.Player ~= nil and session.Player.Character ~= nil then
			session.Character = session.Player.Character
		end
		local root = getCharacterRoot(session.Character)
		if root ~= nil then
			local targetGround = resolveGroundPosition(root.Position, session.Character)
			session.GroundPos = session.GroundPos:Lerp(targetGround, math.min(1, dt * 14))
		end

		-- Smoothly advance `RaiseProgress` (0 = waist reach, 1 = raised overhead post-BeaconRaise)
		local targetRaise = if session.RaiseTriggered then 1 else 0.15
		session.RaiseProgress += (targetRaise - session.RaiseProgress) * math.min(1, dt * 9.5)

		-- Update `BeaconStone` world position (waist -> raised skyward palm with gentle float & spin)
		local waistWorldPos: Vector3
		local raisedWorldPos: Vector3
		if root ~= nil then
			local rootCF = root.CFrame
			waistWorldPos = (rootCF * CFrame.new(0.95, -0.55, -0.25)).Position
			local bob = math.sin((now - session.StartedAt) * 4.2) * 0.16
			raisedWorldPos = (rootCF * CFrame.new(0.75, 3.35 + bob, -0.35)).Position
		else
			waistWorldPos = session.GroundPos + Vector3.new(0.85, 2.3, -0.25)
			raisedWorldPos = session.GroundPos + Vector3.new(0.65, 6.1, -0.25)
		end

		local stonePos = waistWorldPos:Lerp(raisedWorldPos, session.RaiseProgress)
		session.StoneWorldPos = stonePos
		local stoneSpin = (now - session.StartedAt) * (2.2 + progress * 5.2)
		orientStoneAssembly(session.Stone, CFrame.new(stonePos), stoneSpin)

		if session.StoneLight ~= nil then
			session.StoneLight.Brightness = 1.5 + progress * 2.2 + math.sin(now * 7) * 0.25
		end

		-- Spin `BeaconRing` & counter-rotating outer wind circle on the ground (faster as teleport nears)
		local spinSpeed = minSpinRad + (maxSpinRad - minSpinRad) * (progress * progress)
		session.SpinAngleRad = (session.SpinAngleRad + spinSpeed * dt) % (math.pi * 2)
		session.OuterSpinAngleRad = (session.OuterSpinAngleRad - spinSpeed * 0.68 * dt) % (math.pi * 2)

		local unfurlAlpha = math.clamp(0.32 + session.RaiseProgress * 0.68, 0.32, 1)
		local pulseScale = 1 + math.sin(now * (4.5 + progress * 7.0)) * 0.035
		local activeRingDiam = ringDiameter * unfurlAlpha * pulseScale
		orientRingAssembly(session.Ring, session.GroundPos, session.SpinAngleRad, activeRingDiam)

		local outerDiam = activeRingDiam * 1.18
		session.OuterWindRing.Size = Vector3.new(0.08, outerDiam, outerDiam)
		session.OuterWindRing.CFrame = CFrame.new(session.GroundPos + Vector3.new(0, 0.06, 0))
			* CFrame.Angles(0, session.OuterSpinAngleRad, 0)
			* CFrame.Angles(0, 0, math.rad(90))
		session.OuterWindRing.Transparency = 0.72 - session.RaiseProgress * (0.22 + progress * 0.16)

		-- Grow & pulse towering skyward `BeaconPillar` (visible from afar across Contested Zone)
		local activeHeight = math.max(3, skyHeight * math.clamp(session.RaiseProgress * 1.05, 0.04, 1))
		local activePillarDiam = (skyRadius * 2)
			* (0.55 + 0.45 * session.RaiseProgress)
			* (1 - progress * 0.18 + math.sin(now * (5 + progress * 8)) * 0.045)
		orientPillarAssembly(session.Pillar, session.PillarCore, session.GroundPos, activeHeight, activePillarDiam)

		session.Pillar.Transparency = 0.68 - session.RaiseProgress * (0.24 + progress * 0.12)
		session.PillarCore.Transparency = 0.62 - session.RaiseProgress * (0.36 + progress * 0.12)
		session.PillarCore.Color = PALETTE.WarmIvory:Lerp(PALETTE.PureWhite, progress * 0.75)

		for idx, beam in session.SkyBeams do
			local widthScale = math.clamp(session.RaiseProgress, 0.1, 1) * (1 + progress * 0.18)
			if idx == 1 then
				beam.Width0 = skyRadius * 2.5 * widthScale
				beam.Width1 = skyRadius * 1.55 * widthScale
			else
				beam.Width0 = skyRadius * 1.15 * widthScale
				beam.Width1 = skyRadius * 0.65 * widthScale
			end
		end

		if session.PillarBaseLight ~= nil then
			session.PillarBaseLight.Brightness = (1.6 + progress * 2.0) * session.RaiseProgress
		end

		-- Animate climbing golden-white wind halos ascending up `BeaconPillar`
		local climbRate = 0.42 + progress * 0.95
		for idx, halo in session.AscendHalos do
			local phase = ((now - session.StartedAt) * climbRate + (idx - 1) * 0.5) % 1
			local climbY = phase * math.min(activeHeight * 0.78, 92)
			local haloDiam = activePillarDiam * (1.28 - phase * 0.42)
			halo.Size = Vector3.new(0.22, math.max(0.4, haloDiam), math.max(0.4, haloDiam))
			halo.CFrame = CFrame.new(session.GroundPos.X, session.GroundPos.Y + 0.4 + climbY, session.GroundPos.Z)
				* CFrame.Angles(0, 0, math.rad(90))
			local fadeEdge = math.sin(phase * math.pi)
			halo.Transparency = 1 - (fadeEdge * 0.62 * session.RaiseProgress)
		end
	end
end

local function stepShatterBursts(dt: number)
	local now = os.clock()
	local gravity = Vector3.new(0, -48, 0)

	for index = #activeShatterBursts, 1, -1 do
		local burst = activeShatterBursts[index]
		local elapsed = now - burst.StartedAt
		if elapsed >= burst.Duration then
			if burst.Container.Parent ~= nil then
				burst.Container:Destroy()
			end
			table.remove(activeShatterBursts, index)
			continue
		end

		local alpha = math.clamp(elapsed / burst.Duration, 0, 1)
		local fadeAlpha = alpha * alpha
		for _, chip in burst.Chips do
			if chip.Part.Parent == nil then
				continue
			end
			chip.Velocity += gravity * dt
			local nextPos = chip.Position + chip.Velocity * dt
			if nextPos.Y <= chip.GroundY and chip.Velocity.Y < 0 then
				nextPos = Vector3.new(nextPos.X, chip.GroundY, nextPos.Z)
				chip.Velocity = Vector3.new(chip.Velocity.X * 0.58, -chip.Velocity.Y * 0.34, chip.Velocity.Z * 0.58)
				chip.AngularVelocity *= 0.65
			end
			chip.Position = nextPos
			chip.Rotation += chip.AngularVelocity * dt
			chip.Part.CFrame = CFrame.new(chip.Position)
				* CFrame.Angles(chip.Rotation.X, chip.Rotation.Y, chip.Rotation.Z)
			chip.Part.Transparency = chip.BaseTransparency + (1 - chip.BaseTransparency) * fadeAlpha
		end
	end
end

local function onBeaconStateEvent(playerId: any, state: any, secondsLeft: any)
	if type(playerId) ~= "number" or type(state) ~= "string" then
		return
	end
	local remaining = if type(secondsLeft) == "number" and secondsLeft == secondsLeft then math.max(0, secondsLeft) else 0

	if state == "Channeling" then
		startOrUpdateChannelSession(playerId, remaining)
	elseif state == "Completed" then
		local existing = activeChannelsByUserId[playerId]
		local player = Players:GetPlayerByUserId(playerId)
		local character = if existing ~= nil and existing.Character ~= nil
			then existing.Character
			elseif player ~= nil then player.Character
			else nil

		local departureGroundPos: Vector3? = if existing ~= nil then existing.GroundPos else nil
		local stonePos: Vector3? = if existing ~= nil then existing.StoneWorldPos else nil

		if existing ~= nil then
			cleanupChannelSession(existing, false)
		end

		if departureGroundPos == nil then
			local root = getCharacterRoot(character)
			if root ~= nil then
				departureGroundPos = resolveGroundPosition(root.Position, character)
				stonePos = root.Position + Vector3.new(0, 2.5, 0)
			end
		end

		if departureGroundPos ~= nil then
			playCompletedSkywardTeleportVFX(
				playerId,
				departureGroundPos,
				stonePos or (departureGroundPos + Vector3.new(0, 5.2, 0)),
				character
			)
		end
	elseif state == "Cancelled" then
		local existing = activeChannelsByUserId[playerId]
		local player = Players:GetPlayerByUserId(playerId)
		local character = if existing ~= nil and existing.Character ~= nil
			then existing.Character
			elseif player ~= nil then player.Character
			else nil

		local groundPos: Vector3? = if existing ~= nil then existing.GroundPos else nil
		local stonePos: Vector3? = if existing ~= nil then existing.StoneWorldPos else nil

		if existing ~= nil then
			cleanupChannelSession(existing, true)
		end

		if groundPos == nil then
			local root = getCharacterRoot(character)
			if root ~= nil then
				groundPos = resolveGroundPosition(root.Position, character)
				stonePos = root.Position + Vector3.new(0.6, 1.8, -0.2)
			end
		end

		if groundPos ~= nil then
			playCancelledShatterVFX(
				playerId,
				groundPos,
				stonePos or (groundPos + Vector3.new(0, 4.2, 0))
			)
		end
	end
end

function BeaconVFXController:OnBeaconRaise(listener: BeaconRaiseListener): () -> ()
	table.insert(beaconRaiseListeners, listener)
	return function()
		local idx = table.find(beaconRaiseListeners, listener)
		if idx ~= nil then
			table.remove(beaconRaiseListeners, idx)
		end
	end
end

function BeaconVFXController:IsPlayerChannelingVFX(userId: number): boolean
	local session = activeChannelsByUserId[userId]
	return session ~= nil and not session.Cleaned
end

function BeaconVFXController:Init(_controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true
	ensureClientVFXFolder()
end

function BeaconVFXController:Start()
	if isStarted then
		return
	end
	isStarted = true

	-- Locally hide server-spawned static BeaconPillar / BeaconRing duplicates so client animations stay clean
	local existingEffects = Workspace:FindFirstChild(SERVER_EFFECTS_FOLDER_NAME)
	if existingEffects ~= nil then
		scanAndSuppressServerBeaconFolder(existingEffects)
	end
	Workspace.ChildAdded:Connect(function(child: Instance)
		if child.Name == SERVER_EFFECTS_FOLDER_NAME then
			scanAndSuppressServerBeaconFolder(child)
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		local session = activeChannelsByUserId[player.UserId]
		if session ~= nil then
			cleanupChannelSession(session, true)
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		local clampedDt = math.min(dt, 0.1)
		stepActiveChannels(clampedDt)
		stepShatterBursts(clampedDt)
	end)

	task.spawn(function()
		local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 15)
		if remotesFolder == nil then
			warn("[BeaconVFXController] ReplicatedStorage.Remotes was not found within timeout.")
			return
		end
		local remoteInst = remotesFolder:WaitForChild("BeaconState", 15)
		if remoteInst ~= nil and remoteInst:IsA("RemoteEvent") then
			beaconStateRemote = remoteInst
			remoteInst.OnClientEvent:Connect(onBeaconStateEvent)
		else
			warn("[BeaconVFXController] RemoteEvent BeaconState was not found.")
		end
	end)
end

return BeaconVFXController
