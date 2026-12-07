# Hotel Bandung Permai — GitHub Pages

## Struktur
- `index.html` — website booking tamu.
- `admin.html` — panel admin (login Supabase).
- `database/supabase-revisi.sql` — migration tambahan yang sudah pernah disiapkan untuk bukti transfer, chat, dan konfirmasi booking.

## Cara upload
1. Upload seluruh isi folder ini ke root repository GitHub `HotelBandungPermai/hotelbandungpermai`.
2. Pastikan `index.html` dan `admin.html` berada langsung di root repository.
3. Buka **Settings → Pages**.
4. Pada **Build and deployment**, pilih **Deploy from a branch**.
5. Pilih branch `main`, folder `/ (root)`, lalu **Save**.
6. Tunggu proses deployment selesai. Website tamu akan memakai URL GitHub Pages repository; panel admin berada di `/admin.html`.

## Konfigurasi wajib sebelum uji transfer
Di `index.html`, cari teks:
- `[ISI NAMA BANK]`
- `[ISI NOMOR REKENING]`
- `[ISI NAMA PEMILIK REKENING]`

Ganti hanya setelah pemilik hotel mengonfirmasi detail rekening yang benar. Jangan publikasikan rekening yang belum diverifikasi.

## Status integrasi yang perlu diperhatikan
- Website tamu memakai Supabase dan alur unggah bukti transfer ke bucket privat.
- Panel admin memakai login Supabase dan memuat antrean booking website.
- Chat tamu menggunakan token booking; admin membalas dari antrean booking.
- **Anti-overbooking belum aman untuk produksi:** fungsi SQL revisi yang tersedia menghitung booking website berstatus `confirmed`, tetapi belum menghitung booking manual/walk-in yang tersimpan di `hotel_app_state`. Booking manual dan booking website masih dapat berbenturan. Perlu sinkronisasi reservasi manual ke tabel reservasi terstruktur dan pemeriksaan kapasitas transaksional sebelum menerima booking.
- Status operasional kamar, tamu, memo, laporan, dan booking manual pada panel admin masih memakai state JSON `hotel_app_state`. Uji dengan data dummy terlebih dahulu.
- Jangan melakukan transfer sungguhan saat pengujian. Gunakan bukti dummy dan booking percobaan.
- Jangan pernah menaruh Supabase `service_role` key di HTML atau repository. Publishable key boleh berada di frontend sesuai desain Supabase, dengan RLS yang benar.

## SQL
Migration tambahan di `database/supabase-revisi.sql` hanya migration revisi. SQL integrasi awal tetap harus sudah dijalankan di Supabase seperti yang telah dilakukan sebelumnya. Jangan jalankan SQL lain secara acak; backup database sebelum perubahan skema berikutnya.
