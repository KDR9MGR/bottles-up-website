-- The CMS side of a profile's banner and status line (20270102100000_profile_look.sql): a BottlesUp admin can see them and take an
-- offensive one off, without suspending the whole person. Adds only; no existing function is replaced.

create function public.cms_profile_looks(p_profiles uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not public.is_cms_admin() then raise exception 'Only a BottlesUp admin can see this.'; end if;
  if cardinality(p_profiles) > 200 then raise exception 'Ask for up to 200 profiles at a time.'; end if;
  return coalesce((
    select jsonb_object_agg(s.id, jsonb_build_object('cover_url', s.cover_url, 'status_line', s.status_line))
    from public.site_profiles s
    where s.id = any(p_profiles) and (s.cover_url is not null or s.status_line is not null)
  ), '{}'::jsonb);
end;
$$;

create function public.cms_profile_clear_look(p_profile uuid, p_banner boolean default false, p_status boolean default false, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  s public.site_profiles;
begin
  if auth.uid() is null or not public.is_cms_admin() then raise exception 'Only a BottlesUp admin can change this.'; end if;
  if not coalesce(p_banner, false) and not coalesce(p_status, false) then raise exception 'Choose the banner or the status.'; end if;
  if v_note is not null and char_length(v_note) > 500 then raise exception 'Keep the note to 500 characters.'; end if;
  select * into s from public.site_profiles where id = p_profile for update;
  if s.id is null then raise exception 'There is no such profile.'; end if;

  update public.site_profiles set
    cover_url = case when p_banner then null else cover_url end,
    status_line = case when p_status then null else status_line end
  where id = p_profile;
  -- What was there is written down, so it can be looked at (or put right) later.
  insert into public.audit_log (actor_id, actor_email, action, entity_type, entity_id, details)
  values (auth.uid(), coalesce(nullif(auth.jwt() ->> 'email', ''), 'unknown'), 'profile_look_removed', 'profile', p_profile::text,
          jsonb_build_object('note', v_note, 'banner', case when p_banner then s.cover_url end, 'status', case when p_status then s.status_line end));
  return jsonb_build_object('removed', true);
end;
$$;

revoke all on function public.cms_profile_looks(uuid[]), public.cms_profile_clear_look(uuid, boolean, boolean, text) from public, anon;
grant execute on function public.cms_profile_looks(uuid[]), public.cms_profile_clear_look(uuid, boolean, boolean, text) to authenticated, service_role;
