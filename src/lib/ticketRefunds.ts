// Ticket buyers asking for their money back, for the CMS Refunds page. BottlesUp decides each one. Nothing here moves money: an admin returns it in Stripe, then records it,
// which marks the order refunded so the ticket stops working at the door. Every call goes through a database function that checks the caller is a BottlesUp admin.
import { supabase } from '@/lib/supabase';
import { CmsMoneyError, plainMessage } from '@/lib/cmsMoney';

export type TicketRefundStatus = 'requested' | 'refunded' | 'declined';

export const TICKET_REFUND_LABELS: Record<TicketRefundStatus, string> = { requested: 'Waiting', refunded: 'Refunded', declined: 'Declined' };

export interface TicketRefundRow {
  requestId: string;
  status: TicketRefundStatus;
  reason: string;
  decisionNote: string | null;
  askedAt: string;
  orderStatus: string;
  customerName: string;
  customerEmail: string;
  quantity: number;
  amountCents: number;
  ticketCode: string | null;
  checkedInAt: string | null;
  paymentIntent: string | null;
  eventTitle: string;
  eventStart: string | null;
  tierName: string;
}

// In no generated type yet, so the client is used loosely, as cmsMoney does.
const db = supabase as unknown as {
  rpc: (fn: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { code?: string | null; message?: string | null } | null }>;
};

async function rpc(fn: string, params?: Record<string, unknown>): Promise<unknown> {
  const { data, error } = await db.rpc(fn, params);
  if (error) throw new CmsMoneyError(plainMessage(error));
  return data;
}

const text = (v: unknown): string | null => (typeof v === 'string' && v.trim() ? v : null);

export async function fetchTicketRefundRequests(): Promise<TicketRefundRow[]> {
  const data = await rpc('cms_ticket_refund_requests');
  return (Array.isArray(data) ? (data as Record<string, unknown>[]) : []).map((r) => ({
    requestId: String(r.request_id),
    status: r.status === 'refunded' || r.status === 'declined' ? r.status : 'requested',
    reason: String(r.reason ?? ''),
    decisionNote: text(r.decision_note),
    askedAt: String(r.asked_at),
    orderStatus: String(r.order_status ?? ''),
    customerName: String(r.customer_name ?? ''),
    customerEmail: String(r.customer_email ?? ''),
    quantity: Number(r.quantity ?? 0),
    amountCents: Number(r.amount_cents ?? 0),
    ticketCode: text(r.ticket_code),
    checkedInAt: text(r.checked_in_at),
    paymentIntent: text(r.payment_intent),
    eventTitle: String(r.event_title ?? ''),
    eventStart: text(r.event_start),
    tierName: String(r.tier_name ?? ''),
  }));
}

export async function decideTicketRefund(requestId: string, refunded: boolean, note: string): Promise<void> {
  await rpc('cms_decide_ticket_refund', { p_request: requestId, p_refunded: refunded, p_note: note.trim() || null });
}
