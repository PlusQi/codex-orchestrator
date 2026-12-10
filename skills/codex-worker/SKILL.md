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
   - Model selection: `-Model` / `--model` defaults to `$env:CODEX_WORKER_MODEL` / `$CODEX_WORKER_MODEL` (if unset or empty, Codex falls back to `~/.codex/config.toml`). Reasoning effort defaults to `$env:CODEX_WORKER_REASONING_EFFORT` / `$CODEX_WORKER_REASONING_EFFORT`.
   - When calling `run_command`, set `WaitMsBeforeAsync` to `5000`–`10000` and `NotificationTimeoutSeconds` to `300`–`600`.
4. **Verify & Summarize**:
   - Read only the wrapper's `=== SUMMARY ===` output and `session_id`. Do **not** read `jsonl_log` into the primary conversation unless troubleshooting a failure.
   - For code changes, confirm Codex ran and reported specific build/test checks; run a quick `git status --short` or `git diff --stat` spot-check if needed.
   - Report the outcome, modified files, verification status, and any open decisions concisely to the user.
5. **Resume in the Same Session**: If the user requests follow-up tweaks or checks failed, resume the existing Codex session with `-ResumeSessionId <session_id>` (or `--resume <session_id>`), or `last`, so Codex keeps its prior context.

---

## 2. Structured Task Brief Template

Structure every non-trivial brief using these four sections (write the brief in English or match the user's/repo's language):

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
| Model override | `-Model <slug>` | `--model <slug>` | Defaults to `CODEX_WORKER_MODEL`; empty falls back to `~/.codex/config.toml` |
| Reasoning effort | `-ReasoningEffort <lvl>` | `--reasoning-effort <lvl>` | Defaults to `CODEX_WORKER_REASONING_EFFORT` |
| Log output dir | `-OutputDir <path>` | `--output-dir <path>` | Defaults to `CODEX_WORKER_OUTPUT_DIR`, else `<OS temp>/codex-worker-runs`; keep outside Git repos or gitignore `*.prompt.md`, `*.jsonl`, `*.stderr.log`, `*.summary.md` |
| Run label | `-RunName <name>` | `--run-name <name>` | Prefix for log filenames (default: `task`) |
| Usage help | `Get-Help ...` | `-h` \| `--help` | Print script usage |

### A. Read-Only Exploration / Architecture Review / Cross-Model Code Review

Always pass `-Ephemeral` / `--ephemeral` for one-off read-only runs so session history stays clean (omit it only if you plan to resume and dig deeper).

Windows (`pwsh`):
```powershell
pwsh -NoProfile -File "~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.ps1" `
  -WorkDir "<project-dir>" `
  -Mode code -Sandbox read-only -RunName "review" -Ephemeral `
  -TaskFile "<task-brief-path>"
```

macOS / Linux (`bash`):
```bash
bash ~/.gemini/config/plugins/codex-orchestrator/skills/codex-worker/scripts/run-codex.sh \
  --work-dir "<project-dir>" \
  --mode code --sandbox read-only --run-name "review" --ephemeral \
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
- **Wrapper exits non-zero with an empty summary**: Inspect the tail of `stderr_log` and error events in `jsonl_log` (at the paths printed by the wrapper) to diagnose the root cause before reporting to the user. Redact local paths (`work_dir`, `codex_home`, log paths), `session_id`, and raw diagnostic snippets before sharing logs externally.
