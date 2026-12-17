#!/usr/bin/env node
/**
 * Check that a study's quoted evidence still exists at its cited URL.
 *
 * The ledger stores a claim's source URL and a verbatim quote. Nothing else re-opens that URL after
 * the fact, so a run can ship a quote the page no longer contains, or a URL that no longer resolves.
 * The per-fact check lives in quote-check.js; this is the report over a whole ledger. The gate that
 * fails a run on these results is `validate-run.js --quotes`.
 *
 * Usage:
 *   validate-quotes.js --ledger <nodeId> [--store itsaplan --project KEY --base URL | --store files --store-dir DIR]
 *                      [--sample N] [--json]
 *
 * An itsaplan store is read through the store daemon (FR-108), which holds the project's key; this CLI reads no key.
 *
 * Exit codes: 0 no failed quotes, 1 some failed, 2 usage or read error.
 */
'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const args = process.argv.slice(2);
const arg = (name, fallback) => {
  const i = args.indexOf(`--${name}`);
  return i === -1 ? fallback : args[i + 1];
};
const flag = (name) => args.includes(`--${name}`);

const kind = arg("store");
if (kind !== "files" && kind !== "itsaplan") {
  console.error("choose a store: --store files --store-dir <folder>, or --store itsaplan --project <key> --base <url>");
  process.exit(2);
}
const ledgerId = arg('ledger');
const project = arg('project', process.env.ITSAPLAN_PROJECT ?? '');
const base = arg('base', process.env.ITSAPLAN_BASE ?? '');
if (kind === 'itsaplan' && !base) {
  console.error('the itsaplan store needs --base <origin> or ITSAPLAN_BASE');
  process.exit(2);
}
const storeDir = arg('store-dir');
const sample = Number(arg('sample', '0'));
const jsonOut = flag('json');

if (!ledgerId) {
  console.error('usage: validate-quotes.js --ledger <nodeId> [--store itsaplan --project KEY --base URL | --store files --store-dir DIR] [--sample N] [--json]');
  process.exit(2);
}

// FR-108: the tracker is reached through the store daemon, which holds the project's key. This CLI names and reads no key.
function daemonStore(project, base) {
  if (!project || !base) throw new Error('the itsaplan store needs --project and --base (the origin)');
  const home = process.env.CKSTACK_DAEMON_HOME ?? path.join(os.homedir(), '.ckstack', 'store-daemon');
  const config = path.join(home, 'config.json');
  const port = fs.existsSync(config) ? (JSON.parse(fs.readFileSync(config, 'utf8')).port ?? 47964) : 47964;
  const tokenFile = path.join(home, 'token');
  const token = fs.existsSync(tokenFile) ? fs.readFileSync(tokenFile, 'utf8').trim() : '';
  const call = async (tool, args) => {
    const response = await fetch(`http://127.0.0.1:${port}/mcp`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', accept: 'application/json', authorization: `Bearer ${token}` },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: tool, arguments: { ...args, store: { kind: 'itsaplan', project, base } } } }),
    }).catch((error) => {
      throw new Error(`the store daemon is not reachable on 127.0.0.1:${port}: ${error.message}; start it with bun skills/store-contract/scripts/store-daemon.ts`);
    });
    const reply = await response.json();
    if (reply.error) throw new Error(reply.error.message);
    if (!reply.result) throw new Error('the store daemon sent no result');
    if (reply.result.isError) throw new Error(reply.result.content[0].text);
    return JSON.parse(reply.result.content[0].text);
  };
  return {
    kind: 'itsaplan',
    describe: () => `itsaplan project ${project}`,
    listNotes: (nodeId) => call('store_list_notes', { nodeId: String(nodeId) }),
  };
}

(async () => {
  let facts;
  let checkFact;
  let FACT;
  try {
    const quote = await import(pathToFileURL(path.join(__dirname, 'quote-check.js')).href);
    ({ checkFact, FACT } = quote);
    const { openStore } = await import(pathToFileURL(path.join(__dirname, '..', '..', 'store-contract', 'scripts', 'study-store.ts')).href);
    const store = kind === 'files' ? await openStore({ kind, dir: storeDir }) : daemonStore(project, base);
    console.error(`store: ${store.describe()}`);
    const ledger = await store.listNotes(ledgerId);
    if (!ledger.complete) {
      console.error(`cannot certify ledger ${ledgerId}: the read is incomplete`);
      process.exit(2);
    }
    facts = ledger.notes
      .map((note) => {
        const m = note.body.match(FACT);
        return m ? { id: m[1], body: note.body } : null;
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
  for (const fact of facts) results.push(await checkFact(fact));

  const counts = results.reduce((acc, r) => ({ ...acc, [r.verdict]: (acc[r.verdict] ?? 0) + 1 }), {});
  const failed = results.filter((r) => r.verdict === 'failed');
  const uncheckable = results.filter((r) => ['no-quote', 'no-url'].includes(r.verdict));

  if (jsonOut) {
    console.log(JSON.stringify({ ledger: ledgerId, checked: results.length, counts, results }, null, 2));
  } else {
    for (const r of results) {
      if (r.verdict === 'failed') console.log(`FAIL ${r.id}: ${r.detail}${r.urls ? ` (${r.urls[0]})` : ''}`);
      else if (r.verdict === 'accepted') console.log(`ACCEPTED ${r.id}: ${r.detail}; triaged: ${r.reason}`);
      else if (r.verdict === 'no-quote') console.log(`TODO ${r.id}: no Quote field`);
      else if (r.verdict === 'no-url') console.log(`TODO ${r.id}: no URL in Sources`);
      else if (r.verdict === 'unverifiable') console.log(`SKIP ${r.id}: ${r.detail} (${r.url})`);
    }
    console.log(
      `\n${results.length} fact(s): ${counts.verified ?? 0} quote(s) verified at source, ` +
      `${failed.length} failed, ${counts.accepted ?? 0} accepted after triage, ` +
      `${counts.unverifiable ?? 0} unverifiable, ${uncheckable.length} not checkable, ` +
      `${counts['declared-none'] ?? 0} declared none.`,
    );
  }
  process.exit(failed.length === 0 ? 0 : 1);
})();
