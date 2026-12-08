# STATUS.md — PROJECT: AETHER-CT

> Memori proyek lintas sesi. Jaga maksimal ~60 baris. Ringkas entri lama, jangan ditumpuk.

- **Version:** v0.0.01 (Alpha MVP)
- **Phase:** Fase 1 — Data & Inventory (Selesai 3/3) -> Siap kunci keputusan terbuka & masuk Fase 2 (Combat)
- **Last Updated:** 2026-12-08
- **Plan:** `docs/plan_game.md` (v0.0.02 revisi)

## Keputusan Terbuka (kunci sebelum Fase 2)
- [ ] Platform MVP: PC saja / PC + Mobile (saran: PC + Mobile)
- [ ] Slot CT aktif: 3 / 4 (saran: 3, `Config.CTSlots`)
- [ ] Biaya Beacon (`Config.Beacon.CredsCost`) dan skala durasi 5-15 detik
- [ ] Beacon batal saat kena damage? (default: ya, Creds hangus)
- [ ] Aether bisa dibeli Robux? (Creds: tidak)

## In Progress
- [ ] Verifikasi Rojo (`rojo serve`) di Studio: tes UI Inventory/Haul/Loadout + cek Workspace/Lighting Ambient Dark dasar
- [ ] Persiapan Fase 2: Skill Runner server-authoritative, 3 CT (`ct_flame_01`, `ct_stone_wall_01`, `ct_gale_dash_01`), & reaksi `Duststorm`

## Completed
- [x] `docs/plan_game.md` v0.0.02, `NAMING.md`, `CONTRACTS.md`, SOP `.agents/`
- [x] Integrasi `ProfileStore`, `DataService.luau` (`--!strict`, session lock + Studio mock fallback), bootstrap `Main.server.luau`
- [x] Fase 1 (1/3): `ItemTypes.luau`, `Enums.luau`, `RigDatabase`/`CTDatabase`/`ShardDatabase`, `ItemFactory.luau`
- [x] Fase 1 (2/3): `InventoryService.luau` (atomic berbasis `Uuid`, starter kit, CT wajib Pod) + Remote `EquipRig`/`RequestProfileSync`/`ProfileSync` & `ProfileController.luau`
- [x] Fase 1 (3/3): `ItemCatalog.luau`, `InventoryUIController.luau` (procedural Ambient Dark MMORPG UI, PC + Mobile, `TweenService`), & hotkey `Tab`/`I` di `InputController.luau`

## Asset IDs
- (belum ada — `rbxassetid://0` di `AssetRegistry.luau`)

## Known Bugs / Tech Debt
- (kosong)

## Session Log (simpan 5 terakhir)
- 2026-11-28: setup repo awal dibuat.
- 2026-12-08: integrasi ProfileStore, lengkapi DataService (--!strict) & bootstrap Main.server.luau.
- 2026-12-08: selesai Fase 1 (1/3) — tipe item strict, Rig/CT/Shard database MVP, dan ItemFactory + prioritas bootstrap.
- 2026-12-08: selesai Fase 1 (2/3) — InventoryService atomic satu pintu, starter kit, Remote EquipRig & replikasi ProfileSync ke client.
- 2026-12-08: selesai Fase 1 (3/3) — procedural Ambient Dark Inventory/Haul/Loadout UI, hex Rarity resmi, EquipRig intent & hotkey PC+Mobile.
