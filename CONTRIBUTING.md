# Contributing to Codex Orchestrator

Thank you for helping improve **Codex Orchestrator**! Please follow the guidelines below when developing and submitting pull requests.

## Local Development Setup

Link your working copy directly into Antigravity's plugins directory so edits to `rules/`, `skills/`, or `scripts/` take effect immediately:

**Windows (PowerShell 7+):**
```powershell
pwsh -NoProfile -File scripts/install.ps1 -Link -Force
```

**macOS / Linux (Bash):**
```bash
bash scripts/install.sh --link --force
```

> Using `-Link` / `--link` creates a directory junction or symlink pointing back to your cloned repo instead of copying files.

## Running Offline Tests

Run the offline wrapper test suite after any change to `run-codex.ps1`, `run-codex.sh`, or task handling:

```powershell
pwsh -NoProfile -File tests/test-run-codex.ps1
```

All tests use a local mock `codex` executable and do not require network access or API credentials.

## Line Endings (`.gitattributes`)

- Shell scripts (`*.sh`) **must** preserve `LF` (`\n`) line endings so they execute cleanly on macOS, Linux, and WSL.
- PowerShell scripts (`*.ps1`) and Markdown files use the `.gitattributes` rules configured in the repository root.
- Before committing, verify `git diff --check` reports no trailing whitespace or line-ending mismatches on `.sh` files.

## Sanitization Checks

Before opening a PR, verify that your changes contain **no** personal paths, local machine addresses, private usernames, internal model/gateway identifiers, or hardcoded environment-specific CLI versions:

```powershell
# Example quick grep check across tracked/modified files
git grep -nE "([A-Za-z]:\\\\Users\\\\|/Users/|/home/|127\.0\.0\.1|localhost:[0-9]+)"

# Verify commit authorship and committer emails before pushing publicly
git log --format="%an <%ae> | %cn <%ce>"
```

Keep all defaults generic (such as OS temp directories and environment-variable overrides) and keep `plugin.json`, `SKILL.md`, and docs portable across Windows, macOS, and Linux.

## Pull Request Checklist

- [ ] Linked and manually verified changes (if modifying plugin rules, skills, or scripts).
- [ ] `pwsh -NoProfile -File tests/test-run-codex.ps1` passes with zero failures.
- [ ] All `.sh` files retain `LF` line endings per `.gitattributes`.
- [ ] Documentation (`README.md` / `README.zh-CN.md`) updated if CLI flags, environment variables, or behavior changed.
- [ ] Sanitization check passed with no personal paths, secrets, or hardcoded internal endpoints.
