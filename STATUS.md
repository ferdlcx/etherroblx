# STATUS.md — PROJECT: AETHER-CT

> Memori proyek lintas sesi. Jaga maksimal ~60 baris. Ringkas entri lama, jangan ditumpuk.

- **Version:** v0.0.01 (Alpha MVP)
- **Phase:** Fase 4 (2/4 Selesai: Server HaulService, Loot Crate, Extract Beacon, aturan zona & combat-log -> Lanjut 3/4: UI/VFX client Beacon & Loot Crate)
- **Last Updated:** 2026-12-08
- **Plan:** `docs/plan_game.md` (v0.0.02 revisi — Natural Adventure World / HxH Greed Island)

## Keputusan Terbuka
- [x] Platform MVP: **PC + Mobile** (dikunci)
- [x] Slot CT aktif: **3** (`Config.CTSlots = 3`, dikunci)
- [x] Arah Tema Visual: **Natural Adventure World ala HxH / Greed Island** + UI **Clean Card Binder** (ID kontrak kode tetap dikunci)
- [ ] Biaya Beacon (`Config.Beacon.CredsCost` = 50) dan skala durasi 5-15 detik (linear per rarity tertinggi di Haul) — tunggu playtest
- [x] Beacon batal saat kena damage/mati: **ya, Creds hangus** (`Config.Beacon.CancelOnDamage`, default dipakai)
- [ ] Aether bisa dibeli Robux? (Creds: tidak)

## In Progress
- [ ] Gate A & Fase 3 Playtest di Roblox Studio via Rojo
- [ ] Fase 4 (3/4–4/4): UI/VFX client `BeaconState` (countdown, pilar/ring polish) & UI isi `Loot Crate` (baca folder `Contents`, kirim `ClaimCrateItem`)

## Completed
- [x] Blueprint `docs/plan_game.md` v0.0.02, `NAMING.md`, `CONTRACTS.md`, SOP `.agents/`, `ProfileStore` + `DataService.luau`
- [x] Fase 1 (1/3–3/3): `ItemTypes`, `Enums`, 3 Database MVP (`SCRAP`–`ANOMALY`), `ItemFactory`, `InventoryService` atomic satu pintu, `ProfileController`, `ItemCatalog`, & `InventoryUIController`
- [x] Fase 2 (1/3–3/3 + 2.4 + MOBA Analog HUD): `CombatService` + `SkillRunner` (3 CT MVP + `Duststorm`), `InputController` + `SkillHUDController` (MOBA Hold-and-Drag Virtual Analog Touch+Mouse, Cancel `[X]`, Auto-Target Quick-Cast, & PC `1/2/3`), `CombatVFXController`, & `AimPreviewController`
- [x] Fase 3 (1/2–2/2): `WorldBuilderService` + `MobPrefabBuilder` (3 Zona MVP & 3 prefab mob), `ZoneService`, `MobService` AI spawner, `DropService` (weighted Rarity + Pity + Creds), & `ZoneDropUIController`
- [x] Theme Pivot (1/2 & 2/2): restyle kode/flavour/UI ke **Clean HxH Adventure / Card Binder** + rombak 3D `WorldBuilderService` (Hunter Town, Grassland/Forest, Rocky Canyon Ruins, natural outdoor lighting) & `MobPrefabBuilder` (*Forest Beast*, *Canyon Bandit*, *Ruin Guardian*)
- [x] Fase 4 (1/4 — `agent-3d`): `LootBeaconPrefabBuilder.luau` — Model `LootCrate` & `Extract Beacon` (`BeaconStone`, `BeaconPillar`, `BeaconRing`) patuh `CONTRACTS.md` §§4–5
- [x] Fase 4 (2/4 — `agent-coder`): aturan zona server-side di `CombatService` (Citadel no-damage, Frontier PvE, Contested PvP) + `OnPlayerDied`; `ZoneService:GetDeathRules`; `HaulService` (Haul->`LootCrate` atomic, despawn 60s, combat-log 15s, `ClaimCrateItem` first-come per `Uuid`); `BeaconService` (`ActivateBeacon`, `BeaconState`, batal saat damage, teleport Citadel); helper `InventoryService` (Integrity loss, drain Haul saat release)

## Asset IDs
- Semua key `Models`, `Sounds` (termasuk `DropCommon`, `DropRare`, `ZoneEnter`), `Animations`, dan `VFX` terdaftar di `src/shared/AssetRegistry.luau` (placeholder `rbxassetid://0`, fallback prosedural aktif).

## Known Bugs / Tech Debt
- Combat-log saat server shutdown dilewati via flag `BindToClose` + `ProfileStore.IsClosing` (urutan callback BindToClose tidak dijamin — cek saat playtest).
- `ProximityPrompt` crate sementara klaim item rarity tertinggi otomatis (pengganti sampai UI crate 3/4 jadi).

## Session Log (simpan 5 terakhir)
- 2026-12-08: selesai Fase 3 (2/2) — ZoneService (auto Haul->Inventory di Citadel & flag Safe/PvP), MobService AI spawner, DropService (weighted Rarity + multiplier zona + Pity Mini-Boss + Creds), & ZoneDropUIController.
- 2026-12-08: selesai Theme Pivot (1/2) — pivot kode/docs/flavour/UI dari cyberpunk ke Natural Adventure World ala HxH (Greed Island): perlengkapan Hunter, Skill Card, Forest Beast/Canyon Bandit/Ruin Guardian, & UI Clean Card Binder tanpa mengubah ID kontrak.
- 2026-12-08: selesai Theme Pivot (2/2) — rombak 3D Map, Lighting & Mob Prefabs dari sci-fi cyberpunk ke dunia petualangan alami HxH / Greed Island (The Citadel Hunter Town, Frontier Grassland/Forest, Contested Rocky Canyon Ruins, Forest Beast, Canyon Bandit, Ruin Guardian).
- 2026-12-08: selesai Fase 4 (1/4) — generator prefab 3D `LootBeaconPrefabBuilder.luau` (`LootCrate` + `Extract Beacon`).
- 2026-12-08: selesai Fase 4 (2/4) — `HaulService` (Loot Crate atomic, combat-log, `ClaimCrateItem`), `BeaconService` (`ActivateBeacon`/`BeaconState`, interupsi damage, teleport Citadel), aturan zona Citadel/Frontier/Contested + Integrity loss saat mati.
- 2026-12-08: selesai Fitur MOBA Analog Skill HUD — upgrade tombol slot CT (`SkillHUDController`, `InputController`, `AimPreviewController`) mendukung Hold-and-Drag Virtual Analog (Touch & Mouse Left Hold), rasio kamera `0..MaxRange` placement vs full directional, zona Cancel `[X]`, auto-target/front Quick-Cast, & PC `1/2/3`.
