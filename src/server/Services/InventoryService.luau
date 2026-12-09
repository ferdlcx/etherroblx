--!strict
-- Single authoritative, atomic, UUID-based gateway for all player ItemInstance, Loadout, Haul, and Creds mutations.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))
local SharedPrefabs = Shared:WaitForChild("Prefabs")
local ShardPrefabBuilder = require(SharedPrefabs:WaitForChild("ShardPrefabBuilder"))

local DataService = require(script.Parent:WaitForChild("DataService"))
local ItemFactory = require(script.Parent:WaitForChild("ItemFactory"))

export type ItemInstance = ItemTypes.ItemInstance
export type RigSlot = ItemTypes.RigSlot
export type Loadout = ItemTypes.Loadout
export type Profile = ItemTypes.Profile
export type ProfileSnapshot = ItemTypes.ProfileSnapshot

export type MutationResult = {
	Success: boolean,
	Reason: string?,
}

export type RemoveOptions = {
	AllowLocked: boolean?,
	AllowMissionBound: boolean?,
	AllowEquipped: boolean?,
}

export type PodInstallAuth = {
	PodId: string,
	VerifiedAtCitadel: boolean,
}

local VALID_RIG_SLOTS: { [string]: RigSlot } = {
	[Enums.RigSlot.Visor] = "Visor",
	[Enums.RigSlot.Mask] = "Mask",
	[Enums.RigSlot.Cuff] = "Cuff",
	[Enums.RigSlot.Pauldron] = "Pauldron",
}

local InventoryService = {}

local remotesFolder: Folder? = nil
local equipRigRemote: RemoteEvent? = nil
local equipShardRemote: RemoteEvent? = nil
local requestProfileSyncRemote: RemoteEvent? = nil
local profileSyncRemote: RemoteEvent? = nil
local combatServiceRef: any = nil

local rateLimitTracker: { [Player]: { [string]: number } } = {}
local profileRevisions: { [Player]: number } = {}
local isInitialized = false
local isStarted = false

local function isFiniteNumber(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function isValidUuidString(value: any): boolean
	if typeof(value) ~= "string" then
		return false
	end
	local len = string.len(value)
	return len > 0 and len <= Config.Inventory.MaxUuidLength
end

local function cloneItemInstance(item: ItemInstance): ItemInstance
	return {
		Uuid = item.Uuid,
		Id = item.Id,
		Pillar = item.Pillar,
		Rarity = item.Rarity,
		Element = item.Element,
		SubStats = table.clone(item.SubStats),
		Level = item.Level,
		Integrity = item.Integrity,
		Insured = item.Insured,
		Locked = item.Locked,
		MissionBound = item.MissionBound,
		CreatedAt = item.CreatedAt,
	}
end

local function ensureRemoteEvent(folder: Folder, remoteName: string): RemoteEvent
	local existing = folder:FindFirstChild(remoteName)
	if existing ~= nil then
		if existing:IsA("RemoteEvent") then
			return existing
		end
		existing:Destroy()
	end

	local remote = Instance.new("RemoteEvent")
	remote.Name = remoteName
	remote.Parent = folder
	return remote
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

	remotesFolder = folder
	equipRigRemote = ensureRemoteEvent(folder, "EquipRig")
	equipShardRemote = ensureRemoteEvent(folder, "EquipShard")
	requestProfileSyncRemote = ensureRemoteEvent(folder, "RequestProfileSync")
	profileSyncRemote = ensureRemoteEvent(folder, "ProfileSync")
end

local function checkRateLimit(player: Player, remoteKey: string, cooldownSeconds: number): boolean
	local now = os.clock()
	local bucket = rateLimitTracker[player]
	if bucket == nil then
		bucket = {}
		rateLimitTracker[player] = bucket
	end

	local lastTime = bucket[remoteKey]
	if lastTime ~= nil and (now - lastTime) < cooldownSeconds then
		return false
	end

	bucket[remoteKey] = now
	return true
end

local function findInList(list: { string }, uuid: string): number?
	return table.find(list, uuid)
end

local function removeUuidFromList(list: { string }, uuid: string): boolean
	local index = table.find(list, uuid)
	if index ~= nil then
		table.remove(list, index)
		return true
	end
	return false
end

local function findEquippedRigSlot(loadout: Loadout, uuid: string): RigSlot?
	for slotName, equippedUuid in loadout.Rig do
		if equippedUuid == uuid then
			local validSlot = VALID_RIG_SLOTS[slotName]
			if validSlot ~= nil then
				return validSlot
			end
		end
	end
	return nil
end

local function findInstalledCTSlotKey(loadout: Loadout, uuid: string): string?
	for slotKey, installedUuid in loadout.CT do
		if installedUuid == uuid then
			return slotKey
		end
	end
	return nil
end

local function isItemEquippedAnywhere(loadout: Loadout, uuid: string): boolean
	if findEquippedRigSlot(loadout, uuid) ~= nil then
		return true
	end
	if findInstalledCTSlotKey(loadout, uuid) ~= nil then
		return true
	end
	if loadout.Shard == uuid then
		return true
	end
	return false
end

local function repairProfileConsistency(profile: Profile)
	if type(profile.Items) ~= "table" then
		profile.Items = {}
	end

	local seenInventory: { [string]: boolean } = {}
	local cleanInventory: { string } = {}
	for _, uuid in profile.Inventory do
		if type(uuid) == "string" and profile.Items[uuid] ~= nil and not seenInventory[uuid] then
			seenInventory[uuid] = true
			table.insert(cleanInventory, uuid)
		end
	end
	profile.Inventory = cleanInventory

	local seenHaul: { [string]: boolean } = {}
	local cleanHaul: { string } = {}
	for _, uuid in profile.Haul do
		if type(uuid) == "string" and profile.Items[uuid] ~= nil and not seenInventory[uuid] and not seenHaul[uuid] then
			seenHaul[uuid] = true
			table.insert(cleanHaul, uuid)
		end
	end
	profile.Haul = cleanHaul

	for slotName, rigUuid in pairs(profile.Loadout.Rig) do
		local rigItem = profile.Items[rigUuid]
		if
			VALID_RIG_SLOTS[slotName] == nil
			or rigItem == nil
			or rigItem.Pillar ~= "Rig"
			or not seenInventory[rigUuid]
		then
			profile.Loadout.Rig[slotName] = nil
		end
	end

	for slotKey, ctUuid in pairs(profile.Loadout.CT) do
		local slotNumber = tonumber(slotKey)
		local ctItem = profile.Items[ctUuid]
		if
			slotNumber == nil
			or slotNumber < 1
			or slotNumber > Config.CTSlots
			or math.floor(slotNumber) ~= slotNumber
			or ctItem == nil
			or ctItem.Pillar ~= "CT"
			or not seenInventory[ctUuid]
		then
			profile.Loadout.CT[slotKey] = nil
		end
	end

	if profile.Loadout.Shard ~= nil then
		local shardUuid = profile.Loadout.Shard
		local shardItem = profile.Items[shardUuid]
		if shardItem == nil or shardItem.Pillar ~= "Shard" or not seenInventory[shardUuid] then
			profile.Loadout.Shard = nil
		end
	end

	if type(profile.PityCounters) ~= "table" then
		profile.PityCounters = {}
	else
		local cleanPity: { [string]: number } = {}
		for key, count in pairs(profile.PityCounters) do
			if type(key) == "string" and key ~= "" and type(count) == "number" and isFiniteNumber(count) and count >= 0 then
				cleanPity[key] = math.floor(count)
			end
		end
		profile.PityCounters = cleanPity
	end

	-- Remove orphaned entries in Items dictionary that belong strictly to neither Inventory nor Haul.
	for uuid in pairs(profile.Items) do
		if not seenInventory[uuid] and not seenHaul[uuid] then
			profile.Items[uuid] = nil
		end
	end
end

local function buildProfileSnapshot(player: Player, profile: Profile): ProfileSnapshot
	local nextRevision = (profileRevisions[player] or 0) + 1
	profileRevisions[player] = nextRevision

	local itemsCopy: { [string]: ItemInstance } = {}
	for uuid, item in profile.Items do
		itemsCopy[uuid] = cloneItemInstance(item)
	end

	local loadoutCopy: Loadout = {
		Rig = table.clone(profile.Loadout.Rig),
		CT = table.clone(profile.Loadout.CT),
		Shard = profile.Loadout.Shard,
	}

	return {
		Inventory = table.clone(profile.Inventory),
		Items = itemsCopy,
		Loadout = loadoutCopy,
		Haul = table.clone(profile.Haul),
		Creds = profile.Creds,
		PityCounters = table.clone(profile.PityCounters),
		Revision = nextRevision,
		ServerTime = os.time(),
	}
end

local function syncPlayerAttributesAndSnapshot(player: Player, profile: Profile)
	if player.Parent ~= Players then
		return
	end

	player:SetAttribute("Creds", profile.Creds)
	player:SetAttribute("HaulCount", #profile.Haul)
	player:SetAttribute("InventoryCount", #profile.Inventory)
	player:SetAttribute("MiniBossPity", profile.PityCounters[Config.Drops.MiniBossPityKey] or 0)

	local syncRemote = profileSyncRemote
	if syncRemote ~= nil then
		local snapshot = buildProfileSnapshot(player, profile)
		syncRemote:FireClient(player, snapshot)
	end
end

local function applyCharacterShardState(player: Player, profile: Profile)
	local character = player.Character
	if character == nil then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local activeShardId: string? = nil
	local moveSpeedBonus = 0

	if profile.Loadout.Shard ~= nil then
		local shardItem = profile.Items[profile.Loadout.Shard]
		if shardItem ~= nil and shardItem.Pillar == "Shard" and shardItem.Integrity > 0 then
			activeShardId = shardItem.Id
			local shardDef = ItemFactory:GetShardDefinition(shardItem.Id)
			if shardDef ~= nil and shardDef.Passive.MoveSpeedBonus ~= nil then
				moveSpeedBonus = shardDef.Passive.MoveSpeedBonus
			end
		end
	end

	if activeShardId ~= nil then
		local existingModel = character:FindFirstChild("ShardModel")
		if existingModel == nil or existingModel:GetAttribute("ShardId") ~= activeShardId then
			ShardPrefabBuilder.AttachShardToCharacter(character, activeShardId)
		end
	else
		ShardPrefabBuilder.DetachShardFromCharacter(character)
	end

	if humanoid ~= nil and humanoid.Health > 0 then
		local targetWalkSpeed = Config.Combat.DefaultWalkSpeed + moveSpeedBonus
		if combatServiceRef ~= nil and type(combatServiceRef.SetBaseWalkSpeed) == "function" then
			combatServiceRef:SetBaseWalkSpeed(humanoid, targetWalkSpeed)
		else
			humanoid.WalkSpeed = targetWalkSpeed
		end
	end
end

local function insertItemIntoProfileInventory(profile: Profile, item: ItemInstance): (boolean, string?)
	if not isValidUuidString(item.Uuid) then
		return false, "InvalidItemUuid"
	end
	if not ItemFactory:IsValidDefinition(item.Id) then
		return false, "UnknownItemDefinition"
	end
	if profile.Items[item.Uuid] ~= nil then
		return false, "DuplicateItemUuid"
	end
	if #profile.Inventory >= Config.Inventory.MaxInventoryItems then
		return false, "InventoryFull"
	end

	profile.Items[item.Uuid] = cloneItemInstance(item)
	table.insert(profile.Inventory, item.Uuid)
	return true, nil
end

local function insertItemIntoProfileHaul(profile: Profile, item: ItemInstance): (boolean, string?)
	if not isValidUuidString(item.Uuid) then
		return false, "InvalidItemUuid"
	end
	if not ItemFactory:IsValidDefinition(item.Id) then
		return false, "UnknownItemDefinition"
	end
	if profile.Items[item.Uuid] ~= nil then
		return false, "DuplicateItemUuid"
	end
	if #profile.Haul >= Config.Inventory.MaxHaulItems then
		return false, "HaulFull"
	end

	profile.Items[item.Uuid] = cloneItemInstance(item)
	table.insert(profile.Haul, item.Uuid)
	return true, nil
end

local function equipRigOnProfile(profile: Profile, itemUuid: string): (boolean, string?)
	if not isValidUuidString(itemUuid) then
		return false, "InvalidItemUuid"
	end

	local item = profile.Items[itemUuid]
	if item == nil then
		return false, "ItemNotFound"
	end

	-- CTs can never enter active slots via Rig equip; they strictly require Pod installation.
	if item.Pillar == "CT" then
		return false, "CTRequiresInstallPod"
	end
	if item.Pillar ~= "Rig" then
		return false, "NotARig"
	end

	-- Items still inside Haul cannot be equipped until extracted to Citadel Inventory.
	if findInList(profile.Inventory, itemUuid) == nil then
		return false, "ItemNotInInventory"
	end

	if item.Integrity <= 0 then
		return false, "ItemCorrupted"
	end

	local rigDef = ItemFactory:GetRigDefinition(item.Id)
	if rigDef == nil then
		return false, "MissingRigDefinition"
	end

	local slotName = rigDef.Slot
	if VALID_RIG_SLOTS[slotName] == nil then
		return false, "InvalidRigSlot"
	end

	-- Toggle off if the exact same Rig UUID is already equipped in this slot, or equip/replace atomically.
	if profile.Loadout.Rig[slotName] == itemUuid then
		profile.Loadout.Rig[slotName] = nil
	else
		profile.Loadout.Rig[slotName] = itemUuid
	end

	return true, nil
end

local function ensureStudioStarterCTLoadout(player: Player, profile: Profile): boolean
	if not RunService:IsStudio() then
		return false
	end

	local autoIds = Config.StarterKit.StudioAutoInstallCTIds
	if type(autoIds) ~= "table" or #autoIds == 0 then
		return false
	end

	-- Only auto-populate if all CT slots are currently empty so manual Pod tests in Fase 5 are respected.
	for _, existingUuid in profile.Loadout.CT do
		if type(existingUuid) == "string" and existingUuid ~= "" then
			return false
		end
	end

	local installedCount = 0
	for slotIndex = 1, math.min(Config.CTSlots, #autoIds) do
		local targetDefId = autoIds[slotIndex]
		local matchedUuid: string? = nil

		for _, invUuid in profile.Inventory do
			local item = profile.Items[invUuid]
			if
				item ~= nil
				and item.Pillar == "CT"
				and item.Id == targetDefId
				and item.Integrity > 0
				and findInstalledCTSlotKey(profile.Loadout, invUuid) == nil
			then
				matchedUuid = invUuid
				break
			end
		end

		if matchedUuid ~= nil then
			profile.Loadout.CT[tostring(slotIndex)] = matchedUuid
			installedCount += 1
		end
	end

	if installedCount > 0 then
		print(
			`[InventoryService] Studio pre-installed {installedCount} starter CT(s) into {player.Name}'s Loadout.CT for Fase 2 combat testing.`
		)
		return true
	end

	return false
end

local function grantStarterKitIfEligible(player: Player, profile: Profile): boolean
	if profile.StarterKitGranted == true then
		return false
	end

	local starterConfig = Config.StarterKit
	if not starterConfig.Enabled then
		profile.StarterKitGranted = true
		return true
	end

	local isBlankProfile = #profile.Inventory == 0 and #profile.Haul == 0 and profile.Creds == 0
	profile.StarterKitGranted = true

	if not isBlankProfile then
		return true
	end

	if starterConfig.InitialCreds > 0 then
		profile.Creds = math.clamp(math.floor(starterConfig.InitialCreds), 0, Config.Inventory.MaxCreds)
	end

	local createdByDefId: { [string]: string } = {}

	local function grantItemList(itemIds: { string })
		for _, itemId in itemIds do
			local created = ItemFactory:CreateItem(itemId)
			if created ~= nil then
				local added = insertItemIntoProfileInventory(profile, created)
				if added and createdByDefId[itemId] == nil then
					createdByDefId[itemId] = created.Uuid
				end
			end
		end
	end

	grantItemList(starterConfig.InventoryItems)

	if RunService:IsStudio() then
		grantItemList(starterConfig.StudioBonusItems)
	end

	-- Auto-equip configured starter Rig items only (in live servers CTs remain unequipped until Pod Install; Studio pre-installs starter CTs via ensureStudioStarterCTLoadout).
	for _, rigDefId in starterConfig.AutoEquipRigIds do
		local rigUuid = createdByDefId[rigDefId]
		if rigUuid ~= nil then
			equipRigOnProfile(profile, rigUuid)
		end
	end

	ensureStudioStarterCTLoadout(player, profile)

	print(
		`[InventoryService] Granted starter kit to {player.Name} ({#profile.Inventory} item(s), {profile.Creds} Creds).`
	)
	return true
end

function InventoryService:GetSnapshot(player: Player): ProfileSnapshot?
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return nil
	end
	return buildProfileSnapshot(player, profile)
end

function InventoryService:SyncProfile(player: Player): boolean
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false
	end
	syncPlayerAttributesAndSnapshot(player, profile)
	return true
end

function InventoryService:GetItem(player: Player, itemUuid: string): ItemInstance?
	if not isValidUuidString(itemUuid) then
		return nil
	end
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return nil
	end
	local item = profile.Items[itemUuid]
	if item == nil then
		return nil
	end
	return cloneItemInstance(item)
end

function InventoryService:GetCreds(player: Player): number
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return 0
	end
	return profile.Creds
end

function InventoryService:AddToInventory(player: Player, item: ItemInstance): (boolean, string?)
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	local ok, reason = insertItemIntoProfileInventory(profile, item)
	if not ok then
		return false, reason
	end

	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nil
end

function InventoryService:AddToHaul(player: Player, item: ItemInstance): (boolean, string?)
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	local ok, reason = insertItemIntoProfileHaul(profile, item)
	if not ok then
		return false, reason
	end

	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nil
end

function InventoryService:CreateAndAddToInventory(
	player: Player,
	itemId: string,
	options: ItemTypes.CreateItemOptions?
): (ItemInstance?, string?)
	local created = ItemFactory:CreateItem(itemId, options)
	if created == nil then
		return nil, "InvalidItemDefinition"
	end

	local ok, reason = self:AddToInventory(player, created)
	if not ok then
		return nil, reason
	end

	return cloneItemInstance(created), nil
end

function InventoryService:CreateAndAddToHaul(
	player: Player,
	itemId: string,
	options: ItemTypes.CreateItemOptions?
): (ItemInstance?, string?)
	local created = ItemFactory:CreateItem(itemId, options)
	if created == nil then
		return nil, "InvalidItemDefinition"
	end

	local ok, reason = self:AddToHaul(player, created)
	if not ok then
		return nil, reason
	end

	return cloneItemInstance(created), nil
end

function InventoryService:RemoveItemByUuid(
	player: Player,
	itemUuid: string,
	options: RemoveOptions?
): (ItemInstance?, string?)
	if not isValidUuidString(itemUuid) then
		return nil, "InvalidItemUuid"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return nil, "ProfileNotLoaded"
	end

	local existing = profile.Items[itemUuid]
	if existing == nil then
		return nil, "ItemNotFound"
	end

	local allowLocked = if options ~= nil and options.AllowLocked == true then true else false
	local allowMissionBound = if options ~= nil and options.AllowMissionBound == true then true else false
	local allowEquipped = if options ~= nil and options.AllowEquipped == true then true else false

	if existing.MissionBound and not allowMissionBound then
		return nil, "ItemMissionBound"
	end
	if existing.Locked and not allowLocked then
		return nil, "ItemLocked"
	end
	if isItemEquippedAnywhere(profile.Loadout, itemUuid) and not allowEquipped then
		return nil, "ItemCurrentlyEquipped"
	end

	-- Atomic synchronous removal across Loadout, Inventory, Haul, and Items map (no yields).
	local equippedRigSlot = findEquippedRigSlot(profile.Loadout, itemUuid)
	if equippedRigSlot ~= nil then
		profile.Loadout.Rig[equippedRigSlot] = nil
	end

	local installedCTSlotKey = findInstalledCTSlotKey(profile.Loadout, itemUuid)
	if installedCTSlotKey ~= nil then
		profile.Loadout.CT[installedCTSlotKey] = nil
	end

	if profile.Loadout.Shard == itemUuid then
		profile.Loadout.Shard = nil
		applyCharacterShardState(player, profile)
	end

	removeUuidFromList(profile.Inventory, itemUuid)
	removeUuidFromList(profile.Haul, itemUuid)
	profile.Items[itemUuid] = nil

	local removedCopy = cloneItemInstance(existing)
	syncPlayerAttributesAndSnapshot(player, profile)
	return removedCopy, nil
end

function InventoryService:MoveHaulToInventory(player: Player): (boolean, number, string?)
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, 0, "ProfileNotLoaded"
	end

	local haulCount = #profile.Haul
	if haulCount == 0 then
		return true, 0, nil
	end

	local availableSlots = Config.Inventory.MaxInventoryItems - #profile.Inventory
	if availableSlots <= 0 then
		return false, 0, "InventoryFull"
	end

	-- Atomic synchronous batch transfer from Haul -> Inventory (no yields in between).
	local movedCount = 0
	local remainingHaul: { string } = {}

	for index = 1, haulCount do
		local uuid = profile.Haul[index]
		if profile.Items[uuid] ~= nil then
			if findInList(profile.Inventory, uuid) ~= nil then
				-- Already present in Inventory; drop duplicate reference from Haul cleanly.
			elseif movedCount < availableSlots then
				table.insert(profile.Inventory, uuid)
				movedCount += 1
			else
				table.insert(remainingHaul, uuid)
			end
		end
	end

	profile.Haul = remainingHaul
	syncPlayerAttributesAndSnapshot(player, profile)

	if #remainingHaul > 0 then
		return true, movedCount, "PartialTransferInventoryFull"
	end
	return true, movedCount, nil
end

function InventoryService:GetPityCounter(player: Player, counterKey: string): number
	if type(counterKey) ~= "string" or counterKey == "" then
		return 0
	end
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return 0
	end
	return profile.PityCounters[counterKey] or 0
end

function InventoryService:AdvancePityCounter(
	player: Player,
	counterKey: string,
	threshold: number
): (boolean, number, boolean)
	if type(counterKey) ~= "string" or counterKey == "" then
		return false, 0, false
	end
	if type(threshold) ~= "number" or not isFiniteNumber(threshold) or threshold < 1 then
		return false, 0, false
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, 0, false
	end

	local cleanThreshold = math.max(1, math.floor(threshold))
	local current = profile.PityCounters[counterKey] or 0
	local nextCount = current + 1
	local triggeredGuaranteed = false

	if nextCount >= cleanThreshold then
		profile.PityCounters[counterKey] = 0
		nextCount = 0
		triggeredGuaranteed = true
	else
		profile.PityCounters[counterKey] = nextCount
	end

	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nextCount, triggeredGuaranteed
end

-- Atomic Haul extraction (death / combat-log -> Loot Crate). Pure, synchronous, no yields.
local function drainHaulFromProfile(profile: Profile): { ItemInstance }
	local droppedItems: { ItemInstance } = {}
	if #profile.Haul == 0 then
		return droppedItems
	end

	local remainingHaul: { string } = {}
	for _, uuid in profile.Haul do
		local item = profile.Items[uuid]
		if item ~= nil then
			if item.MissionBound then
				-- MISSION_BOUND items never drop per docs/plan_game.md Section 8.7.
				table.insert(remainingHaul, uuid)
			elseif findInList(profile.Inventory, uuid) ~= nil then
				-- Defensive: never drop something that is also referenced by Inventory.
			else
				table.insert(droppedItems, cloneItemInstance(item))
				profile.Items[uuid] = nil
			end
		end
	end

	profile.Haul = remainingHaul
	return droppedItems
end

function InventoryService:DrainHaulForDrop(player: Player): ({ ItemInstance }, string?)
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return {}, "ProfileNotLoaded"
	end

	local droppedItems = drainHaulFromProfile(profile)
	if #droppedItems > 0 then
		syncPlayerAttributesAndSnapshot(player, profile)
	end
	return droppedItems, nil
end

-- Same atomic drain, but for the combat-log path where DataService has already detached the
-- active profile (OnProfileReleasing) and only the profile data table is available before save.
function InventoryService:DrainHaulForDropFromReleasingProfile(profile: Profile): { ItemInstance }
	if type(profile) ~= "table" or type(profile.Haul) ~= "table" or type(profile.Items) ~= "table" then
		return {}
	end
	return drainHaulFromProfile(profile)
end

-- Read-only cloned view of the current Haul items.
function InventoryService:GetHaulItems(player: Player): { ItemInstance }
	local profile = DataService:GetProfile(player)
	local result: { ItemInstance } = {}
	if profile == nil then
		return result
	end
	for _, uuid in profile.Haul do
		local item = profile.Items[uuid]
		if item ~= nil then
			table.insert(result, cloneItemInstance(item))
		end
	end
	return result
end

-- Death penalty: reduce Integrity of every equipped Rig / installed CT / Shard by a % of MaxIntegrity.
function InventoryService:ApplyEquippedIntegrityLoss(player: Player, lossPct: number): (boolean, number)
	if typeof(lossPct) ~= "number" or not isFiniteNumber(lossPct) or lossPct <= 0 then
		return false, 0
	end
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, 0
	end

	local lossAmount = Config.ItemDefaults.MaxIntegrity * math.clamp(lossPct, 0, 100) / 100
	local touched: { [string]: boolean } = {}
	local affected = 0

	local function degrade(uuid: string?)
		if uuid == nil or touched[uuid] then
			return
		end
		touched[uuid] = true
		local item = profile.Items[uuid]
		if item ~= nil and item.Integrity > 0 then
			item.Integrity = math.max(0, item.Integrity - lossAmount)
			affected += 1
		end
	end

	for _, rigUuid in profile.Loadout.Rig do
		degrade(rigUuid)
	end
	for _, ctUuid in profile.Loadout.CT do
		degrade(ctUuid)
	end
	degrade(profile.Loadout.Shard)

	if affected > 0 then
		applyCharacterShardState(player, profile)
		syncPlayerAttributesAndSnapshot(player, profile)
	end
	return true, affected
end

function InventoryService:RestoreItemIntegrity(player: Player, itemUuid: string): (boolean, string?)
	if not isValidUuidString(itemUuid) then
		return false, "InvalidItemUuid"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	local item = profile.Items[itemUuid]
	if item == nil then
		return false, "ItemNotFound"
	end

	if item.Integrity >= Config.ItemDefaults.MaxIntegrity then
		return false, "ItemAlreadyFullIntegrity"
	end

	item.Integrity = Config.ItemDefaults.MaxIntegrity
	applyCharacterShardState(player, profile)
	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nil
end

function InventoryService:AddCreds(player: Player, amount: number): (boolean, number, string?)
	if typeof(amount) ~= "number" or not isFiniteNumber(amount) then
		return false, 0, "InvalidAmount"
	end

	local wholeAmount = math.floor(amount)
	if wholeAmount <= 0 or wholeAmount ~= amount then
		return false, 0, "AmountMustBePositiveInteger"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, 0, "ProfileNotLoaded"
	end

	local nextBalance = math.min(profile.Creds + wholeAmount, Config.Inventory.MaxCreds)
	profile.Creds = nextBalance

	syncPlayerAttributesAndSnapshot(player, profile)
	return true, profile.Creds, nil
end

function InventoryService:SpendCreds(player: Player, amount: number): (boolean, number, string?)
	if typeof(amount) ~= "number" or not isFiniteNumber(amount) then
		return false, 0, "InvalidAmount"
	end

	local wholeAmount = math.floor(amount)
	if wholeAmount <= 0 or wholeAmount ~= amount then
		return false, 0, "AmountMustBePositiveInteger"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, 0, "ProfileNotLoaded"
	end

	if profile.Creds < wholeAmount then
		return false, profile.Creds, "InsufficientCreds"
	end

	profile.Creds -= wholeAmount
	if profile.Creds < 0 then
		profile.Creds = 0
	end

	syncPlayerAttributesAndSnapshot(player, profile)
	return true, profile.Creds, nil
end

function InventoryService:EquipRig(player: Player, itemUuid: string): (boolean, string?)
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	local ok, reason = equipRigOnProfile(profile, itemUuid)
	if not ok then
		return false, reason
	end

	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nil
end

function InventoryService:UnequipRig(player: Player, slotOrUuid: string): (boolean, string?)
	if typeof(slotOrUuid) ~= "string" or slotOrUuid == "" or string.len(slotOrUuid) > Config.Inventory.MaxUuidLength then
		return false, "InvalidTarget"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	local directSlot = VALID_RIG_SLOTS[slotOrUuid]
	if directSlot ~= nil then
		if profile.Loadout.Rig[directSlot] == nil then
			return false, "SlotAlreadyEmpty"
		end
		profile.Loadout.Rig[directSlot] = nil
		syncPlayerAttributesAndSnapshot(player, profile)
		return true, nil
	end

	local matchedSlot = findEquippedRigSlot(profile.Loadout, slotOrUuid)
	if matchedSlot == nil then
		return false, "RigNotEquipped"
	end

	profile.Loadout.Rig[matchedSlot] = nil
	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nil
end

function InventoryService:EquipShard(player: Player, itemUuid: string): (boolean, string?)
	if not isValidUuidString(itemUuid) then
		return false, "InvalidItemUuid"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	local item = profile.Items[itemUuid]
	if item == nil then
		return false, "ItemNotFound"
	end
	if item.Pillar ~= "Shard" then
		return false, "NotAShard"
	end
	if findInList(profile.Inventory, itemUuid) == nil then
		return false, "ItemNotInInventory"
	end
	if item.Integrity <= 0 then
		return false, "ItemCorrupted"
	end

	local shardDef = ItemFactory:GetShardDefinition(item.Id)
	if shardDef == nil then
		return false, "MissingShardDefinition"
	end

	if profile.Loadout.Shard == itemUuid then
		profile.Loadout.Shard = nil
	else
		profile.Loadout.Shard = itemUuid
	end

	applyCharacterShardState(player, profile)
	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nil
end

function InventoryService:UnequipShard(player: Player): (boolean, string?)
	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	if profile.Loadout.Shard == nil then
		return false, "ShardSlotAlreadyEmpty"
	end

	profile.Loadout.Shard = nil
	applyCharacterShardState(player, profile)
	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nil
end

-- Dedicated CT Install entrypoint reserved exclusively for PodService (Install Pod in Citadel).
-- CTs in Inventory or Haul CANNOT enter Loadout.CT through EquipRig or any non-Pod path.
function InventoryService:InstallCTFromPod(
	player: Player,
	itemUuid: string,
	slotIndex: number,
	podAuth: PodInstallAuth
): (boolean, string?)
	if type(podAuth) ~= "table" or podAuth.VerifiedAtCitadel ~= true or type(podAuth.PodId) ~= "string" or podAuth.PodId == "" then
		return false, "PodVerificationRequired"
	end

	if not isValidUuidString(itemUuid) then
		return false, "InvalidItemUuid"
	end

	if typeof(slotIndex) ~= "number" or not isFiniteNumber(slotIndex) or math.floor(slotIndex) ~= slotIndex then
		return false, "InvalidSlotIndex"
	end
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return false, "SlotOutOfRange"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	local item = profile.Items[itemUuid]
	if item == nil then
		return false, "ItemNotFound"
	end
	if item.Pillar ~= "CT" then
		return false, "NotACT"
	end
	if findInList(profile.Inventory, itemUuid) == nil then
		return false, "CTMustBeInCitadelInventory"
	end
	if item.Integrity <= 0 then
		return false, "CTCorrupted"
	end

	local slotKey = tostring(slotIndex)
	if profile.Loadout.CT[slotKey] ~= nil then
		return false, "SlotOccupied"
	end

	local existingSlotKey = findInstalledCTSlotKey(profile.Loadout, itemUuid)
	if existingSlotKey ~= nil then
		return false, "CTAlreadyInstalled"
	end

	profile.Loadout.CT[slotKey] = itemUuid
	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nil
end

-- Dedicated CT Uninstall entrypoint reserved exclusively for PodService (Install Pod in Citadel).
function InventoryService:UninstallCTFromPod(
	player: Player,
	slotIndex: number,
	podAuth: PodInstallAuth
): (boolean, string?)
	if type(podAuth) ~= "table" or podAuth.VerifiedAtCitadel ~= true or type(podAuth.PodId) ~= "string" or podAuth.PodId == "" then
		return false, "PodVerificationRequired"
	end

	if typeof(slotIndex) ~= "number" or not isFiniteNumber(slotIndex) or math.floor(slotIndex) ~= slotIndex then
		return false, "InvalidSlotIndex"
	end
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return false, "SlotOutOfRange"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	local slotKey = tostring(slotIndex)
	if profile.Loadout.CT[slotKey] == nil then
		return false, "SlotAlreadyEmpty"
	end

	profile.Loadout.CT[slotKey] = nil
	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nil
end

-- Studio-only debug helper to spawn test items or Creds during Fase 1 verification.
function InventoryService:DebugGrantStudioTestKit(
	player: Player,
	putIntoHaul: boolean?,
	bonusCreds: number?
): (boolean, string?)
	if not RunService:IsStudio() then
		return false, "StudioOnly"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotLoaded"
	end

	local sampleIds = {
		"rig_pauldron_cyber_01",
		"ct_flame_01",
	}

	for _, itemId in sampleIds do
		local created = ItemFactory:CreateItem(itemId)
		if created ~= nil then
			if putIntoHaul == true then
				insertItemIntoProfileHaul(profile, created)
			else
				insertItemIntoProfileInventory(profile, created)
			end
		end
	end

	if typeof(bonusCreds) == "number" and isFiniteNumber(bonusCreds) and bonusCreds > 0 then
		profile.Creds = math.min(profile.Creds + math.floor(bonusCreds), Config.Inventory.MaxCreds)
	end

	syncPlayerAttributesAndSnapshot(player, profile)
	return true, nil
end

-- Studio-only debug helper: set Integrity of the installed CT at slotIndex (1..Config.CTSlots) to 0.
function InventoryService:DebugCorruptInstalledCT(player: Player, slotIndex: number): (ItemInstance?, string?)
	if not RunService:IsStudio() then
		return nil, "StudioOnly"
	end

	if typeof(slotIndex) ~= "number" or not isFiniteNumber(slotIndex) or math.floor(slotIndex) ~= slotIndex then
		return nil, "InvalidSlotIndex"
	end
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return nil, "SlotOutOfRange"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return nil, "ProfileNotLoaded"
	end

	local slotKey = tostring(slotIndex)
	local ctUuid = profile.Loadout.CT[slotKey]
	if ctUuid == nil or ctUuid == "" then
		return nil, "SlotEmpty"
	end

	local item = profile.Items[ctUuid]
	if item == nil then
		return nil, "ItemNotFound"
	end

	item.Integrity = 0
	syncPlayerAttributesAndSnapshot(player, profile)
	return cloneItemInstance(item), nil
end

-- Studio-only debug helper: atomically clear all items currently in Haul.
function InventoryService:DebugClearHaul(player: Player): (number, string?)
	if not RunService:IsStudio() then
		return 0, "StudioOnly"
	end

	local profile = DataService:GetProfile(player)
	if profile == nil then
		return 0, "ProfileNotLoaded"
	end

	local clearedCount = #profile.Haul
	if clearedCount == 0 then
		return 0, nil
	end

	for _, uuid in profile.Haul do
		if findInList(profile.Inventory, uuid) == nil then
			profile.Items[uuid] = nil
		end
	end
	profile.Haul = {}

	syncPlayerAttributesAndSnapshot(player, profile)
	return clearedCount, nil
end

local function handleEquipRigRemote(player: Player, rawItemUuid: any, rawTargetSlot: any)
	if not checkRateLimit(player, "EquipRig", Config.RateLimits.EquipRigSeconds) then
		return
	end

	if typeof(rawItemUuid) ~= "string" then
		return
	end

	if string.len(rawItemUuid) > Config.Inventory.MaxUuidLength then
		return
	end

	if rawItemUuid == "" then
		if typeof(rawTargetSlot) == "string" and VALID_RIG_SLOTS[rawTargetSlot] ~= nil then
			InventoryService:UnequipRig(player, rawTargetSlot)
		end
		return
	end

	if rawTargetSlot ~= nil and typeof(rawTargetSlot) ~= "string" then
		return
	end

	InventoryService:EquipRig(player, rawItemUuid)
end

local function handleEquipShardRemote(player: Player, rawItemUuid: any)
	if not checkRateLimit(player, "EquipShard", Config.RateLimits.EquipShardSeconds) then
		return
	end

	if typeof(rawItemUuid) ~= "string" or string.len(rawItemUuid) > Config.Inventory.MaxUuidLength then
		return
	end

	if rawItemUuid == "" then
		InventoryService:UnequipShard(player)
		return
	end

	InventoryService:EquipShard(player, rawItemUuid)
end

local function handleRequestProfileSyncRemote(player: Player)
	if not checkRateLimit(player, "RequestProfileSync", Config.RateLimits.RequestProfileSyncSeconds) then
		return
	end

	InventoryService:SyncProfile(player)
end

function InventoryService:Init(services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	combatServiceRef = services["CombatService"]
	ensureRemotes()
end

function InventoryService:Start()
	if isStarted then
		return
	end
	isStarted = true

	ensureRemotes()

	local equipRemote = equipRigRemote
	if equipRemote ~= nil then
		equipRemote.OnServerEvent:Connect(handleEquipRigRemote)
	end

	local shardRemote = equipShardRemote
	if shardRemote ~= nil then
		shardRemote.OnServerEvent:Connect(handleEquipShardRemote)
	end

	local requestSyncRemote = requestProfileSyncRemote
	if requestSyncRemote ~= nil then
		requestSyncRemote.OnServerEvent:Connect(handleRequestProfileSyncRemote)
	end

	local function bindCharacterShard(player: Player)
		player.CharacterAdded:Connect(function(_character: Model)
			task.defer(function()
				local profile = DataService:GetProfile(player)
				if profile ~= nil then
					applyCharacterShardState(player, profile)
				end
			end)
		end)
	end

	for _, existingPlayer in Players:GetPlayers() do
		bindCharacterShard(existingPlayer)
	end
	Players.PlayerAdded:Connect(bindCharacterShard)

	DataService:OnProfileLoaded(function(player: Player, profile: Profile)
		repairProfileConsistency(profile)
		grantStarterKitIfEligible(player, profile)
		ensureStudioStarterCTLoadout(player, profile)
		applyCharacterShardState(player, profile)
		syncPlayerAttributesAndSnapshot(player, profile)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		rateLimitTracker[player] = nil
		profileRevisions[player] = nil
	end)
end

return InventoryService
