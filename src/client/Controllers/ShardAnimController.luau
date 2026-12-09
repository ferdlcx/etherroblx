--!strict
-- Client-only Procedural Hover & Gentle Aura Wingbeat Controller for Character `ShardModel` (Fase 6):
--   * Strictly adheres to docs/CONTRACTS.md §6:
--       - Model `ShardModel` mounted on character
--       - Attachment `BackAttach` (on character torso) & Attachment `ShardAnchor` (on `ShardModel`)
--   * Zero-lag client `Motor6D` articulation (preserves all contract Part & Attachment names untouched):
--       - Smooth hovering bob, figure-8 wind drift, and velocity-responsive aerodynamic lean at `BackAttach`
--       - Symmetrical gentle wingbeat ("kepakan aura halus") with travelling-wave phase lag across layered feathers
--       - Trailing breeze-ribbon sway, counter-rotating solar/wind aura halos, and synchronized `PointLight` pulse
--   * Runs purely on the client for all visible Hunters within `Config.VFX.MaxRenderDistance` (zero network overhead).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

type WingJointEntry = {
	Motor: Motor6D,
	Side: number, -- -1 for Left, +1 for Right
	HingePivot: CFrame,
	RelToHinge: CFrame,
	PhaseLagRad: number,
	AmplitudeScale: number,
	IsStreamer: boolean,
}

type HaloJointEntry = {
	Motor: Motor6D,
	BaseOffset: CFrame,
	SpeedMultiplier: number,
}

type ActiveShardRig = {
	Character: Model,
	ShardModel: Model,
	TorsoPart: BasePart,
	PrimaryHub: BasePart,
	BackAttach: Attachment,
	ShardAnchor: Attachment,
	BaseBackCFrame: CFrame,
	BaseAnchorCFrame: CFrame,
	RootMotor: Motor6D,
	DisabledConstraints: { Constraint },
	DisabledWelds: { WeldConstraint },
	CreatedMotors: { Motor6D },
	WingJoints: { WingJointEntry },
	HaloJoints: { HaloJointEntry },
	SunGemMotor: Motor6D?,
	SunGemBaseOffset: CFrame?,
	AuraLight: PointLight?,
	BaseLightBrightness: number,
	BaseLightRange: number,
	WindMotes: ParticleEmitter?,
	BaseMotesRate: number,
	PhaseSeed: number,
	SmoothedLeanAlpha: number,
	SmoothedAirAlpha: number,
	HaloAngleRad: number,
	Connections: { RBXScriptConnection },
	Cleaned: boolean,
}

local ShardAnimController = {}

local activeRigsByModel: { [Model]: ActiveShardRig } = {}
local watchedCharacters: { [Model]: { RBXScriptConnection } } = {}
local phaseCounter = 0
local isInitialized = false
local isStarted = false

local function parseWingPartInfo(partName: string): (number?, number, boolean)
	local side: number? = nil
	if string.sub(partName, 1, 4) == "Left" then
		side = -1
	elseif string.sub(partName, 1, 5) == "Right" then
		side = 1
	end
	if side == nil then
		return nil, 0, false
	end

	if string.find(partName, "Streamer", 1, true) ~= nil or string.find(partName, "Ribbon", 1, true) ~= nil then
		return side, 3, true
	end

	local featherIdxStr = string.match(partName, "_(%d+)$")
	if featherIdxStr ~= nil then
		local idx = tonumber(featherIdxStr) or 1
		return side, idx, false
	end

	if
		string.find(partName, "Wing", 1, true) ~= nil
		or string.find(partName, "Feather", 1, true) ~= nil
		or string.find(partName, "Pinion", 1, true) ~= nil
	then
		return side, 0, false
	end

	return nil, 0, false
end

local function isHaloPartName(partName: string): (boolean, number)
	if string.find(partName, "Solar", 1, true) ~= nil and string.find(partName, "Halo", 1, true) ~= nil then
		return true, 1.0
	end
	if string.find(partName, "Halo", 1, true) ~= nil then
		return true, -1.35
	end
	return false, 0
end

local function findDirectHubWeld(part: BasePart, hub: BasePart): WeldConstraint?
	for _, child in part:GetChildren() do
		if child:IsA("WeldConstraint") and child.Enabled then
			if (child.Part0 == hub and child.Part1 == part) or (child.Part0 == part and child.Part1 == hub) then
				return child
			end
		end
	end
	for _, child in hub:GetChildren() do
		if child:IsA("WeldConstraint") and child.Enabled then
			if (child.Part0 == hub and child.Part1 == part) or (child.Part0 == part and child.Part1 == hub) then
				return child
			end
		end
	end
	return nil
end

local function cleanupShardRig(rig: ActiveShardRig)
	if rig.Cleaned then
		return
	end
	rig.Cleaned = true

	if activeRigsByModel[rig.ShardModel] == rig then
		activeRigsByModel[rig.ShardModel] = nil
	end

	for _, conn in rig.Connections do
		conn:Disconnect()
	end
	table.clear(rig.Connections)

	for _, motor in rig.CreatedMotors do
		if motor.Parent ~= nil then
			motor:Destroy()
		end
	end
	table.clear(rig.CreatedMotors)

	for _, weld in rig.DisabledWelds do
		if weld.Parent ~= nil then
			weld.Enabled = true
		end
	end
	table.clear(rig.DisabledWelds)

	for _, constraint in rig.DisabledConstraints do
		if constraint.Parent ~= nil then
			constraint.Enabled = true
		end
	end
	table.clear(rig.DisabledConstraints)

	if rig.AuraLight ~= nil and rig.AuraLight.Parent ~= nil then
		rig.AuraLight.Brightness = rig.BaseLightBrightness
		rig.AuraLight.Range = rig.BaseLightRange
	end
	if rig.WindMotes ~= nil and rig.WindMotes.Parent ~= nil then
		rig.WindMotes.Rate = rig.BaseMotesRate
	end
end

local function resolveShardAttachments(character: Model, shardModel: Model): (BasePart?, Attachment?, BasePart?, Attachment?)
	local backAttachInst = character:FindFirstChild("BackAttach", true)
	if backAttachInst == nil or not backAttachInst:IsA("Attachment") then
		return nil, nil, nil, nil
	end
	local torsoParent = backAttachInst.Parent
	if torsoParent == nil or not torsoParent:IsA("BasePart") then
		return nil, nil, nil, nil
	end

	local primary = shardModel.PrimaryPart
	local anchorInst: Instance? = if primary ~= nil
		then primary:FindFirstChild("ShardAnchor")
		else shardModel:FindFirstChild("ShardAnchor", true)
	if anchorInst == nil or not anchorInst:IsA("Attachment") then
		anchorInst = shardModel:FindFirstChild("ShardAnchor", true)
	end
	if anchorInst == nil or not anchorInst:IsA("Attachment") then
		return nil, nil, nil, nil
	end

	local hubPart = if primary ~= nil
		then primary
		elseif anchorInst.Parent ~= nil and anchorInst.Parent:IsA("BasePart") then anchorInst.Parent
		else nil
	if hubPart == nil then
		return nil, nil, nil, nil
	end

	return torsoParent, backAttachInst, hubPart, anchorInst
end

local function bindShardModelRig(character: Model, shardModel: Model)
	if activeRigsByModel[shardModel] ~= nil then
		return
	end
	if shardModel.Parent ~= character then
		return
	end

	local torsoPart, backAttach, hubPart, shardAnchor = resolveShardAttachments(character, shardModel)
	if torsoPart == nil or backAttach == nil or hubPart == nil or shardAnchor == nil then
		return
	end

	local disabledConstraints: { Constraint } = {}
	local disabledWelds: { WeldConstraint } = {}
	local createdMotors: { Motor6D } = {}
	local wingJoints: { WingJointEntry } = {}
	local haloJoints: { HaloJointEntry } = {}

	-- Temporarily disable RigidConstraint on client while preserving BackAttach & ShardAnchor intact (CONTRACTS.md §6)
	for _, desc in shardModel:GetDescendants() do
		if desc:IsA("RigidConstraint") and desc.Enabled then
			if
				(desc.Attachment0 == backAttach and desc.Attachment1 == shardAnchor)
				or (desc.Attachment0 == shardAnchor and desc.Attachment1 == backAttach)
				or desc.Name == "ShardBackBinding"
			then
				desc.Enabled = false
				table.insert(disabledConstraints, desc)
			end
		end
	end

	local baseBackCF = backAttach.CFrame
	local baseAnchorCF = shardAnchor.CFrame

	local rootMotor = Instance.new("Motor6D")
	rootMotor.Name = "ClientShardHoverMotor"
	rootMotor.Part0 = torsoPart
	rootMotor.Part1 = hubPart
	rootMotor.C0 = baseBackCF
	rootMotor.C1 = baseAnchorCF
	rootMotor.Parent = hubPart
	table.insert(createdMotors, rootMotor)

	local sunGemMotor: Motor6D? = nil
	local sunGemBaseOffset: CFrame? = nil

	-- Discover & articulate wings, feathers, streamers, halos, and sun core gem directly welded to `ShardCoreHub`
	for _, child in shardModel:GetChildren() do
		if child:IsA("BasePart") and child ~= hubPart then
			local side, featherIdx, isStreamer = parseWingPartInfo(child.Name)
			local isHalo, haloSpeedMult = isHaloPartName(child.Name)
			local isSunGem = (child.Name == "GarudaSunGem")

			if side ~= nil or isHalo or isSunGem then
				local directWeld = findDirectHubWeld(child, hubPart)
				if directWeld ~= nil then
					local baseOffset = hubPart.CFrame:ToObjectSpace(child.CFrame)
					directWeld.Enabled = false
					table.insert(disabledWelds, directWeld)

					local subMotor = Instance.new("Motor6D")
					subMotor.Name = `ClientShardMotor_{child.Name}`
					subMotor.Part0 = hubPart
					subMotor.Part1 = child
					subMotor.C0 = baseOffset
					subMotor.C1 = CFrame.identity
					subMotor.Parent = child
					table.insert(createdMotors, subMotor)

					if side ~= nil then
						local hingePivot = if isStreamer
							then CFrame.new(side * 0.42, -0.35, 0.16)
							else CFrame.new(side * 0.24, 0.24, 0.04)
						local relToHinge = hingePivot:Inverse() * baseOffset
						local phaseLag = if isStreamer then 0.72 else (featherIdx * 0.17)
						local ampScale = if isStreamer
							then 0.85
							elseif featherIdx == 0 then 0.88
							else math.clamp(0.80 + featherIdx * 0.07, 0.80, 1.24)

						table.insert(wingJoints, {
							Motor = subMotor,
							Side = side,
							HingePivot = hingePivot,
							RelToHinge = relToHinge,
							PhaseLagRad = phaseLag,
							AmplitudeScale = ampScale,
							IsStreamer = isStreamer,
						})
					elseif isHalo then
						table.insert(haloJoints, {
							Motor = subMotor,
							BaseOffset = baseOffset,
							SpeedMultiplier = haloSpeedMult,
						})
					elseif isSunGem then
						sunGemMotor = subMotor
						sunGemBaseOffset = baseOffset
					end
				end
			end
		end
	end

	local auraLight = hubPart:FindFirstChildOfClass("PointLight")
	local windMotes = hubPart:FindFirstChildOfClass("ParticleEmitter")

	phaseCounter += 1
	local rig: ActiveShardRig = {
		Character = character,
		ShardModel = shardModel,
		TorsoPart = torsoPart,
		PrimaryHub = hubPart,
		BackAttach = backAttach,
		ShardAnchor = shardAnchor,
		BaseBackCFrame = baseBackCF,
		BaseAnchorCFrame = baseAnchorCF,
		RootMotor = rootMotor,
		DisabledConstraints = disabledConstraints,
		DisabledWelds = disabledWelds,
		CreatedMotors = createdMotors,
		WingJoints = wingJoints,
		HaloJoints = haloJoints,
		SunGemMotor = sunGemMotor,
		SunGemBaseOffset = sunGemBaseOffset,
		AuraLight = auraLight,
		BaseLightBrightness = if auraLight ~= nil then auraLight.Brightness else 1.45,
		BaseLightRange = if auraLight ~= nil then auraLight.Range else 12,
		WindMotes = windMotes,
		BaseMotesRate = if windMotes ~= nil then windMotes.Rate else 12,
		PhaseSeed = phaseCounter * 1.37,
		SmoothedLeanAlpha = 0,
		SmoothedAirAlpha = 0,
		HaloAngleRad = 0,
		Connections = {},
		Cleaned = false,
	}

	activeRigsByModel[shardModel] = rig

	table.insert(
		rig.Connections,
		shardModel.AncestryChanged:Connect(function(_, newParent: Instance?)
			if newParent ~= character then
				cleanupShardRig(rig)
			end
		end)
	)

	table.insert(
		rig.Connections,
		character.AncestryChanged:Connect(function(_, newParent: Instance?)
			if newParent == nil then
				cleanupShardRig(rig)
			end
		end)
	)
end

local function tryBindShardWithRetry(character: Model, shardModel: Model)
	bindShardModelRig(character, shardModel)
	if activeRigsByModel[shardModel] ~= nil then
		return
	end

	-- Stream/replication safety: retry briefly if `PrimaryPart`, `ShardAnchor`, or `BackAttach` arrives a frame later
	task.spawn(function()
		for _ = 1, 10 do
			task.wait(0.1)
			if shardModel.Parent ~= character or character.Parent == nil then
				return
			end
			bindShardModelRig(character, shardModel)
			if activeRigsByModel[shardModel] ~= nil then
				return
			end
		end
	end)
end

local function unwatchCharacter(character: Model)
	local conns = watchedCharacters[character]
	if conns ~= nil then
		for _, conn in conns do
			conn:Disconnect()
		end
		watchedCharacters[character] = nil
	end

	for shardModel, rig in activeRigsByModel do
		if rig.Character == character or shardModel.Parent == character then
			cleanupShardRig(rig)
		end
	end
end

local function watchCharacter(character: Model?)
	if character == nil or watchedCharacters[character] ~= nil then
		return
	end

	local conns: { RBXScriptConnection } = {}
	watchedCharacters[character] = conns

	for _, child in character:GetChildren() do
		if child:IsA("Model") and child.Name == "ShardModel" then
			tryBindShardWithRetry(character, child)
		end
	end

	table.insert(
		conns,
		character.ChildAdded:Connect(function(child: Instance)
			if child:IsA("Model") and child.Name == "ShardModel" then
				tryBindShardWithRetry(character, child)
			end
		end)
	)

	table.insert(
		conns,
		character.ChildRemoved:Connect(function(child: Instance)
			if child:IsA("Model") then
				local rig = activeRigsByModel[child]
				if rig ~= nil then
					cleanupShardRig(rig)
				end
			end
		end)
	)

	table.insert(
		conns,
		character.AncestryChanged:Connect(function(_, newParent: Instance?)
			if newParent == nil then
				unwatchCharacter(character)
			end
		end)
	)
end

local function hookPlayer(player: Player)
	if player.Character ~= nil then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(function(character: Model)
		watchCharacter(character)
	end)
	player.CharacterRemoving:Connect(function(character: Model)
		unwatchCharacter(character)
	end)
end

local function stepActiveShardRigs(dt: number)
	local now = os.clock()
	local camera = Workspace.CurrentCamera
	local camPos = if camera ~= nil then camera.CFrame.Position else nil
	local maxDist = Config.VFX.MaxRenderDistance or 260
	local localChar = if Players.LocalPlayer ~= nil then Players.LocalPlayer.Character else nil

	local hoverAmp = Config.VFX.ShardHoverAmplitudeStuds or 0.19
	local hoverFreqHz = Config.VFX.ShardHoverFrequencyHz or 0.68
	local baseFlapYawRad = math.rad(Config.VFX.ShardFlapYawDeg or 9.5)
	local baseFlapRollRad = math.rad(Config.VFX.ShardFlapRollDeg or 6.2)
	local baseFlapFreqHz = Config.VFX.ShardFlapFrequencyHz or 0.86
	local haloSpinRadPerSec = math.rad(Config.VFX.ShardHaloSpinDegPerSec or 20)
	local maxMoveLeanRad = math.rad(Config.VFX.ShardMoveLeanMaxDeg or 11)

	for _, rig in activeRigsByModel do
		if rig.Cleaned then
			continue
		end
		if
			rig.ShardModel.Parent ~= rig.Character
			or rig.Character.Parent == nil
			or rig.RootMotor.Parent == nil
			or rig.TorsoPart.Parent == nil
		then
			cleanupShardRig(rig)
			continue
		end

		-- Distance LOD budget: skip distant off-camera characters while keeping local Hunter always active
		if camPos ~= nil and rig.Character ~= localChar then
			if (rig.TorsoPart.Position - camPos).Magnitude > maxDist then
				continue
			end
		end

		-- Measure character horizontal movement speed & airborne state for responsive aura physics
		local rootPart = rig.Character:FindFirstChild("HumanoidRootPart")
		local horizSpeed = 0
		local vertSpeed = 0
		if rootPart ~= nil and rootPart:IsA("BasePart") then
			local vel = rootPart.AssemblyLinearVelocity
			horizSpeed = Vector3.new(vel.X, 0, vel.Z).Magnitude
			vertSpeed = vel.Y
		end

		local targetLeanAlpha = math.clamp(horizSpeed / 20, 0, 1.25)
		local targetAirAlpha = if math.abs(vertSpeed) > 2.2 then 1 else 0
		local smoothFactor = math.clamp(dt * 7.5, 0, 1)
		rig.SmoothedLeanAlpha += (targetLeanAlpha - rig.SmoothedLeanAlpha) * smoothFactor
		rig.SmoothedAirAlpha += (targetAirAlpha - rig.SmoothedAirAlpha) * smoothFactor

		local t = now + rig.PhaseSeed
		local hoverOmega = hoverFreqHz * math.pi * 2
		local dynamicFlapHz = baseFlapFreqHz * (1 + rig.SmoothedLeanAlpha * 0.36 + rig.SmoothedAirAlpha * 0.22)
		local flapPhase = t * dynamicFlapHz * math.pi * 2

		-- 1. Smooth Floating Hover Offset at `BackAttach`
		local bobY = math.sin(t * hoverOmega) * hoverAmp + (rig.SmoothedAirAlpha * 0.12)
		local swayX = math.cos(t * hoverOmega * 0.5) * (hoverAmp * 0.24)
		local trailZ = (rig.SmoothedLeanAlpha * 0.13) + math.sin(flapPhase) * 0.035
		local breathePitch = math.sin(t * hoverOmega + 0.6) * math.rad(2.4) - (rig.SmoothedLeanAlpha * maxMoveLeanRad)
		local gentleRoll = math.cos(t * hoverOmega * 0.5) * math.rad(1.6)

		local hoverDeltaCF = CFrame.new(swayX, bobY, trailZ) * CFrame.Angles(breathePitch, 0, gentleRoll)
		rig.RootMotor.C0 = rig.BaseBackCFrame * hoverDeltaCF

		-- 2. Gentle Symmetrical Aura Wingbeat ("Kepakan Aura Halus") with Travelling Feather Wave
		local ampBoost = 1 + rig.SmoothedLeanAlpha * 0.22 + rig.SmoothedAirAlpha * 0.18
		for _, wing in rig.WingJoints do
			if wing.Motor.Parent ~= nil then
				local localPhase = flapPhase - wing.PhaseLagRad
				local wave = math.sin(localPhase)
				local secondary = math.cos(localPhase * 0.5)

				if wing.IsStreamer then
					-- Trailing wind ribbons flutter softly in the wake
					local ribbonPitch = wave * math.rad(7.5) * ampBoost
					local ribbonRoll = wing.Side * (secondary * math.rad(5.0))
					local flapRot = CFrame.Angles(ribbonPitch, 0, ribbonRoll)
					wing.Motor.C0 = wing.HingePivot * flapRot * wing.RelToHinge
				else
					-- `-Side * yaw` sweeps both Left & Right wings symmetrically backward (+Z);
					-- `Side * roll` lifts both Left & Right wingtips symmetrically upward (+Y).
					local sweepBack = wave * baseFlapYawRad * wing.AmplitudeScale * ampBoost
					local liftRoll = (
						math.sin(localPhase + 0.45) * baseFlapRollRad * wing.AmplitudeScale
						+ rig.SmoothedAirAlpha * math.rad(4.5)
					)
					local featherPitch = wave * math.rad(2.2) * wing.AmplitudeScale
					local flapRot = CFrame.Angles(featherPitch, -wing.Side * sweepBack, wing.Side * liftRoll)
					wing.Motor.C0 = wing.HingePivot * flapRot * wing.RelToHinge
				end
			end
		end

		-- 3. Counter-Rotating Solar & Wind Aura Halos (Cylinder local X axis is disc normal)
		rig.HaloAngleRad = (rig.HaloAngleRad + dt * haloSpinRadPerSec) % (math.pi * 2)
		for _, halo in rig.HaloJoints do
			if halo.Motor.Parent ~= nil then
				halo.Motor.C0 = halo.BaseOffset * CFrame.Angles(rig.HaloAngleRad * halo.SpeedMultiplier, 0, 0)
			end
		end

		-- 4. Subtle Crest Sun-Gem Pulse & Synchronized Aura Light Breathing
		local pulse01 = 0.5 + 0.5 * math.sin(flapPhase)
		if rig.SunGemMotor ~= nil and rig.SunGemBaseOffset ~= nil and rig.SunGemMotor.Parent ~= nil then
			rig.SunGemMotor.C0 = rig.SunGemBaseOffset * CFrame.new(0, (pulse01 - 0.5) * 0.05, 0)
		end
		if rig.AuraLight ~= nil and rig.AuraLight.Parent ~= nil then
			rig.AuraLight.Brightness = rig.BaseLightBrightness * (0.88 + pulse01 * 0.26)
		end
		if rig.WindMotes ~= nil and rig.WindMotes.Parent ~= nil then
			rig.WindMotes.Rate = rig.BaseMotesRate * (1 + rig.SmoothedLeanAlpha * 0.45)
		end
	end
end

function ShardAnimController:Init(_controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true
end

function ShardAnimController:Start()
	if isStarted then
		return
	end
	isStarted = true

	for _, player in Players:GetPlayers() do
		hookPlayer(player)
	end
	Players.PlayerAdded:Connect(hookPlayer)
	Players.PlayerRemoving:Connect(function(player: Player)
		if player.Character ~= nil then
			unwatchCharacter(player.Character)
		end
	end)

	-- Also support any standalone preview character/dummy in Workspace that carries `BackAttach` + `ShardModel`
	for _, child in Workspace:GetChildren() do
		if child:IsA("Model") and child:FindFirstChild("ShardModel") ~= nil then
			watchCharacter(child)
		end
	end
	Workspace.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Model") and child:FindFirstChild("ShardModel") ~= nil then
			watchCharacter(child)
		end
	end)

	RunService.PreSimulation:Connect(stepActiveShardRigs)
end

return ShardAnimController
