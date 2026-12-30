import { Clock, Globe, Phone, Shirt } from 'lucide-react';
import { safeWebLink } from '@/lib/webLink';

type Props = { hours: string | null; dressCode: string | null; phone: string | null; website: string | null };

/** Opening hours, dress code and how to reach the venue, as far as the venue has filled them in. */
const VenueGoodToKnow = ({ hours, dressCode, phone, website }: Props) => {
  const link = safeWebLink(website);
  const dial = (phone ?? '').replace(/[^\d+]/g, '');
  if (!hours?.trim() && !dressCode?.trim() && !phone?.trim() && !link) return null;
  const row = 'flex items-start gap-2.5 text-gray-300';
  const icon = 'mt-0.5 h-4 w-4 shrink-0 text-primary';
  return (
    <div data-testid="good-to-know">
      <h2 className="mb-3 text-xl font-semibold text-white">Good to know</h2>
      <ul className="space-y-2.5">
        {hours?.trim() && (
          <li className={row}><Clock className={icon} /><span className="whitespace-pre-line">{hours}</span></li>
        )}
        {dressCode?.trim() && (
          <li className={row}><Shirt className={icon} /><span>Dress code: {dressCode}</span></li>
        )}
        {phone?.trim() && (
          <li className={row}>
            <Phone className={icon} />
            {dial.length >= 5 ? <a href={`tel:${dial}`} className="hover:text-primary">{phone}</a> : <span>{phone}</span>}
          </li>
        )}
        {link && (
          <li className={row}>
            <Globe className={icon} />
            <a href={link} target="_blank" rel="noopener noreferrer" className="break-all hover:text-primary">{new URL(link).hostname.replace(/^www\./, '')}</a>
          </li>
        )}
      </ul>
    </div>
  );
};

export default VenueGoodToKnow;
