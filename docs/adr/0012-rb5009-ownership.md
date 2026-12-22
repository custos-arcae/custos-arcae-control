# ADR-0012: System-of-record ownership for the shared MikroTik RB5009 inter-VLAN router

| | |
| --- | --- |
| Status | Accepted |
| Date | 2026-12-23 |
| Deciders | `@custos-arcae/platform-leads`, `@custos-arcae/security-reviewers`, `@custos-arcae/network-owners` (teams, not individuals — GDPR Art. 5(1)(c)) |
| Applies to | `custos-arcae` hub (`custos-arcae-control`), the project spokes, and the pre-existing per-project infra repos |
| Depends on | ADR-0002 (hub-and-spoke), ADR-0004 (shared N2048 switch ownership), ADR-0005 (layered ownership map) — all `Accepted` |
| Related | ADR-0003 (site identity & naming), ADR-0011 (tenant IaC separation) |
| Supersedes | — (resolves ADR-0004 §Open questions 3) |
| Review date | 2027-12-23 (or at the ~30-server Vilnius delivery / Lithuania launch, whichever first) |

## Context

The **MikroTik RB5009** is the site's inter-VLAN router at `lt-vilnius-01`. ADR-0004
records that the N2048 access switch's uplink `Gi1/0/48` is a trunk to the RB5009,
"which performs inter-VLAN routing", and that the switch default-gateway is
`10.10.10.1` (the router). Its routing and firewall decisions span **every** estate
VLAN (MGMT-CORE 10, WORKSTATIONS 20, LLM 30, AI-SERVICES 40, MARKETPLACE 50,
PROXMOX 60, STORAGE-ISCSI 70, PBS-BACKUP 85, OFFSITE-DR 90) — it is shared,
multi-tenant **Zone-1** infrastructure (ADR-0002 §3).

ADR-0004 §Decision 6 explicitly **deferred** the router to a follow-on:

> "The MikroTik RB5009 router is Zone 1 as well but is handled by a **follow-on**
> decision (§Open questions 3), not here."

This ADR is that follow-on. Leaving it undecided reproduces the same **ownership
inversion** ADR-0004 closed for the switch: a shared Zone-1 device documented and
change-controlled inside one tenant's repository, so an infrastructure change to
inter-VLAN routing or the firewall is authorised through a single project's
reviewers, and the hub cannot manage what it does not model.

This ADR authorises **no** device change and **no** repository creation; those
follow under their own change plans once the decision is accepted (AGENTS §6).

## Decision

### 1. Ownership

`custos-arcae-control` (the hub) becomes the **system of record** for the RB5009 as
Zone-1 shared infrastructure, on the same rationale ADR-0004 §1 applied to the
N2048: ADR-0002 §3 places routers in Zone 1 (hub-owned), and a multi-tenant L3
device cannot be owned by one tenant's spoke without cross-project governance
leakage (ISO 27001 A.5.3, SOC 2 CC6.1).

### 2. Representation — a dedicated `router_baseline` role

The router is modelled **declaratively and reviewably**, driven from inventory, via
a **dedicated `router_baseline` role** — deliberately separate from
`switch_baseline`:

- `switch_baseline` owns **L2** (VLANs, port access/trunk, port-security);
  `router_baseline` owns **L3** (inter-VLAN routing, NAT, firewall filter,
  management access). Conflating them in `management_network` (host-side mgmt
  networking) would mix a shared device with host config and blur review scope.
- **Credentials live in Vault / env-var names, referenced by name only**; no
  plaintext or hashed secret is committed (AGENTS §1.1).
- **Raw RouterOS exports / `export` dumps are not imported** into the hub; they
  remain point-in-time evidence in the owning repo.
- Verification is **read-only and idempotent**, added to `verify-site.yml`, so
  drift between declared and actual router state is detectable without a
  maintenance window — mirroring ADR-0004 §Decision 2.

### 3. Shared L2/L3 boundary with the N2048

The `Gi1/0/48` ↔ RB5009 trunk is a **shared boundary between two hub-owned
devices**. Any change that spans both (e.g. adding a VLAN that must exist on the
switch *and* be routed) is a **single coordinated change plan** naming both
devices, so the L2 and L3 halves cannot drift apart (the failure mode ADR-0004
§Problem 3 documented as `.50` vs `.51`).

### 4. RouterOS automation is gated on lab validation

Whether the RB5009 is automatable via `ansible.netcommon` (RouterOS platform) or
must be treated as effectively CLI-only is **not yet confirmed** — the same class
of question ADR-0004 open Q2 raised for the N2048. `router_baseline` apply stays
**off by default** and refused until the RouterOS command/API surface for every
modelled construct is validated on a **non-production** device; a change plan and
a console/revert path are prerequisites for any apply (AGENTS §1.3, §6).

### 5. Migration is gated — all must hold first (mirrors ADR-0004 §4)

1. ADR-0002 and ADR-0004 are `Accepted` (they are).
2. **Credential hygiene:** if any RouterOS export containing secrets exists in any
   repository, it is rotated/redacted and evidenced in the restricted store **as a
   precondition** — this ADR does **not** assert such an export exists; confirming
   it is an open question.
3. `router_baseline` is built (defaults/tasks/meta/README) with an **offline
   fixture** so CI exercises it device-free (AGENTS §5), plus a router playbook and
   a runbook (AGENTS §2: one playbook → one runbook).
4. A change plan exists for each device-touching step (AGENTS §6).
5. CODEOWNER sign-off via `@custos-arcae/network-owners` (exists with repo access).

### 6. Transitional dual-authority

Until gates 1–5 are satisfied and migration executes, **wherever the router is
documented today remains the interim system of record**; the hub asserts no
authority in the interim, and only one authority acts per entity (ADR-0004 §5,
ADR-0005 §4). Identifying that interim location is an open question, not assumed.

## Alternatives considered

| # | Option | Verdict | Rationale |
| --- | --- | --- | --- |
| A | Leave the RB5009 owned by a tenant repo (status quo) | **Rejected** | Ownership inversion; one tenant authorises shared Zone-1 changes; hub cannot model a device it owns by zone. |
| B | Fold the router into `management_network` or `switch_baseline` | **Rejected** | Mixes L3 routing/firewall with L2 switching or host mgmt networking; wider review blast radius and blurrier drift scope. |
| C | Create a dedicated `custos-arcae-network` repository | **Deferred** | Premature for a single site; the hub already declares network roles in scope. Revisit at EU multi-site expansion (ADR-0002 Phase 5), which may supersede this. |
| — | **Chosen:** hub owns the RB5009 via a dedicated `router_baseline` role, declarative + offline-tested | **Accepted** | Aligns with ADR-0002 zones and ADR-0004 precedent; single machine-verifiable truth; secrets out of Git; no cross-tenant leakage. |

## Consequences

### Positive
- One Zone-1 system of record for both shared network devices, consistent with ADR-0004.
- Declarative, offline-testable router model; drift detectable read-only via `verify-site.yml`.
- Inter-VLAN routing and firewall changes are authorised by infrastructure reviewers, not one tenant.

### Negative
- Real build effort: `router_baseline`, a router playbook, inventory model, offline
  fixture and runbook do not exist and must be written before migration.
- RouterOS automatability is unconfirmed; the apply path stays inert until lab-validated.
- The N2048↔RB5009 trunk requires coordinated change plans across two devices.

### Neutral
- Decides *where truth lives*, not the device; no physical change is authorised here.
- Does not re-decide ADR-0003 (naming) or ADR-0004 (switch); it references them.

## Compliance mapping

| Control | How this decision satisfies it |
| --- | --- |
| SOC 2 CC6.1 (logical access) | Router credentials in Vault, referenced by name; no secret committed. |
| SOC 2 CC8.1 / ISO 27001 A.8.32 (change management) | Ownership change gated on an accepted ADR + change plan + CODEOWNER sign-off. |
| ISO 27001 A.5.3 (segregation of duties) | Infrastructure reviewers own infrastructure; no tenant spoke authorises shared-device changes. |
| ISO 27001 A.8.22 (network segregation) | Declarative routing/firewall model makes the L3 boundary reviewable and verifiable. |
| GDPR Art. 5(1)(c) (data minimisation) | Deciders are roles; no personal data introduced. |

## Open questions (implementation-time; non-blocking to acceptance)

> **Acceptance note (2026-12-23, owner):** the architectural ruling — hub is the
> system of record for the RB5009, modelled via a dedicated `router_baseline` role
> (L3, declarative + offline-tested, credentials by name only) — is **Accepted**.
> The questions below are reclassified as **implementation-time decisions that do
> not block the ruling itself**. They must be settled before the migration
> executes (§5 gates 1–5); several feed directly into the router_baseline build
> plan (`docs/change-plans/20261223-router-baseline-build.md`), which is itself
> contingent on this acceptance. **No question is answered or fabricated here.**

| # | Question | Blocks |
| --- | --- | --- |
| 1 | Confirm the RB5009's **current interim system of record** (which repo/path documents it today) so migration is a re-point, not a guess. | §6 |
| 2 | Is RouterOS automatable via `ansible.netcommon` (api/`routeros`) for every modelled construct, or CLI-only? | §4, role design |
| 3 | Does any RouterOS export with credentials exist in any repository (→ precondition remediation), and where is the real `asset_id`? | §5.2, inventory |
| 4 | Confirm the dedicated `router_baseline` role name (vs extending an existing role). | §2 |

## Decision

**Adopted by the owner on 2026-12-23.**

Owner decision: **Accepted as written** — `custos-arcae-control` (the hub) is the
system of record for the shared MikroTik RB5009 as **Zone-1** infrastructure
(ADR-0002 §3), modelled via a **dedicated `router_baseline` role** at L3 (L2 stays
with `switch_baseline`), declarative, offline-tested, credentials referenced by
name only, and no raw RouterOS export imported. The `Gi1/0/48` ↔ RB5009 trunk is
governed by a **coordinated change plan naming both devices**. RouterOS apply
remains **off by default** until lab-validated (mirrors ADR-0004 open Q2).

**Acceptance ≠ execution.** This decision does **not** authorise any device
change, repository creation, `router_baseline` code, or migration step. Those
follow under their own change plans once §5 gates are satisfied (AGENTS §6).

**Dependencies satisfied:** ADR-0002, ADR-0004, ADR-0005 are all `Accepted`.

## Review

Next review due: **2027-12-23**, or at the ~30-server Vilnius delivery / Lithuania
launch if earlier. At review, confirm:

- The hub is the sole system of record for the RB5009 and drift checks are green.
- `router_baseline` exists, is offline-tested, and matches deployed RouterOS.
- No credential material for the router exists in any repository.
- The N2048↔RB5009 trunk changes are governed by coordinated change plans.
- A dedicated network repository is still not warranted (else supersede).
