-- A person's status line and banner photo. What matters: only somebody who may change the profile can, a banner can only be a photo the
-- signed-in person uploaded themselves, banned words are refused, and "left out" is not the same as "take it away".
begin;

do $$
declare
  admin_u constant uuid := '00000000-0000-0000-0000-0000000000a2';
  ann constant uuid := '00000000-0000-0000-0000-000000000ea1';
  bob constant uuid := '00000000-0000-0000-0000-000000000ea2';
  a_e constant text := 'ann@look.example'; b_e constant text := 'bob@look.example';
  p_ann uuid; p_bob uuid;
  mine text;
begin
  insert into auth.users (id, email) values (ann, a_e), (bob, b_e);
  insert into public.profiles (id, name, email) values (ann, 'Ann', a_e), (bob, 'Bob', b_e);
  mine := 'https://x.supabase.co/storage/v1/object/public/media/profiles/users/' || ann::text || '/cover_1.jpg';
  perform tests.login(admin_u, 'admin@test.example'); perform public.cms_set_feature('social', true);
  perform tests.login(ann, a_e); perform public.save_my_profile('Ann Lee', 'lookann', 'Toronto'); perform public.profile_save_personal('public');
  perform tests.login(bob, b_e); perform public.save_my_profile('Bob Ray', 'lookbob', 'Toronto'); perform public.profile_save_personal('public');
  perform tests.logout();
  select id into p_ann from public.site_profiles where user_id = ann and kind = 'personal';
  select id into p_bob from public.site_profiles where user_id = bob and kind = 'personal';

  perform tests.login(ann, a_e);
  perform tests.assert_eq('the status is saved, spaces tidied', public.profile_set_look(p_ann, '  Out   this weekend ') ->> 'status_line', 'Out this weekend');
  perform tests.assert_eq('...and a banner of their own', public.profile_set_look(p_ann, null, mine) ->> 'cover_url', mine);
  perform tests.assert_eq('leaving the status out keeps it', public.profile_set_look(p_ann, null, null) ->> 'status_line', 'Out this weekend');
  perform tests.assert_eq('an empty status takes it away', public.profile_set_look(p_ann, '') ->> 'status_line', null);
  perform tests.assert_eq('an empty banner takes it away', public.profile_set_look(p_ann, null, '') ->> 'cover_url', null);
  perform tests.assert_eq('links are shown unless turned off', public.profile_set_look(p_ann) ->> 'show_links', 'true');
  perform tests.logout();
  update public.profiles set social_links = '{"instagram":"annl"}'::jsonb where id = ann;
  perform tests.login(ann, a_e);
  perform tests.assert_eq('hidden links are still the owner''s to see', public.profile_set_look(p_ann, null, null, false) -> 'social_links' ->> 'instagram', 'annl');
  perform tests.logout();
  perform tests.login(bob, b_e);
  perform tests.assert_eq('...and nobody else''s', public.profile_get(p_bob, null, p_ann) ->> 'social_links', '{}');
  perform tests.logout();
  perform tests.login(ann, a_e);
  perform tests.assert_eq('turned on again', public.profile_set_look(p_ann, null, null, true) ->> 'show_links', 'true');
  perform tests.assert_raises('80 characters at most', format($q$select public.profile_set_look(%L, repeat('a', 81))$q$, p_ann), '80 characters');
  perform tests.assert_raises('a link to somewhere else is refused', format($q$select public.profile_set_look(%L, null, 'https://example.com/a.jpg')$q$, p_ann), 'from your phone');
  perform tests.assert_raises('...so is another person''s upload',
    format($q$select public.profile_set_look(%L, null, %L)$q$, p_ann, replace(mine, ann::text, bob::text)), 'from your phone');
  perform tests.logout();

  perform tests.login(bob, b_e);
  perform tests.assert_raises('nobody else can change it', format($q$select public.profile_set_look(%L, 'hello')$q$, p_ann), 'cannot act as');
  perform tests.logout();

  insert into public.site_banned_terms (term) values ('zzbadword') on conflict do nothing;
  perform tests.login(ann, a_e);
  perform tests.assert_raises('banned words are refused', format($q$select public.profile_set_look(%L, 'so zzbadword')$q$, p_ann), 'community rules');
  perform tests.logout();

  -- The CMS can see them and take them off, and says what it removed in the audit log.
  perform tests.login(ann, a_e); perform public.profile_set_look(p_ann, 'Rude words', mine);
  perform tests.assert_raises('only an admin may look', format($q$select public.cms_profile_looks(array[%L]::uuid[])$q$, p_ann), 'Only a BottlesUp admin');
  perform tests.assert_raises('...or remove', format($q$select public.cms_profile_clear_look(%L, true, true)$q$, p_ann), 'Only a BottlesUp admin');
  perform tests.logout();
  perform tests.login(admin_u, 'admin@test.example');
  perform tests.assert_eq('the admin sees the status', public.cms_profile_looks(array[p_ann, p_bob]) -> p_ann::text ->> 'status_line', 'Rude words');
  perform tests.assert_raises('saying what to remove', format($q$select public.cms_profile_clear_look(%L)$q$, p_ann), 'Choose the banner or the status');
  perform public.cms_profile_clear_look(p_ann, false, true, 'not nice');
  perform tests.assert_eq('the banner stays when only the status goes', public.cms_profile_looks(array[p_ann]) -> p_ann::text ->> 'cover_url', mine);
  perform public.cms_profile_clear_look(p_ann, true, false);
  perform tests.assert_eq('then nothing is left', public.cms_profile_looks(array[p_ann])::text, '{}');
  perform tests.logout();
  perform tests.assert_true('the audit log keeps what was removed',
    exists (select 1 from public.audit_log l where l.action = 'profile_look_removed' and l.entity_id = p_ann::text and l.details ->> 'status' = 'Rude words'));

  perform tests.login(admin_u, 'admin@test.example'); perform public.cms_set_feature('social', false);
  perform tests.login(ann, a_e);
  perform tests.assert_raises('nothing while profiles are switched off', format($q$select public.profile_set_look(%L, 'hi')$q$, p_ann), 'not open');
  perform tests.logout();
end $$;

rollback;
