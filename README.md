# KOMPAS Lab

KOMPAS Lab adalah prototipe aplikasi inventaris laboratorium berbasis HTML, CSS, dan JavaScript. Halaman utama `index.html` memuat login bersama dan kedua dashboard.

## Menjalankan aplikasi

1. Buka folder proyek di Visual Studio Code.
2. Jalankan server web lokal dari folder proyek, misalnya menggunakan ekstensi Live Server, atau deploy folder ini sebagai situs statis.
3. Buka `index.html`. Jika konfigurasi Supabase sudah diisi, login, pendaftaran, katalog aset, dan alur peminjaman memakai Supabase. Jika belum, aplikasi berjalan dalam mode demo lokal.
4. Akun demo lokal hanya tersedia dalam mode tanpa konfigurasi Supabase.

## Struktur folder

- `index.html` — halaman login dan kerangka aplikasi.
- `src/js/` — kode JavaScript aplikasi: Admin, User, dan logika inti.
- `src/css/` — stylesheet aplikasi.
- `tests/` — tes otomatis Node.js.
- `supabase/` — fondasi migrasi database dan Edge Function.

## Menggunakan akun User dan Admin

Untuk memakai akun sungguhan, siapkan project Supabase mengikuti [panduan Supabase](supabase/README.md), jalankan skrip SQL berurutan sampai nomor 21, deploy Edge Function login, dan tetapkan satu profil terverifikasi sebagai Admin. Pengajuan peminjaman yang dibuat pengguna akan muncul di menu **Peminjaman** Admin dan keputusan Admin tersimpan untuk dilihat pengguna di perangkat lain.

Jangan masukkan data pribadi ke mode demo lokal. Sebelum memakai data nyata, pastikan konfigurasi Supabase, Auth, kebijakan RLS, dan akun Admin sudah diverifikasi.

## Fitur demo

- Katalog dan pengajuan peminjaman alat; mahasiswa dapat mengajukan beberapa jenis alat dalam satu pengajuan, sesuai batas jenis alat aktif yang berlaku. Sebelum dikirim, mahasiswa meninjau ringkasan setiap alat, jumlah, jadwal, dan tujuan. Surat pengantar tugas akhir wajib dilampirkan dan tersedia untuk diunduh Admin. Status pengajuan dapat dipantau di menu Peminjaman Saya; persetujuan menampilkan jadwal serta kode pengambilan, sedangkan penolakan disertai alasan di Riwayat Transaksi. Pengembalian harus diajukan pengguna per jenis alat dan jumlah unit sebelum Admin dapat memeriksa kondisi; tenggat dan denda tetap dihitung dari transaksi.
- Persetujuan booking ruang memeriksa ulang kapasitas, hari kerja, durasi, jam layanan, tanggungan akun, dan benturan pada hari kerja. Pembayaran denda yang ditolak dapat dikirim ulang oleh pengguna dengan alasan penolakan yang tercatat.
- Manajemen pengguna, aset, laporan, audit, impor CSV dengan laporan kesalahan per baris, serta backup manual. Pemulihan aset mencatat jumlah unit yang selesai diperbaiki; laporan tetap aktif jika pemulihan masih parsial. Laporan kehilangan wajib mencatat jumlah unit dan penyelesaian Admin (penggantian setara atau kompensasi); penggantian menambah stok, sedangkan kompensasi tidak mengembalikan unit yang hilang.
- Pengujian aturan inti dapat dijalankan dengan Node.js versi 18 atau lebih baru:

```powershell
node --test
```

## Batasan keamanan dan data

- Mode demo tanpa konfigurasi Supabase menyimpan data di `localStorage`, yang tidak tersinkron antarperangkat.
- Dengan Supabase, autentikasi dan data katalog/peminjaman tersimpan online. Booking ruangan, proses pengembalian, denda, laporan kendala, serta sebagian besar pengelolaan aset dan pengguna masih menggunakan penyimpanan lokal dan tidak tersinkron.
- Akun demo lokal tidak otomatis dipindahkan ke Supabase; pengguna perlu mendaftar ulang dan aset lokal disalin satu kali oleh Admin jika tabel aset masih kosong.
- 2FA, SSO, gateway email/WhatsApp, dan matriks hak akses belum diterapkan. Nilai matriks hak akses hanya merupakan referensi tampilan.
- Backup hanya dibuat ketika tombol backup manual ditekan. Salinan di dalam aplikasi tetap berada di browser yang sama; unduh backup dan simpan secara terpisah.

Aplikasi ini hanya untuk demonstrasi/tugas kuliah. Untuk penggunaan nyata, diperlukan backend dengan autentikasi dan otorisasi server, database terpusat, pemulihan sandi melalui token/OTP, serta backup otomatis di server.
