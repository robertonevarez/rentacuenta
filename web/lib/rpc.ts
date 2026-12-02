/**
 * The API client: `POST {base}/rpc` with `{ path, args }` (aws/PORTING.md, "Wire protocol"). The
 * base is `NEXT_PUBLIC_API_URL` for local development against an API Gateway stage URL, and
 * "/api" otherwise: same origin through CloudFront.
 */
export const DEFAULT_API_BASE = "/api";

export function apiBase(env: Record<string, string | undefined> = process.env): string {
  const raw = env.NEXT_PUBLIC_API_URL?.trim();
  return (raw || DEFAULT_API_BASE).replace(/\/+$/, "");
}

/** A failed call. `code` is the app error code (Convex's ConvexError data, e.g. "YA_PAGADO"), else null. */
export class RpcError extends Error {
  readonly code: string | null;
  readonly status: number;

  constructor(message: string, code: string | null = null, status = 0) {
    super(message);
    this.name = "RpcError";
    this.code = code;
    this.status = status;
  }
}

export async function call<T = unknown>(
  path: string,
  args: Record<string, unknown> = {},
  options: { base?: string; signal?: AbortSignal; fetch?: typeof fetch } = {},
): Promise<T> {
  const doFetch = options.fetch ?? fetch;
  let response: Response;
  try {
    response = await doFetch(`${options.base ?? apiBase()}/rpc`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ path, args }),
      signal: options.signal,
    });
  } catch (cause) {
    if (cause instanceof DOMException && cause.name === "AbortError") throw cause;
    throw new RpcError(cause instanceof Error ? cause.message : "Network error");
  }

  let body: { status?: string; value?: unknown; errorMessage?: string; errorData?: unknown } | null = null;
  try {
    body = await response.json();
  } catch {
    // Not JSON (a gateway error page): handled below as a plain failure.
  }
  if (body?.status === "success") return body.value as T;
  const code = typeof body?.errorData === "string" ? body.errorData : null;
  throw new RpcError(body?.errorMessage ?? `HTTP ${response.status}`, code, response.status);
}
