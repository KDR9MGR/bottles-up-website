import { isAfterMidnightSlot, computeNightDate, formatWeekday } from './bookingNight.ts';
import { code, esc, layout, note, oneLine, paragraph, qrImage, title } from './emailLayout.ts';

const resendApiKey = Deno.env.get('RESEND_API_KEY');
const fromEmail = Deno.env.get('TICKETS_FROM_EMAIL') ?? 'tickets@bottlesupapp.com';

export function generateGuestCode(): string {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let code = 'GT-';
  for (let i = 0; i < 8; i++) {
    code += chars[Math.floor(Math.random() * chars.length)];
  }
  return code;
}

// Deliberately not a copy of sendTableBookingEmail's receipt template - a
// guest didn't pay anything, so "total paid"/cost-breakdown language would
// be misleading. This just says who invited them and where, with their own
// scannable QR (guest_code, not the booking's confirmation_code) so they can
// check in independently of the person who booked.
export async function sendGuestTicketEmail(opts: {
  toEmail: string;
  toName: string;
  hostName: string;
  venueName: string;
  tableTypeName: string;
  bookingDate: string;
  startTime: string; // raw slot start time, e.g. "01:00:00" - used to detect after-midnight slots
  timeSlotLabel: string;
  guestCode: string;
  qrDataUrl: string;
}) {
  if (!resendApiKey) {
    console.warn('RESEND_API_KEY not set - skipping guest ticket email send');
    return { sent: false, error: 'RESEND_API_KEY not set' };
  }

  const formattedDate = new Date(`${opts.bookingDate}T00:00:00Z`).toLocaleDateString('en-US', {
    weekday: 'long',
    month: 'long',
    day: 'numeric',
    timeZone: 'UTC',
  });
  const nightLine = isAfterMidnightSlot(opts.startTime)
    ? `${formatWeekday(computeNightDate(opts.bookingDate, opts.startTime))} night's event<br/>Arrival: ${esc(formattedDate)}, ${esc(opts.timeSlotLabel)}`
    : `${esc(formattedDate)}<br/>Arrival: ${esc(opts.timeSlotLabel)}`;

  const html = layout({
    heading: "You're on the guest list",
    preview: `Your own way in at ${opts.venueName}`,
    body: [
      paragraph(`Hi ${esc(opts.toName)},`),
      paragraph(`<strong>${esc(opts.hostName)}</strong> added you to their VIP table at:`),
      title(`${opts.tableTypeName} - ${opts.venueName}`),
      paragraph(nightLine, 'quiet'),
      qrImage('Guest ticket QR code'),
      code(opts.guestCode),
      note(`This is your own ticket - show this email (QR code or the code above) at the door to check in, separately from ${oneLine(opts.hostName)}.`),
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
      subject: `You're on the guest list at ${oneLine(opts.venueName)}`,
      html,
      attachments: [{ filename: 'guest-ticket-qr.png', content: qrBase64, content_id: 'qrcode' }],
    }),
  });

  if (!res.ok) {
    const body = await res.text();
    console.error('Resend send failed:', body);
    return { sent: false, error: body || `Resend request failed (${res.status})` };
  }

  return { sent: true };
}
