# Vink Skills

**中文** · [English](./README_EN.md)

Vink Skills 是一个持续维护的个人 Codex Skill 集合，主要用于内容创作、视觉表达、社媒运营、文档制作和自动化工作流。

每个 Skill 都放在独立的 `vk-*` 子文件夹中。点击 Skill 名称可以查看完整说明、工作流和配套资源。

## Skill 目录

### 内容写作

| Skill | 说明 |
| --- | --- |
| [`vk-human-writing`](./vk-human-writing/) | 将主题、笔记、资料、真实经历或草稿写成或改写为有具体作者、真实处境、细节支撑和明确判断的中文长文；支持 AI 写作痕迹诊断与可发布的 GFM Markdown 排版，并明确禁止编造经历、数据、对话和结果。 |

### 图像与视觉创作

| Skill | 说明 |
| --- | --- |
| [`vk-illustration`](./vk-illustration/) | 为中文文章、X/Twitter 长文、博客、知识库和技术说明设计或生成多彩白色小幽灵手绘配图、知识图解与首图；支持配图规划、shot list、流程图、观点隐喻、角色一致性和成图检查。 |

### 系统迁移与自动化

| Skill | 说明 |
| --- | --- |
| [`vk-memory-move`](./vk-memory-move/) | 在 Windows 与 macOS 之间安全清点、导出、迁移、恢复、验证或回滚 Codex 个性化配置；覆盖规则、经审阅的 Markdown 记忆、个人 Skill、旧提示词、可移植偏好及插件、MCP、自动化重装意图，并明确排除凭据、会话、数据库、缓存与机器二进制。 |

## 使用方式

在 Codex 中使用 Skill 名称显式调用：

```text
$vk-human-writing
```

也可以直接描述任务；当请求与 Skill 的适用范围匹配时，Codex 会自动选择对应 Skill。

## 仓库约定

- 所有 Skill 的正式名称和目录名统一使用 `vk-` 前缀。
- 名称只使用小写字母、数字和连字符。
- 每个 Skill 单独占用仓库根目录下的一个子文件夹，不与其他 Skill 混放文件。
- 目录名必须与 `SKILL.md` frontmatter 中的 `name` 完全一致。
- README 只收录仓库中已经完成并通过验证的 Skill。
- 每次新增或更新 Skill 并准备上传时，必须同步更新中文和英文 README。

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
