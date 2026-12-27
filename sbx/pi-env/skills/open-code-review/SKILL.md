---
name: open-code-review
description: Run OpenCodeReview (ocr) to review workspace changes, commits, or branches, filter its findings, and optionally apply fixes. Use when the user asks for OpenCodeReview/OCR review or wants a second automated review pass.
---

# Open Code Review (OCR)

Adapted from upstream agent CLI delegate/review commands (Apache-2.0, alibaba/open-code-review).

## When to use

Use when the user explicitly asks for OpenCodeReview/OCR, or when `ocr` is installed and a second automated review pass is useful. For ordinary local reviews, prefer the `code-review` skill first.

## Steps

1. **Check the CLI.** Run `ocr --version`; if missing, install with `npm install -g @alibaba-group/open-code-review`.
2. **Choose the mode.**
   - Workspace changes: `ocr review --audience agent`
   - Commit: `ocr review --audience agent --commit <hash>`
   - Range: `ocr review --audience agent --from <ref> --to <ref>`
   - Delegate mode (host agent reviews the files OCR selects): `ocr delegate preview --format json [--from <ref> [--to <ref>] | --commit <hash>]`, then `ocr delegate review ...`.
   - Add requirement context with `--background "<text>"` or `--background-file ./requirements.md` when the change is meant to implement a known requirement.
3. **Run and capture output.** Use a generous timeout (up to 5 minutes). Keep full stdout for evaluation.
4. **Filter and evaluate.** For every finding, check it against the actual code and tests. Keep only findings with a concrete failure scenario; drop false positives or style-only noise. Re-grade severity yourself.
5. **Fix (only when asked).** Apply the smallest fix for confirmed findings, then re-run the relevant tests and the review command to confirm the finding is gone.
6. **Report.** Summarize confirmed findings by severity with `file:line` and evidence, list what was filtered out and why, and report commands run and their real results.
