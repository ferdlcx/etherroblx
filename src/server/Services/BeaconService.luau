--!strict
-- Server-authoritative Extract Beacon (Phase 4.2):
--   * Remote ActivateBeacon(): outside The Citadel, not in combat, Creds >= Config.Beacon.CredsCost (spent via InventoryService).
--   * Channel time 5-15s scaled by the highest Haul rarity; the server owns the timer.
--   * Broadcasts BeaconState(playerId, state, secondsLeft) to all clients ("Channeling" | "Cancelled" | "Completed").
--   * Taking damage or dying while channeling cancels the Beacon (Creds are not refunded).
--   * Completion: move the whole Haul into Inventory, then teleport to The Citadel.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local LootBeaconPrefabBuilder = require(Shared:WaitForChild("Prefabs"):WaitForChild("LootBeaconPrefabBuilder"))

local CombatService = require(script.Parent:WaitForChild("CombatService"))
local DataService = require(script.Parent:WaitForChild("DataService"))
local InventoryService = require(script.Parent:WaitForChild("InventoryService"))
local ZoneService = require(script.Parent:WaitForChild("ZoneService"))

export type BeaconStateName = "Channeling" | "Cancelled" | "Completed"

type ChannelSession = {
	Token: number,
	Humanoid: Humanoid,
	StartedAt: number,
	Duration: number,
	LastHealth: number,
	LastBroadcastSeconds: number,
	Effects: { Instance },
	Connections: { RBXScriptConnection },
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
local MAX_RARITY_RANK = 8

local BeaconService = {}

local activateBeaconRemote: RemoteEvent? = nil
local beaconStateRemote: RemoteEvent? = nil
local sessions: { [Player]: ChannelSession } = {}
local lastActivateAt: { [Player]: number } = {}
local tokenCounter = 0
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
	activateBeaconRemote = ensureRemoteEvent(folder, "ActivateBeacon")
	beaconStateRemote = ensureRemoteEvent(folder, "BeaconState")
end

local function broadcastState(player: Player, state: BeaconStateName, secondsLeft: number)
	player:SetAttribute("BeaconState", state)
	local remote = beaconStateRemote
	if remote ~= nil then
		-- Strict docs/CONTRACTS.md signature: BeaconState(playerId, state, secondsLeft)
		remote:FireAllClients(player.UserId, state, math.max(0, secondsLeft))
	end
end

-- 5s (empty Haul / SCRAP) up to 15s (ANOMALY), linear over rarity rank.
local function computeChannelSeconds(player: Player): number
	local highest = 0
	for _, item in InventoryService:GetHaulItems(player) do
		local rank = RARITY_RANK[item.Rarity] or 0
		if rank > highest then
			highest = rank
		end
	end
	local minS = Config.Beacon.MinChannel
	local maxS = Config.Beacon.MaxChannel
	if highest <= 1 then
		return minS
	end
	local t = (highest - 1) / (MAX_RARITY_RANK - 1)
	return math.clamp(minS + (maxS - minS) * t, minS, maxS)
end

local function spawnBeaconEffects(position: Vector3, userId: number): { Instance }
	local groundPos = position - Vector3.new(0, 2.8, 0)
	local folder = CombatService:GetEffectsFolder()
	local pillar = LootBeaconPrefabBuilder.BuildBeaconPillar(groundPos, Config.Beacon.PillarHeight, nil)
	local ring = LootBeaconPrefabBuilder.BuildBeaconRing(groundPos, Config.Beacon.EffectRadius)
	pillar:SetAttribute("BeaconOwnerUserId", userId)
	ring:SetAttribute("BeaconOwnerUserId", userId)
	pillar.Parent = folder
	ring.Parent = folder
	return { pillar, ring }
end

local function getCitadelArrivalCFrame(): CFrame
	local spawnPart = Workspace:FindFirstChild("CitadelSpawnLocation", true)
	if spawnPart ~= nil and spawnPart:IsA("BasePart") then
		return spawnPart.CFrame + Vector3.new(0, 3.5, 0)
	end
	return CFrame.new(Config.Beacon.CitadelFallbackPosition)
end

local function endSession(player: Player, session: ChannelSession)
	if sessions[player] == session then
		sessions[player] = nil
	end
	session.Token = -1
	for _, conn in session.Connections do
		conn:Disconnect()
	end
	for _, effect in session.Effects do
		if effect.Parent ~= nil then
			effect:Destroy()
		end
	end
	table.clear(session.Connections)
	table.clear(session.Effects)
end

function BeaconService:IsChanneling(player: Player): boolean
	return sessions[player] ~= nil
end

function BeaconService:CancelBeacon(player: Player, _reason: string?)
	local session = sessions[player]
	if session == nil then
		return
	end
	endSession(player, session)
	if player.Parent == Players then
		broadcastState(player, "Cancelled", 0)
	end
end

local function completeBeacon(player: Player, session: ChannelSession)
	endSession(player, session)

	-- Move Haul into Inventory first (atomic), then move the character to The Citadel.
	local ok, moved, reason = InventoryService:MoveHaulToInventory(player)
	if not ok then
		warn(`[BeaconService] Haul could not be moved to Inventory for {player.Name}: {reason}`)
	elseif reason ~= nil then
		warn(`[BeaconService] Partial Haul transfer for {player.Name} ({moved} moved): {reason}`)
	end

	local character = player.Character
	if character ~= nil and character.Parent ~= nil then
		character:PivotTo(getCitadelArrivalCFrame())
	end

	broadcastState(player, "Completed", 0)
end

function BeaconService:TryActivate(player: Player): (boolean, string?)
	if sessions[player] ~= nil then
		return false, "AlreadyChanneling"
	end
	if not DataService:IsLoaded(player) then
		return false, "ProfileNotLoaded"
	end

	local character = player.Character
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return false, "NotAlive"
	end

	local zoneName = ZoneService:GetPlayerZone(player)
	if zoneName == Enums.Zone.Citadel or ZoneService:IsPlayerInSafeZone(player) then
		return false, "AlreadyInCitadel"
	end
	if Config.Beacon.BlockWhileInCombat and CombatService:IsInCombat(player) then
		return false, "InCombat"
	end

	local cost = Config.Beacon.CredsCost
	if InventoryService:GetCreds(player) < cost then
		return false, "InsufficientCreds"
	end
	local spent, _, spendReason = InventoryService:SpendCreds(player, cost)
	if not spent then
		return false, spendReason or "SpendFailed"
	end

	tokenCounter += 1
	local duration = computeChannelSeconds(player)
	local session: ChannelSession = {
		Token = tokenCounter,
		Humanoid = humanoid,
		StartedAt = os.clock(),
		Duration = duration,
		LastHealth = humanoid.Health,
		LastBroadcastSeconds = math.ceil(duration),
		Effects = spawnBeaconEffects(root.Position, player.UserId),
		Connections = {},
	}
	sessions[player] = session

	-- Interrupt rule: any damage (or death) while channeling cancels; Creds are already spent.
	table.insert(
		session.Connections,
		humanoid.HealthChanged:Connect(function(newHealth: number)
			if sessions[player] ~= session then
				return
			end
			if newHealth <= 0 then
				BeaconService:CancelBeacon(player, "Died")
			elseif Config.Beacon.CancelOnDamage and newHealth < session.LastHealth then
				BeaconService:CancelBeacon(player, "Damaged")
			else
				session.LastHealth = newHealth
			end
		end)
	)
	table.insert(
		session.Connections,
		humanoid.Died:Connect(function()
			BeaconService:CancelBeacon(player, "Died")
		end)
	)

	broadcastState(player, "Channeling", session.LastBroadcastSeconds)

	local token = session.Token
	task.spawn(function()
		while sessions[player] == session and session.Token == token do
			task.wait(Config.Beacon.TickSeconds)
			if sessions[player] ~= session or session.Token ~= token then
				return
			end
			if player.Parent ~= Players or humanoid.Parent == nil or humanoid.Health <= 0 then
				BeaconService:CancelBeacon(player, "Invalid")
				return
			end

			local remaining = session.Duration - (os.clock() - session.StartedAt)
			if remaining <= 0 then
				completeBeacon(player, session)
				return
			end

			local wholeSeconds = math.ceil(remaining)
			if wholeSeconds ~= session.LastBroadcastSeconds then
				session.LastBroadcastSeconds = wholeSeconds
				broadcastState(player, "Channeling", wholeSeconds)
			end
		end
	end)

	return true, nil
end

local function handleActivateBeaconRemote(player: Player)
	local now = os.clock()
	local last = lastActivateAt[player]
	if last ~= nil and (now - last) < Config.RateLimits.ActivateBeaconSeconds then
		return
	end
	lastActivateAt[player] = now

	local ok, reason = BeaconService:TryActivate(player)
	if ok then
		player:SetAttribute("BeaconLastError", nil)
	elseif reason ~= nil then
		player:SetAttribute("BeaconLastError", reason)
		player:SetAttribute("BeaconLastErrorAt", Workspace:GetServerTimeNow())
	end
end

function BeaconService:Init(_services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true
	ensureRemotes()
end

function BeaconService:Start()
	if isStarted then
		return
	end
	isStarted = true
	ensureRemotes()

	local remote = activateBeaconRemote
	if remote ~= nil then
		remote.OnServerEvent:Connect(handleActivateBeaconRemote)
	end

	CombatService:OnPlayerDied(function(player: Player)
		BeaconService:CancelBeacon(player, "Died")
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		local session = sessions[player]
		if session ~= nil then
			endSession(player, session)
		end
		lastActivateAt[player] = nil
	end)
end

return BeaconService
