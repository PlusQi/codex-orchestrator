[English](README.md) | 简体中文

# Codex Orchestrator (`codex-orchestrator`)

<p>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MITNC--1.0-red.svg" alt="License: MITNC-1.0" height="20" /></a>
  <img src="https://img.shields.io/badge/version-0.1.1-10b981?style=flat" alt="Version 0.1.1" height="20" />
  <img src="https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-6366f1?style=flat" alt="Platform" height="20" />
  <img src="https://img.shields.io/badge/shell-pwsh%20%7C%20bash-0ea5e9?style=flat" alt="Shell" height="20" />
</p>

基于 **「薄领导 + 重执行（Thin Leader / Fat Worker）」** 理念的本地 Antigravity 协作插件：通过 **上下文防火墙（Context Firewall）** 将高上下文消耗的工程执行任务委派给本地 OpenAI Codex CLI，让 Antigravity 主对话始终保持干净、敏捷与高信噪比。

---

## 快速开始：直接复制提示词给 Antigravity

不想手动敲命令？直接复制下面的提示词发送给 **Antigravity** 即可完成安装与首次体验：

### 1. 一键安装提示词

```text
请帮我安装并自检 Antigravity 插件 codex-orchestrator（仓库地址：https://github.com/PlusQi/codex-orchestrator）：
1. 先检查本机是否已安装 git、codex（运行 codex --version）以及对应平台的脚本运行时（Windows 检查 pwsh 7+，macOS/Linux 检查 bash）。
2. 将仓库克隆到 Antigravity 插件目录（Windows 为 "$env:USERPROFILE\.gemini\config\plugins\codex-orchestrator"，macOS/Linux 为 "~/.gemini/config/plugins/codex-orchestrator"）；如果目标目录已存在，先询问我是否覆盖后再执行。
3. 安装完成后，如果本机有 pwsh，运行插件目录内的离线自检脚本 tests/test-run-codex.ps1；在 macOS/Linux 上可额外执行 bash -n 校验 skills/codex-worker/scripts/run-codex.sh 和 scripts/install.sh。
4. 最后告诉我如何在 Antigravity 的 Customizations / Plugins 页面启用 Codex Orchestrator，并提醒我确认 Codex CLI 登录态或本地网关（如 ~/.codex/config.toml）配置是否就绪。
```

### 2. 启用后直接可用的开箱提示词

在 Antigravity 中启用 **Codex Orchestrator** 后，在新会话中发送任意一条即可开始使用：

- **开启整场协作并摸底当前仓库**：
```text
开启 Codex 模式：先让 Codex 帮我摸清当前项目的核心架构、关键入口与模块职责，并用简洁人话给我一份总结。
```

- **开启整场协作并实现需求**：
```text
开启 Codex 模式：我要实现 <描述你的需求>，请先和我对齐关键方案，再拆成工单交给 Codex 实现并自测后汇报。
```

- **单次点名做跨模型 Code Review（不开启整场模式）**：
```text
让 Codex 帮我对当前未提交的改动做一次跨模型 Code Review，重点检查逻辑缺陷、边界条件与潜在回归风险。
```

- **随时结束当前会话的 Codex 协作**：
```text
关闭 Codex 模式
```

---

## 为什么采用「薄领导 + 重执行」与上下文防火墙？

在复杂工程任务中——跨几十个文件摸底架构、反复执行编译测试排错循环、逐行审阅大型 Diff——主对话很容易被冗长的终端输出、JSONL 事件流和中间试错过程填满。主上下文一旦臃肿，意图理解与多轮决策质量就会明显下降。

**Codex Orchestrator** 将「编排决策」与「重型执行」彻底解耦：

- **Antigravity（薄领导 / 沟通桥梁）**：负责理解用户意图、澄清关键决策、将需求编译为无歧义的结构化工单、抽检关键产出，并用简洁人话汇报结果。
- **Codex CLI（重型执行引擎）**：承接跨多文件代码调研、跨模型 Code Review、复杂功能实现与重构、编译测试循环排错、批量命令执行以及 Windows 原生桌面 Computer Use。
- **`run-codex.ps1` / `run-codex.sh`（上下文防火墙）**：通过 UTF-8 标准输入投递工单，将原始 JSONL 事件流与 `stderr` 终端日志隔离落盘到主对话之外，提取用于续传的 `session_id`，并仅向 Antigravity 返回精简的结构化摘要。

```mermaid
flowchart LR
    U["用户"] <-->|"需求澄清与简洁汇报"| A["Antigravity (Thin Leader)"]
    A <-->|"结构化工单与精简摘要 + session_id"| F["run-codex.ps1 / run-codex.sh (Context Firewall)"]
    F <-->|"UTF-8 Stdin / JSONL 事件流"| C["Codex CLI (Fat Worker)"]
    F -->|"隔离写入 Prompt、JSONL、stderr 与 Summary"| L["独立运行日志 (Temp / OutputDir)"]
```

---

## 案例截图

### 1. Antigravity + Codex 实时协作实拍（`开启 Codex 模式`）

在干净的 Antigravity 会话中启用 `codex-orchestrator` 后，Antigravity 自动生成任务单、通过上下文防火墙派发 Codex 只读巡检，并将精简结果回传至主对话。

![Antigravity + Codex 实时协作实拍](docs/images/demo-antigravity-codex.png)

### 2. 离线 Mock 自检套件（7/7 全部通过）

在 Windows PowerShell 7 终端中真实运行 `pwsh -NoProfile -File tests/test-run-codex.ps1`，无需任何真实 LLM API 调用即可完成 7 组离线测试，覆盖参数拼装、`computer-use` 模式、会话续传、UTF-8 中文输入与截断、错误诊断、`install.ps1` 保护及跨平台脚本语法校验。

![离线 Mock 自检套件输出](docs/images/demo-offline-tests.png)

---

## 会话级开关协议（默认关闭，按需开启）

为了避免普通对话被意外自主派活给 Codex，本插件采用**严格的会话级 Opt-in 控制**（任何新会话默认关闭）：

| 控制方式 | 用法示例 | 生效范围 |
| :--- | :--- | :--- |
| **开启整场协作** | 在某会话中说：`开启 Codex 模式` / `进入 Codex 协作模式` / `enable Codex mode`（或手动调用 `/codex-worker` 并注明持续开启） | 仅在当前会话持续生效，其它会话不受影响 |
| **中途关闭协作** | 在当前会话说：`关闭 Codex 模式` / `退出 Codex 模式` / `disable Codex mode` | 立即停止自主派活，恢复为 Antigravity 单独处理 |
| **单次临时点名** | 未开启整场模式时，直接说：`让 Codex 帮我 Review 一下改动` / `ask Codex to review my changes`（或仅附带单次任务手动调用 `/codex-worker`） | 仅当前这一轮调用 Codex 处理对应任务，不开启后续自主派活 |

> **路由边界**：即使已开启 Codex 模式，1–2 步可完成的轻量查询、纯方案讨论，以及 Antigravity 原生专属能力（如 `lark-*`、`gdrive`、内置 `browser` 子 Agent、图像生成）仍由 Antigravity 直接完成。

### 实战提示：手动调用 Skill 与多轮会话粘性

- **常见现象与原因**：
  1. 手动调用 `/codex-worker` 时如果只给了具体任务而未明确声明“开启整场协作”，模型通常会将其视为**单次点名**，下一轮自动回到默认关闭态。
  2. 即使已开启整场模式，由于“默认关闭”的保守前提以及模型偏好直接调用内置读写工具，在多轮对话的后几轮中，Antigravity / Gemini 有时仍会出现注意力漂移，不太主动继续派活给 Codex。
- **推荐做法**：
  1. 启动整场协作时明确使用口令（如 `开启 Codex 模式`），或在手动调用 `/codex-worker` 时一并注明“本会话持续开启 Codex 协作”。
  2. [rules/AGENTS.md](rules/AGENTS.md) 已加入**会话粘性约束**（开启后默认优先派单并在回复中保留 `[Codex Mode]` / `session_id` 状态锚点），可显著降低多轮漂移概率。
  3. 若发现后续轮次模型又开始自己处理重型改动或长链路排查，只需补一句 `继续交给 Codex` / `用上次的 session_id 续传给 Codex`，或再次手动调用 `/codex-worker` 重新拉起即可。

---

## 目录结构

```text
codex-orchestrator/
├── plugin.json                              # Antigravity 插件清单
├── README.md                                # 英文主文档
├── README.zh-CN.md                          # 简体中文完整说明
├── LICENSE                                  # MITNC-1.0 许可证
├── CONTRIBUTING.md                          # 贡献与本地开发指南
├── docs/
│   └── images/
│       ├── demo-antigravity-codex.png       # 案例截图：Antigravity + Codex 实时协作实拍
│       └── demo-offline-tests.png           # 案例截图：离线 Mock 测试套件运行结果
├── rules/
│   └── AGENTS.md                            # 会话级开关协议与路由规范
├── skills/
│   └── codex-worker/
│       ├── SKILL.md                         # 派单协议、工单模板与调用模式
│       └── scripts/
│           ├── run-codex.ps1                # 上下文防火墙封装脚本（Windows / PowerShell 7+）
│           └── run-codex.sh                 # 上下文防火墙封装脚本（macOS / Linux Bash）
├── scripts/
│   ├── install.ps1                          # Windows 安装 / 开发软链接脚本
│   └── install.sh                           # macOS / Linux 安装 / 开发软链接脚本
├── examples/
│   ├── task-code-review.md                  # 工单示例：跨模型 Code Review
│   ├── task-codebase-exploration.md         # 工单示例：代码库架构摸底
│   └── task-feature-impl.md                 # 工单示例：功能实现与自测
└── tests/
    └── test-run-codex.ps1                   # 离线单元测试脚本
```

---

## 使用前提

1. 已安装并运行 **Antigravity**。
2. 已安装 **OpenAI Codex CLI**（`codex` 已加入 `PATH`）并完成认证（例如通过 `codex login` 或配置 `~/.codex/config.toml`）。
3. **脚本运行环境**：
   - **Windows**：PowerShell 7+（`pwsh`）。
   - **macOS / Linux**：Bash（及常用 POSIX 工具）。
4. **Codex Desktop App** *（可选）*：仅在 Windows 下使用 `computer-use` 桌面 GUI 操控模式时需要保持运行。

---

## 安装方式

GitHub 仓库：`https://github.com/PlusQi/codex-orchestrator`

### 方式一：Antigravity CLI（`agy`）一行安装

如果本机已安装 Antigravity CLI（`agy`）：

```bash
agy plugin install https://github.com/PlusQi/codex-orchestrator
```

### 方式二：直接克隆到 Antigravity 插件目录

仓库根目录本身即是一个合法的 Antigravity 插件，可直接克隆至插件目录：

**macOS / Linux：**
```bash
git clone https://github.com/PlusQi/codex-orchestrator ~/.gemini/config/plugins/codex-orchestrator
```

**Windows (PowerShell)：**
```powershell
git clone https://github.com/PlusQi/codex-orchestrator "$env:USERPROFILE\.gemini\config\plugins\codex-orchestrator"
```

### 方式三：克隆到任意目录并运行安装脚本

将仓库克隆到任意位置后，运行内置安装脚本（支持自定义目标目录、软链接开发模式与强制覆盖）：

**Windows (PowerShell 7+)：**
```powershell
git clone https://github.com/PlusQi/codex-orchestrator
cd codex-orchestrator
pwsh -NoProfile -File scripts/install.ps1
```

`install.ps1` 支持参数：
- `-TargetDir <path>` — 自定义目标插件目录（默认为 `~/.gemini/config/plugins/codex-orchestrator`）
- `-Link` — 创建目录联接/软链接用于本地开发调试，而非复制文件
- `-Force` — 覆盖目标路径下已存在的安装

**macOS / Linux (Bash)：**
```bash
git clone https://github.com/PlusQi/codex-orchestrator
cd codex-orchestrator
bash scripts/install.sh
```

`install.sh` 支持参数：
- `--target-dir <path>` — 自定义目标插件目录（默认为 `~/.gemini/config/plugins/codex-orchestrator`）
- `--link` — 创建符号链接用于本地开发调试，而非复制文件
- `--force` — 覆盖目标路径下已存在的安装

安装完成后，在 Antigravity 的 **Customizations / Plugins** 页面中启用 **Codex Orchestrator**（立即生效，无需重启）。

---

## 配置与环境变量

封装脚本开箱即用，不依赖任何硬编码配置，并支持通过以下环境变量自定义默认行为：

| 环境变量 | 默认值 | 说明 |
| :--- | :--- | :--- |
| `CODEX_WORKER_MODEL` | *（空）* | 传递给 `codex exec -m` 的默认模型名称；为空或未设置时，自动回退读取 `~/.codex/config.toml` 中的默认模型。 |
| `CODEX_WORKER_REASONING_EFFORT` | `medium` | 默认的 `model_reasoning_effort`（如 `low`、`medium`、`high`）；显式传入 `-ReasoningEffort ""` / `--reasoning-effort ""` 可忽略覆盖并继承 `~/.codex/config.toml`。 |
| `CODEX_WORKER_OUTPUT_DIR` | `<系统临时目录>/codex-worker-runs` | 存放每次执行的 `.prompt.md`、`.jsonl`、`.stderr.log` 与 `.summary.md` 的日志目录。 |

显式传入的命令行参数（`-Model` / `--model`、`-ReasoningEffort` / `--reasoning-effort`、`-OutputDir` / `--output-dir`）优先级始终高于环境变量。

---

## CLI 参数与运行模式

Windows 与 Unix 封装脚本提供对等的参数接口。

### `skills/codex-worker/scripts/run-codex.ps1`（PowerShell 7+）

| 参数 | 取值 / 类型 | 说明 |
| :--- | :--- | :--- |
| `-WorkDir` | `<path>` | 目标工作区目录（默认为当前目录） |
| `-TaskFile` | `<path>` | UTF-8 编码的任务单文件路径 |
| `-Prompt` | `<string>` | 内联任务提示词（未提供 `-TaskFile` 时使用） |
| `-Sandbox` | `read-only` \| `workspace-write` \| `danger-full-access` | Codex 沙箱权限策略（默认：`read-only`） |
| `-Mode` | `code` \| `computer-use` | 执行模式（默认：`code`） |
| `-ResumeSessionId` | `<uuid>` \| `last` | 恢复指定或最近一次 Codex 会话进行返工或追问 |
| `-Ephemeral` | switch | 临时会话模式，不在 Codex `sessions/` 中持久化记录（封装脚本仍会在 `OutputDir` 写出本次运行产物） |
| `-Worktree` | switch | 在独立 Git worktree 中运行，避免并发写任务互相冲突 |
| `-ReadMemories` | switch | 允许新开 `exec` 会话读取已保存记忆（默认通过 `--no-read-memories` 禁用；`resume` 时不传） |
| `-Model` | `<string>` | 单次覆盖模型（默认读取 `CODEX_WORKER_MODEL` 或 `config.toml`） |
| `-ReasoningEffort` | `<string>` | 通过 `--effort` 单次覆盖推理强度（默认读取 `CODEX_WORKER_REASONING_EFFORT` 或 `medium`；传 `""` 继承 `config.toml`） |
| `-OutputDir` | `<path>` | 单次覆盖日志输出目录 |
| `-RunName` | `<string>` | 日志文件名前缀标签（默认：`task`） |
| `-TimeoutSeconds` | `<int>` | 超时秒数，范围 `0..86400`（默认：`600`；`0` 为不限；超时返回退出码 `124`） |

### `skills/codex-worker/scripts/run-codex.sh`（Bash）

| 参数 | 取值 / 类型 | 说明 |
| :--- | :--- | :--- |
| `--work-dir` | `<path>` | 目标工作区目录（默认为当前目录） |
| `--task-file` | `<path>` | UTF-8 编码的任务单文件路径 |
| `--prompt` | `<string>` | 内联任务提示词（未提供 `--task-file` 时使用） |
| `--sandbox` | `read-only` \| `workspace-write` \| `danger-full-access` | Codex 沙箱权限策略（默认：`read-only`） |
| `--mode` | `code` \| `computer-use` | 执行模式（默认：`code`） |
| `--resume` | `<uuid>` \| `last` | 恢复指定或最近一次 Codex 会话进行返工或追问 |
| `--ephemeral` | flag | 临时会话模式，不在 Codex `sessions/` 中持久化记录（封装脚本仍会在 `OUTPUT_DIR` 写出本次运行产物） |
| `--worktree` | flag | 在独立 Git worktree 中运行，避免并发写任务互相冲突 |
| `--read-memories` | flag | 允许新开 `exec` 会话读取已保存记忆（默认通过 `--no-read-memories` 禁用；`resume` 时不传） |
| `--model` | `<string>` | 单次覆盖模型（默认读取 `CODEX_WORKER_MODEL` 或 `config.toml`） |
| `--reasoning-effort` | `<string>` | 通过 `--effort` 单次覆盖推理强度（默认读取 `CODEX_WORKER_REASONING_EFFORT` 或 `medium`；传 `""` 继承 `config.toml`） |
| `--output-dir` | `<path>` | 单次覆盖日志输出目录 |
| `--run-name` | `<string>` | 日志文件名前缀标签（默认：`task`） |
| `--timeout-seconds` | `<int>` | 超时秒数，范围 `0..86400`（默认：`600`；`0` 为不限；超时返回退出码 `124`） |
| `-h`, `--help` | flag | 显示帮助信息并退出 |

### 运行模式说明

| 模式 | 行为机制 | 适用场景 |
| :--- | :--- | :--- |
| `code` *（默认）* | 禁用 Codex Desktop 的 `node_repl` MCP 管道，启动快、不抢占鼠标焦点，支持全沙箱级别与 `-Worktree` / `--worktree` 并发隔离。 | 代码库摸底、跨模型 Code Review、多文件开发、重构、编译测试排错。 |
| `computer-use` | 保留 `node_repl` MCP 通道以操控 Windows 原生桌面应用，执行前需保持 **Codex Desktop App** 处于运行状态。 | 仅限无网页、无可用 CLI/API 的纯桌面软件 GUI 自动化。 |

---

## 任务单示例

`examples/` 目录提供了 3 份遵循四段式结构（**目标与背景**、**范围与约束**、**必须执行的验证**、**汇报格式 <= 25 行**）的即用型工单模板：

- [Code Review 工单示例](examples/task-code-review.md) — 对当前未提交改动或分支进行跨模型独立审阅（`read-only` + `-Ephemeral`）
- [代码库摸底工单示例](examples/task-codebase-exploration.md) — 快速梳理陌生仓库的架构与入口（`read-only` + `-Ephemeral`）
- [功能实现工单示例](examples/task-feature-impl.md) — 限定改动范围并附带自测要求的功能开发（`workspace-write`）

---

## 运行测试

仓库内置离线测试套件，无需连接真实模型接口即可验证参数拼装、上下文防火墙摘要提取、环境变量优先级及错误诊断输出：

```powershell
pwsh -NoProfile -File tests/test-run-codex.ps1
```

---

## 自定义建议

- **固定默认模型与推理强度**：在系统环境变量中设置 `CODEX_WORKER_MODEL` 和 `CODEX_WORKER_REASONING_EFFORT`，或留空以直接沿用 `~/.codex/config.toml`（配合本地网关/路由组使用可参考下方 Magpie 案例）。
- **调整派单路由边界**：编辑 [rules/AGENTS.md](rules/AGENTS.md)，定制哪些任务留在 Antigravity、哪些优先交给 Codex。
- **定制工单模板**：按团队规范修改 [skills/codex-worker/SKILL.md](skills/codex-worker/SKILL.md) 中的四段式任务单结构。
- **指定日志落盘位置**：排查多轮复杂任务时，可设置 `CODEX_WORKER_OUTPUT_DIR` 将 `.prompt.md`、`.jsonl` 与 `.summary.md` 归档到指定目录。请尽量将该目录放在 Git 仓库之外（或在目标仓库 `.gitignore` 中忽略 `*.prompt.md`、`*.jsonl`、`*.stderr.log` 和 `*.summary.md`），对外分享排查输出前请脱敏本机路径（`work_dir`、`codex_home`、日志路径）、`session_id` 及原始诊断片段。

### 案例：配合 Magpie 路由组代理 Codex 请求

如果你的本地环境通过 **Magpie** 网关与路由组代理 Codex CLI 请求，路由组通常会以虚拟模型标识暴露（例如 `auto/<your-route-group>`，如 `auto/coding`）。在交互式使用 Codex Desktop App 时手动切换模型会改写 `~/.codex/config.toml` 中的 `model` 字段；通过 `CODEX_WORKER_MODEL` 将 `codex-worker` 固定到目标路由组，可避免后台派单受到桌面端临时切换模型的影响。

1. **确认 `~/.codex/config.toml` 已接入 Magpie 网关**

   在 Magpie 中连接 Codex 后，`~/.codex/config.toml` 通常会包含如下关键配置（按实际端口与路由组名称替换占位符）：

   ```toml
   model_provider = "magpie"
   model_catalog_json = "magpie-models.json"
   model = "auto/<your-route-group>"

   [model_providers.magpie]
   name = "magpie"
   base_url = "http://127.0.0.1:<port>/v1"
   wire_api = "responses"
   ```

2. **用环境变量将 `codex-worker` 固定到目标路由组**

   **Windows（PowerShell 7+）**：

   ```powershell
   # 仅当前终端会话生效
   $env:CODEX_WORKER_MODEL = "auto/<your-route-group>"
   $env:CODEX_WORKER_REASONING_EFFORT = "high"  # 可选

   # 持久化到当前用户的系统环境变量（新开终端生效）
   [Environment]::SetEnvironmentVariable("CODEX_WORKER_MODEL", "auto/<your-route-group>", "User")
   [Environment]::SetEnvironmentVariable("CODEX_WORKER_REASONING_EFFORT", "high", "User")  # 可选
   ```

   **macOS / Linux（写入 `~/.zshrc` 或 `~/.bashrc`）**：

   ```bash
   export CODEX_WORKER_MODEL="auto/<your-route-group>"
   export CODEX_WORKER_REASONING_EFFORT="high"  # 可选
   ```

3. **单次覆盖或回退**

   - 单次切换其他路由组：传入 `-Model "auto/<other-group>"`（PowerShell）或 `--model "auto/<other-group>"`（Bash）。
   - 临时忽略环境变量并回退读取 `~/.codex/config.toml`：显式传入空字符串 `-Model ""` 或 `--model ""`。

4. **运行提示**

   派单前请确保 Magpie 本地网关处于运行状态，且目标路由组名称与 Magpie 生成的模型目录（`magpie-models.json`）一致；若出现本地连接拒绝或超时，优先检查 Magpie 服务是否已启动。

---

## 常见问题与排查

- **`Codex CLI ('codex') not found in PATH`**：请在新终端中确认 `codex --version` 可正常执行，并检查安装目录是否已加入 `PATH`。
- **认证失败或接口连接异常**：请先运行 `codex login` 或检查 `~/.codex/config.toml` 中的 Provider 与服务地址；若配置了本地代理/网关，请确认对应服务已启动。
- **`computer-use` 模式报 `node_repl` 或管道超时**：说明 **Codex Desktop App** 未打开或未就绪，请先启动 Codex Desktop App 后重试。
- **Windows 提权沙盒报错（`CreateProcessWithLogonW failed: 267` 或 Git 配置权限异常）**：Windows 下 `-Mode code` 的 `run-codex.ps1` 已自动注入沙盒安全 Git 环境覆盖（`GIT_CONFIG_GLOBAL="NUL"`、`safe.directory="*"`、`core.quotepath="false"`、`core.excludesFile=""`）、在新会话附加正斜杠 `workdir` 提示、实时流式落盘 `.jsonl`/`.stderr.log`，并在诊断块统计 `267` 命中次数。若仍触发 `267`，请检查目标目录是否存在并在工单中使用正斜杠路径。
- **返回非 0 退出码或 `(empty summary file)`**：查看输出结果中打印的 `stderr_log` 与 `jsonl_log` 文件路径，以及脚本自动附带的 `=== DIAGNOSTICS ===` 尾部诊断信息。
- **多行或中文提示词出现乱码**：建议将任务单保存为 UTF-8 文件并通过 `-TaskFile` / `--task-file` 传入；封装脚本已全程强制无 BOM UTF-8 编码。
- **开启协作或手动调用 `/codex-worker` 后，后续几轮 Antigravity 不太主动继续叫 Codex**：如果手动调用 `/codex-worker` 时只给了单次任务而未声明整场开启，下一轮会回到默认关闭态；即使已开启整场模式，长对话后几轮模型也可能因惯性退回直接读写。建议启动时明确说 `开启 Codex 模式`（或 `/codex-worker 开启 Codex 模式`），遇到漂移时补一句 `继续交给 Codex` / `用上次的 session_id 续传给 Codex`，或再次手动调用 `/codex-worker` 拉起即可（详见上方“实战提示：手动调用 Skill 与多轮会话粘性”）。

---

## 许可证

本项目基于 [MITNC-1.0](LICENSE) 授权。该自定义许可证源自 MIT，具体条款请参阅 LICENSE。
