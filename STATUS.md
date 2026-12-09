# STATUS.md — PROJECT: AETHER-CT

> Memori proyek lintas sesi. Jaga maksimal ~60 baris. Ringkas entri lama, jangan ditumpuk.

- **Version:** v0.0.01 (Alpha MVP)
- **Phase:** Fase 5–6 (3D + Backend + UI Pod/Craftsman selesai -> Playtest Studio & UI Shard)
- **Last Updated:** 2026-12-09
- **Plan:** `docs/plan_game.md` (v0.0.02 revisi — Natural Adventure World / HxH Greed Island)

## Keputusan Terbuka
- [x] Platform MVP: **PC + Mobile** (dikunci)
- [x] Slot CT aktif: **3** (`Config.CTSlots = 3`, dikunci)
- [x] Arah Tema Visual: **Natural Adventure World ala HxH / Greed Island** + UI **Clean Card Binder** (ID kontrak kode tetap dikunci)
- [ ] Biaya Beacon (`Config.Beacon.CredsCost` = 50) dan skala durasi 5-15 detik (linear per rarity tertinggi di Haul) — tunggu playtest
- [x] Beacon batal saat kena damage/mati: **ya, Creds hangus** (`Config.Beacon.CancelOnDamage`, default dipakai)
- [ ] Aether bisa dibeli Robux? (Creds: tidak)

## In Progress
- [ ] Gate A, Fase 3 & Fase 4 Playtest di Roblox Studio via Rojo
- [ ] Playtest Fase 5 & 6 di Studio (UI Install Pod & Craftsman) + UI Equip Shard

## Completed
- [x] Blueprint `docs/plan_game.md` v0.0.02, `NAMING.md`, `CONTRACTS.md`, SOP `.agents/`, `ProfileStore` + `DataService.luau`
- [x] Fase 1 (1/3–3/3): `ItemTypes`, `Enums`, 3 Database MVP (`SCRAP`–`ANOMALY`), `ItemFactory`, `InventoryService` atomic satu pintu, `ProfileController`, `ItemCatalog`, & `InventoryUIController`
- [x] Fase 2 (1/3–3/3 + 2.4 + MOBA Analog HUD): `CombatService` + `SkillRunner` (3 CT MVP + `Duststorm`), `InputController` + `SkillHUDController` (MOBA Hold-and-Drag Virtual Analog Touch+Mouse, Cancel `[X]`, Auto-Target Quick-Cast, & PC `1/2/3`), `CombatVFXController`, & `AimPreviewController`
- [x] Fase 3 (1/2–2/2): `WorldBuilderService` + `MobPrefabBuilder` (3 Zona MVP & 3 prefab mob), `ZoneService`, `MobService` AI spawner, `DropService` (weighted Rarity + Pity + Creds), & `ZoneDropUIController`
- [x] Theme Pivot (1/2 & 2/2): restyle kode/flavour/UI ke **Clean HxH Adventure / Card Binder** + rombak 3D `WorldBuilderService` (Hunter Town, Grassland/Forest, Rocky Canyon Ruins, natural outdoor lighting) & `MobPrefabBuilder` (*Forest Beast*, *Canyon Bandit*, *Ruin Guardian*)
- [x] Fase 4 (1/4–4/4): `LootBeaconPrefabBuilder` (`LootCrate`, `BeaconStone`, `BeaconPillar`, `BeaconRing`); `HaulService` (Haul->`LootCrate` atomic, combat-log 15s, `ClaimCrateItem`); `BeaconService` (`ActivateBeacon`/`BeaconState`, interupsi damage, teleport Citadel); `BeaconUIController` + `LootCrateUIController`; `BeaconVFXController` (`agent-anim`: marker `BeaconRaise`, `BeaconStone` terangkat, `BeaconRing` berputar, `BeaconPillar` cahaya emas/putih tinggi ke langit, kilatan terbang sukses & pecah berantakan saat batal)
- [x] Studio Dev Terminal (`agent-coder`): `DevCommandService` + `DevTerminalController` khusus `RunService:IsStudio()` (toggle `F2` / `[DEV]`, Quick Buttons, Remote `DevCommand` satu pintu lewat Service resmi: `help`, `give`, `creds`, `tp`, `spawnmob`, `heal`, `corrupt`, `clearhaul`)
- [x] Fase 5 & 6 (3D Models — `agent-3d`): `CitadelPrefabBuilder.luau` (3 unit `InstallPod` `pod_01`–`pod_03` bergaya Altar Batu & Buku Kartu Kuno Greed Island patuh `CONTRACTS.md` §3 + `NPCTechnician` Hunter Craftsman/Appraiser di toko Citadel), `ShardPrefabBuilder.luau` (`ShardModel` `shard_garuda_01` sayap aura emas-angin `AERO+LUX` dengan `ShardAnchor` & helper `BackAttach` patuh `CONTRACTS.md` §6), ditempatkan di `WorldBuilderService`
- [x] Fase 5 & 6 (Backend — `agent-coder`): `PodService.luau` (`InstallCT`/`UninstallCT`, validasi Citadel + jarak `InstallPod`, 1 pemain/pedestal, `Integrity > 0`, `PodState`), `RepairService.luau` (`RepairItem` bayar `Creds` pulihkan Integrity 100%, `SellScrap` jadi `Creds` di `NPCTechnician`), & `Shard` Prototipe (`EquipShard`, `ShardModel` di punggung, pasif +WalkSpeed & CDR `AERO`)
- [x] Fase 5 & 6 (Client UI — `agent-coder`): `PodUIController` (Card Binder Greed Island 2 halaman: slot `1..Config.CTSlots`, kartu CT Inventory + bar Integrity, blokir `Corrupted`, `InstallCT`/`UninstallCT`, progres ritual `PodState`) & `CraftsmanUIController` (`NPCTechnician`: filter ALL/NEEDS REPAIR/SCRAP, bar Integrity, `RepairItem` biaya Creds, `SellScrap` per item & SELL ALL)

## Asset IDs
- Semua key `Models`, `Sounds` (termasuk `DropCommon`, `DropRare`, `ZoneEnter`), `Animations`, dan `VFX` terdaftar di `src/shared/AssetRegistry.luau` (placeholder `rbxassetid://0`, fallback prosedural aktif).

## Known Bugs / Tech Debt
- Combat-log saat server shutdown dilewati via flag `BindToClose` + `ProfileStore.IsClosing` (urutan callback BindToClose tidak dijamin — cek saat playtest).

## Session Log (simpan 5 terakhir)
- 2026-12-09: selesai Fase 4 (3/4) — `BeaconUIController` (HUD Extract Beacon, biaya Creds, progress bar countdown `BeaconState`, peringatan merah interupsi damage/combat) & `LootCrateUIController` (popup Loot Crate gaya Clean HxH Card Binder dengan warna Rarity + klaim cepat `ClaimCrateItem`), hapus auto-claim sementara pada `ProximityPrompt` crate.
- 2026-12-09: selesai Studio Dev Terminal (`agent-coder`) — `DevCommandService` + `DevTerminalController` (`RunService:IsStudio()` only, `F2` & `[DEV]`, Quick Buttons, Remote `DevCommand` lewat Service resmi).
- 2026-12-09: selesai Fase 5 & 6 (3D Models HxH Style — `agent-3d`) — `CitadelPrefabBuilder.luau` (3 unit `InstallPod` `pod_01`–`pod_03` Altar Batu & Card Binder Pedestal di alun-alun Citadel + `NPCTechnician` Hunter Craftsman di toko Gear & Appraisal), `ShardPrefabBuilder.luau` (`ShardModel` `shard_garuda_01` sayap aura `AERO+LUX` dengan `ShardAnchor` + helper `BackAttach`), integrasi di `WorldBuilderService.luau`.
- 2026-12-09: selesai Fase 5 & 6 (Backend — `agent-coder`) — `PodService.luau` (`InstallCT`/`UninstallCT`, 1 pemain/pedestal, `PodState`), `RepairService.luau` (`RepairItem`, `SellScrap` di `NPCTechnician`, `CONTRACTS.md`), & `Shard` Prototipe (`EquipShard`, `ShardModel` punggung, pasif +WalkSpeed & CDR `AERO`).
- 2026-12-09: selesai Fase 4 (4/4 — `agent-anim`) — `BeaconVFXController.luau` (`--!strict`) untuk `BeaconState`: sekuens `BeaconStone` pinggang->terangkat pada marker `BeaconRaise`, `BeaconRing` lingkaran mantra/angin berputar di tanah, `BeaconPillar` emas-putih menjulang ke langit terlihat jauh di `Contested Zone`, efek kilatan terbang ke langit ala Spell *Return* saat sukses & pecah berantakan saat batal diserang.

- 2026-12-09: selesai Fase 5 & 6 (Client UI HxH — `agent-coder`) — `PodUIController.luau` (Card Binder Install/Uninstall CT, blokir Corrupted, ritual `PodState`) & `CraftsmanUIController.luau` (Repair pakai Creds, Sell SCRAP per item/semua), terdaftar di `Main.client.luau`.
