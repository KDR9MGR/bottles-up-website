-- A person's look on their profile (the 2027 design's "Edit profile"): a short status under the name ("Out this weekend"), a
-- banner photo, and whether their social links are shown to others. Business profiles could already take a banner through profile_update_business; a person's own profile had no way to.
--
--   * Only somebody who may change the profile's details may change these ('content' permission).
--   * A banner has to be a photo the signed-in person uploaded to their own folder: never a link to somewhere else, which could be used to
--     find out who opens the profile.
--   * The status is checked against the community's banned words, like every other text.
--
--   * Links can be kept but hidden: only the owner still sees them.
--
-- profile_card is replaced with the same function plus 'status_line' and 'show_links', and the links left out when they are hidden.

-- Replaces a live function (profile_card), so it first checks that it is exactly the version this was written against
-- (20261101110000_social_profiles.sql). If it differs (a change made directly in the database) or is missing, nothing here is applied.
do $guard$
declare
  v_live text;
begin
  select md5(btrim(regexp_replace(p.prosrc, '\s+', ' ', 'g')) || '|' || p.prosecdef::text || '|' || coalesce(p.proconfig::text, ''))
    into v_live
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'profile_card' and pg_get_function_identity_arguments(p.oid) = 'p_viewer uuid, p_id uuid';
  if v_live is null then
    raise exception 'public.profile_card() does not exist in this database. Nothing was changed.';
  end if;
  if v_live <> '116e175309427dd775e0350485d1cb06' then
    raise exception 'profile_card() in this database differs from the version this change was written against (live fingerprint %). It was NOT replaced, because that could undo a change made directly in the database. Nothing was changed.', v_live;
  end if;
end
$guard$;

alter table public.site_profiles
  add column status_line text check (status_line is null or char_length(status_line) <= 80),
  add column show_links boolean not null default true;

create function public.profile_set_look(p_actor uuid, p_status_line text default null, p_cover_url text default null, p_show_links boolean default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_status text;
  v_cover text;
begin
  perform public.profile_require_permission(p_actor, 'content');
  if not public.feature_enabled('social') then raise exception 'Profiles are not open yet.'; end if;

  -- Left out (null) stays as it is; empty takes it away.
  if p_status_line is not null then
    v_status := nullif(btrim(regexp_replace(p_status_line, '\s+', ' ', 'g')), '');
    if char_length(v_status) > 80 then raise exception 'A status can be 80 characters at most.'; end if;
    if not public.social_text_ok(v_status) then raise exception 'That text goes against our community rules.'; end if;
  end if;
  if p_cover_url is not null then
    v_cover := nullif(btrim(p_cover_url), '');
    if v_cover is not null and (v_cover !~ '^https://' or char_length(v_cover) > 500
        or position('/storage/v1/object/public/media/profiles/users/' || v_uid::text || '/' in v_cover) = 0) then
      raise exception 'Choose a photo from your phone.';
    end if;
  end if;

  update public.site_profiles s set
    status_line = case when p_status_line is null then s.status_line else v_status end,
    show_links = coalesce(p_show_links, s.show_links),
    cover_url = case when p_cover_url is null then s.cover_url else v_cover end
  where s.id = p_actor;
  return public.profile_card(p_actor, p_actor);
end;
$$;

revoke all on function public.profile_set_look(uuid, text, text, boolean) from public, anon;
grant execute on function public.profile_set_look(uuid, text, text, boolean) to authenticated, service_role;

create or replace function public.profile_card(p_viewer uuid, p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  p public.site_profiles;
  pr public.profiles;
  v_follow text := 'none';
  v_follows_me boolean := false;
  v_blocked boolean := false;
  v_mine boolean := public.profile_is_mine(p_id);
  v_content boolean;
begin
  select * into p from public.site_profiles where id = p_id;
  if not found then return null; end if;
  if p.kind = 'personal' then
    select * into pr from public.profiles where id = p.user_id;
  end if;

  if p_viewer is not null and p_viewer <> p_id then
    select f.status into v_follow from public.site_follows f where f.follower = p_viewer and f.followed = p_id;
    v_follow := coalesce(v_follow, 'none');
    v_follows_me := exists (select 1 from public.site_follows f where f.follower = p_id and f.followed = p_viewer and f.status = 'active');
    v_blocked := exists (select 1 from public.site_blocks b where b.blocker_key = public.profile_key(p_viewer) and b.blocked_key = public.profile_key(p_id));
  end if;
  v_content := p.privacy = 'public' or v_mine or v_follow = 'active';

  return jsonb_build_object(
    'id', p.id,
    'kind', p.kind,
    'handle', case p.kind when 'personal' then pr.username else p.handle end,
    'display_name', case p.kind when 'personal' then coalesce(nullif(btrim(pr.name), ''), pr.username) else p.display_name end,
    'category', p.category,
    'bio', case p.kind when 'personal' then pr.bio else p.bio end,
    'city', case p.kind when 'personal' then pr.city else p.city end,
    'avatar_url', case p.kind when 'personal' then pr.avatar_url else p.avatar_url end,
    'cover_url', p.cover_url,
    'status_line', p.status_line,
    'social_links', case when p.show_links or v_mine then case p.kind when 'personal' then pr.social_links else p.social_links end else '{}'::jsonb end,
    'show_links', p.show_links,
    'privacy', p.privacy,
    'status', p.status,
    'verified', (public.profile_badge(p.id) ->> 'verified')::boolean,
    'rank', public.profile_badge(p.id) -> 'rank',
    'interests', case when v_mine then to_jsonb(p.interests) else '[]'::jsonb end,
    'followers', (select count(*) from public.site_follows f join public.site_profiles s on s.id = f.follower
                  where f.followed = p.id and f.status = 'active' and s.status = 'active'),
    'following', (select count(*) from public.site_follows f join public.site_profiles s on s.id = f.followed
                  where f.follower = p.id and f.status = 'active' and s.status = 'active'),
    'is_mine', v_mine,
    'relation', jsonb_build_object('follow', v_follow, 'follows_me', v_follows_me, 'blocked', v_blocked),
    'can_see_content', v_content
  );
end;
$$;
