/** When events are over and which night they belong to. The same rules as the app and the door, so a list never says something different. */

export type DatedEvent = { start_date: string; end_date: string | null };

const HOUR = 3_600_000;

/** Over at its end, or 12 hours after it starts when it has none (the rule the door uses). A date that cannot be read counts as not over. */
export function isEventOver(event: DatedEvent, now: Date = new Date()): boolean {
  const end = event.end_date ? Date.parse(event.end_date) : Date.parse(event.start_date) + 12 * HOUR;
  return Number.isFinite(end) && end <= now.getTime();
}

/** The events still to come or on now, in the order given. */
export const notOver = <T extends DatedEvent>(events: T[], now: Date = new Date()): T[] => events.filter((e) => !isEventOver(e, now));

/** The night an instant belongs to: before 06:00 it is still the night before. */
function nightOf(at: Date): Date {
  const shifted = new Date(at.getTime() - 6 * HOUR);
  return new Date(shifted.getFullYear(), shifted.getMonth(), shifted.getDate());
}

/** A Friday, Saturday or Sunday night of the weekend that is on now or coming (Monday to Thursday looks ahead to the next Friday). */
export function isThisWeekend(startIso: string, now: Date = new Date()): boolean {
  const start = new Date(startIso);
  if (Number.isNaN(start.getTime())) return false;
  const tonight = nightOf(now);
  const day = tonight.getDay() || 7; // Monday 1 ... Sunday 7
  const friday = new Date(tonight.getFullYear(), tonight.getMonth(), tonight.getDate() - (day - 5));
  const sunday = new Date(friday.getFullYear(), friday.getMonth(), friday.getDate() + 2);
  const night = nightOf(start);
  return night >= friday && night <= sunday;
}
