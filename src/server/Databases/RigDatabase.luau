--!strict
-- MVP Hunter Rig (adventure gear) definitions following docs/CONTRACTS.md ID format: rig_<slot>_<rarity>_<nn>.
-- Internal contract IDs & slot keys remain locked while display names reflect Natural Adventure World (HxH) gear.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

export type RigDefinition = ItemTypes.RigDefinition

local RigDatabase: { [string]: RigDefinition } = {
	rig_mask_scrap_01 = {
		Id = "rig_mask_scrap_01",
		Pillar = "Rig",
		Name = "Nomad Dust Scarf",
		Description = "Simple woven linen trail scarf worn by rookie travelers across the Frontier meadows.",
		Slot = "Mask",
		Element = "TERRA",
		Rarity = "SCRAP",
		BaseStats = {
			MaxHealth = 6,
			Defense = 2,
		},
	},
	rig_visor_proto_01 = {
		Id = "rig_visor_proto_01",
		Pillar = "Rig",
		Name = "Hunter Badge",
		Description = "Standard guild-issued Hunter license badge imbued with warm ember resolve.",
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
		Name = "Hunter Jacket",
		Description = "Reinforced wind-runner field jacket tailored for seasoned Hunters entering canyon territory.",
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
		Name = "Leather Gloves",
		Description = "Sturdy stitched beast-hide gloves built for scaling rocky cliffs and handling Skill Cards.",
		Slot = "Cuff",
		Element = "TERRA",
		Rarity = "PROTO",
		BaseStats = {
			MaxHealth = 10,
			Defense = 6,
			Power = 4,
		},
	},
	rig_visor_overclock_01 = {
		Id = "rig_visor_overclock_01",
		Pillar = "Rig",
		Name = "Tracker Boots",
		Description = "Swift brass-buckled expedition boots favored by veteran trackers chasing canyon bounties.",
		Slot = "Visor",
		Element = "PYRO",
		Rarity = "OVERCLOCK",
		BaseStats = {
			MaxHealth = 45,
			Defense = 12,
			Power = 11,
			CooldownReduction = 0.06,
		},
	},
	rig_mask_omega_01 = {
		Id = "rig_mask_omega_01",
		Pillar = "Rig",
		Name = "Gale Ranger Cloak",
		Description = "Masterwork hooded ranger cloak woven with wind-blessed fibers for agile footwork.",
		Slot = "Mask",
		Element = "AERO",
		Rarity = "OMEGA",
		BaseStats = {
			MaxHealth = 65,
			Defense = 18,
			Power = 15,
			MoveSpeed = 2.0,
			CooldownReduction = 0.08,
		},
	},
	rig_pauldron_mythos_01 = {
		Id = "rig_pauldron_mythos_01",
		Pillar = "Rig",
		Name = "Ruin Guardian Mantle",
		Description = "Ancient stone-crested shoulder mantle carved from the armor of a fallen Ruin Guardian.",
		Slot = "Pauldron",
		Element = "TERRA",
		Rarity = "MYTHOS",
		BaseStats = {
			MaxHealth = 95,
			Defense = 26,
			Power = 20,
			CooldownReduction = 0.1,
		},
	},
	rig_cuff_anomaly_01 = {
		Id = "rig_cuff_anomaly_01",
		Pillar = "Rig",
		Name = "Black-Star Bracers",
		Description = "Mysterious monochrome Hunter bracers radiating an unwritten, otherworldly aura.",
		Slot = "Cuff",
		Element = "PYRO",
		Rarity = "ANOMALY",
		BaseStats = {
			MaxHealth = 130,
			Defense = 34,
			Power = 28,
			MoveSpeed = 2.5,
			CooldownReduction = 0.14,
		},
	},
}

return table.freeze(RigDatabase)
