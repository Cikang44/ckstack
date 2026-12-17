/**
 * The itsaplan upstream client (S-006, FR-108). The store daemon imports it and serves each configured project's itsaplan
 * endpoint, `<origin>/api/mcp` (JSON-RPC over HTTP POST), through it: one message goes to the origin with the daemon's key
 * as the x-api-key header, and its reply comes back. The key is held by the daemon and sent to that origin only. It is never
 * returned, logged or put in an error. The caller passes the fetch, so the daemon's abort timeout covers every call. This
 * module has no side effects when imported: it reads no file and starts no server.
 */
export interface Upstream {
  readonly origin: string;
  readonly key: string;
  readonly fetch: typeof fetch;
}

type Message = Record<string, unknown>;

/** A configured base, as the origin: no trailing slash and no /api suffix. */
export const originOf = (base: string): string => base.replace(/\/+$/, "").replace(/\/api$/, "");

const failure = (id: unknown, message: string): Message => ({ jsonrpc: "2.0", id, error: { code: -32000, message } });

/** The JSON-RPC messages one upstream response carries: a JSON body, or the `data:` lines of an event stream. */
async function messagesOf(response: Response): Promise<Message[]> {
  const text = await response.text();
  if (!text.trim()) return [];
  if ((response.headers.get("content-type") ?? "").includes("text/event-stream")) {
    return text
      .split("\n")
      .filter((line) => line.startsWith("data:"))
      .map((line) => line.slice(5).trim())
      .filter(Boolean)
      .map((json) => JSON.parse(json));
  }
  return [JSON.parse(text)];
}

/**
 * Forwards one message and returns its reply, or null for a notification, which gets none. A request that upstream cannot
 * answer gets a JSON-RPC error, so the caller does not wait; a notification that fails is dropped.
 */
export async function forward(upstream: Upstream, message: Message): Promise<Message | null> {
  const isRequest = "id" in message;
  const id = message.id;
  let response: Response;
  try {
    response = await upstream.fetch(`${upstream.origin}/api/mcp`, {
      method: "POST",
      headers: {
        "x-api-key": upstream.key,
        "Content-Type": "application/json",
        Accept: "application/json, text/event-stream",
      },
      body: JSON.stringify(message),
    });
  } catch (error) {
    if (!isRequest) return null;
    const { code, name } = error as NodeJS.ErrnoException;
    return failure(id, `itsaplan unreachable: ${code ?? name}`);
  }
  if (!isRequest) return null;
  if (!response.ok) return failure(id, `itsaplan answered HTTP ${response.status}`);
  try {
    const replies = await messagesOf(response);
    return replies.find((reply) => reply.id === id) ?? failure(id, "itsaplan sent no reply to this request");
  } catch {
    return failure(id, "itsaplan sent a reply that is not JSON-RPC");
  }
}
