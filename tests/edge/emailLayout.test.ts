import { afterEach, describe, expect, it, vi } from 'vitest';

// Every e-mail shares one layout, and typed text (a guest's name, a dispute reason, a venue) must arrive as text: never as markup of the sender's own.
const NASTY = 'Eve <a href="https://evil.example">click</a>\r\nBcc: x@evil.example';
const QR = 'data:image/png;base64,AAAA';

type Mail = { to: string; subject: string; html: string };
async function capture(module: string, fn: string, opts: Record<string, unknown>): Promise<Mail> {
  const sent: Mail[] = [];
  vi.stubGlobal('Deno', { env: { get: (k: string) => (k === 'RESEND_API_KEY' ? 'test-key' : undefined) } });
  vi.stubGlobal('fetch', vi.fn(async (_url: string, init: { body: string }) => { sent.push(JSON.parse(init.body)); return { ok: true, text: async () => '' }; }));
  vi.resetModules();
  const m = await import(`../../supabase/functions/_shared/${module}.ts`);
  await m[fn](opts);
  expect(sent).toHaveLength(1);
  return sent[0];
}

const base = { toEmail: 'sam@example.com', toName: NASTY, venueName: NASTY, tableTypeName: NASTY, eventTitle: NASTY, currency: 'cad' };
const CASES: [string, string, Record<string, unknown>][] = [
  ['ticketEmail', 'sendTicketEmail', { startDate: '2027-01-08T03:00:00Z', tierName: NASTY, quantity: 2, ticketCode: 'BU-AAAA', qrDataUrl: QR, discountCents: 500, promoCode: NASTY }],
  ['guestTicketEmail', 'sendGuestTicketEmail', { hostName: NASTY, bookingDate: '2027-01-08', startTime: '22:00:00', timeSlotLabel: NASTY, guestCode: 'GT-AAAA', qrDataUrl: QR }],
  ['tableBookingEmail', 'sendTableBookingEmail', { bookingDate: '2027-01-08', startTime: '01:00:00', timeSlotLabel: NASTY, guestCount: 4, depositCents: 10000, totalCents: 20000, confirmationCode: 'BT-AAAA', qrDataUrl: QR, promoCode: NASTY, discountCents: 100, bottles: [{ bottle_name: NASTY, size: NASTY, quantity: 1, unit_price_cents: 10000, line_total_cents: 10000 }], manageBookingUrl: 'https://www.bottlesupapp.com/booking/BT-AAAA?a=1&b=2' }],
  ['tableBookingEmail', 'sendBottleAdditionEmail', { confirmationCode: 'BT-AAAA', addedBottles: [{ bottle_name: NASTY, size: null, quantity: 1, line_total_cents: 100, payment_status: 'due_at_venue' }], amountChargedNowCents: 0, newAmountTotalCents: 100, newAmountPaidCents: 0 }],
  ['otpEmail', 'sendOtpEmail', { code: '123456' }],
  ['staffInviteEmail', 'sendStaffInviteEmail', { role: NASTY, assignedTables: NASTY, canRecordPayments: true, accessStartAt: null, accessEndAt: null, loginUrl: 'https://www.bottlesupapp.com/staff/login' }],
  ['clubPaymentEmail', 'sendClubPaymentConfirmationEmail', { confirmationCode: 'BT-AAAA', billedAmountCents: 100, amountPaidCents: 100, paymentMethod: NASTY, confirmUrl: 'https://www.bottlesupapp.com/club-payment/confirm/t' }],
  ['clubPaymentEmail', 'sendClubPaymentDisputeNotificationEmail', { confirmationCode: 'BT-AAAA', customerName: NASTY, customerEmail: NASTY, billedAmountCents: 100, amountPaidCents: 100, paymentMethod: 'cash', disputeReason: NASTY, hasEvidence: true }],
  ['bottleSubstitutionEmail', 'sendBottleSubstitutionRequestEmail', { originalBottleName: NASTY, originalSize: NASTY, quantity: 1, reason: NASTY, replacementBottleName: NASTY, replacementSize: null, priceDiffCents: 100, confirmUrl: 'https://www.bottlesupapp.com/bottle-substitution/confirm/t' }],
];

describe('every e-mail', () => {
  afterEach(() => vi.unstubAllGlobals());

  it.each(CASES)('%s %s shows typed text as text, in the shared layout', async (module, fn, extra) => {
    const mail = await capture(module, fn, { ...base, ...extra });
    expect(mail.html).toContain('<!doctype html>');
    expect(mail.html).toContain('>BottlesUp</td>');
    expect(mail.html).not.toContain('<a href="https://evil.example"');
    expect(mail.html).toContain('&lt;a href=&quot;https://evil.example&quot;&gt;');
    expect(mail.html).not.toContain('undefined');
    expect(mail.subject).not.toMatch(/[\r\n]/);
  });

  it('keeps links whole', async () => {
    const mail = await capture('tableBookingEmail', 'sendTableBookingEmail', { ...base, ...CASES[2][2] });
    expect(mail.html).toContain('href="https://www.bottlesupapp.com/booking/BT-AAAA?a=1&amp;b=2"');
  });
});
