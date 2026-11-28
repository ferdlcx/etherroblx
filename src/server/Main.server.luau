--!strict
-- Bootstrap: loads every ModuleScript in Services, then calls Init and Start.
local servicesFolder = script.Parent:WaitForChild("Services")
local services: { [string]: any } = {}

for _, module in servicesFolder:GetChildren() do
	if module:IsA("ModuleScript") then
		local ok, result = pcall(function()
			return (require :: any)(module)
		end)
		if ok then
			services[module.Name] = result
		else
			warn(`[Main] failed to load {module.Name}: {result}`)
		end
	end
end

for _, service in services do
	if type(service) == "table" and type(service.Init) == "function" then
		service:Init(services)
	end
end
for _, service in services do
	if type(service) == "table" and type(service.Start) == "function" then
		service:Start()
	end
end
