# The files solution

A folder of Markdown files, with a SQLite index derived from them. Choose it for a project without a tracker, or to keep a study in the repository. It is local and single-writer.

Code: `adapter.ts` in this folder, TypeScript on `bun:sqlite` and Drizzle; its table definitions are in `schema.ts`. Its operations are in [../references/store-contract.md](../references/store-contract.md), section 4.

## Layout

| Path | Holds |
|---|---|
| `study-store.json` | the folder marker: format and creation time |
| `nodes/<id>.md` | a node: frontmatter (id, identifier, title, parent, labels, archived), body |
| `notes/<nodeId>/<id>.md` | a note: frontmatter (id, nodeId, seq, replyTo, createdAt, author), body. The id is `<nodeId>-<seq>-r<8 hex>`; notes written before the suffix keep `<nodeId>-<seq>`. Created exclusively, so notes stay append-only |
| `documents/<id>.md` | a document: frontmatter (id, title, parent, version), text |
| `index.sqlite` | the derived index: an FTS5 trigram table over the bodies, plus entries and labels |
| `.lock` | the pid of the one writer, while a write is in progress |

## The index

The index is a cache of the files. It records a hash of each file. When the store opens, changed files are reindexed and deleted files are dropped. If the index is deleted, it is rebuilt from the files. Searches use the index; reads of one item use its file.

## Where it lives

By default, `.ckstack/` at the git root, or in the working directory outside git. The folder is created only by an explicit `--init`, a seed, or the user's answer to the prompt. It is never created silently.

## Warning: sharing a store between people, machines or branches

The files store assumes trusted writers on one machine. The lock protects only writers that use the same folder on the same machine, and nothing here merges two copies. If a store is committed and two copies are merged:

- New notes keep both sides: each file name has a random suffix. Two notes can still have the same sequence number; they are then ordered by time.
- Each note records its author: `CKSTACK_AUTHOR`, else git's `user.name`, else the operating system's user. Through the store daemon that is the daemon's user, not the caller. It is a label, not a proof of identity.
- **A file with unresolved conflict markers is refused:** the store does not open until it is resolved.
- Two nodes or documents given the same id on both sides conflict in git. Two facts can end up with the same ID; `validate-run` reports this.
- Edits to different parts of one document merge with no sign that two writers made them.

Prefer one folder that every branch and worktree reaches with `--store-dir`. If two people or machines must share a copy through git: give each study one owner, pull before writing and push after, leave `index.sqlite` and `.lock` out, resolve every conflict, then run `validate-run`. Do not put a store in a synced folder such as Dropbox or OneDrive: the lock does not reach across machines. For people who write at the same time, use the itsaplan store.

## Limits

- One writer at a time per folder. A second writer waits up to 30 seconds for the lock, then fails.
- The index is rebuilt on open when files changed, so a large folder pays that cost once.
- The index is opened with `bun:sqlite`, so the store runs under Bun.
