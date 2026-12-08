--!strict
-- Server-authoritative Haul risk service (Phase 4.2):
--   * Death penalties per zone (Integrity loss via InventoryService, Haul drop in Contested Zone).
--   * Atomic Haul -> Loot Crate transfer at the death position (despawn after Config.LootCrate.DespawnSeconds).
--   * Combat-log rule: leaving within Config.CombatLogSeconds after combat in a drop zone drops the Haul.
--     Leaving safely (not in combat) keeps the Haul in the saved profile.
--   * Remote ClaimCrateItem(crateId, itemUuid): distance + rate limit + first-come atomic claim per Uuid.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))
local LootBeaconPrefabBuilder = require(Shared:WaitForChild("Prefabs"):WaitForChild("LootBeaconPrefabBuilder"))

local ServerRoot = script.Parent.Parent
local ProfileStore = require(ServerRoot:WaitForChild("Vendor"):WaitForChild("ProfileStore"))

local CombatService = require(script.Parent:WaitForChild("CombatService"))
local DataService = require(script.Parent:WaitForChild("DataService"))
local InventoryService = require(script.Parent:WaitForChild("InventoryService"))
local ZoneService = require(script.Parent:WaitForChild("ZoneService"))

export type ItemInstance = ItemTypes.ItemInstance
export type Rarity = ItemTypes.Rarity

type CrateRecord = {
	CrateId: string,
	Items: { [string]: ItemInstance },
	Order: { string },
	Position: Vector3,
	Model: Model,
	ContentsFolder: Folder,
	VictimUserId: number,
	ExpiresAt: number,
}

local RARITY_RANK: { [string]: number } = {
	SCRAP = 1,
	PROTO = 2,
	CYBER = 3,
	OVERCLOCK = 4,
	OMEGA = 5,
	MYTHOS = 6,
	ETERNAL = 7,
	ANOMALY = 8,
}

local HaulService = {}

local claimCrateItemRemote: RemoteEvent? = nil
local cratesFolder: Folder? = nil
local crates: { [string]: CrateRecord } = {}
local lastClaimAt: { [Player]: number } = {}
local lastKnownPosition: { [Player]: Vector3 } = {}
local isShuttingDown = false
local isInitialized = false
local isStarted = false

local function isValidIdString(value: any): boolean
	if typeof(value) ~= "string" then
		return false
	end
	local len = string.len(value)
	return len > 0 and len <= Config.Inventory.MaxUuidLength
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
	claimCrateItemRemote = ensureRemoteEvent(folder, "ClaimCrateItem")
end

local function getCratesFolder(): Folder
	local cached = cratesFolder
	if cached ~= nil and cached.Parent == Workspace then
		return cached
	end
	local existing = Workspace:FindFirstChild(Config.LootCrate.FolderName)
	if existing ~= nil and existing:IsA("Folder") then
		cratesFolder = existing
		return existing
	end
	local created = Instance.new("Folder")
	created.Name = Config.LootCrate.FolderName
	created.Parent = Workspace
	cratesFolder = created
	return created
end

local function checkClaimRateLimit(player: Player): boolean
	local now = os.clock()
	local last = lastClaimAt[player]
	if last ~= nil and (now - last) < Config.RateLimits.ClaimCrateItemSeconds then
		return false
	end
	lastClaimAt[player] = now
	return true
end

local function getAliveRoot(player: Player): BasePart?
	local character = player.Character
	if character == nil then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function updateCrateReplicatedState(record: CrateRecord)
	record.Model:SetAttribute("ItemCount", #record.Order)
	local prompt = record.Model:FindFirstChild("ClaimPrompt", true)
	if prompt ~= nil and prompt:IsA("ProximityPrompt") then
		prompt.ObjectText = `Loot Crate ({#record.Order})`
	end
end

local function destroyCrate(crateId: string)
	local record = crates[crateId]
	if record == nil then
		return
	end
	crates[crateId] = nil
	table.clear(record.Items)
	table.clear(record.Order)
	if record.Model.Parent ~= nil then
		record.Model:Destroy()
	end
end

-- Removes one item from a crate synchronously. Returns the item or nil if already claimed.
local function takeItemFromCrate(record: CrateRecord, itemUuid: string): ItemInstance?
	local item = record.Items[itemUuid]
	if item == nil then
		return nil
	end
	record.Items[itemUuid] = nil
	local idx = table.find(record.Order, itemUuid)
	if idx ~= nil then
		table.remove(record.Order, idx)
	end
	local entry = record.ContentsFolder:FindFirstChild(itemUuid)
	if entry ~= nil then
		entry:Destroy()
	end
	return item
end

local function restoreItemToCrate(record: CrateRecord, item: ItemInstance)
	if record.Items[item.Uuid] ~= nil then
		return
	end
	record.Items[item.Uuid] = item
	table.insert(record.Order, item.Uuid)
	local entry = Instance.new("StringValue")
	entry.Name = item.Uuid
	entry.Value = item.Id
	entry:SetAttribute("Rarity", item.Rarity)
	entry:SetAttribute("Pillar", item.Pillar)
	entry.Parent = record.ContentsFolder
end

-- Spawns a Loot Crate holding the given (already drained) items. Synchronous: no yields.
local function spawnLootCrate(items: { ItemInstance }, position: Vector3, victimUserId: number): string?
	if #items == 0 then
		return nil
	end

	local crateId = HttpService:GenerateGUID(false)
	local spawnCFrame = CFrame.new(position.X, position.Y - 1.5 + Config.LootCrate.SpawnHeightOffset, position.Z)

	local model = LootBeaconPrefabBuilder.BuildLootCrate({
		CrateId = crateId,
		CFrame = spawnCFrame,
		ActionText = "Claim Item",
		ObjectText = "Loot Crate",
		MaxActivationDistance = Config.LootCrate.ClaimDistance,
	})
	model:SetAttribute("CrateId", crateId)
	model:SetAttribute("VictimUserId", victimUserId)
	model:SetAttribute("ExpiresAt", Workspace:GetServerTimeNow() + Config.LootCrate.DespawnSeconds)

	-- Replicated read-only manifest (Uuid -> Id + Rarity) so client UI can request a specific Uuid.
	local contents = Instance.new("Folder")
	contents.Name = "Contents"
	contents.Parent = model

	local record: CrateRecord = {
		CrateId = crateId,
		Items = {},
		Order = {},
		Position = spawnCFrame.Position,
		Model = model,
		ContentsFolder = contents,
		VictimUserId = victimUserId,
		ExpiresAt = os.clock() + Config.LootCrate.DespawnSeconds,
	}
	for _, item in items do
		restoreItemToCrate(record, item)
	end

	crates[crateId] = record
	updateCrateReplicatedState(record)
	model.Parent = getCratesFolder()

	-- Convenience path until the crate UI lands: the ProximityPrompt claims the best item through the same validated pipeline.
	local prompt = model:FindFirstChild("ClaimPrompt", true)
	if prompt ~= nil and prompt:IsA("ProximityPrompt") then
		prompt.Triggered:Connect(function(looter: Player)
			local current = crates[crateId]
			if current == nil then
				return
			end
			local bestUuid: string? = nil
			local bestRank = -1
			for _, uuid in current.Order do
				local candidate = current.Items[uuid]
				local rank = if candidate ~= nil then (RARITY_RANK[candidate.Rarity] or 0) else -1
				if rank > bestRank then
					bestRank = rank
					bestUuid = uuid
				end
			end
			if bestUuid ~= nil then
				HaulService:ClaimCrateItem(looter, crateId, bestUuid)
			end
		end)
	end

	task.delay(Config.LootCrate.DespawnSeconds, function()
		if crates[crateId] == record then
			destroyCrate(crateId)
		end
	end)

	return crateId
end

-- Death in a drop zone: drain the Haul and spawn the crate in the same synchronous step.
function HaulService:DropHaulAsCrate(player: Player, position: Vector3): (string?, number)
	local dropped = InventoryService:DrainHaulForDrop(player)
	if #dropped == 0 then
		return nil, 0
	end
	local crateId = spawnLootCrate(dropped, position, player.UserId)
	print(`[HaulService] {player.Name} dropped {#dropped} Haul item(s) into Loot Crate {crateId}.`)
	return crateId, #dropped
end

function HaulService:ClaimCrateItem(player: Player, crateId: string, itemUuid: string): (boolean, string?)
	if not isValidIdString(crateId) or not isValidIdString(itemUuid) then
		return false, "InvalidArguments"
	end
	if not DataService:IsLoaded(player) then
		return false, "ProfileNotLoaded"
	end

	local record = crates[crateId]
	if record == nil or record.Model.Parent == nil then
		return false, "CrateNotFound"
	end
	if record.Items[itemUuid] == nil then
		return false, "ItemAlreadyClaimed"
	end

	local root = getAliveRoot(player)
	if root == nil then
		return false, "LooterNotAlive"
	end
	if (root.Position - record.Position).Magnitude > Config.LootCrate.ClaimDistance then
		return false, "TooFar"
	end

	-- Atomic first-come claim: remove from crate, then insert into looter Haul; roll back on failure. No yields.
	local item = takeItemFromCrate(record, itemUuid)
	if item == nil then
		return false, "ItemAlreadyClaimed"
	end

	local ok, reason = InventoryService:AddToHaul(player, item)
	if not ok then
		restoreItemToCrate(record, item)
		updateCrateReplicatedState(record)
		return false, reason
	end

	if #record.Order == 0 then
		destroyCrate(crateId)
	else
		updateCrateReplicatedState(record)
	end
	return true, nil
end

function HaulService:GetCrateCount(): number
	local count = 0
	for _ in crates do
		count += 1
	end
	return count
end

local function handleClaimCrateItemRemote(player: Player, rawCrateId: any, rawItemUuid: any)
	if not checkClaimRateLimit(player) then
		return
	end
	if not isValidIdString(rawCrateId) or not isValidIdString(rawItemUuid) then
		return
	end
	HaulService:ClaimCrateItem(player, rawCrateId :: string, rawItemUuid :: string)
end

local function handlePlayerDied(player: Player, deathPosition: Vector3, zoneName: string, _killer: Player?)
	if not DataService:IsLoaded(player) then
		return
	end
	local rules = ZoneService:GetDeathRules(zoneName)

	if rules.IntegrityLossPct > 0 then
		InventoryService:ApplyEquippedIntegrityLoss(player, rules.IntegrityLossPct)
	end
	if rules.DropsHaul then
		HaulService:DropHaulAsCrate(player, deathPosition)
	end
end

-- Combat-log rule (plan_game.md Section 8.5). Runs inside DataService OnProfileReleasing, before the session save.
local function handleProfileReleasing(player: Player, profile: ItemTypes.Profile)
	if isShuttingDown or ProfileStore.IsClosing then
		return -- Server shutdown is not a combat-log; keep Haul in the profile.
	end
	if #profile.Haul == 0 then
		return
	end

	local zoneName = ZoneService:GetPlayerZone(player)
	local rules = ZoneService:GetDeathRules(zoneName)
	if not rules.DropsHaul or not CombatService:IsInCombat(player) then
		return -- Safe disconnect: Haul stays saved in the profile.
	end

	local root = getAliveRoot(player)
	local position = if root ~= nil then root.Position else lastKnownPosition[player]
	if position == nil then
		return
	end

	local dropped = InventoryService:DrainHaulForDropFromReleasingProfile(profile)
	if #dropped > 0 then
		local crateId = spawnLootCrate(dropped, position, player.UserId)
		print(`[HaulService] Combat-log: {player.Name} dropped {#dropped} Haul item(s) into Loot Crate {crateId}.`)
	end
end

function HaulService:Init(_services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true
	ensureRemotes()
	getCratesFolder()
end

function HaulService:Start()
	if isStarted then
		return
	end
	isStarted = true
	ensureRemotes()

	local remote = claimCrateItemRemote
	if remote ~= nil then
		remote.OnServerEvent:Connect(handleClaimCrateItemRemote)
	end

	CombatService:OnPlayerDied(handlePlayerDied)
	DataService:OnProfileReleasing(handleProfileReleasing)

	game:BindToClose(function()
		isShuttingDown = true
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		-- Deferred so the combat-log handler can still read the cached position.
		task.defer(function()
			lastClaimAt[player] = nil
			lastKnownPosition[player] = nil
		end)
	end)

	-- Cache last known root positions for the combat-log fallback (character may be gone at release time).
	task.spawn(function()
		while true do
			task.wait(Config.Zones.PollIntervalSeconds)
			for _, player in Players:GetPlayers() do
				local root = getAliveRoot(player)
				if root ~= nil then
					lastKnownPosition[player] = root.Position
				end
			end
		end
	end)
end

return HaulService
