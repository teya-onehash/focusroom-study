-- Fix public/private study-room Realtime authorization. The previous
-- PL/pgSQL variable `room_id` collided with the `room_id` column referenced
-- by the authorization query, causing every private channel join to fail with
-- PostgreSQL error 42702 (ambiguous_column).

create or replace function private.can_signal_study_room(check_topic text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_caller uuid := (select auth.uid());
  v_room_scope text;
  v_target_room_id uuid;
begin
  if v_caller is null or check_topic !~ '^study-room:(public|private):[0-9a-fA-F-]{36}$' then
    return false;
  end if;

  v_room_scope := split_part(check_topic, ':', 2);
  begin
    v_target_room_id := split_part(check_topic, ':', 3)::uuid;
  exception when invalid_text_representation then
    return false;
  end;

  if v_room_scope = 'public' then
    return exists (
      select 1
      from public.rooms as r
      join public.focus_room_visits as v
        on v.room_id = r.id
       and v.user_id = v_caller
       and v.ended_at is null
       and v.last_seen_at > now() - interval '2 minutes'
      where r.id = v_target_room_id
        and r.active
    );
  end if;

  return exists (
    select 1
    from public.private_rooms as r
    join public.private_room_members as m on m.room_id = r.id
    where r.id = v_target_room_id
      and m.user_id = v_caller
      and r.active
      and r.expires_at > now()
  );
end;
$$;

revoke all on function private.can_signal_study_room(text) from public, anon, authenticated;
grant execute on function private.can_signal_study_room(text) to authenticated;

notify pgrst, 'reload schema';
