import { beforeEach, describe, expect, it, vi } from 'vitest';

const rpc = vi.fn();
vi.mock('@/lib/supabase', () => ({ supabase: { rpc: (...args: unknown[]) => rpc(...args) } }));

import { CmsMoneyError } from '@/lib/cmsMoney';
import { decideTicketRefund, fetchTicketRefundRequests } from '@/lib/ticketRefunds';

// Ticket refund requests in the CMS. What matters: the database's rows are read as they are, an answer goes to the one function that checks the admin, and a refusal is said in words.
describe('ticket refund requests', () => {
  beforeEach(() => rpc.mockReset());

  it('reads a row', async () => {
    rpc.mockResolvedValue({
      data: [{ request_id: 'r1', status: 'requested', reason: 'ill', decision_note: null, asked_at: '2026-12-08T10:00:00Z', order_status: 'paid', customer_name: 'Ann', customer_email: 'ann@x.example',
        quantity: 2, amount_cents: 4000, ticket_code: 'BU-1', checked_in_at: null, payment_intent: 'pi_1', event_title: 'Neon', event_start: '2026-12-20T22:00:00Z', tier_name: 'General' }],
      error: null,
    });
    const [row] = await fetchTicketRefundRequests();
    expect(rpc).toHaveBeenCalledWith('cms_ticket_refund_requests', undefined);
    expect(row).toMatchObject({ requestId: 'r1', status: 'requested', amountCents: 4000, quantity: 2, paymentIntent: 'pi_1', decisionNote: null, checkedInAt: null, tierName: 'General' });
  });

  it('is empty when the database sends nothing', async () => {
    rpc.mockResolvedValue({ data: null, error: null });
    expect(await fetchTicketRefundRequests()).toEqual([]);
  });

  it('records an answer, with no note as nothing', async () => {
    rpc.mockResolvedValue({ data: null, error: null });
    await decideTicketRefund('r1', true, '   ');
    expect(rpc).toHaveBeenLastCalledWith('cms_decide_ticket_refund', { p_request: 'r1', p_refunded: true, p_note: null });
    await decideTicketRefund('r1', false, ' past the date ');
    expect(rpc).toHaveBeenLastCalledWith('cms_decide_ticket_refund', { p_request: 'r1', p_refunded: false, p_note: 'past the date' });
  });

  it("says the database's own sentence when it refuses", async () => {
    rpc.mockResolvedValue({ data: null, error: { code: 'P0001', message: 'That request was already answered.' } });
    await expect(decideTicketRefund('r1', true, '')).rejects.toThrow('That request was already answered.');
    await expect(decideTicketRefund('r1', true, '')).rejects.toBeInstanceOf(CmsMoneyError);
  });
});
