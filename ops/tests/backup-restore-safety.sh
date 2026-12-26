#!/usr/bin/env sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/backup"
cat > "$TMP/bin/age" <<'SH'
#!/usr/bin/env sh
set -eu
if [ "${1:-}" = --recipient ]; then
  shift 2
  [ "$1" = --output ]
  output=$2
  input=$3
  cp "$input" "$output"
elif [ "${1:-}" = --decrypt ]; then
  shift
  [ "$1" = --identity ]
  shift 2
  [ "$1" = --output ]
  output=$2
  input=$3
  cp "$input" "$output"
else
  exit 2
fi
SH
cat > "$TMP/bin/pg_dump" <<'SH'
#!/usr/bin/env sh
set -eu
while [ "$#" -gt 0 ]; do
  if [ "$1" = --file ]; then
    shift
    printf 'mock PostgreSQL dump\n' > "$1"
    exit 0
  fi
  shift
done
exit 2
SH
cat > "$TMP/bin/pg_restore" <<'SH'
#!/usr/bin/env sh
set -eu
if [ "${1:-}" = --list ]; then
  [ "${MOCK_ARCHIVE_VALID:-YES}" = YES ] || exit 1
  printf 'mock archive listing\n'
  exit 0
fi
printf 'pg_restore invoked\n' >> "$RESTORE_TEST_MARKER"
SH
cat > "$TMP/bin/psql" <<'SH'
#!/usr/bin/env sh
set -eu
case " $* " in
  *" SELECT current_database() "*) printf '%s\n' "${MOCK_DATABASE_NAME:-isolated_restore}" ;;
  *) printf 'psql invoked\n' >> "$RESTORE_TEST_MARKER" ;;
esac
SH
chmod +x "$TMP/bin/age" "$TMP/bin/pg_dump" "$TMP/bin/pg_restore" "$TMP/bin/psql"
export PATH="$TMP/bin:$PATH"
export RESTORE_TEST_MARKER="$TMP/invocations"

# Fail closed before invoking any restore/decryption command when confirmation is absent.
printf 'not-a-real-backup\n' > "$TMP/backup/sample.dump.age"
printf '0000000000000000000000000000000000000000000000000000000000000000  sample.dump.age\n' > "$TMP/backup/sample.dump.age.sha256"
if ENCRYPTED_BACKUP="$TMP/backup/sample.dump.age" AGE_IDENTITY="$TMP/identity" RESTORE_DATABASE_URL='postgres://isolated.invalid/db' RESTORE_CONFIRM_ISOLATED=NO RESTORE_EXPECTED_DATABASE=isolated_restore sh "$ROOT/ops/restore-drill.sh" >/dev/null 2>&1; then
  echo 'FAIL restore accepted missing isolation confirmation' >&2
  exit 1
fi
[ ! -e "$RESTORE_TEST_MARKER" ] || { echo 'FAIL restore invoked tools before isolation confirmation' >&2; exit 1; }
echo 'PASS restore requires explicit isolated-target confirmation'

# Fail checksum verification before decryption or database access.
if ENCRYPTED_BACKUP="$TMP/backup/sample.dump.age" AGE_IDENTITY="$TMP/identity" RESTORE_DATABASE_URL='postgres://isolated.invalid/db' RESTORE_CONFIRM_ISOLATED=YES RESTORE_EXPECTED_DATABASE=isolated_restore sh "$ROOT/ops/restore-drill.sh" >/dev/null 2>&1; then
  echo 'FAIL restore accepted invalid backup checksum' >&2
  exit 1
fi
[ ! -e "$RESTORE_TEST_MARKER" ] || { echo 'FAIL restore invoked decrypt/restore tools before checksum verification' >&2; exit 1; }
echo 'PASS restore rejects checksum mismatch before decryption or database access'

# Refuse a database-name mismatch before decryption or destructive restore.
if ENCRYPTED_BACKUP="$TMP/backup/sample.dump.age" AGE_IDENTITY="$TMP/identity" RESTORE_DATABASE_URL='postgres://isolated.invalid/db' RESTORE_CONFIRM_ISOLATED=YES RESTORE_EXPECTED_DATABASE=expected_restore MOCK_DATABASE_NAME=wrong_database sh "$ROOT/ops/restore-drill.sh" >/dev/null 2>&1; then
  echo 'FAIL restore accepted an unexpected target database name' >&2
  exit 1
fi
[ ! -e "$RESTORE_TEST_MARKER" ] || { echo 'FAIL restore performed database operations after target-name mismatch' >&2; exit 1; }
echo 'PASS restore rejects an unexpected target database before decryption'

# Mocked orchestration check only; this does not validate PostgreSQL or age cryptography.
mkdir -p "$TMP/generated"
DATABASE_URL='postgres://mock.invalid/db' BACKUP_DIR="$TMP/generated" AGE_RECIPIENT='age1mockrecipient' sh "$ROOT/ops/backup-postgres.sh" >/dev/null
backup=$(find "$TMP/generated" -maxdepth 1 -type f -name '*.dump.age' -print -quit)
[ -n "$backup" ] && [ -f "$backup.sha256" ] || { echo 'FAIL backup artifact/checksum not created' >&2; exit 1; }
ENCRYPTED_BACKUP="$backup" AGE_IDENTITY="$TMP/identity" RESTORE_DATABASE_URL='postgres://isolated.invalid/db' RESTORE_CONFIRM_ISOLATED=YES RESTORE_EXPECTED_DATABASE=isolated_restore sh "$ROOT/ops/restore-drill.sh" >/dev/null
[ "$(grep -c 'pg_restore invoked' "$RESTORE_TEST_MARKER")" -eq 1 ] || { echo 'FAIL restore command was not invoked exactly once' >&2; exit 1; }
[ "$(grep -c 'psql invoked' "$RESTORE_TEST_MARKER")" -eq 1 ] || { echo 'FAIL post-restore verification query was not invoked exactly once' >&2; exit 1; }
echo 'PASS mocked backup/checksum/restore orchestration'

# A corrupt decrypted archive must fail the non-destructive --list check before --clean.
rm -f "$RESTORE_TEST_MARKER"
if ENCRYPTED_BACKUP="$backup" AGE_IDENTITY="$TMP/identity" RESTORE_DATABASE_URL='postgres://isolated.invalid/db' RESTORE_CONFIRM_ISOLATED=YES RESTORE_EXPECTED_DATABASE=isolated_restore MOCK_ARCHIVE_VALID=NO sh "$ROOT/ops/restore-drill.sh" >/dev/null 2>&1; then
  echo 'FAIL restore accepted an unreadable archive' >&2
  exit 1
fi
[ ! -e "$RESTORE_TEST_MARKER" ] || { echo 'FAIL destructive restore ran for an unreadable archive' >&2; exit 1; }
echo 'PASS restore validates archive readability before destructive restore'
