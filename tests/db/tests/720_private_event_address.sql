-- A private venue address. What matters: it is never in anything the public can read; only someone whose confirmed e-mail holds a paid ticket
-- gets it, only from the chosen time (no later than the start) and not after the event; only the business's organizer sets it, only on a draft
-- (BottlesUp at any time); and it never reaches the activity log.
begin;

create function tests.q(p_user uuid, p_email text, p_expr text) returns text language plpgsql as $$
declare r text;
begin
  if p_user is null then perform tests.login_anon(); else perform tests.login(p_user, p_email); end if;
  execute 'select (' || p_expr || ')::text' into r;
  perform tests.logout();
  return coalesce(r, '(null)');
exception when others then
  perform tests.logout();
  return 'ERROR: ' || sqlerrm;
end $$;
-- What p_user is told about the place, as one line: private/ticket/over/address, with "-" for what is absent.
create function tests.place(p_user uuid, p_email text, p_event uuid) returns text language plpgsql as $$
declare j jsonb;
begin
  j := tests.q(p_user, p_email, format('public.my_event_location(%L)', p_event))::jsonb;
  return concat_ws('/', j ->> 'private', coalesce(j ->> 'has_ticket', '-'), coalesce(j ->> 'over', '-'), coalesce(j ->> 'address', '-'));
end $$;

do $$
declare
  admin_u constant uuid := '00000000-0000-0000-0000-0000000000a2';
  org_u constant uuid := '00000000-0000-0000-0000-000000000fa1';
  other_u constant uuid := '00000000-0000-0000-0000-000000000fa2';
  ann constant uuid := '00000000-0000-0000-0000-000000000fa3';
  bob constant uuid := '00000000-0000-0000-0000-000000000fa4';
  eve constant uuid := '00000000-0000-0000-0000-000000000fa5';
  o_e constant text := 'org@secret.example'; x_e constant text := 'other@secret.example';
  a_e constant text := 'ann@secret.example'; b_e constant text := 'bob@secret.example'; e_e constant text := 'eve@secret.example';
  secret constant text := '48 Hidden Lane, Unit 7';
  org uuid; org2 uuid; ev uuid; plain uuid; tier uuid; v_venue uuid; txt text; j jsonb; start_at timestamptz;
  base constant jsonb := '{"title":"Warehouse","description":"A night","venue_name":"Secret spot, Leslieville","address":"48 Hidden Lane, Unit 7","start_date":"2031-06-01T22:00:00Z"}';
begin
  insert into auth.users (id, email, email_confirmed_at) values (org_u, o_e, now()), (other_u, x_e, now()), (ann, a_e, now()), (bob, b_e, now()), (eve, e_e, null);
  insert into public.profiles (id, name, email) values (org_u, 'Olu', o_e), (other_u, 'Oz', x_e), (ann, 'Ann', a_e), (bob, 'Bob', b_e), (eve, 'Eve', e_e);
  perform tests.login(org_u, o_e); org := public.create_organization('Warehouse Crew', 'organizer'); perform tests.logout();
  perform tests.login(other_u, x_e); org2 := public.create_organization('Elsewhere Crew', 'organizer'); perform tests.logout();
  ev := tests.q(org_u, o_e, format('public.save_org_event(%L, null, %L)', org, base))::uuid;
  plain := tests.q(org_u, o_e, format('public.save_org_event(%L, null, %L)', org, base || '{"title":"Open","address":"1 King St"}'))::uuid;
  perform tests.assert_eq('an event starts out public', (select is_private_location from public.site_events where id = ev), false);

  ---------------------------------------------------------------- who may make it private, and with what
  perform tests.assert_eq('another business cannot', tests.q(other_u, x_e, format('public.set_org_event_location(%L, %L, true, %L)', org, ev, secret)), 'ERROR: not allowed');
  perform tests.assert_eq('nor reach it through their own business', tests.q(other_u, x_e, format('public.set_org_event_location(%L, %L, true, %L)', org2, ev, secret)), 'ERROR: event not found');
  perform tests.assert_true('a visitor cannot', tests.q(null, null, format('public.set_org_event_location(%L, %L, true, %L)', org, ev, secret)) like 'ERROR: permission denied%');
  perform tests.assert_eq('an address is needed', tests.q(org_u, o_e, format('public.set_org_event_location(%L, %L, true, %L)', org, ev, '  ')), 'ERROR: Write the private address (3 to 200 characters).');
  perform tests.assert_eq('not a very long one', tests.q(org_u, o_e, format('public.set_org_event_location(%L, %L, true, %L)', org, ev, repeat('a', 201))), 'ERROR: Write the private address (3 to 200 characters).');
  perform tests.assert_eq('at least an hour before', tests.q(org_u, o_e, format('public.set_org_event_location(%L, %L, true, %L, 0)', org, ev, secret)), 'ERROR: The address can be shown 1 to 168 hours before the start.');
  perform tests.assert_eq('a week at most', tests.q(org_u, o_e, format('public.set_org_event_location(%L, %L, true, %L, 169)', org, ev, secret)), 'ERROR: The address can be shown 1 to 168 hours before the start.');
  perform tests.assert_eq('a set time must not be after the start', tests.q(org_u, o_e, format('public.set_org_event_location(%L, %L, true, %L, 24, %L)', org, ev, secret, '2031-06-01T22:01:00Z')), 'ERROR: The address must be shown before the event starts.');
  perform tests.assert_eq('yes or no, not nothing', tests.q(org_u, o_e, format('public.set_org_event_location(%L, %L, null, %L)', org, ev, secret)), 'ERROR: choose private or public');
  update public.site_events set venue_name = 'Party at 48 HIDDEN LANE, unit 7' where id = ev;
  perform tests.assert_eq('the public venue name must not hold the address', tests.q(org_u, o_e, format('public.set_org_event_location(%L, %L, true, %L)', org, ev, secret)), 'ERROR: The venue name is shown to everyone. Take the address out of it first.');
  update public.site_events set venue_name = 'Secret spot, Leslieville' where id = ev;
  insert into public.site_venues (name, address) values ('Listed Club', '2 Queen St') returning id into v_venue;
  update public.site_events set venue_id = v_venue where id = ev;
  perform tests.assert_eq('not while linked to a listed venue', tests.q(org_u, o_e, format('public.set_org_event_location(%L, %L, true, %L)', org, ev, secret)), 'ERROR: This event is linked to a listed venue, whose address is public. Remove the venue first.');
  update public.site_events set venue_id = null where id = ev;
  perform tests.assert_eq('nothing was changed by the refusals', (select is_private_location::text || '|' || address from public.site_events where id = ev), 'false|' || secret);

  perform tests.assert_eq('the organizer makes it private', tests.q(org_u, o_e, format('public.set_org_event_location(%L, %L, true, %L)', org, ev, '  ' || secret || ' ')), 'true');
  perform tests.assert_eq('the public address is gone', (select address from public.site_events where id = ev), null::text);
  perform tests.assert_true('nothing in the event row holds it', (select position('Hidden Lane' in to_jsonb(e)::text) = 0 from public.site_events e where e.id = ev));
  perform tests.assert_eq('it is kept, trimmed, 24 hours by default', (select address || '|' || reveal_hours_before from public.site_event_private_locations where event_id = ev), secret || '|24');
  perform tests.assert_true('the activity log says it changed, not what it is', (select count(*) = 1 and bool_and(position('Hidden' in details::text) = 0 and details ->> 'private' = 'true') from public.audit_log where entity_id = ev::text and action = 'org_event.location'));
  perform tests.assert_true('a visitor cannot read the table', tests.q(null, null, '(select count(*) from public.site_event_private_locations)') like 'ERROR: permission denied%');
  perform tests.assert_true('nor a signed-in person', tests.q(ann, a_e, '(select count(*) from public.site_event_private_locations)') like 'ERROR: permission denied%');
  perform tests.assert_true('not even its organizer, directly', tests.q(org_u, o_e, '(select count(*) from public.site_event_private_locations)') like 'ERROR: permission denied%');
  perform tests.assert_true('the internal writer is not callable', tests.q(org_u, o_e, format('public.event_location_write(%L, false, null, null, null)', ev)) like 'ERROR: permission denied%');
  perform tests.assert_eq('the organizer reads it back', tests.q(org_u, o_e, format($q$(select string_agg(address || '|' || reveal_hours_before || '|' || (shows_at = timestamptz '2031-05-31T22:00:00Z'), ';') from public.list_org_event_locations(%L))$q$, org)), secret || '|24|true');
  perform tests.assert_eq('another business sees none of it', tests.q(other_u, x_e, format('(select count(*) from public.list_org_event_locations(%L))', org2)), '0');
  perform tests.assert_eq('and cannot ask for this business''s', tests.q(other_u, x_e, format('(select count(*) from public.list_org_event_locations(%L))', org)), 'ERROR: not allowed');

  ---------------------------------------------------------------- the ordinary save cannot undo it
  perform tests.assert_eq('saving a public address on it is refused in plain words', tests.q(org_u, o_e, format($q$public.save_org_event(%L, %L, '{"address":"48 Hidden Lane, Unit 7"}')$q$, org, ev)), 'ERROR: This event''s address is private. Change it under Private address.');
  perform tests.assert_eq('saving the rest, with no address, works', tests.q(org_u, o_e, format($q$public.save_org_event(%L, %L, '{"title":"Warehouse II","address":null}')$q$, org, ev)), ev::text);
  perform tests.assert_raises('a direct write cannot link a listed venue', format('update public.site_events set venue_id = %L where id = %L', v_venue, ev), 'cannot be linked to a listed venue');
  perform tests.assert_raises('nor put an address on it', format($q$update public.site_events set address = 'x street' where id = %L$q$, ev), 'address is private');

  ---------------------------------------------------------------- before it is published, nothing is said to anyone without a ticket
  perform tests.assert_eq('a draft says nothing to a visitor', tests.place(null, null, ev), 'false/-/-/-');
  perform tests.assert_eq('an ordinary event is just public', tests.place(ann, a_e, plain), 'false/-/-/-');
  perform tests.assert_eq('so is an event that does not exist', tests.place(ann, a_e, gen_random_uuid()), 'false/-/-/-');

  ---------------------------------------------------------------- ticket holders
  start_at := now() + interval '3 days';
  update public.site_events set status = 'published', start_date = start_at where id = ev;
  perform tests.assert_eq('a published event''s address is BottlesUp''s to change', tests.q(org_u, o_e, format('public.set_org_event_location(%L, %L, false)', org, ev)), 'ERROR: this event is published, so only BottlesUp can change it');
  insert into public.site_ticket_tiers (event_id, name, price_cents, capacity) values (ev, 'General', 1000, 100) returning id into tier;
  insert into public.site_orders (event_id, tier_id, customer_name, customer_email, customer_phone, quantity, amount_total_cents, status)
  values (ev, tier, 'Ann', '  ANN@secret.example ', '1', 1, 1000, 'paid'), (ev, tier, 'Eve', e_e, '2', 1, 1000, 'paid'), (ev, tier, 'Bob', b_e, '3', 1, 1000, 'pending');

  perform tests.assert_eq('a visitor learns only that it is private', tests.q(null, null, format('public.my_event_location(%L)', ev))::jsonb, '{"private": true, "has_ticket": false}'::jsonb);
  perform tests.assert_eq('an unpaid order is no ticket', tests.place(bob, b_e, ev), 'true/false/-/-');
  perform tests.assert_eq('an unconfirmed e-mail is no ticket', tests.place(eve, e_e, ev), 'true/false/-/-');
  perform tests.assert_eq('the organizer is no ticket holder either', tests.place(org_u, o_e, ev), 'true/false/-/-');
  j := tests.q(ann, a_e, format('public.my_event_location(%L)', ev))::jsonb;
  perform tests.assert_eq('three days ahead the holder gets the time, not the address', j ->> 'address', null::text);
  perform tests.assert_eq('...24 hours before the start', (j ->> 'shows_at')::timestamptz, start_at - interval '24 hours');
  perform tests.assert_true('...and nothing in the answer holds it', position('Hidden' in j::text) = 0);

  update public.site_events set start_date = now() + interval '23 hours' where id = ev;
  perform tests.assert_eq('inside the 24 hours the holder gets the address', tests.place(ann, a_e, ev), 'true/true/-/' || secret);
  perform tests.assert_eq('a visitor still does not', tests.place(null, null, ev), 'true/false/-/-');
  perform tests.assert_eq('nor someone without a ticket', tests.place(bob, b_e, ev), 'true/false/-/-');
  update public.site_orders set status = 'refunded' where event_id = ev and lower(btrim(customer_email)) = a_e;
  perform tests.assert_eq('a refunded ticket loses it', tests.place(ann, a_e, ev), 'true/false/-/-');
  update public.site_orders set status = 'paid' where event_id = ev and lower(btrim(customer_email)) = a_e;

  ---------------------------------------------------------------- a set time instead of hours
  update public.site_events set start_date = now() + interval '10 days' where id = ev;
  update public.site_event_private_locations set reveal_at = now() + interval '1 day' where event_id = ev;
  perform tests.assert_eq('before the set time: nothing', tests.place(ann, a_e, ev), 'true/true/-/-');
  update public.site_event_private_locations set reveal_at = now() - interval '1 minute' where event_id = ev;
  perform tests.assert_eq('from the set time, however far off the event is', tests.place(ann, a_e, ev), 'true/true/-/' || secret);
  update public.site_event_private_locations set reveal_at = now() + interval '5 days' where event_id = ev;
  update public.site_events set start_date = now() - interval '1 hour' where id = ev;
  perform tests.assert_eq('if the start moved before the set time, it shows from the start', tests.place(ann, a_e, ev), 'true/true/-/' || secret);

  ---------------------------------------------------------------- after the event
  update public.site_events set start_date = now() - interval '13 hours' where id = ev;
  perform tests.assert_eq('twelve hours after a start with no end, it is over', tests.place(ann, a_e, ev), 'true/true/true/-');
  update public.site_events set end_date = now() + interval '1 hour' where id = ev;
  perform tests.assert_eq('while it is still on, the holder has it', tests.place(ann, a_e, ev), 'true/true/-/' || secret);
  update public.site_events set end_date = now() - interval '1 minute' where id = ev;
  perform tests.assert_eq('once it ends, it is gone', tests.place(ann, a_e, ev), 'true/true/true/-');
  update public.site_events set start_date = now() + interval '2 hours', end_date = null where id = ev;
  update public.site_event_private_locations set reveal_at = null where event_id = ev;
  update public.site_events set status = 'draft' where id = ev;
  perform tests.assert_eq('a holder of an event taken off the site still has it', tests.place(ann, a_e, ev), 'true/true/-/' || secret);
  update public.site_events set status = 'published' where id = ev;

  ---------------------------------------------------------------- BottlesUp's CMS
  perform tests.assert_eq('only an admin reads it', tests.q(org_u, o_e, format('public.cms_event_location(%L)', ev)), 'ERROR: Only a BottlesUp admin can see this.');
  perform tests.assert_eq('only an admin changes it', tests.q(ann, a_e, format('public.cms_set_event_location(%L, false)', ev)), 'ERROR: Only a BottlesUp admin can do this.');
  perform tests.assert_true('a visitor cannot call it', tests.q(null, null, format('public.cms_event_location(%L)', ev)) like 'ERROR: permission denied%');
  perform tests.assert_eq('the admin sees it', tests.q(admin_u, 'admin@example.com', format($q$public.cms_event_location(%L) ->> 'address'$q$, ev)), secret);
  perform tests.assert_eq('a new event has nothing yet', tests.q(admin_u, 'admin@example.com', 'public.cms_event_location()')::jsonb, '{"private": false}'::jsonb);
  perform tests.assert_eq('the admin changes a published one', tests.q(admin_u, 'admin@example.com', format('public.cms_set_event_location(%L, true, %L, 48)', ev, '9 New Road')), 'true');
  perform tests.assert_eq('...', (select address || '|' || reveal_hours_before || '|' || coalesce(reveal_at::text, 'no set time') from public.site_event_private_locations where event_id = ev), '9 New Road|48|no set time');
  perform tests.assert_eq('and makes it public again', tests.q(admin_u, 'admin@example.com', format('public.cms_set_event_location(%L, false)', ev)), 'false');
  perform tests.assert_eq('the private copy is thrown away', (select count(*)::int from public.site_event_private_locations where event_id = ev), 0);
  perform tests.assert_eq('and is not published by that', (select is_private_location::text || '|' || coalesce(address, 'no address') from public.site_events where id = ev), 'false|no address');
  perform tests.assert_eq('everyone is told it is an ordinary event', tests.place(ann, a_e, ev), 'false/-/-/-');

  ---------------------------------------------------------------- deleting
  perform tests.assert_eq('private again', tests.q(admin_u, 'admin@example.com', format('public.cms_set_event_location(%L, true, %L)', ev, secret)), 'true');
  delete from public.site_orders where event_id = ev;
  delete from public.site_events where id = ev;
  perform tests.assert_eq('the address goes with its event', (select count(*)::int from public.site_event_private_locations where event_id = ev), 0);
end $$;

rollback;
