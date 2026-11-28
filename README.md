# AETHER-CT — Panduan Setup Agentic

Panduan ini menjelaskan cara kerja repo: kenapa ada tiap file, bagaimana memori proyek dijaga, dan alur kerja harian.

## 1. Tujuan

Setiap chat/sesi baru dengan agent **mulai bersih**. Yang diingat proyek ada di **file**, bukan di riwayat chat. Kalau chat hilang atau diganti, agent tinggal membaca ulang file dan langsung nyambung.

## 2. Cara kerja memori (3 lapis)

| Lapis | File | Kapan dibaca | Isi |
|---|---|---|---|
| Selalu | `AGENTS.md` | Otomatis tiap sesi | Aturan global, daftar 3 file wajib |
| Selalu | `STATUS.md`, `docs/NAMING.md`, `docs/CONTRACTS.md` | Awal sesi | Posisi proyek, istilah baku, kontrak antar peran |
| Sesuai kebutuhan | `docs/plan_game.md` | Hanya bagian relevan | Desain lengkap (panjang, jangan dibaca penuh) |

Memori **ditulis ulang** hanya lewat `/end-session`, yang memperbarui `STATUS.md`. Isi percakapan tidak disalin ke file; hanya fakta ringkas.

## 3. Peta file

| Path | Fungsi |
|---|---|
| `AGENTS.md` | Penjaga konsistensi global (Zero Drift) |
| `STATUS.md` | Memori lintas sesi: fase, task, keputusan terbuka, bug, log 5 sesi terakhir |
| `default.project.json` | Konfigurasi Rojo ke Roblox Studio |
| `.agents/rules/aether-core.md` | Aturan teknis wajib (anti-cheat, atomic, naming) |
| `.agents/workflows/` | Slash command: `/new-feature`, `/audit-check`, `/end-session` |
| `.agents/skills/` | 3 peran: `agent-coder`, `agent-3d`, `agent-anim` |
| `docs/NAMING.md` | Kamus istilah + daftar istilah terlarang |
| `docs/CONTRACTS.md` | ID item, Remote, nama Part/Marker (jembatan antar peran) |
| `docs/plan_game.md` | Blueprint game v0.0.02 |
| `src/shared/` | `ItemTypes`, `Enums`, `Config` (nilai tuning), `AssetRegistry` (semua `rbxassetid`) |
| `src/server/` | `Main.server` (bootstrap), `Services/`, `Databases/` |
| `src/client/` | `Main.client` (bootstrap), `Controllers/` |
| `assets_raw/` | Script Blender / aset mentah (tidak disinkron Rojo) |

## 4. Alur satu sesi

1. Buka **chat baru** di Antigravity pada folder repo.
2. Tulis task kecil dan spesifik, contoh: `/new-feature Skill Flame: implementasi ct_flame_01 di SkillRunner`.
3. Agent membaca `STATUS.md`, `NAMING.md`, `CONTRACTS.md`, lalu bagian terkait di plan.
4. Agent memilih 1 peran, menulis kode/script, dan mengecek keamanan.
5. Jalankan `/end-session`: `STATUS.md` diperbarui, agent memberi langkah tes di Studio + saran commit.
6. Tes di Studio, lalu `git commit`.
7. Tiap akhir fase: jalankan `/audit-check`.

Satu sesi = satu task. Jangan menumpuk banyak task di satu chat; konteks yang panjang membuat agent lebih sering melenceng.

## 5. Tiga peran

| Peran | Dipakai untuk | Tidak untuk |
|---|---|---|
| `agent-coder` | Luau: Services, Databases, Remotes, UI/Input, combat, drop, Haul, Beacon, Pod | Model dan animasi |
| `agent-3d` | Script generator model placeholder (Install Pod, Beacon stone, Shard, Rig, Loot Crate) | Logika game |
| `agent-anim` | Tween Pod dan efek Beacon; nanti KeyframeSequence + marker | Logika server, model |

Satu perubahan = satu peran. Jembatan antar peran adalah `CONTRACTS.md`: nama Part, Attachment, dan Marker harus persis sama di kode, model, dan animasi.

## 6. Merawat memori

- `STATUS.md` maksimal sekitar 60 baris. Ringkas entri lama; Session Log simpan 5 terakhir.
- Keputusan desain baru: ubah dulu `docs/plan_game.md`, lalu `NAMING.md` / `CONTRACTS.md` bila istilah atau kontrak ikut berubah, baru kode.
- Perubahan kontrak wajib konfirmasi user dan dicatat di `CONTRACTS.md`.
- Ganti nama istilah: edit `NAMING.md`, perbarui daftar terlarang (juga di `aether-core.md`), lalu cari sisa istilah lama dengan `/audit-check`.
- Nilai tuning (biaya Beacon, slot CT, dll) hanya di `src/shared/Config.luau`.

## 7. Cara mulai (Fase 0)

1. `git init` lalu commit awal.
2. Install Rojo, jalankan `rojo serve`, sambungkan dari plugin Rojo di Studio.
3. Pastikan Workspace dan Lighting kamu tidak terhapus saat sync.
4. Pasang ProfileStore (cek dokumentasi dan versi terbaru) dan lengkapi `DataService`.
5. Set `aether-core.md` ke mode aktif "selalu" di menu Rules Antigravity.
6. Atur Lighting ambient dark dasar di Studio.

## 8. Catatan keterbatasan

Hal berikut belum diverifikasi langsung dan perlu dicek saat dipakai:
- Perilaku `$ignoreUnknownInstances` di Rojo pada project kamu.
- Pengaturan aktivasi rule di Antigravity (di luar menu Rules).
- Seberapa konsisten agent memilih skill dari `description`. Jika kurang tepat, sebut skill-nya langsung di prompt.
- Versi dan API ProfileStore terbaru.
