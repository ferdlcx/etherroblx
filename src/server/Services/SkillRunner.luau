--!strict
-- Server-authoritative CT skill execution engine: validates UseSkill intent, cooldowns, Loadout.CT & Integrity, and runs MVP CT handlers.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local CombatService = require(script.Parent:WaitForChild("CombatService"))
local DataService = require(script.Parent:WaitForChild("DataService"))
local ItemFactory = require(script.Parent:WaitForChild("ItemFactory"))

export type CTDefinition = ItemTypes.CTDefinition
export type CTEffect = ItemTypes.CTEffect
export type ItemInstance = ItemTypes.ItemInstance
export type Profile = ItemTypes.Profile
export type CombatTarget = CombatService.CombatTarget

export type CastModifiers = {
	PowerMultiplier: number,
	SizeMultiplier: number,
	CooldownMultiplier: number,
}

export type SkillExecutionContext = {
	Player: Player,
	Character: Model,
	Humanoid: Humanoid,
	RootPart: BasePart,
	SlotIndex: number,
	CTInstance: ItemInstance,
	CTDef: CTDefinition,
	Origin: Vector3,
	AimPosition: Vector3,
	Direction: Vector3,
	Modifiers: CastModifiers,
}

type SkillHandler = (context: SkillExecutionContext) -> ()

local SkillRunner = {}

local useSkillRemote: RemoteEvent? = nil
local rateLimitByPlayer: { [Player]: number } = {}
local slotCooldownsByPlayer: { [Player]: { [number]: number } } = {}
local customHandlers: { [string]: SkillHandler } = {}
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

	useSkillRemote = ensureRemoteEvent(folder, "UseSkill")
end

local function checkRateLimit(player: Player): boolean
	local now = os.clock()
	local lastCast = rateLimitByPlayer[player]
	if lastCast ~= nil and (now - lastCast) < Config.RateLimits.UseSkillSeconds then
		return false
	end
	rateLimitByPlayer[player] = now
	return true
end

local function findEffectByType(effects: { CTEffect }, effectType: ItemTypes.CTEffectType): CTEffect?
	for _, effect in effects do
		if effect.Type == effectType then
			return effect
		end
	end
	return nil
end

local function computeCastModifiers(profile: Profile, ctInstance: ItemInstance): CastModifiers
	local powerPct = 0
	local sizePct = 0
	local cdrPct = 0

	local ctPower = ctInstance.SubStats["PowerPct"]
	if type(ctPower) == "number" and isFiniteNumber(ctPower) then
		powerPct += ctPower
	end

	local ctSize = ctInstance.SubStats["SizePct"]
	if type(ctSize) == "number" and isFiniteNumber(ctSize) then
		sizePct += ctSize
	end

	local ctCdr = ctInstance.SubStats["CooldownReductionPct"]
	if type(ctCdr) == "number" and isFiniteNumber(ctCdr) then
		cdrPct += ctCdr
	end

	-- Aggregate equipped non-Corrupted Rig stats.
	for _, rigUuid in profile.Loadout.Rig do
		local rigItem = profile.Items[rigUuid]
		if rigItem ~= nil and rigItem.Pillar == "Rig" and rigItem.Integrity > 0 then
			local rigDef = ItemFactory:GetRigDefinition(rigItem.Id)
			if rigDef ~= nil then
				if rigDef.BaseStats.Power ~= nil then
					powerPct += rigDef.BaseStats.Power
				end
				if rigDef.BaseStats.CooldownReduction ~= nil then
					cdrPct += rigDef.BaseStats.CooldownReduction * 100
				end
			end
		end
	end

	-- Aggregate equipped Shard passive cooldown reduction if present (plus elemental affinity bonus for matching elements e.g. AERO).
	if profile.Loadout.Shard ~= nil then
		local shardItem = profile.Items[profile.Loadout.Shard]
		if shardItem ~= nil and shardItem.Pillar == "Shard" and shardItem.Integrity > 0 then
			local shardDef = ItemFactory:GetShardDefinition(shardItem.Id)
			if shardDef ~= nil and shardDef.Passive.CooldownReduction ~= nil then
				cdrPct += shardDef.Passive.CooldownReduction * 100
				local ctDef = ItemFactory:GetCTDefinition(ctInstance.Id)
				if ctDef ~= nil and (ctDef.Element == shardDef.Element or table.find(shardDef.Elements, ctDef.Element) ~= nil) then
					cdrPct += 4
				end
			end
		end
	end

	local clampedCdrRatio = math.clamp(cdrPct / 100, 0, Config.Combat.MaxCooldownReductionRatio)
	return {
		PowerMultiplier = math.max(0.25, 1 + (powerPct / 100)),
		SizeMultiplier = math.clamp(1 + (sizePct / 100), 0.5, 2.0),
		CooldownMultiplier = 1 - clampedCdrRatio,
	}
end

local function applySecondaryEffectsOnTarget(
	context: SkillExecutionContext,
	target: CombatTarget,
	effectOrigin: Vector3
)
	for _, effect in context.CTDef.Effects do
		if effect.Type == "Burn" then
			local dps = (effect.Dps or 4) * context.Modifiers.PowerMultiplier
			local duration = effect.Duration or 3
			CombatService:ApplyBurn(target, dps, duration, context.Player)
		elseif effect.Type == "Slow" then
			local ratio = effect.SlowRatio or 0.35
			local duration = effect.Duration or 2.5
			CombatService:ApplySlow(target, ratio, duration)
		elseif effect.Type == "Knockback" then
			local force = effect.Force or 20
			CombatService:ApplyKnockback(target, effectOrigin, force)
		end
	end
end

local function buildWorldRaycastParams(character: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character, CombatService:GetEffectsFolder() }
	params.IgnoreWater = true
	return params
end

-- 1. ct_flame_01 (PYRO, PROJ): Server-simulated projectile with segmented raycast + sphere overlap hit detection & Burn DoT.
local function executeFlameProjectile(context: SkillExecutionContext)
	local ctDef = context.CTDef
	local speed = ctDef.ProjectileSpeed or Config.Combat.ProjectileFallbackSpeed
	local maxRange = ctDef.Range
	local hitRadius = (ctDef.Radius or Config.Combat.ProjectileDefaultRadius) * context.Modifiers.SizeMultiplier
	local scaledDamage = ctDef.BaseDamage * context.Modifiers.PowerMultiplier

	local startOrigin = context.Origin + (context.Direction * 2.2) + Vector3.new(0, 0.4, 0)
	local travelDuration = maxRange / math.max(1, speed)

	CombatService:BroadcastSkillVFX({
		Kind = "Projectile",
		SkillId = ctDef.Id,
		Element = ctDef.Element,
		CasterUserId = context.Player.UserId,
		Origin = startOrigin,
		TargetPosition = startOrigin + (context.Direction * maxRange),
		Direction = context.Direction,
		Radius = hitRadius,
		Duration = travelDuration,
		ProjectileSpeed = speed,
	})

	-- Lightweight server visual orb inside AetherCombatEffects so projectiles are immediately visible even before Fase 2 client VFX polish.
	local orb = Instance.new("Part")
	orb.Name = "FlameProjectileServer"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(1.5, 1.5, 1.5) * context.Modifiers.SizeMultiplier
	orb.Position = startOrigin
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.CanTouch = false
	orb.Material = Enum.Material.Neon
	orb.Color = Color3.fromHex("#FF5A1F")
	orb.Parent = CombatService:GetEffectsFolder()

	task.spawn(function()
		local rayParams = buildWorldRaycastParams(context.Character)
		local stepDt = 1 / Config.Combat.ProjectileStepFrequency
		local traveled = 0
		local currentPos = startOrigin
		local impactPoint: Vector3? = nil
		local directTarget: CombatTarget? = nil

		while traveled < maxRange do
			local stepDist = math.min(speed * stepDt, maxRange - traveled)
			local nextPos = currentPos + (context.Direction * stepDist)

			local rayResult = Workspace:Raycast(currentPos, nextPos - currentPos, rayParams)
			if rayResult ~= nil then
				impactPoint = rayResult.Position
				if rayResult.Instance:IsA("BasePart") then
					directTarget = CombatService:ResolveTargetFromPart(rayResult.Instance)
				end
				break
			end

			local proximityTargets = CombatService:FindTargetsInRadius(nextPos, hitRadius, context.Player)
			if #proximityTargets > 0 then
				directTarget = proximityTargets[1]
				impactPoint = nextPos
				break
			end

			currentPos = nextPos
			traveled += stepDist
			if orb.Parent ~= nil then
				orb.Position = currentPos
			end
			task.wait(stepDt)
		end

		if orb.Parent ~= nil then
			orb:Destroy()
		end

		local finalImpact = impactPoint or currentPos
		local hitTargets: { CombatTarget } = {}
		local seenHumanoids: { [Humanoid]: boolean } = {}

		if directTarget ~= nil then
			seenHumanoids[directTarget.Humanoid] = true
			table.insert(hitTargets, directTarget)
		end

		for _, splashTarget in CombatService:FindTargetsInRadius(finalImpact, hitRadius, context.Player) do
			if not seenHumanoids[splashTarget.Humanoid] then
				seenHumanoids[splashTarget.Humanoid] = true
				table.insert(hitTargets, splashTarget)
			end
		end

		for _, target in hitTargets do
			local result = CombatService:ApplyDamage(target, scaledDamage, {
				Attacker = context.Player,
				SkillId = ctDef.Id,
				Element = ctDef.Element,
				ApplyElementTag = true,
				HitPosition = finalImpact,
			})
			if result.AppliedDamage > 0 and not result.Killed then
				applySecondaryEffectsOnTarget(context, target, finalImpact)
			end
		end

		if #hitTargets > 0 or impactPoint ~= nil then
			local burst = Instance.new("Part")
			burst.Name = "FlameImpactBurst"
			burst.Shape = Enum.PartType.Ball
			burst.Size = Vector3.new(hitRadius * 1.8, hitRadius * 1.8, hitRadius * 1.8)
			burst.Position = finalImpact
			burst.Anchored = true
			burst.CanCollide = false
			burst.CanQuery = false
			burst.CanTouch = false
			burst.Material = Enum.Material.Neon
			burst.Color = Color3.fromHex("#FF3B14")
			burst.Transparency = 0.4
			burst.Parent = CombatService:GetEffectsFolder()
			Debris:AddItem(burst, 0.22)

			CombatService:BroadcastSkillVFX({
				Kind = "Impact",
				SkillId = ctDef.Id,
				Element = ctDef.Element,
				CasterUserId = context.Player.UserId,
				Origin = finalImpact,
				TargetPosition = finalImpact,
				Direction = context.Direction,
				Radius = hitRadius,
				Duration = 0.25,
				ProjectileSpeed = nil,
			})
		end
	end)
end

-- 2. ct_stone_wall_01 (TERRA, AOE): Spawns a temporary physical earthen wall + AOE damage, Slow, outward shove & TERRA elemental tag.
local function executeStoneWall(context: SkillExecutionContext)
	local ctDef = context.CTDef
	local wallEffect = findEffectByType(ctDef.Effects, "Wall")
	local wallDuration = if wallEffect ~= nil and wallEffect.Duration ~= nil
		then wallEffect.Duration
		else Config.Combat.StoneWallDefaultDuration
	local aoeRadius = ((wallEffect and wallEffect.Radius) or ctDef.Radius or 12) * context.Modifiers.SizeMultiplier
	local scaledDamage = ctDef.BaseDamage * context.Modifiers.PowerMultiplier

	-- Clamp placement within skill range and snap onto ground beneath target location.
	local flatDelta = Vector3.new(
		context.AimPosition.X - context.Origin.X,
		0,
		context.AimPosition.Z - context.Origin.Z
	)
	local planarDist = flatDelta.Magnitude
	local forwardFlat = if planarDist > 0.05
		then flatDelta.Unit
		else Vector3.new(context.Direction.X, 0, context.Direction.Z)
	if forwardFlat.Magnitude <= 0.05 then
		forwardFlat = -context.RootPart.CFrame.LookVector
		forwardFlat = Vector3.new(forwardFlat.X, 0, forwardFlat.Z)
	end
	forwardFlat = if forwardFlat.Magnitude > 0.01 then forwardFlat.Unit else Vector3.new(0, 0, -1)

	local clampedDist = math.clamp(if planarDist > 0.1 then planarDist else 10, 4, ctDef.Range)
	local desiredXZ = Vector3.new(context.Origin.X, context.Origin.Y, context.Origin.Z) + (forwardFlat * clampedDist)

	local rayParams = buildWorldRaycastParams(context.Character)
	local groundRay = Workspace:Raycast(desiredXZ + Vector3.new(0, 18, 0), Vector3.new(0, -48, 0), rayParams)
	local groundY = if groundRay ~= nil then groundRay.Position.Y else (context.Origin.Y - 3)

	local wallSize = Vector3.new(
		Config.Combat.StoneWallSize.X * context.Modifiers.SizeMultiplier,
		Config.Combat.StoneWallSize.Y,
		Config.Combat.StoneWallSize.Z
	)
	local wallCenter = Vector3.new(desiredXZ.X, groundY + (wallSize.Y * 0.5), desiredXZ.Z)
	local wallCFrame = CFrame.lookAt(wallCenter, wallCenter + forwardFlat, Vector3.yAxis)

	local wallPart = Instance.new("Part")
	wallPart.Name = "StoneWallBarrier"
	wallPart.Size = wallSize
	wallPart.CFrame = wallCFrame
	wallPart.Anchored = true
	wallPart.CanCollide = true
	wallPart.Material = Enum.Material.Slate
	wallPart.Color = Color3.fromHex("#594B3E")
	wallPart:SetAttribute("Element", "TERRA")
	wallPart:SetAttribute("CasterUserId", context.Player.UserId)
	wallPart.Parent = CombatService:GetEffectsFolder()

	Debris:AddItem(wallPart, wallDuration)

	CombatService:BroadcastSkillVFX({
		Kind = "StoneWall",
		SkillId = ctDef.Id,
		Element = ctDef.Element,
		CasterUserId = context.Player.UserId,
		Origin = context.Origin,
		TargetPosition = wallCenter,
		Direction = forwardFlat,
		Radius = aoeRadius,
		Duration = wallDuration,
		ProjectileSpeed = nil,
	})

	local targets = CombatService:FindTargetsInRadius(wallCenter, aoeRadius, context.Player, { wallPart })
	for _, target in targets do
		local result = CombatService:ApplyDamage(target, scaledDamage, {
			Attacker = context.Player,
			SkillId = ctDef.Id,
			Element = ctDef.Element,
			ApplyElementTag = true,
			HitPosition = wallCenter,
		})
		if result.AppliedDamage > 0 and not result.Killed then
			applySecondaryEffectsOnTarget(context, target, wallCenter)
			-- Gentle upward/outward earthen displacement when raised directly beneath a target.
			CombatService:ApplyKnockback(target, wallCenter - (forwardFlat * 1.5), 11)
		end
	end
end

-- 3. ct_gale_dash_01 (AERO, AOE): Server-clamped wind dash along raycast-safe path + corridor & arrival AOE Knockback + AERO tag (triggers Duststorm on TERRA).
local function executeGaleDash(context: SkillExecutionContext)
	local ctDef = context.CTDef
	local dashEffect = findEffectByType(ctDef.Effects, "Dash")
	local maxDashDistance = if dashEffect ~= nil and dashEffect.Distance ~= nil then dashEffect.Distance else ctDef.Range
	local aoeRadius = (ctDef.Radius or 10) * context.Modifiers.SizeMultiplier
	local scaledDamage = ctDef.BaseDamage * context.Modifiers.PowerMultiplier

	local flatDir = Vector3.new(context.Direction.X, 0, context.Direction.Z)
	if flatDir.Magnitude <= 0.05 then
		local look = context.RootPart.CFrame.LookVector
		flatDir = Vector3.new(look.X, 0, look.Z)
	end
	flatDir = if flatDir.Magnitude > 0.01 then flatDir.Unit else Vector3.new(0, 0, -1)

	local startPos = context.RootPart.Position
	local rayParams = buildWorldRaycastParams(context.Character)
	-- Stop short of solid walls (including active StoneWallBarrier if collideable, so keep wall in collision check).
	local obstacleParams = RaycastParams.new()
	obstacleParams.FilterType = Enum.RaycastFilterType.Exclude
	obstacleParams.FilterDescendantsInstances = { context.Character }
	obstacleParams.IgnoreWater = true

	local forwardHit = Workspace:Raycast(startPos, flatDir * maxDashDistance, obstacleParams)
	local safeDistance = maxDashDistance
	if forwardHit ~= nil then
		safeDistance = math.max(0, forwardHit.Distance - Config.Combat.DashGroundClearance)
	end

	local destination = startPos + (flatDir * safeDistance)
	-- Keep temporary airborne safety attribute set for future Fase 7 movement sanity checks.
	context.Player:SetAttribute("SkillDashUntil", os.clock() + Config.Combat.DashDurationSeconds + 0.25)

	if safeDistance > 0.5 then
		context.RootPart.CFrame = CFrame.lookAt(destination, destination + flatDir, Vector3.yAxis)
		context.RootPart.AssemblyLinearVelocity = flatDir * 18
	end

	-- Lightweight wind streak placeholder in Workspace for instant Studio visual readability.
	if safeDistance > 1 then
		local streak = Instance.new("Part")
		streak.Name = "GaleDashTrail"
		streak.Size = Vector3.new(3.2, 2.2, safeDistance)
		streak.CFrame = CFrame.lookAt(startPos + (flatDir * (safeDistance * 0.5)), destination, Vector3.yAxis)
		streak.Anchored = true
		streak.CanCollide = false
		streak.CanQuery = false
		streak.CanTouch = false
		streak.Material = Enum.Material.Neon
		streak.Color = Color3.fromHex("#7CF7FF")
		streak.Transparency = 0.65
		streak.Parent = CombatService:GetEffectsFolder()
		Debris:AddItem(streak, 0.22)
	end

	CombatService:BroadcastSkillVFX({
		Kind = "GaleDash",
		SkillId = ctDef.Id,
		Element = ctDef.Element,
		CasterUserId = context.Player.UserId,
		Origin = startPos,
		TargetPosition = destination,
		Direction = flatDir,
		Radius = aoeRadius,
		Duration = Config.Combat.DashDurationSeconds,
		ProjectileSpeed = nil,
	})

	local hitMap: { [Humanoid]: CombatTarget } = {}
	for _, pathTarget in CombatService:FindTargetsAlongSegment(
		startPos,
		destination,
		Config.Combat.DashPathHalfWidth * context.Modifiers.SizeMultiplier,
		context.Player
	) do
		hitMap[pathTarget.Humanoid] = pathTarget
	end

	for _, endTarget in CombatService:FindTargetsInRadius(destination, aoeRadius, context.Player) do
		hitMap[endTarget.Humanoid] = endTarget
	end

	-- Ignore rayParams unused warning cleanly by sampling floor normal if needed.
	local _ = rayParams

	for _, target in hitMap do
		local result = CombatService:ApplyDamage(target, scaledDamage, {
			Attacker = context.Player,
			SkillId = ctDef.Id,
			Element = ctDef.Element,
			ApplyElementTag = true,
			HitPosition = target.RootPart.Position,
		})
		if result.AppliedDamage > 0 and not result.Killed then
			applySecondaryEffectsOnTarget(context, target, destination)
		end
	end
end

-- Generic tag-driven fallback for future data-driven CTs added to CTDatabase.
local function executeGenericTagDrivenSkill(context: SkillExecutionContext)
	local ctDef = context.CTDef
	if ctDef.Delivery == "PROJ" then
		executeFlameProjectile(context)
		return
	end

	local radius = (ctDef.Radius or 8) * context.Modifiers.SizeMultiplier
	local center = if ctDef.Delivery == "MELEE"
		then context.Origin + (context.Direction * math.min(ctDef.Range, 6))
		else context.Origin + (context.Direction * math.min((context.AimPosition - context.Origin).Magnitude, ctDef.Range))
	local scaledDamage = ctDef.BaseDamage * context.Modifiers.PowerMultiplier

	local targets = CombatService:FindTargetsInRadius(center, radius, context.Player)
	for _, target in targets do
		local result = CombatService:ApplyDamage(target, scaledDamage, {
			Attacker = context.Player,
			SkillId = ctDef.Id,
			Element = ctDef.Element,
			ApplyElementTag = true,
			HitPosition = center,
		})
		if result.AppliedDamage > 0 and not result.Killed then
			applySecondaryEffectsOnTarget(context, target, center)
		end
	end
end

function SkillRunner:RegisterSkillHandler(skillId: string, handler: SkillHandler)
	customHandlers[skillId] = handler
end

function SkillRunner:GetRemainingCooldown(player: Player, slotIndex: number): number
	local bucket = slotCooldownsByPlayer[player]
	if bucket == nil then
		return 0
	end
	local readyAt = bucket[slotIndex]
	if readyAt == nil then
		return 0
	end
	return math.max(0, readyAt - os.clock())
end

function SkillRunner:TryUseSkill(player: Player, slotIndex: number, targetPosition: Vector3): (boolean, string?)
	if typeof(slotIndex) ~= "number" or not isFiniteNumber(slotIndex) or math.floor(slotIndex) ~= slotIndex then
		return false, "InvalidSlotType"
	end
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return false, "SlotOutOfRange"
	end
	if typeof(targetPosition) ~= "Vector3" or not isFiniteVector3(targetPosition) then
		return false, "InvalidTargetPosition"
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

	local origin = rootPart.Position
	local rawDelta = targetPosition - origin
	if rawDelta.Magnitude > Config.Combat.MaxAimDistance then
		-- Clamp extreme distant skybox rays cleanly rather than rejecting legitimate long cursor clicks, while rejecting absurd coordinates.
		if rawDelta.Magnitude > (Config.Combat.MaxAimDistance * 10) then
			return false, "TargetPositionOutOfBounds"
		end
		targetPosition = origin + (rawDelta.Unit * Config.Combat.MaxAimDistance)
		rawDelta = targetPosition - origin
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	local slotKey = tostring(slotIndex)
	local installedUuid = profile.Loadout.CT[slotKey]
	if type(installedUuid) ~= "string" or installedUuid == "" then
		return false, "CTSlotEmpty"
	end

	local ctInstance = profile.Items[installedUuid]
	if ctInstance == nil or ctInstance.Pillar ~= "CT" then
		return false, "InvalidInstalledCT"
	end

	-- Verify CT still resides in Citadel Inventory (never inside Haul) and is not Corrupted (Integrity <= 0).
	if table.find(profile.Inventory, installedUuid) == nil then
		return false, "CTNotInInventory"
	end
	if ctInstance.Integrity <= 0 then
		return false, "CTCorrupted"
	end

	local ctDef = ItemFactory:GetCTDefinition(ctInstance.Id)
	if ctDef == nil then
		return false, "MissingCTDefinition"
	end

	local now = os.clock()
	local cooldownBucket = slotCooldownsByPlayer[player]
	if cooldownBucket == nil then
		cooldownBucket = {}
		slotCooldownsByPlayer[player] = cooldownBucket
	end

	local readyAt = cooldownBucket[slotIndex] or 0
	if (readyAt - now) > Config.Combat.CooldownToleranceSeconds then
		return false, "OnCooldown"
	end

	local modifiers = computeCastModifiers(profile, ctInstance)
	local effectiveCooldown = math.max(0.25, ctDef.Cooldown * modifiers.CooldownMultiplier)
	cooldownBucket[slotIndex] = now + effectiveCooldown
	player:SetAttribute(`CTCooldownEnd_{slotIndex}`, workspace:GetServerTimeNow() + effectiveCooldown)

	local direction: Vector3
	if rawDelta.Magnitude > 0.05 then
		direction = rawDelta.Unit
	else
		local look = rootPart.CFrame.LookVector
		direction = if look.Magnitude > 0.01 then look.Unit else Vector3.new(0, 0, -1)
	end

	local context: SkillExecutionContext = {
		Player = player,
		Character = character,
		Humanoid = humanoid,
		RootPart = rootPart,
		SlotIndex = slotIndex,
		CTInstance = ctInstance,
		CTDef = ctDef,
		Origin = origin,
		AimPosition = targetPosition,
		Direction = direction,
		Modifiers = modifiers,
	}

	local handler = customHandlers[ctDef.Id] or executeGenericTagDrivenSkill
	handler(context)

	return true, nil
end

local function handleUseSkillRemote(player: Player, rawSlotIndex: any, rawTargetPosition: any)
	if not checkRateLimit(player) then
		return
	end
	if typeof(rawSlotIndex) ~= "number" or typeof(rawTargetPosition) ~= "Vector3" then
		return
	end

	SkillRunner:TryUseSkill(player, rawSlotIndex, rawTargetPosition)
end

function SkillRunner:Init(_services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	ensureRemotes()

	self:RegisterSkillHandler("ct_flame_01", executeFlameProjectile)
	self:RegisterSkillHandler("ct_stone_wall_01", executeStoneWall)
	self:RegisterSkillHandler("ct_gale_dash_01", executeGaleDash)
end

function SkillRunner:Start()
	if isStarted then
		return
	end
	isStarted = true

	ensureRemotes()

	local remote = useSkillRemote
	if remote ~= nil then
		remote.OnServerEvent:Connect(handleUseSkillRemote)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		rateLimitByPlayer[player] = nil
		slotCooldownsByPlayer[player] = nil
	end)
end

return SkillRunner
