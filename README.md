English | [简体中文](README.zh-CN.md)

# Codex Orchestrator (`codex-orchestrator`)

An Antigravity collaboration plugin built around the **Thin Leader / Fat Worker** architecture: keep Antigravity's main conversation clean, focused, and responsive while delegating context-heavy engineering work to the local OpenAI Codex CLI behind a **Context Firewall**.

---

## Why "Thin Leader / Fat Worker" & Context Firewall?

Long-running coding tasks—scanning dozens of files, running iterative build/test loops, or analyzing verbose diffs—quickly bloat a primary LLM conversation with raw terminal output, JSONL event streams, and dead-end exploration. Once the primary context fills up, orchestration quality drops and every subsequent turn becomes slower and more expensive.

**Codex Orchestrator** separates orchestration from heavy execution:

- **Antigravity (Thin Leader)**: Understands your intent, clarifies ambiguous requirements, compiles crisp task briefs, reviews verification evidence, and reports back in concise, human-friendly language.
- **Codex CLI (Fat Worker)**: Executes multi-file codebase exploration, cross-model code reviews, complex feature implementations, iterative test/build debugging loops, batch shell tasks, and Windows desktop Computer Use.
- **`run-codex.ps1` / `run-codex.sh` (Context Firewall)**: Feeds the task brief over UTF-8 stdin, isolates raw JSONL event streams and `stderr` logs onto disk outside the chat context, extracts `session_id` for follow-up turns, and returns only a compact structured summary to Antigravity.

```mermaid
flowchart LR
    U["User"] <-->|"Clarify & Report"| A["Antigravity (Thin Leader)"]
    A <-->|"Task Brief & Compact Summary + session_id"| F["run-codex.ps1 / run-codex.sh (Context Firewall)"]
    F <-->|"UTF-8 Stdin / JSONL Stream"| C["Codex CLI (Fat Worker)"]
    F -->|"Writes Raw Prompt, JSONL, stderr & Summary"| L["Isolated Run Logs (Temp / OutputDir)"]
```

---

## Session-Level Opt-In Switch Protocol

To ensure ordinary conversations are never unexpectedly delegated to Codex, the plugin uses a **strict session-level opt-in** model (disabled by default in every new conversation):

| Control Mode | Example Trigger | Scope |
| :--- | :--- | :--- |
| **Enable for Session** | Say `开启 Codex 模式` / `进入 Codex 协作模式` / `enable Codex mode` / `enter Codex collaboration mode` | Persists for the current conversation only; other conversations are unaffected |
| **Disable Mid-Session** | Say `关闭 Codex 模式` / `退出 Codex 模式` / `disable Codex mode` / `exit Codex mode` | Immediately stops autonomous delegation and restores standalone Antigravity handling |
| **Single-Turn Invocation** | Without enabling session mode, say `让 Codex 帮我 Review 一下改动` or `ask Codex to review my changes` | Invokes Codex for that single turn only; does not enable autonomous delegation afterward |

> **Routing boundaries**: Even when Codex mode is active, trivial 1–2 step lookups, planning discussions, and Antigravity-native tools (such as `lark-*`, `gdrive`, built-in `browser`, and image generation) stay in Antigravity.

---

## Repository Directory Structure

```text
codex-orchestrator/
├── plugin.json                              # Antigravity plugin manifest
├── README.md                                # English documentation (primary)
├── README.zh-CN.md                          # Simplified Chinese documentation
├── LICENSE                                  # MIT License
├── CONTRIBUTING.md                          # Contribution & dev setup guide
├── rules/
│   └── AGENTS.md                            # Session opt-in switch & routing rules
├── skills/
│   └── codex-worker/
│       ├── SKILL.md                         # Orchestration protocol & task brief template
│       └── scripts/
│           ├── run-codex.ps1                # Context-firewall wrapper (Windows / PowerShell 7+)
│           └── run-codex.sh                 # Context-firewall wrapper (macOS / Linux Bash)
├── scripts/
│   ├── install.ps1                          # Windows installer / dev link script
│   └── install.sh                           # macOS / Linux installer / dev link script
├── examples/
│   ├── task-code-review.md                  # Example task brief: cross-model code review
│   ├── task-codebase-exploration.md         # Example task brief: codebase exploration
│   └── task-feature-impl.md                 # Example task brief: feature implementation
└── tests/
    └── test-run-codex.ps1                   # Offline unit & wrapper test suite
```

---

## Prerequisites

1. **Antigravity** installed and running.
2. **OpenAI Codex CLI** (`codex`) installed in `PATH` and authenticated (e.g., via `codex login` or your configured `~/.codex/config.toml`).
3. **Shell Runtime**:
   - **Windows**: PowerShell 7+ (`pwsh`).
   - **macOS / Linux**: Bash (plus standard POSIX utilities).
4. **Codex Desktop App** *(optional)*: Required **only** when running `-Mode computer-use` / `--mode computer-use` for Windows native desktop GUI automation.

---

## Installation

Repository: `https://github.com/PlusQi/codex-orchestrator`

### Option 1: Direct Git Clone into Antigravity Plugins

Because the repository root is a valid Antigravity plugin, you can clone directly into your Antigravity plugins directory:

**macOS / Linux:**
```bash
git clone https://github.com/PlusQi/codex-orchestrator ~/.gemini/config/plugins/codex-orchestrator
```

**Windows (PowerShell):**
```powershell
git clone https://github.com/PlusQi/codex-orchestrator "$env:USERPROFILE\.gemini\config\plugins\codex-orchestrator"
```

### Option 2: Clone Anywhere and Run the Installer Script

Clone the repository anywhere on disk and use the included installer scripts (which support copying, linking, custom target directories, and overwriting existing installs):

**Windows (PowerShell 7+):**
```powershell
git clone https://github.com/PlusQi/codex-orchestrator
cd codex-orchestrator
pwsh -NoProfile -File scripts/install.ps1
```

Supported `install.ps1` options:
- `-TargetDir <path>` — Custom destination plugin directory (defaults to `~/.gemini/config/plugins/codex-orchestrator`)
- `-Link` — Create a directory junction/symlink for local development instead of copying
- `-Force` — Replace an existing installation at the target path

**macOS / Linux (Bash):**
```bash
git clone https://github.com/PlusQi/codex-orchestrator
cd codex-orchestrator
bash scripts/install.sh
```

Supported `install.sh` options:
- `--target-dir <path>` — Custom destination plugin directory (defaults to `~/.gemini/config/plugins/codex-orchestrator`)
- `--link` — Create a symlink for local development instead of copying
- `--force` — Replace an existing installation at the target path

After installation, enable **Codex Orchestrator** in Antigravity's **Customizations / Plugins** view (takes effect immediately without restarting).

---

## Configuration & Environment Variables

The wrapper scripts require zero hardcoded configuration out of the box and respect the following optional environment variables:

| Environment Variable | Default | Description |
| :--- | :--- | :--- |
| `CODEX_WORKER_MODEL` | *(empty)* | Default model slug passed to `codex exec -m`. When empty or unset, falls back to your `~/.codex/config.toml` default model. |
| `CODEX_WORKER_REASONING_EFFORT` | *(empty)* | Default `model_reasoning_effort` value (e.g., `low`, `medium`, `high`). When empty, uses Codex CLI's configured default. |
| `CODEX_WORKER_OUTPUT_DIR` | `<OS temp>/codex-worker-runs` | Directory where isolated `.prompt.md`, `.jsonl`, `.stderr.log`, and `.summary.md` artifacts are stored. |

Explicit CLI flags (`-Model` / `--model`, `-ReasoningEffort` / `--reasoning-effort`, `-OutputDir` / `--output-dir`) always take precedence over environment variables.

---

## CLI Flags & Run Modes

Both wrapper scripts provide matching capabilities for Windows and Unix environments.

### `skills/codex-worker/scripts/run-codex.ps1` (PowerShell 7+)

| Flag | Values / Type | Description |
| :--- | :--- | :--- |
| `-WorkDir` | `<path>` | Target workspace directory (defaults to current working directory) |
| `-TaskFile` | `<path>` | Path to a UTF-8 markdown/text task brief file |
| `-Prompt` | `<string>` | Inline task prompt (used when `-TaskFile` is not provided) |
| `-Sandbox` | `read-only` \| `workspace-write` \| `danger-full-access` | Codex execution sandbox policy (default: `read-only`) |
| `-Mode` | `code` \| `computer-use` | Execution mode (default: `code`) |
| `-ResumeSessionId` | `<uuid>` \| `last` | Resume an existing Codex session for follow-up or rework |
| `-Ephemeral` | switch | Run without persisting the session under Codex `sessions/` |
| `-Worktree` | switch | Run inside an isolated Git worktree for parallel write tasks |
| `-Model` | `<string>` | Override model slug (defaults to `CODEX_WORKER_MODEL` or `config.toml`) |
| `-ReasoningEffort` | `<string>` | Override `model_reasoning_effort` |
| `-OutputDir` | `<path>` | Override run log output directory |
| `-RunName` | `<string>` | Label prefix for generated log filenames (default: `task`) |

### `skills/codex-worker/scripts/run-codex.sh` (Bash)

| Flag | Values / Type | Description |
| :--- | :--- | :--- |
| `--work-dir` | `<path>` | Target workspace directory (defaults to current working directory) |
| `--task-file` | `<path>` | Path to a UTF-8 markdown/text task brief file |
| `--prompt` | `<string>` | Inline task prompt (used when `--task-file` is not provided) |
| `--sandbox` | `read-only` \| `workspace-write` \| `danger-full-access` | Codex execution sandbox policy (default: `read-only`) |
| `--mode` | `code` \| `computer-use` | Execution mode (default: `code`) |
| `--resume` | `<uuid>` \| `last` | Resume an existing Codex session for follow-up or rework |
| `--ephemeral` | flag | Run without persisting the session under Codex `sessions/` |
| `--worktree` | flag | Run inside an isolated Git worktree for parallel write tasks |
| `--model` | `<string>` | Override model slug (defaults to `CODEX_WORKER_MODEL` or `config.toml`) |
| `--reasoning-effort` | `<string>` | Override `model_reasoning_effort` |
| `--output-dir` | `<path>` | Override run log output directory |
| `--run-name` | `<string>` | Label prefix for generated log filenames (default: `task`) |
| `-h`, `--help` | flag | Display usage help and exit |

### Run Modes Explained

| Mode | Behavior | Recommended Use Cases |
| :--- | :--- | :--- |
| `code` *(default)* | Disables Codex Desktop's `node_repl` MCP pipe for fast startup and zero GUI interference. Supports all sandbox levels and `--worktree` / `-Worktree` isolation. | Codebase exploration, cross-model code review, multi-file feature work, refactoring, build/test loops. |
| `computer-use` | Preserves the `node_repl` MCP channel to drive Windows native desktop applications. Requires **Codex Desktop App** to be running. | Desktop GUI automation when no web UI, CLI, or API exists. |

---

## Example Task Briefs

Ready-to-use, copy-pasteable task briefs following the 4-section template (**Goal & Context**, **Scope & Constraints**, **Required Verification**, **Reporting Format <= 25 lines**) are included in `examples/`:

- [Code Review Task Brief](examples/task-code-review.md) — Cross-model review of uncommitted or branch changes (`read-only`, `-Ephemeral`)
- [Codebase Exploration Task Brief](examples/task-codebase-exploration.md) — Architecture & entry-point mapping of an unfamiliar repository (`read-only`, `-Ephemeral`)
- [Feature Implementation Task Brief](examples/task-feature-impl.md) — Scoped implementation with required build/test verification (`workspace-write`)

---

## Testing

The repository includes an offline test suite that validates wrapper argument construction, context-firewall summary extraction, environment variable precedence, and error diagnostics without calling a live LLM API:

```powershell
pwsh -NoProfile -File tests/test-run-codex.ps1
```

---

## Customization Tips

- **Pin a default model or reasoning level**: Export `CODEX_WORKER_MODEL` and `CODEX_WORKER_REASONING_EFFORT` in your shell profile, or leave them unset to follow `~/.codex/config.toml`.
- **Route more or fewer tasks to Codex**: Edit [rules/AGENTS.md](rules/AGENTS.md) to tailor which tasks stay in Antigravity vs. go to Codex.
- **Adjust the task brief template**: Customize the 4-section template and default flags in [skills/codex-worker/SKILL.md](skills/codex-worker/SKILL.md).
- **Persist logs in a project folder**: Set `CODEX_WORKER_OUTPUT_DIR` when debugging complex multi-turn runs so `.prompt.md`, `.jsonl`, and `.summary.md` stay in a known directory.

---

## FAQ & Troubleshooting

- **`Codex CLI ('codex') not found in PATH`**: Verify `codex --version` works in a fresh terminal and that Node/npm global bin or the native binary directory is on `PATH`.
- **Authentication or API connection errors**: Run `codex login` (or verify your `~/.codex/config.toml` provider and endpoint are reachable). If a local proxy/gateway is configured in `config.toml`, ensure it is running before dispatching tasks.
- **`computer-use` mode fails with `node_repl` / pipe timeout**: Make sure **Codex Desktop App** is open and running in the background on Windows before using `-Mode computer-use`.
- **Non-zero exit code or `(empty summary file)`**: Inspect the `stderr_log` and `jsonl_log` paths printed in the `=== CODEX RUN RESULT ===` block (along with the automatic `=== DIAGNOSTICS ===` tail output).
- **Garbled non-ASCII characters in prompts**: Always pass multi-line or non-ASCII briefs via `-TaskFile` / `--task-file` saved as UTF-8; the wrapper scripts enforce UTF-8 (no BOM) across stdin/stdout/stderr.

---

## License

Licensed under the [MIT License](LICENSE).
