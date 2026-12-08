--!strict
-- Client input & aiming dispatcher: resolves targetPosition via PC cursor or Mobile/ShiftLock camera-center raycast and sends UseSkill(slotIndex, targetPosition) intent.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local ProfileController = require(script.Parent:WaitForChild("ProfileController"))

type InventoryUITarget = {
	Toggle: (self: any) -> (),
	Close: (self: any) -> (),
	IsOpen: (self: any) -> boolean,
}

export type CastAttemptReason = "Sent" | "Empty" | "Corrupted" | "Cooldown" | "RateLimited" | "Blocked"

type CastAttemptListener = (slotIndex: number, accepted: boolean, reason: CastAttemptReason) -> ()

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
	rayParams.FilterDescendantsInstances = exclusions
	rayParams.IgnoreWater = true
	return rayParams
end

function InputController:IsTouchAimMode(): boolean
	return UserInputService.TouchEnabled and not UserInputService.MouseEnabled
end

function InputController:ComputeAimTargetPosition(preferCenterRay: boolean?): Vector3?
	local character = localPlayer.Character
	if character == nil then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or rootPart == nil or not rootPart:IsA("BasePart") then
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

function InputController:RequestUseSkill(slotIndex: number, fromTouchButton: boolean?): boolean
	if typeof(slotIndex) ~= "number" or not isFiniteNumber(slotIndex) or math.floor(slotIndex) ~= slotIndex then
		return false
	end
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return false
	end

	local ui = inventoryUI
	if ui ~= nil and ui:IsOpen() then
		notifyCastAttempt(slotIndex, false, "Blocked")
		return false
	end

	-- Client-side UX pre-check only for responsive HUD feedback; server remains 100% authoritative.
	local snapshot = ProfileController:GetSnapshot()
	if snapshot ~= nil then
		local ctUuid = snapshot.Loadout.CT[tostring(slotIndex)]
		if type(ctUuid) ~= "string" or ctUuid == "" then
			notifyCastAttempt(slotIndex, false, "Empty")
			return false
		end
		local ctItem = snapshot.Items[ctUuid]
		if ctItem == nil or ctItem.Pillar ~= "CT" then
			notifyCastAttempt(slotIndex, false, "Empty")
			return false
		end
		if ctItem.Integrity <= 0 then
			notifyCastAttempt(slotIndex, false, "Corrupted")
			return false
		end
	end

	local remainingCd = self:GetSlotRemainingCooldown(slotIndex)
	if remainingCd > Config.Combat.CooldownToleranceSeconds then
		notifyCastAttempt(slotIndex, false, "Cooldown")
		return false
	end

	local now = os.clock()
	if (now - lastClientSkillSentAt) < Config.RateLimits.UseSkillSeconds then
		notifyCastAttempt(slotIndex, false, "RateLimited")
		return false
	end

	local targetPos = self:ComputeAimTargetPosition(fromTouchButton == true)
	if targetPos == nil then
		notifyCastAttempt(slotIndex, false, "Blocked")
		return false
	end

	local remote = useSkillRemote
	if remote == nil then
		return false
	end

	lastClientSkillSentAt = now
	remote:FireServer(slotIndex, targetPos)
	notifyCastAttempt(slotIndex, true, "Sent")
	return true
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

		local ui = inventoryUI
		if input.KeyCode == Enum.KeyCode.I then
			if not gameProcessedEvent and ui ~= nil then
				ui:Toggle()
			end
			return
		elseif input.KeyCode == Enum.KeyCode.Tab then
			-- Tab may be flagged by the core playerlist; still allow toggling inventory cleanly when no TextBox is focused.
			if ui ~= nil then
				ui:Toggle()
			end
			return
		elseif input.KeyCode == Enum.KeyCode.Escape then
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
			self:RequestUseSkill(slotIndex, false)
		end
	end)
end

return InputController
