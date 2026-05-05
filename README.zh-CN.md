# Builders Don't Cry

**Cry less. Ship more.**

[![smoke](https://github.com/0xmariowu/builders-dont-cry/actions/workflows/smoke.yml/badge.svg)](https://github.com/0xmariowu/builders-dont-cry/actions/workflows/smoke.yml)
[![release](https://img.shields.io/github/v/release/0xmariowu/builders-dont-cry)](https://github.com/0xmariowu/builders-dont-cry/releases/latest)
[![license](https://img.shields.io/github/license/0xmariowu/builders-dont-cry)](LICENSE)

把 AI 写出来的代码，变成真的能发布的产品。

Builders Don't Cry（BDC）是一套给独立 AI Builder 用的 agent harness（AI 工作护栏和执行系统）。它不是一堆提示词，也不是某个人的 dotfiles。它把“和 AI 聊需求”之后的研发过程，变成一条有计划、有证据、能接续、能发布的流程。

你负责意图、判断和验收。AI 负责实现、测试、修复和推进。BDC 负责让 AI 的工作不跑偏，不空口说完成，不把小问题改成大重构。

[English](README.md) · [Release](https://github.com/0xmariowu/builders-dont-cry/releases/tag/v0.1.0) · [安装](#安装) · [下载包](#下载包) · [流程图](#流程图) · [每步用哪些 Skills](#每步用哪些-skills) · [核心命令](#核心命令) · [目录结构](#目录结构) · [Claude/Codex/Cursor](#claudecodexcursor)

## 为什么需要 BDC

- AI 写得很快，但容易跑偏。
- 用户不看代码，所以不知道 AI 到底做对没有。
- AI 经常说完成了，但其实没测、没证据。
- 一换 session，上下文就断。
- PR、CI、review、异步状态没人盯。
- 小 bug 修成大重构。
- 计划执行到一半，AI 开始重新发明架构。
- 真的要 ship 时，心里没底。

BDC 解决的是 “AI 会写代码” 之后的问题。

## BDC 给你什么

1. **从想法走到发布**
   你描述需求，确认计划，看证据，决定是否发布。

2. **让 AI 自主，但不失控**
   AI 可以自己实现、测试、修复、继续推进。但它不能偷偷改范围、换架构、跳过验证。

3. **把相信 AI 变成有证据地相信 AI**
   BDC 不接受 “looks good”。每一步都要有命令、结果、证据、风险和下一步。

4. **防止最危险的失败：看起来完成了，其实错了**
   BDC 用 plan lint、step packet、scope check、verify gate、ship gate 去挡这种隐性失败。

5. **跨 session 继续做**
   handoff、pickup、startup resume 会保存和加载明确选中的上下文。明天继续时，不需要你重新解释一遍。

6. **覆盖真实产品链路**
   PR watch、CI、review、post-merge check、auto-remediation gate、ship gate 都在流程里。

## 流程图

```text
       SHAPE          PLAN          BUILD         PROVE         WATCH         SHIP        RESUME
     ┌──────┐      ┌──────┐      ┌──────┐      ┌──────┐      ┌──────┐      ┌──────┐    ┌──────┐
     │ Idea │ ───▶ │ Plan │ ───▶ │ Exec │ ───▶ │Verify│ ───▶ │  PR  │ ───▶ │ Ship │ ─▶│Pickup│
     │      │      │      │      │Loop  │      │Gate  │      │Watch │      │Gate  │    │      │
     └──────┘      └──────┘      └──────┘      └──────┘      └──────┘      └──────┘    └──────┘
      idea          plan          execute       verify        watch-pr       ship       handoff
                                 autoloop                                              pickup
```

| 阶段 | Builder 做什么 | AI 做什么 | BDC 卡什么 |
|---|---|---|---|
| idea | 说清楚想要什么 | 把模糊想法整理成方向 | 不提前写代码 |
| plan | 确认计划 | 拆成原子步骤 | plan lint、验证命令、停止条件 |
| execute/autoloop | 不盯每一步 | 实现、测试、修复、继续 | step packet、证据、范围检查 |
| verify | 看证据和风险 | 独立 review 已完成工作 | 只读 review、`Verified HEAD` |
| watch-pr | 等异步状态 | 盯 PR、CI、review、merge 后状态 | 事件面板、action tag |
| ship | 做最终决定 | 总结是否可发布 | GO/NO-GO、回滚、隐私检查 |
| handoff/pickup | 下次继续 | 加载明确选择的上下文 | 不自动加载私有状态 |

## 安装

当前稳定版：[v0.1.0](https://github.com/0xmariowu/builders-dont-cry/releases/tag/v0.1.0)。

前置依赖：`git`、`bash`、`python3`、`jq`。GitHub 相关能力还需要 `gh`。

```bash
git clone --branch v0.1.0 --depth 1 https://github.com/0xmariowu/builders-dont-cry ~/.bdc
~/.bdc/install.sh --target auto --scope project --dry-run
~/.bdc/install.sh --target auto --scope project
```

然后在你的项目里运行：

```bash
./.bdc/bin/bdc doctor
```

默认是 project scope（只装到当前项目）。它会创建 `.bdc/` 本地运行目录、host projection（给 Claude Code、Codex、Cursor 的规则文件），以及项目级 skills / commands / agents，不会默认创建全局 `bdc` 命令。

如果你用 Claude Code，安装器也会把 BDC 的项目级 hooks 写入 `.claude/settings.json`。只想安装 CLI 和规则文件时，可以加 `--no-claude-hooks`。

## 下载包

你可以直接 `git clone` 安装，也可以从 release 下载对应 host 的包：

| 包 | 适合谁 | 下载 |
|---|---|---|
| Claude Code | 需要 Claude Code plugin、commands、skills、agents、hooks、`CLAUDE.md` | [builders-dont-cry-v0.1.0-claude-code.tar.gz](https://github.com/0xmariowu/builders-dont-cry/releases/download/v0.1.0/builders-dont-cry-v0.1.0-claude-code.tar.gz) |
| Codex | 需要 Codex skills、projected agents、`AGENTS.md` 和 CLI gates | [builders-dont-cry-v0.1.0-codex.tar.gz](https://github.com/0xmariowu/builders-dont-cry/releases/download/v0.1.0/builders-dont-cry-v0.1.0-codex.tar.gz) |
| Cursor | 需要 Cursor rules，并复用 BDC CLI gates | [builders-dont-cry-v0.1.0-cursor.tar.gz](https://github.com/0xmariowu/builders-dont-cry/releases/download/v0.1.0/builders-dont-cry-v0.1.0-cursor.tar.gz) |
| Project runtime | 只需要项目级 runtime 包 | [builders-dont-cry-v0.1.0-project.tar.gz](https://github.com/0xmariowu/builders-dont-cry/releases/download/v0.1.0/builders-dont-cry-v0.1.0-project.tar.gz) |

## 每步用哪些 Skills

BDC 的入口是流程。每个流程背后都有一个 Markdown skill 和一组可执行 gate。

| 阶段 | 入口 | Skills | Runtime gates |
|---|---|---|---|
| 整理想法 | `idea` | [idea](core/skills/idea/SKILL.md), [using-bdc](core/skills/using-bdc/SKILL.md) | `bdc route intent`, `bdc route skill-hint` |
| 制定计划 | `plan` | [plan](core/skills/plan/SKILL.md) | `bdc plan lint`, `bdc plan review`, `bdc plan resolve`, `bdc plan first-principles`, `bdc plan source-check`, `bdc plan interface-check` |
| 执行一步 | `execute` | [execute](core/skills/execute/SKILL.md), [verification-before-completion](core/skills/verification-before-completion/SKILL.md) | `bdc execute`, `bdc step-packet write`, `bdc project-gate`, `bdc scope-check`, `bdc completion-claim` |
| 自主推进 | `autoloop` | [autoloop](core/skills/autoloop/SKILL.md) | `bdc autoloop --plan <plan>` |
| 验证结果 | `verify` | [verify](core/skills/verify/SKILL.md) | `bdc verify --deep`, `bdc verify-personas`, `bdc verify-tags` |
| 盯 PR | `watch-pr` | [watch-pr](core/skills/watch-pr/SKILL.md) | `bdc watch-pr daemon`, `bdc pr-events-flush`, `bdc pr-watch-ensure-daemon`, `bdc pr-watch-backfill` |
| 发布判断 | `ship` | [ship](core/skills/ship/SKILL.md) | `bdc ship`, `bdc approval-marker`, `bdc release-check`, `bdc build-dist` |
| 接续上下文 | `handoff/pickup` | [handoff](core/skills/handoff/SKILL.md), [pickup](core/skills/pickup/SKILL.md) | `bdc handoff write`, `bdc pickup --list --human`, `bdc startup-resume`, `bdc handoff-diff` |
| 健康检查 | `health` | [health](core/skills/health/SKILL.md) | `bdc doctor`, `bdc hook-health`, `bdc projection-check` |

## 核心命令

| 你想做什么 | 命令 | 原则 |
|---|---|---|
| 判断是否该进入 BDC 流程 | `bdc route intent "<prompt>"` | 看意图，不靠关键词 |
| 检查 harness 健康 | `bdc doctor` | 默认不花钱、不调用外部服务 |
| 检查计划 | `bdc plan lint <plan>` | 每一步都要能验证 |
| 执行一个已批准步骤 | `bdc execute --plan <plan> --step <F001.S1>` | 一步一个证据包 |
| 让 AI 有边界地自主推进 | `bdc autoloop --plan <plan>` | 自主，但有失败预算 |
| 独立验证完成结果 | `bdc verify --deep` | 只读 review，不边看边改 |
| 判断能不能发布 | `bdc ship --root <path>` | GO/NO-GO，不靠感觉 |
| 写 session handoff | `bdc handoff write --topic <topic>` | 下次不用从零开始 |
| 选择并恢复 handoff | `bdc pickup --list --human` | 必须显式选择 |
| 盯 PR/CI/review | `bdc watch-pr status` | 异步状态不能没人管 |
| 安装 Claude hooks | `bdc install-claude-hooks --settings .claude/settings.json` | 自动门禁比靠记忆可靠 |
| 安装 PR watch 服务 | `bdc pr-watch-service install --root .` | 后台盯 PR，但必须显式确认 |
| 构建 host 包 | `bdc build-dist` | 一个 core，多 host |
| 公开发布前扫描 | `bdc release-check` | 隐私是发布门禁 |

## Skill 的结构

BDC 的 skill 不是“建议文档”。它是 agent 必须遵守的工作契约。

```text
SKILL.md
├── frontmatter       名字和触发条件
├── Contract          agent 能做什么，不能做什么
├── Required gates    推进前必须过哪些检查
├── Evidence          必须记录哪些证据
├── Stop conditions   什么时候必须停下来
└── Runtime commands  用什么命令证明结果
```

关键点是：BDC 不只告诉 AI 怎么做，也告诉 AI 什么时候不能继续猜。

## Claude/Codex/Cursor

BDC 有一个 shared core，然后投影到不同 agent host。

| Host | 支持方式 | 安装或生成什么 |
|---|---|---|
| Claude Code | full adapter target | `.claude-plugin`、commands、skills、native agents、hooks、`CLAUDE.md` |
| Codex | full adapter target | `.codex-plugin`、projected skills、projected agents、`AGENTS.md`、CLI gates |
| Cursor | rules-first target | `.cursor/rules/bdc.mdc` 加 shared CLI gates |

细节见 [Compatibility](docs/compatibility.md)。

## 目录结构

```text
builders-dont-cry/
├── README.md
├── README.zh-CN.md
├── install.sh / update.sh / uninstall.sh
├── bin/
│   └── bdc                         # shared CLI entrypoint
├── core/
│   ├── kernel.md                    # cross-host behavior contract
│   ├── skills/                      # BDC lifecycle skills
│   │   ├── idea/
│   │   ├── plan/
│   │   ├── execute/
│   │   ├── autoloop/
│   │   ├── verify/
│   │   ├── watch-pr/
│   │   ├── ship/
│   │   ├── handoff/
│   │   ├── pickup/
│   │   ├── health/
│   │   ├── using-bdc/
│   │   └── verification-before-completion/
│   ├── agents/                      # read-only verification personas
│   ├── standards/                   # plan, evidence, routing, safety rules
│   ├── schemas/                     # JSON contracts
│   ├── scripts/                     # executable gates
│   └── templates/
├── adapters/
│   ├── claude-code/
│   ├── codex/
│   └── cursor/
├── runtime/                         # doctor, dispatcher, release checks
├── tests/                           # deterministic local and release gates
│   └── e2b/                         # maintainer-only remote validation
├── docs/
│   ├── brand-story.md
│   ├── builder-workflow.md
│   ├── capability-matrix.md
│   ├── compatibility.md
│   └── privacy-release-gate.md
└── .github/workflows/smoke.yml
```

## 当前状态

已发布版本：[v0.1.0](https://github.com/0xmariowu/builders-dont-cry/releases/tag/v0.1.0)。

BDC 已经覆盖公开版保留能力集，当前包含 12 个 retained skills：

- native verification agents
- persona contracts
- Claude Code hook install
- plan lint
- step packet
- bounded autoloop
- execute evidence
- scope check
- deep verify fan-out
- ship freshness gate
- handoff / pickup / startup resume
- PR watch automation
- safety gates
- release checks
- Claude Code / Codex / Cursor host projection

`v0.1.0` 发布证据：

- GitHub Actions smoke：[通过](https://github.com/0xmariowu/builders-dont-cry/actions/runs/25355011300)
- e2b remote validation：通过
- final commit：`bf6191f011ab0ce197a875b4d024433278ce253e`

维护者 release gates：

```bash
bash tests/smoke.sh
bash tests/parity-matrix.sh --no-missing --no-partial
bash tests/release-artifact-scan.sh
bash tests/e2b/run-all.sh --offline
```

维护者可以设置 `E2B_API_KEY` 后跑真实远端验证：

```bash
bash tests/e2b/run-all.sh
```

## 更多文档

- [Brand Story](docs/brand-story.md)
- [Builder Workflow](docs/builder-workflow.md)
- [Capability Matrix](docs/capability-matrix.md)
- [Compatibility](docs/compatibility.md)
- [Release Definition](docs/release-definition.md)
