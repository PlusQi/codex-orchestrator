#!/usr/bin/env bash
set -euo pipefail

# Context-firewall wrapper around local OpenAI Codex CLI (codex exec / codex exec resume).

WORK_DIR="$(pwd)"
TASK_FILE=""
PROMPT=""
SANDBOX="read-only"
MODE="code"
RESUME_SESSION_ID=""
EPHEMERAL=0
WORKTREE=0
READ_MEMORIES=0
MODEL="${CODEX_WORKER_MODEL:-}"
REASONING_EFFORT="${CODEX_WORKER_REASONING_EFFORT:-medium}"
OUTPUT_DIR="${CODEX_WORKER_OUTPUT_DIR:-${TMPDIR:-/tmp}/codex-worker-runs}"
RUN_NAME="task"
TIMEOUT_SECONDS=600

usage() {
    cat <<'EOF'
Usage: run-codex.sh [OPTIONS]

Context-firewall wrapper around OpenAI Codex CLI (`codex exec` / `codex exec resume`).

Options:
  --work-dir <dir>           Working directory (default: current directory)
  --task-file <file>         Path to UTF-8 task prompt markdown file
  --prompt <text>            Inline task prompt text
  --sandbox <mode>           Sandbox mode: read-only | workspace-write | danger-full-access (default: read-only)
  --mode <mode>              Run mode: code | computer-use (default: code)
  --resume <id|last>         Resume existing session UUID or "last"
  --ephemeral                Pass --ephemeral to codex
  --worktree                 Pass --worktree to codex
  --read-memories            Allow reading saved memories on fresh exec (default: disabled via --no-read-memories)
  --model <slug>             Model override (default: $CODEX_WORKER_MODEL or config.toml)
  --reasoning-effort <level> Reasoning effort override (default: $CODEX_WORKER_REASONING_EFFORT or medium; pass "" to inherit config.toml)
  --output-dir <dir>         Directory for run logs (default: $CODEX_WORKER_OUTPUT_DIR or $TMPDIR/codex-worker-runs)
  --run-name <name>          Run name prefix (default: task)
  --timeout-seconds <sec>    Timeout in seconds, 0..86400 (default: 600; 0 disables)
  -h, --help                 Show this help message
EOF
}

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

require_arg() {
    if [[ $# -lt 2 || -z "${2+x}" ]]; then
        die "Option $1 requires a value."
    fi
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --work-dir)
            require_arg "$@"
            WORK_DIR="$2"
            shift 2
            ;;
        --task-file)
            require_arg "$@"
            TASK_FILE="$2"
            shift 2
            ;;
        --prompt)
            require_arg "$@"
            PROMPT="$2"
            shift 2
            ;;
        --sandbox)
            require_arg "$@"
            SANDBOX="$2"
            shift 2
            ;;
        --mode)
            require_arg "$@"
            MODE="$2"
            shift 2
            ;;
        --resume)
            require_arg "$@"
            RESUME_SESSION_ID="$2"
            shift 2
            ;;
        --ephemeral)
            EPHEMERAL=1
            shift
            ;;
        --worktree)
            WORKTREE=1
            shift
            ;;
        --read-memories)
            READ_MEMORIES=1
            shift
            ;;
        --model)
            if [[ $# -lt 2 ]]; then
                die "Option $1 requires a value."
            fi
            MODEL="$2"
            shift 2
            ;;
        --reasoning-effort)
            if [[ $# -lt 2 ]]; then
                die "Option $1 requires a value."
            fi
            REASONING_EFFORT="$2"
            shift 2
            ;;
        --output-dir)
            require_arg "$@"
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --run-name)
            require_arg "$@"
            RUN_NAME="$2"
            shift 2
            ;;
        --timeout-seconds)
            require_arg "$@"
            TIMEOUT_SECONDS="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "Unknown option: $1 (use --help for usage)"
            ;;
    esac
done

case "$SANDBOX" in
    read-only|workspace-write|danger-full-access) ;;
    *) die "Invalid --sandbox value: $SANDBOX (expected read-only, workspace-write, or danger-full-access)" ;;
esac

case "$MODE" in
    code|computer-use) ;;
    *) die "Invalid --mode value: $MODE (expected code or computer-use)" ;;
esac

if [[ ! "$TIMEOUT_SECONDS" =~ ^[0-9]+$ ]] || (( TIMEOUT_SECONDS < 0 || TIMEOUT_SECONDS > 86400 )); then
    die "Invalid --timeout-seconds value: $TIMEOUT_SECONDS (expected integer in 0..86400)"
fi

# 1. Validate WorkDir and task input
if [[ ! -d "$WORK_DIR" ]]; then
    die "WorkDir does not exist or is not a directory: $WORK_DIR"
fi
RESOLVED_WORK_DIR="$(cd "$WORK_DIR" && pwd -P)"

PROMPT_TEXT=""
if [[ -n "${TASK_FILE// /}" ]]; then
    if [[ ! -f "$TASK_FILE" ]]; then
        die "TaskFile not found: $TASK_FILE"
    fi
    PROMPT_TEXT="$(cat "$TASK_FILE")"
elif [[ -n "${PROMPT//[$' \t\r\n']/}" ]]; then
    PROMPT_TEXT="$PROMPT"
else
    die "Either --task-file or --prompt must be provided."
fi

if [[ -z "${PROMPT_TEXT//[$' \t\r\n']/}" ]]; then
    die "Resolved prompt text is empty."
fi

# 2. Prepare run output directory and log files
mkdir -p "$OUTPUT_DIR"
RESOLVED_OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd -P)"

SAFE_RUN_NAME="$(printf '%s' "$RUN_NAME" | sed -E 's/[^a-zA-Z0-9_-]+/-/g; s/^-+//; s/-+$//')"
if [[ -z "$SAFE_RUN_NAME" ]]; then
    SAFE_RUN_NAME="task"
fi

RAND_HEX="$(printf '%04x%02x' "$RANDOM" "$((RANDOM % 256))")"
if [[ -r /dev/urandom ]] && command -v od >/dev/null 2>&1; then
    RAND_HEX="$(od -An -N3 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n' || printf '%s' "$RAND_HEX")"
fi
PREFIX="$(date +%Y%m%d-%H%M%S)-${SAFE_RUN_NAME}-${RAND_HEX:0:6}"

PROMPT_FILE="${RESOLVED_OUTPUT_DIR}/${PREFIX}.prompt.md"
JSONL_FILE="${RESOLVED_OUTPUT_DIR}/${PREFIX}.jsonl"
STDERR_FILE="${RESOLVED_OUTPUT_DIR}/${PREFIX}.stderr.log"
SUMMARY_FILE="${RESOLVED_OUTPUT_DIR}/${PREFIX}.summary.md"

if [[ -n "${TASK_FILE// /}" ]]; then
    cp "$TASK_FILE" "$PROMPT_FILE"
else
    printf '%s' "$PROMPT_TEXT" > "$PROMPT_FILE"
fi

# 3. Resolve CODEX_HOME, executable and build Codex CLI arguments
EFFECTIVE_CODEX_HOME="${CODEX_HOME:-${HOME}/.codex}"

CODEX_BIN="$(command -v codex || true)"
if [[ -z "$CODEX_BIN" ]]; then
    die "Codex CLI ('codex') not found in PATH."
fi

CODEX_ARGS=("exec")
if [[ -n "${RESUME_SESSION_ID// /}" ]]; then
    CODEX_ARGS+=("resume")
fi
CODEX_ARGS+=("-c" 'approval_policy="never"')
if [[ -n "${RESUME_SESSION_ID// /}" ]]; then
    CODEX_ARGS+=("-c" "sandbox_mode=\"${SANDBOX}\"")
fi
if [[ "$MODE" == "code" ]]; then
    CODEX_ARGS+=("-c" "mcp_servers.node_repl.enabled=false")
fi
if [[ -z "${RESUME_SESSION_ID// /}" && "$READ_MEMORIES" -eq 0 ]]; then
    CODEX_ARGS+=("--no-read-memories")
fi
if [[ -n "${MODEL// /}" ]]; then
    CODEX_ARGS+=("-m" "$MODEL")
fi
if [[ -n "${REASONING_EFFORT// /}" ]]; then
    CODEX_ARGS+=("--effort" "$REASONING_EFFORT")
fi
if [[ -z "${RESUME_SESSION_ID// /}" ]]; then
    CODEX_ARGS+=("-s" "$SANDBOX" "-C" "$RESOLVED_WORK_DIR")
fi
if [[ "$EPHEMERAL" -eq 1 ]]; then
    CODEX_ARGS+=("--ephemeral")
fi
if [[ "$WORKTREE" -eq 1 ]]; then
    CODEX_ARGS+=("--worktree")
fi
CODEX_ARGS+=("--skip-git-repo-check" "--json" "-o" "$SUMMARY_FILE")
if [[ -n "${RESUME_SESSION_ID// /}" ]]; then
    if [[ "$RESUME_SESSION_ID" == "last" ]]; then
        CODEX_ARGS+=("--last")
    else
        CODEX_ARGS+=("$RESUME_SESSION_ID")
    fi
fi
CODEX_ARGS+=("-")

# 4. Run Codex child process with UTF-8 stdin, timeout watchdog, and separate log capture
kill_process_tree() {
    local target_pid="$1"
    local sig="${2:-TERM}"
    local child_pids=""
    if command -v pgrep >/dev/null 2>&1; then
        child_pids="$(pgrep -P "$target_pid" 2>/dev/null || true)"
    elif command -v ps >/dev/null 2>&1; then
        child_pids="$(ps -eo pid=,ppid= 2>/dev/null | awk -v p="$target_pid" '$2 == p { print $1 }' || true)"
    fi
    local cpid
    for cpid in $child_pids; do
        kill_process_tree "$cpid" "$sig"
    done
    kill "-$sig" "$target_pid" 2>/dev/null || true
}

TIMED_OUT=0
TIMEOUT_MARKER="${RESOLVED_OUTPUT_DIR}/${PREFIX}.timedout"
rm -f "$TIMEOUT_MARKER"

set +e
(
    cd "$RESOLVED_WORK_DIR"
    exec "$CODEX_BIN" "${CODEX_ARGS[@]}" < "$PROMPT_FILE" > "$JSONL_FILE" 2> "$STDERR_FILE"
) &
CODEX_PID=$!

WATCHDOG_PID=""
if [[ "$TIMEOUT_SECONDS" -gt 0 ]]; then
    (
        SLEEP_PID=""
        trap 'if [[ -n "$SLEEP_PID" ]]; then kill "$SLEEP_PID" 2>/dev/null || true; fi; exit 0' TERM INT
        sleep "$TIMEOUT_SECONDS" &
        SLEEP_PID=$!
        wait "$SLEEP_PID" 2>/dev/null || exit 0
        if kill -0 "$CODEX_PID" 2>/dev/null; then
            printf '1\n' > "$TIMEOUT_MARKER"
            kill_process_tree "$CODEX_PID" TERM
            sleep 2 &
            SLEEP_PID=$!
            wait "$SLEEP_PID" 2>/dev/null || true
            if kill -0 "$CODEX_PID" 2>/dev/null; then
                kill_process_tree "$CODEX_PID" KILL
            fi
        fi
    ) </dev/null >/dev/null 2>&1 &
    WATCHDOG_PID=$!
fi

wait "$CODEX_PID"
EXIT_CODE=$?

if [[ -n "$WATCHDOG_PID" ]]; then
    kill "$WATCHDOG_PID" 2>/dev/null || true
    wait "$WATCHDOG_PID" 2>/dev/null || true
fi
set -e

if [[ -f "$TIMEOUT_MARKER" ]]; then
    TIMED_OUT=1
    EXIT_CODE=124
    rm -f "$TIMEOUT_MARKER"
fi

has_python3() {
    command -v python3 >/dev/null 2>&1 && python3 -c 'import sys' >/dev/null 2>&1
}

extract_session_id() {
    local jsonl_path="$1"
    local stderr_path="$2"
    local sid=""

    if [[ -f "$jsonl_path" ]]; then
        if command -v jq >/dev/null 2>&1; then
            sid="$(jq -R -r 'fromjson? | (.thread_id // .session_id // .thread.id // .session.id // empty)' "$jsonl_path" 2>/dev/null | grep -m1 -E '.+' || true)"
        elif has_python3; then
            sid="$(python3 - "$jsonl_path" <<'PY' 2>/dev/null || true
import json, sys
with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if not isinstance(obj, dict):
            continue
        for k in ("thread_id", "session_id"):
            val = obj.get(k)
            if isinstance(val, str) and val.strip():
                print(val.strip())
                sys.exit(0)
        for k in ("thread", "session"):
            sub = obj.get(k)
            if isinstance(sub, dict):
                val = sub.get("id")
                if isinstance(val, str) and val.strip():
                    print(val.strip())
                    sys.exit(0)
PY
)"
        else
            sid="$(grep -E '"(thread_id|session_id)"' "$jsonl_path" 2>/dev/null | head -n 1 | sed -E 's/.*"((thread_id|session_id))"[[:space:]]*:[[:space:]]*"([^"]+)".*/\3/' || true)"
            if [[ -z "$sid" ]]; then
                sid="$(grep -E '"(thread|session)"[[:space:]]*:[[:space:]]*\{[^}]*"id"' "$jsonl_path" 2>/dev/null | head -n 1 | sed -E 's/.*"id"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/' || true)"
            fi
        fi
    fi

    if [[ -n "$sid" ]]; then
        printf '%s' "$sid"
        return 0
    fi

    local uuid_re='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
    local p
    for p in "$jsonl_path" "$stderr_path"; do
        if [[ -f "$p" ]]; then
            sid="$(grep -Eo -m1 "$uuid_re" "$p" 2>/dev/null | head -n 1 || true)"
            if [[ -n "$sid" ]]; then
                printf '%s' "$sid"
                return 0
            fi
        fi
    done

    printf ''
}

extract_error_events() {
    local jsonl_path="$1"
    if [[ ! -f "$jsonl_path" ]]; then
        return 0
    fi
    if command -v jq >/dev/null 2>&1; then
        jq -R -c 'select(length > 0) | . as $raw | (try fromjson catch null) as $obj | select($obj != null and ($obj.type == "error" or $obj.type == "turn.failed" or $obj.type == "response.failed")) | $raw' "$jsonl_path" 2>/dev/null | tail -n 10 || true
    elif has_python3; then
        python3 - "$jsonl_path" <<'PY' 2>/dev/null || true
import json, sys
events = []
with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as f:
    for line in f:
        raw = line.rstrip("\r\n")
        if not raw.strip():
            continue
        try:
            obj = json.loads(raw)
        except Exception:
            continue
        if isinstance(obj, dict) and obj.get("type") in ("error", "turn.failed", "response.failed"):
            events.append(raw)
for ev in events[-10:]:
    print(ev)
PY
    else
        grep -E '"type"[[:space:]]*:[[:space:]]*"(error|turn\.failed|response\.failed)"' "$jsonl_path" 2>/dev/null | tail -n 10 || true
    fi
}

extract_agent_messages() {
    local jsonl_path="$1"
    if [[ ! -f "$jsonl_path" ]]; then
        return 0
    fi
    if command -v jq >/dev/null 2>&1; then
        jq -R -r '
            select(length > 0)
            | (try fromjson catch null) as $obj
            | select($obj != null and $obj.type == "item.completed" and ($obj.item.type? == "agent_message") and (($obj.item.text? // "") | tostring | gsub("^[[:space:]]+|[[:space:]]+$"; "") | length > 0))
            | ($obj.item.text | tostring | gsub("^[[:space:]]+|[[:space:]]+$"; ""))
            | if length > 500 then .[0:500] + "..." else . end
        ' "$jsonl_path" 2>/dev/null | tail -n 2 || true
    elif has_python3; then
        python3 - "$jsonl_path" <<'PY' 2>/dev/null || true
import json, sys
msgs = []
with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as f:
    for line in f:
        raw = line.strip()
        if not raw:
            continue
        try:
            obj = json.loads(raw)
        except Exception:
            continue
        if not isinstance(obj, dict) or obj.get("type") != "item.completed":
            continue
        item = obj.get("item")
        if not isinstance(item, dict) or item.get("type") != "agent_message":
            continue
        text = item.get("text")
        if not isinstance(text, str):
            continue
        msg = text.strip()
        if not msg:
            continue
        if len(msg) > 500:
            msg = msg[:500] + "..."
        msgs.append(msg)
for m in msgs[-2:]:
    print(m)
PY
    else
        awk '
            /"type"[[:space:]]*:[[:space:]]*"item\.completed"/ && /"type"[[:space:]]*:[[:space:]]*"agent_message"/ {
                line = $0
                pos = index(line, "\"text\"")
                if (pos == 0) next
                s = substr(line, pos + 6)
                sub(/^[[:space:]]*:[[:space:]]*"/, "", s)
                out = ""
                esc = 0
                for (i = 1; i <= length(s); i++) {
                    c = substr(s, i, 1)
                    if (esc) {
                        if (c == "n") out = out "\n"
                        else if (c == "r") out = out "\r"
                        else if (c == "t") out = out "\t"
                        else out = out c
                        esc = 0
                    } else if (c == "\\") {
                        esc = 1
                    } else if (c == "\"") {
                        break
                    } else {
                        out = out c
                    }
                }
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", out)
                if (length(out) > 0) {
                    if (length(out) > 500) out = substr(out, 1, 500) "..."
                    msgs[++n] = out
                }
            }
            END {
                start = n > 2 ? n - 1 : 1
                for (i = start; i <= n; i++) print msgs[i]
            }
        ' "$jsonl_path" 2>/dev/null || true
    fi
}

# 5. Extract session_id and emit compact context-firewall output
SESSION_ID="$(extract_session_id "$JSONL_FILE" "$STDERR_FILE")"
EFFECTIVE_MODEL="${MODEL}"
if [[ -z "${EFFECTIVE_MODEL// /}" ]]; then
    EFFECTIVE_MODEL="(from config.toml)"
fi

printf '%s\n' "=== CODEX RUN RESULT ==="
printf 'exit_code: %s\n' "$EXIT_CODE"
printf 'mode: %s\n' "$MODE"
printf 'model: %s\n' "$EFFECTIVE_MODEL"
if [[ -n "${REASONING_EFFORT// /}" ]]; then
    printf 'reasoning_effort: %s\n' "$REASONING_EFFORT"
fi
printf 'timeout_seconds: %s\n' "$TIMEOUT_SECONDS"
if [[ "$TIMED_OUT" -eq 1 ]]; then
    printf 'timed_out: true\n'
fi
printf 'sandbox: %s\n' "$SANDBOX"
printf 'work_dir: %s\n' "$RESOLVED_WORK_DIR"
printf 'codex_home: %s\n' "$EFFECTIVE_CODEX_HOME"
printf 'session_id: %s\n' "$SESSION_ID"
printf 'summary_file: %s\n' "$SUMMARY_FILE"
printf 'jsonl_log: %s\n' "$JSONL_FILE"
printf 'stderr_log: %s\n' "$STDERR_FILE"
printf '\n'
printf '%s\n' "=== SUMMARY ==="

HAS_SUMMARY=0
if [[ -f "$SUMMARY_FILE" ]]; then
    # Normalize leading/trailing whitespace cleanly (BSD/macOS sed-safe)
    if has_python3; then
        SUMMARY_TRIMMED="$(python3 - "$SUMMARY_FILE" <<'PY'
import sys
with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as f:
    text = f.read().strip()
sys.stdout.write(text)
PY
)"
    else
        SUMMARY_TRIMMED="$(awk '
            { lines[NR] = $0 }
            END {
                start = 1
                while (start <= NR && lines[start] ~ /^[[:space:]]*$/) start++
                end = NR
                while (end >= start && lines[end] ~ /^[[:space:]]*$/) end--
                if (start <= end) {
                    sub(/^[[:space:]]+/, "", lines[start])
                    sub(/[[:space:]]+$/, "", lines[end])
                }
                for (i = start; i <= end; i++) {
                    if (i > start) printf "\n"
                    printf "%s", lines[i]
                }
            }
        ' "$SUMMARY_FILE")"
    fi

    if [[ -n "${SUMMARY_TRIMMED//[$' \t\r\n']/}" ]]; then
        HAS_SUMMARY=1
        SUMMARY_LEN="$(printf '%s' "$SUMMARY_TRIMMED" | wc -m | tr -d '[:space:]')"
        if [[ "$SUMMARY_LEN" -gt 6000 ]]; then
            if has_python3; then
                python3 - "$SUMMARY_TRIMMED" <<'PY'
import sys
sys.stdout.write(sys.argv[1][:6000])
PY
                printf '\n\n... [truncated to 6000 chars; full summary at %s]\n' "$SUMMARY_FILE"
            else
                printf '%s\n\n... [truncated to 6000 chars; full summary at %s]\n' "${SUMMARY_TRIMMED:0:6000}" "$SUMMARY_FILE"
            fi
        else
            printf '%s\n' "$SUMMARY_TRIMMED"
        fi
    fi
fi

if [[ "$HAS_SUMMARY" -eq 0 ]]; then
    printf '%s\n' "(empty summary file)"
fi

if [[ "$TIMED_OUT" -eq 1 ]]; then
    printf '\n'
    printf '%s\n' "=== TIMEOUT ==="
    printf 'Execution exceeded %s seconds; the Codex process tree was terminated (exit_code: 124).\n' "$TIMEOUT_SECONDS"
    printf "Partial edits may already exist in %s. Inspect 'git status --short' / 'git diff --stat' before retrying or continuing with a scoped brief.\n" "$RESOLVED_WORK_DIR"
    if command -v git >/dev/null 2>&1; then
        INSIDE_GIT="$(git -C "$RESOLVED_WORK_DIR" rev-parse --is-inside-work-tree 2>/dev/null || true)"
        if [[ "$INSIDE_GIT" == "true" ]]; then
            GIT_CHANGES="$(git -C "$RESOLVED_WORK_DIR" status --short 2>/dev/null || true)"
            if [[ -n "$GIT_CHANGES" ]]; then
                printf '%s\n' "--- Detected partial git changes (up to 30 lines) ---"
                printf '%s\n' "$GIT_CHANGES" | head -n 30
            else
                printf '%s\n' "(no uncommitted git changes detected)"
            fi
        fi
    fi
fi

if [[ "$EXIT_CODE" -ne 0 || "$HAS_SUMMARY" -eq 0 ]]; then
    printf '\n'
    printf '%s\n' "=== DIAGNOSTICS (failure or empty summary) ==="
    ERROR_EVENTS="$(extract_error_events "$JSONL_FILE")"
    if [[ -n "$ERROR_EVENTS" ]]; then
        printf '%s\n' "--- JSONL Error Events ---"
        printf '%s\n' "$ERROR_EVENTS"
    fi
    if [[ -s "$STDERR_FILE" ]]; then
        printf '%s\n' "--- Stderr (last 30 lines) ---"
        tail -n 30 "$STDERR_FILE"
    fi
    AGENT_MESSAGES="$(extract_agent_messages "$JSONL_FILE")"
    if [[ -n "$AGENT_MESSAGES" ]]; then
        printf '%s\n' "--- Last Agent Commentary (up to 2) ---"
        printf '%s\n' "$AGENT_MESSAGES"
    fi
fi

exit "$EXIT_CODE"
