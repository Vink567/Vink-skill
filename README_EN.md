# Vink Skills

[中文](./README.md) · **English**

Vink Skills is a growing collection of personal Codex Skills for content creation, visual communication, social media operations, document production, and automated workflows.

Each Skill lives in its own `vk-*` subfolder. Select a Skill name to view its complete instructions, workflow, and bundled resources.

## Skill Catalog

### Writing & Editing

| Skill | Description |
| --- | --- |
| [`vk-human-writing`](./vk-human-writing/) | Writes or rewrites Chinese long-form content from topics, notes, source material, real experiences, or drafts with a concrete author, grounded context, supporting detail, and clear judgment. Also diagnoses AI-writing signals and produces publication-ready GFM Markdown without inventing experiences, data, dialogue, or outcomes. |

### Illustration & Visual Communication

| Skill | Description |
| --- | --- |
| [`vk-illustration`](./vk-illustration/) | Plans or generates colorful, hand-drawn white-ghost illustrations, knowledge diagrams, and hero images for Chinese articles, X/Twitter long-form posts, blogs, knowledge bases, and technical explainers. Supports shot lists, process diagrams, visual metaphors, character consistency, and output QA. |

### System Migration & Automation

| Skill | Description |
| --- | --- |
| [`vk-memory-move`](./vk-memory-move/) | Safely inventories, exports, transfers, restores, verifies, or rolls back portable Codex personalization across Windows and macOS, including rules, reviewed Markdown memories, personal Skills, legacy prompts, portable preferences, and plugin, MCP, or automation reinstall intent while excluding credentials, sessions, databases, caches, and machine binaries. |

## Usage

Invoke a Skill explicitly by name in Codex:

```text
$vk-human-writing
```

You can also describe the task directly. Codex may select the matching Skill automatically when the request fits its scope.

## Repository Conventions

- Prefix every Skill name and folder with `vk-`.
- Use lowercase letters, digits, and hyphens only.
- Store every Skill in its own direct child folder under the repository root.
- Make the folder name exactly match the `name` field in `SKILL.md`.
- List only completed and validated Skills that are present in this repository.
- Whenever a Skill is added or updated for upload, update both the Chinese and English READMEs in the same change.

## Repository Structure

```text
vink-skills/
├── vk-skill-name/
│   ├── SKILL.md
│   ├── agents/
│   │   └── openai.yaml
│   ├── scripts/       # optional
│   ├── references/    # optional
│   └── assets/        # optional
├── AGENTS.md
├── README.md
├── README_EN.md
└── .gitignore
```

The repository root is reserved for shared rules and configuration. Each Skill folder contains only the files required by that Skill.
