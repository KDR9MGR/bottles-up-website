import { readLineup } from './eventDetails';

/** What the CMS reads and writes for an event page's own content: "Good to know", house rules, the night in order, the organizer, and the "Who's going" switch. */

export interface ItineraryLine {
  time: string;
  title: string;
}

/** The same limits the organizer's save function holds (migration 20261209100000). */
export const CONTENT_LIMITS = { lines: 10, lineLength: 200, itinerary: 20, itineraryText: 80, acts: 30, actName: 80 } as const;

export interface EventContentForm {
  lineup: string;
  goodToKnow: string;
  houseRules: string;
  itinerary: ItineraryLine[];
  organizerName: string;
  organizerBio: string;
  guestList: boolean;
}

export const emptyEventContent: EventContentForm = { lineup: '', goodToKnow: '', houseRules: '', itinerary: [], organizerName: '', organizerBio: '', guestList: false };

/** One line each; blank lines are dropped. */
export const linesFromText = (text: string): string[] =>
  text
    .split('\n')
    .map((l) => l.trim())
    .filter(Boolean);

/** Rows left completely empty are dropped; the order is the one typed (a night runs past midnight). */
export const cleanItinerary = (rows: ItineraryLine[]): ItineraryLine[] =>
  rows.map((r) => ({ time: r.time.trim(), title: r.title.trim() })).filter((r) => r.time || r.title);

const readItinerary = (value: unknown): ItineraryLine[] =>
  Array.isArray(value)
    ? value.flatMap((v) => (v && typeof v === 'object' && typeof v.time === 'string' && typeof v.title === 'string' ? [{ time: v.time, title: v.title }] : []))
    : [];

/** The form for a saved event (or an empty one). Anything the row does not have reads as empty. */
export function eventContentFrom(event: Record<string, unknown> | null): EventContentForm {
  if (!event) return emptyEventContent;
  const lines = (v: unknown) => (Array.isArray(v) ? v.filter((l): l is string => typeof l === 'string').join('\n') : '');
  return {
    lineup: readLineup(event.lineup).map((a) => a.name).join('\n'),
    goodToKnow: lines(event.good_to_know),
    houseRules: lines(event.house_rules),
    itinerary: readItinerary(event.itinerary),
    organizerName: typeof event.organizer_name === 'string' ? event.organizer_name : '',
    organizerBio: typeof event.organizer_bio === 'string' ? event.organizer_bio : '',
    guestList: event.guest_list_enabled === true,
  };
}

/** What stops this content from being saved, in a sentence, or null. */
export function eventContentProblem(form: EventContentForm): string | null {
  const acts = linesFromText(form.lineup);
  if (acts.length > CONTENT_LIMITS.acts) return `The line-up can have ${CONTENT_LIMITS.acts} names at most.`;
  if (acts.some((a) => a.length > CONTENT_LIMITS.actName)) return `Each name in the line-up must be ${CONTENT_LIMITS.actName} characters or fewer.`;
  for (const [label, text] of [
    ['Good to know', form.goodToKnow],
    ['House rules', form.houseRules],
  ] as const) {
    const lines = linesFromText(text);
    if (lines.length > CONTENT_LIMITS.lines) return `${label} can have ${CONTENT_LIMITS.lines} lines at most.`;
    if (lines.some((l) => l.length > CONTENT_LIMITS.lineLength)) return `Each line of ${label} must be ${CONTENT_LIMITS.lineLength} characters or fewer.`;
  }
  const night = cleanItinerary(form.itinerary);
  if (night.length > CONTENT_LIMITS.itinerary) return `The night can have ${CONTENT_LIMITS.itinerary} lines at most.`;
  if (night.some((r) => !/^([01]\d|2[0-3]):[0-5]\d$/.test(r.time) || !r.title)) return 'Each line of the night needs a time and what happens.';
  if (night.some((r) => r.title.length > CONTENT_LIMITS.itineraryText)) return `Each line of the night must be ${CONTENT_LIMITS.itineraryText} characters or fewer.`;
  return null;
}

/**
 * The columns to write. House rules, the night and "Who's going" are columns the database may not have yet (the website can be deployed before the migration is applied): they are
 * written only when the loaded row has them, or when something was actually put in them, so saving an event keeps working either way.
 */
export function eventContentPayload(form: EventContentForm, event: Record<string, unknown> | null) {
  const rules = linesFromText(form.houseRules);
  const night = cleanItinerary(form.itinerary);
  const has = (column: string) => !!event && column in event;
  // The line-up may hold more than names (a role, a set time). It is written only when the names were changed, so saving something else loses nothing.
  const acts = linesFromText(form.lineup);
  const before = readLineup(event?.lineup);
  const lineupChanged = acts.join('\n') !== before.map((a) => a.name).join('\n');
  const lineup = acts.map((name) => before.find((a) => a.name === name) ?? { name }).map((a) => Object.fromEntries(Object.entries(a).filter(([, v]) => v !== null)));
  return {
    ...(lineupChanged ? { lineup } : {}),
    good_to_know: linesFromText(form.goodToKnow),
    organizer_name: form.organizerName.trim() || null,
    organizer_bio: form.organizerBio.trim() || null,
    ...(has('house_rules') || rules.length > 0 ? { house_rules: rules } : {}),
    ...(has('itinerary') || night.length > 0 ? { itinerary: night } : {}),
    ...(has('guest_list_enabled') || form.guestList ? { guest_list_enabled: form.guestList } : {}),
  };
}
