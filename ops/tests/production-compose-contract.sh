#!/usr/bin/env sh
# Static contract test for single-tenant production Compose secret and TLS wiring.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
COMPOSE="$ROOT/docker-compose.production.yml"
DOC="$ROOT/docs/production-readiness.md"
RUNBOOK="$ROOT/docs/runbook.md"
fail() { echo "FAIL $*" >&2; exit 1; }
require() { file=$1; pattern=$2; message=$3; grep -Fq "$pattern" "$file" || fail "$message"; }
reject() { file=$1; pattern=$2; message=$3; if grep -Fq "$pattern" "$file"; then fail "$message"; fi; }

# API and worker must each receive only their tenant-specific DB DSN and the CA.
require "$COMPOSE" 'DATABASE_URL_FILE: /run/secrets/api_database_url' 'API must read its DB DSN from a file-backed secret'
require "$COMPOSE" 'DATABASE_SSL_CA: /run/secrets/postgres_ca' 'API must use the mounted PostgreSQL CA'
require "$COMPOSE" 'secrets: [api_database_url, metrics_token, postgres_ca]' 'API secret mount contract changed'
require "$COMPOSE" 'DATABASE_URL_FILE: /run/secrets/worker_database_url' 'worker must read its DB DSN from a file-backed secret'
require "$COMPOSE" 'secrets: [worker_database_url, postgres_ca]' 'worker must mount its DB DSN and PostgreSQL CA'
require "$COMPOSE" 'ATLAS_DATABASE_TENANT_ID: ${TENANT_ID:?set TENANT_ID}' 'API must be bound to one deployment tenant'
require "$COMPOSE" 'WORKER_TENANT_ID: ${TENANT_ID:?set TENANT_ID}' 'worker must be bound to one deployment tenant'
require "$COMPOSE" 'file: ${POSTGRES_CA_FILE:?set POSTGRES_CA_FILE}' 'host-side PostgreSQL CA secret source missing'
require "$COMPOSE" '127.0.0.1:${API_PORT:-8080}:8080' 'API must remain loopback-bound behind managed ingress'

# Documentation must distinguish host-side filename from in-container secret target.
require "$DOC" 'sslrootcert=/run/secrets/postgres_ca' 'worker DSN docs must use the mounted CA target'
require "$DOC" 'DATABASE_SSL_CA' 'API CA configuration must be documented'
require "$RUNBOOK" 'sslrootcert=/run/secrets/postgres_ca' 'runbook worker DSN must use the mounted CA target'
reject "$DOC" 'sslrootcert=/run/secrets/postgres-ca.crt' 'stale worker CA mount path remains in production docs'
reject "$RUNBOOK" 'sslrootcert=/run/secrets/postgres-ca.crt' 'stale worker CA mount path remains in runbook'

echo 'PASS production Compose single-tenant DB secret, CA, TLS, and loopback contracts'
