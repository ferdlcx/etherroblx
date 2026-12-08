--!strict
-- Player profile persistence service powered by ProfileStore with session locking.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local ServerRoot = script.Parent.Parent
local Vendor = ServerRoot:WaitForChild("Vendor")
local ProfileStore = require(Vendor:WaitForChild("ProfileStore"))

export type ProfileData = ItemTypes.Profile

export type StartSessionParams = {
	Steal: boolean?,
	Cancel: (() -> boolean)?,
}

export type LoadedProfile = {
	Data: ProfileData,
	LastSavedData: ProfileData,
	FirstSessionTime: number,
	SessionLoadCount: number,
	Key: string,
	OnSave: { Connect: (self: any, listener: () -> ()) -> { Disconnect: (self: any) -> () } },
	OnLastSave: {
		Connect: (
			self: any,
			listener: (reason: "Manual" | "External" | "Shutdown") -> ()
		) -> { Disconnect: (self: any) -> () },
	},
	OnSessionEnd: { Connect: (self: any, listener: () -> ()) -> { Disconnect: (self: any) -> () } },
	IsActive: (self: any) -> boolean,
	Reconcile: (self: any) -> (),
	EndSession: (self: any) -> (),
	AddUserId: (self: any, userId: number) -> (),
	Save: (self: any) -> (),
}

type StoreAdapter = {
	Name: string,
	StartSessionAsync: (self: any, profileKey: string, params: StartSessionParams?) -> LoadedProfile?,
}

local STORE_NAME = "AetherCT_PlayerData_v1"
local PROFILE_KEY_PREFIX = "Player_"
local WAIT_TIMEOUT_SECONDS = 15

local PROFILE_TEMPLATE: ProfileData = {
	Inventory = {},
	Items = {},
	Loadout = {
		Rig = {},
		CT = {},
		Shard = nil,
	},
	Haul = {},
	Creds = 0,
	PityCounters = {},
	StarterKitGranted = false,
}

local DataService = {
	ProfileTemplate = PROFILE_TEMPLATE,
}

local playerStore: StoreAdapter? = nil
local activeProfiles: { [Player]: LoadedProfile } = {}
local loadingPlayers: { [Player]: boolean } = {}
local profileLoadedCallbacks: { (player: Player, data: ProfileData) -> () } = {}
local profileReleasingCallbacks: { (player: Player, data: ProfileData) -> () } = {}
local isInitialized = false
local isStarted = false
local isUsingMock = false

local function getProfileKey(userId: number): string
	return `{PROFILE_KEY_PREFIX}{userId}`
end

local function sanitizeProfileData(data: ProfileData)
	if type(data.Inventory) ~= "table" then
		data.Inventory = {}
	end
	if type(data.Items) ~= "table" then
		data.Items = {}
	end
	if type(data.Loadout) ~= "table" then
		data.Loadout = {
			Rig = {},
			CT = {},
			Shard = nil,
		}
	else
		if type(data.Loadout.Rig) ~= "table" then
			data.Loadout.Rig = {}
		end
		if type(data.Loadout.CT) ~= "table" then
			data.Loadout.CT = {}
		else
			-- Normalize legacy numeric slot keys into string slot keys ("1".."N") for ProfileStore sparse-table safety.
			local normalizedCT: { [string]: string } = {}
			for key, value in pairs(data.Loadout.CT :: { [any]: any }) do
				if type(value) == "string" and value ~= "" then
					normalizedCT[tostring(key)] = value
				end
			end
			data.Loadout.CT = normalizedCT
		end
		if data.Loadout.Shard ~= nil and type(data.Loadout.Shard) ~= "string" then
			data.Loadout.Shard = nil
		end
	end
	if type(data.Haul) ~= "table" then
		data.Haul = {}
	end
	if type(data.Creds) ~= "number" or data.Creds ~= data.Creds or math.abs(data.Creds) == math.huge or data.Creds < 0 then
		data.Creds = 0
	else
		data.Creds = math.floor(data.Creds)
	end
	if type(data.PityCounters) ~= "table" then
		data.PityCounters = {}
	end
	if data.StarterKitGranted ~= nil and type(data.StarterKitGranted) ~= "boolean" then
		data.StarterKitGranted = false
	end
end

local function fireProfileLoaded(player: Player, data: ProfileData)
	for _, callback in profileLoadedCallbacks do
		task.spawn(callback, player, data)
	end
end

local function fireProfileReleasing(player: Player, data: ProfileData)
	for _, callback in profileReleasingCallbacks do
		local ok, err = pcall(callback, player, data)
		if not ok then
			warn(`[DataService] OnProfileReleasing callback failed for {player.Name}: {err}`)
		end
	end
end

local function releasePlayerProfile(player: Player)
	local profile = activeProfiles[player]
	if profile == nil then
		return
	end

	activeProfiles[player] = nil
	fireProfileReleasing(player, profile.Data)

	if profile:IsActive() then
		profile:EndSession()
	end
end

local function loadPlayerProfile(player: Player)
	local store = playerStore
	if store == nil then
		warn("[DataService] Store is not initialized before loading player profile.")
		return
	end

	if activeProfiles[player] ~= nil or loadingPlayers[player] == true then
		return
	end

	loadingPlayers[player] = true
	local profileKey = getProfileKey(player.UserId)

	local ok, profileOrErr = pcall(function(): LoadedProfile?
		return store:StartSessionAsync(profileKey, {
			Cancel = function(): boolean
				return player.Parent ~= Players
			end,
		})
	end)

	loadingPlayers[player] = nil

	if not ok then
		warn(`[DataService] StartSessionAsync error for {player.Name} ({profileKey}): {profileOrErr}`)
		if player.Parent == Players and not RunService:IsStudio() then
			player:Kick("Failed to load profile data. Please rejoin.")
		end
		return
	end

	local profile = profileOrErr :: LoadedProfile?
	if profile == nil then
		if player.Parent == Players and not ProfileStore.IsClosing then
			player:Kick("Unable to acquire profile session lock. Please rejoin.")
		end
		return
	end

	profile:AddUserId(player.UserId)
	profile:Reconcile()
	sanitizeProfileData(profile.Data)

	profile.OnSessionEnd:Connect(function()
		local tracked = activeProfiles[player]
		if tracked == profile then
			activeProfiles[player] = nil
			fireProfileReleasing(player, profile.Data)
		end
		player:SetAttribute("ProfileLoaded", false)

		if player.Parent == Players and not ProfileStore.IsClosing then
			player:Kick("Your profile session ended on this server. Please rejoin.")
		end
	end)

	if player.Parent ~= Players then
		profile:EndSession()
		return
	end

	activeProfiles[player] = profile
	player:SetAttribute("ProfileLoaded", true)

	local modeLabel = if isUsingMock or ProfileStore.DataStoreState ~= "Access" then "Mock/Studio" else "Live"
	print(`[DataService] Loaded profile for {player.Name} ({profileKey}) [{modeLabel}]`)

	fireProfileLoaded(player, profile.Data)
end

function DataService:Init(_services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true

	ProfileStore.OnError:Connect(function(message: string, storeName: string, profileKey: string)
		warn(`[DataService] ProfileStore error [{storeName}/{profileKey}]: {message}`)
	end)

	ProfileStore.OnOverwrite:Connect(function(storeName: string, profileKey: string)
		warn(`[DataService] ProfileStore overwrite warning [{storeName}/{profileKey}]`)
	end)

	local rawStore = (ProfileStore :: any).New(STORE_NAME, PROFILE_TEMPLATE)

	-- Unsaved local place files in Studio have PlaceId == 0; use Mock store cleanly while keeping full session semantics.
	-- If PlaceId > 0 in Studio without API Services enabled, ProfileStore automatically falls back to its internal mock store.
	if RunService:IsStudio() and game.PlaceId == 0 then
		isUsingMock = true
		playerStore = (rawStore.Mock :: any) :: StoreAdapter
		warn("[DataService] Studio unpublished place (PlaceId == 0): using ProfileStore.Mock in-memory store.")
	else
		isUsingMock = false
		playerStore = (rawStore :: any) :: StoreAdapter
	end
end

function DataService:Start()
	if isStarted then
		return
	end
	isStarted = true

	task.spawn(function()
		while ProfileStore.DataStoreState == "NotReady" do
			task.wait()
		end
		if RunService:IsStudio() and ProfileStore.DataStoreState ~= "Access" and not isUsingMock then
			warn(
				`[DataService] Studio DataStoreState is "{ProfileStore.DataStoreState}" (API Services disabled or offline). Running safely in ProfileStore mock fallback.`
			)
		end
	end)

	Players.PlayerAdded:Connect(function(player: Player)
		loadPlayerProfile(player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		releasePlayerProfile(player)
	end)

	for _, player in Players:GetPlayers() do
		task.spawn(loadPlayerProfile, player)
	end

	game:BindToClose(function()
		-- Trigger release callbacks and end active sessions cleanly on server shutdown.
		local playersToRelease: { Player } = {}
		for player in activeProfiles do
			table.insert(playersToRelease, player)
		end
		for _, player in playersToRelease do
			releasePlayerProfile(player)
		end
	end)
end

function DataService:IsLoaded(player: Player): boolean
	local profile = activeProfiles[player]
	return profile ~= nil and profile:IsActive()
end

function DataService:GetProfile(player: Player): ProfileData?
	local profile = activeProfiles[player]
	if profile ~= nil and profile:IsActive() then
		return profile.Data
	end
	return nil
end

function DataService:WaitForProfile(player: Player, timeoutSeconds: number?): ProfileData?
	local maxWait = if type(timeoutSeconds) == "number" and timeoutSeconds > 0
		then timeoutSeconds
		else WAIT_TIMEOUT_SECONDS
	local deadline = os.clock() + maxWait

	while player.Parent == Players and os.clock() < deadline do
		local data = self:GetProfile(player)
		if data ~= nil then
			return data
		end
		task.wait()
	end

	return self:GetProfile(player)
end

function DataService:SaveProfile(player: Player)
	local profile = activeProfiles[player]
	if profile ~= nil and profile:IsActive() then
		profile:Save()
	end
end

function DataService:OnProfileLoaded(callback: (player: Player, data: ProfileData) -> ())
	table.insert(profileLoadedCallbacks, callback)
	for player, profile in activeProfiles do
		if profile:IsActive() then
			task.spawn(callback, player, profile.Data)
		end
	end
end

function DataService:OnProfileReleasing(callback: (player: Player, data: ProfileData) -> ())
	table.insert(profileReleasingCallbacks, callback)
end

return DataService
