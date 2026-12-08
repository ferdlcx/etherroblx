# STATUS.md — PROJECT: AETHER-CT

> Memori proyek lintas sesi. Jaga maksimal ~60 baris. Ringkas entri lama, jangan ditumpuk.

- **Version:** v0.0.01 (Alpha MVP)
- **Phase:** Fase 2 — Combat (2/3 Selesai: Aiming Input, PC+Mobile Skill HUD & Duststorm Status)
- **Last Updated:** 2026-12-08
- **Plan:** `docs/plan_game.md` (v0.0.02 revisi)

## Keputusan Terbuka
- [x] Platform MVP: **PC + Mobile** (dikunci)
- [x] Slot CT aktif: **3** (`Config.CTSlots = 3`, dikunci)
- [ ] Biaya Beacon (`Config.Beacon.CredsCost`) dan skala durasi 5-15 detik
- [ ] Beacon batal saat kena damage? (default: ya, Creds hangus)
- [ ] Aether bisa dibeli Robux? (Creds: tidak)

## In Progress
- [ ] Fase 2 (3/3): Client VFX/Audio controller untuk `ReplicateSkillVFX` (proyektil, Stone Wall, Gale Dash, Duststorm) + verifikasi Rojo di Studio

## Completed
- [x] Blueprint `docs/plan_game.md` v0.0.02, `NAMING.md`, `CONTRACTS.md`, SOP `.agents/`, `ProfileStore` + `DataService.luau`
- [x] Fase 1 (1/3–3/3): `ItemTypes`, `Enums`, 3 Database MVP, `ItemFactory`, `InventoryService` atomic satu pintu, `ProfileController`, `ItemCatalog`, & `InventoryUIController`
- [x] Fase 2 (1/3): `CombatService.luau` (HP/damage, `Slow`, `Knockback`, `Burn`, `ApplyStatus`, tracking elemen `ComboWindow` 3s -> reaksi `Duststorm`, 2 Studio Training Dummy) + `SkillRunner.luau` (`UseSkill` validasi ketat + 3 CT MVP)
- [x] Fase 2 (2/3): `InputController.luau` (hybrid PC cursor + Mobile/ShiftLock center-camera raycast aiming & hotkey `1`–`3`) + `SkillHUDController.luau` (Ambient Dark Action Bar PC+Mobile touch buttons, cooldown sweep animation, feedback slot kosong/cooldown/Corrupted, active status badges & `Duststorm` blind vignette/blur)

## Asset IDs
- (belum ada — `rbxassetid://0` di `AssetRegistry.luau`)

## Known Bugs / Tech Debt
- (kosong)

## Session Log (simpan 5 terakhir)
- 2026-12-08: selesai Fase 1 (1/3) — tipe item strict, Rig/CT/Shard database MVP, dan ItemFactory + prioritas bootstrap.
- 2026-12-08: selesai Fase 1 (2/3) — InventoryService atomic satu pintu, starter kit, Remote EquipRig & replikasi ProfileSync ke client.
- 2026-12-08: selesai Fase 1 (3/3) — procedural Ambient Dark Inventory/Haul/Loadout UI, hex Rarity resmi, EquipRig intent & hotkey PC+Mobile.
- 2026-12-08: selesai Fase 2 (1/3) — kunci PC+Mobile & 3 CT slots; buat CombatService, SkillRunner (3 CT + Duststorm), Studio dummy & starter CT loadout.
- 2026-12-08: selesai Fase 2 (2/3) — hybrid PC/Mobile aiming di InputController + procedural SkillHUDController (Action Bar touch, cooldown sweep, ApplyStatus & Duststorm blind).
