--!strict
-- Client input, M1 BasicAttack, Dodge/Roll, Soft Aim-Assist / Auto-Snap, & MOBA analog aiming dispatcher.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local AimPreviewController = require(script.Parent:WaitForChild("AimPreviewController"))
local ProfileController = require(script.Parent:WaitForChild("ProfileController"))

type InventoryUITarget = {
	Toggle: (self: any) -> (),
	Close: (self: any) -> (),
	IsOpen: (self: any) -> boolean,
}

export type CastAttemptReason =
	"Sent"
	| "Empty"
	| "Corrupted"
	| "Cooldown"
	| "RateLimited"
	| "Blocked"
	| "Cancelled"

export type DodgeAttemptReason = "Sent" | "Cooldown" | "Blocked"

type CastAttemptListener = (slotIndex: number, accepted: boolean, reason: CastAttemptReason) -> ()
type AimStateListener = (slotIndex: number?, isCancelling: boolean) -> ()
type BasicAttackListener = (accepted: boolean, comboStep: number) -> ()
type DodgeAttemptListener = (accepted: boolean, reason: DodgeAttemptReason) -> ()

type ActiveAimState = {
	Mode: "PC" | "Analog",
	SlotIndex: number,
	KeyCode: Enum.KeyCode?,
	ItemId: string,
	Element: ItemTypes.Element,
	Profile: AimPreviewController.AimProfile,
	StartedAt: number,
	PreviewShown: boolean,
	LastTargetPosition: Vector3?,
	LockedTargetModel: Model?,
	IsCancelling: boolean,
}

type ActiveDodgeBurst = {
	Direction: Vector3,
	EndsAt: number,
}

local QUICK_CAST_THRESHOLD_SECONDS = 0.18
local PC_PREVIEW_SHOW_DELAY_SECONDS = 0.06
local SOFT_SNAP_WORLD_RADIUS = 10.5
local SOFT_SNAP_SCREEN_RADIUS_PX = 105
local PASSIVE_LOCK_RANGE = 52
local M1_ASSIST_RANGE = 13.0
local M1_CLIENT_RATE_LIMIT = 0.16
local DODGE_CLIENT_RATE_LIMIT = 0.20
local DODGE_BURST_DURATION = 0.18
local DODGE_BURST_SPEED = 60

local SLOT_KEYCODES: { [Enum.KeyCode]: number } = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.KeypadOne] = 1,
	[Enum.KeyCode.KeypadTwo] = 2,
	[Enum.KeyCode.KeypadThree] = 3,
	[Enum.KeyCode.KeypadFour] = 4,
}

local InputController = {}

local localPlayer = Players.LocalPlayer
local inventoryUI: InventoryUITarget? = nil
local useSkillRemote: RemoteEvent? = nil
local basicAttackRemote: RemoteEvent? = nil
local dodgeRemote: RemoteEvent? = nil
local lastClientSkillSentAt = 0
local lastClientM1SentAt = 0
local lastClientDodgeSentAt = 0
local isHoldingPCAttack = false
local isHoldingTouchAttack = false
local isStarted = false
local castAttemptListeners: { CastAttemptListener } = {}
local aimStateListeners: { AimStateListener } = {}
local basicAttackListeners: { BasicAttackListener } = {}
local dodgeAttemptListeners: { DodgeAttemptListener } = {}
local activeAim: ActiveAimState? = nil
local activeDodgeBurst: ActiveDodgeBurst? = nil

local function isFiniteNumber(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function isFiniteVector3(vec: Vector3): boolean
	return isFiniteNumber(vec.X) and isFiniteNumber(vec.Y) and isFiniteNumber(vec.Z)
end

local function notifyCastAttempt(slotIndex: number, accepted: boolean, reason: CastAttemptReason)
	for _, listener in castAttemptListeners do
		task.spawn(listener, slotIndex, accepted, reason)
	end
end

local function notifyAimStateChanged(slotIndex: number?, isCancelling: boolean)
	for _, listener in aimStateListeners do
		task.spawn(listener, slotIndex, isCancelling)
	end
end

local function notifyBasicAttackAttempt(accepted: boolean, comboStep: number)
	for _, listener in basicAttackListeners do
		task.spawn(listener, accepted, comboStep)
	end
end

local function notifyDodgeAttempt(accepted: boolean, reason: DodgeAttemptReason)
	for _, listener in dodgeAttemptListeners do
		task.spawn(listener, accepted, reason)
	end
end

local function shouldUseCenterScreenAim(preferCenterRay: boolean): boolean
	if preferCenterRay then
		return true
	end
	if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
		return true
	end
	if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
		return true
	end
	local lastType = UserInputService:GetLastInputType()
	if
		lastType == Enum.UserInputType.Touch
		or lastType == Enum.UserInputType.Gamepad1
	then
		return true
	end
	return false
end

local function buildAimRaycastParams(character: Model): RaycastParams
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local exclusions: { Instance } = { character }
	local effectsFolder = Workspace:FindFirstChild("AetherCombatEffects")
	if effectsFolder ~= nil then
		table.insert(exclusions, effectsFolder)
	end
	local previewFolder = Workspace:FindFirstChild("AetherAimPreview")
	if previewFolder ~= nil then
		table.insert(exclusions, previewFolder)
	end
	rayParams.FilterDescendantsInstances = exclusions
	rayParams.IgnoreWater = true
	return rayParams
end

local function buildTargetOverlapParams(character: Model): OverlapParams
	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	local exclusions: { Instance } = { character }
	local effectsFolder = Workspace:FindFirstChild("AetherCombatEffects")
	if effectsFolder ~= nil then
		table.insert(exclusions, effectsFolder)
	end
	local previewFolder = Workspace:FindFirstChild("AetherAimPreview")
	if previewFolder ~= nil then
		table.insert(exclusions, previewFolder)
	end
	overlapParams.FilterDescendantsInstances = exclusions
	return overlapParams
end

local function getCharacterFlatForward(rootPart: BasePart): Vector3
	local look = rootPart.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if flatLook.Magnitude > 0.01 then
		return flatLook.Unit
	end
	return Vector3.new(0, 0, -1)
end

local function getCameraHorizontalBasis(rootPart: BasePart): (Vector3, Vector3)
	local camera = Workspace.CurrentCamera
	if camera ~= nil then
		local right = camera.CFrame.RightVector
		local flatR = Vector3.new(right.X, 0, right.Z)
		local camRightFlat = if flatR.Magnitude > 0.001 then flatR.Unit else Vector3.new(1, 0, 0)

		local look = camera.CFrame.LookVector
		local flatL = Vector3.new(look.X, 0, look.Z)
		local camLookFlat: Vector3
		if flatL.Magnitude > 0.01 then
			camLookFlat = flatL.Unit
		else
			-- Top-down camera pitch fallback: camera UpVector projected onto XZ points toward top of screen.
			local up = camera.CFrame.UpVector
			local flatU = Vector3.new(up.X, 0, up.Z)
			camLookFlat = if flatU.Magnitude > 0.001
				then flatU.Unit
				else Vector3.new(-camRightFlat.Z, 0, camRightFlat.X)
		end
		return camRightFlat, camLookFlat
	end

	local camLookFlat = getCharacterFlatForward(rootPart)
	local camRightFlat = Vector3.new(-camLookFlat.Z, 0, camLookFlat.X)
	return camRightFlat, camLookFlat
end

local function isPlayerInSafeZoneState(player: Player): boolean
	return player:GetAttribute("IsSafeZone") == true
		or player:GetAttribute("InSafeZone") == true
		or player:GetAttribute("SafeZone") == true
		or player:GetAttribute("CurrentZone") == "The Citadel"
end

local function isPvPAllowedAgainstPlayer(targetPlayer: Player): boolean
	if targetPlayer == localPlayer then
		return false
	end
	if isPlayerInSafeZoneState(localPlayer) or isPlayerInSafeZoneState(targetPlayer) then
		return false
	end
	if Workspace:GetAttribute("PvPEnabled") == true then
		return true
	end
	local localPvP = localPlayer:GetAttribute("PvPEnabled") == true
		or localPlayer:GetAttribute("CurrentZone") == "Contested Zone"
		or localPlayer:GetAttribute("CurrentZone") == "The Deadzone"
	local targetPvP = targetPlayer:GetAttribute("PvPEnabled") == true
		or targetPlayer:GetAttribute("CurrentZone") == "Contested Zone"
		or targetPlayer:GetAttribute("CurrentZone") == "The Deadzone"
	return localPvP and targetPvP
end

local function resolveAttackableTargetModel(character: Model, model: Model): BasePart?
	if model == character then
		return nil
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local targetRoot = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if
		humanoid == nil
		or humanoid.Health <= 0
		or humanoid.MaxHealth <= 0
		or targetRoot == nil
		or not targetRoot:IsA("BasePart")
		or model:FindFirstChildOfClass("ForceField") ~= nil
	then
		return nil
	end

	if model:GetAttribute("IsTrainingDummy") == true then
		return targetRoot
	end

	local targetPlayer = Players:GetPlayerFromCharacter(model)
	if targetPlayer ~= nil and not isPvPAllowedAgainstPlayer(targetPlayer) then
		return nil
	end

	return targetRoot
end

local function findBestAutoTarget(
	character: Model,
	rootPart: BasePart,
	maxRange: number,
	minForwardDot: number?
): (Vector3?, Model?)
	local origin = rootPart.Position
	local forward = getCharacterFlatForward(rootPart)
	local overlapParams = buildTargetOverlapParams(character)
	local nearbyParts = Workspace:GetPartBoundsInRadius(origin, maxRange + 3, overlapParams)

	local seenModels: { [Model]: boolean } = {}
	local bestPos: Vector3? = nil
	local bestModel: Model? = nil
	local bestScore = math.huge
	local requiredDot = if type(minForwardDot) == "number" then minForwardDot else -1.0

	for _, part in nearbyParts do
		local model = part:FindFirstAncestorOfClass("Model")
		if model ~= nil and not seenModels[model] then
			seenModels[model] = true
			local targetRoot = resolveAttackableTargetModel(character, model)
			if targetRoot ~= nil then
				local flatDelta = Vector3.new(
					targetRoot.Position.X - origin.X,
					0,
					targetRoot.Position.Z - origin.Z
				)
				local dist = flatDelta.Magnitude
				if dist <= maxRange then
					local align = if dist > 0.05 then flatDelta.Unit:Dot(forward) else 1.0
					if dist <= 3.0 or align >= requiredDot then
						local isNpc = Players:GetPlayerFromCharacter(model) == nil
						local mobBonus = if isNpc then -2.5 else 0
						local score = dist - (align * 5.2) + mobBonus
						if score < bestScore then
							bestScore = score
							bestPos = targetRoot.Position
							bestModel = model
						end
					end
				end
			end
		end
	end

	return bestPos, bestModel
end

local function findSoftSnapTargetNearAim(
	character: Model,
	rootPart: BasePart,
	screenPoint: Vector2?,
	worldAimPoint: Vector3?,
	maxRange: number
): (Vector3?, Model?)
	local origin = rootPart.Position
	local camera = Workspace.CurrentCamera
	local overlapParams = buildTargetOverlapParams(character)
	local nearbyParts = Workspace:GetPartBoundsInRadius(origin, maxRange + 4, overlapParams)

	local seenModels: { [Model]: boolean } = {}
	local bestPos: Vector3? = nil
	local bestModel: Model? = nil
	local bestScore = math.huge

	for _, part in nearbyParts do
		local model = part:FindFirstAncestorOfClass("Model")
		if model ~= nil and not seenModels[model] then
			seenModels[model] = true
			local targetRoot = resolveAttackableTargetModel(character, model)
			if targetRoot ~= nil then
				local targetPos = targetRoot.Position
				local casterPlanar = Vector3.new(targetPos.X - origin.X, 0, targetPos.Z - origin.Z)
				local casterDist = casterPlanar.Magnitude
				if casterDist <= maxRange then
					local worldCursorDist = math.huge
					if worldAimPoint ~= nil then
						worldCursorDist = Vector3.new(
							targetPos.X - worldAimPoint.X,
							0,
							targetPos.Z - worldAimPoint.Z
						).Magnitude
					end

					local screenDistPx = math.huge
					if camera ~= nil and screenPoint ~= nil then
						local vpPoint, onScreen = camera:WorldToViewportPoint(targetPos)
						if onScreen and vpPoint.Z > 0 then
							screenDistPx = (Vector2.new(vpPoint.X, vpPoint.Y) - screenPoint).Magnitude
						end
					end

					if worldCursorDist <= SOFT_SNAP_WORLD_RADIUS or screenDistPx <= SOFT_SNAP_SCREEN_RADIUS_PX then
						local effectiveWorldScore = math.min(worldCursorDist, SOFT_SNAP_WORLD_RADIUS * 1.4)
						local effectiveScreenScore = math.min(screenDistPx, SOFT_SNAP_SCREEN_RADIUS_PX * 1.4) * 0.07
						local isNpc = Players:GetPlayerFromCharacter(model) == nil
						local score = effectiveWorldScore + effectiveScreenScore + (casterDist * 0.06) + (if isNpc then -1.2 else 0)
						if score < bestScore then
							bestScore = score
							bestPos = targetPos
							bestModel = model
						end
					end
				end
			end
		end
	end

	return bestPos, bestModel
end

local function findSoftSnapTargetAlongDirection(
	character: Model,
	rootPart: BasePart,
	flatDirection: Vector3,
	maxRange: number,
	minConeDot: number
): (Vector3?, Model?)
	local origin = rootPart.Position
	local overlapParams = buildTargetOverlapParams(character)
	local nearbyParts = Workspace:GetPartBoundsInRadius(origin, maxRange + 3, overlapParams)

	local seenModels: { [Model]: boolean } = {}
	local bestPos: Vector3? = nil
	local bestModel: Model? = nil
	local bestScore = math.huge

	for _, part in nearbyParts do
		local model = part:FindFirstAncestorOfClass("Model")
		if model ~= nil and not seenModels[model] then
			seenModels[model] = true
			local targetRoot = resolveAttackableTargetModel(character, model)
			if targetRoot ~= nil then
				local flatDelta = Vector3.new(
					targetRoot.Position.X - origin.X,
					0,
					targetRoot.Position.Z - origin.Z
				)
				local dist = flatDelta.Magnitude
				if dist > 0.25 and dist <= maxRange then
					local dot = flatDelta.Unit:Dot(flatDirection)
					if dot >= minConeDot then
						local perpOffset = dist * math.sqrt(math.max(0, 1 - (dot * dot)))
						local score = (perpOffset * 2.5) + (dist * 0.18)
						if score < bestScore then
							bestScore = score
							bestPos = targetRoot.Position
							bestModel = model
						end
					end
				end
			end
		end
	end

	return bestPos, bestModel
end

local function faceCharacterTowardFlatDir(character: Model, rootPart: BasePart, flatDir: Vector3)
	if rootPart.Anchored or flatDir.Magnitude <= 0.05 then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 or humanoid.Sit or humanoid.PlatformStand then
		return
	end
	if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
		return
	end
	local unitFlat = Vector3.new(flatDir.X, 0, flatDir.Z)
	if unitFlat.Magnitude <= 0.05 then
		return
	end
	unitFlat = unitFlat.Unit
	local pos = rootPart.Position
	rootPart.CFrame = CFrame.lookAt(pos, pos + unitFlat, Vector3.yAxis)
end

local function getAliveCharacterRoot(): (Model?, BasePart?)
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

local function validateSlotPrecheck(slotIndex: number): (boolean, CastAttemptReason?, ItemTypes.ItemInstance?)
	if typeof(slotIndex) ~= "number" or not isFiniteNumber(slotIndex) or math.floor(slotIndex) ~= slotIndex then
		return false, "Blocked", nil
	end
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return false, "Blocked", nil
	end

	local ui = inventoryUI
	if ui ~= nil and ui:IsOpen() then
		return false, "Blocked", nil
	end

	local _, rootPart = getAliveCharacterRoot()
	if rootPart == nil then
		return false, "Blocked", nil
	end

	-- Client-side UX pre-check only for responsive HUD feedback; server remains 100% authoritative.
	local resolvedItem: ItemTypes.ItemInstance? = nil
	local snapshot = ProfileController:GetSnapshot()
	if snapshot ~= nil then
		local ctUuid = snapshot.Loadout.CT[tostring(slotIndex)]
		if type(ctUuid) ~= "string" or ctUuid == "" then
			return false, "Empty", nil
		end
		local ctItem = snapshot.Items[ctUuid]
		if ctItem == nil or ctItem.Pillar ~= "CT" then
			return false, "Empty", nil
		end
		if ctItem.Integrity <= 0 then
			return false, "Corrupted", nil
		end
		resolvedItem = ctItem
	end

	local remainingCd = InputController:GetSlotRemainingCooldown(slotIndex)
	if remainingCd > Config.Combat.CooldownToleranceSeconds then
		return false, "Cooldown", nil
	end

	local now = os.clock()
	if (now - lastClientSkillSentAt) < Config.RateLimits.UseSkillSeconds then
		return false, "RateLimited", nil
	end

	return true, nil, resolvedItem
end

function InputController:IsTouchAimMode(): boolean
	return UserInputService.TouchEnabled and not UserInputService.MouseEnabled
end

function InputController:IsAiming(): boolean
	return activeAim ~= nil
end

function InputController:GetAimingSlot(): number?
	return if activeAim ~= nil then activeAim.SlotIndex else nil
end

function InputController:ComputeAimTargetPosition(preferCenterRay: boolean?, maxSkillRange: number?): (Vector3?, Model?, boolean)
	local character, rootPart = getAliveCharacterRoot()
	if character == nil or rootPart == nil then
		return nil, nil, false
	end

	local maxDistance = Config.Combat.MaxAimDistance
	local snapSearchRange = math.clamp(maxSkillRange or maxDistance, 6, maxDistance)
	local origin = rootPart.Position
	local camera = Workspace.CurrentCamera
	if camera == nil then
		local autoPos, autoModel = findBestAutoTarget(character, rootPart, snapSearchRange, 0.0)
		if autoPos ~= nil then
			return autoPos, autoModel, true
		end
		return origin + (rootPart.CFrame.LookVector * math.min(35, maxDistance)), nil, false
	end

	local viewportSize = camera.ViewportSize
	local useCenter = shouldUseCenterScreenAim(preferCenterRay == true)
	local screenPoint: Vector2
	if useCenter then
		screenPoint = Vector2.new(
			viewportSize.X * 0.5,
			viewportSize.Y * Config.UI.MobileCenterAimVerticalBias
		)
	else
		screenPoint = UserInputService:GetMouseLocation()
	end

	local unitRay = camera:ViewportPointToRay(screenPoint.X, screenPoint.Y)
	local rayDirection = unitRay.Direction
	if not isFiniteVector3(rayDirection) or rayDirection.Magnitude <= 0.001 then
		return origin + (rootPart.CFrame.LookVector * math.min(35, maxDistance)), nil, false
	end
	local normalizedDir = rayDirection.Unit

	local rayParams = buildAimRaycastParams(character)
	local hitResult = Workspace:Raycast(unitRay.Origin, normalizedDir * (maxDistance + 45), rayParams)
	local hadSurfaceHit = hitResult ~= nil
	local targetWorldPos: Vector3
	if hitResult ~= nil then
		targetWorldPos = hitResult.Position
	else
		-- Project onto caster horizontal ground plane if cursor points at open sky so aiming never shoots wildly upward.
		if math.abs(normalizedDir.Y) > 0.04 and normalizedDir.Y < 0 then
			local tPlane = (origin.Y - unitRay.Origin.Y) / normalizedDir.Y
			if tPlane > 0 and tPlane <= (maxDistance * 1.5) then
				targetWorldPos = unitRay.Origin + (normalizedDir * tPlane)
			else
				targetWorldPos = unitRay.Origin + (normalizedDir * maxDistance)
			end
		else
			local flatRay = Vector3.new(normalizedDir.X, 0, normalizedDir.Z)
			local flatForward = if flatRay.Magnitude > 0.01 then flatRay.Unit else getCharacterFlatForward(rootPart)
			targetWorldPos = origin + (flatForward * math.min(snapSearchRange, maxDistance))
		end
	end

	if not isFiniteVector3(targetWorldPos) then
		return origin + (rootPart.CFrame.LookVector * math.min(35, maxDistance)), nil, false
	end

	-- Clamp within authoritative server MaxAimDistance measured from character root.
	local deltaFromCharacter = targetWorldPos - origin
	if deltaFromCharacter.Magnitude > maxDistance then
		targetWorldPos = origin + (deltaFromCharacter.Unit * maxDistance)
	end

	-- Soft Aim-Assist: snap onto enemy near cursor / center reticle within valid skill range.
	local snappedPos, snappedModel = findSoftSnapTargetNearAim(
		character,
		rootPart,
		screenPoint,
		targetWorldPos,
		snapSearchRange
	)
	if snappedPos ~= nil then
		return snappedPos, snappedModel, true
	end

	return targetWorldPos, nil, hadSurfaceHit
end

function InputController:ComputeQuickCastTargetPosition(profile: AimPreviewController.AimProfile): (Vector3?, Model?)
	local character, rootPart = getAliveCharacterRoot()
	if character == nil or rootPart == nil then
		return nil, nil
	end

	local origin = rootPart.Position
	local effectiveMaxRange = math.min(math.max(4, profile.Range), Config.Combat.MaxAimDistance)
	local autoTargetPos, autoTargetModel = findBestAutoTarget(character, rootPart, effectiveMaxRange, -0.35)

	local flatDir: Vector3
	local targetDist: number
	if autoTargetPos ~= nil then
		local flatDelta = Vector3.new(autoTargetPos.X - origin.X, 0, autoTargetPos.Z - origin.Z)
		flatDir = if flatDelta.Magnitude > 0.05 then flatDelta.Unit else getCharacterFlatForward(rootPart)
		if profile.Kind == "Wall" then
			targetDist = math.clamp(flatDelta.Magnitude, 3.5, effectiveMaxRange)
		else
			local groundY = AimPreviewController:SampleGroundY(autoTargetPos, autoTargetPos.Y)
			return Vector3.new(autoTargetPos.X, math.max(groundY, autoTargetPos.Y), autoTargetPos.Z), autoTargetModel
		end
	else
		flatDir = getCharacterFlatForward(rootPart)
		if profile.Kind == "Wall" then
			targetDist = math.clamp(effectiveMaxRange * 0.45, 6, effectiveMaxRange)
		else
			targetDist = effectiveMaxRange
		end
	end

	local rawPos = origin + (flatDir * targetDist)
	local groundY = AimPreviewController:SampleGroundY(rawPos, origin.Y - 2.8)
	return Vector3.new(rawPos.X, groundY, rawPos.Z), autoTargetModel
end

function InputController:ComputeAnalogDragTargetPosition(
	dragOffset: Vector2,
	maxDragRadius: number,
	deadzonePixels: number,
	profile: AimPreviewController.AimProfile,
	hasDragged: boolean,
	fallbackWorldDir: Vector3?
): (Vector3?, Vector3?, number)
	local character, rootPart = getAliveCharacterRoot()
	if character == nil or rootPart == nil then
		return nil, fallbackWorldDir, 0
	end

	local dragMagnitude = dragOffset.Magnitude
	if not hasDragged and dragMagnitude < deadzonePixels then
		-- Tap / pre-drag neutral state aims toward nearest valid target or character forward.
		local quickPos, quickModel = self:ComputeQuickCastTargetPosition(profile)
		if activeAim ~= nil then
			activeAim.LockedTargetModel = quickModel
		end
		return quickPos, fallbackWorldDir, 0
	end

	local origin = rootPart.Position
	local camRightFlat, camLookFlat = getCameraHorizontalBasis(rootPart)

	-- Map 2D analog pull (+X right, -Y up/forward) onto camera-relative horizontal world XZ plane.
	local rawWorldDir = (camRightFlat * dragOffset.X) + (camLookFlat * (-dragOffset.Y))
	local unitDir: Vector3
	if dragMagnitude > 1.5 and isFiniteVector3(rawWorldDir) and rawWorldDir.Magnitude > 0.001 then
		unitDir = rawWorldDir.Unit
	elseif fallbackWorldDir ~= nil and isFiniteVector3(fallbackWorldDir) and fallbackWorldDir.Magnitude > 0.001 then
		unitDir = fallbackWorldDir.Unit
	else
		unitDir = getCharacterFlatForward(rootPart)
	end

	local effectiveMaxRange = math.min(math.max(4, profile.Range), Config.Combat.MaxAimDistance)
	local denom = math.max(1, maxDragRadius - deadzonePixels)
	local dragRatio = math.clamp((dragMagnitude - deadzonePixels) / denom, 0, 1)

	local snappedModel: Model? = nil
	local targetDist: number
	if profile.Kind == "Wall" then
		targetDist = math.max(2.0, effectiveMaxRange * dragRatio)
		local desiredPos = origin + (unitDir * targetDist)
		local snapPos, snapCandidate = findSoftSnapTargetNearAim(character, rootPart, nil, desiredPos, effectiveMaxRange)
		if snapPos ~= nil and Vector3.new(snapPos.X - desiredPos.X, 0, snapPos.Z - desiredPos.Z).Magnitude <= 6.8 then
			snappedModel = snapCandidate
			local groundY = AimPreviewController:SampleGroundY(snapPos, origin.Y - 2.8)
			if activeAim ~= nil then
				activeAim.LockedTargetModel = snappedModel
			end
			return Vector3.new(snapPos.X, groundY, snapPos.Z), unitDir, dragRatio
		end
	else
		targetDist = effectiveMaxRange
		local coneSnapPos, coneSnapModel = findSoftSnapTargetAlongDirection(
			character,
			rootPart,
			unitDir,
			effectiveMaxRange,
			0.955
		)
		if coneSnapPos ~= nil then
			snappedModel = coneSnapModel
			local snapDelta = Vector3.new(coneSnapPos.X - origin.X, 0, coneSnapPos.Z - origin.Z)
			if snapDelta.Magnitude > 0.1 then
				unitDir = snapDelta.Unit
			end
			if activeAim ~= nil then
				activeAim.LockedTargetModel = snappedModel
			end
			return coneSnapPos, unitDir, dragRatio
		end
	end

	if activeAim ~= nil then
		activeAim.LockedTargetModel = nil
	end

	local rawPos = origin + (unitDir * targetDist)
	local groundY = AimPreviewController:SampleGroundY(rawPos, origin.Y - 2.8)
	return Vector3.new(rawPos.X, groundY, rawPos.Z), unitDir, dragRatio
end

function InputController:ComputeTouchDragTargetPosition(
	dragOffset: Vector2,
	maxDragRadius: number,
	skillRange: number,
	deadzonePixels: number
): Vector3?
	local current = activeAim
	local profile: AimPreviewController.AimProfile = if current ~= nil
		then current.Profile
		else {
			SkillId = "",
			Kind = "Line",
			Element = "PYRO",
			Range = skillRange,
			Radius = 3,
			WallWidth = 0,
			WallHeight = 0,
			WallDepth = 0,
		}
	local targetPos = self:ComputeAnalogDragTargetPosition(
		dragOffset,
		maxDragRadius,
		deadzonePixels,
		profile,
		dragOffset.Magnitude >= deadzonePixels,
		nil
	)
	return targetPos
end

function InputController:GetSlotRemainingCooldown(slotIndex: number): number
	local attr = localPlayer:GetAttribute(`CTCooldownEnd_{slotIndex}`)
	if type(attr) ~= "number" or not isFiniteNumber(attr) then
		return 0
	end
	return math.max(0, attr - Workspace:GetServerTimeNow())
end

function InputController:GetBasicAttackRemainingCooldown(): number
	local attr = localPlayer:GetAttribute("M1CooldownEnd")
	if type(attr) ~= "number" or not isFiniteNumber(attr) then
		return 0
	end
	return math.max(0, attr - Workspace:GetServerTimeNow())
end

function InputController:GetBasicAttackComboStep(): number
	local attr = localPlayer:GetAttribute("M1ComboStep")
	if type(attr) == "number" and isFiniteNumber(attr) then
		return math.clamp(math.floor(attr), 1, 3)
	end
	return 1
end

function InputController:GetDodgeRemainingCooldown(): number
	local attr = localPlayer:GetAttribute("DodgeCooldownEnd")
	if type(attr) ~= "number" or not isFiniteNumber(attr) then
		return 0
	end
	return math.max(0, attr - Workspace:GetServerTimeNow())
end

function InputController:OnBasicAttackAttempt(listener: BasicAttackListener): () -> ()
	table.insert(basicAttackListeners, listener)
	return function()
		local index = table.find(basicAttackListeners, listener)
		if index ~= nil then
			table.remove(basicAttackListeners, index)
		end
	end
end

function InputController:OnDodgeAttempt(listener: DodgeAttemptListener): () -> ()
	table.insert(dodgeAttemptListeners, listener)
	return function()
		local index = table.find(dodgeAttemptListeners, listener)
		if index ~= nil then
			table.remove(dodgeAttemptListeners, index)
		end
	end
end

function InputController:SetTouchAttackHeld(isHeld: boolean)
	isHoldingTouchAttack = isHeld
	if isHeld then
		self:RequestBasicAttack(true)
	end
end

function InputController:RequestBasicAttack(fromTouchButton: boolean?): boolean
	local ui = inventoryUI
	if ui ~= nil and ui:IsOpen() then
		return false
	end
	if activeAim ~= nil then
		return false
	end

	local character, rootPart = getAliveCharacterRoot()
	if character == nil or rootPart == nil then
		return false
	end

	local now = os.clock()
	if (now - lastClientM1SentAt) < M1_CLIENT_RATE_LIMIT then
		return false
	end
	if self:GetBasicAttackRemainingCooldown() > Config.Combat.CooldownToleranceSeconds then
		return false
	end

	local remote = basicAttackRemote
	if remote == nil then
		return false
	end

	local origin = rootPart.Position
	local attackDir: Vector3? = nil
	local lockedModel: Model? = nil

	if fromTouchButton == true or shouldUseCenterScreenAim(false) then
		local snapPos, snapModel = findBestAutoTarget(character, rootPart, M1_ASSIST_RANGE, -0.35)
		if snapPos ~= nil then
			local delta = Vector3.new(snapPos.X - origin.X, 0, snapPos.Z - origin.Z)
			if delta.Magnitude > 0.05 then
				attackDir = delta.Unit
				lockedModel = snapModel
			end
		end
		if attackDir == nil then
			attackDir = getCharacterFlatForward(rootPart)
		end
	else
		-- PC Left-Click: prioritize enemy near cursor within melee assist radius, then nearby enemy in front, then cursor direction.
		local aimPos, cursorModel = self:ComputeAimTargetPosition(false, M1_ASSIST_RANGE)
		if cursorModel ~= nil and aimPos ~= nil then
			local delta = Vector3.new(aimPos.X - origin.X, 0, aimPos.Z - origin.Z)
			if delta.Magnitude > 0.05 then
				attackDir = delta.Unit
				lockedModel = cursorModel
			end
		end
		if attackDir == nil then
			local frontPos, frontModel = findBestAutoTarget(character, rootPart, 10.5, 0.12)
			if frontPos ~= nil then
				local delta = Vector3.new(frontPos.X - origin.X, 0, frontPos.Z - origin.Z)
				if delta.Magnitude > 0.05 then
					attackDir = delta.Unit
					lockedModel = frontModel
				end
			end
		end
		if attackDir == nil and aimPos ~= nil then
			local delta = Vector3.new(aimPos.X - origin.X, 0, aimPos.Z - origin.Z)
			if delta.Magnitude > 0.25 then
				attackDir = delta.Unit
			end
		end
		if attackDir == nil then
			attackDir = getCharacterFlatForward(rootPart)
		end
	end

	local finalDir = attackDir :: Vector3
	faceCharacterTowardFlatDir(character, rootPart, finalDir)
	if lockedModel ~= nil then
		AimPreviewController:PulseLockedTarget(lockedModel)
	end

	lastClientM1SentAt = now
	remote:FireServer(finalDir)

	local predictedStep = (self:GetBasicAttackComboStep() % 3) + 1
	notifyBasicAttackAttempt(true, predictedStep)
	return true
end

function InputController:RequestDodge(): boolean
	local ui = inventoryUI
	if ui ~= nil and ui:IsOpen() then
		notifyDodgeAttempt(false, "Blocked")
		return false
	end

	local character, rootPart = getAliveCharacterRoot()
	if character == nil or rootPart == nil or rootPart.Anchored then
		notifyDodgeAttempt(false, "Blocked")
		return false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Sit or humanoid.PlatformStand then
		notifyDodgeAttempt(false, "Blocked")
		return false
	end

	local now = os.clock()
	if (now - lastClientDodgeSentAt) < DODGE_CLIENT_RATE_LIMIT then
		return false
	end
	if self:GetDodgeRemainingCooldown() > Config.Combat.CooldownToleranceSeconds then
		notifyDodgeAttempt(false, "Cooldown")
		return false
	end

	if activeAim ~= nil then
		self:CancelAim()
	end

	local remote = dodgeRemote
	if remote == nil then
		return false
	end

	local rawMove = humanoid.MoveDirection
	local flatMove = Vector3.new(rawMove.X, 0, rawMove.Z)
	local dodgeDir = if flatMove.Magnitude > 0.05 then flatMove.Unit else getCharacterFlatForward(rootPart)

	faceCharacterTowardFlatDir(character, rootPart, dodgeDir)
	activeDodgeBurst = {
		Direction = dodgeDir,
		EndsAt = now + DODGE_BURST_DURATION,
	}

	lastClientDodgeSentAt = now
	remote:FireServer(dodgeDir)
	notifyDodgeAttempt(true, "Sent")
	return true
end

function InputController:OnSkillCastAttempt(listener: CastAttemptListener): () -> ()
	table.insert(castAttemptListeners, listener)
	return function()
		local index = table.find(castAttemptListeners, listener)
		if index ~= nil then
			table.remove(castAttemptListeners, index)
		end
	end
end

function InputController:OnAimStateChanged(listener: AimStateListener): () -> ()
	table.insert(aimStateListeners, listener)
	return function()
		local index = table.find(aimStateListeners, listener)
		if index ~= nil then
			table.remove(aimStateListeners, index)
		end
	end
end

function InputController:CancelAim()
	local current = activeAim
	if current == nil then
		return
	end
	activeAim = nil
	AimPreviewController:Hide()
	notifyAimStateChanged(nil, false)
	notifyCastAttempt(current.SlotIndex, false, "Cancelled")
end

function InputController:BeginPCAim(slotIndex: number, keyCode: Enum.KeyCode): boolean
	local ok, reason, ctItem = validateSlotPrecheck(slotIndex)
	if not ok then
		if reason ~= nil then
			notifyCastAttempt(slotIndex, false, reason)
		end
		return false
	end

	if activeAim ~= nil then
		activeAim = nil
		AimPreviewController:Hide()
		notifyAimStateChanged(nil, false)
	end

	local itemId = if ctItem ~= nil then ctItem.Id else ""
	local element: ItemTypes.Element = if ctItem ~= nil then ctItem.Element else "PYRO"
	local profile = AimPreviewController:GetAimProfile(itemId, element)
	local initialTarget, initialLocked = self:ComputeAimTargetPosition(false, profile.Range)

	activeAim = {
		Mode = "PC",
		SlotIndex = slotIndex,
		KeyCode = keyCode,
		ItemId = itemId,
		Element = element,
		Profile = profile,
		StartedAt = os.clock(),
		PreviewShown = false,
		LastTargetPosition = initialTarget,
		LockedTargetModel = initialLocked,
		IsCancelling = false,
	}

	notifyAimStateChanged(slotIndex, false)
	return true
end

function InputController:BeginAnalogAim(slotIndex: number): (boolean, AimPreviewController.AimProfile?)
	local ok, reason, ctItem = validateSlotPrecheck(slotIndex)
	if not ok then
		if reason ~= nil then
			notifyCastAttempt(slotIndex, false, reason)
		end
		return false, nil
	end

	if activeAim ~= nil then
		activeAim = nil
		AimPreviewController:Hide()
		notifyAimStateChanged(nil, false)
	end

	local itemId = if ctItem ~= nil then ctItem.Id else ""
	local element: ItemTypes.Element = if ctItem ~= nil then ctItem.Element else "PYRO"
	local profile = AimPreviewController:GetAimProfile(itemId, element)
	local initialTarget, initialLocked = self:ComputeQuickCastTargetPosition(profile)

	activeAim = {
		Mode = "Analog",
		SlotIndex = slotIndex,
		KeyCode = nil,
		ItemId = itemId,
		Element = element,
		Profile = profile,
		StartedAt = os.clock(),
		PreviewShown = true,
		LastTargetPosition = initialTarget,
		LockedTargetModel = initialLocked,
		IsCancelling = false,
	}

	AimPreviewController:Show(slotIndex, itemId, element)
	if initialTarget ~= nil then
		AimPreviewController:Update(initialTarget, false)
	end
	notifyAimStateChanged(slotIndex, false)
	return true, profile
end

function InputController:UpdateAnalogAim(targetPosition: Vector3?, isCancelling: boolean)
	local current = activeAim
	if current == nil or current.Mode ~= "Analog" then
		return
	end

	local prevCancelling = current.IsCancelling
	current.IsCancelling = isCancelling

	if targetPosition ~= nil and isFiniteVector3(targetPosition) then
		current.LastTargetPosition = targetPosition
		AimPreviewController:Update(targetPosition, isCancelling)
	elseif current.LastTargetPosition ~= nil then
		AimPreviewController:Update(current.LastTargetPosition, isCancelling)
	end

	if prevCancelling ~= isCancelling then
		notifyAimStateChanged(current.SlotIndex, isCancelling)
	end
end

function InputController:CommitAnalogAim(targetPosition: Vector3?): boolean
	local current = activeAim
	if current == nil or current.Mode ~= "Analog" then
		return false
	end

	local slotIndex = current.SlotIndex
	local profile = current.Profile
	local lockedModel = current.LockedTargetModel
	local finalTarget = if targetPosition ~= nil and isFiniteVector3(targetPosition)
		then targetPosition
		elseif current.LastTargetPosition ~= nil and isFiniteVector3(current.LastTargetPosition)
			then current.LastTargetPosition
		else self:ComputeQuickCastTargetPosition(profile)

	activeAim = nil
	AimPreviewController:Hide()
	if lockedModel ~= nil then
		AimPreviewController:PulseLockedTarget(lockedModel)
	end
	notifyAimStateChanged(nil, false)

	return self:RequestUseSkill(slotIndex, true, finalTarget)
end

function InputController:BeginTouchAim(slotIndex: number): (boolean, AimPreviewController.AimProfile?)
	return self:BeginAnalogAim(slotIndex)
end

function InputController:UpdateTouchAim(targetPosition: Vector3?, isCancelling: boolean)
	self:UpdateAnalogAim(targetPosition, isCancelling)
end

function InputController:CommitTouchAim(targetPosition: Vector3?): boolean
	return self:CommitAnalogAim(targetPosition)
end

function InputController:RequestUseSkill(
	slotIndex: number,
	fromTouchButton: boolean?,
	overrideTargetPosition: Vector3?
): boolean
	local ok, reason = validateSlotPrecheck(slotIndex)
	if not ok then
		if reason ~= nil then
			notifyCastAttempt(slotIndex, false, reason)
		end
		return false
	end

	local _, rootPart = getAliveCharacterRoot()
	if rootPart == nil then
		notifyCastAttempt(slotIndex, false, "Blocked")
		return false
	end

	local targetPos: Vector3?
	if overrideTargetPosition ~= nil and isFiniteVector3(overrideTargetPosition) then
		-- Enforce authoritative MaxAimDistance clamp even on caller-supplied drag positions.
		local origin = rootPart.Position
		local delta = overrideTargetPosition - origin
		local maxDist = Config.Combat.MaxAimDistance
		if delta.Magnitude > maxDist then
			targetPos = origin + (delta.Unit * maxDist)
		else
			targetPos = overrideTargetPosition
		end
	else
		targetPos = self:ComputeAimTargetPosition(fromTouchButton == true)
	end

	if targetPos == nil then
		notifyCastAttempt(slotIndex, false, "Blocked")
		return false
	end

	local character = localPlayer.Character
	if character ~= nil then
		faceCharacterTowardFlatDir(character, rootPart, targetPos - rootPart.Position)
	end

	local remote = useSkillRemote
	if remote == nil then
		return false
	end

	lastClientSkillSentAt = os.clock()
	remote:FireServer(slotIndex, targetPos)
	notifyCastAttempt(slotIndex, true, "Sent")
	return true
end

local function stepActiveAim()
	local ui = inventoryUI
	local invOpen = ui ~= nil and ui:IsOpen()
	local character, rootPart = getAliveCharacterRoot()

	local current = activeAim
	if current ~= nil then
		if invOpen or character == nil or rootPart == nil then
			InputController:CancelAim()
			AimPreviewController:SetLockedTarget(nil, nil)
			return
		end

		if current.Mode == "PC" then
			local targetPos, lockedModel = InputController:ComputeAimTargetPosition(false, current.Profile.Range)
			current.LockedTargetModel = lockedModel
			if targetPos ~= nil then
				current.LastTargetPosition = targetPos
				if not current.PreviewShown and (os.clock() - current.StartedAt) >= PC_PREVIEW_SHOW_DELAY_SECONDS then
					current.PreviewShown = true
					AimPreviewController:Show(current.SlotIndex, current.ItemId, current.Element)
				end
				if current.PreviewShown then
					AimPreviewController:Update(targetPos, false)
				end
			end
		end

		if current.IsCancelling then
			AimPreviewController:SetLockedTarget(nil, nil)
		else
			AimPreviewController:SetLockedTarget(current.LockedTargetModel, nil)
		end
		return
	end

	-- Passive Soft Target Lock-On Ring when combat-ready so players clearly see which mob/enemy their M1 or Quick-Cast will snap to.
	if invOpen or character == nil or rootPart == nil then
		AimPreviewController:SetLockedTarget(nil, nil)
		return
	end

	local _, cursorLocked = InputController:ComputeAimTargetPosition(false, PASSIVE_LOCK_RANGE)
	if cursorLocked ~= nil then
		AimPreviewController:SetLockedTarget(cursorLocked, nil)
	else
		local _, frontLocked = findBestAutoTarget(character, rootPart, 26, 0.05)
		AimPreviewController:SetLockedTarget(frontLocked, nil)
	end
end

local function stepCombatHeartbeat()
	-- 1. Smooth wall-safe client Dodge roll burst.
	local burst = activeDodgeBurst
	if burst ~= nil then
		local character, rootPart = getAliveCharacterRoot()
		local now = os.clock()
		if character == nil or rootPart == nil or rootPart.Anchored or now >= burst.EndsAt then
			activeDodgeBurst = nil
		else
			local obstacleParams = buildAimRaycastParams(character)
			local blocked = Workspace:Raycast(rootPart.Position, burst.Direction * 3.0, obstacleParams)
			if blocked ~= nil then
				activeDodgeBurst = nil
				local curVel = rootPart.AssemblyLinearVelocity
				rootPart.AssemblyLinearVelocity = Vector3.new(0, curVel.Y, 0)
			else
				local remainingRatio = math.clamp((burst.EndsAt - now) / DODGE_BURST_DURATION, 0.25, 1)
				local speed = DODGE_BURST_SPEED * (0.45 + (0.55 * remainingRatio))
				local curVel = rootPart.AssemblyLinearVelocity
				rootPart.AssemblyLinearVelocity = Vector3.new(
					burst.Direction.X * speed,
					curVel.Y,
					burst.Direction.Z * speed
				)
			end
		end
	end

	-- 2. Optional Hold-to-Combo M1 Basic Attack while LMB or Mobile ATK button is held down.
	if isHoldingPCAttack or isHoldingTouchAttack then
		local ui = inventoryUI
		if (ui ~= nil and ui:IsOpen()) or activeAim ~= nil then
			return
		end
		if isHoldingPCAttack and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
			isHoldingPCAttack = false
			return
		end
		InputController:RequestBasicAttack(isHoldingTouchAttack and not isHoldingPCAttack)
	end
end

function InputController:Init(controllers: { [string]: any })
	local candidate = controllers["InventoryUIController"]
	if type(candidate) == "table" then
		inventoryUI = candidate :: InventoryUITarget
	end

	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	useSkillRemote = remotesFolder:WaitForChild("UseSkill") :: RemoteEvent
	basicAttackRemote = remotesFolder:WaitForChild("BasicAttack") :: RemoteEvent
	dodgeRemote = remotesFolder:WaitForChild("Dodge") :: RemoteEvent
end

function InputController:Start()
	if isStarted then
		return
	end
	isStarted = true

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end

		-- Right-click while holding a PC skill hotkey or mouse-dragging a HUD analog button immediately cancels aiming.
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			if activeAim ~= nil then
				self:CancelAim()
			end
			return
		end

		local ui = inventoryUI
		if input.KeyCode == Enum.KeyCode.I then
			if not gameProcessedEvent and ui ~= nil then
				if activeAim ~= nil then
					self:CancelAim()
				end
				ui:Toggle()
			end
			return
		elseif input.KeyCode == Enum.KeyCode.Tab then
			-- Tab may be flagged by the core playerlist; still allow toggling inventory cleanly when no TextBox is focused.
			if ui ~= nil then
				if activeAim ~= nil then
					self:CancelAim()
				end
				ui:Toggle()
			end
			return
		elseif input.KeyCode == Enum.KeyCode.Escape then
			if activeAim ~= nil then
				self:CancelAim()
				return
			end
			if not gameProcessedEvent and ui ~= nil and ui:IsOpen() then
				ui:Close()
			end
			return
		elseif input.KeyCode == Enum.KeyCode.LeftShift then
			-- LeftShift may be flagged by Roblox MouseLockSwitch; still trigger Dodge cleanly when no TextBox or modal UI is open.
			if ui == nil or not ui:IsOpen() then
				self:RequestDodge()
			end
			return
		end

		if gameProcessedEvent then
			return
		end

		if input.KeyCode == Enum.KeyCode.Q then
			self:RequestDodge()
			return
		end

		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			if activeAim == nil then
				isHoldingPCAttack = true
				self:RequestBasicAttack(false)
			end
			return
		end

		local slotIndex = SLOT_KEYCODES[input.KeyCode]
		if slotIndex ~= nil and slotIndex <= Config.CTSlots then
			self:BeginPCAim(slotIndex, input.KeyCode)
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			isHoldingPCAttack = false
		end

		local current = activeAim
		if current == nil or current.Mode ~= "PC" then
			return
		end
		if current.KeyCode ~= input.KeyCode then
			return
		end

		local slotIndex = current.SlotIndex
		local profile = current.Profile
		local holdDuration = os.clock() - current.StartedAt
		local fallbackTarget = current.LastTargetPosition

		activeAim = nil
		AimPreviewController:Hide()
		notifyAimStateChanged(nil, false)

		local isQuickTap = holdDuration < QUICK_CAST_THRESHOLD_SECONDS
		local aimTarget, cursorLockedModel, hadSurfaceHit = self:ComputeAimTargetPosition(false, profile.Range)
		local finalTarget: Vector3? = nil
		local chosenModel: Model? = cursorLockedModel

		if cursorLockedModel ~= nil and aimTarget ~= nil then
			finalTarget = aimTarget
		elseif isQuickTap then
			-- Responsive Quick-Cast on fast 1/2/3 tap: auto-snap to nearby enemy in front or fire cleanly forward/cursor without stiffness.
			local character, rootPart = getAliveCharacterRoot()
			if character ~= nil and rootPart ~= nil then
				local useCenter = shouldUseCenterScreenAim(false)
				local frontAutoRange = if useCenter
					then math.min(profile.Range, Config.Combat.MaxAimDistance)
					else math.min(profile.Range, 32)
				local minDot = if useCenter then -0.25 else 0.15
				if useCenter or profile.Kind ~= "Dash" or not hadSurfaceHit then
					local autoPos, autoModel = findBestAutoTarget(character, rootPart, frontAutoRange, minDot)
					if autoPos ~= nil then
						finalTarget = autoPos
						chosenModel = autoModel
					end
				end
				if finalTarget == nil then
					if not useCenter and aimTarget ~= nil and hadSurfaceHit then
						local planarDist = Vector3.new(
							aimTarget.X - rootPart.Position.X,
							0,
							aimTarget.Z - rootPart.Position.Z
						).Magnitude
						if planarDist >= 2.2 then
							finalTarget = aimTarget
						end
					end
				end
				if finalTarget == nil then
					finalTarget, chosenModel = self:ComputeQuickCastTargetPosition(profile)
				end
			else
				finalTarget = aimTarget
			end
		else
			finalTarget = aimTarget or fallbackTarget
		end

		if chosenModel ~= nil then
			AimPreviewController:PulseLockedTarget(chosenModel)
		end

		self:RequestUseSkill(slotIndex, false, finalTarget)
	end)

	UserInputService.WindowFocusReleased:Connect(function()
		isHoldingPCAttack = false
		isHoldingTouchAttack = false
	end)

	localPlayer.CharacterRemoving:Connect(function()
		isHoldingPCAttack = false
		isHoldingTouchAttack = false
		activeDodgeBurst = nil
		if activeAim ~= nil then
			self:CancelAim()
		end
	end)

	RunService.RenderStepped:Connect(stepActiveAim)
	RunService.Heartbeat:Connect(stepCombatHeartbeat)
end

return InputController
