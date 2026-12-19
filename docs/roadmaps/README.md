# Roadmaps

Programme-level planning artefacts for the Custos ARCAE estate.

A **roadmap** is neither a change plan nor a runbook. It is the layer above
them: a multi-change, multi-PR programme that *indexes and authorises nothing
by itself* and instead spawns the bounded artefacts that do.

## Why this directory exists

`custos-arcae-control` already has two plan-shaped conventions, and a
programme document fits neither:

| Convention | Path | Shape | Authorises a change? |
| --- | --- | --- | --- |
| Change plan | `docs/change-plans/YYYYMMDD-<slug>.md` | **One** bounded change: single change class, named `asset_id`s, one runbook, one PR, status Draft→Executed | **Yes** — required for any PR touching `inventories/production/**` |
| Runbook | `docs/runbooks/*.md` | Per change **class**: executor role, prerequisites, stop conditions, recovery | Reusable execution detail |
| Roadmap | `docs/roadmaps/YYYY-MM-DD-<slug>.md` | **Many** changes, many PRs, many change classes over weeks | **No** — planning/index only |

## Not validated by the change-plan guard

The CI guard [`.github/scripts/check_change_plan.py`](../../.github/scripts/check_change_plan.py)
matches `^docs/change-plans/\d{8}-.+\.md$` only. Roadmap files live under
`docs/roadmaps/` and are deliberately **outside** that pattern, so a roadmap
can never be counted as a "covering change plan" for a production-inventory
PR. Keeping programme docs out of `docs/change-plans/` preserves the guard's
integrity: the guard must only ever be satisfied by a document that actually
names the affected `asset_id`s and declares the change class it authorises.

A roadmap is still bound by every other rule in [`AGENTS.md`](../../AGENTS.md)
and [`SCOPE.md`](../../SCOPE.md): declarative and reviewable in a PR diff, no
secret material, no personal data (roles, not people — GDPR), no invented
hostnames / asset IDs / IPs / serials, and it must not duplicate a system of
record that already owns a concern (SCOPE acceptance criterion 5). A roadmap
therefore **links to** the ADRs, change plans and runbooks it spawns rather
than restating them.

## Conventions

- **Filename:** `YYYY-MM-DD-<slug>.md` (hyphen-separated date, so a roadmap is
  never mistaken for the `\d{8}-` change-plan pattern).
- **Diagrams:** Mermaid text, not binary images — SCOPE criteria 1 and 3
  require artefacts that are declarative, diffable and describable in text.
- **Status vocabulary (fixed):** `Not started | In progress | Blocked |
  Done (evidenced)`. A row may be `Done (evidenced)` only when its `Evidence`
  cell is non-empty (a PR link, a command-output file, or a restricted
  evidence-store reference — never a pasted secret).
- **Completion is derived, not hand-maintained.** Do not keep a separate "X%
  done" figure or an external tracker board; `git log docs/roadmaps/…` is the
  auditable burn-up record (ISO 27001 A.5.8, SOC 2 CC8.1).
- **Ownership:** `/docs/roadmaps/` currently falls under the default
  `*` CODEOWNERS rule (`@custos-arcae/platform-leads`). Add an explicit
  CODEOWNERS line if a roadmap class needs security review.

## Index

| Roadmap | Filed | Status |
| --- | --- | --- |
| [`2026-12-17-hermes-first-sprint.md`](2026-12-17-hermes-first-sprint.md) | 2026-12-17 | Draft |
