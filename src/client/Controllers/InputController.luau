--!strict
-- Client input dispatcher: sends UseSkill(slotIndex, targetPosition) INTENT only and handles non-typing UI hotkeys (Tab / I / Escape).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

type InventoryUITarget = {
	Toggle: (self: any) -> (),
	Close: (self: any) -> (),
	IsOpen: (self: any) -> boolean,
}

local SLOT_KEYCODES: { [Enum.KeyCode]: number } = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
}

local InputController = {}

local localPlayer = Players.LocalPlayer
local inventoryUI: InventoryUITarget? = nil
local useSkillRemote: RemoteEvent? = nil
local lastClientSkillSentAt = 0
local isStarted = false

local function computeAimTargetPosition(): Vector3?
	local character = localPlayer.Character
	if character == nil then
		return nil
	end
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart == nil or not rootPart:IsA("BasePart") then
		return nil
	end

	local camera = Workspace.CurrentCamera
	if camera == nil then
		return rootPart.Position + (rootPart.CFrame.LookVector * 35)
	end

	local mouseLocation = UserInputService:GetMouseLocation()
	local unitRay = camera:ViewportPointToRay(mouseLocation.X, mouseLocation.Y)
	local rayDistance = Config.Combat.MaxAimDistance

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local exclusions: { Instance } = { character }
	local effectsFolder = Workspace:FindFirstChild("AetherCombatEffects")
	if effectsFolder ~= nil then
		table.insert(exclusions, effectsFolder)
	end
	rayParams.FilterDescendantsInstances = exclusions
	rayParams.IgnoreWater = true

	local hitResult = Workspace:Raycast(unitRay.Origin, unitRay.Direction * rayDistance, rayParams)
	if hitResult ~= nil then
		return hitResult.Position
	end

	return unitRay.Origin + (unitRay.Direction * rayDistance)
end

function InputController:RequestUseSkill(slotIndex: number)
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return
	end

	local now = os.clock()
	if (now - lastClientSkillSentAt) < Config.RateLimits.UseSkillSeconds then
		return
	end

	local targetPos = computeAimTargetPosition()
	if targetPos == nil then
		return
	end

	local remote = useSkillRemote
	if remote ~= nil then
		lastClientSkillSentAt = now
		remote:FireServer(slotIndex, targetPos)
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

		if ui ~= nil and ui:IsOpen() then
			return
		end

		local slotIndex = SLOT_KEYCODES[input.KeyCode]
		if slotIndex ~= nil and slotIndex <= Config.CTSlots then
			self:RequestUseSkill(slotIndex)
		end
	end)
end

return InputController
