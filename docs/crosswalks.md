# Crosswalks: change ID scheme, compliance classification, naming tokens

Status: **Proposed** (governance reference; authorises no change)
Date: 2026-12-21 · **Tracked from 2027-01-01** — authored on 2026-12-21 and held untracked in the operator's
working tree for eleven days, i.e. a single machine copy of a governance reference. Landing it changes no
ADR and adopts nothing; see §5.
Live-state note (2027-01-01): the estate is **public and gated** under `ADR-0016` §0 R2's bounded interim,
not private as §2.2's default column describes. Read that column as the ADR-0007 *classification*, never as
current GitHub state.
Owner roles: `platform-leads` (author), `security-reviewers` (approval)
Cites: ADR-0002 (multi-project architecture, §Table data classification),
ADR-0003 (site identity & naming, §1 grammar, §2 owner-code register),
ADR-0005 (layered ownership map, §1/§2), ADR-0007 (repository visibility
classification), ADR-0008 (single-operator interim governance — **Superseded by
ADR-0015 on 2026-12-28**; retained here only because §1's change-plan rule was first
written there), ADR-0009 (evidence tamper-evidence posture), ADR-0010 (central
evidence home), ADR-0015 (standing non-author reviewer; §5 carries ADR-0008's
compensating controls forward), ADR-0016 (self-hosted governance gate; §0 R2 fixes the
visibility end-state and the interim's expiry).

This document defines the **join keys** that make the success criterion
"trace any change task → commit → plan → evidence" mechanical rather than
manual. It introduces **no new classification**; every value is reproduced from
the cited ADRs. Where the draft design used a token that is *not* one of the
adopted values, this document reconciles it and records the mismatch in §4.

---

## 1. Stable change ID scheme (YouGile ↔ Git ↔ evidence)

One logical key, `<PROJ>-<nnnn>`, is carried identically in all three ledgers.

- **Format:** `<PROJ>-<nnnn>` where `<PROJ>` is the **uppercase form of the
  ADR-0003 §2 owner code** (see §3) and `<nnnn>` is a four-digit, zero-padded,
  never-reused sequence per project.
  Canonical `<PROJ>` set: `JOL`, `VV`, `JA`, `CA`.
  Example: `JA-0042`, `CA-0007`.
- **Rule — YouGile is the origin of the key.** The task is created first; its
  numeric part *is* `<nnnn>`. YouGile task **title begins with `[<PROJ>]`** and
  the task carries the full `<PROJ>-<nnnn>` in a dedicated ID field (the
  YouGile ticket key prefix must be set to `<PROJ>` so the native ticket number
  equals `<nnnn>`).
- **Rule — Git references it.** Every PR body contains a line:
  `Task: <PROJ>-<nnnn>`. The merge commit subject may repeat it — noting that merge
  method differs by organisation: the hub and all `custos-arcae` spokes take **merge
  commits** and keep merged branches, while `journeyoflife-org` is **squash-only with
  branch auto-deletion**, so a key recovered from Git history must not assume one
  method. A change to a production path additionally names its change plan
  (`docs/change-plans/<YYYYMMDD>-*.md`, AGENTS §6; carried forward as an ordinary
  prerequisite by ADR-0015 §5, which superseded the ADR-0008 control this line first
  cited).
- **Rule — evidence carries the same key.** `manifests/<sha>.json` includes the
  field `task_id: "<PROJ>-<nnnn>"` (schema fixed in ADR-0010). The evidence
  artefact is referenced from Git/YouGile by `<sha>` + `task_id`, never stored
  in the hub (ADR-0010, ADR-0009).

This yields the traceable chain
`YouGile task_id → PR body "Task:" line → merged commit → change plan (if prod)
→ evidence manifest <sha>/task_id`, which is the auditor's single join path.

---

## 2. `compliance_class` — mapped to ADR-0007 (verbatim)

The draft design invented a parallel ladder
(`none / internal / customer / personal-data`). That is **rejected**: it
duplicates a system of record (SCOPE.md criterion #5). `compliance_class` is
instead **derived** from the repo's ADR-0007 visibility plus the ADR-0002 §Table
data classification. No fourth scheme is created.

### 2.1 ADR-0007 values, reproduced verbatim

ADR-0007 §Decision defines a **per-repository** visibility classification:

> **Classification test** — a repository is **private** if it contains *any* of:
> - management/data-plane network topology or segmentation detail;
> - host inventory, naming, or asset identifiers for production systems;
> - references (even by name) to secrets, tokens, or credential locations;
> - agent autonomy policy that reveals approval-gate internals.
>
> It may be **public** only if it is documentation-only and contains none of
> the above.

So ADR-0007 yields exactly two values: **`private`** and **`public`**.

### 2.2 Derived `compliance_class` (the ladder, built only from ADR-0007 + ADR-0002)

Because ADR-0007 alone is binary and cannot express *what kind* of regulated
data is involved, the sensitivity dimension is taken **verbatim from the
ADR-0002 §Table "Data classification" column**, not invented:

| ADR-0002 project | Data classification (ADR-0002 §Table, verbatim) | ADR-0007 repo visibility (default) | Derived `compliance_class` |
| --- | --- | --- | --- |
| Journey of Life | **GDPR Art. 9** (religious affiliation) | private | `regulated-special` |
| JolArca Marketplace | **PCI-DSS SAQ-A + GDPR + SOC 2** | private | `regulated-card` |
| ViaVitae | GDPR standard; EEA data residency | private | `regulated-standard` |
| Custos Arcae (central) | (host inventory, network topology — ADR-0007 private triggers) | private | `infra-sensitive` |
| docs-only / presentational repo | none of the private triggers | public | `public-docs` |

> **Live state diverges from the default column (measured 2027-01-01).** Seven
> repositories sit in `custos-arcae`, not four. The hub and the three tenant spokes are
> **public** with approvals=1 and code-owner review required; `custos-arcae-hermes-agents`
> and `.github` are public with **no protection at all**; `custos-arcae-datacenter` is
> already **private**, and on this plan tier a private repository returns `403` to any
> protection read, so it is ungated by construction. Per `ADR-0016` §0 R2 every
> repository becomes private at launch (counted **2027-02-11**), which is why the
> derived labels below are keyed to *classification* and not to today's visibility.

Mapping rule: `compliance_class` is a **function of (project, repo visibility)**,
both of which are already authoritative elsewhere. The old invented tokens map
as: `personal-data → regulated-special/regulated-standard`,
`customer → regulated-card`, `internal → infra-sensitive`,
`none → public-docs`. Teams record the ADR-0002/0007 values; the derived label
is a convenience index, never a new source of truth.

Constraint carried from ADR-0007 §Explicit note: changing a repo's visibility is
an **owner/admin GitHub action**, not something this crosswalk or an agent
performs.

---

## 3. Naming-token crosswalk (one canonical token per layer)

The estate has **four** token spellings for the same three projects across
layers. The **canonical** form is the ADR-0003 §2 owner-code register, because
it is the only one that is already load-bearing in host/guest naming.

| Project | **Canonical owner code** (ADR-0003 §2) | YouGile `<PROJ>` / ticket key (uppercase) | GitHub org (ADR-0002 §Applies to) | Spoke repo (ADR-0002 / ADR-0005 §2) | Guest-name prefix (ADR-0005 §2) | Hermes policy dir (ADR-0002 §diagram) |
| --- | --- | --- | --- | --- | --- | --- |
| Journey of Life | `jol` | `JOL` | `journeyoflife-org` | `custos-arcae-control-journey-of-life` | `jol-` | `jol-hermes-agents/config/` |
| JolArca Marketplace | `ja` | `JA` | `jolarca-dev` | `custos-arcae-control-jolarca-marketplace` | `ja-` | `jolarca-hermes-agents/policies/` |
| ViaVitae | `vv` | `VV` | `Via-Vitae` | `custos-arcae-control-viavitae` | `vv-` | `viavitae-hermes-agents/config/` |
| Custos Arcae (central) | `ca` | `CA` | `custos-arcae` | `custos-arcae-control` (hub) | `ca-` | `custos-arcae-hermes-agents/policies/` |

Rules:
- **Board titles** use the uppercase `<PROJ>` form (`[JA]`, `[CA]`), matching
  §1 titles, so a board row and a task title are the same token.
- **Field values** (`project`) use the **lowercase owner code** (`ja`, `ca`,
  `jol`, `vv`) — the same string that appears in the ADR-0003 host grammar
  `<site-id>-<owner>-...`, so the field value is directly greppable in
  inventories.
- **Ticket key** = uppercase owner code + `-` + number (`JA-0042`).
- The **full project name** (`JolArca`, `ViaVitae`, …) is display-only prose and
  must never be used as a machine key.

---

## 4. Mismatches flagged (do not silently "fix" ADRs)

1. **`PROJ` set divergence.** The design proposed `{JOL, JOLARCA, VIAVITAE,
   CUSTOS}`; the adopted ADR-0003 §2 codes are `{jol, vv, ja, ca}`. This
   crosswalk reconciles to the adopted codes (`JOL/VV/JA/CA`). Adopting the
   design's longer forms would fork the naming law; **owner should retire
   `JOLARCA/VIAVITAE/CUSTOS` as machine tokens.** **Status as of 2027-01-01: still
   unruled.** Reconciling to `{jol, vv, ja, ca}` in this document is a description of
   the adopted ADR-0003 codes, not the owner's decision to retire the longer forms —
   anyone reading §1's `Canonical <PROJ> set` must treat that retirement as pending until
   §5 is signed.
2. **ADR-0007 is visibility, not sensitivity.** ADR-0007 defines only
   `public`/`private`. The `personal-data`/`customer` distinction genuinely
   needed by questionnaires comes from **ADR-0002 §Table**, not from ADR-0007.
   §2 therefore cites both; it does not extend ADR-0007.
3. **JolArca code is `ja`, not `jol`.** Both Journey-of-Life (`jol`) and
   JolArca (`ja`) begin with "Jo" in prose; the machine tokens are distinct and
   must not be conflated (ADR-0003 §2, ADR-0005 §2).
4. **Index co-land reminder.** As with ADR-0009/0010, adding rows here does not
   alter ADR status; if any of §1–§3 later needs to bind a new ADR, its
   `docs/adr/README.md` row must co-land with the file (dead-link invariant).

## 5. Decision

These crosswalks are **Proposed**. They change no ADR, create no repo, and
authorise no change. Adoption is an owner decision. Landing the file under version
control on 2027-01-01 is a *preservation* step, not adoption: the join keys become
reviewable and survive a machine loss, while §4.1 and the ladder in §2.2 stay unratified.

Owner decision: ____ on ____
*(deliberately unfilled — the blanks are the decision, and `AGENTS.md` §1.5 forbids an
agent or reviewer completing them.)*
