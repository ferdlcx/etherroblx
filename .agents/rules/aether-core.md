---
trigger: always_on
description: Aturan teknis wajib PROJECT AETHER-CT (Zero Drift, anti-cheat, atomic inventory, placeholder-first, naming bible).
---

# AETHER-CORE — Aturan Teknis Wajib (Zero Drift)

Aturan ini berlaku **selalu** di seluruh repo `AETHER-CT`. Setiap perubahan kode, model, animasi, maupun dokumen wajib mematuhi poin di bawah.

## 1. Standar Kode Luau & Bahasa
- Wajib diawali `--!strict` di baris pertama setiap file `.luau`. Definisikan tipe eksplisit untuk parameter fungsi, return value, dan tabel data (`src/shared/ItemTypes.luau`).
- Komentar di dalam kode menggunakan **Bahasa Inggris** yang ringkas.
- Komunikasi dan penjelasan ke user menggunakan **Bahasa Indonesia santai dan ringkas**.
- Semua nilai tuning (slot CT, biaya/durasi Beacon, durasi Loot Crate, kehilangan Integrity, dll.) wajib dibaca dari `src/shared/Config.luau` — dilarang hardcode angka tuning di service/controller.

## 2. Server-Authoritative & Anti-Cheat
- **Client hanya mengirim intent** (mis. `slotIndex`, `targetPosition`, `podId`, `crateId`, `itemUuid`) dan merender state/VFX/UI.
- **Server menghitung dan memvalidasi segalanya**: damage, cooldown, jarak interaksi (Pod / Loot Crate), biaya & durasi Extract Beacon, status Haul, perpindahan item, Creds, dan drop.
- Setiap `RemoteEvent` di `ReplicatedStorage.Remotes` (sesuai `docs/CONTRACTS.md`) wajib memiliki:
  1. Validasi tipe argumen (`typeof`), NaN check (`v == v`), dan batas panjang/range.
  2. Rate limit per pemain per remote.
  3. Validasi kepemilikan & jarak posisi server-side sebelum eksekusi.

## 3. Satu Pintu Inventory (Atomic & Berbasis Uuid)
- Semua mutasi item (tambah drop ke `Haul`, pindah `Haul` saat ekstraksi/mati ke `LootCrate`, klaim crate, equip `Rig`, install/uninstall `CT`, repair, lock, insure) **wajib melalui `InventoryService`**.
- Operasi pemindahan item harus **atomic** (hapus dari sumber dan tambah ke tujuan dalam satu transaksi sinkron di memori server sebelum `ProfileStore` auto-save; tidak boleh ada celah yield di tengah mutasi yang berisiko duplikasi item).
- Referensi item selalu memakai `Uuid` unik per instance (`ItemInstance.Uuid`), bukan `Id` template, untuk item yang dimiliki pemain.

## 4. Placeholder-First & AssetRegistry
- Jangan pernah menunda fitur karena menunggu model 3D, suara, atau animasi final.
- **Semua `rbxassetid://` wajib berada di `src/shared/AssetRegistry.luau`**. Dilarang menulis literal `rbxassetid://` di file lain.
- Gunakan `rbxassetid://0` sebagai placeholder awal, atau buat generator Part/Model prosedural sesuai nama kontrak di `docs/CONTRACTS.md`.

## 5. Pemisahan Tiga Peran & Kontrak
- **Satu perubahan = satu peran**:
  - `agent-coder`: logika Luau (`src/server`, `src/client`, `src/shared`), Remote, Services, Controllers, UI.
  - `agent-3d`: script generator model placeholder / pipeline Blender (`assets_raw/`) dengan struktur Part, Attachment, dan Attribute persis `docs/CONTRACTS.md`.
  - `agent-anim`: tween prosedural (Install Pod, Extract Beacon) dan KeyframeSequence beserta Animation Marker persis `docs/CONTRACTS.md`.
- Dilarang mengubah kontrak di `docs/CONTRACTS.md` (ID item, nama Remote, nama Part/Attachment, nama Marker) tanpa konfirmasi user terlebih dahulu.

## 6. Istilah Baku & Daftar Istilah TERLARANG
Selalu gunakan istilah baku dari `docs/NAMING.md` (`Rig`, `CT`, `Shard`, `Creds`, `Aether`, `Haul`, `Extract Beacon`, `Loot Crate`, `Install Pod`, `Install`/`Uninstall`, `Integrity`, `Corrupted`, `Shatter`, `Nano-Kit`, `Core-Lock`, `Insured`, `Locked`, `MISSION_BOUND`).

**DILARANG KERAS** memunculkan istilah berikut di kode, nama variabel/fungsi, Remote, UI, maupun dokumen baru:
- `Fragment` / `Astral Fragment` (di kode; gunakan `Shard`)
- `Raw`
- `Unsecured`
- `Secured`
- `Essence`
- `Salvage`
- `Warp Stone` (gunakan `Extract Beacon` / `Beacon`)
- `Sync Pod` (gunakan `Install Pod` / `Pod`)
- `Bag` (gunakan `Inventory` atau `Haul` sesuai konteks)
