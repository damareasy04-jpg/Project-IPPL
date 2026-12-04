# Menjalankan SQL lewat Supabase SQL Editor

Folder ini memecah skema awal menjadi query-query lebih kecil untuk ditempel satu per satu ke Supabase Dashboard → SQL Editor.

## Langkah

1. Gunakan project Supabase kosong atau pastikan skema `public` belum dibuat oleh migrasi ini.
2. Buka file bernomor paling kecil, salin seluruh isinya ke query baru di SQL Editor, lalu tekan **Run**.
3. Tunggu sampai query berhasil sebelum melanjutkan ke file berikutnya.
4. Jalankan file secara berurutan berdasarkan nomor.

## Urutan file

1. `01_profiles.sql` — profil pengguna.
2. `02_assets.sql` — inventaris alat.
3. `03_rooms.sql` — ruangan dan data awal ruangan.
4. `04_app_policies.sql` — kebijakan aplikasi dan nilai awal demo.
5. `05_loan_requests.sql` — permintaan peminjaman dan sequence nomor referensi.
6. `06_loan_items.sql` — rincian alat pada permintaan.
7. `07_return_requests.sql` — permintaan pengembalian.
8. `08_return_items.sql` — rincian pemeriksaan pengembalian.
9. `09_bookings.sql` — booking ruangan dan sequence nomor referensi.
10. `10_fines.sql` — denda.
11. `11_fine_payments.sql` — pembayaran denda.
12. `12_notifications.sql` — notifikasi.
13. `13_audit_events.sql` — catatan audit.
14. `14_profile_functions.sql` — fungsi profil dan trigger autentikasi.
15. `15_loan_functions.sql` — aturan dan fungsi pengajuan peminjaman.
16. `16_booking_functions.sql` — validasi booking.
17. `17_audit_notification_functions.sql` — audit dan notifikasi otomatis.
18. `18_security_policies.sql` — Row Level Security, policies, dan grants.
19. `19_indexes_audit_triggers.sql` — indeks dan trigger audit.
20. `20_loan_cloud_support.sql` — kolom kode pengambilan (wajib agar Admin dapat menyetujui peminjaman) dan penyimpanan lampiran secara privat.
21. `21_allow_cancelling_ready_loans.sql` — mengizinkan pembatalan pengajuan yang sudah disetujui tetapi belum diserahkan.
22. `22_cloud_workflow_tables.sql` — tabel laporan, pengumuman, pengadaan, kolom tambahan, dan bucket lampiran privat.
23. `23_cloud_workflow_functions.sql` — transaksi pengembalian, pembayaran denda, laporan kendala, validasi booking, dan fungsi Admin.
24. `24_cloud_workflow_security.sql` — RLS, grants, audit, dan aturan pembatalan booking.
25. `25_create_profile_after_email_confirmation.sql` — hanya membuat profil setelah email akun dikonfirmasi dan membersihkan profil lama yang belum terverifikasi.

File fungsi dan kebijakan akses tetap diperlukan meskipun tabel sudah dibuat. Jangan melewati file tersebut.

## Penting

- Pilih **satu cara saja**: jalankan file-file 01–25 di folder ini melalui SQL Editor, **atau** jalankan semua migrasi di `../migrations/` melalui Supabase CLI. Jangan jalankan keduanya pada project yang sama.
- Jalankan 22, 23, 24, dan 25 setelah 21. Setelah semua skrip diterapkan, frontend memakai Supabase untuk alur operasional termasuk booking, pengembalian, denda, laporan, aset, dan pengguna.
- Jika satu query gagal, berhenti dan periksa pesan error sebelum melanjutkan. Setelah penyebabnya diperbaiki, file SQL Editor dapat dijalankan ulang; trigger dan policy dengan nama yang sama akan dibuat ulang.
- Nilai kebijakan dan kapasitas ruangan adalah nilai demo; konfirmasi sebelum dipakai sungguhan.
