# KOMPAS Lab

KOMPAS Lab adalah prototipe aplikasi inventaris laboratorium berbasis HTML, CSS, dan JavaScript. Halaman utama `index.html` memuat login bersama dan kedua dashboard.

## Menjalankan aplikasi

1. Buka folder proyek di Visual Studio Code.
2. Jalankan server web lokal dari folder proyek, misalnya menggunakan ekstensi Live Server, atau deploy folder ini sebagai situs statis.
3. Buka `index.html`. Konfigurasi lokal Supabase dikosongkan, sehingga aplikasi berjalan dalam mode lokal dan data disimpan di browser. Untuk deploy Vercel dengan Supabase, isi Environment Variables sesuai bagian deployment di bawah.
4. Akun demo lokal hanya tersedia dalam mode tanpa konfigurasi Supabase.

## Struktur folder

- `index.html` — halaman login dan kerangka aplikasi.
- `src/js/admin/` — panel Admin.
- `src/js/app/` — logika inti dan portal User.
- `src/js/config/` — konfigurasi publik aplikasi.
- `src/js/services/` — integrasi Supabase.
- `src/css/` — stylesheet aplikasi.
- `tests/` — tes otomatis Node.js.
- `supabase/` — fondasi migrasi database dan Edge Function.

## Menggunakan akun User dan Admin

Untuk memakai akun sungguhan, siapkan project Supabase mengikuti [panduan Supabase](supabase/README.md), jalankan seluruh skrip SQL berurutan sampai nomor 25, deploy Edge Function yang tercantum di panduan, lalu tetapkan satu profil sebagai Admin. Pendaftaran mandiri mengirim tautan melalui Resend; tidak ada baris akun di Supabase sebelum pemilik email membuka tautan dan menetapkan kata sandi. Pendaftaran dinonaktifkan dalam mode lokal.

Jangan masukkan data pribadi ke mode demo lokal. Sebelum memakai data nyata, pastikan konfigurasi Supabase, Auth, kebijakan RLS, dan akun Admin sudah diverifikasi.

## Deploy ke Vercel

Vercel membangun situs statis ini dengan `scripts/build-vercel.js`, yang membuat konfigurasi browser dari Environment Variables saat build. Pada pengaturan project Vercel, gunakan preset **Other** dan tambahkan untuk environment yang akan dipakai:

- `SUPABASE_URL` — URL root project, misalnya `https://<project-ref>.supabase.co` (tanpa `/rest/v1`).
- `SUPABASE_ANON_KEY` — Supabase publishable key atau legacy anon key. Nilai ini akan tersedia di browser; jangan gunakan service-role/secret key.

Build command dan output directory sudah ditentukan di `vercel.json`. Setiap kali mengubah Environment Variables, lakukan redeploy. Edge Functions `login-by-identifier` dan `admin-invite-user` harus dideploy terpisah ke Supabase; simpan `SUPABASE_SERVICE_ROLE_KEY` hanya sebagai Supabase Edge Function secret.

## Fitur

- Katalog dan pengajuan peminjaman alat; mahasiswa dapat mengajukan beberapa jenis alat dalam satu pengajuan, sesuai batas jenis alat aktif yang berlaku. Sebelum dikirim, mahasiswa meninjau ringkasan setiap alat, jumlah, jadwal, dan tujuan. Surat pengantar tugas akhir wajib dilampirkan dan tersedia untuk diunduh Admin. Status pengajuan dapat dipantau di menu Peminjaman Saya; persetujuan menampilkan jadwal serta kode pengambilan, sedangkan penolakan disertai alasan di Riwayat Transaksi. Pengembalian harus diajukan pengguna per jenis alat dan jumlah unit sebelum Admin dapat memeriksa kondisi; tenggat dan denda tetap dihitung dari transaksi.
- Persetujuan booking ruang memeriksa ulang kapasitas, hari kerja, durasi, jam layanan, tanggungan akun, dan benturan pada hari kerja. Pembayaran denda yang ditolak dapat dikirim ulang oleh pengguna dengan alasan penolakan yang tercatat.
- Manajemen pengguna, aset, laporan, audit, impor CSV dengan laporan kesalahan per baris, serta backup manual. Pemulihan aset mencatat jumlah unit yang selesai diperbaiki; laporan tetap aktif jika pemulihan masih parsial. Laporan kehilangan wajib mencatat jumlah unit dan penyelesaian Admin (penggantian setara atau kompensasi); penggantian menambah stok, sedangkan kompensasi tidak mengembalikan unit yang hilang.
- Pengujian aturan inti dapat dijalankan dengan Node.js versi 18 atau lebih baru:

```powershell
node --test
```

## Batasan keamanan dan data

- Mode demo tanpa konfigurasi Supabase menyimpan data di `localStorage`, yang tidak tersinkron antarperangkat.
- Dengan Supabase, alur operasional aplikasi tersimpan online. Backup/restore browser tetap lokal dan tidak tersinkron.
- Akun serta riwayat yang sebelumnya tersimpan di browser tidak otomatis dipindahkan. Akun lama harus dibuat/diundang ulang; impor data lama perlu ditinjau dan dilakukan terpisah.
- 2FA, SSO, gateway email/WhatsApp, dan matriks hak akses belum diterapkan. Nilai matriks hak akses hanya merupakan referensi tampilan.
- Backup hanya dibuat ketika tombol backup manual ditekan. Salinan di dalam aplikasi tetap berada di browser yang sama; unduh backup dan simpan secara terpisah.

Aplikasi ini dibuat untuk demonstrasi/tugas kuliah. Sebelum digunakan dengan data nyata, terapkan semua SQL, konfigurasi Auth dan email, uji akses dua peran pada project Supabase, serta siapkan backup terpisah.
