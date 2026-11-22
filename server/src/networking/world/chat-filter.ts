/**
 * Server-side chat word filter (MULTIPLAYER 14): whole words from data/world/chat_filter.json,
 * case-insensitive, after folding common digit and symbol substitutions; matches are masked with `*`
 * of the same length. Control characters are removed and whitespace collapsed.
 */
import { chatFilterWords } from '../../simulation/world/world-data.ts';

const FOLD: Readonly<Record<string, string>> = { '0': 'o', '1': 'i', '3': 'e', '4': 'a', '5': 's', '7': 't', '@': 'a', $: 's', '!': 'i' };

let blocked: ReadonlySet<string> | undefined;

function words(): ReadonlySet<string> {
  blocked ??= new Set(chatFilterWords());
  return blocked;
}

function fold(token: string): string {
  let out = '';
  for (const ch of token.toLowerCase()) out += FOLD[ch] ?? ch;
  // Collapse repeated letters ("fuuuck") down to two, then try the single-letter form too.
  return out.replace(/(.)\1{2,}/g, '$1$1');
}

function isBlocked(token: string): boolean {
  const f = fold(token);
  return words().has(f) || words().has(f.replace(/(.)\1/g, '$1'));
}

/** Cleans a chat line: strips control characters, collapses whitespace, masks filtered words. */
export function filterChat(text: string): string {
  // eslint-disable-next-line no-control-regex
  const clean = text.replace(/[\u0000-\u001F\u007F]/g, ' ').replace(/\s+/g, ' ').trim();
  return clean.replace(/[\p{L}\p{N}@$!]+/gu, (token) => (isBlocked(token) ? '*'.repeat(token.length) : token));
}
