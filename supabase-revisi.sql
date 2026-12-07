-- Hotel Bandung Permai: revisi anti-overbooking, bukti transfer, dan live chat
-- Jalankan setelah SQL integrasi awal. Aman dijalankan ulang.

alter table public.hotel_web_bookings add column if not exists proof_path text;
alter table public.hotel_web_bookings add column if not exists payment_status text not null default 'unpaid';

-- Bucket privat. File hanya dapat diunggah ke folder yang sama dengan access_token booking.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('hbp-transfer-proofs','hbp-transfer-proofs',false,5242880,array['image/jpeg','image/png','application/pdf'])
on conflict (id) do update set public=false,file_size_limit=5242880,allowed_mime_types=array['image/jpeg','image/png','application/pdf'];

create or replace function public.can_upload_hbp_transfer_proof(p_token text)
returns boolean language sql security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.hotel_web_bookings b where b.access_token::text=p_token
 and b.payment_method='Transfer Bank' and b.status='pending');
$$;
revoke all on function public.can_upload_hbp_transfer_proof(text) from public;
grant execute on function public.can_upload_hbp_transfer_proof(text) to anon,authenticated;
drop policy if exists "guest upload own hotel transfer proof" on storage.objects;
create policy "guest upload own hotel transfer proof" on storage.objects for insert to anon,authenticated
with check (bucket_id='hbp-transfer-proofs' and public.can_upload_hbp_transfer_proof(split_part(name,'/',1)));
drop policy if exists "hotel admins read transfer proofs" on storage.objects;
create policy "hotel admins read transfer proofs" on storage.objects for select to authenticated
using (bucket_id='hbp-transfer-proofs' and public.is_hotel_admin());

create or replace function public.submit_hotel_transfer_proof(p_token uuid,p_path text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id uuid;
begin
 if p_path is null or split_part(p_path,'/',1)<>p_token::text then raise exception 'Path bukti tidak valid'; end if;
 update public.hotel_web_bookings set proof_path=p_path,payment_status='proof_submitted'
 where access_token=p_token and payment_method='Transfer Bank' and status='pending'
 returning id into v_id;
 if v_id is null then raise exception 'Booking transfer tidak ditemukan atau sudah diproses'; end if;
 return jsonb_build_object('status','proof_submitted');
end; $$;
revoke all on function public.submit_hotel_transfer_proof(uuid,text) from public;
grant execute on function public.submit_hotel_transfer_proof(uuid,text) to anon,authenticated;

-- Chat terikat token. Tamu memakai RPC security-definer agar tidak dapat membaca thread lain.
create table if not exists public.hotel_chat_messages(
 id uuid primary key default gen_random_uuid(), booking_token uuid not null,
 sender text not null check(sender in ('guest','admin')),
 message text not null check(length(trim(message)) between 1 and 2000),
 created_at timestamptz not null default now()
);
create index if not exists hotel_chat_token_created_idx on public.hotel_chat_messages(booking_token,created_at);
alter table public.hotel_chat_messages enable row level security;
drop policy if exists "guest read own hotel chat" on public.hotel_chat_messages;
drop policy if exists "guest send own hotel chat" on public.hotel_chat_messages;
drop policy if exists "hotel admins read all hotel chat" on public.hotel_chat_messages;
drop policy if exists "hotel admins reply hotel chat" on public.hotel_chat_messages;
create policy "hotel admins read all hotel chat" on public.hotel_chat_messages for select to authenticated using(public.is_hotel_admin());
create policy "hotel admins reply hotel chat" on public.hotel_chat_messages for insert to authenticated with check(sender='admin' and public.is_hotel_admin());
revoke all on public.hotel_chat_messages from anon,authenticated;
grant select,insert on public.hotel_chat_messages to authenticated;
create or replace function public.get_hotel_chat_messages(p_token uuid)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not exists(select 1 from public.hotel_web_bookings where access_token=p_token) then raise exception 'Token booking tidak valid'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('sender',sender,'message',message,'created_at',created_at) order by created_at)
 from public.hotel_chat_messages where booking_token=p_token),'[]'::jsonb);
end; $$;
create or replace function public.send_hotel_chat_message(p_token uuid,p_message text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not exists(select 1 from public.hotel_web_bookings where access_token=p_token) then raise exception 'Token booking tidak valid'; end if;
 if p_message is null or length(trim(p_message))<1 or length(p_message)>2000 then raise exception 'Pesan tidak valid'; end if;
 insert into public.hotel_chat_messages(booking_token,sender,message) values(p_token,'guest',trim(p_message));
 return jsonb_build_object('status','sent');
end; $$;
create or replace function public.admin_send_hotel_chat_message(p_token uuid,p_message text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.is_hotel_admin() then raise exception 'Akses admin diperlukan'; end if;
 if not exists(select 1 from public.hotel_web_bookings where access_token=p_token) then raise exception 'Token booking tidak valid'; end if;
 if p_message is null or length(trim(p_message))<1 or length(p_message)>2000 then raise exception 'Pesan tidak valid'; end if;
 insert into public.hotel_chat_messages(booking_token,sender,message) values(p_token,'admin',trim(p_message));
 return jsonb_build_object('status','sent');
end; $$;
revoke all on function public.get_hotel_chat_messages(uuid) from public;
revoke all on function public.send_hotel_chat_message(uuid,text) from public;
revoke all on function public.admin_send_hotel_chat_message(uuid,text) from public;
grant execute on function public.get_hotel_chat_messages(uuid) to anon,authenticated;
grant execute on function public.send_hotel_chat_message(uuid,text) to anon,authenticated;
grant execute on function public.admin_send_hotel_chat_message(uuid,text) to authenticated;

-- Anti-overbooking: penghitungan dilakukan saat ACC, di dalam transaksi dan memakai advisory lock.
-- Kapasitas sesuai inventaris awal: Superior 26, Deluxe 24, Standard 28, Suite 1.
create or replace function public.admin_confirm_hotel_web_booking(p_booking_id uuid)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_row public.hotel_web_bookings%rowtype; v_code text; v_capacity integer; v_used integer;
begin
 if not public.is_hotel_admin() then raise exception 'Akses admin diperlukan'; end if;
 select * into v_row from public.hotel_web_bookings where id=p_booking_id for update;
 if not found then raise exception 'Booking tidak ditemukan'; end if;
 if v_row.status<>'pending' then raise exception 'Booking ini sudah diproses'; end if;
 if v_row.payment_method='Transfer Bank' and (v_row.proof_path is null or v_row.payment_status<>'proof_submitted') then
   raise exception 'Bukti transfer belum diunggah';
 end if;
 perform pg_advisory_xact_lock(hashtext(v_row.room_type));
 v_capacity:=case v_row.room_type when 'Superior' then 26 when 'Deluxe' then 24 when 'Standard' then 28 when 'Suite Room' then 1 else 0 end;
 select count(*) into v_used from public.hotel_web_bookings b
 where b.room_type=v_row.room_type and b.status='confirmed' and b.id<>v_row.id
 and b.checkin<v_row.checkout and b.checkout>v_row.checkin;
 if v_used>=v_capacity then raise exception 'Kamar tipe ini sudah penuh pada tanggal tersebut. Booking tidak dapat di-ACC.'; end if;
 v_code:='HBP-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,7));
 update public.hotel_web_bookings set status='confirmed',booking_code=v_code,confirmed_at=now(),
 payment_status=case when payment_method='Transfer Bank' then 'verified' else 'pay_at_hotel' end
 where id=p_booking_id;
 return jsonb_build_object('booking_code',v_code,'status','confirmed');
end; $$;
revoke all on function public.admin_confirm_hotel_web_booking(uuid) from public;
grant execute on function public.admin_confirm_hotel_web_booking(uuid) to authenticated;

-- Status bukti/pembayaran ikut dikirim saat tamu mengecek booking.
create or replace function public.get_hotel_web_booking(p_token uuid)
returns jsonb language sql security definer set search_path=public,pg_temp as $$
 select jsonb_build_object('status',status,'booking_code',booking_code,'guest_name',guest_name,
 'room_type',room_type,'checkin',checkin,'checkout',checkout,'nights',nights,'total',total,
 'payment_method',payment_method,'payment_status',payment_status,'notes',notes)
 from public.hotel_web_bookings where access_token=p_token limit 1;
$$;
revoke all on function public.get_hotel_web_booking(uuid) from public;
grant execute on function public.get_hotel_web_booking(uuid) to anon,authenticated;
