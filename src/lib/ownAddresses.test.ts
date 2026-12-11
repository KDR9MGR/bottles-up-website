import { readdirSync, readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

// bottlesup.com is somebody else's domain (registered in 1998, with its own mail host); BottlesUp's is bottlesupapp.com. The Privacy Policy once told people to send privacy and
// data-protection requests to addresses on the other one, so nothing in the site's source may name an address there.
const root = new URL('../', import.meta.url);

describe('addresses in the website source', () => {
  const files = (readdirSync(root, { recursive: true, encoding: 'utf8' }) as string[]).filter((f) => /\.(ts|tsx|html)$/.test(f) && !/\.test\.tsx?$/.test(f));

  it('looks at the source', () => {
    expect(files.length).toBeGreaterThan(50);
  });

  it('names no address on bottlesup.com', () => {
    const found = files.filter((f) => /@(?:[a-z0-9-]+\.)*bottlesup\.com\b/i.test(readFileSync(new URL(f, root), 'utf8')));
    expect(found).toEqual([]);
  });

  it('gives the Privacy Policy contacts on bottlesupapp.com', () => {
    const page = readFileSync(new URL('pages/PrivacyPolicy.tsx', root), 'utf8');
    expect(page).toContain('mailto:privacy@bottlesupapp.com');
    expect(page).toContain('mailto:dpo@bottlesupapp.com');
  });
});
