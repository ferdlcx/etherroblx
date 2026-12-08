# PROJECT: AETHER-CT — Game Plan v0.0.02 (Revisi)

> Game Roblox **Natural Adventure World MMORPG ala Hunter x Hunter (Greed Island)** — dunia petualang alami berbasis **koleksi Skill Card & perlengkapan Hunter** serta **extraction PvP (nyolong loot)**.
> Dokumen ini = Game Design Blueprint + Naming Bible + Zone System + Technical Plan + Roadmap.
> Bahasa dokumen: Indonesia santai. **Semua istilah kontrak kode, folder, dan variabel pakai Bahasa Inggris baku (Bagian 3) dan TIDAK boleh diubah ID-nya.**

**Changelog revisi ini**
- Extraction + stealing jadi **inti game** (masuk MVP).
- **Extract Beacon** = batu yang selalu dibawa, bayar Creds, call 5-15 detik dramatis.
- Status **Raw/Secured dibuang**. Diganti konsep **Haul** (loot trip ini) yang tidak terlihat sebagai status item.
- **Essence & Salvage dibuang** (terlalu kompleks).
- **Insurance** dibayar Creds, tidak bisa dibeli Robux.
- Fitur baru: **Install Pod** (pedestal/altar binder tempat CT / Skill Card harus di-install di Citadel).
- Arah visual (Theme Pivot): **Natural Adventure World ala HxH / Greed Island** (kota petualang biasa, padang rumput/hutan, ngarai batu, Card Binder, monster alam & bandit — tanpa cyberpunk, kabel sci-fi, robot/drone, atau neon gelap futuristik).

---

## Daftar Isi

1. Visi & Pilar Desain
2. Core Loop
3. Naming Bible v1.1
4. Sistem Item
5. Rarity & Drop
6. Elemen, Combat Tag & Reaksi Combo
7. Mitologi (Manifest) & Resonance
8. Sistem Zona, Extraction & PvP Drop
9. Install Pod (Instalasi CT)
10. Ekonomi, Integrity & Sink
11. Retention & Psikologi Pemain
12. Arsitektur Teknis (Roblox / Luau)
13. Anti-Cheat & Keamanan Ekonomi
14. Scope MVP v0.0.01
15. Roadmap
16. Keputusan Desain
17. Risiko & Mitigasi
18. Arah Visual, Audio & Asset Pipeline
19. Backlog v0.0.02+
20. Checklist Kesiapan Alpha

---

## 1. Visi & Pilar Desain

**Elevator pitch:** Dunia petualang alami ala *Hunter x Hunter (Greed Island)* — mulai dari kota batu petualang yang hangat (*The Citadel*), padang rumput dan hutan belantara (*Frontier Sector*), hingga ngarai batu terjal tempat monster alam dan bandit berkeliaran (*Contested Zone*). Pemain mengumpulkan *Rig* (perlengkapan Hunter biasa), *CT* (*Skill Card* ala Greed Island yang harus dipasang ke slot aktif lewat *Install Pod* di kota), dan *Shard* (relik aura melayang di punggung). Keluar dari Citadel untuk berburu, lalu **pulang dengan Extract Beacon** sebelum pemburu lain merampas hasil buruanmu (*Haul*).

> **Catatan Kontrak Kode:** Seluruh ID kontrak backend (`Rig`, `CT`, `Shard`, `Creds`, `Haul`, `InstallPod`, `Extract Beacon`, `Loot Crate`, ID item `ct_flame_01`, rarity `CYBER`/`OVERCLOCK`, dst.) **tetap dipertahankan** demi kompatibilitas sistem, tetapi seluruh *Display Name*, deskripsi, dunia 3D, dan UI memakai tema **Natural Adventure World / Card Binder** (tanpa cyberpunk, kabel sci-fi, robot/drone, atau neon gelap futuristik).

| Pilar | Arti |
|---|---|
| **Collect** | Kartu skill & gear Hunter terlihat rapi di Binder, bisa dikoleksi dan dipamerkan. Ratusan item, slot terbatas. |
| **Build** | Build ditentukan kombinasi Rig (perlengkapan Hunter) + CT (Skill Card) + Shard (relik punggung). |
| **Risk vs Reward** | Makin jauh dari Citadel, makin besar drop, makin besar risiko dirampok pemburu lain. |
| **Tension** | Momen memanggil Beacon (5-15 detik) di tengah ngarai adalah klimaks tiap trip. |
| **Flex** | Item langka harus *terlihat* (aura elemen alami, Shard melayang, notifikasi kartu langka). |
| **Fair Economy** | Sink jelas, anti-dupe ketat, tidak ada kehilangan yang terasa curang. |

**Referensi:** Hunter x Hunter: Greed Island (dunia petualang alami, Skill Card & Card Binder), Tarkov/Deadzone (ketegangan extraction), Grow a Garden / Steal-style Roblox hits (nyolong = viral), action-adventure RPG fantasi alami.

---

## 2. Core Loop

```
Keluar Citadel -> Grind mob/boss -> Dapat loot (Haul)
        ^                                  |
        |                                  v
  Install CT di Pod  <-- Repair <-- Pulang: Beacon (5-15 detik) atau jalan kaki
        ^                                  |
        +------ Equip / Build baru <-------+
Mati di Contested/Deadzone = Haul jatuh jadi Loot Crate (bisa dijarah)
```

- **Menit-ke-menit:** bunuh mob -> drop -> combo reaksi -> boss.
- **Per trip:** makin banyak Haul, makin tegang saat pulang. Panggil Beacon dan semua orang di sekitar bisa melihat.
- **Jam-ke-jam:** farming -> install CT baru -> mengejar Shard.

---

## 3. Naming Bible v1.1 (KUNCI)

Aturan: UI, tooltip, variabel, folder Studio, NPC, spreadsheet **semua pakai istilah ini**.

### 3.1 Tiga Pilar Item

| Kode | Nama Lengkap | Tier | Fungsi |
|---|---|---|---|
| `Rig` | Tactical Equipment | Bawah | Gear fisik (Visor, Mask, Cuff, Pauldron). Stat dasar + 1 skill dasar. |
| `CT` | Data-Cartridge | Tengah | Kaset skill. **Harus di-Install lewat Pod.** |
| `Shard` | Astral Fragment | Atas | Melayang di punggung. Passive Aura + Manifest. |

> "Fragment" / "Astral Fragment" tidak dipakai di kode. Pakai `Shard`.

### 3.2 Mata Uang, Material & Status

| Istilah | Fungsi |
|---|---|
| **Creds** | Mata uang dari mob & quest. Untuk Beacon, Repair, Insurance, Teleport. **Tidak bisa dibeli Robux.** |
| **Aether** | Mata uang perdagangan antar pemain (v0.0.02, status Robux masih open). |
| **Nano-Kit** | Konsumabel repair item Corrupted. Dibeli pakai Creds. |
| **Core-Lock** | Stabilizer pencegah Shatter saat Limit Break (v0.0.03). |
| **Integrity** | Bar ketahanan item (100% -> 0%). |
| **Corrupted** | Item di Integrity 0%: tidak bisa dipakai sampai direpair. |
| **Shatter** | Item hancur permanen (hanya dari Limit Break gagal). |
| **Haul** | Daftar loot yang didapat sejak terakhir keluar dari Citadel. Ini yang jatuh saat mati. Bukan status item, hanya catatan server. |
| **Extract Beacon** | Batu yang selalu dibawa. Aktifkan (5-15 detik) untuk teleport ke Citadel. |
| **Loot Crate** | Peti berisi Haul yang jatuh saat pemain mati. |
| **Install Pod** | Tabung di Citadel untuk Install / Uninstall CT. |
| **Install** | Memasang CT ke slot aktif lewat Pod. |
| **Insured** | Item ber-asuransi (Deadzone, v0.0.02). |
| **Locked** | Item dikunci pemain agar tidak ikut drop. |
| **MISSION_BOUND** | Item quest: tidak bisa trade, hancur, atau drop. |
| **Rogue** | Status pembunuh di zona drop (v0.0.02). |

> **Dihapus:** Essence, Salvage, Raw, Unsecured, Secured. Jangan dipakai di kode atau UI.

### 3.3 Kode Elemen

| Kode | Arti | Sub-Elemen |
|---|---|---|
| `PYRO` | Api | Flame, Lava, Magma Core, Eternal Blaze |
| `HYDRO` | Air | Tide, Acid, Crimson |
| `TERRA` | Tanah | Stone, Quake, Bastion |
| `AERO` | Angin | Gale, Zephyr, Vacuum |
| `VOLT` | Listrik | Spark, Plasma, EMP |
| `DAEMON` | Demon (Exotic) | Hellfire, Curse, Soul-Rend |
| `OSSIS` | Tulang (Exotic) | Marrow Spike, Rib-Cage, Reaper |
| `FERAL` | Animal (Exotic) | Claw, Beast-Shift, Apex Roar |
| `GRAV` | Gravitasi (Exotic) | Crush, Zero-G, Singularity |
| `LUX` | Cahaya (Exotic) | Prism, Flashbang, Solar Beam |
| `UMBRA` | Gelap (Exotic) | Shadow-Step, Void, Nightmare |

### 3.4 Combat Tag

- **Delivery:** `AIM`, `PROJ`, `AOE`, `MELEE`
- **Support:** `BUFF`, `DEBUFF`, `HEAL` (tag, bukan elemen)
- **CC:** `Slow`, `Knockback`, `Launch`, `Levitate`, `Concuss`, `Deafen`, `Stun`

---

## 4. Sistem Item

### 4.1 Rig
- Slot MVP: Visor, Mask, Cuff, Pauldron. Equip lewat inventory biasa.
- Sumber: mob, chest, quest.
- Hemat 3D: 6-8 bentuk dasar; bedakan tier lewat warna neon, material, partikel.

### 4.2 CT
- Sumber: mini-boss, dungeon, chest tinggi.
- **Harus di-Install di Pod** (Bagian 9). 3-4 slot aktif.
- Punya sub-stat roll (mis. `Cooldown -12%`, `Size +15%`).
- Overclock: damage +20%, boros Integrity.

### 4.3 Shard
- Sumber: World Boss / Raid (Deadzone). MVP: 1 Shard prototipe.
- Passive Aura + Awakening Gauge untuk Manifest.

### 4.4 Skema Data

**Item instance:**

| Field | Tipe | Keterangan |
|---|---|---|
| `Uuid` | string | Dibuat server. Kunci anti-dupe. |
| `Id` | string | ID definisi (mis. `ct_flame_01`) |
| `Pillar` | enum | `Rig` / `CT` / `Shard` |
| `Rarity` | enum | `SCRAP` ... `ANOMALY` |
| `Element` | enum | Kode elemen |
| `SubStats` | table | Hasil roll |
| `Level` | number | +0 ... +10 |
| `Integrity` | number | 0-100 |
| `Insured` | bool | Deadzone (v0.0.02) |
| `Locked` | bool | Dikunci pemain |
| `MissionBound` | bool | Item quest |
| `CreatedAt` | number | Timestamp |

**Profile pemain (terpisah dari item):**

| Field | Keterangan |
|---|---|
| `Inventory` | Daftar item (UUID) |
| `Loadout` | `{ Rig = {...}, CT = {uuid x3-4}, Shard = uuid }` |
| `Haul` | Daftar UUID loot trip ini. Dikosongkan saat tiba di Citadel. |
| `Creds` | Saldo |
| `PityCounters` | Counter pity per boss |

```lua
-- ReplicatedStorage/Shared/ItemTypes.lua
export type ItemInstance = {
	Uuid: string,
	Id: string,
	Pillar: "Rig" | "CT" | "Shard",
	Rarity: "SCRAP" | "PROTO" | "CYBER" | "OVERCLOCK" | "OMEGA" | "MYTHOS" | "ETERNAL" | "ANOMALY",
	Element: string,
	SubStats: { [string]: number },
	Level: number,
	Integrity: number,
	Insured: boolean,
	Locked: boolean,
	MissionBound: boolean,
	CreatedAt: number,
}
```

---

## 5. Rarity & Drop

| Tier Lama | Nama Baku | Warna Hex | Drop Rate (patokan) | Fungsi |
|---|---|---|---|---|
| F | **SCRAP** | `#8A8A8A` | 50% | Barang awal, dijual ke NPC jadi Creds |
| D | **PROTO** | `#39FF14` | 25% | Standar quest Frontier |
| C | **CYBER** | `#00D4FF` | 15% | Standar Contested Zone |
| B | **OVERCLOCK** | `#A020F0` | 6.5% | VFX mulai menyala |
| A | **OMEGA** | `#FFD700` | 2.5% | Standar kompetitif |
| S | **MYTHOS** | `#FF1E42` | 0.8% | Exotic & gear boss langka |
| SS | **ETERNAL** | Gradasi hologram | 0.19% | Shard Dewa |
| SSS | **ANOMALY** | Hitam-putih glitch | 0.01% | Broadcast, puncak harga |

- Drop table berbobot per mob/boss/chest (ModuleScript).
- Bonus drop zona: Frontier 1x, Contested 1.5x, Deadzone 2.5x-3x.
- **Pity Counter** terlihat di UI (mis. `Defeat Boss 0/50 for Guaranteed OMEGA+`).
- Drop rate adalah patokan; angka final lewat spreadsheet + playtest.

---

## 6. Elemen, Combat Tag & Reaksi Combo

**Jalur:** Elemental (PYRO, HYDRO, TERRA, AERO, VOLT, bisa berevolusi) dan Exotic (langsung tier tinggi).

| Efek | Deskripsi |
|---|---|
| **Slow** | Gerak turun 30-60% |
| **Knockback** | Terpental ke belakang |
| **Launch** | Terlempar vertikal |
| **Levitate** | Melayang diam, tidak bisa dash |
| **Concuss** | Kamera goyang, layar blur, kontrol sedikit terganggu |
| **Deafen** | Audio musuh teredam + tinnitus |
| **Stun** | Tidak bisa aksi singkat |

> Concuss/Deafen dirender client; server hanya kirim status + durasi. Beri **cap durasi** dan **immunity window** supaya tidak chain-lock.

**Reaksi Combo** (Elemen A lalu B dalam 3 detik):

| Kombinasi | Reaksi | Efek |
|---|---|---|
| `TERRA + AERO` | **Duststorm** | Debu pekat: buta jarak pandang + Slow |
| `PYRO + HYDRO` | **Scald** | Uap panas: Defense turun |
| `HYDRO + VOLT` | **Overcharge** | Sengat + Stun singkat |
| `GRAV + TERRA` | **Meteor Drop** | Levitate lalu Launch |
| `LUX + UMBRA` | **Eclipse** | Concuss + Deafen 2.5 detik |

MVP: hanya **Duststorm**.

---

## 7. Mitologi (Manifest) & Resonance

Shard punya **Awakening Gauge**. Penuh = **Manifest** selama 15-20 detik.

| Shard | Elemen | Efek |
|---|---|---|
| **Garuda** | `AERO + LUX` | Sayap hologram, Flight bebas, proyektil bulu laser |
| **Phoenix** | `PYRO + LUX` | Rebirth 1x (30% HP, cooldown lama) + api biru |
| **Gaia** | `TERRA + HYDRO` | Tembok kristal, Quake Launch beruntun, regen HP |

**Resonance:** Dual-Sync (2 item 1 elemen): Cooldown -12%. Tri-Overdrive (Rig + CT + Shard cocok): Damage Combo +25% + Finisher.

---

## 8. Sistem Zona, Extraction & PvP Drop

### 8.1 Empat Tier Area

| Zona | Warna | Fungsi | PvP | Penalti Mati | Bonus Drop |
|---|---|---|---|---|---|
| **The Citadel** | Putih | Safe Zone, Pod, Repair NPC, Vault | Mati total | Tidak ada | - |
| **Frontier Sector** | Hijau | Quest utama, grind awal | Duel 1v1 persetujuan | 0% drop. Integrity -2% | 1x |
| **Contested Zone** | Kuning | Grind mid-game, mini-boss, chest langka | **PvP bebas** | **Haul jatuh jadi Loot Crate.** Gear terpasang aman. Integrity -15% | 1.5x |
| **The Deadzone** | Merah/Ungu | Endgame, World Boss, sumber Shard | PvP bebas | Haul jatuh + peluang 1 item terpasang jatuh (kecuali Locked/Insured) | 2.5x-3x |

### 8.2 Haul (Pengganti Raw/Secured)

Tidak ada status di item. Server cuma menyimpan daftar UUID `Haul`:
- Setiap item yang didapat di Contested/Deadzone masuk `Haul`.
- Tiba di Citadel (jalan kaki atau Beacon) -> `Haul` dikosongkan, semua item aman.
- Mati -> seluruh `Haul` dipindah ke **Loot Crate**.
- Dari sisi pemain: ada tas "Loot Trip" di UI. Tidak ada istilah status tambahan.

### 8.3 Extract Beacon

- **Bentuk:** batu (relic) yang selalu dibawa, tidak bisa drop/trade.
- **Biaya:** Creds per pemakaian (tidak bisa Robux).
- **Durasi call:** **5-15 detik**. Default: durasi naik sesuai nilai Haul (rarity tertinggi di Haul), jadi barang mahal = tegang lebih lama.
- **Dramatis:** pilar cahaya, suara dengung, ring di tanah. **Terlihat pemain lain di sekitar** sebagai undangan untuk merampok.
- **Interupsi (default):** kena damage atau mati = batal, Creds hangus. Bisa disesuaikan setelah playtest.
- **Server:** timer dijalankan server; client hanya menampilkan.

### 8.4 Loot Crate

- Muncul di posisi mati, berisi seluruh Haul korban.
- Siapa pun bisa menjarah. Despawn 60 detik (angka awal).
- **Atomic:** hapus Haul dari korban dan spawn crate dalam satu transaksi. Klaim item di crate = first-come, divalidasi server per UUID.

### 8.5 Disconnect / Combat Log

- Keluar saat **tidak** sedang combat: Haul dikembalikan ke profile (tidak hilang).
- Keluar dalam 15 detik setelah kena combat di zona drop: Haul jatuh jadi Loot Crate.
- Server shutdown: Haul dikembalikan.

### 8.6 Gear Insurance (v0.0.02, Deadzone)

- Bayar **Creds** di NPC Citadel sebelum masuk Deadzone. **Tidak bisa Robux.**
- Mati: item Insured tidak jatuh, tapi Integrity langsung 0% (Corrupted).
- Bayaran ke pembunuh: **di-mint sistem** (bukan dari Creds korban), dengan cap harian.

### 8.7 Lainnya

- **MISSION_BOUND** item tidak pernah drop.
- **Rogue Tag** (v0.0.02): pembunuh di zona drop ditandai tengkorak merah 10 menit, terlihat di radar.
- **Anti-gank pemula:** Contested Zone dibatasi level/gear minimum; Frontier tetap jalur aman untuk kasual.

---

## 9. Install Pod (Instalasi CT)

**Konsep:** CT bukan sekadar di-equip. Pemain harus masuk ke **tabung (Install Pod)** di Citadel, lalu CT dipasang lewat animasi. Ini membuat loadout CT **terkunci di lapangan** dan memberi momen ritual yang bisa dipamerkan.

### 9.1 Alur

1. Pemain masuk Pod kosong (Citadel punya banyak Pod, 1 pemain per Pod, jadi aman untuk multiplayer).
2. UI pilih CT dari inventory dan slot aktif (3-4).
3. Animasi **Install** (3-5 detik): tutup kaca, port terbuka, CT masuk, cincin cahaya berdenyut, status "Installed".
4. Keluar Pod dengan loadout baru.

### 9.2 Aturan

- Install/Uninstall **hanya di Citadel**.
- CT Corrupted tidak bisa di-Install.
- Server memvalidasi: pemain di Citadel, kepemilikan UUID, slot kosong, Integrity > 0.
- Implikasi desain: pemain harus memilih build **sebelum** keluar. Tidak bisa ganti skill di tengah PvP.

### 9.3 Tema (Pod vs Demon)

Kekhawatiran: kabel USB terlalu futuristik, kontra dengan elemen DAEMON. Solusi: tabung bergaya **bio-mechanical / cyber-occult**: kaca berurat, sirkuit yang membentuk glyph, cahaya berubah warna sesuai elemen CT yang diinstal (merah = DAEMON, emas = LUX). Satu Pod cukup untuk semua elemen.

### 9.4 Animasi untuk Solo Dev

- Animasikan **Pod-nya** (TweenService: tutup, port, cincin cahaya, partikel), bukan karakter.
- Karakter berdiri idle di dalam Pod, jadi **tidak butuh animasi rig custom**.
- Kamera dipindah ke sudut sinematik selama proses.
- Animasi karakter yang halus bisa ditambah belakangan.

---

## 10. Ekonomi, Integrity & Sink

### 10.1 Integrity
- Rig dan CT punya Integrity 0-100%.
- Berkurang: mati (Frontier -2%, Contested -15%), kalah vs World Boss, Overclock.
- 0% = **Corrupted** (disabled, bukan dihapus). Repair pakai **Nano-Kit** (beli Creds di NPC Technician).

### 10.2 Limit Break (v0.0.03)
- Upgrade OMEGA +5 -> +10 dengan risiko **Shatter** (hancur permanen), kecuali pakai **Core-Lock**.
- Tidak ada Essence; item yang hancur hilang begitu saja.

### 10.3 Faucet & Sink

| Faucet | Sink |
|---|---|
| Drop Creds mob/quest | Extract Beacon (per pakai) |
| Jual SCRAP ke NPC | Repair (Nano-Kit) |
| Quest reward | Insurance (v0.0.02) |
| | Teleport |
| | Upgrade (nanti) |

Aturan: setiap faucet baru harus punya sink pasangan. Biaya Beacon adalah **sink utama** di MVP.

---

## 11. Retention & Psikologi

| Teknik | Implementasi |
|---|---|
| **Tension Beacon** | Pilar cahaya terlihat orang lain, jadi momen kabur penuh drama |
| **Steal / Revenge Loop** | Dijarah -> balas dendam -> loot lagi |
| **Variable Ratio** | Sub-stat roll CT/Rig (god roll) |
| **Pity Counter** | Terlihat di UI |
| **Install Ritual** | Animasi Pod bisa dipamerkan di Citadel |
| **Global Flex Broadcast** | Drop ETERNAL/ANOMALY (v0.0.03) |
| **Collection Log** | Progres koleksi item |

> Tampilkan drop rate dan pity secara transparan. Cek kebijakan Roblox soal random item berbayar sebelum monetisasi.

---

## 12. Arsitektur Teknis (Roblox / Luau)

```
ReplicatedStorage
  Shared: ItemTypes, Enums, Config, AssetRegistry
  Remotes
ServerScriptService/Server
  Main.server            (bootstrap: Init + Start semua Service)
  Services
    DataService (ProfileStore)
    InventoryService
    ItemFactory
    DropService
    SkillRunner
    CombatService
    ZoneService
    HaulService        (Haul, Loot Crate)
    BeaconService      (Extract Beacon)
    PodService         (Install/Uninstall CT)
    RepairService
    TradeService       (v0.0.02)
  Databases: RigDatabase, CTDatabase, ShardDatabase, DropTables, MobDatabase
StarterPlayer/StarterPlayerScripts/Client
  Main.client            (bootstrap)
  Controllers: Input, UI, VFX, Audio
```

**Prinsip:**
- **Data-driven:** menambah skill = tambah data + VFX.
- **Satu pintu inventory:** semua perubahan lewat `InventoryService`.
- **Remote tipis:** hanya intent; semua validasi di server.
- **Skill Runner berbasis tag** (`Delivery` + `Effects[]` + `Cost`).

**Contoh definisi CT:**

```lua
ct_flame_01 = {
	Name = "Flame", Element = "PYRO", Delivery = "PROJ",
	Cooldown = 4, Damage = 18, Rarity = "PROTO",
	Effects = { { Type = "Burn", Duration = 3, Dps = 4 } },
},
ct_gale_dash_01 = {
	Name = "Gale Dash", Element = "AERO", Delivery = "AOE",
	Cooldown = 6, Rarity = "PROTO",
	Effects = { { Type = "Dash", Distance = 30 }, { Type = "Knockback", Force = 20 } },
},
```

**Alur skill:** client kirim `(slotIndex, targetPosition)` -> server cek hidup, CT ter-Install, cooldown, Integrity, jarak/arah -> hitung hitbox + damage -> apply status -> broadcast VFX.

**Alur Beacon:** client kirim intent -> server cek Creds, tidak sedang combat -> potong Creds -> mulai timer (5-15 detik) -> broadcast efek ke sekitar -> selesai: teleport + kosongkan `Haul`; batal bila kena damage.

**Library:** ProfileStore (verifikasi versi terbaru), rate limiter untuk semua Remote.

---

## 13. Anti-Cheat & Keamanan Ekonomi

1. **Server-Authoritative Combat.** Client hanya kirim intent. Jangan pernah terima angka damage dari client.
2. **Anti-Dupe.** ProfileStore (session lock), `Uuid` per item, transaksi atomic untuk Loot Crate dan Trade. Audit log (mis. Discord webhook) untuk item MYTHOS ke atas.
3. **Movement Sanity Check.** Di udara > 3 detik hanya jika flag `IsFlying` aktif dari skill di server; selain itu rubberband.

**Tambahan:**
- Rate limit + validasi argumen setiap Remote (NaN, inf, string panjang).
- Timer Beacon dan Install dijalankan server.
- Klaim item Loot Crate divalidasi per UUID (first-come, atomic).
- Aturan combat-log (8.5) diterapkan server.
- State penting (Haul, Integrity, Creds, cooldown) tidak pernah di client.
- Logging anomali: lonjakan Creds, item muncul mendadak.

---

## 14. Scope MVP v0.0.01

Tujuan: buktikan bahwa **combat seru** dan **loop grind -> kabur -> dijarah** menegangkan.

### 14.1 Masuk MVP

| Area | Isi |
|---|---|
| Data | ProfileStore, `ItemFactory`, `InventoryService`, 3 database, UUID |
| Item | 1-2 Rig, 3 CT (Flame, Stone Wall, Gale Dash), 1 Shard prototipe |
| Combat | Skill Runner server-authoritative; tag PROJ, AOE, Knockback, Slow |
| Reaksi | **Duststorm** |
| Zona | **Citadel + Frontier Sector + 1 Contested Zone** |
| PvP | **PvP bebas di Contested** + Loot Crate |
| Extraction | **Haul + Extract Beacon (5-15 detik, bayar Creds)** |
| Pod | **Install Pod versi sederhana** (1 desain, tween animasi) |
| Mob | 2 tipe mob + 1 mini-boss |
| Drop | Drop table berbobot |
| Integrity | Berkurang saat mati, Corrupted, NPC Technician (Nano-Kit pakai Creds) |
| UI | Inventory, HUD skill, notif drop, Loot Trip bag, UI Pod |
| Keamanan | Rate limit, validasi server, movement check, aturan combat-log |

### 14.2 Ditunda

- The Deadzone, Insurance, Rogue Tag
- Trade UI + audit log
- Limit Break / Shatter / Core-Lock
- Manifest penuh + Awakening Gauge
- HYDRO, VOLT, semua Exotic
- Reaksi selain Duststorm; Deafen
- Pet / Mount
- Global Flex Broadcast

**Dihapus dari proyek:** Essence, Salvage, crafting, status Raw/Secured.

---

## 15. Roadmap

Estimasi realistis solo dev: **14-18 minggu** (naik dari 12-16 karena extraction/PvP dan Pod masuk MVP).

| Fase | Fokus | Estimasi | Definition of Done |
|---|---|---|---|
| 0. Setup | Studio, struktur folder, ProfileStore | 3-5 hari | Data tersimpan/terbaca stabil |
| 1. Data & Inventory | `ItemTypes`, database, `ItemFactory`, `InventoryService` | Minggu 1-2 | Generate, simpan, load, tampil item |
| 2. Combat | Skill Runner, 3 CT, Duststorm | Minggu 3-5 | Skill jalan di server, tidak lag |
| 3. Zona & Grind | Citadel, Frontier, Contested, 2 mob, mini-boss, Drop Table | Minggu 6-8 | Loop bunuh -> drop jalan |
| 4. Extraction | Haul, Beacon, Loot Crate, PvP Contested, combat-log rule | Minggu 9-10 | Bisa dirampok dan kabur, tanpa dupe |
| 5. Pod & Integrity | Install Pod + animasi, Integrity, Technician | Minggu 11-12 | CT hanya aktif setelah Install |
| 6. Shard Prototipe | 1 Shard melayang + 1 pasif | Minggu 13 | Shard terlihat dan berefek |
| 7. Hardening | Rate limit, movement check, bug bash | Minggu 14-15 | Tidak ada dupe/exploit diketahui |
| 8. Closed Alpha | 5-10 tester, tuning | Minggu 16-17 | Rilis **v0.0.01** |

Buffer 1-2 minggu.

**Gate:**
- **A (setelah Fase 2):** 3 skill + 1 reaksi seru 10 menit?
- **B (setelah Fase 4):** tester mau mengulang trip grind -> Beacon -> dijarah tanpa disuruh? **Ini gate terpenting, karena extraction adalah inti game.**
- **C (sebelum Alpha):** tes dupe/exploit.

---

## 16. Keputusan Desain

### 16.1 Resolved

| # | Topik | Keputusan |
|---|---|---|
| 1 | Istilah Fragment | `Shard` |
| 2 | Bahasa UI | Inggris |
| 3 | Elemen Phoenix / Gaia | `PYRO+LUX` / `TERRA+HYDRO` |
| 4 | Bayaran asuransi ke pembunuh | Di-mint sistem + cap harian |
| 5 | Raw/Secured | **Dibuang**, diganti Haul |
| 6 | Essence / Salvage | **Dibuang** |
| 7 | Extract Beacon | Batu permanen, bayar Creds, 5-15 detik |
| 8 | Insurance | Bayar Creds, bukan Robux |
| 9 | Install Pod | CT harus di-Install di Citadel |
| 10 | Visual | **Ambient dark MMORPG** |
| 11 | PvP di MVP | Ya, di Contested |
| 12 | Disconnect | Aturan combat-log (8.5) |
| 13 | Creds | Tidak bisa dibeli Robux |

> Poin lain dalam dokumen sebelumnya tidak diubah (disetujui).

### 16.2 Open

| # | Pertanyaan | Opsi |
|---|---|---|
| 1 | Berapa biaya Beacon dan skala durasi 5-15 detik? | Berdasar nilai Haul (default) / tetap per zona |
| 2 | Beacon batal saat kena damage? | Ya, Creds hangus (default) / tidak batal tapi lebih lama |
| 3 | Apakah Aether bisa dibeli Robux? | Ya / Tidak |
| 4 | Slot CT aktif | 3 atau 4 |
| 5 | Platform | PC saja / PC + mobile (kemungkinan besar perlu mobile jika target pemain anak) |
| 6 | Batas level masuk Contested | Level/gear minimum tertentu |

---

## 17. Risiko & Mitigasi

| Risiko | Mitigasi |
|---|---|
| Scope creep (PvP + Pod ditambah) | Patuhi daftar MVP; ide baru masuk backlog |
| Extraction tidak seru / terlalu hardcore | Gate B; jalur Frontier tetap aman |
| Gank pemula | Gate level Contested; Rogue Tag v0.0.02 |
| Combat-log / Beacon abuse | Aturan 8.5; Beacon batal saat kena damage |
| Dupe via Loot Crate | Transaksi atomic + klaim per UUID |
| Inflasi Creds | Beacon sebagai sink; faucet/sink berpasangan |
| Animasi Pod memakan waktu | Animasi Pod via tween, tanpa rig karakter |
| Burnout solo dev | Rilis bertahap, gate "seru dulu" |
| Kebijakan Roblox | Cek policy sebelum monetisasi; transparan soal drop rate |
| Concuss/Deafen chain-lock | Cap durasi + immunity window |

---

## 18. Arah Visual, Audio & Asset Pipeline

### 18.1 Visual: Natural Adventure World (HxH / Greed Island)
- Dunia petualang alami yang cerah, hangat, dan organik — **hapus total elemen cyberpunk, kabel sci-fi, robot/drone, dan neon gelap futuristik**.
- `The Citadel`: kota petualang biasa dengan bangunan batu hangat, struktur kayu, alun-alun guild Hunter, dan pepohonan teduh sebagai "tempat aman".
- `Frontier Sector`: padang rumput terbuka, hutan rindang, jalan setapak tanah, dan singkapan batu alam tempat berburu monster alam.
- `Contested Zone` & `The Deadzone`: ngarai batu terjal, tebing kuno, dan reruntuhan berlumut tempat bandit, Rogue Hunter, serta Mini-Boss menjaga area berisiko tinggi.
- Roblox Lighting: pencahayaan siang/sore petualangan yang hangat dan jernih (`Atmosphere` alami, langit cerah berawan, `ColorCorrection` hangat natural, bayangan lembut). Cahaya aksen hanya dipakai secara organik untuk aura elemen skill, rarity item, pedestal *Install Pod*, dan batu *Extract Beacon*.

### 18.2 Audio
- Ambient alam per zona (angin padang rumput, kicau burung & dedaunan hutan, desau angin ngarai batu, suasana kota petualang), musik petualangan akustik/orkestra ringan yang naik intensitasnya saat combat.
- SFX: hantaman fisik & elemen alami, *snap/flip* kartu skill, chime drop (nada naik sesuai rarity), resonansi batu *Extract Beacon*, dan mekanik altar/pedestal *Install Pod*.
- Deafen (nanti): low-pass via SoundEffect + dengung telinga setelah benturan keras.

### 18.3 3D & VFX
- Prototipe: bentuk arsitektur batu/kayu & lanskap organik (`Part`/`WedgePart` dengan material alami `Cobblestone`, `Slate`, `Wood`, `Grass`, `Fabric`, `SmoothPlastic`) + `ParticleEmitter`/`Beam`/`Trail` berelemen alami (api, batu/debu tanah, hembusan angin). Tanpa prop kabel sci-fi, hologram neon cyberpunk, atau robot/drone.
- Musuh dunia adalah binatang buas alam, bandit ngarai / Rogue Hunter, serta penjaga reruntuhan atau kera raksasa (mis. *Forest Beast*, *Canyon Bandit*, *Ruin Guardian*).
- Pooling VFX tetap wajib aktif, batasi emitter aktif demi performa PC + Mobile.

### 18.4 UI: Clean HxH Adventure / Card Binder
- Seluruh UI (Inventory/Binder, HUD Skill Card, indikator Aim tanah, notifikasi Drop, tas Haul, UI Install Pod, Pity Counter) bergaya **Clean HxH Adventure / Card Binder**: panel bersih hangat/slate elegan dengan aksen emas, krem, dan perak.
- Slot skill (`CT`) tampil seperti kartu Greed Island yang rapi dengan bingkai dalam dan lambang elemen; indikator aim di tanah bersih alami (bukan laser/hologram hacker neon).
- Warna item selalu memakai palet hex *Rarity* resmi dari `NAMING.md`. Responsif untuk PC + Mobile.

---

## 19. Backlog

**v0.0.02 (Ekonomi & Risiko):** Trade UI + audit log, The Deadzone, Insurance, Rogue Tag, HYDRO + VOLT, Scald & Overcharge.

**v0.0.03 (Endgame):** Manifest penuh (Garuda/Phoenix/Gaia), Resonance, Limit Break + Core-Lock, World Boss/Raid, Global Flex Broadcast.

**v0.1.0 (Konten):** Elemen Exotic, Eclipse & Meteor Drop, Concuss/Deafen penuh, Pet/Mount, Collection Log, Trading Plaza, monetisasi.

---

## 20. Checklist Kesiapan Alpha

**Data & Keamanan**
- [ ] ProfileStore stabil, tidak ada data hilang
- [ ] Semua item punya `Uuid` server-generated
- [ ] Semua Remote punya rate limit + validasi
- [ ] Loot Crate atomic, tidak bisa dupe
- [ ] Timer Beacon dan Install di server
- [ ] Movement check aktif

**Gameplay**
- [ ] 3 CT + Duststorm stabil
- [ ] Drop table berbobot jalan, warna rarity benar
- [ ] Haul terkumpul dan kosong saat tiba di Citadel
- [ ] Mati di Contested menjatuhkan Haul jadi Loot Crate
- [ ] Beacon 5-15 detik jalan, batal saat kena damage
- [ ] CT hanya aktif setelah Install di Pod
- [ ] Integrity, Corrupted, Repair jalan
- [ ] Mini-boss bisa dikalahkan

**UX**
- [ ] Inventory, Pod, dan Loot Trip jelas
- [ ] Notifikasi drop terbaca
- [ ] Atmosfer dark ambient konsisten

**Test**
- [ ] 5-10 tester, minimal 3 sesi
- [ ] Bug bash dupe/exploit
- [ ] Catat: seru, bingung, titik berhenti

---

*Dokumen hidup. Update versi dan tanggal setiap ada perubahan keputusan.*
