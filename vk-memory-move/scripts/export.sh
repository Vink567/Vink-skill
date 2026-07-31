#!/bin/bash
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
. "$SCRIPT_DIR/common.sh"
. "$SCRIPT_DIR/export-support.sh"

OUTPUT=''
HOME_DIR=${HOME:-}
CODEX_HOME_DIR=${CODEX_HOME:-}
DECISIONS=''
INVENTORY=0
AUTO_SKIP_EXTERNAL=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --output) [ "$#" -ge 2 ] || die '--output requires a value'; OUTPUT="$2"; shift 2 ;;
    --home) [ "$#" -ge 2 ] || die '--home requires a value'; HOME_DIR="$2"; shift 2 ;;
    --codex-home) [ "$#" -ge 2 ] || die '--codex-home requires a value'; CODEX_HOME_DIR="$2"; shift 2 ;;
    --external-decisions) [ "$#" -ge 2 ] || die '--external-decisions requires a value'; DECISIONS="$2"; shift 2 ;;
    --inventory-only) INVENTORY=1; shift ;;
    --auto-skip-external) AUTO_SKIP_EXTERNAL=1; shift ;;
    -h|--help) printf '%s\n' 'Usage: export.sh --output DIR [--inventory-only] [--auto-skip-external | --external-decisions FILE] [--home DIR] [--codex-home DIR]'; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

[ -n "$OUTPUT" ] || die '--output is required'
[ -n "$HOME_DIR" ] || die 'HOME could not be resolved; pass --home explicitly'
HOME_DIR=$(absolute_path "$HOME_DIR")
[ -n "$CODEX_HOME_DIR" ] || CODEX_HOME_DIR="$HOME_DIR/.codex"
CODEX_HOME_DIR=$(absolute_path "$CODEX_HOME_DIR")
mkdir -p "$OUTPUT"
OUTPUT=$(absolute_path "$OUTPUT")

require_command awk
require_command find
require_command grep
DOCUMENTS="$HOME_DIR/Documents"
SKILL_ROOT=$(cd "$SCRIPT_DIR/.." && pwd -P)
AGENTS="$CODEX_HOME_DIR/AGENTS.md"
MEMORY="$CODEX_HOME_DIR/memories"
PROMPTS="$CODEX_HOME_DIR/prompts"
AUTOMATIONS="$CODEX_HOME_DIR/automations"
CONFIG="$CODEX_HOME_DIR/config.toml"

skills_list=$(mktemp)
text_sources=$(mktemp)
seen_paths=$(mktemp)
matches_file=$(mktemp)
validated_decisions=$(mktemp)
staging=''
automation_list=''
cleanup_export() {
  rm -f "$skills_list" "$text_sources" "$seen_paths" "$matches_file" "$validated_decisions"
  [ -z "$automation_list" ] || rm -f "$automation_list"
  [ -z "$staging" ] || rm -rf "$staging"
}
trap cleanup_export EXIT
: > "$skills_list"; : > "$text_sources"; : > "$seen_paths"; : > "$validated_decisions"

for skills_root in "$CODEX_HOME_DIR/skills" "$HOME_DIR/.agents/skills"; do
  [ -d "$skills_root" ] || continue
  while IFS= read -r item; do
    [ -d "$item" ] || continue
    name=$(basename "$item")
    case "$name" in .*) continue ;; esac
    [ -f "$item/SKILL.md" ] || continue
    [ -L "$item" ] && item=$(cd "$item" && pwd -P)
    if ! awk -F '\t' -v wanted="$name" '$1==wanted{found=1} END{exit !found}' "$skills_list"; then
      assert_plain_path "$item"
      printf '%s\t%s\n' "$name" "$item" >> "$skills_list"
    fi
  done < <(find "$skills_root" -mindepth 1 -maxdepth 1 -print)
done

[ -f "$AGENTS" ] && printf '%s\n' "$AGENTS" >> "$text_sources"
while IFS=$'\t' read -r name skill_path; do
  [ -n "$skill_path" ] || continue
  while IFS= read -r file; do
    relative=${file#"$skill_path"/}
    is_denied_relative "$relative" || printf '%s\n' "$file" >> "$text_sources"
  done < <(find "$skill_path" -type f \( -name '*.md' -o -name '*.txt' -o -name '*.toml' -o -name '*.json' -o -name '*.yaml' -o -name '*.yml' -o -name '*.ps1' -o -name '*.sh' \) -print)
done < "$skills_list"
if [ -d "$AUTOMATIONS" ]; then
  while IFS= read -r file; do printf '%s\n' "$file" >> "$text_sources"; done < <(find "$AUTOMATIONS" -type f -name automation.toml -print)
fi
[ -f "$CONFIG" ] && printf '%s\n' "$CONFIG" >> "$text_sources"

candidate_file="$OUTPUT/external-candidates.tsv"
printf 'id\taction\tpath\treferenced_by\ttype\tsize_bytes\trisk\n' > "$candidate_file"
candidate_index=1
while IFS= read -r source; do
  [ -f "$source" ] || continue
  assert_plain_path "$source"
  : > "$matches_file"
  LC_ALL=C grep -Eo "/[^\"'<>|[:cntrl:]]+\.(md|txt|json|toml|yaml|yml|png|jpe?g|webp|pdf|docx|pptx|xlsx)" "$source" 2>/dev/null >> "$matches_file" || true
  awk '{line=$0;while(match(line,/"\/[^"]+"/)){print substr(line,RSTART+1,RLENGTH-2);line=substr(line,RSTART+RLENGTH)};line=$0;while(match(line,/\047\/[^\047]+\047/)){print substr(line,RSTART+1,RLENGTH-2);line=substr(line,RSTART+RLENGTH)}}' "$source" >> "$matches_file"
  LC_ALL=C sort -u "$matches_file" -o "$matches_file"
  while IFS= read -r value; do
    [ -e "$value" ] || continue
    value=$(absolute_path "$value")
    case "$value" in "$CODEX_HOME_DIR"|"$CODEX_HOME_DIR"/*|"$SKILL_ROOT"|"$SKILL_ROOT"/*) continue ;; esac
    grep -Fqx "$value" "$seen_paths" && continue
    printf '%s\n' "$value" >> "$seen_paths"
    assert_plain_path "$value"
    if [ -d "$value" ]; then
      type=directory
      size=$(du -sk "$value" 2>/dev/null | awk '{print $1*1024}')
    else
      type=file
      size=$(file_size "$value")
    fi
    risk=medium; [ "${size:-0}" -le 10485760 ] || risk=high
    printf 'EXTERNAL_%s\tdecide\t%s\t%s\t%s\t%s\t%s\n' "$candidate_index" "$value" "$source" "$type" "${size:-0}" "$risk" >> "$candidate_file"
    candidate_index=$((candidate_index + 1))
  done < "$matches_file"
done < "$text_sources"
candidate_count=$((candidate_index - 1))

if [ "$INVENTORY" -eq 1 ]; then
  printf '# Codex personalization export inventory\n\n- Codex home: $CODEX_HOME\n- Personal skills: %s\n- External candidates: %s\n\nDecision table: %s\n\nNo external file was copied. Use the automatic safe export to skip all candidates, or set actions to include, map-only, or skip when external content is required.\n' \
    "$(wc -l < "$skills_list" | tr -d ' ')" "$candidate_count" "$candidate_file" > "$OUTPUT/MIGRATION_INVENTORY.md"
  printf 'Inventory complete: %s\nExternal decisions: %s\n' "$OUTPUT/MIGRATION_INVENTORY.md" "$candidate_file"
  exit 0
fi

if [ "$candidate_count" -gt 0 ]; then
  [ "$AUTO_SKIP_EXTERNAL" -eq 0 ] || [ -z "$DECISIONS" ] || die 'Use either --auto-skip-external or --external-decisions, not both.'
  if [ "$AUTO_SKIP_EXTERNAL" -eq 1 ]; then
    auto_decisions="$OUTPUT/external-decisions.auto.tsv"
    awk -F '\t' 'BEGIN{OFS="\t"} NR==1{print;next}{$2="skip";print}' "$candidate_file" > "$auto_decisions"
    awk -F '\t' 'NR>1{print}' "$auto_decisions" > "$validated_decisions"
    printf 'Auto-skipped external references: %s\nAutomatic decisions: %s\n' "$candidate_count" "$auto_decisions"
  else
    [ -n "$DECISIONS" ] && [ -f "$DECISIONS" ] || die 'External references require --external-decisions after inventory or --auto-skip-external.'
    awk -F '\t' '
      NR==FNR {if(FNR>1){candidate[$1]=$3;required[$1]=1};next}
      FNR==1 {next}
      {sub(/\r$/,""); if(!($1 in candidate)){print "Unknown decision ID: "$1 > "/dev/stderr";bad=1;next}
       if(seen[$1]++){print "Duplicate decision ID: "$1 > "/dev/stderr";bad=1}
       if($2!="include"&&$2!="map-only"&&$2!="skip"){print "Invalid action for "$1 > "/dev/stderr";bad=1}
       if($3!=candidate[$1]){print "Changed path for "$1 > "/dev/stderr";bad=1}
       print $0}
      END{for(id in required)if(!seen[id]){print "Missing decision for "id > "/dev/stderr";bad=1};exit bad}
    ' "$candidate_file" "$DECISIONS" > "$validated_decisions" || die 'External decision validation failed.'
  fi
else
  : > "$validated_decisions"
fi

staging=$(mktemp -d)
root="$staging/codex-personalization-bundle"
payload="$root/payload"
mkdir -p "$payload/instructions" "$payload/memory/sources" "$payload/skills" "$payload/prompts" "$payload/external" "$payload/integrations/automations" "$root/bootstrap"

pre_scan=()
[ -f "$AGENTS" ] && pre_scan+=("$AGENTS")
[ -d "$MEMORY" ] && pre_scan+=("$MEMORY")
[ -d "$PROMPTS" ] && pre_scan+=("$PROMPTS")
[ -d "$AUTOMATIONS" ] && pre_scan+=("$AUTOMATIONS")
[ -f "$CONFIG" ] && pre_scan+=("$CONFIG")
while IFS=$'\t' read -r name skill_path; do [ -z "$skill_path" ] || pre_scan+=("$skill_path"); done < "$skills_list"
while IFS=$'\t' read -r id action path referenced type size risk; do [ "$action" != include ] || pre_scan+=("$path"); done < "$validated_decisions"
secret_scan "$OUTPUT/secret-scan-source.md" "${pre_scan[@]}"

[ -f "$AGENTS" ] && cp -p "$AGENTS" "$payload/instructions/AGENTS.md"
if [ -d "$MEMORY" ]; then
  while IFS= read -r file; do
    relative=${file#"$MEMORY"/}; is_denied_relative "$relative" && continue
    mkdir -p "$(dirname "$payload/memory/sources/$relative")"
    cp -p "$file" "$payload/memory/sources/$relative"
  done < <(find "$MEMORY" -type f -name '*.md' -print)
fi
printf '# Portable Codex Memory\n\nGenerated from reviewed Markdown memory sources. Explicit task instructions override this recall layer.\n' > "$payload/memory/portable-memory.md"
if [ -d "$MEMORY" ]; then
  while IFS= read -r file; do
    relative=${file#"$MEMORY"/}; is_denied_relative "$relative" && continue
    printf '\n## %s\n\n' "$relative" >> "$payload/memory/portable-memory.md"
    cat "$file" >> "$payload/memory/portable-memory.md"
    printf '\n' >> "$payload/memory/portable-memory.md"
  done < <(find "$MEMORY" -type f -name '*.md' -print | LC_ALL=C sort)
fi
while IFS=$'\t' read -r name skill_path; do [ -z "$skill_path" ] || copy_portable_tree "$skill_path" "$payload/skills/$name"; done < "$skills_list"
if [ -d "$PROMPTS" ]; then
  while IFS= read -r file; do cp -p "$file" "$payload/prompts/"; done < <(find "$PROMPTS" -maxdepth 1 -type f -name '*.md' -print)
fi

automation_list=$(mktemp)
: > "$automation_list"
if [ -d "$AUTOMATIONS" ]; then
  while IFS= read -r file; do
    automation_id=$(basename "$(dirname "$file")")
    cp -p "$file" "$payload/integrations/automations/$automation_id.toml"
    printf '%s\n' "$automation_id" >> "$automation_list"
  done < <(find "$AUTOMATIONS" -type f -name automation.toml -print)
fi
[ -f "$CONFIG" ] && write_portable_config "$CONFIG" "$payload/integrations/portable-config.toml"
extract_integrations "$CONFIG" "$payload/integrations"
write_integrations_json "$payload/integrations"

external_manifest="$payload/integrations/external-references.tsv"
printf 'id\taction\ttype\tsize_bytes\trisk\tpayload\treferenced_by\n' > "$external_manifest"
while IFS=$'\t' read -r id action path referenced type size risk; do
  [ -n "$id" ] || continue
  leaf=$(basename "$path"); payload_path=''
  if [ "$action" = include ]; then
    copy_portable_tree "$path" "$payload/external/$id/$leaf"
    payload_path="payload/external/$id/$leaf"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$action" "$type" "$size" "$risk" "$payload_path" "$referenced" >> "$external_manifest"
done < "$validated_decisions"

mapping_raw=$(mktemp)
mapping=$(mktemp)
while IFS=$'\t' read -r id action path referenced type size risk; do [ -z "$id" ] || printf '%s\t${%s}\n' "$path" "$id" >> "$mapping_raw"; done < "$validated_decisions"
printf '%s\t$CODEX_HOME\n%s\t$DOCUMENTS\n%s\t$HOME\n' "$CODEX_HOME_DIR" "$DOCUMENTS" "$HOME_DIR" >> "$mapping_raw"
awk -F '\t' '{print length($1) "\t" $0}' "$mapping_raw" | LC_ALL=C sort -rn | cut -f2- > "$mapping"
transform_tree_tokens "$payload" "$mapping"
rm -f "$mapping_raw" "$mapping"

cp -p "$SKILL_ROOT/assets/RESTORE_PROMPT.md" "$root/RESTORE_PROMPT.md"
for file in common.sh restore.ps1 restore.sh rollback.ps1 rollback.sh; do
  [ -f "$SCRIPT_DIR/$file" ] || die "Missing bootstrap script: $SCRIPT_DIR/$file"
  cp -p "$SCRIPT_DIR/$file" "$root/bootstrap/$file"
done
secret_scan "$OUTPUT/secret-scan-bundle.md" "$payload"

printf '# Codex Personalization Migration Report\n\n- Format: 1.0\n- Created: %s\n- Source platform: macos\n- Personal skills: %s\n- External references: %s\n\nPlugins, MCP servers, and automations remain pending until reconstructed and verified on the target computer.\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(wc -l < "$skills_list" | tr -d ' ')" "$candidate_count" > "$root/MIGRATION_REPORT.md"
write_manifest "$root" "$external_manifest" macos "$automation_list"
write_bundle_checksums "$root"
rm -f "$automation_list"; automation_list=''

zip_path="$OUTPUT/codex-personalization-$(date -u +%Y%m%dT%H%M%SZ).zip"
if command -v zip >/dev/null 2>&1; then
  (cd "$staging" && zip -qr "$zip_path" codex-personalization-bundle) || die 'zip command failed'
else
  python_command=''
  for candidate in python3 python python.exe; do
    if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c 'import zipfile' >/dev/null 2>&1; then python_command=$candidate; break; fi
  done
  [ -n "$python_command" ] || die 'Creating the bundle requires zip or a working Python 3 runtime.'
  "$python_command" - "$staging" "$zip_path" <<'PY'
import os, sys, zipfile
staging, output = sys.argv[1:]
root = os.path.join(staging, "codex-personalization-bundle")
with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for current, directories, files in os.walk(root):
        directories[:] = sorted(d for d in directories if not os.path.islink(os.path.join(current, d)))
        for name in sorted(files):
            path = os.path.join(current, name)
            if os.path.islink(path):
                raise SystemExit(f"Refusing to archive symbolic link: {path}")
            archive.write(path, os.path.relpath(path, staging).replace(os.sep, "/"))
PY
fi
printf '%s  %s\n' "$(sha256_file "$zip_path")" "$(basename "$zip_path")" > "$zip_path.sha256"
printf 'Bundle: %s\nSHA-256: %s\nExternal inventory: %s\n' "$zip_path" "$zip_path.sha256" "$candidate_file"
