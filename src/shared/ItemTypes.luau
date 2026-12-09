--!strict
-- Strict type contracts for item definitions, runtime item instances, and player profile data.

export type Pillar = "Rig" | "CT" | "Shard"

export type Rarity = "SCRAP" | "PROTO" | "CYBER" | "OVERCLOCK" | "OMEGA" | "MYTHOS" | "ETERNAL" | "ANOMALY"

export type Element =
	"PYRO"
	| "HYDRO"
	| "TERRA"
	| "AERO"
	| "VOLT"
	| "DAEMON"
	| "OSSIS"
	| "FERAL"
	| "GRAV"
	| "LUX"
	| "UMBRA"

export type RigSlot = "Visor" | "Mask" | "Cuff" | "Pauldron"

export type DeliveryTag = "AIM" | "PROJ" | "AOE" | "MELEE"

export type SupportTag = "BUFF" | "DEBUFF" | "HEAL"

export type CCTag = "Slow" | "Knockback" | "Launch" | "Levitate" | "Concuss" | "Deafen" | "Stun"

export type CombatTag = DeliveryTag | SupportTag | CCTag

export type RigBaseStats = {
	MaxHealth: number?,
	Defense: number?,
	Power: number?,
	MoveSpeed: number?,
	CooldownReduction: number?,
}

export type RigDefinition = {
	Id: string,
	Pillar: "Rig",
	Name: string,
	Description: string,
	Slot: RigSlot,
	Element: Element,
	Rarity: Rarity,
	BaseStats: RigBaseStats,
}

export type CTEffectType =
	"Burn"
	| "Wall"
	| "Dash"
	| "Shield"
	| "Heal"
	| "Slow"
	| "Knockback"
	| "Launch"
	| "Levitate"
	| "Concuss"
	| "Deafen"
	| "Stun"

export type CTEffect = {
	Type: CTEffectType,
	Duration: number?,
	Dps: number?,
	Distance: number?,
	Force: number?,
	SlowRatio: number?,
	Radius: number?,
	Amount: number?,
}

export type CTDefinition = {
	Id: string,
	Pillar: "CT",
	Name: string,
	Description: string,
	Element: Element,
	Rarity: Rarity,
	Delivery: DeliveryTag,
	CombatTags: { CombatTag },
	Cooldown: number,
	BaseDamage: number,
	Range: number,
	Radius: number?,
	ProjectileSpeed: number?,
	Effects: { CTEffect },
}

export type ShardPassiveDefinition = {
	Id: string,
	Name: string,
	Description: string,
	MoveSpeedBonus: number?,
	CooldownReduction: number?,
	ComboDamageBonus: number?,
	AuraRadius: number?,
}

export type ShardDefinition = {
	Id: string,
	Pillar: "Shard",
	Name: string,
	Description: string,
	Element: Element,
	Elements: { Element },
	Rarity: Rarity,
	AssetKey: string,
	Passive: ShardPassiveDefinition,
}

export type ItemDefinition = RigDefinition | CTDefinition | ShardDefinition

export type ItemInstance = {
	Uuid: string,
	Id: string,
	Pillar: Pillar,
	Rarity: Rarity,
	Element: Element,
	SubStats: { [string]: number },
	Level: number,
	Integrity: number,
	Insured: boolean,
	Locked: boolean,
	MissionBound: boolean,
	CreatedAt: number,
}

export type CreateItemOptions = {
	Rarity: Rarity?,
	SubStats: { [string]: number }?,
	Level: number?,
	Integrity: number?,
	Insured: boolean?,
	Locked: boolean?,
	MissionBound: boolean?,
	CreatedAt: number?,
}

export type Loadout = {
	Rig: { [string]: string },
	-- String-keyed map ("1".."4") avoids sparse numeric array errors in Roblox DataStores when middle slots are uninstalled.
	CT: { [string]: string },
	Shard: string?,
}

export type Profile = {
	Inventory: { string },
	Items: { [string]: ItemInstance },
	Loadout: Loadout,
	Haul: { string },
	Creds: number,
	PityCounters: { [string]: number },
	StarterKitGranted: boolean?,
}

export type ProfileSnapshot = {
	Inventory: { string },
	Items: { [string]: ItemInstance },
	Loadout: Loadout,
	Haul: { string },
	Creds: number,
	PityCounters: { [string]: number }?,
	Revision: number,
	ServerTime: number,
}

export type SkillVFXKind = "Projectile" | "StoneWall" | "GaleDash" | "Impact" | "ReactionDuststorm"

export type SkillVFXPayload = {
	Kind: SkillVFXKind,
	SkillId: string,
	Element: Element,
	CasterUserId: number,
	Origin: Vector3,
	TargetPosition: Vector3,
	Direction: Vector3,
	Radius: number,
	Duration: number,
	ProjectileSpeed: number?,
}

return {}
