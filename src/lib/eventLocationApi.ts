import { supabase } from '@/lib/supabase';
import { parseEventPlace, ticketPlace } from '@/lib/eventLocation';

// The functions of migration 20261211100000 are not in the hand-written database types.
const db = supabase as unknown as { rpc: (fn: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { message: string } | null }> };

/** What to add to a ticket for each event: a private address or when it appears. Any failure adds nothing. */
export async function ticketPlaces(eventIds: Array<string | null>) {
  const ids = [...new Set(eventIds.filter((id): id is string => !!id))];
  return new Map(
    await Promise.all(
      ids.map(async (id) => {
        const { data, error } = await db.rpc('my_event_location', { p_event: id });
        return [id, (error ? null : ticketPlace(parseEventPlace(data))) ?? undefined] as const;
      }),
    ),
  );
}

/** A BottlesUp admin's view of one event's private address (null for an event not saved yet). */
export const loadPrivateAddress = (eventId: string | null) => db.rpc('cms_event_location', { p_event: eventId });

export async function savePrivateAddress(args: Record<string, unknown>) {
  const { error } = await db.rpc('cms_set_event_location', args);
  if (error) throw new Error(error.message);
}

/** Whether the event row says its address is private. */
export const isPrivateLocation = (event: object | null | undefined) => (event as { is_private_location?: unknown } | null | undefined)?.is_private_location === true;
