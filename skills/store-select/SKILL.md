---
name: store-select
description: Choose the study or tracker store for this session, once, before any skill reads or writes it. Use at the start of any session that will use the study store (evidence-study, study-review, study-synthesis, ck-ship, ck-deliver, tasks-to-mvp, skill-evolution). Asks the user to pick itsaplan (with a project key) or a file store (with a folder), and makes that choice the store for every call in the session.
---

# Choose the store

The store is the user's choice, made once per session. No skill picks one, and no tool has a default.

## Steps

1. **Ask once per session.** Ask the user which store to use, with the question tool, and offer two options:
   - **itsaplan:** ask for the project key and the origin (for example https://<your-itsaplan-origin>). The store daemon holds the project's key, so the session asks for no key file and passes none.
   - **files:** ask for the folder. Suggest `.ckstack/` at the git root, and accept any folder the user names.
2. **Compare only when the user has not picked.** If the reply names one of the two stores, carry on without the comparison. If it asks which to use, says they are not sure, or answers with anything else, show this comparison in chat and ask again. Do not choose for them; if they ask for a recommendation, give one with its reason, from what they have told you about their work, and let them decide.

   | | itsaplan | files |
   |---|---|---|
   | Pros | One shared server, so several people and machines write without merging. Studies sit beside the project's tracked work. Facts can be linked to the items they cite. | Nothing to run or set up beyond a folder. Plain Markdown you can read and search by hand. Works offline. |
   | Cons | Needs an itsaplan project, its origin and a key held by the store daemon. Needs the server to be reachable. Each fact stored as an item adds to the project's issue list. | Trusted writers on one machine only. No backup or history unless you make one. Two copies merged through git can conflict. No parent-child fact items or links between items. |
   | Choose it when | several people work on the studies, or the project already uses itsaplan | one person on one machine, or a project with no tracker |

3. **Refuse to proceed without an answer.** If the user does not answer, stop. Do not fall back to a store from an earlier session, from a config file, or from a guess.
4. **Make the choice the store for every call in the session.** Pass the same store to every tool: `--store files --store-dir <folder>` or `--store itsaplan --project <key> --base <origin>` on the command line, and the `store` argument on every call to the store MCP server.
5. **Say which store is in use.** Each tool prints `store: <kind> <location>`. Quote that line when reporting a result, so the user can see where it was written.

## Rules

- Ask once per session. A second question in the same session needs a reason (the user changed their mind, or a different project is now in scope).
- The choice is for this session only. Nothing is written to a config file, so the next session asks again.
- The rules for reading and writing a chosen store are in [../store-contract/references/store-rules.md](../store-contract/references/store-rules.md), and the contract is in [../store-contract/references/store-contract.md](../store-contract/references/store-contract.md).
