--!strict
-- Server bootstrap: prepares Remotes, loads Services in deterministic order (DataService first), then runs Init and Start.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

export type ServiceLifecycle = {
	Init: ((self: any, services: { [string]: any }) -> ())?,
	Start: ((self: any) -> ())?,
	[string]: any,
}

local function ensureRemotesFolder(): Folder
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	if existing ~= nil and existing:IsA("Folder") then
		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = "Remotes"
	folder.Parent = ReplicatedStorage
	return folder
end

ensureRemotesFolder()

local servicesFolder = script.Parent:WaitForChild("Services")
local services: { [string]: ServiceLifecycle } = {}
local orderedNames: { string } = {}

local PRIORITY_ORDER: { [string]: number } = {
	WorldBuilderService = 0,
	DataService = 1,
	ItemFactory = 2,
	InventoryService = 3,
	ZoneService = 4,
	CombatService = 5,
	DropService = 6,
	MobService = 7,
	SkillRunner = 8,
	HaulService = 9,
	BeaconService = 10,
	PodService = 11,
	RepairService = 12,
	DevCommandService = 13,
}

for _, module in servicesFolder:GetChildren() do
	if module:IsA("ModuleScript") then
		local ok, result = pcall(function()
			return (require :: any)(module)
		end)
		if ok and type(result) == "table" then
			services[module.Name] = result :: ServiceLifecycle
			table.insert(orderedNames, module.Name)
		else
			warn(`[Main] Failed to load service {module.Name}: {result}`)
		end
	end
end

table.sort(orderedNames, function(a: string, b: string): boolean
	local priorityA = PRIORITY_ORDER[a] or 100
	local priorityB = PRIORITY_ORDER[b] or 100
	if priorityA ~= priorityB then
		return priorityA < priorityB
	end
	return a < b
end)

for _, name in orderedNames do
	local service = services[name]
	if service ~= nil and type(service.Init) == "function" then
		local ok, err = pcall(function()
			(service.Init :: any)(service, services)
		end)
		if not ok then
			warn(`[Main] Failed to Init {name}: {err}`)
		end
	end
end

for _, name in orderedNames do
	local service = services[name]
	if service ~= nil and type(service.Start) == "function" then
		local ok, err = pcall(function()
			(service.Start :: any)(service)
		end)
		if not ok then
			warn(`[Main] Failed to Start {name}: {err}`)
		end
	end
end

print(`[Main] Server bootstrap completed ({#orderedNames} service(s) started).`)
