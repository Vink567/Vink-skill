#!/bin/bash

set -euo pipefail
IFS=$'\n\t'

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
require_command() { command -v "$1" >/dev/null 2>&1 || die "Required command is unavailable: $1"; }

absolute_path() {
  local value="$1" parent name resolved_parent
  if [ -d "$value" ]; then (cd "$value" && pwd -P); return; fi
  parent=$(dirname "$value"); name=$(basename "$value")
  if [ -d "$parent" ]; then resolved_parent=$(cd "$parent" && pwd -P)
  else resolved_parent=$(absolute_path "$parent"); fi
  if [ "$resolved_parent" = / ]; then printf '/%s\n' "$name"; else printf '%s/%s\n' "$resolved_parent" "$name"; fi
}

portable_relative() {
  local base="$1" path="$2"
  case "$path" in
    "$base") printf '.\n' ;;
    "$base"/*) printf '%s\n' "${path#"$base"/}" ;;
    *) die "Path is outside expected root: $path" ;;
  esac
}

is_denied_relative() {
  local relative="/$1/" name
  case "$relative" in
    */.git/*|*/.svn/*|*/.hg/*|*/node_modules/*|*/__pycache__/*|*/cache/*|*/logs/*|*/sessions/*|*/archived_sessions/*|*/attachments/*|*/generated_images/*|*/browser/*|*/secrets/*|*/mcp-oauth-locks/*) return 0 ;;
  esac
  name=$(basename "$1")
  case "$name" in
    auth.json|*.sqlite|*.sqlite-shm|*.sqlite-wal|*.db|*.db-shm|*.db-wal|*.log|*.cookie|*.cookies|.env|.env.*|*credential*|*password*|*secret*|*token*|installation_id|cap_sid|session_index.jsonl|*.exe|*.dll|*.dylib|*.pem|*.p12|*.pfx|*.key) return 0 ;;
  esac
  return 1
}

assert_plain_path() {
  case "$1" in *$'\t'*|*$'\n'*|*$'\r'*) die "Paths containing tabs or newlines are unsupported: $1" ;; esac
}

copy_portable_tree() {
  local source="$1" destination="$2" item relative target
  assert_plain_path "$source"
  if [ -L "$source" ]; then
    [ -d "$source" ] || die "Linked files require map-only or skip: $source"
    source=$(cd "$source" && pwd -P)
  fi
  [ -e "$source" ] || die "Copy source does not exist: $source"
  if [ -f "$source" ]; then
    is_denied_relative "$(basename "$source")" && die "Denied export source: $source"
    mkdir -p "$(dirname "$destination")"; cp -p "$source" "$destination"; return
  fi
  mkdir -p "$destination"
  while IFS= read -r item; do
    relative=${item#"$source"/}; [ "$relative" = "$item" ] && continue
    is_denied_relative "$relative" && continue
    [ -L "$item" ] && continue
    target="$destination/$relative"
    if [ -d "$item" ]; then mkdir -p "$target"
    elif [ -f "$item" ]; then mkdir -p "$(dirname "$target")"; cp -p "$item" "$target"
    fi
  done < <(find "$source" -mindepth 1 -print)
}

sha256_file() {
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | awk '{print tolower($1)}'
  elif command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print tolower($1)}'
  elif command -v openssl >/dev/null 2>&1; then openssl dgst -sha256 "$1" | awk '{print tolower($NF)}'
  else die 'No SHA-256 implementation is available (shasum, sha256sum, or openssl).'; fi
}
sha256_stream() {
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 | awk '{print tolower($1)}'
  elif command -v sha256sum >/dev/null 2>&1; then sha256sum | awk '{print tolower($1)}'
  elif command -v openssl >/dev/null 2>&1; then openssl dgst -sha256 | awk '{print tolower($NF)}'
  else die 'No SHA-256 implementation is available (shasum, sha256sum, or openssl).'; fi
}
file_size() { if stat -f '%z' "$1" >/dev/null 2>&1; then stat -f '%z' "$1"; else stat -c '%s' "$1"; fi; }
is_text_file() { [ -f "$1" ] || return 1; LC_ALL=C grep -Iq . "$1" 2>/dev/null || [ ! -s "$1" ]; }

secret_scan() {
  local report="$1" findings=0 list file relative rule pattern line_number
  shift; list=$(mktemp); : > "$list"
  for path in "$@"; do
    [ -e "$path" ] || continue
    if [ -d "$path" ]; then
      while IFS= read -r file; do
        relative=${file#"$path"/}; is_denied_relative "$relative" || printf '%s\n' "$file" >> "$list"
      done < <(find "$path" -type f -print)
    elif ! is_denied_relative "$(basename "$path")"; then printf '%s\n' "$path" >> "$list"
    fi
  done
  sort -u "$list" -o "$list"
  {
    printf '# Secret scan\n\n'
    while IFS= read -r file; do
      is_text_file "$file" || continue
      while IFS='|' read -r rule pattern; do
        while IFS= read -r line_number; do
          [ -n "$line_number" ] || continue
          printf -- '- %s: %s:%s\n' "$rule" "$file" "$line_number"; findings=$((findings + 1))
        done < <(LC_ALL=C grep -En "$pattern" "$file" 2>/dev/null | cut -d: -f1 || true)
      done <<'RULES'
PRIVATE_KEY|-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----
GITHUB_TOKEN|gh[pousr]_[A-Za-z0-9]{20,}
OPENAI_KEY|sk-[A-Za-z0-9_-]{20,}
AWS_ACCESS_KEY|AKIA[0-9A-Z]{16}
BEARER_TOKEN|[Aa]uthorization[[:space:]]*[:=][[:space:]]*[Bb]earer[[:space:]]+[A-Za-z0-9._~+/-]{12,}
JWT|eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}
RULES
      while IFS= read -r line_number; do
        [ -n "$line_number" ] || continue
        printf -- '- HIGH_ENTROPY_TOKEN: %s:%s\n' "$file" "$line_number"; findings=$((findings + 1))
      done < <(awk '
        function entropy(s,i,c,p,e,n){delete counts;n=length(s);e=0;for(i=1;i<=n;i++){c=substr(s,i,1);counts[c]++}for(c in counts){p=counts[c]/n;e-=p*log(p)/log(2)}return e}
        {lower=tolower($0);if(lower~/(sha256|placeholder|example|redacted|dummy|pattern)/)next;rest=$0
         while(match(rest,/[A-Za-z0-9_+\/=\-]{40,}/)){token=substr(rest,RSTART,RLENGTH);if(token~/[A-Z]/&&token~/[a-z]/&&token~/[0-9]/&&entropy(token)>=4.2){print NR;break}rest=substr(rest,RSTART+RLENGTH)}}
      ' "$file")
    done < "$list"
  } > "$report"
  rm -f "$list"
  [ "$findings" -eq 0 ] || die "Secret scan blocked the operation. Review $report; suspected values were not printed."
}

replace_file_tokens() {
  local file="$1" mappings="$2" temp; temp=$(mktemp)
  awk -F '\t' 'NR==FNR{source[++count]=$1;replacement[count]=$2;next}{line=$0;for(i=1;i<=count;i++){while((p=index(line,source[i]))>0){line=substr(line,1,p-1) replacement[i] substr(line,p+length(source[i]))}}print line}' "$mappings" "$file" > "$temp"
  mv "$temp" "$file"
}

transform_tree_tokens() {
  local root="$1" mappings="$2" file; [ -d "$root" ] || return 0
  while IFS= read -r file; do
    case "$file" in *.md|*.txt|*.toml|*.json|*.yaml|*.yml|*.ps1|*.sh|*.tsv) replace_file_tokens "$file" "$mappings" ;; esac
  done < <(find "$root" -type f -print)
}

json_escape() { awk 'BEGIN{ORS=""}{if(NR>1)printf "\\n";gsub(/\\/,"\\\\");gsub(/"/,"\\\"");gsub(/\t/,"\\t");gsub(/\r/,"\\r");printf "%s",$0}'; }

safe_archive_name() {
  local name="$1" segment old_ifs; [ -n "$name" ] || return 1
  case "$name" in *$'\t'*|*$'\n'*|*$'\r'*) return 1 ;; esac
  name=${name//\\//}
  case "$name" in /*|[A-Za-z]:*|//* ) return 1 ;; esac
  old_ifs=$IFS; IFS='/'; for segment in $name; do [ "$segment" = '..' ] && { IFS=$old_ifs; return 1; }; done; IFS=$old_ifs
  return 0
}

path_inside() {
  local path="${1%/}/" root="${2%/}/"
  case "$path" in "$root"*) return 0 ;; *) return 1 ;; esac
}

valid_external_id() {
  local suffix
  case "$1" in EXTERNAL_*) suffix=${1#EXTERNAL_} ;; *) return 1 ;; esac
  case "$suffix" in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac
}

is_broad_target() {
  local value="${1%/}" root home codex documents skills
  root=${2%/}; [ -n "$root" ] || root=/
  home=${3%/}; codex=${4%/}; documents=${5%/}; skills=${6%/}
  [ -n "$value" ] || return 0
  [ "$value" = "$root" ] || [ "$value" = "$home" ] || [ "$value" = "$codex" ] || [ "$value" = "$documents" ] || [ "$value" = "$skills" ]
}

tree_digest() {
  local path="$1" file; [ -e "$path" ] || return 1
  if [ -f "$path" ]; then sha256_file "$path"; return; fi
  (cd "$path"; while IFS= read -r file; do printf '%s\0%s\n' "$file" "$(sha256_file "$file")"; done < <(find . -type f -print | LC_ALL=C sort)) | sha256_stream
}
