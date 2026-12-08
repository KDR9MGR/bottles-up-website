-- A private venue address: ticket holders see it from a set time, and nobody else sees it at all.
--
--   * `site_events` is readable by everyone, so the address of a private event is NEVER stored there: it lives in its own table that no one can
--     read directly. The event only says that its address is private. Making an event private clears its public address.
--   * A private event cannot be linked to a listed venue, because that venue's own page shows an address. The venue NAME stays public: the
--     organizer writes something that does not give the place away.
--   * It is shown to someone whose CONFIRMED account e-mail holds a paid ticket, from N hours before the start (24 unless chosen) or from a set
--     time, and no later than the start. It stops being shown once the event is over.
--   * The rule for organizers is unchanged: they change DRAFTS; BottlesUp changes a published event.
--
-- Adds only: no existing function is replaced, and every event already saved stays public, as it is.

alter table public.site_events
  add column is_private_location boolean not null default false,
  add constraint site_events_private_has_no_public_place check (not is_private_location or (address is null and venue_id is null));

create table public.site_event_private_locations (
  event_id uuid primary key references public.site_events (id) on delete cascade,
  address text not null check (length(btrim(address)) between 3 and 200),
  reveal_hours_before int not null default 24 check (reveal_hours_before between 1 and 168),
  -- When set, used instead of the hours.
  reveal_at timestamptz,
  updated_by uuid,
  updated_at timestamptz not null default now()
);
alter table public.site_event_private_locations enable row level security;
revoke all on table public.site_event_private_locations from public, anon, authenticated;

-- The same rule as the constraint, in words a person can act on.
create function public.site_events_keep_private_place()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.is_private_location and new.address is not null then
    raise exception 'This event''s address is private. Change it under Private address.';
  end if;
  if new.is_private_location and new.venue_id is not null then
    raise exception 'This event''s address is private, so it cannot be linked to a listed venue.';
  end if;
  return new;
end;
$$;
create trigger site_events_keep_private_place
  before insert or update on public.site_events
  for each row execute function public.site_events_keep_private_place();

-- ---------------------------------------------------------------------------
-- 1. Writing it (internal; each caller below checks who is asking)
-- ---------------------------------------------------------------------------
create function public.event_location_write(p_event uuid, p_private boolean, p_address text, p_hours int, p_reveal_at timestamptz)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  e public.site_events;
  v_address text := nullif(btrim(coalesce(p_address, '')), '');
  v_hours int := coalesce(p_hours, 24);
begin
  select * into e from public.site_events where id = p_event for update;
  if not found then raise exception 'event not found'; end if;
  if p_private is null then raise exception 'choose private or public'; end if;

  -- Back to public: the private address is thrown away, never copied into the public field. Whoever wants it public types it there.
  if not p_private then
    delete from public.site_event_private_locations where event_id = p_event;
    update public.site_events set is_private_location = false where id = p_event and is_private_location;
    return;
  end if;

  if e.venue_id is not null then
    raise exception 'This event is linked to a listed venue, whose address is public. Remove the venue first.';
  end if;
  if v_address is null or length(v_address) < 3 or length(v_address) > 200 then
    raise exception 'Write the private address (3 to 200 characters).';
  end if;
  if position(lower(v_address) in lower(e.venue_name)) > 0 then
    raise exception 'The venue name is shown to everyone. Take the address out of it first.';
  end if;
  if v_hours < 1 or v_hours > 168 then raise exception 'The address can be shown 1 to 168 hours before the start.'; end if;
  if p_reveal_at is not null and p_reveal_at > e.start_date then raise exception 'The address must be shown before the event starts.'; end if;

  update public.site_events set is_private_location = true, address = null where id = p_event;
  insert into public.site_event_private_locations (event_id, address, reveal_hours_before, reveal_at, updated_by)
  values (p_event, v_address, v_hours, p_reveal_at, auth.uid())
  on conflict (event_id) do update
    set address = excluded.address, reveal_hours_before = excluded.reveal_hours_before, reveal_at = excluded.reveal_at,
        updated_by = excluded.updated_by, updated_at = now();
end;
$$;

-- When ticket holders start to see it: the set time or N hours before, and never later than the start (a date can move after it was chosen).
create function public.event_location_shows_at(p_start timestamptz, p_hours int, p_reveal_at timestamptz)
returns timestamptz
language sql
immutable
set search_path = public
as $$
  select least(coalesce(p_reveal_at, p_start - make_interval(hours => p_hours)), p_start)
$$;

-- ---------------------------------------------------------------------------
-- 2. The organizer
-- ---------------------------------------------------------------------------

-- The private events of the business, with what was saved.
create function public.list_org_event_locations(p_org uuid)
returns table (event_id uuid, address text, reveal_hours_before int, reveal_at timestamptz, shows_at timestamptz)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.require_org_organizer(p_org);
  return query
    select e.id, l.address, l.reveal_hours_before, l.reveal_at, public.event_location_shows_at(e.start_date, l.reveal_hours_before, l.reveal_at)
    from public.site_events e
    join public.site_event_private_locations l on l.event_id = e.id
    where e.org_id = p_org and e.is_private_location;
end;
$$;

create function public.set_org_event_location(p_org uuid, p_event uuid, p_private boolean, p_address text default null, p_hours int default 24, p_reveal_at timestamptz default null)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
begin
  perform public.require_org_organizer(p_org);
  select e.status into v_status from public.site_events e where e.id = p_event and e.org_id = p_org for update;
  if not found then raise exception 'event not found'; end if;
  if v_status <> 'draft' then raise exception 'this event is published, so only BottlesUp can change it'; end if;
  perform public.event_location_write(p_event, p_private, p_address, p_hours, p_reveal_at);
  -- Never the address itself: the log is read more widely than the address may be.
  perform public.org_event_log('org_event.location', p_event, p_org, jsonb_build_object('private', p_private));
  return p_private;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. BottlesUp's CMS
-- ---------------------------------------------------------------------------
create function public.cms_event_location(p_event uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v jsonb;
begin
  if auth.uid() is null or not public.is_cms_admin() then raise exception 'Only a BottlesUp admin can see this.'; end if;
  select jsonb_build_object('private', true, 'address', l.address, 'reveal_hours_before', l.reveal_hours_before, 'reveal_at', l.reveal_at)
    into v
    from public.site_events e
    join public.site_event_private_locations l on l.event_id = e.id
   where e.id = p_event and e.is_private_location;
  return coalesce(v, jsonb_build_object('private', false));
end;
$$;

create function public.cms_set_event_location(p_event uuid, p_private boolean, p_address text default null, p_hours int default 24, p_reveal_at timestamptz default null)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not public.is_cms_admin() then raise exception 'Only a BottlesUp admin can do this.'; end if;
  perform public.event_location_write(p_event, p_private, p_address, p_hours, p_reveal_at);
  return p_private;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. What a customer asks
-- ---------------------------------------------------------------------------

-- {"private": false} for an ordinary event. For a private one:
--   no ticket (or signed out, or e-mail not confirmed)  {"private": true, "has_ticket": false}
--   a ticket, before the time                           {"private": true, "has_ticket": true, "shows_at": ..., "address": null}
--   a ticket, from the time                             the same with the address
--   a ticket, after the event                           {"private": true, "has_ticket": true, "over": true}
create function public.my_event_location(p_event uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  e public.site_events;
  l public.site_event_private_locations;
  v_email text;
  v_holder boolean := false;
  v_shows_at timestamptz;
begin
  select * into e from public.site_events where id = p_event;
  if not found or not e.is_private_location then return jsonb_build_object('private', false); end if;

  select lower(btrim(u.email)) into v_email from auth.users u where u.id = auth.uid() and u.email_confirmed_at is not null;
  if coalesce(v_email, '') <> '' then
    v_holder := exists (select 1 from public.site_orders o where o.event_id = p_event and o.status = 'paid' and lower(btrim(o.customer_email)) = v_email);
  end if;
  if not v_holder then
    -- Nothing is said about an event that is not public.
    return case when e.status = 'published' then jsonb_build_object('private', true, 'has_ticket', false) else jsonb_build_object('private', false) end;
  end if;

  if coalesce(e.end_date, e.start_date + interval '12 hours') <= now() then
    return jsonb_build_object('private', true, 'has_ticket', true, 'over', true);
  end if;

  select * into l from public.site_event_private_locations where event_id = p_event;
  if not found then return jsonb_build_object('private', true, 'has_ticket', true, 'shows_at', null, 'address', null); end if;
  v_shows_at := public.event_location_shows_at(e.start_date, l.reveal_hours_before, l.reveal_at);
  return jsonb_build_object('private', true, 'has_ticket', true, 'shows_at', v_shows_at, 'address', case when now() >= v_shows_at then l.address end);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Who may call what
-- ---------------------------------------------------------------------------
revoke all on function
  public.site_events_keep_private_place(), public.event_location_write(uuid, boolean, text, int, timestamptz),
  public.event_location_shows_at(timestamptz, int, timestamptz)
from public, anon, authenticated;

revoke all on function
  public.list_org_event_locations(uuid), public.set_org_event_location(uuid, uuid, boolean, text, int, timestamptz),
  public.cms_event_location(uuid), public.cms_set_event_location(uuid, boolean, text, int, timestamptz), public.my_event_location(uuid)
from public, anon;
grant execute on function
  public.list_org_event_locations(uuid), public.set_org_event_location(uuid, uuid, boolean, text, int, timestamptz),
  public.cms_event_location(uuid), public.cms_set_event_location(uuid, boolean, text, int, timestamptz), public.my_event_location(uuid)
to authenticated, service_role;
-- The public event page asks too; signed out, the answer never carries more than "private".
grant execute on function public.my_event_location(uuid) to anon;
