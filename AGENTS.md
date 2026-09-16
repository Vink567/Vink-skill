# Vink Skills Directory Instructions

## Repository purpose

Use this repository as the public directory for Vink's Codex Skills. Keep concise descriptions and destination links here; maintain each migrated or newly published Skill in its own standalone repository.

## Standalone Skill repositories

- Prefix every Skill name with `vk-` and use lowercase letters, digits, and hyphens only.
- Keep the full Skill name under 64 characters.
- Follow the installed `skill-creator` instructions when creating or updating a Skill.
- Keep the standalone repository directly installable as a Skill: place `SKILL.md` at its root, limit frontmatter to `name` and `description`, and include aligned `agents/openai.yaml` metadata.
- Validate every completed Skill with `quick_validate.py` before publishing or updating its catalog entry.
- Do not copy a standalone Skill's source, references, assets, or personal voice cards into this directory repository.

## Migration rule

- Existing bundled Skill folders are temporary legacy entries. Keep them unchanged until an explicit standalone destination repository exists.
- Once a Skill has been published and verified in its standalone repository, remove its bundled folder from this repository in the same change that updates the catalog link.
- Do not create new bundled Skill folders in this repository.

## Invocation convention

- Treat `$vk-<skill-name>` as the native Codex invocation form.
- A short form such as `/human` is a product-level alias, not a native `SKILL.md` field. Do not claim that it works unless an explicit command or plugin mapping has been implemented and verified.

## README catalog maintenance

- Use `README.md` as the Chinese catalog and `README_EN.md` as the matching English catalog.
- Organize Skills by functional category with a two-column `Skill` and description table.
- Link migrated Skills to their standalone GitHub repositories. Link a legacy bundled Skill to its current local folder only until a verified standalone destination exists.
- Keep the Skill set, category structure, links, and meaning aligned across both language versions.
- Summarize each Skill's actual validated function in one concise entry. Do not copy installation guides, personal configuration, or full Skill documentation into the catalog.
- Verify every external destination and local link before delivery, commit, or push.

## GitHub pull requests

- Write every GitHub pull request title and body in Chinese.
- Keep code identifiers, file paths, command names, branch names, and other technical literals unchanged when translating would reduce accuracy.

## GitHub pull requests

- Write every GitHub pull request title and body in Chinese.
- Keep code identifiers, file paths, command names, branch names, and other technical literals unchanged when translating would reduce accuracy.

## Repository safety

- Never commit secrets, tokens, credentials, `.env` files, personal voice cards, caches, virtual environments, generated build output, or dependency directories.
- Review `git status` and ignored files before every commit or push.
