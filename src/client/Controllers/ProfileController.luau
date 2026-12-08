--!strict
-- Headless client replica store for the local player's authoritative ProfileSnapshot (no UI rendering in this module).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

export type ItemInstance = ItemTypes.ItemInstance
export type RigSlot = ItemTypes.RigSlot
export type ProfileSnapshot = ItemTypes.ProfileSnapshot

local ProfileController = {}

local latestSnapshot: ProfileSnapshot? = nil
local listeners: { (snapshot: ProfileSnapshot) -> () } = {}

local remotesFolder: Folder? = nil
local profileSyncRemote: RemoteEvent? = nil
local requestProfileSyncRemote: RemoteEvent? = nil
local equipRigRemote: RemoteEvent? = nil
local isStarted = false

local function cloneSnapshot(snapshot: ProfileSnapshot): ProfileSnapshot
	local itemsCopy: { [string]: ItemInstance } = {}
	for uuid, item in snapshot.Items do
		itemsCopy[uuid] = {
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

	return {
		Inventory = table.clone(snapshot.Inventory),
		Items = itemsCopy,
		Loadout = {
			Rig = table.clone(snapshot.Loadout.Rig),
			CT = table.clone(snapshot.Loadout.CT),
			Shard = snapshot.Loadout.Shard,
		},
		Haul = table.clone(snapshot.Haul),
		Creds = snapshot.Creds,
		PityCounters = if type(snapshot.PityCounters) == "table" then table.clone(snapshot.PityCounters) else nil,
		Revision = snapshot.Revision,
		ServerTime = snapshot.ServerTime,
	}
end

local function handleIncomingSnapshot(rawSnapshot: any)
	if type(rawSnapshot) ~= "table" then
		return
	end
	if type(rawSnapshot.Revision) ~= "number" or type(rawSnapshot.Creds) ~= "number" then
		return
	end
	if
		type(rawSnapshot.Inventory) ~= "table"
		or type(rawSnapshot.Items) ~= "table"
		or type(rawSnapshot.Loadout) ~= "table"
		or type(rawSnapshot.Haul) ~= "table"
	then
		return
	end

	if latestSnapshot ~= nil and rawSnapshot.Revision < latestSnapshot.Revision then
		return
	end

	local typedSnapshot = rawSnapshot :: ProfileSnapshot
	latestSnapshot = cloneSnapshot(typedSnapshot)

	for _, listener in listeners do
		task.spawn(listener, cloneSnapshot(typedSnapshot))
	end
end

function ProfileController:Init(_controllers: { [string]: any })
	local folder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	remotesFolder = folder
	profileSyncRemote = folder:WaitForChild("ProfileSync") :: RemoteEvent
	requestProfileSyncRemote = folder:WaitForChild("RequestProfileSync") :: RemoteEvent
	equipRigRemote = folder:WaitForChild("EquipRig") :: RemoteEvent
end

function ProfileController:Start()
	if isStarted then
		return
	end
	isStarted = true

	local syncRemote = profileSyncRemote
	if syncRemote ~= nil then
		syncRemote.OnClientEvent:Connect(handleIncomingSnapshot)
	end

	-- Request initial snapshot in case the server loaded the profile before client scripts finished connecting.
	local requestRemote = requestProfileSyncRemote
	if requestRemote ~= nil then
		requestRemote:FireServer()
	end
end

function ProfileController:GetSnapshot(): ProfileSnapshot?
	if latestSnapshot == nil then
		return nil
	end
	return cloneSnapshot(latestSnapshot)
end

function ProfileController:GetCreds(): number
	if latestSnapshot == nil then
		return 0
	end
	return latestSnapshot.Creds
end

function ProfileController:GetItem(itemUuid: string): ItemInstance?
	if latestSnapshot == nil then
		return nil
	end
	local item = latestSnapshot.Items[itemUuid]
	if item == nil then
		return nil
	end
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

function ProfileController:OnProfileUpdated(listener: (snapshot: ProfileSnapshot) -> ()): () -> ()
	table.insert(listeners, listener)
	if latestSnapshot ~= nil then
		task.spawn(listener, cloneSnapshot(latestSnapshot))
	end

	return function()
		local index = table.find(listeners, listener)
		if index ~= nil then
			table.remove(listeners, index)
		end
	end
end

function ProfileController:RequestEquipRig(itemUuid: string)
	if typeof(itemUuid) ~= "string" or itemUuid == "" or string.len(itemUuid) > Config.Inventory.MaxUuidLength then
		return
	end
	local remote = equipRigRemote
	if remote ~= nil then
		remote:FireServer(itemUuid)
	end
end

function ProfileController:RequestUnequipRigSlot(slotName: RigSlot)
	local remote = equipRigRemote
	if remote ~= nil then
		remote:FireServer("", slotName)
	end
end

return ProfileController
