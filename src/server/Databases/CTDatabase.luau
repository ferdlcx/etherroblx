--!strict
return {
	ct_flame_01 = {
		Name = "Flame", Element = "PYRO", Delivery = "PROJ", Rarity = "PROTO",
		Cooldown = 4, Damage = 18,
		Effects = { { Type = "Burn", Duration = 3, Dps = 4 } },
	},
	ct_stone_wall_01 = {
		Name = "Stone Wall", Element = "TERRA", Delivery = "AOE", Rarity = "PROTO",
		Cooldown = 8,
		Effects = { { Type = "Wall", Duration = 5 } },
	},
	ct_gale_dash_01 = {
		Name = "Gale Dash", Element = "AERO", Delivery = "AOE", Rarity = "PROTO",
		Cooldown = 6,
		Effects = { { Type = "Dash", Distance = 30 }, { Type = "Knockback", Force = 20 } },
	},
}
