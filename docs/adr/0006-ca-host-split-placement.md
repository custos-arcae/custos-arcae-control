# ADR-0006: ca-* control-plane host-split placement

| Field | Value |
| --- | --- |
| Status | Proposed |
| Date | 2026-12-17 |
| Review due | 2027-06-17 |
| Deciders | `platform-leads` |
| Depends on | ADR-0002 (multi-project architecture), ADR-0005 (layered ownership map) |
| Related | `docs/roadmaps/2026-12-17-hermes-first-sprint.md` §7 (W5 host-split gate) |

## Context

ADR-0002 defines five central `ca-*` service guests — `ca-hermes-server`,
`ca-mcp-server`, `ca-monitoring`, `ca-vault`, `ca-registry` — as the Custos
ARCAE management plane, and ADR-0005 assigns them to the hub as a bounded
carve-out. Per the recorded live state these currently collapse onto a single
Proxmox host (`pve-prod-hv02`): one kernel, one root credential, one power
domain, one blast radius for the entire control plane *and* its co-resident
tenants. A single host compromise, hard lockup, or maintenance window would
take down secrets (`ca-vault`), the audit/observability store
(`ca-monitoring`), and the agent control path (`ca-hermes-server`,
`ca-mcp-server`) simultaneously. This aggravates roadmap risks R1 (Vault
reachability) and R2 (token blast radius).

## Decision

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
invented (AGENTS §1.5). The mapping of "Node A" / "Node B" to real hosts, the
PBS target, and the VLAN/bridge wiring are to be set in a **spawned change
plan** under `docs/change-plans/` (change class: `proxmox-ve` /
`management-network`), instantiated from the roadmap §7 W5 gate, and must not
be applied to `inventories/production/**` until that plan is approved.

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
