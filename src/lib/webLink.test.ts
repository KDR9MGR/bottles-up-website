import { describe, expect, it } from 'vitest';
import { safeWebLink } from './webLink';

describe('a venue web address', () => {
  it('keeps http and https addresses', () => {
    expect(safeWebLink('https://club.example/nights')).toBe('https://club.example/nights');
    expect(safeWebLink('http://club.example')).toBe('http://club.example/');
  });

  it('adds https to a bare address', () => {
    expect(safeWebLink('  www.club.example ')).toBe('https://www.club.example/');
  });

  it.each(['', '   ', null, undefined, 'javascript:alert(1)', 'data:text/html,x', 'mailto:a@club.example', 'ask at the door', 'https://user:pw@club.example', 'localhost'])(
    'gives no link for %s',
    (typed) => expect(safeWebLink(typed)).toBeNull(),
  );
});
