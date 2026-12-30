import { createPublicKey, verify as verifySignature } from "node:crypto";

export type AtlasIdentity = { tenantId: string; subject: string; permissions: Set<string> };
type JwtHeader = { alg?: string; kid?: string; typ?: string; crit?: unknown; b64?: boolean };
type JwtClaims = {
  iss?: string; aud?: string | string[]; sub?: string; exp?: number; nbf?: number; iat?: number;
  tenant_id?: string; scope?: string; permissions?: string[]; roles?: string[];
};
type Jwk = JsonWebKey & { kid?: string; use?: string; alg?: string };

const issuer = process.env.OIDC_ISSUER?.replace(/\/$/, "");
const audience = process.env.OIDC_AUDIENCE;
const jwksUrl = process.env.OIDC_JWKS_URL;
const tenantClaim = process.env.OIDC_TENANT_CLAIM ?? "tenant_id";
const configuredJwksTtlMs = Number(process.env.OIDC_JWKS_TTL_MS ?? 300_000);
const configuredClockSkewSeconds = Number(process.env.OIDC_CLOCK_SKEW_SECONDS ?? 30);
const clockSkewSeconds = Number.isInteger(configuredClockSkewSeconds) ? Math.min(Math.max(configuredClockSkewSeconds, 0), 120) : 30;
const configuredMaxTokenLifetimeSeconds = Number(process.env.OIDC_MAX_TOKEN_LIFETIME_SECONDS ?? 3600);
const maxTokenLifetimeSeconds = Number.isInteger(configuredMaxTokenLifetimeSeconds) ? Math.min(Math.max(configuredMaxTokenLifetimeSeconds, 60), 86_400) : 3600;
const jwksTtlMs = Number.isFinite(configuredJwksTtlMs) ? configuredJwksTtlMs : 300_000;
let cachedKeys: { expiresAt: number; keys: Jwk[] } | undefined;
let refreshInFlight: Promise<Jwk[]> | undefined;

export function oidcConfigured(): boolean {
  return Boolean(issuer && audience && jwksUrl);
}

async function loadJwks(force = false): Promise<Jwk[]> {
  if (!issuer || !audience || !jwksUrl) throw new Error("OIDC_ISSUER, OIDC_AUDIENCE and OIDC_JWKS_URL are required");
  if (process.env.NODE_ENV === "production" && (!issuer.startsWith("https://") || !jwksUrl.startsWith("https://"))) throw new Error("Production OIDC issuer and JWKS URL must use HTTPS");
  if (!force && cachedKeys && cachedKeys.expiresAt > Date.now()) return cachedKeys.keys;
  if (refreshInFlight) return refreshInFlight;
  refreshInFlight = (async () => {
    const response = await fetch(jwksUrl, { headers: { accept: "application/json" }, signal: AbortSignal.timeout(5_000), redirect: "error" });
    if (!response.ok) throw new Error(`OIDC JWKS endpoint returned ${response.status}`);
    const contentLength = Number(response.headers.get("content-length") ?? 0);
    if (contentLength > 1_048_576) throw new Error("OIDC JWKS response is too large");
    const body: unknown = await response.json();
    if (!body || typeof body !== "object" || !Array.isArray((body as { keys?: unknown }).keys) || (body as { keys: unknown[] }).keys.length > 100) throw new Error("OIDC JWKS response is invalid");
    const keys = (body as { keys: Jwk[] }).keys.filter((key) =>
      key.kid && key.kty === "RSA" && (!key.use || key.use === "sig") &&
      (!key.alg || key.alg === "RS256") && (!key.key_ops || key.key_ops.includes("verify")) &&
      typeof key.n === "string" && typeof key.e === "string"
    );
    if (keys.length === 0) throw new Error("OIDC JWKS contains no supported signing keys");
    cachedKeys = { keys, expiresAt: Date.now() + Math.min(Math.max(jwksTtlMs, 30_000), 3_600_000) };
    return keys;
  })();
  try { return await refreshInFlight; }
  finally { refreshInFlight = undefined; }
}

function decodePart<T>(part: string): T {
  if (part.length > 16_384 || !/^[A-Za-z0-9_-]+$/.test(part)) throw new Error("JWT part is invalid or too large");
  const decoded = Buffer.from(part, "base64url");
  if (decoded.toString("base64url") !== part) throw new Error("JWT part is not canonical base64url");
  return JSON.parse(decoded.toString("utf8")) as T;
}

export async function authenticateOidc(token: string, requiredPermission: string): Promise<AtlasIdentity | null> {
  try {
    if (!issuer || !audience || !jwksUrl || token.length > 16_384) return null;
    const parts = token.split(".");
    if (parts.length !== 3 || !parts[0] || !parts[1] || !parts[2]) return null;
    const header = decodePart<JwtHeader>(parts[0]);
    const claims = decodePart<JwtClaims & Record<string, unknown>>(parts[1]);
    if (header.alg !== "RS256" || typeof header.kid !== "string" || header.kid.length > 256 || header.crit !== undefined || header.b64 === false) return null;
    if (claims.iss !== issuer || !claims.sub || typeof claims.sub !== "string" || claims.sub.length > 256) return null;
    const aud = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
    if (!aud.includes(audience)) return null;
    const now = Math.floor(Date.now() / 1000);
    if (!Number.isSafeInteger(claims.exp) || claims.exp! <= now - clockSkewSeconds) return null;
    if (!Number.isSafeInteger(claims.iat) || claims.iat! > now + clockSkewSeconds || claims.iat! > claims.exp! || claims.exp! - claims.iat! > maxTokenLifetimeSeconds) return null;
    if (claims.nbf !== undefined && (!Number.isSafeInteger(claims.nbf) || claims.nbf > now + clockSkewSeconds)) return null;
    let keys = await loadJwks();
    let jwk = keys.find((key) => key.kid === header.kid);
    if (!jwk) { keys = await loadJwks(true); jwk = keys.find((key) => key.kid === header.kid); }
    if (!jwk) return null;
    const publicKey = createPublicKey({ key: jwk as unknown as import("node:crypto").JsonWebKey, format: "jwk" });
    if (publicKey.asymmetricKeyType !== "rsa" || (publicKey.asymmetricKeyDetails?.modulusLength ?? 0) < 2048) return null;
    const valid = verifySignature("RSA-SHA256", Buffer.from(`${parts[0]}.${parts[1]}`), publicKey, Buffer.from(parts[2], "base64url"));
    if (!valid) return null;
    const tenantValue = claims[tenantClaim];
    if (typeof tenantValue !== "string" || !/^[a-zA-Z0-9_-]{1,64}$/.test(tenantValue)) return null;
    const scopes = typeof claims.scope === "string" ? claims.scope.split(/\s+/) : [];
    const permissions = new Set([...(Array.isArray(claims.permissions) ? claims.permissions.filter((v): v is string => typeof v === "string") : []), ...scopes]);
    if (!permissions.has(requiredPermission)) return null;
    return { tenantId: tenantValue, subject: claims.sub, permissions };
  } catch {
    return null;
  }
}
