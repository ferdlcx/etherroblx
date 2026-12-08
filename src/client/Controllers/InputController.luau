--!strict
-- Client input & aiming dispatcher: PC Hold-to-Aim / Quick-Cast (<0.15s) / Right-Click Cancel + Mobile Touch Drag-Joystick aiming, sending UseSkill(slotIndex, targetPosition).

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

type CastAttemptListener = (slotIndex: number, accepted: boolean, reason: CastAttemptReason) -> ()
type AimStateListener = (slotIndex: number?, isCancelling: boolean) -> ()

type ActiveAimState = {
	Mode: "PC" | "Touch",
	SlotIndex: number,
	KeyCode: Enum.KeyCode?,
	ItemId: string,
	Element: ItemTypes.Element,
	StartedAt: number,
	PreviewShown: boolean,
	LastTargetPosition: Vector3?,
	IsCancelling: boolean,
}

local QUICK_CAST_THRESHOLD_SECONDS = 0.15
local PC_PREVIEW_SHOW_DELAY_SECONDS = 0.05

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
local lastClientSkillSentAt = 0
local isStarted = false
local castAttemptListeners: { CastAttemptListener } = {}
local aimStateListeners: { AimStateListener } = {}
local activeAim: ActiveAimState? = nil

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

function InputController:ComputeAimTargetPosition(preferCenterRay: boolean?): Vector3?
	local character, rootPart = getAliveCharacterRoot()
	if character == nil or rootPart == nil then
		return nil
	end

	local maxDistance = Config.Combat.MaxAimDistance
	local origin = rootPart.Position
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return origin + (rootPart.CFrame.LookVector * math.min(35, maxDistance))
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
		return origin + (rootPart.CFrame.LookVector * math.min(35, maxDistance))
	end
	local normalizedDir = rayDirection.Unit

	local rayParams = buildAimRaycastParams(character)
	local hitResult = Workspace:Raycast(unitRay.Origin, normalizedDir * maxDistance, rayParams)
	local targetWorldPos = if hitResult ~= nil
		then hitResult.Position
		else (unitRay.Origin + (normalizedDir * maxDistance))

	if not isFiniteVector3(targetWorldPos) then
		return origin + (rootPart.CFrame.LookVector * math.min(35, maxDistance))
	end

	-- Clamp within authoritative server MaxAimDistance measured from character root so distant camera offsets never exceed bounds.
	local deltaFromCharacter = targetWorldPos - origin
	if deltaFromCharacter.Magnitude > maxDistance then
		targetWorldPos = origin + (deltaFromCharacter.Unit * maxDistance)
	end

	return targetWorldPos
end

function InputController:ComputeTouchDragTargetPosition(
	dragOffset: Vector2,
	maxDragRadius: number,
	skillRange: number,
	deadzonePixels: number
): Vector3?
	local _, rootPart = getAliveCharacterRoot()
	if rootPart == nil then
		return nil
	end

	local dragMagnitude = dragOffset.Magnitude
	if dragMagnitude < deadzonePixels then
		-- Quick tap / minimal drag falls back to center-camera aiming for instant responsiveness.
		return self:ComputeAimTargetPosition(true)
	end

	local origin = rootPart.Position
	local camera = Workspace.CurrentCamera
	local camLookFlat: Vector3
	local camRightFlat: Vector3
	if camera ~= nil then
		local look = camera.CFrame.LookVector
		local flatL = Vector3.new(look.X, 0, look.Z)
		camLookFlat = if flatL.Magnitude > 0.01 then flatL.Unit else Vector3.new(0, 0, -1)

		local right = camera.CFrame.RightVector
		local flatR = Vector3.new(right.X, 0, right.Z)
		camRightFlat = if flatR.Magnitude > 0.01 then flatR.Unit else Vector3.new(1, 0, 0)
	else
		local look = rootPart.CFrame.LookVector
		local flatL = Vector3.new(look.X, 0, look.Z)
		camLookFlat = if flatL.Magnitude > 0.01 then flatL.Unit else Vector3.new(0, 0, -1)
		camRightFlat = Vector3.new(-camLookFlat.Z, 0, camLookFlat.X)
	end

	-- Map 2D screen drag (+X right, -Y up/forward) onto camera-relative world XZ plane.
	local worldDir = (camRightFlat * dragOffset.X) + (camLookFlat * (-dragOffset.Y))
	if not isFiniteVector3(worldDir) or worldDir.Magnitude <= 0.001 then
		return self:ComputeAimTargetPosition(true)
	end

	local effectiveMaxRange = math.min(math.max(4, skillRange), Config.Combat.MaxAimDistance)
	local denom = math.max(1, maxDragRadius - deadzonePixels)
	local dragRatio = math.clamp((dragMagnitude - deadzonePixels) / denom, 0.15, 1)
	local targetDist = effectiveMaxRange * dragRatio

	local rawPos = origin + (worldDir.Unit * targetDist)
	local groundY = AimPreviewController:SampleGroundY(rawPos, origin.Y - 2.8)
	return Vector3.new(rawPos.X, groundY, rawPos.Z)
end

function InputController:GetSlotRemainingCooldown(slotIndex: number): number
	local attr = localPlayer:GetAttribute(`CTCooldownEnd_{slotIndex}`)
	if type(attr) ~= "number" or not isFiniteNumber(attr) then
		return 0
	end
	return math.max(0, attr - Workspace:GetServerTimeNow())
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

	local itemId = if ctItem ~= nil then ctItem.Id else ""
	local element: ItemTypes.Element = if ctItem ~= nil then ctItem.Element else "PYRO"
	local initialTarget = self:ComputeAimTargetPosition(false)

	activeAim = {
		Mode = "PC",
		SlotIndex = slotIndex,
		KeyCode = keyCode,
		ItemId = itemId,
		Element = element,
		StartedAt = os.clock(),
		PreviewShown = false,
		LastTargetPosition = initialTarget,
		IsCancelling = false,
	}

	notifyAimStateChanged(slotIndex, false)
	return true
end

function InputController:BeginTouchAim(slotIndex: number): (boolean, AimPreviewController.AimProfile?)
	local ok, reason, ctItem = validateSlotPrecheck(slotIndex)
	if not ok then
		if reason ~= nil then
			notifyCastAttempt(slotIndex, false, reason)
		end
		return false, nil
	end

	local itemId = if ctItem ~= nil then ctItem.Id else ""
	local element: ItemTypes.Element = if ctItem ~= nil then ctItem.Element else "PYRO"
	local profile = AimPreviewController:GetAimProfile(itemId, element)
	local initialTarget = self:ComputeAimTargetPosition(true)

	activeAim = {
		Mode = "Touch",
		SlotIndex = slotIndex,
		KeyCode = nil,
		ItemId = itemId,
		Element = element,
		StartedAt = os.clock(),
		PreviewShown = true,
		LastTargetPosition = initialTarget,
		IsCancelling = false,
	}

	AimPreviewController:Show(slotIndex, itemId, element)
	if initialTarget ~= nil then
		AimPreviewController:Update(initialTarget, false)
	end
	notifyAimStateChanged(slotIndex, false)
	return true, profile
end

function InputController:UpdateTouchAim(targetPosition: Vector3?, isCancelling: boolean)
	local current = activeAim
	if current == nil or current.Mode ~= "Touch" then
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

function InputController:CommitTouchAim(targetPosition: Vector3?): boolean
	local current = activeAim
	if current == nil or current.Mode ~= "Touch" then
		return false
	end

	local slotIndex = current.SlotIndex
	local finalTarget = if targetPosition ~= nil and isFiniteVector3(targetPosition)
		then targetPosition
		else current.LastTargetPosition

	activeAim = nil
	AimPreviewController:Hide()
	notifyAimStateChanged(nil, false)

	return self:RequestUseSkill(slotIndex, true, finalTarget)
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
	local current = activeAim
	if current == nil then
		return
	end

	local ui = inventoryUI
	if ui ~= nil and ui:IsOpen() then
		InputController:CancelAim()
		return
	end

	local _, rootPart = getAliveCharacterRoot()
	if rootPart == nil then
		InputController:CancelAim()
		return
	end

	if current.Mode == "PC" then
		local targetPos = InputController:ComputeAimTargetPosition(false)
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
end

function InputController:Init(controllers: { [string]: any })
	local candidate = controllers["InventoryUIController"]
	if type(candidate) == "table" then
		inventoryUI = candidate :: InventoryUITarget
	end

	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	useSkillRemote = remotesFolder:WaitForChild("UseSkill") :: RemoteEvent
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

		-- Right-click while holding a PC skill hotkey immediately cancels aiming.
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			local current = activeAim
			if current ~= nil and current.Mode == "PC" then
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
		end

		if gameProcessedEvent then
			return
		end

		local slotIndex = SLOT_KEYCODES[input.KeyCode]
		if slotIndex ~= nil and slotIndex <= Config.CTSlots then
			self:BeginPCAim(slotIndex, input.KeyCode)
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		local current = activeAim
		if current == nil or current.Mode ~= "PC" then
			return
		end
		if current.KeyCode ~= input.KeyCode then
			return
		end

		local slotIndex = current.SlotIndex
		local holdDuration = os.clock() - current.StartedAt
		local fallbackTarget = current.LastTargetPosition

		activeAim = nil
		AimPreviewController:Hide()
		notifyAimStateChanged(nil, false)

		-- Support both Quick-Cast (<0.15s) and Hold-to-Aim release cleanly via the same UseSkill contract.
		local finalTarget = self:ComputeAimTargetPosition(false)
		if finalTarget == nil and holdDuration >= QUICK_CAST_THRESHOLD_SECONDS then
			finalTarget = fallbackTarget
		end
		self:RequestUseSkill(slotIndex, false, finalTarget)
	end)

	localPlayer.CharacterRemoving:Connect(function()
		if activeAim ~= nil then
			self:CancelAim()
		end
	end)

	RunService.RenderStepped:Connect(stepActiveAim)
end

return InputController
