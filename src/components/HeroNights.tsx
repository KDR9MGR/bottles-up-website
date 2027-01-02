import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { Button } from '@/components/ui/button';
import type { EventWithTiers } from '@/components/PopularEvents';
import { fromLabel, heroWords } from '@/lib/heroNights';

const when = (iso: string) => new Date(iso).toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' });
const pageOf = (e: EventWithTiers) => `/events/${e.slug || e.id}`;

/** The top of the home page while there are events to go to: a turning headline over the events themselves. */
const HeroNights = ({ events, headline, subtext }: { events: EventWithTiers[]; headline: string | null; subtext: string | null }) => {
  const words = heroWords(events);
  const [at, setAt] = useState(0);

  useEffect(() => {
    // People who ask for less motion get one headline that stays put.
    if (words.length < 2 || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const timer = setInterval(() => setAt((i) => i + 1), 2800);
    return () => clearInterval(timer);
  }, [words.length]);

  const current = words.length > 0 ? words[at % words.length] : null;
  const featured = current?.event ?? events[0];
  const price = fromLabel(featured);
  // A strip of a few posters would show the same one twice on screen, so it only moves once there are enough.
  const moving = events.length >= 4;

  return (
    <section className="relative overflow-hidden bg-black pb-16 pt-32 lg:pt-40" data-testid="hero-nights">
      <div className="container mx-auto px-4 text-center lg:px-6">
        <h1 className="text-4xl font-bold tracking-tight text-white lg:text-7xl">
          {headline || (current ? <>Find your <span className="text-gradient">{current.word}</span> night.</> : <>Find your night.</>)}
        </h1>
        {subtext && <p className="mx-auto mt-4 max-w-2xl text-lg text-gray-400">{subtext}</p>}
      </div>

      <div className="hero-strip mt-10" aria-label="Events on BottlesUp">
        <div className={moving ? 'hero-strip-track' : 'hero-strip-still'}>
          {(moving ? [...events, ...events] : events).map((e, i) => {
            const copy = i >= events.length;
            return (
              <Link key={`${e.id}-${i}`} to={pageOf(e)} className="group relative block h-64 w-48 shrink-0 overflow-hidden rounded-2xl border border-white/10" tabIndex={copy ? -1 : undefined} aria-hidden={copy || undefined}>
                <img src={e.cover_image_url ?? '/placeholder.svg'} alt="" className="h-full w-full object-cover transition-transform duration-500 group-hover:scale-105" />
                <span className="absolute inset-x-0 bottom-0 bg-gradient-to-t from-black to-transparent p-3 text-left text-sm font-semibold text-white">{e.title}</span>
              </Link>
            );
          })}
        </div>
      </div>

      <div className="container mx-auto mt-8 px-4 text-center lg:px-6">
        <p className="text-lg font-semibold text-white">{featured.title}</p>
        <p className="text-sm text-gray-400">{[featured.venue_name, when(featured.start_date), price].filter(Boolean).join(' · ')}</p>
        <div className="mt-5 flex justify-center gap-3">
          <Button asChild variant="brand" size="lg"><Link to={pageOf(featured)}>View event</Link></Button>
          <Button asChild variant="brandOutline" size="lg"><Link to="/events">View all</Link></Button>
        </div>
      </div>
    </section>
  );
};

export default HeroNights;
