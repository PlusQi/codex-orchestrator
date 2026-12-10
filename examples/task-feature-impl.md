## Goal & Context
Implement `<feature-name>` in `<target-module>` so that `<expected-behavior>`. Follow the existing repository conventions, keep changes tightly scoped, and verify everything passes before returning.

## Scope & Constraints
- Working directory: `<path-to-repository>`
- Allowed modifications: Only files under `<target-directory-or-file-list>` and its corresponding unit test files
- Prohibited actions: Do not upgrade dependencies, refactor unrelated modules, alter global configuration, or leave debug logging behind

## Required Verification
- Run the targeted unit/integration tests covering `<feature-name>` (e.g., `<test-command>`)
- Run the repository linter/typecheck and verify `git status --short` and `git diff --stat` show only intended files

## Reporting Format (Required, <= 25 lines)
Output only a concise structured summary:
1. Completion status and summary of implementation (1-2 sentences)
2. Modified or created files (bullet list with key symbol names or line ranges)
3. Verification commands executed and exact observed results (pass/fail counts)
4. Remaining risks or items requiring human confirmation (write "None" if none)
