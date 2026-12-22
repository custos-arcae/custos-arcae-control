# Change plan: implement the ADR-0005 §3 `ca-*` SCOPE.md carve-out

> Governance-doc change. This plan **authorises and specifies** a bounded edit to
> `SCOPE.md`; it does **not** deploy any guest. Guest creation is executed by
> [`20261219-ca-deployment-prox01.md`](20261219-ca-deployment-prox01.md), in the
> spoke, at its own approval.

## 0. Identification

| Field | Value |
| --- | --- |
| Change plan ID | `20261222-ca-scope-carveout` |
| Title | Narrow SCOPE.md carve-out for the five central `ca-*` service VMs |
| Change class | docs |
| Environment | N/A (governance doc). The carve-out governs hub records that pertain to `production/lt/lt-vilnius-01`, but the edit itself touches no device. |
| Runbook | none — governance-doc change class needs no companion playbook (AGENTS §2 is one-directional). |
| ADR | `docs/adr/0005-layered-ownership-map.md` §3 (Accepted 2026-12-22); dependency `docs/adr/0002` (Accepted 2026-12-22). |
| PR | link (fill on open) |
| Filed | 2026-12-22 |
| Status | Draft |

## 1. Roles

> Roles, not persons (GDPR Art. 5(1)(c)). Attribution lives in Git/PR history.

| Role | Team / handle |
| --- | --- |
| Executor | `platform-leads` (owner) |
| Approver | `platform-leads` + `security-reviewers` |
| Rollback owner | `platform-leads` |
| On-call during window | `platform-leads` |

## 2. Objective

ADR-0005 §3 (now **Accepted**) closes "Gap 1" by assigning the five central
`ca-*` service VMs to the hub, but only via a **companion SCOPE.md edit that was
deliberately deferred to a separate change class**. Until that edit lands, the
hub **contradicts its own scope** if it records any `ca-*` guest definition
(SCOPE.md Out-of-scope bullet 1 forbids VM/CT definitions). This plan implements
that edit: a **closed-list, provisioning-definition-only** carve-out, with every
existing guard preserved.

## 3. Scope

### 3.1 Target artefact and the closed VM list

The only file this plan edits is **`SCOPE.md`**. The carve-out names **exactly
five** guests (closed list; a sixth requires a superseding ADR):

| Guest | Reserved VMID* | Role |
| --- | --- | --- |
| `ca-vault` | 400 | secret infrastructure |
| `ca-monitoring` | 401 | infra monitoring / audit |
| `ca-registry` | 402 | container registry |
| `ca-mcp-server` | 403 | central MCP |
| `ca-hermes-server` | 404 | central coordination |

\* VMIDs are **referenced from** `20261219-ca-deployment-prox01.md §3` (reserved
block 400–419), **not invented here**; the guests are **not yet deployed**.

### 3.2 Explicitly out of scope

- Any `jol-*` / `vv-*` / `ja-*` tenant guest definition (stays in the owning spoke).
- Actual guest creation, IPs, sizing, or the deploy itself (`20261219-ca-deployment-prox01.md`, executed in the spoke).
- Adding a **sixth** `ca-*` VM.
- Any secret value or personal data.
- The **CODEOWNER binding** for the hub `ca-*` provisioning path (ADR-0005 open question #4) — a separate follow-up.

## 4. Maintenance window

**Not applicable — documentation change.** No device, service, or runtime is
touched; service impact is **none**; no downtime. The window table is omitted
with this justification (template §4).

## 5. Prerequisites (each is a stop condition)

- [ ] ADR-0005 is `Accepted` (verified 2026-12-22) and ADR-0002 is `Accepted` (verified 2026-12-22).
- [ ] The carve-out list is confirmed to be **exactly the five** named `ca-*` VMs and no others (ADR-0005 open question #1 — owner asserts here).
- [ ] The proposed SCOPE.md text introduces **no** secret value, **no** personal data, and **no** tenant-guest authority.
- [ ] The edit preserves the `host_vars/<inventory_hostname>.yml` naming invariant and the production change-plan gate.
- [ ] Plan approved by CODEOWNERS-required reviewers before the SCOPE.md edit is applied.

## 6. Pre-flight checks

```bash
# Runs on: the Ubuntu 26.04 workstation, hub repo
sed -n '42,66p' SCOPE.md                       # read the Out-of-scope section as it stands
git log --oneline -1 -- docs/adr/0005-layered-ownership-map.md
grep -n "ca-hermes-server\|ca-mcp-server\|ca-monitoring\|ca-vault\|ca-registry" docs/adr/0005-layered-ownership-map.md
```

| Check | Expected | Actual (paste) |
| --- | --- | --- |
| SCOPE.md bullet 1 present | "Runtime workloads. VM/CT definitions…" | |
| ADR-0005 Status | Accepted | |
| Five names match ADR | exactly five, no more | |

## 7. Apply steps (the SCOPE.md edit this plan authorises)

Executed as a **separate commit/PR after this plan is approved** (change-class
separation). Idempotent; reversible by `git revert`.

| # | Step | Gate | Reversible? |
| --- | --- | --- | --- |
| 1 | Add the carve-out clause below under `## Out of scope`, immediately after bullet 1. | this plan Approved | yes (`git revert`) |
| 2 | Add a CHANGELOG.md "Added" bullet noting the scope clarification. | same | yes |

**Proposed SCOPE.md clause (verbatim target text):**

```markdown
> **Named exception (ADR-0005 §3):** the hub **may** record the *provisioning
> definition* — guest creation, sizing, network attachment, and the service's own
> config — of exactly these five central infrastructure VMs: `ca-hermes-server`,
> `ca-mcp-server`, `ca-monitoring`, `ca-vault`, `ca-registry`. This is a closed
> list; adding a sixth requires a superseding ADR. The exception does **not**
> cover tenant application code or any `jol-*` / `vv-*` / `ja-*` guest, and every
> existing guard still applies (no secrets in Git, no personal data, production
> changes gated on a change plan, `host_vars/<inventory_hostname>.yml` invariant).
```

## 8. Verification

| Check | Command / observation | Success criterion |
| --- | --- | --- |
| Carve-out present & bounded | `grep -n "Named exception (ADR-0005" SCOPE.md` | clause exists; lists exactly five names |
| Tenant guests still excluded | `grep -n "jol-\` / \`vv-\` / \`ja-" SCOPE.md` | exclusion sentence intact |
| No secret/personal data introduced | `git diff` review + secret scan (CI) | clean |
| Markdown/lint unaffected | yamllint N/A (no YAML); CI `YAML & structure` pass | pass |
| Change-scope guard | docs-only diff (no `inventories/production/**`) | guard not triggered |

Evidence lives in the PR + CI run, not the restricted store (no device artefacts).

## 9. Stop conditions

- If the clause would widen beyond the five named VMs or grant hub authority over any tenant guest → **abort**.
- If any secret value or personal data appears in the diff → **abort**.
- If the edit alters the change-plan guard's production classification unexpectedly → **abort**.

## 10. Recovery

### 10.1 Rollback path

| # | Step | Command | Owner |
| --- | --- | --- | --- |
| 1 | Revert the SCOPE.md (+ CHANGELOG) commit | `git revert <sha>` then PR | `platform-leads` |

### 10.2 Worst case

Documentation-only; worst case is a reverted scope clause. No rebuild/restore
path is implicated. Time budget: minutes.

### 10.3 Evidence store

| Artefact | Location | Access |
| --- | --- | --- |
| Pre/post SCOPE.md diff | PR | repo reviewers |
| CI run URL | PR checks | repo reviewers |

## 11. Rollback deadline

Revertible at any time; no forward-repair dependency. Rollback owner
`platform-leads`; deadline = immediately, indefinitely (pure doc).

## 12. Post-execution

- [ ] Verification evidence attached to §8.
- [ ] CHANGELOG.md updated (governance-visible scope clarification).
- [ ] ADR-0005 §3 review item "carve-out landed and covers only the five `ca-*` VMs" can be ticked.
- [ ] Plan status → Executed.

## 13. Approvals

| Role | Team / handle | Decision | Date |
| --- | --- | --- | --- |
| Executor | `platform-leads` | | |
| Approver | `platform-leads` | | |
| Security reviewer | `security-reviewers` | | |

---

### Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC8.1 (change management) | §0, §1, §7, §10, §13 |
| ISO 27001 A.8.32 (change management) | §0, §7, §10, §13 |
| ISO 27001 A.5.3 (segregation of duties) | §3.2 (tenant guests excluded), §5 |
| GDPR Art. 5(1)(c) (data minimisation) | §1 (roles), §3.2 (no personal data) |
| GDPR Art. 9 / PCI-DSS SAQ-A (scope separability) | §3.2 / §7 clause keeps `jol-*`/`vv-*`/`ja-*` out of the hub |
