# ADR-0010: Central cross-project evidence home

| | |
| --- | --- |
| Status | Accepted |
| Date | 2026-12-21 |
| Deciders | `@custos-arcae/security-reviewers`, `@custos-arcae/platform-leads` (teams, not individuals — GDPR Art. 5(1)(c)) |
| Applies to | All `custos-arcae` repositories and the (undecided) central evidence location |
| Relates to | ADR-0009 (evidence tamper-evidence posture), ADR-0002 (hub-and-spoke), ADR-0005 (layered ownership map), PR #19 / `docs/change-plans/20261221-loki-worm-backend.md` |
| Review date | 2027-06-21 (or at Lithuania launch, whichever first) |

## Context

The draft control-plane design repeatedly writes compliance evidence to a path
`/opt/projects/custosarcae/evidence/` (the "custosarcae evidence store"). That path
**does not exist**. Verified 2026-12-21: `/opt/projects/custosarcae/` contains only
`repos/`. It was never created, and it **cannot be created inside the hub** without a
scope violation.

Two facts collide:

1. **The per-project evidence dirs are real and in use.** `/opt/projects/journeyoflife/evidence/`,
   `/opt/projects/jolarca/evidence/`, `/opt/projects/viavitae/evidence/` all exist.
2. **`SCOPE.md` forbids the hub from becoming that store.** The hub rejects
   `scripts/`, `policies/`, and `terraform/` top-level trees, rejects "ad-hoc scripts"
   and runtime artefacts, and its acceptance criterion #5 says the hub "does not
   duplicate a system of record that already owns the concern." Binary scan output and
   evidence bundles are exactly the kind of artefact the hub is designed *not* to hold.

A cross-project questionnaire sample (e.g. "show me every access review across all three
products for Q1") needs a location that spans the per-project dirs. Neither the hub
(SCOPE-blocked) nor any single project dir (scope-limited) satisfies that. So a central
home is a genuine **governance decision** — where the cross-project evidence system of
record lives and who owns it — not a `mkdir`.

ADR-0009 established the *integrity posture* for whatever this home is: tamper-evident
(signed, hash-chained) now, Object-Lock immutable later. This ADR decides only the
*location and reference contract*. It does not reopen ADR-0009; the two are orthogonal —
0009 = how evidence is protected, 0010 = where it lives.

## Options considered

### Option A — Dedicated `custos-arcae-evidence` store (repo or dir outside the hub)

A distinct evidence store — its own Git repository under the `custos-arcae` org, or a
filesystem directory that is neither the hub nor a product repo — with its own
append-only + signed-commit rule (per ADR-0009 Option A). Git and the product repos
**reference it by hash and task ID; they never store the artefacts.**

- **Pros:** clear single owner (`security-reviewers`), immediate (no bucket to
  provision), satisfies ADR-0009 tamper-evidence with git signing on the evidence repo's
  protected branch, keeps binaries out of the hub and out of product code.
- **Cons:** a Git repo is not natively write-once; immutability still depends on branch
  protection + signing, i.e. it is tamper-**evident** only until Option B is added.
- **Audit defensibility:** good and honest for the 30-day window. "Evidence lives in a
  dedicated, access-controlled store referenced by hash; integrity is signature- and
  chain-verified (ADR-0009)."

### Option B — S3 Object Lock Compliance bucket as the single central home

One Object-Lock bucket is the central evidence home, anchored to the **same decision
already taken for Loki** in PR #19. Git stores only manifests that point at object
URIs + hashes.

- **Pros:** genuinely immutable (retention-bound, root cannot override); unifies the
  audit-log and evidence immutability substrate; strongest questionnaire answer.
- **Cons:** not available in the window — the Loki plan is still **Draft** with
  `TODO(observability-owners)` for provider/bucket/endpoint/region/retention; raises the
  GDPR Art. 17 retention-vs-erasure tension (reuse PR #19 §7 "no PII in the immutable
  stream / crypto-shred").
- **Audit defensibility:** strongest, but only **after** provisioning + a captured
  delete-denial gate. As the *only* posture it leaves the 30-day questionnaire without an
  implemented control.

### Option C — Keep only per-project evidence; never centralise

Leave evidence distributed across the three project dirs, no cross-project store.

- **Pros:** zero new infrastructure; each project's evidence sits beside its own system
  of record; no hub-scope question at all.
- **Cons:** **fails cross-project sampling** — an auditor asking for a control sweep
  across all products must be served by a manual gather from three places with no shared
  index, no single append-only rule, and no unified manifest. This re-creates the very
  "control surface spread across too many places" problem the redesign set out to fix,
  and there is no `evidence/manifests/` join key spanning orgs.
- **Audit defensibility:** weak. A reviewer can accept it only if a *generated* index
  reconciles the three dirs — at which point you have quietly rebuilt a central home
  without the governance that makes it credible. Rejected on that basis.

## Recommendation

**Recommend Option A now, converging on Option B for the Lithuania launch**, mirroring
the ADR-0009 two-phase posture.

Rationale: A is implementable immediately, gives a single owned cross-project home, and
delivers an honest tamper-evident guarantee via ADR-0009 git signing — which is the
ceiling available before the Object-Lock bucket (B) exists. B remains the target because
it upgrades the *same* referenced evidence to write-once without changing the path
contract below. C is rejected because it defeats the cross-project questionnaire goal.
Recommendation only; the decision line is the owner's.

## Path contract (applies to whichever option the owner picks)

- **Where central evidence lives:** a location that is **not** the hub and **not** a
  product repo — either the `custos-arcae-evidence` store (Option A) or the Object-Lock
  bucket (Option B). The hub holds only this ADR and links; it stores **no binaries**.
- **How Git references it (never stores it):** a commit or YouGile task carries a
  *reference*: the evidence manifest's **SHA-256** and its **URI/path**, plus the
  **task ID**. The artefact bytes live only in the central home.
- **Per-project evidence:** stays in `/opt/projects/<project>/evidence/` as the project
  system of record; the central home stores the **cross-project manifest index** and any
  evidence explicitly designated for questionnaire sampling, referenced by hash — not
  duplicated byte-for-byte.
- **Append-only rule:** the central home's write path is append-only; edits are
  additions of new manifests, never mutation of old ones (integrity enforced per ADR-0009).
- **Canonical layout (reference form, not created by this ADR):**

  ```text
  <central-evidence-home>/
  ├── compliancekit/<YYYY-MM-DD>/
  ├── github-inventory/<YYYY-MM>/
  ├── access-reviews/<YYYY-Qn>/
  ├── restore-tests/<YYYY-MM-DD>/
  ├── ai-reviews/<YYYY-MM-DD>/
  └── manifests/<sha256>.json
  ```

- **Manifest format** (`manifests/<sha256>.json`), one object per evidence artefact:

  ```json
  {
    "task_id": "PROJ-nnnn",
    "project": "journeyoflife | jolarca | viavitae | custos",
    "tool": "<scanner name>",
    "tool_version": "<semver or commit>",
    "timestamp": "2026-12-21T00:00:00Z",
    "sha256": "<hex digest of the artefact>",
    "signer": "<role or key identity, per ADR-0009>",
    "uri": "<path or s3://bucket/key in the central home>"
  }
  ```

  The filename `<sha256>` is the artefact digest, so the manifest is self-indexing and a
  Git/YouGile reference to it is unambiguous and tamper-evident (ADR-0009).

## Decision

**Adopted by the owner on 2026-12-22.**

Owner decision: **Option A** — a dedicated `custos-arcae-evidence` store outside the hub and product repos, append-only, referenced by hash (integrity per ADR-0009 Option A); **Option B** (Object-Lock bucket) converges at the Lithuania launch; **Option C** rejected. Creating the store and enabling its write path are separate change plans.

## Compliance mapping

| Control | How this decision addresses it |
| --- | --- |
| ISO/IEC 27001 A.5.12 / A.5.13 (information backup, labelling) | Single owned cross-project home with a defined reference contract. |
| ISO/IEC 27001 A.8.15 (logging / integrity) | Append-only + ADR-0009 signing/hash-chain on the central home. |
| SOC 2 CC7.2 (monitoring, evidence availability) | Cross-project sampling served by one indexed store, not manual gather. |
| SOC 2 CC6.1 (least privilege) | Central home has its own owner role and access boundary, separate from the hub. |
| GDPR Art. 5(1)(c) / Art. 5(2) (minimisation, accountability) | No secrets in manifests; deciders as roles; no PII in an immutable stream (PR #19 §7). |

## Review

Next review due: **2027-06-21**, or at Lithuania launch if earlier. At review, confirm
whether the home migrated from Option A to Option B (Object Lock) and supersede if the
location changed. Confirm the index (`docs/adr/README.md`) row for 0010 exists and
matches the adopted `Status`.
