-- A signed-in customer reads their OWN table bookings and the bottles on them, matched by the verified e-mail address of the account.
--
-- Production has had these policies all along, but no committed migration creates them (read from pg_policies on 24 Oct 2026), so a database rebuilt from this repository showed a
-- customer none of their table bookings. This writes them down: drop if exists, then create, with the same names and the same conditions, so running it on production leaves things as
-- they are. No table, column, function or grant changes, and nothing here lets anyone write.
--
-- The condition compares e-mail addresses and does not look at whether the address was confirmed, so the project's "Confirm email" setting must stay ON.
--
-- site_table_booking_bottle_substitutions exists only in production (no committed migration creates the table), so its policy is made only where the table is there.
-- (The matching policies for club payments and refunds travel with those production-only tables in tests/db/prod_shapes.)

drop policy if exists "users read own table bookings by verified email" on public.site_table_bookings;
create policy "users read own table bookings by verified email" on public.site_table_bookings
  for select using (auth.role() = 'authenticated' and lower(customer_email) = lower(auth.email()));

drop policy if exists "users read own booking bottles by verified email" on public.site_table_booking_bottles;
create policy "users read own booking bottles by verified email" on public.site_table_booking_bottles
  for select using (
    auth.role() = 'authenticated'
    and exists (select 1 from public.site_table_bookings b where b.id = site_table_booking_bottles.booking_id and lower(b.customer_email) = lower(auth.email()))
  );

do $$
begin
  if to_regclass('public.site_table_booking_bottle_substitutions') is not null then
    drop policy if exists "users read own bottle substitutions by verified email" on public.site_table_booking_bottle_substitutions;
    create policy "users read own bottle substitutions by verified email" on public.site_table_booking_bottle_substitutions
      for select using (
        auth.role() = 'authenticated'
        and exists (select 1 from public.site_table_bookings b where b.id = site_table_booking_bottle_substitutions.booking_id and lower(b.customer_email) = lower(auth.email()))
      );
  end if;
end $$;
