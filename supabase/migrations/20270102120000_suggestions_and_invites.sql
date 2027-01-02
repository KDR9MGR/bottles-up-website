-- Two things from the 2027 customer app design: "Suggested for you" people, and "Invite friends" to an event.
--
-- Suggestions: profiles the person does not follow yet, each with the reason it is shown: they follow you, people you follow follow them,
-- they are in your city, or they are popular. Never a blocked pair, a suspended profile, or a private account (unless it already follows you).
--
-- Invitations:
--   * Only from a person's own profile, and only to people who follow that profile: they chose to hear from them.
--   * The event must be published and not over. No message text, so nothing to moderate; an invitation carries no ticket and no address.
--   * At most 50 invitations a day from one person. Inviting somebody twice changes nothing, and a declined invitation stays declined.

create function public.profile_suggestions(p_actor uuid, p_limit int default 10)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_limit int := least(greatest(coalesce(p_limit, 10), 1), 30);
  v_city text;
begin
  perform public.profile_require_actor(p_actor);
  if not public.feature_enabled('social') then return '[]'::jsonb; end if;
  select nullif(lower(btrim(case s.kind when 'personal' then pr.city else s.city end)), '') into v_city
    from public.site_profiles s left join public.profiles pr on pr.id = s.user_id and s.kind = 'personal'
   where s.id = p_actor;

  return coalesce((
    with fans as (
      select f.follower as id from public.site_follows f where f.followed = p_actor and f.status = 'active'
    ),
    friends as (   -- whom the people I follow follow, with one of them to name
      select f2.followed as id, count(*)::int as n, (array_agg(f2.follower order by f2.created_at desc))[1] as via
      from public.site_follows f1
      join public.site_follows f2 on f2.follower = f1.followed and f2.status = 'active'
      where f1.follower = p_actor and f1.status = 'active'
      group by f2.followed
      order by count(*) desc, f2.followed
      limit 200
    ),
    local as (
      select s.id from public.site_profiles s
      left join public.profiles pr on pr.id = s.user_id and s.kind = 'personal'
      where v_city is not null and s.status = 'active' and s.privacy = 'public'
        and lower(btrim(case s.kind when 'personal' then pr.city else s.city end)) = v_city
      order by s.created_at desc
      limit 200
    ),
    popular as (
      select f.followed as id from public.site_follows f where f.status = 'active' group by f.followed order by count(*) desc, f.followed limit 100
    ),
    candidates as (
      select id from fans union select id from friends union select id from local union select id from popular
    )
    select jsonb_agg(public.profile_card(p_actor, m.id) || jsonb_build_object('reason', m.reason) order by m.score desc, m.followers desc, m.id)
    from (
      select s.id,
             (select count(*) from public.site_follows f where f.followed = s.id and f.status = 'active') as followers,
             case when fa.id is not null then 3000 else 0 end + coalesce(least(fr.n, 20), 0) * 100 + case when lo.id is not null then 50 else 0 end as score,
             case
               when fa.id is not null then jsonb_build_object('kind', 'follows_you')
               when fr.id is not null then jsonb_build_object('kind', 'followed_by', 'name', public.profile_mini(fr.via) ->> 'display_name', 'others', fr.n - 1)
               when lo.id is not null then jsonb_build_object('kind', 'city')
               else jsonb_build_object('kind', 'popular')
             end as reason
      from candidates c
      join public.site_profiles s on s.id = c.id
      left join public.profiles pr on pr.id = s.user_id and s.kind = 'personal'
      left join fans fa on fa.id = s.id
      left join friends fr on fr.id = s.id
      left join local lo on lo.id = s.id
      where s.status = 'active' and s.id <> p_actor and not public.profile_is_mine(s.id)
        and not exists (select 1 from public.site_follows f where f.follower = p_actor and f.followed = s.id)
        and (s.privacy = 'public' or fa.id is not null)
        and (s.kind = 'business' or pr.username is not null)
        and not public.profile_blocked_between(p_actor, s.id)
      order by score desc, followers desc, s.id
      limit v_limit
    ) m
  ), '[]'::jsonb);
end;
$$;

create table public.site_event_invites (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.site_events (id) on delete cascade,
  inviter uuid not null references public.site_profiles (id) on delete cascade,
  invitee uuid not null references public.site_profiles (id) on delete cascade,
  declined_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  unique (event_id, inviter, invitee),
  check (inviter <> invitee)
);
create index site_event_invites_invitee_idx on public.site_event_invites (invitee, created_at desc);
create index site_event_invites_inviter_idx on public.site_event_invites (inviter, created_at desc);
alter table public.site_event_invites enable row level security;
revoke all on table public.site_event_invites from public, anon, authenticated;

-- The shared check: the caller acting as their OWN personal profile, social on, the event published and not over.
create function public.event_invite_require(p_actor uuid, p_event uuid)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.profile_require_actor(p_actor);
  if not public.feature_enabled('social') then raise exception 'Invitations are not open yet.'; end if;
  if not exists (select 1 from public.site_profiles s where s.id = p_actor and s.kind = 'personal' and s.user_id = auth.uid()) then
    raise exception 'Invite friends from your own profile.';
  end if;
  if not exists (select 1 from public.site_events e where e.id = p_event and e.status = 'published' and coalesce(e.end_date, e.start_date + interval '12 hours') > now()) then
    raise exception 'This event isn''t open for invitations.';
  end if;
end;
$$;

-- The people who follow the caller, and whether each is already invited.
create function public.event_invite_friends(p_actor uuid, p_event uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.event_invite_require(p_actor, p_event);
  return coalesce((
    select jsonb_agg(public.profile_mini(m.id) || jsonb_build_object('invited', m.invited) order by m.invited, m.sort_name, m.id)
    from (
      select s.id, lower(coalesce(nullif(btrim(pr.name), ''), pr.username)) as sort_name,
             exists (select 1 from public.site_event_invites i where i.event_id = p_event and i.inviter = p_actor and i.invitee = s.id) as invited
      from public.site_follows f
      join public.site_profiles s on s.id = f.follower and s.kind = 'personal' and s.status = 'active'
      join public.profiles pr on pr.id = s.user_id
      where f.followed = p_actor and f.status = 'active' and not public.profile_blocked_between(p_actor, s.id)
      order by f.created_at desc
      limit 200
    ) m
  ), '[]'::jsonb);
end;
$$;

create function public.event_invite_send(p_actor uuid, p_event uuid, p_to uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ids uuid[];
  v_today int;
  v_sent int;
begin
  perform public.event_invite_require(p_actor, p_event);
  if p_to is null or cardinality(p_to) = 0 then raise exception 'Choose who to invite.'; end if;
  if cardinality(p_to) > 30 then raise exception 'Invite up to 30 people at a time.'; end if;
  -- One person's sends are counted one at a time, so two at once cannot pass the daily limit.
  perform pg_advisory_xact_lock(hashtextextended('event_invite:' || p_actor::text, 0));

  -- Only followers; anyone else in the list is left out, not explained, so nothing is learnt about who blocked whom.
  select coalesce(array_agg(distinct s.id), '{}') into v_ids
    from unnest(p_to) t(id)
    join public.site_follows f on f.follower = t.id and f.followed = p_actor and f.status = 'active'
    join public.site_profiles s on s.id = t.id and s.kind = 'personal' and s.status = 'active'
   where not public.profile_blocked_between(p_actor, s.id)
     and not exists (select 1 from public.site_event_invites i where i.event_id = p_event and i.inviter = p_actor and i.invitee = s.id);

  select count(*) into v_today from public.site_event_invites i where i.inviter = p_actor and i.created_at > now() - interval '24 hours';
  if v_today + cardinality(v_ids) > 50 then raise exception 'You can send 50 invitations a day.'; end if;

  insert into public.site_event_invites (event_id, inviter, invitee)
  select p_event, p_actor, unnest(v_ids)
  on conflict do nothing;
  get diagnostics v_sent = row_count;
  return jsonb_build_object('sent', v_sent);
end;
$$;

-- Invitations to the caller for events that are not over, newest first.
create function public.event_invites_mine(p_actor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_email text;
begin
  perform public.profile_require_actor(p_actor);
  if not public.feature_enabled('social') then return '[]'::jsonb; end if;
  select lower(btrim(u.email)) into v_email from auth.users u where u.id = auth.uid() and u.email_confirmed_at is not null;

  return coalesce((
    select jsonb_agg(m.invite order by m.created_at desc, m.id)
    from (
      select i.id, i.created_at, jsonb_build_object(
               'invite_id', i.id,
               'sent_at', i.created_at,
               'declined', i.declined_at is not null,
               -- A paid ticket under the confirmed address.
               'going', v_email is not null and exists (select 1 from public.site_orders o where o.event_id = e.id and o.status = 'paid' and lower(btrim(o.customer_email)) = v_email),
               'from', public.profile_mini(i.inviter),
               'event', jsonb_build_object('id', e.id, 'title', e.title, 'venue_name', e.venue_name, 'start_date', e.start_date, 'end_date', e.end_date, 'cover_image_url', e.cover_image_url)
             ) as invite
      from public.site_event_invites i
      join public.site_events e on e.id = i.event_id and e.status = 'published' and coalesce(e.end_date, e.start_date + interval '12 hours') > now()
      join public.site_profiles s on s.id = i.inviter and s.status = 'active'
      where i.invitee = p_actor and not public.profile_blocked_between(p_actor, i.inviter)
      order by i.created_at desc
      limit 100
    ) m
  ), '[]'::jsonb);
end;
$$;

create function public.event_invite_decline(p_actor uuid, p_invite uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.profile_require_actor(p_actor);
  update public.site_event_invites set declined_at = coalesce(declined_at, now()) where id = p_invite and invitee = p_actor;
  if not found then raise exception 'This invitation isn''t available.'; end if;
  return jsonb_build_object('declined', true);
end;
$$;

revoke all on function public.event_invite_require(uuid, uuid) from public, anon, authenticated;
revoke all on function public.profile_suggestions(uuid, int), public.event_invite_friends(uuid, uuid), public.event_invite_send(uuid, uuid, uuid[]),
  public.event_invites_mine(uuid), public.event_invite_decline(uuid, uuid) from public, anon;
grant execute on function public.profile_suggestions(uuid, int), public.event_invite_friends(uuid, uuid), public.event_invite_send(uuid, uuid, uuid[]),
  public.event_invites_mine(uuid), public.event_invite_decline(uuid, uuid) to authenticated, service_role;
