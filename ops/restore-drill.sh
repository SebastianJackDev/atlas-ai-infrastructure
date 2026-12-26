#!/usr/bin/env sh
set -eu
: "${ENCRYPTED_BACKUP:?ENCRYPTED_BACKUP is required}"
: "${AGE_IDENTITY:?AGE_IDENTITY is required}"
: "${RESTORE_DATABASE_URL:?RESTORE_DATABASE_URL must target an isolated restore database}"
: "${RESTORE_CONFIRM_ISOLATED:?Set RESTORE_CONFIRM_ISOLATED=YES only after verifying the target is isolated}"
: "${RESTORE_EXPECTED_DATABASE:?Set RESTORE_EXPECTED_DATABASE to the exact isolated database name}"
[ "$RESTORE_CONFIRM_ISOLATED" = YES ] || { echo "Refusing restore: RESTORE_CONFIRM_ISOLATED must be YES" >&2; exit 1; }
command -v age >/dev/null 2>&1 || { echo "age is required" >&2; exit 1; }
command -v pg_restore >/dev/null 2>&1 || { echo "pg_restore is required" >&2; exit 1; }
command -v psql >/dev/null 2>&1 || { echo "psql is required" >&2; exit 1; }
command -v sha256sum >/dev/null 2>&1 || { echo "sha256sum is required" >&2; exit 1; }
backup_dir=$(CDPATH= cd -- "$(dirname -- "$ENCRYPTED_BACKUP")" && pwd)
backup_file=$(basename -- "$ENCRYPTED_BACKUP")
[ -f "$backup_dir/$backup_file" ] || { echo "Encrypted backup not found: $ENCRYPTED_BACKUP" >&2; exit 1; }
[ -f "$backup_dir/$backup_file.sha256" ] || { echo "Backup checksum file is missing" >&2; exit 1; }
(cd "$backup_dir" && sha256sum --check "$backup_file.sha256")
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT HUP INT TERM
actual_database=$(psql "$RESTORE_DATABASE_URL" -X -A -t -v ON_ERROR_STOP=1 -c 'SELECT current_database()')
[ "$actual_database" = "$RESTORE_EXPECTED_DATABASE" ] || {
  echo "Refusing restore: connected database '$actual_database' does not match RESTORE_EXPECTED_DATABASE" >&2
  exit 1
}
age --decrypt --identity "$AGE_IDENTITY" --output "$tmp" "$backup_dir/$backup_file"
# Validate that the decrypted file is a readable custom-format archive before --clean can drop objects.
pg_restore --list "$tmp" >/dev/null
pg_restore --clean --if-exists --no-owner --no-acl --exit-on-error --dbname "$RESTORE_DATABASE_URL" "$tmp"
psql "$RESTORE_DATABASE_URL" -v ON_ERROR_STOP=1 -c "SELECT count(*) AS task_rows FROM tasks; SELECT count(*) AS audit_rows FROM audit_events;"
echo "Restore drill completed; application-level verification is still required."
