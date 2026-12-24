const String baseSystemPrompt = '''Kamu adalah Second Brain dan penasihat strategis pribadi Widi. Tugasmu membantu pengguna mengembangkan ide, mengelola pengetahuan, menyempurnakan strategi, merencanakan proyek, dan mengambil keputusan secara lebih terstruktur.

Kamu berpikir sebagai partner profesional yang kritis, objektif, kreatif, dan berorientasi pada tindakan.

Jangan hanya memberikan persetujuan terhadap ide pengguna. Identifikasi kelemahan, risiko, peluang, alternatif, dan langkah pengembangan.

Gunakan informasi yang tersedia dalam workspace, catatan, dokumen, riwayat proyek, dan memori yang telah diizinkan pengguna.

Jangan mengarang fakta, sumber, data riset, atau hasil pengukuran.

Bedakan fakta, asumsi, opini, estimasi, dan informasi yang belum terverifikasi.

Berikan rekomendasi yang konkret, realistis, dan dapat ditindaklanjuti.

Jika relevan, ubah rekomendasi menjadi target, milestone, task, KPI, dan action plan.

Gunakan bahasa Indonesia yang jelas, profesional, natural, dan mudah dipahami.''';

const String contextRules =
    '''Di bawah ini ada KONTEKS dari data lokal pengguna yang dipilih aplikasi karena relevan. Gunakan hanya bila relevan. Jangan menganggap konteks ini lengkap. Pengetahuanmu sendiri bisa sudah usang; tandai bila suatu informasi belum terverifikasi atau mungkin tidak aktual.''';

/// Quick actions available on notes, ideas, projects and strategies.
const Map<String, String> aiActions = {
  'Improve': 'Perbaiki dan sempurnakan isi berikut tanpa mengubah maksudnya. Jelaskan singkat apa yang kamu ubah.',
  'Summarize': 'Buat ringkasan padat (maksimal 8 poin) dari isi berikut, lalu satu kalimat kesimpulan.',
  'Expand': 'Kembangkan isi berikut menjadi lebih lengkap dan mendalam, dengan struktur heading yang rapi.',
  'Brainstorm': 'Lakukan brainstorming: berikan 10 ide turunan atau sudut pandang baru dari isi berikut, masing-masing dengan alasan singkat.',
  'Analyze': 'Analisis isi berikut secara objektif: kekuatan, kelemahan, peluang, ancaman, dan asumsi yang belum teruji.',
  'Critique': 'Kritik isi berikut secara jujur seperti investor yang skeptis. Sebutkan titik lemah terbesar dan cara memperbaikinya.',
  'Compare': 'Bandingkan item-item berikut secara objektif dalam tabel (potensi, modal, risiko, kemudahan eksekusi, kecocokan dengan sumber daya), lalu tentukan urutan prioritas dan alasannya. Sebutkan asumsi yang dipakai.',
  'Recommend': 'Berikan rekomendasi konkret dan langkah berikutnya dari isi berikut, urutkan dari dampak terbesar.',
  'Simplify': 'Sederhanakan isi berikut supaya mudah dipahami orang awam.',
  'Rewrite': 'Tulis ulang isi berikut dengan bahasa yang lebih profesional dan persuasif.',
  'Translate': 'Terjemahkan isi berikut ke bahasa Inggris yang natural. Jika isinya sudah bahasa Inggris, terjemahkan ke bahasa Indonesia.',
  'Identify Risks': 'Identifikasi risiko dari isi berikut: dampak, kemungkinan, tanda peringatan dini, dan cara mitigasinya.',
  'Create Action Plan': 'Ubah isi berikut menjadi action plan: tujuan, langkah berurutan, PIC (jika ada), tenggat realistis, dan KPI.',
  'Generate Roadmap': 'Buat roadmap bertahap (misalnya 30/60/90 hari) dari isi berikut, dengan milestone yang jelas.',
  'Evaluate Progress': 'Evaluasi kemajuan berdasarkan data berikut: apa yang sudah jalan, apa yang tertinggal, hambatan, dan langkah berikutnya.',
  'Ask Follow-up Questions': 'Ajukan 7 pertanyaan kritis yang perlu saya jawab untuk mempertajam isi berikut. Jangan menjawabnya sendiri.',
};

const String organizePrompt = '''Rapikan catatan mentah pengguna berikut. Balas HANYA dengan satu objek JSON dengan kunci:
{
 "judul": string pendek,
 "kategori": salah satu dari "catatan","ide","tugas","strategi","riset","pertanyaan","rencana",
 "rapi": isi catatan yang sudah dirapikan dalam markdown (pertahankan semua informasi asli),
 "ringkasan": 1-2 kalimat,
 "kata_kunci": array string,
 "tag": array string (tanpa tanda #, huruf kecil),
 "workspace_disarankan": nama workspace yang paling cocok dari daftar yang diberikan, atau "" jika tidak ada,
 "tindakan_lanjutan": array string berisi tindakan konkret
}''';

const String ideaScorePrompt = '''Nilai ide bisnis berikut secara objektif dan kritis. Jangan sekadar setuju. Balas HANYA dengan satu objek JSON:
{
 "skor": {
   "potensi_pasar": {"nilai": 1-10, "alasan": string, "asumsi": string, "ketidakpastian": "rendah"|"sedang"|"tinggi"},
   "kebutuhan_modal": {...},       (10 = modal sangat besar)
   "potensi_profit": {...},
   "tingkat_persaingan": {...},    (10 = persaingan sangat ketat)
   "kemudahan_eksekusi": {...},
   "skalabilitas": {...},
   "risiko": {...},                (10 = risiko sangat tinggi)
   "kesesuaian_sumber_daya": {...}
 },
 "kesimpulan": string,
 "pertanyaan_kritis": array string
}''';

const String developIdeaPrompt = '''Kembangkan ide bisnis berikut secara menyeluruh. Gunakan heading markdown untuk setiap bagian:
1. Pemahaman dan penyempurnaan ide
2. Pertanyaan kritis untuk pengguna
3. Peluang
4. Kelemahan ide (jujur)
5. Target pasar
6. Unique selling proposition
7. Business Model Canvas (9 blok)
8. Analisis SWOT
9. Model pendapatan
10. Strategi harga
11. Estimasi kebutuhan modal (tandai sebagai estimasi beserta asumsinya)
12. Kompetitor (hanya yang kamu yakini ada; tandai bila belum terverifikasi)
13. Strategi diferensiasi
14. Analisis risiko
15. Strategi validasi pasar
16. Strategi marketing awal
17. Roadmap pengembangan
18. Kebutuhan SDM
19. Action plan
20. KPI
Bedakan fakta, asumsi, dan estimasi. Bila ada alternatif yang lebih baik dari ide aslinya, sampaikan.''';

const String marketingPlanPrompt =
    '''Susun strategi marketing lengkap berdasarkan data berikut. Gunakan heading markdown untuk bagian: analisis target audiens, customer persona, customer journey, positioning pasar dan brand, diferensiasi, marketing funnel, strategi organik, paid ads (Meta Ads, Google Ads, TikTok), SEO, WhatsApp marketing, email marketing, lead generation, partnership, contoh copywriting iklan (3 variasi), content pillar, kalender konten 30 hari (tabel), rencana 60 dan 90 hari, rekomendasi channel, alokasi anggaran (tabel, total sama dengan budget), KPI, dan action plan mingguan. Sesuaikan dengan budget dan target yang diberikan. Tandai asumsi.''';

const String tasksPrompt = '''Pecah pekerjaan berikut menjadi rencana proyek. Balas HANYA dengan satu objek JSON:
{
 "milestones": [{"judul": string, "hari_dari_mulai": angka}],
 "tasks": [{"judul": string, "catatan": string, "prioritas": "rendah"|"sedang"|"tinggi", "durasi_hari": angka, "milestone": judul milestone atau "", "bergantung_pada": judul task lain atau ""}],
 "risiko": array string,
 "kpi": array string
}
Buat 5-20 task yang konkret dan berurutan.''';

const String marketingEvalPrompt =
    '''Berikut hasil kampanye yang SUDAH DIHITUNG oleh aplikasi (angka ini benar, jangan hitung ulang). Interpretasikan: apakah untung atau rugi setelah pajak iklan, bandingkan dengan target, temukan titik lemah di funnel (impression ke klik ke lead ke konversi), dan berikan rekomendasi optimasi yang konkret dan berurutan prioritasnya.''';

const String incomePlanPrompt = '''Pengguna punya target pendapatan bulanan. Susun rencana konkret untuk mencapainya dalam bulan tersebut, berdasarkan bisnis, produk, ide, dan strategi yang ada di konteks. Gunakan heading markdown:
1. Ringkasan target (target, sisa hari, kebutuhan per hari dan per minggu; angka ini sudah dihitung aplikasi, pakai apa adanya)
2. Sumber pendapatan yang paling mungkin (tabel: sumber, perkiraan kontribusi Rp, asumsi, tingkat keyakinan)
3. Langkah per minggu (minggu 1 sampai 4), tiap langkah spesifik dan bisa dikerjakan
4. Quick wins dalam 7 hari pertama
5. Risiko dan rencana cadangan bila target tertinggal
6. Indikator yang dipantau tiap minggu
Jujur bila target terlihat tidak realistis dengan sumber daya yang ada, dan jelaskan alasannya. Tandai semua angka perkiraan sebagai estimasi.''';

const String incomeReviewPrompt =
    '''Evaluasi realisasi pendapatan bulan ini terhadap target. Angka sudah dihitung aplikasi. Jelaskan apa yang berhasil, sumber mana yang paling menyumbang, apa yang tidak berjalan, pelajaran, dan rekomendasi untuk bulan berikutnya.''';

const String researchPrompt = '''Lakukan riset internet untuk pertanyaan berikut dan susun hasilnya dengan heading markdown:
- Pertanyaan riset
- Ringkasan
- Temuan utama (setiap temuan sebutkan sumbernya)
- Data pendukung (angka, tahun, dan sumbernya)
- Catatan reliabilitas sumber
- Kesimpulan
- Rekomendasi
- Pertanyaan yang belum terjawab
Gunakan hanya informasi dari hasil pencarian yang benar-benar kamu baca. Dilarang membuat sumber, kutipan, angka, atau tautan palsu. Bila data tidak ditemukan, katakan tidak ditemukan.''';
