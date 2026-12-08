---
description: Mulai pengerjaan fitur/task baru AETHER-CT secara terstruktur (Zero Drift, satu peran, kontrak jelas).
---

# Workflow: `/new-feature`

Jalankan prosedur ini setiap kali memulai task atau fitur baru di `AETHER-CT`.

## Langkah 1: Orientasi Konteks Wajib (Hanya 3 File Awal)
1. Baca `STATUS.md` untuk melihat fase saat ini, keputusan terbuka, dan task aktif.
2. Baca `docs/NAMING.md` untuk memastikan istilah yang akan dipakai sesuai kamus baku dan bebas istilah terlarang.
3. Baca `docs/CONTRACTS.md` untuk memeriksa ID item, signature Remote, nama Part/Attachment, Marker animasi, dan kunci `Config`/`AssetRegistry`.

## Langkah 2: Cek Blueprint Secara Selektif
1. Jangan membaca `docs/plan_game.md` secara penuh!
2. Baca Daftar Isi `docs/plan_game.md` (baris 1–42), lalu baca **hanya bagian yang relevan** dengan fitur yang diminta.
3. Pastikan fitur yang diminta berada di dalam **Scope MVP v0.0.01** (Bagian 14). Jika berada di luar MVP atau membutuhkan perubahan pada `docs/CONTRACTS.md`, **berhenti dan minta konfirmasi user** terlebih dahulu.

## Langkah 3: Kunci Satu Peran
1. Pilih **tepat satu peran** untuk perubahan ini (jangan mencampur peran dalam satu sesi/commit):
   - `agent-coder` -> baca `.agents/skills/agent-coder/SKILL.md`
   - `agent-3d` -> baca `.agents/skills/agent-3d/SKILL.md`
   - `agent-anim` -> baca `.agents/skills/agent-anim/SKILL.md`
2. Sebutkan peran yang dipilih dan rencana singkat file yang akan dibuat/diubah kepada user sebelum atau sambil mengeksekusi.

## Langkah 4: Eksekusi & Self-Check Keamanan
1. Kerjakan perubahan sesuai aturan `.agents/rules/aether-core.md`:
   - `--!strict` di baris pertama setiap file `.luau` + komentar kode Bahasa Inggris.
   - Server-authoritative (validasi tipe/range/NaN, jarak, kepemilikan, rate limit pada setiap Remote).
   - Mutasi item satu pintu lewat `InventoryService` berbasis `Uuid` secara atomic.
   - Semua `rbxassetid://` hanya ada di `src/shared/AssetRegistry.luau` (placeholder-first `rbxassetid://0`).
   - Semua angka tuning hanya di `src/shared/Config.luau`.
2. Cek tidak ada istilah terlarang dari `docs/NAMING.md` yang ikut tertulis.

## Langkah 5: Penutup Task
Sampaikan ringkasan perubahan dalam Bahasa Indonesia santai dan ingatkan user untuk menjalankan `/end-session` setelah selesai atau siap dites di Studio.
