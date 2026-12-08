--!strict
-- MVP Rig definitions following docs/CONTRACTS.md ID format: rig_<slot>_<rarity>_<nn>.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

export type RigDefinition = ItemTypes.RigDefinition

local RigDatabase: { [string]: RigDefinition } = {
	rig_visor_proto_01 = {
		Id = "rig_visor_proto_01",
		Pillar = "Rig",
		Name = "Proto Thermal Visor",
		Description = "Standard Frontier visor calibrated for thermal targeting and baseline survival.",
		Slot = "Visor",
		Element = "PYRO",
		Rarity = "PROTO",
		BaseStats = {
			MaxHealth = 15,
			Defense = 4,
			Power = 5,
		},
	},
	rig_pauldron_cyber_01 = {
		Id = "rig_pauldron_cyber_01",
		Pillar = "Rig",
		Name = "Cyber Kinetic Pauldron",
		Description = "Reinforced Contested-grade shoulder rig with aero-stabilized plating.",
		Slot = "Pauldron",
		Element = "AERO",
		Rarity = "CYBER",
		BaseStats = {
			MaxHealth = 35,
			Defense = 10,
			MoveSpeed = 1.5,
			CooldownReduction = 0.05,
		},
	},
	rig_cuff_proto_01 = {
		Id = "rig_cuff_proto_01",
		Pillar = "Rig",
		Name = "Proto Conduit Cuff",
		Description = "Compact wrist conduit that stabilizes terrestrial shockwaves.",
		Slot = "Cuff",
		Element = "TERRA",
		Rarity = "PROTO",
		BaseStats = {
			MaxHealth = 10,
			Defense = 6,
			Power = 4,
		},
	},
}

return table.freeze(RigDatabase)
