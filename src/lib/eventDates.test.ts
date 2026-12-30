import { describe, expect, it } from 'vitest';
import { isEventOver, isThisWeekend, notOver } from './eventDates';

// Local times (no zone), so the results do not depend on where the test runs.
const at = (s: string) => new Date(s);
const ev = (start: string, end: string | null = null) => ({ start_date: start, end_date: end });

describe('whether an event is over', () => {
  it('ends at its end date', () => {
    const e = ev('2031-10-24T22:00', '2031-10-25T03:00');
    expect(isEventOver(e, at('2031-10-25T02:59'))).toBe(false);
    expect(isEventOver(e, at('2031-10-25T03:00'))).toBe(true);
  });

  it('with no end date lasts 12 hours', () => {
    const e = ev('2031-10-24T22:00');
    expect(isEventOver(e, at('2031-10-25T09:59'))).toBe(false);
    expect(isEventOver(e, at('2031-10-25T10:00'))).toBe(true);
  });

  it('an unreadable date keeps the event rather than hiding it', () => {
    expect(isEventOver(ev('soon'), at('2031-10-24T12:00'))).toBe(false);
  });

  it('drops only the finished ones, keeping the order', () => {
    const list = [ev('2031-10-01T22:00'), ev('2031-10-24T22:00'), ev('2031-11-01T22:00')];
    expect(notOver(list, at('2031-10-20T12:00'))).toEqual([list[1], list[2]]);
  });
});

describe('this weekend', () => {
  // 24 October 2031 is a Friday.
  it.each(['2031-10-20T12:00', '2031-10-23T23:00', '2031-10-24T12:00', '2031-10-26T20:00'])('seen from %s it is Friday 24 to Sunday 26', (now) => {
    expect(isThisWeekend('2031-10-24T22:00', at(now))).toBe(true);
    expect(isThisWeekend('2031-10-26T21:00', at(now))).toBe(true);
    expect(isThisWeekend('2031-10-23T22:00', at(now))).toBe(false);
    expect(isThisWeekend('2031-10-31T22:00', at(now))).toBe(false);
  });

  it('a start after midnight belongs to the night before', () => {
    expect(isThisWeekend('2031-10-27T01:00', at('2031-10-24T12:00'))).toBe(true); // Sunday night
    expect(isThisWeekend('2031-10-24T01:00', at('2031-10-24T12:00'))).toBe(false); // still Thursday night
  });

  it('is false for a date that cannot be read', () => {
    expect(isThisWeekend('soon', at('2031-10-24T12:00'))).toBe(false);
  });
});
