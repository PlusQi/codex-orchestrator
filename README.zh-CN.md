[English](README.md) | 简体中文

# Codex Orchestrator (`codex-orchestrator`)

基于 **「薄领导 + 重执行（Thin Leader / Fat Worker）」** 理念的本地 Antigravity 协作插件：通过**上下文防火墙（Context Firewall）**将高上下文消耗的工程执行任务委派给本地 OpenAI Codex CLI，让 Antigravity 主对话始终保持干净、敏捷与高信噪比。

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

## 会话级开关协议（默认关闭，按需开启）

为了避免普通对话被意外自主派活给 Codex，本插件采用**严格的会话级 Opt-in 控制**（任何新会话默认关闭）：

| 控制方式 | 用法示例 | 生效范围 |
| :--- | :--- | :--- |
| **开启整场协作** | 在某会话中说：`开启 Codex 模式` / `进入 Codex 协作模式` / `enable Codex mode` | 仅在当前会话持续生效，其它会话不受影响 |
| **中途关闭协作** | 在当前会话说：`关闭 Codex 模式` / `退出 Codex 模式` / `disable Codex mode` | 立即停止自主派活，恢复为 Antigravity 单独处理 |
| **单次临时点名** | 未开启整场模式时，直接说：`让 Codex 帮我 Review 一下改动` / `ask Codex to review my changes` | 仅当前这一轮调用 Codex 处理对应任务，不开启后续自主派活 |

> **路由边界**：即使已开启 Codex 模式，1–2 步可完成的轻量查询、纯方案讨论，以及 Antigravity 原生专属能力（如 `lark-*`、`gdrive`、内置 `browser` 子 Agent、图像生成）仍由 Antigravity 直接完成。

---

## 目录结构

```text
codex-orchestrator/
├── plugin.json                              # Antigravity 插件清单
├── README.md                                # 英文主文档
├── README.zh-CN.md                          # 简体中文完整说明
├── LICENSE                                  # MIT 开源协议
├── CONTRIBUTING.md                          # 贡献与本地开发指南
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

### 方式一：直接克隆到 Antigravity 插件目录

仓库根目录本身即是一个合法的 Antigravity 插件，可直接克隆至插件目录：

**macOS / Linux：**
```bash
git clone https://github.com/PlusQi/codex-orchestrator ~/.gemini/config/plugins/codex-orchestrator
```

**Windows (PowerShell)：**
```powershell
git clone https://github.com/PlusQi/codex-orchestrator "$env:USERPROFILE\.gemini\config\plugins\codex-orchestrator"
```

### 方式二：克隆到任意目录并运行安装脚本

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
| `CODEX_WORKER_REASONING_EFFORT` | *（空）* | 默认的 `model_reasoning_effort`（如 `low`、`medium`、`high`）；为空时遵循 Codex CLI 默认设置。 |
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
| `-Ephemeral` | switch | 临时会话模式，不在 Codex `sessions/` 中持久化记录 |
| `-Worktree` | switch | 在独立 Git worktree 中运行，避免并发写任务互相冲突 |
| `-Model` | `<string>` | 单次覆盖模型（默认读取 `CODEX_WORKER_MODEL` 或 `config.toml`） |
| `-ReasoningEffort` | `<string>` | 单次覆盖推理强度 `model_reasoning_effort` |
| `-OutputDir` | `<path>` | 单次覆盖日志输出目录 |
| `-RunName` | `<string>` | 日志文件名前缀标签（默认：`task`） |

### `skills/codex-worker/scripts/run-codex.sh`（Bash）

| 参数 | 取值 / 类型 | 说明 |
| :--- | :--- | :--- |
| `--work-dir` | `<path>` | 目标工作区目录（默认为当前目录） |
| `--task-file` | `<path>` | UTF-8 编码的任务单文件路径 |
| `--prompt` | `<string>` | 内联任务提示词（未提供 `--task-file` 时使用） |
| `--sandbox` | `read-only` \| `workspace-write` \| `danger-full-access` | Codex 沙箱权限策略（默认：`read-only`） |
| `--mode` | `code` \| `computer-use` | 执行模式（默认：`code`） |
| `--resume` | `<uuid>` \| `last` | 恢复指定或最近一次 Codex 会话进行返工或追问 |
| `--ephemeral` | flag | 临时会话模式，不在 Codex `sessions/` 中持久化记录 |
| `--worktree` | flag | 在独立 Git worktree 中运行，避免并发写任务互相冲突 |
| `--model` | `<string>` | 单次覆盖模型（默认读取 `CODEX_WORKER_MODEL` 或 `config.toml`） |
| `--reasoning-effort` | `<string>` | 单次覆盖推理强度 `model_reasoning_effort` |
| `--output-dir` | `<path>` | 单次覆盖日志输出目录 |
| `--run-name` | `<string>` | 日志文件名前缀标签（默认：`task`） |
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

- **固定默认模型与推理强度**：在系统环境变量中设置 `CODEX_WORKER_MODEL` 和 `CODEX_WORKER_REASONING_EFFORT`，或留空以直接沿用 `~/.codex/config.toml`。
- **调整派单路由边界**：编辑 [rules/AGENTS.md](rules/AGENTS.md)，定制哪些任务留在 Antigravity、哪些优先交给 Codex。
- **定制工单模板**：按团队规范修改 [skills/codex-worker/SKILL.md](skills/codex-worker/SKILL.md) 中的四段式任务单结构。
- **指定日志落盘位置**：排查多轮复杂任务时，可设置 `CODEX_WORKER_OUTPUT_DIR` 将 `.prompt.md`、`.jsonl` 与 `.summary.md` 归档到指定目录。

---

## 常见问题与排查

- **`Codex CLI ('codex') not found in PATH`**：请在新终端中确认 `codex --version` 可正常执行，并检查安装目录是否已加入 `PATH`。
- **认证失败或接口连接异常**：请先运行 `codex login` 或检查 `~/.codex/config.toml` 中的 Provider 与服务地址；若配置了本地代理/网关，请确认对应服务已启动。
- **`computer-use` 模式报 `node_repl` 或管道超时**：说明 **Codex Desktop App** 未打开或未就绪，请先启动 Codex Desktop App 后重试。
- **返回非 0 退出码或 `(empty summary file)`**：查看输出结果中打印的 `stderr_log` 与 `jsonl_log` 文件路径，以及脚本自动附带的 `=== DIAGNOSTICS ===` 尾部诊断信息。
- **多行或中文提示词出现乱码**：建议将任务单保存为 UTF-8 文件并通过 `-TaskFile` / `--task-file` 传入；封装脚本已全程强制无 BOM UTF-8 编码。

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
