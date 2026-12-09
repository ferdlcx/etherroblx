--!strict
-- Studio-only Dev Terminal UI Controller: toggled via F2 (no Ctrl modifier) or top-right [DEV] button,
-- featuring quick-action test buttons, scrollable output log, and command input box routed to RemoteFunction DevCommand.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DevTerminalController = {}

-- Strictly inert outside Roblox Studio.
if not RunService:IsStudio() then
	function DevTerminalController:Init(_controllers: { [string]: any }) end
	function DevTerminalController:Start() end
	return DevTerminalController
end

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

type QuickButtonSpec = {
	Label: string,
	Command: string,
	AccentHex: string,
}

local PALETTE = {
	PanelBg = Color3.fromHex("#14171D"),
	HeaderBg = Color3.fromHex("#1C2029"),
	LogBg = Color3.fromHex("#0E1015"),
	InputBg = Color3.fromHex("#1A1E26"),
	ButtonBg = Color3.fromHex("#232834"),
	ButtonHover = Color3.fromHex("#2E3545"),
	Border = Color3.fromHex("#454D5E"),
	AccentGold = Color3.fromHex("#E5C158"),
	TextPrimary = Color3.fromHex("#EEF1F6"),
	TextMuted = Color3.fromHex("#9AA3B5"),
	LogCommand = Color3.fromHex("#E5C158"),
	LogSuccess = Color3.fromHex("#7BE072"),
	LogError = Color3.fromHex("#FF6B7A"),
	LogInfo = Color3.fromHex("#D5DCE8"),
}

local QUICK_BUTTONS: { QuickButtonSpec } = {
	{ Label = "+1000 Creds", Command = "creds 1000", AccentHex = "#E5C158" },
	{ Label = "Give Flame", Command = "give ct_flame_01", AccentHex = "#F08C4B" },
	{ Label = "Give Haul Loot", Command = "give ct_flame_01 OMEGA haul", AccentHex = "#D9A441" },
	{ Label = "Heal", Command = "heal", AccentHex = "#6BCF63" },
	{ Label = "TP Citadel", Command = "tp citadel", AccentHex = "#DFC99B" },
	{ Label = "TP Frontier", Command = "tp frontier", AccentHex = "#7AC773" },
	{ Label = "TP Contested", Command = "tp contested", AccentHex = "#E08A4E" },
	{ Label = "Spawn Beast", Command = "spawnmob beast", AccentHex = "#9AB4D8" },
}

local localPlayer = Players.LocalPlayer
local devCommandRemote: RemoteFunction? = nil

local screenGui: ScreenGui? = nil
local terminalPanel: Frame? = nil
local togglePillButton: TextButton? = nil
local logScrollFrame: ScrollingFrame? = nil
local commandTextBox: TextBox? = nil

local logEntries: { TextLabel } = {}
local logOrderCounter = 0
local isOpen = false
local isBusy = false
local isInitialized = false
local isStarted = false

local function addCorner(parent: GuiObject, radiusPx: number): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radiusPx)
	corner.Parent = parent
	return corner
end

local function addStroke(parent: GuiObject, color: Color3, thickness: number, transparency: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = transparency
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

local function appendLogLine(text: string, color: Color3)
	local scroll = logScrollFrame
	if scroll == nil then
		return
	end

	logOrderCounter += 1

	local lineLabel = Instance.new("TextLabel")
	lineLabel.Name = `Log_{logOrderCounter}`
	lineLabel.LayoutOrder = logOrderCounter
	lineLabel.Size = UDim2.new(1, -8, 0, 0)
	lineLabel.AutomaticSize = Enum.AutomaticSize.Y
	lineLabel.BackgroundTransparency = 1
	lineLabel.Font = Enum.Font.RobotoMono
	lineLabel.TextSize = 12
	lineLabel.TextColor3 = color
	lineLabel.TextXAlignment = Enum.TextXAlignment.Left
	lineLabel.TextYAlignment = Enum.TextYAlignment.Top
	lineLabel.TextWrapped = true
	lineLabel.RichText = false
	lineLabel.Text = text
	lineLabel.Parent = scroll

	table.insert(logEntries, lineLabel)

	local maxEntries = Config.DevTerminal.MaxLogEntries
	while #logEntries > maxEntries do
		local oldest = table.remove(logEntries, 1)
		if oldest ~= nil then
			oldest:Destroy()
		end
	end

	task.defer(function()
		if scroll.Parent ~= nil then
			scroll.CanvasPosition = Vector2.new(0, math.max(0, scroll.AbsoluteCanvasSize.Y + 200))
		end
	end)
end

local function clearLogs()
	for _, entry in logEntries do
		entry:Destroy()
	end
	table.clear(logEntries)
	appendLogLine("[DEV] Log cleared. Type 'help' or click a Quick Button.", PALETTE.TextMuted)
end

local function updateOpenState(nextOpen: boolean, focusInput: boolean?)
	isOpen = nextOpen

	local panel = terminalPanel
	if panel ~= nil then
		panel.Visible = isOpen
	end

	local pill = togglePillButton
	if pill ~= nil then
		pill.BackgroundColor3 = if isOpen then Color3.fromHex("#2B3242") else PALETTE.PanelBg
		local stroke = pill:FindFirstChildOfClass("UIStroke")
		if stroke ~= nil then
			stroke.Color = if isOpen then PALETTE.AccentGold else PALETTE.Border
			stroke.Transparency = if isOpen then 0.15 else 0.35
		end
	end

	if isOpen and focusInput == true then
		local box = commandTextBox
		if box ~= nil then
			task.defer(function()
				if isOpen and box.Parent ~= nil then
					box:CaptureFocus()
				end
			end)
		end
	elseif not isOpen then
		local box = commandTextBox
		if box ~= nil and box:IsFocused() then
			box:ReleaseFocus(false)
		end
	end
end

local function sendDevCommand(commandText: string)
	local trimmed = string.gsub(commandText, "^%s*(.-)%s*$", "%1")
	if trimmed == "" then
		return
	end

	if string.lower(trimmed) == "clear" or string.lower(trimmed) == "cls" then
		clearLogs()
		return
	end

	if isBusy then
		appendLogLine("[WAIT] Previous command still running...", PALETTE.TextMuted)
		return
	end

	appendLogLine(`> {trimmed}`, PALETTE.LogCommand)

	local remote = devCommandRemote
	if remote == nil then
		local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
		local found = if remotesFolder ~= nil then remotesFolder:FindFirstChild("DevCommand") else nil
		if found ~= nil and found:IsA("RemoteFunction") then
			remote = found
			devCommandRemote = found
		end
	end

	if remote == nil then
		appendLogLine("[ERR] DevCommand remote unavailable (Studio server not ready).", PALETTE.LogError)
		return
	end

	isBusy = true
	local activeRemote = remote
	task.spawn(function()
		local callOk, successFlag, responseText = pcall(function()
			return activeRemote:InvokeServer(trimmed)
		end)
		isBusy = false

		if not callOk then
			appendLogLine(`[ERR] InvokeServer failed: {tostring(successFlag)}`, PALETTE.LogError)
			return
		end

		local message = if type(responseText) == "string" and responseText ~= ""
			then responseText
			else tostring(successFlag)
		local color = if successFlag == true then PALETTE.LogSuccess else PALETTE.LogError
		if successFlag == true and string.sub(message, 1, 3) == "===" then
			color = PALETTE.LogInfo
		end
		appendLogLine(message, color)
	end)
end

local function submitInputBox()
	local box = commandTextBox
	if box == nil then
		return
	end
	local currentText = box.Text
	if string.gsub(currentText, "%s+", "") == "" then
		return
	end
	box.Text = ""
	sendDevCommand(currentText)
end

local function buildTerminalUI()
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("StudioDevTerminalGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "StudioDevTerminalGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 25
	gui.Parent = playerGui
	screenGui = gui

	-- Small top-right [DEV] button placed cleanly to the left of InventoryUIController's HudCluster (250px wide at X=-14).
	local devButton = Instance.new("TextButton")
	devButton.Name = "DevToggleButton"
	devButton.AnchorPoint = Vector2.new(1, 0)
	devButton.Position = UDim2.new(1, -274, 0, 16)
	devButton.Size = UDim2.new(0, 68, 0, 32)
	devButton.BackgroundColor3 = PALETTE.PanelBg
	devButton.BackgroundTransparency = 0.14
	devButton.BorderSizePixel = 0
	devButton.AutoButtonColor = true
	devButton.Font = Enum.Font.GothamBold
	devButton.TextSize = 11
	devButton.TextColor3 = PALETTE.AccentGold
	devButton.Text = "[DEV] F2"
	devButton.Parent = gui
	addCorner(devButton, 6)
	addStroke(devButton, PALETTE.Border, 1, 0.35)
	togglePillButton = devButton

	devButton.Activated:Connect(function()
		updateOpenState(not isOpen, false)
	end)

	-- Main semi-transparent dark Dev Terminal window
	local panel = Instance.new("Frame")
	panel.Name = "TerminalPanel"
	panel.Visible = false
	panel.AnchorPoint = Vector2.new(1, 0)
	panel.Position = UDim2.new(1, -14, 0, 58)
	panel.Size = UDim2.new(0, 460, 0, 366)
	panel.BackgroundColor3 = PALETTE.PanelBg
	panel.BackgroundTransparency = 0.12
	panel.BorderSizePixel = 0
	panel.Parent = gui
	addCorner(panel, 8)
	addStroke(panel, PALETTE.Border, 1, 0.25)
	terminalPanel = panel

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(320, 280)
	sizeConstraint.MaxSize = Vector2.new(480, 420)
	sizeConstraint.Parent = panel

	-- Header bar
	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, 0, 0, 34)
	header.BackgroundColor3 = PALETTE.HeaderBg
	header.BackgroundTransparency = 0.1
	header.BorderSizePixel = 0
	header.Parent = panel
	addCorner(header, 8)

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "Title"
	titleLabel.Position = UDim2.new(0, 12, 0, 0)
	titleLabel.Size = UDim2.new(1, -154, 1, 0)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextSize = 12
	titleLabel.TextColor3 = PALETTE.TextPrimary
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.Text = "STUDIO DEV TERMINAL  •  F2"
	titleLabel.Parent = header

	local helpBtn = Instance.new("TextButton")
	helpBtn.Name = "HelpButton"
	helpBtn.AnchorPoint = Vector2.new(1, 0.5)
	helpBtn.Position = UDim2.new(1, -92, 0.5, 0)
	helpBtn.Size = UDim2.new(0, 44, 0, 22)
	helpBtn.BackgroundColor3 = PALETTE.ButtonBg
	helpBtn.BorderSizePixel = 0
	helpBtn.Font = Enum.Font.GothamBold
	helpBtn.TextSize = 10
	helpBtn.TextColor3 = PALETTE.TextMuted
	helpBtn.Text = "HELP"
	helpBtn.Parent = header
	addCorner(helpBtn, 4)
	helpBtn.Activated:Connect(function()
		sendDevCommand("help")
	end)

	local clearBtn = Instance.new("TextButton")
	clearBtn.Name = "ClearButton"
	clearBtn.AnchorPoint = Vector2.new(1, 0.5)
	clearBtn.Position = UDim2.new(1, -40, 0.5, 0)
	clearBtn.Size = UDim2.new(0, 46, 0, 22)
	clearBtn.BackgroundColor3 = PALETTE.ButtonBg
	clearBtn.BorderSizePixel = 0
	clearBtn.Font = Enum.Font.GothamBold
	clearBtn.TextSize = 10
	clearBtn.TextColor3 = PALETTE.TextMuted
	clearBtn.Text = "CLEAR"
	clearBtn.Parent = header
	addCorner(clearBtn, 4)
	clearBtn.Activated:Connect(function()
		clearLogs()
	end)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -10, 0.5, 0)
	closeBtn.Size = UDim2.new(0, 24, 0, 22)
	closeBtn.BackgroundColor3 = PALETTE.ButtonBg
	closeBtn.BorderSizePixel = 0
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextSize = 13
	closeBtn.TextColor3 = PALETTE.TextPrimary
	closeBtn.Text = "×"
	closeBtn.Parent = header
	addCorner(closeBtn, 4)
	closeBtn.Activated:Connect(function()
		updateOpenState(false, false)
	end)

	-- Quick Action Buttons (2 rows x 4 columns)
	local quickContainer = Instance.new("Frame")
	quickContainer.Name = "QuickButtons"
	quickContainer.Position = UDim2.new(0, 10, 0, 42)
	quickContainer.Size = UDim2.new(1, -20, 0, 58)
	quickContainer.BackgroundTransparency = 1
	quickContainer.Parent = panel

	local quickGrid = Instance.new("UIGridLayout")
	quickGrid.CellPadding = UDim2.new(0, 6, 0, 6)
	quickGrid.CellSize = UDim2.new(0.25, -5, 0, 26)
	quickGrid.FillDirection = Enum.FillDirection.Horizontal
	quickGrid.SortOrder = Enum.SortOrder.LayoutOrder
	quickGrid.Parent = quickContainer

	for index, spec in QUICK_BUTTONS do
		local qBtn = Instance.new("TextButton")
		qBtn.Name = `Quick_{index}`
		qBtn.LayoutOrder = index
		qBtn.BackgroundColor3 = PALETTE.ButtonBg
		qBtn.BackgroundTransparency = 0.08
		qBtn.BorderSizePixel = 0
		qBtn.AutoButtonColor = true
		qBtn.Font = Enum.Font.GothamBold
		qBtn.TextSize = 10
		qBtn.TextColor3 = Color3.fromHex(spec.AccentHex)
		qBtn.TextTruncate = Enum.TextTruncate.AtEnd
		qBtn.Text = spec.Label
		qBtn.Parent = quickContainer
		addCorner(qBtn, 5)
		addStroke(qBtn, Color3.fromHex(spec.AccentHex), 1, 0.62)

		qBtn.Activated:Connect(function()
			sendDevCommand(spec.Command)
		end)
	end

	-- Scrollable terminal log output area
	local logWrapper = Instance.new("Frame")
	logWrapper.Name = "LogWrapper"
	logWrapper.Position = UDim2.new(0, 10, 0, 108)
	logWrapper.Size = UDim2.new(1, -20, 1, -156)
	logWrapper.BackgroundColor3 = PALETTE.LogBg
	logWrapper.BackgroundTransparency = 0.16
	logWrapper.BorderSizePixel = 0
	logWrapper.Parent = panel
	addCorner(logWrapper, 6)
	addStroke(logWrapper, PALETTE.Border, 1, 0.55)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "LogScroll"
	scroll.Position = UDim2.new(0, 8, 0, 6)
	scroll.Size = UDim2.new(1, -12, 1, -12)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 4
	scroll.ScrollBarImageColor3 = PALETTE.Border
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = logWrapper
	logScrollFrame = scroll

	local logList = Instance.new("UIListLayout")
	logList.Padding = UDim.new(0, 4)
	logList.SortOrder = Enum.SortOrder.LayoutOrder
	logList.Parent = scroll

	-- Command Input bar
	local inputBar = Instance.new("Frame")
	inputBar.Name = "InputBar"
	inputBar.AnchorPoint = Vector2.new(0, 1)
	inputBar.Position = UDim2.new(0, 10, 1, -10)
	inputBar.Size = UDim2.new(1, -20, 0, 32)
	inputBar.BackgroundColor3 = PALETTE.InputBg
	inputBar.BackgroundTransparency = 0.06
	inputBar.BorderSizePixel = 0
	inputBar.Parent = panel
	addCorner(inputBar, 6)
	addStroke(inputBar, PALETTE.Border, 1, 0.35)

	local promptSymbol = Instance.new("TextLabel")
	promptSymbol.Name = "PromptSymbol"
	promptSymbol.Position = UDim2.new(0, 10, 0, 0)
	promptSymbol.Size = UDim2.new(0, 14, 1, 0)
	promptSymbol.BackgroundTransparency = 1
	promptSymbol.Font = Enum.Font.RobotoMono
	promptSymbol.TextSize = 13
	promptSymbol.TextColor3 = PALETTE.AccentGold
	promptSymbol.Text = ">"
	promptSymbol.Parent = inputBar

	local inputBox = Instance.new("TextBox")
	inputBox.Name = "CommandInput"
	inputBox.Position = UDim2.new(0, 26, 0, 0)
	inputBox.Size = UDim2.new(1, -84, 1, 0)
	inputBox.BackgroundTransparency = 1
	inputBox.ClearTextOnFocus = false
	inputBox.Font = Enum.Font.RobotoMono
	inputBox.TextSize = 12
	inputBox.TextColor3 = PALETTE.TextPrimary
	inputBox.PlaceholderColor3 = PALETTE.TextMuted
	inputBox.PlaceholderText = "give ct_flame_01 OMEGA haul | creds 1000 | tp contested..."
	inputBox.TextXAlignment = Enum.TextXAlignment.Left
	inputBox.Text = ""
	inputBox.Parent = inputBar
	commandTextBox = inputBox

	local runBtn = Instance.new("TextButton")
	runBtn.Name = "RunButton"
	runBtn.AnchorPoint = Vector2.new(1, 0.5)
	runBtn.Position = UDim2.new(1, -4, 0.5, 0)
	runBtn.Size = UDim2.new(0, 50, 0, 24)
	runBtn.BackgroundColor3 = PALETTE.ButtonBg
	runBtn.BorderSizePixel = 0
	runBtn.Font = Enum.Font.GothamBold
	runBtn.TextSize = 11
	runBtn.TextColor3 = PALETTE.AccentGold
	runBtn.Text = "RUN"
	runBtn.Parent = inputBar
	addCorner(runBtn, 5)

	inputBox.FocusLost:Connect(function(enterPressed: boolean)
		if enterPressed then
			submitInputBox()
		end
	end)

	runBtn.Activated:Connect(function()
		submitInputBox()
	end)

	appendLogLine(
		"[DEV] Studio Dev Terminal ready (F2 to toggle). Click a Quick Button or type 'help'.",
		PALETTE.LogInfo
	)
end

function DevTerminalController:Init(_controllers: { [string]: any })
	if not RunService:IsStudio() or isInitialized then
		return
	end
	isInitialized = true

	buildTerminalUI()
end

function DevTerminalController:Start()
	if not RunService:IsStudio() or isStarted then
		return
	end
	isStarted = true

	task.spawn(function()
		local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 10)
		if remotesFolder ~= nil then
			local remote = remotesFolder:WaitForChild("DevCommand", 10)
			if remote ~= nil and remote:IsA("RemoteFunction") then
				devCommandRemote = remote
			end
		end
	end)

	-- Toggle terminal with F2 (no Ctrl modifier to avoid Roblox Studio shortcut collisions).
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if input.KeyCode ~= Enum.KeyCode.F2 then
			return
		end

		local focusedBox = UserInputService:GetFocusedTextBox()
		if gameProcessed and (focusedBox == nil or focusedBox ~= commandTextBox) then
			return
		end

		updateOpenState(not isOpen, not isOpen)
	end)
end

return DevTerminalController
