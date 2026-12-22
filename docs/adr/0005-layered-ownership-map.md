# ADR-0005: Layered ownership map and system-of-record boundaries

| | |
| --- | --- |
| Status | Accepted |
| Date | 2026-11-29 |
| Deciders | `@custos-arcae/platform-leads`, `@custos-arcae/security-reviewers` (teams, not individuals — GDPR Art. 5(1)(c)) |
| Applies to | `custos-arcae` organisation: hub (`custos-arcae-control`), spokes, `custos-arcae-datacenter`, `custos-arcae-hermes-agents`, and the pre-existing per-project infra repos |
| Depends on | ADR-0002 (Multi-project autonomous control-plane architecture) reaching `Accepted` |
| Related | ADR-0003 (site identity & naming), ADR-0004 (shared N2048 switch ownership — a worked instance of Layer 2) |
| Supersedes | — |

## Context

Four repositories now claim some part of "describing the estate", and the
boundaries between them are prose, not law:

- `custos-arcae-control` (hub) — declares host commissioning and managed-entity
  inventory, and *excludes* runtime workloads (SCOPE.md Out-of-scope bullet 1).
- `custos-arcae-datacenter` — declares the physical plant only; its SCOPE.md
  §1.2 excludes the VLAN/IP operational schema and workload placement, and §2
  P9 forbids copying rack photos (reference by opaque ID).
- the pre-existing per-project repos (`jol-infrastructure`,
  `viavitae-infrastructure`, `jolarca-infrastructure`) — today hold the *real*
  per-entity records (host docs, port tables, `host_vars`), including the
  multi-tenant N2048 material ADR-0004 is migrating out of `jol-infrastructure`.
- the three `custos-arcae-control-*` spokes (ADR-0002 §1) — currently **empty
  scaffolds** (only `.git`/`.gitignore`/`.idea`), so "the spoke owns the guests"
  is design intent, not an operating fact.

### Problem statement

1. **No authoritative boundary map.** Two of the four layers are contested. A
   proposal to create a fifth repo, `custos-arcae-infrastructure`, to
   "consolidate everything", made the ambiguity explicit: without a written map
   of who records *what*, consolidation proposals cannot be judged. That
   proposal is rejected (§Alternatives A).
2. **Gap 1 — `ca-*` has no home.** The five central service VMs
   (`ca-hermes-server`, `ca-mcp-server`, `ca-monitoring`, `ca-vault`,
   `ca-registry`) are guests, so SCOPE.md excludes them from the hub; but they
   are *central infrastructure*, so no tenant spoke owns them either. Neither
   the hub nor any spoke can currently record them without either violating
   SCOPE.md or forcing a tenant's repo to govern another tenant's plane.
3. **Interim reality vs target design.** Because the hub's Layer-2 roles
   (`proxmox_ve`, `proxmox_backup`, `switch_baseline`, `management_network`,
   `monitoring`) are empty scaffolds, the per-project repos are the only
   executable system of record today. This must be stated as a *bounded
   interim*, not allowed to silently harden into the permanent architecture —
   the same trap ADR-0004 §5 guards against for the switch.

This ADR decides **where truth lives per entity class**. Like ADR-0004, it
authorises **no** host change, **no** device change and **no** repository
creation; those follow under their own change plans once the map is accepted.

## Decision

### 1. The four-layer ownership map

For every entity, exactly one layer applies, and the layer selects the system
of record. **The layer decides the owner, never the physical machine**: two
tenants' VMs may share a hypervisor and still be recorded in different repos.

| Layer | Records | System of record (target) | Interim SoR today |
| --- | --- | --- | --- |
| **L1 — Physical plant** | racks, U-positions, power, PDU/UPS, cooling, cabling, as-built | `custos-arcae-datacenter` | same (documentation-only) |
| **L2 — Hosts, naming law, shared network defs** | physical hosts, firmware/iDRAC baseline, Proxmox install, host inventory + `asset_id`, shared VLAN/port model | **`custos-arcae-control` (hub)** | `jol-infrastructure` (see §4) |
| **L3 — Guests** | per-VM/LXC names, guest settings, IP/VLAN *usage*, migration register | **the owning project spoke** — *except* `ca-*` (§3) | `jol-/viavitae-/jolarca-infrastructure` |
| **L4 — Agent autonomy policy** | Hermes action-policy manifests, approval gates, MCP/RAG definitions | `custos-arcae-hermes-agents` (central) + per-project `*-hermes-agents` | same (already live) |

Corollaries that are now explicit, not inferred:

- **The hub records the server but never the tenants' VMs on it.** A guest
  definition in `custos-arcae-control` is out of scope (SCOPE.md Out-of-scope
  bullet 1) except under the narrow carve-out in §3.
- **The datacenter repo records rack/power but never the VLAN/IP operational
  schema.** Network addressing per ADR-0004 / the hub; rack/power per L1.
- **`VMID` is the numeric system of record** for a guest; the instance number
  in a name such as `lt-vilnius-01-jol-prod-rag01` is only a human label mapped
  to it (ADR-0003 §1).

### 2. L3 guests: routing by tenant

| VM class | Owner layer | Target repo | Interim repo |
| --- | --- | --- | --- |
| `jol-*` (mcp/rag/hermes + JoL business/app + Bitrix24) | L3 | `custos-arcae-control-journey-of-life` | `jol-infrastructure` |
| `vv-*` (mcp/rag/hermes + ViaVitae app) | L3 | `custos-arcae-control-viavitae` | `viavitae-infrastructure` |
| `ja-*` (mcp/rag/hermes + JolArca marketplace) | L3 | `custos-arcae-control-jolarca-marketplace` | `jolarca-infrastructure` |

**Hard rule (reaffirms ADR-0002 isolation):** a tenant's guest record is
**never** held in another tenant's repo. In particular, `vv-*` and `ja-*` must
not be configured or change-controlled inside `jol-infrastructure`, which is
Journey-of-Life-scoped and GDPR Art. 9. Doing so recreates the ownership
inversion ADR-0004 §Problem describes and blurs the PCI-DSS SAQ-A scope
separability of `ja-*` (ISO 27001 A.5.3, SOC 2 CC6.1/CC8.1).

### 3. Gap 1 — `ca-*` central service VMs: a narrow SCOPE.md carve-out

`ca-hermes-server`, `ca-mcp-server`, `ca-monitoring`, `ca-vault`,
`ca-registry` are **not tenant application workloads**; they are the central
infrastructure / management plane that SCOPE.md already declares in scope for
the hub (host inventory, patching, infrastructure monitoring, backup and
secret infrastructure — SCOPE.md In-scope #2, #3). Their guest definitions
therefore belong to the **hub**, under a **narrow, named carve-out** to the
runtime-workload exclusion.

The carve-out is bounded — this ADR authorises a **companion SCOPE.md edit**
that:

1. names the **five** `ca-*` service VMs explicitly (closed list; adding a
   sixth requires a superseding decision);
2. covers only the **provisioning definition** required to run each
   infrastructure service (guest creation, sizing, network attachment, the
   service's own config), **not** tenant application code, and **not** any
   `jol-`/`vv-`/`ja-` guest;
3. keeps every existing guard intact — no secrets in Git (reference by name /
   Vault path only), no personal data, production changes still gated on a
   change plan, `host_vars/<inventory_hostname>.yml` naming invariant preserved.

Rejected for this gap: a new central spoke repository for `ca-*` (§Alternatives
B) and folding them into `custos-arcae-hermes-agents` (§Alternatives C). A
carve-out was chosen because it reuses the hub role machinery that already
exists conceptually, adds no new CI blast radius, and does not create a second
system of record.

### 4. Interim dual-authority rule (until the map is executable)

Until the relevant **hub L2 roles are built** and the **spokes are filled**, the
pre-existing per-project repos remain the **interim system of record** for the
records named in §1/§2, exactly as ADR-0004 §5 does for the switch. During the
interim:

- the hub asserts **no** guest authority (and its `ca-*` authority is exercised
  only once the §3 SCOPE.md carve-out is committed and the roles are built);
- **only one authority acts per entity** — no parallel edits across repos;
- the non-deferrables below apply **today**, migration or not.

**Non-deferrables (a deferral of Migration does not suspend these):**

1. N2048 privilege-15 password **rotation** and hash / SNMP engine-ID
   **redaction** from the spoke dumps (values deliberately **not** reproduced
   here) — ADR-0004 gate 2.
2. ADR-0003 naming grammar — including the Lithuanian-diacritic ASCII
   transliteration rule and the readable-vs-opaque deanery-name decision —
   **settled before any new guest is minted**, otherwise the eventual migration
   becomes a rename of ~1,200 assets rather than a re-point of a register.

### 5. Migration verb table (applying the map to existing content)

| Verb | Meaning | Example |
| --- | --- | --- |
| **Leave** | content stays in the owning project | per-project guest definitions, terraform/kubernetes/app config |
| **Reference** | point at it by opaque ID, do not copy | rack/power/as-built from `custos-arcae-datacenter` |
| **Redact-then-move** | sanitise, then relocate declaratively | shared switch VLAN/port defs into the hub `switch_baseline`, gated on ADR-0004 preconditions |
| **Never** | must not be imported | raw `show running-config`/audit dumps with credential material |
| **Create** | new artefact the map requires | old-hostname→new migration register per ADR-0003 §6 |

### 6. Test for creating any new repository (settled)

A new repo is justified only if **all three** hold: (1) a named owner role plus
a runbook or change plan; (2) it does **not** duplicate an existing system of
record (SCOPE.md acceptance criterion #5); (3) the concern cannot be absorbed
by the existing hub-and-spoke split or by inventory topology. Scale is absorbed
by `inventories/production/<cc>/<site>/` nesting and by spokes — never by a new
top-level tree.

## Alternatives considered

| # | Option | Verdict | Rationale |
| --- | --- | --- | --- |
| A | Create `custos-arcae-infrastructure` to consolidate all per-project records | **Rejected** | Duplicates existing systems of record; merges a GDPR Art. 9 estate with a PCI-DSS SAQ-A estate into one CI blast radius and one CODEOWNERS file (ADR-0002 isolation); any wholesale import from `jol-infrastructure` risks carrying raw credential material (ADR-0004 Alternatives B). |
| B | Create a dedicated central spoke repo for the five `ca-*` VMs | **Rejected** | A whole repo for a closed list of five infrastructure VMs is a second system of record for a concern the hub already conceptually owns; over-reach. |
| C | Record `ca-*` guest definitions in `custos-arcae-hermes-agents` | **Rejected for provisioning** | That repo is Layer 4 (agent autonomy policy), not L3 provisioning. ca-hermes/ca-mcp *policy* belongs there; their *VM definition* does not. |
| D | Leave Gap 1 unresolved (no written home for `ca-*`) | **Rejected** | Forces the only working interim (`jol-infrastructure`) to govern the central plane, recreating the ownership inversion this map exists to prevent. |
| — | **Chosen:** hub owns `ca-*` provisioning via a narrow SCOPE.md carve-out | **Accepted (proposed)** | Single authority, no new repo, no cross-tenant leakage, reuses hub infrastructure scope. |

## Consequences

### Positive

- One authoritative layer per entity — disputes route to a rule, not a debate.
- Gap 1 closed by reusing existing hub scope machinery instead of a new repo.
- The interim state is named, bounded, and given explicit non-deferrables, so
  migration deferral remains a written decision with a trigger, not silent
  drift.
- Cross-tenant inversion (routing `vv-*`/`ja-*` through `jol-infrastructure`) is
  prohibited in the record, protecting PCI scope separability and Art. 9
  minimisation.

### Negative

- Requires a **companion SCOPE.md edit** to create the `ca-*` carve-out; until
  it lands, the hub cannot record `ca-*` without contradicting its own scope.
- The map's executability depends on unbuilt hub roles and empty spokes; the
  interim keeps several systems of record in one tenant's repo longer than the
  target design wants.
- A hand-written one-file-per-entity pattern (L2/L3) is sound at tens of
  entities but becomes fiction-prone past roughly 100 guests per project; a
  machine-readable inventory with generated views must supersede it at the
  ~1,200-guest build-out (deferred decision, see Open questions).

### Neutral

- Authorises no host, device, or repository change; each still needs its own
  change plan (AGENTS §6).
- Does not re-decide what ADR-0003 (naming) or ADR-0004 (switch) already own; it
  references them to avoid duplicating a system of record (criterion #5).

## Compliance mapping

| Control | How this decision satisfies it |
| --- | --- |
| SOC 2 CC3.1 (risk identification) | Records the interim ownership risk and its non-deferrables explicitly. |
| SOC 2 CC8.1 (change management) | Map adoption is gated on an ADR; each migration step still needs a change plan. |
| ISO 27001 A.5.3 (segregation of duties) | A tenant's record is never authorised through another tenant's repo/reviewers. |
| ISO 27001 A.5.9 / A.8.32 (asset inventory, change mgmt) | One system of record per entity class; VMID as numeric identity. |
| ISO 27001 A.8.22 (network segregation) | L2 shared VLAN/port model kept hub-side, separate from L3 usage. |
| GDPR Art. 5(1)(c) (data minimisation) | Deciders are roles; the map keeps Art. 9 content inside JoL's boundary and out of other tenants' repos. |
| GDPR Art. 9 / PCI-DSS SAQ-A (scope separability) | Prohibits governing `ja-*`/`vv-*` inside the Art. 9 `jol-infrastructure`, preserving a separable cardholder scope. |

## Open questions (implementation-time; non-blocking to acceptance)

> **Acceptance note (2026-12-22, owner):** the four-layer ownership map is **accepted**; the questions below are reclassified as **implementation-time decisions that do not block acceptance**. The stated dependency **ADR-0002 is now Accepted**, so this ADR's precondition is satisfied.

| # | Question | Blocks |
| --- | --- | --- |
| 1 | Confirm the §3 carve-out applies to exactly the five named `ca-*` VMs and no others. | SCOPE.md edit |
| 2 | Is the deferral posture (no migration until the ~30 Vilnius servers land) formally accepted, with the §4 non-deferrables as its conditions? | §4 |
| 3 | At ~100+ guests/project, adopt machine-readable guest inventory (NetBox-class) as authoritative with generated views, or stay Ansible-only? (deferred, not answered here) | Future ADR |
| 4 | Which named owner role is CODEOWNER of the hub `ca-*` provisioning path once the carve-out lands? | CODEOWNERS binding (AGENTS §5.1) |

## Review

Next review due: **2027-11-29** (or upon acceptance of ADR-0002, whichever is
earlier). At review, confirm:

- The four-layer map is the sole authority for entity-class disputes and no
  un-mapped system of record has appeared.
- The §3 SCOPE.md carve-out landed and covers only the five `ca-*` VMs.
- The interim dual-authority rule ended (or is still justified with a dated
  trigger), and both non-deferrables were executed.
- No `vv-*`/`ja-*` record is governed inside `jol-infrastructure`.
- The machine-readable-inventory question (#3) has been decided if guest counts
  approached ~100 per project.
