import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

// The files search engines read must name the real site. They once pointed at an address that does not exist (bottlesup.to), so crawlers were sent nowhere.
const SITE = 'https://www.bottlesupapp.com';
const read = (name: string) => readFileSync(new URL(`../../${name}`, import.meta.url), 'utf8');

describe('robots.txt', () => {
  it('names the sitemap on the real site', () => {
    expect(read('public/robots.txt')).toContain(`Sitemap: ${SITE}/sitemap.xml`);
  });

  it('names no other address', () => {
    const addresses = read('public/robots.txt').match(/https?:\/\/[^\s]+/g) ?? [];
    for (const a of addresses) expect(a.startsWith(`${SITE}/`)).toBe(true);
  });
});

describe('sitemap.xml', () => {
  const locations = [...read('public/sitemap.xml').matchAll(/<loc>([^<]+)<\/loc>/g)].map((m) => m[1]);
  const routes = new Set([...read('src/App.tsx').matchAll(/<Route path="([^"]+)"/g)].map((m) => m[1]));

  it('lists pages', () => {
    expect(locations.length).toBeGreaterThan(0);
  });

  it('lists only addresses on the real site, each once, with no #fragment (a crawler ignores it)', () => {
    for (const loc of locations) {
      expect(loc.startsWith(`${SITE}/`)).toBe(true);
      expect(loc).not.toContain('#');
    }
    expect(new Set(locations).size).toBe(locations.length);
  });

  it('lists only pages the site has', () => {
    for (const loc of locations) {
      const path = loc.slice(SITE.length);
      expect(routes.has(path), `${path} is not a route in App.tsx`).toBe(true);
    }
  });
});
