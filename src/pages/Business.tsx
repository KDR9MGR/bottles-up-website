import { Link } from 'react-router-dom';
import Header from '@/components/Header';
import Footer from '@/components/Footer';
import { Button } from '@/components/ui/button';
import { ACCOUNT_ONBOARDING_ENABLED } from '@/lib/features';
import { useSiteContent } from '@/hooks/useSiteContent';
import { businessPage } from '@/lib/businessPage';

const PARTNER_SITE = 'https://vendor.bottlesupapp.com/';

const Numbered = ({ items }: { items: string[][] }) => (
  <ol className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
    {items.map(([title, body], i) => (
      <li key={i} className="rounded-2xl border border-white/10 bg-white/[0.03] p-5">
        <span className="mb-3 flex h-9 w-9 items-center justify-center rounded-full bg-gradient-orange font-bold text-black" aria-hidden="true">{i + 1}</span>
        <h3 className="mb-1 font-semibold text-white">{title}</h3>
        <p className="text-sm text-gray-400">{body}</p>
      </li>
    ))}
  </ol>
);

/** For venues and event organizers: what running the night on BottlesUp looks like, and where to start. */
const Business = () => {
  const text = businessPage(useSiteContent().business_page);
  return (
  <div className="min-h-screen bg-black">
    <Header />
    <main className="container mx-auto space-y-16 px-4 pb-20 pt-32 lg:px-6">
      <section className="max-w-3xl">
        <p className="mb-3 text-xs font-semibold uppercase tracking-[0.2em] text-orange-500">BottlesUp Business</p>
        <h1 className="mb-5 text-4xl font-bold text-white lg:text-6xl">{text.headline}</h1>
        <p className="mb-8 text-lg text-gray-400">{text.intro}</p>
        <div className="flex flex-wrap gap-3">
          <Button asChild variant="brand" size="lg">
            {ACCOUNT_ONBOARDING_ENABLED ? <Link to="/signup/business">Create a business account</Link> : <a href={PARTNER_SITE} target="_blank" rel="noopener noreferrer">Become a partner</a>}
          </Button>
          {ACCOUNT_ONBOARDING_ENABLED && (
            <Button asChild variant="brandOutline" size="lg">
              <Link to="/accept-invite">I was invited to a team</Link>
            </Button>
          )}
        </div>
      </section>

      <section aria-labelledby="biz-start">
        <h2 id="biz-start" className="mb-6 text-2xl font-bold text-white">Getting started</h2>
        <Numbered items={text.steps} />
      </section>

      <section aria-labelledby="biz-flow">
        <h2 id="biz-flow" className="mb-6 text-2xl font-bold text-white">How a booking moves</h2>
        <Numbered items={text.flow} />
      </section>

      <section aria-labelledby="biz-team">
        <h2 id="biz-team" className="mb-6 text-2xl font-bold text-white">A place for each person on the team</h2>
        <ul className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          {text.roles.map(([role, does, how], i) => (
            <li key={i} className="rounded-2xl border border-white/10 bg-white/[0.03] p-5">
              <h3 className="font-semibold text-white">{role}</h3>
              <p className="mt-1 text-sm text-gray-400">{does}</p>
              <p className="mt-3 text-xs font-medium text-orange-500">{how}</p>
            </li>
          ))}
        </ul>
      </section>
    </main>
    <Footer />
  </div>
  );
};

export default Business;
