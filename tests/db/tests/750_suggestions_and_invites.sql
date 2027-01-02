-- "Suggested for you" and event invitations. What matters: nobody blocked, suspended, private or already followed is suggested; an invitation
-- only goes to a follower, from a person's own profile, for an event that is still on; and nobody else can read or answer it.
begin;

create function tests.q(p_user uuid, p_email text, p_expr text) returns text language plpgsql as $$
declare r text;
begin
  perform tests.login(p_user, p_email);
  execute 'select (' || p_expr || ')::text' into r;
  perform tests.logout();
  return coalesce(r, '(null)');
exception when others then
  perform tests.logout();
  return 'ERROR: ' || sqlerrm;
end $$;

do $$
declare
  admin_u constant uuid := '00000000-0000-0000-0000-0000000000a2';
  ann constant uuid := '00000000-0000-0000-0000-00000000ab01';
  bob constant uuid := '00000000-0000-0000-0000-00000000ab02';
  cy constant uuid := '00000000-0000-0000-0000-00000000ab03';
  dee constant uuid := '00000000-0000-0000-0000-00000000ab04';
  eve constant uuid := '00000000-0000-0000-0000-00000000ab05';
  a_e constant text := 'ann@sug.example'; b_e constant text := 'bob@sug.example'; c_e constant text := 'cy@sug.example'; d_e constant text := 'dee@sug.example'; e_e constant text := 'eve@sug.example';
  p_ann uuid; p_bob uuid; p_cy uuid; p_dee uuid; p_eve uuid; ev uuid; old uuid; tier uuid; inv uuid; got jsonb;
  names text;
begin
  insert into auth.users (id, email, email_confirmed_at) values (ann, a_e, now()), (bob, b_e, now()), (cy, c_e, now()), (dee, d_e, now()), (eve, e_e, now());
  insert into public.profiles (id, name, email) values (ann, 'Ann', a_e), (bob, 'Bob', b_e), (cy, 'Cy', c_e), (dee, 'Dee', d_e), (eve, 'Eve', e_e);
  perform tests.login(admin_u, 'admin@test.example'); perform public.cms_set_feature('social', true);
  perform tests.login(ann, a_e); perform public.save_my_profile('Ann Sug', 'sugann', 'Sugville'); perform public.profile_save_personal('public');
  perform tests.login(bob, b_e); perform public.save_my_profile('Bob Sug', 'sugbob', 'Elsewhere'); perform public.profile_save_personal('public');
  perform tests.login(cy, c_e); perform public.save_my_profile('Cy Sug', 'sugcy', 'Elsewhere'); perform public.profile_save_personal('public');
  perform tests.login(dee, d_e); perform public.save_my_profile('Dee Sug', 'sugdee', 'Sugville'); perform public.profile_save_personal('private');
  perform tests.login(eve, e_e); perform public.save_my_profile('Eve Sug', 'sugeve', 'Sugville'); perform public.profile_save_personal('public');
  perform tests.logout();
  select id into p_ann from public.site_profiles where user_id = ann and kind = 'personal'; select id into p_bob from public.site_profiles where user_id = bob and kind = 'personal';
  select id into p_cy from public.site_profiles where user_id = cy and kind = 'personal'; select id into p_dee from public.site_profiles where user_id = dee and kind = 'personal';
  select id into p_eve from public.site_profiles where user_id = eve and kind = 'personal';

  ---------------------------------------------------------------- suggestions
  -- Ann follows Bob; Bob follows Cy. Eve follows Ann. Dee (private) is in Ann's city.
  perform tests.q(ann, a_e, format($q$public.follow_set(%L, %L, true)$q$, p_ann, p_bob));
  perform tests.q(bob, b_e, format($q$public.follow_set(%L, %L, true)$q$, p_bob, p_cy));
  perform tests.q(eve, e_e, format($q$public.follow_set(%L, %L, true)$q$, p_eve, p_ann));

  got := (tests.q(ann, a_e, format($q$public.profile_suggestions(%L, 30)$q$, p_ann)))::jsonb;
  perform tests.assert_eq('a follower comes first, and says so', got -> 0 ->> 'id' || ' ' || (got -> 0 -> 'reason' ->> 'kind'), p_eve::text || ' follows_you');
  perform tests.assert_true('someone a followed person follows is there, naming them',
    exists (select 1 from jsonb_array_elements(got) x where x ->> 'id' = p_cy::text and x -> 'reason' ->> 'kind' = 'followed_by' and x -> 'reason' ->> 'name' = 'Bob Sug'));
  perform tests.assert_true('not yourself, not someone you follow, not a private stranger',
    not exists (select 1 from jsonb_array_elements(got) x where x ->> 'id' in (p_ann::text, p_bob::text, p_dee::text)));

  perform tests.q(cy, c_e, format($q$public.block_set(%L, %L, true)$q$, p_cy, p_ann));
  perform tests.assert_true('a blocked pair is never suggested',
    (tests.q(ann, a_e, format($q$public.profile_suggestions(%L, 30)$q$, p_ann)))::text not like '%' || p_cy::text || '%');
  perform tests.assert_eq('nobody may ask for someone else''s', left(tests.q(bob, b_e, format($q$public.profile_suggestions(%L)$q$, p_ann)), 5), 'ERROR');

  ---------------------------------------------------------------- invitations
  insert into public.site_events (title, description, status, venue_name, start_date, end_date) values ('Sug Night', 'x', 'published', 'Sug Club', now() + interval '3 days', now() + interval '3 days 5 hours') returning id into ev;
  insert into public.site_events (title, description, status, venue_name, start_date, end_date) values ('Old Night', 'x', 'published', 'Sug Club', now() - interval '3 days', now() - interval '2 days') returning id into old;
  insert into public.site_ticket_tiers (event_id, name, price_cents, capacity) values (ev, 'General', 1000, 100) returning id into tier;

  got := (tests.q(ann, a_e, format($q$public.event_invite_friends(%L, %L)$q$, p_ann, ev)))::jsonb;
  perform tests.assert_eq('only followers can be chosen', (select string_agg(x ->> 'id', ',') from jsonb_array_elements(got) x), p_eve::text);
  perform tests.assert_eq('a non-follower in the list is quietly left out',
    tests.q(ann, a_e, format($q$public.event_invite_send(%L, %L, array[%L, %L]::uuid[]) ->> 'sent'$q$, p_ann, ev, p_eve, p_bob)), '1');
  perform tests.assert_eq('inviting again changes nothing', tests.q(ann, a_e, format($q$public.event_invite_send(%L, %L, array[%L]::uuid[]) ->> 'sent'$q$, p_ann, ev, p_eve)), '0');
  perform tests.assert_eq('the list says who is invited', (tests.q(ann, a_e, format($q$public.event_invite_friends(%L, %L)$q$, p_ann, ev)))::jsonb -> 0 ->> 'invited', 'true');
  perform tests.assert_eq('no invitations to a night that is over',
    tests.q(ann, a_e, format($q$public.event_invite_send(%L, %L, array[%L]::uuid[])$q$, p_ann, old, p_eve)), 'ERROR: This event isn''t open for invitations.');

  got := (tests.q(eve, e_e, format($q$public.event_invites_mine(%L)$q$, p_eve)))::jsonb;
  perform tests.assert_eq('the friend sees it', got -> 0 -> 'event' ->> 'title', 'Sug Night');
  perform tests.assert_eq('...from whom', got -> 0 -> 'from' ->> 'display_name', 'Ann Sug');
  perform tests.assert_eq('...not going yet', got -> 0 ->> 'going', 'false');
  perform tests.assert_true('no e-mail addresses in it', got::text not ilike '%sug.example%');
  inv := (got -> 0 ->> 'invite_id')::uuid;

  insert into public.site_orders (event_id, tier_id, customer_name, customer_email, customer_phone, quantity, amount_total_cents, status)
    values (ev, tier, 'Eve', upper(e_e), '4165550000', 1, 1000, 'paid');
  perform tests.assert_eq('with a paid ticket they are going', (tests.q(eve, e_e, format($q$public.event_invites_mine(%L)$q$, p_eve)))::jsonb -> 0 ->> 'going', 'true');

  perform tests.assert_eq('nobody else can decline it', tests.q(bob, b_e, format($q$public.event_invite_decline(%L, %L)$q$, p_bob, inv)), 'ERROR: This invitation isn''t available.');
  perform tests.assert_eq('the friend can', tests.q(eve, e_e, format($q$public.event_invite_decline(%L, %L) ->> 'declined'$q$, p_eve, inv)), 'true');
  perform tests.assert_eq('...and it stays declined', (tests.q(eve, e_e, format($q$public.event_invites_mine(%L)$q$, p_eve)))::jsonb -> 0 ->> 'declined', 'true');

  perform tests.q(eve, e_e, format($q$public.block_set(%L, %L, true)$q$, p_eve, p_ann));
  perform tests.assert_eq('blocking hides the invitation', tests.q(eve, e_e, format($q$public.event_invites_mine(%L)$q$, p_eve)), '[]');

  perform tests.assert_eq('the table itself is closed', left(tests.q(ann, a_e, '(select count(*) from public.site_event_invites)'), 5), 'ERROR');
  perform tests.login_anon();
  perform tests.assert_raises('signed out: refused', format($q$select public.event_invites_mine(%L)$q$, p_eve), 'permission denied');
  perform tests.logout();
end $$;

rollback;
