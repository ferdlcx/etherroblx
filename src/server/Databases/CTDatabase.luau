--!strict
-- MVP CT (Greed Island-style Skill Card) definitions following docs/CONTRACTS.md and docs/plan_game.md.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

export type CTDefinition = ItemTypes.CTDefinition

local CTDatabase: { [string]: CTDefinition } = {
	ct_flame_01 = {
		Id = "ct_flame_01",
		Pillar = "CT",
		Name = "Skill Card: Flame",
		Description = "Greed Island-style Skill Card [PYRO] — Releases a focused fire bolt from the card seal that ignites targets over time.",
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
		Name = "Skill Card: Stone Wall",
		Description = "Greed Island-style Skill Card [TERRA] — Conjures a solid earthen ridge that blocks paths, slows nearby foes, and primes Duststorm.",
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
		Name = "Skill Card: Gale Dash",
		Description = "Greed Island-style Skill Card [AERO] — Unleashes a swift wind-step burst forward, knocking enemies back and triggering Duststorm on TERRA.",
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
