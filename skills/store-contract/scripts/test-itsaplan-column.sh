#!/usr/bin/env bash
# Oracle for the itsaplan column write: setState moves a node to the column of its contract state, through the move operation,
# and refuses an unknown state or a bad id before any move request. A fake upstream records every request; no request leaves this machine.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/column.mjs" <<'JS'
import path from "node:path";
import { pathToFileURL } from "node:url";
const [repo] = process.argv.slice(2);
const { itsaplanStore } = await import(pathToFileURL(path.join(repo, "skills/store-contract/itsaplan/adapter.ts")).href);
let fails = 0;
const expect = (name, ok) => { if (ok) console.log(`ok   ${name}`); else { console.log(`FAIL ${name}`); fails += 1; } };
const PROJECT = { id: 2, labels: [], columns: [
  { id: 7, stateType: "backlog" }, { id: 8, stateType: "unstarted" }, { id: 9, stateType: "started" },
  { id: 10, stateType: "completed" }, { id: 11, stateType: "canceled" } ] };
let posts = [];
const fakeFetch = async (url, init = {}) => {
  const u = String(url);
  if (u.endsWith("/api/mcp")) {
    const body = JSON.parse(init.body);
    return new Response(JSON.stringify({ jsonrpc: "2.0", id: body.id, result: { content: [{ type: "text", text: JSON.stringify(PROJECT) }] } }), { status: 200, headers: { "content-type": "application/json" } });
  }
  if (init.method === "POST") posts.push({ url: u, body: JSON.parse(init.body) });
  return new Response(JSON.stringify({}), { status: 200, headers: { "content-type": "application/json" } });
};
const store = () => itsaplanStore({ base: "https://itsaplan.example.invalid", scope: "APIPE", key: "fixture-key", fetchImpl: fakeFetch });

posts = []; await store().setState("272", "in-progress");
expect("in-progress moves the node to the started column (9) of project 2", posts.length === 1 && posts[0].url.endsWith("/api/issues/272/move") && posts[0].body.columnId === 9 && posts[0].body.projectId === 2);
posts = []; await store().setState("272", "todo");
expect("todo moves it to the unstarted column (8)", posts.length === 1 && posts[0].body.columnId === 8);
posts = []; await store().setState("272", "done");
expect("done moves it to the completed column (10)", posts.length === 1 && posts[0].body.columnId === 10);
posts = []; await store().setState("272", "canceled");
expect("canceled moves it to the canceled column (11)", posts.length === 1 && posts[0].body.columnId === 11);
posts = []; let refused = false;
try { await store().setState("272", "archived"); } catch (e) { refused = /no column for the state archived/.test(String(e.message)); }
expect("a state with no column is refused, and no move is sent", refused && posts.length === 0);
posts = []; refused = false;
try { await store().setState("../../admin/x", "todo"); } catch (e) { refused = /is not an itsaplan id/.test(String(e.message)); }
expect("a bad id is refused before any move request", refused && posts.length === 0);
process.exit(fails === 0 ? 0 : 1);
JS
if bun "$tmp/column.mjs" "$here"; then echo "itsaplan column write: green"; exit 0; fi
echo "itsaplan column write: failed"; exit 1
