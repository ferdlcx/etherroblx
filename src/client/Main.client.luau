--!strict
-- Bootstrap: loads every ModuleScript in Controllers, then calls Init and Start.
local controllersFolder = script.Parent:WaitForChild("Controllers")
local controllers: { [string]: any } = {}

for _, module in controllersFolder:GetChildren() do
	if module:IsA("ModuleScript") then
		local ok, result = pcall(function()
			return (require :: any)(module)
		end)
		if ok then
			controllers[module.Name] = result
		else
			warn(`[Client] failed to load {module.Name}: {result}`)
		end
	end
end

for _, c in controllers do
	if type(c) == "table" and type(c.Init) == "function" then
		c:Init(controllers)
	end
end
for _, c in controllers do
	if type(c) == "table" and type(c.Start) == "function" then
		c:Start()
	end
end
