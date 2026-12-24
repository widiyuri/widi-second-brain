<p align="center"><img src="assets/brand/icon-macos-1024.png" width="140" alt="Widi Second Brain"></p>

# Widi Second Brain

**Think. Connect. Plan. Execute.**

Otak kedua pribadi untuk Android dan macOS: tempat menuangkan ide, menyusun strategi, mengelola proyek, mencatat target pendapatan, dan berdiskusi dengan AI (DeepSeek atau Google Gemini). Semua data tersimpan di perangkat. Tidak ada server, akun online, atau analytics.

## Unduh

Buka halaman [Releases](../../releases) lalu ambil:

| Perangkat | File |
|---|---|
| HP Android (hampir semua HP sekarang) | `WidiSecondBrain-v1.0.0.apk` (arm64, lebih kecil) |
| HP Android lama atau emulator | `WidiSecondBrain-v1.0.0-universal.apk` |
| Mac (macOS 12 ke atas, Apple Silicon dan Intel) | `WidiSecondBrain-v1.0.0.dmg` |

**Android:** buka file APK, izinkan "instal dari sumber ini" bila diminta.
**Mac:** buka DMG, seret ke Applications. Karena aplikasi belum ditandatangani Apple Developer, pembukaan pertama: klik kanan ikon aplikasi, pilih **Open**, lalu **Open** lagi. Kalau macOS menolak, buka System Settings > Privacy & Security, lalu tekan **Open Anyway**.

## Fitur fase 1

- **Beranda**: sapaan, ringkasan hari ini, statistik ide/proyek/strategi/tugas, target pendapatan bulan ini, deadline terdekat, grafik tugas selesai, ide yang belum disentuh, tombol "Apa yang dikerjakan hari ini?". Bagian beranda bisa diatur.
- **Multi-workspace** tanpa batas, dengan ikon, warna, profil bisnis, tujuan, memori AI, serta opsi "boleh dibaca AI" dan "privat".
- **Quick Capture & Inbox**: teks, ide mentah, link, checklist, pertanyaan, rencana. **AI Organize** merapikan, memberi judul, tag, ringkasan, saran workspace, dan tindakan lanjutan, selalu dengan pratinjau. Versi asli tetap di riwayat.
- **Smart Notes**: Markdown (heading, tebal, miring, garis bawah, daftar, checklist, tabel, kutipan, kode, link), `[[link antar catatan]]`, backlink, tag, folder, sematkan, favorit, privat, simpan otomatis, riwayat versi, ekspor Markdown/PDF.
- **Idea Lab**: data ide lengkap, **Develop with AI** (20 bagian: SWOT, Business Model Canvas, target pasar, USP, harga, modal, risiko, validasi, roadmap, SDM, action plan, KPI), **skor ide** 8 kriteria dengan alasan, asumsi, dan tingkat ketidakpastian, bandingkan ide, riset internet, jadikan proyek, ekspor PDF.
- **Marketing Lab**: data strategi, rencana AI lengkap (persona, funnel, Meta/Google/TikTok Ads, SEO, WhatsApp, email, kalender konten 30/60/90 hari, alokasi budget, KPI), catatan hasil kampanye dengan **pajak iklan (bawaan 11%)**, laba/rugi, ROAS, ROI, CTR, CPC, CPM, CPL, CAC dihitung program. AI hanya menafsirkan.
- **Proyek & tugas**: 10 status proyek, milestone, tugas, PIC, bobot, dependensi, tampilan List, Kanban, Kalender, progress otomatis/berbobot/manual, AI memecah proyek jadi tugas (pratinjau dulu), evaluasi progress, laporan PDF.
- **Target pendapatan bulanan**: misal Rp50 juta, catat pemasukan per sumber, realisasi vs target (grafik), kebutuhan per hari, status sesuai jalur/tertinggal, rencana AI "apa yang bisa aku lakukan", evaluasi akhir bulan, jadikan tugas.
- **AI Assistant**: banyak sesi, jawaban streaming, stop, jawab ulang, salin, simpan jadi catatan/ide/tugas/proyek/memori, konteks per workspace, mode **Riset web**, ekspor percakapan.
- **Menu aksi AI** di catatan, ide, proyek, strategi: Improve, Summarize, Expand, Brainstorm, Analyze, Critique, Compare, Recommend, Simplify, Rewrite, Translate, Find Related Notes, Identify Risks, Create Action Plan, Generate Roadmap, Evaluate Progress, Ask Follow-up Questions, Research, dan perintah sendiri.
- **Memori AI jangka panjang**: lihat, tambah, ubah, matikan, hapus. Pencarian konteks lokal (SQLite FTS5) hanya mengirim potongan yang relevan.
- **Pencarian global** semua data, filter jenis dan workspace, pencarian terakhir.
- **Pengingat lokal**: tenggat tugas, deadline proyek (hari H dan H-3), rencana harian, weekly review, ide yang terlantar.
- **Keamanan**: PIN, sidik jari/Touch ID, kunci otomatis, catatan & workspace privat, API key di Keystore/Keychain.
- **Sinkron Wi-Fi manual** antara HP dan Mac, terenkripsi.
- **Backup & restore** terenkripsi password (semua data atau per workspace), ekspor JSON, CSV, Markdown, PDF.
- Mode gelap dan terang, tampilan HP, tablet, dan jendela Mac.

## Mengatur AI

Buka **Pengaturan > AI**.

1. Pilih penyedia: **DeepSeek** atau **Google Gemini**.
2. Tempel API key milikmu
   - DeepSeek: buat di platform.deepseek.com (API Keys). Perlu saldo.
   - Gemini: buat di aistudio.google.com (Get API key).
3. Tekan **Simpan & tes koneksi**. Aplikasi mengambil daftar model dari key-mu. Bila model yang dipilih tidak tersedia, aplikasi pindah otomatis ke model lain.

Detail teknis (dari dokumentasi resmi, Desember 2026):

| | DeepSeek | Gemini |
|---|---|---|
| Base URL | `https://api.deepseek.com` | `https://generativelanguage.googleapis.com/v1beta/openai` |
| Model bawaan | `deepseek-flash` (ada juga `deepseek-v4-pro`) | `gemini-3.8-flash` |
| Chat | `/chat/completions` (streaming) | lapisan OpenAI-compatible |
| Riset web | alat bawaan `deepseek_web_search` + `deepseek_read_url` | Google Search grounding (`generateContent`) |
| Mode berpikir | `thinking: enabled/disabled` | `reasoning_effort` (Gemini 3 tidak bisa dimatikan) |

Pengaturan lain: mode berpikir, temperature, maks token, batas waktu, jumlah konteks, **batas biaya harian**, harga per juta token untuk estimasi biaya, statistik pemakaian.

**Privasi AI**: AI dipanggil hanya saat kamu menekan tombol AI. Sebelum dikirim, aplikasi menampilkan data apa saja yang ikut dan kamu bisa menghapus centangnya. Catatan privat dan workspace yang dikunci tidak pernah dikirim. API key tidak ikut sinkron atau backup.

**Riset web**: AI mencari dan membaca halaman publik melalui alat bawaan penyedia. Sumber yang dilaporkan penyedia ditampilkan sebagai link. Hasil riset disimpan sebagai catatan di folder Riset. Riset lebih mahal dari chat biasa karena hasil pencarian dihitung sebagai token input. Tidak bisa membaca halaman yang perlu login.

## Sinkron Wi-Fi

1. Sambungkan HP dan Mac ke **Wi-Fi yang sama**.
2. Di salah satu perangkat: **Pengaturan > Sinkron Wi-Fi > Terima > Mulai menerima**. Muncul kode 6 angka dan alamatnya.
3. Di perangkat lain: **Sinkron Wi-Fi > Kirim**, ketik kodenya, lalu pilih perangkat yang muncul, atau ketik alamatnya (misal `192.168.1.10:47821`).
4. Data dua arah digabung. Bila satu data diubah di dua perangkat sejak sinkron terakhir, versi terbaru dipakai dan versi lainnya disimpan di **Riwayat bentrok** (bisa dipulihkan).

Cara kerjanya: perangkat penerima membuka server kecil di port 47821 hanya selama halaman Terima terbuka, dan mengumumkan diri lewat broadcast UDP port 47822. Semua isi dienkripsi AES-256-GCM dengan kunci turunan PBKDF2 dari kode 6 angka. Salah kode 5 kali, server berhenti. Penghapusan ikut tersinkron (soft delete).

Di Mac, bila macOS bertanya izin jaringan lokal, pilih Izinkan. Beberapa router (Wi-Fi tamu, "AP isolation") memblokir koneksi antar perangkat; pakai Wi-Fi rumah atau hotspot HP.

## Build sendiri

Butuh Flutter 3.50.4, Android SDK (untuk APK), dan Xcode 16+ di Mac (untuk aplikasi Mac).

```bash
flutter pub get
flutter test                      # uji unit dan uji tampilan
flutter build apk --release       # APK
flutter build appbundle --release # Android App Bundle (AAB) untuk Google Play
flutter build macos --release     # aplikasi Mac
```

Uji di Linux memakai SQLite sistem (`sudo apt install libsqlite3-dev`). Tangkapan layar uji: `WSB_SCREENSHOTS=1 flutter test --update-goldens`, hasilnya di `build/screens/`.

### Tanda tangan rilis Android

Tanpa konfigurasi, build memakai kunci debug. CI menyimpan kunci itu di cache supaya APK baru bisa dipasang menimpa yang lama. Untuk Google Play, buat keystore sendiri lalu isi `android/key.properties` (jangan di-commit):

```
storeFile=/path/ke/upload-keystore.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

atau variabel lingkungan `WSB_KEYSTORE_PATH`, `WSB_KEYSTORE_PASSWORD`, `WSB_KEY_ALIAS`, `WSB_KEY_PASSWORD`. Kemudian `flutter build appbundle --release` dan unggah AAB ke Play Console.

Catatan: APK yang ditandatangani kunci berbeda tidak bisa memperbarui APK lama; hapus dulu aplikasi lama (backup datanya dulu).

### CI

`.github/workflows/build.yml` menjalankan analisis dan uji, build APK + AAB (Ubuntu) dan aplikasi Mac + DMG (macOS 15), lalu mem-publish ke GitHub Releases. Push ke `main` membuat pra-rilis `build-N`; tag `v*` membuat rilis resmi.

## Arsitektur

```
lib/
  main.dart, app.dart          start, tema, kunci
  core/
    db.dart                    SQLite: skema, migrasi, CRUD, FTS5, merge sinkron
    app_state.dart             Riverpod, pengaturan, penyimpanan aman
    metrics.dart               hitungan pasti: kampanye, progress, skor, target
    crypto.dart                AES-256-GCM + PBKDF2 (backup, sinkron, PIN)
    sync.dart                  server/klien sinkron Wi-Fi
    backup.dart                backup/restore, CSV, PDF
    notifications.dart         pengingat lokal
  ai/
    ai_client.dart             DeepSeek & Gemini (streaming, JSON, riset web, fallback model)
    ai_service.dart            konteks RAG, privasi, biaya, output terstruktur
    prompts.dart               system prompt dan prompt fitur
  ui/
    shell.dart, widgets.dart, ai_widgets.dart, lock.dart
    pages/                     beranda, workspace, catatan, ide, marketing, proyek, target, AI, pencarian, pengaturan, sinkron
test/                          uji inti dan uji tampilan
```

Teknologi: Flutter, Riverpod, SQLite (`sqlite3` + FTS5), Dio, flutter_secure_storage, local_auth, flutter_local_notifications, pdf, fl_chart, table_calendar, gpt_markdown, cryptography.

### Skema database

Semua tabel yang disinkron memiliki `id` (UUID), `created_at`, `updated_at`, `deleted`.

| Tabel | Isi |
|---|---|
| workspaces | nama, deskripsi, ikon, warna, profil bisnis, tujuan, ai_allowed, is_private |
| notes | catatan dan Inbox: judul, isi Markdown, tag, folder, pin, favorit, privat, sumber link |
| version_history | versi lama catatan |
| ideas | data ide, status, prioritas, analisis AI, skor AI (JSON) |
| marketing_strategies | data strategi, rencana AI |
| campaigns | hasil kampanye: biaya, pajak %, impression, klik, lead, konversi, omzet, target ROAS |
| projects | data proyek, status, deadline, mode progress, sumber (ide/strategi/catatan/target) |
| milestones, tasks | milestone; tugas dengan status, prioritas, tenggat, bobot, PIC, dependensi, milestone, pengingat |
| income_targets, income_entries | target pendapatan per bulan; pemasukan per tanggal dan sumber |
| ai_sessions, ai_messages | riwayat percakapan AI |
| ai_memories | memori AI per workspace, bisa dinonaktifkan |
| ai_usage | token dan estimasi biaya per panggilan |
| activity_logs | riwayat aktivitas |
| sync_conflicts | versi yang kalah saat sinkron |
| app_settings | pengaturan lokal perangkat (tidak disinkron) |
| search_index | FTS5 untuk pencarian dan konteks AI |

Migrasi bersifat aditif: kolom baru ditambahkan otomatis saat aplikasi versi baru membuka database lama.

## Belum ada di versi ini (rencana fase 2 dan 3)

Belum dibuat, jadi tidak ada tombolnya di aplikasi:

- Multi-perspective analysis dan Simulate Board Meeting (persona AI)
- Decision Journal
- Impor dan analisis dokumen (PDF, DOCX, XLSX, gambar) dan OCR
- Lampiran gambar, file, dan rekaman suara di catatan
- Knowledge Graph interaktif
- Research Hub sebagai modul terpisah dengan Search API pihak ketiga (Brave/Tavily); riset web dasar sudah ada lewat DeepSeek/Gemini
- Pencarian semantik dengan embedding lokal
- Timeline/Gantt chart
- Goal management lanjutan dan review harian/mingguan/bulanan otomatis
- Bahasa Inggris
- Enkripsi seluruh database (sekarang dilindungi sandbox aplikasi; API key dan PIN di Keystore/Keychain)

## Lisensi

Hak cipta © 2026 Widi. Semua hak dilindungi.
