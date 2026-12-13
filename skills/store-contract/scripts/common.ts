/** Shared by every store adapter: the error a store raises, and the id and list helpers. */
export class StoreError extends Error {}

/** A list response: a bare array, or an object carrying its rows under `items` or `results`. */
export type ListBody<T = unknown> = T[] | { items?: T[]; results?: T[] } | null | undefined;

export const asList = <T = unknown>(body: ListBody<T>): T[] =>
  Array.isArray(body) ? body : (body?.items ?? body?.results ?? []);

export const idOf = (value: unknown): string | null => (value === null || value === undefined ? null : String(value));
