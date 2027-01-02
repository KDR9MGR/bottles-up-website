-- A guest's own VIP memberships (the 2027 design's "VIP perks" screen). The venue keeps the list (20261018160000_vip_guests.sql); until now
-- the guest had no way to see that they are on it or what they are entitled to.
--
--   * Matched by the signed-in account's CONFIRMED e-mail address against the address the venue wrote down. An unconfirmed address matches
--     nothing: the answer carries the credential code shown at the door.
--   * Never the venue's private notes, service preferences, phone or e-mail. The host is named by first name only.
--   * Ended and expired memberships, and venues that are not published, are not listed.
--   * "Used tonight" counts the venue's own business night (before 6 am still belongs to the evening before), as the door and server do.

create function public.vip_mine()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_email text;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  select lower(u.email) into v_email from auth.users u where u.id = auth.uid() and u.email_confirmed_at is not null;
  if v_email is null or v_email = '' then return '[]'::jsonb; end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
        'member_id', m.id,
        'venue_id', v.id,
        'venue_name', v.name,
        'venue_image', v.cover_image_url,
        'tier', m.tier,
        'status', public.vip_status(m, n.night),
        'since', m.valid_from,
        'valid_until', m.valid_until,
        'credential_code', m.credential_code,
        'host', (select nullif(split_part(btrim(pr.name), ' ', 1), '') from public.profiles pr where pr.id = m.host_user),
        'perks', coalesce((
          select jsonb_agg(jsonb_build_object(
              'perk_id', k.id, 'kind', k.kind, 'label', k.label, 'max_uses', k.max_uses, 'period', k.period,
              'used', (select count(*)::int from public.site_vip_redemptions r
                       where r.perk_id = k.id and (k.period = 'total' or r.business_night = n.night))
            ) order by k.created_at, k.id)
          from public.site_vip_perks k where k.member_id = m.id and k.active), '[]'::jsonb)
      ) order by lower(v.name), m.created_at)
    from public.site_vip_members m
    join public.site_venues v on v.id = m.venue_id and v.status = 'published'
    cross join lateral (select ((now() at time zone public.venue_timezone(v.id)) - interval '6 hours')::date as night) n
    where lower(m.email) = v_email
      and public.vip_status(m, n.night) in ('active', 'upcoming')
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.vip_mine() from public, anon;
grant execute on function public.vip_mine() to authenticated, service_role;
