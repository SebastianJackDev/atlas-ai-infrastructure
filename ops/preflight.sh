#!/usr/bin/env sh
# Read-only release preflight. This script does not deploy, migrate, or access customer data.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
fail=0
check() { label=$1; shift; if "$@" >/dev/null 2>&1; then printf 'PASS  %s\n' "$label"; else printf 'BLOCK %s\n' "$label"; fail=1; fi; }
if command -v node >/dev/null 2>&1; then
  node_version=$(node --version | sed 's/^v//')
  node_major=${node_version%%.*}
  printf 'INFO  Node: v%s\n' "$node_version"
  [ "$node_major" -ge 22 ] 2>/dev/null && echo 'PASS  Node.js major version >= 22' || { echo 'BLOCK Node.js 22 or newer is required'; fail=1; }
else echo 'BLOCK Node.js missing'; fail=1; fi
command -v npm >/dev/null 2>&1 && printf 'INFO  npm: %s\n' "$(npm --version)" || { echo 'BLOCK npm missing'; fail=1; }
if command -v go >/dev/null 2>&1; then
  go_version=$(go version)
  printf 'INFO  Go: %s\n' "$go_version"
  printf '%s\n' "$go_version" | grep -Eq 'go1\.(2[3-9]|[3-9][0-9])([.]|$)' && echo 'PASS  Go version >= 1.23' || { echo 'BLOCK Go 1.23 or newer is required'; fail=1; }
else echo 'BLOCK Go missing'; fail=1; fi
if command -v docker >/dev/null 2>&1; then
  echo 'PASS  Docker CLI available'
  docker compose version >/dev/null 2>&1 && echo 'PASS  Docker Compose plugin available' || { echo 'BLOCK Docker Compose plugin missing'; fail=1; }
  docker info >/dev/null 2>&1 && echo 'PASS  Docker daemon reachable' || { echo 'BLOCK Docker daemon unavailable'; fail=1; }
else echo 'BLOCK Docker CLI missing'; fail=1; fi
for tool in psql pg_dump pg_restore age sha256sum; do
  command -v "$tool" >/dev/null 2>&1 && printf 'PASS  %s available\n' "$tool" || { printf 'BLOCK %s missing\n' "$tool"; fail=1; }
done
[ -s "$ROOT/control-plane/package-lock.json" ] && echo 'PASS  npm lockfile present' || { echo 'BLOCK control-plane/package-lock.json missing or empty'; fail=1; }
[ -s "$ROOT/worker/go.sum" ] && echo 'PASS  Go checksum file present' || { echo 'BLOCK worker/go.sum missing or empty'; fail=1; }
[ -d "$ROOT/control-plane/node_modules" ] && echo 'PASS  control-plane dependencies installed' || { echo 'BLOCK control-plane dependencies not installed'; fail=1; }
GOMODCACHE=$(go env GOMODCACHE 2>/dev/null)
[ -n "$GOMODCACHE" ] || GOMODCACHE="$(go env GOPATH 2>/dev/null)/pkg/mod"
[ -d "$GOMODCACHE/github.com/jackc/pgx/v5@v5.7.2" ] && echo 'PASS  pgx v5.7.2 module cache present' || { echo 'BLOCK Go pgx v5.7.2 module not present in module cache'; fail=1; }
[ -f "$ROOT/db/migrations/004_tenant_principal_rls.sql" ] && echo 'PASS  session_user tenant RLS migration present' || { echo 'BLOCK tenant principal migration missing'; fail=1; }
[ -f "$ROOT/db/provision_tenant_role.sql" ] && echo 'PASS  tenant API role provisioning SQL present' || { echo 'BLOCK tenant API role provisioning SQL missing'; fail=1; }
[ -f "$ROOT/db/provision_worker_role.sql" ] && echo 'PASS  tenant worker role provisioning SQL present' || { echo 'BLOCK tenant worker role provisioning SQL missing'; fail=1; }
[ -f "$ROOT/.env.production" ] && echo 'INFO  production env file exists (contents not inspected)' || echo 'INFO  no .env.production file (expected in source distribution)'
check 'backup script shell syntax' sh -n "$ROOT/ops/backup-postgres.sh"
check 'restore drill shell syntax' sh -n "$ROOT/ops/restore-drill.sh"
check 'backup/restore safety tests' sh "$ROOT/ops/tests/backup-restore-safety.sh"
check 'production Compose single-tenant TLS/secret contract' sh "$ROOT/ops/tests/production-compose-contract.sh"
check 'CI release-gate contract' sh "$ROOT/ops/tests/release-pipeline-contract.sh"
check 'preflight shell syntax' sh -n "$ROOT/ops/preflight.sh"
if command -v gofmt >/dev/null 2>&1; then
  if [ -z "$(gofmt -l "$ROOT/worker/cmd/worker")" ]; then echo 'PASS  Go formatting'; else echo 'BLOCK Go formatting'; fail=1; fi
else
  echo 'BLOCK gofmt missing'; fail=1
fi
if [ "$fail" -ne 0 ]; then
  echo 'RESULT: NOT READY — one or more release prerequisites are blocked.'
  exit 1
fi
echo 'RESULT: PREFLIGHT PREREQUISITES PRESENT. This is not production approval; execute integration, security, recovery, and load gates.'
