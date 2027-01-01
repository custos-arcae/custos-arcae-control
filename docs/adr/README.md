# Architecture Decision Records

This directory contains Architecture Decision Records (ADRs) for the
`custos-arcae-control` repository and the wider `custos-arcae` organisation.

Format and conventions are defined in [ADR-0001](0001-record-architecture-decisions.md).

## Index

| ADR | Title | Status | Date | Review due |
| --- | --- | --- | --- | --- |
| [0001](0001-record-architecture-decisions.md) | Record architecture decisions | Accepted | 2026-11-24 | 2027-11-24 |
| [0002](0002-multi-project-architecture.md) | Multi-project autonomous control-plane architecture | Accepted | 2026-11-25 | 2027-11-25 |
| [0003](0003-site-identity-and-naming.md) | Site identity, host naming, and inventory directory convention | Accepted | 2026-11-26 | 2027-11-26 |
| [0004](0004-shared-n2048-switch-ownership.md) | System-of-record ownership for the shared Dell N2048 access switch | Accepted | 2026-11-28 | 2027-11-28 |
| [0005](0005-layered-ownership-map.md) | Layered ownership map and system-of-record boundaries | Accepted | 2026-11-29 | 2027-11-29 |
| [0006](0006-ca-host-split-placement.md) | ca-* control-plane host-split placement | Accepted | 2026-12-17 | 2027-06-17 |
| [0007](0007-repository-visibility-classification.md) | Repository visibility classification | Accepted | 2026-12-19 | 2027-06-19 |
| [0008](0008-single-operator-interim-governance.md) | Single-operator interim governance (bounded owner admin-bypass merge) | Superseded by 0015 | 2026-12-19 | 2027-03-29 |
| [0009](0009-evidence-tamper-evidence-posture.md) | Evidence tamper-evidence posture (sole-operator window) | Accepted | 2026-12-21 | 2027-06-21 |
| [0010](0010-central-evidence-home.md) | Central cross-project evidence home | Accepted | 2026-12-21 | 2027-06-21 |
| [0011](0011-tenant-iac-separation.md) | Tenant IaC separation — where Terraform roots and per-tenant state live | Accepted | 2026-12-22 | 2027-12-22 |
| [0012](0012-rb5009-ownership.md) | System-of-record ownership for the shared MikroTik RB5009 inter-VLAN router | Accepted | 2026-12-23 | 2027-12-23 |
| [0013](0013-declarative-provisioning-yougile-pilot.md) | Declarative provisioning model and YouGile-as-pilot ordering | Accepted | 2026-12-25 | 2027-12-25 |
| [0014](0014-lift-terraform-deferral-tenant-roots.md) | Lift the Terraform deferral — begin per-tenant Proxmox roots during the interim | Accepted | 2026-12-28 | 2027-12-28 |
| [0015](0015-standing-non-author-reviewer.md) | Standing non-author reviewer — withdraw the ADR-0008 admin bypass | Accepted | 2026-12-28 | 2027-06-28 |
| [0016](0016-self-hosted-forge-governance-gate.md) | Self-hosted governance gate for the private end-state; records the owner rulings of 2026-12-29 (`prox01` reserved for Journey Of Life — **not** the forge host; all repositories private at launch) | Accepted | 2026-12-29 | 2027-02-04 |

## Status values

- **Proposed** — under discussion; not yet authoritative.
- **Accepted** — approved by deciders; implementation may begin.
- **Deprecated** — no longer applies; kept for historical record.
- **Superseded by ADR-NNNN** — replaced by a later decision.

## Conventions

- Numbers are zero-padded to four digits and never reused.
- An accepted ADR is never edited except to change its `Status` line.
- Deciders are roles/teams, never natural-person names (GDPR Art. 5(1)(c)).
- Every ADR carries a review date no more than 12 months after acceptance.
