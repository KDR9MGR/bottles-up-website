/**
 * A web address a business typed, as a link that is safe to put on a page: only http and https. "club.example" gets https:// in front.
 * Anything else ("javascript:...", an e-mail address, words) gives null, and the page shows no link.
 */
export function safeWebLink(typed: string | null | undefined): string | null {
  const text = (typed ?? '').trim();
  if (!text || /\s/.test(text)) return null;
  const withScheme = /^[a-z][a-z0-9+.-]*:/i.test(text) ? text : `https://${text}`;
  try {
    const url = new URL(withScheme);
    if (url.protocol !== 'http:' && url.protocol !== 'https:') return null;
    if (url.username || url.password || !url.hostname.includes('.')) return null;
    return url.href;
  } catch {
    return null;
  }
}
