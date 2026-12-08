import { useState } from 'react';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table';
import { Textarea } from '@/components/ui/textarea';
import { useToast } from '@/hooks/use-toast';
import { CmsMoneyError, dollars, formatWhen } from '@/lib/cmsMoney';
import { TICKET_REFUND_LABELS, decideTicketRefund, type TicketRefundRow } from '@/lib/ticketRefunds';

type Answer = { row: TicketRefundRow; refunded: boolean };

/** The ticket refund requests, waiting ones first. BottlesUp answers each one; the money is returned in Stripe by hand. */
const TicketRefundRequests = ({ rows, onChanged }: { rows: TicketRefundRow[] | null; onChanged: () => void }) => {
  const { toast } = useToast();
  const [answer, setAnswer] = useState<Answer | null>(null);
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);

  const open = (row: TicketRefundRow, refunded: boolean) => {
    setNote('');
    setAnswer({ row, refunded });
  };

  const send = async () => {
    if (!answer) return;
    setBusy(true);
    try {
      await decideTicketRefund(answer.row.requestId, answer.refunded, note);
      toast({ title: answer.refunded ? 'Recorded as refunded' : 'Declined', description: `${answer.row.customerName} sees the answer in the app.` });
      setAnswer(null);
    } catch (err) {
      toast({ title: 'Not saved', description: err instanceof CmsMoneyError ? err.message : 'Try again.', variant: 'destructive' });
    } finally {
      setBusy(false);
      onChanged();
    }
  };

  if (rows === null) return <div className="text-gray-400">Loading...</div>;

  return (
    <>
      <p className="mb-4 max-w-2xl text-sm text-gray-400">
        Ticket buyers ask from the app. Nothing here moves money: return it in Stripe first, then record it here. Recording it marks the order refunded, so the ticket stops working at the door.
      </p>
      <div className="rounded-lg border border-gray-800">
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead>Buyer</TableHead><TableHead>Event</TableHead><TableHead>Paid</TableHead><TableHead>Reason</TableHead><TableHead>Status</TableHead><TableHead>Asked</TableHead><TableHead />
            </TableRow>
          </TableHeader>
          <TableBody>
            {rows.map((r) => (
              <TableRow key={r.requestId}>
                <TableCell>{r.customerName}<div className="text-xs text-gray-500">{r.customerEmail}</div></TableCell>
                <TableCell>
                  {r.eventTitle}
                  <div className="text-xs text-gray-500">{r.quantity} × {r.tierName} · {formatWhen(r.eventStart)}</div>
                </TableCell>
                <TableCell>
                  {dollars(r.amountCents)}
                  {r.paymentIntent && <div className="font-mono text-xs text-gray-500">{r.paymentIntent}</div>}
                </TableCell>
                <TableCell className="max-w-xs text-sm">
                  {r.reason}
                  {r.decisionNote && <div className="text-xs text-gray-500">Answer: {r.decisionNote}</div>}
                </TableCell>
                <TableCell>
                  <Badge variant={r.status === 'requested' ? 'secondary' : r.status === 'refunded' ? 'default' : 'outline'}>{TICKET_REFUND_LABELS[r.status]}</Badge>
                  {r.checkedInAt && <div className="mt-1 text-xs text-amber-300">Ticket already used</div>}
                  {r.status === 'requested' && r.orderStatus === 'refunded' && <div className="mt-1 text-xs text-amber-300">The order is already marked refunded</div>}
                </TableCell>
                <TableCell className="text-xs text-gray-400">{formatWhen(r.askedAt)}</TableCell>
                <TableCell className="whitespace-nowrap text-right">
                  {r.status === 'requested' && (
                    <>
                      <Button size="sm" onClick={() => open(r, true)}>Record refund</Button>
                      <Button size="sm" variant="ghost" onClick={() => open(r, false)}>Decline</Button>
                    </>
                  )}
                </TableCell>
              </TableRow>
            ))}
            {rows.length === 0 && <TableRow><TableCell colSpan={7} className="text-center text-gray-500">No ticket refund requests.</TableCell></TableRow>}
          </TableBody>
        </Table>
      </div>

      <Dialog open={answer !== null} onOpenChange={(o) => { if (!o && !busy) setAnswer(null); }}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>{answer?.refunded ? `Have you returned ${dollars(answer.row.amountCents)} in Stripe?` : 'Decline this request?'}</DialogTitle>
            <DialogDescription>
              {answer?.refunded
                ? `Only record it once the money is on its way back to ${answer.row.customerName}. The ticket stops working at the door, and this cannot be undone.`
                : `${answer?.row.customerName}'s ticket keeps working. They cannot ask again for this order.`}
            </DialogDescription>
          </DialogHeader>
          <label className="text-sm text-gray-400" htmlFor="ticket-refund-note">Note to the buyer (optional)</label>
          <Textarea id="ticket-refund-note" value={note} maxLength={500} onChange={(e) => setNote(e.target.value)} />
          <DialogFooter>
            <Button variant="outline" disabled={busy} onClick={() => setAnswer(null)}>Not now</Button>
            <Button disabled={busy} onClick={() => void send()}>{busy ? 'Saving...' : answer?.refunded ? 'Yes, record it' : 'Decline'}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
};

export default TicketRefundRequests;
