--!strict
-- Server-authoritative Repair & SCRAP Appraisal service (Fase 5/6):
-- Items with Integrity <= 0 are Corrupted (disabled).
-- Provides Citadel NPC Technician Remotes:
--   - RepairItem(itemUuid): spends Creds via InventoryService to restore Integrity to 100%.
--   - SellScrap(itemUuid?): sells a specific SCRAP item (or all eligible SCRAP in Inventory) for Creds.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local InventoryService = require(script.Parent:WaitForChild("InventoryService"))
local ZoneService = require(script.Parent:WaitForChild("ZoneService"))

export type ItemInstance = ItemTypes.ItemInstance

local RepairService = {}

local repairItemRemote: RemoteEvent? = nil
local sellScrapRemote: RemoteEvent? = nil

local rateLimitTracker: { [Player]: { [string]: number } } = {}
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

	repairItemRemote = ensureRemoteEvent(folder, "RepairItem")
	sellScrapRemote = ensureRemoteEvent(folder, "SellScrap")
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

local function findTechnicianNpc(): Model?
	local npcName = Config.Repair.NpcName
	for _, descendant in Workspace:GetDescendants() do
		if descendant:IsA("Model") and descendant.Name == npcName then
			return descendant
		end
	end
	return nil
end

local function getNpcPosition(npcModel: Model): Vector3?
	local hrp = npcModel:FindFirstChild("HumanoidRootPart")
	if hrp ~= nil and hrp:IsA("BasePart") then
		return hrp.Position
	end
	if npcModel.PrimaryPart ~= nil then
		return npcModel.PrimaryPart.Position
	end
	local interact = npcModel:FindFirstChild("InteractPart", true)
	if interact ~= nil and interact:IsA("BasePart") then
		return interact.Position
	end
	return nil
end

local function validatePlayerNearTechnician(player: Player): (boolean, string?)
	if ZoneService:GetPlayerZone(player) ~= "The Citadel" then
		return false, "MustBeInCitadel"
	end

	local character = player.Character
	if character == nil then
		return false, "CharacterNotAlive"
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return false, "CharacterNotAlive"
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return false, "CharacterNotAlive"
	end

	local npcModel = findTechnicianNpc()
	if npcModel == nil then
		return false, "TechnicianNotFound"
	end

	local npcPos = getNpcPosition(npcModel)
	if npcPos == nil then
		return false, "TechnicianMissingAnchor"
	end

	if (root.Position - npcPos).Magnitude > Config.Repair.InteractDistance then
		return false, "TooFarFromTechnician"
	end

	return true, nil
end

function RepairService:IsItemCorrupted(item: ItemInstance): boolean
	return item.Integrity <= 0
end

function RepairService:CalculateRepairCost(item: ItemInstance): number
	local maxIntegrity = Config.ItemDefaults.MaxIntegrity
	local missing = math.clamp(maxIntegrity - item.Integrity, 0, maxIntegrity)
	if missing <= 0 then
		return 0
	end

	local missingRatio = missing / maxIntegrity
	local rarityMult = Config.Repair.RarityCostMultiplier[item.Rarity] or 1.0
	local rawCost = Config.Repair.BaseRepairCost * missingRatio * rarityMult
	return math.max(1, math.ceil(rawCost))
end

function RepairService:RepairItem(player: Player, itemUuid: string): (boolean, number, string?)
	if typeof(itemUuid) ~= "string" or itemUuid == "" or string.len(itemUuid) > Config.Inventory.MaxUuidLength then
		return false, 0, "InvalidItemUuid"
	end

	local nearOk, nearReason = validatePlayerNearTechnician(player)
	if not nearOk then
		return false, 0, nearReason
	end

	local snapshot = InventoryService:GetSnapshot(player)
	if snapshot == nil then
		return false, 0, "ProfileNotLoaded"
	end

	if table.find(snapshot.Inventory, itemUuid) == nil then
		return false, 0, "ItemNotInInventory"
	end

	local item = snapshot.Items[itemUuid]
	if item == nil then
		return false, 0, "ItemNotFound"
	end

	local cost = self:CalculateRepairCost(item)
	if cost <= 0 then
		return false, 0, "ItemAlreadyFullIntegrity"
	end

	local spentOk, _, spendReason = InventoryService:SpendCreds(player, cost)
	if not spentOk then
		return false, 0, spendReason or "InsufficientCreds"
	end

	local restoredOk, restoreReason = InventoryService:RestoreItemIntegrity(player, itemUuid)
	if not restoredOk then
		-- Refund Creds if restore somehow failed
		InventoryService:AddCreds(player, cost)
		return false, 0, restoreReason or "RestoreFailed"
	end

	return true, cost, nil
end

local function isItemEquippedInSnapshot(snapshot: ItemTypes.ProfileSnapshot, uuid: string): boolean
	for _, rigUuid in snapshot.Loadout.Rig do
		if rigUuid == uuid then
			return true
		end
	end
	for _, ctUuid in snapshot.Loadout.CT do
		if ctUuid == uuid then
			return true
		end
	end
	if snapshot.Loadout.Shard == uuid then
		return true
	end
	return false
end

function RepairService:SellScrap(player: Player, itemUuid: string?): (boolean, number, number, string?)
	local nearOk, nearReason = validatePlayerNearTechnician(player)
	if not nearOk then
		return false, 0, 0, nearReason
	end

	local snapshot = InventoryService:GetSnapshot(player)
	if snapshot == nil then
		return false, 0, 0, "ProfileNotLoaded"
	end

	local targetUuids: { string } = {}

	if typeof(itemUuid) == "string" and itemUuid ~= "" then
		if string.len(itemUuid) > Config.Inventory.MaxUuidLength then
			return false, 0, 0, "InvalidItemUuid"
		end
		if table.find(snapshot.Inventory, itemUuid) == nil then
			return false, 0, 0, "ItemNotInInventory"
		end
		local item = snapshot.Items[itemUuid]
		if item == nil then
			return false, 0, 0, "ItemNotFound"
		end
		if item.Rarity ~= "SCRAP" then
			return false, 0, 0, "ItemNotScrap"
		end
		if item.Locked then
			return false, 0, 0, "ItemLocked"
		end
		if item.MissionBound then
			return false, 0, 0, "ItemMissionBound"
		end
		if isItemEquippedInSnapshot(snapshot, itemUuid) then
			return false, 0, 0, "ItemCurrentlyEquipped"
		end
		table.insert(targetUuids, itemUuid)
	else
		for _, invUuid in snapshot.Inventory do
			local item = snapshot.Items[invUuid]
			if
				item ~= nil
				and item.Rarity == "SCRAP"
				and not item.Locked
				and not item.MissionBound
				and not isItemEquippedInSnapshot(snapshot, invUuid)
			then
				table.insert(targetUuids, invUuid)
			end
		end
	end

	if #targetUuids == 0 then
		return false, 0, 0, "NoSellableScrap"
	end

	local soldCount = 0
	for _, uuid in targetUuids do
		local removed = InventoryService:RemoveItemByUuid(player, uuid)
		if removed ~= nil then
			soldCount += 1
		end
	end

	if soldCount == 0 then
		return false, 0, 0, "NoSellableScrap"
	end

	local earnedCreds = soldCount * Config.Repair.ScrapSellValue
	InventoryService:AddCreds(player, earnedCreds)
	return true, soldCount, earnedCreds, nil
end

local function handleRepairItemRemote(player: Player, rawItemUuid: any)
	if not checkRateLimit(player, "RepairItem", Config.RateLimits.RepairItemSeconds) then
		return
	end
	if typeof(rawItemUuid) ~= "string" then
		return
	end
	RepairService:RepairItem(player, rawItemUuid)
end

local function handleSellScrapRemote(player: Player, rawItemUuid: any)
	if not checkRateLimit(player, "SellScrap", Config.RateLimits.SellScrapSeconds) then
		return
	end
	if rawItemUuid ~= nil and typeof(rawItemUuid) ~= "string" then
		return
	end
	RepairService:SellScrap(player, rawItemUuid)
end

function RepairService:Init(_services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	ensureRemotes()
end

function RepairService:Start()
	if isStarted then
		return
	end
	isStarted = true

	ensureRemotes()

	local repairRemote = repairItemRemote
	if repairRemote ~= nil then
		repairRemote.OnServerEvent:Connect(handleRepairItemRemote)
	end

	local sellRemote = sellScrapRemote
	if sellRemote ~= nil then
		sellRemote.OnServerEvent:Connect(handleSellScrapRemote)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		rateLimitTracker[player] = nil
	end)
end

return RepairService
