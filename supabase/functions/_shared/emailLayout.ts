// The one look every BottlesUp e-mail shares, as pure functions (no network, no Deno).
//
// Text people type (names, reasons, venue and event names) reaches these e-mails, and some are sent to addresses a customer chose. So the helpers here take
// TEXT and escape it themselves. Only `layout`'s body and `paragraph`'s argument are HTML, and whatever goes into them is built with `esc`.

export function escapeHtml(value: string): string {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

/** Any value as safe text on one line. \s covers every kind of line break, so this also serves subjects. */
export const oneLine = (value: unknown): string => String(value ?? '').replace(/\s+/g, ' ').trim();
export const esc = (value: unknown): string => escapeHtml(oneLine(value));

const ORANGE = '#ff6b35';
const FONT = "-apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif";

export type Tone = 'plain' | 'quiet' | 'accent' | 'good' | 'alert';
const COLOURS: Record<Tone, string> = { plain: '#ffffff', quiet: '#a1a1aa', accent: ORANGE, good: '#4ade80', alert: '#f87171' };

export const paragraph = (html: string, tone: Tone = 'plain', small = false): string =>
  `<p style="margin: 0 0 14px; color: ${COLOURS[tone]}; font-size: ${small ? 13 : 15}px; line-height: 1.55;">${html}</p>`;

export const note = (text: string): string => paragraph(esc(text), 'quiet', true);

/** A large line naming what the e-mail is about. */
export const title = (text: string): string => `<h2 style="margin: 0 0 6px; color: #ffffff; font-size: 20px; line-height: 1.3;">${esc(text)}</h2>`;

export interface Row {
  label: string;
  value: string;
  tone?: Tone;
  /** Set apart as a total, with a line above. */
  total?: boolean;
}

export function rows(list: (Row | null)[]): string {
  const cells = list
    .filter((r): r is Row => r !== null)
    .map((r) => {
      const style = `padding: ${r.total ? '10px 0 4px' : '4px 0'}; color: ${COLOURS[r.tone ?? (r.total ? 'plain' : 'quiet')]};${r.total ? ' font-weight: bold; border-top: 1px solid #2e2e33;' : ''}`;
      return `<tr><td style="${style}">${esc(r.label)}</td><td style="${style} text-align: right; white-space: nowrap; padding-left: 12px; vertical-align: top;">${esc(r.value)}</td></tr>`;
    })
    .join('');
  return cells ? `<table role="presentation" style="width: 100%; border-collapse: collapse; margin: 0 0 16px; font-size: 14px;">${cells}</table>` : '';
}

export const button = (label: string, href: string): string =>
  `<div style="text-align: center; margin: 24px 0;"><a href="${escapeHtml(href)}" style="display: inline-block; background: ${ORANGE}; color: #140700; font-weight: bold; font-size: 15px; padding: 13px 30px; border-radius: 999px; text-decoration: none;">${esc(label)}</a></div>`;

export const link = (label: string, href: string): string =>
  paragraph(`<a href="${escapeHtml(href)}" style="color: ${ORANGE};">${esc(label)}</a>`, 'accent', true);

/** A code to read out or type, large and spaced. */
export const code = (value: string, large = false): string =>
  `<p style="margin: 0 0 16px; text-align: center; color: #ffffff; font-size: ${large ? 40 : 20}px; letter-spacing: ${large ? 8 : 2}px; font-weight: bold;">${esc(value)}</p>`;

/** The QR picture attached to the message under the id "qrcode". */
export const qrImage = (alt: string): string =>
  `<div style="text-align: center; margin: 24px 0;"><img src="cid:qrcode" alt="${esc(alt)}" width="200" height="200" style="background: #ffffff; padding: 12px; border-radius: 12px;" /></div>`;

export interface LayoutOptions {
  heading: string;
  /** HTML built with the helpers above. */
  body: string;
  /** The line an inbox shows beside the subject. */
  preview?: string;
  tone?: 'accent' | 'alert';
}

export function layout({ heading, body, preview, tone = 'accent' }: LayoutOptions): string {
  const hidden = preview ? `<div style="display: none; max-height: 0; overflow: hidden; opacity: 0;">${esc(preview)}</div>` : '';
  return `<!doctype html>
<html lang="en">
<head><meta charset="utf-8" /><meta name="viewport" content="width=device-width, initial-scale=1" /><meta name="color-scheme" content="dark" /></head>
<body style="margin: 0; padding: 0; background: #000000;">
${hidden}
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background: #000000;"><tr><td align="center" style="padding: 24px 12px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width: 480px; font-family: ${FONT};">
<tr><td style="padding: 0 4px 14px; color: ${ORANGE}; font-size: 20px; font-weight: bold;">BottlesUp</td></tr>
<tr><td style="background: #0f0f11; border: 1px solid #222226; border-radius: 16px; padding: 24px; color: #ffffff; text-align: left;">
<h1 style="margin: 0 0 16px; color: ${tone === 'alert' ? COLOURS.alert : ORANGE}; font-size: 22px; line-height: 1.3;">${esc(heading)}</h1>
${body}
</td></tr>
<tr><td style="padding: 16px 4px 0; color: #71717a; font-size: 12px; line-height: 1.5;">BottlesUp · Toronto · <a href="https://www.bottlesupapp.com" style="color: #a1a1aa;">bottlesupapp.com</a></td></tr>
</table>
</td></tr></table>
</body>
</html>`;
}
