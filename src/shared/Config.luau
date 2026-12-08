--!strict
-- Tuning values. Change here, never hardcode elsewhere.
return {
	Platform = {
		PC = true,
		Mobile = true,
	},
	CTSlots = 3, -- Locked MVP decision: 3 active CT slots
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
		StudioAutoInstallCTIds = {
			"ct_flame_01",
			"ct_stone_wall_01",
			"ct_gale_dash_01",
		},
		StudioBonusItems = {
			"rig_pauldron_cyber_01",
			"shard_garuda_01",
		},
	},
	RateLimits = {
		EquipRigSeconds = 0.2,
		RequestProfileSyncSeconds = 1.0,
		UseSkillSeconds = 0.12,
	},
	Combat = {
		DefaultWalkSpeed = 16,
		MaxAimDistance = 350,
		CooldownToleranceSeconds = 0.05,
		MaxCCDurationSeconds = 6.0,
		MaxCooldownReductionRatio = 0.45,
		BurnTickIntervalSeconds = 1.0,
		SlowMinRatio = 0.1,
		SlowMaxRatio = 0.75,
		KnockbackUpwardFactor = 0.32,
		KnockbackVelocityScale = 2.6,
		DashDurationSeconds = 0.18,
		DashGroundClearance = 3.0,
		DashPathHalfWidth = 5.5,
		ProjectileStepFrequency = 60,
		ProjectileFallbackSpeed = 90,
		ProjectileDefaultRadius = 3.0,
		StoneWallSize = Vector3.new(14, 7.5, 2.5),
		StoneWallDefaultDuration = 5.0,
		Duststorm = {
			Radius = 15,
			DurationSeconds = 4.0,
			SlowDurationSeconds = 3.5,
			SlowRatio = 0.45,
			BlindStatusName = "DuststormBlind",
			BlindDurationSeconds = 3.2,
			BonusDamage = 10,
			ImmunityWindowSeconds = 2.0,
		},
		TrainingDummy = {
			SpawnInStudio = true,
			FolderName = "TrainingDummies",
			MaxHealth = 250,
			RespawnDelaySeconds = 3.0,
			Spawns = {
				{
					Name = "TrainingDummy_Alpha",
					Position = Vector3.new(0, 4.5, -24),
				},
				{
					Name = "TrainingDummy_Beta",
					Position = Vector3.new(12, 4.5, -28),
				},
			},
		},
	},
	UI = {
		TweenOpenSeconds = 0.22,
		TweenCloseSeconds = 0.16,
		HoverTweenSeconds = 0.12,
		SkillFeedbackSeconds = 0.24,
		StatusFadeInSeconds = 0.2,
		StatusFadeOutSeconds = 0.35,
		MobileCenterAimVerticalBias = 0.44,
	},
	MovementAirborneLimit = 3,
	ComboWindow = 3,
}
