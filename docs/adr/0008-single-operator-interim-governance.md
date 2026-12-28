# ADR-0008: Single-operator interim governance (bounded owner admin-bypass merge)

- **Status:** Superseded by [ADR-0015](0015-standing-non-author-reviewer.md) (2026-12-28) — the
  admin-bypass authorisation granted here is withdrawn; merges now require a standing non-author
  reviewer and merger. Body retained verbatim below for the decision record (README convention:
  only the Status line of an accepted ADR is edited).
- **Re-adopted:** 2026-12-19 — the owner's standing intent is to operate **solo and
  disconnected from GoodWay4You for ~100 days (to 2027-03-29)**. An earlier same-day
  supersede was recorded against a mis-pasted instruction that contradicted that intent;
  this restores the bounded admin-bypass model. No branch protection or CODEOWNERS entry
  was ever changed (enforce_admins=false is the only lever), so nothing was required to
  re-adopt it.
- **Date:** 2026-12-19
- **Review / expiry date:** 2027-03-29 (~100 days) — see *Expiry* below
- **Deciders:** repository owner (role: `platform-leads`)
- **Escalation basis:** AGENTS §8 — a repository rule (§1.4 no self-merge) blocks a
  legitimate operational need for a sole-operator project.

## Context

`custos-arcae` is, until launch, a **single-owner / single-programmer** operation. There
is no second human who can act as an independent non-author reviewer. The account
`GoodWay4You` has been used as a *courtesy* non-author reviewer to satisfy the gates, but
it is a placeholder for a future employee, not a current one; routing every merge through
it is slow and blocks the trunk.

The governance the owner wrote cannot be satisfied by one account:

- AGENTS **§1.4** forbids merging your own PR.
- `main` branch protection (verified 2026-12-19 via `gh api`) sets
  `required_approving_review_count=1`, `require_code_owner_reviews=true`, and
  `enforce_admins=false`. GitHub natively forbids author self-approval, so a sole author
  can never reach a *normal* merge on `main`.

`enforce_admins=false` is the load-bearing fact: it means the **owner's admin token can
merge via bypass (`gh pr merge --admin`) without any change to the protection rules.** The
blocker is therefore an independence *policy*, not a missing capability — and it can be
resolved by a bounded, recorded owner decision rather than by weakening gating.

## Decision

For a **bounded interim of ~100 days, or until a real non-author reviewer/employee is
onboarded, whichever comes first**, the owner authorizes merges to proceed via **GitHub
admin bypass** executed by the owner's admin token, **with branch protection left fully
intact**:

- `enforce_admins` stays `false`; `require_code_owner_reviews` stays `true`;
  `required_approving_review_count` stays `1`; required checks unchanged.
- `.github/CODEOWNERS` is **not** edited; no owning-team entry is removed.
- `GoodWay4You` **remains** an org/team member. "Pausing GoodWay4You" means *stop
  requesting his review and stop treating his approval as a merge precondition* — it does
  **not** mean removing the review infrastructure, which is preserved verbatim for the day
  a real reviewer exists.

**Compensating controls — all must hold before any admin-bypass merge:**

1. Every required check (**Change scope guard, Secret scan, YAML & structure**) must be
   **GREEN**. The bypass skips only the human-approval gate, never a failing check.
2. The conditional **Ansible lint & offline** / **Python lint & tests** jobs must also pass
   when they are triggered by the diff.
3. Stacked PRs that receive no CI (base ≠ `main`) must have the local CI-equivalent gates
   run and recorded: change-plan guard self-test, `detect-secrets` scan, syntax/lint.
4. Production-affecting changes still require a change plan (§6); no secrets (§1.1); no
   invented hostnames/asset_ids/IPs (§1.5); one PR = one change class (§2).
5. Each admin-bypass merge **records this ADR as its authorization** in the PR body or a
   merge note, so the audit trail shows the bypass was owner-authorized and time-boxed.

## Options considered

- **A. Keep requiring `GoodWay4You` for every merge.** Rejected — slow, blocks the trunk,
  and he is a placeholder, not a current employee.
- **B. Weaken branch protection** (`required_approving_review_count=0`, or
  `require_code_owner_reviews=false`, or delete CODEOWNERS entries). Rejected — violates
  **§1.2 (never weaken production gating)**, destroys the control permanently instead of
  for a bounded window, and is unnecessary because `enforce_admins=false` already permits
  owner bypass.
- **C. Remove `GoodWay4You` from the teams/org.** Rejected — unnecessary and costly to
  re-onboard; *pause ≠ remove*.
- **D. Bounded owner admin-bypass with protection intact + compensating controls +
  auto-expiry (chosen).** Achieves solo velocity while leaving every gate configured for
  the future reviewer, and is instantly reversible (stop passing `--admin`).

## Consequences

- **Positive:** the trunk is unblocked for a sole operator; all gating configuration is
  preserved unchanged for the day a real non-author reviewer joins; the change is
  reversible with no settings edit.
- **Risk:** the independence control (§1.4 / segregation of duties) is **suspended for the
  window** — an unreviewed change can reach `main`. Mitigated by mandatory green CI, the
  change-plan requirement for production paths, secret scanning, and the hard expiry. The
  residual risk is **explicitly accepted by the owner** for the interim only.
- **Expiry:** this ADR **auto-expires** at the earlier of (i) **2027-03-29** (~100 days) or
  (ii) onboarding of a real non-author reviewer/employee. On expiry, merges revert to the
  normal non-author-review path and this ADR is superseded by a follow-up recording the
  return to independent review.

## Compliance mapping

- **SOC 2** CC6.1 / CC6.3 — logical access and least privilege: the bypass is owner-scoped,
  time-boxed, and logged per merge.
- **ISO 27001** A.8.20 / A.8.32 — networks/systems security management and change
  management: the temporary reduction in segregation of duties is documented, bounded, and
  owner-accepted.

## Supersedes / relates to

- Records the resolution of the `enforce_admins=false` bypass governance note previously
  left open (roadmap risk register / enforcement memory).
- Relates to ADR-0007 (repository visibility classification) — both are owner governance
  decisions for the pre-launch single-operator phase.
