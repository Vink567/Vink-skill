# Security Policy

## Allowlist

Export only reviewed text guidance, Markdown memory summaries, complete personal skill directories, top-level legacy prompt Markdown, sanitized automation definitions, a curated portable config, and plugin/MCP reinstall intent. External files require a per-item decision.

## Denylist

Reject credentials and authentication artifacts; browser or connector state; sessions, chat history, SQLite databases and WAL/SHM companions; logs and telemetry; caches; generated media and attachments; plugin caches, executables, packages, and system skills; installation or capability IDs; private keys; environment values; and files whose name suggests tokens, cookies, passwords, secrets, or credentials.

## Content rules

Run the scanner before selected sources enter staging and again over the completed staging tree. Scanner findings block export. Reports include only rule ID, relative file, and line number. They must not print matching text.

Detect at least private-key headers, common API/GitHub/AWS tokens, bearer authorization, JWTs, credential assignments with non-placeholder values, and long high-entropy tokens. Exempt generated SHA-256 lines and obvious placeholders.

## Archive rules

Before extraction, reject absolute paths, Windows drive/UNC paths, `..` traversal, NULs, duplicate normalized paths, and ZIP entries marked as symbolic links. Extract into a new temporary directory, validate hashes, then operate from that directory.

## Restore rules

Dry-run is mandatory. Apply mode creates a backup manifest before each first write. Existing different content follows the explicit conflict policy; `keep` is the default. Integration credentials are always reacquired on the target computer.
