const TLS_CONNECTION_PARAMETERS = ["sslmode", "sslrootcert", "sslcert", "sslkey"] as const;

/**
 * Validate the production API DSN before passing it to node-postgres.
 * TLS is configured out-of-band with DATABASE_SSL_CA. node-postgres documents
 * that SSL parameters in a connection string can replace the separately
 * supplied `ssl` object, so reject them to preserve CA and hostname validation.
 */
export function validateProductionDatabaseUrl(databaseUrl: string, tenantId: string): URL {
  if (!/^[a-zA-Z0-9_-]{1,50}$/.test(tenantId)) {
    throw new Error("ATLAS_DATABASE_TENANT_ID must identify the single tenant served by this API instance");
  }

  let parsed: URL;
  try {
    parsed = new URL(databaseUrl);
  } catch {
    throw new Error("DATABASE_URL is invalid");
  }

  if (!["postgres:", "postgresql:"].includes(parsed.protocol) || !parsed.hostname) {
    throw new Error("Production DATABASE_URL must be a PostgreSQL URL with a hostname");
  }
  if (parsed.username !== `atlas_tenant_${tenantId}`) {
    throw new Error("Production DATABASE_URL must authenticate as the dedicated atlas_tenant_<tenant-id> PostgreSQL role");
  }

  const conflictingTlsParameters = TLS_CONNECTION_PARAMETERS.filter((key) => parsed.searchParams.has(key));
  if (conflictingTlsParameters.length > 0) {
    throw new Error(
      `Remove ${conflictingTlsParameters.join(", ")} from the API DATABASE_URL; TLS is configured only through DATABASE_SSL_CA`,
    );
  }

  return parsed;
}
