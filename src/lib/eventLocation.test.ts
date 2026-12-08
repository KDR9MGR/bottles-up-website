import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { emptyPrivateAddress, mapsLink, parseEventPlace, privateAddressArgs, privateAddressFrom, privateAddressProblem, ticketPlace, type PrivateAddressForm } from './eventLocation';

const filled: PrivateAddressForm = { ...emptyPrivateAddress, private: true, address: ' 48 Hidden Lane ' };
const start = '2031-06-01T22:00';

describe('what a ticket holder reads', () => {
  const place = (extra: Record<string, unknown>) => parseEventPlace({ private: true, has_ticket: true, ...extra });
  const when = () => 'Friday';

  it('shows the address once the database hands it over', () => {
    expect(ticketPlace(place({ shows_at: '2031-05-31T22:00:00Z', address: '48 Hidden Lane' }), when)).toEqual({ address: '48 Hidden Lane' });
  });

  it('says when, before that', () => {
    expect(ticketPlace(place({ shows_at: '2031-05-31T22:00:00Z', address: null }), when)).toEqual({ note: 'The address appears here from Friday.' });
    expect(ticketPlace(place({}), when)).toEqual({ note: 'The address appears here before the event.' });
  });

  it('adds nothing for an ordinary event, one that is over, someone without a ticket, or an answer it cannot read', () => {
    expect(ticketPlace(parseEventPlace({ private: false }))).toBeNull();
    expect(ticketPlace(place({ over: true }))).toBeNull();
    expect(ticketPlace(parseEventPlace({ private: true, has_ticket: false }))).toBeNull();
    expect(ticketPlace(parseEventPlace(null))).toBeNull();
    expect(ticketPlace(parseEventPlace('x'))).toBeNull();
  });

  it('links to a map search for the address', () => {
    expect(mapsLink('48 Hidden Lane & 7')).toBe('https://www.google.com/maps/search/?api=1&query=48%20Hidden%20Lane%20%26%207');
  });
});

describe('the CMS form', () => {
  it('reads what was saved, hours or a set time', () => {
    expect(privateAddressFrom({ private: false }, (v) => v)).toEqual(emptyPrivateAddress);
    expect(privateAddressFrom({ private: true, address: 'a st', reveal_hours_before: 48, reveal_at: null }, (v) => v)).toMatchObject({ private: true, address: 'a st', mode: 'hours', hours: '48', revealAt: '' });
    expect(privateAddressFrom({ private: true, address: 'a st', reveal_hours_before: 24, reveal_at: 'T' }, (v) => `local ${v}`)).toMatchObject({ mode: 'time', revealAt: 'local T' });
  });

  it('has no complaint about a public event', () => {
    expect(privateAddressProblem(emptyPrivateAddress, '', true, start)).toBeNull();
  });

  it('says what is wrong in the words the database uses', () => {
    const sql = readFileSync(new URL('../../supabase/migrations/20261211100000_private_event_address.sql', import.meta.url), 'utf8').replace(/''/g, "'");
    const problems = [
      privateAddressProblem(filled, 'Spot', true, start),
      privateAddressProblem({ ...filled, address: ' a ' }, 'Spot', false, start),
      privateAddressProblem({ ...filled, address: 'x'.repeat(201) }, 'Spot', false, start),
      privateAddressProblem(filled, 'Party at 48 HIDDEN LANE', false, start),
      privateAddressProblem({ ...filled, hours: '0' }, 'Spot', false, start),
      privateAddressProblem({ ...filled, hours: '169' }, 'Spot', false, start),
      privateAddressProblem({ ...filled, hours: '2.5' }, 'Spot', false, start),
      privateAddressProblem({ ...filled, mode: 'time', revealAt: '2031-06-01T22:01' }, 'Spot', false, start),
    ];
    for (const p of problems) {
      expect(p).toBeTruthy();
      expect(sql).toContain(p as string);
    }
    expect(privateAddressProblem({ ...filled, mode: 'time', revealAt: '' }, 'Spot', false, start)).toBe('Choose when ticket holders see the address.');
    expect(privateAddressProblem(filled, 'Spot', false, start)).toBeNull();
    expect(privateAddressProblem({ ...filled, mode: 'time', revealAt: start }, 'Spot', false, start)).toBeNull();
  });

  it('sends the trimmed address with hours or a time, and nothing but "public" when switched off', () => {
    expect(privateAddressArgs('e', filled)).toEqual({ p_event: 'e', p_private: true, p_address: '48 Hidden Lane', p_hours: 24, p_reveal_at: null });
    expect(privateAddressArgs('e', { ...filled, mode: 'time', revealAt: '2031-05-31T18:00' })).toMatchObject({ p_reveal_at: new Date('2031-05-31T18:00').toISOString() });
    expect(privateAddressArgs('e', { ...filled, private: false })).toEqual({ p_event: 'e', p_private: false });
  });
});
