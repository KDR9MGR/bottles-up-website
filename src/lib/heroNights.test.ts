import { describe, expect, it } from 'vitest';
import { fromLabel, heroWords, tagsOf } from './heroNights';

const tier = (over: Partial<{ price_cents: number; requires_access_code: boolean; sold_count: number; capacity: number }> = {}) => ({ price_cents: 2500, requires_access_code: false, sold_count: 0, capacity: 10, ...over });

describe('the home page words', () => {
  it('takes one word per kind of night, each with its event, in order', () => {
    const a = { category: 'Afro house, Late' };
    const b = { category: 'afro house' };
    const c = { category: 'Amapiano' };
    expect(heroWords([a, b, c])).toEqual([{ word: 'Afro house', event: a }, { word: 'Amapiano', event: c }]);
    expect(heroWords([{ category: null }, { category: ' , ' }])).toEqual([]);
    expect(heroWords(Array.from({ length: 9 }, (_, i) => ({ category: `Kind ${i}` })))).toHaveLength(5);
    expect(tagsOf(' a ,, b ')).toEqual(['a', 'b']);
  });

  it('says what a ticket starts at, only for tickets people can buy', () => {
    expect(fromLabel({ category: null, ticket_tiers: [tier({ price_cents: 900, requires_access_code: true }), tier()] })).toBe('From $25');
    expect(fromLabel({ category: null, ticket_tiers: [tier({ price_cents: 900, sold_count: 10 }), tier()] })).toBe('From $25');
    expect(fromLabel({ category: null, ticket_tiers: [tier({ sold_count: 10 })] })).toBe('Sold out');
    expect(fromLabel({ category: null, ticket_tiers: [tier({ requires_access_code: true })] })).toBe('');
    expect(fromLabel({ category: null })).toBe('');
  });
});
