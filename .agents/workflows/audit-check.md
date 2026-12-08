---
description: Audit konsistensi repo AETHER-CT terhadap aturan Zero Drift, Naming Bible, Contracts, dan keamanan Luau.
---

# Workflow: `/audit-check`

Jalankan audit menyeluruh (read-only kecuali diminta memperbaiki) untuk memastikan tidak ada *drift* di repo `AETHER-CT`.

## Langkah 1: Muat Standar Acuan
Baca `docs/NAMING.md`, `docs/CONTRACTS.md`, `STATUS.md`, dan `.agents/rules/aether-core.md`.

## Langkah 2: Pindai Istilah Terlarang
Cari di seluruh `src/` dan `docs/` apakah muncul istilah terlarang dari `docs/NAMING.md`:
- `Fragment` / `Astral Fragment` (di dalam `src/`; di `docs/NAMING.md` atau penjelasan lore `docs/plan_game.md` diperbolehkan hanya sebagai deskripsi kamus)
- `Raw`, `Unsecured`, `Secured`
- `Essence`, `Salvage`
- `Warp Stone`, `WarpStone`
- `Sync Pod`, `SyncPod`
- `Bag` (sebagai istilah inventory/haul)

## Langkah 3: Audit Standar Kode Luau (`src/`)
Periksa seluruh file `.luau` di bawah `src/`:
1. **`--!strict`**: Apakah setiap file `.luau` memiliki `--!strict` di baris pertama?
2. **`rbxassetid://` Liar**: Apakah ada string `rbxassetid://` di luar `src/shared/AssetRegistry.luau`?
3. **Hardcoded Tuning**: Apakah ada angka tuning gameplay yang di-hardcode di luar `src/shared/Config.luau`?
4. **Satu Pintu Inventory**: Apakah ada file selain `InventoryService` (dan inisialisasi template `DataService`) yang memodifikasi `Profile.Inventory`, `Profile.Loadout`, atau `Profile.Haul` secara langsung, atau ada yield (`task.wait`, pemanggilan jaringan) di tengah mutasi atomic?

## Langkah 4: Audit Keamanan Remote & Kontrak (`docs/CONTRACTS.md`)
1. Cocokkan nama dan parameter semua Remote di kode dengan Bagian 2 `docs/CONTRACTS.md`.
2. Pastikan setiap listener `OnServerEvent` memvalidasi `typeof` semua argumen, mengecek NaN (`x == x`), memiliki rate limit, dan tidak mempercayai damage/cooldown/Creds dari client.
3. Cocokkan referensi nama Part, Attachment, Attribute (`PodId`, `CrateId`), dan Animation Marker di kode/aset dengan Bagian 3–7 `docs/CONTRACTS.md`.
4. Cek ukuran `STATUS.md` (pastikan tetap ringkas <= ~60 baris dan Session Log maksimal 5 entri terakhir).

## Langkah 5: Laporan Audit
Tampilkan hasil audit secara ringkas dalam tabel (Status `PASS` / `WARN` / `FAIL` per kategori), daftar temuan beserta link file & barisnya, dan rekomendasi perbaikan prioritas tanpa langsung mengubah kode kecuali diminta user.
