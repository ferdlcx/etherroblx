--!strict
-- Server-authoritative Install Pod service (Fase 5):
-- Handles InstallCT(podId, itemUuid, slotIndex) & UninstallCT(podId, slotIndex),
-- validates Citadel zone, proximity to InstallPod, 1 player per pedestal, UUID ownership & Integrity > 0,
-- broadcasts PodState(podId, state), and commits Loadout.CT mutations strictly via InventoryService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local InventoryService = require(script.Parent:WaitForChild("InventoryService"))
local ZoneService = require(script.Parent:WaitForChild("ZoneService"))

export type PodStateName = "Idle" | "Installing" | "Installed" | "Uninstalling" | "Uninstalled"

local PodService = {}

local installCTRemote: RemoteEvent? = nil
local uninstallCTRemote: RemoteEvent? = nil
local podStateRemote: RemoteEvent? = nil

local occupiedPods: { [string]: Player } = {}
local playerActivePod: { [Player]: string } = {}
local rateLimitTracker: { [Player]: { [string]: number } } = {}
local isInitialized = false
local isStarted = false

local function isFiniteNumber(value: number): boolean
	return value == value and math.abs(value) < math.huge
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

	installCTRemote = ensureRemoteEvent(folder, "InstallCT")
	uninstallCTRemote = ensureRemoteEvent(folder, "UninstallCT")
	podStateRemote = ensureRemoteEvent(folder, "PodState")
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

local function broadcastPodState(podId: string, state: PodStateName)
	local remote = podStateRemote
	if remote ~= nil then
		remote:FireAllClients(podId, state)
	end
end

local function findInstallPodModel(podId: string): Model?
	if type(podId) ~= "string" or podId == "" then
		return nil
	end

	local podsFolder = Workspace:FindFirstChild(Config.Install.FolderName, true)
	if podsFolder ~= nil then
		for _, child in podsFolder:GetChildren() do
			if child:IsA("Model") and child:GetAttribute("PodId") == podId then
				return child
			end
		end
	end

	for _, descendant in Workspace:GetDescendants() do
		if descendant:IsA("Model") and descendant.Name == "InstallPod" and descendant:GetAttribute("PodId") == podId then
			return descendant
		end
	end

	return nil
end

local function getPodReferencePosition(podModel: Model): Vector3?
	local standPoint = podModel:FindFirstChild("StandPoint", true)
	if standPoint ~= nil and standPoint:IsA("BasePart") then
		return standPoint.Position
	end

	local interactPart = podModel:FindFirstChild("InteractPart", true)
	if interactPart ~= nil and interactPart:IsA("BasePart") then
		return interactPart.Position
	end

	if podModel.PrimaryPart ~= nil then
		return podModel.PrimaryPart.Position
	end

	return nil
end

local function getAlivePlayerRoot(player: Player): BasePart?
	local character = player.Character
	if character == nil then
		return nil
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return nil
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		return root
	end

	return nil
end

local function validatePlayerNearPod(player: Player, podId: string): (boolean, string?)
	if ZoneService:GetPlayerZone(player) ~= "The Citadel" then
		return false, "MustBeInCitadel"
	end

	local root = getAlivePlayerRoot(player)
	if root == nil then
		return false, "CharacterNotAlive"
	end

	local podModel = findInstallPodModel(podId)
	if podModel == nil then
		return false, "PodNotFound"
	end

	local podPos = getPodReferencePosition(podModel)
	if podPos == nil then
		return false, "PodMissingAnchor"
	end

	if (root.Position - podPos).Magnitude > Config.Install.InteractDistance then
		return false, "TooFarFromPod"
	end

	return true, nil
end

local function releasePod(player: Player, podId: string)
	if occupiedPods[podId] == player then
		occupiedPods[podId] = nil
	end
	if playerActivePod[player] == podId then
		playerActivePod[player] = nil
	end
end

function PodService:GetPodOccupant(podId: string): Player?
	return occupiedPods[podId]
end

function PodService:IsPlayerInPod(player: Player): boolean
	return playerActivePod[player] ~= nil
end

function PodService:InstallCT(player: Player, podId: string, itemUuid: string, slotIndex: number): (boolean, string?)
	if typeof(podId) ~= "string" or podId == "" or string.len(podId) > 64 then
		return false, "InvalidPodId"
	end
	if typeof(itemUuid) ~= "string" or itemUuid == "" or string.len(itemUuid) > Config.Inventory.MaxUuidLength then
		return false, "InvalidItemUuid"
	end
	if typeof(slotIndex) ~= "number" or not isFiniteNumber(slotIndex) or math.floor(slotIndex) ~= slotIndex then
		return false, "InvalidSlotIndex"
	end
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return false, "SlotOutOfRange"
	end

	-- 1 player per pedestal & 1 active pod per player
	if occupiedPods[podId] ~= nil then
		return false, "PodOccupied"
	end
	if playerActivePod[player] ~= nil then
		return false, "PlayerAlreadyInPod"
	end

	local nearOk, nearReason = validatePlayerNearPod(player, podId)
	if not nearOk then
		return false, nearReason
	end

	-- Pre-validate ownership, pillar, Citadel Inventory membership, Integrity > 0, and slot availability
	local snapshot = InventoryService:GetSnapshot(player)
	if snapshot == nil then
		return false, "ProfileNotLoaded"
	end

	local item = snapshot.Items[itemUuid]
	if item == nil then
		return false, "ItemNotFound"
	end
	if item.Pillar ~= "CT" then
		return false, "NotACT"
	end
	if table.find(snapshot.Inventory, itemUuid) == nil then
		return false, "CTMustBeInCitadelInventory"
	end
	if item.Integrity <= 0 then
		return false, "CTCorrupted"
	end

	local slotKey = tostring(slotIndex)
	if snapshot.Loadout.CT[slotKey] ~= nil then
		return false, "SlotOccupied"
	end
	for _, installedUuid in snapshot.Loadout.CT do
		if installedUuid == itemUuid then
			return false, "CTAlreadyInstalled"
		end
	end

	-- Reserve pedestal and run timed Install sequence
	occupiedPods[podId] = player
	playerActivePod[player] = podId
	broadcastPodState(podId, "Installing")

	local duration = math.clamp(Config.Install.InstallDurationSeconds, Config.Install.MinSeconds, Config.Install.MaxSeconds)

	task.spawn(function()
		local elapsed = 0
		local step = 0.25
		while elapsed < duration do
			task.wait(math.min(step, duration - elapsed))
			elapsed += step

			if player.Parent ~= Players or occupiedPods[podId] ~= player then
				releasePod(player, podId)
				broadcastPodState(podId, "Idle")
				return
			end

			local stillNear = validatePlayerNearPod(player, podId)
			if not stillNear then
				releasePod(player, podId)
				broadcastPodState(podId, "Idle")
				return
			end
		end

		local ok = InventoryService:InstallCTFromPod(player, itemUuid, slotIndex, {
			PodId = podId,
			VerifiedAtCitadel = true,
		})

		if ok then
			broadcastPodState(podId, "Installed")
			task.delay(0.6, function()
				if occupiedPods[podId] == player then
					releasePod(player, podId)
					broadcastPodState(podId, "Idle")
				end
			end)
		else
			releasePod(player, podId)
			broadcastPodState(podId, "Idle")
		end
	end)

	return true, nil
end

function PodService:UninstallCT(player: Player, podId: string, slotIndex: number): (boolean, string?)
	if typeof(podId) ~= "string" or podId == "" or string.len(podId) > 64 then
		return false, "InvalidPodId"
	end
	if typeof(slotIndex) ~= "number" or not isFiniteNumber(slotIndex) or math.floor(slotIndex) ~= slotIndex then
		return false, "InvalidSlotIndex"
	end
	if slotIndex < 1 or slotIndex > Config.CTSlots then
		return false, "SlotOutOfRange"
	end

	if occupiedPods[podId] ~= nil then
		return false, "PodOccupied"
	end
	if playerActivePod[player] ~= nil then
		return false, "PlayerAlreadyInPod"
	end

	local nearOk, nearReason = validatePlayerNearPod(player, podId)
	if not nearOk then
		return false, nearReason
	end

	local snapshot = InventoryService:GetSnapshot(player)
	if snapshot == nil then
		return false, "ProfileNotLoaded"
	end

	local slotKey = tostring(slotIndex)
	if snapshot.Loadout.CT[slotKey] == nil then
		return false, "SlotAlreadyEmpty"
	end

	occupiedPods[podId] = player
	playerActivePod[player] = podId
	broadcastPodState(podId, "Uninstalling")

	local duration = math.max(0.5, Config.Install.UninstallDurationSeconds)

	task.spawn(function()
		local elapsed = 0
		local step = 0.25
		while elapsed < duration do
			task.wait(math.min(step, duration - elapsed))
			elapsed += step

			if player.Parent ~= Players or occupiedPods[podId] ~= player then
				releasePod(player, podId)
				broadcastPodState(podId, "Idle")
				return
			end

			local stillNear = validatePlayerNearPod(player, podId)
			if not stillNear then
				releasePod(player, podId)
				broadcastPodState(podId, "Idle")
				return
			end
		end

		local ok = InventoryService:UninstallCTFromPod(player, slotIndex, {
			PodId = podId,
			VerifiedAtCitadel = true,
		})

		if ok then
			broadcastPodState(podId, "Uninstalled")
			task.delay(0.5, function()
				if occupiedPods[podId] == player then
					releasePod(player, podId)
					broadcastPodState(podId, "Idle")
				end
			end)
		else
			releasePod(player, podId)
			broadcastPodState(podId, "Idle")
		end
	end)

	return true, nil
end

local function handleInstallCTRemote(player: Player, rawPodId: any, rawItemUuid: any, rawSlotIndex: any)
	if not checkRateLimit(player, "InstallCT", Config.RateLimits.InstallCTSeconds) then
		return
	end
	if typeof(rawPodId) ~= "string" or typeof(rawItemUuid) ~= "string" or typeof(rawSlotIndex) ~= "number" then
		return
	end
	PodService:InstallCT(player, rawPodId, rawItemUuid, rawSlotIndex)
end

local function handleUninstallCTRemote(player: Player, rawPodId: any, rawSlotIndex: any)
	if not checkRateLimit(player, "UninstallCT", Config.RateLimits.UninstallCTSeconds) then
		return
	end
	if typeof(rawPodId) ~= "string" or typeof(rawSlotIndex) ~= "number" then
		return
	end
	PodService:UninstallCT(player, rawPodId, rawSlotIndex)
end

function PodService:Init(_services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	ensureRemotes()
end

function PodService:Start()
	if isStarted then
		return
	end
	isStarted = true

	ensureRemotes()

	local installRemote = installCTRemote
	if installRemote ~= nil then
		installRemote.OnServerEvent:Connect(handleInstallCTRemote)
	end

	local uninstallRemote = uninstallCTRemote
	if uninstallRemote ~= nil then
		uninstallRemote.OnServerEvent:Connect(handleUninstallCTRemote)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		rateLimitTracker[player] = nil
		local activePodId = playerActivePod[player]
		if activePodId ~= nil then
			releasePod(player, activePodId)
			broadcastPodState(activePodId, "Idle")
		end
	end)
end

return PodService
