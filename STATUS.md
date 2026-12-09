# STATUS.md — PROJECT: AETHER-CT

> Memori proyek lintas sesi. Jaga maksimal ~60 baris. Ringkas entri lama, jangan ditumpuk.

- **Version:** v0.0.01 (Alpha MVP)
- **Phase:** Fase 5–6 selesai penuh (3D + Backend + UI + Anim/VFX -> Playtest Studio & UI Shard)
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
- [ ] Playtest Fase 5 & 6 di Studio (UI & Animasi Install Pod, Craftsman, Hover Shard) + UI Equip Shard

## Completed
- [x] Blueprint `docs/plan_game.md` v0.0.02, `NAMING.md`, `CONTRACTS.md`, SOP `.agents/`, `ProfileStore` + `DataService.luau`
- [x] Fase 1 (1/3–3/3): `ItemTypes`, `Enums`, 3 Database MVP (`SCRAP`–`ANOMALY`), `ItemFactory`, `InventoryService` atomic satu pintu, `ProfileController`, `ItemCatalog`, & `InventoryUIController`
- [x] Fase 2 (1/3–3/3 + 2.4 + MOBA Analog HUD): `CombatService` + `SkillRunner` (3 CT MVP + `Duststorm`), `InputController` + `SkillHUDController` (MOBA Hold-and-Drag Virtual Analog Touch+Mouse, Cancel `[X]`, Auto-Target Quick-Cast, & PC `1/2/3`), `CombatVFXController`, & `AimPreviewController`
- [x] Fase 3 (1/2–2/2): `WorldBuilderService` + `MobPrefabBuilder` (3 Zona MVP & 3 prefab mob), `ZoneService`, `MobService` AI spawner, `DropService` (weighted Rarity + Pity + Creds), & `ZoneDropUIController`
- [x] Theme Pivot (1/2 & 2/2): restyle kode/flavour/UI ke **Clean HxH Adventure / Card Binder** + rombak 3D `WorldBuilderService` (Hunter Town, Grassland/Forest, Rocky Canyon Ruins, natural outdoor lighting) & `MobPrefabBuilder` (*Forest Beast*, *Canyon Bandit*, *Ruin Guardian*)
- [x] Fase 4 (1/4–4/4): `LootBeaconPrefabBuilder` (`LootCrate`, `BeaconStone`, `BeaconPillar`, `BeaconRing`); `HaulService` (Haul->`LootCrate` atomic, combat-log 15s, `ClaimCrateItem`); `BeaconService` (`ActivateBeacon`/`BeaconState`, interupsi damage, teleport Citadel); `BeaconUIController` + `LootCrateUIController`; `BeaconVFXController` (`agent-anim`: marker `BeaconRaise`, `BeaconStone` terangkat, `BeaconRing` berputar, `BeaconPillar` emas/putih tinggi ke langit, kilatan terbang sukses & pecah saat batal)
- [x] Studio Dev Terminal (`agent-coder`): `DevCommandService` + `DevTerminalController` khusus `RunService:IsStudio()` (toggle `F2` / `[DEV]`, Quick Buttons, Remote `DevCommand` satu pintu lewat Service resmi)
- [x] Fase 5 & 6 (3D Models — `agent-3d`): `CitadelPrefabBuilder.luau` (3 unit `InstallPod` `pod_01`–`pod_03` Altar Batu & Buku Kartu Kuno Greed Island patuh `CONTRACTS.md` §3 + `NPCTechnician` Hunter Craftsman), `ShardPrefabBuilder.luau` (`ShardModel` `shard_garuda_01` sayap aura `AERO+LUX` dengan `ShardAnchor` & `BackAttach` patuh `CONTRACTS.md` §6), ditempatkan di `WorldBuilderService`
- [x] Fase 5 & 6 (Backend — `agent-coder`): `PodService.luau` (`InstallCT`/`UninstallCT`, validasi Citadel + jarak `InstallPod`, 1 pemain/pedestal, `Integrity > 0`, `PodState`), `RepairService.luau` (`RepairItem` bayar `Creds` pulihkan Integrity 100%, `SellScrap` jadi `Creds` di `NPCTechnician`), & `Shard` Prototipe (`EquipShard`, `ShardModel` di punggung, pasif +WalkSpeed & CDR `AERO`)
- [x] Fase 5 & 6 (Client UI — `agent-coder`): `PodUIController` (Card Binder Greed Island 2 halaman: slot `1..Config.CTSlots`, kartu CT Inventory + bar Integrity, blokir `Corrupted`, `InstallCT`/`UninstallCT`, progres ritual `PodState` + cinematic peek) & `CraftsmanUIController` (`NPCTechnician`: filter ALL/NEEDS REPAIR/SCRAP, bar Integrity, `RepairItem` biaya Creds, `SellScrap` per item & SELL ALL)
- [x] Fase 5 & 6 (Animasi & VFX — `agent-anim`): `PodVFXController` (`PodState`, kamera sinematik menghadap pedestal pemain, tween kubah cahaya `GlassLid`, kartu CT 3D masuk ke `CTPort` pada marker `PodInsert`, `PodLight` menyala sesuai warna elemen kartu CT) & `ShardAnimController` (hovering responsif gerak + kepakan sayap aura halus & rotasi halo `ShardModel` di `BackAttach`)

## Asset IDs
- Semua key `Models`, `Sounds` (termasuk `PodInstall`, `DropCommon`, `DropRare`, `ZoneEnter`), `Animations` (termasuk `ExtractBeacon`, `PodInstall`), dan `VFX` terdaftar di `src/shared/AssetRegistry.luau` (placeholder `rbxassetid://0`, fallback prosedural aktif).

## Known Bugs / Tech Debt
- Combat-log saat server shutdown dilewati via flag `BindToClose` + `ProfileStore.IsClosing` (urutan callback BindToClose tidak dijamin — cek saat playtest).

## Session Log (simpan 5 terakhir)
- 2026-12-09: selesai Fase 5 & 6 (3D Models HxH Style — `agent-3d`) — `CitadelPrefabBuilder.luau` (3 unit `InstallPod` `pod_01`–`pod_03` Altar Batu & Card Binder Pedestal + `NPCTechnician` Hunter Craftsman), `ShardPrefabBuilder.luau` (`ShardModel` `shard_garuda_01` sayap aura `AERO+LUX` dengan `ShardAnchor` + `BackAttach`), integrasi di `WorldBuilderService.luau`.
- 2026-12-09: selesai Fase 5 & 6 (Backend — `agent-coder`) — `PodService.luau` (`InstallCT`/`UninstallCT`, 1 pemain/pedestal, `PodState`), `RepairService.luau` (`RepairItem`, `SellScrap` di `NPCTechnician`), & `Shard` Prototipe (`EquipShard`, `ShardModel` punggung, pasif +WalkSpeed & CDR `AERO`).
- 2026-12-09: selesai Fase 4 (4/4 — `agent-anim`) — `BeaconVFXController.luau` (`--!strict`) untuk `BeaconState`: sekuens `BeaconStone` pada marker `BeaconRaise`, `BeaconRing` berputar, `BeaconPillar` emas-putih tinggi ke langit, kilatan Spell *Return* sukses & pecah saat batal.
- 2026-12-09: selesai Fase 5 & 6 (Client UI HxH — `agent-coder`) — `PodUIController.luau` (Card Binder Install/Uninstall CT, blokir Corrupted, ritual `PodState`) & `CraftsmanUIController.luau` (Repair pakai Creds, Sell SCRAP per item/semua), terdaftar di `Main.client.luau`.
- 2026-12-09: selesai Fase 5 & 6 (Animasi & VFX — `agent-anim`) — `PodVFXController.luau` (`PodState`: kamera sinematik pedestal, tween dome `GlassLid`, kartu CT 3D masuk ke `CTPort` pada marker `PodInsert`, `PodLight` menyala sesuai elemen CT, + cinematic peek UI) & `ShardAnimController.luau` (hovering & kepakan aura halus `ShardModel` di `BackAttach`).
