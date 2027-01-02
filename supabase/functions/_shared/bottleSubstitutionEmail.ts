import { button, esc, layout, note, oneLine, paragraph } from './emailLayout.ts';

const resendApiKey = Deno.env.get('RESEND_API_KEY');
const fromEmail = Deno.env.get('TICKETS_FROM_EMAIL') ?? 'tickets@bottlesupapp.com';

const money = (cents: number, currency: string) => `$${(cents / 100).toFixed(2)} ${currency.toUpperCase()}`;

// Bottle Payment Options section 9: "Unavailable bottles - Offer a
// replacement or removal, obtain customer approval for changes." Sent the
// moment staff flags an ordered bottle unavailable, before anything on the
// order actually changes - the change only takes effect once the customer
// approves via respond-bottle-substitution.
export async function sendBottleSubstitutionRequestEmail(opts: {
  toEmail: string;
  toName: string;
  venueName: string;
  originalBottleName: string;
  originalSize: string | null;
  quantity: number;
  reason: string;
  replacementBottleName: string | null;
  replacementSize: string | null;
  priceDiffCents: number;
  currency: string;
  confirmUrl: string;
}) {
  if (!resendApiKey) {
    console.warn('RESEND_API_KEY not set - skipping bottle substitution request email send');
    return { sent: false, error: 'RESEND_API_KEY not set' };
  }

  const originalLabel = `${opts.originalBottleName}${opts.originalSize ? ` (${opts.originalSize})` : ''} × ${opts.quantity}`;
  const proposalHtml = opts.replacementBottleName
    ? paragraph(`The venue would like to replace it with <strong>${esc(`${opts.replacementBottleName}${opts.replacementSize ? ` (${opts.replacementSize})` : ''}`)}</strong>.`) +
      (opts.priceDiffCents === 0
        ? note('No price difference.')
        : paragraph(
          opts.priceDiffCents > 0 ? `This adds ${money(opts.priceDiffCents, opts.currency)} to your order.` : `This reduces your order by ${money(-opts.priceDiffCents, opts.currency)}.`,
          opts.priceDiffCents > 0 ? 'accent' : 'good',
        ))
    : paragraph(`The venue would like to remove it from your order${opts.priceDiffCents < 0 ? ` and refund ${money(-opts.priceDiffCents, opts.currency)}` : ''}.`);

  const html = layout({
    heading: 'One of your bottles is unavailable',
    body: [
      paragraph(`Hi ${esc(opts.toName)},`),
      paragraph(`<strong>${esc(opts.venueName)}</strong> let us know that <strong>${esc(originalLabel)}</strong> is no longer available. Reason given: ${esc(opts.reason)}`),
      proposalHtml,
      paragraph('Nothing changes on your order until you approve it.'),
      button('Review This Change', opts.confirmUrl),
    ].join('\n'),
  });

  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${resendApiKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      from: fromEmail,
      to: opts.toEmail,
      subject: `Action needed: a bottle at ${oneLine(opts.venueName)} is unavailable`,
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
