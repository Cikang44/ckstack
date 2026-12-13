/**
 * Quote check for one fact: does the quoted span still appear at the cited URL?
 *
 * Shared by validate-quotes.js (the report) and validate-run.js --quotes (the gate). Dependency-free:
 * node builtins and fetch.
 *
 * A fact body carries `- **Sources:** <urls>` and `- **Quote:** "<span>"`. Verdicts:
 *   verified        the normalised span is on a readable page
 *   failed          a readable page lacks the span, or every source is gone (404/410)
 *   accepted        failed, but the fact carries `- **Quote check:** accepted — <reason>` (a triaged
 *                   exception: a checker error or a substantively correct paraphrase, recorded in
 *                   the ledger, not silently waved through)
 *   unverifiable    the sources could not be read (blocked, rate-limited, server or network error,
 *                   client-rendered shell); never scored as a defect
 *   no-url, no-quote, declared-none   nothing to check
 */

export const FACT = /^\*\*((?:[A-Z][A-Z0-9]+-\d+\/)?[FS]\d+(?:\.\d+)?)\*\*/;
const URL_RE = /https?:\/\/[^\s;)]+/g;

export const field = (body, name) => {
  const m = String(body).match(new RegExp(`^- \\*\\*${name}:\\*\\*\\s*([\\s\\S]*?)(?=\\n- \\*\\*|$)`, 'm'));
  return m ? m[1].trim() : '';
};

/**
 * Normalise both the page and the quote the same way, so presentation differences do not read as
 * misquotes: HTML tags and entities, curly quotes and dashes, LaTeX macros, whitespace, and spaces
 * around `= ( ) ≈ , ; :`, and quote characters (straight and curly double quotes, single quotes, and
 * back-quotes all compare equal: a stored quote often swaps the inner quote kind to fit its wrapper).
 * Words are never changed, so a real wording difference still fails.
 */
export function normalise(text) {
  return String(text)
    .replace(/&#x([0-9a-f]+);/gi, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))
    .replace(/&#(\d+);/g, (_, dec) => String.fromCodePoint(Number(dec)))
    .replace(/&(?:rsquo|lsquo|apos);/gi, "'")
    .replace(/&(?:ldquo|rdquo|quot);/gi, '"')
    .replace(/&(?:ndash|mdash);/gi, '-')
    .replace(/&amp;/gi, '&')
    .replace(/&nbsp;|&[a-z]+;/gi, ' ')
    .replace(/<[^>]*>/g, ' ')
    .replace(/\\[a-zA-Z]+(?:\{[^{}]*\})?/g, ' ')
    .replace(/[‘’ʼ`´]/g, "'")
    .replace(/[“”"]/g, "'")
    .replace(/[‐-―−]/g, '-')
    .replace(/\s+/g, ' ')
    .replace(/\s*([=()≈,;:])\s*/g, '$1')
    .trim()
    .toLowerCase();
}

/** Returns a triage reason when the fact accepts a failed quote check, else ''. */
export function triageReason(body) {
  const m = String(body).match(/^- \*\*Quote check:\*\*\s*accepted\b[\s:—–-]*(.*)$/m);
  return m ? (m[1].trim() || 'accepted without a reason') : '';
}

/** Checks one fact. `fact` is { id, body }. Never throws; network failures become verdicts. */
export async function checkFact(fact, { timeoutMs = 20000 } = {}) {
  const urls = [...new Set(field(fact.body, 'Sources').match(URL_RE) ?? [])];
  const quote = field(fact.body, 'Quote');
  if (urls.length === 0) return { id: fact.id, verdict: 'no-url', detail: 'no URL in Sources' };
  if (!quote) return { id: fact.id, verdict: 'no-quote', detail: 'no Quote field' };
  if (/^none\b/i.test(quote)) return { id: fact.id, verdict: 'declared-none', detail: quote.slice(0, 60) };

  const needle = normalise(quote.replace(/^["“]|["”]$/g, ''));
  let missing = null;
  let gone = null;
  let blocked = null;
  for (const url of urls) {
    try {
      const res = await fetch(url, {
        redirect: 'follow',
        headers: { 'user-agent': 'ckstack-quote-check/1' },
        signal: AbortSignal.timeout(timeoutMs),
      });
      if (!res.ok) {
        if (res.status === 404 || res.status === 410) gone = `HTTP ${res.status}`;
        else blocked = { detail: `HTTP ${res.status}`, url };
        continue;
      }
      const raw = await res.text();
      if (normalise(raw).includes(needle)) return { id: fact.id, verdict: 'verified', url };
      // A client-rendered page answers 200 with a shell and no prose. Reporting that as a missing
      // quote is a false negative, so separate "cannot see" from "not there". Plain text (a README,
      // a raw file, anything that is not an HTML document) is always readable, however short.
      const plain = /raw\.githubusercontent\.com|\.(md|txt|json|ya?ml|toml|py|mjs|js|sh)(\?|$)/i.test(url)
        || !/^\s*<(!doctype|html)/i.test(raw);
      const words = (raw.match(/[a-z]{3,}/gi) ?? []).length;
      if (!plain && (raw.length < 6000 || words < 300)) {
        blocked = { detail: 'page answered but carries little text (likely client-rendered)', url };
        continue;
      }
      missing = { detail: 'page answered with text but the quote is not on it', urls };
    } catch (error) {
      blocked = { detail: `network: ${error.message}`, url };
    }
  }
  if (missing) return finishFailure(fact, 'failed', missing.detail, urls);
  if (gone) return finishFailure(fact, 'failed', gone, urls);
  if (blocked) return { id: fact.id, verdict: 'unverifiable', detail: blocked.detail, url: blocked.url };
  return finishFailure(fact, 'failed', 'no source answered', urls);
}

function finishFailure(fact, verdict, detail, urls) {
  const reason = triageReason(fact.body);
  if (reason) return { id: fact.id, verdict: 'accepted', detail, reason, urls };
  return { id: fact.id, verdict, detail, urls };
}
