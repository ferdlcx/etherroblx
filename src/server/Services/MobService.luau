--!strict
-- Server-authoritative Mob Spawner, Respawner, and Patrol/Aggro/Attack AI (Phase 3.2 — HxH Natural Adventure Theme):
-- Spawns 2 mob archetypes (Forest Beast [key: DroneStalker], Canyon Bandit [key: SentinelBrute]) across Frontier Sector & Contested Zone
-- plus 1 ContestedMiniBoss (Ruin Guardian [key: ContestedMiniBoss]) in Contested Zone using ServerStorage.MobPrefabs.
-- Preserves 3.1 prefab/spawn keys while presenting HxH world display names. Connects all damage/CC through CombatService and rewards through DropService.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))

local MobPrefabBuilder = require(script.Parent.Parent.Prefabs.MobPrefabBuilder)
local CombatService = require(script.Parent:WaitForChild("CombatService"))
local DropService = require(script.Parent:WaitForChild("DropService"))
local WorldBuilderService = require(script.Parent:WaitForChild("WorldBuilderService"))
local ZoneService = require(script.Parent:WaitForChild("ZoneService"))

export type MobArchetypeId = MobPrefabBuilder.MobArchetypeId
export type AIState = "Patrol" | "Chase" | "Return"

type SpawnSlot = {
	SlotId: string,
	Marker: BasePart?,
	ZoneName: string,
	ArchetypeId: MobArchetypeId,
	IsMiniBoss: boolean,
	HomePosition: Vector3,
	ShouldRespawn: boolean?,
}

type ActiveMob = {
	Slot: SpawnSlot,
	Model: Model,
	Humanoid: Humanoid,
	RootPart: BasePart,
	ArchetypeId: MobArchetypeId,
	DisplayName: string,
	ZoneName: string,
	IsMiniBoss: boolean,
	HomePosition: Vector3,
	MaxHealth: number,
	PatrolSpeed: number,
	ChaseSpeed: number,
	PatrolRadius: number,
	AggroRange: number,
	LeashRange: number,
	AttackRange: number,
	AttackDamage: number,
	AttackCooldownSeconds: number,
	AttackWindupSeconds: number,
	KnockbackForce: number,
	RespawnSeconds: number,
	AccentColor: Color3,
	State: AIState,
	TargetPlayer: Player?,
	PatrolDestination: Vector3?,
	NextPatrolMoveAt: number,
	NextAttackAt: number,
	NextSlamAt: number,
	IsAttacking: boolean,
	IsDead: boolean,
}

local VALID_ARCHETYPES: { [string]: MobArchetypeId } = {
	DroneStalker = "DroneStalker",
	SentinelBrute = "SentinelBrute",
	ContestedMiniBoss = "ContestedMiniBoss",
}

local DEFAULT_MOB_DISPLAY_NAMES: { [MobArchetypeId]: string } = {
	DroneStalker = "Forest Beast",
	SentinelBrute = "Canyon Bandit",
	ContestedMiniBoss = "Ruin Guardian",
}

local MOB_TYPE_ALIASES: { [string]: MobArchetypeId } = {
	dronestalker = "DroneStalker",
	forestbeast = "DroneStalker",
	beast = "DroneStalker",
	stalker = "DroneStalker",
	["1"] = "DroneStalker",
	sentinelbrute = "SentinelBrute",
	canyonbandit = "SentinelBrute",
	bandit = "SentinelBrute",
	brute = "SentinelBrute",
	["2"] = "SentinelBrute",
	contestedminiboss = "ContestedMiniBoss",
	ruinguardian = "ContestedMiniBoss",
	guardian = "ContestedMiniBoss",
	miniboss = "ContestedMiniBoss",
	boss = "ContestedMiniBoss",
	["3"] = "ContestedMiniBoss",
}

local MobService = {}

local activeMobsFolder: Folder? = nil
local prefabsFolder: Folder? = nil
local spawnSlots: { SpawnSlot } = {}
local activeMobsBySlot: { [string]: ActiveMob } = {}
local nextDebugMobSerial = 0
local rng = Random.new()
local isInitialized = false
local isStarted = false

local function getActiveMobsFolder(): Folder
	local cached = activeMobsFolder
	if cached ~= nil and cached.Parent == Workspace then
		return cached
	end

	local existing = Workspace:FindFirstChild(Config.Mobs.FolderName)
	if existing ~= nil and existing:IsA("Folder") then
		activeMobsFolder = existing
		return existing
	end

	local created = Instance.new("Folder")
	created.Name = Config.Mobs.FolderName
	created.Parent = Workspace
	activeMobsFolder = created
	return created
end

local function cloneMobPrefab(archetypeId: MobArchetypeId): Model
	local storageFolder = prefabsFolder
	if storageFolder == nil or storageFolder.Parent ~= ServerStorage then
		storageFolder = MobPrefabBuilder.EnsureServerStoragePrefabs()
		prefabsFolder = storageFolder
	end

	local template = storageFolder:FindFirstChild(archetypeId)
	if template ~= nil and template:IsA("Model") then
		return template:Clone()
	end

	return MobPrefabBuilder.BuildMobModel(archetypeId)
end

local function applyMobOverheadDisplayName(model: Model, displayName: string, isMiniBoss: boolean)
	local head = model:FindFirstChild("Head")
	if head == nil then
		return
	end

	local billboard = head:FindFirstChild("OverheadStatusBar")
	if billboard == nil or not billboard:IsA("BillboardGui") then
		return
	end

	local container = billboard:FindFirstChild("Container")
	local rootUi: Instance = if container ~= nil then container else billboard

	if container ~= nil and container:IsA("Frame") then
		container.BackgroundColor3 = Color3.fromHex("#23262E")
		local stroke = container:FindFirstChildOfClass("UIStroke")
		if stroke ~= nil then
			stroke.Color = if isMiniBoss then Color3.fromHex("#E5C158") else Color3.fromHex("#6E768A")
		end
	end

	local textLabels: { TextLabel } = {}
	for _, desc in rootUi:GetDescendants() do
		if desc:IsA("TextLabel") then
			table.insert(textLabels, desc)
		end
	end

	local upperName = string.upper(displayName)
	if #textLabels == 1 then
		local lbl = textLabels[1]
		lbl.Font = Enum.Font.GothamBold
		lbl.TextColor3 = if isMiniBoss then Color3.fromHex("#F5ECD7") else Color3.fromHex("#EFE6D5")
		lbl.Text = if isMiniBoss then `MINI-BOSS • {upperName}` else upperName
	elseif #textLabels >= 2 then
		local assignedName = false
		for _, lbl in textLabels do
			local lower = string.lower(lbl.Name)
			if string.find(lower, "name") ~= nil or string.find(lower, "title") ~= nil then
				lbl.Font = Enum.Font.GothamBold
				lbl.TextColor3 = Color3.fromHex("#F5ECD7")
				lbl.Text = upperName
				assignedName = true
			elseif
				string.find(lower, "tag") ~= nil
				or string.find(lower, "tier") ~= nil
				or string.find(lower, "role") ~= nil
				or string.find(lower, "sub") ~= nil
				or string.find(lower, "boss") ~= nil
			then
				lbl.Font = Enum.Font.GothamSemibold
				lbl.TextColor3 = if isMiniBoss then Color3.fromHex("#E5C158") else Color3.fromHex("#CBD2E1")
				lbl.Text = if isMiniBoss then "MINI-BOSS" else "WILD FOE"
			end
		end
		if not assignedName then
			textLabels[1].Text = if isMiniBoss then `MINI-BOSS • {upperName}` else upperName
		end
	end
end

local function updateMobOverheadBar(model: Model, humanoid: Humanoid, accentColor: Color3)
	local head = model:FindFirstChild("Head")
	if head == nil then
		return
	end

	local billboard = head:FindFirstChild("OverheadStatusBar")
	if billboard == nil or not billboard:IsA("BillboardGui") then
		return
	end

	if humanoid.Health <= 0 then
		billboard.Enabled = false
		return
	end

	local container = billboard:FindFirstChild("Container")
	local barBg = if container ~= nil then container:FindFirstChild("HealthBarBg") else nil
	local fill = if barBg ~= nil then barBg:FindFirstChild("HealthFill") else nil
	if fill ~= nil and fill:IsA("Frame") then
		local ratio = math.clamp(humanoid.Health / math.max(1, humanoid.MaxHealth), 0, 1)
		fill.Size = UDim2.fromScale(ratio, 1)
		fill.BackgroundColor3 = if ratio <= 0.25 then Color3.fromHex("#D94B5A") else accentColor
	end
end

local function spawnAttackTelegraphRing(position: Vector3, radius: number, duration: number, color: Color3)
	local ring = Instance.new("Part")
	ring.Name = "MobAttackTelegraph"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.12, radius * 2, radius * 2)
	ring.CFrame = CFrame.new(position.X, position.Y, position.Z) * CFrame.Angles(0, 0, math.rad(90))
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.SmoothPlastic
	ring.Color = color
	ring.Transparency = 0.45
	ring.Parent = CombatService:GetEffectsFolder()

	Debris:AddItem(ring, duration)
end

local function flashMobCore(model: Model, flashColor: Color3, restoreColor: Color3, duration: number)
	local core = model:FindFirstChild("CorePart", true)
	if core ~= nil and core:IsA("BasePart") then
		core.Color = flashColor
		task.delay(duration, function()
			if core.Parent ~= nil then
				core.Color = restoreColor
			end
		end)
	end
end

local function getAlivePlayerRoot(player: Player): (BasePart?, Humanoid?)
	if player.Parent ~= Players then
		return nil, nil
	end
	if ZoneService:IsPlayerInSafeZone(player) then
		return nil, nil
	end

	local character = player.Character
	if character == nil then
		return nil, nil
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil, nil
	end

	return root, humanoid
end

local function acquireTargetForMob(mob: ActiveMob): (Player?, BasePart?)
	local mobPos = mob.RootPart.Position

	-- 1. Immediate aggro response if a player recently damaged this mob from range (e.g. Flame projectile).
	local recentAttacker, hitAge = CombatService:GetLastAttacker(mob.Humanoid)
	if recentAttacker ~= nil and hitAge ~= nil and hitAge <= Config.Mobs.AggroMemorySeconds then
		local attackerRoot = getAlivePlayerRoot(recentAttacker)
		if attackerRoot ~= nil then
			local homeDist = (attackerRoot.Position - mob.HomePosition).Magnitude
			if homeDist <= (mob.LeashRange * 1.25) then
				return recentAttacker, attackerRoot
			end
		end
	end

	-- 2. Keep current target while valid and within leash bounds.
	if mob.TargetPlayer ~= nil then
		local currentRoot = getAlivePlayerRoot(mob.TargetPlayer)
		if currentRoot ~= nil then
			local homeDist = (currentRoot.Position - mob.HomePosition).Magnitude
			local mobDist = (currentRoot.Position - mobPos).Magnitude
			if homeDist <= mob.LeashRange and mobDist <= (mob.LeashRange + 6) then
				return mob.TargetPlayer, currentRoot
			end
		end
	end

	-- 3. Scan for nearest valid player inside aggro range & matching non-safe zone.
	local bestPlayer: Player? = nil
	local bestRoot: BasePart? = nil
	local bestDist = mob.AggroRange

	for _, player in Players:GetPlayers() do
		local playerZone = ZoneService:GetPlayerZone(player)
		if playerZone == mob.ZoneName then
			local playerRoot = getAlivePlayerRoot(player)
			if playerRoot ~= nil then
				local distFromMob = (playerRoot.Position - mobPos).Magnitude
				local distFromHome = (playerRoot.Position - mob.HomePosition).Magnitude
				if distFromMob <= bestDist and distFromHome <= mob.LeashRange then
					bestDist = distFromMob
					bestPlayer = player
					bestRoot = playerRoot
				end
			end
		end
	end

	return bestPlayer, bestRoot
end

local function executeBasicAttack(mob: ActiveMob, targetPlayer: Player)
	local now = os.clock()
	mob.IsAttacking = true
	mob.NextAttackAt = now + mob.AttackCooldownSeconds

	flashMobCore(mob.Model, Color3.fromHex("#FF4D6D"), mob.AccentColor, mob.AttackWindupSeconds)

	task.delay(mob.AttackWindupSeconds, function()
		mob.IsAttacking = false
		if mob.IsDead or mob.Humanoid.Health <= 0 or mob.Model.Parent == nil then
			return
		end

		local targetRoot = getAlivePlayerRoot(targetPlayer)
		if targetRoot == nil then
			return
		end

		local distance = (targetRoot.Position - mob.RootPart.Position).Magnitude
		if distance > (mob.AttackRange + 3.2) then
			return
		end

		local combatTarget = CombatService:ResolveTargetFromPart(targetRoot)
		if combatTarget == nil or combatTarget.Player ~= targetPlayer then
			return
		end

		local result = CombatService:ApplyDamage(combatTarget, mob.AttackDamage, {
			Attacker = nil,
			SkillId = `MobMelee_{mob.ArchetypeId}`,
			Element = nil,
			ApplyElementTag = false,
			HitPosition = targetRoot.Position,
		})

		if result.AppliedDamage > 0 and not result.Killed and mob.KnockbackForce > 0 then
			CombatService:ApplyKnockback(combatTarget, mob.RootPart.Position, mob.KnockbackForce)
		end
	end)
end

local function executeMiniBossCraterSlam(mob: ActiveMob)
	local bossCfg = Config.Mobs.Archetypes.ContestedMiniBoss
	local slamRadius = bossCfg.SlamRadius
	local windup = bossCfg.SlamWindupSeconds
	local now = os.clock()

	mob.IsAttacking = true
	mob.NextSlamAt = now + bossCfg.SlamCooldownSeconds
	mob.NextAttackAt = math.max(mob.NextAttackAt, now + windup + 0.65)

	local groundY = mob.HomePosition.Y
	local slamCenter = Vector3.new(mob.RootPart.Position.X, groundY + 0.12, mob.RootPart.Position.Z)
	local telegraphColor = Color3.fromHex("#FFB020")

	-- Brief pause while charging the crater slam so players can dash clear.
	mob.Humanoid:MoveTo(mob.RootPart.Position)
	flashMobCore(mob.Model, Color3.fromHex("#FFD700"), mob.AccentColor, windup)
	spawnAttackTelegraphRing(slamCenter, slamRadius, windup, telegraphColor)

	task.delay(windup, function()
		mob.IsAttacking = false
		if mob.IsDead or mob.Humanoid.Health <= 0 or mob.Model.Parent == nil then
			return
		end

		spawnAttackTelegraphRing(slamCenter, slamRadius * 1.04, 0.22, Color3.fromHex("#FF1E42"))

		for _, player in Players:GetPlayers() do
			local playerRoot = getAlivePlayerRoot(player)
			if playerRoot ~= nil then
				local planarDelta = Vector3.new(
					playerRoot.Position.X - slamCenter.X,
					0,
					playerRoot.Position.Z - slamCenter.Z
				)
				if planarDelta.Magnitude <= slamRadius and math.abs(playerRoot.Position.Y - slamCenter.Y) <= 14 then
					local combatTarget = CombatService:ResolveTargetFromPart(playerRoot)
					if combatTarget ~= nil and combatTarget.Player == player then
						local res = CombatService:ApplyDamage(combatTarget, bossCfg.SlamDamage, {
							Attacker = nil,
							SkillId = "CraterWardenSlam",
							Element = "TERRA",
							ApplyElementTag = false,
							HitPosition = slamCenter,
						})
						if res.AppliedDamage > 0 and not res.Killed then
							CombatService:ApplySlow(
								combatTarget,
								bossCfg.SlamSlowRatio,
								bossCfg.SlamSlowDurationSeconds
							)
							CombatService:ApplyKnockback(combatTarget, slamCenter, mob.KnockbackForce)
						end
					end
				end
			end
		end
	end)
end

local function stepMobAI(mob: ActiveMob, now: number)
	if mob.IsDead or mob.Humanoid.Health <= 0 or mob.Model.Parent == nil then
		return
	end

	local mobPos = mob.RootPart.Position
	local distFromHome = Vector3.new(mobPos.X - mob.HomePosition.X, 0, mobPos.Z - mob.HomePosition.Z).Magnitude

	-- Leash back to spawn if dragged too far from home marker.
	if mob.State == "Return" then
		CombatService:SetBaseWalkSpeed(mob.Humanoid, mob.ChaseSpeed)
		mob.Humanoid:MoveTo(mob.HomePosition)
		if distFromHome <= 4.5 then
			mob.State = "Patrol"
			mob.TargetPlayer = nil
			mob.NextPatrolMoveAt = now + 1.0
			if mob.Humanoid.Health < mob.MaxHealth then
				mob.Humanoid.Health = mob.MaxHealth
			end
		end
		return
	end

	if distFromHome > mob.LeashRange then
		mob.State = "Return"
		mob.TargetPlayer = nil
		CombatService:SetBaseWalkSpeed(mob.Humanoid, mob.ChaseSpeed)
		mob.Humanoid:MoveTo(mob.HomePosition)
		return
	end

	local targetPlayer, targetRoot = acquireTargetForMob(mob)
	if targetPlayer ~= nil and targetRoot ~= nil then
		mob.State = "Chase"
		mob.TargetPlayer = targetPlayer
		CombatService:SetBaseWalkSpeed(mob.Humanoid, mob.ChaseSpeed)

		local delta = targetRoot.Position - mobPos
		local planarDist = Vector3.new(delta.X, 0, delta.Z).Magnitude

		if mob.IsMiniBoss and not mob.IsAttacking and now >= mob.NextSlamAt and planarDist <= Config.Mobs.Archetypes.ContestedMiniBoss.SlamRadius then
			executeMiniBossCraterSlam(mob)
			return
		end

		if planarDist <= mob.AttackRange then
			-- Stop right at melee reach instead of pushing inside the player's capsule.
			mob.Humanoid:MoveTo(mobPos)
			if not mob.IsAttacking and now >= mob.NextAttackAt then
				executeBasicAttack(mob, targetPlayer)
			end
		elseif not mob.IsAttacking then
			mob.Humanoid:MoveTo(targetRoot.Position)
		end
		return
	end

	-- No active target: transition back to Patrol around home spawn point.
	if mob.State == "Chase" then
		mob.State = "Patrol"
		mob.TargetPlayer = nil
		mob.NextPatrolMoveAt = now + 0.8
	end

	CombatService:SetBaseWalkSpeed(mob.Humanoid, mob.PatrolSpeed)

	if now >= mob.NextPatrolMoveAt then
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rng:NextNumber(2.5, mob.PatrolRadius)
		local candidatePos = Vector3.new(
			mob.HomePosition.X + math.cos(angle) * radius,
			mob.HomePosition.Y,
			mob.HomePosition.Z + math.sin(angle) * radius
		)

		if not WorldBuilderService.IsPositionInsideZone(candidatePos + Vector3.new(0, 3, 0), mob.ZoneName, -6) then
			candidatePos = mob.HomePosition
		end

		mob.PatrolDestination = candidatePos
		mob.NextPatrolMoveAt = now + rng:NextNumber(Config.Mobs.PatrolPauseMinSeconds, Config.Mobs.PatrolPauseMaxSeconds)
		mob.Humanoid:MoveTo(candidatePos)
	end
end

local function spawnMobAtSlot(slot: SpawnSlot)
	if activeMobsBySlot[slot.SlotId] ~= nil then
		return
	end

	local prefabSpecs = MobPrefabBuilder.GetArchetypeSpecs()
	local prefabSpec = prefabSpecs[slot.ArchetypeId]
	local configArchetypes = Config.Mobs.Archetypes :: { [string]: any }
	local cfg = configArchetypes[slot.ArchetypeId]
	if prefabSpec == nil or cfg == nil then
		warn(`[MobService] Missing prefab or config for mob archetype "{slot.ArchetypeId}"`)
		return
	end

	local model = cloneMobPrefab(slot.ArchetypeId)
	model.Name = `{slot.ArchetypeId}_{slot.SlotId}`

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local rootPart = model.PrimaryPart or (model:FindFirstChild("HumanoidRootPart") :: BasePart?)
	if humanoid == nil or rootPart == nil or not rootPart:IsA("BasePart") then
		model:Destroy()
		return
	end

	-- Scale normal mobs spawned inside Contested Zone for mid-game danger progression.
	local statScale = if not slot.IsMiniBoss and slot.ZoneName == Enums.Zone.Contested
		then Config.Mobs.ContestedNormalStatScale
		else 1.0

	local displayName = if type(cfg.DisplayName) == "string" and cfg.DisplayName ~= ""
		then cfg.DisplayName
		else (DEFAULT_MOB_DISPLAY_NAMES[slot.ArchetypeId] or slot.ArchetypeId)

	local maxHealth = math.max(10, math.round((cfg.MaxHealth or prefabSpec.MaxHealth) * statScale))
	local attackDamage = math.max(1, math.round((cfg.AttackDamage or 10) * statScale))
	local chaseSpeed = cfg.WalkSpeed or prefabSpec.WalkSpeed
	local patrolSpeed = cfg.PatrolSpeed or math.max(6, chaseSpeed * 0.65)
	local accentColor = if slot.IsMiniBoss
		then Color3.fromHex("#E5C158")
		elseif slot.ZoneName == Enums.Zone.Contested then Color3.fromHex("#D99B38")
		else Color3.fromHex("#6BCF63")

	humanoid.DisplayName = displayName
	humanoid.MaxHealth = maxHealth
	humanoid.Health = maxHealth
	humanoid.WalkSpeed = patrolSpeed

	-- Keep custom welded single-root rigs upright on knockback instead of permanent ragdoll/trip states.
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)

	model:SetAttribute("IsMob", true)
	model:SetAttribute("IsHostile", true)
	model:SetAttribute("IsMiniBoss", slot.IsMiniBoss)
	model:SetAttribute("MobArchetype", slot.ArchetypeId)
	model:SetAttribute("DisplayName", displayName)
	model:SetAttribute("ZoneName", slot.ZoneName)
	model:SetAttribute("SpawnSlotId", slot.SlotId)
	model:SetAttribute("ActiveElements", "")

	local spawnY = slot.HomePosition.Y + humanoid.HipHeight + (rootPart.Size.Y * 0.5)
	local yaw = rng:NextNumber(0, math.pi * 2)
	model:PivotTo(CFrame.new(slot.HomePosition.X, spawnY, slot.HomePosition.Z) * CFrame.Angles(0, yaw, 0))
	model.Parent = getActiveMobsFolder()

	-- Lock physics ownership to server so clients cannot spoof mob movement or fling Mini-Bosses.
	pcall(function()
		rootPart:SetNetworkOwner(nil)
	end)

	CombatService:SetBaseWalkSpeed(humanoid, patrolSpeed)
	applyMobOverheadDisplayName(model, displayName, slot.IsMiniBoss)
	updateMobOverheadBar(model, humanoid, accentColor)

	local now = os.clock()
	local entry: ActiveMob = {
		Slot = slot,
		Model = model,
		Humanoid = humanoid,
		RootPart = rootPart,
		ArchetypeId = slot.ArchetypeId,
		DisplayName = displayName,
		ZoneName = slot.ZoneName,
		IsMiniBoss = slot.IsMiniBoss,
		HomePosition = slot.HomePosition,
		MaxHealth = maxHealth,
		PatrolSpeed = patrolSpeed,
		ChaseSpeed = chaseSpeed,
		PatrolRadius = cfg.PatrolRadius or 12,
		AggroRange = cfg.AggroRange or 32,
		LeashRange = cfg.LeashRange or 52,
		AttackRange = cfg.AttackRange or 7,
		AttackDamage = attackDamage,
		AttackCooldownSeconds = cfg.AttackCooldownSeconds or 1.6,
		AttackWindupSeconds = cfg.AttackWindupSeconds or 0.25,
		KnockbackForce = cfg.KnockbackForce or 0,
		RespawnSeconds = cfg.RespawnSeconds or 8.0,
		AccentColor = accentColor,
		State = "Patrol",
		TargetPlayer = nil,
		PatrolDestination = nil,
		NextPatrolMoveAt = now + rng:NextNumber(0.4, 1.5),
		NextAttackAt = 0,
		NextSlamAt = now + 3.0,
		IsAttacking = false,
		IsDead = false,
	}

	activeMobsBySlot[slot.SlotId] = entry

	local function handleMobDeath()
		if entry.IsDead then
			return
		end
		entry.IsDead = true
		activeMobsBySlot[slot.SlotId] = nil

		updateMobOverheadBar(model, humanoid, accentColor)

		local killer = CombatService:GetLastAttacker(humanoid)
		if killer ~= nil and killer.Parent == Players then
			DropService:HandleMobKilled(killer, entry.ArchetypeId, entry.ZoneName, entry.IsMiniBoss)
		end

		task.delay(Config.Mobs.CorpseCleanupSeconds, function()
			if model.Parent ~= nil then
				model:Destroy()
			end
		end)

		if slot.ShouldRespawn ~= false then
			task.delay(entry.RespawnSeconds, function()
				local marker = slot.Marker
				if marker ~= nil and marker.Parent ~= nil then
					spawnMobAtSlot(slot)
				end
			end)
		end
	end

	humanoid.HealthChanged:Connect(function(newHealth: number)
		updateMobOverheadBar(model, humanoid, accentColor)
		if newHealth <= 0 then
			handleMobDeath()
		end
	end)

	humanoid.Died:Connect(handleMobDeath)
end

local function discoverSpawnSlots()
	table.clear(spawnSlots)

	local markers = WorldBuilderService.GetMobSpawnPoints()
	for index, marker in markers do
		local attrZone = marker:GetAttribute("ZoneName")
		local attrArchetype = marker:GetAttribute("MobArchetype")
		local archetypeId = if type(attrArchetype) == "string" then VALID_ARCHETYPES[attrArchetype] else nil
		local zoneName = if type(attrZone) == "string" and attrZone ~= ""
			then attrZone
			else ZoneService:GetZoneAtPosition(marker.Position)

		if archetypeId ~= nil and zoneName ~= Enums.Zone.Citadel then
			local isMiniBoss = marker:GetAttribute("IsMiniBoss") == true or archetypeId == "ContestedMiniBoss"
			local spawnIdx = marker:GetAttribute("SpawnIndex")
			local slotId = `{string.gsub(zoneName, "%s+", "")}_{tostring(spawnIdx or index)}`

			table.insert(spawnSlots, {
				SlotId = slotId,
				Marker = marker,
				ZoneName = zoneName,
				ArchetypeId = archetypeId,
				IsMiniBoss = isMiniBoss,
				HomePosition = Vector3.new(marker.Position.X, marker.Position.Y, marker.Position.Z),
			})
		end
	end
end

function MobService:GetActiveMobCount(): number
	local count = 0
	for _ in activeMobsBySlot do
		count += 1
	end
	return count
end

function MobService:ResolveArchetype(inputType: string): MobArchetypeId?
	if type(inputType) ~= "string" or inputType == "" then
		return nil
	end
	local direct = VALID_ARCHETYPES[inputType]
	if direct ~= nil then
		return direct
	end
	local normalized = string.lower(string.gsub(inputType, "[%s_%-]+", ""))
	return MOB_TYPE_ALIASES[normalized]
end

-- Studio-only debug mob spawner: spawns a non-respawning AI mob at a world position.
function MobService:DebugSpawnMob(inputType: string, spawnPosition: Vector3): (Model?, string?, string?)
	if not RunService:IsStudio() then
		return nil, nil, "StudioOnly"
	end

	local archetypeId = self:ResolveArchetype(inputType)
	if archetypeId == nil then
		return nil, nil, "UnknownMobType"
	end

	local filterList: { Instance } = { getActiveMobsFolder() }
	for _, plr in Players:GetPlayers() do
		if plr.Character ~= nil then
			table.insert(filterList, plr.Character)
		end
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = filterList
	rayParams.IgnoreWater = true

	local groundY = 1.0
	local hit = Workspace:Raycast(spawnPosition + Vector3.new(0, 12, 0), Vector3.new(0, -40, 0), rayParams)
	if hit ~= nil then
		groundY = hit.Position.Y
	end

	local homePosition = Vector3.new(spawnPosition.X, groundY, spawnPosition.Z)
	local zoneName = ZoneService:GetZoneAtPosition(homePosition)
	local isMiniBoss = archetypeId == "ContestedMiniBoss"

	nextDebugMobSerial += 1
	local slotId = `Debug_{nextDebugMobSerial}`
	local debugSlot: SpawnSlot = {
		SlotId = slotId,
		Marker = nil,
		ZoneName = zoneName,
		ArchetypeId = archetypeId,
		IsMiniBoss = isMiniBoss,
		HomePosition = homePosition,
		ShouldRespawn = false,
	}

	spawnMobAtSlot(debugSlot)

	local spawned = activeMobsBySlot[slotId]
	if spawned == nil then
		return nil, nil, "SpawnFailed"
	end

	return spawned.Model, spawned.DisplayName, nil
end

function MobService:Init(_services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	prefabsFolder = MobPrefabBuilder.EnsureServerStoragePrefabs()
	getActiveMobsFolder()
end

function MobService:Start()
	if isStarted then
		return
	end
	isStarted = true

	prefabsFolder = MobPrefabBuilder.EnsureServerStoragePrefabs()
	getActiveMobsFolder()
	discoverSpawnSlots()

	for _, slot in spawnSlots do
		spawnMobAtSlot(slot)
	end

	print(`[MobService] Spawned {self:GetActiveMobCount()} active mob(s) across Frontier Sector & Contested Zone.`)

	task.spawn(function()
		local interval = Config.Mobs.AILoopIntervalSeconds
		while true do
			task.wait(interval)
			local now = os.clock()
			for _, mob in activeMobsBySlot do
				stepMobAI(mob, now)
			end
		end
	end)
end

return MobService
