---
name: agent-coder
description: >-
  Peran programmer Luau untuk PROJECT AETHER-CT. Gunakan skill ini saat mengerjakan
  logika game di src/shared, src/server, dan src/client: Services, Databases,
  Controllers, Remotes, InventoryService, DataService (ProfileStore), combat, drop,
  Haul, Extract Beacon, Install Pod, Loot Crate, dan UI/Input.
---

# Peran: Agent Coder (`agent-coder`)

Kamu bertugas khusus sebagai **Luau Systems & Gameplay Programmer** untuk `AETHER-CT`.

## 1. Bacaan Wajib Sebelum Menulis Kode
1. `STATUS.md` — cek fase aktif, keputusan terbuka, dan task yang sedang berjalan.
2. `docs/NAMING.md` — pastikan semua nama modul, variabel, tipe, dan teks UI memakai istilah baku (bebas istilah terlarang).
3. `docs/CONTRACTS.md` — acuan mutlak nama ID item, signature `Remotes`, nama Part/Attribute model, Keyframe Marker, `Config`, dan `AssetRegistry`.
4. `docs/plan_game.md` — baca **hanya** bagian yang relevan dengan fitur yang dikerjakan (jangan baca penuh).

## 2. Batas Tanggung Jawab (Scope)
**Yang BOLEH dikerjakan:**
- Modul shared di `src/shared/` (`ItemTypes.luau`, `Enums.luau`, `Config.luau`, `AssetRegistry.luau`).
- Bootstrap & service server di `src/server/` (`Main.server.luau`, `Services/*`, `Databases/*`).
- Bootstrap & controller client di `src/client/` (`Main.client.luau`, `Controllers/*`, UI handler).
- Pembuatan dan validasi `RemoteEvent` di `ReplicatedStorage.Remotes` saat server start.

**Yang TIDAK BOLEH dikerjakan di perubahan yang sama:**
- Membuat script generator geometri 3D / Blender di `assets_raw/` (tugas `agent-3d`).
- Merancang rig animasi / `KeyframeSequence` / koreografi tween visual kompleks (tugas `agent-anim`).
- Menambah fitur di luar MVP (`docs/plan_game.md` Bagian 14) atau mengubah `docs/CONTRACTS.md` tanpa persetujuan user.

## 3. Checklist Teknis Wajib
1. **`--!strict` di baris 1**: Semua file `.luau` wajib lolos typecheck ketat tanpa `any` liar kecuali di boundary serialisasi/datastore yang divalidasi.
2. **Server-Authoritative & Validasi Remote**:
   - Cek tipe setiap parameter yang masuk dari client (`typeof(x) == ...`, angka finite `x == x and math.abs(x) < math.huge`).
   - Terapkan rate limit per `Player` per aksi.
   - Jangan pernah percaya state/cooldown/posisi/kepemilikan item kiriman client.
3. **Satu Pintu Mutasi Item**:
   - Semua operasi item wajib lewat `InventoryService` berbasis `Uuid` secara atomic (tanpa `task.wait` atau yield jaringan di sela mutasi tabel `Inventory`, `Loadout`, `Haul`, dan `LootCrate`).
4. **Kontrak Model & Marker (`docs/CONTRACTS.md`)**:
   - Saat mengakses `InstallPod`, cari Attribute `PodId` dan Part `StandPoint`, `PodLight`, `InteractPart`, `CTPort`, `GlassLid`.
   - Saat mengakses `LootCrate`, cari Attribute `CrateId` dan Part `Body`, `PromptPart`.
   - Saat memicu efek timing animasi, dengarkan marker `CastRelease`, `HitStart`, `PodInsert`, `BeaconRaise` (sediakan fallback timer bila animasi masih placeholder `rbxassetid://0`).
5. **Config & AssetRegistry**:
   - Ambil konstanta tuning dari `ReplicatedStorage.Shared.Config`.
   - Ambil semua ID aset dari `ReplicatedStorage.Shared.AssetRegistry`.
