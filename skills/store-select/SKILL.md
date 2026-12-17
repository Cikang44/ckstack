---
name: store-select
description: Choose the study or tracker store for this session, once, before any skill reads or writes it. Use at the start of any session that will use the study store (evidence-study, study-review, study-synthesis, ck-ship, ck-deliver, tasks-to-mvp, conductor, skill-evolution). Asks the user to pick itsaplan (with a project key) or a file store (with a folder), and makes that choice the store for every call in the session.
---

# Choose the store

The store is the user's choice, made once per session. No skill picks one, and no tool has a default.

## Steps

1. **Ask once per session.** Ask the user which store to use, with the question tool, and offer two options:
   - **itsaplan:** ask for the project key and the origin (for example https://<your-itsaplan-origin>). The store daemon holds the project's key, so the session asks for no key file and passes none.
   - **files:** ask for the folder. Suggest `.ckstack/` at the git root, and accept any folder the user names.
2. **Refuse to proceed without an answer.** If the user does not answer, stop. Do not fall back to a store from an earlier session, from a config file, or from a guess.
3. **Make the choice the store for every call in the session.** Pass the same store to every tool: `--store files --store-dir <folder>` or `--store itsaplan --project <key> --base <origin>` on the command line, and the `store` argument on every call to the store MCP server.
4. **Say which store is in use.** Each tool prints `store: <kind> <location>`. Quote that line when reporting a result, so the user can see where it was written.

## Rules

- Ask once per session. A second question in the same session needs a reason (the user changed their mind, or a different project is now in scope).
- The choice is for this session only. Nothing is written to a config file, so the next session asks again.
- The rules for reading and writing a chosen store are in [../store-contract/references/store-rules.md](../store-contract/references/store-rules.md), and the contract is in [../store-contract/references/store-contract.md](../store-contract/references/store-contract.md).
