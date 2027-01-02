import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { CONTENT_LIMITS, cleanItinerary, emptyEventContent, eventContentFrom, eventContentPayload, eventContentProblem, linesFromText } from './eventContent';

const form = { ...emptyEventContent, goodToKnow: ' Coat check \n\nCash bar', houseRules: '19+ only', itinerary: [{ time: '22:00', title: ' Doors ' }, { time: '', title: '' }, { time: '00:30', title: 'Last entry' }] };

describe('event content in the CMS', () => {
  it('keeps one line each and drops blank ones', () => {
    expect(linesFromText(' a \r\n\n b ')).toEqual(['a', 'b']);
  });

  it('keeps the night in the order typed and drops empty rows', () => {
    expect(cleanItinerary(form.itinerary)).toEqual([{ time: '22:00', title: 'Doors' }, { time: '00:30', title: 'Last entry' }]);
  });

  it('reads a saved event, and anything missing or odd as empty', () => {
    const read = eventContentFrom({ good_to_know: ['a', 'b', 3], house_rules: null, itinerary: [{ time: '22:00', title: 'Doors' }, 'x', { time: 1 }], organizer_name: 'Neon', guest_list_enabled: true });
    expect(read).toEqual({ lineup: '', goodToKnow: 'a\nb', houseRules: '', itinerary: [{ time: '22:00', title: 'Doors' }], organizerName: 'Neon', organizerBio: '', guestList: true });
    expect(eventContentFrom(null)).toEqual(emptyEventContent);
  });

  it('says what stops a save', () => {
    expect(eventContentProblem(form)).toBeNull();
    expect(eventContentProblem({ ...form, houseRules: Array(11).fill('x').join('\n') })).toBe('House rules can have 10 lines at most.');
    expect(eventContentProblem({ ...form, goodToKnow: 'x'.repeat(201) })).toBe('Each line of Good to know must be 200 characters or fewer.');
    expect(eventContentProblem({ ...form, itinerary: [{ time: '22:00', title: '' }] })).toBe('Each line of the night needs a time and what happens.');
    expect(eventContentProblem({ ...form, itinerary: [{ time: '25:00', title: 'x' }] })).toBe('Each line of the night needs a time and what happens.');
    expect(eventContentProblem({ ...form, itinerary: [{ time: '22:00', title: 'x'.repeat(81) }] })).toBe('Each line of the night must be 80 characters or fewer.');
    expect(eventContentProblem({ ...form, itinerary: Array(21).fill({ time: '22:00', title: 'x' }) })).toBe('The night can have 20 lines at most.');
  });

  it('a database without the new columns is never sent them for an event that has nothing in them', () => {
    const payload = eventContentPayload({ ...emptyEventContent, goodToKnow: 'a' }, { id: 'e1', title: 'old row' });
    expect(Object.keys(payload).sort()).toEqual(['good_to_know', 'organizer_bio', 'organizer_name']);
    expect(Object.keys(eventContentPayload(emptyEventContent, null)).sort()).toEqual(['good_to_know', 'organizer_bio', 'organizer_name']);
  });

  it('sends what was filled in, and clears what a row already has', () => {
    expect(eventContentPayload({ ...form, guestList: true }, null)).toMatchObject({
      good_to_know: ['Coat check', 'Cash bar'],
      house_rules: ['19+ only'],
      itinerary: [{ time: '22:00', title: 'Doors' }, { time: '00:30', title: 'Last entry' }],
      guest_list_enabled: true,
      organizer_name: null,
    });
    expect(eventContentPayload(emptyEventContent, { house_rules: ['x'], itinerary: [], guest_list_enabled: true })).toMatchObject({ house_rules: [], itinerary: [], guest_list_enabled: false });
  });

  it('holds the same limits as the organizer function in the database', () => {
    const sql = readFileSync(join(__dirname, '..', '..', 'supabase', 'migrations', '20261209100000_event_content_guest_list.sql'), 'utf8');
    expect(sql).toContain(`'good_to_know', 'good to know', ${CONTENT_LIMITS.lines}, ${CONTENT_LIMITS.lineLength})`);
    expect(sql).toContain(`'house_rules', 'house rules', ${CONTENT_LIMITS.lines}, ${CONTENT_LIMITS.lineLength})`);
    expect(sql).toContain(`jsonb_array_length(v) > ${CONTENT_LIMITS.itinerary}`);
    expect(sql).toContain(`'itinerary text', ${CONTENT_LIMITS.itineraryText}, true`);
  });
});

describe('the line-up', () => {
  it('is read as names, and written only when the names change', () => {
    const row = { lineup: ['DJ A', { name: 'DJ B', role: 'Resident', time: '00:30' }] };
    const loaded = eventContentFrom(row);
    expect(loaded.lineup).toBe('DJ A\nDJ B');
    expect(eventContentPayload(loaded, row)).not.toHaveProperty('lineup');
    expect(eventContentPayload({ ...loaded, lineup: 'DJ B\n\n DJ C ' }, row).lineup).toEqual([{ name: 'DJ B', role: 'Resident', time: '00:30' }, { name: 'DJ C' }]);
    expect(eventContentPayload({ ...loaded, lineup: '' }, row).lineup).toEqual([]);
    expect(eventContentPayload(emptyEventContent, null)).not.toHaveProperty('lineup');
  });

  it('has a limit', () => {
    expect(eventContentProblem({ ...emptyEventContent, lineup: Array(31).fill('DJ').join('\n') })).toBe('The line-up can have 30 names at most.');
    expect(eventContentProblem({ ...emptyEventContent, lineup: 'x'.repeat(81) })).toBe('Each name in the line-up must be 80 characters or fewer.');
  });
});
