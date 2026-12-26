#!/usr/bin/env sh
set -eu
: "${DATABASE_URL:?DATABASE_URL is required}"
: "${BACKUP_DIR:=./backups}"
: "${AGE_RECIPIENT:?AGE_RECIPIENT is required for encrypted backups}"
command -v pg_dump >/dev/null 2>&1 || { echo "pg_dump is required" >&2; exit 1; }
command -v age >/dev/null 2>&1 || { echo "age is required" >&2; exit 1; }
command -v sha256sum >/dev/null 2>&1 || { echo "sha256sum is required" >&2; exit 1; }
mkdir -p "$BACKUP_DIR"
BACKUP_DIR=$(CDPATH= cd -- "$BACKUP_DIR" && pwd)
umask 077
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
final="$BACKUP_DIR/atlas-$stamp.dump.age"
checksum="$final.sha256"
[ ! -e "$final" ] && [ ! -e "$checksum" ] || { echo "backup already exists for timestamp $stamp; retry in a new second" >&2; exit 1; }
tmp=$(mktemp "$BACKUP_DIR/.atlas-$stamp.XXXXXX.dump")
enc_tmp=$(mktemp "$BACKUP_DIR/.atlas-$stamp.XXXXXX.age")
checksum_tmp=$(mktemp "$BACKUP_DIR/.atlas-$stamp.XXXXXX.sha256")
cleanup() { rm -f "$tmp" "$enc_tmp" "$checksum_tmp"; }
trap cleanup EXIT HUP INT TERM
pg_dump --format=custom --no-owner --no-acl "$DATABASE_URL" --file "$tmp"
age --recipient "$AGE_RECIPIENT" --output "$enc_tmp" "$tmp"
mv "$enc_tmp" "$final"
(cd "$BACKUP_DIR" && sha256sum "$(basename "$final")") > "$checksum_tmp"
mv "$checksum_tmp" "$checksum"
rm -f "$tmp"
echo "Encrypted backup created: $final"
echo "SHA-256 checksum created: $checksum"
