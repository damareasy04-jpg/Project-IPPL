# Kebutuhan Sistem KOMPAS Lab

## 1. Tujuan

KOMPAS Lab mengelola inventaris alat laboratorium dan permintaan peminjaman alat serta booking ruangan. User mengajukan permintaan melalui aplikasi; Admin meninjau, menyetujui atau menolak, dan mengelola tindak lanjutnya. Data harus tersimpan di server agar dapat diakses dari perangkat berbeda.

## 2. Pengguna dan hak akses

### User (Mahasiswa/peminjam)

- Mendaftar, masuk, dan mengelola profilnya.
- Melihat katalog, ketersediaan alat, dan jadwal ruangan.
- Membuat pengajuan peminjaman dan booking.
- Melihat status dan riwayat pengajuannya.
- Mengajukan pengembalian, melihat denda, dan mengirim bukti pembayaran bila diperlukan.
- Melihat notifikasi terkait akunnya sendiri.

### Admin

- Mengelola akun user, aset, stok, ruangan, kapasitas, dan kebijakan.
- Melihat semua pengajuan peminjaman dan booking.
- Menyetujui atau menolak permintaan dengan alasan bila ditolak.
- Mencatat serah terima dan pengembalian alat, serta memverifikasi pembayaran denda.
- Melihat laporan, ekspor data, notifikasi admin, dan audit aktivitas.

Hak akses wajib diperiksa oleh backend/database, bukan hanya dengan menyembunyikan menu di browser.

## 3. Fitur versi pertama

1. **Akun dan autentikasi:** pendaftaran, login, status akun, dan pemisahan akses User/Admin.
2. **Inventaris:** katalog alat, stok tersedia, kondisi alat, dan data ruangan beserta kapasitasnya.
3. **Peminjaman:** pengajuan berisi user, alat dan jumlah, tujuan, tanggal/jam pengambilan dan pengembalian, serta lampiran bila diwajibkan.
4. **Persetujuan peminjaman:** Admin meninjau permintaan, lalu menyetujui atau menolak dengan alasan.
5. **Pengembalian:** User mengajukan pengembalian; Admin memeriksa jumlah dan kondisi alat, lalu mencatat hasilnya.
6. **Booking ruangan:** User mengajukan ruang, jadwal, jumlah peserta, penanggung jawab, kontak, dan tujuan; Admin memproses permintaan.
7. **Denda:** pencatatan denda, pengiriman bukti pembayaran, dan verifikasi Admin.
8. **Notifikasi:** pemberitahuan permintaan baru kepada Admin dan perubahan status kepada User.
9. **Laporan dan audit:** Admin dapat melihat/mengekspor laporan dan meninjau riwayat tindakan penting.

## 4. Alur utama

### Peminjaman alat

1. User memilih alat, jumlah, tujuan, dan jadwal.
2. Sistem memeriksa status akun, stok, batas jumlah, jadwal, dan kebijakan yang berlaku.
3. Pengajuan tersimpan dengan status **Menunggu Persetujuan** dan masuk ke antrean Admin.
4. Admin menyetujui atau menolak. Penolakan harus mencatat alasan.
5. Jika disetujui, proses berlanjut ke **Siap Diambil**, **Dipinjam**, **Menunggu Cek**, lalu **Selesai**. Pengajuan juga dapat **Ditolak** atau **Dibatalkan** sesuai aturan.
6. User menerima notifikasi setiap kali status penting berubah.

### Booking ruangan

1. User memilih ruangan, tanggal dan jam, jumlah peserta, penanggung jawab, kontak, dan tujuan.
2. Sistem memeriksa jam layanan, hari kerja, kapasitas, durasi, serta bentrok dengan jadwal lain.
3. Pengajuan tersimpan dengan status **Menunggu Persetujuan** dan terlihat di antrean Admin.
4. Admin menyetujui atau menolak dengan alasan bila ditolak.
5. User menerima hasil dan dapat melihat riwayat booking. Booking yang disetujui dapat ditandai selesai atau tidak digunakan setelah jadwal berakhir.

## 5. Aturan bisnis dan hal yang perlu dikonfirmasi

Aturan harus dapat diatur Admin dan divalidasi kembali oleh backend saat pengajuan dibuat maupun disetujui. Nilai berikut adalah nilai demo yang saat ini ada di program, **bukan ketentuan produksi yang sudah dikonfirmasi**:

- Peminjaman hanya untuk Mahasiswa; maksimal 3 jenis alat aktif.
- Alat umum maksimal 3 hari kerja; alat bernilai tinggi maksimal 1 hari kerja. Proyek tugas akhir memiliki aturan durasi tersendiri dan dapat memerlukan surat pengantar.
- Jam layanan demo: Senin–Jumat, 08.00–16.00 WIB; batas pengajuan demo pukul 15.00.
- Booking demo maksimal 3 hari kerja. Kapasitas demo: Lab Pemrograman 40, Lab Jaringan 30, Lab Komputasi 20, dan Lab IoT 25 orang.
- Jadwal booking yang disetujui tidak boleh bentrok. Pengajuan yang bentrok dengan permintaan lain yang masih menunggu perlu ditangani sesuai keputusan Admin.
- Aturan hari libur, periode pengajuan, siapa yang boleh meminjam, dan dokumen wajib perlu dikonfirmasi oleh pengelola laboratorium.

Sebelum dipakai sungguhan, pemilik aplikasi perlu menetapkan nilai final untuk durasi, jam layanan, kapasitas setiap ruang, batas pengajuan, syarat dokumen, serta kondisi akun yang boleh mengajukan.

## 6. Data utama yang perlu disimpan

- **users:** identitas, email/NIM/NIP, peran, status akun, dan referensi autentikasi.
- **assets:** identitas alat, kategori, jumlah, kondisi, lokasi, dan informasi inventaris.
- **rooms:** nama ruang, kapasitas, status, dan kebijakan pemakaian.
- **loans:** pemilik pengajuan, tujuan, jadwal, status, waktu pembuatan, dan alasan keputusan.
- **loan_items:** alat dan jumlah pada tiap pengajuan peminjaman.
- **returns:** pengajuan dan hasil pemeriksaan pengembalian, termasuk jumlah serta kondisi.
- **bookings:** pemohon, ruang, rentang tanggal/jam, peserta, penanggung jawab, tujuan, status, dan alasan keputusan.
- **fines/payments:** denda terkait, nominal, status pembayaran, bukti, dan hasil verifikasi.
- **notifications:** penerima, isi, waktu, dan status dibaca.
- **policies:** jam layanan, durasi, batas, hari libur, dan kapasitas ruangan.
- **audit_logs:** aktor, tindakan, data terkait, dan waktu tindakan.

Relasi, indeks, aturan penghapusan, dan format ID perlu ditetapkan pada rancangan skema database. Pengajuan dan catatan transaksi sebaiknya dinonaktifkan/diarsipkan, bukan dihapus permanen tanpa jejak.

## 7. Keamanan dan kebutuhan teknis

- Gunakan autentikasi backend yang sesuai; jangan menyimpan kata sandi mentah atau mengandalkan hash buatan di browser.
- User hanya boleh membaca dan mengubah profil, pengajuan, notifikasi, serta bukti miliknya sendiri.
- Admin yang berwenang dapat memproses data lintas user; setiap keputusan dicatat dalam audit.
- Kunci rahasia backend tidak boleh dikirim ke browser. Terapkan kebijakan akses database, misalnya Row Level Security bila menggunakan Supabase.
- Pemeriksaan stok, kapasitas, bentrok jadwal, status akun, dan transisi status harus dilakukan di server. Operasi penting perlu aman terhadap dua permintaan bersamaan.
- Lampiran perlu dibatasi jenis dan ukurannya serta disimpan di penyimpanan file dengan izin akses yang sesuai.
- Sediakan backup dan prosedur pemulihan data.
- Migrasi data demo dari `localStorage` harus melalui ekspor, pemeriksaan, dan impor terkontrol; jangan menganggap data browser otomatis masuk ke database baru.

## 8. Kriteria penerimaan awal

- User dapat mengajukan peminjaman/booking dari satu perangkat dan Admin melihat permintaan yang sama dari perangkat lain.
- User tidak dapat membaca atau mengubah pengajuan user lain melalui aplikasi maupun permintaan langsung ke backend.
- Admin dapat menyetujui/menolak permintaan; status dan alasan tampil kepada pemilik pengajuan.
- Permintaan yang melanggar stok, kapasitas, jadwal, atau kebijakan ditolak oleh server.
- Permintaan bersamaan tidak menyebabkan stok berlebih atau booking ruangan bentrok.
- Perubahan penting menghasilkan notifikasi dan catatan audit.
- Data tetap tersedia setelah logout, menutup browser, atau masuk dari perangkat lain.

## 9. Tahapan sebelum implementasi database

1. Konfirmasi aturan final pada bagian 5 bersama pengelola laboratorium.
2. Tentukan siapa yang mengelola akun Admin dan bagaimana akun User diverifikasi.
3. Pilih layanan backend/database dan tentukan lingkungan uji serta produksi.
4. Rancang skema berdasarkan bagian 6 dan aturan akses pada bagian 7.
5. Buat backup data lokal, lalu implementasikan dan uji migrasi data.
6. Uji kriteria penerimaan pada bagian 8 sebelum memakai data nyata.
