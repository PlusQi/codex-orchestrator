English | [简体中文](README.zh-CN.md)

# Codex Orchestrator (`codex-orchestrator`)

<p>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MITNC--1.0-red.svg" alt="License: MITNC-1.0" height="20" /></a>
  <img src="https://img.shields.io/badge/version-0.1.1-10b981?style=flat" alt="Version 0.1.1" height="20" />
  <img src="https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-6366f1?style=flat" alt="Platform" height="20" />
  <img src="https://img.shields.io/badge/shell-pwsh%20%7C%20bash-0ea5e9?style=flat" alt="Shell" height="20" />
</p>

An Antigravity collaboration plugin built around the **Thin Leader / Fat Worker** architecture: keep Antigravity's main conversation clean, focused, and responsive while delegating context-heavy engineering work to the local OpenAI Codex CLI behind a **Context Firewall**.

---

## Quick Start: Copy-Paste Prompts for Antigravity

Want Antigravity to set everything up for you? Copy and paste the prompt below directly into an **Antigravity** conversation:

### 1. One-Step Install Prompt

```text
Please install and verify the Antigravity plugin codex-orchestrator (repo: https://github.com/PlusQi/codex-orchestrator):
1. Check whether git, codex (`codex --version`), and the required shell runtime (`pwsh` 7+ on Windows, `bash` on macOS/Linux) are installed on this machine.
2. Clone the repository into the Antigravity plugins directory (`$env:USERPROFILE\.gemini\config\plugins\codex-orchestrator` on Windows, `~/.gemini/config/plugins/codex-orchestrator` on macOS/Linux). If the target directory already exists, ask me before overwriting it.
3. After cloning, run the bundled offline test suite `tests/test-run-codex.ps1` if `pwsh` is available (and run `bash -n` on `skills/codex-worker/scripts/run-codex.sh` and `scripts/install.sh` on macOS/Linux).
4. Tell me how to enable Codex Orchestrator in Antigravity's Customizations / Plugins view, and remind me to verify that Codex CLI auth or `~/.codex/config.toml` gateway settings are ready.
```

### 2. Ready-to-Use Prompts After Enabling

Once **Codex Orchestrator** is enabled in Antigravity, paste any of these into a new conversation:

- **Enable session mode and map out a codebase**:
```text
Enable Codex mode: have Codex explore the core architecture, entry points, and module responsibilities of this repository, then summarize the findings for me concisely.
```

- **Enable session mode and implement a feature**:
```text
Enable Codex mode: I want to implement <describe your feature>. Align on the key design choices with me first, then compile a task brief for Codex to implement, test, and report back.
```

- **Single-turn cross-model code review (without enabling session mode)**:
```text
Ask Codex to do a cross-model code review on my current uncommitted changes, focusing on logic bugs, edge cases, and potential regressions.
```

- **Disable Codex delegation mid-session**:
```text
Disable Codex mode
```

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

## Showcase

### 1. Live Antigravity + Codex Collaboration (`开启 Codex 模式`)

Real screenshot from a clean Antigravity session running `codex-orchestrator`: after enabling Codex mode, Antigravity compiles the task specification, dispatches a `read-only` Codex inspection behind the context firewall, and returns a concise summary to the main chat.

![Live Antigravity + Codex Collaboration](docs/images/demo-antigravity-codex.png)

### 2. Offline Mock Test Suite (7/7 Passing)

Real PowerShell 7 console run of `pwsh -NoProfile -File tests/test-run-codex.ps1`, verifying argument assembly, `computer-use` mode behavior, session resume, UTF-8 Chinese stdin & truncation, diagnostics, `install.ps1` protections, and cross-platform script syntax with zero live LLM API calls.

![Offline Mock Test Suite Output](docs/images/demo-offline-tests.png)

---

## Session-Level Opt-In Switch Protocol

To ensure ordinary conversations are never unexpectedly delegated to Codex, the plugin uses a **strict session-level opt-in** model (disabled by default in every new conversation):

| Control Mode | Example Trigger | Scope |
| :--- | :--- | :--- |
| **Enable for Session** | Say `开启 Codex 模式` / `进入 Codex 协作模式` / `enable Codex mode` / `enter Codex collaboration mode` (or invoke `/codex-worker` while stating to keep session mode active) | Persists for the current conversation only; other conversations are unaffected |
| **Disable Mid-Session** | Say `关闭 Codex 模式` / `退出 Codex 模式` / `disable Codex mode` / `exit Codex mode` | Immediately stops autonomous delegation and restores standalone Antigravity handling |
| **Single-Turn Invocation** | Without enabling session mode, say `让 Codex 帮我 Review 一下改动` or `ask Codex to review my changes` (or invoke `/codex-worker` for a one-off task without enabling session mode) | Invokes Codex for that single turn only; does not enable autonomous delegation afterward |

> **Routing boundaries**: Even when Codex mode is active, trivial 1–2 step lookups, planning discussions, and Antigravity-native tools (such as `lark-*`, `gdrive`, built-in `browser`, and image generation) stay in Antigravity.

### Practical Tip: Manual Skill Invocation & Multi-Turn Stickiness

- **Why multi-turn drift can happen**:
  1. Invoking `/codex-worker` with only a specific task (without stating that session mode should stay active) is treated as a **single-turn invocation**, so the next turn falls back to the default-off state.
  2. Even after session mode is enabled, because the plugin enforces a conservative default-off gate and LLMs naturally bias toward calling built-in read/edit tools directly, Antigravity / Gemini can occasionally drift back to handling work itself after a few turns.
- **Recommended practices**:
  1. Use an explicit session-enable phrase (e.g., `enable Codex mode` / `开启 Codex 模式`), or include "keep Codex collaboration active for this session" when manually invoking `/codex-worker`.
  2. [rules/AGENTS.md](rules/AGENTS.md) includes **session stickiness** guidance (defaulting heavy follow-up work to Codex and keeping a `[Codex Mode]` / `session_id` anchor in replies) to reduce multi-turn drift.
  3. If the assistant starts handling heavy edits or long debugging loops directly in later turns, reply with `delegate this to Codex` / `resume the last Codex session_id` or re-invoke `/codex-worker` to re-anchor the workflow.

---

## Repository Directory Structure

```text
codex-orchestrator/
├── plugin.json                              # Antigravity plugin manifest
├── README.md                                # English documentation (primary)
├── README.zh-CN.md                          # Simplified Chinese documentation
├── LICENSE                                  # MITNC-1.0 License
├── CONTRIBUTING.md                          # Contribution & dev setup guide
├── docs/
│   └── images/
│       ├── demo-antigravity-codex.png       # Showcase: live Antigravity + Codex collaboration
│       └── demo-offline-tests.png           # Showcase: offline mock test suite output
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

### Option 1: Antigravity CLI (`agy`) One-Line Install

If you have the Antigravity CLI (`agy`) installed:

```bash
agy plugin install https://github.com/PlusQi/codex-orchestrator
```

### Option 2: Direct Git Clone into Antigravity Plugins

Because the repository root is a valid Antigravity plugin, you can clone directly into your Antigravity plugins directory:

**macOS / Linux:**
```bash
git clone https://github.com/PlusQi/codex-orchestrator ~/.gemini/config/plugins/codex-orchestrator
```

**Windows (PowerShell):**
```powershell
git clone https://github.com/PlusQi/codex-orchestrator "$env:USERPROFILE\.gemini\config\plugins\codex-orchestrator"
```

### Option 3: Clone Anywhere and Run the Installer Script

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
| `CODEX_WORKER_REASONING_EFFORT` | `medium` | Default `model_reasoning_effort` value (e.g., `low`, `medium`, `high`). Pass `-ReasoningEffort ""` / `--reasoning-effort ""` to omit the override and inherit `~/.codex/config.toml`. |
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
| `-Ephemeral` | switch | Run without persisting the session under Codex `sessions/` (wrapper still writes run artifacts to `OutputDir`) |
| `-Worktree` | switch | Run inside an isolated Git worktree for parallel write tasks |
| `-ReadMemories` | switch | Allow reading saved memories on fresh `exec` (default: disabled via `--no-read-memories`; omitted on `resume`) |
| `-Model` | `<string>` | Override model slug (defaults to `CODEX_WORKER_MODEL` or `config.toml`) |
| `-ReasoningEffort` | `<string>` | Override reasoning effort via `--effort` (defaults to `CODEX_WORKER_REASONING_EFFORT` or `medium`; pass `""` to inherit `config.toml`) |
| `-OutputDir` | `<path>` | Override run log output directory |
| `-RunName` | `<string>` | Label prefix for generated log filenames (default: `task`) |
| `-TimeoutSeconds` | `<int>` | Timeout in seconds, `0..86400` (default: `600`; `0` disables; exits `124` on timeout) |

### `skills/codex-worker/scripts/run-codex.sh` (Bash)

| Flag | Values / Type | Description |
| :--- | :--- | :--- |
| `--work-dir` | `<path>` | Target workspace directory (defaults to current working directory) |
| `--task-file` | `<path>` | Path to a UTF-8 markdown/text task brief file |
| `--prompt` | `<string>` | Inline task prompt (used when `--task-file` is not provided) |
| `--sandbox` | `read-only` \| `workspace-write` \| `danger-full-access` | Codex execution sandbox policy (default: `read-only`) |
| `--mode` | `code` \| `computer-use` | Execution mode (default: `code`) |
| `--resume` | `<uuid>` \| `last` | Resume an existing Codex session for follow-up or rework |
| `--ephemeral` | flag | Run without persisting the session under Codex `sessions/` (wrapper still writes run artifacts to `OUTPUT_DIR`) |
| `--worktree` | flag | Run inside an isolated Git worktree for parallel write tasks |
| `--read-memories` | flag | Allow reading saved memories on fresh `exec` (default: disabled via `--no-read-memories`; omitted on `resume`) |
| `--model` | `<string>` | Override model slug (defaults to `CODEX_WORKER_MODEL` or `config.toml`) |
| `--reasoning-effort` | `<string>` | Override reasoning effort via `--effort` (defaults to `CODEX_WORKER_REASONING_EFFORT` or `medium`; pass `""` to inherit `config.toml`) |
| `--output-dir` | `<path>` | Override run log output directory |
| `--run-name` | `<string>` | Label prefix for generated log filenames (default: `task`) |
| `--timeout-seconds` | `<int>` | Timeout in seconds, `0..86400` (default: `600`; `0` disables; exits `124` on timeout) |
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

- **Pin a default model or reasoning level**: Export `CODEX_WORKER_MODEL` and `CODEX_WORKER_REASONING_EFFORT` in your shell profile, or leave them unset to follow `~/.codex/config.toml` (see the Magpie route group example below if using a local routing gateway).
- **Route more or fewer tasks to Codex**: Edit [rules/AGENTS.md](rules/AGENTS.md) to tailor which tasks stay in Antigravity vs. go to Codex.
- **Adjust the task brief template**: Customize the 4-section template and default flags in [skills/codex-worker/SKILL.md](skills/codex-worker/SKILL.md).
- **Persist logs in a project folder**: Set `CODEX_WORKER_OUTPUT_DIR` when debugging complex multi-turn runs so `.prompt.md`, `.jsonl`, and `.summary.md` stay in a known directory. Keep `CODEX_WORKER_OUTPUT_DIR` outside Git repositories (or add `*.prompt.md`, `*.jsonl`, `*.stderr.log`, and `*.summary.md` to the target repo's `.gitignore`), and redact local paths (`work_dir`, `codex_home`, log paths), `session_id`, and raw diagnostic snippets before sharing logs externally.

### Example: Routing Codex Requests Through a Magpie Route Group

If you proxy Codex CLI requests through a local **Magpie** gateway, route groups are typically exposed as virtual model slugs such as `auto/<your-route-group>` (for example, `auto/coding`). Because switching models interactively in the Codex Desktop App updates the `model` field in `~/.codex/config.toml`, pinning `CODEX_WORKER_MODEL` keeps `codex-worker` dispatches locked to your intended route group regardless of temporary desktop model switches.

1. **Verify `~/.codex/config.toml` is connected to Magpie**

   When Magpie is connected to Codex, `~/.codex/config.toml` typically contains the following key settings (replace placeholders with your actual local port and route group):

   ```toml
   model_provider = "magpie"
   model_catalog_json = "magpie-models.json"
   model = "auto/<your-route-group>"

   [model_providers.magpie]
   name = "magpie"
   base_url = "http://127.0.0.1:<port>/v1"
   wire_api = "responses"
   ```

2. **Pin `codex-worker` to your route group via environment variables**

   **Windows (PowerShell 7+)**:

   ```powershell
   # Current shell session only
   $env:CODEX_WORKER_MODEL = "auto/<your-route-group>"
   $env:CODEX_WORKER_REASONING_EFFORT = "high"  # optional

   # Persist for the current Windows user (takes effect in new terminals)
   [Environment]::SetEnvironmentVariable("CODEX_WORKER_MODEL", "auto/<your-route-group>", "User")
   [Environment]::SetEnvironmentVariable("CODEX_WORKER_REASONING_EFFORT", "high", "User")  # optional
   ```

   **macOS / Linux (`~/.zshrc` or `~/.bashrc`)**:

   ```bash
   export CODEX_WORKER_MODEL="auto/<your-route-group>"
   export CODEX_WORKER_REASONING_EFFORT="high"  # optional
   ```

3. **Single-run override or fallback**

   - Route a single task to another group: pass `-Model "auto/<other-group>"` (PowerShell) or `--model "auto/<other-group>"` (Bash).
   - Bypass the environment variable for one run and fall back to `~/.codex/config.toml`: explicitly pass an empty string (`-Model ""` or `--model ""`).

4. **Runtime note**

   Ensure the Magpie local gateway is running before dispatching tasks, and confirm the route group slug matches your Magpie model catalog (`magpie-models.json`). If requests fail with local connection refused or timeout errors, check that the Magpie service is active first.

---

## FAQ & Troubleshooting

- **`Codex CLI ('codex') not found in PATH`**: Verify `codex --version` works in a fresh terminal and that Node/npm global bin or the native binary directory is on `PATH`.
- **Authentication or API connection errors**: Run `codex login` (or verify your `~/.codex/config.toml` provider and endpoint are reachable). If a local proxy/gateway is configured in `config.toml`, ensure it is running before dispatching tasks.
- **`computer-use` mode fails with `node_repl` / pipe timeout**: Make sure **Codex Desktop App** is open and running in the background on Windows before using `-Mode computer-use`.
- **Windows elevated sandbox errors (`CreateProcessWithLogonW failed: 267` or Git config permission errors)**: On Windows in `-Mode code`, `run-codex.ps1` automatically injects sandbox-safe Git overrides (`GIT_CONFIG_GLOBAL="NUL"`, `safe.directory="*"`, `core.quotepath="false"`, `core.excludesFile=""`), adds a forward-slash `workdir` runtime note on fresh sessions, streams `.jsonl`/`.stderr.log` in real time, and reports `267` hit counts in diagnostics. If `267` still occurs, verify the target directory exists and use forward slashes in paths passed to the brief.
- **Non-zero exit code or `(empty summary file)`**: Inspect the `stderr_log` and `jsonl_log` paths printed in the `=== CODEX RUN RESULT ===` block (along with the automatic `=== DIAGNOSTICS ===` tail output).
- **Garbled non-ASCII characters in prompts**: Always pass multi-line or non-ASCII briefs via `-TaskFile` / `--task-file` saved as UTF-8; the wrapper scripts enforce UTF-8 (no BOM) across stdin/stdout/stderr.
- **Antigravity stops delegating to Codex on later turns after enabling or invoking `/codex-worker`**: Invoking `/codex-worker` for a single task without declaring session mode reverts to default-off on the next turn, and in longer chats the model can occasionally drift back to built-in read/edit tools. Start with an explicit session-enable phrase (e.g., `enable Codex mode` / `/codex-worker enable Codex mode`), and if drift happens, follow up with `delegate this to Codex` / `resume the last Codex session_id` or re-invoke `/codex-worker` (see "Practical Tip: Manual Skill Invocation & Multi-Turn Stickiness" above).

---

## License

Licensed under [MITNC-1.0](LICENSE). This custom source-available license is derived from MIT.
