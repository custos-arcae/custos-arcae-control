# ADR-0006: ca-* control-plane host-split placement

| Field | Value |
| --- | --- |
| Status | Accepted |
| Date | 2026-12-17 |
| Review due | 2027-06-17 |
| Deciders | `platform-leads` |
| Depends on | ADR-0002 (multi-project architecture), ADR-0005 (layered ownership map) |
| Related | `docs/roadmaps/2026-12-17-hermes-first-sprint.md` §7 (W5 host-split gate) |

## Context

ADR-0002 defines five central `ca-*` service guests — `ca-hermes-server`,
`ca-mcp-server`, `ca-monitoring`, `ca-vault`, `ca-registry` — as the Custos
ARCAE management plane, and ADR-0005 assigns them to the hub as a bounded
carve-out. As of 2026-12-19 these guests are **not yet deployed** (verified on
`pve-prod-hv02` via `qm list`/`pct list`: only the tenant agent trios 301-309
and templates exist; no `ca-vault`/`ca-monitoring`/`ca-registry`). The estate's
intended Proxmox targets are the Dell R640 nodes `prox01` (primary) plus
`prox02`/`prox03`; the former interim node `pve-prod-hv01` has been
decommissioned. This ADR therefore sets a **pre-deployment placement policy**:
where the guests *will* be placed, so they are not born into a single failure
domain.

If all five `ca-*` guests were placed on one host, that host would be one
kernel, one root credential, one power domain, and one blast radius for the
entire control plane and its co-resident tenants: a single compromise, hard
lockup, or maintenance window would take down secrets (`ca-vault`), the
audit/observability store (`ca-monitoring`), and the agent control path
(`ca-hermes-server`, `ca-mcp-server`) simultaneously — aggravating roadmap
risks R1 (Vault reachability) and R2 (token blast radius).

## Decision

**Adopted by the owner on 2026-12-22.** Dependencies ADR-0002 and ADR-0005 are
Accepted. This records the logical placement policy only; the physical node /
PBS bindings remain deferred to a `proxmox-ve` change plan and are **not**
authorised by this acceptance (see §Physical bindings deferred).

Split the `ca-*` guests by **trust role across at least two Proxmox nodes**, so
no single node holds both the secret/observability tier and the agent-execution
tier:

- **Node A (trust anchor):** `ca-vault` + `ca-monitoring`
  - Holds secrets and the audit/observability store, separated from the agent
    runtime so a compromised agent host cannot read Vault or tamper with the
    audit trail in place.
- **Node B (agent runtime):** `ca-hermes-server` + `ca-mcp-server` + `ca-registry`
  - Holds the autonomous-agent coordination, the MCP tool gateway, and the
    container image registry.

The split is expressed by **trust role, not machine identity**: the ownership
layer (ADR-0005) decides the owner; this ADR decides the failure-domain
separation.

## Consequences

- **Positive:**
  - Reduces blast radius: Vault/audit and the agent runtime no longer share a
    kernel, credential store, or power domain.
  - Maps to **SOC 2 A1.1 (availability)** and **CC6.6 (boundary / external
    access)**, and **ISO/IEC 27001 A.8.20 (networks security)** and
    **A.8.22 (segregation of networks / services)**.
  - Makes roadmap tasks S0-2 (Vault custody) and S0-3 (WORM audit store)
    meaningful: they can reside on a node the agent runtime cannot write.
- **Negative / costs:**
  - Requires a second Proxmox host with capacity and a PBS target, plus
    cross-node networking on the management VLAN.
  - Adds operational surface (two hosts to patch, monitor, and back up).
- **Owner roles:** `platform-leads` (decision), `virtualisation-owners`
  (execution), `security-reviewers` (change-plan approval).

## Physical bindings deferred (explicit)

This ADR records the **logical placement policy only**. Concrete Proxmox node
names and PBS `asset_id`s are **deliberately not stated here** and must not be
invented (AGENTS §1.5). The intended candidate hosts are the Dell R640 nodes
`prox01` (primary) and `prox02`/`prox03`, which satisfy the ≥2-node
requirement — but their current Proxmox state is **unverified** and must be
confirmed before assignment. The mapping of "Node A" / "Node B" to real hosts,
the PBS target, and the VLAN/bridge wiring are to be set in a **spawned change
plan** under `docs/change-plans/` (change class: `proxmox-ve` /
`management-network`), instantiated from the roadmap §7 W5 gate, and must not
be applied to `inventories/production/**` until that plan is approved.
(`pve-prod-hv01`, previously a candidate, is decommissioned and out of scope.)

## Options considered

- **A — keep all five on one host (status quo):** rejected; single blast radius
  for secrets + agent runtime + audit.
- **B — split across ≥2 nodes by trust role (chosen):** minimal viable
  separation; Vault/monitoring isolated from the agent runtime.
- **C — one node per `ca-*` guest (full isolation):** rejected as
  over-capacity for a two-node estate at this stage; revisit as the estate
  grows.

## Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 A1.1, CC6.6 | Decision, Consequences |
| ISO/IEC 27001 A.8.20, A.8.22 | Consequences |
| GDPR Art. 5(1)(c) (roles, not persons) | Consequences (owner roles) |
