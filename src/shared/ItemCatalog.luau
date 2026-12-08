--!strict
-- Read-only client/shared presentation catalog for item display metadata and official NAMING.md rarity palettes.

local ItemTypes = require(script.Parent:WaitForChild("ItemTypes"))

export type Pillar = ItemTypes.Pillar
export type Rarity = ItemTypes.Rarity
export type Element = ItemTypes.Element
export type RigSlot = ItemTypes.RigSlot

export type CatalogEntry = {
	Id: string,
	Name: string,
	ShortName: string?,
	Description: string,
	Pillar: Pillar,
	Rarity: Rarity,
	Element: Element,
	Slot: RigSlot?,
	Delivery: string?,
	Cooldown: number?,
}

export type ElementVisual = {
	Color: Color3,
	AccentColor: Color3,
	Glyph: string,
	Label: string,
}

export type RarityVisual = {
	Color: Color3,
	Hex: string,
	Order: number,
	Gradient: ColorSequence?,
}

local RARITY_VISUALS: { [Rarity]: RarityVisual } = {
	SCRAP = {
		Color = Color3.fromHex("#8A8A8A"),
		Hex = "#8A8A8A",
		Order = 1,
	},
	PROTO = {
		Color = Color3.fromHex("#39FF14"),
		Hex = "#39FF14",
		Order = 2,
	},
	CYBER = {
		Color = Color3.fromHex("#00D4FF"),
		Hex = "#00D4FF",
		Order = 3,
	},
	OVERCLOCK = {
		Color = Color3.fromHex("#A020F0"),
		Hex = "#A020F0",
		Order = 4,
	},
	OMEGA = {
		Color = Color3.fromHex("#FFD700"),
		Hex = "#FFD700",
		Order = 5,
	},
	MYTHOS = {
		Color = Color3.fromHex("#FF1E42"),
		Hex = "#FF1E42",
		Order = 6,
	},
	ETERNAL = {
		Color = Color3.fromHex("#7CF7FF"),
		Hex = "#7CF7FF",
		Order = 7,
		Gradient = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHex("#00D4FF")),
			ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FF7AF6")),
			ColorSequenceKeypoint.new(1, Color3.fromHex("#FFE97D")),
		}),
	},
	ANOMALY = {
		Color = Color3.fromHex("#F5F5F7"),
		Hex = "#F5F5F7",
		Order = 8,
		Gradient = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHex("#FFFFFF")),
			ColorSequenceKeypoint.new(0.5, Color3.fromHex("#2B2B33")),
			ColorSequenceKeypoint.new(1, Color3.fromHex("#FFFFFF")),
		}),
	},
}

local ITEMS: { [string]: CatalogEntry } = {
	rig_mask_scrap_01 = {
		Id = "rig_mask_scrap_01",
		Name = "Nomad Dust Scarf",
		Description = "Simple woven linen trail scarf worn by rookie travelers across the Frontier meadows.",
		Pillar = "Rig",
		Rarity = "SCRAP",
		Element = "TERRA",
		Slot = "Mask",
	},
	rig_visor_proto_01 = {
		Id = "rig_visor_proto_01",
		Name = "Hunter Badge",
		Description = "Standard guild-issued Hunter license badge imbued with warm ember resolve.",
		Pillar = "Rig",
		Rarity = "PROTO",
		Element = "PYRO",
		Slot = "Visor",
	},
	rig_pauldron_cyber_01 = {
		Id = "rig_pauldron_cyber_01",
		Name = "Hunter Jacket",
		Description = "Reinforced wind-runner field jacket tailored for seasoned Hunters entering canyon territory.",
		Pillar = "Rig",
		Rarity = "CYBER",
		Element = "AERO",
		Slot = "Pauldron",
	},
	rig_cuff_proto_01 = {
		Id = "rig_cuff_proto_01",
		Name = "Leather Gloves",
		Description = "Sturdy stitched beast-hide gloves built for scaling rocky cliffs and handling Skill Cards.",
		Pillar = "Rig",
		Rarity = "PROTO",
		Element = "TERRA",
		Slot = "Cuff",
	},
	rig_visor_overclock_01 = {
		Id = "rig_visor_overclock_01",
		Name = "Tracker Boots",
		Description = "Swift brass-buckled expedition boots favored by veteran trackers chasing canyon bounties.",
		Pillar = "Rig",
		Rarity = "OVERCLOCK",
		Element = "PYRO",
		Slot = "Visor",
	},
	rig_mask_omega_01 = {
		Id = "rig_mask_omega_01",
		Name = "Gale Ranger Cloak",
		Description = "Masterwork hooded ranger cloak woven with wind-blessed fibers for agile footwork.",
		Pillar = "Rig",
		Rarity = "OMEGA",
		Element = "AERO",
		Slot = "Mask",
	},
	rig_pauldron_mythos_01 = {
		Id = "rig_pauldron_mythos_01",
		Name = "Ruin Guardian Mantle",
		Description = "Ancient stone-crested shoulder mantle carved from the armor of a fallen Ruin Guardian.",
		Pillar = "Rig",
		Rarity = "MYTHOS",
		Element = "TERRA",
		Slot = "Pauldron",
	},
	rig_cuff_anomaly_01 = {
		Id = "rig_cuff_anomaly_01",
		Name = "Black-Star Bracers",
		Description = "Mysterious monochrome Hunter bracers radiating an unwritten, otherworldly aura.",
		Pillar = "Rig",
		Rarity = "ANOMALY",
		Element = "PYRO",
		Slot = "Cuff",
	},
	ct_flame_01 = {
		Id = "ct_flame_01",
		Name = "Skill Card: Flame",
		ShortName = "Flame",
		Description = "Greed Island-style Skill Card [PYRO]. Releases a focused fire bolt from the card seal that burns foes over time. Bind at a Citadel Install Pod.",
		Pillar = "CT",
		Rarity = "PROTO",
		Element = "PYRO",
		Delivery = "PROJ",
		Cooldown = 4,
	},
	ct_stone_wall_01 = {
		Id = "ct_stone_wall_01",
		Name = "Skill Card: Stone Wall",
		ShortName = "Stone Wall",
		Description = "Greed Island-style Skill Card [TERRA]. Conjures a solid earthen ridge that blocks paths and slows nearby foes. Bind at a Citadel Install Pod.",
		Pillar = "CT",
		Rarity = "PROTO",
		Element = "TERRA",
		Delivery = "AOE",
		Cooldown = 8,
	},
	ct_gale_dash_01 = {
		Id = "ct_gale_dash_01",
		Name = "Skill Card: Gale Dash",
		ShortName = "Gale Dash",
		Description = "Greed Island-style Skill Card [AERO]. Unleashes a swift wind-step burst forward, knocking enemies back. Bind at a Citadel Install Pod.",
		Pillar = "CT",
		Rarity = "PROTO",
		Element = "AERO",
		Delivery = "AOE",
		Cooldown = 6,
	},
	shard_garuda_01 = {
		Id = "shard_garuda_01",
		Name = "Shard of Garuda",
		Description = "Ancient sky-spirit relic hovering behind the Hunter, radiating warm AERO + LUX wind currents.",
		Pillar = "Shard",
		Rarity = "ETERNAL",
		Element = "AERO",
	},
}

local ELEMENT_VISUALS: { [Element]: ElementVisual } = {
	PYRO = {
		Color = Color3.fromHex("#FF5A1F"),
		AccentColor = Color3.fromHex("#FF9E44"),
		Glyph = "PYR",
		Label = "PYRO",
	},
	HYDRO = {
		Color = Color3.fromHex("#1CA3FF"),
		AccentColor = Color3.fromHex("#7BD1FF"),
		Glyph = "HYD",
		Label = "HYDRO",
	},
	TERRA = {
		Color = Color3.fromHex("#C89B54"),
		AccentColor = Color3.fromHex("#E6C27A"),
		Glyph = "TER",
		Label = "TERRA",
	},
	AERO = {
		Color = Color3.fromHex("#52F2C8"),
		AccentColor = Color3.fromHex("#9CFFE7"),
		Glyph = "AER",
		Label = "AERO",
	},
	VOLT = {
		Color = Color3.fromHex("#B45CFF"),
		AccentColor = Color3.fromHex("#E0B3FF"),
		Glyph = "VLT",
		Label = "VOLT",
	},
	DAEMON = {
		Color = Color3.fromHex("#FF1E42"),
		AccentColor = Color3.fromHex("#FF6E86"),
		Glyph = "DMN",
		Label = "DAEMON",
	},
	OSSIS = {
		Color = Color3.fromHex("#D7D3C8"),
		AccentColor = Color3.fromHex("#F2EFE9"),
		Glyph = "OSS",
		Label = "OSSIS",
	},
	FERAL = {
		Color = Color3.fromHex("#7CFF36"),
		AccentColor = Color3.fromHex("#B7FF8A"),
		Glyph = "FRL",
		Label = "FERAL",
	},
	GRAV = {
		Color = Color3.fromHex("#7058FF"),
		AccentColor = Color3.fromHex("#ACA0FF"),
		Glyph = "GRV",
		Label = "GRAV",
	},
	LUX = {
		Color = Color3.fromHex("#FFD966"),
		AccentColor = Color3.fromHex("#FFF1B8"),
		Glyph = "LUX",
		Label = "LUX",
	},
	UMBRA = {
		Color = Color3.fromHex("#6E5694"),
		AccentColor = Color3.fromHex("#A58CC9"),
		Glyph = "UMB",
		Label = "UMBRA",
	},
}

local SUBSTAT_LABELS: { [string]: string } = {
	MaxHealthPct = "Max Health",
	DefensePct = "Defense",
	MoveSpeedPct = "Move Speed",
	CooldownReductionPct = "Cooldown Reduction",
	SizePct = "Area Size",
	PowerPct = "Skill Power",
}

local ItemCatalog = {}

function ItemCatalog.GetRarityVisual(rarity: Rarity): RarityVisual
	return RARITY_VISUALS[rarity] or RARITY_VISUALS.SCRAP
end

function ItemCatalog.GetElementVisual(element: Element): ElementVisual
	return ELEMENT_VISUALS[element] or ELEMENT_VISUALS.PYRO
end

function ItemCatalog.GetShortDisplayName(itemId: string): string
	local entry = ITEMS[itemId]
	if entry ~= nil then
		if entry.ShortName ~= nil then
			return entry.ShortName
		end
		return entry.Name
	end
	return itemId
end

function ItemCatalog.GetBaseCooldown(itemId: string): number?
	local entry = ITEMS[itemId]
	if entry ~= nil then
		return entry.Cooldown
	end
	return nil
end

function ItemCatalog.GetEntry(itemId: string): CatalogEntry?
	return ITEMS[itemId]
end

function ItemCatalog.GetDisplayName(itemId: string): string
	local entry = ITEMS[itemId]
	if entry ~= nil then
		return entry.Name
	end
	return itemId
end

function ItemCatalog.GetDescription(itemId: string, pillar: Pillar): string
	local entry = ITEMS[itemId]
	if entry ~= nil then
		return entry.Description
	end
	if pillar == "CT" then
		return "Greed Island-style Skill Card (CT). Bind into your active deck at a Citadel Install Pod."
	elseif pillar == "Shard" then
		return "Ancient relic hovering behind the Hunter, radiating passive elemental aura."
	end
	return "Hunter adventure gear (Rig)."
end

function ItemCatalog.GetRigSlot(itemId: string): RigSlot?
	local entry = ITEMS[itemId]
	if entry ~= nil then
		return entry.Slot
	end
	return nil
end

function ItemCatalog.FormatSubStat(statKey: string, value: number): string
	local label = SUBSTAT_LABELS[statKey] or statKey
	local sign = if value >= 0 then "+" else ""
	if string.sub(statKey, -3) == "Pct" then
		return `{label} {sign}{value}%`
	end
	return `{label} {sign}{value}`
end

return table.freeze(ItemCatalog)
