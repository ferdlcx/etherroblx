---
description: Tutup sesi task AETHER-CT dengan memperbarui STATUS.md, memberi langkah tes Roblox Studio, dan saran git commit.
---

# Workflow: `/end-session`

Jalankan prosedur ini di akhir setiap task/sesi agar memori proyek lintas sesi tetap terjaga dan siap di-commit.

## Langkah 1: Tinjau Perubahan Sesi Ini
1. Jalankan pemeriksaan status Git (`git status` dan `git diff --stat`) untuk mendata semua file yang baru dibuat, diubah, atau dihapus pada sesi ini.
2. Pastikan tidak ada file sementara yang tidak sengaja tertinggal dan tidak ada pelanggaran istilah `docs/NAMING.md`.

## Langkah 2: Perbarui `STATUS.md` (Jaga Maksimal ~60 Baris)
Baca `STATUS.md` lalu perbarui dengan aturan berikut:
1. **`Last Updated`**: isi dengan tanggal hari ini (`YYYY-MM-DD`).
2. **`Phase` / `In Progress` / `Completed`**: pindahkan task yang sudah tuntas ke `Completed` (ringkas entri lama bila terlalu panjang) dan perbarui sisa daftar `In Progress`.
3. **`Keputusan Terbuka` / `Asset IDs` / `Known Bugs`**: perbarui jika ada keputusan yang baru dikunci, ID aset baru di `AssetRegistry.luau`, atau bug/tech debt yang ditemukan di sesi ini.
4. **`Session Log`**: tambahkan 1 baris ringkas untuk sesi ini (`- YYYY-MM-DD: <ringkasan padat hasil sesi>`) dan **simpan maksimal 5 entri terakhir** (hapus/gabung entri paling lama jika lebih dari 5).
5. Pastikan total panjang `STATUS.md` tidak melebihi ~60 baris.

## Langkah 3: Berikan Panduan Tes di Roblox Studio
Tulis langkah verifikasi singkat dan praktis untuk dites user di Roblox Studio:
- Cara sinkronisasi Rojo (`rojo serve` -> Connect di Studio) bila menyentuh `src/` atau `default.project.json`.
- Apa yang harus dicek di Explorer, Output window, atau saat Play Solo / Local Server (2 Players).
- Jika sesi hanya mengubah dokumentasi/konfigurasi `.agents/`, sebutkan cukup verifikasi file/aturan tanpa perlu Play test di Studio.

## Langkah 4: Berikan Saran Git Commit
Berikan perintah `git add` dan `git commit -m "..."` (menggunakan format Conventional Commits singkat seperti `chore:`, `feat:`, `fix:`, `docs:`) yang siap disalin user. Jangan menjalankan `git commit` atau `git push` sendiri kecuali diminta eksplisit oleh user.
