---
name: testing
description: Plan, write, and run tests for a change and report real results. Use when implementing a feature or bug fix, when the user asks to test or verify behavior, or before claiming work is complete.
---

# Testing

## Steps

1. **Understand the behavior.** Read the requirement, the code under test, and the existing test layout and commands (for example `pyproject.toml`, `package.json`, `Cargo.toml`, CI config).
2. **Write the test first when fixing or adding behavior.** Start with the smallest failing test that proves the expected behavior or reproduces the bug. Run it and confirm it fails for the right reason.
3. **Implement the minimal change** needed to make the test pass.
4. **Run the relevant tests** using the project's own runner (for example `poetry run pytest`, `npm test`, `cargo test`). Then run the broader suite when feasible.
5. **Cover edge cases** that the requirement implies: empty input, boundaries, errors, invalid data, permissions, concurrency where relevant.
6. **Report honestly.** Include the exact commands run and their results. If a test could not run or failed, say so with the output; never claim a check passed without running it.
