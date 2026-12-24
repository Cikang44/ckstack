#!/usr/bin/env bash
# FR-128 (T-003): the store daemon links two items with a relates link, and a repeated request for the same link creates no second
# link. Tracker: the itsaplan adapter gets an injected fetch that answers get_issue with each issue's links in the live shape (an
# entry has id, kind, direction and the other issue, with its id and identifier), and records each link_issues call. link_issues'
# reply omits the link's details, as the live reply may, so the adapter reads the source back: the link must show there. A request
# for a link that already exists, in either direction, makes no link_issues call. A link that does not show on read-back fails the
# call, naming both items. An item is not linked to itself. Through the daemon, a worker's call to store_link_nodes is refused with
# -32001 and nothing runs.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(mktemp -d)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT

cat > "$tmp/link.mjs" <<'JS'
// argv: <repo root>
import path from "node:path";
import { pathToFileURL } from "node:url";

const [repo] = process.argv.slice(2);
const { itsaplanStore } = await import(pathToFileURL(path.join(repo, "skills/store-contract/itsaplan/adapter.ts")).href);
const { storeTool } = await import(pathToFileURL(path.join(repo, "skills/store-contract/scripts/store-tools.ts")).href);
const fail = (message) => {
  console.error(`FAIL: ${message}`);
  process.exit(1);
};
const check = (ok, message) => {
  if (!ok) fail(message);
};
/** The error a call rejects with, or null if it resolves. */
const errorOf = async (promise) => {
  try {
    await promise;
    return null;
  } catch (error) {
    return error;
  }
};

// A fake itsaplan. Each issue keeps its links as get_issue lists them: an entry for the other issue, with its kind, its direction
// (outward at the source, inward at the target) and the other issue's id and identifier. link_issues adds the link to both issues,
// unless `linkDropped` is set, and replies with no link details, as the live reply may.
const issues = new Map([
  [966, { id: 966, identifier: "APIPE-966", title: "Source", links: [] }],
  [967, { id: 967, identifier: "APIPE-967", title: "Target", links: [] }],
  [968, { id: 968, identifier: "APIPE-968", title: "Dropped", links: [] }],
]);
let linkDropped = false;
let nextLinkId = 700;
const events = []; // "link" for each link_issues call, "read:<id>" for each get_issue
const linkCalls = [];
const rpcReply = (id, result) =>
  new Response(`data: ${JSON.stringify({ jsonrpc: "2.0", id, result: { content: [{ type: "text", text: JSON.stringify(result) }] } })}\n`, {
    headers: { "content-type": "text/event-stream" },
  });
const fetchImpl = async (url, init = {}) => {
  const { pathname } = new URL(String(url));
  if (pathname !== "/api/mcp") return new Response("not found", { status: 404 });
  const { id, params } = JSON.parse(String(init.body));
  if (params.name === "get_issue") {
    events.push(`read:${params.arguments.issueId}`);
    const issue = issues.get(params.arguments.issueId);
    if (!issue) return new Response("no such issue", { status: 404 });
    return rpcReply(id, issue);
  }
  if (params.name === "link_issues") {
    events.push("link");
    linkCalls.push(params.arguments);
    const { issueId, kind, targetIssueId } = params.arguments;
    if (!linkDropped) {
      const linkId = nextLinkId++;
      issues.get(issueId).links.push({ id: linkId, kind, direction: "outward", issue: { id: targetIssueId, identifier: `APIPE-${targetIssueId}` } });
      issues.get(targetIssueId).links.push({ id: linkId, kind, direction: "inward", issue: { id: issueId, identifier: `APIPE-${issueId}` } });
    }
    return rpcReply(id, { success: true });
  }
  return new Response(`unexpected tool ${params.name}`, { status: 500 });
};
/** The relates links one issue shows to another. */
const relatesBetween = (from, to) => issues.get(from).links.filter((l) => l.kind === "relates" && l.issue.id === to).length;
const storeWith = () => itsaplanStore({ base: "https://itsaplan.test", scope: "APIPE", key: "test-key", fetchImpl });

// 1. FR-128: the first request makes the link, and the source is read back after the write and shows it. The two items then share one link.
const store = storeWith();
const first = await store.linkNodes("966", "967");
check(linkCalls.length === 1, `link_issues ran ${linkCalls.length} times, not once`);
check(linkCalls[0].issueId === 966 && linkCalls[0].kind === "relates" && linkCalls[0].targetIssueId === 967, `link_issues got ${JSON.stringify(linkCalls[0])}, not the source, kind relates and the target`);
const linkAt = events.indexOf("link");
check(events.slice(linkAt + 1).includes("read:966"), "the source was not read back after the link was made");
check(first.created === true, `the first request reports created ${first.created}, not true`);
check(first.linkId === String(issues.get(966).links[0].id), `the reply carries link ${first.linkId}, not the link the source shows`);
check(relatesBetween(966, 967) === 1 && relatesBetween(967, 966) === 1, "after the first request the two items do not share exactly one relates link");

// 2. A repeated request for the same link makes no second link_issues call, and its reply reports the link that exists.
const second = await store.linkNodes("966", "967");
check(linkCalls.length === 1, `a repeated request ran link_issues ${linkCalls.length} times in all, not once`);
check(second.created === false && second.linkId === first.linkId, `the repeated request replies ${JSON.stringify(second)}, not the existing link ${first.linkId} as not created`);
check(relatesBetween(966, 967) === 1 && relatesBetween(967, 966) === 1, "a repeated request left the two items with other than one relates link");

// 3. The same link asked the other way round, and through the tool's run, already exists: no link is made.
const reverse = await storeWith().linkNodes("967", "966");
check(reverse.created === false && reverse.linkId === first.linkId, `the link asked the other way replies ${JSON.stringify(reverse)}, not the existing link`);
const tool = storeTool("store_link_nodes");
check(tool.access === "lead", `store_link_nodes has access ${tool.access}, not lead`);
const viaTool = await tool.run(store, { source: "966", target: "967" });
check(viaTool.created === false && viaTool.linkId === first.linkId, `the tool replies ${JSON.stringify(viaTool)}, not the existing link as not created`);
check(linkCalls.length === 1, `the reverse request or the tool ran link_issues: ${linkCalls.length} calls in all`);

// 4. link_issues replies, but the link does not show on the read-back: the call fails, naming both items.
linkDropped = true;
const dropped = await errorOf(storeWith().linkNodes("966", "968"));
linkDropped = false;
check(dropped !== null && dropped.message.includes("966") && dropped.message.includes("968"), `a link that did not show on read-back was not reported, naming both items: ${dropped?.message}`);

// 5. An item is not linked to itself: refused before any call.
const before = linkCalls.length;
const self = await errorOf(storeWith().linkNodes("966", "966"));
check(self !== null && linkCalls.length === before, "an item was linked to itself, or the call ran link_issues");
console.log("tracker: store_link_nodes makes one relates link, reads it back, and makes none for a repeated request");
JS

bun "$tmp/link.mjs" "$here" || exit 1

# The daemon refuses a worker's call before anything runs. The store is a files store that does not exist: a refusal names
# inbox_return, and an accepted call would have failed differently.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
CKSTACK_DAEMON_HOME="$home" bun "$daemon" >"$tmp/d.log" 2>&1 &
for _ in $(seq 200); do grep -q "listening on" "$tmp/d.log" && break; kill -0 $! 2>/dev/null || break; sleep 0.1; done
port="$(sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$tmp/d.log")"
[ -n "$port" ] || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d.log"; exit 1; }
body='{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"store_link_nodes","arguments":{"store":{"kind":"files","dir":"/nonexistent"},"access":"worker","source":"966","target":"967"}}}'
curl -s --max-time 15 -o "$tmp/worker.json" -X POST -H "Authorization: Bearer $(cat "$home/worker-token")" -H "Content-Type: application/json" --data-binary "$body" "http://127.0.0.1:$port/mcp"
python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if "result" not in d and d.get("error", {}).get("code") == -32001 and "inbox_return" in d["error"]["message"] else 1)' "$tmp/worker.json" 2>/dev/null \
  || { echo "FAIL: a worker's store_link_nodes was not refused with -32001 naming inbox_return"; cat "$tmp/worker.json"; exit 1; }

echo "link two nodes (FR-128): the link is made and read back; a repeated request makes none; a worker is refused"
