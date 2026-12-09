-- A customer reads their own table bookings (20261207100000_customer_read_own_bookings.sql). What matters: the account whose e-mail is on the booking sees it, its bottles and its
-- bottle substitutions, whatever the capitals; another customer, a signed-in account with no e-mail and a visitor see none of them; nobody can change them this way; and running the
-- migration again (as on production, where the policies already exist) leaves the policies exactly as they were.
begin;

-- The substitutions table exists only in production: its smallest shape, so the migration's guarded part has something to act on. The transaction is rolled back at the end.
create table public.site_table_booking_bottle_substitutions (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.site_table_bookings (id) on delete cascade
);
alter table public.site_table_booking_bottle_substitutions enable row level security;
\ir ../../../supabase/migrations/20261207100000_customer_read_own_bookings.sql

-- What one account sees: "bookings/bottles/substitutions".
create function tests.sees(p_user uuid, p_email text) returns text language plpgsql as $$
declare r text;
begin
  perform tests.login(p_user, p_email);
  r := (select count(*) from public.site_table_bookings where confirmation_code like 'RD%')::text
    || '/' || (select count(*) from public.site_table_booking_bottles where bottle_name like 'Read %')::text
    || '/' || (select count(*) from public.site_table_booking_bottle_substitutions)::text;
  perform tests.logout();
  return r;
end $$;
create function tests.policies() returns text language sql as $$
  select string_agg(tablename || '|' || policyname || '|' || cmd || '|' || roles::text || '|' || qual, E'\n' order by tablename, policyname)
  from pg_policies where schemaname = 'public' and tablename in ('site_table_bookings', 'site_table_booking_bottles', 'site_table_booking_bottle_substitutions')
$$;

do $$
declare
  owner_u constant uuid := '00000000-0000-0000-0000-0000000009e1';
  alice constant uuid := '00000000-0000-0000-0000-0000000009e2';
  bob constant uuid := '00000000-0000-0000-0000-0000000009e3';
  nomail constant uuid := '00000000-0000-0000-0000-0000000009e4';
  d constant date := current_date + 2;
  org uuid; venue uuid; t uuid; s uuid; a1 uuid; a2 uuid; b1 uuid; changed int;
begin
  insert into auth.users (id, email) values (owner_u, 'owner@read.example'), (alice, 'alice@read.example'), (bob, 'bob@read.example'), (nomail, null);
  perform tests.login(owner_u, 'owner@read.example');
  org := public.create_organization('Read Co', 'venue_owner');
  venue := public.create_org_venue(org, 'Read Club');
  perform tests.logout();
  insert into public.site_table_types (venue_id, name, max_guests, min_spend_cents, deposit_cents, inventory_count) values (venue, 'Booth', 6, 0, 10000, 5) returning id into t;
  insert into public.site_venue_time_slots (venue_id, day_of_week, start_time) values (venue, extract(dow from d)::int, '21:00') returning id into s;
  -- Alice has two bookings (one typed with capitals), Bob has one.
  insert into public.site_table_bookings (venue_id, table_type_id, time_slot_id, booking_date, customer_name, customer_email, guest_count, amount_total_cents, status, confirmation_code)
    values (venue, t, s, d, 'Alice', 'alice@read.example', 4, 10000, 'paid', 'RD0001') returning id into a1;
  insert into public.site_table_bookings (venue_id, table_type_id, time_slot_id, booking_date, customer_name, customer_email, guest_count, amount_total_cents, status, confirmation_code)
    values (venue, t, s, d, 'Alice', 'Alice@Read.Example', 4, 10000, 'paid', 'RD0002') returning id into a2;
  insert into public.site_table_bookings (venue_id, table_type_id, time_slot_id, booking_date, customer_name, customer_email, guest_count, amount_total_cents, status, confirmation_code)
    values (venue, t, s, d, 'Bob', 'bob@read.example', 2, 10000, 'paid', 'RD0003') returning id into b1;
  insert into public.site_table_booking_bottles (booking_id, bottle_name, unit_price_cents, quantity, line_total_cents)
    values (a1, 'Read Vodka', 1000, 1, 1000), (a1, 'Read Gin', 1000, 1, 1000), (b1, 'Read Rum', 1000, 1, 1000);
  insert into public.site_table_booking_bottle_substitutions (booking_id) values (a1), (b1), (b1);

  perform tests.assert_eq('a customer sees their bookings, the bottles on them and their substitutions', tests.sees(alice, 'alice@read.example'), '2/2/1');
  perform tests.assert_eq('...whatever the capitals of the account''s address', tests.sees(alice, 'ALICE@read.example'), '2/2/1');
  perform tests.assert_eq('another customer sees only their own', tests.sees(bob, 'bob@read.example'), '1/1/2');
  perform tests.assert_eq('an account with no e-mail sees none', tests.sees(nomail, null), '0/0/0');

  perform tests.login_anon();
  perform tests.assert_eq('a visitor sees no booking', (select count(*) from public.site_table_bookings), 0::bigint);
  perform tests.assert_eq('...no bottle line', (select count(*) from public.site_table_booking_bottles), 0::bigint);
  perform tests.assert_eq('...and no substitution', (select count(*) from public.site_table_booking_bottle_substitutions), 0::bigint);
  perform tests.logout();

  perform tests.login(alice, 'alice@read.example');
  update public.site_table_bookings set guest_count = 99 where id = a1;
  get diagnostics changed = row_count;
  perform tests.assert_eq('reading is all it gives: the customer cannot change their booking', changed, 0);
  delete from public.site_table_booking_bottles where booking_id = a1;
  get diagnostics changed = row_count;
  perform tests.assert_eq('...or remove its bottles', changed, 0);
  perform tests.logout();
end $$;

-- The bottle and substitution policies look the bookings up AS THE CALLER, so today the bookings policy alone would hide other people's rows. They check the address themselves too,
-- so that letting someone read more bookings later does not hand them the bottles with it. Shown by letting everyone read bookings for a moment.
create policy "test only: everyone reads bookings" on public.site_table_bookings for select using (true);
do $$
begin
  perform tests.assert_eq('someone who may read other bookings still gets only their own bottles and substitutions', tests.sees('00000000-0000-0000-0000-0000000009e3', 'bob@read.example'), '3/1/2');
end $$;
drop policy "test only: everyone reads bookings" on public.site_table_bookings;

create temp table before_again as select tests.policies() as p;
\ir ../../../supabase/migrations/20261207100000_customer_read_own_bookings.sql
do $$
begin
  perform tests.assert_eq('running the migration again leaves the policies exactly as they were', tests.policies(), (select p from before_again));
  perform tests.assert_eq('...with one customer policy on each of the three tables',
    (select count(*) from pg_policies where schemaname = 'public' and policyname like 'users read own %' and tablename in ('site_table_bookings', 'site_table_booking_bottles', 'site_table_booking_bottle_substitutions')), 3::bigint);
end $$;

rollback;
