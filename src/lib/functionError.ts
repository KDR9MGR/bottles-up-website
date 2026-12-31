// supabase-js answers a refused edge function call with an error whose message is always "Edge Function returned a
// non-2xx status code". The sentence the function actually wrote, in its `{ error }` body, is only in `error.context`
// (the Response). Every screen that shows a function's error to a person gets its words from here.

const NO_ANSWER = 'We could not reach BottlesUp. Check your connection and try again.';
const NO_REASON = 'Something went wrong. Please try again.';

// Two things a function can answer with that are not a sentence for a person: the catch-all, and an email
// provider's raw JSON, which a failed send passes on.
const isSentence = (text: string) => text !== '' && text !== 'Internal server error' && !/^[{[]/.test(text);

/**
 * The words to show for the `error` that `supabase.functions.invoke` returned: the function's own sentence, or
 * `fallback` when the answer carries none. Reads the response body, so call it once per error.
 */
export async function functionErrorMessage(error: unknown, fallback: string = NO_REASON): Promise<string> {
  const { name, context } = (error ?? {}) as { name?: string; context?: { json?: () => Promise<unknown> } };
  if (name === 'FunctionsFetchError') return NO_ANSWER;
  try {
    const body = (await context?.json?.()) as { error?: unknown } | null | undefined;
    const said = typeof body?.error === 'string' ? body.error.trim() : '';
    return isSentence(said) ? said : fallback;
  } catch {
    return fallback; // not JSON: a gateway's page, or an empty body
  }
}
