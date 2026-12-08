# STATUS.md — PROJECT: AETHER-CT

> Memori proyek lintas sesi. Jaga maksimal ~60 baris. Ringkas entri lama, jangan ditumpuk.

- **Version:** v0.0.01 (Alpha MVP)
- **Phase:** Fase 1 — Data & Inventory (Bagian 2/3 selesai)
- **Last Updated:** 2026-12-08
- **Plan:** `docs/plan_game.md` (v0.0.02 revisi)

## Keputusan Terbuka (kunci sebelum Fase 2)
- [ ] Platform MVP: PC saja / PC + Mobile (saran: PC + Mobile)
- [ ] Slot CT aktif: 3 / 4 (saran: 3, `Config.CTSlots`)
- [ ] Biaya Beacon (`Config.Beacon.CredsCost`) dan skala durasi 5-15 detik
- [ ] Beacon batal saat kena damage? (default: ya, Creds hangus)
- [ ] Aether bisa dibeli Robux? (Creds: tidak)

## In Progress
- [ ] Fase 1 (Bagian 3/3): UI Inventory, Haul ("Loot Trip"), Loadout & Creds dasar terhubung ke `ProfileController` + `EquipRig`
- [ ] Rojo (`rojo serve`), cek Workspace/Lighting tidak terhapus di Studio + Lighting Ambient Dark dasar

## Completed
- [x] `docs/plan_game.md` v0.0.02, `NAMING.md`, `CONTRACTS.md`, SOP `.agents/`
- [x] Integrasi `ProfileStore`, `DataService.luau` (`--!strict`, session lock + Studio mock fallback), bootstrap `Main.server.luau`
- [x] Fase 1 (1/3): `ItemTypes.luau` & `Enums.luau`, database MVP (`RigDatabase`, `CTDatabase`, `ShardDatabase`), `ItemFactory.luau` (`--!strict`, UUID + lookup lintas DB)
- [x] Fase 1 (2/3): `InventoryService.luau` (`--!strict`, satu pintu atomic berbasis `Uuid`, starter kit, CT wajib Pod) + Remote `EquipRig`/`RequestProfileSync`/`ProfileSync` & `ProfileController.luau`

## Asset IDs
- (belum ada — `rbxassetid://0` di `AssetRegistry.luau`)

## Known Bugs / Tech Debt
- (kosong)

## Session Log (simpan 5 terakhir)
- 2026-11-28: setup repo awal dibuat.
- 2026-12-08: integrasi ProfileStore, lengkapi DataService (--!strict) & bootstrap Main.server.luau.
- 2026-12-08: selesai Fase 1 (1/3) — tipe item strict, Rig/CT/Shard database MVP, dan ItemFactory + prioritas bootstrap.
- 2026-12-08: selesai Fase 1 (2/3) — InventoryService atomic satu pintu, starter kit, Remote EquipRig & replikasi ProfileSync ke client.
