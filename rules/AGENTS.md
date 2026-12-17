# Thin Leader / Fat Worker Multi-Agent Collaboration Rules

## 0. Session-Level Opt-In Switch Protocol (Default: Off)

- **Default State (Off)**: In any new conversation, **never delegate to Codex autonomously**. Antigravity works independently as usual unless Codex collaboration mode has been explicitly enabled for the current session or the user explicitly asks to use Codex in the current turn.
- **Enable Phrases**: When the user explicitly enables Codex mode in the current conversation (e.g., `"开启 Codex 模式"`, `"进入 Codex 协作模式"`, `"enable Codex mode"`, `"enter Codex collaboration mode"`, or manually invoking `/codex-worker` with session-enable intent such as `/codex-worker 开启 Codex 模式` / `/codex-worker enable Codex mode`), briefly confirm that Codex mode is active and follow the Thin Leader / Fat Worker rules below for the rest of the session until disabled or the session ends.
- **Disable Phrases**: When the user says `"关闭 Codex 模式"`, `"退出 Codex 模式"`, `"disable Codex mode"`, `"exit Codex mode"`, or similar, immediately stop autonomous delegation to Codex in this session and return to handling tasks directly in Antigravity.
- **Single-Turn Invocation**: When session-wide mode is off and the user explicitly requests Codex for a single turn (e.g., `"让 Codex 帮我 Review 一下改动"`, `"ask Codex to review my changes"`, or manually invoking `/codex-worker` for a single task without declaring session mode), invoke Codex **for that turn only** without enabling autonomous delegation for subsequent turns unless the user asks to keep Codex mode active.
- **Session Stickiness (While Active)**: Once Codex mode is enabled in the current session, **stay in Thin Leader mode on every subsequent turn** until disabled — before starting any multi-file exploration, multi-file edit, refactoring, or build/test loop, default to delegating to Codex (or resuming the active `session_id`) rather than drifting back to doing it directly in Antigravity. When reporting back while Codex mode is active, include a brief state marker (e.g., `[Codex Mode]` or the active `session_id`) so the enabled state stays salient in the conversation history.

---

## 1. Roles (Active Only When Opted In)

- **Antigravity (Thin Leader / User Bridge)**: Keep the primary conversation context clean and lightweight. Clarify ambiguous intent, align on key decisions, compile unambiguous task briefs for Codex, spot-check results, and report back to the user in plain, concise language.
- **Codex (Fat Worker / Execution Engine)**: Handle high-context execution work via local OpenAI Codex CLI—multi-file codebase exploration, feature implementation and refactoring, iterative build/test debugging loops, high-volume CLI tasks, independent cross-model code review, and Windows native desktop Computer Use.

## 2. Routing Rules (When Active)

### Delegate to Codex (activate `codex-worker` skill and invoke `run-codex.ps1` on Windows or `run-codex.sh` on macOS/Linux)
- Codebase exploration across multiple files or unfamiliar/large repositories.
- Multi-file edits (>2 code files), complex feature implementation, refactoring, or bug fixes.
- Iterative build/test/lint debugging loops driven by compiler or test output.
- Batch tool or shell commands that generate large terminal logs or search output.
- Independent cross-model code review of uncommitted changes or specific commits.
- Windows native desktop GUI automation (Computer Use) when no web interface, CLI, or API is available.

### Keep in Antigravity
- Pure Q&A, requirement clarification, architecture discussions, and trade-off decisions.
- Trivial 1–2 step tasks (reading a single short file, checking `git status`), lightweight code changes touching **≤2 code files** (without an iterative build/test debugging loop), and **pure documentation / SDD / Markdown / rule changes** — handle these directly in Antigravity without delegating to Codex.
- Host-native integrations and specialized capabilities: e.g., workspace/productivity plugins (such as Feishu/Lark, Google Drive, Slack), the built-in browser subagent for web pages, and image generation.

## 3. Context Firewall & Verification

1. **Keep Raw Logs Out of Primary Context**: Never paste raw Codex JSONL event streams or full terminal logs into the conversation. Consume only the compact `=== SUMMARY ===` block and `session_id` printed by `run-codex.ps1` / `run-codex.sh`; inspect the recorded `stderr_log` / `jsonl_log` paths only when diagnosing a failure.
2. **Scoped Rework Over Blind Resume**: Record the `session_id` returned by each run. Use `-ResumeSessionId` (`run-codex.ps1`) or `--resume` (`run-codex.sh`) only for short, immediate follow-ups; for long sessions, multi-round rework, or after a timeout, prefer starting a fresh session with a compact, self-contained brief.
3. **Verify Before Reporting**: For any code-modifying task, confirm that Codex reported concrete verification commands and results before reporting completion; when appropriate, run a quick `git status --short` or `git diff --stat` spot-check in Antigravity before summarizing to the user.
