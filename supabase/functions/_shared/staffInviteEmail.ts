import { button, esc, layout, note, oneLine, paragraph, rows } from './emailLayout.ts';

const resendApiKey = Deno.env.get('RESEND_API_KEY');
const fromEmail = Deno.env.get('TICKETS_FROM_EMAIL') ?? 'tickets@bottlesupapp.com';

const ROLE_LABELS: Record<string, string> = {
  door_staff: 'Door Staff',
  server: 'Server',
  cashier: 'Cashier',
  bartender: 'Bartender',
  manager: 'Manager',
};

// BottlesUp Server and Pay-at-Club system, section 1: "BottlesUp emails the
// invitation." Sign-in itself stays the existing passwordless magic-link
// flow at /staff/login (same underlying mechanism as door staff always
// used) - this email just tells the person they've been granted access and
// what they've been assigned, since a magic-link email alone carries none
// of that context.
export async function sendStaffInviteEmail(opts: {
  toEmail: string;
  toName: string | null;
  role: string;
  eventTitle: string | null;
  assignedTables: string | null;
  canRecordPayments: boolean;
  accessStartAt: string | null;
  accessEndAt: string | null;
  loginUrl: string;
}) {
  if (!resendApiKey) {
    console.warn('RESEND_API_KEY not set - skipping staff invite email send');
    return { sent: false, error: 'RESEND_API_KEY not set' };
  }

  const roleLabel = ROLE_LABELS[opts.role] ?? opts.role;
  const fmtWindow = (iso: string | null) => (iso ? new Date(iso).toLocaleString() : null);
  const accessWindow =
    opts.accessStartAt || opts.accessEndAt
      ? `${fmtWindow(opts.accessStartAt) ?? 'now'} - ${fmtWindow(opts.accessEndAt) ?? 'until removed'}`
      : null;

  const html = layout({
    heading: "You've been added to the team",
    body: [
      paragraph(`Hi ${esc(opts.toName ?? 'there')},`),
      paragraph(`BottlesUp Business has granted you access as <strong>${esc(roleLabel)}</strong>${opts.eventTitle ? ` for <strong>${esc(opts.eventTitle)}</strong>` : ''}.`),
      rows([
        { label: 'Role', value: roleLabel },
        opts.eventTitle ? { label: 'Event', value: opts.eventTitle } : null,
        opts.assignedTables ? { label: 'Assigned tables/section', value: opts.assignedTables } : null,
        accessWindow ? { label: 'Access window', value: accessWindow } : null,
        { label: 'Can record club payments', value: opts.canRecordPayments ? 'Yes' : 'No' },
      ]),
      button('Sign In', opts.loginUrl),
      note("Sign in with this email address - we'll text/email you a one-time link, no password needed."),
    ].join('\n'),
  });

  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${resendApiKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      from: fromEmail,
      to: opts.toEmail,
      subject: `You've been added to the BottlesUp Business team as ${oneLine(roleLabel)}`,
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
