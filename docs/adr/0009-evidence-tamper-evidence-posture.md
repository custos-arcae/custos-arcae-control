# ADR-0009: Evidence tamper-evidence posture (sole-operator window)

| | |
| --- | --- |
| Status | Accepted |
| Date | 2026-12-21 |
| Deciders | `@custos-arcae/security-reviewers`, `@custos-arcae/platform-leads` (teams, not individuals — GDPR Art. 5(1)(c)) |
| Applies to | All `custos-arcae` evidence stores (`/opt/projects/<project>/evidence/`, future central evidence home) |
| Relates to | ADR-0008 (single-operator interim governance), PR #19 / `docs/change-plans/20261221-loki-worm-backend.md` |
| Review date | 2027-06-21 (or at Lithuania launch, whichever first) |

## Context

The draft control-plane design labels its evidence directories **"immutable"**:
`evidence/` is described as append-only, with a `SHA256SUMS` file, and a rule "no hand
edits." That is an **overclaim**. In a sole-operator estate the operator holds `root`
on the host that stores both the evidence and its `SHA256SUMS`, and can therefore
rewrite the evidence and regenerate the checksums along with it. An append-only
convention and a checksum manifest are **access control and tamper-*evidence* aids, not
write-once guarantees**.

This is the same distinction already adjudicated in **PR #19** (merge `b655f1b`,
change plan `docs/change-plans/20261221-loki-worm-backend.md`): a Proxmox Backup Server
datastore's `protect` flag is access control, not cryptographic WORM, because
`root@pam` can unprotect and delete and there is no retention clock. The plan ruled
that true immutability requires an **S3 Object Lock in Compliance mode**, where no
principal — including the account root — can override the retain-until date.

That ruling was scoped to the Loki audit log. This ADR applies the identical logic to
**compliance evidence** generally, because the design currently claims immutability
for evidence without the Object-Lock substrate existing.

The posture must also satisfy the **ADR-0008** compensating-control requirement. With
no independent second reviewer during the interim, ADR-0008 accepts the residual risk
only where compensating controls leave a trail. ADR-0008 names three: (1) automated
audit trails, (2) management-review evidence, (3) AI-assisted review. It does **not**
name the fourth control this ADR introduces: **signed, hash-chained evidence** — the
mechanism that makes the first three independently verifiable to an auditor rather
than merely asserted by the same operator they are meant to constrain.

The `custos-arcae` hub (this repository) owns only the *decision record*. Evidence
artefacts, signing keys, and bucket configuration live outside the hub; `SCOPE.md`
rejects `scripts/`, `policies/`, and `terraform/` trees here, and this ADR adds none.

## Options considered

Both options produce the same evidence *content*; they differ in the strength of the
claim the operator is entitled to make on a questionnaire, and in cost.

### Option A — Tamper-evident now (git-signed, hash-chained)

Commit evidence to an access-controlled evidence repo/branch, with each commit
**cryptographically signed** (`gitsign` or `cosign`-attested bundle) and each manifest
referencing the previous manifest's hash (a hash chain). Protect the evidence branch
(no force-push, no history rewrite). The guarantee is: after the fact, the sole
operator cannot produce a *valid signature over a tampered history* without a key
event that is itself visible in the revocation/transparency log. This is
tamper-**evidence**, not write-once: the operator can still delete, but cannot do so
silently while preserving the chain's signature validity.

- **Cost:** near-zero. Signing identities and a protected branch already exist in the
  GitHub orgs; no new infrastructure to provision.
- **Operator burden:** low. Sign-on-commit becomes part of the existing evidence
  commit step; key custody is one age/gitsign key to protect.
- **Audit defensibility:** honest and defensible **for a one-person organisation**.
  ISO 27001 A.8.15 (logging) and SOC 2 CC7.2 (monitoring) ask for logs that are
  protected against tampering and whose integrity is verifiable — signed hash chains
  satisfy that intent. An auditor is told plainly: *"tamper-evident, not tamper-proof;
  the compensating control is that undetected alteration requires a key event that is
  itself logged."*

### Option B — Genuinely immutable later (S3 Object Lock, Compliance mode)

Anchor the same evidence to an **S3-compatible bucket with Object Lock in Compliance
mode** and a retain-until date, mirroring the decision already taken for Loki in
PR #19. No principal, including root, can delete or overwrite inside the window.

- **Cost:** requires an Object-Lock-capable bucket and the retention design; the
  change plan is still **Draft** and its provider/bucket/endpoint/region/retention
  values are `TODO(observability-owners)`. Not available inside the 30-day window
  without provisioning work that is itself gated.
- **Operator burden:** medium. Bucket lifecycle, retention windows, and a GDPR Art. 17
  erasure interaction (the same crypto-shredding constraint recorded in PR #19 §7) must
  be handled.
- **Audit defensibility:** strongest. Supports a literal *"write-once, retention-bound"*
  claim. This is the correct **target state**, not the interim posture.

## Consequences

### Under Option A (tamper-evident now)

- Questionnaire answer becomes: *"Evidence is committed to a protected branch, each
  commit signed and chained to its predecessor. Integrity is verifiable via signature
  and chain validation; the operator cannot alter history without a logged key event."*
- The design's word **"immutable" must be removed** from the evidence sections and
  replaced with **"tamper-evident"** wherever Option A is the operative control, so the
  claim never exceeds the mechanism.
- No new infrastructure is required, so the 30-day questionnaire-readiness plan is not
  blocked on bucket provisioning.

### Under Option B (immutable later)

- Questionnaire answer can state literal immutability with a captured
  delete-denial as evidence (the PR #19 §5 gate pattern applied to the evidence bucket).
- Introduces the GDPR Art. 17 retention-vs-erasure tension; must reuse the PR #19 §7
  rule: **no natural-person personal data in the immutable stream**, crypto-shred
  otherwise.
- Not achievable within the 30-day window; adopting B as the *only* posture leaves the
  questionnaire without an implemented control until the bucket exists.

### Shared consequence

Either way the hub repository records only this decision. Evidence storage, signing
keys, and bucket config are out of scope here (AGENTS §1.1: no secrets; `SCOPE.md`:
no scripts/policies/terraform in the hub). A single **evidence-home decision** (the
phantom `/opt/projects/custosarcae/evidence/` path) remains open and is **not** resolved
by this ADR; it belongs to the "central evidence home" thread.

## Recommendation

**Recommend Option A for the 30-day questionnaire-readiness window**, and record
**Option B as the target state for the Lithuania launch**.

Rationale: A is implementable now at near-zero cost, is honest about what it does and
does not guarantee, and supplies the missing fourth ADR-0008 compensating control. B is
the correct end state but depends on infrastructure that is still a Draft plan. Do not
claim "immutable" until B is actually in place and its delete-denial gate has been run
and captured as evidence. This recommendation is guidance only; the decision below is
the owner's.

## Decision

**Adopted by the owner on 2026-12-22.**

Owner decision: **Option A** — tamper-evident now (gitsign/cosign-signed, hash-chained evidence on a protected branch); **Option B** (S3 Object Lock, Compliance mode) recorded as the target state for the Lithuania launch. While Option A is operative, the word "immutable" must not be used for evidence. Enabling signing is a separate change plan.

## Compliance mapping

| Control | How the posture addresses it |
| --- | --- |
| ISO/IEC 27001 A.8.15 (secure logging / integrity) | A: signed, hash-chained evidence gives verifiable integrity. B: Object Lock adds write-once protection. |
| SOC 2 CC7.2 (monitoring, evidence retention) | A: tamper-evident trail auditable without operator trust. B: retention-bound immutable store. |
| SOC 2 CC6.1 / CC6.3 (least privilege, segregation) | Compensating fourth control for the sole-operator independence gap ADR-0008 leaves open. |
| GDPR Art. 5(2) (accountability) | Attributable, verifiable evidence trail; deciders recorded as roles. |
| GDPR Art. 17 (erasure) | Only B raises it; resolved by the PR #19 §7 "no PII in immutable stream / crypto-shred" rule. |

## Review

Next review due: **2027-06-21**, or at Lithuania launch if earlier. At review, confirm
whether the estate has migrated from Option A (tamper-evident) to Option B (immutable)
and supersede this ADR if the posture has changed. Also confirm the index
(`docs/adr/README.md`) row for 0009 exists and matches the adopted `Status`.
