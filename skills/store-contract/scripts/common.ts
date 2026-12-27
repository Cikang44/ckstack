import fs from "node:fs";

/** Shared by every store adapter: the error a store raises, and the id and list helpers. */
export class StoreError extends Error {}

/**
 * The itsaplan key, from the file the caller names (FR-151). The value goes to the adapter and nowhere else: no error
 * here quotes the file's content.
 */
export function readKey(file: string | undefined): string {
  if (!file) throw new StoreError("the itsaplan store needs a key file: --key-file <path>");
  let key: string;
  try {
    key = fs.readFileSync(file, "utf8").trim();
  } catch {
    throw new StoreError(`cannot read the key file ${file}`);
  }
  if (!key) throw new StoreError(`the key file ${file} is empty`);
  return key;
}

/** A list response: a bare array, or an object carrying its rows under `items` or `results`. */
export type ListBody<T = unknown> = T[] | { items?: T[]; results?: T[] } | null | undefined;

export const asList = <T = unknown>(body: ListBody<T>): T[] =>
  Array.isArray(body) ? body : (body?.items ?? body?.results ?? []);

export const idOf = (value: unknown): string | null => (value === null || value === undefined ? null : String(value));
