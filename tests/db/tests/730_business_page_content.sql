-- The For Business page's text. What matters: anyone can read it, only a BottlesUp admin can change it, and it stays a small object.
begin;

do $$
declare
  admin_u constant uuid := '00000000-0000-0000-0000-0000000000a2';
  rando constant uuid := '00000000-0000-0000-0000-0000000000a3';
  n int; txt text;
begin
  insert into public.site_content (id) values (1) on conflict (id) do nothing;

  perform tests.login(admin_u, 'admin@test.example');
  update public.site_content set business_page = '{"headline":"Run the night"}' where id = 1;
  get diagnostics n = row_count;
  perform tests.assert_eq('an admin can change it', n, 1);
  perform tests.assert_raises('it must be an object', 'update public.site_content set business_page = ''["a"]'' where id = 1', 'site_content_business_page_shape');
  perform tests.assert_raises('and a small one', 'update public.site_content set business_page = jsonb_build_object(''intro'', repeat(''x'', 30000)) where id = 1', 'site_content_business_page_shape');
  perform tests.logout();

  perform tests.login(rando, 'rando@test.example');
  update public.site_content set business_page = '{"headline":"Taken over"}' where id = 1;
  get diagnostics n = row_count;
  perform tests.assert_eq('someone signed in changes nothing', n, 0);
  perform tests.logout();

  perform tests.login_anon();
  select business_page ->> 'headline' into txt from public.site_content where id = 1;
  perform tests.assert_eq('a visitor reads it', txt, 'Run the night');
  update public.site_content set business_page = null where id = 1;
  get diagnostics n = row_count;
  perform tests.assert_eq('a visitor changes nothing', n, 0);
  perform tests.logout();
end $$;

rollback;
