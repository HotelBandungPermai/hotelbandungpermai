-- Hotel Bandung Permai: revisi booking HP + pilih kamar + kode check-in.
-- Jalankan SETELAH migration integrasi dan revisi/live-chat yang sudah dipakai.
-- Aman dijalankan ulang.

alter table public.hotel_web_bookings add column if not exists guest_phone text;
alter table public.hotel_web_bookings add column if not exists assigned_room text;

-- Cek ketersediaan tipe kamar untuk tanggal yang dipilih tamu.
create or replace function public.get_hotel_room_availability(
 p_room_type text,p_checkin date,p_checkout date
) returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_type text:=btrim(p_room_type);v_capacity integer;v_booked integer;
begin
 if v_type='Suite' then v_type:='Suite Room';end if;
 v_capacity:=case v_type when 'Superior' then 26 when 'Deluxe' then 24 when 'Standard' then 28 when 'Suite Room' then 1 else null end;
 if v_capacity is null then raise exception 'Tipe kamar tidak valid';end if;
 if p_checkin is null or p_checkout is null or p_checkout<=p_checkin then raise exception 'Tanggal menginap tidak valid';end if;
 select count(*)::integer into v_booked from public.hotel_web_bookings b
 where b.room_type=v_type and b.status in ('pending','confirmed')
 and b.checkin<p_checkout and b.checkout>p_checkin;
 return jsonb_build_object('room_type',v_type,'capacity',v_capacity,'booked',v_booked,'available',greatest(v_capacity-v_booked,0),'is_available',v_booked<v_capacity);
end;$$;
revoke all on function public.get_hotel_room_availability(text,date,date) from public;
grant execute on function public.get_hotel_room_availability(text,date,date) to anon,authenticated;

-- Booking publik: nomor HP diwajibkan khusus Bayar di Hotel.
create or replace function public.create_hotel_web_booking(
 p_name text,p_room_type text,p_checkin date,p_checkout date,
 p_payment_method text,p_notes text,p_phone text
) returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_type text:=btrim(p_room_type);v_nights integer;v_price integer;v_total bigint;v_row public.hotel_web_bookings%rowtype;v_phone text;v_capacity integer;v_booked integer;v_room text;v_candidates text[];
begin
 if p_name is null or length(btrim(p_name))<2 or length(p_name)>120 then raise exception 'Nama tamu tidak valid';end if;
 if v_type='Suite' then v_type:='Suite Room';end if;
 v_price:=case v_type when 'Superior' then 250000 when 'Deluxe' then 200000 when 'Standard' then 150000 when 'Suite Room' then 450000 else null end;
 if v_price is null then raise exception 'Tipe kamar tidak valid';end if;
 if p_checkin is null or p_checkout is null or p_checkout<=p_checkin then raise exception 'Tanggal check-out harus setelah check-in';end if;
 if p_checkin<current_date then raise exception 'Tanggal check-in tidak boleh di masa lalu';end if;
 if p_payment_method not in ('Transfer Bank','Bayar di Hotel') then raise exception 'Metode pembayaran tidak valid';end if;
 v_phone:=regexp_replace(coalesce(p_phone,''),'[^0-9]','','g');
 if p_payment_method='Bayar di Hotel' and length(v_phone) not between 9 and 15 then raise exception 'Nomor handphone wajib diisi (9-15 angka) untuk Bayar di Hotel';end if;
 v_nights:=p_checkout-p_checkin;if v_nights>90 then raise exception 'Durasi menginap terlalu panjang';end if;
 v_total:=v_price::bigint*v_nights;
 -- Serialisasi booking per tipe kamar agar dua request bersamaan tidak lolos saat stok terakhir.
 perform pg_advisory_xact_lock(hashtext('HBP-TYPE-'||v_type));
 v_capacity:=case v_type when 'Superior' then 26 when 'Deluxe' then 24 when 'Standard' then 28 when 'Suite Room' then 1 end;
 select count(*)::integer into v_booked from public.hotel_web_bookings b
 where b.room_type=v_type and b.status in ('pending','confirmed')
 and b.checkin<p_checkout and b.checkout>p_checkin;
 if v_booked>=v_capacity then raise exception 'Maaf, kamar tipe % sudah penuh pada tanggal tersebut. Silakan pilih tanggal atau tipe kamar lain.',v_type;end if;
 v_candidates:=case v_type
  when 'Suite Room' then array['SR2']
  when 'Superior' then array['101','102','103','104','105','106','107','108','109','110','111','112','114','115','116','117','118','119','120','121','122','123','124','125','126','127']
  when 'Deluxe' then array['201','202','203','204','205','206','207','208','209','210','211','212','213','214','215','216','217','218','219','220','221','222','223','224']
  else array['301','302','303','304','305','306','307','308','309','310','311','312','313','314','315','316','317','318','319','320','321','322','323','324','3A','3B','2A','2B'] end;
 select c into v_room from unnest(v_candidates) c
 where not exists(select 1 from public.hotel_web_bookings b where b.assigned_room=c and b.status in ('pending','confirmed') and b.checkin<p_checkout and b.checkout>p_checkin)
 limit 1;
 if v_room is null then raise exception 'Maaf, kamar tipe % sudah penuh pada tanggal tersebut.',v_type;end if;
 insert into public.hotel_web_bookings(guest_name,room_type,checkin,checkout,nights,total,payment_method,notes,guest_phone,assigned_room)
 values(btrim(p_name),v_type,p_checkin,p_checkout,v_nights,v_total,p_payment_method,left(coalesce(p_notes,''),1000),nullif(v_phone,''),v_room) returning * into v_row;
 return jsonb_build_object('booking_id',v_row.id,'access_token',v_row.access_token,'status',v_row.status,'total',v_row.total);
end;$$;
revoke all on function public.create_hotel_web_booking(text,text,date,date,text,text,text) from public;
grant execute on function public.create_hotel_web_booking(text,text,date,date,text,text,text) to anon,authenticated;

-- ACC harus menyertakan kamar fisik. Kode: singkatan hari Inggris + DDMM + nomor kamar.
create or replace function public.admin_confirm_hotel_web_booking(p_booking_id uuid,p_room_number text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_row public.hotel_web_bookings%rowtype;v_code text;v_day text;v_room text;v_type text;
begin
 if not public.is_hotel_admin() then raise exception 'Akses admin diperlukan';end if;
 v_room:=upper(btrim(coalesce(p_room_number,'')));
 select * into v_row from public.hotel_web_bookings where id=p_booking_id for update;
 if not found then raise exception 'Booking tidak ditemukan';end if;
 if v_row.status<>'pending' then raise exception 'Booking ini sudah diproses';end if;
 if v_row.payment_method='Transfer Bank' and (v_row.proof_path is null or v_row.payment_status<>'proof_submitted') then raise exception 'Bukti transfer belum diunggah';end if;
 if not ((v_row.room_type='Superior' and v_room=any(array['101','102','103','104','105','106','107','108','109','110','111','112','114','115','116','117','118','119','120','121','122','123','124','125','126','127']))
 or (v_row.room_type='Deluxe' and v_room between '201' and '224')
 or (v_row.room_type='Standard' and (v_room between '301' and '324' or v_room=any(array['3A','3B','2A','2B'])))
 or (v_row.room_type='Suite Room' and v_room='SR2')) then raise exception 'Nomor kamar tidak sesuai tipe kamar';end if;
 perform pg_advisory_xact_lock(hashtext(v_room));
 if exists(select 1 from public.hotel_web_bookings b where b.assigned_room=v_room and b.status in ('pending','confirmed') and b.id<>p_booking_id and b.checkin<v_row.checkout and b.checkout>v_row.checkin) then raise exception 'Kamar tersebut sudah dipesan pada rentang tanggal ini';end if;
 v_day:=case extract(isodow from v_row.checkin)::int when 1 then 'MON' when 2 then 'TUE' when 3 then 'WED' when 4 then 'THU' when 5 then 'FRI' when 6 then 'SAT' when 7 then 'SUN' end;
 v_code:=v_day||to_char(v_row.checkin,'DDMM')||v_room;
 if exists(select 1 from public.hotel_web_bookings where booking_code=v_code and id<>p_booking_id) then raise exception 'Kode booking sudah digunakan. Hubungi pengelola untuk pemeriksaan.';end if;
 update public.hotel_web_bookings set status='confirmed',booking_code=v_code,assigned_room=v_room,confirmed_at=now(),payment_status=case when payment_method='Transfer Bank' then 'verified' else 'pay_at_hotel' end where id=p_booking_id;
 return jsonb_build_object('booking_code',v_code,'status','confirmed','assigned_room',v_room);
end;$$;
revoke all on function public.admin_confirm_hotel_web_booking(uuid,text) from public;
grant execute on function public.admin_confirm_hotel_web_booking(uuid,text) to authenticated;

-- Detail status/kode yang dibaca tamu dengan token booking.
create or replace function public.get_hotel_web_booking(p_token uuid)
returns jsonb language sql security definer set search_path=public,pg_temp as $$
 select jsonb_build_object('status',status,'booking_code',booking_code,'assigned_room',assigned_room,'guest_name',guest_name,'room_type',room_type,'checkin',checkin,'checkout',checkout,'nights',nights,'total',total,'payment_method',payment_method,'payment_status',payment_status,'notes',notes,'guest_phone',guest_phone)
 from public.hotel_web_bookings where access_token=p_token limit 1;
$$;
revoke all on function public.get_hotel_web_booking(uuid) from public;
grant execute on function public.get_hotel_web_booking(uuid) to anon,authenticated;


-- Reset seluruh data operasional dari satu tombol di panel admin.
-- Hanya admin yang terdaftar dan baru saja memverifikasi password yang dapat menjalankannya.
create or replace function public.admin_reset_all_hotel_data()
returns jsonb
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_auth_time bigint;
begin
  if not public.is_hotel_admin() then
    raise exception 'Akses admin diperlukan';
  end if;
  v_auth_time := nullif(auth.jwt()->>'auth_time','')::bigint;
  if v_auth_time is null or to_timestamp(v_auth_time) < now() - interval '5 minutes' then
    raise exception 'Verifikasi password admin diperlukan. Silakan ulangi.';
  end if;

  delete from public.hotel_chat_messages;
  delete from public.hotel_web_bookings;

  -- Payload kosong disimpan di server agar perangkat admin lain ikut tersinkron.
  -- Array rooms kosong membuat panel memakai daftar kamar bawaan dengan status Available.
  insert into public.hotel_app_state(id,payload,updated_at)
  values (1, jsonb_build_object(
    'v',1,
    'rooms','[]'::jsonb,
    'guests','[]'::jsonb,
    'bookings','[]'::jsonb,
    'maintHistory','[]'::jsonb,
    'memoList','[]'::jsonb,
    'chats','[]'::jsonb
  ), now())
  on conflict (id) do update set
    payload=excluded.payload,
    updated_at=excluded.updated_at;

  return jsonb_build_object('success',true,'message','Seluruh data operasional berhasil direset.');
end;
$$;
revoke all on function public.admin_reset_all_hotel_data() from public,anon;
grant execute on function public.admin_reset_all_hotel_data() to authenticated;
