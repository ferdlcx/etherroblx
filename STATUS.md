# STATUS.md — PROJECT: AETHER-CT

> Memori proyek lintas sesi. Jaga maksimal ~60 baris. Ringkas entri lama, jangan ditumpuk.

- **Version:** v0.0.01 (Alpha MVP)
- **Phase:** Fase 3 — Zona & Grind (1/2 Selesai: Procedural World Builder, Lighting Ambient Dark & Placeholder Mob Prefabs; Lanjut 3.2 AI Mob & Drop Table)
- **Last Updated:** 2026-12-08
- **Plan:** `docs/plan_game.md` (v0.0.02 revisi)

## Keputusan Terbuka
- [x] Platform MVP: **PC + Mobile** (dikunci)
- [x] Slot CT aktif: **3** (`Config.CTSlots = 3`, dikunci)
- [ ] Biaya Beacon (`Config.Beacon.CredsCost`) dan skala durasi 5-15 detik
- [ ] Beacon batal saat kena damage? (default: ya, Creds hangus)
- [ ] Aether bisa dibeli Robux? (Creds: tidak)

## In Progress
- [ ] Gate A Playtest di Roblox Studio via Rojo (uji 3 CT + reaksi `Duststorm` 10 menit)
- [ ] Fase 3 (2/2): AI Mob, spawner, `ZoneService` & Drop Table berbobot di `Frontier Sector` & `Contested Zone`

## Completed
- [x] Blueprint `docs/plan_game.md` v0.0.02, `NAMING.md`, `CONTRACTS.md`, SOP `.agents/`, `ProfileStore` + `DataService.luau`
- [x] Fase 1 (1/3–3/3): `ItemTypes`, `Enums`, 3 Database MVP, `ItemFactory`, `InventoryService` atomic satu pintu, `ProfileController`, `ItemCatalog`, & `InventoryUIController`
- [x] Fase 2 (1/3): `CombatService.luau` (HP/damage, `Slow`, `Knockback`, `Burn`, `ApplyStatus`, tracking elemen `ComboWindow` 3s -> reaksi `Duststorm`, 2 Studio Training Dummy) + `SkillRunner.luau` (`UseSkill` validasi ketat + 3 CT MVP)
- [x] Fase 2 (2/3): `InputController.luau` (hybrid PC cursor + Mobile/ShiftLock center-camera raycast aiming & hotkey `1`–`3`) + `SkillHUDController.luau` (Ambient Dark Action Bar PC+Mobile touch buttons, cooldown sweep, active status badges & `Duststorm` blind overlay)
- [x] Fase 2 (3/3): `CombatVFXController.luau` (`AssetRegistry` animation hook + fallback procedural pose/recoil & marker `CastRelease`/`HitStart`, pooled Ambient Dark VFX untuk `ct_flame_01`, `ct_stone_wall_01`, `ct_gale_dash_01`, & `Duststorm`, plus target hit-flash & safe camera shake)
- [x] Fase 2 Polish (2.4): `AimPreviewController.luau` (pooled neon hologram ground indicator: Line `ct_flame_01`, Wall+Range `ct_stone_wall_01`, Dash+AOE `ct_gale_dash_01`, `CanQuery=false`) + upgrade `InputController` (PC Hold-to-Aim `1/2/3`, Quick-Cast `<0.15s`, Right-Click Cancel) & `SkillHUDController` (Mobile virtual drag-joystick + Cancel zone)
- [x] Fase 3 (1/2): `WorldBuilderService.luau` (Ambient Dark MMORPG lighting + 3 Zona MVP non-destruktif: `The Citadel`, `Frontier Sector`, `Contested Zone`, gerbang, `ZoneBounds`, `MobSpawnPoints`) + `MobPrefabBuilder.luau` (prefab `DroneStalker`, `SentinelBrute`, `ContestedMiniBoss` di `ServerStorage.MobPrefabs`)

## Asset IDs
- Semua key `Models`, `Sounds`, `Animations`, dan `VFX` combat terdaftar di `src/shared/AssetRegistry.luau` (masih placeholder `rbxassetid://0`, fallback prosedural aktif).

## Known Bugs / Tech Debt
- (kosong)

## Session Log (simpan 5 terakhir)
- 2026-12-08: selesai Fase 2 (1/3) — kunci PC+Mobile & 3 CT slots; buat CombatService, SkillRunner (3 CT + Duststorm), Studio dummy & starter CT loadout.
- 2026-12-08: selesai Fase 2 (2/3) — hybrid PC/Mobile aiming di InputController + procedural SkillHUDController (Action Bar touch, cooldown sweep, ApplyStatus & Duststorm blind).
- 2026-12-08: selesai Fase 2 (3/3) — CombatVFXController (hook animasi AssetRegistry + marker CastRelease/HitStart, pooled VFX 3 CT & Duststorm, hit-flash & camera shake).
- 2026-12-08: selesai Fase 2 Polish (2.4) — MOBA-style AimPreviewController (pooled neon hologram Line/Wall/Dash) + PC Hold-to-Aim/Quick-Cast/Right-Click Cancel & Mobile Drag-Joystick+Cancel.
- 2026-12-08: selesai Fase 3 (1/2) — WorldBuilderService (Ambient Dark lighting, 3 Zona MVP non-destruktif, ZoneBounds, MobSpawnPoints) & MobPrefabBuilder (2 mob biasa + 1 mini-boss di ServerStorage.MobPrefabs).
