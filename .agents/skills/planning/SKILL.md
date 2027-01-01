---
name: planning
description: >-
  Write and execute multi-phase plans in plans/ (overview plus phase files,
  fresh subagent per phase, status tracking) and handle TODO.md items. Use
  when asked to plan work, to run or resume a plan or one of its phases, or
  when the prompt references a TODO.md item.
---

# Planning (`planning`)

## Plan Layout
- Plans live in `plans/`: overview `plans/<name>.md` linking verifiable phase
  files `plans/<name>-01.md` ... `-NN.md`, sized to fit context.
- Do not read `plans/archive/` unless the user asks for it.
- Limit text files line length to 80 columns.

## Writing a Plan
- Ask about missing or unclear info; for multiple options, recommend one.

## Executing a Plan
- Run each phase in a fresh subagent given only its phase file.
- Update the overview's status after each phase.
- During execution put new findings, caveats, problems that can be postponed
  into TODO.md if they are not necessary for next phases of the same plan.
- When the whole plan is implemented, put its files to plans/archive
- Update ARCHITECTURE.md to reflect architecture changes.

## TODO.md
- If the prompt references a `TODO.md` item, remove it when done; otherwise
  propose a `TODO.md` update in the plan.
