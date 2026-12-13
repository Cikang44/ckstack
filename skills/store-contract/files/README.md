# The files solution

A folder of Markdown files, with a SQLite index derived from them. Choose it for a project without a tracker, or to keep a study in the repository. It is local and single-writer.

Code: `adapter.ts` in this folder, TypeScript on `bun:sqlite` and Drizzle; its table definitions are in `schema.ts`. Its operations are in [../references/store-contract.md](../references/store-contract.md), section 4.

## Layout

| Path | Holds |
|---|---|
| `study-store.json` | the folder marker: format and creation time |
| `nodes/<id>.md` | a node: frontmatter (id, identifier, title, parent, labels, archived), body |
| `notes/<nodeId>/<id>.md` | a note: frontmatter (id, nodeId, seq, replyTo, createdAt), body. Created exclusively, so notes stay append-only |
| `documents/<id>.md` | a document: frontmatter (id, title, parent, version), text |
| `index.sqlite` | the derived index: an FTS5 trigram table over the bodies, plus entries and labels |
| `.lock` | the pid of the one writer, while a write is in progress |

## The index

The index is a cache of the files. It records a hash of each file. When the store opens, changed files are reindexed and deleted files are dropped. If the index is deleted, it is rebuilt from the files. Searches use the index; reads of one item use its file.

## Where it lives

By default, `.ckstack/` at the git root, or in the working directory outside git. The folder is created only by an explicit `--init`, a seed, or the user's answer to the prompt. It is never created silently.

## Limits

- One writer per folder. A second writer is refused while the lock is held.
- The index is rebuilt on open when files changed, so a large folder pays that cost once.
- The index is opened with `bun:sqlite`, so the store runs under Bun.
