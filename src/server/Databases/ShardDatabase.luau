--!strict
-- MVP Shard definitions following docs/CONTRACTS.md and docs/plan_game.md.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemTypes = require(Shared:WaitForChild("ItemTypes"))

export type ShardDefinition = ItemTypes.ShardDefinition

local ShardDatabase: { [string]: ShardDefinition } = {
	shard_garuda_01 = {
		Id = "shard_garuda_01",
		Pillar = "Shard",
		Name = "Shard of Garuda",
		Description = "Hovering solar-wind relic radiating radiant currents across the wearer's back.",
		Element = "AERO",
		Elements = { "AERO", "LUX" },
		Rarity = "ETERNAL",
		AssetKey = "ShardGaruda",
		Passive = {
			Id = "passive_garuda_tailwind",
			Name = "Solar Tailwind",
			Description = "Grants passive movement speed, slight cooldown reduction, and amplified elemental combo output.",
			MoveSpeedBonus = 2,
			CooldownReduction = 0.08,
			ComboDamageBonus = 0.12,
			AuraRadius = 14,
		},
	},
}

return table.freeze(ShardDatabase)
