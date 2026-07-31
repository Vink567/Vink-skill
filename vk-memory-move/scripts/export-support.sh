#!/bin/bash

write_portable_config() {
  local source="$1" destination="$2"
  [ -f "$source" ] || return 0
  awk '
    function emit(section,key,line) {
      allowed=(section=="(root)" && key~/^(model|model_reasoning_effort|disable_response_storage|personality)$/) ||
              (section=="desktop" && key=="followUpQueueMode") ||
              (section=="features" && key~/^(memories|personality|fast_mode)$/) ||
              (section=="memories" && key~/^(generate_memories|use_memories|disable_on_external_context|min_rate_limit_remaining_percent)$/)
      if(!allowed)return
      if(section!="(root)" && !seen[section]++){if(wrote)print "";print "[" section "]"}
      print line; wrote=1
    }
    BEGIN{section="(root)";print "# Portable preferences exported by vk-memory-move."}
    /^[[:space:]]*\[[^]]+\][[:space:]]*$/ {line=$0;gsub(/^[[:space:]]*\[/,"",line);gsub(/\][[:space:]]*$/,"",line);section=line;next}
    /^[[:space:]]*[A-Za-z0-9_.-]+[[:space:]]*=/ {line=$0;key=line;sub(/^[[:space:]]*/,"",key);sub(/[[:space:]]*=.*/,"",key);emit(section,key,line)}
  ' "$source" > "$destination"
}

extract_integrations() {
  local source="$1" output_root="$2"
  : > "$output_root/marketplaces.tsv"
  : > "$output_root/plugins.tsv"
  : > "$output_root/mcp.tsv"
  [ -f "$source" ] || return 0
  awk -v markets="$output_root/marketplaces.tsv" -v plugins="$output_root/plugins.tsv" -v mcp="$output_root/mcp.tsv" '
    function clean(v){gsub(/^[[:space:]]+|[[:space:]]+$/,"",v);if(v~/^".*"$/||v~/^\047.*\047$/)v=substr(v,2,length(v)-2);gsub(/\t/," ",v);return v}
    function remember(kind,name){key=kind SUBSEP name;if(!seen[key]++){order_kind[++count]=kind;order_name[count]=name}}
    /^[[:space:]]*\[[^]]+\][[:space:]]*$/ {
      section=$0;gsub(/^[[:space:]]*\[/,"",section);gsub(/\][[:space:]]*$/,"",section);type=name=""
      if(section~/^marketplaces\./){type="market";name=section;sub(/^marketplaces\./,"",name);gsub(/["\047]/,"",name);remember(type,name)}
      else if(section~/^plugins\./){type="plugin";name=section;sub(/^plugins\./,"",name);gsub(/["\047]/,"",name);remember(type,name)}
      else if(section~/^mcp_servers\.[^.]+\.env$/){type="mcp-env";name=section;sub(/^mcp_servers\./,"",name);sub(/\.env$/,"",name);remember("mcp",name)}
      else if(section~/^mcp_servers\.[^.]+$/){type="mcp";name=section;sub(/^mcp_servers\./,"",name);remember(type,name)}
      next
    }
    /^[[:space:]]*[A-Za-z0-9_.-]+[[:space:]]*=/ {
      line=$0;key=line;sub(/^[[:space:]]*/,"",key);sub(/[[:space:]]*=.*/,"",key);value=line;sub(/^[^=]*=/,"",value);value=clean(value)
      idx=type SUBSEP name
      if(type=="mcp-env"){midx="mcp" SUBSEP name;if(env_names[midx]!="")env_names[midx]=env_names[midx] ",";env_names[midx]=env_names[midx] key;next}
      if(key=="source_type")source_type[idx]=value;else if(key=="source")source[idx]=value;else if(key=="ref")ref[idx]=value;else if(key=="enabled")enabled[idx]=value
      else if(key=="url")url[idx]=value;else if(key=="oauth_resource")oauth[idx]=value;else if(key=="command")command[idx]=value;else if(key=="args")args[idx]=value
    }
    END{for(i=1;i<=count;i++){kind=order_kind[i];name=order_name[i];idx=kind SUBSEP name
      if(kind=="market")print name "\t" source_type[idx] "\t" source[idx] "\t" ref[idx] >> markets
      else if(kind=="plugin")print name "\t" enabled[idx] >> plugins
      else if(kind=="mcp")print name "\t" url[idx] "\t" oauth[idx] "\t" command[idx] "\t" args[idx] "\t" env_names[idx] >> mcp
    }}
  ' "$source"
}

write_integrations_json() {
  local output_root="$1" first name source_type source ref enabled url oauth command args env_names
  {
    printf '{\n  "status": "pending-reinstall",\n  "marketplaces": ['
    first=1
    while IFS=$'\t' read -r name source_type source ref; do
      [ -n "$name" ] || continue; [ "$first" -eq 1 ] || printf ','; first=0
      printf '\n    {"name":"%s","source_type":"%s","source":"%s","ref":"%s"}' "$(printf '%s' "$name"|json_escape)" "$(printf '%s' "$source_type"|json_escape)" "$(printf '%s' "$source"|json_escape)" "$(printf '%s' "$ref"|json_escape)"
    done < "$output_root/marketplaces.tsv"
    [ "$first" -eq 1 ] || printf '\n  '
    printf '],\n  "plugins": ['; first=1
    while IFS=$'\t' read -r name enabled; do
      [ -n "$name" ] || continue; [ "$first" -eq 1 ] || printf ','; first=0
      printf '\n    {"id":"%s","enabled":"%s"}' "$(printf '%s' "$name"|json_escape)" "$(printf '%s' "$enabled"|json_escape)"
    done < "$output_root/plugins.tsv"
    [ "$first" -eq 1 ] || printf '\n  '
    printf ']\n}\n'
  } > "$output_root/plugins.json"
  {
    printf '{\n  "status": "pending-auth-or-path-review",\n  "servers": ['; first=1
    while IFS=$'\t' read -r name url oauth command args env_names; do
      [ -n "$name" ] || continue; [ "$first" -eq 1 ] || printf ','; first=0
      printf '\n    {"name":"%s","url":"%s","oauth_resource":"%s","command":"%s","args":"%s","env_names":"%s"}' \
        "$(printf '%s' "$name"|json_escape)" "$(printf '%s' "$url"|json_escape)" "$(printf '%s' "$oauth"|json_escape)" \
        "$(printf '%s' "$command"|json_escape)" "$(printf '%s' "$args"|json_escape)" "$(printf '%s' "$env_names"|json_escape)"
    done < "$output_root/mcp.tsv"
    [ "$first" -eq 1 ] || printf '\n  '
    printf ']\n}\n'
  } > "$output_root/mcp.json"
}

write_bundle_checksums() {
  local root="$1" file relative
  : > "$root/SHA256SUMS"
  while IFS= read -r file; do
    relative=${file#"$root"/}
    [ "$relative" = 'SHA256SUMS' ] && continue
    printf '%s  %s\n' "$(sha256_file "$file")" "$relative" >> "$root/SHA256SUMS"
  done < <(find "$root" -type f -print | LC_ALL=C sort)
}

write_manifest() {
  local root="$1" external_tsv="$2" source_platform="$3" automation_tsv="$4" file relative first
  {
    printf '{\n  "formatVersion": "1.0",\n  "createdAt": "%s",\n  "sourcePlatform": "%s",\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$source_platform"
    printf '  "generator": {"name":"vk-memory-move","version":"0.1.3"},\n'
    printf '  "pathVariables": ["HOME","CODEX_HOME","DOCUMENTS"'
    while IFS=$'\t' read -r id action type size risk payload referenced_by; do [ "$id" = id ] && continue; [ -n "$id" ] && printf ',"%s"' "$id"; done < "$external_tsv"
    printf '],\n  "assets": ['; first=1
    while IFS= read -r file; do
      relative=${file#"$root"/}; case "$relative" in manifest.json|SHA256SUMS) continue ;; esac
      [ "$first" -eq 1 ] || printf ','; first=0
      printf '\n    {"path":"%s","sha256":"%s","bytes":%s}' "$(printf '%s' "$relative"|json_escape)" "$(sha256_file "$file")" "$(file_size "$file")"
    done < <(find "$root" -type f -print | LC_ALL=C sort)
    [ "$first" -eq 1 ] || printf '\n  '
    printf '],\n  "externalReferences": ['; first=1
    while IFS=$'\t' read -r id action type size risk payload referenced_by; do
      [ "$id" = id ] && continue
      [ -n "$id" ] || continue; [ "$first" -eq 1 ] || printf ','; first=0
      if [ -n "$payload" ]; then payload_json="\"$(printf '%s' "$payload"|json_escape)\""; else payload_json='null'; fi
      printf '\n    {"id":"%s","action":"%s","type":"%s","size_bytes":%s,"risk":"%s","payload":%s,"referenced_by":"%s"}' "$id" "$action" "$type" "${size:-0}" "$risk" "$payload_json" "$(printf '%s' "$referenced_by"|json_escape)"
    done < "$external_tsv"
    [ "$first" -eq 1 ] || printf '\n  '
    printf '],\n  "integrations": {"plugins":['; first=1
    while IFS=$'\t' read -r name enabled; do [ -n "$name" ] || continue; [ "$first" -eq 1 ] || printf ',';first=0;printf '"%s"' "$(printf '%s' "$name"|json_escape)";done < "$root/payload/integrations/plugins.tsv"
    printf '],"mcp":['; first=1
    while IFS=$'\t' read -r name rest; do [ -n "$name" ] || continue; [ "$first" -eq 1 ] || printf ',';first=0;printf '"%s"' "$(printf '%s' "$name"|json_escape)";done < "$root/payload/integrations/mcp.tsv"
    printf '],"automations":['; first=1
    while IFS= read -r name; do [ -n "$name" ] || continue; [ "$first" -eq 1 ] || printf ',';first=0;printf '"%s"' "$(printf '%s' "$name"|json_escape)";done < "$automation_tsv"
    printf '],"status":"pending"},\n  "warnings": []\n}\n'
  } > "$root/manifest.json"
}
