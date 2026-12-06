const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
  "Content-Type": "application/json",
};

class ApiError extends Error {
  constructor(readonly status: number) {
    super("Supabase request failed");
  }
}

export function deletionHandler(
  base: string,
  publicKey: string,
  serviceKey: string,
  requestFetch: typeof fetch = fetch,
) {
  function json(status: number, data: Record<string, unknown>) {
    return new Response(JSON.stringify(data), { status, headers });
  }

  async function api(
    path: string,
    key: string,
    method = "GET",
    body?: unknown,
    token = key,
  ) {
    const result = await requestFetch(base + path, {
      method,
      headers: { apikey: key, Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(10_000),
    });
    if (!result.ok) throw new ApiError(result.status);
    const value = await result.text();
    return value ? JSON.parse(value) : null;
  }

  const rpc = (name: string, body: Record<string, string>) =>
    api(`/rest/v1/rpc/${name}`, serviceKey, "POST", body);

  return async (request: Request) => {
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
    if (request.method !== "POST") return json(405, { status: "method_not_allowed" });

    let body;
    try {
      if (Number(request.headers.get("Content-Length")) > 4096) {
        return json(413, { status: "invalid_request" });
      }
      const raw = await request.text();
      if (raw.length > 4096) return json(413, { status: "invalid_request" });
      body = JSON.parse(raw);
      if (!body || typeof body !== "object" || Array.isArray(body)) throw new Error();
    } catch {
      return json(400, { status: "invalid_request" });
    }

    if (body.action === "status") {
      if (typeof body.request_id !== "string" || !uuid.test(body.request_id)) {
        return json(400, { status: "invalid_request" });
      }
      try {
        const status = await rpc("account_deletion_status", { p_id: body.request_id });
        return json(status ? 200 : 404, { status: status ?? "not_found" });
      } catch {
        return json(503, { status: "unavailable" });
      }
    }

    if (body.action !== "delete" || body.confirm !== true ||
        typeof body.password !== "string" || !body.password || body.password.length > 1024) {
      return json(400, { status: "invalid_request" });
    }

    const authorization = request.headers.get("Authorization");
    if (authorization && body.email !== undefined) {
      return json(400, { status: "invalid_request" });
    }
    let userId: string;
    try {
      // Flutter sends the active session. The public form authenticates by email.
      const sessionUser = authorization || body.email === undefined
        ? await api("/auth/v1/user", publicKey, "GET", undefined, authorization?.replace(/^Bearer /i, "") ?? "")
        : null;
      let email = sessionUser?.email ?? body.email;
      if (typeof email !== "string" || email.length > 320) {
        return json(401, { status: "invalid_credentials" });
      }
      email = email.trim().toLowerCase();
      const result = await api("/auth/v1/token?grant_type=password", publicKey, "POST", {
        email,
        password: body.password,
      });
      userId = result?.user?.id;
      if (typeof userId !== "string" || !uuid.test(userId) ||
          (sessionUser && userId !== sessionUser.id)) {
        return json(401, { status: "invalid_credentials" });
      }
      // Do not leave the password-verification session active, even on partial failure.
      await api("/auth/v1/logout?scope=local", publicKey, "POST", undefined, result.access_token);
    } catch (error) {
      if (error instanceof ApiError && error.status === 429) {
        return json(429, { status: "limited" });
      }
      if (error instanceof ApiError && [400, 401, 403, 422].includes(error.status)) {
        return json(401, { status: "invalid_credentials" });
      }
      return json(503, { status: "unavailable" });
    }

    let requestId: string | undefined;
    let claim: string | undefined;
    try {
      const job = await rpc("begin_account_deletion", { p_user: userId });
      requestId = job.request_id;
      claim = job.claim;
      if (!requestId) throw new Error();
      if (!claim) return json(202, { status: "pending", request_id: requestId });
      const args = { p_id: requestId, p_claim: claim };

      for (let batch = 0; batch < 8; batch++) {
        const files = await rpc("account_deletion_files", args) as { bucket_id: string; name: string }[];
        if (!files.length) {
          await rpc("finish_account_deletion", args);
          return json(200, { status: "completed", request_id: requestId });
        }
        const buckets = new Map<string, string[]>();
        for (const file of files) {
          const names = buckets.get(file.bucket_id) ?? [];
          names.push(file.name);
          buckets.set(file.bucket_id, names);
        }
        for (const [bucket, prefixes] of buckets) {
          await api(`/storage/v1/object/${encodeURIComponent(bucket)}`, serviceKey, "DELETE", { prefixes });
        }
      }
      return json(202, { status: "pending", request_id: requestId });
    } catch {
      return requestId
        ? json(202, { status: "pending", request_id: requestId })
        : json(503, { status: "unavailable" });
    } finally {
      if (requestId && claim) {
        try {
          await rpc("release_account_deletion", { p_id: requestId, p_claim: claim });
        } catch {
          // The database lease expires so a later authenticated retry can resume.
        }
      }
    }
  };
}

if (typeof Deno !== "undefined") {
  Deno.serve(deletionHandler(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  ));
}
