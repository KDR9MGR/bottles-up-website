/**
 * What an event page shows beyond the basics: the line-up, "Good to know", house rules, the night in order and who presents it. The same columns the
 * customer app reads (`site_events`), read tolerantly: a row without a column, or with something odd in it, simply shows less.
 */

export interface Act {
  name: string;
  role: string | null;
  time: string | null;
}

export interface NightLine {
  time: string;
  title: string;
}

export interface EventDetails {
  lineup: Act[];
  goodToKnow: string[];
  houseRules: string[];
  night: NightLine[];
  organizer: { name: string; bio: string | null; verified: boolean; avatarUrl: string | null } | null;
}

const text = (v: unknown): string | null => (typeof v === 'string' && v.trim() !== '' ? v.trim() : null);
const texts = (v: unknown): string[] => (Array.isArray(v) ? v.flatMap((x) => text(x) ?? []) : []);
const object = (v: unknown): Record<string, unknown> | null => (typeof v === 'object' && v !== null && !Array.isArray(v) ? (v as Record<string, unknown>) : null);

/** The acts, in the order given. An act is a name, or a name with a role and a set time. */
export function readLineup(value: unknown): Act[] {
  if (!Array.isArray(value)) return [];
  return value.flatMap((v): Act[] => {
    const asName = text(v);
    if (asName) return [{ name: asName, role: null, time: null }];
    const o = object(v);
    const name = text(o?.name);
    return name ? [{ name, role: text(o?.role), time: text(o?.time) }] : [];
  });
}

export function eventDetails(row: object): EventDetails {
  const r = row as Record<string, unknown>;
  const organizer = text(r.organizer_name);
  const avatar = text(r.organizer_avatar_url);
  return {
    lineup: readLineup(r.lineup),
    goodToKnow: texts(r.good_to_know),
    houseRules: texts(r.house_rules),
    // The order is the organizer's: a night runs past midnight, so it is not sorted by the clock.
    night: Array.isArray(r.itinerary)
      ? r.itinerary.flatMap((v): NightLine[] => {
        const o = object(v);
        const time = text(o?.time);
        const title = text(o?.title);
        return time && title ? [{ time, title }] : [];
      })
      : [],
    organizer: organizer
      ? { name: organizer, bio: text(r.organizer_bio), verified: r.organizer_verified === true, avatarUrl: avatar?.startsWith('https://') ? avatar : null }
      : null,
  };
}

/** "22:00" as a clock time people read ("10:00 PM" where the browser uses that). Anything else is shown as it is. */
export function clockLabel(time: string, locale?: string): string {
  const m = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(time);
  if (!m) return time;
  return new Date(2000, 0, 1, Number(m[1]), Number(m[2])).toLocaleTimeString(locale, { hour: 'numeric', minute: '2-digit' });
}
