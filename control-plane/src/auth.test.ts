import { afterAll, describe, expect, it, vi } from "vitest";
import { generateKeyPairSync, sign as signJwt } from "node:crypto";

process.env.OIDC_ISSUER = "https://identity.example.test/realms/atlas";
process.env.OIDC_AUDIENCE = "atlas-api";
process.env.OIDC_JWKS_URL = "https://identity.example.test/realms/atlas/protocol/openid-connect/certs";

const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const jwk = publicKey.export({ format: "jwk" });
(globalThis as typeof globalThis & { fetch: typeof fetch }).fetch = vi.fn(async () => new Response(JSON.stringify({ keys: [{ ...jwk, kid: "test-key-1", use: "sig", alg: "RS256" }] }), { status: 200, headers: { "content-type": "application/json" } }));
const { authenticateOidc } = await import("./auth.js");

afterAll(() => vi.restoreAllMocks());

function token(overrides: Record<string, unknown> = {}) {
  const header = Buffer.from(JSON.stringify({ alg: "RS256", typ: "JWT", kid: "test-key-1" })).toString("base64url");
  const claims = Buffer.from(JSON.stringify({ iss: process.env.OIDC_ISSUER, aud: "atlas-api", sub: "user-123", tenant_id: "tenant_alpha", scope: "tasks:read tasks:write", iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 300, ...overrides })).toString("base64url");
  const input = `${header}.${claims}`;
  return `${input}.${signJwt("RSA-SHA256", Buffer.from(input), privateKey).toString("base64url")}`;
}

describe("OIDC JWT authentication", () => {
  it("verifies RS256 signature, issuer, audience, expiry, tenant and permission", async () => {
    await expect(authenticateOidc(token(), "tasks:write")).resolves.toMatchObject({ tenantId: "tenant_alpha", subject: "user-123" });
  });
  it("rejects a wrong audience", async () => {
    await expect(authenticateOidc(token({ aud: "another-api" }), "tasks:read")).resolves.toBeNull();
  });
  it("rejects missing permission", async () => {
    await expect(authenticateOidc(token({ scope: "tasks:read" }), "tasks:write")).resolves.toBeNull();
  });
  it("rejects expired tokens", async () => {
    await expect(authenticateOidc(token({ exp: Math.floor(Date.now() / 1000) - 10 }), "tasks:read")).resolves.toBeNull();
  });
  it("rejects a token with an invalid tenant claim", async () => {
    await expect(authenticateOidc(token({ tenant_id: "../other" }), "tasks:read")).resolves.toBeNull();
  });
  it("rejects a token with a future not-before time", async () => {
    await expect(authenticateOidc(token({ nbf: Math.floor(Date.now() / 1000) + 600 }), "tasks:read")).resolves.toBeNull();
  });
  it("rejects tokens without issued-at time", async () => {
    await expect(authenticateOidc(token({ iat: undefined }), "tasks:read")).resolves.toBeNull();
  });
  it("rejects tokens with excessive lifetime", async () => {
    const now = Math.floor(Date.now() / 1000);
    await expect(authenticateOidc(token({ iat: now, exp: now + 7200 }), "tasks:read")).resolves.toBeNull();
  });
  it("rejects tokens issued in the future", async () => {
    await expect(authenticateOidc(token({ iat: Math.floor(Date.now() / 1000) + 600 }), "tasks:read")).resolves.toBeNull();
  });
  it("rejects a modified signature", async () => {
    const valid = token();
    const parts = valid.split(".");
    parts[2] = `${(parts[2] ?? "").slice(0, -2)}aa`;
    await expect(authenticateOidc(parts.join("."), "tasks:read")).resolves.toBeNull();
  });
});
