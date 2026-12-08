/**
 * A private venue address (migration 20261211100000). The address is never in the event row, which anyone can read: the database hands it to a
 * ticket holder from a set time, and to a BottlesUp admin. Nothing here decides who may see it.
 */

/** What `my_event_location` answers. */
export type EventPlace =
  | { private: false }
  | { private: true; hasTicket: boolean; over: boolean; showsAt: string | null; address: string | null };

const text = (v: unknown): string | null => (typeof v === 'string' && v.trim() ? v : null);
const record = (v: unknown): Record<string, unknown> => (v && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, unknown>) : {});

/** Anything unexpected reads as an ordinary event, which shows nothing extra. */
export function parseEventPlace(data: unknown): EventPlace {
  const d = record(data);
  if (d.private !== true) return { private: false };
  return { private: true, hasTicket: d.has_ticket === true, over: d.over === true, showsAt: text(d.shows_at), address: text(d.address) };
}

/** What a ticket holder reads for the address of a private event, or null when there is nothing to add. */
export function ticketPlace(place: EventPlace, format: (iso: string) => string = formatWhen): { address: string } | { note: string } | null {
  if (!place.private || place.over || !place.hasTicket) return null;
  if (place.address) return { address: place.address };
  return { note: place.showsAt ? `The address appears here from ${format(place.showsAt)}.` : 'The address appears here before the event.' };
}

const formatWhen = (iso: string) => new Date(iso).toLocaleString(undefined, { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });

export const mapsLink = (address: string) => `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(address)}`;

// ---------------------------------------------------------------------------
// The CMS form
// ---------------------------------------------------------------------------

export interface PrivateAddressForm {
  private: boolean;
  address: string;
  /** Hours before the start, or a set time. */
  mode: 'hours' | 'time';
  hours: string;
  /** The value of a datetime-local box: the admin's own clock. */
  revealAt: string;
}

export const emptyPrivateAddress: PrivateAddressForm = { private: false, address: '', mode: 'hours', hours: '24', revealAt: '' };

/** The form for what `cms_event_location` returned. */
export function privateAddressFrom(data: unknown, toLocal: (iso: string) => string): PrivateAddressForm {
  const d = record(data);
  if (d.private !== true) return emptyPrivateAddress;
  const revealAt = text(d.reveal_at);
  return {
    private: true,
    address: text(d.address) ?? '',
    mode: revealAt ? 'time' : 'hours',
    hours: typeof d.reveal_hours_before === 'number' ? String(d.reveal_hours_before) : '24',
    revealAt: revealAt ? toLocal(revealAt) : '',
  };
}

/** What is wrong, in the database's own words, or null. `venueName` and `start` are the form's. */
export function privateAddressProblem(form: PrivateAddressForm, venueName: string, venueLinked: boolean, start: string): string | null {
  if (!form.private) return null;
  if (venueLinked) return 'This event is linked to a listed venue, whose address is public. Remove the venue first.';
  const address = form.address.trim();
  if (address.length < 3 || address.length > 200) return 'Write the private address (3 to 200 characters).';
  if (venueName.toLowerCase().includes(address.toLowerCase())) return 'The venue name is shown to everyone. Take the address out of it first.';
  if (form.mode === 'hours') {
    const hours = Number(form.hours);
    if (!/^\d+$/.test(form.hours.trim()) || hours < 1 || hours > 168) return 'The address can be shown 1 to 168 hours before the start.';
  } else {
    if (!form.revealAt) return 'Choose when ticket holders see the address.';
    if (start && new Date(form.revealAt).getTime() > new Date(start).getTime()) return 'The address must be shown before the event starts.';
  }
  return null;
}

/** The arguments of `cms_set_event_location`. Only call this when [privateAddressProblem] returned null. */
export function privateAddressArgs(eventId: string, form: PrivateAddressForm) {
  if (!form.private) return { p_event: eventId, p_private: false };
  return {
    p_event: eventId,
    p_private: true,
    p_address: form.address.trim(),
    p_hours: form.mode === 'hours' ? Number(form.hours) : 24,
    p_reveal_at: form.mode === 'time' ? new Date(form.revealAt).toISOString() : null,
  };
}
