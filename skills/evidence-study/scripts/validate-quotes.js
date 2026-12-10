#!/usr/bin/env node
/**
 * Check that a study's quoted evidence still exists at its cited URL.
 *
 * The ledger stores a claim's source URL and a verbatim quote. Nothing else
 * re-opens that URL after the fact, so a run can ship a quote the page no
 * longer contains, or a URL that no longer resolves. This checks the two
 * things a program can decide: does the URL answer, and is the quoted span
 * still on the page.
 *
 * Usage:
 *   validate-quotes.js --ledger <issueId> [--base URL] [--key-file PATH]
 *                      [--sample N] [--json]
 *
 * Exit codes: 0 all checked quotes verified, 1 some failed, 2 usage/read error.
 *
 * Dependency-free on purpose: node builtins plus fetch. Runs from the skill
 * directory like validate-run.js, so it needs no install step.
 */
'use strict';

const fs = require('node:fs');

const args = process.argv.slice(2);
const arg = (name, fallback) => {
  const i = args.indexOf(`--${name}`);
  return i === -1 ? fallback : args[i + 1];
};
const flag = (name) => args.includes(`--${name}`);

// The API lives under /api; accept a bare origin and normalise it, because passing the
// origin alone is the mistake that returns the SPA's HTML and a JSON parse error.
const rawBase = arg('base', process.env.ITSAPLAN_BASE ?? 'https://itsaplan.cikang.dev');
const origin = rawBase.replace(/\/+$/, '');
const base = origin.endsWith('/api') ? origin : `${origin}/api`;
const ledgerId = arg('ledger');
const keyFile = arg('key-file', process.env.ITSAPLAN_KEY_FILE);
const key = process.env.ITSAPLAN_API_KEY ?? (keyFile ? fs.readFileSync(keyFile, 'utf8').trim() : '');
const sample = Number(arg('sample', '0'));
const jsonOut = flag('json');

if (!ledgerId || !key) {
  console.error('usage: validate-quotes.js --ledger <issueId> --key-file <path> [--sample N] [--json]');
  process.exit(2);
}

async function get(path) {
  const res = await fetch(base + path, { headers: { 'x-api-key': key } });
  if (!res.ok) throw new Error(`${path} -> ${res.status}`);
  return res.json();
}

/** The feed caps a page and is cursor-paginated; re-sending a cursor does not advance it. */
async function feed(issueId) {
  const rows = [];
  let cursor = null;
  for (let page = 0; page < 40; page += 1) {
    const q = cursor
      ? `?limit=500&filter=comments&cursor=${encodeURIComponent(JSON.stringify(cursor))}`
      : '?limit=500&filter=comments';
    const body = await get(`/issues/${issueId}/feed${q}`);
    const batch = Array.isArray(body) ? body : (body.items ?? body.results ?? []);
    rows.push(...batch);
    cursor = Array.isArray(body) ? null : body.nextCursor;
    if (!cursor || batch.length === 0) break;
  }
  return rows.filter((r) => (r.kind ?? 'comment') === 'comment');
}

const text = (row) => String(row.body ?? row.comment_html ?? '');

// A fact comment: `**F12** claim` then `- **Sources:** …` and, since v3, `- **Quote:** …`.
const FACT = /^\*\*((?:[A-Z][A-Z0-9]+-\d+\/)?[FS]\d+(?:\.\d+)?)\*\*/;
const field = (body, name) => {
  const m = body.match(new RegExp(`^- \\*\\*${name}:\\*\\*\\s*([\\s\\S]*?)(?=\\n- \\*\\*|$)`, 'm'));
  return m ? m[1].trim() : '';
};

const URL_RE = /https?:\/\/[^\s;)]+/g;

/** Normalise whitespace so a quote spanning a wrapped line still matches. */
const squash = (s) => s.replace(/\s+/g, ' ').trim().toLowerCase();

async function checkOne(fact) {
  const urls = [...new Set(field(fact.body, 'Sources').match(URL_RE) ?? [])];
  const quote = field(fact.body, 'Quote');
  if (urls.length === 0) return { id: fact.id, verdict: 'no-url', detail: 'no URL in Sources' };
  if (!quote) return { id: fact.id, verdict: 'no-quote', detail: 'no Quote field' };
  if (/^none\b/i.test(quote)) return { id: fact.id, verdict: 'declared-none', detail: quote.slice(0, 60) };

  const needle = squash(quote.replace(/^["“]|["”]$/g, ''));
  let lastError = '';
  for (const url of urls) {
    try {
      const res = await fetch(url, {
        redirect: 'follow',
        headers: { 'user-agent': 'ckstack-quote-check/1' },
        signal: AbortSignal.timeout(20000),
      });
      if (!res.ok) {
        lastError = `HTTP ${res.status}`;
        continue;
      }
      const raw = await res.text();
      const page = squash(raw);
      if (page.includes(needle)) return { id: fact.id, verdict: 'verified', url };
      // A client-rendered page answers 200 with a shell and no prose. Reporting that as a
      // missing quote is a false negative, so separate "cannot see" from "not there".
      const words = (raw.match(/[a-z]{3,}/gi) ?? []).length;
      if (raw.length < 6000 || words < 300) {
        return { id: fact.id, verdict: 'unverifiable', detail: 'page answered but carries little text (likely client-rendered)', url };
      }
      lastError = 'page answered with text but the quote is not on it';
    } catch (error) {
      lastError = error.message;
    }
  }
  return { id: fact.id, verdict: 'failed', detail: lastError, urls };
}

(async () => {
  let facts;
  try {
    const rows = await feed(ledgerId);
    facts = rows
      .map((row) => {
        const body = text(row);
        const m = body.match(FACT);
        return m ? { id: m[1], body } : null;
      })
      .filter(Boolean);
  } catch (error) {
    console.error(`cannot read ledger ${ledgerId}: ${error.message}`);
    process.exit(2);
  }

  if (sample > 0) facts = facts.slice(0, sample);
  if (facts.length === 0) {
    console.error('no fact comments found on the ledger');
    process.exit(2);
  }

  const results = [];
  for (const fact of facts) results.push(await checkOne(fact));

  const counts = results.reduce((acc, r) => ({ ...acc, [r.verdict]: (acc[r.verdict] ?? 0) + 1 }), {});
  const failed = results.filter((r) => r.verdict === 'failed');
  const uncheckable = results.filter((r) => ['no-quote', 'no-url'].includes(r.verdict));

  if (jsonOut) {
    console.log(JSON.stringify({ ledger: ledgerId, checked: results.length, counts, results }, null, 2));
  } else {
    for (const r of results) {
      if (r.verdict === 'failed') console.log(`FAIL ${r.id}: ${r.detail}${r.urls ? ` (${r.urls[0]})` : ''}`);
      else if (r.verdict === 'no-quote') console.log(`TODO ${r.id}: no Quote field`);
      else if (r.verdict === 'no-url') console.log(`TODO ${r.id}: no URL in Sources`);
      else if (r.verdict === 'unverifiable') console.log(`SKIP ${r.id}: ${r.detail} (${r.url})`);
    }
    console.log(
      `\n${results.length} fact(s): ${counts.verified ?? 0} quote(s) verified at source, ` +
      `${failed.length} failed, ${counts.unverifiable ?? 0} unverifiable, ${uncheckable.length} not checkable, ` +
      `${counts['declared-none'] ?? 0} declared none.`,
    );
  }
  process.exit(failed.length === 0 ? 0 : 1);
})();