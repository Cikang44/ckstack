# Plan: a shared store server and a session inbox

Source: `specs/session-inbox/spec.md` (FR-105 to FR-116). Requirements are not changed here.

## Design

**Trust model.** Every session runs as the owner's user, and the daemon runs as that user too. The daemon does not
try to tell this user's sessions apart, and it does not defend the key file against this user's processes. Two
things are enforced:

- The bearer token, and the peer, Host and Origin checks, keep out other users and web pages.
- Each call declares its access (`access`, default `lead`) and its name (`leadId` or `workerId`). The daemon records
  and enforces the role of the token a call presents. Each role has its own token (FR-118), so a worker that holds the
  worker token cannot write to a study store (FR-115). The access a call declares is no longer trusted.

The itsaplan key is read only by the daemon's code. Every path to the tracker goes through the daemon: its store
tools, its itsaplan tools, and the CLIs. The record is only as safe as that convention: a same-user process with the key file can write to the tracker directly (DEC-005), so the daemon enforces the record's rules, and nothing outside it does.

**Actors.** Each declared name, lead or worker, is an itsaplan agent user with its own key. The daemon creates the agent on the name's first route, holds its key in the daemon's home folder (mode 600), and makes each write for that name with that key, so the tracker records the actor (DEC-007). Keys are never printed. The daemon still picks the key from the declared name, so the actor is only as trustworthy as the declaration (DEC-006).

**Data shape.** The store folders keep their layout: nodes, notes, documents and the SQLite index. The itsaplan
mapping does not change. The daemon keeps its own home folder, given by `CKSTACK_DAEMON_HOME` (default
`~/.ckstack/store-daemon`), with:

- `config.json`: `port` (default 47964; 0 in tests, which picks a free port and writes it back), the itsaplan
  projects with their base origin and key file, the stores, and `leadTaskLimit` (default 4: the most tasks a lead runs at once). Read by the daemon only.
- `token`: the owner's bearer token, mode 600, created on first start with an exclusive create that does not
  follow symlinks. Every client reads it.
- `inbox/<leadId>/<taskId>--<taskState>--<first 12 hex digits of the text's SHA-256>.md`: one return. Frontmatter: leadId, workerId, taskId, taskState, state
  (`unread` or `read`), recordedAt. Body: the return text. Identical text for the same task and state is one file, so its existence is the repeat key. Different text is a different file, recorded as a reply (FR-113).
- Routed tasks are not kept here. A task is the store's existing `[Tn.m]` node, and routing is a note on that node (see Interfaces).
- `inbox-archive/<leadId>/`: a closed study's inbox folder. Closing moves the folder here and reopening moves it back. Nothing is deleted.

Names (`leadId`, `workerId`) match `[A-Za-z0-9_-]{1,64}`. A `taskId` is the task node's store id. The `[Tn.m]` tag is for people, and is never a key. Writes to the inbox take the
same folder lock as the files store. Routing and task state are written to the store, through its own write path.

**Task state.** A task's status is its tracker column: Backlog, Todo, In Progress, Done or Canceled. The lead moves it, and workers never do. Done stays with a human, as the tasks invariant already says. Routing is a note on the task node, and a return is a message in the inbox. Neither one is a status. A lead's running tasks are capped at `leadTaskLimit`. A task routed above the cap sits in Todo until `inbox_promote` moves it to In Progress.

**Interfaces.**

- `store-daemon.ts` listens on 127.0.0.1 at `port` and serves MCP over Streamable HTTP at `/mcp`. Each message is
  one POST with `Authorization: Bearer <token>`. Each reply is one `application/json` object, with no SSE stream.
  A notification gets `202` and no body. A GET gets `405`. The daemon issues no `Mcp-Session-Id`. It answers
  `initialize` with the protocol version that defines Streamable HTTP (2025-03-26 or later; confirm against the
  spec before S-004), handles `ping`, and refuses a later request whose `MCP-Protocol-Version` it does not support.
- On every request the daemon checks the peer address, which must be loopback, and the `Host` header, which must be
  `127.0.0.1:<port>` or `localhost:<port>`. It refuses any request with an `Origin` header and any request without
  the owner's token. A refused request runs nothing. If `port` is in use, the daemon exits and names the port. It
  never picks another port, because two servers would split the writes.
- **Validation.** Every JSON-RPC message and every tool's arguments are checked with Valibot schemas before any code
  runs. A message or argument that fails is refused with JSON-RPC error `-32602`, and nothing runs. Each tool's schema
  sits in `store-tools.ts` beside its access entry, and the JSON Schema that `tools/list` returns is generated from it
  (`@valibot/to-json-schema`), so each schema is written once. Names (`leadId`, `workerId`, `taskId`) and specialties are checked by the
  same schemas, so a name cannot reach a file path unchecked. The daemon has no schema for the proxied itsaplan tools,
  so it checks their envelope only, and the upstream API checks their arguments.
- Every tool has an access entry, and a tool with no entry is refused. Workers may call the store read tools,
  `inbox_return`, `inbox_tasks` and `inbox_wait`. Leads may call every tool. `inbox_list`, `inbox_read` and
  `inbox_ack` act only on the caller's own leadId.
- Each call may carry `access` (`lead` or `worker`). Omitted, it is `lead`, so existing callers are unchanged (FR-116). Inbox calls carry
  `leadId` or `workerId` as declared names.
- A specialty (`specialty`, lowercase letters and hyphens) is the worker's job. Each specialty has a brief profile in `skills/conductor/profiles/`. A specialty never changes access: the access table is read by `access` alone, so a profile cannot widen what a worker may call.
- Writes to notes and documents, and every itsaplan write tool, are lead-only. Writes run one at a time per store
  through a queue the daemon holds: a write waits for earlier writes on the same store, bounded at 30 seconds, and
  is refused after that. The bound covers the write in progress as well as the wait, and every upstream call has an abort timeout. Reads do not take the queue, so a waiting lead does not block a writer.
- The daemon serves the store tools unchanged, the itsaplan tools of each configured project (forwarded to that
  project's API with the daemon's key), and `inbox_route`, `inbox_tasks`, `inbox_return`, `inbox_list`,
  `inbox_read`, `inbox_ack` and `inbox_wait`.
- The `store` argument keeps its shape. For itsaplan, `keyFile` is ignored, and `base` must equal the configured
  origin for that project, or the call is refused. `dir` is taken as given: it is the owner's own path.
- `inbox_route` appends a routing note to the task's node: `routed: worker=<workerId> lead=<leadId> specialty=<name>`. A route without a specialty is refused. The first route sets the owning lead, and a route from any other lead is refused. A route names a task node that exists and is not Canceled. A route above the lead's `leadTaskLimit` is recorded in Todo, and the result says `queued`. Otherwise the task moves to In Progress, and the result says `started`.
- `inbox_promote` moves the oldest queued task of the caller's lead to In Progress when a slot is free, and returns it, so the conductor can start its worker. Lead only.
- `inbox_wait` takes `taskIds` (default: every task routed to the caller's lead) and `timeoutMs` (default 30000,
  max 45000). It re-reads the lead's inbox every 500 ms until every listed task has a return. On timeout it returns
  the tasks still pending, each with its latest hold reason if it has one, and `next: "call inbox_wait again"`, as T3's `t3_thread_wait` does. It keeps no state
  between reads.
- `inbox_read` returns a return's text and changes nothing. `inbox_ack` sets its state to `read`, and is called
  only after the store note that recorded the return exists. It takes that note's id, and the daemon checks the note before it sets `read`.
- A return may carry taskState `held` and a `reason` (`usage-limit`, `sign-in`, `server-busy` or `agent-restarting`). A held return frees the lead's slot, and it does not end the wait: the task stays pending, with its reason.
- A lead corrects a running task by appending a note on its node that begins `for: <workerId>`. A worker reads the notes on its own task with the store read tools between steps. A worker that cannot read them is cancelled and reassigned (FR-117).
- `store-mcp.ts` becomes a stdio shim. It reads `port` from `config.json` and the token from `token`, and forwards
  each line as one POST. It opens no store and reads no key.
- `inbox.ts` is the command line for workers and leads: `route`, `promote`, `return`, `list`, `read --to <file>`, `ack --note <id>`, `wait`, `archive`, `restore`. The
  `read --to` form reads the return, writes it to the file. It does not acknowledge; `ack` does, after the store write. It takes the
  token and the declared names the same way the shim does.
- `inbox_list` pages, 100 to a page, with a cursor. `archive` moves a closed study's inbox folder to `inbox-archive/<leadId>/`, and `restore` moves it back. `archive` refuses while any return is unread, so no return is lost (FR-112). Nothing is deleted.

**Not doing.**

- Launching worker sessions. The host starts them. Routing and waiting are the daemon's.
- Worker-to-worker delegation. Only the owning lead routes, so work stays one level deep, and no origin field is kept.
- Per-session tokens, or any way to deliver a per-run environment to a session. The owner decided there is no extra
  mechanism, so the daemon identifies callers by their declared names.
- Defending the key file against this user's processes. The daemon runs as the owner's user, as every session does.
- Running the daemon outside the owner's user session. S-014 runs it as a user service.
- Server-side fact deduplication on itsaplan. The FR-105 check runs on the files store only.
- Changing the store's formats, or adding a store kind. Routing notes and column moves are ordinary writes of existing kinds.
- Valibot schemas for the proxied itsaplan tools. The upstream API checks their arguments.

**Decided by the owner, and what it means for the spec.**

- **Key custody: same user.** The key file stays readable by the owner's user, and that is accepted. The plan
  guarantees only that the daemon's code reads it. FR-108 says the key is read "by no session", so it needs
  spec-evolution. This plan does not change the requirement.
- **Per-role tokens (DEC-006, reopened 2026-12-22).** The daemon issues a lead token and a worker token (FR-118). The token a call
  presents decides its role. The owner's direction is approved; the requirement text is pending written acceptance.
- **The itsaplan registration routes through the daemon** (S-006). The bridge stops being a session-facing server
  and becomes the daemon's upstream client.

**Rollback.** Stop the daemon and revert S-003 through S-006 together. The shim depends on the shared tool module,
the access table and key custody, so reverting only the shim would leave the new tool module in place and break
itsaplan callers that pass a `keyFile`. The stores then open in-process, as before. Each skill step (S-011, S-012)
reverts with its own commit, and its skill goes back to the chat and file hand-offs it uses now. The store formats
are unchanged, so no data migration is needed. Inbox folders are plain files and can be deleted. Routing notes stay in the store as ordinary notes. Agents the daemon created stay in the tracker, and can be removed with `delete_ai_agent`.

**Order.** The lock and rollback fixes come first, because every later step writes through the store. The shared
tool table and the daemon follow, so the daemon and the shim cannot drift apart. Key custody moves the tracker
behind the daemon before the inbox is built. The inbox comes next, then the access entries for the remaining writes.
The controls follow the inbox. The skill steps come after them, because they call the inbox. Supervision comes last.

## Steps

- **S-001** Files-store writes wait for the folder lock, bounded at 30 seconds, instead of being refused. The wait
  is asynchronous, so the daemon's event loop keeps running. A lock file is created with its pid already in it
  (written to a temporary file and hard-linked into place), so a waiter never reads an empty lock. The open-time
  index rebuild runs under the same lock with a busy timeout.
  - satisfies: FR-106, FR-107
  - files: skills/store-contract/files/adapter.ts, skills/store-contract/scripts/test-store-writer-queue.sh, skills/store-contract/scripts/test-store-open-under-write.sh
  - check: `bash skills/store-contract/scripts/test-store-writer-queue.sh && bash skills/store-contract/scripts/test-store-open-under-write.sh && bun skills/store-contract/scripts/study-store.ts --self-test`

- **S-002** A write that fails after its file is written puts back the file's previous bytes, or removes the new file
  if none existed, and removes the index rows it wrote. A test-only fault hook in the adapter makes a write fail at a
  chosen point. A tracker write carries a request key in its note body. Before a retry, the adapter looks for that key on the node, and does not write again if it is there. The test injects the adapter's fetch, so it can make a write land and then report failure.
  - satisfies: FR-110
  - files: skills/store-contract/files/adapter.ts, skills/store-contract/itsaplan/adapter.ts, skills/store-contract/scripts/test-store-failed-write.sh
  - check: `bash skills/store-contract/scripts/test-store-failed-write.sh`

- **S-003** The store tool table and its dispatch move to a shared module, and each tool entry carries its access and its Valibot input schema (the packages `valibot` and `@valibot/to-json-schema` are added), with
  no change in behaviour. The existing MCP tests run against the moved code.
  - satisfies: FR-116
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-mcp.ts, package.json
  - check: `bun skills/store-contract/scripts/study-store.ts --self-test && bash scripts/test-store-mcp.sh && bash scripts/test-mcp-store-arg.sh`

- **S-004** A store daemon serves the stores over MCP on loopback. It checks the peer address, Host and Origin on every request, and checks the bearer token against the two role tokens (FR-118). A token issued to no role is refused before any tool runs. It refuses a tool with no access entry, pins the protocol version, handles `ping`, validates every message and argument with Valibot before anything runs, queues writes per store, and its 30-second bound covers a write in progress as well as one waiting. Every upstream call has an abort timeout. It exits naming the port if the port is in use. The test starts the daemon on a temporary home with port 0, presents a token issued to no role, and uses a test-only bind option to start it on a non-loopback address, so the peer rule is exercised.
  - satisfies: FR-109
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-server-access.sh, skills/store-contract/scripts/test-args-validate.sh
  - check: `bash skills/store-contract/scripts/test-server-access.sh && bash skills/store-contract/scripts/test-args-validate.sh`

- **S-005** The stdio store server forwards every MCP message to the daemon as one POST, with the token of the role its registration names (S-015), after checking each line against the same Valibot schemas. Two such servers writing one store report results that match it. The existing MCP tests start a daemon on a temporary home before they run.
  - satisfies: FR-105
  - files: skills/store-contract/scripts/store-mcp.ts, skills/store-contract/scripts/test-store-concurrency.sh, scripts/test-store-mcp.sh, scripts/test-mcp-store-arg.sh
  - check: `bash skills/store-contract/scripts/test-store-concurrency.sh && bash scripts/test-store-mcp.sh && bash scripts/test-mcp-store-arg.sh`

- **S-006** Key custody moves behind the daemon. The daemon takes each itsaplan project's key and base from
  `config.json`, and refuses a caller's `base` that differs. It also holds the agent key for each declared name (DEC-007). Before anything depends on it, the step checks that agent creation returns a key the daemon can store, using one test agent that is then deleted. It serves each project's itsaplan tools, so the T3
  itsaplan registration points at the daemon, and the bridge becomes its upstream client. The CLIs that read the key
  (`post-facts.js`, `validate-run.js`, `check-study.ts`, `check-boundary.ts`, `build-index.ts`) use the daemon
  instead. The runbook's key handling (the shell export, the key in curl's arguments, the `--key-file` flags) is
  removed. Owner step: the T3 registration is changed with `t3_mcp_server_update`.
  - satisfies: FR-108
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/itsaplan-mcp-bridge.ts, skills/evidence-study/scripts/post-facts.js, skills/evidence-study/scripts/validate-run.js, skills/store-contract/scripts/check-study.ts, skills/store-contract/scripts/check-boundary.ts, skills/store-contract/scripts/build-index.ts, skills/evidence-study/references/runbook.md, skills/store-contract/scripts/test-key-custody.sh
  - check: `bash skills/store-contract/scripts/test-key-custody.sh`

- **S-007** Routing and returns. `inbox_route` appends a routing note to the task's store node, naming the worker and the owning lead (the first route sets the owner), and
  `inbox_return` records a return only for a task routed to the caller. A return is written to a temporary file and
  hard-linked into place, so it is either whole or absent. A second return with the same task and taskState is
  recorded once and marked as a repeat. A return with the same task and taskState but different text is recorded as a reply to the first (FR-113). taskState is the state the worker reports, such as `done` or `failed`. The first route for a name creates its itsaplan agent if it has none (DEC-007). A route above the lead's `leadTaskLimit` is recorded in Todo, and `inbox_promote` starts it when a slot frees. A return, a held return or a cancel frees a slot. A held return is recorded like any other return, with its reason (scenario 1).
  - satisfies: FR-111, FR-113, FR-114
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-return.sh, skills/store-contract/scripts/test-inbox-repeat.sh, skills/store-contract/scripts/test-inbox-queue.sh
  - check: `bash skills/store-contract/scripts/test-inbox-return.sh && bash skills/store-contract/scripts/test-inbox-repeat.sh && bash skills/store-contract/scripts/test-inbox-queue.sh`

- **S-008** Listing and waiting. A worker's `inbox_tasks` lists only the task nodes whose latest routing note names it. A store list that reports itself incomplete is an error, not an empty list. `inbox_list` and `inbox_wait` act on
  the caller's lead. `inbox_wait` takes a bounded timeout (30 s default, 45 s max), re-reads the inbox every 500 ms,
  and returns `next` on timeout, so the lead calls again. It keeps no state and does not take the write queue. Its result carries each pending task's hold reason, and the archive and restore of a study's inbox are checked here.
  - satisfies: FR-114
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-route.sh, skills/store-contract/scripts/test-inbox-archive.sh
  - check: `bash skills/store-contract/scripts/test-inbox-route.sh && bash skills/store-contract/scripts/test-inbox-archive.sh`

- **S-009** Restarts. Unread returns survive a restart of the daemon. The daemon holds no inbox state in memory.
  `inbox_ack` sets the read state under the lock, only after the store note that recorded the return exists. `inbox.ts read --to` saves the text and does not acknowledge.
  - satisfies: FR-112
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/test-inbox-restart.sh
  - check: `bash skills/store-contract/scripts/test-inbox-restart.sh`

- **S-010** Access on writes, keyed by role. Every note, document and itsaplan write tool has a lead-only entry in the access table, and each denial is tested. A call that presents the worker token is refused every lead-only tool, whatever access it declares, and its result goes to the inbox through `inbox_return`. A call that presents the lead token is accepted as before (FR-116). The access a call declares is recorded and no longer decides the role (FR-118). A specialty never changes access: a `qa` worker is refused the same way.
  - satisfies: FR-115
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-store-worker-refused.sh
  - check: `bash skills/store-contract/scripts/test-store-worker-refused.sh`

- **S-011** Evidence-study workers return through the inbox. A worker declares `access: worker` and its `workerId`, and
  calls `inbox_return` with its finding. The lead waits with a bounded `inbox_wait`, then saves the return into its
  `WS*.md` file with `inbox.ts read --to`, records it in the store with `post-facts`, and only then acknowledges it with the resulting note id. The in-band return in `SKILL.md` and
  `t3-runtime.md` is replaced: a worker that cannot reach the daemon reports the failure in its reply and records no
  finding. The check round-trips one finding through a temporary daemon; the skill text is checked by review.
  - satisfies: FR-111, FR-114
  - files: skills/evidence-study/SKILL.md, skills/evidence-study/references/runbook.md, skills/evidence-study/references/t3-runtime.md, skills/evidence-study/scripts/test-inbox-evidence.sh
  - check: `bash skills/evidence-study/scripts/test-inbox-evidence.sh`

- **S-012** The conductor routes each task and tells the worker its access, specialty and name. It calls `inbox_route` with the
  declared leadId and workerId, which appends the routing note and returns `started` or `queued`. The conductor starts the worker on `started`, and calls `inbox_promote` when a slot frees, to start a queued task. The worker's brief states `access: worker`, its `specialty` and its workerId, and loads that specialty's profile from `skills/conductor/profiles/`. The first profiles are `engineer` and `qa`. The lead waits with a
  bounded `inbox_wait` and calls again on `next`. The check runs route, a worker's return and a refused worker write
  on a temporary daemon; the conductor text is checked by review.
  - satisfies: FR-114
  - files: skills/conductor/SKILL.md, skills/conductor/references/t3-code.md, skills/conductor/profiles/engineer.md, skills/conductor/profiles/qa.md, skills/conductor/scripts/test-inbox-launch.sh
  - check: `bash skills/conductor/scripts/test-inbox-launch.sh`

- **S-013** Controls on routed tasks. The lead cancels a task by moving its column to Canceled. A cancelled task is listed to no worker, and a return for it is refused. Reassign is a second route by the owning lead: the second worker's list then names the task, and a return from the first worker is refused. A due date is set on the task node, and the wait reports the task as overdue once the date has passed.
  - satisfies: FR-117
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-controls.sh
  - check: `bash skills/store-contract/scripts/test-inbox-controls.sh`

- **S-014** The daemon runs as a systemd user service, so it starts with the owner's session and restarts after a failure. When the daemon is not reachable, the shim's error names the start command. Unread returns survive the restart.
  - satisfies: FR-112
  - files: skills/store-contract/scripts/store-daemon.service, skills/store-contract/scripts/store-mcp.ts, skills/store-contract/scripts/test-daemon-service.sh
  - check: `bash skills/store-contract/scripts/test-daemon-service.sh`

- **S-015** Two tokens, one per role. At start the daemon writes a lead token and a worker token, each in its own file with mode 600, in its home folder. The existing `token` file stays equal to the lead token, so the lead registration is unchanged. A call's role is the role of the token it presents, read on each request. The shim takes its token file from its registration (`--token-file`), so a lead registration names the lead token file and a worker registration names the worker token file. A `rotate` command replaces one role's token and leaves the other untouched. The shim sends only the token it was given.
  - satisfies: FR-118
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/store-mcp.ts, skills/store-contract/scripts/test-role-tokens.sh
  - check: `bash skills/store-contract/scripts/test-role-tokens.sh`

## Decided by the owner

- An itsaplan agent per declared name, lead and worker, is the author of each tracker write (DEC-007). Worker names are per specialty, so one agent serves every dispatch of that specialty.
- The access field is `access`, with values `lead` and `worker`. `role` is not used for access, and a specialty is the worker's job.
- Retried tracker writes land once (DEC-008; FR-110 modified).
- Corrections are keyed on content (DEC-009; FR-113 modified).
- Cancel, reassign and due dates are a requirement (DEC-010; FR-117 added).
- The daemon runs as a systemd user service (S-014).
- Five openbot-inspired scenarios are taken on at plan level: hold reasons (S-007, S-008), a per-lead task limit with queued tasks in Todo (S-007), corrections as notes on the task (Interfaces), flat delegation (Not doing), and archive on study close (S-008).
- Open, and needing spec deltas: worker heartbeats with interrupted tasks (openbot scenario 5), and per-name store scope (scenario 6).

The spec delta is `changes/2026-12-17-author-retries-corrections-controls.md`. It is merged into `spec.md` and waits for the owner's acceptance before the lock is refreshed.
