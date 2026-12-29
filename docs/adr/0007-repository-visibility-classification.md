# ADR-0007: Repository visibility classification

| Field | Value |
| --- | --- |
| Status | Accepted — **narrowed by owner ruling of 2026-12-29**: Decision item 4's "may stay public" allowance is closed at launch (≈ 30 working days, counted 2027-02-11), when **every** repository becomes private and stays private. Recorded in ADR-0016 §0 R2; body unchanged per the edit convention below. |
| Date | 2026-12-19 |
| Review due | 2027-06-19 |
| Deciders | `platform-leads`, `security-reviewers` |
| Depends on | ADR-0002 (multi-project architecture), ADR-0005 (layered ownership map) |
| Related | `docs/roadmaps/2026-12-17-hermes-first-sprint.md` S0-1, §9 (visibility-classification rule) |

## Context

`custos-arcae-control` is currently **public** (verified live via the GitHub
API). As the estate-wide IaC control plane it records material that is
operationally sensitive even without secrets: management-network segmentation,
the physical/virtual topology (`pve-prod-hv02`, the `ca-*` control-plane guests,
co-resident tenant guests), shared-switch port allocations, and secret
*references* by name. ADR-0005 assigns these to the hub; the roadmap already
flags `custos-arcae-hermes-agents` (public) vs `custos-arcae-datacenter`
(private) as an **inconsistent classification of the same sensitivity class**
(roadmap risk R5, task S0-1).

There is no rule stating which repositories in the hub-and-spoke topology are
public vs private, so visibility is currently accidental rather than governed.

## Decision

**Adopted by the owner on 2026-12-22.** Dependencies ADR-0002 and ADR-0005 are
Accepted. This records the classification policy only; the actual public→private
visibility change remains a deliberate **owner GitHub-settings action** (see
§Explicit note) and is **not** performed by this ADR or by the agent.

Adopt a **visibility classification rule** applied per repository, and set
`custos-arcae-control` accordingly.

1. **Classification test** — a repository is **private** if it contains *any* of:
   - management/data-plane network topology or segmentation detail;
   - host inventory, naming, or asset identifiers for production systems;
   - references (even by name) to secrets, tokens, or credential locations;
   - agent autonomy policy that reveals approval-gate internals.
   It may be **public** only if it is documentation-only and contains none of
   the above.
2. **`custos-arcae-control` -> Private.** It satisfies multiple private triggers
   (network topology, host inventory, secret references). The no-secrets-in-Git
   rule still applies regardless of visibility.
3. **`custos-arcae-hermes-agents` -> Private** (matches S0-1; same class as
   `custos-arcae-datacenter`, which is already private).
4. Purely presentational/marketing repositories may stay public; the rule is
   evaluated per repository, not per organisation.

## Consequences

- **Positive:**
  - Removes passive disclosure of site topology and segmentation to the public
    internet; aligns the hub with `custos-arcae-datacenter`.
  - Supports **SOC 2 CC6.6 / CC6.1** and **ISO/IEC 27001 A.8.20 / A.8.22**
    (network and access segregation), and **GDPR** by limiting exposure of the
    estate that processes Art. 9 data.
- **Negative / costs:**
  - Flipping a public repository to private drops inbound links, stars, forks,
    and any CI/token assumptions that relied on public read; collaborators need
    explicit access.
  - Any previously public content must be assumed already mirrored — treat
    exposed topology as needing review/rotation, not merely re-hidden.
- **Owner roles:** `platform-leads` (decision + execution),
  `security-reviewers` (approval).

## Explicit note — the visibility change itself is an owner action

This ADR records the **classification policy only**. The actual change
(public -> private) is a **GitHub settings mutation performed by the repository
owner/admin** (Settings -> General -> Change repository visibility, or
`gh api -X PATCH repos/custos-arcae/custos-arcae-control -f private=true`). It is
**not** performed by this ADR and **not** performed by the agent; it must be a
deliberate, recorded decision (AGENTS §5.1 / §8), not a side effect.

## Options considered

- **A — leave public:** rejected; passive topology disclosure contradicts the
  hub's own SOC 2 / ISO posture.
- **B — private for all control-plane repositories (chosen):** consistent,
  minimal blast radius.
- **C — public with a "no sensitive refs" scrub:** rejected as fragile —
  topology and inventory are the repository's purpose, so scrubbing defeats it.

## Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC6.1, CC6.6 | Decision, Consequences |
| ISO/IEC 27001 A.8.20, A.8.22 | Consequences |
| GDPR (minimise exposure of the Art. 9 estate) | Consequences |
