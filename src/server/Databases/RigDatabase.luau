--!strict
-- MVP Rig definitions following docs/CONTRACTS.md ID format: rig_<slot>_<rarity>_<nn>.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

export type RigDefinition = ItemTypes.RigDefinition

local RigDatabase: { [string]: RigDefinition } = {
	rig_mask_scrap_01 = {
		Id = "rig_mask_scrap_01",
		Pillar = "Rig",
		Name = "Scrap Breather Mask",
		Description = "Makeshift dust-filter respirator pieced together from Frontier wreckage.",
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
	rig_visor_overclock_01 = {
		Id = "rig_visor_overclock_01",
		Pillar = "Rig",
		Name = "Overclock Thermal Visor",
		Description = "High-output combat optic running hot pyro targeting subroutines.",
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
		Name = "Omega Vanguard Mask",
		Description = "Pressurized competitive-grade tactical mask channeling compressed wind currents.",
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
		Name = "Mythos Warden Pauldron",
		Description = "Relic-forged Crater Warden shoulder armor resonating with dense tectonic force.",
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
		Name = "Anomaly Singularity Cuff",
		Description = "Phase-distorted wrist gauntlet flickering between white-noise realities.",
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
