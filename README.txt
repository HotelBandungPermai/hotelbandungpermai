HOTEL BANDUNG PERMAI - RESET PASSWORD FIX v2

1. Backup admin.html yang sekarang.
2. Jalankan Hotel-Bandung-Permai-Reset-Password-Fix-v2.sql di Supabase SQL Editor. Pastikan Success.
3. Ganti admin.html di GitHub dengan admin.html dari paket ini.
4. Buka panel admin, login ulang, lalu uji fitur Hapus semua data hanya dengan data dummy.

Perubahan: admin.html memastikan sesi aktif benar-benar menggunakan access token dari signInWithPassword. SQL memeriksa admin terdaftar, metode autentikasi password, dan token yang diterbitkan dalam lima menit terakhir.

PERINGATAN: Hapus semua data bersifat permanen dan menghapus data operasional. Jangan uji pada data operasional yang masih diperlukan. Belum diuji langsung pada database produksi.
