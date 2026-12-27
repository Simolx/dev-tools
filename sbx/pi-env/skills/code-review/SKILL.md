---
name: code-review
description: Review local changes, commits, or pull requests for defects and report findings with severity and evidence. Use when the user asks for a code review, PR review, or diff review, or before merging.
---

# Code review

## Steps

1. **Determine the scope.**
   - Workspace: `git diff` plus `git status --short` (staged, unstaged, untracked).
   - Range: `git diff <from>...<to>` or `git show <commit>`.
   - PR: `gh pr diff <number>` and `gh pr view <number> --comments` (or `gitcode pr` when reviewing GitCode).
   - For large changes, review file by file and keep a checklist.
2. **Read context.** Open the changed files and the callers/tests that depend on them. Check project instructions (`AGENTS.md`, `CLAUDE.md`) and relevant tests.
3. **Check the categories.**
   - Correctness: logic, edge cases, error handling, concurrency, state.
   - Security: trust boundaries, input validation, authz/authn, injection, secrets.
   - Compatibility: API contracts, migrations, backwards compatibility.
   - Tests: missing tests, flaky assumptions, whether tests prove the change.
   - Maintainability: duplication, naming, dead code, scope creep.
4. **Verify each finding.** Re-read the code and, when feasible, reproduce with a command or test. Do not report speculative issues without evidence.
5. **Report.** Order by severity: `blocker`, `major`, `minor`, `nit`. For each finding include:
   - severity and title
   - `file:line` (or range)
   - what is wrong and the concrete failure scenario
   - the smallest useful fix

Finish with a short summary: what is solid, what blocks merge, and what can follow up. Do not modify code unless the user asks; offer to fix the blockers/majors.
