#!/bin/bash
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
. "$SCRIPT_DIR/common.sh"

BACKUP=''
HOME_DIR=${HOME:-}
CODEX_HOME_DIR=${CODEX_HOME:-}
APPLY=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --backup) [ "$#" -ge 2 ] || die '--backup requires a value'; BACKUP="$2"; shift 2 ;;
    --home) [ "$#" -ge 2 ] || die '--home requires a value'; HOME_DIR="$2"; shift 2 ;;
    --codex-home) [ "$#" -ge 2 ] || die '--codex-home requires a value'; CODEX_HOME_DIR="$2"; shift 2 ;;
    --apply) APPLY=1; shift ;;
    -h|--help) printf '%s\n' 'Usage: rollback.sh --backup DIR [--apply] [--home DIR] [--codex-home DIR]'; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

[ -n "$BACKUP" ] || die '--backup is required'
[ -n "$HOME_DIR" ] || die 'HOME could not be resolved; pass --home explicitly'
HOME_DIR=$(absolute_path "$HOME_DIR")
[ -n "$CODEX_HOME_DIR" ] || CODEX_HOME_DIR="$HOME_DIR/.codex"
CODEX_HOME_DIR=$(absolute_path "$CODEX_HOME_DIR")
BACKUP=$(absolute_path "$BACKUP")
backup_container="$CODEX_HOME_DIR/backups/memory-migrator"
[ "${BACKUP%/}" != "${backup_container%/}" ] && path_inside "$BACKUP" "$backup_container" || die "Backup directory must be a timestamped child of $backup_container"
manifest="$BACKUP/backup-manifest.tsv"
[ -f "$manifest" ] || die "Backup manifest not found: $manifest"

preview="$BACKUP/rollback-preview.md"
printf '# Codex personalization rollback preview\n\n' > "$preview"
while IFS=$'\t' read -r target existed backup extra; do
  backup=${backup%$'\r'}; extra=${extra%$'\r'}
  [ "$target" = target ] && continue; [ -n "$target" ] || continue
  [ -z "$extra" ] || die 'Backup manifest contains too many columns.'
  case "$target" in /*) ;; *) die "Unsafe relative rollback target: $target" ;; esac
  is_broad_target "$target" / "$HOME_DIR" "$CODEX_HOME_DIR" "$HOME_DIR/Documents" "$CODEX_HOME_DIR/skills" && die "Unsafe broad rollback target: $target"
  if [ "$existed" = true ]; then
    safe_archive_name "$backup" || die "Unsafe backup path for: $target"
    source="$BACKUP/$backup"; path_inside "$source" "$BACKUP" || die "Backup item escapes backup directory: $source"
    [ -e "$source" ] || die "Backup item is missing: $source"
    printf -- '- Restore: %s\n' "$target" >> "$preview"
  elif [ "$existed" = false ]; then printf -- '- Remove newly created path: %s\n' "$target" >> "$preview"
  else die "Invalid existed flag for: $target"; fi
done < "$manifest"
printf 'Rollback preview: %s\n' "$preview"
[ "$APPLY" -eq 1 ] || exit 0

while IFS=$'\t' read -r target existed backup extra; do
  backup=${backup%$'\r'}; extra=${extra%$'\r'}
  [ "$target" = target ] && continue; [ -n "$target" ] || continue
  [ ! -e "$target" ] || rm -rf -- "$target"
  if [ "$existed" = true ]; then mkdir -p "$(dirname "$target")"; cp -pR "$BACKUP/$backup" "$target"; fi
done < "$manifest"
printf 'Rollback applied.\n'
