import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { clockLabel, eventDetails } from '@/lib/eventDetails';
import EventDetailsSections from './EventDetailsSections';

const html = (row: object) => renderToStaticMarkup(<EventDetailsSections details={eventDetails(row)} />);

describe('the event page parts an organizer fills in', () => {
  it('shows every part that has something in it', () => {
    const out = html({
      lineup: ['DJ Big Dee', { name: 'Amara Vale', role: 'Resident', time: '00:30' }],
      good_to_know: ['Coat check'],
      house_rules: ['19+ only'],
      itinerary: [{ time: '22:00', title: 'Doors open' }, { time: '00:00', title: 'Countdown' }],
      organizer_name: 'Neon Nights',
      organizer_bio: 'We throw parties.',
      organizer_verified: true,
    });
    for (const s of ['Line-up', 'DJ Big Dee', 'Amara Vale', 'Resident', 'Your night', 'Doors open', 'Good to know', 'Coat check', 'House rules', '19+ only', 'Presented by', 'Neon Nights', 'Verified organizer']) {
      expect(out).toContain(s);
    }
    // The organizer's order is kept, even past midnight.
    expect(out.indexOf('Doors open')).toBeLessThan(out.indexOf('Countdown'));
  });

  it('shows nothing at all for an event with none of it, or a row from before these columns', () => {
    expect(html({})).toBe('');
    expect(html({ lineup: [], good_to_know: [], house_rules: null, itinerary: 'x', organizer_name: '  ' })).toBe('');
  });

  it('leaves out entries it cannot read, and never shows an insecure picture', () => {
    const d = eventDetails({ lineup: [{ role: 'no name' }, 3, null, ' '], itinerary: [{ time: '22:00' }, null], organizer_name: 'N', organizer_avatar_url: 'http://x/a.png' });
    expect(d.lineup).toEqual([]);
    expect(d.night).toEqual([]);
    expect(d.organizer?.avatarUrl).toBeNull();
  });

  it('reads a clock time, and leaves other text alone', () => {
    expect(clockLabel('22:00', 'en-CA')).toMatch(/10:00/);
    expect(clockLabel('late', 'en-CA')).toBe('late');
  });
});
