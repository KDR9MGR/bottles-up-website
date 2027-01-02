import { CheckCircle2 } from 'lucide-react';
import { clockLabel, type EventDetails } from '@/lib/eventDetails';

const initials = (name: string) => name.split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0].toUpperCase()).join('');

const Heading = ({ children }: { children: string }) => <h2 className="mb-3 text-xl font-semibold text-white">{children}</h2>;

const Lines = ({ lines }: { lines: string[] }) => (
  <ul className="list-disc space-y-1 pl-5 text-gray-400">
    {lines.map((line, i) => <li key={i}>{line}</li>)}
  </ul>
);

/** The parts of an event page the organizer fills in. A part with nothing in it is left out. */
const EventDetailsSections = ({ details }: { details: EventDetails }) => (
  <>
    {details.lineup.length > 0 && (
      <div data-testid="event-lineup">
        <Heading>Line-up</Heading>
        <ul className="space-y-3">
          {details.lineup.map((act, i) => (
            <li key={i} className="flex items-center gap-3">
              <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-primary/20 text-sm font-semibold text-primary" aria-hidden="true">{initials(act.name)}</span>
              <span className="flex-1">
                <span className="block font-medium text-white">{act.name}</span>
                {act.role && <span className="block text-sm text-gray-400">{act.role}</span>}
              </span>
              {act.time && <span className="text-sm text-gray-400">{clockLabel(act.time)}</span>}
            </li>
          ))}
        </ul>
      </div>
    )}

    {details.night.length > 0 && (
      <div data-testid="event-night">
        <Heading>Your night</Heading>
        <ol className="space-y-2">
          {details.night.map((line, i) => (
            <li key={i} className="flex gap-4">
              <span className="w-20 shrink-0 font-medium text-primary">{clockLabel(line.time)}</span>
              <span className="text-gray-300">{line.title}</span>
            </li>
          ))}
        </ol>
      </div>
    )}

    {details.goodToKnow.length > 0 && (
      <div data-testid="event-good-to-know">
        <Heading>Good to know</Heading>
        <Lines lines={details.goodToKnow} />
      </div>
    )}

    {details.houseRules.length > 0 && (
      <div data-testid="event-house-rules">
        <Heading>House rules</Heading>
        <Lines lines={details.houseRules} />
      </div>
    )}

    {details.organizer && (
      <div data-testid="event-organizer">
        <Heading>Presented by</Heading>
        <div className="flex items-start gap-3">
          {details.organizer.avatarUrl ? (
            <img src={details.organizer.avatarUrl} alt="" className="h-12 w-12 shrink-0 rounded-full object-cover" />
          ) : (
            <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-full bg-primary/20 font-semibold text-primary" aria-hidden="true">{initials(details.organizer.name)}</span>
          )}
          <div>
            <div className="flex items-center gap-1.5 font-medium text-white">
              {details.organizer.name}
              {details.organizer.verified && <CheckCircle2 className="h-4 w-4 text-emerald-400" aria-label="Verified organizer" />}
            </div>
            {details.organizer.bio && <p className="mt-1 whitespace-pre-line text-sm text-gray-400">{details.organizer.bio}</p>}
          </div>
        </div>
      </div>
    )}
  </>
);

export default EventDetailsSections;
