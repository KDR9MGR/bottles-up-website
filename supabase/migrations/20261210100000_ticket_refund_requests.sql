-- A ticket buyer asks BottlesUp for their money back, and a BottlesUp admin decides. NOTHING HERE MOVES MONEY: an admin returns it in Stripe and then records that
-- here, which also marks the order refunded so the ticket stops working at the door. One request per order: a declined request is the answer.
-- (Table bookings have their own flow, decided by the venue: 20261023100000.)

create table public.site_ticket_refund_requests (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.site_orders (id) on delete cascade,
  requested_by uuid references auth.users (id) on delete set null,
  reason text not null check (char_length(reason) between 3 and 500),
  status text not null default 'requested' check (status in ('requested', 'refunded', 'declined')),
  decision_note text check (decision_note is null or char_length(decision_note) <= 500),
  decided_by uuid references auth.users (id) on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default now()
);

-- No policies on purpose: the table is reached only through the functions below.
alter table public.site_ticket_refund_requests enable row level security;
revoke all on table public.site_ticket_refund_requests from anon, authenticated;

-- The signed-in person's e-mail, only once they have confirmed it. Buyers are recognised by the e-mail on the order.
create function public.ticket_refund_email()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select lower(btrim(u.email)) from auth.users u where u.id = auth.uid() and u.email_confirmed_at is not null and btrim(coalesce(u.email, '')) <> '';
$$;

-- Why money cannot be asked back for this order, or null when it can.
create function public.ticket_refund_blocker(p_status text, p_amount_cents int, p_channel text)
returns text
language sql
immutable
set search_path = public
as $$
  select case
    when p_status = 'refunded' then 'This ticket has already been refunded.'
    when p_status <> 'paid' then 'There is nothing paid on this ticket to refund.'
    when coalesce(p_amount_cents, 0) <= 0 then 'This ticket was free, so there is nothing to refund.'
    when p_channel = 'door' then 'Tickets bought at the door are refunded at the venue.'
  end;
$$;

-- What the buyer's ticket page shows: whether they may ask, and what became of a request already made. Anyone else gets "may not ask" and nothing more.
create function public.ticket_refund_state(p_order uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  o public.site_orders;
  r public.site_ticket_refund_requests;
  v_email text := public.ticket_refund_email();
begin
  select * into o from public.site_orders s where s.id = p_order and lower(btrim(s.customer_email)) = v_email;
  if not found then return jsonb_build_object('can_ask', false); end if;
  select * into r from public.site_ticket_refund_requests q where q.order_id = o.id;
  if found then
    return jsonb_build_object('can_ask', false, 'status', r.status, 'note', r.decision_note, 'asked_at', r.created_at);
  end if;
  return jsonb_build_object('can_ask', public.ticket_refund_blocker(o.status, o.amount_total_cents, o.sale_channel) is null);
end;
$$;

create function public.request_ticket_refund(p_order uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  o public.site_orders;
  v_email text := public.ticket_refund_email();
  v_reason text := btrim(coalesce(p_reason, ''));
  v_blocker text;
  v_id uuid;
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  if v_email is null then raise exception 'Confirm your e-mail address first.'; end if;
  if char_length(v_reason) < 3 or char_length(v_reason) > 500 then raise exception 'Tell us why in a few words (up to 500 characters).'; end if;
  select * into o from public.site_orders s where s.id = p_order and lower(btrim(s.customer_email)) = v_email for update;
  if not found then raise exception 'We could not find that ticket on your account.'; end if;
  if exists (select 1 from public.site_ticket_refund_requests q where q.order_id = o.id) then
    raise exception 'You have already asked about this ticket.';
  end if;
  v_blocker := public.ticket_refund_blocker(o.status, o.amount_total_cents, o.sale_channel);
  if v_blocker is not null then raise exception '%', v_blocker; end if;
  insert into public.site_ticket_refund_requests (order_id, requested_by, reason) values (o.id, auth.uid(), v_reason) returning id into v_id;
  insert into public.audit_log (actor_id, actor_email, action, entity_type, entity_id, details)
  values (auth.uid(), v_email, 'ticket_refund.requested', 'site_ticket_refund_requests', v_id::text, jsonb_build_object('order_id', o.id, 'event_id', o.event_id));
  return public.ticket_refund_state(o.id);
end;
$$;

-- The CMS list: waiting ones first, with what an admin needs to find the payment in Stripe.
create function public.cms_ticket_refund_requests()
returns table (
  request_id uuid, status text, reason text, decision_note text, asked_at timestamptz, decided_at timestamptz,
  order_id uuid, order_status text, customer_name text, customer_email text, quantity int, amount_cents int, currency text,
  ticket_code text, checked_in_at timestamptz, payment_intent text, event_title text, event_start timestamptz, tier_name text
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_cms_admin() then raise exception 'Admins only.'; end if;
  return query
    select r.id, r.status, r.reason, r.decision_note, r.created_at, r.decided_at,
           o.id, o.status, o.customer_name, o.customer_email, o.quantity, o.amount_total_cents, o.currency,
           o.ticket_code, o.checked_in_at, o.stripe_payment_intent_id, e.title, e.start_date, t.name
    from public.site_ticket_refund_requests r
    join public.site_orders o on o.id = r.order_id
    join public.site_events e on e.id = o.event_id
    join public.site_ticket_tiers t on t.id = o.tier_id
    order by (r.status = 'requested') desc, r.created_at desc;
end;
$$;

create function public.cms_decide_ticket_refund(p_request uuid, p_refunded boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.site_ticket_refund_requests;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_status text := case when p_refunded then 'refunded' else 'declined' end;
begin
  if not public.is_cms_admin() then raise exception 'Admins only.'; end if;
  if p_refunded is null then raise exception 'Say whether it was refunded or declined.'; end if;
  if char_length(v_note) > 500 then raise exception 'Keep the note to 500 characters.'; end if;
  select * into r from public.site_ticket_refund_requests q where q.id = p_request for update;
  if not found then raise exception 'That request no longer exists.'; end if;
  if r.status <> 'requested' then raise exception 'That request was already answered.'; end if;
  if p_refunded then
    update public.site_orders set status = 'refunded' where id = r.order_id and status = 'paid';
  end if;
  update public.site_ticket_refund_requests set status = v_status, decision_note = v_note, decided_by = auth.uid(), decided_at = now() where id = r.id;
  insert into public.audit_log (actor_id, actor_email, action, entity_type, entity_id, details)
  values (auth.uid(), coalesce(nullif(auth.jwt() ->> 'email', ''), 'admin'), 'ticket_refund.' || v_status, 'site_ticket_refund_requests', r.id::text, jsonb_build_object('order_id', r.order_id));
end;
$$;

revoke all on function public.ticket_refund_email(), public.ticket_refund_blocker(text, int, text), public.ticket_refund_state(uuid),
  public.request_ticket_refund(uuid, text), public.cms_ticket_refund_requests(), public.cms_decide_ticket_refund(uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.ticket_refund_state(uuid), public.request_ticket_refund(uuid, text), public.cms_ticket_refund_requests(),
  public.cms_decide_ticket_refund(uuid, boolean, text) to authenticated, service_role;
