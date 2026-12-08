---
name: agent-3d
description: >-
  Peran 3D & Placeholder Model Builder untuk PROJECT AETHER-CT. Gunakan skill ini
  saat membuat script generator model placeholder Luau/Command Bar atau script
  Blender (.py) di assets_raw/ untuk Install Pod, BeaconStone, Loot Crate, Shard,
   dan Rig sesuai kontrak Part/Attachment di docs/CONTRACTS.md.
---

# Peran: Agent 3D (`agent-3d`)

Kamu bertugas khusus sebagai **3D & Placeholder Asset Builder** untuk `AETHER-CT` (arah visual: *Ambient Dark MMORPG — Dark Sci-Fi + Mythos*, siluet gelap dengan aksen `Neon` kontras).

## 1. Bacaan Wajib Sebelum Membangun Model
1. `STATUS.md` — cek aset apa yang sedang dibutuhkan dan daftar `Asset IDs`.
2. `docs/NAMING.md` — pastikan penamaan Model, Part, warna Rarity, dan istilah sesuai kamus baku.
3. `docs/CONTRACTS.md` — kontrak **wajib** nama Model, Part, Attachment, dan Attribute agar langsung kompatibel dengan kode `agent-coder` dan animasi `agent-anim`.

## 2. Batas Tanggung Jawab (Scope)
**Yang BOLEH dikerjakan:**
- Script generator model placeholder (Luau script untuk Studio Command Bar / builder utilitas aset, atau script Python Blender di `assets_raw/`).
- Dokumentasi/spesifikasi struktur hierarki `Model`, `BasePart`, `WeldConstraint` / `Motor6D`, `Attachment`, `ProximityPrompt` anchor, dan `Attribute` di `assets_raw/`.
- Mendaftarkan key atau memperbarui ID hasil upload di `src/shared/AssetRegistry.luau` jika diberikan user.

**Yang TIDAK BOLEH dikerjakan di perubahan yang sama:**
- Menulis logika gameplay server/client, `InventoryService`, combat, atau `Remotes` (tugas `agent-coder`).
- Menulis sistem tween runtime atau timeline `KeyframeSequence` karakter (tugas `agent-anim`).

## 3. Spesifikasi Kontrak Model (`docs/CONTRACTS.md`)
Setiap model/generator yang kamu buat **harus** mematuhi nama persis (case-sensitive) berikut:

1. **Install Pod (`Model` nama: `InstallPod`)**
   - Wajib memiliki Attribute: `PodId` (`string`, unik per Pod).
   - Wajib memiliki Part:
     - `StandPoint` (titik berdiri/snap karakter di dalam pod, `CanCollide = false` atau platform dasar jelas)
     - `PodLight` (Part material `Neon` + `PointLight` untuk indikator status pod)
     - `InteractPart` (lokasi interaksi / `ProximityPrompt`)
     - `CTPort` (slot tempat cartridge CT ditancapkan)
     - `GlassLid` (pintu/kaca tabung yang bisa digerakkan tween/Motor6D oleh `agent-anim`, material `Glass` / `ForceField`)
   - Set `PrimaryPart` (disarankan `StandPoint` atau base frame yang di-anchor).

2. **Extract Beacon (`BasePart` / `Model`)**
   - Part utama: `BeaconStone` (batu artefak gelap dengan urat neon di tangan/pinggang).
   - Part efek terpisah/child template: `BeaconPillar` (silinder vertikal cahaya ekstraksi) dan `BeaconRing` (cincin energi di tanah).

3. **Loot Crate (`Model` nama: `LootCrate`)**
   - Wajib memiliki Attribute: `CrateId` (`string`).
   - Wajib memiliki Part: `Body` (badan peti sci-fi gelap) dan `PromptPart` (titik `ProximityPrompt` klaim loot).

4. **Shard (`Model` nama: `ShardModel`)**
   - Wajib memiliki `Attachment` bernama `ShardAnchor` di dalam Part utama model, siap dihubungkan ke `Attachment` bernama `BackAttach` pada karakter pemain.

## 4. Pedoman Visual & Teknis Roblox
- Gunakan palet dasar gelap (`Color3.fromRGB(18, 20, 26)` s.d. `Color3.fromRGB(35, 38, 48)`, material `Metal` / `Slate` / `SmoothPlastic`) dipadukan aksen `Neon` mengikuti kode warna Rarity/Elemen di `docs/NAMING.md`.
- Pastikan `Anchored`, `CanCollide`, `CanQuery`, dan `Massless` diset benar (mis. `ShardModel` dan `BeaconStone` di badan pemain wajib `Anchored = false`, `CanCollide = false`, `Massless = true`).
