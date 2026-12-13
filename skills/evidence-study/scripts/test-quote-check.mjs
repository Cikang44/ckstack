// Tests for quote-check.js (DF18). Run: node --test skills/evidence-study/scripts/test-quote-check.mjs
// fetch is stubbed, so these tests need no network.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { checkFact, normalise } from './quote-check.js';

const realFetch = globalThis.fetch;
const stubPage = (body, { status = 200, type = 'text/plain; charset=utf-8' } = {}) => {
  globalThis.fetch = async () => new Response(body, { status, headers: { 'content-type': type } });
};
const fact = (quote, url = 'https://example.test/page.txt') => ({
  id: 'F1',
  body: `- **Sources:** ${url} (accessed 2026-12-13)\n- **Quote:** "${quote}"\n`,
});

test.after(() => { globalThis.fetch = realFetch; });

// --- quote characters (the wave-2 defect) ---

test('normalise treats straight double and single quotes as the same character', () => {
  assert.equal(normalise(`roleDefinition: z.string().min(1, "Role definition is required")`),
               normalise(`roleDefinition: z.string().min(1, 'Role definition is required')`));
});

test('a quote whose inner quote characters differ from the page is verified', async () => {
  stubPage('roleDefinition: z.string().min(1, "Role definition is required"),\n'.repeat(3));
  const r = await checkFact(fact(`roleDefinition: z.string().min(1, 'Role definition is required')`));
  assert.equal(r.verdict, 'verified');
});

test('normalise still changes no words: a real wording difference fails', () => {
  assert.notEqual(normalise(`the role is required`), normalise(`the role is optional`));
});

// --- plain-text pages (the F16.2 blind spot) ---

test('a short plain-text page without the quote fails (it is readable, not client-rendered)', async () => {
  stubPage('Just a README.\nNothing about the quote here.\n');
  const r = await checkFact(fact('a sentence the page never says'));
  assert.equal(r.verdict, 'failed');
});

test('a short HTML page with little text is still unverifiable (likely client-rendered)', async () => {
  stubPage('<!doctype html><html><body><div id="app"></div><script src="x.js"></script></body></html>',
           { type: 'text/html' });
  const r = await checkFact(fact('a sentence the page never says', 'https://example.test/app'));
  assert.equal(r.verdict, 'unverifiable');
});

test('a long HTML page without the quote fails', async () => {
  const prose = 'word '.repeat(1500);
  stubPage(`<!doctype html><html><body><p>${prose}</p></body></html>`, { type: 'text/html' });
  const r = await checkFact(fact('a sentence the page never says', 'https://example.test/long'));
  assert.equal(r.verdict, 'failed');
});

test('a verified quote on a plain-text page stays verified', async () => {
  stubPage('line one\nthe exact sentence is here\n');
  const r = await checkFact(fact('the exact sentence is here'));
  assert.equal(r.verdict, 'verified');
});

test('a 404 source fails as gone', async () => {
  stubPage('not found', { status: 404 });
  const r = await checkFact(fact('anything'));
  assert.equal(r.verdict, 'failed');
});
