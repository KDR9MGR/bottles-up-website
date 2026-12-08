-- Event content, Who's going and the organizer's profile. What matters: only the business's organizer writes content, and only on a draft (the switch for Who's going works on a
-- published event too); every list is bounded; Who's going is off until switched on, is only for someone holding a paid ticket, lists only a person who turned it on themselves, never one who is blocked, is
-- private to the viewer, or whose e-mail is not confirmed, never carries an e-mail or a phone, and stops when the event is over.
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
-- The names on the guest list as p_user sees it, or '(closed)'.
create function tests.going(p_user uuid, p_email text, p_actor uuid, p_event uuid) returns text language plpgsql as $$
declare j jsonb;
begin
  j := tests.q(p_user, p_email, format('public.event_guest_list(%L, %L)', p_actor, p_event))::jsonb;
  if not (j ->> 'available')::boolean then return '(closed)'; end if;
  return coalesce((select string_agg(e ->> 'handle', ',' order by ord) from jsonb_array_elements(j -> 'people') with ordinality as t(e, ord)), '(none)');
end $$;

do $$
declare
  admin_u constant uuid := '00000000-0000-0000-0000-0000000000a2';
  org_u constant uuid := '00000000-0000-0000-0000-000000000eb1';
  other_u constant uuid := '00000000-0000-0000-0000-000000000eb2';
  ann constant uuid := '00000000-0000-0000-0000-000000000eb3';
  bob constant uuid := '00000000-0000-0000-0000-000000000eb4';
  cy constant uuid := '00000000-0000-0000-0000-000000000eb5';
  dee constant uuid := '00000000-0000-0000-0000-000000000eb6';
  eve constant uuid := '00000000-0000-0000-0000-000000000eb7';
  o_e constant text := 'org@content.example'; x_e constant text := 'other@content.example';
  a_e constant text := 'ann@content.example'; b_e constant text := 'bob@content.example'; c_e constant text := 'cy@content.example'; d_e constant text := 'dee@content.example'; e_e constant text := 'eve@content.example';
  org uuid; org2 uuid; ev uuid; tier uuid; p_ann uuid; p_bob uuid; p_cy uuid; p_dee uuid; p_eve uuid; p_org uuid; txt text; n int;
  base constant jsonb := '{"title":"Neon","description":"A night","venue_name":"The Loft","start_date":"2031-06-01T22:00:00Z"}';
  full_content constant jsonb := '{"gallery":["https://img.example/1.jpg","https://img.example/2.jpg"],"good_to_know":["  Coat check $5 ",""],"house_rules":["19+ only","No re-entry"],"itinerary":[{"time":"22:00","title":" Doors open "},{"time":"01:00","title":"Headliner"},{"time":"00:30","title":"Last entry"}]}';
begin
  insert into auth.users (id, email, email_confirmed_at) values (org_u, o_e, now()), (other_u, x_e, now()), (ann, a_e, now()), (bob, b_e, now()), (cy, c_e, now()), (dee, d_e, now()), (eve, e_e, null);
  insert into public.profiles (id, name, email) values (org_u, 'Olu', o_e), (other_u, 'Oz', x_e), (ann, 'Ann', a_e), (bob, 'Bob', b_e), (cy, 'Cy', c_e), (dee, 'Dee', d_e), (eve, 'Eve', e_e);
  perform tests.login(org_u, o_e); org := public.create_organization('Neon Crew', 'organizer'); perform tests.logout();
  perform tests.login(other_u, x_e); org2 := public.create_organization('Other Crew', 'organizer'); perform tests.logout();

  ---------------------------------------------------------------- content
  ev := tests.q(org_u, o_e, format('public.save_org_event(%L, null, %L)', org, base || full_content))::uuid;
  perform tests.assert_eq('the photos are kept in order', (select gallery from public.site_events where id = ev), array['https://img.example/1.jpg', 'https://img.example/2.jpg']);
  perform tests.assert_eq('lines are trimmed and blank ones dropped', (select good_to_know from public.site_events where id = ev), array['Coat check $5']);
  perform tests.assert_eq('the house rules are kept', (select house_rules from public.site_events where id = ev), array['19+ only', 'No re-entry']);
  perform tests.assert_eq('the night keeps the order given, past midnight', (select string_agg(i ->> 'time' || ' ' || (i ->> 'title'), '; ' order by ord) from public.site_events e, jsonb_array_elements(e.itinerary) with ordinality as t(i, ord) where e.id = ev), '22:00 Doors open; 01:00 Headliner; 00:30 Last entry');
  perform tests.assert_eq('the organizer reads it back', tests.q(org_u, o_e, format($q$(select house_rules[2] || '|' || jsonb_array_length(itinerary) || '|' || guest_list_enabled from public.list_org_events(%L))$q$, org)), 'No re-entry|3|false');
  perform tests.assert_eq('an event made without any of it has empty lists', tests.q(org_u, o_e, format($q$public.save_org_event(%L, null, %L) is not null$q$, org, base || '{"title":"Plain"}')), 'true');
  perform tests.assert_eq('...', (select cardinality(house_rules) + cardinality(gallery) + cardinality(good_to_know) + jsonb_array_length(itinerary) from public.site_events where title = 'Plain'), 0);
  perform tests.q(org_u, o_e, format($q$public.save_org_event(%L, %L, '{"title":"Neon II"}')$q$, org, ev));
  perform tests.assert_eq('changing the title leaves the content alone', (select cardinality(house_rules) || '|' || jsonb_array_length(itinerary) from public.site_events where id = ev), '2|3');
  perform tests.q(org_u, o_e, format($q$public.save_org_event(%L, %L, '{"house_rules":[],"itinerary":null}')$q$, org, ev));
  perform tests.assert_eq('content can be cleared', (select cardinality(house_rules) || '|' || jsonb_array_length(itinerary) || '|' || cardinality(gallery) from public.site_events where id = ev), '0|0|2');

  for txt, n in select * from (values
      ('{"house_rules":"no"}', 1), ('{"house_rules":[1]}', 2), (jsonb_build_object('house_rules', jsonb_build_array(repeat('x', 201)))::text, 3),
      ((select jsonb_build_object('good_to_know', jsonb_agg('line ' || g))::text from generate_series(1, 11) g), 4),
      ('{"gallery":["http://img.example/1.jpg"]}', 5), ('{"gallery":["javascript:alert(1)"]}', 6),
      ((select jsonb_build_object('gallery', jsonb_agg('https://img.example/' || g))::text from generate_series(1, 9) g), 7),
      ('{"itinerary":{}}', 8), ('{"itinerary":["22:00"]}', 9), ('{"itinerary":[{"time":"25:00","title":"x"}]}', 10), ('{"itinerary":[{"time":"9pm","title":"x"}]}', 11),
      ('{"itinerary":[{"time":"22:00","title":"  "}]}', 12), ('{"itinerary":[{"time":"22:00","title":"x","note":"y"}]}', 13),
      ((select jsonb_build_object('itinerary', jsonb_agg(jsonb_build_object('time', '22:00', 'title', 'x')))::text from generate_series(1, 21) g), 14),
      ('{"guest_list_enabled":true}', 15), ('{"status":"published"}', 16)) as bad(d, i)
  loop
    perform tests.assert_true('bad content ' || n || ' is refused', tests.q(org_u, o_e, format('public.save_org_event(%L, %L, %L)', org, ev, txt)) like 'ERROR: %');
  end loop;
  perform tests.assert_eq('...and nothing changed', (select title || '|' || status || '|' || guest_list_enabled || '|' || cardinality(gallery) from public.site_events where id = ev), 'Neon II|draft|false|2');
  perform tests.assert_eq('another business cannot write it', tests.q(other_u, x_e, format($q$public.save_org_event(%L, %L, '{"house_rules":["x"]}')$q$, org2, ev)), 'ERROR: event not found');
  perform tests.assert_eq('...or switch its guest list', tests.q(other_u, x_e, format($q$public.set_org_event_guest_list(%L, %L, true)$q$, org2, ev)), 'ERROR: event not found');
  perform tests.assert_eq('a customer cannot either', tests.q(ann, a_e, format($q$public.set_org_event_guest_list(%L, %L, true)$q$, org, ev)), 'ERROR: not allowed');
  perform tests.assert_eq('the helpers are not callable', has_function_privilege('authenticated', 'public.org_event_itinerary(jsonb)', 'execute'), false);
  perform tests.assert_eq('a visitor cannot ask who is going', has_function_privilege('anon', 'public.event_guest_list(uuid, uuid)', 'execute'), false);

  update public.site_events set status = 'published', start_date = now() + interval '3 days', end_date = null where id = ev;
  perform tests.assert_eq('a published event''s content is BottlesUp''s', tests.q(org_u, o_e, format($q$public.save_org_event(%L, %L, '{"house_rules":["x"]}')$q$, org, ev)), 'ERROR: this event is published, so only BottlesUp can change it');
  insert into public.site_ticket_tiers (event_id, name, price_cents, capacity) values (ev, 'General', 1000, 100) returning id into tier;

  ---------------------------------------------------------------- the people
  perform tests.login(admin_u, 'admin@test.example'); perform public.cms_set_feature('social', true);
  perform tests.login(ann, a_e); perform public.save_my_profile('Ann Lee', 'gann', 'Toronto'); perform public.profile_save_personal('public');
  perform tests.login(bob, b_e); perform public.save_my_profile('Bob Ray', 'gbob', 'Toronto'); perform public.profile_save_personal('public');
  perform tests.login(cy, c_e); perform public.save_my_profile('Cy Rus', 'gcy', 'Toronto'); perform public.profile_save_personal('private');
  perform tests.login(dee, d_e); perform public.save_my_profile('Dee Dee', 'gdee', 'Toronto'); perform public.profile_save_personal('public');
  perform tests.login(eve, e_e); perform public.save_my_profile('Eve Eve', 'geve', 'Toronto'); perform public.profile_save_personal('public');
  perform tests.logout();
  select id into p_ann from public.site_profiles where user_id = ann; select id into p_bob from public.site_profiles where user_id = bob;
  select id into p_cy from public.site_profiles where user_id = cy; select id into p_dee from public.site_profiles where user_id = dee; select id into p_eve from public.site_profiles where user_id = eve;
  insert into public.site_orders (event_id, tier_id, customer_name, customer_email, customer_phone, quantity, amount_total_cents, status)
    values (ev, tier, 'Ann', ' ANN@content.example ', '+15550001111', 1, 1000, 'paid'), (ev, tier, 'Bob', b_e, null, 2, 2000, 'paid'), (ev, tier, 'Bob', b_e, null, 1, 1000, 'paid'),
           (ev, tier, 'Cy', c_e, null, 1, 1000, 'paid'), (ev, tier, 'Eve', e_e, null, 1, 1000, 'paid'), (ev, tier, 'Dee', d_e, null, 1, 1000, 'pending'), (ev, tier, 'Nobody', 'noaccount@content.example', null, 1, 1000, 'paid');

  perform tests.assert_eq('closed until the organizer switches it on', tests.going(ann, a_e, p_ann, ev), '(closed)');
  perform tests.assert_eq('the organizer switches it on, published or not', tests.q(org_u, o_e, format($q$public.set_org_event_guest_list(%L, %L, true)$q$, org, ev)), 'true');
  perform tests.assert_eq('nobody is listed until they turn it on themselves', tests.going(ann, a_e, p_ann, ev), '(none)');
  perform tests.assert_eq('off by default', tests.q(bob, b_e, format($q$public.guest_list_privacy(%L) ->> 'show'$q$, p_bob)), 'false');
  perform tests.assert_eq('...for every profile, whenever it was made', (select count(*) from public.site_profiles where on_guest_lists)::int, 0);
  perform tests.assert_eq('a person turns it on', tests.q(bob, b_e, format($q$public.guest_list_privacy_set(%L, true) ->> 'show'$q$, p_bob)), 'true');
  perform tests.assert_eq('...and only they are listed', tests.going(ann, a_e, p_ann, ev), 'gbob');
  perform tests.assert_eq('someone not listed still sees the list', tests.going(bob, b_e, p_bob, ev), '(none)');
  -- Everyone else turns it on too, so what follows is about the other rules.
  perform tests.q(ann, a_e, format($q$public.guest_list_privacy_set(%L, true)$q$, p_ann));
  perform tests.q(cy, c_e, format($q$public.guest_list_privacy_set(%L, true)$q$, p_cy));
  perform tests.q(dee, d_e, format($q$public.guest_list_privacy_set(%L, true)$q$, p_dee));
  perform tests.q(eve, e_e, format($q$public.guest_list_privacy_set(%L, true)$q$, p_eve));
  perform tests.assert_eq('a ticket holder sees the others: once each, no private stranger, no unconfirmed e-mail, not themselves', tests.going(ann, a_e, p_ann, ev), 'gbob');
  perform tests.assert_eq('...with the count', tests.q(ann, a_e, format($q$public.event_guest_list(%L, %L) ->> 'count'$q$, p_ann, ev)), '1');
  perform tests.assert_true('...and never an e-mail or a phone', tests.q(ann, a_e, format($q$public.event_guest_list(%L, %L)$q$, p_ann, ev)) !~* '(@content\.example|5550001111|email|phone)');
  perform tests.assert_eq('someone with only an unpaid order sees nothing', tests.going(dee, d_e, p_dee, ev), '(closed)');
  perform tests.assert_eq('nobody acts as someone else', tests.q(dee, d_e, format($q$public.event_guest_list(%L, %L)$q$, p_ann, ev)), 'ERROR: You cannot act as this profile.');

  perform tests.q(ann, a_e, format($q$public.follow_set(%L, %L, true)$q$, p_ann, p_cy));
  perform tests.assert_eq('a follow still waiting does not open a private profile', tests.going(ann, a_e, p_ann, ev), 'gbob');
  perform tests.q(cy, c_e, format($q$public.follow_respond(%L, %L, 'accept')$q$, p_cy, p_ann));
  perform tests.assert_eq('an approved follower sees them, first as someone they follow', tests.going(ann, a_e, p_ann, ev), 'gcy,gbob');
  perform tests.assert_eq('...others still do not', tests.going(bob, b_e, p_bob, ev), 'gann');

  perform tests.assert_eq('a person can take themselves off', tests.q(bob, b_e, format($q$public.guest_list_privacy_set(%L, false) ->> 'show'$q$, p_bob)), 'false');
  perform tests.assert_eq('...and is not listed', tests.going(ann, a_e, p_ann, ev), 'gcy');
  perform tests.assert_eq('...though they still see the list they have a ticket for', tests.going(bob, b_e, p_bob, ev), 'gann');
  perform tests.assert_eq('nobody changes it for someone else', tests.q(ann, a_e, format($q$public.guest_list_privacy_set(%L, true)$q$, p_bob)), 'ERROR: You cannot act as this profile.');
  perform tests.q(bob, b_e, format($q$public.guest_list_privacy_set(%L, true)$q$, p_bob));
  perform tests.q(bob, b_e, format($q$public.block_set(%L, %L, true)$q$, p_bob, p_ann));
  perform tests.assert_eq('a blocked pair do not see each other', tests.going(ann, a_e, p_ann, ev), 'gcy');
  perform tests.assert_eq('...either way round', tests.going(bob, b_e, p_bob, ev), '(none)');
  perform tests.q(bob, b_e, format($q$public.block_set(%L, %L, false)$q$, p_bob, p_ann));

  update public.site_orders set status = 'refunded' where event_id = ev and customer_email = b_e;
  perform tests.assert_eq('a refunded ticket is no ticket: not listed', tests.going(ann, a_e, p_ann, ev), 'gcy');
  perform tests.assert_eq('...and sees nothing', tests.going(bob, b_e, p_bob, ev), '(closed)');
  update public.site_profiles set status = 'suspended' where id = p_cy;
  perform tests.assert_eq('a suspended profile is not listed', tests.going(ann, a_e, p_ann, ev), '(none)');
  update public.site_profiles set status = 'active' where id = p_cy;

  update public.site_events set start_date = now() - interval '13 hours' where id = ev;
  perform tests.assert_eq('twelve hours after a start with no end, it is over', tests.going(ann, a_e, p_ann, ev), '(closed)');
  update public.site_events set start_date = now() - interval '1 hour' where id = ev;
  perform tests.assert_eq('while it is running it is open', tests.going(ann, a_e, p_ann, ev), 'gcy');
  update public.site_events set end_date = now() - interval '1 minute' where id = ev;
  perform tests.assert_eq('past its end, closed', tests.going(ann, a_e, p_ann, ev), '(closed)');
  update public.site_events set end_date = null, status = 'draft' where id = ev;
  perform tests.assert_eq('an unpublished event has no guest list', tests.going(ann, a_e, p_ann, ev), '(closed)');
  update public.site_events set status = 'published' where id = ev;
  perform tests.q(org_u, o_e, format($q$public.set_org_event_guest_list(%L, %L, false)$q$, org, ev));
  perform tests.assert_eq('switched off again, closed', tests.going(ann, a_e, p_ann, ev), '(closed)');
  perform tests.q(org_u, o_e, format($q$public.set_org_event_guest_list(%L, %L, true)$q$, org, ev));

  ---------------------------------------------------------------- the organizer's profile
  perform tests.assert_eq('no profile, nothing to link', tests.q(ann, a_e, format($q$public.event_organizer_profile(%L, %L)$q$, p_ann, ev)), '(null)');
  perform tests.login(org_u, o_e); perform public.save_my_profile('Olu Ade', 'golu', 'Toronto'); perform public.profile_save_personal('public'); perform tests.logout();
  perform tests.q(org_u, o_e, format($q$public.profile_create_business('event_group', 'Neon Crew', 'neoncrew', null, null, %L)$q$, org));
  select id into p_org from public.site_profiles where org_id = org;
  perform tests.assert_eq('the business''s event group profile is linked', tests.q(ann, a_e, format($q$public.event_organizer_profile(%L, %L) ->> 'handle'$q$, p_ann, ev)), 'neoncrew');
  perform tests.assert_eq('a business profile does not hold tickets, so has no guest list', tests.going(org_u, o_e, p_org, ev), '(closed)');
  perform tests.assert_eq('...and no setting', tests.q(org_u, o_e, format($q$public.guest_list_privacy_set(%L, false)$q$, p_org)), 'ERROR: Only a person''s own profile has this setting.');
  perform tests.q(ann, a_e, format($q$public.block_set(%L, %L, true)$q$, p_ann, p_org));
  perform tests.assert_eq('a blocked organizer is not linked', tests.q(ann, a_e, format($q$public.event_organizer_profile(%L, %L)$q$, p_ann, ev)), '(null)');

  perform tests.login(admin_u, 'admin@test.example'); perform public.cms_set_feature('social', false); perform tests.logout();
  perform tests.assert_eq('with the social side off there is no guest list', tests.going(ann, a_e, p_ann, ev), '(closed)');
  perform tests.assert_eq('...and no organizer link', tests.q(bob, b_e, format($q$public.event_organizer_profile(%L, %L)$q$, p_bob, ev)), '(null)');
end $$;

rollback;
