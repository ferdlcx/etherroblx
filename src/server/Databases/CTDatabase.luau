--!strict
-- MVP CT (Data-Cartridge) definitions following docs/CONTRACTS.md and docs/plan_game.md.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

export type CTDefinition = ItemTypes.CTDefinition

local CTDatabase: { [string]: CTDefinition } = {
	ct_flame_01 = {
		Id = "ct_flame_01",
		Pillar = "CT",
		Name = "Flame",
		Description = "Launches a concentrated pyro bolt that ignites targets over time.",
		Element = "PYRO",
		Rarity = "PROTO",
		Delivery = "PROJ",
		CombatTags = { "PROJ", "DEBUFF" },
		Cooldown = 4,
		BaseDamage = 18,
		Range = 75,
		Radius = 3,
		ProjectileSpeed = 95,
		Effects = {
			{
				Type = "Burn",
				Duration = 3,
				Dps = 4,
			},
		},
	},
	ct_stone_wall_01 = {
		Id = "ct_stone_wall_01",
		Pillar = "CT",
		Name = "Stone Wall",
		Description = "Raises a dense earthen barrier that blocks movement, slows nearby foes, and primes Duststorm.",
		Element = "TERRA",
		Rarity = "PROTO",
		Delivery = "AOE",
		CombatTags = { "AOE", "Slow" },
		Cooldown = 8,
		BaseDamage = 12,
		Range = 45,
		Radius = 12,
		Effects = {
			{
				Type = "Wall",
				Duration = 5,
				Radius = 12,
			},
			{
				Type = "Slow",
				Duration = 2.5,
				SlowRatio = 0.35,
			},
		},
	},
	ct_gale_dash_01 = {
		Id = "ct_gale_dash_01",
		Pillar = "CT",
		Name = "Gale Dash",
		Description = "Propels forward on compressed wind, knocking enemies back and triggering Duststorm on TERRA.",
		Element = "AERO",
		Rarity = "PROTO",
		Delivery = "AOE",
		CombatTags = { "AOE", "Knockback" },
		Cooldown = 6,
		BaseDamage = 14,
		Range = 30,
		Radius = 10,
		Effects = {
			{
				Type = "Dash",
				Distance = 30,
			},
			{
				Type = "Knockback",
				Force = 20,
				Radius = 10,
			},
		},
	},
}

return table.freeze(CTDatabase)
