# Vink Skills

[中文](./README.md) · **English**

Vink Skills is a growing collection of personal Codex Skills for content creation, visual communication, social media operations, document production, and automated workflows.

Each Skill lives in its own `vk-*` subfolder. Select a Skill name to view its complete instructions, workflow, and bundled resources.

## Skill Catalog

### Writing & Editing

| Skill | Description |
| --- | --- |
| [`vk-human-writing`](./vk-human-writing/) | New writing and deep rewrites gather real material, confirm an author thought draft, then write and silently de-AI-review the article. Supports a local custom voice card; the public repository includes no personal voice card. |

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

## Customize Your Voice Card

The public repository provides the voice-card method only. It does not bundle Vink's or anyone else's personal voice card. Create your own card locally:

1. Prepare 3–5 unpolished chat messages, notes, or voice transcripts, then add several articles you wrote. Remove private details such as occupation, income, location, contact information, accounts, family information, and unpublished experiences.
2. Read the interview dimensions and template in [`voice-card.md`](./vk-human-writing/references/voice-card.md), or ask Codex to extract the card from your samples.
3. Save the final card as `references/active-voice-card.md` inside the installed Skill. A common path is `$CODEX_HOME/skills/vk-human-writing/references/active-voice-card.md`; without `CODEX_HOME`, it is usually `~/.codex/skills/vk-human-writing/references/active-voice-card.md`.
4. When new writing has no stable original voice, the Skill automatically loads this local card. A draft with a clear original voice still takes priority.

You can use this prompt directly:

```text
Use $vk-human-writing to create an author voice card from my chat messages, notes, and article samples.
First check whether my public writing and everyday conversation use different modes. If the material is insufficient, ask me 30–50 concrete questions.
Extract observable expression habits only. Do not record occupation, income, location, contact information, accounts, family information, or unpublished experiences.
Follow the template in references/voice-card.md and save the result as references/active-voice-card.md inside my installed vk-human-writing Skill.
```

Both `active-voice-card.md` and `vink-voice-card.md` are excluded by the repository `.gitignore`. When sharing the Skill publicly, commit the generic method only—not your personal card.

## Repository Conventions

- Prefix every Skill name and folder with `vk-`.
- Use lowercase letters, digits, and hyphens only.
- Store every Skill in its own direct child folder under the repository root.
- Make the folder name exactly match the `name` field in `SKILL.md`.
- List only completed and validated Skills that are present in this repository.
- Whenever a Skill is added or updated for upload, update both the Chinese and English READMEs in the same change.
- Keep personal voice cards local; do not commit them to the public repository.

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
