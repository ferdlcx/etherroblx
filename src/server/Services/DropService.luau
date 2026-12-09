--!strict
-- Server-authoritative Weighted Drop Table, Zone Multiplier, Mini-Boss Pity Counter, Creds rewards, and DropNotify dispatcher.
-- All item/Creds/Pity mutations pass strictly through InventoryService (single atomic gateway).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local CombatService = require(script.Parent:WaitForChild("CombatService"))
local InventoryService = require(script.Parent:WaitForChild("InventoryService"))
local ItemFactory = require(script.Parent:WaitForChild("ItemFactory"))
local ZoneService = require(script.Parent:WaitForChild("ZoneService"))

export type Rarity = ItemTypes.Rarity
export type ItemInstance = ItemTypes.ItemInstance

export type DroppedItemSummary = {
	ItemId: string,
	Rarity: Rarity,
}

export type MobDropVFXPayload = {
	Position: Vector3,
	KillerUserId: number,
	ArchetypeId: string,
	ZoneName: string,
	IsMiniBoss: boolean,
	Destination: "Inventory" | "Haul",
	CredsAwarded: number,
	PityTriggered: boolean,
	Items: { DroppedItemSummary },
}

export type DropOutcome = {
	CredsAwarded: number,
	DroppedItems: { ItemInstance },
	Destination: "Inventory" | "Haul",
	PityTriggered: boolean,
	DeathPosition: Vector3?,
}

local RARITY_ORDER: { Rarity } = {
	"SCRAP",
	"PROTO",
	"CYBER",
	"OVERCLOCK",
	"OMEGA",
	"MYTHOS",
	"ETERNAL",
	"ANOMALY",
}

local OMEGA_PLUS_RARITIES: { Rarity } = {
	"OMEGA",
	"MYTHOS",
	"ETERNAL",
	"ANOMALY",
}

local BOOSTED_RARITY_SET: { [Rarity]: boolean } = {
	CYBER = true,
	OVERCLOCK = true,
	OMEGA = true,
	MYTHOS = true,
	ETERNAL = true,
	ANOMALY = true,
}

local DropService = {}

local dropNotifyRemote: RemoteEvent? = nil
local mobDropVFXRemote: RemoteEvent? = nil
local itemPoolByRarity: { [Rarity]: { string } } = {
	SCRAP = {},
	PROTO = {},
	CYBER = {},
	OVERCLOCK = {},
	OMEGA = {},
	MYTHOS = {},
	ETERNAL = {},
	ANOMALY = {},
}
local rng = Random.new()
local isInitialized = false
local isStarted = false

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

	dropNotifyRemote = ensureRemoteEvent(folder, "DropNotify")
	mobDropVFXRemote = ensureRemoteEvent(folder, "MobDropVFX")
end

local function isFiniteNumber(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function isFiniteVector3(vec: Vector3): boolean
	return isFiniteNumber(vec.X) and isFiniteNumber(vec.Y) and isFiniteNumber(vec.Z)
end

local function rebuildRarityItemPools()
	for _, rarity in RARITY_ORDER do
		table.clear(itemPoolByRarity[rarity])
	end

	local allDefs = ItemFactory:GetAllDefinitions()
	for itemId, def in allDefs do
		local bucket = itemPoolByRarity[def.Rarity]
		if bucket ~= nil then
			table.insert(bucket, itemId)
		end
	end

	for _, rarity in RARITY_ORDER do
		table.sort(itemPoolByRarity[rarity])
	end
end

local function resolveZoneDropMultiplier(zoneName: string): number
	local multipliers = Config.Drops.ZoneMultipliers :: { [string]: number }
	local mult = multipliers[zoneName]
	if type(mult) == "number" then
		return math.max(0, mult)
	end
	return ZoneService:GetZoneMetadata(zoneName).DropMultiplier
end

local function resolveLootDestination(player: Player, mobZoneName: string): "Inventory" | "Haul"
	-- Contested Zone and Deadzone drops always enter Haul; Frontier Sector drops enter Citadel Inventory directly.
	if mobZoneName == Enums.Zone.Contested or mobZoneName == Enums.Zone.Deadzone then
		return "Haul"
	end

	local playerZone = ZoneService:GetPlayerZone(player)
	if playerZone == Enums.Zone.Contested or playerZone == Enums.Zone.Deadzone then
		return "Haul"
	end

	local meta = ZoneService:GetZoneMetadata(mobZoneName)
	if meta.LootDestination == "Haul" then
		return "Haul"
	end

	return "Inventory"
end

local function rollWeightedRarity(candidates: { Rarity }, zoneMultiplier: number, isMiniBoss: boolean): Rarity
	local baseWeights = Config.Drops.RarityWeights :: { [string]: number }
	local bossBoost = if isMiniBoss then Config.Drops.MiniBossRarityBoost else 1.0
	local effectiveZoneBoost = math.max(1.0, zoneMultiplier)

	local weightedEntries: { { Rarity: Rarity, Weight: number } } = {}
	local totalWeight = 0

	for _, rarity in candidates do
		local pool = itemPoolByRarity[rarity]
		if pool ~= nil and #pool > 0 then
			local weight = baseWeights[rarity] or 0
			if weight > 0 then
				if BOOSTED_RARITY_SET[rarity] then
					weight = weight * effectiveZoneBoost * bossBoost
				end
				totalWeight += weight
				table.insert(weightedEntries, {
					Rarity = rarity,
					Weight = weight,
				})
			end
		end
	end

	if totalWeight <= 0 or #weightedEntries == 0 then
		return "PROTO"
	end

	local ticket = rng:NextNumber(0, totalWeight)
	local cumulative = 0
	for _, entry in weightedEntries do
		cumulative += entry.Weight
		if ticket <= cumulative then
			return entry.Rarity
		end
	end

	return weightedEntries[#weightedEntries].Rarity
end

local function pickItemIdForRarity(targetRarity: Rarity): string?
	local directPool = itemPoolByRarity[targetRarity]
	if directPool ~= nil and #directPool > 0 then
		return directPool[rng:NextInteger(1, #directPool)]
	end

	-- Graceful fallback downward if a tier pool is ever empty.
	local startIndex = table.find(RARITY_ORDER, targetRarity) or #RARITY_ORDER
	for idx = startIndex, 1, -1 do
		local fallbackPool = itemPoolByRarity[RARITY_ORDER[idx]]
		if fallbackPool ~= nil and #fallbackPool > 0 then
			return fallbackPool[rng:NextInteger(1, #fallbackPool)]
		end
	end

	return nil
end

local function ensureItemPoolsReady()
	if #itemPoolByRarity.PROTO == 0 and #itemPoolByRarity.SCRAP == 0 then
		rebuildRarityItemPools()
	end
end

local function resolveMobDeathPosition(killer: Player, explicitDeathPos: Vector3?): Vector3
	if typeof(explicitDeathPos) == "Vector3" and isFiniteVector3(explicitDeathPos) then
		return explicitDeathPos
	end

	local recentHitPos = CombatService:GetRecentNpcHitPosition(killer, 3.0)
	if recentHitPos ~= nil and isFiniteVector3(recentHitPos) then
		return recentHitPos
	end

	local character = killer.Character
	local rootPart = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	if rootPart ~= nil and rootPart:IsA("BasePart") then
		return rootPart.Position
	end

	return Vector3.zero
end

local function grantRolledItem(
	player: Player,
	itemId: string,
	destination: "Inventory" | "Haul",
	dropPosition: Vector3
): ItemInstance?
	local created: ItemInstance? = nil
	local reason: string? = nil

	if destination == "Haul" then
		created, reason = InventoryService:CreateAndAddToHaul(player, itemId)
	else
		created, reason = InventoryService:CreateAndAddToInventory(player, itemId)
	end

	if created == nil then
		if reason ~= nil and reason ~= "ProfileNotLoaded" then
			warn(`[DropService] Could not grant {itemId} to {player.Name} ({destination}): {reason}`)
		end
		return nil
	end

	if dropNotifyRemote == nil then
		ensureRemotes()
	end
	local notifyRemote = dropNotifyRemote
	if notifyRemote ~= nil and player.Parent == Players then
		-- Backwards-compatible docs/CONTRACTS.md signature: DropNotify(itemId, rarity, dropPosition?)
		notifyRemote:FireClient(player, created.Id, created.Rarity, dropPosition)
	end

	return created
end

function DropService:RollDropItemId(zoneName: string, isMiniBoss: boolean, guaranteedOmegaPlus: boolean): (string?, Rarity)
	ensureItemPoolsReady()
	local rawZoneMultiplier = resolveZoneDropMultiplier(zoneName)
	local zoneMultiplier = if rawZoneMultiplier > 0 then rawZoneMultiplier else 1.0
	local candidates = if guaranteedOmegaPlus then OMEGA_PLUS_RARITIES else RARITY_ORDER
	local rolledRarity = rollWeightedRarity(candidates, zoneMultiplier, isMiniBoss)
	local itemId = pickItemIdForRarity(rolledRarity)
	return itemId, rolledRarity
end

function DropService:HandleMobKilled(
	killer: Player,
	archetypeId: string,
	zoneName: string,
	isMiniBoss: boolean,
	deathPosition: Vector3?
): DropOutcome
	ensureRemotes()
	ensureItemPoolsReady()

	local destination = resolveLootDestination(killer, zoneName)
	local resolvedDeathPos = resolveMobDeathPosition(killer, deathPosition)
	local outcome: DropOutcome = {
		CredsAwarded = 0,
		DroppedItems = {},
		Destination = destination,
		PityTriggered = false,
		DeathPosition = resolvedDeathPos,
	}

	if killer.Parent ~= Players then
		return outcome
	end

	-- Guarantee killed mobs always reward Creds & roll loot even if defeated near/inside a safe-zone border or Studio test spawn.
	local rawZoneMultiplier = resolveZoneDropMultiplier(zoneName)
	local zoneMultiplier = if rawZoneMultiplier > 0 then rawZoneMultiplier else 1.0

	local archetypeConfigMap = Config.Mobs.Archetypes :: { [string]: any }
	local archetypeCfg = archetypeConfigMap[archetypeId]
	if archetypeCfg == nil then
		warn(`[DropService] Unknown mob archetype "{archetypeId}"; using fallback drop values.`)
		archetypeCfg = {
			CredsMin = 12,
			CredsMax = 20,
			BaseDropChance = 0.70,
			BonusDropChance = if isMiniBoss then 0.50 else 0,
		}
	end

	-- 1. Reward Creds scaled by zone multiplier through InventoryService.
	local credsMin = math.max(1, math.floor(archetypeCfg.CredsMin or 10))
	local credsMax = math.max(credsMin, math.floor(archetypeCfg.CredsMax or credsMin))
	local baseCreds = rng:NextInteger(credsMin, credsMax)
	local finalCreds = math.max(1, math.round(baseCreds * math.max(1.0, zoneMultiplier)))

	local credsOk = InventoryService:AddCreds(killer, finalCreds)
	if credsOk then
		outcome.CredsAwarded = finalCreds
	end

	-- 2. Advance Mini-Boss Pity Counter atomically on Mini-Boss defeat.
	local guaranteedOmegaPlus = false
	if isMiniBoss then
		local pityOk, _, triggered = InventoryService:AdvancePityCounter(
			killer,
			Config.Drops.MiniBossPityKey,
			Config.Drops.MiniBossPityThreshold
		)
		if pityOk and triggered then
			guaranteedOmegaPlus = true
			outcome.PityTriggered = true
		end
	end

	-- 3. Primary weighted item roll.
	local baseDropChance = tonumber(archetypeCfg.BaseDropChance) or 0.65
	local effectiveDropChance = if isMiniBoss or guaranteedOmegaPlus
		then 1.0
		else math.clamp(baseDropChance * zoneMultiplier, 0, 1)

	if rng:NextNumber() <= effectiveDropChance then
		local rolledItemId = self:RollDropItemId(zoneName, isMiniBoss, guaranteedOmegaPlus)
		if rolledItemId ~= nil then
			local granted = grantRolledItem(killer, rolledItemId, destination, resolvedDeathPos)
			if granted ~= nil then
				table.insert(outcome.DroppedItems, granted)
			end
		end
	end

	-- 4. Optional bonus drop roll (Mini-Boss extra loot chance).
	local bonusChance = tonumber(archetypeCfg.BonusDropChance) or 0
	if bonusChance > 0 and rng:NextNumber() <= math.clamp(bonusChance * math.max(1.0, zoneMultiplier), 0, 1) then
		local bonusItemId = self:RollDropItemId(zoneName, isMiniBoss, false)
		if bonusItemId ~= nil then
			local bonusGranted = grantRolledItem(killer, bonusItemId, destination, resolvedDeathPos)
			if bonusGranted ~= nil then
				table.insert(outcome.DroppedItems, bonusGranted)
			end
		end
	end

	-- 5. Broadcast world drop position & summary for Fase 7.2 3D drop visual bursts.
	local vfxRemote = mobDropVFXRemote
	if vfxRemote ~= nil and (outcome.CredsAwarded > 0 or #outcome.DroppedItems > 0) then
		local summaries: { DroppedItemSummary } = {}
		for _, inst in outcome.DroppedItems do
			table.insert(summaries, {
				ItemId = inst.Id,
				Rarity = inst.Rarity,
			})
		end
		local payload: MobDropVFXPayload = {
			Position = resolvedDeathPos,
			KillerUserId = killer.UserId,
			ArchetypeId = archetypeId,
			ZoneName = zoneName,
			IsMiniBoss = isMiniBoss,
			Destination = destination,
			CredsAwarded = outcome.CredsAwarded,
			PityTriggered = outcome.PityTriggered,
			Items = summaries,
		}
		vfxRemote:FireAllClients(payload)
	end

	return outcome
end

function DropService:Init(_services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	ensureRemotes()
	rebuildRarityItemPools()
end

function DropService:Start()
	if isStarted then
		return
	end
	isStarted = true

	ensureRemotes()
	rebuildRarityItemPools()
end

return DropService
