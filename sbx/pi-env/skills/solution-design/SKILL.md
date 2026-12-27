---
name: solution-design
description: Turn a requirement into a reviewed solution design or ADR. Use when the user asks for requirements analysis, architecture or approach comparison, a design document, or before a large implementation.
---

# Solution design

Use this workflow for requirements analysis and solution design. Do not start implementing until the design is approved or the user explicitly asks for a quick fix.

## Steps

1. **Clarify the requirement.** Restate the goal, users, constraints, and success criteria. List what is unknown; ask at most the questions whose answers change the design.
2. **Inspect the current state.** Read the relevant code, configuration, and docs. Record facts with file paths or command output instead of assumptions.
3. **List 2-3 options.** For each option give: how it works, what it trades off, operational/maintenance cost, and risk. Drop options that contradict the constraints.
4. **Recommend one.** Explain why it fits better than the alternatives and what would make you change your mind.
5. **Write the design.** Use this structure:
   - Intent and background
   - Goals / non-goals / anti-goals
   - Constraints and verified facts
   - Options considered (with trade-offs)
   - Design (components, files, interfaces, data flow, error handling, security)
   - Verification plan
   - Risks and open questions
   - Implementation order
6. **Check it.** Re-read the design against each requirement; flag anything unverified and anything that would need a user decision.

## Output

Write the design to `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md` when the project uses that convention, or to the location the user names. Keep it concise and concrete; every command must state its effect.
