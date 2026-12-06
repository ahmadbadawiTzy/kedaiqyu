import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { randomUUID, randomBytes } from "node:crypto";
import { deletionHandler } from "../supabase/functions/delete-account/index.ts";

const config = JSON.parse(execFileSync("supabase", ["status", "-o", "json"], { encoding: "utf8" }));
assert.equal(config.API_URL, "http://127.0.0.1:55431");
const base = config.API_URL;
const admin = config.SERVICE_ROLE_KEY;
const anon = config.ANON_KEY;
const password = randomBytes(18).toString("hex");

async function api(path, { method = "GET", body, token = anon, key = anon, code = 200 } = {}) {
  const response = await fetch(base + path, {
    method,
    headers: { apikey: key, Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  assert.equal(response.status, code, `${method} ${path}`);
  const raw = await response.text();
  return raw ? JSON.parse(raw) : null;
}

async function signup() {
  const email = `delete-test-${randomUUID()}@example.net`;
  const result = await api("/auth/v1/signup", { method: "POST", body: { email, password } });
  assert.ok(result.access_token);
  return { ...result, email };
}

const account = await signup();
const peer = await signup();
const store = await api("/rest/v1/rpc/create_business_for_current_user", {
  method: "POST", token: account.access_token,
  body: { p_nama_usaha: "Deletion integration test" },
});
const objectPath = `${store}/${randomUUID()}.png`;
const upload = await fetch(`${base}/storage/v1/object/products/${objectPath}`, {
  method: "POST",
  headers: { apikey: anon, Authorization: `Bearer ${account.access_token}`, "Content-Type": "image/png" },
  body: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aLxkAAAAASUVORK5CYII=", "base64"),
});
assert.ok(upload.ok, `Storage upload failed: ${upload.status}`);

const call = (payload, token) => handler(new Request("http://localhost/delete-account", {
  method: "POST",
  headers: token ? { Authorization: `Bearer ${token}` } : {},
  body: JSON.stringify(payload),
}));
let failStorageOnce = true;
const handler = deletionHandler(base, anon, admin, (url, options) => {
  if (failStorageOnce && String(url).includes("/storage/v1/") && options.method === "DELETE") {
    failStorageOnce = false;
    return Promise.resolve(new Response(null, { status: 503 }));
  }
  return fetch(url, options);
});

const wrong = await call({ action: "delete", confirm: true, password: "incorrect" }, account.access_token);
assert.equal(wrong.status, 401);
const mismatch = await call({ action: "delete", email: peer.email, confirm: true, password }, account.access_token);
assert.equal(mismatch.status, 400);
await api("/rest/v1/rpc/begin_account_deletion", {
  method: "POST", token: account.access_token, body: { p_user: peer.user.id }, code: 403,
});
console.log("PASS rejects wrong password and direct privileged RPC access");

const pending = await call({ action: "delete", confirm: true, password }, account.access_token);
assert.equal(pending.status, 202);
const { request_id } = await pending.json();
assert.ok(request_id);
assert.equal((await (await call({ action: "status", request_id })).json()).status, "pending");
await api(`/auth/v1/admin/users/${account.user.id}`, { key: admin, token: admin });
console.log("PASS a Storage failure preserves the account and exposes pending status");

const done = await call({ action: "delete", email: account.email, confirm: true, password });
assert.equal(done.status, 200);
assert.deepEqual(await done.json(), { status: "completed", request_id });
assert.equal((await (await call({ action: "status", request_id })).json()).status, "completed");
await api(`/auth/v1/admin/users/${account.user.id}`, { key: admin, token: admin, code: 404 });
await api(`/auth/v1/admin/users/${peer.user.id}`, { key: admin, token: admin });
assert.deepEqual(await api(`/rest/v1/businesses?id=eq.${store}`, { key: admin, token: admin }), []);
const storedFile = await fetch(`${base}/storage/v1/object/public/products/${objectPath}`);
assert.equal(storedFile.ok, false);
console.log("PASS external flow removes the Auth user, store, and real Storage object, and preserves the other user");
