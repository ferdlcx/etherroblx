# STATUS.md — PROJECT: AETHER-CT

> Memori proyek lintas sesi. Jaga maksimal ~60 baris. Ringkas entri lama, jangan ditumpuk.

- **Version:** v0.0.01 (Alpha MVP)
- **Phase:** Theme Pivot Selesai (2/2) -> Lanjut Gate A & Fase 3 Playtest / Fase 4 (Extract Beacon & Loot Crate)
- **Last Updated:** 2026-12-08
- **Plan:** `docs/plan_game.md` (v0.0.02 revisi — Natural Adventure World / HxH Greed Island)

## Keputusan Terbuka
- [x] Platform MVP: **PC + Mobile** (dikunci)
- [x] Slot CT aktif: **3** (`Config.CTSlots = 3`, dikunci)
- [x] Arah Tema Visual: **Natural Adventure World ala HxH / Greed Island** + UI **Clean Card Binder** (ID kontrak kode tetap dikunci)
- [ ] Biaya Beacon (`Config.Beacon.CredsCost`) dan skala durasi 5-15 detik
- [ ] Beacon batal saat kena damage? (default: ya, Creds hangus)
- [ ] Aether bisa dibeli Robux? (Creds: tidak)

## In Progress
- [ ] Gate A & Fase 3 Playtest di Roblox Studio via Rojo
- [ ] Fase 4: `Extract Beacon` (5-15s, bayar Creds, interupsi damage), drop `Haul` jadi `Loot Crate` saat mati di `Contested Zone`, klaim crate atomic & aturan combat-log

## Completed
- [x] Blueprint `docs/plan_game.md` v0.0.02, `NAMING.md`, `CONTRACTS.md`, SOP `.agents/`, `ProfileStore` + `DataService.luau`
- [x] Fase 1 (1/3–3/3): `ItemTypes`, `Enums`, 3 Database MVP (`SCRAP`–`ANOMALY`), `ItemFactory`, `InventoryService` atomic satu pintu, `ProfileController`, `ItemCatalog`, & `InventoryUIController`
- [x] Fase 2 (1/3–3/3 + 2.4): `CombatService` + `SkillRunner` (3 CT MVP + `Duststorm`), `InputController` + `SkillHUDController` (PC+Mobile), `CombatVFXController`, & `AimPreviewController`
- [x] Fase 3 (1/2–2/2): `WorldBuilderService` + `MobPrefabBuilder` (3 Zona MVP & 3 prefab mob), `ZoneService`, `MobService` AI spawner, `DropService` (weighted Rarity + Pity + Creds), & `ZoneDropUIController`
- [x] Theme Pivot (1/2 — `agent-coder`): arah visual HxH / Greed Island di `AGENTS.md`, `plan_game.md` (1 & 18), `NAMING.md`; Display Name perlengkapan Hunter, **Skill Card**, & mob (*Forest Beast*, *Canyon Bandit*, *Ruin Guardian*); restyle seluruh UI & indikator aim ke **Clean HxH Adventure / Card Binder**
- [x] Theme Pivot (2/2 — `agent-3d`): rombak total `WorldBuilderService` (lighting luar ruangan alami hangat/cerah, kota batu-bata & kayu Greed Island `The Citadel` + air mancur + toko, padang rumput & hutan `Frontier Sector`, lembah tebing batu & arena reruntuhan tua `Contested Zone`) & `MobPrefabBuilder` (*Forest Beast*, *Canyon Bandit*, *Ruin Guardian* Ape/Golem) 100% kompatibel dengan `ZoneService` & `MobService` 3.2

## Asset IDs
- Semua key `Models`, `Sounds` (termasuk `DropCommon`, `DropRare`, `ZoneEnter`), `Animations`, dan `VFX` terdaftar di `src/shared/AssetRegistry.luau` (placeholder `rbxassetid://0`, fallback prosedural aktif).

## Known Bugs / Tech Debt
- (kosong)

## Session Log (simpan 5 terakhir)
- 2026-12-08: selesai Fase 2 Polish (2.4) — AimPreviewController (Line/Wall/Dash) + PC Hold-to-Aim/Quick-Cast/Right-Click Cancel & Mobile Drag-Joystick+Cancel.
- 2026-12-08: selesai Fase 3 (1/2) — WorldBuilderService (3 Zona MVP non-destruktif, ZoneBounds, MobSpawnPoints) & MobPrefabBuilder (2 mob biasa + 1 mini-boss di ServerStorage.MobPrefabs).
- 2026-12-08: selesai Fase 3 (2/2) — ZoneService (auto Haul->Inventory di Citadel & flag Safe/PvP), MobService AI spawner, DropService (weighted Rarity + multiplier zona + Pity Mini-Boss + Creds), & ZoneDropUIController.
- 2026-12-08: selesai Theme Pivot (1/2) — pivot kode/docs/flavour/UI dari cyberpunk ke Natural Adventure World ala HxH (Greed Island): perlengkapan Hunter, Skill Card, Forest Beast/Canyon Bandit/Ruin Guardian, & UI Clean Card Binder tanpa mengubah ID kontrak.
- 2026-12-08: selesai Theme Pivot (2/2) — rombak 3D Map, Lighting & Mob Prefabs dari sci-fi cyberpunk ke dunia petualangan alami HxH / Greed Island (The Citadel Hunter Town, Frontier Grassland/Forest, Contested Rocky Canyon Ruins, Forest Beast, Canyon Bandit, Ruin Guardian).
