HOTEL BANDUNG PERMAI — PERBAIKAN LIVE CHAT

File:
- index.html : website tamu, chat memakai RPC booking token Supabase.
- admin.html : panel admin, daftar percakapan tamu, riwayat pesan, balasan admin.

PENTING:
1. Ganti index.html dan admin.html pada repository GitHub Pages dengan file dari paket ini.
2. Tidak perlu menjalankan SQL tambahan jika migration revisi live chat yang sudah ada berhasil dijalankan. Migration tersebut menyediakan hotel_chat_messages, get_hotel_chat_messages, send_hotel_chat_message, dan admin_send_hotel_chat_message.
3. Admin harus login menggunakan akun admin Supabase yang terdaftar.
4. Tes menggunakan booking uji baru atau booking yang tokennya masih tersimpan di browser tamu.
5. Pesan chat dimuat ulang berkala (sekitar 8 detik); tidak memerlukan refresh halaman.

Catatan: pemeriksaan di sini meliputi inspeksi kode dan syntax check JavaScript, bukan uji live terhadap project Supabase.
