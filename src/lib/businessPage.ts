/**
 * The words of the For Business page. The CMS can replace any of them (Content > For Business page); what is left empty there
 * keeps the wording below. Lists are typed one item per line, their parts separated by "|".
 */

export interface BusinessPageText {
  headline?: string;
  intro?: string;
  steps?: string;
  flow?: string;
  roles?: string;
}

export const BUSINESS_DEFAULTS = {
  headline: 'Bookings, the door, bottles and payments.',
  intro: 'Guests find you on this website and in the BottlesUp app. Your team works the night in BottlesUp Business. It is the same booking, seen from both sides.',
  steps: [
    ['Sign up', 'Choose venue owner or event organizer and create your login.'],
    ['Set up your venue', 'Tables, bottle menu, arrival times, and payment and refund rules.'],
    ['BottlesUp checks it', 'We verify the business, then your booking link goes live.'],
    ['Invite your team', 'Managers, door staff and servers join by link.'],
  ],
  flow: [
    ['Guest books', 'On this website or in the BottlesUp app: table, time, party and deposit.'],
    ['Venue sees it', 'It lands on your bookings, with the guest count and the bottles.'],
    ['Door admits', 'Door staff scan the QR code and the guest is marked in.'],
    ['Table is served', 'Servers deliver bottles and record payments, and the guest sees each step.'],
  ],
  roles: [
    ['Owner', 'Venues, setup, payouts and reports.', 'Starts here'],
    ['Manager', 'Tonight, tables, orders and the team.', 'Invited by the owner'],
    ['Door', 'Scan tickets and admit groups.', 'Invited by link'],
    ['Server', 'My tables, bottle orders and payments.', 'Invited by link'],
  ],
};

const rows = (text: string | undefined) => (text ?? '').split('\n').map((l) => l.trim()).filter(Boolean);
const cells = (line: string) => line.split('|').map((c) => c.trim());
const complete = (parts: number) => (c: string[]) => c.length === parts && c.every(Boolean);

/** The lines that have exactly `parts` filled parts. */
export const parseLines = (text: string | undefined, parts: number): string[][] => rows(text).map(cells).filter(complete(parts));

/** How many typed lines would not be shown, so the editor can say so. */
export const badLines = (text: string | undefined, parts: number): number => rows(text).length - parseLines(text, parts).length;

export const asLines = (items: string[][]): string => items.map((i) => i.join(' | ')).join('\n');

const word = (v: unknown): string | undefined => (typeof v === 'string' && v.trim() ? v.trim() : undefined);

/** What the page shows, from whatever is stored. */
export function businessPage(stored: unknown) {
  const s = (stored && typeof stored === 'object' ? stored : {}) as Record<string, unknown>;
  const list = (key: 'steps' | 'flow' | 'roles', parts: number) => {
    const typed = parseLines(word(s[key]), parts);
    return typed.length > 0 ? typed : BUSINESS_DEFAULTS[key];
  };
  return {
    headline: word(s.headline) ?? BUSINESS_DEFAULTS.headline,
    intro: word(s.intro) ?? BUSINESS_DEFAULTS.intro,
    steps: list('steps', 2),
    flow: list('flow', 2),
    roles: list('roles', 3),
  };
}
