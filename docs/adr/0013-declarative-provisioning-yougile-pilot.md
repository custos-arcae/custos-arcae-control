# ADR-0013: Declarative provisioning model and YouGile-as-pilot ordering

| | |
| --- | --- |
| Status | Accepted |
| Date | 2026-12-25 |
| Deciders | `@custos-arcae/platform-leads`, `@custos-arcae/security-reviewers` (teams, not individuals — GDPR Art. 5(1)(c)) |
| Applies to | How VM/LXC guests are created and configured across the estate; the classification and build order of YouGile |
| Depends on | ADR-0002 (hub-and-spoke), ADR-0005 (layered ownership map), ADR-0011 (tenant IaC separation) — all `Accepted` |
| Related | ADR-0003 (naming), SCOPE.md (runtime-workload exclusion), the migration-deferral decision, JOL `CHG-hv02-vzdump-coverage-304-316.md` |
| Supersedes | — |
| Review date | 2027-12-25 (or at the ~30-server Vilnius delivery / Lithuania launch, whichever first) |

## Context

The estate runs ~55 guests today (prox01 + `pve-prod-hv02`/`03` + `pbs01`) and is
planned to reach ~500 VM + ~500 LXC on ~30 servers within ~100 days. Two facts
drove this decision:

1. **Hand-provisioning has repeatedly produced fragile, untracked guests.** VM
   316 (YouGile) was created by ad-hoc `qm` before any record existed, making it
   a shadow asset; hv02's availability hardening is hand-applied and "will not
   survive a rebuild"; a chained command once deleted the live `storage.cfg`. The
   operator's own instinct — "configure and install each VM individually, might
   need to reinstall" — is a symptom of exactly this: config trapped inside each
   guest, so a rebuild feels expensive.
2. **The clone source is a cross-tenant channel.** Template 9004 is a
   Journey-of-Life artefact (`ciuser: jol-admin`, a shared workstation key,
   `net0 tag=40` baked in). Every clone inherits another tenant's identity and
   network placement — the ADR-0005 §2 ownership inversion expressed as a disk
   image rather than a repo path.

At ~500 guests, per-VM hand configuration is not merely tedious; it is
unoperable and unauditable. A control that cannot be reproduced or proven fails
SOC 2 CC8.1 / ISO 27001 change management.

## Decision

**Adopted by the owner on 2026-12-25.**

### 1. Cattle, defined as code — the code is the source of truth, not the VM

Every guest is produced from a declarative, idempotent definition and a golden
template. A guest is disposable: recovery is `destroy + re-apply`, not
hand-repair. "Reinstall" is the *normal* operation, and needing one is a signal
to codify harder, never to handle the VM carefully by hand.

### 2. Ansible stays authoritative now; Proxmox-VM Terraform stays deferred

Reaffirming ADR-0011 §4 and the migration-deferral decision: during the deferral
window Ansible is the single source of truth for guest configuration; no
Proxmox-provider Terraform layer is introduced while guests are in the tens.
Terraform for VM lifecycle is deferred to the ~30-server / ~1,200-guest trigger,
and then lives in the owning spoke with an isolated encrypted backend.

### 3. YouGile is a spoke-owned business application, not a sixth `ca-*` service

YouGile is classified as a **project-owned business application**, not central
Custos infrastructure. Consequences:

- **No ADR-0005 closed-list amendment is required.** ADR-0005 fixes a closed
  list of five central infrastructure VMs (`ca-hermes-server`, `ca-mcp-server`,
  `ca-monitoring`, `ca-vault`, `ca-registry`); a spoke-owned instance does not
  extend that list.
- **Implementation authority sits in the owning project's system of record**, not
  the hub. The hub holds only this decision and shared conventions (TLS, static
  IP from IPAM, secret-injection-by-name), per ADR-0002/ADR-0005.
- **Owning spoke (owner direction 2026-12-25): Journey of Life**
  (`journeyoflife-org/jol-infrastructure`) — the active system of record for
  hv02 today; `custos-arcae-control-journey-of-life` is an empty scaffold and
  not a valid implementation target. Consequence: VM 316 backs up to the
  existing `jol-hv02` namespace via `jol-pbs01`, so **no new PBS namespace,
  storage, user or token is required** for it. *Contingency:* if YouGile is the
  estate-wide PM board rather than JoL's own, this recreates the ADR-0004/0005
  inversion and ownership moves to a populated Custos spoke.
- **The current `ca-lab` naming and backup namespace are inconsistent with this
  classification** and must be reconciled (see Consequences and Open questions):
  `lt-vilnius-01-ca-lab-yougile01` carries the `ca` owner token, and 316 was
  slated for the `custos-lab-hv02` namespace — both imply central Custos
  ownership. Under this decision they should be re-derived under the owning
  tenant's code.

### 4. YouGile is the pilot that forges the reusable method

Because 316 is the lowest-stakes guest (lab tier, no regulated data, reversible
by destroy), it is built **through the full pipeline first** — ADR-0003 name,
ratified VMID block, correct VLAN, declarative provisioning, backup job +
restore drill, monitoring registration, secret custody — and that pipeline then
becomes the reference implementation for the 18 prox01 business VMs and the
tenant trios. The business fleet is instantiated from the proven code, not
hand-built.

### 5. Golden templates are per-tenant and hardened

No guest is cloned from a cross-tenant template. Each tenant builds from its own
template carrying `qemu-guest-agent`, a verified cloud-init datasource, and a
static IP allocated from the owner's IPAM (the management VLAN has no DHCP).
Template 9004 must be replaced for non-JoL guests.

### 6. Acceptance ≠ execution

Accepting this ADR authorises **none** of: creating or destroying a guest,
renaming VM 316 or its namespace, changing the N2048/RB5009, editing
`inventories/production/**`, provisioning PBS resources, or building a spoke.
Each remains its own change plan / PR under the existing gates. This ADR records
the model and the classification only.

## Alternatives considered

| # | Option | Verdict | Rationale |
| --- | --- | --- | --- |
| A | Configure/install each VM individually (pets) | **Rejected** | Unoperable and unauditable at ~500; reproduces the shadow-asset and non-rebuildable failures already observed. |
| B | Admit YouGile as a sixth `ca-*` central VM | **Rejected** | Would force a superseding amendment to the ADR-0005 closed list for a non-central app; wrong ownership layer. |
| C | Adopt Proxmox-VM Terraform now for guest lifecycle | **Rejected (for now)** | Dual authority with Ansible at tens of guests; deferred per ADR-0011 to the build-out trigger. |
| — | **Chosen:** declarative cattle, Ansible-authoritative, YouGile as spoke-owned pilot | **Accepted** | Reproducible, disposable, auditable; avoids the closed-list amendment; proves the method on the cheapest guest first. |

## Consequences

### Positive
- Guests become reproducible artefacts; a rebuild is routine, not a risk.
- YouGile's classification removes the ADR-0005 blocker without touching the
  central VM list.
- One governed pipeline is validated on a lab guest before any Art. 9 / PCI
  business VM is built.
- Cross-tenant template leakage is called out as a defect to fix, not inherited.

### Negative / rework this decision creates
- **VM 316 rename + namespace reconciliation.** `ca-lab-yougile01` and
  `custos-lab-hv02` encode central ownership; aligning them to spoke ownership is
  a change-plan event (naming) and, if done before backups land, a cheap one.
- Hand-built guests (316, hv02 hardening) must eventually be rebuilt from code;
  that is deferred work, not free.

### Neutral
- Does not change SCOPE.md; it relies on the existing runtime-workload exclusion
  to place implementation in the spoke.
- Resolves *which* spoke owns YouGile (Journey of Life, per §3), subject to the
  estate-wide-scope contingency in Open question #1.

## Compliance mapping

| Control | How this decision satisfies it |
| --- | --- |
| SOC 2 CC8.1 / ISO 27001 A.8.32 (change mgmt) | Guests defined as reviewed code; rebuild is identical and evidenced. |
| ISO 27001 A.5.3 / A.8.22 (segregation, ownership) | Spoke-owned classification keeps a tenant's app under that tenant's reviewers, not the central `ca-*` plane. |
| GDPR Art. 5(1)(c) / Art. 32 | No personal data here; per-tenant templates stop one tenant's identity leaking into another's guests. |
| ISO 27001 A.8.13 (backup) | Pilot pipeline mandates a backup job + restore drill before a guest is considered done. |

## Open questions

> **Acceptance note (2026-12-25):** Q1 is resolved (YouGile = Journey of Life
> spoke, §3). Q2–Q4 are **implementation-time** items tracked as separate change
> classes (guest rename, VMID ratification, template replacement) and do **not**
> block acceptance.

| # | Question | Blocks |
| --- | --- | --- |
| 1 | **RESOLVED (owner direction 2026-12-25):** owned by the **Journey of Life** spoke (`jol-infrastructure`) — evidence: `JOL-` ticket keys, JoL-managed hv02, template 9004 lineage, JoL Hermes consumer. **Revisit if** YouGile is the estate-wide PM tool (then a populated Custos spoke owns it, not JoL). | §3 implementation target |
| 2 | Rename VM 316 and re-derive its backup namespace away from the `ca-`/`custos-lab` tokens? | §3, the merged `CHG-hv02-vzdump-coverage` namespace choice |
| 3 | Ratify the VMID blocks (316 outside 300–313; prox01 1001–1018) before fleet build. | §4 |
| 4 | Replace cross-tenant template 9004 for non-JoL guests. | §5 |

## Review

Next review due: **2027-12-25**, or at the ~30-server Vilnius delivery if earlier.
At review, confirm: new guests are created only from declarative code against a
per-tenant golden template; YouGile is governed in its owning spoke, not as a
`ca-*` central VM; and no hand-built guest has been added to the fleet without a
code definition.
