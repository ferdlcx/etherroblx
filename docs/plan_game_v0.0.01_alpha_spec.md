# PROJECT: AETHER-CT — Game Plan v0.0.01 (FINAL ALPHA SPEC)

> **Ambient Dark MMORPG** Roblox (Dark Sci-Fi + Mythos) berbasis **koleksi item berisi skill & Extraction PvP**.
> Dokumen ini = Game Design Blueprint + Naming Bible + Zone System + Technical Plan + Roadmap.
> Bahasa dokumen: Indonesia santai. **Semua istilah UI, kode, folder, dan variabel pakai Bahasa Inggris baku (lihat Bagian 3).**

---

## Daftar Isi

1. Visi, Visual & Pilar Desain
2. Core Loop
3. Naming Bible v1.1 (Kamus Istilah Baku)
4. Sistem Item (Rig, CT, Shard) & Sync Pod
5. Rarity & Drop
6. Combat Dasar, Elemen, CC, Hitstop & Combo
7. Mitologi (Manifest) & Resonance
8. Sistem Zona, Warp Stone Extraction & PvP Drop
9. Ekonomi Ringkas, Integrity & Sink
10. Retention & Psikologi Pemain
11. Arsitektur Teknis (Roblox / Luau) & Data Schema
12. Anti-Cheat & Keamanan Ekonomi
13. Scope MVP v0.0.01
14. Roadmap
15. Keputusan Desain (Resolved & Open)
16. Risiko & Mitigasi
17. Asset Pipeline (3D, VFX, UI, Audio)
18. Backlog v0.0.02+
19. Checklist Kesiapan Rilis Alpha

---

## 1. Visi, Visual & Pilar Desain

**Elevator pitch:** Dunia *Dark Sci-Fi Fantasy* pasca-runtuh. Pemain berburu *Rig* (gear fisik), *CT* (kaset skill yang harus diinstal di *Sync Pod*), dan *Shard* (pecahan artefak dewa melayang di punggung). Kumpulkan loot langka, rasakan tegangnya kabur membawa jarahan pakai *Warp Stone* sebelum dibegal pemain lain, lalu pamerkan dan perdagangkan di *The Citadel*.

**Arah Visual:** **Ambient Dark MMORPG** — pencahayaan atmosferik gelap, reruntuhan futuristik-gotik, kabut tipis, sehingga material neon, VFX elemen, dan efek *Shard* menyala sangat kontras dan dramatis.

**Pilar desain:**

| Pilar | Arti |
|---|---|
| **Collect** | Barang terlihat, bisa dikoleksi, dipamerkan, dan ditukar. Ratusan item, slot terbatas. |
| **Build** | Build ditentukan kombinasi Rig + CT (terinstal di Sync Pod) + Shard, bukan level semata. |
| **Risk & Thrill** | Makin jauh dari Citadel, makin besar drop, makin tegang saat mencuri/mempertahankan loot di momen *Warp Stone*. |
| **Flex** | Item langka harus *terlihat* jelas di lingkungan gelap (VFX neon, Shard melayang, server broadcast). |
| **Accessible Economy** | Mudah dipahami pemain Roblox (tanpa crafting ribet), anti-P2W (Insurance pakai Creds), dan anti-dupe ketat. |

---

## 2. Core Loop

```
Install CT di Sync Pod -> Masuk Zona -> Grind Mob/Boss & PvP Loot
         ^                                         |
         |                                         v
Vault / Repair / Trade <--- TP ke Citadel <--- Channel Warp Stone (5-15s)
```

- **Loop menit-ke-menit:** bunuh mob -> combo elemen / parry slow-mo -> dapat drop ke tas (`Bag`).
- **Loop sesi (10–20 menit):** farming Contested / mencuri loot pemain lain -> nyalakan **Warp Stone (5–15 detik)** sambil bertahan hidup -> simpan hasil ke `Vault` Citadel -> *Quick Sell* Scrap -> Repair / ganti CT di **Sync Pod**.
- **Loop hari-ke-hari:** kejar pity counter -> World Boss -> dapat Shard Dewa -> flex & trade di Trading Plaza.

---

## 3. Naming Bible v1.1 (KUNCI DARI SEKARANG)

Aturan: UI, tooltip, nama variabel, nama folder Studio, nama NPC, dan spreadsheet **semua merujuk ke istilah di bawah**. Jangan campur sinonim.

### 3.1 Tiga Pilar Item

| Kode | Nama Lengkap | Tier | Fungsi |
|---|---|---|---|
| `Rig` | Tactical Equipment | Bawah | Gear fisik di badan (Visor, Mask, Cuff, Pauldron). Stat dasar + 1 skill dasar. |
| `CT` | Data-Cartridge | Tengah | Kaset skill. Active Skill + Sub-Element. Wajib diinstal via **Sync Pod**. |
| `Shard` | Astral Fragment | Atas | Pecahan melayang di punggung. Passive Aura + Manifest (Avatar Call). |

> Catatan: istilah "Fragment" / "Floating Fragment" **tidak dipakai di kode**. Pakai `Shard`.

### 3.2 Mata Uang, Fasilitas & Status

| Istilah | Fungsi |
|---|---|
| **Creds** | Mata uang utama dari quest, mob, dan *Quick Sell* Scrap. Dipakai untuk beli **Warp Stone**, **Nano-Kit**, dan **Insured**. |
| **Aether** | Mata uang khusus perdagangan antar pemain di Trade Hub. |
| **Warp Stone** | Item berbentuk batu yang selalu bisa dibawa pemain (beli pakai Creds). Dipakai di lapangan untuk teleport pulang ke Citadel dengan *casting* **5–15 detik**. |
| **Sync Pod** | Tabung kaca/energi instalasi (cocok untuk Sci-Fi & Dark Fantasy) tempat pemain masuk & menancapkan CT dengan animasi khusus untuk mengganti skill aktif. |
| **Vault** | Brankas penyimpanan 100% aman di The Citadel. |
| **Bag** | Tas bawaan pemain di lapangan (berisiko jatuh ke **Loot Crate** saat mati di zona PvP). |
| **Nano-Kit** | Konsumabel (beli pakai Creds / drop) untuk repair item Corrupted. |
| **Core-Lock** | Stabilizer langka, mencegah Shatter saat Limit Break. |
| **Integrity** | Bar ketahanan item (100% -> 0%). |
| **Corrupted** | Status item di Integrity 0%. Tidak bisa dipakai sampai direpair. |
| **Shatter** | Hancur permanen (hanya dari Limit Break gagal tanpa Core-Lock). |
| **Insured** | Status asuransi item (dibeli pakai **Creds**, bukan Robux) agar tidak jatuh saat mati di Deadzone. |
| **Locked** | Item dikunci pemain agar tidak tidak sengaja terjual atau ikut drop sesuai aturan zona. |
| **MISSION_BOUND** | Tag item quest: tidak bisa trade, tidak bisa hancur, tidak pernah drop. |
| **Loot Crate** | Peti yang jatuh saat pemain mati di zona PvP (berisi item dari tas yang bisa dijarah pemain lain). |
| **Rogue** | Status pelaku PvP kill di zona drop (tanda tengkorak merah, 10 menit). |

### 3.3 Kode Elemen

| Kode | Arti | Sub-Elemen (nama di CT) |
|---|---|---|
| `PYRO` | Api | Flame (dasar), Lava, Magma Core, Eternal Blaze |
| `HYDRO` | Air | Tide (dasar), Acid, Crimson |
| `TERRA` | Tanah | Stone (dasar), Quake, Bastion |
| `AERO` | Angin | Gale (dasar), Zephyr, Vacuum |
| `VOLT` | Listrik | Spark (dasar), Plasma, EMP |
| `DAEMON` | Demon (Exotic) | Hellfire, Curse, Soul-Rend |
| `OSSIS` | Tulang (Exotic) | Marrow Spike, Rib-Cage, Reaper |
| `FERAL` | Animal (Exotic) | Claw, Beast-Shift, Apex Roar |
| `GRAV` | Gravitasi (Exotic) | Crush, Zero-G, Singularity |
| `LUX` | Cahaya (Exotic) | Prism, Flashbang, Solar Beam |
| `UMBRA` | Gelap (Exotic) | Shadow-Step, Void, Nightmare |

### 3.4 Combat Tag

- **Delivery:** `AIM` (lock/hitscan), `PROJ` (projectile), `AOE`, `MELEE`
- **Support:** `BUFF`, `DEBUFF`, `HEAL`
- **CC:** `Slow`, `Knockback`, `Launch`, `Levitate`, `Concuss`, `Deafen`, `Stun`

> `HEAL`, `BUFF`, `DEBUFF` adalah **tag**, bukan elemen. Jangan dipakai di kolom Element.

---

## 4. Sistem Item (Rig, CT, Shard) & Sync Pod

### 4.1 Rig (Tactical Equipment)

- Slot: Visor, Mask, Cuff, Pauldron (MVP: 4 slot; v0.0.02 tambah Necklace, dll).
- Isi: stat dasar + 1 basic skill + jumlah slot CT (opsional).
- Sumber: mob biasa, chest awal, quest.
- **Hemat 3D:** bikin 6–8 bentuk dasar, bedakan tier lewat warna neon (menyala tajam di ambient dark), material metalik, dan partikel.

### 4.2 CT (Data-Cartridge) & Mekanik Sync Pod

- Kaset/artefak skill yang **harus diinstal lewat Sync Pod** (tidak bisa langsung ganti CT di tengah pertarungan).
- **Alur Sync Pod:** Pemain mendatangi Tabung (`Sync Pod`) di The Citadel atau pos aman -> interaksi -> karakter masuk ke dalam tabung -> animasi tancep/sinkronisasi (cahaya sesuai elemen CT, aura gelap-merah untuk `DAEMON`, emas untuk `LUX`, dll) -> CT resmi terpasang di slot aktif (3–4 slot).
- Sumber: mini-boss, dungeon, chest tinggi.
- Punya **sub-stat roll** (variable reward), contoh: `Cooldown -12%`, `Size +15%`.
- Bisa **Overclock**: damage +20% tapi boros Integrity.

### 4.3 Shard (Astral Fragment)

- Melayang di punggung. Sumber: World Boss / Raid (Deadzone).
- Isi: **Passive Aura** + **Awakening Gauge** untuk **Manifest**.
- Untuk MVP: **1 Shard prototipe saja**.

### 4.4 Skema Data Item (Standar Wajib)

| Field | Tipe | Keterangan |
|---|---|---|
| `Uuid` | string | Kunci utama tracking trade / anti-dupe. Dibuat server. |
| `Id` | string | ID definisi di database (mis. `ct_flame_01`). |
| `Pillar` | enum | `Rig` / `CT` / `Shard` |
| `Rarity` | enum | `SCRAP`...`ANOMALY` |
| `Element` | enum | Kode elemen (Bagian 3.3) |
| `SubStats` | table | Hasil roll acak |
| `Level` | number | Level upgrade (+0 ... +10) |
| `Integrity` | number | 0–100 |
| `Insured` | bool | Asuransi Deadzone pakai Creds (v0.0.02) |
| `Locked` | bool | Dikunci pemain agar tidak terjual/drop |
| `MissionBound` | bool | Quest item |
| `CreatedAt` | number | Timestamp |

Contoh Luau:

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
| F | **SCRAP** | `#8A8A8A` | 50% | Barang awal, langsung Quick Sell jadi Creds |
| D | **PROTO** | `#39FF14` | 25% | Standar quest di Frontier Sector |
| C | **CYBER** | `#00D4FF` | 15% | Standar masuk Contested Zone |
| B | **OVERCLOCK** | `#A020F0` | 6.5% | Awal VFX menyala di karakter |
| A | **OMEGA** | `#FFD700` | 2.5% | Standar kompetitif PvP & Trading |
| S | **MYTHOS** | `#FF1E42` | 0.8% | Elemen Exotic & gear boss langka |
| SS | **ETERNAL** | Gradasi hologram | 0.19% | Shard Dewa |
| SSS | **ANOMALY** | Hitam-putih glitch | 0.01% | Server Broadcast, puncak harga pasar |

**Implementasi drop:**
- Drop table berbasis **bobot (weight)** per mob/boss/chest lewat ModuleScript.
- **Boss Contribution Rule:** Untuk Mini-Boss/World Boss, setiap pemain yang menyumbang minimal **5–10% total damage** berhak mendapatkan roll drop (mencegah rebutan *last hit* yang bikin frustrasi).
- Bonus drop rate per zona: Frontier `1x`, Contested `1.5x`, Deadzone `2.5x–3x`.
- **Pity Counter** terlihat di UI, contoh: `Defeat Boss 0/50 for Guaranteed OMEGA+`. Disimpan di profile, dihitung server.

> Catatan: drop rate di atas adalah **patokan awal**. Tentukan angka final lewat spreadsheet + playtest.

---

## 6. Combat Dasar, Elemen, CC, Hitstop & Combo

### 6.1 Combat Dasar, Defense & Slow-Mo PvP

- **Basic Attack (M1):** Combo 3–4 hit ringan saat CT sedang cooldown (tangan kosong berenergi atau senjata dasar sesuai Rig).
- **Defense Mechanic:**
  - **Dash:** Menghindar singkat (punya *i-frame* tipis & cooldown).
  - **Block & Perfect Parry:** Menahan serangan mengurangi damage; jika menahan tepat sebelum hit kena (*Perfect Parry*), serangan dipantulkan dan penyerang kena *Stagger* singkat.
- **Localized Hitstop (Efek Slow-Mo PvP):** Saat terjadi *Perfect Parry*, *Skill Clash*, atau *Finisher*, server memperlambat animasi (`AnimationTrack:AdjustSpeed(0.1)`) khusus pada 2 pemain yang berduel selama **0.15–0.4 detik** + camera zoom tipis + efek suara *bass-drop*. Server utama dan pemain lain tidak ikut lag.

### 6.2 Jalur Elemen & Status Efek (CC)

- **Elemental** (`PYRO`, `HYDRO`, `TERRA`, `AERO`, `VOLT`): berkembang lewat sub-elemen.
- **Exotic** (`DAEMON`, `OSSIS`, `FERAL`, `GRAV`, `LUX`, `UMBRA`): langsung tier tinggi, sumber MYTHOS+.

| Efek | Deskripsi |
|---|---|
| **Slow** | Kecepatan gerak turun 30–60% |
| **Knockback** | Musuh terpental ke belakang |
| **Launch** | Musuh terlempar vertikal |
| **Levitate** | Melayang diam di udara, tidak bisa dash |
| **Concuss** | Kamera goyang, layar blur, kontrol sedikit terganggu |
| **Deafen** | Audio musuh teredam (*low-pass*) + tinnitus |
| **Stun** | Tidak bisa bergerak/aksi singkat |

> `Concuss` dan `Deafen` adalah efek **client-side visual/audio**. Wajib beri **cap durasi** dan **immunity window** agar tidak terjadi chain-lock.

### 6.3 Reaksi Combo (Elemental Fusion)

Jika target kena status Elemen A lalu Elemen B dalam **jendela 3 detik**:

| Kombinasi | Reaksi | Efek |
|---|---|---|
| `TERRA + AERO` | **Duststorm** | Asap debu pekat: buta jarak pandang + Slow |
| `PYRO + HYDRO` | **Scald** | Uap panas area: Defense musuh turun |
| `HYDRO (Acid/Crimson) + VOLT` | **Overcharge** | Ledakan sengat + Stun singkat |
| `GRAV + TERRA` | **Meteor Drop** | Tarik ke udara (Levitate) lalu banting (Launch) |
| `LUX + UMBRA` | **Eclipse** | Concuss + Deafen bersamaan 2.5 detik |

**MVP:** hanya **Duststorm** (`TERRA + AERO`).

---

## 7. Mitologi (Manifest) & Resonance

### 7.1 Manifest (Awakening)

Shard menyimpan **Awakening Gauge**. Saat penuh, pemain memanggil entitas dewa hologram di punggung selama **15–20 detik**.

| Shard | Elemen | Efek |
|---|---|---|
| **Shard of Garuda** | `AERO + LUX` | Sayap hologram emas, Flight bebas, proyektil bulu laser |
| **Shard of Phoenix** | `PYRO + LUX` | Pasif **Rebirth** (bangkit 1x di 30% HP, cooldown lama) + gelombang api biru |
| **Shard of Gaia** | `TERRA + HYDRO` | Tembok kristal pelindung, Quake Launch beruntun, regen HP |

### 7.2 Resonance (Set Bonus)

| Bonus | Syarat | Efek |
|---|---|---|
| **Dual-Sync** | 2 item 1 elemen | Cooldown -12% |
| **Tri-Overdrive** | Rig + CT + Shard cocok | Damage Combo +25% + efek visual Finisher |

---

## 8. Sistem Zona, Warp Stone Extraction & PvP Drop

### 8.1 Empat Tier Area

| Zona | Warna | Fungsi | Status PvP | Penalti Mati | Bonus Drop |
|---|---|---|---|---|---|
| **The Citadel** | Putih | Safe Zone, Trade Hub, Sync Pod, Repair NPC, Vault | PvP mati total | Tidak ada | - |
| **Frontier Sector** | Hijau | Quest utama, story, grinding awal | Hanya duel 1v1 persetujuan | 0% drop. Respawn, Integrity -2% | 1x |
| **Contested Zone** | Kuning | Mid-game grinding, mini-boss, chest, aksi curi loot | PvP bebas | Drop isi **Bag** (kecuali `MISSION_BOUND`/`Locked`) ke **Loot Crate**. Gear terpasang aman. Integrity -15% | 1.5x |
| **The Deadzone** | Merah/Ungu | Endgame open PvP, World Boss, sumber Shard | PvP bebas (high risk) | Drop isi **Bag** + peluang drop 1 gear terpasang (kecuali `Insured`/`Locked`) | 2.5x–3x |

### 8.2 Mekanik Extraction (Warp Stone) & Pemisah Quest

1. **Quest Item Immunity:** Item `MISSION_BOUND` tidak bisa trade, hancur, atau drop.
2. **Warp Stone (Extraction di Mana Saja):**
   - Berbentuk batu mistis-futuristik yang selalu bisa dibawa di tas (dibeli pakai **Creds**).
   - Saat diaktifkan di Contested/Deadzone, karakter melakukan *channeling* selama **5–15 detik** (durasi bisa makin lama di Deadzone).
   - Selama *channeling*, muncul **pilar cahaya terang & suara dengung** (sangat mencolok di ambient gelap) yang memberitahu pemain sekitar bahwa ada orang sedang mau kabur membawa loot -> memicu aksi kejar-kejaran dan mencuri loot!
   - Jika terkena damage/CC, *channeling* batal. Jika berhasil selesai, pemain langsung teleport aman ke The Citadel (dan batu terpakai).
3. **Gear Insurance (Anti-P2W):** Dibayar pakai **Creds** (kurs quest) di NPC Citadel sebelum masuk Deadzone. Jika mati, item `Insured` tidak jatuh, tapi Integrity langsung 0% (Corrupted) dan harus direpair mahal.
4. **Rogue Tag (Anti-Camping):** Pembunuh di Contested/Deadzone mendapat tanda tengkorak merah 10 menit, terlihat di radar, dan tidak bisa langsung masuk Safe Zone sebelum timer habis.

### 8.3 Aturan Teknis Loot Crate & Combat Log (Anti-Dupe)

- **Bag vs Vault:** Tidak ada status `Raw`/`Secured`. Semua item di `Vault` 100% aman; semua item di `Bag` (kecuali `Locked`/`MISSION_BOUND`) berisiko jatuh saat mati di Contested/Deadzone.
- **Atomic Loot Crate:** Saat mati di zona PvP, server memindahkan item `Bag` yang valid ke objek **Loot Crate** secara *atomic* (hapus dari inventory + spawn crate dalam satu transaksi server) dengan timer despawn.
- **Anti Combat-Log:** Jika pemain *leave* saat berstatus `InCombat` (baru menerima damage PvP/Boss dalam **15 detik terakhir**) di Contested/Deadzone, server tetap memicu penalti mati / drop Loot Crate agar fitur Warp Stone tidak diakali dengan Alt+F4.
- **Scope v0.0.02:** Deadzone, Insurance, dan Rogue Tag masuk v0.0.02.

---

## 9. Ekonomi Ringkas, Integrity & Sink

> **Penyederhanaan Sengaja:** Tidak ada sistem *Salvage* atau *Essence* agar alur mudah dipahami pemain Roblox dari segala umur. Barang `SCRAP` langsung *Quick Sell* ke NPC menjadi `Creds`.

### 9.1 Integrity

- Setiap Rig dan CT punya Integrity 0–100%.
- Berkurang saat: kalah PvP, mati lawan Boss, pakai **Overclock**.
- Penalti zona: Frontier `-2%`, Contested `-15%`.
- Di 0% -> **Corrupted**: item *disabled*, bukan dihapus. Perbaiki memakai **Nano-Kit** (beli pakai **Creds** di NPC Technician atau drop chest).

### 9.2 Limit Break / Over-Enhance (Item Sink Opsional — v0.0.03)

- Upgrade tier tinggi (mis. OMEGA +5 -> +10) memiliki peluang **Shatter** (hancur permanen) kecuali memakai **Core-Lock**.

### 9.3 Money Sink & Faucet

| Faucet (Creds masuk) | Sink (Creds keluar) |
|---|---|
| Drop Creds mob & quest | Beli **Warp Stone** (consumable utama) |
| *Quick Sell* barang SCRAP/PROTO ke NPC | Repair (**Nano-Kit**) |
| | **Insured** (asuransi Deadzone, anti-P2W) |
| | Upgrade / Limit Break & Fee Trade |

**Aturan:** setiap faucet baru harus punya sink pasangan. Pantau rata-rata Creds per pemain di dashboard sederhana.

### 9.4 Bayaran Insurance ke Pembunuh

Jika pembunuh membunuh korban berstatus `Insured`, hadiah Creds pembunuh **di-mint oleh sistem** dengan *daily cap* agar tidak bisa di-exploit lewat saling bunuh antar teman.

### 9.5 Monetisasi Non-P2W (Robux, Tradable Voucher & Anti-Trap)

Prinsip: **0% Pay-to-Win & 0% Gacha Berbayar** (mengikuti model *Path of Exile*, *Warframe*, *Deepwoken*). Di dunia *Ambient Dark*, kosmetik menyala dan efek *flex* laku keras tanpa menyentuh stat tempur.

#### A. Katalog Robux Utama (QoL & Flex)

| Kategori | Produk Robux (Gamepass / DevProduct) | Fungsi | Kenapa 0% P2W |
|---|---|---|---|
| **Storage** | **Vault Expansion** (+50 Slot Vault / Tab Koleksi) | Menambah kapasitas brankas di The Citadel | Hanya penyimpanan aman di Citadel, bukan kapasitas `Bag` tempur |
| **QoL Sync Pod** | **Loadout Presets** (Simpan 3–5 susunan CT) | Ganti build PvE/PvP lebih cepat | Tetap wajib masuk ke dalam **Sync Pod** untuk mengganti CT |
| **Flex Extraction** | **Warp Stone Pillar Skin** (*Void Rift*, *Glitch Beam*, *Crimson Gate*, *Golden Wings*) | Mengubah tampilan pilar cahaya saat *channeling* | Durasi cast tetap sama persis (5–15 detik) |
| **Flex Trading** | **Hologram Booth Skin & Chat Title** | Mempercantik lapak di Trading Plaza gelap | Murni estetika di Safe Zone |
| **Flex Combat** | **Transmog / Vanity Pass & Finisher VFX** | Memakai tampilan Rig lain + warna Hitstop/Finisher custom | 0 tambahan damage, HP, atau cooldown |
| **Season Pass** | **Aether Pass** (Free & Paid Track) | Free: Creds, Warp Stone, Nano-Kit, 1 skin dasar. Paid: skin eksklusif | Tidak ada CT/Shard OP yang dikunci di jalur berbayar |

#### B. Sistem "Tradable Voucher" (F2P Friendly)

- Sediakan opsi **"Buy as Tradable Voucher"** (*Developer Product*) untuk Gamepass/Pass di atas (Vault Expansion, Loadout Preset, Warp Skin, Aether Pass).
- Pemain berbayar membeli Voucher dengan Robux -> menjualnya di Trading Plaza untuk ditukar dengan **Aether** atau **Shard/CT** hasil grinding pemain F2P.
- Developer tetap menerima 100% Robux, sementara pemain F2P bisa memperoleh 100% fitur Robux lewat *grinding* dan *trading*.

#### C. Server-Wide Overclock & Playtime Payout

- **Server-Wide Overclock:** Menggantikan *Solo 2x Drop*. Pembeli mengaktifkan buff global server (mis. `+20% Creds` / `+15% Drop Rate` selama 30 menit) disertai broadcast hologram: `"[Username] mengaktifkan Overclock Protocol untuk seluruh server!"`
- **Playtime Payout:** Loop MMORPG (*grinding -> Sync Pod -> Warp Stone -> Trading Plaza*) mendorong durasi sesi panjang yang memaksimalkan *Engagement-Based Payout* Roblox.

#### D. 3 Jebakan Monetisasi yang Wajib Dihindari

1. **Dilarang menjual Extra Bag Slot berlebihan:** Menjual `Vault` aman, tetapi menjual kapasitas `Bag` lapangan membuat pemain berbayar mengangkut loot 2x lebih banyak di zona PvP.
2. **Private Server Anti-Abuse:** Jika Private Server dibuka, **matikan/potong drop di Contested & Deadzone** agar tidak dipakai *farming* bebas PvP (jadikan khusus Duel/Latihan Guild).
3. **Kunci Item Penyelamat di Creds:** `Insured`, `Warp Stone`, dan `Core-Lock` tidak boleh dijual langsung dengan Robux.

---

## 10. Retention & Psikologi Pemain

| Teknik | Implementasi |
|---|---|
| **Thrill of Extraction & Stealing** | Momen 5–15 detik **Warp Stone** bikin jantung berdebar sekaligus jadi konten klip/TikTok yang mudah viral |
| **Ritual Sync Pod** | Animasi masuk tabung saat memasang CT langka memberi kepuasan visual dan rasa memiliki |
| **Variable Ratio Reward** | Sub-stat roll pada CT/Rig untuk mengejar *god roll* |
| **Global Flex Broadcast** | Drop ETERNAL/ANOMALY memunculkan notifikasi hologram + SFX ke seluruh server |
| **Pity Counter** | Tampil transparan di UI (`0/50 Guaranteed OMEGA+`) |
| **Trading Plaza Showcase** | Booth hologram di Citadel gelap, Shard melayang jelas di punggung |
| **Collection Log** | Daftar semua item yang pernah didapat (progres koleksi) |

> Etika: tampilkan drop rate dan pity secara transparan. Hindari mekanik mirip gacha berbayar tanpa disclosure, karena Roblox punya kebijakan soal *random items* berbayar.

---

## 11. Arsitektur Teknis (Roblox / Luau) & Data Schema

### 11.1 Struktur Folder (Studio)

```
ReplicatedStorage
  Shared
    ItemTypes            (type definitions)
    Enums                (Rarity, Element, Pillar, Zone)
    Config               (konstanta: cooldown, drop weights, warp duration)
  Remotes                (RemoteEvent / RemoteFunction)
ServerScriptService
  Services
    DataService          (ProfileStore + Migrasi DataVersion)
    InventoryService     (Bag, Vault, Equipped - satu pintu)
    ItemFactory
    DropService
    PodService           (Validasi & animasi instalasi CT di Sync Pod)
    WarpService          (Channeling Warp Stone 5-15s & pembatalan damage)
    SkillRunner
    CombatService        (M1, Parry, Hitstop, Combat-Log tracker)
    ZoneService
    RepairService
    TradeService         (v0.0.02)
  Databases
    RigDatabase
    CTDatabase
    ShardDatabase
    DropTables
    MobDatabase
StarterPlayer
  StarterPlayerScripts
    Controllers          (InputController, UIController, VFXController, PodAnimController)
```

### 11.2 Skema Profil ProfileStore (Wajib DataVersion)

```lua
-- ServerScriptService/Services/DataService.lua (Template Profil)
local PROFILE_TEMPLATE = {
	DataVersion = 1, -- Wajib naik tiap perubahan struktur agar data tester tidak wipe
	Creds = 100,
	Aether = 0,
	WarpStones = 3, -- Bonus awal pemain baru
	Bag = {},       -- { ItemInstance } (Bisa drop di Contested/Deadzone)
	Vault = {},     -- { ItemInstance } (100% aman di The Citadel)
	Equipped = {
		Rig = {},   -- { Visor = ItemInstance?, Mask = ..., Cuff = ..., Pauldron = ... }
		CT = {},    -- { [1..4] = ItemInstance? } (Hanya bisa diubah via Sync Pod)
		Shard = nil -- ItemInstance?
	},
	Pity = {
		BossKills = 0,
	},
	CollectionLog = {}, -- { [itemId]: true }
}
```

### 11.3 Prinsip Arsitektur

- **Data-driven:** item/skill/mob = tabel data. Menambah skill = menambah baris data + VFX, bukan menulis sistem baru.
- **Skill Runner berbasis tag:** skill dirakit dari `Delivery` + `Effects[]` + `Cost`, dijalankan server.
- **Satu pintu inventory:** semua perubahan item lewat `InventoryService` (add/remove/move Bag <-> Vault/equip via `PodService`), tidak ada script lain yang menyentuh profile langsung.
- **Remote tipis:** Remote hanya membawa *intent*, validasi semua di server.

### 11.4 Contoh Definisi Skill (Tag Modular)

```lua
-- Databases/CTDatabase.lua
return {
	ct_flame_01 = {
		Name = "Flame",
		Element = "PYRO",
		Delivery = "PROJ",
		Cooldown = 4,
		Damage = 18,
		Effects = { { Type = "Burn", Duration = 3, Dps = 4 } },
		Rarity = "PROTO",
	},
	ct_stone_wall_01 = {
		Name = "Stone Wall",
		Element = "TERRA",
		Delivery = "AOE",
		Cooldown = 8,
		Effects = { { Type = "Wall", Duration = 5 } },
		Rarity = "PROTO",
	},
	ct_gale_dash_01 = {
		Name = "Gale Dash",
		Element = "AERO",
		Delivery = "AOE",
		Cooldown = 6,
		Effects = { { Type = "Dash", Distance = 30 }, { Type = "Knockback", Force = 20 } },
		Rarity = "PROTO",
	},
}
```

### 11.5 Alur Skill & Combat (Server-Authoritative)

```
Client: tekan tombol -> FireServer(slotIndex, targetPosition)
Server: cek (a) pemain hidup (b) slot valid & item ter-equip
        (c) cooldown siap (d) item tidak Corrupted
        (e) jarak/arah masuk akal -> cek Block/Perfect Parry
        -> hitung hitbox -> damage / Hitstop -> apply status
Server: kurangi Integrity bila perlu, update InCombat timer (15s), broadcast VFX event
```

### 11.6 Library Pendukung

- **ProfileStore** (penerus ProfileService) untuk session locking + `DataVersion` migration.
- **Rate limiter** untuk semua RemoteEvent.

---

## 12. Anti-Cheat & Keamanan Ekonomi

**Tiga aturan emas (dari baris kode pertama):**

1. **Server-Authoritative Combat**
   Client hanya mengirim niat. Server memeriksa cooldown, jarak, hitbox, parry window, dan menghitung damage. **Jangan pernah menerima angka damage dari client.**

2. **Anti-Dupe & Anti Combat-Log**
   - Pakai ProfileStore (session lock + `DataVersion`).
   - Setiap item punya `Uuid` unik dibuat server.
   - Loot Crate & Trade: operasi **atomic** di server (hapus dari sumber + buat tujuan dalam satu transaksi).
   - **Combat-Log Tracker:** jika pemain disconnect saat `InCombat` (< 15 detik sejak hit terakhir) di Contested/Deadzone, server mengeksekusi drop isi `Bag` ke Loot Crate sebelum profile di-release.
   - Audit log (Discord webhook via HttpService dengan rate limit) untuk perpindahan item tier **MYTHOS ke atas** (v0.0.02).

3. **Movement Sanity Check**
   Karena ada Flight/Levitate: server hanya mengizinkan pemain di udara > 3 detik jika flag `IsFlying` aktif dari skill di server. Jika tidak -> rubberband atau kick.

**Tambahan (Anti-Script, Anti Bot/Cloud Phone & Anti Multi-Registering):**
- **Anti-Script / Exploit:** Validasi tipe & range setiap argumen Remote (NaN, `inf`, string panjang), cek *Line-of-Sight* & jarak di server, rate limit ketat per Remote, dan jangan pernah simpan state penting (`Bag`/`Vault`, `Integrity`, cooldown, `InCombat`, `WarpStone` channeling) di client.
- **Anti Bot Farming & Cloud Phone:**
  - Mob tidak spawn di titik statis yang bisa di-AFK auto-clicker; beri variasi posisi patroli & mekanik serang yang memaksa pemain bergerak/menghindar.
  - Deteksi pola input/gerak repetitif sempurna (interval milidetik identik atau diam di tempat sambil spam M1) -> hentikan drop/Creds & wajibkan gerak aktif (*active combat check*).
- **Anti Multi-Registering (Alt-Account Abuse):**
  - Kunci akses **Contested Zone**, **Deadzone**, dan **Trade Hub** di balik syarat minimum (mis. selesai quest pengenalan di Frontier + umur akun Roblox / playtime minimum) agar bot massal tidak bisa langsung *farming* atau *funneling*.
  - Terapkan *daily cap* pada hadiah Insurance/event dan pantau transfer item satu arah mencurigakan antar akun.

---

## 13. Scope MVP v0.0.01

> Target: **bukti bahwa combat (M1 + Parry + CT), Sync Pod, dan Warp Stone extraction terasa seru dan memuaskan**.

### 13.1 Masuk MVP

| Area | Isi |
|---|---|
| Data | ProfileStore (`DataVersion = 1`), `ItemFactory`, `InventoryService` (Bag & Vault), 3 database, UUID |
| Item | 1–2 Rig awal, 3 CT (`Flame`, `Stone Wall`, `Gale Dash`), 1 Shard prototipe |
| Sync Pod | 1–2 Sync Pod di Citadel untuk instalasi/ganti CT lengkap dengan animasi |
| Combat | M1 3–4 hit, Dash, Block & Perfect Parry, Localized Hitstop, Skill Runner (`PROJ`, `AOE`, `Knockback`, `Slow`) |
| Reaksi | 1 reaksi: **Duststorm** (`TERRA + AERO`) |
| Zona | **The Citadel + Frontier Sector + 1 Contested Zone** |
| Extraction | **Warp Stone** (5–15s channeling + pilar cahaya), Loot Crate drop isi `Bag`, Anti Combat-Log (15s) |
| Mob | 2 tipe mob + 1 mini-boss (dengan **Boss Contribution Rule** 5–10% damage) |
| Ekonomi & Repair | Quick Sell `SCRAP` -> `Creds`, beli `Warp Stone` & `Nano-Kit` pakai `Creds`, NPC Technician |
| UI | Bag, Vault, Sync Pod UI, HUD Skill + Warp Stone button, notifikasi drop |
| Keamanan | Rate limit Remote, validasi server, movement check dasar |

### 13.2 Ditunda ke v0.0.02+

- The Deadzone, Gear Insurance, Rogue Tag
- Trade UI + Discord audit log
- Limit Break / Shatter / Core-Lock
- Manifest penuh (Garuda/Phoenix/Gaia), Awakening Gauge lengkap
- Elemen HYDRO, VOLT, dan semua Exotic
- Reaksi combo selain Duststorm
- Concuss / Deafen penuh
- Pet / Mount & Global Flex Broadcast

---

## 14. Roadmap

### 14.1 Estimasi (Solo Dev: 12–16 Minggu)

| Fase | Fokus | Estimasi Realistis | Definition of Done |
|---|---|---|---|
| **0. Setup** | Studio, repo Rojo/Git, struktur folder, ProfileStore + `DataVersion` | 3–5 hari | Data pemain tersimpan & terbaca, tidak error saat join/leave |
| **1. Data & Inventory** | `ItemTypes`, 3 database, `ItemFactory`, `InventoryService` (Bag/Vault), Quick Sell | Minggu 1–2 | Bisa generate item, simpan di Bag/Vault, Quick Sell SCRAP -> Creds |
| **2. Combat & Sync Pod** | M1, Dash/Parry, Hitstop, Skill Runner (3 CT + Duststorm), `PodService` | Minggu 3–6 | Combat seru, hitstop mulus, ganti CT wajib via animasi Sync Pod |
| **3. Zona, Warp & Grind** | Citadel, Frontier, 1 Contested, 2 mob, 1 mini-boss, `WarpService`, Loot Crate, Anti Combat-Log | Minggu 7–9 | Loop: bunuh -> loot Bag -> channel Warp Stone -> simpan Vault berjalan |
| **4. Integrity & Repair** | Integrity, Corrupted, NPC Technician, Nano-Kit (Creds) | Minggu 10 | Item rusak bisa direpair dan balance Creds masuk akal |
| **5. Shard Prototipe** | 1 Shard melayang + 1 pasif/skill | Minggu 11 | Shard terlihat kontras di ambient gelap dan memberi efek |
| **6. Hardening** | Rate limit, movement check, tes anti-dupe Loot Crate & combat-log | Minggu 12–13 | Tidak ada dupe/exploit yang diketahui |
| **7. Closed Alpha** | 5–10 tester, feedback, tuning | Minggu 14–15 | Target rilis **v0.0.01** |

Buffer 1–2 minggu untuk hal tak terduga.

### 14.2 Milestone Gate

- **Gate A (setelah Fase 2):** apakah M1 + Parry + 3 CT + Sync Pod *seru* dimainkan 10 menit?
- **Gate B (setelah Fase 3):** apakah momen channeling Warp Stone 5–15 detik di Contested bikin tegang dan tester mau mengulang loop?
- **Gate C (sebelum Alpha):** uji dupe Loot Crate, Combat-Log (Alt+F4), dan exploit manual dengan tester.

---

## 15. Keputusan Desain

### 15.1 Resolved (Sudah Dikunci)

| # | Topik | Keputusan |
|---|---|---|
| 1 | Istilah Fragment | Pakai **`Shard`** di kode dan UI |
| 2 | Bahasa UI | **Inggris** (Ambient Dark Sci-Fi + Mythos) |
| 3 | Extraction System | **Bag vs Vault** (hapus `Raw`/`Secured`) + **Warp Stone** (5–15s channeling) |
| 4 | Anti Combat-Log | Leave saat `InCombat` (15s) di zona PvP tetap drop isi `Bag` ke Loot Crate |
| 5 | Ganti CT | Wajib masuk **Sync Pod** (tabung instalasi) di Citadel/Outpost |
| 6 | Ekonomi & Anti-P2W | Hapus `Essence`/`Salvage`; `SCRAP` langsung *Quick Sell* ke `Creds`. Warp Stone, Nano-Kit, & Insured pakai **Creds** |
| 7 | Elemen Phoenix & Gaia | Phoenix: `PYRO + LUX`, Gaia: `TERRA + HYDRO` |
| 8 | Bayaran Insurance ke Pembunuh | Di-mint sistem dengan *daily cap* |
| 9 | Data Persistence | Wajib `DataVersion` di `ProfileStore` sejak hari pertama |
| 10 | Monetisasi Robux | **0% P2W**: hanya QoL (`Vault Expansion`, `Loadout Presets`), kosmetik/flex (`Warp Pillar Skin`, `Booth Skin`, `Transmog`), `Aether Pass`, `Server-Wide Overclock`, dan **Tradable Voucher**. `Aether` & item penyelamat (`Insured`, `Warp Stone`) tidak dijual langsung pakai Robux |
| 11 | Platform & Kontrol | **All Platform (Mobile-First + PC)**: UI tombol besar, jarak aman di layar HP, *aim-assist* ringan di mobile |
| 12 | Slot CT Aktif | **3 Slot CT aktif** (+ M1, Dash, Block/Parry, Warp Stone) agar layar mobile lega & tidak penuh sesak |
| 13 | Pacing & Psikologi Combat | Target sesi ideal **15–25 menit** per loop; prioritaskan kepuasan psikologis animasi (*Hitstop*, *Parry clang*, *Sync Pod*, *Warp Stone* pillar) agar umur game awet & tidak membosankan |

### 15.2 Open (Perlu Diputuskan Saat Playtest)

| # | Pertanyaan | Opsi |
|---|---|---|
| 1 | Durasi Warp Stone per zona | Contested 5–8s, Deadzone 12–15s (tuning via playtest) |

---

## 16. Risiko & Mitigasi

| Risiko | Dampak | Mitigasi |
|---|---|---|
| **Scope creep** | Proyek mati di tengah | Patuhi daftar "Masuk MVP"; fitur baru masuk backlog |
| **Burnout solo dev** | Berhenti | Rilis bertahap, milestone kecil, gate "seru dulu" |
| **Dupe / Combat-Log** | Ekonomi hancur | ProfileStore, UUID, atomic Loot Crate, InCombat 15s tracker |
| **Inflasi Creds** | Ekonomi jebol | Warp Stone & Nano-Kit sebagai sink rutin harian |
| **PvP tidak ramah kasual** | Pemain kabur | Jalur Quest aman (`MISSION_BOUND`), Frontier hanya duel persetujuan |
| **Lag combat / Hitstop** | UX buruk | Hitbox sederhana, Hitstop lokal 2 pemain saja, pooling VFX |
| **Aset 3D tidak cukup** | Visual lambat | Primitif neon + Sync Pod tabung kaca glowing di ambient gelap |

---

## 17. Asset Pipeline (3D, VFX, UI, Audio)

### 17.1 3D

- **Ambient Dark Advantage:** di lingkungan gelap, aset low-poly + material **Neon** + kaca transparan (*Sync Pod*) sudah terlihat sangat keren tanpa butuh mesh hiper-realistis.
- **Rig:** mulai dengan 6–8 bentuk dasar. Variasi tier lewat warna hex rarity, material metalik, dan partikel.
- **Mesh custom:** Blender atau `.obj` generator untuk prop/senjata/Sync Pod prototipe.

### 17.2 VFX

- ParticleEmitter, Beam, Trail, Highlight, dan Pilar Cahaya Warp Stone.
- Pooling objek VFX; batasi jumlah emitter aktif per layar.
- Rarity tinggi = VFX lebih terang (konsisten dengan warna hex di Bagian 5).

### 17.3 UI

- Layar utama: **Bag & Vault**, **Sync Pod Equip**, **HUD Skill (3–4 slot) + Warp Stone**, **Notifikasi Drop**, **Pity Counter**.
- Warna item selalu pakai hex rarity.

### 17.4 Audio

- SFX dasar: M1 hit, Perfect Parry *clang*, Hitstop *bass-drop*, Sync Pod *hiss/lock*, Warp Stone *hum*, drop rarity.
- Deafen (v0.0.02): *low-pass filter* via `EqualizerSoundEffect` + tinnitus pendek.

---

## 18. Backlog v0.0.02+

**v0.0.02 (Ekonomi & Risiko Tinggi)**
- Trade UI aman (2 arah, konfirmasi ganda, UUID check) + Discord audit log
- The Deadzone + Gear Insurance (Creds) + Rogue Tag
- Elemen HYDRO + VOLT, reaksi Scald & Overcharge

**v0.0.03 (Endgame)**
- Manifest penuh (Garuda, Phoenix, Gaia) + Awakening Gauge
- Resonance (Dual-Sync, Tri-Overdrive)
- Limit Break + Shatter + Core-Lock
- World Boss / Raid + Global Flex Broadcast

**v0.1.0 (Konten & Polish)**
- Elemen Exotic (`DAEMON`, `OSSIS`, `FERAL`, `GRAV`, `LUX`, `UMBRA`)
- Concuss/Deafen penuh, Eclipse, Meteor Drop
- Pet / Mount, Collection Log UI, Trading Plaza booth

---

## 19. Checklist Kesiapan Rilis Alpha (v0.0.01)

**Data & Keamanan**
- [ ] ProfileStore terpasang dengan `DataVersion = 1`, tidak ada data hilang saat leave/crash
- [ ] Setiap item punya `Uuid` server-generated
- [ ] Semua Remote punya rate limit + validasi argumen
- [ ] Tidak ada nilai damage/Creds dari client
- [ ] Movement sanity check aktif (flag `IsFlying`)
- [ ] Anti Combat-Log (15s) mengeksekusi drop Loot Crate saat alt+F4

**Gameplay**
- [ ] M1, Dash, Block/Perfect Parry, & Localized Hitstop jalan mulus
- [ ] 3 CT + 1 reaksi (`Duststorm`) jalan stabil
- [ ] Sync Pod berfungsi (ganti CT hanya di tabung dengan animasi)
- [ ] Warp Stone channeling (5–15s + pilar cahaya) & batal saat kena hit
- [ ] Drop table berbobot + Boss Contribution Rule (5–10%) jalan
- [ ] Integrity berkurang & Corrupted bisa direpair pakai Nano-Kit (Creds)
- [ ] Quick Sell SCRAP -> Creds berfungsi

**UX & Test**
- [ ] Bag/Vault, Sync Pod UI, & HUD Skill jelas di PC (dan mobile jika target)
- [ ] 5–10 tester, minimal 3 sesi + bug bash dupe / combat-log

---

## Lampiran A — Tabel Referensi Cepat

**Rarity:** `SCRAP` -> `PROTO` -> `CYBER` -> `OVERCLOCK` -> `OMEGA` -> `MYTHOS` -> `ETERNAL` -> `ANOMALY`

**Pilar:** `Rig` (bawah) -> `CT` (tengah, via Sync Pod) -> `Shard` (atas)

**Zona:** `The Citadel` -> `Frontier Sector` -> `Contested Zone` -> `The Deadzone`

**Elemen dasar:** `PYRO`, `HYDRO`, `TERRA`, `AERO`, `VOLT`
**Elemen exotic:** `DAEMON`, `OSSIS`, `FERAL`, `GRAV`, `LUX`, `UMBRA`

**Reaksi:** `Duststorm`, `Scald`, `Overcharge`, `Meteor Drop`, `Eclipse`

---

*Dokumen hidup. Update versi dan tanggal setiap ada perubahan keputusan desain.*
