--!strict
-- Client input dispatcher: sends INTENT only and handles non-typing UI hotkeys (Tab / I / Escape).

local UserInputService = game:GetService("UserInputService")

type InventoryUITarget = {
	Toggle: (self: any) -> (),
	Close: (self: any) -> (),
	IsOpen: (self: any) -> boolean,
}

local InputController = {}

local inventoryUI: InventoryUITarget? = nil
local isStarted = false

function InputController:Init(controllers: { [string]: any })
	local candidate = controllers["InventoryUIController"]
	if type(candidate) == "table" then
		inventoryUI = candidate :: InventoryUITarget
	end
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
		if ui == nil then
			return
		end

		if input.KeyCode == Enum.KeyCode.I then
			if not gameProcessedEvent then
				ui:Toggle()
			end
		elseif input.KeyCode == Enum.KeyCode.Tab then
			-- Tab may be flagged by the core playerlist; still allow toggling inventory cleanly when no TextBox is focused.
			ui:Toggle()
		elseif input.KeyCode == Enum.KeyCode.Escape then
			if not gameProcessedEvent and ui:IsOpen() then
				ui:Close()
			end
		end
	end)
end

return InputController
