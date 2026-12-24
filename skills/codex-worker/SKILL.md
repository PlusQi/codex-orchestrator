---
name: codex-worker
description: >-
  ONLY activate when the user has explicitly enabled Codex collaboration mode in the current
  conversation ("开启 Codex 模式" / "进入 Codex 协作模式" / "enable Codex mode") or explicitly
  asks in the current turn to delegate a task to Codex; NEVER trigger autonomously in normal
  sessions without user opt-in. Delegates heavy codebase exploration, multi-file editing,
  build/test debugging loops, cross-model Code Review, batch tool execution, or Windows native
  desktop GUI automation (Computer Use) to local OpenAI Codex CLI via run-codex.ps1 (Windows)
  or run-codex.sh (macOS/Linux), keeping Antigravity's context lightweight as the Thin Leader.
  Do NOT use to replace host-native integrations/plugins (e.g., Feishu/Lark, Google Drive,
  Slack), the built-in browser subagent for web pages, image generation, or trivial 1-2 step
  lookups.
---

# Codex Worker Dispatch Guide

> **Opt-In Gate (Session-Level Control)**: Never invoke Codex autonomously by default. Only execute this workflow when Codex collaboration mode has been explicitly enabled in the current session (via an enable phrase or manual `/codex-worker` with session-enable intent), or when the user explicitly names Codex in the current turn. Once session-wide Codex mode is active, stay in Thin Leader mode across subsequent turns and keep delegating heavy execution (or resuming the recorded `session_id`) until disabled, instead of silently falling back to direct edits.

This skill lets Antigravity (Thin Leader) dispatch high-context execution work to local OpenAI Codex CLI (`codex`) through the context-firewall wrapper scripts:
- Windows (PowerShell 7+): [run-codex.ps1](./scripts/run-codex.ps1)
- macOS / Linux (Bash): [run-codex.sh](./scripts/run-codex.sh)

Both wrappers feed prompts over UTF-8 stdin, isolate raw JSONL and stderr logs in an output directory outside the conversation, extract `session_id`, and print only a compact `=== SUMMARY ===` block to stdout.

## 1. Standard Workflow (Align -> Brief -> Dispatch -> Verify -> Resume)

1. **Clarify Scope & Boundaries**: If the user's request has critical ambiguities (target files, irreversible actions, architectural choices), resolve them briefly with the user first. Do not send vague instructions to Codex.
2. **Compile a Structured Task Brief**: Write an unambiguous brief using the 4-section template below. Write longer briefs to a temporary `.md` file and pass `-TaskFile` / `--task-file`; short follow-ups can use `-Prompt` / `--prompt`.
3. **Invoke the Wrapper Script**:
   - Choose `-Mode` / `--mode` (`code` or `computer-use`) and `-Sandbox` / `--sandbox` (`read-only`, `workspace-write`, or `danger-full-access`).
   - Model & reasoning effort: `-Model` / `--model` defaults to `$env:CODEX_WORKER_MODEL` / `$CODEX_WORKER_MODEL` (if unset or empty, Codex falls back to `~/.codex/config.toml`). Both `run-codex.ps1` and `run-codex.sh` default `-ReasoningEffort` / `--reasoning-effort` to `$env:CODEX_WORKER_REASONING_EFFORT` / `$CODEX_WORKER_REASONING_EFFORT` or `"medium"` via `--effort` (avoiding silently inheriting `"max"` from `~/.codex/config.toml`; pass `-ReasoningEffort ""` / `--reasoning-effort ""` to inherit `config.toml`). Choose effort by scenario (see table below).
   - Runtime defaults & Windows sandbox hygiene: Fresh `exec` runs pass `--no-read-memories` by default (opt in with `-ReadMemories` / `--read-memories`; not passed on `exec resume`). On Windows in `-Mode code`, `run-codex.ps1` automatically injects elevated-sandbox-safe Git environment overrides (`GIT_CONFIG_GLOBAL="NUL"`, `safe.directory="*"`, `core.quotepath="false"`, `core.excludesFile=""`) and appends a forward-slash `workdir` runtime note on fresh sessions. `run-codex.ps1` also streams `.jsonl` and `.stderr.log` directly to disk in real time (no 0-byte buffering until exit) and adds `267` hit counts plus the last 2 agent commentary messages to diagnostics.
   - Timeout control: Both `run-codex.ps1` and `run-codex.sh` enforce `-TimeoutSeconds` / `--timeout-seconds` (default `600`; pass `0` to disable). On timeout, the wrapper terminates the Codex process tree, exits with `124`, and prints a `=== TIMEOUT ===` section noting possible partial changes.
   - When calling `run_command`, set `WaitMsBeforeAsync` to `5000`–`10000` and `NotificationTimeoutSeconds` to `300`–`600` (match or slightly exceed `-TimeoutSeconds` / `--timeout-seconds`).
4. **Verify & Summarize**:
   - Read only the wrapper's `=== SUMMARY ===` output and `session_id`. Do **not** read `jsonl_log` into the primary conversation unless troubleshooting a failure.
   - For code changes, confirm Codex ran and reported specific build/test checks; run a quick `git status --short` or `git diff --stat` spot-check if needed.
   - Report the outcome, modified files, verification status, and any open decisions concisely to the user.
5. **Rework Strategy (Short Follow-Up vs. Fresh Brief)**:
   - Use `-ResumeSessionId <session_id>` / `--resume <session_id>` (or `last`) **only** for immediate, short follow-ups on a compact session (1–2 quick tweaks or an extra test run).
   - For long sessions (multiple rework rounds, heavy file reads, or after a timeout) or when switching to a narrower/different sub-issue, **prefer starting a fresh session with a compact, self-contained brief** rather than blindly resuming—this keeps Codex fast, focused, and below timeout limits.

### ReasoningEffort Selection by Scenario

| Scenario | Recommended `-ReasoningEffort` | Rationale |
| :--- | :--- | :--- |
| Feature implementation, refactoring, build/test debugging loops, routine exploration | `medium` (default) | Best speed/quality balance for iterative coding |
| Cross-model Code Review, subtle/hard bug root-cause analysis, complex architecture trade-offs | `high` | Deeper analysis where defect detection matters |
| Exhaustive deep reasoning | `xhigh` / `max` | **Only** when explicitly requested by the user (high latency & timeout risk) |

---

## 2. Task Brief Templates

### A. Standard Task Brief Template (Complex / Multi-File Tasks)

Structure complex or multi-file briefs using these four sections (write the brief in English or match the user's/repo's language):

```markdown
## Goal & Context
<2-4 sentences explaining the problem to solve and the expected outcome>

## Scope & Constraints
- Working directory: <target path>
- Allowed edits: <specific directories/files, or "Read-only: do not modify any files">
- Out of bounds: <modules not to touch, no unrequested dependency upgrades or external config edits>

## Required Verification
- <Specific unit tests, build checks, linters, or git status commands to run>

## Reporting Format (<= 25 lines)
Return a concise structured summary with:
1. Outcome / status (1-2 sentences)
2. Changed files or key findings (bulleted list with paths and line numbers)
3. Verification commands & observed results (pass/fail and key counts)
4. Open risks or items needing human decision ("None" if none)
```

### B. Compact Task Brief Template (Scoped Tasks & Fresh-Session Rework)

Use this lightweight template for targeted fixes, single-concern tasks, or fresh-session rework after a long/timed-out session:

```markdown
## Task
<1-2 sentences stating the exact problem or change needed>

## Target Files & Bounds
- WorkDir: <target path>
- Touch only: <exact file paths or narrow directory>
- Skip: <anything out of scope; do not re-audit unrelated modules>

## Verification & Report (<= 10 lines)
- Run: `<exact test/build command>`
- Return: outcome (1 line), changed files (`path:line`), and command result (pass/fail + counts).
```

### C. Code Review Template (P0/P1 Only)

Always invoke with `-Sandbox read-only -Ephemeral -ReasoningEffort high` so review stays read-only and skips low-value nitpicks:

```markdown
## Review Target & Scope
- Working directory: <target path>
- Diff / files to review: <e.g., `git diff` / `git diff main...HEAD` / explicit file list>
- Read-only: do not modify any files.

## Severity Filter (P0 / P1 ONLY)
Report ONLY blocking or high-impact issues:
- **P0 (Blocker)**: crashes, data loss/corruption, security vulnerabilities, auth/permission bypass, broken build/startup.
- **P1 (Major Bug)**: incorrect business logic, race conditions, resource leaks, broken edge-case handling, missing error propagation, test/contract regressions.
- **Ignore**: P2/minor style, naming preferences, formatting, missing comments, or speculative refactors.

## Reporting Format (<= 20 lines)
- Verdict: `PASS` (no P0/P1 found) or `CHANGES_REQUESTED`
- Findings (omit if `PASS`): `- [P0|P1] <path>:<line> — <concrete failure mode & minimal fix>`
- Checks inspected/run: <commands and observed output>
```

---

## 3. Wrapper Contract & Command Examples

Default installed script paths (portable across machines):
- Windows: `~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.ps1`
- macOS / Linux: `~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.sh`

### CLI Contract Reference

| Purpose | `run-codex.ps1` (Windows `pwsh`) | `run-codex.sh` (macOS/Linux `bash`) | Notes / Defaults |
| :--- | :--- | :--- | :--- |
| Working directory | `-WorkDir <path>` | `--work-dir <path>` | Defaults to current directory |
| Task brief file | `-TaskFile <path>` | `--task-file <path>` | Mutually exclusive / combined input with prompt |
| Inline prompt | `-Prompt <text>` | `--prompt <text>` | Short instructions or follow-ups |
| Sandbox policy | `-Sandbox <policy>` | `--sandbox <policy>` | `read-only` \| `workspace-write` \| `danger-full-access` (default: `read-only`) |
| Execution mode | `-Mode <mode>` | `--mode <mode>` | `code` \| `computer-use` (default: `code`) |
| Resume session | `-ResumeSessionId <id>` | `--resume <id>` | `<uuid>` \| `last` |
| Ephemeral session | `-Ephemeral` | `--ephemeral` | Skip saving Codex session history (wrapper still writes run logs to `OutputDir`); recommended for one-off read-only runs |
| Git worktree isolation | `-Worktree` | `--worktree` | Isolate concurrent write runs in separate Git worktrees |
| Read saved memories | `-ReadMemories` | `--read-memories` | Opt in to reading saved memories on fresh `exec` (default: disabled via `--no-read-memories`; ignored on `resume`) |
| Model override | `-Model <slug>` | `--model <slug>` | Defaults to `CODEX_WORKER_MODEL`; empty falls back to `~/.codex/config.toml` |
| Reasoning effort | `-ReasoningEffort <lvl>` | `--reasoning-effort <lvl>` | Passed via `--effort`; defaults to `CODEX_WORKER_REASONING_EFFORT` or `"medium"` (pass `""` to inherit `config.toml`) |
| Timeout | `-TimeoutSeconds <sec>` | `--timeout-seconds <sec>` | Default `600` (`0` disables). Terminates process tree with exit code `124` and outputs partial-changes hint |
| Log output dir | `-OutputDir <path>` | `--output-dir <path>` | Defaults to `CODEX_WORKER_OUTPUT_DIR`, else `<OS temp>/codex-worker-runs`; keep outside Git repos or gitignore `*.prompt.md`, `*.jsonl`, `*.stderr.log`, `*.summary.md` |
| Run label | `-RunName <name>` | `--run-name <name>` | Prefix for log filenames (default: `task`) |
| Usage help | `Get-Help ...` | `-h` \| `--help` | Print script usage |

### A. Read-Only Exploration / Architecture Review / Cross-Model Code Review

Always pass `-Ephemeral` / `--ephemeral` for one-off read-only runs so session history stays clean (omit it only if you plan to resume and dig deeper). For cross-model Code Review or subtle root-cause investigation, add `-ReasoningEffort high` / `--reasoning-effort high` and use the P0/P1-only Review template above.

Windows (`pwsh`):
```powershell
pwsh -NoProfile -File "~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.ps1" `
  -WorkDir "<project-dir>" `
  -Mode code -Sandbox read-only -ReasoningEffort high -RunName "review" -Ephemeral `
  -TaskFile "<task-brief-path>"
```

macOS / Linux (`bash`):
```bash
bash ~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.sh \
  --work-dir "<project-dir>" \
  --mode code --sandbox read-only --reasoning-effort high --run-name "review" --ephemeral \
  --task-file "<task-brief-path>"
```

### B. Feature Implementation / Refactoring / Test-Fix Loops

Use `-Worktree` / `--worktree` whenever dispatching multiple Codex workers concurrently against the same Git repository to prevent edit collisions.

Windows (`pwsh`):
```powershell
pwsh -NoProfile -File "~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.ps1" `
  -WorkDir "<project-dir>" `
  -Mode code -Sandbox workspace-write -RunName "impl" `
  -TaskFile "<task-brief-path>"
```

macOS / Linux (`bash`):
```bash
bash ~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.sh \
  --work-dir "<project-dir>" \
  --mode code --sandbox workspace-write --run-name "impl" \
  --task-file "<task-brief-path>"
```

### C. Windows Native Desktop GUI Automation (Computer Use)

Use **only** for native desktop applications when no web page, CLI, or API exists (use Antigravity's built-in browser subagent for web pages). Ensure the **Codex Desktop App is running** before invoking `computer-use` mode.

```powershell
pwsh -NoProfile -File "~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.ps1" `
  -WorkDir "<work-dir>" `
  -Mode computer-use -Sandbox workspace-write -RunName "cua" `
  -TaskFile "<task-brief-path>"
```

### D. Same-Session Rework / Follow-Up

Only use `-ResumeSessionId` / `--resume` for short, immediate follow-ups on a compact session (1–2 quick tweaks). If the session has already grown long, gone through multiple rework rounds, or timed out (`exit_code: 124`), start a **fresh session** with the Compact Task Brief Template pointing to the exact files and remaining errors.

Windows (`pwsh`):
```powershell
pwsh -NoProfile -File "~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.ps1" `
  -WorkDir "<project-dir>" `
  -Mode code -Sandbox workspace-write `
  -ResumeSessionId "<session_id>" `
  -Prompt "<follow-up instructions or extra verification>"
```

macOS / Linux (`bash`):
```bash
bash ~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.sh \
  --work-dir "<project-dir>" \
  --mode code --sandbox workspace-write \
  --resume "<session_id>" \
  --prompt "<follow-up instructions or extra verification>"
```

---

## 4. Troubleshooting

- **Codex CLI authentication, API, or network/gateway errors** (e.g., unauthenticated session, invalid credentials, or unreachable custom base URL / local proxy configured in `~/.codex/config.toml`): Stop retrying immediately and ask the user to verify `codex login`, `OPENAI_API_KEY`, or their configured model provider/proxy service.
- **`computer-use` mode fails with `node_repl` or `SKY_CUA_NATIVE_PIPE` pipe timeout**: The Windows Codex Desktop App is not running or its desktop bridge is not ready. Ask the user to open or restart the Codex Desktop App and retry.
- **Windows elevated sandbox errors (`CreateProcessWithLogonW failed: 267 (ERROR_DIRECTORY)` or Git config permission failures)**: Error `267` usually occurs when a JS `exec` tool call receives an unescaped single-backslash Windows path (e.g., `D:\Workbench\...` parsed as `D:Workbench...`) or an invalid directory. `run-codex.ps1` automatically appends a forward-slash `workdir` runtime note on fresh Windows `code` sessions, injects sandbox-safe Git overrides (`GIT_CONFIG_GLOBAL="NUL"`, `safe.directory="*"`, `core.quotepath="false"`, `core.excludesFile=""`), and counts `267` hits in diagnostics. If `267` still appears, verify the target directory exists and avoid ambiguous raw backslash paths in the brief.
- **Timeout (`exit_code: 124`, `timed_out: true`)**: The wrapper terminated the Codex process tree after `-TimeoutSeconds` / `--timeout-seconds` (default `600`). Check the `=== TIMEOUT ===` section and run `git status --short` / `git diff --stat` to inspect partial edits already written to disk; keep valid work and dispatch a **fresh** scoped brief for the remaining delta (or raise the timeout only when justified).
- **Wrapper exits non-zero with an empty summary**: Inspect the tail of `stderr_log` and error events in `jsonl_log` (at the paths printed by the wrapper) to diagnose the root cause before reporting to the user. Redact local paths (`work_dir`, `codex_home`, log paths), `session_id`, and raw diagnostic snippets before sharing logs externally.
