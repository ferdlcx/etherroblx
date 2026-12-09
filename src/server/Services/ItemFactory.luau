--!strict
-- Authoritative factory for item definition lookups and unique ItemInstance creation.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local ServerRoot = script.Parent.Parent
local Databases = ServerRoot:WaitForChild("Databases")
local RigDatabase = require(Databases:WaitForChild("RigDatabase"))
local CTDatabase = require(Databases:WaitForChild("CTDatabase"))
local ShardDatabase = require(Databases:WaitForChild("ShardDatabase"))

export type Pillar = ItemTypes.Pillar
export type RigDefinition = ItemTypes.RigDefinition
export type CTDefinition = ItemTypes.CTDefinition
export type ShardDefinition = ItemTypes.ShardDefinition
export type ItemDefinition = ItemTypes.ItemDefinition
export type ItemInstance = ItemTypes.ItemInstance
export type CreateItemOptions = ItemTypes.CreateItemOptions

local SUBSTAT_POOLS: { [Pillar]: { { Key: string, Min: number, Max: number } } } = {
	Rig = {
		{ Key = "MaxHealthPct", Min = 2, Max = 8 },
		{ Key = "DefensePct", Min = 2, Max = 7 },
		{ Key = "MoveSpeedPct", Min = 1, Max = 5 },
	},
	CT = {
		{ Key = "CooldownReductionPct", Min = 3, Max = 12 },
		{ Key = "SizePct", Min = 4, Max = 15 },
		{ Key = "PowerPct", Min = 3, Max = 10 },
	},
	Shard = {},
}

local SUBSTAT_ROLL_COUNT_BY_RARITY: { [ItemTypes.Rarity]: number } = {
	SCRAP = 0,
	PROTO = 1,
	CYBER = 2,
	OVERCLOCK = 2,
	OMEGA = 3,
	MYTHOS = 3,
	ETERNAL = 3,
	ANOMALY = 3,
}

local ItemFactory = {}

local definitionsById: { [string]: ItemDefinition } = {}
local isInitialized = false
local rng = Random.new()

local function isFiniteNumber(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function clampInteger(value: number, minValue: number, maxValue: number): number
	return math.clamp(math.floor(value + 0.5), minValue, maxValue)
end

local function sanitizeSubStats(rawSubStats: { [string]: number }?): { [string]: number }
	local clean: { [string]: number } = {}
	if rawSubStats == nil then
		return clean
	end

	for key, value in rawSubStats do
		if type(key) == "string" and key ~= "" and type(value) == "number" and isFiniteNumber(value) then
			clean[key] = math.round(value * 100) / 100
		end
	end
	return clean
end

local function rollDefaultSubStats(definition: ItemDefinition, rarityOverride: ItemTypes.Rarity?): { [string]: number }
	local rolled: { [string]: number } = {}
	local pool = SUBSTAT_POOLS[definition.Pillar]
	if pool == nil or #pool == 0 then
		return rolled
	end

	local targetRarity: ItemTypes.Rarity = if rarityOverride ~= nil and SUBSTAT_ROLL_COUNT_BY_RARITY[rarityOverride] ~= nil
		then rarityOverride
		else definition.Rarity
	local desiredCount = math.min(SUBSTAT_ROLL_COUNT_BY_RARITY[targetRarity] or 0, #pool)
	if desiredCount <= 0 then
		return rolled
	end

	-- Partial Fisher-Yates shuffle over pool indices for distinct sub-stat rolls.
	local indices: { number } = table.create(#pool)
	for index = 1, #pool do
		indices[index] = index
	end

	for step = 1, desiredCount do
		local swapIndex = rng:NextInteger(step, #indices)
		indices[step], indices[swapIndex] = indices[swapIndex], indices[step]
		local entry = pool[indices[step]]
		rolled[entry.Key] = rng:NextInteger(entry.Min, entry.Max)
	end

	return rolled
end

local function registerDatabaseEntries(sourceName: string, entries: { [string]: ItemDefinition })
	for key, definition in entries do
		if definition.Id ~= key then
			error(`[ItemFactory] Mismatched item Id in {sourceName}: key "{key}" vs Id "{definition.Id}"`)
		end
		if definitionsById[key] ~= nil then
			error(`[ItemFactory] Duplicate item Id "{key}" detected while indexing {sourceName}`)
		end
		definitionsById[key] = definition
	end
end

local function ensureIndexed()
	if isInitialized then
		return
	end
	isInitialized = true

	table.clear(definitionsById)
	registerDatabaseEntries("RigDatabase", (RigDatabase :: any) :: { [string]: ItemDefinition })
	registerDatabaseEntries("CTDatabase", (CTDatabase :: any) :: { [string]: ItemDefinition })
	registerDatabaseEntries("ShardDatabase", (ShardDatabase :: any) :: { [string]: ItemDefinition })
end

function ItemFactory:Init(_services: { [string]: any })
	ensureIndexed()
end

function ItemFactory:Start()
	ensureIndexed()
end

function ItemFactory:GenerateUuid(): string
	return string.lower(HttpService:GenerateGUID(false))
end

function ItemFactory:IsValidDefinition(itemId: string): boolean
	if type(itemId) ~= "string" or itemId == "" then
		return false
	end
	ensureIndexed()
	return definitionsById[itemId] ~= nil
end

function ItemFactory:GetDefinition(itemId: string): ItemDefinition?
	if type(itemId) ~= "string" or itemId == "" then
		return nil
	end
	ensureIndexed()
	return definitionsById[itemId]
end

function ItemFactory:GetRigDefinition(itemId: string): RigDefinition?
	if type(itemId) ~= "string" or itemId == "" then
		return nil
	end
	return RigDatabase[itemId]
end

function ItemFactory:GetCTDefinition(itemId: string): CTDefinition?
	if type(itemId) ~= "string" or itemId == "" then
		return nil
	end
	return CTDatabase[itemId]
end

function ItemFactory:GetShardDefinition(itemId: string): ShardDefinition?
	if type(itemId) ~= "string" or itemId == "" then
		return nil
	end
	return ShardDatabase[itemId]
end

function ItemFactory:GetAllDefinitions(): { [string]: ItemDefinition }
	ensureIndexed()
	return table.clone(definitionsById)
end

function ItemFactory:GetDefinitionsByPillar(pillar: Pillar): { ItemDefinition }
	ensureIndexed()
	local results: { ItemDefinition } = {}
	for _, definition in definitionsById do
		if definition.Pillar == pillar then
			table.insert(results, definition)
		end
	end
	table.sort(results, function(a: ItemDefinition, b: ItemDefinition): boolean
		return a.Id < b.Id
	end)
	return results
end

function ItemFactory:CreateItem(itemId: string, options: CreateItemOptions?): ItemInstance?
	local definition = self:GetDefinition(itemId)
	if definition == nil then
		warn(`[ItemFactory] Unknown item definition Id "{tostring(itemId)}"`)
		return nil
	end

	local defaults = Config.ItemDefaults
	local initialLevel = defaults.InitialLevel
	local initialIntegrity = defaults.InitialIntegrity
	local resolvedRarity: ItemTypes.Rarity = definition.Rarity

	if options ~= nil then
		if options.Rarity ~= nil and SUBSTAT_ROLL_COUNT_BY_RARITY[options.Rarity] ~= nil then
			resolvedRarity = options.Rarity
		end
		if type(options.Level) == "number" and isFiniteNumber(options.Level) then
			initialLevel = clampInteger(options.Level, 0, defaults.MaxLevel)
		end
		if type(options.Integrity) == "number" and isFiniteNumber(options.Integrity) then
			initialIntegrity = clampInteger(options.Integrity, 0, defaults.MaxIntegrity)
		end
	end

	local subStats: { [string]: number }
	if options ~= nil and options.SubStats ~= nil then
		subStats = sanitizeSubStats(options.SubStats)
	else
		subStats = rollDefaultSubStats(definition, resolvedRarity)
	end

	local createdAt = os.time()
	if options ~= nil and type(options.CreatedAt) == "number" and isFiniteNumber(options.CreatedAt) and options.CreatedAt > 0 then
		createdAt = math.floor(options.CreatedAt)
	end

	local instance: ItemInstance = {
		Uuid = self:GenerateUuid(),
		Id = definition.Id,
		Pillar = definition.Pillar,
		Rarity = resolvedRarity,
		Element = definition.Element,
		SubStats = subStats,
		Level = initialLevel,
		Integrity = initialIntegrity,
		Insured = if options ~= nil and type(options.Insured) == "boolean" then options.Insured else false,
		Locked = if options ~= nil and type(options.Locked) == "boolean" then options.Locked else false,
		MissionBound = if options ~= nil and type(options.MissionBound) == "boolean" then options.MissionBound else false,
		CreatedAt = createdAt,
	}

	return instance
end

return ItemFactory
