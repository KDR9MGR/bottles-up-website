import { isAfterMidnightSlot, computeNightDate, formatWeekday } from './bookingNight.ts';
import { code, esc, layout, link, note, oneLine, paragraph, qrImage, type Row, rows, title } from './emailLayout.ts';

const resendApiKey = Deno.env.get('RESEND_API_KEY');
const fromEmail = Deno.env.get('TICKETS_FROM_EMAIL') ?? 'tickets@bottlesupapp.com';

export function formatTimeSlot(startTime: string): string {
  const [h, m] = startTime.split(':').map((v) => parseInt(v, 10));
  const period = h >= 12 ? 'PM' : 'AM';
  const hour12 = h % 12 === 0 ? 12 : h % 12;
  return `${hour12}:${m.toString().padStart(2, '0')} ${period}`;
}

export function generateConfirmationCode(): string {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no ambiguous 0/O/1/I
  let code = 'BT-';
  for (let i = 0; i < 8; i++) {
    code += chars[Math.floor(Math.random() * chars.length)];
  }
  return code;
}

export interface BottleLineItem {
  bottle_name: string;
  size: string | null;
  quantity: number;
  unit_price_cents: number;
  line_total_cents: number;
  payment_status?: 'paid' | 'due_at_venue' | 'pending_payment';
}

/** One bottle on a summary; one still to be paid for says so. */
const bottleRow = (
  b: { bottle_name: string; size: string | null; quantity: number; line_total_cents: number; payment_status?: string },
  money: (cents: number) => string,
): Row => ({
  label: `${b.bottle_name}${b.size ? ` (${b.size})` : ''} × ${b.quantity}${b.payment_status === 'due_at_venue' ? ' (reserved, payment due at the club)' : ''}`,
  value: money(b.line_total_cents),
});

export async function sendTableBookingEmail(opts: {
  toEmail: string;
  toName: string;
  venueName: string;
  tableTypeName: string;
  bookingDate: string; // YYYY-MM-DD - the actual calendar date the guest arrives
  startTime: string; // raw slot start time, e.g. "01:00:00" - used to detect after-midnight slots
  timeSlotLabel: string; // e.g. "10:00 PM"
  guestCount: number;
  depositCents: number;
  bottleSubtotalCents?: number;
  taxCents?: number;
  bottlesupFeeCents?: number;
  discountCents?: number;
  promoCode?: string | null;
  totalCents: number;
  // What's charged online vs. left to settle in person. Both default to the
  // pay-ahead-everywhere behavior (fully paid now) for callers that don't pass them.
  paidNowCents?: number;
  dueAtVenueCents?: number;
  bottles?: BottleLineItem[];
  currency: string;
  hours?: number | null;
  confirmationCode: string;
  qrDataUrl: string;
  // Section 8: "customers can also order through...a table QR code" - a link
  // anyone at the table can use to order more bottles, no account needed.
  orderMoreUrl?: string;
  // Public, no-login "return to your booking" link (booking-holder-only,
  // unlike orderMoreUrl) - lets them come back later to send any guest
  // tickets they didn't send right away.
  manageBookingUrl?: string;
}) {
  if (!resendApiKey) {
    console.warn('RESEND_API_KEY not set - skipping table booking email send');
    return { sent: false, error: 'RESEND_API_KEY not set' };
  }

  const formattedDate = new Date(`${opts.bookingDate}T00:00:00Z`).toLocaleDateString('en-US', {
    weekday: 'long',
    month: 'long',
    day: 'numeric',
    timeZone: 'UTC',
  });
  // A slot before the after-midnight cutoff (e.g. "1:00 AM") is the tail end
  // of the previous night's party, not a new day - show which night's event
  // this belongs to alongside the actual arrival date, so "1 AM" doesn't read
  // as a booking for the wrong day.
  const crossesMidnight = isAfterMidnightSlot(opts.startTime);
  const durationSuffix = opts.hours ? `<br/>Duration: ${opts.hours} hour${opts.hours === 1 ? '' : 's'}` : '';
  const nightLine = crossesMidnight
    ? `${formatWeekday(computeNightDate(opts.bookingDate, opts.startTime))} night's event<br/>Arrival: ${esc(formattedDate)}, ${esc(opts.timeSlotLabel)}${durationSuffix}`
    : `${esc(formattedDate)}<br/>Arrival: ${esc(opts.timeSlotLabel)}${durationSuffix}`;
  const money = (cents: number) => `$${(cents / 100).toFixed(2)} ${opts.currency.toUpperCase()}`;
  const depositLabel = opts.hours ? `Table (${opts.hours} hour${opts.hours === 1 ? '' : 's'})` : 'Table deposit';
  const summaryRow = (label: string, cents: number | undefined): Row | null => (cents ? { label, value: money(cents) } : null);

  const paidNowCents = opts.paidNowCents ?? opts.totalCents;
  const dueAtVenueCents = opts.dueAtVenueCents ?? 0;

  const orderSummaryHtml = rows([
    { label: depositLabel, value: money(opts.depositCents) },
    ...(opts.bottles ?? []).map((b) => bottleRow(b, money)),
    opts.discountCents ? { label: `Promo${opts.promoCode ? ` (${opts.promoCode})` : ''}`, value: `-${money(opts.discountCents)}`, tone: 'good' as const } : null,
    summaryRow('Tax', opts.taxCents),
    summaryRow('BottlesUp fee', opts.bottlesupFeeCents),
    { label: dueAtVenueCents > 0 ? 'Paid now' : 'Total paid', value: money(paidNowCents), total: true },
    dueAtVenueCents > 0 ? { label: 'Due at the venue', value: money(dueAtVenueCents), tone: 'accent' as const } : null,
  ]);

  const html = layout({
    heading: 'Your VIP table is confirmed',
    preview: `${opts.tableTypeName} at ${opts.venueName}`,
    body: [
      paragraph(`Hi ${esc(opts.toName)},`),
      paragraph("You're confirmed for:"),
      title(`${opts.tableTypeName} - ${opts.venueName}`),
      paragraph(nightLine, 'quiet'),
      paragraph(`<strong>${opts.guestCount}</strong> guests`),
      orderSummaryHtml,
      qrImage('Booking QR code'),
      code(opts.confirmationCode),
      note('Show this email (QR code or the code above) at the door. See you there!'),
      opts.manageBookingUrl ? link('View your booking or send tickets to your guests', opts.manageBookingUrl) : '',
      opts.orderMoreUrl ? link('Want to add bottles later? Anyone at your table can order more here', opts.orderMoreUrl) : '',
    ].join('\n'),
  });

  const qrBase64 = opts.qrDataUrl.split(',')[1];

  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${resendApiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      from: fromEmail,
      to: opts.toEmail,
      subject: `Your VIP table at ${oneLine(opts.venueName)} is confirmed`,
      html,
      attachments: [{ filename: 'booking-qr.png', content: qrBase64, content_id: 'qrcode' }],
    }),
  });

  if (!res.ok) {
    const body = await res.text();
    console.error('Resend send failed:', body);
    return { sent: false, error: body || `Resend request failed (${res.status})` };
  }

  return { sent: true };
}

// Sent when a customer (or staff) adds bottles to an already-confirmed booking -
// "an updated summary" per the spec. Deliberately smaller than the original
// confirmation email: no QR code (the original confirmation code still gets them
// in), just what changed and where the booking's balance stands now.
export async function sendBottleAdditionEmail(opts: {
  toEmail: string;
  toName: string;
  venueName: string;
  tableTypeName: string;
  confirmationCode: string;
  addedBottles: { bottle_name: string; size: string | null; quantity: number; line_total_cents: number; payment_status: 'paid' | 'due_at_venue' }[];
  amountChargedNowCents: number;
  newAmountTotalCents: number;
  newAmountPaidCents: number;
  currency: string;
}) {
  if (!resendApiKey) {
    console.warn('RESEND_API_KEY not set - skipping bottle addition email send');
    return { sent: false, error: 'RESEND_API_KEY not set' };
  }

  const money = (cents: number) => `$${(cents / 100).toFixed(2)} ${opts.currency.toUpperCase()}`;
  const balanceDueCents = Math.max(opts.newAmountTotalCents - opts.newAmountPaidCents, 0);

  const html = layout({
    heading: 'Bottles added to your reservation',
    preview: `Your order at ${opts.venueName} was updated`,
    body: [
      paragraph(`Hi ${esc(opts.toName)},`),
      paragraph(`Your order for <strong>${esc(`${opts.tableTypeName} - ${opts.venueName}`)}</strong> (confirmation <strong>${esc(opts.confirmationCode)}</strong>) was just updated:`),
      rows([
        ...opts.addedBottles.map((b) => bottleRow(b, money)),
        opts.amountChargedNowCents > 0
          ? { label: 'Charged now', value: money(opts.amountChargedNowCents), total: true }
          : { label: 'Reserved', value: 'Pay at the venue', tone: 'accent' as const, total: true },
      ]),
      rows([
        { label: 'Booking total', value: money(opts.newAmountTotalCents) },
        { label: 'Paid so far', value: money(opts.newAmountPaidCents) },
        { label: 'Balance due at venue', value: money(balanceDueCents), tone: balanceDueCents > 0 ? 'accent' : 'good', total: true },
      ]),
      note('Your original confirmation code and QR code still work at the door - no need to bring anything new.'),
    ].join('\n'),
  });

  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${resendApiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      from: fromEmail,
      to: opts.toEmail,
      subject: `Your order at ${oneLine(opts.venueName)} was updated`,
      html,
    }),
  });

  if (!res.ok) {
    const body = await res.text();
    console.error('Resend send failed:', body);
    return { sent: false, error: body || `Resend request failed (${res.status})` };
  }

  return { sent: true };
}
