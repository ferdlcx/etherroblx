--!strict
-- Tuning values. Change here, never hardcode elsewhere.
return {
	CTSlots = 3, -- OPEN decision: 3 or 4
	Beacon = {
		MinChannel = 5,
		MaxChannel = 15,
		CredsCost = 50, -- TODO tuning
		CancelOnDamage = true, -- OPEN decision
	},
	Install = { MinSeconds = 3, MaxSeconds = 5 },
	LootCrate = { DespawnSeconds = 60 },
	CombatLogSeconds = 15,
	IntegrityLoss = { Frontier = 2, Contested = 15 },
	ItemDefaults = {
		InitialIntegrity = 100,
		MaxIntegrity = 100,
		InitialLevel = 0,
		MaxLevel = 10,
	},
	MovementAirborneLimit = 3,
	ComboWindow = 3,
}
