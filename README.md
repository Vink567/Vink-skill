# Vink Skills

**中文** · [English](./README_EN.md)

Vink Skills 是一个持续维护的个人 Codex Skill 集合，主要用于内容创作、视觉表达、社媒运营、文档制作和自动化工作流。

每个 Skill 都放在独立的 `vk-*` 子文件夹中。点击 Skill 名称可以查看完整说明、工作流和配套资源。

## Skill 目录

### 内容写作

| Skill | 说明 |
| --- | --- |
| [`vk-human-writing`](./vk-human-writing/) | 新写作与深度改写先补充真实素材、确认作者思考稿，再生成正文并静默完成去 AI 化审稿；支持本地自定义声音卡，公开仓库不包含任何个人声音卡。 |
| [`vk-titles`](./vk-titles/) | 从 AI 文章、节选或笔记提纯观点，默认给出 6 个大标题并按明确标准推荐 1 个，校验其与递进段落标题的一致性；正文保留原序，零散笔记标为结构草案，逻辑断裂单列建议。 |
| [`vk-x-format`](./vk-x-format/) | 按 A–F 场景导航，自动选格式或无损转为单条推文、推文串、X Article；支持仅生成 Article 外层推文或仅做发布检查。 |

### 视频创作

| Skill | 说明 |
| --- | --- |
| [`vk-video-blueprint`](https://github.com/Vink567/video-blueprint) | 根据主题、目标受众、平台和时长生成完整视频制作蓝图，包含结构化脚本、自然口播、分镜、素材清单、剪辑建议和 Remotion JSON 草案。 |

### 系统迁移与自动化

| Skill | 说明 |
| --- | --- |
| [`vk-memory-move`](./vk-memory-move/) | 在 Windows 与 macOS 之间安全清点、导出、迁移、恢复、验证或回滚 Codex 个性化配置；覆盖规则、经审阅的 Markdown 记忆、个人 Skill、旧提示词、可移植偏好及插件、MCP、自动化重装意图，并明确排除凭据、会话、数据库、缓存与机器二进制。 |

### 图像与视觉创作

| Skill | 说明 |
| --- | --- |
| [`vk-illustration`](./vk-illustration/) | 为中文文章、X/Twitter 长文、博客、知识库和技术说明设计或生成多彩小V手绘正文配图、知识图解与首图；支持配图规划、shot list、流程图、观点隐喻、角色一致性和成图检查。 |

## 使用方式

在 Codex 中使用 Skill 名称显式调用：

```text
$vk-human-writing
```

也可以直接描述任务；当请求与 Skill 的适用范围匹配时，Codex 会自动选择对应 Skill。

## 自定义自己的声音卡

公开仓库只提供声音卡制作方法，不内置 Vink 或其他人的个人声音卡。每位用户可以在本地创建自己的卡：

1. 准备 3 至 5 段未经润色的聊天、笔记或口述转写，再补充几篇自己写的正式文章。不要放入职业、收入、所在地、联系方式、账号、家庭和未公开经历等隐私。
2. 阅读 [`voice-card.md`](./vk-human-writing/references/voice-card.md) 中的访谈维度和模板，或者直接让 Codex 根据材料提炼。
3. 将最终声音卡保存到已安装 Skill 的 `references/active-voice-card.md`。常见位置是 `$CODEX_HOME/skills/vk-human-writing/references/active-voice-card.md`；未设置 `CODEX_HOME` 时通常位于 `~/.codex/skills/vk-human-writing/references/active-voice-card.md`。
4. 新写作没有稳定原作者声音时，Skill 会自动读取这张本地卡；已有草稿有清楚声音时仍然优先保留原作者。

可以直接使用下面这段提示词：

```text
使用 $vk-human-writing，根据我提供的聊天、笔记和文章样本制作作者声音卡。
先分析公开文章与日常对话是否存在不同状态；素材不足时再向我询问 30 至 50 个具体问题。
只提炼可观察的表达习惯，不记录职业、收入、所在地、联系方式、账号、家庭和未公开经历。
按照 references/voice-card.md 的模板整理，并保存为已安装 vk-human-writing Skill 目录下的 references/active-voice-card.md。
```

`active-voice-card.md` 和 `vink-voice-card.md` 已被仓库 `.gitignore` 排除。公开分享 Skill 时只提交通用方法，不要提交自己的声音卡。

## 仓库约定

- 所有 Skill 的正式名称和目录名统一使用 `vk-` 前缀。
- 名称只使用小写字母、数字和连字符。
- 每个 Skill 单独占用仓库根目录下的一个子文件夹，不与其他 Skill 混放文件。
- 目录名必须与 `SKILL.md` frontmatter 中的 `name` 完全一致。
- README 只收录仓库中已经完成并通过验证的 Skill。
- 每次新增或更新 Skill 并准备上传时，必须同步更新中文和英文 README。
- 个人声音卡只保存在本地，不提交到公开仓库。

## 目录结构

```text
vink-skills/
├── vk-skill-name/
│   ├── SKILL.md
│   ├── agents/
│   │   └── openai.yaml
│   ├── scripts/       # 按需
│   ├── references/    # 按需
│   └── assets/        # 按需
├── AGENTS.md
├── README.md
├── README_EN.md
└── .gitignore
```

仓库根目录只存放全局规则和配置；每个 Skill 子文件夹只保留该 Skill 运行所需的内容。
