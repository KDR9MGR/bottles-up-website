import { Link } from 'react-router-dom';
import { Calendar } from 'lucide-react';

export type VenueEvent = { id: string; slug: string | null; title: string; cover_image_url: string | null; start_date: string; end_date: string | null };

/** What is coming up at one venue, on its page. Nothing at all when there is nothing. */
const VenueEvents = ({ venueName, events }: { venueName: string; events: VenueEvent[] }) => {
  if (events.length === 0) return null;
  return (
    <div data-testid="venue-events">
      <h2 className="mb-3 text-xl font-semibold text-white">Events at {venueName}</h2>
      <div className="grid gap-3 sm:grid-cols-2">
        {events.map((event) => (
          <Link key={event.id} to={`/events/${event.slug || event.id}`} className="flex items-center gap-3 rounded-lg border border-border p-3 transition-colors hover:border-primary/50">
            <img src={event.cover_image_url ?? '/placeholder.svg'} alt="" className="h-16 w-16 shrink-0 rounded-md bg-black/40 object-contain" />
            <span className="min-w-0">
              <span className="block truncate font-medium text-white">{event.title}</span>
              <span className="mt-1 flex items-center gap-1.5 text-sm text-muted-foreground">
                <Calendar className="h-3.5 w-3.5 shrink-0 text-primary" />
                {new Date(event.start_date).toLocaleString(undefined, { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })}
              </span>
            </span>
          </Link>
        ))}
      </div>
    </div>
  );
};

export default VenueEvents;
