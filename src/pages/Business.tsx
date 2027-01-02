import { Link } from 'react-router-dom';
import Header from '@/components/Header';
import Footer from '@/components/Footer';
import { Button } from '@/components/ui/button';
import { ACCOUNT_ONBOARDING_ENABLED } from '@/lib/features';

const PARTNER_SITE = 'https://vendor.bottlesupapp.com/';

const STEPS: [string, string][] = [
  ['Sign up', 'Choose venue owner or event organizer and create your login.'],
  ['Set up your venue', 'Tables, bottle menu, arrival times, and payment and refund rules.'],
  ['BottlesUp checks it', 'We verify the business, then your booking link goes live.'],
  ['Invite your team', 'Managers, door staff and servers join by link.'],
];

const FLOW: [string, string][] = [
  ['Guest books', 'On this website or in the BottlesUp app: table, time, party and deposit.'],
  ['Venue sees it', 'It lands on your bookings, with the guest count and the bottles.'],
  ['Door admits', 'Door staff scan the QR code and the guest is marked in.'],
  ['Table is served', 'Servers deliver bottles and record payments, and the guest sees each step.'],
];

const ROLES: [string, string, string][] = [
  ['Owner', 'Venues, setup, payouts and reports.', 'Starts here'],
  ['Manager', 'Tonight, tables, orders and the team.', 'Invited by the owner'],
  ['Door', 'Scan tickets and admit groups.', 'Invited by link'],
  ['Server', 'My tables, bottle orders and payments.', 'Invited by link'],
];

const Numbered = ({ items }: { items: [string, string][] }) => (
  <ol className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
    {items.map(([title, body], i) => (
      <li key={title} className="rounded-2xl border border-white/10 bg-white/[0.03] p-5">
        <span className="mb-3 flex h-9 w-9 items-center justify-center rounded-full bg-gradient-orange font-bold text-black" aria-hidden="true">{i + 1}</span>
        <h3 className="mb-1 font-semibold text-white">{title}</h3>
        <p className="text-sm text-gray-400">{body}</p>
      </li>
    ))}
  </ol>
);

/** For venues and event organizers: what running the night on BottlesUp looks like, and where to start. */
const Business = () => (
  <div className="min-h-screen bg-black">
    <Header />
    <main className="container mx-auto space-y-16 px-4 pb-20 pt-32 lg:px-6">
      <section className="max-w-3xl">
        <p className="mb-3 text-xs font-semibold uppercase tracking-[0.2em] text-orange-500">BottlesUp Business</p>
        <h1 className="mb-5 text-4xl font-bold text-white lg:text-6xl">Bookings, the door, bottles and payments.</h1>
        <p className="mb-8 text-lg text-gray-400">
          Guests find you on this website and in the BottlesUp app. Your team works the night in BottlesUp Business. It is the same booking, seen from both sides.
        </p>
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
        <Numbered items={STEPS} />
      </section>

      <section aria-labelledby="biz-flow">
        <h2 id="biz-flow" className="mb-6 text-2xl font-bold text-white">How a booking moves</h2>
        <Numbered items={FLOW} />
      </section>

      <section aria-labelledby="biz-team">
        <h2 id="biz-team" className="mb-6 text-2xl font-bold text-white">A place for each person on the team</h2>
        <ul className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          {ROLES.map(([role, does, how]) => (
            <li key={role} className="rounded-2xl border border-white/10 bg-white/[0.03] p-5">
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

export default Business;
