-- A guest reading their own VIP memberships. What matters: only the confirmed address the venue wrote down matches, no private notes or
-- contact details come back, ended and expired memberships are not listed, and the used count is for the venue's business night.
begin;

do $$
declare
  owner_u constant uuid := '00000000-0000-0000-0000-000000000fa1';
  gia constant uuid := '00000000-0000-0000-0000-000000000fa2';
  hal constant uuid := '00000000-0000-0000-0000-000000000fa3';
  o_e constant text := 'owner@vipmine.example'; g_e constant text := 'gia@vipmine.example'; h_e constant text := 'hal@vipmine.example';
  org uuid; va uuid; m1 uuid; m2 uuid; k1 uuid; got jsonb; night date;
begin
  insert into auth.users (id, email, email_confirmed_at) values (owner_u, o_e, now()), (gia, g_e, now()), (hal, h_e, null);
  insert into public.profiles (id, name, email) values (owner_u, 'Olive Owner', o_e), (gia, 'Gia', g_e), (hal, 'Hal', h_e);
  perform tests.login(owner_u, o_e);
  org := public.create_organization('VIP Co', 'venue_owner');
  va := public.create_org_venue(org, 'Mine Club');
  perform tests.logout();
  update public.site_venues set status = 'published' where id = va;
  night := ((now() at time zone public.venue_timezone(va)) - interval '6 hours')::date;

  perform tests.login(owner_u, o_e);
  m1 := public.vip_add(va, jsonb_build_object('name', 'Gia G', 'email', upper(g_e), 'tier', 'Gold', 'valid_from', night - 10, 'preferences', 'still water', 'notes', 'private note'));
  m2 := public.vip_add(va, jsonb_build_object('name', 'Hal H', 'email', h_e, 'valid_from', night - 10));
  k1 := public.vip_add_perk(m1, 'service', 'Welcome bottle', 2, 'night');
  perform public.vip_redeem(k1, night);
  perform tests.logout();

  perform tests.login(gia, g_e);
  got := public.vip_mine();
  perform tests.assert_eq('the guest sees one membership', jsonb_array_length(got), 1);
  perform tests.assert_eq('...at the venue', got -> 0 ->> 'venue_name', 'Mine Club');
  perform tests.assert_eq('...with its tier', got -> 0 ->> 'tier', 'Gold');
  perform tests.assert_eq('...active', got -> 0 ->> 'status', 'active');
  perform tests.assert_true('...and the code for the door', char_length(got -> 0 ->> 'credential_code') = 8);
  perform tests.assert_eq('a perk used once tonight shows as used once', got -> 0 -> 'perks' -> 0 ->> 'used', '1');
  perform tests.assert_true('no notes, preferences or contact details', got::text not like '%private note%' and got::text not like '%still water%' and got::text not ilike '%vipmine.example%');
  perform tests.logout();

  perform tests.login(hal, h_e);
  perform tests.assert_eq('an unconfirmed address matches nothing', jsonb_array_length(public.vip_mine()), 0);
  perform tests.logout();

  perform tests.login(owner_u, o_e);
  perform tests.assert_eq('the owner is not a guest of their own list', jsonb_array_length(public.vip_mine()), 0);
  perform public.vip_end(m1, 'moved away');
  perform tests.logout();
  perform tests.login(gia, g_e);
  perform tests.assert_eq('an ended membership is not listed', jsonb_array_length(public.vip_mine()), 0);
  perform tests.logout();

  perform tests.login(owner_u, o_e);
  perform public.vip_reinstate(m1);
  perform public.vip_update(m1, jsonb_build_object('valid_until', night - 1));
  perform tests.logout();
  perform tests.login(gia, g_e);
  perform tests.assert_eq('an expired one is not listed either', jsonb_array_length(public.vip_mine()), 0);
  perform tests.logout();

  update public.site_vip_members set valid_until = null where id = m1;
  update public.site_venues set status = 'draft' where id = va;
  perform tests.login(gia, g_e);
  perform tests.assert_eq('nor is one at a venue that is not published', jsonb_array_length(public.vip_mine()), 0);
  perform tests.logout();

  perform tests.login_anon();
  perform tests.assert_raises('signed out: refused', 'select public.vip_mine()', 'permission denied');
  perform tests.logout();
end $$;

rollback;
