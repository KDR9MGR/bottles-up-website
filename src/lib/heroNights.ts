/** What the home page's "Find your ... night" shows: the events still to come, and the words to turn through. */

export interface HeroEvent {
  category: string | null;
  ticket_tiers?: { price_cents: number; requires_access_code: boolean; sold_count: number; capacity: number }[];
}

export const tagsOf = (category: string | null): string[] => (category ?? '').split(',').map((t) => t.trim()).filter(Boolean);

/** One word per kind of night on offer, each with the first event of that kind, in the events' order. Five at most. */
export function heroWords<T extends HeroEvent>(events: T[]): { word: string; event: T }[] {
  const out: { word: string; event: T }[] = [];
  for (const event of events) {
    const word = tagsOf(event.category).find((t) => !out.some((w) => w.word.toLowerCase() === t.toLowerCase()));
    if (word) out.push({ word, event });
    if (out.length === 5) break;
  }
  return out;
}

/** "From $25", "Sold out", or nothing when there is no public price to show. */
export function fromLabel(event: HeroEvent): string {
  const tiers = event.ticket_tiers ?? [];
  if (tiers.length > 0 && tiers.every((t) => t.sold_count >= t.capacity)) return 'Sold out';
  const open = tiers.filter((t) => !t.requires_access_code && t.sold_count < t.capacity);
  if (open.length === 0) return '';
  return `From $${(Math.min(...open.map((t) => t.price_cents)) / 100).toFixed(0)}`;
}
