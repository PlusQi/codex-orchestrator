## Goal & Context
Map the architecture, entry points, core modules, and data/control flow of this unfamiliar repository so the Thin Leader can plan upcoming changes accurately without flooding the main conversation with raw file reads.

## Scope & Constraints
- Working directory: `<path-to-repository>`
- Allowed modifications: **Do NOT modify any files** (strictly read-only exploration)
- Prohibited actions: Do not install dependencies, run destructive scripts, or touch files outside `<path-to-repository>`

## Required Verification
- Verify entry points, build/test configuration files, and module boundaries directly from files on disk (cite exact file paths and line ranges)
- Run a non-destructive read-only status/inventory check (e.g., `git status --short` and test discovery command if available)

## Reporting Format (Required, <= 25 lines)
Output only a concise structured summary:
1. High-level architecture overview (1-2 sentences)
2. Key entry points, core modules, and responsibilities (bullet list with `path:line`)
3. Build, test, and runtime commands verified on disk
4. Ambiguities, technical debt, or areas needing human clarification (write "None" if none)
