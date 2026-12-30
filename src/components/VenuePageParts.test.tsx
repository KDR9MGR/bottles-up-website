import { describe, expect, it } from 'vitest';
import { renderToString } from 'react-dom/server';
import { MemoryRouter } from 'react-router-dom';
import VenueEvents, { type VenueEvent } from './VenueEvents';
import VenueGoodToKnow from './VenueGoodToKnow';

const event: VenueEvent = { id: 'e1', slug: null, title: 'Rooftop Party', cover_image_url: null, start_date: '2031-10-24T22:00:00Z', end_date: null };

describe('events on a venue page', () => {
  const render = (events: VenueEvent[]) => renderToString(<MemoryRouter><VenueEvents venueName="The Roof" events={events} /></MemoryRouter>);

  it('lists them with a link to each', () => {
    const html = render([event, { ...event, id: 'e2', slug: 'late-set', title: 'Late Set' }]);
    expect(html).toContain('href="/events/e1"');
    expect(html).toContain('href="/events/late-set"');
    expect(html).toContain('Rooftop Party');
  });

  it('shows nothing when nothing is coming up', () => {
    expect(render([])).toBe('');
  });
});

describe('good to know', () => {
  const render = (over: Partial<Parameters<typeof VenueGoodToKnow>[0]> = {}) =>
    renderToString(<VenueGoodToKnow hours={null} dressCode={null} phone={null} website={null} {...over} />);

  it('shows only what the venue filled in', () => {
    expect(render()).toBe('');
    expect(render({ hours: '  ', website: 'javascript:alert(1)' })).toBe('');
    const html = render({ hours: 'Thu to Sun, 10 PM to 3 AM', dressCode: 'Smart casual' });
    expect(html).toContain('Thu to Sun');
    expect(html).toContain('Smart casual');
    expect(html).not.toContain('tel:');
  });

  it('makes the phone dialable and the website a safe link', () => {
    const html = render({ phone: '(416) 555-0100', website: 'www.theroof.example' });
    expect(html).toContain('href="tel:4165550100"');
    expect(html).toContain('href="https://www.theroof.example/"');
    expect(html).toContain('rel="noopener noreferrer"');
  });
});
