-- Who can message me. What matters: the setting stops new contact (a new conversation, being added to a group, more messages into a request not yet answered), it never cuts
-- off a conversation already accepted or one the person started themselves, "people I follow" means the RECIPIENT follows the sender, and only a person's own profile has it.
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
create function tests.start(p_user uuid, p_email text, p_actor uuid, p_other uuid) returns text language plpgsql as $$
declare r text;
begin
  r := tests.q(p_user, p_email, format($q$public.dm_start_direct(%L, %L) ->> 'id'$q$, p_actor, p_other));
  return r;
end $$;
-- 'sent', or 'ERROR: ...'.
create function tests.say(p_user uuid, p_email text, p_actor uuid, p_conv uuid, p_body text, p_key text default null) returns text language plpgsql as $$
declare r text;
begin
  r := tests.q(p_user, p_email, format($q$public.dm_send(%L, %L, %L, %L) ->> 'id'$q$, p_actor, p_conv, p_body, p_key));
  return case when r like 'ERROR: %' then r else 'sent' end;
end $$;
create function tests.who(p_user uuid, p_email text, p_actor uuid, p_who text) returns text language plpgsql as $$
begin
  return tests.q(p_user, p_email, format($q$public.dm_privacy_set(%L, %L) ->> 'who'$q$, p_actor, p_who));
end $$;

do $$
declare
  admin_u constant uuid := '00000000-0000-0000-0000-0000000000a2';
  ann constant uuid := '00000000-0000-0000-0000-000000000da1';
  bob constant uuid := '00000000-0000-0000-0000-000000000da2';
  cy constant uuid := '00000000-0000-0000-0000-000000000da3';
  dee constant uuid := '00000000-0000-0000-0000-000000000da4';
  olly constant uuid := '00000000-0000-0000-0000-000000000da5';
  a_e constant text := 'ann@who.example'; b_e constant text := 'bob@who.example'; c_e constant text := 'cy@who.example'; d_e constant text := 'dee@who.example'; o_e constant text := 'olly@who.example';
  p_ann uuid; p_bob uuid; p_cy uuid; p_dee uuid; p_olly uuid; p_club uuid;
  org uuid; va uuid; t_a uuid; slot uuid; bk uuid;
  c_bob uuid; c_cy uuid; c_ann uuid; c_club uuid; g uuid; txt text;
  nobody_msg constant text := 'ERROR: This person isn''t taking messages.';
begin
  insert into auth.users (id, email) values (ann, a_e), (bob, b_e), (cy, c_e), (dee, d_e), (olly, o_e);
  insert into public.profiles (id, name, email) values (ann, 'Ann', a_e), (bob, 'Bob', b_e), (cy, 'Cy', c_e), (dee, 'Dee', d_e), (olly, 'Olly', o_e);
  perform tests.login(admin_u, 'admin@test.example'); perform public.cms_set_feature('social', true); perform public.cms_set_feature('inbox', true);
  perform tests.login(ann, a_e); perform public.save_my_profile('Ann Lee', 'whoann', 'Toronto'); perform public.profile_save_personal('public');
  perform tests.login(bob, b_e); perform public.save_my_profile('Bob Ray', 'whobob', 'Toronto'); perform public.profile_save_personal('public');
  perform tests.login(cy, c_e); perform public.save_my_profile('Cy Rus', 'whocy', 'Toronto'); perform public.profile_save_personal('public');
  perform tests.login(dee, d_e); perform public.save_my_profile('Dee Dee', 'whodee', 'Toronto'); perform public.profile_save_personal('public');
  perform tests.login(olly, o_e); perform public.save_my_profile('Olly Owner', 'whoolly', 'Toronto'); perform public.profile_save_personal('public');
  org := public.create_organization('Who Co', 'venue_owner');
  va := public.create_org_venue(org, 'Who Club');
  perform tests.logout();
  select id into p_ann from public.site_profiles where user_id = ann and kind = 'personal'; select id into p_bob from public.site_profiles where user_id = bob and kind = 'personal';
  select id into p_cy from public.site_profiles where user_id = cy and kind = 'personal'; select id into p_dee from public.site_profiles where user_id = dee and kind = 'personal';
  select id into p_olly from public.site_profiles where user_id = olly and kind = 'personal';
  update public.site_venues set status = 'published' where id = va;
  perform tests.q(olly, o_e, format($q$public.profile_create_business('venue', 'Who Club', 'whoclubto', null, null, null, %L)$q$, va));
  select id into p_club from public.site_profiles where venue_id = va;
  perform tests.q(ann, a_e, 'public.rules_accept(1)'); perform tests.q(bob, b_e, 'public.rules_accept(1)'); perform tests.q(cy, c_e, 'public.rules_accept(1)');
  perform tests.q(dee, d_e, 'public.rules_accept(1)'); perform tests.q(olly, o_e, 'public.rules_accept(1)');

  ---------------------------------------------------------------- the setting itself
  perform tests.assert_eq('everyone, unless changed', tests.q(ann, a_e, format($q$public.dm_privacy(%L) ->> 'who'$q$, p_ann)), 'everyone');
  perform tests.assert_eq('it can be changed', tests.who(ann, a_e, p_ann, 'nobody'), 'nobody');
  perform tests.assert_eq('...and is remembered', tests.q(ann, a_e, format($q$public.dm_privacy(%L) ->> 'who'$q$, p_ann)), 'nobody');
  perform tests.assert_eq('only the three choices', tests.who(ann, a_e, p_ann, 'friends'), 'ERROR: Choose who can message you.');
  perform tests.assert_eq('...not an empty one', tests.who(ann, a_e, p_ann, null), 'ERROR: Choose who can message you.');
  perform tests.assert_eq('nobody sets it for someone else', tests.who(bob, b_e, p_ann, 'everyone'), 'ERROR: You cannot act as this profile.');
  perform tests.assert_eq('...or reads it', tests.q(bob, b_e, format($q$public.dm_privacy(%L)$q$, p_ann)), 'ERROR: You cannot act as this profile.');
  perform tests.assert_eq('a business has no such setting', tests.who(olly, o_e, p_club, 'nobody'), 'ERROR: Only a person''s own profile has this setting.');
  perform tests.assert_eq('...to read either', tests.q(olly, o_e, format($q$public.dm_privacy(%L)$q$, p_club)), 'ERROR: Only a person''s own profile has this setting.');
  perform tests.assert_eq('the profile card does not carry it', tests.q(bob, b_e, format($q$public.profile_get(%L, null, %L) ? 'message_from'$q$, p_bob, p_ann)), 'false');
  txt := 'stored';
  begin
    update public.site_profiles set message_from = 'friends' where id = p_ann;
  exception when check_violation then
    txt := 'refused';
  end;
  perform tests.assert_eq('a made-up value is refused by the table', txt, 'refused');
  perform tests.assert_eq('the helper is not for clients to call', has_function_privilege('authenticated', 'public.dm_accepts(uuid, uuid)', 'execute'), false);
  perform tests.assert_eq('...nor can a signed-out visitor change the setting', has_function_privilege('anon', 'public.dm_privacy_set(uuid, text)', 'execute'), false);
  perform tests.assert_eq('a signed-in person can', has_function_privilege('authenticated', 'public.dm_privacy_set(uuid, text)', 'execute'), true);

  ---------------------------------------------------------------- nobody: no new conversation
  perform tests.assert_eq('no new conversation with someone taking no messages', tests.start(bob, b_e, p_bob, p_ann), nobody_msg);
  perform tests.assert_eq('...and none was made', (select count(*) from public.site_dm_conversations c where c.created_by = p_bob), 0::bigint);
  perform tests.assert_eq('...following them changes nothing', tests.q(bob, b_e, format($q$public.follow_set(%L, %L, true) is not null$q$, p_bob, p_ann)), 'true');
  perform tests.assert_eq('......still refused', tests.start(bob, b_e, p_bob, p_ann), nobody_msg);
  perform tests.assert_eq('...nor can they be put in a new group', tests.q(bob, b_e, format($q$public.dm_start_group(%L, 'Night out', array[%L, %L]::uuid[])$q$, p_bob, p_ann, p_cy)), 'ERROR: One of those people isn''t taking messages.');
  perform tests.assert_eq('......and no half-made group is left', (select count(*) from public.site_dm_conversations c where c.created_by = p_bob), 0::bigint);
  g := (tests.q(bob, b_e, format($q$public.dm_start_group(%L, 'Night out', array[%L]::uuid[]) ->> 'id'$q$, p_bob, p_cy)))::uuid;
  perform tests.assert_eq('...nor added to one later', tests.q(bob, b_e, format($q$public.dm_group_add(%L, %L, %L)$q$, p_bob, g, p_ann)), nobody_msg);
  -- The person who takes no messages may still write first, and the answer reaches them.
  c_cy := (tests.start(ann, a_e, p_ann, p_cy))::uuid;
  perform tests.assert_eq('someone taking no messages can still write to others', tests.say(ann, a_e, p_ann, c_cy, 'Hi Cy'), 'sent');
  perform tests.assert_eq('...and be answered', tests.say(cy, c_e, p_cy, c_cy, 'Hi Ann'), 'sent');
  perform tests.assert_eq('......the answer is in the main inbox, not lost', tests.q(ann, a_e, format($q$public.dm_inbox(%L) -> 0 ->> 'id'$q$, p_ann)), c_cy::text);
  -- Opened but nothing written yet: the one who opened it can be answered.
  c_ann := (tests.start(ann, a_e, p_ann, p_dee))::uuid;
  perform tests.assert_eq('a chat they opened themselves is open to the other side', tests.say(dee, d_e, p_dee, c_ann, 'You opened this'), 'sent');

  ---------------------------------------------------------------- a request not yet answered
  perform tests.who(ann, a_e, p_ann, 'everyone');
  c_bob := (tests.start(bob, b_e, p_bob, p_ann))::uuid;
  perform tests.assert_eq('with everyone, a stranger writes into requests', tests.say(bob, b_e, p_bob, c_bob, 'Hey', 'k1'), 'sent');
  perform tests.assert_eq('...it is a request', tests.q(ann, a_e, format($q$public.dm_inbox(%L, 'requests') -> 0 ->> 'id'$q$, p_ann)), c_bob::text);
  perform tests.who(ann, a_e, p_ann, 'nobody');
  perform tests.assert_eq('turning messages off stops more into an unanswered request', tests.say(bob, b_e, p_bob, c_bob, 'Hello?'), nobody_msg);
  perform tests.assert_eq('...a resend of what was already sent is still that one message', tests.say(bob, b_e, p_bob, c_bob, 'Hey', 'k1'), 'sent');
  perform tests.assert_eq('......one message, not two', (select count(*) from public.site_dm_messages m where m.conversation = c_bob), 1::bigint);
  perform tests.assert_eq('...the conversation still opens, to read it', tests.start(bob, b_e, p_bob, p_ann), c_bob::text);
  perform tests.assert_eq('...and they can still accept it', tests.q(ann, a_e, format($q$public.dm_answer_request(%L, %L, true) ->> 'accepted'$q$, p_ann, c_bob)), 'true');
  perform tests.assert_eq('once accepted the conversation goes on', tests.say(bob, b_e, p_bob, c_bob, 'Thanks'), 'sent');
  perform tests.assert_eq('...both ways', tests.say(ann, a_e, p_ann, c_bob, 'Sure'), 'sent');
  -- A declined request stays declined.
  perform tests.who(dee, d_e, p_dee, 'everyone');
  g := (tests.start(bob, b_e, p_bob, p_dee))::uuid;
  perform tests.say(bob, b_e, p_bob, g, 'Hi Dee');
  perform tests.q(dee, d_e, format($q$public.dm_answer_request(%L, %L, false)$q$, p_dee, g));
  perform tests.who(dee, d_e, p_dee, 'nobody');
  perform tests.assert_eq('nor into a declined one', tests.say(bob, b_e, p_bob, g, 'Please?'), nobody_msg);

  ---------------------------------------------------------------- people I follow
  perform tests.who(dee, d_e, p_dee, 'following');
  perform tests.assert_eq('someone they do not follow is refused', tests.start(cy, c_e, p_cy, p_dee), nobody_msg);
  perform tests.q(cy, c_e, format($q$public.follow_set(%L, %L, true)$q$, p_cy, p_dee));
  perform tests.assert_eq('following THEM is not being followed by them', tests.start(cy, c_e, p_cy, p_dee), nobody_msg);
  perform tests.q(dee, d_e, format($q$public.follow_set(%L, %L, true)$q$, p_dee, p_cy));
  txt := tests.start(cy, c_e, p_cy, p_dee);
  perform tests.assert_eq('once they follow the sender, it opens', txt like 'ERROR%', false);
  perform tests.assert_eq('...and the message is sent', tests.say(cy, c_e, p_cy, txt::uuid, 'Hi Dee'), 'sent');
  -- A follow that is only requested does not count.
  update public.site_follows set status = 'pending' where follower = p_dee and followed = p_cy;
  g := (tests.q(olly, o_e, format($q$public.dm_start_group(%L, 'Crew', array[%L]::uuid[]) ->> 'id'$q$, p_olly, p_cy)))::uuid;
  perform tests.assert_eq('a follow still waiting for approval is not a follow', tests.q(olly, o_e, format($q$public.dm_group_add(%L, %L, %L)$q$, p_olly, g, p_dee)), nobody_msg);

  ---------------------------------------------------------------- groups they are already in, and businesses
  g := (tests.q(cy, c_e, format($q$public.dm_start_group(%L, 'Old group', array[%L]::uuid[]) ->> 'id'$q$, p_cy, p_bob)))::uuid;
  perform tests.q(bob, b_e, format($q$public.dm_answer_request(%L, %L, true)$q$, p_bob, g));
  perform tests.who(bob, b_e, p_bob, 'nobody');
  perform tests.assert_eq('a group they are already in carries on', tests.say(bob, b_e, p_bob, g, 'Still here'), 'sent');
  perform tests.assert_eq('...and adding them again changes nothing and is no error', tests.q(cy, c_e, format($q$public.dm_group_add(%L, %L, %L) ->> 'members'$q$, p_cy, g, p_bob)), '2');
  perform tests.q(bob, b_e, format($q$public.dm_leave(%L, %L)$q$, p_bob, g));
  perform tests.assert_eq('having left, they cannot be put back', tests.q(cy, c_e, format($q$public.dm_group_add(%L, %L, %L)$q$, p_cy, g, p_bob)), nobody_msg);

  perform tests.who(bob, b_e, p_bob, 'following');
  perform tests.assert_eq('a business they do not follow cannot start with them', tests.start(olly, o_e, p_club, p_bob), 'ERROR: This person isn''t taking messages.');
  perform tests.q(bob, b_e, format($q$public.follow_set(%L, %L, true)$q$, p_bob, p_club));
  perform tests.assert_eq('...one they follow can', tests.start(olly, o_e, p_club, p_bob) like 'ERROR%', false);
  perform tests.assert_eq('anyone can still write to a business', tests.start(dee, d_e, p_dee, p_club) like 'ERROR%', false);

  -- A booking conversation is a customer writing to the venue: the customer's own setting is not in the way.
  insert into public.site_table_types (venue_id, name, max_guests, min_spend_cents, deposit_cents, inventory_count) values (va, 'Booth', 6, 0, 10000, 5) returning id into t_a;
  insert into public.site_venue_time_slots (venue_id, day_of_week, start_time) values (va, 5, '22:00') returning id into slot;
  insert into public.site_table_bookings (venue_id, table_type_id, time_slot_id, booking_date, customer_name, customer_email, guest_count, amount_total_cents, amount_paid_cents, status, confirmation_code)
    values (va, t_a, slot, current_date + 4, 'Ann', a_e, 2, 10000, 10000, 'paid', 'WHO-CODE-1') returning id into bk;
  perform tests.who(ann, a_e, p_ann, 'nobody');
  c_club := (tests.q(ann, a_e, format($q$public.dm_start_booking(%L, %L) ->> 'id'$q$, p_ann, bk)))::uuid;
  perform tests.assert_eq('a customer can write about their booking', tests.say(ann, a_e, p_ann, c_club, 'Running late'), 'sent');
  perform tests.assert_eq('...and the venue can answer', tests.say(olly, o_e, p_club, c_club, 'No problem'), 'sent');
end $$;

rollback;
