# Change plan: apply the switch_baseline model to the live N2048 (ADR-0004 P1 apply)

> **Device-mutating change class.** This plan authorises pushing the declared
> VLAN/port model to the **live** shared N2048 access switch. It is the apply
> counterpart to `20261222-switch-baseline-build.md` (which only built the code).
> It requires a maintenance window, a tested console path, a staged whole-config
> revert, and **P0 credential rotation already evidenced**. No secret value and
> no unverified identifier appears here.

## 0. Identification

| Field | Value |
| --- | --- |
| Change plan ID | `20261222-switch-baseline-apply` |
| Title | Apply the N2048 VLAN/port model to the live device |
| Change class | switch |
| Environment | production/lt/lt-vilnius-01 |
| Runbook | [`docs/runbooks/baseline-switch.md`](../runbooks/baseline-switch.md) (apply); [`docs/runbooks/verify-site.md`](../runbooks/verify-site.md) (pre/post drift); [`docs/runbooks/rotate-switch-credential.md`](../runbooks/rotate-switch-credential.md) (P0) |
| Role / playbook | [`ansible/roles/switch_baseline/`](../../ansible/roles/switch_baseline/) · [`ansible/playbooks/baseline-switch.yml`](../../ansible/playbooks/baseline-switch.yml) |
| ADR | `docs/adr/0004-shared-n2048-switch-ownership.md` §Decision 2, P3 |
| PR | link (fill on open) |
| Filed | 2026-12-22 |
| Status | Draft |

## 1. Roles

| Role | Team / handle |
| --- | --- |
| Executor | `@custos-arcae/network-owners` |
| Approver | `@custos-arcae/security-reviewers` + `@custos-arcae/platform-leads` |
| Rollback owner | `@custos-arcae/network-owners` |
| On-call during window | `@custos-arcae/network-owners` |

## 2. Objective

Make the live N2048 match the hub's declared VLAN/port model so drift is zero and
`verify-site.yml` reports a match (ADR-0004 §Decision 2, P3 exit criterion). This
is the first real device write via `switch_baseline` and is gated behind lab
validation of the NOS 6.7.x command surface.

## 3. Scope

### 3.1 Target device (real values supplied at execution, not invented)

| Field | Value |
| --- | --- |
| Device | Dell EMC N2048, fw 6.7.1.24, mgmt `10.10.10.2/24`, site `lt-vilnius-01` (from ADR-0004) |
| Inventory hostname | `TODO(network-owners): <per ADR-0003 §1 grammar, e.g. lt-vilnius-01-<network-role>NN>` |
| `asset_id` | `TODO(network-owners): <real N2048 asset_id>` — **must be filled into this plan before the apply PR**, which adds `inventories/production/lt/lt-vilnius-01/host_vars/<hostname>.yml` with `asset_id:`; `check_change_plan.py` requires that value to appear in this plan (class token `switch`) |
| Uplink kept up | `Gi1/0/48` (trunk to MikroTik RB5009) — **not** modified in this change |

### 3.2 Explicitly out of scope

- The RB5009 inter-VLAN router (ADR-0004 open Q3).
- Changing the uplink trunk or the management VLAN path.
- P0 credential rotation (separate plan `20261222-n2048-credential-rotation.md`) — a **prerequisite**, not part of this apply.

## 4. Maintenance window

| Field | Value |
| --- | --- |
| Start / End | `TODO(network-owners)` — off-peak, booked |
| Expected duration | 45–60 min |
| Service impact | degraded risk — a mis-applied port/trunk or port-security setting can isolate the management path; data plane for untouched ports unaffected |
| Affected services | hosts on ports being reconfigured; SNMP monitoring |
| Communication sent to | `@custos-arcae/platform-leads`, on-call |

## 5. Prerequisites (each is a stop condition)

- [ ] **P0 evidenced**: N2048 credential rotated + committed secret redacted (`20261222-n2048-credential-rotation.md` status Executed, evidence in restricted store).
- [ ] **Lab validation done**: the NOS 6.7.x command surface for every construct in the model was exercised on a **non-production** switch; `switch_baseline_validated=true` is justified (ADR-0004 open Q2).
- [ ] **Console / out-of-band path tested** independently of the management network.
- [ ] **Saved running-config + timer-guarded whole-config revert staged** (the N2048 has no reliable per-port rollback).
- [ ] **Read-only drift report reviewed** via `verify-site.yml` and the intended diff is understood line by line.
- [ ] For any port-security port: current port-security + MAC-table state dumped first; the change is an explicit **clear-then-reconfigure** (stale documented role is not trusted).
- [ ] Real `asset_id` and inventory hostname filled into §3.1; `host_vars/<inventory_hostname>.yml` named to equal the inventory hostname (ADR-0003 invariant).
- [ ] Change plan approved by all CODEOWNERS-required reviewers.

## 6. Pre-flight checks

```bash
# Runs on: the control node, inside the window. Read-only first.
cd ansible
ansible-playbook -i ../inventories/production/lt/lt-vilnius-01/hosts.yml \
  playbooks/verify-site.yml --limit <switch-host> -e verify_site_fail_on_drift=false
# Confirm console reachable and revert staged before any write.
```

| Check | Expected | Actual (paste) |
| --- | --- | --- |
| Pre drift report captured | non-mutating, drift lines listed | |
| Console login works | prompt reachable | |
| Revert staged + timer armed | confirmed on device | |

## 7. Apply steps (gated; ordered)

| # | Step | Command | Gate | Reversible? |
| --- | --- | --- | --- | --- |
| 1 | Add switch inventory (hostname, `asset_id`, VLAN/port model, credential env-var NAMES) | PR to `inventories/production/lt/lt-vilnius-01/` | this plan approved | revert PR |
| 2 | Apply model to device | `ansible-playbook -i ../inventories/production/lt/lt-vilnius-01/hosts.yml playbooks/baseline-switch.yml --limit <switch-host> -e custos_production_change_enabled=true -e custos_change_plan=docs/change-plans/20261222-switch-baseline-apply.md -e switch_baseline_apply=true -e switch_baseline_validated=true` | P0 done + lab-validated | whole-config revert |
| 3 | Reload only if the model requires it | add `-e switch_baseline_allow_reload=true` | change plan names reload | restore prior config |

## 8. Verification

| Check | Command / observation | Success criterion |
| --- | --- | --- |
| Drift cleared | re-run §6 `verify-site.yml` | `switch_baseline_drift` empty |
| Management path alive | pinned ping to `10.10.10.2`; SSH/console still reachable | replies |
| Uplink intact | `show interfaces status` (console) | `Gi1/0/48` trunk up |
| Port-security correct | `show port-security interface <int>` | expected secure MACs, no err-disable |
| Audit event | `switch_baseline.complete` in audit log | present, `apply: true` |

Evidence → restricted store (ADR-0010), not Git.

## 9. Stop conditions

- Console path not proven or revert not staged → do not apply.
- Management path lost mid-apply → trigger the staged whole-config revert immediately.
- Any credential value appears in a log/diff/console → abort, rotate, incident.
- Drift after apply does not match the intended model → revert, re-derive, reschedule.
- Window overrun > 50% → abort and revert.

## 10. Recovery

### 10.1 Rollback path
Restore the saved running-config via the pre-staged **timer-guarded whole-config
revert** (no per-port rollback on this platform); re-point monitoring if SNMP auth
was touched; revert the inventory PR.

### 10.2 Worst case
Management-path isolation → serial console login → restore config. Data plane and
`Gi1/0/48` uplink are untouched, so worst case is a management-only outage needing
a console/physical visit. Decision point: console restore fails within window →
escalate to `platform-leads`. Time budget: 60 min.

### 10.3 Evidence store

| Artefact | Location | Access |
| --- | --- | --- |
| Pre-change running-config | restricted store | network-owners |
| Pre/post drift reports | restricted store | network-owners |
| Apply run log | restricted store | security-reviewers |

## 11. Rollback deadline

| Field | Value |
| --- | --- |
| Rollback owner | `@custos-arcae/network-owners` |
| Decision deadline | end of maintenance window |
| After deadline | forward repair (re-derive model + re-apply); do not leave management degraded |

## 12. Post-execution

- [ ] §8 evidence attached to the restricted store.
- [ ] `verify-site.yml` reports zero drift and is scheduled (optional) with `-e verify_site_fail_on_drift=true`.
- [ ] ADR-0004 §4 gates and P3 exit ("declared config matches live switch; drift check passes") satisfied.
- [ ] Plan status → Executed; CHANGELOG bullet added.
- [ ] Follow-ups: RB5009 ownership (ADR-0004 Q3); more subsystems added to `verify-site.yml` as roles land.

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
| SOC 2 CC6.1 / CC8.1 | §5 (P0 + validation), §7, §13 |
| ISO 27001 A.8.22 (network segregation) | §3.1, §8 |
| ISO 27001 A.8.32 / A.5.24 (change mgmt, incident) | §7, §9, §10 |
| GDPR Art. 5(1)(c) / Art. 32 | §1 (roles), §3.2 (no secrets), §10.3 (restricted store) |
