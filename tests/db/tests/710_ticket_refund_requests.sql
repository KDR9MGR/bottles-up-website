-- Ticket refund requests. What matters: only the buyer, with a confirmed e-mail, can ask, and only for money they really paid online; one request per order; only a BottlesUp
-- admin sees the list or answers; "refunded" marks the order refunded (so the door refuses the ticket) and "declined" leaves it working; nobody reads the table directly.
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
  admin_u constant uuid := '00000000-0000-0000-0000-000000000fa1';
  ann constant uuid := '00000000-0000-0000-0000-000000000fa2';
  bob constant uuid := '00000000-0000-0000-0000-000000000fa3';
  eve constant uuid := '00000000-0000-0000-0000-000000000fa4';
  adm_e constant text := 'admin@refunds.example'; a_e constant text := 'ann@refunds.example'; b_e constant text := 'bob@refunds.example'; e_e constant text := 'eve@refunds.example';
  ev uuid; tier uuid; paid uuid; paid2 uuid; free_ uuid; pending uuid; door uuid; done uuid; unconfirmed uuid; req uuid; txt text;
begin
  insert into auth.users (id, email, email_confirmed_at) values (admin_u, adm_e, now()), (ann, a_e, now()), (bob, b_e, now()), (eve, e_e, null);
  insert into public.cms_admins (id, email) values (admin_u, adm_e);
  insert into public.site_events (title, description, venue_name, start_date, status) values ('Neon', 'A night', 'The Loft', now() + interval '10 days', 'published') returning id into ev;
  insert into public.site_ticket_tiers (event_id, name, price_cents, capacity) values (ev, 'General', 2000, 100) returning id into tier;
  insert into public.site_orders (event_id, tier_id, customer_name, customer_email, quantity, amount_total_cents, status, ticket_code, stripe_payment_intent_id)
    values (ev, tier, 'Ann', '  Ann@Refunds.Example ', 2, 4000, 'paid', 'BU-RF000001', 'pi_one') returning id into paid;
  insert into public.site_orders (event_id, tier_id, customer_name, customer_email, quantity, amount_total_cents, status, ticket_code)
    values (ev, tier, 'Ann', a_e, 1, 2000, 'paid', 'BU-RF000002') returning id into paid2;
  insert into public.site_orders (event_id, tier_id, customer_name, customer_email, quantity, amount_total_cents, status, ticket_code)
    values (ev, tier, 'Ann', a_e, 1, 0, 'paid', 'BU-RF000003') returning id into free_;
  insert into public.site_orders (event_id, tier_id, customer_name, customer_email, quantity, amount_total_cents, status)
    values (ev, tier, 'Ann', a_e, 1, 2000, 'pending') returning id into pending;
  insert into public.site_orders (event_id, tier_id, customer_name, customer_email, quantity, amount_total_cents, status, ticket_code, sale_channel, door_payment_method, door_client_key, sold_by)
    values (ev, tier, 'Ann', a_e, 1, 2000, 'paid', 'BU-RF000004', 'door', 'cash', 'door-key-0001', admin_u) returning id into door;
  insert into public.site_orders (event_id, tier_id, customer_name, customer_email, quantity, amount_total_cents, status, ticket_code)
    values (ev, tier, 'Ann', a_e, 1, 2000, 'refunded', 'BU-RF000005') returning id into done;
  insert into public.site_orders (event_id, tier_id, customer_name, customer_email, quantity, amount_total_cents, status, ticket_code)
    values (ev, tier, 'Eve', e_e, 1, 2000, 'paid', 'BU-RF000006') returning id into unconfirmed;

  ---------------------------------------------------------------- who may ask
  perform tests.assert_eq('the buyer may ask, however the e-mail was typed', tests.q(ann, a_e, format('public.ticket_refund_state(%L)', paid)), '{"can_ask": true}');
  perform tests.assert_eq('someone else is told nothing', tests.q(bob, b_e, format('public.ticket_refund_state(%L)', paid)), '{"can_ask": false}');
  perform tests.assert_eq('someone else cannot ask', tests.q(bob, b_e, format($q$public.request_ticket_refund(%L, 'not mine')$q$, paid)), 'ERROR: We could not find that ticket on your account.');
  perform tests.assert_eq('an unconfirmed e-mail is told nothing', tests.q(eve, e_e, format('public.ticket_refund_state(%L)', unconfirmed)), '{"can_ask": false}');
  perform tests.assert_eq('...and cannot ask', tests.q(eve, e_e, format($q$public.request_ticket_refund(%L, 'please')$q$, unconfirmed)), 'ERROR: Confirm your e-mail address first.');
  perform tests.login_anon();
  perform tests.assert_raises('a visitor cannot ask', format($q$select public.request_ticket_refund(%L, 'please')$q$, paid), 'permission denied');
  perform tests.assert_raises('a visitor cannot even look', format($q$select public.ticket_refund_state(%L)$q$, paid), 'permission denied');
  perform tests.logout();

  ---------------------------------------------------------------- what may be asked about
  perform tests.assert_eq('free: no', tests.q(ann, a_e, format('public.ticket_refund_state(%L)', free_)), '{"can_ask": false}');
  perform tests.assert_eq('free: says why', tests.q(ann, a_e, format($q$public.request_ticket_refund(%L, 'please')$q$, free_)), 'ERROR: This ticket was free, so there is nothing to refund.');
  perform tests.assert_eq('not paid: says why', tests.q(ann, a_e, format($q$public.request_ticket_refund(%L, 'please')$q$, pending)), 'ERROR: There is nothing paid on this ticket to refund.');
  perform tests.assert_eq('bought at the door: no', tests.q(ann, a_e, format('public.ticket_refund_state(%L)', door)), '{"can_ask": false}');
  perform tests.assert_eq('bought at the door: says why', tests.q(ann, a_e, format($q$public.request_ticket_refund(%L, 'please')$q$, door)), 'ERROR: Tickets bought at the door are refunded at the venue.');
  perform tests.assert_eq('already refunded: says why', tests.q(ann, a_e, format($q$public.request_ticket_refund(%L, 'please')$q$, done)), 'ERROR: This ticket has already been refunded.');
  perform tests.assert_eq('a reason is needed', tests.q(ann, a_e, format($q$public.request_ticket_refund(%L, '  a ')$q$, paid)), 'ERROR: Tell us why in a few words (up to 500 characters).');
  perform tests.assert_eq('and it is bounded', tests.q(ann, a_e, format($q$public.request_ticket_refund(%L, %L)$q$, paid, repeat('x', 501))), 'ERROR: Tell us why in a few words (up to 500 characters).');
  perform tests.assert_eq('nothing was recorded by any of that', (select count(*)::int from public.site_ticket_refund_requests), 0);

  ---------------------------------------------------------------- asking
  txt := tests.q(ann, a_e, format($q$public.request_ticket_refund(%L, '  I cannot make it  ')$q$, paid));
  perform tests.assert_eq('the buyer sees it waiting', (txt::jsonb ->> 'status') || '|' || (txt::jsonb ->> 'can_ask'), 'requested|false');
  perform tests.assert_eq('the reason is trimmed', (select reason from public.site_ticket_refund_requests where order_id = paid), 'I cannot make it');
  perform tests.assert_eq('the order is untouched', (select status from public.site_orders where id = paid), 'paid');
  perform tests.assert_eq('it is written in the audit log', (select count(*)::int from public.audit_log where action = 'ticket_refund.requested' and actor_id = ann), 1);
  perform tests.assert_eq('one request per ticket', tests.q(ann, a_e, format($q$public.request_ticket_refund(%L, 'again')$q$, paid)), 'ERROR: You have already asked about this ticket.');
  perform tests.q(ann, a_e, format($q$public.request_ticket_refund(%L, 'This one too')$q$, paid2));

  ---------------------------------------------------------------- nobody reads the table, and only admins see or decide
  perform tests.login(ann, a_e);
  perform tests.assert_raises('the buyer cannot read the table', 'select * from public.site_ticket_refund_requests', 'permission denied');
  perform tests.assert_raises('the buyer cannot write it', format($q$update public.site_ticket_refund_requests set status = 'refunded' where order_id = %L$q$, paid), 'permission denied');
  perform tests.assert_raises('the buyer cannot list requests', 'select * from public.cms_ticket_refund_requests()', 'Admins only');
  perform tests.assert_raises('the buyer cannot decide', format($q$select public.cms_decide_ticket_refund((select gen_random_uuid()), true)$q$), 'Admins only');
  perform tests.logout();

  perform tests.assert_eq('the admin sees both, with what Stripe needs', tests.q(admin_u, adm_e, $q$(select count(*) || '|' || string_agg(coalesce(payment_intent, '-'), ',' order by amount_cents desc) from public.cms_ticket_refund_requests() where status = 'requested')$q$), '2|pi_one,-');

  select id into req from public.site_ticket_refund_requests where order_id = paid;
  perform tests.assert_eq('the admin records the money returned', tests.q(admin_u, adm_e, format($q$public.cms_decide_ticket_refund(%L, true, '  sent today ')$q$, req)), '');
  perform tests.assert_eq('the order is refunded, so the door refuses it', (select status from public.site_orders where id = paid), 'refunded');
  txt := tests.q(ann, a_e, format('public.ticket_refund_state(%L)', paid));
  perform tests.assert_eq('the buyer sees the answer', (txt::jsonb ->> 'status') || '|' || (txt::jsonb ->> 'note'), 'refunded|sent today');
  perform tests.assert_eq('an answered request cannot be answered again', tests.q(admin_u, adm_e, format('public.cms_decide_ticket_refund(%L, false)', req)), 'ERROR: That request was already answered.');
  perform tests.assert_eq('...and the order stays refunded', (select status from public.site_orders where id = paid), 'refunded');

  select id into req from public.site_ticket_refund_requests where order_id = paid2;
  perform tests.q(admin_u, adm_e, format($q$public.cms_decide_ticket_refund(%L, false, 'Past the date')$q$, req));
  perform tests.assert_eq('declining leaves the ticket working', (select status from public.site_orders where id = paid2), 'paid');
  txt := tests.q(ann, a_e, format('public.ticket_refund_state(%L)', paid2));
  perform tests.assert_eq('the buyer sees why', (txt::jsonb ->> 'status') || '|' || (txt::jsonb ->> 'note'), 'declined|Past the date');
  perform tests.assert_eq('a declined ticket is not asked about again', tests.q(ann, a_e, format($q$public.request_ticket_refund(%L, 'again')$q$, paid2)), 'ERROR: You have already asked about this ticket.');
  perform tests.assert_eq('both answers are in the audit log', (select string_agg(action, ',' order by action) from public.audit_log where actor_id = admin_u and action like 'ticket_refund.%'), 'ticket_refund.declined,ticket_refund.refunded');

  delete from auth.users where id = ann;
  perform tests.assert_eq('the record stays when the account goes, without the name on it', (select count(*) filter (where requested_by is null)::int from public.site_ticket_refund_requests), 2);
end $$;

rollback;
