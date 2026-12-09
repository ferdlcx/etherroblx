--!strict
-- Procedural Clean HxH Adventure / Greed Island Skill Card Deck HUD (PC + Mobile MOBA Hold-and-Drag Virtual Analog + Cancel [X]), smooth cooldown sweep, active status badges, and Duststorm blind screen overlay.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local ItemCatalog = require(Shared:WaitForChild("ItemCatalog"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local AimPreviewController = require(script.Parent:WaitForChild("AimPreviewController"))
local InputController = require(script.Parent:WaitForChild("InputController"))
local ProfileController = require(script.Parent:WaitForChild("ProfileController"))

export type ItemInstance = ItemTypes.ItemInstance
export type ProfileSnapshot = ItemTypes.ProfileSnapshot
export type Rarity = ItemTypes.Rarity
export type Element = ItemTypes.Element

type InventoryUITarget = {
	IsOpen: (self: any) -> boolean,
}

type SlotCard = {
	SlotIndex: number,
	Button: TextButton,
	Scale: UIScale,
	OuterStroke: UIStroke,
	TopRarityBar: Frame,
	ElementEmblemFrame: Frame,
	ElementEmblemStroke: UIStroke,
	ElementGlyphLabel: TextLabel,
	ElementTagLabel: TextLabel,
	SkillNameLabel: TextLabel,
	KeybindBadge: Frame,
	KeybindLabel: TextLabel,
	DeliveryBadgeLabel: TextLabel,
	StateNoticeLabel: TextLabel,
	CooldownVeil: Frame,
	CooldownSweepFill: Frame,
	CooldownTimeLabel: TextLabel,
	FlashOverlay: Frame,
	BoundUuid: string?,
	BoundItemId: string?,
	BaseRarityColor: Color3,
	IsInstalled: boolean,
	IsCorrupted: boolean,
	CooldownStartServerTime: number,
	CooldownEndServerTime: number,
	CooldownTotalDuration: number,
	WasCoolingDown: boolean,
}

type ActiveStatusEntry = {
	StatusKey: string,
	DisplayName: string,
	Color: Color3,
	StartedAt: number,
	ExpiresAt: number,
	TotalDuration: number,
	PillFrame: Frame,
	TitleLabel: TextLabel,
	TimeLabel: TextLabel,
	ProgressFill: Frame,
	PillStroke: UIStroke,
}

type StatusVisualPreset = {
	DisplayName: string,
	Color: Color3,
	TriggersDuststormBlind: boolean,
}

type ActiveAnalogDrag = {
	SlotIndex: number,
	InputType: Enum.UserInputType,
	TouchInputObject: InputObject?,
	PressOriginPos: Vector2,
	CurrentPos: Vector2,
	Profile: AimPreviewController.AimProfile,
	AccentColor: Color3,
	HasDragged: boolean,
	LastWorldDir: Vector3?,
	IsOverCancel: boolean,
}

local ANALOG_DRAG_RADIUS = 62
local ANALOG_DEADZONE_PX = 10
local CANCEL_HIT_PADDING = 14

local PALETTE = {
	SurfacePrimary = Color3.fromHex("#252830"),
	SurfaceSlot = Color3.fromHex("#353946"),
	SurfaceSlotEmpty = Color3.fromHex("#282B34"),
	SurfaceElevated = Color3.fromHex("#424757"),
	SurfaceBadge = Color3.fromHex("#262932"),
	SurfaceNamePlate = Color3.fromHex("#2C2A26"),
	BorderDim = Color3.fromHex("#52586A"),
	BorderSubtle = Color3.fromHex("#7A8296"),
	TextPrimary = Color3.fromHex("#F6EFE2"),
	TextSecondary = Color3.fromHex("#C8C2B4"),
	TextMuted = Color3.fromHex("#8E8A80"),
	AccentGold = Color3.fromHex("#E5C158"),
	AccentCream = Color3.fromHex("#F5ECD7"),
	AccentSilver = Color3.fromHex("#CBD2E1"),
	AccentDanger = Color3.fromHex("#D94B5A"),
	AccentWarning = Color3.fromHex("#E69F3B"),
	DuststormSand = Color3.fromHex("#8B6D43"),
	DuststormDeep = Color3.fromHex("#2B1F12"),
}

local STATUS_PRESETS: { [string]: StatusVisualPreset } = {
	[Enums.CCTag.Slow] = {
		DisplayName = "SLOWED",
		Color = Color3.fromHex("#38BDF8"),
		TriggersDuststormBlind = false,
	},
	[Enums.CCTag.Knockback] = {
		DisplayName = "KNOCKBACK",
		Color = Color3.fromHex("#9CFFE7"),
		TriggersDuststormBlind = false,
	},
	[Enums.CCTag.Launch] = {
		DisplayName = "LAUNCHED",
		Color = Color3.fromHex("#A855F7"),
		TriggersDuststormBlind = false,
	},
	[Enums.CCTag.Levitate] = {
		DisplayName = "LEVITATE",
		Color = Color3.fromHex("#C084FC"),
		TriggersDuststormBlind = false,
	},
	[Enums.CCTag.Concuss] = {
		DisplayName = "CONCUSSED",
		Color = Color3.fromHex("#FBBF24"),
		TriggersDuststormBlind = false,
	},
	[Enums.CCTag.Deafen] = {
		DisplayName = "DEAFENED",
		Color = Color3.fromHex("#94A3B8"),
		TriggersDuststormBlind = false,
	},
	[Enums.CCTag.Stun] = {
		DisplayName = "STUNNED",
		Color = Color3.fromHex("#FF4D6D"),
		TriggersDuststormBlind = false,
	},
	Burn = {
		DisplayName = "BURNING",
		Color = Color3.fromHex("#FF5A1F"),
		TriggersDuststormBlind = false,
	},
	Dodge = {
		DisplayName = "EVADE • I-FRAME",
		Color = Color3.fromHex("#E5C158"),
		TriggersDuststormBlind = false,
	},
	[Enums.Reaction.Duststorm] = {
		DisplayName = "DUSTSTORM • BLIND",
		Color = Color3.fromHex("#D9A45B"),
		TriggersDuststormBlind = true,
	},
	[Config.Combat.Duststorm.BlindStatusName] = {
		DisplayName = "DUSTSTORM • BLIND",
		Color = Color3.fromHex("#D9A45B"),
		TriggersDuststormBlind = true,
	},
}

local SkillHUDController = {}

local localPlayer = Players.LocalPlayer
local inventoryUI: InventoryUITarget? = nil
local applyStatusRemote: RemoteEvent? = nil

local hudScreenGui: ScreenGui? = nil
local overlayScreenGui: ScreenGui? = nil
local actionBarContainer: Frame? = nil
local statusRowContainer: Frame? = nil
local feedbackBannerLabel: TextLabel? = nil
local mobileCrosshairFrame: Frame? = nil
local analogPadFrame: Frame? = nil
local analogPadStroke: UIStroke? = nil
local analogDeadzoneStroke: UIStroke? = nil
local analogStemFrame: Frame? = nil
local analogKnobFrame: Frame? = nil
local analogKnobStroke: UIStroke? = nil
local analogCancelButton: Frame? = nil
local analogCancelScale: UIScale? = nil
local analogCancelStroke: UIStroke? = nil
local analogCancelIconLabel: TextLabel? = nil
local analogCancelCaptionLabel: TextLabel? = nil

local combatClusterContainer: Frame? = nil
local atkButton: TextButton? = nil
local atkScale: UIScale? = nil
local atkStroke: UIStroke? = nil
local atkKeyHintBadge: Frame? = nil
local atkFlashOverlay: Frame? = nil
local atkComboPips: { Frame } = {}
local atkActiveTouchInput: InputObject? = nil

local dodgeButton: TextButton? = nil
local dodgeScale: UIScale? = nil
local dodgeStroke: UIStroke? = nil
local dodgeKeyHintBadge: Frame? = nil
local dodgeCooldownVeil: Frame? = nil
local dodgeCooldownSweepFill: Frame? = nil
local dodgeCooldownTimeLabel: TextLabel? = nil
local dodgeFlashOverlay: Frame? = nil
local dodgeCooldownEndServerTime = 0
local dodgeCooldownTotalDuration = 1.5
local dodgeWasCoolingDown = false
local lastLayoutTouchState: boolean? = nil
local lastJumpRightClearance = -1

local activeAnalogDrag: ActiveAnalogDrag? = nil
local currentAimingSlot: number? = nil
local currentAimCancelling = false

local duststormRootFrame: Frame? = nil
local duststormHazeLayer: Frame? = nil
local duststormWarningLabel: TextLabel? = nil
local duststormEdgeFrames: { Frame } = {}
local duststormBlurEffect: BlurEffect? = nil
local duststormColorEffect: ColorCorrectionEffect? = nil

local slotCards: { [number]: SlotCard } = {}
local activeStatuses: { [string]: ActiveStatusEntry } = {}

local currentSnapshot: ProfileSnapshot? = nil
local duststormBlindUntil = 0
local duststormVisualAlpha = 0
local feedbackToken = 0
local isInitialized = false
local isStarted = false

local function isFiniteNumber(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function addCorner(parent: Instance, radiusOffset: number): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radiusOffset)
	corner.Parent = parent
	return corner
end

local function addStroke(parent: Instance, color: Color3, thickness: number, transparency: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = transparency
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

local function applyRarityGradientOrClear(target: GuiObject, rarity: Rarity?)
	local existing = target:FindFirstChildOfClass("UIGradient")
	if rarity == nil then
		if existing ~= nil then
			existing:Destroy()
		end
		return
	end

	local visual = ItemCatalog.GetRarityVisual(rarity)
	if visual.Gradient ~= nil then
		local grad = if existing ~= nil then existing else Instance.new("UIGradient")
		grad.Color = visual.Gradient
		grad.Rotation = 15
		grad.Parent = target
	elseif existing ~= nil then
		existing:Destroy()
	end
end

local function isTouchLayoutPreferred(): boolean
	if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
		return true
	end
	return UserInputService:GetLastInputType() == Enum.UserInputType.Touch
end

local function pulseActionControl(
	scaleObj: UIScale?,
	flashObj: Frame?,
	strokeObj: UIStroke?,
	baseStrokeColor: Color3,
	flashColor: Color3,
	isRejected: boolean
)
	local dur = Config.UI.SkillFeedbackSeconds
	if flashObj ~= nil then
		flashObj.BackgroundColor3 = flashColor
		flashObj.BackgroundTransparency = if isRejected then 0.52 else 0.66
		TweenService:Create(
			flashObj,
			TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		):Play()
	end
	if scaleObj ~= nil then
		scaleObj.Scale = if isRejected then 0.93 else 0.92
		TweenService:Create(
			scaleObj,
			TweenInfo.new(dur, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		):Play()
	end
	if isRejected and strokeObj ~= nil then
		strokeObj.Color = flashColor
		task.delay(dur, function()
			if strokeObj.Parent ~= nil then
				strokeObj.Color = baseStrokeColor
			end
		end)
	end
end

local function refreshAtkComboPips(activeStep: number)
	for idx, pip in atkComboPips do
		local lit = idx <= activeStep
		pip.BackgroundColor3 = if lit then PALETTE.AccentGold else PALETTE.BorderDim
		pip.BackgroundTransparency = if lit then 0.05 else 0.45
	end
end

local function syncDodgeCooldownFromAttribute()
	local endAttr = localPlayer:GetAttribute("DodgeCooldownEnd")
	local nowServer = Workspace:GetServerTimeNow()
	if type(endAttr) == "number" and isFiniteNumber(endAttr) and endAttr > nowServer then
		local rem = endAttr - nowServer
		dodgeCooldownEndServerTime = endAttr
		dodgeCooldownTotalDuration = math.max(1.5, rem)
		dodgeWasCoolingDown = true
	else
		dodgeCooldownEndServerTime = 0
	end
end

local function updateCombatClusterLayout()
	local cluster = combatClusterContainer
	local hudGui = hudScreenGui
	if cluster == nil or hudGui == nil then
		return
	end

	local isTouch = isTouchLayoutPreferred()
	local guiSize = hudGui.AbsoluteSize
	local jumpRightClearance = 0

	if UserInputService.TouchEnabled then
		local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
		local touchGui = if playerGui ~= nil then playerGui:FindFirstChild("TouchGui") else nil
		local controlFrame = if touchGui ~= nil then touchGui:FindFirstChild("TouchControlFrame") else nil
		local jumpBtn = if controlFrame ~= nil then controlFrame:FindFirstChild("JumpButton") else nil
		if jumpBtn ~= nil and jumpBtn:IsA("GuiObject") and jumpBtn.Visible and guiSize.X > 200 then
			local guiRight = hudGui.AbsolutePosition.X + guiSize.X
			jumpRightClearance = math.max(0, math.round(guiRight - jumpBtn.AbsolutePosition.X) + 12)
		elseif isTouch then
			local minAxis = math.min(guiSize.X, guiSize.Y)
			jumpRightClearance = if minAxis > 500 then 180 else 104
		end
	end

	if lastLayoutTouchState == isTouch and lastJumpRightClearance == jumpRightClearance then
		return
	end
	lastLayoutTouchState = isTouch
	lastJumpRightClearance = jumpRightClearance

	local atkDiameter = if isTouch then 84 else 62
	local dodgeDiameter = if isTouch then 58 else 50
	local rightMargin = if isTouch then math.max(20, jumpRightClearance) else 22
	local bottomMargin = if isTouch then 18 else 16

	cluster.Size = UDim2.fromOffset(atkDiameter + dodgeDiameter + 18, atkDiameter + dodgeDiameter + 12)
	cluster.Position = UDim2.new(1, -rightMargin, 1, -bottomMargin)

	if atkButton ~= nil then
		atkButton.Size = UDim2.fromOffset(atkDiameter, atkDiameter)
		atkButton.Position = UDim2.new(1, 0, 1, 0)
	end
	if dodgeButton ~= nil then
		dodgeButton.Size = UDim2.fromOffset(dodgeDiameter, dodgeDiameter)
		-- Ergonomic thumb arc: DODGE tucked cleanly to the upper-left of ATK.
		dodgeButton.Position = if isTouch
			then UDim2.new(1, -(atkDiameter - 6), 1, -(atkDiameter - 10))
			else UDim2.new(1, -(atkDiameter + 10), 1, -4)
	end
	if atkKeyHintBadge ~= nil then
		atkKeyHintBadge.Visible = not isTouch
	end
	if dodgeKeyHintBadge ~= nil then
		dodgeKeyHintBadge.Visible = not isTouch
	end
end

local function showFeedbackNotice(message: string, accentColor: Color3)
	local banner = feedbackBannerLabel
	if banner == nil then
		return
	end

	feedbackToken += 1
	local myToken = feedbackToken
	banner.Text = message
	banner.TextColor3 = accentColor
	banner.TextTransparency = 0.05
	banner.Visible = true

	task.delay(0.85, function()
		if feedbackToken ~= myToken or banner.Parent == nil then
			return
		end
		local fade = TweenService:Create(
			banner,
			TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ TextTransparency = 1 }
		)
		fade:Play()
		fade.Completed:Connect(function()
			if feedbackToken == myToken then
				banner.Visible = false
			end
		end)
	end)
end

local function pulseSlotFeedback(card: SlotCard, flashColor: Color3, isRejected: boolean)
	local feedbackDuration = Config.UI.SkillFeedbackSeconds
	card.FlashOverlay.BackgroundColor3 = flashColor
	card.FlashOverlay.BackgroundTransparency = if isRejected then 0.58 else 0.7

	TweenService:Create(
		card.FlashOverlay,
		TweenInfo.new(feedbackDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 1 }
	):Play()

	local targetScale = if isRejected then 0.94 else 0.96
	card.Scale.Scale = targetScale
	TweenService:Create(
		card.Scale,
		TweenInfo.new(feedbackDuration, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1 }
	):Play()

	if isRejected then
		card.OuterStroke.Color = flashColor
		card.OuterStroke.Transparency = 0.05
		task.delay(feedbackDuration, function()
			if card.Button.Parent ~= nil and currentAimingSlot ~= card.SlotIndex then
				card.OuterStroke.Color = if card.IsCorrupted
					then PALETTE.AccentDanger
					elseif card.IsInstalled then card.BaseRarityColor
					else PALETTE.BorderDim
				card.OuterStroke.Transparency = if card.IsInstalled then 0.2 else 0.45
			end
		end)
	end
end

local function refreshAimingSlotVisuals()
	for slotIndex = 1, Config.CTSlots do
		local card = slotCards[slotIndex]
		if card ~= nil then
			if currentAimingSlot == slotIndex then
				card.OuterStroke.Color = if currentAimCancelling then PALETTE.AccentDanger else PALETTE.AccentGold
				card.OuterStroke.Thickness = 2.4
				card.OuterStroke.Transparency = 0.02
				card.Scale.Scale = 1.06
			else
				card.OuterStroke.Color = if card.IsCorrupted
					then PALETTE.AccentDanger
					elseif card.IsInstalled then card.BaseRarityColor
					else PALETTE.BorderDim
				card.OuterStroke.Thickness = 1.5
				card.OuterStroke.Transparency = if card.IsInstalled then 0.2 else 0.45
				if card.Scale.Scale > 1.01 then
					card.Scale.Scale = 1
				end
			end
		end
	end
end

local function clearAnalogDragUI()
	activeAnalogDrag = nil
	if analogPadFrame ~= nil then
		analogPadFrame.Visible = false
	end
	if analogStemFrame ~= nil then
		analogStemFrame.Visible = false
	end
	if analogCancelButton ~= nil then
		analogCancelButton.Visible = false
	end
	if analogCancelScale ~= nil then
		analogCancelScale.Scale = 1
	end
end

local function computeSlotButtonCenterLocal(slotIndex: number): Vector2?
	local card = slotCards[slotIndex]
	local hudGui = hudScreenGui
	if card == nil then
		return nil
	end
	local guiOrigin = if hudGui ~= nil then hudGui.AbsolutePosition else Vector2.zero
	local absPos = card.Button.AbsolutePosition
	local absSize = card.Button.AbsoluteSize
	return (absPos - guiOrigin) + (absSize * 0.5)
end

local function updateCancelZonePosition()
	local cancelFrame = analogCancelButton
	local barDock = actionBarContainer
	local hudGui = hudScreenGui
	if cancelFrame == nil or barDock == nil or hudGui == nil then
		return
	end

	local guiSize = hudGui.AbsoluteSize
	local barWidth = barDock.AbsoluteSize.X
	local barHeight = barDock.AbsoluteSize.Y
	local isTouch = isTouchLayoutPreferred()
	local barBottomOffset = if isTouch then -18 else -14

	-- Place Cancel [X] to the upper-right of the Skill Card bar (MOBA layout) so straight-up forward aiming never collides with Cancel.
	local desiredCenterX = (guiSize.X * 0.5) + (barWidth * 0.5) + 54
	local clampedCenterX = if guiSize.X > 120
		then math.clamp(desiredCenterX, 46, guiSize.X - 46)
		else desiredCenterX
	local centerOffsetFromMiddle = math.round(clampedCenterX - (guiSize.X * 0.5))
	local bottomYOffset = barBottomOffset - barHeight - 24

	cancelFrame.Position = UDim2.new(0.5, centerOffsetFromMiddle, 1, bottomYOffset)
end

local function isPointInsideCancelButton(screenPos: Vector2): boolean
	local cancelFrame = analogCancelButton
	if cancelFrame == nil or not cancelFrame.Visible then
		return false
	end
	local absPos = cancelFrame.AbsolutePosition
	local absSize = cancelFrame.AbsoluteSize
	local center = absPos + (absSize * 0.5)
	local hitRadius = (math.max(absSize.X, absSize.Y) * 0.5) + CANCEL_HIT_PADDING
	return (screenPos - center).Magnitude <= hitRadius
end

local function resolveSlotAnalogAccentColor(slotIndex: number): Color3
	local snapshot = currentSnapshot
	if snapshot ~= nil then
		local ctUuid = snapshot.Loadout.CT[tostring(slotIndex)]
		if type(ctUuid) == "string" and ctUuid ~= "" then
			local item = snapshot.Items[ctUuid]
			if item ~= nil then
				local elemVis = ItemCatalog.GetElementVisual(item.Element)
				return elemVis.Color:Lerp(PALETTE.AccentGold, 0.3)
			end
		end
	end
	return PALETTE.AccentGold
end

local function updateAnalogDragVisualsAndAim(drag: ActiveAnalogDrag)
	local pad = analogPadFrame
	local buttonCenter = computeSlotButtonCenterLocal(drag.SlotIndex)
	if pad ~= nil and buttonCenter ~= nil then
		pad.Position = UDim2.fromOffset(math.round(buttonCenter.X), math.round(buttonCenter.Y))
	end

	local delta = drag.CurrentPos - drag.PressOriginPos
	local dragMag = delta.Magnitude
	if dragMag >= ANALOG_DEADZONE_PX then
		drag.HasDragged = true
	end

	local clampedDelta = if dragMag > ANALOG_DRAG_RADIUS
		then (delta.Unit * ANALOG_DRAG_RADIUS)
		else delta

	local overCancel = isPointInsideCancelButton(drag.CurrentPos)
	drag.IsOverCancel = overCancel

	local activeColor = if overCancel then PALETTE.AccentDanger else drag.AccentColor

	if analogKnobFrame ~= nil then
		analogKnobFrame.Position = UDim2.new(0.5, math.round(clampedDelta.X), 0.5, math.round(clampedDelta.Y))
		analogKnobFrame.BackgroundColor3 = activeColor
	end
	if analogKnobStroke ~= nil then
		analogKnobStroke.Color = if overCancel then PALETTE.TextPrimary else PALETTE.AccentCream
	end
	if analogPadStroke ~= nil then
		analogPadStroke.Color = activeColor
		analogPadStroke.Transparency = if overCancel then 0.04 else 0.14
	end
	if analogDeadzoneStroke ~= nil then
		analogDeadzoneStroke.Color = activeColor
	end
	if analogStemFrame ~= nil then
		local clampedLen = clampedDelta.Magnitude
		if clampedLen > 6 then
			local angleDeg = math.deg(math.atan2(clampedDelta.Y, clampedDelta.X))
			analogStemFrame.Size = UDim2.fromOffset(math.round(clampedLen), 3)
			analogStemFrame.Rotation = angleDeg
			analogStemFrame.BackgroundColor3 = activeColor
			analogStemFrame.Visible = true
		else
			analogStemFrame.Visible = false
		end
	end

	if analogCancelButton ~= nil and analogCancelStroke ~= nil and analogCancelIconLabel ~= nil then
		analogCancelButton.BackgroundColor3 = if overCancel
			then Color3.fromHex("#631A27")
			else Color3.fromHex("#2B1C20")
		analogCancelButton.BackgroundTransparency = if overCancel then 0.02 else 0.14
		analogCancelStroke.Color = if overCancel then PALETTE.TextPrimary else PALETTE.AccentDanger
		analogCancelStroke.Thickness = if overCancel then 2.4 else 1.6
		analogCancelIconLabel.TextColor3 = if overCancel then PALETTE.TextPrimary else PALETTE.AccentDanger
		if analogCancelCaptionLabel ~= nil then
			analogCancelCaptionLabel.TextColor3 = if overCancel then PALETTE.TextPrimary else PALETTE.AccentDanger
		end
		if analogCancelScale ~= nil then
			analogCancelScale.Scale = if overCancel then 1.12 else 1
		end
	end

	local targetPos, resolvedWorldDir = InputController:ComputeAnalogDragTargetPosition(
		delta,
		ANALOG_DRAG_RADIUS,
		ANALOG_DEADZONE_PX,
		drag.Profile,
		drag.HasDragged,
		drag.LastWorldDir
	)
	if resolvedWorldDir ~= nil then
		drag.LastWorldDir = resolvedWorldDir
	end
	InputController:UpdateAnalogAim(targetPos, overCancel)
end

local function beginAnalogDragOnSlot(slotIndex: number, inputObject: InputObject)
	local inputType = inputObject.UserInputType
	if inputType ~= Enum.UserInputType.Touch and inputType ~= Enum.UserInputType.MouseButton1 then
		return
	end
	if activeAnalogDrag ~= nil then
		clearAnalogDragUI()
		InputController:CancelAim()
	end

	local ok, profile = InputController:BeginAnalogAim(slotIndex)
	if not ok or profile == nil then
		return
	end

	local startPos = Vector2.new(inputObject.Position.X, inputObject.Position.Y)
	local drag: ActiveAnalogDrag = {
		SlotIndex = slotIndex,
		InputType = inputType,
		TouchInputObject = if inputType == Enum.UserInputType.Touch then inputObject else nil,
		PressOriginPos = startPos,
		CurrentPos = startPos,
		Profile = profile,
		AccentColor = resolveSlotAnalogAccentColor(slotIndex),
		HasDragged = false,
		LastWorldDir = nil,
		IsOverCancel = false,
	}
	activeAnalogDrag = drag

	updateCancelZonePosition()

	local pad = analogPadFrame
	if pad ~= nil then
		local centerLocal = computeSlotButtonCenterLocal(slotIndex) or startPos
		pad.Position = UDim2.fromOffset(math.round(centerLocal.X), math.round(centerLocal.Y))
		pad.Visible = true
	end
	if analogCancelButton ~= nil then
		analogCancelButton.Visible = true
	end

	updateAnalogDragVisualsAndAim(drag)
end

local function syncSlotCooldownFromAttribute(slotIndex: number)
	local card = slotCards[slotIndex]
	if card == nil then
		return
	end

	local cooldownEndAttr = localPlayer:GetAttribute(`CTCooldownEnd_{slotIndex}`)
	local nowServer = Workspace:GetServerTimeNow()

	if type(cooldownEndAttr) == "number" and isFiniteNumber(cooldownEndAttr) and cooldownEndAttr > nowServer then
		local remaining = cooldownEndAttr - nowServer
		local catalogBase = if card.BoundItemId ~= nil then ItemCatalog.GetBaseCooldown(card.BoundItemId) else nil
		local totalDuration = math.max(remaining, catalogBase or remaining)

		card.CooldownStartServerTime = nowServer
		card.CooldownEndServerTime = cooldownEndAttr
		card.CooldownTotalDuration = math.max(0.1, totalDuration)
		card.WasCoolingDown = true
	else
		card.CooldownEndServerTime = 0
	end
end

local function renderSlotCardFromSnapshot(slotIndex: number)
	local card = slotCards[slotIndex]
	if card == nil then
		return
	end

	local snapshot = currentSnapshot
	local ctUuid: string? = if snapshot ~= nil then snapshot.Loadout.CT[tostring(slotIndex)] else nil
	local item: ItemInstance? = if snapshot ~= nil and ctUuid ~= nil and ctUuid ~= "" then snapshot.Items[ctUuid] else nil

	if item == nil or item.Pillar ~= "CT" then
		card.BoundUuid = nil
		card.BoundItemId = nil
		card.IsInstalled = false
		card.IsCorrupted = false
		card.BaseRarityColor = PALETTE.BorderDim

		card.Button.BackgroundColor3 = PALETTE.SurfaceSlotEmpty
		card.OuterStroke.Color = PALETTE.BorderDim
		card.OuterStroke.Transparency = 0.45
		card.TopRarityBar.BackgroundColor3 = PALETTE.BorderDim
		applyRarityGradientOrClear(card.TopRarityBar, nil)

		card.ElementEmblemFrame.BackgroundColor3 = PALETTE.SurfaceBadge
		card.ElementEmblemStroke.Color = PALETTE.BorderDim
		card.ElementGlyphLabel.Text = "--"
		card.ElementGlyphLabel.TextColor3 = PALETTE.TextMuted

		card.ElementTagLabel.Text = "EMPTY CARD"
		card.ElementTagLabel.TextColor3 = PALETTE.TextMuted
		card.SkillNameLabel.Text = "Bind at Pod"
		card.SkillNameLabel.TextColor3 = PALETTE.TextMuted
		card.DeliveryBadgeLabel.Text = ""
		card.StateNoticeLabel.Visible = false

		card.KeybindLabel.TextColor3 = PALETTE.TextMuted
		return
	end

	local rarityVisual = ItemCatalog.GetRarityVisual(item.Rarity)
	local elementVisual = ItemCatalog.GetElementVisual(item.Element)
	local catalogEntry = ItemCatalog.GetEntry(item.Id)
	local isCorrupted = item.Integrity <= 0

	card.BoundUuid = item.Uuid
	card.BoundItemId = item.Id
	card.IsInstalled = true
	card.IsCorrupted = isCorrupted
	card.BaseRarityColor = rarityVisual.Color

	card.Button.BackgroundColor3 = PALETTE.SurfaceSlot
	card.OuterStroke.Color = if isCorrupted then PALETTE.AccentDanger else rarityVisual.Color
	card.OuterStroke.Transparency = 0.2
	card.TopRarityBar.BackgroundColor3 = rarityVisual.Color
	applyRarityGradientOrClear(card.TopRarityBar, item.Rarity)

	card.ElementEmblemFrame.BackgroundColor3 = PALETTE.SurfaceBadge
	card.ElementEmblemStroke.Color = elementVisual.Color
	card.ElementGlyphLabel.Text = elementVisual.Glyph
	card.ElementGlyphLabel.TextColor3 = elementVisual.AccentColor

	card.ElementTagLabel.Text = elementVisual.Label
	card.ElementTagLabel.TextColor3 = elementVisual.Color

	card.SkillNameLabel.Text = ItemCatalog.GetShortDisplayName(item.Id)
	card.SkillNameLabel.TextColor3 = if isCorrupted then PALETTE.AccentDanger else PALETTE.AccentCream

	local deliveryText = if catalogEntry ~= nil and catalogEntry.Delivery ~= nil then catalogEntry.Delivery else "CARD"
	card.DeliveryBadgeLabel.Text = deliveryText
	card.DeliveryBadgeLabel.TextColor3 = PALETTE.AccentSilver

	if isCorrupted then
		card.StateNoticeLabel.Text = "CORRUPTED"
		card.StateNoticeLabel.TextColor3 = PALETTE.AccentDanger
		card.StateNoticeLabel.Visible = true
	else
		card.StateNoticeLabel.Visible = false
	end

	card.KeybindLabel.TextColor3 = PALETTE.AccentGold
	syncSlotCooldownFromAttribute(slotIndex)
end

local function renderAllSlots()
	for slotIndex = 1, Config.CTSlots do
		renderSlotCardFromSnapshot(slotIndex)
	end
end

local function resolveStatusKeyAndPreset(statusName: string): (string, StatusVisualPreset)
	local preset = STATUS_PRESETS[statusName]
	if preset ~= nil then
		-- Consolidate Duststorm + DuststormBlind into a single clean HUD badge while extending blind timer.
		if preset.TriggersDuststormBlind then
			return Enums.Reaction.Duststorm, preset
		end
		return statusName, preset
	end

	return statusName, {
		DisplayName = string.upper(statusName),
		Color = PALETTE.AccentWarning,
		TriggersDuststormBlind = false,
	}
end

local function createOrRefreshStatusPill(statusName: string, duration: number)
	local container = statusRowContainer
	if container == nil then
		return
	end

	local cappedDuration = math.clamp(duration, 0.1, Config.Combat.MaxCCDurationSeconds)
	local statusKey, preset = resolveStatusKeyAndPreset(statusName)
	local now = os.clock()
	local expiresAt = now + cappedDuration

	if preset.TriggersDuststormBlind then
		duststormBlindUntil = math.max(duststormBlindUntil, expiresAt)
	end

	local existing = activeStatuses[statusKey]
	if existing ~= nil then
		existing.StartedAt = now
		existing.ExpiresAt = math.max(existing.ExpiresAt, expiresAt)
		existing.TotalDuration = math.max(0.1, existing.ExpiresAt - now)
		existing.TitleLabel.Text = preset.DisplayName
		existing.TitleLabel.TextColor3 = preset.Color
		existing.PillStroke.Color = preset.Color
		existing.ProgressFill.BackgroundColor3 = preset.Color
		return
	end

	local pill = Instance.new("Frame")
	pill.Name = `Status_{statusKey}`
	pill.BackgroundColor3 = PALETTE.SurfacePrimary
	pill.BackgroundTransparency = 0.12
	pill.Size = UDim2.new(0, 148, 0, 28)
	pill.Parent = container
	addCorner(pill, 6)

	local stroke = addStroke(pill, preset.Color, 1.2, 0.2)

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.Position = UDim2.new(0, 9, 0, 3)
	titleLabel.Size = UDim2.new(1, -48, 0, 16)
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextSize = 11
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.TextColor3 = preset.Color
	titleLabel.Text = preset.DisplayName
	titleLabel.Parent = pill

	local timeLabel = Instance.new("TextLabel")
	timeLabel.BackgroundTransparency = 1
	timeLabel.AnchorPoint = Vector2.new(1, 0)
	timeLabel.Position = UDim2.new(1, -8, 0, 3)
	timeLabel.Size = UDim2.new(0, 36, 0, 16)
	timeLabel.Font = Enum.Font.GothamSemibold
	timeLabel.TextSize = 11
	timeLabel.TextXAlignment = Enum.TextXAlignment.Right
	timeLabel.TextColor3 = PALETTE.TextPrimary
	timeLabel.Text = string.format("%.1fs", cappedDuration)
	timeLabel.Parent = pill

	local progressTrack = Instance.new("Frame")
	progressTrack.Name = "ProgressTrack"
	progressTrack.BorderSizePixel = 0
	progressTrack.BackgroundColor3 = PALETTE.BorderDim
	progressTrack.BackgroundTransparency = 0.4
	progressTrack.Position = UDim2.new(0, 8, 1, -6)
	progressTrack.Size = UDim2.new(1, -16, 0, 3)
	progressTrack.Parent = pill
	addCorner(progressTrack, 2)

	local progressFill = Instance.new("Frame")
	progressFill.Name = "ProgressFill"
	progressFill.BorderSizePixel = 0
	progressFill.BackgroundColor3 = preset.Color
	progressFill.Size = UDim2.new(1, 0, 1, 0)
	progressFill.Parent = progressTrack
	addCorner(progressFill, 2)

	local pillScale = Instance.new("UIScale")
	pillScale.Scale = 0.9
	pillScale.Parent = pill
	TweenService:Create(
		pillScale,
		TweenInfo.new(Config.UI.StatusFadeInSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1 }
	):Play()

	activeStatuses[statusKey] = {
		StatusKey = statusKey,
		DisplayName = preset.DisplayName,
		Color = preset.Color,
		StartedAt = now,
		ExpiresAt = expiresAt,
		TotalDuration = cappedDuration,
		PillFrame = pill,
		TitleLabel = titleLabel,
		TimeLabel = timeLabel,
		ProgressFill = progressFill,
		PillStroke = stroke,
	}
end

local function clearAllStatuses()
	for key, entry in activeStatuses do
		if entry.PillFrame.Parent ~= nil then
			entry.PillFrame:Destroy()
		end
		activeStatuses[key] = nil
	end
	duststormBlindUntil = 0
end

local function ensureDuststormLightingEffects(): (BlurEffect, ColorCorrectionEffect)
	local blur = duststormBlurEffect
	if blur == nil or blur.Parent ~= Lighting then
		local existingBlur = Lighting:FindFirstChild("AetherDuststormBlur")
		if existingBlur ~= nil and existingBlur:IsA("BlurEffect") then
			blur = existingBlur
		else
			local created = Instance.new("BlurEffect")
			created.Name = "AetherDuststormBlur"
			created.Size = 0
			created.Enabled = false
			created.Parent = Lighting
			blur = created
		end
		duststormBlurEffect = blur
	end

	local cc = duststormColorEffect
	if cc == nil or cc.Parent ~= Lighting then
		local existingCc = Lighting:FindFirstChild("AetherDuststormTint")
		if existingCc ~= nil and existingCc:IsA("ColorCorrectionEffect") then
			cc = existingCc
		else
			local created = Instance.new("ColorCorrectionEffect")
			created.Name = "AetherDuststormTint"
			created.Brightness = 0
			created.Contrast = 0
			created.Saturation = 0
			created.TintColor = Color3.new(1, 1, 1)
			created.Enabled = false
			created.Parent = Lighting
			cc = created
		end
		duststormColorEffect = cc
	end

	return blur :: BlurEffect, cc :: ColorCorrectionEffect
end

local function updateDuststormOverlayStep(dt: number, now: number)
	local root = duststormRootFrame
	local haze = duststormHazeLayer
	local warnLbl = duststormWarningLabel
	if root == nil or haze == nil or warnLbl == nil then
		return
	end

	local isBlindActive = now < duststormBlindUntil
	local targetAlpha = if isBlindActive then 1 else 0
	local fadeRate = if isBlindActive
		then (1 / math.max(0.05, Config.UI.StatusFadeInSeconds))
		else (1 / math.max(0.05, Config.UI.StatusFadeOutSeconds))

	if duststormVisualAlpha < targetAlpha then
		duststormVisualAlpha = math.min(targetAlpha, duststormVisualAlpha + (dt * fadeRate))
	elseif duststormVisualAlpha > targetAlpha then
		duststormVisualAlpha = math.max(targetAlpha, duststormVisualAlpha - (dt * fadeRate))
	end

	local blur, cc = ensureDuststormLightingEffects()

	if duststormVisualAlpha <= 0.005 then
		root.Visible = false
		if blur.Enabled then
			blur.Size = 0
			blur.Enabled = false
		end
		if cc.Enabled then
			cc.Brightness = 0
			cc.Contrast = 0
			cc.Saturation = 0
			cc.TintColor = Color3.new(1, 1, 1)
			cc.Enabled = false
		end
		return
	end

	root.Visible = true
	-- Subtle ambient sand pulse while blinded.
	local pulse = 0.5 + (0.5 * math.sin(now * 5.2))
	local effectiveAlpha = duststormVisualAlpha

	haze.BackgroundTransparency = 1 - (0.52 * effectiveAlpha) - (0.06 * pulse * effectiveAlpha)
	for _, edge in duststormEdgeFrames do
		edge.BackgroundTransparency = 1 - (0.84 * effectiveAlpha)
	end

	local remaining = math.max(0, duststormBlindUntil - now)
	warnLbl.Text = string.format("DUSTSTORM  •  VISION OBSCURED (%.1fs)", remaining)
	warnLbl.TextTransparency = 1 - (0.92 * effectiveAlpha)

	blur.Enabled = true
	blur.Size = 14 * effectiveAlpha

	cc.Enabled = true
	cc.Brightness = -0.14 * effectiveAlpha
	cc.Contrast = -0.12 * effectiveAlpha
	cc.Saturation = -0.35 * effectiveAlpha
	cc.TintColor = Color3.new(1, 1, 1):Lerp(Color3.fromHex("#C8A374"), 0.55 * effectiveAlpha)
end

local function updateCooldownsAndStatusesStep(dt: number)
	local nowClock = os.clock()
	local nowServer = Workspace:GetServerTimeNow()

	-- Hide skill bar & mobile reticle cleanly whenever the full-screen Inventory modal is open.
	local invOpen = if inventoryUI ~= nil then inventoryUI:IsOpen() else false
	if actionBarContainer ~= nil then
		actionBarContainer.Visible = not invOpen
	end
	if combatClusterContainer ~= nil then
		combatClusterContainer.Visible = not invOpen
		if not invOpen then
			updateCombatClusterLayout()
		end
	end
	if statusRowContainer ~= nil then
		statusRowContainer.Visible = not invOpen
	end
	if mobileCrosshairFrame ~= nil then
		local showReticle = (not invOpen)
			and (isTouchLayoutPreferred() or UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter)
		mobileCrosshairFrame.Visible = showReticle
	end

	-- Keep MOBA Hold-and-Drag analog ground aim synced every frame while the player moves or rotates camera.
	local drag = activeAnalogDrag
	if drag ~= nil then
		if invOpen or not InputController:IsAiming() then
			clearAnalogDragUI()
		else
			updateAnalogDragVisualsAndAim(drag)
		end
	end

	-- Smooth per-frame cooldown sweep across all CT slots.
	for slotIndex = 1, Config.CTSlots do
		local card = slotCards[slotIndex]
		if card ~= nil then
			local remaining = math.max(0, card.CooldownEndServerTime - nowServer)
			if remaining > 0.02 then
				local ratio = math.clamp(remaining / math.max(0.1, card.CooldownTotalDuration), 0, 1)
				card.CooldownVeil.Visible = true
				card.CooldownSweepFill.Size = UDim2.new(1, 0, ratio, 0)
				if remaining >= 10 then
					card.CooldownTimeLabel.Text = string.format("%ds", math.ceil(remaining))
				else
					card.CooldownTimeLabel.Text = string.format("%.1f", remaining)
				end
				card.WasCoolingDown = true
			else
				if card.CooldownVeil.Visible then
					card.CooldownVeil.Visible = false
				end
				if card.WasCoolingDown then
					card.WasCoolingDown = false
					if card.IsInstalled and not card.IsCorrupted then
						pulseSlotFeedback(card, card.BaseRarityColor, false)
					end
				end
			end
		end
	end

	-- Smooth Dodge cooldown sweep on the DODGE button.
	if dodgeCooldownVeil ~= nil and dodgeCooldownSweepFill ~= nil and dodgeCooldownTimeLabel ~= nil then
		local dodgeRem = math.max(0, dodgeCooldownEndServerTime - nowServer)
		if dodgeRem > 0.02 then
			local ratio = math.clamp(dodgeRem / math.max(0.1, dodgeCooldownTotalDuration), 0, 1)
			dodgeCooldownVeil.Visible = true
			dodgeCooldownSweepFill.Size = UDim2.new(1, 0, ratio, 0)
			dodgeCooldownTimeLabel.Text = string.format("%.1f", dodgeRem)
			dodgeWasCoolingDown = true
		else
			if dodgeCooldownVeil.Visible then
				dodgeCooldownVeil.Visible = false
			end
			if dodgeWasCoolingDown then
				dodgeWasCoolingDown = false
				pulseActionControl(dodgeScale, dodgeFlashOverlay, dodgeStroke, PALETTE.AccentSilver, PALETTE.AccentGold, false)
			end
		end
	end

	-- Update active status badges and remove expired ones.
	for key, entry in activeStatuses do
		local remaining = entry.ExpiresAt - nowClock
		if remaining <= 0 then
			if entry.PillFrame.Parent ~= nil then
				entry.PillFrame:Destroy()
			end
			activeStatuses[key] = nil
		else
			local ratio = math.clamp(remaining / math.max(0.1, entry.TotalDuration), 0, 1)
			entry.TimeLabel.Text = string.format("%.1fs", remaining)
			entry.ProgressFill.Size = UDim2.new(ratio, 0, 1, 0)
		end
	end

	updateDuststormOverlayStep(dt, nowClock)
end

local function createVignetteEdge(
	parent: Instance,
	name: string,
	anchorPoint: Vector2,
	position: UDim2,
	size: UDim2,
	rotation: number
): Frame
	local edge = Instance.new("Frame")
	edge.Name = name
	edge.BorderSizePixel = 0
	edge.AnchorPoint = anchorPoint
	edge.Position = position
	edge.Size = size
	edge.BackgroundColor3 = PALETTE.DuststormDeep
	edge.BackgroundTransparency = 1
	edge.Parent = parent

	local grad = Instance.new("UIGradient")
	grad.Rotation = rotation
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.55, 0.45),
		NumberSequenceKeypoint.new(1, 1),
	})
	grad.Parent = edge

	return edge
end

local function createSlotCard(parent: Instance, slotIndex: number, isTouchMode: boolean): SlotCard
	local slotWidth = if isTouchMode then 92 else 86
	local slotHeight = if isTouchMode then 116 else 108

	local button = Instance.new("TextButton")
	button.Name = `CTSlot_{slotIndex}`
	button.LayoutOrder = slotIndex
	button.AutoButtonColor = false
	button.Text = ""
	button.BackgroundColor3 = PALETTE.SurfaceSlotEmpty
	button.BackgroundTransparency = 0.03
	button.Size = UDim2.new(0, slotWidth, 0, slotHeight)
	button.Active = true
	button.Parent = parent
	addCorner(button, 7)

	local scale = Instance.new("UIScale")
	scale.Scale = 1
	scale.Parent = button

	local outerStroke = addStroke(button, PALETTE.BorderDim, 1.5, 0.35)

	-- Printed Greed Island inner card border.
	local innerCardFrame = Instance.new("Frame")
	innerCardFrame.Name = "InnerCardFrame"
	innerCardFrame.BackgroundTransparency = 1
	innerCardFrame.Position = UDim2.new(0, 4, 0, 4)
	innerCardFrame.Size = UDim2.new(1, -8, 1, -8)
	innerCardFrame.ZIndex = 2
	innerCardFrame.Parent = button
	addCorner(innerCardFrame, 5)
	addStroke(innerCardFrame, PALETTE.AccentSilver, 1, 0.62)

	local topRarityBar = Instance.new("Frame")
	topRarityBar.Name = "TopRarityBar"
	topRarityBar.BorderSizePixel = 0
	topRarityBar.BackgroundColor3 = PALETTE.BorderDim
	topRarityBar.Position = UDim2.new(0, 8, 0, 4)
	topRarityBar.Size = UDim2.new(1, -16, 0, 3)
	topRarityBar.ZIndex = 3
	topRarityBar.Parent = button
	addCorner(topRarityBar, 2)

	-- Card number stamp badge (top-left: 1 / 2 / 3).
	local keybindBadge = Instance.new("Frame")
	keybindBadge.Name = "KeybindBadge"
	keybindBadge.BackgroundColor3 = PALETTE.SurfaceNamePlate
	keybindBadge.BackgroundTransparency = 0.06
	keybindBadge.Position = UDim2.new(0, 7, 0, 9)
	keybindBadge.Size = UDim2.new(0, 20, 0, 16)
	keybindBadge.ZIndex = 3
	keybindBadge.Parent = button
	addCorner(keybindBadge, 4)
	addStroke(keybindBadge, PALETTE.AccentGold, 1, 0.45)

	local keybindLabel = Instance.new("TextLabel")
	keybindLabel.BackgroundTransparency = 1
	keybindLabel.Size = UDim2.new(1, 0, 1, 0)
	keybindLabel.Font = Enum.Font.GothamBold
	keybindLabel.TextSize = 10
	keybindLabel.TextColor3 = PALETTE.TextMuted
	keybindLabel.Text = tostring(slotIndex)
	keybindLabel.ZIndex = 4
	keybindLabel.Parent = keybindBadge

	-- Card class / delivery tag (top-right: PROJ / AOE).
	local deliveryLabel = Instance.new("TextLabel")
	deliveryLabel.Name = "DeliveryTag"
	deliveryLabel.BackgroundTransparency = 1
	deliveryLabel.AnchorPoint = Vector2.new(1, 0)
	deliveryLabel.Position = UDim2.new(1, -8, 0, 10)
	deliveryLabel.Size = UDim2.new(0, 42, 0, 14)
	deliveryLabel.Font = Enum.Font.GothamSemibold
	deliveryLabel.TextSize = 9
	deliveryLabel.TextXAlignment = Enum.TextXAlignment.Right
	deliveryLabel.TextColor3 = PALETTE.AccentSilver
	deliveryLabel.Text = ""
	deliveryLabel.ZIndex = 3
	deliveryLabel.Parent = button

	-- Center Card Art Box (framed elemental illustration window).
	local emblemFrame = Instance.new("Frame")
	emblemFrame.Name = "ElementEmblem"
	emblemFrame.AnchorPoint = Vector2.new(0.5, 0)
	emblemFrame.Position = UDim2.new(0.5, 0, 0, 28)
	emblemFrame.Size = UDim2.new(1, -16, 0, 38)
	emblemFrame.BackgroundColor3 = PALETTE.SurfaceBadge
	emblemFrame.BackgroundTransparency = 0.06
	emblemFrame.ZIndex = 2
	emblemFrame.Parent = button
	addCorner(emblemFrame, 4)
	local emblemStroke = addStroke(emblemFrame, PALETTE.BorderDim, 1.1, 0.25)

	local glyphLabel = Instance.new("TextLabel")
	glyphLabel.BackgroundTransparency = 1
	glyphLabel.Position = UDim2.new(0, 0, 0, 2)
	glyphLabel.Size = UDim2.new(1, 0, 0, 20)
	glyphLabel.Font = Enum.Font.GothamBlack
	glyphLabel.TextSize = 13
	glyphLabel.TextColor3 = PALETTE.TextMuted
	glyphLabel.Text = "--"
	glyphLabel.ZIndex = 3
	glyphLabel.Parent = emblemFrame

	-- Element subtitle inside bottom of art window (PYRO / TERRA / AERO).
	local elementTagLabel = Instance.new("TextLabel")
	elementTagLabel.Name = "ElementLabel"
	elementTagLabel.BackgroundTransparency = 1
	elementTagLabel.Position = UDim2.new(0, 4, 1, -15)
	elementTagLabel.Size = UDim2.new(1, -8, 0, 13)
	elementTagLabel.Font = Enum.Font.GothamBold
	elementTagLabel.TextSize = 9
	elementTagLabel.TextColor3 = PALETTE.TextMuted
	elementTagLabel.Text = "EMPTY CARD"
	elementTagLabel.ZIndex = 3
	elementTagLabel.Parent = emblemFrame

	-- Bottom Card Name Plate (Flame / Stone Wall / Gale Dash).
	local namePlate = Instance.new("Frame")
	namePlate.Name = "CardNamePlate"
	namePlate.AnchorPoint = Vector2.new(0.5, 1)
	namePlate.Position = UDim2.new(0.5, 0, 1, -7)
	namePlate.Size = UDim2.new(1, -14, 0, 24)
	namePlate.BackgroundColor3 = PALETTE.SurfaceNamePlate
	namePlate.BackgroundTransparency = 0.1
	namePlate.BorderSizePixel = 0
	namePlate.ZIndex = 2
	namePlate.Parent = button
	addCorner(namePlate, 4)
	addStroke(namePlate, PALETTE.BorderDim, 1, 0.5)

	local skillNameLabel = Instance.new("TextLabel")
	skillNameLabel.Name = "SkillNameLabel"
	skillNameLabel.BackgroundTransparency = 1
	skillNameLabel.Position = UDim2.new(0, 4, 0, 0)
	skillNameLabel.Size = UDim2.new(1, -8, 1, 0)
	skillNameLabel.Font = Enum.Font.GothamBold
	skillNameLabel.TextSize = 11
	skillNameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	skillNameLabel.TextColor3 = PALETTE.TextMuted
	skillNameLabel.Text = "Bind at Pod"
	skillNameLabel.ZIndex = 3
	skillNameLabel.Parent = namePlate

	local stateNoticeLabel = Instance.new("TextLabel")
	stateNoticeLabel.Name = "StateNotice"
	stateNoticeLabel.BackgroundColor3 = Color3.fromHex("#36151B")
	stateNoticeLabel.BackgroundTransparency = 0.06
	stateNoticeLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	stateNoticeLabel.Position = UDim2.new(0.5, 0, 0.5, 0)
	stateNoticeLabel.Size = UDim2.new(1, -10, 0, 18)
	stateNoticeLabel.Font = Enum.Font.GothamBold
	stateNoticeLabel.TextSize = 9
	stateNoticeLabel.TextColor3 = PALETTE.AccentDanger
	stateNoticeLabel.Text = "CORRUPTED"
	stateNoticeLabel.Visible = false
	stateNoticeLabel.ZIndex = 6
	stateNoticeLabel.Parent = button
	addCorner(stateNoticeLabel, 4)

	-- Cooldown sweep veil + numeric countdown overlay.
	local cooldownVeil = Instance.new("Frame")
	cooldownVeil.Name = "CooldownVeil"
	cooldownVeil.BackgroundColor3 = Color3.fromHex("#181A20")
	cooldownVeil.BackgroundTransparency = 0.36
	cooldownVeil.Size = UDim2.new(1, 0, 1, 0)
	cooldownVeil.ClipsDescendants = true
	cooldownVeil.Visible = false
	cooldownVeil.ZIndex = 7
	cooldownVeil.Parent = button
	addCorner(cooldownVeil, 7)

	local cooldownSweepFill = Instance.new("Frame")
	cooldownSweepFill.Name = "SweepFill"
	cooldownSweepFill.BorderSizePixel = 0
	cooldownSweepFill.AnchorPoint = Vector2.new(0, 1)
	cooldownSweepFill.Position = UDim2.new(0, 0, 1, 0)
	cooldownSweepFill.Size = UDim2.new(1, 0, 1, 0)
	cooldownSweepFill.BackgroundColor3 = Color3.fromHex("#1D2028")
	cooldownSweepFill.BackgroundTransparency = 0.2
	cooldownSweepFill.ZIndex = 8
	cooldownSweepFill.Parent = cooldownVeil

	local sweepTopLine = Instance.new("Frame")
	sweepTopLine.Name = "SweepEdge"
	sweepTopLine.BorderSizePixel = 0
	sweepTopLine.BackgroundColor3 = PALETTE.AccentGold
	sweepTopLine.BackgroundTransparency = 0.18
	sweepTopLine.Size = UDim2.new(1, 0, 0, 2)
	sweepTopLine.ZIndex = 9
	sweepTopLine.Parent = cooldownSweepFill

	local cooldownTimeLabel = Instance.new("TextLabel")
	cooldownTimeLabel.Name = "CooldownTimer"
	cooldownTimeLabel.BackgroundTransparency = 1
	cooldownTimeLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	cooldownTimeLabel.Position = UDim2.new(0.5, 0, 0.5, 0)
	cooldownTimeLabel.Size = UDim2.new(1, -8, 0, 26)
	cooldownTimeLabel.Font = Enum.Font.GothamBold
	cooldownTimeLabel.TextSize = 18
	cooldownTimeLabel.TextColor3 = PALETTE.AccentCream
	cooldownTimeLabel.TextStrokeTransparency = 0.35
	cooldownTimeLabel.Text = "0.0"
	cooldownTimeLabel.ZIndex = 10
	cooldownTimeLabel.Parent = cooldownVeil

	local flashOverlay = Instance.new("Frame")
	flashOverlay.Name = "FlashOverlay"
	flashOverlay.BorderSizePixel = 0
	flashOverlay.BackgroundColor3 = PALETTE.AccentGold
	flashOverlay.BackgroundTransparency = 1
	flashOverlay.Size = UDim2.new(1, 0, 1, 0)
	flashOverlay.ZIndex = 11
	flashOverlay.Parent = button
	addCorner(flashOverlay, 7)

	local card: SlotCard = {
		SlotIndex = slotIndex,
		Button = button,
		Scale = scale,
		OuterStroke = outerStroke,
		TopRarityBar = topRarityBar,
		ElementEmblemFrame = emblemFrame,
		ElementEmblemStroke = emblemStroke,
		ElementGlyphLabel = glyphLabel,
		ElementTagLabel = elementTagLabel,
		SkillNameLabel = skillNameLabel,
		KeybindBadge = keybindBadge,
		KeybindLabel = keybindLabel,
		DeliveryBadgeLabel = deliveryLabel,
		StateNoticeLabel = stateNoticeLabel,
		CooldownVeil = cooldownVeil,
		CooldownSweepFill = cooldownSweepFill,
		CooldownTimeLabel = cooldownTimeLabel,
		FlashOverlay = flashOverlay,
		BoundUuid = nil,
		BoundItemId = nil,
		BaseRarityColor = PALETTE.BorderDim,
		IsInstalled = false,
		IsCorrupted = false,
		CooldownStartServerTime = 0,
		CooldownEndServerTime = 0,
		CooldownTotalDuration = 1,
		WasCoolingDown = false,
	}

	button.MouseEnter:Connect(function()
		if card.IsInstalled and not card.IsCorrupted then
			TweenService:Create(
				button,
				TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundColor3 = PALETTE.SurfaceElevated }
			):Play()
		end
	end)

	button.MouseLeave:Connect(function()
		local targetBg = if card.IsInstalled then PALETTE.SurfaceSlot else PALETTE.SurfaceSlotEmpty
		TweenService:Create(
			button,
			TweenInfo.new(Config.UI.HoverTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundColor3 = targetBg }
		):Play()
	end)

	-- MOBA Virtual Analog Hold-and-Drag (Mobile Touch + PC Mouse Left Hold):
	-- Hold & drag = 360° camera-relative analog aim + Cancel [X] zone; quick tap without drag = auto quick-cast toward target/front.
	button.InputBegan:Connect(function(inputObject: InputObject)
		if
			inputObject.UserInputType == Enum.UserInputType.Touch
			or inputObject.UserInputType == Enum.UserInputType.MouseButton1
		then
			beginAnalogDragOnSlot(slotIndex, inputObject)
		end
	end)

	return card
end

local function buildProceduralSkillHUD()
	if localPlayer == nil then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local oldOverlay = playerGui:FindFirstChild("AetherStatusOverlayGui")
	if oldOverlay ~= nil then
		oldOverlay:Destroy()
	end
	local oldHud = playerGui:FindFirstChild("AetherSkillHudGui")
	if oldHud ~= nil then
		oldHud:Destroy()
	end

	-- 1. Full-screen Duststorm blind/obscure vignette ScreenGui (ignores topbar inset so edges cover entire viewport).
	local overlayGui = Instance.new("ScreenGui")
	overlayGui.Name = "AetherStatusOverlayGui"
	overlayGui.ResetOnSpawn = false
	overlayGui.IgnoreGuiInset = true
	overlayGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	overlayGui.DisplayOrder = 6
	overlayGui.Parent = playerGui
	overlayScreenGui = overlayGui

	local dustRoot = Instance.new("Frame")
	dustRoot.Name = "DuststormOverlay"
	dustRoot.BackgroundTransparency = 1
	dustRoot.Size = UDim2.new(1, 0, 1, 0)
	dustRoot.Visible = false
	dustRoot.Active = false
	dustRoot.Parent = overlayGui
	duststormRootFrame = dustRoot

	local haze = Instance.new("Frame")
	haze.Name = "SandHaze"
	haze.BorderSizePixel = 0
	haze.BackgroundColor3 = PALETTE.DuststormSand
	haze.BackgroundTransparency = 1
	haze.Size = UDim2.new(1, 0, 1, 0)
	haze.Active = false
	haze.Parent = dustRoot
	duststormHazeLayer = haze

	local hazeGrad = Instance.new("UIGradient")
	hazeGrad.Rotation = 90
	hazeGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromHex("#473520")),
		ColorSequenceKeypoint.new(0.5, Color3.fromHex("#8F6E42")),
		ColorSequenceKeypoint.new(1, Color3.fromHex("#362716")),
	})
	hazeGrad.Parent = haze

	table.clear(duststormEdgeFrames)
	table.insert(
		duststormEdgeFrames,
		createVignetteEdge(dustRoot, "TopEdge", Vector2.new(0, 0), UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0.28, 0), 90)
	)
	table.insert(
		duststormEdgeFrames,
		createVignetteEdge(dustRoot, "BottomEdge", Vector2.new(0, 1), UDim2.new(0, 0, 1, 0), UDim2.new(1, 0, 0.32, 0), 270)
	)
	table.insert(
		duststormEdgeFrames,
		createVignetteEdge(dustRoot, "LeftEdge", Vector2.new(0, 0), UDim2.new(0, 0, 0, 0), UDim2.new(0.24, 0, 1, 0), 0)
	)
	table.insert(
		duststormEdgeFrames,
		createVignetteEdge(dustRoot, "RightEdge", Vector2.new(1, 0), UDim2.new(1, 0, 0, 0), UDim2.new(0.24, 0, 1, 0), 180)
	)

	local dustWarn = Instance.new("TextLabel")
	dustWarn.Name = "DuststormAlert"
	dustWarn.BackgroundTransparency = 1
	dustWarn.AnchorPoint = Vector2.new(0.5, 0)
	dustWarn.Position = UDim2.new(0.5, 0, 0.14, 0)
	dustWarn.Size = UDim2.new(0, 380, 0, 26)
	dustWarn.Font = Enum.Font.GothamBold
	dustWarn.TextSize = 14
	dustWarn.TextColor3 = Color3.fromHex("#FFE0B2")
	dustWarn.TextStrokeTransparency = 0.45
	dustWarn.TextTransparency = 1
	dustWarn.Text = "DUSTSTORM  •  VISION OBSCURED"
	dustWarn.Parent = dustRoot
	duststormWarningLabel = dustWarn

	-- Subtle center aiming reticle for Mobile touch / Shift-Lock players (matches Config.UI.MobileCenterAimVerticalBias).
	local crosshair = Instance.new("Frame")
	crosshair.Name = "AimReticle"
	crosshair.AnchorPoint = Vector2.new(0.5, 0.5)
	crosshair.Position = UDim2.new(0.5, 0, Config.UI.MobileCenterAimVerticalBias, 0)
	crosshair.Size = UDim2.new(0, 16, 0, 16)
	crosshair.BackgroundTransparency = 1
	crosshair.Visible = isTouchLayoutPreferred()
	crosshair.Active = false
	crosshair.Parent = overlayGui
	mobileCrosshairFrame = crosshair

	local reticleRing = Instance.new("Frame")
	reticleRing.AnchorPoint = Vector2.new(0.5, 0.5)
	reticleRing.Position = UDim2.new(0.5, 0, 0.5, 0)
	reticleRing.Size = UDim2.new(0, 12, 0, 12)
	reticleRing.BackgroundTransparency = 1
	reticleRing.Parent = crosshair
	addCorner(reticleRing, 99)
	addStroke(reticleRing, PALETTE.AccentCream, 1.2, 0.4)

	local reticleDot = Instance.new("Frame")
	reticleDot.BorderSizePixel = 0
	reticleDot.AnchorPoint = Vector2.new(0.5, 0.5)
	reticleDot.Position = UDim2.new(0.5, 0, 0.5, 0)
	reticleDot.Size = UDim2.new(0, 3, 0, 3)
	reticleDot.BackgroundColor3 = PALETTE.AccentGold
	reticleDot.BackgroundTransparency = 0.15
	reticleDot.Parent = crosshair
	addCorner(reticleDot, 99)

	-- 2. Bottom Skill Card Holder & Active Status HUD ScreenGui.
	local hudGui = Instance.new("ScreenGui")
	hudGui.Name = "AetherSkillHudGui"
	hudGui.ResetOnSpawn = false
	hudGui.IgnoreGuiInset = false
	hudGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	hudGui.DisplayOrder = 10
	hudGui.Parent = playerGui
	hudScreenGui = hudGui

	local isTouch = isTouchLayoutPreferred()
	local barWidth = if isTouch then (Config.CTSlots * 102) + 20 else (Config.CTSlots * 96) + 20
	local barHeight = if isTouch then 128 else 120
	-- Keep clean clearance above the bottom edge (and comfortable reach on Mobile without colliding with left thumbstick).
	local barBottomOffset = if isTouch then -18 else -14

	local barDock = Instance.new("Frame")
	barDock.Name = "SkillActionBar"
	barDock.AnchorPoint = Vector2.new(0.5, 1)
	barDock.Position = UDim2.new(0.5, 0, 1, barBottomOffset)
	barDock.Size = UDim2.new(0, barWidth, 0, barHeight)
	barDock.BackgroundColor3 = PALETTE.SurfacePrimary
	barDock.BackgroundTransparency = 0.1
	barDock.Parent = hudGui
	addCorner(barDock, 10)
	addStroke(barDock, PALETTE.AccentGold, 1.3, 0.35)
	actionBarContainer = barDock

	local slotsHolder = Instance.new("Frame")
	slotsHolder.Name = "SlotsHolder"
	slotsHolder.BackgroundTransparency = 1
	slotsHolder.Size = UDim2.new(1, -16, 1, -12)
	slotsHolder.Position = UDim2.new(0, 8, 0, 6)
	slotsHolder.Parent = barDock

	local slotsLayout = Instance.new("UIListLayout")
	slotsLayout.FillDirection = Enum.FillDirection.Horizontal
	slotsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	slotsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	slotsLayout.Padding = UDim.new(0, 8)
	slotsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	slotsLayout.Parent = slotsHolder

	table.clear(slotCards)
	for slotIndex = 1, Config.CTSlots do
		slotCards[slotIndex] = createSlotCard(slotsHolder, slotIndex, isTouch)
	end

	-- Transient feedback banner directly above the Action Bar (Empty slot / Corrupted / On Cooldown).
	local feedbackLabel = Instance.new("TextLabel")
	feedbackLabel.Name = "FeedbackNotice"
	feedbackLabel.BackgroundTransparency = 1
	feedbackLabel.AnchorPoint = Vector2.new(0.5, 1)
	feedbackLabel.Position = UDim2.new(0.5, 0, 0, -6)
	feedbackLabel.Size = UDim2.new(0, 320, 0, 18)
	feedbackLabel.Font = Enum.Font.GothamSemibold
	feedbackLabel.TextSize = 11
	feedbackLabel.TextColor3 = PALETTE.AccentWarning
	feedbackLabel.TextStrokeTransparency = 0.5
	feedbackLabel.Visible = false
	feedbackLabel.Text = ""
	feedbackLabel.Parent = barDock
	feedbackBannerLabel = feedbackLabel

	-- Active status row stacked cleanly above the Action Bar & feedback text.
	local statusRow = Instance.new("Frame")
	statusRow.Name = "ActiveStatusRow"
	statusRow.AnchorPoint = Vector2.new(0.5, 1)
	statusRow.Position = UDim2.new(0.5, 0, 1, barBottomOffset - barHeight - 24)
	statusRow.Size = UDim2.new(0, 480, 0, 32)
	statusRow.BackgroundTransparency = 1
	statusRow.Parent = hudGui
	statusRowContainer = statusRow

	local statusLayout = Instance.new("UIListLayout")
	statusLayout.FillDirection = Enum.FillDirection.Horizontal
	statusLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	statusLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	statusLayout.Padding = UDim.new(0, 8)
	statusLayout.Parent = statusRow

	-- 3. MOBA Virtual Analog Ring + Draggable Knob & Cancel [X] Zone (shown while holding any CT slot via Touch or Mouse Left Hold).
	local dragPad = Instance.new("Frame")
	dragPad.Name = "VirtualAnalogPad"
	dragPad.AnchorPoint = Vector2.new(0.5, 0.5)
	dragPad.Size = UDim2.fromOffset(ANALOG_DRAG_RADIUS * 2, ANALOG_DRAG_RADIUS * 2)
	dragPad.BackgroundColor3 = PALETTE.SurfacePrimary
	dragPad.BackgroundTransparency = 0.44
	dragPad.Visible = false
	dragPad.Active = false
	dragPad.ZIndex = 20
	dragPad.Parent = hudGui
	addCorner(dragPad, ANALOG_DRAG_RADIUS)
	analogPadStroke = addStroke(dragPad, PALETTE.AccentGold, 2.0, 0.14)
	analogPadFrame = dragPad

	local deadzoneRing = Instance.new("Frame")
	deadzoneRing.Name = "DeadzoneGuide"
	deadzoneRing.AnchorPoint = Vector2.new(0.5, 0.5)
	deadzoneRing.Position = UDim2.new(0.5, 0, 0.5, 0)
	deadzoneRing.Size = UDim2.fromOffset(ANALOG_DEADZONE_PX * 2, ANALOG_DEADZONE_PX * 2)
	deadzoneRing.BackgroundTransparency = 1
	deadzoneRing.Active = false
	deadzoneRing.ZIndex = 21
	deadzoneRing.Parent = dragPad
	addCorner(deadzoneRing, 99)
	analogDeadzoneStroke = addStroke(deadzoneRing, PALETTE.AccentGold, 1.0, 0.58)

	local dragStem = Instance.new("Frame")
	dragStem.Name = "AnalogVectorStem"
	dragStem.BorderSizePixel = 0
	dragStem.AnchorPoint = Vector2.new(0, 0.5)
	dragStem.Position = UDim2.new(0.5, 0, 0.5, 0)
	dragStem.Size = UDim2.fromOffset(0, 3)
	dragStem.BackgroundColor3 = PALETTE.AccentGold
	dragStem.BackgroundTransparency = 0.25
	dragStem.Visible = false
	dragStem.Active = false
	dragStem.ZIndex = 21
	dragStem.Parent = dragPad
	addCorner(dragStem, 2)
	analogStemFrame = dragStem

	local dragKnob = Instance.new("Frame")
	dragKnob.Name = "AnalogKnob"
	dragKnob.AnchorPoint = Vector2.new(0.5, 0.5)
	dragKnob.Position = UDim2.new(0.5, 0, 0.5, 0)
	dragKnob.Size = UDim2.fromOffset(32, 32)
	dragKnob.BackgroundColor3 = PALETTE.AccentGold
	dragKnob.BackgroundTransparency = 0.1
	dragKnob.Active = false
	dragKnob.ZIndex = 22
	dragKnob.Parent = dragPad
	addCorner(dragKnob, 99)
	analogKnobStroke = addStroke(dragKnob, PALETTE.AccentCream, 1.5, 0.15)
	analogKnobFrame = dragKnob

	local cancelZone = Instance.new("Frame")
	cancelZone.Name = "AnalogCancelZone"
	cancelZone.AnchorPoint = Vector2.new(0.5, 1)
	cancelZone.Position = UDim2.new(0.5, math.round((barWidth * 0.5) + 54), 1, barBottomOffset - barHeight - 24)
	cancelZone.Size = UDim2.fromOffset(58, 58)
	cancelZone.BackgroundColor3 = Color3.fromHex("#2B1C20")
	cancelZone.BackgroundTransparency = 0.14
	cancelZone.Visible = false
	cancelZone.Active = false
	cancelZone.ZIndex = 23
	cancelZone.Parent = hudGui
	addCorner(cancelZone, 99)
	analogCancelStroke = addStroke(cancelZone, PALETTE.AccentDanger, 1.6, 0.12)
	analogCancelButton = cancelZone

	local cancelScale = Instance.new("UIScale")
	cancelScale.Scale = 1
	cancelScale.Parent = cancelZone
	analogCancelScale = cancelScale

	local cancelIcon = Instance.new("TextLabel")
	cancelIcon.Name = "CancelIcon"
	cancelIcon.BackgroundTransparency = 1
	cancelIcon.Position = UDim2.new(0, 0, 0, 6)
	cancelIcon.Size = UDim2.new(1, 0, 0, 28)
	cancelIcon.Font = Enum.Font.GothamBlack
	cancelIcon.TextSize = 20
	cancelIcon.TextColor3 = PALETTE.AccentDanger
	cancelIcon.Text = "X"
	cancelIcon.ZIndex = 24
	cancelIcon.Parent = cancelZone
	analogCancelIconLabel = cancelIcon

	local cancelCaption = Instance.new("TextLabel")
	cancelCaption.Name = "CancelCaption"
	cancelCaption.BackgroundTransparency = 1
	cancelCaption.Position = UDim2.new(0, -10, 1, -20)
	cancelCaption.Size = UDim2.new(1, 20, 0, 14)
	cancelCaption.Font = Enum.Font.GothamBold
	cancelCaption.TextSize = 9
	cancelCaption.TextColor3 = PALETTE.AccentDanger
	cancelCaption.Text = "CANCEL"
	cancelCaption.ZIndex = 24
	cancelCaption.Parent = cancelZone
	analogCancelCaptionLabel = cancelCaption

	-- 4. Bottom-Right Combat Action Cluster: large Mobile ATK (M1 3-Hit Combo) & DODGE (Roll + I-Frame) buttons + PC keybind hints.
	local cluster = Instance.new("Frame")
	cluster.Name = "CombatActionCluster"
	cluster.AnchorPoint = Vector2.new(1, 1)
	cluster.Position = UDim2.new(1, -22, 1, -16)
	cluster.Size = UDim2.fromOffset(160, 154)
	cluster.BackgroundTransparency = 1
	cluster.Active = false
	cluster.Parent = hudGui
	combatClusterContainer = cluster

	-- Primary ATK button (large circular Greed Island Strike Emblem).
	local atkBtn = Instance.new("TextButton")
	atkBtn.Name = "BasicAttackButton"
	atkBtn.AnchorPoint = Vector2.new(1, 1)
	atkBtn.Position = UDim2.new(1, 0, 1, 0)
	atkBtn.Size = UDim2.fromOffset(if isTouch then 84 else 62, if isTouch then 84 else 62)
	atkBtn.AutoButtonColor = false
	atkBtn.Text = ""
	atkBtn.BackgroundColor3 = PALETTE.SurfaceSlot
	atkBtn.BackgroundTransparency = 0.05
	atkBtn.Active = true
	atkBtn.ZIndex = 12
	atkBtn.Parent = cluster
	addCorner(atkBtn, 999)
	atkButton = atkBtn

	local atkBtnScale = Instance.new("UIScale")
	atkBtnScale.Scale = 1
	atkBtnScale.Parent = atkBtn
	atkScale = atkBtnScale

	atkStroke = addStroke(atkBtn, PALETTE.AccentGold, 2.0, 0.12)

	local atkInnerRing = Instance.new("Frame")
	atkInnerRing.Name = "InnerRing"
	atkInnerRing.AnchorPoint = Vector2.new(0.5, 0.5)
	atkInnerRing.Position = UDim2.new(0.5, 0, 0.5, 0)
	atkInnerRing.Size = UDim2.new(1, -10, 1, -10)
	atkInnerRing.BackgroundColor3 = PALETTE.SurfaceNamePlate
	atkInnerRing.BackgroundTransparency = 0.25
	atkInnerRing.Active = false
	atkInnerRing.ZIndex = 13
	atkInnerRing.Parent = atkBtn
	addCorner(atkInnerRing, 999)
	addStroke(atkInnerRing, PALETTE.AccentCream, 1.0, 0.58)

	local atkTitle = Instance.new("TextLabel")
	atkTitle.Name = "AtkTitle"
	atkTitle.BackgroundTransparency = 1
	atkTitle.AnchorPoint = Vector2.new(0.5, 0.5)
	atkTitle.Position = UDim2.new(0.5, 0, 0.44, 0)
	atkTitle.Size = UDim2.new(1, -8, 0, 22)
	atkTitle.Font = Enum.Font.GothamBlack
	atkTitle.TextSize = if isTouch then 17 else 14
	atkTitle.TextColor3 = PALETTE.AccentCream
	atkTitle.Text = "ATK"
	atkTitle.ZIndex = 14
	atkTitle.Parent = atkBtn

	local pipRow = Instance.new("Frame")
	pipRow.Name = "ComboPips"
	pipRow.BackgroundTransparency = 1
	pipRow.AnchorPoint = Vector2.new(0.5, 1)
	pipRow.Position = UDim2.new(0.5, 0, 0.80, 0)
	pipRow.Size = UDim2.fromOffset(34, 6)
	pipRow.Active = false
	pipRow.ZIndex = 14
	pipRow.Parent = atkBtn

	local pipLayout = Instance.new("UIListLayout")
	pipLayout.FillDirection = Enum.FillDirection.Horizontal
	pipLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	pipLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	pipLayout.Padding = UDim.new(0, 4)
	pipLayout.Parent = pipRow

	table.clear(atkComboPips)
	for pipIdx = 1, 3 do
		local pip = Instance.new("Frame")
		pip.Name = `ComboPip_{pipIdx}`
		pip.BorderSizePixel = 0
		pip.Size = UDim2.fromOffset(6, 6)
		pip.BackgroundColor3 = if pipIdx == 1 then PALETTE.AccentGold else PALETTE.BorderDim
		pip.BackgroundTransparency = if pipIdx == 1 then 0.05 else 0.45
		pip.ZIndex = 15
		pip.Parent = pipRow
		addCorner(pip, 99)
		table.insert(atkComboPips, pip)
	end

	local atkHint = Instance.new("Frame")
	atkHint.Name = "KeyHint"
	atkHint.AnchorPoint = Vector2.new(0.5, 0)
	atkHint.Position = UDim2.new(0.5, 0, 0, -6)
	atkHint.Size = UDim2.fromOffset(30, 14)
	atkHint.BackgroundColor3 = PALETTE.SurfaceNamePlate
	atkHint.BackgroundTransparency = 0.06
	atkHint.Visible = not isTouch
	atkHint.ZIndex = 16
	atkHint.Parent = atkBtn
	addCorner(atkHint, 4)
	addStroke(atkHint, PALETTE.AccentGold, 1, 0.4)
	atkKeyHintBadge = atkHint

	local atkHintLbl = Instance.new("TextLabel")
	atkHintLbl.BackgroundTransparency = 1
	atkHintLbl.Size = UDim2.new(1, 0, 1, 0)
	atkHintLbl.Font = Enum.Font.GothamBold
	atkHintLbl.TextSize = 9
	atkHintLbl.TextColor3 = PALETTE.AccentGold
	atkHintLbl.Text = "LMB"
	atkHintLbl.ZIndex = 17
	atkHintLbl.Parent = atkHint

	local atkFlash = Instance.new("Frame")
	atkFlash.Name = "FlashOverlay"
	atkFlash.BorderSizePixel = 0
	atkFlash.BackgroundColor3 = PALETTE.AccentGold
	atkFlash.BackgroundTransparency = 1
	atkFlash.Size = UDim2.new(1, 0, 1, 0)
	atkFlash.ZIndex = 18
	atkFlash.Parent = atkBtn
	addCorner(atkFlash, 999)
	atkFlashOverlay = atkFlash

	atkBtn.InputBegan:Connect(function(inputObj: InputObject)
		if inputObj.UserInputType == Enum.UserInputType.Touch then
			atkActiveTouchInput = inputObj
			InputController:SetTouchAttackHeld(true)
		elseif inputObj.UserInputType == Enum.UserInputType.MouseButton1 then
			InputController:SetTouchAttackHeld(true)
		end
	end)

	atkBtn.InputEnded:Connect(function(inputObj: InputObject)
		if
			(inputObj.UserInputType == Enum.UserInputType.Touch and inputObj == atkActiveTouchInput)
			or inputObj.UserInputType == Enum.UserInputType.MouseButton1
		then
			atkActiveTouchInput = nil
			InputController:SetTouchAttackHeld(false)
		end
	end)

	-- Secondary DODGE button (Wind-Step Roll + Server I-Frame).
	local dodgeBtn = Instance.new("TextButton")
	dodgeBtn.Name = "DodgeButton"
	dodgeBtn.AnchorPoint = Vector2.new(1, 1)
	dodgeBtn.Position = UDim2.new(1, -72, 1, -4)
	dodgeBtn.Size = UDim2.fromOffset(if isTouch then 58 else 50, if isTouch then 58 else 50)
	dodgeBtn.AutoButtonColor = false
	dodgeBtn.Text = ""
	dodgeBtn.BackgroundColor3 = PALETTE.SurfacePrimary
	dodgeBtn.BackgroundTransparency = 0.06
	dodgeBtn.Active = true
	dodgeBtn.ZIndex = 12
	dodgeBtn.Parent = cluster
	addCorner(dodgeBtn, 999)
	dodgeButton = dodgeBtn

	local dodgeBtnScale = Instance.new("UIScale")
	dodgeBtnScale.Scale = 1
	dodgeBtnScale.Parent = dodgeBtn
	dodgeScale = dodgeBtnScale

	dodgeStroke = addStroke(dodgeBtn, PALETTE.AccentSilver, 1.6, 0.18)

	local dodgeTitle = Instance.new("TextLabel")
	dodgeTitle.Name = "DodgeTitle"
	dodgeTitle.BackgroundTransparency = 1
	dodgeTitle.AnchorPoint = Vector2.new(0.5, 0.5)
	dodgeTitle.Position = UDim2.new(0.5, 0, 0.52, 0)
	dodgeTitle.Size = UDim2.new(1, -6, 0, 18)
	dodgeTitle.Font = Enum.Font.GothamBlack
	dodgeTitle.TextSize = if isTouch then 11 else 10
	dodgeTitle.TextColor3 = PALETTE.TextPrimary
	dodgeTitle.Text = "DODGE"
	dodgeTitle.ZIndex = 14
	dodgeTitle.Parent = dodgeBtn

	local dodgeHint = Instance.new("Frame")
	dodgeHint.Name = "KeyHint"
	dodgeHint.AnchorPoint = Vector2.new(0.5, 0)
	dodgeHint.Position = UDim2.new(0.5, 0, 0, -6)
	dodgeHint.Size = UDim2.fromOffset(34, 14)
	dodgeHint.BackgroundColor3 = PALETTE.SurfaceNamePlate
	dodgeHint.BackgroundTransparency = 0.06
	dodgeHint.Visible = not isTouch
	dodgeHint.ZIndex = 16
	dodgeHint.Parent = dodgeBtn
	addCorner(dodgeHint, 4)
	addStroke(dodgeHint, PALETTE.AccentSilver, 1, 0.45)
	dodgeKeyHintBadge = dodgeHint

	local dodgeHintLbl = Instance.new("TextLabel")
	dodgeHintLbl.BackgroundTransparency = 1
	dodgeHintLbl.Size = UDim2.new(1, 0, 1, 0)
	dodgeHintLbl.Font = Enum.Font.GothamBold
	dodgeHintLbl.TextSize = 8
	dodgeHintLbl.TextColor3 = PALETTE.AccentSilver
	dodgeHintLbl.Text = "Q/SHF"
	dodgeHintLbl.ZIndex = 17
	dodgeHintLbl.Parent = dodgeHint

	local dVeil = Instance.new("Frame")
	dVeil.Name = "CooldownVeil"
	dVeil.BackgroundColor3 = Color3.fromHex("#181A20")
	dVeil.BackgroundTransparency = 0.32
	dVeil.Size = UDim2.new(1, 0, 1, 0)
	dVeil.ClipsDescendants = true
	dVeil.Visible = false
	dVeil.ZIndex = 18
	dVeil.Parent = dodgeBtn
	addCorner(dVeil, 999)
	dodgeCooldownVeil = dVeil

	local dSweep = Instance.new("Frame")
	dSweep.Name = "SweepFill"
	dSweep.BorderSizePixel = 0
	dSweep.AnchorPoint = Vector2.new(0, 1)
	dSweep.Position = UDim2.new(0, 0, 1, 0)
	dSweep.Size = UDim2.new(1, 0, 1, 0)
	dSweep.BackgroundColor3 = Color3.fromHex("#1D2028")
	dSweep.BackgroundTransparency = 0.18
	dSweep.ZIndex = 19
	dSweep.Parent = dVeil
	dodgeCooldownSweepFill = dSweep

	local dTime = Instance.new("TextLabel")
	dTime.Name = "CooldownTimer"
	dTime.BackgroundTransparency = 1
	dTime.AnchorPoint = Vector2.new(0.5, 0.5)
	dTime.Position = UDim2.new(0.5, 0, 0.5, 0)
	dTime.Size = UDim2.new(1, -4, 0, 20)
	dTime.Font = Enum.Font.GothamBold
	dTime.TextSize = 13
	dTime.TextColor3 = PALETTE.AccentCream
	dTime.TextStrokeTransparency = 0.35
	dTime.Text = "0.0"
	dTime.ZIndex = 20
	dTime.Parent = dVeil
	dodgeCooldownTimeLabel = dTime

	local dFlash = Instance.new("Frame")
	dFlash.Name = "FlashOverlay"
	dFlash.BorderSizePixel = 0
	dFlash.BackgroundColor3 = PALETTE.AccentGold
	dFlash.BackgroundTransparency = 1
	dFlash.Size = UDim2.new(1, 0, 1, 0)
	dFlash.ZIndex = 21
	dFlash.Parent = dodgeBtn
	addCorner(dFlash, 999)
	dodgeFlashOverlay = dFlash

	dodgeBtn.InputBegan:Connect(function(inputObj: InputObject)
		if
			inputObj.UserInputType == Enum.UserInputType.Touch
			or inputObj.UserInputType == Enum.UserInputType.MouseButton1
		then
			InputController:RequestDodge()
		end
	end)

	lastLayoutTouchState = nil
	lastJumpRightClearance = -1
	updateCombatClusterLayout()
end

local function handleCastAttemptFeedback(slotIndex: number, accepted: boolean, reason: InputController.CastAttemptReason)
	local card = slotCards[slotIndex]
	if card == nil then
		return
	end

	if accepted then
		pulseSlotFeedback(card, card.BaseRarityColor, false)
		return
	end

	if reason == "Empty" then
		pulseSlotFeedback(card, PALETTE.AccentWarning, true)
		showFeedbackNotice(`CARD SLOT {slotIndex} EMPTY — BIND SKILL CARD AT INSTALL POD`, PALETTE.AccentWarning)
	elseif reason == "Corrupted" then
		pulseSlotFeedback(card, PALETTE.AccentDanger, true)
		showFeedbackNotice(`CARD SLOT {slotIndex} CORRUPTED — REPAIR WITH NANO-KIT`, PALETTE.AccentDanger)
	elseif reason == "Cooldown" then
		pulseSlotFeedback(card, PALETTE.AccentDanger, true)
		local rem = math.max(0, card.CooldownEndServerTime - Workspace:GetServerTimeNow())
		showFeedbackNotice(string.format("CARD %d RECHARGING (%.1fs)", slotIndex, rem), PALETTE.TextSecondary)
	elseif reason == "Cancelled" then
		showFeedbackNotice("SKILL CARD CANCELLED", PALETTE.TextMuted)
	end
end

local function handleAimStateChanged(slotIndex: number?, isCancelling: boolean)
	currentAimingSlot = slotIndex
	currentAimCancelling = isCancelling
	refreshAimingSlotVisuals()
	if slotIndex == nil and activeAnalogDrag ~= nil then
		clearAnalogDragUI()
	end
end

local function handleIncomingStatus(incomingName: any, incomingDuration: any)
	if type(incomingName) ~= "string" or incomingName == "" or string.len(incomingName) > 48 then
		return
	end
	if incomingName == "ClearAll" then
		clearAllStatuses()
		return
	end
	if type(incomingDuration) ~= "number" or not isFiniteNumber(incomingDuration) or incomingDuration <= 0 then
		return
	end

	createOrRefreshStatusPill(incomingName, incomingDuration)
end

function SkillHUDController:Init(controllers: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	local invCandidate = controllers["InventoryUIController"]
	if type(invCandidate) == "table" then
		inventoryUI = invCandidate :: InventoryUITarget
	end

	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	applyStatusRemote = remotesFolder:WaitForChild("ApplyStatus") :: RemoteEvent

	buildProceduralSkillHUD()
end

function SkillHUDController:Start()
	if isStarted then
		return
	end
	isStarted = true

	ProfileController:OnProfileUpdated(function(snapshot: ProfileSnapshot)
		currentSnapshot = snapshot
		renderAllSlots()
	end)

	InputController:OnSkillCastAttempt(handleCastAttemptFeedback)
	InputController:OnAimStateChanged(handleAimStateChanged)

	InputController:OnBasicAttackAttempt(function(accepted: boolean, comboStep: number)
		if accepted then
			refreshAtkComboPips(comboStep)
			pulseActionControl(atkScale, atkFlashOverlay, atkStroke, PALETTE.AccentGold, PALETTE.AccentGold, false)
		end
	end)

	InputController:OnDodgeAttempt(function(accepted: boolean, reason: InputController.DodgeAttemptReason)
		if accepted then
			pulseActionControl(dodgeScale, dodgeFlashOverlay, dodgeStroke, PALETTE.AccentSilver, PALETTE.AccentGold, false)
		elseif reason == "Cooldown" then
			pulseActionControl(dodgeScale, dodgeFlashOverlay, dodgeStroke, PALETTE.AccentSilver, PALETTE.AccentDanger, true)
		end
	end)

	UserInputService.InputChanged:Connect(function(inputObject: InputObject)
		local drag = activeAnalogDrag
		if drag == nil then
			return
		end

		local isMatchingTouch = drag.InputType == Enum.UserInputType.Touch
			and inputObject == drag.TouchInputObject
		local isMatchingMouseMove = drag.InputType == Enum.UserInputType.MouseButton1
			and inputObject.UserInputType == Enum.UserInputType.MouseMovement
		if not isMatchingTouch and not isMatchingMouseMove then
			return
		end

		drag.CurrentPos = Vector2.new(inputObject.Position.X, inputObject.Position.Y)
		updateAnalogDragVisualsAndAim(drag)
	end)

	UserInputService.InputEnded:Connect(function(inputObject: InputObject)
		if
			atkActiveTouchInput ~= nil
			and inputObject.UserInputType == Enum.UserInputType.Touch
			and inputObject == atkActiveTouchInput
		then
			atkActiveTouchInput = nil
			InputController:SetTouchAttackHeld(false)
		end

		local drag = activeAnalogDrag
		if drag == nil then
			return
		end

		local isMatchingTouch = drag.InputType == Enum.UserInputType.Touch
			and inputObject == drag.TouchInputObject
		local isMatchingMouseRelease = drag.InputType == Enum.UserInputType.MouseButton1
			and inputObject.UserInputType == Enum.UserInputType.MouseButton1
		if not isMatchingTouch and not isMatchingMouseRelease then
			return
		end

		drag.CurrentPos = Vector2.new(inputObject.Position.X, inputObject.Position.Y)
		local delta = drag.CurrentPos - drag.PressOriginPos
		if delta.Magnitude >= ANALOG_DEADZONE_PX then
			drag.HasDragged = true
		end

		local overCancel = inputObject.UserInputState == Enum.UserInputState.Cancel
			or isPointInsideCancelButton(drag.CurrentPos)
		local profile = drag.Profile
		local hasDragged = drag.HasDragged
		local lastWorldDir = drag.LastWorldDir

		clearAnalogDragUI()

		if overCancel then
			InputController:CancelAim()
		elseif not hasDragged then
			-- Quick tap without drag: auto quick-cast toward nearest valid target or character forward.
			local quickTarget = InputController:ComputeQuickCastTargetPosition(profile)
			InputController:CommitAnalogAim(quickTarget)
		else
			local finalTarget = InputController:ComputeAnalogDragTargetPosition(
				delta,
				ANALOG_DRAG_RADIUS,
				ANALOG_DEADZONE_PX,
				profile,
				true,
				lastWorldDir
			)
			InputController:CommitAnalogAim(finalTarget)
		end
	end)

	UserInputService.WindowFocusReleased:Connect(function()
		if atkActiveTouchInput ~= nil then
			atkActiveTouchInput = nil
		end
		InputController:SetTouchAttackHeld(false)
		if activeAnalogDrag ~= nil then
			clearAnalogDragUI()
			InputController:CancelAim()
		end
	end)

	localPlayer:GetAttributeChangedSignal("M1ComboStep"):Connect(function()
		local stepAttr = localPlayer:GetAttribute("M1ComboStep")
		if type(stepAttr) == "number" and isFiniteNumber(stepAttr) then
			refreshAtkComboPips(math.clamp(math.floor(stepAttr), 1, 3))
		end
	end)

	localPlayer:GetAttributeChangedSignal("DodgeCooldownEnd"):Connect(syncDodgeCooldownFromAttribute)
	syncDodgeCooldownFromAttribute()

	for slotIndex = 1, Config.CTSlots do
		local attrName = `CTCooldownEnd_{slotIndex}`
		localPlayer:GetAttributeChangedSignal(attrName):Connect(function()
			syncSlotCooldownFromAttribute(slotIndex)
		end)
		syncSlotCooldownFromAttribute(slotIndex)
	end

	local statusRemote = applyStatusRemote
	if statusRemote ~= nil then
		statusRemote.OnClientEvent:Connect(handleIncomingStatus)
	end

	localPlayer.CharacterAdded:Connect(function()
		clearAllStatuses()
	end)

	RunService.RenderStepped:Connect(updateCooldownsAndStatusesStep)
end

return SkillHUDController
