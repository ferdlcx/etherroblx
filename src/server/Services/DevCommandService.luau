--!strict
-- Studio-only Dev Terminal command processor: parses debug commands and routes all mutations exclusively through official authoritative Services.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local DevCommandService = {}

-- Absolute security guard: completely disabled outside Roblox Studio (no Remote created, no handlers bound).
if not RunService:IsStudio() then
	function DevCommandService:Init(_services: { [string]: any }) end
	function DevCommandService:Start() end
	return DevCommandService
end

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enums = require(Shared:WaitForChild("Enums"))
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

local CombatService = require(script.Parent:WaitForChild("CombatService"))
local InventoryService = require(script.Parent:WaitForChild("InventoryService"))
local ItemFactory = require(script.Parent:WaitForChild("ItemFactory"))
local MobService = require(script.Parent:WaitForChild("MobService"))
local ZoneService = require(script.Parent:WaitForChild("ZoneService"))

type Rarity = ItemTypes.Rarity

local VALID_RARITIES: { [string]: Rarity } = {
	SCRAP = "SCRAP",
	PROTO = "PROTO",
	CYBER = "CYBER",
	OVERCLOCK = "OVERCLOCK",
	OMEGA = "OMEGA",
	MYTHOS = "MYTHOS",
	ETERNAL = "ETERNAL",
	ANOMALY = "ANOMALY",
}

local ZONE_ALIASES: { [string]: string } = {
	citadel = Enums.Zone.Citadel,
	thecitadel = Enums.Zone.Citadel,
	town = Enums.Zone.Citadel,
	frontier = Enums.Zone.Frontier,
	frontiersector = Enums.Zone.Frontier,
	contested = Enums.Zone.Contested,
	contestedzone = Enums.Zone.Contested,
}

local devCommandRemote: RemoteFunction? = nil
local rateLimitByPlayer: { [Player]: number } = {}
local isInitialized = false
local isStarted = false

local function isFiniteNumber(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function trimString(text: string): string
	local trimmed = string.gsub(text, "^%s*(.-)%s*$", "%1")
	return trimmed
end

local function splitTokens(line: string): { string }
	local tokens: { string } = {}
	for token in string.gmatch(line, "%S+") do
		table.insert(tokens, token)
	end
	return tokens
end

local function ensureStudioDevRemote(): RemoteFunction?
	if not RunService:IsStudio() then
		return nil
	end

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

	local existing = folder:FindFirstChild("DevCommand")
	if existing ~= nil then
		if existing:IsA("RemoteFunction") then
			return existing
		end
		existing:Destroy()
	end

	local remote = Instance.new("RemoteFunction")
	remote.Name = "DevCommand"
	remote.Parent = folder
	return remote
end

local function checkRateLimit(player: Player): boolean
	local now = os.clock()
	local last = rateLimitByPlayer[player]
	if last ~= nil and (now - last) < Config.RateLimits.DevCommandSeconds then
		return false
	end
	rateLimitByPlayer[player] = now
	return true
end

local function listAllKnownItemIds(): string
	local defs = ItemFactory:GetAllDefinitions()
	local ids: { string } = {}
	for itemId in defs do
		table.insert(ids, itemId)
	end
	table.sort(ids)
	return table.concat(ids, ", ")
end

local function buildHelpText(): string
	local lines = {
		"=== AETHER-CT STUDIO DEV TERMINAL ===",
		"• help — List all debug commands",
		"• give <itemId> [rarity] [haul|inv] — Spawn item via ItemFactory & InventoryService",
		"    Ex: give ct_flame_01 OMEGA haul | give rig_pauldron_cyber_01 | give shard_garuda_01 inv",
		"• creds <amount> — Add or subtract Creds (e.g. creds 1000, creds -250)",
		"• tp <citadel|frontier|contested> — Teleport character to target zone",
		"• spawnmob <type> — Spawn mob in front (beast/DroneStalker, bandit/SentinelBrute, boss/ContestedMiniBoss)",
		"• heal — Restore full HP & clear active CC / Burn / Slow",
		`• corrupt <slotIndex> — Set installed CT Integrity in slot 1..{Config.CTSlots} to 0`,
		"• clearhaul — Empty all items currently in Haul",
		`Known IDs: {listAllKnownItemIds()}`,
	}
	return table.concat(lines, "\n")
end

local function handleGiveCommand(player: Player, args: { string }): (boolean, string)
	local inputItemId = args[1]
	if inputItemId == nil or inputItemId == "" then
		return false, "[ERR] Usage: give <itemId> [rarity] [haul|inv] (e.g. give ct_flame_01 OMEGA haul)"
	end

	local normalizedItemId = string.lower(inputItemId)
	local definition = ItemFactory:GetDefinition(normalizedItemId) or ItemFactory:GetDefinition(inputItemId)
	if definition == nil then
		return false, `[ERR] Unknown itemId "{inputItemId}". Valid IDs: {listAllKnownItemIds()}`
	end

	local rarityOverride: Rarity? = nil
	local destination = "inv"

	local arg2 = args[2]
	local arg3 = args[3]

	if arg2 ~= nil then
		local lowerArg2 = string.lower(arg2)
		if lowerArg2 == "haul" or lowerArg2 == "inv" or lowerArg2 == "inventory" then
			if arg3 ~= nil then
				return false, "[ERR] Usage: give <itemId> [rarity] [haul|inv] (rarity comes before haul|inv)"
			end
			destination = if lowerArg2 == "haul" then "haul" else "inv"
		else
			local upperRarity = string.upper(arg2)
			local matchedRarity = VALID_RARITIES[upperRarity]
			if matchedRarity == nil then
				return false,
					`[ERR] Unknown rarity "{arg2}". Valid: SCRAP, PROTO, CYBER, OVERCLOCK, OMEGA, MYTHOS, ETERNAL, ANOMALY`
			end
			rarityOverride = matchedRarity

			if arg3 ~= nil then
				local lowerArg3 = string.lower(arg3)
				if lowerArg3 == "haul" then
					destination = "haul"
				elseif lowerArg3 == "inv" or lowerArg3 == "inventory" then
					destination = "inv"
				else
					return false, `[ERR] Invalid destination "{arg3}". Use "haul" or "inv".`
				end
			end
		end
	end

	local created = ItemFactory:CreateItem(definition.Id, {
		Rarity = rarityOverride,
	})
	if created == nil then
		return false, `[ERR] ItemFactory failed to create "{definition.Id}".`
	end

	local ok: boolean
	local reason: string?
	local destLabel: string
	if destination == "haul" then
		ok, reason = InventoryService:AddToHaul(player, created)
		destLabel = "Haul"
	else
		ok, reason = InventoryService:AddToInventory(player, created)
		destLabel = "Inventory"
	end

	if not ok then
		return false, `[ERR] Could not add {definition.Id} to {destLabel}: {tostring(reason)}`
	end

	local shortUuid = string.sub(created.Uuid, 1, 8)
	return true, `[OK] Gave {definition.Name} ({created.Id}) [{created.Rarity}] -> {destLabel} (#{shortUuid})`
end

local function handleCredsCommand(player: Player, args: { string }): (boolean, string)
	local inputAmount = args[1]
	local parsed = if inputAmount ~= nil then tonumber(inputAmount) else nil
	if parsed == nil or not isFiniteNumber(parsed) then
		return false, "[ERR] Usage: creds <amount> (e.g. creds 1000 or creds -250)"
	end

	local wholeAmount = if parsed >= 0 then math.floor(parsed) else math.ceil(parsed)
	if wholeAmount == 0 then
		local balance = InventoryService:GetCreds(player)
		return true, `[OK] Creds unchanged (Balance: {balance})`
	end

	if wholeAmount > 0 then
		local ok, newBalance, reason = InventoryService:AddCreds(player, wholeAmount)
		if not ok then
			return false, `[ERR] AddCreds failed: {tostring(reason)}`
		end
		return true, `[OK] Creds +{wholeAmount} -> Balance: {newBalance}`
	else
		local currentBalance = InventoryService:GetCreds(player)
		if currentBalance <= 0 then
			return true, "[OK] Creds already 0"
		end

		local spendAmount = math.min(currentBalance, math.abs(wholeAmount))
		local ok, newBalance, reason = InventoryService:SpendCreds(player, spendAmount)
		if not ok then
			return false, `[ERR] SpendCreds failed: {tostring(reason)}`
		end
		return true, `[OK] Creds -{spendAmount} -> Balance: {newBalance}`
	end
end

local function handleTeleportCommand(player: Player, args: { string }): (boolean, string)
	local inputZone = args[1]
	if inputZone == nil or inputZone == "" then
		return false, "[ERR] Usage: tp <citadel|frontier|contested>"
	end

	local key = string.lower(string.gsub(inputZone, "[%s_%-]+", ""))
	local targetZone = ZONE_ALIASES[key]
	if targetZone == nil then
		return false, `[ERR] Unknown zone "{inputZone}". Use: citadel, frontier, or contested.`
	end

	local ok, pos, reason = ZoneService:DebugTeleportPlayerToZone(player, targetZone)
	if not ok or pos == nil then
		return false, `[ERR] Teleport failed: {tostring(reason)}`
	end

	return true,
		string.format("[OK] Teleported to %s (%.1f, %.1f, %.1f)", targetZone, pos.X, pos.Y, pos.Z)
end

local function handleSpawnMobCommand(player: Player, args: { string }): (boolean, string)
	local inputType = args[1]
	if inputType == nil or inputType == "" then
		return false,
			"[ERR] Usage: spawnmob <type> (beast / DroneStalker, bandit / SentinelBrute, boss / ContestedMiniBoss)"
	end

	local character = player.Character
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil
	local rootPart = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	if character == nil or humanoid == nil or humanoid.Health <= 0 or rootPart == nil or not rootPart:IsA("BasePart") then
		return false, "[ERR] Character must be alive to spawn a mob in front."
	end

	local forwardOffset = rootPart.CFrame.LookVector * Config.DevTerminal.SpawnMobForwardDistance
	local spawnPos = rootPart.Position + Vector3.new(forwardOffset.X, 0, forwardOffset.Z)

	local model, displayName, reason = MobService:DebugSpawnMob(inputType, spawnPos)
	if model == nil then
		if reason == "UnknownMobType" then
			return false,
				`[ERR] Unknown mob type "{inputType}". Valid: beast (DroneStalker), bandit (SentinelBrute), boss (ContestedMiniBoss)`
		end
		return false, `[ERR] Failed to spawn mob: {tostring(reason)}`
	end

	local mobZone = tostring(model:GetAttribute("ZoneName") or ZoneService:GetPlayerZone(player))
	local safeNote = if mobZone == Enums.Zone.Citadel
		then " (Note: The Citadel is a Safe Zone — tp frontier/contested for live combat)"
		else ""
	return true, `[OK] Spawned {displayName or inputType} in {mobZone}{safeNote}`
end

local function handleHealCommand(player: Player): (boolean, string)
	local ok, maxHp, reason = CombatService:DebugHealAndClearStatus(player)
	if not ok then
		return false, `[ERR] Heal failed: {tostring(reason)}`
	end
	return true, `[OK] Restored full HP ({math.round(maxHp)}/{math.round(maxHp)}) & cleared active CC / Burn / Slow.`
end

local function handleCorruptCommand(player: Player, args: { string }): (boolean, string)
	local inputSlot = args[1]
	local parsedSlot = if inputSlot ~= nil then tonumber(inputSlot) else nil
	if
		parsedSlot == nil
		or not isFiniteNumber(parsedSlot)
		or math.floor(parsedSlot) ~= parsedSlot
		or parsedSlot < 1
		or parsedSlot > Config.CTSlots
	then
		return false, `[ERR] Usage: corrupt <slotIndex> (valid slot: 1..{Config.CTSlots})`
	end

	local corruptedItem, reason = InventoryService:DebugCorruptInstalledCT(player, parsedSlot)
	if corruptedItem == nil then
		return false, `[ERR] Could not corrupt CT slot {parsedSlot}: {tostring(reason)}`
	end

	return true, `[OK] CT slot {parsedSlot} ({corruptedItem.Id}) Integrity set to 0 (Corrupted).`
end

local function handleClearHaulCommand(player: Player): (boolean, string)
	local clearedCount, reason = InventoryService:DebugClearHaul(player)
	if reason ~= nil then
		return false, `[ERR] Could not clear Haul: {reason}`
	end
	return true, `[OK] Cleared {clearedCount} item(s) from Haul.`
end

local function executeCommandLine(player: Player, commandLineInput: any): (boolean, string)
	if not RunService:IsStudio() then
		return false, "[ERR] StudioOnly"
	end

	if player.Parent ~= Players then
		return false, "[ERR] PlayerNotInGame"
	end

	if not checkRateLimit(player) then
		return false, "[ERR] Rate limited — wait a moment before sending another command."
	end

	if typeof(commandLineInput) ~= "string" then
		return false, "[ERR] Command must be a string."
	end

	local cleaned = trimString(commandLineInput)
	if cleaned == "" then
		return false, "[ERR] Empty command. Type 'help' to list all commands."
	end
	if string.len(cleaned) > Config.DevTerminal.MaxCommandLength then
		return false, `[ERR] Command exceeds max length ({Config.DevTerminal.MaxCommandLength}).`
	end

	local tokens = splitTokens(cleaned)
	if #tokens == 0 then
		return false, "[ERR] Empty command. Type 'help' to list all commands."
	end

	local cmd = string.lower(tokens[1])
	-- Strip optional leading slash so both "help" and "/help" work naturally.
	if string.sub(cmd, 1, 1) == "/" then
		cmd = string.sub(cmd, 2)
	end

	local args: { string } = {}
	for index = 2, #tokens do
		table.insert(args, tokens[index])
	end

	if cmd == "help" or cmd == "?" then
		return true, buildHelpText()
	elseif cmd == "give" then
		return handleGiveCommand(player, args)
	elseif cmd == "creds" then
		return handleCredsCommand(player, args)
	elseif cmd == "tp" or cmd == "teleport" then
		return handleTeleportCommand(player, args)
	elseif cmd == "spawnmob" then
		return handleSpawnMobCommand(player, args)
	elseif cmd == "heal" then
		return handleHealCommand(player)
	elseif cmd == "corrupt" then
		return handleCorruptCommand(player, args)
	elseif cmd == "clearhaul" then
		return handleClearHaulCommand(player)
	end

	return false, `[ERR] Unknown command "{cmd}". Type 'help' to see available commands.`
end

function DevCommandService:Init(_services: { [string]: any })
	if not RunService:IsStudio() or isInitialized then
		return
	end
	isInitialized = true

	devCommandRemote = ensureStudioDevRemote()
end

function DevCommandService:Start()
	if not RunService:IsStudio() or isStarted then
		return
	end
	isStarted = true

	local remote = devCommandRemote or ensureStudioDevRemote()
	devCommandRemote = remote
	if remote ~= nil then
		remote.OnServerInvoke = executeCommandLine
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		rateLimitByPlayer[player] = nil
	end)

	print("[DevCommandService] Studio-only DevCommand terminal active.")
end

return DevCommandService
