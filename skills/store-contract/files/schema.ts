// Drizzle table definitions for the files store's derived index (see the index section of adapter.js).
//
// These match the CREATE TABLE statements in adapter.js column for column, so a query built with them reads the
// index the adapter writes. The adapter still creates the tables with its own DDL: this file describes the tables,
// it does not create them. The FTS5 table (`fts`) is not modelled here. Its MATCH queries stay raw SQL through the
// sql template, per DEC-004 in specs/code-structure/spec.md.

import { integer, primaryKey, sqliteTable, text } from "drizzle-orm/sqlite-core";

/** Nodes, documents and notes, one row each, keyed by kind and id. */
export const entries = sqliteTable(
  "entries",
  {
    kind: text("kind"),
    id: text("id"),
    parent: text("parent"),
    title: text("title"),
    version: integer("version"),
    hash: text("hash"),
    archived: integer("archived").default(0),
    state: text("state"),
    initiative: text("initiative"),
  },
  (t) => [primaryKey({ columns: [t.kind, t.id] })],
);

/** The labels of each entry: one row per (kind, id, label). */
export const labels = sqliteTable(
  "labels",
  {
    kind: text("kind"),
    id: text("id"),
    label: text("label"),
  },
  (t) => [primaryKey({ columns: [t.kind, t.id, t.label] })],
);
