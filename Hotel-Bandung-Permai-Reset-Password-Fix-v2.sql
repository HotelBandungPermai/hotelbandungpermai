-- Reset password verification fix v2
-- Run in Supabase SQL Editor. This function remains restricted to authenticated admins.
create or replace function public.admin_reset_all_hotel_data()
returns jsonb
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_amr jsonb;
  v_iat bigint;
begin
  if not public.is_hotel_admin() then
    raise exception 'Akses admin diperlukan';
  end if;

  v_amr := coalesce(auth.jwt()->'amr', '[]'::jsonb);
  v_iat := nullif(auth.jwt()->>'iat','')::bigint;

  -- Require a password-authenticated JWT issued within the last five minutes.
  -- The browser first re-authenticates with signInWithPassword before calling this RPC.
  if not exists (
    select 1
    from jsonb_array_elements(v_amr) as amr_item(value)
    where amr_item.value->>'method' = 'password'
  ) or v_iat is null or to_timestamp(v_iat) < now() - interval '5 minutes' then
    raise exception 'Verifikasi password admin diperlukan. Silakan ulangi.';
  end if;

  delete from public.hotel_chat_messages;
  delete from public.hotel_web_bookings;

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
  on conflict (id) do update set payload=excluded.payload, updated_at=excluded.updated_at;

  return jsonb_build_object('success',true,'message','Seluruh data operasional berhasil direset.');
end;
$$;
revoke all on function public.admin_reset_all_hotel_data() from public,anon;
grant execute on function public.admin_reset_all_hotel_data() to authenticated;
