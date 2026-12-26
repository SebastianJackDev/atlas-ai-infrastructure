#!/usr/bin/env sh
# Static guard that CI retains the mandatory database, application, and worker gates.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
CI="$ROOT/.github/workflows/ci.yml"
fail() { echo "FAIL $*" >&2; exit 1; }
require() { grep -Fq "$1" "$CI" || fail "$2"; }
require 'db/migrations/004_tenant_principal_rls.sql' 'CI must apply tenant-principal RLS migration 004'
require 'db/tests/tenant-isolation.sql' 'CI must execute two-tenant isolation SQL'
require 'npm ci' 'CI must use deterministic npm ci installs'
require 'npm run check' 'CI must run TypeScript checks and tests'
require 'npm run build' 'CI must build the control plane'
require 'npm audit --audit-level=high' 'CI must audit npm dependencies'
require 'go test -race ./...' 'CI must run race-enabled Go tests'
require 'go vet ./...' 'CI must run go vet'
require 'govulncheck ./...' 'CI must run govulncheck'
echo 'PASS CI contains database isolation, TypeScript, Go, and dependency-security gates'
