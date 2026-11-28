--!strict
-- TODO Phase 0: integrate ProfileStore (verify latest docs first).
local DataService = {}

DataService.ProfileTemplate = {
	Inventory = {},
	Loadout = { Rig = {}, CT = {} }, -- Shard assigned later
	Haul = {},
	Creds = 0,
	PityCounters = {},
}

function DataService:Init(services: { [string]: any }) end
function DataService:Start() end

return DataService
