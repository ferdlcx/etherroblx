# CONTRACTS.md — Jembatan Coder <-> 3D <-> Animasi

Perubahan kontrak harus dikonfirmasi user, lalu dicatat di sini.

## 1. ID Item (snake_case)
`rig_<slot>_<rarity>_<nn>` mis. `rig_visor_proto_01`
`ct_<nama>_<nn>` mis. `ct_flame_01`, `ct_stone_wall_01`, `ct_gale_dash_01`
`shard_<nama>_<nn>` mis. `shard_garuda_01`

## 2. Remote (PascalCase, di ReplicatedStorage.Remotes, dibuat server saat start)
Client -> Server (intent saja):
- `UseSkill(slotIndex: number, targetPosition: Vector3)`
- `BasicAttack(targetDirection: Vector3)` (serangan melee dasar M1 combo 3-hit server-authoritative; validasi `Vector3` finite, rate limit & cooldown singkat per hit, hitbox cone depan karakter, hit ke-3 memberi sedikit `Knockback`)
- `Dodge(moveDirection: Vector3)` (evade/roll cepat ke arah gerak karakter; validasi `Vector3` finite, rate limit & cooldown, dorongan cepat bebas tembus dinding + **i-frame ~0.35 detik** di server terhadap damage & CC mob/PvP)
- `InstallCT(podId: string, itemUuid: string, slotIndex: number)`
- `UninstallCT(podId: string, slotIndex: number)`
- `ActivateBeacon()`
- `ClaimCrateItem(crateId: string, itemUuid: string)`
- `EquipRig(itemUuid: string)` (kirim `""` atau `Uuid` Rig yang sedang terpasang untuk unequip slot tersebut; bisa juga `EquipRig(itemUuid: string, targetSlot: string?)` untuk unequip per nama slot saat `itemUuid == ""`)
- `EquipShard(itemUuid: string)` (equip/toggle `Shard` dari Citadel Inventory; kirim `""` atau `Uuid` Shard yang sedang terpasang untuk unequip)
- `RepairItem(itemUuid: string)` (repair item di Citadel Inventory via `NPCTechnician` dengan membayar `Creds` untuk memulihkan `Integrity` ke 100%)
- `SellScrap(itemUuid: string?)` (jual 1 item `SCRAP` tertentu atau semua `SCRAP` eligible di Citadel Inventory via `NPCTechnician` menjadi `Creds`)
- `RequestProfileSync()` (meminta snapshot profile terbaru milik pemanggil)

Server -> Client (render saja):
- `ProfileSync(snapshot: ProfileSnapshot)` (sinkronisasi state `Inventory`, `Items`, `Haul`, `Loadout`, `Creds` ke pemilik profile)
- `ApplyStatus(statusName, duration)`
- `ReplicateSkillVFX(payload: SkillVFXPayload)` (replikasi visual eksekusi CT, M1 `BasicAttack`, `Dodge`, & reaksi elemen dari server ke client; payload berisi `Kind`, `SkillId`, `Element`, `CasterUserId`, `Origin`, `TargetPosition`, `Direction`, `Radius`, `Duration`, `ProjectileSpeed`)
- `DropNotify(itemId, rarity, dropPosition: Vector3?)` (notifikasi item drop ke killer; argumen `itemId, rarity` wajib & kompatibel mundur, opsional `dropPosition` posisi mati mob)
- `MobDropVFX(payload: MobDropVFXPayload)` (broadcast posisi mati mob + ringkasan `Creds` & item drop ke client agar efek visual drop dunia dapat dirender di posisi mob mati)
- `BeaconState(playerId, state, secondsLeft)`
- `PodState(podId, state)`

Studio-Only Debug (`RunService:IsStudio()`, tidak dibuat di live server):
- `DevCommand(commandLine: string) -> (boolean, string)` (`RemoteFunction`: eksekusi perintah Dev Terminal lewat Service resmi & kembalikan status sukses/gagal + teks log ke client)

Semua Remote: validasi tipe/range + rate limit.

## 3. Model: Install Pod
Model `InstallPod`: Part `StandPoint`, `PodLight`, `InteractPart`, `CTPort`, `GlassLid`.
Attribute `PodId` (string, unik per Pod).

## 4. Model: Extract Beacon (efek)
Part `BeaconStone` (batu di tangan/pinggang), efek `BeaconPillar`, `BeaconRing`.

## 5. Model: Loot Crate
Model `LootCrate`: Part `Body`, `PromptPart`. Attribute `CrateId`.

## 6. Shard (di punggung)
Model `ShardModel`: Attachment `BackAttach` (di karakter), `ShardAnchor` (di model).

## 7. Keyframe / Animation Marker
`CastRelease`, `HitStart`, `PodInsert`, `BeaconRaise`.

## 8. Config (src/shared/Config.luau)
`CTSlots`, `Beacon.MinChannel/MaxChannel/CredsCost`, `LootCrate.DespawnSeconds`, `CombatLogSeconds`, `IntegrityLoss`, `MovementAirborneLimit`, `ComboWindow`.

## 9. AssetRegistry
Semua `rbxassetid://` hanya di `src/shared/AssetRegistry.luau`. Kunci mengikuti ID item atau nama efek.
