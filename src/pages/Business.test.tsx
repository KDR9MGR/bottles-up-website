import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it, vi } from 'vitest';
import { BUSINESS_DEFAULTS } from '@/lib/businessPage';
import Business from './Business';

const content = vi.hoisted(() => ({ business_page: undefined as unknown }));
vi.mock('@/hooks/useSiteContent', () => ({ useSiteContent: () => content }));
vi.mock('@/components/Header', () => ({ default: () => null }));
vi.mock('@/components/Footer', () => ({ default: () => null }));
vi.mock('react-router-dom', () => ({ Link: ({ children }: { children: React.ReactNode }) => <a>{children}</a> }));

const html = () => renderToStaticMarkup(<Business />);

describe('the For Business page', () => {
  it('has its own words until the CMS says otherwise', () => {
    content.business_page = undefined;
    expect(html()).toContain(BUSINESS_DEFAULTS.headline);
    expect(html()).toContain('Invite your team');
  });

  it('shows what was typed in the CMS, as text and never as markup', () => {
    content.business_page = { headline: 'Run the <b>night</b>', roles: 'Runner | Carries bottles | Invited by link' };
    const out = html();
    expect(out).toContain('Run the &lt;b&gt;night&lt;/b&gt;');
    expect(out).toContain('Carries bottles');
    expect(out).not.toContain('Venues, setup, payouts and reports.');
    expect(out).toContain('Getting started');
  });
});
