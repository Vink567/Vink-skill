# Vink Skills Repository Instructions

## Repository purpose

Use this repository exclusively to create, maintain, validate, and version Vink's personal Codex Skills.

## Naming rules

- Prefix every Skill name with `vk-`.
- Use lowercase letters, digits, and hyphens only.
- Keep the full Skill name under 64 characters.
- Make the Skill folder name exactly match the `name` field in `SKILL.md`.
- Example: `vk-human-writing`.

## Directory isolation

- Store every Skill in its own direct child folder under the repository root.
- Name that child folder after the Skill, for example `./vk-human-writing/`.
- Keep all files that belong to a Skill inside its own folder, including `SKILL.md`, `agents`, `scripts`, `references`, and `assets`.
- Never mix files from different Skills in one folder or share a resource directory between Skills.
- Reserve the repository root for repository-wide files such as `AGENTS.md`, `README.md`, and `.gitignore`; never place an individual Skill's `SKILL.md` at the root.

## Creation rules

- Follow the installed `skill-creator` instructions when creating or updating a Skill.
- Initialize new Skills with the official `init_skill.py` scaffolding script and pass the repository root as `--path`, so the script creates one dedicated child folder.
- Keep `SKILL.md` concise and use imperative instructions.
- Limit YAML frontmatter to `name` and `description`.
- Add `agents/openai.yaml` and keep its UI metadata aligned with `SKILL.md`.
- Create `scripts`, `references`, and `assets` only when the Skill actually needs them.
- Validate every completed Skill with `quick_validate.py` before delivery.

## Invocation convention

- Treat `$vk-<skill-name>` as the native Codex invocation form.
- A short form such as `/human` is a product-level alias, not a native `SKILL.md` field. Do not claim that it works unless an explicit command or plugin mapping has been implemented and verified.

## README catalog maintenance

- Use `README.md` as the Chinese catalog and `README_EN.md` as the matching English catalog.
- Organize Skills by functional category, following a heading with a two-column `Skill` and description table.
- Link every Skill name to its direct child folder and summarize its actual function in one concise entry based on its validated `SKILL.md`.
- Keep the Skill set, category structure, links, and meaning aligned across both language versions.
- List only completed, validated Skills that exist in this repository; never advertise unfinished or external-only Skills.
- Whenever a Skill is created or materially updated, update both README files in the same change before committing or pushing it.
- Add a new category only when needed, and place each Skill in the single category that best represents its primary function.
- Verify every README Skill link before delivery, commit, or push.

## GitHub pull requests

- Write every GitHub pull request title and body in Chinese.
- Keep code identifiers, file paths, command names, branch names, and other technical literals unchanged when translating would reduce accuracy.

## Repository safety

- Never commit secrets, tokens, credentials, `.env` files, caches, virtual environments, generated build output, or dependency directories.
- Review `git status` and ignored files before every commit or push.
