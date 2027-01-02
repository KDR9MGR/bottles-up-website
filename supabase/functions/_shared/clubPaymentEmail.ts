import { button, esc, layout, note, oneLine, paragraph, rows } from './emailLayout.ts';

const resendApiKey = Deno.env.get('RESEND_API_KEY');
const fromEmail = Deno.env.get('TICKETS_FROM_EMAIL') ?? 'tickets@bottlesupapp.com';

const methodLabel: Record<string, string> = {
  cash: 'Cash',
  debit: 'Debit',
  credit: 'Credit',
  split: 'Split payment',
};

// Sent right after staff records a club payment (section 5) - asks the payer
// to confirm the recorded details or report an issue (section 6). Never
// implies the payment is already confirmed; that only happens if they act.
export async function sendClubPaymentConfirmationEmail(opts: {
  toEmail: string;
  toName: string;
  venueName: string;
  tableTypeName: string;
  confirmationCode: string;
  billedAmountCents: number;
  amountPaidCents: number;
  paymentMethod: string;
  currency: string;
  confirmUrl: string;
}) {
  if (!resendApiKey) {
    console.warn('RESEND_API_KEY not set - skipping club payment confirmation email send');
    return { sent: false, error: 'RESEND_API_KEY not set' };
  }

  const money = (cents: number) => `$${(cents / 100).toFixed(2)} ${opts.currency.toUpperCase()}`;

  const html = layout({
    heading: 'Please confirm your payment',
    body: [
      paragraph(`Hi ${esc(opts.toName)},`),
      paragraph(`The venue recorded a payment for your reservation at <strong>${esc(`${opts.tableTypeName} - ${opts.venueName}`)}</strong> (confirmation <strong>${esc(opts.confirmationCode)}</strong>):`),
      rows([
        { label: 'Billed amount', value: money(opts.billedAmountCents) },
        { label: 'Amount paid', value: money(opts.amountPaidCents) },
        { label: 'Payment method', value: methodLabel[opts.paymentMethod] ?? opts.paymentMethod },
      ]),
      paragraph("Please confirm this looks right, or let us know if something's off."),
      button('Review This Payment', opts.confirmUrl),
      note("If you didn't expect this email, you can ignore it - it doesn't charge you anything."),
    ].join('\n'),
  });

  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${resendApiKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      from: fromEmail,
      to: opts.toEmail,
      subject: `Please confirm your payment at ${oneLine(opts.venueName)}`,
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

// "then notify the manager" - there's no per-venue manager contact in the
// schema yet, so this goes to the platform's own general contact address
// (site_content.contact_email) rather than inventing one.
export async function sendClubPaymentDisputeNotificationEmail(opts: {
  toEmail: string;
  venueName: string;
  tableTypeName: string;
  confirmationCode: string;
  customerName: string;
  customerEmail: string;
  billedAmountCents: number;
  amountPaidCents: number;
  paymentMethod: string;
  currency: string;
  disputeReason: string;
  hasEvidence: boolean;
}) {
  if (!resendApiKey) {
    console.warn('RESEND_API_KEY not set - skipping club payment dispute notification email send');
    return { sent: false, error: 'RESEND_API_KEY not set' };
  }

  const money = (cents: number) => `$${(cents / 100).toFixed(2)} ${opts.currency.toUpperCase()}`;

  const html = layout({
    heading: 'Payment disputed',
    tone: 'alert',
    body: [
      paragraph(`<strong>${esc(opts.customerName)}</strong> (${esc(opts.customerEmail)}) reported an issue with a club payment recorded at <strong>${esc(`${opts.tableTypeName} - ${opts.venueName}`)}</strong> (confirmation <strong>${esc(opts.confirmationCode)}</strong>).`),
      rows([
        { label: 'Billed amount', value: money(opts.billedAmountCents) },
        { label: 'Amount paid', value: money(opts.amountPaidCents) },
        { label: 'Payment method', value: methodLabel[opts.paymentMethod] ?? opts.paymentMethod },
      ]),
      paragraph(`<strong>Reason given:</strong> ${esc(opts.disputeReason)}`, 'alert'),
      opts.hasEvidence ? note('The customer also attached a photo - view it in the CMS booking detail.') : '',
    ].join('\n'),
  });

  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${resendApiKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      from: fromEmail,
      to: opts.toEmail,
      subject: `Payment disputed at ${oneLine(opts.venueName)} - ${oneLine(opts.confirmationCode)}`,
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
