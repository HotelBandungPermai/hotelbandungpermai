HOTEL BANDUNG PERMAI - PATCH CEK KETERSEDIAAN SEBELUM BOOKING

Isi paket:
- index.html: memeriksa stok kamar ke Supabase sebelum membuka halaman pembayaran.
- admin.html: panel admin dari revisi sebelumnya, tetap disertakan agar satu paket konsisten.
- Hotel-Bandung-Permai-Booking-Approval-Fix.sql: RPC cek ketersediaan + penguncian stok ketika booking dibuat + pemeriksaan ulang saat admin menyetujui.

CARA PASANG:
1. Backup file index.html dan admin.html yang sekarang ada di GitHub.
2. Buka Supabase > SQL Editor.
3. Jalankan seluruh isi file SQL ini. Jalankan setelah migration sebelumnya; script menggunakan CREATE OR REPLACE dan ADD COLUMN IF NOT EXISTS.
4. Jika SQL berhasil, ganti index.html dan admin.html di repository GitHub dengan file dari paket ini.
5. Tunggu GitHub Pages selesai memperbarui website, lalu buka ulang website (boleh gunakan refresh).
6. Tes dengan data dummy: booking Suite Room pada tanggal tertentu. Setelah permintaan pertama masuk (pending) atau dikonfirmasi, coba booking Suite Room lagi pada tanggal yang bertabrakan. Website harus menolak sebelum masuk ke halaman pembayaran.
7. Tes tanggal yang tidak bertabrakan; booking seharusnya masih bisa dilanjutkan.

PENTING:
- Permintaan booking berstatus pending ikut menahan stok agar tamu lain tidak bisa memilih kamar yang sama selama menunggu admin.
- Saat admin menyetujui, server tetap memeriksa ulang bentrok kamar.
- Ketersediaan yang ditampilkan saat memilih tanggal adalah perkiraan saat itu; jika tamu lain mengirim booking lebih dulu, server akan menolak booking berikutnya ketika disimpan.
- Pemeriksaan ini menghitung booking website di tabel hotel_web_bookings. Booking manual/walk-in yang hanya disimpan di hotel_app_state belum ikut dihitung. Agar seluruh kanal sinkron, booking manual admin juga perlu dipindahkan/disinkronkan ke tabel reservasi terstruktur.
- Belum diuji langsung terhadap database/browser produksi. Uji dengan data dummy terlebih dahulu.
- Jangan pernah memasukkan Supabase service_role key ke HTML publik. Gunakan publishable key di frontend.


REVISI PENGATURAN - HAPUS SEMUA DATA
1. Jalankan ulang seluruh file SQL ini di Supabase SQL Editor. SQL ini menambahkan RPC admin_reset_all_hotel_data.
2. Ganti index.html dan admin.html di GitHub dengan file dalam paket ini.
3. Di dashboard, buka Pengaturan. Kini hanya ada satu tombol Hapus semua data.
4. Tombol tersebut meminta password akun admin. Password diverifikasi oleh Supabase Auth; password tidak disimpan di browser.
5. Jika berhasil, data tamu, booking manual, riwayat maintenance, memo, chat, booking website pending/confirmed, serta status kamar direset. Kamar kembali memakai daftar bawaan dengan status Available.

Catatan: bukti transfer yang tersimpan sebagai objek di Supabase Storage tidak dihapus oleh reset SQL ini; file bukti tetap berada di bucket privat. Tidak ada service_role key yang digunakan di browser.
