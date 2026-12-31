import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('npm:@supabase/supabase-js@2', () => ({ createClient: vi.fn() }));
const sessionsCreate = vi.fn();
vi.mock('npm:stripe@17', () => {
  class FakeStripe {
    static createFetchHttpClient() { return {}; }
    checkout = { sessions: { create: sessionsCreate } };
    coupons = { create: vi.fn() };
  }
  return { default: FakeStripe };
});
import { createClient } from 'npm:@supabase/supabase-js@2';
import { createFakeDb, type FakeDb } from './stubs/fakeDb.ts';

const EVENT = 'e0000000-0000-0000-0000-000000000001';
const TIER = 'e0000000-0000-0000-0000-000000000002';
const NOW = '2026-12-07T12:00:00Z';
let env: Record<string, string | undefined> = {};
let handler: (req: Request) => Promise<Response>;
let db: FakeDb;

beforeAll(async () => {
  (globalThis as any).Deno = { serve: (h: (req: Request) => Promise<Response>) => { handler = h; }, env: { get: (k: string) => env[k] } };
  await import('../../supabase/functions/site-create-checkout-session/index.ts');
});

// The shared fake keeps the embedded event whole, whatever the query names. Cut it down to the columns the function asks for, so that
// dropping start_date or end_date from the query fails here instead of quietly selling tickets to finished events.
function honourEventColumns(client: any) {
  const from = client.from;
  client.from = (table: string) => {
    const query = from(table);
    if (table !== 'site_ticket_tiers') return query;
    const select = query.select.bind(query);
    const single = query.single.bind(query);
    let columns: string[] = [];
    query.select = (cols: string) => {
      columns = /site_events!inner\(([^)]*)\)/.exec(cols)?.[1].split(',').map((c) => c.trim()) ?? [];
      return select(cols);
    };
    query.single = async () => {
      const res = await single();
      if (res.data?.events) res.data.events = Object.fromEntries(Object.entries(res.data.events).filter(([k]) => columns.includes(k)));
      return res;
    };
    return query;
  };
}

function seed(event: Record<string, unknown> = {}, tier: Record<string, unknown> = {}) {
  db = createFakeDb({
    site_content: [{ id: 1, payments_mode: 'test' }],
    // a ticket type with no sales dates, so only the event's own dates can stop the sale
    site_ticket_tiers: [{
      id: TIER, event_id: EVENT, name: 'Early Bird', price_cents: 2500, currency: 'cad', capacity: 100, sold_count: 0, requires_access_code: false, is_non_transferable: false,
      events: { id: EVENT, title: 'Friday Night', status: 'published', venue_id: null, start_date: '2026-12-11T22:00:00+00:00', end_date: null, ...event },
      ...tier,
    }],
    site_orders: [],
  });
  honourEventColumns(db.client);
  (createClient as any).mockImplementation(() => db.client);
}

beforeEach(() => {
  vi.clearAllMocks();
  vi.spyOn(console, 'error').mockImplementation(() => {});
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(new Date(NOW));
  env = { SUPABASE_URL: 'http://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service-key', STRIPE_SECRET_KEY_TEST: 'sk_test_x', SITE_URL: 'https://site.test' };
  sessionsCreate.mockResolvedValue({ id: 'cs_1', url: 'https://stripe.test/pay' });
  seed();
});
afterEach(() => vi.useRealTimers());

const post = (body: Record<string, unknown> = {}) =>
  handler(new Request('https://fn.test/site-create-checkout-session', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ event_id: EVENT, tier_id: TIER, quantity: 2, customer_name: 'Ann First', customer_email: 'ann@example.com', ...body }),
  }));

const ENDED = { error: 'This event has ended. Tickets are no longer on sale.', code: 'event_ended' };

async function expectRefused(res: Response) {
  expect(res.status).toBe(409);
  expect(await res.json()).toEqual(ENDED);
  expect(db.tables.site_orders).toEqual([]);
  expect(sessionsCreate).not.toHaveBeenCalled();
}

async function expectSold(res: Response) {
  expect(res.status).toBe(200);
  expect(db.tables.site_orders).toHaveLength(1);
  expect(sessionsCreate).toHaveBeenCalledTimes(1);
}

describe('site-create-checkout-session: nothing is sold for an event that is over', () => {
  it('an event still to come is sold', async () => {
    await expectSold(await post());
  });

  it('past its end date: refused, nothing is written, Stripe is not asked', async () => {
    seed({ start_date: '2026-12-06T22:00:00+00:00', end_date: '2026-12-07T03:00:00+00:00' });
    await expectRefused(await post());
  });

  it('on now, before its end date: sold, even more than 12 hours after it started', async () => {
    seed({ start_date: '2026-12-05T12:00:00+00:00', end_date: '2026-12-08T03:00:00+00:00' });
    await expectSold(await post());
  });

  it('on the very moment it ends it is still sold, as the door still admits; a moment later it is not', async () => {
    seed({ start_date: '2026-12-07T08:00:00+00:00', end_date: NOW });
    await expectSold(await post());
    seed({ start_date: '2026-12-07T08:00:00+00:00', end_date: '2026-12-07T11:59:59+00:00' });
    sessionsCreate.mockClear();
    await expectRefused(await post());
  });

  it('with no end date it is on for 12 hours from its start', async () => {
    seed({ start_date: '2026-12-07T00:00:00+00:00' });
    await expectSold(await post());
    seed({ start_date: '2026-12-06T23:59:59+00:00' });
    sessionsCreate.mockClear();
    await expectRefused(await post());
  });

  it('the client cannot talk its way past it: only the row\'s own dates count', async () => {
    seed({ start_date: '2026-12-01T22:00:00+00:00' });
    await expectRefused(await post({ start_date: '2027-01-01T00:00:00Z', end_date: '2027-01-02T00:00:00Z' }));
  });

  it('it is said before anything about the ticket type: sales window, access code, capacity or promo code', async () => {
    seed(
      { start_date: '2026-12-01T22:00:00+00:00' },
      { sale_ends_at: '2026-12-01T00:00:00Z', requires_access_code: true, capacity: 1, sold_count: 1 },
    );
    await expectRefused(await post({ quantity: 5, access_code: 'wrong', promo_code: 'WHATEVER' }));
  });

  it('an event that is not published keeps its own message, over or not', async () => {
    seed({ status: 'draft', start_date: '2026-12-01T22:00:00+00:00' });
    const res = await post();
    expect(res.status).toBe(400);
    expect(await res.json()).toEqual({ error: 'This event is not currently on sale' });
  });
});
