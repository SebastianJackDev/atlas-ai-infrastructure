import { describe, expect, it } from "vitest";
import { validateProductionDatabaseUrl } from "./db-config.js";

describe("production API database URL", () => {
  const valid = "postgresql://atlas_tenant_tenant_a:secret@db.example.test:5432/atlas";

  it("accepts the dedicated tenant principal and a PostgreSQL hostname", () => {
    expect(validateProductionDatabaseUrl(valid, "tenant_a").username).toBe("atlas_tenant_tenant_a");
  });

  it("rejects a mismatched tenant principal", () => {
    expect(() => validateProductionDatabaseUrl(valid, "tenant_b")).toThrow(/dedicated atlas_tenant/);
  });

  it("rejects SSL query parameters that could override the explicit CA configuration", () => {
    for (const parameter of ["sslmode=disable", "sslrootcert=%2Ftmp%2Fattacker-ca", "sslcert=%2Ftmp%2Fclient.crt", "sslkey=%2Ftmp%2Fclient.key"]) {
      expect(() => validateProductionDatabaseUrl(`${valid}?${parameter}`, "tenant_a")).toThrow(/TLS is configured only through DATABASE_SSL_CA/);
    }
  });

  it("rejects non-PostgreSQL and hostless URLs", () => {
    expect(() => validateProductionDatabaseUrl("https://db.example.test", "tenant_a")).toThrow(/PostgreSQL URL/);
    expect(() => validateProductionDatabaseUrl("postgresql:///atlas", "tenant_a")).toThrow(/PostgreSQL URL/);
  });

  it("rejects malformed tenant identifiers", () => {
    expect(() => validateProductionDatabaseUrl(valid, "tenant/a")).toThrow(/ATLAS_DATABASE_TENANT_ID/);
  });
});
