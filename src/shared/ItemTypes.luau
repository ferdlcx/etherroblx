--!strict
export type ItemInstance = {
	Uuid: string,
	Id: string,
	Pillar: "Rig" | "CT" | "Shard",
	Rarity: "SCRAP" | "PROTO" | "CYBER" | "OVERCLOCK" | "OMEGA" | "MYTHOS" | "ETERNAL" | "ANOMALY",
	Element: string,
	SubStats: { [string]: number },
	Level: number,
	Integrity: number,
	Insured: boolean,
	Locked: boolean,
	MissionBound: boolean,
	CreatedAt: number,
}

export type Loadout = {
	Rig: { [string]: string },
	CT: { string },
	Shard: string?,
}

export type Profile = {
	Inventory: { string },
	Loadout: Loadout,
	Haul: { string },
	Creds: number,
	PityCounters: { [string]: number },
}

return {}
