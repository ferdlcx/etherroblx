# STATUS.md — PROJECT: AETHER-CT

> Memori proyek lintas sesi. Jaga maksimal ~60 baris. Ringkas entri lama, jangan ditumpuk.

- **Version:** v0.0.01 (Alpha MVP)
- **Phase:** Fase 3 — Zona & Grind (2/2 Selesai — Lanjut Fase 4: Extraction, Extract Beacon, Loot Crate & Combat-Log)
- **Last Updated:** 2026-12-08
- **Plan:** `docs/plan_game.md` (v0.0.02 revisi)

## Keputusan Terbuka
- [x] Platform MVP: **PC + Mobile** (dikunci)
- [x] Slot CT aktif: **3** (`Config.CTSlots = 3`, dikunci)
- [ ] Biaya Beacon (`Config.Beacon.CredsCost`) dan skala durasi 5-15 detik
- [ ] Beacon batal saat kena damage? (default: ya, Creds hangus)
- [ ] Aether bisa dibeli Robux? (Creds: tidak)

## In Progress
- [ ] Gate A & Fase 3 Playtest di Roblox Studio via Rojo (uji 3 CT, `Duststorm`, grind mob `Frontier Sector` & Mini-Boss `Contested Zone`, `Haul` -> `The Citadel`)
- [ ] Fase 4: `Extract Beacon` (5-15s, bayar Creds, interupsi damage), drop `Haul` jadi `Loot Crate` saat mati di `Contested Zone`, klaim crate atomic & aturan combat-log

## Completed
- [x] Blueprint `docs/plan_game.md` v0.0.02, `NAMING.md`, `CONTRACTS.md`, SOP `.agents/`, `ProfileStore` + `DataService.luau`
- [x] Fase 1 (1/3–3/3): `ItemTypes`, `Enums`, 3 Database MVP (`SCRAP`–`ANOMALY`), `ItemFactory`, `InventoryService` atomic satu pintu, `ProfileController`, `ItemCatalog`, & `InventoryUIController`
- [x] Fase 2 (1/3–3/3 + 2.4): `CombatService` + `SkillRunner` (3 CT MVP + `Duststorm`), `InputController` + `SkillHUDController` (PC+Mobile hold-to-aim/drag-joystick), `CombatVFXController`, & `AimPreviewController`
- [x] Fase 3 (1/2): `WorldBuilderService.luau` (Ambient Dark lighting + 3 Zona MVP non-destruktif: `The Citadel`, `Frontier Sector`, `Contested Zone`, `ZoneBounds`, `MobSpawnPoints`) + `MobPrefabBuilder.luau` (`ServerStorage.MobPrefabs`)
- [x] Fase 3 (2/2): `ZoneService.luau` (deteksi zona, flag Safe/PvP, auto-transfer `Haul` -> `Inventory` di `The Citadel`), `MobService.luau` (spawn/respawn 2 mob + Mini-Boss, AI patrol/aggro/attack + crater slam), `DropService.luau` (weighted drop table `SCRAP`–`ANOMALY`, multiplier 1x/1.5x, `Creds`, `PityCounters`, `DropNotify`), & `ZoneDropUIController.luau` (toast drop hex Rarity + banner zona + HUD Pity Counter)

## Asset IDs
- Semua key `Models`, `Sounds` (termasuk `DropCommon`, `DropRare`, `ZoneEnter`), `Animations`, dan `VFX` terdaftar di `src/shared/AssetRegistry.luau` (placeholder `rbxassetid://0`, fallback prosedural aktif).

## Known Bugs / Tech Debt
- (kosong)

## Session Log (simpan 5 terakhir)
- 2026-12-08: selesai Fase 2 (2/3) — hybrid PC/Mobile aiming di InputController + procedural SkillHUDController (Action Bar touch, cooldown sweep, ApplyStatus & Duststorm blind).
- 2026-12-08: selesai Fase 2 (3/3) — CombatVFXController (hook animasi AssetRegistry + marker CastRelease/HitStart, pooled VFX 3 CT & Duststorm, hit-flash & camera shake).
- 2026-12-08: selesai Fase 2 Polish (2.4) — MOBA-style AimPreviewController (pooled neon hologram Line/Wall/Dash) + PC Hold-to-Aim/Quick-Cast/Right-Click Cancel & Mobile Drag-Joystick+Cancel.
- 2026-12-08: selesai Fase 3 (1/2) — WorldBuilderService (Ambient Dark lighting, 3 Zona MVP non-destruktif, ZoneBounds, MobSpawnPoints) & MobPrefabBuilder (2 mob biasa + 1 mini-boss di ServerStorage.MobPrefabs).
- 2026-12-08: selesai Fase 3 (2/2) — ZoneService (auto Haul->Inventory di Citadel & flag Safe/PvP), MobService AI spawner, DropService (weighted Rarity + multiplier zona + Pity Mini-Boss + Creds), & ZoneDropUIController.
