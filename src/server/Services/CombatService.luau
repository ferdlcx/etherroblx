--!strict
-- Server-authoritative combat resolution: target lookup, HP/damage, CC (Slow, Knockback), Burn DoT, status replication, elemental tracking, Duststorm reaction, and Studio Training Dummies.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local DataService = require(script.Parent:WaitForChild("DataService"))
local ItemFactory = require(script.Parent:WaitForChild("ItemFactory"))
local ZoneService = require(script.Parent:WaitForChild("ZoneService"))

export type Element = ItemTypes.Element
export type SkillVFXPayload = ItemTypes.SkillVFXPayload

export type CombatTarget = {
	Model: Model,
	Humanoid: Humanoid,
	RootPart: BasePart,
	Player: Player?,
	IsDummy: boolean,
}

export type DamageContext = {
	Attacker: Player?,
	SkillId: string?,
	Element: Element?,
	ApplyElementTag: boolean?,
	HitPosition: Vector3?,
}

export type DamageResult = {
	AppliedDamage: number,
	RemainingHealth: number,
	Killed: boolean,
	ReactionTriggered: string?,
}

export type PlayerDiedCallback = (player: Player, deathPosition: Vector3, zoneName: string, killer: Player?) -> ()

type SlowEntry = {
	Ratio: number,
	ExpiresAt: number,
}

type ElementMark = {
	Element: Element,
	AppliedAt: number,
	ExpiresAt: number,
	Attacker: Player?,
}

type TargetRuntimeState = {
	BaseWalkSpeed: number,
	Slows: { SlowEntry },
	Elements: { [Element]: ElementMark },
	ReactionImmunityUntil: { [string]: number },
	LastCombatTagAt: number,
	LastAttackerUserId: number?,
	InvulnerableUntil: number,
}

type BasicAttackRuntimeState = {
	LastRemoteAt: number,
	NextSwingReadyAt: number,
	ComboStep: number,
	LastSwingAt: number,
}

type DodgeRuntimeState = {
	LastRemoteAt: number,
	ReadyAt: number,
}

type RecentNpcHitEntry = {
	Position: Vector3,
	Timestamp: number,
}

local M1_RATE_LIMIT_SECONDS = 0.15
local M1_COMBO_RESET_SECONDS = 1.35
local M1_STEP_COOLDOWNS = { 0.30, 0.30, 0.52 }
local M1_STEP_DAMAGES = { 12, 14, 18 }
local M1_STEP_RANGES = { 8.5, 8.5, 9.5 }
local M1_CONE_MIN_DOT = 0.30
local M1_POINT_BLANK_RADIUS = 3.2
local M1_VERTICAL_TOLERANCE = 7.0
local M1_FINISHER_KNOCKBACK = 13

local DODGE_RATE_LIMIT_SECONDS = 0.18
local DODGE_COOLDOWN_SECONDS = 1.5
local DODGE_IFRAME_SECONDS = 0.35
local DODGE_DISTANCE = 13.5
local DODGE_DURATION_SECONDS = 0.20

local CombatService = {}

local applyStatusRemote: RemoteEvent? = nil
local replicateSkillVFXRemote: RemoteEvent? = nil
local basicAttackRemote: RemoteEvent? = nil
local dodgeRemote: RemoteEvent? = nil
local effectsFolder: Folder? = nil
local dummyFolder: Folder? = nil

local targetStates: { [Humanoid]: TargetRuntimeState } = {}
local activeBurnTokens: { [Humanoid]: number } = {}
local m1StatesByPlayer: { [Player]: BasicAttackRuntimeState } = {}
local dodgeStatesByPlayer: { [Player]: DodgeRuntimeState } = {}
local recentNpcHitByAttacker: { [Player]: RecentNpcHitEntry } = {}
local playerDiedCallbacks: { PlayerDiedCallback } = {}
local isInitialized = false
local isStarted = false

local function isFiniteNumber(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function isFiniteVector3(vec: Vector3): boolean
	return isFiniteNumber(vec.X) and isFiniteNumber(vec.Y) and isFiniteNumber(vec.Z)
end

local function ensureRemoteEvent(folder: Folder, remoteName: string): RemoteEvent
	local existing = folder:FindFirstChild(remoteName)
	if existing ~= nil then
		if existing:IsA("RemoteEvent") then
			return existing
		end
		existing:Destroy()
	end

	local created = Instance.new("RemoteEvent")
	created.Name = remoteName
	created.Parent = folder
	return created
end

local function ensureRemotes()
	local folderInstance = ReplicatedStorage:FindFirstChild("Remotes")
	local folder: Folder
	if folderInstance ~= nil and folderInstance:IsA("Folder") then
		folder = folderInstance
	else
		local created = Instance.new("Folder")
		created.Name = "Remotes"
		created.Parent = ReplicatedStorage
		folder = created
	end

	applyStatusRemote = ensureRemoteEvent(folder, "ApplyStatus")
	replicateSkillVFXRemote = ensureRemoteEvent(folder, "ReplicateSkillVFX")
	basicAttackRemote = ensureRemoteEvent(folder, "BasicAttack")
	dodgeRemote = ensureRemoteEvent(folder, "Dodge")
end

local function getEffectsFolder(): Folder
	local cached = effectsFolder
	if cached ~= nil and cached.Parent == Workspace then
		return cached
	end

	local existing = Workspace:FindFirstChild("AetherCombatEffects")
	if existing ~= nil and existing:IsA("Folder") then
		effectsFolder = existing
		return existing
	end

	local created = Instance.new("Folder")
	created.Name = "AetherCombatEffects"
	created.Parent = Workspace
	effectsFolder = created
	return created
end

local function getOrCreateTargetState(humanoid: Humanoid): TargetRuntimeState
	local state = targetStates[humanoid]
	if state ~= nil then
		return state
	end

	local initialSpeed = humanoid.WalkSpeed
	if not isFiniteNumber(initialSpeed) or initialSpeed <= 0 then
		initialSpeed = Config.Combat.DefaultWalkSpeed
	end

	local created: TargetRuntimeState = {
		BaseWalkSpeed = initialSpeed,
		Slows = {},
		Elements = {},
		ReactionImmunityUntil = {},
		LastCombatTagAt = 0,
		LastAttackerUserId = nil,
		InvulnerableUntil = 0,
	}
	targetStates[humanoid] = created

	humanoid.Destroying:Connect(function()
		targetStates[humanoid] = nil
		activeBurnTokens[humanoid] = nil
	end)

	return created
end

local function recomputeTargetWalkSpeed(humanoid: Humanoid, state: TargetRuntimeState)
	if humanoid.Parent == nil or humanoid.Health <= 0 then
		return
	end

	local now = os.clock()
	local strongestSlow = 0
	local writeIndex = 1
	local slows = state.Slows

	for readIndex = 1, #slows do
		local entry = slows[readIndex]
		if entry.ExpiresAt > now then
			slows[writeIndex] = entry
			writeIndex += 1
			if entry.Ratio > strongestSlow then
				strongestSlow = entry.Ratio
			end
		end
	end

	for clearIndex = #slows, writeIndex, -1 do
		slows[clearIndex] = nil
	end

	local multiplier = math.clamp(1 - strongestSlow, 1 - Config.Combat.SlowMaxRatio, 1)
	humanoid.WalkSpeed = math.max(0, state.BaseWalkSpeed * multiplier)
end

local function syncElementAttributes(model: Model, state: TargetRuntimeState)
	local now = os.clock()
	local activeNames: { string } = {}

	for elementKey, mark in state.Elements do
		if mark.ExpiresAt > now then
			table.insert(activeNames, elementKey)
		else
			state.Elements[elementKey] = nil
		end
	end

	table.sort(activeNames)
	model:SetAttribute("ActiveElements", table.concat(activeNames, ","))
end

local function computePlayerDefenseMitigation(player: Player): number
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return 0
	end

	local flatDefense = 0
	local defensePct = 0

	for _, rigUuid in profile.Loadout.Rig do
		local instance = profile.Items[rigUuid]
		if instance ~= nil and instance.Pillar == "Rig" and instance.Integrity > 0 then
			local rigDef = ItemFactory:GetRigDefinition(instance.Id)
			if rigDef ~= nil and rigDef.BaseStats.Defense ~= nil then
				flatDefense += rigDef.BaseStats.Defense
			end
			local bonusPct = instance.SubStats["DefensePct"]
			if type(bonusPct) == "number" and isFiniteNumber(bonusPct) then
				defensePct += bonusPct
			end
		end
	end

	local scaledDefense = flatDefense * (1 + math.max(0, defensePct) / 100)
	if scaledDefense <= 0 then
		return 0
	end

	-- Soft diminishing mitigation curve capped safely below immunity.
	return math.clamp(scaledDefense / (scaledDefense + 100), 0, 0.6)
end

local function computePlayerMeleeMultiplier(player: Player): number
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return 1
	end

	local powerBonus = 0
	for _, rigUuid in profile.Loadout.Rig do
		local instance = profile.Items[rigUuid]
		if instance ~= nil and instance.Pillar == "Rig" and instance.Integrity > 0 then
			local rigDef = ItemFactory:GetRigDefinition(instance.Id)
			if rigDef ~= nil and rigDef.BaseStats.Power ~= nil then
				powerBonus += rigDef.BaseStats.Power
			end
		end
	end

	return math.clamp(1 + (math.max(0, powerBonus) / 200), 1, 2.2)
end

local function isTargetInvulnerable(target: CombatTarget): boolean
	local state = targetStates[target.Humanoid]
	return state ~= nil and state.InvulnerableUntil > os.clock()
end

local function updateDummyHealthLabel(model: Model, humanoid: Humanoid)
	local billboard = model:FindFirstChild("StatusBillboard", true)
	if billboard == nil or not billboard:IsA("BillboardGui") then
		return
	end

	local hpLabel = billboard:FindFirstChild("HealthLabel")
	if hpLabel ~= nil and hpLabel:IsA("TextLabel") then
		local current = math.max(0, math.ceil(humanoid.Health))
		local maxHp = math.max(1, math.ceil(humanoid.MaxHealth))
		hpLabel.Text = `HP {current} / {maxHp}`
	end

	local elemLabel = billboard:FindFirstChild("ElementLabel")
	if elemLabel ~= nil and elemLabel:IsA("TextLabel") then
		local activeAttr = model:GetAttribute("ActiveElements")
		local activeStr = if type(activeAttr) == "string" and activeAttr ~= "" then activeAttr else "NONE"
		elemLabel.Text = `TAG: {activeStr}`
	end
end

local function canAttackerDamageTarget(attacker: Player?, target: CombatTarget): boolean
	if target.Humanoid.Health <= 0 then
		return false
	end

	if attacker ~= nil and target.Player == attacker then
		return false
	end

	if target.IsDummy then
		return true
	end

	-- The Citadel: damage is fully disabled (server-side zone state, not client data).
	if target.Player ~= nil and ZoneService:IsPlayerInSafeZone(target.Player) then
		return false
	end
	if attacker ~= nil and ZoneService:IsPlayerInSafeZone(attacker) then
		return false
	end

	-- Player-vs-player: only when BOTH players stand in a PvP-enabled zone (Contested Zone / The Deadzone).
	-- Frontier Sector stays PvE-safe (consensual duels are out of MVP scope).
	if attacker ~= nil and target.Player ~= nil then
		if Workspace:GetAttribute("PvPEnabled") == true then
			return true -- Studio/debug global override (still blocked inside The Citadel above)
		end
		return ZoneService:IsPvPEnabledForPlayer(attacker) and ZoneService:IsPvPEnabledForPlayer(target.Player)
	end

	return true
end

local function resolveTargetFromInstance(instance: Instance): CombatTarget?
	local current: Instance? = instance
	local candidateModel: Model? = nil

	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") then
			local hum = current:FindFirstChildOfClass("Humanoid")
			if hum ~= nil then
				candidateModel = current
				break
			end
		end
		current = current.Parent
	end

	if candidateModel == nil then
		return nil
	end

	local humanoid = candidateModel:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return nil
	end

	local rootPart = candidateModel.PrimaryPart
		or (candidateModel:FindFirstChild("HumanoidRootPart") :: BasePart?)
		or (candidateModel:FindFirstChild("Torso") :: BasePart?)
	if rootPart == nil or not rootPart:IsA("BasePart") then
		return nil
	end

	local targetPlayer = Players:GetPlayerFromCharacter(candidateModel)
	local isDummy = candidateModel:GetAttribute("IsTrainingDummy") == true

	return {
		Model = candidateModel,
		Humanoid = humanoid,
		RootPart = rootPart,
		Player = targetPlayer,
		IsDummy = isDummy,
	}
end

local function spawnDuststormHazardZone(center: Vector3, radius: number, duration: number)
	local zonePart = Instance.new("Part")
	zonePart.Name = "DuststormZone"
	zonePart.Shape = Enum.PartType.Ball
	zonePart.Size = Vector3.new(radius * 2, radius * 2, radius * 2)
	zonePart.Position = center
	zonePart.Anchored = true
	zonePart.CanCollide = false
	zonePart.CanQuery = false
	zonePart.CanTouch = false
	zonePart.CastShadow = false
	zonePart.Material = Enum.Material.Sand
	zonePart.Color = Color3.fromHex("#8F734C")
	zonePart.Transparency = 0.58
	zonePart:SetAttribute("Reaction", Enums.Reaction.Duststorm)
	zonePart.Parent = getEffectsFolder()

	Debris:AddItem(zonePart, duration)
end

function CombatService:SendStatusToPlayer(player: Player, statusName: string, duration: number)
	if player.Parent ~= Players then
		return
	end
	if type(statusName) ~= "string" or statusName == "" then
		return
	end
	if type(duration) ~= "number" or not isFiniteNumber(duration) or duration <= 0 then
		return
	end

	local cappedDuration = math.min(duration, Config.Combat.MaxCCDurationSeconds)
	local remote = applyStatusRemote
	if remote ~= nil then
		remote:FireClient(player, statusName, cappedDuration)
	end
end

function CombatService:BroadcastSkillVFX(payload: SkillVFXPayload)
	local remote = replicateSkillVFXRemote
	if remote ~= nil then
		remote:FireAllClients(payload)
	end
end

function CombatService:GetEffectsFolder(): Folder
	return getEffectsFolder()
end

function CombatService:ResolveTargetFromPart(part: BasePart): CombatTarget?
	return resolveTargetFromInstance(part)
end

function CombatService:FindTargetsInRadius(
	center: Vector3,
	radius: number,
	attacker: Player?,
	ignoreInstances: { Instance }?
): { CombatTarget }
	if not isFiniteNumber(radius) or radius <= 0 then
		return {}
	end

	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	local exclusions: { Instance } = { getEffectsFolder() }
	if attacker ~= nil and attacker.Character ~= nil then
		table.insert(exclusions, attacker.Character)
	end
	if ignoreInstances ~= nil then
		for _, inst in ignoreInstances do
			table.insert(exclusions, inst)
		end
	end
	overlapParams.FilterDescendantsInstances = exclusions

	local parts = Workspace:GetPartBoundsInRadius(center, radius, overlapParams)
	local seenHumanoids: { [Humanoid]: boolean } = {}
	local targets: { CombatTarget } = {}

	for _, part in parts do
		local resolved = resolveTargetFromInstance(part)
		if resolved ~= nil and not seenHumanoids[resolved.Humanoid] then
			seenHumanoids[resolved.Humanoid] = true
			if canAttackerDamageTarget(attacker, resolved) then
				local planarOr3DDist = (resolved.RootPart.Position - center).Magnitude
				if planarOr3DDist <= (radius + 4) then
					table.insert(targets, resolved)
				end
			end
		end
	end

	return targets
end

function CombatService:FindTargetsAlongSegment(
	startPos: Vector3,
	endPos: Vector3,
	halfWidth: number,
	attacker: Player?
): { CombatTarget }
	local delta = endPos - startPos
	local length = delta.Magnitude
	if length <= 0.05 then
		return self:FindTargetsInRadius(startPos, halfWidth, attacker)
	end

	local midpoint = startPos + delta * 0.5
	local forward = delta.Unit
	local up = Vector3.yAxis
	if math.abs(forward:Dot(up)) > 0.98 then
		up = Vector3.xAxis
	end
	local boxCFrame = CFrame.lookAt(midpoint, midpoint + forward, up)
	local boxSize = Vector3.new(halfWidth * 2, halfWidth * 2, length + halfWidth)

	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	local exclusions: { Instance } = { getEffectsFolder() }
	if attacker ~= nil and attacker.Character ~= nil then
		table.insert(exclusions, attacker.Character)
	end
	overlapParams.FilterDescendantsInstances = exclusions

	local parts = Workspace:GetPartBoundsInBox(boxCFrame, boxSize, overlapParams)
	local seenHumanoids: { [Humanoid]: boolean } = {}
	local targets: { CombatTarget } = {}

	for _, part in parts do
		local resolved = resolveTargetFromInstance(part)
		if resolved ~= nil and not seenHumanoids[resolved.Humanoid] then
			seenHumanoids[resolved.Humanoid] = true
			if canAttackerDamageTarget(attacker, resolved) then
				table.insert(targets, resolved)
			end
		end
	end

	return targets
end

function CombatService:ApplySlow(target: CombatTarget, slowRatio: number, duration: number)
	if target.Humanoid.Health <= 0 or isTargetInvulnerable(target) then
		return
	end
	if not isFiniteNumber(slowRatio) or not isFiniteNumber(duration) or duration <= 0 then
		return
	end

	local clampedRatio = math.clamp(slowRatio, Config.Combat.SlowMinRatio, Config.Combat.SlowMaxRatio)
	local clampedDuration = math.min(duration, Config.Combat.MaxCCDurationSeconds)
	local state = getOrCreateTargetState(target.Humanoid)

	table.insert(state.Slows, {
		Ratio = clampedRatio,
		ExpiresAt = os.clock() + clampedDuration,
	})

	recomputeTargetWalkSpeed(target.Humanoid, state)

	if target.Player ~= nil then
		self:SendStatusToPlayer(target.Player, Enums.CCTag.Slow, clampedDuration)
	end

	task.delay(clampedDuration + 0.05, function()
		if targetStates[target.Humanoid] ~= nil then
			recomputeTargetWalkSpeed(target.Humanoid, state)
		end
	end)
end

function CombatService:ApplyKnockback(target: CombatTarget, originPosition: Vector3, force: number)
	if target.Humanoid.Health <= 0 or isTargetInvulnerable(target) then
		return
	end
	if not isFiniteNumber(force) or force <= 0 then
		return
	end

	local rootPart = target.RootPart
	if rootPart.Anchored then
		return
	end

	local rawOffset = rootPart.Position - originPosition
	local planar = Vector3.new(rawOffset.X, 0, rawOffset.Z)
	local direction = if planar.Magnitude > 0.05 then planar.Unit else Vector3.new(0, 0, -1)

	local velocityScale = Config.Combat.KnockbackVelocityScale
	local upward = force * Config.Combat.KnockbackUpwardFactor * velocityScale
	local horizontal = direction * (force * velocityScale)
	local currentVel = rootPart.AssemblyLinearVelocity

	rootPart.AssemblyLinearVelocity = Vector3.new(
		horizontal.X,
		math.max(currentVel.Y, upward),
		horizontal.Z
	)

	if target.Player ~= nil then
		self:SendStatusToPlayer(target.Player, Enums.CCTag.Knockback, 0.35)
	end
end

function CombatService:ApplyBurn(target: CombatTarget, dps: number, duration: number, attacker: Player?)
	if target.Humanoid.Health <= 0 or isTargetInvulnerable(target) then
		return
	end
	if not isFiniteNumber(dps) or dps <= 0 or not isFiniteNumber(duration) or duration <= 0 then
		return
	end

	local clampedDuration = math.min(duration, Config.Combat.MaxCCDurationSeconds)
	local tickInterval = Config.Combat.BurnTickIntervalSeconds
	local ticks = math.max(1, math.floor(clampedDuration / tickInterval))
	local token = (activeBurnTokens[target.Humanoid] or 0) + 1
	activeBurnTokens[target.Humanoid] = token

	if target.Player ~= nil then
		self:SendStatusToPlayer(target.Player, "Burn", clampedDuration)
	end

	task.spawn(function()
		for _ = 1, ticks do
			task.wait(tickInterval)
			if activeBurnTokens[target.Humanoid] ~= token then
				return
			end
			if target.Humanoid.Parent == nil or target.Humanoid.Health <= 0 then
				return
			end
			self:ApplyDamage(target, dps * tickInterval, {
				Attacker = attacker,
				SkillId = "BurnDoT",
				Element = "PYRO",
				ApplyElementTag = false,
			})
		end
	end)
end

function CombatService:TriggerDuststorm(centerPosition: Vector3, attacker: Player?): string
	local dustConfig = Config.Combat.Duststorm
	local radius = dustConfig.Radius
	local duration = dustConfig.DurationSeconds

	spawnDuststormHazardZone(centerPosition, radius, duration)

	self:BroadcastSkillVFX({
		Kind = "ReactionDuststorm",
		SkillId = Enums.Reaction.Duststorm,
		Element = "TERRA",
		CasterUserId = if attacker ~= nil then attacker.UserId else 0,
		Origin = centerPosition,
		TargetPosition = centerPosition,
		Direction = Vector3.yAxis,
		Radius = radius,
		Duration = duration,
		ProjectileSpeed = nil,
	})

	local affectedTargets = self:FindTargetsInRadius(centerPosition, radius, attacker)
	for _, affected in affectedTargets do
		if dustConfig.BonusDamage > 0 then
			self:ApplyDamage(affected, dustConfig.BonusDamage, {
				Attacker = attacker,
				SkillId = Enums.Reaction.Duststorm,
				Element = nil,
				ApplyElementTag = false,
				HitPosition = centerPosition,
			})
		end

		self:ApplySlow(affected, dustConfig.SlowRatio, dustConfig.SlowDurationSeconds)

		if affected.Player ~= nil then
			self:SendStatusToPlayer(affected.Player, Enums.Reaction.Duststorm, dustConfig.BlindDurationSeconds)
			self:SendStatusToPlayer(affected.Player, dustConfig.BlindStatusName, dustConfig.BlindDurationSeconds)
		end

		affected.Model:SetAttribute("LastReaction", Enums.Reaction.Duststorm)
		updateDummyHealthLabel(affected.Model, affected.Humanoid)
	end

	-- Notify nearby players inside the Duststorm cloud who are allowed to be affected (or the caster for visual feedback if standing inside).
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			if (root.Position - centerPosition).Magnitude <= radius and player ~= attacker then
				if player:GetAttribute("IsSafeZone") ~= true then
					local pvpEnabled = Workspace:GetAttribute("PvPEnabled") == true
					local zone = player:GetAttribute("CurrentZone")
					local playerPvP = player:GetAttribute("PvPEnabled") == true
					if pvpEnabled or playerPvP or zone == Enums.Zone.Contested or zone == Enums.Zone.Deadzone then
						self:SendStatusToPlayer(player, Enums.Reaction.Duststorm, dustConfig.BlindDurationSeconds)
					end
				end
			end
		end
	end

	return Enums.Reaction.Duststorm
end

function CombatService:ApplyElementTag(target: CombatTarget, element: Element, attacker: Player?, hitPosition: Vector3?): string?
	if target.Humanoid.Health <= 0 then
		return nil
	end

	local state = getOrCreateTargetState(target.Humanoid)
	local now = os.clock()

	-- Prune expired element marks outside Config.ComboWindow.
	for existingElement, mark in state.Elements do
		if mark.ExpiresAt <= now then
			state.Elements[existingElement] = nil
		end
	end

	-- MVP Reaction Check: Duststorm = TERRA + AERO (in either order within Config.ComboWindow).
	local counterpart: Element? = nil
	if element == "TERRA" then
		counterpart = "AERO"
	elseif element == "AERO" then
		counterpart = "TERRA"
	end

	if counterpart ~= nil and state.Elements[counterpart] ~= nil then
		local reactionName = Enums.Reaction.Duststorm
		local immuneUntil = state.ReactionImmunityUntil[reactionName] or 0
		if now >= immuneUntil then
			state.Elements[counterpart] = nil
			state.Elements[element] = nil
			state.ReactionImmunityUntil[reactionName] = now + Config.Combat.Duststorm.ImmunityWindowSeconds
			syncElementAttributes(target.Model, state)
			updateDummyHealthLabel(target.Model, target.Humanoid)

			local center = hitPosition or target.RootPart.Position
			return self:TriggerDuststorm(center, attacker)
		end
	end

	state.Elements[element] = {
		Element = element,
		AppliedAt = now,
		ExpiresAt = now + Config.ComboWindow,
		Attacker = attacker,
	}

	syncElementAttributes(target.Model, state)
	updateDummyHealthLabel(target.Model, target.Humanoid)

	local windowDuration = Config.ComboWindow
	task.delay(windowDuration + 0.05, function()
		if targetStates[target.Humanoid] ~= nil and target.Model.Parent ~= nil then
			syncElementAttributes(target.Model, state)
			updateDummyHealthLabel(target.Model, target.Humanoid)
		end
	end)

	return nil
end

function CombatService:ApplyDamage(target: CombatTarget, rawAmount: number, context: DamageContext?): DamageResult
	if not isFiniteNumber(rawAmount) or rawAmount <= 0 or target.Humanoid.Health <= 0 then
		return {
			AppliedDamage = 0,
			RemainingHealth = math.max(0, target.Humanoid.Health),
			Killed = false,
			ReactionTriggered = nil,
		}
	end

	local attacker = if context ~= nil then context.Attacker else nil
	if not canAttackerDamageTarget(attacker, target) or isTargetInvulnerable(target) then
		return {
			AppliedDamage = 0,
			RemainingHealth = target.Humanoid.Health,
			Killed = false,
			ReactionTriggered = nil,
		}
	end

	local state = getOrCreateTargetState(target.Humanoid)
	local now = os.clock()
	state.LastCombatTagAt = now
	if attacker ~= nil then
		state.LastAttackerUserId = attacker.UserId
		attacker:SetAttribute("LastCombatAt", os.time())
		if target.Player == nil then
			recentNpcHitByAttacker[attacker] = {
				Position = target.RootPart.Position,
				Timestamp = now,
			}
		end
	end
	if target.Player ~= nil then
		target.Player:SetAttribute("LastCombatAt", os.time())
	end

	local mitigation = 0
	if target.Player ~= nil then
		mitigation = computePlayerDefenseMitigation(target.Player)
	end

	local finalDamage = math.max(1, math.round(rawAmount * (1 - mitigation)))
	target.Humanoid:TakeDamage(finalDamage)

	local remainingHealth = math.max(0, target.Humanoid.Health)
	local killed = remainingHealth <= 0
	if killed and attacker ~= nil and target.Player == nil then
		recentNpcHitByAttacker[attacker] = {
			Position = target.RootPart.Position,
			Timestamp = os.clock(),
		}
	end

	local reactionTriggered: string? = nil
	if
		not killed
		and context ~= nil
		and context.Element ~= nil
		and context.ApplyElementTag ~= false
	then
		reactionTriggered = self:ApplyElementTag(target, context.Element, attacker, context.HitPosition)
	end

	updateDummyHealthLabel(target.Model, target.Humanoid)

	return {
		AppliedDamage = finalDamage,
		RemainingHealth = remainingHealth,
		Killed = killed,
		ReactionTriggered = reactionTriggered,
	}
end

function CombatService:GetLastAttacker(humanoid: Humanoid): (Player?, number?)
	local state = targetStates[humanoid]
	if state == nil or state.LastAttackerUserId == nil then
		return nil, nil
	end
	local player = Players:GetPlayerByUserId(state.LastAttackerUserId)
	if player == nil then
		return nil, nil
	end
	local age = math.max(0, os.clock() - state.LastCombatTagAt)
	return player, age
end

function CombatService:SetBaseWalkSpeed(humanoid: Humanoid, baseSpeed: number)
	if not isFiniteNumber(baseSpeed) or baseSpeed < 0 then
		return
	end
	local state = getOrCreateTargetState(humanoid)
	state.BaseWalkSpeed = baseSpeed
	recomputeTargetWalkSpeed(humanoid, state)
end

function CombatService:GrantInvulnerability(humanoid: Humanoid, durationSeconds: number)
	if not isFiniteNumber(durationSeconds) or durationSeconds <= 0 or humanoid.Health <= 0 then
		return
	end
	local state = getOrCreateTargetState(humanoid)
	state.InvulnerableUntil = math.max(state.InvulnerableUntil, os.clock() + durationSeconds)
end

function CombatService:IsPlayerInvulnerable(player: Player): boolean
	local character = player.Character
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid == nil then
		return false
	end
	local state = targetStates[humanoid]
	return state ~= nil and state.InvulnerableUntil > os.clock()
end

function CombatService:GetRecentNpcHitPosition(attacker: Player, maxAgeSeconds: number?): Vector3?
	local entry = recentNpcHitByAttacker[attacker]
	if entry == nil then
		return nil
	end
	local limit = if type(maxAgeSeconds) == "number" and isFiniteNumber(maxAgeSeconds) then maxAgeSeconds else 3.0
	if (os.clock() - entry.Timestamp) <= limit then
		return entry.Position
	end
	return nil
end

local function spawnBasicAttackSlashVisual(origin: Vector3, flatDir: Vector3, comboStep: number, range: number)
	local slashCenter = origin + (flatDir * (range * 0.52)) + Vector3.new(0, 0.35, 0)
	local tiltRad = if comboStep == 1 then math.rad(16) elseif comboStep == 2 then math.rad(-18) else 0
	local slashPart = Instance.new("Part")
	slashPart.Name = `BasicSlash_{comboStep}`
	slashPart.Anchored = true
	slashPart.CanCollide = false
	slashPart.CanQuery = false
	slashPart.CanTouch = false
	slashPart.CastShadow = false
	slashPart.Material = Enum.Material.SmoothPlastic
	slashPart.Color = if comboStep == 3 then Color3.fromHex("#E5C158") else Color3.fromHex("#F5ECD7")
	slashPart.Transparency = if comboStep == 3 then 0.25 else 0.38
	slashPart.Size = if comboStep == 3
		then Vector3.new(6.8, 0.32, 3.8)
		else Vector3.new(5.6, 0.22, 3.0)
	slashPart.CFrame = CFrame.lookAt(slashCenter, slashCenter + flatDir, Vector3.yAxis) * CFrame.Angles(0, 0, tiltRad)
	slashPart.Parent = getEffectsFolder()
	Debris:AddItem(slashPart, 0.16)
end

local function spawnDodgeStepVisual(origin: Vector3, flatDir: Vector3)
	local ring = Instance.new("Part")
	ring.Name = "DodgeWindStep"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.SmoothPlastic
	ring.Color = Color3.fromHex("#F5ECD7")
	ring.Transparency = 0.45
	ring.Size = Vector3.new(0.18, 4.4, 4.4)
	ring.CFrame = CFrame.new(origin - Vector3.new(0, 2.2, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
	ring:SetAttribute("Direction", flatDir)
	ring.Parent = getEffectsFolder()
	Debris:AddItem(ring, 0.20)
end

function CombatService:TryBasicAttack(player: Player, targetDirection: Vector3): (boolean, string?)
	if typeof(targetDirection) ~= "Vector3" or not isFiniteVector3(targetDirection) then
		return false, "InvalidDirection"
	end
	if targetDirection.Magnitude > 10000 then
		return false, "DirectionOutOfBounds"
	end

	local character = player.Character
	if character == nil then
		return false, "NoCharacter"
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or rootPart == nil or not rootPart:IsA("BasePart") then
		return false, "CasterNotAlive"
	end

	local now = os.clock()
	local m1State = m1StatesByPlayer[player]
	if m1State == nil then
		m1State = {
			LastRemoteAt = 0,
			NextSwingReadyAt = 0,
			ComboStep = 0,
			LastSwingAt = 0,
		}
		m1StatesByPlayer[player] = m1State
	end

	if (m1State.NextSwingReadyAt - now) > Config.Combat.CooldownToleranceSeconds then
		return false, "OnCooldown"
	end

	local nextStep: number
	if m1State.ComboStep <= 0 or m1State.ComboStep >= 3 or (now - m1State.LastSwingAt) > M1_COMBO_RESET_SECONDS then
		nextStep = 1
	else
		nextStep = m1State.ComboStep + 1
	end

	local stepCooldown = M1_STEP_COOLDOWNS[nextStep] or 0.32
	local baseDamage = M1_STEP_DAMAGES[nextStep] or 12
	local meleeRange = M1_STEP_RANGES[nextStep] or 8.5

	m1State.ComboStep = nextStep
	m1State.LastSwingAt = now
	m1State.NextSwingReadyAt = now + stepCooldown

	local serverNow = Workspace:GetServerTimeNow()
	player:SetAttribute("M1ComboStep", nextStep)
	player:SetAttribute("M1CooldownEnd", serverNow + stepCooldown)

	local flatDir = Vector3.new(targetDirection.X, 0, targetDirection.Z)
	if flatDir.Magnitude <= 0.05 then
		local look = rootPart.CFrame.LookVector
		flatDir = Vector3.new(look.X, 0, look.Z)
	end
	flatDir = if flatDir.Magnitude > 0.01 then flatDir.Unit else Vector3.new(0, 0, -1)

	local origin = rootPart.Position
	local scaledDamage = baseDamage * computePlayerMeleeMultiplier(player)

	spawnBasicAttackSlashVisual(origin, flatDir, nextStep, meleeRange)
	self:BroadcastSkillVFX(({
		Kind = "BasicAttack",
		SkillId = `BasicAttack_{nextStep}`,
		Element = "AERO",
		CasterUserId = player.UserId,
		Origin = origin,
		TargetPosition = origin + (flatDir * meleeRange),
		Direction = flatDir,
		Radius = meleeRange,
		Duration = 0.18,
		ProjectileSpeed = nil,
	} :: any))

	local candidates = self:FindTargetsInRadius(origin, meleeRange, player)
	for _, target in candidates do
		local offset = target.RootPart.Position - origin
		if math.abs(offset.Y) <= M1_VERTICAL_TOLERANCE then
			local planarOffset = Vector3.new(offset.X, 0, offset.Z)
			local planarDist = planarOffset.Magnitude
			local inCone = planarDist <= M1_POINT_BLANK_RADIUS
				or (planarDist <= meleeRange and planarOffset.Unit:Dot(flatDir) >= M1_CONE_MIN_DOT)
			if inCone then
				local result = self:ApplyDamage(target, scaledDamage, {
					Attacker = player,
					SkillId = `BasicAttack_{nextStep}`,
					Element = nil,
					ApplyElementTag = false,
					HitPosition = target.RootPart.Position,
				})
				if nextStep == 3 and result.AppliedDamage > 0 and not result.Killed then
					self:ApplyKnockback(target, origin, M1_FINISHER_KNOCKBACK)
				end
			end
		end
	end

	return true, nil
end

function CombatService:TryDodge(player: Player, moveDirection: Vector3): (boolean, string?)
	if typeof(moveDirection) ~= "Vector3" or not isFiniteVector3(moveDirection) then
		return false, "InvalidDirection"
	end
	if moveDirection.Magnitude > 10000 then
		return false, "DirectionOutOfBounds"
	end

	local character = player.Character
	if character == nil then
		return false, "NoCharacter"
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if
		humanoid == nil
		or humanoid.Health <= 0
		or humanoid.PlatformStand
		or humanoid.Sit
		or rootPart == nil
		or not rootPart:IsA("BasePart")
		or rootPart.Anchored
	then
		return false, "CannotDodge"
	end

	local now = os.clock()
	local dodgeState = dodgeStatesByPlayer[player]
	if dodgeState == nil then
		dodgeState = {
			LastRemoteAt = 0,
			ReadyAt = 0,
		}
		dodgeStatesByPlayer[player] = dodgeState
	end

	if (dodgeState.ReadyAt - now) > Config.Combat.CooldownToleranceSeconds then
		return false, "OnCooldown"
	end

	dodgeState.ReadyAt = now + DODGE_COOLDOWN_SECONDS

	local flatDir = Vector3.new(moveDirection.X, 0, moveDirection.Z)
	if flatDir.Magnitude <= 0.05 then
		local move = humanoid.MoveDirection
		flatDir = Vector3.new(move.X, 0, move.Z)
	end
	if flatDir.Magnitude <= 0.05 then
		local look = rootPart.CFrame.LookVector
		flatDir = Vector3.new(look.X, 0, look.Z)
	end
	flatDir = if flatDir.Magnitude > 0.01 then flatDir.Unit else Vector3.new(0, 0, -1)

	local startPos = rootPart.Position
	local obstacleParams = RaycastParams.new()
	obstacleParams.FilterType = Enum.RaycastFilterType.Exclude
	obstacleParams.FilterDescendantsInstances = { character, getEffectsFolder() }
	obstacleParams.IgnoreWater = true

	local forwardHit = Workspace:Raycast(startPos, flatDir * DODGE_DISTANCE, obstacleParams)
	local safeDistance = if forwardHit ~= nil
		then math.max(0, forwardHit.Distance - Config.Combat.DashGroundClearance)
		else DODGE_DISTANCE
	local safeDestination = startPos + (flatDir * safeDistance)

	self:GrantInvulnerability(humanoid, DODGE_IFRAME_SECONDS)

	local serverNow = Workspace:GetServerTimeNow()
	player:SetAttribute("DodgeCooldownEnd", serverNow + DODGE_COOLDOWN_SECONDS)
	player:SetAttribute("DodgeIFrameUntil", serverNow + DODGE_IFRAME_SECONDS)
	player:SetAttribute("SkillDashUntil", now + DODGE_DURATION_SECONDS + 0.30)

	self:SendStatusToPlayer(player, "Dodge", DODGE_IFRAME_SECONDS)
	spawnDodgeStepVisual(startPos, flatDir)
	self:BroadcastSkillVFX(({
		Kind = "Dodge",
		SkillId = "Dodge",
		Element = "AERO",
		CasterUserId = player.UserId,
		Origin = startPos,
		TargetPosition = safeDestination,
		Direction = flatDir,
		Radius = 3.5,
		Duration = DODGE_DURATION_SECONDS,
		ProjectileSpeed = nil,
	} :: any))

	local okOwner, owner = pcall(function()
		return rootPart:GetNetworkOwner()
	end)
	if okOwner and owner == nil then
		if safeDistance > 0.5 then
			rootPart.CFrame = CFrame.lookAt(safeDestination, safeDestination + flatDir, Vector3.yAxis)
			rootPart.AssemblyLinearVelocity = flatDir * 22
		end
	else
		-- Authoritative post-roll wall sanity guard in case client velocity encounters an obstacle desync.
		task.delay(DODGE_DURATION_SECONDS + 0.05, function()
			if rootPart.Parent == nil or humanoid.Health <= 0 then
				return
			end
			local delta = rootPart.Position - startPos
			local planarDelta = Vector3.new(delta.X, 0, delta.Z)
			if planarDelta.Magnitude > 0.5 and planarDelta.Magnitude <= (DODGE_DISTANCE + 10) then
				local wallCheck = Workspace:Raycast(startPos, planarDelta, obstacleParams)
				if wallCheck ~= nil then
					local clampedDist = math.max(0, wallCheck.Distance - Config.Combat.DashGroundClearance)
					local clampedPos = startPos + (planarDelta.Unit * clampedDist)
					rootPart.CFrame = CFrame.lookAt(
						Vector3.new(clampedPos.X, rootPart.Position.Y, clampedPos.Z),
						Vector3.new(clampedPos.X, rootPart.Position.Y, clampedPos.Z) + flatDir,
						Vector3.yAxis
					)
					rootPart.AssemblyLinearVelocity = Vector3.zero
				end
			end
		end)
	end

	return true, nil
end

local function handleBasicAttackRemote(player: Player, rawTargetDirection: any)
	local now = os.clock()
	local state = m1StatesByPlayer[player]
	if state ~= nil and (now - state.LastRemoteAt) < M1_RATE_LIMIT_SECONDS then
		return
	end
	if state == nil then
		state = {
			LastRemoteAt = now,
			NextSwingReadyAt = 0,
			ComboStep = 0,
			LastSwingAt = 0,
		}
		m1StatesByPlayer[player] = state
	else
		state.LastRemoteAt = now
	end

	if typeof(rawTargetDirection) ~= "Vector3" then
		return
	end
	CombatService:TryBasicAttack(player, rawTargetDirection)
end

local function handleDodgeRemote(player: Player, rawMoveDirection: any)
	local now = os.clock()
	local state = dodgeStatesByPlayer[player]
	if state ~= nil and (now - state.LastRemoteAt) < DODGE_RATE_LIMIT_SECONDS then
		return
	end
	if state == nil then
		state = {
			LastRemoteAt = now,
			ReadyAt = 0,
		}
		dodgeStatesByPlayer[player] = state
	else
		state.LastRemoteAt = now
	end

	if typeof(rawMoveDirection) ~= "Vector3" then
		return
	end
	CombatService:TryDodge(player, rawMoveDirection)
end

function CombatService:IsInCombat(player: Player): boolean
	local character = player.Character
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid ~= nil then
		local state = targetStates[humanoid]
		if state ~= nil and (os.clock() - state.LastCombatTagAt) < Config.CombatLogSeconds then
			return true
		end
	end

	local lastCombatAttr = player:GetAttribute("LastCombatAt")
	if type(lastCombatAttr) == "number" and (os.time() - lastCombatAttr) < Config.CombatLogSeconds then
		return true
	end

	return false
end

-- Studio-only debug helper: restores full HP and clears active CC (Slows, Burn DoT, Element marks, knockback velocity).
function CombatService:DebugHealAndClearStatus(player: Player): (boolean, number, string?)
	if not RunService:IsStudio() then
		return false, 0, "StudioOnly"
	end

	if player.Parent ~= Players then
		return false, 0, "PlayerNotInGame"
	end

	local character = player.Character
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil
	local rootPart = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	if character == nil or humanoid == nil or humanoid.Health <= 0 then
		return false, 0, "CharacterNotAlive"
	end

	activeBurnTokens[humanoid] = (activeBurnTokens[humanoid] or 0) + 1

	local state = getOrCreateTargetState(humanoid)
	table.clear(state.Slows)
	table.clear(state.Elements)
	state.LastCombatTagAt = 0
	state.InvulnerableUntil = 0
	player:SetAttribute("LastCombatAt", 0)

	recomputeTargetWalkSpeed(humanoid, state)
	syncElementAttributes(character, state)

	humanoid.PlatformStand = false
	humanoid.Sit = false

	if rootPart ~= nil and rootPart:IsA("BasePart") and not rootPart.Anchored then
		rootPart.AssemblyLinearVelocity = Vector3.zero
		rootPart.AssemblyAngularVelocity = Vector3.zero
	end

	humanoid.Health = humanoid.MaxHealth

	local statusRemote = applyStatusRemote
	if statusRemote ~= nil then
		statusRemote:FireClient(player, "ClearAll", 0)
	end

	return true, humanoid.MaxHealth, nil
end

local function buildTrainingDummyModel(dummyName: string, spawnPosition: Vector3): Model
	local model = Instance.new("Model")
	model.Name = dummyName
	model:SetAttribute("IsTrainingDummy", true)
	model:SetAttribute("ActiveElements", "")

	local rootPart = Instance.new("Part")
	rootPart.Name = "HumanoidRootPart"
	rootPart.Size = Vector3.new(2.2, 2.2, 1.2)
	rootPart.Position = spawnPosition
	rootPart.Anchored = false
	rootPart.CanCollide = true
	rootPart.Transparency = 1
	rootPart.Parent = model

	local torso = Instance.new("Part")
	torso.Name = "Torso"
	torso.Size = Vector3.new(2.4, 3.2, 1.4)
	torso.CFrame = rootPart.CFrame
	torso.Anchored = false
	torso.CanCollide = true
	torso.Material = Enum.Material.Metal
	torso.Color = Color3.fromHex("#1F2738")
	torso.Parent = model

	local coreAccent = Instance.new("Part")
	coreAccent.Name = "CoreStrip"
	coreAccent.Size = Vector3.new(1.2, 1.6, 1.46)
	coreAccent.CFrame = torso.CFrame
	coreAccent.Anchored = false
	coreAccent.CanCollide = false
	coreAccent.Material = Enum.Material.Neon
	coreAccent.Color = Color3.fromHex("#00D4FF")
	coreAccent.Parent = model

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(1.5, 1.5, 1.5)
	head.CFrame = rootPart.CFrame * CFrame.new(0, 2.5, 0)
	head.Anchored = false
	head.CanCollide = true
	head.Material = Enum.Material.SmoothPlastic
	head.Color = Color3.fromHex("#2B354D")
	head.Parent = model

	local baseAnchor = Instance.new("Part")
	baseAnchor.Name = "PedestalAnchor"
	baseAnchor.Shape = Enum.PartType.Cylinder
	baseAnchor.Size = Vector3.new(0.4, 3.6, 3.6)
	baseAnchor.CFrame = CFrame.new(spawnPosition - Vector3.new(0, 2.6, 0)) * CFrame.Angles(0, 0, math.rad(90))
	baseAnchor.Anchored = true
	baseAnchor.CanCollide = true
	baseAnchor.Material = Enum.Material.Slate
	baseAnchor.Color = Color3.fromHex("#121722")
	baseAnchor.Parent = model

	local function weldParts(partA: BasePart, partB: BasePart)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = partA
		weld.Part1 = partB
		weld.Parent = partA
	end

	weldParts(rootPart, torso)
	weldParts(torso, coreAccent)
	weldParts(torso, head)

	-- Elastic tether keeps the dummy upright near its training pad while still letting Knockback visibly shove it!
	local anchorAttachment = Instance.new("Attachment")
	anchorAttachment.Name = "PadAttach"
	anchorAttachment.Position = Vector3.new(0, 0, 0)
	anchorAttachment.Parent = baseAnchor

	local rootAttachment = Instance.new("Attachment")
	rootAttachment.Name = "RootAttach"
	rootAttachment.Parent = rootPart

	local alignPos = Instance.new("AlignPosition")
	alignPos.Attachment0 = rootAttachment
	alignPos.Attachment1 = anchorAttachment
	alignPos.Mode = Enum.PositionAlignmentMode.OneAttachment
	alignPos.Position = spawnPosition
	alignPos.MaxForce = 4500
	alignPos.Responsiveness = 7
	alignPos.Parent = rootPart

	local alignOri = Instance.new("AlignOrientation")
	alignOri.Attachment0 = rootAttachment
	alignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignOri.CFrame = CFrame.new()
	alignOri.MaxTorque = 25000
	alignOri.Responsiveness = 18
	alignOri.Parent = rootPart

	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = Config.Combat.TrainingDummy.MaxHealth
	humanoid.Health = Config.Combat.TrainingDummy.MaxHealth
	humanoid.WalkSpeed = Config.Combat.DefaultWalkSpeed
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.Parent = model

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "StatusBillboard"
	billboard.Adornee = head
	billboard.Size = UDim2.fromOffset(170, 56)
	billboard.StudsOffset = Vector3.new(0, 2.4, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 120
	billboard.Parent = head

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "TitleLabel"
	titleLabel.Size = UDim2.new(1, 0, 0, 18)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextSize = 13
	titleLabel.TextColor3 = Color3.fromHex("#EAEEF7")
	titleLabel.TextStrokeTransparency = 0.35
	titleLabel.Text = dummyName
	titleLabel.Parent = billboard

	local hpLabel = Instance.new("TextLabel")
	hpLabel.Name = "HealthLabel"
	hpLabel.Position = UDim2.fromOffset(0, 18)
	hpLabel.Size = UDim2.new(1, 0, 0, 18)
	hpLabel.BackgroundTransparency = 1
	hpLabel.Font = Enum.Font.GothamMedium
	hpLabel.TextSize = 12
	hpLabel.TextColor3 = Color3.fromHex("#39FF14")
	hpLabel.TextStrokeTransparency = 0.35
	hpLabel.Parent = billboard

	local elemLabel = Instance.new("TextLabel")
	elemLabel.Name = "ElementLabel"
	elemLabel.Position = UDim2.fromOffset(0, 36)
	elemLabel.Size = UDim2.new(1, 0, 0, 16)
	elemLabel.BackgroundTransparency = 1
	elemLabel.Font = Enum.Font.Code
	elemLabel.TextSize = 11
	elemLabel.TextColor3 = Color3.fromHex("#00D4FF")
	elemLabel.TextStrokeTransparency = 0.35
	elemLabel.Parent = billboard

	model.PrimaryPart = rootPart
	updateDummyHealthLabel(model, humanoid)

	humanoid.HealthChanged:Connect(function()
		updateDummyHealthLabel(model, humanoid)
	end)

	return model
end

function CombatService:SpawnTrainingDummy(dummyName: string, spawnPosition: Vector3): Model
	local container = dummyFolder
	if container == nil or container.Parent ~= Workspace then
		local existing = Workspace:FindFirstChild(Config.Combat.TrainingDummy.FolderName)
		if existing ~= nil and existing:IsA("Folder") then
			container = existing
		else
			local created = Instance.new("Folder")
			created.Name = Config.Combat.TrainingDummy.FolderName
			created.Parent = Workspace
			container = created
		end
		dummyFolder = container
	end

	local existingModel = (container :: Folder):FindFirstChild(dummyName)
	if existingModel ~= nil then
		existingModel:Destroy()
	end

	local model = buildTrainingDummyModel(dummyName, spawnPosition)
	model.Parent = container

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		getOrCreateTargetState(humanoid)
		humanoid.Died:Connect(function()
			updateDummyHealthLabel(model, humanoid)
			task.delay(Config.Combat.TrainingDummy.RespawnDelaySeconds, function()
				if container ~= nil and container.Parent == Workspace then
					self:SpawnTrainingDummy(dummyName, spawnPosition)
				end
			end)
		end)
	end

	return model
end

local function ensureStudioTrainingGround()
	if not RunService:IsStudio() or not Config.Combat.TrainingDummy.SpawnInStudio then
		return
	end

	-- Ensure a solid dark floor exists in empty Studio places so dummies and players don't fall into the void.
	local hasFloor = Workspace:FindFirstChild("Baseplate") ~= nil or Workspace:FindFirstChild("Terrain") ~= nil
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate == nil or not baseplate:IsA("BasePart") then
		local existingPad = Workspace:FindFirstChild("StudioCombatFloor")
		if existingPad == nil and (not hasFloor or Workspace:FindFirstChildOfClass("Part") == nil) then
			local floor = Instance.new("Part")
			floor.Name = "StudioCombatFloor"
			floor.Size = Vector3.new(256, 2, 256)
			floor.Position = Vector3.new(0, -1, 0)
			floor.Anchored = true
			floor.Material = Enum.Material.Slate
			floor.Color = Color3.fromHex("#0E121B")
			floor.Parent = Workspace
		end
	end

	for _, entry in Config.Combat.TrainingDummy.Spawns do
		CombatService:SpawnTrainingDummy(entry.Name, entry.Position)
	end

	print(
		`[CombatService] Spawned {#Config.Combat.TrainingDummy.Spawns} Studio Training Dummies for Fase 2 CT & Duststorm testing.`
	)
end

function CombatService:OnPlayerDied(callback: PlayerDiedCallback)
	table.insert(playerDiedCallbacks, callback)
end

local function bindPlayerCharacter(player: Player, character: Model)
	local humanoidInst = character:WaitForChild("Humanoid", 5)
	if humanoidInst == nil or not humanoidInst:IsA("Humanoid") then
		return
	end
	local humanoid = humanoidInst :: Humanoid
	getOrCreateTargetState(humanoid)

	local handled = false
	humanoid.Died:Connect(function()
		if handled then
			return
		end
		handled = true

		local root = character:FindFirstChild("HumanoidRootPart")
		local deathPosition = if root ~= nil and root:IsA("BasePart") then root.Position else character:GetPivot().Position
		local zoneName = ZoneService:GetPlayerZone(player)
		local killer = CombatService:GetLastAttacker(humanoid)

		for _, callback in playerDiedCallbacks do
			local ok, err = pcall(callback, player, deathPosition, zoneName, killer)
			if not ok then
				warn(`[CombatService] OnPlayerDied callback failed for {player.Name}: {err}`)
			end
		end
	end)
end

local function bindPlayer(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		bindPlayerCharacter(player, character)
	end)
	if player.Character ~= nil then
		task.spawn(bindPlayerCharacter, player, player.Character)
	end
end

function CombatService:Init(_services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	ensureRemotes()
	getEffectsFolder()
end

function CombatService:Start()
	if isStarted then
		return
	end
	isStarted = true

	ensureRemotes()

	if basicAttackRemote ~= nil then
		basicAttackRemote.OnServerEvent:Connect(handleBasicAttackRemote)
	end
	if dodgeRemote ~= nil then
		dodgeRemote.OnServerEvent:Connect(handleDodgeRemote)
	end

	Players.PlayerAdded:Connect(bindPlayer)
	for _, player in Players:GetPlayers() do
		bindPlayer(player)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		m1StatesByPlayer[player] = nil
		dodgeStatesByPlayer[player] = nil
		recentNpcHitByAttacker[player] = nil
	end)

	ensureStudioTrainingGround()
end

return CombatService
