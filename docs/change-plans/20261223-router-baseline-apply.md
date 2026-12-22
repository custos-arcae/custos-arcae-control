# Change plan: apply the router_baseline model to the live RB5009 (ADR-0012 apply)

> **Device-mutating change class.** This plan authorises pushing the declared
> routing/NAT/firewall model to the **live** shared MikroTik RB5009 inter-VLAN
> router. It is the apply counterpart to
> `20261223-router-baseline-build.md` (which only built the code). It requires a
> maintenance window, a tested console path, a staged whole-config revert, and
> **RouterOS lab-validation done**. No secret value and no unverified identifier
> appears here.

## 0. Identification

| Field | Value |
| --- | --- |
| Change plan ID | `20261223-router-baseline-apply` |
| Title | Apply the RB5009 routed-interface/NAT/firewall model to the live device |
| Change class | switch |
| Environment | production/lt-vilnius-01 |
| Runbook | [`docs/runbooks/baseline-router.md`](../runbooks/baseline-router.md) (apply); [`docs/runbooks/verify-site.md`](../runbooks/verify-site.md) (pre/post drift); [`docs/runbooks/rotate-switch-credential.md`](../runbooks/rotate-switch-credential.md) (credential-rotation pattern) |
| Role / playbook | [`ansible/roles/router_baseline/`](../../ansible/roles/router_baseline/) · [`ansible/playbooks/baseline-router.yml`](../../ansible/playbooks/baseline-router.yml) |
| ADR | `docs/adr/0012-rb5009-ownership.md` §Decision 2/3, §5 (Accepted 2026-12-23) |
| PR | link (fill on open) |
| Filed | 2026-12-23 |
| Status | Draft |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `@custos-arcae/network-owners` |
| Approver | `@custos-arcae/security-reviewers` + `@custos-arcae/platform-leads` |
| Rollback owner | `@custos-arcae/network-owners` |
| On-call during window | `@custos-arcae/network-owners` |

## 2. Objective

Make the live RB5009 match the hub's declared routing/NAT/firewall model so drift
is zero and `verify-site.yml` reports a match (ADR-0012 §Decision 2). This is the
first real device write via `router_baseline` and is gated behind lab validation
of the RouterOS command/API surface (ADR-0012 open Q2). It is a **single-site L3
apply**; it does not by itself re-point the interim system of record (ADR-0012
§6), which is a separate, later step once this device is authoritatively governed
from the hub.

## 3. Scope

### 3.1 Target device (real values supplied at execution, not invented)

| Field | Value |
| --- | --- |
| Device | MikroTik RB5009, site `lt-vilnius-01`; inter-VLAN router, gateway of record `10.10.10.1` (from ADR-0004 §Context — the N2048 default-gateway) |
| Inventory hostname | `TODO(network-owners): <per ADR-0003 §1 grammar, e.g. lt-vilnius-01-<network-role>NN>` — **scaffolded** as placeholder `lt-vilnius-01-rtr-todo` (must be renamed to the real name, filename == hostname) |
| `asset_id` | `TODO(network-owners): <real RB5009 asset_id>` — **must be filled into this plan before the apply PR**, which adds `inventories/production/lt-vilnius-01/host_vars/<hostname>.yml` with `asset_id:`; `check_change_plan.py` requires that value to appear in this plan (class token `switch`) |
| Routed VLANs in scope | the estate VLAN set ADR-0012 §Context enumerates (MGMT-CORE 10 … OFFSITE-DR 90) — final list is a site decision, not invented here |
| Trunk kept intact | `Gi1/0/48` ↔ RB5009 trunk — see §3.2; any change touching **both** devices is a coordinated plan (ADR-0012 §Decision 3) |

### 3.2 Explicitly out of scope

- The N2048 L2 VLAN/port apply (plan `20261222-switch-baseline-apply.md`).
- Changing the `Gi1/0/48` ↔ RB5009 trunk **in this plan** — a spanning change needs a single coordinated change plan naming both devices (ADR-0012 §Decision 3).
- Re-pointing the interim system of record / migrating docs (ADR-0012 §6) — a later step after this apply is stable.
- Building or changing `router_baseline` code — that is the build plan, already merged.

## 4. Maintenance window

| Field | Value |
| --- | --- |
| Start / End | `TODO(network-owners)` — off-peak, booked |
| Expected duration | 45–60 min |
| Service impact | **elevated risk** — this router performs inter-VLAN routing and firewall for **every** estate VLAN; a mis-applied route/NAT/firewall rule can sever management and all tenants at once. Unlike the L2 switch, the blast radius is whole-site. |
| Affected services | inter-VLAN traffic for routed VLANs; NAT egress; SNMP monitoring |
| Communication sent to | `@custos-arcae/platform-leads`, on-call, affected tenant-owner teams |

## 5. Prerequisites (each is a stop condition)

- [ ] **ADR-0012 `Accepted`** (done 2026-12-23) **and §5 migration gates 1–5 satisfied**.
- [ ] **RouterOS lab validation done**: the command/API surface for every construct in the model (routed interfaces, NAT, firewall filter, mgmt) was exercised on a **non-production** device; `router_baseline_validated=true` is justified (ADR-0012 open Q2).
- [ ] **Credential hygiene confirmed**: ADR-0012 §5.2 — establish whether any RouterOS export with credentials exists in any repository (open Q3). If it does, rotate + redact and evidence in the restricted store **as a precondition** (pattern: `rotate-switch-credential.md`). If none exists, record that finding.
- [ ] **Console / out-of-band path tested** (serial or a management path independent of the routed plane) — a router lockout is whole-site.
- [ ] **Saved config (`/export`, redacted) + timer-guarded whole-config revert staged** — no reliable per-rule rollback on a live-routing device.
- [ ] **Read-only drift report reviewed** via `verify-site.yml`; the intended diff understood line by line.
- [ ] **Coordinated trunk plan** filed if any model change also touches the N2048 (ADR-0012 §Decision 3); otherwise assert no trunk change here.
- [ ] Real `asset_id` and inventory hostname filled into §3.1; `host_vars/<inventory_hostname>.yml` named to equal the inventory hostname (ADR-0003 invariant).
- [ ] Change plan approved by all CODEOWNERS-required reviewers.

## 6. Pre-flight checks

```bash
# Runs on: the control node, inside the window. Read-only first.
cd ansible
ansible-playbook -i ../inventories/production/lt-vilnius-01/hosts.yml \
  playbooks/verify-site.yml --limit <router-host> -e verify_site_fail_on_drift=false
# Confirm console reachable and revert staged before any write.
```

| Check | Expected | Actual (paste) |
| --- | --- | --- |
| Pre drift report captured | non-mutating, router drift lines listed | |
| Console login works | RouterOS prompt reachable out-of-band | |
| Revert staged + timer armed | confirmed on device | |

## 7. Apply steps (gated; ordered)

| # | Step | Command | Gate | Reversible? |
| --- | --- | --- | --- | --- |
| 1 | Add router inventory (hostname, `asset_id`, routed-interface/NAT/firewall model, credential env-var NAMES) — **scaffold opened** as `inventories/production/lt-vilnius-01/host_vars/lt-vilnius-01-rtr-todo.yml` + `management_routers` group + `group_vars/management_routers.yml` (shared L3 defaults), all identity values left empty/`TODO(network-owners)` (no invented asset_id/IP) | PR to `inventories/production/lt-vilnius-01/` | this plan approved | revert PR |
| 1b | Fill real hostname + `asset_id` into §3.1 and rename the host_vars file to the real hostname | follow-up PR to `inventories/production/lt-vilnius-01/` | network-owners supply values | revert PR |
| 2 | Apply model to device | `ansible-playbook -i ../inventories/production/lt-vilnius-01/hosts.yml playbooks/baseline-router.yml --limit <router-host> -e custos_production_change_enabled=true -e custos_change_plan=docs/change-plans/20261223-router-baseline-apply.md -e router_baseline_apply=true -e router_baseline_validated=true` | Q2 validated + Q3 hygiene done | whole-config revert |
| 3 | Reboot **only if the plan names it** | add `-e router_baseline_allow_reboot=true` | rarely correct — RouterOS applies live; gate prevents implicit outage | restore prior config |

## 8. Verification

| Check | Command / observation | Success criterion |
| --- | --- | --- |
| Drift cleared | re-run §6 `verify-site.yml` | `router_baseline_drift` empty |
| Management path alive | pinned ping to the router mgmt address; console still reachable | replies |
| Inter-VLAN routing intact | ping across a sampled VLAN pair through the router | reaches as designed |
| Firewall/NAT expected | `/ip firewall print` on console | matches model; no unintended default-drop |
| Audit event | `router_baseline.complete` in audit log | present, `apply: true` |

Evidence → restricted store (ADR-0010), not Git.

## 9. Stop conditions

- Console path not proven or revert not staged → do not apply.
- Management or a tenant path lost mid-apply → trigger the staged whole-config revert immediately.
- Any credential value appears in a log/diff/console → abort, rotate, incident.
- Drift after apply does not match the intended model → revert, re-derive, reschedule.
- Window overrun > 50% → abort and revert.

## 10. Recovery

### 10.1 Rollback path
Restore the saved config via the pre-staged **timer-guarded whole-config revert**
(no per-rule rollback on a live-routing device); re-point monitoring if SNMP auth
was touched; revert the inventory PR.

### 10.2 Worst case
Site-wide routing/management outage → console (serial/Netinstall path) login →
restore config. Because this device routes every estate VLAN, the worst case is
broader than the switch case and may need a physical visit. Decision point:
console restore fails within window → escalate to `platform-leads`. Time budget:
60 min.

### 10.3 Evidence store

| Artefact | Location | Access |
| --- | --- | --- |
| Pre-change config export (redacted) | restricted store | network-owners |
| Pre/post drift reports | restricted store | network-owners |
| Apply run log | restricted store | security-reviewers |

## 11. Rollback deadline

| Field | Value |
| --- | --- |
| Rollback owner | `@custos-arcae/network-owners` |
| Decision deadline | end of maintenance window |
| After deadline | forward repair (re-derive model + re-apply); do not leave routing/management degraded |

## 12. Post-execution

- [ ] §8 evidence attached to the restricted store.
- [ ] `verify-site.yml` reports zero router drift and is scheduled (optional) with `-e verify_site_fail_on_drift=true`.
- [ ] ADR-0012 §5 gates and §6 transition satisfied for the router (hub now authoritative; interim SoR re-point scheduled).
- [ ] Plan status → Executed; CHANGELOG bullet added.
- [ ] Follow-ups: re-point/migrate the interim system of record (ADR-0012 Q1); coordinated N2048↔RB5009 trunk plan if/when a spanning change is needed.

## 13. Approvals

| Role | Team / handle | Decision | Date |
| --- | --- | --- | --- |
| Executor | `@custos-arcae/network-owners` | | |
| Approver | `@custos-arcae/security-reviewers` | | |
| Approver | `@custos-arcae/platform-leads` | | |

---

### Compliance mapping

| Control | Section |
| --- | --- |
| SOC 2 CC6.1 / CC8.1 | §5 (validation + credential hygiene), §7, §13 |
| ISO 27001 A.5.3 / A.8.22 (segregation, network) | §3.1, §8 |
| ISO 27001 A.8.32 / A.5.24 (change mgmt, incident) | §7, §9, §10 |
| GDPR Art. 5(1)(c) / Art. 32 | §1 (roles), §3.2 (no secrets), §10.3 (restricted store) |
