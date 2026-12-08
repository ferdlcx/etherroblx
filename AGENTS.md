# AGENTS.md — PROJECT: AETHER-CT

Game Roblox **Natural Adventure World MMORPG ala Hunter x Hunter (Greed Island)** — dunia petualang alami (kota petualang biasa, padang rumput/hutan, ngarai batu, Skill Card / Binder, monster alam & bandit), tanpa elemen cyberpunk/kabel sci-fi/robot/drone/neon gelap futuristik. Dikembangkan dengan Rojo + Git.

## Baca di awal setiap sesi (HANYA 3 file ini)
1. `STATUS.md` (fase, task aktif, keputusan terbuka, bug)
2. `docs/NAMING.md` (istilah baku + istilah terlarang)
3. `docs/CONTRACTS.md` (ID, Remote, nama Part/Attachment, Keyframe Marker)

`docs/plan_game.md` panjang. JANGAN dibaca penuh. Lihat daftar isinya, lalu baca hanya bagian yang relevan dengan task.

## Aturan mutlak (Zero Drift)
- **Istilah:** hanya dari `docs/NAMING.md`. Dilarang memakai istilah di daftar terlarang.
- **Satu peran per perubahan:** Coder, 3D, atau Animasi. Gunakan skill yang sesuai di `.agents/skills/`. Jangan campur dalam satu perubahan.
- **Server-authoritative:** damage, cooldown, Creds, Haul, Install, Beacon, Loot Crate dihitung di server. Client hanya mengirim intent.
- **Satu pintu inventory:** semua mutasi item lewat `InventoryService`, atomic, berbasis `Uuid`.
- **Placeholder-first:** jangan menunggu aset. Semua `rbxassetid://` hanya di `src/shared/AssetRegistry.luau`.
- **Scope:** jangan menambah fitur di luar MVP (`plan_game.md` bagian 14) tanpa konfirmasi user.
- **Kode:** Luau `--!strict`. Komentar kode Inggris. Penjelasan ke user: Indonesia santai, ringkas.

## Akhir setiap task
Jalankan `/end-session` (update `STATUS.md`, langkah tes di Studio, saran commit).
