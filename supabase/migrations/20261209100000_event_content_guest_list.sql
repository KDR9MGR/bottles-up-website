-- The event page's own content, "Who's going", and the organizer's profile on an event.
--
--   * Itinerary ("Your night"), House rules, and Good to know and extra photos (columns that existed, with no way for an organizer to set them).
--     The organizer's save and list functions gain these. The rule is unchanged: an organizer changes DRAFTS; a published event's content is BottlesUp's.
--   * Who's going is off for every event until its organizer turns it on (a published event too: it is a switch, not content).
--     Only someone holding a paid ticket sees it. It lists personal profiles of other ticket holders: matched by a CONFIRMED account e-mail, never showing an e-mail or a phone;
--     only people who turned "show me on guest lists" on (it is off for everyone until they do), not a blocked pair, a private profile only to its approved followers, and nothing once the event is over.
--   * The organizer on an event page links to the business's own social profile (the event group profile), when it has one. No second set of tables.

-- Replaces live functions, so it first checks that each is exactly the version it was written against (20261013100000_organizer_events.sql).
-- If one differs (a change made directly in the database) or is missing, nothing here is applied.
do $guard$
declare
  v_live text;
  r record;
begin
  for r in
    select * from (values
      ('list_org_events', 'p_org uuid', 'e3775bc8513b97e334620dddce192a95'),
      ('save_org_event', 'p_org uuid, p_event uuid, p_details jsonb', '013d533b2d9757ce0b2049458c9fe9b3')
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

alter table public.site_events
  add column house_rules text[] not null default '{}',
  add column itinerary jsonb not null default '[]'::jsonb,
  add column guest_list_enabled boolean not null default false,
  add constraint site_events_itinerary_is_list check (jsonb_typeof(itinerary) = 'array');

-- Opt-in: nobody is listed until they turn it on themselves.
alter table public.site_profiles add column on_guest_lists boolean not null default false;

-- ---------------------------------------------------------------------------
-- 1. Reading what an organizer sends (internal)
-- ---------------------------------------------------------------------------

-- A list of short lines. Missing or JSON null is an empty list; blank lines are dropped.
create function public.org_event_lines(p jsonb, p_key text, p_label text, p_max_items int, p_max_len int)
returns text[]
language plpgsql
immutable
set search_path = public
as $$
declare
  v jsonb := p -> p_key;
  item jsonb;
  t text;
  v_out text[] := '{}';
begin
  if v is null or jsonb_typeof(v) = 'null' then return v_out; end if;
  if jsonb_typeof(v) <> 'array' then raise exception '% must be a list', p_label; end if;
  for item in select * from jsonb_array_elements(v) loop
    if jsonb_typeof(item) <> 'string' then raise exception '% must be a list of text', p_label; end if;
    t := btrim(item #>> '{}');
    continue when t = '';
    if length(t) > p_max_len then raise exception 'each line of % must be % characters or fewer', p_label, p_max_len; end if;
    v_out := v_out || t;
  end loop;
  if cardinality(v_out) > p_max_items then raise exception '% can have % lines at most', p_label, p_max_items; end if;
  return v_out;
end;
$$;

-- Extra photos: a list of https links.
create function public.org_event_photos(p jsonb)
returns text[]
language plpgsql
immutable
set search_path = public
as $$
declare
  v_out text[] := public.org_event_lines(p, 'gallery', 'photos', 8, 500);
  v_url text;
begin
  foreach v_url in array v_out loop
    if v_url !~ '^https://[^[:space:]]+$' then raise exception 'every photo must be an https link'; end if;
  end loop;
  return v_out;
end;
$$;

-- The night in order: [{"time": "22:00", "title": "Doors open"}]. The order given is kept: a night runs past midnight, so sorting by the clock would be wrong.
create function public.org_event_itinerary(p jsonb)
returns jsonb
language plpgsql
immutable
set search_path = public
as $$
declare
  v jsonb := p -> 'itinerary';
  item jsonb;
  v_time text;
  v_title text;
  v_out jsonb := '[]'::jsonb;
begin
  if v is null or jsonb_typeof(v) = 'null' then return v_out; end if;
  if jsonb_typeof(v) <> 'array' then raise exception 'the itinerary must be a list'; end if;
  if jsonb_array_length(v) > 20 then raise exception 'the itinerary can have 20 lines at most'; end if;
  for item in select * from jsonb_array_elements(v) loop
    if jsonb_typeof(item) <> 'object' then raise exception 'each itinerary line needs a time and what happens'; end if;
    perform public.org_event_only_keys(item, array['time', 'title']);
    v_time := public.org_event_text(item, 'time', 'itinerary time', 5, true);
    if v_time !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'an itinerary time looks like 22:00'; end if;
    v_title := public.org_event_text(item, 'title', 'itinerary text', 80, true);
    v_out := v_out || jsonb_build_array(jsonb_build_object('time', v_time, 'title', v_title));
  end loop;
  return v_out;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. The organizer's functions
-- ---------------------------------------------------------------------------

-- More columns than before, so the old one is dropped first. The app reads columns by name; the earlier ones are unchanged.
drop function public.list_org_events(uuid);
create function public.list_org_events(p_org uuid)
returns table (
  event_id uuid, title text, description text, venue_name text, address text, start_date timestamptz, end_date timestamptz,
  category text, capacity int, cover_image_url text, status text, ticket_tier_count int,
  gallery text[], good_to_know text[], house_rules text[], itinerary jsonb, guest_list_enabled boolean
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.require_org_organizer(p_org);
  return query
    select e.id, e.title, e.description, e.venue_name, e.address, e.start_date, e.end_date,
           e.category, e.capacity, e.cover_image_url, e.status,
           (select count(*)::int from public.site_ticket_tiers t where t.event_id = e.id),
           e.gallery, e.good_to_know, e.house_rules, e.itinerary, e.guest_list_enabled
    from public.site_events e
    where e.org_id = p_org
    order by e.start_date desc, e.created_at desc;
end;
$$;

-- p_event null adds a draft; otherwise changes that draft, and only the fields in p_details change.
create or replace function public.save_org_event(p_org uuid, p_event uuid, p_details jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_org public.site_organizations;
  v_ev public.site_events;
  v_title text; v_desc text; v_venue text; v_addr text; v_cat text; v_cover text;
  v_start timestamptz; v_end timestamptz; v_cap int;
  v_gallery text[]; v_good text[]; v_rules text[]; v_night jsonb;
  v_id uuid; v_n int;
begin
  perform public.require_org_organizer(p_org);
  -- NOT in this list, on purpose: status (an organizer cannot publish), org_id, slug, banner, lineup, organizer_*, guest_list_enabled (its own function).
  perform public.org_event_only_keys(p_details,
    array['title', 'description', 'venue_name', 'address', 'start_date', 'end_date', 'category', 'capacity', 'cover_image_url', 'gallery', 'good_to_know', 'house_rules', 'itinerary']);

  if p_event is null then
    select * into v_org from public.site_organizations where id = p_org for update;  -- serialises two adds, so the cap holds
    select count(*)::int into v_n from public.site_events where org_id = p_org;
    if v_n >= 200 then raise exception 'a business can have 200 events at most'; end if;

    v_title := public.org_event_text(p_details, 'title', 'title', 120, true);
    v_desc := public.org_event_text(p_details, 'description', 'description', 5000, true);
    v_venue := public.org_event_text(p_details, 'venue_name', 'venue name', 120, true);
    v_start := public.org_event_time(p_details, 'start_date', 'start date', true);
    v_end := public.org_event_time(p_details, 'end_date', 'end date', false);
    v_addr := public.org_event_text(p_details, 'address', 'address', 200, false);
    v_cat := public.org_event_text(p_details, 'category', 'category', 40, false);
    v_cap := public.org_event_int(p_details, 'capacity', 'capacity', 0, 100000);
    v_cover := public.org_event_url(p_details, 'cover_image_url', 'cover image');
    v_gallery := public.org_event_photos(p_details);
    v_good := public.org_event_lines(p_details, 'good_to_know', 'good to know', 10, 200);
    v_rules := public.org_event_lines(p_details, 'house_rules', 'house rules', 10, 200);
    v_night := public.org_event_itinerary(p_details);
    if v_end is not null and v_end <= v_start then raise exception 'the end must be after the start'; end if;

    insert into public.site_events (title, description, venue_name, address, start_date, end_date, category, capacity, cover_image_url, status, org_id, organizer_name,
                                    gallery, good_to_know, house_rules, itinerary)
    values (v_title, v_desc, v_venue, v_addr, v_start, v_end, v_cat, v_cap, v_cover, 'draft', p_org, v_org.name, v_gallery, v_good, v_rules, v_night)
    returning id into v_id;
    perform public.org_event_log('org_event.created', v_id, p_org, jsonb_build_object('title', v_title));
    return v_id;
  end if;

  select * into v_ev from public.site_events where id = p_event and org_id = p_org for update;
  if not found then raise exception 'event not found'; end if;
  if v_ev.status <> 'draft' then raise exception 'this event is published, so only BottlesUp can change it'; end if;

  -- Start from what is saved; change only what was sent.
  v_title := v_ev.title; v_desc := v_ev.description; v_venue := v_ev.venue_name; v_addr := v_ev.address;
  v_start := v_ev.start_date; v_end := v_ev.end_date; v_cat := v_ev.category; v_cap := v_ev.capacity; v_cover := v_ev.cover_image_url;
  v_gallery := v_ev.gallery; v_good := v_ev.good_to_know; v_rules := v_ev.house_rules; v_night := v_ev.itinerary;
  if p_details ? 'title' then v_title := public.org_event_text(p_details, 'title', 'title', 120, true); end if;
  if p_details ? 'description' then v_desc := public.org_event_text(p_details, 'description', 'description', 5000, true); end if;
  if p_details ? 'venue_name' then v_venue := public.org_event_text(p_details, 'venue_name', 'venue name', 120, true); end if;
  if p_details ? 'address' then v_addr := public.org_event_text(p_details, 'address', 'address', 200, false); end if;
  if p_details ? 'start_date' then v_start := public.org_event_time(p_details, 'start_date', 'start date', true); end if;
  if p_details ? 'end_date' then v_end := public.org_event_time(p_details, 'end_date', 'end date', false); end if;
  if p_details ? 'category' then v_cat := public.org_event_text(p_details, 'category', 'category', 40, false); end if;
  if p_details ? 'capacity' then v_cap := public.org_event_int(p_details, 'capacity', 'capacity', 0, 100000); end if;
  if p_details ? 'cover_image_url' then v_cover := public.org_event_url(p_details, 'cover_image_url', 'cover image'); end if;
  if p_details ? 'gallery' then v_gallery := public.org_event_photos(p_details); end if;
  if p_details ? 'good_to_know' then v_good := public.org_event_lines(p_details, 'good_to_know', 'good to know', 10, 200); end if;
  if p_details ? 'house_rules' then v_rules := public.org_event_lines(p_details, 'house_rules', 'house rules', 10, 200); end if;
  if p_details ? 'itinerary' then v_night := public.org_event_itinerary(p_details); end if;
  if v_end is not null and v_end <= v_start then raise exception 'the end must be after the start'; end if;

  update public.site_events set
    title = v_title, description = v_desc, venue_name = v_venue, address = v_addr, start_date = v_start, end_date = v_end,
    category = v_cat, capacity = v_cap, cover_image_url = v_cover, gallery = v_gallery, good_to_know = v_good, house_rules = v_rules, itinerary = v_night
  where id = p_event;
  perform public.org_event_log('org_event.updated', p_event, p_org, jsonb_build_object('title', v_title));
  return p_event;
end;
$$;

create function public.set_org_event_guest_list(p_org uuid, p_event uuid, p_on boolean)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_org_organizer(p_org);
  if p_on is null then raise exception 'choose on or off'; end if;
  update public.site_events set guest_list_enabled = p_on where id = p_event and org_id = p_org;
  if not found then raise exception 'event not found'; end if;
  perform public.org_event_log('org_event.guest_list', p_event, p_org, jsonb_build_object('on', p_on));
  return p_on;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. What a customer's app asks
-- ---------------------------------------------------------------------------

-- Who else is going. {"available": false} whenever it is not for this person to see, whatever the reason.
create function public.event_guest_list(p_actor uuid, p_event uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_email text := lower(btrim(coalesce(auth.email(), '')));
  v_ids uuid[];
begin
  perform public.profile_require_actor(p_actor);
  if not public.feature_enabled('social') then return jsonb_build_object('available', false); end if;
  if v_email = ''
     or not exists (select 1 from public.site_profiles s where s.id = p_actor and s.kind = 'personal' and s.status = 'active')
     or not exists (select 1 from public.site_events e
                    where e.id = p_event and e.status = 'published' and e.guest_list_enabled and coalesce(e.end_date, e.start_date + interval '12 hours') > now())
     or not exists (select 1 from public.site_orders o where o.event_id = p_event and o.status = 'paid' and lower(btrim(o.customer_email)) = v_email) then
    return jsonb_build_object('available', false);
  end if;

  -- People the viewer follows come first, then everyone else.
  select coalesce(array_agg(g.id order by g.followed desc, g.created_at, g.id), '{}') into v_ids
  from (
    select s.id, s.created_at,
           exists (select 1 from public.site_follows f where f.follower = p_actor and f.followed = s.id and f.status = 'active') as followed
    from public.site_profiles s
    join auth.users u on u.id = s.user_id and u.email_confirmed_at is not null
    where s.kind = 'personal' and s.status = 'active' and s.on_guest_lists and s.id <> p_actor
      and exists (select 1 from public.site_orders o where o.event_id = p_event and o.status = 'paid' and lower(btrim(o.customer_email)) = lower(u.email))
      and not public.profile_blocked_between(p_actor, s.id)
  ) g
  join public.site_profiles p on p.id = g.id
  where p.privacy = 'public' or g.followed;

  return jsonb_build_object(
    'available', true,
    'count', cardinality(v_ids),
    'people', coalesce((select jsonb_agg(public.profile_mini(t.id) order by t.ord) from unnest(v_ids[1:100]) with ordinality as t(id, ord)), '[]'::jsonb)
  );
end;
$$;

create function public.guest_list_privacy(p_actor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_show boolean;
begin
  perform public.profile_require_actor(p_actor);
  select s.on_guest_lists into v_show from public.site_profiles s where s.id = p_actor and s.kind = 'personal';
  if v_show is null then raise exception 'Only a person''s own profile has this setting.'; end if;
  return jsonb_build_object('show', v_show);
end;
$$;

create function public.guest_list_privacy_set(p_actor uuid, p_show boolean)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.profile_require_actor(p_actor);
  if p_show is null then raise exception 'Choose on or off.'; end if;
  update public.site_profiles set on_guest_lists = p_show where id = p_actor and kind = 'personal';
  if not found then raise exception 'Only a person''s own profile has this setting.'; end if;
  return jsonb_build_object('show', p_show);
end;
$$;

-- The organizer's own profile for a published event, or null.
create function public.event_organizer_profile(p_actor uuid, p_event uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  perform public.profile_require_actor(p_actor);
  if not public.feature_enabled('social') then return null; end if;
  select s.id into v_id
  from public.site_events e
  join public.site_profiles s on s.org_id = e.org_id and s.venue_id is null and s.kind = 'business' and s.status = 'active'
  where e.id = p_event and e.status = 'published'
  limit 1;
  if v_id is null or not (public.profile_visible(p_actor, v_id) or public.profile_is_mine(v_id)) then return null; end if;
  return public.profile_mini(v_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Who may call what
-- ---------------------------------------------------------------------------
revoke all on function
  public.org_event_lines(jsonb, text, text, int, int), public.org_event_photos(jsonb), public.org_event_itinerary(jsonb)
from public, anon, authenticated;

revoke all on function
  public.list_org_events(uuid), public.set_org_event_guest_list(uuid, uuid, boolean), public.event_guest_list(uuid, uuid),
  public.guest_list_privacy(uuid), public.guest_list_privacy_set(uuid, boolean), public.event_organizer_profile(uuid, uuid)
from public, anon;
grant execute on function
  public.list_org_events(uuid), public.set_org_event_guest_list(uuid, uuid, boolean), public.event_guest_list(uuid, uuid),
  public.guest_list_privacy(uuid), public.guest_list_privacy_set(uuid, boolean), public.event_organizer_profile(uuid, uuid)
to authenticated, service_role;
