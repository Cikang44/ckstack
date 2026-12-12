/** Shared by every store adapter: the error a store raises, and the id and list helpers. */
export class StoreError extends Error {}

export const asList = (body) => (Array.isArray(body) ? body : (body?.items ?? body?.results ?? []));
export const idOf = (value) => (value === null || value === undefined ? null : String(value));
