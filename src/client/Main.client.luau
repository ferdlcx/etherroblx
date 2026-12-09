--!strict
-- Client bootstrap: loads every ModuleScript in Controllers in deterministic order, then calls Init and Start.

local controllersFolder = script.Parent:WaitForChild("Controllers")
local controllers: { [string]: any } = {}
local orderedNames: { string } = {}

local PRIORITY_ORDER: { [string]: number } = {
	ProfileController = 1,
	InventoryUIController = 2,
	InputController = 3,
	SkillHUDController = 4,
	CombatVFXController = 5,
	ZoneDropUIController = 6,
	BeaconUIController = 7,
	BeaconVFXController = 8,
	LootCrateUIController = 9,
	PodUIController = 10,
	PodVFXController = 11,
	CraftsmanUIController = 12,
	ShardAnimController = 13,
	DevTerminalController = 14,
}

for _, module in controllersFolder:GetChildren() do
	if module:IsA("ModuleScript") then
		local ok, result = pcall(function()
			return (require :: any)(module)
		end)
		if ok and type(result) == "table" then
			controllers[module.Name] = result
			table.insert(orderedNames, module.Name)
		else
			warn(`[Client] Failed to load {module.Name}: {result}`)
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
	local c = controllers[name]
	if type(c) == "table" and type(c.Init) == "function" then
		c:Init(controllers)
	end
end

for _, name in orderedNames do
	local c = controllers[name]
	if type(c) == "table" and type(c.Start) == "function" then
		c:Start()
	end
end
