# ADR-0004: System-of-record ownership for the shared Dell N2048 access switch

| | |
| --- | --- |
| Status | Accepted |
| Date | 2026-11-28 |
| Deciders | `@custos-arcae/platform-leads`, `@custos-arcae/security-reviewers`, `@custos-arcae/network-owners` (teams, not individuals — GDPR Art. 5(1)(c)) |
| Applies to | `custos-arcae-control` (hub), `custos-arcae-control-journey-of-life` (spoke), `journeyoflife-org/jol-infrastructure` |
| Depends on | ADR-0002 (Multi-project autonomous control-plane architecture) reaching `Accepted` |
| Supersedes | — |

## Context

The Dell EMC Networking **N2048** (firmware 6.7.1.24) at production site
`lt-vilnius-01` is the site access switch. Its running configuration carries
VLANs that serve **every** estate, not one project:

| VLAN | Name | Serves |
| --- | --- | --- |
| 10 | MGMT-CORE | switch mgmt, iDRAC, storage mgmt, admin workstation |
| 20 | WORKSTATIONS | dev/test workstations |
| 30 | LLM | GPU/LLM inference |
| 40 | AI-SERVICES | RAG / MCP / Hermes VMs |
| 50 | MARKETPLACE | JolArca Marketplace |
| 60 | PROXMOX | hypervisor management NICs |
| 70 | STORAGE-ISCSI | iSCSI fabric |
| 85 | PBS-BACKUP | backup replication |
| 90 | OFFSITE-DR | offsite / DR |

Uplink `Gi1/0/48` is a trunk to the MikroTik RB5009, which performs
inter-VLAN routing. The switch management address is `10.10.10.2/24`
(default-gateway `10.10.10.1`).

Under ADR-0002 §3 (trust zones), **switches are Zone 1 — Infrastructure**, and
Zone 1 is owned by the **hub** (`custos-arcae-control`). In practice, however,
the switch's system of record today lives in a **project spoke**:
`journeyoflife-org/jol-infrastructure/docs/network/`, comprising a narrative
port table plus raw `show running-config` / audit dumps. That repo's change
control (`.github/ISSUE_TEMPLATE/infra-change-request.yml`) and CODEOWNERS are
scoped to Journey of Life, not to the central infrastructure estate.

### Problem statement

This is an **ownership inversion**: a shared, multi-tenant Zone-1 device is
documented and change-controlled inside one tenant's repository. Its concrete
effects:

1. **Cross-project governance leakage.** An infrastructure change to the shared
   switch that affects Proxmox, PBS, LLM or Marketplace must nonetheless be
   authorised through JoL's change-request process and reviewers.
2. **The hub cannot manage what it does not model.** `custos-arcae-control`
   has no declarative representation of a device ADR-0002 assigns to it.
3. **Truth forks and drifts.** The spoke port table lists the admin workstation
   at `10.10.10.50`; the live host is `10.10.10.51`. A narrative document with
   no machine verification will continue to drift.
4. **Secrets in Git.** The spoke's running-config/audit dumps commit device
   credential material — a privilege-15 admin password hash and an SNMP engine
   identifier. (Values are deliberately **not** reproduced here.) This is an
   exposure that must be remediated regardless of the ownership decision, and it
   is the reason a wholesale file move into the hub is prohibited (§Alternatives B).

### Hub readiness (verified 2026-11-28)

The hub is **not** currently able to receive this device as declarative config:

- `ansible/roles/switch_baseline/` is an **empty scaffold** — no `defaults`,
  `tasks`, `meta`, `handlers` or `templates` content is tracked. The same is
  true of `management_network`, `monitoring`, `proxmox_ve`, `proxmox_backup`.
- The only tracked playbook is `ansible/playbooks/baseline-hosts.yml`; there is
  **no** switch/network playbook.
- There is no offline fixture harness for switch logic (the existing harness
  under `ansible/tests/offline/` covers `dell_host_baseline` only).

Therefore "the hub owns the switch" is a decision that **creates a build
obligation**, not a description of a ready landing spot.

## Decision

### 1. Ownership

`custos-arcae-control` (the hub) becomes the **system of record** for the
N2048 as Zone-1 shared infrastructure. Rationale: ADR-0002 §3 places switches
in Zone 1 (hub-owned), and a multi-tenant device cannot be owned by a single
tenant's spoke without cross-project governance leakage.

### 2. Representation

The switch is modelled **declaratively and reviewably**, driven from inventory:

- VLAN definitions, per-port access/trunk assignment, port-security policy and
  port descriptions become role inputs (`switch_baseline`) and inventory data.
- **Credentials live in Vault and are referenced by name only** (admin/enable
  password, SNMP community, any API token). No plaintext or hashed secret is
  committed.
- Raw `show running-config` / audit **dumps are not imported** into the hub.
  They remain point-in-time evidence in the spoke (see §3).
- Verification is read-only and idempotent, added to `verify-site.yml`, so
  drift between declared and actual switch state is detectable without a
  maintenance window.

### 3. Spoke residual and history

`jol-infrastructure` retains JoL-specific evidence and the historical port
table / audit dumps, but **stops being the authority** for the shared switch.
On migration completion, the JoL port table receives a **superseding pointer**
to the hub as the new system of record. History is preserved, not deleted
(consistent with the port table's own "add a dated row, never erase" convention).

### 4. Migration is gated — all of the following must hold first

1. **ADR-0002 is `Accepted`** (it is currently `Proposed`, and untracked on
   some branches).
2. **Credential remediation complete:** the exposed privilege-15 password is
   **rotated**, and the password hash + SNMP engine ID are **redacted** from the
   spoke dumps. Rotation is evidenced in the restricted store, not in Git.
3. **`switch_baseline` is built** to model the Dell EMC N2048 (NOS 6.7.x):
   `defaults/main.yml`, `tasks/main.yml`, `meta/main.yml`, `README.md`
   (inputs, outputs, verification, rollback), a switch playbook, and an
   **offline fixture** so CI can exercise it device-free (mirroring the
   `dell_host_baseline` harness; see AGENTS §5).
4. **A change plan** exists under `docs/change-plans/` (executor role, approver
   role, target device, window, pre-flight, apply, verification, stop
   conditions, recovery, rollback owner/deadline).
5. **CODEOWNER sign-off**, including a `@custos-arcae/network-owners` team that
   **must first be created and granted write access** — today that team does not
   exist, so the CODEOWNERS line for network paths is inert (AGENTS §5).

### 5. Transitional dual-authority rule

Until gates 1–5 are all satisfied and migration is executed, `jol-infrastructure`
**remains the interim system of record**. The hub asserts **no** authority over
the switch in the interim. This prevents two competing "authorities" during the
transition and keeps every change routed through one approved process.

### 6. Scope boundary of this ADR

This ADR decides **where truth lives** for the N2048. It does **not** authorise
any device change. Each physical switch change still requires its own change
plan and maintenance window (AGENTS §6). The MikroTik RB5009 router is Zone 1
as well but is handled by a **follow-on** decision (§Open questions 3), not here.

## Alternatives considered

| # | Option | Verdict | Rationale |
| --- | --- | --- | --- |
| A | Keep the N2048 owned by `jol-infrastructure` (status quo) | **Rejected** | Cross-project governance leakage; the hub cannot manage a device it does not model; contradicts ADR-0002 zone ownership. |
| B | Move the raw docs (port table + `.txt` dumps) wholesale into `custos-arcae-control/network/` | **Rejected** | Imports committed credential material → violates README "No secrets in Git", SCOPE out-of-scope, AGENTS §1.1; fails CI `gitleaks`/`detect-secrets`; forks a narrative doc that will drift. |
| C | Duplicate the port table in both repos | **Rejected** | Two systems of record; drift already demonstrated (`.50` vs `.51`); violates SCOPE acceptance criterion #5. |
| D | Create a dedicated `custos-arcae-network` repository | **Deferred** | Premature for a single site; `switch_baseline` is already in the hub's declared scope. Revisit at EU multi-site expansion (ADR-0002 Phase 5), which may supersede this ADR. |
| — | **Chosen:** hub owns the switch declaratively via `switch_baseline`; spokes retain evidence and reference the hub | **Accepted (proposed)** | Aligns ownership with ADR-0002 trust zones; single machine-verifiable truth; secrets out of Git; no cross-project leakage. |

## Consequences

### Positive

- One Zone-1 system of record, aligned to ADR-0002 trust zones.
- Declarative, reviewable, offline-testable switch config that fits the
  existing CI harness model.
- Credential material removed from Git and centralised in Vault.
- Cross-project infrastructure changes are authorised by infrastructure
  reviewers, not by one project's reviewers.
- Drift becomes detectable via read-only `verify-site.yml` checks.

### Negative

- **Real build effort:** `switch_baseline`, a switch playbook, inventory model
  and offline fixtures do not exist yet and must be written before migration.
- Requires creating and wiring a `@custos-arcae/network-owners` team for
  CODEOWNERS to bind.
- JoL must formally relinquish authority — a change-management coordination
  step across two orgs.
- The dual-authority transition window demands discipline (interim SoR must be
  respected; no parallel edits).

### Neutral

- This ADR changes **where truth lives**, not the device. Physical switch
  configuration is unchanged by accepting it.
- EU multi-site expansion (ADR-0002 Phase 5) may warrant a dedicated network
  repository and could supersede this decision.

## Compliance mapping

| Control | How this decision satisfies it |
| --- | --- |
| SOC 2 CC6.1 (logical access) | Switch credentials move to Vault, referenced by name; committed hash rotated and redacted. |
| SOC 2 CC8.1 (change management) | Ownership change is gated on an accepted ADR + change plan + CODEOWNER sign-off. |
| ISO 27001 A.5.3 (segregation of duties) | Infrastructure reviewers own infrastructure; a project spoke no longer authorises shared-device changes. |
| ISO 27001 A.8.22 (network segregation) | Declarative VLAN/port model makes the segregation boundary reviewable and verifiable. |
| ISO 27001 A.8.15 (logging) | Read-only verification and change plans provide an auditable trail of switch state. |
| ISO 27001 A.8.32 (change management) | Single system of record removes conflicting change authorities. |
| GDPR Art. 5(1)(c) (data minimisation) | Deciders are role/team handles; no natural-person data introduced. |
| GDPR Art. 32 (security of processing) | Remediation of the committed credential exposure is a precondition, not an afterthought. |

## Open questions (implementation-time; non-blocking to acceptance)

> **Acceptance note (2026-12-22, owner):** the hub-ownership ruling for the shared
> N2048 is **Accepted**; dependency **ADR-0002 is now Accepted**. Items below are
> reclassified as implementation-time, non-blocking. Q1 (the switch is shared across
> all four estates) is confirmed by its VLANs spanning every project.
>
> **Non-deferrable — NOT waived by this acceptance:** P0 (rotate the exposed N2048
> privilege-15 password; redact the hash and SNMP engine ID from spoke dumps;
> record rotation evidence in the restricted store) remains a live security
> obligation and must be executed and evidenced before the hub acts as system of
> record (GDPR Art. 32; ADR-0005 §4 non-deferrable).

| # | Question | Blocks |
| --- | --- | --- |
| 1 | Confirm the N2048 is the **shared** datacentre access switch for all four estates (evidence strongly indicates yes — its VLANs span every project). If it were JoL-only, ownership stays in the spoke and this ADR is withdrawn. | Acceptance |
| 2 | Does `switch_baseline` target the Dell EMC NOS 6.7.x provider/connection method, and is that automatable offline, or is the switch CLI-only (as the port table notes for BPDU guard)? Determines role design. | Gate 3 |
| 3 | Is the MikroTik RB5009 (inter-VLAN router, also Zone 1) brought under hub ownership in this ADR or a follow-on? | Scope |
| 4 | Where do the historical audit dumps live long-term, and how is the credential-rotation evidence recorded in the restricted store? | Gate 2 |

## Implementation plan (phased; each phase needs its own change plan)

| Phase | Work | Exit criteria |
| --- | --- | --- |
| P0 | Rotate exposed switch credential; redact hash + SNMP engine ID from spoke dumps; record rotation evidence in restricted store. | No secret material remains in either repo's working tree. |
| P1 | Build `switch_baseline` (defaults/tasks/meta/README), switch playbook, inventory model, offline fixture. | CI runs the switch fixture device-free and green; lint/syntax clean. |
| P2 | Create `@custos-arcae/network-owners`; wire CODEOWNERS for switch/network paths. | CODEOWNERS line resolves to a real team with write access. |
| P3 | Import sanitized declarative switch config into the hub; add read-only checks to `verify-site.yml`. | Declared config matches live switch; drift check passes. |
| P4 | Add superseding pointer in the JoL port table; hub becomes authoritative; interim dual-authority rule ends. | One system of record; JoL doc references the hub. |

## Review

Next review due: **2027-11-28** (or on ADR-0002 Phase 5 EU multi-site kickoff,
whichever is earlier). At review, confirm:

- The hub is the sole system of record for the N2048 and drift checks are green.
- No credential material for the switch exists in any repository.
- `switch_baseline` remains accurate to the deployed firmware.
- The MikroTik RB5009 ownership question (§Open questions 3) has been resolved.
- A dedicated network repository is still not warranted (else supersede).
