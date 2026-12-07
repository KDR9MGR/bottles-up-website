-- "Who can message me": everyone (as before: someone you do not follow lands in Requests), only people I follow, or nobody.
--
-- It stops NEW contact: starting a direct conversation, adding the person to a group, and more messages into a request they have not answered.
-- It does not touch a conversation the person has accepted or started themselves, and it does not touch a booking conversation (a customer writing to a venue).
-- The setting belongs to a person's own profile; a business is always open to messages, as before.

-- Replaces live functions, so it first checks that each is exactly the version it was written against (20261104100000_inbox_notifications.sql).
-- If one differs (a change made directly in the database) or is missing, nothing here is applied.
do $guard$
declare
  v_live text;
  r record;
begin
  for r in
    select * from (values
      ('dm_start_direct', 'p_actor uuid, p_other uuid', 'f39e212fcdae9def6fd9818e21efeb29'),
      ('dm_start_group', 'p_actor uuid, p_title text, p_members uuid[]', '5adadeed707754c20e1fc1d07586defb'),
      ('dm_group_add', 'p_actor uuid, p_conversation uuid, p_member uuid', '2e2c1f7a96622fd30360bd1d305ccea9'),
      ('dm_send', 'p_actor uuid, p_conversation uuid, p_body text, p_client_key text, p_ref_kind text, p_ref_id uuid', '285f30746c6325248d46e5a001e0adbb')
    ) as x(fname, fargs, c_before)
  loop
    select md5(btrim(regexp_replace(p.prosrc, '\s+', ' ', 'g')) || '|' || p.prosecdef::text || '|' || coalesce(p.proconfig::text, ''))
      into v_live
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = r.fname and pg_get_function_identity_arguments(p.oid) = r.fargs;
    if v_live is null then
      raise exception 'public.%() does not exist in this database. Nothing was changed.', r.fname;
    end if;
    if v_live <> r.c_before then
      raise exception '%() in this database differs from the version this change was written against (live fingerprint %, expected %). It was NOT replaced, because that could undo a change made directly in the database. Nothing was changed.', r.fname, v_live, r.c_before;
    end if;
  end loop;
end
$guard$;

alter table public.site_profiles
  add column message_from text not null default 'everyone',
  add constraint site_profiles_message_from_check check (message_from in ('everyone', 'following', 'nobody'));

-- May p_sender open contact with p_recipient?
create function public.dm_accepts(p_sender uuid, p_recipient uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select case s.message_from
             when 'everyone' then true
             when 'following' then exists (select 1 from public.site_follows f where f.follower = p_recipient and f.followed = p_sender and f.status = 'active')
             else false
           end
    from public.site_profiles s
    where s.id = p_recipient
  ), false)
$$;

create function public.dm_privacy(p_actor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_who text;
begin
  perform public.profile_require_actor(p_actor);
  select s.message_from into v_who from public.site_profiles s where s.id = p_actor and s.kind = 'personal';
  if v_who is null then raise exception 'Only a person''s own profile has this setting.'; end if;
  return jsonb_build_object('who', v_who);
end;
$$;

create function public.dm_privacy_set(p_actor uuid, p_who text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_who text := lower(btrim(coalesce(p_who, '')));
begin
  perform public.profile_require_actor(p_actor);
  if v_who not in ('everyone', 'following', 'nobody') then raise exception 'Choose who can message you.'; end if;
  update public.site_profiles set message_from = v_who where id = p_actor and kind = 'personal';
  if not found then raise exception 'Only a person''s own profile has this setting.'; end if;
  return jsonb_build_object('who', v_who);
end;
$$;

-- The three ways of opening contact, and sending into an unanswered request. Each is the earlier function with the setting asked.
create or replace function public.dm_start_direct(p_actor uuid, p_other uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_key text;
  v_id uuid;
begin
  perform public.profile_require_actor(p_actor);
  perform public.dm_require_inbox();
  if p_other is null or p_other = p_actor or public.profile_is_mine(p_other) then raise exception 'You cannot message your own profile.'; end if;
  if not public.profile_visible(p_actor, p_other) then raise exception 'This profile isn''t available.'; end if;
  v_key := least(p_actor::text, p_other::text) || ':' || greatest(p_actor::text, p_other::text);
  select c.id into v_id from public.site_dm_conversations c where c.kind = 'direct' and c.pair_key = v_key;
  if v_id is null then
    -- A conversation that already exists is still opened (to read it); a new one only if they accept it.
    if not public.dm_accepts(p_actor, p_other) then raise exception 'This person isn''t taking messages.'; end if;
    begin
      insert into public.site_dm_conversations (kind, pair_key, created_by) values ('direct', v_key, p_actor) returning id into v_id;
      insert into public.site_dm_members (conversation, profile, status) values (v_id, p_actor, 'active');
      insert into public.site_dm_members (conversation, profile, status) values (v_id, p_other, public.dm_new_member_status(p_actor, p_other));
    exception when unique_violation then
      select c.id into v_id from public.site_dm_conversations c where c.kind = 'direct' and c.pair_key = v_key;
    end;
  end if;
  -- Writing again to someone who had left a conversation does not bring it back for them.
  update public.site_dm_members set status = 'active' where conversation = v_id and profile = p_actor and status = 'left';
  return jsonb_build_object('id', v_id);
end;
$$;

create or replace function public.dm_start_group(p_actor uuid, p_title text, p_members uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_title text := btrim(coalesce(p_title, ''));
  v_members uuid[];
  v_id uuid;
  v_m uuid;
begin
  perform public.profile_require_actor(p_actor);
  perform public.dm_require_inbox();
  if char_length(v_title) < 1 or char_length(v_title) > 60 then raise exception 'Give the group a name (60 characters at most).'; end if;
  if not public.social_text_ok(v_title) then raise exception 'That text goes against our community rules.'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_members from unnest(coalesce(p_members, '{}')) x where x is not null and x <> p_actor;
  if cardinality(v_members) < 1 then raise exception 'Choose at least one person to add.'; end if;
  if cardinality(v_members) > 49 then raise exception 'A group can have 50 people at most.'; end if;
  foreach v_m in array v_members loop
    if public.profile_is_mine(v_m) or not public.profile_visible(p_actor, v_m) then raise exception 'One of those profiles isn''t available.'; end if;
    if not public.dm_accepts(p_actor, v_m) then raise exception 'One of those people isn''t taking messages.'; end if;
  end loop;
  insert into public.site_dm_conversations (kind, title, created_by) values ('group', v_title, p_actor) returning id into v_id;
  insert into public.site_dm_members (conversation, profile, role, status) values (v_id, p_actor, 'admin', 'active');
  foreach v_m in array v_members loop
    insert into public.site_dm_members (conversation, profile, status) values (v_id, v_m, public.dm_new_member_status(p_actor, v_m));
  end loop;
  return jsonb_build_object('id', v_id);
end;
$$;

create or replace function public.dm_group_add(p_actor uuid, p_conversation uuid, p_member uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.profile_require_actor(p_actor);
  perform public.dm_require_inbox();
  if not exists (select 1 from public.site_dm_conversations c join public.site_dm_members m on m.conversation = c.id
                 where c.id = p_conversation and c.kind = 'group' and m.profile = p_actor and m.role = 'admin' and m.status = 'active') then
    raise exception 'Only a group''s admin can add people.';
  end if;
  if p_member is null or public.profile_is_mine(p_member) or not public.profile_visible(p_actor, p_member) then raise exception 'This profile isn''t available.'; end if;
  if not exists (select 1 from public.site_dm_members m where m.conversation = p_conversation and m.profile = p_member and m.status <> 'left')
     and not public.dm_accepts(p_actor, p_member) then
    raise exception 'This person isn''t taking messages.';
  end if;
  if (select count(*) from public.site_dm_members m where m.conversation = p_conversation and m.status <> 'left') >= 50 then raise exception 'A group can have 50 people at most.'; end if;
  insert into public.site_dm_members (conversation, profile, status) values (p_conversation, p_member, public.dm_new_member_status(p_actor, p_member))
  on conflict (conversation, profile) do update set status = excluded.status, joined_at = clock_timestamp(), last_read_at = clock_timestamp() where public.site_dm_members.status = 'left';
  return jsonb_build_object('members', (select count(*) from public.site_dm_members m where m.conversation = p_conversation and m.status <> 'left'));
end;
$$;

create or replace function public.dm_send(p_actor uuid, p_conversation uuid, p_body text default null, p_client_key text default null, p_ref_kind text default null, p_ref_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_kind text := coalesce(nullif(lower(btrim(coalesce(p_ref_kind, ''))), ''), 'text');
  v_body text := nullif(btrim(coalesce(p_body, '')), '');
  v_conv public.site_dm_conversations;
  v_my_status text;
  v_other uuid;
  v_other_status text;
  v_id uuid;
begin
  perform public.profile_require_actor(p_actor);
  perform public.social_require_rules();
  perform public.dm_require_inbox();
  select * into v_conv from public.site_dm_conversations where id = p_conversation;
  if not found or not public.dm_is_member(p_actor, p_conversation) then raise exception 'This conversation isn''t available.'; end if;
  select m.status into v_my_status from public.site_dm_members m where m.conversation = p_conversation and m.profile = p_actor;
  if public.dm_direct_closed(p_actor, p_conversation) then
    raise exception 'This conversation isn''t available.';
  end if;

  -- a retried send is the same message
  if p_client_key is not null then
    select m.id into v_id from public.site_dm_messages m where m.conversation = p_conversation and m.sender = p_actor and m.client_key = p_client_key;
    if v_id is not null then return public.dm_message_card(p_actor, v_id); end if;
  end if;

  if v_kind not in ('text', 'post', 'event', 'venue', 'booking') then raise exception 'You cannot send that.'; end if;
  if v_kind = 'text' then
    if v_body is null then raise exception 'Write something first.'; end if;
  else
    if p_ref_id is null then raise exception 'You cannot send that.'; end if;
    if v_kind = 'post' and not public.post_visible(p_actor, p_ref_id) then raise exception 'You cannot share that post.'; end if;
    if v_kind = 'event' and not exists (select 1 from public.site_events e where e.id = p_ref_id and e.status = 'published') then raise exception 'You cannot share that event.'; end if;
    if v_kind = 'venue' and not exists (select 1 from public.site_venues v where v.id = p_ref_id and v.status = 'published') then raise exception 'You cannot share that venue.'; end if;
    if v_kind = 'booking' and not (v_conv.kind = 'booking' and v_conv.booking_id = p_ref_id) then raise exception 'A booking can only be shared in its own conversation.'; end if;
  end if;
  if v_body is not null and char_length(v_body) > (case when v_kind = 'text' then 2000 else 500 end) then
    raise exception 'A message can be % characters at most.', case when v_kind = 'text' then 2000 else 500 end;
  end if;
  if not public.social_text_ok(v_body) then raise exception 'That text goes against our community rules.'; end if;
  if (select count(*) from public.site_dm_messages m where m.sender = p_actor and m.conversation = p_conversation and m.created_at > now() - interval '1 minute') >= 30 then
    raise exception 'You are sending messages too fast. Wait a moment.';
  end if;
  -- Until the person you wrote to answers, three messages are all they get, and none once they have stopped taking messages from you.
  if v_conv.kind = 'direct' and v_my_status = 'active' then
    select m.profile, m.status into v_other, v_other_status from public.site_dm_members m where m.conversation = p_conversation and m.profile <> p_actor;
    if v_other_status <> 'active' then
      if not public.dm_accepts(p_actor, v_other) then raise exception 'This person isn''t taking messages.'; end if;
      if (select count(*) from public.site_dm_messages m where m.conversation = p_conversation and m.sender = p_actor) >= 3 then
        raise exception 'Wait for them to reply before sending more.';
      end if;
    end if;
  end if;

  insert into public.site_dm_messages (conversation, sender, kind, body, ref_id, client_key)
  values (p_conversation, p_actor, v_kind, v_body, case when v_kind = 'text' then null else p_ref_id end, p_client_key)
  returning id into v_id;
  update public.site_dm_conversations set last_message_at = clock_timestamp() where id = p_conversation;
  -- Replying to a request accepts it; the sender has read what they wrote.
  update public.site_dm_members set status = 'active', last_read_at = clock_timestamp() where conversation = p_conversation and profile = p_actor;
  return public.dm_message_card(p_actor, v_id);
end;
$$;

revoke all on function public.dm_accepts(uuid, uuid), public.dm_privacy(uuid), public.dm_privacy_set(uuid, text) from public, anon, authenticated;
grant execute on function public.dm_privacy(uuid), public.dm_privacy_set(uuid, text) to authenticated, service_role;
