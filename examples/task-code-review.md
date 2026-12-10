## Goal & Context
Perform an independent, cross-model code review of the current uncommitted changes (or target branch diff) in this repository before committing or opening a pull request. Focus on correctness, edge cases, security/sanitization risks, error handling, and test coverage.

## Scope & Constraints
- Working directory: `<path-to-repository>`
- Allowed modifications: **Do NOT modify any files** (strictly read-only review)
- Prohibited actions: Do not stage, commit, checkout, reset, or alter local configuration or dependencies

## Required Verification
- Inspect `git status --short` and `git diff` (or `git diff main...HEAD` if reviewing a branch)
- Run the existing test suite or linter in read-only / non-destructive mode if available (e.g., `<test-command>`) and record the exact pass/fail output

## Reporting Format (Required, <= 25 lines)
Output only a concise structured summary:
1. Verdict / overall assessment (1-2 sentences)
2. Findings by severity (`High` / `Medium` / `Low`), each with `file:line` and actionable fix
3. Verification commands run and observed results (pass/fail counts)
4. Open risks or items needing human decision (write "None" if none)
