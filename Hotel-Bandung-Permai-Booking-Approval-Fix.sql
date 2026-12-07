-- Hotel Bandung Permai: revisi booking HP + pilih kamar + kode check-in.
-- Jalankan SETELAH migration integrasi dan revisi/live-chat yang sudah dipakai.
-- Aman dijalankan ulang.

alter table public.hotel_web_bookings add column if not exists guest_phone text;
alter table public.hotel_web_bookings add column if not exists assigned_room text;

-- Booking publik: nomor HP diwajibkan khusus Bayar di Hotel.
create or replace function public.create_hotel_web_booking(
 p_name text,p_room_type text,p_checkin date,p_checkout date,
 p_payment_method text,p_notes text,p_phone text
) returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_type text:=btrim(p_room_type);v_nights integer;v_price integer;v_total bigint;v_row public.hotel_web_bookings%rowtype;v_phone text;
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
 insert into public.hotel_web_bookings(guest_name,room_type,checkin,checkout,nights,total,payment_method,notes,guest_phone)
 values(btrim(p_name),v_type,p_checkin,p_checkout,v_nights,v_total,p_payment_method,left(coalesce(p_notes,''),1000),nullif(v_phone,'')) returning * into v_row;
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
 if exists(select 1 from public.hotel_web_bookings b where b.assigned_room=v_room and b.status='confirmed' and b.id<>p_booking_id and b.checkin<v_row.checkout and b.checkout>v_row.checkin) then raise exception 'Kamar tersebut sudah dipesan pada rentang tanggal ini';end if;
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
