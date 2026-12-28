# ADR-0015: Standing non-author reviewer — withdraw the ADR-0008 admin bypass

| | |
| --- | --- |
| Status | Accepted (its acceptance is evidenced by the **non-author** approving review recorded on its own PR; under §2.2 the author may press merge once that approval exists) |
| Date | 2026-12-28 |
| Deciders | Repository owner (role: `@custos-arcae/platform-leads`); standing reviewer: a **non-author** member account of `@custos-arcae/security-reviewers` |
| Applies to | Every protected `main` in the org: hub `custos-arcae-control` and spokes `custos-arcae-control-{journey-of-life,viavitae,jolarca-marketplace}` |
| Supersedes | **ADR-0008 in full** (the bounded ~100-day owner admin-bypass interim). ADR-0011, ADR-0013 and ADR-0014 are **not** amended. |
| Related | AGENTS §1.4 (no self-merge), §5.1 (authorization layers), §8 (escalation); ADR-0007; ADR-0009; ADR-0014 |
| Review date | 2027-06-28 |

## Context

### 1. ADR-0008's premise is factually void

ADR-0008 authorised merges via **admin bypass** for a *"bounded interim of ~100 days, or
until a real non-author reviewer/employee is onboarded, whichever comes first"*, expiring at
the earlier of **2027-03-29** or that onboarding (ADR-0008 §Decision, §Expiry). The owner has
now stated the operating reality directly: the project is, and remains until launch, a
**sole owner / sole programmer** operation with **no budget to hire a programmer**.

That removes both expiry conditions as written:

- Condition (ii) — onboarding an employee — **cannot fire** on the stated plan, so the clause
  it depends on ("*or until a real non-author reviewer/employee is onboarded*") describes an
  event the owner has ruled out. Keeping it would imply a future correction that is not planned.
- Condition (i) — the 2027-03-29 date — is a **calendar artefact**, not a governance event. A
  control that silently lapses because of a date is not a control.

An "interim" whose end condition can never occur is not interim; it is the permanent model
recorded as an exception. That is the wrong shape for an audit trail, and it is why this ADR
replaces rather than amends ADR-0008.

### 2. The machine gate had already gone missing (finding, 2026-12-28)

While merging ADR-0014 (hub PR #61), the enforcement layer was read live and found **absent**:

| Probe (2026-12-28) | Result |
| --- | --- |
| `GET /repos/custos-arcae/custos-arcae-control/branches/main/protection` | **404 "Branch not protected"** |
| `GET /repos/…/rulesets` | empty |
| `GET /orgs/custos-arcae/rulesets` | 403 — org rulesets unavailable on this plan |
| Recorded state 2026-12-19 (prior session, `gh api` read-back) | `require_code_owner_reviews=true`, `required_approving_review_count=1`, contexts `["Change scope guard","Secret scan","YAML & structure"]`, `enforce_admins=false` |

Protection was therefore **applied and later removed**; PR #61 merged while `main` carried no
required reviews at all, and GitHub reported `reviewDecision` empty and
`mergeStateStatus=CLEAN` with zero reviews. AGENTS §5.1's three-layer model depends on layer 2
(GitHub branch protection) being real; on the hub it was not. The removal cause is **not known
from repository data** and is deliberately not guessed here — it is recorded as an open item in
§Review.

### 3. Terminology

The phrase *"four eyes"* appears nowhere in this repository's law. The controls actually named
are AGENTS **§1.4** (no self-merge — read authoritatively at §2.2 below) and **ISO 27001 A.5.3 /
SOC 2 CC8.1** segregation of duties. This ADR changes who satisfies those, not what they require.

## Decision

### 1. A standing non-author reviewer replaces the bypass

A designated **non-author GitHub account** holding active membership on every owning team whose
paths a PR touches is the standing approver. It is not a "placeholder for a future employee"
(ADR-0008 §Context) — it is the reviewer of record. Concretely, verified live 2026-12-28:

| Owning team | Access on hub + all three spokes | Non-author member |
| --- | --- | --- |
| `@custos-arcae/platform-leads` | `push=true` | `GoodWay4You` — `role=member, state=active` |
| `@custos-arcae/security-reviewers` | `push=true` | `GoodWay4You` — `role=member, state=active` |

The authoring identity (`JourneyOfLife`) is `maintainer` of both teams and is **ineligible to
approve its own PRs** — GitHub enforces this natively (`GraphQL: Can not approve your own pull
request`), which is the property this decision now relies on rather than works around.

### 2. Merge rules

1. A PR to protected `main` requires **one approving review from a code-owner team member who is
   not the author**, plus all required checks green.
2. **The reviewer approves; the author may then press merge.** The independent act this control
   needs is the *approval*, which GitHub makes impossible to self-issue (§1). Once a PR reads
   `APPROVED`, every required check is green and `mergeStateStatus=CLEAN`, the author's merge click
   is a mechanical step rather than a bypass: no requirement is skipped, nothing the reviewer did not
   see can land, and `dismiss_stale_reviews=true` returns the PR to `BLOCKED` on any later push.
   - **This is an authoritative reading of AGENTS §1.4, taken through the §8 escalation route** — the
     same route by which ADR-0008 authorised bypass merges while §1.4's text stayed untouched. §1.4's
     blanket wording ("no merging your own PR") is **not** edited here; aligning it is a separate
     change class, and until that lands §2.2 governs the conflict explicitly rather than by drift.
   - Why not require the reviewer to merge: the estate has **one** eligible non-author account and
     the author cannot operate its session (owner statement, 2026-12-28). Requiring approve **and**
     merge doubles a dependency on an unreachable second environment without adding independence —
     and it does not match practice: hub #56, #57, #58 and #61 were `merged_by=JourneyOfLife` after
     his approval, with #59 (`merged_by=GoodWay4You`) the single reviewer-merged case.
   - Still forbidden: merging **without** his approval, and merging via `--admin` (§2.3).
3. `gh pr merge --admin` is **withdrawn as an authorised path**. Its use outside §4 below is a
   control failure: it must be recorded as an incident in the change record and reviewed.
4. No CODEOWNERS entry, owning team, or required check may be removed to relieve a block. The
   resolution to a block is §4, not a settings edit (AGENTS §1.2).
5. Hub merge topology stays **merge commits** (`--merge`); spokes keep **squash** with required
   linear history. This ADR changes review, not history shape.

### 3. Machine enforcement restored to match the law

Hub `main` protection is re-applied in the same change set as this ADR, with the 2026-12-19 values:

| Setting | Value | Why |
| --- | --- | --- |
| `required_approving_review_count` | `1` | §1: a non-author approval is required |
| `require_code_owner_reviews` | `true` | approval must come from the owning team, not any collaborator |
| `dismiss_stale_reviews` | `true` | an approval must not survive a pushed change |
| required contexts | `Change scope guard`, `Secret scan`, `YAML & structure` | the three unconditional jobs of `validate.yml`; the `Ansible lint & offline checks` and `Python lint & tests` jobs are `if:`-conditional and **must not** be required contexts or PRs hang on a check that never reports |
| `strict` (up-to-date before merge) | `false` | avoids a rebase churn loop under an active trunk |
| `enforce_admins` | `false` | see §4 — the break-glass depends on it |
| `allow_force_pushes`, `allow_deletions` | `false` | history and branch retention |
| `required_conversation_resolution` | `true` | no unresolved threads at merge |
| `required_linear_history` | `false` | hub uses merge commits (§2.5) |

`enforce_admins=false` is kept deliberately: it is the *only* lever that makes §4 possible without
a settings change, exactly as ADR-0008 §Context observed. The withdrawal of the bypass in this ADR
is therefore a **policy** constraint backed by audit, not a technical lock. Switching it to `true`
is available to the owner and is listed in §Options considered / §Review.

### 4. Break-glass (replaces open-ended bypass)

Because there is one human and **one** eligible non-author account, the reviewer can be
unavailable. Silence on that case is what produced ADR-0008 in the first place, so it is bounded
here instead of left to drift. An author-side `--admin` merge is permitted **only** when all hold:

1. The PR is **blocking estate operation or safety**: a failed pipeline, a credential or exposure
   remediation, or a correction to law already on `main`. Velocity is not a trigger.
2. Every required check is **green** — the break-glass never crosses a failing check.
3. A **dated override record is posted on the PR before merging**, naming this ADR, the trigger,
   the reviewer's unavailability window, and the exact scope (this PR only).
4. A **follow-up review by the standing non-author reviewer** is obtained within 5 business days,
   either approving the merged state as-is or superseding it in a new PR.
5. The merge is appended to the break-glass register in `docs/change-plans/` for audit sampling.

If any condition fails, the change **waits**. Waiting is the correct outcome under this ADR; a
blocked PR is not an incident.

### 5. Compensating controls carried forward unchanged

ADR-0008's compensating controls (§Decision 1–4) survive this supersession as ordinary
prerequisites, not as exceptions: required checks green; conditional jobs pass when triggered;
local CI-equivalent gates recorded for PRs whose base is not `main`; change plan for
production-affecting paths; no secrets (§1.1); no invented hostnames/asset IDs/IPs (§1.5); one PR
= one change class (§2).

## Options considered

| # | Option | Verdict | Rationale |
| --- | --- | --- | --- |
| A | Keep ADR-0008 running to its 2027-03-29 expiry | **Rejected** | Its stated end condition (hiring) has been ruled out by the owner; the control would lapse on a date rather than on a governance event. |
| B | Amend ADR-0008 to make the solo bypass **permanent** | **Rejected** (owner decision 2026-12-28) | Leaves the estate with no segregation of duties at all, and no reviewer of record to hand to a future employee. |
| C | **Standing non-author reviewer + restored machine gate + bounded break-glass (chosen)** | **Accepted** | Uses the reviewer relationship that already exists, makes the machine layer match the written law, and answers unavailability with a bounded rule instead of an open exception. |
| D | Same as C but `enforce_admins=true` | **Rejected for now** | A hard lock: if the single reviewer is unreachable, nothing merges, including a security fix. Reconsider at review once a second eligible reviewer exists. |
| E | Remove `GoodWay4You`, or reduce required reviews to 0 | **Rejected** | Violates AGENTS §1.2/§1.4 and destroys the control rather than bounding it. |
| F | Require the reviewer to both approve **and** merge | **Rejected** (owner decision 2026-12-28) | Doubles the dependency on one account whose session the author cannot operate, while the independence the control buys is already delivered by the approval. Reconciled in §2.2. |

## Consequences

### Positive
- The written model matches the real model: no expiry clock tied to a hire that will not happen.
- Hub `main` gating is restored and its values are recorded, so a future disappearance is detectable
  by comparing against this ADR.
- Unavailability has a defined, auditable answer (§4) instead of an open-ended bypass or an
  undocumented freeze.
- A future employee inherits a working review pipeline rather than a bypass to dismantle.

### Negative
- **Merge latency returns by design.** Every change now needs a non-author approval before it can
  land; the owner rejected per-item relaying as too slow in an earlier phase and accepts this cost
  deliberately as the price of segregation of duties. §2.2 holds it to one round-trip (approve)
  rather than two (approve, then merge).
- **Single point of failure on one reviewer account.** If it is disabled, removed from a team, or
  loses access, merges block. §4 is the only relief; a second eligible non-author member on each
  owning team is the structural fix.
- Break-glass remains technically available (`enforce_admins=false`) and its absence is therefore
  an audit *behaviour*, not a machine guarantee — stated plainly rather than concealed.

### Neutral
- **Non-retroactivity.** Hub PR #61 (ADR-0014, merged 2026-12-28T21:34:18Z as `6af41d15`) was
  merged under ADR-0008, which was still `Accepted` on `main` at that instant, owner-directed, and
  carried a dated bypass record (`issuecomment-8164988475`) posted before the merge. This ADR is
  **prospective only**: it does not invalidate #61, ADR-0014, or any earlier bypass merge, and none
  is to be reopened. It fixes the point at which that authorisation ended.
- The three spoke scaffold PRs (each `REVIEW_REQUIRED` / `BLOCKED`, CI green) become the first work
  handled under this model: approved by the standing reviewer from his own environment, then merged
  by the author once `APPROVED` + `CLEAN` (§2.2).
- ADR-0014's title phrase *"during the interim"* referred to the pre-launch phase; its lift of the
  Terraform deferral is **unaffected** by superseding ADR-0008.
- ADR-0009 (evidence posture "sole-operator window") still describes the same period and stays
  Accepted; its naming is historical and is corrected at its own review date.

## Independence limitation (state this to an auditor)

The estate has **one human**. A non-author account supplies *process* independence — a second
identity must approve, an approval cannot be self-issued, stale approvals are dismissed, CI gates
are machine-enforced, and evidence is retained. It does **not** supply *personnel* independence.
Whether `GoodWay4You` is operated by a second human or is the owner's alternate identity changes
the strength of this control materially. On 2026-12-28 the owner stated they do not have, never had,
and cannot obtain that account's machine or session, while the account has itself merged hub PR #59
(`merged_by=GoodWay4You`, 2026-12-27T14:11:39Z). That is evidence of **separate operation**, which
this ADR records as the working premise — not as a proven fact, since the estate holds no attestation
of who is behind the account. It is item 2 of §Review and must be confirmed there before any auditor
is told that segregation of duties is met at the personnel level. Until resolved, SOC 2 CC8.1 and
ISO 27001 A.5.3 credit rests on
the compensating machine controls plus the break-glass register, and the residual risk is
**explicitly accepted by the owner** — for the pre-launch phase, not without limit.

## Compliance mapping

| Control | How this decision satisfies it |
| --- | --- |
| SOC 2 CC8.1 / ISO 27001 A.8.32 (change management) | Every merge to `main` requires a non-author code-owner approval **and** green required checks; machine-enforced on the hub. |
| ISO 27001 A.5.3 (segregation of duties) | Authorship and approval are separate identities; §4 bounds and records every exception; §Independence limitation states the residual gap. |
| SOC 2 CC6.1 / CC6.3 (least privilege) | Teams hold `push` only (`maintain=false`, `admin=false`); no owner is removed or widened to unblock a merge. |
| GDPR Art. 5(1)(c) | Deciders are recorded as roles/teams; the GitHub account identifier is the only personal-style handle used, as an access-control principal. |
| AGENTS §5.1 layer 2 (GitHub human gate) | Restored from a verified-absent state; the read-back values are fixed in §3. |

## Review

Next review **2027-06-28**. Confirm:

1. Hub `main` protection still equals §3 — re-read `GET /branches/main/protection` and diff the
   values; the 2026-12-28 disappearance must be explained or declared unrecoverable, and if the
   cause is an owner action, §4 needs tightening.
2. The **independence limitation** is resolved one way or the other, and §Options D
   (`enforce_admins=true`) is reconsidered once a second eligible non-author reviewer exists.
3. The break-glass register shows either zero uses (control working) or uses each with a follow-up
   review inside 5 business days.
4. No owning team has become empty on any repo, which would recreate a hard merge deadlock.
