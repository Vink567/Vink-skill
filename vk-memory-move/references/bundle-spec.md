# Bundle Format 1.0

## Required layout

```text
codex-personalization-bundle/
├── manifest.json
├── RESTORE_PROMPT.md
├── SHA256SUMS
├── MIGRATION_REPORT.md
├── payload/
│   ├── instructions/
│   ├── memory/
│   ├── skills/
│   ├── prompts/
│   ├── external/
│   └── integrations/
└── bootstrap/
    ├── common.sh
    ├── restore.ps1
    ├── restore.sh
    ├── rollback.ps1
    └── rollback.sh
```

`manifest.json` uses UTF-8 JSON and contains: `formatVersion`, `createdAt`, `sourcePlatform`, `pathVariables`, `assets`, `externalReferences`, `integrations`, `warnings`, and `generator`. Source usernames and unresolved absolute paths are forbidden.

`SHA256SUMS` contains every regular file except itself. Paths use `/`, are relative to the bundle root, and must not start with `/`, a drive letter, or `..`.

## Logical destinations

| Category | Bundle source | Target |
|---|---|---|
| Global instructions | `payload/instructions/AGENTS.md` | `${CODEX_HOME}/AGENTS.md` |
| Portable memory | `payload/memory/` | `${HOME}/.codex-personalization/memory/` |
| Personal skills | `payload/skills/<name>/` | `${CODEX_HOME}/skills/<name>/` by default, or an explicit detected skill root |
| Legacy prompts | `payload/prompts/*.md` | `${CODEX_HOME}/prompts/` |
| Portable config | `payload/integrations/portable-config.toml` | merged into `${CODEX_HOME}/config.toml` |
| Integration intent | `payload/integrations/` | `${HOME}/.codex-personalization/integrations/` |
| Included external items | `payload/external/<id>/` | user-selected target only |

## Conflict policies

- `keep`: preserve an existing different target and report a conflict.
- `merge`: append an idempotent marked block for `AGENTS.md`; add missing portable config keys; otherwise behave like `keep`.
- `replace`: replace only after backing up the existing target.

Identical content is always a no-op. Reapplying a bundle must not duplicate instruction markers or portable memory references.

## Compatibility

Readers accept the same major version. Unknown fields are ignored. Unknown categories are reported and skipped. A reader must reject a newer major version instead of guessing.

The restore script resolves `CODEX_HOME` on the target and defaults the personal skill destination to `${CODEX_HOME}/skills`. Use `-SkillsRoot`/`--skills-root` only when the target Codex installation exposes a different user skill directory.
