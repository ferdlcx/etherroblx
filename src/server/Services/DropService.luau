--!strict
-- Server-authoritative Weighted Drop Table, Zone Multiplier, Mini-Boss Pity Counter, Creds rewards, and DropNotify dispatcher.
-- All item/Creds/Pity mutations pass strictly through InventoryService (single atomic gateway).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local InventoryService = require(script.Parent:WaitForChild("InventoryService"))
local ItemFactory = require(script.Parent:WaitForChild("ItemFactory"))
local ZoneService = require(script.Parent:WaitForChild("ZoneService"))

export type Rarity = ItemTypes.Rarity
export type ItemInstance = ItemTypes.ItemInstance

export type DropOutcome = {
	CredsAwarded: number,
	DroppedItems: { ItemInstance },
	Destination: "Inventory" | "Haul",
	PityTriggered: boolean,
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

local function grantRolledItem(
	player: Player,
	itemId: string,
	destination: "Inventory" | "Haul"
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

	local notifyRemote = dropNotifyRemote
	if notifyRemote ~= nil and player.Parent == Players then
		-- Strict docs/CONTRACTS.md signature: DropNotify(itemId, rarity)
		notifyRemote:FireClient(player, created.Id, created.Rarity)
	end

	return created
end

function DropService:RollDropItemId(zoneName: string, isMiniBoss: boolean, guaranteedOmegaPlus: boolean): (string?, Rarity)
	local zoneMultiplier = resolveZoneDropMultiplier(zoneName)
	local candidates = if guaranteedOmegaPlus then OMEGA_PLUS_RARITIES else RARITY_ORDER
	local rolledRarity = rollWeightedRarity(candidates, zoneMultiplier, isMiniBoss)
	local itemId = pickItemIdForRarity(rolledRarity)
	return itemId, rolledRarity
end

function DropService:HandleMobKilled(
	killer: Player,
	archetypeId: string,
	zoneName: string,
	isMiniBoss: boolean
): DropOutcome
	local destination = resolveLootDestination(killer, zoneName)
	local outcome: DropOutcome = {
		CredsAwarded = 0,
		DroppedItems = {},
		Destination = destination,
		PityTriggered = false,
	}

	if killer.Parent ~= Players then
		return outcome
	end

	local zoneMultiplier = resolveZoneDropMultiplier(zoneName)
	if zoneMultiplier <= 0 then
		return outcome
	end

	local archetypeConfigMap = Config.Mobs.Archetypes :: { [string]: any }
	local archetypeCfg = archetypeConfigMap[archetypeId]
	if archetypeCfg == nil then
		warn(`[DropService] Unknown mob archetype "{archetypeId}" for drop calculation.`)
		return outcome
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
			local granted = grantRolledItem(killer, rolledItemId, destination)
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
			local bonusGranted = grantRolledItem(killer, bonusItemId, destination)
			if bonusGranted ~= nil then
				table.insert(outcome.DroppedItems, bonusGranted)
			end
		end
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
