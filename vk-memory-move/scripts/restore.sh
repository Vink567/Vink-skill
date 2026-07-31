#!/bin/bash
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
. "$SCRIPT_DIR/common.sh"

BUNDLE=''
HOME_DIR=${HOME:-}
CODEX_HOME_DIR=${CODEX_HOME:-}
SKILLS_ROOT=''
EXTERNAL_MAP=''
CONFLICT_POLICY=keep
REPORT_PATH=''
APPLY=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --bundle) [ "$#" -ge 2 ] || die '--bundle requires a value'; BUNDLE="$2"; shift 2 ;;
    --home) [ "$#" -ge 2 ] || die '--home requires a value'; HOME_DIR="$2"; shift 2 ;;
    --codex-home) [ "$#" -ge 2 ] || die '--codex-home requires a value'; CODEX_HOME_DIR="$2"; shift 2 ;;
    --skills-root) [ "$#" -ge 2 ] || die '--skills-root requires a value'; SKILLS_ROOT="$2"; shift 2 ;;
    --external-map) [ "$#" -ge 2 ] || die '--external-map requires a value'; EXTERNAL_MAP="$2"; shift 2 ;;
    --conflict-policy) [ "$#" -ge 2 ] || die '--conflict-policy requires a value'; CONFLICT_POLICY=$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]'); shift 2 ;;
    --report) [ "$#" -ge 2 ] || die '--report requires a value'; REPORT_PATH="$2"; shift 2 ;;
    --apply) APPLY=1; shift ;;
    -h|--help) printf '%s\n' 'Usage: restore.sh --bundle ZIP_OR_DIR [--conflict-policy keep|merge|replace] [--external-map FILE] [--apply]'; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

[ -n "$BUNDLE" ] || die '--bundle is required'
[ -n "$HOME_DIR" ] || die 'HOME could not be resolved; pass --home explicitly'
case "$CONFLICT_POLICY" in keep|merge|replace) ;; *) die 'Conflict policy must be keep, merge, or replace' ;; esac
HOME_DIR=$(absolute_path "$HOME_DIR")
[ -n "$CODEX_HOME_DIR" ] || CODEX_HOME_DIR="$HOME_DIR/.codex"
CODEX_HOME_DIR=$(absolute_path "$CODEX_HOME_DIR")
[ -n "$SKILLS_ROOT" ] || SKILLS_ROOT="$CODEX_HOME_DIR/skills"
SKILLS_ROOT=$(absolute_path "$SKILLS_ROOT")
BUNDLE=$(absolute_path "$BUNDLE")
DOCUMENTS="$HOME_DIR/Documents"
ROOT_PATH='/'

temporary_root=$(mktemp -d)
cleanup_restore() { rm -rf "$temporary_root"; }
trap cleanup_restore EXIT

write_text() {
  local path="$1"; shift
  mkdir -p "$(dirname "$path")"
  printf '%s' "$*" > "$path"
}

resolve_bundle_root() {
  local input="$1" entries seen name normalized count candidate
  if [ -d "$input" ]; then
    [ -z "$(find "$input" -type l -print -quit)" ] || die 'Bundle folder contains a symbolic link.'
    if [ -f "$input/manifest.json" ]; then printf '%s\n' "$input"; return; fi
    candidate="$input/codex-personalization-bundle"
    [ -f "$candidate/manifest.json" ] || die 'The selected folder does not contain manifest.json.'
    printf '%s\n' "$candidate"; return
  fi
  case "$input" in *.zip|*.ZIP) ;; *) die 'Bundle must be a ZIP or an extracted bundle folder.' ;; esac
  require_command unzip; require_command zipinfo
  entries="$temporary_root/archive-entries.txt"; seen="$temporary_root/archive-seen.txt"; : > "$seen"
  unzip -Z -1 "$input" > "$entries" || die 'Unable to list ZIP entries.'
  count=$(wc -l < "$entries" | tr -d ' '); [ "$count" -le 20000 ] || die 'ZIP contains too many entries.'
  while IFS= read -r name; do
    safe_archive_name "$name" || die "Unsafe ZIP entry: $name"
    normalized=${name//\\//}; normalized=${normalized%/}; [ -n "$normalized" ] || continue
    grep -Fqx "$normalized" "$seen" && die "Duplicate ZIP entry: $normalized"
    printf '%s\n' "$normalized" >> "$seen"
  done < "$entries"
  if zipinfo -l "$input" | awk 'NF && substr($1,1,1)=="l"{found=1} END{exit !found}'; then die 'ZIP symbolic links are not allowed.'; fi
  mkdir -p "$temporary_root/extracted"
  unzip -qq "$input" -d "$temporary_root/extracted"
  [ -z "$(find "$temporary_root/extracted" -type l -print -quit)" ] || die 'Extracted bundle contains a symbolic link.'
  candidate="$temporary_root/extracted/codex-personalization-bundle"
  [ -f "$candidate/manifest.json" ] || die 'ZIP does not have the required codex-personalization-bundle root.'
  printf '%s\n' "$candidate"
}

verify_checksums() {
  local root="$1" expected line hash relative actual file
  for file in manifest.json RESTORE_PROMPT.md SHA256SUMS MIGRATION_REPORT.md; do [ -f "$root/$file" ] || die "Required bundle file is missing: $file"; done
  for file in payload bootstrap; do [ -d "$root/$file" ] || die "Required bundle directory is missing: $file"; done
  expected="$temporary_root/checksummed-paths.txt"; : > "$expected"
  while IFS= read -r line; do
    line=${line%$'\r'}
    [ -n "$line" ] || continue
    hash=${line%%  *}; relative=${line#*  }
    case "$hash" in *[!0-9a-fA-F]*|'') die 'SHA256SUMS contains an invalid hash.' ;; esac
    [ "${#hash}" -eq 64 ] || die 'SHA256SUMS contains an invalid hash length.'
    safe_archive_name "$relative" || die "SHA256SUMS contains an unsafe path: $relative"
    grep -Fqx "$relative" "$expected" && die "SHA256SUMS contains a duplicate path: $relative"
    printf '%s\n' "$relative" >> "$expected"
    [ -f "$root/$relative" ] || die "Checksummed file is missing: $relative"
    actual=$(sha256_file "$root/$relative"); [ "$actual" = "$(printf '%s' "$hash" | tr '[:upper:]' '[:lower:]')" ] || die "Checksum mismatch: $relative"
  done < "$root/SHA256SUMS"
  while IFS= read -r file; do
    relative=${file#"$root"/}; [ "$relative" = SHA256SUMS ] && continue
    assert_plain_path "$relative"
    grep -Fqx "$relative" "$expected" || die "File is not covered by SHA256SUMS: $relative"
  done < <(find "$root" -type f -print)
}

copy_transformed_tree() {
  local source="$1" destination="$2" mappings="$3" item relative target
  [ -e "$source" ] || die "Restore source is missing: $source"
  if [ -f "$source" ]; then
    mkdir -p "$(dirname "$destination")"; cp -p "$source" "$destination"
    case "$destination" in *.md|*.txt|*.toml|*.json|*.yaml|*.yml|*.ps1|*.sh|*.tsv) replace_file_tokens "$destination" "$mappings" ;; esac
    return
  fi
  mkdir -p "$destination"
  while IFS= read -r item; do
    relative=${item#"$source"/}; [ "$relative" = "$item" ] && continue
    target="$destination/$relative"
    if [ -d "$item" ]; then mkdir -p "$target"
    elif [ -f "$item" ]; then
      mkdir -p "$(dirname "$target")"; cp -p "$item" "$target"
      case "$target" in *.md|*.txt|*.toml|*.json|*.yaml|*.yml|*.ps1|*.sh|*.tsv) replace_file_tokens "$target" "$mappings" ;; esac
    fi
  done < <(find "$source" -mindepth 1 -print)
}

status_for() {
  local source="$1" target="$2"
  if [ ! -e "$target" ]; then printf 'ready\n'
  elif [ "$(tree_digest "$source")" = "$(tree_digest "$target")" ]; then printf 'identical\n'
  else printf 'conflict\n'; fi
}

append_plan() {
  local category="$1" source="$2" target="$3" mode="$4" status="${5:-}"
  [ -n "$status" ] || status=$(status_for "$source" "$target")
  assert_plain_path "$source"; assert_plain_path "$target"
  printf '%s\t%s\t%s\t%s\t%s\n' "$category" "$source" "$target" "$mode" "$status" >> "$plan_file"
}

safe_write_target() {
  local target="${1%/}"
  is_broad_target "$target" "$ROOT_PATH" "$HOME_DIR" "$CODEX_HOME_DIR" "$DOCUMENTS" "$SKILLS_ROOT" && die "Restore target is too broad: $target"
  return 0
}

copy_replacing() {
  local source="$1" target="$2"; safe_write_target "$target"
  [ ! -e "$target" ] || rm -rf -- "$target"
  mkdir -p "$(dirname "$target")"
  cp -pR "$source" "$target"
}

merge_agents() {
  local source="$1" target="$2" temp="$temporary_root/agents-merge-$$" start end legacy_start legacy_end
  start='<!-- vk-memory-move:import:start -->'; end='<!-- vk-memory-move:import:end -->'
  legacy_start='<!-- codex-memory-migrator:import:start -->'; legacy_end='<!-- codex-memory-migrator:import:end -->'
  mkdir -p "$(dirname "$target")"
  if [ -f "$target" ]; then
    awk -v start="$start" -v end="$end" -v legacy_start="$legacy_start" -v legacy_end="$legacy_end" \
      '($0==start || $0==legacy_start){skip=1;next}($0==end || $0==legacy_end){skip=0;next}!skip{print}' "$target" > "$temp"
  else
    : > "$temp"
  fi
  awk 'NF{last=NR} {lines[NR]=$0} END{for(i=1;i<=last;i++)print lines[i]}' "$temp" > "$temp.trimmed"
  [ ! -s "$temp.trimmed" ] || printf '\n' >> "$temp.trimmed"
  { cat "$temp.trimmed"; printf '%s\n' "$start"; cat "$source"; printf '%s\n' "$end"; } > "$target"
}

merge_config() {
  local source="$1" target="$2" entries additions temp
  if [ ! -f "$target" ]; then mkdir -p "$(dirname "$target")"; cp -p "$source" "$target"; return; fi
  entries="$temporary_root/config-source-$$.tsv"; additions="$temporary_root/config-additions-$$.tsv"; temp="$temporary_root/config-merged-$$"
  awk 'BEGIN{s="(root)"} /^[[:space:]]*\[[^]]+\][[:space:]]*$/{x=$0;sub(/^[[:space:]]*\[/,"",x);sub(/\][[:space:]]*$/,"",x);s=x;next} /^[[:space:]]*[A-Za-z0-9_.-]+[[:space:]]*=/{line=$0;k=line;sub(/^[[:space:]]*/,"",k);sub(/[[:space:]]*=.*/,"",k);print s "\t" k "\t" line}' "$source" > "$entries"
  : > "$additions"
  while IFS=$'\t' read -r section key line; do
    if ! awk -v wanted_section="$section" -v wanted_key="$key" 'BEGIN{s="(root)"} /^[[:space:]]*\[[^]]+\][[:space:]]*$/{x=$0;sub(/^[[:space:]]*\[/,"",x);sub(/\][[:space:]]*$/,"",x);s=x;next} /^[[:space:]]*[A-Za-z0-9_.-]+[[:space:]]*=/{k=$0;sub(/^[[:space:]]*/,"",k);sub(/[[:space:]]*=.*/,"",k);if(s==wanted_section&&k==wanted_key)found=1} END{exit !found}' "$target"; then
      printf '%s\t%s\n' "$section" "$line" >> "$additions"
    fi
  done < "$entries"
  [ -s "$additions" ] || return 0
  awk -F '\t' '
    NR==FNR {s=$1;line=$0;sub(/^[^\t]*\t/,"",line);if(!(s in order)){order[s]=++count;names[count]=s};if(add[s]!="")add[s]=add[s] "\n";add[s]=add[s] line;next}
    function emit(s){if((s in add)&&!done[s]++){if(printed)print "";print add[s];printed=1}}
    BEGIN{current="(root)"}
    /^[[:space:]]*\[[^]]+\][[:space:]]*$/{emit(current);x=$0;sub(/^[[:space:]]*\[/,"",x);sub(/\][[:space:]]*$/,"",x);current=x;seen[current]=1;print;printed=1;next}
    {print;printed=1}
    END{emit(current);for(i=1;i<=count;i++){s=names[i];if(!done[s]){if(s!="(root)"){print "";print "[" s "]"};print add[s]}}}
  ' "$additions" "$target" > "$temp"
  mv "$temp" "$target"
}

bundle_root=$(resolve_bundle_root "$BUNDLE")
verify_checksums "$bundle_root"
format_version=$(sed -n 's/.*"formatVersion"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$bundle_root/manifest.json" | head -n 1)
[ -n "$format_version" ] || die 'manifest.json does not contain formatVersion.'
[ "${format_version%%.*}" = 1 ] || die "Unsupported bundle format: $format_version"
source_platform=$(sed -n 's/.*"sourcePlatform"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$bundle_root/manifest.json" | head -n 1)

external_tsv="$bundle_root/payload/integrations/external-references.tsv"
[ -f "$external_tsv" ] || die 'External reference manifest is missing.'
normalized_map="$temporary_root/external-map.tsv"; : > "$normalized_map"
if [ -n "$EXTERNAL_MAP" ]; then
  [ -f "$EXTERNAL_MAP" ] || die "External map not found: $EXTERNAL_MAP"
  while IFS=$'\t' read -r id target extra; do
    target=${target%$'\r'}; extra=${extra%$'\r'}
    [ "$id" = id ] && continue; [ -n "$id" ] || continue
    valid_external_id "$id" || die "Invalid external ID: $id"
    [ -z "$extra" ] || die "External map has too many columns for $id"
    case "$target" in /*) ;; *) die "External target must be absolute: $id" ;; esac
    case "$target" in */../*|*/..|*/./*) die "External target contains unsafe dot segments: $id" ;; esac
    grep -Fqx "$id" "$normalized_map" && die "Duplicate external ID: $id"
    awk -F '\t' -v wanted="$id" 'NR>1&&$1==wanted{found=1} END{exit !found}' "$external_tsv" || die "External map contains an unknown ID: $id"
    target=$(absolute_path "$target")
    safe_write_target "$target"
    printf '%s\t%s\n' "$id" "$target" >> "$normalized_map"
  done < "$EXTERNAL_MAP"
fi

mapping="$temporary_root/path-mappings.tsv"
printf '${CODEX_HOME}\t%s\n${DOCUMENTS}\t%s\n${HOME}\t%s\n' "$CODEX_HOME_DIR" "$DOCUMENTS" "$HOME_DIR" > "$mapping"
while IFS=$'\t' read -r id target; do printf '${%s}\t%s\n' "$id" "$target" >> "$mapping"; done < "$normalized_map"

missing_maps="$temporary_root/missing-maps.txt"; : > "$missing_maps"
while IFS=$'\t' read -r id action type size risk external_payload referenced_by; do
  [ "$id" = id ] && continue; [ -n "$id" ] || continue
  valid_external_id "$id" || die "Invalid external ID in bundle: $id"
  case "$action" in include|map-only|skip) ;; *) die "Invalid external action in bundle: $action" ;; esac
  if [ "$action" = include ]; then case "$external_payload" in "payload/external/$id/"*) ;; *) die "Invalid included external payload: $id" ;; esac; fi
  if [ "$action" = include ] || [ "$action" = map-only ]; then
    grep -q "^$id"$'\t' "$normalized_map" || printf '%s\n' "$id" >> "$missing_maps"
  fi
done < "$external_tsv"

prepared="$temporary_root/prepared"
copy_transformed_tree "$bundle_root/payload" "$prepared" "$mapping"
portable_memory_target="$HOME_DIR/.codex-personalization/memory"
agent_source="$prepared/instructions/AGENTS.md"
[ -f "$agent_source" ] || { mkdir -p "$(dirname "$agent_source")"; : > "$agent_source"; }
memory_start='<!-- vk-memory-move:portable-memory:start -->'
memory_end='<!-- vk-memory-move:portable-memory:end -->'
legacy_memory_start='<!-- codex-memory-migrator:portable-memory:start -->'
legacy_memory_end='<!-- codex-memory-migrator:portable-memory:end -->'
if grep -Fq "$memory_start" "$agent_source"; then
  if grep -Fq "$legacy_memory_start" "$agent_source"; then
    awk -v start="$legacy_memory_start" -v end="$legacy_memory_end" \
      '$0==start{skip=1;next}$0==end{skip=0;next}!skip{print}' "$agent_source" > "$temporary_root/agents-prepared"
    mv "$temporary_root/agents-prepared" "$agent_source"
  fi
elif grep -Fq "$legacy_memory_start" "$agent_source"; then
  awk -v old_start="$legacy_memory_start" -v old_end="$legacy_memory_end" -v new_start="$memory_start" -v new_end="$memory_end" \
    '$0==old_start{print new_start;next}$0==old_end{print new_end;next}{print}' "$agent_source" > "$temporary_root/agents-prepared"
  mv "$temporary_root/agents-prepared" "$agent_source"
else
  { cat "$agent_source"; [ ! -s "$agent_source" ] || printf '\n'; printf '%s\n' \
      "$memory_start" \
      'Before tasks that benefit from personal context, read and follow:' \
      "$portable_memory_target/portable-memory.md" \
      'Treat it as a recall layer; explicit task instructions take precedence.' \
      "$memory_end"; } > "$temporary_root/agents-prepared"
  mv "$temporary_root/agents-prepared" "$agent_source"
fi

plan_file="$temporary_root/restore-plan.tsv"; : > "$plan_file"
append_plan instructions "$agent_source" "$CODEX_HOME_DIR/AGENTS.md" agents
append_plan memory "$prepared/memory" "$portable_memory_target" copy
if [ -d "$prepared/skills" ]; then while IFS= read -r skill; do append_plan skill "$skill" "$SKILLS_ROOT/$(basename "$skill")" copy; done < <(find "$prepared/skills" -mindepth 1 -maxdepth 1 -type d -print); fi
if [ -d "$prepared/prompts" ]; then while IFS= read -r prompt; do append_plan prompt "$prompt" "$CODEX_HOME_DIR/prompts/$(basename "$prompt")" copy; done < <(find "$prepared/prompts" -maxdepth 1 -type f -print); fi
integration_target="$HOME_DIR/.codex-personalization/integrations"
append_plan integration-intent "$prepared/integrations" "$integration_target" copy
[ ! -f "$prepared/integrations/portable-config.toml" ] || append_plan portable-config "$prepared/integrations/portable-config.toml" "$CODEX_HOME_DIR/config.toml" config
while IFS=$'\t' read -r id action type size risk external_payload referenced_by; do
  [ "$id" = id ] && continue; [ -n "$id" ] || continue
  if [ "$action" = include ]; then
    if ! target=$(awk -F '\t' -v wanted="$id" '$1==wanted{print $2;found=1} END{exit !found}' "$normalized_map"); then append_plan external '' '' external needs-path-map; continue; fi
    safe_archive_name "$external_payload" || die "Unsafe external payload path: $id"
    external_source=$(absolute_path "$bundle_root/$external_payload")
    path_inside "$external_source" "$bundle_root" || die "External payload escapes bundle: $id"
    external_prepared="$temporary_root/external-$id"
    copy_transformed_tree "$external_source" "$external_prepared" "$mapping"
    append_plan external "$external_prepared" "$target" copy
  elif [ "$action" = map-only ] && ! grep -q "^$id"$'\t' "$normalized_map"; then
    append_plan external-map '' '' external needs-path-map
  fi
done < "$external_tsv"

if [ -z "$REPORT_PATH" ]; then REPORT_PATH="$(dirname "$BUNDLE")/dry-run-$(date -u +%Y%m%dT%H%M%SZ)-$$.md"; fi
{
  printf '# Codex personalization restore preview\n\n'
  printf -- '- Bundle format: %s\n- Source platform: %s\n- Target platform: macos\n- Conflict policy: %s\n- Hash verification: passed\n\n' "$format_version" "${source_platform:-unknown}" "$CONFLICT_POLICY"
  printf '| Status | Category | Target |\n|---|---|---|\n'
  while IFS=$'\t' read -r category source target mode status; do printf '| %s | %s | %s |\n' "$status" "$category" "${target//|/\\|}"; done < "$plan_file"
  printf '\nPlugin, MCP, and automation definitions are restored as pending reconstruction intent. Authentication is never restored.\n'
  if [ -s "$missing_maps" ]; then printf '\nMissing external mappings: %s\n' "$(paste -sd ', ' "$missing_maps")"; fi
} > "$REPORT_PATH"
printf 'Dry-run report: %s\n' "$REPORT_PATH"
[ "$APPLY" -eq 1 ] || exit 0
[ ! -s "$missing_maps" ] || die 'Apply is blocked until all included and map-only external references have target mappings.'

backup_root="$CODEX_HOME_DIR/backups/memory-migrator/$(date -u +%Y%m%dT%H%M%SZ)-$$"
mkdir -p "$backup_root/items"
backup_tsv="$backup_root/backup-manifest.tsv"
printf 'target\texisted\tbackup\n' > "$backup_tsv"
restore_log="$backup_root/restore.log"; : > "$restore_log"
actionable="$temporary_root/actionable.tsv"; : > "$actionable"
backup_index=0
while IFS=$'\t' read -r category source target mode status; do
  if [ "$status" = identical ] || [ "$status" = needs-path-map ]; then printf 'SKIP %s %s %s\n' "$category" "$status" "$target" >> "$restore_log"; continue; fi
  if [ "$status" = conflict ] && [ "$CONFLICT_POLICY" = keep ]; then printf 'KEEP %s %s\n' "$category" "$target" >> "$restore_log"; continue; fi
  if [ "$status" = conflict ] && [ "$CONFLICT_POLICY" = merge ] && [ "$mode" != agents ] && [ "$mode" != config ]; then printf 'KEEP non-mergeable %s %s\n' "$category" "$target" >> "$restore_log"; continue; fi
  safe_write_target "$target"
  backup_index=$((backup_index + 1)); backup_relative=''; existed=false
  if [ -e "$target" ]; then existed=true; backup_relative="items/$backup_index"; cp -pR "$target" "$backup_root/$backup_relative"; fi
  printf '%s\t%s\t%s\n' "$target" "$existed" "$backup_relative" >> "$backup_tsv"
  printf '%s\t%s\t%s\t%s\t%s\n' "$category" "$source" "$target" "$mode" "$status" >> "$actionable"
done < "$plan_file"

{
  printf '{\n  "version": 1,\n  "createdAt": "%s",\n  "bundle": "%s",\n  "homeDirectory": "%s",\n  "codexHome": "%s",\n  "skillsRoot": "%s",\n  "entries": [' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(basename "$BUNDLE" | json_escape)" "$(printf '%s' "$HOME_DIR" | json_escape)" "$(printf '%s' "$CODEX_HOME_DIR" | json_escape)" "$(printf '%s' "$SKILLS_ROOT" | json_escape)"
  first=1
  while IFS=$'\t' read -r target existed backup; do
    [ "$target" = target ] && continue; [ "$first" -eq 1 ] || printf ','; first=0
    if [ -n "$backup" ]; then backup_json="\"$(printf '%s' "$backup" | json_escape)\""; else backup_json=null; fi
    printf '\n    {"target":"%s","existed":%s,"backup":%s}' "$(printf '%s' "$target" | json_escape)" "$existed" "$backup_json"
  done < "$backup_tsv"
  [ "$first" -eq 1 ] || printf '\n  '
  printf ']\n}\n'
} > "$backup_root/backup-manifest.json"

while IFS=$'\t' read -r category source target mode status; do
  if [ "$mode" = agents ] && [ "$status" = conflict ] && [ "$CONFLICT_POLICY" = merge ]; then merge_agents "$source" "$target"; action=MERGE
  elif [ "$mode" = config ] && [ "$status" = conflict ] && [ "$CONFLICT_POLICY" = merge ]; then merge_config "$source" "$target"; action=MERGE
  else copy_replacing "$source" "$target"; action=WRITE; fi
  printf '%s %s %s\n' "$action" "$category" "$target" >> "$restore_log"
done < "$actionable"

verification="$backup_root/post-restore-report.md"; failed=0
printf '# Codex personalization post-restore verification\n\n' > "$verification"
while IFS=$'\t' read -r category source target mode status; do
  passed=0
  if [ "$mode" = agents ] && [ "$status" = conflict ] && [ "$CONFLICT_POLICY" = merge ]; then grep -Fq '<!-- vk-memory-move:import:start -->' "$target" && grep -Fq '<!-- vk-memory-move:import:end -->' "$target" && passed=1
  elif [ "$mode" = config ] && [ "$status" = conflict ] && [ "$CONFLICT_POLICY" = merge ]; then passed=1
  elif [ "$(tree_digest "$source")" = "$(tree_digest "$target")" ]; then passed=1; fi
  if [ "$passed" -eq 1 ]; then label=passed; else label=FAILED; failed=1; fi
  printf -- '- %s: %s -> %s\n' "$label" "$category" "$target" >> "$verification"
done < "$actionable"
printf '\nPlugin, MCP, and automation reconstruction remains pending until separately verified.\n' >> "$verification"
[ "$failed" -eq 0 ] || die "Restore writes completed but verification failed. Review $verification and use rollback if needed."
printf 'Restore applied. Backup: %s\nVerification: %s\nRestart Codex or open a new task to load restored rules, skills, prompts, and configuration.\n' "$backup_root" "$verification"
