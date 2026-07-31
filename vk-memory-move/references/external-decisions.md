# External Reference Decisions

The inventory command writes `external-candidates.tsv` with these UTF-8, tab-separated columns:

```text
id	action	path	referenced_by	type	size_bytes	risk
EXTERNAL_1	decide	<absolute path>	<logical referring file>	file	1234	medium
```

Copy it to `external-decisions.tsv` and change only `action` to one of:

- `include`: copy the item into the bundle after scanning.
- `map-only`: replace the source path with `${EXTERNAL_n}` but do not copy it.
- `skip`: do not copy it; the report records the missing dependency.

Every candidate must have a final action before export. Never change the `id` or `path`.

For a one-request safe export, use `-AutoSkipExternal` on Windows or `--auto-skip-external` on macOS. The exporter writes `external-decisions.auto.tsv` with every candidate set to `skip`, so no Codex-directory-external file enters the bundle without explicit user authorization.

For restore, create `external-map.tsv`:

```text
id	target
EXTERNAL_1	/Users/me/Documents/MyProfile.md
```

On Windows the target may be a drive path. A target is required for both `include` and `map-only` references before dependent paths can be rewritten.
