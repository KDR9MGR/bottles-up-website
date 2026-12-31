import { readdirSync, readFileSync } from 'node:fs';
import { join, relative, sep } from 'node:path';
import { createClient, FunctionsHttpError } from '@supabase/supabase-js';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const invoke = vi.fn();
vi.mock('@/lib/supabase', () => ({
  supabase: { auth: { getSession: async () => ({ data: { session: null } }) }, functions: { invoke: (...a: unknown[]) => invoke(...a) } },
}));

import { cancelBottleLine, cancelTableBooking, flagBottleUnavailable, refundBookingPayment, respondToBottleSubstitution } from './bottleExceptions';
import { respondToClubPayment } from './clubPayment';
import { functionErrorMessage } from './functionError';
import { userDeleteAccount } from '@/hooks/useUserAuth';

const NO_REASON = 'Something went wrong. Please try again.';
const answer = (body: string, status: number, headers: Record<string, string> = {}) =>
  async () => new Response(body, { status, headers: { 'Content-Type': 'application/json', ...headers } });

/** The error the real supabase-js client hands back when the network answers like this. */
async function errorFrom(fetch: () => Promise<Response>): Promise<Error> {
  const client = createClient('http://localhost:54321', 'test-anon-key', { auth: { persistSession: false }, global: { fetch } });
  const { error } = await client.functions.invoke('site-create-checkout-session', { body: {} });
  return error as Error;
}

describe('functionErrorMessage', () => {
  it('shows the sentence the function wrote, which supabase-js leaves out of its own message', async () => {
    const error = await errorFrom(answer(JSON.stringify({ error: 'This event has already ended', code: 'event_ended' }), 409));
    expect(error.message).toBe('Edge Function returned a non-2xx status code');
    expect(await functionErrorMessage(error)).toBe('This event has already ended');
  });
  it('keeps a written sentence on a server failure too', async () => {
    const error = await errorFrom(answer(JSON.stringify({ error: 'We could not check availability just now. Please try again.' }), 503));
    expect(await functionErrorMessage(error)).toBe('We could not check availability just now. Please try again.');
  });
  it.each([
    ['a body that is not JSON', '<html>502 Bad Gateway</html>', 502],
    ['an empty body', '', 500],
    ['JSON with no error text', JSON.stringify({ message: 'nope' }), 400],
    ['an error that is not text', JSON.stringify({ error: { detail: 'nope' } }), 400],
    ['JSON that is just null', 'null', 500],
    ['the catch-all', JSON.stringify({ error: 'Internal server error' }), 500],
    ['an email provider\'s raw answer', JSON.stringify({ error: '{"statusCode":422,"name":"validation_error"}' }), 500],
  ])('falls back to a plain sentence for %s', async (_name, body, status) => {
    expect(await functionErrorMessage(await errorFrom(answer(body, status)))).toBe(NO_REASON);
  });
  it('uses the caller\'s own fallback when it gives one', async () => {
    const error = await errorFrom(answer('oops', 500));
    expect(await functionErrorMessage(error, 'Could not validate promo code')).toBe('Could not validate promo code');
  });
  it('falls back when the relay cannot reach the function', async () => {
    const error = await errorFrom(answer('relay down', 500, { 'x-relay-error': 'true' }));
    expect(error.name).toBe('FunctionsRelayError');
    expect(await functionErrorMessage(error)).toBe(NO_REASON);
  });
  it('says to check the connection when the request never got an answer', async () => {
    const error = await errorFrom(async () => { throw new TypeError('Failed to fetch'); });
    expect(await functionErrorMessage(error)).toBe('We could not reach BottlesUp. Check your connection and try again.');
  });
  it('never throws on something that is not a function error', async () => {
    expect(await functionErrorMessage(undefined)).toBe(NO_REASON);
    expect(await functionErrorMessage(new Error('boom'))).toBe(NO_REASON);
  });
});

describe('the helpers that pass a refusal on to a screen', () => {
  const sentence = 'This booking can no longer be changed';
  beforeEach(() => {
    vi.clearAllMocks();
    // A fresh Response each time: a body can only be read once.
    invoke.mockImplementation(async () => ({ data: null, error: new FunctionsHttpError(new Response(JSON.stringify({ error: sentence }), { status: 409 })) }));
  });

  it.each([
    ['cancelBottleLine', () => cancelBottleLine('line', 'why')],
    ['cancelTableBooking', () => cancelTableBooking('booking', 'why')],
    ['flagBottleUnavailable', () => flagBottleUnavailable({ bottleLineId: 'line', reason: 'why' })],
    ['refundBookingPayment', () => refundBookingPayment({ bookingId: 'booking', refundType: 'club', amountCents: 100, reason: 'why' })],
    ['respondToBottleSubstitution', () => respondToBottleSubstitution({ token: 't', action: 'approve' })],
    ['respondToClubPayment', () => respondToClubPayment({ token: 't', action: 'confirm' })],
    ['userDeleteAccount', () => userDeleteAccount()],
  ])('%s throws the function\'s sentence', async (_name, call) => {
    await expect(call()).rejects.toThrow(sentence);
  });
});

// The buy dialogs have no DOM test, so the rule they follow is checked in the source: supabase-js's own message is
// useless to a person, and a new caller is easy to write the old way.
describe('every caller of an edge function', () => {
  const src = join(__dirname, '..');
  const callers = (readdirSync(src, { recursive: true }) as string[])
    .map((f) => join(src, f))
    .filter((f) => /\.tsx?$/.test(f) && !/\.test\.tsx?$/.test(f))
    .map((f) => ({ file: relative(src, f).split(sep).join('/'), text: readFileSync(f, 'utf8') }))
    .filter((f) => f.text.includes('functions.invoke('));

  // These read the status or the data and write their own words, so the function's sentence is never wanted.
  const OWN_WORDS = ['lib/account.ts', 'lib/compClaim.ts', 'pages/BookingSuccess.tsx'];

  it('takes its words from functionErrorMessage, or never shows the error', () => {
    expect(callers.length).toBeGreaterThan(15);
    const missing = callers.filter((f) => !OWN_WORDS.includes(f.file) && !f.text.includes('functionErrorMessage(')).map((f) => f.file);
    expect(missing).toEqual([]);
  });
  it('never throws the supabase-js error itself', () => {
    const thrown = /functions\.invoke\((?:(?!functions\.invoke\(|\.rpc\(|\.from\()[\s\S])*?\bthrow (?:error|codeError|emailError)\b/;
    expect(callers.filter((f) => thrown.test(f.text)).map((f) => f.file)).toEqual([]);
  });
});
