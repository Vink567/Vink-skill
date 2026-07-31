---
name: vk-memory-move
description: Safely inventory, export, transfer, restore, verify, or roll back portable Codex personalization across Windows and macOS. Use when a user is moving Codex rules, reviewed Markdown memories, personal skills, legacy prompts, portable preferences, automation definitions, or plugin/MCP reinstall intent between computers; when creating or inspecting a codex-personalization ZIP; or when recovering from a migration backup. Never migrate credentials, browser state, session transcripts, databases, caches, or machine binaries.
---

# vk Memory Move

Use the scripts in this skill for deterministic file operations. Keep secrets, login state, session data, databases, caches, and machine-specific binaries out of every bundle. Read [bundle-spec.md](references/bundle-spec.md) before changing the bundle format and [security-policy.md](references/security-policy.md) before expanding the export allowlist.

## Select the workflow

- Treat a direct request to package or move this computer's Codex personalization as permission to inventory and export in one workflow.
- Treat a direct request to restore an attached personalization bundle as permission to validate, dry-run, back up, apply with `merge`, and verify. Do not ask for redundant confirmation.
- Ask the user only when an integrity/security check fails, an external target path cannot be resolved, the requested result requires `replace`, or another blocking ambiguity cannot be handled safely.
- Treat a direct request to roll back a named migration backup as permission to preview and apply that rollback after validating the backup path.
- For a ZIP received without this skill installed, read its `RESTORE_PROMPT.md` and use the bootstrap script for the target OS.

## Export from the source computer

1. Resolve the actual Codex home from `CODEX_HOME`; otherwise use `$HOME/.codex`. Do not assume a username or drive letter.
2. Run the platform export script with `--inventory-only`/`-InventoryOnly` internally before exporting.
3. For a normal one-request export, rerun with `--auto-skip-external`/`-AutoSkipExternal`. This safely skips every Codex-directory-external reference that the user did not explicitly authorize and writes the automatic decision table for audit.
4. If the user explicitly asks to include or map external files, show only those candidates and collect the required decisions using [external-decisions.md](references/external-decisions.md). Never silently choose `include`.
5. If either secret scan fails, stop. Show only file paths, line numbers, and rule IDs; never repeat suspected secret values. Let the user remove, redact, or skip the source, then rerun.
6. Report the ZIP path, SHA-256 file path, included categories, automatically skipped external items, and warnings. Remind the user that the ZIP is low-sensitive plaintext and must not be committed publicly.

Windows:

```powershell
& "<skill>/scripts/export.ps1" -InventoryOnly -OutputDirectory "<output>"
& "<skill>/scripts/export.ps1" -OutputDirectory "<output>" -AutoSkipExternal
& "<skill>/scripts/export.ps1" -OutputDirectory "<output>" -ExternalDecisionFile "<external-decisions.tsv>"
```

macOS:

```bash
bash "<skill>/scripts/export.sh" --inventory-only --output "<output>"
bash "<skill>/scripts/export.sh" --output "<output>" --auto-skip-external
bash "<skill>/scripts/export.sh" --output "<output>" --external-decisions "<external-decisions.tsv>"
```

## Restore on the target computer

1. Keep the ZIP outside `CODEX_HOME` until it passes validation.
2. Resolve the target personal skill directory. Default to `${CODEX_HOME}/skills`; pass `--skills-root`/`-SkillsRoot` only when the target installation exposes a different user skill directory.
3. Run the restore script without `--apply`/`-Apply` and inspect the dry-run internally.
4. When the user directly asked to restore, use `merge` as the safe automatic policy. `merge` only appends a marked block to global instructions and adds missing portable config keys; it does not merge arbitrary same-name skill code. Never infer `replace`.
5. If the dry-run has no blocking integrity, security, or path-mapping issue, rerun immediately with `--apply`/`-Apply`. The original restore request is the confirmation. The script creates a timestamped backup before its first write.
6. Require archive-path validation, ZIP-symlink rejection, `SHA256SUMS` verification, compatible bundle version, a dry-run report, an on-disk backup, and a post-restore verification report. Do not claim plugins, MCP servers, or automations are active while their status is `pending`.
7. Return one compact completion summary: restored items, skipped/conflicting items, pending sign-ins, exact backup/rollback path, and whether to restart Codex.

Windows:

```powershell
& "<bundle>/bootstrap/restore.ps1" -Bundle "<zip-or-folder>"
& "<bundle>/bootstrap/restore.ps1" -Bundle "<zip-or-folder>" -Apply -ConflictPolicy Merge -ExternalMapFile "<external-map.tsv>"
```

macOS:

```bash
bash "<bundle>/bootstrap/restore.sh" --bundle "<zip-or-folder>"
bash "<bundle>/bootstrap/restore.sh" --bundle "<zip-or-folder>" --apply --conflict-policy merge --external-map "<external-map.tsv>"
```

## Rebuild integrations

Treat `payload/integrations/` as intent, not installed state. After the core restore:

1. Review marketplace sources and plugin IDs, then use the target Codex CLI or plugin UI to reinstall them.
2. Review MCP URLs or commands. Recreate only entries whose executable paths and environment-variable names exist on the target. Ask the user to supply environment values outside the bundle and reauthenticate OAuth connections.
3. Review automation reconstruction files, remap working directories, and recreate automations through the current Codex automation interface. Do not copy automation databases or run history.
4. Mark each item as `ready`, `installed`, `pending-auth`, `pending-path`, `unsupported`, or `failed` in the post-restore report.

## Roll back

Use only the backup directory printed by the applied restore. When the user directly asks to roll back that exact backup, preview it internally and apply immediately if validation passes. Rollback removes paths created by the restore and restores previous files/directories from the backup manifest.

```powershell
& "<skill>/scripts/rollback.ps1" -BackupDirectory "<backup>"
& "<skill>/scripts/rollback.ps1" -BackupDirectory "<backup>" -Apply
```

```bash
bash "<skill>/scripts/rollback.sh" --backup "<backup>"
bash "<skill>/scripts/rollback.sh" --backup "<backup>" --apply
```

## Hard rules

- Never export `auth.json`, secrets, OAuth locks, cookies, browser profiles, session transcripts, SQLite/WAL files, logs, caches, plugin caches/binaries, generated images, attachments, or installation IDs.
- Never emit secret values in reports.
- Never overwrite an existing target item without a selected policy and an on-disk backup.
- Never treat memory as the only source of mandatory guidance. Restore durable rules through `AGENTS.md` and reference the portable Markdown memory from there.
- Never edit Codex's generated internal memory database as a control surface.
- Never upload or commit a user's generated bundle to this public repository.
