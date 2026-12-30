// When an event is over. This is the rule checkin_ticket() applies at the door, so a ticket is never sold that the door would refuse:
// past its end, or 12 hours after it starts when it has no end. The end moment itself still counts as on (the door refuses only after it).
//
// Door sales are deliberately not held to this: they are a different path.

export type DatedEvent = { start_date?: string | null; end_date?: string | null };

const HOUR_MS = 3_600_000;

/** Is this event over at [now]? A date that cannot be read counts as not over (the database only stores real ones, and always a start). */
export function isEventOver(event: DatedEvent, now: Date = new Date()): boolean {
  const end = event.end_date ? Date.parse(event.end_date) : Date.parse(event.start_date ?? '') + 12 * HOUR_MS;
  return Number.isFinite(end) && now.getTime() > end;
}
