import { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import Header from '@/components/Header';
import Footer from '@/components/Footer';
import { Input } from '@/components/ui/input';
import { Button } from '@/components/ui/button';
import { Card, CardContent } from '@/components/ui/card';
import { Calendar, MapPin, Info, Search, ShieldCheck, Sparkles, Ticket } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { isThisWeekend, notOver } from '@/lib/eventDates';
import BookingDialog from '@/components/BookingDialog';
import type { EventWithTiers } from '@/components/PopularEvents';
import Reveal from '@/components/motion/Reveal';
import Tilt from '@/components/motion/Tilt';

const TRUST_POINTS = [
  { icon: ShieldCheck, label: 'Verified Events' },
  { icon: Ticket, label: 'Instant Tickets' },
  { icon: Sparkles, label: 'Best Nightlife in Toronto' },
];

const formatPriceFrom = (tiers: EventWithTiers['ticket_tiers']) => {
  if (tiers.length === 0) return null;
  return Math.min(...tiers.map((t) => t.price_cents));
};

const chip = (on: boolean) =>
  `rounded-full px-4 py-2 text-sm font-medium transition-colors ${on ? 'bg-gradient-orange text-black' : 'border border-border text-gray-300 hover:border-primary/50'}`;

const Events = () => {
  const [events, setEvents] = useState<EventWithTiers[]>([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');
  const [activeCategory, setActiveCategory] = useState<string | null>(null);
  const [weekendOnly, setWeekendOnly] = useState(false);
  const [activeVenue, setActiveVenue] = useState<string | null>(null);
  const [bookingEvent, setBookingEvent] = useState<EventWithTiers | null>(null);

  useEffect(() => {
    supabase
      .from('site_events')
      .select('*, ticket_tiers:site_ticket_tiers(*)')
      .eq('status', 'published')
      .order('start_date', { ascending: true })
      .then(({ data }) => {
        setEvents(notOver((data as EventWithTiers[]) ?? []));
        setLoading(false);
      });
  }, []);

  const categories = useMemo(() => {
    const set = new Set<string>();
    events.forEach((event) => {
      (event.category ?? '')
        .split(',')
        .map((c) => c.trim())
        .filter(Boolean)
        .forEach((c) => set.add(c));
    });
    return Array.from(set);
  }, [events]);

  // Chips for a handful of venues; with more than that the search box does the job.
  const venueNames = useMemo(() => Array.from(new Set(events.map((e) => e.venue_name).filter(Boolean))), [events]);
  const venueChips = venueNames.length > 1 && venueNames.length <= 8 ? venueNames : [];

  const filtered = useMemo(() => {
    const term = search.trim().toLowerCase();
    return events.filter((event) => {
      const eventCategories = (event.category ?? '').split(',').map((c) => c.trim());
      const matchesCategory = !activeCategory || eventCategories.includes(activeCategory);
      const matchesSearch =
        !term ||
        event.title.toLowerCase().includes(term) ||
        event.venue_name.toLowerCase().includes(term);
      return (
        matchesCategory &&
        matchesSearch &&
        (!weekendOnly || isThisWeekend(event.start_date)) &&
        (!activeVenue || event.venue_name === activeVenue)
      );
    });
  }, [events, search, activeCategory, weekendOnly, activeVenue]);

  const heroImages = events.filter((e) => e.cover_image_url).slice(0, 4);

  return (
    <div className="min-h-screen bg-black">
      <Header />

      <section className="container mx-auto px-4 pb-16 pt-28 lg:px-6 lg:pt-36">
        <div className="grid items-center gap-12 lg:grid-cols-2 lg:gap-16">
          <div>
            <h1 className="mb-5 text-4xl font-bold leading-[1.05] tracking-tight text-white lg:text-6xl">
              Browse <span className="text-gradient">Events</span>
            </h1>
            <p className="mb-8 max-w-xl text-lg leading-relaxed text-gray-400">
              Find the best nightlife experiences in Toronto. From club nights to exclusive parties and more.
            </p>
            <div className="flex flex-wrap items-center gap-x-6 gap-y-3">
              {TRUST_POINTS.map(({ icon: Icon, label }) => (
                <div key={label} className="flex items-center gap-2 text-sm text-gray-300">
                  <Icon className="h-4 w-4 text-primary" />
                  <span>{label}</span>
                </div>
              ))}
            </div>
          </div>

          {heroImages.length > 0 && (
            <div className="grid grid-cols-2 gap-3">
              {heroImages.map((event, i) => (
                <div
                  key={event.id}
                  className={`overflow-hidden rounded-2xl border border-white/10 bg-black/40 ${
                    i === 0 ? 'col-span-2 h-48' : 'h-32'
                  }`}
                >
                  <img src={event.cover_image_url!} alt={event.title} className="h-full w-full object-contain" />
                </div>
              ))}
            </div>
          )}
        </div>
      </section>

      <section className="container mx-auto px-4 pb-24 lg:px-6">
        {categories.length > 0 && (
          <div className="mb-6 flex flex-wrap gap-2">
            <button
              type="button"
              onClick={() => setActiveCategory(null)}
              className={`rounded-full px-4 py-2 text-sm font-medium transition-colors ${
                activeCategory === null
                  ? 'bg-gradient-orange text-black'
                  : 'border border-border text-gray-300 hover:border-primary/50'
              }`}
            >
              All Events
            </button>
            {categories.map((category) => (
              <button
                key={category}
                type="button"
                onClick={() => setActiveCategory((prev) => (prev === category ? null : category))}
                className={`rounded-full px-4 py-2 text-sm font-medium transition-colors ${
                  activeCategory === category
                    ? 'bg-gradient-orange text-black'
                    : 'border border-border text-gray-300 hover:border-primary/50'
                }`}
              >
                {category}
              </button>
            ))}
          </div>
        )}

        {events.length > 0 && (
          <div className="mb-6 flex flex-wrap gap-2">
            <button type="button" aria-pressed={weekendOnly} onClick={() => setWeekendOnly((on) => !on)} className={chip(weekendOnly)}>
              This weekend
            </button>
            {venueChips.map((name) => (
              <button key={name} type="button" aria-pressed={activeVenue === name} onClick={() => setActiveVenue((prev) => (prev === name ? null : name))} className={chip(activeVenue === name)}>
                {name}
              </button>
            ))}
          </div>
        )}

        <div className="relative mb-10 max-w-md">
          <Search className="pointer-events-none absolute left-3.5 top-1/2 h-4 w-4 -translate-y-1/2 text-gray-500" />
          <Input
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Search events or venues..."
            className="border-border bg-black/40 pl-10"
          />
        </div>

        <div className="mb-8 flex items-baseline justify-between">
          <h2 className="text-2xl font-bold text-white">
            {activeCategory ?? 'All'} Events
            <span className="ml-2 text-base font-normal text-gray-500">({filtered.length})</span>
          </h2>
        </div>

        {loading ? (
          <div className="text-center text-gray-400">Loading...</div>
        ) : filtered.length === 0 ? (
          <div className="text-center text-gray-400">
            {events.length === 0 ? 'No upcoming events yet - check back soon.' : 'No events match those filters - try a different search or filter.'}
          </div>
        ) : (
          <div className="grid gap-6 md:grid-cols-2 lg:grid-cols-3">
            {filtered.map((event, index) => {
              const start = new Date(event.start_date);
              const priceFromCents = formatPriceFrom(event.ticket_tiers);
              return (
                <Reveal key={event.id} delay={(index % 3) * 90}>
                <Tilt>
                <Card className="overflow-hidden border-border bg-card transition-all duration-300 hover:border-primary/50">
                  <Link to={`/events/${event.slug || event.id}`} className="block">
                    <div className="relative h-48 w-full bg-black/40">
                      <img
                        src={event.cover_image_url ?? '/placeholder.svg'}
                        alt={event.title}
                        className="h-full w-full object-contain"
                      />
                      <div className="absolute inset-0 bg-gradient-to-t from-black/70 via-transparent to-transparent" />
                      <div className="absolute left-3 top-3 flex w-14 flex-col items-center rounded-2xl border border-white/10 bg-black/70 py-2 text-center backdrop-blur-xl">
                        <span className="text-[10px] font-semibold uppercase tracking-wide text-primary">
                          {start.toLocaleDateString(undefined, { month: 'short' })}
                        </span>
                        <span className="text-lg font-bold leading-none text-white">{start.getDate()}</span>
                      </div>
                      {priceFromCents !== null && (
                        <div className="absolute bottom-3 right-3 rounded-full bg-gradient-orange px-3 py-1 text-sm font-bold text-black shadow-lg">
                          From ${(priceFromCents / 100).toFixed(0)}
                        </div>
                      )}
                    </div>
                  </Link>
                  <CardContent className="p-6">
                    <Link to={`/events/${event.slug || event.id}`} className="block">
                      <h3 className="mb-3 text-xl font-semibold text-white">{event.title}</h3>
                      <div className="mb-5 space-y-2 text-sm text-muted-foreground">
                        <div className="flex items-center gap-2">
                          <MapPin className="h-4 w-4 text-primary" />
                          <span>{event.venue_name}</span>
                        </div>
                        <div className="flex items-center gap-2">
                          <Calendar className="h-4 w-4 text-primary" />
                          <span>
                            {start.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' })} •{' '}
                            {start.toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' })}
                          </span>
                        </div>
                      </div>
                    </Link>
                    <div className="flex gap-2">
                      <Button asChild variant="brandOutline" className="flex-1">
                        <Link to={`/events/${event.slug || event.id}`}>
                          <Info className="mr-1.5 h-4 w-4" />
                          Details
                        </Link>
                      </Button>
                      <Button
                        variant="brand"
                        className="flex-1"
                        disabled={event.ticket_tiers.length === 0}
                        onClick={() => setBookingEvent(event)}
                      >
                        {event.ticket_tiers.length === 0 ? 'Coming Soon' : 'Book Now'}
                      </Button>
                    </div>
                  </CardContent>
                </Card>
                </Tilt>
                </Reveal>
              );
            })}
          </div>
        )}
      </section>

      <Footer />

      <BookingDialog event={bookingEvent} open={!!bookingEvent} onOpenChange={(open) => !open && setBookingEvent(null)} />
    </div>
  );
};

export default Events;
