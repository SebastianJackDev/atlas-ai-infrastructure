import pg from "pg";
import { readFileSync } from "node:fs";
import { validateProductionDatabaseUrl } from "./db-config.js";

const { Pool } = pg;
const databaseUrl = process.env.DATABASE_URL_FILE
  ? readFileSync(process.env.DATABASE_URL_FILE, "utf8").trim()
  : process.env.DATABASE_URL;
if (!databaseUrl) throw new Error("DATABASE_URL or DATABASE_URL_FILE is required");

const production = process.env.NODE_ENV === "production";
export const databaseTenantId = process.env.ATLAS_DATABASE_TENANT_ID;
if (production) {
  if (!databaseTenantId) {
    throw new Error("ATLAS_DATABASE_TENANT_ID must identify the single tenant served by this API instance");
  }
  validateProductionDatabaseUrl(databaseUrl, databaseTenantId);
}
let ssl: { ca: string; rejectUnauthorized: true } | undefined;
if (production) {
  const caPath = process.env.DATABASE_SSL_CA;
  if (!caPath) throw new Error("DATABASE_SSL_CA is required when NODE_ENV=production");
  let ca: string;
  try { ca = readFileSync(caPath, "utf8"); }
  catch { throw new Error("DATABASE_SSL_CA could not be read"); }
  if (!ca.trim()) throw new Error("DATABASE_SSL_CA must not be empty");
  ssl = { ca, rejectUnauthorized: true };
}

export const pool = new Pool({
  connectionString: databaseUrl,
  ...(ssl ? { ssl } : {}),
  max: Number(process.env.DB_POOL_MAX ?? 10),
  connectionTimeoutMillis: 5_000,
  idleTimeoutMillis: 30_000,
  statement_timeout: 10_000,
  query_timeout: 12_000,
  application_name: "atlas-control-plane",
});
pool.on("error", (err) => {
  console.error(JSON.stringify({ level: "error", msg: "postgres_pool_error", error: err.message }));
});
