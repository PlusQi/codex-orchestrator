#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="${HOME}/.gemini/config/plugins/codex-orchestrator"
LINK=0
FORCE=0

usage() {
    cat <<'EOF'
Usage: install.sh [OPTIONS]

Install or symlink the codex-orchestrator plugin into Antigravity's plugins directory.

Options:
  --target-dir <dir>   Target installation path (default: $HOME/.gemini/config/plugins/codex-orchestrator)
  --link               Create a symlink to the repository root instead of copying files
  --force              Overwrite existing target directory or symlink
  -h, --help           Show this help message
EOF
}

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --target-dir)
            if [[ $# -lt 2 || -z "${2+x}" ]]; then
                die "Option --target-dir requires a value."
            fi
            TARGET_DIR="$2"
            shift 2
            ;;
        --link)
            LINK=1
            shift
            ;;
        --force)
            FORCE=1
            shift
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

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd -P)"

if [[ ! -d "${REPO_ROOT}/skills" ]]; then
    die "Invalid plugin repository root (missing skills/ directory): ${REPO_ROOT}"
fi

if [[ -e "$TARGET_DIR" || -L "$TARGET_DIR" ]]; then
    if [[ "$FORCE" -ne 1 ]]; then
        die "Target already exists: ${TARGET_DIR}. Re-run with --force to overwrite."
    fi
    if [[ -L "$TARGET_DIR" ]]; then
        rm -f "$TARGET_DIR"
    else
        rm -rf "$TARGET_DIR"
    fi
fi

mkdir -p "$(dirname "$TARGET_DIR")"

if [[ "$LINK" -eq 1 ]]; then
    ln -s "$REPO_ROOT" "$TARGET_DIR"
    printf 'Linked codex-orchestrator plugin: %s -> %s\n' "$TARGET_DIR" "$REPO_ROOT"
else
    mkdir -p "$TARGET_DIR"
    for item in plugin.json LICENSE README.md rules skills; do
        src="${REPO_ROOT}/${item}"
        if [[ -e "$src" ]]; then
            cp -R "$src" "${TARGET_DIR}/${item}"
        fi
    done
    find "$TARGET_DIR" -type f -name '*.sh' -exec chmod +x {} +
    printf 'Installed codex-orchestrator plugin to: %s\n' "$TARGET_DIR"
fi
