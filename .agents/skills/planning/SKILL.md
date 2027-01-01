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
  files `plans/<name>-01.md` ... `-NN.md`, sized to fit a single subagent's
  context.
- Use a short kebab-case `<name>`. Before creating a plan, list filenames in
  `plans/` and `plans/archive/` to ensure `<name>` does not already exist.
- Do not read file contents in `plans/archive/` unless the user asks (listing
  filenames for collision checks is allowed).
- Use relative links between overview and phase files (e.g. `<name>-01.md`)
  so links remain valid after archiving.
- Limit text and markdown files to 80 columns and 2-space indentation.

## Writing a Plan
- Ask about missing or unclear info; when multiple options exist, recommend
  one.
- Assume a planning request is only to write the plan, which may be executed
  later. Pause for user approval after writing the plan unless the user
  explicitly asks to execute immediately.
- **Overview (`plans/<name>.md`)** must include:
  - Goal, key architectural decisions, and constraints.
  - Ordered phase table linking each phase file with a status from:
    `pending`, `in_progress`, `done`, `blocked`, `skipped`.
  - Explicit note if any phases are independent with disjoint files (otherwise
    phases run sequentially).
  - Linked `TODO.md` items (or proposed `TODO.md` updates, if any) and
    plan-level final verification criteria.
- **Phase files (`plans/<name>-NN.md`)** must be self-contained and include:
  - Goal, explicit **In Scope** and **Out of Scope**.
  - Context and prerequisites: exact repo files, `ARCHITECTURE.md` sections,
    and interfaces from earlier phases to read or preserve.
  - Concrete tasks and deliverables.
  - Concrete verification: exact build, test, or sanitizer commands and pass
    criteria.

## Executing & Resuming a Plan
- **Git branch check:** Before starting execution, ask the user if it is okay
  to commit to the current branch. Do not push unless asked.
- **Resuming or running one phase:** Read `plans/<name>.md` and inspect
  `git status` / `git diff` to verify statuses match workspace state. For an
  interrupted `in_progress` phase, pass a brief summary of existing disk
  changes to the subagent. Before running a single requested phase, verify its
  prerequisites are `done` (or warn the user first).
- **Subagent isolation and ownership:**
  - Run each phase in a fresh subagent given only its phase file (plus any
    resume summary of partial disk state). Do not pass parent chat history,
    other phase files, or `plans/archive/`. The subagent may read workspace
    code, `AGENTS.md`, and `ARCHITECTURE.md`.
  - Run phases sequentially unless the overview marks them independent with
    disjoint files.
  - **Subagent** implements the phase, fixes local build/test failures within
    scope, runs its verification checks, and returns a structured report:
    files changed, verification commands and results, deviations or blockers,
    postponed findings, and any `ARCHITECTURE.md` impact.
  - **Coordinator** owns updating `plans/<name>.md`, `TODO.md`,
    `ARCHITECTURE.md`, downstream phase files, and git commits.
- **After each phase:**
  - Inspect `git status` / `git diff --stat` and confirm verification passed.
  - Update the overview's phase status.
  - If the phase succeeded and branch commits were approved, commit the
    phase's changes (including updated tracking docs) before the next phase.
- **Blockers and plan drift:**
  - If blocked by missing info, broken assumptions, or a design conflict, the
    subagent must stop and report `blocked` instead of silently changing the
    design. Mark the phase `blocked` and ask the user.
  - If a phase uncovers factual adjustments needed by later phases (e.g.
    changed paths or symbol names), update the affected downstream phase files
    before running them and note the change in the overview. If it alters
    agreed architecture, public API, or scope, pause and confirm with the user
    first.
  - Put new findings, caveats, or problems that can be postponed (not needed
    for later phases of the same plan) into `TODO.md`.

## Finalizing & Archiving
- Run plan-level verification once all phases are `done` or `skipped`.
- Do not archive while any phase is `pending`, `in_progress`, or `blocked`, or
  if final verification fails.
- Ensure `ARCHITECTURE.md` and `TODO.md` updates are applied.
- Move `plans/<name>.md` and all `plans/<name>-NN.md` into `plans/archive/`
  (create it if missing). Keep original filenames; add a `YYYY-MM-DD-` prefix
  only if a collision still occurs in `plans/archive/`.
- If branch commits were approved, commit the finalization and archive
  changes.

## ARCHITECTURE.md
- Create `ARCHITECTURE.md` if missing when architectural structure is
  introduced.
- Update `ARCHITECTURE.md` whenever architecture changes: right after an
  architectural phase if later phases depend on it, and/or at plan completion.
- Keep it brief per `AGENTS.md`: module boundaries, ownership/memory model,
  key invariants, and caveats — not a changelog.

## TODO.md
- If the prompt references a `TODO.md` item, remove it only once verified done
  (or narrow/update it if only partially addressed).
- Otherwise, propose a `TODO.md` update in the plan only when the plan
  affects, supersedes, or defers work; do not add filler entries.
- When recording postponed findings during execution, create `TODO.md` if
  absent and add concise actionable bullets (what, file/context, why
  postponed).
