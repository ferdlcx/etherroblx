--!strict
-- Server-authoritative Zone tracking service (Phase 3.2):
-- Detects player zones (The Citadel, Frontier Sector, Contested Zone), enforces Safe Zone / PvP flags,
-- and atomically moves all Haul items into Citadel Inventory upon returning to The Citadel.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))

local DataService = require(script.Parent:WaitForChild("DataService"))
local InventoryService = require(script.Parent:WaitForChild("InventoryService"))
local WorldBuilderService = require(script.Parent:WaitForChild("WorldBuilderService"))

export type ZoneMetadata = {
	Name: string,
	Tier: number,
	IsSafeZone: boolean,
	PvPEnabled: boolean,
	DropMultiplier: number,
	LootDestination: string,
	HexColor: string,
	BannerSubtitle: string,
	HudStatusTag: string,
}

export type ZoneChangedCallback = (player: Player, newZone: string, previousZone: string?) -> ()

-- Death penalty rules per zone (plan_game.md Section 8.1).
export type DeathRules = {
	ZoneName: string,
	IntegrityLossPct: number,
	DropsHaul: boolean,
}

local ZoneService = {}

local playerZones: { [Player]: string } = {}
local zoneChangedCallbacks: { ZoneChangedCallback } = {}
local isInitialized = false
local isStarted = false

local function resolveZoneMetadata(zoneName: string): ZoneMetadata
	local defs = Config.Zones.Definitions :: { [string]: any }
	local cfgEntry = defs[zoneName] or defs[Config.Zones.DefaultZone]
	return {
		Name = if defs[zoneName] ~= nil then zoneName else Config.Zones.DefaultZone,
		Tier = cfgEntry.Tier,
		IsSafeZone = cfgEntry.IsSafeZone == true,
		PvPEnabled = cfgEntry.PvPEnabled == true,
		DropMultiplier = cfgEntry.DropMultiplier,
		LootDestination = cfgEntry.LootDestination,
		HexColor = cfgEntry.HexColor,
		BannerSubtitle = cfgEntry.BannerSubtitle,
		HudStatusTag = cfgEntry.HudStatusTag,
	}
end

local function extractPlayerHaulAtCitadel(player: Player)
	if player.Parent ~= Players then
		return
	end
	if not DataService:IsLoaded(player) then
		return
	end

	local ok, movedCount, reason = InventoryService:MoveHaulToInventory(player)
	if ok and movedCount > 0 then
		player:SetAttribute("LastHaulExtractedCount", movedCount)
		player:SetAttribute("LastHaulExtractedAt", Workspace:GetServerTimeNow())
		print(`[ZoneService] Moved {movedCount} Haul item(s) into {player.Name}'s Citadel Inventory.`)
	elseif not ok and reason ~= nil and reason ~= "ProfileNotLoaded" then
		warn(`[ZoneService] Could not move Haul to Inventory for {player.Name}: {reason}`)
	end
end

local function applyZoneAttributes(player: Player, meta: ZoneMetadata)
	player:SetAttribute("CurrentZone", meta.Name)
	player:SetAttribute("ZoneTier", meta.Tier)
	player:SetAttribute("IsSafeZone", meta.IsSafeZone)
	player:SetAttribute("PvPEnabled", meta.PvPEnabled)
	player:SetAttribute("ZoneDropMultiplier", meta.DropMultiplier)

	local character = player.Character
	if character ~= nil then
		character:SetAttribute("CurrentZone", meta.Name)
		character:SetAttribute("IsSafeZone", meta.IsSafeZone)
		character:SetAttribute("PvPEnabled", meta.PvPEnabled)
	end
end

local function assignPlayerZone(player: Player, detectedZone: string, forceCheckHaul: boolean?)
	local meta = resolveZoneMetadata(detectedZone)
	local previousZone = playerZones[player]
	local changed = previousZone ~= meta.Name

	playerZones[player] = meta.Name
	applyZoneAttributes(player, meta)

	if meta.Name == Enums.Zone.Citadel and (changed or forceCheckHaul == true) then
		extractPlayerHaulAtCitadel(player)
	end

	if changed then
		for _, callback in zoneChangedCallbacks do
			task.spawn(callback, player, meta.Name, previousZone)
		end
	end
end

local function evaluatePlayerPosition(player: Player, forceCheckHaul: boolean?)
	if player.Parent ~= Players then
		return
	end

	local character = player.Character
	local rootPart = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	local currentZone = playerZones[player]

	if rootPart == nil or not rootPart:IsA("BasePart") then
		if currentZone == nil then
			assignPlayerZone(player, Config.Zones.DefaultZone, forceCheckHaul)
		end
		return
	end

	local pos = rootPart.Position

	-- Hysteresis check prevents boundary flicker when standing right on a gate threshold between two adjacent ZoneBounds.
	if currentZone ~= nil and WorldBuilderService.IsPositionInsideZone(pos, currentZone, Config.Zones.BoundaryHysteresisStuds) then
		local exactZone = WorldBuilderService.GetZoneAtPosition(pos)
		if exactZone == nil or exactZone == currentZone then
			if forceCheckHaul == true and currentZone == Enums.Zone.Citadel then
				extractPlayerHaulAtCitadel(player)
			end
			return
		end
		-- Only transition if the player has stepped beyond the hysteresis band of their previous zone.
		if WorldBuilderService.IsPositionInsideZone(pos, currentZone, -Config.Zones.BoundaryHysteresisStuds) then
			return
		end
	end

	local detected = WorldBuilderService.GetZoneAtPosition(pos)
	if detected ~= nil then
		assignPlayerZone(player, detected, forceCheckHaul)
	elseif currentZone == nil then
		assignPlayerZone(player, Config.Zones.DefaultZone, forceCheckHaul)
	end
end

local function bindPlayer(player: Player)
	assignPlayerZone(player, Config.Zones.DefaultZone, true)

	player.CharacterAdded:Connect(function(character: Model)
		local currentMeta = resolveZoneMetadata(playerZones[player] or Config.Zones.DefaultZone)
		character:SetAttribute("CurrentZone", currentMeta.Name)
		character:SetAttribute("IsSafeZone", currentMeta.IsSafeZone)
		character:SetAttribute("PvPEnabled", currentMeta.PvPEnabled)

		local root = character:WaitForChild("HumanoidRootPart", 5)
		if root ~= nil and player.Parent == Players then
			evaluatePlayerPosition(player, true)
		end
	end)

	if player.Character ~= nil then
		task.spawn(evaluatePlayerPosition, player, true)
	end
end

function ZoneService:GetZoneMetadata(zoneName: string): ZoneMetadata
	return resolveZoneMetadata(zoneName)
end

function ZoneService:GetZoneAtPosition(position: Vector3): string
	local detected = WorldBuilderService.GetZoneAtPosition(position)
	if detected ~= nil then
		return resolveZoneMetadata(detected).Name
	end
	return Config.Zones.DefaultZone
end

function ZoneService:GetPlayerZone(player: Player): string
	local tracked = playerZones[player]
	if tracked ~= nil then
		return tracked
	end
	local attr = player:GetAttribute("CurrentZone")
	if type(attr) == "string" and attr ~= "" then
		return resolveZoneMetadata(attr).Name
	end
	return Config.Zones.DefaultZone
end

function ZoneService:IsPlayerInSafeZone(player: Player): boolean
	local zoneName = self:GetPlayerZone(player)
	return resolveZoneMetadata(zoneName).IsSafeZone
end

function ZoneService:IsPvPEnabledForPlayer(player: Player): boolean
	local zoneName = self:GetPlayerZone(player)
	return resolveZoneMetadata(zoneName).PvPEnabled
end

-- The Citadel: no penalty. Frontier Sector: Integrity -2%, 0% drop.
-- Contested Zone (and Deadzone until its extra rules land): Integrity -15%, Haul drops as Loot Crate.
function ZoneService:GetDeathRules(zoneName: string): DeathRules
	local meta = resolveZoneMetadata(zoneName)
	if meta.Name == Enums.Zone.Citadel or meta.IsSafeZone then
		return { ZoneName = meta.Name, IntegrityLossPct = 0, DropsHaul = false }
	elseif meta.Name == Enums.Zone.Frontier then
		return { ZoneName = meta.Name, IntegrityLossPct = Config.IntegrityLoss.Frontier, DropsHaul = false }
	elseif meta.Name == Enums.Zone.Contested or meta.Name == Enums.Zone.Deadzone then
		return { ZoneName = meta.Name, IntegrityLossPct = Config.IntegrityLoss.Contested, DropsHaul = true }
	end
	return {
		ZoneName = meta.Name,
		IntegrityLossPct = if meta.PvPEnabled then Config.IntegrityLoss.Contested else Config.IntegrityLoss.Frontier,
		DropsHaul = meta.LootDestination == "Haul",
	}
end

function ZoneService:OnPlayerZoneChanged(callback: ZoneChangedCallback)
	table.insert(zoneChangedCallbacks, callback)
end

-- Studio-only debug teleport that moves the player's character into a target zone and updates zone state immediately.
function ZoneService:DebugTeleportPlayerToZone(player: Player, targetZoneName: string): (boolean, Vector3?, string?)
	if not RunService:IsStudio() then
		return false, nil, "StudioOnly"
	end

	if player.Parent ~= Players then
		return false, nil, "PlayerNotInGame"
	end

	local defs = Config.Zones.Definitions :: { [string]: any }
	if defs[targetZoneName] == nil then
		return false, nil, "UnknownZone"
	end

	local character = player.Character
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil
	local rootPart = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	if character == nil or humanoid == nil or humanoid.Health <= 0 or rootPart == nil or not rootPart:IsA("BasePart") then
		return false, nil, "CharacterNotAlive"
	end

	local teleportMap = Config.DevTerminal.TeleportPositions :: { [string]: Vector3 }
	local destination = teleportMap[targetZoneName]

	if targetZoneName == Enums.Zone.Citadel then
		local spawnPart = Workspace:FindFirstChild("CitadelSpawnLocation", true)
		if spawnPart ~= nil and spawnPart:IsA("BasePart") then
			destination = spawnPart.Position + Vector3.new(0, 3.5, 0)
		elseif destination == nil then
			destination = Config.Beacon.CitadelFallbackPosition
		end
	end

	if destination == nil then
		return false, nil, "MissingZoneDestination"
	end

	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
	character:PivotTo(CFrame.new(destination))
	assignPlayerZone(player, targetZoneName, true)

	return true, destination, nil
end

function ZoneService:Init(_services: { [string]: any })
	if isInitialized then
		return
	end
	isInitialized = true
end

function ZoneService:Start()
	if isStarted then
		return
	end
	isStarted = true

	Players.PlayerAdded:Connect(bindPlayer)

	Players.PlayerRemoving:Connect(function(player: Player)
		playerZones[player] = nil
	end)

	for _, player in Players:GetPlayers() do
		bindPlayer(player)
	end

	DataService:OnProfileLoaded(function(player: Player)
		evaluatePlayerPosition(player, true)
		if self:GetPlayerZone(player) == Enums.Zone.Citadel then
			extractPlayerHaulAtCitadel(player)
		end
	end)

	task.spawn(function()
		local pollInterval = Config.Zones.PollIntervalSeconds
		while true do
			task.wait(pollInterval)
			for _, player in Players:GetPlayers() do
				evaluatePlayerPosition(player, false)
			end
		end
	end)
end

return ZoneService
