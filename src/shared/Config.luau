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
	Inventory = {
		MaxInventoryItems = 120,
		MaxHaulItems = 30,
		MaxUuidLength = 64,
		MaxCreds = 999999999,
	},
	StarterKit = {
		Enabled = true,
		InitialCreds = 150,
		InventoryItems = {
			"rig_visor_proto_01",
			"rig_cuff_proto_01",
			"ct_flame_01",
			"ct_stone_wall_01",
			"ct_gale_dash_01",
		},
		AutoEquipRigIds = {
			"rig_visor_proto_01",
		},
		StudioBonusItems = {
			"rig_pauldron_cyber_01",
			"shard_garuda_01",
		},
	},
	RateLimits = {
		EquipRigSeconds = 0.2,
		RequestProfileSyncSeconds = 1.0,
	},
	UI = {
		TweenOpenSeconds = 0.22,
		TweenCloseSeconds = 0.16,
		HoverTweenSeconds = 0.12,
	},
	MovementAirborneLimit = 3,
	ComboWindow = 3,
}
