import { code, esc, layout, note, paragraph } from './emailLayout.ts';

const resendApiKey = Deno.env.get('RESEND_API_KEY');
const fromEmail = Deno.env.get('TICKETS_FROM_EMAIL') ?? 'tickets@bottlesupapp.com';

export function generateOtpCode(): string {
  return Math.floor(100000 + Math.random() * 900000).toString();
}

export async function sendOtpEmail(opts: {
  toEmail: string;
  toName: string;
  eventTitle: string;
  code: string;
}) {
  if (!resendApiKey) {
    console.warn('RESEND_API_KEY not set - skipping OTP email send');
    return { sent: false, error: 'RESEND_API_KEY not set' };
  }

  const html = layout({
    heading: 'Your BottlesUp entry code',
    body: [
      paragraph(`Hi ${esc(opts.toName)},`),
      paragraph('Show this code to door staff to enter:'),
      code(opts.code, true),
      note('Expires in 5 minutes'),
      note(opts.eventTitle),
      note("Didn't request this? Someone may be trying to use your ticket - sign in to your BottlesUp account to check your bookings."),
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
      subject: 'Your BottlesUp Entry Code',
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
