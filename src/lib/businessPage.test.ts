import { describe, expect, it } from 'vitest';
import { asLines, badLines, BUSINESS_DEFAULTS, businessPage, parseLines } from './businessPage';

describe('For Business page text', () => {
  it('keeps the page wording when nothing is stored', () => {
    for (const stored of [null, undefined, {}, 'text', { headline: '   ', steps: '' }]) {
      expect(businessPage(stored)).toEqual(BUSINESS_DEFAULTS);
    }
  });

  it('replaces only what was typed', () => {
    const page = businessPage({ headline: ' Run the night ', steps: 'One | First thing\n\nTwo|Second thing' });
    expect(page.headline).toBe('Run the night');
    expect(page.steps).toEqual([['One', 'First thing'], ['Two', 'Second thing']]);
    expect(page.intro).toBe(BUSINESS_DEFAULTS.intro);
    expect(page.flow).toEqual(BUSINESS_DEFAULTS.flow);
  });

  it('leaves out lines that are not complete, and counts them', () => {
    const typed = 'Owner | Everything | Starts here\nManager | Tables\n | | \nDoor | Scan | Invited | extra';
    expect(parseLines(typed, 3)).toEqual([['Owner', 'Everything', 'Starts here']]);
    expect(badLines(typed, 3)).toBe(3);
    expect(businessPage({ roles: 'nothing usable' }).roles).toEqual(BUSINESS_DEFAULTS.roles);
  });

  it('writes the defaults the way they are typed', () => {
    expect(parseLines(asLines(BUSINESS_DEFAULTS.roles), 3)).toEqual(BUSINESS_DEFAULTS.roles);
  });
});
